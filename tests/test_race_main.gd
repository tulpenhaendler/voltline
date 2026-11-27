extends SceneTree
## The real main scene, headless, end to end: res://main.tscn is instanced as shipped
## (level, six karts, camera, HUD, AudioDirector in dry-run), the real keys are pressed
## through the input system, and the player's kart is on its autopilot
## (VOLTLINE_AUTOPILOT, set here) so a two-lap race can be fast-forwarded.
##
## Checks the flow title -> countdown -> race -> results -> restart -> pause -> title,
## and that every kart and race signal reaches its sound and its HUD call: countdown
## beeps and GO, +15 % / +30 % popups, section banners, FINAL LAP, FINISH, the Overdrive
## gauge going READY and ACTIVE, drift / boost / pad / landing / Overdrive sounds, the
## results table, mute.

const DT := 1.0 / 120.0
const S := RaceManager.State

var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _banners: Dictionary = {}
var _gauges: Dictionary = {}
var _popup_kinds: Dictionary = {}
var _count_texts: Array = []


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


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


# Fast-forwards the race; the HUD ages with it so banners and popups come and go.
func _forward_until(cond: Callable, max_seconds: float) -> void:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return
		_race.tick(DT)
		_hud.advance(DT)
		_watch()


func _watch() -> void:
	if not _hud.banner.is_empty():
		_banners[_hud.banner] = true
	_gauges[int(_hud.gauge_mode())] = true
	for p: Dictionary in _hud.popups:
		_popup_kinds[int(p["kind"])] = true
	var ct := _hud.countdown_text()
	if not ct.is_empty() and (_count_texts.is_empty() or _count_texts.back() != ct):
		_count_texts.append(ct)


