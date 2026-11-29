class_name LandmarkTowers
extends RefCounted
## The twin towers of the Sky Bridge (TaipeiLandmarks, node "Towers"): the West Heaven
## Gate the road climbs, the East Heaven Gate it comes down, and the bridge between them.
##
## A tower is built in its own frame, taken from the road where it stands upright:
##   u   metres into the tower from the face the road is on (the face is u = 0: BEHIND
##       under the road surface, the deck of the street piece is 0.5 m thick)
##   y   world height
##   w   metres along the face from the road's centre line
## so the east tower is the west tower turned half round, and both follow the road if the
## layout is tuned. From the street up:
##   - the sweep: a jade roof that swings up out of the street with the road's own curve
##     (the run-up and the run-off lie on it), with the podium behind it;
##   - the lower shaft: five glass tiers, each with a flaring eave round its top like the
##     joints of a bamboo stalk. On the road's side the middle is a plain upright wall
##     with a band at every storey and the tiers stand left and right of it; at 40 and
##     60 m a gate crosses the road, out of reach of the corridor, with the level on it;
##   - the terrace: the roof of the shaft, on which the deck of the Sky Bridge runs;
##   - the gate: two piers and a lintel storey over the road where it crests the face,
##     with the tower's name, a lantern attic, a roof and a spire with a beacon.
## Nothing is inside the road's corridor: the strip SIDE to either side of the centre line
## stays BEHIND under the road, and the gate's ceiling is higher than the corridor.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

const BEHIND := 0.6            ## the wall and the roofs lie this far behind / under the road surface
const SIDE := 11.0             ## half-width of the strip that stays under the road (the corridor is 10.2)
const HALF_WIDTH := 22.5       ## half-width (along w) of a tier at its foot
const DEPTH := 34.0            ## depth (along u) of the lower shaft at its foot
const GATE_DEPTH := 22.0       ## depth of the gate above the terrace
const FLARE := 1.6             ## how far the eave of a tier stands out at its lip
const EAVE := 3.0              ## height of the eave
const GATE_OUT := 9.0          ## the beams across the upright road are this far out from its surface
const PODIUM := 10.2           ## height of the podium
const PODIUM_OUT := 4.0        ## how far the podium stands out from the shaft
const TIERS := 5               ## tiers of the lower shaft
const PORTAL := 10.2           ## height of the gate's opening over the terrace
const LINTEL := 13.6           ## height of the storeys over the opening
const STOREY := 3.4            ## floor to floor (the window grid of LevelMat.toon_windows)
const BAND := 0.44             ## height of the band at a floor line
const LEVELS: Array[int] = [20, 40, 60, 80]      ## the level boards beside the road, metres above the street
const GATE_LEVELS: Array[int] = [40, 60]         ## the levels with a gate over the upright road
const WEST_NAME := "西天門"
const EAST_NAME := "東天門"


## Every text the towers carry (the test checks the font has each character).
static func texts() -> PackedStringArray:
	var out := PackedStringArray([WEST_NAME, EAST_NAME])
	for lv in LEVELS:
		out.append(str(lv))
	return out


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Towers"
	var t := level.track
	var f := level.features
	var glass := ToonBuf.new()
	var trim := ToonBuf.new()
	var beacons := ToonBuf.new()
	var west := _tower(glass, trim, beacons, t, float(f["sky_in"]), float(f["sky_up_in"]), float(f["sky_up_out"]),
			float(f["deck_in"]), 1.0, Pal.NEON_LIME, WEST_NAME)
	var east := _tower(glass, trim, beacons, t, float(f["sky_out"]), float(f["sky_down_out"]), float(f["sky_down_in"]),
			float(f["deck_out"]), -1.0, Pal.NEON_ORANGE, EAST_NAME)
	_bridge(trim, west, east)

	var glass_mat := LevelMat.toon_windows(Pal.TOWER_GLASS, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.42, STOREY, 2.6, Vector2(1.7, 2.1))
	glass_mat.set_shader_parameter("sill", 0.75)
	LevelMat.toon_haze(glass_mat, LandmarkParts.HAZE_START, LandmarkParts.HAZE_END)
	root.add_child(glass.to_node("Glass", glass_mat))
	root.add_child(trim.to_node("Trim", LandmarkParts.toon()))
	# the beacons blink: the same material with a slow, deep flicker
	root.add_child(beacons.to_node("Beacons", LandmarkParts.toon_flicker(0.9, 0.45)))
	return root


# ---------------------------------------------------------------------------
# one tower
# ---------------------------------------------------------------------------

