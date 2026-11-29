class_name CityBlocks
extends RefCounted
## Midtown and the far city of Neo Taipei (parts of TaipeiCity): the blocks that close
## the view where no set piece stands.
##
## MIDTOWN is one row of mid-rise blocks in the band between the lap's two long legs:
## the backdrop of the temple and the garden seen from the south, of the market and the
## wheel seen from the north. Office slabs, blocks of flats with balconies, a hotel, a
## parking garage, a block with a great neon board; gaps between them, roof signs that
## read from both legs, and a low roof line where the Sky Bridge's towers and the wheel
## have to show over it.
##
## THE FAR CITY is the ring of tower blocks 80 to 450 m outside the lap, on the blocks
## of the street grid that the sky draws on the ground (TaipeiSky.BLOCK_SIZE): denser and
## taller towards the glow of the city centre, thinner to the south, none in the river.
## A tower is a box or two whose windows the material draws; haze takes them towards the
## horizon. Every tower block stands on a low podium, and some blocks have only that.
##
## Both are placed from the laps (TaipeiKit.laps(), the level's features) and the zones
## of TaipeiCity.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE

const FAR_MIN := 80.0          ## metres between a far block and the edge of any road, at least
const FAR_MAX := 450.0         ## ... and between its middle and the nearest road, at most
const FAR_ROAD := 10.0         ## the widest half-width of the lap (the far blocks keep FAR_MIN beyond it)
const LOW_ROOF := 33.0         ## highest thing of a midtown block where the brief wants it under 35 m
const SOUTH_ROOF := 56.0       ## roof of a far tower south of the start line within 150 m of the lap, at most (its plant room stands 2.6 m higher)

const TOWER_WALLS: Array[Color] = [Pal.NAVY, Pal.NAVY_LIGHT, Pal.SLATE, Pal.TOWER_GLASS, Pal.NAVY, Color("#232b4c")]
const NEONS: Array[Color] = [Pal.NEON_MAGENTA, Pal.NEON_CYAN, Pal.NEON_ORANGE, Pal.NEON_LIME, Pal.LANTERN_RED]
const ROOF_WORDS: PackedStringArray = ["台北", "HOTEL", "大吉", "TAIPEI", "中山", "KTV", "平安", "BANK", "月光", "西門"]
const BOARD_WORDS: Array = [["台北", "TAIPEI"], ["大吉"], ["KTV", "24H"], ["夜市"], ["茶", "TEA"]]
const OFFICE_WALLS: Array[Color] = [Pal.TOWER_GLASS, Pal.NAVY_LIGHT, Pal.NAVY]
const FLAT_WALLS: Array[Color] = [Pal.NAVY, Pal.SLATE, CityBoulevard.PINK, CityBoulevard.TILE]
const FLAT_BANDS: Array[Color] = [Pal.CONCRETE, Pal.STONE, Pal.NAVY_LIGHT]

# kinds of midtown block
const _OFFICE := 0
const _FLATS := 1
const _HOTEL := 2
const _GARAGE := 3
const _BOARD := 4
const _ORDER: Array[int] = [_OFFICE, _FLATS, _HOTEL, _GARAGE, _OFFICE, _FLATS, _BOARD, _FLATS, _OFFICE, _GARAGE, _HOTEL, _FLATS, _BOARD, _OFFICE]


# ---------------------------------------------------------------------------
# midtown
# ---------------------------------------------------------------------------

