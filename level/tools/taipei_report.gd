extends SceneTree
## Design tool for the Neo Taipei layout (not a test, never run by tools/test.sh).
##
##   $GODOT --headless --path . --script res://level/tools/taipei_report.gd -- [options]
##     --solve [forward]   solve street_out / ramp_down_len / skyway_back_mid / ramp_up_len so
##                         both branches of the fork reach the merge with the same transform,
##                         a whole number of builder steps apart, then bridge_out / run_len /
##                         garden_slope so the program ends `forward` metres (default 30)
##                         straight behind its own start. Prints the values to paste into P.
##     --steps <n>         with --solve: how many builder steps (0.25 m) the alt branch is to
##                         be longer than the main branch (default: the nearest whole number)
##     --csv <file>        dump both centre lines (lap, s, pos, up, half-width, flags)
##     key=value ...       override any TaipeiLayout.P entry for this run
##
## Prints, for the main lap (Market Street) and the alt lap (Lantern Skyway): length,
## build_report, validate(), sections, features and clearance_report(14, 60); then the
## fork (split, gores, joins, merge, shift, the island between the branches, how well
## the two laps agree on the road they share), the skyway's jump, the bends, a top view
## of both laps and a side view of the Sky Bridge.
##
## measure_fork(), measure_island(), measure_agreement() and merge_residual() are static
## so tests/test_level_taipei_layout.gd can use the same measurements.

const MEET_KEYS: Array[String] = ["street_out", "ramp_down_len", "skyway_back_mid"]
const FORK_KEYS: Array[String] = ["street_out", "ramp_down_len", "skyway_back_mid", "ramp_up_len"]
const CLOSE_KEYS: Array[String] = ["bridge_out", "run_len", "garden_slope"]
const AGREE_TOL := 0.001           ## centre lines closer than this are "one"
const ARM := 20.0                  ## metres per radian: the weight of an angle in merge_residual()
const SOLVE_TOL := 3.0e-4          ## fork: the residual is noisy below 0.1 mm (32-bit turtle)
const CLOSE_TOL := 1.0e-3          ## closure: the connector takes up what is left


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var p: Dictionary = TaipeiLayout.P.duplicate()
	var solve := false
	var forward := 30.0
	var steps := -1
	var csv := ""
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--solve":
			solve = true
			if i + 1 < args.size() and args[i + 1].is_valid_float():
				forward = args[i + 1].to_float()
				i += 1
		elif a == "--steps" and i + 1 < args.size():
			steps = args[i + 1].to_int()
			i += 1
		elif a == "--csv" and i + 1 < args.size():
			csv = args[i + 1]
			i += 1
		elif a.contains("="):
			var kv := a.split("=")
			if p.has(kv[0]):
				p[kv[0]] = kv[1].to_float()
			else:
				print("unknown parameter: ", kv[0])
		i += 1
	if solve:
		# first only the three straights that make the branches meet: that shows how many
		# builder steps the alt branch is longer by, which ramp_up_len then makes whole
		print("--- solving the fork without the builder steps: ", MEET_KEYS)
		p = _solve(p, MEET_KEYS, SOLVE_TOL, func(q: Dictionary) -> PackedFloat64Array: return merge_residual(q).slice(0, 6))
		if steps < 0:
			steps = roundi(branch_difference(p) / TrackBuilder.STEP)
		# the fork's arithmetic depends a little on where the fork lies, so the closure,
		# which moves it, is followed by the fork again until both hold
		for round in 4:
			print("--- solving the fork: ", FORK_KEYS, " (the alt branch %d builder steps longer)" % steps)
			p = _solve(p, FORK_KEYS, SOLVE_TOL, func(q: Dictionary) -> PackedFloat64Array: return merge_residual(q, steps))
			print("--- solving the closure: ", CLOSE_KEYS)
			p = _solve(p, CLOSE_KEYS, CLOSE_TOL, func(q: Dictionary) -> PackedFloat64Array: return _closure_residual(q, forward))
			# what is pasted into P is what is reported: round to the printed digits
			for k in FORK_KEYS + CLOSE_KEYS:
				p[k] = snappedf(float(p[k]), 0.00001 if k == "garden_slope" else 0.0001)
			if _norm(merge_residual(p)) <= SOLVE_TOL and _norm(_closure_residual(p, forward)) <= CLOSE_TOL:
				break
		var line := ""
		for k in FORK_KEYS + CLOSE_KEYS:
			line += ('"%s": %.5f, ' if k == "garden_slope" else '"%s": %.4f, ') % [k, float(p[k])]
		print("SOLVED  ", line)
		print("  as pasted: fork |e| %.5f %s, closure |e| %.5f %s" % [_norm(merge_residual(p)), str(merge_residual(p)),
				_norm(_closure_residual(p, forward)), str(_closure_residual(p, forward))])
	var lap := TaipeiLayout.build_with(p)
	var main: TrackPath = lap["track"]
	var alt: TrackPath = lap["alt"]
	print("=== MAIN LAP (Market Street)")
	_report(main, lap["feat"])
	print("=== ALT LAP (Lantern Skyway)")
	_report(alt, lap["alt_feat"])
	var fk := measure_fork(main, alt)
	_fork(p, main, alt, fk, lap["feat"], lap["alt_feat"])
	_jumps(alt, lap["alt_feat"])
	_bends(main, lap["bends"], "main")
	_bends(alt, lap["alt_bends"], "alt")
	_top_view(main, alt, fk)
	_side_view(main, lap["feat"])
	if p == TaipeiLayout.P:
		_placements(fk)
	else:
		print("=== PLACEMENTS: not shown (they belong to TaipeiLayout.P; this run changed it)")
	if not csv.is_empty():
		_dump(main, alt, csv)
	quit(0)