# s_foot: where the road leaves the street; s_face0 .. s_face1: where it stands upright
# (bottom, top); s_deck: where it is level on the roof; dir: +1 if s grows on the way up.
# Returns {xf, terrace, portal}: the tower's frame, the height of its terrace and of the
# gate's ceiling.
static func _tower(glass: ToonBuf, trim: ToonBuf, beacons: ToonBuf, t: TrackPath, s_foot: float, s_face0: float, s_face1: float,
		s_deck: float, dir: float, neon: Color, title: String) -> Dictionary:
	var s_mid := (s_face0 + s_face1) * 0.5
	var out := t.up_at(s_mid)
	out.y = 0.0
	out = out.normalized()
	var u_axis := -out
	var w_axis := u_axis.cross(Vector3.UP)
	var p := t.pos_at(s_mid)
	var xf := Transform3D(Basis(u_axis, Vector3.UP, w_axis), Vector3(p.x, 0.0, p.z) + u_axis * BEHIND)
	var inv := xf.affine_inverse()
	var ground := TaipeiSky.GROUND_Y
	var wide := HALF_WIDTH + PODIUM_OUT

	# The line of the road in (u, y), BEHIND under its surface: the sweep up from the
	# street, the upright wall, then the crest and the roof.
	var sweep := PackedVector2Array()
	var s := s_foot - dir * 2.0
	while (s_face0 - s) * dir > 0.5 and sweep.size() < 200:
		var q := _uy(inv * t.to_world(s, 0.0, -BEHIND))
		sweep.append(Vector2(minf(q.x, 0.0), maxf(q.y, ground)))
		s += dir * 2.0
	sweep[0] = Vector2(sweep[0].x, ground)
	var wall0 := (inv * t.to_world(s_face0, 0.0, -BEHIND)).y
	var wall1 := (inv * t.to_world(s_face1, 0.0, -BEHIND)).y
	sweep.append(Vector2(0.0, wall0))
	var roof := PackedVector2Array([Vector2(0.0, wall1)])
	s = s_face1 + dir * 2.0
	while roof.size() < 200:
		var q := _uy(inv * t.to_world(s, 0.0, -BEHIND))
		if q.x >= DEPTH:
			break
		roof.append(q)
		s += dir * 2.0
	roof.append(Vector2(DEPTH, roof[roof.size() - 1].y))
	var yt := (inv * t.to_world(s_deck, 0.0, -BEHIND)).y
	var yc := yt + PORTAL
	var top := yc + LINTEL

	_sweep(trim, xf, sweep, wide)
	_middle(trim, xf, wall0, wall1, roof)
	_podium(glass, trim, xf, wide, title)
	_shaft(glass, trim, xf, yt, neon)
	_face_gates(trim, xf, t.frame_at(s_mid).basis, wall0, wall1)
	_terrace(trim, xf, yt)
	_gate(glass, trim, xf, roof, yt, yc, top, neon, title)
	_crown(trim, beacons, xf, top)
	_level_boards(trim, t, xf, s_foot, s_face0, s_mid, dir, yc)
	return {"xf": xf, "terrace": yt, "portal": yc}


static func _uy(local: Vector3) -> Vector2:
	return Vector2(local.x, local.y)


# The roof that swings up out of the street: dark under the road, jade with gold ribs to
# either side, closed by a gable wall at each end.
static func _sweep(trim: ToonBuf, xf: Transform3D, line: PackedVector2Array, wide: float) -> void:
	trim.set_color(Pal.NAVY)
	_strip(trim, xf, line, -SIDE, SIDE, 0.0, _L, _L)
	trim.set_color(LandmarkParts.JADE_DARK)
	_strip(trim, xf, line, SIDE, wide, _L + _D, _L, _E)
	_strip(trim, xf, line, -wide, -SIDE, _L + _D, _E, _L)
	# ribs: the line lifted off the roof, at three places to either side
	trim.set_color(Pal.GOLD)
	var n := line.size()
	for sw: float in [-1.0, 1.0]:
		for k in 3:
			var w := sw * lerpf(SIDE + 0.7, wide - 0.35, k / 2.0)
			var pts := PackedVector3Array()
			for i in n:
				var d := (line[mini(i + 1, n - 1)] - line[maxi(i - 1, 0)]).normalized()
				var lift := Vector2(-d.y, d.x) * 0.32
				pts.append(xf * Vector3(line[i].x + lift.x, line[i].y + lift.y, w))
			trim.tube(pts, 0.3 if k != 1 else 0.22, 4, _L)
	# the gables: the wall under the curve, with tall lit openings that follow it
	var foot := Vector2(0.0, line[0].y)
	for sw: float in [-1.0, 1.0]:
		var w := sw * wide
		trim.set_color(Pal.SLATE)
		for i in n - 1:
			trim.tri(xf * Vector3(foot.x, foot.y, w), xf * Vector3(line[i].x, line[i].y, w), xf * Vector3(line[i + 1].x, line[i + 1].y, w),
					_L if i == 0 else 0.0, _E, _L if i == n - 2 else 0.0)
		for k in 4:
			var u := -3.4 - k * 5.2
			var head := _height_at(line, u - 1.5) - 2.2
			if head < 3.0:
				continue
			trim.set_color(Pal.GOLD)
			trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(u, (foot.y + head) * 0.5 + 0.15, w + sw * 0.1)), Vector3(3.6, head - foot.y + 0.3, 0.2), _L)
			trim.set_glow(Pal.WINDOW_WARM, 2)
			trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(u, (foot.y + head) * 0.5, w + sw * 0.2)), Vector3(3.0, head - foot.y - 0.3, 0.16), _L)


# Height of the polyline `line` (u rising) at u.
static func _height_at(line: PackedVector2Array, u: float) -> float:
	for i in line.size() - 1:
		if u <= line[i + 1].x:
			var span := line[i + 1].x - line[i].x
			var k := 0.0 if span <= 1.0e-5 else clampf((u - line[i].x) / span, 0.0, 1.0)
			return lerpf(line[i].y, line[i + 1].y, k)
	return line[line.size() - 1].y


