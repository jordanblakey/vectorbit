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
var _pause_menu: VBoxContainer
var _pause_main_box: VBoxContainer
var _pause_settings_box: VBoxContainer
var _pause_controls_box: VBoxContainer
var _controls_btn: Button
var _controls_status_lbl: Label
var _controls_profile_btn: Button
var _controls_profile: String = "gamepad"
var _controls_row_btns: Dictionary = {}
var _settings_btn: Button
var _music_btn: Button
var _sfx_btn: Button
var _repeat_btn: Button
var _back_btn: Button
var _pause_view: int = 0 # 0=root, 1=settings, 2=controls
var _rebind_action: StringName = StringName("")
var _rebind_baselines: Dictionary = {}
var _was_paused: bool = false

func _ready() -> void:
	_ensure_ui_gamepad_bindings()
	Input.joy_connection_changed.connect(func(_id: int, _connected: bool) -> void:
		ControlsConfig.apply_active_profiles()
		_refresh_controls_list()
	)
	call_deferred("_load_saved_controls")
	if ship_path != NodePath():
		_ship = get_node_or_null(ship_path)
	if world_path != NodePath():
		_world = get_node_or_null(world_path)

	var mono_font: Font = load("res://assets/fonts/ShareTechMono-Regular.ttf")
	var banner_font := FontVariation.new()
	banner_font.base_font = mono_font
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
	if mono_font:
		_stats_label.add_theme_font_override("font", mono_font)
	_stats_label.add_theme_font_size_override("font_size", 14)
	top_left.add_child(_stats_label)

	_controls_label = Label.new()
	if mono_font:
		_controls_label.add_theme_font_override("font", mono_font)
	_controls_label.add_theme_font_size_override("font_size", 12)
	_controls_label.text = "\n".join([
		"GAMEPAD (6DOF)",
		"  RT / LT: BOOST / BRAKE | LB / RB: ROLL",
		"  L-STICK: THRUST / STRAFE | R-STICK: PITCH / YAW",
		"  Y / B: UP / DOWN | L3: JUMP | START: PAUSE",
		"",
		"KEYBOARD + MOUSE",
		"  WASD: THRUST / STRAFE | E/Q: UP/DOWN | Z/C: ROLL",
		"  ARROWS OR MOUSE: PITCH / YAW | SPACE: BOOST | SHIFT: BRAKE | V: JUMP",
		"  P: PAUSE | G: STAR MAP | M: MUTE | N: NEXT TRACK | R: RESET",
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

	# Minimal pure-vector pause menu positioned below the vectorscope PAUSED title
	_pause_menu = VBoxContainer.new()
	_pause_menu.anchor_left = 0.5
	_pause_menu.anchor_right = 0.5
	_pause_menu.anchor_top = 0.56
	_pause_menu.anchor_bottom = 0.56
	_pause_menu.offset_left = -110
	_pause_menu.offset_right = 110
	_pause_menu.offset_top = 0
	_pause_menu.offset_bottom = 140
	_pause_menu.visible = false
	add_child(_pause_menu)

	_pause_main_box = VBoxContainer.new()
	_pause_main_box.add_theme_constant_override("separation", 10)
	_pause_menu.add_child(_pause_main_box)

	_settings_btn = _make_vector_button("SETTINGS", mono_font)
	_settings_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		_set_pause_view(1)
	)
	_pause_main_box.add_child(_settings_btn)

	_pause_settings_box = VBoxContainer.new()
	_pause_settings_box.add_theme_constant_override("separation", 10)
	_pause_settings_box.visible = false
	_pause_menu.add_child(_pause_settings_box)

	_music_btn = _make_vector_button("MUSIC: ON", mono_font)
	_music_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		if _world and _world.has_method("set_music_enabled"):
			_world.set_music_enabled(not _world.is_music_enabled())
	)
	_pause_settings_box.add_child(_music_btn)

	_sfx_btn = _make_vector_button("SFX: ON", mono_font)
	_sfx_btn.pressed.connect(func() -> void:
		if _world and _world.has_method("set_sfx_enabled"):
			var next_on: bool = not _world.is_sfx_enabled()
			_world.set_sfx_enabled(next_on)
			if next_on:
				_play_ui_sfx("ui_click")
	)
	_pause_settings_box.add_child(_sfx_btn)

	_repeat_btn = _make_vector_button("REPEAT: OFF", mono_font)
	_repeat_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		if _world and _world.has_method("set_repeat_track"):
			_world.set_repeat_track(not _world.is_repeat_track())
	)
	_pause_settings_box.add_child(_repeat_btn)

	_controls_btn = _make_vector_button("CONTROLS", mono_font)
	_controls_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		_refresh_controls_list()
		_set_pause_view(2)
	)
	_pause_settings_box.add_child(_controls_btn)

	_back_btn = _make_vector_button("BACK", mono_font)
	_back_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_back")
		_set_pause_view(0)
	)
	_pause_settings_box.add_child(_back_btn)

	# Remappable controls submenu (Keyboard / Gamepad / HOTAS, persisted to user://controls.cfg)
	_pause_controls_box = VBoxContainer.new()
	_pause_controls_box.add_theme_constant_override("separation", 6)
	_pause_controls_box.visible = false
	_pause_menu.add_child(_pause_controls_box)

	_controls_profile_btn = _make_vector_button("DEVICE: GAMEPAD", mono_font)
	_controls_profile_btn.custom_minimum_size = Vector2(360, 28)
	_controls_profile_btn.add_theme_font_size_override("font_size", 11)
	_controls_profile_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		var idx := ControlsConfig.PROFILES.find(_controls_profile)
		_controls_profile = ControlsConfig.PROFILES[(idx + 1) % ControlsConfig.PROFILES.size()]
		_refresh_controls_list()
	)
	_pause_controls_box.add_child(_controls_profile_btn)

	_controls_status_lbl = Label.new()
	if mono_font:
		_controls_status_lbl.add_theme_font_override("font", mono_font)
	_controls_status_lbl.add_theme_font_size_override("font_size", 11)
	_controls_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.38, 0.95))
	_controls_status_lbl.text = "SELECT ACTION TO REBIND"
	_pause_controls_box.add_child(_controls_status_lbl)

	var ctrl_scroll := ScrollContainer.new()
	ctrl_scroll.custom_minimum_size = Vector2(360, 230)
	ctrl_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pause_controls_box.add_child(ctrl_scroll)

	var ctrl_pad := MarginContainer.new()
	ctrl_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_pad.add_theme_constant_override("margin_right", 10)
	ctrl_scroll.add_child(ctrl_pad)

	var ctrl_list := VBoxContainer.new()
	ctrl_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_list.add_theme_constant_override("separation", 5)
	ctrl_pad.add_child(ctrl_list)

	for item in ControlsConfig.ACTIONS:
		var act_id := StringName(item["id"])
		var btn := _make_vector_button("%s : %s" % [item["label"], ControlsConfig.format_action_for_profile(_controls_profile, act_id)], mono_font)
		btn.custom_minimum_size = Vector2(340, 28)
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(func() -> void: _begin_rebind(act_id, String(item["label"])))
		ctrl_list.add_child(btn)
		_controls_row_btns[act_id] = btn

	var ctrl_footer := HBoxContainer.new()
	ctrl_footer.add_theme_constant_override("separation", 8)
	_pause_controls_box.add_child(ctrl_footer)

	var reset_btn := _make_vector_button("RESET DEFAULTS", mono_font)
	reset_btn.custom_minimum_size = Vector2(176, 30)
	reset_btn.add_theme_font_size_override("font_size", 11)
	reset_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		ControlsConfig.reset_profile_to_defaults(_controls_profile)
		_refresh_controls_list()
		if _controls_status_lbl:
			_controls_status_lbl.text = "%s DEFAULTS RESTORED" % _controls_profile.to_upper()
	)
	ctrl_footer.add_child(reset_btn)

	var ctrl_back := _make_vector_button("BACK", mono_font)
	ctrl_back.custom_minimum_size = Vector2(176, 30)
	ctrl_back.add_theme_font_size_override("font_size", 11)
	ctrl_back.pressed.connect(func() -> void:
		_play_ui_sfx("ui_back")
		_rebind_action = StringName("")
		_set_pause_view(1)
	)
	ctrl_footer.add_child(ctrl_back)

