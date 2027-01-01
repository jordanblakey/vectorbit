#!/usr/bin/env python3
"""Headlessly render .strudel tracks to lossless 48kHz stereo WAV using Playwright + @strudel/web.

Usage:
    python tools/render_strudel.py assets/music/strudel/kepler_nocturne.strudel
    python tools/render_strudel.py assets/music/strudel/kepler_nocturne.strudel --passes 2 --loop
    python tools/render_strudel.py --new --passes 2 --loop
"""

from __future__ import annotations

import argparse
import base64
import json
import re
import struct
import subprocess
import sys
import threading
import time
import wave
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
STRUDEL_DIR = ROOT / "assets" / "music" / "strudel"
WAV_DIR = ROOT / "assets" / "music" / "wav"
OGG_DIR = ROOT / "assets" / "music"

# Import exact BPM/bar parser from loop_strudel.py so timing stays 100% identical.
sys.path.insert(0, str(ROOT / "tools"))
from loop_strudel import parse_strudel_meta, slugify  # noqa: E402

STRUDEL_HOST_HTML = """<!doctype html>
<html>
<head><meta charset="utf-8"><title>Strudel Headless Renderer</title></head>
<body>
<script src="https://unpkg.com/@strudel/web@1.2.3"></script>
<script>
window.__rec = {
  active: false,
  chunksL: [],
  chunksR: [],
  sampleRate: 48000,
  totalFrames: 0,
  proc: null,
  ctx: null,
};

const WORKLET_SRC = `
class TapProcessor extends AudioWorkletProcessor {
  process(inputs, outputs) {
    const inp = inputs[0];
    const out = outputs[0];
    if (inp && inp.length > 0) {
      const chL = inp[0];
      const chR = inp.length > 1 ? inp[1] : inp[0];
      if (chL && chL.length > 0) {
        const copyL = new Float32Array(chL.length);
        const copyR = new Float32Array(chR.length);
        copyL.set(chL);
        copyR.set(chR);
        this.port.postMessage({ l: copyL, r: copyR }, [copyL.buffer, copyR.buffer]);
      }
      if (out) {
        for (let c = 0; c < out.length; c++) {
          out[c].fill(0); // Silence monitor output while keeping the graph actively pulled
        }
      }
    }
    return true;
  }
}
registerProcessor('tap-processor', TapProcessor);
`;

window.__initRenderer = async function() {
  const OrigAC = window.AudioContext || window.webkitAudioContext;
  const ctx = new OrigAC({ sampleRate: 48000, latencyHint: 'playback' });
  await ctx.resume();
  window.__rec.ctx = ctx;
  window.__rec.sampleRate = ctx.sampleRate;

  // Register AudioWorkletProcessor on the dedicated audio rendering thread
  const blob = new Blob([WORKLET_SRC], { type: 'application/javascript' });
  const workletUrl = URL.createObjectURL(blob);
  await ctx.audioWorklet.addModule(workletUrl);
  URL.revokeObjectURL(workletUrl);

  // Tap everything routed to ctx.destination by wrapping AudioNode.prototype.connect
  const tapGain = ctx.createGain();
  tapGain.gain.value = 1.0;

  const proc = new AudioWorkletNode(ctx, 'tap-processor', {
    numberOfInputs: 1,
    numberOfOutputs: 1,
    outputChannelCount: [2],
  });
  proc.port.onmessage = function(ev) {
    if (!window.__rec.active) return;
    const { l, r } = ev.data;
    window.__rec.chunksL.push(l);
    window.__rec.chunksR.push(r);
    window.__rec.totalFrames += l.length;
  };
  window.__rec.proc = proc;

  const origConnect = AudioNode.prototype.connect;
  AudioNode.prototype.connect = function(target, outputIndex, inputIndex) {
    if (target === ctx.destination && this !== tapGain && this !== proc) {
      return origConnect.call(this, tapGain, outputIndex, inputIndex);
    }
    return origConnect.apply(this, arguments);
  };

  // Force Strudel / superdough to reuse our tapped AudioContext
  window.AudioContext = function() { return ctx; };
  window.webkitAudioContext = window.AudioContext;

  origConnect.call(tapGain, proc);
  origConnect.call(proc, ctx.destination);

  await initStrudel({
    prebake: () => samples('github:tidalcycles/dirt-samples'),
  });
  return { sampleRate: ctx.sampleRate, state: ctx.state };
};

window.__startAndRecord = async function(code, durationSec) {
  window.__rec.chunksL = [];
  window.__rec.chunksR = [];
  window.__rec.totalFrames = 0;
  window.__rec.active = true;
  await evaluate(code);
  await new Promise((res) => setTimeout(res, Math.ceil(durationSec * 1000)));
  if (typeof hush === 'function') hush();
  window.__rec.active = false;
  return {
    sampleRate: window.__rec.sampleRate,
    frames: window.__rec.totalFrames,
    peak: (() => {
      let p = 0;
      for (const c of window.__rec.chunksL) for (let i = 0; i < c.length; i++) p = Math.max(p, Math.abs(c[i]));
      for (const c of window.__rec.chunksR) for (let i = 0; i < c.length; i++) p = Math.max(p, Math.abs(c[i]));
      return p;
    })(),
  };
};

window.__getWavChunkBase64 = function(offsetFrames, countFrames) {
  const rec = window.__rec;
  const end = Math.min(offsetFrames + countFrames, rec.totalFrames);
  const n = Math.max(0, end - offsetFrames);
  const pcm = new Int16Array(n * 2);

  // Locate start chunk
  let chunkIdx = 0;
  let chunkOff = offsetFrames;
  while (chunkIdx < rec.chunksL.length && chunkOff >= rec.chunksL[chunkIdx].length) {
    chunkOff -= rec.chunksL[chunkIdx].length;
    chunkIdx++;
  }
  for (let i = 0; i < n; i++) {
    if (chunkIdx >= rec.chunksL.length) break;
    const l = Math.max(-1, Math.min(1, rec.chunksL[chunkIdx][chunkOff]));
    const r = Math.max(-1, Math.min(1, rec.chunksR[chunkIdx][chunkOff]));
    pcm[i * 2] = Math.round(l * 32767);
    pcm[i * 2 + 1] = Math.round(r * 32767);
    chunkOff++;
    if (chunkOff >= rec.chunksL[chunkIdx].length) {
      chunkIdx++;
      chunkOff = 0;
    }
  }
  const bytes = new Uint8Array(pcm.buffer);
  let bin = '';
  const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + step));
  }
  return btoa(bin);
};
</script>
</body>
</html>
"""


