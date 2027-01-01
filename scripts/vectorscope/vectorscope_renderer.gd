class_name VectorscopeRenderer
extends Node2D
## High-precision 3D-to-2D anti-aliased SDF vectorscope beam renderer.
##
## Submits 3D polylines and segments each frame, projects them through either
## perspective or orthographic/isometric camera math, and builds a single batched
## ArrayMesh rendered with `shaders/vectorscope_beam.gdshader`.
##
## Features:
## - True round-capped SDF phosphor beams with hot core + soft colored halo
## - Arc-length dashed/dotted strokes that never warp under perspective
## - Per-stroke trim_end draw-on animation (with bright beam-head tip!)
## - Smooth per-vertex color gradients (e.g. cyan -> indigo spheres)
## - Automatic depth-based attenuation so back edges recede cleanly
## - Optional subtle oscilloscope beam wobble/jitter

@export var beam_shader: Shader
@export var base_line_width: float = 3.2
@export var camera_distance: float = 5.4
@export var focal_scale: float = 320.0
@export var orthographic: bool = false
@export var depth_fade_enabled: bool = true
@export var depth_fade_min: float = 0.14
@export var depth_fade_near: float = -1.15
@export var depth_fade_far: float = 1.15
@export var wobble_amount: float = 0.0
@export var wobble_speed: float = 12.0
@export var perspective_width_scale: float = 0.35
@export var occluded_brightness: float = 0.26
@export var occluded_alpha: float = 1.0
@export var smooth_join_scale: float = 0.0

var _mesh_instance: MeshInstance2D
var _array_mesh: ArrayMesh
var _material: ShaderMaterial
var _time: float = 0.0

# Pooled dynamic arrays for zero-allocation-friendly frame rebuilds
var _verts: PackedVector2Array = PackedVector2Array()
var _uvs: PackedVector2Array = PackedVector2Array()
var _colors: PackedColorArray = PackedColorArray()
var _custom0: PackedFloat32Array = PackedFloat32Array()
var _custom1: PackedFloat32Array = PackedFloat32Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _vert_count: int = 0

var _mesh_flags: int = 0
var _view_basis: Basis = Basis.IDENTITY
var _view_offset: Vector3 = Vector3.ZERO
var _screen_center: Vector2 = Vector2.ZERO
var _scale_factor: float = 1.0
var _erase_mode: bool = false

# Optional free-flying 3D camera projection mode with near-plane clipping
var _camera_mode: bool = false
var _cam_xform: Transform3D = Transform3D.IDENTITY
var _cam_inv_xform: Transform3D = Transform3D.IDENTITY
var _cam_focal_px: float = 500.0
var _cam_near: float = 0.5
var _cam_far: float = 280.0


func set_erase_mode(enabled: bool) -> void:
	_erase_mode = enabled
	if _material != null:
		_material.set_shader_parameter("erase_mode", 1.0 if enabled else 0.0)


func is_erasing() -> bool:
	return _erase_mode


func _ready() -> void:
	_mesh_flags = (
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	)
	_array_mesh = ArrayMesh.new()
	_mesh_instance = MeshInstance2D.new()
	_mesh_instance.mesh = _array_mesh
	if beam_shader == null:
		beam_shader = load("res://shaders/vectorscope_beam.gdshader")
	_material = ShaderMaterial.new()
	_material.shader = beam_shader
	_mesh_instance.material = _material
	add_child(_mesh_instance)


func is_camera_mode() -> bool:
	return _camera_mode


func get_camera_world_pos() -> Vector3:
	return _cam_xform.origin


## Temporarily zeroes the camera origin so nearby geometry (like the ship & its 0.32m nozzle ring)
## can be drawn in camera-relative coordinates with full 32-bit float precision at any distance!
func push_camera_relative_space() -> Transform3D:
	var saved := _cam_xform
	_cam_xform = Transform3D(_cam_xform.basis, Vector3.ZERO)
	_cam_inv_xform = _cam_xform.affine_inverse()
	return saved


