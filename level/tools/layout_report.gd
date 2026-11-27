extends SceneTree
## Design tool for the Coilspire layout (not a test, never run by tools/test.sh).
##
##   $GODOT --headless --path . --script res://level/tools/layout_report.gd -- [options]
##     --solve [forward]   Newton-solve live_out / reactor_mid / reactor_slope so the program ends
##                         `forward` metres (default 30) straight behind its own start
##     --csv <file>        dump the centre line (s, pos, up, half-width, flags)
##     key=value ...       override any CoilspireLayout.P entry for this run
##
## Prints length, build_report, validate(), clearance_report(14, 60), the level limits
## of DESIGN.md section 7 and where every mark and feature lies.

const SOLVE_KEYS: Array[String] = ["live_out", "reactor_mid", "reactor_slope"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var p: Dictionary = CoilspireLayout.P.duplicate()
	var solve := false
	var forward := 30.0
	var csv := ""
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--solve":
			solve = true
			if i + 1 < args.size() and args[i + 1].is_valid_float():
				forward = args[i + 1].to_float()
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
		p = _solve(p, forward)
		var line := ""
		for k in SOLVE_KEYS:
			line += '"%s": %.3f, ' % [k, float(p[k])]
		print("SOLVED  ", line)
	var lap := CoilspireLayout.build_with(p)
	_report(lap["track"], lap["feat"])
	_jumps(lap["track"])
	if not csv.is_empty():
		_dump(lap["track"], csv)
	quit(0)


func _closure(p: Dictionary) -> Vector3:
	var t := CoilspireLayout.program(p).build(true)
	return t.build_report["closure_offset"]


func _solve(p0: Dictionary, forward: float) -> Dictionary:
	var p := p0.duplicate()
	var target := Vector3(0.0, 0.0, forward)
	for it in 8:
		var e := _closure(p) - target
		print("  solve %d: offset error right %.4f up %.4f forward %.4f" % [it, e.x, e.y, e.z])
		if e.length() < 0.002:
			break
		var cols: Array[Vector3] = []
		for k in SOLVE_KEYS:
			var q := p.duplicate()
			q[k] = float(q[k]) + 1.0
			cols.append(_closure(q) - target - e)
		var jac := Basis(cols[0], cols[1], cols[2])
		if absf(jac.determinant()) < 1.0e-6:
			print("  solve: singular Jacobian")
			break
		var step := jac.inverse() * (-e)
		for j in 3:
			p[SOLVE_KEYS[j]] = float(p[SOLVE_KEYS[j]]) + step[j]
	return p


func _report(t: TrackPath, feat: Dictionary) -> void:
	var r := t.build_report
	print("length %.2f  count %d  ds %.5f  raw %.2f" % [t.length, t.count, t.ds, float(r["raw_length"])])
	print("closure: distance %.3f  offset(right, up, fwd) %s  angle %.3f deg" % [
			float(r["closure_distance"]), str(r["closure_offset"]), float(r["closure_angle_deg"])])
	print("connector: length %.2f  min radius %.1f  twist %.3f deg  s %.1f .. %.1f" % [
			float(r["connector_length"]), float(r["connector_min_radius"]),
			float(r["twist_correction_deg"]), float(r["connector_s0"]), float(r["connector_s1"])])
	print("min radius (any direction) %.2f at s=%.0f   max up step %.3f deg/m at s=%.0f" % [
			float(r["min_radius"]), float(r["min_radius_s"]), float(r["max_up_step_deg"]), float(r["max_up_step_s"])])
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
	print("turn radius min %.2f at s=%.0f | pitch radius min %.2f at s=%.0f | twist max %.3f deg/m at s=%.0f (360 in %.1f m)" % [
			1.0 / maxf(ky, 1.0e-9), ky_s, 1.0 / maxf(kp, 1.0e-9), kp_s, rad_to_deg(kt), kt_s, 360.0 / maxf(rad_to_deg(kt), 1.0e-6)])
	print("height range %.1f .. %.1f" % [lo, hi])
	print("gaps: ", r["gaps"])
	print("validate: ", t.validate())
	print("clearance(14, 60): ", t.clearance_report(14.0, 60.0))
	print("clearance(22, 60): ", t.clearance_report(22.0, 60.0))
	print("--- sections")
	for m: Dictionary in t.sorted_marks():
		_where(t, m["name"], m["s"])
	print("--- features")
	var names: Array = feat.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return float(feat[a]) < float(feat[b]))
	for nm: String in names:
		_where(t, nm, feat[nm])


func _where(t: TrackPath, nm: String, s: float) -> void:
	var p := t.pos_at(s)
	var f := t.fwd_at(s)
	var u := t.up_at(s)
	var bearing := fposmod(rad_to_deg(atan2(f.x, -f.z)), 360.0)
	print("  %-16s s %7.1f  E %7.1f N %7.1f Y %6.1f  bearing %5.1f  climb %5.1f  up(%.2f %.2f %.2f)  hw %.1f" % [
			nm, s, p.x, -p.z, p.y, bearing, rad_to_deg(asin(clampf(f.y, -1.0, 1.0))), u.x, u.y, u.z, t.half_width_at(s)])


func _dump(t: TrackPath, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("cannot write ", path)
		return
	f.store_line("s,x,y,z,ux,uy,uz,rx,ry,rz,hw,surface,wl,wr")
	for i in t.count:
		var p := t.pos[i]
		var u := t.up[i]
		var rr := t.right[i]
		f.store_line("%.2f,%.3f,%.3f,%.3f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.2f,%d,%d,%d" % [
				i * t.ds, p.x, p.y, p.z, u.x, u.y, u.z, rr.x, rr.y, rr.z, t.half_width[i], t.surface[i], t.wall_l[i], t.wall_r[i]])
	f.close()
	print("wrote ", path)


## Point-mass jump over every gap at a range of speeds (DESIGN.md section 6 rules).
func _jumps(t: TrackPath) -> void:
	print("--- jumps (gravity 38 along -up, land when road, moving down, -1.5 < h <= 0)")
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		var s1: float = g["s1"]
		print("  gap s %.1f .. %.1f (%.1f m)" % [s0, s1, s1 - s0])
		for v: float in [24.0, 28.0, 30.0, 32.0, 34.0, 36.0, 40.0, 46.0, 52.0, 58.0, 62.0, 66.0]:
			var r := CoilspireLayout.simulate_jump(t, s0, v)
			var line := "    v %4.1f: " % v
			if r["landed"]:
				line += "lands %.1f m past the gap end (s %.1f), air %.2f s, peak h %.2f, impact %.1f m/s, x %.2f" % [
						float(r["s"]) - s1, float(r["s"]), float(r["time"]), float(r["peak"]), float(r["impact"]), float(r["x"])]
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
