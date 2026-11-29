class_name LandmarkRiver
extends RefCounted
## The river east of the Riverside Sweep and the plaza inside the sweep (TaipeiLandmarks,
## node "River").
##
## Built in the sweep's frame: the origin is the centre of the bend on the street, X
## points out of the bend across the river (east), Z runs down the river (south: from
## river_in to river_out), Y is up. `into` is the sign of Z towards river_in, the end of
## the bend the cars come in by. Parts:
##   Water     the river (1.2 m under the street), and the basin of the plaza's fountain
##   Bank      everything that is built once: the near quay with its promenade and
##             parapet, the pier of the dragon boats, two lit barges with their
##             reflections, the far bank with its pagoda, the arch bridge upstream of
##             the sweep, and the plaza: paving, fountain, benches, the lawn round it
##   Lamps     promenade, plaza, bridge and far-bank lamps (one MultiMesh)
##   Trees     round trees of the plaza and the promenade (tinted: greens, blossom)
##   Pines     the trees of the far bank
##   Houses    the small lit houses of the far bank (walls tinted)
##   Boats     the moored dragon boats (hulls tinted)
##   Lanterns  the lantern strings of the plaza (flickering)
## Outside the bend everything stands at least 5 m beyond the road's edge; inside it the
## plaza keeps to the half of the infield east of the bend's centre (the other half is
## the market's and the city's ground) and at least 10 m from the banked road's edge.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

const WATER_Y := -1.2          ## the river's surface (the street is y = 0)
const QUAY_Y := -0.3           ## the promenade and the far bank
const BANK := 22.0             ## the water begins this far outside the bend's centre line
const WIDTH := 122.0           ## of the water
const UPSTREAM := 440.0        ## the river is drawn this far beyond the bend's centre towards river_in ...
const DOWNSTREAM := 400.0      ## ... and this far the other way
const DRESSED := 290.0         ## lamps, trees and houses stand within this distance of the bend's centre
## The river fades into the night's haze between these distances from the camera, so its
## two ends are never seen (the landmarks' own haze is much slower).
const HAZE_START := 170.0
const HAZE_END := 620.0
const BRIDGE_AT := 160.0       ## the arch bridge crosses this far upstream of the bend's centre
const BRIDGE_DECK := 7.6       ## height of its deck
const PLAZA_OUT := 27.0        ## the plaza's centre, east of the bend's centre
const PLAZA := 30.0            ## its radius
const INFIELD := 61.5          ## the lawn reaches this far from the bend's centre
const BRIDGE_NAME := "水門"


## Every text the river's side of the city carries (the test checks the font has each character).
static func texts() -> PackedStringArray:
	return PackedStringArray([BRIDGE_NAME])


## The sweep's frame (see above), its radius, and the sign of Z towards river_in:
## {xf: Transform3D, radius: float, into: float}.
static func frame(level: Level) -> Dictionary:
	var t := level.track
	var a := t.pos_at(float(level.features["river_in"]))
	var b := t.pos_at(float(level.features["river_out"]))
	var apex := t.pos_at((float(level.features["river_in"]) + float(level.features["river_out"])) * 0.5)
	var centre := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
	var out := Vector3(apex.x - centre.x, 0.0, apex.z - centre.z)
	var chord := Vector3(b.x - a.x, 0.0, b.z - a.z)
	# straight out of the bend: square to the line from river_in to river_out
	out = (out - chord * (out.dot(chord) / chord.length_squared())).normalized()
	var xf := Transform3D(Basis(out, Vector3.UP, out.cross(Vector3.UP)), centre)
	return {"xf": xf, "radius": chord.length() * 0.5, "into": -1.0 if xf.basis.z.dot(chord) > 0.0 else 1.0}


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "River"
	var fr := frame(level)
	var xf: Transform3D = fr["xf"]
	var radius: float = fr["radius"]
	var into: float = fr["into"]
	var near := radius + BANK              # x of the near bank
	var far := near + WIDTH                # x of the far bank
	var z0 := minf(into * UPSTREAM, -into * DOWNSTREAM)
	var z1 := maxf(into * UPSTREAM, -into * DOWNSTREAM)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x71BE5

	var water := ToonBuf.new()
	var bank := ToonBuf.new()
	var lamps: Array[Transform3D] = []
	var trees: Array[Transform3D] = []
	var tree_tints := PackedColorArray()

	water.quad(xf * Vector3(near, WATER_Y, z0), xf * Vector3(far, WATER_Y, z0), xf * Vector3(far, WATER_Y, z1), xf * Vector3(near, WATER_Y, z1))
	_near_bank(bank, xf, radius, near, z0, z1, into, lamps, trees, tree_tints)
	_far_bank(bank, xf, far, z0, z1, into, lamps)
	_bridge(bank, xf, near, far, into * BRIDGE_AT, lamps)
	_barge(bank, xf, Transform3D(Basis(Vector3.UP, 0.08), Vector3(near + 48.0, WATER_Y, into * 62.0)))
	_barge(bank, xf, Transform3D(Basis(Vector3.UP, PI - 0.12), Vector3(near + 84.0, WATER_Y, -into * 118.0)))
	_plaza(bank, water, xf, lamps, trees, tree_tints)

	root.add_child(water.to_node("Water", LevelMat.toon_haze(LandmarkParts.water(5.0, Vector2(0.1, 0.5)), HAZE_START, HAZE_END)))
	root.add_child(bank.to_node("Bank", LevelMat.toon_haze(LandmarkParts.toon(), HAZE_START, HAZE_END)))
	root.add_child(LevelMat.toon_multimesh("Lamps", LandmarkParts.lamp_mesh(), LandmarkParts.toon(), lamps))
	root.add_child(LevelMat.toon_multimesh("Trees", LandmarkParts.round_tree_mesh(), LandmarkParts.toon(), trees, tree_tints))
	root.add_child(_pines(xf, far, rng))
	root.add_child(_houses(xf, far, into, rng))
	root.add_child(_boats(bank, xf, near, -into * 52.0))
	root.add_child(_plaza_lanterns(bank, xf))
	return root