func pop_camera_relative_space(saved: Transform3D) -> void:
	_cam_xform = saved
	_cam_inv_xform = _cam_xform.affine_inverse()


## Returns a signed facing value (>0 front-facing, <0 back-facing, normalized to -1..1).
func face_facing_dot(face_center_world: Vector3, face_normal_world: Vector3) -> float:
	var n := face_normal_world.normalized()
	if _camera_mode:
		var to_cam := (_cam_xform.origin - face_center_world).normalized()
		return n.dot(to_cam)
	var view_n: Vector3 = (_view_basis * n).normalized()
	return view_n.z


func is_face_front_facing(face_center_world: Vector3, face_normal_world: Vector3) -> bool:
	if _camera_mode:
		return face_normal_world.dot(_cam_xform.origin - face_center_world) > 0.0
	# Fallback for orbit/non-camera mode: view direction is +Z in view space
	var view_n: Vector3 = _view_basis * face_normal_world
	return view_n.z > 0.0


## Returns a richer, deeper/dimmer version of `color` using this renderer's live occlusion knobs.
func get_occluded_color(color: Color) -> Color:
	return VectorscopeRenderer.make_occluded_color(color, occluded_brightness, occluded_alpha)


## Returns a richer, deeper/dimmer version of `color` for edges occluded behind a shape's faces.
static func make_occluded_color(color: Color, brightness: float = 0.34, alpha_mult: float = 0.85) -> Color:
	# Slightly boost saturation and lower value so e.g. bright amber -> deep orange instead of muddy gray
	var h: float = color.h
	var s: float = clampf(color.s * 1.12, 0.0, 1.0)
	var v: float = clampf(color.v * brightness, 0.0, 1.0)
	var out := Color.from_hsv(h, s, v, color.a * alpha_mult)
	return out


func get_segment_count() -> int:
	return _vert_count >> 2


func get_beam_material() -> ShaderMaterial:
	return _material


func begin_frame(
	center: Vector2,
	view_basis: Basis,
	scale_factor: float = 1.0,
	time_sec: float = 0.0,
	view_offset: Vector3 = Vector3.ZERO
) -> void:
	_camera_mode = false
	_screen_center = center
	_view_basis = view_basis
	_scale_factor = scale_factor
	_time = time_sec
	_view_offset = view_offset

	_verts.clear()
	_uvs.clear()
	_colors.clear()
	_custom0.clear()
	_custom1.clear()
	_indices.clear()
	_vert_count = 0

	if _material != null:
		_material.set_shader_parameter("time_sec", _time)


## Starts a frame projected through a full 3D camera Transform3D with near-plane clipping.
func begin_camera_frame(
	viewport_size: Vector2,
	cam_xform: Transform3D,
	fov_deg: float = 72.0,
	near_clip: float = 0.6,
	far_clip: float = 260.0,
	time_sec: float = 0.0,
	scale_factor: float = 1.0
) -> void:
	_camera_mode = true
	_screen_center = viewport_size * 0.5
	_cam_xform = cam_xform
	_cam_inv_xform = cam_xform.affine_inverse()
	_cam_near = max(near_clip, 0.05)
	_cam_far = max(far_clip, _cam_near + 1.0)
	_cam_focal_px = (viewport_size.y * 0.5) / max(tan(deg_to_rad(fov_deg * 0.5)), 0.001)
	_scale_factor = scale_factor
	_time = time_sec

	_verts.clear()
	_uvs.clear()
	_colors.clear()
	_custom0.clear()
	_custom1.clear()
	_indices.clear()
	_vert_count = 0

	if _material != null:
		_material.set_shader_parameter("time_sec", _time)


func end_frame() -> void:
	_array_mesh.clear_surfaces()
	if _vert_count == 0:
		return

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_CUSTOM0] = _custom0
	arrays[Mesh.ARRAY_CUSTOM1] = _custom1
	arrays[Mesh.ARRAY_INDEX] = _indices

	_array_mesh.add_surface_from_arrays(
		Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _mesh_flags
	)