# The strip under the road above the sweep: the banded wall behind the upright road, the
# crest and the roof the deck lies on.
static func _middle(trim: ToonBuf, xf: Transform3D, wall0: float, wall1: float, roof: PackedVector2Array) -> void:
	var y := wall0
	var k := int(ceil((wall0 + BAND * 0.5) / STOREY))
	while y < wall1:
		var line := k * STOREY
		var dark_top := minf(line - BAND * 0.5, wall1)
		if dark_top > y:
			trim.set_color(Pal.NAVY)
			_wall_quad(trim, xf, y, dark_top)
			y = dark_top
		if y >= wall1:
			break
		var band_top := minf(line + BAND * 0.5, wall1)
		# a gold band every fourth storey, a pale one at the others: glowing paint, the
		# same on the shaded face of the west tower and the moonlit one of the east
		if k % 4 == 0:
			trim.set_glow(Pal.GOLD_GLOW, 2)
		else:
			trim.set_glow(Color("#7d95b8"), 1)
		_wall_quad(trim, xf, y, band_top)
		y = band_top
		k += 1
	trim.set_color(Pal.NAVY)
	_strip(trim, xf, roof, -SIDE, SIDE, 0.0, _L, _L)


static func _wall_quad(trim: ToonBuf, xf: Transform3D, y0: float, y1: float) -> void:
	trim.quad(xf * Vector3(0.0, y0, -SIDE), xf * Vector3(0.0, y0, SIDE), xf * Vector3(0.0, y1, SIDE), xf * Vector3(0.0, y1, -SIDE))


# Quads between w0 and w1 along a line in (u, y). cross: the code of the lines across,
# e0 / e1: of the edges at w0 / w1.
static func _strip(buf: ToonBuf, xf: Transform3D, line: PackedVector2Array, w0: float, w1: float, cross: float, e0: float, e1: float) -> void:
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		buf.quad(xf * Vector3(a.x, a.y, w0), xf * Vector3(a.x, a.y, w1), xf * Vector3(b.x, b.y, w1), xf * Vector3(b.x, b.y, w0),
				cross, e1, cross, e0)


# The podium behind the sweep: shop fronts on three sides, an entrance with a canopy and
# the tower's name to the north and to the south.
static func _podium(glass: ToonBuf, trim: ToonBuf, xf: Transform3D, wide: float, title: String) -> void:
	var ground := TaipeiSky.GROUND_Y
	var deep := DEPTH + PODIUM_OUT
	glass.set_color(Pal.NAVY_LIGHT)
	for sw: float in [-1.0, 1.0]:
		glass.quad(xf * Vector3(0.0, ground, sw * wide), xf * Vector3(deep, ground, sw * wide),
				xf * Vector3(deep, PODIUM, sw * wide), xf * Vector3(0.0, PODIUM, sw * wide), _L, _L, _L, _L)
	glass.quad(xf * Vector3(deep, ground, -wide), xf * Vector3(deep, ground, wide),
			xf * Vector3(deep, PODIUM, wide), xf * Vector3(deep, PODIUM, -wide), _L, _L, _L, _L)
	trim.set_color(Pal.STONE)
	trim.quad(xf * Vector3(0.0, PODIUM, -wide), xf * Vector3(deep, PODIUM, -wide), xf * Vector3(deep, PODIUM, wide), xf * Vector3(0.0, PODIUM, wide),
			_L, _L, _L, _L)
	trim.set_color(Pal.GOLD)
	for sw: float in [-1.0, 1.0]:
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(deep * 0.5, PODIUM + 0.2, sw * (wide + 0.1))), Vector3(deep + 0.6, 0.5, 0.5), _L)
	trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(deep + 0.1, PODIUM + 0.2, 0.0)), Vector3(0.5, 0.5, wide * 2.0 + 0.6), _L)
	# the entrances
	for sw: float in [-1.0, 1.0]:
		var mid := deep * 0.5
		trim.set_glow(Pal.WINDOW_WARM, 3)
		for k in 4:
			trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(mid - 5.4 + k * 3.6, ground + 2.9, sw * (wide + 0.12))), Vector3(3.3, 5.6, 0.12), _L)
		trim.set_color(Pal.VERMILION)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(mid, ground + 6.5, sw * (wide + 2.6))), Vector3(17.0, 0.5, 5.2), _L)
		for su: float in [-1.0, 1.0]:
			trim.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(mid + su * 7.6, ground + 3.1, sw * (wide + 4.6))), 0.34, 6.2, 8, _L)
		trim.set_color(Pal.GOLD)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(mid, ground + 7.0, sw * (wide + 5.1))), Vector3(17.4, 1.0, 0.3), _L)
		# the name over the canopy, facing away from the tower
		var face := Basis(Vector3.UP.cross(Vector3(0, 0, sw)), Vector3.UP, Vector3(0, 0, sw))
		_text_board(trim, xf * Transform3D(face, Vector3(mid, ground + 9.3, sw * (wide + 0.9))), title, 2.2, Vector2(9.6, 3.2), 0.8, Pal.GOLD_GLOW, 4)


