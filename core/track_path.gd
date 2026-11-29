class_name TrackPath
extends RefCounted
## Immutable, uniformly sampled track centre line with a full frame at every sample.
##
## Conventions (DESIGN.md section 3):
##   frame at s  : fwd (direction of travel), up (surface normal), right = fwd.cross(up)
##   track coords: (s, x, h) -> world = pos + right * x + up * h      (+x = right)
##   s = 0 is the start/finish line, s grows in race direction, s in [0, length)
##
## Per-sample arrays hold values AT sample i (s = i * ds). The three flag arrays
## (surface, wall_l, wall_r) describe the INTERVAL [i * ds, (i + 1) * ds): "the road
## quad between sample i and i + 1 exists / has a rail". has_surface() and has_wall()
## use the same rule, so a mesh built per interval agrees exactly with the queries.
##
## A wall byte is WALL_NONE, WALL_RAIL or WALL_SOFT. TrackBuilder only writes the first
## two; WALL_SOFT is written by TrackFork.link() where the other branch of a fork lies
## beyond the edge (DESIGN.md section 12).
##
## Instances are produced by TrackBuilder.build(); treat every field as read-only.

const PROJECT_MAX_ITER := 16
const PROJECT_MAX_STEP := 6.0      ## metres per iteration; keeps the search local
const PROJECT_EPS := 1.0e-4        ## convergence threshold on the along-track error (m)

# validate() thresholds
const MAX_UP_STEP_DEG := 6.0       ## largest allowed change of `up` per metre
const MIN_RADIUS := 10.0           ## smallest allowed centre-line radius
const MAX_WIDTH_STEP := 1.0        ## largest allowed half-width change per metre
const MIN_HALF_WIDTH := 1.5
const MIN_CONNECTOR_RADIUS := 25.0
const MAX_CONNECTOR_LENGTH := 400.0

# A rail that begins after an edge without one (an open stretch, or a gap) does not
# start on the road edge: it starts RAIL_FLARE_OUT metres outside it and swings in
# over RAIL_FLARE_LENGTH metres, like the flared end of a crash barrier. A kart on the
# outer metre of the road is steered in by it instead of meeting the rail end head on.
const RAIL_FLARE_LENGTH := 12.0
const RAIL_FLARE_OUT := 1.45       ## kart radius + the overhang an open edge allows (KartTuning)

# Values of a wall byte (wall_l / wall_r). "Is this edge a fall?" is == WALL_NONE,
# "is there a rail?" is == WALL_RAIL; a soft edge is neither.
const WALL_NONE := 0               ## open edge: nothing there, a kart that slides off falls
const WALL_RAIL := 1               ## solid rail
const WALL_SOFT := 2               ## no rail and no drop: the other branch of a fork continues beyond this edge

var ds: float = 1.0                ## sample spacing (about 1.0 m, exactly length / count when closed)
var count: int = 0                 ## samples; closed: index count wraps to 0
var length: float = 0.0
var closed: bool = true            ## false only for TrackBuilder.build(false) test strips
var pos: PackedVector3Array        ## centre line
var fwd: PackedVector3Array        ## unit
var up: PackedVector3Array         ## unit
var right: PackedVector3Array      ## unit, = fwd.cross(up)
var half_width: PackedFloat32Array
var surface: PackedByteArray       ## 1 = road, 0 = gap (no road: jump); per interval
var wall_l: PackedByteArray        ## WALL_* of the left edge (1 = solid rail); per interval
var wall_r: PackedByteArray
var curv_yaw: PackedFloat32Array   ## 1/m, + = bends left (about `up`)
var curv_pitch: PackedFloat32Array ## 1/m, + = concave (valley / inside loop)
var curv_twist: PackedFloat32Array ## rad/m, + = road rolls right (clockwise seen from behind)
var marks: Dictionary = {}         ## String -> s
var build_report: Dictionary = {}  ## see TrackBuilder.build()
var forks: Array = []              ## TrackFork, in lap order. Only on a main lap; empty on every other track

# sorted marks cache (filled by finalize())
var _mark_names: PackedStringArray = PackedStringArray()
var _mark_s: PackedFloat32Array = PackedFloat32Array()

# rail flares, per sample: metres the rail stands outside the road edge (built on first use)
var _flare_l: PackedFloat32Array = PackedFloat32Array()
var _flare_r: PackedFloat32Array = PackedFloat32Array()

