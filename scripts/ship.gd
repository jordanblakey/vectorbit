extends Node3D
## 3rd-person 6DOF pyramid ship with modern twin-stick controls.
## Visuals are drawn through VectorscopeRenderer in SpaceWorld.

@export var move_accel: float = 28.0
@export var max_speed: float = 45.0
@export var linear_damping: float = 0.0
@export var brake_damping: float = 0.8

@export var boost_accel: float = 52.0
@export var boost_max_speed: float = 88.0
@export var boost_duration: float = 1.35
@export var boost_cooldown: float = 0.0

@export var jump_distance: float = 300.0
@export var jump_duration: float = 0.75
@export var jump_arm_duration: float = 2.2
@export var jump_cooldown: float = 4.5
@export var jump_exponent: float = 6.0

@export var turn_speed: float = 2.2
@export var roll_speed: float = 2.4
@export var roll_accel: float = 4.5
@export var max_roll_speed: float = 3.4
@export var roll_damping: float = 1.9
@export var mouse_sensitivity: float = 0.0025

@export var camera_offset: Vector3 = Vector3(0.0, 2.5, 9.2)
@export var camera_follow_sharpness: float = 8.0
@export var camera_rot_sharpness: float = 9.0

var velocity: Vector3 = Vector3.ZERO
var block_mouse_capture: bool = false
var controls_locked: bool = false
var _mouse_captured: bool = false
var _pending_mouse_delta: Vector2 = Vector2.ZERO
var _forward_mag: float = 0.0
var _reverse_mag: float = 0.0
var _strafe_val: float = 0.0
var _vertical_val: float = 0.0
var _roll_val: float = 0.0
var _roll_velocity: float = 0.0
var _boost_timer: float = 0.0
var _boost_strength: float = 0.0
var _boost_cooldown_timer: float = 0.0
var _jump_timer: float = 0.0
var _jump_cooldown_timer: float = 0.0
var _jump_arming: bool = false
var _jump_arm_timer: float = 0.0
var _jump_holding: bool = false
var _jump_hold_time: float = 0.0
var _jump_dir: Vector3 = Vector3.FORWARD
var _orbital_lock_active: bool = false
var _orbital_lock_name: String = ""
var _orbit_cam_blend: float = 0.0
var _orbit_look_idle: float = 0.0
var _cam_aim_blend: float = 0.0
var _fov_was_jumping: bool = false
var _fov_return_timer: float = 0.0
var _fov_return_from: float = 72.0
const FOV_RETURN_DURATION: float = 0.22
var _local_input: Vector3 = Vector3.ZERO
var _camera_rig: Node3D
var _camera: Camera3D
var _jump_sfx_player: AudioStreamPlayer
var _jump_sfx_fading: bool = false
var _live_audio_player: AudioStreamPlayer
var _live_audio_pb: AudioStreamGeneratorPlayback
var _live_audio_buf: PackedVector2Array = PackedVector2Array()
var _live_sr: float = 22050.0
# Continuous procedural synth state (never loops, zero seam pops!)
var _lfsr_thr: int = 0x15A3B
var _thr_n_phase: float = 0.0
var _thr_n_hold: float = 1.0
var _thr_lp1: float = 0.0
var _thr_lp2: float = 0.0
var _thr_gain: float = 0.0
var _lfsr_rcs: int = 0x1C2B3
var _rcs_n_phase: float = 0.0
var _rcs_n_hold: float = 1.0
var _rcs_prev: float = 0.0
var _rcs_hp: float = 0.0
var _rcs_gain: float = 0.0
var _rcs_pan: float = 0.0
var _drone_p1: float = 0.0
var _drone_p2: float = 0.0
var _drone_p3: float = 0.0
var _drone_gain: float = 0.0
var _radiation_level: float = 0.0
var _lfsr_rad: int = 0x1E4D1
var _rad_dead_samples: int = 0
# 4-voice damped piezo resonator modeled on assets/sfx/geiger-muller-counter.wav
# (dual modes at ~2050 Hz + ~2475 Hz, ~0.75 ms attack, ~10 ms decay, zero DC pop)
var _rad_age := PackedInt32Array([-1, -1, -1, -1])
var _rad_p1 := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_p2 := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_d1 := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_d2 := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_env := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_amp := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _rad_next_voice: int = 0
var _sfx: VectorSFX
var _world: Node

func set_world(world: Node) -> void:
	_world = world

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_setup_input_map()
	_setup_camera_rig()
	_setup_jump_sfx()

func set_sfx(sfx: VectorSFX) -> void:
	_sfx = sfx
	if _sfx and _jump_sfx_player:
		var syn := _sfx.get_stream("hyperspace_charge")
		if syn:
			_jump_sfx_player.stream = syn

func _setup_jump_sfx() -> void:
	_jump_sfx_player = AudioStreamPlayer.new()
	_jump_sfx_player.name = "HyperspaceSFX"
	_jump_sfx_player.volume_db = -5.0
	add_child(_jump_sfx_player)

	# Single real-time procedural generator for thruster rumble + boost + RCS hiss + hyperspace drone
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _live_sr
	# WebGL needs a larger ring buffer so browser audio thread jitter / heavy hyperspace frames never underrun and pop
	gen.buffer_length = 0.35 if OS.has_feature("web") else 0.12
	_live_audio_player = AudioStreamPlayer.new()
	_live_audio_player.name = "LiveShipAudio"
	_live_audio_player.stream = gen
	_live_audio_player.volume_db = 0.0
	add_child(_live_audio_player)
	_live_audio_player.play()
	_live_audio_pb = _live_audio_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _mouse_captured and not block_mouse_capture:
			_mouse_captured = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		release_mouse()
	elif event is InputEventMouseMotion and _mouse_captured:
		_pending_mouse_delta += event.relative

