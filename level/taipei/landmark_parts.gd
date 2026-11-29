class_name LandmarkParts
extends RefCounted
## Small things the landmarks of Neo Taipei share (TaipeiLandmarks and the landmark_*
## files): materials with the distance haze of the landmarks, beams and arcs, and the
## repeated props (round lanterns, trees, lamp posts) as meshes for LevelMat.toon_multimesh.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## Landmarks are looked at from far away (the towers from the boulevard, 600 m): their
## fills turn to the night's haze slowly, so they still read from there.
const HAZE_START := 260.0
const HAZE_END := 1500.0

## Colours the palette lacks, in its night-tinted family.
const JADE_DARK := Color("#135a55")
const EMERALD := Color("#149a68")
const EMERALD_DARK := Color("#0d6f55")
const IVORY := Color("#c9c3ae")
const PASTEL_PINK := Color("#cc8fb0")
const PASTEL_MINT := Color("#86c9a8")
const PASTEL_BLUE := Color("#7fa9cf")
const PASTEL_YELLOW := Color("#cbb86a")
const PASTEL_LILAC := Color("#a394cc")
const PASTEL_PEACH := Color("#cc9c7c")


## LevelMat.toon() with the landmarks' haze.
static func toon(line_px: float = 1.5) -> ShaderMaterial:
	return LevelMat.toon_haze(LevelMat.toon(LevelMat.INK, 1.0, line_px), HAZE_START, HAZE_END)


## The same with emissive faces that breathe (lanterns, running lights): `amount` 0..1,
## `speed` times a second, each MultiMesh instance at its own phase.
static func toon_flicker(amount: float, speed: float) -> ShaderMaterial:
	var mat := toon()
	mat.set_shader_parameter("flicker_amount", amount)
	mat.set_shader_parameter("flicker_speed", speed)
	return mat


## Flat water (river, pools, basins) with the landmarks' haze.
static func water(pattern_scale: float = 3.0, drift: Vector2 = Vector2(0.35, 0.1)) -> ShaderMaterial:
	return LevelMat.toon_haze(LevelMat.toon_water(Pal.WATER_DEEP, Pal.WATER_LIGHT, Color("#b8e6ff"), 2, pattern_scale, drift),
			HAZE_START, HAZE_END)


## Upright transform at `at`, turned by yaw_deg about Y.
static func at(pos: Vector3, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)


## Straight beam of rectangular section (size.x across, size.y the other way) from a to b.
static func beam(buf: ToonBuf, a: Vector3, b: Vector3, size: Vector2, edge: float = _L, hint: Vector3 = Vector3.UP) -> void:
	var d := b - a
	var length := d.length()
	if length < 1.0e-4:
		return
	var z := d / length
	var x := hint.cross(z)
	if x.length_squared() < 1.0e-6:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x)
	buf.box(Transform3D(Basis(x, y, z), (a + b) * 0.5), Vector3(size.x, size.y, length), edge)


## Points of a circle arc about `centre` in the plane of the unit vectors ax and ay, from
## angle a0 to a1 (radians, measured from ax towards ay), `steps` segments.
static func arc(centre: Vector3, ax: Vector3, ay: Vector3, radius: float, a0: float, a1: float, steps: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		pts.append(centre + ax * (cos(a) * radius) + ay * (sin(a) * radius))
	return pts


## A flat ring sector on the ground plane y = `y`: between radii r0 and r1 and angles a0
## and a1 about `centre`, as `steps` quads, with edge codes for its two arcs and its ends.
static func sector(buf: ToonBuf, centre: Vector3, y: float, r0: float, r1: float, a0: float, a1: float, steps: int,
		arc_edge: float = _L, end_edge: float = 0.0) -> void:
	for i in steps:
		var b0 := lerpf(a0, a1, float(i) / steps)
		var b1 := lerpf(a0, a1, float(i + 1) / steps)
		var d0 := Vector3(cos(b0), 0.0, sin(b0))
		var d1 := Vector3(cos(b1), 0.0, sin(b1))
		var c := Vector3(centre.x, y, centre.z)
		var e0 := end_edge if i == 0 else 0.0
		var e1 := end_edge if i == steps - 1 else 0.0
		if r0 <= 0.001:
			buf.tri(c, c + d0 * r1, c + d1 * r1, e0, arc_edge, e1)
		else:
			buf.quad(c + d0 * r0, c + d0 * r1, c + d1 * r1, c + d1 * r0, e0, arc_edge, e1, arc_edge)


## A round paper lantern hanging from its origin, 1 m across: the skin is emissive white
## (the MultiMesh instance tints it), with a dark cap and a gold tassel.
static func round_lantern_mesh(level: int = 4) -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, level)
	buf.lathe(at(Vector3(0, -0.62, 0)), PackedVector2Array([Vector2(0.22, -0.46), Vector2(0.5, -0.16), Vector2(0.5, 0.16), Vector2(0.22, 0.46)]),
			5, _L, false, 15.0)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(at(Vector3(0, -0.11, 0)), Vector3(0.34, 0.12, 0.34), _L)
	buf.set_color(Pal.GOLD)
	buf.quad(Vector3(-0.05, -1.08, 0), Vector3(0.05, -1.08, 0), Vector3(0.05, -1.6, 0), Vector3(-0.05, -1.6, 0))
	buf.quad(Vector3(0, -1.08, -0.05), Vector3(0, -1.08, 0.05), Vector3(0, -1.6, 0.05), Vector3(0, -1.6, -0.05))
	return buf.to_mesh()


## A round street tree standing on its origin, about 7.5 m tall. The crown is white:
## the MultiMesh instance tints it (a foliage green, a blossom pink).
static func round_tree_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.WOOD)
	buf.frustum(at(Vector3(0, 1.6, 0)), 0.38, 0.24, 3.2, 6)
	buf.set_color(Color.WHITE)
	buf.sphere(at(Vector3(0, 4.9, 0)), 2.6, 4, 7)
	buf.set_color(Pal.FOLIAGE_DARK)
	buf.sphere(at(Vector3(-1.5, 3.9, -0.7), 40.0), 1.6, 3, 6)
	return buf.to_mesh()


## A pine standing on its origin, about 8 m tall (far banks, park edges).
static func pine_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.WOOD_DARK)
	buf.cylinder(at(Vector3(0, 1.0, 0)), 0.26, 2.0, 5)
	buf.set_color(Color.WHITE)
	buf.cone(at(Vector3(0, 3.3, 0)), 2.5, 3.0, 7)
	buf.cone(at(Vector3(0, 5.2, 0), 25.0), 1.9, 2.8, 7)
	buf.cone(at(Vector3(0, 6.9, 0), 50.0), 1.25, 2.4, 7)
	return buf.to_mesh()


## A promenade lamp standing on its origin: a steel post with a paper-glow lantern head.
static func lamp_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.frustum(at(Vector3(0, 0.25, 0)), 0.32, 0.22, 0.5, 4, _L)
	buf.set_color(Pal.STEEL)
	buf.cylinder(at(Vector3(0, 2.5, 0)), 0.09, 4.0, 4, _L, false)
	buf.set_color(Pal.WOOD_DARK)
	buf.cone(at(Vector3(0, 5.42, 0)), 0.5, 0.3, 5, _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	buf.frustum(at(Vector3(0, 4.9, 0)), 0.26, 0.4, 0.75, 5, _L)
	return buf.to_mesh()
