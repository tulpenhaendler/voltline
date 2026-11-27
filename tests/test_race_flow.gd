extends SceneTree
## RaceManager's flow and world rules, headless on Coilspire Circuit:
##   title (attract) -> countdown -> racing -> finished -> restart -> title;
##   controls locked during the countdown; pause freezes the simulation;
##   a battery is gone for exactly 6 s; +15 % / +30 % reach the kart that took it (and
##   only the player's pickups raise a HUD popup); boost pads fire once per pass;
##   the player's kart drives itself after the finish; a restart replays exactly.

const DT := 1.0 / 120.0
const S := RaceManager.State

var _fails: PackedStringArray = PackedStringArray()
var _track: TrackPath
var _pl: Dictionary


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


## Stand-in for a level battery node: remembers what it was told.
class FakeBattery extends RefCounted:
	var calls: Array[bool] = []

	func set_available(on: bool) -> void:
		calls.append(on)


func _make_race(nodes: Array = []) -> RaceManager:
	var race := RaceManager.new()
	race.setup(_track, _pl, nodes)
	race.spawn_field(null, false)
	return race


func _snapshot(race: RaceManager) -> Array:
	var out: Array = [race.race_time, race.clock, race.countdown, int(race.state), race.field.available_count()]
	for k: Kart in race.karts:
		out.append_array([k.pos, k.vel, k.s, k.x, k.h, k.speed, k.progress, k.rank, k.overdrive_charge, k.boost_time, k.lap])
	for it: Dictionary in race.field.items:
		out.append(it["timer"])
	return out


func _ranks_ok(race: RaceManager) -> bool:
	var seen: Dictionary = {}
	for k: Kart in race.karts:
		seen[k.rank] = true
	for i in range(1, race.karts.size() + 1):
		if not seen.has(i):
			return false
	return seen.size() == race.karts.size()


