class_name TaipeiTemple
extends RefCounted
## The Dragon Gate and the Lantern Temple of Neo Taipei (DESIGN.md section 15, sections
## 2 and 3 of the lap): a piece of the city's scenery, built by TaipeiDresser.
##
## What stands where, in the order the road meets it:
## - THE DRAGON GATE, a six-column paifang over the first metres of the Dragon Gate
##   bend: five jade roofs stepping down from the middle, each ridge ending in
##   swallowtails, the name board and a row of lanterns over the road, two barrel
##   lanterns and two stone lions beside it.
## - THE FRONT COURT inside the bend: drum tower and bell tower at the road's edge, a
##   row of stone lanterns, the great incense burner, a red wall with round windows
##   behind. Outside the bend a garden wall, banyans and a side hall on the boulevard's
##   axis (what the gate frames from the boulevard).
## - THE STEPS: stone stairs either side of the climbing road, between cheek walls with
##   lantern posts, up a podium of two tiers.
## - THE TEMPLE on the podium, laid out as a real one is, along its axis, and the axis
##   is the road: front hall (three-part swallowtail roof, the name board between its
##   eaves), a court open to the sky, the main hall (double-eaved hip-and-gable roof,
##   dragons on the ridge, a caisson in the ceiling), a second court, the rear hall and
##   its gate. In the halls the road runs down the nave between rows of vermilion
##   columns, under painted beams and rows of round lanterns; in the courts strings of
##   lanterns cross it.
## - NORTH OF THE ROAD the seven-storey pagoda with its lit eaves, a side hall, the
##   precinct wall and banyans hung with lanterns.
##
## Nothing is inside the driving corridor (TaipeiKit): beside the road everything keeps
## SIDE_CLEAR beyond the road edge, and whatever crosses the road is at least
## OVER_CLEAR above it. Everything is placed from the track and its features; ZONE is
## the part of the world the piece may use.
##
## Draw calls: five cel meshes (gate, court, terrace, halls, north) and eight
## MultiMeshes (columns, lanterns, stone lanterns, banyans, balustrades, altars, round
## windows, lantern posts), every one of them made by LevelMat.toon_multimesh().

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## The temple's part of the world: x (east) and z (south) from position to end.
const ZONE := Rect2(-45.0, -345.0, 300.0, 193.0)

## Lettering of the temple (StrokeFont has every character; the test checks it).
const TEXT_GATE := "龍門"            ## dragon gate: the gate's name board
const TEXT_TEMPLE := "龍山寺"        ## dragon mountain temple: the hall's board, the sign at the steps
const TEXT_PEACE := "平安"           ## peace
const TEXT_LUCK := "大吉"            ## great luck
const TEXT_GARDEN := "山水"          ## mountain and water: the board on the garden wall
const TEXT_SIGN := "LANTERN TEMPLE"
const LETTERING: Array[String] = [TEXT_GATE, TEXT_TEMPLE, TEXT_PEACE, TEXT_LUCK, TEXT_GARDEN, TEXT_SIGN]

## Metres beyond the road edge that everything beside the road keeps (the corridor ends
## at TaipeiKit.CORRIDOR_SIDE = 2.2).
const SIDE_CLEAR := 2.4
## Lowest height above the road of anything that crosses it (corridor: 7.5).
const OVER_CLEAR := 7.7
const LANTERN_DROP := 1.15         ## a round lantern, from its hook to the end of its tassel
## Inside the banked bend the road's inner edge lies below the ground: what stands or
## lies on the ground there keeps this far from the road edge (the street's bank is between).
const BANK_CLEAR := 8.0

const GATE_AFTER := 8.5            ## the gate stands this far into the bend (m after gate_in)
const COL_TALL := OVER_CLEAR + LANTERN_DROP    ## hall columns, floor to the underside of the beams: a lantern hangs under a beam clear of the road
const BEAM := 0.6                  ## depth of the beams
const CEILING := 10.4              ## the nave's ceiling above the floor
const EAVE := 8.6                  ## lip of the halls' lower eaves above the floor
const OVERHANG := 3.5              ## the eaves beyond the outer columns
const NAVE := 3.5                  ## the nave's columns beyond the road edge
const AISLE := 9.6                 ## the second row of columns beyond the road edge
const END_WALL := 15.7             ## the end walls of the halls beyond the road edge
const UPPER_TIER := 22.0           ## edge of the podium's upper tier beyond the road edge
const LOWER_TIER := 28.0           ## edge of its lower tier
const STAIR_OUT := 13.0            ## the stairs' outer edge beyond the road edge
const SOUTH_WALL := 66.0           ## the compound's south wall, metres right of the hall's axis
const NORTH_WALL := 116.0          ## its north wall, metres left of the axis
## The halls along the terrace, metres from hall_in: [from, to] of front, main and rear,
## for a terrace of HALL_RUN metres between hall_in and hall_out.
const HALLS: Array[Vector2] = [Vector2(4.0, 22.0), Vector2(42.0, 74.0), Vector2(92.0, 106.0)]
const HALL_RUN := 106.0
const PODIUM_UP := -4.5            ## west front of the podium's upper tier, metres from hall_in
const PODIUM_LOW := -22.5          ## west front of its lower tier
const PODIUM_EAST := 7.3           ## the podium runs this far beyond hall_out (to the edge of the zone)
const COURT_WEST := -112.0         ## where the south wall begins beside the gate, metres from hall_in


# Everything build() collects before it makes the nodes.
class Site extends RefCounted:
	var track: TrackPath
	var f: Dictionary
	var hw: float                       ## half-width of the road through the temple
	var side: float                     ## nearest anything stands to the centre line
	var terrace: Transform3D            ## upright frame on the terrace floor at hall_in: X right (south), -Z along the road
	var terrace_y: float
	var hall_len: float
	var gate := ToonBuf.new()
	var court := ToonBuf.new()
	var steps := ToonBuf.new()
	var halls := ToonBuf.new()
	var north := ToonBuf.new()
	var columns: Array[Transform3D] = []
	var lanterns: Array[Transform3D] = []
	var lantern_tints := PackedColorArray()
	var stone_lanterns: Array[Transform3D] = []
	var banyans: Array[Transform3D] = []
	var balustrades: Array[Transform3D] = []
	var altars: Array[Transform3D] = []
	var windows: Array[Transform3D] = []
	var posts: Array[Transform3D] = []

	## Frame on the terrace: `a` metres along the road from hall_in, `r` to the right of
	## the centre line, y above the floor. Its +Z looks back down the road, +X is right.
	func tf(a: float, r: float = 0.0, y: float = 0.0, yaw_deg: float = 0.0) -> Transform3D:
		return terrace * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(r, y, -a))

	## The world point of tf(a, r, y).
	func at(a: float, r: float = 0.0, y: float = 0.0) -> Vector3:
		return terrace * Vector3(r, y, -a)

	## Where hall i (0 front, 1 main, 2 rear) begins and ends, metres from hall_in: HALLS
	## fitted to the length the layout gives the terrace.
	func hall(i: int) -> Vector2:
		return HALLS[i] * (hall_len / HALL_RUN)

	## A round lantern hanging from world point p; size 1 is 1.15 m long.
	func hang(p: Vector3, tint: Color = LevelMat.Taipei.LANTERN_RED, size: float = 1.0) -> void:
		lanterns.append(Transform3D(Basis.from_scale(Vector3.ONE * size), p))
		lantern_tints.append(tint)

	## A balustrade from p to q (world points at its foot) in bays of about 4 m, each
	## with its post at the end nearer p.
	func rail(p: Vector3, q: Vector3) -> void:
		var along := q - p
		var length := along.length()
		if length < 1.0:
			return
		var n := maxi(1, int(round(length / 4.0)))
		var dir := along / length
		var basis := Basis(dir * (length / n / 4.0), Vector3.UP, dir.cross(Vector3.UP))
		for k in n:
			balustrades.append(Transform3D(basis, p + dir * (length / n * k)))


