class_name StreetProps
extends RefCounted
## The solid, cel-shaded things that belong to the street of Neo Taipei: the start
## gate, the crash cushions at the two noses of the fork, the rail posts, the bollards
## along an open edge and the lanterns of the gate. Each is built into a ToonBuf (or
## returned as a mesh for a MultiMesh) in the frame it is given: x right, y up, -z the
## direction of travel.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE

const GATE_CLEAR := 3.3            ## the gate's columns stand this far outside the road edge (centre line of the column)
const GATE_BEAM_Y := 8.4           ## underside of the name beam: everything across the road is above the corridor (7.5 m)
const GATE_NAME := "NEO TAIPEI"
const GATE_HANZI := "台北"
const START_LAMPS := 5


static func _xf(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


# ---------------------------------------------------------------------------
# the start gate
# ---------------------------------------------------------------------------

## The start gate over the line, a paifang: two columns outside the corridor, a name
## beam with the five start lamps under it, and two tiled roofs, the upper one over a
## plaque with the city's characters. `at` is the road's frame on the line (+z looks
## back at the grid), `half_width` the road's there. Returns where its lanterns hang.
static func gate(buf: ToonBuf, at: Transform3D, half_width: float) -> Array[Transform3D]:
	var col_x := half_width + GATE_CLEAR
	var ground := TaipeiSky.GROUND_Y
	var beam_y := GATE_BEAM_Y
	for sx: float in [-1.0, 1.0]:
		buf.set_color(Pal.STONE)
		buf.frustum(at * _xf(sx * col_x, ground + 0.75, 0), 1.1, 0.9, 1.5, 8)
		buf.set_color(Pal.VERMILION)
		buf.cylinder(at * _xf(sx * col_x, 5.85, 0), 0.6, 10.3, 12)
		buf.set_color(Pal.GOLD)
		buf.cylinder(at * _xf(sx * col_x, 1.05, 0), 0.74, 0.34, 12)
		buf.cylinder(at * _xf(sx * col_x, 7.9, 0), 0.72, 0.3, 12)
		# a bracket towards the grid, for the big lantern
		buf.set_color(Pal.DEEP_RED)
		buf.box(at * _xf(sx * col_x, 7.3, 0.95), Vector3(0.22, 0.22, 1.5), _L)
	var span := col_x * 2.0
	# the name beam: a deep red lintel with a framed dark panel towards the grid
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _xf(0, beam_y + 0.95, 0), Vector3(span + 2.6, 1.9, 1.1), _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * _xf(0, beam_y + 0.95, 0.58), Vector3(11.4, 1.62, 0.1), _L)
	buf.set_color(Pal.NAVY)
	buf.box(at * _xf(0, beam_y + 0.95, 0.63), Vector3(10.9, 1.3, 0.08), _L)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.text(GATE_NAME, at * _xf(0, beam_y + 0.42, 0.69), 1.06, 0.15, StrokeFont.ALIGN_CENTER, 0.12)
	# the start lamps, hanging under the beam
	for k in START_LAMPS:
		var x := (k - (START_LAMPS - 1) * 0.5) * 2.6
		buf.set_color(Pal.RUBBER)
		buf.box(at * _xf(x, beam_y - 0.4, 0.2), Vector3(1.1, 0.8, 0.8), _L)
		buf.set_glow(Pal.NEON_LIME, 5)
		buf.cylinder(at * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, beam_y - 0.4, 0.61)), 0.3, 0.06, 10, _L)
	# brackets, the top beam, the lower roof
	buf.set_color(Pal.GOLD)
	var blocks := int(floor((span + 1.0) / 2.4))
	for k in blocks + 1:
		buf.box(at * _xf(-blocks * 1.2 + k * 2.4, beam_y + 2.1, 0), Vector3(0.7, 0.4, 1.3), _L)
	buf.set_color(Pal.VERMILION)
	buf.box(at * _xf(0, beam_y + 2.7, 0), Vector3(span + 3.6, 0.8, 1.3), _L)
	var roof_y := beam_y + 3.1
	_roof(buf, at * _xf(0, roof_y, 0), col_x + 2.5, 2.7, 2.0)
	# the plaque between the roofs
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _xf(0, roof_y + 2.75, 0), Vector3(8.4, 1.9, 1.3), _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * _xf(0, roof_y + 2.8, 0.68), Vector3(4.3, 1.75, 0.1), _L)
	buf.set_color(Pal.NAVY)
	buf.box(at * _xf(0, roof_y + 2.8, 0.73), Vector3(3.9, 1.4, 0.08), _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	buf.text(GATE_HANZI, at * _xf(0, roof_y + 2.22, 0.79), 1.25, 0.11)
	_roof(buf, at * _xf(0, roof_y + 3.7, 0), 6.4, 2.3, 1.8)
	# lanterns: a row under the eave of the lower roof and a big one at either column
	var hang: Array[Transform3D] = []
	var count := int(floor(span / 2.2))
	for k in count + 1:
		hang.append(at * _xf(-count * 1.1 + k * 2.2, roof_y - 0.05, 2.35))
	# (the cable the row hangs from, tied to the eave at both ends)
	buf.set_color(Pal.RUBBER)
	buf.tube(PackedVector3Array([at * Vector3(-count * 1.1 - 1.4, roof_y + 0.2, 2.6), at * Vector3(-count * 1.1, roof_y - 0.05, 2.35),
			at * Vector3(count * 1.1, roof_y - 0.05, 2.35), at * Vector3(count * 1.1 + 1.4, roof_y + 0.2, 2.6)]), 0.03, 4)
	for sx: float in [-1.0, 1.0]:
		hang.append(at * Transform3D(Basis.from_scale(Vector3.ONE * 1.7), Vector3(sx * col_x, 7.2, 1.6)))
	return hang


# A gabled roof with a sagging slope and rows of round tiles, its ridge along local X.
# The outline of its cross-section is extruded along the ridge.
static func _roof(buf: ToonBuf, xf: Transform3D, half_len: float, half_depth: float, rise: float) -> void:
	var top := PackedVector2Array()
	var steps := 6
	for i in steps + 1:
		var s := float(i) / steps
		top.append(Vector2(s * half_depth, rise * (1.0 - s) * (1.0 - s) + 0.45 * s * s * s))
	var profile := PackedVector2Array()
	for i in range(steps, -1, -1):
		profile.append(Vector2(-top[i].x, top[i].y))
	for i in range(1, steps + 1):
		profile.append(top[i])
	# underside: follows the eave, then flat under the middle
	for i in range(steps, 2, -1):
		profile.append(Vector2(top[i].x, top[i].y - 0.28))
	for i in range(3, steps + 1):
		profile.append(Vector2(-top[i].x, top[i].y - 0.28))
	# the prism's z (extrusion) along the ridge, its x across the roof
	var across := xf * Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3.ZERO)
	buf.set_color(Pal.JADE_ROOF)
	buf.prism(across, profile, half_len * 2.0, _L)
	var rows := int(half_len * 2.0 / 1.25)
	for k in rows + 1:
		var x := -half_len + 0.35 + (half_len * 2.0 - 0.7) * k / rows
		for side: float in [-1.0, 1.0]:
			var pts := PackedVector3Array()
			for i in range(0, steps + 1, 2):
				pts.append(xf * Vector3(x, top[i].y + 0.05, side * top[i].x))
			buf.tube(pts, 0.12, 4, _L)
	# gold trim: the ridge, its two ends and the eaves
	buf.set_color(Pal.GOLD)
	buf.box(xf * _xf(0, rise + 0.12, 0), Vector3(half_len * 2.0 + 0.3, 0.42, 0.5), _L)
	for side: float in [-1.0, 1.0]:
		buf.sphere(xf * _xf(side * (half_len + 0.15), rise + 0.45, 0), 0.42, 4, 8)
		buf.box(xf * _xf(0, top[steps].y - 0.1, side * (half_depth + 0.02)), Vector3(half_len * 2.0 + 0.1, 0.2, 0.16), _L)


