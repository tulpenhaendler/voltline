extends SceneTree
## Whole races on Neo Taipei, headless, on the level's real data: the six karts of
## RaceRoster (VOLT on its autopilot) run three laps through RaceManager.tick() and
## nothing else, with two seeds. The lap forks in the Night Market: Market Street on the
## main lap, the Lantern Skyway (a ramp, a 14 m gap that needs 31 m/s, a roof without
## rails) on the alt lap.
##
## Asserts, per race: everyone finishes within 240 s; at least two karts take each
## branch; nobody falls more than 4 times and the field fewer than 12 times in all (the
## Koi Bridge and the skyway's roof have no rails); every section of the lap is driven
## on the road by every kart on every lap, the Lantern Skyway by those that take it;
## karts are in the air only over the skyway's gap; a kart on the skyway jumps; ranks
## are a permutation on every tick; a battery is only taken by a kart on its lap and
## within reach of it. Over the two races every battery of the level is taken at least
## once, except the four Power Cells hung against an edge (see HUMAN_EDGE). The same
## seed gives the same race, tick for tick.
##
## And one thing by hand: at the merge a kart's s jumps back by the fork's shift (1 m
## here). A battery just after the merge must be taken where it is, not a metre early.
##
##   godot --headless --path . --script res://tests/test_race_taipei.gd

const DT := 1.0 / 120.0
const LAPS := 3
const SEEDS: Array[int] = [7, 8]
const TIME_LIMIT := 240.0
const ID := LevelCatalog.NEO_TAIPEI
const QA := preload("res://tests/kart_fuzz_lib.gd")

## A Power Cell this close to the edge of its road (metres from the battery to the edge)
## is one of the level's dares for a human: over the open side of the Koi Bridge, against
## the inner rail of the Riverside Sweep, against the stalls of Market Street (0.9 m
## each) and deep in the apex of the Dragon Hairpin (1.7 m: "only a tight, committed
## drift line reaches it", says the layout). A computer driver's line uses about 70 %
## of the half-width it could use (RaceRoster's line_width), which at the hairpin is
## 5.8 m of 10, and it reaches 2.1 m for a Power Cell: it gets to these by accident
## only. They are reported, and not required.
const HUMAN_EDGE := 1.8
const HUMAN_COUNT := 4               ## how many of the level's batteries that rule may excuse

var _fails: PackedStringArray = PackedStringArray()
var _track: TrackPath
var _alt: TrackPath
var _f: TrackFork
var _pl: Dictionary
var _feat: Dictionary


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


func _lap_of(item: Dictionary) -> TrackPath:
	return _alt if int(item.get("fork", -1)) == 0 else _track


static func _fork_index(k: Kart) -> int:
	return -1 if k.fork == null else k.fork.index


