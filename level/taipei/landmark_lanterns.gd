class_name LandmarkLanterns
extends RefCounted
## The sky lanterns of the Lantern Festival (TaipeiLandmarks, node "Lanterns"): a cloud of
## paper lanterns round the barrel roll, and the fields they are launched from.
##
## The road rolls right round between cork_in and cork_out, so its corridor sweeps a whole
## cylinder there: nothing is closer than TUBE to the centre line of that stretch. The
## lanterns (SkyLanterns, one MultiMesh, each with its own tint and its own place in the
## flicker) are densest just outside that tube, where they make a tunnel of lights over
## and beside the road, and thin out upward and to the south, where the sky's own far
## lanterns take over (TaipeiSky.LANTERN_DIR). A few carry a character. On the ground,
## outside the tube on both sides: racks of lanterns waiting, lanterns being filled, a
## small stage, bunting (Fields, one mesh; the waiting lanterns are instances too).

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

const TUBE := 14.5             ## metres from the centre line of the barrel roll that stay empty
const FLYING := 150            ## lanterns in the air
const SHELL := 92              ## of those, how many hang close round the tube
const LOWEST := 3.0            ## lowest and highest lantern above the street
const HIGHEST := 70.0
const FIELD_NEAR := 17.0       ## the launch fields lie this far from the centre line ...
const FIELD_DEEP := 18.0       ## ... and are this deep
## What the lettered lanterns say: peace (two characters), luck, light, moon, sky.
const WORDS: Array[String] = ["平", "安", "吉", "光", "月", "天"]
const STAGE_TEXT := "平安"


## Every text the lanterns carry (the test checks the font has each character).
static func texts() -> PackedStringArray:
	var out := PackedStringArray(WORDS)
	out.append(STAGE_TEXT)
	return out


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Lanterns"
	var t := level.track
	var a := t.pos_at(float(level.features["cork_in"]))
	var b := t.pos_at(float(level.features["cork_out"]))
	var dir := b - a
	dir.y = 0.0
	var length := dir.length()
	dir = dir.normalized()
	# the cloud drifts to the side the sky's lanterns are on
	var drift := TaipeiSky.LANTERN_DIR - dir * TaipeiSky.LANTERN_DIR.dot(dir)
	drift.y = 0.0
	drift = drift.normalized() if drift.length_squared() > 1.0e-4 else dir.cross(Vector3.UP)
	# frame of the stretch: origin at cork_in on the street, X along the road, Y up, Z to
	# its right; `side` is the sign of Z on the drift side
	var xf := Transform3D(Basis(dir, Vector3.UP, dir.cross(Vector3.UP)), Vector3(a.x, 0.0, a.z))
	var side := 1.0 if xf.basis.z.dot(drift) > 0.0 else -1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x1A47E12

	var xforms: Array[Transform3D] = []
	var tints := PackedColorArray()
	var phases := PackedFloat32Array()
	var fields := ToonBuf.new()
	_cloud(xf, length, side, rng, xforms, tints, phases, fields)
	_fields(xf, length, side, rng, xforms, tints, phases, fields)
	root.add_child(fields.to_node("Fields", LandmarkParts.toon()))
	root.add_child(LevelMat.toon_multimesh("SkyLanterns", lantern_mesh(), LandmarkParts.toon_flicker(0.32, 0.6), xforms, tints, phases))
	return root


## A sky lantern, its mouth at the origin and 2 m tall: a tall paper box, wider at the
## shoulder, open underneath, glowing from the flame in its mouth. The paper is emissive
## white, so the instance's tint is the colour of its light.
static func lantern_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 4)
	# (a four-sided lathe has its corners on the axes: turned an eighth, its faces look along X and Z)
	buf.lathe(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3.ZERO), _outline(), 4, _L, true, 30.0, false)
	buf.set_glow(Pal.LANTERN_ORANGE, 6)
	for k in 2:
		var side := Vector3(0.17, 0, 0) if k == 0 else Vector3(0, 0, 0.17)
		buf.quad(Vector3(0, 0.05, 0) - side, Vector3(0, 0.05, 0) + side, Vector3(0, 0.36, 0) + side * 0.5, Vector3(0, 0.36, 0) - side * 0.5)
	return buf.to_mesh()


