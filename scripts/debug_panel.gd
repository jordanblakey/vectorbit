extends CanvasLayer
## Toggleable Vectorscope Look Debug Panel (F1 or top-right TWEAK button).
## Live-tunes palette colors, beam shader, face-occlusion dimming, and CRT post-processing.

@export var world_path: NodePath
@export var ship_path: NodePath

var _world: Node
var _ship: Node3D
var _panel: PanelContainer
var _toggle_btn: Button
var _status_label: Label
var _is_open: bool = false
var _syncing: bool = false

var _palette_option: OptionButton
var _color_pickers: Dictionary = {}
var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}

# Canonical CRT instrument-panel tokens (zero corner radius, fully opaque solid accents)
const UI_TEAL := Color(0.0, 0.79, 0.59, 1.0)     # quaternary
const UI_AMBER := Color(1.0, 0.62, 0.0, 1.0)     # pure supersaturated amber (matches star surface)
const UI_ORANGE := Color(0.92, 0.28, 0.04, 1.0)  # dark reddish-orange accent
const UI_BLUE := Color(0.08, 0.44, 1.0, 1.0)     # electric blue secondary
const UI_INK := Color(0.04, 0.03, 0.02, 1.0)     # dark text on reversed headers
var _header_font: FontVariation
var _slider_style_cache: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if world_path != NodePath():
		_world = get_node_or_null(world_path)
	if ship_path != NodePath():
		_ship = get_node_or_null(ship_path)

	_build_ui()
	_sync_from_world()
	_set_open(false)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var pk: Key = event.physical_keycode
		if pk == KEY_F1 or pk == KEY_QUOTELEFT:
			_set_open(not _is_open)
			get_viewport().set_input_as_handled()

func is_open() -> bool:
	return _is_open

func _set_open(open: bool) -> void:
	_is_open = open
	if _panel:
		_panel.visible = open
	if _toggle_btn:
		_toggle_btn.text = "CLOSE (~)" if open else "DEBUG (~)"
	if _ship:
		_ship.set("block_mouse_capture", open)
		if open and _ship.has_method("release_mouse"):
			_ship.release_mouse()
	if open:
		_sync_from_world()