func _has_banner(prefix: String) -> bool:
	for b: String in _banners:
		if b.begins_with(prefix):
			return true
	return false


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
	var camera: ChaseCamera = _main.get("camera")
	var level: Level = _main.get("level")
	_main.set("results_delay", 0.05)
	_check(_race != null and _hud != null and _audio != null and _player != null and camera != null and level != null, "main did not build everything")
	if not _fails.is_empty():
		_finish()
		return
	_audio.wait_until_ready()

	# ---- title: attract mode behind the card, in silence ---------------------------------
	_check(_race.state == S.TITLE, "the game should start on the title, state is %d" % _race.state)
	_check(_race.karts.size() == 6 and level.battery_nodes.size() == 23, "%d karts, %d battery nodes" % [_race.karts.size(), level.battery_nodes.size()])
	_check(_hud.is_title_visible() and not _hud.is_racing_hud_visible(), "title: the title card should be up and the gauges hidden")
	_check(camera.current, "the chase camera is not the current camera")
	_check(_audio.is_music_playing(), "title: the music should be playing")
	var p0 := _player.progress
	_forward_until(func() -> bool: return false, 5.0)
	_check(_player.progress - p0 > 40.0, "title: the attract race is not moving (%.1f m in 5 s)" % (_player.progress - p0))
	_check(_audio.play_count.is_empty(), "title: sounds played behind the card: %s" % str(_audio.play_count))
	await _frames(20)
	_check(float(_audio.engine_state()["level"]) < 0.05, "title: the engine tone is on")

	# ---- Enter: countdown --------------------------------------------------------------------
	_key(KEY_ENTER)
	await _frames(3)
	_check(_race.state == S.COUNTDOWN, "Enter on the title did not start the countdown (state %d)" % _race.state)
	_check(not _hud.is_title_visible() and _hud.is_racing_hud_visible(), "countdown: the title card should be gone and the gauges up")
	_check(camera.kart == _player, "countdown: the camera should follow the player")
	_check(_race.driver_of(_player) is AIDriver, "VOLTLINE_AUTOPILOT: the player's kart should be on its autopilot")
	_race.total_laps = 2
	_race.countdown_beat.connect(func(_n: int) -> void: OS.delay_msec(45))    # the beeps are debounced on wall time
	_banners.clear()
	_forward_until(func() -> bool: return _race.state == S.RACING, 8.0)
	_forward_until(func() -> bool: return false, 0.3)
	_check(_count_texts == ["3", "2", "1", "GO!"], "the HUD counted %s" % str(_count_texts))
	_check(int(_audio.play_count.get(&"countdown", 0)) == 3 and int(_audio.play_count.get(&"go", 0)) == 1,
			"countdown sounds: %s" % str(_audio.play_count))

	# ---- the race ---------------------------------------------------------------------------------
	_forward_until(func() -> bool: return _player.lap >= 1 and _player.s > 150.0, 20.0)
	await _frames(25)
	_check(float(_audio.engine_state()["level"]) > 0.5, "racing: the engine tone is off (level %.2f)" % float(_audio.engine_state()["level"]))
	_check(camera.global_position.distance_to(_player.global_position) < 20.0, "racing: the camera is %.1f m from the player" % camera.global_position.distance_to(_player.global_position))

	# pause and mute with the real keys
	_key(KEY_P)
	await _frames(3)
	_check(_race.paused and paused and _hud.is_pause_visible(), "P did not pause (race %s, tree %s)" % [str(_race.paused), str(paused)])
	var t_paused := _race.race_time
	var s_paused := _player.s
	await _frames(20)
	_race.tick(DT)
	_check(_race.race_time == t_paused and _player.s == s_paused, "the race ran on while paused")
	_key(KEY_M)
	await _frames(3)
	_check(_audio.is_muted(), "M did not mute")
	_key(KEY_M)
	await _frames(3)
	_check(not _audio.is_muted(), "M did not unmute")
	_key(KEY_ESCAPE)
	await _frames(3)
	_check(not _race.paused and not paused and not _hud.is_pause_visible(), "Esc did not resume")
	await _frames(5)
	_check(_race.race_time > t_paused, "the race did not resume after the pause")

	# to the finish
	_forward_until(func() -> bool: return _player.finished, 200.0)
	_check(_player.finished and _race.state == S.FINISHED, "the autopilot did not finish 2 laps (lap %d, s %.0f)" % [_player.lap, _player.s])
	var st := _race.stats_of(_player)
	print("  player (autopilot): %.2f s, place %d, %d Cells, %d Power Cells, %d Overdrives, boosts %s, %d pads" % [
			_player.finish_time, _player.rank, st["cells"], st["power_cells"], st["overdrives"], str(st["boosts"]), st["pads"]])
	print("  sounds played: %s" % str(_audio.play_count))
	print("  banners seen: %s" % str(_banners.keys()))

	# sounds: every signal reached its effect
	for sfx: StringName in [&"cell", &"power_cell", &"drift_1", &"drift_2", &"boost", &"pad", &"land", &"overdrive_ready",
			&"overdrive_start", &"overdrive_end", &"final_lap", &"finish"]:
		_check(int(_audio.play_count.get(sfx, 0)) >= 1, "the sound '%s' never played" % sfx)
	_check(int(_audio.play_count.get(&"finish", 0)) == 1, "finish played %d times" % int(_audio.play_count.get(&"finish", 0)))
	_check(int(_audio.play_count.get(&"final_lap", 0)) == 1 and int(_audio.play_count.get(&"lap", 0)) == 0,
			"lap sounds in a 2-lap race: lap %d, final_lap %d" % [int(_audio.play_count.get(&"lap", 0)), int(_audio.play_count.get(&"final_lap", 0))])
	# HUD: popups, banners, gauge
	_check(_popup_kinds.has(0), "no +15% popup was ever shown")
	_check(_popup_kinds.has(1), "no +30% popup was ever shown")
	for want: String in ["GRID STRAIGHT", "CAPACITOR CURVE", "LOOP DYNAMO", "COILSPIRE", "SPARK GAP", "FLUX CORKSCREW", "UNDERCURRENT",
			"LIVE WIRE", "REACTOR RING", "FINAL DISCHARGE", "FINAL LAP", "FINISH!", "OVERDRIVE READY"]:
		_check(_has_banner(want), "the banner '%s' was never shown" % want)
	_check(_gauges.has(int(Hud.Gauge.CHARGING)) and _gauges.has(int(Hud.Gauge.READY)) and _gauges.has(int(Hud.Gauge.ACTIVE)),
			"Overdrive gauge modes seen: %s" % str(_gauges.keys()))

	# ---- results -------------------------------------------------------------------------------------
	for _i in 60:
		if _hud.is_results_visible():
			break
		await process_frame
	_check(_hud.is_results_visible(), "the results card never came up")
	var rows: Array = _hud.results_rows
	_check(rows.size() == 6, "results: %d rows" % rows.size())
	var mine := 0
	for row: Dictionary in rows:
		if bool(row["is_player"]):
			mine += 1
			_check(str(row["name"]) == "VOLT" and absf(float(row["time"]) - _player.finish_time) < 1.0e-6 and int(row["place"]) == _player.rank,
					"results: the player's row is %s" % str(row))
	_check(mine == 1, "results: %d rows are marked as the player" % mine)
	_check(_audio.sfx_volume == 0.0, "results: effects should be silenced behind the card")
	# the others come home and the table fills in
	_forward_until(func() -> bool: return _race.everyone_finished, 120.0)
	await _frames(3)
	rows = _hud.results_rows
	var filled := 0
	for row: Dictionary in rows:
		if float(row["time"]) > 0.0:
			filled += 1
	_check(filled == 6, "results: %d of 6 rows have a time once everyone is home" % filled)

	# ---- Enter: race again; pause menu: restart, quit to title ---------------------------------------------
	_key(KEY_ENTER)
	await _frames(3)
	_check(_race.state == S.COUNTDOWN and not _hud.is_results_visible() and not _player.finished and _audio.sfx_volume == 1.0,
			"Enter on the results did not restart (state %d)" % _race.state)
	_forward_until(func() -> bool: return _race.state == S.RACING, 8.0)
	_forward_until(func() -> bool: return false, 3.0)
	_key(KEY_P)
	await _frames(3)
	_key(KEY_BACKSPACE)
	await _frames(3)
	_check(_race.state == S.COUNTDOWN and not _race.paused and not paused, "Backspace in the pause menu did not restart the race")
	_key(KEY_P)
	await _frames(3)
	_check(_race.paused, "P did not pause during the countdown")
	_key(KEY_Q)
	await _frames(3)
	_check(_race.state == S.TITLE and not _race.paused and not paused and _hud.is_title_visible(), "Q in the pause menu did not return to the title")
	_finish()


func _finish() -> void:
	if _audio != null:
		await _audio.shutdown()
	if _main != null:
		_main.queue_free()
	await process_frame
	await process_frame
	if _fails.is_empty():
		print("TEST race_main: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_main: FAIL %d checks" % _fails.size())
		quit(1)