func project_point(p: Vector3) -> Vector3:
	# Returns (screen_x, screen_y, view_z) where view_z > 0 is closer to camera.
	var vp: Vector3 = _view_basis * p + _view_offset
	if orthographic:
		var sx: float = _screen_center.x + vp.x * focal_scale * _scale_factor * 0.19
		var sy: float = _screen_center.y - vp.y * focal_scale * _scale_factor * 0.19
		return Vector3(sx, sy, vp.z)
	else:
		var z_cam: float = max(camera_distance - vp.z, 0.35)
		var inv_z: float = (focal_scale * _scale_factor) / z_cam
		return Vector3(
			_screen_center.x + vp.x * inv_z,
			_screen_center.y - vp.y * inv_z,
			vp.z
		)


func _compute_depth_alpha(view_z: float, override_fade: float) -> float:
	if not depth_fade_enabled or override_fade <= 0.0:
		return 1.0
	var t: float = clamp((view_z - depth_fade_near) / max(depth_fade_far - depth_fade_near, 0.001), 0.0, 1.0)
	var min_a: float = lerp(1.0, depth_fade_min, override_fade)
	return lerp(min_a, 1.0, t)


func _apply_wobble(pt: Vector2, seed_val: float) -> Vector2:
	if wobble_amount <= 0.0001:
		return pt
	var wx: float = sin(_time * wobble_speed + seed_val * 13.7 + pt.y * 0.04)
	var wy: float = cos(_time * (wobble_speed * 0.83) + seed_val * 7.3 + pt.x * 0.04)
	return pt + Vector2(wx, wy) * wobble_amount


## Draws a single 3D line segment with full vectorscope parameters.
func add_segment_3d(
	a: Vector3,
	b: Vector3,
	color_a: Color,
	color_b: Color,
	width_mult: float = 1.0,
	dash_freq: float = 0.0,
	dash_duty: float = 0.55,
	dash_phase: float = 0.0,
	arc_a: float = 0.0,
	arc_b: float = 1.0,
	prog_a: float = 0.0,
	prog_b: float = 1.0,
	trim_end: float = 1.0,
	depth_fade_strength: float = 1.0,
	smooth_join: bool = false
) -> void:
	if trim_end <= 0.001:
		return

	if _camera_mode:
		_add_segment_camera_3d(
			a, b, color_a, color_b, width_mult,
			dash_freq, dash_duty, dash_phase,
			arc_a, arc_b, prog_a, prog_b,
			trim_end, depth_fade_strength, smooth_join
		)
		return

	var pa: Vector3 = project_point(a)
	var pb: Vector3 = project_point(b)
	var s2a := Vector2(pa.x, pa.y)
	var s2b := Vector2(pb.x, pb.y)
	if wobble_amount > 0.0001:
		s2a = _apply_wobble(s2a, a.x + a.y * 3.1 + a.z * 7.7)
		s2b = _apply_wobble(s2b, b.x + b.y * 3.1 + b.z * 7.7)

	var da: float = _compute_depth_alpha(pa.z, depth_fade_strength)
	var db: float = _compute_depth_alpha(pb.z, depth_fade_strength)

	# Normalized 0..1 depth factor (0 = far/behind hologram, 1 = near/front)
	# Passed in CUSTOM1.y so the beam shader can lower luminance and shift far lines cooler.
	var depth_t_a: float = clamp((pa.z - depth_fade_near) / max(depth_fade_far - depth_fade_near, 0.001), 0.0, 1.0)
	var depth_t_b: float = clamp((pb.z - depth_fade_near) / max(depth_fade_far - depth_fade_near, 0.001), 0.0, 1.0)
	if not depth_fade_enabled or depth_fade_strength <= 0.0:
		depth_t_a = 1.0
		depth_t_b = 1.0

	var ca := Color(color_a.r, color_a.g, color_a.b, color_a.a * da)
	var cb := Color(color_b.r, color_b.g, color_b.b, color_b.a * db)

	var wa: float = base_line_width * width_mult
	var wb: float = base_line_width * width_mult
	if not orthographic and perspective_width_scale > 0.001:
		wa *= clamp(1.0 + pa.z * 0.14 * perspective_width_scale, 0.65, 1.55)
		wb *= clamp(1.0 + pb.z * 0.14 * perspective_width_scale, 0.65, 1.55)

	_emit_quad_2d(
		s2a, s2b, ca, cb, wa, wb,
		arc_a, arc_b, prog_a, prog_b,
		dash_freq, dash_duty, dash_phase, trim_end,
		depth_t_a, depth_t_b
	)


