class_name CityBoulevard
extends RefCounted
## The Neon Boulevard of Neo Taipei (a part of TaipeiCity): the street fronts of the
## start straight. Two rows of shophouses, each house on its own lot with its own
## height, colour, windows and roof; the arcade under them (the covered walkway on
## columns) with lit shop fronts inside; sign boards stacked up the fronts over the
## pavement; a second, taller row behind the west side; the pavements with their
## scooters, lamps, trees, bollards, bus stops, vending machines and crossing signals;
## and the elevated railway that crosses the street, with its station and its train.
##
## Everything is built in the boulevard's own frame: the origin on the start line at
## street level, x to the right of the road (east), -z along it (north), so a point
## `s` metres after the line is at z = -s. The node build() returns carries that frame.
## A house is built in a frame of its own (_house_frame): x along its front, y up, z out
## of the front towards the road, the origin on the pavement under the middle of the
## line of its columns.
##
## Nothing here is nearer the road than VERGE metres beyond its edge, at any height,
## except the railway, whose underside is RAIL_UNDER above the road, and the heads of
## the street lamps, 10 m up.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

const VERGE := 5.0             ## clear ground beyond the road edge (the art brief's rule)
const PAVEMENT := 4.0          ## open pavement between the kerb and the columns
const ARCADE := 3.2            ## depth of the covered walkway
const ARCADE_H := 3.9          ## its clear height
const BEAM_TOP := 5.1          ## top of the band over the arcade, where the shop's name board hangs
const FLOOR_H := 3.3           ## floor to floor above that
const GROUND := TaipeiSky.GROUND_Y

## The boulevard's part of the city's zone, as distances from the road's centre line and
## from the start line (taipei_art.md: x -80 .. 58, z .. 100).
const WEST := 80.0
const EAST := 58.0
const SOUTH := 100.0

const RAIL_UNDER := 12.0       ## underside of the viaduct above the street
const RAIL_DECK := 1.4         ## from there to the top of its deck
const RAIL_GAP := 14.0         ## width of the slot between the houses that the railway runs in
const TRAIN_CARS := 4
const SCOOTERS_A_SIDE := 44
const SCOOTERS_UNDER_RAIL := 12

## Wall colours that are not in the level's palette: a faded pink and a green tile.
const PINK := Color("#94657a")
const TILE := Color("#2b6a5e")
const RUST := Color("#7d4a38")
const WALLS: Array[Color] = [Pal.NAVY, Pal.SLATE, Pal.CREAM_WALL, PINK, TILE, Pal.NAVY_LIGHT, Pal.STONE]
const TRIMS: Array[Color] = [Pal.SLATE, Pal.NAVY_LIGHT, Pal.WOOD, Pal.CREAM_WALL, Pal.CREAM_WALL, Pal.STEEL, Pal.NAVY]
const TIN: Array[Color] = [Pal.JADE_ROOF, Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.STEEL, TILE]
const NEONS: Array[Color] = [Pal.NEON_MAGENTA, Pal.NEON_CYAN, Pal.NEON_LIME, Pal.NEON_ORANGE, Pal.LANTERN_RED]
const WINDOW_LIGHTS: Array[Color] = [Pal.WINDOW_WARM, Pal.WINDOW_WARM, Pal.PAPER_GLOW, Pal.WINDOW_COOL, Color("#ff9fd0")]
const SHOP_WHITE: Array[Color] = [Pal.WINDOW_COOL, Pal.PAPER_GLOW]
const SHOP_WARM: Array[Color] = [Pal.WINDOW_WARM, Color("#ffb46a")]
const SHOP_GREEN: Array[Color] = [Color("#b9f58a"), Pal.PAPER_GLOW]
const DOOR_GLOWS: Array[Color] = [Pal.NEON_MAGENTA, Pal.NEON_CYAN, Pal.NEON_MAGENTA]
const NO_LIGHTS: Array[Color] = []
const PIPES: Array[Color] = [CityProps.STAINLESS, Pal.KERB_WHITE, RUST]
const REAR_WALLS: Array[Color] = [Pal.NAVY, Pal.NAVY_LIGHT, Pal.SLATE, Pal.TOWER_GLASS, Pal.NAVY]
const MACHINES: Array[Color] = [Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.KERB_WHITE]
const SCOOTER_TINTS: Array[Color] = [Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.KERB_WHITE, Pal.TRUCK_YELLOW, Pal.TRUCK_MINT, Color("#2b3040"),
		Pal.BLOSSOM, Pal.STEEL, Pal.AWNING_RED, Pal.KERB_WHITE]

## What the signs say. The first list is the brief's: every one of them is on the street
## at least once (the words are dealt like a pack of cards).
const WORDS: PackedStringArray = ["台北", "茶", "小吃", "冰", "牛肉", "包子", "大吉", "東", "西", "南", "北", "山", "水", "月", "光", "花",
		"HOTEL", "KTV", "24H", "TEA", "BAR", "NOODLES", "PHARMACY", "TAIPEI"]
const MORE_WORDS: PackedStringArray = ["夜市", "豆花", "平安", "中山", "西門", "東門", "花茶", "月光", "山水", "大安", "龍門", "米", "天", "火",
		"出入平安", "牛肉", "小吃", "茶", "冰", "CAFE", "BBQ", "OPEN", "BANK", "RICE", "BAO"]
const ROOF_WORDS: PackedStringArray = ["HOTEL", "台北", "KTV", "TAIPEI", "大吉", "BAR", "夜市", "24H", "中山", "TEA"]

## A board that stands out from a wall: its x out of the wall, its faces along the wall.
const _OUT := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))

# the end walls of a house that the street sees (bits of _house()'s `ends`): its north
# wall, its south wall, and a big board on the south one
const _NORTH_END := 1
const _SOUTH_END := 2
const _SOUTH_BOARD := 4

# shop kinds
const _GLASS := 0
const _EATERY := 1
const _SHUTTER := 2
const _DOOR := 3
const _GREEN := 4

var _fronts := ToonBuf.new()       # houses, pavements, street furniture
var _signs := ToonBuf.new()        # sign boards
var _buzz := ToonBuf.new()         # the sign boards whose tubes flicker
var _rear := ToonBuf.new()         # the tall row behind the west side: windows by the material
var _viaduct := ToonBuf.new()      # the railway
var _words: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _pack: Array[String] = []      # the words still to be dealt
var _north: float = 150.0          # the fronts run this far after the line
var _south: float = 100.0          # and from this far before it
var _kerb: float = 15.0            # from the centre line to the kerb of the pavement
var _front: float = 19.0           # ... to the line of the columns
var _rail: float = 100.0           # the railway crosses this far after the line
var _signs_made: int = 0

var _scooters: Array[Transform3D] = []
var _scooter_tints := PackedColorArray()
var _lamps: Array[Transform3D] = []
var _trees: Array[Transform3D] = []
var _bollards: Array[Transform3D] = []
var _aircons: Array[Transform3D] = []
var _plants: Array[Transform3D] = []
var _tanks: Array[Transform3D] = []
var _lanterns: Array[Transform3D] = []
var _busy: Array = [[], []]        # per side (west, east): [z0, z1] stretches of pavement that are taken


