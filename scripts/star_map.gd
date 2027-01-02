class_name StarMap
extends RefCounted
## Vectorscope 3D Galactic Star Map (toggle with G).
## Click any star/sector (or cycle with Arrows / A-D / D-pad + Enter/Space/A) to lock a
## live navigation waypoint that shows up in the cockpit with hyperspace aim assist.

const MAX_RADIUS := 62.0 # Map units (1 map unit = 1 km)
const PLANE_RINGS := [16.0, 32.0, 48.0, 62.0]

static var _nodes: Array[Dictionary] = []
static var _last_screen_pts: Array[Vector2] = []
static var _selected_idx: int = -1
static var _active_waypoint_idx: int = -1


static func _ensure_nodes(sector2_world_pos: Vector3) -> void:
	if not _nodes.is_empty():
		return
	# First two entries are always the real gameplay sectors
	_nodes.append({"name": "SECTOR 1", "pos": Vector3.ZERO, "role": "quat", "size": 6.2, "hero": true})
	_nodes.append({"name": "SECTOR 2", "pos": sector2_world_pos / 1000.0, "role": "accent", "size": 6.8, "hero": true})

	var rng := RandomNumberGenerator.new()
	rng.seed = 1995
	var names := [
		"ALCOR", "MIZAR", "ALKAID", "ALGOL", "ELNATH", "REGULUS",
		"CASTOR", "POLLUX", "VEGA", "ALTAIR", "DENEB", "SPICA",
		"ANTARES", "FOMALHAUT", "ARCTURUS", "ALDEBARAN", "ALPHERATZ",
		"ALNAIR", "BETEL", "RIGEL", "SIRIUS", "PROCYON", "HD-11964",
		"HD-217107", "GJ-777", "HR-8799",
	]
	var roles := ["secondary", "text", "accent", "quat"]
	for i in range(names.size()):
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(12.0, MAX_RADIUS - 3.0)
		var y := rng.randf_range(-24.0, 26.0)
		if absf(y) < 3.5:
			y = 5.0 if y >= 0.0 else -5.0
		_nodes.append({
			"name": names[i],
			"pos": Vector3(cos(ang) * rad, y, sin(ang) * rad),
			"role": roles[rng.randi() % roles.size()],
			"size": rng.randf_range(2.6, 5.2),
			"hero": false,
		})


static func get_active_waypoint() -> Dictionary:
	if _active_waypoint_idx < 0 or _active_waypoint_idx >= _nodes.size():
		return {}
	var n: Dictionary = _nodes[_active_waypoint_idx]
	return {
		"name": String(n["name"]),
		"world_pos": (n["pos"] as Vector3) * 1000.0,
		"role": String(n["role"]),
	}


static func get_node_world_pos(star_name: String, sector2_world_pos: Vector3) -> Vector3:
	_ensure_nodes(sector2_world_pos)
	for n in _nodes:
		if String(n["name"]) == star_name:
			return (n["pos"] as Vector3) * 1000.0
	return Vector3.ZERO


static func clear_waypoint() -> void:
	_active_waypoint_idx = -1

static func set_waypoint_by_name(node_name: String) -> bool:
	var target := node_name.to_upper()
	for i in range(_nodes.size()):
		if String(_nodes[i].get("name", "")).to_upper() == target:
			_active_waypoint_idx = i
			return true
	return false


static func cycle_selection(dir: int) -> void:
	if _nodes.is_empty():
		return
	if _selected_idx < 0:
		_selected_idx = 0
	else:
		_selected_idx = posmod(_selected_idx + dir, _nodes.size())


static func confirm_selection() -> bool:
	if _selected_idx < 0 or _selected_idx >= _nodes.size():
		return false
	_active_waypoint_idx = _selected_idx
	return true


static func try_pick_at(screen_pos: Vector2, max_px: float = 36.0) -> bool:
	var best_i := -1
	var best_d := max_px
	for i in range(mini(_last_screen_pts.size(), _nodes.size())):
		var pt: Vector2 = _last_screen_pts[i]
		if pt.x < -9000.0:
			continue
		var d := pt.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best_i = i
	if best_i >= 0:
		_selected_idx = best_i
		_active_waypoint_idx = best_i
		return true
	return false


