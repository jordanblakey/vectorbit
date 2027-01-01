class_name VectorSFX
extends Node
## Vectorbit Pico-POKEY Fantasy Sound Chip (ported from pico-arcade/shared/retro_sfx.gd).
## Synthesizes all Vectorbit SFX in memory using pulse25/square/stepped-triangle oscillators,
## 17-bit/5-bit LFSR noise, 60Hz register stepping, and 4-bit volume quantization.

const SAMPLE_RATE := 22050
const TICK_HZ := 60.0

# C Lydian scale (matches CRT Drift's dreamy vectorscope harmonic palette)
const GATE_FREQS := [
	261.63, # C4
	293.66, # D4
	329.63, # E4
	369.99, # F#4
	392.00, # G4
	440.00, # A4
	493.88, # B4
	523.25, # C5
	587.33, # D5
	739.99, # F#5
]

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var muted: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for _i in 12:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)

	_streams["hyperspace_charge"] = _pokey_hyperspace_charge(2.2, 1.35, 0.34)
	_streams["hyperspace_exit"] = _pokey_hyperspace_exit(0.62, 0.48)
	_streams["warp_denied"] = _pokey_arpeggio([240.0, 175.0], 0.045, 0.13, "triangle")
	_streams["hazard_warn"] = _synth_ship_alarm_chime(380.0, 0.46, 0.28)
	_streams["hyperspace_drone"] = _pokey_hyperspace_drone(4.0, 0.28)
	_streams["thruster_loop"] = _pokey_thruster_rumble(4.0, 48.0, 0.30)
	_streams["rcs_loop"] = _pokey_rcs_hiss(0.6, 6800.0, 0.22)
	_streams["boost"] = _pokey_thruster_arc(0.95, 320.0, 2400.0, 0.22, 68.0, 0.34)
	_streams["course_clear"] = _pokey_arpeggio([261.63, 329.63, 392.00, 493.88, 739.99], 0.08, 0.28, "pulse25")
	_streams["new_best"] = _pokey_arpeggio([261.63, 369.99, 493.88, 523.25, 739.99, 1046.5], 0.075, 0.30, "pulse25")
	_streams["pause_on"] = _pokey_arpeggio([523.25, 392.00], 0.045, 0.14, "triangle")
	_streams["pause_off"] = _pokey_arpeggio([392.00, 523.25], 0.045, 0.14, "triangle")
	_streams["ui_move"] = _pokey_sweep(0.028, 740.0, 740.0, 0.10, "triangle", 0.0)
	_streams["ui_click"] = _pokey_sweep(0.045, 920.0, 920.0, 0.16, "triangle", 0.0)
	_streams["ui_back"] = _pokey_sweep(0.05, 500.0, 500.0, 0.15, "triangle", 0.0)
	_streams["palette_cycle"] = _pokey_sweep(0.06, 660.0, 880.0, 0.14, "triangle", 0.0)
	_streams["reset"] = _pokey_sweep(0.14, 440.0, 180.0, 0.20, "square", 0.18)

	for i in range(GATE_FREQS.size()):
		var f: float = GATE_FREQS[i]
		_streams["gate_%d" % i] = _pokey_arpeggio([f, f * 1.4983], 0.055, 0.26, "pulse25")


func get_stream(id: String) -> AudioStreamWAV:
	return _streams.get(id) as AudioStreamWAV


func play(id: String, volume_db: float = -8.0, pitch_scale: float = 1.0) -> void:
	if muted:
		return
	var stream: AudioStreamWAV = _streams.get(id) as AudioStreamWAV
	if stream == null or _players.is_empty():
		return
	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	p.play()


func play_gate(gate_idx: int) -> void:
	var idx := clampi(gate_idx, 0, GATE_FREQS.size() - 1)
	play("gate_%d" % idx, -7.0, 1.0)


func _q4(v: float) -> float:
	return floorf(clampf(v, 0.0, 1.0) * 15.0) / 15.0


func _osc_wave(phase: float, wave: String) -> float:
	match wave:
		"pulse25":
			return 1.0 if phase < 0.25 else -1.0
		"triangle":
			var tri := 4.0 * absf(phase - 0.5) - 1.0
			return roundf(tri * 7.0) / 7.0
		_:
			return 1.0 if phase < 0.5 else -1.0


