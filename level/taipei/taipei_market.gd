class_name TaipeiMarket
extends RefCounted
## The Night Market of Neo Taipei (DESIGN.md section 15, lap section 7): where the road
## forks into Market Street (main lap, at street level between the stalls) and the
## Lantern Skyway (alt lap, over the roofs of the market's shophouses).
##
##   the arch        a neon gateway over the trunk at feature market_arch, a beckoning
##                   cat on its crown; lanterns and bulbs strung from it to the split
##   Market Street   food carts, food trucks, stalls and folding tables on both sides
##                   from VERGE metres beside the road, sign boards on poles, standing
##                   signs, strings of lanterns and bulbs zigzagging over the road,
##                   scooters parked in rows at both ends
##   the south row   old shophouses with arcades behind the stalls, closing the view
##   the island      between the two branches: the lantern tower that marks the split,
##                   sign pylons, the second row of stalls, the backs of the skyway's houses
##   the skyway      shophouses whose roofs lie BED metres under the road and follow it:
##                   stilts and a building under each ramp, the skyway's own gateway
##                   where it reaches the roofs, a block under the kicker, the alley
##                   under the gap, the landing block, the narrow block of the open roof
##                   with a lit parapet either side and a real drop beyond
##   the north row   taller blocks behind the skyway with billboards and roof signs;
##                   along the open roof they stand back behind a yard
##
## Everything is placed from the two laps (level.track, TaipeiLayout.alt_track()) and
## their features. The street between street_in and street_out gives the market its
## axes: u runs along it (west), v across it (north), both in metres from street_in.
## (The houses under the skyway count on what the layout promises: between its two
## S-bends the skyway stays in one upright plane, parallel to that axis.)
## Nothing stands inside the driving corridor of either lap (TaipeiKit): beside a road
## at street level things begin VERGE metres from its edge, over a road they hang above
## the corridor's top, and under the skyway they end BED metres below it.
##
## Nodes: 12 meshes (toon and toon windows) and 12 MultiMeshes made by
## LevelMat.toon_multimesh() (see _assemble()). counts(node) says how many trucks,
## carts, stalls, lanterns ... a built market has; census(level) lists the tint of every
## instance (a headless run cannot read instance colours back from a MultiMesh).

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## The market's zone in the world (metres): nothing is built outside it.
const ZONE_X0 := 335.0
const ZONE_X1 := 760.0
const ZONE_Z0 := -112.0
const ZONE_Z1 := 0.0
## The inside of the Riverside Sweep belongs to the landmarks: stay this far from its centre.
const SWEEP_KEEP := 63.5

const VERGE := 3.2                 ## what stands beside a road at street level keeps this far from its edge
const BED := 0.62                  ## the roofs under the skyway lie this far under its surface
const FRONT_CLEAR := 9.6           ## the shophouse fronts stand this far behind the edge of Market Street
const ARCADE_H := 3.3              ## height of the arcade under the shophouses' upper floors
const ARCADE_D := 2.6              ## its depth
const ROW_DEPTH := 15.0            ## depth of a shophouse of the south row
const SKY_W := 8.65                ## half-width of the houses under the skyway, from the alt lap's centre line
const SKY_WIDE := 16.4             ## north face of the wider houses, whose roofs carry the clutter
const BED_N := 10.35               ## north edge of the road bed on a wider house: just outside the corridor
const BLOCK_MIN := 2.9             ## a house stands under the skyway where there is at least this much room
const CLEAR_UNDER := 3.8           ## stalls stand beside the skyway's houses only where the road is this high: over their signs
const NORTH_ROW := 17.5            ## the north row's fronts, metres north of the alt lap's centre line
const YARD := 6.5                  ## the north row stands this much further back along the open roof: the yard it drops into
const POLE_H := 10.6               ## poles of the strings over Market Street: the lanterns' feet stay over the corridor
const POLE_STEP := 11.0            ## metres of street from a pole to the next (they stand on alternate sides)
const FLOOR := 3.0                 ## floor height of every house here (the windows material's)

## Sign schemes: [lit box?, board colour, border glow, stroke colour]. A neon sign is a
## dark board with a glowing border and glowing strokes; a light box a lit panel with
## dark strokes.
const SCHEMES: Array = [
	[false, Pal.NAVY, Pal.NEON_MAGENTA, Pal.NEON_CYAN],
	[true, Pal.GOLD_GLOW, Pal.GOLD_GLOW, Pal.DEEP_RED],
	[false, Pal.DEEP_RED, Pal.GOLD_GLOW, Pal.PAPER_GLOW],
	[false, Pal.NAVY, Pal.NEON_CYAN, Pal.LANTERN_ORANGE],
	[true, Pal.PAPER_GLOW, Pal.PAPER_GLOW, Pal.VERMILION],
	[false, Pal.NAVY, Pal.NEON_LIME, Pal.NEON_MAGENTA],
	[false, Pal.TOWER_GLASS, Pal.LANTERN_ORANGE, Pal.NEON_LIME],
	[true, Pal.LANTERN_RED, Pal.LANTERN_RED, Pal.PAPER_GLOW],
]

## What the signs say. Upright boards (characters stacked): snacks, beef, tofu pudding,
## bao, great luck, peace, iced tea, flower tea, meat bun, and names of Taipei.
const WORDS_UP: Array[String] = ["小吃", "牛肉", "豆花", "包子", "大吉", "冰茶", "西門", "肉包", "平安", "花茶", "東門",
		"牛肉包", "中山", "台北", "月光", "大安", "龍門", "山水", "南門", "米", "茶", "冰", "火", "夜市", "大龍", "天天平安"]
## Boards that lie flat (one line).
const WORDS_FLAT: Array[String] = ["NOODLES", "茶 TEA", "BBQ", "24H", "冰 ICE", "包子 BAO", "HOT", "OPEN", "豆花 TOFU",
		"牛肉 BEEF", "RICE", "小吃 SNACKS", "台北", "TAIPEI", "大吉"]
## The short boards over the shops of the arcades.
const WORDS_SHOP: Array[String] = ["TEA", "24H", "ICE", "HOT", "BAO", "OPEN", "大吉", "RICE", "台北", "BBQ", "小吃"]
const WORDS_ARCH: Array[String] = ["夜市", "NIGHT MARKET", "台北", "小吃", "大吉", "平安", "LANTERN SKYWAY"]
const WORDS_BIG: Array[String] = ["夜市", "NEO TAIPEI", "龍", "出入平安", "安平豆花", "台南小吃", "24H", "NOODLES", "TEA", "BBQ"]

# kinds of things that stand in a row beside the street
const CART_A := 0
const CART_B := 1
const TRUCK := 2
const VAN := 3
const STALL_A := 4
const STALL_B := 5
const SEATS := 6
const CRATES := 7
const KIND_BATCH: Array[String] = ["CartsA", "CartsB", "Trucks", "Vans", "StallsA", "StallsB", "Seats", "Crates"]
const KIND_LENGTH: Array[float] = [3.3, 3.3, 4.3, 4.2, 4.5, 4.5, 2.7, 2.3]
const KIND_FRONT: Array[float] = [MarketProps.FRONT_CART, MarketProps.FRONT_CART, MarketProps.FRONT_TRUCK, MarketProps.FRONT_VAN,
		MarketProps.FRONT_STALL, MarketProps.FRONT_STALL, MarketProps.FRONT_SEATS, 0.45]
const KIND_DEPTH: Array[float] = [2.2, 2.2, 2.5, 2.5, 2.8, 2.8, 1.8, 1.0]

const AWNINGS: Array[Color] = [Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.TRUCK_YELLOW, Pal.TRUCK_MINT, Pal.VERMILION, Pal.JADE_ROOF]
const BODIES: Array[Color] = [Pal.TRUCK_YELLOW, Pal.TRUCK_MINT, Pal.AWNING_BLUE, Pal.AWNING_RED, Pal.PAPER, Pal.BLOSSOM, Pal.JADE_ROOF]
const SCOOTERS: Array[Color] = [Pal.AWNING_RED, Pal.KERB_WHITE, Pal.AWNING_BLUE, Pal.TRUCK_MINT, Pal.TRUCK_YELLOW, Pal.STEEL, Pal.BLOSSOM]
const LANTERNS: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.LANTERN_RED, Pal.PAPER_GLOW,
		Pal.LANTERN_RED, Pal.LANTERN_ORANGE]
const BULBS: Array[Color] = [Pal.PAPER_GLOW, Pal.GOLD_GLOW, Pal.PAPER_GLOW, Pal.WINDOW_WARM, Pal.NEON_CYAN, Pal.PAPER_GLOW,
		Pal.GOLD_GLOW, Pal.NEON_MAGENTA]
const WALLS: Array[Color] = [Pal.NAVY_LIGHT, Pal.SLATE, Pal.DEEP_RED, Pal.STONE, Pal.NAVY, Pal.TOWER_GLASS, Pal.CONCRETE, Pal.WOOD_DARK]


# the instances of one MultiMesh
class Batch:
	var xforms: Array[Transform3D] = []
	var tints: PackedColorArray = PackedColorArray()
	var phases: PackedFloat32Array = PackedFloat32Array()

	func add(xf: Transform3D, tint: Color = Color(0, 0, 0), phase: float = 0.0) -> void:
		xforms.append(xf)
		tints.append(tint)
		phases.append(phase)


var _main: TrackPath
var _alt: TrackPath
var _f: Dictionary
var _af: Dictionary
var _fork: TrackFork
var _rng := RandomNumberGenerator.new()
# the market's axes: origin (street_in, at street level), along the street, across it
var _o: Vector3
var _west: Vector3
var _north: Vector3
var _u_east: float
var _u_west: float
var _v_south: float
var _v_north: float
var _sweep: Vector3
# the two laps inside the zone, sampled: s, u, v of the centre line, half-width; the alt lap's height too
var _ms: PackedFloat32Array = PackedFloat32Array()
var _mu: PackedFloat32Array = PackedFloat32Array()
var _mv: PackedFloat32Array = PackedFloat32Array()
var _mhw: PackedFloat32Array = PackedFloat32Array()
var _as: PackedFloat32Array = PackedFloat32Array()
var _au: PackedFloat32Array = PackedFloat32Array()
var _av: PackedFloat32Array = PackedFloat32Array()
var _ahw: PackedFloat32Array = PackedFloat32Array()
var _ay: PackedFloat32Array = PackedFloat32Array()
var _vc: float                     # v of the skyway's centre line where it runs over the roofs
# u of the skyway's features
var _u_bld0: float                 # the house under the ramp up begins
var _u_roof: float
var _u_lip: float
var _u_land: float
var _u_open0: float
var _u_open1: float
var _u_bld1: float                 # the house under the ramp down ends
var _bufs: Dictionary = {}         # name -> ToonBuf
var _batches: Dictionary = {}      # name -> Batch
var _keep: Array = []              # [side, s0, s1] on the main lap: stretches of a side of the street no stall takes
var _arch_tops: Array[Vector3] = []     # the tops of the arch's two columns (south, north)
var _word: int = 0