# the lantern's side, from its mouth to its top: radius (to a corner) and height
static func _outline() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.62, 0.0), Vector2(0.7, 0.14), Vector2(1.14, 1.3), Vector2(1.08, 1.66), Vector2(0.7, 1.94), Vector2(0.0, 2.02)])


# The lanterns in the air. Positions in the stretch's frame: along the road, then out
# from its centre line by `r` at an angle from the drift side (0) over the top (PI / 2).
static func _cloud(xf: Transform3D, length: float, side: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], tints: PackedColorArray,
		phases: PackedFloat32Array, letters: ToonBuf) -> void:
	var glows: Array[Color] = [Pal.PAPER_GLOW, Pal.PAPER_GLOW, Pal.GOLD_GLOW, Pal.GOLD_GLOW, Pal.LANTERN_ORANGE, Pal.LANTERN_ORANGE, Pal.LANTERN_RED]
	var placed := PackedVector3Array()
	var lettered := 0
	var tries := 0
	while placed.size() < FLYING and tries < 6000:
		tries += 1
		var shell := placed.size() < SHELL
		var along := rng.randf_range(-5.0, length + 5.0)
		var r: float
		var angle: float
		if shell:
			r = TUBE + 1.3 + absf(rng.randfn(0.0, 2.6))
			angle = rng.randf_range(0.0, PI)
		else:
			r = TUBE + 6.0 + rng.randf() * rng.randf() * 62.0
			angle = deg_to_rad(8.0 + rng.randf_range(0.0, 1.0) * 112.0)
		var p := Vector3(along, sin(angle) * r, side * cos(angle) * r)
		if p.y < LOWEST or p.y > HIGHEST - 2.2 or absf(p.z) > 66.0:
			continue
		var crowded := false
		for q in placed:
			if q.distance_squared_to(p) < 3.4 * 3.4:
				crowded = true
				break
		if crowded:
			continue
		placed.append(p)
		var size := rng.randf_range(0.8, 1.45) if shell else rng.randf_range(1.0, 1.9)
		var yaw := rng.randf_range(0.0, TAU)
		var lean_to := rng.randf_range(0.0, TAU)
		var lean := Basis(Vector3(cos(lean_to), 0.0, sin(lean_to)), rng.randf_range(0.0, 0.12))
		var tint := glows[rng.randi_range(0, glows.size() - 1)]
		# every fifth lantern of the shell that hangs beside the road carries a character,
		# on the two faces that look up and down the road
		var word := ""
		if shell and placed.size() % 5 == 0 and absf(angle - PI * 0.5) > 0.5 and lettered < WORDS.size() * 3:
			word = WORDS[lettered % WORDS.size()]
			lettered += 1
			yaw = PI * 0.5
			lean = Basis.IDENTITY
			size = 1.45
			tint = Pal.PAPER_GLOW
		var at := xf * Transform3D(lean * Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3.ONE * size), p)
		xforms.append(at)
		tints.append(tint)
		phases.append(rng.randf())
		if not word.is_empty():
			_letter(letters, at, word)


# A character painted on two opposite faces of the lantern at `at` (its +Z and -Z faces).
static func _letter(buf: ToonBuf, at: Transform3D, word: String) -> void:
	var o := _outline()
	# the face between the second and third point of the outline: flat, leaning outward
	var reach := cos(PI * 0.25)
	var low := Vector2(o[1].x * reach, o[1].y)
	var high := Vector2(o[2].x * reach, o[2].y)
	var up := Vector3(0.0, high.y - low.y, high.x - low.x).normalized()
	var normal := Vector3(0.0, -up.z, up.y)
	var mid := Vector3(0.0, (low.y + high.y) * 0.5, (low.x + high.x) * 0.5)
	var height := 0.62
	buf.set_color(Pal.WOOD_DARK)
	for turn: float in [0.0, PI]:
		var face := at * Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * Transform3D(Basis(Vector3.RIGHT, up, normal), mid - up * (height * 0.5) + normal * 0.03)
		buf.text(word, face, height, height * 0.13)


