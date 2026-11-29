class_name StreetFork
extends RefCounted
## Where the two roads of a fork lie beside each other, measured in the MAIN lap's
## coordinates, for everything the street builds between them: the hatched wedge on the
## road, the paved island behind the nose, the crash cushions, the dashes along the alt
## road's soft edge, and the embankments that must not be built into the other road.
##
## At each end of the fork (0: where the roads part, 1: where they meet) there are two
## tables with one entry per main-lap sample, both lateral x on the main road's
## cross-section there:
##   the other edge   where the alt road's inner edge crosses it. Between the split and
##                    the gore that is on the main road (the two roads overlap), at the
##                    gore it is on the main road's inner edge, from there on it is the
##                    far side of the island between the two roads
##   the axis         the point as far from the main road's inner edge as from the alt
##                    road's (both measured square to their road): the trunk's axis at
##                    the split, the nose at the gore, the middle of the island after it
## The tables end where the island is ISLAND_REACH metres across.

const ISLAND_REACH := 14.0         ## the tables follow the island until it is this wide (m)
const MAX_SAMPLES := 100           ## ...or this many samples from the split / the merge

var main: TrackPath
var alt: TrackPath
var fork: TrackFork
var side: int = 1                  ## fork.side: the alt road is on this side of the main road

# per end: first main sample of the tables, and the two x per sample
var _i0: PackedInt32Array = PackedInt32Array([0, 0])
var _edge: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var _axis: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]


func _init(main_lap: TrackPath, f: TrackFork) -> void:
	main = main_lap
	alt = f.alt
	fork = f
	side = f.side
	var ds := main.ds
	var i_split := int(round(f.split_s / ds))
	var i_merge := int(round(f.merge_main / ds))
	# end 0: forward from the split
	var arr := PackedFloat32Array()
	var mid := PackedFloat32Array()
	var hint := f.split_s
	for k in MAX_SAMPLES:
		var i := i_split + k
		if i >= i_merge:
			break
		var hit := _crossing(i, hint, 0.0)
		hint = hit.y
		arr.append(hit.x)
		mid.append(_crossing(i, hint, 1.0).x)
		if (hit.x - side * main.half_width[i]) * side > ISLAND_REACH:
			break
	_i0[0] = i_split
	_edge[0] = arr
	_axis[0] = mid
	# end 1: backward from the merge, stored in lap order
	var back := PackedFloat32Array()
	var back_mid := PackedFloat32Array()
	hint = f.merge_alt
	for k in MAX_SAMPLES:
		var i := i_merge - k
		if i <= i_split + arr.size():
			break
		var hit := _crossing(i, hint, 0.0)
		hint = hit.y
		back.append(hit.x)
		back_mid.append(_crossing(i, hint, 1.0).x)
		if (hit.x - side * main.half_width[i]) * side > ISLAND_REACH:
			break
	back.reverse()
	back_mid.reverse()
	_i0[1] = i_merge - back.size() + 1
	_edge[1] = back
	_axis[1] = back_mid


## Which end of the fork a main-lap s belongs to: 0 = the split, 1 = the merge, -1 =
## neither (the roads are far apart there, or it is not on the fork at all).
func end_of(s: float) -> int:
	var q := s / main.ds
	for e in 2:
		if _edge[e].size() >= 2 and q >= float(_i0[e]) - 1.0e-3 and q <= float(_i0[e] + _edge[e].size() - 1) + 1.0e-3:
			return e
	return -1


## Main-lap s range [x, y] the table of an end covers.
func span(end: int) -> Vector2:
	return Vector2(_i0[end] * main.ds, (_i0[end] + _edge[end].size() - 1) * main.ds)


## Lateral x (main-lap coordinates) of the alt road's inner edge on the main road's
## cross-section at s. Only where end_of(s) >= 0.
func other_edge(s: float) -> float:
	return _read(_edge, s)


## Lateral x of the line the wedge and the island are centred on (see the header).
func axis(s: float) -> float:
	return _read(_axis, s)