# scratch written by _locate() / _frame(); never read across calls by callers
var _i0: int = 0
var _i1: int = 0
var _t: float = 0.0
var _fp: Vector3 = Vector3.ZERO
var _ff: Vector3 = Vector3.FORWARD
var _fu: Vector3 = Vector3.UP
var _fr: Vector3 = Vector3.RIGHT


## Called once by TrackBuilder after the arrays are filled.
func finalize() -> void:
	var names: Array = marks.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		var sa: float = marks[a]
		var sb: float = marks[b]
		return sa < sb if sa != sb else a < b)
	_mark_names = PackedStringArray()
	_mark_s = PackedFloat32Array()
	for nm: String in names:
		_mark_names.append(nm)
		var ms: float = marks[nm]
		_mark_s.append(ms)
	_flare_l = PackedFloat32Array()
	_flare_r = PackedFloat32Array()


# ---------------------------------------------------------------------------
# arc-length helpers
# ---------------------------------------------------------------------------

## Closed: wraps into [0, length). Open: clamps into [0, length].
func wrap_s(s: float) -> float:
	if not closed:
		return clampf(s, 0.0, length)
	var w := fposmod(s, length)
	return w if w < length else 0.0


## Signed shortest a - b, in (-length/2, length/2].
func s_diff(a: float, b: float) -> float:
	var d := a - b
	if not closed:
		return d
	d = fposmod(d, length)
	if d > length * 0.5:
		d -= length
	return d


## Index of the sample interval that contains s (the i with i*ds <= s < (i+1)*ds).
func index_at(s: float) -> int:
	_locate(s)
	return _i0


func _locate(s: float) -> void:
	var q := s / ds
	var fl := floorf(q)
	var i := int(fl)
	_t = q - fl
	if closed:
		i %= count
		if i < 0:
			i += count
		_i0 = i
		_i1 = i + 1
		if _i1 >= count:
			_i1 = 0
	else:
		if i < 0:
			i = 0
			_t = 0.0
		elif i >= count - 1:
			i = count - 2
			_t = 1.0
		_i0 = i
		_i1 = i + 1


func _hermite_pos() -> Vector3:
	var t := _t
	var t2 := t * t
	var t3 := t2 * t
	return pos[_i0] * (2.0 * t3 - 3.0 * t2 + 1.0) \
			+ fwd[_i0] * ((t3 - 2.0 * t2 + t) * ds) \
			+ pos[_i1] * (-2.0 * t3 + 3.0 * t2) \
			+ fwd[_i1] * ((t3 - t2) * ds)


# Fills _fp, _ff, _fu, _fr with the interpolated orthonormal frame at s.
func _frame(s: float) -> void:
	_locate(s)
	_fp = _hermite_pos()
	_ff = fwd[_i0].lerp(fwd[_i1], _t).normalized()
	var u := up[_i0].lerp(up[_i1], _t)
	_fu = (u - _ff * u.dot(_ff)).normalized()
	_fr = _ff.cross(_fu)


# ---------------------------------------------------------------------------
# sampling
# ---------------------------------------------------------------------------

## Interpolated orthonormal frame: Basis(right, up, -fwd), origin on the centre line.
func frame_at(s: float) -> Transform3D:
	_frame(s)
	return Transform3D(Basis(_fr, _fu, -_ff), _fp)


func pos_at(s: float) -> Vector3:
	_locate(s)
	return _hermite_pos()


func fwd_at(s: float) -> Vector3:
	_locate(s)
	return fwd[_i0].lerp(fwd[_i1], _t).normalized()


func up_at(s: float) -> Vector3:
	_frame(s)
	return _fu


func right_at(s: float) -> Vector3:
	_frame(s)
	return _fr


func half_width_at(s: float) -> float:
	_locate(s)
	return lerpf(half_width[_i0], half_width[_i1], _t)


func has_surface(s: float) -> bool:
	_locate(s)
	return surface[_i0] != 0


## True where the edge has a solid rail. side: -1 = left edge, +1 = right edge.
func has_wall(s: float, side: int) -> bool:
	_locate(s)
	return (wall_l[_i0] if side < 0 else wall_r[_i0]) == WALL_RAIL


## True where the edge is soft: no rail and no drop, the other branch of a fork is
## beyond it (the overlap zones of a fork, see TrackFork).
func is_soft(s: float, side: int) -> bool:
	_locate(s)
	return (wall_l[_i0] if side < 0 else wall_r[_i0]) == WALL_SOFT


