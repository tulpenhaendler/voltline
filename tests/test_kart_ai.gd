extends SceneTree
## AIDriver: three clean laps of DemoTrack from a standing start through every
## feature, drifting and boosting, Overdrive, batteries, determinism, skill spread.

const DT := 1.0 / 120.0
const LAPS := 3

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


# Runs `laps` laps. Returns a result dictionary; per-tick invariants are checked when
# `strict` is set.
func _race(track: TrackPath, skill: float, seed_value: int, laps: int, strict: bool, opts: Dictionary = {}) -> Dictionary:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, track.length - 14.0, -2.0)
	var ai := AIDriver.new(k, track, skill, seed_value)
	if opts.has("pickups"):
		ai.set_pickups(opts["pickups"])
	var res := {"respawns": 0, "falls": 0, "walls": 0, "drifts": 0, "drift_boosts": [], "jumps": 0, "landings": 0,
			"overdrives": 0, "od_at": [], "sections": [], "max_speed": 0.0, "bad": "", "pick_dx": {}}
	k.respawned.connect(func() -> void: res["respawns"] += 1)
	k.fell_off.connect(func() -> void: res["falls"] += 1)
	k.wall_hit.connect(func(_strength: float) -> void: res["walls"] += 1)
	k.drift_started.connect(func(_dir: int) -> void: res["drifts"] += 1)
	k.jumped.connect(func() -> void: res["jumps"] += 1)
	k.landed.connect(func(_impact: float) -> void: res["landings"] += 1)
	k.overdrive_started.connect(func() -> void:
		res["overdrives"] += 1
		(res["od_at"] as Array).append(track.section_of(k.s)))
	k.boost_started.connect(func(kind: StringName, stage: int) -> void:
		if kind == &"drift":
			(res["drift_boosts"] as Array).append(stage))
	var charge_every_lap := bool(opts.get("charge", false))
	var charged_lap := 0
	var last_section := ""
	var ticks := 0
	var radius := k.tuning.radius
	var pick_list: Array = opts.get("pickups", [])
	var prev_s := k.s
	while k.lap_times.size() < laps and ticks < 120 * 60 * laps:
		if charge_every_lap and k.lap > charged_lap:
			charged_lap = k.lap
			for _i in 4:
				k.add_battery(1)
		ai.update(DT)
		k.tick(DT)
		ticks += 1
		res["max_speed"] = maxf(res["max_speed"], k.speed)
		var sec := track.section_of(k.s)
		if sec != last_section:
			last_section = sec
			(res["sections"] as Array).append(sec)
		# how close did it pass each battery
		for p: Dictionary in pick_list:
			var ps: float = p["s"]
			if track.s_diff(prev_s, ps) < 0.0 and track.s_diff(k.s, ps) >= 0.0:
				var key := "%.0f" % ps
				var dx := absf(k.x - float(p["x"]))
				(res["pick_dx"] as Dictionary)[key] = minf(dx, float((res["pick_dx"] as Dictionary).get(key, 1.0e9)))
		prev_s = k.s
		if strict and res["bad"] == "":
			if not (k.pos.is_finite() and k.vel.is_finite() and is_finite(k.s) and is_finite(k.x) and is_finite(k.h)):
				res["bad"] = "non-finite state at tick %d" % ticks
			elif k.grounded and k.h != 0.0:
				res["bad"] = "grounded with h = %.4f at s = %.1f" % [k.h, k.s]
			else:
				var lim := track.half_width_at(k.s) - radius + 1.0e-3
				if (track.has_wall(k.s, 1) and k.x > lim) or (track.has_wall(k.s, -1) and k.x < -lim):
					res["bad"] = "outside the rails: x = %.3f at s = %.1f (limit %.3f)" % [k.x, k.s, lim]
				elif k.grounded and not track.has_surface(k.s):
					res["bad"] = "grounded over the gap at s = %.1f" % k.s
	res["lap_times"] = k.lap_times.duplicate()
	res["time"] = k.race_clock
	res["final"] = Vector3(k.s, k.x, k.speed)
	res["finished"] = k.lap_times.size() >= laps
	k.free()
	return res


func _total(res: Dictionary) -> float:
	var t := 0.0
	for lt: float in res["lap_times"]:
		t += lt
	return t