# The lower shaft: TIERS glass tiers, each with an eave that flares out round its top like
# the joint of a bamboo stalk. North, south and far faces are whole; on the road's side
# there are only the wings beside the middle strip, flush with its wall.
static func _shaft(glass: ToonBuf, trim: ToonBuf, xf: Transform3D, yt: float, neon: Color) -> void:
	var path := PackedVector2Array([Vector2(0.0, -SIDE), Vector2(0.0, -HALF_WIDTH), Vector2(DEPTH, -HALF_WIDTH),
			Vector2(DEPTH, HALF_WIDTH), Vector2(0.0, HALF_WIDTH), Vector2(0.0, SIDE)])
	for k in TIERS:
		_tier(glass, trim, xf, path, false, lerpf(PODIUM, yt, float(k) / TIERS), lerpf(PODIUM, yt, float(k + 1) / TIERS), neon)


# One tier: upright glass along `path` (points (u, w) in the tower's frame, the outside
# on the right of the way they run; `closed` joins the last to the first) from y0 to y1.
# Each wall is one upright rectangle, so the window shader lays whole windows on it.
# Round the top runs the eave: a jade skirt that flares FLARE outward over its EAVE
# metres, a ledge on top of it and a gold fascia. Neon lines run up the corners and out
# along the hips of the eave.
static func _tier(glass: ToonBuf, trim: ToonBuf, xf: Transform3D, path: PackedVector2Array, closed: bool, y0: float, y1: float, neon: Color) -> void:
	var n := path.size()
	var segs := n if closed else n - 1
	var normals := PackedVector2Array()
	for i in segs:
		var d := (path[(i + 1) % n] - path[i]).normalized()
		normals.append(Vector2(d.y, -d.x))
	# how far each corner moves at the lip of the eave (a mitre where two walls meet)
	var outs := PackedVector2Array()
	for i in n:
		var before := normals[(i - 1 + segs) % segs] if (closed or i > 0) else normals[0]
		var after := normals[i % segs] if (closed or i < n - 1) else normals[segs - 1]
		outs.append((before + after) / (1.0 + before.dot(after)) * FLARE)
	var yb := y1 - EAVE
	for i in segs:
		var j := (i + 1) % n
		var a := path[i]
		var b := path[j]
		var qa := a + outs[i]
		var qb := b + outs[j]
		glass.set_color(Pal.TOWER_GLASS)
		glass.quad(xf * Vector3(a.x, y0, a.y), xf * Vector3(b.x, y0, b.y), xf * Vector3(b.x, yb, b.y), xf * Vector3(a.x, yb, a.y), _L, _L, _L, _L)
		trim.set_color(Pal.JADE_ROOF)
		trim.quad(xf * Vector3(a.x, yb, a.y), xf * Vector3(b.x, yb, b.y), xf * Vector3(qb.x, y1, qb.y), xf * Vector3(qa.x, y1, qa.y), _L, _L, _L, _L)
		trim.quad(xf * Vector3(a.x, y1, a.y), xf * Vector3(b.x, y1, b.y), xf * Vector3(qb.x, y1, qb.y), xf * Vector3(qa.x, y1, qa.y), 0.0, _L, _L, _L)
		trim.set_color(Pal.GOLD)
		var lip := normals[i] * 0.06
		trim.quad(xf * Vector3(qa.x + lip.x, y1 - 0.3, qa.y + lip.y), xf * Vector3(qb.x + lip.x, y1 - 0.3, qb.y + lip.y),
				xf * Vector3(qb.x + lip.x, y1 + 0.35, qb.y + lip.y), xf * Vector3(qa.x + lip.x, y1 + 0.35, qa.y + lip.y), _L, _L, _L, _L)
	for i in n:
		var c := path[i]
		var q := c + outs[i]
		var off := outs[i].normalized() * 0.16
		if not closed and (i == 0 or i == n - 1):
			# the eave ends here: close its side
			trim.set_color(Pal.JADE_ROOF)
			trim.tri(xf * Vector3(c.x, yb, c.y), xf * Vector3(q.x, y1, q.y), xf * Vector3(c.x, y1, c.y), _L, _L, _L)
		trim.set_glow(neon, 6)
		trim.tube(PackedVector3Array([xf * Vector3(c.x + off.x, y0, c.y + off.y), xf * Vector3(c.x + off.x, yb, c.y + off.y),
				xf * Vector3(q.x + off.x, y1 + 0.1, q.y + off.y)]), 0.15, 4)


# The roof of the shaft beside the road, where the gate does not stand: a dark terrace
# with a parapet round its open sides.
static func _terrace(trim: ToonBuf, xf: Transform3D, yt: float) -> void:
	var far := DEPTH + FLARE
	var out := HALF_WIDTH + FLARE
	for sw: float in [-1.0, 1.0]:
		trim.set_color(Pal.ASPHALT_LIGHT)
		trim.quad(xf * Vector3(0.0, yt, sw * SIDE), xf * Vector3(DEPTH, yt, sw * SIDE), xf * Vector3(DEPTH, yt, sw * HALF_WIDTH), xf * Vector3(0.0, yt, sw * HALF_WIDTH),
				_L, 0.0, 0.0, 0.0)
		trim.set_color(Pal.STONE)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3((GATE_DEPTH + FLARE + far) * 0.5, yt + 0.95, sw * (out - 0.25))),
				Vector3(far - GATE_DEPTH - FLARE, 1.2, 0.4), _L)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(far - 0.25, yt + 0.95, sw * (SIDE + 0.5 + out) * 0.5)),
				Vector3(0.4, 1.2, out - SIDE - 0.5), _L)
		# a stone lantern at the head of the bridge
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(far - 2.0, yt + 1.0, sw * (SIDE + 1.8))), Vector3(0.9, 2.0, 0.9), _L)
		trim.set_glow(Pal.PAPER_GLOW, 4)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(far - 2.0, yt + 2.5, sw * (SIDE + 1.8))), Vector3(1.1, 1.0, 1.1), _L)
		trim.set_color(Pal.JADE_ROOF)
		trim.cone(xf * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(far - 2.0, yt + 3.5, sw * (SIDE + 1.8))), 1.2, 1.0, 4, _L, true)


