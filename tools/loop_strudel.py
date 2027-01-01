#!/usr/bin/env python3
"""Automatically extract mathematically seamless loops from raw Strudel WAV recordings.

Usage:
    python tools/loop_strudel.py "assets/music/Phosphor Bloom.wav"
    python tools/loop_strudel.py --all

How it works:
  1. Matches the WAV filename to assets/music/strudel/<name>.strudel (case/space insensitive).
  2. Parses `setcpm(...)` and `arrange(...)` bar counts from the .strudel file to compute
     the exact sample length N_loop at the WAV's sample rate.
  3. Estimates the noise floor from the opening silence and finds t0 (the real start of audio,
     ignoring electrical hum or brief clicks).
  4. If the recording contains >= 2 full passes:
       Extracts Pass 2 [t0 + N_loop .. t0 + 2*N_loop], which already has Pass 1's live
       reverb/delay tail baked into its start — a truly seamless loop.
     Otherwise (1 pass + [4, silence] tail):
       Slices [t0 .. t0 + N_loop] and mix-adds the trailing tail onto t = 0 with peak safety.
  5. Encodes to assets/music/<slug>.ogg via ffmpeg.
"""

from __future__ import annotations

import argparse
import math
import re
import subprocess
import sys
import wave
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parent.parent
MUSIC_DIR = ROOT / "assets" / "music"
WAV_DIR = MUSIC_DIR / "wav"
STRUDEL_DIR = MUSIC_DIR / "strudel"