# A driver that has raced, had its knobs changed and is then put back with reset() must
# drive exactly like a new one (RaceManager keeps its drivers from start to start), must
# not analyse the track again, and its cached speed plan must be the worked-out one.
func _test_reset(track: TrackPath) -> void:
	var karts: Array[Kart] = []
	for _i in 2:
		var k := Kart.new()
		k.visuals_enabled = false
		k.setup(track, track.length - 14.0, -2.0)
		karts.append(k)
	var fresh := AIDriver.new(karts[0], track, 0.8, 5)
	var used := AIDriver.new(karts[1], null, 0.8, 99)     # no track yet, another seed
	_check(used.analyses == 0, "reset: a driver made without a track analysed something")
	used.track = track
	used.prepare()
	used.prepare()
	_check(used.analyses == 1, "reset: prepare() analysed %d times, want once" % used.analyses)
	for i in 1500:
		if i == 900:
			# what a race does to a driver at the finish, and a tool might do besides
			used.use_overdrive = false
			used.throttle_cap = 0.5
			used.drift_max_stage = 0
			used.plan_brake = 9.0
			used.wobble = 3.0
		used.update(DT)
		karts[1].tick(DT)
	karts[1].setup(track, track.length - 14.0, -2.0)
	used.reset(5)
	used.prepare()
	_check(used.analyses == 1, "reset: reset() + prepare() analysed the track again")
	var same := true
	var at := -1
	for i in 120 * 45:
		fresh.update(DT)
		used.update(DT)
		karts[0].tick(DT)
		karts[1].tick(DT)
		if same and (karts[0].s != karts[1].s or karts[0].x != karts[1].x or karts[0].speed != karts[1].speed
				or karts[0].in_steer != karts[1].in_steer or karts[0].in_drift != karts[1].in_drift):
			same = false
			at = i
	_check(same, "reset: a driver put back with reset() drives differently from a new one (from tick %d)" % at)
	# a knob the analysis reads: prepare() notices
	used.line_width = 0.5
	used.prepare()
	_check(used.analyses == 2, "reset: prepare() did not re-analyse after line_width changed")
	# the speed plan: cached values against worked-out ones, everywhere on the lap
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst := 0.0
	var cached := 0
	for i in 6000:
		var s := rng.randf() * track.length if i % 3 != 0 else floorf(rng.randf() * track.length / track.ds) * track.ds + rng.randf() * 0.02
		var drift := i % 2 == 0
		var a := fresh._plan_speed(s, drift)
		var b := fresh._scan_speed(s, drift)
		worst = maxf(worst, absf(a - b))
	for table in fresh._plan:
		for v in table:
			if v >= 0.0:
				cached += 1
	print("  speed plan: %d of %d entries cached after the lap and 6000 probes; largest difference from the worked-out plan %.6f m/s" % [
			cached, fresh._plan[0].size() * 2, worst])
	_check(worst == 0.0, "plan: the cached speed plan differs from the worked-out one by %.6f m/s" % worst)
	_check(cached > 500, "plan: only %d entries were ever cached" % cached)
	for k in karts:
		k.free()


