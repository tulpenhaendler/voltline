class_name LandmarkDragon
extends RefCounted
## The dragon of the Dragon Hairpin (TaipeiLandmarks, node "Dragon").
##
##   Body         the dragon: it coils up out of a round basin in the middle of the hairpin
##                and rears over its own coils, jaws open at a flaming pearl, its head
##                turned north towards the cars that come down the Dragon Run (and the
##                grid on the boulevard behind them). Emerald back and flanks, gold belly,
##                red fins and mane, ivory horns. With it the pool's stone rim, the
##                paving round it and the floodlights.
##   Pool         the water (LevelMat.toon_water)
##   Run          along the east side of the Dragon Run: drums on their stands and the
##                cables of the lantern strings; south of the hairpin a low grandstand
##                under lit awnings
##   Banners      the festival banners along the run (one MultiMesh, the cloth tinted)
##   RunLanterns  the lanterns strung from banner to banner (one MultiMesh, flickering)
##
## The dragon stands in the disc the road leaves free inside the hairpin (its inner edge
## is banked 3.4 m under the street: the street piece's embankment needs 8 m of that).

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

const POOL := 14.0             ## radius of the water
## The water's surface above the city's ground. The pool is a raised basin: the ground is
## drawn by the sky (no geometry, nothing can be hidden under it), so whatever is under
## water has to fit between the ground and the surface, behind the basin's wall.
const WATER := 1.8
const COIL_TURNS := 2.0
const COIL_FOOT := 9.4         ## radius of the coil where it leaves the water ...
const COIL_HEAD := 6.2         ## ... and where the neck begins
const COIL_TOP := 12.8         ## height of the end of the coil above the street
const NECK_LIFT := 1.2         ## the neck and the head stand this much higher than they were drawn
const HEAD_SCALE := 1.3        ## the head is drawn 8 m long and made this much bigger: it has to read from 150 m
const BODY := 1.6              ## radius of the body
const SIDES := 10              ## facets round the body
const BANNER_OUT := 7.6        ## the banners' poles stand this far from the road's edge (the cloth reaches 2.5 m back towards it)
const BANNER_TEXT := "龍"
const STAND_TEXT := "吉"


## Every text the dragon's corner of the city carries (the test checks the font has each character).
static func texts() -> PackedStringArray:
	return PackedStringArray([BANNER_TEXT, STAND_TEXT])


## The middle of the hairpin on the street, the radius of the disc the road leaves free
## there, and the unit vector the dragon faces: {centre, free, look}.
static func place(level: Level) -> Dictionary:
	var t := level.track
	var s_in := float(level.features["hair_in"])
	var s_out := float(level.features["hair_out"])
	var a := t.pos_at(s_in)
	var b := t.pos_at(s_out)
	var centre := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
	var free := a.distance_to(b) * 0.5 - t.half_width_at((s_in + s_out) * 0.5) - 8.0
	# towards the cars on the Dragon Run 100 m before the hairpin, a little towards the
	# boulevard on the other side, where the grid is
	var run := t.pos_at(s_in - 100.0)
	var boulevard := t.pos_at(s_out + 100.0)
	var look := run.lerp(boulevard, 0.3) - centre
	look.y = 0.0
	return {"centre": centre, "free": free, "look": look.normalized()}


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Dragon"
	var at := place(level)
	var look: Vector3 = at["look"]
	# the dragon's frame: on the street in the middle of the hairpin, +Z the way it faces
	var xf := Transform3D(Basis(Vector3.UP.cross(look), Vector3.UP, look), at["centre"])
	var mat := LandmarkParts.toon()

	var body := ToonBuf.new()
	var water := ToonBuf.new()
	_pool(body, water, xf)
	_dragon(body, xf)
	root.add_child(body.to_node("Body", mat))
	root.add_child(water.to_node("Pool", LandmarkParts.water(2.4)))

	var run := ToonBuf.new()
	_grandstand(run, level, at["centre"])
	root.add_child(_run(run, level))
	root.add_child(_run_lanterns(run, level))
	root.add_child(run.to_node("Run", mat))
	return root


# ---------------------------------------------------------------------------
# the pool
# ---------------------------------------------------------------------------