## Builds the boulevard for `level` and returns its node, "Boulevard". Every text that
## is written is added to `words`.
func build(level: Level, words: Array[String]) -> Node3D:
	_words = words
	_rng.seed = 20260815
	var t := level.track
	var f: Dictionary = level.features
	# from the end of the hairpin (or the edge of the zone) to where the Dragon Gate's bend begins
	_north = float(f["gate_in"]) - 0.5
	_south = minf(t.length - float(f["hair_out"]), SOUTH) - 0.5
	var widest := 0.0
	var s := -_south
	while s <= _north:
		widest = maxf(widest, t.half_width_at(t.wrap_s(s)))
		s += 5.0
	_kerb = widest + VERGE
	_front = _kerb + PAVEMENT
	_rail = roundf(float(f["gate_in"]) * 2.0 / 3.0)

	var root := Node3D.new()
	root.name = "Boulevard"
	root.transform = TaipeiKit.standing(t, 0.0, 0.0, 0.0)
	_railway(root)
	_furniture()
	for side: float in [-1.0, 1.0]:
		_pavement(side)
		_row(side)
		_park_scooters(side)
	_rear_row()

	var toon := LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)
	root.add_child(_fronts.to_node("Fronts", toon))
	root.add_child(_signs.to_node("Signs", toon))
	var buzzing := LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)
	buzzing.set_shader_parameter("flicker_amount", 0.5)
	buzzing.set_shader_parameter("flicker_speed", 2.3)
	root.add_child(_buzz.to_node("Buzz", buzzing))
	root.add_child(_viaduct.to_node("Viaduct", toon))
	var windows := LevelMat.toon_haze(LevelMat.toon_windows(Pal.NAVY, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.4, FLOOR_H, 2.7,
			Vector2(1.5, 1.6)), 250.0, 1400.0)
	root.add_child(_rear.to_node("Rear", windows))

	var prop := LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)
	root.add_child(LevelMat.toon_multimesh("Scooters", CityProps.scooter(), prop, _scooters, _scooter_tints))
	root.add_child(LevelMat.toon_multimesh("Lamps", CityProps.lamp(), prop, _lamps,
			PackedColorArray([Pal.AWNING_RED, Pal.GOLD, Pal.AWNING_RED, Pal.JADE_ROOF])))
	root.add_child(LevelMat.toon_multimesh("Trees", CityProps.tree(), prop, _trees,
			PackedColorArray([Pal.FOLIAGE, Pal.FOLIAGE_LIGHT, Pal.FOLIAGE, Pal.FOLIAGE_DARK, Pal.BLOSSOM])))
	root.add_child(LevelMat.toon_multimesh("Bollards", CityProps.bollard(), prop, _bollards,
			PackedColorArray([Pal.TRUCK_YELLOW, Pal.KERB_WHITE])))
	root.add_child(LevelMat.toon_multimesh("AirCons", CityProps.aircon(), prop, _aircons))
	root.add_child(LevelMat.toon_multimesh("Plants", CityProps.plant(), prop, _plants,
			PackedColorArray([Pal.FOLIAGE, Pal.FOLIAGE_LIGHT, Pal.BAMBOO, Pal.FOLIAGE_DARK, Pal.FOLIAGE_LIGHT])))
	root.add_child(LevelMat.toon_multimesh("Tanks", CityProps.tank(), prop, _tanks))
	var flicker := LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)
	flicker.set_shader_parameter("flicker_amount", 0.22)
	var phases := PackedFloat32Array()
	for i in _lanterns.size():
		phases.append(_rng.randf())
	root.add_child(LevelMat.toon_multimesh("Lanterns", CityProps.lantern(), flicker, _lanterns,
			PackedColorArray([Pal.LANTERN_RED, Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.LANTERN_RED, Pal.PAPER_GLOW]), phases))
	root.set_meta(&"signs", _signs_made)
	return root


# ---------------------------------------------------------------------------
# frames and small things
# ---------------------------------------------------------------------------

static func _at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


# The frame of something that stands on `side` of the road (-1 west, +1 east), `out`
# metres from the centre line, at z: x along the street, z towards the road.
func _side_frame(side: float, out: float, z: float, y: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -side * PI * 0.5), Vector3(side * out, y, z))


func _pick(colors: Array[Color]) -> Color:
	return colors[_rng.randi() % colors.size()]


# The next word from the pack (WORDS and MORE_WORDS shuffled; a new pack when it is empty).
func _deal() -> String:
	if _pack.is_empty():
		for word in WORDS:
			_pack.append(word)
		for word in MORE_WORDS:
			_pack.append(word)
		for i in range(_pack.size() - 1, 0, -1):
			var j := _rng.randi() % (i + 1)
			var held := _pack[i]
			_pack[i] = _pack[j]
			_pack[j] = held
	return _pack.pop_back()


# Marks z0 .. z1 of a side's pavement as taken (by a lamp, a tree, a bus stop ...).
func _take(side: float, z0: float, z1: float) -> void:
	(_busy[0 if side < 0.0 else 1] as Array).append([z0, z1])


func _taken(side: float, z0: float, z1: float) -> bool:
	for span: Array in _busy[0 if side < 0.0 else 1]:
		if z1 > float(span[0]) and z0 < float(span[1]):
			return true
	return false


# One storey of a wall: the plane z = 0 of `xf` from x0 to x1 and y0 to y1, with `count`
# openings of ww x wh whose foot is `sill` above y0, evenly spaced. The wall is laid
# round the openings (nothing lies on top of anything, so nothing flickers from far
# away). An opening is lit with the chance `lit_share`, in one of `lights` at emission
# `level`; otherwise it is `shut`.
func _storey(xf: Transform3D, x0: float, x1: float, y0: float, y1: float, count: int, ww: float, wh: float, sill: float,
		wall: Color, lit_share: float, lights: Array[Color], level: int = 2, shut: Color = CityProps.DARK_GLASS) -> void:
	var b := _fronts
	var ya := y0 + sill
	var yb := minf(ya + wh, y1)
	b.set_color(wall)
	CityProps.rect(b, xf, x0, x1, y0, ya, 0.0, _L + _D, _L, 0.0, _L)
	CityProps.rect(b, xf, x0, x1, yb, y1, 0.0, 0.0, _L, 0.0, _L)
	var pitch := (x1 - x0) / count
	for i in count + 1:
		var xa := x0 if i == 0 else x0 + pitch * (i - 0.5) + ww * 0.5
		var xb := x1 if i == count else x0 + pitch * (i + 0.5) - ww * 0.5
		CityProps.rect(b, xf, xa, xb, ya, yb, 0.0, 0.0, _L if i == count else 0.0, 0.0, _L if i == 0 else 0.0)
	for i in count:
		var xc := x0 + pitch * (i + 0.5)
		if _rng.randf() < lit_share:
			b.set_glow(lights[_rng.randi() % lights.size()], level)
		else:
			b.set_color(shut)
		CityProps.rect(b, xf, xc - ww * 0.5, xc + ww * 0.5, ya, yb, 0.0, _E + _D, _E + _D, _E + _D, _E + _D)


# ---------------------------------------------------------------------------
# the rows of shophouses
# ---------------------------------------------------------------------------

# Widths of the lots that fill `length` metres: 8 to 14 m each.
func _lots(length: float) -> PackedFloat32Array:
	var count := maxi(roundi(length / 11.0), 1)
	var out := PackedFloat32Array()
	out.resize(count)
	for _try in 40:
		var sum := 0.0
		for i in count:
			out[i] = _rng.randf_range(0.76, 1.3)
			sum += out[i]
		var ok := true
		for i in count:
			out[i] = out[i] / sum * length
			if out[i] < 8.0 or out[i] > 14.0:
				ok = false
		if ok:
			return out
	out.fill(length / count)
	return out


# One side of the street: houses lot by lot from the north end to the south end, with
# the slot the railway runs in left open.
func _row(side: float) -> void:
	var slot := -_rail - RAIL_GAP * 0.5
	var last_storeys := 0
	var last_wall := -1
	var last_style := -1
	var last_shop := -1
	for k in 2:
		var stretch: Array = [[-_north, slot], [slot + RAIL_GAP, _south]][k]
		var z: float = stretch[0]
		var lots := _lots(float(stretch[1]) - z)
		for i in lots.size():
			var w := lots[i]
			# the houses at the ends of a stretch show a side wall: to the slot of the
			# railway, or at an end of the street; the south end, which the race comes
			# round the hairpin to face, carries a board
			var ends := 0
			if i == 0:
				ends |= _NORTH_END
			if i == lots.size() - 1:
				ends |= _SOUTH_END | (_SOUTH_BOARD if k == 1 else 0)
			var storeys := 4 + _rng.randi() % 4
			while storeys == last_storeys:
				storeys = 4 + _rng.randi() % 4
			var wall := _rng.randi() % WALLS.size()
			while wall == last_wall:
				wall = _rng.randi() % WALLS.size()
			var style := _rng.randi() % 5
			while style == last_style:
				style = _rng.randi() % 5
			var shop: int = [_GLASS, _EATERY, _EATERY, _GLASS, _SHUTTER, _DOOR, _GREEN, _EATERY][_rng.randi() % 8]
			while shop == last_shop and shop != _EATERY:
				shop = _rng.randi() % 5
			_house(side, z + w * 0.5, w, storeys, wall, style, shop, ends)
			last_storeys = storeys
			last_wall = wall
			last_style = style
			last_shop = shop
			z += w