func _initialize() -> void:
	var track := DemoTrack.build()
	_test_reset(track)
	var order: Array = ["start", "loop", "corkscrew", "ramp", "gap", "landing", "wrap", "inverted", "untwist",
			"norail", "turn_right", "climb", "home"]

	# ---- three clean laps, every skill --------------------------------------------------
	var by_skill: Dictionary = {}
	for skill: float in [0.2, 0.5, 0.8, 1.0]:
		var r := _race(track, skill, 11, LAPS, true)
		by_skill[skill] = r
		var tag := "skill %.1f" % skill
		_check(r["finished"], "%s: did not finish %d laps" % [tag, LAPS])
		_check(r["bad"] == "", "%s: %s" % [tag, r["bad"]])
		_check(r["respawns"] == 0 and r["falls"] == 0, "%s: %d respawns, %d falls" % [tag, r["respawns"], r["falls"]])
		_check(r["jumps"] == LAPS and r["landings"] == LAPS, "%s: %d jumps, %d landings in %d laps" % [tag, r["jumps"], r["landings"], LAPS])
		# every section, in order, every lap
		var secs: Array = r["sections"]
		var want: Array = ["home"]
		for _l in LAPS:
			want.append_array(order)
		want.append("start")
		_check(secs == want, "%s: sections visited were %s" % [tag, str(secs)])
		print("  %s: laps %s  total %.2f s  drifts %d  drift boosts %s  rail hits %d  top %.1f m/s"
				% [tag, _fmt(r["lap_times"]), _total(r), r["drifts"], str(r["drift_boosts"]), r["walls"], r["max_speed"]])

	# ---- drifts the long bend (the helix) and earns boosts -----------------------------------
	# (the 90 degree right-hander before it is too short for a SPARK before the road bends
	# back: a drift there would pay nothing, so the drivers leave it alone)
	var good: Dictionary = by_skill[0.8]
	_check(int(good["drifts"]) >= LAPS, "drift: skill 0.8 drifted %d times in %d laps" % [good["drifts"], LAPS])
	_check((good["drift_boosts"] as Array).size() >= LAPS, "drift: skill 0.8 earned %d boosts in %d laps" % [(good["drift_boosts"] as Array).size(), LAPS])
	for skill: float in [0.2, 0.5, 0.8, 1.0]:
		var rr: Dictionary = by_skill[skill]
		_check(int(rr["drifts"]) == (rr["drift_boosts"] as Array).size(), "drift: skill %.1f started %d drifts and was paid for %d: it should not start one that cannot reach SPARK" % [skill, rr["drifts"], (rr["drift_boosts"] as Array).size()])
	var ace: Dictionary = by_skill[1.0]
	_check(3 in (ace["drift_boosts"] as Array), "drift: skill 1.0 never reached PLASMA in the helix: %s" % str(ace["drift_boosts"]))
	_check(float(good["max_speed"]) > 44.0, "drift: boosts should show in the top speed (%.1f)" % float(good["max_speed"]))

	# ---- different skills, different lap times -------------------------------------------------
	var prev_t := 1.0e9
	for skill: float in [0.2, 0.5, 0.8, 1.0]:
		var tt := _total(by_skill[skill])
		_check(tt < prev_t - 0.3, "skill: %.1f took %.2f s, the next lower skill %.2f s" % [skill, tt, prev_t])
		prev_t = tt

	# ---- deterministic for a seed ------------------------------------------------------------------
	var a := _race(track, 0.7, 5, 2, false)
	var b := _race(track, 0.7, 5, 2, false)
	var c := _race(track, 0.7, 6, 2, false)
	_check(a["lap_times"] == b["lap_times"] and a["final"] == b["final"] and a["drift_boosts"] == b["drift_boosts"],
			"determinism: same seed gave %s / %s" % [str(a["lap_times"]), str(b["lap_times"])])
	_check(a["final"] != c["final"], "determinism: a different seed should not drive the identical race")
	print("  seed 5 twice: %s and %s; seed 6: %s" % [_fmt(a["lap_times"]), _fmt(b["lap_times"]), _fmt(c["lap_times"])])

	# ---- uses Overdrive when the meter is full, and survives it ---------------------------------------
	var od := _race(track, 0.8, 11, LAPS, true, {"charge": true})
	_check(od["finished"] and od["bad"] == "", "overdrive run: %s" % ("did not finish" if od["bad"] == "" else od["bad"]))
	_check(int(od["overdrives"]) >= LAPS - 1, "overdrive run: fired %d times in %d laps with a full meter each lap" % [od["overdrives"], LAPS])
	_check(od["respawns"] == 0, "overdrive run: %d respawns" % od["respawns"])
	_check(float(od["max_speed"]) > 58.0, "overdrive run: top speed only %.1f" % float(od["max_speed"]))
	_check(_total(od) < _total(by_skill[0.8]) - 1.0, "overdrive run: %.2f s is not faster than %.2f s without" % [_total(od), _total(by_skill[0.8])])
	print("  with a full meter each lap: Overdrive x%d (in %s), total %.2f s, top %.1f m/s, respawns %d"
			% [od["overdrives"], str(od["od_at"]), _total(od), od["max_speed"], od["respawns"]])

	# ---- steers for batteries it can reach, ignores ones that are gone -----------------------------------
	var inv := float(track.marks["inverted"]) + 30.0
	var cork := float(track.marks["corkscrew"]) + 60.0
	var picks: Array = [{"s": inv, "x": 4.0, "kind": 0}, {"s": cork, "x": -4.5, "kind": 1, "available": false}]
	var pr := _race(track, 0.8, 11, 1, true, {"pickups": picks})
	var dx: Dictionary = pr["pick_dx"]
	_check(pr["finished"] and pr["bad"] == "" and pr["respawns"] == 0, "pickups: the run went wrong (%s)" % pr["bad"])
	_check(float(dx.get("%.0f" % inv, 99.0)) < 1.2, "pickups: passed %.2f m from the battery it should collect" % float(dx.get("%.0f" % inv, 99.0)))
	_check(float(dx.get("%.0f" % cork, 0.0)) > 2.0, "pickups: went for a battery marked unavailable (%.2f m)" % float(dx.get("%.0f" % cork, 0.0)))
	print("  batteries: passed %.2f m from the available one, %.2f m from the one that was gone"
			% [float(dx.get("%.0f" % inv, 99.0)), float(dx.get("%.0f" % cork, 0.0))])

	_test_rivals(track)
	_test_harder_road()

	if _fails.is_empty():
		print("TEST kart_ai: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_ai: FAIL %d problem(s)" % _fails.size())
		quit(1)


