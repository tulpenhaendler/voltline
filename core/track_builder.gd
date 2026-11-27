class_name TrackBuilder
extends RefCounted
## Turtle that lays track. See DESIGN.md section 5 for the contract.
##
## A moving frame (fwd / up / right) is advanced in STEP-sized steps. Every segment
## sets constant yaw / pitch / twist rates plus an optional sideways creep ("shift").
## The piecewise-constant rates are low-pass filtered along the track before they are
## integrated (window = `smoothing` metres), so curvature ramps in and out of every
## segment: no kinks, clothoid-like entries, and the total angle of each segment is
## preserved exactly.
##
## Angles in degrees: yaw + = left, pitch + = nose up, twist + = roll right.
## Lengths are turtle lengths; a segment with shift is slightly longer on the road
## (sqrt(length^2 + shift^2)).

const STEP := 0.25                 ## integration step (m)
const CLOSED_EPS := 0.05           ## a program that ends this close to its start needs no connector

## Width (m) of the rate-smoothing window. A segment shorter than this never reaches
## its nominal curvature. Programs must begin and end with >= smoothing/2 of straight.
var smoothing: float = 12.0
## Width (m) of the window that eases bank in and out. Bank reaches half its value
## where the banked segment starts, so it begins about bank_smoothing/2 earlier.
var bank_smoothing: float = 24.0

var _start: Transform3D
var _ds: float
var _hw0: float
var _segs: Array[Dictionary] = []
var _total: float = 0.0
var _marks: Dictionary = {}
var _width_changes: Array[Dictionary] = []
var _cur_hw: float
var _wall_l: bool = true
var _wall_r: bool = true
var _surface: bool = true
var _bank: float = 0.0             # persistent overlay roll, radians, + = roll right


func _init(start: Transform3D = Transform3D.IDENTITY, ds: float = 1.0, half_width: float = 8.0) -> void:
	_start = start
	_ds = maxf(ds, 0.05)
	_hw0 = half_width
	_cur_hw = half_width


# ---------------------------------------------------------------------------
# authoring calls (all return self so they chain)
# ---------------------------------------------------------------------------

func straight(length: float) -> TrackBuilder:
	return _add(length, 0.0, 0.0, 0.0, 0.0, 0.0, _bank)


## Flat turn. angle_deg > 0 turns left. bank_deg > 0 tilts the road INTO the turn
## (inner edge lower) for this turn only; the path itself is not changed by bank.
func turn(angle_deg: float, radius: float, bank_deg: float = 0.0) -> TrackBuilder:
	var roll := _bank
	if bank_deg != 0.0:
		roll = -signf(angle_deg) * deg_to_rad(bank_deg)
	return _add(absf(deg_to_rad(angle_deg)) * radius, angle_deg, 0.0, 0.0, 0.0, 0.0, roll)


## Vertical arc. angle_deg > 0 = nose up (valley, inside of a loop); < 0 = crest / wrap.
func pitch(angle_deg: float, radius: float) -> TrackBuilder:
	return _add(absf(deg_to_rad(angle_deg)) * radius, 0.0, angle_deg, 0.0, 0.0, 0.0, _bank)


## Rolls the road about its own centre line. angle_deg > 0 = roll right.
func twist(angle_deg: float, length: float) -> TrackBuilder:
	return _add(length, 0.0, 0.0, angle_deg, 0.0, 0.0, _bank)


## General segment: total yaw / pitch / twist spread evenly over `length`, plus a total
## sideways creep of shift_right / shift_up metres along the turtle's own right / up
## axes (a helix when combined with yaw or pitch).
func segment(length: float, yaw_deg: float = 0.0, pitch_deg: float = 0.0, twist_deg: float = 0.0,
		shift_right: float = 0.0, shift_up: float = 0.0) -> TrackBuilder:
	return _add(length, yaw_deg, pitch_deg, twist_deg, shift_right, shift_up, _bank)


## Full vertical loop (360 deg of pitch). The exit ends up shift_right metres to the
## right of the entry (negative = left) so the two do not collide.
func loop(radius: float, shift_right: float) -> TrackBuilder:
	return _add(TAU * radius, 0.0, 360.0, 0.0, shift_right, 0.0, _bank)


