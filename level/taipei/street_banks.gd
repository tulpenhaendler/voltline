class_name StreetBanks
extends RefCounted
## Ground contact of the street: wherever the road runs near the ground, a paved
## shoulder beside each railed edge and a bank from the shoulder down to the city's
## ground plane (TaipeiSky.GROUND_Y), so the road never floats over the ground or cuts
## into it. On a banked bend the outer bank rises to the raised edge as a battered wall
## and the inner one is an apron that slopes up to the ground from the edge that has
## sunk below it. Where a bank stops and the road carries on in the air (the temple
## terrace, a bridge, the foot of a tower) it is closed like a bridge abutment.
##
## No bank: under road that is steeper than MIN_UP allows or higher than MAX_Y (the
## towers, the loop, the roll: only the first metres of each get one), in the ranges a
## caller excludes (the terrace, the roofs), beside an open edge (a bridge: there is
## nothing beyond it) and beside a soft edge (the other branch of a fork is there).
##
## plan() decides, per sample interval and side, what is beside the road; build() makes
## the banks from that. The road builder reads the same plan: a row whose two sides are
## both taken care of needs no deck.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _D := WireBuf.DETAIL

const SHOULDER := 1.5              ## width of the paved strip beside the road (m): a flared rail end (1.45 m out) stands on it
const MIN_UP := 0.9                ## the road's up must point at least this much upward (25 degrees of bank or slope)
const MAX_Y := 9.0                 ## and its centre line be no higher than this above street level (m)
const MIN_Y := -1.0                ## nor lower than this below it
const JOINT_STEP := 4              ## a joint across the shoulder every this many samples

## Pavement beside the road, and the bank below it: both darker than anything that
## glows, so the rails read against them.
const SHOULDER_COLOR := Pal.SLATE
const BANK_COLOR := Pal.ASPHALT_LIGHT

const NONE := 0                    ## nothing beside the road here: it needs its deck
const BANK := 1                    ## shoulder and bank
const COVERED := 2                 ## no bank, but nothing shows either (the other branch of a fork, the island between them)


## What is beside the road of `t` on each side of every sample interval from `from` to
## `to` (exclusive): [PackedByteArray left, PackedByteArray right], indexed by interval,
## values NONE / BANK / COVERED (NONE outside the range). `excluded` lists [s0, s1] ranges
## that get no bank whatever their height (Vector2 each).
static func plan(t: TrackPath, from: int, to: int, excluded: Array[Vector2]) -> Array[PackedByteArray]:
	var n := t.count
	var ok := PackedByteArray()
	ok.resize(n)
	for i in n:
		var s := i * t.ds
		var fine := t.up[i].y >= MIN_UP and t.pos[i].y <= MAX_Y and t.pos[i].y >= MIN_Y
		if fine:
			for r in excluded:
				if s > r.x - 1.0e-3 and s < r.y + 1.0e-3:
					fine = false
					break
		ok[i] = 1 if fine else 0
	var out: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	for k in 2:
		out[k].resize(n)
		out[k].fill(NONE)
		var walls := t.wall_l if k == 0 else t.wall_r
		for i in range(from, to):
			var ii := posmod(i, n)
			if t.surface[ii] == 0:
				continue
			if walls[ii] == TrackPath.WALL_SOFT:
				out[k][ii] = COVERED
			elif walls[ii] == TrackPath.WALL_RAIL and ok[ii] != 0 and ok[(ii + 1) % n] != 0:
				out[k][ii] = BANK
	return out


## The three points of the bank's outline at sample i on `side` (-1 left, +1 right):
## [road edge, outer edge of the shoulder, foot on the ground].
static func profile(t: TrackPath, i: int, side: int) -> Array[Vector3]:
	var r := t.right[i] * float(side)
	var edge := t.pos[i] + r * t.half_width[i]
	var shoulder := edge + r * SHOULDER
	var out_h := Vector3(r.x, 0.0, r.z).normalized()
	var h := shoulder.y - TaipeiSky.GROUND_Y
	var run := 0.0
	if h >= 0.0:
		# a gentle verge while it is low, a battered wall when it is tall
		run = minf(1.5 * h, 0.9 + 0.12 * h)
	else:
		# the edge is below the ground: an apron that climbs back up to it over 4 to 6 m
		run = minf(-h * 10.0, 4.0) + clampf(-h - 0.4, 0.0, 2.0)
	var foot := Vector3(shoulder.x, TaipeiSky.GROUND_Y, shoulder.z) + out_h * run
	return [edge, shoulder, foot]