## A paper lantern hanging from its origin. The skin is emissive white: a MultiMesh
## tints it per instance (LevelMat.toon_multimesh).
static func lantern_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 5)
	buf.lathe(_xf(0, -0.62, 0), PackedVector2Array([Vector2(0.17, -0.44), Vector2(0.37, -0.3), Vector2(0.47, 0.0),
			Vector2(0.37, 0.3), Vector2(0.17, 0.44)]), 8, _L, false, 15.0)
	buf.set_color(Pal.WOOD_DARK)
	buf.cylinder(_xf(0, -0.14, 0), 0.19, 0.1, 6)
	buf.cylinder(_xf(0, -1.1, 0), 0.19, 0.1, 6)
	buf.box(_xf(0, -0.045, 0), Vector3(0.04, 0.09, 0.04), 0.0)
	buf.set_color(Pal.GOLD)
	buf.box(_xf(0, -1.37, 0), Vector3(0.05, 0.45, 0.05), 0.0)
	return buf.to_mesh()


# ---------------------------------------------------------------------------
# the noses of the fork
# ---------------------------------------------------------------------------

## A crash cushion: sand barrels in a point and, behind them, a board with chevrons
## that send traffic to both sides. `at` stands on the island: +z towards the traffic
## that comes up to it, the board at the origin, the point of the barrels 2.5 m before
## it. 2.6 m wide at the board, 0.9 m at the point.
static func nose(buf: ToonBuf, at: Transform3D) -> void:
	var barrels: Array[Vector2] = [Vector2(0.0, 2.5), Vector2(-0.45, 1.7), Vector2(0.45, 1.7),
			Vector2(-0.88, 0.9), Vector2(0.0, 0.9), Vector2(0.88, 0.9)]
	for b in barrels:
		buf.set_color(Pal.TRUCK_YELLOW)
		buf.cylinder(at * _xf(b.x, 0.5, b.y), 0.4, 1.0, 8)
		buf.set_color(Pal.RUBBER)
		buf.cylinder(at * _xf(b.x, 1.03, b.y), 0.42, 0.08, 8)
		buf.set_glow(Pal.PAPER_GLOW, 2)
		buf.cylinder(at * _xf(b.x, 0.62, b.y), 0.415, 0.2, 8, 0.0, false)
	# the board, on two posts
	buf.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		buf.box(at * _xf(sx * 1.05, 0.9, -0.05), Vector3(0.12, 1.8, 0.12), _L)
	buf.set_color(Pal.TRUCK_YELLOW)
	buf.box(at * _xf(0, 2.05, 0), Vector3(2.6, 1.3, 0.14), _L)
	buf.set_color(Pal.RUBBER)
	buf.box(at * _xf(0, 2.05, 0.06), Vector3(2.36, 1.06, 0.06), _L)
	buf.set_glow(Pal.NEON_ORANGE, 6)
	buf.text("<<", at * _xf(-0.62, 1.68, 0.1), 0.74, 0.14)
	buf.text(">>", at * _xf(0.62, 1.68, 0.1), 0.74, 0.14)