## Builds the market for `level` (its track is the main lap). Returns the node "Market".
static func build(level: Level) -> Node3D:
	return TaipeiMarket.new()._make(level)


## What a built market holds: {trucks, carts, stalls, seats, crates, scooters, lanterns,
## bulbs, ac_units}, counted from the MultiMeshes under `market`.
static func counts(market: Node) -> Dictionary:
	var by_node: Dictionary = {}
	if market != null:
		for child in market.get_children():
			if child is MultiMeshInstance3D and (child as MultiMeshInstance3D).multimesh != null:
				by_node[String(child.name)] = (child as MultiMeshInstance3D).multimesh.instance_count
	return {
		"trucks": int(by_node.get("Trucks", 0)) + int(by_node.get("Vans", 0)),
		"carts": int(by_node.get("CartsA", 0)) + int(by_node.get("CartsB", 0)),
		"stalls": int(by_node.get("StallsA", 0)) + int(by_node.get("StallsB", 0)),
		"seats": int(by_node.get("Seats", 0)),
		"crates": int(by_node.get("Crates", 0)),
		"scooters": int(by_node.get("Scooters", 0)),
		"lanterns": int(by_node.get("Lanterns", 0)),
		"bulbs": int(by_node.get("Bulbs", 0)),
		"ac_units": int(by_node.get("AcUnits", 0)),
	}


## The instances of every MultiMesh the market of `level` has, without building a node:
## {node name: PackedColorArray}, the tint of each instance in order (black = none).
## The colour schemes of the trucks, carts and stalls are the distinct tints of theirs.
static func census(level: Level) -> Dictionary:
	var market := TaipeiMarket.new()
	market._plan(level)
	var out: Dictionary = {}
	for batch_name: String in market._batches:
		out[batch_name] = (market._batches[batch_name] as Batch).tints
	return out


## Every text the market writes (the test checks each character against StrokeFont).
static func words() -> Array[String]:
	var out: Array[String] = []
	out.append_array(WORDS_UP)
	out.append_array(WORDS_FLAT)
	out.append_array(WORDS_SHOP)
	out.append_array(WORDS_ARCH)
	out.append_array(WORDS_BIG)
	out.append_array(MarketProps.WORDS)
	return out


func _make(level: Level) -> Node3D:
	_plan(level)
	return _assemble()


# Fills the buffers and the batches: everything the market is, not yet as nodes.
func _plan(level: Level) -> void:
	_survey(level)
	_ground()
	_arch()
	_south_row()
	_skyway()
	_north_row()
	_alley()
	_island()
	_strings()
	_stalls()
	_scooters()


# ---------------------------------------------------------------------------
# the lie of the land
# ---------------------------------------------------------------------------

func _survey(level: Level) -> void:
	_main = level.track
	_alt = TaipeiLayout.alt_track()
	_f = level.features
	_af = TaipeiLayout.alt_features()
	_fork = TaipeiLayout.fork()
	_rng.seed = 7151884
	var a := _main.pos_at(float(_f["street_in"]))
	var b := _main.pos_at(float(_f["street_out"]))
	_o = Vector3(a.x, 0.0, a.z)
	_west = Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	_north = _west.cross(Vector3.UP)
	var mid := Vector3((ZONE_X0 + ZONE_X1) * 0.5, 0.0, (ZONE_Z0 + ZONE_Z1) * 0.5)
	_u_east = _uv(Vector3(ZONE_X1, 0.0, mid.z)).x + 4.0
	_u_west = _uv(Vector3(ZONE_X0, 0.0, mid.z)).x - 3.0
	_v_south = _uv(Vector3(mid.x, 0.0, ZONE_Z1)).y + 1.5
	_v_north = _uv(Vector3(mid.x, 0.0, ZONE_Z0)).y - 1.5
	_sweep = (_main.pos_at(float(_f["river_in"])) + _main.pos_at(float(_f["river_out"]))) * 0.5
	var s := float(_f["river_out"])
	var end := float(_f["fork_merge"]) + 60.0
	while s <= end:
		var c := _uv(_main.pos_at(s))
		if c.x >= _u_east and c.x <= _u_west:
			_ms.append(s)
			_mu.append(c.x)
			_mv.append(c.y)
			_mhw.append(_main.half_width_at(s))
		s += 1.0
	s = _fork.split_s
	while s <= _fork.merge_alt:
		var p := _alt.pos_at(s)
		var c := _uv(p)
		_as.append(s)
		_au.append(c.x)
		_av.append(c.y)
		_ahw.append(_alt.half_width_at(s))
		_ay.append(p.y)
		s += 0.5
	_vc = _uv(_alt.pos_at(float(_af["open_in"]))).y
	_u_roof = _alt_u(float(_af["roof_in"]))
	_u_lip = _alt_u(float(_af["gap"])) - 0.3
	_u_land = _alt_u(float(_af["landing"])) + 0.3
	_u_open0 = _alt_u(float(_af["open_in"]))
	_u_open1 = _alt_u(float(_af["open_out"]))
	# the houses under the two ramps reach as far down as a storey fits under the road
	_u_bld0 = _u_roof
	while _u_bld0 > _alt_u(float(_af["ramp_up_in"])) and _road_y(_u_bld0 - 0.5) - BED >= BLOCK_MIN:
		_u_bld0 -= 0.5
	_u_bld1 = _u_open1
	while _u_bld1 < _alt_u(float(_af["ramp_down_out"])) and _road_y(_u_bld1 + 0.5) - BED >= BLOCK_MIN:
		_u_bld1 += 0.5


# (u, v) of a world point
func _uv(p: Vector3) -> Vector2:
	var d := p - _o
	return Vector2(d.dot(_west), d.dot(_north))


# the world point at (u, v), y above street level
func _pt(u: float, v: float, y: float = 0.0) -> Vector3:
	return _o + _west * u + _north * v + Vector3(0.0, y, 0.0)


# Upright frame in the market's axes at (u, v), height y: its front (+Z) faces north,
# or south with face_north = false; X runs along the street.
func _row(u: float, v: float, y: float = 0.0, face_north: bool = true) -> Transform3D:
	if face_north:
		return Transform3D(Basis(_west, Vector3.UP, _north), _pt(u, v, y))
	return Transform3D(Basis(-_west, Vector3.UP, -_north), _pt(u, v, y))


# Upright frame at p whose front (+Z) points along the level direction `front`.
static func _facing(p: Vector3, front: Vector3) -> Transform3D:
	var z := Vector3(front.x, 0.0, front.z).normalized()
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p)


# Upright frame at street level beside lap t at (s, x): its front (+Z) faces the road,
# turned by yaw_deg; X runs along the road.
static func _beside(t: TrackPath, s: float, x: float, yaw_deg: float = 0.0) -> Transform3D:
	var st := TaipeiKit.standing(t, s, x, 0.0)
	st.basis = st.basis.rotated(Vector3.UP, (PI * 0.5 if x < 0.0 else -PI * 0.5) + deg_to_rad(yaw_deg))
	return st


static func _t(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


# index of the main-lap sample at u (the nearest one before it)
func _main_i(u: float) -> int:
	return clampi(_mu.bsearch(u) - 1, 0, _mu.size() - 1)


# the same on the alt lap
func _alt_i(u: float) -> int:
	return clampi(_au.bsearch(u) - 1, 0, _au.size() - 1)


# main-lap s at u
func _main_s(u: float) -> float:
	return _ms[_main_i(u)]


# u of a point of the alt lap
func _alt_u(s: float) -> float:
	return _uv(_alt.pos_at(s)).x


# height of the skyway's surface at u
func _road_y(u: float) -> float:
	var i := _alt_i(u)
	if i >= _au.size() - 1:
		return _ay[i]
	var w := clampf((u - _au[i]) / maxf(_au[i + 1] - _au[i], 1.0e-4), 0.0, 1.0)
	return lerpf(_ay[i], _ay[i + 1], w)


# the reach of one edge of Market Street between u0 and u1: (most southern v, most northern v)
func _main_edge(u0: float, u1: float, side: float) -> Vector2:
	var lo := INF
	var hi := -INF
	for i in range(_main_i(u0), mini(_main_i(u1) + 2, _mu.size())):
		var v := _mv[i] + side * _mhw[i]
		lo = minf(lo, v)
		hi = maxf(hi, v)
	return Vector2(lo, hi)


# the same for the north edge of the skyway (the trunk's where the road is one)
func _north_edge(u0: float, u1: float) -> float:
	var hi := -INF
	if u1 > _au[0] and u0 < _au[_au.size() - 1]:
		for i in range(_alt_i(u0), mini(_alt_i(u1) + 2, _au.size())):
			hi = maxf(hi, _av[i] + _ahw[i])
	if u0 < _au[0] or u1 > _au[_au.size() - 1]:
		hi = maxf(hi, _main_edge(u0, u1, 1.0).y)
	return hi


# how far north the market may build at u: the zone's edge, or the Riverside Sweep's inside
func _north_limit(u: float) -> float:
	var c := _uv(_sweep)
	var du := absf(u - c.x)
	if du >= SWEEP_KEEP:
		return _v_north
	return minf(_v_north, c.y - sqrt(SWEEP_KEEP * SWEEP_KEEP - du * du))


# u at which the north row begins: clear of the inside of the Riverside Sweep
func _north_row_from() -> float:
	return maxf(_uv(_sweep).x + SWEEP_KEEP + 1.0, _u_east)


# Room on the island beside Market Street at main-lap s: metres from the street's north
# edge to the skyway's side of the island (its verge at street level, the wall of its
# houses where it runs over them). 0 where there is no island.
func _island_room(s: float) -> float:
	if s < _fork.gore_main or s > _fork.join_main:
		return 0.0
	var i := clampi(_ms.bsearch(s), 0, _ms.size() - 1)
	var j := _alt_i(_mu[i])
	var far := _av[j] - (_ahw[j] + VERGE if _ay[j] < CLEAR_UNDER else SKY_W + 0.3)
	# the two roads are up to 22 degrees apart there: measured square to the street it is less
	return maxf((far - (_mv[i] + _mhw[i])) * 0.92, 0.0)


func _buf(buf_name: String) -> ToonBuf:
	if not _bufs.has(buf_name):
		_bufs[buf_name] = ToonBuf.new()
	return _bufs[buf_name]


func _batch(batch_name: String) -> Batch:
	if not _batches.has(batch_name):
		_batches[batch_name] = Batch.new()
	return _batches[batch_name]


# the street furniture is two meshes, east and west of the middle of the street
func _street_buf(u: float) -> ToonBuf:
	return _buf("StreetEast" if u < (_u_lip + _u_land) * 0.5 else "StreetWest")


# the next text from a list of them (each sign takes another)
func _next_word(list: Array[String]) -> String:
	_word += 1
	return list[(_word * 7 + 3) % list.size()]


# ---------------------------------------------------------------------------
# building blocks
# ---------------------------------------------------------------------------

# The four walls and the flat roof of a house over the rectangle u0..u1, v0..v1, from y0
# to y1. Each wall is one rectangle: the windows material lays its windows out on it.
func _block(buf: ToonBuf, u0: float, u1: float, v0: float, v1: float, y0: float, y1: float, wall: Color, roof: Color) -> void:
	var ring: Array[Vector3] = [_pt(u0, v0), _pt(u1, v0), _pt(u1, v1), _pt(u0, v1)]
	var lo := Vector3(0.0, y0, 0.0)
	var hi := Vector3(0.0, y1, 0.0)
	buf.set_color(wall)
	for k in 4:
		var p := ring[k]
		var q := ring[(k + 1) % 4]
		buf.quad(p + lo, q + lo, q + hi, p + hi, _L, _L, _L, _L)
	buf.set_color(roof)
	buf.quad(ring[0] + hi, ring[1] + hi, ring[2] + hi, ring[3] + hi, _L, _L, _L, _L)


# emission level that suits a glowing stroke of this thickness (thin tubes need more)
static func _stroke_level(thickness: float) -> int:
	return 7 if thickness < 0.05 else (6 if thickness < 0.14 else 5)


# Glowing lettering in the XY plane of xf, centred on its origin (baseline height/2 below).
func _neon(buf: ToonBuf, text: String, xf: Transform3D, height: float, color: Color, tracking: float = 0.0) -> void:
	buf.set_glow(color, _stroke_level(height * ToonBuf.default_weight(text)))
	buf.text(text, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -height * 0.5, 0.0)), height, -1.0, StrokeFont.ALIGN_CENTER, tracking)


