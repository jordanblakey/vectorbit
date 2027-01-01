extends CanvasLayer
## Minimal pure-vector FPS counter + scrolling sparkline graph (F3 to toggle).

@export var world_path: NodePath

const SAMPLE_COUNT := 64
const SAMPLE_INTERVAL := 0.08
const MAX_FPS_SCALE := 90.0

var _world: Node
var _panel: Control
var _graph: Control
var _fps_label: Label
var _samples: PackedFloat32Array = PackedFloat32Array()
var _sample_timer: float = 0.0
var _visible_flag: bool = true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if world_path != NodePath():
		_world = get_node_or_null(world_path)

	_samples.resize(SAMPLE_COUNT)
	_samples.fill(60.0)

	var mono_font: Font = load("res://assets/fonts/ShareTechMono-Regular.ttf")

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -164
	_panel.offset_right = -16
	_panel.offset_top = -58
	_panel.offset_bottom = -16
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.05, 0.067, 0.55)
	style.border_color = Color(0.0, 0.79, 0.59, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	_panel.add_theme_stylebox_override("panel", style)
	root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 3)
	margin.add_theme_constant_override("margin_bottom", 4)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vbox)

	_fps_label = Label.new()
	if mono_font:
		_fps_label.add_theme_font_override("font", mono_font)
	_fps_label.add_theme_font_size_override("font_size", 10)
	_fps_label.add_theme_color_override("font_color", Color(0.85, 1.0, 0.98, 0.9))
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_fps_label)

	_graph = _SparklineCanvas.new()
	_graph.custom_minimum_size = Vector2(126, 18)
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_graph)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		_visible_flag = not _visible_flag
		if _panel:
			_panel.visible = _visible_flag

func _process(delta: float) -> void:
	if not _visible_flag:
		return
	var unscaled_delta := delta / maxf(Engine.time_scale, 0.0001) if Engine.time_scale > 0.0001 else (1.0 / maxf(Engine.get_frames_per_second(), 1.0))
	_sample_timer += unscaled_delta
	if _sample_timer >= SAMPLE_INTERVAL:
		_sample_timer = 0.0
		var fps := float(Engine.get_frames_per_second())
		for i in range(SAMPLE_COUNT - 1):
			_samples[i] = _samples[i + 1]
		_samples[SAMPLE_COUNT - 1] = fps
		var ms := 1000.0 / maxf(fps, 1.0)
		var segs := 0
		if _world and _world.has_method("get_segment_count"):
			segs = int(_world.get_segment_count())
		_fps_label.text = "FPS %3d | %4.1fms | %d" % [int(fps), ms, segs]
		var line_col := Color(0.0, 0.79, 0.59, 0.95)
		if fps < 30.0:
			line_col = Color(1.0, 0.35, 0.0, 0.95)
		elif fps < 52.0:
			line_col = Color(1.0, 0.72, 0.22, 0.95)
		(_graph as _SparklineCanvas).set_data(_samples, line_col, MAX_FPS_SCALE)

class _SparklineCanvas extends Control:
	var _data: PackedFloat32Array = PackedFloat32Array()
	var _col: Color = Color(0.0, 0.79, 0.59, 0.95)
	var _max_fps: float = 90.0

	func set_data(data: PackedFloat32Array, col: Color, max_fps: float) -> void:
		_data = data
		_col = col
		_max_fps = maxf(max_fps, 1.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 2.0 or h <= 2.0 or _data.size() < 2:
			return
		# Subtle 60 FPS reference hairline
		var y60 := h * (1.0 - clampf(60.0 / _max_fps, 0.0, 1.0))
		draw_line(Vector2(0.0, y60), Vector2(w, y60), Color(0.85, 1.0, 0.98, 0.16), 1.0)

		var pts := PackedVector2Array()
		pts.resize(_data.size())
		var step := w / float(_data.size() - 1)
		for i in range(_data.size()):
			var t := clampf(_data[i] / _max_fps, 0.0, 1.0)
			pts[i] = Vector2(float(i) * step, h * (1.0 - t))
		draw_polyline(pts, _col, 1.35, true)