# ---------------------------------------------------------------------------
# the banks
# ---------------------------------------------------------------------------

# The near bank: the quay wall, a promenade of stone slabs with a parapet on the water's
# side, lamps along it, and trees where the road is far enough away.
static func _near_bank(buf: ToonBuf, xf: Transform3D, radius: float, near: float, z0: float, z1: float, into: float,
		lamps: Array[Transform3D], trees: Array[Transform3D], tree_tints: PackedColorArray) -> void:
	var land := radius + 14.0
	var slabs := int(ceil((z1 - z0) / 12.0))
	for i in slabs:
		var a := lerpf(z0, z1, float(i) / slabs)
		var b := lerpf(z0, z1, float(i + 1) / slabs)
		buf.set_color(Pal.CONCRETE if i % 2 == 0 else Pal.SLATE)
		buf.quad(xf * Vector3(land, QUAY_Y, a), xf * Vector3(near, QUAY_Y, a), xf * Vector3(near, QUAY_Y, b), xf * Vector3(land, QUAY_Y, b),
				_L + _D, 0.0, _L + _D, _L)
	buf.set_color(Pal.STONE)
	buf.quad(xf * Vector3(near, QUAY_Y, z0), xf * Vector3(near, QUAY_Y, z1), xf * Vector3(near, WATER_Y, z1), xf * Vector3(near, WATER_Y, z0), _L, _L, _L, _L)
	buf.quad(xf * Vector3(land, QUAY_Y, z0), xf * Vector3(land, QUAY_Y, z1), xf * Vector3(land, TaipeiSky.GROUND_Y, z1), xf * Vector3(land, TaipeiSky.GROUND_Y, z0), _L, _L, _L, _L)
	buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(near - 0.35, QUAY_Y + 0.45, (z0 + z1) * 0.5)), Vector3(0.5, 0.9, z1 - z0), _L)
	buf.set_color(Pal.GOLD)
	buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(near - 0.35, QUAY_Y + 0.95, (z0 + z1) * 0.5)), Vector3(0.62, 0.1, z1 - z0), 0.0)
	var z := -DRESSED + 7.0
	var k := 0
	while z < DRESSED:
		lamps.append(xf * Transform3D(Basis.IDENTITY, Vector3(near - 1.3, QUAY_Y, z)))
		# trees stand on the land side, away from the bend (they would hide the river) and
		# clear of the bridge's ramp
		if k % 2 == 0 and absf(z) > radius + 26.0 and absf(z - into * BRIDGE_AT) > 14.0:
			trees.append(xf * Transform3D(Basis(Vector3.UP, k * 1.7) * Basis.from_scale(Vector3.ONE * (1.0 + 0.12 * (k % 3))), Vector3(land + 1.8, QUAY_Y, z + 6.0)))
			tree_tints.append([Pal.FOLIAGE, Pal.FOLIAGE_LIGHT, Pal.FOLIAGE, Pal.BLOSSOM][(k >> 1) % 4])
		z += 22.0
		k += 1


# The far bank: a low quay, a strip of lawn, lamps along the water, and opposite the
# way into the bend a pagoda.
static func _far_bank(buf: ToonBuf, xf: Transform3D, far: float, z0: float, z1: float, into: float, lamps: Array[Transform3D]) -> void:
	buf.set_color(Pal.STONE)
	buf.quad(xf * Vector3(far, WATER_Y, z0), xf * Vector3(far, WATER_Y, z1), xf * Vector3(far, QUAY_Y + 0.4, z1), xf * Vector3(far, QUAY_Y + 0.4, z0), _L, _L, _L, _L)
	buf.quad(xf * Vector3(far, QUAY_Y + 0.4, z0), xf * Vector3(far, QUAY_Y + 0.4, z1), xf * Vector3(far + 5.0, QUAY_Y + 0.4, z1), xf * Vector3(far + 5.0, QUAY_Y + 0.4, z0),
			_L, _L, _L, _L)
	buf.set_color(Pal.GRASS)
	buf.quad(xf * Vector3(far + 5.0, QUAY_Y + 0.4, z0), xf * Vector3(far + 5.0, QUAY_Y + 0.4, z1), xf * Vector3(far + 84.0, QUAY_Y + 0.4, z1), xf * Vector3(far + 84.0, QUAY_Y + 0.4, z0),
			0.0, _L, _L, _L)
	var z := -DRESSED + 14.0
	while z < DRESSED:
		lamps.append(xf * Transform3D(Basis.IDENTITY, Vector3(far + 2.5, QUAY_Y + 0.4, z)))
		z += 30.0
	_pagoda(buf, xf * Transform3D(Basis.IDENTITY, Vector3(far + 22.0, QUAY_Y + 0.4, into * 80.0)))