# A shophouse on the lot of width w whose middle is at z, on `side` of the street; `ends`
# says which of its side walls are seen (_NORTH_END ...).
func _house(side: float, z: float, w: float, storeys: int, wall_index: int, style: int, shop: int, ends: int) -> void:
	var b := _fronts
	var H := _side_frame(side, _front, z)
	var hw := w * 0.5
	var wall := WALLS[wall_index]
	var trim := TRIMS[wall_index]
	var roof := BEAM_TOP + (storeys - 1) * FLOOR_H
	var top := roof + _rng.randf_range(0.6, 1.2)
	# the west row is a house deep (a taller row stands behind it); the east row runs
	# through to its back wall, which looks on the Dragon Run
	var depth := _rng.randf_range(13.0, 16.0)
	if side > 0.0:
		depth = EAST - 0.6 - _front - _rng.randf_range(4.5, 9.0)

	# --- the body: the house over the arcade, the ground floor behind it ---
	b.set_color(wall)
	var faces := CityProps.LEFT | CityProps.RIGHT | CityProps.BOTTOM
	if side < 0.0:
		faces |= CityProps.BACK
	# a side wall that is seen is drawn with its windows instead (x of the frame runs
	# north on the west side, south on the east side)
	var north := 1.0 if side < 0.0 else -1.0
	for end: Array in [[_NORTH_END, north], [_SOUTH_END, -north]]:
		if ends & int(end[0]):
			faces &= ~(CityProps.RIGHT if float(end[1]) > 0.0 else CityProps.LEFT)
	CityProps.cuboid(b, H, Vector3(-hw, ARCADE_H, -depth), Vector3(hw, top, 0.0), faces)
	for end: Array in [[_NORTH_END, north], [_SOUTH_END, -north]]:
		if ends & int(end[0]):
			_end_wall(H, float(end[1]), w, depth, storeys, roof, top, wall, int(end[0]) == _SOUTH_END and (ends & _SOUTH_BOARD) != 0)
	b.set_color(wall)
	faces = CityProps.LEFT | CityProps.RIGHT
	if side < 0.0:
		faces |= CityProps.BACK
	CityProps.cuboid(b, H, Vector3(-hw, GROUND, -depth), Vector3(hw, ARCADE_H, -ARCADE), faces)
	b.set_color(Pal.ASPHALT_LIGHT)
	b.quad(H * Vector3(-hw, roof, 0.0), H * Vector3(hw, roof, 0.0), H * Vector3(hw, roof, -depth), H * Vector3(-hw, roof, -depth))

	# --- the arcade: columns, the band over them, the floor, the shop ---
	var bays := maxi(roundi(w / 4.6), 2)
	b.set_color(trim)
	for i in bays:
		var x := -hw + w * i / bays
		CityProps.cuboid(b, H, Vector3(x - 0.3, 0.0, -0.6), Vector3(x + 0.3, ARCADE_H, 0.0), CityProps.SIDES)
	CityProps.rect(b, H, -hw, hw, ARCADE_H, BEAM_TOP, 0.0, _L, _L, _L + _D, _L)
	b.set_color([Pal.ASPHALT_LIGHT, Pal.CONCRETE, Pal.SLATE, Pal.ASPHALT][wall_index % 4])
	b.quad(H * Vector3(-hw, 0.0, 0.0), H * Vector3(hw, 0.0, 0.0), H * Vector3(hw, 0.0, -ARCADE), H * Vector3(-hw, 0.0, -ARCADE),
			_L + _D, _L + _D, 0.0, _L + _D)
	_shop(H, w, shop, wall_index)

	# --- the front above the arcade ---
	var lit := _rng.randf_range(0.3, 0.6)
	var floors := storeys - 1
	var parapet_from := roof
	match style:
		0:      # plain windows, some under a tin awning
			var n := maxi(int(w / 3.1), 2)
			var awning := _rng.randf() < 0.5
			var tin := _pick(TIN)
			for j in floors:
				var y := BEAM_TOP + j * FLOOR_H
				_storey(H, -hw, hw, y, y + FLOOR_H, n, 1.5, 1.6, 1.0, wall, lit, WINDOW_LIGHTS)
				if awning:
					_awning(H, -hw + 0.5, hw - 0.5, y + 2.75, tin)
				_hang_aircons(H, -hw, hw, n, y + 0.55, 0.0)
		1:      # balconies in front of tall glass doors
			var n := maxi(int(w / 4.0), 2)
			for j in floors:
				var y := BEAM_TOP + j * FLOOR_H
				_storey(H, -hw, hw, y, y + FLOOR_H, n, 2.2, 2.3, 0.1, wall, lit, WINDOW_LIGHTS)
				b.set_color(trim)
				CityProps.cuboid(b, H, Vector3(-hw + 0.45, y + 0.05, 0.0), Vector3(hw - 0.45, y + 1.05, 0.95),
						CityProps.FRONT | CityProps.LEFT | CityProps.RIGHT | CityProps.TOP | CityProps.BOTTOM)
				for k in _rng.randi() % 4:
					_plants.append(H * _at(_rng.randf_range(-hw + 0.9, hw - 0.9), y + 1.05, 0.7, _rng.randf() * 360.0))
				if _rng.randf() < 0.6:
					_aircons.append(H * _at(_rng.randf_range(-hw + 1.2, hw - 1.2), y + 2.8, 0.0))
		2:      # long windows between piers
			var n := 2 if w < 11.0 else 3
			var ww := (w - 0.9) / n - 0.4
			for j in floors:
				var y := BEAM_TOP + j * FLOOR_H
				_storey(H, -hw, hw, y, y + FLOOR_H, n, ww, 1.5, 1.15, wall, lit, WINDOW_LIGHTS)
			b.set_color(trim)
			for i in n + 1:
				var x := -hw + 0.25 + (w - 0.5) * i / n
				CityProps.cuboid(b, H, Vector3(x - 0.22, BEAM_TOP, 0.0), Vector3(x + 0.22, top, 0.28),
						CityProps.FRONT | CityProps.LEFT | CityProps.RIGHT | CityProps.TOP)
			_hang_aircons(H, -hw, hw, n * 2, BEAM_TOP + 0.55, FLOOR_H)
		3:      # a bay in the middle, a window either side
			var bay := w * 0.44
			for j in floors:
				var y := BEAM_TOP + j * FLOOR_H
				_storey(H, -hw, -bay * 0.5, y, y + FLOOR_H, 1, 1.2, 1.7, 0.9, wall, lit, WINDOW_LIGHTS)
				_storey(H, bay * 0.5, hw, y, y + FLOOR_H, 1, 1.2, 1.7, 0.9, wall, lit, WINDOW_LIGHTS)
				_storey(H * _at(0, 0, 0.7), -bay * 0.5, bay * 0.5, y, y + FLOOR_H, 2, bay * 0.5 - 0.5, 1.9, 0.8, trim, lit + 0.15, WINDOW_LIGHTS)
			b.set_color(trim)
			CityProps.cuboid(b, H, Vector3(-bay * 0.5, BEAM_TOP, 0.0), Vector3(bay * 0.5, roof, 0.7),
					CityProps.LEFT | CityProps.RIGHT | CityProps.TOP | CityProps.BOTTOM)
			_hang_aircons(H, -hw, -bay * 0.5, 1, BEAM_TOP + 0.5, FLOOR_H)
		_:      # rows of small square windows, a cornice
			var n := maxi(int(w / 2.3), 3)
			for j in floors:
				var y := BEAM_TOP + j * FLOOR_H
				_storey(H, -hw, hw, y, y + FLOOR_H, n, 1.1, 1.2, 1.25, wall, lit, WINDOW_LIGHTS)
			b.set_color(trim)
			CityProps.cuboid(b, H, Vector3(-hw, roof - 0.1, 0.0), Vector3(hw, roof + 0.3, 0.4),
					CityProps.FRONT | CityProps.LEFT | CityProps.RIGHT | CityProps.TOP | CityProps.BOTTOM)
			parapet_from = roof + 0.3
			_hang_aircons(H, -hw, hw, n, BEAM_TOP + 0.6, FLOOR_H)
	b.set_color(wall)
	CityProps.rect(b, H, -hw, hw, parapet_from, top, 0.0, 0.0, _L, _L, _L)

	# The boards stand across the street, so each has a face to the south and one to the
	# north. The race only ever comes up the street from the south: north of the start
	# line only the south faces are lettered (south of it the grid looks back at both).
	var facing := 1.0 if z < 0.0 else 0.0
	_roof_things(H, w, depth, roof, top, wall_index, facing)
	_name_board(H, w, shop)
	# sign boards up the front: a stack at the edge of the lot, another in the middle of
	# a wide one (not beside the start gate, whose roofs reach over the pavement there)
	if absf(z) > 9.0:
		_stack(H, -hw + 0.16, BEAM_TOP + 0.3, top + 1.6, 0.5 if style == 4 else 0.25, PAVEMENT - 0.3, facing)
		if w > 11.0:
			# clear of the balconies, bays and awnings of the front it hangs on
			_stack(H, _rng.randf_range(-0.6, 0.6) + (hw * 0.5 if w > 12.5 else 0.0), BEAM_TOP + 0.3, top + 0.5, 1.15, PAVEMENT - 0.3, facing, 3)
	if side > 0.0:
		_back(H, w, depth, storeys, roof, top, wall_index, shop)