func _build_ui() -> void:
	var mono_font: Font = load("res://assets/fonts/ShareTechMono-Regular.ttf")
	_header_font = FontVariation.new()
	_header_font.base_font = mono_font
	_header_font.variation_embolden = 0.55
	_header_font.spacing_glyph = 0
	_header_font.spacing_top = 0
	_header_font.spacing_bottom = -2
	var title_font: Font = mono_font

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Compact pure-vector toggle button in bottom-right corner above the FPS meter
	_toggle_btn = Button.new()
	_toggle_btn.text = "DEBUG (~)"
	_toggle_btn.anchor_left = 1.0
	_toggle_btn.anchor_right = 1.0
	_toggle_btn.anchor_top = 1.0
	_toggle_btn.anchor_bottom = 1.0
	_toggle_btn.offset_left = -104
	_toggle_btn.offset_right = -16
	_toggle_btn.offset_top = -86
	_toggle_btn.offset_bottom = -62
	if mono_font:
		_toggle_btn.add_theme_font_override("font", mono_font)
	_toggle_btn.add_theme_font_size_override("font_size", 11)
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_apply_vector_button_style(_toggle_btn)
	_toggle_btn.pressed.connect(func() -> void: _set_open(not _is_open))
	root.add_child(_toggle_btn)

	# Right-docked scrollable panel (clears bottom-right DEBUG button and FPS sparkline cleanly)
	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -316
	_panel.offset_right = -16
	_panel.offset_top = 14
	_panel.offset_bottom = -92

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.055, 0.072, 0.92)
	style.border_color = Color(UI_TEAL.r, UI_TEAL.g, UI_TEAL.b, 0.62)
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	_panel.add_theme_stylebox_override("panel", style)
	root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_panel.add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vbar := scroll.get_v_scroll_bar()
	if vbar:
		var sb_track := StyleBoxFlat.new()
		sb_track.bg_color = Color(0.02, 0.04, 0.05, 0.7)
		sb_track.set_corner_radius_all(0)
		sb_track.content_margin_left = 4
		sb_track.content_margin_right = 4
		var sb_grab := StyleBoxFlat.new()
		sb_grab.bg_color = UI_TEAL
		sb_grab.set_corner_radius_all(0)
		var sb_grab_hi := sb_grab.duplicate() as StyleBoxFlat
		sb_grab_hi.bg_color = Color(0.45, 1.0, 0.88, 1.0)
		vbar.add_theme_stylebox_override("scroll", sb_track)
		vbar.add_theme_stylebox_override("grabber", sb_grab)
		vbar.add_theme_stylebox_override("grabber_highlight", sb_grab_hi)
		vbar.add_theme_stylebox_override("grabber_pressed", sb_grab_hi)
	margin.add_child(scroll)

	var inner_pad := MarginContainer.new()
	inner_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_pad.add_theme_constant_override("margin_right", 10)
	scroll.add_child(inner_pad)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	inner_pad.add_child(vbox)

	_add_header(vbox, "VECTORSCOPE CONTROLS", title_font, 14)

	# Palette preset dropdown
	var pal_row := HBoxContainer.new()
	vbox.add_child(pal_row)
	var pal_lbl := Label.new()
	pal_lbl.text = "Palette"
	pal_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mono_font:
		pal_lbl.add_theme_font_override("font", mono_font)
	pal_lbl.add_theme_font_size_override("font_size", 12)
	pal_row.add_child(pal_lbl)

	_palette_option = OptionButton.new()
	_palette_option.custom_minimum_size = Vector2(150, 24)
	if mono_font:
		_palette_option.add_theme_font_override("font", mono_font)
	_palette_option.add_theme_font_size_override("font_size", 11)
	_apply_vector_button_style(_palette_option)
	if _world and _world.has_method("get_palette_names"):
		var names: Array[String] = _world.get_palette_names()
		for n in names:
			_palette_option.add_item(n)
	_palette_option.item_selected.connect(_on_palette_selected)
	pal_row.add_child(_palette_option)

	# Palette colors
	_add_header(vbox, "PALETTE COLORS", mono_font, 11, UI_TEAL)
	var color_grid := GridContainer.new()
	color_grid.columns = 2
	color_grid.add_theme_constant_override("h_separation", 10)
	color_grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(color_grid)

	for role in [
		["background", "Background"],
		["primary", "Primary"],
		["secondary", "Secondary"],
		["accent", "Accent"],
		["quaternary", "Quaternary"],
		["grid", "Grid"],
		["text", "Text"],
	]:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lbl := Label.new()
		lbl.text = role[1]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if mono_font:
			lbl.add_theme_font_override("font", mono_font)
		lbl.add_theme_font_size_override("font_size", 11)
		row.add_child(lbl)

		var picker := ColorPickerButton.new()
		picker.custom_minimum_size = Vector2(36, 20)
		picker.edit_alpha = true
		var sw_style := StyleBoxFlat.new()
		sw_style.bg_color = Color(0.03, 0.04, 0.05, 1.0)
		sw_style.border_color = Color(UI_TEAL.r, UI_TEAL.g, UI_TEAL.b, 0.55)
		sw_style.set_border_width_all(1)
		sw_style.set_corner_radius_all(0)
		picker.add_theme_stylebox_override("normal", sw_style)
		picker.add_theme_stylebox_override("hover", sw_style)
		picker.add_theme_stylebox_override("pressed", sw_style)
		picker.add_theme_stylebox_override("focus", sw_style)
		var r_key: String = role[0]
		picker.color_changed.connect(func(c: Color) -> void: _on_color_changed(r_key, c))
		row.add_child(picker)
		color_grid.add_child(row)
		_color_pickers[r_key] = picker

	# Beam & Occlusion knobs
	_add_header(vbox, "BEAM & OCCLUSION", mono_font, 11, UI_AMBER)
	_add_slider(vbox, "line_width", "Line Width", 0.5, 5.0, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "core_intensity", "Beam Core Intensity", 0.2, 4.5, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "halo_intensity", "Phosphor Halo", 0.0, 2.5, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "flicker_amount", "Beam Flicker", 0.0, 0.35, 0.01, mono_font, UI_AMBER)
	_add_slider(vbox, "wobble_amount", "Beam Wobble", 0.0, 2.0, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "occluded_brightness", "Back Edge Brightness", 0.05, 1.0, 0.01, mono_font, UI_AMBER)
	_add_slider(vbox, "occluded_alpha", "Back Edge Alpha", 0.1, 1.0, 0.01, mono_font, UI_AMBER)

	# GPU Star Beam knobs (live-tunes VEGA & REGULUS MultiMesh shader, both back & front passes)
	_add_header(vbox, "GPU STAR BEAM", mono_font, 11, UI_AMBER)
	_add_slider(vbox, "gpu_base_line_width", "GPU Line Width", 0.2, 2.5, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_core_intensity", "GPU Core Intensity", 0.2, 4.5, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_halo_intensity", "GPU Halo Intensity", 0.0, 2.5, 0.05, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_occluded_brightness", "GPU Back Brightness", 0.05, 1.0, 0.01, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_occluded_alpha", "GPU Back Alpha", 0.05, 1.0, 0.01, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_cap_scale", "GPU Cap Overlap", 0.0, 0.6, 0.01, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_min_px_atten", "GPU Min Px Atten", 0.1, 1.0, 0.02, mono_font, UI_AMBER)
	_add_slider(vbox, "gpu_dist_atten_scale", "GPU Dist Atten", 0.0, 1.0, 0.02, mono_font, UI_AMBER)

	# CRT Post-Process knobs
	_add_header(vbox, "CRT POST-PROCESS", mono_font, 11, UI_ORANGE)
	_add_slider(vbox, "persistence", "Phosphor Persistence", 0.0, 0.96, 0.01, mono_font, UI_ORANGE)
	_add_slider(vbox, "bloom_lift", "CRT Bloom Lift", 0.0, 1.0, 0.01, mono_font, UI_ORANGE)
	_add_slider(vbox, "aberration", "RGB Shift / Aberration", 0.0, 0.012, 0.0002, mono_font, UI_ORANGE)
	_add_slider(vbox, "grain_strength", "Film Grain", 0.0, 0.08, 0.001, mono_font, UI_ORANGE)
	_add_slider(vbox, "vignette_strength", "Vignette", 0.0, 0.85, 0.01, mono_font, UI_ORANGE)

	# Flight Tuning knobs
	_add_header(vbox, "FLIGHT TUNING", mono_font, 11, UI_BLUE)
	_add_slider(vbox, "brake_damping", "Braking Power", 0.2, 6.0, 0.05, mono_font, UI_BLUE)
	_add_slider(vbox, "roll_damping", "Roll Damping", 0.0, 8.0, 0.1, mono_font, UI_BLUE)
	_add_slider(vbox, "jump_distance", "Jump Distance", 40.0, 500.0, 10.0, mono_font, UI_BLUE)
	_add_slider(vbox, "jump_duration", "Jump Duration", 0.2, 2.5, 0.05, mono_font, UI_BLUE)
	_add_slider(vbox, "jump_exponent", "Jump Exponent", 2.0, 24.0, 0.5, mono_font, UI_BLUE)

	# Starfield knobs
	_add_header(vbox, "STARFIELD", mono_font, 11, UI_TEAL)
	_add_slider(vbox, "star_count", "Star Count", 40.0, 3000.0, 20.0, mono_font, UI_TEAL)
	_add_slider(vbox, "star_intensity", "Star Intensity", 0.2, 2.2, 0.05, mono_font, UI_TEAL)
	_add_slider(vbox, "star_variance", "Star Variance", 0.0, 1.0, 0.05, mono_font, UI_TEAL)
	_add_slider(vbox, "star_color_variance", "Star Color Variance", 0.0, 1.0, 0.05, mono_font, UI_TEAL)
	_add_slider(vbox, "star_trail_strength", "Star Trails", 0.0, 1.0, 0.05, mono_font, UI_TEAL)

	# Action buttons
	_add_divider(vbox)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var copy_btn := Button.new()
	copy_btn.text = "COPY JSON"
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mono_font:
		copy_btn.add_theme_font_override("font", mono_font)
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.focus_mode = Control.FOCUS_NONE
	_apply_vector_button_style(copy_btn)
	copy_btn.pressed.connect(_copy_json_to_clipboard)
	btn_row.add_child(copy_btn)

	var reset_btn := Button.new()
	reset_btn.text = "RESET"
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mono_font:
		reset_btn.add_theme_font_override("font", mono_font)
	reset_btn.add_theme_font_size_override("font_size", 11)
	reset_btn.focus_mode = Control.FOCUS_NONE
	_apply_vector_button_style(reset_btn)
	reset_btn.pressed.connect(_on_reset_pressed)
	btn_row.add_child(reset_btn)

	var shot_btn := Button.new()
	shot_btn.text = "TAKE SCREENSHOT"
	shot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mono_font:
		shot_btn.add_theme_font_override("font", mono_font)
	shot_btn.add_theme_font_size_override("font_size", 11)
	shot_btn.focus_mode = Control.FOCUS_NONE
	_apply_vector_button_style(shot_btn)
	shot_btn.pressed.connect(_take_screenshot)
	vbox.add_child(shot_btn)

	_status_label = Label.new()
	if mono_font:
		_status_label.add_theme_font_override("font", mono_font)
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.92, 0.85, 0.85))
	vbox.add_child(_status_label)

