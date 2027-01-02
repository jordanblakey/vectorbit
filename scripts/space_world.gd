extends Node3D
## Orchestrates the Vectorscope phosphor-beam rendering pipeline:
##   - Renders ship, waypoint rings, geometric landmarks, reference grid, and stars
##     via VectorscopeRenderer + vectorscope_beam.gdshader.
##   - Applies the CRT post-process overlay (bloom lift, aberration, scanlines, grain).
##   - Press Tab for Star Map; switch studio palettes in the Debug (~) panel.

@export var star_count: int = 2000
@export var star_radius: float = 220.0
@export_range(0.2, 2.0, 0.05) var star_intensity: float = 1.1
@export_range(0.0, 1.0, 0.05) var star_variance: float = 0.6
@export_range(0.0, 1.0, 0.05) var star_color_variance: float = 0.4
@export_range(0.0, 1.0, 0.05) var star_trail_strength: float = 0.0
@export_range(0.0, 0.96, 0.01) var persistence: float = 0.0
@export_range(0, 120, 1) var extra_landmarks: int = 0
@export_range(0, 3000, 10) var extra_icosahedrons: int = 0
@export_range(0, 3000, 50) var gpu_instanced_icos: int = 0
@export_range(0, 100000, 2000) var gpu_mesh_tris: int = 0

@onready var _ship: Node3D = $Ship
@onready var _bg_rect: ColorRect = $BackgroundLayer/Background
@onready var _beam_vp: SubViewport = $BeamViewport
@onready var _renderer: VectorscopeRenderer = $BeamViewport/VectorscopeRenderer
@onready var _beam_display: TextureRect = $VectorscopeLayer/BeamDisplay
@onready var _gpu_vp: SubViewport = $GpuViewport
@onready var _gpu_cam: Camera3D = $GpuViewport/GpuCamera
@onready var _gpu_display: TextureRect = $GpuLayer/GpuDisplay
@onready var _crt_overlay: ColorRect = $CRTLayer/CRTOverlay

var _persist_vp_a: SubViewport
var _persist_vp_b: SubViewport
var _persist_mat_a: ShaderMaterial
var _persist_mat_b: ShaderMaterial
var _persist_flip: bool = false
var _persist_was_active: bool = false
var _last_vp_size: Vector2i = Vector2i.ZERO

var _palettes: Array[VectorscopePalette] = []
var _palette_idx: int = 0
var _active_palette: VectorscopePalette
var _time: float = 0.0
var _warp_scroll: float = 0.0
var _stars: Array[Vector3] = []
var _star_sizes: Array[float] = []
var _star_seeds: Array[float] = []
var _star_color_seeds: Array[float] = []
var _cam_basis_history: Array[Basis] = []
var _roll_trail_blend: float = 0.0
var _roll_hold_time: float = 0.0
const STAR_TRAIL_HISTORY_LEN: int = 12
var _landmarks: Array[Dictionary] = []
var _stress_landmarks: Array[Dictionary] = []
var _stress_icosahedrons: Array[Dictionary] = []
var _gpu_ico_mmi: MultiMeshInstance3D
var _gpu_single_mesh_inst: MeshInstance3D
var _vega_well_mesh_inst: MeshInstance3D
var _vega_ico_mmi: MultiMeshInstance3D
var _vega_beam_mat: ShaderMaterial
var _regulus_ico_mmi: MultiMeshInstance3D
var _regulus_beam_mat: ShaderMaterial
var _catalog_stars_mmi: MultiMeshInstance3D
var _catalog_stars_beam_mat: ShaderMaterial
var _catalog_star_nodes: Array[Dictionary] = []
var _regulus_ico_verts: PackedVector3Array = PackedVector3Array()
var _regulus_ico_edges: Array[Vector2i] = []
var _gpu_line_mat: ShaderMaterial
var _gpu_beam_mat: ShaderMaterial
var _gates: Array[Dictionary] = []
var _next_gate_idx: int = 0
var _course_reset_timer: float = -1.0
var _timer_running: bool = false
var _run_start_usec: int = 0
var _pause_start_usec: int = 0
var _is_paused: bool = false
var _pause_title_visible: bool = true
var _star_map_open: bool = false
var _run_time: float = 0.0
var _best_time: float = -1.0
const SAVE_PATH := "user://save.cfg"
var _prev_ship_pos: Vector3 = Vector3.ZERO
var _has_prev_ship_pos: bool = false
var _gate_pulses: Array[Dictionary] = []
var _banner_text: String = ""
var _banner_timer: float = 0.0
var _banner_duration: float = 2.8
var _banner_queue: Array[Dictionary] = []
var _bgm_player: AudioStreamPlayer
var _bgm_fade_player: AudioStreamPlayer
var _bgm_crossfade_timer: float = 0.0
const BGM_CROSSFADE_DURATION: float = 2.2
var _bgm_muted: bool = false
var _bgm_repeat: bool = false
var _sfx_muted: bool = false
var _bgm_track_idx: int = 0
var _sfx: VectorSFX
const BGM_TRACKS := [
	{"name": "CRT DRIFT", "path": "res://assets/music/crt_drift.ogg"},
	{"name": "ZERO-G", "path": "res://assets/music/zero_g.ogg"},
	{"name": "PHOSPHOR BLOOM", "path": "res://assets/music/phosphor_bloom.ogg"},
	{"name": "LISSAJOUS DREAMS", "path": "res://assets/music/lissajous_dreams.ogg"},
	{"name": "BEAM LULLABY", "path": "res://assets/music/beam_lullaby.ogg"},
	{"name": "CATHODE HORIZON", "path": "res://assets/music/cathode_horizon.ogg"},
	{"name": "VECTOR SOLSTICE", "path": "res://assets/music/vector_solstice.ogg"},
	{"name": "APOGEE GLASS", "path": "res://assets/music/apogee_glass.ogg"},
	{"name": "DEEP TELEMETRY", "path": "res://assets/music/deep_telemetry.ogg"},
	{"name": "HYPERSPACE RUN", "path": "res://assets/music/hyperspace_run.ogg"},
	{"name": "KEPLER NOCTURNE", "path": "res://assets/music/kepler_nocturne.ogg"},
	{"name": "EVENT HORIZON", "path": "res://assets/music/event_horizon.ogg"},
	{"name": "PERIHELION DRIFT", "path": "res://assets/music/perihelion_drift.ogg"},
	{"name": "SUBSPACE RELAY", "path": "res://assets/music/subspace_relay.ogg"},
	{"name": "ZENITH ECHO", "path": "res://assets/music/zenith_echo.ogg"},
]

func _show_vector_banner(text: String, duration: float = 2.8, clear_queue: bool = true) -> void:
	if clear_queue:
		_banner_queue.clear()
	_banner_text = text
	_banner_duration = maxf(duration, 0.8)
	_banner_timer = _banner_duration

func _queue_vector_banner(text: String, duration: float = 2.8) -> void:
	if _banner_timer <= 0.0 and _banner_text.is_empty():
		_show_vector_banner(text, duration, false)
	else:
		_banner_queue.append({"text": text, "duration": duration})

func _draw_vector_banner(vp_size: Vector2, scale_factor: float) -> void:
	if _banner_timer <= 0.0 or _banner_text.is_empty():
		return
	var elapsed := _banner_duration - _banner_timer
	# Draw-on sweep (first 1.35s) -> hold -> forward draw-off erase (last 1.1s)
	var draw_on := clampf(elapsed / 1.35, 0.0, 1.0)
	var draw_off := 1.0 - clampf(_banner_timer / 1.1, 0.0, 1.0)
	var col := _active_palette.text
	col.a = 0.92
	var char_h := 38.0 * scale_factor
	VectorscopeFont.draw_text_centered(
		_renderer,
		_banner_text,
		Vector2(vp_size.x * 0.5, vp_size.y * 0.30),
		char_h,
		0.62,
		0.28,
		col,
		0.95,
		draw_on,
		draw_off
	)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_palettes = VectorscopePalette.get_builtins()
	_active_palette = _palettes[_palette_idx]
	_load_best_time()
	_init_stars()
	_init_landmarks()
	_setup_persistence_buffers()
	_setup_gpu_benchmark()
	_setup_bgm()
	_setup_sfx()
	_configure_shaders()
	_apply_palette()
	set_gpu_star_beam_param("base_line_width", 2.5)
	set_gpu_star_beam_param("core_intensity", 1.35)
	set_gpu_star_beam_param("halo_intensity", 0.6)
	set_gpu_star_beam_param("occluded_brightness", 0.4)
	set_gpu_star_beam_param("occluded_alpha", 1.0)
	set_gpu_star_beam_param("cap_scale", 0.06)
	set_gpu_star_beam_param("min_px_atten", 0.62)
	set_gpu_star_beam_param("dist_atten_scale", 0.72)
	_show_vector_banner("VECTORBIT", 3.6)
	_queue_vector_banner("FLY THROUGH GATES", 3.8)

func _unhandled_input(event: InputEvent) -> void:
	if _star_map_open:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				var click_pos: Vector2 = event.position
				var win_sz := get_viewport().get_visible_rect().size
				var bm_sz := Vector2(_beam_vp.size) if _beam_vp else win_sz
				if win_sz.x > 0.0 and win_sz.y > 0.0:
					click_pos = click_pos * (bm_sz / win_sz)
				if StarMap.try_pick_at(click_pos) and _sfx:
					_sfx.play("ui_click", -9.0)
				get_viewport().set_input_as_handled()
				return
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				StarMap.clear_waypoint()
				if _sfx:
					_sfx.play("ui_back", -10.0)
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventKey and event.pressed and not event.echo:
			var mpk: Key = event.physical_keycode
			if mpk == KEY_TAB or mpk == KEY_ESCAPE:
				_toggle_star_map()
				get_viewport().set_input_as_handled()
				return
			elif mpk == KEY_LEFT or mpk == KEY_A:
				StarMap.cycle_selection(-1)
				if _sfx: _sfx.play("ui_move", -11.0)
				get_viewport().set_input_as_handled()
				return
			elif mpk == KEY_RIGHT or mpk == KEY_D:
				StarMap.cycle_selection(1)
				if _sfx: _sfx.play("ui_move", -11.0)
				get_viewport().set_input_as_handled()
				return
			elif mpk == KEY_ENTER or mpk == KEY_KP_ENTER or mpk == KEY_SPACE:
				if StarMap.confirm_selection() and _sfx:
					_sfx.play("ui_click", -9.0)
				get_viewport().set_input_as_handled()
				return
			elif mpk == KEY_BACKSPACE:
				StarMap.clear_waypoint()
				if _sfx: _sfx.play("ui_back", -10.0)
				get_viewport().set_input_as_handled()
				return
			elif mpk == KEY_T:
				var wp := StarMap.get_active_waypoint()
				if wp.is_empty():
					StarMap.confirm_selection()
					wp = StarMap.get_active_waypoint()
				if not wp.is_empty() and _ship:
					var dest: Vector3 = wp["world_pos"]
					_ship.global_position = dest + Vector3(0.0, 120.0, 1100.0)
					_ship.velocity = Vector3.ZERO
					_ship.look_at(dest, Vector3.UP)
					if _sfx:
						_sfx.play("hyperspace_exit", -4.0)
					_toggle_star_map()
				get_viewport().set_input_as_handled()
				return
		elif event.is_action_pressed("ui_left"):
			StarMap.cycle_selection(-1)
			if _sfx: _sfx.play("ui_move", -11.0)
			get_viewport().set_input_as_handled()
			return
		elif event.is_action_pressed("ui_right"):
			StarMap.cycle_selection(1)
			if _sfx: _sfx.play("ui_move", -11.0)
			get_viewport().set_input_as_handled()
			return
		elif event.is_action_pressed("ui_accept"):
			if StarMap.confirm_selection() and _sfx:
				_sfx.play("ui_click", -9.0)
			get_viewport().set_input_as_handled()
			return
		elif event.is_action_pressed("star_map"):
			_toggle_star_map()
			get_viewport().set_input_as_handled()
			return
		elif event.is_action_pressed("ui_cancel"):
			_toggle_star_map()
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed("star_map"):
		_toggle_star_map()
		return
	if event.is_action_pressed("pause"):
		_set_paused(not _is_paused)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var pk: Key = event.physical_keycode
		if pk == KEY_R:
			if _is_paused:
				_set_paused(false)
			reset_course()
		elif pk == KEY_M:
			_toggle_mute()
		elif pk == KEY_N:
			_next_track()
		elif pk == KEY_ESCAPE and not (_ship and _ship.is_mouse_captured()):
			_set_paused(not _is_paused)

func _toggle_star_map() -> void:
	_star_map_open = not _star_map_open
	if _ship:
		_ship.set("controls_locked", _star_map_open)
		_ship.set("block_mouse_capture", _star_map_open or _is_paused)
		if _star_map_open and _ship.has_method("release_mouse"):
			_ship.release_mouse()
	if _sfx:
		_sfx.play("ui_click" if _star_map_open else "ui_back", -10.0)

func set_pause_title_visible(vis: bool) -> void:
	_pause_title_visible = vis

func is_paused() -> bool:
	return _is_paused

func is_star_map_open() -> bool:
	return _star_map_open

func resume_game() -> void:
	_set_paused(false)