func _initialize() -> void:
	_track = Level.make_track()
	_pl = Level.make_placements(_track)
	_test_flow_and_world()
	_test_finish_and_restart()
	_test_frame_meter()
	if _fails.is_empty():
		print("TEST race_flow: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_flow: FAIL %d checks" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# title, countdown, pause, batteries, pads
# ---------------------------------------------------------------------------

func _test_flow_and_world() -> void:
	var track := _track
	var nodes: Array = []
	for _i in (_pl["batteries"] as Array).size():
		nodes.append(FakeBattery.new())
	var race := _make_race(nodes)
	var player := race.player
	var n := race.karts.size()
	_check(n == 6 and player != null and player.is_player, "spawn_field: %d karts, player %s" % [n, str(player)])
	_check(race.karts[n - 1] == player, "the player should start from the last grid slot")
	var names: Array = []
	for k: Kart in race.karts:
		names.append(k.display_name)
	_check(names == ["OHM", "FARAD", "JOULE", "HERTZ", "GAUSS", "VOLT"], "grid order is %s" % str(names))
	var driver := ScriptDriver.new(player, track)
	race.set_player_driver(driver)

	var states: Array = []
	var beats: Array = []
	var sections: Array = []
	var finishes: Array = []
	var lap_signals: Array = []
	var taken: Array = []            # [kart, index, kind] of this tick
	var respawned: Array = []
	var pad_hits: Array = []
	race.state_changed.connect(func(st: int) -> void: states.append(st))
	race.countdown_beat.connect(func(b: int) -> void: beats.append([b, race.countdown]))
	race.section_entered.connect(func(nm: String) -> void: sections.append(nm))
	race.kart_finished.connect(func(k: Kart, place: int) -> void: finishes.append([k, place]))
	race.lap_completed.connect(func(k: Kart, lap: int, _t: float) -> void: lap_signals.append([k, lap]))
	race.battery_taken.connect(func(k: Kart, index: int, kind: int) -> void: taken.append([k, index, kind]))
	race.battery_respawned.connect(func(index: int) -> void: respawned.append(index))
	race.pad_hit.connect(func(k: Kart, index: int) -> void: pad_hits.append([k, index]))

	# a real Hud, wired the way main.gd wires it: only the player's pickups may pop up
	var hud := Hud.new()
	hud.bind(race, player, track)
	hud.auto_wire()

	# ---- title: the field races on AI, nothing counts ---------------------------------------
	_check(race.state == S.TITLE, "a new race should be in TITLE")
	race.start_attract()
	_check(states == [S.TITLE], "start_attract: states %s" % str(states))
	_check(race.driver_of(player) is AIDriver, "title: the player's kart should be on its AIDriver")
	var p0: Array = []
	for k: Kart in race.karts:
		p0.append(k.progress)
		_check(not k.control_locked, "title: %s is locked" % k.display_name)
	for _i in 120 * 6:
		race.tick(DT)
	for i in n:
		var k: Kart = race.karts[i]
		_check(k.progress - float(p0[i]) > 60.0, "title: %s covered only %.1f m in 6 s" % [k.display_name, k.progress - float(p0[i])])
	_check(race.race_time == 0.0 and race.clock == 0.0, "title: the race clock is running")
	_check(finishes.is_empty() and lap_signals.is_empty() and sections.is_empty(), "title: race signals fired (%d laps, %d sections)" % [lap_signals.size(), sections.size()])
	_check(_ranks_ok(race), "title: ranks are not a permutation")

	# ---- countdown: on the grid, locked ----------------------------------------------------------
	states.clear()
	race.start_race()
	_check(states == [S.COUNTDOWN] and race.state == S.COUNTDOWN, "start_race: states %s" % str(states))
	_check(absf(race.countdown - (RaceManager.COUNTDOWN_TIME + RaceManager.COUNTDOWN_LEAD)) < 1.0e-6, "countdown starts at %.2f" % race.countdown)
	_check(race.driver_of(player) == driver, "countdown: the player's own driver should be in charge")
	var slots: Array = _pl["grid_slots"]
	var grid: Array = []
	for i in n:
		var k: Kart = race.karts[i]
		_check(absf(track.s_diff(k.s, float(slots[i]["s"]))) < 0.01 and absf(k.x - float(slots[i]["x"])) < 0.01,
				"grid: %s is at s %.2f x %.2f, slot %d is s %.2f x %.2f" % [k.display_name, k.s, k.x, i, slots[i]["s"], slots[i]["x"]])
		_check(k.control_locked, "grid: %s is not locked" % k.display_name)
		_check(k.rank == i + 1 and k.lap == 0 and k.progress < 0.0, "grid: %s rank %d lap %d progress %.1f" % [k.display_name, k.rank, k.lap, k.progress])
		grid.append(k.pos)
	_check(race.field.available_count() == nodes.size(), "grid: %d of %d batteries available" % [race.field.available_count(), nodes.size()])
	var ticks := 0
	var moved := ""
	var beat_ticks: Array = []
	var seen_beats := 0
	while race.state == S.COUNTDOWN and ticks < 120 * 10:
		race.tick(DT)
		ticks += 1
		if beats.size() > seen_beats:
			seen_beats = beats.size()
			beat_ticks.append(ticks)
		if race.state == S.COUNTDOWN:
			_check(player.in_throttle == 1.0, "countdown: the scripted player should be holding the throttle")
			for i in n:
				var k: Kart = race.karts[i]
				if moved == "" and (k.pos.distance_to(grid[i]) > 1.0e-3 or absf(k.speed) > 1.0e-6):
					moved = "%s moved %.5f m during the countdown (speed %.3f)" % [k.display_name, k.pos.distance_to(grid[i]), k.speed]
	_check(moved == "", moved)
	var beat_values: Array = beats.map(func(b: Array) -> int: return int(b[0]))
	_check(beat_values == [3, 2, 1, 0], "countdown beats were %s" % str(beat_values))
	if beat_ticks.size() == 4:
		_check(absi(int(beat_ticks[0]) - int(round(RaceManager.COUNTDOWN_LEAD * 120.0))) <= 1, "the 3 came after %d ticks" % beat_ticks[0])
		for i in 3:
			_check(absi(int(beat_ticks[i + 1]) - int(beat_ticks[i]) - 120) <= 1, "beats %d ticks apart" % (int(beat_ticks[i + 1]) - int(beat_ticks[i])))
	_check(states == [S.COUNTDOWN, S.RACING], "after the countdown: states %s" % str(states))
	for k: Kart in race.karts:
		_check(not k.control_locked, "GO: %s is still locked" % k.display_name)

	# ---- racing: clock, ranks ------------------------------------------------------------------------
	for _i in 240:
		race.tick(DT)
	_check(absf(race.race_time - 2.0) < 0.02 and absf(race.clock - race.race_time) < 1.0e-9, "2 s after GO the race time is %.3f" % race.race_time)
	_check(player.speed > 12.0, "2 s after GO the player does %.1f m/s" % player.speed)
	_check(_ranks_ok(race), "racing: ranks are not a permutation")
	var by_rank: Array = race.karts.duplicate()
	by_rank.sort_custom(func(a: Kart, b: Kart) -> bool: return a.rank < b.rank)
	for i in n - 1:
		_check((by_rank[i] as Kart).progress >= (by_rank[i + 1] as Kart).progress, "ranks do not follow progress")

	# ---- pause freezes everything ----------------------------------------------------------------------
	race.paused = true
	var frozen := _snapshot(race)
	for _i in 300:
		race.tick(DT)
	_check(_snapshot(race) == frozen, "pause: the simulation changed while paused")
	race.paused = false
	race.tick(DT)
	_check(_snapshot(race) != frozen and race.race_time > float(frozen[0]), "pause: the simulation did not resume")

	# ---- a Cell: +15 % to the kart that took it, gone for exactly 6 s ------------------------------------
	var cell_index := -1
	for it: Dictionary in race.field.items:
		if int(it["kind"]) == 0 and str(it["where"]) == "capacitor_curve" and cell_index < 0:
			cell_index = int(it["index"])
	var cell: Dictionary = race.field.items[cell_index]
	player.setup(track, float(cell["s"]) - 16.0, float(cell["x"]))
	driver.default_lane = float(cell["x"])
	var popups_before := hud.popups.size()
	taken.clear()
	respawned.clear()
	var took_tick := -1
	var back_tick := -1
	var wrong := ""
	var ai_popup := ""
	ticks = 0
	while ticks < 120 * 9 and back_tick < 0:
		var before: Array = []
		for k: Kart in race.karts:
			before.append(k.overdrive_charge)
		var pop_n := hud.popups.size()
		taken.clear()
		respawned.clear()
		race.tick(DT)
		ticks += 1
		# every pickup of this tick went to the kart that drove through it, and to nobody else
		wrong = _charge_mismatch(race, before, taken, wrong)
		var player_took := false
		for ev: Array in taken:
			if ev[0] == player:
				player_took = true
		if not taken.is_empty() and not player_took and hud.popups.size() != pop_n and ai_popup == "":
			ai_popup = "a computer kart's pickup raised a HUD popup"
		for ev: Array in taken:
			if ev[0] == player and int(ev[1]) == cell_index and took_tick < 0:
				took_tick = ticks
				_check(int(ev[2]) == 0, "the Cell reported kind %d" % ev[2])
				_check(absf(player.overdrive_charge - 0.15) < 1.0e-9, "after one Cell the meter is %.4f" % player.overdrive_charge)
				_check(not race.field.is_available(cell_index), "the Cell is still available after being taken")
				_check((nodes[cell_index] as FakeBattery).calls.back() == false, "the Cell's node was not hidden")
				_check(hud.popups.size() == popups_before + 1 and int(hud.popups.back()["kind"]) == 0, "no +15% popup for the player's Cell")
		if took_tick >= 0 and respawned.has(cell_index):
			back_tick = ticks
	_check(took_tick > 0, "the player never took the Cell at s = %.1f" % cell["s"])
	_check(wrong == "", wrong)
	_check(ai_popup == "", ai_popup)
	if took_tick > 0:
		_check(back_tick > 0, "the Cell never came back")
		_check(absi(back_tick - took_tick - int(round(BatteryField.RESPAWN_TIME * 120.0))) <= 1,
				"the Cell came back after %.3f s, expected %.1f" % [(back_tick - took_tick) * DT, BatteryField.RESPAWN_TIME])
		_check(race.field.is_available(cell_index) and (nodes[cell_index] as FakeBattery).calls.back() == true, "the Cell's node was not shown again")
	_check(sections.has("Capacitor Curve"), "no section banner for the Capacitor Curve: %s" % str(sections))

	# ---- a Power Cell: +30 % ---------------------------------------------------------------------------------
	var power_index := -1
	for it: Dictionary in race.field.items:
		if int(it["kind"]) == 1 and str(it["where"]) == "loop_dynamo":
			power_index = int(it["index"])
	var pc: Dictionary = race.field.items[power_index]
	var charge0 := player.overdrive_charge
	player.setup(track, float(pc["s"]) - 30.0, float(pc["x"]))      # setup() also empties the meter
	charge0 = player.overdrive_charge
	driver.default_lane = float(pc["x"])
	popups_before = hud.popups.size()
	var got_power := false
	wrong = ""
	ticks = 0
	while ticks < 120 * 5 and not got_power:
		var before: Array = []
		for k: Kart in race.karts:
			before.append(k.overdrive_charge)
		taken.clear()
		race.tick(DT)
		ticks += 1
		wrong = _charge_mismatch(race, before, taken, wrong)
		for ev: Array in taken:
			if ev[0] == player and int(ev[1]) == power_index:
				got_power = true
				_check(int(ev[2]) == 1, "the Power Cell reported kind %d" % ev[2])
				_check(absf(player.overdrive_charge - charge0 - 0.30) < 1.0e-9, "the Power Cell added %.4f" % (player.overdrive_charge - charge0))
				_check(hud.popups.size() == popups_before + 1 and int(hud.popups.back()["kind"]) == 1, "no +30% popup for the player's Power Cell")
	_check(got_power, "the player never took the Power Cell at the top of the loop")
	_check(wrong == "", wrong)
	_check(sections.has("Loop Dynamo"), "no section banner for the Loop Dynamo: %s" % str(sections))

	# ---- boost pads: once per pass, only on the paint ------------------------------------------------------------
	var pad: Dictionary = (_pl["boost_pads"] as Array)[0]
	player.setup(track, float(pad["s0"]) - 12.0, float(pad["x"]))
	driver.default_lane = float(pad["x"])
	pad_hits.clear()
	var pads_before := int(race.stats_of(player)["pads"])
	var boosted := false
	ticks = 0
	while ticks < 120 * 4 and player.s < float(pad["s1"]) + 20.0:
		race.tick(DT)
		ticks += 1
		for ev: Array in pad_hits:
			if ev[0] == player and not boosted:
				boosted = true
				_check(int(ev[1]) == 0, "pad_hit named pad %d" % ev[1])
				_check(player.boost_kind == Kart.KIND_PAD and player.boost_factor >= player.tuning.pad_boost_factor - 1.0e-6,
						"on the pad: boost kind %s, factor %.2f" % [player.boost_kind, player.boost_factor])
				_check(absf(player.boost_time - player.tuning.pad_boost_time) < 0.02, "pad boost time %.2f" % player.boost_time)
	_check(boosted, "the pad at s = %.1f did not fire" % pad["s0"])
	_check(int(race.stats_of(player)["pads"]) == pads_before + 1, "one pass over a pad counted %d times" % (int(race.stats_of(player)["pads"]) - pads_before))
	# beside the pad: nothing
	var beside := float(pad["x"]) + float(pad["half_width"]) + RaceManager.PAD_MARGIN + 1.2
	player.setup(track, float(pad["s0"]) - 12.0, beside)
	driver.default_lane = beside
	pads_before = int(race.stats_of(player)["pads"])
	ticks = 0
	while ticks < 120 * 4 and player.s < float(pad["s1"]) + 20.0:
		race.tick(DT)
		ticks += 1
	_check(int(race.stats_of(player)["pads"]) == pads_before, "a kart %.1f m beside the pad got its boost" % beside)
	var rival_pads := 0
	for k: Kart in race.karts:
		if k != player:
			rival_pads += int(race.stats_of(k)["pads"])
	_check(rival_pads > 0, "no computer kart has hit a boost pad yet")

	# ---- restart mid-race, and back to the title ---------------------------------------------------------------------
	states.clear()
	race.start_race()
	_check(race.state == S.COUNTDOWN and race.race_time == 0.0 and race.clock == 0.0, "restart mid-race: state %d, time %.2f" % [race.state, race.race_time])
	_check(race.field.available_count() == nodes.size(), "restart: batteries not reset")
	for i in n:
		var k: Kart = race.karts[i]
		_check(k.pos.distance_to(grid[i]) < 1.0e-3 and k.control_locked and k.overdrive_charge == 0.0 and k.lap_times.is_empty(),
				"restart: %s is not reset on its grid slot" % k.display_name)
		_check(int(race.stats_of(k)["pads"]) == 0 and int(race.stats_of(k)["cells"]) == 0, "restart: %s kept its counters" % k.display_name)
	race.start_attract()
	_check(race.state == S.TITLE and race.driver_of(player) is AIDriver, "back to the title: state %d" % race.state)
	_check(states == [S.COUNTDOWN, S.TITLE], "restart then title: states %s" % str(states))

	hud.free()
	race.free()


# Compares every kart's meter with what the pickups of this tick should have done.
func _charge_mismatch(race: RaceManager, before: Array, taken: Array, already: String) -> String:
	if already != "":
		return already
	for i in race.karts.size():
		var k: Kart = race.karts[i]
		var add := 0.0
		for ev: Array in taken:
			if ev[0] == k:
				add += 0.30 if int(ev[2]) == 1 else 0.15
		if k.overdrive_active or float(before[i]) > k.overdrive_charge + 1.0e-9:
			continue                     # draining in Overdrive: not comparable
		var want := minf(float(before[i]) + add, 1.0)
		if absf(k.overdrive_charge - want) > 1.0e-9:
			return "%s: meter went %.4f -> %.4f on a tick where it took %.2f" % [k.display_name, before[i], k.overdrive_charge, add]
	return ""


# ---------------------------------------------------------------------------
# finish, results, the player's kart driving itself, an exact replay
# ---------------------------------------------------------------------------

func _test_finish_and_restart() -> void:
	var track := _track
	var race := _make_race()
	race.total_laps = 1
	var player := race.player
	var driver := ScriptDriver.new(player, track)
	race.set_player_driver(driver)
	var states: Array = []
	var finishes: Array = []
	var all_done := [0]
	race.state_changed.connect(func(st: int) -> void: states.append(st))
	race.kart_finished.connect(func(k: Kart, place: int) -> void: finishes.append([k, place]))
	race.all_finished.connect(func() -> void: all_done[0] += 1)

	# first run: record where everyone is 6 s after GO
	race.start_race()
	var ticks := 0
	while race.state == S.COUNTDOWN and ticks < 1200:
		race.tick(DT)
		ticks += 1
	for _i in 720:
		race.tick(DT)
	var first: Array = []
	for k: Kart in race.karts:
		first.append([k.s, k.x, k.speed, k.rank])

	# run to the player's finish
	ticks = 0
	while not player.finished and ticks < 120 * 120:
		race.tick(DT)
		ticks += 1
	_check(player.finished, "the scripted player did not finish one lap in 120 s (s = %.0f, respawns %d)" % [player.s, race.stats_of(player)["respawns"]])
	_check(race.state == S.FINISHED, "player home: state is %d" % race.state)
	_check(states == [S.COUNTDOWN, S.RACING, S.FINISHED], "states were %s" % str(states))
	var place := 0
	for ev: Array in finishes:
		if ev[0] == player:
			place = int(ev[1])
	_check(place >= 1 and place == player.rank, "kart_finished gave the player place %d, rank is %d" % [place, player.rank])
	_check(absf(race.race_time - player.finish_time) < 1.0e-9 and player.finish_time > 30.0, "finish time %.3f, race time %.3f" % [player.finish_time, race.race_time])
	_check(race.driver_of(player) is AIDriver, "after the finish the player's kart should drive itself")
	var time_at_finish := race.race_time
	var progress_at_finish := player.progress
	var was_everyone := race.everyone_finished
	for _i in 360:
		race.tick(DT)
	_check(player.progress - progress_at_finish > 60.0 and player.speed > 10.0,
			"after the finish the kart covered %.1f m in 3 s (speed %.1f)" % [player.progress - progress_at_finish, player.speed])
	_check(race.race_time == time_at_finish, "the player's clock kept running after the finish")
	if not was_everyone:
		_check(race.clock > time_at_finish + 2.9, "the race clock stopped while karts were still racing")
	_check(player.rank == place, "the player's place changed after finishing")

	# everyone home
	ticks = 0
	while not race.everyone_finished and ticks < 120 * 90:
		race.tick(DT)
		ticks += 1
	_check(race.everyone_finished and int(all_done[0]) == 1, "everyone_finished %s, all_finished fired %d times" % [str(race.everyone_finished), all_done[0]])
	_check(finishes.size() == race.karts.size(), "%d finish signals" % finishes.size())
	var rows := race.results()
	var prev := 0.0
	for i in rows.size():
		var row: Dictionary = rows[i]
		_check(int(row["place"]) == i + 1 and float(row["time"]) >= prev and float(row["best_lap"]) > 0.0 and bool(row["finished"]),
				"results row %d: %s" % [i, str(row)])
		prev = float(row["time"])
	var clock_done := race.clock
	for _i in 120:
		race.tick(DT)
	_check(race.clock == clock_done, "the clock runs on after everyone has finished")

	# restart: the same race again, tick for tick
	race.start_race()
	_check(race.state == S.COUNTDOWN and not player.finished and player.lap_times.is_empty() and race.finish_order.is_empty(),
			"restart after the finish did not reset the race")
	_check(race.driver_of(player) == driver, "restart: the player's own driver should be back in charge")
	ticks = 0
	while race.state == S.COUNTDOWN and ticks < 1200:
		race.tick(DT)
		ticks += 1
	for _i in 720:
		race.tick(DT)
	var replay_ok := true
	for i in race.karts.size():
		var k: Kart = race.karts[i]
		if [k.s, k.x, k.speed, k.rank] != first[i]:
			replay_ok = false
			_check(false, "restart is not a replay: %s is at %s, was at %s" % [k.display_name, str([k.s, k.x, k.speed, k.rank]), str(first[i])])
			break
	_check(replay_ok, "restart did not replay the first 6 seconds exactly")
	race.free()


# FrameMeter measures the time between its own calls. The delta that _process gets is
# snapped to whole physics steps by the engine near the physics rate: fed with it, the
# meter reported a median of exactly 8.33 ms for frames that took 4.4 ms.
func _test_frame_meter() -> void:
	var meter := FrameMeter.new(null, 0.0)
	meter.sample(0.5)                  # the first call only starts the clock
	for _i in 40:
		OS.delay_usec(2000)
		meter.sample(0.5)              # a nonsense delta: it must not be believed
	print("  frame meter: 40 frames 2 ms apart, each reported to it as 500 ms: avg %.2f ms, median %.2f ms, worst %.2f ms" % [
			meter.frame_ms(), meter.percentile_ms(0.5), meter.worst_frame * 1000.0])
	_check(meter.frames == 40, "frame meter: %d frames counted, want 40" % meter.frames)
	_check(meter.frame_ms() > 1.5 and meter.frame_ms() < 30.0, "frame meter: average %.2f ms for frames 2 ms apart" % meter.frame_ms())
	_check(meter.percentile_ms(0.5) > 1.5 and meter.percentile_ms(0.5) < 30.0, "frame meter: median %.2f ms for frames 2 ms apart" % meter.percentile_ms(0.5))
	_check(meter.worst_frame < 0.4, "frame meter: worst frame %.0f ms: it believed the delta it was given" % (meter.worst_frame * 1000.0))