func _apply_vector_button_style(btn: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.05, 0.067, 0.45)
	normal.border_color = Color(0.0, 0.79, 0.59, 0.55)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(0)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.0, 0.79, 0.59, 0.14)
	hover.border_color = Color(0.85, 1.0, 0.98, 0.92)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.0, 0.79, 0.59, 0.28)
	pressed.border_color = Color(0.85, 1.0, 0.98, 1.0)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", normal)
	btn.add_theme_color_override("font_color", Color(0.85, 1.0, 0.98, 0.85))
	btn.add_theme_color_override("font_hover_color", Color(0.95, 1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.95, 1.0, 1.0, 1.0))

func _add_header(parent: Node, text: String, font: Font, size: int, bg_color: Color = Color(0, 0, 0, 0)) -> void:
	if bg_color.a > 0.0:
		var wrap := MarginContainer.new()
		wrap.add_theme_constant_override("margin_top", 8)
		var bar := PanelContainer.new()
		bar.size_flags_horizontal = Control.SIZE_FILL
		var bs := StyleBoxFlat.new()
		bs.bg_color = bg_color
		bs.set_corner_radius_all(0)
		bs.content_margin_left = 6
		bs.content_margin_right = 6
		bs.content_margin_top = 1
		bs.content_margin_bottom = 2
		bar.add_theme_stylebox_override("panel", bs)
		var lbl := Label.new()
		lbl.text = text
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_override("font", _header_font if _header_font else font)
		lbl.add_theme_font_size_override("font_size", size)
		lbl.add_theme_color_override("font_color", UI_INK)
		bar.add_child(lbl)
		wrap.add_child(bar)
		parent.add_child(wrap)
		return
	var lbl := Label.new()
	lbl.text = text
	if font:
		lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.94, 0.96, 0.92))
	parent.add_child(lbl)