func release_mouse() -> void:
	_pending_mouse_delta = Vector2.ZERO
	if _mouse_captured:
		_mouse_captured = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	if controls_locked:
		_pending_mouse_delta = Vector2.ZERO
		_pump_live_audio()
		return
	# --- Rotation (Yaw / Pitch / Roll) ---
	var yaw_input: float = Input.get_axis("turn_right", "turn_left")
	var pitch_input: float = Input.get_axis("pitch_down", "pitch_up")
	var roll_input: float = Input.get_axis("roll_right", "roll_left")
	var braking_strength: float = Input.get_action_strength("brake")
	var braking := braking_strength > 0.05

	# Roll inertia with tunable damping (0.0 = pure zero-G spin, higher = snappier stop).
	# Holding brake adds brake_damping (analog on LT) and fires opposite blue RCS jets.
	_roll_velocity = clampf(_roll_velocity + roll_input * roll_accel * delta, -max_roll_speed, max_roll_speed)
	var brake_roll := 0.0
	var active_roll_damp := roll_damping
	if absf(roll_input) <= 0.05 and active_roll_damp > 0.0:
		_roll_velocity *= exp(-active_roll_damp * delta)
	if braking and absf(_roll_velocity) > 0.03:
		_roll_velocity *= exp(-(brake_damping * braking_strength) * delta)
		brake_roll = clampf(-_roll_velocity / 1.5, -1.0, 1.0) * braking_strength
	if absf(roll_input) <= 0.05 and absf(_roll_velocity) < 0.02:
		_roll_velocity = 0.0

	var yaw_delta: float = yaw_input * turn_speed * delta
	var pitch_delta: float = pitch_input * turn_speed * delta
	var roll_delta: float = _roll_velocity * delta

	if _pending_mouse_delta.length_squared() > 0.0:
		yaw_delta -= _pending_mouse_delta.x * mouse_sensitivity
		pitch_delta -= _pending_mouse_delta.y * mouse_sensitivity
		_pending_mouse_delta = Vector2.ZERO

	var in_warp := _jump_timer > 0.0 or _jump_holding
	if in_warp:
		yaw_delta = 0.0
		pitch_delta = 0.0
		roll_delta = 0.0
		_roll_velocity = 0.0
		_pending_mouse_delta = Vector2.ZERO
	if yaw_delta != 0.0 or pitch_delta != 0.0:
		_orbit_look_idle = 0.0
	else:
		_orbit_look_idle = minf(_orbit_look_idle + delta, 20.0)

	if yaw_delta != 0.0:
		rotate_object_local(Vector3.UP, yaw_delta)
	if pitch_delta != 0.0:
		rotate_object_local(Vector3.RIGHT, pitch_delta)
	if roll_delta != 0.0:
		rotate_object_local(Vector3.FORWARD, -roll_delta)

	if _jump_arming:
		_apply_waypoint_aim_assist(delta, absf(yaw_input) + absf(pitch_input))

	transform.basis = transform.basis.orthonormalized()

	# --- Translation (Forward / Strafe / Vertical) ---
	var strafe: float = Input.get_axis("move_left", "move_right")
	var thrust: float = Input.get_axis("move_back", "move_forward")
	var vertical: float = Input.get_axis("move_down", "move_up")

	_local_input = Vector3(strafe, vertical, -thrust)
	if _local_input.length() > 1.0:
		_local_input = _local_input.normalized()

	# Auto-compute opposing RCS thrust vector while braking (proportional per axis)
	var brake_fwd := 0.0
	var brake_rev := 0.0
	var brake_strafe := 0.0
	var brake_vert := 0.0
	if braking and velocity.length() > 0.15:
		var local_vel := transform.basis.inverse() * velocity
		var opp := (-local_vel / 10.0)
		brake_strafe = clampf(opp.x, -1.0, 1.0)
		brake_vert = clampf(opp.y, -1.0, 1.0)
		brake_fwd = clampf(-opp.z, 0.0, 1.0)
		brake_rev = clampf(opp.z, 0.0, 1.0)

	# Smoothly track per-axis thruster magnitudes.
	# Manual input takes visual priority on any active axis so braking never cancels out
	# the visible thruster flame when you strafe, climb, or thrust while holding brake.
	var rcs_rate := 16.0 * delta
	var target_fwd := maxf(thrust, 0.0) if absf(thrust) > 0.05 else brake_fwd
	var target_rev := maxf(-thrust, 0.0) if absf(thrust) > 0.05 else brake_rev
	var target_strafe := strafe if absf(strafe) > 0.05 else brake_strafe
	var target_vert := vertical if absf(vertical) > 0.05 else brake_vert
	var target_roll := roll_input if absf(roll_input) > 0.05 else brake_roll

	_forward_mag = lerpf(_forward_mag, target_fwd, rcs_rate)
	_reverse_mag = lerpf(_reverse_mag, target_rev, rcs_rate)
	_strafe_val = lerpf(_strafe_val, target_strafe, rcs_rate)
	_vertical_val = lerpf(_vertical_val, target_vert, rcs_rate)
	_roll_val = lerpf(_roll_val, target_roll, rcs_rate)

	# Continuous real-time procedural audio (zero loops, zero pops, infinite non-repeating noise!)
	_pump_live_audio()

	# --- Blue Forward Boost (RT / A / Space — hold to sustain!) ---
	if _boost_cooldown_timer > 0.0:
		_boost_cooldown_timer = maxf(0.0, _boost_cooldown_timer - delta)
	var boost_held := Input.is_action_pressed("boost")
	if boost_held and _boost_cooldown_timer <= 0.0:
		_boost_timer = boost_duration
		_boost_cooldown_timer = boost_cooldown
		_boost_strength = minf(1.0, _boost_strength + delta * 4.5)
	elif _boost_timer > 0.0:
		_boost_timer = maxf(0.0, _boost_timer - delta)
		_boost_strength = maxf(0.0, _boost_strength - delta * 2.2)
		if _boost_strength <= 0.0:
			_boost_timer = 0.0
	else:
		_boost_strength = maxf(0.0, _boost_strength - delta * 2.2)

	var boosting_active := _boost_timer > 0.0
	# Smooth ramp-in (first 0.25s) and gentle taper-out (last 0.45s) for a sustained, controllable burn
	var boost_factor := get_boost_strength()
	var world_accel := transform.basis * (_local_input * move_accel)
	if boosting_active:
		world_accel += (-transform.basis.z) * (boost_accel * boost_factor)
	velocity += world_accel * delta

	var damp := (brake_damping * braking_strength) if braking else linear_damping
	velocity *= exp(-damp * delta)
	if braking and braking_strength > 0.5 and velocity.length() < 0.08:
		velocity = Vector3.ZERO

	var current_cap := lerpf(max_speed, boost_max_speed, boost_factor)
	if velocity.length() > current_cap:
		# Smoothly bleed back down after boost ends instead of snapping
		if not boosting_active and velocity.length() > max_speed + 0.5:
			var target_spd := lerpf(velocity.length(), max_speed, 0.9 * delta)
			velocity = velocity.normalized() * target_spd
		else:
			velocity = velocity.normalized() * current_cap

	# Apply Newtonian gravity AFTER the thruster speed cap so orbital energy is conserved
	# (otherwise the speed cap artificially bleeds energy and drags orbits into the star!).
	_orbital_lock_active = false
	_orbital_lock_name = ""
	_radiation_level = 0.0
	var manual_override := _local_input.length() > 0.08 or boosting_active or braking or (_jump_timer > 0.0 or _jump_holding)
	if _world and _world.has_method("get_gravity_sources") and not (_jump_timer > 0.0 or _jump_holding):
		var grav_sources: Array[Dictionary] = _world.get_gravity_sources()
		for gs in grav_sources:
			var star_pos: Vector3 = gs["pos"]
			var to_body: Vector3 = star_pos - global_position
			var dist := to_body.length()
			var max_r: float = float(gs["max_r"])
			if dist > 1.0 and dist < max_r:
				var min_r: float = float(gs["min_r"])
				var eff_r := maxf(dist, min_r)
				var mu: float = float(gs["mu"])
				var g_accel := mu / (eff_r * eff_r)
				var edge_fade := clampf((max_r - dist) / (max_r * 0.25), 0.0, 1.0)
				velocity += (to_body / dist) * (g_accel * edge_fade * delta)

				# Orbital Lock autopilot: ease near the dashed r=260m ring with thrusters off
				# and RCS aligns you strictly onto the dashed orbital ring plane & velocity.
				var orbit_r: float = float(gs.get("orbit_r", 260.0))
				var orbit_normal: Vector3 = gs.get("orbit_normal", Vector3.UP)
				# Radiation proximity ramps smoothly from faint ticks inside the ring to frantic crackle at surface
				var warn_r := orbit_r * 1.15
				if dist < warn_r:
					var sev := clampf((warn_r - dist) / maxf(warn_r - min_r, 1.0), 0.0, 1.0)
					_radiation_level = maxf(_radiation_level, sev)
				if not manual_override and absf(dist - orbit_r) <= 60.0 and velocity.length() < 80.0:
					_orbital_lock_active = true
					_orbital_lock_name = String(gs.get("name", "STAR"))
					var rel_pos := global_position - star_pos
					# Project position onto the dashed blue ring's exact plane
					var plane_err := rel_pos.dot(orbit_normal)
					var in_plane := rel_pos - orbit_normal * plane_err
					var radial_out := in_plane.normalized() if in_plane.length_squared() > 0.01 else (-to_body) / dist
					var tang_dir := orbit_normal.cross(radial_out).normalized()
					# Match whichever travel direction (CW / CCW) the player arrived with
					if velocity.dot(tang_dir) < 0.0:
						tang_dir = -tang_dir
					var target_spd := sqrt(mu / orbit_r) # Exact circular speed = 45.0 m/s
					var radial_err := orbit_r - in_plane.length()
					var target_vel := tang_dir * target_spd + radial_out * clampf(radial_err * 0.65, -14.0, 14.0) - orbit_normal * clampf(plane_err * 0.75, -14.0, 14.0)
					var dv := target_vel - velocity
					# Constrain orbital-lock autopilot strictly to the ship's real thruster acceleration
					# so it never executes superhuman tractor-beam snaps.
					var max_dv := move_accel * delta
					var req_dv := dv * clampf(2.2 * delta, 0.0, 1.0)
					if req_dv.length() > max_dv:
						req_dv = req_dv.normalized() * max_dv
					velocity += req_dv

					# Show proportional opposing RCS correction jets + hiss audio matching the actual burn
					var accel_used := req_dv / maxf(delta, 0.0001)
					var local_accel := transform.basis.inverse() * accel_used
					_strafe_val = lerpf(_strafe_val, clampf(local_accel.x / move_accel, -0.85, 0.85), rcs_rate)
					_vertical_val = lerpf(_vertical_val, clampf(local_accel.y / move_accel, -0.85, 0.85), rcs_rate)
					if local_accel.z < -0.5:
						_forward_mag = lerpf(_forward_mag, clampf(-local_accel.z / move_accel, 0.0, 0.85), rcs_rate)
					elif local_accel.z > 0.5:
						_reverse_mag = lerpf(_reverse_mag, clampf(local_accel.z / move_accel, 0.0, 0.85), rcs_rate)

					# Let the player freely look around in orbit; only gently re-align to the horizon
					# after ~10s of no look input, ramping smoothly back in instead of jerking the stick.
					if _orbit_look_idle > 10.0:
						var align_ramp := clampf((_orbit_look_idle - 10.0) / 1.5, 0.0, 1.0)
						var orbit_fwd := (tang_dir - radial_out * 0.34).normalized()
						var horiz_quat := Basis.looking_at(orbit_fwd, radial_out).get_rotation_quaternion()
						var cur_q := transform.basis.get_rotation_quaternion()
						transform.basis = Basis(cur_q.slerp(horiz_quat, clampf((1.8 * align_ramp) * delta, 0.0, 1.0))).orthonormalized()

	# --- Lightspeed Jump (X button / V key; hold to arm boresight reticle, keep holding to warp!) ---
	if _jump_cooldown_timer > 0.0:
		_jump_cooldown_timer = maxf(0.0, _jump_cooldown_timer - delta)
	var jump_pressed := Input.is_action_pressed("jump")
	var warping_active := _jump_timer > 0.0 or _jump_holding

	if not warping_active:
		if Input.is_action_just_pressed("jump") and _jump_cooldown_timer > 0.0 and _sfx:
			_sfx.play("warp_denied", -11.0)
		if jump_pressed and _jump_cooldown_timer <= 0.0:
			if not _jump_arming and _jump_sfx_player and _jump_sfx_player.stream and not (_sfx and _sfx.muted):
				_jump_sfx_fading = false
				_jump_sfx_player.volume_db = -5.0
				_jump_sfx_player.play()
			_jump_arming = true
			_jump_arm_timer = minf(_jump_arm_timer + delta, jump_arm_duration)
			if _jump_arm_timer >= jump_arm_duration:
				_jump_arming = false
				_jump_arm_timer = 0.0
				_jump_timer = jump_duration
				_jump_holding = false
				_jump_hold_time = 0.0
				_jump_cooldown_timer = jump_cooldown
				_jump_dir = (-transform.basis.z).normalized()
		else:
			# Early release cancels arming cleanly (works as on-demand camera-centering aim mode!)
			if _jump_arming and _jump_sfx_player and _jump_sfx_player.playing:
				_jump_sfx_fading = true
			_jump_arming = false
			_jump_arm_timer = 0.0

	if _jump_sfx_fading and _jump_sfx_player:
		if _jump_sfx_player.playing:
			_jump_sfx_player.volume_db -= 42.0 * delta
			if _jump_sfx_player.volume_db <= -36.0:
				_jump_sfx_player.stop()
				_jump_sfx_fading = false
		else:
			_jump_sfx_fading = false

	var jump_move := Vector3.ZERO
	if _jump_timer > 0.0:
		var prev_u := 1.0 - (_jump_timer / jump_duration)
		_jump_timer = maxf(0.0, _jump_timer - delta)
		var curr_u := 1.0 - (_jump_timer / jump_duration)
		# Ease-in exponential: slow wind-up accelerating rapidly to arrival
		var denom := maxf(pow(2.0, jump_exponent) - 1.0, 0.001)
		var s_prev := (pow(2.0, jump_exponent * prev_u) - 1.0) / denom
		var s_curr := (pow(2.0, jump_exponent * curr_u) - 1.0) / denom
		jump_move = _jump_dir * ((s_curr - s_prev) * jump_distance)
		# If still holding jump at the end of the ramp-up, keep accelerating exponentially!
		if _jump_timer <= 0.0 and jump_pressed:
			_jump_holding = true
			_jump_hold_time = 0.0
	elif _jump_holding:
		if jump_pressed:
			_jump_hold_time += delta
			var denom := maxf(pow(2.0, jump_exponent) - 1.0, 0.001)
			var base_peak_speed := (jump_distance / maxf(jump_duration, 0.05)) * (pow(2.0, jump_exponent) * jump_exponent * log(2.0) / denom)
			var hold_speed := minf(base_peak_speed * pow(2.0, _jump_hold_time * 1.4), 15000.0)
			jump_move = _jump_dir * (hold_speed * delta)
			_jump_cooldown_timer = jump_cooldown
		else:
			_jump_holding = false
			_jump_hold_time = 0.0

	global_position += velocity * delta + jump_move

	# --- Smooth 3rd-person chase camera (centers directly behind ship while arming/warping OR sustained rolling) ---
	var warp_aim := 1.0 if (_jump_arming or _jump_timer > 0.0 or _jump_holding) else 0.0
	var roll_aim := clampf((absf(_roll_velocity) - 0.25) / 1.5, 0.0, 1.0)
	var aim_target := maxf(warp_aim, roll_aim * roll_aim)
	var aim_rate := 7.5 if warp_aim > 0.5 else (3.6 if roll_aim > 0.1 else 4.2)
	_cam_aim_blend = lerpf(_cam_aim_blend, aim_target, 1.0 - exp(-aim_rate * delta))
	if _camera_rig and _camera_rig.is_inside_tree():
		var follow_mult := lerpf(1.0, 3.2, _cam_aim_blend)
		var rot_mult := lerpf(1.0, 3.2, _cam_aim_blend)
		var pos_alpha := 1.0 - exp(-(camera_follow_sharpness * follow_mult) * delta)
		var rot_alpha := 1.0 - exp(-(camera_rot_sharpness * rot_mult) * delta)
		var smooth_pos := _camera_rig.global_position.lerp(global_position, pos_alpha)
		# Eliminate steady-state velocity lag completely while priming/warping so the reticle is 100% dead-center
		_camera_rig.global_position = smooth_pos.lerp(global_position, _cam_aim_blend * _cam_aim_blend)
		var target_quat := transform.basis.get_rotation_quaternion()
		var cur_quat := _camera_rig.transform.basis.get_rotation_quaternion()
		var smooth_quat := cur_quat.slerp(target_quat, rot_alpha)
		_camera_rig.transform.basis = Basis(smooth_quat.slerp(target_quat, _cam_aim_blend * _cam_aim_blend)).orthonormalized()
		if _camera:
			_orbit_cam_blend = lerpf(_orbit_cam_blend, 1.0 if _orbital_lock_active else 0.0, 1.0 - exp(-2.5 * delta))
			var aim_offset := Vector3(0.0, 0.08, 8.2)
			var orbit_offset := Vector3(3.2, 5.4, 12.2)
			var base_offset := camera_offset.lerp(orbit_offset, _orbit_cam_blend)
			var cur_offset := base_offset.lerp(aim_offset, _cam_aim_blend)
			var orbit_look := Vector3(-0.6, -3.4, -9.5)
			var base_look := Vector3(0.0, 0.35, -6.0).lerp(orbit_look, _orbit_cam_blend)
			var cur_look := base_look.lerp(Vector3(0.0, 0.08, -100.0), _cam_aim_blend)
			_camera.transform = Transform3D(Basis.looking_at((cur_look - cur_offset).normalized(), Vector3.UP), cur_offset)
	# Tie camera FOV strictly to ACTUAL ship speed + orbital lock wide cinematic view + warp kick
	if _camera:
		var spd_ratio := clampf((velocity.length() - max_speed) / maxf(boost_max_speed - max_speed, 1.0), 0.0, 1.0)
		var jump_kick := get_jump_streak() * 34.0
		var orbit_fov := _orbit_cam_blend * 16.0
		var target_fov := lerpf(72.0, 82.0, spd_ratio) + orbit_fov + jump_kick
		var is_jumping := jump_kick > 0.1
		if _fov_was_jumping and not is_jumping:
			_fov_return_from = _camera.fov
			_fov_return_timer = FOV_RETURN_DURATION
			if _jump_sfx_player and _jump_sfx_player.playing:
				_jump_sfx_fading = true
			if _sfx:
				_sfx.play("hyperspace_exit", -3.0)
		_fov_was_jumping = is_jumping

		if is_jumping:
			_fov_return_timer = 0.0
			_camera.fov = lerpf(_camera.fov, target_fov, clampf(10.0 * delta, 0.0, 1.0))
		elif _fov_return_timer > 0.0:
			_fov_return_timer = maxf(0.0, _fov_return_timer - delta)
			var u := 1.0 - (_fov_return_timer / FOV_RETURN_DURATION)
			var ease_out := 1.0 - pow(1.0 - u, 3.0)
			_camera.fov = lerpf(_fov_return_from, target_fov, ease_out)
		else:
			_camera.fov = lerpf(_camera.fov, target_fov, clampf(3.0 * delta, 0.0, 1.0))

