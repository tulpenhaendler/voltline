class_name TaipeiStreet
extends RefCounted
## The street of Neo Taipei (DESIGN.md section 15): the road of both laps and everything
## that belongs to it. TaipeiDresser makes the node build() returns Level.track_root.
##
## The road is cel-shaded asphalt that keeps the grid the player steers by: the edge
## codes of its triangles are inked in the game's cyan at wire brightness (bold edge
## lines, lane lines at half the half-width, a cross line every GRID_STEP samples, the
## centre line as dashes), on a dark navy fill. Far away the fill turns into a lit
## ribbon (the material's haze), as Coilspire's road does.
##
## Both laps are drawn: the main lap everywhere, and of every fork's alt lap the branch
## between the split and the merge. In the two overlap zones of a fork the alt road is
## only drawn from TrackFork.alt_inner_edge() outward: the rest of its width is the main
## road's surface. One quad row per sample interval, none where TrackPath.surface is 0,
## rails exactly where the wall byte is WALL_RAIL and at TrackPath.rail_out() (the karts
## feel the rail there), so what is seen is what TrackPath answers.
##
## Node tree (all at the level's origin):
##   Track
##     Road          MeshInstance3D, surfaces "main" and "alt" (the driving surfaces) and "deck"
##     Banks         shoulders and embankments where the road is near the ground, the islands of the fork
##     Paint         everything painted on the road (StreetPaint); metas "words", "bars", "kerbs"
##     Rails         the neon fences, one surface per colour (a colour per section)
##     Posts         MultiMesh: a post with a glowing cap every POST_STEP samples of rail; metas "origins", "tints"
##     Bollards      MultiMesh: along the edges without a rail; meta "origins"
##     Pads, PadsAlt boost pads of the main lap and of the alt branch (TrackMesher.pads)
##     Gate          the start gate; GateLanterns (MultiMesh) its lanterns
##     Noses         the crash cushions at the two noses of the fork

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _B := WireBuf.BOLD
const _D := WireBuf.DETAIL

const RAIL_HEIGHT := TrackMesher.RAIL_HEIGHT
const DECK_DEPTH := TrackMesher.DECK_DEPTH
const GRID_STEP := TrackMesher.GRID_STEP
const DECK_TRIM := 0.14            ## height of the lit strip along the top of the deck's sides (m)
const POST_STEP := 8               ## a rail post every this many samples
const BOLLARD_STEP := 6.0          ## metres between bollards along an edge without a rail
const NOSE_CLEAR := 3.8            ## a crash cushion's board stands where the island has this much room either side of its middle: all of it clear of both corridors
const PAVED_CLEAR := 5.4           ## the island behind a nose is paved until it has this much (m)
const WEDGE_HALF := 2.2            ## half-width of the hatched wedge where it reaches the nose (m)
const WEDGE_LEAD := 4.0            ## the wedge's point lies this far inside the split / the merge (m)
const LANE_ROWS: Array[float] = [92.0, 45.0]    ## the lane words and arrows begin this far before a split (m)
const LANE_WORD := 1.1             ## their lettering (m across the road)

## What far road turns into (as Coilspire's far_fill): a lit teal ribbon.
const FAR_ROAD := Color(0.08, 0.42, 0.56)

## Rail colours by section mark: [top rail, mid rail and post caps]. The rail tells you
## where you are: the game's magenta on the boulevard, lantern red and gold through the
## Dragon Gate and the temple, jade in the garden, cyan-white on the Sky Bridge, river
## blue, lantern orange in Market Street, pinks on the skyway and the loop, gold at the
## festival, red round the dragon. Each reads against asphalt and night.
const RAIL_COLORS: Dictionary = {
	"start": [LevelMat.RAIL, LevelMat.RAIL],
	"dragon_gate": [Color("#ff4a2a"), Color("#ffc23d")],
	"temple": [Color("#ff4a2a"), Color("#ffc23d")],
	"jade_garden": [Color("#2bf5a0"), Color("#2bf5a0")],
	"sky_bridge": [Color("#b4f1ff"), Color("#b4f1ff")],
	"riverside": [Color("#4f9bff"), Color("#4f9bff")],
	"night_market": [Color("#ff8a2b"), Color("#ff8a2b")],
	"lantern_skyway": [Color("#ff4fa8"), Color("#ff4fa8")],
	"ferris_loop": [Color("#ff9be0"), Color("#ff9be0")],
	"lantern_festival": [Color("#ffc23d"), Color("#ffc23d")],
	"dragon_hairpin": [Color("#ff3528"), Color("#ff3528")],
}


