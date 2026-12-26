extends Node2D
## One-shot itch.io cover generator (1260x1000 = 2x itch.io 630x500 ratio).
## Renders giant single-stroke VECTORBIT title, pyramid ship with ion pulse + RCS,
## and face-occluded geometric landmarks through the real Vectorscope CRT pipeline.

const OUT_PATH := "res://marketing/itch_cover.png"

var _palette: VectorscopePalette
var _renderer: VectorscopeRenderer
var _crt_rect: ColorRect
var _bg_rect: ColorRect
var _frames := 0

func _ready() -> void:
	var win := get_window()
	win.size = Vector2i(1260, 1000)
	win.content_scale_size = Vector2i(1260, 1000)

	_palette = VectorscopePalette.get_builtins()[0] # Jordan 4
	RenderingServer.set_default_clear_color(_palette.background)

	var bg_layer := CanvasLayer.new()
	bg_layer.layer = -1
	add_child(bg_layer)
	_bg_rect = ColorRect.new()
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.color = _palette.background
	bg_layer.add_child(_bg_rect)

	_renderer = VectorscopeRenderer.new()
	_renderer.base_line_width = 1.05
	_renderer.depth_fade_enabled = true
	_renderer.depth_fade_min = 0.14
	_renderer.wobble_amount = 0.12
	_renderer.occluded_brightness = 0.28
	_renderer.occluded_alpha = 1.0
	_renderer.smooth_join_scale = 0.0
	add_child(_renderer)

	var bm := _renderer.get_beam_material()
	if bm:
		bm.set_shader_parameter("core_intensity", 3.4)
		bm.set_shader_parameter("halo_intensity", 0.85)
		bm.set_shader_parameter("core_sharpness", 3.6)
		bm.set_shader_parameter("halo_falloff", 2.1)
		bm.set_shader_parameter("hot_core_mix", 0.68)
		bm.set_shader_parameter("flicker_amount", 0.0)
		bm.set_shader_parameter("cool_shift_strength", 0.0)
		bm.set_shader_parameter("back_dim_strength", 0.92)

	var crt_layer := CanvasLayer.new()
	crt_layer.layer = 1
	add_child(crt_layer)
	_crt_rect = ColorRect.new()
	_crt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var cm := ShaderMaterial.new()
	cm.shader = load("res://shaders/crt_post.gdshader")
	cm.set_shader_parameter("scanline_strength", 0.0)
	cm.set_shader_parameter("aberration", 0.0032)
	cm.set_shader_parameter("grain_strength", 0.055)
	cm.set_shader_parameter("bloom_lift", 0.62)
	cm.set_shader_parameter("vignette_strength", 0.55)
	cm.set_shader_parameter("res_scale", 1.35)
	cm.set_shader_parameter("time_sec", 1.2)
	_crt_rect.material = cm
	crt_layer.add_child(_crt_rect)

func _process(_delta: float) -> void:
	_frames += 1
	var vp_size := Vector2(1260.0, 1000.0)
	var cam_pos := Vector3(0.0, 3.6, 16.8)
	var cam_basis := Basis.looking_at(Vector3(0.0, -0.35, 0.0) - cam_pos, Vector3.UP)
	var cam_xform := Transform3D(cam_basis, cam_pos)

	_renderer.begin_camera_frame(vp_size, cam_xform, 52.0, 0.5, 160.0, 1.2, 1.35)

	_draw_grid()
	_draw_stars()
	_draw_landmarks()
	_draw_ship()

	# Bold, tight-cropped single-stroke VECTORBIT title for thumbnail readability
	var title_col := _palette.text
	title_col.a = 1.0
	VectorscopeFont.draw_text_centered(
		_renderer,
		"VECTORBIT",
		Vector2(vp_size.x * 0.5, vp_size.y * 0.43),
		168.0,
		0.62,
		0.14,
		title_col,
		4.0,
		1.0,
		0.0
	)

	_renderer.end_frame()

	if _frames >= 5:
		var img := get_viewport().get_texture().get_image()
		if img:
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://marketing"))
			img.save_png(ProjectSettings.globalize_path(OUT_PATH))
			print("SAVED COVER: ", ProjectSettings.globalize_path(OUT_PATH), " ", img.get_width(), "x", img.get_height())
		get_tree().quit()