func _apply_waypoint_aim_assist(delta: float, stick_mag: float) -> void:
	if not _world or not _world.has_method("get_aim_assist_targets"):
		return
	var targets: Array[Vector3] = _world.get_aim_assist_targets()
	var fwd := (-transform.basis.z).normalized()
	var best_dir := Vector3.ZERO
	var best_angle := deg_to_rad(5.5) # Tight gentle nudge cone while priming warp drive
	var found := false
	for t_pos in targets:
		var to_t: Vector3 = t_pos - global_position
		var dist: float = to_t.length()
		if dist < 1500.0:
			continue
		var dir_t := to_t / dist
		var ang := acos(clampf(fwd.dot(dir_t), -1.0, 1.0))
		if ang < best_angle:
			best_angle = ang
			best_dir = dir_t
			found = true
	if not found:
		return
	var target_quat := Basis.looking_at(best_dir, transform.basis.y).get_rotation_quaternion()
	var cur_quat := transform.basis.get_rotation_quaternion()
	# Subtle magnetic nudge (not a hard snap) so aiming still takes skill
	var stick_scale := lerpf(1.0, 0.25, clampf(stick_mag, 0.0, 1.0))
	var pull := clampf((1.35 * stick_scale) * delta, 0.0, 1.0)
	transform.basis = Basis(cur_quat.slerp(target_quat, pull)).orthonormalized()