static func _pool(buf: ToonBuf, water: ToonBuf, xf: Transform3D) -> void:
	var ground := TaipeiSky.GROUND_Y
	var level := ground + WATER
	var c := xf.origin
	var disc := PackedVector3Array()
	for i in 24:
		var a := TAU * i / 24.0
		disc.append(Vector3(c.x + cos(a) * POOL, level, c.z + sin(a) * POOL))
	water.poly(disc, 0.0)
	# the rim: a stone kerb, with a gold line round its top
	buf.set_color(Pal.STONE)
	buf.lathe(Transform3D(Basis.IDENTITY, Vector3(c.x, 0.0, c.z)), PackedVector2Array([Vector2(POOL - 0.05, level - 0.3), Vector2(POOL - 0.05, level + 0.3),
			Vector2(POOL + 1.2, level + 0.3), Vector2(POOL + 1.2, level - 0.1), Vector2(POOL + 1.0, level - 0.1), Vector2(POOL + 1.9, ground)]),
			24, _L, false, 40.0, false)
	buf.set_glow(Pal.GOLD_GLOW, 2)
	LandmarkParts.sector(buf, c, level + 0.32, POOL + 0.45, POOL + 0.7, 0.0, TAU, 24, 0.0)
	# paving round the pool, in two tones
	for i in 24:
		buf.set_color(Pal.CONCRETE if i % 2 == 0 else Pal.SLATE)
		LandmarkParts.sector(buf, c, ground + 0.03, POOL + 1.9, POOL + 5.6, TAU * i / 24.0, TAU * (i + 1) / 24.0, 1, _L + _D, _L + _D)
	# floodlights on the rim, tilted at the dragon
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var out := Vector3(cos(a), 0.0, sin(a))
		var lamp := Transform3D(Basis(Vector3.UP.cross(-out), Vector3.UP, -out).rotated(Vector3.UP.cross(-out).normalized(), -0.7),
				Vector3(c.x, level + 0.75, c.z) + out * (POOL + 0.6))
		buf.set_color(Pal.RUBBER)
		buf.box(lamp, Vector3(0.9, 0.7, 0.6), _L)
		buf.set_glow(Pal.PAPER_GLOW, 5)
		buf.box(lamp * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.31)), Vector3(0.7, 0.5, 0.04), _L)


# ---------------------------------------------------------------------------
# the dragon
# ---------------------------------------------------------------------------

static func _dragon(buf: ToonBuf, xf: Transform3D) -> void:
	var level := TaipeiSky.GROUND_Y + WATER
	# The line of the body, in the dragon's frame: a coil that climbs anticlockwise out
	# of the water and ends at the back, then the neck, which swings round to the front
	# and carries the head out over the coils.
	var ctrl := PackedVector3Array()
	var steps := int(COIL_TURNS * 12.0)
	for i in steps + 1:
		var k := float(i) / steps
		var a := PI - TAU * COIL_TURNS * (1.0 - k)
		var r := lerpf(COIL_FOOT, COIL_HEAD, k)
		# (it begins just under the surface: nothing of it may reach below the ground)
		ctrl.append(Vector3(sin(a) * r, lerpf(level - 0.2, COIL_TOP, pow(k, 0.92)), cos(a) * r))
	for p: Vector3 in [Vector3(-4.6, 13.6, -4.6), Vector3(-6.3, 16.4, -1.4), Vector3(-4.4, 19.2, 1.2), Vector3(-1.4, 20.6, 2.6), Vector3(-0.1, 20.7, 4.4),
			Vector3(0.0, 20.4, 6.6)]:
		ctrl.append(p + Vector3(0, NECK_LIFT, 0))
	var path := _spline(ctrl, 1.3)
	var n := path.size()
	var radii := PackedFloat32Array()
	for i in n:
		var q := float(i) / (n - 1)
		# a chest before the neck, and a neck that narrows to the head
		radii.append(BODY * (1.0 + 0.14 * exp(-pow((q - 0.82) / 0.06, 2.0)) - 0.24 * smoothstep(0.86, 1.0, q)))
	var world := PackedVector3Array()
	for p in path:
		world.append(xf * p)
	var backs := _tube(buf, world, radii, true)
	# ripples where the body leaves the water
	var wet := 0
	while wet < n - 1 and path[wet].y < level + BODY * 0.5:
		wet += 1
	buf.set_glow(Pal.WINDOW_COOL, 1)
	LandmarkParts.sector(buf, xf * Vector3(path[wet].x, 0.0, path[wet].z), level + 0.03, 2.9, 3.25, 0.0, TAU, 12, 0.0)
	LandmarkParts.sector(buf, xf * Vector3(path[wet].x, 0.0, path[wet].z), level + 0.03, 4.3, 4.5, 0.0, TAU, 12, 0.0)

	# legs: two on the coil, two at the chest
	for leg: Array in [[0.3, 1.0], [0.42, -1.0], [0.8, 1.0], [0.84, -1.0]]:
		var i := clampi(int(float(leg[0]) * (n - 1)), 1, n - 2)
		var fwd := (world[i + 1] - world[i - 1]).normalized()
		_leg(buf, world[i], fwd, backs[i], float(leg[1]), radii[i])

	# the tail: it comes out of the water again beside the coils and curls up
	var tail := PackedVector3Array()
	for p in _spline(PackedVector3Array([Vector3(-9.6, level - 0.6, 7.0), Vector3(-10.9, level + 1.6, 6.0), Vector3(-11.8, 5.6, 4.2),
			Vector3(-11.6, 8.0, 2.4), Vector3(-10.8, 9.8, 1.2)]), 1.1):
		tail.append(xf * p)
	var tail_r := PackedFloat32Array()
	for i in tail.size():
		tail_r.append(lerpf(1.0, 0.42, float(i) / (tail.size() - 1)))
	var tail_backs := _tube(buf, tail, tail_r, true)
	var tip := tail[tail.size() - 1]
	var tip_dir := (tip - tail[tail.size() - 2]).normalized()
	var tip_up := tail_backs[tail_backs.size() - 1]
	buf.set_color(Pal.VERMILION)
	for k in 5:
		var spread := (k - 2) * 0.42
		var d := (tip_dir * cos(spread) + tip_up * sin(spread)).normalized()
		var w := tip_dir.cross(tip_up) * 0.3
		buf.tri(tip - d * 0.3 - w, tip - d * 0.3 + w, tip + d * (3.0 - absf(spread) * 1.4), _E, _E, _E)
	buf.set_glow(Pal.WINDOW_COOL, 1)
	LandmarkParts.sector(buf, xf * Vector3(-10.0, 0.0, 6.7), level + 0.03, 1.7, 2.05, 0.0, TAU, 10, 0.0)

	# the head, on the end of the neck: +Z along the neck's last stretch, Y its back
	var fwd_end := (world[n - 1] - world[n - 2]).normalized()
	var up_end := backs[n - 1]
	var head := Transform3D(Basis(up_end.cross(fwd_end).normalized(), up_end, fwd_end).scaled(Vector3.ONE * HEAD_SCALE), world[n - 1])
	_mane(buf, world, backs, radii)
	_head(buf, head)