# A three-storey pagoda, about 27 m tall: cream walls with lit openings, jade roofs with
# gold hips, a gold finial.
static func _pagoda(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.STONE)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.6, 0)), Vector3(15.0, 1.2, 15.0), _L)
	var y := 1.2
	for k in 3:
		var half := 5.2 - k * 1.1
		var tall := 5.6 - k * 0.5
		buf.set_color(Pal.CREAM_WALL)
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, y + tall * 0.5, 0)), Vector3(half * 2.0, tall, half * 2.0), _L)
		buf.set_glow(Pal.WINDOW_WARM, 3)
		for q in 4:
			var face := at * Transform3D(Basis(Vector3.UP, PI * 0.5 * q), Vector3(0, y + tall * 0.5, 0))
			buf.box(face * Transform3D(Basis.IDENTITY, Vector3(0, -0.2, half + 0.04)), Vector3(half * 0.9, tall * 0.6, 0.08), _L)
		buf.set_color(Pal.VERMILION)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				buf.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(sx * half, y + tall * 0.5, sz * half)), 0.34, tall, 6, _L)
		y += tall
		var reach := (half + 2.6) * sqrt(2.0)
		var roof := at * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, y, 0))
		var outline := PackedVector2Array([Vector2(reach * 0.9, 0.0), Vector2(reach, 0.7), Vector2(reach * 0.84, 0.56), Vector2(reach * 0.6, 1.3),
				Vector2(reach * 0.44, 2.4)])
		if k == 2:
			outline.append(Vector2(reach * 0.2, 4.4))
			outline.append(Vector2(0.0, 5.2))
		buf.set_color(Pal.JADE_ROOF)
		buf.lathe(roof, outline, 4, _L, true)
		buf.set_color(Pal.GOLD)
		for q in 4:
			var a := PI * 0.5 * q
			var hip := PackedVector3Array()
			for i in range(1, outline.size()):
				hip.append(roof * Vector3(cos(a) * outline[i].x, outline[i].y + 0.08, sin(a) * outline[i].x))
			buf.tube(hip, 0.2, 4, _L)
		y += 2.2
	buf.set_color(Pal.GOLD)
	buf.lathe(at * Transform3D(Basis.IDENTITY, Vector3(0, y + 2.6, 0)), PackedVector2Array([Vector2(0.6, 0.0), Vector2(0.5, 0.4), Vector2(0.2, 0.8),
			Vector2(0.42, 1.4), Vector2(0.16, 2.0), Vector2(0.0, 4.2)]), 6, _L)


static func _pines(xf: Transform3D, far: float, rng: RandomNumberGenerator) -> MultiMeshInstance3D:
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	for i in 34:
		var z := lerpf(-DRESSED, DRESSED, (i + rng.randf()) / 34.0)
		var x := far + 36.0 + rng.randf() * 40.0
		xforms.append(xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * rng.randf_range(1.2, 2.0)), Vector3(x, QUAY_Y + 0.4, z)))
		tints.append(Pal.FOLIAGE_DARK if i % 3 != 0 else Pal.FOLIAGE)
	return LevelMat.toon_multimesh("Pines", LandmarkParts.pine_mesh(), LandmarkParts.toon(), xforms, tints)


# The houses of the far bank: one mesh (white walls, tinted per house), fronts to the river.
static func _houses(xf: Transform3D, far: float, into: float, rng: RandomNumberGenerator) -> MultiMeshInstance3D:
	var buf := ToonBuf.new()
	buf.set_color(Color.WHITE)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(0, 3.0, 0)), Vector3(8.0, 6.0, 6.0), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.prism(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 6.0, 0)), PackedVector2Array([Vector2(-3.7, 0.0), Vector2(3.7, 0.0), Vector2(0.0, 2.6)]), 8.8, _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	for k in 3:
		buf.box(Transform3D(Basis.IDENTITY, Vector3(-2.5 + k * 2.5, 4.3, 3.02)), Vector3(1.5, 1.5, 0.06), _L)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(2.4, 1.6, 3.02)), Vector3(1.7, 1.9, 0.06), _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(-1.4, 1.2, 3.03)), Vector3(1.3, 2.4, 0.06), _L)
	var walls: Array[Color] = [Pal.CREAM_WALL, Pal.PAPER, LandmarkParts.PASTEL_PEACH, Pal.CREAM_WALL, LandmarkParts.PASTEL_MINT, Pal.KERB_WHITE]
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var count := 22
	for i in count:
		var z := lerpf(-DRESSED, DRESSED, (i + 0.5) / count) + rng.randf_range(-3.0, 3.0)
		if absf(z - into * 80.0) < 14.0:
			continue          # the pagoda stands here
		var x := far + 16.0 + rng.randf() * 12.0
		# fronts (+Z of the mesh) towards the river: -X of the frame
		xforms.append(xf * Transform3D(Basis(Vector3.UP, -PI * 0.5 + rng.randf_range(-0.2, 0.2)) * Basis.from_scale(Vector3.ONE * rng.randf_range(1.0, 1.35)),
				Vector3(x, QUAY_Y + 0.4, z)))
		tints.append(walls[i % walls.size()])
	return LevelMat.toon_multimesh("Houses", buf.to_mesh(), LandmarkParts.toon(), xforms, tints)


