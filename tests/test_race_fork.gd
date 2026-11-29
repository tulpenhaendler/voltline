extends SceneTree
## A race on a road that forks (DESIGN.md section 12), headless, on DemoFork: the six
## karts of RaceRoster run three laps through RaceManager.tick() and nothing else, on
## placements made here (batteries and a boost pad on each branch, a Power Cell in
## mid-air over the gap of the alt branch, a name for each branch).
##
##   - everyone finishes, after three laps of the MAIN lap, whichever branches they took;
##     both branches are used; lap times add up to the finish time
##   - a battery or a pad of the alt branch is only ever met by a kart on the alt lap, one
##     of the main lap only by a kart on the main lap, and every battery that is taken is
##     within reach of the kart that takes it (so none because s jumps at a change of lap)
##   - ranks are a permutation on every tick and move one place at a time; progress
##     moves less than 3 m a tick and never back (respawns excepted)
##   - no two karts sit on top of each other for 0.3 s, wherever they are; karts side by
##     side on different laps where the two roads overlap bump, karts on different
##     branches do not
##   - the same seed replays tick for tick; with alt_share 0 for everyone nobody changes lap
##   - the player's sections: the alt branch has its own name, announced once per lap
##     when the player takes it (autopilot, and a ScriptDriver whose steps reach onto the
##     alt lap), and the main branch's when it does not; a player who weaves across the
##     line between the roads before the gore is told one name, the one it ends up on
##   - the computer drivers' battery lists: the main lap's without the alt branch's, each
##     alt lap's with its own and the shared road's (at its own s), none of the main branch
##
##   godot --headless --path . --script res://tests/test_race_fork.gd

const DT := 1.0 / 120.0
const LAPS := 3
const SEED := 5
const QA := preload("res://tests/kart_fuzz_lib.gd")

const NAMES := {"start": "Start Straight", "turn_1": "Turn One", "back": "Back Straight", "fork": "Low Road", "fork_alt": "High Road",
		"rejoin": "Rejoin", "turn_2": "Turn Two", "home": "Home Straight"}
# batteries, by index
const B_FRONT := 0
const B_TURN := 1
const B_MAIN_CELL := 2
const B_MAIN_POWER := 3
const B_ALT_CELL := 4
const B_ALT_AIR := 5
const B_ALT_ROOF := 6
const B_AFTER := 7
const B_HOME := 8
# pads, by index
const P_MAIN := 0
const P_ALT := 1
const P_HOME := 2

var _fails: PackedStringArray = PackedStringArray()
var _main: TrackPath
var _alt: TrackPath
var _f: TrackFork
var _pl: Dictionary


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# What a level's layout would give for DemoFork.
func _placements() -> Dictionary:
	var t := _main
	var f := _f
	var gap: Dictionary = _alt.gaps()[0]
	var gap_mid := (float(gap["s0"]) + float(gap["s1"])) * 0.5
	var batteries: Array[Dictionary] = [
		{"s": 60.0, "x": 0.0, "h": 0.9, "kind": 0, "where": "start"},
		{"s": 180.0, "x": -3.0, "h": 0.9, "kind": 0, "where": "turn_1"},
		{"s": f.gore_main + 50.0, "x": 2.0, "h": 0.9, "kind": 0, "where": "fork"},
		{"s": f.gore_main + 85.0, "x": -2.5, "h": 1.25, "kind": 1, "where": "fork"},
		{"s": f.gore_alt + 30.0, "x": 2.0, "h": 0.9, "kind": 0, "where": "fork_alt", "fork": 0},
		{"s": gap_mid, "x": 0.0, "h": 0.3, "kind": 1, "where": "fork_alt", "fork": 0},
		{"s": float(gap["s1"]) + 24.0, "x": -2.0, "h": 0.9, "kind": 0, "where": "fork_alt", "fork": 0},
		{"s": f.merge_main + 12.0, "x": 0.0, "h": 0.9, "kind": 0, "where": "fork"},
		{"s": float(t.marks["home"]) + 50.0, "x": 0.0, "h": 0.9, "kind": 0, "where": "home"},
	]
	var pads: Array[Dictionary] = [
		{"s0": f.gore_main + 20.0, "s1": f.gore_main + 32.0, "x": 0.0, "half_width": 3.0, "where": "fork"},
		{"s0": f.gore_alt + 8.0, "s1": f.gore_alt + 20.0, "x": 0.0, "half_width": 3.0, "where": "fork_alt", "fork": 0},
		{"s0": float(t.marks["home"]) + 14.0, "s1": float(t.marks["home"]) + 26.0, "x": 0.0, "half_width": 3.0, "where": "home"},
	]
	var slots: Array[Dictionary] = []
	for i in 8:
		slots.append({"s": t.length - 8.0 - 7.0 * i, "x": -3.5 if i % 2 == 0 else 3.5})
	var sections: Array[Dictionary] = []
	var marks := t.sorted_marks()
	for i in marks.size():
		var mark: String = marks[i]["name"]
		var s1: float = t.length if i + 1 >= marks.size() else float(t.marks[marks[i + 1]["name"]])
		sections.append({"name": NAMES[mark], "mark": mark, "s0": float(t.marks[mark]), "s1": s1})
	return {"batteries": batteries, "boost_pads": pads, "grid_slots": slots, "sections": sections, "section_names": NAMES}