# The gate over the road: two piers, the lintel storeys, the ceiling with its lanterns
# and the name on both faces.
static func _gate(glass: ToonBuf, trim: ToonBuf, xf: Transform3D, roof: PackedVector2Array, yt: float, yc: float, top: float,
		neon: Color, title: String) -> void:
	_tier(glass, trim, xf, PackedVector2Array([Vector2(0.0, -SIDE), Vector2(0.0, -HALF_WIDTH), Vector2(GATE_DEPTH, -HALF_WIDTH),
			Vector2(GATE_DEPTH, -SIDE)]), false, yt, yc, neon)
	_tier(glass, trim, xf, PackedVector2Array([Vector2(GATE_DEPTH, SIDE), Vector2(GATE_DEPTH, HALF_WIDTH), Vector2(0.0, HALF_WIDTH),
			Vector2(0.0, SIDE)]), false, yt, yc, neon)
	_tier(glass, trim, xf, PackedVector2Array([Vector2(0.0, -HALF_WIDTH), Vector2(GATE_DEPTH, -HALF_WIDTH), Vector2(GATE_DEPTH, HALF_WIDTH),
			Vector2(0.0, HALF_WIDTH)]), true, yc, top, neon)
	for sw: float in [-1.0, 1.0]:
		# the inside of the pier, from the road's roof up to the ceiling: deep red, a gold
		# rail and a strip of warm light
		var w := sw * SIDE
		trim.set_color(Pal.DEEP_RED)
		for i in roof.size() - 1:
			var a := roof[i]
			var b := roof[i + 1]
			if a.x >= GATE_DEPTH:
				break
			var bu := minf(b.x, GATE_DEPTH)
			var by := lerpf(a.y, b.y, 0.0 if b.x - a.x < 1.0e-5 else (bu - a.x) / (b.x - a.x))
			trim.quad(xf * Vector3(a.x, a.y, w), xf * Vector3(bu, by, w), xf * Vector3(bu, yc, w), xf * Vector3(a.x, yc, w), 0.0, 0.0, _L, 0.0)
		trim.set_color(Pal.GOLD)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(GATE_DEPTH * 0.5, yc - 2.2, w + sw * 0.1)), Vector3(GATE_DEPTH, 0.4, 0.3), _L)
		trim.set_glow(Pal.WINDOW_WARM, 3)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(GATE_DEPTH * 0.5 + 4.0, yc - 3.4, w + sw * 0.08)), Vector3(GATE_DEPTH - 9.0, 1.4, 0.2), _L)
	# the ceiling: beams and a row of lanterns, all higher than a jump reaches
	trim.set_color(Pal.DEEP_RED)
	trim.quad(xf * Vector3(0.0, yc, -SIDE), xf * Vector3(GATE_DEPTH, yc, -SIDE), xf * Vector3(GATE_DEPTH, yc, SIDE), xf * Vector3(0.0, yc, SIDE), _L, _L, _L, _L)
	trim.set_color(Pal.GOLD)
	for k in 5:
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(1.0 + k * 5.0, yc - 0.25, 0.0)), Vector3(0.7, 0.5, SIDE * 2.0), _L)
	for k in 3:
		for j in 3:
			var at := xf * Transform3D(Basis.IDENTITY, Vector3(3.5 + k * 7.5, yc - 1.02, (j - 1) * 6.4))
			trim.set_glow(Pal.LANTERN_RED, 4)
			trim.lathe(at, PackedVector2Array([Vector2(0.35, -0.52), Vector2(0.8, -0.3), Vector2(0.92, 0.0), Vector2(0.8, 0.3), Vector2(0.35, 0.52)]),
					6, _L, false, 15.0)
			trim.set_color(Pal.GOLD)
			trim.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.6, 0)), 0.38, 0.2, 6, _L)
	# the name, on the face the road is on and on the one that looks at the other tower
	for su: float in [-1.0, 1.0]:
		var normal := Vector3(su, 0, 0)
		var face := Basis(Vector3.UP.cross(normal), Vector3.UP, normal)
		var u := -1.0 if su < 0.0 else GATE_DEPTH + 1.0
		_text_board(trim, xf * Transform3D(face, Vector3(u, yc + 5.6, 0.0)), title, 5.4, Vector2(21.0, 7.6), 1.1, Pal.GOLD_GLOW, 4)


