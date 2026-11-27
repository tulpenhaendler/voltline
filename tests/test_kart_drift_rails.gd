extends SceneTree
## A rail and a kart in a slide (DESIGN.md section 6, "Drift").
##
## In a drift the nose points 45 degrees inside the path, and after a release the path
## comes round to the nose. Against the inside rail that is a trap: the bounce turns the
## kart's motion away, the nose still aims into the rail, and a slide that simply carried
## on would bring the kart straight back, again and again, further sideways each time
## (measured before this rule existed: nose more than 60 degrees off the direction of
## travel for up to 6 s, the kart driving up the road backwards under power). So a rail
## that leaves a kart out of shape ends its slide: Kart._knock_out() points the nose the
## way the kart is now going and plain grip takes over. Out of shape means
##   - further sideways than a slide goes (KartTuning.drift_slide_max()), or
##   - the drift over (a hard hit ends it) and the nose still aimed into that rail.
## A touch that leaves the kart in shape changes nothing: a light graze mid-drift, the
## outside rail (the nose points away from it).
##
##   1  the inside rail, hard, mid-drift: knocked out, nose along the way the kart goes,
##      nothing pulls it back in, and the direction of travel does not jump afterwards
##   2  a light graze of the inside rail: the drift lives, the slide carries on
##   3  unwinding into the inside rail after a release: knocked out the same way
##   4  the slide angle stays within drift_slide_max through all of it
##   5  crashes on the real track (a drift held into the inside rail of the hairpin, the
##      Capacitor Curve, the Undercurrent, the loop, the esses and a plain straight), for
##      three things a player may do next: the kart is never left sideways or backwards,
##      and one that steers back is on its way within a second
## Adapted from the verifier's test_dv_crash.gd.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# angle between the nose and the kart's motion in the road plane, degrees (0 when nearly stopped)
func _off(k: Kart) -> float:
	var flat := k.vel - k.up_dir * k.vel.dot(k.up_dir)
	if flat.length() < 3.0:
		return 0.0
	return rad_to_deg(flat.normalized().angle_to(k.heading))


func _initialize() -> void:
	_test_inside_hard()
	_test_inside_graze()
	_test_unwind_into_rail()
	_test_track_crashes()
	if _fails.is_empty():
		print("TEST kart_drift_rails: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_drift_rails: FAIL %d problem(s)" % _fails.size())
		quit(1)


func _road(half_width: float) -> TrackPath:
	return TrackBuilder.new(Transform3D.IDENTITY, 1.0, half_width).straight(3000.0).build(false)


func _kart(road: TrackPath, x0: float, sig: Dictionary) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(road, 300.0, x0)
	k.vel = k.heading * 40.0
	k.in_throttle = 1.0
	sig["hits"] = []
	sig["ends"] = []
	sig["boosts"] = 0
	k.wall_hit.connect(func(v: float) -> void: (sig["hits"] as Array).append(v))
	k.drift_ended.connect(func(st: int) -> void: (sig["ends"] as Array).append(st))
	k.boost_started.connect(func(_kind: StringName, _st: int) -> void: sig["boosts"] += 1)
	k.tick(DT)
	return k