func is_music_enabled() -> bool:
	return not _bgm_muted

func set_music_enabled(enabled: bool) -> void:
	_bgm_muted = not enabled
	if _bgm_player:
		_bgm_player.stream_paused = _bgm_muted
	if _bgm_fade_player:
		_bgm_fade_player.stream_paused = _bgm_muted

func is_repeat_track() -> bool:
	return _bgm_repeat

func set_repeat_track(enabled: bool) -> void:
	_bgm_repeat = enabled
	if _bgm_player and _bgm_player.stream is AudioStreamOggVorbis:
		(_bgm_player.stream as AudioStreamOggVorbis).loop = _bgm_repeat

func is_sfx_enabled() -> bool:
	return not _sfx_muted

func set_sfx_enabled(enabled: bool) -> void:
	_sfx_muted = not enabled
	if _sfx:
		_sfx.muted = _sfx_muted

func play_sfx(id: String, volume_db: float = -10.0) -> void:
	if _sfx:
		_sfx.play(id, volume_db)

func _set_paused(paused: bool) -> void:
	if _is_paused == paused:
		return
	_is_paused = paused
	get_tree().paused = paused
	Engine.time_scale = 0.0 if paused else 1.0
	if _ship:
		_ship.set("block_mouse_capture", paused)
		if paused and _ship.has_method("release_mouse"):
			_ship.release_mouse()
	if _timer_running:
		if paused:
			_pause_start_usec = Time.get_ticks_usec()
		else:
			_run_start_usec += Time.get_ticks_usec() - _pause_start_usec
	if _bgm_player and _bgm_crossfade_timer <= 0.0:
		_bgm_player.volume_db = -15.0 if paused else -8.0
	if _sfx:
		_sfx.play("pause_on" if paused else "pause_off", -10.0)

func _setup_sfx() -> void:
	_sfx = VectorSFX.new()
	_sfx.name = "VectorSFX"
	_sfx.muted = _sfx_muted
	add_child(_sfx)
	if _ship and _ship.has_method("set_sfx"):
		_ship.set_sfx(_sfx)
	if _ship and _ship.has_method("set_world"):
		_ship.set_world(self)

func _setup_bgm() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BGMPlayerA"
	_bgm_player.volume_db = -8.0
	_bgm_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_bgm_player)

	_bgm_fade_player = AudioStreamPlayer.new()
	_bgm_fade_player.name = "BGMPlayerB"
	_bgm_fade_player.volume_db = -60.0
	_bgm_fade_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_bgm_fade_player)

	if not BGM_TRACKS.is_empty():
		randomize()
		_bgm_track_idx = randi() % BGM_TRACKS.size()
	_play_track(_bgm_track_idx, false, false)

func _play_track(idx: int, announce: bool = true, crossfade: bool = true) -> void:
	if not _bgm_player or BGM_TRACKS.is_empty():
		return
	_bgm_track_idx = posmod(idx, BGM_TRACKS.size())
	var entry: Dictionary = BGM_TRACKS[_bgm_track_idx]
	var stream: AudioStream = load(entry["path"])
	if not stream:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = _bgm_repeat

	if crossfade and _bgm_fade_player and _bgm_player.playing:
		# Swap decks so the outgoing track fades down smoothly while the new track fades in
		var old_active := _bgm_player
		_bgm_player = _bgm_fade_player
		_bgm_fade_player = old_active
		_bgm_player.stream = stream
		_bgm_player.volume_db = -42.0
		_bgm_player.play()
		_bgm_player.stream_paused = _bgm_muted
		_bgm_crossfade_timer = BGM_CROSSFADE_DURATION
	else:
		_bgm_player.stream = stream
		_bgm_player.volume_db = -15.0 if _is_paused else -8.0
		_bgm_player.play()
		_bgm_player.stream_paused = _bgm_muted
		_bgm_crossfade_timer = 0.0
		if _bgm_fade_player:
			_bgm_fade_player.stop()

	if announce:
		_show_vector_banner(String(entry["name"]), 2.8)

func _update_bgm_crossfade(delta: float) -> void:
	if not _bgm_player:
		return
	var target_db := -15.0 if _is_paused else -8.0
	if _bgm_crossfade_timer > 0.0:
		_bgm_crossfade_timer = maxf(0.0, _bgm_crossfade_timer - delta)
		var u := 1.0 - (_bgm_crossfade_timer / BGM_CROSSFADE_DURATION)
		var fade_in := sin(u * PI * 0.5)
		var fade_out := cos(u * PI * 0.5)
		_bgm_player.volume_db = target_db + linear_to_db(maxf(fade_in, 0.001))
		if _bgm_fade_player and _bgm_fade_player.playing:
			_bgm_fade_player.volume_db = target_db + linear_to_db(maxf(fade_out, 0.001))
		if _bgm_crossfade_timer <= 0.0:
			_bgm_player.volume_db = target_db
			if _bgm_fade_player:
				_bgm_fade_player.stop()
	elif not _bgm_muted and not _bgm_repeat and _bgm_player.stream:
		if _bgm_player.playing:
			var len_s := _bgm_player.stream.get_length()
			var pos_s := _bgm_player.get_playback_position()
			if len_s > BGM_CROSSFADE_DURATION + 1.0 and (len_s - pos_s) <= BGM_CROSSFADE_DURATION:
				_next_track(false)
		else:
			_next_track(false)

func _next_track(announce: bool = true) -> void:
	_play_track(_bgm_track_idx + 1, announce)

func next_track(announce: bool = false) -> void:
	_play_track(_bgm_track_idx + 1, announce)

func prev_track(announce: bool = false) -> void:
	_play_track(_bgm_track_idx - 1, announce)

func get_current_track_label() -> String:
	if BGM_TRACKS.is_empty():
		return "--"
	return "%02d" % (posmod(_bgm_track_idx, BGM_TRACKS.size()) + 1)

func get_current_track_name() -> String:
	if BGM_TRACKS.is_empty():
		return ""
	return String(BGM_TRACKS[posmod(_bgm_track_idx, BGM_TRACKS.size())]["name"])

func get_current_track_time_label() -> String:
	if not _bgm_player or not _bgm_player.stream:
		return "00:00"
	var pos_s := maxi(0, int(_bgm_player.get_playback_position()))
	return "%02d:%02d" % [pos_s / 60, pos_s % 60]

func seek_current_track(delta_sec: float) -> void:
	if not _bgm_player or not _bgm_player.stream:
		return
	var len_s := _bgm_player.stream.get_length()
	if len_s <= 0.1:
		return
	var target := clampf(_bgm_player.get_playback_position() + delta_sec, 0.0, maxf(0.0, len_s - 0.1))
	_bgm_player.seek(target)

func _toggle_mute() -> void:
	var any_on := (not _bgm_muted) or (not _sfx_muted)
	set_music_enabled(not any_on)
	set_sfx_enabled(not any_on)

func reset_course() -> void:
	_reset_gates_only()
	if _ship:
		_ship.global_position = Vector3.ZERO
		_ship.transform.basis = Basis.IDENTITY
		_ship.set("velocity", Vector3.ZERO)
		_ship.set("_roll_velocity", 0.0)
		_ship.set("_boost_timer", 0.0)
		_ship.set("_boost_strength", 0.0)
		_ship.set("_boost_cooldown_timer", 0.0)
		_ship.set("_jump_timer", 0.0)
		_ship.set("_jump_arming", false)
		_ship.set("_jump_arm_timer", 0.0)
		_ship.set("_jump_holding", false)
		_ship.set("_jump_hold_time", 0.0)
		_ship.set("_jump_cooldown_timer", 0.0)
		_prev_ship_pos = Vector3.ZERO
		_has_prev_ship_pos = true
	_show_vector_banner("GATES RESET", 3.7)
	if _sfx:
		_sfx.play("reset", -9.0)

func _reset_gates_only() -> void:
	_next_gate_idx = 0
	_course_reset_timer = -1.0
	_timer_running = false
	_run_start_usec = 0
	_run_time = 0.0
	_gate_pulses.clear()
	for g in _gates:
		g["cleared"] = false
		g["flash"] = 0.0

func get_run_time() -> float:
	return _run_time

func get_best_time() -> float:
	return _best_time

func is_timer_running() -> bool:
	return _timer_running

func _load_best_time() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		_best_time = float(cfg.get_value("records", "best_time", -1.0))

func _save_best_time() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("records", "best_time", _best_time)
	cfg.save(SAVE_PATH)

func get_gate_progress() -> Vector2i:
	return Vector2i(_next_gate_idx, _gates.size())

func get_distance_to_next_gate() -> float:
	if not _ship or _next_gate_idx >= _gates.size():
		return -1.0
	return _ship.global_position.distance_to(_gates[_next_gate_idx]["pos"])

func get_aim_assist_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	var wp := StarMap.get_active_waypoint()
	if not wp.is_empty():
		targets.append(wp["world_pos"])
	if _next_gate_idx < _gates.size():
		targets.append(_gates[_next_gate_idx]["pos"])
	targets.append(FAR_CLUSTER_OFFSET)
	return targets

const VEGA_ORBIT_EULER := Vector3(-0.35, 0.0, -0.4)

func get_gravity_sources() -> Array[Dictionary]:
	var sources: Array[Dictionary] = []
	var vega_pos := StarMap.get_node_world_pos("VEGA", FAR_CLUSTER_OFFSET)
	if vega_pos != Vector3.ZERO:
		var orbit_normal := Basis.from_euler(VEGA_ORBIT_EULER).y.normalized()
		# Exact circular orbit at top impulse speed (45 m/s) lies RIGHT on the dashed r = 260m ring:
		#   mu = v^2 * r = 45^2 * 260 = 526,500
		sources.append({"name": "VEGA", "pos": vega_pos, "mu": 526500.0, "min_r": 140.0, "max_r": 2500.0, "orbit_r": 260.0, "orbit_normal": orbit_normal})
	var reg_pos := StarMap.get_node_world_pos("REGULUS", FAR_CLUSTER_OFFSET)
	if reg_pos != Vector3.ZERO:
		sources.append({"name": "REGULUS", "pos": reg_pos, "mu": 729000.0, "min_r": 185.0, "max_r": 3200.0, "orbit_r": 360.0, "orbit_normal": Vector3.UP})
	for cs in _catalog_star_nodes:
		var sr: float = float(cs["radius"])
		var orb_r: float = sr * 2.25
		var min_r: float = sr * 1.15
		sources.append({
			"name": String(cs["name"]),
			"pos": cs["world_pos"],
			"mu": 45.0 * 45.0 * orb_r,
			"min_r": min_r,
			"max_r": maxf(sr * 18.0, 2800.0),
			"orbit_r": orb_r,
			"orbit_normal": Vector3.UP,
		})
	return sources

func get_palette_name() -> String:
	return _active_palette.palette_name if _active_palette else ""

func get_palette_index() -> int:
	return _palette_idx

func get_palette_names() -> Array[String]:
	var names: Array[String] = []
	for p in _palettes:
		names.append(p.palette_name)
	return names

func get_active_palette() -> VectorscopePalette:
	return _active_palette

func select_palette(idx: int) -> void:
	if _palettes.is_empty():
		return
	_palette_idx = posmod(idx, _palettes.size())
	_active_palette = _palettes[_palette_idx]
	_apply_palette()

func set_palette_color(role: String, color: Color) -> void:
	if not _active_palette:
		return
	match role:
		"background": _active_palette.background = color
		"primary": _active_palette.primary = color
		"secondary": _active_palette.secondary = color
		"accent": _active_palette.accent = color
		"quaternary": _active_palette.quaternary = color
		"grid": _active_palette.grid = color
		"text": _active_palette.text = color
	_apply_palette()

func get_renderer() -> VectorscopeRenderer:
	return _renderer

func get_beam_material() -> ShaderMaterial:
	return _renderer.get_beam_material() if _renderer else null

func get_crt_material() -> ShaderMaterial:
	if _crt_overlay and _crt_overlay.material is ShaderMaterial:
		return _crt_overlay.material as ShaderMaterial
	return null

func reset_look_defaults() -> void:
	_palettes = VectorscopePalette.get_builtins()
	_active_palette = _palettes[_palette_idx]
	persistence = 0.0
	star_count = 2000
	star_intensity = 1.1
	star_variance = 0.6
	star_color_variance = 0.4
	_init_stars()
	_configure_shaders()
	_apply_palette()
	set_gpu_star_beam_param("base_line_width", 2.5)
	set_gpu_star_beam_param("core_intensity", 1.35)
	set_gpu_star_beam_param("halo_intensity", 0.6)
	set_gpu_star_beam_param("occluded_brightness", 0.4)
	set_gpu_star_beam_param("occluded_alpha", 1.0)
	set_gpu_star_beam_param("cap_scale", 0.06)
	set_gpu_star_beam_param("min_px_atten", 0.62)
	set_gpu_star_beam_param("dist_atten_scale", 0.72)

func set_persistence(v: float) -> void:
	persistence = clampf(v, 0.0, 0.96)

func get_persistence() -> float:
	return persistence