## One lap as the street draws it: the whole main lap, or the branch of an alt lap.
class Lap:
	var t: TrackPath
	var index: int = 0             ## 0 the main lap, 1 + k the alt lap of fork k
	var from: int = 0              ## first sample interval drawn
	var to: int = 0                ## one past the last
	var fork: TrackFork            ## the fork whose alt lap this is; null for the main lap
	var beside: Array[PackedByteArray] = []    ## StreetBanks.plan(): what is beside the road, per side and interval
	var marks: PackedStringArray   ## section mark of every interval


## [top, mid] rail colours of a section mark.
static func rail_colors(mark: String) -> Array:
	return RAIL_COLORS.get(mark, [LevelMat.RAIL, LevelMat.RAIL])


# ---------------------------------------------------------------------------
# materials
# ---------------------------------------------------------------------------

## The driving surface: asphalt in one calm tone whichever way the road is turned (it
## banks, climbs a tower and loops), the grid inked in cyan at wire brightness.
static func road_material() -> ShaderMaterial:
	var mat := LevelMat.toon(LevelMat.ROAD, 2.8, 1.7, Pal.ASPHALT)
	mat.set_shader_parameter("detail_fade_start", 90.0)
	mat.set_shader_parameter("detail_fade_end", 240.0)
	mat.set_shader_parameter("far_dim", 0.55)
	mat.set_shader_parameter("band_hi", 0.2)
	mat.set_shader_parameter("band_lo", -0.6)
	mat.set_shader_parameter("shade_gain", 0.8)
	return LevelMat.toon_haze(mat, 150.0, 520.0, FAR_ROAD)


## Deck, banks, gate, cushions: ordinary cel shading with dark ink.
static func solid_material() -> ShaderMaterial:
	return LevelMat.toon_haze(LevelMat.toon(), 150.0, 700.0)


## Paint: emissive faces without outlines, dimming into the road far away.
static func paint_material() -> ShaderMaterial:
	return LevelMat.toon_haze(LevelMat.toon(), 260.0, 700.0)


## The see-through fence of TrackMesher.rails(), in one colour.
static func rail_material(color: Color) -> ShaderMaterial:
	var mat := Wire.material(color, 2.7, Color.BLACK, 1.9, true)
	mat.set_shader_parameter("back_dim", 1.0)
	mat.set_shader_parameter("detail_fade_start", 60.0)
	mat.set_shader_parameter("detail_fade_end", 170.0)
	return mat


# ---------------------------------------------------------------------------
# build
# ---------------------------------------------------------------------------

