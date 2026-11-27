extends SceneTree
## TrackPath.project(): round trips everywhere and inside every special section,
## continuous tracking for more than two laps, far hints, project_global, open strips.

const TOL := 0.02

var _fails: PackedStringArray = PackedStringArray()
var _worst := 0.0


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 14:
		_fails.append(msg)


func _initialize() -> void:
	var t := DemoTrack.build()
	var m := t.marks
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026

	# --- round trips ---------------------------------------------------------------
	_round_trip(t, rng, "anywhere", 0.0, t.length, 4000)
	var helix := atan(22.0 / (TAU * DemoTrack.LOOP_RADIUS))
	_round_trip(t, rng, "loop", float(m["loop"]), float(m["loop"]) + TAU * DemoTrack.LOOP_RADIUS / cos(helix), 1500)
	_round_trip(t, rng, "corkscrew", float(m["corkscrew"]), float(m["corkscrew"]) + 96.0, 1500)
	_round_trip(t, rng, "wrap", float(m["wrap"]), float(m["inverted"]), 1500)
	_round_trip(t, rng, "inverted", float(m["inverted"]), float(m["untwist"]), 1500)
	_round_trip(t, rng, "untwist", float(m["untwist"]), float(m["norail"]), 800)
	_round_trip(t, rng, "gap", float(m["ramp"]), float(m["wrap"]), 800)
	_round_trip(t, rng, "climb", float(m["turn_right"]), float(m["home"]), 800)
	_round_trip(t, rng, "seam", t.length - 12.0, t.length + 12.0, 800)

	# --- tracking: march a point round the track, feeding back the previous s ---------
	var step := 0.6
	var laps := 2.25
	var steps := int(t.length * laps / step)
	var marched := 0
	for x_frac: float in [-0.9, 0.0, 0.9]:
		for h: float in [0.0, 1.5, 3.0]:
			var hint := 0.0
			var total := 0.0
			var first := true
			for k in steps:
				var s_true := k * step
				var x := x_frac * t.half_width_at(s_true)
				var res := t.project(t.to_world(s_true, x, h), hint)
				if not first:
					var adv := t.s_diff(res.x, hint)
					total += adv
					if adv <= 0.0 or absf(adv - step) > TOL:
						_check(false, "tracking x=%.1f h=%.1f: s advanced %.4f at s=%.1f (expected %.1f)" % [x_frac, h, adv, s_true, step])
						break
				if absf(res.y - x) > TOL or absf(res.z - h) > TOL:
					_check(false, "tracking x=%.1f h=%.1f: got x=%.3f h=%.3f at s=%.1f" % [x_frac, h, res.y, res.z, s_true])
					break
				hint = res.x
				first = false
				marched += 1
			_check(absf(total - (steps - 1) * step) < 0.05, "tracking x=%.1f h=%.1f: covered %.2f of %.2f m" % [x_frac, h, total, (steps - 1) * step])
	_check(marched == steps * 9, "tracking stopped early (%d of %d steps)" % [marched, steps * 9])

	# a point that moves in a straight world line across the gap (as a flying kart does)
	var g0 := float(m["gap"]) - 4.0
	var p := t.to_world(g0, 2.0, 0.0)
	var dir := t.fwd_at(g0)
	var hint2 := g0
	var prev_s := g0
	for _k in 60:
		p += dir * 0.4
		var res2 := t.project(p, hint2)
		_check(t.s_diff(res2.x, prev_s) > 0.2 and t.s_diff(res2.x, prev_s) < 0.6, "flight over the gap: s jumped")
		prev_s = res2.x
		hint2 = res2.x
	_check(t.project(p, hint2).z > 0.5, "a straight flight off the crest should end up above the road")

	# --- far hints still converge on plain track ------------------------------------
	for _k in 600:
		var s := float(m["norail"]) + rng.randf_range(10.0, 60.0)
		var x := rng.randf_range(-4.0, 4.0)
		var res := t.project(t.to_world(s, x, 1.0), s + rng.randf_range(-40.0, 40.0))
		_check(absf(t.s_diff(res.x, s)) < TOL and absf(res.y - x) < TOL, "far hint did not converge")

	# --- stacked decks stay apart: hint on the lower deck never snaps to the upper -----
	var s_low := float(m["norail"]) + 20.0
	var p_low := t.to_world(s_low, 0.0, 0.0)
	var res_low := t.project(p_low + Vector3(0, 30.0, 0), s_low)
	_check(absf(t.s_diff(res_low.x, s_low)) < 1.0 and absf(res_low.z - 30.0) < 0.5, "point between the decks left its deck")

	# --- project_global ---------------------------------------------------------------
	for _k in 300:
		var s := rng.randf() * t.length
		var x := rng.randf_range(-0.5, 0.5) * t.half_width_at(s)
		var res := t.project_global(t.to_world(s, x, 0.5))
		_check(absf(t.s_diff(res.x, s)) < TOL and absf(res.y - x) < TOL and absf(res.z - 0.5) < TOL,
				"project_global missed at s=%.1f (got %.2f)" % [s, res.x])

	# --- result is always inside [0, length) ---------------------------------------------
	var seam := t.project(t.to_world(-0.25, 1.0, 0.0), 0.5)
	_check(seam.x >= 0.0 and seam.x < t.length and absf(t.s_diff(seam.x, -0.25)) < TOL, "seam result not wrapped")

	# --- open strip ------------------------------------------------------------------------
	var b := TrackBuilder.new()
	b.straight(30.0).turn(60.0, 40.0).straight(30.0)
	var o := b.build(false)
	_check(not o.closed, "build(false) should be open")
	for _k in 300:
		var s := rng.randf() * o.length
		var x := rng.randf_range(-6.0, 6.0)
		var res := o.project(o.to_world(s, x, 1.0), clampf(s + rng.randf_range(-5.0, 5.0), 0.0, o.length))
		_check(absf(res.x - s) < TOL and absf(res.y - x) < TOL and absf(res.z - 1.0) < TOL, "open strip round trip at s=%.1f" % s)
	var past := o.project(o.pos_at(o.length) + o.fwd_at(o.length) * 9.0, o.length - 2.0)
	_check(absf(past.x - o.length) < 1.0e-3, "open strip: point past the end must clamp to length")
	var before := o.project(o.pos_at(0.0) - o.fwd_at(0.0) * 9.0, 3.0)
	_check(absf(before.x) < 1.0e-3, "open strip: point before the start must clamp to 0")
	_check(o.wrap_s(o.length + 5.0) == o.length and o.wrap_s(-5.0) == 0.0, "open strip wrap_s must clamp")

	if _fails.is_empty():
		print("TEST core_project: PASS  (worst round-trip error %.5f m, %d tracking steps)" % [_worst, marched])
	else:
		print("TEST core_project: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


func _round_trip(t: TrackPath, rng: RandomNumberGenerator, label: String, s0: float, s1: float, n: int) -> void:
	var worst := 0.0
	var worst_at := 0.0
	for _k in n:
		var s := rng.randf_range(s0, s1)
		var hw := t.half_width_at(s)
		var x := rng.randf_range(-hw, hw)
		var h := rng.randf_range(0.0, 3.0)
		var res := t.project(t.to_world(s, x, h), s + rng.randf_range(-5.0, 5.0))
		var e := maxf(absf(t.s_diff(res.x, s)), maxf(absf(res.y - x), absf(res.z - h)))
		if e > worst:
			worst = e
			worst_at = s
	_worst = maxf(_worst, worst)
	_check(worst < TOL, "round trip in %s: error %.4f m at s=%.1f" % [label, worst, worst_at])