# ---------------------------------------------------------------------------
# solving
# ---------------------------------------------------------------------------

## The transform a branch reaches the merge with: an open build of the program up to
## the merge (TaipeiLayout.fork_fragment), read where the road is straight again.
static func merge_frame(p: Dictionary, alt: bool) -> Transform3D:
	var t := TaipeiLayout.fork_fragment(p, alt).build(false)
	return t.frame_at(float(t.marks["@fork_merge"]) + TaipeiLayout.FRAGMENT_PROBE)


## How the alt branch misses the main branch at the merge, seen from the main road
## there: [right, up, forward (m), heading to the right, heading up, roll (rad x ARM),
## and how far the difference of the two branches' turtle lengths is from a whole
## number of builder steps (m)]. All seven are zero when both branches arrive with the
## same transform and the road after the merge falls on the same builder steps in both
## laps. `steps`: the number of steps the alt branch is to be longer by; -1 = the
## nearest whole number (the solver fixes it, so the residual does not wrap under it).
static func merge_residual(p: Dictionary, steps: int = -1) -> PackedFloat64Array:
	var rel := merge_frame(p, false).affine_inverse() * merge_frame(p, true)
	var f := -rel.basis.z
	var u := rel.basis.y
	var longer := branch_difference(p)
	if steps < 0:
		steps = roundi(longer / TrackBuilder.STEP)
	return PackedFloat64Array([rel.origin.x, rel.origin.y, -rel.origin.z, f.x * ARM, f.y * ARM, atan2(u.x, u.y) * ARM,
			longer - steps * TrackBuilder.STEP])


## Turtle length of the alt branch minus that of the main branch (metres).
static func branch_difference(p: Dictionary) -> float:
	return TaipeiLayout.merge_cursor(p, true) - TaipeiLayout.merge_cursor(p, false)


# Where the start lies seen from the end of the main program before its pad, minus
# where it should lie (`forward` metres straight ahead): [right, up, forward].
func _closure_residual(p: Dictionary, forward: float) -> PackedFloat64Array:
	var b := TaipeiLayout.program(p, false, false)
	var pad := TaipeiLayout.pad(b)
	var off: Vector3 = b.build(true).build_report["closure_offset"]
	return PackedFloat64Array([off.x, off.y, off.z + pad - forward])


static func _norm(e: PackedFloat64Array) -> float:
	var sum := 0.0
	for v in e:
		sum += v * v
	return sqrt(sum)


# Gauss-Newton on the parameters `keys` of p: forward differences with a step of 1 (metre
# or degree), normal equations, and the best of the full step and two shorter ones.
func _solve(p0: Dictionary, keys: Array[String], tol: float, eval: Callable) -> Dictionary:
	var p := p0.duplicate()
	var e: PackedFloat64Array = eval.call(p)
	print("  start: |e| %.5f  %s" % [_norm(e), str(e)])
	for it in 10:
		if _norm(e) <= tol:
			break
		var jac: Array[PackedFloat64Array] = []
		for k in keys:
			var q := p.duplicate()
			q[k] = float(q[k]) + 1.0
			var ek: PackedFloat64Array = eval.call(q)
			var col := PackedFloat64Array()
			for j in e.size():
				col.append(ek[j] - e[j])
			jac.append(col)
		var step := _lsq_step(jac, e)
		if step.is_empty():
			print("  singular: these parameters cannot move the residual")
			break
		var improved := false
		for scale: float in [1.0, 0.5, 0.25]:
			var q := p.duplicate()
			for j in keys.size():
				q[keys[j]] = float(p[keys[j]]) + step[j] * scale
			var eq: PackedFloat64Array = eval.call(q)
			if _norm(eq) < _norm(e):
				p = q
				e = eq
				improved = true
				break
		if not improved:
			break
		var line := ""
		for k in keys:
			line += " %s %.4f" % [k, float(p[k])]
		print("  iter %d: |e| %.5f %s" % [it + 1, _norm(e), line])
	print("  %s: |e| %.5f  %s" % ["ok" if _norm(e) <= tol else "NOT SOLVED", _norm(e), str(e)])
	for k in keys:
		if float(p[k]) < 11.9 and k != "garden_slope":
			print("  WARNING: %s = %.2f is shorter than a smoothing window (12 m): keep free straights longer" % [k, float(p[k])])
	return p


# Least squares: the step d that minimises |J d + e| (jac[j] = column j), by the normal
# equations with a little damping and Gaussian elimination. Empty if singular.
static func _lsq_step(jac: Array[PackedFloat64Array], e: PackedFloat64Array) -> PackedFloat64Array:
	var n := jac.size()
	var a: Array[PackedFloat64Array] = []
	var rhs := PackedFloat64Array()
	rhs.resize(n)
	var trace := 0.0
	for r in n:
		var row := PackedFloat64Array()
		row.resize(n)
		for c in n:
			var sum := 0.0
			for k in e.size():
				sum += jac[r][k] * jac[c][k]
			row[c] = sum
		a.append(row)
		trace += row[r]
		var t := 0.0
		for k in e.size():
			t -= jac[r][k] * e[k]
		rhs[r] = t
	for r in n:
		a[r][r] += 1.0e-9 * trace
	for col in n:
		var piv := col
		for r in range(col + 1, n):
			if absf(a[r][col]) > absf(a[piv][col]):
				piv = r
		if absf(a[piv][col]) < 1.0e-12:
			return PackedFloat64Array()
		if piv != col:
			var tmp := a[col]
			a[col] = a[piv]
			a[piv] = tmp
			var tr := rhs[col]
			rhs[col] = rhs[piv]
			rhs[piv] = tr
		for r in range(col + 1, n):
			var f := a[r][col] / a[col][col]
			for c in range(col, n):
				a[r][c] -= f * a[col][c]
			rhs[r] -= f * rhs[col]
	var x := PackedFloat64Array()
	x.resize(n)
	for r in range(n - 1, -1, -1):
		var sum := rhs[r]
		for c in range(r + 1, n):
			sum -= a[r][c] * x[c]
		x[r] = sum / a[r][r]
	return x


