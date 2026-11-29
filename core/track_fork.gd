class_name TrackFork
extends RefCounted
## A place where the road splits into two branches that come together again
## (DESIGN.md section 12).
##
## A fork joins two closed laps that are the same road except between the split and the
## merge: the main lap (the level's TrackPath, which lists its forks in `forks`) and the
## alt lap, which runs through the other branch. Along either lap:
##
##   split   the two centre lines part. The branches leave the trunk tangentially and in
##           one plane, so for the first metres the two roads overlap
##   gore    the roads no longer overlap: the inner rail of each begins here, as a V
##   join    they overlap again (the inner rails have ended)
##   merge   the centre lines are one again
##
## Split to gore and join to merge are the two overlap zones. In a zone the inner edge
## of each lap is soft (TrackPath.WALL_SOFT): no rail and no drop, the other branch's
## road is beyond it. A kart is on one lap at a time and changes lap as it crosses the
## line between the two roads (Kart, "forks").
##
## `s` is the same number on both laps up to the split and differs by `shift` after the
## merge. In between the laps have their own metres; to_main() / to_alt() convert. The
## two laps are sampled separately, so a sample index on one is not the same place on
## the other: always go through s in metres.
##
## The fork does not refer to the main lap (main.forks refers to the fork: a reference
## back would be a cycle that never gets freed).

const ZONE_PAD := 2.0              ## metres before and after an overlap zone in which a kart may still change lap
const SAME_TOL := 0.01             ## centre lines closer than this (m) are one road
const SAME_UP := 0.9999            ## ...if their up vectors also agree this well (dot product)...
const SAME_WIDTH := 1.0e-3         ## ...and their half-widths (m)
const PLANE_TOL := 0.05            ## how far (m) one road's edge may be above or below the other road in an overlap zone
const APART := 1.0                 ## centre lines this far apart (m) have clearly gone different ways

var alt: TrackPath                 ## the closed lap through the other branch
var index: int = 0                 ## position in main.forks
var side: int = 1                  ## +1: the alt branch leaves on the right of the main road, -1: on the left
var main_length: float = 0.0       ## length of the main lap
var split_s: float = 0.0           ## last s at which the two centre lines are still one (the same number on both laps)
var gore_main: float = 0.0         ## main-lap s from which the roads no longer overlap (main's inner rail begins)
var gore_alt: float = 0.0          ## the same on the alt lap
var join_main: float = 0.0         ## main-lap s from which they overlap again (main's inner rail ends)
var join_alt: float = 0.0
var merge_main: float = 0.0        ## main-lap s from which the centre lines are one again
var merge_alt: float = 0.0         ## the same point on the alt lap
var shift: float = 0.0             ## merge_alt - merge_main = alt.length - main_length

# alt_inner_edge() in the two zones: one value per alt sample, from sample _edge_i0[z] on
var _edge_i0: PackedInt32Array = PackedInt32Array([0, 0])
var _edge: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]