# Smooth line through `ctrl` (Catmull-Rom), as points `step` metres apart.
static func _spline(ctrl: PackedVector3Array, step: float) -> PackedVector3Array:
	var dense := PackedVector3Array()
	var n := ctrl.size()
	for i in n - 1:
		var p0 := ctrl[maxi(i - 1, 0)]
		var p1 := ctrl[i]
		var p2 := ctrl[i + 1]
		var p3 := ctrl[mini(i + 2, n - 1)]
		for k in 8:
			var u := k / 8.0
			dense.append(0.5 * ((2.0 * p1) + (-p0 + p2) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u * u + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u * u * u))
	dense.append(ctrl[n - 1])
	var total := 0.0
	for i in dense.size() - 1:
		total += dense[i].distance_to(dense[i + 1])
	var count := maxi(int(round(total / step)), 2)
	var out := PackedVector3Array([dense[0]])
	var seg := 0
	var walked := 0.0
	for k in range(1, count):
		var want := total * k / count
		while seg < dense.size() - 2 and walked + dense[seg].distance_to(dense[seg + 1]) < want:
			walked += dense[seg].distance_to(dense[seg + 1])
			seg += 1
		var span := dense[seg].distance_to(dense[seg + 1])
		out.append(dense[seg].lerp(dense[seg + 1], 0.0 if span <= 1.0e-6 else (want - walked) / span))
	out.append(dense[dense.size() - 1])
	return out