# ---------------------------------------------------------------------------
# one lap
# ---------------------------------------------------------------------------

func _report(t: TrackPath, feat: Dictionary) -> void:
	var r := t.build_report
	print("length %.3f  count %d  ds %.5f  raw %.3f" % [t.length, t.count, t.ds, float(r["raw_length"])])
	print("closure: distance %.4f  offset(right, up, fwd) (%.5f, %.5f, %.5f)  angle %.4f deg" % [
			float(r["closure_distance"]), (r["closure_offset"] as Vector3).x, (r["closure_offset"] as Vector3).y,
			(r["closure_offset"] as Vector3).z, float(r["closure_angle_deg"])])
	print("connector: length %.3f  min radius %.1f  twist %.4f deg  s %.1f .. %.1f" % [
			float(r["connector_length"]), float(r["connector_min_radius"]),
			float(r["twist_correction_deg"]), float(r["connector_s0"]), float(r["connector_s1"])])
	print("min radius (any direction) %.2f at s=%.0f (%s)   max up step %.3f deg/m at s=%.0f (%s)" % [
			float(r["min_radius"]), float(r["min_radius_s"]), t.section_of(r["min_radius_s"]),
			float(r["max_up_step_deg"]), float(r["max_up_step_s"]), t.section_of(r["max_up_step_s"])])
	var ky := 0.0
	var ky_s := 0.0
	var kp := 0.0
	var kp_s := 0.0
	var kt := 0.0
	var kt_s := 0.0
	var lo := INF
	var hi := -INF
	for i in t.count:
		if absf(t.curv_yaw[i]) > ky:
			ky = absf(t.curv_yaw[i])
			ky_s = i * t.ds
		if absf(t.curv_pitch[i]) > kp:
			kp = absf(t.curv_pitch[i])
			kp_s = i * t.ds
		if absf(t.curv_twist[i]) > kt:
			kt = absf(t.curv_twist[i])
			kt_s = i * t.ds
		lo = minf(lo, t.pos[i].y)
		hi = maxf(hi, t.pos[i].y)
	print("turn radius min %.2f at s=%.0f (%s) | pitch radius min %.2f at s=%.0f (%s) | twist max %.3f deg/m at s=%.0f (360 in %.1f m)" % [
			1.0 / maxf(ky, 1.0e-9), ky_s, t.section_of(ky_s), 1.0 / maxf(kp, 1.0e-9), kp_s, t.section_of(kp_s),
			rad_to_deg(kt), kt_s, 360.0 / maxf(rad_to_deg(kt), 1.0e-6)])
	print("height range %.2f .. %.2f" % [lo, hi])
	print("gaps: ", r["gaps"])
	print("validate: ", t.validate())
	for min_gap: float in [14.0, 22.0]:
		var close: Array = t.clearance_report(min_gap, 60.0)
		print("clearance(%.0f, 60): %d" % [min_gap, close.size()])
		for c: Dictionary in close:
			# the only close pass that is meant to be there: the two feet of the Ferris Loop,
			# 22 m apart (seen at 22 m, not at 14)
			var loop: bool = t.section_of(c["s_a"]) == "ferris_loop" and t.section_of(c["s_b"]) == "ferris_loop"
			print("    s %.0f (%s) and s %.0f (%s): %.1f m  %s" % [float(c["s_a"]), t.section_of(c["s_a"]),
					float(c["s_b"]), t.section_of(c["s_b"]), float(c["distance"]),
					"(expected: the Ferris Loop passes its own entry)" if loop and min_gap > 14.0 else "(NOT EXPECTED)"])
	print("--- sections (mark, s0, s1, length, then where it begins)")
	var marks := t.sorted_marks()
	for k in marks.size():
		var s0: float = marks[k]["s"]
		var s1: float = t.length if k + 1 >= marks.size() else float(marks[k + 1]["s"])
		_where(t, marks[k]["name"], s0, "%7.1f %6.1f" % [s1, s1 - s0])
	print("--- features (name, s, then where)")
	var names: Array = feat.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		return float(feat[a]) < float(feat[b]) if float(feat[a]) != float(feat[b]) else a < b)
	for nm: String in names:
		_where(t, nm, feat[nm], "")


func _where(t: TrackPath, nm: String, s: float, extra: String) -> void:
	var p := t.pos_at(s)
	var f := t.fwd_at(s)
	var u := t.up_at(s)
	var bearing := fposmod(rad_to_deg(atan2(f.x, -f.z)), 360.0)
	print("  %-16s s %7.1f %s  X %7.1f Y %6.2f Z %7.1f  bearing %5.1f  climb %5.1f  up(%.2f %.2f %.2f)  hw %.2f" % [
			nm, s, extra, p.x, p.y, p.z, bearing, rad_to_deg(asin(clampf(f.y, -1.0, 1.0))), u.x, u.y, u.z, t.half_width_at(s)])