func _add_divider(parent: Node) -> void:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 6)
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color(UI_TEAL.r, UI_TEAL.g, UI_TEAL.b, 0.22)
	ss.content_margin_top = 0
	ss.content_margin_bottom = 1
	sep.add_theme_stylebox_override("separator", ss)
	parent.add_child(sep)

func _get_slider_styles(accent: Color) -> Dictionary:
	var key := accent.to_html(false)
	if _slider_style_cache.has(key):
		return _slider_style_cache[key]
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.03, 0.045, 0.06, 1.0)
	track.border_color = Color(accent.r, accent.g, accent.b, 0.32)
	track.set_border_width_all(1)
	track.set_corner_radius_all(0)
	track.content_margin_top = 4
	track.content_margin_bottom = 4

	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(accent.r, accent.g, accent.b, 0.42)
	fill.set_corner_radius_all(0)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4

	var fill_hi := fill.duplicate() as StyleBoxFlat
	fill_hi.bg_color = Color(accent.r, accent.g, accent.b, 0.65)

	var img := Image.create(10, 14, false, Image.FORMAT_RGBA8)
	img.fill(Color(accent.r, accent.g, accent.b, 1.0))
	var grab_tex := ImageTexture.create_from_image(img)

	var img_hi := Image.create(10, 14, false, Image.FORMAT_RGBA8)
	img_hi.fill(accent.lerp(Color.WHITE, 0.35))
	var grab_hi_tex := ImageTexture.create_from_image(img_hi)

	var pack := {"track": track, "fill": fill, "fill_hi": fill_hi, "grab": grab_tex, "grab_hi": grab_hi_tex}
	_slider_style_cache[key] = pack
	return pack

