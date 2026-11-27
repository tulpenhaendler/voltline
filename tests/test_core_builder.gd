extends SceneTree
## TrackBuilder: marks, flags and widths after resampling, curvature signs, the closing
## connector, build_report, validate() and clearance_report().

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 16:
		_fails.append(msg)


func _near(a: float, b: float, tol: float, msg: String) -> void:
	_check(absf(a - b) <= tol, "%s: got %.4f, expected %.4f (tol %.4f)" % [msg, a, b, tol])


func _initialize() -> void:
	_test_marks_flags_widths()
	_test_curvature_signs()
	_test_connector_and_report()
	_test_validate_and_clearance()
	_test_demo_track()
	_test_misc()
	if _fails.is_empty():
		print("TEST core_builder: PASS")
	else:
		print("TEST core_builder: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


# rounded rectangle, left turns of radius 40, starts in the middle of a straight
func _rectangle(turn_deg: float, bank_deg: float = 0.0) -> TrackBuilder:
	var b := TrackBuilder.new()
	b.straight(40.0).turn(turn_deg, 40.0, bank_deg).straight(100.0).turn(turn_deg, 40.0, bank_deg)
	b.straight(80.0).turn(turn_deg, 40.0, bank_deg).straight(100.0).turn(turn_deg, 40.0, bank_deg).straight(40.0)
	return b


func _test_marks_flags_widths() -> void:
	var b := TrackBuilder.new()
	b.straight(5.0)
	b.mark("pre")
	b.straight(15.0)
	b.mark("start")
	b.straight(20.0)
	b.mark("t1")                       # u = 40
	b.turn(90.0, 40.0)
	b.mark("s2")                       # 40 + 62.83
	b.straight(10.0)
	b.mark("gap")                      # +10
	b.surface(false)
	b.straight(12.0)
	b.surface(true)
	b.mark("land")
	b.straight(8.0)
	b.mark("left_open")
	b.walls(false, true)
	b.straight(20.0)
	b.walls(true, true)
	b.mark("narrow")
	b.width(5.0, 20.0)
	b.straight(30.0)                   # total straight = 10+12+8+20+30+20 = 100
	b.mark("widen")
	b.width(8.0, 10.0)
	b.straight(20.0)
	b.turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(40.0)
	var t := b.build()
	var m := t.marks
	var quarter := PI * 0.5 * 40.0
	_near(float(m["start"]), 0.0, 1.0e-6, "start mark")
	_near(float(m["t1"]), 20.0, 0.02, "mark t1")
	_near(float(m["s2"]), 20.0 + quarter, 0.02, "mark s2")
	_near(float(m["gap"]), 30.0 + quarter, 0.02, "mark gap")
	_near(float(m["land"]), 42.0 + quarter, 0.02, "mark land")
	_near(float(m["pre"]), t.length - 15.0, 0.02, "mark before the start wraps to the end of the lap")
	# t1 sits where a turn begins: curvature has already started to ramp in there
	_check(t.pos_at(float(m["t1"])).distance_to(Vector3(0, 0, -40)) < 0.15, "mark t1 is not at its world position")
	_check(t.pos_at(float(m["start"])).distance_to(Vector3(0, 0, -20)) < 0.01, "start is not at its world position")
	_check(t.pos_at(float(m["pre"])).distance_to(Vector3(0, 0, -5)) < 0.01, "pre is not at its world position")
	_check(t.section_of(1.0) == "start" and t.section_of(float(m["t1"]) + 1.0) == "t1"
			and t.section_of(float(m["gap"]) + 3.0) == "gap" and t.section_of(float(m["pre"]) + 1.0) == "pre"
			and t.section_of(float(m["pre"]) - 1.0) == "widen", "section_of")
	var sm := t.sorted_marks()
	_check(sm.size() == 9 and String(sm[0]["name"]) == "start" and String(sm[8]["name"]) == "pre", "sorted_marks order")

	# gap: flags survive resampling to within one sample
	var g0 := float(m["gap"])
	var g1 := float(m["land"])
	_check(t.has_surface(g0 - 0.6) and t.has_surface(g1 + 0.6), "road missing next to the gap")
	var zero := 0
	for i in t.count:
		if t.surface[i] == 0:
			zero += 1
			_check(i * t.ds > g0 - 1.0 and (i + 1) * t.ds < g1 + 1.0, "gap flag outside the gap at s=%.1f" % (i * t.ds))
	_check(absi(zero - 12) <= 1, "gap is %d samples long, expected 12" % zero)
	var s := g0 + 0.6
	while s < g1 - 0.6:
		_check(not t.has_surface(s), "road inside the gap at s=%.1f" % s)
		_check(not t.has_wall(s, -1) and not t.has_wall(s, 1), "rail inside the gap at s=%.1f" % s)
		s += 0.5
	var gaps := t.gaps()
	_check(gaps.size() == 1, "gaps() should list one gap")
	if gaps.size() == 1:
		_near(float(gaps[0]["s0"]), g0, 0.51, "gaps()[0].s0")
		_near(float(gaps[0]["s1"]), g1, 0.51, "gaps()[0].s1")
	_check((t.build_report["gaps"] as Array).size() == 1, "build_report.gaps")

	# walls
	var w0 := float(m["left_open"])
	var w1 := float(m["narrow"])
	s = w0 + 0.6
	while s < w1 - 0.6:
		_check(not t.has_wall(s, -1) and t.has_wall(s, 1), "wall flags wrong at s=%.1f" % s)
		s += 0.5
	_check(t.has_wall(w0 - 0.6, -1) and t.has_wall(w1 + 0.6, -1), "left rail missing outside the open stretch")
	_check(t.has_wall(5.0, -1) and t.has_wall(5.0, 1), "rails missing on the start straight")

	# widths: smoothstep blends
	var n0 := float(m["narrow"])
	_near(t.half_width_at(n0 - 2.0), 8.0, 1.0e-3, "width before the blend")
	_near(t.half_width_at(n0 + 10.0), 6.5, 0.02, "width half way through the blend")
	_near(t.half_width_at(n0 + 5.0), 8.0 - 3.0 * (3.0 * 0.0625 - 2.0 * 0.015625), 0.02, "width a quarter through the blend")
	_near(t.half_width_at(n0 + 20.0), 5.0, 0.01, "width after the blend")
	_near(t.half_width_at(n0 + 29.0), 5.0, 1.0e-3, "narrow width holds")
	var wd := float(m["widen"])
	_near(t.half_width_at(wd + 5.0), 6.5, 0.02, "width half way back")
	_near(t.half_width_at(wd + 11.0), 8.0, 1.0e-3, "width restored")
	_check(t.validate().is_empty(), "marks/flags track should validate: " + "; ".join(t.validate()))


func _test_curvature_signs() -> void:
	# pure left turns
	var left := _rectangle(90.0).build()
	var mid := 40.0 + PI * 0.25 * 40.0
	_near(left.curv_yaw_at(mid), 1.0 / 40.0, 0.0006, "left turn curv_yaw")
	_near(left.curv_pitch_at(mid), 0.0, 1.0e-4, "left turn curv_pitch")
	_near(left.curv_yaw_at(20.0), 0.0, 1.0e-4, "straight curv_yaw")
	_check(left.validate().is_empty(), "left rectangle should validate: " + "; ".join(left.validate()))
	_check(float(left.build_report["closure_distance"]) < 0.05, "rectangle should close by itself (%.3f m)" % float(left.build_report["closure_distance"]))
	# pure right turns
	var right := _rectangle(-90.0).build()
	_near(right.curv_yaw_at(mid), -1.0 / 40.0, 0.0006, "right turn curv_yaw")
	_check(right.pos_at(mid).x > 5.0, "right turn should move toward +x")
	_check(left.pos_at(mid).x < -5.0, "left turn should move toward -x")
	# banked left turn: road normal leans to the inside, curvature splits into yaw and pitch
	var banked := _rectangle(90.0, 20.0).build()
	_near(banked.curv_yaw_at(mid), cos(deg_to_rad(20.0)) / 40.0, 0.0008, "banked turn curv_yaw")
	_near(banked.curv_pitch_at(mid), sin(deg_to_rad(20.0)) / 40.0, 0.0008, "banked turn curv_pitch")
	_near(banked.up_at(mid).y, cos(deg_to_rad(20.0)), 0.002, "bank angle in the middle of the turn")
	_check(banked.pos_at(mid).distance_to(left.pos_at(mid)) < 1.0e-3, "bank must not move the centre line")
	_check(banked.up_at(mid).dot(-banked.right_at(mid) * Vector3(1, 0, 1)) > 0.0, "left turn must bank to the left")
	_near(banked.up_at(100.0 + PI * 20.0 + 0.0).y, 1.0, 1.0e-3, "bank must be gone in the middle of the long straight")
	_check(banked.validate().is_empty(), "banked rectangle should validate")

	# loop: concave, + pitch
	var b := TrackBuilder.new()
	b.straight(30.0)
	b.mark("start")
	b.straight(30.0)
	b.mark("loop")
	b.loop(20.0, 24.0)
	b.mark("after")
	b.straight(40.0)
	# back round: the far side is 24 m shorter because the loop moved us 24 m to the right
	b.turn(90.0, 40.0).straight(64.0).turn(90.0, 40.0).straight(164.0).turn(90.0, 40.0).straight(40.0).turn(90.0, 40.0).straight(24.0)
	var lp := b.build()
	var top := (float(lp.marks["loop"]) + float(lp.marks["after"])) * 0.5
	var helix := 20.0 / (400.0 + pow(24.0 / TAU, 2.0))
	_near(lp.curv_pitch_at(top), helix, 0.001, "loop curv_pitch (helix curvature)")
	_check(lp.curv_pitch_at(top) > 0.9 / 20.0, "loop curv_pitch should be close to +1/R")
	_near(lp.curv_yaw_at(top), 0.0, 0.002, "loop curv_yaw")
	_check(lp.up_at(top).y < -0.95, "top of the loop should be upside down")
	_near(lp.pos_at(top).y, 40.0, 1.5, "top of the loop height")
	var entry := lp.pos_at(float(lp.marks["loop"]) - 10.0)
	var exit := lp.pos_at(float(lp.marks["after"]) + 10.0)
	_near(exit.x - entry.x, 24.0, 0.5, "loop exit must be shift_right to the right of the entry")
	_near(exit.y - entry.y, 0.0, 0.3, "loop must come back to its entry height")
	_check(lp.validate().is_empty(), "loop circuit should validate: " + "; ".join(lp.validate()))
	_check(lp.clearance_report(12.0, 60.0).is_empty(), "offset loop should be clear of itself")

	# crest on an open strip: valley (+), crest (-), valley (+); twist sign
	var c := TrackBuilder.new()
	c.straight(30.0)
	c.mark("up")
	c.pitch(20.0, 60.0)
	c.mark("crest")
	c.pitch(-40.0, 50.0)
	c.mark("down")
	c.pitch(20.0, 60.0)
	c.mark("flat")
	c.straight(30.0)
	c.mark("roll")
	c.twist(90.0, 40.0)
	c.straight(20.0)
	var cr := c.build(false)
	var s_crest := (float(cr.marks["crest"]) + float(cr.marks["down"])) * 0.5
	_near(cr.curv_pitch_at(s_crest), -1.0 / 50.0, 0.0006, "crest curv_pitch")
	_check(cr.curv_pitch_at((float(cr.marks["up"]) + float(cr.marks["crest"])) * 0.5) > 0.012, "valley before the crest should be +")
	_check(cr.curv_pitch_at((float(cr.marks["down"]) + float(cr.marks["flat"])) * 0.5) > 0.012, "valley after the crest should be +")
	_check(cr.pos_at(s_crest).y > 5.0, "crest should be above the start")
	_near(cr.fwd_at(float(cr.marks["flat"]) + 15.0).y, 0.0, 1.0e-4, "pitch angles must cancel exactly")
	_near(cr.curv_twist_at(float(cr.marks["roll"]) + 20.0), PI * 0.5 / 40.0, 0.0006, "twist rate")
	var end_up := cr.up_at(cr.length)
	_check(end_up.distance_to(Vector3.RIGHT) < 1.0e-3, "twist(+90) must roll up onto +right, got %s" % str(end_up))
	_near(float(cr.marks["up"]), 30.0, 0.02, "open strip mark s")
	_near(cr.length, c.cursor(), 0.02, "open strip length")
	_check(cr.validate().is_empty(), "crest strip should validate: " + "; ".join(cr.validate()))

	# convex wrap: 180 deg of negative pitch turns the road upside down and reverses it
	var w := TrackBuilder.new()
	w.straight(20.0).pitch(-180.0, 20.0).straight(20.0)
	var wr := w.build(false)
	_check(wr.up_at(wr.length).distance_to(Vector3.DOWN) < 1.0e-3 and wr.fwd_at(wr.length).distance_to(Vector3.BACK) < 1.0e-3,
			"wrap should end upside down, heading back")
	_near(wr.curv_pitch_at(20.0 + PI * 10.0), -1.0 / 20.0, 0.0006, "wrap curv_pitch")
	_check(wr.pos_at(wr.length).y < -38.0, "wrap should end about 40 m lower")

	# helix: yaw with shift_up climbs without changing the turn
	var hb := TrackBuilder.new()
	hb.straight(20.0).segment(TAU * 30.0, 360.0, 0.0, 0.0, 0.0, 30.0).straight(20.0)
	var hx := hb.build(false)
	_near(hx.pos_at(hx.length).y, 30.0, 0.05, "helix should climb shift_up metres")
	_near(hx.fwd_at(hx.length).y, 0.0, 1.0e-3, "helix should end level")
	_check(hx.fwd_at(hx.length).distance_to(Vector3.FORWARD) < 1.0e-3, "helix should end on its starting heading")
	_near(hx.length, 40.0 + sqrt(pow(TAU * 30.0, 2.0) + 900.0), 1.0, "helix road length is the hypotenuse")


func _test_connector_and_report() -> void:
	# ends about 50 m short, a few metres to the side, 10 degrees off its starting
	# heading and with 20 degrees of roll left over
	var b := TrackBuilder.new()
	b.straight(30.0)
	b.mark("start")
	b.straight(50.0).turn(90.0, 40.0).straight(60.0).turn(90.0, 40.0).straight(170.0)
	b.turn(90.0, 40.0).straight(45.0).turn(80.0, 40.0).straight(8.0).twist(20.0, 30.0).straight(8.0)
	var t := b.build()
	var r := t.build_report
	for key: String in ["closed", "raw_length", "length", "count", "ds", "closure_distance", "closure_offset",
			"closure_angle_deg", "connector_length", "connector_min_radius", "twist_correction_deg",
			"connector_s0", "connector_s1", "min_radius", "min_radius_s", "max_up_step_deg", "max_up_step_s",
			"ends_straight", "gaps"]:
		_check(r.has(key), "build_report lacks " + key)
	if not _fails.is_empty():
		return
	_check(bool(r["closed"]) and bool(r["ends_straight"]), "report flags")
	_near(float(r["raw_length"]), b.cursor(), 1.0e-6, "raw_length")
	_near(float(r["length"]), t.length, 1.0e-6, "report length")
	_check(int(r["count"]) == t.count, "report count")
	_check(float(r["closure_distance"]) > 30.0 and float(r["closure_distance"]) < 90.0, "closure_distance %.1f" % float(r["closure_distance"]))
	_near(float(r["closure_angle_deg"]), 10.0, 0.05, "closure_angle_deg")
	_check(float(r["connector_length"]) >= float(r["closure_distance"]), "connector shorter than the gap it bridges")
	_near(t.length, float(r["raw_length"]) + float(r["connector_length"]), 0.05, "length = program + connector")
	_check(float(r["connector_min_radius"]) > 40.0, "connector radius %.1f" % float(r["connector_min_radius"]))
	_near(float(r["twist_correction_deg"]), -20.0, 0.5, "twist_correction_deg")
	_near(float(r["connector_s1"]), t.length - 30.0, 0.05, "connector must end where the program begins")
	_check((r["closure_offset"] as Vector3).z > 30.0, "closure_offset.z should be the distance ahead")
	_check(t.validate().is_empty(), "connector track should validate: " + "; ".join(t.validate()))
	# across the connector everything is continuous
	var worst_up := 0.0
	var worst_f := 0.0
	for i in t.count:
		var j := (i + 1) % t.count
		worst_up = maxf(worst_up, rad_to_deg(t.up[i].angle_to(t.up[j])))
		worst_f = maxf(worst_f, rad_to_deg(t.fwd[i].angle_to(t.fwd[j])))
	_check(worst_up < 2.5, "up jumps %.2f deg somewhere" % worst_up)
	_check(worst_f < 1.6, "fwd jumps %.2f deg somewhere" % worst_f)
	_check(t.up_at(0.0).distance_to(Vector3.UP) < 1.0e-3 and t.fwd_at(0.0).distance_to(Vector3.FORWARD) < 1.0e-3,
			"start frame must equal the builder's start frame")
	_check(t.pos_at(float(r["connector_s1"])).distance_to(Vector3.ZERO) < 0.01, "connector must land on the builder origin")
	# the connector is flagged like the last segment and blends width back
	var cs := float(r["connector_s0"]) + float(r["connector_length"]) * 0.5
	_check(t.has_surface(cs) and t.has_wall(cs, -1) and t.has_wall(cs, 1), "connector flags")
	_near(float(r["min_radius"]), 40.0, 1.0, "min_radius")
	_check(float(r["max_up_step_deg"]) < 2.5 and float(r["max_up_step_deg"]) > 0.3, "max_up_step_deg %.2f" % float(r["max_up_step_deg"]))

	# width that differs at the end blends back along the connector
	var wb := TrackBuilder.new()
	wb.straight(40.0).turn(90.0, 40.0).straight(60.0).turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0)
	wb.width(5.0, 20.0)
	wb.straight(60.0).turn(90.0, 40.0).straight(10.0)
	var wt := wb.build()
	_check(wt.validate().is_empty(), "width connector track should validate: " + "; ".join(wt.validate()))
	_near(wt.half_width_at(0.0), 8.0, 0.01, "width at the start after closing")
	_near(wt.half_width_at(float(wt.build_report["connector_s0"]) - 1.0), 5.0, 0.01, "width before the connector")
	_check(float(wt.build_report["connector_length"]) > 20.0, "width test needs a real connector")


