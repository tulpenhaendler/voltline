extends SceneTree
## Menu fuzz on the real main scene. A seeded random walk of every bound key, every
## pad button (bound or not), stick and trigger movements, held buttons and jumps in
## time, in every state of the game. After every step:
##   - the tree is paused exactly when the race is, and exactly then the pause card is up
##   - the title card is up exactly in TITLE; the results card only in FINISHED
##   - the game has not quit (events that legitimately quit - Esc / Q / Back on the title -
##     are counted and not sent; Back or Q inside the 0.6 s guard IS sent and must not quit)
##   - every (re)start hands out a clean race: grid, locked, meter empty, 23 batteries
##   - the settings menu (X or O on the title and in the pause menu) is up exactly while
##     the game says it is open, only ever over the title or a paused race, and while it
##     is open no event changes the race's state, pauses or resumes it, or starts a race
##     (the walk goes in and out of it, and through its rows, like everything else)
## and every `probe` steps the pad-only way out is walked: (B / Back / Start closes the
## settings ->) (Start ->) Back must reach the title from wherever the walk is, and A must
## start a race from there.
##
##   godot --headless --path . --script res://tests/test_race_menu_fuzz.gd -- seed=8 steps=4000

const DT := 1.0 / 120.0
const S := RaceManager.State
const KEYS: Array[Key] = [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_P, KEY_BACKSPACE, KEY_Q, KEY_M, KEY_F, KEY_R, KEY_W, KEY_S, KEY_A,
		KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_SHIFT, KEY_E, KEY_TAB, KEY_F1, KEY_O]
const BUTTONS: Array[JoyButton] = [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_BACK, JOY_BUTTON_START,
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP,
		JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_GUIDE]