## Blends the road half-width to a new value over `blend` metres starting here.
func width(half_width: float, blend: float = 20.0) -> TrackBuilder:
	_width_changes.append({"u": _total, "delta": half_width - _cur_hw, "blend": maxf(blend, 0.01)})
	_cur_hw = half_width
	return self


## Rails on the left / right edge for everything laid from here on.
func walls(left: bool, right: bool) -> TrackBuilder:
	_wall_l = left
	_wall_r = right
	return self


## false = gap (no road) for everything laid from here until switched back on.
func surface(on: bool) -> TrackBuilder:
	_surface = on
	return self


## Names the section starting here. "start" becomes s = 0.
func mark(name: String) -> TrackBuilder:
	_marks[name] = _total
	return self


## Extra (not in the original contract): persistent overlay roll in degrees for all
## following segments, + = roll right. turn(..., bank_deg) overrides it for that turn.
func bank(roll_deg: float) -> TrackBuilder:
	_bank = deg_to_rad(roll_deg)
	return self


## Turtle length laid so far (metres).
func cursor() -> float:
	return _total


func _add(length: float, yaw_deg: float, pitch_deg: float, twist_deg: float,
		shift_right: float, shift_up: float, bank_rad: float) -> TrackBuilder:
	if length <= 1.0e-6:
		return self
	_segs.append({
		"u0": _total, "len": length,
		"yaw": deg_to_rad(yaw_deg) / length,
		"pitch": deg_to_rad(pitch_deg) / length,
		"twist": deg_to_rad(twist_deg) / length,
		"sr": shift_right / length, "su": shift_up / length,
		"bank": bank_rad, "wl": _wall_l, "wr": _wall_r, "sf": _surface,
	})
	_total += length
	return self


# ---------------------------------------------------------------------------
# build
# ---------------------------------------------------------------------------

