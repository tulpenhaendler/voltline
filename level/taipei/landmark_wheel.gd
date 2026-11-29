class_name LandmarkWheel
extends RefCounted
## The Ferris wheel round the Ferris Loop (TaipeiLandmarks, node "Wheel"): the road's loop
## turns between its two great rims.
##
## Built in the wheel's frame, taken from the loop: the origin is the wheel's hub, X runs
## along the road as it comes in, Y is up, Z is the loop's axis (to the right of the road
## coming in). Parts:
##   Axle      the shaft from one bearing to the other, through the loop
##   Frame     everything else that stands still: the legs of the two bearings, the cradle
##             that holds the road (two rings round the loop and the yokes across them
##             under its deck), the boarding decks under the rims, the ticket booth and
##             its sign
##   Spin      a LandmarkWheelSpin that turns slowly, with
##     Rims       the two rims, RIM_OUT to either side of the middle: outside the road's
##                corridor wherever they are, so they may turn
##     RimLights  the neon on rims and spokes: one MultiMesh of light bars, each with its
##                own colour and its own place in the flicker, so light runs round the wheel
##   Gondolas  one MultiMesh; the spin node keeps every gondola under its pivot
## Where the hub is: the city's ground is drawn by the sky (no geometry, so nothing can be
## hidden under the street). The lowest gondola therefore just clears the boarding deck,
## which puts the hub RADIUS + GONDOLA_DROP above the street: higher than the middle of
## the loop. The axle crosses the loop above its middle, between the middle and the road
## at the top, still out of the corridor's reach (the road's corridor is 7.5 m deep).

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE

const RADIUS := 30.0           ## of the rims (the pivots of the gondolas)
const GONDOLA_DROP := 3.3      ## from a gondola's pivot to its floor
const RIM_OUT := 25.5          ## the rims are this far from the middle of the loop along its axis
const GONDOLA_OUT := 2.0       ## the gondolas hang this far outside their rim
const GONDOLAS := 16           ## on each rim
const SPOKES := 16             ## on each rim
const RIM_SEGMENTS := 32
const CRADLE_OUT := 22.8       ## the rings that hold the loop are this far from its middle
const PERIOD := 100.0          ## seconds for one turn
const DECK_HALF := 17.0        ## half-length of a boarding deck
const DECK_TOP := 0.3          ## its height above the city's ground: the level of the street
const NAME := "月光"
const NAME_LATIN := "FERRIS WHEEL"
const BOOTH := "TICKETS"


## Every text the wheel carries (the test checks the font has each character).
static func texts() -> PackedStringArray:
	return PackedStringArray([NAME, NAME_LATIN, BOOTH])


## The wheel's frame (see above) and where the loop is in it:
## {xf: Transform3D, loop: Vector3 (the middle of the loop, in the frame), loop_radius: float}.
static func frame(level: Level) -> Dictionary:
	var t := level.track
	var s_in := float(level.features["loop_in"])
	var s_out := float(level.features["loop_out"])
	var top := t.pos_at((s_in + s_out) * 0.5)
	var foot := (t.pos_at(s_in) + t.pos_at(s_out)) * 0.5
	var axis := t.right_at(s_in - 8.0)
	axis.y = 0.0
	axis = axis.normalized()
	var along := Vector3.UP.cross(axis)
	var hub_y := TaipeiSky.GROUND_Y + DECK_TOP + 0.3 + GONDOLA_DROP + RADIUS
	return {"xf": Transform3D(Basis(along, Vector3.UP, axis), Vector3(foot.x, hub_y, foot.z)),
			"loop": Vector3(0.0, (top.y + foot.y) * 0.5 - hub_y, 0.0), "loop_radius": (top.y - foot.y) * 0.5}


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Wheel"
	var fr := frame(level)
	var xf: Transform3D = fr["xf"]
	var ground := TaipeiSky.GROUND_Y - xf.origin.y          # the city's ground in the wheel's frame
	var mat := LandmarkParts.toon()

	var axle := ToonBuf.new()
	_axle(axle, xf)
	root.add_child(axle.to_node("Axle", mat))
	var still := ToonBuf.new()
	_bearings(still, xf, ground)
	_cradle(still, xf, fr["loop"], fr["loop_radius"], ground)
	_decks(still, xf, ground)
	_booth(still, xf, ground)
	root.add_child(still.to_node("Frame", mat))

	var spin := LandmarkWheelSpin.new()
	spin.name = "Spin"
	root.add_child(spin)
	var rims := ToonBuf.new()
	_rims(rims)
	spin.add_child(rims.to_node("Rims", mat))
	spin.add_child(_rim_lights())
	var gondolas := _gondolas(xf)
	root.add_child(gondolas)
	spin.setup(xf, gondolas, RADIUS, RIM_OUT + GONDOLA_OUT, GONDOLAS, PERIOD)
	return root