def render_one(
    strudel_path: Path,
    passes: float,
    extra_tail_sec: float,
    max_sec: float | None,
    run_loop: bool,
) -> tuple[str, Path, float]:
    name = strudel_path.stem
    cpm, cycles = parse_strudel_meta(strudel_path)
    pass_sec = (cycles / cpm) * 60.0
    duration_sec = pass_sec * passes + extra_tail_sec
    if max_sec is not None:
        duration_sec = min(duration_sec, max_sec)

    WAV_DIR.mkdir(parents=True, exist_ok=True)
    out_wav = WAV_DIR / f"{name}.wav"
    code = strudel_path.read_text(encoding="utf-8")

    print(f"[{name}] {cpm * 4:.0f} BPM, {cycles} bars -> 1 pass = {pass_sec:.2f}s, recording {duration_sec:.2f}s...", flush=True)
    t0 = time.time()

    with sync_playwright() as p:
        browser = p.chromium.launch(
            channel="chrome",
            headless=True,
            args=[
                "--autoplay-policy=no-user-gesture-required",
                "--disable-background-timer-throttling",
                "--disable-renderer-backgrounding",
                "--disable-backgrounding-occluded-windows",
            ],
        )
        page = browser.new_page()
        errors: list[str] = []
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.on("console", lambda msg: errors.append(f"[{msg.type}] {msg.text}") if msg.type in ("error", "warning") else None)
        page.route(
            "http://localhost/strudel-renderer.html",
            lambda route: route.fulfill(status=200, content_type="text/html; charset=utf-8", body=STRUDEL_HOST_HTML),
        )
        page.goto("http://localhost/strudel-renderer.html", wait_until="networkidle", timeout=60000)
        info = page.evaluate("() => window.__initRenderer()")
        print(f"[{name}] Strudel ready (sr={info['sampleRate']}, state={info['state']})", flush=True)

        meta = page.evaluate("([c, d]) => window.__startAndRecord(c, d)", [code, duration_sec])
        sr = int(meta["sampleRate"])
        frames = int(meta["frames"])
        peak = float(meta["peak"])
        print(f"[{name}] Captured {frames} frames ({frames / max(sr, 1):.2f}s), peak={peak:.3f} in {time.time() - t0:.1f}s", flush=True)
        if errors:
            print(f"[{name}] Page errors: {errors}", flush=True)

        # Stream PCM out in chunks to avoid giant base64 strings
        chunk_frames = sr * 10
        with wave.open(str(out_wav), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sr)
            offset = 0
            while offset < frames:
                b64 = page.evaluate("([o, c]) => window.__getWavChunkBase64(o, c)", [offset, chunk_frames])
                wf.writeframes(base64.b64decode(b64))
                offset += chunk_frames
        browser.close()

    if peak < 0.005:
        raise RuntimeError(f"[{name}] Rendered audio is nearly silent (peak={peak:.5f})")

    if run_loop:
        subprocess.run([sys.executable, str(ROOT / "tools" / "loop_strudel.py"), str(out_wav)], check=True)

    return name, out_wav, peak


def main() -> None:
    parser = argparse.ArgumentParser(description="Headlessly render .strudel tracks via Playwright + @strudel/web")
    parser.add_argument("files", nargs="*", help=".strudel files to render")
    parser.add_argument("--new", action="store_true", help="Render any .strudel file missing an .ogg output")
    parser.add_argument("--passes", type=float, default=2.0, help="Number of full arrangement passes to record (default: 2.0)")
    parser.add_argument("--tail", type=float, default=3.0, help="Extra trailing seconds to record (default: 3.0)")
    parser.add_argument("--max-sec", type=float, default=None, help="Cap recording length for quick smoke tests")
    parser.add_argument("--loop", action="store_true", help="Run tools/loop_strudel.py after rendering")
    parser.add_argument("--jobs", type=int, default=3, help="Parallel headless browser instances (default: 3)")
    args = parser.parse_args()

    targets: list[Path] = []
    if args.new:
        for sp in sorted(STRUDEL_DIR.glob("*.strudel")):
            ogg = OGG_DIR / f"{slugify(sp.stem)}.ogg"
            if not ogg.exists():
                targets.append(sp)
    for f in args.files:
        targets.append(Path(f).resolve())

    if not targets:
        print("No .strudel targets found.")
        return

    jobs = max(1, min(args.jobs, len(targets)))
    print(f"Rendering {len(targets)} track(s) with {jobs} parallel worker(s)...", flush=True)
    with ThreadPoolExecutor(max_workers=jobs) as ex:
        futs = [ex.submit(render_one, t, args.passes, args.tail, args.max_sec, args.loop) for t in targets]
        for fut in as_completed(futs):
            name, out_wav, peak = fut.result()
            print(f"[DONE] {name} -> {out_wav.name} (peak={peak:.3f})", flush=True)


if __name__ == "__main__":
    main()