func _lap_of(item: Dictionary) -> TrackPath:
	return _alt if int(item.get("fork", -1)) == 0 else _main


static func _fork_index(k: Kart) -> int:
	return -1 if k.fork == null else k.fork.index


# Runs one race to the end. `shares`: alt_share for every driver (< 0: each driver's own),
# `player_share`: for the player's autopilot alone (< 0: as the others). Returns what the
# checks need; the per-tick invariants are checked when `strict` is set.
func _run(seed_value: int, strict: bool, shares: float = -1.0, player_share: float = -1.0) -> Dictionary:
	var race := RaceManager.new()
	race.race_seed = seed_value
	race.total_laps = LAPS
	race.section_laps = LAPS
	race.setup(_main, _pl)
	race.spawn_field(null, false)
	race.player_autopilot = true
	var n := race.karts.size()
	var out := {"finished": false, "ticks": 0, "rows": [], "bad": [], "hashes": PackedInt64Array(), "sections": [], "taken": {},
			"pads": {}, "bumps": 0, "cross_bumps": 0, "finish_progress": {}, "finish_alt": {}, "finish_changes": {}, "max_step": 0.0, "min_step": 0.0,
			"finish_driven": {}}
	# passes of the alt branch as driven: entries into the railed part of the branch (gore to
	# join) while on the alt lap; rails keep a kart from changing lap in there
	var driven: Dictionary = {}          # kart -> passes
	var on_branch: Dictionary = {}       # kart -> on the railed alt branch last tick
	var bad: Array = out["bad"]
	var respawned: Dictionary = {}       # kart -> true, this tick
	var switched: Dictionary = {}
	var takes: Array = []                # [kart, index] of this tick
	race.section_entered.connect(func(nm: String) -> void: (out["sections"] as Array).append(nm))
	race.battery_taken.connect(func(k: Kart, index: int, _kind: int) -> void:
		takes.append([k, index])
		var key := "%d %s" % [index, "alt" if k.fork != null else "main"]
		(out["taken"] as Dictionary)[key] = int((out["taken"] as Dictionary).get(key, 0)) + 1
		# only a kart on the battery's own lap
		if race.field.fork_of(index) != _fork_index(k) and bad.size() < 8:
			bad.append("battery %d (lap %d) was taken by %s on lap %d at s = %.1f" % [index, race.field.fork_of(index), k.display_name, _fork_index(k), k.s]))
	race.pad_hit.connect(func(k: Kart, index: int) -> void:
		var key := "%d %s" % [index, "alt" if k.fork != null else "main"]
		(out["pads"] as Dictionary)[key] = int((out["pads"] as Dictionary).get(key, 0)) + 1
		var pad: Dictionary = _pl["boost_pads"][index]
		if int(pad.get("fork", -1)) != _fork_index(k) and bad.size() < 8:
			bad.append("pad %d (lap %d) was hit by %s on lap %d at s = %.1f" % [index, int(pad.get("fork", -1)), k.display_name, _fork_index(k), k.s]))
	race.karts_bumped.connect(func(a: Kart, b: Kart, _strength: float) -> void:
		out["bumps"] += 1
		if a.fork != b.fork:
			out["cross_bumps"] += 1)
	# at the finish: the karts drive on (a cool-down lap, through the fork again) until the last one is home
	race.kart_finished.connect(func(k: Kart, _place: int) -> void:
		(out["finish_progress"] as Dictionary)[k.display_name] = k.progress
		(out["finish_alt"] as Dictionary)[k.display_name] = int(race.stats_of(k)["alt_laps"])
		(out["finish_changes"] as Dictionary)[k.display_name] = int(race.stats_of(k)["lap_changes"])
		(out["finish_driven"] as Dictionary)[k.display_name] = int(driven.get(k, 0)))
	for k: Kart in race.karts:
		k.respawned.connect(func() -> void: respawned[k] = true)
		k.lap_switched.connect(func(_fk: TrackFork, _to_alt: bool) -> void: switched[k] = true)
	race.start_race()
	if shares >= 0.0:
		for k: Kart in race.karts:
			race.ai_of(k).alt_share = shares
	if player_share >= 0.0:
		race.ai_of(race.player).alt_share = player_share

	var ticks := 0
	var limit := 120 * 60 * LAPS
	var rank_count := PackedInt32Array()
	rank_count.resize(n)
	var prev_rank := PackedInt32Array()
	var prev_progress := PackedFloat64Array()
	for k: Kart in race.karts:
		prev_rank.append(k.rank)
		prev_progress.append(k.progress)
	var close: Dictionary = {}           # pair -> ticks in a row closer than 1.2 m
	var hashes: PackedInt64Array = out["hashes"]
	while not race.everyone_finished and ticks < limit:
		respawned.clear()
		switched.clear()
		takes.clear()
		race.tick(DT)
		ticks += 1
		for k: Kart in race.karts:
			var on := k.fork != null and k.s >= k.fork.gore_alt and k.s < k.fork.join_alt
			if on and not bool(on_branch.get(k, false)):
				driven[k] = int(driven.get(k, 0)) + 1
			on_branch[k] = on
		if ticks % 10 == 0:
			var state: Array = []
			for k: Kart in race.karts:
				state.append_array([k.s, k.x, k.speed, k.fork != null])
			hashes.append(hash(state))
		if not strict:
			continue
		# ---- a battery is taken from where it is ---------------------------------------------
		for tk: Array in takes:
			var k: Kart = tk[0]
			var item: Dictionary = _pl["batteries"][int(tk[1])]
			var at := _lap_of(item).to_world(item["s"], item["x"], item["h"])
			var body := k.pos + k.up_dir * BatteryField.BODY_H
			if body.distance_to(at) > 3.6 and bad.size() < 8:
				bad.append("tick %d: %s took battery %d from %.1f m away (lap change this tick: %s)" % [ticks, k.display_name, tk[1],
						body.distance_to(at), str(switched.has(k))])
		# ---- ranks ------------------------------------------------------------------------------
		rank_count.fill(0)
		for i in n:
			var k: Kart = race.karts[i]
			if k.rank >= 1 and k.rank <= n:
				rank_count[k.rank - 1] += 1
			if respawned.is_empty() and absi(k.rank - prev_rank[i]) > 1 and bad.size() < 8:
				bad.append("tick %d: %s went from place %d to %d in one tick" % [ticks, k.display_name, prev_rank[i], k.rank])
			prev_rank[i] = k.rank
			# ---- progress ---------------------------------------------------------------------
			var step := k.progress - prev_progress[i]
			prev_progress[i] = k.progress
			if not respawned.has(k):
				out["max_step"] = maxf(out["max_step"], step)
				out["min_step"] = minf(out["min_step"], step)
				if (step > 3.0 or step < -1.0) and bad.size() < 8:
					bad.append("tick %d: %s's progress moved %.2f m in one tick (s = %.1f, lap change: %s)" % [ticks, k.display_name, step, k.s, str(switched.has(k))])
			if not (k.pos.is_finite() and k.vel.is_finite() and is_finite(k.progress)) and bad.size() < 8:
				bad.append("tick %d: %s has a non-finite state" % [ticks, k.display_name])
		for i in n:
			if rank_count[i] != 1 and bad.size() < 8:
				bad.append("tick %d: ranks are not a permutation of 1..%d" % [ticks, n])
		# ---- nobody sits inside anybody -------------------------------------------------------
		for i in n:
			var a: Kart = race.karts[i]
			for j in range(i + 1, n):
				var b: Kart = race.karts[j]
				var key := i * 8 + j
				if a.respawning or b.respawning or a.pos.distance_squared_to(b.pos) >= 1.44:
					close.erase(key)
					continue
				close[key] = int(close.get(key, 0)) + 1
				if int(close[key]) == 37 and bad.size() < 8:
					bad.append("tick %d: %s and %s have been within 1.2 m of each other for 0.3 s (laps %d and %d, s = %.1f)" % [ticks,
							a.display_name, b.display_name, _fork_index(a), _fork_index(b), a.lap_s])
	out["ticks"] = ticks
	out["finished"] = race.everyone_finished
	out["clock"] = race.clock
	for k: Kart in race.karts:
		var st := race.stats_of(k)
		var total := 0.0
		for lt: float in k.lap_times.slice(0, LAPS):
			total += lt
		(out["rows"] as Array).append({"name": k.display_name, "rank": k.rank, "finished": k.finished, "time": k.finish_time,
				"laps": k.lap_times.slice(0, LAPS), "lap_sum": total, "alt_laps": int((out["finish_alt"] as Dictionary).get(k.display_name, -1)),
				"lap_changes": int((out["finish_changes"] as Dictionary).get(k.display_name, -1)),
				"driven": int((out["finish_driven"] as Dictionary).get(k.display_name, -1)),
				"falls": int(st["falls"]), "respawns": int(st["respawns"]), "walls": int(st["wall_hits"]), "bumps": int(st["bumps"]),
				"cells": int(st["cells"]), "power": int(st["power_cells"]), "pads": int(st["pads"]), "jumps": int(st["jumps"]),
				"landings": int(st["landings"]), "analyses": race.ai_of(k).analyses, "is_player": k.is_player})
	race.free()
	return out