func _draw_grid() -> void:
	var half := 48.0
	var step := 6.0
	var y := -7.5
	var col := _palette.grid
	col.a = 0.34
	var x := -half
	while x <= half:
		_renderer.add_segment_3d(Vector3(x, y, -half), Vector3(x, y, 20.0), col, col, 0.55, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.9)
		_renderer.add_segment_3d(Vector3(-half, y, x - 14.0), Vector3(half, y, x - 14.0), col, col, 0.55, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.9)
		x += step

func _draw_stars() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var col := _palette.text
	col.a = 0.65
	for i in range(95):
		var p := Vector3(rng.randf_range(-28.0, 28.0), rng.randf_range(-16.0, 18.0), rng.randf_range(-34.0, -4.0))
		var s := rng.randf_range(0.05, 0.14)
		_renderer.add_segment_3d(p + Vector3(-s, 0.0, 0.0), p + Vector3(s, 0.0, 0.0), col, col, 0.8, 0.0, 0.5, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.3)

func _draw_landmarks() -> void:
	# Sweeping dashed orbital rings behind the title
	var r1_xf := Transform3D(Basis.from_euler(Vector3(0.45, -0.35, 0.28)), Vector3(0.0, 1.8, -5.5))
	VectorscopeGeometry.draw_orbit_ellipse(_renderer, 9.6, 9.6, _palette.quaternary, 1.15, 0.38, 0.52, 0.12, 1.0, r1_xf, 72)

	var r2_xf := Transform3D(Basis.from_euler(Vector3(-0.32, 0.42, -0.22)), Vector3(0.0, 1.8, -5.5))
	VectorscopeGeometry.draw_orbit_ellipse(_renderer, 11.4, 11.4, _palette.accent, 1.0, 0.32, 0.48, 0.3, 1.0, r2_xf, 72)

	# Smooth horizon-shaded globe upper-left
	var globe_xf := Transform3D(Basis.from_euler(Vector3(0.22, 0.55, 0.18)), Vector3(-6.8, 4.6, -6.5))
	VectorscopeGeometry.draw_sphere_rings(_renderer, 3.2, 6, 4, _palette.primary, _palette.quaternary, 1.0, 1.15, globe_xf, 72)

	# Amber cube with deep orange occluded back edges (upper-right)
	var cube_xf := Transform3D(Basis.from_euler(Vector3(0.48, 0.62, 0.15)), Vector3(7.2, 4.6, -5.2))
	VectorscopeGeometry.draw_box(_renderer, Vector3(3.0, 3.0, 3.0), _palette.accent, 1.35, 1.0, cube_xf, 0.0, 0.0)

	# Cobalt icosahedron lower-left
	var ico_xf := Transform3D(Basis.from_euler(Vector3(0.35, -0.45, 0.25)), Vector3(-7.0, -3.4, -3.8))
	VectorscopeGeometry.draw_icosahedron(_renderer, 2.35, _palette.secondary, 1.25, 1.0, ico_xf, 0.0)

	# Orange octahedron lower-right
	var octa_xf := Transform3D(Basis.from_euler(Vector3(-0.2, 0.4, 0.3)), Vector3(7.0, -3.3, -4.0))
	VectorscopeGeometry.draw_octahedron(_renderer, 2.1, _palette.accent, 1.25, 1.0, octa_xf, 1.3, 0.0)