func _process(_delta: float) -> void:
	# Keep the procedural audio ring buffer topped up every render frame (prevents WebGL underrun pops)
	_pump_live_audio()

func _pump_live_audio() -> void:
	if _live_audio_pb == null:
		return
	var avail := _live_audio_pb.get_frames_available()
	if avail <= 0:
		return
	if _live_audio_buf.size() != avail:
		_live_audio_buf.resize(avail)
	var muted := _sfx != null and _sfx.muted
	var normal_mag := clampf(maxf(_forward_mag, _reverse_mag), 0.0, 1.0)
	var boost_mag := _boost_strength
	var main_active := maxf(normal_mag, boost_mag)
	var rcs_mag := clampf(maxf(maxf(absf(_strafe_val), absf(_vertical_val)), absf(_roll_val) * 0.75), 0.0, 1.0)
	var warp_mag := get_jump_streak()

	var target_thr := 0.0 if (muted or main_active < 0.02) else (0.045 * normal_mag + 0.075 * boost_mag)
	var target_rcs := 0.0 if (muted or rcs_mag < 0.015) else (0.016 * rcs_mag)
	# Pan RCS hiss toward the active firing nozzle (strafing right fires the left wing nozzle)
	var target_rcs_pan := clampf(-_strafe_val * 0.68, -0.68, 0.68)
	var target_drone := 0.0 if (muted or warp_mag < 0.05) else (0.09 * warp_mag)
	# Geiger counter click probability per sample (sparse ~3/s -> frantic ~95/s at surface)
	var geiger_rate := 0.0 if (muted or _radiation_level < 0.02) else lerpf(3.0, 95.0, _radiation_level * _radiation_level)
	var geiger_prob := geiger_rate / _live_sr
	var geiger_amp := lerpf(0.08, 0.24, _radiation_level)
	var rad_attack_samples := maxf(1.0, _live_sr * 0.00075) # ~0.75 ms attack matches real WAV
	var rad_decay := pow(0.01, 1.0 / maxf(1.0, _live_sr * 0.0095)) # ~9.5 ms to -40 dB
	var rad_dead_len := int(_live_sr * 0.003) # ~3 ms GM tube dead time

	var inv_sr := 1.0 / _live_sr
	var thr_clk_step := lerpf(lerpf(520.0, 680.0, normal_mag), 1080.0, boost_mag) * inv_sr
	var thr_lp_k := lerpf(0.075, 0.13, boost_mag)
	var rcs_clk_step := lerpf(5600.0, 7800.0, rcs_mag) * inv_sr
	var drone_d1 := lerpf(52.0, 60.0, warp_mag) * inv_sr
	var drone_d2 := lerpf(52.6, 60.7, warp_mag) * inv_sr
	var drone_d3 := lerpf(104.0, 120.0, warp_mag) * inv_sr
	var smooth_k := 0.004 # Per-sample gain smoothing eliminates any zipper/step noise

	for i in avail:
		_thr_gain += (target_thr - _thr_gain) * smooth_k
		_rcs_gain += (target_rcs - _rcs_gain) * smooth_k
		_rcs_pan += (target_rcs_pan - _rcs_pan) * smooth_k
		_drone_gain += (target_drone - _drone_gain) * smooth_k

		var center_out := 0.0
		var rcs_out := 0.0
		# 1. Main thruster + boost: infinite atonal two-stage low-passed 17-bit LFSR rumble
		if _thr_gain > 0.0001:
			_thr_n_phase += thr_clk_step
			if _thr_n_phase >= 1.0:
				_thr_n_phase -= 1.0
				var bt := ((_lfsr_thr >> 0) ^ (_lfsr_thr >> 5)) & 1
				_lfsr_thr = (_lfsr_thr >> 1) | (bt << 16)
				_thr_n_hold = 1.0 if (_lfsr_thr & 1) == 1 else -1.0
			_thr_lp1 += (_thr_n_hold - _thr_lp1) * thr_lp_k
			_thr_lp2 += (_thr_lp1 - _thr_lp2) * thr_lp_k
			center_out += _thr_lp2 * 2.1 * _thr_gain

		# 2. Cold-gas RCS: infinite airy high-passed 17-bit LFSR pressurized gas hiss (stereo panned)
		if _rcs_gain > 0.0001:
			_rcs_n_phase += rcs_clk_step
			if _rcs_n_phase >= 1.0:
				_rcs_n_phase -= 1.0
				var br := ((_lfsr_rcs >> 0) ^ (_lfsr_rcs >> 5)) & 1
				_lfsr_rcs = (_lfsr_rcs >> 1) | (br << 16)
				_rcs_n_hold = 1.0 if (_lfsr_rcs & 1) == 1 else -1.0
			_rcs_hp = 0.72 * (_rcs_hp + _rcs_n_hold - _rcs_prev)
			_rcs_prev = _rcs_n_hold
			rcs_out = clampf(_rcs_hp, -1.0, 1.0) * _rcs_gain

		# 3. Hyperspace transit drone: continuous detuned dual sine bass + subtle tunnel wind
		if _drone_gain > 0.0001:
			_drone_p1 += drone_d1
			if _drone_p1 >= 1.0: _drone_p1 -= 1.0
			_drone_p2 += drone_d2
			if _drone_p2 >= 1.0: _drone_p2 -= 1.0
			_drone_p3 += drone_d3
			if _drone_p3 >= 1.0: _drone_p3 -= 1.0
			var d_osc := sin(_drone_p1 * TAU) * 0.42 + sin(_drone_p2 * TAU) * 0.38 + sin(_drone_p3 * TAU) * 0.20
			center_out += d_osc * _drone_gain

		# 4. Proximity Geiger counter: stochastic Poisson clicks using dual-mode damped piezo resonator
		if _rad_dead_samples > 0:
			_rad_dead_samples -= 1
		if geiger_prob > 0.0:
			var bg := ((_lfsr_rad >> 0) ^ (_lfsr_rad >> 5)) & 1
			_lfsr_rad = (_lfsr_rad >> 1) | (bg << 16)
			var u_rand := float(_lfsr_rad & 0xFFFF) / 65536.0
			if u_rand < geiger_prob and _rad_dead_samples == 0:
				var v := _rad_next_voice
				_rad_next_voice = (_rad_next_voice + 1) & 3
				var pitch_jit := 0.955 + float((_lfsr_rad >> 4) & 0xFF) / 255.0 * 0.09
				var amp_jit := 0.78 + float((_lfsr_rad >> 8) & 0xFF) / 255.0 * 0.22
				_rad_age[v] = 0
				_rad_p1[v] = 0.0
				_rad_p2[v] = 0.0
				_rad_d1[v] = (2050.0 * pitch_jit) * inv_sr
				_rad_d2[v] = (2475.0 * pitch_jit) * inv_sr
				_rad_env[v] = 1.0
				_rad_amp[v] = geiger_amp * amp_jit
				_rad_dead_samples = rad_dead_len
		for v in 4:
			if _rad_age[v] >= 0:
				var p1 := _rad_p1[v] + _rad_d1[v]
				if p1 >= 1.0: p1 -= 1.0
				var p2 := _rad_p2[v] + _rad_d2[v]
				if p2 >= 1.0: p2 -= 1.0
				_rad_p1[v] = p1
				_rad_p2[v] = p2
				var att := minf(1.0, float(_rad_age[v] + 1) / rad_attack_samples)
				var ev := _rad_env[v]
				center_out += (sin(p1 * TAU) * 0.56 + sin(p2 * TAU) * 0.44) * att * ev * _rad_amp[v]
				ev *= rad_decay
				_rad_env[v] = ev
				_rad_age[v] += 1
				if ev < 0.005:
					_rad_age[v] = -1

		# Equal-power stereo pan for the RCS cold-gas nozzle hiss
		var pan_angle := (_rcs_pan * 0.5 + 0.5) * (PI * 0.5)
		var out_l := clampf(center_out + rcs_out * cos(pan_angle) * 1.414, -0.95, 0.95)
		var out_r := clampf(center_out + rcs_out * sin(pan_angle) * 1.414, -0.95, 0.95)
		_live_audio_buf[i] = Vector2(out_l, out_r)
	_live_audio_pb.push_buffer(_live_audio_buf)