func _load_saved_controls() -> void:
	_controls_profile = ControlsConfig.get_active_joy_profile()
	ControlsConfig.load_all()
	_refresh_controls_list()

func _refresh_controls_list() -> void:
	if _controls_profile_btn:
		_controls_profile_btn.text = "DEVICE: %s (CLICK TO SWITCH)" % _controls_profile.to_upper()
	for item in ControlsConfig.ACTIONS:
		var act_id := StringName(item["id"])
		var btn: Button = _controls_row_btns.get(act_id) as Button
		if btn:
			btn.text = "%s : %s" % [item["label"], ControlsConfig.format_action_for_profile(_controls_profile, act_id)]

func _begin_rebind(action: StringName, label_text: String) -> void:
	_play_ui_sfx("ui_click")
	_rebind_action = action
	_rebind_baselines.clear()
	for id in Input.get_connected_joypads():
		for ax in range(8):
			_rebind_baselines["%d:%d" % [id, ax]] = Input.get_joy_axis(id, ax)
	if _controls_status_lbl:
		_controls_status_lbl.text = "PRESS KEY / BTN / AXIS FOR %s (ESC CANCEL)" % label_text

func _finish_rebind(ev: InputEvent) -> void:
	if _rebind_action == StringName(""):
		return
	var act := _rebind_action
	_rebind_action = StringName("")
	ControlsConfig.save_profile_binding(_controls_profile, act, ev)
	_play_ui_sfx("ui_click")
	_refresh_controls_list()
	if _controls_status_lbl:
		_controls_status_lbl.text = "[%s] %s -> %s" % [_controls_profile.to_upper(), String(act).to_upper(), ControlsConfig.format_event(ev)]