# ---------------------------------------------------------------------------
# what stands still
# ---------------------------------------------------------------------------

# a transform that lays a solid's Y axis along the wheel's axis
static func _across(xf: Transform3D, at: Vector3) -> Transform3D:
	return xf * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), at)


static func _axle(buf: ToonBuf, xf: Transform3D) -> void:
	var half := RIM_OUT + 6.2
	buf.set_color(Pal.KERB_WHITE)
	buf.cylinder(_across(xf, Vector3.ZERO), 0.85, half * 2.0, 10, _L)
	# collars, and rings of light between them: the driver in the loop looks at this shaft
	for k in 7:
		var z := (k - 3) * 6.4
		buf.set_color(Pal.GOLD)
		buf.cylinder(_across(xf, Vector3(0, 0, z)), 1.15, 0.9, 10, _L)
		if k < 6:
			buf.set_glow(Pal.GOLD_GLOW if k % 2 == 0 else Pal.NEON_MAGENTA, 4)
			buf.cylinder(_across(xf, Vector3(0, 0, z + 3.2)), 0.98, 0.5, 10, 0.0)


# The two bearings outside the rims: a pair of legs in the wheel's plane (the A of an
# A-frame), two stays leaning away from the wheel, and a tie.
static func _bearings(buf: ToonBuf, xf: Transform3D, ground: float) -> void:
	for sz: float in [-1.0, 1.0]:
		var z := sz * (RIM_OUT + 5.4)
		var head := Vector3(0, 0, z)
		buf.set_color(Pal.KERB_WHITE)
		for sx: float in [-1.0, 1.0]:
			LandmarkParts.beam(buf, xf * head, xf * Vector3(sx * 15.0, ground, z), Vector2(1.0, 1.0))
			LandmarkParts.beam(buf, xf * head, xf * Vector3(sx * 5.5, ground, z + sz * 9.0), Vector2(0.8, 0.8))
			# feet
			buf.set_color(Pal.CONCRETE)
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * 15.0, ground + 0.4, z)), Vector3(3.0, 0.8, 2.2), _L)
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * 5.5, ground + 0.4, z + sz * 9.0)), Vector3(2.2, 0.8, 2.2), _L)
			buf.set_color(Pal.KERB_WHITE)
		var tie_y := ground * 0.5
		LandmarkParts.beam(buf, xf * Vector3(-7.4, tie_y, z), xf * Vector3(7.4, tie_y, z), Vector2(0.6, 0.6))
		buf.set_color(Pal.GOLD)
		buf.box(xf * Transform3D(Basis.IDENTITY, head), Vector3(3.2, 3.2, 1.8), _L)
		# a line of light down each leg
		buf.set_glow(Pal.NEON_CYAN, 6)
		for sx: float in [-1.0, 1.0]:
			var a := Vector3(sx * 1.2, -1.8, z + sz * 0.56)
			var b := Vector3(sx * 14.6, ground + 0.8, z + sz * 0.56)
			buf.tube(PackedVector3Array([xf * a, xf * b]), 0.13, 4)