func get_speed() -> float:
	return velocity.length()

func get_boost_strength() -> float:
	return _boost_strength

func is_boosting() -> bool:
	return _boost_strength > 0.05

func get_boost_cooldown() -> float:
	return _boost_cooldown_timer

func is_warping() -> bool:
	return _jump_timer > 0.0 or _jump_holding

func is_orbital_locked() -> bool:
	return _orbital_lock_active

func get_orbital_lock_name() -> String:
	return _orbital_lock_name

func get_jump_arm_progress() -> float:
	if not _jump_arming:
		return 0.0
	return clampf(_jump_arm_timer / maxf(jump_arm_duration, 0.05), 0.0, 1.0)

func get_jump_streak() -> float:
	if _jump_holding:
		return 1.0
	if _jump_timer <= 0.0:
		return 0.0
	var u := 1.0 - (_jump_timer / jump_duration)
	# Matches the exact normalized derivative (speed curve) of ease-in exponential displacement:
	# ramps slowly, accelerates furiously, hits 1.0 right before arrival snap.
	return clampf(pow(2.0, jump_exponent * (u - 1.0)), 0.0, 1.0)

func get_jump_dir() -> Vector3:
	return _jump_dir

func get_jump_cooldown() -> float:
	return _jump_cooldown_timer

