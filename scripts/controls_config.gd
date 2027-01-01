class_name ControlsConfig
extends RefCounted
## Persistent per-device input remapping saved to user://controls.cfg.
## Supports independent profiles for KEYBOARD, GAMEPAD (known Xbox/PS/generic pads),
## and HOTAS (raw/flight-stick devices like Thrustmaster).

const SAVE_PATH := "user://controls.cfg"
const PROFILES := ["keyboard", "gamepad", "hotas"]

const ACTIONS := [
	{"id": "move_forward", "label": "THRUST FWD"},
	{"id": "move_back", "label": "THRUST BACK"},
	{"id": "move_left", "label": "STRAFE LEFT"},
	{"id": "move_right", "label": "STRAFE RIGHT"},
	{"id": "move_up", "label": "CLIMB UP"},
	{"id": "move_down", "label": "DESCEND DOWN"},
	{"id": "pitch_up", "label": "PITCH UP"},
	{"id": "pitch_down", "label": "PITCH DOWN"},
	{"id": "turn_left", "label": "YAW LEFT"},
	{"id": "turn_right", "label": "YAW RIGHT"},
	{"id": "roll_left", "label": "ROLL LEFT"},
	{"id": "roll_right", "label": "ROLL RIGHT"},
	{"id": "boost", "label": "BOOST"},
	{"id": "brake", "label": "BRAKE"},
	{"id": "jump", "label": "HYPERSPACE"},
	{"id": "star_map", "label": "STAR MAP"},
	{"id": "pause", "label": "PAUSE"},
]

const TFLIGHT_HOTAS_ONE_SDL := (
	"0300a0394f0400008db6000000000000,Thrustmaster T.Flight Hotas One,"
	+"platform:Windows,"
	+"a:b0,b:b1,x:b2,y:b3,"
	+"leftshoulder:b4,rightshoulder:b5,back:b6,start:b11,"
	+"leftstick:b8,rightstick:b9,guide:b10,"
	+"dpup:h0.1,dpright:h0.2,dpdown:h0.4,dpleft:h0.8,"
	+"leftx:a0,lefty:a1,rightx:a5,righty:a2,"
)

static var _joy_mappings_registered := false

static func register_hotas_mappings() -> void:
	if _joy_mappings_registered:
		return
	_joy_mappings_registered = true
	Input.add_joy_mapping(TFLIGHT_HOTAS_ONE_SDL, true)

# Gold-standard 6DOF space-sim Thrustmaster T.Flight Hotas One profile
# (uses the SDL-mapped slots above so physical hamburger b11 -> START (6)
#  never collides with POV Hat Up h0.1 -> DPAD_UP (11)!):
#   Stick = rotation (Pitch Y / Yaw X / Roll Twist)
#   Throttle = forward/back thrust
#   Hat = translation (Heave Up/Down + Strafe Left/Right)
const DEFAULT_HOTAS := {
	"move_forward": {"t": "a", "axis": JOY_AXIS_RIGHT_Y, "dir": - 1.0},
	"move_back": {"t": "a", "axis": JOY_AXIS_RIGHT_Y, "dir": 1.0},
	"move_left": {"t": "b", "btn": JOY_BUTTON_DPAD_LEFT},
	"move_right": {"t": "b", "btn": JOY_BUTTON_DPAD_RIGHT},
	"move_up": {"t": "b", "btn": JOY_BUTTON_DPAD_UP},
	"move_down": {"t": "b", "btn": JOY_BUTTON_DPAD_DOWN},
	"pitch_up": {"t": "a", "axis": JOY_AXIS_LEFT_Y, "dir": 1.0},
	"pitch_down": {"t": "a", "axis": JOY_AXIS_LEFT_Y, "dir": - 1.0},
	"turn_left": {"t": "a", "axis": JOY_AXIS_LEFT_X, "dir": - 1.0},
	"turn_right": {"t": "a", "axis": JOY_AXIS_LEFT_X, "dir": 1.0},
	"roll_left": {"t": "a", "axis": JOY_AXIS_RIGHT_X, "dir": - 1.0},
	"roll_right": {"t": "a", "axis": JOY_AXIS_RIGHT_X, "dir": 1.0},
	"boost": {"t": "b", "btn": JOY_BUTTON_A},
	"brake": {"t": "b", "btn": JOY_BUTTON_Y},
	"jump": {"t": "b", "btn": JOY_BUTTON_B},
	"star_map": {"t": "b", "btn": JOY_BUTTON_BACK},
	"pause": {"t": "b", "btn": JOY_BUTTON_START},
}

