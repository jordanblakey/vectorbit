extends CanvasLayer
## Minimal vectorscope-styled HUD using the bumper studio fonts.

@export var ship_path: NodePath
@export var world_path: NodePath

var _ship: Node3D
var _world: Node
var _stats_label: Label
var _course_hud_label: Label
var _banner_label: Label
var _alert_panel: VBoxContainer
var _alert_header_panel: PanelContainer
var _alert_header_style: StyleBoxFlat
var _alert_label: Label
var _alert_sub_label: Label
var _alert_time: float = 0.0
var _alert_was_active: bool = false
var _alert_blink_was_on: bool = false
var _gravity_minimap: Control
var _minimap_alpha: float = 0.0
var _music_player_panel: PanelContainer
var _music_lcd_lbl: Label
var _music_name_lbl: Label
var _music_play_btn: Button
var _music_seek_dir: int = 0
var _music_seek_hold: float = 0.0
var _music_seek_scrubbed: bool = false
const MUSIC_SEEK_HOLD_THRESHOLD: float = 0.30
const MUSIC_SEEK_RATE: float = 12.0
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
	top_left.add_theme_constant_override("separation", 2)
	top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(top_left)

	# Flight / Ship status group (always visible regardless of active course)
	_stats_label = Label.new()
	if mono_font:
		_stats_label.add_theme_font_override("font", mono_font)
	_stats_label.add_theme_font_size_override("font_size", 14)
	top_left.add_child(_stats_label)

	# Course HUD group (swappable / hideable per active course)
	_course_hud_label = Label.new()
	if mono_font:
		_course_hud_label.add_theme_font_override("font", mono_font)
	_course_hud_label.add_theme_font_size_override("font_size", 12)
	top_left.add_child(_course_hud_label)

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

	# Two-tone CRT hazard warning: tight reversed-out "WARNING" strip + dark orange-red detail line below
	var alert_header_font := FontVariation.new()
	alert_header_font.base_font = mono_font
	alert_header_font.variation_embolden = 0.55
	alert_header_font.spacing_glyph = 0
	alert_header_font.spacing_top = 0
	alert_header_font.spacing_bottom = -2

	_alert_panel = VBoxContainer.new()
	_alert_panel.anchor_left = 0.5
	_alert_panel.anchor_right = 0.5
	_alert_panel.anchor_top = 0.09
	_alert_panel.anchor_bottom = 0.09
	_alert_panel.offset_left = -120
	_alert_panel.offset_right = 120
	_alert_panel.offset_top = 0
	_alert_panel.offset_bottom = 44
	_alert_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_alert_panel.add_theme_constant_override("separation", 3)
	_alert_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_panel.visible = false
	add_child(_alert_panel)

	_alert_header_panel = PanelContainer.new()
	_alert_header_panel.size_flags_horizontal = Control.SIZE_FILL
	_alert_header_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_header_style = StyleBoxFlat.new()
	_alert_header_style.bg_color = Color(1.0, 0.45, 0.08, 0.98)
	_alert_header_style.set_corner_radius_all(0)
	_alert_header_style.content_margin_left = 8
	_alert_header_style.content_margin_right = 8
	_alert_header_style.content_margin_top = 1
	_alert_header_style.content_margin_bottom = 2
	_alert_header_panel.add_theme_stylebox_override("panel", _alert_header_style)
	_alert_panel.add_child(_alert_header_panel)

	_alert_label = Label.new()
	_alert_label.add_theme_font_override("font", alert_header_font)
	_alert_label.add_theme_font_size_override("font_size", 14)
	_alert_label.add_theme_color_override("font_color", Color(0.05, 0.02, 0.01, 1.0))
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_alert_label.text = "WARNING"
	_alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_header_panel.add_child(_alert_label)

	_alert_sub_label = Label.new()
	if mono_font:
		_alert_sub_label.add_theme_font_override("font", mono_font)
	_alert_sub_label.add_theme_font_size_override("font_size", 13)
	_alert_sub_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.04, 0.98))
	_alert_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_sub_label.text = "EXTREME RADIATION"
	_alert_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_panel.add_child(_alert_sub_label)

	# Put the hexagonal gravity-well minimap on its own layer BEHIND CRTLayer so it gets
	# authentic CRT phosphor glow & subtle RGB shift while all text UI stays razor sharp.
	var minimap_layer := CanvasLayer.new()
	minimap_layer.name = "GravityMinimapLayer"
	minimap_layer.layer = 0
	get_parent().call_deferred("add_child", minimap_layer)
	_gravity_minimap = _GravityMinimapCanvas.new()
	_gravity_minimap.anchor_left = 0.0
	_gravity_minimap.anchor_right = 0.0
	_gravity_minimap.anchor_top = 1.0
	_gravity_minimap.anchor_bottom = 1.0
	_gravity_minimap.offset_left = 18
	_gravity_minimap.offset_right = 236
	_gravity_minimap.offset_top = -170
	_gravity_minimap.offset_bottom = -16
	_gravity_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap_layer.add_child(_gravity_minimap)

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

	# Compact Discman-style music player in the top-right corner of the pause menu
	_music_player_panel = PanelContainer.new()
	_music_player_panel.anchor_left = 1.0
	_music_player_panel.anchor_right = 1.0
	_music_player_panel.anchor_top = 0.0
	_music_player_panel.anchor_bottom = 0.0
	_music_player_panel.offset_left = -196
	_music_player_panel.offset_right = -18
	_music_player_panel.offset_top = 14
	_music_player_panel.offset_bottom = 92
	var mp_style := StyleBoxFlat.new()
	mp_style.bg_color = Color(0.03, 0.045, 0.06, 0.72)
	mp_style.border_color = Color(0.0, 0.79, 0.59, 0.55)
	mp_style.set_border_width_all(1)
	mp_style.set_content_margin_all(7)
	_music_player_panel.add_theme_stylebox_override("panel", mp_style)
	_music_player_panel.visible = false
	add_child(_music_player_panel)

	var mp_vbox := VBoxContainer.new()
	mp_vbox.add_theme_constant_override("separation", 5)
	_music_player_panel.add_child(mp_vbox)

	_music_lcd_lbl = Label.new()
	if mono_font:
		_music_lcd_lbl.add_theme_font_override("font", mono_font)
	_music_lcd_lbl.add_theme_font_size_override("font_size", 16)
	_music_lcd_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_music_lcd_lbl.text = "01  00:00"
	mp_vbox.add_child(_music_lcd_lbl)

	_music_name_lbl = Label.new()
	if mono_font:
		_music_name_lbl.add_theme_font_override("font", mono_font)
	_music_name_lbl.add_theme_font_size_override("font_size", 10)
	_music_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_music_name_lbl.clip_text = true
	_music_name_lbl.text = ""
	mp_vbox.add_child(_music_name_lbl)

	var mp_row := HBoxContainer.new()
	mp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mp_row.add_theme_constant_override("separation", 6)
	mp_vbox.add_child(mp_row)

	var prev_btn := _make_vector_button("<<", mono_font)
	prev_btn.custom_minimum_size = Vector2(38, 22)
	prev_btn.add_theme_font_size_override("font_size", 10)
	prev_btn.tooltip_text = "Tap: prev track | Hold: rewind"
	prev_btn.button_down.connect(func() -> void:
		_music_seek_dir = -1
		_music_seek_hold = 0.0
		_music_seek_scrubbed = false
	)
	prev_btn.button_up.connect(func() -> void:
		var did_scrub := _music_seek_scrubbed
		_music_seek_dir = 0
		_music_seek_hold = 0.0
		_music_seek_scrubbed = false
		if not did_scrub:
			_play_ui_sfx("ui_click")
			if _world and _world.has_method("prev_track"):
				_world.prev_track(false)
	)
	mp_row.add_child(prev_btn)

	_music_play_btn = _make_vector_button("||", mono_font)
	_music_play_btn.custom_minimum_size = Vector2(44, 22)
	_music_play_btn.add_theme_font_size_override("font_size", 10)
	_music_play_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		if _world and _world.has_method("set_music_enabled"):
			_world.set_music_enabled(not _world.is_music_enabled())
	)
	mp_row.add_child(_music_play_btn)

	var next_btn := _make_vector_button(">>", mono_font)
	next_btn.custom_minimum_size = Vector2(36, 22)
	next_btn.add_theme_font_size_override("font_size", 10)
	next_btn.tooltip_text = "Tap: next track | Hold: fast-forward"
	next_btn.button_down.connect(func() -> void:
		_music_seek_dir = 1
		_music_seek_hold = 0.0
		_music_seek_scrubbed = false
	)
	next_btn.button_up.connect(func() -> void:
		var did_scrub := _music_seek_scrubbed
		_music_seek_dir = 0
		_music_seek_hold = 0.0
		_music_seek_scrubbed = false
		if not did_scrub:
			_play_ui_sfx("ui_click")
			if _world and _world.has_method("next_track"):
				_world.next_track(false)
	)
	mp_row.add_child(next_btn)

	_repeat_btn = _make_vector_button("R", mono_font)
	_repeat_btn.custom_minimum_size = Vector2(28, 22)
	_repeat_btn.add_theme_font_size_override("font_size", 10)
	_repeat_btn.tooltip_text = "Repeat current track"
	_repeat_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		if _world and _world.has_method("set_repeat_track"):
			_world.set_repeat_track(not _world.is_repeat_track())
	)
	mp_row.add_child(_repeat_btn)

	_pause_main_box = VBoxContainer.new()
	_pause_main_box.add_theme_constant_override("separation", 10)
	_pause_menu.add_child(_pause_main_box)

	_settings_btn = _make_vector_button("SETTINGS", mono_font)
	_settings_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		_set_pause_view(1)
	)
	_pause_main_box.add_child(_settings_btn)

	_controls_btn = _make_vector_button("CONTROLS", mono_font)
	_controls_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		_refresh_controls_list()
		_set_pause_view(2)
	)
	_pause_main_box.add_child(_controls_btn)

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
	ctrl_scroll.custom_minimum_size = Vector2(360, 260)
	ctrl_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vbar := ctrl_scroll.get_v_scroll_bar()
	if vbar:
		var sb_track := StyleBoxFlat.new()
		sb_track.bg_color = Color(0.02, 0.04, 0.05, 0.55)
		sb_track.set_corner_radius_all(0)
		sb_track.content_margin_left = 3
		sb_track.content_margin_right = 3
		var sb_grab := StyleBoxFlat.new()
		sb_grab.bg_color = Color(0.0, 0.85, 0.72, 0.82)
		sb_grab.set_corner_radius_all(0)
		var sb_grab_hi := sb_grab.duplicate() as StyleBoxFlat
		sb_grab_hi.bg_color = Color(0.45, 1.0, 0.88, 1.0)
		vbar.add_theme_stylebox_override("scroll", sb_track)
		vbar.add_theme_stylebox_override("grabber", sb_grab)
		vbar.add_theme_stylebox_override("grabber_highlight", sb_grab_hi)
		vbar.add_theme_stylebox_override("grabber_pressed", sb_grab_hi)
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
		_set_pause_view(0)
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