# The side wall of a house at the end of a stretch of the row, at x = `end` * w / 2 of
# its frame (`end` is -1 or +1): from the arcade's top up, a row of windows to a floor,
# and over them, if `board`, a big lit board on the wall.
func _end_wall(H: Transform3D, end: float, w: float, depth: float, storeys: int, roof: float, top: float, wall: Color, board: bool) -> void:
	var b := _fronts
	# x along the wall (the front of the house at x = 0), z out of it
	var E := H * Transform3D(Basis(Vector3.UP, end * PI * 0.5), Vector3(end * w * 0.5, 0.0, 0.0))
	var x0 := -depth if end < 0.0 else 0.0
	var x1 := x0 + depth
	b.set_color(wall)
	CityProps.rect(b, E, x0, x1, ARCADE_H, BEAM_TOP, 0.0, _L, 0.0, _L)
	var floors := storeys - 1
	var under_board := floors - (2 if board and floors >= 4 else 0)
	var n := maxi(int(depth / 3.4), 2)
	for j in under_board:
		var y := BEAM_TOP + j * FLOOR_H
		_storey(E, x0, x1, y, y + FLOOR_H, n, 1.2, 1.5, 1.0, wall, 0.4, WINDOW_LIGHTS)
	var plain := BEAM_TOP + under_board * FLOOR_H
	b.set_color(wall)
	CityProps.rect(b, E, x0, x1, plain, top, 0.0, _L, _L, _L)
	if under_board == floors:
		return
	var text := ROOF_WORDS[_rng.randi() % ROOF_WORDS.size()]
	var height := 3.2
	var size := CityProps.board_size(PackedStringArray([text]), false, height)
	var fit := minf(1.0, minf((depth - 2.0) / size.x, (roof - plain - 0.4) / size.y))
	height *= fit
	# (close to the wall: the south end of the row is the edge of the city's zone)
	var at := E * _at((x0 + x1) * 0.5, (plain + roof) * 0.5, 0.25)
	_signs_made += 1
	if _rng.randf() < 0.5:
		var neon := _rng.randi() % NEONS.size()
		CityProps.board(_signs, _words, at, PackedStringArray([text]), false, height, CityProps.NEON, NEONS[neon], NEONS[(neon + 2) % NEONS.size()], 0, 1, 0.24)
	else:
		var box: Array = _pick_box()
		CityProps.board(_signs, _words, at, PackedStringArray([text]), false, height, CityProps.LIGHTBOX, box[0], box[1], box[2], 1, 0.24)


# A tin awning over a row of windows: a sloping sheet from the wall, x0 .. x1, its top at y.
func _awning(H: Transform3D, x0: float, x1: float, y: float, tin: Color) -> void:
	var b := _fronts
	b.set_color(tin)
	b.quad(H * Vector3(x0, y, 0.0), H * Vector3(x1, y, 0.0), H * Vector3(x1, y - 0.4, 0.8), H * Vector3(x0, y - 0.4, 0.8), 0.0, _E, _E, _E)


# Air conditioners under some of the `count` windows of a wall x0 .. x1: first row at
# y, a row every `step` metres above it while the wall lasts (step 0: this row only).
func _hang_aircons(H: Transform3D, x0: float, x1: float, count: int, y: float, step: float) -> void:
	var pitch := (x1 - x0) / count
	for row in (1 if step <= 0.0 else 3):
		for i in count:
			if _rng.randf() < 0.25:
				_aircons.append(H * _at(x0 + pitch * (i + 0.5) + 0.2, y + row * step, 0.0))


# The shop inside the arcade: the wall at the back of the walkway with its lit panes.
func _shop(H: Transform3D, w: float, kind: int, wall_index: int) -> void:
	var S := H * _at(0.0, 0.0, -ARCADE)
	var hw := w * 0.5
	var base: Color = [Pal.NAVY, Pal.WOOD_DARK, Pal.SLATE, Pal.ASPHALT_LIGHT][wall_index % 4]
	match kind:
		_GLASS:     # a shop behind plate glass, a bright white light
			var n := maxi(roundi(w / 2.6), 3)
			_storey(S, -hw, hw, 0.0, ARCADE_H, n, w / n - 0.2, 2.5, 0.45, base, 1.0, SHOP_WHITE, 3)
			var stripe := S * _at(0.0, 3.3, 0.1)
			CityProps.slab(_fronts, stripe, Vector3(w - 0.6, 0.34, 0.1), _pick(NEONS), 3, CityProps.SIGN_DARK)
		_EATERY:    # open counters in warm light, lanterns under the beam
			var n := maxi(roundi(w / 4.2), 2)
			_storey(S, -hw, hw, 0.0, ARCADE_H, n, w / n - 0.7, 2.3, 1.0, base, 1.0, SHOP_WARM, 3)
			_fronts.set_color(Pal.WOOD)
			CityProps.cuboid(_fronts, S, Vector3(-hw + 0.5, 0.0, 0.0), Vector3(hw - 0.5, 1.0, 0.5), CityProps.FRONT | CityProps.TOP | CityProps.LEFT | CityProps.RIGHT)
			var hung := 2 + _rng.randi() % 2
			for i in hung:
				_lanterns.append(H * _at(-hw + w * (i + 0.5) / hung, ARCADE_H - 0.05, -0.3))
		_SHUTTER:   # closed for the night
			var n := maxi(roundi(w / 3.6), 2)
			_storey(S, -hw, hw, 0.0, ARCADE_H, n, w / n - 0.5, 3.0, 0.06, base, 0.0, NO_LIGHTS, 2, Pal.STEEL)
			if _rng.randf() < 0.7:
				_plants.append(H * _at(_rng.randf_range(-hw + 1.0, hw - 1.0), 0.0, -ARCADE + 0.5))
		_DOOR:      # a doorway in coloured light, a tube round it
			var glow := _pick(DOOR_GLOWS)
			var glows: Array[Color] = [glow]
			_storey(S, -hw, hw, 0.0, ARCADE_H, 1, 2.4, 2.9, 0.08, base, 1.0, glows, 3)
			CityProps.tube_frame(_signs, S * _at(0.0, 1.58, 0.1), 3.0, 3.16, Pal.NEON_CYAN if glow == Pal.NEON_MAGENTA else Pal.NEON_MAGENTA, 0.08)
			for sx: float in [-1.0, 1.0]:
				_plants.append(H * _at(sx * 2.1, 0.0, -ARCADE + 0.45))
		_:          # a tea shop or a chemist: green light
			var n := maxi(roundi(w / 3.0), 3)
			_storey(S, -hw, hw, 0.0, ARCADE_H, n, w / n - 0.3, 2.4, 0.6, base, 1.0, SHOP_GREEN, 3)
			_lanterns.append(H * _at(-hw + 0.9, ARCADE_H - 0.05, -0.3))


# The shop's name on the band over the arcade.
func _name_board(H: Transform3D, w: float, shop: int) -> void:
	var names: PackedStringArray
	match shop:
		_GLASS:
			names = ["24H", "OPEN 24H", "BANK", "TAIPEI 24H", "台北 24H"]
		_EATERY:
			names = ["牛肉 NOODLES", "包子 BAO", "小吃", "豆花", "牛肉", "NOODLES", "夜市 小吃", "BBQ", "RICE 米", "包子"]
		_SHUTTER:
			names = ["平安", "大吉", "山水", "東門", "中山"]
		_DOOR:
			names = ["KTV", "BAR", "HOTEL", "月光 BAR", "KTV 24H"]
		_:
			names = ["茶 TEA", "PHARMACY", "花茶", "TEA", "冰 茶", "PHARMACY 24H"]
	var text := names[_rng.randi() % names.size()]
	var height := minf(0.78, (w - 1.6) / StrokeFont.measure(text, 1.0))
	var at := H * _at(0.0, (ARCADE_H + BEAM_TOP) * 0.5, 0.13)
	var neon := _rng.randi() % NEONS.size()
	if shop == _SHUTTER:
		# the shop is shut and so is its sign: paint on a dark board
		CityProps.slab(_signs, at, Vector3(StrokeFont.measure(text, height) + 0.5, 1.02, 0.2), Pal.NAVY, 0, CityProps.SIGN_DARK)
		_signs.set_color(Pal.CREAM_WALL)
		CityProps.write(_signs, _words, text, at * _at(0.0, -0.5 * height, 0.16), height)
	elif _rng.randf() < 0.5:
		CityProps.board(_signs, _words, at, PackedStringArray([text]), false, height, CityProps.NEON, NEONS[neon], NEONS[(neon + 1 + _rng.randi() % 3) % NEONS.size()], 0, 1)
	else:
		var box: Array = _pick_box()
		CityProps.board(_signs, _words, at, PackedStringArray([text]), false, height, CityProps.LIGHTBOX, box[0], box[1], box[2], 1)


# A lit box sign's colours: [panel, lettering, emission level of the lettering (0 = paint)].
func _pick_box() -> Array:
	var boxes: Array = [
		[Pal.LANTERN_RED, Pal.PAPER_GLOW, 5],
		[Pal.GOLD_GLOW, Pal.DEEP_RED, 0],
		[Pal.PAPER_GLOW, Pal.VERMILION, 0],
		[Pal.NEON_CYAN, Pal.NAVY, 0],
		[Pal.NEON_MAGENTA, Pal.PAPER_GLOW, 5],
		[Pal.NEON_LIME, Pal.NAVY, 0],
		[Pal.NEON_ORANGE, Pal.NAVY, 0],
	]
	return boxes[_rng.randi() % boxes.size()]