func _initialize() -> void:
	_main = DemoFork.build()
	_f = DemoFork.fork()
	_alt = _f.alt
	_pl = _placements()
	_test_field()
	_test_pickup_lists()
	_test_race()
	_test_sections()
	_test_script_driver()
	_test_weave()
	_test_bumps()
	if _fails.is_empty():
		print("TEST race_fork: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_fork: FAIL %d checks" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# BatteryField on two laps
# ---------------------------------------------------------------------------

func _test_field() -> void:
	var field := BatteryField.new()
	field.setup(_main, _pl["batteries"])
	var items := field.items
	_check(items.size() == 9 and int(items[B_ALT_AIR]["fork"]) == 0 and int(items[B_MAIN_CELL]["fork"]) == -1 and field.fork_of(B_ALT_ROOF) == 0
			and field.fork_of(B_FRONT) == -1, "field: items keep the lap they are on in \"fork\" (-1 the main lap)")
	# a kart at the very place of a battery, on the battery's lap and on the other one
	for i in items.size():
		var it: Dictionary = items[i]
		var own := int(it["fork"])
		var other := -1 if own == 0 else 0
		var s: float = it["s"]
		_check(field.find_hit(s, s - 0.3, it["x"], float(it["h"]) - BatteryField.BODY_H, PackedByteArray(), own) == i,
				"field: battery %d is not found by a kart at its place on its own lap" % i)
		var got := field.find_hit(s, s - 0.3, it["x"], float(it["h"]) - BatteryField.BODY_H, PackedByteArray(), other)
		_check(got != i, "field: battery %d of lap %d was found by a kart on lap %d" % [i, own, other])
	# the wrap is the lap's own: just before the line of the alt lap, a battery just after it
	var wrap := BatteryField.new()
	wrap.setup(_main, [{"s": 0.5, "x": 0.0, "h": 0.9, "kind": 0, "fork": 0}, {"s": 0.5, "x": 0.0, "h": 0.9, "kind": 0}])
	_check(wrap.find_hit(_alt.length - 0.6, _alt.length - 0.9, 0.0, 0.3, PackedByteArray(), 0) == 0, "field: the alt lap's battery across its own line was not found")
	_check(wrap.find_hit(_main.length - 0.6, _main.length - 0.9, 0.0, 0.3) == 1, "field: the main lap's battery across the line was not found")
	_check(wrap.find_hit(_alt.length - 0.6, _alt.length - 0.9, 0.0, 0.3) != 1 or _alt.length - _main.length < 2.0,
			"field: s near the end of the alt lap matched a battery at the start of the main lap (%.1f m apart)" % (_alt.length - _main.length))
	# a fork that is not there: the battery is on the main lap
	var odd := BatteryField.new()
	odd.setup(_main, [{"s": 50.0, "x": 0.0, "h": 0.9, "kind": 0, "fork": 7}])
	_check(odd.fork_of(0) == -1 and odd.find_hit(50.0, 49.7, 0.0, 0.3) == 0, "field: a battery of a fork the track does not have should be on the main lap")


# ---------------------------------------------------------------------------
# what the computer drivers are given to steer for
# ---------------------------------------------------------------------------

func _test_pickup_lists() -> void:
	var race := RaceManager.new()
	race.race_seed = SEED
	race.setup(_main, _pl)
	race.spawn_field(null, false)
	race.start_race()
	var ai := race.ai_of(race.player)            # appetite 1: every battery is on its list
	var batteries: Array = _pl["batteries"]
	# the main lap: an entry for every battery, those of the alt lap never there
	var main_list: Array = ai._pickups
	_check(main_list.size() == batteries.size(), "pickups: the main lap's list has %d entries for %d batteries" % [main_list.size(), batteries.size()])
	for i in mini(main_list.size(), batteries.size()):
		var on_alt := int((batteries[i] as Dictionary).get("fork", -1)) == 0
		_check(bool(main_list[i]["available"]) == (not on_alt), "pickups: battery %d (%s lap) is %s on the main lap's list" % [
				i, "alt" if on_alt else "main", "available" if bool(main_list[i]["available"]) else "not available"])
	# the alt lap: its own batteries where they are, the shared road's at this lap's s, none of the main branch
	_check(ai._alt_pickups.size() == 1, "pickups: %d alt-lap lists for one fork" % ai._alt_pickups.size())
	var alt_list: Array = ai._alt_pickups[0] if ai._alt_pickups.size() == 1 else []
	var got: Dictionary = {}
	for p: Dictionary in alt_list:
		got[int(p["index"])] = p
	for i in batteries.size():
		var b: Dictionary = batteries[i]
		var on_alt := int(b.get("fork", -1)) == 0
		var on_main_branch := not on_alt and _f.main_on_branch(float(b["s"]))
		_check(got.has(i) == (not on_main_branch), "pickups: battery %d is %s the alt lap's list" % [i, "on" if got.has(i) else "not on"])
		if got.has(i) and not on_main_branch:
			var want_s: float = float(b["s"]) if on_alt else _f.to_alt(float(b["s"]))
			var at := _alt.to_world(float(got[i]["s"]), float(got[i]["x"]), float(b["h"]))
			var real := _lap_of(b).to_world(b["s"], b["x"], b["h"])
			_check(absf(float(got[i]["s"]) - want_s) < 1.0e-3 and at.distance_to(real) < 0.05 and bool(got[i]["available"]),
					"pickups: battery %d is at s = %.2f on the alt lap's list (want %.2f), %.2f m from where it is" % [i, got[i]["s"], want_s, at.distance_to(real)])
	# a battery that is taken is gone from every list it is on (the lists are brought up
	# to date when a kart next takes one: the leader, of the Cell on the start straight)
	var taken := PackedInt32Array()
	race.battery_taken.connect(func(_k: Kart, index: int, _kind: int) -> void: taken.append(index))
	var ticks := 0
	var by_hand := false
	while taken.is_empty() and ticks < 120 * 20:
		race.tick(DT)
		ticks += 1
		if not by_hand and (race.karts[0] as Kart).progress > 30.0:
			by_hand = true                       # (a second before the leader gets to that Cell: taken batteries are back after 6 s)
			race.field.take(B_HOME)
			race.field.take(B_ALT_ROOF)
	_check(not taken.is_empty() and got.has(B_HOME) and got.has(B_ALT_ROOF) and got.has(B_ALT_AIR) and not bool(main_list[B_HOME]["available"])
			and not bool(got[B_HOME]["available"]) and not bool(got[B_ALT_ROOF]["available"]) and bool(got[B_ALT_AIR]["available"]),
			"pickups: taken batteries should be gone from the main lap's list and the alt lap's (first taken in the race: %s)" % str(taken))
	race.free()


# ---------------------------------------------------------------------------
# the race
# ---------------------------------------------------------------------------

func _test_race() -> void:
	var t0 := Time.get_ticks_msec()
	var a := _run(SEED, true)
	var ms := Time.get_ticks_msec() - t0
	var rows: Array = a["rows"]
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["rank"]) < int(y["rank"]))
	print("  DemoFork, main lap %.1f m, alt lap %.1f m, %d laps, seed %d: %.1f s of racing simulated in %.1f s (%d ticks)"
			% [_main.length, _alt.length, LAPS, SEED, a["clock"], ms / 1000.0, a["ticks"]])
	print("  pos  kart    finish   laps                    alt laps  lap changes  falls  respawns  rails  bumps  Cells  Power  pads  jumps")
	var alt_total := 0
	var main_total := 0
	for r: Dictionary in rows:
		var laps_txt := ""
		for lt: float in r["laps"]:
			laps_txt += "%6.2f " % lt
		print("  %d    %-6s %7.2f   %-22s  %4d      %4d        %3d     %3d     %3d    %3d    %3d    %3d   %3d   %3d" % [r["rank"], r["name"], r["time"],
				laps_txt, r["alt_laps"], r["lap_changes"], r["falls"], r["respawns"], r["walls"], r["bumps"], r["cells"], r["power"], r["pads"], r["jumps"]])
		var who: String = r["name"]
		_check(r["finished"], "%s did not finish" % who)
		_check((r["laps"] as Array).size() == LAPS, "%s: %d lap times" % [who, (r["laps"] as Array).size()])
		_check(absf(float(r["lap_sum"]) - float(r["time"])) < 0.02, "%s: laps add up to %.3f, finish time %.3f" % [who, r["lap_sum"], r["time"]])
		# three laps of the main lap, whichever branch was taken
		var at: float = (a["finish_progress"] as Dictionary).get(who, -1.0)
		_check(at >= LAPS * _main.length and at < LAPS * _main.length + 1.5, "%s finished at progress %.2f, three main laps are %.2f" % [who, at, LAPS * _main.length])
		_check(int(r["falls"]) <= 1 and int(r["respawns"]) <= 1, "%s: %d falls, %d respawns" % [who, r["falls"], r["respawns"]])
		# every pass of the alt branch is two changes of lap, and a jump
		_check(int(r["alt_laps"]) <= LAPS and int(r["lap_changes"]) >= 2 * int(r["alt_laps"]), "%s: %d alt laps, %d lap changes" % [who, r["alt_laps"], r["lap_changes"]])
		_check(int(r["alt_laps"]) == int(r["driven"]), "%s: alt_laps %d, but it drove the alt branch %d times" % [who, r["alt_laps"], r["driven"]])
		_check(int(r["jumps"]) >= int(r["alt_laps"]) and int(r["landings"]) + int(r["falls"]) >= int(r["alt_laps"]),
				"%s: %d jumps and %d landings for %d passes of the alt branch" % [who, r["jumps"], r["landings"], r["alt_laps"]])
		_check(int(r["analyses"]) == 2, "%s's driver analysed %d laps: the track has 2" % [who, r["analyses"]])
		alt_total += int(r["alt_laps"])
		main_total += LAPS - int(r["alt_laps"])
	_check(a["finished"], "not everyone finished within %d ticks" % a["ticks"])
	_check(alt_total >= 3 and main_total >= 3, "the field took the alt branch %d times and the main branch %d times: both should be used" % [alt_total, main_total])
	for msg: String in a["bad"]:
		_check(false, msg)
	print("  branches: alt %d, main %d; batteries taken (index lap: times) %s; pads %s; bumps %d (%d between karts on different laps)" % [
			alt_total, main_total, str(a["taken"]), str(a["pads"]), a["bumps"], a["cross_bumps"]])
	print("  progress per tick: %.3f .. %.3f m" % [a["min_step"], a["max_step"]])

	# every battery and every pad of either branch gets used, by karts on its lap
	var taken: Dictionary = a["taken"]
	var pads: Dictionary = a["pads"]
	for index: int in [B_MAIN_CELL, B_MAIN_POWER]:
		_check(int(taken.get("%d main" % index, 0)) > 0, "battery %d on the main branch was never taken" % index)
	for index: int in [B_ALT_CELL, B_ALT_AIR, B_ALT_ROOF]:
		_check(int(taken.get("%d alt" % index, 0)) > 0, "battery %d on the alt branch was never taken" % index)
	_check(int(pads.get("%d main" % P_MAIN, 0)) > 0 and int(pads.get("%d alt" % P_ALT, 0)) > 0 and int(pads.get("%d main" % P_HOME, 0)) > 0,
			"pads hit (index lap: times) were %s: one on each branch and one on the home straight" % str(pads))

	# ---- the same seed, tick for tick ------------------------------------------------------
	var b := _run(SEED, false)
	var same: bool = int(a["ticks"]) == int(b["ticks"]) and a["hashes"] == b["hashes"]
	_check(same, "two runs with seed %d differ (%d and %d ticks, %d and %d states)" % [SEED, a["ticks"], b["ticks"],
			(a["hashes"] as PackedInt64Array).size(), (b["hashes"] as PackedInt64Array).size()])
	var c := _run(SEED + 1, false)
	_check(c["finished"] and c["hashes"] != a["hashes"], "seed %d: finished %s, and it should not be the race of seed %d" % [SEED + 1, str(c["finished"]), SEED])
	print("  seed %d again: identical = %s (%d states compared); seed %d differs = %s" % [SEED, str(same), (a["hashes"] as PackedInt64Array).size(),
			SEED + 1, str(c["hashes"] != a["hashes"])])

	# ---- nobody wants the alt branch: nobody changes lap ---------------------------------------
	var d := _run(SEED, false, 0.0)
	var changes := 0
	var alts := 0
	for r: Dictionary in d["rows"]:
		changes += int(r["lap_changes"])
		alts += int(r["alt_laps"])
		_check(r["finished"], "alt_share 0: %s did not finish" % r["name"])
	_check(changes == 0 and alts == 0, "alt_share 0 for everyone: %d changes of lap, %d passes of the alt branch" % [changes, alts])
	_check(not (d["taken"] as Dictionary).has("%d alt" % B_ALT_AIR) and not (d["pads"] as Dictionary).has("%d alt" % P_ALT),
			"alt_share 0 for everyone: something of the alt branch was collected: %s %s" % [str(d["taken"]), str(d["pads"])])
	# alt_laps counts the branch really driven: a kart that only touches the alt lap where
	# the roads come together again (it changes lap by where it drives, even with alt_share
	# 0) has not driven it. Seeds 12 and 20 have such a touch on this circuit.
	for sd: int in [12, 20]:
		var g := _run(sd, false, 0.0)
		for r: Dictionary in g["rows"]:
			_check(int(r["alt_laps"]) == int(r["driven"]), "alt_share 0, seed %d: %s has alt_laps %d but drove the alt branch %d times"
					% [sd, r["name"], r["alt_laps"], r["driven"]])
	# ...and everybody: everybody jumps every lap
	var e := _run(SEED, false, 1.0)
	var all_alt := true
	for r: Dictionary in e["rows"]:
		_check(r["finished"], "alt_share 1: %s did not finish" % r["name"])
		if int(r["alt_laps"]) < LAPS - 1:
			all_alt = false
	_check(all_alt, "alt_share 1 for everyone: alt laps were %s" % str((e["rows"] as Array).map(func(r: Dictionary) -> int: return int(r["alt_laps"]))))
	print("  alt_share 0 for everyone: %d lap changes; alt_share 1 for everyone: alt laps %s" % [changes,
			str((e["rows"] as Array).map(func(r: Dictionary) -> int: return int(r["alt_laps"])))])


