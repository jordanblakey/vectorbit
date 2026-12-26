extends CanvasLayer
## Minimal vectorscope-styled HUD using the bumper studio fonts.

@export var ship_path: NodePath
@export var world_path: NodePath

var _ship: Node3D
var _world: Node
var _stats_label: Label
var _controls_label: Label
var _hint_label: Label
var _banner_label: Label
var _banner_timer: float = 0.0
var _banner_duration: float = 2.4

func _ready() -> void:
	if ship_path != NodePath():
		_ship = get_node_or_null(ship_path)
	if world_path != NodePath():
		_world = get_node_or_null(world_path)

	var mono_font: Font = load("res://assets/fonts/ShareTechMono-Regular.ttf")
	var light_font: Font = load("res://assets/fonts/Jura-Light.ttf")
	var banner_font := FontVariation.new()
	banner_font.base_font = light_font
	banner_font.spacing_glyph = 6

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var top_left := VBoxContainer.new()
	top_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_left.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(top_left)

	_stats_label = Label.new()
	if light_font:
		_stats_label.add_theme_font_override("font", light_font)
	_stats_label.add_theme_font_size_override("font_size", 15)
	top_left.add_child(_stats_label)

	_controls_label = Label.new()
	if mono_font:
		_controls_label.add_theme_font_override("font", mono_font)
	_controls_label.add_theme_font_size_override("font_size", 12)
	_controls_label.text = "\n".join([
		"GAMEPAD (6DOF)",
		"  RT / LT: BOOST / BRAKE | LB / RB: ROLL",
		"  L-STICK: THRUST / STRAFE | R-STICK: PITCH / YAW",
		"  Y / B: UP / DOWN | X: JUMP | START: PAUSE",
		"",
		"KEYBOARD + MOUSE",
		"  WASD: THRUST / STRAFE | E/Q: UP/DOWN | Z/C: ROLL",
		"  ARROWS OR MOUSE: PITCH / YAW | SPACE: BOOST | SHIFT: BRAKE | V: JUMP",
		"  P: PAUSE | M: MUTE | N: NEXT TRACK | R: RESET | TAB: PALETTE",
	])
	top_left.add_child(_controls_label)

	_hint_label = Label.new()
	if mono_font:
		_hint_label.add_theme_font_override("font", mono_font)
	_hint_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hint_label.size_flags_vertical = Control.SIZE_SHRINK_END
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_hint_label)

	# Centered transient prompt banner ("FLY THROUGH GATES", "GATES RESET")
	_banner_label = Label.new()
	_banner_label.add_theme_font_override("font", banner_font)
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_label.add_theme_font_size_override("font_size", 36)
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_label.visible = false
	margin.add_child(_banner_label)

func show_banner(text: String, duration: float = 2.4) -> void:
	if not _banner_label:
		return
	_banner_label.text = text
	_banner_duration = maxf(duration, 0.5)
	_banner_timer = _banner_duration
	_banner_label.visible = true

func _process(delta: float) -> void:
	var txt_col := Color(0.85, 1.0, 0.98, 1.0)
	if _world and _world.has_method("get_palette_primary_color"):
		txt_col = _world.get_palette_text_color()
		_stats_label.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.92))
		_controls_label.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.65))
		_hint_label.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.55))

	if _banner_label and _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		var elapsed := _banner_duration - _banner_timer
		var fade_in := clampf(elapsed / 0.2, 0.0, 1.0)
		var fade_out := clampf(_banner_timer / 0.55, 0.0, 1.0)
		var alpha := minf(fade_in, fade_out) * 0.92
		_banner_label.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, alpha))
		if _banner_timer <= 0.0:
			_banner_label.visible = false

	if not _ship:
		return
	var p := _ship.global_position
	var spd: float = _ship.get_speed() if _ship.has_method("get_speed") else 0.0
	var pal_name: String = _world.get_palette_name() if (_world and _world.has_method("get_palette_name")) else ""
	var gate_str := ""
	if _world and _world.has_method("get_gate_progress"):
		var gp: Vector2i = _world.get_gate_progress()
		if gp.x >= gp.y:
			gate_str = "  |  GATES %d/%d CLEAR!" % [gp.x, gp.y]
		else:
			var dist: float = _world.get_distance_to_next_gate()
			gate_str = "  |  GATE %d/%d (%.0fm)" % [gp.x + 1, gp.y, dist]
	var boost_str := ""
	if _ship.has_method("is_boosting"):
		if _ship.is_boosting():
			boost_str = "  |  BOOST!"
		else:
			var cd: float = _ship.get_boost_cooldown()
			boost_str = "  |  BOOST %.1fs" % cd if cd > 0.05 else "  |  BOOST READY"
	var time_str := ""
	if _world and _world.has_method("get_run_time"):
		var rt: float = _world.get_run_time()
		var bt: float = _world.get_best_time()
		var bt_text := "%.2fs" % bt if bt > 0.0 else "--.--"
		time_str = "  |  TIME %05.2fs  |  BEST %s" % [rt, bt_text]
	_stats_label.text = "SPD %04.1f  |  %s%s%s%s" % [spd, pal_name.to_upper(), gate_str, boost_str, time_str]

	if _ship.has_method("is_mouse_captured") and _ship.is_mouse_captured():
		_hint_label.text = "MOUSE LOOK ACTIVE - ESC TO RELEASE"
	else:
		_hint_label.text = "CLICK TO CAPTURE MOUSE LOOK  |  TAB TO CYCLE PALETTE"