# The body: a tube along `path` with a radius at every point. Its back (the side that is
# up) is dark emerald, its flanks emerald, its belly gold; every other ring is inked, so
# it is made of segments; with `fins` a row of red fins runs along the back. Returns the
# back direction at every point.
static func _tube(buf: ToonBuf, path: PackedVector3Array, radii: PackedFloat32Array, fins: bool) -> PackedVector3Array:
	var n := path.size()
	var backs := PackedVector3Array()
	var rings: Array[PackedVector3Array] = []
	var last := Vector3.UP
	for i in n:
		var tg := (path[mini(i + 1, n - 1)] - path[maxi(i - 1, 0)]).normalized()
		var back := Vector3.UP - tg * Vector3.UP.dot(tg)
		if back.length_squared() < 0.05:
			back = last - tg * last.dot(tg)
		back = back.normalized()
		last = back
		backs.append(back)
		var side := tg.cross(back)
		var ring := PackedVector3Array()
		for j in SIDES:
			var a := TAU * j / SIDES
			ring.append(path[i] + (back * cos(a) + side * sin(a)) * radii[i])
		rings.append(ring)
	var soft := ToonBuf.soft(TAU / SIDES)
	var belly_from := (SIDES >> 1) - 1        # facets belly_from and belly_from + 1 are the belly
	for i in n - 1:
		for j in SIDES:
			var j2 := (j + 1) % SIDES
			if j == belly_from or j == belly_from + 1:
				buf.set_color(Pal.GOLD)
			elif j <= 1 or j >= SIDES - 2:
				buf.set_color(LandmarkParts.EMERALD_DARK)
			else:
				buf.set_color(LandmarkParts.EMERALD)
			var e_j := _L if (j == belly_from or j == belly_from + 2) else soft
			var e_j2 := _L if (j2 == belly_from or j2 == belly_from + 2) else soft
			buf.quad(rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j], _L if i % 2 == 0 else 0.0, e_j2, _L if (i + 1) % 2 == 0 else 0.0, e_j)
	if fins:
		buf.set_color(Pal.VERMILION)
		var i := 1
		while i + 2 < n:
			var tg := (path[i + 2] - path[i]).normalized()
			var base := rings[i + 1][0]
			var h := radii[i + 1] * 0.95
			buf.tri(rings[i][0], rings[i + 2][0], base + backs[i + 1] * h - tg * (h * 0.7), _E, _E, _E)
			i += 2
	return backs


# A leg at `at` on the body: out to `side` (+1 = the body's right) and down, a knee, and
# a claw of three talons.
static func _leg(buf: ToonBuf, at: Vector3, fwd: Vector3, back: Vector3, side: float, radius: float) -> void:
	var out := fwd.cross(back) * side
	var hip := at + out * (radius * 0.8) - back * (radius * 0.3)
	var knee := hip + out * 2.2 + fwd * 0.9 - back * 0.4
	var paw := knee + out * 0.5 + fwd * 1.6 - back * 2.1
	buf.set_color(LandmarkParts.EMERALD)
	buf.tube(PackedVector3Array([hip, knee]), 0.62, 6, _L)
	buf.tube(PackedVector3Array([knee, paw]), 0.46, 6, _L)
	buf.sphere(Transform3D(Basis.IDENTITY, knee), 0.66, 3, 6, _L)
	buf.sphere(Transform3D(Basis.IDENTITY, paw), 0.6, 3, 6, _L)
	buf.set_color(Pal.KERB_WHITE)
	for k in 3:
		var d := (fwd * 1.0 + out * ((k - 1) * 0.55) - back * 0.55).normalized()
		var claw := Basis(d.cross(back).normalized(), d, d.cross(back).normalized().cross(d))
		buf.cone(Transform3D(claw, paw + d * 0.95), 0.2, 1.3, 5, _L)


# The mane: red flames down the neck behind the head, to both sides of the fins.
static func _mane(buf: ToonBuf, path: PackedVector3Array, backs: PackedVector3Array, radii: PackedFloat32Array) -> void:
	var n := path.size()
	buf.set_color(Pal.VERMILION)
	for k in 7:
		var i := n - 2 - k
		var tg := (path[i + 1] - path[i - 1]).normalized()
		for side: float in [-1.0, 1.0]:
			var out := tg.cross(backs[i]) * side
			var root := path[i] + (backs[i] * 0.72 + out * 0.7) * radii[i]
			var w := tg * 0.55
			var reach := 3.0 - k * 0.26
			buf.tri(root - w, root + w, root + (backs[i] * 0.75 + out * 0.5 - tg * 0.85).normalized() * reach, _E, _E, _E)