# Gates over the upright road, at the levels of GATE_LEVELS: a pair of brackets carries a
# beam across, further out from the face than the corridor reaches (a jump peaks 7.5 m
# off the road), with lanterns hanging from it and the level on a board that faces the
# driver who comes along the road (`sign`: the road's own frame there). To that driver
# they are gantries passing overhead.
static func _face_gates(trim: ToonBuf, xf: Transform3D, sign: Basis, wall0: float, wall1: float) -> void:
	var out := -(BEHIND + GATE_OUT)
	for lv in GATE_LEVELS:
		var y := float(lv)
		if y < wall0 + 9.0 or y > wall1 - 2.0:
			continue
		for sw: float in [-1.0, 1.0]:
			var w := sw * (SIDE + 1.6)
			trim.set_color(Pal.VERMILION)
			LandmarkParts.beam(trim, xf * Vector3(0.2, y, w), xf * Vector3(out - 1.2, y, w), Vector2(0.8, 1.0))
			trim.set_color(Pal.DEEP_RED)
			LandmarkParts.beam(trim, xf * Vector3(0.2, y - 8.0, w), xf * Vector3(out + 0.6, y - 0.6, w), Vector2(0.6, 0.6))
			trim.set_color(Pal.GOLD)
			trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(out - 1.2, y, w)), Vector3(0.5, 1.3, 1.1), _L)
		trim.set_color(Pal.VERMILION)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(out, y - 0.1, 0.0)), Vector3(0.9, 1.1, (SIDE + 2.6) * 2.0), _L)
		trim.set_color(Pal.DEEP_RED)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(out - 1.3, y, 0.0)), Vector3(0.7, 1.0, (SIDE + 4.4) * 2.0), _L)
		for sw: float in [-1.0, 1.0]:
			var at := xf * Transform3D(Basis.IDENTITY, Vector3(out, y - 1.75, sw * 6.4))
			trim.set_glow(Pal.LANTERN_RED, 4)
			trim.lathe(at, PackedVector2Array([Vector2(0.3, -0.5), Vector2(0.72, -0.28), Vector2(0.84, 0.0), Vector2(0.72, 0.28), Vector2(0.3, 0.5)]),
					6, _L, false, 15.0)
			trim.set_color(Pal.GOLD)
			trim.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.62, 0)), 0.34, 0.24, 6, _L)
			trim.box(at * Transform3D(Basis.IDENTITY, Vector3(0, -0.85, 0)), Vector3(0.1, 0.7, 0.1), 0.0)
		# the board stands on the beams, as the driver sees them: further out from the road
		var centre := xf * Vector3(out - 3.6, y, 0.0) + sign.z * 0.55
		_text_board(trim, Transform3D(sign, centre), str(lv), 2.6, Vector2(6.4, 3.8), 0.5, Pal.GOLD_GLOW, 5)


# What stands on the gate: an eave roof, a lantern attic, the top roof, the spire and its
# beacon.
static func _crown(trim: ToonBuf, beacons: ToonBuf, xf: Transform3D, top: float) -> void:
	var mid := GATE_DEPTH * 0.5
	var half_u := mid + FLARE
	var half_w := HALF_WIDTH + FLARE
	trim.set_color(Pal.JADE_ROOF)
	trim.quad(xf * Vector3(-FLARE, top, -half_w), xf * Vector3(GATE_DEPTH + FLARE, top, -half_w),
			xf * Vector3(GATE_DEPTH + FLARE, top, half_w), xf * Vector3(-FLARE, top, half_w))
	_hip_roof(trim, xf * Transform3D(Basis.IDENTITY, Vector3(mid, top, 0.0)), half_u, half_w,
			PackedVector2Array([Vector2(0.95, 0.0), Vector2(1.1, 0.9), Vector2(0.93, 0.7), Vector2(0.76, 1.7), Vector2(0.66, 3.4)]))
	# the attic: a lantern of warm panels behind a dark lattice
	var attic_u := half_u * 0.62
	var attic_w := half_w * 0.66
	var a0 := top + 3.2
	var a1 := top + 9.4
	trim.set_glow(Pal.WINDOW_WARM, 2)
	for sw: float in [-1.0, 1.0]:
		for k in 4:
			var u0 := mid - attic_u + k * attic_u * 0.5
			trim.quad(xf * Vector3(u0, a0, sw * attic_w), xf * Vector3(u0 + attic_u * 0.5, a0, sw * attic_w),
					xf * Vector3(u0 + attic_u * 0.5, a1, sw * attic_w), xf * Vector3(u0, a1, sw * attic_w), _L, _L, _L, _L)
	for su: float in [-1.0, 1.0]:
		for k in 10:
			var w0 := -attic_w + k * attic_w * 0.2
			trim.quad(xf * Vector3(mid + su * attic_u, a0, w0), xf * Vector3(mid + su * attic_u, a0, w0 + attic_w * 0.2),
					xf * Vector3(mid + su * attic_u, a1, w0 + attic_w * 0.2), xf * Vector3(mid + su * attic_u, a1, w0), _L, _L, _L, _L)
	trim.set_color(Pal.VERMILION)
	for su: float in [-1.0, 1.0]:
		for sw: float in [-1.0, 1.0]:
			trim.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(mid + su * attic_u, (a0 + a1) * 0.5, sw * attic_w)), 0.55, a1 - a0, 8, _L)
	_hip_roof(trim, xf * Transform3D(Basis.IDENTITY, Vector3(mid, a1, 0.0)), attic_u + 2.6, attic_w + 3.4,
			PackedVector2Array([Vector2(0.94, 0.0), Vector2(1.1, 0.8), Vector2(0.9, 0.62), Vector2(0.58, 2.6), Vector2(0.26, 5.4), Vector2(0.1, 7.0)]))
	# the spire: a gold mast of rings and stems, and the beacon on its tip
	var base := a1 + 6.6
	trim.set_color(Pal.GOLD)
	trim.lathe(xf * Transform3D(Basis.IDENTITY, Vector3(mid, base, 0.0)), PackedVector2Array([Vector2(1.9, 0.0), Vector2(1.9, 1.1),
			Vector2(1.05, 1.5), Vector2(1.05, 3.4), Vector2(1.6, 3.7), Vector2(1.6, 4.3), Vector2(0.85, 4.7), Vector2(0.85, 7.2),
			Vector2(1.25, 7.5), Vector2(1.25, 8.0), Vector2(0.62, 8.4), Vector2(0.62, 11.4), Vector2(0.95, 11.7), Vector2(0.95, 12.1),
			Vector2(0.4, 12.6), Vector2(0.22, 16.6), Vector2(0.0, 17.0)]), 8, _L)
	trim.set_glow(Pal.GOLD_GLOW, 4)
	for h: float in [3.7, 7.5, 11.7]:
		trim.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(mid, base + h + 0.3, 0.0)), 1.72 - h * 0.06, 0.22, 8, 0.0)
	beacons.set_glow(Pal.LANTERN_RED, 7)
	beacons.sphere(xf * Transform3D(Basis.IDENTITY, Vector3(mid, base + 17.6, 0.0)), 0.95, 4, 8, 0.0)
	for su: float in [-1.0, 1.0]:
		for sw: float in [-1.0, 1.0]:
			beacons.sphere(xf * Transform3D(Basis.IDENTITY, Vector3(mid + su * (half_u - 0.4), top + 1.3, sw * (half_w - 0.4))), 0.5, 3, 6, 0.0)