# A sign board in the XY plane of xf, centred on its origin, facing +Z: w by h, written
# on its face in scheme `tone` (SCHEMES). upright: the characters stacked, otherwise one
# line. back: also written on the other face.
func _sign(buf: ToonBuf, xf: Transform3D, w: float, h: float, text: String, tone: int, upright: bool = false, back: bool = false) -> void:
	var scheme: Array = SCHEMES[posmod(tone, SCHEMES.size())]
	var lit: bool = scheme[0]
	var depth := 0.16
	if lit:
		buf.set_glow(scheme[1], 3 if scheme[1] == Pal.LANTERN_RED else 2)
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5)), Vector3(w, h, depth), _L)
	else:
		buf.set_color(scheme[1])
		buf.box(xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5)), Vector3(w, h, depth), _L)
		buf.set_glow(scheme[2], 5)
		MarketProps.panel(buf, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.03)), w + 0.2, h + 0.2, 0.0)
	var faces: Array[Transform3D] = [xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.035))]
	if back:
		faces.append(xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -depth - 0.035)))
	for face in faces:
		if upright:
			var n := text.length()
			var pitch := h * 0.94 / n
			var size := minf(w * 0.76, pitch * 0.86)
			for k in n:
				_write(buf, text.substr(k, 1), face * Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.47 - pitch * (k + 0.5), 0.0)), size, scheme)
		else:
			var size := minf(h * 0.62, w * 0.88 / maxf(StrokeFont.measure(text, 1.0), 0.1))
			_write(buf, text, face, size, scheme)


# the lettering of a sign in its scheme: dark strokes on a lit box, glowing ones otherwise
func _write(buf: ToonBuf, text: String, xf: Transform3D, size: float, scheme: Array) -> void:
	var weight := ToonBuf.default_weight(text) * (1.25 if scheme[0] else 1.0)
	if scheme[0] and scheme[3] != Pal.PAPER_GLOW:
		buf.set_color(scheme[3])
	else:
		buf.set_glow(scheme[3], 4 if scheme[0] else _stroke_level(size * weight))
	buf.text(text, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -size * 0.5, 0.0)), size, size * weight)


# A sagging cable from a to b as a thin upright ribbon; returns the points along it
# (count + 1 of them, ends included).
func _cable(buf: ToonBuf, a: Vector3, b: Vector3, sag: float, count: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for k in count + 1:
		var w := float(k) / count
		pts.append(a.lerp(b, w) - Vector3(0.0, sag * 4.0 * w * (1.0 - w), 0.0))
	buf.set_color(Pal.RUBBER)
	var thick := Vector3(0.0, 0.05, 0.0)
	for k in count:
		buf.quad(pts[k], pts[k + 1], pts[k + 1] + thick, pts[k] + thick)
	return pts


# A string of lanterns (or bulbs) from a to b: the cable and what hangs from it, `every`
# metres apart, none within `clear` of either end.
func _string(buf: ToonBuf, a: Vector3, b: Vector3, sag: float, lanterns: bool, every: float, clear: float = 1.2, size: float = 1.0) -> void:
	var length := a.distance_to(b)
	var pts := _cable(buf, a, b, sag, 8)
	var n := maxi(int((length - 2.0 * clear) / every) + 1, 1)
	var batch := _batch("Lanterns" if lanterns else "Bulbs")
	for k in n:
		var w := 0.5 if n == 1 else (clear + (length - 2.0 * clear) * k / (n - 1)) / length
		var at := float(pts.size() - 1) * w
		var i := mini(int(at), pts.size() - 2)
		var p := pts[i].lerp(pts[i + 1], at - i)
		var turn := batch.xforms.size()
		var tint: Color = LANTERNS[turn % LANTERNS.size()] if lanterns else BULBS[turn % BULBS.size()]
		batch.add(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), p), tint, _rng.randf())


# ---------------------------------------------------------------------------
# the ground: pavement beside both roads, under the skyway and out to the houses
# ---------------------------------------------------------------------------

func _ground() -> void:
	var buf := _buf("Ground")
	var n := _ms.size()
	var i := 0
	var have := false
	# of the row before: the street's south kerb, the far south, its north kerb, the island's
	# far side, where the pavement north of the skyway begins, the far north
	var p_south := Vector3.ZERO
	var p_far_south := Vector3.ZERO
	var p_north := Vector3.ZERO
	var p_island := Vector3.ZERO
	var p_has_island := false
	var p_beyond := Vector3.ZERO
	var p_far_north := Vector3.ZERO
	while i < n:
		var s := _ms[i]
		var u := _mu[i]
		var hw := _mhw[i]
		var south := _flat(_main.to_world(s, -(hw + 3.0), 0.0))
		# south of the street the pavement ends a little behind the shophouses (they step
		# with the road, so their backs are not one line)
		var far_south := _pt(_uv(south).x, maxf(_v_south, _mv[i] - hw - FRONT_CLEAR - ROW_DEPTH - 8.0))
		var north := _flat(_main.to_world(s, hw + 3.0, 0.0))
		var beyond := north
		var island := Vector3.ZERO
		var has_island := false
		if s > _fork.split_s and s < _fork.merge_main and u > _au[0] and u < _au[_au.size() - 1]:
			var j := _alt_i(u)
			if _ay[j] < 1.2:
				var far := _flat(_alt.to_world(_as[j], -(_ahw[j] + 3.0), 0.0))
				beyond = _flat(_alt.to_world(_as[j], _ahw[j] + 3.0, 0.0))
				if _uv(far).y > _uv(north).y + 0.3:
					island = far
					has_island = true
			else:
				# under the skyway the pavement runs on: the two strips meet under its middle
				island = _pt(_au[j], _av[j])
				has_island = true
				beyond = island
		# north of the road the pavement runs to the houses; where there are none (east of
		# the north row) it is a strip for the scooters and no more
		var reach := _north_limit(_uv(beyond).x)
		if _uv(beyond).x < _north_row_from():
			reach = minf(reach, _uv(beyond).y + 9.0)
		var far_north := _pt(_uv(beyond).x, reach)
		if have:
			_slab(buf, p_south, south, far_south, p_far_south, Pal.ASPHALT_LIGHT)
			if p_has_island and has_island:
				_slab(buf, p_north, north, island, p_island, Pal.ASPHALT_LIGHT)
				_kerb(buf, p_island, island)
			if _uv(far_north).y > _uv(beyond).y + 0.5 and _uv(p_far_north).y > _uv(p_beyond).y + 0.5:
				_slab(buf, p_beyond, beyond, far_north, p_far_north, Pal.ASPHALT)
		have = true
		p_south = south
		p_far_south = far_south
		p_north = north
		p_island = island
		p_has_island = has_island
		p_beyond = beyond
		p_far_north = far_north
		# short steps where the road bends or the skyway leaves the ground, long ones on the straights
		var forked := s > _fork.split_s and s < _fork.merge_main
		var step := 6 if (forked or absf(_main.curv_yaw_at(s)) > 0.003) else 12
		if i < n - 1 and i + step >= n:
			step = n - 1 - i
		i += maxi(step, 1)


static func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


# A slab of pavement a, b, c, d at street level; a-b is its side along a road, where it
# steps down to the ground.
func _slab(buf: ToonBuf, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tone: Color) -> void:
	buf.set_color(tone)
	buf.quad(a, b, c, d, 0.0, _L + _D, 0.0, _L + _D)
	_kerb(buf, a, b)


func _kerb(buf: ToonBuf, a: Vector3, b: Vector3) -> void:
	buf.set_color(Pal.CONCRETE)
	var drop := Vector3(0.0, -TaipeiSky.GROUND_Y, 0.0)
	buf.quad(a, b, b - drop, a - drop, _L, 0.0, 0.0, 0.0)


# ---------------------------------------------------------------------------
# the arch
# ---------------------------------------------------------------------------