func is_mouse_captured() -> bool:
	return _mouse_captured

func get_camera() -> Camera3D:
	return _camera

func get_camera_transform() -> Transform3D:
	if _camera and _camera.is_inside_tree():
		return _camera.global_transform
	return Transform3D(transform.basis, global_position + transform.basis * camera_offset)

## Renders the flattened 4-sided pyramid ship and dynamic thruster plume via VectorscopeRenderer.
func draw_vectorscope(r: VectorscopeRenderer, palette: VectorscopePalette, time_sec: float) -> void:
	# Render the ship in camera-relative coordinates so hull edges & the 0.32m nozzle ring
	# keep full float precision even 500+ km from the origin (zero floating-point jitter!).
	var rel_pos := global_position - r.get_camera_world_pos()
	var saved_cam := r.push_camera_relative_space()
	var xf := Transform3D(global_transform.basis, rel_pos)
	var tip := xf * Vector3(0.0, 0.0, -2.1)
	var top_ridge := xf * Vector3(0.0, 0.85, 1.1)
	var bot_keel := xf * Vector3(0.0, -0.45, 1.1)
	var left_wing := xf * Vector3(-1.4, -0.1, 1.15)
	var right_wing := xf * Vector3(1.4, -0.1, 1.15)

	var primary := palette.quaternary
	var occluded_primary := r.get_occluded_color(primary)
	var accent := palette.accent

	# Compute outward face visibility for the 4 side triangles + rear bulkhead
	var hull_center := xf * Vector3(0.0, 0.05, 0.45)
	var f_top_r := _is_tri_visible(r, tip, right_wing, top_ridge, hull_center)
	var f_top_l := _is_tri_visible(r, tip, top_ridge, left_wing, hull_center)
	var f_bot_l := _is_tri_visible(r, tip, left_wing, bot_keel, hull_center)
	var f_bot_r := _is_tri_visible(r, tip, bot_keel, right_wing, hull_center)
	var f_back := _is_tri_visible(r, top_ridge, right_wing, bot_keel, hull_center)

	# Forward leading edges: bright if either adjacent face is front-facing, deep dimmer if occluded
	var leading := [
		[tip, top_ridge, 1.35, f_top_r or f_top_l],
		[tip, right_wing, 1.3, f_top_r or f_bot_r],
		[tip, left_wing, 1.3, f_top_l or f_bot_l],
		[tip, bot_keel, 1.15, f_bot_l or f_bot_r],
	]
	for e in leading:
		var vis: bool = e[3]
		var col: Color = primary if vis else occluded_primary
		var w: float = e[2] if vis else e[2] * 0.82
		r.add_segment_3d(e[0], e[1], col, col, w, 0.0, 0.55, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0)

	# Rear diamond bulkhead
	var rear := [
		[top_ridge, right_wing, f_back or f_top_r],
		[right_wing, bot_keel, f_back or f_bot_r],
		[bot_keel, left_wing, f_back or f_bot_l],
		[left_wing, top_ridge, f_back or f_top_l],
	]
	for e in rear:
		var vis: bool = e[2]
		var col: Color = primary if vis else occluded_primary
		var w: float = 1.1 if vis else 0.85
		r.add_segment_3d(e[0], e[1], col, col, w, 0.0, 0.55, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0)

	# Subtle dashed spine line from nose to tail center (always dimmer since it's interior)
	var tail_center := xf * Vector3(0.0, 0.08, 1.1)
	var spine_col := VectorscopeRenderer.make_occluded_color(accent, 0.55, 0.8)
	r.add_segment_3d(tip, tail_center, spine_col, spine_col, 0.65, 2.2, 0.45, 0.0, 0.0, 3.2, 0.0, 1.0, 1.0, 0.0)

	# Main rear engine nozzle ring (flush on rear bulkhead) + plume on forward thrust OR blue boost
	var boost_active := _boost_timer > 0.0
	var main_active := _forward_mag > 0.03 or boost_active
	var flicker := 0.90 + 0.16 * sin(time_sec * 42.0)
	var plume_col := palette.secondary if boost_active else accent
	var nozzle_center := Vector3(0.0, 0.08, 1.14)
	var nozzle_radius := 0.32
	var nozzle_pts := PackedVector3Array()
	var nozzle_cols := PackedColorArray()
	var nozzle_segs := 24
	var nozzle_col := plume_col if main_active else r.get_occluded_color(primary)
	var arm_p := get_jump_arm_progress()
	if arm_p > 0.0:
		nozzle_col = nozzle_col.lerp(palette.text, arm_p * 0.9)
	for i in range(nozzle_segs):
		var ang: float = TAU * float(i) / float(nozzle_segs)
		nozzle_pts.append(xf * (nozzle_center + Vector3(cos(ang) * nozzle_radius, sin(ang) * nozzle_radius, 0.0)))
		nozzle_cols.append(nozzle_col)
	var nozzle_w := (1.15 if boost_active else 0.85) if main_active else lerpf(0.65, 1.35, arm_p)
	r.add_polyline_3d(nozzle_pts, nozzle_cols, true, nozzle_w, 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

	if main_active:
		var boost_taper := get_boost_strength()
		var drive_mag := maxf(_forward_mag, boost_taper)
		var plume_len := lerpf(lerpf(0.35, 3.1, _forward_mag), 5.0, boost_taper) * flicker
		var ring_count := 10 if boost_taper > 0.35 else 6
		var ring_scroll := time_sec * lerpf(3.2, 5.6, boost_taper)
		for k in range(ring_count):
			var t: float = fposmod(float(k) / float(ring_count) + ring_scroll, 1.0)
			if t < 0.06:
				continue
			var r_k: float = nozzle_radius * (1.0 - t)
			var z_k: float = plume_len * t
			var alpha_k: float = pow(1.0 - t, 1.15) * 0.95 * drive_mag
			var col_k := Color(plume_col.r, plume_col.g, plume_col.b, alpha_k)
			var k_pts := PackedVector3Array()
			var k_cols := PackedColorArray()
			for s in range(20):
				var a: float = TAU * float(s) / 20.0
				k_pts.append(xf * (nozzle_center + Vector3(cos(a) * r_k, sin(a) * r_k, z_k)))
				k_cols.append(col_k)
			r.add_polyline_3d(k_pts, k_cols, true, lerpf(1.0 if boost_active else 0.75, 0.35, t), 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

	# Tiny blue cold-gas RCS thrusters aligned flush to the exact face normals of the hull
	var rcs_col := palette.secondary
	var l_tip := Vector3(0.0, 0.0, -2.1)
	var l_top := Vector3(0.0, 0.85, 1.1)
	var l_bot := Vector3(0.0, -0.45, 1.1)
	var l_left := Vector3(-1.4, -0.1, 1.15)
	var l_right := Vector3(1.4, -0.1, 1.15)
	var l_center := Vector3(0.0, 0.05, 0.45)

	# Retro thrusters (reverse thrust): flush ellipse on upper faces, plume fires STRAIGHT FORWARD
	if _reverse_mag > 0.04:
		var r_len := 0.56 * _reverse_mag * flicker
		var nf_l := _face_nozzle(l_tip, l_top, l_left, 0.58, 0.20, 0.22, l_center)
		var nf_r := _face_nozzle(l_tip, l_right, l_top, 0.58, 0.22, 0.20, l_center)
		_draw_rcs_jet(r, xf, nf_l["pos"], nf_l["normal"], r_len, 0.085, rcs_col, Vector3(0.0, 0.0, -1.0))
		_draw_rcs_jet(r, xf, nf_r["pos"], nf_r["normal"], r_len, 0.085, rcs_col, Vector3(0.0, 0.0, -1.0))

	# Roll RCS force couple (flush on outer wing panels, perpendicular to face normal)
	var roll_mag := absf(_roll_val)
	if roll_mag > 0.04:
		var jet_len := 0.56 * roll_mag * flicker
		if _roll_val < 0.0:
			var n_tr := _face_nozzle(l_tip, l_right, l_top, 0.25, 0.55, 0.20, l_center)
			var n_bl := _face_nozzle(l_tip, l_left, l_bot, 0.25, 0.55, 0.20, l_center)
			_draw_rcs_jet(r, xf, n_tr["pos"], n_tr["normal"], jet_len, 0.095, rcs_col)
			_draw_rcs_jet(r, xf, n_bl["pos"], n_bl["normal"], jet_len, 0.095, rcs_col)
		else:
			var n_tl := _face_nozzle(l_tip, l_top, l_left, 0.25, 0.20, 0.55, l_center)
			var n_br := _face_nozzle(l_tip, l_bot, l_right, 0.25, 0.20, 0.55, l_center)
			_draw_rcs_jet(r, xf, n_tl["pos"], n_tl["normal"], jet_len, 0.095, rcs_col)
			_draw_rcs_jet(r, xf, n_br["pos"], n_br["normal"], jet_len, 0.095, rcs_col)

	# Vertical RCS thrusters: flush ring on chassis plane, exhaust shoots strictly UP / DOWN
	var vert_mag := absf(_vertical_val)
	if vert_mag > 0.04:
		var v_len := 0.52 * vert_mag * flicker
		if _vertical_val > 0.0:
			var n_bl := _face_nozzle(l_tip, l_left, l_bot, 0.28, 0.36, 0.36, l_center)
			var n_br := _face_nozzle(l_tip, l_bot, l_right, 0.28, 0.36, 0.36, l_center)
			_draw_rcs_jet(r, xf, n_bl["pos"], n_bl["normal"], v_len, 0.085, rcs_col, Vector3(0.0, -1.0, 0.0))
			_draw_rcs_jet(r, xf, n_br["pos"], n_br["normal"], v_len, 0.085, rcs_col, Vector3(0.0, -1.0, 0.0))
		else:
			var n_tl := _face_nozzle(l_tip, l_top, l_left, 0.28, 0.36, 0.36, l_center)
			var n_tr := _face_nozzle(l_tip, l_right, l_top, 0.28, 0.36, 0.36, l_center)
			_draw_rcs_jet(r, xf, n_tl["pos"], n_tl["normal"], v_len, 0.085, rcs_col, Vector3(0.0, 1.0, 0.0))
			_draw_rcs_jet(r, xf, n_tr["pos"], n_tr["normal"], v_len, 0.085, rcs_col, Vector3(0.0, 1.0, 0.0))

	# Strafe RCS thrusters: flush ring on chassis plane, exhaust shoots strictly LEFT / RIGHT
	var strafe_mag := absf(_strafe_val)
	if strafe_mag > 0.04:
		var s_len := 0.62 * strafe_mag * flicker
		if _strafe_val > 0.0:
			var n_l := _face_nozzle(l_tip, l_top, l_left, 0.22, 0.14, 0.64, l_center)
			_draw_rcs_jet(r, xf, n_l["pos"], n_l["normal"], s_len, 0.085, rcs_col, Vector3(-1.0, 0.0, 0.0))
		else:
			var n_r := _face_nozzle(l_tip, l_right, l_top, 0.22, 0.64, 0.14, l_center)
			_draw_rcs_jet(r, xf, n_r["pos"], n_r["normal"], s_len, 0.085, rcs_col, Vector3(1.0, 0.0, 0.0))

	r.pop_camera_relative_space(saved_cam)

## Computes an exact flush nozzle position and outward normal on triangle (a, b, c).
func _face_nozzle(a: Vector3, b: Vector3, c: Vector3, wa: float, wb: float, wc: float, hull_center: Vector3) -> Dictionary:
	var pos := a * wa + b * wb + c * wc
	var n := (b - a).cross(c - a).normalized()
	if n.dot(pos - hull_center) < 0.0:
		n = -n
	return {"pos": pos, "normal": n}

func _draw_rcs_jet(
	r: VectorscopeRenderer,
	xf: Transform3D,
	local_origin: Vector3,
	face_normal: Vector3,
	length: float,
	radius: float,
	color: Color,
	exhaust_dir: Vector3 = Vector3.ZERO
) -> void:
	var fn := face_normal.normalized()
	var dir_n := fn if exhaust_dir.length_squared() < 0.001 else exhaust_dir.normalized()
	var ref_up := Vector3.UP if absf(dir_n.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
	var side_a := dir_n.cross(ref_up).normalized()
	var side_b := dir_n.cross(side_a).normalized()

	# Flush nozzle ring lying directly on the chassis face plane
	var fn_up := Vector3.UP if absf(fn.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
	var fn_a := fn.cross(fn_up).normalized()
	var fn_b := fn.cross(fn_a).normalized()
	var ring_pts := PackedVector3Array()
	var ring_cols := PackedColorArray()
	var ring_segs := 16
	for i in range(ring_segs):
		var ang: float = TAU * float(i) / float(ring_segs)
		var offset: Vector3 = (fn_a * cos(ang) + fn_b * sin(ang)) * radius
		ring_pts.append(xf * (local_origin + offset))
		ring_cols.append(color)
	r.add_polyline_3d(ring_pts, ring_cols, true, 0.65, 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

	# 3 narrowing exhaust rings marching strictly along the true thrust direction
	for k in range(1, 4):
		var t: float = float(k) / 4.0
		var r_k: float = radius * (1.0 - t)
		var c_k: Vector3 = local_origin + dir_n * (length * t)
		var col_k := Color(color.r, color.g, color.b, pow(1.0 - t, 1.2) * 0.88)
		var k_pts := PackedVector3Array()
		var k_cols := PackedColorArray()
		for s in range(12):
			var a: float = TAU * float(s) / 12.0
			k_pts.append(xf * (c_k + (side_a * cos(a) + side_b * sin(a)) * r_k))
			k_cols.append(col_k)
		r.add_polyline_3d(k_pts, k_cols, true, lerpf(0.55, 0.3, t), 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

func _is_tri_visible(r: VectorscopeRenderer, a: Vector3, b: Vector3, c: Vector3, hull_center: Vector3) -> bool:
	var f_center: Vector3 = (a + b + c) / 3.0
	var normal: Vector3 = (b - a).cross(c - a)
	if normal.dot(f_center - hull_center) < 0.0:
		normal = -normal
	return r.is_face_front_facing(f_center, normal)

func _setup_camera_rig() -> void:
	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	get_parent().call_deferred("add_child", _camera_rig)
	_camera_rig.set_deferred("global_position", global_position)

	_camera = Camera3D.new()
	_camera.name = "ChaseCamera"
	_camera.position = camera_offset
	_camera.fov = 72.0
	_camera.far = 1500.0
	_camera_rig.add_child(_camera)
	_camera.look_at_from_position(camera_offset, Vector3(0.0, 0.35, -6.0), Vector3.UP)
	_camera.make_current()

func _setup_input_map() -> void:
	_ensure_key_action("move_forward", [KEY_W])
	_ensure_joy_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)

	_ensure_key_action("move_back", [KEY_S])
	_ensure_joy_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)

	_ensure_key_action("move_left", [KEY_A])
	_ensure_joy_axis("move_left", JOY_AXIS_LEFT_X, -1.0)

	_ensure_key_action("move_right", [KEY_D])
	_ensure_joy_axis("move_right", JOY_AXIS_LEFT_X, 1.0)

	_ensure_key_action("move_up", [KEY_E])
	_ensure_joy_button("move_up", JOY_BUTTON_Y)

	_ensure_key_action("move_down", [KEY_Q])
	_ensure_joy_button("move_down", JOY_BUTTON_B)

	_ensure_key_action("turn_left", [KEY_LEFT])
	_ensure_joy_axis("turn_left", JOY_AXIS_RIGHT_X, -1.0)

	_ensure_key_action("turn_right", [KEY_RIGHT])
	_ensure_joy_axis("turn_right", JOY_AXIS_RIGHT_X, 1.0)

	_ensure_key_action("pitch_up", [KEY_UP])
	_ensure_joy_axis("pitch_up", JOY_AXIS_RIGHT_Y, -1.0)

	_ensure_key_action("pitch_down", [KEY_DOWN])
	_ensure_joy_axis("pitch_down", JOY_AXIS_RIGHT_Y, 1.0)

	_ensure_key_action("roll_left", [KEY_Z])
	_ensure_joy_button("roll_left", JOY_BUTTON_LEFT_SHOULDER)

	_ensure_key_action("roll_right", [KEY_C])
	_ensure_joy_button("roll_right", JOY_BUTTON_RIGHT_SHOULDER)

	_ensure_key_action("brake", [KEY_SHIFT])
	_ensure_joy_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)

	_ensure_key_action("jump", [KEY_V])
	_ensure_joy_button("jump", JOY_BUTTON_LEFT_STICK)

	_ensure_key_action("boost", [KEY_SPACE])
	_ensure_joy_axis("boost", JOY_AXIS_TRIGGER_RIGHT, 1.0)

	_ensure_key_action("star_map", [KEY_TAB])
	_ensure_joy_button("star_map", JOY_BUTTON_BACK)

	_ensure_key_action("pause", [KEY_P])
	_ensure_joy_button("pause", JOY_BUTTON_START)

func _ensure_key_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	for keycode in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = keycode
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)

func _ensure_joy_axis(action: StringName, axis: JoyAxis, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	var ev := InputEventJoypadMotion.new()
	ev.device = -1 # Accept input from ALL connected gamepads (generic / multi-slot / virtual)
	ev.axis = axis
	ev.axis_value = value
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

func _ensure_joy_button(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	var ev := InputEventJoypadButton.new()
	ev.device = -1 # Accept input from ALL connected gamepads (generic / multi-slot / virtual)
	ev.button_index = button
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)
