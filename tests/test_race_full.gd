extends SceneTree
## A whole race, headless: the six karts of RaceRoster (VOLT on its autopilot) run three
## laps of Coilspire Circuit through RaceManager.tick() and nothing else.
##
## Asserts: everyone finishes; best laps between 35 and 90 s; no kart respawns more than
## 3 times; several karts collect batteries; Overdrive and all three drift stages get
## used; ranks are a permutation of 1..6 on every tick; every section of the lap is
## driven on the road by every kart on every lap, and karts are in the air only over the
## Spark Gap; the same seed gives the identical race twice.

const DT := 1.0 / 120.0
const LAPS := 3
const SEED := 7

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# Runs one race to the end. Returns everything the checks and the table need.
func _run(track: TrackPath, pl: Dictionary, feat: Dictionary, seed_value: int, strict: bool) -> Dictionary:
	var race := RaceManager.new()
	race.race_seed = seed_value
	race.total_laps = LAPS
	race.setup(track, pl)
	race.spawn_field(null, false)
	race.player_autopilot = true
	var n := race.karts.size()
	var out := {"finished": false, "ticks": 0, "rows": [], "bad_rank": "", "bad_air": "", "bad_state": "",
			"finish_signals": [], "lap_signals": 0, "states": [], "beats": [], "od_where": {}, "sections_seen": {},
			"taken": 0, "respawned_batteries": 0}
	race.state_changed.connect(func(st: int) -> void: (out["states"] as Array).append(st))
	race.countdown_beat.connect(func(b: int) -> void: (out["beats"] as Array).append(b))
	race.kart_finished.connect(func(k: Kart, place: int) -> void: (out["finish_signals"] as Array).append([k.display_name, place]))
	race.lap_completed.connect(func(_k: Kart, _lap: int, _t: float) -> void: out["lap_signals"] += 1)
	race.battery_taken.connect(func(_k: Kart, _i: int, _kind: int) -> void: out["taken"] += 1)
	race.battery_respawned.connect(func(_i: int) -> void: out["respawned_batteries"] += 1)
	for k: Kart in race.karts:
		k.overdrive_started.connect(func() -> void:
			var sec := track.section_of(k.s)
			(out["od_where"] as Dictionary)[sec] = int((out["od_where"] as Dictionary).get(sec, 0)) + 1)
	race.start_race()

	# where a kart may be in the air: from the lip of the Spark Gap to the end of the run-out
	var air_from: float = float(feat["gap"]) - 2.0
	var air_to: float = float(feat["landing_out"]) + 30.0
	var seen: Dictionary = out["sections_seen"]          # "name lap section" -> grounded ticks
	var ticks := 0
	var limit := 120 * 130 * LAPS
	var ranks := PackedInt32Array()
	ranks.resize(n)
	while not race.everyone_finished and ticks < limit:
		race.tick(DT)
		ticks += 1
		if not strict:
			continue
		ranks.fill(0)
		for k: Kart in race.karts:
			if k.rank >= 1 and k.rank <= n:
				ranks[k.rank - 1] += 1
			if race.state == RaceManager.State.COUNTDOWN:
				if absf(k.speed) > 1.0e-6 and out["bad_state"] == "":
					out["bad_state"] = "%s moved during the countdown" % k.display_name
				continue
			if not (k.pos.is_finite() and k.vel.is_finite()) and out["bad_state"] == "":
				out["bad_state"] = "%s has a non-finite state at tick %d" % [k.display_name, ticks]
			if k.grounded:
				if not k.finished and k.lap >= 1:
					var key := "%s %d %s" % [k.display_name, k.lap, track.section_of(k.s)]
					seen[key] = int(seen.get(key, 0)) + 1
			elif not k.respawning and out["bad_air"] == "" and (k.s < air_from or k.s > air_to):
				out["bad_air"] = "%s is in the air at s = %.1f (%s), h = %.2f, lap %d" % [k.display_name, k.s, track.section_of(k.s), k.h, k.lap]
		for i in n:
			if ranks[i] != 1 and out["bad_rank"] == "":
				var txt := ""
				for k: Kart in race.karts:
					txt += "%s=%d " % [k.display_name, k.rank]
				out["bad_rank"] = "tick %d: ranks are not a permutation of 1..%d: %s" % [ticks, n, txt]
	out["ticks"] = ticks
	out["finished"] = race.everyone_finished
	out["clock"] = race.clock
	out["race_time"] = race.race_time
	out["final_state"] = int(race.state)
	out["results"] = race.results()
	for k: Kart in race.karts:
		var st := race.stats_of(k)
		var best := 1.0e9
		for lt: float in k.lap_times.slice(0, LAPS):
			best = minf(best, lt)
		(out["rows"] as Array).append({"name": k.display_name, "rank": k.rank, "finished": k.finished, "time": k.finish_time,
				"best": best, "laps": k.lap_times.slice(0, LAPS), "respawns": int(st["respawns"]), "falls": int(st["falls"]),
				"walls": int(st["wall_hits"]), "bumps": int(st["bumps"]), "cells": int(st["cells"]), "power": int(st["power_cells"]),
				"pads": int(st["pads"]), "overdrives": int(st["overdrives"]), "boosts": (st["boosts"] as Array).duplicate(),
				"jumps": int(st["jumps"]), "landings": int(st["landings"]), "skill": race.ai_of(k).skill,
				"pace": k.tuning.top_speed / RaceRoster.BASE_TOP_SPEED, "is_player": k.is_player, "progress": k.progress})
	race.free()
	return out