# ---------------------------------------------------------------------------
# the bridge
# ---------------------------------------------------------------------------

# An arch bridge across the river at z: a ramp up from the near bank, three vermilion
# arches over the water with hangers down to the deck and lines of light along them, a
# ramp down on the far bank. It is scenery: it carries no road of the lap.
static func _bridge(buf: ToonBuf, xf: Transform3D, near: float, far: float, z: float, lamps: Array[Transform3D]) -> void:
	var ground := TaipeiSky.GROUND_Y
	var at := xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, z))
	var x0 := near - 8.0
	var x1 := far + 8.0
	var wide := 9.0
	# ramps and deck
	buf.set_color(Pal.CONCRETE)
	buf.prism(at, PackedVector2Array([Vector2(x0 - 54.0, ground), Vector2(x0, ground), Vector2(x0, BRIDGE_DECK), Vector2(x0 - 4.0, BRIDGE_DECK)]), wide, _L)
	buf.prism(at, PackedVector2Array([Vector2(x1, ground), Vector2(x1 + 54.0, ground), Vector2(x1 + 4.0, BRIDGE_DECK), Vector2(x1, BRIDGE_DECK)]), wide, _L)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3((x0 + x1) * 0.5, BRIDGE_DECK - 0.5, 0)), Vector3(x1 - x0, 1.0, wide), _L)
	buf.set_color(Pal.ASPHALT)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3((x0 + x1) * 0.5, BRIDGE_DECK + 0.03, 0)), Vector3(x1 - x0 + 8.0, 0.06, wide - 1.6), 0.0)
	buf.set_glow(Pal.GOLD_GLOW, 3)
	for sz: float in [-1.0, 1.0]:
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3((x0 + x1) * 0.5, BRIDGE_DECK - 0.2, sz * (wide * 0.5 + 0.06))), Vector3(x1 - x0, 0.22, 0.1), 0.0)
	# piers in the water, a stone lantern on each. The two at the banks stand in the water
	# before the quay: the near quay has only the city's ground under it, and nothing may
	# reach below that.
	var spans := 3
	for k in spans + 1:
		var px := clampf(lerpf(near, far, float(k) / spans), near + 1.4, far - 1.4)
		buf.set_color(Pal.STONE)
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3(px, (WATER_Y + BRIDGE_DECK - 1.0) * 0.5, 0)), Vector3(3.4, BRIDGE_DECK - 1.0 - WATER_Y, wide + 2.4), _L)
		for sz: float in [-1.0, 1.0]:
			buf.set_color(Pal.STONE)
			buf.box(at * Transform3D(Basis.IDENTITY, Vector3(px, BRIDGE_DECK + 1.0, sz * (wide * 0.5 + 0.7))), Vector3(1.6, 2.0, 1.4), _L)
			buf.set_glow(Pal.PAPER_GLOW, 5)
			buf.box(at * Transform3D(Basis.IDENTITY, Vector3(px, BRIDGE_DECK + 2.6, sz * (wide * 0.5 + 0.7))), Vector3(1.3, 1.2, 1.2), _L)
			buf.set_color(Pal.JADE_ROOF)
			buf.cone(at * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(px, BRIDGE_DECK + 3.8, sz * (wide * 0.5 + 0.7))), 1.5, 1.2, 4, _L, true)
			# (its reflection is drawn out towards the city: the pier at the near bank has no water there)
			if k > 0:
				_streak(buf, xf, px, z + sz * (wide * 0.5 + 0.7), Pal.PAPER_GLOW)
	# the arches
	for k in spans:
		var a := lerpf(near, far, float(k) / spans)
		var b := lerpf(near, far, float(k + 1) / spans)
		var rise := 15.0
		var steps := 12
		var outline := PackedVector2Array()
		for i in steps + 1:
			var q := float(i) / steps
			outline.append(Vector2(lerpf(a, b, q), BRIDGE_DECK - 0.6 + (rise + 0.6) * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0))))
		for i in range(steps, -1, -1):
			var q := float(i) / steps
			outline.append(Vector2(lerpf(a + 1.2, b - 1.2, q), BRIDGE_DECK - 1.0 + (rise - 0.2) * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0))))
		for sz: float in [-1.0, 1.0]:
			var rib := at * Transform3D(Basis.IDENTITY, Vector3(0, 0, sz * (wide * 0.5 + 0.2)))
			buf.set_color(Pal.VERMILION)
			buf.prism(rib, outline, 0.8, _L)
			# a line of light along the top of the rib
			var line := PackedVector3Array()
			for i in steps + 1:
				line.append(rib * Vector3(outline[i].x, outline[i].y + 0.16, 0.0))
			buf.set_glow(Pal.LANTERN_ORANGE, 6)
			buf.tube(line, 0.13, 4)
			buf.set_color(Pal.KERB_WHITE)
			for i in range(2, steps - 1):
				var q := float(i) / steps
				var hx := lerpf(a, b, q)
				var top := BRIDGE_DECK - 1.0 + (rise - 0.2) * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0))
				buf.box(rib * Transform3D(Basis.IDENTITY, Vector3(hx, (BRIDGE_DECK + top) * 0.5, 0.0)), Vector3(0.18, top - BRIDGE_DECK, 0.18), 0.0)
		buf.set_color(Pal.DEEP_RED)
		for q: float in [0.3, 0.5, 0.7]:
			var top := BRIDGE_DECK - 0.8 + rise * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0))
			buf.box(at * Transform3D(Basis.IDENTITY, Vector3(lerpf(a, b, q), top, 0.0)), Vector3(0.5, 0.5, wide + 0.4), _L)
		lamps.append(at * Transform3D(Basis.IDENTITY, Vector3((a + b) * 0.5, BRIDGE_DECK, -wide * 0.5 + 0.5)))
		lamps.append(at * Transform3D(Basis.IDENTITY, Vector3((a + b) * 0.5, BRIDGE_DECK, wide * 0.5 - 0.5)))
	# its name over the near ramp, facing the city
	var gate := at * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(x0 - 2.0, BRIDGE_DECK, 0.0))
	buf.set_color(Pal.VERMILION)
	for sx: float in [-1.0, 1.0]:
		buf.cylinder(gate * Transform3D(Basis.IDENTITY, Vector3(sx * (wide * 0.5 - 0.3), 3.6, 0)), 0.36, 7.2, 8, _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(gate * Transform3D(Basis.IDENTITY, Vector3(0, 7.4, 0)), Vector3(wide + 2.4, 0.8, 0.9), _L)
	buf.set_color(Pal.NAVY)
	buf.box(gate * Transform3D(Basis.IDENTITY, Vector3(0, 5.7, 0.2)), Vector3(5.6, 2.4, 0.3), _L)
	buf.set_glow(Pal.GOLD_GLOW, 4)
	buf.text(BRIDGE_NAME, gate * Transform3D(Basis.IDENTITY, Vector3(0, 4.85, 0.42)), 1.7)


# The reflection of a light on the water: a few short strokes drawn out towards the city,
# where the lap looks at the river from.
static func _streak(buf: ToonBuf, xf: Transform3D, x: float, z: float, glow: Color) -> void:
	buf.set_glow(glow, 2)
	for i in 4:
		var cx := x - 3.0 - i * 2.7
		var half_len := 1.0 - i * 0.14
		var half_wide := 0.42 - i * 0.07
		buf.quad(xf * Vector3(cx - half_len, WATER_Y + 0.15, z - half_wide), xf * Vector3(cx + half_len, WATER_Y + 0.15, z - half_wide),
				xf * Vector3(cx + half_len, WATER_Y + 0.15, z + half_wide), xf * Vector3(cx - half_len, WATER_Y + 0.15, z + half_wide))


# ---------------------------------------------------------------------------
# boats
# ---------------------------------------------------------------------------

# A lit river barge at `where` in the sweep's frame (on the water, bow to its +Z): a dark
# hull, a cabin with lit windows under a jade canopy, strings of lanterns along its
# eaves, their reflections.
static func _barge(buf: ToonBuf, xf: Transform3D, where: Transform3D) -> void:
	var at := xf * where
	var side_view := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)
	buf.set_color(Pal.NAVY)
	buf.prism(at * side_view, PackedVector2Array([Vector2(-13.0, 1.5), Vector2(-12.0, 0.0), Vector2(11.0, 0.0), Vector2(14.0, 1.9), Vector2(12.6, 1.9),
			Vector2(-12.4, 1.5)]), 7.4, _L)
	buf.set_color(Pal.KERB_RED)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.22, -0.5)), Vector3(7.5, 0.44, 23.2), 0.0)
	buf.set_color(Pal.WOOD)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 1.55, -0.2)), Vector3(7.0, 0.14, 24.6), _L)
	buf.set_color(Pal.CREAM_WALL)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 3.1, -1.5)), Vector3(4.6, 3.0, 13.0), _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	for sx: float in [-1.0, 1.0]:
		for k in 5:
			buf.box(at * Transform3D(Basis.IDENTITY, Vector3(sx * 2.32, 3.3, -6.3 + k * 2.4)), Vector3(0.06, 1.3, 1.7), _L)
	buf.set_color(Pal.JADE_ROOF)
	buf.prism(at * Transform3D(Basis.IDENTITY, Vector3(0, 4.6, -1.5)), PackedVector2Array([Vector2(-3.8, 0.35), Vector2(-3.4, 0.0), Vector2(3.4, 0.0), Vector2(3.8, 0.35),
			Vector2(2.2, 0.5), Vector2(0.0, 1.1), Vector2(-2.2, 0.5)]), 15.0, _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 5.7, -1.5)), Vector3(0.3, 0.3, 15.4), _L)
	# lanterns along both eaves, and a lamp on the bow
	for sx: float in [-1.0, 1.0]:
		for k in 6:
			buf.set_glow(Pal.LANTERN_RED if k % 2 == 0 else Pal.LANTERN_ORANGE, 4)
			buf.sphere(at * Transform3D(Basis.from_scale(Vector3(1, 1.25, 1)), Vector3(sx * 3.7, 4.25, -8.0 + k * 2.6)), 0.34, 3, 5, _L)
	buf.set_color(Pal.STEEL)
	buf.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(0, 3.4, 9.6)), 0.09, 3.4, 5, _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	buf.sphere(at * Transform3D(Basis.IDENTITY, Vector3(0, 5.3, 9.6)), 0.4, 3, 6, _L)
	for k in 3:
		var p := where * Vector3(0.0, 0.0, -6.0 + k * 5.0)
		_streak(buf, xf, p.x - 3.0, p.z, Pal.WINDOW_WARM)