## The street of `level` (which has its track, features and placements by now): one
## node named Track with everything under it, see the header.
static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Track"
	var main := level.track
	var solid := solid_material()

	# the laps and the forks between them
	var laps: Array[Lap] = []
	var forks: Array[StreetFork] = []
	var whole := Lap.new()
	whole.t = main
	whole.to = main.count
	laps.append(whole)
	for f: TrackFork in main.forks:
		var branch := Lap.new()
		branch.t = f.alt
		branch.index = laps.size()
		branch.fork = f
		branch.from = int(floor(f.split_s / f.alt.ds + 1.0e-4))
		branch.to = int(ceil(f.merge_alt / f.alt.ds - 1.0e-4))
		laps.append(branch)
		forks.append(StreetFork.new(main, f))
	for lap in laps:
		lap.marks = _interval_marks(lap.t)
		lap.beside = StreetBanks.plan(lap.t, lap.from, lap.to, _no_banks(level, lap))
	for k in forks.size():
		_cover_islands(laps[0], laps[1 + k], forks[k])

	# road and deck
	var tops: Array[ToonBuf] = [ToonBuf.new(), ToonBuf.new()]
	var deck := ToonBuf.new()
	for lap in laps:
		_road(tops[mini(lap.index, 1)], deck, lap)
	var road_mesh := ArrayMesh.new()
	var road_mat := road_material()
	var names: Array[String] = ["main", "alt"]
	for k in 2:
		if tops[k].add_to(road_mesh, road_mat):
			road_mesh.surface_set_name(road_mesh.get_surface_count() - 1, names[k])
	if deck.add_to(road_mesh, solid):
		road_mesh.surface_set_name(road_mesh.get_surface_count() - 1, "deck")
	var road_node := MeshInstance3D.new()
	road_node.name = "Road"
	road_node.mesh = road_mesh
	road_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(road_node)

	# banks and the islands of the forks
	var banks := ToonBuf.new()
	for lap in laps:
		StreetBanks.build(banks, lap.t, lap.from, lap.to, lap.beside)
	for sf in forks:
		for end in 2:
			StreetBanks.island(banks, sf, end, PAVED_CLEAR, 0.02)
	_add(root, banks.to_node("Banks", solid))

	# paint
	var paint := _paint(level, laps, forks)
	var paint_node := paint.buf.to_node("Paint", paint_material())
	if paint_node != null:
		paint_node.set_meta("words", paint.words)
		paint_node.set_meta("bars", paint.bars)
		paint_node.set_meta("kerbs", paint.kerbs)
		root.add_child(paint_node)

	# rails, their posts, bollards
	var rail_bufs: Dictionary = {}
	var post_xf: Array[Transform3D] = []
	var post_tint := PackedColorArray()
	var bollard_xf: Array[Transform3D] = []
	for lap in laps:
		_rails(rail_bufs, post_xf, post_tint, lap)
		_bollards(bollard_xf, lap)
	var rail_mesh := ArrayMesh.new()
	for key: String in rail_bufs:
		(rail_bufs[key] as WireBuf).add_to(rail_mesh, rail_material(Color(key)))
	if rail_mesh.get_surface_count() > 0:
		var rail_node := MeshInstance3D.new()
		rail_node.name = "Rails"
		rail_node.mesh = rail_mesh
		rail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(rail_node)
	# (a MultiMesh cannot be read back without a renderer: what was put in goes along as metas)
	if not post_xf.is_empty():
		var posts := LevelMat.toon_multimesh("Posts", StreetProps.post_mesh(RAIL_HEIGHT), solid, post_xf, post_tint)
		posts.set_meta("origins", _origins(post_xf))
		posts.set_meta("tints", post_tint)
		root.add_child(posts)
	if not bollard_xf.is_empty():
		var bollards := LevelMat.toon_multimesh("Bollards", StreetProps.bollard_mesh(), solid, bollard_xf)
		bollards.set_meta("origins", _origins(bollard_xf))
		root.add_child(bollards)

	# boost pads, each on its own lap
	for lap in laps:
		var list: Array = []
		for pad: Dictionary in level.boost_pads:
			var on := 1 + int(pad["fork"]) if pad.has("fork") else 0
			if on == lap.index:
				list.append(pad)
		var pad_node := TrackMesher.pads(lap.t, list)
		if pad_node != null:
			pad_node.name = "Pads" if lap.index == 0 else ("PadsAlt" if lap.index == 1 else "PadsAlt%d" % lap.index)
			root.add_child(pad_node)

	# the start gate and its lanterns
	var gate := ToonBuf.new()
	var hang := StreetProps.gate(gate, main.frame_at(0.0), main.half_width_at(0.0))
	_add(root, gate.to_node("Gate", solid))
	var glows: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.LANTERN_RED, Pal.PAPER_GLOW]
	var tints := PackedColorArray()
	var phases := PackedFloat32Array()
	for k in hang.size():
		tints.append(glows[k % glows.size()])
		phases.append(fposmod(k * 0.381, 1.0))
	var lantern_mat := LevelMat.toon()
	lantern_mat.set_shader_parameter("flicker_amount", 0.22)
	var lanterns := LevelMat.toon_multimesh("GateLanterns", StreetProps.lantern_mesh(), lantern_mat, hang, tints, phases)
	lanterns.set_meta("origins", _origins(hang))
	root.add_child(lanterns)

	# the crash cushions at the noses of the forks
	var noses := ToonBuf.new()
	for sf in forks:
		for end in 2:
			var s := sf.clear_s(end, NOSE_CLEAR)
			if s >= 0.0:
				StreetProps.nose(noses, nose_frame(sf, s))
	_add(root, noses.to_node("Noses", solid))
	return root