## Builds Midtown for `level` and returns its node. Every text written is added to `words`.
static func midtown(level: Level, words: Array[String]) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41040
	var t := level.track
	var f: Dictionary = level.features
	var offices := ToonBuf.new()       # windows by the material: wide, cool
	var flats := ToonBuf.new()         # ... small, warm
	var trim := ToonBuf.new()          # balconies, decks, signs

	# The band runs from behind the boulevard's east row to the inside of the Riverside
	# Sweep (the landmarks' ground: 62 m round its centre).
	var zone := TaipeiCity.MIDTOWN
	var sweep := (t.pos_at(float(f["river_in"])) + t.pos_at(float(f["river_out"]))) * 0.5
	var radius := sweep.distance_to(t.pos_at(float(f["river_in"])))
	var x := TaipeiCity.BOULEVARD.end.x + 4.0
	var x_end := minf(zone.end.x, sweep.x - (radius - 14.0)) - 1.0
	# where the roofs stay low: in front of the wheel and the sky lanterns (and there the
	# band is only as deep as their zone leaves it), and in front of the Sky Bridge's towers
	var wheel_from := t.pos_at(float(f["cork_out"])).x - 12.0
	var wheel_to := t.pos_at(float(f["fork_merge"])).x - 10.0
	var towers_from := t.pos_at(float(t.marks["sky_bridge"])).x
	var k := 0
	var blocks := 0
	while x < x_end - 24.0:
		var w := rng.randf_range(27.0, 44.0)
		if x_end - (x + w) < 34.0:
			w = minf(x_end - x, 48.0)
		var by_wheel := x + w > wheel_from - 2.0 and x < wheel_to + 2.0
		var low := by_wheel or x + w > towers_from - 2.0
		var z0 := zone.position.y + 1.5
		var z1 := (TaipeiCity.WHEEL.position.y if by_wheel else zone.end.y) - 1.5
		if not by_wheel:
			z0 += rng.randf_range(0.0, 5.0)
			z1 -= rng.randf_range(0.0, 6.0)
		var kind := _ORDER[k % _ORDER.size()]
		var h := rng.randf_range(21.0, 27.5) if low else rng.randf_range(36.0, 58.0)
		var lo := Vector3(x, TaipeiSky.GROUND_Y, z0)
		var hi := Vector3(x + w, h, z1)
		match kind:
			_FLATS:
				_flats(flats, trim, rng, lo, hi)
			_GARAGE:
				hi.y = minf(h, 24.0)
				_garage(trim, words, lo, hi)
			_HOTEL:
				_slab(offices, rng, lo, hi, Pal.NAVY_LIGHT)
				# the top floor is one band of light
				offices.set_glow(Pal.PAPER_GLOW, 2)
				CityProps.cuboid(offices, Transform3D.IDENTITY, Vector3(lo.x - 0.06, h - 4.4, lo.z - 0.06), Vector3(hi.x + 0.06, h - 2.2, hi.z + 0.06), CityProps.SIDES, 0.0)
				_roof_sign(trim, words, "HOTEL", (lo.x + hi.x) * 0.5, h, (lo.z + hi.z) * 0.5, 3.2 if low else 4.4, w - 3.0, Pal.NEON_MAGENTA, Pal.NEON_CYAN)
			_BOARD:
				_slab(offices, rng, lo, hi, Pal.SLATE)
				var lines := PackedStringArray(BOARD_WORDS[blocks % BOARD_WORDS.size()] as Array)
				var height := minf(h * 0.16, (w * 0.62) / maxf(StrokeFont.measure(lines[0], 1.0), 2.0))
				for face in 2:
					var at := Transform3D(Basis(Vector3.UP, PI * face), Vector3((lo.x + hi.x) * 0.5, h * 0.58, hi.z + 0.3 if face == 0 else lo.z - 0.3))
					CityProps.board(trim, words, at, lines, false, height, CityProps.NEON, NEONS[(blocks + face) % NEONS.size()],
							NEONS[(blocks + face + 2) % NEONS.size()], 0, 1, 0.4)
			_:
				_slab(offices, rng, lo, hi, OFFICE_WALLS[blocks % OFFICE_WALLS.size()])
				if rng.randf() < 0.6:
					# a line of neon up two corners
					offices.set_glow(NEONS[blocks % NEONS.size()], 6)
					for corner: Vector2 in [Vector2(lo.x, hi.z), Vector2(hi.x, lo.z)]:
						CityProps.cuboid(offices, Transform3D.IDENTITY, Vector3(corner.x - 0.2, 6.0, corner.y - 0.2), Vector3(corner.x + 0.2, h - 1.0, corner.y + 0.2), CityProps.SIDES, 0.0)
				if blocks % 2 == 0:
					_roof_sign(trim, words, ROOF_WORDS[blocks % ROOF_WORDS.size()], (lo.x + hi.x) * 0.5, h, (lo.z + hi.z) * 0.5, 3.2 if low else 4.2, w - 3.0,
							NEONS[(blocks + 1) % NEONS.size()], NEONS[(blocks + 3) % NEONS.size()])
		x += w + rng.randf_range(9.0, 16.0)
		k += 1
		blocks += 1

	var root := Node3D.new()
	root.name = "Midtown"
	var office_mat := LevelMat.toon_windows(Pal.TOWER_GLASS, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.36, 3.6, 3.0, Vector2(2.2, 1.9))
	office_mat.set_shader_parameter("warm_share", 0.4)
	root.add_child(offices.to_node("Offices", LevelMat.toon_haze(office_mat, 250.0, 1400.0)))
	var flat_mat := LevelMat.toon_windows(Pal.NAVY, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.42, 3.2, 2.5, Vector2(1.4, 1.5))
	flat_mat.set_shader_parameter("warm_share", 0.85)
	root.add_child(flats.to_node("Flats", LevelMat.toon_haze(flat_mat, 250.0, 1400.0)))
	root.add_child(trim.to_node("Trim", LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)))
	root.set_meta(&"blocks", blocks)
	return root