# A roof on a rectangle of half_u by half_w: `outline` is its section from the eave up,
# x as a share of the rectangle (1 = over its edge) and y in metres. Jade, gold hips.
static func _hip_roof(trim: ToonBuf, at: Transform3D, half_u: float, half_w: float, outline: PackedVector2Array) -> void:
	# a four-sided lathe has its corners on the axes: turned an eighth and stretched, it
	# stands on the rectangle (a corner at radius sqrt 2 lands on the rectangle's corner)
	var shape := at * Transform3D(Basis.from_scale(Vector3(half_u, 1.0, half_w)) * Basis(Vector3.UP, PI * 0.25), Vector3.ZERO)
	var profile := PackedVector2Array()
	for q in outline:
		profile.append(Vector2(q.x * sqrt(2.0), q.y))
	trim.set_color(Pal.JADE_ROOF)
	trim.lathe(shape, profile, 4, _L, true)
	trim.set_color(Pal.GOLD)
	for k in 4:
		var a := TAU * k / 4.0
		var pts := PackedVector3Array()
		for i in range(1, profile.size()):
			pts.append(shape * Vector3(cos(a) * profile[i].x, profile[i].y + 0.1, sin(a) * profile[i].x))
		trim.tube(pts, 0.3, 5, _L)


# The level boards beside the road: light boxes on the tiers left and right of it, 20 m
# apart in height, and below the upright stretch lying on the sweep. They read upright
# from outside the tower (on the sweep: the top of a figure is uphill), on both towers;
# the boards a driver reads on the way are the ones on the gates over the road.
static func _level_boards(trim: ToonBuf, t: TrackPath, xf: Transform3D, s_foot: float, s_face0: float, s_mid: float, dir: float, yc: float) -> void:
	var out := t.up_at(s_mid)
	out.y = 0.0
	out = out.normalized()
	var across := Vector3.UP.cross(out)
	var upright := Basis(across, Vector3.UP, out)
	var wall_foot := (xf.affine_inverse() * t.to_world(s_face0, 0.0, 0.0)).y
	for lv in LEVELS:
		var y := float(lv)
		if y > yc - 4.0:
			continue
		for sx: float in [-1.0, 1.0]:
			if y < wall_foot:
				# on the sweep, where the road passes this height
				var s := _s_at_height(t, s_foot, s_face0, y)
				var normal := t.up_at(s)
				var uphill := t.fwd_at(s) * dir
				var lying := Basis(uphill.cross(normal), uphill, normal)
				_text_board(trim, Transform3D(lying, t.to_world(s, 0.0, 0.1) + across * (sx * 15.4)), str(lv), 3.0, Vector2(6.4, 4.6), 0.7, Pal.GOLD_GLOW, 4)
			else:
				_text_board(trim, Transform3D(upright, xf * Vector3(-1.3, y, 0.0) + across * (sx * 15.4)), str(lv), 3.0, Vector2(6.4, 4.6), 1.4, Pal.GOLD_GLOW, 4)


# The s between s0 and s1 at which the road is y metres above the street.
static func _s_at_height(t: TrackPath, s0: float, s1: float, y: float) -> float:
	var a := s0
	var b := s1
	for _i in 24:
		var m := (a + b) * 0.5
		if t.pos_at(m).y < y:
			a = m
		else:
			b = m
	return (a + b) * 0.5