# What holds the road: a ring round the loop on either side of the corridor, standing on
# the street, and yokes across from ring to ring under the deck wherever they are clear
# of the road coming in and going out below. `loop`: the middle of the loop.
static func _cradle(buf: ToonBuf, xf: Transform3D, loop: Vector3, loop_r: float, ground: float) -> void:
	var ring_r := loop_r + 2.1
	var yoke_r := loop_r + 1.55
	var floor_y := ground - loop.y               # the city's ground, from the middle of the loop
	# the part of a ring that is above the ground
	var dip := acos(clampf((-floor_y - 0.45) / ring_r, -1.0, 1.0))
	for sz: float in [-1.0, 1.0]:
		var z := sz * CRADLE_OUT
		buf.set_color(Pal.STEEL)
		var pts := PackedVector3Array()
		var steps := 44
		for i in steps + 1:
			var a := -PI * 0.5 + lerpf(dip, TAU - dip, float(i) / steps)
			pts.append(xf * (loop + Vector3(cos(a) * ring_r, sin(a) * ring_r, z)))
		buf.tube(pts, 0.34, 6, _L)
		buf.set_color(Pal.CONCRETE)
		for sx: float in [-1.0, 1.0]:
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * sin(dip) * ring_r, ground + 0.5, z)), Vector3(2.4, 1.0, 1.3), _L)
	# yokes: only where a beam right across is higher than a jump reaches over the street
	var first := acos(clampf((-floor_y - 9.6) / yoke_r, -1.0, 1.0))
	var count := 11
	for i in count:
		var a := -PI * 0.5 + lerpf(first, TAU - first, float(i) / (count - 1))
		var radial := Vector3(cos(a), sin(a), 0.0)
		var c := loop + radial * yoke_r
		var turned := Basis(radial, Vector3(-sin(a), cos(a), 0.0), Vector3(0, 0, 1))
		buf.set_color(Pal.STEEL)
		buf.box(xf * Transform3D(turned, c), Vector3(0.7, 0.7, CRADLE_OUT * 2.0), _L)
		buf.set_color(Pal.GOLD)
		for sz: float in [-1.0, 1.0]:
			buf.box(xf * Transform3D(turned, c + radial * 0.2 + Vector3(0, 0, sz * CRADLE_OUT)), Vector3(1.3, 1.1, 1.0), _L)


# The boarding decks under the two rims: a low deck the gondolas sweep over, lit along
# its edges, with a rail on the side away from the road and a row of lamps.
static func _decks(buf: ToonBuf, xf: Transform3D, ground: float) -> void:
	for sz: float in [-1.0, 1.0]:
		var z0 := sz * (RIM_OUT - 1.5)
		var z1 := sz * (RIM_OUT + GONDOLA_OUT + 2.6)
		var mid := (z0 + z1) * 0.5
		var deep := absf(z1 - z0)
		var top := ground + DECK_TOP
		buf.set_color(Pal.CONCRETE)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, ground + DECK_TOP * 0.5, mid)), Vector3(DECK_HALF * 2.0, DECK_TOP, deep), _L)
		buf.set_color(Pal.ASPHALT_LIGHT)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, top + 0.03, sz * (RIM_OUT + GONDOLA_OUT))), Vector3(DECK_HALF * 2.0 - 1.0, 0.06, 3.0), 0.0)
		buf.set_glow(Pal.GOLD_GLOW, 2)
		for off: float in [-1.75, 1.75]:
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, top + 0.05, sz * (RIM_OUT + GONDOLA_OUT) + off)), Vector3(DECK_HALF * 2.0 - 1.0, 0.1, 0.22), 0.0)
		# rail and lamps along the outer side
		buf.set_color(Pal.STEEL)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, top + 1.05, z1 - sz * 0.2)), Vector3(DECK_HALF * 2.0, 0.1, 0.1), 0.0)
		for k in 9:
			var x := -DECK_HALF + 0.2 + k * (DECK_HALF * 2.0 - 0.4) / 8.0
			buf.set_color(Pal.STEEL)
			buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(x, top + 0.55, z1 - sz * 0.2)), Vector3(0.1, 1.1, 0.1), 0.0)
			if k % 2 == 0:
				buf.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(x, top + 2.0, z1 - sz * 0.2)), 0.07, 4.0, 5, 0.0)
				buf.set_glow(Pal.PAPER_GLOW, 5)
				buf.sphere(xf * Transform3D(Basis.IDENTITY, Vector3(x, top + 4.2, z1 - sz * 0.2)), 0.34, 3, 6, _L)