# Sign boards one above the other, standing out from the wall of `H` at x: from y0 up
# to y1, their inner edges `clear` metres or more from the wall and their outer edges
# no further out than `reach`; `most` boards at most. `facing`: the world z direction
# (+1 south, -1 north) of the one face that is lettered, 0 to letter both.
func _stack(H: Transform3D, x: float, y0: float, y1: float, clear: float, reach: float, facing: float, most: int = 4) -> void:
	var y := y0 + _rng.randf_range(0.0, 0.8)
	var made := 0
	while y1 - y > 2.4 and made < most:
		var text := _deal()
		var hanzi := CityProps.is_hanzi(text)
		var height := _rng.randf_range(1.15, 1.9) if hanzi else _rng.randf_range(0.9, 1.3)
		# a short Latin word may lie on a box; everything else stands upright
		var upright := hanzi or text.length() > 3 or _rng.randf() < 0.35
		var size := CityProps.board_size(PackedStringArray([text]), upright, height)
		var fit := minf(1.0, minf((y1 - y) / size.y, (reach - clear) / size.x))
		if fit < 0.5:
			break
		height *= fit
		size *= fit
		var inner := clear + _rng.randf() * (reach - clear - size.x)
		var F := _facing(H * Transform3D(_OUT, Vector3(x, y + size.y * 0.5, inner + size.x * 0.5)), facing)
		var faces := 2 if facing == 0.0 else 1
		_signs_made += 1
		var buf := _buzz if _signs_made % 9 == 4 else _signs
		var neon := _rng.randi() % NEONS.size()
		if buf == _buzz or _rng.randf() < 0.58:
			CityProps.board(buf, _words, F, PackedStringArray([text]), upright, height, CityProps.NEON, NEONS[neon],
					NEONS[(neon + 1 + _rng.randi() % 3) % NEONS.size()], 0, faces)
		else:
			var box: Array = _pick_box()
			CityProps.board(buf, _words, F, PackedStringArray([text]), upright, height, CityProps.LIGHTBOX, box[0], box[1], box[2], faces)
		# the two arms it hangs on
		_signs.set_color(Pal.RUBBER)
		for arm: float in [0.3, size.y - 0.3]:
			_signs.quad(H * Vector3(x, y + arm - 0.05, 0.0), H * Vector3(x, y + arm - 0.05, inner),
					H * Vector3(x, y + arm + 0.05, inner), H * Vector3(x, y + arm + 0.05, 0.0))
		y += size.y + _rng.randf_range(0.35, 1.1)
		made += 1


# The frame of a board whose +z face is to be lettered alone, turned so that face looks
# towards world z `facing` (+1 south, -1 north); unchanged for 0 (both faces lettered).
static func _facing(F: Transform3D, facing: float) -> Transform3D:
	if facing * F.basis.z.z < 0.0:
		return F * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	return F


# What stands on a roof: tanks, a room under a tin roof, a stair head, an aerial, a
# hoarding (lettered as `facing` says, see _stack()).
func _roof_things(H: Transform3D, w: float, depth: float, roof: float, top: float, wall_index: int, facing: float) -> void:
	var b := _fronts
	var hw := w * 0.5
	var pick := _rng.randi() % 5
	var back := minf(depth, 15.0)
	if pick <= 1:
		# a room added on the roof, under tin
		var x0 := -hw + _rng.randf_range(0.8, 1.6)
		var x1 := hw - _rng.randf_range(0.8, 1.6)
		var z0 := -_rng.randf_range(1.6, 2.6)
		var z1 := z0 - _rng.randf_range(4.5, 6.5)
		var yr := roof + 2.5
		_storey(H * _at(0, 0, z0), x0, x1, roof, yr, 2, 1.3, 1.2, 0.8, WALLS[(wall_index + 3) % WALLS.size()], 0.6, WINDOW_LIGHTS)
		b.set_color(WALLS[(wall_index + 3) % WALLS.size()])
		CityProps.cuboid(b, H, Vector3(x0, roof, z1), Vector3(x1, yr, z0), CityProps.LEFT | CityProps.RIGHT | CityProps.BACK)
		b.set_color(_pick(TIN))
		b.prism(H * Transform3D(_OUT, Vector3((x0 + x1) * 0.5, yr, 0.0)), PackedVector2Array([Vector2(z1 - 0.3, 0.0), Vector2(z0 + 0.5, 0.0),
				Vector2(z0 + 0.5, 0.12), Vector2((z0 + z1) * 0.5, 0.95), Vector2(z1 - 0.3, 0.12)]), x1 - x0 + 0.5, _L)
	elif pick == 2:
		# the head of the stairs
		b.set_color(WALLS[wall_index])
		var x := _rng.randf_range(-hw + 1.8, hw - 1.8)
		CityProps.cuboid(b, H, Vector3(x - 1.5, roof, -back + 1.0), Vector3(x + 1.5, roof + 2.6, -back + 4.2),
				CityProps.SIDES | CityProps.TOP)
	elif pick == 3 and depth > 6.0:
		_hoarding(H, _rng.randf_range(-hw + 1.0, hw - 1.0), top, minf(depth - 2.0, 11.0), facing)
	if _rng.randf() < 0.35:
		# an aerial
		var x := _rng.randf_range(-hw + 0.6, hw - 0.6)
		b.set_color(Pal.STEEL)
		b.box(H * _at(x, top + 1.8, -1.2), Vector3(0.07, 3.6, 0.07), 0.0)
		for k in 3:
			b.box(H * _at(x, top + 2.4 + 0.45 * k, -1.2), Vector3(1.1 - 0.25 * k, 0.05, 0.05), 0.0)
	for k in 1 + _rng.randi() % 2:
		_tanks.append(H * _at(_rng.randf_range(-hw + 1.2, hw - 1.2), roof, -back + _rng.randf_range(1.2, 3.0) + k * 0.1, _rng.randf() * 360.0))


# A hoarding on legs on the roof, across the street's direction so its faces are seen
# along the street. x: where on the front it stands, y: the parapet it stands on;
# `facing` as for _stack().
func _hoarding(H: Transform3D, x: float, y: float, room: float, facing: float) -> void:
	var text := ROOF_WORDS[_rng.randi() % ROOF_WORDS.size()]
	var height := _rng.randf_range(1.7, 2.5)
	var size := CityProps.board_size(PackedStringArray([text]), false, height)
	if size.x > room:
		height *= room / size.x
		size *= room / size.x
	var F := _facing(H * Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(x, y + 1.3 + size.y * 0.5, -0.8 - size.x * 0.5)), facing)
	var faces := 2 if facing == 0.0 else 1
	var neon := _rng.randi() % NEONS.size()
	_signs_made += 1
	if _rng.randf() < 0.5:
		CityProps.board(_signs, _words, F, PackedStringArray([text]), false, height, CityProps.NEON, NEONS[neon], NEONS[(neon + 2) % NEONS.size()], 0, faces, 0.3)
	else:
		var box: Array = _pick_box()
		CityProps.board(_signs, _words, F, PackedStringArray([text]), false, height, CityProps.LIGHTBOX, box[0], box[1], box[2], faces, 0.3)
	_signs.set_color(Pal.STEEL)
	for k in 3:
		var z := -0.8 - size.x * (0.1 + 0.4 * k)
		_signs.box(H * _at(x, y + 0.2, z), Vector3(0.14, 2.6, 0.14), 0.0)