func _test_validate_and_clearance() -> void:
	# tight turn
	var a := TrackBuilder.new()
	a.straight(40.0).turn(90.0, 4.0).straight(100.0).turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(30.0)
	var pa := a.build().validate()
	_check(_has(pa, "bends tighter"), "validate should flag a 4 m turn: " + "; ".join(pa))
	# brutal twist
	var b := _rectangle(90.0)
	b.twist(360.0, 20.0)
	b.straight(10.0)
	var pb := b.build().validate()
	_check(_has(pb, "up vector turns too fast"), "validate should flag a 360 deg twist in 20 m: " + "; ".join(pb))
	# program that runs away from its start: the connector has to double back
	var c := TrackBuilder.new()
	c.straight(100.0)
	var tc := c.build()
	var pc := tc.validate()
	_check(_has(pc, "connector"), "validate should flag an impossible connector: " + "; ".join(pc))
	# width step
	var d := _rectangle(90.0)
	d.width(3.0, 0.5)
	d.straight(10.0)
	d.width(8.0, 0.5)
	d.straight(10.0)
	var pd := d.build().validate()
	_check(_has(pd, "half-width jumps"), "validate should flag a width step: " + "; ".join(pd))
	# program that begins inside a turn
	var e := TrackBuilder.new()
	e.turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(80.0)
	var pe := e.build().validate()
	_check(_has(pe, "begin and end with a straight"), "validate should flag a program that starts in a turn: " + "; ".join(pe))
	# residual roll with no room to undo it
	var f := _rectangle(90.0)
	f.twist(170.0, 60.0)
	var tf := f.build()
	_check(not tf.validate().is_empty(), "validate should flag a track that closes upside down")

	# clearance: a loop without sideways shift runs into itself
	var g := TrackBuilder.new()
	g.straight(60.0).loop(20.0, 0.0).straight(60.0)
	var tg := g.build(false)
	var rep := tg.clearance_report(12.0, 60.0)
	_check(rep.size() >= 1, "clearance_report should flag a loop with no shift")
	if rep.size() >= 1:
		var first: Dictionary = rep[0]
		_check(first.has("s_a") and first.has("s_b") and first.has("distance"), "clearance entry keys")
		_check(float(first["distance"]) < 12.0 and float(first["s_b"]) - float(first["s_a"]) > 60.0, "clearance entry values")
		_check(rep.size() <= 6, "clearance_report should cluster (got %d entries)" % rep.size())
	_check(tg.clearance_report(12.0, 400.0).is_empty(), "skip_s longer than the strip should silence the report")
	# flat figure of eight crossing itself at one point
	var h := TrackBuilder.new()
	h.straight(40.0).turn(270.0, 40.0).straight(160.0).turn(-270.0, 40.0).straight(40.0)
	var th := h.build()
	var rep2 := th.clearance_report(12.0, 60.0)
	_check(rep2.size() >= 1 and rep2.size() <= 4, "figure of eight should report its crossing (%d entries)" % rep2.size())
	if rep2.size() >= 1:
		_check(float((rep2[0] as Dictionary)["distance"]) < 2.0, "crossing distance should be near zero")