# The ticket booth beside the road coming in, on a platform that leads to the boarding
# deck, and its sign: the wheel's name under a wheel of neon.
static func _booth(buf: ToonBuf, xf: Transform3D, ground: float) -> void:
	# `at`: on the street beyond the reach of the rim, +Z looking at the cars that come along
	# the road (-X of the wheel's frame), X along the wheel's axis
	var at := xf * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-RADIUS - 6.0, ground, RIM_OUT + 2.6))
	buf.set_color(Pal.CONCRETE)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, -7.4)), Vector3(8.4, 1.0, 20.0), _L)
	for k in 3:
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.17 + k * 0.33, 2.85 + (2 - k) * 0.5)), Vector3(5.0, 0.33, 0.5 + (2 - k) * 1.0), _L)
	buf.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		for k in 5:
			buf.box(at * Transform3D(Basis.IDENTITY, Vector3(sx * 4.0, 1.55, 2.2 - k * 2.4)), Vector3(0.12, 1.1, 0.12), 0.0)
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3(sx * 4.0, 2.1, -2.6)), Vector3(0.12, 0.12, 9.8), 0.0)
	# the booth on the platform: a lit hatch under a striped awning, its name over it
	buf.set_color(Pal.CREAM_WALL)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 2.95, 0.0)), Vector3(4.6, 3.9, 3.6), _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 2.75, 1.83)), Vector3(3.4, 1.3, 0.08), _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 2.02, 2.1)), Vector3(3.8, 0.12, 0.6), _L)
	for k in 6:
		buf.set_color(Pal.AWNING_RED if k % 2 == 0 else Pal.PAPER)
		var x0 := -2.1 + k * 0.7
		buf.quad(at * Vector3(x0, 3.72, 1.8), at * Vector3(x0 + 0.7, 3.72, 1.8), at * Vector3(x0 + 0.7, 3.42, 2.7), at * Vector3(x0, 3.42, 2.7),
				_E, _E if k == 5 else _L, _E, _E if k == 0 else _L)
	buf.set_color(Pal.NAVY)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 4.3, 1.84)), Vector3(4.2, 0.9, 0.1), _L)
	buf.set_glow(Pal.NEON_LIME, 5)
	buf.text(BOOTH, at * Transform3D(Basis.IDENTITY, Vector3(0, 4.02, 1.92)), 0.56)
	buf.set_color(Pal.JADE_ROOF)
	buf.lathe(at * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 4.9, 0)), PackedVector2Array([Vector2(3.5, 0.0), Vector2(4.1, 0.36),
			Vector2(3.3, 0.3), Vector2(1.6, 1.3), Vector2(0.3, 2.2)]), 4, _L, true)
	# the sign: two masts, a board with the name, and over it a wheel drawn in neon
	buf.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		buf.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(sx * 3.4, 7.2, -4.4)), 0.16, 12.4, 6, _L)
	var board := at * Transform3D(Basis.IDENTITY, Vector3(0, 11.2, -4.25))
	buf.set_color(Pal.NAVY)
	buf.box(board * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.15)), Vector3(8.2, 4.6, 0.3), _L)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.text(NAME, board * Transform3D(Basis.IDENTITY, Vector3(0, -0.3, 0.06)), 2.3)
	buf.set_glow(Pal.NEON_CYAN, 6)
	buf.text(NAME_LATIN, board * Transform3D(Basis.IDENTITY, Vector3(0, -1.75, 0.06)), 0.7)
	var hub := board * Vector3(0, 6.3, 0.0)
	var ring := LandmarkParts.arc(hub, board.basis.x, board.basis.y, 3.3, 0.0, TAU, 20)
	ring.resize(20)
	buf.set_glow(Pal.NEON_MAGENTA, 7)
	buf.tube(ring, 0.14, 5, 0.0, true)
	for k in 8:
		var a := TAU * k / 8.0
		var d := board.basis.x * cos(a) + board.basis.y * sin(a)
		buf.set_glow(Pal.NEON_CYAN, 6)
		buf.tube(PackedVector3Array([hub + d * 0.5, hub + d * 3.2]), 0.07, 4)
		buf.set_glow(Pal.GOLD_GLOW, 6)
		buf.box(Transform3D(board.basis, hub + d * 3.75), Vector3(0.55, 0.55, 0.3), 0.0)


