extends SceneTree
## The real main scene driven with gamepad buttons only, as on a handheld with no
## keyboard: A starts, Start pauses and resumes, Y restarts, Back leaves to the title and
## then quits, the prompts follow the device used last, and the bindings answer to a pad
## in any controller slot (the events here come from device 1, not 0).

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 1

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


func _initialize() -> void:
	_run.call_deferred()


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _forward_until(cond: Callable, max_seconds: float) -> void:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return
		_race.tick(DT)
		_hud.advance(DT)


func _run() -> void:
	await process_frame
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(3)
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_main.set("results_delay", 0.05)
	_check(_race != null and _hud != null and _audio != null and _player != null, "main did not build everything")
	if not _fails.is_empty():
		_finish()
		return
	_audio.wait_until_ready()

	# ---- keyboard first: keyboard prompts ---------------------------------------------------
	_key(KEY_F13)
	await _frames(2)
	_check(not _hud.pad_mode and _hud.overdrive_key == "E" and _hud.title_prompt.contains("ENTER"),
			"after a key press the prompts should be the keyboard ones (%s / %s)" % [_hud.overdrive_key, _hud.title_prompt])

	# ---- every driving action answers to a pad in slot 1 -----------------------------------
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.8)
	_check(Input.get_action_strength(&"accelerate") > 0.7, "RT does not accelerate (%.2f)" % Input.get_action_strength(&"accelerate"))
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_check(Input.get_action_strength(&"brake") > 0.9, "LT does not brake")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_axis(JOY_AXIS_LEFT_X, -0.6)
	_check(Input.get_axis(&"steer_left", &"steer_right") < -0.4, "left stick does not steer left (%.2f)" % Input.get_axis(&"steer_left", &"steer_right"))
	_axis(JOY_AXIS_LEFT_X, 0.9)
	_check(Input.get_axis(&"steer_left", &"steer_right") > 0.8, "left stick does not steer right")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	for pair: Array in [[JOY_BUTTON_X, &"overdrive"], [JOY_BUTTON_LEFT_SHOULDER, &"overdrive"],
			[JOY_BUTTON_B, &"brake"], [JOY_BUTTON_DPAD_LEFT, &"steer_left"], [JOY_BUTTON_DPAD_RIGHT, &"steer_right"]]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = pair[0] as JoyButton
		ev.pressed = true
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		_check(Input.is_action_pressed(pair[1] as StringName), "pad button %d does not press '%s'" % [pair[0], pair[1]])
		ev = ev.duplicate()
		ev.pressed = false
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	_check(_hud.pad_mode and _hud.overdrive_key == "X", "after pad input the prompts should be the gamepad ones")
	_check(_hud.title_prompt.contains("  A  ") and _hud.title_prompt.contains("BACK"), "title prompt on a pad: %s" % _hud.title_prompt)
	_check(_race.state == S.TITLE, "driving buttons on the title must not start the race (state %d)" % _race.state)

	# ---- A starts ------------------------------------------------------------------------------
	_pad(JOY_BUTTON_A)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN and not _hud.is_title_visible(), "A on the title did not start the countdown (state %d)" % _race.state)
	# in the race A is the hop / drift button and nothing else; gas is the trigger alone, RB is free
	for probe: Array in [[JOY_BUTTON_A, true], [JOY_BUTTON_RIGHT_SHOULDER, false]]:
		var ep := InputEventJoypadButton.new()
		ep.device = PAD
		ep.button_index = probe[0] as JoyButton
		ep.pressed = true
		Input.parse_input_event(ep)
		Input.flush_buffered_events()
		_check(Input.is_action_pressed(&"drift") == bool(probe[1]), "pad button %d: drift pressed should be %s" % [probe[0], probe[1]])
		_check(Input.get_action_strength(&"accelerate") == 0.0, "pad button %d accelerates: gas is on the trigger only" % probe[0])
		ep = ep.duplicate()
		ep.pressed = false
		Input.parse_input_event(ep)
		Input.flush_buffered_events()
	_check(_race.state == S.COUNTDOWN, "A or RB in the countdown changed the race state (%d)" % _race.state)
	_race.total_laps = 1
	_forward_until(func() -> bool: return _race.state == S.RACING, 8.0)
	_forward_until(func() -> bool: return _player.s > 60.0 and _player.lap >= 1, 20.0)

	# ---- Start pauses and resumes; Y restarts; Back leaves to the title ----------------------
	_pad(JOY_BUTTON_START)
	await _frames(2)
	_check(_race.paused and paused and _hud.is_pause_visible(), "Start did not pause")
	_check(_hud.pause_prompt.contains("START"), "pause prompt on a pad: %s" % _hud.pause_prompt)
	_pad(JOY_BUTTON_START)
	await _frames(2)
	_check(not _race.paused and not paused, "Start did not resume")
	_pad(JOY_BUTTON_START)
	await _frames(2)
	_pad(JOY_BUTTON_Y)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN and not _race.paused and not paused, "Y in the pause menu did not restart (state %d)" % _race.state)

	# ---- rumble: only for a human on a pad, in the race ---------------------------------------
	_race.total_laps = 1
	_forward_until(func() -> bool: return _race.state == S.RACING, 8.0)
	Input.stop_joy_vibration(PAD)
	_main.call(&"_on_player_overdrive")
	_check(Input.get_joy_vibration_strength(PAD) == Vector2.ZERO, "rumble fired while the kart was on autopilot")
	_race.player_autopilot = false
	_main.call(&"_on_player_overdrive")
	print("  rumble strength after an Overdrive start: ", Input.get_joy_vibration_strength(PAD))
	_check(Input.get_joy_vibration_strength(PAD) != Vector2.ZERO, "no rumble for a human on a pad")
	_race.player_autopilot = true
	Input.stop_joy_vibration(PAD)

	# ---- results: an early A is the throttle, not "race again" -------------------------------
	_forward_until(func() -> bool: return _player.finished, 150.0)
	_check(_player.finished and _race.state == S.FINISHED, "the autopilot did not finish 1 lap")
	for _i in 60:
		if _hud.is_results_visible():
			break
		await process_frame
	_check(_hud.is_results_visible(), "the results card never came up")
	_check(_hud.results_prompt.contains("  A  "), "results prompt on a pad: %s" % _hud.results_prompt)
	_pad(JOY_BUTTON_A)
	await _frames(2)
	_check(_race.state == S.FINISHED and _hud.is_results_visible(), "A in the first moment of the results restarted the race")
	await create_timer(0.95).timeout
	_pad(JOY_BUTTON_A)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN and not _hud.is_results_visible(), "A on the results did not race again (state %d)" % _race.state)

	# ---- Back: pause menu -> title; the same press cannot also quit; a later one does ----------
	_pad(JOY_BUTTON_START)
	await _frames(2)
	_pad(JOY_BUTTON_BACK)
	await _frames(2)
	_check(_race.state == S.TITLE and not _race.paused and _hud.is_title_visible(), "Back in the pause menu did not return to the title")
	_pad(JOY_BUTTON_BACK)
	_check(not bool(_main.get("_quitting")), "a second Back straight after leaving the pause menu quit the game")
	await create_timer(0.75).timeout
	_pad(JOY_BUTTON_BACK)
	_check(bool(_main.get("_quitting")), "Back on the title did not quit the game")
	_report()


func _report() -> void:
	if _fails.is_empty():
		print("TEST race_gamepad: PASS")
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_gamepad: FAIL %d checks" % _fails.size())


func _finish() -> void:
	_report()
	quit(0 if _fails.is_empty() else 1)