## Measures the fork between two closed laps from their geometry, marks the inner edges
## of the overlap zones soft on both (main's wall on `side` over [split_s, gore_main)
## and [join_main, merge_main), alt's wall on `-side` over [split_s, gore_alt) and
## [join_alt, merge_alt)), appends the fork to main.forks and returns it.
##
## The laps must be the same road (centre line, up, width) from the start line to the
## split and from the merge back to the start line, so the fork cannot straddle s = 0.
## Through the zones both branches must have road, lie in one plane, keep one common
## half-width and have a rail on their outer side; and the branches must come apart
## (sideways by more than the sum of their half-widths). Pushes an error and returns
## null, changing nothing, where that does not hold.
##
## Rail ends land on sample boundaries. The soft ranges are rounded outward: the gore is
## the first sample of a lap at which its inner edge is off the other road, the join the
## last, so an inner rail never stands on the other branch's road. Between the point of
## the V and the first rail post (up to a sample further on, on each lap separately) the
## two roads are already a hand's width apart with both edges still soft; a kart on the
## ground does not fall there (Kart, "forks").
static func link(main: TrackPath, alt_lap: TrackPath) -> TrackFork:
	if main == null or alt_lap == null or not main.closed or not alt_lap.closed or main.count < 8 or alt_lap.count < 8:
		push_error("TrackFork.link: needs two closed laps")
		return null
	var f := TrackFork.new()
	f.alt = alt_lap
	f.main_length = main.length
	f.shift = alt_lap.length - main.length
	var n := main.count
	var ds := main.ds
	var ads := alt_lap.ds

	# ---- split and merge: where the laps stop and start being the same road -----------
	var first := -1
	for i in n:
		if not _same(main, i, alt_lap, i * ds):
			first = i
			break
	if first < 0:
		push_error("TrackFork.link: the two laps are the same road everywhere")
		return null
	if first == 0:
		push_error("TrackFork.link: the laps differ at the start line (a fork must not straddle s = 0)")
		return null
	var last := -1
	for i in range(n - 1, first - 1, -1):
		if not _same(main, i, alt_lap, i * ds + f.shift):
			last = i
			break
	if last < 0:
		push_error("TrackFork.link: from s=%.0f on the alt lap is the main lap %.1f m further along: one branch, not two" % [(first - 1) * ds, f.shift])
		return null
	if last >= n - 1:
		push_error("TrackFork.link: the laps do not come together again before the start line (a fork must not straddle s = 0)")
		return null
	f.split_s = (first - 1) * ds
	f.merge_main = (last + 1) * ds
	f.merge_alt = f.merge_main + f.shift

	# ---- side: where the alt centre line goes ------------------------------------------
	var a_first := int(ceil(f.split_s / ads - 1.0e-4))        # alt samples of the branch
	var a_last := int(floor(f.merge_alt / ads + 1.0e-4))
	var hint := f.split_s
	for j in range(a_first, a_last + 1):
		var pm := main.project(alt_lap.pos[j], hint)
		hint = pm.x
		if absf(pm.y) >= APART or absf(pm.z) >= APART:
			f.side = 1 if pm.y > 0.0 else -1
			if absf(pm.z) > absf(pm.y):
				push_error("TrackFork.link: the branches part up or down, not sideways (at alt s=%.0f)" % (j * ads))
				return null
			break
		if j == a_last:
			push_error("TrackFork.link: the branches never come apart (they stay within %.1f m of each other)" % APART)
			return null

	# ---- gore and join: each road's inner edge against the other road ---------------------
	var g_alt := _edge_leaves(alt_lap, main, a_first, 1, a_last, -f.side, f.split_s)
	var g_main := _edge_leaves(main, alt_lap, first - 1, 1, last + 1, f.side, f.split_s)
	var j_alt := _edge_leaves(alt_lap, main, a_last, -1, a_first, -f.side, f.merge_main)
	var j_main := _edge_leaves(main, alt_lap, last + 1, -1, first - 1, f.side, f.merge_alt)
	if g_alt == -2 or g_main == -2 or j_alt == -2 or j_main == -2:
		push_error("TrackFork.link: the branches do not leave and rejoin in one plane (an edge of one is more than %.2f m above or below the other road where they overlap)" % PLANE_TOL)
		return null
	if g_alt < 0 or g_main < 0 or j_alt < 0 or j_main < 0:
		push_error("TrackFork.link: the two roads never come apart: between them the branches must move sideways by more than the sum of their half-widths")
		return null
	f.gore_alt = g_alt * ads
	f.gore_main = g_main * ds
	f.join_alt = j_alt * ads
	f.join_main = j_main * ds
	if not (f.split_s < f.gore_main and f.gore_main < f.join_main and f.join_main < f.merge_main
			and f.split_s < f.gore_alt and f.gore_alt < f.join_alt and f.join_alt < f.merge_alt):
		push_error("TrackFork.link: split, gore, join and merge are out of order (main %.1f %.1f %.1f %.1f, alt %.1f %.1f %.1f %.1f)" % [
				f.split_s, f.gore_main, f.join_main, f.merge_main, f.split_s, f.gore_alt, f.join_alt, f.merge_alt])
		return null

	# ---- the zones: road, one width, rails on the outer sides ----------------------------
	var hw := main.half_width[first - 1]
	var problem := _zone_problem(main, f.split_s, f.gore_main, -f.side, hw)
	if problem == "":
		problem = _zone_problem(main, f.join_main, f.merge_main, -f.side, hw)
	if problem == "":
		problem = _zone_problem(alt_lap, f.split_s, f.gore_alt, f.side, hw)
	if problem == "":
		problem = _zone_problem(alt_lap, f.join_alt, f.merge_alt, f.side, hw)
	if problem != "":
		push_error("TrackFork.link: " + problem)
		return null

	# ---- where the alt road's own surface begins, per alt sample of each zone ----------
	f._fill_edge(0, main, f.split_s, f.gore_alt, f.split_s)
	f._fill_edge(1, main, f.join_alt, f.merge_alt, f.join_main)

	# ---- soft edges ---------------------------------------------------------------------
	_set_wall(main, f.side, f.split_s, f.gore_main, TrackPath.WALL_SOFT)
	_set_wall(main, f.side, f.join_main, f.merge_main, TrackPath.WALL_SOFT)
	_set_wall(alt_lap, -f.side, f.split_s, f.gore_alt, TrackPath.WALL_SOFT)
	_set_wall(alt_lap, -f.side, f.join_alt, f.merge_alt, TrackPath.WALL_SOFT)
	main.finalize()
	alt_lap.finalize()

	# main.forks stays in lap order
	var at := 0
	while at < main.forks.size() and (main.forks[at] as TrackFork).split_s < f.split_s:
		at += 1
	main.forks.insert(at, f)
	for k in main.forks.size():
		(main.forks[k] as TrackFork).index = k
	return f