# ---------------------------------------------------------------------------
# what turns (in the spin node's own space: the wheel's frame, turned about Z)
# ---------------------------------------------------------------------------

# The two rims: an outer and an inner ring with ties between them, thin spokes, a hub drum.
static func _rims(buf: ToonBuf) -> void:
	var inner := RADIUS - 3.4
	for sz: float in [-1.0, 1.0]:
		var z := sz * RIM_OUT
		buf.set_color(Pal.KERB_WHITE)
		for i in RIM_SEGMENTS:
			var a0 := TAU * i / RIM_SEGMENTS
			var a1 := TAU * (i + 1) / RIM_SEGMENTS
			var d0 := Vector3(cos(a0), sin(a0), 0.0)
			var d1 := Vector3(cos(a1), sin(a1), 0.0)
			var zz := Vector3(0, 0, z)
			LandmarkParts.beam(buf, d0 * RADIUS + zz, d1 * RADIUS + zz, Vector2(0.6, 0.6), _L, Vector3(0, 0, 1))
			LandmarkParts.beam(buf, d0 * inner + zz, d1 * inner + zz, Vector2(0.4, 0.4), _L, Vector3(0, 0, 1))
			LandmarkParts.beam(buf, d0 * inner + zz, d0 * RADIUS + zz, Vector2(0.3, 0.3), 0.0, Vector3(0, 0, 1))
			LandmarkParts.beam(buf, d0 * inner + zz, d1 * RADIUS + zz, Vector2(0.22, 0.22), 0.0, Vector3(0, 0, 1))
		buf.set_color(Pal.STEEL)
		for i in SPOKES:
			var a := TAU * (i + 0.5) / SPOKES
			var d := Vector3(cos(a), sin(a), 0.0)
			for off: float in [-0.5, 0.5]:
				buf.tube(PackedVector3Array([d * 2.2 + Vector3(0, 0, z + off * sz * 2.4), d * inner + Vector3(0, 0, z)]), 0.09, 3)
		buf.set_color(Pal.GOLD)
		buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, z)), 2.6, 2.6, 12, _L)
		buf.set_color(Pal.VERMILION)
		buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, z + sz * 1.4)), 1.7, 0.3, 12, _L)


# The neon of the wheel: bars of light along both rims (on their outer face, so they
# show from the side and edge on) and along every spoke. One bar mesh, a metre long
# along X; the instance stretches it, colours it and gives it its place in the flicker.
static func _rim_lights() -> MultiMeshInstance3D:
	var bar := ToonBuf.new()
	bar.set_glow(Color.WHITE, 6)
	bar.box(Transform3D.IDENTITY, Vector3(1.0, 0.36, 1.0), 0.0)
	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var phases := PackedFloat32Array()
	var rim_cols: Array[Color] = [Pal.NEON_MAGENTA, Pal.NEON_MAGENTA, Pal.NEON_CYAN, Pal.NEON_CYAN, Pal.GOLD_GLOW, Pal.GOLD_GLOW, Pal.NEON_LIME, Pal.NEON_LIME]
	for sz: float in [-1.0, 1.0]:
		var z := sz * RIM_OUT
		for i in RIM_SEGMENTS:
			var a := TAU * (i + 0.5) / RIM_SEGMENTS
			var radial := Vector3(cos(a), sin(a), 0.0)
			var tangent := Vector3(-sin(a), cos(a), 0.0)
			var chord := 2.0 * (RADIUS + 0.5) * sin(PI / RIM_SEGMENTS)
			xforms.append(Transform3D(Basis(tangent * (chord * 0.86), radial, Vector3(0, 0, -0.9)), radial * (RADIUS + 0.45) + Vector3(0, 0, z)))
			tints.append(rim_cols[i % rim_cols.size()])
			# two waves of light run round each rim, the far rim half a wave behind
			phases.append(fposmod(2.0 * i / RIM_SEGMENTS + (0.25 if sz > 0.0 else 0.0), 1.0))
		for i in SPOKES:
			var a := TAU * (i + 0.5) / SPOKES
			var radial := Vector3(cos(a), sin(a), 0.0)
			var tangent := Vector3(-sin(a), cos(a), 0.0)
			var r0 := 3.4
			var r1 := RADIUS - 3.9
			xforms.append(Transform3D(Basis(radial * (r1 - r0), tangent * 1.25, Vector3(0, 0, 0.6)), radial * ((r0 + r1) * 0.5) + Vector3(0, 0, z)))
			tints.append(Pal.PAPER_GLOW if i % 2 == 0 else Pal.NEON_ORANGE)
			phases.append(fposmod(float(i) / SPOKES * 3.0 + (0.5 if sz > 0.0 else 0.0), 1.0))
	return LevelMat.toon_multimesh("RimLights", bar.to_mesh(), LandmarkParts.toon_flicker(0.7, 0.45), xforms, tints, phases)


