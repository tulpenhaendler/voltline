extends SceneTree
## The real main scene as a handheld sees it: a gamepad and nothing else. What the
## review of the gamepad pass found, each as a check on the game itself:
##   - a pad the system only reports after start-up takes the prompts over (unless a key
##     has been pressed); when it goes away they fall back to the keyboard
##   - every prompt names a pad button: start, pause, results, Overdrive, drift, respawn
##   - the left stick steers at once (keys and the D-pad still wind the wheel on)
##   - losing the focus pauses a race; the title and the results card are left alone
##   - a restart replays exactly, keeps its drivers (no re-analysis of the track), and
##     starts with a clean banner line
##   - the first bend of lap 1 names the drift button; OVERDRIVE READY goes when it is used
##   - driving back up the lap raises the WRONG WAY notice, the respawn button clears it
##   - lap times add up to the finish time

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 2

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _track: TrackPath
var _banners: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 40:
		_fails.append(msg)
		print("  FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _button(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _tap(button: JoyButton) -> void:
	_button(button, true)
	_button(button, false)


func _axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


# One tick of everything the game does per frame that the checks look at.
func _step() -> void:
	_race.tick(DT)
	_hud.advance(DT)
	_main.call(&"_watch_wrong_way", DT)
	if not _hud.banner.is_empty() and (_banners.is_empty() or _banners[_banners.size() - 1] != _hud.banner):
		_banners.append(_hud.banner)


func _ff(seconds: float) -> void:
	for _i in int(seconds * 120.0):
		_step()


func _until(cond: Callable, max_seconds: float) -> bool:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return true
		_step()
	return cond.call()


func _run() -> void:
	await process_frame
	OS.set_environment("VOLTLINE_AUTOPILOT", "")
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(3)
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_track = (_main.get("level") as Level).track
	_audio.wait_until_ready()
	_main.set("results_delay", 0.05)
	_race.auto_tick = false          # this test steps the race itself; frames it waits for must not

	await _test_late_pad()
	await _test_prompts()
	await _test_focus()
	await _test_stick()
	await _test_restart()
	await _test_banners()
	await _test_wrong_way()
	await _test_lap_clock()

	await _audio.shutdown()
	_main.queue_free()
	await _frames(2)
	if _fails.is_empty():
		print("TEST race_handheld: PASS")
		quit(0)
	else:
		print("TEST race_handheld: FAIL %d checks" % _fails.size())
		quit(1)


# A pad that turns up after main._ready() has looked for one.
func _test_late_pad() -> void:
	_check(not _hud.pad_mode and _hud.title_prompt.contains("ENTER"), "no pad and no input yet: keyboard prompts expected (%s)" % _hud.title_prompt)
	Input.joy_connection_changed.emit(PAD, true)
	await _frames(2)
	print("   a pad reported after start-up: pad_mode %s, title prompt '%s'" % [_hud.pad_mode, _hud.title_prompt])
	_check(_hud.pad_mode and _hud.title_prompt.contains("  A  "), "a pad that connects after start-up leaves the keyboard prompts up (%s)" % _hud.title_prompt)
	_check(_race.state == S.TITLE, "a pad connecting started the race")
	# it goes away again: back to the keyboard
	Input.joy_connection_changed.emit(PAD, false)
	await _frames(2)
	_check(not _hud.pad_mode, "the only pad disconnected and the prompts still show pad buttons")
	# once a key has been pressed, a pad that connects does not take the prompts over...
	_key(KEY_F13)
	Input.joy_connection_changed.emit(PAD, true)
	await _frames(2)
	_check(not _hud.pad_mode, "a pad connecting took the prompts away from a keyboard player")
	# ...until it is used
	_axis(JOY_AXIS_LEFT_X, 0.9)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _frames(2)
	_check(_hud.pad_mode, "moving the stick did not switch the prompts to the pad")


# Every prompt on screen names a pad button (and a key again after a key press).
func _test_prompts() -> void:
	_check(_hud.drift_key == "A" and _hud.overdrive_key == "X" and _hud.respawn_key == "BACK",
			"pad mode: drift / Overdrive / respawn prompts are %s / %s / %s" % [_hud.drift_key, _hud.overdrive_key, _hud.respawn_key])
	for text: String in [_hud.title_prompt, _hud.results_prompt, _hud.pause_prompt]:
		for word: String in ["ENTER", "ESC", "SPACE", "BACKSPACE"]:
			_check(not text.contains(word), "pad mode: a prompt still names a key: '%s'" % text)
	_key(KEY_F13)
	await _frames(2)
	_check(_hud.drift_key == "SPACE" and _hud.overdrive_key == "E" and _hud.respawn_key == "R",
			"keyboard mode: drift / Overdrive / respawn prompts are %s / %s / %s" % [_hud.drift_key, _hud.overdrive_key, _hud.respawn_key])
	_tap(JOY_BUTTON_DPAD_LEFT)
	await _frames(2)
	_check(_hud.pad_mode and _hud.drift_key == "A", "a pad button did not bring the pad prompts back")


# Losing the focus pauses a race, and only a race.
func _test_focus() -> void:
	_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not _race.paused and not paused, "losing the focus on the title paused the game")
	_tap(JOY_BUTTON_A)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN, "A did not start the race")
	_ff(1.0)
	_main.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_check(_race.paused and paused and _hud.is_pause_visible(), "losing the focus in the countdown did not pause")
	var left := _race.countdown
	for _i in 60:
		_race.tick(DT)
	_check(_race.countdown == left, "the countdown ran on while paused")
	_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(_race.paused, "getting the focus back resumed by itself (the player may not be ready)")
	_tap(JOY_BUTTON_START)
	_check(not _race.paused and not paused, "Start did not resume after a focus pause")
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_ff(1.0)
	_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(_race.paused and paused, "losing the focus in the race did not pause")
	var s_then := _player.s
	for _i in 120:
		_race.tick(DT)
	_check(_player.s == s_then, "the kart moved while the game was out of focus")
	_tap(JOY_BUTTON_START)
	# an automated run (autopilot) is never paused: its window may not have the focus at all
	_race.player_autopilot = true
	_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not _race.paused, "losing the focus paused an autopilot run")
	_race.player_autopilot = false