# ---------------------------------------------------------------------------
# the player's sections
# ---------------------------------------------------------------------------

func _lap_names(branch: String) -> Array:
	return [NAMES["start"], NAMES["turn_1"], NAMES["back"], NAMES[branch], NAMES["rejoin"], NAMES["turn_2"], NAMES["home"]]


func _test_sections() -> void:
	for share: float in [1.0, 0.0]:
		var r := _run(SEED, false, -1.0, share)
		var branch := "fork_alt" if share > 0.5 else "fork"
		var want: Array = []
		for _l in LAPS:
			want.append_array(_lap_names(branch))
		var got: Array = r["sections"]
		var player_row: Dictionary = {}
		for row: Dictionary in r["rows"]:
			if bool(row["is_player"]):
				player_row = row
		_check(int(player_row["alt_laps"]) == (LAPS if share > 0.5 else 0), "sections: the player with alt_share %.0f took the alt branch %d times" % [share, player_row["alt_laps"]])
		_check(got == want, "sections: the player on the %s branch was told %s" % ["alt" if share > 0.5 else "main", str(got)])
		print("  player with alt_share %.0f: %s x %d laps" % [share, NAMES[branch], got.count(NAMES[branch])])


# ---------------------------------------------------------------------------
# a scripted player
# ---------------------------------------------------------------------------