func _play_ui_sfx(id: String, volume_db: float = -11.0) -> void:
	if _world and _world.has_method("play_sfx"):
		_world.play_sfx(id, volume_db)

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
	if _world and _world.has_method("set_pause_title_visible"):
		_world.set_pause_title_visible(view_idx != 2)
	if _pause_menu:
		if view_idx == 2:
			_pause_menu.anchor_top = 0.22
			_pause_menu.anchor_bottom = 0.22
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
			_set_pause_view(0)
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

class _GravityMinimapCanvas extends Control:
	var _world: Node
	var _ship: Node

	func update_state(world: Node, ship: Node) -> void:
		_world = world
		_ship = ship
		queue_redraw()

	func _eval_pt(nx: float, nz: float, ship_pos: Vector3, world_half: float, map_scale: float, origin: Vector2, sources: Array[Dictionary]) -> Array:
		var wx := ship_pos.x + nx * world_half
		var wz := ship_pos.z + nz * world_half
		var pull := 0.0
		for gs in sources:
			var sp: Vector3 = gs["pos"]
			var dx := wx - sp.x
			var dz := wz - sp.z
			var mu_scale := float(gs.get("mu", 526500.0)) / 526500.0
			# Smooth Plummer potential (C-infinity rounded bowl, zero sharp V-tip at r=0!)
			var r2_norm := (dx * dx + dz * dz) / (560.0 * 560.0)
			pull += (mu_scale * 0.72) / sqrt(r2_norm + 0.38)
		# Soft asymptotic compression avoids any hard clamp crease near the bottom
		var norm_d := pull / (1.0 + pull * 0.42)
		var rx := nx * world_half
		var rz := nz * world_half
		var ix := (rx - rz) * 0.866 * map_scale
		var iy := (rx + rz) * 0.40 * map_scale + norm_d * 48.0
		return [origin + Vector2(ix, iy), clampf(norm_d, 0.0, 1.0)]

	func _draw() -> void:
		if not _ship or not _world or not _world.has_method("get_gravity_sources"):
			return
		var sources: Array[Dictionary] = _world.get_gravity_sources()
		var ship_pos: Vector3 = _ship.global_position
		var world_half := 2800.0
		var n_lines := 14
		var n_samples := 44
		var hex_limit := 1.52
		var map_scale := 72.0 / world_half
		var origin := Vector2(size.x * 0.5, size.y * 0.44)
		var pal: VectorscopePalette = _world.get_active_palette() if _world.has_method("get_active_palette") else null
		var col_flat := pal.quaternary if pal else Color(0.0, 0.79, 0.59, 1.0)
		col_flat.a = 0.50
		var col_mid := Color(col_flat.r, col_flat.g, col_flat.b, 0.75)
		var col_deep := Color(col_flat.r, col_flat.g, col_flat.b, 0.96)
		var txt_col := pal.text if pal else Color(0.85, 1.0, 0.98, 1.0)

		var fwd_flat := Vector2(-_ship.transform.basis.z.x, -_ship.transform.basis.z.z)
		if fwd_flat.length_squared() < 0.001:
			fwd_flat = Vector2(0.0, -1.0)
		fwd_flat = fwd_flat.normalized()

		# Constant-Z continuous polylines (zero overlapping segment dots!)
		for gz in range(n_lines + 1):
			var nz := (float(gz) / float(n_lines)) * 2.0 - 1.0
			var max_nx := minf(1.0, hex_limit - absf(nz))
			if max_nx <= 0.02:
				continue
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			for s in range(n_samples + 1):
				var nx := lerpf(-max_nx, max_nx, float(s) / float(n_samples))
				var arr := _eval_pt(nx, nz, ship_pos, world_half, map_scale, origin, sources)
				var d: float = float(arr[1])
				pts.append(arr[0] as Vector2)
				cols.append(col_flat.lerp(col_mid, clampf(d * 1.9, 0.0, 1.0)).lerp(col_deep, clampf((d - 0.45) * 1.9, 0.0, 1.0)))
			draw_polyline_colors(pts, cols, 1.25, true)

		# Constant-X continuous polylines (zero overlapping segment dots!)
		for gx in range(n_lines + 1):
			var nx := (float(gx) / float(n_lines)) * 2.0 - 1.0
			var max_nz := minf(1.0, hex_limit - absf(nx))
			if max_nz <= 0.02:
				continue
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			for s in range(n_samples + 1):
				var nz := lerpf(-max_nz, max_nz, float(s) / float(n_samples))
				var arr := _eval_pt(nx, nz, ship_pos, world_half, map_scale, origin, sources)
				var d: float = float(arr[1])
				pts.append(arr[0] as Vector2)
				cols.append(col_flat.lerp(col_mid, clampf(d * 1.9, 0.0, 1.0)).lerp(col_deep, clampf((d - 0.45) * 1.9, 0.0, 1.0)))
			draw_polyline_colors(pts, cols, 1.25, true)

		# Crisp closed outer hexagonal bezel (subdivided so the rim deforms smoothly with nearby wells!)
		var hex_corners: Array[Vector2] = [
			Vector2(1.0, -0.52), Vector2(1.0, 0.52), Vector2(0.52, 1.0),
			Vector2(-0.52, 1.0), Vector2(-1.0, 0.52), Vector2(-1.0, -0.52),
			Vector2(-0.52, -1.0), Vector2(0.52, -1.0),
		]
		var bezel_pts := PackedVector2Array()
		var bezel_cols := PackedColorArray()
		var edge_steps := 16
		for k in range(hex_corners.size()):
			var a_c := hex_corners[k]
			var b_c := hex_corners[(k + 1) % hex_corners.size()]
			for s in range(edge_steps):
				var u := float(s) / float(edge_steps)
				var cp := a_c.lerp(b_c, u)
				var arr := _eval_pt(cp.x, cp.y, ship_pos, world_half, map_scale, origin, sources)
				var d: float = float(arr[1])
				bezel_pts.append(arr[0] as Vector2)
				bezel_cols.append(col_flat.lerp(col_mid, clampf(d * 1.9, 0.0, 1.0)).lerp(col_deep, clampf((d - 0.45) * 1.9, 0.0, 1.0)))
		bezel_pts.append(bezel_pts[0])
		bezel_cols.append(bezel_cols[0])
		draw_polyline_colors(bezel_pts, bezel_cols, 1.35, true)

		# Clean ship position dot riding right on the warped sheet
		var ship_pt: Vector2 = _eval_pt(0.0, 0.0, ship_pos, world_half, map_scale, origin, sources)[0]
		draw_circle(ship_pt, 2.4, col_flat.lerp(txt_col, 0.55))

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
		if _course_hud_label:
			_course_hud_label.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.72))
		if _music_lcd_lbl:
			_music_lcd_lbl.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.92))
		if _music_name_lbl:
			_music_name_lbl.add_theme_color_override("font_color", Color(txt_col.r, txt_col.g, txt_col.b, 0.6))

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
		var lock_name: String = _ship.get_orbital_lock_name() if _ship.has_method("get_orbital_lock_name") else "STAR"
		status_str += "  |  ORBITAL LOCK: %s" % lock_name
	var time_str := ""
	if _world and _world.has_method("get_run_time"):
		var rt: float = _world.get_run_time()
		var bt: float = _world.get_best_time()
		var bt_text := "%.2fs" % bt if bt > 0.0 else "--.--"
		time_str = "  |  TIME %05.2fs  |  BEST %s" % [rt, bt_text]
	# Flight status group: Speed + Warp (+ Boost / Orbital Lock)
	_stats_label.text = "SPD %04.1f%s" % [spd, status_str]
	# Course HUD group: Gate progress + Timer + Best time (swappable per course)
	if _course_hud_label:
		var course_parts: Array[String] = []
		if not gate_str.is_empty():
			course_parts.append(gate_str.trim_prefix("  |  "))
		if not time_str.is_empty():
			course_parts.append(time_str.trim_prefix("  |  "))
		_course_hud_label.text = "  |  ".join(course_parts)
		_course_hud_label.visible = not course_parts.is_empty()

	var paused: bool = _world != null and _world.has_method("is_paused") and _world.is_paused()
	if not paused:
		_pause_view = 0
		_rebind_action = StringName("")
		_music_seek_dir = 0
		_music_seek_hold = 0.0
		_music_seek_scrubbed = false
	if _music_player_panel:
		_music_player_panel.visible = paused
	if _gravity_minimap:
		var map_open: bool = _world != null and _world.has_method("is_star_map_open") and _world.is_star_map_open()
		var has_nearby_well := false
		if not paused and not map_open and _world and _world.has_method("get_gravity_sources"):
			var gs_list: Array[Dictionary] = _world.get_gravity_sources()
			for gs in gs_list:
				var sp: Vector3 = gs["pos"]
				if _ship.global_position.distance_to(sp) <= 3000.0:
					has_nearby_well = true
					break
		var target_mm_alpha := 1.0 if (has_nearby_well and not paused and not map_open) else 0.0
		var fade_rate := 3.8 if target_mm_alpha > _minimap_alpha else 1.8
		_minimap_alpha = move_toward(_minimap_alpha, target_mm_alpha, delta * fade_rate)
		_gravity_minimap.visible = _minimap_alpha > 0.005
		if _gravity_minimap.visible:
			_gravity_minimap.modulate = Color(1.0, 1.0, 1.0, _minimap_alpha)
			_gravity_minimap.call("update_state", _world, _ship)
	if _alert_panel:
		var map_open_a: bool = _world != null and _world.has_method("is_star_map_open") and _world.is_star_map_open()
		var in_hazard := false
		var hazard_severity := 0.0
		if not paused and not map_open_a and _world and _world.has_method("get_gravity_sources"):
			var sources_a: Array[Dictionary] = _world.get_gravity_sources()
			for gs in sources_a:
				var sp: Vector3 = gs["pos"]
				var dist_a := _ship.global_position.distance_to(sp)
				var warn_r: float = float(gs.get("orbit_r", 260.0)) * 0.85
				var min_r: float = float(gs.get("min_r", 140.0))
				if dist_a < warn_r:
					in_hazard = true
					hazard_severity = maxf(hazard_severity, clampf((warn_r - dist_a) / maxf(warn_r - min_r, 1.0), 0.0, 1.0))
		_alert_panel.visible = in_hazard
		if in_hazard:
			var acc_col := Color(1.0, 0.45, 0.08, 1.0)
			if _world and _world.has_method("get_palette_accent_color"):
				acc_col = _world.get_palette_accent_color()
			if _alert_header_style:
				_alert_header_style.bg_color = Color(acc_col.r, acc_col.g, acc_col.b, 0.98)
			if _alert_sub_label:
				_alert_sub_label.add_theme_color_override("font_color", Color(acc_col.r, acc_col.g, acc_col.b, 0.98))
			if not _alert_was_active:
				_alert_time = 0.0
				_alert_blink_was_on = false
			else:
				_alert_time += delta * 1.8 # ~0.555 s period matched to ship general-alarm chime
			var blink_on := fmod(_alert_time, 1.0) < 0.65
			if blink_on and not _alert_blink_was_on:
				_play_ui_sfx("hazard_warn", -12.0)
			_alert_blink_was_on = blink_on
			_alert_panel.modulate = Color(1.0, 1.0, 1.0, 1.0 if blink_on else 0.0)
		else:
			_alert_time = 0.0
			_alert_blink_was_on = false
		_alert_was_active = in_hazard
	if _pause_menu:
		_pause_menu.visible = paused
		if paused:
			if _music_seek_dir != 0:
				_music_seek_hold += delta
				if _music_seek_hold >= MUSIC_SEEK_HOLD_THRESHOLD:
					_music_seek_scrubbed = true
					if _world and _world.has_method("seek_current_track"):
						_world.seek_current_track(float(_music_seek_dir) * MUSIC_SEEK_RATE * delta)
			if _music_lcd_lbl and _world and _world.has_method("get_current_track_label") and _world.has_method("get_current_track_time_label"):
				_music_lcd_lbl.text = "%s  %s" % [_world.get_current_track_label(), _world.get_current_track_time_label()]
			if _music_name_lbl and _world and _world.has_method("get_current_track_name"):
				_music_name_lbl.text = _world.get_current_track_name()
			if _music_play_btn and _world and _world.has_method("is_music_enabled"):
				_music_play_btn.text = "||" if _world.is_music_enabled() else ">"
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
				var rpt_on: bool = _world.is_repeat_track()
				_repeat_btn.text = "R"
				_repeat_btn.add_theme_color_override(
					"font_color",
					Color(0.35, 1.0, 0.72, 1.0) if rpt_on else Color(0.7, 0.85, 0.85, 0.35)
				)
	_was_paused = paused