# The dragon boats: a wooden pier out from the near bank at z, and eight boats moored to
# it stern on, four on each side. One mesh, the hull's band tinted per boat.
static func _boats(buf: ToonBuf, xf: Transform3D, near: float, z: float) -> MultiMeshInstance3D:
	# the pier
	buf.set_color(Pal.WOOD)
	buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(near + 18.0, QUAY_Y - 0.1, z)), Vector3(36.0, 0.3, 3.6), _L)
	buf.set_color(Pal.WOOD_DARK)
	for k in 7:
		for sz: float in [-1.0, 1.0]:
			buf.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(near + 3.0 + k * 5.4, (WATER_Y + QUAY_Y) * 0.5 + 0.25, z + sz * 1.6)), 0.2, QUAY_Y - WATER_Y + 0.5, 5, _L)
	buf.set_color(Pal.STEEL)
	buf.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(near + 35.4, QUAY_Y + 2.0, z)), 0.08, 4.0, 5, _L)
	buf.set_glow(Pal.LANTERN_RED, 5)
	buf.sphere(xf * Transform3D(Basis.IDENTITY, Vector3(near + 35.4, QUAY_Y + 4.2, z)), 0.36, 3, 6, _L)
	_streak(buf, xf, near + 35.4, z + 2.4, Pal.LANTERN_RED)

	# one boat, on the water, bow to +Z
	var boat := ToonBuf.new()
	var side_view := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)
	boat.set_color(Pal.WOOD_DARK)
	boat.prism(side_view, PackedVector2Array([Vector2(-6.6, 1.0), Vector2(-5.4, 0.0), Vector2(5.2, 0.0), Vector2(6.6, 1.1), Vector2(5.9, 1.1),
			Vector2(5.0, 0.62), Vector2(-5.1, 0.62), Vector2(-6.0, 1.0)]), 1.5, _L)
	boat.set_color(Color.WHITE)
	for sx: float in [-1.0, 1.0]:
		boat.box(Transform3D(Basis.IDENTITY, Vector3(sx * 0.77, 0.42, 0.0)), Vector3(0.05, 0.3, 10.0), 0.0)
	boat.set_color(Pal.WOOD)
	for k in 5:
		boat.box(Transform3D(Basis.IDENTITY, Vector3(0, 0.6, -3.6 + k * 1.6)), Vector3(1.4, 0.08, 0.3), 0.0)
	# the dragon's head on the bow, its tail on the stern
	boat.set_color(LandmarkParts.EMERALD)
	boat.box(Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, 1.45, 6.3)), Vector3(0.5, 0.5, 1.3), _L)
	boat.box(Transform3D(Basis(Vector3.RIGHT, 0.1), Vector3(0, 1.95, 7.1)), Vector3(0.66, 0.6, 1.1), _L)
	boat.set_color(Pal.VERMILION)
	boat.tri(Vector3(0, 2.25, 6.7), Vector3(0, 2.25, 7.3), Vector3(0, 3.0, 6.3), _E, _E, _E)
	boat.tri(Vector3(0, 1.0, -6.3), Vector3(0, 1.5, -6.6), Vector3(0, 2.6, -7.6), _E, _E, _E)
	boat.set_glow(Pal.GOLD_GLOW, 5)
	for sx: float in [-1.0, 1.0]:
		boat.box(Transform3D(Basis.IDENTITY, Vector3(sx * 0.34, 2.05, 7.4)), Vector3(0.06, 0.2, 0.2), 0.0)
	# the drum behind the head
	boat.set_color(Pal.VERMILION)
	boat.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 4.4)), 0.5, 0.7, 7, _L)
	boat.set_color(Pal.PAPER)
	boat.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 1.37, 4.4)), 0.46, 0.05, 7, 0.0)

	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var bands: Array[Color] = [Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.TRUCK_YELLOW, Pal.FOLIAGE_LIGHT, Pal.TRUCK_MINT, Pal.VERMILION, Pal.BLOSSOM, Pal.GOLD]
	for k in 8:
		var sz := -1.0 if k < 4 else 1.0
		var x := near + 8.0 + (k % 4) * 8.0
		# stern to the pier: the bow (+Z) points away from it
		xforms.append(xf * Transform3D(Basis(Vector3.UP, (PI if sz < 0.0 else 0.0) + (k % 3 - 1) * 0.06), Vector3(x, WATER_Y, z + sz * 9.0)))
		tints.append(bands[k])
	return LevelMat.toon_multimesh("Boats", boat.to_mesh(), LandmarkParts.toon(), xforms, tints)