func _get_target_vp_size() -> Vector2i:
	var raw := Vector2i(1280, 720)
	var win := get_window()
	if win and win.size.x > 0 and win.size.y > 0:
		raw = win.size
	else:
		var r := Vector2i(get_viewport().get_visible_rect().size)
		if r.x >= 1 and r.y >= 1:
			raw = r
	# Cap internal SubViewport height to prevent WebGL2/HiDPI fullscreen fill-rate cliffs
	# (RGBA16F HDR + CRT mipmap bloom scales quadratically with pixel count).
	var max_h := 1080
	if raw.y > max_h:
		var vp_scale := float(max_h) / float(raw.y)
		return Vector2i(maxi(1, int(round(raw.x * vp_scale))), max_h)
	return raw

func _setup_persistence_buffers() -> void:
	var persist_shader: Shader = load("res://shaders/phosphor_persist.gdshader")
	var init_size := _get_target_vp_size()
	_last_vp_size = init_size

	if _beam_vp:
		_beam_vp.size = init_size
		_beam_vp.use_hdr_2d = true

	var pair_a := _create_persist_vp("PersistA", init_size, persist_shader)
	_persist_vp_a = pair_a["vp"]
	_persist_mat_a = pair_a["mat"]

	var pair_b := _create_persist_vp("PersistB", init_size, persist_shader)
	_persist_vp_b = pair_b["vp"]
	_persist_mat_b = pair_b["mat"]

	_persist_mat_a.set_shader_parameter("current_tex", _beam_vp.get_texture())
	_persist_mat_a.set_shader_parameter("prev_tex", _persist_vp_b.get_texture())
	_persist_mat_b.set_shader_parameter("current_tex", _beam_vp.get_texture())
	_persist_mat_b.set_shader_parameter("prev_tex", _persist_vp_a.get_texture())

	if _beam_display:
		_beam_display.texture = _persist_vp_a.get_texture()

func _create_persist_vp(vp_name: String, vp_size: Vector2i, shader: Shader) -> Dictionary:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = vp_size
	vp.use_hdr_2d = true
	vp.transparent_bg = false
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)

	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	vp.add_child(rect)
	return {"vp": vp, "mat": mat, "rect": rect}

func _sync_viewport_sizes(vp_size_i: Vector2i) -> void:
	if vp_size_i.x < 1 or vp_size_i.y < 1 or vp_size_i == _last_vp_size:
		return
	_last_vp_size = vp_size_i
	if _beam_vp:
		_beam_vp.size = vp_size_i
	if _gpu_vp:
		_gpu_vp.size = vp_size_i
	if _persist_vp_a:
		_persist_vp_a.size = vp_size_i
	if _persist_vp_b:
		_persist_vp_b.size = vp_size_i

func get_palette_text_color() -> Color:
	return _active_palette.text if _active_palette else Color.WHITE

func get_palette_primary_color() -> Color:
	return _active_palette.primary if _active_palette else Color.CYAN

func get_palette_accent_color() -> Color:
	return _active_palette.accent if _active_palette else Color(1.0, 0.45, 0.08, 1.0)

func get_gpu_star_beam_material() -> ShaderMaterial:
	return _regulus_beam_mat

func set_gpu_star_beam_param(param: String, value: float) -> void:
	for mat in [_regulus_beam_mat, _vega_beam_mat, _catalog_stars_beam_mat]:
		if mat:
			mat.set_shader_parameter(param, value)
			var np := mat.next_pass as ShaderMaterial
			if np:
				np.set_shader_parameter(param, value)

func _configure_shaders() -> void:
	# User-tuned Jordan 4 look defaults
	if _renderer:
		_renderer.base_line_width = 0.5
		_renderer.depth_fade_enabled = true
		_renderer.depth_fade_min = 0.14
		_renderer.wobble_amount = 0.15
		_renderer.occluded_brightness = 0.26
		_renderer.occluded_alpha = 1.0
		_renderer.smooth_join_scale = 0.0
		var bm := _renderer.get_beam_material()
		if bm:
			bm.set_shader_parameter("core_intensity", 2.5)
			bm.set_shader_parameter("halo_intensity", 0.5)
			bm.set_shader_parameter("core_sharpness", 3.8)
			bm.set_shader_parameter("halo_falloff", 2.25)
			bm.set_shader_parameter("hot_core_mix", 0.62)
			bm.set_shader_parameter("flicker_amount", 0.1)
			bm.set_shader_parameter("cool_shift_strength", 0.0)
			bm.set_shader_parameter("back_dim_strength", 0.95)

	if _crt_overlay and _crt_overlay.material is ShaderMaterial:
		var cm := _crt_overlay.material as ShaderMaterial
		# Use mipmap-free Gaussian bloom strictly on WebGL2 to avoid 4K fullscreen glGenerateMipmap stalls
		if OS.has_feature("web"):
			var web_shader: Shader = load("res://shaders/crt_post_web.gdshader")
			if web_shader:
				cm.shader = web_shader
		cm.set_shader_parameter("scanline_strength", 0.0)
		cm.set_shader_parameter("scanline_density", 360.0)
		cm.set_shader_parameter("aberration", 0.002)
		cm.set_shader_parameter("grain_strength", 0.08)
		cm.set_shader_parameter("bloom_lift", 0.51)
		cm.set_shader_parameter("vignette_strength", 0.45)

func _apply_palette() -> void:
	if _bg_rect and _active_palette:
		_bg_rect.color = _active_palette.background
		RenderingServer.set_default_clear_color(_active_palette.background)

func _physics_process(delta: float) -> void:
	if not _ship or _is_paused:
		return
	_update_gates(delta)

func _process(delta: float) -> void:
	if not _is_paused:
		_time += delta
		var cur_streak := float(_ship.get_jump_streak()) if (_ship and _ship.has_method("get_jump_streak")) else 0.0
		if cur_streak > 0.01:
			_warp_scroll += delta * lerpf(0.8, 7.5, cur_streak)
		else:
			_warp_scroll = 0.0
	_update_bgm_crossfade(maxf(delta, 0.016))
	if not _renderer or not _ship or not _active_palette:
		return

	var logical_size := get_viewport().get_visible_rect().size
	var actual_size := _get_target_vp_size()
	_sync_viewport_sizes(actual_size)
	var vp_size := Vector2(actual_size)
	var scale_factor := clampf(vp_size.y / 720.0, 0.5, 4.0)
	if logical_size.y > 0.0 and _beam_vp:
		_beam_vp.canvas_transform = Transform2D.IDENTITY

	if _crt_overlay and _crt_overlay.material is ShaderMaterial:
		var cm := _crt_overlay.material as ShaderMaterial
		cm.set_shader_parameter("time_sec", _time)
		cm.set_shader_parameter("res_scale", scale_factor)

	var cam_xform: Transform3D = _ship.get_camera_transform()
	var fov: float = 72.0
	var cam: Camera3D = _ship.get_camera()
	if cam:
		fov = cam.fov

	# Sync GPU viewport camera (active for VEGA's ghost well, REGULUS's GPU icosphere, OR benchmark sliders)
	if _gpu_vp and not _star_map_open:
		var vega_pos := StarMap.get_node_world_pos("VEGA", FAR_CLUSTER_OFFSET)
		var near_vega := vega_pos != Vector3.ZERO and _ship.global_position.distance_to(vega_pos) < 60000.0
		var reg_pos := StarMap.get_node_world_pos("REGULUS", FAR_CLUSTER_OFFSET)
		var near_regulus := reg_pos != Vector3.ZERO and _ship.global_position.distance_to(reg_pos) < 60000.0
		var gpu_active := gpu_instanced_icos > 0 or gpu_mesh_tris > 0 or near_vega or near_regulus or (_catalog_stars_mmi != null and not _catalog_star_nodes.is_empty())
		_gpu_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if gpu_active else SubViewport.UPDATE_DISABLED
		if _gpu_display:
			_gpu_display.visible = gpu_active
		if _vega_well_mesh_inst:
			_vega_well_mesh_inst.visible = false
		if _vega_ico_mmi:
			_vega_ico_mmi.visible = near_vega
			if near_vega and _vega_ico_mmi.multimesh and _vega_ico_mmi.multimesh.instance_count > 0:
				var vega_xf := Transform3D(Basis.from_euler(Vector3(0.18, _time * 0.06, 0.0)).scaled(Vector3.ONE * 120.0), vega_pos)
				_vega_ico_mmi.multimesh.set_instance_transform(0, vega_xf)
				var v_col := _active_palette.accent
				_vega_ico_mmi.multimesh.set_instance_custom_data(0, Color(v_col.r, v_col.g, v_col.b, 1.0))
		if _regulus_ico_mmi:
			_regulus_ico_mmi.visible = near_regulus
			if near_regulus and _regulus_ico_mmi.multimesh and _regulus_ico_mmi.multimesh.instance_count > 0:
				var reg_xf := Transform3D(Basis.from_euler(Vector3(0.24, _time * 0.045, 0.12)).scaled(Vector3.ONE * 155.0), reg_pos)
				_regulus_ico_mmi.multimesh.set_instance_transform(0, reg_xf)
				var reg_col := _active_palette.text.lerp(_active_palette.secondary, 0.35)
				_regulus_ico_mmi.multimesh.set_instance_custom_data(0, Color(reg_col.r, reg_col.g, reg_col.b, 1.0))
		if _gpu_cam and gpu_active:
			_gpu_cam.global_transform = cam_xform
			_gpu_cam.fov = fov
		if _gpu_beam_mat and (gpu_instanced_icos > 0 or near_regulus):
			_gpu_beam_mat.set_shader_parameter("time_sec", _time)
		if _regulus_beam_mat and near_regulus:
			_regulus_beam_mat.set_shader_parameter("time_sec", _time)
		if _vega_beam_mat and near_vega:
			_vega_beam_mat.set_shader_parameter("time_sec", _time)
		if _catalog_stars_mmi and _catalog_stars_mmi.multimesh and not _catalog_star_nodes.is_empty():
			_catalog_stars_mmi.visible = true
			var c_mm := _catalog_stars_mmi.multimesh
			for ci in range(_catalog_star_nodes.size()):
				var cs: Dictionary = _catalog_star_nodes[ci]
				var sr: float = float(cs["radius"])
				var spin := 0.032 + 0.012 * float(ci % 4)
				var tilt := 0.14 + 0.12 * float((ci + 1) % 3)
				var c_xf := Transform3D(Basis.from_euler(Vector3(tilt, _time * spin + float(ci) * 0.7, 0.08 * sin(float(ci)))).scaled(Vector3.ONE * sr), cs["world_pos"])
				c_mm.set_instance_transform(ci, c_xf)
			if _catalog_stars_beam_mat:
				_catalog_stars_beam_mat.set_shader_parameter("time_sec", _time)
			_gpu_beam_mat.set_shader_parameter("res_scale", scale_factor)
			_gpu_beam_mat.set_shader_parameter("base_line_width", _renderer.base_line_width)
			_gpu_beam_mat.set_shader_parameter("occluded_brightness", _renderer.occluded_brightness)
			_gpu_beam_mat.set_shader_parameter("occluded_alpha", _renderer.occluded_alpha)
			var gpu_src_bm := _renderer.get_beam_material()
			if gpu_src_bm:
				_gpu_beam_mat.set_shader_parameter("core_intensity", gpu_src_bm.get_shader_parameter("core_intensity"))
				_gpu_beam_mat.set_shader_parameter("halo_intensity", gpu_src_bm.get_shader_parameter("halo_intensity"))
				_gpu_beam_mat.set_shader_parameter("core_sharpness", gpu_src_bm.get_shader_parameter("core_sharpness"))
				_gpu_beam_mat.set_shader_parameter("halo_falloff", gpu_src_bm.get_shader_parameter("halo_falloff"))
				_gpu_beam_mat.set_shader_parameter("hot_core_mix", gpu_src_bm.get_shader_parameter("hot_core_mix"))
				_gpu_beam_mat.set_shader_parameter("flicker_amount", gpu_src_bm.get_shader_parameter("flicker_amount"))

	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		if _banner_timer <= 0.0:
			_banner_text = ""
			if not _banner_queue.is_empty():
				var nxt: Dictionary = _banner_queue.pop_front()
				_show_vector_banner(nxt["text"], float(nxt["duration"]), false)

	if _star_map_open:
		if _gpu_display:
			_gpu_display.visible = false
		if _gpu_vp:
			_gpu_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		StarMap.draw(_renderer, _active_palette, vp_size, scale_factor, _time, _ship.global_position, FAR_CLUSTER_OFFSET)
		if _beam_display and _beam_vp:
			_beam_display.texture = _beam_vp.get_texture()
		return

	_renderer.begin_camera_frame(vp_size, cam_xform, fov, 1.2, 360.0, _time, scale_factor)

	_draw_reference_grid()
	_draw_starfield(cam_xform)
	_draw_gates()
	_draw_landmarks()
	_draw_visit_star()
	_draw_regulus_star()
	_draw_catalog_stars_fx()
	_ship.draw_vectorscope(_renderer, _active_palette, _time)
	_draw_waypoint_indicator(vp_size, cam_xform, fov, scale_factor)
	if _is_paused:
		if _pause_title_visible:
			var p_col := _active_palette.text
			p_col.a = 0.95
			VectorscopeFont.draw_text_centered(
				_renderer,
				"PAUSED",
				Vector2(vp_size.x * 0.5, vp_size.y * 0.44),
				56.0 * scale_factor,
				0.64,
				0.30,
				p_col,
				1.15,
				1.0,
				0.0
			)
	else:
		_draw_vector_banner(vp_size, scale_factor)

	_renderer.end_frame()

	# Phosphor persistence ping-pong (manual F1 knob only; cleanly resets on 0 -> >0 so no stale ghosts flash)
	if persistence > 0.001 and _persist_vp_a and _persist_vp_b:
		var decay := 0.0 if not _persist_was_active else pow(persistence, maxf(delta, 0.001) * 60.0)
		_persist_was_active = true
		var write_vp: SubViewport = _persist_vp_a if not _persist_flip else _persist_vp_b
		var read_vp: SubViewport = _persist_vp_b if not _persist_flip else _persist_vp_a
		var write_mat: ShaderMaterial = _persist_mat_a if not _persist_flip else _persist_mat_b
		write_mat.set_shader_parameter("decay", decay)
		write_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		read_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _beam_display:
			_beam_display.texture = write_vp.get_texture()
		_persist_flip = not _persist_flip
	else:
		_persist_was_active = false
		if _beam_display and _beam_vp:
			_beam_display.texture = _beam_vp.get_texture()

