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
@export var boost_cooldown: float = 3.5

@export var jump_distance: float = 300.0
@export var jump_duration: float = 0.75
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
var _mouse_captured: bool = false
var _pending_mouse_delta: Vector2 = Vector2.ZERO
var _forward_mag: float = 0.0
var _reverse_mag: float = 0.0
var _strafe_val: float = 0.0
var _vertical_val: float = 0.0
var _roll_val: float = 0.0
var _roll_velocity: float = 0.0
var _boost_timer: float = 0.0
var _boost_cooldown_timer: float = 0.0
var _jump_timer: float = 0.0
var _jump_cooldown_timer: float = 0.0
var _jump_dir: Vector3 = Vector3.FORWARD
var _local_input: Vector3 = Vector3.ZERO
var _camera_rig: Node3D
var _camera: Camera3D

func _ready() -> void:
	_setup_input_map()
	_setup_camera_rig()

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
	if _mouse_captured:
		_mouse_captured = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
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

	if yaw_delta != 0.0:
		rotate_object_local(Vector3.UP, yaw_delta)
	if pitch_delta != 0.0:
		rotate_object_local(Vector3.RIGHT, pitch_delta)
	if roll_delta != 0.0:
		rotate_object_local(Vector3.FORWARD, -roll_delta)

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

	# --- Blue Forward Boost (A button / F key) ---
	if _boost_cooldown_timer > 0.0:
		_boost_cooldown_timer = maxf(0.0, _boost_cooldown_timer - delta)
	if _boost_timer > 0.0:
		_boost_timer = maxf(0.0, _boost_timer - delta)
	if Input.is_action_just_pressed("boost") and _boost_timer <= 0.0 and _boost_cooldown_timer <= 0.0:
		_boost_timer = boost_duration
		_boost_cooldown_timer = boost_cooldown

	var is_boosting := _boost_timer > 0.0
	# Smooth ramp-in (first 0.25s) and gentle taper-out (last 0.45s) for a sustained, controllable burn
	var boost_factor := get_boost_strength()
	var world_accel := transform.basis * (_local_input * move_accel)
	if is_boosting:
		world_accel += (-transform.basis.z) * (boost_accel * boost_factor)
	velocity += world_accel * delta

	var damp := (brake_damping * braking_strength) if braking else linear_damping
	velocity *= exp(-damp * delta)
	if braking and braking_strength > 0.5 and velocity.length() < 0.08:
		velocity = Vector3.ZERO

	var current_cap := lerpf(max_speed, boost_max_speed, boost_factor)
	if velocity.length() > current_cap:
		# Smoothly bleed back down after boost ends instead of snapping
		if not is_boosting and velocity.length() > max_speed + 0.5:
			var target_spd := lerpf(velocity.length(), max_speed, 0.9 * delta)
			velocity = velocity.normalized() * target_spd
		else:
			velocity = velocity.normalized() * current_cap

	# --- Lightspeed Jump (B button / V key) ---
	if _jump_cooldown_timer > 0.0:
		_jump_cooldown_timer = maxf(0.0, _jump_cooldown_timer - delta)
	if Input.is_action_just_pressed("jump") and _jump_timer <= 0.0 and _jump_cooldown_timer <= 0.0:
		_jump_timer = jump_duration
		_jump_cooldown_timer = jump_cooldown
		_jump_dir = (-transform.basis.z).normalized()

	var jump_move := Vector3.ZERO
	if _jump_timer > 0.0:
		var prev_u := 1.0 - (_jump_timer / jump_duration)
		_jump_timer = maxf(0.0, _jump_timer - delta)
		var curr_u := 1.0 - (_jump_timer / jump_duration)
		# Ease-in exponential: slow wind-up accelerating rapidly to arrival, then instant drop back to base drift
		var denom := maxf(pow(2.0, jump_exponent) - 1.0, 0.001)
		var s_prev := (pow(2.0, jump_exponent * prev_u) - 1.0) / denom
		var s_curr := (pow(2.0, jump_exponent * curr_u) - 1.0) / denom
		jump_move = _jump_dir * ((s_curr - s_prev) * jump_distance)

	global_position += velocity * delta + jump_move

	# --- Smooth 3rd-person chase camera ---
	if _camera_rig and _camera_rig.is_inside_tree():
		var pos_alpha := 1.0 - exp(-(camera_follow_sharpness * (2.6 if _jump_timer > 0.0 else 1.0)) * delta)
		var rot_alpha := 1.0 - exp(-camera_rot_sharpness * delta)
		_camera_rig.global_position = _camera_rig.global_position.lerp(global_position, pos_alpha)
		var target_quat := transform.basis.get_rotation_quaternion()
		var cur_quat := _camera_rig.transform.basis.get_rotation_quaternion()
		_camera_rig.transform.basis = Basis(cur_quat.slerp(target_quat, rot_alpha)).orthonormalized()
	# Tie camera FOV strictly to ACTUAL ship speed + brief warp FOV kick during lightspeed jump
	if _camera:
		var spd_ratio := clampf((velocity.length() - max_speed) / maxf(boost_max_speed - max_speed, 1.0), 0.0, 1.0)
		var jump_kick := get_jump_streak() * 34.0
		var target_fov := lerpf(72.0, 82.0, spd_ratio) + jump_kick
		var fov_rate := 10.0 if jump_kick > 0.1 else (14.0 if _camera.fov > target_fov + 1.5 else 3.0)
		_camera.fov = lerpf(_camera.fov, target_fov, fov_rate * delta)

func get_speed() -> float:
	return velocity.length()

func get_boost_strength() -> float:
	if _boost_timer <= 0.0:
		return 0.0
	var elapsed := boost_duration - _boost_timer
	var ramp_in := smoothstep(0.0, 0.25, elapsed)
	var ramp_out := smoothstep(0.0, 0.45, _boost_timer)
	return minf(ramp_in, ramp_out)

func is_boosting() -> bool:
	return _boost_timer > 0.0

func get_boost_cooldown() -> float:
	return _boost_cooldown_timer

func get_jump_streak() -> float:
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
	var xf := global_transform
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
	var plume_col := palette.secondary if boost_active else accent.lerp(primary, 0.25)
	var nozzle_center := Vector3(0.0, 0.08, 1.14)
	var nozzle_radius := 0.32
	var nozzle_pts := PackedVector3Array()
	var nozzle_cols := PackedColorArray()
	var nozzle_segs := 24
	var nozzle_col := plume_col if main_active else r.get_occluded_color(primary)
	for i in range(nozzle_segs):
		var ang: float = TAU * float(i) / float(nozzle_segs)
		nozzle_pts.append(xf * (nozzle_center + Vector3(cos(ang) * nozzle_radius, sin(ang) * nozzle_radius, 0.0)))
		nozzle_cols.append(nozzle_col)
	r.add_polyline_3d(nozzle_pts, nozzle_cols, true, (1.15 if boost_active else 0.85) if main_active else 0.65, 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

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
	_ensure_joy_button("jump", JOY_BUTTON_X)

	_ensure_key_action("boost", [KEY_SPACE])
	_ensure_joy_button("boost", JOY_BUTTON_A)
	_ensure_joy_axis("boost", JOY_AXIS_TRIGGER_RIGHT, 1.0)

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
	ev.axis = axis
	ev.axis_value = value
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

func _ensure_joy_button(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)