# 1: a drift held with the stick fully in on a 16 m wide straight runs into the inside
# rail at some 50 degrees and 30 m/s.
func _test_inside_hard() -> void:
	var road := _road(8.0)
	var tune := KartTuning.new()
	var sig := {}
	var k := _kart(road, 0.0, sig)
	k.in_drift = true
	k.in_steer = 1.0
	var guard := 0
	var worst_slide := 0.0
	while (sig["hits"] as Array).is_empty() and guard < 600:
		k.tick(DT)
		guard += 1
		worst_slide = maxf(worst_slide, absf(k.slide_angle))
	var hits: Array = sig["hits"]
	_check(not hits.is_empty() and float(hits[0]) >= tune.wall_drift_cancel and k.x > 0.0, "inside rail, hard: no hard hit on the inside rail (hits %s, x %.1f)" % [str(hits), k.x])
	if hits.is_empty():
		k.free()
		return
	# on the tick of the hit
	_check(k.drift_dir == 0 and sig["ends"] == [0] and int(sig["boosts"]) == 0, "inside rail, hard: the drift should end without a boost (drift_dir %d, ended %s, boosts %d)" % [k.drift_dir, str(sig["ends"]), sig["boosts"]])
	_check(k.drift_phase == Kart.PHASE_NONE and k.slide_angle == 0.0 and k.hop_left == 0.0, "inside rail, hard: the kart is still in a slide after the hit (phase %d, slide %.1f deg)" % [k.drift_phase, rad_to_deg(k.slide_angle)])
	_check(_off(k) < 0.1, "inside rail, hard: the nose is %.1f deg off the way the kart is going right after the hit" % _off(k))
	var fr := road.frame_at(k.s)
	_check(k.heading.dot(-fr.basis.z) > 0.5 and k.heading.dot(fr.basis.x) < 0.0, "inside rail, hard: after the hit the nose should point down the road and away from the rail (along %.2f, toward the rail %.2f)"
			% [k.heading.dot(-fr.basis.z), k.heading.dot(fr.basis.x)])
	var v_left := k.vel.length()
	_check(v_left > 15.0, "inside rail, hard: only %.1f m/s left after the hit" % v_left)
	# hands off the stick and the button: it drives away from the rail and nothing snaps
	k.in_drift = false
	k.in_steer = 0.0
	var x_hit := k.x
	var last := k.vel.normalized()
	var step := 0.0
	var jump := 0.0
	var peak_off := 0.0
	for i in 60:
		k.tick(DT)
		var d := k.vel.normalized()
		var st := last.signed_angle_to(d, -k.up_dir)
		if i > 0:
			jump = maxf(jump, absf(st - step))
		step = st
		last = d
		peak_off = maxf(peak_off, _off(k))
	_check(hits.size() == 1, "inside rail, hard: hit the rail again within half a second of the first hit (%s)" % str(hits))
	_check(k.x < x_hit - 1.0, "inside rail, hard: half a second later the kart is still at the rail (x %.2f, it hit at %.2f)" % [k.x, x_hit])
	_check(rad_to_deg(jump) < 0.5, "inside rail, hard: after the bounce the direction of travel jumped %.2f deg" % rad_to_deg(jump))
	_check(peak_off < 1.0, "inside rail, hard: the nose came %.1f deg off the path again with the stick at rest" % peak_off)
	_check(worst_slide <= tune.drift_slide_max() + 1.0e-4, "inside rail, hard: the slide angle reached %.1f deg" % rad_to_deg(worst_slide))
	print("  inside rail, hard (%.1f m/s into it): drift over, no boost, nose along the path (%.2f deg off), %.1f m/s left; half a second on: %.1f m clear of the rail, no second hit, largest jump %.2f deg"
			% [hits[0], _off(k), v_left, x_hit - k.x, rad_to_deg(jump)])
	k.free()


# 2: a drift with the stick at rest from just beside the inside rail brushes it at a few m/s
# (with the stick out the path holds straight while the slide builds, and never gets there).
func _test_inside_graze() -> void:
	var road := _road(8.0)
	var tune := KartTuning.new()
	var limit := 8.0 - tune.radius
	var sig := {}
	var k := _kart(road, limit - 0.25, sig)
	k.in_drift = true
	k.in_steer = 1.0
	var touched := -1
	var slide_after := 0.0
	var worst_slide := 0.0
	for i in 150:
		if i > 0:
			k.in_steer = 0.0
		var n0 := (sig["hits"] as Array).size()
		var x0 := k.x
		k.tick(DT)
		worst_slide = maxf(worst_slide, absf(k.slide_angle))
		if touched < 0 and k.x >= limit - 1.0e-3 and x0 < limit - 1.0e-3:
			touched = i
			slide_after = k.slide_angle
			# the slide angle is the kart's own again
			var real := k.vel.signed_angle_to(k.heading, -k.up_dir)
			_check(absf(k.slide_angle - real) < 1.0e-3, "inside rail, graze: after the touch the slide angle is %.1f deg, the kart's own %.1f" % [rad_to_deg(k.slide_angle), rad_to_deg(real)])
		if (sig["hits"] as Array).size() > n0:
			_check(float((sig["hits"] as Array).back()) < 7.0, "inside rail, graze: the touch was a hard hit (%.1f m/s): not a test of a graze" % float((sig["hits"] as Array).back()))
	_check(touched >= 0, "inside rail, graze: the kart never touched the rail")
	# any touch of a rail ends the drift, and what it had charged is lost (drift_ended gives stage 0)
	_check(k.drift_dir == 0 and (sig["ends"] as Array) == [0] and k.boost_time <= 0.0, "inside rail, graze: a light touch should end the drift unpaid (drift_dir %d, ended %s, boost %.2f s)" % [k.drift_dir, str(sig["ends"]), k.boost_time])
	_check(worst_slide <= tune.drift_slide_max() + 1.0e-4, "inside rail, graze: the slide angle reached %.1f deg" % rad_to_deg(worst_slide))
	print("  inside rail, graze (%s m/s): the drift is over and unpaid, slide angle %.1f deg right after (level %.2f)" % [str((sig["hits"] as Array).map(func(v: float) -> float: return snappedf(v, 0.1))), rad_to_deg(slide_after), k.drift_level])
	k.free()