# The head, in its own frame: origin where the neck ends, +Z out along the snout, +Y up.
static func _head(buf: ToonBuf, h: Transform3D) -> void:
	var emerald := LandmarkParts.EMERALD
	var dark := LandmarkParts.EMERALD_DARK
	var side_view := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)    # a prism's outline in (z, y)
	# skull and upper jaw: one outline seen from the side, wide at the skull, narrow at the snout
	buf.set_color(emerald)
	buf.prism(h * side_view, PackedVector2Array([Vector2(-1.2, -0.9), Vector2(3.2, -0.5), Vector2(3.4, 0.9), Vector2(2.2, 2.3), Vector2(0.2, 2.6),
			Vector2(-1.4, 1.6)]), 3.6, _L)
	buf.prism(h * side_view, PackedVector2Array([Vector2(3.0, -0.5), Vector2(7.6, -0.1), Vector2(8.0, 0.55), Vector2(7.4, 1.25), Vector2(5.4, 1.05),
			Vector2(3.2, 1.6)]), 2.5, _L)
	# nose and nostrils
	buf.set_color(dark)
	buf.box(h * Transform3D(Basis.IDENTITY, Vector3(0, 1.25, 7.3)), Vector3(2.9, 0.7, 1.2), _L)
	buf.set_color(Pal.DEEP_RED)
	for sx: float in [-1.0, 1.0]:
		buf.box(h * Transform3D(Basis.IDENTITY, Vector3(sx * 0.8, 1.3, 7.92)), Vector3(0.5, 0.3, 0.06), 0.0)
	# brow ridges and the eyes under them
	for sx: float in [-1.0, 1.0]:
		buf.set_color(dark)
		buf.box(h * Transform3D(Basis(Vector3(0, 0, 1), sx * 0.25) * Basis(Vector3.RIGHT, 0.3), Vector3(sx * 1.5, 2.25, 2.4)), Vector3(1.5, 0.5, 2.0), _L)
		buf.set_glow(Pal.GOLD_GLOW, 6)
		buf.sphere(h * Transform3D(Basis.from_scale(Vector3(0.5, 1.0, 1.25)), Vector3(sx * 1.78, 1.55, 2.5)), 0.56, 4, 8, _L)
		buf.set_color(LevelMat.INK)
		buf.box(h * Transform3D(Basis.IDENTITY, Vector3(sx * 2.06, 1.55, 2.7)), Vector3(0.06, 0.8, 0.26), 0.0)
	# the lower jaw, dropped open: gold underneath
	var jaw := h * Transform3D(Basis(Vector3.RIGHT, 0.42), Vector3(0, -0.7, 1.2))
	buf.set_color(Pal.GOLD)
	buf.prism(jaw * side_view, PackedVector2Array([Vector2(-0.6, -0.9), Vector2(2.0, -1.0), Vector2(5.9, -0.55), Vector2(6.3, -0.05), Vector2(-0.6, 0.0)]), 2.2, _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(jaw * Transform3D(Basis.IDENTITY, Vector3(0, 0.03, 2.8)), Vector3(1.9, 0.06, 5.6), 0.0)
	buf.quad(h * Vector3(-1.2, -0.56, 3.0), h * Vector3(1.2, -0.56, 3.0), h * Vector3(1.2, -0.17, 7.4), h * Vector3(-1.2, -0.17, 7.4))
	# tongue
	buf.set_color(Pal.VERMILION)
	buf.tube(PackedVector3Array([jaw * Vector3(0, 0.25, 0.8), jaw * Vector3(0, 0.45, 3.2), jaw * Vector3(0, 1.0, 5.2), jaw * Vector3(0, 1.9, 6.4)]), 0.44, 5, _L)
	# teeth: a row along each jaw and two fangs
	buf.set_color(Pal.KERB_WHITE)
	for sx: float in [-1.0, 1.0]:
		for k in 5:
			buf.cone(h * Transform3D(Basis(Vector3.RIGHT, PI), Vector3(sx * 1.05, -0.82 + k * 0.074, 3.6 + k * 0.85)), 0.2, 0.75, 4, _L)
		for k in 4:
			buf.cone(jaw * Transform3D(Basis.IDENTITY, Vector3(sx * 0.95, 0.36, 2.2 + k * 0.9)), 0.18, 0.65, 4, _L)
		buf.cone(h * Transform3D(Basis(Vector3.RIGHT, PI), Vector3(sx * 1.1, -0.8, 7.2)), 0.26, 1.35, 5, _L)
	# horns: ivory antlers swept back, with one tine each
	buf.set_color(LandmarkParts.IVORY)
	for sx: float in [-1.0, 1.0]:
		buf.tube(PackedVector3Array([h * Vector3(sx * 1.0, 2.3, 0.9), h * Vector3(sx * 1.5, 3.9, -0.3), h * Vector3(sx * 2.0, 5.0, -2.0)]), 0.4, 6, _L)
		buf.tube(PackedVector3Array([h * Vector3(sx * 2.0, 5.0, -2.0), h * Vector3(sx * 2.2, 5.5, -3.6)]), 0.27, 5, _L)
		buf.tube(PackedVector3Array([h * Vector3(sx * 1.5, 3.9, -0.3), h * Vector3(sx * 2.5, 4.9, 0.4)]), 0.27, 5, _L)
	# ears: fins behind the cheeks; a beard under the chin
	buf.set_color(Pal.VERMILION)
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			var from := h * Vector3(sx * 1.8, 0.2 + k * 0.7, 0.4)
			buf.tri(from, h * Vector3(sx * 1.8, 0.9 + k * 0.7, 0.2), h * Vector3(sx * (3.6 + k * 0.3), 0.9 + k * 1.0, -2.2 - k * 0.3), _E, _E, _E)
	for k in 4:
		var x := (k - 1.5) * 0.5
		buf.tri(jaw * Vector3(x - 0.25, -0.95, 2.4), jaw * Vector3(x + 0.25, -0.95, 2.4), jaw * Vector3(x * 1.3, -3.0 + absf(x), 1.6), _E, _E, _E)
	# whiskers: two long gold feelers from the snout
	buf.set_color(Pal.GOLD)
	for sx: float in [-1.0, 1.0]:
		buf.tube(PackedVector3Array([h * Vector3(sx * 1.2, 0.7, 7.0), h * Vector3(sx * 2.6, 0.6, 8.6), h * Vector3(sx * 3.9, -0.2, 9.0),
				h * Vector3(sx * 4.8, -1.5, 7.9), h * Vector3(sx * 5.0, -3.0, 6.0), h * Vector3(sx * 4.6, -4.2, 4.6)]), 0.2, 5, _L)
	# The pearl, and its flames: before the open jaws and under them, so that from the
	# front (where the cars come from) it does not hide the face.
	var pearl := h * Vector3(0.0, -3.4, 8.6)
	var px := h.basis.x.normalized()
	var py := h.basis.y.normalized()
	buf.set_glow(Pal.PAPER_GLOW, 6)
	buf.sphere(Transform3D(Basis.IDENTITY, pearl), 1.15, 5, 10, _L)
	buf.set_glow(Pal.LANTERN_ORANGE, 5)
	for k in 5:
		var a := PI * (0.1 + 0.2 * k)
		var d := px * cos(a) + py * sin(a)
		var w := (py * cos(a) - px * sin(a)) * 0.5
		buf.tri(pearl + d * 1.0 - w, pearl + d * 1.0 + w, pearl + d * (2.0 + 0.5 * (k % 2)) + py * 0.5, 0.0, _L, _L)


# ---------------------------------------------------------------------------
# the grandstand and the Dragon Run
# ---------------------------------------------------------------------------

# South of the hairpin, beyond its outer bank: five low stands on an arc, on a plinth as
# high as the banked road's outer edge, each under a lit awning.
static func _grandstand(buf: ToonBuf, level: Level, centre: Vector3) -> void:
	var t := level.track
	var s_mid := (float(level.features["hair_in"]) + float(level.features["hair_out"])) * 0.5
	var apex := t.pos_at(s_mid)
	var out := Vector3(apex.x - centre.x, 0.0, apex.z - centre.z)
	var reach := out.length() + t.half_width_at(s_mid) + 9.0
	out = out.normalized()
	var ground := TaipeiSky.GROUND_Y
	var awnings: Array[Color] = [Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.AWNING_RED]
	for k in 5:
		var d := out.rotated(Vector3.UP, deg_to_rad((k - 2) * 20.0))
		# the stand's frame: +Z towards the road and the dragon, X along the rows
		var xf := Transform3D(Basis(Vector3.UP.cross(-d), Vector3.UP, -d), Vector3(centre.x, ground, centre.z) + d * (reach + 5.0))
		var wide := 15.0
		buf.set_color(Pal.CONCRETE)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 0.0)), Vector3(wide, 2.8, 9.0), _L)
		# four rows of seats rising to the back, drawn from the side
		var side_view := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)
		buf.set_color(Pal.SLATE)
		buf.prism(xf * side_view, PackedVector2Array([Vector2(4.5, 2.8), Vector2(4.5, 3.4), Vector2(2.6, 3.4), Vector2(2.6, 4.1), Vector2(0.7, 4.1),
				Vector2(0.7, 4.8), Vector2(-1.2, 4.8), Vector2(-1.2, 5.5), Vector2(-4.5, 5.5), Vector2(-4.5, 2.8)]), wide, _L)
		buf.set_color(Pal.TRUCK_MINT if k % 2 == 0 else Pal.PAPER)
		for row in 4:
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 3.55 + row * 0.7, 3.4 - row * 1.9)), Vector3(wide - 1.0, 0.3, 1.0), _L)
		# back wall, posts, and the awning: striped, with a strip of light under its edge
		buf.set_color(Pal.NAVY_LIGHT)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 6.4, -4.3)), Vector3(wide, 5.0, 0.4), _L)
		# (its back is what the city sees: a band in the awning's colour and a strip of light)
		buf.set_color(awnings[k])
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 7.9, -4.56)), Vector3(wide, 1.2, 0.1), _L)
		buf.set_glow(Pal.WINDOW_WARM, 2)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 4.9, -4.56)), Vector3(wide - 3.0, 0.9, 0.1), _L)
		buf.set_color(Pal.STEEL)
		for sx: float in [-1.0, 1.0]:
			buf.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(sx * (wide * 0.5 - 0.3), 5.6, 4.2)), 0.12, 5.6, 5, _L)
		for stripe in 6:
			buf.set_color(awnings[k] if stripe % 2 == 0 else Pal.PAPER)
			var x0 := -wide * 0.5 + stripe * wide / 6.0
			var x1 := x0 + wide / 6.0
			buf.quad(xf * Vector3(x0, 9.2, -4.4), xf * Vector3(x1, 9.2, -4.4), xf * Vector3(x1, 8.3, 5.0), xf * Vector3(x0, 8.3, 5.0),
					_E, _E if stripe == 5 else _L, _E, _E if stripe == 0 else _L)
		buf.set_glow(Pal.WINDOW_WARM, 3)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 8.1, 4.9)), Vector3(wide, 0.3, 0.2), 0.0)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 6.6, -4.05)), Vector3(wide - 2.0, 1.6, 0.1), _L)
		buf.set_color(Pal.NAVY)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 4.56)), Vector3(4.4, 2.0, 0.1), _L)
		buf.set_glow(Pal.GOLD_GLOW, 4)
		buf.text(STAND_TEXT, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.75, 4.64)), 1.5)


