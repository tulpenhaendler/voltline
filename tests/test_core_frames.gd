extends SceneTree
## DemoTrack: orthonormal frames, no up flips, uniform spacing, exact closure,
## interpolation consistency, and that every advertised feature is really there.

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 14:
		_fails.append(msg)


func _initialize() -> void:
	var t := DemoTrack.build()
	var n := t.count
	_check(n > 800 and n < 1000, "count %d not about 900" % n)
	_check(t.closed, "not closed")
	_check(absf(t.ds - t.length / n) < 1.0e-9, "ds != length / count")
	_check(absf(t.ds - 1.0) < 0.01, "ds %.4f not about 1" % t.ds)

	# --- frames at samples -----------------------------------------------------
	var worst_ortho := 0.0
	var worst_up_deg := 0.0
	var worst_up_s := 0.0
	var worst_space := 0.0
	for i in n:
		var f := t.fwd[i]
		var u := t.up[i]
		var r := t.right[i]
		var e := maxf(absf(f.length() - 1.0), maxf(absf(u.length() - 1.0), absf(r.length() - 1.0)))
		e = maxf(e, maxf(absf(f.dot(u)), maxf(absf(f.dot(r)), absf(u.dot(r)))))
		e = maxf(e, (r - f.cross(u)).length())
		worst_ortho = maxf(worst_ortho, e)
		var j := (i + 1) % n
		var a := rad_to_deg(u.angle_to(t.up[j]))
		if a > worst_up_deg:
			worst_up_deg = a
			worst_up_s = i * t.ds
		worst_space = maxf(worst_space, absf(t.pos[i].distance_to(t.pos[j]) - t.ds) / t.ds)
	_check(worst_ortho < 1.0e-4, "frame not orthonormal: %.6f" % worst_ortho)
	_check(worst_up_deg < 6.0, "up flips: %.2f deg between samples at s=%.0f" % [worst_up_deg, worst_up_s])
	_check(worst_space < 0.01, "spacing off by %.3f %%" % (worst_space * 100.0))

	# --- interpolated frames ---------------------------------------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var worst_interp := 0.0
	for _k in 3000:
		var s := rng.randf() * t.length
		var x := t.frame_at(s)
		var b := x.basis
		var e := maxf(absf(b.x.length() - 1.0), maxf(absf(b.y.length() - 1.0), absf(b.z.length() - 1.0)))
		e = maxf(e, maxf(absf(b.x.dot(b.y)), maxf(absf(b.x.dot(b.z)), absf(b.y.dot(b.z)))))
		e = maxf(e, (b.x - (-b.z).cross(b.y)).length())
		e = maxf(e, (b.x - t.right_at(s)).length())
		e = maxf(e, (b.y - t.up_at(s)).length())
		e = maxf(e, (-b.z - t.fwd_at(s)).length())
		e = maxf(e, (x.origin - t.pos_at(s)).length())
		e = maxf(e, (t.to_world(s, 2.0, 1.0) - (x.origin + b.x * 2.0 + b.y * 1.0)).length())
		worst_interp = maxf(worst_interp, e)
	_check(worst_interp < 1.0e-4, "interpolated frame error %.6f" % worst_interp)

	# pos_at is a smooth curve whose tangent is fwd_at
	var worst_speed := 0.0
	var worst_tan_deg := 0.0
	var step := 0.1
	var steps := int(t.length / step)
	for k in steps:
		var s := k * step
		var d := t.pos_at(s + step) - t.pos_at(s)
		worst_speed = maxf(worst_speed, absf(d.length() / step - 1.0))
		worst_tan_deg = maxf(worst_tan_deg, rad_to_deg(d.angle_to(t.fwd_at(s + step * 0.5))))
	_check(worst_speed < 0.01, "pos_at speed off by %.3f %%" % (worst_speed * 100.0))
	_check(worst_tan_deg < 0.6, "fwd_at is %.3f deg off the tangent of pos_at" % worst_tan_deg)

	# --- closure ---------------------------------------------------------------
	var eps := 0.01
	var fa := t.frame_at(t.length - eps)
	var fb := t.frame_at(eps)
	_check(fa.origin.distance_to(fb.origin) < 2.0 * eps * 1.05, "position jumps across s = length")
	_check(absf(fa.origin.distance_to(fb.origin) - 2.0 * eps) < 0.002, "position not continuous across s = length")
	_check(rad_to_deg((-fa.basis.z).angle_to(-fb.basis.z)) < 0.2, "fwd kinks across s = length")
	_check(rad_to_deg(fa.basis.y.angle_to(fb.basis.y)) < 0.2, "up kinks across s = length")
	_check(t.pos_at(t.length).distance_to(t.pos_at(0.0)) < 1.0e-5, "pos_at(length) != pos_at(0)")
	_check(t.pos_at(-3.0).distance_to(t.pos_at(t.length - 3.0)) < 1.0e-4, "negative s does not wrap")
	_check(t.pos_at(t.length * 2.0 + 7.0).distance_to(t.pos_at(7.0)) < 1.0e-3, "s beyond two laps does not wrap")
	# curvature is continuous across the seam too
	_check(absf(t.curv_yaw[0] - t.curv_yaw[n - 1]) < 2.0e-3 and absf(t.curv_pitch[0] - t.curv_pitch[n - 1]) < 2.0e-3,
			"curvature jumps across the seam")

	# --- wrap_s / s_diff -------------------------------------------------------
	var length := t.length
	_check(absf(t.wrap_s(length + 2.0) - 2.0) < 1.0e-9, "wrap_s above")
	_check(absf(t.wrap_s(-2.0) - (length - 2.0)) < 1.0e-9, "wrap_s below")
	_check(t.wrap_s(length) == 0.0, "wrap_s(length) != 0")
	_check(absf(t.s_diff(1.0, length - 1.0) - 2.0) < 1.0e-9, "s_diff across the line (forward)")
	_check(absf(t.s_diff(length - 1.0, 1.0) + 2.0) < 1.0e-9, "s_diff across the line (backward)")
	_check(absf(t.s_diff(length * 0.5, 0.0) - length * 0.5) < 1.0e-9, "s_diff half lap must be +length/2")
	_check(absf(t.s_diff(30.0, 10.0) - 20.0) < 1.0e-9, "s_diff plain")

	# --- start: straight, rails, road -------------------------------------------
	_check(absf(float(t.marks["start"])) < 1.0e-9, "start mark is not s = 0")
	for k in range(-15, 16):
		var s := float(k)
		_check(absf(t.curv_yaw_at(s)) < 1.0e-3 and absf(t.curv_pitch_at(s)) < 1.0e-3 and absf(t.curv_twist_at(s)) < 1.0e-3,
				"start is not straight at s=%d" % k)
		_check(t.has_surface(s) and t.has_wall(s, -1) and t.has_wall(s, 1), "start has no road/rails at s=%d" % k)
	_check(t.up_at(0.0).distance_to(Vector3.UP) < 1.0e-3, "start is not level")

	# --- features ----------------------------------------------------------------
	var m := t.marks
	for nm: String in ["start", "loop", "corkscrew", "ramp", "gap", "landing", "wrap", "inverted",
			"untwist", "norail", "turn_right", "climb", "home"]:
		_check(m.has(nm), "missing mark " + nm)
	if _fails.is_empty():
		var loop_pitch := _integral(t, t.curv_pitch, float(m["loop"]) - 8.0, float(m["corkscrew"]) - 4.0)
		# the loop is a helix (22 m of sideways shift), so its tangent sweeps a cone:
		# the integral of curvature is 2 pi * cos(helix angle), not quite 2 pi
		var helix := atan(22.0 / (TAU * DemoTrack.LOOP_RADIUS))
		_check(absf(loop_pitch - TAU * cos(helix)) < 0.05, "loop pitch integral %.3f != %.3f" % [loop_pitch, TAU * cos(helix)])
		var top := float(m["loop"]) + 0.5 * TAU * DemoTrack.LOOP_RADIUS / cos(helix)
		_check(t.up_at(top).y < -0.97, "top of the loop is not upside down")
		_check(t.pos_at(top).y > 2.0 * DemoTrack.LOOP_RADIUS - 2.0, "top of the loop is not %.0f m up" % (2.0 * DemoTrack.LOOP_RADIUS))
		var roll := _integral(t, t.curv_twist, float(m["corkscrew"]) - 8.0, float(m["ramp"]) - 2.0)
		_check(absf(roll - TAU) < 0.05, "corkscrew roll integral %.3f != 2 pi" % roll)
		var wrap_pitch := _integral(t, t.curv_pitch, float(m["wrap"]) - 8.0, float(m["inverted"]) + 8.0)
		_check(absf(wrap_pitch + PI) < 0.05, "wrap pitch integral %.3f != -pi" % wrap_pitch)
		var inv_mid := float(m["inverted"]) + 25.0
		_check(t.up_at(inv_mid).y < -0.999, "inverted stretch is not upside down")
		_check(t.has_surface(inv_mid) and t.has_wall(inv_mid, -1), "inverted stretch has no road/rails")
		var gap_mid := (float(m["gap"]) + float(m["landing"])) * 0.5
		_check(not t.has_surface(gap_mid), "gap has road")
		_check(absf(float(m["landing"]) - float(m["gap"]) - DemoTrack.GAP_LENGTH) < 0.05, "gap length")
		var nr := float(m["norail"]) + 35.0
		_check(not t.has_wall(nr, -1) and not t.has_wall(nr, 1) and t.has_surface(nr), "norail stretch has rails")
		_check(absf(t.half_width_at(nr) - DemoTrack.NARROW_HALF_WIDTH) < 0.01, "norail stretch is not narrow")
		_check(absf(t.half_width_at(0.0) - 8.0) < 1.0e-4, "start width")
		# banked turns both ways: road normal leans toward the inside of the turn
		var sr := float(m["turn_right"]) + 23.0
		_check(t.curv_yaw_at(sr) < -0.025, "turn_right does not bend right")
		_check(t.up_at(sr).dot(t.right_at(sr) * Vector3(1, 0, 1)) > 0.0 and t.up_at(sr).y < 0.95, "turn_right is not banked inward")
		_check(t.curv_pitch_at(sr) > 0.005, "banked right turn should read as concave")
		var sl := float(m["climb"]) + 70.0
		_check(t.curv_yaw_at(sl) > 0.02, "climb does not bend left")
		_check(t.up_at(sl).y < 0.97 and t.fwd_at(sl).y > 0.1, "climb is not banked / not climbing")
		_check(t.pos_at(float(m["home"]) + 8.0).y - t.pos_at(float(m["climb"]) - 8.0).y > 39.0, "climb does not gain 40 m")

	if _fails.is_empty():
		print("TEST core_frames: PASS  (%d samples, ortho %.7f, max up step %.2f deg, spacing %.3f %%)"
				% [n, worst_ortho, worst_up_deg, worst_space * 100.0])
	else:
		print("TEST core_frames: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


func _integral(t: TrackPath, arr: PackedFloat32Array, s0: float, s1: float) -> float:
	var i0 := int(round(s0 / t.ds))
	var i1 := int(round(s1 / t.ds))
	var sum := 0.0
	for i in range(i0, i1):
		sum += arr[posmod(i, t.count)] * t.ds
	return sum