func _bends(t: TrackPath, bends: Array, lap_name: String) -> void:
	print("--- bends of the %s lap (name, s0, s1, mean radius over the middle half, tightest, dir)" % lap_name)
	for b: Dictionary in bends:
		var s0: float = b["s0"]
		var s1: float = b["s1"]
		var sum := 0.0
		var n := 0
		var worst := 0.0
		var s := s0 - 6.0
		while s <= s1 + 6.0:
			var k := t.curv_yaw_at(s)
			worst = maxf(worst, absf(k))
			if s >= lerpf(s0, s1, 0.25) and s <= lerpf(s0, s1, 0.75):
				sum += k
				n += 1
			s += 0.5
		var mean := sum / maxi(n, 1)
		print("  %-12s s %7.1f .. %7.1f (%5.1f m)  radius %6.1f  tightest %6.1f  %s" % [b["name"], s0, s1, s1 - s0,
				1.0 / maxf(absf(mean), 1.0e-6), 1.0 / maxf(worst, 1.0e-6), "left" if mean > 0.0 else "right"])


# ---------------------------------------------------------------------------
# the fork
# ---------------------------------------------------------------------------

## Split, gores, joins and merge of two laps that share their road outside one stretch,
## measured from the geometry (what TrackFork.link() does too, DESIGN.md section 12):
##   side                   +1: the alt branch leaves on the right of the main road, -1: left
##   split                  last s at which the two centre lines are one (the same on both laps)
##   gore_main, gore_alt    s on each lap from which the two roads no longer overlap
##   join_main, join_alt    s on each lap from which they overlap again
##   merge_main, merge_alt  s on each lap from which the centre lines are one again
##   shift                  alt.length - main.length
## Empty if the centre lines never part, or never come together again.
static func measure_fork(main: TrackPath, alt: TrackPath, tol: float = AGREE_TOL) -> Dictionary:
	const STEP := 0.25
	var shift := alt.length - main.length
	var limit := minf(main.length, alt.length)
	var split := -1.0
	var s := 0.0
	while s < limit:
		if main.pos_at(s).distance_to(alt.pos_at(s)) > tol:
			break
		split = s
		s += STEP
	if split < 0.0 or s >= limit:
		return {}
	var merge_main := -1.0
	s = main.length
	while s > split:
		if main.pos_at(s).distance_to(alt.pos_at(s + shift)) > tol:
			break
		merge_main = s
		s -= STEP
	if merge_main < 0.0:
		return {}
	var merge_alt := merge_main + shift
	var probe := main.project(alt.pos_at(split + 30.0), split + 30.0)
	var side := 1 if probe.y > 0.0 else -1
	# the inner edge of the alt road is on its -side, that of the main road on its +side
	var gore_alt := _edge_clear(alt, main, split, merge_alt, -side, split, STEP)
	var gore_main := _edge_clear(main, alt, split, merge_main, side, split, STEP)
	var join_alt := _edge_clear(alt, main, merge_alt, split, -side, merge_main, -STEP)
	var join_main := _edge_clear(main, alt, merge_main, split, side, merge_alt, -STEP)
	if gore_alt < 0.0 or gore_main < 0.0 or join_alt < 0.0 or join_main < 0.0:
		return {}
	return {"side": side, "split": split, "gore_main": gore_main, "gore_alt": gore_alt,
			"join_main": join_main + STEP, "join_alt": join_alt + STEP,
			"merge_main": merge_main, "merge_alt": merge_alt, "shift": shift}


# Walks lap `a` from s_from towards s_to in steps of `step` (negative = backwards) and
# returns the first s at which the edge of a's road on `edge` (-1 left, +1 right) lies
# outside the road of lap `b`; -1 if it never does. hint: where on b the walk begins.
static func _edge_clear(a: TrackPath, b: TrackPath, s_from: float, s_to: float, edge: int, hint: float, step: float) -> float:
	var s := s_from
	while (s <= s_to) if step > 0.0 else (s >= s_to):
		var c := b.project(a.to_world(s, edge * a.half_width_at(s), 0.0), hint)
		hint = c.x
		if absf(c.y) > b.half_width_at(c.x):
			return s
		s += step
	return -1.0


## The two branches between the gores, walked along the alt lap every metre and seen
## in the main road's frame (sideways distance, so a branch that climbs is not "apart"
## for that):
##   centre_max, centre_max_s   widest sideways distance between the centre lines, and where (alt s)
##   apart_s0, apart_s1         alt s between which the centre lines are at least `apart` metres apart
##   island_max, island_min     widest gap between the two roads' inner edges, and the
##                              narrowest between apart_s0 and apart_s1
##   rows                       [{s_alt, s_main, centre, island, y}] every metre
static func measure_island(main: TrackPath, alt: TrackPath, fk: Dictionary, apart: float = 20.0) -> Dictionary:
	var side: int = fk["side"]
	var hint: float = fk["gore_main"]
	var out := {"centre_max": 0.0, "centre_max_s": 0.0, "apart_s0": -1.0, "apart_s1": -1.0,
			"island_max": 0.0, "island_min": INF, "rows": []}
	var rows: Array = out["rows"]
	var s: float = fk["gore_alt"]
	while s <= float(fk["join_alt"]):
		var c := main.project(alt.pos_at(s), hint)
		hint = c.x
		var e := main.project(alt.to_world(s, -side * alt.half_width_at(s), 0.0), hint)
		var centre := absf(c.y)
		var island := absf(e.y) - main.half_width_at(e.x)
		rows.append({"s_alt": s, "s_main": c.x, "centre": centre, "island": island, "y": alt.pos_at(s).y})
		if centre > float(out["centre_max"]):
			out["centre_max"] = centre
			out["centre_max_s"] = s
		out["island_max"] = maxf(out["island_max"], island)
		if centre >= apart:
			if float(out["apart_s0"]) < 0.0:
				out["apart_s0"] = s
			out["apart_s1"] = s
			out["island_min"] = minf(out["island_min"], island)
		s += 1.0
	return out