# A plain block from corner lo to corner hi: four walls for the windows material, a
# dark roof inside its parapet, a plant room on it.
static func _slab(buf: ToonBuf, rng: RandomNumberGenerator, lo: Vector3, hi: Vector3, wall: Color) -> void:
	buf.set_color(wall)
	CityProps.cuboid(buf, Transform3D.IDENTITY, lo, hi, CityProps.SIDES)
	buf.set_color(Pal.ASPHALT)
	buf.quad(Vector3(lo.x, hi.y - 0.7, lo.z), Vector3(hi.x, hi.y - 0.7, lo.z), Vector3(hi.x, hi.y - 0.7, hi.z), Vector3(lo.x, hi.y - 0.7, hi.z))
	buf.set_color(Pal.SLATE)
	var px := lerpf(lo.x + 4.0, hi.x - 10.0, rng.randf())
	var pz := lerpf(lo.z + 2.0, hi.z - 7.0, rng.randf())
	CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(px, hi.y - 0.7, pz), Vector3(px + 6.0, hi.y + 2.2, pz + 5.0), CityProps.SIDES | CityProps.TOP)


# A block of flats: the walls with their windows, and on the two long faces a balcony
# to every floor between upright fins.
static func _flats(walls: ToonBuf, trim: ToonBuf, rng: RandomNumberGenerator, lo: Vector3, hi: Vector3) -> void:
	_slab(walls, rng, lo, hi, FLAT_WALLS[rng.randi() % FLAT_WALLS.size()])
	var band := FLAT_BANDS[rng.randi() % FLAT_BANDS.size()]
	var floor_h := 3.2
	var floors := int((hi.y - 4.0) / floor_h)
	trim.set_color(band)
	for j in range(1, floors):
		var y := j * floor_h
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(lo.x + 0.5, y, hi.z), Vector3(hi.x - 0.5, y + 1.0, hi.z + 0.95),
				CityProps.FRONT | CityProps.TOP | CityProps.BOTTOM)
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(lo.x + 0.5, y, lo.z - 0.95), Vector3(hi.x - 0.5, y + 1.0, lo.z),
				CityProps.BACK | CityProps.TOP | CityProps.BOTTOM)
	var bays := maxi(roundi((hi.x - lo.x) / 6.5), 2)
	for i in bays + 1:
		var x := lo.x + 0.5 + (hi.x - lo.x - 1.0) * i / bays
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(x - 0.14, floor_h, hi.z), Vector3(x + 0.14, hi.y - 1.0, hi.z + 1.0),
				CityProps.FRONT | CityProps.LEFT | CityProps.RIGHT)
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(x - 0.14, floor_h, lo.z - 1.0), Vector3(x + 0.14, hi.y - 1.0, lo.z),
				CityProps.BACK | CityProps.LEFT | CityProps.RIGHT)