func _add_segment_camera_3d(
	a: Vector3,
	b: Vector3,
	color_a: Color,
	color_b: Color,
	width_mult: float,
	dash_freq: float,
	dash_duty: float,
	dash_phase: float,
	arc_a: float,
	arc_b: float,
	prog_a: float,
	prog_b: float,
	trim_end: float,
	depth_fade_strength: float,
	smooth_join: bool = false
) -> void:
	# Transform world points into camera space where -Z is forward
	var va: Vector3 = _cam_inv_xform * a
	var vb: Vector3 = _cam_inv_xform * b
	var za: float = -va.z
	var zb: float = -vb.z

	if za < _cam_near and zb < _cam_near:
		return

	var ca_out: Color = color_a
	var cb_out: Color = color_b
	var aa: float = arc_a
	var ab: float = arc_b
	var pa_prog: float = prog_a
	var pb_prog: float = prog_b

	# Clip against near plane
	if za < _cam_near:
		var t: float = (_cam_near - za) / (zb - za)
		va = va.lerp(vb, t)
		za = _cam_near
		ca_out = color_a.lerp(color_b, t)
		aa = lerp(arc_a, arc_b, t)
		pa_prog = lerp(prog_a, prog_b, t)
	elif zb < _cam_near:
		var t: float = (_cam_near - za) / (zb - za)
		vb = va.lerp(vb, t)
		zb = _cam_near
		cb_out = color_a.lerp(color_b, t)
		ab = lerp(arc_a, arc_b, t)
		pb_prog = lerp(prog_a, prog_b, t)

	var inv_za: float = _cam_focal_px / za
	var inv_zb: float = _cam_focal_px / zb
	var s2a := Vector2(_screen_center.x + va.x * inv_za, _screen_center.y - va.y * inv_za)
	var s2b := Vector2(_screen_center.x + vb.x * inv_zb, _screen_center.y - vb.y * inv_zb)

	if wobble_amount > 0.0001:
		s2a = _apply_wobble(s2a, a.x + a.y * 3.1 + a.z * 7.7)
		s2b = _apply_wobble(s2b, b.x + b.y * 3.1 + b.z * 7.7)

	# Quick viewport reject for far-off segments
	var pad := 120.0
	var max_x := _screen_center.x * 2.0 + pad
	var max_y := _screen_center.y * 2.0 + pad
	if (s2a.x < -pad and s2b.x < -pad) or (s2a.x > max_x and s2b.x > max_x):
		return
	if (s2a.y < -pad and s2b.y < -pad) or (s2a.y > max_y and s2b.y > max_y):
		return

	var depth_t_a: float = 1.0 - clamp((za - _cam_near) / max(_cam_far - _cam_near, 0.001), 0.0, 1.0)
	var depth_t_b: float = 1.0 - clamp((zb - _cam_near) / max(_cam_far - _cam_near, 0.001), 0.0, 1.0)
	if not depth_fade_enabled or depth_fade_strength <= 0.0:
		depth_t_a = 1.0
		depth_t_b = 1.0

	var min_a: float = lerp(1.0, depth_fade_min, depth_fade_strength)
	var da: float = lerp(min_a, 1.0, depth_t_a)
	var db: float = lerp(min_a, 1.0, depth_t_b)
	var final_ca := Color(ca_out.r, ca_out.g, ca_out.b, ca_out.a * da)
	var final_cb := Color(cb_out.r, cb_out.g, cb_out.b, cb_out.a * db)

	var wa: float = base_line_width * width_mult * clamp(28.0 / max(za, 6.0), 0.72, 2.2)
	var wb: float = base_line_width * width_mult * clamp(28.0 / max(zb, 6.0), 0.72, 2.2)

	# Compensate for additive blending blowout when distant multi-edge polyhedra collapse
	# into a few pixels — WITHOUT punishing high-segment smooth curves (like gate rings),
	# whose individual segments are tiny even when the ring itself is large on screen.
	var avg_z: float = (za + zb) * 0.5
	var dist_atten: float = 1.0 - smoothstep(140.0, 520.0, avg_z) * 0.52
	var energy_comp: float = dist_atten
	if not smooth_join:
		var seg_len_px: float = s2a.distance_to(s2b)
		var px_atten: float = smoothstep(0.5, 14.0, seg_len_px)
		energy_comp *= lerpf(0.26, 1.0, px_atten)
	final_ca.a *= energy_comp
	final_cb.a *= energy_comp

	_emit_quad_2d(
		s2a, s2b, final_ca, final_cb, wa, wb,
		aa, ab, pa_prog, pb_prog,
		dash_freq, dash_duty, dash_phase, trim_end,
		depth_t_a, depth_t_b, smooth_join
	)


