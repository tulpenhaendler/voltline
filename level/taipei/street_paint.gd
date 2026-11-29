class_name StreetPaint
extends RefCounted
## Paint on the street of Neo Taipei: a ToonBuf of emissive faces without outlines,
## laid MARK_H above the road of the lap it is told to work on (on()). Every shape is
## given in the lap's own coordinates, Vector2(s, x): metres along the lap and metres to
## the right of its centre line, and is cut into pieces no longer than STEP along the
## road, so paint follows crests, dips and the loop instead of cutting through them.
## Where the road twists (a bank coming in, the roll) the pieces are also cut across
## the road and lifted a little more: the road's mesh is flat triangles between its
## samples and stands a few centimetres proud of the true surface there.
##
## The shapes: rect, ruled (any four-sided patch), band (along an edge, following the
## road's width), text (StrokeFont, stretched along the road so it reads from a kart),
## and what the street is made of: the start line, section bars and names, kerbs,
## hazard bands, zebra crossings, lane arrows, gap marks, the wedges of a fork.
##
## `words`, `bars` and `kerbs` list what was painted, for the tests.

const Pal := LevelMat.Taipei

const MARK_H := 0.05               ## paint sits this far above the road
const STEP := 1.0                  ## longest piece along the road (m)
const SPAN := 2.0                  ## widest piece across a road that twists (m)
const TEXT_STRETCH := 3.0          ## lettering is this much longer along the road than it is wide
const TEXT_WEIGHT := 0.15          ## stroke width of road lettering, as a share of its height
const NAME_BEFORE := 12.0          ## a section's name begins this far before its bar
const NAME_HEIGHT := 1.5           ## tallest road lettering (across the road, m)
const NAME_MIN := 0.9              ## a name that would be smaller than this on one line is written on two
const BAR := 0.9                   ## length of a section bar along the road
const KERB_BLOCK := 2.0            ## length of one red or white block of a kerb (m)
const KERB_WIDTH := 1.0
const KERB_INSET := 0.12           ## the kerb leaves the road's edge line free
const BAND := 1.0                  ## width of the hazard band along an open edge
const ARROW_LENGTH := 3.35 * TEXT_STRETCH    ## length of a lane arrow along the road (m)

const WHITE := Pal.ROAD_PAINT
const LEVEL := 2                   ## emission level of ordinary paint: glowing, no halo

var buf := ToonBuf.new()
var words: Array[Dictionary] = []  ## {text, lap, s, x, height, s1, x0, x1}: every word painted (baseline at s, centred on x, to s1, from x0 to x1)
var bars: Array[Dictionary] = []   ## {lap, s, x0, x1}: every section bar
var kerbs: Array[Dictionary] = []  ## {lap, s0, s1, side}: every kerb

var t: TrackPath                   ## the lap being painted on
var lap_index: int = 0
var _lift: PackedFloat32Array = PackedFloat32Array()


## Paint on lap `lap` from now on (`index`: 0 the main lap, 1 the alt lap of fork 0 ...).
func on(lap: TrackPath, index: int) -> void:
	t = lap
	lap_index = index
	var n := t.count
	_lift.resize(n)
	for i in n:
		var j := (i + 1) % n
		var twist := maxf(absf(t.curv_twist[i]), absf(t.curv_twist[j])) * t.ds
		_lift[i] = MARK_H + 0.125 * maxf(t.half_width[i], t.half_width[j]) * twist


## Paint of colour `c` at emission level `glow_level` from now on. Returns self.
func ink(c: Color, glow_level: int = LEVEL) -> StreetPaint:
	buf.set_glow(c, glow_level)
	return self


## World position of the paint at (s, x).
func at(s: float, x: float) -> Vector3:
	return t.to_world(s, x, _lift[posmod(int(floor(s / t.ds)), t.count)])