func _add_slider(parent: Node, key: String, label_text: String, min_v: float, max_v: float, step: float, font: Font, accent: Color = UI_TEAL) -> void:
	var header := HBoxContainer.new()
	parent.add_child(header)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font:
		lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.78, 0.86, 0.9, 0.88))
	header.add_child(lbl)

	var val_lbl := Label.new()
	if font:
		val_lbl.add_theme_font_override("font", font)
	val_lbl.add_theme_font_size_override("font_size", 11)
	var val_col := accent.lerp(Color(1.0, 0.98, 0.92, 1.0), 0.08)
	val_lbl.add_theme_color_override("font_color", val_col)
	header.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.scrollable = false
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := _get_slider_styles(accent)
	slider.add_theme_stylebox_override("slider", st["track"])
	slider.add_theme_stylebox_override("grabber_area", st["fill"])
	slider.add_theme_stylebox_override("grabber_area_highlight", st["fill_hi"])
	slider.add_theme_icon_override("grabber", st["grab"])
	slider.add_theme_icon_override("grabber_highlight", st["grab_hi"])
	slider.value_changed.connect(func(v: float) -> void: _on_slider_changed(key, v))
	parent.add_child(slider)

	_sliders[key] = slider
	_value_labels[key] = val_lbl

func _format_val(key: String, v: float) -> String:
	if key == "aberration":
		return "%.4f" % v
	if key == "grain_strength" or key == "scanline_strength":
		return "%.3f" % v
	return "%.2f" % v