func _arch() -> void:
	var buf := _buf("Arch")
	var s := float(_f["market_arch"])
	# X to the right of the road, Z back along it: towards the karts that come
	var at := TaipeiKit.standing(_main, s, 0.0, 0.0)
	var hw := _main.half_width_at(s)
	var col := hw + 3.6
	var span := col * 2.0 + 2.4
	for side: float in [-1.0, 1.0]:
		buf.set_color(Pal.STONE)
		buf.box(at * _t(side * col, 0.6, 0.0), Vector3(2.3, 1.2, 2.3), _L)
		buf.set_color(Pal.VERMILION)
		buf.box(at * _t(side * col, 7.3, 0.0), Vector3(1.5, 12.2, 1.5), _L)
		buf.set_color(Pal.GOLD)
		buf.box(at * _t(side * col, 1.4, 0.0), Vector3(1.8, 0.4, 1.8), _L)
		buf.box(at * _t(side * col, 13.6, 0.0), Vector3(2.0, 0.5, 2.0), _L)
		_arch_tops.append(at * Vector3(side * col, 13.9, -0.6))
		_sign(buf, at * _t(side * col, 5.3, 0.76), 1.25, 5.6, WORDS_ARCH[4] if side < 0.0 else WORDS_ARCH[5], 2, true)
		# a big lantern on a bracket outside each column
		buf.set_color(Pal.DEEP_RED)
		buf.box(at * _t(side * (col + 1.5), 11.2, 0.0), Vector3(1.8, 0.24, 0.24), _L)
		_batch("Lanterns").add(at * Transform3D(Basis.from_scale(Vector3.ONE * 2.4), Vector3(side * (col + 2.0), 11.1, 0.0)),
				Pal.LANTERN_RED, _rng.randf())
	# the beam the lanterns hang from, the board, the crown
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _t(0.0, 9.3, 0.0), Vector3(span, 0.8, 1.3), _L)
	buf.set_color(Pal.NAVY)
	buf.box(at * _t(0.0, 12.4, 0.0), Vector3(span - 1.6, 5.4, 0.7), _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * _t(0.0, 15.3, 0.0), Vector3(span + 0.8, 0.4, 1.5), _L)
	buf.set_color(Pal.JADE_ROOF)
	buf.prism(at * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 15.5, 0.0)),
			PackedVector2Array([Vector2(-1.5, 0.0), Vector2(1.5, 0.0), Vector2(0.0, 1.1)]), span + 2.0, _L)
	var half := (span - 1.6) * 0.5
	for face: float in [1.0, -1.0]:
		var front := at * Transform3D(Basis(Vector3.UP, 0.0 if face > 0.0 else PI), Vector3.ZERO) * _t(0.0, 12.4, 0.37)
		# two frames of neon tube round the board
		for ring in 2:
			var inset := 0.25 + ring * 0.3
			buf.set_glow(Pal.NEON_MAGENTA if ring == 0 else Pal.NEON_CYAN, 6)
			var x := half - inset
			var y := 2.7 - inset
			var t := 0.07
			buf.box(front * _t(0.0, y, 0.0), Vector3(2.0 * x, t, t), 0.0)
			buf.box(front * _t(0.0, -y, 0.0), Vector3(2.0 * x, t, t), 0.0)
			buf.box(front * _t(x, 0.0, 0.0), Vector3(t, 2.0 * y, t), 0.0)
			buf.box(front * _t(-x, 0.0, 0.0), Vector3(t, 2.0 * y, t), 0.0)
		_neon(buf, WORDS_ARCH[0], front * _t(0.0, 0.6, 0.03), 2.75, Pal.LANTERN_ORANGE, 0.45)
		if face > 0.0:
			_neon(buf, WORDS_ARCH[1], front * _t(0.0, -1.5, 0.03), 0.78, Pal.NEON_CYAN, 0.04)
			for k in 2:
				_neon(buf, WORDS_ARCH[2].substr(k, 1), front * _t(-half + 2.3, 1.2 - k * 1.5, 0.03), 1.3, Pal.NEON_LIME)
				_neon(buf, WORDS_ARCH[3].substr(k, 1), front * _t(half - 2.3, 1.2 - k * 1.5, 0.03), 1.3, Pal.NEON_LIME)
	# bulbs along the board's edges, lanterns under the beam (their feet stay over the corridor)
	var bulbs := _batch("Bulbs")
	var count := int(span / 1.05)
	for k in count + 1:
		var x := -half + 2.0 * half * k / count
		for y: float in [15.28, 9.82]:
			bulbs.add(at * _t(x, y, 0.78), BULBS[k % 2], _rng.randf())
	var hang := 8.9
	var reach := hw + 1.2
	var hung := int(2.0 * reach / 2.2)
	for k in hung + 1:
		_batch("Lanterns").add(at * _t(-reach + 2.0 * reach * k / hung, hang, 0.0, 30.0 * k),
				Pal.LANTERN_RED if k % 2 == 0 else Pal.LANTERN_ORANGE, _rng.randf())
	_lucky_cat(buf, at * _t(0.0, 16.45, 0.0))


# The beckoning cat on the arch's crown: three metres of cream ball with ears, a red
# collar, a gold coin and one paw up.
func _lucky_cat(buf: ToonBuf, at: Transform3D) -> void:
	# (glowing paint, not a fill: the cat is as pale from its shaded side as from its lit one)
	buf.set_glow(Pal.PAPER, 2)
	buf.sphere(at * Transform3D(Basis.from_scale(Vector3(1.0, 1.08, 0.9)), Vector3(0.0, 1.05, 0.0)), 1.15, 4, 8)
	buf.sphere(at * _t(0.0, 2.62, 0.05), 0.92, 4, 8)
	for side: float in [-1.0, 1.0]:
		buf.set_glow(Pal.PAPER, 2)
		buf.cone(at * Transform3D(Basis(Vector3(0, 0, 1), -side * 0.35), Vector3(side * 0.56, 3.42, 0.0)), 0.34, 0.6, 4)
		buf.set_color(Pal.VERMILION)
		buf.cone(at * Transform3D(Basis(Vector3(0, 0, 1), -side * 0.35), Vector3(side * 0.56, 3.38, 0.12)), 0.2, 0.42, 4)
	# the raised paw, and the one that holds the coin
	buf.set_glow(Pal.PAPER, 2)
	buf.cylinder(at * Transform3D(Basis(Vector3(0, 0, 1), -0.25), Vector3(-1.05, 2.3, 0.2)), 0.26, 1.5, 6)
	buf.sphere(at * _t(-1.24, 3.15, 0.25), 0.36, 3, 6)
	buf.sphere(at * _t(0.78, 1.25, 0.72), 0.34, 3, 6)
	buf.set_color(Pal.VERMILION)
	buf.cylinder(at * _t(0.0, 1.98, 0.03), 0.74, 0.2, 8)
	buf.set_glow(Pal.GOLD_GLOW, 4)
	buf.sphere(at * _t(0.0, 1.82, 0.78), 0.2, 3, 6)
	buf.set_color(Pal.GOLD)
	buf.cylinder(at * Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(0.8, 1.2, 1.0)), Vector3(0.1, 1.0, 1.02)), 0.5, 0.1, 8)
	# the face: two closed eyes, a nose, whiskers
	buf.set_color(LevelMat.INK)
	var face := at * _t(0.0, 2.62, 1.0)
	buf.strokes([
		PackedVector2Array([Vector2(-0.52, 0.16), Vector2(-0.36, 0.3), Vector2(-0.32, 0.24), Vector2(-0.5, 0.08)]),
		PackedVector2Array([Vector2(-0.36, 0.3), Vector2(-0.2, 0.16), Vector2(-0.22, 0.08), Vector2(-0.4, 0.24)]),
		PackedVector2Array([Vector2(0.52, 0.16), Vector2(0.36, 0.3), Vector2(0.32, 0.24), Vector2(0.5, 0.08)]),
		PackedVector2Array([Vector2(0.36, 0.3), Vector2(0.2, 0.16), Vector2(0.22, 0.08), Vector2(0.4, 0.24)]),
		PackedVector2Array([Vector2(-0.08, -0.02), Vector2(0.08, -0.02), Vector2(0.0, -0.14), Vector2(0.0, -0.14)]),
		PackedVector2Array([Vector2(-0.22, -0.2), Vector2(-0.62, -0.14), Vector2(-0.62, -0.2), Vector2(-0.22, -0.26)]),
		PackedVector2Array([Vector2(0.22, -0.2), Vector2(0.62, -0.14), Vector2(0.62, -0.2), Vector2(0.22, -0.26)]),
	], face)


# ---------------------------------------------------------------------------
# the south row: old shophouses behind the stalls of Market Street
# ---------------------------------------------------------------------------

func _south_row() -> void:
	var win := _buf("SouthRow")
	var trim := _buf("SouthTrim")
	var widths: Array[float] = [13.0, 16.0, 11.0, 15.0, 12.0, 17.0, 14.0]
	var storeys: Array[int] = [3, 4, 3, 3, 5, 3, 4, 3, 4]
	var u := _u_east
	var k := 0
	while u < _u_west - 6.0:
		var w := minf(widths[k % widths.size()], _u_west - u)
		if _u_west - (u + w) < 7.0:
			w = _u_west - u
		var u1 := u + w
		var front := _main_edge(u, u1, -1.0).x - FRONT_CLEAR
		var back := maxf(front - ROW_DEPTH, _v_south)
		var top := FLOOR * storeys[k % storeys.size()] + 0.5
		var wall: Color = WALLS[(k * 3 + 1) % WALLS.size()]
		_block(win, u, u1, back, front, ARCADE_H, top, wall, Pal.CONCRETE)
		# the ground floor stands back under the upper floors: the arcade
		_block(trim, u + 0.2, u1 - 0.2, back, front - ARCADE_D, 0.0, ARCADE_H, Pal.WOOD_DARK, Pal.WOOD_DARK)
		trim.set_color(Pal.SLATE)
		trim.quad(_pt(u, front - ARCADE_D, ARCADE_H), _pt(u1, front - ARCADE_D, ARCADE_H), _pt(u1, front, ARCADE_H), _pt(u, front, ARCADE_H))
		var bays := maxi(int(round(w / 4.4)), 2)
		var bay := w / bays
		for c in bays + 1:
			trim.set_color(Pal.STONE)
			var cu := clampf(u + c * bay, u + 0.3, u1 - 0.3)
			trim.cylinder(_row(cu, front - 0.3, ARCADE_H * 0.5) * _t(0.0, 0.0, 0.0, 45.0), 0.36, ARCADE_H, 4, _L, false)
		for c in bays:
			var mid := u + (c + 0.5) * bay
			# a lit shop, or its shutter down
			if (k * 5 + c * 3) % 4 == 0:
				trim.set_color(Pal.STEEL)
			else:
				trim.set_glow(Pal.WINDOW_WARM if (k + c) % 3 != 0 else Pal.WINDOW_COOL, 2)
			MarketProps.panel(trim, _row(mid, front - ARCADE_D + 0.04, 1.3), bay - 1.6, 2.1, _L)
			# the shop's board over the arcade
			if (k + c) % 2 == 0:
				_sign(trim, _row(mid, front + 0.17, ARCADE_H + 0.36), bay - 1.2, 0.62, _next_word(WORDS_SHOP), 1 + 3 * ((k + c) % 3))
		# boards that stick out over the street, written towards the karts that come
		var boards := 2 if w >= 14.5 else 1
		for c in boards:
			var bu := u + w * (0.28 + 0.5 * c)
			var height := minf(top - ARCADE_H - 1.6, 5.2)
			_sign(trim, _facing(_pt(bu - 0.09, front + 0.9, ARCADE_H + 0.9 + height * 0.5), -_west), 1.15, height,
					_next_word(WORDS_UP), k * 2 + c, true)
		# the roof: a tank, a sign in big letters on the taller houses
		if k % 4 == 1:
			MarketProps.water_tank(trim, _row(u + w * 0.3, front - 5.0, top), 1.0)
		if k % 4 == 2:
			_roof_sign(trim, _row(u + w * 0.5, front - 0.6, top), minf(w - 2.0, 11.0), _next_word(WORDS_BIG), k)
		if k % 2 == 0:
			_batch("AcUnits").add(_row(u + 2.2, front + 0.22, ARCADE_H + 1.2 + FLOOR * (k % 3 % 2)))
		u = u1
		k += 1


