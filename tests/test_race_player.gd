extends SceneTree
## A scripted player on the real Coilspire Circuit, through the real RaceManager, using
## only what a human has: throttle, brake, steering, the drift button and the Overdrive
## button (race/script_driver.gd). On one lap it must
##   - take a drift to stage 1 in the AC Wave, to stage 2 in the Undercurrent and to
##     stage 3 in the Final Discharge hairpin, and get SPARK, SURGE and PLASMA for them:
##     three different boosts, each with its own factor and duration;
##   - collect Cells (+15 %) and a Power Cell (+30 %) until the meter is full;
##   - press Overdrive and get the long, stronger boost;
##   - hit boost pads;
##   - take the Spark Gap jump and land it;
## all without a single respawn.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


func _initialize() -> void:
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var f := Level.make_features()
	var race := RaceManager.new()
	race.total_laps = 1
	race.setup(track, pl)
	var k := Kart.new()
	k.visuals_enabled = false
	k.auto_tick = false
	k.is_player = true
	k.display_name = "VOLT"
	race.add_child(k)
	race.add_kart(k, {"name": "VOLT", "skill": 0.9, "is_player": true})
	var tune := k.tuning

	# ---- the input script -------------------------------------------------------------
	var d := ScriptDriver.new(k, track)
	# Capacitor Curve (right): the three Cells are on the inside line
	d.add({"s0": 120.0, "s1": float(f["cap_out"]), "lane": 5.5})
	# AC Wave: a Cell on the inside of every bend; a short drift in the second bend (SPARK).
	# The drift button goes down well before each bend: the kart hops and its path only
	# turns in once the slide is set, about 0.4 s (15 m) later.
	d.add({"s0": float(f["cap_out"]), "s1": float(f["ac_2"]) - 14.0, "lane": -5.0})
	d.add({"s0": float(f["ac_2"]) - 14.0, "s1": float(f["ac_3"]) - 8.0, "lane": 5.3, "drift": 1, "stage": 1})
	d.add({"s0": float(f["ac_3"]) - 8.0, "s1": float(f["ac_4"]) - 8.0, "lane": -5.3})
	d.add({"s0": float(f["ac_4"]) - 8.0, "s1": float(f["ac_out"]) + 4.0, "lane": 5.0})
	# the loop (Power Cell at the top) and the tower (three Cells in the left lane)
	d.add({"s0": float(f["ac_out"]) + 4.0, "s1": float(f["wrap_in"]), "lane": 0.0})
	d.add({"s0": float(f["wrap_in"]), "s1": float(f["wrap_out"]), "lane": -4.0})
	# Spark Gap: dead straight up the ramp and over
	d.add({"s0": float(f["wrap_out"]), "s1": float(f["cork_out"]), "lane": 0.0})
	# Undercurrent (a right-hander in road terms): drift it to SURGE
	d.add({"s0": float(f["inv_in"]) - 6.0, "s1": float(f["inv_out"]) - 10.0, "lane": 4.0, "drift": 1, "stage": 2})
	# Live Wire: no rails, stay in the middle
	d.add({"s0": float(f["inv_out"]) - 10.0, "s1": float(f["dive_out"]) - 30.0, "lane": 0.0})
	# out wide before the hairpin (a left-hander), then drift it all the way to PLASMA
	d.add({"s0": float(f["dive_out"]) - 30.0, "s1": float(f["hair_in"]) - 34.0, "lane": 4.5})
	d.add({"s0": float(f["hair_in"]) - 34.0, "s1": float(f["hair_out"]) - 4.0, "lane": -3.5, "drift": -1, "stage": 3})
	# Overdrive as soon as the meter is full, but never in the run-up to the jump
	d.overdrive_from = 0.0
	d.overdrive_blocked = [Vector2(float(f["wrap_in"]) + 60.0, float(f["landing"]) + 10.0)]
	race.set_player_driver(d)

	# ---- what happened ----------------------------------------------------------------
	var log := {"stages": [], "boosts": [], "pads": 0, "cells": 0, "power": 0, "ready": 0, "od_start": [], "od_end": [],
			"jumped": [], "landed": [], "falls": 0, "respawns": 0, "walls": 0, "charge_steps": [], "peak_h": 0.0,
			"od_top": 0.0, "top": 0.0}
	k.drift_stage_changed.connect(func(stage: int) -> void: (log["stages"] as Array).append([stage, track.section_of(k.s)]))
	k.boost_started.connect(func(kind: StringName, stage: int) -> void:
		if kind == Kart.KIND_DRIFT:
			(log["boosts"] as Array).append({"stage": stage, "factor": k.boost_factor, "time": k.boost_time,
					"where": track.section_of(k.s), "od": k.overdrive_active})
		elif kind == Kart.KIND_PAD:
			log["pads"] += 1)
	var last_charge := [0.0]
	k.battery_collected.connect(func(kind: int, charge: float) -> void:
		log["power" if kind == 1 else "cells"] += 1
		(log["charge_steps"] as Array).append([kind, charge - float(last_charge[0]), k.overdrive_active]))
	k.overdrive_ready.connect(func() -> void: log["ready"] += 1)
	k.overdrive_started.connect(func() -> void: (log["od_start"] as Array).append([k.s, race.clock]))
	k.overdrive_ended.connect(func() -> void: (log["od_end"] as Array).append([k.s, race.clock]))
	k.jumped.connect(func() -> void: (log["jumped"] as Array).append(k.s))
	k.landed.connect(func(_impact: float) -> void: (log["landed"] as Array).append(k.s))
	k.fell_off.connect(func() -> void: log["falls"] += 1)
	k.respawned.connect(func() -> void: log["respawns"] += 1)
	k.wall_hit.connect(func(_v: float) -> void: log["walls"] += 1)

	race.start_race()
	var ticks := 0
	while not k.finished and ticks < 120 * 150:
		last_charge[0] = k.overdrive_charge
		race.tick(DT)
		ticks += 1
		log["top"] = maxf(log["top"], k.speed)
		if k.overdrive_active:
			log["od_top"] = maxf(log["od_top"], k.speed)
		if not k.grounded:
			log["peak_h"] = maxf(log["peak_h"], k.h)

	# ---- checks ------------------------------------------------------------------------
	_check(k.finished, "the scripted player did not finish its lap (s = %.0f after %d ticks)" % [k.s, ticks])
	_check(int(log["respawns"]) == 0 and int(log["falls"]) == 0, "it fell %d times and respawned %d times" % [log["falls"], log["respawns"]])

	# three drifts, one per stage, each on its own corner, each paid out differently
	var boosts: Array = log["boosts"]
	var by_stage: Dictionary = {}
	for b: Dictionary in boosts:
		by_stage[int(b["stage"])] = b
	var corners := {1: "ac_wave", 2: "undercurrent", 3: "final_discharge"}
	var names := {1: "SPARK", 2: "SURGE", 3: "PLASMA"}
	for st: int in [1, 2, 3]:
		if not by_stage.has(st):
			_check(false, "no stage %d (%s) drift boost; boosts were %s" % [st, names[st], str(boosts)])
			continue
		var b: Dictionary = by_stage[st]
		_check(str(b["where"]) == corners[st], "%s was earned in %s, expected %s" % [names[st], b["where"], corners[st]])
		var want_factor: float = tune.drift_boost_factor[st - 1] + (tune.overdrive_bonus if bool(b["od"]) else 0.0)
		_check(absf(float(b["factor"]) - want_factor) < 0.06, "%s factor %.3f, expected %.2f" % [names[st], b["factor"], want_factor])
		_check(absf(float(b["time"]) - tune.drift_boost_time[st - 1]) < 0.02, "%s lasts %.2f s, expected %.2f" % [names[st], b["time"], tune.drift_boost_time[st - 1]])
	if by_stage.size() == 3:
		_check(float(by_stage[1]["factor"]) - (tune.overdrive_bonus if bool(by_stage[1]["od"]) else 0.0)
				< float(by_stage[2]["factor"]) - (tune.overdrive_bonus if bool(by_stage[2]["od"]) else 0.0)
				and float(by_stage[2]["factor"]) - (tune.overdrive_bonus if bool(by_stage[2]["od"]) else 0.0)
				< float(by_stage[3]["factor"]) - (tune.overdrive_bonus if bool(by_stage[3]["od"]) else 0.0),
				"the three boosts are not three different strengths: %s" % str(boosts))
		_check(float(by_stage[1]["time"]) < float(by_stage[2]["time"]) and float(by_stage[2]["time"]) < float(by_stage[3]["time"]),
				"the three boosts are not three different lengths")
	_check(boosts.size() == 3, "expected exactly three drift boosts, got %s" % str(boosts))
	var releases: Array = d.drift_releases
	_check(releases.size() == 3, "the script let go of %d drifts, expected 3: %s" % [releases.size(), str(releases)])

	# batteries: exact steps, a full meter, Overdrive
	for step: Array in log["charge_steps"]:
		var want := 0.30 if int(step[0]) == 1 else 0.15
		if not bool(step[2]) and float(step[1]) < want - 1.0e-6:
			continue                     # clamped at 100 %
		if not bool(step[2]):
			_check(absf(float(step[1]) - want) < 1.0e-6, "a battery of kind %d added %.4f" % [step[0], step[1]])
	_check(int(log["cells"]) >= 4, "only %d Cells collected" % log["cells"])
	_check(int(log["power"]) >= 1, "no Power Cell collected")
	_check(int(log["ready"]) >= 1, "the meter never filled (cells %d, power cells %d)" % [log["cells"], log["power"]])
	_check(d.overdrive_presses >= 1, "the script never pressed Overdrive")
	var od_start: Array = log["od_start"]
	var od_end: Array = log["od_end"]
	_check(od_start.size() >= 1, "Overdrive never started")
	_check(float(log["od_top"]) > tune.top_speed * 1.4, "top speed in Overdrive was only %.1f m/s" % log["od_top"])
	if od_start.size() >= 1 and od_end.size() >= 1:
		var lasted := float(od_end[0][1]) - float(od_start[0][1])
		_check(lasted >= tune.overdrive_duration - 0.05 and lasted < tune.overdrive_duration * 2.2, "the first Overdrive lasted %.2f s" % lasted)
	_check(int(log["pads"]) >= 3, "only %d boost pads hit" % log["pads"])

	# the jump
	var jumped: Array = log["jumped"]
	var landed: Array = log["landed"]
	_check(jumped.size() == 1 and landed.size() == 1, "jumps %s, landings %s" % [str(jumped), str(landed)])
	if jumped.size() == 1 and landed.size() == 1:
		_check(absf(float(jumped[0]) - float(f["gap"])) < 3.0, "took off at s = %.1f, the lip is at %.1f" % [jumped[0], f["gap"]])
		_check(float(landed[0]) > float(f["landing"]) and float(landed[0]) < float(f["landing_out"]) + 10.0,
				"landed at s = %.1f (landing zone %.1f .. %.1f)" % [landed[0], f["landing"], f["landing_out"]])
	_check(float(log["peak_h"]) > 0.3, "the jump peaked only %.2f m above the road line" % log["peak_h"])

	var st := race.stats_of(k)
	print("  lap %.2f s  top speed %.1f m/s (%.1f in Overdrive)  rail hits %d" % [k.lap_times[0] if not k.lap_times.is_empty() else -1.0,
			log["top"], log["od_top"], log["walls"]])
	print("  drift stages %s" % str(log["stages"]))
	for b: Dictionary in boosts:
		print("  %s in %s: x%.2f for %.2f s" % [names[int(b["stage"])], b["where"], b["factor"], b["time"]])
	print("  batteries: %d Cells, %d Power Cells; Overdrive ready %d, fired at s = %s, ended at s = %s" % [log["cells"], log["power"],
			log["ready"], str(od_start.map(func(e: Array) -> int: return int(e[0]))), str(od_end.map(func(e: Array) -> int: return int(e[0])))])
	print("  pads %d; jump: off at %s, down at %s, peak %.2f m" % [log["pads"], str(jumped), str(landed), log["peak_h"]])
	_check(int(st["pads"]) == int(log["pads"]), "race stats count %d pads, the kart reported %d" % [st["pads"], log["pads"]])
	_check(int(st["cells"]) == int(log["cells"]) and int(st["power_cells"]) == int(log["power"]), "race stats and kart signals disagree on batteries")

	race.free()
	if _fails.is_empty():
		print("TEST race_player: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_player: FAIL %d checks" % _fails.size())
		quit(1)
