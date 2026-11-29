extends SceneTree
## Forks (DESIGN.md section 12): TrackFork.link() on DemoFork's two laps (where the
## split, the gores, the joins and the merge are, the soft edges, the conversions
## between the laps, alt_inner_edge), the wall bytes and the rail flare in TrackPath,
## what the meshes draw on a soft edge, and two forks on one lap.
##
##   godot --headless --path . --script res://tests/test_core_fork.gd

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _near(a: float, b: float, tol: float, msg: String) -> void:
	_check(absf(a - b) <= tol, "%s: got %.4f, expected %.4f (tol %.4f)" % [msg, a, b, tol])


func _initialize() -> void:
	var main := DemoFork.build()
	_check(main != null and main.forks.size() == 1, "DemoFork.build() should come with one fork")
	if main != null and main.forks.size() == 1:
		var f: TrackFork = main.forks[0]
		_test_demo(main, f)
		_test_measures(main, f)
		_test_soft_bytes(main, f)
		_test_flares(main, f)
		_test_conversions(main, f)
		_test_shared_road(main, f)
		_test_inner_edge(main, f)
		_test_meshes(main, f)
	_test_flare_rules()
	_test_old_tracks()
	_test_two_forks()
	if _fails.is_empty():
		print("TEST core_fork: PASS")
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST core_fork: FAIL %d problem(s)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


# ---------------------------------------------------------------------------
# DemoFork: the circuit itself
# ---------------------------------------------------------------------------