# A sign: a dark box `depth` thick whose front face is the XY plane of `face` (centred on
# its origin, facing +Z), a gold frame, and `text` in glowing strokes.
static func _text_board(trim: ToonBuf, face: Transform3D, text: String, height: float, size: Vector2, depth: float,
		glow: Color, level: int) -> void:
	trim.set_color(Pal.NAVY)
	trim.box(face * Transform3D(Basis.IDENTITY, Vector3(0, 0, -depth * 0.5)), Vector3(size.x, size.y, depth), _L)
	trim.set_color(Pal.GOLD)
	var t := minf(size.y * 0.06, 0.4)
	for sy: float in [-1.0, 1.0]:
		trim.box(face * Transform3D(Basis.IDENTITY, Vector3(0, sy * (size.y - t) * 0.5, 0.04)), Vector3(size.x, t, 0.12), _L)
		trim.box(face * Transform3D(Basis.IDENTITY, Vector3(sy * (size.x - t) * 0.5, 0, 0.04)), Vector3(t, size.y - 2.0 * t, 0.12), _L)
	# (well off the board: these are read from hundreds of metres, where the depth buffer is coarse)
	trim.set_glow(glow, level)
	trim.text(text, face * Transform3D(Basis.IDENTITY, Vector3(0, -height * 0.5, 0.05 + height * 0.035)), height)


# ---------------------------------------------------------------------------
# the bridge
# ---------------------------------------------------------------------------

# Between the terraces of the two towers: under the deck two vermilion arches with posts
# and a grid of girders; above it, outside the corridor, two cables from gate to gate
# with hangers and lanterns.
static func _bridge(trim: ToonBuf, west: Dictionary, east: Dictionary) -> void:
	var wxf: Transform3D = west["xf"]
	var exf: Transform3D = east["xf"]
	var yt := minf(float(west["terrace"]), float(east["terrace"]))
	var a := wxf * Vector3(DEPTH + FLARE, yt, 0.0)
	var b := exf * Vector3(DEPTH + FLARE, yt, 0.0)
	var span := a.distance_to(b)
	var along := (b - a).normalized()
	var xf := Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), a)
	# arches: a band between two parabolas, seen from the side
	var steps := 14
	var outline := PackedVector2Array()
	for i in steps + 1:
		var q := float(i) / steps
		outline.append(Vector2(lerpf(-1.8, span + 1.8, q), -1.25 - 11.0 * (2.0 * q - 1.0) * (2.0 * q - 1.0)))
	for i in range(steps, -1, -1):
		var q := float(i) / steps
		outline.append(Vector2(lerpf(-1.8, span + 1.8, q), -2.55 - 12.4 * (2.0 * q - 1.0) * (2.0 * q - 1.0)))
	for sw: float in [-1.0, 1.0]:
		trim.set_color(Pal.VERMILION)
		trim.prism(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, sw * 6.2)), outline, 1.1, _L)
		trim.set_color(Pal.STEEL)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(span * 0.5, -0.55, sw * 9.5)), Vector3(span, 1.1, 0.8), _L)
		trim.set_color(Pal.DEEP_RED)
		for k in range(1, 8):
			var q := k / 8.0
			var head := -1.25 - 11.0 * (2.0 * q - 1.0) * (2.0 * q - 1.0)
			if head < -1.6:
				trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(span * q, (head - 1.1) * 0.5, sw * 6.2)), Vector3(0.55, -1.1 - head, 0.55), _L)
	trim.set_color(Pal.STEEL)
	for k in 9:
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(span * k / 8.0, -0.75, 0.0)), Vector3(0.5, 0.7, 19.0), _L)
	trim.set_color(Pal.DEEP_RED)
	for q: float in [0.2, 0.35, 0.65, 0.8]:
		var y := -1.9 - 11.7 * (2.0 * q - 1.0) * (2.0 * q - 1.0)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(span * q, y, 0.0)), Vector3(0.6, 0.6, 12.4), _L)
	# cables from pier to pier, sagging to 3 m over the deck at mid-span, 11.4 m from the
	# centre line: outside the corridor all the way
	var portal := minf(float(west["portal"]), float(east["portal"]))
	var reach := DEPTH + FLARE - GATE_DEPTH + 0.3
	for sw: float in [-1.0, 1.0]:
		var pts := PackedVector3Array()
		var cable_steps := 16
		for i in cable_steps + 1:
			var q := float(i) / cable_steps
			var x := lerpf(-reach, span + reach, q)
			var y := lerpf(3.6, portal - yt - 1.6, (2.0 * q - 1.0) * (2.0 * q - 1.0))
			pts.append(xf * Vector3(x, y, sw * 11.4))
		trim.set_color(Pal.GOLD)
		trim.tube(pts, 0.24, 6, _L)
		for i in range(1, cable_steps):
			var local := xf.affine_inverse() * pts[i]
			trim.set_color(Pal.KERB_WHITE)
			trim.tube(PackedVector3Array([pts[i], xf * Vector3(local.x, 0.0, sw * 11.4)]), 0.07, 3)
			if i % 2 == 0:
				trim.set_glow(Pal.LANTERN_RED, 4)
				trim.lathe(xf * Transform3D(Basis.IDENTITY, Vector3(local.x, local.y - 1.0, sw * 11.4)), PackedVector2Array([Vector2(0.2, -0.42),
						Vector2(0.5, -0.24), Vector2(0.58, 0.0), Vector2(0.5, 0.24), Vector2(0.2, 0.42)]), 6, _L, false, 15.0)
		trim.set_color(Pal.STEEL)
		trim.box(xf * Transform3D(Basis.IDENTITY, Vector3(span * 0.5, -0.3, sw * 11.4)), Vector3(span, 0.6, 0.6), _L)