# Runs one race to the end. Returns everything the checks and the tables need; the
# per-tick invariants are checked when `strict` is set.
func _run(seed_value: int, strict: bool) -> Dictionary:
	var race := RaceManager.new()
	race.race_seed = seed_value
	race.total_laps = LAPS
	race.setup(_track, _pl)
	race.spawn_field(null, false)
	race.player_autopilot = true
	var n := race.karts.size()
	var out := {"finished": false, "ticks": 0, "rows": [], "bad": [], "hashes": PackedInt64Array(), "taken": {}, "falls": [],
			"seen": {}, "branch": {}, "od_where": {}, "at_finish": {}, "walls": []}
	var bad: Array = out["bad"]
	var takes: Array = []
	race.battery_taken.connect(func(k: Kart, index: int, _kind: int) -> void:
		takes.append([k, index])
		(out["taken"] as Dictionary)[index] = int((out["taken"] as Dictionary).get(index, 0)) + 1
		if race.field.fork_of(index) != _fork_index(k) and bad.size() < 8:
			bad.append("battery %d (lap %d) was taken by %s on lap %d" % [index, race.field.fork_of(index), k.display_name, _fork_index(k)]))
	race.pad_hit.connect(func(k: Kart, index: int) -> void:
		var pad: Dictionary = _pl["boost_pads"][index]
		if int(pad.get("fork", -1)) != _fork_index(k) and bad.size() < 8:
			bad.append("pad %d (lap %d) was hit by %s on lap %d" % [index, int(pad.get("fork", -1)), k.display_name, _fork_index(k)]))
	race.kart_finished.connect(func(k: Kart, _place: int) -> void:
		# the counters as they are at the finish: the karts drive on until the last is home
		(out["at_finish"] as Dictionary)[k.display_name] = race.stats_of(k).duplicate(true))
	for k: Kart in race.karts:
		k.fell_off.connect(func() -> void:
			if not k.finished:
				(out["falls"] as Array).append("%s lap %d %s s=%.0f x=%+.1f" % [k.display_name, k.lap, k.track.section_of(k.s), k.s, k.x]))
		k.wall_hit.connect(func(strength: float) -> void:
			if not k.finished and strength >= 8.0:
				(out["walls"] as Array).append("%s lap %d %s s=%.0f %.0f m/s" % [k.display_name, k.lap, k.track.section_of(k.s), k.s, strength]))
		k.overdrive_started.connect(func() -> void:
			var sec := k.track.section_of(k.s)
			(out["od_where"] as Dictionary)[sec] = int((out["od_where"] as Dictionary).get(sec, 0)) + 1)
	race.start_race()

	# where a kart may be in the air: from the lip of the skyway's gap to the end of its landing
	var af: Dictionary = TaipeiLayout.alt_features()
	var air_from: float = float(af["gap"]) - 2.0
	var air_to: float = float(af["open_in"])
	var seen: Dictionary = out["seen"]           # "name lap mark" -> grounded ticks
	var branch: Dictionary = out["branch"]       # "name lap" -> "A" / "M"
	var ticks := 0
	var limit := int(120.0 * (TIME_LIMIT + 60.0))
	var rank_count := PackedInt32Array()
	rank_count.resize(n)
	var hashes: PackedInt64Array = out["hashes"]
	while not race.everyone_finished and ticks < limit:
		takes.clear()
		race.tick(DT)
		ticks += 1
		if ticks % 10 == 0:
			var state: Array = []
			for k: Kart in race.karts:
				state.append_array([k.s, k.x, k.speed, k.fork != null])
			hashes.append(hash(state))
		if not strict:
			continue
		for tk: Array in takes:
			var k: Kart = tk[0]
			var item: Dictionary = _pl["batteries"][int(tk[1])]
			var body := k.pos + k.up_dir * BatteryField.BODY_H
			var away := body.distance_to(_lap_of(item).to_world(item["s"], item["x"], item["h"]))
			if away > 3.6 and bad.size() < 8:
				bad.append("tick %d: %s took battery %d from %.1f m away" % [ticks, k.display_name, tk[1], away])
		rank_count.fill(0)
		for k: Kart in race.karts:
			if k.rank >= 1 and k.rank <= n:
				rank_count[k.rank - 1] += 1
			if race.state == RaceManager.State.COUNTDOWN:
				continue
			if not (k.pos.is_finite() and k.vel.is_finite()) and bad.size() < 8:
				bad.append("%s has a non-finite state at tick %d" % [k.display_name, ticks])
			if k.finished or k.lap < 1:
				continue
			if k.grounded:
				var key := "%s %d %s" % [k.display_name, k.lap, k.track.section_of(k.s)]
				seen[key] = int(seen.get(key, 0)) + 1
				if (k.fork != null and k.s >= _f.gore_alt) or (k.fork == null and k.s >= _f.gore_main and k.s < _f.join_main):
					branch["%s %d" % [k.display_name, k.lap]] = "A" if k.fork != null else "M"
			elif not k.respawning and k.air_time == 0.0 and not (k.fork != null and k.s >= air_from and k.s <= air_to):
				# leaving the road anywhere but over the gap is the start of a fall: counted
				# by the kart's fell_off, located here
				(out["falls"] as Array).append("  (%s left the road at %s s=%.0f x=%+.1f, lap %d)" % [k.display_name, k.track.section_of(k.s), k.s, k.x, k.lap])
		for i in n:
			if rank_count[i] != 1 and bad.size() < 8:
				bad.append("tick %d: ranks are not a permutation of 1..%d" % [ticks, n])
	out["ticks"] = ticks
	out["finished"] = race.everyone_finished
	out["clock"] = race.clock
	for k: Kart in race.karts:
		var st: Dictionary = (out["at_finish"] as Dictionary).get(k.display_name, race.stats_of(k))
		var best := 1.0e9
		for lt: float in k.lap_times.slice(0, LAPS):
			best = minf(best, lt)
		var order := ""
		for lap in range(1, LAPS + 1):
			order += str(branch.get("%s %d" % [k.display_name, lap], "-"))
		(out["rows"] as Array).append({"name": k.display_name, "rank": k.rank, "finished": k.finished, "time": k.finish_time, "best": best,
				"laps": k.lap_times.slice(0, LAPS), "order": order, "falls": int(st["falls"]), "respawns": int(st["respawns"]),
				"walls": int(st["wall_hits"]), "bumps": int(st["bumps"]), "alt_laps": int(st["alt_laps"]), "lap_changes": int(st["lap_changes"]),
				"cells": int(st["cells"]), "power": int(st["power_cells"]), "pads": int(st["pads"]), "overdrives": int(st["overdrives"]),
				"stage": int(st["drift_stage_max"]), "boosts": (st["boosts"] as Array).duplicate(), "jumps": int(st["jumps"]),
				"landings": int(st["landings"]), "skill": race.ai_of(k).skill, "share": race.ai_of(k).alt_share,
				"pace": k.tuning.top_speed / RaceRoster.BASE_TOP_SPEED, "progress": k.progress, "analyses": race.ai_of(k).analyses})
	race.free()
	return out