# Along the east side of the Dragon Run: the banners (returned, a MultiMesh) and between
# every third pair of them a drum on its stand.
static func _run(buf: ToonBuf, level: Level) -> MultiMeshInstance3D:
	var t := level.track
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var cloth: Array[Color] = [Pal.AWNING_RED, Pal.JADE_ROOF, Pal.VERMILION, Pal.AWNING_BLUE]
	var spots := _banner_spots(level)
	for i in spots.size():
		var s := spots[i]
		xforms.append(TaipeiKit.standing(t, s, -(t.half_width_at(s) + BANNER_OUT)))
		tints.append(cloth[i % cloth.size()])
		if i % 3 == 1 and i + 1 < spots.size():
			var mid := (s + spots[i + 1]) * 0.5
			_drum(buf, TaipeiKit.standing(t, mid, -(t.half_width_at(mid) + BANNER_OUT + 1.0)))
	return LevelMat.toon_multimesh("Banners", _banner_mesh(), LandmarkParts.toon(), xforms, tints)


# Where the banners stand: s along the run, about 10 m apart.
static func _banner_spots(level: Level) -> PackedFloat32Array:
	var s0 := float(level.features["run_in"]) + 6.0
	var s1 := float(level.features["hair_in"]) - 4.0
	var count := maxi(int(round((s1 - s0) / 10.0)), 2)
	var out := PackedFloat32Array()
	for i in count + 1:
		out.append(lerpf(s0, s1, float(i) / count))
	return out