# The launch fields on both sides of the stretch: a paved strip with launch circles,
# racks of waiting lanterns, lanterns being filled, bunting along the road's side, and
# on the drift side a small stage.
static func _fields(xf: Transform3D, length: float, side: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], tints: PackedColorArray,
		phases: PackedFloat32Array, buf: ToonBuf) -> void:
	var ground := TaipeiSky.GROUND_Y
	var waiting := Color(0.5, 0.36, 0.22)
	for sz: float in [-1.0, 1.0]:
		var z0 := sz * FIELD_NEAR
		var z1 := sz * (FIELD_NEAR + FIELD_DEEP)
		var x0 := 6.0
		var x1 := length - 6.0
		# the stage stands at the head of the field on the drift side
		var lead := 24.0 if sz == side else 0.0
		buf.set_color(Pal.ASPHALT_LIGHT)
		buf.quad(xf * Vector3(x0, ground + 0.04, z0), xf * Vector3(x1, ground + 0.04, z0), xf * Vector3(x1, ground + 0.04, z1), xf * Vector3(x0, ground + 0.04, z1),
				_L, _L, _L, _L)
		# launch circles painted on the field, a lantern being filled on every other one
		for k in 6:
			var c := Vector3(lerpf(x0 + 9.0 + lead, x1 - 9.0, k / 5.0), ground + 0.07, sz * (FIELD_NEAR + 5.0))
			buf.set_glow(Pal.ROAD_PAINT, 1)
			LandmarkParts.sector(buf, xf * c, (xf * c).y, 2.2, 2.6, 0.0, TAU, 12, 0.0)
			if k % 2 == 0:
				xforms.append(xf * Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3.ONE * 1.3), Vector3(c.x, ground + 0.5, c.z)))
				tints.append(Pal.GOLD_GLOW)
				phases.append(rng.randf())
		# racks: two trestles and a pole, four lanterns hanging from it by their tops
		for k in 4:
			var c := Vector3(lerpf(x0 + 14.0 + lead, x1 - 14.0, k / 3.0), ground, sz * (FIELD_NEAR + 12.5))
			buf.set_color(Pal.WOOD)
			for e: float in [-1.0, 1.0]:
				for lean: float in [-1.0, 1.0]:
					LandmarkParts.beam(buf, xf * (c + Vector3(e * 3.6, 0.0, lean * 1.1)), xf * (c + Vector3(e * 3.6, 3.5, 0.0)), Vector2(0.14, 0.14), 0.0)
			LandmarkParts.beam(buf, xf * (c + Vector3(-4.0, 3.5, 0.0)), xf * (c + Vector3(4.0, 3.5, 0.0)), Vector2(0.14, 0.14), _L)
			for j in 4:
				xforms.append(xf * Transform3D(Basis.from_scale(Vector3.ONE * 0.95), c + Vector3(-2.7 + j * 1.8, 1.4, 0.0)))
				tints.append(waiting if (j + k) % 3 != 0 else Pal.LANTERN_ORANGE)
				phases.append(rng.randf())
		# bunting along the side of the field that faces the road
		var poles := 7
		for k in poles:
			var px := lerpf(x0, x1, float(k) / (poles - 1))
			buf.set_color(Pal.STEEL)
			buf.cylinder(xf * Transform3D(Basis.IDENTITY, Vector3(px, ground + 3.1, z0)), 0.09, 6.2, 5, _L)
			buf.set_glow(Pal.PAPER_GLOW, 5)
			buf.sphere(xf * Transform3D(Basis.IDENTITY, Vector3(px, ground + 6.45, z0)), 0.32, 3, 6, _L)
			if k == poles - 1:
				break
			var nx := lerpf(x0, x1, float(k + 1) / (poles - 1))
			var flags := 11
			var colours: Array[Color] = [Pal.AWNING_RED, Pal.GOLD, Pal.JADE_ROOF, Pal.PAPER, Pal.AWNING_BLUE]
			var line := PackedVector3Array()
			for j in flags + 1:
				var q := float(j) / flags
				var p := Vector3(lerpf(px, nx, q), ground + 6.0 - 1.5 * (1.0 - (2.0 * q - 1.0) * (2.0 * q - 1.0)), z0)
				line.append(xf * p)
				if j < flags:
					var q2 := float(j + 1) / flags
					var p2 := Vector3(lerpf(px, nx, q2), ground + 6.0 - 1.5 * (1.0 - (2.0 * q2 - 1.0) * (2.0 * q2 - 1.0)), z0)
					buf.set_color(colours[(j + k) % colours.size()])
					buf.tri(xf * p, xf * p2, xf * ((p + p2) * 0.5 + Vector3(0, -0.9, 0)), 0.0, _E, _E)
			buf.set_color(Pal.RUBBER)
			buf.tube(line, 0.03, 3)
	_stage(buf, xf * Transform3D(Basis(Vector3.UP, PI if side > 0.0 else 0.0), Vector3(15.0, ground, side * (FIELD_NEAR + 10.5))))