static func _add(root: Node3D, node: Node) -> void:
	if node != null:
		root.add_child(node)


static func _origins(xforms: Array[Transform3D]) -> PackedVector3Array:
	var out := PackedVector3Array()
	for xf in xforms:
		out.append(xf.origin)
	return out


## Where a crash cushion stands: on the island's middle line at main-lap s, upright on
## the main road's plane, +z towards the traffic that comes up to it.
static func nose_frame(sf: StreetFork, s: float) -> Transform3D:
	var t := sf.main
	var here := t.to_world(s, sf.axis(s), 0.0)
	var ahead := t.to_world(s + 1.0, sf.axis(s + 1.0), 0.0)
	var up := t.up_at(s)
	var back := (here - ahead).normalized()
	var x := up.cross(back).normalized()
	return Transform3D(Basis(x, up, x.cross(up)), here)


# The section mark of every sample interval of a lap (by its middle).
static func _interval_marks(t: TrackPath) -> PackedStringArray:
	var out := PackedStringArray()
	out.resize(t.count)
	var marks := t.sorted_marks()
	var k := -1
	for i in t.count:
		var s := (i + 0.5) * t.ds
		while k + 1 < marks.size() and float(marks[k + 1]["s"]) <= s:
			k += 1
		out[i] = String(marks[k]["name"]) if k >= 0 else (String(marks[marks.size() - 1]["name"]) if not marks.is_empty() else "")
	return out


# Stretches of a lap that get no bank whatever their height: what holds the road up
# there is another piece's (the temple's terrace, the roofs of the market).
static func _no_banks(level: Level, lap: Lap) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var f: Dictionary = level.features if lap.fork == null else TaipeiLayout.alt_features()
	if f.has("hall_in") and f.has("hall_out"):
		out.append(Vector2(float(f["hall_in"]), float(f["hall_out"])))
	if f.has("roof_in") and f.has("ramp_down_in"):
		out.append(Vector2(float(f["roof_in"]), float(f["ramp_down_in"])))
	return out


# Behind a nose the island between the two roads is paved (StreetBanks.island): the
# inner banks of both laps begin where it ends.
static func _cover_islands(whole: Lap, branch: Lap, sf: StreetFork) -> void:
	var limit := PAVED_CLEAR - 0.5
	var main := whole.t
	var inner := whole.beside[0 if sf.side < 0 else 1]
	for end in 2:
		var span := sf.span(end)
		for i in range(int(round(span.x / main.ds)), int(round(span.y / main.ds)) + 1):
			var ii := posmod(i, main.count)
			if inner[ii] == StreetBanks.BANK and minf(sf.clearance(i * main.ds), sf.clearance((i + 1) * main.ds)) < limit:
				inner[ii] = StreetBanks.COVERED
	var alt := branch.t
	var alt_inner := branch.beside[1 if sf.side < 0 else 0]
	for j in range(branch.from, branch.to):
		if j > branch.from + StreetFork.MAX_SAMPLES and j < branch.to - StreetFork.MAX_SAMPLES:
			continue
		var jj := posmod(j, alt.count)
		if alt_inner[jj] != StreetBanks.BANK:
			continue
		if minf(sf.clearance(sf.main_abreast(j).x), sf.clearance(sf.main_abreast(j + 1).x)) < limit:
			alt_inner[jj] = StreetBanks.COVERED


# ---------------------------------------------------------------------------
# road and deck
# ---------------------------------------------------------------------------