# Big neon letters on a frame at the edge of a roof, facing +Z of xf (its origin is the
# middle of the roof's edge).
func _roof_sign(buf: ToonBuf, xf: Transform3D, w: float, text: String, tone: int) -> void:
	var size := minf(2.2, w * 0.9 / maxf(StrokeFont.measure(text, 1.0), 0.1))
	w = StrokeFont.measure(text, size) + 0.8
	# an open frame: two posts and two rails, the letters between them (from behind they
	# read backwards, as such signs do)
	buf.set_color(Pal.STEEL)
	for side: float in [-1.0, 1.0]:
		buf.cylinder(xf * _t(side * w * 0.5, (size + 1.3) * 0.5, -0.2), 0.07, size + 1.3, 4, _L, false)
	for y: float in [0.55, 0.85 + size]:
		MarketProps.panel(buf, xf * _t(0.0, y, -0.2), w, 0.09, 0.0)
	var glows: Array[Color] = [Pal.NEON_MAGENTA, Pal.NEON_CYAN, Pal.LANTERN_ORANGE, Pal.NEON_LIME, Pal.GOLD_GLOW]
	_neon(buf, text, xf * _t(0.0, 0.7 + size * 0.5, -0.2), size, glows[posmod(tone, glows.size())])


# ---------------------------------------------------------------------------
# the skyway's houses
# ---------------------------------------------------------------------------

func _skyway() -> void:
	var u_up := _alt_u(float(_af["ramp_up_in"]))
	var u_down := _alt_u(float(_af["ramp_down_out"]))
	_stilts(u_up, _u_bld0, 1.0)
	_bays(_u_bld0, _u_roof, 7.0, SKY_W, 0)
	_bays(_u_roof, _u_lip, 10.8, SKY_WIDE, 2)
	_bays(_u_land, _u_open0, 8.6, SKY_WIDE, 4)
	_bays(_u_open0, _u_open1, 12.5, SKY_W, 1)
	_bays(_u_open1, _u_bld1, 7.0, SKY_W, 5)
	_stilts(_u_bld1, u_down, -1.0)
	_parapets()
	_roof_clutter()
	_sign_walls()
	_skyway_gate()


# The skyway's own gateway where the ramp reaches the roofs: a mast either side of the
# road, a beam across with the skyway's name on it, lanterns under the beam. Seen from
# the ramp against the sky, and from the split as the mark of the other branch.
func _skyway_gate() -> void:
	var buf := _buf("SkywayTrim")
	var u := _u_roof + 1.5
	var low := _road_y(u) + TaipeiKit.CORRIDOR_TOP + 1.4      # underside of the beam: the lanterns' feet stay over the corridor
	var reach := _alt.half_width_at(float(_af["roof_in"])) + 2.9
	buf.set_color(Pal.VERMILION)
	for side: float in [-1.0, 1.0]:
		buf.box(_row(u, _vc + side * reach, (low + 3.2) * 0.5), Vector3(0.6, low + 3.2, 0.6), _L)
	buf.set_color(Pal.GOLD)
	for side: float in [-1.0, 1.0]:
		buf.box(_row(u, _vc + side * reach, low + 3.35), Vector3(0.9, 0.3, 0.9), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(_row(u, _vc, low + 0.3), Vector3(0.7, 0.6, 2.0 * reach + 1.4), _L)
	_sign(buf, _facing(_pt(u - 0.4, _vc, low + 1.85), -_west), 2.0 * reach - 2.4, 2.3, WORDS_ARCH[6], 3)
	var lanterns := _batch("Lanterns")
	var hung := 7
	for k in hung:
		var v := _vc + (reach - 3.0) * (2.0 * k / (hung - 1) - 1.0)
		lanterns.add(Transform3D(Basis(Vector3.UP, 0.7 * k), _pt(u, v, low)), Pal.LANTERN_RED if k % 2 == 0 else Pal.PAPER_GLOW, _rng.randf())


# Houses under the skyway from u0 to u1, about `bay` wide each: every house is a box as
# high as the lowest point of the road bed over it, from SKY_W south of the centre line to
# x_north north of it; where the road climbs or falls the bed is a slab on top of them.
func _bays(u0: float, u1: float, bay: float, x_north: float, tone: int) -> void:
	var win := _buf("SkywayBlocks")
	var trim := _buf("SkywayTrim")
	var n := maxi(int(round((u1 - u0) / bay)), 1)
	var bed_n := minf(x_north, BED_N)
	var roofs := PackedFloat32Array()
	var sloped := false
	for k in n:
		var a := u0 + (u1 - u0) * k / n
		var b := u0 + (u1 - u0) * (k + 1) / n
		var lo := INF
		var hi := -INF
		var u := a
		while u < b + 0.01:
			var y := _road_y(u) - BED
			lo = minf(lo, y)
			hi = maxf(hi, y)
			u += 0.5
		roofs.append(lo)
		_block(win, a, b, _vc - SKY_W, _vc + x_north, 0.0, lo, WALLS[(tone + k * 3) % WALLS.size()], Pal.CONCRETE)
		if hi - lo < 0.04:
			continue
		sloped = true
		# the road bed: its top follows the road, its sides close it down to the roof
		var steps := maxi(int(ceil((b - a) / 2.2)), 1)
		for i in steps:
			var p := a + (b - a) * i / steps
			var q := a + (b - a) * (i + 1) / steps
			var yp := _road_y(p) - BED
			var yq := _road_y(q) - BED
			trim.set_color(Pal.CONCRETE)
			trim.quad(_pt(p, _vc - SKY_W, yp), _pt(q, _vc - SKY_W, yq), _pt(q, _vc + bed_n, yq), _pt(p, _vc + bed_n, yp),
					_L, 0.0, _L, 0.0)
			trim.set_color(Pal.STONE)
			for v: float in [_vc - SKY_W, _vc + bed_n]:
				trim.quad(_pt(p, v, lo), _pt(q, v, lo), _pt(q, v, yq), _pt(p, v, yp), _L, 0.0, _L, 0.0)
	if not sloped:
		return
	# the bed's ends, and the step in it wherever one roof is higher than the next
	for k in n + 1:
		var end := u0 + (u1 - u0) * k / n
		var y := _road_y(end) - BED
		var base := maxf(roofs[maxi(k - 1, 0)], roofs[mini(k, n - 1)])
		if y - base > 0.04:
			trim.set_color(Pal.STONE)
			trim.quad(_pt(end, _vc - SKY_W, base), _pt(end, _vc + bed_n, base), _pt(end, _vc + bed_n, y), _pt(end, _vc - SKY_W, y),
					_L, _L, _L, _L)


# Where a ramp is too low for a house: concrete bents under the road, one every five
# metres from the first place the road is a metre up.
func _stilts(u0: float, u1: float, way: float) -> void:
	var trim := _buf("SkywayTrim")
	var u := u1 - 2.0 if way > 0.0 else u0 + 2.0
	while u > u0 and u < u1:
		var top := _road_y(u) - BED - 0.1
		if top < 0.7:
			break
		trim.set_color(Pal.CONCRETE)
		for side: float in [-1.0, 1.0]:
			trim.box(_row(u, _vc + side * 6.6, top * 0.5), Vector3(0.7, top, 0.7), _L)
		trim.set_color(Pal.STONE)
		trim.box(_row(u, _vc, top - 0.25), Vector3(0.9, 0.5, 14.6), _L)
		u -= way * 5.0


# The open roof: a low wall along both edges of the house, outside the corridor, with a
# line of light along its top. Beyond it the drop to the island and to the yard.
func _parapets() -> void:
	var trim := _buf("SkywayTrim")
	var u0 := _u_open0 + 1.0
	var u1 := _u_open1 - 0.3
	var roof := _road_y((u0 + u1) * 0.5) - BED
	var top := roof + BED + 0.36
	for side: float in [-1.0, 1.0]:
		var v0 := _vc + side * (SKY_W - 0.36)
		var v1 := _vc + side * SKY_W
		_block(trim, u0, u1, minf(v0, v1), maxf(v0, v1), roof, top, Pal.STONE, Pal.KERB_WHITE)
		trim.set_glow(Pal.LANTERN_ORANGE, 6)
		trim.box(_row((u0 + u1) * 0.5, (v0 + v1) * 0.5, top + 0.05), Vector3(u1 - u0, 0.08, 0.08), 0.0)


# What stands on the wide roofs north of the road: tanks, stair houses, pigeon lofts,
# washing, antennas and billboards turned towards the karts that come.
func _roof_clutter() -> void:
	var trim := _buf("SkywayTrim")
	var runs: Array = [[_u_roof, _u_lip, 10.8], [_u_land, _u_open0, 8.6]]
	var item := 0
	for run: Array in runs:
		var u0: float = run[0]
		var u1: float = run[1]
		var n := maxi(int(round((u1 - u0) / float(run[2]))), 1)
		for k in n:
			var a := u0 + (u1 - u0) * k / n
			var b := u0 + (u1 - u0) * (k + 1) / n
			var roof := INF
			var u := a
			while u < b + 0.01:
				roof = minf(roof, _road_y(u) - BED)
				u += 0.5
			var mid := (a + b) * 0.5
			var v := _vc + (BED_N + SKY_WIDE) * 0.5 + 0.3
			match item % 4:
				0:
					MarketProps.water_tank(trim, _row(mid - 1.2, v + 0.3, roof), 1.05)
					_batch("AcUnits").add(_row(mid + 2.3, v - 1.6, roof, false))
					_batch("AcUnits").add(_row(mid + 2.3, v - 0.2, roof, false))
				1:
					_billboard(trim, _pt(mid, v + 0.4, roof), 5.6, 2.8, WORDS_BIG[0] if item == 1 else _next_word(WORDS_BIG), item)
				2:
					_stair_house(trim, _row(mid - 0.8, v + 0.5, roof, false))
					_antenna(trim, _pt(mid + 2.6, v + 1.4, roof))
				3:
					_pigeon_loft(trim, _row(mid - 1.3, v + 0.9, roof, false))
					_washing(trim, _pt(mid + 0.6, v - 1.5, roof), _pt(mid + 3.6, v + 1.2, roof))
			item += 1


# A billboard on two posts standing at `foot`, turned towards the karts coming up the skyway.
func _billboard(buf: ToonBuf, foot: Vector3, w: float, h: float, text: String, tone: int) -> void:
	var xf := _facing(foot, (-_west - _north * 0.55).normalized())
	buf.set_color(Pal.STEEL)
	for side: float in [-1.0, 1.0]:
		buf.box(xf * _t(side * w * 0.36, (h + 1.5) * 0.5, -0.2), Vector3(0.16, h + 1.5, 0.16), _L)
	_sign(buf, xf * _t(0.0, 1.5 + h * 0.5, 0.0), w, h, text, tone * 3)


# The head of a staircase on a roof: a hut with a slab on top and a lit door in its front.
func _stair_house(buf: ToonBuf, xf: Transform3D) -> void:
	buf.set_color(Pal.STONE)
	buf.box(xf * _t(0.0, 1.35, 0.0), Vector3(2.8, 2.7, 2.6), _L)
	buf.set_color(Pal.CONCRETE)
	buf.box(xf * _t(0.0, 2.8, 0.15), Vector3(3.2, 0.2, 3.1), _L)
	buf.set_glow(Pal.WINDOW_WARM, 2)
	MarketProps.panel(buf, xf * _t(0.4, 1.0, 1.32), 0.9, 1.9, _L)


# A pigeon loft: a blue box on legs with a red roof, its front open and dark.
func _pigeon_loft(buf: ToonBuf, xf: Transform3D) -> void:
	buf.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			buf.cylinder(xf * _t(sx * 1.0, 0.6, sz * 0.55), 0.05, 1.2, 3, _L, false)
	buf.set_color(Pal.AWNING_BLUE)
	buf.box(xf * _t(0.0, 1.9, 0.0), Vector3(2.4, 1.4, 1.4), _L)
	buf.set_color(Pal.RUBBER)
	MarketProps.panel(buf, xf * _t(0.0, 1.9, 0.71), 2.0, 0.9, _L)
	buf.set_color(Pal.DEEP_RED)
	buf.prism(xf * _t(0.0, 2.6, 0.0), PackedVector2Array([Vector2(-1.4, 0.0), Vector2(1.4, 0.0), Vector2(0.0, 0.6)]), 1.7, _L)


# An old television antenna: a mast and four bars that get shorter upward.
func _antenna(buf: ToonBuf, foot: Vector3) -> void:
	buf.set_color(Pal.STEEL)
	buf.cylinder(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 2.2, 0.0)), 0.04, 4.4, 3, _L, false)
	for k in 4:
		var y := 2.6 + k * 0.5
		var half := 0.9 - k * 0.16
		buf.quad(foot + Vector3(-half, y, 0.0), foot + Vector3(half, y, 0.0), foot + Vector3(half, y + 0.05, 0.0),
				foot + Vector3(-half, y + 0.05, 0.0))