# The stage: a platform with steps, a red back wall under a jade roof with the festival's
# wish on it, two big lanterns. Its front is the +Z of `at`.
static func _stage(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.WOOD)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.6, 0)), Vector3(12.0, 1.2, 7.0), _L)
	buf.set_color(Pal.WOOD_DARK)
	for k in 3:
		buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 0.2 + k * 0.4, 4.4 - k * 0.45)), Vector3(4.0, 0.4, 0.9), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 3.7, -3.2)), Vector3(11.0, 5.0, 0.4), _L)
	buf.set_color(Pal.VERMILION)
	for sx: float in [-1.0, 1.0]:
		buf.cylinder(at * Transform3D(Basis.IDENTITY, Vector3(sx * 5.6, 3.9, -3.0)), 0.3, 5.4, 8, _L)
	buf.set_color(Pal.JADE_ROOF)
	buf.prism(at * Transform3D(Basis.IDENTITY, Vector3(0, 6.6, -3.0)), PackedVector2Array([Vector2(-7.2, 0.5), Vector2(-6.4, 0.0), Vector2(6.4, 0.0),
			Vector2(7.2, 0.5), Vector2(4.4, 0.75), Vector2(0.0, 1.5), Vector2(-4.4, 0.75)]), 2.6, _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * Transform3D(Basis.IDENTITY, Vector3(0, 6.5, -3.0)), Vector3(12.8, 0.2, 2.8), _L)
	buf.set_glow(Pal.GOLD_GLOW, 4)
	buf.text(STAGE_TEXT, at * Transform3D(Basis.IDENTITY, Vector3(0, 2.6, -2.96)), 2.6)
	for sx: float in [-1.0, 1.0]:
		var hang := at * Transform3D(Basis.IDENTITY, Vector3(sx * 4.4, 5.2, -1.6))
		buf.set_glow(Pal.LANTERN_RED, 4)
		buf.lathe(hang, PackedVector2Array([Vector2(0.3, -0.62), Vector2(0.72, -0.36), Vector2(0.84, 0.0), Vector2(0.72, 0.36), Vector2(0.3, 0.62)]),
				6, _L, false, 15.0)
		buf.set_color(Pal.GOLD)
		buf.cylinder(hang * Transform3D(Basis.IDENTITY, Vector3(0, 0.7, 0)), 0.32, 0.16, 6, _L)
		buf.box(hang * Transform3D(Basis.IDENTITY, Vector3(0, -1.0, 0)), Vector3(0.1, 0.8, 0.1), 0.0)
		buf.box(hang * Transform3D(Basis.IDENTITY, Vector3(0, 1.1, 0)), Vector3(0.06, 0.7, 0.06), 0.0)