# The driving surface of a lap into `top`, and into `deck` the underside and sides of
# every row that has nothing beside it (StreetBanks.plan()).
static func _road(top: ToonBuf, deck: ToonBuf, lap: Lap) -> void:
	var t := lap.t
	var n := t.count
	var fork := lap.fork
	var inner := 0.0 if fork == null else float(-fork.side)      # lateral direction of an alt lap's inner side
	for i in range(lap.from, lap.to):
		var ii := posmod(i, n)
		if t.surface[ii] == 0:
			continue
		var j := (ii + 1) % n
		var prev := (ii - 1 + n) % n
		var begins := t.surface[prev] == 0
		var ends := t.surface[j] == 0
		var cross0 := _E if begins else (_L + _D if ii % GRID_STEP == 0 else 0.0)
		var cross1 := _E if ends else (_L + _D if j % GRID_STEP == 0 else 0.0)
		@warning_ignore("integer_division")
		var dash := _L + _D if (ii / GRID_STEP) % 2 == 0 else 0.0
		var hw0 := t.half_width[ii]
		var hw1 := t.half_width[j]
		# a soft edge has the other branch of a fork beyond it: no edge line (dashes are painted there)
		var edge_l := 0.0 if t.wall_l[ii] == TrackPath.WALL_SOFT else _B
		var edge_r := 0.0 if t.wall_r[ii] == TrackPath.WALL_SOFT else _B
		var along: Array[float] = [edge_l, _L + _D, dash, _L + _D, edge_r]
		var p0 := t.pos[ii]
		var p1 := t.pos[j]
		var r0 := t.right[ii]
		var r1 := t.right[j]
		# how far towards its inner side an alt road's own surface reaches here
		var own0 := hw0
		var own1 := hw1
		if fork != null:
			own0 = fork.alt_inner_edge(ii * t.ds)
			own1 = fork.alt_inner_edge(j * t.ds)
		if own0 < hw0 - 1.0e-4 or own1 < hw1 - 1.0e-4:
			# an overlap zone: only what lies beyond the main road's edge
			for k in 4:
				var f0 := (k - 2) * 0.5
				var f1 := (k - 1) * 0.5
				var a := p0 + r0 * (hw0 * f0)
				var b := p0 + r0 * (hw0 * f1)
				var c := p1 + r1 * (hw1 * f1)
				var d := p1 + r1 * (hw1 * f0)
				_clipped(top, [a, b, c, d],
						[own0 - hw0 * f0 * inner, own0 - hw0 * f1 * inner, own1 - hw1 * f1 * inner, own1 - hw1 * f0 * inner],
						[cross0, along[k + 1], cross1, along[k]])
		else:
			for k in 4:
				var f0 := (k - 2) * 0.5
				var f1 := (k - 1) * 0.5
				top.quad(p0 + r0 * (hw0 * f0), p0 + r0 * (hw0 * f1), p1 + r1 * (hw1 * f1), p1 + r1 * (hw1 * f0),
						cross0, along[k + 1], cross1, along[k])
		if lap.beside[0][ii] != StreetBanks.NONE and lap.beside[1][ii] != StreetBanks.NONE:
			continue
		# deck: underside in two halves with a spine, the two side faces
		var dn0 := t.up[ii] * DECK_DEPTH
		var dn1 := t.up[j] * DECK_DEPTH
		var tl0 := p0 - r0 * hw0
		var tr0 := p0 + r0 * hw0
		var tl1 := p1 - r1 * hw1
		var tr1 := p1 + r1 * hw1
		var bl0 := tl0 - dn0
		var br0 := tr0 - dn0
		var bl1 := tl1 - dn1
		var br1 := tr1 - dn1
		var bc0 := p0 - dn0
		var bc1 := p1 - dn1
		deck.set_color(Pal.SLATE)
		deck.quad(bl0, bc0, bc1, bl1, cross0, _L, cross1, _L)
		deck.quad(bc0, br0, br1, bc1, cross0, _L, cross1, _L)
		# (under the road's edge a strip of light, so the deck reads as a lit ribbon from the side)
		var trim0 := t.up[ii] * DECK_TRIM
		var trim1 := t.up[j] * DECK_TRIM
		deck.set_glow(LevelMat.ROAD, 3)
		deck.quad(tl0, tl1, tl1 - trim1, tl0 - trim0)
		deck.quad(tr0, tr0 - trim0, tr1 - trim1, tr1)
		deck.set_color(Pal.CONCRETE)
		deck.quad(tl0 - trim0, tl1 - trim1, bl1, bl0, 0.0, _E if ends else 0.0, _L, _E if begins else 0.0)
		deck.quad(tr0 - trim0, br0, br1, tr1 - trim1, _E if begins else 0.0, _L, _E if ends else 0.0, 0.0)
		# close the deck where the road stops at a gap
		if begins:
			deck.quad(tl0, tr0, br0, bl0, 0.0, _L, _L, _L)
		if ends:
			deck.quad(tl1, tr1, br1, bl1, 0.0, _L, _L, _L)