## The wall byte (WALL_NONE / WALL_RAIL / WALL_SOFT) of the interval s lies in.
func edge_at(s: float, side: int) -> int:
	_locate(s)
	return wall_l[_i0] if side < 0 else wall_r[_i0]


## Metres the rail on `side` stands outside the road edge at s: 0 along a rail (and
## where there is none), RAIL_FLARE_OUT at the first metre of a rail that begins after
## an open edge or a gap, falling to 0 over RAIL_FLARE_LENGTH (see the constants). A
## rail that begins after a soft edge (the gore of a fork, the end of its merge) has
## no flare. The rail is at |x| = half_width_at(s) + rail_out_at(s, side).
func rail_out_at(s: float, side: int) -> float:
	_locate(s)
	if (wall_l[_i0] if side < 0 else wall_r[_i0]) != WALL_RAIL:
		return 0.0
	if _flare_l.size() != count:
		_build_flares()
	var arr := _flare_l if side < 0 else _flare_r
	return lerpf(arr[_i0], arr[_i1], _t)


## The same at sample i (the post between interval i - 1 and interval i), for meshes
## built per interval: a railed interval i runs from rail_out(i) to rail_out(i + 1).
func rail_out(i: int, side: int) -> float:
	if _flare_l.size() != count:
		_build_flares()
	return (_flare_l if side < 0 else _flare_r)[posmod(i, count)]


func _build_flares() -> void:
	_flare_l.resize(count)
	_flare_r.resize(count)
	_flare_l.fill(0.0)
	_flare_r.fill(0.0)
	var reach := int(ceil(RAIL_FLARE_LENGTH / ds))
	for side in 2:
		var flags := wall_l if side == 0 else wall_r
		var out := _flare_l if side == 0 else _flare_r
		for i in count:
			if flags[i] != WALL_RAIL:
				continue
			# a rail starts with a flare at interval i when the edge before it is open (an
			# open strip simply begins with its rails: no flare at its first sample). After
			# a soft edge there is road beyond the rail's end, not a drop: no flare
			if i == 0 and not closed:
				continue
			if flags[(i - 1 + count) % count] != WALL_NONE:
				continue
			for k in reach + 1:
				var j := i + k
				if j >= count:
					if not closed:
						break
					j -= count
				if flags[j] == 0 and k > 0:
					# the rail has already stopped: its last post keeps the flare it had
					var d_end := k * ds
					if d_end < RAIL_FLARE_LENGTH:
						out[j] = maxf(out[j], RAIL_FLARE_OUT * (1.0 - d_end / RAIL_FLARE_LENGTH))
					break
				var d := k * ds
				if d >= RAIL_FLARE_LENGTH:
					break
				out[j] = maxf(out[j], RAIL_FLARE_OUT * (1.0 - d / RAIL_FLARE_LENGTH))


func curv_yaw_at(s: float) -> float:
	_locate(s)
	return lerpf(curv_yaw[_i0], curv_yaw[_i1], _t)


func curv_pitch_at(s: float) -> float:
	_locate(s)
	return lerpf(curv_pitch[_i0], curv_pitch[_i1], _t)


func curv_twist_at(s: float) -> float:
	_locate(s)
	return lerpf(curv_twist[_i0], curv_twist[_i1], _t)


func to_world(s: float, x: float, h: float) -> Vector3:
	_frame(s)
	return _fp + _fr * x + _fu * h


# ---------------------------------------------------------------------------
# projection
# ---------------------------------------------------------------------------

## World point -> Vector3(s, x, h). Local Newton search that starts at s_hint and never
## moves more than PROJECT_MAX_STEP per iteration, so it stays on the piece of track the
## hint is on even where other parts of the track pass close by. Exact inverse of
## to_world() (same interpolated frame).
func project(p: Vector3, s_hint: float) -> Vector3:
	var s := s_hint
	var d := Vector3.ZERO
	var done := false
	for _it in PROJECT_MAX_ITER:
		_frame(s)
		d = p - _fp
		var g := d.dot(_ff)
		if absf(g) < PROJECT_EPS:
			done = true
			break
		# d/ds of the along-track error is -(1 - kp*h + ky*x): curvature-aware step
		var ky := lerpf(curv_yaw[_i0], curv_yaw[_i1], _t)
		var kp := lerpf(curv_pitch[_i0], curv_pitch[_i1], _t)
		var denom := clampf(1.0 - kp * d.dot(_fu) + ky * d.dot(_fr), 0.4, 2.5)
		var s_new := s + clampf(g / denom, -PROJECT_MAX_STEP, PROJECT_MAX_STEP)
		if not closed:
			s_new = clampf(s_new, 0.0, length)
			if s_new == s:
				done = true
				break
		s = s_new
	if not done:
		_frame(s)
		d = p - _fp
	return Vector3(wrap_s(s), d.dot(_fr), d.dot(_fu))