## Samples the program into a TrackPath.
## close = true: joins the end back to the start with a smooth connector (position,
## direction and up all match; leftover twist is spread along the connector).
## close = false: open strip for tests (TrackPath.closed = false, s is clamped).
##
## build_report keys:
##   closed, raw_length, length, count, ds
##   closure_distance      distance from the end of the program to its start (m)
##   closure_offset        Vector3(right, up, forward): where the start lies seen from the end
##                         of the program, in the start frame (forward > 0 = start is ahead)
##   closure_angle_deg     angle between end heading and start heading
##   connector_length, connector_min_radius, twist_correction_deg
##   connector_s0, connector_s1   where the connector lies in final s
##   min_radius, min_radius_s     tightest centre-line radius and where
##   max_up_step_deg, max_up_step_s   fastest change of `up` per metre and where
##   ends_straight         false if rates are not zero at the program ends
##   gaps                  Array of {s0, s1}
func build(close: bool = true) -> TrackPath:
	var t := TrackPath.new()
	t.closed = close
	if _segs.is_empty() or _total < 4.0 * STEP:
		push_error("TrackBuilder.build: nothing to build")
		return t

	# --- A. raw piecewise-constant rates per step --------------------------------
	var n: int = maxi(8, int(ceil(_total / STEP)))
	var h: float = _total / n
	var yaw := PackedFloat64Array()
	var pit := PackedFloat64Array()
	var twi := PackedFloat64Array()
	var shr := PackedFloat64Array()
	var shu := PackedFloat64Array()
	var a_bank := PackedFloat64Array()
	var a_wl := PackedByteArray()
	var a_wr := PackedByteArray()
	var a_sf := PackedByteArray()
	yaw.resize(n)
	pit.resize(n)
	twi.resize(n)
	shr.resize(n)
	shu.resize(n)
	a_bank.resize(n)
	a_wl.resize(n)
	a_wr.resize(n)
	a_sf.resize(n)
	# rates: exact average over every step (so each segment's total angle and shift
	# survive discretisation exactly); bank and flags: value at the step midpoint
	for sg: Dictionary in _segs:
		var u0: float = sg["u0"]
		var u1: float = u0 + float(sg["len"])
		var r_yaw: float = sg["yaw"]
		var r_pit: float = sg["pitch"]
		var r_twi: float = sg["twist"]
		var r_shr: float = sg["sr"]
		var r_shu: float = sg["su"]
		var has_rate := r_yaw != 0.0 or r_pit != 0.0 or r_twi != 0.0 or r_shr != 0.0 or r_shu != 0.0
		var seg_bank: float = sg["bank"]
		var seg_wl: int = 1 if sg["wl"] else 0
		var seg_wr: int = 1 if sg["wr"] else 0
		var seg_sf: int = 1 if sg["sf"] else 0
		var k0: int = clampi(int(floor(u0 / h)), 0, n - 1)
		var k1: int = clampi(int(ceil(u1 / h)), k0 + 1, n)
		for k in range(k0, k1):
			var lo := k * h
			var hi := lo + h
			var mid := lo + 0.5 * h
			if mid >= u0 and mid < u1:
				a_bank[k] = seg_bank
				a_wl[k] = seg_wl
				a_wr[k] = seg_wr
				a_sf[k] = seg_sf
			if has_rate:
				var frac := (minf(hi, u1) - maxf(lo, u0)) / h
				if frac > 0.0:
					yaw[k] += r_yaw * frac
					pit[k] += r_pit * frac
					twi[k] += r_twi * frac
					shr[k] += r_shr * frac
					shu[k] += r_shu * frac
	# the very last step can miss its midpoint through rounding: copy its neighbour's flags
	var last_sg: Dictionary = _segs[_segs.size() - 1]
	a_bank[n - 1] = last_sg["bank"]
	a_wl[n - 1] = 1 if last_sg["wl"] else 0
	a_wr[n - 1] = 1 if last_sg["wr"] else 0
	a_sf[n - 1] = 1 if last_sg["sf"] else 0

	# --- B. smooth the rates (two box passes = triangular kernel, C1 rates) -------
	var half: int = int(round(smoothing * 0.25 / h))
	yaw = _smooth2(yaw, half, 0)
	pit = _smooth2(pit, half, 0)
	twi = _smooth2(twi, half, 0)
	shr = _smooth2(shr, half, 0)
	shu = _smooth2(shu, half, 0)
	var end_rate := 0.0
	for arr: PackedFloat64Array in [yaw, pit, twi, shr, shu]:
		end_rate = maxf(end_rate, maxf(absf(arr[0]), absf(arr[n - 1])))
	var ends_straight := end_rate < 1.0e-7

	# --- C. integrate the turtle ----------------------------------------------------
	var p := _start.origin
	var f := (-_start.basis.z).normalized()
	var u_vec := _start.basis.y
	u_vec = (u_vec - f * u_vec.dot(f)).normalized()
	var r := f.cross(u_vec)
	var node_p := PackedVector3Array()
	var node_u := PackedVector3Array()
	node_p.resize(n + 1)
	node_u.resize(n + 1)
	var start_f := f
	var start_u := u_vec
	for k in n:
		node_p[k] = p
		node_u[k] = u_vec
		var om := (u_vec * yaw[k] + r * pit[k] + f * twi[k]) * h
		var ang := om.length()
		if ang > 1.0e-12:
			var axis := om / ang
			f = f.rotated(axis, ang * 0.5)
			u_vec = u_vec.rotated(axis, ang * 0.5)
			r = f.cross(u_vec)
			p += (f + r * shr[k] + u_vec * shu[k]) * h
			f = f.rotated(axis, ang * 0.5)
			u_vec = u_vec.rotated(axis, ang * 0.5)
		else:
			p += (f + r * shr[k] + u_vec * shu[k]) * h
		f = f.normalized()
		u_vec = (u_vec - f * u_vec.dot(f)).normalized()
		r = f.cross(u_vec)
	node_p[n] = p
	node_u[n] = u_vec
	var end_f := f
	var end_u := u_vec

	# --- D. closing connector ---------------------------------------------------------
	var report: Dictionary = {
		"closed": close, "raw_length": _total, "ends_straight": ends_straight,
		"closure_distance": 0.0, "closure_angle_deg": 0.0,
		"connector_length": 0.0, "connector_min_radius": INF, "twist_correction_deg": 0.0,
	}
	# raw closed polyline: nodes 0..m-1, intervals 0..ni-1 (interval k: node k -> k+1)
	var raw_p := PackedVector3Array()
	var raw_up := PackedVector3Array()
	var raw_u := PackedFloat64Array()      # turtle coordinate of every node (+ one past the end)
	var iv_bank := a_bank
	var iv_wl := a_wl
	var iv_wr := a_wr
	var iv_sf := a_sf
	var conn_len := 0.0
	if close:
		var p_end := node_p[n]
		var p_start := node_p[0]
		var dist := p_end.distance_to(p_start)
		report["closure_distance"] = dist
		var gap_vec := p_start - p_end
		report["closure_offset"] = Vector3(gap_vec.dot(start_f.cross(start_u)), gap_vec.dot(start_u), gap_vec.dot(start_f))
		report["closure_angle_deg"] = rad_to_deg(end_f.angle_to(start_f))
		if dist < CLOSED_EPS:
			# the program already closes. Spread the last few millimetres of position
			# error and any leftover roll evenly along the whole lap, then drop the
			# duplicate last node.
			var err := p_end - p_start
			var end_u_flat := (end_u - start_f * end_u.dot(start_f)).normalized()
			var tw0 := _signed_angle(end_u_flat, start_u, start_f)
			report["twist_correction_deg"] = rad_to_deg(tw0)
			raw_p = node_p.slice(0, n)
			raw_up = node_u.slice(0, n)
			for k in n:
				var a := float(k) / n
				raw_p[k] -= err * a
				if absf(tw0) > 1.0e-7 and k > 0:
					var axis := (node_p[k + 1] - node_p[k - 1]).normalized()
					raw_up[k] = raw_up[k].rotated(axis, tw0 * a)
			for k in n + 1:
				raw_u.append(k * h)
		else:
			var best: Dictionary = _best_connector(p_end, end_f, p_start, start_f, dist)
			var va: Vector3 = best["va"]
			var vb: Vector3 = best["vb"]
			conn_len = best["length"]
			report["connector_min_radius"] = best["min_radius"]
			var nc: int = maxi(8, int(ceil(conn_len / STEP)))
			var c_p := PackedVector3Array()
			var c_f := PackedVector3Array()
			c_p.resize(nc + 1)
			c_f.resize(nc + 1)
			var c_arc := PackedFloat64Array()
			c_arc.resize(nc + 1)
			for j in nc + 1:
				var tt := float(j) / nc
				c_p[j] = _q(p_end, va, p_start, vb, tt)
				var dv := _qd(p_end, va, p_start, vb, tt)
				c_f[j] = dv.normalized() if dv.length_squared() > 1.0e-12 else end_f
				c_arc[j] = 0.0 if j == 0 else c_arc[j - 1] + c_p[j].distance_to(c_p[j - 1])
			c_f[0] = end_f
			c_f[nc] = start_f
			conn_len = c_arc[nc]
			report["connector_length"] = conn_len
			# transport up along the connector, then spread the leftover twist
			var c_u := PackedVector3Array()
			c_u.resize(nc + 1)
			c_u[0] = end_u
			for j in range(1, nc + 1):
				var uj := c_u[j - 1]
				uj = uj - c_f[j] * uj.dot(c_f[j])
				c_u[j] = uj.normalized()
			var tw := _signed_angle(c_u[nc], start_u, start_f)
			report["twist_correction_deg"] = rad_to_deg(tw)
			raw_p = node_p.duplicate()
			raw_up = node_u.duplicate()
			for k in n + 1:
				raw_u.append(k * h)
			var last_wl := a_wl[n - 1]
			var last_wr := a_wr[n - 1]
			for j in range(1, nc):
				var a := c_arc[j] / conn_len
				var wgt := a * a * a * (a * (a * 6.0 - 15.0) + 10.0)
				raw_p.append(c_p[j])
				raw_up.append(c_u[j].rotated(c_f[j], tw * wgt))
				raw_u.append(_total + c_arc[j])
			raw_u.append(_total + conn_len)
			iv_bank = a_bank.duplicate()
			iv_wl = a_wl.duplicate()
			iv_wr = a_wr.duplicate()
			iv_sf = a_sf.duplicate()
			for j in nc:
				iv_bank.append(0.0)
				iv_wl.append(last_wl)
				iv_wr.append(last_wr)
				iv_sf.append(1)
	else:
		raw_p = node_p
		raw_up = node_u
		for k in n + 1:
			raw_u.append(k * h)

	var m: int = raw_p.size()
	var ni: int = m if close else m - 1

	# --- E. bank overlay, fine tangents, cumulative length ------------------------
	var bank_half: int = int(round(bank_smoothing * 0.25 / h))
	iv_bank = _smooth2(iv_bank, mini(bank_half, maxi(0, int((ni - 1) * 0.25))), 1 if close else 2)
	var cum := PackedFloat64Array()
	cum.resize(ni + 1)
	cum[0] = 0.0
	for k in ni:
		cum[k + 1] = cum[k] + raw_p[k].distance_to(raw_p[(k + 1) % m])
	var total: float = cum[ni]
	var tang := PackedVector3Array()
	tang.resize(m)
	for k in m:
		var ka := k - 1
		var kb := k + 1
		if close:
			ka = (k - 1 + m) % m
			kb = (k + 1) % m
		else:
			ka = maxi(ka, 0)
			kb = mini(kb, m - 1)
		tang[k] = (raw_p[kb] - raw_p[ka]).normalized()

	# --- F. uniform arc-length resample, origin at the "start" mark ---------------
	var cnt: int
	var ds: float
	if close:
		cnt = maxi(8, int(round(total / _ds)))
		ds = total / cnt
	else:
		cnt = maxi(8, int(round(total / _ds)) + 1)
		ds = total / (cnt - 1)
	var origin := 0.0
	if close and _marks.has("start"):
		origin = _arc_of_u(float(_marks["start"]), h, n, cum)

	t.ds = ds
	t.count = cnt
	t.length = total
	t.pos.resize(cnt)
	t.fwd.resize(cnt)
	t.up.resize(cnt)
	t.right.resize(cnt)
	t.half_width.resize(cnt)
	t.surface.resize(cnt)
	t.wall_l.resize(cnt)
	t.wall_r.resize(cnt)
	t.curv_yaw.resize(cnt)
	t.curv_pitch.resize(cnt)
	t.curv_twist.resize(cnt)

	var closing_delta := 0.0
	if close:
		closing_delta = _hw0 - _cur_hw
	for i in cnt:
		var target := origin + i * ds
		if close:
			target = fposmod(target, total)
		else:
			target = minf(target, total)
		var k: int = clampi(cum.bsearch(target, false) - 1, 0, ni - 1)
		var k1: int = (k + 1) % m
		var seg_len: float = cum[k + 1] - cum[k]
		var tt: float = clampf((target - cum[k]) / maxf(seg_len, 1.0e-9), 0.0, 1.0)
		var t2 := tt * tt
		var t3 := t2 * tt
		t.pos[i] = raw_p[k] * (2.0 * t3 - 3.0 * t2 + 1.0) + tang[k] * ((t3 - 2.0 * t2 + tt) * seg_len) \
				+ raw_p[k1] * (-2.0 * t3 + 3.0 * t2) + tang[k1] * ((t3 - t2) * seg_len)
		var fi := tang[k].lerp(tang[k1], tt).normalized()
		var ui := raw_up[k].lerp(raw_up[k1], tt)
		ui = (ui - fi * ui.dot(fi)).normalized()
		# bank: interval values live at interval midpoints
		var kb0: int
		var kb1: int
		var tb: float
		if tt < 0.5:
			kb0 = k - 1
			kb1 = k
			tb = tt + 0.5
		else:
			kb0 = k
			kb1 = k + 1
			tb = tt - 0.5
		if close:
			kb0 = (kb0 + ni) % ni
			kb1 = kb1 % ni
		else:
			kb0 = clampi(kb0, 0, ni - 1)
			kb1 = clampi(kb1, 0, ni - 1)
		var roll: float = lerpf(iv_bank[kb0], iv_bank[kb1], tb)
		if absf(roll) > 1.0e-9:
			ui = ui.rotated(fi, roll)
		t.fwd[i] = fi
		t.up[i] = ui
		t.right[i] = fi.cross(ui)
		var uu: float = lerpf(raw_u[k], raw_u[k + 1], tt)
		t.half_width[i] = _width_at(uu, closing_delta, conn_len)
		# flags describe the interval [i*ds, (i+1)*ds): sample them at its midpoint
		var mid := origin + (i + 0.5) * ds
		if close:
			mid = fposmod(mid, total)
		else:
			mid = minf(mid, total)
		var km: int = clampi(cum.bsearch(mid, false) - 1, 0, ni - 1)
		# no road, no rail: wall flags are cleared inside gaps
		t.surface[i] = iv_sf[km]
		t.wall_l[i] = iv_wl[km] if iv_sf[km] != 0 else 0
		t.wall_r[i] = iv_wr[km] if iv_sf[km] != 0 else 0

	# --- G. derived arrays --------------------------------------------------------
	var worst_k := 0.0
	var worst_k_i := 0
	var worst_up := 0.0
	var worst_up_i := 0
	for i in cnt:
		var ia := i - 1
		var ib := i + 1
		var span := 2.0 * ds
		if close:
			ia = (i - 1 + cnt) % cnt
			ib = (i + 1) % cnt
		else:
			if ia < 0:
				ia = 0
				span = ds
			if ib > cnt - 1:
				ib = cnt - 1
				span = ds
		var df := (t.fwd[ib] - t.fwd[ia]) / span
		var du := (t.up[ib] - t.up[ia]) / span
		t.curv_yaw[i] = -df.dot(t.right[i])
		t.curv_pitch[i] = df.dot(t.up[i])
		t.curv_twist[i] = du.dot(t.right[i])
		var kk := df.length()
		if kk > worst_k:
			worst_k = kk
			worst_k_i = i
		if i < cnt - 1 or close:
			var up_step := rad_to_deg(t.up[i].angle_to(t.up[(i + 1) % cnt])) / ds
			if up_step > worst_up:
				worst_up = up_step
				worst_up_i = i

	# --- H. marks, report -----------------------------------------------------------
	for nm: String in _marks:
		var arc := _arc_of_u(float(_marks[nm]), h, n, cum)
		var ms := arc - origin
		if close:
			ms = fposmod(ms, total)
			if total - ms < 1.0e-6:
				ms = 0.0
		t.marks[nm] = ms
	report["length"] = total
	report["count"] = cnt
	report["ds"] = ds
	report["min_radius"] = 1.0 / maxf(worst_k, 1.0e-9)
	report["min_radius_s"] = worst_k_i * ds
	report["max_up_step_deg"] = worst_up
	report["max_up_step_s"] = worst_up_i * ds
	if close:
		var c0 := fposmod(_arc_of_u(_total, h, n, cum) - origin, total)
		report["connector_s0"] = c0
		report["connector_s1"] = fposmod(c0 + conn_len, total)
	t.build_report = report
	t.finalize()
	report["gaps"] = t.gaps()
	return t


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _width_at(u: float, closing_delta: float, conn_len: float) -> float:
	var w := _hw0
	for ch: Dictionary in _width_changes:
		var x := clampf((u - float(ch["u"])) / float(ch["blend"]), 0.0, 1.0)
		w += float(ch["delta"]) * x * x * (3.0 - 2.0 * x)
	if closing_delta != 0.0:
		# blend back to the starting width along the connector
		var x := clampf((u - _total) / maxf(conn_len, 1.0e-6), 0.0, 1.0)
		w += closing_delta * x * x * (3.0 - 2.0 * x)
	return w