# The part of the quad pts[0..3] where `keep` (given at its corners, linear along its
# sides) is positive, as a fan. codes[k] is the edge code of the side from pts[k] to
# pts[k + 1]; the cut itself gets no line.
static func _clipped(buf: WireBuf, pts: Array[Vector3], keep: Array[float], codes: Array[float]) -> void:
	var out: Array[Vector3] = []
	var out_code: Array[float] = []
	for k in 4:
		var k2 := (k + 1) % 4
		var in0 := keep[k] >= 0.0
		var in1 := keep[k2] >= 0.0
		if in0:
			out.append(pts[k])
			out_code.append(codes[k])
		if in0 != in1:
			out.append(pts[k].lerp(pts[k2], keep[k] / (keep[k] - keep[k2])))
			out_code.append(0.0 if in0 else codes[k])
	var m := out.size()
	for k in range(1, m - 1):
		buf.tri(out[0], out[k], out[k + 1], out_code[0] if k == 1 else 0.0, out_code[k], out_code[m - 1] if k == m - 2 else 0.0)


# ---------------------------------------------------------------------------
# rails, posts, bollards
# ---------------------------------------------------------------------------

# The fence of TrackMesher.rails() on every interval of the lap whose wall byte is
# WALL_RAIL, at TrackPath.rail_out(): into bufs[colour] (the top rail in the section's
# first colour, the mid rail in its second), plus a post every POST_STEP samples.
static func _rails(bufs: Dictionary, post_xf: Array[Transform3D], post_tint: PackedColorArray, lap: Lap) -> void:
	var t := lap.t
	var n := t.count
	for i in range(lap.from, lap.to):
		var ii := posmod(i, n)
		var j := (ii + 1) % n
		var prev := (ii - 1 + n) % n
		var colors := rail_colors(lap.marks[ii])
		var c_top: Color = colors[0]
		var c_mid: Color = colors[1]
		for side: int in [-1, 1]:
			var flags := t.wall_l if side < 0 else t.wall_r
			if flags[ii] != TrackPath.WALL_RAIL:
				continue
			var e0 := t.pos[ii] + t.right[ii] * ((t.half_width[ii] + t.rail_out(ii, side)) * side)
			var e1 := t.pos[j] + t.right[j] * ((t.half_width[j] + t.rail_out(j, side)) * side)
			var m0 := e0 + t.up[ii] * (RAIL_HEIGHT * 0.5)
			var m1 := e1 + t.up[j] * (RAIL_HEIGHT * 0.5)
			var t0 := e0 + t.up[ii] * RAIL_HEIGHT
			var t1 := e1 + t.up[j] * RAIL_HEIGHT
			var starts := flags[prev] != TrackPath.WALL_RAIL
			var stops := flags[j] != TrackPath.WALL_RAIL
			var post0 := _E if starts else (_L + _D if ii % GRID_STEP == 0 else 0.0)
			var post1 := _E if stops else (_L + _D if j % GRID_STEP == 0 else 0.0)
			var hi := _rail_buf(bufs, c_top)
			if c_mid == c_top:
				hi.quad(e0, e1, m1, m0, 0.0, post1, _L + _D, post0)
				hi.quad(m0, m1, t1, t0, _L + _D, post1, _B, post0)
			else:
				# two colours: the mid rail is drawn whole by the lower quad
				_rail_buf(bufs, c_mid).quad(e0, e1, m1, m0, 0.0, post1, _E + _D, post0)
				hi.quad(m0, m1, t1, t0, 0.0, post1, _B, post0)
			# a post at the first sample of this interval (and at the last sample of a rail)
			if ii % POST_STEP == 0 and (i > lap.from or lap.fork == null):
				post_xf.append(Transform3D(Basis(t.right[ii], t.up[ii], -t.fwd[ii]), e0))
				post_tint.append(c_mid)
			elif stops and j % POST_STEP == 0 and (i < lap.to - 1 or lap.fork == null):
				post_xf.append(Transform3D(Basis(t.right[j], t.up[j], -t.fwd[j]), e1))
				post_tint.append(c_mid)


