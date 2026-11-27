extends SceneTree
## The real main scene, pad only. Pause / resume, restart (Y) and leave to the title
## (Back) at every awkward moment - countdown, the tick before GO, in mid-air over the
## Spark Gap, in the middle of a respawn, in Overdrive while drifting on a pad boost,
## during the 2.8 s between the finish and the results card, on the results card - and
## then 20 restarts in a row, comparing node, object and signal-connection counts.
##
##   godot --headless --path . --script res://tests/test_race_restarts.gd

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 0

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _level: Level
var _track: TrackPath


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 40:
		_fails.append(msg)
		print("  FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _ff(seconds: float) -> void:
	for i in int(seconds * 120.0):
		_race.tick(DT)
		_hud.advance(DT)
		if i % 12 == 11:
			_main.call(&"_process", 0.1)


func _until(cond: Callable, max_seconds: float) -> bool:
	for i in int(max_seconds * 120.0):
		if cond.call():
			return true
		_race.tick(DT)
		_hud.advance(DT)
		if i % 12 == 11:
			_main.call(&"_process", 0.1)
	return cond.call()


func _clean_race(where: String) -> void:
	var ok := _race.state == S.COUNTDOWN and _race.field.available_count() == _race.field.items.size() and _race.clock == 0.0 \
			and not _race.paused and not paused and not _race.everyone_finished and _race.finish_order.is_empty()
	var why := "state %d batteries %d clock %.2f paused %s" % [_race.state, _race.field.available_count(), _race.clock, _race.paused]
	for k: Kart in _race.karts:
		var good := k.control_locked and not k.finished and k.overdrive_charge == 0.0 and not k.overdrive_active and k.progress < 0.0 \
				and k.speed == 0.0 and k.lap == 0 and k.lap_times.is_empty() and not k.respawning and k.grounded and k.drift_dir == 0 \
				and k.boost_time == 0.0 and k.boost_factor == 1.0 and absf(k.h) < 1.0e-6
		if not good:
			ok = false
			why += " | %s: locked %s fin %s charge %.2f od %s prog %.1f v %.2f lap %d resp %s gr %s drift %d boost %.2f/%.2f" % [k.display_name, k.control_locked,
					k.finished, k.overdrive_charge, k.overdrive_active, k.progress, k.speed, k.lap, k.respawning, k.grounded, k.drift_dir, k.boost_time, k.boost_factor]
	for i in _level.battery_nodes.size():
		if not bool(_level.battery_nodes[i].get("available")):
			ok = false
			why += " | battery node %d hidden" % i
	_check(ok, "%s: the restart did not hand out a clean race (%s)" % [where, why])
	_check(not _hud.is_results_visible() and not _hud.is_title_visible() and not _hud.is_pause_visible() and _hud.is_racing_hud_visible(),
			"%s: HUD cards after a restart (results %s title %s pause %s gauges %s)" % [where, _hud.is_results_visible(), _hud.is_title_visible(),
			_hud.is_pause_visible(), _hud.is_racing_hud_visible()])
	_check(_hud.popups.is_empty() and _hud.best_lap < 0.0 and _hud.gauge_mode() == Hud.Gauge.CHARGING, "%s: the HUD kept something from the last race (popups %d, best lap %.2f, gauge %d)" % [
			where, _hud.popups.size(), _hud.best_lap, _hud.gauge_mode()])
	_check(_audio.sfx_volume == 1.0 and _audio.engine_volume == 1.0, "%s: sound levels after a restart: sfx %.2f engine %.2f" % [where, _audio.sfx_volume, _audio.engine_volume])
	_check(Input.get_joy_vibration_strength(PAD) == Vector2.ZERO, "%s: the pad is still rumbling after a restart" % where)


# Brings the game to a named moment of a fresh race. Returns false if it could not.
func _goto(moment: String) -> bool:
	# always from the title, pad only
	if _race.state != S.TITLE:
		if not _race.paused and not _hud.is_results_visible():
			_pad(JOY_BUTTON_START)
		_pad(JOY_BUTTON_BACK)
	if _race.state != S.TITLE:
		return false
	_pad(JOY_BUTTON_A)
	if _race.state != S.COUNTDOWN:
		return false
	_race.total_laps = 1
	var gap_s0: float = _track.gaps()[0]["s0"]
	match moment:
		"countdown":
			_ff(1.0)
			return _race.state == S.COUNTDOWN
		"last tick before GO":
			return _until(func() -> bool: return _race.countdown <= DT * 1.5 and _race.countdown > 0.0, 6.0)
		"mid-air over the Spark Gap":
			_until(func() -> bool: return _race.state == S.RACING, 6.0)
			_player.setup(_track, gap_s0 - 25.0, 0.0)
			_player.vel = _player.heading * 45.0
			return _until(func() -> bool: return not _player.grounded and _player.s > gap_s0 + 5.0, 3.0)
		"mid-respawn":
			_until(func() -> bool: return _race.state == S.RACING, 6.0)
			_ff(4.0)
			_player.respawn()
			_ff(0.4)
			return _player.respawning
		"Overdrive + drift + pad boost":
			_until(func() -> bool: return _race.state == S.RACING, 6.0)
			_player.setup(_track, 500.0, 0.0)
			_player.vel = _player.heading * 40.0
			_player.overdrive_charge = 1.0
			_race.player_autopilot = false
			var drv := _main.get("player_driver") as PlayerDriver
			drv.enabled = false
			var ok := false
			for i in 400:
				_player.in_throttle = 1.0
				_player.in_overdrive = i > 2
				_player.in_drift = i > 5
				_player.in_steer = 1.0 if _player.drift_dir == 0 else -1.0
				_player.tick(DT)             # the kart alone, with held inputs
				if _player.s >= 506.5 and _player.boost_time <= 0.0:
					_player.apply_pad_boost()
				if _player.overdrive_active and _player.drift_dir != 0 and _player.boost_time > 0.0:
					ok = true
					break
			drv.enabled = true
			return ok
		"between the finish and the results card":
			_main.set("results_delay", 2.8)
			_until(func() -> bool: return _race.state == S.RACING, 6.0)
			_player.setup(_track, _track.length - 40.0, 0.0)
			_player.progress += _track.length
			_player.vel = _player.heading * 40.0
			_until(func() -> bool: return _player.finished, 5.0)
			_ff(0.6)
			return _player.finished and not _hud.is_results_visible()
		"on the results card":
			_main.set("results_delay", 0.3)
			_until(func() -> bool: return _race.state == S.RACING, 6.0)
			_player.setup(_track, _track.length - 40.0, 0.0)
			_player.progress += _track.length
			_player.vel = _player.heading * 40.0
			_until(func() -> bool: return _hud.is_results_visible(), 8.0)
			_ff(1.2)
			return _hud.is_results_visible()
	return false


func _connections(obj: Object) -> int:
	var n := 0
	for sig: Dictionary in obj.get_signal_list():
		n += obj.get_signal_connection_list(sig["name"]).size()
	return n


func _census() -> Dictionary:
	var conn := _connections(_race) + _connections(_hud) + _connections(_audio) + _connections(_main) + _connections(_level)
	for k: Kart in _race.karts:
		conn += _connections(k)
	return {
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"connections": conn,
		"tree": root.get_child_count() + _main.find_children("*", "", true, false).size(),
		"voices": _audio.active_voices(),
	}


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
	_level = _main.get("level")
	_track = _level.track
	_audio.wait_until_ready()
	# make the pad the device in use
	_pad(JOY_BUTTON_DPAD_UP)
	_check(_hud.pad_mode, "a pad button did not switch the prompts to the pad")

	# ---- every moment x every way out ------------------------------------------------------------
	print("-- pause / resume / restart / title at every moment, pad only --")
	var moments: Array[String] = ["countdown", "last tick before GO", "mid-air over the Spark Gap", "mid-respawn", "Overdrive + drift + pad boost",
			"between the finish and the results card", "on the results card"]
	for moment in moments:
		for action: String in ["resume", "restart", "title"]:
			var tag := "%s -> %s" % [moment, action]
			if not _goto(moment):
				_check(false, "%s: could not set the moment up (state %d, paused %s)" % [tag, _race.state, _race.paused])
				continue
			await _frames(1)
			var before := {"s": _player.s, "v": _player.speed, "clock": _race.clock, "state": _race.state, "countdown": _race.countdown,
					"charge": _player.overdrive_charge, "od": _player.overdrive_active, "grounded": _player.grounded}
			if moment == "on the results card":
				# no pause here by design: A races again, Back goes to the title
				match action:
					"resume":
						_pad(JOY_BUTTON_Y)
						_pad(JOY_BUTTON_X)
						_pad(JOY_BUTTON_B)
						_check(_hud.is_results_visible() and _race.state == S.FINISHED and not paused, "%s: Y / X / B on the results card did something" % tag)
					"restart":
						_pad(JOY_BUTTON_A)
						_clean_race(tag)
					"title":
						_pad(JOY_BUTTON_BACK)
						_check(_race.state == S.TITLE and _hud.is_title_visible() and not _hud.is_results_visible() and not paused, "%s: Back did not reach the title" % tag)
						_check(not bool(_main.get("_quitting")), "%s: Back on the results card quit the game" % tag)
				print("   %-58s ok" % tag if _fails.is_empty() else "   %-58s (see failures)" % tag)
				continue
			_pad(JOY_BUTTON_START)
			_check(_race.paused and paused and _hud.is_pause_visible(), "%s: Start did not pause" % tag)
			# time passes on the pause menu: nothing may move
			for _i in 30:
				_race.tick(DT)
				_main.call(&"_process", 0.1)
			await _frames(3)
			_check(_player.s == float(before["s"]) and _race.clock == float(before["clock"]) and _race.countdown == float(before["countdown"])
					and not _hud.is_results_visible(), "%s: something moved while paused (s %.2f -> %.2f, clock %.2f -> %.2f, results %s)" % [
					tag, float(before["s"]), _player.s, float(before["clock"]), _race.clock, _hud.is_results_visible()])
			match action:
				"resume":
					_pad(JOY_BUTTON_START)
					_check(not _race.paused and not paused and not _hud.is_pause_visible(), "%s: Start did not resume" % tag)
					_check(_race.state == int(before["state"]) and _player.overdrive_active == bool(before["od"]) and _player.grounded == bool(before["grounded"]),
							"%s: the race changed over a pause (state %d -> %d)" % [tag, int(before["state"]), _race.state])
					_ff(4.0)
					if moment == "between the finish and the results card":
						_check(_hud.is_results_visible(), "%s: the results card never came after resuming" % tag)
					elif moment.begins_with("countdown") or moment.begins_with("last tick"):
						_check(_race.state == S.RACING, "%s: the countdown did not finish after resuming (state %d)" % [tag, _race.state])
					else:
						_check(_race.state == S.RACING and _player.grounded and not _player.respawning, "%s: 4 s after resuming: state %d grounded %s respawning %s" % [
								tag, _race.state, _player.grounded, _player.respawning])
				"restart":
					_pad(JOY_BUTTON_Y)
					_clean_race(tag)
					_ff(5.0)
					_check(_race.state == S.RACING and not _hud.is_results_visible(), "%s: 5 s after the restart: state %d, results %s" % [tag, _race.state, _hud.is_results_visible()])
				"title":
					_pad(JOY_BUTTON_BACK)
					_check(_race.state == S.TITLE and _hud.is_title_visible() and not paused and not _race.paused, "%s: Back did not reach the title" % tag)
					_check(not bool(_main.get("_quitting")), "%s: quit the game" % tag)
					_ff(4.0)
					_check(_race.state == S.TITLE and not _hud.is_results_visible() and _player.speed > 5.0, "%s: 4 s on the title: state %d, results %s, attract speed %.1f" % [
							tag, _race.state, _hud.is_results_visible(), _player.speed])
			print("   %-58s done" % tag)

	# ---- pad state after a restart: a kart restarted while sitting on a pad gets the pad again ----
	_goto("countdown")
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	var pad0: Dictionary = _race.boost_pads[0]
	_player.setup(_track, float(pad0["s0"]) + 2.0, 0.0)
	_ff(0.1)
	var pads_before := int(_race.stats_of(_player)["pads"])
	_pad(JOY_BUTTON_START)
	_pad(JOY_BUTTON_Y)
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	_player.setup(_track, float(pad0["s0"]) + 2.0, 0.0)
	_ff(0.1)
	_check(pads_before == 1 and int(_race.stats_of(_player)["pads"]) == 1 and _player.boost_time > 0.0, "restarted on a boost pad: pads before %d, after %d, boost_time %.2f" % [
			pads_before, int(_race.stats_of(_player)["pads"]), _player.boost_time])
	# batteries taken, then a restart: all back, and their 6 s timers gone
	_ff(25.0)
	var taken := _race.field.taken_count
	_pad(JOY_BUTTON_START)
	_pad(JOY_BUTTON_Y)
	_check(taken > 0 and _race.field.available_count() == 23 and _race.field.taken_count == 0, "batteries after a restart: %d were taken, %d available, taken_count %d" % [
			taken, _race.field.available_count(), _race.field.taken_count])
	_ff(8.0)
	_check(_race.field.available_count() >= 22, "batteries 8 s after a restart: %d available" % _race.field.available_count())
	print("   pad and battery state after a restart checked (%d batteries had been taken)" % taken)

	# ---- 20 restarts in a row ----------------------------------------------------------------------------
	print("-- 20 restarts in a row (Start, Y) at random moments of a race on the autopilot --")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_pad(JOY_BUTTON_START)
	_pad(JOY_BUTTON_Y)
	_ff(12.0)
	await _frames(4)
	var base := _census()
	print("   after restart 0: %s" % str(base))
	var last := base
	for i in 20:
		_ff(rng.randf_range(0.5, 30.0))
		_pad(JOY_BUTTON_START)
		_check(_race.paused, "restart %d: Start did not pause" % i)
		_pad(JOY_BUTTON_Y)
		_clean_race("restart %d of 20" % (i + 1))
		_ff(12.0)
		await _frames(4)
		last = _census()
	print("   after restart 20: %s" % str(last))
	_check(int(last["nodes"]) <= int(base["nodes"]) + 2, "node count grew over 20 restarts: %d -> %d" % [int(base["nodes"]), int(last["nodes"])])
	_check(int(last["orphans"]) <= int(base["orphans"]), "orphan nodes grew over 20 restarts: %d -> %d" % [int(base["orphans"]), int(last["orphans"])])
	_check(int(last["connections"]) == int(base["connections"]), "signal connections changed over 20 restarts: %d -> %d" % [int(base["connections"]), int(last["connections"])])
	_check(int(last["objects"]) <= int(base["objects"]) + 400, "object count grew over 20 restarts: %d -> %d" % [int(base["objects"]), int(last["objects"])])
	_check(int(last["resources"]) <= int(base["resources"]) + 20, "resource count grew over 20 restarts: %d -> %d" % [int(base["resources"]), int(last["resources"])])
	# and 20 trips title <-> race
	for i in 20:
		_pad(JOY_BUTTON_START)
		_pad(JOY_BUTTON_BACK)
		_check(_race.state == S.TITLE, "trip %d: not on the title" % i)
		_ff(rng.randf_range(0.2, 6.0))
		_pad(JOY_BUTTON_A)
		_clean_race("title trip %d of 20" % (i + 1))
		_ff(rng.randf_range(0.5, 12.0))
	_ff(12.0)
	await _frames(4)
	var last2 := _census()
	print("   after 20 more trips through the title: %s" % str(last2))
	_check(int(last2["nodes"]) <= int(base["nodes"]) + 2 and int(last2["connections"]) == int(base["connections"]) and int(last2["orphans"]) <= int(base["orphans"]),
			"counts after 20 title trips: nodes %d -> %d, connections %d -> %d, orphans %d -> %d" % [int(base["nodes"]), int(last2["nodes"]),
			int(base["connections"]), int(last2["connections"]), int(base["orphans"]), int(last2["orphans"])])
	# the object count wanders with what is in flight (drivers, playbacks, banners): twice the
	# trips again must not move it further
	for rep in 2:
		for i in 20:
			_pad(JOY_BUTTON_START)
			_pad(JOY_BUTTON_BACK)
			_ff(rng.randf_range(0.2, 6.0))
			_pad(JOY_BUTTON_A)
			_ff(rng.randf_range(0.5, 12.0))
		_ff(12.0)
		await _frames(4)
		var more := _census()
		print("   after %d more trips: %s" % [20 * (rep + 1), str(more)])
		_check(int(more["objects"]) <= int(last2["objects"]) + 150 and int(more["nodes"]) == int(base["nodes"]) and int(more["connections"]) == int(base["connections"]),
				"counts keep growing: objects %d -> %d, nodes %d, connections %d" % [int(last2["objects"]), int(more["objects"]), int(more["nodes"]), int(more["connections"])])
	_check(not bool(_main.get("_quitting")), "the game quit somewhere along the way")

	await _audio.shutdown()
	_main.queue_free()
	await _frames(2)
	if _fails.is_empty():
		print("TEST race_restarts: PASS")
		quit(0)
	else:
		print("TEST race_restarts: FAIL %d checks" % _fails.size())
		quit(1)