## Builds the piece: one node "Temple" with everything under it.
static func build(level: Level) -> Node3D:
	var site := Site.new()
	site.track = level.track
	site.f = level.features
	var s_in := float(site.f["hall_in"])
	var s_out := float(site.f["hall_out"])
	site.hall_len = s_out - s_in
	site.hw = site.track.half_width_at((s_in + s_out) * 0.5)
	site.side = site.hw + SIDE_CLEAR
	site.terrace_y = TaipeiKit.road_y(site.track, (s_in + s_out) * 0.5)
	site.terrace = TaipeiKit.standing(site.track, s_in, 0.0, site.terrace_y)

	_gate(site)
	_bend(site)
	_court(site)
	_steps(site)
	_podium(site)
	_front_hall(site)
	_main_hall(site)
	_rear_hall(site)
	_courts(site)
	_north(site)

	var root := Node3D.new()
	root.name = "Temple"
	var mat := LevelMat.toon_haze(LevelMat.toon(), 150.0, 700.0)
	var meshes: Array = [["Gate", site.gate], ["Court", site.court], ["Terrace", site.steps], ["Halls", site.halls], ["North", site.north]]
	for m: Array in meshes:
		var node := (m[1] as ToonBuf).to_node(m[0], mat)
		if node != null:
			root.add_child(node)
	# lanterns breathe, each in its own time
	var lantern_mat := LevelMat.toon_haze(LevelMat.toon(), 150.0, 700.0)
	lantern_mat.set_shader_parameter("flicker_amount", 0.22)
	var phases := PackedFloat32Array()
	for i in site.lanterns.size():
		phases.append(fmod(i * 0.6180339, 1.0))
	root.add_child(LevelMat.toon_multimesh("Lanterns", TempleParts.lantern_mesh(), lantern_mat, site.lanterns, site.lantern_tints, phases))
	root.add_child(LevelMat.toon_multimesh("Columns", TempleParts.column_mesh(COL_TALL), mat, site.columns))
	root.add_child(LevelMat.toon_multimesh("StoneLanterns", TempleParts.stone_lantern_mesh(), mat, site.stone_lanterns))
	root.add_child(LevelMat.toon_multimesh("Banyans", TempleParts.banyan_mesh(), mat, site.banyans))
	root.add_child(LevelMat.toon_multimesh("Balustrades", TempleParts.balustrade_mesh(), mat, site.balustrades))
	root.add_child(LevelMat.toon_multimesh("Altars", TempleParts.altar_mesh(), mat, site.altars))
	root.add_child(LevelMat.toon_multimesh("RoundWindows", TempleParts.window_mesh(), mat, site.windows))
	root.add_child(LevelMat.toon_multimesh("LanternPosts", TempleParts.post_mesh(), mat, site.posts))
	return root


# ---------------------------------------------------------------------------
# small helpers
# ---------------------------------------------------------------------------

static func _at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return TempleParts.at(x, y, z, yaw_deg)


static func _scaled(s: float) -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3.ZERO)


# `text` with its characters in the opposite order (a temple's board reads from the right).
static func _reversed(text: String) -> String:
	var out := ""
	for i in text.length():
		out = text[i] + out
	return out


# A board with a gold frame and glowing lettering on its front (+Z of xf, the board's
# middle at the origin). vertical: the characters one under the other.
static func _board(buf: ToonBuf, xf: Transform3D, size: Vector2, text: String, char_h: float, vertical: bool = false,
		glow: Color = Pal.GOLD_GLOW, level: int = 5, weight: float = 0.085) -> void:
	buf.set_color(Pal.GOLD)
	buf.box(xf, Vector3(size.x, size.y, 0.3), _L)
	buf.set_color(Pal.NAVY)
	buf.box(xf * _at(0.0, 0.0, 0.17), Vector3(size.x - 0.5, size.y - 0.5, 0.06), _L)
	buf.set_glow(glow, level)
	if vertical:
		_write_down(buf, xf * _at(0.0, 0.0, 0.23), text, char_h, weight)
	else:
		buf.text(text, xf * _at(0.0, -char_h * 0.5, 0.23), char_h, char_h * weight, StrokeFont.ALIGN_CENTER, 0.12)


# The characters of `text` one under the other, the column centred on the origin of xf.
static func _write_down(buf: ToonBuf, xf: Transform3D, text: String, char_h: float, weight: float = 0.085) -> void:
	var pitch := char_h * 1.16
	var n := text.length()
	for i in n:
		var y := (n * 0.5 - i) * pitch - pitch * 0.5 - char_h * 0.5
		buf.text(text[i], xf * _at(0.0, y, 0.0), char_h, char_h * weight)


# A flat painted panel of `size` in the current colour, outlined, its middle at the origin
# of xf and looking along +Z.
static func _panel(buf: ToonBuf, xf: Transform3D, size: Vector2) -> void:
	var h := size * 0.5
	buf.quad(xf * Vector3(-h.x, -h.y, 0.0), xf * Vector3(h.x, -h.y, 0.0), xf * Vector3(h.x, h.y, 0.0), xf * Vector3(-h.x, h.y, 0.0), _L, _L, _L, _L)


# A garden wall along the polyline `pts` (world points at its foot): red, `tall` metres
# high, with a jade coping.
static func _wall(buf: ToonBuf, pts: PackedVector3Array, tall: float = 4.0) -> void:
	var n := pts.size()
	for i in n - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var out := (b - a).cross(Vector3.UP).normalized()
		var up := Vector3(0.0, tall, 0.0)
		buf.set_color(Pal.DEEP_RED)
		for s: float in [1.0, -1.0]:
			var o := out * (0.3 * s)
			buf.quad(a + o, b + o, b + o + up, a + o + up, _E, _L if i == n - 2 else 0.0, _L, _L if i == 0 else 0.0)
		buf.set_color(Pal.JADE_ROOF)
		var top := up + Vector3(0.0, 0.55, 0.0)
		for s: float in [1.0, -1.0]:
			var o := out * (0.62 * s) + up
			buf.quad(a + o, b + o, b + top, a + top, _E, _E if i == n - 2 else 0.0, _L, _E if i == 0 else 0.0)


# A round window in the middle of the piece of a _wall() from a to b, y above its foot,
# on its right-hand face (side 1) or its left-hand one (side -1) as seen going from a to b.
static func _window_on(site: Site, a: Vector3, b: Vector3, y: float, side: float) -> void:
	var out := (b - a).cross(Vector3.UP).normalized() * side
	site.windows.append(Transform3D(Basis(Vector3.UP.cross(out), Vector3.UP, out), (a + b) * 0.5 + out * 0.32 + Vector3(0.0, y, 0.0)))


# Four walls round a rectangle of half-size `half` (along X and Z of xf) from height y0
# to y1, open above and below: an upper storey that a roof closes.
static func _storey(buf: ToonBuf, xf: Transform3D, half: Vector2, y0: float, y1: float) -> void:
	for q in 4:
		var turn := xf * Transform3D(Basis(Vector3.UP, PI * 0.5 * q), Vector3.ZERO)
		var w := half.x if q % 2 == 0 else half.y
		var out := half.y if q % 2 == 0 else half.x
		buf.quad(turn * Vector3(-w, y0, out), turn * Vector3(w, y0, out), turn * Vector3(w, y1, out), turn * Vector3(-w, y1, out), _L, _L, _L, _L)


# A stone retaining wall from a to b (its top edge), `tall` metres down, faced with
# panels; `out` is the side it is looked at from.
static func _panel_wall(buf: ToonBuf, a: Vector3, b: Vector3, tall: float, out: Vector3) -> void:
	var down := Vector3(0.0, -tall, 0.0)
	buf.set_color(Pal.STONE)
	buf.quad(a, b, b + down, a + down, _L, _L, 0.0, _L)
	var along := b - a
	var length := along.length()
	if length < 2.0 or tall < 1.6:
		return
	var n := maxi(1, int(round(length / 5.0)))
	var dir := along / length
	var cell := length / n
	var o := out.normalized() * 0.08
	buf.set_color(Pal.CONCRETE)
	for k in n:
		var p := a + dir * (cell * k + 0.45) + o + Vector3(0.0, -0.55, 0.0)
		var q := a + dir * (cell * (k + 1) - 0.45) + o + Vector3(0.0, -0.55, 0.0)
		var d := Vector3(0.0, -(tall - 1.25), 0.0)
		buf.quad(p, q, q + d, p + d, _L + _D, _L + _D, _L + _D, _L + _D)


# Flat ground between a0 .. a1 along the terrace's axis and r0 .. r1 to its right, at
# world height y, in `cells` slabs with joints between them.
static func _ground(buf: ToonBuf, site: Site, a0: float, a1: float, r0: float, r1: float, y: float, color: Color, cells: int = 1) -> void:
	var lift := y - site.terrace_y
	buf.set_color(color)
	for k in cells:
		var fa := lerpf(a0, a1, float(k) / cells)
		var fb := lerpf(a0, a1, float(k + 1) / cells)
		buf.quad(site.at(fa, r0, lift), site.at(fb, r0, lift), site.at(fb, r1, lift), site.at(fa, r1, lift),
				_L, _L if k == cells - 1 else _L + _D, _L, _L if k == 0 else _L + _D)


# A flight of stairs going down along +X of xf from the middle of its top edge at the
# origin: `fall` metres down over `run` metres, `wide` across.
static func _flight(buf: ToonBuf, xf: Transform3D, fall: float, run: float, wide: float) -> void:
	var n := maxi(3, int(round(fall / 0.55)))
	var profile := PackedVector2Array()
	profile.append(Vector2(0.0, -fall))
	profile.append(Vector2(0.0, 0.0))
	for k in n:
		profile.append(Vector2(run * (k + 1) / n, -fall * k / n))
		profile.append(Vector2(run * (k + 1) / n, -fall * (k + 1) / n))
	buf.set_color(Pal.STONE)
	buf.prism(xf, profile, wide, _L)


# ---------------------------------------------------------------------------
# the Dragon Gate
# ---------------------------------------------------------------------------