## How well two laps agree on the road they share: the largest distance between
## corresponding points before the split and after the merge (alt s = main s + shift),
## keeping `margin` metres clear of the measured split and merge, where the centre
## lines are already (or still) up to a millimetre apart.
## Returns {before, before_s, after, after_s, probes} (metres, main-lap s).
static func measure_agreement(main: TrackPath, alt: TrackPath, fk: Dictionary, step: float = 1.0, margin: float = 3.0) -> Dictionary:
	var out := {"before": 0.0, "before_s": 0.0, "after": 0.0, "after_s": 0.0, "probes": 0}
	var s := 0.0
	while s <= float(fk["split"]) - margin:
		var d := main.pos_at(s).distance_to(alt.pos_at(s))
		if d > float(out["before"]):
			out["before"] = d
			out["before_s"] = s
		out["probes"] = int(out["probes"]) + 1
		s += step
	s = float(fk["merge_main"]) + margin
	while s < main.length:
		var d := main.pos_at(s).distance_to(alt.pos_at(s + float(fk["shift"])))
		if d > float(out["after"]):
			out["after"] = d
			out["after_s"] = s
		out["probes"] = int(out["probes"]) + 1
		s += step
	return out


func _fork(p: Dictionary, main: TrackPath, alt: TrackPath, fk: Dictionary, f: Dictionary, af: Dictionary) -> void:
	print("=== THE FORK")
	if fk.is_empty():
		print("  the two laps never part, or never come together again")
		return
	var split: float = fk["split"]
	print("  the alt branch leaves on the %s; shift (alt length - main length) %.4f m" % [
			"right" if int(fk["side"]) > 0 else "left", float(fk["shift"])])
	print("  %-8s main s %8.2f   alt s %8.2f   (nominal: fork_split at %.2f)" % ["split", split, split, float(f["fork_split"])])
	print("  %-8s main s %8.2f   alt s %8.2f   (%.1f / %.1f m after the split)" % ["gore", float(fk["gore_main"]),
			float(fk["gore_alt"]), float(fk["gore_main"]) - split, float(fk["gore_alt"]) - split])
	print("  %-8s main s %8.2f   alt s %8.2f   (%.1f / %.1f m before the merge)" % ["join", float(fk["join_main"]),
			float(fk["join_alt"]), float(fk["merge_main"]) - float(fk["join_main"]), float(fk["merge_alt"]) - float(fk["join_alt"])])
	print("  %-8s main s %8.2f   alt s %8.2f   (nominal: fork_merge at %.2f / %.2f)" % ["merge", float(fk["merge_main"]),
			float(fk["merge_alt"]), float(f["fork_merge"]), float(af["fork_merge"])])
	print("  branch lengths, split to merge: main %.2f m, alt %.2f m" % [
			float(fk["merge_main"]) - split, float(fk["merge_alt"]) - split])
	var p0 := main.pos_at(split)
	var p1 := main.pos_at(fk["merge_main"])
	print("  split at X %.1f Z %.1f, merge at X %.1f Z %.1f: %.1f m of westward advance" % [p0.x, p0.z, p1.x, p1.z, p0.x - p1.x])
	# how the two branches arrive: the raw turtle transforms, then the two closed laps
	var e := merge_residual(p)
	print("  arrival of the programs %.0f m past the merge mark, alt seen from main: right %.3f up %.3f forward %.3f mm; heading %.5f deg right, %.5f deg up, roll %.5f deg" % [
			TaipeiLayout.FRAGMENT_PROBE, e[0] * 1000.0, e[1] * 1000.0, e[2] * 1000.0,
			rad_to_deg(e[3] / ARM), rad_to_deg(e[4] / ARM), rad_to_deg(e[5] / ARM)])
	var sm := float(f["fork_merge"]) + TaipeiLayout.FRAGMENT_PROBE
	var sa := float(af["fork_merge"]) + TaipeiLayout.FRAGMENT_PROBE
	var d := alt.pos_at(sa) - main.pos_at(sm)
	print("  the closed laps there: alt - main  X %.3f Y %.3f Z %.3f mm (%.3f mm), heading %.5f deg, up %.5f deg apart" % [
			d.x * 1000.0, d.y * 1000.0, d.z * 1000.0, d.length() * 1000.0,
			rad_to_deg(alt.fwd_at(sa).angle_to(main.fwd_at(sm))), rad_to_deg(alt.up_at(sa).angle_to(main.up_at(sm)))])
	print("  builder steps: main raw %.4f, alt raw %.4f (both must be multiples of %.2f); the alt branch is %.5f m of turtle longer (%.3f mm off a whole number of steps)" % [
			float(main.build_report["raw_length"]), float(alt.build_report["raw_length"]), TrackBuilder.STEP,
			branch_difference(p), e[6] * 1000.0])
	var ag := measure_agreement(main, alt, fk, 0.5)
	print("  shared road: largest distance between corresponding points %.3f mm before the split (s %.0f), %.3f mm after the merge (s %.0f)" % [
			float(ag["before"]) * 1000.0, float(ag["before_s"]), float(ag["after"]) * 1000.0, float(ag["after_s"])])
	var worst := 0.0
	for nm: String in f:
		if af.has(nm) and float(f[nm]) > float(fk["merge_main"]):
			worst = maxf(worst, absf(float(af[nm]) - float(f[nm]) - float(fk["shift"])))
	print("  features after the merge: alt s - main s differs from the shift by at most %.4f mm" % (worst * 1000.0))
	# zones: flat, full width, railed outside
	for z: Array in [["split..gore+10", split, float(fk["gore_main"]) + 10.0, split, float(fk["gore_alt"]) + 10.0],
			["join-10..merge", float(fk["join_main"]) - 10.0, float(fk["merge_main"]), float(fk["join_alt"]) - 10.0, float(fk["merge_alt"])]]:
		print("  zone %-15s main: %s   alt: %s" % [z[0], _zone(main, z[1], z[2]), _zone(alt, z[3], z[4])])
	var isl := measure_island(main, alt, fk)
	print("  centre lines: at most %.2f m apart (alt s %.0f); at least 20 m apart from alt s %.0f to %.0f (%.0f m past the gore to %.0f m before the join)" % [
			float(isl["centre_max"]), float(isl["centre_max_s"]), float(isl["apart_s0"]), float(isl["apart_s1"]),
			float(isl["apart_s0"]) - float(fk["gore_alt"]), float(fk["join_alt"]) - float(isl["apart_s1"])])
	print("  island between the inner edges: up to %.2f m wide, at least %.2f m wherever the centre lines are 20 m apart" % [
			float(isl["island_max"]), float(isl["island_min"])])
	print("  --- along the alt branch (alt s, main s abreast, centre lines apart, island, alt height, half-widths alt / main, rails alt L R)")
	var rows: Array = isl["rows"]
	for k in range(0, rows.size(), 12):
		var r: Dictionary = rows[k]
		var s_alt: float = r["s_alt"]
		print("    %7.1f  %7.1f  %6.2f  %6.2f  %6.2f   %.2f / %.2f   %d %d" % [s_alt, float(r["s_main"]), float(r["centre"]),
				float(r["island"]), float(r["y"]), alt.half_width_at(s_alt), main.half_width_at(r["s_main"]),
				alt.wall_l[alt.index_at(s_alt)], alt.wall_r[alt.index_at(s_alt)]])