# A festival banner standing on its origin, the road to its +X (it is used on the left of
# the road, whose direction is -Z): a pole, an arm, a long cloth with the dragon's
# character on the side the cars come from (+Z), a pennant on top. The cloth is white:
# the instance tints it.
static func _banner_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.frustum(Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0)), 0.42, 0.3, 0.6, 6, _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 5.3, 0)), 0.13, 10.0, 6, _L)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(1.25, 9.6, 0)), Vector3(2.7, 0.14, 0.14), _L)
	buf.set_color(Pal.GOLD)
	buf.sphere(Transform3D(Basis.IDENTITY, Vector3(0, 10.5, 0)), 0.26, 3, 6, _L)
	# the cloth, with a swallowtail foot
	buf.set_color(Color.WHITE)
	buf.quad(Vector3(0.3, 9.5, 0), Vector3(2.5, 9.5, 0), Vector3(2.5, 3.6, 0), Vector3(0.3, 3.6, 0), _E, _E, 0.0, _E)
	buf.tri(Vector3(0.3, 3.6, 0), Vector3(1.4, 3.6, 0), Vector3(0.3, 2.6, 0), 0.0, _E, _E)
	buf.tri(Vector3(1.4, 3.6, 0), Vector3(2.5, 3.6, 0), Vector3(2.5, 2.6, 0), 0.0, _E, _E)
	buf.set_color(Pal.GOLD)
	for sz: float in [-1.0, 1.0]:
		buf.box(Transform3D(Basis.IDENTITY, Vector3(1.4, 9.2, sz * 0.03)), Vector3(2.2, 0.22, 0.02), 0.0)
		buf.box(Transform3D(Basis.IDENTITY, Vector3(1.4, 4.1, sz * 0.03)), Vector3(2.2, 0.22, 0.02), 0.0)
	buf.set_glow(Pal.GOLD_GLOW, 3)
	buf.text(BANNER_TEXT, Transform3D(Basis.IDENTITY, Vector3(1.4, 5.8, 0.05)), 1.9, 0.14)
	# a pennant
	buf.set_color(Pal.TRUCK_YELLOW)
	buf.tri(Vector3(0.13, 10.2, 0), Vector3(0.13, 9.8, 0), Vector3(-1.5, 10.0, 0), _E, _E, _E)
	return buf.to_mesh()