# The back of an east-side house, which looks on the Dragon Run: bare wall, small
# windows, pipes, air conditioners, a lean-to under tin, now and then a sign.
func _back(H: Transform3D, w: float, depth: float, storeys: int, roof: float, top: float, wall_index: int, shop: int) -> void:
	var b := _fronts
	var hw := w * 0.5
	var R := H * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -depth))
	var wall := WALLS[wall_index].lerp(Pal.CONCRETE, 0.45)
	var n := maxi(int(w / 3.4), 2)
	_storey(R, -hw, hw, GROUND, BEAM_TOP, 1, 1.2, 2.2, -GROUND, wall, 0.0, NO_LIGHTS, 2, Pal.WOOD_DARK)
	for j in storeys - 1:
		var y := BEAM_TOP + j * FLOOR_H
		_storey(R, -hw, hw, y, y + FLOOR_H, n, 1.0, 1.2, 1.2, wall, 0.4, WINDOW_LIGHTS)
	b.set_color(wall)
	CityProps.rect(b, R, -hw, hw, roof, top, 0.0, 0.0, _L, _L, _L)
	_hang_aircons(R, -hw, hw, n, BEAM_TOP + 0.6, FLOOR_H)
	# rain pipes, and the kitchen's flue up the wall of a house that cooks
	for k in 1 + _rng.randi() % 2:
		b.set_color(_pick(PIPES))
		var x := -hw + 0.4 + k * (w - 0.8)
		b.box(R * _at(x, (GROUND + roof) * 0.5, 0.1), Vector3(0.16, roof - GROUND, 0.16), _L)
	var room := EAST - 0.5 - (_front + depth)
	if shop == _EATERY:
		b.set_color(CityProps.STAINLESS)
		var x := _rng.randf_range(-hw + 1.4, hw - 1.4)
		b.box(R * _at(x, (3.0 + top + 1.2) * 0.5, 0.3), Vector3(0.5, top + 1.2 - 3.0, 0.5), _L)
		b.box(R * _at(x, top + 1.45, 0.05), Vector3(0.7, 0.5, 1.0), _L)
	# a lean-to: a low room against the back wall under a sloping tin roof, a lit window
	if room > 3.0 and _rng.randf() < 0.7:
		var x0 := -hw + _rng.randf_range(0.0, w * 0.3)
		var x1 := hw - _rng.randf_range(0.0, w * 0.3)
		var out := minf(room, _rng.randf_range(3.0, 5.0))
		var ya := _rng.randf_range(3.0, 6.4)
		b.set_color(WALLS[(wall_index + 2) % WALLS.size()].lerp(Pal.CONCRETE, 0.3))
		CityProps.cuboid(b, R, Vector3(x0, GROUND, 0.0), Vector3(x1, ya, out), CityProps.LEFT | CityProps.RIGHT)
		_storey(R * _at(0, 0, out), x0, x1, GROUND, ya, 1, minf(1.6, x1 - x0 - 1.0), 1.1, 1.5 - GROUND,
				WALLS[(wall_index + 2) % WALLS.size()].lerp(Pal.CONCRETE, 0.3), 0.7, WINDOW_LIGHTS)
		b.set_color(_pick(TIN))
		b.quad(R * Vector3(x0 - 0.2, ya + 0.9, 0.0), R * Vector3(x1 + 0.2, ya + 0.9, 0.0), R * Vector3(x1 + 0.2, ya, out + 0.3),
				R * Vector3(x0 - 0.2, ya, out + 0.3), 0.0, _E, _E, _E)
		b.tri(R * Vector3(x0, ya, 0.0), R * Vector3(x0, ya + 0.9, 0.0), R * Vector3(x0, ya, out), 0.0, 0.0, 0.0)
		b.tri(R * Vector3(x1, ya, 0.0), R * Vector3(x1, ya + 0.9, 0.0), R * Vector3(x1, ya, out), 0.0, 0.0, 0.0)
		if _rng.randf() < 0.5:
			_tanks.append(R * _at((x0 + x1) * 0.5, ya + 0.45, out * 0.5))
		room -= out
	elif room > 1.6 and _rng.randf() < 0.75:
		_stack(R, _rng.randf_range(-hw + 0.5, hw - 0.5), BEAM_TOP + 0.8, top, 0.25, minf(room, 3.2), 0.0)
	# a lamp over the back door
	b.set_glow(Pal.PAPER_GLOW, 4)
	b.box(R * _at(0.0, 3.0, 0.2), Vector3(0.5, 0.22, 0.3), _L)


# The taller row behind the west side: plain blocks, their windows drawn by the
# material, a few with a roof sign that looks down the street.
func _rear_row() -> void:
	var b := _rear
	var x1 := -(_front + 16.0 + 3.0)
	var x0 := -(WEST - 15.0)
	var slot := -_rail - RAIL_GAP * 0.5 - 1.5
	var signs := 0
	for stretch: Array in [[-_north + 0.5, slot], [slot + RAIL_GAP + 3.0, _south - 0.5]]:
		var z: float = stretch[0]
		var end: float = stretch[1]
		while end - z > 16.0:
			var w := minf(_rng.randf_range(20.0, 32.0), end - z)
			if end - z - w < 16.0:
				w = end - z
			var h := snappedf(_rng.randf_range(27.0, 46.0), FLOOR_H) + 1.0
			var near := x1 - _rng.randf_range(0.0, 3.0)
			var far := x0 + _rng.randf_range(0.0, 5.0)
			b.set_color(_pick(REAR_WALLS))
			CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(far, GROUND, z), Vector3(near, h, z + w - 3.0), CityProps.SIDES)
			b.set_color(Pal.ASPHALT)
			b.quad(Vector3(far, h - 0.8, z), Vector3(near, h - 0.8, z), Vector3(near, h - 0.8, z + w - 3.0), Vector3(far, h - 0.8, z + w - 3.0))
			b.set_color(Pal.SLATE)
			CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(far + 4.0, h - 0.8, z + 3.0), Vector3(far + 10.0, h + 2.4, z + 9.0), CityProps.SIDES | CityProps.TOP)
			if _rng.randf() < 0.45:
				# a line of neon round the roof
				b.set_glow(_pick(NEONS), 6)
				CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(far - 0.1, h - 0.25, z - 0.1), Vector3(near + 0.1, h + 0.05, z + w - 2.9), CityProps.SIDES, 0.0)
			elif signs < 4:
				# a roof sign across the street's direction, read from the south and from the north
				var text := ROOF_WORDS[(signs * 3 + 1) % ROOF_WORDS.size()]
				var height := 3.0
				var size := CityProps.board_size(PackedStringArray([text]), false, height)
				if size.x > near - far - 2.0:
					height *= (near - far - 2.0) / size.x
					size *= (near - far - 2.0) / size.x
				var at := Transform3D(Basis.IDENTITY, Vector3(near - 1.0 - size.x * 0.5, h + 1.6 + size.y * 0.5, z + w * 0.5))
				var neon := (signs * 2 + 1) % NEONS.size()
				CityProps.board(_signs, _words, at, PackedStringArray([text]), false, height, CityProps.NEON, NEONS[neon], NEONS[(neon + 2) % NEONS.size()], 0, 2, 0.4)
				_signs.set_color(Pal.STEEL)
				for k in 3:
					_signs.box(_at(near - 1.0 - size.x * (0.1 + 0.4 * k), h + 0.6, z + w * 0.5), Vector3(0.2, 2.6, 0.2), 0.0)
				_signs_made += 1
				signs += 1
			z += w


# ---------------------------------------------------------------------------
# the pavements and what stands on them
# ---------------------------------------------------------------------------

# The pavement of one side: slabs from the kerb to the columns, the kerb stones, and the
# paved squares under the railway.
func _pavement(side: float) -> void:
	var b := _fronts
	var P := _side_frame(side, _kerb, 0.0)
	# (in this frame x runs along the street and -z away from the road)
	var x0 := -_south if side < 0.0 else -_north
	var x1 := _north if side < 0.0 else _south
	var x := x0
	var k := 0
	while x < x1 - 0.01:
		var xn := minf(x + 5.0, x1)
		b.set_color(Pal.CONCRETE)
		b.quad(P * Vector3(x, 0.0, 0.0), P * Vector3(xn, 0.0, 0.0), P * Vector3(xn, 0.0, -0.35), P * Vector3(x, 0.0, -0.35), _L, _L + _D, 0.0, _L + _D)
		b.quad(P * Vector3(x, GROUND, 0.0), P * Vector3(xn, GROUND, 0.0), P * Vector3(xn, 0.0, 0.0), P * Vector3(x, 0.0, 0.0), _L, _L + _D, _L, _L + _D)
		b.set_color(Pal.ASPHALT_LIGHT if k % 2 == 0 else Pal.ASPHALT_LIGHT.lerp(Pal.CONCRETE, 0.25))
		b.quad(P * Vector3(x, 0.0, -0.35), P * Vector3(xn, 0.0, -0.35), P * Vector3(xn, 0.0, -PAVEMENT), P * Vector3(x, 0.0, -PAVEMENT),
				0.0, _L + _D, 0.0, _L + _D)
		x = xn
		k += 1
	# the square under the railway, back to the station on the west side and the store on the east
	var deep := (WEST - 47.0 if side < 0.0 else EAST - 12.0) - _front
	var mid := (_rail if side < 0.0 else -_rail)
	b.set_color(Pal.ASPHALT)
	b.quad(P * Vector3(mid - RAIL_GAP * 0.5, 0.0, -PAVEMENT), P * Vector3(mid + RAIL_GAP * 0.5, 0.0, -PAVEMENT),
			P * Vector3(mid + RAIL_GAP * 0.5, 0.0, -PAVEMENT - deep), P * Vector3(mid - RAIL_GAP * 0.5, 0.0, -PAVEMENT - deep), _L + _D, 0.0, 0.0, 0.0)


# Lamps, trees, bus stops, vending machines, crossing signals and bollards.
func _furniture() -> void:
	_bus_stop(-1.0, 31.0)
	_bus_stop(1.0, -47.0)
	for side: float in [-1.0, 1.0]:
		# the railway's piers stand on the pavement: its square stays clear, behind bollards
		_take(side, -_rail - RAIL_GAP * 0.5, -_rail + RAIL_GAP * 0.5)
		for k in 9:
			_bollards.append(_at(side * (_kerb + 0.3), 0.0, -_rail - 6.4 + k * 1.6))
		for k in 5:
			_bollards.append(_at(side * (_kerb + 0.3), 0.0, -_north + 1.0 + k * 1.6))
		_take(side, -_north, -_north + 8.0)
		for z: float in [-16.0, 66.0]:
			_signal(side, z)
		for z: float in [-64.0, 6.5, 52.0]:
			_vending(side, z + side * 3.0)
		# a lamp every 24 m, a tree between two lamps; none beside the start gate
		var z := 12.0
		while z < _south - 2.0:
			_lamp(side, z)
			_lamp(side, -z)
			z += 24.0
		_lamp(side, -_north + 15.0)
		z = 24.0
		while z < _north - 12.0:
			_tree(side, -z)
			if z < _south - 2.0:
				_tree(side, z)
			z += 24.0