func _initialize() -> void:
	_track = Level.make_track(ID)
	_pl = Level.make_placements(_track, ID)
	_feat = Level.make_features(ID)
	_check(_track.forks.size() == 1, "Neo Taipei should have one fork, it has %d" % _track.forks.size())
	if _track.forks.is_empty():
		print("TEST race_taipei: FAIL the level has no fork")
		quit(1)
		return
	_f = _track.forks[0]
	_alt = _f.alt
	print("  Neo Taipei: main lap %.1f m, alt lap %.1f m; split %.1f, gore %.1f, join %.1f, merge %.1f (main s); %d batteries, %d pads"
			% [_track.length, _alt.length, _f.split_s, _f.gore_main, _f.join_main, _f.merge_main, (_pl["batteries"] as Array).size(), (_pl["boost_pads"] as Array).size()])

	var taken_all: Dictionary = {}
	var lap_by_branch := {"A": [], "M": []}
	var first: Dictionary = {}
	for seed_value in SEEDS:
		var t0 := Time.get_ticks_msec()
		var a := _run(seed_value, true)
		var ms := Time.get_ticks_msec() - t0
		if first.is_empty():
			first = a
		_report(seed_value, a, ms, lap_by_branch)
		for index: int in a["taken"]:
			taken_all[index] = int(taken_all.get(index, 0)) + int(a["taken"][index])
	for key: String in ["M", "A"]:
		var list: Array = lap_by_branch[key]
		var total := 0.0
		for lt: float in list:
			total += lt
		print("  flying laps through %s: %d, mean %.2f s" % ["Market Street (main)" if key == "M" else "the Lantern Skyway (alt)", list.size(),
				total / maxi(list.size(), 1)])

	# ---- every battery of the level can be had ----------------------------------------------
	var never := PackedStringArray()
	var dares := PackedStringArray()
	var batteries: Array = _pl["batteries"]
	for i in batteries.size():
		var b: Dictionary = batteries[i]
		var lap := _lap_of(b)
		var to_edge := lap.half_width_at(b["s"]) - absf(float(b["x"]))
		var dare := int(b["kind"]) == 1 and to_edge <= HUMAN_EDGE
		var label := "%d (%s %s s=%.0f x=%+.1f, %.1f m from the edge)" % [i, "Power Cell" if int(b["kind"]) == 1 else "Cell", b["where"], b["s"], b["x"], to_edge]
		if dare:
			dares.append("%s: taken %d times" % [label, int(taken_all.get(i, 0))])
		elif int(taken_all.get(i, 0)) == 0:
			never.append(label)
	_check(never.is_empty(), "batteries never taken in %d races: %s" % [SEEDS.size(), "; ".join(never)])
	_check(dares.size() <= HUMAN_COUNT, "%d Power Cells count as for the human only: %s" % [dares.size(), "; ".join(dares)])
	print("  batteries taken at least once: %d of %d" % [taken_all.size(), batteries.size()])
	for line in dares:
		print("  for the human (a Power Cell within %.1f m of an edge): %s" % [HUMAN_EDGE, line])

	# ---- same seed, same race -------------------------------------------------------------------
	var b2 := _run(SEEDS[0], false)
	var same: bool = int(first["ticks"]) == int(b2["ticks"]) and first["hashes"] == b2["hashes"]
	if same:
		for i in (first["rows"] as Array).size():
			var x: Dictionary = first["rows"][i]
			var y: Dictionary = b2["rows"][i]
			if x["time"] != y["time"] or x["laps"] != y["laps"] or x["progress"] != y["progress"] or x["alt_laps"] != y["alt_laps"] \
					or x["cells"] != y["cells"] or x["power"] != y["power"] or x["walls"] != y["walls"] or x["pads"] != y["pads"]:
				same = false
	_check(same, "two runs with seed %d differ (%d and %d ticks)" % [SEEDS[0], first["ticks"], b2["ticks"]])
	print("  seed %d again: identical = %s (%d states compared)" % [SEEDS[0], str(same), (first["hashes"] as PackedInt64Array).size()])

	_test_merge_sweep()

	if _fails.is_empty():
		print("TEST race_taipei: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_taipei: FAIL %d checks" % _fails.size())
		quit(1)