# The stick is a position: the steering follows it at once. Keys and the D-pad wind on.
func _test_stick() -> void:
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ff(2.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	var n_full := 0
	while n_full < 100 and _player.in_steer < 0.999:
		_step()
		n_full += 1
	_axis(JOY_AXIS_LEFT_X, -1.0)
	var n_flip := 0
	while n_flip < 100 and _player.in_steer > -0.999:
		_step()
		n_flip += 1
	_axis(JOY_AXIS_LEFT_X, 0.0)
	var n_centre := 0
	while n_centre < 100 and absf(_player.in_steer) > 0.001:
		_step()
		n_centre += 1
	_axis(JOY_AXIS_LEFT_X, 0.5)
	_ff(0.1)
	var half := _player.in_steer
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_ff(0.1)
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	var n_dpad := 0
	while n_dpad < 100 and _player.in_steer < 0.999:
		_step()
		n_dpad += 1
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	_ff(0.3)
	print("   stick to full lock in %d ticks (%.0f ms), lock to lock %d (%.0f ms), back to centre %d (%.0f ms); stick at 0.5 -> steer %.3f; D-pad to full lock %d ticks (%.0f ms)" % [
			n_full, n_full * DT * 1000.0, n_flip, n_flip * DT * 1000.0, n_centre, n_centre * DT * 1000.0, half, n_dpad, n_dpad * DT * 1000.0])
	_check(n_full <= 5, "the stick takes %d ticks (%.0f ms) to reach full lock" % [n_full, n_full * DT * 1000.0])
	_check(n_flip <= 8, "the stick takes %d ticks (%.0f ms) lock to lock" % [n_flip, n_flip * DT * 1000.0])
	_check(n_centre <= 5, "the stick takes %d ticks (%.0f ms) back to centre" % [n_centre, n_centre * DT * 1000.0])
	_check(absf(half - 1.0 / 3.0) < 0.01, "stick at 0.5 gives steer %.3f, want 0.333 (dead zone 0.25 taken off)" % half)
	_check(n_dpad >= 15, "the D-pad reaches full lock in %d ticks: it should wind on like a key" % n_dpad)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)


func _trace(ticks: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for _i in ticks:
		_race.tick(DT)
		for k: Kart in _race.karts:
			out.append(Vector3(k.s, k.x, k.speed))
	return out


# Restart from the pause menu: the same race again, the same drivers, a clean banner line.
func _test_restart() -> void:
	_hud.flash_banner("FINAL LAP", Color.MAGENTA)
	_hud.flash_banner("SOMETHING QUEUED", Color.WHITE)
	_ff(0.2)
	_check(not _hud.banner.is_empty() and _hud.pending_banners() > 0, "the banners for the restart check did not come up")
	var drivers: Array = []
	for k: Kart in _race.karts:
		drivers.append(_race.ai_of(k))
	_tap(JOY_BUTTON_START)
	var t0 := Time.get_ticks_usec()
	_tap(JOY_BUTTON_Y)
	var restart_ms := (Time.get_ticks_usec() - t0) / 1000.0
	_check(_race.state == S.COUNTDOWN and not _race.paused, "Start, Y did not restart the race")
	_check(_hud.banner.is_empty() and _hud.pending_banners() == 0, "the restart kept the old banners: '%s' and %d waiting" % [_hud.banner, _hud.pending_banners()])
	for i in _race.karts.size():
		_check(_race.ai_of(_race.karts[i]) == drivers[i], "the restart built a new driver for %s (each costs a track analysis)" % (_race.karts[i] as Kart).display_name)
		_check((drivers[i] as AIDriver).analyses == 1, "%s's driver has analysed the track %d times; once is enough" % [(_race.karts[i] as Kart).display_name,
				(drivers[i] as AIDriver).analyses])
	print("   restart from the pause menu took %.1f ms" % restart_ms)
	_check(restart_ms < 50.0, "the restart blocked for %.1f ms (it was about 100 ms when every driver was rebuilt)" % restart_ms)
	# the player's hands are off the pad: the field alone decides the first seconds
	var first := _trace(120 * 12)
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_Y)
	var second := _trace(120 * 12)
	_check(first == second, "the race did not replay exactly after a restart")
	# and after a spell on the title screen
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_BACK)
	_check(_race.state == S.TITLE, "Start, Back did not return to the title")
	_trace(120 * 5)
	await _frames(2)
	_tap(JOY_BUTTON_A)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN, "A on the title did not start the race again")
	var third := _trace(120 * 12)
	_check(first == third, "the race did not replay exactly after a spell on the title screen")


