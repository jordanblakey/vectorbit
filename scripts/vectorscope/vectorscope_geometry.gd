class_name VectorscopeGeometry
extends RefCounted
## Procedural 3D wireframe geometry builders for VectorscopeRenderer.
## Every helper keeps shapes clean, abstract, and geometric so they can be
## composed into splash screens or full 3D hologram game scenes.


static func draw_sphere_rings(
	r: VectorscopeRenderer,
	radius: float,
	lat_rings: int,
	lon_rings: int,
	col_top: Color,
	col_bottom: Color,
	trim_end: float = 1.0,
	width_mult: float = 0.85,
	xform: Transform3D = Transform3D.IDENTITY,
	segments: int = 44
) -> void:
	var erasing: bool = r.is_erasing()
	var center_world: Vector3 = xform.origin
	var lat_step: float = 0.65
	var lat_span: float = 1.0 + float(max(lat_rings - 2, 0)) * lat_step
	# Latitude rings with smooth vertical color gradient + smooth horizon occlusion
	for i in range(1, lat_rings):
		var v: float = float(i) / float(lat_rings)
		var phi: float = lerp(-PI * 0.48, PI * 0.48, v)
		var y: float = sin(phi) * radius
		var ring_r: float = cos(phi) * radius
		var c: Color = col_bottom.lerp(col_top, v)
		var pts := PackedVector3Array()
		var cols := PackedColorArray()
		for s in range(segments):
			var theta: float = TAU * float(s) / float(segments)
			var local_p := Vector3(cos(theta) * ring_r, y, sin(theta) * ring_r)
			pts.append(local_p)
			var sheen: float = clamp(0.5 + 0.5 * (-cos(theta) * 0.65 + sin(phi) * 0.55), 0.0, 1.0)
			var base_c: Color = c.lerp(col_top, sheen * 0.42)
			var occ_c: Color = r.get_occluded_color(base_c)
			var world_p: Vector3 = xform * local_p
			var facing: float = r.face_facing_dot(world_p, world_p - center_world)
			var vis_t: float = smoothstep(-0.08, 0.16, facing)
			cols.append(occ_c.lerp(base_c, vis_t))
		var ring_trim: float
		if erasing:
			var erase_p: float = 1.0 - clamp(trim_end, 0.0, 1.0)
			ring_trim = 1.0 - clamp(erase_p * lat_span - float(i - 1) * lat_step, 0.0, 1.0)
		else:
			ring_trim = clamp(clamp(trim_end, 0.0, 1.0) * lat_span - float(i - 1) * lat_step, 0.0, 1.0)
		r.add_polyline_3d(pts, cols, true, width_mult, 0.0, 0.5, 0.0, ring_trim, 0.0, xform, true)

	var mer_step: float = 0.08
	var mer_span: float = 1.0 + float(max(lon_rings - 1, 0)) * mer_step
	# Longitude meridian rings with smooth horizon occlusion
	for j in range(lon_rings):
		var lon: float = PI * float(j) / float(lon_rings)
		var pts := PackedVector3Array()
		var cols := PackedColorArray()
		for s in range(segments):
			var theta: float = TAU * float(s) / float(segments)
			var px: float = cos(theta) * radius * cos(lon)
			var py: float = sin(theta) * radius
			var pz: float = cos(theta) * radius * sin(lon)
			var local_p := Vector3(px, py, pz)
			pts.append(local_p)
			var v: float = 0.5 + 0.5 * (py / max(radius, 0.001))
			var base_c: Color = col_bottom.lerp(col_top, v)
			var occ_c: Color = r.get_occluded_color(base_c)
			var world_p: Vector3 = xform * local_p
			var facing: float = r.face_facing_dot(world_p, world_p - center_world)
			var vis_t: float = smoothstep(-0.08, 0.16, facing)
			cols.append(occ_c.lerp(base_c, vis_t))
		var mer_trim: float
		if erasing:
			var erase_p: float = 1.0 - clamp(trim_end, 0.0, 1.0)
			mer_trim = 1.0 - clamp(erase_p * mer_span - float(j) * mer_step, 0.0, 1.0)
		else:
			mer_trim = clamp(clamp(trim_end, 0.0, 1.0) * mer_span - float(j) * mer_step, 0.0, 1.0)
		r.add_polyline_3d(pts, cols, true, width_mult * 0.82, 0.0, 0.5, 0.0, mer_trim, 0.0, xform, true)

	# Perspective-exact view-facing silhouette rim (cel-shaded contour circle).
	# Tangent cone from the camera hits the sphere at ring_dist = r^2/d toward cam with radius r*sqrt(1 - r^2/d^2).
	if r.is_camera_mode() and trim_end > 0.01:
		var cam_pos := r.get_camera_world_pos()
		var to_cam := cam_pos - center_world
		var dist := to_cam.length()
		if dist > radius * 1.02:
			var n := to_cam / dist
			var ratio := radius / dist
			var rim_center := center_world + n * (radius * ratio)
			var rim_r := radius * sqrt(maxf(1.0 - ratio * ratio, 0.0))
			var ref_up := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.92 else Vector3.FORWARD
			var side_a := n.cross(ref_up).normalized()
			var side_b := n.cross(side_a).normalized()
			var rim_pts := PackedVector3Array()
			var rim_cols := PackedColorArray()
			var rim_up := xform.basis.y.normalized()
			for s in range(segments):
				var theta: float = TAU * float(s) / float(segments)
				var wp := rim_center + (side_a * cos(theta) + side_b * sin(theta)) * rim_r
				rim_pts.append(wp)
				var v_dir := (wp - center_world).normalized().dot(rim_up)
				var v_t := clampf(0.5 + 0.5 * v_dir, 0.0, 1.0)
				rim_cols.append(col_bottom.lerp(col_top, v_t))
			r.add_polyline_3d(rim_pts, rim_cols, true, width_mult * 1.15, 0.0, 0.5, 0.0, trim_end, 0.0, Transform3D.IDENTITY, true)