func _test_demo(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	_check(DemoFork.build() == main and DemoFork.alt() == alt and DemoFork.fork() == f, "DemoFork: build() / alt() / fork() are one cached circuit")
	_check(main.closed and alt.closed, "DemoFork: both laps are closed")
	_check(main.validate().is_empty(), "DemoFork: the main lap should validate: " + "; ".join(main.validate()))
	_check(alt.validate().is_empty(), "DemoFork: the alt lap should validate: " + "; ".join(alt.validate()))
	_check(main.length > 800.0 and main.length < 1100.0, "DemoFork: the main lap is %.0f m, want 800 to 1100" % main.length)
	_check(alt.forks.is_empty(), "DemoFork: only the main lap lists the fork")
	# both laps close the same way: a short straight connector onto the same start
	var rm := main.build_report
	var ra := alt.build_report
	_near(float(rm["connector_length"]), DemoFork.CONNECTOR, 0.3, "DemoFork: main lap's connector")
	_near(float(ra["connector_length"]), DemoFork.CONNECTOR, 0.3, "DemoFork: alt lap's connector")
	_check((rm["closure_offset"] as Vector3).distance_to(Vector3(0.0, 0.0, float(rm["connector_length"]))) < 2.0e-3
			and (ra["closure_offset"] as Vector3).distance_to(Vector3(0.0, 0.0, float(ra["connector_length"]))) < 2.0e-3,
			"DemoFork: both programs should end straight behind their start (main %s, alt %s)" % [str(rm["closure_offset"]), str(ra["closure_offset"])])
	_check(float(rm["closure_angle_deg"]) < 0.01 and float(ra["closure_angle_deg"]) < 0.01, "DemoFork: both programs should end pointing at their start")
	_check(main.pos_at(0.0).distance_to(alt.pos_at(0.0)) < 1.0e-3, "DemoFork: the start line is one place on both laps")
	# both programs are a whole number of builder steps long (what makes the shared road identical)
	for r: Dictionary in [rm, ra]:
		var steps := float(r["raw_length"]) / TrackBuilder.STEP
		_check(absf(steps - roundf(steps)) < 1.0e-6, "DemoFork: a program is %.6f builder steps long, want a whole number" % steps)
	# the solved straight really is the one that brings the alt branch back
	_near(DemoFork._branch_advance(true, DemoFork.solve_top_out()), DemoFork._branch_advance(false, 0.0), 2.0e-4,
			"DemoFork: both branches should advance the same distance along the trunk")
	# marks
	for nm: String in ["start", "turn_1", "back", "fork", "rejoin", "turn_2", "home"]:
		_check(main.marks.has(nm), "DemoFork: the main lap lacks the mark " + nm)
	for nm: String in ["start", "turn_1", "back", "fork_alt", "rejoin", "turn_2", "home"]:
		_check(alt.marks.has(nm), "DemoFork: the alt lap lacks the mark " + nm)
	_check(not main.marks.has("fork_alt") and not alt.marks.has("fork"), "DemoFork: each lap names its own branch")
	if not _fails.is_empty():
		return
	_near(float(main.marks["fork"]), float(alt.marks["fork_alt"]), 1.0e-3, "DemoFork: both branches are marked at the same s")
	_near(float(alt.marks["rejoin"]) - float(main.marks["rejoin"]), f.shift, 2.0e-3, "DemoFork: the rejoin marks are `shift` apart")
	_near(float(alt.marks["home"]) - float(main.marks["home"]), f.shift, 2.0e-3, "DemoFork: the home marks are `shift` apart")
	var mid_main := (f.gore_main + f.join_main) * 0.5
	var mid_alt := (f.gore_alt + f.join_alt) * 0.5
	_check(main.section_of(mid_main) == "fork" and alt.section_of(mid_alt) == "fork_alt", "DemoFork: sections on the branches are %s / %s" % [main.section_of(mid_main), alt.section_of(mid_alt)])
	_check(main.section_of(f.merge_main + 30.0) == "rejoin" and alt.section_of(f.merge_alt + 30.0) == "rejoin", "DemoFork: after the merge both laps are in `rejoin`")
	# the split is 6 m before the builder's mark at the first bend, the merge 6 m after the last bend's end
	_check(f.split_s < float(main.marks["fork"]) - 2.0 and f.split_s > float(main.marks["fork"]) - 6.5,
			"DemoFork: the split (%.1f) should be a few metres before the mark at the first bend (%.1f)" % [f.split_s, float(main.marks["fork"])])
	var last_bend := float(main.marks["rejoin"]) - DemoFork.REJOIN_AFTER
	_check(f.merge_main > last_bend + 2.0 and f.merge_main < last_bend + 6.5,
			"DemoFork: the merge (%.1f) should be a few metres after the end of the last bend (%.1f)" % [f.merge_main, last_bend])

	# the main branch: bends left, flat, 150 to 200 m
	var branch := f.merge_main - f.split_s
	_check(branch >= 150.0 and branch <= 200.0, "DemoFork: the main branch is %.1f m, want 150 to 200" % branch)
	var trunk := main.frame_at(f.split_s)
	var left := 0.0
	var high := 0.0
	var s := f.split_s
	while s < f.merge_main:
		var rel := trunk.affine_inverse() * main.pos_at(s)
		left = minf(left, rel.x)
		high = maxf(high, absf(rel.y))
		s += 1.0
	_check(left < -9.0 and high < 1.0e-3, "DemoFork: the main branch should bend left and stay flat (furthest left %.2f m, off the plane %.4f m)" % [-left, high])
	_check(f.side == 1, "DemoFork: the alt branch leaves on the right (side %d)" % f.side)
	# the alt branch: bends right, climbs about 6 m, a few metres longer
	var right := 0.0
	var top := 0.0
	s = f.split_s
	while s < f.merge_alt:
		var rel := trunk.affine_inverse() * alt.pos_at(s)
		right = maxf(right, rel.x)
		top = maxf(top, rel.y)
		s += 1.0
	_check(right > 9.0, "DemoFork: the alt branch should bend right (furthest right %.2f m)" % right)
	_check(top > DemoFork.CLIMB and top < DemoFork.CLIMB + DemoFork.CREST + 0.2, "DemoFork: the alt branch tops out at %.2f m, want %.1f plus the crest" % [top, DemoFork.CLIMB])
	_check(f.shift > 1.0 and f.shift < 8.0, "DemoFork: the alt branch should be a few metres longer (%.2f m)" % f.shift)
	# level before the climb and after the descent, level road at the top on both sides of the crest
	var gaps := alt.gaps()
	_check(gaps.size() == 1 and main.gaps().is_empty(), "DemoFork: one gap, on the alt lap (%d / %d)" % [gaps.size(), main.gaps().size()])
	if gaps.size() != 1:
		return
	var g0: float = gaps[0]["s0"]
	var g1: float = gaps[0]["s1"]
	_check(g1 - g0 >= 10.0 and g1 - g0 <= 12.0, "DemoFork: the gap is %.1f m, want 10 to 12" % (g1 - g0))
	_check(g0 > f.gore_alt + 20.0 and g1 < f.join_alt - 20.0, "DemoFork: the gap (%.0f .. %.0f) should be well inside the alt branch" % [g0, g1])
	var gap_mid := (g0 + g1) * 0.5
	var branch_mid := (f.split_s + f.merge_alt) * 0.5
	_check(absf(gap_mid - branch_mid) < 15.0, "DemoFork: the gap (%.0f) should be about the middle of the alt branch (%.0f)" % [gap_mid, branch_mid])
	_check(alt.pos_at(gap_mid).y > alt.pos_at(g0 - 12.0).y + 0.5 and alt.pos_at(gap_mid).y > alt.pos_at(g1 + 12.0).y + 0.5,
			"DemoFork: the gap should be on a crest")
	_check(alt.fwd_at(g0).y > 0.05 and alt.fwd_at(g1).y < -0.05, "DemoFork: the road should rise to the lip and fall after the far edge")
	# cleared at top speed, not at half of it
	var fast := CoilspireLayout.simulate_jump(alt, g0, 40.0)
	var slow := CoilspireLayout.simulate_jump(alt, g0, 20.0)
	_check(bool(fast["landed"]) and float(fast["s"]) < g1 + 12.0, "DemoFork: a kart at 40 m/s should clear the gap and land soon after it (landed %s at %.1f, far edge %.1f)" % [fast["landed"], float(fast["s"]), g1])
	_check(not bool(slow["landed"]), "DemoFork: a kart at 20 m/s should not clear the gap")
	var v_min := 40.0
	while v_min > 10.0 and bool(CoilspireLayout.simulate_jump(alt, g0, v_min - 1.0)["landed"]):
		v_min -= 1.0
	_check(v_min >= 24.0 and v_min <= 34.0, "DemoFork: the gap should need 24 to 34 m/s (needs %.0f)" % v_min)
	print("  DemoFork: main lap %.2f m, alt lap %.2f m; main branch %.1f m, alt branch %.1f m (+%.2f); alt tops out at %.2f m; gap %.1f .. %.1f, needs %.0f m/s" % [
			main.length, alt.length, branch, f.merge_alt - f.split_s, f.shift, top, g0, g1, v_min])


# ---------------------------------------------------------------------------
# what link() measured
# ---------------------------------------------------------------------------

# Is the edge of lap `a` on `edge_side` at s on the road of lap `b`? (hint: b's s there)
func _edge_on(a: TrackPath, s: float, edge_side: int, b: TrackPath, hint: float) -> bool:
	var p := b.project(a.to_world(s, a.half_width_at(s) * edge_side, 0.0), hint)
	return p.y * edge_side > -b.half_width_at(p.x)


func _test_measures(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	print("  fork: side %+d, split %.2f, gore %.2f / %.2f, join %.2f / %.2f, merge %.2f / %.2f, shift %.4f" % [
			f.side, f.split_s, f.gore_main, f.gore_alt, f.join_main, f.join_alt, f.merge_main, f.merge_alt, f.shift])
	_check(f.alt != null and f.index == 0 and main.forks[f.index] == f, "fork: index and alt")
	_near(f.main_length, main.length, 1.0e-6, "fork: main_length")
	_check(0.0 < f.split_s and f.split_s < f.gore_main and f.gore_main < f.join_main and f.join_main < f.merge_main and f.merge_main < main.length,
			"fork: 0 < split < gore < join < merge < length on the main lap")
	_check(f.split_s < f.gore_alt and f.gore_alt < f.join_alt and f.join_alt < f.merge_alt and f.merge_alt < alt.length,
			"fork: split < gore < join < merge < length on the alt lap")
	_near(f.shift, alt.length - main.length, 0.01, "fork: shift is the difference of the lap lengths")
	_near(f.merge_alt - f.merge_main, f.shift, 0.01, "fork: the merge is `shift` further on along the alt lap")
	# split and merge: the centre lines are one there, and are not a little way into the branch
	_check(main.pos_at(f.split_s).distance_to(alt.pos_at(f.split_s)) <= TrackFork.SAME_TOL, "fork: the centre lines should still be one at the split")
	_check(main.pos_at(f.split_s + 2.0).distance_to(alt.pos_at(f.split_s + 2.0)) > TrackFork.SAME_TOL, "fork: 2 m after the split the centre lines should have parted")
	_check(main.pos_at(f.split_s - 3.0).distance_to(alt.pos_at(f.split_s - 3.0)) < 1.0e-3, "fork: 3 m before the split the laps should be the same road")
	_check(main.pos_at(f.merge_main).distance_to(alt.pos_at(f.merge_alt)) <= TrackFork.SAME_TOL, "fork: the centre lines should be one again at the merge")
	_check(main.pos_at(f.merge_main - 2.0).distance_to(alt.pos_at(f.merge_alt - 2.0)) > TrackFork.SAME_TOL, "fork: 2 m before the merge the centre lines should still be apart")
	_check(main.pos_at(f.merge_main + 3.0).distance_to(alt.pos_at(f.merge_alt + 3.0)) < 2.0e-3, "fork: 3 m after the merge the laps should be the same road")
	# gore and join: from there each lap's inner edge is off the other road; a sample earlier it is on it
	_check(not _edge_on(main, f.gore_main, f.side, alt, f.gore_alt) and _edge_on(main, f.gore_main - main.ds, f.side, alt, f.gore_alt),
			"fork: main's inner edge should leave the alt road in the sample before gore_main")
	_check(not _edge_on(alt, f.gore_alt, -f.side, main, f.gore_main) and _edge_on(alt, f.gore_alt - alt.ds, -f.side, main, f.gore_main),
			"fork: alt's inner edge should leave the main road in the sample before gore_alt")
	_check(not _edge_on(main, f.join_main, f.side, alt, f.join_alt) and _edge_on(main, f.join_main + main.ds, f.side, alt, f.join_alt),
			"fork: main's inner edge should meet the alt road in the sample after join_main")
	_check(not _edge_on(alt, f.join_alt, -f.side, main, f.join_main) and _edge_on(alt, f.join_alt + alt.ds, -f.side, main, f.join_main),
			"fork: alt's inner edge should meet the main road in the sample after join_alt")
	# the two gores are the same place, to a sample each
	var tip_m := main.to_world(f.gore_main, main.half_width_at(f.gore_main) * f.side, 0.0)
	var tip_a := alt.to_world(f.gore_alt, -alt.half_width_at(f.gore_alt) * f.side, 0.0)
	_check(tip_m.distance_to(tip_a) < 1.5, "fork: the two inner rails should begin within 1.5 m of each other (%.2f m)" % tip_m.distance_to(tip_a))
	# between the gores the roads are apart
	var s := f.gore_main
	var apart := true
	while s <= f.join_main:
		if _edge_on(main, s, f.side, alt, f.to_alt(s)):
			apart = false
		s += 1.0
	_check(apart, "fork: between gore and join the main road's inner edge should never be on the alt road")
	# on_branch and in_zone
	_check(not f.main_on_branch(f.split_s - 0.01) and f.main_on_branch(f.split_s) and f.main_on_branch(f.merge_main - 0.01) and not f.main_on_branch(f.merge_main), "fork: main_on_branch")
	_check(not f.alt_on_branch(f.split_s - 0.01) and f.alt_on_branch(f.split_s) and f.alt_on_branch(f.merge_alt - 0.01) and not f.alt_on_branch(f.merge_alt), "fork: alt_on_branch")
	var pad := TrackFork.ZONE_PAD
	_check(not f.main_in_zone(f.split_s - pad - 0.01) and f.main_in_zone(f.split_s - pad + 0.01) and f.main_in_zone(f.gore_main + pad - 0.01)
			and not f.main_in_zone(f.gore_main + pad + 0.01) and not f.main_in_zone((f.gore_main + f.join_main) * 0.5)
			and not f.main_in_zone(f.join_main - pad - 0.01) and f.main_in_zone(f.join_main - pad + 0.01)
			and f.main_in_zone(f.merge_main + pad - 0.01) and not f.main_in_zone(f.merge_main + pad + 0.01) and not f.main_in_zone(10.0), "fork: main_in_zone")
	_check(not f.alt_in_zone(f.split_s - pad - 0.01) and f.alt_in_zone(f.split_s - pad + 0.01) and f.alt_in_zone(f.gore_alt + pad - 0.01)
			and not f.alt_in_zone(f.gore_alt + pad + 0.01) and not f.alt_in_zone((f.gore_alt + f.join_alt) * 0.5)
			and not f.alt_in_zone(f.join_alt - pad - 0.01) and f.alt_in_zone(f.join_alt - pad + 0.01)
			and f.alt_in_zone(f.merge_alt + pad - 0.01) and not f.alt_in_zone(f.merge_alt + pad + 0.01) and not f.alt_in_zone(10.0), "fork: alt_in_zone")


# ---------------------------------------------------------------------------
# soft edges
# ---------------------------------------------------------------------------

# Every wall byte of `t`: soft exactly on the intervals that have a part in a zone
# [s0, s1, inner side], on that side; a rail everywhere else there is road, nothing in
# a gap.
func _check_bytes(t: TrackPath, name: String, zones: Array) -> void:
	var wrong := 0
	var first := ""
	for i in t.count:
		var a := i * t.ds
		var b := (i + 1) * t.ds
		var soft_side := 0
		for z: Array in zones:
			if b > float(z[0]) + 1.0e-3 and a < float(z[1]) - 1.0e-3:
				soft_side = z[2]
		for side: int in [-1, 1]:
			var want := TrackPath.WALL_RAIL
			if t.surface[i] == 0:
				want = TrackPath.WALL_NONE
			elif side == soft_side:
				want = TrackPath.WALL_SOFT
			var got := t.wall_l[i] if side < 0 else t.wall_r[i]
			if got != want:
				wrong += 1
				if first == "":
					first = "interval %d (s=%.1f) side %+d is %d, want %d" % [i, a, side, got, want]
	_check(wrong == 0, "%s: %d wall bytes are not what the fork says (%s)" % [name, wrong, first])


func _test_soft_bytes(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	_check(TrackPath.WALL_NONE == 0 and TrackPath.WALL_RAIL == 1 and TrackPath.WALL_SOFT == 2, "the wall byte values")
	_check_bytes(main, "main lap", [[f.split_s, f.gore_main, f.side], [f.join_main, f.merge_main, f.side]])
	_check_bytes(alt, "alt lap", [[f.split_s, f.gore_alt, -f.side], [f.join_alt, f.merge_alt, -f.side]])
	# the queries, a little inside every zone end and a little outside
	var zones: Array = [[main, f.side, f.split_s, f.gore_main], [main, f.side, f.join_main, f.merge_main],
			[alt, -f.side, f.split_s, f.gore_alt], [alt, -f.side, f.join_alt, f.merge_alt]]
	for z: Array in zones:
		var t: TrackPath = z[0]
		var inner: int = z[1]
		var a: float = z[2]
		var b: float = z[3]
		var name := "main" if t == main else "alt"
		var s := a + 0.01
		while s < b:
			_check(t.is_soft(s, inner) and not t.has_wall(s, inner) and t.edge_at(s, inner) == TrackPath.WALL_SOFT,
					"%s zone %.0f..%.0f: the inner edge should be soft at s=%.2f" % [name, a, b, s])
			_check(t.has_wall(s, -inner) and not t.is_soft(s, -inner) and t.edge_at(s, -inner) == TrackPath.WALL_RAIL,
					"%s zone %.0f..%.0f: the outer edge should have its rail at s=%.2f" % [name, a, b, s])
			_check(t.rail_out_at(s, inner) == 0.0 and t.rail_out_at(s, -inner) == 0.0, "%s zone %.0f..%.0f: no flare at s=%.2f" % [name, a, b, s])
			s += 0.49
		_check(t.is_soft(b - 0.01, inner), "%s: soft up to the end of the zone at %.2f" % [name, b])
	# rails on both sides just outside the zones of the main lap (its ends are on its own samples)
	for s: float in [f.split_s - 0.01, f.gore_main + 0.01, f.join_main - 0.01, f.merge_main + 0.01]:
		_check(main.has_wall(s, f.side) and main.has_wall(s, -f.side) and not main.is_soft(s, f.side), "main lap: rails on both sides at s=%.2f" % s)
	for s: float in [f.gore_alt + 0.01, f.join_alt - 0.01, f.split_s - 1.5, f.merge_alt + 1.5]:
		_check(alt.has_wall(s, f.side) and alt.has_wall(s, -f.side) and not alt.is_soft(s, -f.side), "alt lap: rails on both sides at s=%.2f" % s)
	# a negative or wrapped s reads the same interval
	_check(main.is_soft(f.split_s + 1.0 - main.length, f.side) and main.edge_at(f.split_s + 1.0 + main.length, f.side) == TrackPath.WALL_SOFT, "is_soft / edge_at wrap like every other query")


func _test_flares(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	# no flare where an inner rail begins at a gore, or where the trunk's rail begins again after the merge
	for s: float in [f.gore_main, f.gore_main + 0.5, f.gore_main + 3.0, f.merge_main, f.merge_main + 0.5, f.merge_main + 5.0]:
		_check(main.rail_out_at(s + 0.001, f.side) == 0.0, "main lap: rail_out_at(%.2f) on the inner side is %.3f, want 0 (a rail after a soft edge is not flared)" % [s, main.rail_out_at(s + 0.001, f.side)])
	for s: float in [f.gore_alt, f.gore_alt + 0.5, f.gore_alt + 3.0, f.merge_alt + 1.0, f.merge_alt + 5.0]:
		_check(alt.rail_out_at(s + 0.001, -f.side) == 0.0, "alt lap: rail_out_at(%.2f) on the inner side is %.3f, want 0" % [s, alt.rail_out_at(s + 0.001, -f.side)])
	var gi := int(round(f.gore_main / main.ds))
	var mi := int(round(f.merge_main / main.ds))
	_check(main.rail_out(gi, f.side) == 0.0 and main.rail_out(gi + 1, f.side) == 0.0 and main.rail_out(mi, f.side) == 0.0, "main lap: rail_out() per sample is 0 at the gore and at the merge")
	# nothing on the main lap is flared at all (rails everywhere else); on the alt lap
	# only the rails that begin after the gap are, as on any track
	var flared := 0
	for i in main.count:
		if main.rail_out(i, -1) != 0.0 or main.rail_out(i, 1) != 0.0:
			flared += 1
	_check(flared == 0, "main lap: %d rail posts are flared, want none" % flared)
	var g1: float = alt.gaps()[0]["s1"]
	for side: int in [-1, 1]:
		_near(alt.rail_out_at(g1 + 0.01, side), TrackPath.RAIL_FLARE_OUT, 0.05, "alt lap: the rail after the gap still begins flared (side %d)" % side)
		_near(alt.rail_out_at(g1 + TrackPath.RAIL_FLARE_LENGTH * 0.5, side), TrackPath.RAIL_FLARE_OUT * 0.5, 0.08, "alt lap: half way down that flare (side %d)" % side)
		_check(alt.rail_out_at(g1 + TrackPath.RAIL_FLARE_LENGTH + 1.0, side) == 0.0, "alt lap: the flare after the gap is over after its length (side %d)" % side)


# The flare tables as TrackPath built them before there were soft edges, for a track
# whose bytes are only 0 and 1.
func _old_flares(t: TrackPath, flags: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(t.count)
	out.fill(0.0)
	var reach := int(ceil(TrackPath.RAIL_FLARE_LENGTH / t.ds))
	for i in t.count:
		if flags[i] == 0:
			continue
		if i == 0 and not t.closed:
			continue
		if flags[(i - 1 + t.count) % t.count] != 0:
			continue
		for k in reach + 1:
			var j := i + k
			if j >= t.count:
				if not t.closed:
					break
				j -= t.count
			if flags[j] == 0 and k > 0:
				var d_end := k * t.ds
				if d_end < TrackPath.RAIL_FLARE_LENGTH:
					out[j] = maxf(out[j], TrackPath.RAIL_FLARE_OUT * (1.0 - d_end / TrackPath.RAIL_FLARE_LENGTH))
				break
			var d := k * t.ds
			if d >= TrackPath.RAIL_FLARE_LENGTH:
				break
			out[j] = maxf(out[j], TrackPath.RAIL_FLARE_OUT * (1.0 - d / TrackPath.RAIL_FLARE_LENGTH))
	return out


func _test_old_tracks() -> void:
	# tracks without forks: no fork, bytes 0 and 1 only, and every flare exactly as it was
	var open_strip := TrackBuilder.new()
	open_strip.straight(20.0).walls(false, true).straight(15.0).walls(true, true).straight(8.0).surface(false).straight(10.0).surface(true).straight(30.0)
	var tracks: Array = [["DemoTrack", DemoTrack.build()], ["Coilspire", CoilspireLayout.track()], ["an open strip", open_strip.build(false)]]
	for pair: Array in tracks:
		var name: String = pair[0]
		var t: TrackPath = pair[1]
		_check(t.forks.is_empty(), "%s: should have no forks" % name)
		var other := 0
		for i in t.count:
			if t.wall_l[i] > 1 or t.wall_r[i] > 1:
				other += 1
		_check(other == 0, "%s: %d wall bytes are neither 0 nor 1" % [name, other])
		var flared := 0
		for side: int in [-1, 1]:
			var flags := t.wall_l if side < 0 else t.wall_r
			var old := _old_flares(t, flags)
			var differ := 0
			for i in t.count:
				if t.rail_out(i, side) != old[i]:
					differ += 1
				if old[i] != 0.0:
					flared += 1
				# the three queries against the byte
				var s := (i + 0.5) * t.ds
				if t.has_wall(s, side) != (flags[i] == 1) or t.is_soft(s, side) or t.edge_at(s, side) != flags[i]:
					differ += 1
				if flags[i] == 0 and t.rail_out_at(s, side) != 0.0:
					differ += 1
			_check(differ == 0, "%s side %+d: %d rail flares or wall queries are not what they were" % [name, side, differ])
		_check(flared > 0, "%s: should have flared rail starts to compare" % name)
	# and the numbers themselves, on DemoTrack: where the rails return after the open stretch and after the gap
	var demo := DemoTrack.build()
	var after_open := float(demo.marks["norail"]) + 70.0
	var rail_from := -1.0
	var s := after_open - 3.0
	while s < after_open + 3.0 and rail_from < 0.0:
		if demo.has_wall(s, 1) and not demo.has_wall(s - 0.25, 1):
			rail_from = s
		s += 0.25
	_check(rail_from > 0.0, "DemoTrack: the rails should return about 70 m after `norail`")
	_near(demo.rail_out_at(rail_from + 0.1, 1), TrackPath.RAIL_FLARE_OUT, 0.08, "DemoTrack: a rail that begins after an open edge is still flared")
	_near(demo.rail_out_at(rail_from + 6.0, -1), TrackPath.RAIL_FLARE_OUT * 0.5, 0.08, "DemoTrack: half the flare 6 m on")
	_check(demo.rail_out_at(rail_from + 13.5, 1) == 0.0 and demo.rail_out_at(rail_from - 2.0, 1) == 0.0, "DemoTrack: no flare after its length, none on the open edge")
	var land := float(demo.gaps()[0]["s1"])
	_near(demo.rail_out_at(land + 0.01, -1), TrackPath.RAIL_FLARE_OUT, 0.05, "DemoTrack: a rail that begins after a gap is still flared")


# The flare next to a soft stretch, on bytes written by hand: a soft interval never has
# a flare and never gives one to the rail after it.
func _test_flare_rules() -> void:
	var b := TrackBuilder.new()
	b.straight(40.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(80.0).turn(90.0, 40.0).straight(100.0).turn(90.0, 40.0).straight(40.0)
	var t := b.build()
	var none := TrackPath.WALL_NONE
	var rail := TrackPath.WALL_RAIL
	var soft := TrackPath.WALL_SOFT
	# right edge, by interval: open 100..109, soft 110..119, rail from 120 (no flare: it follows soft)
	#                          open 200..209, rail 210..214 (flared), soft 215..224, rail from 225 (no flare)
	for i in range(100, 110):
		t.wall_r[i] = none
	for i in range(110, 120):
		t.wall_r[i] = soft
	for i in range(200, 210):
		t.wall_r[i] = none
	for i in range(215, 225):
		t.wall_r[i] = soft
	t.finalize()
	var ds := t.ds
	var bad := 0
	for i in t.count:
		var s := (i + 0.5) * ds
		if t.wall_r[i] != rail and t.rail_out_at(s, 1) != 0.0:
			bad += 1
	_check(bad == 0, "flare rules: %d intervals without a rail have a flare" % bad)
	_check(t.rail_out_at(120.0 * ds + 0.01, 1) == 0.0 and t.rail_out(120, 1) == 0.0, "flare rules: a rail after open-then-soft should not be flared (%.2f)" % t.rail_out_at(120.0 * ds + 0.01, 1))
	_near(t.rail_out_at(210.0 * ds + 0.01, 1), TrackPath.RAIL_FLARE_OUT, 0.02, "flare rules: a rail after an open edge is flared")
	_check(t.rail_out_at(214.5 * ds, 1) > 0.5, "flare rules: ...and still is 4.5 m on, where a soft stretch is about to begin")
	_check(t.rail_out_at(215.5 * ds, 1) == 0.0 and t.rail_out_at(224.5 * ds, 1) == 0.0, "flare rules: the soft stretch after a flared rail has no flare")
	_check(t.rail_out_at(225.0 * ds + 0.01, 1) == 0.0 and t.rail_out_at(227.5 * ds, 1) == 0.0, "flare rules: the rail after that soft stretch is not flared")
	_check(not t.has_wall(115.5 * ds, 1) and t.is_soft(115.5 * ds, 1) and not t.is_soft(105.5 * ds, 1) and t.edge_at(105.5 * ds, 1) == none, "flare rules: the queries on bytes written by hand")
	_check(t.validate().is_empty(), "flare rules: wall bytes are no business of validate()")


# ---------------------------------------------------------------------------
# between the laps
# ---------------------------------------------------------------------------

func _test_conversions(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	# identity before the split, shift after the merge
	for s: float in [0.0, 1.0, 120.0, f.split_s - 5.0, f.split_s]:
		_near(f.to_alt(s), s, 1.0e-9, "to_alt before the split")
		_near(f.to_main(s), s, 1.0e-9, "to_main before the split")
	for s: float in [f.merge_main, f.merge_main + 0.5, f.merge_main + 100.0, main.length - 0.01]:
		_near(f.to_alt(s), s + f.shift, 1.0e-9, "to_alt after the merge")
		_near(f.to_main(s + f.shift), s, 1.0e-9, "to_main after the merge")
	_near(f.to_alt(f.merge_main), f.merge_alt, 1.0e-9, "to_alt(merge_main) is merge_alt")
	_near(f.to_main(f.merge_alt), f.merge_main, 1.0e-9, "to_main(merge_alt) is merge_main")
	# any s wraps
	_near(f.to_alt(-10.0), alt.length - 10.0, 1.0e-6, "to_alt wraps a negative s")
	_near(f.to_main(alt.length + 30.0), 30.0, 1.0e-6, "to_main wraps an s past the end")
	# monotonic, continuous, and each other's inverse all the way round
	var prev_a := -1.0
	var prev_m := -1.0
	var worst_step := 0.0
	var worst_round := 0.0
	var s := 0.0
	var step := 0.173
	while s < main.length:
		var a := f.to_alt(s)
		_check(a > prev_a, "to_alt is not increasing at s=%.2f" % s)
		if prev_a >= 0.0:
			worst_step = maxf(worst_step, absf((a - prev_a) - step))
		prev_a = a
		worst_round = maxf(worst_round, absf(f.to_main(a) - s))
		s += step
	s = 0.0
	while s < alt.length:
		var m := f.to_main(s)
		_check(m > prev_m, "to_main is not increasing at s=%.2f" % s)
		prev_m = m
		worst_round = maxf(worst_round, absf(f.to_alt(m) - s))
		s += step
	_check(worst_step < step * 0.05, "to_alt should be continuous (a %.3f m step moved it by up to %.4f more or less)" % [step, worst_step])
	_check(worst_round < 1.0e-6, "to_main and to_alt should undo each other (off by %.9f m)" % worst_round)
	# across the branch: linear, so the middle is the middle
	_near(f.to_alt((f.split_s + f.merge_main) * 0.5), (f.split_s + f.merge_alt) * 0.5, 1.0e-6, "to_alt is linear across the branch")
	_near(f.to_main(lerpf(f.split_s, f.merge_alt, 0.25)), lerpf(f.split_s, f.merge_main, 0.25), 1.0e-6, "to_main is linear across the branch")
	# and it is a usable hint: on the shared road it is the same place
	_check(main.pos_at(f.merge_main + 40.0).distance_to(alt.pos_at(f.to_alt(f.merge_main + 40.0))) < 2.0e-3, "to_alt after the merge should be the same place")


func _test_shared_road(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	# 200 probes round the shared road. Each lap is sampled with its own spacing, so this
	# goes through s in metres and the interpolated centre line
	var shared := main.length - (f.merge_main - f.split_s)
	var worst := 0.0
	var worst_s := 0.0
	var worst_far := 0.0
	var worst_up := 0.0
	var worst_fwd := 0.0
	var worst_fwd_far := 0.0
	for k in 200:
		var u := (k + 0.5) / 200.0 * shared
		var s := u if u < f.split_s else f.merge_main + (u - f.split_s)
		var sa := f.to_alt(s)
		var d := main.pos_at(s).distance_to(alt.pos_at(sa))
		if d > worst:
			worst = d
			worst_s = s
		worst_up = maxf(worst_up, main.up_at(s).angle_to(alt.up_at(sa)))
		worst_fwd = maxf(worst_fwd, main.fwd_at(s).angle_to(alt.fwd_at(sa)))
		if s < f.split_s - 2.0 or s > f.merge_main + 2.0:
			worst_far = maxf(worst_far, d)
			worst_fwd_far = maxf(worst_fwd_far, main.fwd_at(s).angle_to(alt.fwd_at(sa)))
		_check(absf(main.half_width_at(s) - alt.half_width_at(sa)) < 1.0e-3, "shared road: half-widths differ at s=%.1f" % s)
		for side: int in [-1, 1]:
			if s < f.split_s - 1.5 or s > f.merge_main + 1.5:
				_check(main.edge_at(s, side) == alt.edge_at(sa, side), "shared road: the walls differ at s=%.1f" % s)
	print("  shared road: the two laps are at most %.2f mm apart at 200 probes (at s=%.1f); %.2f mm when 2 m clear of the fork; up within %.4f deg, fwd within %.4f deg" % [
			worst * 1000.0, worst_s, worst_far * 1000.0, rad_to_deg(worst_up), rad_to_deg(worst_fwd)])
	_check(worst < 5.0e-3, "shared road: the laps are %.2f mm apart at s=%.1f, want under 5" % [worst * 1000.0, worst_s])
	_check(worst_far < 1.5e-3, "shared road: away from the fork the laps are %.2f mm apart, want under 1.5" % (worst_far * 1000.0))
	_check(worst_up < deg_to_rad(0.05) and worst_fwd < deg_to_rad(0.5) and worst_fwd_far < deg_to_rad(0.05),
			"shared road: the frames differ (up %.3f deg, fwd %.3f deg, fwd away from the fork %.3f deg)" % [rad_to_deg(worst_up), rad_to_deg(worst_fwd), rad_to_deg(worst_fwd_far)])
	# before the split the two programs are the same to the last bit, so s is too
	var before := 0.0
	var s2 := 0.0
	while s2 < f.split_s - 6.0:
		before = maxf(before, main.pos_at(s2).distance_to(alt.pos_at(s2)))
		s2 += 3.1
	_check(before < 3.0e-4, "shared road: before the split the laps should agree to the resampling floor (%.3f mm)" % (before * 1000.0))


func _test_inner_edge(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	var hw := alt.half_width_at(f.split_s)
	# nothing of its own on the shared road, the whole road between the gores
	for s: float in [0.0, 100.0, f.split_s - 0.5, f.merge_alt, f.merge_alt + 20.0, alt.length - 1.0]:
		_near(f.alt_inner_edge(s), -hw, 1.0e-6, "alt_inner_edge on the shared road at s=%.1f" % s)
	for s: float in [f.gore_alt, f.gore_alt + 1.0, (f.gore_alt + f.join_alt) * 0.5, f.join_alt - 1.0, f.join_alt]:
		_near(f.alt_inner_edge(s), hw, 1.0e-6, "alt_inner_edge between the gores at s=%.1f" % s)
	# from nothing at the split to the whole road at the gore, never narrower again; and back
	_near(f.alt_inner_edge(f.split_s) + hw, 0.0, 0.02, "alt_inner_edge: no width of its own at the split")
	_near(f.alt_inner_edge(f.merge_alt - 0.01) + hw, 0.0, 0.02, "alt_inner_edge: no width of its own at the merge")
	var prev := -hw - 1.0
	var mono := true
	var s := f.split_s
	while s <= f.gore_alt + 2.0:
		var e := f.alt_inner_edge(s)
		if e < prev - 1.0e-4:
			mono = false
		prev = e
		s += 0.25
	_check(mono, "alt_inner_edge should only grow from the split to the gore")
	prev = hw + 1.0
	mono = true
	s = f.join_alt - 2.0
	while s < f.merge_alt:
		var e := f.alt_inner_edge(s)
		if e > prev + 1.0e-4:
			mono = false
		prev = e
		s += 0.25
	_check(mono, "alt_inner_edge should only shrink from the join to the merge")
	_check(f.alt_inner_edge(f.gore_alt - 1.0) < hw and f.alt_inner_edge(f.gore_alt - 1.0) > hw - 2.5, "alt_inner_edge: nearly the whole road a metre before the gore (%.2f)" % f.alt_inner_edge(f.gore_alt - 1.0))
	_check(f.alt_inner_edge((f.split_s + f.gore_alt) * 0.5) < 0.0, "alt_inner_edge: half way to the gore the main road still covers more than half of the alt road")
	# it is where the main road's inner edge is: that point of the alt road projects onto main's edge
	var worst := 0.0
	for zone: Array in [[f.split_s + 1.0, f.gore_alt - 0.6, f.split_s], [f.join_alt + 0.6, f.merge_alt - 1.0, f.join_main]]:
		var hint: float = zone[2]
		s = zone[0]
		while s < float(zone[1]):
			var e := f.alt_inner_edge(s)
			var pm := main.project(alt.to_world(s, -f.side * e, 0.0), hint)
			hint = pm.x
			worst = maxf(worst, absf(pm.y * f.side - main.half_width_at(pm.x)))
			s += 0.7
	_check(worst < 0.03, "alt_inner_edge should lie on the main road's inner edge (up to %.3f m off)" % worst)


# ---------------------------------------------------------------------------
# meshes: a soft edge gets no rail, no hazard band and no beacon
# ---------------------------------------------------------------------------

func _count(arr: PackedByteArray, value: int) -> int:
	var n := 0
	for v in arr:
		if v == value:
			n += 1
	return n


# vertices of a mesh surface that lie along the edge of `t` on `side` between s0 and s1
func _verts_on_edge(mesh: Mesh, surface: int, t: TrackPath, side: int, s0: float, s1: float, reach: float) -> int:
	var n := 0
	var verts: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var mid := t.pos_at((s0 + s1) * 0.5)
	var far := (s1 - s0) * 0.5 + 12.0
	for v in verts:
		if v.distance_to(mid) > far:
			continue
		var c := t.project(v, (s0 + s1) * 0.5)
		if c.x > s0 + 0.6 and c.x < s1 - 0.6 and absf(c.y * side - t.half_width_at(c.x)) < reach:
			n += 1
	return n


func _test_meshes(main: TrackPath, f: TrackFork) -> void:
	var alt := f.alt
	for pair: Array in [[main, f.side, f.split_s, f.gore_main, "main"], [alt, -f.side, f.join_alt, f.merge_alt, "alt"]]:
		var t: TrackPath = pair[0]
		var inner: int = pair[1]
		var s0: float = pair[2]
		var s1: float = pair[3]
		var name: String = pair[4]
		var rails_n := _count(t.wall_l, TrackPath.WALL_RAIL) + _count(t.wall_r, TrackPath.WALL_RAIL)
		# the plain ribbon: two triangles per railed interval, none on the soft edge
		var rib := TrackDebug.ribbon(t)
		var rail_verts: PackedVector3Array = rib.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
		_check(rail_verts.size() == rails_n * 6, "%s ribbon: %d rail vertices, want 6 per railed interval (%d)" % [name, rail_verts.size(), rails_n * 6])
		_check(_verts_on_edge(rib.mesh, 1, t, inner, s0, s1, 0.5) == 0, "%s ribbon: a rail is drawn on the soft edge" % name)
		_check(_verts_on_edge(rib.mesh, 1, t, -inner, s0, s1, 0.5) > 0, "%s ribbon: the outer rail of the zone is missing" % name)
		rib.free()
		# the level's meshes: the fence, the hazard band (surface 2 of the road, if any), the beacons
		var fence := TrackMesher.rails(t)
		var fence_verts: PackedVector3Array = fence.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		_check(fence_verts.size() == rails_n * 12, "%s fence: %d vertices, want 12 per railed interval (%d)" % [name, fence_verts.size(), rails_n * 12])
		_check(_verts_on_edge(fence.mesh, 0, t, inner, s0, s1, 0.5) == 0, "%s fence: a rail is drawn on the soft edge" % name)
		_check(_verts_on_edge(fence.mesh, 0, t, -inner, s0, s1, 0.5) > 0, "%s fence: the outer rail of the zone is missing" % name)
		fence.free()
		var road := TrackMesher.road(t)
		_check(road.mesh.get_surface_count() == 2, "%s road: %d surfaces, want 2 (no hazard band: no edge of this lap is open)" % [name, road.mesh.get_surface_count()])
		road.free()
		var beacons := TrackMesher.edge_beacons(t)
		_check(beacons == null, "%s: edge beacons on a lap with no open edge" % name)
		if beacons != null:
			beacons.free()


# ---------------------------------------------------------------------------
# two forks on one lap
# ---------------------------------------------------------------------------

# A stadium whose two straights each split in two: `first_alt` / `second_alt` choose the
# branch. The branches of a fork are mirror images, so both advance the same. At the
# first fork the alt branch is the one to the right, at the second the one to the left.
func _double(first_alt: bool, second_alt: bool) -> TrackPath:
	var b := TrackBuilder.new()
	b.straight(30.0)
	b.mark("start")
	b.straight(40.0)
	_mirror_branch(b, -1.0 if first_alt else 1.0)
	b.straight(40.0)
	b.turn(180.0, 45.0)
	b.straight(110.0)
	_mirror_branch(b, 1.0 if second_alt else -1.0)
	b.straight(40.0)
	b.turn(180.0, 45.0)
	b.straight(10.0)
	var pad := ceilf(b.cursor() / TrackBuilder.STEP) * TrackBuilder.STEP - b.cursor()
	if pad > 1.0e-6:
		b.straight(pad)
	return b.build(true)


func _mirror_branch(b: TrackBuilder, dir: float) -> void:
	b.turn(22.0 * dir, 60.0).straight(12.0).turn(-22.0 * dir, 60.0)
	b.straight(30.0)
	b.turn(-22.0 * dir, 60.0).straight(12.0).turn(22.0 * dir, 60.0)


func _test_two_forks() -> void:
	var main := _double(false, false)
	var alt_a := _double(true, false)
	var alt_b := _double(false, true)
	# linked out of lap order: forks still ends up in lap order
	var fb := TrackFork.link(main, alt_b)
	var fa := TrackFork.link(main, alt_a)
	_check(fa != null and fb != null and main.forks.size() == 2, "two forks: both should link")
	if fa == null or fb == null or main.forks.size() != 2:
		return
	_check(main.forks[0] == fa and main.forks[1] == fb and fa.index == 0 and fb.index == 1, "two forks: main.forks should be in lap order with matching indices")
	_check(fa.merge_main < fb.split_s, "two forks: the first should be over before the second begins")
	_check(fa.side == 1 and fb.side == -1, "two forks: the first alt branch leaves on the right, the second on the left (%d, %d)" % [fa.side, fb.side])
	_near(fa.shift, 0.0, 0.01, "two forks: mirror-image branches are equally long (first)")
	_near(fb.shift, 0.0, 0.01, "two forks: mirror-image branches are equally long (second)")
	# a symmetric fork: the gore is at the same s on both laps, and the same distance from split and merge
	_near(fa.gore_alt, fa.gore_main, 1.1, "two forks: a mirror-image fork has its gore at the same s on both laps")
	_near(fa.gore_main - fa.split_s, fa.merge_main - fa.join_main, 1.1, "two forks: the two zones of a mirror-image fork are equally long")
	_check(fa.gore_main - fa.split_s > 30.0 and fa.gore_main - fa.split_s < 40.0, "two forks: zone length %.1f m, expected about 36 (the split is 6 m before the first bend, the gore 31 m after it)" % (fa.gore_main - fa.split_s))
	# the main lap is soft at both forks; each alt lap only at its own
	_check_bytes(main, "two forks: main lap", [[fa.split_s, fa.gore_main, 1], [fa.join_main, fa.merge_main, 1], [fb.split_s, fb.gore_main, -1], [fb.join_main, fb.merge_main, -1]])
	_check_bytes(alt_a, "two forks: first alt lap", [[fa.split_s, fa.gore_alt, -1], [fa.join_alt, fa.merge_alt, -1]])
	_check_bytes(alt_b, "two forks: second alt lap", [[fb.split_s, fb.gore_alt, 1], [fb.join_alt, fb.merge_alt, 1]])
	# the fork to the left measures like the one to the right, mirrored
	_near(fb.gore_main - fb.split_s, fa.gore_main - fa.split_s, 1.1, "two forks: the left-hand fork's split zone is as long as the right-hand one's")
	var hw := alt_b.half_width_at(fb.split_s)
	_near(fb.alt_inner_edge(fb.split_s), -hw, 0.02, "two forks: alt_inner_edge of the left-hand fork at its split")
	_near(fb.alt_inner_edge(fb.gore_alt), hw, 1.0e-6, "two forks: alt_inner_edge of the left-hand fork at its gore")
	var half := (fb.split_s + fb.gore_alt) * 0.5
	var on_edge := main.project(alt_b.to_world(half, -fb.side * fb.alt_inner_edge(half), 0.0), half)
	_near(on_edge.y * fb.side, main.half_width_at(on_edge.x), 0.03, "two forks: alt_inner_edge of the left-hand fork should lie on the main road's inner edge")
	_check(main.validate().is_empty() and alt_a.validate().is_empty() and alt_b.validate().is_empty(), "two forks: all three laps should validate")