# ---------------------------------------------------------------------------
# the plaza
# ---------------------------------------------------------------------------

# Inside the bend: a round plaza (paving in rings and a sunburst, a fountain in the
# middle, benches, a ring of trees) and the lawn round it, edged with low lights that
# trace the inside of the bend.
static func _plaza(buf: ToonBuf, water: ToonBuf, xf: Transform3D, lamps: Array[Transform3D], trees: Array[Transform3D], tree_tints: PackedColorArray) -> void:
	var ground := TaipeiSky.GROUND_Y
	var top := ground + 0.12                       # the paving
	var c := xf * Vector3(PLAZA_OUT, 0.0, 0.0)     # world centre of the plaza (sector() works in world axes)
	# the lawn: from the plaza out to the edge of the infield, east of the bend's centre
	buf.set_color(Pal.GRASS)
	var steps := 48
	var rim := PackedVector3Array()
	var edge := PackedVector3Array()
	for i in steps + 1:
		var a := TAU * i / steps
		var d := Vector3(cos(a), 0.0, sin(a))
		# how far the infield reaches from the plaza's centre this way: to the circle of
		# INFIELD about the bend's centre, or to the line x = -5 if that comes first
		var reach := -PLAZA_OUT * d.x + sqrt(maxf(INFIELD * INFIELD - PLAZA_OUT * PLAZA_OUT * (1.0 - d.x * d.x), 0.0))
		if d.x < -1.0e-3:
			reach = minf(reach, (PLAZA_OUT + 5.0) / -d.x)
		rim.append(xf * (Vector3(PLAZA_OUT, ground + 0.05, 0.0) + d * PLAZA))
		edge.append(xf * (Vector3(PLAZA_OUT, ground + 0.05, 0.0) + d * maxf(reach, PLAZA)))
	for i in steps:
		buf.quad(rim[i], edge[i], edge[i + 1], rim[i + 1], 0.0, _L, 0.0, 0.0)
	# low lights along the edge of the lawn where it follows the road
	for i in steps:
		var local := xf.affine_inverse() * edge[i]
		if Vector2(local.x, local.z).length() > INFIELD - 0.6:
			buf.set_glow(Pal.GOLD_GLOW, 4)
			buf.box(Transform3D(Basis.IDENTITY, edge[i] + Vector3(0, 0.2, 0)), Vector3(0.4, 0.4, 0.4), _L)
	# paving: an outer ring, the tree ring in grass, a sunburst, an inner ring
	buf.set_color(Pal.KERB_RED)
	LandmarkParts.sector(buf, c, top, PLAZA - 0.6, PLAZA, 0.0, TAU, 48, _L)
	buf.set_color(Pal.CONCRETE)
	LandmarkParts.sector(buf, c, top, 26.0, PLAZA - 0.6, 0.0, TAU, 48, _L)
	buf.set_color(Pal.FOLIAGE_DARK)
	LandmarkParts.sector(buf, c, top, 22.0, 26.0, 0.0, TAU, 48, _L)
	for i in 24:
		buf.set_color(Pal.STONE if i % 2 == 0 else Pal.SLATE)
		LandmarkParts.sector(buf, c, top, 13.0, 22.0, TAU * i / 24.0, TAU * (i + 1) / 24.0, 2, _L, _L + _D)
	buf.set_color(Pal.CONCRETE)
	LandmarkParts.sector(buf, c, top, 9.2, 13.0, 0.0, TAU, 32, _L)
	# lights set in the paving: a ring round the fountain and one at the trees
	for i in 24:
		var a := TAU * (i + 0.5) / 24.0
		var d := Vector3(cos(a), 0.0, sin(a))
		buf.set_glow(Pal.GOLD_GLOW, 4)
		buf.box(Transform3D(Basis.IDENTITY, c + d * 13.0 + Vector3(0, top + 0.12, 0)), Vector3(0.36, 0.24, 0.36), _L)
		if i % 2 == 0:
			buf.set_glow(Pal.NEON_CYAN, 4)
			buf.box(Transform3D(Basis.IDENTITY, c + d * 21.4 + Vector3(0, top + 0.12, 0)), Vector3(0.36, 0.24, 0.36), _L)
	# benches, facing the fountain
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var seat := Transform3D(Basis(Vector3.UP.cross(d), Vector3.UP, d), c + d * 17.0 + Vector3(0, top, 0))
		buf.set_color(Pal.WOOD)
		buf.box(seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), Vector3(3.2, 0.14, 0.9), _L)
		buf.box(seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.95, 0.45)), Vector3(3.2, 0.6, 0.12), _L)
		buf.set_color(Pal.STONE)
		for sx: float in [-1.0, 1.0]:
			buf.box(seat * Transform3D(Basis.IDENTITY, Vector3(sx * 1.3, 0.22, 0)), Vector3(0.3, 0.44, 0.8), _L)
	# trees on the ring, lamps outside it
	for i in 12:
		var a := TAU * i / 12.0
		var d := Vector3(cos(a), 0.0, sin(a))
		trees.append(Transform3D(Basis(Vector3.UP, a * 2.3) * Basis.from_scale(Vector3.ONE * (1.05 + 0.1 * (i % 2))), c + d * 24.0 + Vector3(0, top, 0)))
		tree_tints.append(Pal.BLOSSOM if i % 3 == 0 else (Pal.FOLIAGE if i % 2 == 0 else Pal.FOLIAGE_LIGHT))
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		lamps.append(Transform3D(Basis.IDENTITY, c + Vector3(cos(a), 0.0, sin(a)) * 28.0 + Vector3(0, top, 0)))
	_fountain(buf, water, Transform3D(Basis.IDENTITY, c + Vector3(0, top, 0)))