func _pack_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var s := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		if s < 0:
			s += 65536
		bytes[i * 2] = s & 0xFF
		bytes[i * 2 + 1] = (s >> 8) & 0xFF
	wav.data = bytes
	return wav


## Sonically analogous to the hyperspace jump charge + launch boom:
## Phase 1 (0..arm_dur): exponential dual-oscillator rising whine + poly5 plasma crackle.
## Phase 2 (arm_dur..total): sub-bass punch drop + shimmering 17-bit LFSR warp rush tail.
func _pokey_hyperspace_charge(arm_dur: float, tail_dur: float, amp: float) -> AudioStreamWAV:
	var total_dur := arm_dur + tail_dur
	var count := int(SAMPLE_RATE * total_dur)
	var arm_samples := int(SAMPLE_RATE * arm_dur)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var p_lead := 0.0
	var p_sub := 0.0
	var p_noise := 0.0
	var lfsr17 := 0x1FFFF
	var n_hold := 1.0
	var p_poly5 := 0.0
	var lfsr5 := 0x1F
	var poly_hold := 1.0

	for i in count:
		var t_sec := float(i) / float(SAMPLE_RATE)
		var out := 0.0
		if i < arm_samples:
			# Arming phase: exponential rising turbine + plasma shimmer
			var u := float(i) / maxf(float(arm_samples), 1.0)
			var step_u := floorf(u * maxf(4.0, roundf(arm_dur * TICK_HZ))) / maxf(4.0, roundf(arm_dur * TICK_HZ))
			var freq := 68.0 * pow(980.0 / 68.0, pow(step_u, 1.55))
			var sub_freq := 44.0 * pow(180.0 / 44.0, pow(step_u, 1.35))
			p_lead = fmod(p_lead + freq / float(SAMPLE_RATE), 1.0)
			p_sub = fmod(p_sub + sub_freq / float(SAMPLE_RATE), 1.0)
			p_poly5 += (freq * 2.25) / float(SAMPLE_RATE)
			if p_poly5 >= 1.0:
				p_poly5 -= 1.0
				var b5 := ((lfsr5 >> 0) ^ (lfsr5 >> 2)) & 1
				lfsr5 = (lfsr5 >> 1) | (b5 << 4)
				poly_hold = 1.0 if (lfsr5 & 1) == 1 else -1.0
			var lead := _osc_wave(p_lead, "pulse25")
			var sub := _osc_wave(p_sub, "triangle")
			var env := _q4(lerpf(0.08, 1.0, pow(step_u, 1.4)))
			var n_mix := lerpf(0.10, 0.36, step_u)
			out = (lead * (0.48 - n_mix * 0.4) + sub * 0.42 + poly_hold * n_mix) * env
		else:
			# Launch boom + warp tunnel rush tail
			var tu := clampf((t_sec - arm_dur) / maxf(tail_dur, 0.05), 0.0, 1.0)
			var step_tu := floorf(tu * maxf(4.0, roundf(tail_dur * TICK_HZ))) / maxf(4.0, roundf(tail_dur * TICK_HZ))
			var boom_f := 165.0 * pow(34.0 / 165.0, pow(step_tu, 0.65))
			var n_clk := 3600.0 * pow(260.0 / 3600.0, step_tu)
			p_sub = fmod(p_sub + boom_f / float(SAMPLE_RATE), 1.0)
			p_noise += n_clk / float(SAMPLE_RATE)
			if p_noise >= 1.0:
				p_noise -= 1.0
				var b17 := ((lfsr17 >> 0) ^ (lfsr17 >> 5)) & 1
				lfsr17 = (lfsr17 >> 1) | (b17 << 16)
				n_hold = 1.0 if (lfsr17 & 1) == 1 else -1.0
			var sub_boom := _osc_wave(p_sub, "square") * exp(-step_tu * 5.2)
			var env := _q4(pow(1.0 - step_tu, 1.35))
			out = (sub_boom * 0.52 + n_hold * 0.56 * env)
		samples[i] = out * amp
	return _pack_wav(samples)