# The banner line: section names, the drift button named once, OVERDRIVE READY retired.
func _test_banners() -> void:
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_Y)
	_banners.clear()
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	# straight up the Grid Straight into the first bend
	_until(func() -> bool: return _player.lap >= 1 and _track.section_of(_player.s) == "capacitor_curve", 15.0)
	_ff(3.2)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	print("   banners up to the first bend: %s" % str(_banners))
	var hint := ""
	for b in _banners:
		if b.contains("DRIFT"):
			hint = b
	_check(hint.contains("A  +  STEER") and hint.contains("A  AGAIN") and not hint.contains("SPACE"), "no banner names the drift button on the first bend (%s)" % str(_banners))
	# Overdrive: the banner asks for X until X is pressed
	_ff(1.5)
	_player.overdrive_charge = 0.9
	_player.add_battery(1)
	_ff(0.5)
	_check(_hud.banner.begins_with("OVERDRIVE READY") and _hud.banner.contains("PRESS X"), "no OVERDRIVE READY banner with the pad button: '%s'" % _hud.banner)
	_button(JOY_BUTTON_X, true)
	_ff(0.1)
	_button(JOY_BUTTON_X, false)
	_check(_player.overdrive_active, "X did not fire Overdrive")
	_ff(0.4)
	_check(not _hud.banner.begins_with("OVERDRIVE READY"), "OVERDRIVE READY - PRESS X is still up 0.5 s after X was pressed")


# Facing and driving back up the lap: the notice comes, and Back clears it.
func _test_wrong_way() -> void:
	_player.setup(_track, 300.0, 0.0)
	for k: Kart in _race.karts:
		if k != _player:
			k.setup(_track, _track.wrap_s(1300.0 + 20.0 * _race.karts.find(k)), 0.0)
	_player.heading = -_player.heading
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ff(0.6)
	_check(not _hud.wrong_way, "WRONG WAY after 0.6 s: too eager (a spin is not a wrong way)")
	var t := 0.6
	while t < 4.0 and not _hud.wrong_way:
		_step()
		t += DT
	print("   driving back up the lap: WRONG WAY after %.2f s at %.1f m/s" % [t, _player.vel.dot(_track.fwd_at(_player.s))])
	_check(_hud.wrong_way, "driving back up the lap for 4 s raised no WRONG WAY notice")
	_ff(0.4)
	_check(_hud.wrong_way_a > 0.9, "the WRONG WAY notice did not fade in (%.2f)" % _hud.wrong_way_a)
	# stopping does not hide it: the kart still faces the wrong way
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_ff(3.0)
	_check(_hud.wrong_way, "the notice went away when the kart stopped, still facing backwards")
	# the respawn button: back on the road, the right way round (the press and the tick
	# in one frame: PlayerDriver acts on "just pressed")
	_button(JOY_BUTTON_BACK, true)
	_step()
	_button(JOY_BUTTON_BACK, false)
	await _frames(2)
	_check(_race.state == S.RACING and not _race.paused, "Back in the race did more than respawn")
	_ff(0.5)
	_check(_player.heading.dot(_track.fwd_at(_player.s)) > 0.99, "Back did not turn the kart the right way round")
	_check(not _hud.wrong_way and _hud.wrong_way_a < 0.05, "the WRONG WAY notice is still up after the respawn")
	# reversing (nose forward) is not driving the wrong way
	_ff(1.2)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_ff(3.0)
	_check(_player.speed < -8.0 and not _hud.wrong_way, "reversing raised the WRONG WAY notice")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)


# A one-lap race on the autopilot: the laps add up to the finish time, for every kart.
func _test_lap_clock() -> void:
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_Y)
	_race.player_autopilot = true
	_race.total_laps = 1
	for _i in 120 * 120:
		if _race.everyone_finished:
			break
		_race.tick(DT)
	_check(_race.everyone_finished, "the one-lap race did not finish")
	var worst := 0.0
	for k: Kart in _race.karts:
		var sum := 0.0
		for lt: float in k.lap_times:
			sum += lt
		worst = maxf(worst, absf(sum - k.finish_time))
	print("   one lap: %s finished in %.4f s, lap time %.4f s; largest difference in the field %.5f s" % [_player.display_name,
			_player.finish_time, _player.lap_times[0] if not _player.lap_times.is_empty() else -1.0, worst])
	_check(worst < 1.0e-6, "lap times do not add up to the finish time (off by %.4f s: one tick is %.4f s)" % [worst, DT])
	_race.player_autopilot = false
	_race.total_laps = 3
	await _frames(1)