func _lamp(side: float, z: float) -> void:
	if _taken(side, z - 0.6, z + 0.6):
		return
	_lamps.append(_side_frame(side, _kerb + 0.55, z))
	_take(side, z - 0.6, z + 0.6)


func _tree(side: float, z: float) -> void:
	if _taken(side, z - 1.0, z + 1.0) or absf(z) < 9.0:
		return
	# far enough in that the crown (1.4 m round the trunk) keeps the verge clear
	_trees.append(_side_frame(side, _kerb + 1.5, z) * _at(0, 0, 0, _rng.randf() * 360.0))
	_take(side, z - 1.0, z + 1.0)


# A bus shelter: a roof on two posts, a lit panel at its back, a bench, the stop's sign.
func _bus_stop(side: float, z: float) -> void:
	var b := _fronts
	var P := _side_frame(side, _kerb + 1.5, z)
	_take(side, z - 4.6, z + 4.6)
	b.set_color(Pal.STEEL)
	for sx: float in [-2.3, 2.3]:
		b.box(P * _at(sx, 1.3, -0.7), Vector3(0.12, 2.6, 0.12), _L)
	b.set_color(Pal.NAVY_LIGHT)
	b.box(P * _at(0.0, 2.66, -0.1), Vector3(5.4, 0.12, 1.9), _L)
	b.set_color(Pal.WOOD)
	b.box(P * _at(-0.9, 0.5, -0.45), Vector3(2.4, 0.08, 0.45), _L)
	var panel := P * _at(1.2, 1.45, -0.72)
	CityProps.board(_signs, _words, panel, PackedStringArray(["台北", "TAIPEI"]), false, 0.5, CityProps.LIGHTBOX, Pal.PAPER_GLOW, Pal.VERMILION, 0, 1, 0.12)
	# the stop's sign: a disc on a pole, facing the traffic
	b.set_color(Pal.STEEL)
	b.box(P * _at(3.3, 1.5, 0.3), Vector3(0.09, 3.0, 0.09), _L)
	var disc := P * Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(3.3, 3.2, 0.3))
	for face in 2:
		var D := disc * Transform3D(Basis(Vector3.UP, PI * face), Vector3(0, 0, 0.05))
		var rim := PackedVector3Array()
		for i in 8:
			rim.append(D * Vector3(cos(TAU * (i + 0.5) / 8.0) * 0.55, sin(TAU * (i + 0.5) / 8.0) * 0.55, 0.0))
		_signs.set_color(Pal.AWNING_BLUE)
		_signs.poly(rim, _E)
		_signs.set_glow(Pal.ROAD_PAINT, 2)
		CityProps.write(_signs, _words, "BUS", D * _at(0.0, -0.17, 0.04), 0.34)


# A vending machine against the columns, its lit front to the road.
func _vending(side: float, z: float) -> void:
	var b := _fronts
	var P := _side_frame(side, _front - 0.5, z)
	b.set_color(_pick(MACHINES))
	b.box(P * _at(0.0, 0.98, 0.0), Vector3(1.15, 1.96, 0.8), _L)
	CityProps.slab(b, P * _at(-0.12, 1.25, 0.43), Vector3(0.8, 1.15, 0.08), Pal.WINDOW_COOL, 3, CityProps.SIGN_DARK)
	CityProps.slab(b, P * _at(0.42, 1.2, 0.43), Vector3(0.16, 0.5, 0.08), Pal.NEON_LIME, 3, CityProps.SIGN_DARK)


# A crossing signal at the kerb: a post, a box with the seconds left in red and a green bar.
func _signal(side: float, z: float) -> void:
	var b := _fronts
	var P := _side_frame(side, _kerb + 0.45, z)
	_take(side, z - 0.5, z + 0.5)
	b.set_color(Pal.STEEL)
	b.box(P * _at(0.0, 1.9, 0.0), Vector3(0.14, 3.8, 0.14), _L)
	b.set_color(CityProps.SIGN_DARK)
	b.box(P * _at(0.0, 3.5, 0.2), Vector3(0.6, 1.2, 0.26), _L)
	_signs.set_glow(Pal.LANTERN_RED, 5)
	CityProps.write(_signs, _words, "%02d" % (7 + _rng.randi() % 20), P * _at(0.0, 3.55, 0.36), 0.36)
	_signs.set_glow(Pal.NEON_LIME, 4)
	CityProps.rect(_signs, P, -0.2, 0.2, 3.1, 3.3, 0.36)


# The rows of parked scooters along one side's pavement: tails to the road, leaning on
# their stands, in groups with painted bays, spread over the whole length wherever
# nothing else stands.
func _park_scooters(side: float) -> void:
	var b := _fronts
	var P := _side_frame(side, _kerb, 0.0)
	var groups := 8
	var parked := 0
	for g in groups:
		@warning_ignore("integer_division")
		var count := (SCOOTERS_A_SIDE - parked) / (groups - g)
		var span := count * 0.85
		var z := lerpf(-_north + 9.0, _south - 12.0, (g + _rng.randf_range(0.1, 0.5)) / groups)
		var tries := 0
		while _taken(side, z - 0.4, z + span + 0.4) and tries < 30:
			z += 0.8
			tries += 1
		if tries >= 30:
			continue
		_take(side, z - 0.4, z + span + 0.4)
		for i in count:
			var at := _side_frame(side, _kerb + 1.4 + _rng.randf_range(-0.08, 0.08), z + (i + 0.5) * 0.85)
			_scooters.append(at * Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.14, 0.14)) * Basis(Vector3(0, 0, 1), 0.15), Vector3.ZERO))
			_scooter_tints.append(SCOOTER_TINTS[_rng.randi() % SCOOTER_TINTS.size()])
		# the painted bay: a line at the heads, one at either end (x runs along the street here)
		b.set_glow(Pal.ROAD_PAINT, 1)
		var x0 := z if side > 0.0 else -z - span
		for line: Array in [[x0 - 0.1, x0 + span + 0.1, -2.5, -2.4], [x0 - 0.1, x0, -2.4, -0.45], [x0 + span, x0 + span + 0.1, -2.4, -0.45]]:
			var xa: float = line[0]
			var xb: float = line[1]
			var za: float = line[2]
			var zb: float = line[3]
			b.quad(P * Vector3(xa, 0.04, za), P * Vector3(xb, 0.04, za), P * Vector3(xb, 0.04, zb), P * Vector3(xa, 0.04, zb))
		parked += count


# ---------------------------------------------------------------------------
# the elevated railway
# ---------------------------------------------------------------------------