def slugify(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def parse_strudel_meta(strudel_path: Path) -> tuple[float, int]:
    """Return (cpm, total_cycles) parsed from setcpm(...) and arrange(...)."""
    text = strudel_path.read_text(encoding="utf-8")

    # Match setcpm(92 / 4) or setcpm(23)
    m_cpm = re.search(r"setcpm\s*\(\s*([0-9.]+)(?:\s*/\s*([0-9.]+))?\s*\)", text)
    if not m_cpm:
        raise ValueError(f"Could not find setcpm(...) in {strudel_path}")
    num = float(m_cpm.group(1))
    den = float(m_cpm.group(2)) if m_cpm.group(2) else 1.0
    cpm = num / den

    # Sum all [cycles, ...] inside arrange(...)
    m_arr = re.search(r"arrange\s*\((.*)\)\s*$", text, re.DOTALL)
    if not m_arr:
        raise ValueError(f"Could not find arrange(...) in {strudel_path}")
    block = m_arr.group(1)
    cycles = sum(int(x) for x in re.findall(r"\[\s*(\d+)\s*,", block))
    if cycles <= 0:
        raise ValueError(f"No arrange cycle counts found in {strudel_path}")
    return cpm, cycles


def read_wav_float(path: Path) -> tuple[int, int, list[float]]:
    """Read 16-bit or 24-bit PCM WAV into interleaved float samples (-1..1)."""
    with wave.open(str(path), "rb") as w:
        ch = w.getnchannels()
        sw = w.getsampwidth()
        sr = w.getframerate()
        n_frames = w.getnframes()
        raw = w.readframes(n_frames)

    if sw == 2:
        ints = struct.unpack(f"<{n_frames * ch}h", raw)
        samples = [x / 32768.0 for x in ints]
    elif sw == 3:
        samples = []
        for i in range(0, len(raw), 3):
            b0, b1, b2 = raw[i], raw[i + 1], raw[i + 2]
            val = b0 | (b1 << 8) | (b2 << 16)
            if val & 0x800000:
                val -= 0x1000000
            samples.append(val / 8388608.0)
    else:
        raise ValueError(f"Unsupported sample width {sw * 8}-bit in {path} (convert to 16/24-bit PCM)")
    return sr, ch, samples


def write_wav_16(path: Path, sr: int, ch: int, samples: list[float]) -> None:
    ints = [max(-32767, min(32767, int(round(x * 32767.0)))) for x in samples]
    raw = struct.pack(f"<{len(ints)}h", *ints)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(raw)


def find_audio_start(samples: list[float], ch: int, sr: int) -> int:
    """Estimate opening noise floor and return first frame where audio stays above threshold."""
    n_frames = len(samples) // ch
    floor_frames = min(int(sr * 0.2), max(1, n_frames // 20))
    peak_floor = 0.0
    for f in range(floor_frames):
        base = f * ch
        p = max(abs(samples[base + c]) for c in range(ch))
        if p > peak_floor:
            peak_floor = p

    # Digital headless captures start directly on audio with zero noise floor;
    # avoid multiplying real opening music into an unreachable threshold.
    if peak_floor >= 0.01:
        return 0

    # Require signal well above noise floor (at least -45 dBFS) sustained across a short window
    thresh = min(max(peak_floor * 6.0, 0.0056), 0.05)
    win = max(1, int(sr * 0.005))
    consec = 0
    for f in range(n_frames):
        base = f * ch
        p = max(abs(samples[base + c]) for c in range(ch))
        if p >= thresh:
            consec += 1
            if consec >= win:
                return max(0, f - win + 1)
        else:
            consec = 0
    raise RuntimeError("Could not detect audio start above noise floor")


def match_strudel(wav_path: Path) -> Path:
    target_slug = slugify(wav_path.stem)
    for sp in STRUDEL_DIR.glob("*.strudel"):
        if slugify(sp.stem) == target_slug:
            return sp
    raise FileNotFoundError(f"No matching .strudel file for '{wav_path.name}' in {STRUDEL_DIR}")


def process_file(wav_path: Path) -> None:
    strudel_path = match_strudel(wav_path)
    cpm, total_cycles = parse_strudel_meta(strudel_path)
    sr, ch, samples = read_wav_float(wav_path)
    n_frames = len(samples) // ch

    loop_sec = total_cycles * (60.0 / cpm)
    n_loop = int(round(loop_sec * sr))
    t0 = find_audio_start(samples, ch, sr)

    print(f"[{wav_path.name}] -> {strudel_path.name}")
    print(f"  cpm={cpm:.4f}, cycles={total_cycles}, loop={loop_sec:.3f}s ({n_loop} frames), t0={t0 / sr:.3f}s")

    avail_after_t0 = n_frames - t0
    if avail_after_t0 >= n_loop * 2:
        # Ideal 2-pass extraction: Pass 2 has Pass 1's live reverb/delay tail baked in!
        t1 = t0 + n_loop
        t2 = t1 + n_loop
        out_samples = samples[t1 * ch : t2 * ch]
        print(f"  mode=2-pass extract [{t1 / sr:.3f}s .. {t2 / sr:.3f}s]")
    elif avail_after_t0 >= n_loop:
        # 1-pass + trailing reverb tail foldback onto t = 0
        body = samples[t0 * ch : (t0 + n_loop) * ch]
        tail = samples[(t0 + n_loop) * ch :]
        mix_len = min(len(body), len(tail))
        for i in range(mix_len):
            body[i] += tail[i]
        peak = max((abs(x) for x in body), default=0.0)
        if peak > 0.98:
            scale = 0.98 / peak
            body = [x * scale for x in body]
        out_samples = body
        print(f"  mode=1-pass tail foldback (tail={len(tail) / (ch * sr):.3f}s, peak={peak:.3f})")
    else:
        raise RuntimeError(
            f"Recording too short after t0: {avail_after_t0 / sr:.2f}s < required {loop_sec:.2f}s"
        )

    slug = slugify(strudel_path.stem)
    tmp_wav = MUSIC_DIR / f".{slug}.loop.tmp.wav"
    out_ogg = MUSIC_DIR / f"{slug}.ogg"
    write_wav_16(tmp_wav, sr, ch, out_samples)
    try:
        subprocess.run(
            ["ffmpeg", "-y", "-i", str(tmp_wav), "-c:a", "libvorbis", "-q:a", "5", str(out_ogg)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        print(f"  wrote {out_ogg.relative_to(ROOT)}")
    finally:
        if tmp_wav.exists():
            tmp_wav.unlink()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("wav", nargs="*", help="WAV files to process")
    ap.add_argument("--all", action="store_true", help="Process all matching WAV files in assets/music/")
    args = ap.parse_args()

    targets: list[Path] = []
    if args.all:
        src_dir = WAV_DIR if WAV_DIR.exists() else MUSIC_DIR
        targets = sorted(src_dir.glob("*.wav"))
    else:
        targets = [Path(p) for p in args.wav]

    if not targets:
        ap.print_help()
        return 1

    for wav_path in targets:
        process_file(wav_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