static func draw_orbit_ellipse(
	r: VectorscopeRenderer,
	rx: float,
	rz: float,
	color: Color,
	width_mult: float = 1.05,
	dash_freq: float = 0.0,
	dash_duty: float = 0.52,
	dash_phase: float = 0.0,
	trim_end: float = 1.0,
	xform: Transform3D = Transform3D.IDENTITY,
	segments: int = 72,
	arc_span: float = TAU,
	start_angle: float = 0.0
) -> void:
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var is_closed: bool = abs(arc_span - TAU) < 0.001
	var count: int = segments if is_closed else segments + 1
	for i in range(count):
		var t: float = float(i) / float(segments)
		var a: float = start_angle + arc_span * t
		pts.append(Vector3(cos(a) * rx, 0.0, sin(a) * rz))
		cols.append(color)
	# Use depth_fade_strength = 0.0 so distant gate rings don't get crushed to invisible by back_dim_strength;
	# VectorscopeRenderer's screen-space overlap compensation handles distant brightness uniformly.
	r.add_polyline_3d(pts, cols, is_closed, width_mult, dash_freq, dash_duty, dash_phase, trim_end, 0.0, xform, true)


## Draws an extruded geometric prism ribbon arc (inspired by the magenta outer arc
## in the December Holograms reference).
static func draw_prism_ribbon_arc(
	r: VectorscopeRenderer,
	radius: float,
	arc_span: float,
	start_angle: float,
	segment_count: int,
	box_w: float,
	box_h: float,
	box_d: float,
	color: Color,
	trim_end: float = 1.0,
	width_mult: float = 0.72,
	twist_rate: float = 0.14,
	xform: Transform3D = Transform3D.IDENTITY
) -> void:
	var clamped_trim: float = clamp(trim_end, 0.0, 1.0)
	if clamped_trim <= 0.001:
		return

	var erasing: bool = r.is_erasing()
	var start_idx: int = 0
	var end_idx: int = segment_count
	var edge_pos: float = clamped_trim * float(segment_count)

	if erasing:
		# Draw-through: erase from start_idx -> end_idx in the exact same direction it drew on!
		var erase_pos: float = (1.0 - clamped_trim) * float(segment_count)
		start_idx = int(floor(erase_pos))
		end_idx = segment_count
		for i in range(start_idx, end_idx):
			var t: float = float(i) / float(max(segment_count - 1, 1))
			var ang: float = start_angle + arc_span * t
			var pos := Vector3(cos(ang) * radius, sin(ang) * radius, 0.0)
			var local_b := Basis.from_euler(Vector3(ang * 0.25 + float(i) * twist_rate, ang * 0.5, ang))
			var seg_xform := xform * Transform3D(local_b, pos)
			var seg_fade: float = 1.0
			if i == start_idx and clamped_trim < 0.999:
				seg_fade = clamp(1.0 - (erase_pos - float(i)), 0.15, 1.0)
			var c := Color(color.r, color.g, color.b, color.a * (0.72 + 0.28 * sin(t * PI)) * seg_fade)
			draw_box(r, Vector3(box_w, box_h, box_d), c, width_mult, 1.0, seg_xform)
	else:
		end_idx = int(ceil(edge_pos))
		for i in range(start_idx, end_idx):
			var t: float = float(i) / float(max(segment_count - 1, 1))
			var ang: float = start_angle + arc_span * t
			var pos := Vector3(cos(ang) * radius, sin(ang) * radius, 0.0)
			var local_b := Basis.from_euler(Vector3(ang * 0.25 + float(i) * twist_rate, ang * 0.5, ang))
			var seg_xform := xform * Transform3D(local_b, pos)
			var seg_fade: float = 1.0
			if i == end_idx - 1 and clamped_trim < 0.999:
				seg_fade = clamp(edge_pos - float(i), 0.15, 1.0)
			var c := Color(color.r, color.g, color.b, color.a * (0.72 + 0.28 * sin(t * PI)) * seg_fade)
			draw_box(r, Vector3(box_w, box_h, box_d), c, width_mult, 1.0, seg_xform)


