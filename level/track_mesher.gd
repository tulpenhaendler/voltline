class_name TrackMesher
extends RefCounted
## Turns a TrackPath into what the player drives on: the road (a glowing grid on top,
## a ribbed deck underneath so it also reads from below), rails where there are walls,
## an orange hazard band and beacons where there are none, the marked lip and landing
## of every gap, animated boost-pad chevrons, the start line and its gantry.
##
## One quad row per sample interval, so the mesh agrees exactly with
## TrackPath.has_surface() / has_wall().

const RAIL_HEIGHT := 1.2           ## metres, along the road's up
const DECK_DEPTH := 0.5            ## thickness of the road deck
const BAND := 1.0                  ## width of the hazard band on an edge without a rail
const GRID_STEP := 4               ## a cross line every this many samples
const MARK_H := 0.05               ## paint sits this far above the road
const PAD_H := 0.07
const BEACON_STEP := 6.0           ## metres between edge beacons where there is no rail

const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _B := WireBuf.BOLD
const _D := WireBuf.DETAIL

# stroke font for the gantry sign: letter -> strokes on a unit square (x right, y up)
const GLYPHS: Dictionary = {
	"V": [[0.0, 1.0, 0.5, 0.0], [0.5, 0.0, 1.0, 1.0]],
	"O": [[0.0, 0.0, 1.0, 0.0], [1.0, 0.0, 1.0, 1.0], [1.0, 1.0, 0.0, 1.0], [0.0, 1.0, 0.0, 0.0]],
	"L": [[0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]],
	"T": [[0.0, 1.0, 1.0, 1.0], [0.5, 1.0, 0.5, 0.0]],
	"I": [[0.5, 1.0, 0.5, 0.0], [0.15, 1.0, 0.85, 1.0], [0.15, 0.0, 0.85, 0.0]],
	"N": [[0.0, 0.0, 0.0, 1.0], [0.0, 1.0, 1.0, 0.0], [1.0, 0.0, 1.0, 1.0]],
	"E": [[0.0, 0.0, 0.0, 1.0], [0.0, 1.0, 1.0, 1.0], [0.0, 0.5, 0.75, 0.5], [0.0, 0.0, 1.0, 0.0]],
}