# ---------------------------------------------------------------------------
# converting between the laps
# ---------------------------------------------------------------------------

## Main-lap equivalent of an alt-lap s: the same number before the split, s - shift
## after the merge, linear across the branch (so a kart on the alt branch counts the
## main branch's metres, at the alt branch's pace).
func to_main(s_alt: float) -> float:
	var s := alt.wrap_s(s_alt)
	if s <= split_s:
		return s
	if s >= merge_alt:
		return s - shift
	return split_s + (s - split_s) * ((merge_main - split_s) / (merge_alt - split_s))


## Alt-lap s of a main-lap s on the shared road (the same number before the split,
## s + shift after the merge); linear across the branch.
func to_alt(s_main: float) -> float:
	var s := fposmod(s_main, main_length)
	if s <= split_s:
		return s
	if s >= merge_main:
		return s + shift
	return split_s + (s - split_s) * ((merge_alt - split_s) / (merge_main - split_s))


## True for a main-lap s on the main branch: split_s <= s < merge_main.
func main_on_branch(s: float) -> bool:
	return s >= split_s and s < merge_main


## True for an alt-lap s on the alt branch: split_s <= s < merge_alt.
func alt_on_branch(s: float) -> bool:
	return s >= split_s and s < merge_alt


## True for a main-lap s inside an overlap zone or within ZONE_PAD of one: where a kart
## on the main lap may change to the alt lap.
func main_in_zone(s: float) -> bool:
	return (s >= split_s - ZONE_PAD and s < gore_main + ZONE_PAD) or (s >= join_main - ZONE_PAD and s < merge_main + ZONE_PAD)


## The same on the alt lap: where a kart on the alt lap may change back.
func alt_in_zone(s: float) -> bool:
	return (s >= split_s - ZONE_PAD and s < gore_alt + ZONE_PAD) or (s >= join_alt - ZONE_PAD and s < merge_alt + ZONE_PAD)


## For meshes: how far toward its inner side (the main road's side) the alt road's OWN
## surface reaches at s_alt, as an offset from the alt centre line: the surface that is
## only the alt road's is  -half_width <= x * -side <= alt_inner_edge(s).
## +half_width between the gore and the join (the whole road); less in the zones, where
## the rest of its width is the main road's surface (negative while the main road's
## edge is still on the outer side of the alt centre line); -half_width, nothing of its
## own, at the split and the merge and on the shared road. Draw the main road whole and
## the alt road from there outward and the two meshes do not overlap.
func alt_inner_edge(s_alt: float) -> float:
	var s := alt.wrap_s(s_alt)
	var hw := alt.half_width_at(s)
	if s < split_s or s >= merge_alt:
		return -hw
	var q := s / alt.ds
	for z in 2:
		var arr := _edge[z]
		var t := q - _edge_i0[z]
		if arr.is_empty() or t < 0.0 or t > float(arr.size() - 1):
			continue
		var k := mini(int(t), arr.size() - 2)
		return clampf(lerpf(arr[k], arr[k + 1], t - k), -hw, hw)
	return hw


# ---------------------------------------------------------------------------
# measuring
# ---------------------------------------------------------------------------

# Is sample i of lap `a` the same road as lap `b` at s_b?
static func _same(a: TrackPath, i: int, b: TrackPath, s_b: float) -> bool:
	return a.pos[i].distance_to(b.pos_at(s_b)) <= SAME_TOL \
			and a.up[i].dot(b.up_at(s_b)) >= SAME_UP \
			and absf(a.half_width[i] - b.half_width_at(s_b)) <= SAME_WIDTH


