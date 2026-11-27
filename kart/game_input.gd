class_name GameInput
extends RefCounted
## Registers the game's input actions in code (DESIGN.md section 6), so nothing has to
## be set up in project.godot. Safe to call any number of times.

const ACTIONS: Array[StringName] = [&"accelerate", &"brake", &"steer_left", &"steer_right", &"drift",
		&"overdrive", &"respawn", &"pause", &"mute", &"fullscreen"]


static func ensure_actions() -> void:
	_action(&"accelerate", [KEY_W, KEY_UP], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]])    # pad: the trigger alone, so part throttle is always there
	_action(&"brake", [KEY_S, KEY_DOWN], [JOY_BUTTON_B], [[JOY_AXIS_TRIGGER_LEFT, 1.0]])
	_action(&"steer_left", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_action(&"steer_right", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	_action(&"drift", [KEY_SPACE, KEY_SHIFT], [JOY_BUTTON_A], [])
	_action(&"overdrive", [KEY_E], [JOY_BUTTON_X, JOY_BUTTON_LEFT_SHOULDER], [])
	_action(&"respawn", [KEY_R], [JOY_BUTTON_BACK], [])
	_action(&"pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], [])
	_action(&"mute", [KEY_M], [], [])
	_action(&"fullscreen", [KEY_F], [], [])
	# Left Shift drifts, Right Shift fires Overdrive: told apart by key location
	_shift(&"drift", KEY_LOCATION_LEFT)
	_shift(&"overdrive", KEY_LOCATION_RIGHT)


# An action that already exists (project.godot, or an earlier call) is left alone.
static func _action(action: StringName, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.25)
	for key: int in keys:
		if key == KEY_SHIFT:
			continue                      # added by _shift() with a location
		var ev := InputEventKey.new()
		ev.physical_keycode = key as Key
		InputMap.action_add_event(action, ev)
	for button: int in buttons:
		var eb := InputEventJoypadButton.new()
		eb.device = -1                # any controller slot: a handheld's pad is not always device 0
		eb.button_index = button as JoyButton
		InputMap.action_add_event(action, eb)
	for axis: Array in axes:
		var ea := InputEventJoypadMotion.new()
		ea.device = -1
		ea.axis = int(axis[0]) as JoyAxis
		ea.axis_value = float(axis[1])
		InputMap.action_add_event(action, ea)


static func _shift(action: StringName, location: KeyLocation) -> void:
	for existing: InputEvent in InputMap.action_get_events(action):
		if existing is InputEventKey and (existing as InputEventKey).physical_keycode == KEY_SHIFT:
			return
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_SHIFT
	ev.location = location
	InputMap.action_add_event(action, ev)