# A clothes line between two posts with the washing on it.
func _washing(buf: ToonBuf, a: Vector3, b: Vector3) -> void:
	buf.set_color(Pal.STEEL)
	for p: Vector3 in [a, b]:
		buf.cylinder(Transform3D(Basis.IDENTITY, p + Vector3(0.0, 1.1, 0.0)), 0.04, 2.2, 3, _L, false)
	var up := Vector3(0.0, 2.1, 0.0)
	var line := _cable(buf, a + up, b + up, 0.12, 5)
	var cloth: Array[Color] = [Pal.PAPER, Pal.AWNING_RED, Pal.TRUCK_MINT, Pal.BLOSSOM]
	for k in 4:
		buf.set_color(cloth[k])
		var p := line[k].lerp(line[k + 1], 0.1)
		var q := line[k].lerp(line[k + 1], 0.9)
		var drop := Vector3(0.0, 0.7 + 0.25 * (k % 2), 0.0)
		buf.quad(p, q, q - drop, p - drop, _E, _E, _E, _E)


# The skyway houses' backs towards Market Street: sign boards flat on the wall above the
# stalls, boards that stick out, air conditioners.
func _sign_walls() -> void:
	var trim := _buf("SkywayTrim")
	var v := _vc - SKY_W
	var u := _u_bld0 + 3.0
	var k := 0
	while u < _u_bld1 - 4.0:
		if u > _u_lip - 3.5 and u < _u_land + 3.5:
			u = _u_land + 3.5
			continue
		var top := minf(_road_y(u - 2.6), _road_y(u + 2.6)) - BED
		if top > 5.4:
			if k % 3 == 2 and top > 7.4:
				var height := minf(top - 3.6, 4.6)
				trim.set_color(Pal.STEEL)
				trim.box(_row(u, v - 0.5, 3.5 + height, false), Vector3(0.08, 0.08, 1.0), _L)
				_sign(trim, _facing(_pt(u - 0.09, v - 0.85, 3.4 + height * 0.5), -_west), 1.2, height, _next_word(WORDS_UP), k, true)
			else:
				_sign(trim, _row(u, v - 0.18, 4.5, false), 4.6, 1.7, _next_word(WORDS_FLAT), k * 3 + 1)
			if k % 2 == 0:
				_batch("AcUnits").add(_row(u + 3.4, v - 0.22, 3.4, false))
		u += 8.6
		k += 1


# ---------------------------------------------------------------------------
# the north row: taller blocks behind the skyway
# ---------------------------------------------------------------------------

func _north_row() -> void:
	var win := _buf("NorthRow")
	var trim := _buf("NorthTrim")
	var widths: Array[float] = [18.0, 14.0, 21.0, 16.0, 13.0, 19.0]
	var storeys: Array[int] = [5, 4, 6, 5, 7, 4, 6]
	var u := _north_row_from()
	var k := 0
	while u < _u_west - 6.0:
		var w := minf(widths[k % widths.size()], _u_west - u)
		if _u_west - (u + w) < 9.0:
			w = _u_west - u
		var u1 := u + w
		# the cross street under the gap cuts the row
		if u < _u_lip and u1 > _u_lip - 4.0:
			u1 = _u_lip
			if u1 - u < 6.0:
				u = _u_land
				continue
		elif u >= _u_lip and u < _u_land:
			u = _u_land
			continue
		w = u1 - u
		var front := maxf(_vc + NORTH_ROW, _north_edge(u, u1) + FRONT_CLEAR)
		if u1 > _u_open0 - 1.0 and u < _u_open1 + 1.0:
			front += YARD
		var back := _v_north
		if back - front < 6.0:
			u = u1
			continue
		var top := FLOOR * storeys[k % storeys.size()] + 0.6
		_block(win, u, u1, front, back, 0.0, top, WALLS[(k * 5 + 3) % WALLS.size()], Pal.CONCRETE)
		# what the house shows the skyway: a billboard on the wall, a sign on the roof, a tank
		if k % 2 == 0 and top > 14.0:
			_sign(trim, _row(u + w * 0.5, front - 0.2, top - 3.4, false), minf(w - 3.0, 9.0), 3.6, _next_word(WORDS_BIG), k * 3 + 2)
		elif k % 3 == 1:
			_roof_sign(trim, _row(u + w * 0.5, front + 0.6, top, false), minf(w - 2.0, 12.0), _next_word(WORDS_BIG), k + 1)
		if k % 2 == 1:
			MarketProps.water_tank(trim, _row(u + w * 0.7, front + 6.0, top), 1.2)
		_batch("AcUnits").add(_row(u + 2.6 + (k % 2) * (w - 5.2), front - 0.22, 4.6 + FLOOR * (k % 3), false))
		u = u1
		k += 1
	# the yard north of the open roof: bulbs strung over it, a truck and tables in it
	var wall := _vc + SKY_W
	var far := _vc + NORTH_ROW + YARD
	var deep := (wall + far) * 0.5
	for c in 4:
		var yu := lerpf(_u_open0 + 4.0, _u_open1 - 4.0, c / 3.0)
		_string(trim, _pt(yu, wall, 4.6), _pt(yu + 3.0, far, 5.4), 0.6, false, 1.3, 0.8, 1.5)
	_batch("Trucks").add(_facing(_pt(lerpf(_u_open0, _u_open1, 0.3), deep + 2.0), -_north), BODIES[5])
	_batch("Seats").add(_facing(_pt(lerpf(_u_open0, _u_open1, 0.3) + 4.5, deep), -_north), AWNINGS[0])
	_batch("StallsA").add(_facing(_pt(lerpf(_u_open0, _u_open1, 0.62), deep + 2.5), -_north), AWNINGS[2])
	_batch("Crates").add(_facing(_pt(lerpf(_u_open0, _u_open1, 0.8), wall + 1.2), _north), AWNINGS[1])


# ---------------------------------------------------------------------------
# the alley under the gap
# ---------------------------------------------------------------------------