static func draw_box(
	r: VectorscopeRenderer,
	size: Vector3,
	color: Color,
	width_mult: float = 0.9,
	trim_end: float = 1.0,
	xform: Transform3D = Transform3D.IDENTITY,
	dash_freq: float = 0.0,
	_depth_fade: float = 0.75
) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var v: Array[Vector3] = [
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz),
		Vector3(hx, -hy, hz),   Vector3(-hx, -hy, hz),
		Vector3(-hx, hy, -hz),  Vector3(hx, hy, -hz),
		Vector3(hx, hy, hz),    Vector3(-hx, hy, hz),
	]
	# Outward face centers & normals (0:-Y, 1:+Y, 2:-Z, 3:+Z, 4:-X, 5:+X)
	var face_visible: Array[bool] = [
		r.is_face_front_facing(xform * Vector3(0, -hy, 0), xform.basis * Vector3(0, -1, 0)),
		r.is_face_front_facing(xform * Vector3(0, hy, 0), xform.basis * Vector3(0, 1, 0)),
		r.is_face_front_facing(xform * Vector3(0, 0, -hz), xform.basis * Vector3(0, 0, -1)),
		r.is_face_front_facing(xform * Vector3(0, 0, hz), xform.basis * Vector3(0, 0, 1)),
		r.is_face_front_facing(xform * Vector3(-hx, 0, 0), xform.basis * Vector3(-1, 0, 0)),
		r.is_face_front_facing(xform * Vector3(hx, 0, 0), xform.basis * Vector3(1, 0, 0)),
	]
	var occluded_col: Color = r.get_occluded_color(color)
	var edges: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 0),
		Vector2i(4, 5), Vector2i(5, 6), Vector2i(6, 7), Vector2i(7, 4),
		Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
	]
	var edge_faces: Array[Vector2i] = [
		Vector2i(0, 2), Vector2i(0, 5), Vector2i(0, 3), Vector2i(0, 4),
		Vector2i(1, 2), Vector2i(1, 5), Vector2i(1, 3), Vector2i(1, 4),
		Vector2i(2, 4), Vector2i(2, 5), Vector2i(3, 5), Vector2i(3, 4),
	]
	for idx in range(edges.size()):
		var e: Vector2i = edges[idx]
		var ef: Vector2i = edge_faces[idx]
		var is_vis: bool = face_visible[ef.x] or face_visible[ef.y]
		var edge_col: Color = color if is_vis else occluded_col
		var edge_w: float = width_mult if is_vis else width_mult * 0.82
		var e_trim: float = clamp(trim_end * 1.6 - float(idx) * 0.05, 0.0, 1.0)
		var a: Vector3 = xform * v[e.x]
		var b: Vector3 = xform * v[e.y]
		r.add_segment_3d(a, b, edge_col, edge_col, edge_w, dash_freq, 0.55, 0.0, 0.0, a.distance_to(b), 0.0, 1.0, e_trim, 0.0)