## A four-sided patch: one side runs from a0 to a1, the opposite one from b0 to b1
## (Vector2(s, x) each; a0 and b0 are neighbours). Cut along a0 -> a1.
func ruled(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> void:
	var n := maxi(1, int(ceil(maxf(absf(a1.x - a0.x), absf(b1.x - b0.x)) / STEP - 1.0e-3)))
	var m := 1
	var wide := maxf(absf(b0.y - a0.y), absf(b1.y - a1.y))
	if wide > SPAN:
		var mid := (a0.x + a1.x + b0.x + b1.x) * 0.25
		if _lift[posmod(int(floor(mid / t.ds)), t.count)] > MARK_H + 0.002:
			m = int(ceil(wide / SPAN))
	var prev := PackedVector3Array()
	var row := PackedVector3Array()
	prev.resize(m + 1)
	row.resize(m + 1)
	for k in n + 1:
		var f := float(k) / n
		var a := a0.lerp(a1, f)
		var b := b0.lerp(b1, f)
		for l in m + 1:
			var p := a.lerp(b, float(l) / m)
			row[l] = at(p.x, p.y)
		if k > 0:
			for l in m:
				buf.quad(prev[l], prev[l + 1], row[l + 1], row[l])
		var swap := prev
		prev = row
		row = swap


## Rectangle from s0 to s1 between lateral x0 and x1.
func rect(s0: float, s1: float, x0: float, x1: float) -> void:
	ruled(Vector2(s0, x0), Vector2(s1, x0), Vector2(s0, x1), Vector2(s1, x1))


## Strip along the edge on `side` (-1 left, +1 right) from s0 to s1, from `inset0` to
## `inset1` metres inside the edge (negative: outside it). Follows the road's width.
func band(s0: float, s1: float, side: int, inset0: float, inset1: float) -> void:
	var n := maxi(1, int(ceil((s1 - s0) / STEP - 1.0e-3)))
	for k in n:
		var u0 := lerpf(s0, s1, float(k) / n)
		var u1 := lerpf(s0, s1, float(k + 1) / n)
		var w0 := t.half_width_at(u0)
		var w1 := t.half_width_at(u1)
		ruled(Vector2(u0, side * (w0 - inset0)), Vector2(u1, side * (w1 - inset0)),
				Vector2(u0, side * (w0 - inset1)), Vector2(u1, side * (w1 - inset1)))


## Lettering on the road, read by a kart driving in the lap's direction: the baseline
## across the road at s, centred on lateral x, `height` metres wide per capital and
## TEXT_STRETCH times that long. Returns its length along the road.
func text(txt: String, s: float, x: float, height: float) -> float:
	for q: PackedVector2Array in StrokeFont.quads(txt, height, height * TEXT_WEIGHT, StrokeFont.ALIGN_CENTER):
		var c0 := Vector2(s + q[0].y * TEXT_STRETCH, x + q[0].x)
		var c1 := Vector2(s + q[1].y * TEXT_STRETCH, x + q[1].x)
		var c2 := Vector2(s + q[2].y * TEXT_STRETCH, x + q[2].x)
		var c3 := Vector2(s + q[3].y * TEXT_STRETCH, x + q[3].x)
		# cut along the pair of sides that runs along the road
		if absf(c1.x - c0.x) + absf(c2.x - c3.x) >= absf(c3.x - c0.x) + absf(c2.x - c1.x):
			ruled(c0, c1, c3, c2)
		else:
			ruled(c0, c3, c1, c2)
	var half := StrokeFont.measure(txt, height) * 0.5
	words.append({"text": txt, "lap": lap_index, "s": s, "x": x, "height": height, "s1": s + height * TEXT_STRETCH, "x0": x - half, "x1": x + half})
	return height * TEXT_STRETCH


# ---------------------------------------------------------------------------
# the things a street is painted with
# ---------------------------------------------------------------------------

## The start line: three rows of one-metre squares, every other one painted, between
## two solid lines.
func start_line() -> void:
	ink(WHITE)
	var hw := t.half_width_at(0.0)
	var cols := int(floor(hw * 2.0))
	var x_left := -cols * 0.5
	for r in 3:
		for c in cols:
			if (r + c) % 2 == 0:
				rect(-1.5 + r, -0.5 + r, x_left + c, x_left + c + 1.0)
	rect(-1.95, -1.65, x_left, -x_left)
	rect(1.65, 1.95, x_left, -x_left)
	bars.append({"lap": lap_index, "s": 0.0, "x0": x_left, "x1": -x_left})


## The bar of a section start across the road at s between lateral x0 and x1: a bold
## white bar and, after it, a stripe in the section's own colour (the colour of its
## rails). `white` = false leaves the white bar out (the start line is there).
func section_bar(s: float, x0: float, x1: float, accent: Color, white: bool = true) -> void:
	if white:
		ink(WHITE)
		rect(s, s + BAR, x0, x1)
		bars.append({"lap": lap_index, "s": s, "x0": x0, "x1": x1})
	ink(accent, 3)
	var from := s + BAR + 0.3 if white else s
	rect(from, from + 0.45, x0, x1)


## The name of a section written on the road, beginning NAME_BEFORE metres before the
## bar at s_bar: on one line where it fits between x0 and x1, otherwise word by word,
## the first word furthest away, so that the lines read from the top of the picture
## down as a kart drives up to them.
func section_name(title: String, s_bar: float, x0: float, x1: float) -> void:
	ink(WHITE)
	var txt := title.to_upper()
	var room := absf(x1 - x0)
	var mid := (x0 + x1) * 0.5
	var s := s_bar - NAME_BEFORE
	var height := minf(NAME_HEIGHT, room / maxf(StrokeFont.measure(txt, 1.0), 0.01))
	if height >= NAME_MIN or not txt.contains(" "):
		text(txt, s, mid, height)
		return
	var parts := txt.split(" ", false)
	for k in range(parts.size() - 1, -1, -1):
		var h := minf(NAME_HEIGHT, room / maxf(StrokeFont.measure(parts[k], 1.0), 0.01))
		s += text(parts[k], s, mid, h) + 1.2


## Red and white kerb just inside the edge on `side` from s0 to s1, wherever that edge
## has a rail.
func kerb(s0: float, s1: float, side: int) -> void:
	var blocks := int(ceil((s1 - s0) / KERB_BLOCK - 1.0e-3))
	for k in blocks:
		var a := s0 + k * KERB_BLOCK
		var b := minf(a + KERB_BLOCK, s1)
		if t.edge_at((a + b) * 0.5, side) != TrackPath.WALL_RAIL:
			continue
		ink(Pal.KERB_RED if k % 2 == 0 else Pal.KERB_WHITE, 1)
		band(a, b, side, KERB_INSET, KERB_INSET + KERB_WIDTH)
	kerbs.append({"lap": lap_index, "s0": s0, "s1": s1, "side": side})


## Orange hazard band along an edge without a rail from s0 to s1: a solid line on the
## edge, a thin one a metre in, and hatching between them that leans in towards the
## road going forward.
func hazard(s0: float, s1: float, side: int) -> void:
	ink(Pal.NEON_ORANGE, 3)
	band(s0, s1, side, 0.0, 0.22)
	band(s0, s1, side, BAND - 0.1, BAND)
	var s := s0 + 0.3
	while s + 1.3 <= s1:
		var w0 := t.half_width_at(s)
		var w1 := t.half_width_at(s + 0.85)
		ruled(Vector2(s, side * (w0 - 0.22)), Vector2(s + 0.85, side * (w1 - BAND + 0.1)),
				Vector2(s + 0.45, side * (w0 - 0.22)), Vector2(s + 1.3, side * (w1 - BAND + 0.1)))
		s += 1.5


## Dashes (3 m on, 3 m off) along the lateral line x_of(s) from s0 to s1, 0.2 m wide.
func dashes(s0: float, s1: float, x_of: Callable) -> void:
	var s := s0
	while s < s1 - 0.5:
		var e := minf(s + 3.0, s1)
		var n := maxi(1, int(ceil((e - s) / STEP - 1.0e-3)))
		for k in n:
			var u0 := lerpf(s, e, float(k) / n)
			var u1 := lerpf(s, e, float(k + 1) / n)
			var xa: float = x_of.call(u0)
			var xb: float = x_of.call(u1)
			ruled(Vector2(u0, xa - 0.1), Vector2(u1, xb - 0.1), Vector2(u0, xa + 0.1), Vector2(u1, xb + 0.1))
		s += 6.0


## Zebra crossing centred on s: stripes along the road, right across it.
func zebra(s: float, length: float = 3.6) -> void:
	ink(WHITE)
	var hw := t.half_width_at(s)
	var count := int(floor((hw * 2.0 - 1.0) / 1.2))
	var x := -(count - 1) * 0.6
	for k in count:
		rect(s - length * 0.5, s + length * 0.5, x + k * 1.2 - 0.3, x + k * 1.2 + 0.3)


## Lane arrow beginning at s on lateral x: a shaft along the road that bends away to
## `bend` (-1 left, +1 right) and ends in a head. ARROW_LENGTH long.
func arrow(s: float, x: float, bend: int) -> void:
	var k := TEXT_STRETCH
	var d := float(bend)
	ruled(Vector2(s, x - 0.26), Vector2(s + 1.5 * k, x - 0.26), Vector2(s, x + 0.26), Vector2(s + 1.5 * k, x + 0.26))
	ruled(Vector2(s + 1.5 * k, x - 0.36), Vector2(s + 2.5 * k, x + d * 1.0 - 0.36),
			Vector2(s + 1.5 * k, x + 0.36), Vector2(s + 2.5 * k, x + d * 1.0 + 0.36))
	var tip := Vector2(s + 3.35 * k, x + d * 1.85)
	ruled(Vector2(s + 3.03 * k, x + d * 0.47), tip, Vector2(s + 1.97 * k, x + d * 1.53), tip)


## A "V" across the road, its point leading at s (a ladder of them points the way).
func chevron(s: float, half_span: float, sweep: float, thick: float) -> void:
	for side: float in [-1.0, 1.0]:
		ruled(Vector2(s, 0.0), Vector2(s - sweep, half_span * side),
				Vector2(s - thick, 0.0), Vector2(s - sweep - thick, half_span * side))


## The lip and the far edge of a gap from s0 to s1, as TrackMesher.markings() paints
## them: a lime ladder and arrows before the lip, a lime ladder on the far edge, white
## arrows through the touchdown zone.
func gap(s0: float, s1: float) -> void:
	var w0 := t.half_width_at(s0 - 1.0)
	var w1 := t.half_width_at(s1 + 1.0)
	ink(Pal.NEON_LIME, 3)
	for k in 4:
		rect(s0 - 2.4 + k * 0.6, s0 - 2.0 + k * 0.6, -w0 + 0.3, w0 - 0.3)
	for k in 3:
		chevron(s0 - 5.0 - k * 3.2, w0 - 1.5, 2.6, 0.7)
	for k in 4:
		rect(s1 + 0.2 + k * 0.6, s1 + 0.6 + k * 0.6, -w1 + 0.3, w1 - 0.3)
	ink(WHITE)
	for k in 5:
		chevron(s1 + 9.0 + k * 9.0, w1 - 2.0, 3.0, 0.6)


## The hatched wedge of a fork (on the main lap): from its point at s_tip, growing in
## direction `dir` (+1: with the lap, where the roads part; -1: against it, where they
## meet) to s_end. centre.call(s) is the lateral x of its middle line, lo.call(s) and
## hi.call(s) those of its two edges. Two edge lines and chevrons whose points face the tip.
func wedge(s_tip: float, s_end: float, dir: int, centre: Callable, lo: Callable, hi: Callable) -> void:
	ink(WHITE)
	var length := absf(s_end - s_tip)
	var n := maxi(1, int(ceil(length / STEP)))
	var edges: Array[Callable] = [lo, hi]
	for k in n:
		var u0 := s_tip + dir * length * float(k) / n
		var u1 := s_tip + dir * length * float(k + 1) / n
		var c0: float = centre.call(u0)
		var c1: float = centre.call(u1)
		for edge in edges:
			var x0: float = edge.call(u0)
			var x1: float = edge.call(u1)
			ruled(Vector2(u0, x0), Vector2(u1, x1), Vector2(u0, move_toward(x0, c0, 0.3)), Vector2(u1, move_toward(x1, c1, 0.3)))
	var thick := 1.0
	var d := 2.4
	while d < length - thick:
		var s := s_tip + dir * d
		var mid: float = centre.call(s)
		var reach := minf(absf(float(lo.call(s)) - mid), absf(float(hi.call(s)) - mid))
		var sweep := minf(reach * 1.7, 4.5)
		if reach >= 0.5 and d + sweep + thick <= length:
			var e0 := s + dir * sweep
			var e1 := e0 + dir * thick
			var s_in := s + dir * thick
			var m0: float = centre.call(e0)
			var m1: float = centre.call(e1)
			var m_in: float = centre.call(s_in)
			for edge in edges:
				var x0: float = edge.call(e0)
				var x1: float = edge.call(e1)
				ruled(Vector2(s, mid), Vector2(e0, move_toward(x0, m0, 0.2)), Vector2(s_in, m_in), Vector2(e1, move_toward(x1, m1, 0.2)))
		d += 2.4