# The table of one race, and its checks.
func _report(seed_value: int, a: Dictionary, ms: int, lap_by_branch: Dictionary) -> void:
	var rows: Array = (a["rows"] as Array).duplicate()
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["rank"]) < int(y["rank"]))
	var tag := "seed %d" % seed_value
	print("  %s: %.1f s of racing simulated in %.1f s (%d ticks)" % [tag, a["clock"], ms / 1000.0, a["ticks"]])
	print("  pos  kart   skill  pace   finish   best lap  laps (branch: M Market Street, A Lantern Skyway)  falls  respawns  rails  alt laps  Cells  Power  pads  Overdrives  best drift  bumps")
	var took_alt := 0
	var took_main := 0
	var falls_total := 0
	var seen: Dictionary = a["seen"]
	var missing := PackedStringArray()
	for r: Dictionary in rows:
		var who: String = r["name"]
		var laps_txt := ""
		var order: String = r["order"]
		for i in (r["laps"] as Array).size():
			laps_txt += "%6.2f%s " % [float(r["laps"][i]), order[i] if i < order.length() else "?"]
			if i >= 1 and i < order.length() and lap_by_branch.has(order[i]):
				(lap_by_branch[order[i]] as Array).append(float(r["laps"][i]))
		print("  %d    %-6s %.2f   %.3f  %7.2f  %7.2f   %-44s  %3d    %3d      %3d     %3d      %3d    %3d   %3d      %2d          %d        %3d" % [
				r["rank"], who, r["skill"], r["pace"], r["time"], r["best"], laps_txt, r["falls"], r["respawns"], r["walls"], r["alt_laps"],
				r["cells"], r["power"], r["pads"], r["overdrives"], r["stage"], r["bumps"]])
		_check(r["finished"], "%s: %s did not finish" % [tag, who])
		_check(float(r["time"]) <= TIME_LIMIT, "%s: %s took %.1f s, the limit is %.0f" % [tag, who, r["time"], TIME_LIMIT])
		_check((r["laps"] as Array).size() == LAPS, "%s: %s has %d lap times" % [tag, who, (r["laps"] as Array).size()])
		_check(float(r["best"]) >= 45.0 and float(r["best"]) <= 85.0, "%s: %s's best lap of %.2f s is outside 45..85" % [tag, who, r["best"]])
		_check(int(r["falls"]) <= 4, "%s: %s fell %d times" % [tag, who, r["falls"]])
		_check(int(r["respawns"]) <= int(r["falls"]) + 1, "%s: %s respawned %d times for %d falls" % [tag, who, r["respawns"], r["falls"]])
		_check(order.count("A") == int(r["alt_laps"]) and order.count("A") + order.count("M") == LAPS,
				"%s: %s's branches were %s, alt_laps says %d" % [tag, who, order, r["alt_laps"]])
		# the skyway's gap: a jump every time, and a landing or a fall
		_check(int(r["jumps"]) >= int(r["alt_laps"]) and int(r["landings"]) + int(r["falls"]) >= int(r["alt_laps"]),
				"%s: %s: %d jumps and %d landings for %d passes of the skyway" % [tag, who, r["jumps"], r["landings"], r["alt_laps"]])
		_check(int(r["pads"]) >= 3 * LAPS, "%s: %s hit only %d boost pads" % [tag, who, r["pads"]])
		_check(int(r["analyses"]) == 2, "%s: %s's driver analysed %d laps, the level has 2" % [tag, who, r["analyses"]])
		var total := 0.0
		for lt: float in r["laps"]:
			total += lt
		_check(absf(total - float(r["time"])) < 0.02, "%s: %s: laps add up to %.3f, finish time %.3f" % [tag, who, total, r["time"]])
		_check(float(r["progress"]) >= LAPS * _track.length, "%s: %s ended at progress %.1f" % [tag, who, r["progress"]])
		if int(r["alt_laps"]) > 0:
			took_alt += 1
		if int(r["alt_laps"]) < LAPS:
			took_main += 1
		falls_total += int(r["falls"])
		# every section of the lap on the road, every lap; the skyway when it was taken
		for lap in range(1, LAPS + 1):
			for sec: Dictionary in _pl["sections"]:
				if int(seen.get("%s %d %s" % [who, lap, sec["mark"]], 0)) < 20:
					missing.append("%s lap %d %s" % [who, lap, sec["mark"]])
			if lap - 1 < order.length() and order[lap - 1] == "A" and int(seen.get("%s %d %s" % [who, lap, TaipeiLayout.ALT_MARK], 0)) < 20:
				missing.append("%s lap %d %s" % [who, lap, TaipeiLayout.ALT_MARK])
	_check(a["finished"] and float(a["clock"]) <= TIME_LIMIT, "%s: not everyone was home after %.0f s (clock %.1f)" % [tag, TIME_LIMIT, a["clock"]])
	_check(took_alt >= 2 and took_main >= 2, "%s: %d karts took the Lantern Skyway and %d Market Street: at least two each" % [tag, took_alt, took_main])
	_check(falls_total < 12, "%s: the field fell %d times" % [tag, falls_total])
	_check(missing.is_empty(), "%s: sections not driven on the road: %s" % [tag, ", ".join(missing.slice(0, 6))])
	for msg: String in a["bad"]:
		_check(false, "%s: %s" % [tag, msg])
	print("  %s: falls %d %s; rail hits of 8 m/s and more: %s" % [tag, falls_total, str(a["falls"]), str(a["walls"])])
	print("  %s: Overdrive fired in %s" % [tag, str(a["od_where"])])