# One kart alone, driven by a ScriptDriver that keeps to one side into the split. Its
# script has a step for the alt lap (in that lap's metres) and, after it, one for the
# same stretch of the main lap: each must only steer the kart on its own lap.
func _test_script_driver() -> void:
	var side := float(_f.side)
	for to_alt: bool in [true, false]:
		var pair := QA.solo_race(_main, _pl, 1)
		var race: RaceManager = pair[0]
		var k: Kart = pair[1]
		var d := ScriptDriver.new(k, _main)
		d.add({"s0": _f.split_s - 110.0, "s1": _f.gore_main, "lane": (4.5 if to_alt else -4.5) * side})
		d.add({"fork": 0, "s0": _f.gore_alt, "s1": _f.join_alt, "lane": -2.5 * side})
		d.add({"s0": _f.gore_main, "s1": _f.join_main, "lane": 3.0 * side})
		# the last 3.5 m of the alt branch, in the alt lap's own metres: there its s is
		# beyond anything lap_s reaches on the branch (the branch is `shift` longer)
		d.add({"fork": 0, "s0": _f.merge_alt - 3.5, "s1": _f.merge_alt, "throttle": 0.25})
		race.set_player_driver(d)
		var names: Array = []
		race.section_entered.connect(func(nm: String) -> void: names.append(nm))
		var st := {"falls": 0, "jumps": 0, "landings": 0}
		k.fell_off.connect(func() -> void: st["falls"] += 1)
		k.jumped.connect(func() -> void: st["jumps"] += 1)
		k.landed.connect(func(_impact: float) -> void: st["landings"] += 1)
		var worst := 0.0                 # furthest from the lane of its own lap's step, once it has had time to get there...
		var nearest := 1.0e9             # ...and nearest to it (the other lap's step has a lane 5.5 m away)
		var was_alt := false
		var marked := 0                  # ticks on which the throttle was the last step's
		var ticks := 0
		while not k.finished and ticks < 120 * 90:
			race.tick(DT)
			ticks += 1
			if k.in_throttle == 0.25:
				marked += 1
			if k.fork != null and k.s >= _f.gore_alt:
				was_alt = true
				if k.grounded and k.s > _f.gore_alt + 85.0 and k.s < _f.join_alt - 5.0:
					worst = maxf(worst, absf(k.x + 2.5 * side))
					nearest = minf(nearest, absf(k.x + 2.5 * side))
			elif k.fork == null and k.s > _f.gore_main + 85.0 and k.s < _f.join_main - 5.0:
				worst = maxf(worst, absf(k.x - 3.0 * side))
				nearest = minf(nearest, absf(k.x - 3.0 * side))
		var tag := "script driver, %s branch" % ("alt" if to_alt else "main")
		_check(k.finished and st["falls"] == 0, "%s: finished %s, %d falls" % [tag, str(k.finished), st["falls"]])
		_check(was_alt == to_alt, "%s: it %s the alt lap" % [tag, "was on" if was_alt else "was never on"])
		_check(nearest < 0.8 and worst < 1.6, "%s: %.2f to %.2f m off the lane of the step for its lap" % [tag, nearest, worst])
		_check(int(race.stats_of(k)["alt_laps"]) == (1 if to_alt else 0), "%s: alt_laps is %d" % [tag, race.stats_of(k)["alt_laps"]])
		_check((marked >= 5 and marked <= 20) if to_alt else marked == 0, "%s: the step for the last 3.5 m of the alt branch (alt-lap metres %.1f .. %.1f) applied on %d ticks" % [
				tag, _f.merge_alt - 3.5, _f.merge_alt, marked])
		if to_alt:
			_check(st["jumps"] == 1 and st["landings"] == 1, "%s: %d jumps, %d landings" % [tag, st["jumps"], st["landings"]])
		_check(names == _lap_names("fork_alt" if to_alt else "fork"), "%s: sections were %s" % [tag, str(names)])
		print("  %s: lap %.2f s, %.2f to %.2f m off its lane, sections %s" % [tag, k.finish_time, nearest, worst, str(names.slice(2, 5))])
		race.free()