# Precomputed static unit polyhedron topology (avoids per-frame Dictionary/Array allocations)
const _OCTA_VERTS: Array[Vector3] = [
	Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0),
	Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0),
	Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
]
const _OCTA_TRIS: Array[Vector3i] = [
	Vector3i(0, 4, 2), Vector3i(0, 3, 4), Vector3i(0, 5, 3), Vector3i(0, 2, 5),
	Vector3i(1, 2, 4), Vector3i(1, 4, 3), Vector3i(1, 3, 5), Vector3i(1, 5, 2),
]
static var _octa_topo: Dictionary = {}
static var _ico_topo: Dictionary = {}

static func _build_topology(verts: Array[Vector3], tris: Array[Vector3i]) -> Dictionary:
	var face_centers: Array[Vector3] = []
	var face_normals: Array[Vector3] = []
	var edge_map := {}
	var edges: Array[Vector2i] = []
	var edge_faces: Array[Vector2i] = []

	for fi in range(tris.size()):
		var t: Vector3i = tris[fi]
		var a: Vector3 = verts[t.x]
		var b: Vector3 = verts[t.y]
		var c: Vector3 = verts[t.z]
		var fc: Vector3 = (a + b + c) / 3.0
		var n: Vector3 = (b - a).cross(c - a)
		if n.dot(fc) < 0.0:
			n = -n
		face_centers.append(fc)
		face_normals.append(n.normalized())

		for pair in [
			Vector2i(mini(t.x, t.y), maxi(t.x, t.y)),
			Vector2i(mini(t.y, t.z), maxi(t.y, t.z)),
			Vector2i(mini(t.z, t.x), maxi(t.z, t.x)),
		]:
			if not edge_map.has(pair):
				edge_map[pair] = edges.size()
				edges.append(pair)
				edge_faces.append(Vector2i(fi, fi))
			else:
				var eidx: int = edge_map[pair]
				edge_faces[eidx] = Vector2i(edge_faces[eidx].x, fi)

	return {
		"verts": verts,
		"face_centers": face_centers,
		"face_normals": face_normals,
		"edges": edges,
		"edge_faces": edge_faces,
	}

static func _get_octa_topo() -> Dictionary:
	if _octa_topo.is_empty():
		_octa_topo = _build_topology(_OCTA_VERTS, _OCTA_TRIS)
	return _octa_topo

static func _get_ico_topo() -> Dictionary:
	if _ico_topo.is_empty():
		var phi: float = (1.0 + sqrt(5.0)) * 0.5
		var raw: Array[Vector3] = [
			Vector3(-1, phi, 0), Vector3(1, phi, 0), Vector3(-1, -phi, 0), Vector3(1, -phi, 0),
			Vector3(0, -1, phi), Vector3(0, 1, phi), Vector3(0, -1, -phi), Vector3(0, 1, -phi),
			Vector3(phi, 0, -1), Vector3(phi, 0, 1), Vector3(-phi, 0, -1), Vector3(-phi, 0, 1),
		]
		var verts: Array[Vector3] = []
		for p in raw:
			verts.append(p.normalized())
		var tris: Array[Vector3i] = [
			Vector3i(0, 11, 5), Vector3i(0, 5, 1), Vector3i(0, 1, 7), Vector3i(0, 7, 10), Vector3i(0, 10, 11),
			Vector3i(1, 5, 9), Vector3i(5, 11, 4), Vector3i(11, 10, 2), Vector3i(10, 7, 6), Vector3i(7, 1, 8),
			Vector3i(3, 9, 4), Vector3i(3, 4, 2), Vector3i(3, 2, 6), Vector3i(3, 6, 8), Vector3i(3, 8, 9),
			Vector3i(4, 9, 5), Vector3i(2, 4, 11), Vector3i(6, 2, 10), Vector3i(8, 6, 7), Vector3i(9, 8, 1),
		]
		_ico_topo = _build_topology(verts, tris)
	return _ico_topo