# Half-width range, height range and rails of a stretch, as text.
func _zone(t: TrackPath, s0: float, s1: float) -> String:
	var hw_lo := INF
	var hw_hi := -INF
	var y_lo := INF
	var y_hi := -INF
	var rails := true
	var s := s0
	while s <= s1:
		hw_lo = minf(hw_lo, t.half_width_at(s))
		hw_hi = maxf(hw_hi, t.half_width_at(s))
		y_lo = minf(y_lo, t.pos_at(s).y)
		y_hi = maxf(y_hi, t.pos_at(s).y)
		var i := t.index_at(s)
		rails = rails and t.wall_l[i] != 0 and t.wall_r[i] != 0 and t.surface[i] != 0
		s += 0.5
	return "s %.1f..%.1f hw %.3f..%.3f y %.3f..%.3f %s" % [s0, s1, hw_lo, hw_hi, y_lo, y_hi, "railed" if rails else "RAIL MISSING"]


# ---------------------------------------------------------------------------
# the jump
# ---------------------------------------------------------------------------

## Point-mass jump over every gap of the lap at a range of speeds (DESIGN.md section 6 rules).
func _jumps(t: TrackPath, feat: Dictionary) -> void:
	print("=== JUMPS on the alt lap (gravity 38 along -up, land when road, moving down, -1.5 < h <= 0)")
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		var s1: float = g["s1"]
		var lip := t.pos_at(s0)
		var far := t.pos_at(s1)
		print("  gap s %.1f .. %.1f (%.1f m), lip Y %.2f climbing %.1f deg, far edge Y %.2f (%.2f below the lip) falling %.1f deg" % [
				s0, s1, s1 - s0, lip.y, rad_to_deg(asin(t.fwd_at(s0).y)), far.y, lip.y - far.y, -rad_to_deg(asin(t.fwd_at(s1).y))])
		var v_min := 40.0
		while v_min > 10.0 and CoilspireLayout.simulate_jump(t, s0, v_min - 1.0)["landed"]:
			v_min -= 1.0
		print("  slowest speed that clears it: %.0f m/s" % v_min)
		# how far the railed road reaches after the far edge
		var railed := 0.0
		while railed < 200.0 and t.has_surface(s1 + railed) and t.has_wall(s1 + railed, -1) and t.has_wall(s1 + railed, 1):
			railed += 0.5
		print("  railed road after the far edge: %.1f m (open_in at +%.1f); half-width 8 for %.1f m" % [
				railed, float(feat.get("open_in", s1)) - s1, _full_width(t, s1)])
		for v: float in [22.0, 26.0, 28.0, 30.0, 31.0, 32.0, 33.0, 34.0, 36.0, 40.0, 46.0, 52.0, 58.0, 62.0, 66.0]:
			var r := CoilspireLayout.simulate_jump(t, s0, v)
			var line := "    v %4.1f: " % v
			if r["landed"]:
				line += "lands %.1f m past the far edge (s %.1f), air %.2f s, peak h %.2f, impact %.1f m/s, then %.1f m of railed road" % [
						float(r["s"]) - s1, float(r["s"]), float(r["time"]), float(r["peak"]), float(r["impact"]), s1 + railed - float(r["s"])]
			else:
				line += "FALLS (s %.1f h %.2f after %.2f s)" % [float(r["s"]), float(r["h"]), float(r["time"])]
			print(line)
		for v: float in [40.0, 52.0, 62.0]:
			var r := CoilspireLayout.simulate_jump(t, s0, v, true)
			var line := "    path v %.0f (s-s0:h): " % v
			var path: Array = r["path"]
			for k in range(0, path.size(), 6):
				var q: Vector2 = path[k]
				line += "%.1f:%.2f  " % [q.x - s0, q.y]
			print(line)
		# the mid-air Power Cell hangs on the unboosted flight path, over the middle of the gap
		var mid := (s0 + s1) * 0.5
		for v: float in [40.0, 52.0, 62.0]:
			print("    h of the flight path over the middle of the gap (s %.1f) at %.0f m/s: %.2f" % [mid, v, _path_h(t, s0, v, mid)])