# The viaduct across the boulevard with its piers, the station on the west side, the
# store the line runs into on the east side, and the train (a node of its own, added to
# `root`).
func _railway(root: Node3D) -> void:
	var v := _viaduct
	var zv := -_rail
	var y0 := RAIL_UNDER
	var y1 := y0 + RAIL_DECK
	var x_west := -(WEST - 2.6)        # the station's end wall
	var x_store := EAST - 12.0         # the face of the store the line runs into
	var x_east := EAST - 0.6
	var length := CityProps.train_length(TRAIN_CARS)
	var x_station := x_west + 0.7 + length + 0.6       # the open end of the station
	# things that run along the line are outlines pushed along x
	var along := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))

	# --- the viaduct: a box girder, a parapet either side with a line of light ---
	v.set_color(Pal.CONCRETE)
	v.prism(Transform3D(along, Vector3((x_station + x_store + 4.0) * 0.5, 0.0, zv)), PackedVector2Array([Vector2(-1.4, y0), Vector2(1.4, y0),
			Vector2(2.7, y0 + 0.8), Vector2(2.7, y1), Vector2(-2.7, y1), Vector2(-2.7, y0 + 0.8)]), x_store + 4.0 - x_station, _L)
	for sz: float in [-1.0, 1.0]:
		v.set_color(Pal.STONE)
		v.box(_at((x_station + x_store) * 0.5, y1 + 0.55, zv + sz * 2.6), Vector3(x_store - x_station, 1.1, 0.2), _L)
		v.set_glow(Pal.WINDOW_COOL, 5)
		v.quad(Vector3(x_station, y1 + 0.82, zv + sz * 2.72), Vector3(x_store, y1 + 0.82, zv + sz * 2.72),
				Vector3(x_store, y1 + 0.96, zv + sz * 2.72), Vector3(x_station, y1 + 0.96, zv + sz * 2.72))
	# its name over the road, for the cars that come up the boulevard
	CityProps.board(v, _words, _at(0.0, y0 + 1.05, zv + 2.86), PackedStringArray(["西門 XIMEN"]), false, 1.25, CityProps.NEON, Pal.PAPER_GLOW, Pal.NEON_CYAN, 0, 1, 0.2)
	# T-shaped piers on the pavements and in the east square
	for x: float in [-(_kerb + 2.2), _kerb + 2.2, (_front + x_store) * 0.5 + 2.0]:
		v.set_color(Pal.CONCRETE)
		v.cylinder(_at(x, (GROUND + y0 - 1.2) * 0.5, zv), 0.8, y0 - 1.2 - GROUND, 8, _L)
		v.prism(Transform3D(along, Vector3(x, 0.0, zv)), PackedVector2Array([Vector2(-0.9, y0 - 1.3), Vector2(0.9, y0 - 1.3),
				Vector2(2.5, y0 - 0.35), Vector2(2.5, y0), Vector2(-2.5, y0), Vector2(-2.5, y0 - 0.35)]), 1.7, _L)

	# --- the station: a hall at street level, the platforms over it under a curved roof ---
	var b := _fronts
	b.set_color(Pal.SLATE)
	CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x_west + 1.5, GROUND, zv - 5.6), Vector3(x_station - 3.0, 5.0, zv + 5.6), CityProps.SIDES | CityProps.TOP)
	var door := Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(x_station - 2.94, 0.0, zv))
	CityProps.slab(b, door * _at(0.0, 2.0, 0.0), Vector3(9.6, 3.0, 0.1), Pal.WINDOW_COOL, 3, CityProps.SIGN_DARK)
	CityProps.board(_signs, _words, door * _at(0.0, 5.9, 0.3), PackedStringArray(["MRT 西門"]), false, 1.1, CityProps.NEON, Pal.NEON_CYAN, Pal.NEON_MAGENTA, 0, 1)
	b.set_color(Pal.CONCRETE)
	for k in 4:
		var x := x_west + 5.0 + k * (x_station - x_west - 10.0) / 3.0
		CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x - 0.6, 5.0, zv - 4.6), Vector3(x + 0.6, y0, zv + 4.6), CityProps.SIDES)
	b.set_color(Pal.STONE)
	b.box(_at((x_west + x_station) * 0.5, (y0 + y1) * 0.5, zv), Vector3(x_station - x_west, y1 - y0, 13.2), _L)
	for sz: float in [-1.0, 1.0]:
		b.box(_at((x_west + x_station) * 0.5, y1 + 0.6, zv + sz * 6.45), Vector3(x_station - x_west, 1.2, 0.3), _L)
		b.set_color(Pal.STEEL)
		for k in 5:
			var x := x_west + 1.0 + k * (x_station - x_west - 2.0) / 4.0
			CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x - 0.18, y1 + 1.2, zv + sz * 6.45 - 0.18), Vector3(x + 0.18, y1 + 4.7, zv + sz * 6.45 + 0.18), CityProps.SIDES)
		b.set_glow(Pal.PAPER_GLOW, 4)
		b.quad(Vector3(x_west + 1.0, y1 + 4.62, zv + sz * 5.3), Vector3(x_station - 0.5, y1 + 4.62, zv + sz * 5.3),
				Vector3(x_station - 0.5, y1 + 4.62, zv + sz * 5.7), Vector3(x_west + 1.0, y1 + 4.62, zv + sz * 5.7))
		b.set_color(Pal.STONE)
	b.box(_at(x_west + 0.2, y1 + 2.35, zv), Vector3(0.4, 4.7, 13.2), _L)
	b.set_color(Pal.JADE_ROOF)
	b.prism(Transform3D(along, Vector3((x_west + x_station) * 0.5, y1 + 4.7, zv)), PackedVector2Array([Vector2(-7.3, 0.0), Vector2(7.3, 0.0),
			Vector2(7.3, 0.3), Vector2(5.0, 1.15), Vector2(1.8, 1.65), Vector2(-1.8, 1.65), Vector2(-5.0, 1.15), Vector2(-7.3, 0.3)]),
			x_station - x_west + 1.0, _L)
	# the station's name on the end of its roof, read from the street and from the west
	CityProps.board(_signs, _words, Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(x_station - 1.0, y1 + 8.2, zv)),
			PackedStringArray(["西門", "XIMEN"]), false, 1.3, CityProps.LIGHTBOX, Pal.NEON_CYAN, Pal.NAVY, 0, 2, 0.3)

	# --- the store on the east side: the line runs into a portal in its west wall ---
	var z0 := zv - RAIL_GAP * 0.5
	var z1 := zv + RAIL_GAP * 0.5
	var portal_top := y1 + 5.3
	var store_top := y1 + 9.0
	b.set_color(TILE)
	CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x_store, GROUND, z0), Vector3(x_east, y1, z1), CityProps.LEFT | CityProps.FRONT | CityProps.BACK | CityProps.TOP)
	CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x_store, y1, z0), Vector3(x_east, portal_top, zv - 2.9), CityProps.LEFT | CityProps.FRONT | CityProps.BACK)
	CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x_store, y1, zv + 2.9), Vector3(x_east, portal_top, z1), CityProps.LEFT | CityProps.FRONT | CityProps.BACK)
	CityProps.cuboid(b, Transform3D.IDENTITY, Vector3(x_store, portal_top, z0), Vector3(x_east, store_top, z1),
			CityProps.LEFT | CityProps.FRONT | CityProps.BACK | CityProps.BOTTOM)
	b.set_color(Pal.ASPHALT_LIGHT)
	b.quad(Vector3(x_store, store_top - 0.7, z0), Vector3(x_east, store_top - 0.7, z0), Vector3(x_east, store_top - 0.7, z1), Vector3(x_store, store_top - 0.7, z1))
	b.set_color(CityProps.DARK_GLASS)
	b.quad(Vector3(x_east - 3.0, y1, zv - 2.9), Vector3(x_east - 3.0, y1, zv + 2.9), Vector3(x_east - 3.0, portal_top, zv + 2.9), Vector3(x_east - 3.0, portal_top, zv - 2.9))
	var west_face := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3(x_store - 0.08, 0.0, zv))
	CityProps.tube_frame(_signs, west_face * _at(0.0, (y1 + portal_top) * 0.5, 0.0), 6.3, portal_top - y1 + 0.5, Pal.NEON_CYAN, 0.14)
	for y: float in [2.2, 6.4, 9.9]:
		CityProps.slab(b, west_face * _at(0.0, y, 0.0), Vector3(RAIL_GAP - 1.6, 1.9, 0.1), Pal.WINDOW_WARM, 2, CityProps.SIGN_DARK)
	# its back, towards the Dragon Run: rows of windows and a big lit board
	var back := Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(x_east, 0.0, zv))
	var half := RAIL_GAP * 0.5
	_storey(back, -half, half, GROUND, 4.4, 2, 2.6, 2.6, 0.2 - GROUND, TILE, 0.0, NO_LIGHTS, 2, Pal.STEEL)
	for j in 2:
		_storey(back, -half, half, 4.4 + j * 3.6, 8.0 + j * 3.6, 4, 2.0, 1.9, 0.9, TILE, 0.55, WINDOW_LIGHTS)
	b.set_color(TILE)
	CityProps.rect(b, back, -half, half, 11.6, store_top, 0.0, 0.0, _L, _L, _L)
	CityProps.board(_signs, _words, back * _at(0.0, (11.6 + store_top) * 0.5, 0.2), PackedStringArray(["台北 MRT", "TAIPEI"]), false, 2.1, CityProps.LIGHTBOX,
			Pal.LANTERN_RED, Pal.PAPER_GLOW, 5, 1, 0.3)

	# scooters under the viaduct in the east square
	@warning_ignore("integer_division")
	var a_row := SCOOTERS_UNDER_RAIL / 2
	for i in SCOOTERS_UNDER_RAIL:
		var row := 1.0 if i < a_row else -1.0
		var x := _front + 3.2 + (i % a_row) * 0.85
		_scooters.append(Transform3D(Basis(Vector3.UP, PI * 0.5 * (1.0 + row) + _rng.randf_range(-0.12, 0.12)) * Basis(Vector3(0, 0, 1), 0.15),
				Vector3(x, 0.0, zv + row * 3.4)))
		_scooter_tints.append(SCOOTER_TINTS[_rng.randi() % SCOOTER_TINTS.size()])

	# --- the train ---
	var train := CityTrain.new()
	train.name = "Train"
	train.mesh = CityProps.train(TRAIN_CARS)
	train.material_override = LevelMat.toon_haze(LevelMat.toon(), 250.0, 1400.0)
	train.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	train.home = x_west + 0.7 + length * 0.5
	train.travel = (x_east - 3.6 - length * 0.5) - train.home
	train.position = Vector3(train.home, y1 + 0.65, zv)
	train.place()
	root.add_child(train)