# The gondolas: one mesh hanging from its origin (the pivot on the rim), the cabin
# white so each instance has its own pastel colour. The spin node places them.
static func _gondolas(xf: Transform3D) -> MultiMeshInstance3D:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STEEL)
	buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -GONDOLA_OUT * 0.5)), 0.16, GONDOLA_OUT, 5, 0.0)
	for sx: float in [-1.0, 1.0]:
		LandmarkParts.beam(buf, Vector3(0, 0, 0), Vector3(sx * 0.95, -0.7, 0), Vector2(0.14, 0.14), 0.0)
	var floor_y := -GONDOLA_DROP
	buf.set_color(Color.WHITE)
	buf.prism(Transform3D(Basis.IDENTITY, Vector3(0, -0.95, 0)), PackedVector2Array([Vector2(-1.45, -0.25), Vector2(1.45, -0.25), Vector2(1.45, 0.0),
			Vector2(1.0, 0.32), Vector2(-1.0, 0.32), Vector2(-1.45, 0.0)]), 2.3, _L)
	buf.prism(Transform3D(Basis.IDENTITY, Vector3(0, floor_y + 0.5, 0)), PackedVector2Array([Vector2(-1.1, -0.5), Vector2(1.1, -0.5), Vector2(1.45, -0.1),
			Vector2(1.45, 0.5), Vector2(-1.45, 0.5), Vector2(-1.45, -0.1)]), 2.3, _L)
	# the windows: a lit band all round
	var band := (-1.2 + floor_y + 1.0) * 0.5
	var band_h := -1.2 - (floor_y + 1.0)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(0, band, 0)), Vector3(2.8, band_h, 2.2), _L)
	buf.set_color(Pal.RUBBER)
	for sx: float in [-1.0, 0.0, 1.0]:
		buf.box(Transform3D(Basis.IDENTITY, Vector3(sx * 1.38, band, 0)), Vector3(0.14, band_h, 2.3), 0.0)
	var count := GONDOLAS * 2
	var xforms := LandmarkWheelSpin.gondola_spots(xf, RADIUS, RIM_OUT + GONDOLA_OUT, GONDOLAS, 0.0)
	var pastel: Array[Color] = [LandmarkParts.PASTEL_PINK, LandmarkParts.PASTEL_MINT, LandmarkParts.PASTEL_YELLOW, LandmarkParts.PASTEL_BLUE,
			LandmarkParts.PASTEL_PEACH, LandmarkParts.PASTEL_LILAC]
	var tints := PackedColorArray()
	for i in count:
		tints.append(pastel[(i + (2 if i >= GONDOLAS else 0)) % pastel.size()])
	return LevelMat.toon_multimesh("Gondolas", buf.to_mesh(), LandmarkParts.toon(), xforms, tints)