# ---------------------------------------------------------------------------
# weaving across the line between the roads
# ---------------------------------------------------------------------------

# One kart alone, on its autopilot, set down three times on the other side of the line
# between the two roads before the gore. Each lap has a mark of its own just after the
# split; the player is told the name of the branch it ends up on, once, when it is past
# the gore, and not the other branch's on the way.
func _test_weave() -> void:
	for share: float in [1.0, 0.0]:
		var pair := QA.solo_race(_main, _pl, 1)
		var race: RaceManager = pair[0]
		var k: Kart = pair[1]
		race.player_autopilot = true
		race.ai_of(k).alt_share = share
		var names: Array = []
		race.section_entered.connect(func(nm: String) -> void: names.append(nm))
		var changes := PackedInt32Array([0])
		k.lap_switched.connect(func(_fk: TrackFork, _to_alt: bool) -> void: changes[0] += 1)
		var moves: Array[float] = [_f.split_s + 8.0, _f.split_s + 14.0, _f.split_s + 20.0]
		var done := 0
		var ticks := 0
		while not k.finished and ticks < 120 * 90:
			if done < moves.size() and k.lap == 1 and k.lap_s >= moves[done] and k.lap_s < _f.gore_main:
				# onto the other road: 2 m beyond the line between them, going along that road
				var on_main := k.fork == null
				var other := _alt if on_main else _main
				var po := other.project(k.pos, _f.to_alt(k.s) if on_main else _f.to_main(k.s))
				var inner := float(_f.side if on_main else -_f.side)
				var speed := k.vel.length()
				k.pos = k.track.to_world(k.s, (absf(po.y) * 0.5 + 2.0) * inner, 0.0)
				k.heading = other.fwd_at(other.project(k.pos, po.x).x)
				k.vel = k.heading * speed
				done += 1
			race.tick(DT)
			ticks += 1
		var took_alt := int(race.stats_of(k)["alt_laps"]) == 1
		var tag := "weaving before the gore (autopilot with alt_share %.0f)" % share
		_check(k.finished and done == 3 and changes[0] >= 3, "%s: finished %s, %d moves, %d changes of lap" % [tag, str(k.finished), done, changes[0]])
		_check(names == _lap_names("fork_alt" if took_alt else "fork"), "%s: took the %s branch after %d changes of lap and was told %s" % [
				tag, "alt" if took_alt else "main", changes[0], str(names)])
		print("  %s: %d changes of lap, took the %s branch, sections %s" % [tag, changes[0], "alt" if took_alt else "main", str(names.slice(2, 5))])
		race.free()