const FAR_CLUSTER_OFFSET := Vector3(0.0, 0.0, -50000.0)

var _drawn_beacon_labels: Array[Vector2] = []

func _draw_waypoint_indicator(vp_size: Vector2, cam_xform: Transform3D, fov_deg: float, scale_factor: float) -> void:
	_drawn_beacon_labels.clear()
	var wp := StarMap.get_active_waypoint()
	var has_wp := not wp.is_empty()
	var wp_pos: Vector3 = wp["world_pos"] if has_wp else Vector3.ZERO
	if has_wp:
		var wp_col := _active_palette.accent if String(wp["role"]) == "accent" else _active_palette.quaternary
		var wp_name := String(wp.get("name", "")).to_upper()
		_draw_beacon_indicator(wp_pos, wp_col, vp_size, cam_xform, fov_deg, scale_factor, 1000.0, wp_name)
	if _next_gate_idx < _gates.size():
		var gate_pos: Vector3 = _gates[_next_gate_idx]["pos"]
		if not has_wp or wp_pos.distance_to(gate_pos) > 1500.0:
			_draw_beacon_indicator(gate_pos, _active_palette.quaternary, vp_size, cam_xform, fov_deg, scale_factor, 10000.0)

func _draw_beacon_indicator(
	target_pos: Vector3,
	base_col: Color,
	vp_size: Vector2,
	cam_xform: Transform3D,
	fov_deg: float,
	scale_factor: float,
	on_screen_dist_threshold: float = 10000.0,
	label_name: String = ""
) -> void:
	var dist := _ship.global_position.distance_to(target_pos)
	var cam_local: Vector3 = cam_xform.affine_inverse() * target_pos
	var z_fwd: float = -cam_local.z
	var center := vp_size * 0.5
	var focal_px := (vp_size.y * 0.5) / maxf(tan(deg_to_rad(fov_deg * 0.5)), 0.001)
	var margin := 52.0 * scale_factor

	var dir_2d := Vector2(cam_local.x, -cam_local.y)
	var sx := center.x
	var sy := center.y
	var is_on_screen := false
	if z_fwd > 0.2:
		sx = center.x + (cam_local.x / z_fwd) * focal_px
		sy = center.y - (cam_local.y / z_fwd) * focal_px
		if sx >= margin and sx <= vp_size.x - margin and sy >= margin and sy <= vp_size.y - margin:
			is_on_screen = true
		dir_2d = Vector2(sx - center.x, sy - center.y)

	var pulse := 0.85 + 0.15 * sin(_time * 6.0)
	var col := base_col
	col.a = pulse
	var dist_text := ("%.1fKM" % (dist / 1000.0)) if dist >= 10000.0 else ("%dM" % int(round(dist)))

	if is_on_screen:
		if dist <= on_screen_dist_threshold:
			return
		# Far-range on-screen locator: open 'V' right above the distant target with distance readout
		var target_pt := Vector2(sx, sy)
		var os_sz := 11.0 * scale_factor
		var os_tip := target_pt + Vector2(0.0, -6.0 * scale_factor)
		var os_wing_l := os_tip + Vector2(-os_sz * 0.72, -os_sz * 0.95)
		var os_wing_r := os_tip + Vector2(os_sz * 0.72, -os_sz * 0.95)
		_renderer.add_segment_2d(os_tip, os_wing_l, col, 1.0)
		_renderer.add_segment_2d(os_tip, os_wing_r, col, 1.0)

		var os_lbl_col := _active_palette.text
		os_lbl_col.a = 0.88 * pulse
		var lbl_pos := os_tip + Vector2(0.0, -22.0 * scale_factor)
		for prev_pt in _drawn_beacon_labels:
			if absf(lbl_pos.x - prev_pt.x) < 68.0 * scale_factor and absf(lbl_pos.y - prev_pt.y) < 16.0 * scale_factor:
				lbl_pos.y = prev_pt.y - 16.0 * scale_factor
		_drawn_beacon_labels.append(lbl_pos)
		VectorscopeFont.draw_text_centered(
			_renderer,
			dist_text,
			lbl_pos,
			11.0 * scale_factor,
			0.62,
			0.22,
			os_lbl_col,
			0.72,
			1.0,
			0.0
		)
		if label_name != "":
			var name_col := Color(_active_palette.accent.r, _active_palette.accent.g, _active_palette.accent.b, 0.9 * pulse)
			VectorscopeFont.draw_text_centered(
				_renderer,
				label_name,
				lbl_pos + Vector2(0.0, -14.0 * scale_factor),
				8.0 * scale_factor,
				0.62,
				0.22,
				name_col,
				0.62,
				1.0,
				0.0
			)
		return

	if dir_2d.length_squared() < 0.001:
		dir_2d = Vector2.UP
	dir_2d = dir_2d.normalized()

	# Intersect ray from screen center with padded rectangular screen border
	var half_w := maxf(center.x - margin, 10.0)
	var half_h := maxf(center.y - margin, 10.0)
	var tx := half_w / maxf(absf(dir_2d.x), 0.0001)
	var ty := half_h / maxf(absf(dir_2d.y), 0.0001)
	var edge_pt := center + dir_2d * minf(tx, ty)

	var perp := Vector2(-dir_2d.y, dir_2d.x)

	# Minimalist open vector chevron ('V') pointing toward the offscreen target
	var sz := 14.0 * scale_factor
	var tip := edge_pt + dir_2d * (sz * 0.9)
	var wing_l := edge_pt - dir_2d * (sz * 0.55) + perp * (sz * 0.72)
	var wing_r := edge_pt - dir_2d * (sz * 0.55) - perp * (sz * 0.72)

	_renderer.add_segment_2d(tip, wing_l, col, 1.05)
	_renderer.add_segment_2d(tip, wing_r, col, 1.05)

	# Distance readout tucked slightly inward from the chevron
	var label_pt := edge_pt - dir_2d * (28.0 * scale_factor)
	var lbl_col := _active_palette.text
	lbl_col.a = 0.85 * pulse
	VectorscopeFont.draw_text_centered(
		_renderer,
		dist_text,
		label_pt,
		11.0 * scale_factor,
		0.62,
		0.22,
		lbl_col,
		0.72,
		1.0,
		0.0
	)

func set_star_count(count: int) -> void:
	star_count = clampi(count, 20, 3500)
	_init_stars()

func set_extra_landmarks(count: int) -> void:
	extra_landmarks = clampi(count, 0, 120)
	_init_stress_landmarks()

func set_extra_icosahedrons(count: int) -> void:
	extra_icosahedrons = clampi(count, 0, 3000)
	_init_stress_icosahedrons()

func set_gpu_instanced_icos(count: int) -> void:
	gpu_instanced_icos = clampi(count, 0, 3000)
	_rebuild_gpu_instanced_icos()

func set_gpu_mesh_tris(tris: int) -> void:
	gpu_mesh_tris = clampi(tris, 0, 100000)
	_rebuild_gpu_single_mesh()

func _setup_gpu_benchmark() -> void:
	if not _gpu_vp:
		return
	var init_size := _get_target_vp_size()
	_gpu_vp.size = init_size
	_gpu_vp.use_hdr_2d = true
	_gpu_vp.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("web") else Viewport.MSAA_4X
	if _gpu_display:
		_gpu_display.texture = _gpu_vp.get_texture()
		_gpu_display.visible = false

	_gpu_line_mat = ShaderMaterial.new()
	_gpu_line_mat.shader = load("res://shaders/vectorscope_gpu_line.gdshader")
	_gpu_line_mat.set_shader_parameter("intensity", 1.35)

	_gpu_beam_mat = ShaderMaterial.new()
	_gpu_beam_mat.shader = load("res://shaders/vectorscope_beam_3d.gdshader")

	var huge_aabb := AABB(Vector3(-1000000.0, -1000000.0, -1000000.0), Vector3(2000000.0, 2000000.0, 2000000.0))
	_gpu_ico_mmi = MultiMeshInstance3D.new()
	_gpu_ico_mmi.name = "GpuInstancedIcos"
	_gpu_ico_mmi.material_override = _gpu_beam_mat
	_gpu_ico_mmi.custom_aabb = huge_aabb
	_gpu_vp.add_child(_gpu_ico_mmi)

	_gpu_single_mesh_inst = MeshInstance3D.new()
	_gpu_single_mesh_inst.name = "GpuSingleMesh"
	_gpu_single_mesh_inst.material_override = _gpu_line_mat
	_gpu_single_mesh_inst.custom_aabb = huge_aabb
	_gpu_single_mesh_inst.position = Vector3(0.0, 14.0, -75.0)
	_gpu_vp.add_child(_gpu_single_mesh_inst)

	# Silky high-density GPU moire ghost gravity-well funnel underneath VEGA (1 draw call!)
	var vega_well_mat := ShaderMaterial.new()
	vega_well_mat.shader = load("res://shaders/vectorscope_gpu_line.gdshader")
	vega_well_mat.set_shader_parameter("intensity", 1.15)
	_vega_well_mesh_inst = MeshInstance3D.new()
	_vega_well_mesh_inst.name = "VegaGravityWell"
	_vega_well_mesh_inst.material_override = vega_well_mat
	_vega_well_mesh_inst.custom_aabb = huge_aabb
	_vega_well_mesh_inst.position = StarMap.get_node_world_pos("VEGA", FAR_CLUSTER_OFFSET)
	_vega_well_mesh_inst.mesh = _build_vega_ghost_well_mesh()
	_gpu_vp.add_child(_vega_well_mesh_inst)

	_build_regulus_icosphere(2)
	var reg_pos := StarMap.get_node_world_pos("REGULUS", FAR_CLUSTER_OFFSET)
	if reg_pos != Vector3.ZERO:
		if _gpu_cam:
			_gpu_cam.far = 120000.0
		var reg_mm := MultiMesh.new()
		reg_mm.transform_format = MultiMesh.TRANSFORM_3D
		reg_mm.use_custom_data = true
		reg_mm.mesh = _build_regulus_ico_gpu_mesh(1.0, 7)
		reg_mm.instance_count = 1
		reg_mm.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 155.0), reg_pos))
		var init_reg_col := _active_palette.text.lerp(_active_palette.secondary, 0.35)
		reg_mm.set_instance_custom_data(0, Color(init_reg_col.r, init_reg_col.g, init_reg_col.b, 1.0))
		_regulus_beam_mat = _gpu_beam_mat.duplicate() as ShaderMaterial
		_regulus_beam_mat.shader = load("res://shaders/vectorscope_beam_mix.gdshader")
		_regulus_beam_mat.render_priority = -10 # Strictly BEFORE front pass in gl_compatibility!
		_regulus_beam_mat.set_shader_parameter("base_line_width", 2.5)
		_regulus_beam_mat.set_shader_parameter("core_intensity", 1.35)
		_regulus_beam_mat.set_shader_parameter("halo_intensity", 0.6)
		_regulus_beam_mat.set_shader_parameter("min_px_atten", 0.62)
		_regulus_beam_mat.set_shader_parameter("dist_atten_scale", 0.72)
		_regulus_beam_mat.set_shader_parameter("flicker_amount", 0.0)
		_regulus_beam_mat.set_shader_parameter("cap_scale", 0.06)
		_regulus_beam_mat.set_shader_parameter("occluded_brightness", 0.4)
		_regulus_beam_mat.set_shader_parameter("pass_mode", -1.0) # Back hemisphere pass first
		var reg_front := _regulus_beam_mat.duplicate() as ShaderMaterial
		reg_front.render_priority = 10 # Strictly ON TOP of back pass
		reg_front.set_shader_parameter("pass_mode", 1.0)
		_regulus_beam_mat.next_pass = reg_front
		_regulus_ico_mmi = MultiMeshInstance3D.new()
		_regulus_ico_mmi.name = "RegulusIcosphere"
		_regulus_ico_mmi.material_override = _regulus_beam_mat
		_regulus_ico_mmi.custom_aabb = huge_aabb
		_regulus_ico_mmi.multimesh = reg_mm
		_gpu_vp.add_child(_regulus_ico_mmi)

		# VEGA — matching GPU phosphor-beam star in pure warm amber (1 draw call, locked 60 FPS!)
		var vega_pos := StarMap.get_node_world_pos("VEGA", FAR_CLUSTER_OFFSET)
		if vega_pos != Vector3.ZERO:
			var vega_mm := MultiMesh.new()
			vega_mm.transform_format = MultiMesh.TRANSFORM_3D
			vega_mm.use_custom_data = true
			vega_mm.mesh = reg_mm.mesh
			vega_mm.instance_count = 1
			vega_mm.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 120.0), vega_pos))
			var init_v_col := _active_palette.accent
			vega_mm.set_instance_custom_data(0, Color(init_v_col.r, init_v_col.g, init_v_col.b, 1.0))
			_vega_beam_mat = _regulus_beam_mat.duplicate() as ShaderMaterial
			_vega_beam_mat.render_priority = -10
			var vega_front := _vega_beam_mat.duplicate() as ShaderMaterial
			vega_front.render_priority = 10
			vega_front.set_shader_parameter("pass_mode", 1.0)
			_vega_beam_mat.next_pass = vega_front
			_vega_ico_mmi = MultiMeshInstance3D.new()
			_vega_ico_mmi.name = "VegaIcosphere"
			_vega_ico_mmi.material_override = _vega_beam_mat
			_vega_ico_mmi.custom_aabb = huge_aabb
			_vega_ico_mmi.multimesh = vega_mm
			_gpu_vp.add_child(_vega_ico_mmi)

		# Remaining 24 real catalog stars in ONE single GPU MultiMesh draw call!
		# Each star uses its approximate H-R main-sequence / giant-branch radius & spectral color.
		_catalog_star_nodes = StarMap.get_catalog_star_nodes(FAR_CLUSTER_OFFSET)
		if not _catalog_star_nodes.is_empty():
			var cat_mm := MultiMesh.new()
			cat_mm.transform_format = MultiMesh.TRANSFORM_3D
			cat_mm.use_custom_data = true
			cat_mm.mesh = reg_mm.mesh
			cat_mm.instance_count = _catalog_star_nodes.size()
			for ci in range(_catalog_star_nodes.size()):
				var cs: Dictionary = _catalog_star_nodes[ci]
				var sr: float = float(cs["radius"])
				var cc: Color = cs["color"]
				cat_mm.set_instance_transform(ci, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sr), cs["world_pos"]))
				cat_mm.set_instance_custom_data(ci, Color(cc.r, cc.g, cc.b, 1.0))
			_catalog_stars_beam_mat = _regulus_beam_mat.duplicate() as ShaderMaterial
			_catalog_stars_beam_mat.render_priority = -10
			var cat_front := _catalog_stars_beam_mat.duplicate() as ShaderMaterial
			cat_front.render_priority = 10
			cat_front.set_shader_parameter("pass_mode", 1.0)
			_catalog_stars_beam_mat.next_pass = cat_front
			_catalog_stars_mmi = MultiMeshInstance3D.new()
			_catalog_stars_mmi.name = "CatalogStarsIcospheres"
			_catalog_stars_mmi.material_override = _catalog_stars_beam_mat
			_catalog_stars_mmi.custom_aabb = huge_aabb
			_catalog_stars_mmi.multimesh = cat_mm
			_gpu_vp.add_child(_catalog_stars_mmi)