# ---------------------------------------------------------------------------
# the merge: s jumps back by the fork's shift
# ---------------------------------------------------------------------------

# One kart alone comes down the last metres of the alt lap at 36 m/s. A battery stands
# on the main lap 2.2 m after the merge. The tick on which the kart changes to the main
# lap its s is a metre less than a tick before: swept as if it had driven that metre
# backwards, the battery would be taken on that tick, from further away than a kart
# reaches.
func _test_merge_sweep() -> void:
	var s_bat := _f.merge_main + 2.2
	var pl := {"batteries": [{"s": s_bat, "x": 0.0, "h": 0.9, "kind": 0, "where": "after the merge"}], "boost_pads": [],
			"grid_slots": _pl["grid_slots"], "sections": _pl["sections"], "section_names": _pl["section_names"]}
	var pair := QA.solo_race(_track, pl)
	var race: RaceManager = pair[0]
	var k: Kart = pair[1]
	race.player_autopilot = true
	# the state a kart has 3 m before the merge on the alt lap
	var s0 := _f.merge_alt - 3.0
	var fr := _alt.frame_at(s0)
	k.track = _alt
	k.fork = _f
	k.s = s0
	k.x = 0.0
	k.h = 0.0
	k.pos = fr.origin
	k.up_dir = fr.basis.y
	k.heading = -fr.basis.z
	k.vel = k.heading * 36.0
	k.lap_s = _f.to_main(s0)
	k.progress = k.lap_s
	k._rail_side = 0
	var taken_at: Array = []
	var changed_at: Array = []
	race.battery_taken.connect(func(kart: Kart, _index: int, _kind: int) -> void: taken_at.append([kart.s, kart.fork == null]))
	k.lap_switched.connect(func(_fk: TrackFork, _to_alt: bool) -> void: changed_at.append(k.s))
	for _i in 60:
		race.tick(DT)
	_check(changed_at.size() == 1 and absf(float(changed_at[0]) - _f.merge_main) < 0.5, "merge: the kart changed lap %d times (at %s), the merge is at %.2f" % [
			changed_at.size(), str(changed_at), _f.merge_main])
	_check(_f.shift > 0.5 and _f.shift < BatteryField.MAX_STEP, "merge: the fork's shift of %.2f m is not one a sweep would follow" % _f.shift)
	_check(taken_at.size() == 1, "merge: the battery after the merge was taken %d times" % taken_at.size())
	if taken_at.size() == 1:
		var from: float = s_bat - float(taken_at[0][0])
		_check(bool(taken_at[0][1]) and from <= BatteryField.REACH_S + 0.01 and from > BatteryField.REACH_S - 0.5,
				"merge: the battery %.1f m after the merge was taken from %.2f m before it; a kart reaches %.1f m" % [s_bat - _f.merge_main, from, BatteryField.REACH_S])
		print("  the merge (s jumps back %.2f m): a battery %.1f m after it was taken from %.2f m before it" % [_f.shift, s_bat - _f.merge_main, from])
	race.free()