static func _rail_buf(bufs: Dictionary, color: Color) -> WireBuf:
	var key := color.to_html(false)
	if not bufs.has(key):
		bufs[key] = WireBuf.new()
	return bufs[key]


# A bollard every BOLLARD_STEP metres just outside every edge of the lap that has no
# rail (a soft edge is not one of them: the other branch's road is there).
static func _bollards(xforms: Array[Transform3D], lap: Lap) -> void:
	var t := lap.t
	for run: Dictionary in _open_runs(lap):
		var side: int = run["side"]
		var s: float = float(run["s0"]) + 1.0
		while s <= float(run["s1"]) - 1.0:
			var f := t.frame_at(s)
			f.origin += f.basis.x * ((t.half_width_at(s) + 0.35) * side)
			if side < 0:
				f.basis = f.basis.rotated(f.basis.y, PI)
			xforms.append(f)
			s += BOLLARD_STEP


# The stretches of the lap's edges that have road and no rail: [{s0, s1, side}].
static func _open_runs(lap: Lap) -> Array[Dictionary]:
	var t := lap.t
	var out: Array[Dictionary] = []
	for side: int in [-1, 1]:
		var flags := t.wall_l if side < 0 else t.wall_r
		var start := -1
		for i in range(lap.from, lap.to + 1):
			var ii := posmod(i, t.count)
			var open := i < lap.to and t.surface[ii] != 0 and flags[ii] == TrackPath.WALL_NONE
			if open and start < 0:
				start = i
			elif not open and start >= 0:
				out.append({"s0": start * t.ds, "s1": i * t.ds, "side": side})
				start = -1
	return out


# ---------------------------------------------------------------------------
# paint
# ---------------------------------------------------------------------------