## Node tree: Track / Road, Rails, EdgeBeacons, Markings, Pads, Gantry.
static func build(track: TrackPath, placements: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Track"
	root.add_child(road(track))
	var rail_node := rails(track)
	if rail_node != null:
		root.add_child(rail_node)
	var beacons := edge_beacons(track)
	if beacons != null:
		root.add_child(beacons)
	root.add_child(markings(track))
	var pad_node := pads(track, placements.get("boost_pads", []))
	if pad_node != null:
		root.add_child(pad_node)
	root.add_child(gantry(track))
	return root


# ---------------------------------------------------------------------------
# road
# ---------------------------------------------------------------------------

static func road_material() -> ShaderMaterial:
	# the level's own wire shader, steady (no pulse): from far away, where the grid has
	# faded out, the road surface itself glows teal so the lap stays readable
	var mat := LevelMat.pulse(LevelMat.ROAD, 2.8, 0.0, 0.0, false, Color(0.008, 0.04, 0.07), 1.7)
	mat.set_shader_parameter("detail_fade_start", 90.0)
	mat.set_shader_parameter("detail_fade_end", 240.0)
	mat.set_shader_parameter("far_fill_color", Color(0.05, 0.4, 0.52))
	mat.set_shader_parameter("far_fill_start", 150.0)
	mat.set_shader_parameter("far_fill_end", 520.0)
	return mat


static func deck_material() -> ShaderMaterial:
	var mat := LevelMat.pulse(LevelMat.DECK, 1.7, 0.0, 0.0, false, Color(0.02, 0.012, 0.07), 1.5)
	mat.set_shader_parameter("detail_fade_start", 90.0)
	mat.set_shader_parameter("detail_fade_end", 240.0)
	mat.set_shader_parameter("far_fill_color", Color(0.2, 0.16, 0.5))
	mat.set_shader_parameter("far_fill_start", 150.0)
	mat.set_shader_parameter("far_fill_end", 520.0)
	return mat


static func warn_material() -> ShaderMaterial:
	var mat := LevelMat.paint(LevelMat.WARN, 2.8, 0.22, 1.7)
	mat.set_shader_parameter("detail_fade_start", 120.0)
	mat.set_shader_parameter("detail_fade_end", 300.0)
	return mat


## The driving surface. Surfaces: 0 = road top (cyan grid), 1 = deck underside and
## sides (violet ribs), 2 = hazard band on edges without a rail (orange hatching).
static func road(t: TrackPath) -> MeshInstance3D:
	var top := WireBuf.new()
	var deck := WireBuf.new()
	var warn := WireBuf.new()
	var n := t.count
	var intervals := n if t.closed else n - 1
	for i in intervals:
		if t.surface[i] == 0:
			continue
		var j := (i + 1) % n
		var prev := (i - 1 + n) % n
		var begins := t.surface[prev] == 0 or (not t.closed and i == 0)
		var ends := t.surface[j] == 0 or (not t.closed and i == intervals - 1)
		var cross0 := _E if begins else (_L + _D if i % GRID_STEP == 0 else 0.0)
		var cross1 := _E if ends else (_L + _D if j % GRID_STEP == 0 else 0.0)
		# (an edge with nothing beyond it; a soft edge has the other branch of a fork there)
		var open_l := t.wall_l[i] == TrackPath.WALL_NONE
		var open_r := t.wall_r[i] == TrackPath.WALL_NONE
		@warning_ignore("integer_division")
		var dash := _L + _D if (i / GRID_STEP) % 2 == 0 else 0.0
		# lateral stations: edge, band, lane, centre, lane, band, edge
		var hw0 := t.half_width[i]
		var hw1 := t.half_width[j]
		var x0: Array[float] = [-hw0, -hw0 + BAND, -hw0 * 0.5, 0.0, hw0 * 0.5, hw0 - BAND, hw0]
		var x1: Array[float] = [-hw1, -hw1 + BAND, -hw1 * 0.5, 0.0, hw1 * 0.5, hw1 - BAND, hw1]
		# code of the lengthwise line at every station, as drawn by the cyan road
		var along: Array[float] = [_B, _E if open_l else 0.0, _L + _D, dash, _L + _D, _E if open_r else 0.0, _B]
		for k in 6:
			var a := t.pos[i] + t.right[i] * x0[k]
			var b := t.pos[i] + t.right[i] * x0[k + 1]
			var c := t.pos[j] + t.right[j] * x1[k + 1]
			var d := t.pos[j] + t.right[j] * x1[k]
			if k == 0 and open_l:
				# hazard band: hatching leans in towards the road going forward
				warn.quad(a, b, c, d, _E if begins else 0.0, _L, _E if ends else 0.0, _B, _L + _D)
			elif k == 5 and open_r:
				warn.quad(b, c, d, a, _B, _E if ends else 0.0, _L, _E if begins else 0.0, _L + _D)
			else:
				top.quad(a, b, c, d, cross0, along[k + 1], cross1, along[k])
		# deck: underside in two halves with a spine, plus the two side faces
		var dn0 := t.up[i] * DECK_DEPTH
		var dn1 := t.up[j] * DECK_DEPTH
		var tl0 := t.pos[i] - t.right[i] * hw0
		var tr0 := t.pos[i] + t.right[i] * hw0
		var tl1 := t.pos[j] - t.right[j] * hw1
		var tr1 := t.pos[j] + t.right[j] * hw1
		var bl0 := tl0 - dn0
		var br0 := tr0 - dn0
		var bl1 := tl1 - dn1
		var br1 := tr1 - dn1
		var bc0 := t.pos[i] - dn0
		var bc1 := t.pos[j] - dn1
		deck.quad(bl0, bc0, bc1, bl1, cross0, _L, cross1, _E)
		deck.quad(bc0, br0, br1, bc1, cross0, _E, cross1, _L)
		deck.quad(tl0, tl1, bl1, bl0, 0.0, _E if ends else 0.0, _L, _E if begins else 0.0)
		deck.quad(tr0, br0, br1, tr1, _E if begins else 0.0, _L, _E if ends else 0.0, 0.0)
		# close the deck where the road stops at a gap
		if begins:
			deck.quad(tl0, tr0, br0, bl0, 0.0, _E, _E, _E)
		if ends:
			deck.quad(tl1, tr1, br1, bl1, 0.0, _E, _E, _E)
	var mesh := ArrayMesh.new()
	top.add_to(mesh, road_material())
	deck.add_to(mesh, deck_material())
	warn.add_to(mesh, warn_material())
	var node := MeshInstance3D.new()
	node.name = "Road"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# ---------------------------------------------------------------------------
# rails and open edges
# ---------------------------------------------------------------------------

static func rail_material() -> ShaderMaterial:
	var mat := Wire.material(LevelMat.RAIL, 2.7, Color.BLACK, 1.9, true)
	mat.set_shader_parameter("back_dim", 1.0)          # a rail looks the same from both sides
	mat.set_shader_parameter("detail_fade_start", 60.0)
	mat.set_shader_parameter("detail_fade_end", 170.0)
	return mat


## See-through magenta fence on every edge that has a wall: top rail, mid rail and a
## post every GRID_STEP metres. Where a rail begins after a gap or an open edge it is
## flared: it starts outside the road and swings in (TrackPath.rail_out), exactly where
## the karts feel it. Null if the track has no walls at all.
static func rails(t: TrackPath) -> MeshInstance3D:
	var buf := WireBuf.new()
	var n := t.count
	var intervals := n if t.closed else n - 1
	for i in intervals:
		var j := (i + 1) % n
		var prev := (i - 1 + n) % n
		for side: int in [-1, 1]:
			var flags := t.wall_l if side < 0 else t.wall_r
			if flags[i] != TrackPath.WALL_RAIL:
				continue
			var e0 := t.pos[i] + t.right[i] * ((t.half_width[i] + t.rail_out(i, side)) * side)
			var e1 := t.pos[j] + t.right[j] * ((t.half_width[j] + t.rail_out(j, side)) * side)
			var m0 := e0 + t.up[i] * (RAIL_HEIGHT * 0.5)
			var m1 := e1 + t.up[j] * (RAIL_HEIGHT * 0.5)
			var t0 := e0 + t.up[i] * RAIL_HEIGHT
			var t1 := e1 + t.up[j] * RAIL_HEIGHT
			var starts := flags[prev] != TrackPath.WALL_RAIL or (not t.closed and i == 0)
			var stops := flags[j] != TrackPath.WALL_RAIL or (not t.closed and i == intervals - 1)
			var post0 := _E if starts else (_L + _D if i % GRID_STEP == 0 else 0.0)
			var post1 := _E if stops else (_L + _D if j % GRID_STEP == 0 else 0.0)
			buf.quad(e0, e1, m1, m0, 0.0, post1, _L + _D, post0)
			buf.quad(m0, m1, t1, t0, _L + _D, post1, _B, post0)
	return buf.to_node("Rails", rail_material())


## Small orange pylons just outside every edge that has no rail, one every
## BEACON_STEP metres. Null if every edge has a rail.
static func edge_beacons(t: TrackPath) -> MultiMeshInstance3D:
	var xforms: Array[Transform3D] = []
	var steps := int(floor(t.length / BEACON_STEP))
	for k in steps:
		var s := k * BEACON_STEP
		if not t.has_surface(s):
			continue
		for side: int in [-1, 1]:
			if t.edge_at(s, side) != TrackPath.WALL_NONE:
				continue
			var f := t.frame_at(s)
			f.origin += f.basis.x * ((t.half_width_at(s) + 0.3) * side) + f.basis.y * 0.25
			xforms.append(f)
	if xforms.is_empty():
		return null
	var mesh := Wire.frustum(0.34, 0.06, 1.5, 4)
	return LevelMat.multimesh("EdgeBeacons", mesh, LevelMat.paint(LevelMat.WARN, 3.0, 0.25), xforms)


# ---------------------------------------------------------------------------
# paint: start line, gap lip and landing
# ---------------------------------------------------------------------------

## Surfaces: 0 = white paint (start line checker, landing arrows), 1 = lime paint (the
## lip and the far edge of every gap, arrows on the ramp).
static func markings(t: TrackPath) -> MeshInstance3D:
	var white := WireBuf.new()
	var lime := WireBuf.new()
	# start line: three rows of one-metre squares, every other one painted
	var hw := t.half_width_at(0.0)
	var cols := int(floor(hw * 2.0))
	var x_left := -cols * 0.5
	for r in 3:
		for c in cols:
			if (r + c) % 2 != 0:
				continue
			_patch(white, t, -1.5 + r, x_left + c, -0.5 + r, x_left + c + 1.0, _L)
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		var s1: float = g["s1"]
		var w0 := t.half_width_at(s0 - 1.0)
		var w1 := t.half_width_at(s1 + 1.0)
		# take-off: a ladder across the last two metres, arrows pointing at the lip
		for k in 4:
			_patch(lime, t, s0 - 2.4 + k * 0.6, -w0 + 0.3, s0 - 2.0 + k * 0.6, w0 - 0.3, _L)
		for k in 3:
			_chevron(lime, t, s0 - 5.0 - k * 3.2, w0 - 1.5, 2.6, 0.7)
		# landing: a ladder on the far edge, then arrows through the touchdown zone
		for k in 4:
			_patch(lime, t, s1 + 0.2 + k * 0.6, -w1 + 0.3, s1 + 0.6 + k * 0.6, w1 - 0.3, _L)
		for k in 5:
			_chevron(white, t, s1 + 9.0 + k * 9.0, w1 - 2.0, 3.0, 0.6)
	var mesh := ArrayMesh.new()
	white.add_to(mesh, LevelMat.paint(LevelMat.WHITE, 2.4, 0.42))
	lime.add_to(mesh, LevelMat.paint(LevelMat.PAD, 2.8, 0.16))
	var node := MeshInstance3D.new()
	node.name = "Markings"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# painted rectangle on the road between (sa, xa) and (sb, xb)
static func _patch(buf: WireBuf, t: TrackPath, sa: float, xa: float, sb: float, xb: float, edge: float) -> void:
	buf.quad(t.to_world(sa, xa, MARK_H), t.to_world(sa, xb, MARK_H), t.to_world(sb, xb, MARK_H),
			t.to_world(sb, xa, MARK_H), edge, edge, edge, edge)


# painted "V" across the road, point leading at s
static func _chevron(buf: WireBuf, t: TrackPath, s: float, half_span: float, sweep: float, thick: float) -> void:
	for side: float in [-1.0, 1.0]:
		var tip_a := t.to_world(s, 0.0, MARK_H)
		var tip_b := t.to_world(s - thick, 0.0, MARK_H)
		var end_a := t.to_world(s - sweep, half_span * side, MARK_H)
		var end_b := t.to_world(s - sweep - thick, half_span * side, MARK_H)
		buf.quad(tip_a, end_a, end_b, tip_b, _L, _L, _L, 0.0)


# ---------------------------------------------------------------------------
# boost pads
# ---------------------------------------------------------------------------

## One mesh for every pad, drawn by shaders/boost_pad.gdshader. Null without pads.
static func pads(t: TrackPath, pad_list: Array) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	for p: Dictionary in pad_list:
		var s0: float = p["s0"]
		var s1: float = p["s1"]
		var x: float = p["x"]
		var hw: float = p["half_width"]
		var length := s1 - s0
		var steps := maxi(1, int(ceil(length)))
		for k in steps:
			var va := length * k / steps
			var vb := length * (k + 1) / steps
			var a := t.to_world(s0 + va, x - hw, PAD_H)
			var b := t.to_world(s0 + va, x + hw, PAD_H)
			var c := t.to_world(s0 + vb, x + hw, PAD_H)
			var d := t.to_world(s0 + vb, x - hw, PAD_H)
			for q: Array in [[a, -1.0, va], [b, 1.0, va], [c, 1.0, vb], [a, -1.0, va], [c, 1.0, vb], [d, -1.0, vb]]:
				verts.append(q[0])
				uvs.append(Vector2(q[1], q[2]))
				uv2s.append(Vector2(length, hw))
	if verts.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.name = "Pads"
	node.mesh = mesh
	node.material_override = LevelMat.pad()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# ---------------------------------------------------------------------------
# start gantry
# ---------------------------------------------------------------------------

## Truss arch over the start line with a chequered VOLTLINE banner and five lamps.
## Built in the track frame at s = 0 (x right, y up, -z forward).
static func gantry(t: TrackPath) -> Node3D:
	var root := Node3D.new()
	root.name = "Gantry"
	root.transform = t.frame_at(0.0)
	var hw := t.half_width_at(0.0)
	var post_x := hw + 2.0
	var top_y := 12.0
	var frame := WireBuf.new()
	var accent := WireBuf.new()
	var sign_buf := WireBuf.new()
	var lamps := WireBuf.new()
	# two lattice posts, standing on outriggers below the deck
	for side: float in [-1.0, 1.0]:
		for k in 5:
			frame.box(Transform3D(Basis.IDENTITY, Vector3(post_x * side, -1.5 + 1.35 + k * 2.7, 0.0)), Vector3(1.8, 2.7, 1.8), _L)
		frame.box(Transform3D(Basis.IDENTITY, Vector3((hw + 0.6) * side, -1.1, 0.0)), Vector3(3.6, 0.8, 2.6), _L)
		accent.box(Transform3D(Basis.IDENTITY, Vector3(post_x * side, top_y + 0.75, 0.0)), Vector3(2.4, 0.5, 2.4), _L)
	# truss across the top
	var bays := 10
	var span := post_x * 2.0 + 1.8
	for k in bays:
		var cx := -span * 0.5 + span * (k + 0.5) / bays
		frame.box(Transform3D(Basis.IDENTITY, Vector3(cx, top_y - 0.9, 0.0)), Vector3(span / bays, 1.8, 1.8), _L)
	# banner: chequered edge strips and the name
	var banner_top := top_y - 2.1
	var banner_bottom := banner_top - 3.0
	var bw := hw - 0.5
	var sq := 0.5
	var ncol := int(floor(bw * 2.0 / sq))
	for row in 2:
		for c in ncol:
			if (row + c) % 2 != 0:
				continue
			for y_base: float in [banner_top - sq * 2.0, banner_bottom]:
				var xa := -bw + c * sq
				var ya := y_base + row * sq
				sign_buf.quad(Vector3(xa, ya, 0.04), Vector3(xa + sq, ya, 0.04), Vector3(xa + sq, ya + sq, 0.04), Vector3(xa, ya + sq, 0.04), _L, _L, _L, _L)
	# backing board, behind the paint as the grid sees it (+z is towards the grid)
	frame.quad(Vector3(-bw, banner_bottom, -0.08), Vector3(bw, banner_bottom, -0.08), Vector3(bw, banner_top, -0.08),
			Vector3(-bw, banner_top, -0.08), _E, _E, _E, _E)
	var word := "VOLTLINE"
	var lw := 1.15
	var lh := 1.25
	var gap := 0.5
	var total := word.length() * lw + (word.length() - 1) * gap
	var pen_x := -total * 0.5
	var pen_y := (banner_top + banner_bottom) * 0.5 - lh * 0.5
	for ch in word:
		for st: Array in GLYPHS.get(ch, []):
			var p := Vector3(pen_x + float(st[0]) * lw, pen_y + float(st[1]) * lh, 0.08)
			var q := Vector3(pen_x + float(st[2]) * lw, pen_y + float(st[3]) * lh, 0.08)
			var dir := (q - p).normalized()
			var nrm := Vector3(-dir.y, dir.x, 0.0) * 0.11
			p -= dir * 0.11
			q += dir * 0.11
			accent.quad(p - nrm, q - nrm, q + nrm, p + nrm, _L, _L, _L, _L)
		pen_x += lw + gap
	# five start lamps on the face of the truss that the grid looks at
	var lamp := Wire.sphere(0.55, 4, 8)
	for k in 5:
		lamps.append_mesh(lamp, Transform3D(Basis.IDENTITY, Vector3((k - 2) * 2.4, top_y - 0.9, 1.3)))
	var mesh := ArrayMesh.new()
	frame.add_to(mesh, Wire.material(LevelMat.WHITE, 1.5, Color(0.012, 0.014, 0.03), 1.4))
	accent.add_to(mesh, LevelMat.paint(LevelMat.RAIL, 2.8, 0.35))
	sign_buf.add_to(mesh, LevelMat.paint(LevelMat.WHITE, 2.2, 0.45))
	lamps.add_to(mesh, LevelMat.paint(LevelMat.PAD, 2.6, 0.3))
	var node := MeshInstance3D.new()
	node.name = "GantryMesh"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	return root