## Adds the banks of one lap to `buf`: `flags` is plan()'s result for the same range.
static func build(buf: ToonBuf, t: TrackPath, from: int, to: int, flags: Array[PackedByteArray]) -> void:
	var n := t.count
	for k in 2:
		var side := -1 if k == 0 else 1
		var f := flags[k]
		var have := false
		var p0: Array[Vector3] = []
		for i in range(from, to):
			var ii := posmod(i, n)
			if f[ii] != BANK:
				have = false
				continue
			var jj := (ii + 1) % n
			if not have:
				p0 = profile(t, ii, side)
			var p1 := profile(t, jj, side)
			var joint0 := _L + _D if ii % JOINT_STEP == 0 else 0.0
			var joint1 := _L + _D if jj % JOINT_STEP == 0 else 0.0
			buf.set_color(SHOULDER_COLOR)
			buf.quad(p0[0], p0[1], p1[1], p1[0], joint0, _L, joint1, 0.0)
			buf.set_color(BANK_COLOR)
			buf.quad(p0[1], p0[2], p1[2], p1[1], joint0, _L, joint1, _L)
			p0 = p1
			have = true
	# abutments: where the banks of a lap stop and the road carries on without them
	for i in range(from, to + 1):
		var ii := posmod(i, n)
		var before := posmod(i - 1, n)
		var prev_l := flags[0][before] if i > from else flags[0][ii]
		var prev_r := flags[1][before] if i > from else flags[1][ii]
		var next_l := flags[0][ii] if i < to else prev_l
		var next_r := flags[1][ii] if i < to else prev_r
		var ends := (prev_l == BANK and next_l == NONE) or (prev_r == BANK and next_r == NONE)
		var begins := (next_l == BANK and prev_l == NONE) or (next_r == BANK and prev_r == NONE)
		if ends or begins:
			var with_l := prev_l == BANK if ends else next_l == BANK
			var with_r := prev_r == BANK if ends else next_r == BANK
			_abutment(buf, t, ii, with_l, with_r)


# The end wall of an embankment at sample i: everything between the outline of the
# road with its banks and the ground, in the vertical plane across the road.
static func _abutment(buf: ToonBuf, t: TrackPath, i: int, with_l: bool, with_r: bool) -> void:
	var outline: Array[Vector3] = []
	var left := profile(t, i, -1)
	var right := profile(t, i, 1)
	if with_l:
		outline.append(left[2])
		outline.append(left[1])
	outline.append(left[0])
	outline.append(right[0])
	if with_r:
		outline.append(right[1])
		outline.append(right[2])
	var ground := TaipeiSky.GROUND_Y
	buf.set_color(Pal.CONCRETE)
	for k in outline.size() - 1:
		var a := outline[k]
		var b := outline[k + 1]
		if a.y <= ground and b.y <= ground:
			continue
		# keep the part of the segment that is above the ground
		if a.y < ground:
			a = a.lerp(b, (ground - a.y) / (b.y - a.y))
		elif b.y < ground:
			b = b.lerp(a, (ground - b.y) / (a.y - b.y))
		buf.quad(a, b, Vector3(b.x, ground, b.z), Vector3(a.x, ground, a.z), _L, 0.0, 0.0, 0.0)


## The paved island behind a nose of the fork: from where the two roads come apart to
## where there are `reach` metres on either side of the island's middle (StreetFork.
## clearance), level with the main road and
## `drop` metres under its surface (the shoulders of the banks that take over beyond it
## lie over its end). Closed with a wall down to the ground at its wide end.
static func island(buf: ToonBuf, sf: StreetFork, end: int, reach: float, drop: float) -> void:
	var t := sf.main
	var span := sf.span(end)
	var s_far := sf.clear_s(end, reach)
	if s_far < 0.0:
		s_far = span.y if end == 0 else span.x
	var i_a := int(ceil(span.x / t.ds - 1.0e-4))
	var i_b := int(floor(span.y / t.ds + 1.0e-4))
	var ground := TaipeiSky.GROUND_Y
	# one sample beyond the nose (where the island has no width yet: the tip) and one
	# beyond the place it is `reach` wide
	var toward_nose := -t.ds if end == 0 else t.ds
	buf.set_color(SHOULDER_COLOR)
	var have := false
	var a0 := Vector3.ZERO
	var b0 := Vector3.ZERO
	for i in range(i_a, i_b + 1):
		var s := i * t.ds
		var width := sf.island(s)
		var inside := (s <= s_far + t.ds) if end == 0 else (s >= s_far - t.ds)
		if inside and width <= 0.0:
			inside = sf.end_of(s - toward_nose) == end and sf.island(s - toward_nose) > 0.0
		if not inside:
			have = false
			continue
		var ii := posmod(i, t.count)
		var down := t.up[ii] * drop
		var hw := t.half_width[ii]
		var a1 := t.pos[ii] + t.right[ii] * (sf.side * hw) - down
		var b1 := t.pos[ii] + t.right[ii] * (sf.side * (hw + maxf(width, 0.0))) - down
		if have:
			buf.quad(a0, b0, b1, a1)
		# the wall at the wide end
		if (end == 0 and s > s_far) or (end == 1 and s < s_far):
			buf.set_color(Pal.CONCRETE)
			buf.quad(a1, b1, Vector3(b1.x, ground, b1.z), Vector3(a1.x, ground, a1.z), _L, 0.0, 0.0, 0.0)
			buf.set_color(SHOULDER_COLOR)
		a0 = a1
		b0 = b1
		have = true