static func _gate(site: Site) -> void:
	var buf := site.gate
	var t := site.track
	var s := float(site.f["gate_in"]) + GATE_AFTER
	# The gate stands square to the boulevard (that is where it is looked at from), over
	# the road where the bend has just begun.
	var g := TaipeiKit.standing(t, float(site.f["gate_in"]) - 2.0, 0.0, 0.0)
	var mid_road := t.pos_at(s)
	g.origin = Vector3(mid_road.x, 0.0, mid_road.z)
	var inv := g.affine_inverse()
	# The road is banking and turning here: find how high and how wide the corridor is
	# where the gate stands, in the gate's own upright frame.
	var top := 0.0
	var reach := 0.0
	var hw := t.half_width_at(s)
	for k in 9:
		for sx: float in [-1.0, 1.0]:
			for h: float in [TaipeiKit.CORRIDOR_BOTTOM, TaipeiKit.CORRIDOR_TOP]:
				var p := inv * t.to_world(s - 4.0 + k, sx * (hw + TaipeiKit.CORRIDOR_SIDE), h)
				top = maxf(top, p.y)
				reach = maxf(reach, absf(p.x))
	var ground := TaipeiSky.GROUND_Y
	var y1 := top + LANTERN_DROP + 0.45      # underside of the main beam: room for a row of lanterns
	var x1 := reach + 0.35 + 1.4             # inner columns
	var x2 := x1 + 7.2                       # middle columns
	var x3 := x2 + 6.0                       # outer columns
	var roof_lip: Array[float] = [y1 + 5.6, y1 + 1.5, y1 - 1.1]     # centre, first side bays, outer bays
	var col_top: Array[float] = [y1 + 4.8, y1 + 1.4, y1 - 1.2]
	var col_x: Array[float] = [x1, x2, x3]
	var col_r: Array[float] = [0.9, 0.78, 0.66]
	for i in 3:
		for sx: float in [-1.0, 1.0]:
			var x := sx * col_x[i]
			var rad := col_r[i]
			buf.set_color(Pal.STONE)
			buf.frustum(g * _at(x, (ground + 1.3) * 0.5, 0.0), rad * 1.55, rad * 1.25, 1.3 - ground, 8, _L, false)
			buf.set_color(Pal.VERMILION)
			buf.cylinder(g * _at(x, (1.3 + col_top[i]) * 0.5, 0.0), rad, col_top[i] - 1.3, 10, _L, false)
			buf.set_color(Pal.GOLD)
			buf.cylinder(g * _at(x, 1.5, 0.0), rad * 1.14, 0.4, 10, _L, false)
	# beams: the main one over the road with a second above it, lower ones over the side bays
	buf.set_color(Pal.DEEP_RED)
	buf.box(g * _at(0.0, y1 + 0.55, 0.0), Vector3(x1 * 2.0 + 3.4, 1.1, 1.4), _L)
	buf.box(g * _at(0.0, y1 + 4.4, 0.0), Vector3(x1 * 2.0 + 2.6, 0.8, 1.2), _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(g * _at(0.0, y1 + 2.55, 0.0), Vector3(x1 * 2.0, 2.9, 0.5), _L)
	var panel := (x1 - 6.0) / 3.0
	for sx: float in [-1.0, 1.0]:
		buf.set_color(Pal.DEEP_RED)
		buf.box(g * _at(sx * (x1 + x2) * 0.5, y1 - 1.75, 0.0), Vector3(x2 - x1 + 2.4, 0.9, 1.2), _L)
		buf.box(g * _at(sx * (x1 + x2) * 0.5, y1 + 0.75, 0.0), Vector3(x2 - x1, 0.7, 1.0), _L)
		buf.box(g * _at(sx * (x2 + x3) * 0.5, y1 - 4.15, 0.0), Vector3(x3 - x2 + 2.2, 0.8, 1.1), _L)
		buf.box(g * _at(sx * (x2 + x3) * 0.5, y1 - 1.75, 0.0), Vector3(x3 - x2, 0.6, 0.9), _L)
		buf.set_color(Pal.WOOD_DARK)
		buf.box(g * _at(sx * (x1 + x2) * 0.5, y1 - 0.45, 0.0), Vector3(x2 - x1, 1.8, 0.4), _L)
		buf.box(g * _at(sx * (x2 + x3) * 0.5, y1 - 2.9, 0.0), Vector3(x3 - x2, 1.7, 0.4), _L)
		# painted panels either side of the name board, and on the side bays
		for k in 3:
			buf.set_glow(Pal.JADE_ROOF if k % 2 == 0 else Pal.AWNING_BLUE, 1)
			_panel(buf, g * _at(sx * (4.9 + (k + 0.5) * panel), y1 + 2.55, 0.28), Vector2(panel - 0.4, 1.9))
		buf.set_glow(Pal.JADE_ROOF, 1)
		_panel(buf, g * _at(sx * (x1 + x2) * 0.5, y1 - 0.45, 0.23), Vector2(x2 - x1 - 2.4, 1.1))
		buf.set_glow(Pal.AWNING_BLUE, 1)
		_panel(buf, g * _at(sx * (x2 + x3) * 0.5, y1 - 2.9, 0.23), Vector2(x3 - x2 - 2.2, 1.0))
	# brackets under the middle roof
	for k in 9:
		buf.set_color(Pal.GOLD if k % 2 == 0 else Pal.VERMILION)
		buf.box(g * _at((k - 4) * x1 * 0.24, y1 + 5.2, 0.0), Vector3(0.9, 0.8, 1.7), _L)
	# the five roofs
	var centre := TempleParts.Roof.new(x1 + 3.4, 3.5, 2.2)
	centre.ridge_lift = 1.5
	centre.corner_lift = 1.0
	centre.nu = 14
	centre.nv = 3
	var c_xf := g * _at(0.0, roof_lip[0], 0.0)
	TempleParts.roof(buf, c_xf, centre, 0.3, 0.3)
	TempleParts.ridge(buf, c_xf, centre, 0.9, 0.5, 3.4, 3.4, 8)
	for sx: float in [-1.0, 1.0]:
		for i: int in [1, 2]:
			var mid := (col_x[i - 1] + col_x[i]) * 0.5
			var span := (col_x[i] - col_x[i - 1]) * 0.5
			var side := TempleParts.Roof.new(span + 1.7, 3.1 - 0.2 * i, 1.8 - 0.15 * i)
			side.ridge_lift = 0.9
			side.corner_lift = 0.8
			side.corner_reach = 2.6
			side.nu = 7
			side.nv = 3
			var s_xf := g * _at(sx * mid, roof_lip[i], 0.0)
			TempleParts.roof(buf, s_xf, side)
			TempleParts.ridge(buf, s_xf, side, 0.75, 0.45, 2.6 if sx < 0.0 else 0.0, 2.6 if sx > 0.0 else 0.0, 4)
	# the name board
	_board(buf, g * _at(0.0, y1 + 2.55, 0.42), Vector2(8.8, 2.9), _reversed(TEXT_GATE), 1.9, false, Pal.GOLD_GLOW, 5, 0.09)
	# lanterns: a row under the main beam, a barrel lantern in each first side bay, one in each outer bay
	for k in 7:
		site.hang(g * Vector3((k - 3) * 3.0, y1, 0.0), Pal.LANTERN_RED if k % 2 == 0 else Pal.LANTERN_ORANGE)
	for sx: float in [-1.0, 1.0]:
		var hook := g * _at(sx * (x1 + x2) * 0.5, y1 - 2.2, 0.0)
		TempleParts.barrel_lantern(buf, hook, 1.2, 2.7)
		buf.set_color(LevelMat.INK)
		_write_down(buf, hook * _at(0.0, -1.85, 1.2), TEXT_PEACE if sx < 0.0 else TEXT_LUCK, 0.95, 0.1)
		site.hang(g * Vector3(sx * (x2 + x3) * 0.5, y1 - 4.55, 0.0), Pal.LANTERN_RED, 1.7)
		# the lions, in front of the outer bays, turned a little towards the road
		TempleParts.lion(buf, g * _at(sx * (x2 + x3) * 0.5, ground, 3.4, -sx * 14.0), -sx)


# ---------------------------------------------------------------------------
# the bend: both sides of the road between the gate and the steps
# ---------------------------------------------------------------------------

static func _bend(site: Site) -> void:
	var buf := site.gate
	var t := site.track
	var s0 := float(site.f["gate_in"])
	var s1 := float(site.f["gate_out"])
	var ground := TaipeiSky.GROUND_Y
	var hw := site.hw
	# outside: the garden wall (tall: the road's outer edge is banked up in front of it),
	# round windows towards the road, banyans behind it, a paved walk before it and a
	# lawn beyond
	var out_x := -(hw + 12.0)
	var from := s0 + 13.0
	var to := s1 + 2.0
	var pts := PackedVector3Array()
	var n := 9
	var lawn_y := ground + 0.02
	for k in n + 1:
		var sk := lerpf(from, to, float(k) / n)
		var p := t.to_world(sk, out_x, 0.0)
		pts.append(Vector3(p.x, ground, p.z))
		if k == n:
			break
		var sn := lerpf(from, to, float(k + 1) / n)
		var mid := lerpf(from, to, (k + 0.5) / n)
		var pn := t.to_world(sn, out_x, 0.0)
		_window_on(site, Vector3(p.x, ground, p.z), Vector3(pn.x, ground, pn.z), 4.3, 1.0)
		if k % 2 == 0 and k < 8:
			site.banyans.append(TaipeiKit.standing(t, mid, out_x - 9.0 - 3.0 * (k % 4), ground, 40.0 * k) * _scaled(1.0 + 0.08 * (k % 3)))
		for band in 2:
			var x_in := -(hw + 5.2) if band == 0 else out_x - 0.2
			var x_out := out_x + 0.2 if band == 0 else out_x - 72.0
			var q: Array[Vector3] = [t.to_world(sk, x_in, 0.0), t.to_world(sn, x_in, 0.0), t.to_world(sn, x_out, 0.0), t.to_world(sk, x_out, 0.0)]
			for i in 4:
				q[i] = Vector3(maxf(q[i].x, ZONE.position.x + 0.5), lawn_y, maxf(q[i].z, ZONE.position.y + 0.5))
			buf.set_color(Pal.SLATE if band == 0 else Pal.GRASS)
			buf.quad(q[0], q[1], q[2], q[3], _L, _L + _D if band == 0 else 0.0, _L, 0.0)
	# on to the corner of the precinct wall, beside the foot of the north stairs
	var e := t.to_world(float(site.f["steps_in"]) - 3.0, out_x, 0.0)
	pts.append(Vector3(e.x, ground, e.z))
	_wall(buf, pts, 6.6)
	# the lawn runs on to the precinct wall
	var s_in := float(site.f["hall_in"])
	_ground(buf, site, to - s_in, float(site.f["steps_in"]) - 3.0 - s_in, out_x - 72.0, out_x - 0.2, lawn_y, Pal.GRASS)
	# the board over the wall, where the bend opens towards it
	var b_xf := TaipeiKit.standing(t, lerpf(from, to, 6.5 / n), out_x + 0.5, ground + 9.2, 90.0)
	_board(buf, b_xf, Vector2(5.6, 2.6), _reversed(TEXT_GARDEN), 1.7)
	buf.set_color(Pal.STONE)
	for sx: float in [-1.0, 1.0]:
		buf.box(b_xf * _at(sx * 2.4, -4.6, -0.3), Vector3(0.5, 9.2, 0.5), _L)
	# inside: a row of stone lanterns along the road, the two towers at its edge
	for k in 8:
		if k == 1 or k == 6:
			continue
		site.stone_lanterns.append(TaipeiKit.standing(t, s0 + 14.0 + k * 11.0, hw + BANK_CLEAR + 1.6, ground) * _scaled(1.25))
	TempleParts.tower(site.court, TaipeiKit.standing(t, s0 + 25.0, hw + 13.6, ground, -90.0), false)
	TempleParts.tower(site.court, TaipeiKit.standing(t, s0 + 80.0, hw + 13.6, ground, -90.0), true)


# ---------------------------------------------------------------------------
# the front court, inside the bend
# ---------------------------------------------------------------------------

static func _court(site: Site) -> void:
	var buf := site.court
	var t := site.track
	var s0 := float(site.f["gate_in"])
	var s1 := float(site.f["gate_out"])
	var s_in := float(site.f["hall_in"])
	var ground := TaipeiSky.GROUND_Y
	var gy := ground - site.terrace_y
	# the burner, deep in the court on the bend's own axis, four stone lanterns round it
	var b := TaipeiKit.standing(t, (s0 + s1) * 0.5, site.hw + 26.0, ground)
	TempleParts.burner(buf, b)
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		site.stone_lanterns.append(b * Transform3D(Basis.IDENTITY, Vector3(cos(a) * 7.5, 0.0, sin(a) * 7.5)))
	# The centre of the bend: where the normals of two of its points meet.
	var p0 := t.pos_at(s0 + 20.0)
	var r0 := t.right_at(s0 + 20.0)
	var p1 := t.pos_at(s1 - 20.0)
	var r1 := t.right_at(s1 - 20.0)
	r0.y = 0.0
	r1.y = 0.0
	r0 = r0.normalized()
	r1 = r1.normalized()
	var d := p1 - p0
	var radius := (d.x * r1.z - d.z * r1.x) / (r0.x * r1.z - r0.z * r1.x)
	var centre := p0 + r0 * radius
	centre.y = ground + 0.03
	# paving: rings of slabs round that centre, as far as BANK_CLEAR from the road, from
	# the south wall round to the end of the bend
	var rim := radius - site.hw - BANK_CLEAR
	var south := site.at(0.0, SOUTH_WALL - 0.6).z
	var a0 := atan2(p0.z - centre.z, p0.x - centre.x)
	var a1 := atan2(p1.z - centre.z, p1.x - centre.x)
	var sweep := wrapf(a1 - a0, -PI, PI)
	var turn := signf(sweep)
	a0 -= turn * (20.0 / radius + 0.3)
	sweep += turn * (40.0 / radius + 0.3)
	var rings := 5
	var spokes := 14
	for i in rings:
		var ra := rim * i / rings
		var rb := rim * (i + 1) / rings
		buf.set_color(Pal.SLATE if i % 2 == 0 else Pal.CONCRETE)
		for j in spokes:
			var u0 := a0 + sweep * j / spokes
			var u1 := a0 + sweep * (j + 1) / spokes
			var q: Array[Vector3] = [centre + Vector3(cos(u0), 0, sin(u0)) * ra, centre + Vector3(cos(u1), 0, sin(u1)) * ra,
					centre + Vector3(cos(u1), 0, sin(u1)) * rb, centre + Vector3(cos(u0), 0, sin(u0)) * rb]
			for k in 4:
				var p := q[k]
				p.z = minf(p.z, south)
				q[k] = p
			buf.quad(q[0], q[1], q[2], q[3], _L + _D, _L + _D, _L if i == rings - 1 else _L + _D, _L + _D)
	# the forecourt south of the road, from the bend to the podium; a lawn south of the podium
	var a_steps := float(site.f["steps_in"]) - 1.0 - s_in
	var cheek := site.hw + STAIR_OUT + 1.35
	var edge := SOUTH_WALL - 0.6
	_ground(buf, site, s1 - s_in, a_steps, site.hw + 5.5, edge, ground + 0.02, Pal.SLATE, 4)
	_ground(buf, site, a_steps, PODIUM_LOW, cheek, edge, ground + 0.02, Pal.SLATE, 3)
	_ground(buf, site, PODIUM_LOW, site.hall_len + PODIUM_EAST, site.hw + LOWER_TIER, edge, ground + 0.02, Pal.GRASS, 1)
	# the south wall, from beside the gate to the far end of the compound, windows towards the court
	var wall := PackedVector3Array()
	var segs := 9
	for k in segs + 1:
		wall.append(site.at(lerpf(COURT_WEST, site.hall_len + 7.0, float(k) / segs), SOUTH_WALL, gy))
	_wall(buf, wall, 4.2)
	for k in 9:
		site.windows.append(site.tf(COURT_WEST + 8.0 + k * 12.0, SOUTH_WALL - 0.32, gy + 2.3, -90.0))
	# the sign at the foot of the steps, turned a little towards the road
	var sign_xf := TaipeiKit.standing(t, float(site.f["steps_in"]) - 7.0, site.hw + 12.0, 0.0, -16.0)
	buf.set_color(Pal.STONE)
	for sx: float in [-1.0, 1.0]:
		buf.box(sign_xf * _at(sx * 4.0, (4.0 + ground) * 0.5, 0.0), Vector3(0.7, 4.0 - ground, 0.7), _L)
	buf.set_color(Pal.GOLD)
	buf.box(sign_xf * _at(0.0, 5.8, 0.0), Vector3(9.4, 4.0, 0.34), _L)
	buf.set_color(Pal.NAVY)
	buf.box(sign_xf * _at(0.0, 5.8, 0.19), Vector3(8.9, 3.5, 0.06), _L)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.text(TEXT_TEMPLE, sign_xf * _at(0.0, 5.75, 0.25), 1.55, 0.14, StrokeFont.ALIGN_CENTER, 0.12)
	buf.set_glow(Pal.PAPER_GLOW, 4)
	buf.text(TEXT_SIGN, sign_xf * _at(0.0, 4.5, 0.25), 0.66, 0.085)
	# banyans along the wall
	for k in 2:
		site.banyans.append(site.tf(COURT_WEST + 16.0 + k * 62.0, SOUTH_WALL - 9.0, gy, 70.0 * k) * _scaled(0.95 + 0.1 * k))


# ---------------------------------------------------------------------------
# the steps
# ---------------------------------------------------------------------------

static func _steps(site: Site) -> void:
	var buf := site.steps
	var t := site.track
	var s0 := float(site.f["steps_in"])
	var s1 := float(site.f["hall_in"])
	var top := site.terrace_y
	var ground := TaipeiSky.GROUND_Y
	var inner := site.side
	var outer := site.hw + STAIR_OUT
	# The stairs keep to the road: step k is 1/n of the climb high and begins where the
	# road has climbed half a riser less.
	var n := maxi(4, int(round(top / 0.25)))
	var riser := top / n
	var fronts := PackedFloat32Array()
	var s := s0
	for k in range(1, n + 1):
		var want := (k - 0.5) * riser
		while s < s1 and t.pos_at(s).y < want:
			s += 0.2
		fronts.append(s)
	fronts.append(s1)
	for sx: float in [-1.0, 1.0]:
		for k in n:
			var y := (k + 1) * riser
			var a_in := t.to_world(fronts[k], sx * inner, 0.0)
			var a_out := t.to_world(fronts[k], sx * outer, 0.0)
			var b_in := t.to_world(fronts[k + 1], sx * inner, 0.0)
			var b_out := t.to_world(fronts[k + 1], sx * outer, 0.0)
			a_in.y = y
			a_out.y = y
			b_in.y = y
			b_out.y = y
			var drop := Vector3(0.0, -riser, 0.0)
			buf.set_color(Pal.SLATE)
			buf.quad(a_in, b_in, b_out, a_out, _L, 0.0, 0.0, _L)
			buf.set_color(Pal.STONE)
			buf.quad(a_in, a_out, a_out + drop, a_in + drop, 0.0, 0.0, 0.0, 0.0)
			# the stair's flank towards the road
			var foot := maxf(y - 1.3, ground)
			buf.quad(a_in, b_in, Vector3(b_in.x, foot, b_in.z), Vector3(a_in.x, foot, a_in.z), 0.0, 0.0, 0.0, 0.0)
		# cheek wall outside the stairs, lantern posts standing on it
		var w_out := outer + 1.3
		var s_from := s0 - 1.0
		var s_to := s1 + PODIUM_UP
		var m := 12
		for k in m:
			var sa := lerpf(s_from, s_to, float(k) / m)
			var sb := lerpf(s_from, s_to, float(k + 1) / m)
			var ya := t.pos_at(sa).y + 1.1
			var yb := t.pos_at(sb).y + 1.1
			var pa_in := t.to_world(sa, sx * outer, 0.0)
			var pa_out := t.to_world(sa, sx * w_out, 0.0)
			var pb_in := t.to_world(sb, sx * outer, 0.0)
			var pb_out := t.to_world(sb, sx * w_out, 0.0)
			pa_in.y = ya
			pa_out.y = ya
			pb_in.y = yb
			pb_out.y = yb
			buf.set_color(Pal.STONE)
			buf.quad(pa_in, pb_in, pb_out, pa_out, _L, 0.0, _L, _L if k == 0 else 0.0)
			buf.quad(pa_out, pb_out, Vector3(pb_out.x, ground, pb_out.z), Vector3(pa_out.x, ground, pa_out.z), 0.0, 0.0, 0.0, _L if k == 0 else 0.0)
			buf.quad(pa_in, pb_in, Vector3(pb_in.x, maxf(yb - 2.4, ground), pb_in.z), Vector3(pa_in.x, maxf(ya - 2.4, ground), pa_in.z), 0.0, 0.0, 0.0, 0.0)
			if k == 0:
				buf.quad(pa_in, pa_out, Vector3(pa_out.x, ground, pa_out.z), Vector3(pa_in.x, ground, pa_in.z), 0.0, _L, 0.0, _L)
		for k in 6:
			var sp := s0 + 3.0 + k * 7.6
			var post := TaipeiKit.standing(t, sp, sx * (outer + 0.65), t.pos_at(sp).y + 1.1, 180.0 if sx > 0.0 else 0.0)
			post = post * Transform3D(Basis.from_scale(Vector3(1.0, 0.76, 1.0)), Vector3.ZERO)
			site.posts.append(post)
			site.hang(post * Vector3(1.1, 4.8, 0.0), Pal.LANTERN_RED if k % 2 == 0 else Pal.LANTERN_ORANGE, 1.15)
	# under the road: the ramp's own body, up to just under the street's deck
	var pts := PackedVector3Array()
	var sides := PackedVector3Array()
	var count := int(ceil((s1 - s0) / 3.0))
	for k in count + 1:
		var sk := lerpf(s0 - 0.5, s1, float(k) / count)
		pts.append(t.to_world(sk, 0.0, -0.3))
		sides.append(t.right_at(sk) * inner)
	buf.set_color(Pal.ASPHALT_LIGHT)
	buf.ribbon(pts, sides, _L, 0.0)


# ---------------------------------------------------------------------------
# the podium: two tiers of stone under and beside the road on the terrace
# ---------------------------------------------------------------------------

static func _podium(site: Site) -> void:
	var buf := site.steps
	var ground := TaipeiSky.GROUND_Y
	var top := site.terrace_y
	var mid := top * 0.5                       # height of the lower tier above the street
	var step := mid - top                      # the lower tier's floor in terrace heights
	var a_end := site.hall_len + PODIUM_EAST
	var up := site.hw + UPPER_TIER
	var low := site.hw + LOWER_TIER
	var inner := site.side
	var cheek := site.hw + STAIR_OUT + 1.3
	var main := site.hall(1)
	var a_mid := (main.x + main.y) * 0.5
	# under the road: 0.3 m below the surface, across the corridor's width
	buf.set_color(Pal.ASPHALT_LIGHT)
	buf.quad(site.at(0.0, -inner, -0.3), site.at(0.0, inner, -0.3), site.at(a_end, inner, -0.3), site.at(a_end, -inner, -0.3), 0.0, _L, _L, _L)
	for sx: float in [-1.0, 1.0]:
		# the kerb between that strip and the floor beside it
		buf.set_color(Pal.SLATE)
		buf.quad(site.at(0.0, sx * inner), site.at(a_end, sx * inner), site.at(a_end, sx * inner, -0.3), site.at(0.0, sx * inner, -0.3), _L, 0.0, 0.0, 0.0)
		# floors: the upper tier (the stairs run into it between the cheek walls), the lower tier's walk
		buf.set_color(Pal.SLATE)
		buf.quad(site.at(0.0, sx * inner), site.at(a_end, sx * inner), site.at(a_end, sx * cheek), site.at(0.0, sx * cheek), 0.0, _L, 0.0, 0.0)
		buf.quad(site.at(PODIUM_UP, sx * cheek), site.at(a_end, sx * cheek), site.at(a_end, sx * up), site.at(PODIUM_UP, sx * up), 0.0, _L, _L, _L)
		buf.set_color(Pal.CONCRETE)
		buf.quad(site.at(PODIUM_UP, sx * up, step), site.at(a_end, sx * up, step), site.at(a_end, sx * low, step), site.at(PODIUM_UP, sx * low, step), 0.0, _L, _L, 0.0)
		buf.quad(site.at(PODIUM_LOW, sx * cheek, step), site.at(PODIUM_UP, sx * cheek, step), site.at(PODIUM_UP, sx * low, step), site.at(PODIUM_LOW, sx * low, step), _L, 0.0, _L, _L)
		# retaining walls: the long sides and the west fronts of both tiers
		var out := site.terrace.basis.x * sx
		var west := site.terrace.basis.z
		_panel_wall(buf, site.at(PODIUM_UP, sx * up), site.at(a_end, sx * up), top - mid, out)
		_panel_wall(buf, site.at(PODIUM_LOW, sx * low, step), site.at(a_end, sx * low, step), mid - ground, out)
		_panel_wall(buf, site.at(PODIUM_UP, sx * cheek), site.at(PODIUM_UP, sx * up), top - mid, west)
		_panel_wall(buf, site.at(PODIUM_LOW, sx * cheek, step), site.at(PODIUM_LOW, sx * low, step), mid - ground, west)
		# balustrades: the upper tier's west front and its long edge (open where the stairs
		# go down), the lower tier's west front
		site.rail(site.at(PODIUM_UP + 0.3, sx * cheek), site.at(PODIUM_UP + 0.3, sx * (up - 0.3)))
		site.rail(site.at(PODIUM_UP + 0.3, sx * (up - 0.3)), site.at(a_mid - 3.2, sx * (up - 0.3)))
		site.rail(site.at(a_mid + 3.2, sx * (up - 0.3)), site.at(a_end - 0.3, sx * (up - 0.3)))
		site.rail(site.at(PODIUM_LOW + 0.3, sx * cheek, step), site.at(PODIUM_LOW + 0.3, sx * (low - 0.3), step))
		# a parapet along the lower tier's long edge, open at the stairs
		buf.set_color(Pal.STONE)
		for part: Vector2 in [Vector2(PODIUM_LOW, a_mid - 3.2), Vector2(a_mid + 3.2, a_end)]:
			buf.box(site.tf((part.x + part.y) * 0.5, sx * (low - 0.3), step + 0.45), Vector3(0.5, 0.9, part.y - part.x), _L)
		# stairs down to the courts on the main hall's axis: upper tier to lower, lower to the ground
		var yaw := 0.0 if sx > 0.0 else 180.0
		_flight(buf, site.tf(a_mid, sx * up, 0.0, yaw), top - mid, LOWER_TIER - UPPER_TIER - 0.4, 6.0)
		_flight(buf, site.tf(a_mid, sx * low, step, yaw), mid - ground, 7.0, 6.0)
	# the east end: the upper tier either side of the road and under it, the lower tier across
	var east := -site.terrace.basis.z
	for sx: float in [-1.0, 1.0]:
		_panel_wall(buf, site.at(a_end, sx * inner), site.at(a_end, sx * up), top - mid, east)
	_panel_wall(buf, site.at(a_end, -inner, -0.3), site.at(a_end, inner, -0.3), top - mid - 0.3, east)
	_panel_wall(buf, site.at(a_end, -low, step), site.at(a_end, low, step), mid - ground, east)


# ---------------------------------------------------------------------------
# the halls
# ---------------------------------------------------------------------------

# What every hall has: the frame of columns and beams of its nave and aisles, lanterns
# under every cross beam, ceilings, end walls with altars, the walls of its two fronts.
# `hall` is the frame of its middle on the terrace floor, `d` half its depth along the
# road, `inner_rows` whether the lines between the two fronts have aisle columns too,
# `well` the half-size of the hole a caisson needs in the ceiling (0: none).
static func _hall_frame(site: Site, hall: Transform3D, d: float, inner_rows: bool, altars_per_side: int, well: float = 0.0) -> void:
	var buf := site.halls
	var nave := site.hw + NAVE
	var aisle := site.hw + AISLE
	var wall := site.hw + END_WALL
	var bays := maxi(2, int(round(2.0 * d / 6.6)))
	var beam_y := COL_TALL + BEAM * 0.5
	var paint: Array[Color] = [Pal.JADE_ROOF, Pal.GOLD, Pal.AWNING_BLUE, Pal.GOLD]
	for k in bays + 1:
		var z := d - 2.0 * d * k / bays
		var front := k == 0 or k == bays
		for sx: float in [-1.0, 1.0]:
			site.columns.append(hall * _at(sx * nave, 0.0, z))
			if front or inner_rows:
				site.columns.append(hall * _at(sx * aisle, 0.0, z))
			if front:
				site.columns.append(hall * _at(sx * (wall - 0.2), 0.0, z))
		# the cross beam and its painted face towards the oncoming road
		var reach := wall if front else nave
		buf.set_color(Pal.DEEP_RED)
		buf.box(hall * _at(0.0, beam_y, z), Vector3(reach * 2.0, BEAM, 0.7), _L)
		var cells := 6
		for c in cells:
			var x0 := -nave + 0.8 + (nave * 2.0 - 1.6) * c / cells
			var x1 := -nave + 0.8 + (nave * 2.0 - 1.6) * (c + 1) / cells
			buf.set_glow(paint[c % 4], 1)
			buf.quad(hall * Vector3(x0 + 0.12, COL_TALL + 0.1, z + 0.36), hall * Vector3(x1 - 0.12, COL_TALL + 0.1, z + 0.36),
					hall * Vector3(x1 - 0.12, COL_TALL + BEAM - 0.1, z + 0.36), hall * Vector3(x0 + 0.12, COL_TALL + BEAM - 0.1, z + 0.36), _L, _L, _L, _L)
		# five lanterns under it
		for c in 5:
			site.hang(hall * Vector3((c - 2) * 4.0, COL_TALL, z), Pal.LANTERN_RED if (c + k) % 3 != 0 else Pal.LANTERN_ORANGE)
	for sx: float in [-1.0, 1.0]:
		# beams along the nave, the aisle's ceiling, the dark floor of the aisle
		buf.set_color(Pal.DEEP_RED)
		buf.box(hall * _at(sx * nave, beam_y, 0.0), Vector3(0.7, BEAM, d * 2.0), _L)
		buf.set_color(Pal.WOOD_DARK)
		buf.quad(hall * Vector3(sx * nave, COL_TALL + BEAM, -d), hall * Vector3(sx * wall, COL_TALL + BEAM, -d),
				hall * Vector3(sx * wall, COL_TALL + BEAM, d), hall * Vector3(sx * nave, COL_TALL + BEAM, d))
		buf.set_color(Pal.ASPHALT_LIGHT)
		buf.quad(hall * Vector3(sx * site.side, 0.06, -d), hall * Vector3(sx * wall, 0.06, -d),
				hall * Vector3(sx * wall, 0.06, d), hall * Vector3(sx * site.side, 0.06, d), _L, 0.0, _L, 0.0)
		# the end wall, round windows outside, altars inside
		buf.set_color(Pal.DEEP_RED)
		buf.box(hall * _at(sx * (wall + 0.3), (COL_TALL + BEAM) * 0.5, 0.0), Vector3(0.6, COL_TALL + BEAM, d * 2.0), _L)
		buf.set_color(Pal.STONE)
		buf.box(hall * _at(sx * (wall + 0.34), 0.5, 0.0), Vector3(0.62, 1.0, d * 2.0 + 0.1), _L)
		for k in 2:
			site.windows.append(hall * _at(sx * (wall + 0.6), 4.6, (k - 0.5) * d, 90.0 * sx))
		for k in altars_per_side:
			var z := (float(k) + 0.5) / altars_per_side * 2.0 * (d - 4.0) - (d - 4.0)
			site.altars.append(hall * _at(sx * wall, 0.0, z, -90.0 * sx))
		# the walls of the two fronts, set back behind the porch, each with a lit doorway
		for sz: float in [1.0, -1.0]:
			var z := sz * (d - 3.2)
			buf.set_color(Pal.DEEP_RED)
			buf.box(hall * _at(sx * ((nave + wall) * 0.5 + 0.3), COL_TALL * 0.5, z), Vector3(wall - nave - 0.6, COL_TALL, 0.4), _L)
			var door := hall * _at(sx * (nave + 4.4), 0.0, z + sz * 0.22)
			buf.set_color(Pal.GOLD)
			buf.quad(door * Vector3(-1.75, 0.0, 0.0), door * Vector3(1.75, 0.0, 0.0), door * Vector3(1.75, 5.5, 0.0), door * Vector3(-1.75, 5.5, 0.0), 0.0, _L, _L, _L)
			buf.set_glow(Pal.WINDOW_WARM, 3)
			buf.quad(door * Vector3(-1.4, 0.0, sz * 0.03), door * Vector3(1.4, 0.0, sz * 0.03), door * Vector3(1.4, 5.1, sz * 0.03), door * Vector3(-1.4, 5.1, sz * 0.03), 0.0, _L, _L, _L)
			if sz > 0.0:
				site.windows.append(hall * _at(sx * (wall - 3.6), 4.4, z + 0.2))
	# The nave's ceiling: dark red with a grid of gold, closed at its sides down to the
	# beams. `well` > 0 leaves a square hole of that half-size in its middle with the
	# corners cut off: the mouth of an eight-sided caisson.
	var cz := d - 2.6
	buf.set_color(Pal.DEEP_RED)
	var parts: Array[Rect2] = [Rect2(-nave, -cz, nave * 2.0, cz * 2.0)]
	if well > 0.0:
		parts = [Rect2(-nave, -cz, nave * 2.0, cz - well), Rect2(-nave, well, nave * 2.0, cz - well),
				Rect2(-nave, -well, nave - well, well * 2.0), Rect2(well, -well, nave - well, well * 2.0)]
		var cut := well * tan(PI / 8.0)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				buf.tri(hall * Vector3(sx * well, CEILING, sz * well), hall * Vector3(sx * well, CEILING, sz * cut), hall * Vector3(sx * cut, CEILING, sz * well))
	for part in parts:
		buf.quad(hall * Vector3(part.position.x, CEILING, part.position.y), hall * Vector3(part.end.x, CEILING, part.position.y),
				hall * Vector3(part.end.x, CEILING, part.end.y), hall * Vector3(part.position.x, CEILING, part.end.y))
	for sx: float in [-1.0, 1.0]:
		buf.quad(hall * Vector3(sx * nave, COL_TALL + BEAM, -cz), hall * Vector3(sx * nave, COL_TALL + BEAM, cz),
				hall * Vector3(sx * nave, CEILING, cz), hall * Vector3(sx * nave, CEILING, -cz))
	buf.set_glow(Pal.GOLD, 1)
	var y := CEILING - 0.05
	var rows := maxi(2, int(round(2.0 * cz / 3.4)))
	for k in range(1, 6):
		var x := -nave + nave * 2.0 * k / 6.0
		for span: Vector2 in _clear_of(-cz, cz, well if absf(x) < well else 0.0):
			buf.quad(hall * Vector3(x - 0.09, y, span.x), hall * Vector3(x + 0.09, y, span.x), hall * Vector3(x + 0.09, y, span.y), hall * Vector3(x - 0.09, y, span.y))
	for k in range(1, rows):
		var z := -cz + 2.0 * cz * k / rows
		for span: Vector2 in _clear_of(-nave, nave, well if absf(z) < well else 0.0):
			buf.quad(hall * Vector3(span.x, y, z - 0.09), hall * Vector3(span.y, y, z - 0.09), hall * Vector3(span.y, y, z + 0.09), hall * Vector3(span.x, y, z + 0.09))


# The stretch from .. to as one span, or as the two spans either side of -gap .. gap.
static func _clear_of(from: float, to: float, gap: float) -> Array[Vector2]:
	if gap <= 0.0:
		return [Vector2(from, to)]
	return [Vector2(from, -gap), Vector2(gap, to)]


# The two leaves of a hall's great door, standing open against the sides of the nave:
# `z` is where the doorway is, `into` (+1 / -1) the way the leaves swing in from it.
static func _door_leaves(site: Site, hall: Transform3D, z: float, into: float) -> void:
	var buf := site.halls
	var x := site.side + 0.35
	for sx: float in [-1.0, 1.0]:
		var mid := hall * _at(sx * x, 4.2, z + into * 3.6)
		buf.set_color(Pal.DEEP_RED)
		buf.box(mid, Vector3(0.22, 8.2, 5.6), _L)
		buf.set_color(Pal.GOLD)
		for k in 3:
			var y := -2.8 + k * 2.8
			buf.quad(mid * Vector3(-sx * 0.13, y - 0.18, -2.6), mid * Vector3(-sx * 0.13, y - 0.18, 2.6),
					mid * Vector3(-sx * 0.13, y + 0.18, 2.6), mid * Vector3(-sx * 0.13, y + 0.18, -2.6), _L, _L, _L, _L)


# A plain gable wall filling the end of a roof above an end wall: cream, from the top of
# the wall up to the roof `r` (its lip at height `lip` above the floor of `hall`).
static func _gable_fill(buf: ToonBuf, hall: Transform3D, r: TempleParts.Roof, lip: float, x: float, d: float) -> void:
	var u := clampf(x / r.half_len, -1.0, 1.0)
	var base := COL_TALL + BEAM
	var n := 6
	buf.set_color(Pal.CREAM_WALL)
	for k in n:
		var z0 := -d + 2.0 * d * k / n
		var z1 := -d + 2.0 * d * (k + 1) / n
		var y0 := lip + r.height(u, absf(z0) / r.half_span) - 0.1
		var y1 := lip + r.height(u, absf(z1) / r.half_span) - 0.1
		buf.quad(hall * Vector3(x, base, z0), hall * Vector3(x, base, z1), hall * Vector3(x, y1, z1), hall * Vector3(x, y0, z0), _L, 0.0, 0.0, 0.0)


# Lanterns under a hall's west eave, either side of the road's width.
static func _eave_lanterns(site: Site, hall: Transform3D, d: float, count: int, pitch: float) -> void:
	for sx: float in [-1.0, 1.0]:
		for k in count:
			site.hang(hall * Vector3(sx * (site.hw + NAVE + 1.4 + k * pitch), EAVE - TempleParts.FASCIA + 0.1, d + OVERHANG - 0.3))


static func _front_hall(site: Site) -> void:
	var buf := site.halls
	var span := site.hall(0)
	var d := (span.y - span.x) * 0.5
	var hall := site.tf((span.x + span.y) * 0.5)
	var nave := site.hw + NAVE
	var wall := site.hw + END_WALL
	_hall_frame(site, hall, d, false, 1)
	# the lower roof over the whole hall
	var low := TempleParts.Roof.new(wall + 2.8, d + OVERHANG, (d + OVERHANG) * 0.46)
	low.ridge_lift = 1.7
	low.corner_lift = 1.1
	low.corner_reach = 6.0
	low.nu = 24
	low.nv = 5
	var low_xf := hall * _at(0.0, EAVE, 0.0)
	TempleParts.roof(buf, low_xf, low, 0.6, -1.0)
	for sx: float in [-1.0, 1.0]:
		_gable_fill(buf, hall, low, EAVE, sx * (wall + 0.3), d)
	# the raised middle: a second storey over the nave with its own roof, so that the
	# ridge is in three parts
	var tower_x := nave + 0.8
	var tower_z := 5.5
	var up_lip := 14.2
	buf.set_color(Pal.DEEP_RED)
	_storey(buf, hall, Vector2(tower_x, tower_z), CEILING + 0.1, up_lip + 0.6)
	var up := TempleParts.Roof.new(tower_x + 2.6, tower_z + 2.8, 3.8)
	up.ridge_lift = 1.6
	up.corner_lift = 1.0
	up.nu = 14
	up.nv = 4
	var up_xf := hall * _at(0.0, up_lip, 0.0)
	TempleParts.roof(buf, up_xf, up, 0.5, -1.0)
	TempleParts.ridge(buf, up_xf, up, 0.95, 0.55, 3.6, 3.6, 8)
	var split := tower_x / low.half_len
	TempleParts.ridge(buf, low_xf, low, 0.9, 0.5, 3.4, 0.0, 5, -1.0, -split)
	TempleParts.ridge(buf, low_xf, low, 0.9, 0.5, 0.0, 3.4, 5, split, 1.0)
	# the temple's name between the two eaves, lit windows either side of it
	var face := hall * _at(0.0, 0.0, tower_z)
	_board(buf, face * _at(0.0, 12.95, 0.2), Vector2(8.2, 2.5), _reversed(TEXT_TEMPLE), 1.65, false, Pal.GOLD_GLOW, 5, 0.09)
	buf.set_glow(Pal.WINDOW_WARM, 2)
	for sx: float in [-1.0, 1.0]:
		for k in 2:
			var x := sx * (5.9 + k * 3.0)
			buf.quad(face * Vector3(x - 1.2, 12.2, 0.05), face * Vector3(x + 1.2, 12.2, 0.05), face * Vector3(x + 1.2, 13.7, 0.05), face * Vector3(x - 1.2, 13.7, 0.05), _L, _L, _L, _L)
	# the west gate: open door leaves, boards on the columns either side of the road
	_door_leaves(site, hall, d - 0.8, -1.0)
	for sx: float in [-1.0, 1.0]:
		_board(buf, hall * _at(sx * nave, 4.6, d + 0.75), Vector2(1.5, 3.6), TEXT_LUCK if sx < 0.0 else TEXT_PEACE, 1.15, true)
	_eave_lanterns(site, hall, d, 5, 2.6)


static func _main_hall(site: Site) -> void:
	var buf := site.halls
	var span := site.hall(1)
	var d := (span.y - span.x) * 0.5
	var hall := site.tf((span.x + span.y) * 0.5)
	var wall := site.hw + END_WALL
	var well_radius := 7.2
	_hall_frame(site, hall, d, true, 3, well_radius * cos(PI / 8.0))
	# lower eave all round, the upper storey standing back from it
	var in_x := wall - 3.7
	var in_z := d - 5.0
	var drop := 3.9
	TempleParts.skirt(buf, hall * _at(0.0, EAVE, 0.0), Vector2(in_x, in_z), Vector2(wall + OVERHANG, d + OVERHANG), drop, 1.2, 20, 14, 3, true)
	var storey_y := EAVE + drop - 0.2
	var up_lip := storey_y + 2.7
	buf.set_color(Pal.CREAM_WALL)
	_storey(buf, hall, Vector2(in_x, in_z), storey_y, up_lip + 0.4)
	# a band of lit lattice windows round the upper storey
	buf.set_glow(Pal.WINDOW_WARM, 2)
	for q in 4:
		var turn := hall * Transform3D(Basis(Vector3.UP, PI * 0.5 * q), Vector3.ZERO)
		var half := in_x if q % 2 == 0 else in_z
		var out := in_z if q % 2 == 0 else in_x
		var n := int(half * 2.0 / 2.8)
		for k in n:
			var x0 := -half + 0.9 + (half * 2.0 - 1.8) * k / n
			var x1 := -half + 0.9 + (half * 2.0 - 1.8) * (k + 1) / n
			buf.quad(turn * Vector3(x0 + 0.2, storey_y + 0.75, out + 0.05), turn * Vector3(x1 - 0.2, storey_y + 0.75, out + 0.05),
					turn * Vector3(x1 - 0.2, storey_y + 2.1, out + 0.05), turn * Vector3(x0 + 0.2, storey_y + 2.1, out + 0.05), _L, _L, _L, _L)
	# the great roof: hip-and-gable, the ridge across the road
	var top := TempleParts.Roof.new(in_x - 3.0, in_z + 3.0, (in_z + 3.0) * 0.47)
	top.hip = 6.0
	top.hip_row = 2
	top.ridge_lift = 2.1
	top.corner_lift = 1.3
	top.corner_reach = 6.0
	top.nu = 22
	top.nv = 5
	var top_xf := hall * _at(0.0, up_lip, 0.0)
	TempleParts.roof(buf, top_xf, top, 0.8, -1.0)
	TempleParts.ridge(buf, top_xf, top, 1.15, 0.6, 4.2, 4.2, 10)
	# two dragons on the ridge reaching for the pearl
	var ridge_y := up_lip + top.rise + 1.15
	TempleParts.pearl(buf, hall * _at(0.0, ridge_y, 0.0))
	for sx: float in [-1.0, 1.0]:
		var lift := top.ridge_lift * pow(7.4 / top.half_len, 2.2)
		TempleParts.dragon(buf, hall * _at(sx * 7.4, ridge_y + lift, 0.0, 0.0 if sx < 0.0 else 180.0) * _scaled(1.5), 6.4)
	# the caisson: an eight-sided well of painted steps in the middle of the ceiling
	var well := hall * _at(0.0, CEILING, 0.0, 22.5)
	var rings: Array = [[well_radius, 0.0, well_radius, 1.1, Pal.VERMILION], [well_radius, 1.1, 5.6, 1.1, Pal.GOLD], [5.6, 1.1, 5.6, 2.1, Pal.JADE_ROOF],
			[5.6, 2.1, 4.0, 2.1, Pal.GOLD], [4.0, 2.1, 4.0, 3.0, Pal.VERMILION], [4.0, 3.0, 2.4, 3.0, Pal.GOLD]]
	for ring: Array in rings:
		buf.set_glow(ring[4], 1)
		buf.lathe(well, PackedVector2Array([Vector2(ring[0], ring[1]), Vector2(ring[2], ring[3])]), 8, _L, true, 40.0, false)
	buf.set_glow(Pal.PAPER_GLOW, 3)
	buf.lathe(well, PackedVector2Array([Vector2(2.4, 3.0), Vector2(0.0, 3.5)]), 8, _L, true, 40.0, false)
	_eave_lanterns(site, hall, d, 5, 2.6)


static func _rear_hall(site: Site) -> void:
	var buf := site.halls
	var span := site.hall(2)
	var d := (span.y - span.x) * 0.5
	var hall := site.tf((span.x + span.y) * 0.5)
	var wall := site.hw + END_WALL
	_hall_frame(site, hall, d, false, 1)
	var r := TempleParts.Roof.new(wall + 2.8, d + OVERHANG, (d + OVERHANG) * 0.48)
	r.ridge_lift = 1.8
	r.corner_lift = 1.1
	r.corner_reach = 6.0
	r.nu = 24
	r.nv = 4
	var r_xf := hall * _at(0.0, EAVE, 0.0)
	TempleParts.roof(buf, r_xf, r, 0.5, -1.0)
	TempleParts.ridge(buf, r_xf, r, 0.95, 0.55, 3.6, 3.6, 10)
	TempleParts.pearl(buf, hall * _at(0.0, EAVE + r.rise + 0.95, 0.0))
	for sx: float in [-1.0, 1.0]:
		_gable_fill(buf, hall, r, EAVE, sx * (wall + 0.3), d)
	# the east gate
	_door_leaves(site, hall, -d + 0.8, 1.0)


# The two courts between the halls: walls closing their sides, stone lanterns, and
# strings of lanterns across the road from mast to mast.
static func _courts(site: Site) -> void:
	var buf := site.halls
	var nave := site.hw + NAVE
	var wall := site.hw + END_WALL
	var tints: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.PAPER_GLOW]
	for c in 2:
		var a0 := site.hall(c).y
		var a1 := site.hall(c + 1).x
		for sx: float in [-1.0, 1.0]:
			_wall(buf, PackedVector3Array([site.at(a0, sx * (wall + 0.3)), site.at(a1, sx * (wall + 0.3))]), 5.2)
			site.windows.append(site.tf((a0 + a1) * 0.5, sx * (wall - 0.02), 2.8, -90.0 * sx))
			site.stone_lanterns.append(site.tf((a0 + a1) * 0.5, sx * (nave + 4.0)))
		var strings := 3 if a1 - a0 > 16.0 else 2
		var mast_x := nave + 0.7
		var mast_y := 10.4
		for k in strings:
			var a := a0 + OVERHANG + (a1 - a0 - 2.0 * OVERHANG) * (k + 0.5) / strings
			for sx: float in [-1.0, 1.0]:
				site.posts.append(site.tf(a, sx * mast_x, 0.0, 180.0 if sx > 0.0 else 0.0) * Transform3D(Basis.from_scale(Vector3(1.0, mast_y / 5.0, 1.0)), Vector3.ZERO))
			var cable := PackedVector3Array()
			for j in 7:
				var u := (j - 3) / 3.0
				cable.append(site.at(a, u * mast_x, mast_y - 0.3 - 1.1 * (1.0 - u * u)))
				var ul := (j - 3) / 3.5
				site.hang(site.at(a, ul * mast_x, mast_y - 0.36 - 1.1 * (1.0 - ul * ul)), tints[(j + k) % 3])
			buf.set_color(Pal.RUBBER)
			buf.tube(cable, 0.035, 3)


