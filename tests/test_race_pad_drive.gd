extends SceneTree
## Does the pad actually DRIVE the kart? The real main scene with the player's kart
## on its PlayerDriver (no autopilot), every input a synthetic gamepad event from
## controller slot 1, the race stepped through RaceManager.tick(). tests/test_race_gamepad.gd
## checks the menus and the action map with the autopilot on; this one checks that the
## actions reach the kart in a race: throttle on RT (analogue, and on nothing else), brake /
## reverse on LT and on B, steering on the stick (analogue) and the D-pad, drift on A (a toggle: one
## press hops in, the next cashes in; a rail or too little speed ends it unpaid) through to a paid
## boost, Overdrive on X and on LB, respawn on Back, and that the menus do not eat or
## leak any of it (pause with buttons held, restart, A held from the title into the race).
##
##   godot --headless --path . --script res://tests/test_race_pad_drive.gd

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 1

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _track: TrackPath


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
	ev.pressure = 1.0 if pressed else 0.0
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


func _neutral() -> void:
	for b: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_BACK, JOY_BUTTON_START]:
		if Input.is_joy_button_pressed(PAD, b):
			_button(b, false)
	for a: JoyAxis in [JOY_AXIS_LEFT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		_axis(a, 0.0)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _ff(seconds: float) -> void:
	for _i in int(seconds * 120.0):
		_race.tick(DT)
		_hud.advance(DT)


func _until(cond: Callable, max_seconds: float) -> bool:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return true
		_race.tick(DT)
		_hud.advance(DT)
	return cond.call()


# A fresh race, past GO, pad neutral, player moved to (s, 0) at speed v.
func _fresh(s: float, v: float) -> void:
	_neutral()
	if _race.state != S.TITLE:
		if not _race.paused:
			_tap(JOY_BUTTON_START)
		_tap(JOY_BUTTON_BACK)
	# Input.is_action_just_pressed() lasts for the whole engine frame: let the Back press
	# age out before the race is stepped by hand, or PlayerDriver reads it as "respawn"
	await _frames(2)
	_tap(JOY_BUTTON_START)
	await _frames(2)
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_player.setup(_track, s, 0.0)
	_player.vel = _player.heading * v
	# the rivals out of the way: this is about the pad, not about traffic
	for k: Kart in _race.karts:
		if k != _player:
			k.setup(_track, _track.wrap_s(s + 900.0 + 20.0 * _race.karts.find(k)), 0.0)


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
	_check(not _race.player_autopilot, "the autopilot is on: this test needs the PlayerDriver")

	# ---- A held from the title into the race: starts it, and is the drift button, not the gas ---
	_button(JOY_BUTTON_A, true)
	await _frames(2)
	_check(_race.state == S.COUNTDOWN, "A on the title did not start the countdown")
	_check(_race.driver_of(_player) is PlayerDriver, "the player's kart is not on the PlayerDriver in the countdown")
	_ff(2.0)
	_check(_player.speed == 0.0 and _player.progress < 0.0, "A held during the countdown moved the kart (%.2f m/s)" % _player.speed)
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_ff(3.0)
	print("   A held from the title: 3 s after GO the kart does %.1f m/s, throttle %.2f, drift %s" % [_player.speed, _player.in_throttle, _player.in_drift])
	_check(_player.in_throttle == 0.0 and absf(_player.speed) < 0.5, "A (held) still accelerates the kart: %.1f m/s after 3 s, throttle %.2f" % [_player.speed, _player.in_throttle])
	# the press that started the race is not a drift press: nothing hops at GO
	_check(not _player.in_drift and _player.drift_phase == Kart.PHASE_NONE and _player.drift_dir == 0, "A held from the title reached the kart as a drift press (in_drift %s, phase %d)" % [_player.in_drift, _player.drift_phase])
	_button(JOY_BUTTON_A, false)
	_ff(0.5)
	_check(not _player.in_drift, "releasing A left the drift on")

	# ---- RT held all through the countdown: drives at GO, no rocket start --------------------------
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_Y)
	_check(_race.state == S.COUNTDOWN, "Start, Y did not restart")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ff(2.0)
	_check(_player.speed == 0.0 and _player.progress < 0.0, "RT held during the countdown moved the kart (%.2f m/s)" % _player.speed)
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_ff(3.0)
	print("   RT held through the countdown: 3 s after GO the kart does %.1f m/s (start boost: %s)" % [_player.speed, _race.stats_of(_player)["start_boost"]])
	_check(_player.speed > 25.0, "RT (held) does not accelerate the kart: %.1f m/s after 3 s" % _player.speed)
	_check(not bool(_race.stats_of(_player)["start_boost"]), "RT held all through the countdown gave a rocket start")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_ff(1.0)
	_check(_player.in_throttle == 0.0, "releasing RT left the throttle at %.2f" % _player.in_throttle)

	# ---- rocket start: RT pressed 0.3 s before GO ---------------------------------------------------
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_Y)
	_check(_race.state == S.COUNTDOWN, "Start, Y did not restart")
	_until(func() -> bool: return _race.countdown <= 0.3, 6.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_until(func() -> bool: return _race.state == S.RACING, 2.0)
	_ff(0.2)
	print("   RT pressed 0.3 s before GO: start boost %s, boost factor %.2f" % [_race.stats_of(_player)["start_boost"], _player.boost_factor])
	_check(bool(_race.stats_of(_player)["start_boost"]), "RT pressed 0.3 s before GO gave no rocket start")

	# ---- RT analogue throttle -----------------------------------------------------------------------
	await _fresh(20.0, 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ff(4.0)
	var v_full := _player.speed
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.6)
	_ff(4.0)
	var v_part := _player.speed
	print("   RT full: %.1f m/s after 4 s; RT at 0.6: settles at %.1f m/s (throttle %.2f)" % [v_full, v_part, _player.in_throttle])
	_check(v_full > 34.0, "RT full: only %.1f m/s after 4 s" % v_full)
	_check(v_part > 8.0 and v_part < v_full - 5.0 and _player.in_throttle > 0.3 and _player.in_throttle < 0.7, "RT at 0.6 is not a part throttle (%.1f m/s, throttle %.2f)" % [v_part, _player.in_throttle])
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)

	# ---- LT / B brake, then reverse -------------------------------------------------------------------
	for brake_name: String in ["LT", "B"]:
		await _fresh(20.0, 36.0)
		if brake_name == "LT":
			_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
		else:
			_button(JOY_BUTTON_B, true)
		var t_stop := -1.0
		var t := 0.0
		while t < 6.0:
			_race.tick(DT)
			t += DT
			if t_stop < 0.0 and _player.speed <= 0.3:
				t_stop = t
		print("   %s: from 36 m/s stopped in %.2f s, then reverses at %.1f m/s" % [brake_name, t_stop, _player.speed])
		_check(t_stop > 0.3 and t_stop < 2.0, "%s does not brake (stopped after %.2f s)" % [brake_name, t_stop])
		_check(_player.speed < -8.0, "%s held does not reverse (%.1f m/s)" % [brake_name, _player.speed])
		_neutral()

	# ---- steering: stick (analogue) and D-pad ---------------------------------------------------------
	await _fresh(20.0, 30.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_ff(0.5)
	var x_right := _player.x
	var steer_full := _player.in_steer
	await _fresh(20.0, 30.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, -0.5)
	_ff(0.5)
	var x_left := _player.x
	var steer_half := _player.in_steer
	await _fresh(20.0, 30.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, 0.2)
	_ff(0.5)
	var steer_dead := _player.in_steer
	await _fresh(20.0, 30.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_button(JOY_BUTTON_DPAD_LEFT, true)
	_ff(0.5)
	var x_dpad := _player.x
	print("   stick full right 0.5 s: steer %+.2f, x %+.2f | stick half left: steer %+.2f, x %+.2f | stick at 0.2 (inside the dead zone): steer %+.2f | D-pad left: x %+.2f" % [
			steer_full, x_right, steer_half, x_left, steer_dead, x_dpad])
	_check(steer_full > 0.95 and x_right > 1.0, "stick right does not steer right (steer %.2f, x %.2f)" % [steer_full, x_right])
	_check(steer_half < -0.2 and steer_half > -0.5 and x_left < -0.3, "stick half left is not a partial left (steer %.2f, x %.2f)" % [steer_half, x_left])
	_check(steer_dead == 0.0, "stick at 0.2 steers (%.3f): no dead zone" % steer_dead)
	_check(x_dpad < -1.0, "D-pad left does not steer left (x %.2f)" % x_dpad)
	_neutral()

	# ---- drift on A: SPARK -> SURGE -> PLASMA, release pays the boost -------------------------------
	var feat := Level.make_features()
	await _fresh(float(feat["hair_in"]) - 20.0, 38.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	var boosts: Array = []
	var on_boost := func(kind: StringName, stage: int) -> void: boosts.append([kind, stage])
	_player.boost_started.connect(on_boost)
	# A goes down a little before the bend: the kart hops, and the drift starts as it lands
	_until(func() -> bool: return _player.s >= float(feat["hair_in"]) - 14.0, 3.0)
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_button(JOY_BUTTON_A, true)
	_ff(0.05)
	_button(JOY_BUTTON_A, false)        # a tap: nothing is held from here on
	_ff(0.05)
	_check(_player.drift_phase == Kart.PHASE_HOP and _player.hop_dir == -1 and _player.drift_dir == 0,
			"A + stick left did not start a hop to the left (phase %d, hop_dir %d)" % [_player.drift_phase, _player.hop_dir])
	_ff(_player.tuning.hop_time)
	_check(_player.drift_dir == -1, "a tap of A + stick left did not start a left drift with the button up (drift_dir %d, speed %.1f)" % [_player.drift_dir, _player.speed])
	var max_stage := 0
	var t_d := 0.0
	while t_d < 4.0 and _player.drift_dir != 0 and _player.drift_stage < 3:
		# hold the slide on the road with the stick: the yaw rate the bend asks for (plus a
		# little toward lane x = -3), turned into a stick position the way the kart reads it
		var tn := _player.tuning
		var rate_left := _track.curv_yaw_at(_player.s + _player.speed * 0.2) * _player.speed + 0.10 * (_player.x + 3.0)
		var into := tn.drift_stick_for(rate_left, _player.drift_bonus)
		_axis(JOY_AXIS_LEFT_X, clampf(-into, -1.0, 1.0))
		_race.tick(DT)
		t_d += DT
		max_stage = maxi(max_stage, _player.drift_stage)
	var stage_at_release := _player.drift_stage
	_check(_player.drift_dir == -1 and _player.in_drift and boosts.is_empty(), "the drift did not last until the second press (drift_dir %d, boosts %s)" % [_player.drift_dir, str(boosts)])
	_button(JOY_BUTTON_A, true)         # the second press cashes in
	_ff(0.05)
	_button(JOY_BUTTON_A, false)
	_ff(0.02)
	print("   A drift through the hairpin: stage %d after %.2f s, released -> boosts %s, boost factor %.2f" % [stage_at_release, t_d, str(boosts), _player.boost_factor])
	_check(stage_at_release >= 2, "the pad drift only reached stage %d in the hairpin" % stage_at_release)
	_check(boosts.size() == 1 and boosts[0][0] == &"drift" and int(boosts[0][1]) == stage_at_release and _player.boost_factor > 1.2,
			"the second press of A did not pay the stage %d boost: %s" % [stage_at_release, str(boosts)])
	_check(_player.drift_dir == 0 and not _player.in_drift, "the drift is still on after the second press")
	_neutral()

	# ---- a drift that ends by itself pays nothing, and the next press is a new hop -------------------
	# too slow: braking under the drift speed
	boosts.clear()
	await _fresh(20.0, 38.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_button(JOY_BUTTON_A, true)
	_ff(0.05)
	_button(JOY_BUTTON_A, false)
	_ff(_player.tuning.hop_time + 0.1)
	_check(_player.drift_dir == -1, "ends: no drift to end (drift_dir %d, speed %.1f)" % [_player.drift_dir, _player.speed])
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_until(func() -> bool: return _player.drift_dir == 0, 2.0)
	var v_end := _player.speed
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_ff(0.05)
	print("   braking in a drift: it ends at %.1f m/s (%.0f %% of top speed), boosts %s, drift button %s" % [v_end, 100.0 * v_end / _player.top_speed, str(boosts), _player.in_drift])
	_check(_player.drift_dir == 0 and v_end > 0.45 * _player.top_speed and v_end < 0.6 * _player.top_speed, "ends: braking did not end the drift near the drift speed (%.1f m/s, drift_dir %d)" % [v_end, _player.drift_dir])
	_check(boosts.is_empty() and _player.boost_time <= 0.0, "ends: a drift ended by braking paid a boost: %s" % str(boosts))
	_check(not _player.in_drift, "ends: the drift is still on for the kart after it ended by itself")
	# the next press is a hop again, not a late release
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ff(1.2)
	_button(JOY_BUTTON_A, true)
	_ff(0.05)
	_button(JOY_BUTTON_A, false)
	_check(_player.drift_phase == Kart.PHASE_HOP, "ends: the press after a drift that ended by itself is not a new hop (phase %d, speed %.1f)" % [_player.drift_phase, _player.speed])
	_ff(0.5)
	_check(_player.drift_phase != Kart.PHASE_HOP and _player.drift_dir == 0 and not _player.in_drift, "ends: a hop with the stick centred did not just end (phase %d, in_drift %s)" % [_player.drift_phase, _player.in_drift])
	_neutral()
	# a rail: drifting into it, however lightly, ends the drift unpaid
	boosts.clear()
	await _fresh(20.0, 38.0)
	var rail_hits: Array = []
	var on_wall := func(strength: float) -> void: rail_hits.append(strength)
	_player.wall_hit.connect(on_wall)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_button(JOY_BUTTON_A, true)
	_ff(0.05)
	_button(JOY_BUTTON_A, false)
	var was_drifting := false
	var t_r := 0.0
	while t_r < 4.0:
		_race.tick(DT)
		t_r += DT
		if _player.drift_dir != 0:
			was_drifting = true
		elif was_drifting:
			break
	_ff(0.05)
	print("   drifting into the rail: drift ended after %.2f s at x %.1f, boosts %s, drift button %s" % [t_r, _player.x, str(boosts), _player.in_drift])
	_check(was_drifting and _player.drift_dir == 0 and absf(_player.x) > 5.0, "ends: the drift did not end on the rail (x %.1f, drift_dir %d)" % [_player.x, _player.drift_dir])
	_check(boosts.is_empty() and _player.boost_time <= 0.0, "ends: a drift ended by a rail paid a boost: %s" % str(boosts))
	_check(not _player.in_drift, "ends: the drift is still on for the kart after the rail")
	_player.wall_hit.disconnect(on_wall)
	_player.boost_started.disconnect(on_boost)
	_neutral()

	# ---- Overdrive on X and on LB ---------------------------------------------------------------------
	for od_name: String in ["X", "LB"]:
		await _fresh(20.0, 30.0)
		_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
		var b := JOY_BUTTON_X if od_name == "X" else JOY_BUTTON_LEFT_SHOULDER
		_tap(b)
		_button(b, true)
		_ff(0.1)
		_check(not _player.overdrive_active, "%s fired Overdrive with an empty meter" % od_name)
		_button(b, false)
		_player.overdrive_charge = 1.0
		_ff(0.1)
		_button(b, true)
		_ff(0.1)
		_button(b, false)
		_check(_player.overdrive_active, "%s does not fire Overdrive with a full meter" % od_name)
		_ff(1.6)
		print("   %s with a full meter: Overdrive %s, %.1f m/s after 1.7 s (from 30), meter %.2f" % [od_name, _player.overdrive_active, _player.speed, _player.overdrive_charge])
		_check(_player.speed > 50.0, "%s: Overdrive did not speed the kart up (%.1f m/s)" % [od_name, _player.speed])
		_neutral()

	# ---- Back respawns (and does nothing else) in a race -------------------------------------------------
	await _fresh(60.0, 30.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_ff(0.6)
	var x_before := _player.x
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_button(JOY_BUTTON_BACK, true)
	await _frames(1)
	_race.tick(DT)
	var respawned := _player.respawning and absf(_player.x) < 1.0e-3 and _player.speed == 0.0
	_button(JOY_BUTTON_BACK, false)
	await _frames(2)
	print("   Back in the race: x %.2f -> %.2f, respawning %s, state %d, paused %s, quitting %s" % [x_before, _player.x, _player.respawning, _race.state, _race.paused, _main.get("_quitting")])
	_check(respawned, "Back did not respawn the kart (respawning %s, x %.2f, speed %.1f)" % [_player.respawning, _player.x, _player.speed])
	_check(_race.state == S.RACING and not _race.paused and not bool(_main.get("_quitting")), "Back in the race did more than respawn (state %d, paused %s)" % [_race.state, _race.paused])
	_ff(1.3)
	_check(not _player.respawning, "still respawning 1.3 s later")
	_ff(2.0)
	_check(_player.speed > 15.0, "after the respawn RT (still held) does not drive (%.1f m/s)" % _player.speed)

	# ---- pause with everything held: nothing leaks, nothing is lost ------------------------------------
	_tap(JOY_BUTTON_START)
	_check(_race.paused, "Start did not pause with RT held")
	var s_p := _player.s
	_tap(JOY_BUTTON_A)
	_tap(JOY_BUTTON_X)
	_tap(JOY_BUTTON_B)
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	for _i in 60:
		_race.tick(DT)
	_check(_race.paused and _player.s == s_p and _race.state == S.RACING, "driving buttons did something on the pause menu")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_tap(JOY_BUTTON_START)
	_check(not _race.paused, "Start did not resume")
	_ff(1.0)
	_check(_player.s > s_p + 10.0, "after resuming, RT (held throughout) no longer drives")
	_neutral()

	# ---- the prompts never went back to the keyboard -------------------------------------------------------
	_check(_hud.pad_mode and _hud.overdrive_key == "X", "pad play left the prompts on the keyboard")
	_check(not bool(_main.get("_quitting")), "the game quit")

	await _audio.shutdown()
	_main.queue_free()
	await _frames(2)
	if _fails.is_empty():
		print("TEST race_pad_drive: PASS")
		quit(0)
	else:
		print("TEST race_pad_drive: FAIL %d checks" % _fails.size())
		quit(1)