## Width of the island between the two roads along the main road's cross-section at s:
## negative where the roads overlap (by that much), 0 at the nose, INF where the tables
## do not reach.
func island(s: float) -> float:
	if end_of(s) < 0:
		return INF
	return (other_edge(s) - side * main.half_width_at(s)) * side


## How far the axis is from either road's inner edge at s (square to the road): what
## fits on the island there, on each side of its middle. Negative where the roads
## overlap, INF where the tables do not reach.
func clearance(s: float) -> float:
	if end_of(s) < 0:
		return INF
	return (axis(s) - side * main.half_width_at(s)) * side


## First (end 0) or last (end 1) main-lap s at which the clearance is `room` metres.
## -1 if it never is within the tables.
func clear_s(end: int, room: float) -> float:
	var arr := _axis[end]
	var prev := 0.0
	for k in arr.size():
		var idx := k if end == 0 else arr.size() - 1 - k
		var i := _i0[end] + idx
		var w := (arr[idx] - side * main.half_width[posmod(i, main.count)]) * side
		if w >= room:
			if k == 0:
				return i * main.ds
			# between the previous sample and this one
			var f := (room - prev) / maxf(w - prev, 1.0e-6)
			var step := main.ds if end == 0 else -main.ds
			return (i * main.ds - step) + step * f
		prev = w
	return -1.0


func _read(tables: Array[PackedFloat32Array], s: float) -> float:
	var e := end_of(s)
	if e < 0:
		return side * INF
	var arr := tables[e]
	var q := s / main.ds - _i0[e]
	var k := clampi(int(q), 0, arr.size() - 2)
	return lerpf(arr[k], arr[k + 1], clampf(q - k, 0.0, 1.0))


## Main-lap s abreast of an alt-lap sample's inner edge (the foot of that edge point on
## the main lap), and how far beside the main road's inner edge it lies (>= 0: outside).
## For deciding which alt samples face the island.
func main_abreast(j: int) -> Vector2:
	var jj := posmod(j, alt.count)
	var p := alt.pos[jj] - alt.right[jj] * (side * alt.half_width[jj])
	var c := main.project(p, fork.to_main(jj * alt.ds))
	return Vector2(c.x, c.y * side - main.half_width_at(c.x))


# The point of the cross-section of main sample i that is `share` times as far beyond
# the main road's inner edge as it is beyond the alt road's (0: on the alt road's inner
# edge, 1: as far from one as from the other), as Vector2(lateral x on the main lap,
# alt-lap s abreast of it). `hint` is an alt-lap s nearby.
func _crossing(i: int, hint: float, share: float) -> Vector2:
	var ii := posmod(i, main.count)
	var o := main.pos[ii]
	var r := main.right[ii]
	var hw := main.half_width[ii]
	# g(u) = how far the point at lateral u * side is beyond the alt road's inner edge,
	# less `share` times how far it is beyond the main road's (falls as u grows, very
	# nearly as a straight line)
	var u0 := -hw
	var u1 := hw + ISLAND_REACH
	var p0 := alt.project(o + r * (u0 * side), hint)
	var g0 := -p0.y * side - alt.half_width_at(p0.x) - share * (u0 - hw)
	var p1 := alt.project(o + r * (u1 * side), p0.x)
	var g1 := -p1.y * side - alt.half_width_at(p1.x) - share * (u1 - hw)
	var u := u1
	var s_alt := p1.x
	if g0 - g1 > 1.0e-6:
		u = u0 + (u1 - u0) * (g0 / (g0 - g1))
		for _it in 6:
			var pu := alt.project(o + r * (u * side), p0.x)
			var gu := -pu.y * side - alt.half_width_at(pu.x) - share * (u - hw)
			s_alt = pu.x
			if absf(gu) < 1.0e-4:
				break
			if gu > 0.0:
				u0 = u
				g0 = gu
			else:
				u1 = u
				g1 = gu
			if g0 - g1 < 1.0e-9:
				break
			u = u0 + (u1 - u0) * (g0 / (g0 - g1))
	return Vector2(u * side, s_alt)