# ---------------------------------------------------------------------------
# things that repeat (MultiMesh meshes)
# ---------------------------------------------------------------------------

## A rail post standing on its origin, RAIL_HEIGHT tall, with a glowing cap that takes
## the tint of its instance.
static func post_mesh(height: float) -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.SLATE)
	var h := 0.09
	var c: Array[Vector3] = [Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]
	for k in 4:
		var a := c[k]
		var b := c[(k + 1) % 4]
		buf.quad(a, b, b + Vector3(0, height, 0), a + Vector3(0, height, 0), 0.0, _L, 0.0, _L)
	buf.set_glow(Color.WHITE, 5)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(0, height + 0.08, 0)), Vector3(0.3, 0.16, 0.3), _L)
	return buf.to_mesh()


## A bollard for an edge without a rail: it stands on a small bracket that reaches
## back to the deck (towards local -x), with a glowing orange head.
static func bollard_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.CONCRETE)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(-0.1, -0.13, 0)), Vector3(0.7, 0.24, 0.5), _L)
	buf.set_color(Pal.RUBBER)
	buf.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0)), 0.15, 0.6, 6)
	buf.set_glow(Pal.NEON_ORANGE, 5)
	buf.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 0.71, 0)), 0.17, 0.22, 6)
	return buf.to_mesh()