## Draws a connected 3D polyline with exact cumulative arc length and smooth trim_end.
func add_polyline_3d(
	points: PackedVector3Array,
	colors: PackedColorArray,
	closed: bool = false,
	width_mult: float = 1.0,
	dash_freq: float = 0.0,
	dash_duty: float = 0.55,
	dash_phase: float = 0.0,
	trim_end: float = 1.0,
	depth_fade_strength: float = 1.0,
	local_transform: Transform3D = Transform3D.IDENTITY,
	smooth_join: bool = false
) -> void:
	var n: int = points.size()
	if n < 2 or trim_end <= 0.001:
		return

	var seg_count: int = n if closed else n - 1
	var total_len: float = 0.0
	var cum_len := PackedFloat32Array()
	cum_len.resize(seg_count + 1)
	cum_len[0] = 0.0

	var xformed := PackedVector3Array()
	xformed.resize(n)
	for i in range(n):
		xformed[i] = local_transform * points[i]

	for i in range(seg_count):
		var j: int = (i + 1) % n
		total_len += xformed[i].distance_to(xformed[j])
		cum_len[i + 1] = total_len

	if total_len < 0.0001:
		return

	var has_per_vert_colors: bool = colors.size() == n
	var default_col: Color = colors[0] if colors.size() > 0 else Color.WHITE

	for i in range(seg_count):
		var j: int = (i + 1) % n
		var prog_a: float = cum_len[i] / total_len
		var prog_b: float = cum_len[j if not (closed and i == seg_count - 1) else seg_count] / total_len
		if closed and i == seg_count - 1:
			prog_b = 1.0
		if _erase_mode:
			if prog_b < (1.0 - trim_end):
				continue
		elif prog_a > trim_end:
			break
		var ca: Color = colors[i] if has_per_vert_colors else default_col
		var cb: Color = colors[j] if has_per_vert_colors else default_col
		add_segment_3d(
			xformed[i], xformed[j],
			ca, cb,
			width_mult, dash_freq, dash_duty, dash_phase,
			cum_len[i], cum_len[i + 1],
			prog_a, prog_b, trim_end,
			depth_fade_strength, smooth_join
		)


## Draws a flat 2D line segment (ideal for subtle HUD grids, reticles, and crosshair ticks).
func add_segment_2d(
	a: Vector2,
	b: Vector2,
	color: Color,
	width_mult: float = 0.6,
	dash_freq: float = 0.0,
	dash_duty: float = 0.5,
	trim_end: float = 1.0
) -> void:
	if trim_end <= 0.001:
		return
	var seg_len: float = a.distance_to(b)
	var w: float = base_line_width * width_mult
	_emit_quad_2d(
		a, b, color, color, w, w,
		0.0, seg_len, 0.0, 1.0,
		dash_freq, dash_duty, 0.0, trim_end,
		1.0, 1.0
	)