func _build_vega_ghost_well_mesh() -> ArrayMesh:
	var rings := 48
	var segs := 96
	var r_inner := 110.0
	var r_outer := 760.0
	var line_verts := PackedVector3Array()
	var line_cols := PackedColorArray()
	var c_in := _active_palette.quaternary
	var c_mid := _active_palette.secondary
	var c_out := _active_palette.primary
	for r_i in range(rings):
		var u0 := float(r_i) / float(rings)
		var u1 := float(r_i + 1) / float(rings)
		var r0 := lerpf(r_inner, r_outer, pow(u0, 1.35))
		var r1 := lerpf(r_inner, r_outer, pow(u1, 1.35))
		var y0 := -250.0 / (1.0 + pow(r0 / 150.0, 1.4)) - 85.0
		var y1 := -250.0 / (1.0 + pow(r1 / 150.0, 1.4)) - 85.0
		var col0 := c_in.lerp(c_mid, clampf(u0 * 1.4, 0.0, 1.0)).lerp(c_out, u0 * u0 * 0.7)
		var col1 := c_in.lerp(c_mid, clampf(u1 * 1.4, 0.0, 1.0)).lerp(c_out, u1 * u1 * 0.7)
		col0.a = lerpf(0.24, 0.03, u0)
		col1.a = lerpf(0.24, 0.03, u1)
		for s in range(segs):
			var a0 := TAU * float(s) / float(segs)
			var a1 := TAU * float(s + 1) / float(segs)
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			# Radial + ring + diagonal creates that signature ethereal moire ghost funnel
			line_verts.append(p00); line_verts.append(p10); line_cols.append(col0); line_cols.append(col1)
			line_verts.append(p10); line_verts.append(p11); line_cols.append(col1); line_cols.append(col1)
			line_verts.append(p00); line_verts.append(p11); line_cols.append(col0); line_cols.append(col1)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = line_verts
	arr[Mesh.ARRAY_COLOR] = line_cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
	return mesh

func _build_unit_ico_beam_mesh() -> ArrayMesh:
	var topo := VectorscopeGeometry._get_ico_topo()
	var v: Array[Vector3] = topo["verts"]
	var f_normals: Array[Vector3] = topo["face_normals"]
	var edges: Array[Vector2i] = topo["edges"]
	var edge_faces: Array[Vector2i] = topo["edge_faces"]

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()

	for ei in range(edges.size()):
		var e: Vector2i = edges[ei]
		var ef: Vector2i = edge_faces[ei]
		var a: Vector3 = v[e.x]
		var b: Vector3 = v[e.y]
		var n0: Vector3 = f_normals[ef.x]
		var n1: Vector3 = f_normals[ef.y]
		# Pack n1 as exact raw floats (no sRGB conversion!): UV2 = (n1.x, n1.y), tangent.w = sign(n1.z)
		var n1_xy := Vector2(n1.x, n1.y)
		var n1_z_sign := -1.0 if n1.z < 0.0 else 1.0
		var base := ei * 4

		# 4 quad corners: (end -1/-1, -1/+1, +1/+1, +1/-1)
		verts.append(a); norms.append(b); uvs.append(Vector2(-1.0, -1.0)); uv2s.append(n1_xy)
		verts.append(a); norms.append(b); uvs.append(Vector2(-1.0, 1.0));  uv2s.append(n1_xy)
		verts.append(b); norms.append(a); uvs.append(Vector2(1.0, 1.0));   uv2s.append(n1_xy)
		verts.append(b); norms.append(a); uvs.append(Vector2(1.0, -1.0));  uv2s.append(n1_xy)
		for _k in range(4):
			tangents.append(n0.x); tangents.append(n0.y); tangents.append(n0.z); tangents.append(n1_z_sign)

		indices.append(base); indices.append(base + 1); indices.append(base + 2)
		indices.append(base); indices.append(base + 2); indices.append(base + 3)

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TANGENT] = tangents
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _rebuild_gpu_instanced_icos() -> void:
	if not _gpu_ico_mmi:
		return
	if gpu_instanced_icos <= 0:
		_gpu_ico_mmi.multimesh = null
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.use_custom_data = true
	mm.mesh = _build_unit_ico_beam_mesh()
	mm.instance_count = gpu_instanced_icos

	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var cols: Array[Color] = [_active_palette.secondary, _active_palette.accent, _active_palette.quaternary]
	for i in range(gpu_instanced_icos):
		var pos := Vector3(
			rng.randf_range(-160.0, 160.0),
			rng.randf_range(-90.0, 90.0),
			rng.randf_range(-280.0, 140.0)
		)
		var rot := Vector3(rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0))
		var r_sz := rng.randf_range(3.5, 11.0)
		var inst_basis := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))).scaled(Vector3.ONE * r_sz)
		mm.set_instance_transform(i, Transform3D(inst_basis, pos))
		var c: Color = cols[rng.randi() % cols.size()]
		mm.set_instance_custom_data(i, Color(c.r, c.g, c.b, 1.0))
	_gpu_ico_mmi.multimesh = mm

func _rebuild_gpu_single_mesh() -> void:
	if not _gpu_single_mesh_inst:
		return
	if gpu_mesh_tris <= 0:
		_gpu_single_mesh_inst.mesh = null
		return
	# Single high-density regular polygon / radial disk mesh with exactly ~gpu_mesh_tris triangles
	var tri_count := maxi(gpu_mesh_tris, 3)
	var rings := maxi(int(sqrt(float(tri_count) / 4.0)), 2)
	var segs := maxi(int(float(tri_count) / float(rings * 2)), 6)
	var radius := 38.0
	var line_verts := PackedVector3Array()
	var line_cols := PackedColorArray()
	var c_in := _active_palette.quaternary
	var c_out := _active_palette.secondary
	for r_i in range(rings):
		var r0 := radius * (float(r_i) / float(rings))
		var r1 := radius * (float(r_i + 1) / float(rings))
		var z0 := sin(float(r_i) / float(rings) * PI) * 8.0
		var z1 := sin(float(r_i + 1) / float(rings) * PI) * 8.0
		var col0 := c_in.lerp(c_out, float(r_i) / float(rings))
		var col1 := c_in.lerp(c_out, float(r_i + 1) / float(rings))
		col0.a = 0.25
		col1.a = 0.25
		for s in range(segs):
			var a0 := TAU * float(s) / float(segs)
			var a1 := TAU * float(s + 1) / float(segs)
			var p00 := Vector3(cos(a0) * r0, sin(a0) * r0, z0)
			var p10 := Vector3(cos(a0) * r1, sin(a0) * r1, z1)
			var p11 := Vector3(cos(a1) * r1, sin(a1) * r1, z1)
			# Edges of the 2 triangles in this quad cell
			line_verts.append(p00); line_verts.append(p10); line_cols.append(col0); line_cols.append(col1)
			line_verts.append(p10); line_verts.append(p11); line_cols.append(col1); line_cols.append(col1)
			line_verts.append(p00); line_verts.append(p11); line_cols.append(col0); line_cols.append(col1)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = line_verts
	arr[Mesh.ARRAY_COLOR] = line_cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
	_gpu_single_mesh_inst.mesh = mesh

func _init_stress_icosahedrons() -> void:
	_stress_icosahedrons.clear()
	if extra_icosahedrons <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var roles := ["secondary", "accent", "quat"]
	for i in range(extra_icosahedrons):
		_stress_icosahedrons.append({
			"kind": "icosa",
			"pos": Vector3(
				rng.randf_range(-160.0, 160.0),
				rng.randf_range(-90.0, 90.0),
				rng.randf_range(-280.0, 140.0)
			),
			"r": rng.randf_range(3.5, 11.0),
			"rot": Vector3(rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0)),
			"spin": Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), 0.0),
			"role": roles[rng.randi() % roles.size()],
		})

func get_segment_count() -> int:
	return _renderer.get_segment_count() if _renderer else 0

func _init_stress_landmarks() -> void:
	_stress_landmarks.clear()
	if extra_landmarks <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var kinds := ["box", "octa", "icosa", "sphere"]
	var roles := ["secondary", "accent", "quat"]
	for i in range(extra_landmarks):
		var kind: String = kinds[i % kinds.size()]
		var role: String = roles[rng.randi() % roles.size()]
		var pos := Vector3(
			rng.randf_range(-140.0, 140.0),
			rng.randf_range(-80.0, 80.0),
			rng.randf_range(-260.0, 120.0)
		)
		var rot := Vector3(rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0), rng.randf_range(0.0, 360.0))
		var spin := Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25), 0.0)
		if kind == "box":
			var sz := rng.randf_range(4.0, 14.0)
			_stress_landmarks.append({"kind": "box", "pos": pos, "size": Vector3(sz, sz * rng.randf_range(0.5, 2.0), sz), "rot": rot, "spin": spin, "role": role})
		else:
			_stress_landmarks.append({"kind": kind, "pos": pos, "r": rng.randf_range(4.0, 10.0), "rot": rot, "spin": spin, "role": role})

func _init_stars() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_stars.clear()
	_star_sizes.clear()
	_star_seeds.clear()
	_star_color_seeds.clear()
	for i in range(star_count):
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if dir.length_squared() < 0.001:
			dir = Vector3.FORWARD
		dir = dir.normalized()
		_stars.append(dir * rng.randf_range(star_radius * 0.45, star_radius))
		_star_sizes.append(rng.randf_range(0.18, 0.52))
		_star_seeds.append(rng.randf())
		_star_color_seeds.append(rng.randf())