func _full_width(t: TrackPath, s0: float) -> float:
	var d := 0.0
	while d < 200.0 and t.half_width_at(s0 + d) > 7.99:
		d += 0.5
	return d


# Height of the flight path above the (missing) road at s.
func _path_h(t: TrackPath, s_lip: float, speed: float, s: float) -> float:
	var path: Array = CoilspireLayout.simulate_jump(t, s_lip, speed, true)["path"]
	for k in range(1, path.size()):
		var a: Vector2 = path[k - 1]
		var b: Vector2 = path[k]
		if b.x >= s:
			return lerpf(a.y, b.y, clampf((s - a.x) / maxf(b.x - a.x, 1.0e-6), 0.0, 1.0))
	return 0.0


# ---------------------------------------------------------------------------
# pictures
# ---------------------------------------------------------------------------

## Both laps from above: x east to the right, north (-z) up. '.' is the road the laps
## share, 'm' Market Street (main lap), 'a' the Lantern Skyway (alt lap); a digit or
## letter stands where a section begins (the legend follows the picture).
func _top_view(main: TrackPath, alt: TrackPath, fk: Dictionary) -> void:
	const COL := 7.0
	const ROW := 14.0
	print("=== TOP VIEW (one column = %.0f m east, one row = %.0f m south; north is up)" % [COL, ROW])
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for t: TrackPath in [main, alt]:
		for i in t.count:
			lo = lo.min(Vector2(t.pos[i].x, t.pos[i].z))
			hi = hi.max(Vector2(t.pos[i].x, t.pos[i].z))
	lo -= Vector2(COL, ROW)
	var cols := int(ceil((hi.x - lo.x) / COL)) + 2
	var rows := int(ceil((hi.y - lo.y) / ROW)) + 2
	var grid: Array[PackedByteArray] = []
	for r in rows:
		var line := PackedByteArray()
		line.resize(cols)
		line.fill(32)
		grid.append(line)
	var split: float = fk.get("split", -1.0)
	var merge_main: float = fk.get("merge_main", -1.0)
	var merge_alt: float = fk.get("merge_alt", -1.0)
	for i in main.count:
		var s := i * main.ds
		_plot(grid, lo, COL, ROW, main.pos[i], "m" if s > split and s < merge_main else ".")
	for i in alt.count:
		var s := i * alt.ds
		if s > split and s < merge_alt:
			_plot(grid, lo, COL, ROW, alt.pos[i], "a")
	var legend := ""
	var marks := alt.sorted_marks()
	for k in marks.size():
		var nm: String = marks[k]["name"]
		var ch := "0123456789ABCDEFGHIJ".substr(k, 1)
		var on_main := main.marks.has(nm)
		var t := main if on_main else alt
		_plot(grid, lo, COL, ROW, t.pos_at(t.marks[nm]), ch)
		legend += "%s %s  " % [ch, nm]
	for r in rows:
		print("  |", grid[r].get_string_from_ascii().rstrip(" "))
	print("  ", legend)
	print("  left edge X %.0f, top edge Z %.0f" % [lo.x, lo.y])


func _plot(grid: Array[PackedByteArray], lo: Vector2, col: float, row: float, p: Vector3, ch: String) -> void:
	var c := int(floor((p.x - lo.x) / col))
	var r := int(floor((p.z - lo.y) / row))
	if r >= 0 and r < grid.size() and c >= 0 and c < grid[r].size():
		grid[r][c] = ch.unicode_at(0)


## The Sky Bridge from the south: x east to the right, height up.
func _side_view(t: TrackPath, f: Dictionary) -> void:
	const COL := 3.0
	const ROW := 6.0
	var s0: float = t.marks["sky_bridge"]
	var s1: float = t.marks["riverside"]
	print("=== SIDE VIEW of the Sky Bridge, from the south (one column = %.0f m east, one row = %.0f m up)" % [COL, ROW])
	var x0 := t.pos_at(s0).x - COL
	var x1 := t.pos_at(s1).x + COL
	var cols := int(ceil((x1 - x0) / COL)) + 1
	var top := 0.0
	var s := s0
	while s <= s1:
		top = maxf(top, t.pos_at(s).y)
		s += 1.0
	var rows := int(floor(top / ROW)) + 2
	var grid: Array[PackedByteArray] = []
	for r in rows:
		var line := PackedByteArray()
		line.resize(cols)
		line.fill(32)
		grid.append(line)
	s = s0
	while s <= s1:
		var p := t.pos_at(s)
		var c := int(floor((p.x - x0) / COL))
		var r := rows - 1 - int(floor((p.y + ROW * 0.5) / ROW))
		if r >= 0 and r < rows and c >= 0 and c < cols:
			grid[r][c] = "#".unicode_at(0)
		s += 0.5
	for r in rows:
		print("  %5.0f |%s" % [(rows - 1 - r) * ROW, grid[r].get_string_from_ascii().rstrip(" ")])
	var deck0 := t.pos_at(f["deck_in"])
	var deck1 := t.pos_at(f["deck_out"])
	var mid := (float(f["deck_in"]) + float(f["deck_out"])) * 0.5
	print("  deck: Y %.3f at deck_in, %.3f in the middle, %.3f at deck_out; X %.1f .. %.1f; up there (%.3f %.3f %.3f)" % [
			deck0.y, t.pos_at(mid).y, deck1.y, deck0.x, deck1.x, t.up_at(mid).x, t.up_at(mid).y, t.up_at(mid).z])
	var up_mid := (float(f["sky_up_in"]) + float(f["sky_up_out"])) * 0.5
	var down_mid := (float(f["sky_down_in"]) + float(f["sky_down_out"])) * 0.5
	print("  climb: X %.2f, road faces (%.2f %.2f %.2f); descent: X %.2f, road faces (%.2f %.2f %.2f)" % [
			t.pos_at(up_mid).x, t.up_at(up_mid).x, t.up_at(up_mid).y, t.up_at(up_mid).z,
			t.pos_at(down_mid).x, t.up_at(down_mid).x, t.up_at(down_mid).y, t.up_at(down_mid).z])
	var before := float(f["sky_in"]) - 10.0
	var after := float(f["sky_out"]) + 10.0
	print("  10 m before sky_in: Y %.4f heading (%.4f %.4f %.4f); 10 m after sky_out: Y %.4f Z %.4f heading (%.4f %.4f %.4f) up (%.4f %.4f %.4f)" % [
			t.pos_at(before).y, t.fwd_at(before).x, t.fwd_at(before).y, t.fwd_at(before).z,
			t.pos_at(after).y, t.pos_at(after).z, t.fwd_at(after).x, t.fwd_at(after).y, t.fwd_at(after).z,
			t.up_at(after).x, t.up_at(after).y, t.up_at(after).z])