# The fountain: a stone basin of water, two bowls on a stem, a moon of light on top,
# jets arching in from the rim and water falling from the bowls (drawn as pale light).
static func _fountain(buf: ToonBuf, water: ToonBuf, at: Transform3D) -> void:
	var c := at.origin
	buf.set_color(Pal.STONE)
	buf.lathe(at, PackedVector2Array([Vector2(7.6, 0.25), Vector2(7.6, 1.05), Vector2(9.0, 1.05), Vector2(9.2, 0.0)]), 20, _L, false, 40.0, false)
	var disc := PackedVector3Array()
	for i in 20:
		var a := TAU * i / 20.0
		disc.append(c + Vector3(cos(a) * 7.65, 0.8, sin(a) * 7.65))
	water.poly(disc, 0.0)
	buf.set_color(Pal.STONE)
	buf.lathe(at, PackedVector2Array([Vector2(1.5, 0.5), Vector2(1.1, 1.2), Vector2(0.7, 3.2), Vector2(3.6, 4.2), Vector2(3.8, 4.7), Vector2(3.2, 4.7),
			Vector2(0.6, 4.3), Vector2(0.5, 6.4), Vector2(2.0, 7.1), Vector2(2.1, 7.5), Vector2(1.7, 7.5), Vector2(0.4, 7.2), Vector2(0.3, 8.6)]), 10, _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	buf.sphere(at * Transform3D(Basis.IDENTITY, Vector3(0, 9.9, 0)), 1.45, 5, 10, _L)
	# falling water: two pale skirts under the bowls
	buf.set_glow(Pal.WINDOW_COOL, 2)
	buf.frustum(at * Transform3D(Basis.IDENTITY, Vector3(0, 2.75, 0)), 4.3, 3.7, 3.9, 10, 0.0, false)
	buf.frustum(at * Transform3D(Basis.IDENTITY, Vector3(0, 5.9, 0)), 2.5, 2.0, 3.2, 10, 0.0, false)
	# jets from the rim
	for i in 10:
		var a := TAU * i / 10.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var jet := PackedVector3Array()
		for k in 7:
			var q := k / 6.0
			jet.append(c + d * lerpf(7.0, 3.3, q) + Vector3(0, 0.85 + 5.6 * q - 2.0 * q * q, 0))
		buf.tube(jet, 0.13, 4)


# The lantern strings of the plaza: from tree to tree round the ring (cables into `buf`).
static func _plaza_lanterns(buf: ToonBuf, xf: Transform3D) -> MultiMeshInstance3D:
	var c := xf * Vector3(PLAZA_OUT, TaipeiSky.GROUND_Y + 0.12, 0.0)
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var phases := PackedFloat32Array()
	var glows: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.PAPER_GLOW, Pal.LANTERN_RED]
	buf.set_color(Pal.RUBBER)
	for i in 12:
		var a := TAU * i / 12.0
		var b := TAU * (i + 1) / 12.0
		var from := c + Vector3(cos(a), 0.0, sin(a)) * 24.0 + Vector3(0, 7.9, 0)
		var to := c + Vector3(cos(b), 0.0, sin(b)) * 24.0 + Vector3(0, 7.9, 0)
		var cable := PackedVector3Array()
		for k in 7:
			var q := k / 6.0
			cable.append(from.lerp(to, q) - Vector3(0, 1.5 * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0)), 0))
		buf.tube(cable, 0.03, 3)
		for k: int in [1, 3, 5]:
			xforms.append(Transform3D(Basis.from_scale(Vector3.ONE * 1.25), cable[k]))
			tints.append(glows[(i + k) % glows.size()])
			phases.append(fposmod(i * 0.29 + k * 0.17, 1.0))
	return LevelMat.toon_multimesh("Lanterns", LandmarkParts.round_lantern_mesh(), LandmarkParts.toon_flicker(0.25, 0.9), xforms, tints, phases)