func _sync_from_world() -> void:
	if not _world:
		return
	_syncing = true

	if _palette_option and _world.has_method("get_palette_names"):
		if _palette_option.item_count == 0:
			var names: Array[String] = _world.get_palette_names()
			for n in names:
				_palette_option.add_item(n)
	if _palette_option and _world.has_method("get_palette_index") and _palette_option.item_count > 0:
		_palette_option.selected = _world.get_palette_index()

	var pal: VectorscopePalette = _world.get_active_palette() if _world.has_method("get_active_palette") else null
	if pal:
		_color_pickers["background"].color = pal.background
		_color_pickers["primary"].color = pal.primary
		_color_pickers["secondary"].color = pal.secondary
		_color_pickers["accent"].color = pal.accent
		_color_pickers["quaternary"].color = pal.quaternary
		_color_pickers["grid"].color = pal.grid
		_color_pickers["text"].color = pal.text

	var renderer: VectorscopeRenderer = _world.get_renderer() if _world.has_method("get_renderer") else null
	if renderer:
		_set_slider_val("line_width", renderer.base_line_width)
		_set_slider_val("wobble_amount", renderer.wobble_amount)
		_set_slider_val("occluded_brightness", renderer.occluded_brightness)
		_set_slider_val("occluded_alpha", renderer.occluded_alpha)

	var gm: ShaderMaterial = _world.get_gpu_star_beam_material() if _world.has_method("get_gpu_star_beam_material") else null
	if gm:
		_set_slider_val("gpu_base_line_width", float(gm.get_shader_parameter("base_line_width")))
		_set_slider_val("gpu_core_intensity", float(gm.get_shader_parameter("core_intensity")))
		_set_slider_val("gpu_halo_intensity", float(gm.get_shader_parameter("halo_intensity")))
		_set_slider_val("gpu_occluded_brightness", float(gm.get_shader_parameter("occluded_brightness")))
		_set_slider_val("gpu_occluded_alpha", float(gm.get_shader_parameter("occluded_alpha")))
		_set_slider_val("gpu_cap_scale", float(gm.get_shader_parameter("cap_scale")))
		_set_slider_val("gpu_min_px_atten", float(gm.get_shader_parameter("min_px_atten")))
		_set_slider_val("gpu_dist_atten_scale", float(gm.get_shader_parameter("dist_atten_scale")))

	var bm: ShaderMaterial = _world.get_beam_material() if _world.has_method("get_beam_material") else null
	if bm:
		_set_slider_val("core_intensity", float(bm.get_shader_parameter("core_intensity")))
		_set_slider_val("halo_intensity", float(bm.get_shader_parameter("halo_intensity")))
		_set_slider_val("flicker_amount", float(bm.get_shader_parameter("flicker_amount")))

	if _world.has_method("get_persistence"):
		_set_slider_val("persistence", float(_world.get_persistence()))

	var cm: ShaderMaterial = _world.get_crt_material() if _world.has_method("get_crt_material") else null
	if cm:
		_set_slider_val("bloom_lift", float(cm.get_shader_parameter("bloom_lift")))
		_set_slider_val("aberration", float(cm.get_shader_parameter("aberration")))
		_set_slider_val("grain_strength", float(cm.get_shader_parameter("grain_strength")))
		_set_slider_val("vignette_strength", float(cm.get_shader_parameter("vignette_strength")))

	if _ship:
		_set_slider_val("brake_damping", float(_ship.get("brake_damping")))
		_set_slider_val("roll_damping", float(_ship.get("roll_damping")))
		_set_slider_val("jump_distance", float(_ship.get("jump_distance")))
		_set_slider_val("jump_duration", float(_ship.get("jump_duration")))
		_set_slider_val("jump_exponent", float(_ship.get("jump_exponent")))

	if _world:
		_set_slider_val("star_count", float(_world.get("star_count")))
		_set_slider_val("star_intensity", float(_world.get("star_intensity")))
		_set_slider_val("star_variance", float(_world.get("star_variance")))
		_set_slider_val("star_color_variance", float(_world.get("star_color_variance")))
		_set_slider_val("star_trail_strength", float(_world.get("star_trail_strength")))

	_syncing = false

func _set_slider_val(key: String, v: float) -> void:
	if _sliders.has(key):
		(_sliders[key] as HSlider).value = v
	if _value_labels.has(key):
		(_value_labels[key] as Label).text = _format_val(key, v)

func _on_palette_selected(idx: int) -> void:
	if _syncing or not _world:
		return
	_world.select_palette(idx)
	_sync_from_world()

func _on_color_changed(role: String, color: Color) -> void:
	if _syncing or not _world:
		return
	_world.set_palette_color(role, color)