## Batteries and pads of the cached layout: which lap, where on it, where in the world,
## and how far from the fork's overlap zones.
func _placements(fk: Dictionary) -> void:
	var main := TaipeiLayout.track()
	var alt := TaipeiLayout.alt_track()
	var pl := TaipeiLayout.placements(main)
	var cells := 0
	var power := 0
	print("=== PLACEMENTS (lap, s, x, h, section; world position; road half-width there)")
	for b: Dictionary in pl["batteries"]:
		var on_alt := b.has("fork")
		var t := alt if on_alt else main
		var w := t.to_world(b["s"], b["x"], b["h"])
		if int(b["kind"]) == TaipeiLayout.KIND_POWER:
			power += 1
		else:
			cells += 1
		print("  %-10s %-4s s %7.1f x %5.1f h %4.2f  %-16s X %7.1f Y %6.2f Z %7.1f  hw %.2f%s" % [
				"Power Cell" if int(b["kind"]) == TaipeiLayout.KIND_POWER else "Cell", "alt" if on_alt else "main",
				float(b["s"]), float(b["x"]), float(b["h"]), b["where"], w.x, w.y, w.z, t.half_width_at(b["s"]),
				"" if t.has_surface(b["s"]) else "  (in mid-air)"])
	print("  %d Cells, %d Power Cells" % [cells, power])
	for q: Dictionary in pl["boost_pads"]:
		var on_alt := q.has("fork")
		var t := alt if on_alt else main
		var w0 := t.to_world(q["s0"], q["x"], 0.0)
		var w1 := t.to_world(q["s1"], q["x"], 0.0)
		print("  %-10s %-4s s %7.1f .. %7.1f x %5.1f half-width %.1f  %-16s X %7.1f Y %5.2f Z %7.1f -> X %7.1f Y %5.2f Z %7.1f" % [
				"boost pad", "alt" if on_alt else "main", float(q["s0"]), float(q["s1"]), float(q["x"]), float(q["half_width"]),
				q["where"], w0.x, w0.y, w0.z, w1.x, w1.y, w1.z])
	print("  %d boost pads" % (pl["boost_pads"] as Array).size())
	if not fk.is_empty():
		print("  overlap zones (plus 5 m): main s %.1f .. %.1f and %.1f .. %.1f; alt s %.1f .. %.1f and %.1f .. %.1f" % [
				float(fk["split"]) - 5.0, float(fk["gore_main"]) + 5.0, float(fk["join_main"]) - 5.0, float(fk["merge_main"]) + 5.0,
				float(fk["split"]) - 5.0, float(fk["gore_alt"]) + 5.0, float(fk["join_alt"]) - 5.0, float(fk["merge_alt"]) + 5.0])
	var g: Dictionary = pl["grid_slots"][0]
	var last: Dictionary = pl["grid_slots"][(pl["grid_slots"] as Array).size() - 1]
	print("  grid: %d slots, pole at s %.1f x %.1f, last at s %.1f x %.1f" % [(pl["grid_slots"] as Array).size(),
			float(g["s"]), float(g["x"]), float(last["s"]), float(last["x"])])
	for lap: Array in [["main", main], ["alt", alt]]:
		var h := TaipeiLayout.drive_hints(lap[1])
		print("  hints, %s lap: no_rail %s" % [lap[0], str(h["no_rail"])])
		print("    gaps %s" % str(h["gaps"]))
		print("    blind %s, inverted %s, %d corners" % [str(h["blind"]), str(h["inverted"]), (h["corners"] as Array).size()])


func _dump(main: TrackPath, alt: TrackPath, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("cannot write ", path)
		return
	f.store_line("lap,s,x,y,z,ux,uy,uz,rx,ry,rz,hw,surface,wl,wr")
	for lap: Array in [["main", main], ["alt", alt]]:
		var t: TrackPath = lap[1]
		for i in t.count:
			var p := t.pos[i]
			var u := t.up[i]
			var rr := t.right[i]
			f.store_line("%s,%.2f,%.3f,%.3f,%.3f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.2f,%d,%d,%d" % [
					lap[0], i * t.ds, p.x, p.y, p.z, u.x, u.y, u.z, rr.x, rr.y, rr.z, t.half_width[i], t.surface[i], t.wall_l[i], t.wall_r[i]])
	f.close()
	print("wrote ", path)