func _draw_ship() -> void:
	var xf := Transform3D(Basis.from_euler(Vector3(0.18, -0.18, -0.28)), Vector3(0.0, -2.65, 3.4))
	var tip := xf * Vector3(0.0, 0.0, -2.5)
	var top_ridge := xf * Vector3(0.0, 1.0, 1.3)
	var bot_keel := xf * Vector3(0.0, -0.52, 1.3)
	var left_wing := xf * Vector3(-1.68, -0.12, 1.35)
	var right_wing := xf * Vector3(1.68, -0.12, 1.35)

	var primary := _palette.quaternary
	var occ := _renderer.get_occluded_color(primary)
	var accent := _palette.accent
	var hull_c := xf * Vector3(0.0, 0.06, 0.5)

	var f_tr := _is_vis(tip, right_wing, top_ridge, hull_c)
	var f_tl := _is_vis(tip, top_ridge, left_wing, hull_c)
	var f_bl := _is_vis(tip, left_wing, bot_keel, hull_c)
	var f_br := _is_vis(tip, bot_keel, right_wing, hull_c)
	var f_bk := _is_vis(top_ridge, right_wing, bot_keel, hull_c)

	for e in [
		[tip, top_ridge, f_tr or f_tl], [tip, right_wing, f_tr or f_br],
		[tip, left_wing, f_tl or f_bl], [tip, bot_keel, f_bl or f_br],
		[top_ridge, right_wing, f_bk or f_tr], [right_wing, bot_keel, f_bk or f_br],
		[bot_keel, left_wing, f_bk or f_bl], [left_wing, top_ridge, f_bk or f_tl],
	]:
		var vis: bool = e[2]
		_renderer.add_segment_3d(e[0], e[1], primary if vis else occ, primary if vis else occ, 1.55 if vis else 1.0, 0.0, 0.55, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0)

	# Ion pulse rings trailing out of the rear nozzle
	var nc := Vector3(0.0, 0.09, 1.34)
	var nr := 0.38
	for k in range(7):
		var t: float = float(k) / 7.0
		var r_k: float = nr * (1.0 - t * 0.88)
		var z_k: float = t * 3.1
		var col_k := Color(accent.r, accent.g, accent.b, pow(1.0 - t, 1.05))
		var pts := PackedVector3Array()
		var cols := PackedColorArray()
		for s in range(24):
			var a: float = TAU * float(s) / 24.0
			pts.append(xf * (nc + Vector3(cos(a) * r_k, sin(a) * r_k, z_k)))
			cols.append(col_k)
		_renderer.add_polyline_3d(pts, cols, true, lerpf(1.25, 0.55, t), 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

	# Tiny blue roll RCS jet firing flush on right wing panel
	var rcs_col := _palette.secondary
	var l_tip := Vector3(0.0, 0.0, -2.5)
	var l_top := Vector3(0.0, 1.0, 1.3)
	var l_right := Vector3(1.68, -0.12, 1.35)
	var l_pos := l_tip * 0.25 + l_right * 0.55 + l_top * 0.20
	var n := (l_right - l_tip).cross(l_top - l_tip).normalized()
	if n.dot(l_pos - Vector3(0.0, 0.06, 0.5)) < 0.0:
		n = -n
	var sa := n.cross(Vector3.UP).normalized()
	var sb := n.cross(sa).normalized()
	for k in range(4):
		var t: float = float(k) / 4.0
		var rk := 0.13 * (1.0 - t * 0.85)
		var ck := l_pos + n * (t * 0.72)
		var col_r := Color(rcs_col.r, rcs_col.g, rcs_col.b, pow(1.0 - t, 1.1))
		var rpts := PackedVector3Array()
		var rcols := PackedColorArray()
		for s in range(16):
			var a: float = TAU * float(s) / 16.0
			rpts.append(xf * (ck + (sa * cos(a) + sb * sin(a)) * rk))
			rcols.append(col_r)
		_renderer.add_polyline_3d(rpts, rcols, true, lerpf(0.9, 0.4, t), 0.0, 0.55, 0.0, 1.0, 0.0, Transform3D.IDENTITY, true)

func _is_vis(a: Vector3, b: Vector3, c: Vector3, center: Vector3) -> bool:
	var fc := (a + b + c) / 3.0
	var n := (b - a).cross(c - a)
	if n.dot(fc - center) < 0.0:
		n = -n
	return _renderer.is_face_front_facing(fc, n)