func _initialize() -> void:
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var feat := Level.make_features()
	var n := RaceRoster.entries().size()

	var t0 := Time.get_ticks_msec()
	var a := _run(track, pl, feat, SEED, true)
	var ms := Time.get_ticks_msec() - t0
	var rows: Array = a["rows"]
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["rank"]) < int(y["rank"]))

	print("  Coilspire Circuit, %.1f m, %d laps, seed %d: %.1f s of racing simulated in %.1f s (%d ticks)"
			% [track.length, LAPS, SEED, a["clock"], ms / 1000.0, a["ticks"]])
	print("  pos  kart   skill  pace   finish    best lap   laps                       respawns  rails  bumps  Cells  Power  pads  Overdrives  SPARK/SURGE/PLASMA")
	for r: Dictionary in rows:
		var laps_txt := ""
		for lt: float in r["laps"]:
			laps_txt += "%6.2f " % lt
		print("  %d    %-6s %.2f   %.3f  %7.2f   %6.2f     %-26s %4d      %3d    %3d    %3d    %3d   %3d      %2d        %s"
				% [r["rank"], r["name"], r["skill"], r["pace"], r["time"], r["best"], laps_txt, r["respawns"], r["walls"], r["bumps"],
				r["cells"], r["power"], r["pads"], r["overdrives"], str(r["boosts"])])
	print("  Overdrive fired in: %s" % str(a["od_where"]))
	print("  batteries taken %d, respawned %d" % [a["taken"], a["respawned_batteries"]])

	# ---- everyone finishes, sane times ---------------------------------------------------
	_check(a["finished"], "not everyone finished within %d ticks" % a["ticks"])
	_check(rows.size() == n and n == 6, "expected six karts, got %d" % rows.size())
	var collectors := 0
	var od_users := 0
	var od_total := 0
	var stage_total := [0, 0, 0]
	var cells := 0
	var power := 0
	var prev_time := 0.0
	for r: Dictionary in rows:
		var who: String = r["name"]
		_check(r["finished"], "%s did not finish" % who)
		_check(float(r["best"]) >= 35.0 and float(r["best"]) <= 90.0, "%s: best lap %.2f s is outside 35..90" % [who, r["best"]])
		_check((r["laps"] as Array).size() == LAPS, "%s: %d lap times" % [who, (r["laps"] as Array).size()])
		_check(int(r["respawns"]) <= 3, "%s respawned %d times" % [who, r["respawns"]])
		_check(int(r["jumps"]) >= LAPS and int(r["landings"]) >= LAPS, "%s: %d jumps and %d landings in %d laps" % [who, r["jumps"], r["landings"], LAPS])
		_check(int(r["pads"]) >= 3 * LAPS, "%s hit only %d boost pads" % [who, r["pads"]])
		_check(int(r["walls"]) <= 6, "%s hit the rails %d times" % [who, r["walls"]])
		_check(float(r["time"]) >= prev_time, "%s (place %d) has a finish time before the kart ahead" % [who, r["rank"]])
		prev_time = float(r["time"])
		# lap times add up to the finish time (the last lap ends on the finishing tick)
		var total := 0.0
		for lt: float in r["laps"]:
			total += lt
		_check(absf(total - float(r["time"])) < 0.02, "%s: laps add up to %.3f, finish time %.3f" % [who, total, r["time"]])
		if int(r["cells"]) + int(r["power"]) > 0:
			collectors += 1
		if int(r["overdrives"]) > 0:
			od_users += 1
		od_total += int(r["overdrives"])
		cells += int(r["cells"])
		power += int(r["power"])
		for i in 3:
			stage_total[i] += int((r["boosts"] as Array)[i])

	# ---- batteries, Overdrive, drift stages ------------------------------------------------
	_check(collectors >= 4, "only %d karts collected batteries" % collectors)
	_check(cells >= 12 and power >= 3, "only %d Cells and %d Power Cells were collected" % [cells, power])
	_check(int(a["taken"]) == cells + power, "battery_taken fired %d times for %d batteries" % [a["taken"], cells + power])
	_check(int(a["respawned_batteries"]) >= int(a["taken"]) - pl["batteries"].size(), "batteries did not come back")
	_check(od_users >= 3, "only %d karts used Overdrive (%d times in all)" % [od_users, od_total])
	_check(stage_total[0] > 0 and stage_total[1] > 0 and stage_total[2] > 0,
			"drift boosts by stage were %s: every stage must be used" % str(stage_total))
	print("  drift boosts in all: SPARK %d, SURGE %d, PLASMA %d; Overdrive %d times by %d karts"
			% [stage_total[0], stage_total[1], stage_total[2], od_total, od_users])

	# ---- per-tick invariants -----------------------------------------------------------------
	_check(a["bad_rank"] == "", a["bad_rank"])
	_check(a["bad_air"] == "", a["bad_air"])
	_check(a["bad_state"] == "", a["bad_state"])
	var seen: Dictionary = a["sections_seen"]
	var missing := PackedStringArray()
	for r: Dictionary in rows:
		for lap in range(1, LAPS + 1):
			for sec: Dictionary in pl["sections"]:
				if int(seen.get("%s %d %s" % [r["name"], lap, sec["mark"]], 0)) < 20:
					missing.append("%s lap %d %s" % [r["name"], lap, sec["mark"]])
	_check(missing.is_empty(), "sections not driven on the road: %s" % ", ".join(missing.slice(0, 6)))

	# ---- flow and signals ----------------------------------------------------------------------
	_check(a["states"] == [RaceManager.State.COUNTDOWN, RaceManager.State.RACING, RaceManager.State.FINISHED],
			"states were %s" % str(a["states"]))
	_check(a["beats"] == [3, 2, 1, 0], "countdown beats were %s" % str(a["beats"]))
	_check(int(a["lap_signals"]) >= n * LAPS, "lap_completed fired %d times" % a["lap_signals"])
	var fin: Array = a["finish_signals"]
	_check(fin.size() == n, "kart_finished fired %d times" % fin.size())
	for i in fin.size():
		_check(int(fin[i][1]) == i + 1, "kart_finished places out of order: %s" % str(fin))
		if i < rows.size():
			_check(str(fin[i][0]) == str(rows[i]["name"]), "finish order and final ranks disagree at place %d" % (i + 1))
	var res: Array = a["results"]
	_check(res.size() == n, "results() has %d rows" % res.size())
	var players := 0
	for i in res.size():
		_check(int(res[i]["place"]) == i + 1, "results() row %d has place %d" % [i, res[i]["place"]])
		_check(float(res[i]["time"]) > 0.0 and float(res[i]["best_lap"]) > 0.0, "results() row %d has no time" % i)
		if bool(res[i]["is_player"]):
			players += 1
			_check(absf(float(res[i]["time"]) - float(a["race_time"])) < 1.0e-6, "race_time is not the player's finish time")
	_check(players == 1, "results() marks %d rows as the player" % players)

	# ---- the computer karts are a spread --------------------------------------------------------
	var rivals: Array = rows.filter(func(r: Dictionary) -> bool: return not bool(r["is_player"]))
	var spread := float(rivals[rivals.size() - 1]["time"]) - float(rivals[0]["time"])
	_check(spread > 8.0, "first and last computer kart finished only %.1f s apart" % spread)
	print("  computer karts finished %.1f s apart" % spread)

	# ---- same seed, same race -----------------------------------------------------------------------
	var b := _run(track, pl, feat, SEED, false)
	var brows: Array = b["rows"]
	brows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["rank"]) < int(y["rank"]))
	var same: bool = int(a["ticks"]) == int(b["ticks"]) and rows.size() == brows.size()
	if same:
		for i in rows.size():
			var x: Dictionary = rows[i]
			var y: Dictionary = brows[i]
			if x["name"] != y["name"] or x["time"] != y["time"] or x["laps"] != y["laps"] or x["progress"] != y["progress"] \
					or x["cells"] != y["cells"] or x["power"] != y["power"] or x["overdrives"] != y["overdrives"] \
					or x["boosts"] != y["boosts"] or x["walls"] != y["walls"] or x["pads"] != y["pads"]:
				same = false
				_check(false, "same seed, different race: %s vs %s" % [str(x), str(y)])
				break
	_check(same, "two runs with seed %d differ (%d vs %d ticks)" % [SEED, a["ticks"], b["ticks"]])
	var c := _run(track, pl, feat, SEED + 1, false)
	var differs := false
	for r: Dictionary in c["rows"]:
		for x: Dictionary in rows:
			if x["name"] == r["name"] and x["time"] != r["time"]:
				differs = true
	_check(c["finished"], "seed %d: not everyone finished" % (SEED + 1))
	_check(differs, "another seed gave the identical race")
	print("  seed %d again: identical = %s; seed %d: different = %s" % [SEED, str(same), SEED + 1, str(differs)])

	if _fails.is_empty():
		print("TEST race_full: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_full: FAIL %d checks" % _fails.size())
		quit(1)