# A parking garage: open decks one over the other round a dark core, a strip of light
# under every deck, a lit P on the roof.
static func _garage(trim: ToonBuf, words: Array[String], lo: Vector3, hi: Vector3) -> void:
	var deck_h := 3.2
	var decks := int(hi.y / deck_h)
	var top := decks * deck_h
	trim.set_color(CityProps.DARK_GLASS)
	CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(lo.x + 1.4, lo.y, lo.z + 1.4), Vector3(hi.x - 1.4, top - 0.5, hi.z - 1.4), CityProps.SIDES)
	for j in decks + 1:
		var y := j * deck_h
		trim.set_color(Pal.CONCRETE if j % 2 == 0 else Pal.STONE)
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(lo.x, y - 0.35, lo.z), Vector3(hi.x, y + 0.9, hi.z))
		if j > 0:
			# the lights under the deck, seen from both legs of the lap
			trim.set_glow(Pal.WINDOW_COOL, 2)
			for z: float in [lo.z + 1.28, hi.z - 1.28]:
				trim.quad(Vector3(lo.x + 2.0, y - 0.75, z), Vector3(hi.x - 2.0, y - 0.75, z), Vector3(hi.x - 2.0, y - 0.45, z), Vector3(lo.x + 2.0, y - 0.45, z))
	trim.set_color(Pal.SLATE)
	var bays := maxi(roundi((hi.x - lo.x) / 7.5), 2)
	for i in bays + 1:
		var x := lo.x + 0.4 + (hi.x - lo.x - 0.8) * i / bays
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(x - 0.35, lo.y, hi.z - 0.5), Vector3(x + 0.35, top, hi.z + 0.08), CityProps.FRONT | CityProps.LEFT | CityProps.RIGHT)
		CityProps.cuboid(trim, Transform3D.IDENTITY, Vector3(x - 0.35, lo.y, lo.z - 0.08), Vector3(x + 0.35, top, lo.z + 0.5), CityProps.BACK | CityProps.LEFT | CityProps.RIGHT)
	var at := Transform3D(Basis.IDENTITY, Vector3(hi.x - 5.0, top + 0.9 + 2.9, (lo.z + hi.z) * 0.5))
	CityProps.board(trim, words, at, PackedStringArray(["P"]), false, 3.6, CityProps.LIGHTBOX, Pal.NEON_CYAN, Pal.NAVY, 0, 2, 0.4)
	trim.set_color(Pal.STEEL)
	for dx: float in [-1.5, 1.5]:
		trim.box(Transform3D(Basis.IDENTITY, Vector3(hi.x - 5.0 + dx, top + 1.0, (lo.z + hi.z) * 0.5)), Vector3(0.25, 1.6, 0.25), 0.0)


# A roof sign of big neon strokes on a frame, read from the south and from the north:
# over (x, z), standing on a roof at height y.
static func _roof_sign(trim: ToonBuf, words: Array[String], text: String, x: float, y: float, z: float, height: float, room: float,
		strokes: Color, frame: Color) -> void:
	var size := CityProps.board_size(PackedStringArray([text]), false, height)
	if size.x > room:
		height *= room / size.x
		size *= room / size.x
	CityProps.board(trim, words, Transform3D(Basis.IDENTITY, Vector3(x, y + 1.2 + size.y * 0.5, z)), PackedStringArray([text]), false, height,
			CityProps.NEON, strokes, frame, 0, 2, 0.4)
	trim.set_color(Pal.STEEL)
	for k in 3:
		trim.box(Transform3D(Basis.IDENTITY, Vector3(x + size.x * (k - 1) * 0.4, y + 0.3, z)), Vector3(0.25, 2.0, 0.25), 0.0)


# ---------------------------------------------------------------------------
# the far city
# ---------------------------------------------------------------------------