static func _paint(level: Level, laps: Array[Lap], forks: Array[StreetFork]) -> StreetPaint:
	var p := StreetPaint.new()
	var names: Dictionary = level.placements.get("section_names", {})
	var layout: Dictionary = TaipeiLayout.lap()
	for lap in laps:
		var t := lap.t
		p.on(t, lap.index)
		var fork := lap.fork
		if fork == null:
			p.start_line()
		# section bars and names. The main lap: every section. An alt lap: the sections
		# that begin on its branch; where that is before the roads have parted, the bar and
		# the name keep to the branch's own half of the trunk.
		for mk: Dictionary in t.sorted_marks():
			var mark: String = mk["name"]
			var s: float = mk["s"]
			if fork != null and (s < fork.split_s - 0.5 or s >= fork.merge_alt):
				continue
			var hw := t.half_width_at(s)
			var x0 := -hw + 0.4
			var x1 := hw - 0.4
			if fork != null and s < fork.gore_alt:
				x0 = 0.4 if fork.side > 0 else -hw + 0.4
				x1 = hw - 0.4 if fork.side > 0 else -0.4
			var accent: Color = rail_colors(mark)[0]
			if s > 0.5:
				p.section_bar(s, x0, x1, accent)
			else:
				# the start line is this section's bar: the stripe goes beyond it
				p.section_bar(2.3, x0, x1, accent, false)
			p.section_name(String(names.get(mark, mark.capitalize())), s, x0 + 0.9, x1 - 0.9)
		# kerbs on the inside of every bend (an alt lap: the bends of its branch)
		for bd: Dictionary in layout["bends" if fork == null else "alt_bends"]:
			var s0: float = bd["s0"]
			var s1: float = bd["s1"]
			if fork != null and (s0 < fork.split_s - 1.0 or s1 > fork.merge_alt + 1.0):
				continue
			var turn := 0.0
			var s := lerpf(s0, s1, 0.25)
			while s <= lerpf(s0, s1, 0.75):
				turn += t.curv_yaw_at(s)
				s += 1.0
			p.kerb(s0, s1, -1 if turn > 0.0 else 1)
		# hazard bands along the edges without a rail, marks at the gaps
		for run: Dictionary in _open_runs(lap):
			p.hazard(run["s0"], run["s1"], run["side"])
		for g: Dictionary in t.gaps():
			var g0: float = g["s0"]
			if g0 >= lap.from * t.ds and g0 < lap.to * t.ds:
				p.gap(g0, g["s1"])
	# on the main lap again: crossings, and what a fork is announced and divided by
	var main := laps[0].t
	p.on(main, 0)
	if level.features.has("market_arch"):
		p.zebra(float(level.features["market_arch"]))
	for k in forks.size():
		var sf := forks[k]
		var f := sf.fork
		var alt := f.alt
		p.zebra(f.merge_main + 15.0)
		# lane words and arrows on the trunk: each half of the road says where it goes
		var hw := main.half_width_at(f.split_s)
		var word_main := _last_word(String(names.get(main.section_of(f.gore_main + 1.0), "")))
		var word_alt := _last_word(String(names.get(alt.section_of(f.gore_alt + 1.0), "")))
		p.ink(StreetPaint.WHITE)
		for before in LANE_ROWS:
			var s := f.split_s - before
			for half: int in [-1, 1]:
				var word := word_alt if half == f.side else word_main
				var x := half * hw * 0.5
				var at := s
				if not word.is_empty():
					var size := minf(LANE_WORD, (hw - 1.6) / maxf(StrokeFont.measure(word, 1.0), 0.01))
					at += p.text(word, s, x, size) + 1.2
				p.arrow(at, x, half)
		# and from the last row on a solid line parts the two halves, up to the wedge's point
		p.rect(f.split_s - LANE_ROWS[LANE_ROWS.size() - 1], f.split_s + WEDGE_LEAD + 0.5, -0.15, 0.15)
		# dashes along the two soft edges of each overlap zone (the main road's own, and
		# the alt road's, which lies on the main road's surface), from where they have
		# come away from the trunk's rails
		p.ink(Pal.NEON_CYAN, 4)
		for zone: Vector2 in [Vector2(f.split_s, f.gore_main), Vector2(f.join_main, f.merge_main)]:
			var z0 := zone.x
			var z1 := zone.y
			while z0 < z1 and sf.island(z0) < -(2.0 * hw - 0.6):
				z0 += 0.5
			while z1 > z0 and sf.island(z1) < -(2.0 * hw - 0.6):
				z1 -= 0.5
			p.dashes(z0, z1, func(s: float) -> float: return sf.side * main.half_width_at(s))
			p.dashes(z0, z1, func(s: float) -> float: return sf.other_edge(s))
		# the hatched wedges: from a point inside the split / the merge to the cushion
		for end in 2:
			var dir := 1 if end == 0 else -1
			var tip := f.split_s + WEDGE_LEAD if end == 0 else f.merge_main - WEDGE_LEAD
			var nose_s := f.gore_main if end == 0 else f.join_main
			var cushion := sf.clear_s(end, NOSE_CLEAR)
			if cushion < 0.0:
				continue
			# (the cushion's barrels reach 2.9 m towards the traffic, its board 0.2 m the other way)
			var stop := cushion - 3.4 if end == 0 else cushion + 1.0
			var grow := absf(nose_s - tip)
			# on the road the wedge grows to WEDGE_HALF either side of the axis; behind the
			# nose it fills the island to 0.3 m from the two roads' edges
			var centre := func(s: float) -> float: return sf.axis(s)
			var lo := func(s: float) -> float:
				var on_road := WEDGE_HALF * clampf((s - tip) * dir / grow, 0.0, 1.0)
				var a := sf.axis(s)
				var to_main := (a - sf.side * main.half_width_at(s)) * sf.side - 0.3
				return a - sf.side * maxf(on_road, to_main)
			var hi := func(s: float) -> float:
				var on_road := WEDGE_HALF * clampf((s - tip) * dir / grow, 0.0, 1.0)
				var a := sf.axis(s)
				var room := sf.clearance(s)
				var to_alt := 0.0
				if room > 0.3:
					to_alt = (sf.other_edge(s) - a) * sf.side * (1.0 - 0.3 / room)
				return a + sf.side * maxf(on_road, to_alt)
			p.wedge(tip, stop, dir, centre, lo, hi)
	return p


static func _last_word(title: String) -> String:
	var parts := title.to_upper().split(" ", false)
	return parts[parts.size() - 1] if not parts.is_empty() else ""