func _fmt(times: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for t: float in times:
		parts.append("%.2f" % t)
	return "[" + ", ".join(parts) + "]"


# A slower kart dead ahead on the same line: with set_rivals() the AI goes round it.
func _test_rivals(track: TrackPath) -> void:
	var gaps: Array = []
	for use_rivals: bool in [false, true]:
		var s0 := float(track.marks["inverted"]) - 40.0
		var k := Kart.new()
		k.visuals_enabled = false
		k.setup(track, s0, 0.0)
		k.vel = k.heading * 40.0
		var ai := AIDriver.new(k, track, 0.9, 3)
		ai.lane_bias = 0.0
		ai.wobble = 0.0
		var slow := Kart.new()
		slow.visuals_enabled = false
		slow.setup(track, s0 + 45.0, ai.line_at(s0 + 60.0))
		slow.vel = slow.heading * 15.0
		slow.in_throttle = 0.375
		if use_rivals:
			ai.set_rivals([k, slow])
		var pass_dx := -1.0
		for _i in 120 * 5:
			ai.update(DT)
			k.tick(DT)
			slow.tick(DT)
			if pass_dx < 0.0 and track.s_diff(k.s, slow.s) >= 0.0:
				pass_dx = absf(k.x - slow.x)
				break
		gaps.append(pass_dx)
		k.free()
		slow.free()
	_check(float(gaps[0]) >= 0.0 and float(gaps[0]) < 1.5, "rivals: without set_rivals the karts should share a line (passed %.2f m apart)" % float(gaps[0]))
	_check(float(gaps[1]) > 2.3, "rivals: with set_rivals the AI passed only %.2f m to the side" % float(gaps[1]))
	print("  passing a slower kart: %.2f m apart without set_rivals, %.2f m with" % [gaps[0], gaps[1]])


# Things DemoTrack does not have: esses, hairpins (one after a long straight), bends
# with no rails or one rail, a narrow open stretch with bends, a wrap round a tower.
# An open strip, so nothing has to close: the AI just has to reach the far end.
func _test_harder_road() -> void:
	var b := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0)
	b.straight(80.0)
	b.turn(70.0, 30.0).turn(-70.0, 30.0).turn(60.0, 28.0).turn(-60.0, 28.0)
	b.straight(40.0)
	b.turn(-180.0, 27.0, 20.0)
	b.straight(50.0)
	b.walls(false, false)
	b.width(5.0, 16.0)
	b.straight(30.0).turn(40.0, 45.0).straight(20.0).turn(-40.0, 45.0).straight(30.0)
	b.width(8.0, 16.0)
	b.walls(true, true)
	b.straight(40.0)
	b.walls(true, false)
	b.turn(90.0, 32.0)
	b.walls(true, true)
	b.straight(40.0)
	b.twist(90.0, 40.0).turn(200.0, 30.0).twist(-90.0, 40.0)
	b.straight(150.0)
	b.turn(180.0, 26.0)
	b.straight(30.0)
	b.walls(false, false)
	b.turn(-60.0, 40.0).straight(20.0).turn(60.0, 40.0)
	b.walls(true, true)
	b.straight(60.0)
	b.turn(-120.0, 70.0, 12.0)
	b.straight(120.0)
	var strip := b.build(false)
	var line := ""
	for skill: float in [0.3, 0.7, 1.0]:
		for seed_value: int in [1, 2]:
			for charged: bool in [false, true]:
				var k := Kart.new()
				k.visuals_enabled = false
				k.setup(strip, 5.0, 0.0)
				var ai := AIDriver.new(k, strip, skill, seed_value)
				var st := {"falls": 0, "walls": 0, "hard": 0}
				k.fell_off.connect(func() -> void: st["falls"] += 1)
				k.wall_hit.connect(func(strength: float) -> void:
					st["walls"] += 1
					if strength > 13.0:
						st["hard"] += 1)
				var ticks := 0
				var min_edge := 99.0
				while k.s < strip.length - 40.0 and ticks < 120 * 120:
					if charged and ticks % 1200 == 0 and not k.overdrive_active:
						for _i in 4:
							k.add_battery(1)
					ai.update(DT)
					k.tick(DT)
					ticks += 1
					if k.grounded and not (strip.has_wall(k.s, 1) and strip.has_wall(k.s, -1)):
						min_edge = minf(min_edge, strip.half_width_at(k.s) - absf(k.x))
				var tag := "harder road, skill %.1f seed %d%s" % [skill, seed_value, " + Overdrive" if charged else ""]
				_check(k.s >= strip.length - 40.0, "%s: stopped at s = %.0f of %.0f" % [tag, k.s, strip.length])
				_check(int(st["falls"]) == 0, "%s: fell off %d times" % [tag, st["falls"]])
				_check(int(st["walls"]) <= 3 and int(st["hard"]) == 0, "%s: %d rail hits (%d hard)" % [tag, st["walls"], st["hard"]])
				_check(min_edge > 1.2, "%s: got within %.2f m of an open edge" % [tag, min_edge])
				if seed_value == 1:
					line += "%.1f%s %.1f s (%d hits, edge %.1f m)  " % [skill, "+OD" if charged else "", ticks * DT, st["walls"], min_edge]
				k.free()
	print("  harder road (%.0f m): %s" % [strip.length, line])