## Builds the far city for `level` and returns its node (meta "towers": how many tower
## blocks, "podiums": how many low blocks without a tower).
static func far(_level: Level) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 902100
	var plain := ToonBuf.new()         # office towers: wide windows
	var homes := ToonBuf.new()         # towers of flats: small warm windows
	# the roads as points, every 6 m: both laps (the alt lap where it is its own road)
	var road := PackedVector2Array()
	var laps := TaipeiKit.laps()
	var alt_f: Dictionary = TaipeiLayout.alt_features()
	for li in laps.size():
		var lap := laps[li]
		var s := 0.0 if li == 0 else float(alt_f["fork_split"])
		var s_end := lap.length if li == 0 else float(alt_f["fork_merge"])
		while s < s_end:
			var p := lap.pos_at(s)
			road.append(Vector2(p.x, p.z))
			s += 6.0
	var lo := road[0]
	var hi := road[0]
	for p in road:
		lo = lo.min(p)
		hi = hi.max(p)
	var middle := (lo + hi) * 0.5
	var glow := Vector2(TaipeiSky.GLOW_DIR.x, TaipeiSky.GLOW_DIR.z).normalized()
	var start_z := laps[0].pos_at(0.0).z

	var size := TaipeiSky.BLOCK_SIZE
	var towers := 0
	var podiums := 0
	for i in range(int(floor((lo.x - FAR_MAX) / size)), int(ceil((hi.x + FAR_MAX) / size))):
		for j in range(int(floor((lo.y - FAR_MAX) / size)), int(ceil((hi.y + FAR_MAX) / size))):
			# every block draws its numbers whether it is built or not, so the city does not
			# reshuffle when the lap moves a little
			var r_build := rng.randf()
			var r_h := rng.randf()
			var r_kind := rng.randi() % 10
			var r_a := rng.randf()
			var r_b := rng.randf()
			var r_x := rng.randf()
			var r_z := rng.randf()
			var r_wall := rng.randi()
			var c := Vector2((i + 0.5) * size, (j + 0.5) * size)
			# the block inside its streets, and a little back from them
			var block := Rect2(c - Vector2.ONE * 23.0, Vector2.ONE * 46.0)
			if not _is_outer(block):
				continue
			var d := _distance(road, c)
			var reach := block.size.length() * 0.5
			if d > FAR_MAX or d - reach < FAR_MIN + FAR_ROAD + 4.0:
				continue
			# how built-up: most towards the glow of the city centre, least to the south
			var toward := (c - middle).normalized()
			var lean := toward.dot(glow) * 0.5 + 0.5
			var share := lerpf(0.28, 0.84, lean)
			if toward.y > 0.45:
				share *= 0.72
			if r_build > share:
				if r_build < share + 0.22:
					_podium(plain if r_kind % 2 == 0 else homes, block, 7.0 + 9.0 * r_h, TOWER_WALLS[r_wall % TOWER_WALLS.size()])
					podiums += 1
				continue
			var h := lerpf(42.0, 120.0, pow(r_h, 1.7) * lerpf(0.55, 1.0, lean))
			if d < 150.0 + reach:
				h = minf(h, 92.0)
				if c.y > start_z:
					h = minf(h, SOUTH_ROOF)
			h = maxf(h, 40.0)
			var buf := plain if r_kind % 2 == 0 else homes
			var wall := TOWER_WALLS[r_wall % TOWER_WALLS.size()]
			_podium(buf, block, 8.0 + 8.0 * r_x, TOWER_WALLS[(r_wall + 2) % TOWER_WALLS.size()])
			# the tower's footprint inside the block
			var a := lerpf(20.0, 34.0, r_a)
			var b := lerpf(18.0, 30.0, r_b)
			var p0 := block.position + Vector2(2.0 + (block.size.x - 4.0 - a) * r_x, 2.0 + (block.size.y - 4.0 - b) * r_z)
			if r_kind >= 8:
				# two slabs side by side
				var slab := a * 0.38
				_tower(buf, Rect2(p0, Vector2(slab, b)), h, wall, 0, towers)
				_tower(buf, Rect2(p0 + Vector2(a - slab, 0.0), Vector2(slab, b)), h * 0.86, wall, 0, towers + 1)
			elif r_kind >= 5:
				# a tower that steps in two thirds of the way up
				_tower(buf, Rect2(p0, Vector2(a, b)), h * 0.66, wall, -1, towers)
				_tower(buf, Rect2(p0 + Vector2(a, b) * 0.16, Vector2(a, b) * 0.68), h, wall, r_kind, towers)
			else:
				_tower(buf, Rect2(p0, Vector2(a, b)), h, wall, r_kind, towers)
			towers += 1

	var root := Node3D.new()
	root.name = "Far"
	var plain_mat := LevelMat.toon_windows(Pal.NAVY, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.2, 3.6, 3.1, Vector2(2.0, 1.9))
	plain_mat.set_shader_parameter("warm_share", 0.5)
	root.add_child(plain.to_node("Towers", LevelMat.toon_haze(plain_mat, 60.0, 760.0)))
	var home_mat := LevelMat.toon_windows(Pal.NAVY, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.27, 3.2, 2.6, Vector2(1.4, 1.6))
	home_mat.set_shader_parameter("warm_share", 0.85)
	root.add_child(homes.to_node("Homes", LevelMat.toon_haze(home_mat, 60.0, 760.0)))
	root.set_meta(&"towers", towers)
	root.set_meta(&"podiums", podiums)
	return root