# arc length (along the raw polyline) of turtle coordinate u (authored part only)
static func _arc_of_u(u: float, h: float, n: int, cum: PackedFloat64Array) -> float:
	var q := clampf(u / h, 0.0, float(n))
	var k := mini(int(floor(q)), n - 1)
	var top := mini(k + 1, cum.size() - 1)
	return lerpf(cum[k], cum[top], q - k)


# angle that rotates `a` onto `b` about `axis` (right-hand rule)
static func _signed_angle(a: Vector3, b: Vector3, axis: Vector3) -> float:
	return atan2(axis.dot(a.cross(b)), a.dot(b))


# one box pass of width 2*half+1. mode 0: zero outside, 1: circular, 2: clamp to edges
static func _smooth(a: PackedFloat64Array, half: int, mode: int) -> PackedFloat64Array:
	var n := a.size()
	if half <= 0 or n == 0:
		return a
	var pre := PackedFloat64Array()
	pre.resize(n + 1)
	var acc := 0.0
	for i in n:
		pre[i] = acc
		acc += a[i]
	pre[n] = acc
	var out := PackedFloat64Array()
	out.resize(n)
	var w := float(2 * half + 1)
	var first := a[0]
	var last := a[n - 1]
	for i in n:
		var lo := i - half
		var hi := i + half + 1
		var sum := pre[mini(hi, n)] - pre[maxi(lo, 0)]
		if mode == 1:
			if lo < 0:
				sum += pre[n] - pre[maxi(n + lo, 0)]
			if hi > n:
				sum += pre[mini(hi - n, n)]
		elif mode == 2:
			if lo < 0:
				sum += first * float(-lo)
			if hi > n:
				sum += last * float(hi - n)
		out[i] = sum / w
	return out