static func draw_octahedron(
	r: VectorscopeRenderer,
	radius: float,
	color: Color,
	width_mult: float = 1.0,
	trim_end: float = 1.0,
	xform: Transform3D = Transform3D.IDENTITY,
	height_scale: float = 1.0,
	dash_back_freq: float = 0.0
) -> void:
	var topo := _get_octa_topo()
	_draw_cached_convex(r, topo, radius, height_scale, color, width_mult, trim_end, xform, dash_back_freq)


static func draw_icosahedron(
	r: VectorscopeRenderer,
	radius: float,
	color: Color,
	width_mult: float = 0.9,
	trim_end: float = 1.0,
	xform: Transform3D = Transform3D.IDENTITY,
	dash_freq: float = 0.0
) -> void:
	var topo := _get_ico_topo()
	_draw_cached_convex(r, topo, radius, 1.0, color, width_mult, trim_end, xform, dash_freq)


static func _draw_cached_convex(
	r: VectorscopeRenderer,
	topo: Dictionary,
	radius: float,
	height_scale: float,
	color: Color,
	width_mult: float,
	trim_end: float,
	xform: Transform3D,
	dash_freq: float = 0.0
) -> void:
	var verts: Array[Vector3] = topo["verts"]
	var face_centers: Array[Vector3] = topo["face_centers"]
	var face_normals: Array[Vector3] = topo["face_normals"]
	var edges: Array[Vector2i] = topo["edges"]
	var edge_faces: Array[Vector2i] = topo["edge_faces"]

	var f_count: int = face_centers.size()
	var face_vis := PackedByteArray()
	face_vis.resize(f_count)
	var scale_v := Vector3(radius, radius * height_scale, radius)
	var basis: Basis = xform.basis
	var origin: Vector3 = xform.origin
	for fi in range(f_count):
		var fc_w: Vector3 = origin + basis * (face_centers[fi] * scale_v)
		var fn_w: Vector3 = basis * face_normals[fi]
		face_vis[fi] = 1 if r.is_face_front_facing(fc_w, fn_w) else 0

	var occluded_col: Color = r.get_occluded_color(color)
	var occ_w: float = width_mult * 0.82
	var e_count: int = edges.size()
	var step: float = 0.015 if e_count > 16 else 0.045
	var full_trim: bool = trim_end >= 0.999
	for idx in range(e_count):
		var e: Vector2i = edges[idx]
		var ef: Vector2i = edge_faces[idx]
		var is_vis: bool = (face_vis[ef.x] | face_vis[ef.y]) != 0
		var a: Vector3 = origin + basis * (verts[e.x] * scale_v)
		var b: Vector3 = origin + basis * (verts[e.y] * scale_v)
		var col: Color = color if is_vis else occluded_col
		var w: float = width_mult if is_vis else occ_w
		var e_trim: float = 1.0 if full_trim else clampf(trim_end * 1.5 - float(idx) * step, 0.0, 1.0)
		r.add_segment_3d(a, b, col, col, w, dash_freq, 0.55, 0.0, 0.0, 1.0, 0.0, 1.0, e_trim, 0.0)