func _on_slider_changed(key: String, v: float) -> void:
	if _value_labels.has(key):
		(_value_labels[key] as Label).text = _format_val(key, v)
	if _syncing or not _world:
		return

	var renderer: VectorscopeRenderer = _world.get_renderer()
	var bm: ShaderMaterial = _world.get_beam_material()
	var cm: ShaderMaterial = _world.get_crt_material()

	match key:
		"line_width":
			if renderer: renderer.base_line_width = v
		"wobble_amount":
			if renderer: renderer.wobble_amount = v
		"occluded_brightness":
			if renderer: renderer.occluded_brightness = v
		"occluded_alpha":
			if renderer: renderer.occluded_alpha = v
		"core_intensity", "halo_intensity", "flicker_amount":
			if bm: bm.set_shader_parameter(key, v)
		"gpu_base_line_width", "gpu_core_intensity", "gpu_halo_intensity", "gpu_occluded_brightness", "gpu_occluded_alpha", "gpu_cap_scale", "gpu_min_px_atten", "gpu_dist_atten_scale":
			if _world.has_method("set_gpu_star_beam_param"):
				_world.set_gpu_star_beam_param(key.substr(4), v)
		"persistence":
			if _world.has_method("set_persistence"): _world.set_persistence(v)
		"brake_damping":
			if _ship: _ship.set("brake_damping", v)
		"roll_damping":
			if _ship: _ship.set("roll_damping", v)
		"jump_distance":
			if _ship: _ship.set("jump_distance", v)
		"jump_duration":
			if _ship: _ship.set("jump_duration", v)
		"jump_exponent":
			if _ship: _ship.set("jump_exponent", v)
		"star_count":
			if _world.has_method("set_star_count"): _world.set_star_count(int(v))
		"star_intensity":
			_world.set("star_intensity", v)
		"star_variance":
			_world.set("star_variance", v)
		"star_color_variance":
			_world.set("star_color_variance", v)
		"star_trail_strength":
			_world.set("star_trail_strength", v)
		"bloom_lift", "aberration", "grain_strength", "vignette_strength":
			if cm: cm.set_shader_parameter(key, v)

func _on_reset_pressed() -> void:
	if not _world:
		return
	_world.reset_look_defaults()
	_sync_from_world()
	_status_label.text = "Reset to Jordan 4 defaults"

func _take_screenshot() -> void:
	# Hide the Debug panel & toggle button briefly for a clean shot
	var was_open := _is_open
	if _panel:
		_panel.visible = false
	if _toggle_btn:
		_toggle_btn.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var img := get_viewport().get_texture().get_image()
	var dir_path := ProjectSettings.globalize_path("res://marketing/screenshots")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var ts := Time.get_datetime_string_from_system(false, false).replace(":", "-").replace("T", "_")
	var file_name := "vectorbit_%s.png" % ts
	var full_path := dir_path.path_join(file_name)
	var err := img.save_png(full_path)

	if _panel:
		_panel.visible = was_open
	if _toggle_btn:
		_toggle_btn.visible = true
	if _status_label:
		_status_label.text = ("Saved marketing/screenshots/" + file_name) if err == OK else ("Screenshot error: %d" % err)

func _copy_json_to_clipboard() -> void:
	if not _world:
		return
	var pal: VectorscopePalette = _world.get_active_palette()
	var settings := {}
	for k in _sliders.keys():
		settings[k] = snappedf((_sliders[k] as HSlider).value, 0.0001)
	var data := {
		"palette_name": pal.palette_name if pal else "",
		"colors": {
			"background": pal.background.to_html(true),
			"primary": pal.primary.to_html(true),
			"secondary": pal.secondary.to_html(true),
			"accent": pal.accent.to_html(true),
			"quaternary": pal.quaternary.to_html(true),
			"grid": pal.grid.to_html(true),
			"text": pal.text.to_html(true),
		},
		"settings": settings,
	}
	DisplayServer.clipboard_set(JSON.stringify(data, "\t"))
	_status_label.text = "Copied JSON to clipboard!"