# ---------------------------------------------------------------------------
# north of the road: the pagoda and its precinct; the side hall on the boulevard's axis
# ---------------------------------------------------------------------------

# A side hall: a red house with a porch of four columns, lit doors and a swallowtail
# roof, its front towards +Z of xf (origin on the ground under its middle).
static func _side_hall(site: Site, buf: ToonBuf, xf: Transform3D, half_len: float = 10.0) -> void:
	buf.set_color(Pal.STONE)
	buf.box(xf * _at(0.0, 0.5, 0.6), Vector3(half_len * 2.0 + 3.0, 1.0, 13.0), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(xf * _at(0.0, 3.9, -1.0), Vector3(half_len * 2.0, 5.8, 8.0), _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	for k in 3:
		var x := (k - 1) * half_len * 0.62
		buf.quad(xf * Vector3(x - 1.3, 1.0, 3.05), xf * Vector3(x + 1.3, 1.0, 3.05), xf * Vector3(x + 1.3, 5.0, 3.05), xf * Vector3(x - 1.3, 5.0, 3.05), _L, _L, _L, _L)
	for k in 4:
		site.columns.append(xf * _at((k - 1.5) * half_len * 0.62, 1.0, 5.6) * _scaled(5.9 / COL_TALL))
	buf.set_color(Pal.DEEP_RED)
	buf.box(xf * _at(0.0, 7.1, 5.6), Vector3(half_len * 2.0, 0.5, 0.6), _L)
	var r := TempleParts.Roof.new(half_len + 1.8, 7.6, 3.6)
	r.ridge_lift = 1.3
	r.corner_lift = 0.9
	r.nu = 12
	r.nv = 3
	var r_xf := xf * _at(0.0, 7.1, 0.4)
	TempleParts.roof(buf, r_xf, r, 0.6, -1.0)
	TempleParts.ridge(buf, r_xf, r, 0.8, 0.5, 3.0, 3.0, 6)
	# gables
	buf.set_color(Pal.CREAM_WALL)
	for sx: float in [-1.0, 1.0]:
		buf.tri(xf * Vector3(sx * half_len, 6.8, -5.0), xf * Vector3(sx * half_len, 6.8, 3.0), xf * Vector3(sx * half_len, 10.4, 0.4), _L, 0.0, 0.0)


static func _north(site: Site) -> void:
	var buf := site.north
	var t := site.track
	var ground := TaipeiSky.GROUND_Y
	var gy := ground - site.terrace_y            # the ground in terrace heights
	var low := site.hw + LOWER_TIER
	var main := site.hall(1)
	var a_mid := (main.x + main.y) * 0.5
	var a_west := float(site.f["steps_in"]) - 3.0 - float(site.f["hall_in"])
	var a_east := site.hall_len + 6.4
	# the precinct: a lawn from the podium to the north wall
	_ground(buf, site, a_west, PODIUM_LOW, -NORTH_WALL, -(site.hw + STAIR_OUT + 1.35), ground + 0.02, Pal.GRASS, 1)
	_ground(buf, site, PODIUM_LOW, a_east, -NORTH_WALL, -low, ground + 0.02, Pal.GRASS, 1)
	# the pagoda, north of the main hall, in a paved round with stone lanterns
	var p := site.tf(a_mid - 8.0, -(low + 36.0), gy, 90.0)
	TempleParts.pagoda(buf, p)
	buf.set_color(Pal.CONCRETE)
	var paved := PackedVector3Array()
	for k in 16:
		var a := TAU * k / 16.0
		paved.append(p * Vector3(cos(a) * 21.0, 0.1, sin(a) * 21.0))
	buf.poly(paved, _L)
	for k in 8:
		var a := TAU * k / 8.0 + PI / 8.0
		site.stone_lanterns.append(p * Transform3D(Basis.from_scale(Vector3.ONE * 1.2), Vector3(cos(a) * 17.5, 0.1, sin(a) * 17.5)))
	# a side hall east of it, looking south; banyans
	_side_hall(site, buf, site.tf(a_mid + 36.0, -(low + 46.0), gy, 90.0), 9.0)
	var trees: Array[Vector2] = [Vector2(a_mid - 44.0, -(low + 18.0)), Vector2(a_mid - 36.0, -(low + 52.0)), Vector2(a_mid + 22.0, -(low + 14.0)),
			Vector2(a_mid + 2.0, -(low + 70.0)), Vector2(a_mid - 70.0, -(low + 40.0))]
	for i in trees.size():
		site.banyans.append(site.tf(trees[i].x, trees[i].y, gy, 55.0 * i) * _scaled(1.0 + 0.12 * (i % 3)))
	# the precinct wall: north from the bend's garden wall, along the north side, back to the podium
	_wall(buf, PackedVector3Array([site.at(a_west, -(site.hw + 12.0), gy), site.at(a_west, -NORTH_WALL, gy),
			site.at(a_east, -NORTH_WALL, gy), site.at(a_east, -(low + 0.5), gy)]), 4.0)
	for k in 3:
		site.windows.append(site.tf(a_west - 0.32, -(site.hw + 24.0 + k * 11.0), gy + 2.2))
	# south of the podium: two banyans on the lawn
	site.banyans.append(site.tf(30.0, SOUTH_WALL - 12.0, gy, 20.0))
	site.banyans.append(site.tf(86.0, SOUTH_WALL - 14.0, gy, 130.0) * _scaled(1.15))
	# the side hall on the boulevard's axis, beyond the bend: what the gate frames
	var axis := TaipeiKit.standing(t, float(site.f["gate_in"]) - 2.0, 0.0, ground)
	_side_hall(site, site.gate, axis * _at(-5.0, 0.0, -104.0), 11.0)
	for k in 2:
		site.banyans.append(axis * _at(-30.0 + k * 52.0, 0.0, -96.0 - 10.0 * k, 90.0 * k))