## Draws a subtle flat blueprint grid with `+` crosshair tick intersections around `center`.
static func draw_blueprint_grid(
	r: VectorscopeRenderer,
	center: Vector2,
	half_extent: float,
	step: float,
	color: Color,
	trim_end: float = 1.0,
	include_ticks: bool = true
) -> void:
	if trim_end <= 0.01:
		return
	var fade_col := Color(color.r, color.g, color.b, color.a * clamp(trim_end, 0.0, 1.0))
	var tick_col := Color(color.r * 1.5, color.g * 1.5, color.b * 1.5, color.a * 1.8 * clamp(trim_end, 0.0, 1.0))
	var count: int = int(floor(half_extent / step))
	for i in range(-count, count + 1):
		var off: float = float(i) * step
		var edge_fade: float = 1.0 - pow(abs(off) / max(half_extent, 1.0), 2.0) * 0.65
		var lc := Color(fade_col.r, fade_col.g, fade_col.b, fade_col.a * edge_fade)
		r.add_segment_2d(
			center + Vector2(-half_extent, off),
			center + Vector2(half_extent, off),
			lc, 0.38
		)
		r.add_segment_2d(
			center + Vector2(off, -half_extent),
			center + Vector2(off, half_extent),
			lc, 0.38
		)

	if include_ticks:
		var tick: float = 5.0
		var ring_pts: Array[Vector2] = [
			Vector2(-half_extent, 0), Vector2(half_extent, 0),
			Vector2(0, -half_extent), Vector2(0, half_extent),
			Vector2(-half_extent * 0.5, -half_extent * 0.5),
			Vector2(half_extent * 0.5, -half_extent * 0.5),
			Vector2(-half_extent * 0.5, half_extent * 0.5),
			Vector2(half_extent * 0.5, half_extent * 0.5),
		]
		for pt in ring_pts:
			var p: Vector2 = center + pt
			r.add_segment_2d(p + Vector2(-tick, 0), p + Vector2(tick, 0), tick_col, 0.5)
			r.add_segment_2d(p + Vector2(0, -tick), p + Vector2(0, tick), tick_col, 0.5)


## Draws a polar HUD reticle with crisp tick marks.
static func draw_polar_reticle(
	r: VectorscopeRenderer,
	center: Vector2,
	radius: float,
	ticks: int,
	tick_len: float,
	color: Color,
	trim_end: float = 1.0,
	rotation_rad: float = 0.0
) -> void:
	var clamped_trim: float = clamp(trim_end, 0.0, 1.0)
	if clamped_trim <= 0.01:
		return
	var erasing: bool = r.is_erasing()
	var start_tick: int = int(floor((1.0 - clamped_trim) * float(ticks))) if erasing else 0
	var end_tick: int = ticks if erasing else int(ceil(clamped_trim * float(ticks)))
	# Start at South (+PI/2 in screen 2D where +Y is down) and sweep clockwise: S -> W -> N -> E -> S
	for i in range(start_tick, end_tick):
		var a: float = PI * 0.5 + rotation_rad + TAU * float(i) / float(ticks)
		var dir := Vector2(cos(a), sin(a))
		var len_mult: float = 1.8 if (i % 4 == 0) else 1.0
		r.add_segment_2d(
			center + dir * radius,
			center + dir * (radius + tick_len * len_mult),
			color,
			0.55 if (i % 4 == 0) else 0.42
		)


## Utility for future games: extract unique wireframe edges from any Godot ArrayMesh/Mesh.
static func extract_mesh_edges(mesh: Mesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mesh == null:
		return out
	var seen := {}
	for surf in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surf)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for i in range(0, verts.size(), 3):
				_append_unique_edge(out, seen, verts[i], verts[i + 1])
				_append_unique_edge(out, seen, verts[i + 1], verts[i + 2])
				_append_unique_edge(out, seen, verts[i + 2], verts[i])
		else:
			for i in range(0, indices.size(), 3):
				var a: Vector3 = verts[indices[i]]
				var b: Vector3 = verts[indices[i + 1]]
				var c: Vector3 = verts[indices[i + 2]]
				_append_unique_edge(out, seen, a, b)
				_append_unique_edge(out, seen, b, c)
				_append_unique_edge(out, seen, c, a)
	return out


static func _append_unique_edge(out: PackedVector3Array, seen: Dictionary, a: Vector3, b: Vector3) -> void:
	var ka: Vector3i = Vector3i((a * 1000.0).round())
	var kb: Vector3i = Vector3i((b * 1000.0).round())
	var key: String = "%s_%s" % [ka, kb] if ka < kb else "%s_%s" % [kb, ka]
	if seen.has(key):
		return
	seen[key] = true
	out.append(a)
	out.append(b)