# A festival drum on a wooden stand, its skin towards the road (+X of `at`).
static func _drum(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.WOOD)
	for sz: float in [-1.0, 1.0]:
		LandmarkParts.beam(buf, at * Vector3(-0.9, 0.0, sz * 1.1), at * Vector3(0.9, 2.3, sz * 1.1), Vector2(0.2, 0.2))
		LandmarkParts.beam(buf, at * Vector3(0.9, 0.0, sz * 1.1), at * Vector3(-0.9, 2.3, sz * 1.1), Vector2(0.2, 0.2))
	LandmarkParts.beam(buf, at * Vector3(0.0, 1.15, -1.1), at * Vector3(0.0, 1.15, 1.1), Vector2(0.2, 0.2))
	# the drum lies on the stand with its axis along X
	var lying := at * Transform3D(Basis(Vector3(0, 0, 1), -PI * 0.5), Vector3(0, 3.2, 0))
	buf.set_color(Pal.VERMILION)
	buf.lathe(lying, PackedVector2Array([Vector2(1.25, -0.9), Vector2(1.55, -0.3), Vector2(1.55, 0.3), Vector2(1.25, 0.9)]), 10, _L, false, 20.0)
	buf.set_color(Pal.PAPER)
	for sy: float in [-1.0, 1.0]:
		buf.cylinder(lying * Transform3D(Basis.IDENTITY, Vector3(0, sy * 0.92, 0)), 1.2, 0.06, 10, _L)
	buf.set_color(Pal.GOLD)
	for sy: float in [-1.0, 1.0]:
		buf.cylinder(lying * Transform3D(Basis.IDENTITY, Vector3(0, sy * 0.7, 0)), 1.42, 0.14, 10, _L)
	buf.set_color(Pal.DEEP_RED)
	buf.cylinder(lying * Transform3D(Basis.IDENTITY, Vector3(0, 0.97, 0)), 0.45, 0.04, 8, 0.0)


# The lanterns strung from banner top to banner top (a MultiMesh); the cables go into `buf`.
static func _run_lanterns(buf: ToonBuf, level: Level) -> MultiMeshInstance3D:
	var t := level.track
	var spots := _banner_spots(level)
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var phases := PackedFloat32Array()
	var glows: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.LANTERN_RED, Pal.GOLD_GLOW]
	buf.set_color(Pal.RUBBER)
	for i in spots.size() - 1:
		var a := TaipeiKit.standing(t, spots[i], -(t.half_width_at(spots[i]) + BANNER_OUT)).origin + Vector3(0, 10.3, 0)
		var b := TaipeiKit.standing(t, spots[i + 1], -(t.half_width_at(spots[i + 1]) + BANNER_OUT)).origin + Vector3(0, 10.3, 0)
		var cable := PackedVector3Array()
		for k in 9:
			var q := k / 8.0
			cable.append(a.lerp(b, q) - Vector3(0, 1.3 * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0)), 0))
		buf.tube(cable, 0.03, 3)
		for k: int in [2, 4, 6]:
			xforms.append(Transform3D(Basis.from_scale(Vector3.ONE * 1.5), cable[k]))
			tints.append(glows[(i + (k >> 1)) % glows.size()])
			phases.append(fposmod(i * 0.37 + k * 0.11, 1.0))
	return LevelMat.toon_multimesh("RunLanterns", LandmarkParts.round_lantern_mesh(), LandmarkParts.toon_flicker(0.25, 0.9), xforms, tints, phases)