static func draw(
	r: VectorscopeRenderer,
	palette: VectorscopePalette,
	vp_size: Vector2,
	scale_factor: float,
	time_sec: float,
	ship_world_pos: Vector3,
	sector2_world_pos: Vector3
) -> void:
	_ensure_nodes(sector2_world_pos)
	_last_screen_pts.resize(_nodes.size())

	var map_center := Vector3.ZERO
	var yaw := time_sec * 0.14 - 0.55
	var pitch := deg_to_rad(-24.0)
	var cam_basis := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var cam_dist := 128.0
	var cam_origin := map_center + cam_basis.z * cam_dist
	var map_cam := Transform3D(cam_basis, cam_origin)
	var map_inv := map_cam.affine_inverse()
	var fov_deg := 52.0
	var focal_px := (vp_size.y * 0.5) / maxf(tan(deg_to_rad(fov_deg * 0.5)), 0.001)
	var sc := vp_size * 0.5

	r.begin_camera_frame(vp_size, map_cam, fov_deg, 1.0, 600.0, time_sec, scale_factor)

	# 1. Concentric polar galactic range rings on Y = 0
	var ring_col := palette.secondary
	for i in range(PLANE_RINGS.size()):
		var rad: float = PLANE_RINGS[i]
		var w := 1.05 if i == PLANE_RINGS.size() - 1 else 0.72
		var c := ring_col
		c.a = 0.72 if i == PLANE_RINGS.size() - 1 else 0.42
		VectorscopeGeometry.draw_orbit_ellipse(r, rad, rad, c, w, 0.0, 0.55, 0.0, 1.0, Transform3D.IDENTITY, 72)

	# 2. Radial bearing spokes + galactic hour labels (0, 3, 6, 9, 12, 15, 18, 21)
	var spoke_col := palette.grid
	spoke_col.a = 0.52
	var hours := ["0", "3", "6", "9", "12", "15", "18", "21"]
	for i in range(8):
		var a := float(i) * (TAU / 8.0)
		var end_pt := Vector3(cos(a) * MAX_RADIUS, 0.0, sin(a) * MAX_RADIUS)
		r.add_segment_3d(Vector3.ZERO, end_pt, spoke_col, spoke_col, 0.6, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0)
		var lbl_pt := _proj_2d(map_inv, Vector3(cos(a) * (MAX_RADIUS + 4.5), 0.0, sin(a) * (MAX_RADIUS + 4.5)), sc, focal_px)
		if lbl_pt.z > 0.0:
			var hc := palette.secondary
			hc.a = 0.85
			VectorscopeFont.draw_text_centered(r, hours[i], Vector2(lbl_pt.x, lbl_pt.y), 11.0 * scale_factor, 0.62, 0.2, hc, 0.75, 1.0, 0.0)

	# 3. Title banner & active waypoint readout
	var title_col := palette.text
	title_col.a = 0.92
	VectorscopeFont.draw_text_centered(r, "STAR MAP", Vector2(sc.x, vp_size.y * 0.10), 26.0 * scale_factor, 0.65, 0.28, title_col, 0.95, 1.0, 0.0)
	if _active_waypoint_idx >= 0 and _active_waypoint_idx < _nodes.size():
		var wp_node: Dictionary = _nodes[_active_waypoint_idx]
		var wp_d := ship_world_pos.distance_to((wp_node["pos"] as Vector3) * 1000.0) / 1000.0
		var wp_col := palette.accent
		wp_col.a = 0.92
		VectorscopeFont.draw_text_centered(r, "WAYPOINT: %s (%.1fKM)" % [wp_node["name"], wp_d], Vector2(sc.x, vp_size.y * 0.155), 10.0 * scale_factor, 0.62, 0.22, wp_col, 0.75, 1.0, 0.0)

	var ship_km := (ship_world_pos / 1000.0).limit_length(MAX_RADIUS)

	# 4. Draw all catalog stars & hero sectors
	for i in range(_nodes.size()):
		var node: Dictionary = _nodes[i]
		var pos: Vector3 = node["pos"]
		var base_pt := Vector3(pos.x, 0.0, pos.z)
		var is_hero: bool = node.get("hero", false)
		var is_sel := i == _selected_idx
		var is_wp := i == _active_waypoint_idx
		var col: Color = _role_color(palette, node["role"])

		var stem_col := col if is_hero else (palette.accent if pos.y >= 0.0 else palette.secondary)
		stem_col.a = 0.65 if is_hero else 0.45
		if absf(pos.y) > 0.2:
			r.add_segment_3d(base_pt, pos, stem_col, stem_col, 0.75 if is_hero else 0.55, 0.45, 0.45, 0.0, 0.0, absf(pos.y), 0.0, 1.0, 1.0, 0.0)

		var p2 := _proj_2d(map_inv, pos, sc, focal_px)
		var b2 := _proj_2d(map_inv, base_pt, sc, focal_px)
		if p2.z <= 0.0:
			_last_screen_pts[i] = Vector2(-9999.0, -9999.0)
			continue
		var sp := Vector2(p2.x, p2.y)
		_last_screen_pts[i] = sp

		r.add_segment_2d(sp, sp + Vector2(0.15, 0.0), col, float(node["size"]) * scale_factor)
		if b2.z > 0.0 and not is_hero:
			var bp := Vector2(b2.x, b2.y)
			r.add_segment_2d(bp, bp + Vector2(0.12, 0.0), stem_col, 1.4 * scale_factor)

		if is_hero or is_wp or is_sel:
			var ret_col := palette.accent if is_wp else (palette.text if is_sel else col)
			var dr := (14.0 if is_wp else 11.0) * scale_factor
			if is_wp:
				dr *= 1.0 + 0.14 * sin(time_sec * 6.0)
			var top := sp + Vector2(0.0, -dr)
			var right := sp + Vector2(dr, 0.0)
			var bot := sp + Vector2(0.0, dr)
			var left := sp + Vector2(-dr, 0.0)
			r.add_segment_2d(top, right, ret_col, 1.0 if is_wp else 0.85)
			r.add_segment_2d(right, bot, ret_col, 1.0 if is_wp else 0.85)
			r.add_segment_2d(bot, left, ret_col, 1.0 if is_wp else 0.85)
			r.add_segment_2d(left, top, ret_col, 1.0 if is_wp else 0.85)

		var lc := palette.text
		lc.a = 0.96 if (is_hero or is_wp or is_sel) else 0.70
		var lbl_h := (9.5 if (is_hero or is_wp or is_sel) else 7.8) * scale_factor
		var lbl_off := -20.0 if (is_hero or is_wp or is_sel) else -11.0
		VectorscopeFont.draw_text_centered(r, String(node["name"]), sp + Vector2(0.0, lbl_off * scale_factor), lbl_h, 0.60, 0.19, lc, 0.75 if (is_hero or is_wp) else 0.58, 1.0, 0.0)

	# 5. Live Ship marker ("YOU")
	var ship_p2 := _proj_2d(map_inv, ship_km, sc, focal_px)
	if ship_p2.z > 0.0:
		var sp_you := Vector2(ship_p2.x, ship_p2.y)
		r.add_segment_2d(sp_you, sp_you + Vector2(0.15, 0.0), palette.text, 5.2 * scale_factor)
		var dr_y := 10.0 * scale_factor
		r.add_segment_2d(sp_you + Vector2(0, -dr_y), sp_you + Vector2(dr_y, 0), palette.text, 0.9)
		r.add_segment_2d(sp_you + Vector2(dr_y, 0), sp_you + Vector2(0, dr_y), palette.text, 0.9)
		r.add_segment_2d(sp_you + Vector2(0, dr_y), sp_you + Vector2(-dr_y, 0), palette.text, 0.9)
		r.add_segment_2d(sp_you + Vector2(-dr_y, 0), sp_you + Vector2(0, -dr_y), palette.text, 0.9)
		VectorscopeFont.draw_text_centered(r, "YOU", sp_you + Vector2(0.0, 22.0 * scale_factor), 9.0 * scale_factor, 0.62, 0.2, palette.text, 0.78, 1.0, 0.0)

	# 6. Marching dashed route from YOU -> active waypoint (or default Sector 1 -> Sector 2)
	var route_a := ship_km if _active_waypoint_idx >= 0 else Vector3.ZERO
	var route_b: Vector3 = (_nodes[_active_waypoint_idx]["pos"] as Vector3) if _active_waypoint_idx >= 0 else (sector2_world_pos / 1000.0)
	var route_col := palette.quaternary
	route_col.a = 0.80
	r.add_segment_3d(route_a, route_b, route_col, palette.accent, 0.95, 0.22, 0.5, -time_sec * 0.45, 0.0, route_a.distance_to(route_b), 0.0, 1.0, 1.0, 0.0)

	# Hint bar
	var hint_col := palette.text
	hint_col.a = 0.68
	VectorscopeFont.draw_text_centered(r, "T: FAST TRAVEL  |  TAB: CLOSE", Vector2(sc.x, vp_size.y * 0.92), 9.8 * scale_factor, 0.62, 0.2, hint_col, 0.7, 1.0, 0.0)

	r.end_frame()


static func _proj_2d(map_inv: Transform3D, p: Vector3, sc: Vector2, focal_px: float) -> Vector3:
	var lp := map_inv * p
	var z_fwd := -lp.z
	if z_fwd < 1.0:
		return Vector3(0.0, 0.0, -1.0)
	return Vector3(sc.x + (lp.x / z_fwd) * focal_px, sc.y - (lp.y / z_fwd) * focal_px, z_fwd)


static func _role_color(palette: VectorscopePalette, role: String) -> Color:
	match role:
		"secondary": return palette.secondary
		"accent": return palette.accent
		"quat": return palette.quaternary
		_: return palette.text