# ---------------------------------------------------------------------------
# bumps across laps
# ---------------------------------------------------------------------------

# Writes the state a kart has at (s, x) of `lap`, going along it at v0 with `v_side`
# to its right.
func _put(k: Kart, lap: TrackPath, s: float, x: float, v0: float, v_side: float) -> void:
	var fr := lap.frame_at(s)
	k.track = lap
	k.fork = _f if lap == _alt else null
	k.s = s
	k.x = x
	k.h = 0.0
	k.grounded = true
	k.pos = fr.origin + fr.basis.x * x
	k.up_dir = fr.basis.y
	k.heading = -fr.basis.z
	k.vel = k.heading * v0 + fr.basis.x * v_side
	k.lap_s = _f.to_main(s) if lap == _alt else s
	k.progress = k.lap_s
	k._rail_side = 0


func _test_bumps() -> void:
	var race := RaceManager.new()
	race.setup(_main, _pl)
	race.spawn_field(null, false)
	race.start_attract()
	var bumped: Array = []
	race.karts_bumped.connect(func(a: Kart, b: Kart, strength: float) -> void: bumped.append([a, b, strength]))
	var a: Kart
	var b: Kart
	var pair := 0                        # another two karts each time: a pair is only reported once in 0.4 s
	var side := float(_f.side)
	# where the roads overlap, after the split and before the merge: a on the main lap just
	# on its side of the line between them, b on the alt lap 1.5 m beside it, closing at 4 m/s
	for s_main: float in [_f.split_s + 16.0, _f.join_main + 16.0]:
		var where := "after the split" if s_main < _f.gore_main else "before the merge"
		bumped.clear()
		a = race.karts[pair]
		b = race.karts[pair + 1]
		pair += 2
		var pa := _alt.project(_main.pos_at(s_main), _f.to_alt(s_main))
		var seam := absf(pa.y) * 0.5
		_put(a, _main, s_main, (seam - 0.6) * side, 30.0, 2.0 * side)
		var at_b := _main.to_world(s_main, (seam + 0.9) * side, 0.0)
		var pb := _alt.project(at_b, pa.x)
		_put(b, _alt, pb.x, pb.y, 30.0, 0.0)
		b.vel = a.vel - _main.right_at(s_main) * (4.0 * side)
		var bumps_before := int(race.stats_of(a)["bumps"])
		var gap_before := a.pos.distance_to(b.pos)
		var closing_before := (a.vel - b.vel).dot((b.pos - a.pos).normalized())
		race.tick(DT)
		var closing_after := (a.vel - b.vel).dot((b.pos - a.pos).normalized())
		_check(bumped.size() == 1 and bumped[0][0] == a and bumped[0][1] == b, "bump %s: karts %.2f m apart on different laps where the roads overlap, closing at %.1f m/s: karts_bumped fired %d times" % [
				where, gap_before, closing_before, bumped.size()])
		_check(a.fork == null and b.fork != null, "bump %s: the two karts should be on different laps (a on the %s lap, b on the %s lap)" % [
				where, "alt" if a.fork != null else "main", "alt" if b.fork != null else "main"])
		_check(closing_after < closing_before - 2.0, "bump %s: closing speed %.1f m/s before and %.1f after" % [where, closing_before, closing_after])
		_check(int(race.stats_of(a)["bumps"]) == bumps_before + 1, "bump %s: the bump was not counted" % where)
		print("  side by side on different laps %s, %.2f m apart: bumped, closing %.1f -> %.1f m/s" % [where, gap_before, closing_before, closing_after])
	# both on the alt lap, nose to tail in its first bend, where the main lap (at the same
	# s) points 50 degrees another way: a bump along the alt road, not across it
	bumped.clear()
	a = race.karts[pair]
	b = race.karts[pair + 1]
	var s_alt := _f.gore_alt - 3.0
	_put(a, _alt, s_alt, 3.0 * side, 32.0, 0.0)
	_put(b, _alt, s_alt + 2.8, 3.0 * side, 27.0, 0.0)
	var apart := rad_to_deg(_alt.fwd_at(s_alt).angle_to(_main.fwd_at(s_alt)))
	var speed_before := a.vel.length()
	race.tick(DT)
	_check(bumped.size() == 1 and a.fork != null and b.fork != null, "bump on the alt lap: karts 2.8 m apart nose to tail, closing at 5 m/s: karts_bumped fired %d times" % bumped.size())
	_check(a.vel.length() < speed_before - 1.0 and absf(a.vel.dot(_alt.right_at(a.s))) < 1.0, "bump on the alt lap: the kart behind went from %.1f to %.1f m/s, %.1f m/s of it sideways" % [
			speed_before, a.vel.length(), a.vel.dot(_alt.right_at(a.s))])
	_check(apart > 30.0, "bump on the alt lap: the two laps point only %.0f degrees apart there" % apart)
	print("  nose to tail on the alt lap where the main lap points %.0f degrees away: bumped, the kart behind slowed from %.1f to %.1f m/s" % [apart, speed_before, a.vel.length()])
	# two at the same place of the lap on the two branches: far apart, nothing
	bumped.clear()
	a = race.karts[0]
	b = race.karts[1]
	var mid := (_f.gore_main + _f.join_main) * 0.5
	_put(a, _main, mid, 0.0, 30.0, 0.0)
	_put(b, _alt, _f.to_alt(mid), 0.0, 30.0, 0.0)
	var vel_a := a.vel
	race.tick(DT)
	_check(bumped.is_empty() and a.vel.distance_to(vel_a) < 0.5, "bump: karts on different branches, %.1f m apart, bumped" % a.pos.distance_to(b.pos))
	race.free()