func _emit_quad_2d(
	a: Vector2,
	b: Vector2,
	ca: Color,
	cb: Color,
	wa: float,
	wb: float,
	arc_a: float,
	arc_b: float,
	prog_a: float,
	prog_b: float,
	dash_freq: float,
	dash_duty: float,
	dash_phase: float,
	trim_end: float,
	depth_t_a: float = 1.0,
	depth_t_b: float = 1.0,
	smooth_join: bool = false
) -> void:
	var dir: Vector2 = b - a
	var seg_len: float = dir.length()
	if seg_len < 0.05:
		return
	var tangent: Vector2 = dir / seg_len
	var normal := Vector2(-tangent.y, tangent.x)

	# Scale the minimum pixel floor by _scale_factor so thin lines remain visible at any resolution
	# without clamping all nearby shapes to the exact same width.
	var min_half_w: float = 1.35 * max(_scale_factor, 0.25)
	var half_wa: float = max(wa, min_half_w)
	var half_wb: float = max(wb, min_half_w)
	var half_avg: float = (half_wa + half_wb) * 0.5
	# For smooth continuous curves (globes, rings), keep endcap extension tiny so
	# additive blending doesn't create bright overlapping "joint" beads at vertices.
	var cap_scale: float = smooth_join_scale if smooth_join else 1.0
	var ext_a: float = half_wa * cap_scale
	var ext_b: float = half_wb * cap_scale

	# Extend endpoints by half width so round caps fit cleanly inside the quad
	var p0: Vector2 = a - tangent * ext_a - normal * half_wa
	var p1: Vector2 = a - tangent * ext_a + normal * half_wa
	var p2: Vector2 = b + tangent * ext_b + normal * half_wb
	var p3: Vector2 = b + tangent * ext_b - normal * half_wb

	var cap_ratio: float = (seg_len * 0.5) / max(half_avg, 0.001)
	var z_ext: float = 1.0 if smooth_join else (1.0 + 1.0 / max(cap_ratio, 0.001))

	var idx_base: int = _vert_count
	_verts.append(p0)
	_verts.append(p1)
	_verts.append(p2)
	_verts.append(p3)

	_uvs.append(Vector2(arc_a, -1.0))
	_uvs.append(Vector2(arc_a, 1.0))
	_uvs.append(Vector2(arc_b, 1.0))
	_uvs.append(Vector2(arc_b, -1.0))

	_colors.append(ca)
	_colors.append(ca)
	_colors.append(cb)
	_colors.append(cb)

	# Zero-allocation direct appends (avoids allocating 3 temporary Array objects per segment!)
	# CUSTOM0: (progress, dash_freq, cap_ratio, dash_duty)
	_custom0.append(prog_a); _custom0.append(dash_freq); _custom0.append(cap_ratio); _custom0.append(dash_duty)
	_custom0.append(prog_a); _custom0.append(dash_freq); _custom0.append(cap_ratio); _custom0.append(dash_duty)
	_custom0.append(prog_b); _custom0.append(dash_freq); _custom0.append(cap_ratio); _custom0.append(dash_duty)
	_custom0.append(prog_b); _custom0.append(dash_freq); _custom0.append(cap_ratio); _custom0.append(dash_duty)

	# CUSTOM1: (trim_end, depth_t, cap_coord_z, dash_phase)
	_custom1.append(trim_end); _custom1.append(depth_t_a); _custom1.append(-z_ext); _custom1.append(dash_phase)
	_custom1.append(trim_end); _custom1.append(depth_t_a); _custom1.append(-z_ext); _custom1.append(dash_phase)
	_custom1.append(trim_end); _custom1.append(depth_t_b); _custom1.append(z_ext); _custom1.append(dash_phase)
	_custom1.append(trim_end); _custom1.append(depth_t_b); _custom1.append(z_ext); _custom1.append(dash_phase)

	_indices.append(idx_base)
	_indices.append(idx_base + 1)
	_indices.append(idx_base + 2)
	_indices.append(idx_base)
	_indices.append(idx_base + 2)
	_indices.append(idx_base + 3)
	_vert_count += 4