# 3: a short drift toward the inside rail, let go: the path comes round to the nose,
# which points at the rail.
func _test_unwind_into_rail() -> void:
	var road := _road(8.0)
	var tune := KartTuning.new()
	var sig := {}
	var k := _kart(road, 3.5, sig)
	k.in_drift = true
	k.in_steer = 1.0
	for _i in 66:
		k.tick(DT)
	_check(k.drift_dir == 1, "unwind into the rail: setup failed (no drift)")
	k.in_drift = false
	k.in_steer = 0.0
	var guard := 0
	var phase_before := k.drift_phase
	while (sig["hits"] as Array).is_empty() and guard < 240:
		phase_before = k.drift_phase
		k.tick(DT)
		guard += 1
	_check(not (sig["hits"] as Array).is_empty() and phase_before == Kart.PHASE_UNWIND, "unwind into the rail: the kart should reach the rail while its slide unwinds (phase %d, hits %s)" % [phase_before, str(sig["hits"])])
	_check(k.drift_phase == Kart.PHASE_NONE and k.slide_angle == 0.0 and _off(k) < 0.1, "unwind into the rail: after the hit the kart is still sliding (phase %d, slide %.1f deg, nose %.1f deg off the path)"
			% [k.drift_phase, rad_to_deg(k.slide_angle), _off(k)])
	var fr := road.frame_at(k.s)
	_check(k.heading.dot(fr.basis.x) <= 0.0, "unwind into the rail: after the hit the nose still points into the rail")
	var n_hits := (sig["hits"] as Array).size()
	for _i in 60:
		k.tick(DT)
	_check((sig["hits"] as Array).size() == n_hits, "unwind into the rail: the kart went back into the rail within half a second (%s)" % str(sig["hits"]))
	print("  unwinding into the inside rail (%.1f m/s): slide over, nose along the path, no second hit" % float((sig["hits"] as Array)[0]))
	k.free()


# 5: one crash on the real track. Returns what happened after the first rail hit.
func _crash(track: TrackPath, s0: float, x0: float, side: int, stick: float, policy: int, press_s: float) -> Dictionary:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, x0)
	k.vel = k.heading * 40.0
	k.in_throttle = 1.0
	var walls: Array = []
	k.wall_hit.connect(func(st: float) -> void: walls.append(st))
	var respawns := [0]
	k.respawned.connect(func() -> void: respawns[0] += 1)
	var out := {"hit": false, "v_hit": 0.0, "t60": 0, "t90": 0, "peak": 0.0, "back": 0, "recovered": -1.0, "slide": 0.0, "hits": 0, "respawns": 0}
	var pressed := false
	var hit := -1
	var press_i := -1
	var i := 0
	while i < 120 * 20:
		var fr := track.frame_at(k.s)
		var nose := atan2(k.heading.dot(fr.basis.x), k.heading.dot(-fr.basis.z))
		if hit < 0:
			if not pressed and track.s_diff(k.s, press_s) >= 0.0:
				pressed = true
				press_i = i
				k.in_drift = true
				k.in_steer = float(side)
			elif pressed:
				k.in_steer = stick * side
			else:
				k.in_steer = clampf(-(k.x - x0) * 0.2 - nose * 3.0, -1.0, 1.0)
		elif policy == 0:                                  # let go of everything but the throttle
			k.in_drift = false
			k.in_steer = 0.0
		elif policy == 1:                                  # keep holding the button and the stick
			k.in_drift = true
			k.in_steer = stick * side
		else:                                              # let go of the button, steer the nose back down the road
			k.in_drift = false
			k.in_steer = clampf(-nose * 2.0 - k.x / track.half_width_at(k.s) * 0.4, -1.0, 1.0)
		var p0 := k.progress
		k.tick(DT)
		out["slide"] = maxf(float(out["slide"]), absf(k.slide_angle))
		if hit < 0 and walls.size() > 0:
			hit = i
			out["hit"] = true
			out["v_hit"] = walls[0]
		elif hit >= 0:
			var off := _off(k)
			out["peak"] = maxf(float(out["peak"]), off)
			if off > 90.0:
				out["t90"] = int(out["t90"]) + 1
			if off > 60.0:
				out["t60"] = int(out["t60"]) + 1
			if k.progress < p0 - 1.0e-4 and not k.respawning:
				out["back"] = int(out["back"]) + 1
			var fr2 := track.frame_at(k.s)
			var nose2 := absf(rad_to_deg(atan2(k.heading.dot(fr2.basis.x), k.heading.dot(-fr2.basis.z))))
			if float(out["recovered"]) < 0.0 and off < 10.0 and nose2 < 30.0 and k.vel.length() > 30.0:
				out["recovered"] = (i - hit) * DT
			if i - hit == 480:
				break
		if pressed and hit < 0 and i - press_i > 120 * 8:
			break
		i += 1
	out["hits"] = walls.size()
	out["respawns"] = respawns[0]
	k.free()
	return out