func _alley() -> void:
	var buf := _buf("Alley")
	var mid := (_u_lip + _u_land) * 0.5
	var south := _main_edge(_u_lip, _u_land, 1.0).y + VERGE + 0.4
	# paint: a broken centre line, a crossing where the alley meets Market Street
	buf.set_glow(Pal.ROAD_PAINT, 1)
	var v := south + 5.0
	while v < _v_north - 4.0:
		buf.quad(_pt(mid - 0.1, v, 0.03), _pt(mid + 0.1, v, 0.03), _pt(mid + 0.1, v + 2.4, 0.03), _pt(mid - 0.1, v + 2.4, 0.03))
		v += 5.0
	for k in 7:
		var u := _u_lip + 1.4 + k * (_u_land - _u_lip - 2.8) / 6.0
		buf.quad(_pt(u - 0.35, south, 0.03), _pt(u + 0.35, south, 0.03), _pt(u + 0.35, south + 3.2, 0.03), _pt(u - 0.35, south + 3.2, 0.03))
	# lanterns strung from wall to wall, well under the road
	var hang := minf(_road_y(_u_lip), _road_y(_u_land)) - 4.6
	for row: float in [_vc - 6.4, _vc - 0.6, _vc + 5.6, _vc + 12.0]:
		_string(buf, _pt(_u_lip, row, hang), _pt(_u_land, row, hang), 0.5, true, 2.6, 1.6)
	_string(buf, _pt(_u_lip, _vc + NORTH_ROW + 5.0, hang), _pt(_u_land, _vc + NORTH_ROW + 5.0, hang), 0.5, false, 0.9, 0.8)
	# a food truck and a tea van parked in it, tables, crates
	_batch("Trucks").add(_facing(_pt(_u_lip + 2.2, _vc + 1.5), _west), BODIES[1])
	_batch("Vans").add(_facing(_pt(_u_land - 2.1, _vc + 10.5), -_west), BODIES[3])
	_batch("Seats").add(_facing(_pt(_u_lip + 5.4, _vc + 2.5), _west), AWNINGS[1])
	_batch("Seats").add(_facing(_pt(_u_land - 5.0, _vc + 8.5), -_west), AWNINGS[0])
	_batch("Crates").add(_facing(_pt(_u_land - 1.2, _vc - 4.0), -_west), AWNINGS[1])
	_batch("Crates").add(_facing(_pt(_u_lip + 1.1, _vc + 8.0), _west), AWNINGS[2])
	_batch("CartsA").add(_facing(_pt(_u_land - 2.0, _vc - 1.5), -_west), AWNINGS[2])
	# what the far wall says to a kart in the air
	_sign(buf, _facing(_pt(_u_land - 0.2, _vc, 4.3), -_west), 2.3, 7.0, WORDS_BIG[3], 2, true)
	_sign(buf, _facing(_pt(_u_lip + 0.2, _vc - 4.0, 5.0), _west), 1.6, 4.4, _next_word(WORDS_UP), 5, true)
	for k in 2:
		_batch("AcUnits").add(_facing(_pt(_u_lip + 0.22, _vc + 3.0 + k * 5.5, 3.6 + (k % 2) * 2.4), _west))
		_batch("AcUnits").add(_facing(_pt(_u_land - 0.22, _vc - 5.5 + k * 13.0, 3.2 + (k % 2) * 2.0), -_west))


# ---------------------------------------------------------------------------
# the island: the lantern tower, the sign pylons
# ---------------------------------------------------------------------------

func _island() -> void:
	var buf := _buf("Island")
	# the tower stands where the island is first wide enough for its foot
	var s := _fork.gore_main
	while s < float(_f["chicane_in"]) and _island_room(s) < VERGE + 3.4:
		s += 1.0
	s += 1.0
	var hw := _main.half_width_at(s)
	var free := _island_room(s) - VERGE
	_lantern_tower(buf, TaipeiKit.standing(_main, s, hw + VERGE + free * 0.5, 0.0), free * 0.5)
	_keep.append([1.0, s - 3.5, s + 3.5])
	# pylons: tall poles with boards stacked on them, at the back of the island
	var first := float(_f["chicane_in"]) - 8.0
	var last := float(_f["street_out"]) - 6.0
	var count := 5
	for k in count:
		var ps := first + (last - first) * k / (count - 1)
		var u := _mu[clampi(_ms.bsearch(ps), 0, _ms.size() - 1)]
		if u > _u_lip - 5.0 and u < _u_land + 5.0:
			u = _u_land + 6.0
		_pylon(_street_buf(u), _pt(u, _vc - SKY_W - 2.2), k)


# The lantern tower: a red mast on a stone foot with the market's name down four sides,
# three rings of lanterns that widen downward, a great lantern under its cap. `reach` is
# how far its foot may spread; everything wider hangs above the corridors.
func _lantern_tower(buf: ToonBuf, at: Transform3D, reach: float) -> void:
	var foot := minf(reach, 1.5)
	buf.set_color(Pal.STONE)
	buf.box(at * _t(0.0, 0.45, 0.0), Vector3(foot * 2.0, 0.9, foot * 2.0), _L)
	buf.set_color(Pal.VERMILION)
	buf.box(at * _t(0.0, 8.9, 0.0), Vector3(0.8, 16.0, 0.8), _L)
	buf.set_color(Pal.GOLD)
	buf.box(at * _t(0.0, 1.1, 0.0), Vector3(1.1, 0.4, 1.1), _L)
	# the name on a box round the mast, each side written
	var box := minf(foot * 2.0 - 0.3, 1.9)
	buf.set_color(Pal.NAVY)
	buf.box(at * _t(0.0, 4.5, 0.0), Vector3(box, 5.0, box), _L)
	for k in 4:
		var face := at * _t(0.0, 4.5, 0.0, 90.0 * k) * _t(0.0, 0.0, box * 0.5 + 0.03)
		buf.set_glow(Pal.NEON_MAGENTA if k % 2 == 0 else Pal.NEON_CYAN, 5)
		MarketProps.panel(buf, face * _t(0.0, 0.0, -0.02), box + 0.14, 5.14, 0.0)
		buf.set_color(Pal.NAVY)
		MarketProps.panel(buf, face * _t(0.0, 0.0, -0.01), box - 0.12, 4.88, 0.0)
		var word: String = WORDS_ARCH[0] if k % 2 == 0 else WORDS_ARCH[4]
		for c in 2:
			_neon(buf, word.substr(c, 1), face * _t(0.0, 1.15 - c * 2.3, 0.0), box * 0.84, Pal.LANTERN_ORANGE if k % 2 == 0 else Pal.GOLD_GLOW)
	# three rings of lanterns
	var lanterns := _batch("Lanterns")
	var rings: Array = [[10.4, 3.3, 3], [13.0, 2.5, 2], [15.4, 1.7, 2]]
	for ring: Array in rings:
		var y: float = ring[0]
		var half: float = ring[1]
		var per: int = ring[2]
		buf.set_color(Pal.DEEP_RED)
		for k in 4:
			var side := at * _t(0.0, y, 0.0, 90.0 * k)
			buf.box(side * _t(0.0, 0.0, half), Vector3(half * 2.0 + 0.16, 0.16, 0.16), _L)
			buf.box(side * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3.ZERO) * _t(0.0, 0.0, half * 0.7071), Vector3(0.12, 0.12, half * 1.4142), _L)
			for c in per:
				var x := -half + 2.0 * half * c / per
				lanterns.add(side * _t(x, -0.08, half), Pal.LANTERN_RED if (c + k) % 3 != 2 else Pal.LANTERN_ORANGE, _rng.randf())
	# the cap and the great lantern
	buf.set_color(Pal.JADE_ROOF)
	buf.lathe(at * _t(0.0, 16.9, 0.0, 45.0), PackedVector2Array([Vector2(2.0, 0.0), Vector2(1.5, 0.35), Vector2(0.5, 0.75), Vector2(0.0, 1.5)]), 4, _L, true)
	buf.set_color(Pal.GOLD)
	buf.sphere(at * _t(0.0, 18.6, 0.0), 0.3, 3, 6)
	for side: float in [-1.0, 1.0]:
		buf.set_color(Pal.DEEP_RED)
		buf.box(at * _t(side * 1.0, 16.6, 0.0), Vector3(1.4, 0.16, 0.16), _L)
		lanterns.add(at * Transform3D(Basis.from_scale(Vector3.ONE * 1.9), Vector3(side * 1.5, 16.55, 0.0)), Pal.PAPER_GLOW, _rng.randf())


# A sign pylon standing at `foot`: three boards stacked on a pole, written both ways
# along the street.
func _pylon(buf: ToonBuf, foot: Vector3, tone: int) -> void:
	buf.set_color(Pal.STEEL)
	buf.box(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 6.2, 0.0)), Vector3(0.3, 12.4, 0.3), _L)
	for k in 3:
		_sign(buf, _facing(foot + Vector3(0.0, 4.9 + k * 2.6, 0.0), -_west) * _t(-1.1, 0.0, 0.08), 1.8, 2.3,
				_next_word(WORDS_UP).substr(0, 1), tone * 2 + k, true, true)


# ---------------------------------------------------------------------------
# over the street: poles, strings of lanterns and bulbs, the boards on the poles
# ---------------------------------------------------------------------------

func _strings() -> void:
	# poles stand in turn south and north of Market Street; the strings zigzag between them
	var first := _fork.gore_main
	while first < float(_f["chicane_in"]) and _island_room(first) < VERGE + 1.2:
		first += 1.0
	first += 2.0
	var last := _fork.join_main
	while last > float(_f["street_out"]) - 20.0 and _island_room(last) < VERGE + 1.2:
		last -= 1.0
	last -= 2.0
	var count := maxi(int((last - first) / POLE_STEP), 1)
	var step := (last - first) / count
	var tops: Array[Vector3] = []
	for k in count + 1:
		var s := first + k * step
		var side := -1.0 if k % 2 == 0 else 1.0
		var x := side * (_main.half_width_at(s) + VERGE + 0.25)
		var foot := _main.to_world(s, x, 0.0)
		foot.y = 0.0
		var buf := _street_buf(_uv(foot).x)
		buf.set_color(Pal.STEEL)
		buf.cylinder(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, POLE_H * 0.5, 0.0)), 0.1, POLE_H, 5, _L, false)
		buf.box(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 0.25, 0.0)), Vector3(0.4, 0.5, 0.4), _L)
		tops.append(foot + Vector3(0.0, POLE_H - 0.15, 0.0))
		_keep.append([side, s - 0.7, s + 0.7])
		# a board on the pole, on its side away from the road, written towards the karts that come
		var out := _main.right_at(s) * side
		var board := _facing(foot + out * 0.78 + Vector3(0.0, 5.7, 0.0), -_main.fwd_at(s))
		_sign(buf, board, 1.1, 3.3, _next_word(WORDS_UP).substr(0, 2), k, true)
	for k in count:
		var buf := _street_buf(_uv(tops[k]).x)
		if k % 2 == 0:
			_string(buf, tops[k], tops[k + 1], 0.75, true, 2.9, 1.6, 1.35)
		else:
			_string(buf, tops[k], tops[k + 1], 0.75, false, 1.5, 1.0, 1.6)
	# between the arch and the split: two masts beside the trunk, lanterns strung across
	# between them, and a string of bulbs from each of the arch's columns down to its mast
	var mast_s := minf(float(_f["market_arch"]) + 26.0, _fork.split_s - 2.0)
	var masts: Array[Vector3] = []
	var east := _buf("StreetEast")
	for side: float in [-1.0, 1.0]:
		var foot := _flat(_main.to_world(mast_s, side * (_main.half_width_at(mast_s) + VERGE + 0.25), 0.0))
		east.set_color(Pal.STEEL)
		east.cylinder(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, POLE_H * 0.5, 0.0)), 0.1, POLE_H, 5, _L, false)
		east.box(Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 0.25, 0.0)), Vector3(0.4, 0.5, 0.4), _L)
		masts.append(foot + Vector3(0.0, POLE_H - 0.15, 0.0))
		_keep.append([side, mast_s - 0.7, mast_s + 0.7])
	_string(east, masts[0], masts[1], 0.75, true, 2.9, 1.6, 1.35)
	if _arch_tops.size() == 2:
		for k in 2:
			_string(east, _arch_tops[k], masts[k], 1.1, false, 1.5, 1.2, 1.6)