const AXES: Array[JoyAxis] = [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _rng := RandomNumberGenerator.new()
var _trace: Array[String] = []
var _held_keys: Dictionary = {}
var _held_buttons: Dictionary = {}
var _step: int = 0
var _starts: int = 0
var _legit_quits: int = 0
var _guarded_backs: int = 0
var _settings_opened: int = 0
var _settings_steps: int = 0         # events sent while the settings were open
var _settings_changes: int = 0       # values those events changed
var _was_open: bool = false
var _seen: Dictionary = {}
var _args: Dictionary = {}


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 25:
		_fails.append("step %d: %s   | last events: %s" % [_step, msg, " ; ".join(_trace.slice(maxi(_trace.size() - 14, 0)))])


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	_run.call_deferred()


func _note(text: String) -> void:
	_trace.append(text)
	if _trace.size() > 200:
		_trace = _trace.slice(100)


func _send_key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	if code == KEY_SHIFT:
		ev.location = KEY_LOCATION_LEFT if _rng.randf() < 0.5 else KEY_LOCATION_RIGHT
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _send_button(button: JoyButton, pressed: bool, device: int) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = button
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _send_axis(axis: JoyAxis, value: float, device: int) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _on_title() -> bool:
	return _race.state == S.TITLE and not _race.paused


func _settings_open() -> bool:
	return bool(_main.get("settings_open"))


# Seconds since the settings menu was closed onto the card that is up now (large when
# it was not): for 0.6 s after that nothing quits, leaves or restarts.
func _since_settings() -> float:
	return float(_main.get("_uptime")) - float(_main.get("_settings_closed_at"))


# Would this press close the game, by design? Never while the settings are open (Esc
# and Back close them), and not in the first moment after they closed (a press inside
# 0.45 s IS sent and must not quit).
func _would_quit_key(code: Key) -> bool:
	if not _on_title() or _settings_open():
		return false
	if code == KEY_ESCAPE:
		return _since_settings() > 0.45
	if code == KEY_Q:
		return float(_main.get("_uptime")) - float(_main.get("_title_at")) > 0.45 and _since_settings() > 0.45
	return false


func _would_quit_button(button: JoyButton) -> bool:
	if not _on_title() or _settings_open() or button != JOY_BUTTON_BACK:
		return false
	return float(_main.get("_uptime")) - float(_main.get("_title_at")) > 0.45 and _since_settings() > 0.45


func _advance(seconds: float) -> void:
	var n := int(seconds * 120.0)
	for i in n:
		_race.tick(DT)
		_hud.advance(DT)
		if i % 12 == 11:
			_main.call(&"_process", 0.1)
	_main.call(&"_process", 0.02)


func _invariants(where: String) -> void:
	_seen["%d%s%s" % [_race.state, "P" if _race.paused else "", "R" if _hud.is_results_visible() else ""]] = true
	_check(not bool(_main.get("_quitting")), "%s: the game is quitting (state %d, paused %s)" % [where, _race.state, _race.paused])
	_check(paused == _race.paused, "%s: tree paused %s but race.paused %s (state %d)" % [where, paused, _race.paused, _race.state])
	_check(_hud.is_pause_visible() == paused, "%s: pause card %s while tree paused %s (state %d)" % [where, _hud.is_pause_visible(), paused, _race.state])
	_check(_hud.is_title_visible() == (_race.state == S.TITLE), "%s: title card %s in state %d" % [where, _hud.is_title_visible(), _race.state])
	if _hud.is_results_visible():
		_check(_race.state == S.FINISHED and _player.finished, "%s: results card up in state %d (player finished %s)" % [where, _race.state, _player.finished])
	if _race.state == S.TITLE:
		_check(not paused, "%s: paused on the title" % where)
	_check(_player.pos.is_finite() and _player.vel.is_finite(), "%s: player state not finite" % where)
	# the settings menu: its card is up exactly while it is open, and only over the title or a paused race
	var open := _settings_open()
	_check(_hud.is_settings_visible() == open, "%s: settings card %s while the menu is %s" % [where, _hud.is_settings_visible(), "open" if open else "closed"])
	if open:
		_check(_race.paused or _race.state == S.TITLE, "%s: the settings are open in a running race (state %d)" % [where, _race.state])
		if not _was_open:
			_settings_opened += 1
	_was_open = open


func _on_state(st: int) -> void:
	if st != S.COUNTDOWN:
		return
	_starts += 1
	var ok := _race.field.available_count() == _race.field.items.size() and absf(_race.countdown - 4.2) < 1.0e-6 and _race.clock == 0.0
	for k: Kart in _race.karts:
		ok = ok and k.control_locked and not k.finished and k.overdrive_charge == 0.0 and not k.overdrive_active and k.progress < 0.0 \
				and k.speed == 0.0 and k.lap == 0 and k.lap_times.is_empty() and not k.respawning and k.grounded and k.drift_dir == 0 \
				and k.boost_time == 0.0 and k.boost_factor == 1.0
	_check(ok, "a (re)start did not hand out a clean race (batteries %d, countdown %.2f, clock %.2f, player charge %.2f progress %.1f finished %s boost %.2f)" % [
			_race.field.available_count(), _race.countdown, _race.clock, _player.overdrive_charge, _player.progress, _player.finished, _player.boost_factor])
	_check(not _race.paused and not paused, "a (re)start left the game paused")


func _release_all() -> void:
	for code: Key in _held_keys.keys():
		_send_key(code, false)
	for key: int in _held_buttons.keys():
		_send_button((key % 100) as JoyButton, false, key / 100)
	_held_keys.clear()
	_held_buttons.clear()
	for dev in 2:
		for axis in AXES:
			_send_axis(axis, 0.0, dev)


# The pad-only way out, from anywhere: (B / Back / Start closes the settings ->)
# (Start ->) Back -> title; then A -> countdown.
func _probe() -> void:
	_release_all()
	_note("PROBE")
	var dev := _rng.randi() % 2
	if _settings_open():
		var state_before := _race.state
		var paused_before := _race.paused
		var closer: JoyButton = [JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START][_rng.randi() % 3]
		_send_button(closer, true, dev)
		_send_button(closer, false, dev)
		_check(not _settings_open() and not _hud.is_settings_visible(), "probe: pad button %d did not close the settings" % closer)
		_check(_race.state == state_before and _race.paused == paused_before and not bool(_main.get("_quitting")),
				"probe: closing the settings did not return to where they were opened (state %d -> %d, paused %s -> %s)" % [state_before, _race.state, paused_before, _race.paused])
		_invariants("probe/settings closed")
	if _since_settings() <= 0.6:
		_main.call(&"_process", 0.7)     # the moment after the settings in which Back does nothing
	if _race.state == S.TITLE:
		pass
	elif _race.paused or _hud.is_results_visible():
		_send_button(JOY_BUTTON_BACK, true, dev)
		_send_button(JOY_BUTTON_BACK, false, dev)
	else:
		_send_button(JOY_BUTTON_START, true, dev)
		_send_button(JOY_BUTTON_START, false, dev)
		_check(_race.paused and paused and _hud.is_pause_visible(), "probe: Start did not pause from state %d (results up: %s)" % [_race.state, _hud.is_results_visible()])
		_send_button(JOY_BUTTON_BACK, true, dev)
		_send_button(JOY_BUTTON_BACK, false, dev)
	_check(_race.state == S.TITLE and not _race.paused and not paused and _hud.is_title_visible(),
			"probe: the pad could not get back to the title (state %d, paused %s)" % [_race.state, _race.paused])
	_invariants("probe/title")
	if _rng.randf() < 0.7 and _race.state == S.TITLE:
		var b := JOY_BUTTON_A if _rng.randf() < 0.5 else JOY_BUTTON_START
		_send_button(b, true, dev)
		_send_button(b, false, dev)
		_check(_race.state == S.COUNTDOWN and not _hud.is_title_visible(), "probe: %s on the title did not start a race (state %d)" % ["A" if b == JOY_BUTTON_A else "Start", _race.state])
		_invariants("probe/start")


func _run() -> void:
	await process_frame
	# seed 8: of the first fifteen, the walk whose 500 steps reach the results card and
	# spend the most events in the settings menu (seed 1 did both before the menu existed)
	var seed_value := int(_args.get("seed", 8))
	var steps := int(_args.get("steps", 500))
	var probe_every := int(_args.get("probe", 45))
	_rng.seed = seed_value
	OS.set_environment("VOLTLINE_AUTOPILOT", "")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	for _i in 3:
		await process_frame
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_audio.wait_until_ready()
	_race.state_changed.connect(_on_state)
	(_main.get("settings") as GameSettings).changed.connect(func(_key: StringName) -> void:
		if _settings_open():
			_settings_changes += 1)
	_race.total_laps = 1
	_invariants("boot")

	for i in steps:
		_step = i
		if bool(_main.get("_quitting")):
			break
		# some races run on the autopilot (so they finish), some on the pad nonsense
		if _rng.randf() < 0.03:
			var auto := _rng.randf() < 0.6
			OS.set_environment("VOLTLINE_AUTOPILOT", "1" if auto else "")
			_race.player_autopilot = auto
			_main.set("results_delay", 0.05 if _rng.randf() < 0.5 else 2.8)
			_note("autopilot=%s" % auto)
		# what must hold still while the settings menu has the input
		var in_settings := _settings_open()
		var state_before := _race.state
		var paused_before := _race.paused
		var starts_before := _starts
		var roll := _rng.randf()
		if roll < 0.30:
			var code: Key = KEYS[_rng.randi() % KEYS.size()]
			if _would_quit_key(code):
				_legit_quits += 1
			else:
				if (code == KEY_Q) and _on_title():
					_guarded_backs += 1
				_note("key %s" % OS.get_keycode_string(code))
				_send_key(code, true)
				if _rng.randf() < 0.85:
					_send_key(code, false)
				else:
					_held_keys[code] = true
		elif roll < 0.68:
			var button: JoyButton = BUTTONS[_rng.randi() % BUTTONS.size()]
			# the buttons that matter get most of the presses
			if _rng.randf() < 0.55:
				button = [JOY_BUTTON_A, JOY_BUTTON_START, JOY_BUTTON_BACK, JOY_BUTTON_Y, JOY_BUTTON_BACK, JOY_BUTTON_START, JOY_BUTTON_X,
						JOY_BUTTON_X][_rng.randi() % 8]
			var dev := _rng.randi() % 2
			if _would_quit_button(button):
				_legit_quits += 1
			else:
				if button == JOY_BUTTON_BACK and _on_title():
					_guarded_backs += 1
				_note("pad%d %d" % [dev, button])
				_send_button(button, true, dev)
				if _rng.randf() < 0.85:
					_send_button(button, false, dev)
				else:
					_held_buttons[dev * 100 + int(button)] = true
		elif roll < 0.76:
			var axis: JoyAxis = AXES[_rng.randi() % AXES.size()]
			var val := [-1.0, 0.0, 1.0, _rng.randf_range(-1.0, 1.0)][_rng.randi() % 4] as float
			_note("axis %d=%.2f" % [axis, val])
			_send_axis(axis, val, _rng.randi() % 2)
		elif roll < 0.80:
			_note("release all")
			_release_all()
		elif roll < 0.93:
			var secs := _rng.randf_range(0.02, 3.0)
			if _rng.randf() < 0.12:
				secs = _rng.randf_range(15.0, 70.0)
			_note("t+%.1f" % secs)
			_advance(secs)
		else:
			_note("frames")
			await process_frame
			await process_frame
		if in_settings:
			_settings_steps += 1
			_check(_race.state == state_before and _race.paused == paused_before and paused == paused_before and _starts == starts_before,
					"an event with the settings open changed the game: state %d -> %d, paused %s -> %s, race starts %d -> %d" % [
					state_before, _race.state, paused_before, _race.paused, starts_before, _starts])
		_invariants("after event")
		if i % probe_every == probe_every - 1:
			_probe()
			await process_frame

	_release_all()
	var quitting := bool(_main.get("_quitting"))
	print("menu fuzz: seed %d, %d steps, %d race starts, %d quit presses withheld (legitimate), %d Back/Q presses inside the title guard; states seen %s" % [
			seed_value, _step + 1, _starts, _legit_quits, _guarded_backs, str(_seen.keys())])
	print("menu fuzz: the settings menu was entered %d times; %d events went to it and changed %d values" % [_settings_opened, _settings_steps, _settings_changes])
	if steps >= 300:
		_check(_settings_opened >= 3, "the walk hardly went into the settings menu (%d times)" % _settings_opened)
	for m in _fails:
		print("  FAIL: ", m)
	if _fails.is_empty():
		print("TEST race_menu_fuzz: PASS")
	else:
		print("TEST race_menu_fuzz: FAIL %d checks" % _fails.size())
	if quitting:
		return                           # the game is closing by itself
	await _audio.shutdown()
	_main.queue_free()
	await process_frame
	await process_frame
	quit(0 if _fails.is_empty() else 1)