func _init_landmarks() -> void:
	# 10-gate sweeping 3D precision flight course stretching far into space
	var gate_specs := [
		{"pos": Vector3(0.0, 0.0, -34.0), "r": 7.5},
		{"pos": Vector3(12.0, 6.0, -78.0), "r": 7.5},
		{"pos": Vector3(28.0, 14.0, -124.0), "r": 7.5},
		{"pos": Vector3(16.0, 26.0, -172.0), "r": 7.2},
		{"pos": Vector3(-16.0, 22.0, -218.0), "r": 7.2},
		{"pos": Vector3(-38.0, 6.0, -264.0), "r": 7.0},
		{"pos": Vector3(-24.0, -14.0, -312.0), "r": 7.0},
		{"pos": Vector3(10.0, -18.0, -360.0), "r": 7.0},
		{"pos": Vector3(34.0, -4.0, -408.0), "r": 7.0},
		{"pos": Vector3(18.0, 12.0, -458.0), "r": 8.0},
	]
	_gates.clear()
	# Build Loop 1 (Gates 1–10 in Home Sector) + Loop 2 (Gates 11–20 at FAR_CLUSTER_OFFSET, 50 km away!)
	for sector in range(2):
		var offset := Vector3.ZERO if sector == 0 else FAR_CLUSTER_OFFSET
		for i in range(gate_specs.size()):
			var p: Vector3 = (gate_specs[i]["pos"] as Vector3) + offset
			var prev_p: Vector3 = offset if i == 0 else ((gate_specs[i - 1]["pos"] as Vector3) + offset)
			var next_p: Vector3 = ((gate_specs[i + 1]["pos"] as Vector3) + offset) if i < gate_specs.size() - 1 else (p + (p - prev_p))
			var tangent := (next_p - prev_p).normalized()
			# Orient ring plane perpendicular to the flight path tangent
			var ring_basis := Basis.looking_at(tangent, Vector3.UP)
			_gates.append({
				"pos": p,
				"r": gate_specs[i]["r"],
				"basis": ring_basis,
				"normal": tangent,
				"cleared": false,
				"flash": 0.0,
				"sector": sector,
			})

	_landmarks = [
		# Diverse geometric wireframe primitives for parallax, depth & scale
		{"kind": "box", "pos": Vector3(-28, 8, -42), "size": Vector3(7, 7, 7), "rot": Vector3(22, 35, 10), "spin": Vector3(0.18, 0.25, 0.0), "role": "accent"},
		{"kind": "box", "pos": Vector3(36, -12, -55), "size": Vector3(10, 4.5, 10), "rot": Vector3(10, 50, -18), "spin": Vector3(0.0, -0.22, 0.1), "role": "secondary"},
		{"kind": "octa", "pos": Vector3(0, 26, -108), "r": 7.5, "rot": Vector3(0, 25, 15), "spin": Vector3(0.12, 0.35, 0.0), "role": "accent"},
		{"kind": "box", "pos": Vector3(-52, -14, -95), "size": Vector3(4.5, 24, 4.5), "rot": Vector3(5, 12, 8), "spin": Vector3(0.0, 0.08, 0.0), "role": "secondary"},
		{"kind": "icosa", "pos": Vector3(58, 22, -92), "r": 8.5, "rot": Vector3(45, 45, 0), "spin": Vector3(0.2, 0.15, 0.1), "role": "secondary"},
		{"kind": "sphere", "pos": Vector3(-42, 22, -20), "r": 6.5, "rot": Vector3(12, 0, 8), "spin": Vector3(0.0, 0.18, 0.0), "role": "quat"},
		{"kind": "sphere", "pos": Vector3(44, -6, 38), "r": 8.5, "rot": Vector3(-8, 15, 0), "spin": Vector3(0.0, -0.14, 0.0), "role": "quat"},
		{"kind": "octa", "pos": Vector3(-22, -22, -62), "r": 5.2, "rot": Vector3(0, 0, 0), "spin": Vector3(0.28, -0.22, 0.0), "role": "accent"},
		{"kind": "icosa", "pos": Vector3(26, 16, 48), "r": 6.0, "rot": Vector3(20, 0, 35), "spin": Vector3(-0.15, 0.2, 0.0), "role": "quat"},
		{"kind": "box", "pos": Vector3(0, -14, 72), "size": Vector3(14, 4, 14), "rot": Vector3(12, 20, 0), "spin": Vector3(0.0, 0.12, 0.0), "role": "secondary"},
		# Extra deep-course landmarks for spatial reference along the far rings
		{"kind": "octa", "pos": Vector3(46, 30, -196), "r": 9.0, "rot": Vector3(12, 18, 0), "spin": Vector3(0.14, 0.22, 0.0), "role": "accent"},
		{"kind": "sphere", "pos": Vector3(-66, 18, -246), "r": 10.5, "rot": Vector3(8, 0, 12), "spin": Vector3(0.0, 0.16, 0.0), "role": "quat"},
		{"kind": "icosa", "pos": Vector3(24, -34, -338), "r": 10.0, "rot": Vector3(0, 25, 10), "spin": Vector3(0.16, -0.18, 0.0), "role": "secondary"},
		{"kind": "box", "pos": Vector3(52, 24, -424), "size": Vector3(12, 12, 12), "rot": Vector3(30, 45, 15), "spin": Vector3(0.12, 0.18, 0.0), "role": "accent"},
	]

	# Duplicate the entire landmark cluster 50 km straight ahead for long-range warp & navigation tuning
	var base_count := _landmarks.size()
	for i in range(base_count):
		var clone := (_landmarks[i] as Dictionary).duplicate()
		clone["pos"] = (clone["pos"] as Vector3) + FAR_CLUSTER_OFFSET
		_landmarks.append(clone)

func _update_gates(delta: float) -> void:
	if _timer_running:
		_run_time = float(Time.get_ticks_usec() - _run_start_usec) / 1000000.0

	var ship_pos := _ship.global_position
	# Check strictly the NEXT gate in sequence so gates can't be skipped or trigger a 0.00s best time
	if _has_prev_ship_pos and _next_gate_idx < _gates.size():
		var g: Dictionary = _gates[_next_gate_idx]
		var g_pos: Vector3 = g["pos"]
		var g_n: Vector3 = g["normal"]
		var g_r: float = g["r"]
		var d_prev: float = (_prev_ship_pos - g_pos).dot(g_n)
		var d_curr: float = (ship_pos - g_pos).dot(g_n)
		# Forward-only crossing check: approaching from behind the gate plane (d_prev < 0)
		# and exiting forward (d_curr >= 0). Prevents flying through backwards from triggering 0.00s.
		if d_prev < 0.0 and d_curr >= 0.0 and absf(d_curr - d_prev) > 0.0001:
			var t: float = clampf(-d_prev / (d_curr - d_prev), 0.0, 1.0)
			var hit_pos: Vector3 = _prev_ship_pos.lerp(ship_pos, t)
			if hit_pos.distance_to(g_pos) <= g_r + 1.4:
				g["cleared"] = true
				g["flash"] = 1.0
				# Start monotonic timer when crossing Gate 1
				if _next_gate_idx == 0:
					_timer_running = true
					_run_start_usec = Time.get_ticks_usec()
					_run_time = 0.0
				_gate_pulses.append({
					"pos": g_pos,
					"basis": g["basis"],
					"r": g_r,
					"age": 0.0,
					"duration": 0.65,
				})
				_next_gate_idx += 1
				# Stop timer & check best time when crossing the final gate
				if _next_gate_idx >= _gates.size():
					_run_time = float(Time.get_ticks_usec() - _run_start_usec) / 1000000.0
					_timer_running = false
					if _run_time > 0.1 and (_best_time <= 0.0 or _run_time < _best_time):
						_best_time = _run_time
						_save_best_time()
						_show_vector_banner("NEW BEST %.2f" % _run_time, 4.0)
						if _sfx:
							_sfx.play("new_best", -6.0)
					else:
						_show_vector_banner("TIME %.2f" % _run_time, 3.8)
						if _sfx:
							_sfx.play("course_clear", -7.0)
				elif _next_gate_idx == 10:
					_show_vector_banner("WARP TO SECTOR 2", 3.8)
					StarMap.set_waypoint_by_name("SECTOR 2")
					if _sfx:
						_sfx.play_gate(9)
				elif _sfx:
					_sfx.play_gate((_next_gate_idx - 1) % 10)

	_prev_ship_pos = ship_pos
	_has_prev_ship_pos = true

	for g in _gates:
		if g["flash"] > 0.0:
			g["flash"] = maxf(0.0, float(g["flash"]) - delta * 2.2)

	var keep: Array[Dictionary] = []
	for p in _gate_pulses:
		p["age"] = float(p["age"]) + delta
		if float(p["age"]) < float(p["duration"]):
			keep.append(p)
	_gate_pulses = keep

	# Auto-reset all rings shortly after clearing the final gate (without teleporting the ship)
	if _gates.size() > 0 and _next_gate_idx >= _gates.size():
		if _course_reset_timer < 0.0:
			_course_reset_timer = 2.6
		else:
			_course_reset_timer -= delta
			if _course_reset_timer <= 0.0:
				_reset_gates_only()
				_show_vector_banner("GATES RESET", 3.4)

func _draw_gates() -> void:
	for i in range(_gates.size()):
		var g: Dictionary = _gates[i]
		var g_basis: Basis = g["basis"]
		# Orient XZ ring plane to lie perpendicular to the path tangent
		var ring_basis := g_basis * Basis(Vector3.RIGHT, PI * 0.5)
		var xf := Transform3D(ring_basis, g["pos"])
		var r_val: float = g["r"]

		var col: Color
		var w_mult: float = 1.0
		var dash: float = 0.0
		var phase: float = 0.0
		if g["cleared"]:
			col = _active_palette.accent.lerp(_active_palette.text, float(g["flash"]) * 0.7)
			w_mult = 1.15 + float(g["flash"]) * 0.9
		elif i == _next_gate_idx:
			col = _active_palette.quaternary
			w_mult = 1.35 + 0.15 * sin(_time * 6.0)
			dash = 0.42
			phase = _time * 0.28
		else:
			col = _active_palette.secondary
			w_mult = 0.85
			dash = 0.25 if i == _next_gate_idx + 1 else 0.0
			phase = _time * 0.12

		var gate_segs := _curve_lod_segments(g["pos"], r_val, 64)
		VectorscopeGeometry.draw_orbit_ellipse(
			_renderer, r_val, r_val, col, w_mult, dash, 0.55, phase, 1.0, xf, gate_segs
		)

		# Subtle dashed centerline leading to the next gate (skip the 50 km jump between Sector 1 and Sector 2)
		if i == _next_gate_idx and i < _gates.size() - 1 and _gates[i].get("sector", 0) == _gates[i + 1].get("sector", 0):
			var next_pos: Vector3 = _gates[i + 1]["pos"]
			var guide_col := _active_palette.grid
			guide_col.a = 0.55
			_renderer.add_segment_3d(g["pos"], next_pos, guide_col, guide_col, 0.45, 0.18, 0.35, _time * -0.4, 0.0, g["pos"].distance_to(next_pos), 0.0, 1.0, 1.0, 0.5)

	# Expanding shockwave rings when flying through a gate
	for p in _gate_pulses:
		var t: float = clampf(float(p["age"]) / float(p["duration"]), 0.0, 1.0)
		var ring_basis: Basis = (p["basis"] as Basis) * Basis(Vector3.RIGHT, PI * 0.5)
		var xf := Transform3D(ring_basis, p["pos"])
		var r_exp: float = float(p["r"]) * lerpf(1.0, 2.25, t)
		var col: Color = _active_palette.text.lerp(_active_palette.accent, t)
		col.a = (1.0 - t) * (1.0 - t)
		VectorscopeGeometry.draw_orbit_ellipse(_renderer, r_exp, r_exp, col, lerpf(1.6, 0.5, t), 0.0, 0.55, 0.0, 1.0, xf, 64)

func _resolve_color(role: String) -> Color:
	match role:
		"secondary":
			return _active_palette.secondary
		"accent":
			return _active_palette.accent
		"quat":
			return _active_palette.quaternary
		_:
			return _active_palette.primary

func _draw_reference_grid() -> void:
	var half := 120.0
	var step := 20.0
	var y := -12.0
	var col := _active_palette.grid
	var x := -half
	while x <= half:
		_renderer.add_segment_3d(Vector3(x, y, -half), Vector3(x, y, half), col, col, 0.42, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.85)
		_renderer.add_segment_3d(Vector3(-half, y, x), Vector3(half, y, x), col, col, 0.42, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.85)
		x += step