# True if the whole of `rect` (world x, z) lies in the city's outer ring.
static func _is_outer(rect: Rect2) -> bool:
	for corner: Vector2 in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
		if not TaipeiCity.in_outer(corner.x, corner.y, 1.0):
			return false
	return true


# Metres from p to the nearest of `points`.
static func _distance(points: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for q in points:
		var d := p.distance_squared_to(q)
		if d < best:
			best = d
	return sqrt(best)


# The low building that fills a block: h metres high.
static func _podium(buf: ToonBuf, block: Rect2, h: float, wall: Color) -> void:
	buf.set_color(wall)
	CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(block.position.x, TaipeiSky.GROUND_Y, block.position.y), Vector3(block.end.x, h, block.end.y), CityProps.SIDES)
	buf.set_color(Pal.ASPHALT)
	buf.quad(Vector3(block.position.x, h - 0.6, block.position.y), Vector3(block.end.x, h - 0.6, block.position.y),
			Vector3(block.end.x, h - 0.6, block.end.y), Vector3(block.position.x, h - 0.6, block.end.y))


# One tower: a box on `foot` (world x, z) up to h, one quad to a wall so the windows
# material lays whole windows on it, a dark roof inside the parapet. `crown` picks what
# is on the roof: a line of neon round it (1, 6), a red lamp on a mast if it is tall,
# a plant room; below 0 nothing (another box stands on this one).
static func _tower(buf: ToonBuf, foot: Rect2, h: float, wall: Color, crown: int, index: int) -> void:
	var lo := Vector3(foot.position.x, TaipeiSky.GROUND_Y, foot.position.y)
	var hi := Vector3(foot.end.x, h, foot.end.y)
	buf.set_color(wall)
	CityProps.cuboid(buf, Transform3D.IDENTITY, lo, hi, CityProps.SIDES)
	buf.set_color(Pal.ASPHALT)
	buf.quad(Vector3(lo.x, h - 0.8, lo.z), Vector3(hi.x, h - 0.8, lo.z), Vector3(hi.x, h - 0.8, hi.z), Vector3(lo.x, h - 0.8, hi.z))
	if crown < 0:
		return
	var cx := (lo.x + hi.x) * 0.5
	var cz := (lo.z + hi.z) * 0.5
	buf.set_color(Pal.SLATE)
	CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(cx - 4.0, h - 0.8, cz - 3.0), Vector3(cx + 4.0, h + 2.6, cz + 3.0), CityProps.SIDES | CityProps.TOP)
	if crown == 1 or crown == 6:
		buf.set_glow(NEONS[index % NEONS.size()], 6)
		CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(lo.x - 0.2, h - 0.5, lo.z - 0.2), Vector3(hi.x + 0.2, h + 0.1, hi.z + 0.2), CityProps.SIDES, 0.0)
	if h > 88.0:
		buf.set_color(Pal.SLATE)
		CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(cx - 0.3, h + 2.6, cz - 0.3), Vector3(cx + 0.3, h + 8.0, cz + 0.3), CityProps.SIDES, 0.0)
		buf.set_glow(Pal.LANTERN_RED, 5)
		CityProps.cuboid(buf, Transform3D.IDENTITY, Vector3(cx - 0.7, h + 8.0, cz - 0.7), Vector3(cx + 0.7, h + 9.4, cz + 0.7), CityProps.ALL, 0.0)