## Brute force: nearest sample, then project(). For initial placement only: where
## track parts are stacked it simply picks the nearest centre line.
func project_global(p: Vector3) -> Vector3:
	var best := 0
	var best_d := INF
	for i in count:
		var d2 := p.distance_squared_to(pos[i])
		if d2 < best_d:
			best_d = d2
			best = i
	return project(p, best * ds)


# ---------------------------------------------------------------------------
# sections
# ---------------------------------------------------------------------------

## Name of the last mark at or before s ("" if the track has no marks).
func section_of(s: float) -> String:
	var n := _mark_names.size()
	if n == 0:
		return ""
	var w := wrap_s(s)
	var found := -1
	for i in n:
		if _mark_s[i] <= w + 1.0e-4:
			found = i
		else:
			break
	if found < 0:
		return _mark_names[n - 1] if closed else ""
	return _mark_names[found]


## Marks sorted by s: Array of {name, s}.
func sorted_marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in _mark_names.size():
		out.append({"name": _mark_names[i], "s": _mark_s[i]})
	return out


## Gaps as Array of {s0, s1}: road is missing for s0 <= s < s1 (s1 may exceed length
## when a gap straddles the start line; wrap it).
func gaps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if count == 0:
		return out
	var first_road := -1
	for i in count:
		if surface[i] != 0:
			first_road = i
			break
	if first_road < 0:
		return out
	var i := 0
	while i < count:
		var j := (first_road + i) % count
		if surface[j] != 0:
			i += 1
			continue
		var run := 0
		while run < count and surface[(j + run) % count] == 0:
			run += 1
		out.append({"s0": j * ds, "s1": (j + run) * ds})
		i += run
	return out


# ---------------------------------------------------------------------------
# checks
# ---------------------------------------------------------------------------

## Human-readable problems; empty = ok.
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	if count < 8:
		out.append("track has only %d samples" % count)
		return out
	for arr_size: int in [pos.size(), fwd.size(), up.size(), right.size(), half_width.size(),
			surface.size(), wall_l.size(), wall_r.size(), curv_yaw.size(), curv_pitch.size(),
			curv_twist.size()]:
		if arr_size != count:
			out.append("array sizes do not match count (%d)" % count)
			return out

	var bad_frame := _Issue.new("frame not orthonormal")
	var bad_up := _Issue.new("up vector turns too fast (twist/bank/pitch, limit %.1f deg/m)" % MAX_UP_STEP_DEG)
	var bad_turn := _Issue.new("centre line bends tighter than %.0f m radius" % MIN_RADIUS)
	var bad_space := _Issue.new("sample spacing is not uniform")
	var bad_width := _Issue.new("half-width jumps (limit %.1f m per m)" % MAX_WIDTH_STEP)
	var thin := _Issue.new("half-width below %.1f m" % MIN_HALF_WIDTH)
	var bad_num := _Issue.new("non-finite value")

	var max_up := deg_to_rad(MAX_UP_STEP_DEG) * ds
	var max_fwd := ds / MIN_RADIUS
	var last := count if closed else count - 1
	for i in count:
		var s := i * ds
		var f := fwd[i]
		var u := up[i]
		var r := right[i]
		if not (pos[i].is_finite() and f.is_finite() and u.is_finite() and r.is_finite()):
			bad_num.add(s, 0.0)
			continue
		var err := maxf(maxf(absf(f.length() - 1.0), absf(u.length() - 1.0)),
				maxf(absf(f.dot(u)), (r - f.cross(u)).length()))
		if err > 1.0e-3:
			bad_frame.add(s, err)
		if half_width[i] < MIN_HALF_WIDTH:
			thin.add(s, half_width[i])
		if i >= last:
			continue
		var j := (i + 1) % count
		var a_up := u.angle_to(up[j])
		if a_up > max_up:
			bad_up.add(s, rad_to_deg(a_up) / ds)
		var a_f := f.angle_to(fwd[j])
		if a_f > max_fwd:
			bad_turn.add(s, ds / maxf(a_f, 1.0e-9))
		var gap := pos[i].distance_to(pos[j])
		if absf(gap - ds) > 0.02 * ds:
			bad_space.add(s, gap)
		var dw := absf(half_width[j] - half_width[i]) / ds
		if dw > MAX_WIDTH_STEP:
			bad_width.add(s, dw)
	for issue: _Issue in [bad_num, bad_frame, bad_up, bad_turn, bad_space, bad_width, thin]:
		if issue.n > 0:
			out.append(issue.text())

	if closed and not build_report.is_empty():
		var c_len: float = build_report.get("connector_length", 0.0)
		var c_rad: float = build_report.get("connector_min_radius", INF)
		var c_tw: float = build_report.get("twist_correction_deg", 0.0)
		if c_len > 0.5 and c_rad < MIN_CONNECTOR_RADIUS:
			out.append("closing connector is too tight: min radius %.1f m (limit %.0f); move the end of the program so it points at the start from further away"
					% [c_rad, MIN_CONNECTOR_RADIUS])
		if c_len > MAX_CONNECTOR_LENGTH:
			out.append("closing connector is %.0f m long (limit %.0f)" % [c_len, MAX_CONNECTOR_LENGTH])
		if absf(c_tw) > MAX_UP_STEP_DEG * 0.5 * maxf(c_len, 0.01):
			out.append("closing connector has to untwist %.1f deg over %.1f m" % [c_tw, c_len])
		if c_len <= 0.5 and float(build_report.get("closure_angle_deg", 0.0)) > 1.0:
			out.append("the program closes on itself but arrives %.1f deg off its starting direction"
					% float(build_report.get("closure_angle_deg", 0.0)))
	if not build_report.get("ends_straight", true):
		out.append("the program must begin and end with a straight at least half the smoothing window long")
	return out