func _draw_starfield(cam_xform: Transform3D) -> void:
	var ship_pos := _ship.global_position
	var col_base := _active_palette.text
	col_base.a = 0.72
	var streak := 0.0
	var jump_dir := -_ship.transform.basis.z
	if _ship.has_method("get_jump_streak"):
		streak = float(_ship.get_jump_streak())
	if streak > 0.01 and _ship.has_method("get_jump_dir"):
		jump_dir = _ship.get_jump_dir()

	var tail_col := _active_palette.secondary
	tail_col.a = 0.12

	var cam_inv := cam_xform.affine_inverse()
	var cam_basis_inv := cam_xform.basis.inverse()
	# Maintain rolling camera rotation history for true curved astrophotography star trails
	if not _is_paused and streak <= 0.005:
		_cam_basis_history.push_front(cam_basis_inv)
		if _cam_basis_history.size() > STAR_TRAIL_HISTORY_LEN:
			_cam_basis_history.resize(STAR_TRAIL_HISTORY_LEN)
	elif streak > 0.005:
		_cam_basis_history.clear()

	# Always project 2D stars against BeamViewport's actual render size (NOT raw win.size,
	# which shifts the starfield center off into the bottom-right corner on >1080p / HiDPI displays!)
	var vp_size := Vector2(_beam_vp.size) if _beam_vp else Vector2(_get_target_vp_size())
	var center := vp_size * 0.5
	var fov := 72.0
	var cam: Camera3D = _ship.get_camera()
	if cam:
		fov = cam.fov
	var focal_px := (vp_size.y * 0.5) / maxf(tan(deg_to_rad(fov * 0.5)), 0.001)
	var trail_count := _cam_basis_history.size()
	# Naturally fade in astrophotography star trails during a deliberate sustained roll (~0.45s+),
	# and retract them quickly when coming out of a spin so recovery feels grounded.
	if not _is_paused and streak <= 0.005:
		var dt := clampf(get_process_delta_time(), 0.0, 0.1)
		var r_vel := absf(float(_ship.get("_roll_velocity"))) if _ship else 0.0
		if r_vel > 0.85:
			_roll_hold_time += dt
			if _roll_hold_time > 0.45:
				_roll_trail_blend = minf(1.0, _roll_trail_blend + dt / 1.5)
		else:
			_roll_hold_time = 0.0
			_roll_trail_blend = maxf(0.0, _roll_trail_blend - dt / 0.16)
	elif streak > 0.005:
		_roll_hold_time = 0.0
		_roll_trail_blend = 0.0

	var effective_trails := maxf(star_trail_strength, _roll_trail_blend * 0.9)
	var draw_trails := effective_trails > 0.01 and trail_count > 1 and streak <= 0.005
	var trail_limit := maxi(1, int(round(float(trail_count - 1) * effective_trails)))

	for i in range(_stars.size()):
		var p := ship_pos + _stars[i]
		if streak > 0.005:
			# Every star stretches strictly along the jump axis following the acceleration curve,
			# reaching all the way from the vanishing point ahead to off the edge of the screen behind.
			# Once near/at warp speed, cycle glowing streak pulses along each rail so the tunnel feels alive.
			var v_seed: float = _star_seeds[i] if i < _star_seeds.size() else 0.5
			var far_len := streak * 520.0
			var near_len := streak * 520.0
			var far_p := p + jump_dir * far_len
			var near_p := p - jump_dir * near_len
			var total_len := far_len + near_len
			var dash_blend := smoothstep(0.45, 0.98, streak)
			var dash_freq := lerpf(0.0, 0.006 + v_seed * 0.005, dash_blend)
			var dash_duty := lerpf(0.95, 0.52, dash_blend)
			var dash_phase := -_warp_scroll * (0.75 + v_seed * 0.9)
			var head_col := Color(_active_palette.text.r, _active_palette.text.g, _active_palette.text.b, lerpf(0.72, 1.0, streak))
			_renderer.add_segment_3d(
				far_p, near_p,
				tail_col, head_col, lerpf(0.55, 1.25, streak), dash_freq, dash_duty, dash_phase, 0.0, total_len, 0.0, 1.0, 1.0, 0.0
			)
		else:
			# Project star directly to 2D for true round phosphor dots with wide magnitude variance.
			var local_p := cam_inv * p
			var z_fwd := -local_p.z
			if z_fwd < 2.0:
				continue
			var sx := center.x + (local_p.x / z_fwd) * focal_px
			var sy := center.y - (local_p.y / z_fwd) * focal_px
			if sx < -20.0 or sx > vp_size.x + 20.0 or sy < -20.0 or sy > vp_size.y + 20.0:
				continue

			var v_seed: float = _star_seeds[i] if i < _star_seeds.size() else 0.5
			# Astronomical power-law curve: many faint stars, fewer medium, rare bright hero stars
			var mag := pow(v_seed, 2.6)
			var bright_var := lerpf(1.0, lerpf(0.14, 1.0, mag), star_variance)
			var width_var := lerpf(2.8, lerpf(1.9, 6.2, mag), star_variance)
			var base_tint := _active_palette.text
			if star_color_variance > 0.01:
				var c_seed: float = _star_color_seeds[i] if i < _star_color_seeds.size() else 0.5
				var target_tint := _active_palette.text
				if c_seed < 0.28:
					target_tint = _active_palette.secondary # Electric cobalt blue stars
				elif c_seed < 0.50:
					target_tint = _active_palette.quaternary # Phosphor mint-teal stars
				elif c_seed < 0.72:
					target_tint = Color(1.0, 0.90, 0.72) # Warm G/K-type stars
				elif c_seed < 0.88:
					target_tint = _active_palette.accent # Neon amber-orange giant stars
				else:
					target_tint = _active_palette.primary.lerp(_active_palette.secondary, 0.45) # Violet-blue stars
				base_tint = _active_palette.text.lerp(target_tint, star_color_variance)
			var hdr_bright := clampf(star_intensity * bright_var, 0.04, 1.65)
			var star_col := Color(
				base_tint.r * hdr_bright,
				base_tint.g * hdr_bright,
				base_tint.b * hdr_bright,
				clampf(hdr_bright, 0.08, 1.0)
			)
			var sp := Vector2(sx, sy)
			_renderer.add_segment_2d(sp, sp + Vector2(0.12, 0.0), star_col, width_var)

			# Long-exposure astrophotography star trail: trace this exact same camera-relative ray
			# backward through recent camera rotations so every trail is a smooth kink-free curve.
			if draw_trails and v_seed > 0.35:
				var star_rel: Vector3 = p - cam_xform.origin
				var old_b_inv: Basis = _cam_basis_history[trail_limit]
				var old_local: Vector3 = old_b_inv * star_rel
				if -old_local.z > 2.0:
					var ox := center.x + (old_local.x / -old_local.z) * focal_px
					var oy := center.y - (old_local.y / -old_local.z) * focal_px
					var arc_px := sp.distance_to(Vector2(ox, oy))
					if arc_px > 2.5 and arc_px < vp_size.x * 0.6:
						var prev_pt := sp
						var h_idx := 1
						while h_idx <= trail_limit:
							var hb_inv: Basis = _cam_basis_history[h_idx]
							var hl: Vector3 = hb_inv * star_rel
							if -hl.z <= 2.0:
								break
							var cur_pt := Vector2(center.x + (hl.x / -hl.z) * focal_px, center.y - (hl.y / -hl.z) * focal_px)
							var u := float(h_idx) / float(trail_limit)
							var t_alpha := (1.0 - u) * (1.0 - u) * 0.68 * effective_trails
							if t_alpha > 0.015:
								var t_col := Color(star_col.r, star_col.g, star_col.b, star_col.a * t_alpha)
								_renderer.add_segment_2d(prev_pt, cur_pt, t_col, maxf(width_var * lerpf(0.55, 0.25, u), 0.7))
							prev_pt = cur_pt
							h_idx += 1

func _draw_landmarks() -> void:
	_draw_landmark_list(_landmarks)
	if not _stress_landmarks.is_empty():
		_draw_landmark_list(_stress_landmarks)
	if not _stress_icosahedrons.is_empty():
		_draw_landmark_list(_stress_icosahedrons)

func _draw_visit_star() -> void:
	var star_pos := StarMap.get_node_world_pos("VEGA", FAR_CLUSTER_OFFSET)
	if star_pos == Vector3.ZERO or not _ship:
		return
	var dist := _ship.global_position.distance_to(star_pos)
	var star_r := 120.0 # Solid, massive scale (GPU icosphere rendered via _vega_ico_mmi!)

	# 1. Perspective-exact amber tangent silhouette rim (matches REGULUS & Sector 1 globe!)
	var cam_pos_v: Vector3 = _ship.get_camera_transform().origin
	var to_cam_v: Vector3 = cam_pos_v - star_pos
	var d_v := to_cam_v.length()
	if d_v > star_r * 1.02 and d_v < 25000.0:
		var dir_c := to_cam_v / d_v
		var ratio := star_r / d_v
		var rim_center := star_pos + dir_c * (star_r * ratio)
		var rim_r := star_r * sqrt(maxf(1.0 - ratio * ratio, 0.0))
		var rim_basis := Basis.looking_at(-dir_c, Vector3.UP if absf(dir_c.y) < 0.92 else Vector3.RIGHT)
		var rim_xf := Transform3D(rim_basis * Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), rim_center)
		var rim_col := _active_palette.accent
		rim_col.a = 0.68
		VectorscopeGeometry.draw_orbit_ellipse(_renderer, rim_r, rim_r, rim_col, 0.85, 0.0, 0.5, 0.0, 1.0, rim_xf, _curve_lod_segments(star_pos, rim_r, 96))

	# 2. Functional dashed orbital-lock ring (fades in smoothly as nav marker disappears at 1000m)
	if dist < 1000.0:
		var orb_t := clampf((1000.0 - dist) / 300.0, 0.0, 1.0)
		var orb_fade := orb_t * orb_t * (3.0 - 2.0 * orb_t)
		var r2_xf := Transform3D(Basis.from_euler(VEGA_ORBIT_EULER), star_pos)
		var c2 := _active_palette.secondary
		c2.a = 0.68 * orb_fade
		VectorscopeGeometry.draw_orbit_ellipse(_renderer, 260.0, 260.0, c2, 0.9, 0.24, 0.5, _time * 0.12, 1.0, r2_xf, 160)

	# 3. 16 animated solar corona flares emerging from surface ripple rings and easing smoothly outward
	if dist < 12000.0:
		var base_col := _active_palette.accent
		var hot_tip_col := base_col # Let beam core_intensity drive accent into the exact same glowing amber as VEGA
		for i in range(16):
			var speed := 0.14 + 0.03 * float(i % 4)
			var cycle := fposmod(_time * speed + float(i) * 0.43, 1.85)
			var raw_end := clampf(cycle, 0.0, 1.0)
			var raw_start := clampf(cycle - 0.85, 0.0, 1.0)
			# Ease-out cubic on head so it decelerates naturally; smoothstep on tail catching up
			var u_end := 1.0 - pow(1.0 - raw_end, 3.0)
			var u_start := raw_start * raw_start * (3.0 - 2.0 * raw_start)
			if u_end - u_start < 0.025:
				continue
			var phi := float(i) * (TAU / 16.0) + _time * 0.018
			var theta := sin(float(i) * 2.13 + 0.5) * 0.65
			var dir := Vector3(cos(theta) * cos(phi), sin(theta), cos(theta) * sin(phi)).normalized()
			var max_ext := star_r * (0.34 + 0.20 * float(i % 3))
			var p_start := star_pos + dir * (star_r + max_ext * u_start)
			var p_end := star_pos + dir * (star_r + max_ext * u_end)
			var life := sin(clampf(cycle / 1.85, 0.0, 1.0) * PI)
			var c_tail := Color(base_col.r, base_col.g, base_col.b, 0.08 * life)
			var c_head := Color(hot_tip_col.r, hot_tip_col.g, hot_tip_col.b, 0.98 * life)
			_renderer.add_segment_3d(
				p_start, p_end,
				c_tail, c_head, lerpf(0.75, 1.15, life), 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0
			)

			# Small expanding ripple ring right at the flare base tangent to the surface
			if cycle < 1.15:
				var r_prog := clampf(cycle / 1.15, 0.0, 1.0)
				var ripple_r := lerpf(3.0, 22.0, 1.0 - pow(1.0 - r_prog, 2.0))
				var ripple_alpha := (1.0 - r_prog) * (1.0 - r_prog) * 0.85
				if ripple_alpha > 0.02:
					var ref_up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
					var rip_basis := Basis.looking_at(-dir, ref_up)
					var rip_xf := Transform3D(rip_basis * Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), star_pos + dir * star_r)
					var rip_col := Color(base_col.r, base_col.g, base_col.b, ripple_alpha)
					VectorscopeGeometry.draw_orbit_ellipse(_renderer, ripple_r, ripple_r, rip_col, 0.78, 0.0, 0.5, 0.0, 1.0, rip_xf, 32)

func _build_regulus_icosphere(subdivisions: int = 2) -> void:
	var t := (1.0 + sqrt(5.0)) * 0.5
	var verts: Array[Vector3] = [
		Vector3(-1, t, 0).normalized(), Vector3(1, t, 0).normalized(),
		Vector3(-1, -t, 0).normalized(), Vector3(1, -t, 0).normalized(),
		Vector3(0, -1, t).normalized(), Vector3(0, 1, t).normalized(),
		Vector3(0, -1, -t).normalized(), Vector3(0, 1, -t).normalized(),
		Vector3(t, 0, -1).normalized(), Vector3(t, 0, 1).normalized(),
		Vector3(-t, 0, -1).normalized(), Vector3(-t, 0, 1).normalized(),
	]
	var tris: Array[Vector3i] = [
		Vector3i(0, 11, 5), Vector3i(0, 5, 1), Vector3i(0, 1, 7), Vector3i(0, 7, 10), Vector3i(0, 10, 11),
		Vector3i(1, 5, 9), Vector3i(5, 11, 4), Vector3i(11, 10, 2), Vector3i(10, 7, 6), Vector3i(7, 1, 8),
		Vector3i(3, 9, 4), Vector3i(3, 4, 2), Vector3i(3, 2, 6), Vector3i(3, 6, 8), Vector3i(3, 8, 9),
		Vector3i(4, 9, 5), Vector3i(2, 4, 11), Vector3i(6, 2, 10), Vector3i(8, 6, 7), Vector3i(9, 8, 1),
	]
	var mid_cache: Dictionary = {}
	for _s in range(subdivisions):
		var new_tris: Array[Vector3i] = []
		for tri in tris:
			var a := _get_ico_mid(verts, mid_cache, tri.x, tri.y)
			var b := _get_ico_mid(verts, mid_cache, tri.y, tri.z)
			var c := _get_ico_mid(verts, mid_cache, tri.z, tri.x)
			new_tris.append(Vector3i(tri.x, a, c))
			new_tris.append(Vector3i(tri.y, b, a))
			new_tris.append(Vector3i(tri.z, c, b))
			new_tris.append(Vector3i(a, b, c))
		tris = new_tris
	_regulus_ico_verts = PackedVector3Array(verts)
	var edge_set: Dictionary = {}
	_regulus_ico_edges.clear()
	for tri in tris:
		for pair in [[tri.x, tri.y], [tri.y, tri.z], [tri.z, tri.x]]:
			var lo: int = mini(pair[0], pair[1])
			var hi: int = maxi(pair[0], pair[1])
			var key := "%d:%d" % [lo, hi]
			if not edge_set.has(key):
				edge_set[key] = true
				_regulus_ico_edges.append(Vector2i(lo, hi))