static func _smooth2(a: PackedFloat64Array, half: int, mode: int) -> PackedFloat64Array:
	return _smooth(_smooth(a, half, mode), half, mode)


# quintic Hermite with zero second derivative at both ends (curvature-free joins)
static func _q(p0: Vector3, v0: Vector3, p1: Vector3, v1: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	var t4 := t3 * t
	var t5 := t4 * t
	return p0 * (1.0 - 10.0 * t3 + 15.0 * t4 - 6.0 * t5) + v0 * (t - 6.0 * t3 + 8.0 * t4 - 3.0 * t5) \
			+ p1 * (10.0 * t3 - 15.0 * t4 + 6.0 * t5) + v1 * (-4.0 * t3 + 7.0 * t4 - 3.0 * t5)


static func _qd(p0: Vector3, v0: Vector3, p1: Vector3, v1: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	var t4 := t3 * t
	return p0 * (-30.0 * t2 + 60.0 * t3 - 30.0 * t4) + v0 * (1.0 - 18.0 * t2 + 32.0 * t3 - 15.0 * t4) \
			+ p1 * (30.0 * t2 - 60.0 * t3 + 30.0 * t4) + v1 * (-12.0 * t2 + 28.0 * t3 - 15.0 * t4)


static func _qdd(p0: Vector3, v0: Vector3, p1: Vector3, v1: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return p0 * (-60.0 * t + 180.0 * t2 - 120.0 * t3) + v0 * (-36.0 * t + 96.0 * t2 - 60.0 * t3) \
			+ p1 * (60.0 * t - 180.0 * t2 + 120.0 * t3) + v1 * (-24.0 * t + 84.0 * t2 - 60.0 * t3)


# tries a range of end-tangent magnitudes and keeps the gentlest curve
static func _best_connector(pa: Vector3, fa: Vector3, pb: Vector3, fb: Vector3, dist: float) -> Dictionary:
	const CANDS: Array[float] = [0.35, 0.5, 0.7, 0.9, 1.1, 1.35, 1.7, 2.1, 2.6]
	const RADIUS_CAP := 150.0
	const SAMPLES := 48
	var best: Dictionary = {}
	var best_score := -1.0
	var best_len := INF
	for ma: float in CANDS:
		for mb: float in CANDS:
			var va := fa * (dist * ma)
			var vb := fb * (dist * mb)
			var min_r := INF
			var length := 0.0
			var prev := pa
			var prev_dir := fa
			for j in range(1, SAMPLES + 1):
				var tt := float(j) / SAMPLES
				var d1 := _qd(pa, va, pb, vb, tt)
				var d2 := _qdd(pa, va, pb, vb, tt)
				var sp := d1.length()
				var cr := d1.cross(d2).length()
				var pt := _q(pa, va, pb, vb, tt)
				var chord := pt.distance_to(prev)
				if sp < 1.0e-6:
					min_r = 0.0
				else:
					if cr > 1.0e-9:
						min_r = minf(min_r, sp * sp * sp / cr)
					# also catch cusps and reversals that the analytic curvature misses
					var dir := d1 / sp
					var bend := prev_dir.angle_to(dir)
					if prev_dir.dot(dir) <= 0.0:
						min_r = 0.0
					elif bend > 1.0e-5:
						min_r = minf(min_r, chord / bend)
					prev_dir = dir
				length += chord
				prev = pt
			var score := minf(min_r, RADIUS_CAP)
			if score > best_score + 0.01 or (absf(score - best_score) <= 0.01 and length < best_len):
				best_score = score
				best_len = length
				best = {"va": va, "vb": vb, "length": length, "min_radius": min_r}
	return best