func _play_ui_sfx(id: String) -> void:
	if _world and _world.has_method("play_sfx"):
		_world.play_sfx(id, -11.0)

func _ensure_ui_gamepad_bindings() -> void:
	for pair in [
		["ui_accept", JOY_BUTTON_A],
		["ui_cancel", JOY_BUTTON_B],
		["ui_up", JOY_BUTTON_DPAD_UP],
		["ui_down", JOY_BUTTON_DPAD_DOWN],
	]:
		var action: StringName = pair[0]
		var btn_idx: JoyButton = pair[1]
		if not InputMap.has_action(action):
			continue
		var ev := InputEventJoypadButton.new()
		ev.device = -1 # Accept input from ALL connected gamepads
		ev.button_index = btn_idx
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)

func _set_pause_view(view_idx: int) -> void:
	_pause_view = view_idx
	if _pause_menu:
		if view_idx == 2:
			_pause_menu.anchor_top = 0.42
			_pause_menu.anchor_bottom = 0.42
			_pause_menu.offset_left = -180
			_pause_menu.offset_right = 180
		else:
			_pause_menu.anchor_top = 0.56
			_pause_menu.anchor_bottom = 0.56
			_pause_menu.offset_left = -110
			_pause_menu.offset_right = 110
	if _pause_main_box:
		_pause_main_box.visible = view_idx == 0
	if _pause_settings_box:
		_pause_settings_box.visible = view_idx == 1
	if _pause_controls_box:
		_pause_controls_box.visible = view_idx == 2
	_focus_active_pause_btn()

func _input(event: InputEvent) -> void:
	var paused: bool = _world != null and _world.has_method("is_paused") and _world.is_paused()
	if not paused:
		return
	# Active rebind listener (captures physical key or joypad/HOTAS button)
	if _rebind_action != StringName(""):
		if event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_ESCAPE:
				_rebind_action = StringName("")
				_play_ui_sfx("ui_back")
				if _controls_status_lbl:
					_controls_status_lbl.text = "CANCELLED"
			else:
				var ke := InputEventKey.new()
				ke.physical_keycode = event.physical_keycode
				_finish_rebind(ke)
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventJoypadButton and event.pressed:
			var be := InputEventJoypadButton.new()
			be.device = event.device
			be.button_index = event.button_index
			_finish_rebind(be)
			get_viewport().set_input_as_handled()
			return
		return
	if event.is_action_pressed("ui_cancel"):
		if _pause_view == 2:
			_play_ui_sfx("ui_back")
			_set_pause_view(1)
		elif _pause_view == 1:
			_play_ui_sfx("ui_back")
			_set_pause_view(0)
		elif _world and _world.has_method("resume_game"):
			_world.resume_game()
		get_viewport().set_input_as_handled()