func _get_ico_mid(verts: Array[Vector3], cache: Dictionary, i0: int, i1: int) -> int:
	var lo := mini(i0, i1)
	var hi := maxi(i0, i1)
	var key := "%d:%d" % [lo, hi]
	if cache.has(key):
		return int(cache[key])
	var mid := ((verts[lo] + verts[hi]) * 0.5).normalized()
	var idx := verts.size()
	verts.append(mid)
	cache[key] = idx
	return idx

func _build_regulus_ico_gpu_mesh(radius: float, arc_steps: int = 5) -> ArrayMesh:
	# Pack curved great-circle arcs into vectorscope_beam_3d.gdshader's exact quad format
	# so REGULUS renders with 100% 1:1 phosphor beam parity in ONE single GPU draw call!
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var seg_idx := 0

	for e in _regulus_ico_edges:
		var a_dir := _regulus_ico_verts[e.x].normalized()
		var b_dir := _regulus_ico_verts[e.y].normalized()
		var prev_d := a_dir
		for s in range(1, arc_steps + 1):
			var u := float(s) / float(arc_steps)
			var cur_d := a_dir.lerp(b_dir, u).normalized()
			var p0 := prev_d * radius
			var p1 := cur_d * radius
			var n0 := prev_d
			var n1 := cur_d
			var n0_xy := Vector2(n0.x, n0.y)
			var n1_xy := Vector2(n1.x, n1.y)
			var n0_z_sign := -1.0 if n0.z < 0.0 else 1.0
			var n1_z_sign := -1.0 if n1.z < 0.0 else 1.0
			var base := seg_idx * 4

			verts.append(p0); norms.append(p1); uvs.append(Vector2(-1.0, -1.0)); uv2s.append(n0_xy)
			verts.append(p0); norms.append(p1); uvs.append(Vector2(-1.0, 1.0));  uv2s.append(n0_xy)
			verts.append(p1); norms.append(p0); uvs.append(Vector2(1.0, 1.0));   uv2s.append(n1_xy)
			verts.append(p1); norms.append(p0); uvs.append(Vector2(1.0, -1.0));  uv2s.append(n1_xy)
			tangents.append(n0.x); tangents.append(n0.y); tangents.append(n0.z); tangents.append(n0_z_sign)
			tangents.append(n0.x); tangents.append(n0.y); tangents.append(n0.z); tangents.append(n0_z_sign)
			tangents.append(n1.x); tangents.append(n1.y); tangents.append(n1.z); tangents.append(n1_z_sign)
			tangents.append(n1.x); tangents.append(n1.y); tangents.append(n1.z); tangents.append(n1_z_sign)
			indices.append(base); indices.append(base + 1); indices.append(base + 2)
			indices.append(base); indices.append(base + 2); indices.append(base + 3)

			prev_d = cur_d
			seg_idx += 1

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TANGENT] = tangents
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _draw_regulus_star() -> void:
	if _regulus_ico_edges.is_empty() or not _ship:
		return
	var star_pos := StarMap.get_node_world_pos("REGULUS", FAR_CLUSTER_OFFSET)
	if star_pos == Vector3.ZERO:
		return
	var dist := _ship.global_position.distance_to(star_pos)
	var star_r := 155.0

	# 1. Geodesic icosphere is rendered on the GPU via _regulus_ico_mmi (1 draw call, 0 CPU cost!)
	# 1b. Perspective-exact tangent silhouette rim (matches Sector 1 globe & VEGA's cel-shaded profile!)
	var cam_pos_r: Vector3 = _ship.get_camera_transform().origin
	var to_cam_r: Vector3 = cam_pos_r - star_pos
	var d_r := to_cam_r.length()
	if d_r > star_r * 1.02:
		var dir_c := to_cam_r / d_r
		var ratio := star_r / d_r
		var rim_center := star_pos + dir_c * (star_r * ratio)
		var rim_r := star_r * sqrt(maxf(1.0 - ratio * ratio, 0.0))
		var rim_basis := Basis.looking_at(-dir_c, Vector3.UP if absf(dir_c.y) < 0.92 else Vector3.RIGHT)
		var rim_xf := Transform3D(rim_basis * Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), rim_center)
		var rim_col := _active_palette.text.lerp(_active_palette.secondary, 0.25)
		rim_col.a = 0.68
		VectorscopeGeometry.draw_orbit_ellipse(_renderer, rim_r, rim_r, rim_col, 0.85, 0.0, 0.5, 0.0, 1.0, rim_xf, _curve_lod_segments(star_pos, rim_r, 96))

	# 2. Single functional dashed orbital-lock ring (fades in smoothly as nav marker disappears at 1000m)
	if dist < 1000.0:
		var orb_t := clampf((1000.0 - dist) / 300.0, 0.0, 1.0)
		var orb_fade := orb_t * orb_t * (3.0 - 2.0 * orb_t)
		var r2_xf := Transform3D(Basis.IDENTITY, star_pos)
		var c2 := _active_palette.secondary
		c2.a = 0.72 * orb_fade
		VectorscopeGeometry.draw_orbit_ellipse(_renderer, 360.0, 360.0, c2, 0.9, 0.24, 0.5, _time * 0.10, 1.0, r2_xf, 160)

	# 3. Animated true-circular solar prominence loops slowly arcing from one footpoint to the other
	if dist < 16000.0:
		var arc_segs := 28
		var base_col := _active_palette.text.lerp(_active_palette.secondary, 0.28)
		var apex_col := _active_palette.text.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.35)
		for i in range(10):
			var speed := 0.11 + 0.025 * float(i % 4) # Continuous smooth sweep with no frozen pause
			var cycle := fposmod(_time * speed + float(i) * 0.53, 1.98)
			# Grows 0->1, hits full arc at 1.0, and immediately starts draining off
			var u_end := clampf(cycle, 0.0, 1.0)
			var u_start := clampf(cycle - 0.98, 0.0, 1.0)
			if u_end - u_start < 0.04:
				continue
			var life := sin(clampf(cycle / 1.98, 0.0, 1.0) * PI)
			var phi := float(i) * 2.39996 + _time * 0.015
			var lat := sin(float(i) * 1.73 + 0.4) * 0.85
			var normal_dir := Vector3(cos(lat) * cos(phi), sin(lat), cos(lat) * sin(phi)).normalized()
			var tangent := normal_dir.cross(Vector3.UP if absf(normal_dir.y) < 0.85 else Vector3.RIGHT).normalized()
			var arch_r := star_r * (0.18 + 0.13 * float(i % 3))
			var arch_center := star_pos + normal_dir * (star_r * 0.96)
			var arc_pts := PackedVector3Array()
			var arc_cols := PackedColorArray()
			var steps := maxi(6, int(round(float(arc_segs) * (u_end - u_start))))
			for s in range(steps + 1):
				var frac := float(s) / float(steps)
				var u := lerpf(u_start, u_end, frac)
				var ang := u * PI
				var pt := arch_center + tangent * (cos(ang) * arch_r) + normal_dir * (sin(ang) * arch_r)
				# Even warm glow across the arc with softly tapered ends
				var end_taper := sin(frac * PI)
				var col_s := base_col.lerp(apex_col, sin(ang))
				col_s.a = lerpf(0.45, 1.0, pow(end_taper, 0.45)) * maxf(life, 0.55)
				arc_pts.append(pt)
				arc_cols.append(col_s)
			_renderer.add_polyline_3d(arc_pts, arc_cols, false, lerpf(1.45, 2.35, life), 0.0, 0.5, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

func _draw_catalog_stars_fx() -> void:
	if not _ship or _catalog_star_nodes.is_empty():
		return
	var ship_pos := _ship.global_position
	var cam_pos: Vector3 = _ship.get_camera_transform().origin
	for cs in _catalog_star_nodes:
		var sp: Vector3 = cs["world_pos"]
		var dist := ship_pos.distance_to(sp)
		if dist > 25000.0:
			continue
		var sr: float = float(cs["radius"])
		var cc: Color = cs["color"]
		var to_cam := cam_pos - sp
		var d := to_cam.length()
		if d > sr * 1.02:
			var dir_c := to_cam / d
			var ratio := sr / d
			var rim_c := sp + dir_c * (sr * ratio)
			var rim_r := sr * sqrt(maxf(1.0 - ratio * ratio, 0.0))
			var rim_basis := Basis.looking_at(-dir_c, Vector3.UP if absf(dir_c.y) < 0.92 else Vector3.RIGHT)
			var rim_xf := Transform3D(rim_basis * Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), rim_c)
			var rim_col := Color(cc.r, cc.g, cc.b, 0.68)
			VectorscopeGeometry.draw_orbit_ellipse(_renderer, rim_r, rim_r, rim_col, 0.85, 0.0, 0.5, 0.0, 1.0, rim_xf, _curve_lod_segments(sp, rim_r, 80))
		# Dashed orbital-lock ring fades in smoothly right as the 1000m nav marker disappears
		if dist < 1000.0:
			var orb_t := clampf((1000.0 - dist) / 300.0, 0.0, 1.0)
			var orb_fade := orb_t * orb_t * (3.0 - 2.0 * orb_t)
			var orb_r: float = sr * 2.25
			var r_xf := Transform3D(Basis.IDENTITY, sp)
			var r_col := _active_palette.secondary
			r_col.a = 0.68 * orb_fade
			VectorscopeGeometry.draw_orbit_ellipse(_renderer, orb_r, orb_r, r_col, 0.9, 0.24, 0.5, _time * 0.10, 1.0, r_xf, 160)

func _curve_lod_segments(world_pos: Vector3, radius: float, max_segs: int = 64) -> int:
	var cam: Camera3D = _ship.get_camera()
	var cam_pos: Vector3 = _ship.get_camera_transform().origin
	var dist: float = maxf(cam_pos.distance_to(world_pos), 1.0)
	var fov: float = cam.fov if cam else 72.0
	var vp_h := get_viewport().get_visible_rect().size.y
	var focal_px := (vp_h * 0.5) / maxf(tan(deg_to_rad(fov * 0.5)), 0.001)
	var px_radius := (radius / dist) * focal_px
	if px_radius > 55.0:
		return max_segs
	if px_radius > 22.0:
		return mini(max_segs, 48)
	if px_radius > 9.0:
		return mini(max_segs, 36)
	return mini(max_segs, 24)

func _draw_landmark_list(list: Array[Dictionary]) -> void:
	var ship_pos := _ship.global_position if _ship else Vector3.ZERO
	const LANDMARK_CULL_DIST_SQ := 22000.0 * 22000.0
	for lm in list:
		if ship_pos.distance_squared_to(lm["pos"]) > LANDMARK_CULL_DIST_SQ:
			continue
		var base_rot: Vector3 = lm["rot"]
		var spin: Vector3 = lm.get("spin", Vector3.ZERO)
		var euler := Vector3(deg_to_rad(base_rot.x), deg_to_rad(base_rot.y), deg_to_rad(base_rot.z)) + spin * _time
		var xf := Transform3D(Basis.from_euler(euler), lm["pos"])
		var col := _resolve_color(lm["role"])
		match lm["kind"]:
			"ring":
				var segs := _curve_lod_segments(lm["pos"], float(lm["r"]), 64)
				VectorscopeGeometry.draw_orbit_ellipse(
					_renderer, lm["r"], lm["r"], col, 1.05, lm.get("dash", 0.0), 0.55, _time * 0.15, 1.0, xf, segs
				)
			"box":
				VectorscopeGeometry.draw_box(_renderer, lm["size"], col, 0.9, 1.0, xf, 0.0, 0.75)
			"octa":
				VectorscopeGeometry.draw_octahedron(_renderer, lm["r"], col, 0.95, 1.0, xf, 1.25, 0.0)
			"icosa":
				VectorscopeGeometry.draw_icosahedron(_renderer, lm["r"], col, 0.85, 1.0, xf, 0.0)
			"sphere":
				var segs := _curve_lod_segments(lm["pos"], float(lm["r"]), 64)
				VectorscopeGeometry.draw_sphere_rings(_renderer, lm["r"], 6, 4, _active_palette.primary, col, 1.0, 0.75, xf, segs)