const DEFAULT_GAMEPAD := {
	"move_forward": {"t": "a", "axis": JOY_AXIS_LEFT_Y, "dir": - 1.0},
	"move_back": {"t": "a", "axis": JOY_AXIS_LEFT_Y, "dir": 1.0},
	"move_left": {"t": "a", "axis": JOY_AXIS_LEFT_X, "dir": - 1.0},
	"move_right": {"t": "a", "axis": JOY_AXIS_LEFT_X, "dir": 1.0},
	"move_up": {"t": "b", "btn": JOY_BUTTON_Y},
	"move_down": {"t": "b", "btn": JOY_BUTTON_B},
	"pitch_up": {"t": "a", "axis": JOY_AXIS_RIGHT_Y, "dir": - 1.0},
	"pitch_down": {"t": "a", "axis": JOY_AXIS_RIGHT_Y, "dir": 1.0},
	"turn_left": {"t": "a", "axis": JOY_AXIS_RIGHT_X, "dir": - 1.0},
	"turn_right": {"t": "a", "axis": JOY_AXIS_RIGHT_X, "dir": 1.0},
	"roll_left": {"t": "b", "btn": JOY_BUTTON_LEFT_SHOULDER},
	"roll_right": {"t": "b", "btn": JOY_BUTTON_RIGHT_SHOULDER},
	"boost": {"t": "a", "axis": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0},
	"brake": {"t": "a", "axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0},
	"jump": {"t": "b", "btn": JOY_BUTTON_LEFT_STICK},
	"star_map": {"t": "b", "btn": JOY_BUTTON_BACK},
	"pause": {"t": "b", "btn": JOY_BUTTON_START},
}

const DEFAULT_KEYBOARD := {
	"move_forward": {"t": "k", "code": KEY_W},
	"move_back": {"t": "k", "code": KEY_S},
	"move_left": {"t": "k", "code": KEY_A},
	"move_right": {"t": "k", "code": KEY_D},
	"move_up": {"t": "k", "code": KEY_E},
	"move_down": {"t": "k", "code": KEY_Q},
	"pitch_up": {"t": "k", "code": KEY_UP},
	"pitch_down": {"t": "k", "code": KEY_DOWN},
	"turn_left": {"t": "k", "code": KEY_LEFT},
	"turn_right": {"t": "k", "code": KEY_RIGHT},
	"roll_left": {"t": "k", "code": KEY_Z},
	"roll_right": {"t": "k", "code": KEY_C},
	"boost": {"t": "k", "code": KEY_SPACE},
	"brake": {"t": "k", "code": KEY_SHIFT},
	"jump": {"t": "k", "code": KEY_V},
	"star_map": {"t": "k", "code": KEY_TAB},
	"pause": {"t": "k", "code": KEY_P},
}


static func get_active_joy_profile() -> String:
	for id in Input.get_connected_joypads():
		if not Input.is_joy_known(id):
			return "hotas"
	return "gamepad"


static func get_profile_for_device(dev_id: int) -> String:
	var jname := Input.get_joy_name(dev_id).to_lower()
	if "hotas" in jname or "flight" in jname or "joystick" in jname:
		return "hotas"
	return "gamepad" if Input.is_joy_known(dev_id) else "hotas"


static func _make_event(entry: Dictionary, dev_id: int = -1, force_device: bool = false) -> InputEvent:
	match String(entry.get("t", "")):
		"k":
			var ke := InputEventKey.new()
			ke.physical_keycode = int(entry.get("code", 0)) as Key
			return ke
		"b":
			var be := InputEventJoypadButton.new()
			be.device = dev_id if force_device else int(entry.get("dev", dev_id))
			be.button_index = int(entry.get("btn", 0)) as JoyButton
			return be
		"a":
			var ae := InputEventJoypadMotion.new()
			ae.device = dev_id if force_device else int(entry.get("dev", dev_id))
			ae.axis = int(entry.get("axis", 0)) as JoyAxis
			ae.axis_value = float(entry.get("dir", 1.0))
			return ae
	return null


static func _serialize_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		return {"t": "k", "code": int(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)}
	if ev is InputEventJoypadButton:
		var b := ev as InputEventJoypadButton
		return {"t": "b", "dev": b.device, "btn": int(b.button_index)}
	if ev is InputEventJoypadMotion:
		var m := ev as InputEventJoypadMotion
		return {"t": "a", "dev": m.device, "axis": int(m.axis), "dir": m.axis_value}
	return {}


static func format_event(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return OS.get_keycode_string(code).to_upper()
	if ev is InputEventJoypadButton:
		var b := ev as InputEventJoypadButton
		return "BTN %d" % b.button_index
	if ev is InputEventJoypadMotion:
		var m := ev as InputEventJoypadMotion
		return "AX %d%s" % [m.axis, "+" if m.axis_value > 0.0 else "-"]
	return "?"


static func format_entry(entry: Dictionary) -> String:
	var ev := _make_event(entry)
	return format_event(ev) if ev else "---"


static func get_profile_entry(profile: String, action: StringName) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK and cfg.has_section_key(profile, String(action)):
		var saved: Variant = cfg.get_value(profile, String(action))
		if saved is Dictionary:
			return saved
	match profile:
		"hotas": return DEFAULT_HOTAS.get(String(action), {})
		"gamepad": return DEFAULT_GAMEPAD.get(String(action), {})
		_: return DEFAULT_KEYBOARD.get(String(action), {})


static func format_action_for_profile(profile: String, action: StringName) -> String:
	return format_entry(get_profile_entry(profile, action))


static func save_profile_binding(profile: String, action: StringName, ev: InputEvent) -> void:
	var entry := _serialize_event(ev)
	if entry.is_empty():
		return
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH) # OK if missing
	cfg.set_value(profile, String(action), entry)
	cfg.save(SAVE_PATH)
	apply_active_profiles()


static func apply_active_profiles() -> void:
	register_hotas_mappings()
	var pads := Input.get_connected_joypads()
	for item in ACTIONS:
		var act := StringName(item["id"])
		if not InputMap.has_action(act):
			InputMap.add_action(act, 0.15)
		InputMap.action_erase_events(act)

		var k_entry := get_profile_entry("keyboard", act)
		var k_ev := _make_event(k_entry)
		if k_ev:
			InputMap.action_add_event(act, k_ev)

		if pads.is_empty():
			# Fallback for when a pad connects later before joy_connection_changed fires
			var gp_entry := get_profile_entry("gamepad", act)
			var gp_ev := _make_event(gp_entry, -1, true)
			if gp_ev:
				InputMap.action_add_event(act, gp_ev)
		else:
			# Apply each connected device's OWN profile strictly to that device ID
			# so a plugged-in HOTAS never clobbers a gamepad (and vice versa)!
			for dev_id in pads:
				var prof := get_profile_for_device(dev_id)
				var j_entry := get_profile_entry(prof, act)
				var j_ev := _make_event(j_entry, dev_id, true)
				if j_ev:
					InputMap.action_add_event(act, j_ev)


static func load_all() -> void:
	apply_active_profiles()


static func reset_profile_to_defaults(profile: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK and cfg.has_section(profile):
		cfg.erase_section(profile)
		cfg.save(SAVE_PATH)
	apply_active_profiles()