## Builds a mathematically seamless AudioStreamWAV looping [0..loop_len) with loop_begin = 0.
## Blends extra tail [loop_len..loop_len+xfade) into [0..xfade) using a raised-cosine curve so
## sample loop_len-1 flows directly into sample 0 (which equals original sample loop_len).
func _pack_seamless_loop(samples: PackedFloat32Array, loop_len: int, xfade: int) -> AudioStreamWAV:
	var xf := mini(xfade, loop_len >> 2)
	for j in xf:
		var w := 0.5 - 0.5 * cos((float(j) / float(xf)) * PI)
		samples[j] = lerpf(samples[loop_len + j], samples[j], w)
	samples.resize(loop_len)
	var wav := _pack_wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = loop_len
	return wav


## Atonal low-pass filtered LFSR thruster rumble (same engine as RCS hiss, pitched down, seamless loop).
func _pokey_thruster_rumble(duration: float, _base_freq: float, amp: float) -> AudioStreamWAV:
	var xfade := 4410 # 0.2s overlap crossfade
	var loop_len := int(SAMPLE_RATE * duration)
	var count := loop_len + xfade
	var samples := PackedFloat32Array()
	samples.resize(count)
	var n_phase := 0.0
	var lfsr17 := 0x15A3B
	var n_hold := 1.0
	var lp1 := 0.0
	var lp2 := 0.0
	for i in count:
		n_phase += 620.0 / float(SAMPLE_RATE)
		if n_phase >= 1.0:
			n_phase -= 1.0
			var b17 := ((lfsr17 >> 0) ^ (lfsr17 >> 5)) & 1
			lfsr17 = (lfsr17 >> 1) | (b17 << 16)
			n_hold = 1.0 if (lfsr17 & 1) == 1 else -1.0
		lp1 = lerpf(lp1, n_hold, 0.08)
		lp2 = lerpf(lp2, lp1, 0.08)
		samples[i] = clampf(lp2 * 2.2, -1.0, 1.0) * amp
	return _pack_seamless_loop(samples, loop_len, xfade)