func _test_track_crashes() -> void:
	var tune := KartTuning.new()
	var road := _road(8.0)
	var coil := Level.make_track()
	var f: Dictionary = Level.make_features()
	# name, track, s0, x0, side, stick, where the button goes down
	var cases: Array = [
		["straight 16 m wide", road, 300.0, 0.0, 1, 1.0, 310.0],
		["straight, stick neutral", road, 300.0, 0.0, 1, 0.0, 310.0],
		["hairpin, mid road", coil, float(f["hair_in"]) - 40.0, 0.0, -1, 1.0, float(f["hair_in"])],
		["hairpin, inside lane", coil, float(f["hair_in"]) - 40.0, -5.0, -1, 1.0, float(f["hair_in"])],
		["Capacitor Curve", coil, float(f["cap_in"]) - 40.0, 0.0, 1, 1.0, float(f["cap_in"])],
		["AC Wave bend 2", coil, float(f["ac_2"]) - 60.0, 0.0, 1, 1.0, float(f["ac_2"]) - 5.0],
		["Undercurrent, upside down", coil, float(f["inv_in"]) - 40.0, 0.0, 1, 1.0, float(f["inv_in"]) + 8.0],
		["loop", coil, float(f["loop_in"]) - 40.0, 0.0, 1, 1.0, float(f["loop_in"]) - 10.0],
	]
	var policies: Array = ["hands off", "keeps holding", "steers back"]
	var slowest := 0.0
	var worst_peak := 0.0
	var n := 0
	for c: Array in cases:
		for p in 3:
			var r := _crash(c[1], c[2], c[3], c[4], c[5], p, c[6])
			var tag := "crash, %s, %s" % [c[0], policies[p]]
			_check(bool(r["hit"]), "%s: the drift never reached a rail" % tag)
			if not bool(r["hit"]):
				continue
			n += 1
			_check(int(r["t90"]) == 0, "%s: the nose was more than 90 deg off the direction of travel for %.2f s (peak %.0f deg)" % [tag, int(r["t90"]) * DT, r["peak"]])
			_check(int(r["t60"]) <= 12, "%s: the nose was more than 60 deg off the direction of travel for %.2f s (peak %.0f deg)" % [tag, int(r["t60"]) * DT, r["peak"]])
			_check(int(r["back"]) <= 2, "%s: the kart moved back up the lap for %.2f s" % [tag, int(r["back"]) * DT])
			_check(float(r["slide"]) <= tune.drift_slide_max() + 1.0e-4, "%s: the slide angle reached %.0f deg" % [tag, rad_to_deg(float(r["slide"]))])
			if p == 2:
				_check(float(r["recovered"]) >= 0.0 and float(r["recovered"]) <= 1.0, "%s: facing down the road at 30 m/s again only after %.2f s" % [tag, r["recovered"]])
				slowest = maxf(slowest, float(r["recovered"]))
			worst_peak = maxf(worst_peak, float(r["peak"]))
	print("  %d crashes on a straight and in Coilspire's corners (hit at up to 34 m/s): nose never more than %.0f deg off the direction of travel afterwards; a kart that steers back is facing down the road at 30 m/s within %.2f s"
			% [n, worst_peak, slowest])