func _focus_active_pause_btn() -> void:
	if _pause_view == 2:
		var first_btn: Button = _controls_row_btns.get(StringName(ControlsConfig.ACTIONS[0]["id"])) as Button
		if first_btn:
			first_btn.grab_focus()
	elif _pause_view == 1:
		if _music_btn:
			_music_btn.grab_focus()
	else:
		if _settings_btn:
			_settings_btn.grab_focus()

func _make_vector_button(label_text: String, font: Font) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(220, 34)
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if font:
		btn.add_theme_font_override("font", font)
	btn.add_theme_font_size_override("font_size", 13)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.02, 0.04, 0.06, 0.45)
	normal.border_color = Color(0.0, 0.85, 0.72, 0.7)
	normal.set_border_width_all(1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.0, 0.35, 0.32, 0.45)
	hover.border_color = Color(0.85, 1.0, 0.98, 0.95)
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.0, 0.55, 0.48, 0.55)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", Color(0.85, 1.0, 0.98, 0.95))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	btn.focus_entered.connect(func() -> void:
		if _world and _world.has_method("is_paused") and _world.is_paused():
			_play_ui_sfx("ui_move")
	)
	btn.add_theme_color_override("font_focus_color", Color(1.0, 1.0, 1.0, 1.0))
	return btn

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
	var status_str := ""
	if _ship.has_method("get_jump_arm_progress"):
		var arm_p: float = _ship.get_jump_arm_progress()
		if _ship.has_method("is_warping") and _ship.is_warping():
			status_str = "  |  HYPERSPACE"
		elif arm_p > 0.0:
			status_str = "  |  PRIMING WARP DRIVE %d%%" % int(round(arm_p * 100.0))
		else:
			var jcd: float = _ship.get_jump_cooldown() if _ship.has_method("get_jump_cooldown") else 0.0
			status_str = "  |  WARP %.1fs" % jcd if jcd > 0.05 else "  |  WARP READY"
	if _ship.has_method("is_boosting") and _ship.is_boosting():
		status_str += "  |  BOOST!"
	elif _ship.has_method("is_orbital_locked") and _ship.is_orbital_locked():
		status_str += "  |  ORBITAL LOCK: VEGA"
	var time_str := ""
	if _world and _world.has_method("get_run_time"):
		var rt: float = _world.get_run_time()
		var bt: float = _world.get_best_time()
		var bt_text := "%.2fs" % bt if bt > 0.0 else "--.--"
		time_str = "  |  TIME %05.2fs  |  BEST %s" % [rt, bt_text]
	_stats_label.text = "SPD %04.1f  |  %s%s%s%s" % [spd, pal_name.to_upper(), gate_str, status_str, time_str]

	var paused: bool = _world != null and _world.has_method("is_paused") and _world.is_paused()
	if not paused:
		_pause_view = 0
		_rebind_action = StringName("")
	if _pause_menu:
		_pause_menu.visible = paused
		if paused:
			if not _was_paused:
				_set_pause_view(0)
			if _rebind_action != StringName(""):
				for id in Input.get_connected_joypads():
					for ax in range(8):
						var key := "%d:%d" % [id, ax]
						var base: float = float(_rebind_baselines.get(key, 0.0))
						var cur: float = Input.get_joy_axis(id, ax)
						var d := cur - base
						if absf(d) > 0.45:
							var ae := InputEventJoypadMotion.new()
							ae.device = id
							ae.axis = ax as JoyAxis
							ae.axis_value = 1.0 if d > 0.0 else -1.0
							_finish_rebind(ae)
							break
					if _rebind_action == StringName(""):
						break
			if _music_btn and _world.has_method("is_music_enabled"):
				_music_btn.text = "MUSIC: ON" if _world.is_music_enabled() else "MUSIC: OFF"
			if _sfx_btn and _world.has_method("is_sfx_enabled"):
				_sfx_btn.text = "SFX: ON" if _world.is_sfx_enabled() else "SFX: OFF"
			if _repeat_btn and _world.has_method("is_repeat_track"):
				_repeat_btn.text = "REPEAT: ON" if _world.is_repeat_track() else "REPEAT: OFF"
	_was_paused = paused

	if _ship.has_method("is_mouse_captured") and _ship.is_mouse_captured():
		_hint_label.text = "MOUSE LOOK ACTIVE - ESC TO RELEASE"
	else:
		_hint_label.text = "CLICK TO CAPTURE MOUSE LOOK"