## Steady crisp hiss of pressurized cold-gas RCS thrusters (strafe / vertical / roll).
func _pokey_rcs_hiss(duration: float, noise_clk: float, amp: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var n_phase := 0.0
	var lfsr17 := 0x15A3B
	var n_hold := 1.0
	var prev := 0.0
	var hp := 0.0
	for i in count:
		n_phase += noise_clk / float(SAMPLE_RATE)
		if n_phase >= 1.0:
			n_phase -= 1.0
			var b17 := ((lfsr17 >> 0) ^ (lfsr17 >> 5)) & 1
			lfsr17 = (lfsr17 >> 1) | (b17 << 16)
			n_hold = 1.0 if (lfsr17 & 1) == 1 else -1.0
		# Simple 1-pole high-pass so RCS reads cleanly as airy pressurized gas hiss
		hp = 0.72 * (hp + n_hold - prev)
		prev = n_hold
		samples[i] = clampf(hp, -1.0, 1.0) * amp
	var wav := _pack_wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


## Low hypnotic hyperspace transit drone (seamless detuned dual bass + soft tunnel wind).
func _pokey_hyperspace_drone(duration: float, amp: float) -> AudioStreamWAV:
	var xfade := 4410 # 0.2s overlap crossfade
	var loop_len := int(SAMPLE_RATE * duration)
	var count := loop_len + xfade
	var samples := PackedFloat32Array()
	samples.resize(count)
	var n_phase := 0.0
	var lfsr17 := 0x1C2B3
	var n_hold := 1.0
	var lp := 0.0
	var inv_len := 1.0 / float(SAMPLE_RATE)
	for i in count:
		var t := float(i) * inv_len
		n_phase += 820.0 * inv_len
		if n_phase >= 1.0:
			n_phase -= 1.0
			var b17 := ((lfsr17 >> 0) ^ (lfsr17 >> 5)) & 1
			lfsr17 = (lfsr17 >> 1) | (b17 << 16)
			n_hold = 1.0 if (lfsr17 & 1) == 1 else -1.0
		lp = lerpf(lp, n_hold, 0.07)
		var osc1 := sin(t * 55.0 * TAU)
		var osc2 := sin(t * 55.5 * TAU)
		var osc3 := sin(t * 110.0 * TAU) * 0.22
		samples[i] = (osc1 * 0.36 + osc2 * 0.34 + osc3 + lp * 0.32) * amp
	return _pack_seamless_loop(samples, loop_len, xfade)


## Deep bassy hyperspace arrival whump when dropping out of warp back into normal space.
func _pokey_hyperspace_exit(duration: float, amp: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var total_ticks := maxf(6.0, roundf(duration * TICK_HZ))
	var p_sub := 0.0
	var p_body := 0.0
	var p_noise := 0.0
	var lfsr17 := 0x1FFFF
	var n_hold := 1.0
	var lp := 0.0
	for i in count:
		var t := float(i) / float(count)
		var step_t := floorf(t * total_ticks) / total_ticks
		# Heavy deep bass drop (125 Hz -> 26 Hz) with warm slow-blooming envelope
		var sub_f := 125.0 * pow(26.0 / 125.0, pow(step_t, 0.48))
		var body_f := 210.0 * pow(42.0 / 210.0, pow(step_t, 0.55))
		var n_clk := 2200.0 * pow(140.0 / 2200.0, step_t)
		p_sub = fmod(p_sub + sub_f / float(SAMPLE_RATE), 1.0)
		p_body = fmod(p_body + body_f / float(SAMPLE_RATE), 1.0)
		p_noise += n_clk / float(SAMPLE_RATE)
		if p_noise >= 1.0:
			p_noise -= 1.0
			var b17 := ((lfsr17 >> 0) ^ (lfsr17 >> 5)) & 1
			lfsr17 = (lfsr17 >> 1) | (b17 << 16)
			n_hold = 1.0 if (lfsr17 & 1) == 1 else -1.0
		# Heavy low-pass on noise for a warm pressure-wave whump instead of harsh hiss
		lp = lerpf(lp, n_hold, 0.16)
		var sub_sine := sin(p_sub * TAU)
		var sub_env := exp(-t * 2.9)
		var body_tri := _osc_wave(p_body, "triangle") * exp(-step_t * 4.5)
		var n_env := _q4(pow(1.0 - step_t, 1.85))
		var attack := minf(t / 0.008, 1.0)
		samples[i] = (sub_sine * 0.68 * sub_env + body_tri * 0.24 + lp * 0.42 * n_env) * attack * amp
	return _pack_wav(samples)


func _pokey_sweep(duration: float, start_freq: float, end_freq: float, amp: float, wave: String, poly_mix: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var total_ticks := maxf(2.0, roundf(duration * TICK_HZ))
	var phase := 0.0
	var poly_phase := 0.0
	var lfsr := 0x1F
	var poly_hold := 1.0
	for i in count:
		var t := float(i) / float(count)
		var step_t := floorf(t * total_ticks) / total_ticks
		var freq := start_freq * pow(end_freq / start_freq, step_t)
		phase = fmod(phase + freq / float(SAMPLE_RATE), 1.0)
		var out := _osc_wave(phase, wave)
		if poly_mix > 0.0:
			poly_phase += (freq * 3.5) / float(SAMPLE_RATE)
			if poly_phase >= 1.0:
				poly_phase -= 1.0
				var bit := ((lfsr >> 0) ^ (lfsr >> 2)) & 1
				lfsr = (lfsr >> 1) | (bit << 4)
				poly_hold = 1.0 if (lfsr & 1) == 1 else -1.0
			out = out * (1.0 - poly_mix) + poly_hold * poly_mix
		var env := _q4(pow(1.0 - step_t, 1.35))
		samples[i] = out * env * amp
	return _pack_wav(samples)


func _pokey_thruster_arc(duration: float, low_clk: float, peak_clk: float, peak_ratio: float, sub_freq: float, amp: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var total_ticks := maxf(8.0, roundf(duration * TICK_HZ))
	var n_phase := 0.0
	var s_phase := 0.0
	var lfsr := 0x1FFFF
	var n_hold := 1.0
	var pr := clampf(peak_ratio, 0.15, 0.85)
	for i in count:
		var t := float(i) / float(count)
		var step_t := floorf(t * total_ticks) / total_ticks
		var arch := (step_t / pr) if step_t <= pr else ((1.0 - step_t) / (1.0 - pr))
		arch = clampf(arch, 0.0, 1.0)
		var clk := low_clk * pow(peak_clk / low_clk, arch)
		n_phase += clk / float(SAMPLE_RATE)
		if n_phase >= 1.0:
			n_phase -= 1.0
			var bit := ((lfsr >> 0) ^ (lfsr >> 5)) & 1
			lfsr = (lfsr >> 1) | (bit << 16)
			n_hold = 1.0 if (lfsr & 1) == 1 else -1.0
		var sf := lerpf(sub_freq * 0.65, sub_freq * 1.45, arch)
		s_phase = fmod(s_phase + sf / float(SAMPLE_RATE), 1.0)
		var sub := 1.0 if s_phase < 0.5 else -1.0
		var env_raw := 1.0
		if step_t < 0.08:
			env_raw = lerpf(0.35, 1.0, step_t / 0.08)
		elif step_t > 0.62:
			env_raw = pow(maxf(0.0, (1.0 - step_t) / 0.38), 1.55)
		var env := _q4(env_raw)
		samples[i] = (n_hold * 0.56 + sub * 0.44) * env * amp
	return _pack_wav(samples)


func _synth_ship_alarm_chime(base_hz: float, duration: float, peak_amp: float) -> AudioStreamWAV:
	# Pure tonal ship general-alarm chime modeled on assets/sfx/Vectorbit SFX.wav
	# (harmonics 1..4 at 1.00 / 0.39 / 0.24 / 0.12, smooth 45 ms swell, zero double-click transient)
	var num_samples := int(SAMPLE_RATE * duration)
	var bytes := PackedByteArray()
	bytes.resize(num_samples * 2)
	var att_s := 0.045
	var norm := 1.0 / (1.0 + 0.39 + 0.24 + 0.12)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var p4 := 0.0
	var inv_sr := 1.0 / float(SAMPLE_RATE)
	for i in num_samples:
		var t := float(i) * inv_sr
		var env: float
		if t < att_s:
			env = sin((t / att_s) * (PI * 0.5))
		else:
			env = exp(-(t - att_s) * 4.8)
		# Gentle tail fade over the last 25 ms so it never clicks on cutoff
		var rem := duration - t
		if rem < 0.025:
			env *= maxf(rem / 0.025, 0.0)
		p1 = fposmod(p1 + base_hz * inv_sr, 1.0)
		p2 = fposmod(p2 + base_hz * 2.0 * inv_sr, 1.0)
		p3 = fposmod(p3 + base_hz * 3.0 * inv_sr, 1.0)
		p4 = fposmod(p4 + base_hz * 4.0 * inv_sr, 1.0)
		var s := (
			sin(p1 * TAU) * 1.0
			+ sin(p2 * TAU) * 0.39
			+ sin(p3 * TAU) * 0.24
			+ sin(p4 * TAU) * 0.12
		) * norm * env * peak_amp
		var pcm := int(clampf(s, -1.0, 1.0) * 32767.0)
		bytes[i * 2] = pcm & 0xFF
		bytes[i * 2 + 1] = (pcm >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	return wav


func _pokey_arpeggio(notes: Array, note_len: float, amp: float, wave: String) -> AudioStreamWAV:
	var per_note := int(SAMPLE_RATE * note_len)
	var count := per_note * notes.size()
	var samples := PackedFloat32Array()
	samples.resize(count)
	var ticks_per_note := maxf(2.0, roundf(note_len * TICK_HZ))
	var phase := 0.0
	for n_idx in notes.size():
		var freq := float(notes[n_idx])
		for i in per_note:
			var t := float(i) / float(per_note)
			var step_t := floorf(t * ticks_per_note) / ticks_per_note
			phase = fmod(phase + freq / float(SAMPLE_RATE), 1.0)
			var env := _q4(1.0 - step_t * 0.75)
			samples[n_idx * per_note + i] = _osc_wave(phase, wave) * env * amp
	return _pack_wav(samples)