# ---------------------------------------------------------------------------
# beside the street: carts, trucks, stalls, tables, crates, standing signs
# ---------------------------------------------------------------------------

func _stalls() -> void:
	var arch := float(_f["market_arch"])
	var s_in := float(_f["street_in"])
	var s_out := float(_f["street_out"])
	var dense: Array[int] = [CART_A, STALL_A, TRUCK, CART_B, STALL_B, CART_A, SEATS, VAN, STALL_A, CART_B, CRATES, STALL_B]
	var loose: Array[int] = [CART_B, TRUCK, CRATES, CART_A, STALL_A, VAN, CART_A, SEATS]
	# the alley's mouth on the island stays open
	var mouth0 := _main_s(_u_lip - 0.5)
	var mouth1 := _main_s(_u_land + 0.5) + 1.0
	_keep.append([1.0, mouth0, mouth1])
	# south side: thin on the way in and out, a wall of stalls along the street itself
	_stall_row(_main, -1.0, arch + 7.0, s_in - 4.0, loose, 2.6, 5.5, 0)
	_stall_row(_main, -1.0, s_in - 4.0, s_out + 4.0, dense, 0.5, 1.4, 3)
	_stall_row(_main, -1.0, s_out + 4.0, _fork.join_main + 8.0, loose, 2.6, 5.5, 4)
	# north side: a few before the split, then the island
	_stall_row(_main, 1.0, arch + 7.0, _fork.split_s - 3.0, loose, 2.0, 4.0, 2)
	_stall_row(_main, 1.0, _fork.gore_main + 6.0, _fork.join_main - 6.0, dense, 0.5, 1.4, 7)
	# along the skyway where it runs at street level, on its north side
	_stall_row(_alt, 1.0, _fork.gore_alt + 10.0, float(_af["ramp_up_in"]) + 6.0, loose, 2.0, 4.5, 5)
	_stall_row(_alt, 1.0, float(_af["ramp_down_out"]) - 4.0, _fork.join_alt - 8.0, loose, 2.0, 4.5, 1)
	# the second row on the island, back to back with the first, where the island is deep
	var s := s_in
	var k := 0
	while s < s_out:
		var room := _island_room(s)
		if room > 12.6 and not _kept(1.0, s - 3.0, s + 3.0):
			var x := _main.half_width_at(s) + VERGE + 2.0 * MarketProps.FRONT_STALL + 2.6
			var xf := _beside(_main, s, x, 180.0)
			if k % 3 == 2:
				_batch("Trucks").add(xf, BODIES[(k + 2) % BODIES.size()])
			else:
				_batch("StallsA" if k % 2 == 0 else "StallsB").add(xf, AWNINGS[(k + 3) % AWNINGS.size()])
			k += 1
			s += 7.5
		else:
			s += 2.0


# Fills one side of a road from s0 to s1 with the things of `pattern` in turn, gap_lo to
# gap_hi metres apart, each with its front VERGE from the road edge.
func _stall_row(t: TrackPath, side: float, s0: float, s1: float, pattern: Array[int], gap_lo: float, gap_hi: float, phase: int) -> void:
	var s := s0
	var k := phase
	var on_main := t == _main
	while s < s1:
		var kind: int = pattern[k % pattern.size()]
		var length := KIND_LENGTH[kind]
		if s + length > s1:
			break
		if on_main and _kept(side, s, s + length):
			s += 0.5
			continue
		var mid := s + length * 0.5
		if on_main and side > 0.0 and mid > _fork.gore_main and _island_room(mid) < VERGE + KIND_DEPTH[kind] + 0.4:
			s += 1.0
			continue
		var hw := maxf(t.half_width_at(s), maxf(t.half_width_at(mid), t.half_width_at(s + length)))
		var yaw := 0.0
		if kind == TRUCK or kind == VAN:
			yaw = _rng.randf_range(-6.0, 6.0)
		elif kind == SEATS or kind == CRATES:
			yaw = _rng.randf_range(-14.0, 14.0)
		# a turned thing swings a corner towards the road: stand it that much further back
		var swing := length * 0.5 * absf(sin(deg_to_rad(yaw)))
		var x := side * (hw + VERGE + KIND_FRONT[kind] + swing + 0.05)
		if _sweep_near(t.to_world(mid, x + side * 2.5, 0.0)):
			s += 2.0
			continue
		var tint: Color
		match kind:
			TRUCK, VAN:
				tint = BODIES[(k * 3 + int(side) + 7) % BODIES.size()]
			_:
				tint = AWNINGS[(k * 5 + int(side) + 7) % AWNINGS.size()]
		_batch(KIND_BATCH[kind]).add(_beside(t, mid, x, yaw), tint)
		# now and then a sign stands in the gap after it
		var gap := _rng.randf_range(gap_lo, gap_hi)
		if k % 4 == 1 and gap > 1.1 and not (on_main and _kept(side, s + length, s + length + gap)):
			_standing_sign(t, s + length + gap * 0.5, side * (hw + VERGE + 0.45), k)
		s += length + gap
		k += 1


# true if s0..s1 on that side of Market Street is kept free (a pole, the tower, the alley's mouth)
func _kept(side: float, s0: float, s1: float) -> bool:
	for keep: Array in _keep:
		if float(keep[0]) == side and s1 > float(keep[1]) and s0 < float(keep[2]):
			return true
	return false


# true if p is inside the Riverside Sweep, where the market does not build
func _sweep_near(p: Vector3) -> bool:
	return Vector2(p.x - _sweep.x, p.z - _sweep.z).length() < SWEEP_KEEP


# A standing sign beside lap t at (s, x), written towards the karts that come: neon on a
# dark board (a lit panel at kart height would wash the rails out).
func _standing_sign(t: TrackPath, s: float, x: float, tone: int) -> void:
	var foot := t.to_world(s, x, 0.0)
	foot.y = 0.0
	var buf := _street_buf(_uv(foot).x)
	var xf := _facing(foot, -t.fwd_at(s))
	buf.set_color(Pal.RUBBER)
	buf.box(xf * _t(0.0, 0.12, -0.08), Vector3(0.74, 0.24, 0.5), _L)
	var dark: Array[int] = [0, 3, 5, 2, 6]
	_sign(buf, xf * _t(0.0, 1.14, 0.0), 0.74, 1.8, _next_word(WORDS_UP).substr(0, 2), dark[tone % dark.size()], true)


# ---------------------------------------------------------------------------
# scooters, parked in rows at both ends
# ---------------------------------------------------------------------------

func _scooters() -> void:
	var arch := float(_f["market_arch"])
	var rows: Array = [
		[_main, -1.0, arch - 16.0],
		[_main, 1.0, arch - 16.0],
		[_main, -1.0, _fork.join_main + 12.0],
		[_alt, 1.0, _fork.join_alt - 4.0],
	]
	var batch := _batch("Scooters")
	var paint := _buf("Ground")
	var k := 0
	for row: Array in rows:
		var t: TrackPath = row[0]
		var side: float = row[1]
		var s: float = row[2]
		for _place in 11:
			var hw := t.half_width_at(s)
			var x := side * (hw + VERGE + 1.1)
			if _sweep_near(t.to_world(s, x + side * 1.5, 0.0)) or _uv(t.pos_at(s)).x > _u_west - 1.0:
				break
			# nose to the road, leaning on its stand; now and then a place is empty
			if (k * 7 + 3) % 9 != 0:
				var xf := _beside(t, s, x, -90.0 + _rng.randf_range(-7.0, 7.0))
				xf.basis = xf.basis * Basis(Vector3.RIGHT, 0.12)
				batch.add(xf, SCOOTERS[(k * 5 + 1) % SCOOTERS.size()])
			# the line of its bay
			var a := _flat(t.to_world(s + 0.42, side * (hw + VERGE + 0.1), 0.0)) + Vector3(0.0, 0.02, 0.0)
			var b := _flat(t.to_world(s + 0.42, side * (hw + VERGE + 2.2), 0.0)) + Vector3(0.0, 0.02, 0.0)
			var along := t.fwd_at(s) * 0.05
			paint.set_glow(Pal.ROAD_PAINT, 1)
			paint.quad(a - along, a + along, b + along, b - along)
			s += 0.84
			k += 1


# ---------------------------------------------------------------------------
# nodes
# ---------------------------------------------------------------------------

func _assemble() -> Node3D:
	var root := Node3D.new()
	root.name = "Market"
	var toon := LevelMat.toon_haze(LevelMat.toon(), 180.0, 900.0)
	var windows := LevelMat.toon_haze(LevelMat.toon_windows(Pal.NAVY, Pal.WINDOW_WARM, Pal.WINDOW_COOL, 0.5, FLOOR, 2.5,
			Vector2(1.4, 1.5)), 180.0, 900.0)
	windows.set_shader_parameter("sill", 1.0)
	windows.set_shader_parameter("margin", Vector2(0.6, 0.15))
	var flicker := LevelMat.toon_haze(LevelMat.toon(), 180.0, 900.0)
	flicker.set_shader_parameter("flicker_amount", 0.22)
	for buf_name: String in ["Ground", "Arch", "StreetEast", "StreetWest", "Island", "SouthTrim", "SkywayTrim", "NorthTrim", "Alley"]:
		if _bufs.has(buf_name):
			var node := (_bufs[buf_name] as ToonBuf).to_node(buf_name, toon)
			if node != null:
				root.add_child(node)
	for buf_name: String in ["SouthRow", "SkywayBlocks", "NorthRow"]:
		if _bufs.has(buf_name):
			var node := (_bufs[buf_name] as ToonBuf).to_node(buf_name, windows)
			if node != null:
				root.add_child(node)
	var meshes: Dictionary = {
		"CartsA": MarketProps.cart(false), "CartsB": MarketProps.cart(true), "Trucks": MarketProps.truck(), "Vans": MarketProps.van(),
		"StallsA": MarketProps.stall(false), "StallsB": MarketProps.stall(true), "Seats": MarketProps.seats(), "Crates": MarketProps.crates(),
		"Scooters": MarketProps.scooter(), "AcUnits": MarketProps.ac_unit(), "Lanterns": MarketProps.lantern(), "Bulbs": MarketProps.bulb(),
	}
	for batch_name: String in meshes:
		if not _batches.has(batch_name):
			continue
		var batch: Batch = _batches[batch_name]
		var lit: bool = batch_name == "Lanterns" or batch_name == "Bulbs"
		root.add_child(LevelMat.toon_multimesh(batch_name, meshes[batch_name], flicker if lit else toon, batch.xforms, batch.tints,
				batch.phases if lit else PackedFloat32Array()))
	return root