## Places where two parts of the centre line that are more than skip_s apart along the
## track come closer than min_gap metres (centre line to centre line, straight-line
## distance). Returns one entry per cluster: {s_a, s_b, distance} with the closest pair.
func clearance_report(min_gap: float, skip_s: float) -> Array:
	var out: Array = []
	if count < 2 or min_gap <= 0.0:
		return out
	var cell := min_gap
	var grid: Dictionary = {}
	for i in count:
		var key := Vector3i((pos[i] / cell).floor())
		if grid.has(key):
			var lst: PackedInt32Array = grid[key]
			lst.append(i)
			grid[key] = lst
		else:
			grid[key] = PackedInt32Array([i])
	var min2 := min_gap * min_gap
	# closest far-apart partner for every sample (or -1)
	var partner := PackedInt32Array()
	partner.resize(count)
	var pdist := PackedFloat32Array()
	pdist.resize(count)
	for i in count:
		partner[i] = -1
		var best := min2
		var p := pos[i]
		var base := Vector3i((p / cell).floor())
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var key := base + Vector3i(dx, dy, dz)
					if not grid.has(key):
						continue
					var lst: PackedInt32Array = grid[key]
					for j in lst:
						if j <= i:
							continue
						if absf(s_diff(j * ds, i * ds)) <= skip_s:
							continue
						var d2 := p.distance_squared_to(pos[j])
						if d2 < best:
							best = d2
							partner[i] = j
		pdist[i] = sqrt(best)
	# cluster consecutive offenders
	var cur: Dictionary = {}
	var last_i := -100
	var last_j := -100
	for i in count:
		var j := partner[i]
		if j < 0:
			continue
		var same := not cur.is_empty() and i - last_i <= 3 and absi(j - last_j) <= 12
		if not same:
			if not cur.is_empty():
				out.append(cur)
			cur = {"s_a": i * ds, "s_b": j * ds, "distance": pdist[i]}
		elif pdist[i] < float(cur["distance"]):
			cur = {"s_a": i * ds, "s_b": j * ds, "distance": pdist[i]}
		last_i = i
		last_j = j
	if not cur.is_empty():
		out.append(cur)
	return out


class _Issue:
	var label: String
	var n: int = 0
	var first_s: float = 0.0
	var first_value: float = 0.0

	func _init(l: String) -> void:
		label = l

	func add(s: float, value: float) -> void:
		if n == 0:
			first_s = s
			first_value = value
		n += 1

	func text() -> String:
		return "%s: %d samples, first at s=%.0f (value %.3f)" % [label, n, first_s, first_value]