func _test_demo_track() -> void:
	var t := DemoTrack.build()
	var r := t.build_report
	_check(t.length > 850.0 and t.length < 950.0, "DemoTrack length %.0f" % t.length)
	_check(float(r["connector_length"]) > 5.0 and float(r["connector_length"]) < 250.0, "DemoTrack connector length %.1f" % float(r["connector_length"]))
	_check(float(r["connector_min_radius"]) >= 40.0, "DemoTrack connector radius %.1f" % float(r["connector_min_radius"]))
	_check(absf(float(r["twist_correction_deg"])) < 2.0, "DemoTrack twist correction %.2f" % float(r["twist_correction_deg"]))
	_check(float(r["closure_angle_deg"]) < 2.0, "DemoTrack closure angle %.2f" % float(r["closure_angle_deg"]))
	_check(float(r["min_radius"]) >= 16.0, "DemoTrack min radius %.1f" % float(r["min_radius"]))
	_check(bool(r["ends_straight"]), "DemoTrack ends_straight")
	_check((r["gaps"] as Array).size() == 1, "DemoTrack should have exactly one gap")
	var problems := t.validate()
	_check(problems.is_empty(), "DemoTrack validate: " + "; ".join(problems))
	var clear := t.clearance_report(12.0, 60.0)
	_check(clear.is_empty(), "DemoTrack clearance: " + str(clear))
	# deterministic
	var t2 := DemoTrack.build()
	_check(t2.count == t.count and t2.pos[t.count / 2].is_equal_approx(t.pos[t.count / 2]), "DemoTrack.build() must be deterministic")