# Walks lap `a` from sample i0 toward sample i1 (step +1 or -1) and returns the first
# sample at which a's edge on `edge_side` is no longer on lap b's road: it has crossed
# b's road from the far edge to the near one. -1: it never leaves. -2: it is not in the
# plane of b's road while it is on it. `hint` is b's s at the first sample.
static func _edge_leaves(a: TrackPath, b: TrackPath, i0: int, step: int, i1: int, edge_side: int, hint: float) -> int:
	var i := i0
	while true:
		var p := a.pos[i] + a.right[i] * (edge_side * a.half_width[i])
		var pb := b.project(p, hint)
		hint = pb.x
		if pb.y * edge_side <= -b.half_width_at(pb.x):
			return i
		if absf(pb.z) > PLANE_TOL:
			return -2
		if i == i1:
			return -1
		i += step
	return -1


# What is wrong with the zone [s0, s1) of `t` ("" = nothing): it needs road, the half-
# width `hw` and a rail on `outer_side` all the way.
static func _zone_problem(t: TrackPath, s0: float, s1: float, outer_side: int, hw: float) -> String:
	var outer := t.wall_l if outer_side < 0 else t.wall_r
	var i0 := int(floor(s0 / t.ds + 1.0e-4))
	var i1 := int(ceil(s1 / t.ds - 1.0e-4))
	for i in range(i0, i1):
		var at := "at s=%.0f of the %.0f m lap" % [i * t.ds, t.length]
		if t.surface[i] == 0:
			return "a gap in an overlap zone (%s)" % at
		if outer[i] != TrackPath.WALL_RAIL:
			return "no rail on the outer side of an overlap zone (%s)" % at
		if absf(t.half_width[i] - hw) > SAME_WIDTH or absf(t.half_width[(i + 1) % t.count] - hw) > SAME_WIDTH:
			return "the half-width changes in an overlap zone (%s)" % at
	return ""


# Writes `value` into the wall bytes on `wall_side` of every interval that has a part
# in [s0, s1).
static func _set_wall(t: TrackPath, wall_side: int, s0: float, s1: float, value: int) -> void:
	var i0 := int(floor(s0 / t.ds + 1.0e-4))
	var i1 := int(ceil(s1 / t.ds - 1.0e-4))
	for i in range(i0, i1):
		if wall_side < 0:
			t.wall_l[i] = value
		else:
			t.wall_r[i] = value


# Table z of alt_inner_edge(): for every alt sample from s0 to s1, where the main
# road's inner edge crosses the alt road's cross-section there, as an offset toward the
# inner side. `hint` is the main-lap s at s0. Values are not clamped to the road: just
# past the gore the crossing lies beyond the alt road's inner edge, and keeping it there
# lets alt_inner_edge() interpolate right up to the point of the V.
func _fill_edge(z: int, main: TrackPath, s0: float, s1: float, hint: float) -> void:
	var ads := alt.ds
	var i0 := int(floor(s0 / ads + 1.0e-4))
	var i1 := int(ceil(s1 / ads - 1.0e-4))
	var arr := PackedFloat32Array()
	for j in range(i0, i1 + 1):
		var jj := posmod(j, alt.count)
		var hw := alt.half_width[jj]
		var inward := alt.right[jj] * float(-side)
		# g(u) = how far outside the main road the point at offset u is: it falls as u
		# grows, very nearly as a straight line
		var u0 := -hw
		var u1 := hw
		var p0 := main.project(alt.pos[jj] + inward * u0, hint)
		var g0 := p0.y * side - main.half_width_at(p0.x)
		var p1 := main.project(alt.pos[jj] + inward * u1, p0.x)
		var g1 := p1.y * side - main.half_width_at(p1.x)
		hint = p0.x
		var u := -hw
		if g0 > 0.0 and g0 - g1 > 1.0e-6:
			u = u0 + (u1 - u0) * (g0 / (g0 - g1))
			if g1 < 0.0:
				for _it in 6:
					var pu := main.project(alt.pos[jj] + inward * u, p0.x)
					var gu := pu.y * side - main.half_width_at(pu.x)
					if absf(gu) < 1.0e-4:
						break
					if gu > 0.0:
						u0 = u
						g0 = gu
					else:
						u1 = u
						g1 = gu
					u = u0 + (u1 - u0) * (g0 / (g0 - g1))
			u = minf(u, 2.0 * hw)
		arr.append(u)
	_edge_i0[z] = i0
	_edge[z] = arr