func _test_misc() -> void:
	# sample spacing parameter, non-identity start
	var start := Transform3D(Basis(Vector3(0.3, 1.0, 0.2).normalized(), 0.8), Vector3(10, 20, -30))
	var b := TrackBuilder.new(start, 0.5, 6.0)
	b.mark("start")
	b.straight(40.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(40.0)
	var t := b.build()
	_near(t.ds, 0.5, 0.005, "ds parameter")
	_near(t.half_width_at(3.0), 6.0, 1.0e-4, "half_width parameter")
	var f := t.frame_at(0.0)
	_check(f.origin.distance_to(start.origin) < 1.0e-3, "start origin")
	_check(f.basis.x.distance_to(start.basis.x) < 1.0e-3 and f.basis.y.distance_to(start.basis.y) < 1.0e-3
			and f.basis.z.distance_to(start.basis.z) < 1.0e-3, "start basis must be Basis(right, up, -fwd) of the start transform")
	_check(t.validate().is_empty(), "tilted rectangle should validate: " + "; ".join(t.validate()))
	# smoothing: curvature ramps in, it does not step
	var worst := 0.0
	for i in t.count:
		worst = maxf(worst, absf(t.curv_yaw[(i + 1) % t.count] - t.curv_yaw[i]))
	_check(worst < 0.0035, "curvature steps by %.4f per sample; smoothing is not working" % worst)
	# persistent bank overlay
	var c := TrackBuilder.new()
	c.straight(40.0)
	c.bank(15.0)
	c.straight(60.0)
	c.bank(0.0)
	c.straight(40.0)
	var ct := c.build(false)
	_near(rad_to_deg(ct.up_at(70.0).angle_to(Vector3.UP)), 15.0, 0.05, "bank() overlay angle")
	_check(ct.up_at(70.0).x > 0.2, "bank(+) must roll right")
	_near(ct.up_at(130.0).y, 1.0, 1.0e-4, "bank() must be removable")
	_check(ct.pos_at(70.0).distance_to(Vector3(0, 0, -70)) < 1.0e-3, "bank() must not move the centre line")
	# empty builder does not crash
	# (prints one expected engine error line, so it is not exercised here)


func _has(problems: PackedStringArray, needle: String) -> bool:
	for p in problems:
		if p.contains(needle):
			return true
	return false
