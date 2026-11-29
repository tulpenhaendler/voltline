class_name TaipeiGarden
extends RefCounted
## The Jade Garden of Neo Taipei (DESIGN.md section 15, beat 4): everything beside, under
## and over the road from the temple's terrace down to the foot of the Sky Bridge.
##
##   the slope      the S-bends come down 6.5 m: terraces of lawn held by stone walls that
##                  follow the road, cherry trees in blossom, pines, clipped bushes, stone
##                  lanterns, a rockery, the garden's name on a board, and a clump of tall
##                  bamboo on the outside of every bend (it shows the driver where the
##                  bend goes)
##   the moon gate  at feature moon_gate: a white garden wall across the road with a round
##                  opening the whole driving corridor passes through, a ring of stone
##                  round it, tiled copings, two lanterns, and lower walls with lattice
##                  windows running on to either side
##   the pond       under and round the Koi Bridge (bridge_in .. bridge_out, no rails): the
##                  water is right under the bridge's edges, with koi, lotus, floating
##                  lanterns, stepping stones, reeds, willows on a shore of rocks, an
##                  island with a hexagonal pavilion and a zigzag footbridge to it
##   the east end   a bamboo walk, a tea house, the garden's outer walls with its gate,
##                  and the trees behind them
##
## build() returns one node, "Garden". Everything is placed from the track: the slope in
## road coordinates (s, x), the rest in two upright frames, one at the moon gate and one
## at the middle of the Koi Bridge ("pond coordinates": u metres along the road, v metres
## to its right, heights above street level). Nothing is inside the driving corridor
## (TaipeiKit) and nothing leaves the zone below.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## The garden's zone in the world (+X east, -Z north).
const ZONE_X0 := 255.0
const ZONE_X1 := 545.0
const ZONE_Z0 := -345.0
const ZONE_Z1 := -152.0
const EDGE_IN := 0.6               ## everything stays this far inside the zone

const HAZE_START := 150.0
const HAZE_END := 700.0
const VERGE := 3.0                 ## metres beyond the road edge that are the street's
const WATER_DROP := 0.75           ## the pond's surface below street level (the deck is 0.5 m thick)

# the moon gate, in metres above the road and to either side of its centre line
const OPEN_RADIUS := 11.1          ## the round opening (the corridor's corners are 10.92 m from its centre)
const OPEN_HEIGHT := 3.6           ## its centre above the road
const RING_WIDTH := 1.3            ## the ring of darker stone round it
const RING_PROUD := 0.25
const GATE_THICK := 1.2
const GATE_HALF := 17.0            ## half the width of the wall the opening is in
const GATE_SHOULDER := 15.0        ## top of its two shoulders
const GATE_CROWN_HALF := 10.5
const GATE_TOP := 20.4             ## top of the raised middle
const PLINTH_TOP := 1.5
const SIDE_TOP := 4.6              ## the lower walls that run on into the garden
const SIDE_THICK := 0.8
const SIDE_NORTH := 28.0
const SIDE_SOUTH := 21.0

# the pond, in pond coordinates
const HEAD := 2.5                  ## the shore crosses under the road this far before the bridge and after it
const BANK := 13.5                 ## the causeways to the bridge are this wide to either side
const ISLAND := Vector2(18.0, -29.0)
const ISLAND_RADIUS := 9.4
const KOI_NORTH := Vector2(-22.0, -24.5)
const KOI_SOUTH := Vector2(-10.0, 23.0)
const KOI_RADIUS := 8.6
const WALL_NORTH := -80.0          ## the garden's outer walls (v)
const WALL_SOUTH := 54.0
const WALL_TOP := 2.8

## The pond's shore north of the road, from the west bridge head to the east one, and
## south of it, from the east head back to the west one (u, v).
const SHORE_NORTH: Array[Vector2] = [
	Vector2(-37.5, -13.5), Vector2(-46.5, -13.5), Vector2(-51.0, -17.0), Vector2(-52.5, -24.0), Vector2(-50.5, -32.5),
	Vector2(-45.0, -40.0), Vector2(-37.0, -44.5), Vector2(-26.5, -47.0), Vector2(-14.0, -45.5), Vector2(-3.0, -42.0),
	Vector2(8.0, -43.5), Vector2(20.0, -47.0), Vector2(32.0, -46.0), Vector2(42.0, -41.5), Vector2(49.0, -34.0),
	Vector2(52.5, -25.0), Vector2(52.0, -17.5), Vector2(47.0, -13.5), Vector2(37.5, -13.5)]
const SHORE_SOUTH: Array[Vector2] = [
	Vector2(37.5, 13.5), Vector2(48.0, 13.5), Vector2(55.0, 16.5), Vector2(59.5, 22.0), Vector2(60.0, 29.0),
	Vector2(55.5, 35.0), Vector2(46.0, 38.5), Vector2(34.0, 39.5), Vector2(21.0, 37.5), Vector2(9.0, 34.5),
	Vector2(-2.0, 36.0), Vector2(-13.0, 39.5), Vector2(-25.0, 40.5), Vector2(-36.5, 37.5), Vector2(-45.0, 31.5),
	Vector2(-50.5, 23.5), Vector2(-51.5, 17.5), Vector2(-47.0, 13.5), Vector2(-37.5, 13.5)]

## The nine-turn bridge from the island to the north shore (u, v).
const ZIGZAG: Array[Vector2] = [
	Vector2(9.0, -30.0), Vector2(3.0, -30.0), Vector2(3.0, -35.0), Vector2(-3.5, -35.0), Vector2(-3.5, -31.0),
	Vector2(-10.0, -31.0), Vector2(-10.0, -36.5), Vector2(-16.5, -36.5), Vector2(-16.5, -41.0), Vector2(-22.5, -41.0),
	Vector2(-22.5, -47.6)]

# colours the palette lacks, in its family
const LAWN_LIGHT := Color("#1d5236")
const JADE_DARK := Color("#125750")
const STONE_DARK := Color("#4b5066")
const MOSS := Color("#4d6a55")
const WALL_WHITE := Color("#b9bec7")       # the garden walls: Pal.KERB_WHITE, a white wall in moonlight
const WALL_LIT := Color("#a9b0be")         # the moon gate's faces, drawn at emission level 1: white in any light
const WILLOW := Color("#6b9a4a")
const ROCKERY := Color("#8e94a8")          # the pale stone of the rockery
const BLOSSOM_LIGHT := Color("#d795b0")
const BLOSSOM_DEEP := Color("#b0608a")
const SIGN_INK := Color("#7a1620")         # brush strokes on a lit paper sign

## The characters the garden writes (tests check each against StrokeFont).
const LETTERING: Array[String] = ["JADE", "GARDEN", "花", "水", "山水", "月", "茶"]


# ---------------------------------------------------------------------------
# the slope
# ---------------------------------------------------------------------------

## The terraces of the slope, in road coordinates. To either side of the road's centre
## line, terrace k is a flat tongue of lawn at level_y(k) that follows the road from the
## zone's west edge to where the road has come down to it; the higher ones are narrower,
## so across the road the ground steps down away from it, and along the road it steps
## down with it. A terrace is never higher than floor_at(s, side): the lowest point of
## that half of the corridor's width (the inner edge of a banked bend dips, the outer one
## rises: the outside of a bend carries higher ground than its inside) less the street's
## deck. Sides are 0 = left of the road, 1 = right.
class Slope extends RefCounted:
	const STEP := 3.0              ## metres between samples along the road
	const RISE := 1.25             ## height of a terrace
	const LEVELS := 5
	const NEAR := 5.5              ## a terrace's wall is at least this far beyond the road edge
	const TREAD := 6.0             ## width of a terrace beside the next one up
	const TIP := 7.0               ## a terrace ends under the road in a round nose this long
	const UNDER := 0.6             ## metres a terrace stays below the corridor

	var track: TrackPath
	var s0: float                  ## where the road enters the zone
	var s1: float                  ## the end of the last bend
	var floors: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
	var ends: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]     ## where terrace k of a side ends (s0: there is none)

	func _init(t: TrackPath, f: Dictionary) -> void:
		track = t
		s0 = float(f["hall_out"])
		while track.pos_at(s0).x < TaipeiGarden.ZONE_X0 + TaipeiGarden.EDGE_IN and s0 < float(f["garden_2"]):
			s0 += 0.25
		s1 = float(f["garden_out"])
		var n := int(ceil((s1 - s0) / STEP)) + 1
		for side in 2:
			var way := -1.0 if side == 0 else 1.0
			var under := PackedFloat32Array()
			under.resize(n)
			var low := INF
			for i in n:
				var s := s0 + i * STEP
				var reach := track.half_width_at(s) + TaipeiKit.CORRIDOR_SIDE
				low = minf(low, minf(track.pos_at(s).y, track.to_world(s, way * reach, 0.0).y) - UNDER)
				under[i] = low
			floors[side] = under
			var last := PackedFloat32Array()
			last.resize(LEVELS)
			for k in LEVELS:
				var end := s0
				for i in n:
					if under[i] < level_y(k):
						break
					end = s0 + i * STEP
				last[k] = end
			ends[side] = last

	## World height of terrace k (k = -1: the city's ground).
	func level_y(k: int) -> float:
		return TaipeiSky.GROUND_Y + RISE * (k + 1)

	## The highest a terrace may be at s on that side of the road.
	func floor_at(s: float, side: int) -> float:
		var under := floors[side]
		var q := clampf((s - s0) / STEP, 0.0, under.size() - 1.0)
		var i := mini(int(q), under.size() - 2)
		return lerpf(under[i], under[i + 1], q - i)

	## Width of terrace k at s on that side, from the road's centre line (0: it is not there).
	func half_width(k: int, s: float, side: int) -> float:
		if k < 0 or k >= LEVELS or s < s0 - 0.01 or s > ends[side][k]:
			return 0.0
		var w := track.half_width_at(s) + NEAR + TREAD * (floor_at(s, side) - level_y(k)) / RISE
		var left := ends[side][k] - s
		if left < TIP:
			var q := 1.0 - left / TIP
			w *= sqrt(maxf(1.0 - q * q, 0.0))
		return w

	## World height of the ground at road coordinates (s, x): the top of the highest
	## terrace that reaches there.
	func height(s: float, x: float) -> float:
		var side := 0 if x < 0.0 else 1
		for k in range(LEVELS - 1, -1, -1):
			if absf(x) < half_width(k, s, side) - 0.4:
				return level_y(k)
		return TaipeiSky.GROUND_Y


## A school of koi swimming in a slow circle: a mesh that turns about its own Y axis
## (stops with the tree when the game is paused).
class KoiSchool extends MeshInstance3D:
	var turn: float = 0.1          ## radians per second

	func _process(delta: float) -> void:
		rotate_y(turn * delta)


# What build() carries from one part of the garden to the next.
class Plan extends RefCounted:
	var track: TrackPath
	var f: Dictionary
	var rng := RandomNumberGenerator.new()
	var slope: Slope
	var gate: Transform3D          # upright frame at the moon gate, on the road: x right, y up, -z along the road
	var gate_ground: float         # the city's ground in that frame's heights
	var pond: Transform3D          # upright frame at the middle of the Koi Bridge, at street level
	var s_in: float
	var s_out: float
	var s_mid: float
	var ground: float              # the city's ground in pond heights
	var water: float               # the pond's surface in pond heights
	var u_west: float              # the zone in pond coordinates
	var u_east: float
	var v_north: float
	var v_south: float
	var shore: PackedVector2Array = PackedVector2Array()     # the pond's outline (u, v), closed
	var bufs: Dictionary = {}      # node name -> ToonBuf
	var inst: Dictionary = {}      # MultiMesh name -> Array of world Transform3D
	var tints: Dictionary = {}     # MultiMesh name -> PackedColorArray
	var phases: Dictionary = {}    # MultiMesh name -> PackedFloat32Array

	func _init(level: Level) -> void:
		track = level.track
		f = level.features
		rng.seed = 20471
		slope = Slope.new(track, f)
		var s_gate := float(f["moon_gate"])
		s_in = float(f["bridge_in"])
		s_out = float(f["bridge_out"])
		s_mid = (s_in + s_out) * 0.5
		var street := TaipeiKit.road_y(track, s_in)
		gate = TaipeiKit.standing(track, s_gate, 0.0, TaipeiKit.road_y(track, s_gate))
		gate_ground = TaipeiSky.GROUND_Y - gate.origin.y
		pond = TaipeiKit.standing(track, s_mid, 0.0, street)
		ground = TaipeiSky.GROUND_Y - street
		water = -TaipeiGarden.WATER_DROP
		var inv := pond.affine_inverse()
		u_west = -INF
		u_east = INF
		v_north = -INF
		v_south = INF
		for i in 4:
			var east := (i & 1) == 1
			var south := (i & 2) == 2
			var c := inv * Vector3(TaipeiGarden.ZONE_X1 if east else TaipeiGarden.ZONE_X0, 0.0,
					TaipeiGarden.ZONE_Z1 if south else TaipeiGarden.ZONE_Z0)
			if east:
				u_east = minf(u_east, -c.z)
			else:
				u_west = maxf(u_west, -c.z)
			if south:
				v_south = minf(v_south, c.x)
			else:
				v_north = maxf(v_north, c.x)
		u_west += TaipeiGarden.EDGE_IN
		u_east -= TaipeiGarden.EDGE_IN
		v_north += TaipeiGarden.EDGE_IN
		v_south -= TaipeiGarden.EDGE_IN

	func buf(nm: String) -> ToonBuf:
		if not bufs.has(nm):
			bufs[nm] = ToonBuf.new()
		return bufs[nm]

	## World point of pond coordinates (u along the road, v to its right, y above street level).
	func at(u: float, v: float, y: float = 0.0) -> Vector3:
		return pond * Vector3(v, y, -u)

	## Upright frame at pond coordinates, turned by yaw_deg (0: its +Z looks back along the road).
	func at_xf(u: float, v: float, y: float = 0.0, yaw_deg: float = 0.0) -> Transform3D:
		return pond * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(v, y, -u))

	## World point on the slope's ground at road coordinates (s, x).
	func on_slope(s: float, x: float) -> Vector3:
		var q := track.to_world(s, x, 0.0)
		return Vector3(q.x, slope.height(s, x), q.z)

	## Half-width of the road abreast of pond coordinate u.
	func road_half(u: float) -> float:
		return track.half_width_at(s_mid + u)

	## Adds an instance to the MultiMesh `nm`.
	func put(nm: String, xf: Transform3D, tint: Color = Color.BLACK, phase: float = 0.0) -> void:
		if not inst.has(nm):
			inst[nm] = []
			tints[nm] = PackedColorArray()
			phases[nm] = PackedFloat32Array()
		(inst[nm] as Array).append(xf)
		var c: PackedColorArray = tints[nm]
		c.append(tint)
		tints[nm] = c
		var ph: PackedFloat32Array = phases[nm]
		ph.append(phase)
		phases[nm] = ph

	## An upright instance at `pos`: turned at random, `size` times as large.
	func plant(nm: String, pos: Vector3, size: float, tint: Color = Color.BLACK) -> void:
		put(nm, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), pos), tint)

	## A stalk of bamboo at `pos`, leaning a little.
	func bamboo(pos: Vector3) -> void:
		var lean := Basis(Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized(), rng.randf_range(0.0, 0.08))
		var basis := (lean * Basis(Vector3.UP, rng.randf() * TAU)).scaled(Vector3.ONE * rng.randf_range(0.85, 1.25))
		put("Bamboo", Transform3D(basis, pos))

	## A rock at `pos`, its three sizes in `size`, in `stone` or in one of the garden's stones.
	func rock(pos: Vector3, size: Vector3, stone: Color = Color.BLACK) -> void:
		var tint: Color = [LevelMat.Taipei.STONE, LevelMat.Taipei.STONE, TaipeiGarden.STONE_DARK, TaipeiGarden.MOSS][rng.randi() % 4]
		put("Rocks", Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(size), pos), stone if stone != Color.BLACK else tint)

	## A stone lantern at `pos`.
	func lantern(pos: Vector3, size: float = 1.15) -> void:
		put("StoneLanterns", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), pos), Color.BLACK, rng.randf())

	## True if (u, v) is water with at least `margin` metres of water round it.
	func in_pond(q: Vector2, margin: float = 0.0) -> bool:
		if not Geometry2D.is_point_in_polygon(q, shore):
			return false
		if margin > 0.0:
			for k in 8:
				if not Geometry2D.is_point_in_polygon(q + Vector2.from_angle(TAU * k / 8.0) * margin, shore):
					return false
		return true


# ---------------------------------------------------------------------------
# build
# ---------------------------------------------------------------------------

## Everything of the garden under one node, "Garden", in the level's own space.
static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Garden"
	var p := Plan.new(level)
	_terraces(p)
	_slope_planting(p)
	_slope_signs(p)
	_lawns_and_pond(p)
	_moon_gate(p)
	_bridge_piers(p)
	_island(p)
	_pond_life(p)
	_shore_planting(p)
	_east_end(p)
	_outer_walls(p)
	_assemble(p, root)
	return root


# The nodes: one MeshInstance3D per buffer, the water, the two schools of koi and one
# MultiMeshInstance3D per kind of instance.
static func _assemble(p: Plan, root: Node3D) -> void:
	var mat := LevelMat.toon_haze(LevelMat.toon(), HAZE_START, HAZE_END)
	for nm: String in ["Lawns", "Terraces", "MoonGate", "Walls", "Pond", "Pavilion", "TeaHouse", "Planting"]:
		var node := p.buf(nm).to_node(nm, mat)
		if node != null:
			root.add_child(node)
	var water := p.buf("Water").to_node("Water", LevelMat.toon_haze(LevelMat.toon_water(), HAZE_START, HAZE_END))
	if water != null:
		root.add_child(water)
	for i in 2:
		var school := KoiSchool.new()
		school.name = "KoiNorth" if i == 0 else "KoiSouth"
		school.mesh = _koi_school_mesh(p.rng, 9 + i)
		school.material_override = mat
		school.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var c := KOI_NORTH if i == 0 else KOI_SOUTH
		school.position = p.at(c.x, c.y, p.water + 0.05)
		school.turn = 0.11 if i == 0 else -0.09
		root.add_child(school)
	# lanterns breathe, each in its own time
	var lamp := LevelMat.toon_haze(LevelMat.toon(), HAZE_START, HAZE_END)
	lamp.set_shader_parameter("flicker_amount", 0.2)
	_instances(p, root, "Rocks", _rock_mesh(), mat)
	_instances(p, root, "Bamboo", _bamboo_mesh(), mat)
	_instances(p, root, "Cherries", _cherry_mesh(), mat)
	_instances(p, root, "Pines", _pine_mesh(), mat)
	_instances(p, root, "Trees", _tree_mesh(), mat)
	_instances(p, root, "StoneLanterns", _stone_lantern_mesh(), lamp)
	_instances(p, root, "Lotus", _lotus_mesh(), mat)
	_instances(p, root, "FloatLanterns", _float_lantern_mesh(), lamp)


# The MultiMesh of one kind of instance: tints and flicker phases only if any was given.
static func _instances(p: Plan, root: Node3D, nm: String, mesh: ArrayMesh, mat: Material) -> void:
	if not p.inst.has(nm):
		return
	var xforms: Array[Transform3D] = []
	xforms.assign(p.inst[nm])
	var tint: PackedColorArray = p.tints[nm]
	var phase: PackedFloat32Array = p.phases[nm]
	var tinted := false
	for c in tint:
		tinted = tinted or c != Color.BLACK
	var timed := false
	for ph in phase:
		timed = timed or ph != 0.0
	root.add_child(LevelMat.toon_multimesh(nm, mesh, mat, xforms, tint if tinted else PackedColorArray(),
			phase if timed else PackedFloat32Array()))


# ---------------------------------------------------------------------------
# the terraced slope
# ---------------------------------------------------------------------------

static func _terraces(p: Plan) -> void:
	var b := p.buf("Terraces")
	var sl := p.slope
	var t := p.track
	for side in 2:
		var way := -1.0 if side == 0 else 1.0
		for k in Slope.LEVELS:
			var top := sl.level_y(k)
			var foot := sl.level_y(k - 1)
			var end := sl.ends[side][k]
			if end - sl.s0 < 1.0:
				continue
			var n := int(ceil((end - sl.s0) / Slope.STEP))
			# under the centre line, the edge, and inside it the inner edge of the coping stones
			var mid := PackedVector3Array()
			var outer := PackedVector3Array()
			var inner := PackedVector3Array()
			for i in n + 1:
				var s := minf(sl.s0 + i * Slope.STEP, end)
				var w := sl.half_width(k, s, side)
				var m := t.pos_at(s)
				var a := t.to_world(s, way * w, 0.0)
				var c := t.to_world(s, way * maxf(w - 0.7, 0.0), 0.0)
				mid.append(Vector3(m.x, top, m.z))
				outer.append(Vector3(a.x, top, a.z))
				inner.append(Vector3(c.x, top, c.z))
			for i in n:
				var joint := _L + _D if i % 2 == 0 else 0.0
				var a := outer[i]
				var c := outer[i + 1]
				b.set_color(Pal.GRASS if k % 2 == 0 else LAWN_LIGHT)
				b.quad(mid[i], inner[i], inner[i + 1], mid[i + 1])
				b.set_color(Pal.STONE)
				b.quad(a, c, inner[i + 1], inner[i], _L, 0.0, _L, joint)
				b.quad(a, c, Vector3(c.x, foot, c.z), Vector3(a.x, foot, a.z), _L, 0.0, _L, joint)
				# under the road, where the other side has no terrace this high, a wall between the two
				if sl.s0 + (i + 0.5) * Slope.STEP > sl.ends[1 - side][k]:
					b.quad(mid[i], mid[i + 1], Vector3(mid[i + 1].x, foot, mid[i + 1].z), Vector3(mid[i].x, foot, mid[i].z))
			# the end on the zone's edge
			b.quad(mid[0], outer[0], Vector3(outer[0].x, foot, outer[0].z), Vector3(mid[0].x, foot, mid[0].z), _L, _L, _L, 0.0)


static func _slope_planting(p: Plan) -> void:
	var t := p.track
	var sl := p.slope
	var rng := p.rng
	var s0 := sl.s0
	var g1 := float(p.f["garden_1"])
	var g2 := float(p.f["garden_2"])
	var g3 := float(p.f["garden_3"])
	var g_out := float(p.f["garden_out"])
	var pinks: Array[Color] = [Pal.BLOSSOM, BLOSSOM_LIGHT, Pal.BLOSSOM, BLOSSOM_DEEP]

	# cherry trees: (s, x)
	for q: Vector2 in [Vector2(s0 + 7.0, -18.5), Vector2(s0 + 6.0, 19.5), Vector2(g1 + 5.0, -26.0), Vector2(g1 + 9.0, 27.0),
			Vector2(g1 + 17.0, -18.0), Vector2(g1 + 28.0, -25.5), Vector2(g2 + 6.0, -17.0), Vector2(g2 + 14.0, -25.0),
			Vector2(g2 + 12.0, 18.0), Vector2(g2 + 47.0, -17.0), Vector2(g2 + 55.0, -24.0), Vector2(g2 + 64.0, -17.5),
			Vector2(g2 + 34.0, 20.0), Vector2(g3 + 9.0, -19.0), Vector2(g3 + 21.0, -17.5), Vector2(g3 + 31.0, -22.0),
			Vector2(g_out + 3.0, 22.0)]:
		p.plant("Cherries", p.on_slope(q.x, q.y), rng.randf_range(1.0, 1.3), pinks[rng.randi() % pinks.size()])
	# pines, further out
	for q: Vector2 in [Vector2(s0 + 12.0, -32.0), Vector2(s0 + 10.0, 33.0), Vector2(g1 + 15.0, 31.0), Vector2(g1 + 24.0, -33.0),
			Vector2(g2 + 24.0, -31.0), Vector2(g2 + 40.0, -27.0), Vector2(g2 + 30.0, 30.0), Vector2(g3 + 6.0, 27.0),
			Vector2(g3 + 16.0, -29.0), Vector2(g_out + 2.0, -24.0)]:
		p.plant("Pines", p.on_slope(q.x, q.y), rng.randf_range(1.0, 1.4))
	# tall bamboo on the outside of every bend
	_bamboo_clump(p, g1 + 28.0, 1.0, 7.0, 13)
	_bamboo_clump(p, (g2 + g3) * 0.5 + 2.0, -1.0, 9.0, 14)
	_bamboo_clump(p, (g3 + g_out) * 0.5 + 2.0, 1.0, 8.0, 13)
	# stone lanterns beside the road, nearer on the outside of a bend than on its inside
	for q: Vector2 in [Vector2(s0 + 8.0, 6.2), Vector2(s0 + 8.0, -6.2), Vector2(g1 + 12.0, -8.6), Vector2(g1 + 12.0, 6.2),
			Vector2(g2 + 2.0, 8.6), Vector2(g2 + 4.0, -6.4), Vector2(g2 + 20.0, 8.6), Vector2(g2 + 46.0, 8.6),
			Vector2(g2 + 46.0, -6.2), Vector2(g3 + 4.0, -8.6), Vector2(g3 + 18.0, -8.6), Vector2(g3 + 30.0, 6.2)]:
		var x := signf(q.y) * (t.half_width_at(q.x) + absf(q.y))
		p.lantern(p.on_slope(q.x, x), 1.25)

	# the rockery, inside the long bend: crags of pale stone that stand over the road,
	# smaller stones at their feet, pines behind
	var rockery_s := g2 + 46.0
	for q: Vector3 in [Vector3(-2.0, 13.0, 5.2), Vector3(1.5, 16.5, 7.4), Vector3(5.0, 12.0, 6.2), Vector3(8.5, 15.5, 8.6),
			Vector3(12.0, 12.5, 4.6), Vector3(5.0, 19.5, 5.4)]:
		var s := rockery_s + q.x
		p.rock(p.on_slope(s, t.half_width_at(s) + q.y), Vector3(rng.randf_range(1.7, 2.3), q.z, rng.randf_range(1.6, 2.2)), ROCKERY)
	for i in 7:
		var s := rockery_s + rng.randf_range(-5.0, 15.0)
		var x := t.half_width_at(s) + rng.randf_range(9.0, 20.0)
		p.rock(p.on_slope(s, x), Vector3(rng.randf_range(1.0, 1.7), rng.randf_range(0.9, 1.8), rng.randf_range(1.0, 1.7)))
	p.plant("Pines", p.on_slope(rockery_s - 4.0, 28.0), 1.25)
	p.plant("Pines", p.on_slope(rockery_s + 13.0, 27.0), 1.45)

	# clipped bushes along the terrace walls, some of them in flower
	var b := p.buf("Terraces")
	for side in 2:
		for k in Slope.LEVELS:
			var s := s0 + 4.0 + 2.3 * k + 3.0 * side
			while s < sl.ends[side][k] - 4.0:
				var w := sl.half_width(k, s, side)
				if w > t.half_width_at(s) + 8.6 and rng.randf() < 0.75:
					var q := t.to_world(s, (w - 1.7) * (1.0 if side == 1 else -1.0), 0.0)
					var r := rng.randf_range(1.0, 1.4)
					b.set_color([Pal.FOLIAGE_DARK, Pal.FOLIAGE, Pal.FOLIAGE_DARK, BLOSSOM_DEEP][rng.randi() % 4])
					b.sphere(Transform3D(Basis.from_scale(Vector3(r, r * 0.72, r)), Vector3(q.x, sl.level_y(k) + r * 0.45, q.z)), 1.0, 3, 6)
				s += 11.0


# `count` stalks of bamboo beside the road round s, on the left (way -1) or the right.
static func _bamboo_clump(p: Plan, s_mid: float, way: float, spread: float, count: int) -> void:
	for i in count:
		var s := s_mid + p.rng.randf_range(-spread, spread)
		var x := way * (p.track.half_width_at(s) + p.rng.randf_range(6.6, 12.5))
		p.bamboo(p.on_slope(s, x))


static func _slope_signs(p: Plan) -> void:
	var b := p.buf("Terraces")
	var t := p.track
	var g1 := float(p.f["garden_1"])
	var g2 := float(p.f["garden_2"])
	# JADE GARDEN: straight ahead of a driver who leaves the hall, on the outside of the first bend
	var s := g1 + 22.0
	var foot := p.on_slope(s, t.half_width_at(s) + 9.2)
	var board_low := TaipeiKit.road_y(t, s, t.half_width_at(s)) + 1.2
	_name_board(b, _facing(foot, t.pos_at(p.slope.s0)), board_low - foot.y)
	# 花, flower: where the long bend's blossom begins, facing the cars that come round to it
	s = g2 + 22.0
	foot = p.on_slope(s, -(t.half_width_at(s) + 6.8))
	_lantern_sign(b, _facing(foot, t.pos_at(g2 - 6.0)), TaipeiKit.road_y(t, s, -t.half_width_at(s)) + 1.6 - foot.y, "花", 2.1,
			Color("#ffc4d6"))
	# 山水, mountain and water: at the rockery
	s = g2 + 39.0
	foot = p.on_slope(s, t.half_width_at(s) + 8.6)
	_lantern_sign(b, _facing(foot, t.pos_at(g2 + 12.0)), TaipeiKit.road_y(t, s) + 1.0 - foot.y, "山水", 1.9, Pal.PAPER_GLOW)


# ---------------------------------------------------------------------------
# lawns, the pond's shore and its water
# ---------------------------------------------------------------------------

static func _lawns_and_pond(p: Plan) -> void:
	var t := p.track
	# the shore: north of the road from the west bridge head to the east one, then back south of it
	var north := _smooth(PackedVector2Array(SHORE_NORTH), 3)
	var south := _smooth(PackedVector2Array(SHORE_SOUTH), 3)
	p.shore = north.duplicate()
	p.shore.append_array(south)

	# the street's verge to either side of the road: west of the pond, then east of it
	var s_west := p.slope.s0
	var s_east := p.s_out
	while t.pos_at(s_east).x < ZONE_X1 - EDGE_IN and s_east < p.s_out + 200.0:
		s_east += 0.25
	var verge: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
	for part in 2:
		var from := s_west if part == 0 else p.s_out + HEAD
		var to := p.s_in - HEAD if part == 0 else s_east
		var n := int(ceil((to - from) / 3.0))
		for i in n + 1:
			var s := lerpf(from, to, float(i) / n)
			var reach := t.half_width_at(s) + VERGE
			for side in 2:
				var q := t.to_world(s, reach if side == 1 else -reach, 0.0)
				verge[part * 2 + side].append(Vector2(q.x, q.z))
	# the land north of the road and the land south of it, each one outline: zone corner,
	# verge, shore, verge, zone corner
	var b := p.buf("Lawns")
	b.set_color(Pal.GRASS)
	for side in 2:
		var z_edge := ZONE_Z1 - EDGE_IN if side == 1 else ZONE_Z0 + EDGE_IN
		var land := PackedVector2Array([Vector2(ZONE_X0 + EDGE_IN, z_edge)])
		land.append_array(verge[side])
		var half := north if side == 0 else south
		for i in half.size():
			var q := half[i] if side == 0 else half[half.size() - 1 - i]
			var w := p.at(q.x, q.y)
			land.append(Vector2(w.x, w.z))
		land.append_array(verge[2 + side])
		land.append(Vector2(ZONE_X1 - EDGE_IN, z_edge))
		var idx := Geometry2D.triangulate_polygon(land)
		@warning_ignore("integer_division")
		for k in idx.size() / 3:
			var a := land[idx[k * 3]]
			var c := land[idx[k * 3 + 1]]
			var d := land[idx[k * 3 + 2]]
			b.tri(Vector3(a.x, TaipeiSky.GROUND_Y, a.y), Vector3(c.x, TaipeiSky.GROUND_Y, c.y), Vector3(d.x, TaipeiSky.GROUND_Y, d.y))

	# the water
	var wb := p.buf("Water")
	var widx := Geometry2D.triangulate_polygon(p.shore)
	@warning_ignore("integer_division")
	for k in widx.size() / 3:
		var a := p.shore[widx[k * 3]]
		var c := p.shore[widx[k * 3 + 1]]
		var d := p.shore[widx[k * 3 + 2]]
		wb.tri(p.at(a.x, a.y, p.water), p.at(c.x, c.y, p.water), p.at(d.x, d.y, p.water))

	# the bank: a stone lip from the lawn down into the water, and rocks along it
	var n := p.shore.size()
	var area := 0.0
	for i in n:
		area += p.shore[i].cross(p.shore[(i + 1) % n])
	var inward := 1.0 if area > 0.0 else -1.0
	var lip := PackedVector2Array()
	for i in n:
		var along := (p.shore[(i + 1) % n] - p.shore[(i - 1 + n) % n]).normalized()
		lip.append(p.shore[i] + Vector2(-along.y, along.x) * inward * 1.4)
	b.set_color(STONE_DARK)
	for i in n:
		var j := (i + 1) % n
		b.quad(p.at(p.shore[i].x, p.shore[i].y, p.ground), p.at(p.shore[j].x, p.shore[j].y, p.ground),
				p.at(lip[j].x, lip[j].y, p.water - 0.3), p.at(lip[i].x, lip[i].y, p.water - 0.3), _L, 0.0, 0.0, 0.0)
		var q := p.shore[i]
		# no rocks and no reeds under the road or right beside it
		if absf(q.y) < p.road_half(q.x) + 5.2:
			continue
		if i % 4 == 2:
			var wet := q.lerp(lip[i], 0.75)
			_reeds(p.buf("Planting"), p.at(wet.x, wet.y, p.water - 0.1), p.rng)
		if p.rng.randf() < 0.22:
			continue
		var out := q.lerp(lip[i], p.rng.randf_range(-0.35, 0.3))
		var big := p.rng.randf_range(0.7, 1.5)
		p.rock(p.at(out.x, out.y, p.water - 0.05), Vector3(big * p.rng.randf_range(0.8, 1.3), big * p.rng.randf_range(0.6, 1.2), big))

	# paved paths: from the garden's gate to the stepping stones, and from the footbridge
	# towards the moon gate's wall
	_path(p, [Vector2(-2.0, WALL_SOUTH - 1.6), Vector2(-2.0, 44.5), Vector2(-16.0, 45.0), Vector2(-29.0, 44.0), Vector2(-29.0, 40.0)])
	_path(p, [Vector2(-22.5, -48.2), Vector2(-22.5, -56.0), Vector2(-38.0, -58.5), Vector2(-50.0, -54.0)])


# A clump of reeds standing in the shallows at `pos`.
static func _reeds(b: ToonBuf, pos: Vector3, rng: RandomNumberGenerator) -> void:
	for k in 7:
		var a := rng.randf() * TAU
		var foot := pos + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.0, 0.7)
		var side := Vector3(-sin(a), 0.0, cos(a)) * 0.09
		var tip := foot + Vector3(cos(a) * rng.randf_range(0.1, 0.7), rng.randf_range(1.5, 2.7), sin(a) * rng.randf_range(0.1, 0.7))
		b.set_color(Pal.BAMBOO if k % 2 == 0 else Pal.FOLIAGE_LIGHT)
		b.tri(foot - side, foot + side, tip)


# A path of stone slabs through the points (u, v), just over the lawn.
static func _path(p: Plan, pts: Array[Vector2]) -> void:
	var b := p.buf("Lawns")
	var y := p.ground + 0.08
	var slab := 0
	for i in pts.size() - 1:
		var along := (pts[i + 1] - pts[i]).normalized()
		var across := along.orthogonal() * 1.3
		var n := maxi(1, roundi(pts[i].distance_to(pts[i + 1]) / 2.6))
		for k in n:
			# a segment starts under the end of the one before, so the corners are closed
			var a := pts[i].lerp(pts[i + 1], float(k) / n) - (along * 1.3 if k == 0 and i > 0 else Vector2.ZERO)
			var c := pts[i].lerp(pts[i + 1], float(k + 1) / n)
			b.set_color(Pal.STONE if slab % 2 == 0 else STONE_DARK)
			slab += 1
			b.quad(p.at(a.x - across.x, a.y - across.y, y), p.at(c.x - across.x, c.y - across.y, y),
					p.at(c.x + across.x, c.y + across.y, y), p.at(a.x + across.x, a.y + across.y, y), _L, _L + _D, _L, _L + _D)


# Catmull-Rom through `pts` (open: the two ends stay sharp), `sub` points to a span.
static func _smooth(pts: PackedVector2Array, sub: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n - 1:
		var before := pts[maxi(i - 1, 0)]
		var after := pts[mini(i + 2, n - 1)]
		for k in sub:
			out.append(pts[i].cubic_interpolate(pts[i + 1], before, after, float(k) / sub))
	out.append(pts[n - 1])
	return out


# ---------------------------------------------------------------------------
# the moon gate
# ---------------------------------------------------------------------------

static func _moon_gate(p: Plan) -> void:
	var b := p.buf("MoonGate")
	var g := p.gate
	var low := p.gate_ground
	var centre := Vector2(0.0, OPEN_HEIGHT)
	# the wall the opening is in: a stepped gable, wider and taller than the circle
	var outline := PackedVector2Array([Vector2(-GATE_HALF, low), Vector2(GATE_HALF, low), Vector2(GATE_HALF, GATE_SHOULDER),
			Vector2(GATE_CROWN_HALF, GATE_SHOULDER), Vector2(GATE_CROWN_HALF, GATE_TOP), Vector2(-GATE_CROWN_HALF, GATE_TOP),
			Vector2(-GATE_CROWN_HALF, GATE_SHOULDER), Vector2(-GATE_HALF, GATE_SHOULDER)])
	var half := GATE_THICK * 0.5
	b.set_color(WALL_WHITE)
	for i in range(1, outline.size()):
		var a := outline[i]
		var c := outline[(i + 1) % outline.size()]
		b.quad(g * Vector3(a.x, a.y, half), g * Vector3(c.x, c.y, half), g * Vector3(c.x, c.y, -half), g * Vector3(a.x, a.y, -half),
				_L, _L, _L, _L)
	# the face's own circle is hidden under the ring; both end where they meet the ground
	var r_face := OPEN_RADIUS + RING_WIDTH * 0.5
	var dip_face := asin(clampf((low - centre.y) / r_face, -1.0, 1.0))
	var dip_ring := asin(clampf((low - centre.y) / OPEN_RADIUS, -1.0, 1.0))
	for side in 2:
		# the west face (towards the cars that come) and the east face: x along the wall, +z out of it
		var face := g * Transform3D(Basis(Vector3.UP, PI * side), Vector3(0.0, 0.0, half if side == 0 else -half))
		b.set_glow(WALL_LIT, 1)
		_face_with_arc(b, face, outline, centre, r_face, dip_face, PI - dip_face, 30)
		b.set_color(Pal.STONE)
		_ring(b, face, centre, OPEN_RADIUS, OPEN_RADIUS + RING_WIDTH, RING_PROUD, half, dip_ring, PI - dip_ring, 30)
		# the name board over the opening: 月, moon
		var board_y := (OPEN_HEIGHT + OPEN_RADIUS + RING_WIDTH + GATE_TOP) * 0.5 + 0.05
		b.set_color(Pal.GOLD)
		b.box(face * _t(0.0, board_y, 0.07), Vector3(4.1, 3.5, 0.14), _L)
		b.set_color(Pal.WOOD_DARK)
		b.box(face * _t(0.0, board_y, 0.12), Vector3(3.6, 3.0, 0.14), _L)
		b.set_glow(Pal.GOLD_GLOW, 5)
		b.text("月", face * _t(0.0, board_y - 1.25, 0.25), 2.5, 0.22)
		# a pair of lanterns, each on its bracket
		for way: float in [-1.0, 1.0]:
			b.set_color(Pal.WOOD_DARK)
			b.box(face * _t(way * 14.4, 9.3, 1.1), Vector3(0.3, 0.3, 2.4), _L)
			_paper_lantern(b, face * _t(way * 14.4, 9.2, 1.95), 1.45, Pal.LANTERN_RED, 4)
	# a plinth of dark stone, so that what stands right beside the rails is dark
	b.set_color(STONE_DARK)
	for way: float in [-1.0, 1.0]:
		b.box(g * _t(way * 14.75, (low + PLINTH_TOP) * 0.5, 0.0), Vector3(4.5, PLINTH_TOP - low, GATE_THICK + 0.36), _L)
	# tiled copings with upturned ends: the raised middle, then the two shoulders
	_coping(b, g, -GATE_CROWN_HALF - 0.8, GATE_CROWN_HALF + 0.8, GATE_TOP, 1.6, 1.05, true, true, 1.05)
	_coping(b, g, GATE_CROWN_HALF, GATE_HALF + 0.8, GATE_SHOULDER, 1.4, 0.9, false, true, 1.05)
	_coping(b, g, -GATE_HALF - 0.8, -GATE_CROWN_HALF, GATE_SHOULDER, 1.4, 0.9, true, false, 1.05)

	# the lower walls that run on into the garden, with lattice windows
	for way: float in [-1.0, 1.0]:
		var length := SIDE_NORTH if way < 0.0 else SIDE_SOUTH
		var x0 := GATE_HALF
		var x1 := GATE_HALF + length
		var mid := way * (x0 + x1) * 0.5
		b.set_glow(WALL_LIT, 1)
		b.box(g * _t(mid, (low + SIDE_TOP) * 0.5, 0.0), Vector3(length, SIDE_TOP - low, SIDE_THICK), _L)
		b.set_color(STONE_DARK)
		b.box(g * _t(mid, (low + PLINTH_TOP) * 0.5, 0.0), Vector3(length, PLINTH_TOP - low, SIDE_THICK + 0.3), _L)
		b.box(g * _t(way * (x1 + 0.5), (low + SIDE_TOP + 0.5) * 0.5, 0.0), Vector3(1.5, SIDE_TOP + 0.5 - low, 1.5), _L)
		b.set_color(Pal.JADE_ROOF)
		b.cone(g * _t(way * (x1 + 0.5), SIDE_TOP + 1.0, 0.0, 45.0), 1.45, 1.0, 4, _L, true)
		_coping(b, g, minf(way * x0, way * x1), maxf(way * x0, way * x1), SIDE_TOP, 1.05, 0.65, false, false, 1.4)
		for side in 2:
			var face := g * Transform3D(Basis(Vector3.UP, PI * side), Vector3(0.0, 0.0, SIDE_THICK * 0.5 if side == 0 else -SIDE_THICK * 0.5))
			var x := x0 + 3.9
			var k := 0
			while x < x1 - 2.2:
				# the east face's own x runs the other way
				_lattice_window(b, face * _t(way * x * (1.0 if side == 0 else -1.0), 3.0, 0.0), 2.3, (k + (0 if way < 0.0 else 2)) % 4)
				x += 6.4
				k += 1


# A flat wall face with a round hole: the part of `outline` (a polygon in the XY plane
# of xf that every ray from `centre` leaves once) outside the circle, between the
# angles a0 and a1 of the circle, where the outline is on the circle.
static func _face_with_arc(b: ToonBuf, xf: Transform3D, outline: PackedVector2Array, centre: Vector2, radius: float,
		a0: float, a1: float, steps: int) -> void:
	var angles: Array[float] = []
	for i in steps + 1:
		angles.append(lerpf(a0, a1, float(i) / steps))
	# a ray through every corner of the outline, so that the outline between two rays is straight
	for q in outline:
		var a := (q - centre).angle()
		if a < a0:
			a += TAU
		if a > a0 + 0.001 and a < a1 - 0.001:
			angles.append(a)
	angles.sort()
	var last_in := Vector3.ZERO
	var last_out := Vector3.ZERO
	var last_angle := -INF
	for a in angles:
		if a - last_angle < 1.0e-4:
			continue
		var dir := Vector2.from_angle(a)
		var hit := _ray_hit(centre, dir, outline)
		var q_in := centre + dir * radius
		var q_out := centre + dir * maxf(hit, radius)
		var p_in := xf * Vector3(q_in.x, q_in.y, 0.0)
		var p_out := xf * Vector3(q_out.x, q_out.y, 0.0)
		if last_angle > -INF:
			b.quad(last_in, p_in, p_out, last_out, 0.0, 0.0, _L, 0.0)
		last_in = p_in
		last_out = p_out
		last_angle = a


# Distance along the ray from `from` in direction `dir` to the polygon's outline.
static func _ray_hit(from: Vector2, dir: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var a := poly[i]
		var e := poly[(i + 1) % poly.size()] - a
		var denom := dir.cross(e)
		if absf(denom) < 1.0e-9:
			continue
		var dist := (a - from).cross(e) / denom
		var along := (a - from).cross(dir) / denom
		if dist > 1.0e-6 and along > -1.0e-5 and along < 1.0 + 1.0e-5:
			best = minf(best, dist)
	return best


# A ring of stone round a round opening: its face `proud` in front of the wall face (the
# XY plane of xf), its rim back to the wall, and the reveal of the opening from the
# ring's face to `depth` behind the wall face. The opening is a polygon that keeps
# `apothem` clear all round.
static func _ring(b: ToonBuf, xf: Transform3D, centre: Vector2, apothem: float, r_out: float, proud: float, depth: float,
		a0: float, a1: float, steps: int) -> void:
	var r_in := apothem / cos((a1 - a0) / steps * 0.5)
	for i in steps:
		var d0 := Vector2.from_angle(lerpf(a0, a1, float(i) / steps))
		var d1 := Vector2.from_angle(lerpf(a0, a1, float(i + 1) / steps))
		var i0 := centre + d0 * r_in
		var i1 := centre + d1 * r_in
		var o0 := centre + d0 * r_out
		var o1 := centre + d1 * r_out
		b.quad(xf * Vector3(i0.x, i0.y, proud), xf * Vector3(i1.x, i1.y, proud), xf * Vector3(o1.x, o1.y, proud), xf * Vector3(o0.x, o0.y, proud),
				_L, _L, _L, _L)
		b.quad(xf * Vector3(o0.x, o0.y, proud), xf * Vector3(o1.x, o1.y, proud), xf * Vector3(o1.x, o1.y, 0.0), xf * Vector3(o0.x, o0.y, 0.0),
				_L, 0.0, 0.0, 0.0)
		b.quad(xf * Vector3(i0.x, i0.y, proud), xf * Vector3(i1.x, i1.y, proud), xf * Vector3(i1.x, i1.y, -depth), xf * Vector3(i0.x, i0.y, -depth),
				_L, 0.0, 0.0, 0.0)


# A coping of jade tiles along the X of xf from x0 to x1, its eaves at height y and
# `reach` to either side, its ridge `rise` higher. tip0 / tip1: the ridge sweeps up
# beyond that end. `tile` is the spacing of the tile joints (they fade with distance).
static func _coping(b: ToonBuf, xf: Transform3D, x0: float, x1: float, y: float, reach: float, rise: float,
		tip0: bool, tip1: bool, tile: float) -> void:
	var n := maxi(1, roundi((x1 - x0) / tile))
	var eave := y - 0.05
	b.set_color(Pal.JADE_ROOF)
	for i in n:
		var xa := lerpf(x0, x1, float(i) / n)
		var xb := lerpf(x0, x1, float(i + 1) / n)
		for way: float in [-1.0, 1.0]:
			b.quad(xf * Vector3(xa, eave, way * reach), xf * Vector3(xb, eave, way * reach), xf * Vector3(xb, y + rise, 0.0), xf * Vector3(xa, y + rise, 0.0),
					_E, _L + _D if i < n - 1 else _L, 0.0, _L + _D if i > 0 else _L)
	b.set_color(JADE_DARK)
	for x: float in [x0, x1]:
		b.tri(xf * Vector3(x, eave, -reach), xf * Vector3(x, eave, reach), xf * Vector3(x, y + rise, 0.0), _L, _L, _L)
	b.quad(xf * Vector3(x0, eave, -reach), xf * Vector3(x1, eave, -reach), xf * Vector3(x1, eave, reach), xf * Vector3(x0, eave, reach))
	b.box(xf * _t((x0 + x1) * 0.5, y + rise + 0.1, 0.0), Vector3(x1 - x0 + 0.2, 0.34, 0.34), _L)
	# the upturned ends: a horn in the wall's plane
	var horn := PackedVector2Array([Vector2(-0.3, -0.07), Vector2(0.9, 0.0), Vector2(1.7, 0.42), Vector2(2.2, 1.2), Vector2(2.38, 2.0),
			Vector2(1.85, 1.22), Vector2(1.2, 0.72), Vector2(0.3, 0.42), Vector2(-0.3, 0.38)])
	if tip1:
		b.prism(xf * _t(x1, y + rise, 0.0), horn, 0.3, _L)
	if tip0:
		b.prism(xf * _t(x0, y + rise, 0.0, 180.0), horn, 0.3, _L)


# A lattice window on a wall face (xf: its middle, x along the wall, +z out of it): a
# stone surround, the light of the garden behind, and a lattice in one of four patterns.
static func _lattice_window(b: ToonBuf, xf: Transform3D, size: float, style: int) -> void:
	var h := size * 0.5
	b.set_color(STONE_DARK)
	b.box(xf * _t(0.0, 0.0, 0.02), Vector3(size + 0.5, size + 0.5, 0.2), _L)
	var sides: int = [4, 8, 12, 6][style]
	var r := h * 1.41421 if sides == 4 else h
	var pane := PackedVector3Array()
	for i in sides:
		var a := TAU * (i + 0.5) / sides
		pane.append(xf * Vector3(cos(a) * r, sin(a) * r, 0.14))
	b.set_glow(Pal.WINDOW_WARM, 2)
	b.poly(pane, _L)
	b.set_color(Pal.WOOD_DARK)
	var bars: Array[Vector2] = []          # pairs of end points
	match style:
		0:
			# a diagonal grid
			for c: float in [-0.66 * h, 0.0, 0.66 * h]:
				var y0 := maxf(-h, -h - c)
				var y1 := minf(h, h - c)
				bars.append_array([Vector2(y0 + c, y0), Vector2(y1 + c, y1), Vector2(-y0 - c, y0), Vector2(-y1 - c, y1)])
		1:
			# a diamond held by four spokes
			for k in 4:
				var d := Vector2.from_angle(TAU * k / 4.0)
				var e := Vector2.from_angle(TAU * (k + 1) / 4.0)
				bars.append_array([d * h * 0.5, e * h * 0.5, d * h * 0.5, d * h * 0.9])
		2:
			# a cross through a hexagon
			bars.append_array([Vector2(-h * 0.95, 0.0), Vector2(h * 0.95, 0.0), Vector2(0.0, -h * 0.95), Vector2(0.0, h * 0.95)])
			for k in 6:
				bars.append_array([Vector2.from_angle(TAU * k / 6.0) * h * 0.55, Vector2.from_angle(TAU * (k + 1) / 6.0) * h * 0.55])
		_:
			# three diameters and a triangle
			for k in 3:
				var d := Vector2.from_angle(PI / 6.0 + PI * k / 3.0)
				bars.append_array([d * h * 0.86, -d * h * 0.86])
				bars.append_array([Vector2.from_angle(TAU * k / 3.0 + PI / 2.0) * h * 0.5, Vector2.from_angle(TAU * (k + 1) / 3.0 + PI / 2.0) * h * 0.5])
	@warning_ignore("integer_division")
	for k in bars.size() / 2:
		_bar(b, xf, bars[k * 2], bars[k * 2 + 1], 0.12, 0.17)


# A flat bar from a to c in the XY plane of xf, lifted by z, with no outline.
static func _bar(b: ToonBuf, xf: Transform3D, a: Vector2, c: Vector2, width: float, z: float) -> void:
	var across := (c - a).normalized().orthogonal() * width * 0.5
	b.quad(xf * Vector3(a.x - across.x, a.y - across.y, z), xf * Vector3(c.x - across.x, c.y - across.y, z),
			xf * Vector3(c.x + across.x, c.y + across.y, z), xf * Vector3(a.x + across.x, a.y + across.y, z))


# A round paper lantern hanging from the origin of xf: a glowing skin of radius r, dark
# caps, a tassel.
static func _paper_lantern(b: ToonBuf, xf: Transform3D, r: float, skin: Color, level: int) -> void:
	b.set_glow(skin, level)
	b.lathe(xf * _t(0.0, -r * 1.2, 0.0), PackedVector2Array([Vector2(r * 0.42, -r * 0.92), Vector2(r * 0.86, -r * 0.55), Vector2(r, 0.0),
			Vector2(r * 0.86, r * 0.55), Vector2(r * 0.42, r * 0.92)]), 6, _L, false, 15.0)
	b.set_color(Pal.WOOD_DARK)
	b.cylinder(xf * _t(0.0, -r * 0.2, 0.0), r * 0.44, r * 0.2, 6, _L, false)
	b.cylinder(xf * _t(0.0, -r * 2.2, 0.0), r * 0.44, r * 0.2, 6, _L, false)
	b.set_color(Pal.GOLD)
	b.box(xf * _t(0.0, -r * 2.75, 0.0), Vector3(r * 0.14, r * 0.9, r * 0.14), 0.0)


# ---------------------------------------------------------------------------
# the Koi Bridge and the pond
# ---------------------------------------------------------------------------

# What holds the bridge's deck: stone piers with pointed noses that show beyond the
# deck's edges, and an abutment under each bridge head. All of it below the deck.
static func _bridge_piers(p: Plan) -> void:
	var b := p.buf("Pond")
	var t := p.track
	var nose := PackedVector2Array([Vector2(-7.7, 0.0), Vector2(-6.6, -0.8), Vector2(6.6, -0.8), Vector2(7.7, 0.0),
			Vector2(6.6, 0.8), Vector2(-6.6, 0.8)])
	var low := p.water - 0.5
	b.set_color(Pal.STONE)
	for i in range(1, 6):
		var s := lerpf(p.s_in, p.s_out, i / 6.0)
		var top := TaipeiKit.road_y(t, s) - p.pond.origin.y - 0.56
		# the prism's outline lies flat: its x across the road, its y along it, its depth upward
		var flat := p.at_xf(s - p.s_mid, 0.0, (low + top) * 0.5) * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO)
		b.prism(flat, nose, top - low, _L)
	b.set_color(STONE_DARK)
	for way: float in [-1.0, 1.0]:
		var u := way * (p.s_out - p.s_mid + HEAD + 1.2)
		b.box(p.at_xf(u, 0.0, (low + p.ground + 0.06) * 0.5), Vector3(BANK * 2.0, p.ground + 0.06 - low, 2.6), _L)


static func _island(p: Plan) -> void:
	var b := p.buf("Pond")
	# the island: a stone skirt out of the water, a cap of lawn
	var top := p.water + 0.62
	var mound := p.at_xf(ISLAND.x, ISLAND.y, p.water, 20.0) * Transform3D(Basis.from_scale(Vector3(1.1, 1.0, 0.92)), Vector3.ZERO)
	b.set_color(STONE_DARK)
	b.lathe(mound, PackedVector2Array([Vector2(ISLAND_RADIUS + 0.9, -0.5), Vector2(ISLAND_RADIUS, 0.3), Vector2(ISLAND_RADIUS - 0.9, 0.56)]),
			14, _L, false, 40.0, false)
	b.set_color(LAWN_LIGHT)
	b.lathe(mound, PackedVector2Array([Vector2(ISLAND_RADIUS - 0.9, 0.56), Vector2(0.0, 0.62)]), 14, 0.0, false, 40.0, false)
	for k in 9:
		var a := TAU * (k + p.rng.randf() * 0.6) / 9.0
		var q := ISLAND + Vector2.from_angle(a) * (ISLAND_RADIUS + p.rng.randf_range(-0.4, 0.5))
		var big := p.rng.randf_range(0.7, 1.3)
		p.rock(p.at(q.x, q.y, p.water), Vector3(big, big * p.rng.randf_range(0.7, 1.3), big * p.rng.randf_range(0.8, 1.2)))
	p.plant("Pines", p.at(ISLAND.x + 6.0, ISLAND.y - 3.2, top - 0.1), 1.0)
	p.plant("Pines", p.at(ISLAND.x + 6.4, ISLAND.y + 2.4, top - 0.1), 0.8)
	p.plant("Cherries", p.at(ISLAND.x - 0.5, ISLAND.y - 7.2, top - 0.1), 0.85, BLOSSOM_LIGHT)
	p.lantern(p.at(ISLAND.x - 0.5, ISLAND.y + 7.4, top - 0.05))
	# the pavilion, one open side towards the cars on the bridge
	_pavilion(p.buf("Pavilion"), p.at_xf(ISLAND.x, ISLAND.y, top - 0.05, 41.0))

	# the nine-turn bridge: a low deck of boards from the island to the north shore
	var deck := p.water + 0.5
	for i in ZIGZAG.size() - 1:
		var a := ZIGZAG[i]
		var c := ZIGZAG[i + 1]
		var mid := (a + c) * 0.5
		var length := a.distance_to(c)
		# the frame's x runs along the stretch (stretches run along u or along v)
		var along := p.at_xf(mid.x, mid.y, 0.0, 90.0 if absf(c.x - a.x) > absf(c.y - a.y) else 0.0)
		b.set_color(Pal.WOOD)
		b.box(along * _t(0.0, deck - 0.1, 0.0), Vector3(length + 2.2, 0.2, 2.2), _L)
		b.set_color(Pal.VERMILION)
		for way: float in [-1.0, 1.0]:
			var z := way * 1.02
			var x0 := -length * 0.5 + 1.25
			var x1 := length * 0.5 - 1.25
			# a rail as a low red panel, and a post with a gold cap at each end of it
			b.quad(along * Vector3(x0, deck + 0.25, z), along * Vector3(x1, deck + 0.25, z), along * Vector3(x1, deck + 0.78, z), along * Vector3(x0, deck + 0.78, z),
					_L, 0.0, _L, 0.0)
			for x: float in [x0, x1]:
				b.set_color(Pal.VERMILION)
				b.box(along * _t(x, deck + 0.5, z), Vector3(0.18, 1.0, 0.18), _L)
			b.set_color(Pal.GOLD)
			b.box(along * _t(x0, deck + 1.08, z), Vector3(0.26, 0.16, 0.26), 0.0)
			b.box(along * _t(x1, deck + 1.08, z), Vector3(0.26, 0.16, 0.26), 0.0)
			b.set_color(Pal.VERMILION)
		b.set_color(STONE_DARK)
		b.box(p.at_xf(a.x, a.y, deck - 0.75), Vector3(0.8, 1.1, 0.8), _L)
	p.lantern(p.at(ZIGZAG[ZIGZAG.size() - 1].x + 2.6, ZIGZAG[ZIGZAG.size() - 1].y - 1.6, p.ground))


# A hexagonal pavilion: stone steps, six red columns, a jade roof whose corners fly up,
# lit inside. xf: on the ground under its middle; the side along +Z carries the name board.
static func _pavilion(b: ToonBuf, xf: Transform3D) -> void:
	var ring := 3.6                    # the columns stand on a hexagon of this radius
	b.set_color(Pal.STONE)
	b.cylinder(xf * _t(0.0, 0.2, 0.0), 5.5, 0.4, 6, _L, true, true)
	b.cylinder(xf * _t(0.0, 0.55, 0.0), 4.7, 0.3, 6, _L, true, true)
	var floor_y := 0.7
	var beam_y := floor_y + 4.3
	for k in 6:
		var a := TAU * k / 6.0
		b.set_color(Pal.VERMILION)
		b.cylinder(xf * _t(cos(a) * ring, floor_y + 2.15, sin(a) * ring), 0.27, 4.3, 7, _L, false)
		b.set_color(Pal.GOLD)
		b.cylinder(xf * _t(cos(a) * ring, beam_y - 0.2, sin(a) * ring), 0.36, 0.3, 6, _L, false)
		# the beam to the next column, and a low seat rail on every side but the two open ones
		var mid := a + TAU / 12.0
		var side := xf * Transform3D(Basis(Vector3.UP, -(mid + PI * 0.5)), Vector3(cos(mid) * ring * 0.866, 0.0, sin(mid) * ring * 0.866))
		b.set_color(Pal.DEEP_RED)
		b.box(side * _t(0.0, beam_y + 0.25, 0.0), Vector3(ring + 0.3, 0.5, 0.36), _L)
		if k != 1 and k != 4:
			b.set_color(Pal.VERMILION)
			b.box(side * _t(0.0, floor_y + 0.75, 0.0), Vector3(ring - 0.5, 0.14, 0.14), _L)
			b.box(side * _t(0.0, floor_y + 0.38, 0.0), Vector3(ring - 0.5, 0.1, 0.1), 0.0)
	# the lit inside: a glowing ceiling, the light on the floor and a paper lantern between them
	b.set_glow(Pal.WINDOW_WARM, 2)
	b.cylinder(xf * _t(0.0, beam_y + 0.52, 0.0), ring + 0.5, 0.06, 6, 0.0, true)
	b.cylinder(xf * _t(0.0, floor_y + 0.03, 0.0), ring - 0.5, 0.04, 6, 0.0, true)
	_paper_lantern(b, xf * _t(0.0, beam_y + 0.2, 0.0), 0.8, Pal.PAPER_GLOW, 5)
	# the roof: rings of twelve points from the top down, corners and the middles of the
	# sides; the corners sweep out and up, the middles sag
	var reach := 6.5
	var rise := 3.3
	var base := beam_y + 0.5
	var steps: Array[float] = [0.13, 0.36, 0.62, 0.84, 1.0]
	var rings: Array[PackedVector3Array] = []
	for q in steps:
		var pts := PackedVector3Array()
		for k in 12:
			var a := TAU * k / 12.0
			var corner := k % 2 == 0
			var r := reach * q * (1.0 if corner else 0.83)
			var y := base + rise * (1.0 - q) * (1.0 - q) + (1.15 * q * q * q if corner else -0.3 * q * q)
			pts.append(xf * Vector3(cos(a) * r, y, sin(a) * r))
		rings.append(pts)
	b.set_color(Pal.JADE_ROOF)
	for j in rings.size() - 1:
		var eave := _E if j == rings.size() - 2 else 0.0
		for k in 12:
			var k2 := (k + 1) % 12
			b.quad(rings[j][k], rings[j][k2], rings[j + 1][k2], rings[j + 1][k], 0.0, _L if k2 % 2 == 0 else 0.0, eave, _L if k % 2 == 0 else 0.0)
	# gold hips down the corners and a finial
	b.set_color(Pal.GOLD)
	for k in 6:
		var hip := PackedVector3Array()
		for j in rings.size():
			hip.append(rings[j][k * 2] + Vector3(0.0, 0.07, 0.0))
		b.tube(hip, 0.13, 3, _L)
	b.lathe(xf * _t(0.0, base + rise * 0.72, 0.0), PackedVector2Array([Vector2(0.95, 0.0), Vector2(0.5, 0.3), Vector2(0.2, 0.6),
			Vector2(0.36, 0.95), Vector2(0.14, 1.3), Vector2(0.0, 2.2)]), 6, _L)
	# the name board under the eave of the side that faces the bridge: 水, water
	var front := ring * 0.866 + 0.4
	b.set_color(Pal.GOLD)
	b.box(xf * _t(0.0, beam_y - 0.75, front), Vector3(2.5, 2.3, 0.12), _L)
	b.set_color(Pal.WOOD_DARK)
	b.box(xf * _t(0.0, beam_y - 0.75, front + 0.05), Vector3(2.2, 2.0, 0.12), _L)
	b.set_glow(Pal.GOLD_GLOW, 5)
	b.text("水", xf * _t(0.0, beam_y - 1.55, front + 0.17), 1.6, 0.15)


static func _pond_life(p: Plan) -> void:
	var b := p.buf("Pond")
	var rng := p.rng
	# stepping stones across the south-west bay, from the south shore to the causeway
	var from := Vector2(-29.0, 37.6)
	var to := Vector2(-44.0, 15.6)
	var stones := PackedVector2Array()
	for i in 12:
		var q := from.lerp(to, (i + 0.5) / 12.0) + (to - from).normalized().orthogonal() * sin(i * 1.9) * 0.9
		stones.append(q)
		var r := 0.95 + 0.25 * fposmod(i * 0.37, 1.0)
		b.set_color(MOSS if i % 3 == 0 else Pal.STONE)
		b.lathe(p.at_xf(q.x, q.y, p.water - 0.3, i * 47.0), PackedVector2Array([Vector2(r * 1.1, 0.0), Vector2(r, 0.56), Vector2(0.0, 0.56)]),
				6, _L, false, 40.0, false)
	var zig := PackedVector2Array(ZIGZAG)

	# lotus in drifts, most of them where the bridge passes
	var taken := PackedVector2Array()
	var flowers: Array[Color] = [Pal.BLOSSOM, BLOSSOM_LIGHT, Color("#d8c9c2"), BLOSSOM_DEEP]
	for centre: Vector2 in [Vector2(-42.0, -22.0), Vector2(-3.0, -16.5), Vector2(29.0, -16.0), Vector2(41.0, -29.0), Vector2(-7.0, -39.0),
			Vector2(-37.0, 19.5), Vector2(11.0, 16.5), Vector2(28.0, 23.0), Vector2(45.0, 24.0), Vector2(1.0, 30.0), Vector2(-21.0, 35.0)]:
		var placed := 0
		var tries := 0
		while placed < 4 and tries < 60:
			tries += 1
			var q := centre + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 6.0)
			if not _free_water(p, q, 2.3, taken, 3.0, stones, zig):
				continue
			taken.append(q)
			placed += 1
			p.put("Lotus", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.0, 1.6)),
					p.at(q.x, q.y, p.water)), flowers[rng.randi() % flowers.size()])
	# lanterns afloat, thicker towards the bridge
	var glows: Array[Color] = [Pal.PAPER_GLOW, Pal.LANTERN_ORANGE, Pal.PAPER_GLOW, Pal.GOLD_GLOW]
	var afloat := 0
	var attempts := 0
	while afloat < 56 and attempts < 3000:
		attempts += 1
		var q := Vector2(rng.randf_range(-52.0, 60.0), rng.randf_range(-47.0, 41.0))
		if rng.randf() > lerpf(1.0, 0.2, clampf((absf(q.y) - 10.0) / 28.0, 0.0, 1.0)):
			continue
		if not _free_water(p, q, 1.2, taken, 2.2, stones, zig):
			continue
		taken.append(q)
		afloat += 1
		p.put("FloatLanterns", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.85, 1.25)),
				p.at(q.x, q.y, p.water)), glows[rng.randi() % glows.size()], rng.randf())
	# a few koi that keep to the piers
	for i in 6:
		var u := lerpf(-23.0, 29.0, i / 5.0) + rng.randf_range(-2.0, 2.0)
		var v := (10.5 if i % 2 == 0 else -10.2) + rng.randf_range(-0.6, 1.4) * (1.0 if i % 2 == 0 else -1.0)
		_koi(b, p.at_xf(u, v, p.water + 0.05, rng.randf_range(60.0, 120.0) * (1.0 if i % 2 == 0 else -1.0)), rng.randf_range(2.2, 3.0), i, i % 3 == 0)


# True if a thing of radius `room` can float at q: open water, clear of the road above,
# the island, the stepping stones, the footbridge, the koi and what is already there.
static func _free_water(p: Plan, q: Vector2, room: float, taken: PackedVector2Array, apart: float,
		stones: PackedVector2Array, zig: PackedVector2Array) -> bool:
	if absf(q.y) < p.road_half(q.x) + TaipeiKit.CORRIDOR_SIDE + room + 0.4:
		return false
	if not p.in_pond(q, room + 1.2):
		return false
	if q.distance_to(ISLAND) < ISLAND_RADIUS + 1.6 + room:
		return false
	if q.distance_to(KOI_NORTH) < KOI_RADIUS + 1.6 + room or q.distance_to(KOI_SOUTH) < KOI_RADIUS + 1.6 + room:
		return false
	for other in taken:
		if q.distance_to(other) < apart:
			return false
	for stone in stones:
		if q.distance_to(stone) < 1.6 + room:
			return false
	for i in zig.size() - 1:
		if q.distance_to(Geometry2D.get_closest_point_to_segment(q, zig[i], zig[i + 1])) < 1.6 + room:
			return false
	return true


# One koi seen from above, flat on xf's XZ plane with its nose along +X: head, two
# lengths of body, a forked tail and two fins. `pattern` picks the colours; `lit` makes
# the orange glow so that the fish reads at night.
static func _koi(b: ToonBuf, xf: Transform3D, length: float, pattern: int, lit: bool) -> void:
	var white := Pal.KERB_WHITE
	var parts: Array[bool]             # head, shoulders, back, tail, fins: orange (true) or white
	match pattern % 4:
		0:
			parts = [true, true, true, true, true]
		1:
			parts = [true, false, true, false, false]
		2:
			parts = [false, true, false, true, false]
		_:
			parts = [false, false, true, true, true]
	var pts: Array[Vector3] = []
	for q: Vector2 in [Vector2(0.5, 0.0), Vector2(0.3, 0.13), Vector2(0.3, -0.13), Vector2(0.04, 0.155), Vector2(0.04, -0.155),
			Vector2(-0.24, 0.07), Vector2(-0.24, -0.07), Vector2(-0.5, 0.19), Vector2(-0.5, -0.19), Vector2(-0.4, 0.0),
			Vector2(0.22, 0.14), Vector2(0.06, 0.31), Vector2(0.1, 0.15), Vector2(0.22, -0.14), Vector2(0.06, -0.31), Vector2(0.1, -0.15)]:
		pts.append(xf * Vector3(q.x * length, 0.0, q.y * length))
	for part in 5:
		if not parts[part]:
			b.set_color(white)
		elif lit:
			b.set_glow(Pal.LANTERN_ORANGE, 3)
		else:
			b.set_color(Pal.LANTERN_ORANGE)
		match part:
			0:
				b.tri(pts[0], pts[1], pts[2], _L, 0.0, _L)
			1:
				b.quad(pts[1], pts[3], pts[4], pts[2], _L, 0.0, _L, 0.0)
			2:
				b.quad(pts[3], pts[5], pts[6], pts[4], _L, 0.0, _L, 0.0)
			3:
				b.tri(pts[5], pts[7], pts[9], _L, _L, 0.0)
				b.tri(pts[6], pts[9], pts[8], 0.0, _L, _L)
				b.tri(pts[5], pts[9], pts[6])
			_:
				b.tri(pts[10], pts[11], pts[12], _L, _L, 0.0)
				b.tri(pts[13], pts[15], pts[14], 0.0, _L, _L)


# A school of `count` koi on circles round the origin, each heading along its circle.
static func _koi_school_mesh(rng: RandomNumberGenerator, count: int) -> ArrayMesh:
	var b := ToonBuf.new()
	for i in count:
		var a := TAU * (i + rng.randf_range(-0.25, 0.25)) / count
		var r := rng.randf_range(4.2, KOI_RADIUS - 1.4)
		# a koi that the node's turning carries forward: its nose along (sin a, 0, -cos a)
		var xf := Transform3D(Basis(Vector3.UP, PI * 0.5 - a + rng.randf_range(-0.2, 0.2)), Vector3(cos(a) * r, 0.0, sin(a) * r))
		_koi(b, xf, rng.randf_range(2.2, 3.1), i, i % 3 == 0)
	return b.to_mesh()


static func _shore_planting(p: Plan) -> void:
	var b := p.buf("Planting")
	# weeping willows on the shore, leaning over the water
	for q: Vector2 in [Vector2(-49.5, -42.0), Vector2(-20.0, -50.5), Vector2(14.0, -50.0), Vector2(48.5, -41.0),
			Vector2(40.5, 43.0), Vector2(3.5, 39.5), Vector2(-31.0, 44.0), Vector2(-53.5, 29.5)]:
		# a frame's +Z is (v, -u): turn it towards the middle of the pond
		var lean := rad_to_deg(atan2(-q.y, q.x))
		_willow(b, p.at_xf(q.x, q.y, p.ground, lean), p.rng.randf_range(0.95, 1.2))
	for q: Vector2 in [Vector2(-30.0, -54.5), Vector2(36.0, -52.0), Vector2(-9.0, 45.5), Vector2(64.0, 41.0)]:
		p.plant("Cherries", p.at(q.x, q.y, p.ground), p.rng.randf_range(1.0, 1.25), [Pal.BLOSSOM, BLOSSOM_LIGHT][p.rng.randi() % 2])
	for q: Vector2 in [Vector2(-45.0, -62.0), Vector2(-8.0, -67.0), Vector2(26.0, -63.0), Vector2(51.0, -57.0), Vector2(22.0, 46.0)]:
		p.plant("Pines", p.at(q.x, q.y, p.ground), p.rng.randf_range(1.1, 1.5))
	# stone lanterns at the four corners of the bridge, where the rails end
	var head := p.s_out - p.s_mid + 4.6
	for i in 4:
		p.lantern(p.at(head if i < 2 else -head, (p.road_half(head) + 5.6) * (1.0 if i % 2 == 0 else -1.0), p.ground), 1.3)
	# bamboo and bushes where the moon gate's walls end
	var gate_u := -(p.pond.affine_inverse() * p.gate.origin).z
	for way: float in [-1.0, 1.0]:
		var end := way * (GATE_HALF + (SIDE_NORTH if way < 0.0 else SIDE_SOUTH) + 2.5)
		for i in 7:
			p.bamboo(p.at(gate_u + p.rng.randf_range(-3.2, 3.2), end + way * p.rng.randf_range(-0.5, 4.5), p.ground))
		b.set_color(Pal.FOLIAGE_DARK)
		b.sphere(p.at_xf(gate_u - 2.4, end - way * 1.5, p.ground + 0.6) * Transform3D(Basis.from_scale(Vector3(1.5, 1.0, 1.5)), Vector3.ZERO), 1.0, 3, 6)
		b.set_color(BLOSSOM_DEEP)
		b.sphere(p.at_xf(gate_u + 2.8, end - way * 0.8, p.ground + 0.5) * Transform3D(Basis.from_scale(Vector3(1.3, 0.9, 1.3)), Vector3.ZERO), 1.0, 3, 6)


# A weeping willow: a leaning trunk, a shallow crown, and fronds that hang from its rim
# to different lengths over a darker curtain. xf: its foot; it leans along +Z.
static func _willow(b: ToonBuf, xf: Transform3D, size: float) -> void:
	var w := xf * Transform3D(Basis.from_scale(Vector3.ONE * size), Vector3.ZERO)
	b.set_color(Pal.WOOD_DARK)
	b.tube(PackedVector3Array([w * Vector3(0.0, -0.3, 0.0), w * Vector3(0.1, 1.9, 0.5), w * Vector3(0.0, 3.7, 1.3), w * Vector3(-0.1, 5.4, 1.9)]),
			0.36 * size, 5, _L)
	var crown := w * _t(0.0, 0.0, 1.9)
	b.set_color(WILLOW)
	b.lathe(crown, PackedVector2Array([Vector2(0.4, 7.5), Vector2(2.4, 7.05), Vector2(3.7, 6.0), Vector2(4.2, 4.6)]), 10, _L, false, 40.0, false)
	var drops: Array[float] = [1.3, 2.5, 1.7, 3.0, 1.5]
	for k in 10:
		var a0 := TAU * (k + 0.06) / 10.0
		var a1 := TAU * (k + 0.94) / 10.0
		var am := (a0 + a1) * 0.5
		var drop := drops[k % 5]
		var waist := (4.6 + drop) * 0.5
		b.set_color(WILLOW if k % 2 == 0 else Pal.FOLIAGE_LIGHT)
		var m0 := crown * Vector3(cos(lerpf(a0, am, 0.3)) * 4.35, waist, sin(lerpf(a0, am, 0.3)) * 4.35)
		var m1 := crown * Vector3(cos(lerpf(a1, am, 0.3)) * 4.35, waist, sin(lerpf(a1, am, 0.3)) * 4.35)
		b.quad(crown * Vector3(cos(a0) * 4.2, 4.6, sin(a0) * 4.2), crown * Vector3(cos(a1) * 4.2, 4.6, sin(a1) * 4.2), m1, m0, 0.0, _E, 0.0, _E)
		b.tri(m0, m1, crown * Vector3(cos(am) * 4.3, drop, sin(am) * 4.3), 0.0, _E, _E)
	b.set_color(Pal.FOLIAGE)
	b.lathe(crown * _t(0.0, 0.0, 0.0, 18.0), PackedVector2Array([Vector2(3.5, 5.4), Vector2(3.6, 3.6), Vector2(3.2, 2.3)]), 10, _L, true, 40.0, false)


# ---------------------------------------------------------------------------
# beyond the pond: the bamboo walk, the tea house, the outer walls
# ---------------------------------------------------------------------------

static func _east_end(p: Plan) -> void:
	var b := p.buf("TeaHouse")
	var rng := p.rng
	# the bamboo walk, north of the road: a paved path between two rows of bamboo
	var walk_v := -(p.road_half(60.0) + 11.0)
	var u0 := 56.5
	var u1 := p.u_east - 3.0
	var slabs := int((u1 - u0) / 3.0)
	for i in slabs:
		var ua := u0 + i * 3.0
		b.set_color(Pal.STONE if i % 2 == 0 else STONE_DARK)
		b.quad(p.at(ua, walk_v - 1.4, p.ground + 0.1), p.at(ua + 3.0, walk_v - 1.4, p.ground + 0.1),
				p.at(ua + 3.0, walk_v + 1.4, p.ground + 0.1), p.at(ua, walk_v + 1.4, p.ground + 0.1), _L, _L + _D, _L, _L + _D)
	var u := u0 + 0.6
	while u < u1 - 0.4:
		for way: float in [-1.0, 1.0]:
			p.bamboo(p.at(u + rng.randf_range(-0.4, 0.4), walk_v + way * (4.4 + rng.randf_range(-0.5, 0.5)), p.ground))
		u += 1.45
	for q: float in [u0 + 3.0, (u0 + u1) * 0.5, u1 - 2.0]:
		p.lantern(p.at(q, walk_v + 2.4, p.ground), 1.0)

	# the tea house, south of the road at the pond's far corner, its front to the water
	var house := p.at_xf(74.0, 27.5, p.ground, -22.0)
	_tea_house(b, house)
	p.lantern(house * Vector3(-4.6, 0.0, 7.2), 1.0)
	p.lantern(house * Vector3(4.6, 0.0, 7.2), 1.0)
	for q: Vector2 in [Vector2(81.5, 37.5), Vector2(82.5, 16.5)]:
		p.plant("Pines", p.at(q.x, q.y, p.ground), rng.randf_range(1.1, 1.4))
	p.plant("Cherries", p.at(76.0, 17.5, p.ground), 1.0, BLOSSOM_LIGHT)
	p.lantern(p.at(70.5, p.road_half(70.5) + 6.2, p.ground), 1.2)
	for i in 6:
		p.bamboo(p.at(82.0 + rng.randf_range(-2.2, 2.2), 27.0 + rng.randf_range(-4.0, 4.0), p.ground))
	# its sign beside the road: 茶, tea
	_lantern_sign(b, p.at_xf(63.5, p.road_half(63.5) + 6.6, p.ground, 0.0), 3.0, "茶", 2.3, Pal.PAPER_GLOW)


# A tea house. xf: on the ground under its middle; the front along +Z, the ridge along X.
static func _tea_house(b: ToonBuf, xf: Transform3D) -> void:
	b.set_color(Pal.STONE)
	b.box(xf * _t(0.0, 0.25, 0.3), Vector3(13.2, 0.5, 9.0), _L)
	b.set_color(Pal.CREAM_WALL)
	b.box(xf * _t(0.0, 2.2, 0.0), Vector3(11.0, 3.4, 6.4), _L)
	# the timber frame of the front
	b.set_color(Pal.WOOD_DARK)
	for x: float in [-5.5, -1.85, 1.85, 5.5]:
		b.box(xf * _t(x, 2.2, 3.22), Vector3(0.32, 3.4, 0.16), _L)
	b.box(xf * _t(0.0, 3.76, 3.22), Vector3(11.3, 0.3, 0.18), _L)
	# two lit windows and the door between them
	for way: float in [-1.0, 1.0]:
		b.set_glow(Pal.WINDOW_WARM, 3)
		b.box(xf * _t(way * 3.68, 2.25, 3.22), Vector3(2.9, 1.9, 0.08), _L)
		b.set_color(Pal.WOOD_DARK)
		for k in 3:
			b.box(xf * _t(way * 3.68 + (k - 1) * 0.73, 2.25, 3.28), Vector3(0.09, 1.9, 0.04), 0.0)
		b.box(xf * _t(way * 3.68, 2.25, 3.28), Vector3(2.9, 0.09, 0.04), 0.0)
	b.set_color(Pal.WOOD)
	b.box(xf * _t(0.0, 1.7, 3.22), Vector3(1.9, 2.4, 0.1), _L)
	b.set_glow(Pal.WINDOW_WARM, 3)
	b.box(xf * _t(0.0, 3.22, 3.22), Vector3(1.9, 0.44, 0.08), _L)
	# a round window in the wall that faces the road
	var disc := PackedVector3Array()
	for k in 12:
		var a := TAU * k / 12.0
		disc.append(xf * Vector3(-5.54, 2.3 + sin(a) * 1.15, cos(a) * 1.15))
	b.poly(disc, _L)
	b.set_color(Pal.WOOD_DARK)
	var wall := xf * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-5.54, 2.3, 0.0))
	_bar(b, wall, Vector2(-1.15, 0.0), Vector2(1.15, 0.0), 0.1, 0.03)
	_bar(b, wall, Vector2(0.0, -1.15), Vector2(0.0, 1.15), 0.1, 0.03)
	# the roof: a gable with a sagging slope and deep eaves over the front
	var top := PackedVector2Array()
	for i in 6:
		var q := i / 5.0
		top.append(Vector2(q * 5.2, 2.5 * (1.0 - q) * (1.0 - q) + 0.4 * q * q * q))
	var section := PackedVector2Array()
	for i in range(5, -1, -1):
		section.append(Vector2(-top[i].x, top[i].y))
	for i in range(1, 6):
		section.append(top[i])
	for i in range(5, 1, -1):
		section.append(Vector2(top[i].x, top[i].y - 0.3))
	for i in range(2, 6):
		section.append(Vector2(-top[i].x, top[i].y - 0.3))
	# the prism runs along the ridge: its outline across the house
	var across := xf * Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(0.0, 3.9, 0.0))
	b.set_color(Pal.JADE_ROOF)
	b.prism(across, section, 13.4, _L)
	b.set_color(Pal.GOLD)
	b.box(xf * _t(0.0, 3.9 + 2.5 + 0.1, 0.0), Vector3(13.8, 0.4, 0.5), _L)
	# paper lanterns under the front eave
	for x: float in [-4.9, 4.9]:
		_paper_lantern(b, xf * _t(x, 3.95, 4.6), 0.5, Pal.LANTERN_ORANGE, 4)


static func _outer_walls(p: Plan) -> void:
	var b := p.buf("Walls")
	var rng := p.rng
	var u0 := p.u_west + 2.0
	var u1 := p.u_east - 2.0
	var gate_u := -2.0
	var tones: Array[Color] = [Pal.FOLIAGE, Pal.FOLIAGE_DARK, Pal.FOLIAGE, Color("#2a7a52")]
	for side in 2:
		var v := WALL_NORTH if side == 0 else WALL_SOUTH
		# the wall's own frame: x east along it, z south across it
		var w := p.pond * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(v, 0.0, 0.0))
		b.set_color(WALL_WHITE)
		b.box(w * _t((u0 + u1) * 0.5, (p.ground + WALL_TOP) * 0.5, 0.0), Vector3(u1 - u0, WALL_TOP - p.ground, 0.7), _L)
		b.set_color(STONE_DARK)
		b.box(w * _t((u0 + u1) * 0.5, p.ground + 0.4, 0.0), Vector3(u1 - u0, 0.8, 0.96), _L)
		_coping(b, w, u0, u1, WALL_TOP, 0.95, 0.55, false, false, 6.0)
		var posts := int((u1 - u0) / 23.6)
		for i in posts + 1:
			var x := lerpf(u0, u1, float(i) / posts)
			b.set_color(STONE_DARK)
			b.box(w * _t(x, (p.ground + WALL_TOP + 0.75) * 0.5, 0.0), Vector3(1.2, WALL_TOP + 0.75 - p.ground, 1.2), _L)
			b.set_color(Pal.JADE_ROOF)
			b.cone(w * _t(x, WALL_TOP + 1.15, 0.0, 45.0), 1.2, 0.8, 4, _L, true)
		if side == 1:
			# the garden's gate, in the south wall: red doors under a tiled roof, towards the pond
			b.set_color(WALL_WHITE)
			b.box(w * _t(gate_u, (p.ground + 5.4) * 0.5, 0.0), Vector3(7.4, 5.4 - p.ground, 1.9), _L)
			b.set_color(Pal.DEEP_RED)
			b.box(w * _t(gate_u, p.ground + 2.15, -0.96), Vector3(4.3, 4.3, 0.1), _L)
			b.set_color(Pal.VERMILION)
			for way: float in [-1.0, 1.0]:
				b.box(w * _t(gate_u + way * 0.92, p.ground + 1.95, -1.02), Vector3(1.76, 3.9, 0.1), _L)
			b.set_color(Pal.GOLD)
			for way: float in [-1.0, 1.0]:
				b.box(w * _t(gate_u + way * 0.3, p.ground + 1.9, -1.1), Vector3(0.2, 0.2, 0.08), _L)
			_coping(b, w, gate_u - 4.6, gate_u + 4.6, 5.4, 1.9, 1.15, true, true, 1.15)
			for way: float in [-1.0, 1.0]:
				_paper_lantern(b, w * _t(gate_u + way * 3.0, 4.9, -1.5), 0.55, Pal.LANTERN_RED, 4)
		# mature trees behind the wall close the view
		var out := -1.0 if side == 0 else 1.0
		var count := 13 if side == 0 else 11
		# (a tree reaches 4.9 m from its trunk at size 1: no further than the zone's edge)
		var room := (p.v_south - v - 6.0) / 4.9 if side == 1 else 2.0
		for i in count:
			var x := lerpf(u0 + 7.0, u1 - 7.0, (i + 0.5) / count) + rng.randf_range(-3.0, 3.0)
			p.plant("Trees", p.at(x, v + out * 6.0, p.ground), minf(rng.randf_range(1.05, 1.35), room), tones[rng.randi() % tones.size()])
		if side == 0:
			for i in 7:
				var x := lerpf(u0 + 10.0, u1 - 10.0, (i + 0.5) / 7.0) + rng.randf_range(-6.0, 6.0)
				p.plant("Trees", p.at(x, v - 25.0 + rng.randf_range(-4.0, 4.0), p.ground), rng.randf_range(1.3, 1.6), tones[rng.randi() % tones.size()])


# ---------------------------------------------------------------------------
# signs
# ---------------------------------------------------------------------------

# An upright frame at `pos` whose +Z looks towards `look`.
static func _facing(pos: Vector3, look: Vector3) -> Transform3D:
	var dir := Vector3(pos.x - look.x, 0.0, pos.z - look.z)
	if dir.length_squared() < 1.0e-6:
		dir = Vector3.FORWARD
	return Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), pos)


# The garden's name on a board between two posts, under a small roof. xf: on the ground
# under the board's middle, +Z towards the reader; the board's lower edge is `low` up.
static func _name_board(b: ToonBuf, xf: Transform3D, low: float) -> void:
	var w := 9.4
	var h := 4.5
	var y := low + h * 0.5
	b.set_color(Pal.VERMILION)
	for way: float in [-1.0, 1.0]:
		b.cylinder(xf * _t(way * (w * 0.5 + 0.35), (low + h + 0.5) * 0.5 - 0.3, 0.0), 0.34, low + h + 1.1, 8)
	b.set_color(Pal.GOLD)
	b.box(xf * _t(0.0, y, 0.0), Vector3(w, h, 0.24), _L)
	b.set_color(Pal.WOOD_DARK)
	b.box(xf * _t(0.0, y, 0.07), Vector3(w - 0.5, h - 0.5, 0.24), _L)
	b.set_glow(Pal.GOLD_GLOW, 4)
	b.text("JADE", xf * _t(0.0, y + 0.3, 0.25), 1.45)
	b.text("GARDEN", xf * _t(0.0, y - 1.75, 0.25), 1.45)
	_coping(b, xf, -w * 0.5 - 1.1, w * 0.5 + 1.1, low + h + 0.25, 1.1, 0.75, true, true, 1.05)


# A paper lantern the size of a sign on a post: the characters of `text` from the top
# down, brushed on the two faces along Z. xf: on the ground; the box begins `low` up.
static func _lantern_sign(b: ToonBuf, xf: Transform3D, low: float, text: String, size: float, skin: Color) -> void:
	var n := text.length()
	var w := size * 1.3
	var h := size * (1.12 * n + 0.2)
	b.set_color(Pal.WOOD_DARK)
	b.box(xf * _t(0.0, low * 0.5, 0.0), Vector3(0.36, low, 0.36), _L)
	b.box(xf * _t(0.0, low + 0.1, 0.0), Vector3(w + 0.5, 0.2, w + 0.5), _L)
	b.box(xf * _t(0.0, low + h + 0.3, 0.0), Vector3(w + 0.5, 0.2, w + 0.5), _L)
	b.set_glow(skin, 3)
	b.box(xf * _t(0.0, low + 0.2 + h * 0.5, 0.0), Vector3(w, h, w), _L)
	b.set_color(Pal.JADE_ROOF)
	b.cone(xf * _t(0.0, low + h + 0.4 + 0.6, 0.0, 45.0), (w + 1.3) * 0.7071, 1.2, 4, _L, true)
	b.set_color(SIGN_INK)
	for side in 2:
		var face := xf * Transform3D(Basis(Vector3.UP, PI * side), Vector3.ZERO)
		for i in n:
			var base := low + 0.2 + h - size * (0.14 + 1.12 * i) - size
			b.text(text[i], face * _t(0.0, base, w * 0.5 + 0.05), size, size * 0.1)


# ---------------------------------------------------------------------------
# the meshes of the MultiMeshes (origin on the ground, +Y up)
# ---------------------------------------------------------------------------

# A cherry tree in blossom, about 7 m: the two white clouds take the instance's pink.
static func _cherry_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD_DARK)
	b.tube(PackedVector3Array([Vector3(0.0, -0.3, 0.0), Vector3(0.2, 1.5, 0.1), Vector3(-0.35, 2.9, 0.0), Vector3(0.2, 4.0, -0.2)]), 0.3, 5, _L)
	b.tube(PackedVector3Array([Vector3(-0.3, 2.7, 0.0), Vector3(-1.9, 3.8, 0.7)]), 0.16, 4, _L)
	b.tube(PackedVector3Array([Vector3(0.1, 3.3, -0.1), Vector3(1.8, 4.3, -0.9)]), 0.15, 4, _L)
	b.set_color(Color.WHITE)
	b.sphere(Transform3D(Basis.from_scale(Vector3(1.0, 0.68, 1.0)), Vector3(0.2, 5.0, -0.2)), 2.6, 4, 8)
	b.sphere(Transform3D(Basis.from_scale(Vector3(1.0, 0.7, 1.0)), Vector3(-2.3, 4.2, 1.0)), 1.7, 4, 7)
	b.set_color(BLOSSOM_DEEP)
	b.sphere(Transform3D(Basis.from_scale(Vector3(1.0, 0.7, 1.0)), Vector3(2.3, 4.6, -1.2)), 1.6, 4, 7)
	return b.to_mesh()


# A pine, about 8 m: three tiers.
static func _pine_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD_DARK)
	b.cylinder(_t(0.0, 0.95, 0.0), 0.28, 2.5, 6, _L, false)
	b.set_color(Pal.FOLIAGE_DARK)
	b.cone(_t(0.0, 3.3, 0.0), 2.6, 3.0, 7)
	b.set_color(Pal.FOLIAGE)
	b.cone(_t(0.0, 5.1, 0.0, 25.0), 2.0, 2.7, 7)
	b.set_color(Pal.FOLIAGE_DARK)
	b.cone(_t(0.0, 6.8, 0.0, 50.0), 1.4, 2.5, 7)
	return b.to_mesh()


# A mature tree, about 11 m: the big crown takes the instance's green.
static func _tree_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD_DARK)
	b.frustum(_t(0.0, 2.1, 0.0), 0.6, 0.38, 4.8, 6, _L, false)
	b.set_color(Color.WHITE)
	b.sphere(_t(0.0, 7.0, 0.0), 4.2, 4, 8)
	b.set_color(Pal.FOLIAGE_DARK)
	b.sphere(_t(-2.2, 5.6, -0.8, 30.0), 2.5, 4, 7)
	return b.to_mesh()


# A stalk of bamboo, about 11 m: five lengths with a knot between them, leaves at the top.
static func _bamboo_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.BAMBOO)
	var stalk := PackedVector2Array()
	for j in 6:
		stalk.append(Vector2(0.15 - 0.013 * j, j * 2.2))
	b.lathe(Transform3D.IDENTITY, stalk, 4, _L, false, 0.0, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for l in 9:
		b.set_color(Pal.FOLIAGE_LIGHT if l % 2 == 0 else Pal.FOLIAGE)
		var from := Vector3(0.0, 11.0 - l * 0.7, 0.0)
		var a := TAU * (l * 0.38 + 0.1)
		var dir := Vector3(cos(a), rng.randf_range(-0.55, 0.1), sin(a)).normalized()
		var side := dir.cross(Vector3.UP).normalized() * 0.2
		b.tri(from - side, from + side, from + dir * rng.randf_range(1.7, 2.4))
	return b.to_mesh()


# A stone lantern, 3.2 m: foot, post, a lit box under a six-sided roof.
static func _stone_lantern_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.STONE)
	b.lathe(Transform3D.IDENTITY, PackedVector2Array([Vector2(0.8, 0.0), Vector2(0.62, 0.4), Vector2(0.0, 0.4)]), 6, _L, false, 40.0, false)
	b.cylinder(_t(0.0, 1.1, 0.0), 0.2, 1.4, 6, _L, false)
	b.lathe(Transform3D.IDENTITY, PackedVector2Array([Vector2(0.26, 1.8), Vector2(0.66, 2.1)]), 6, _L, false, 40.0, false)
	b.box(_t(0.0, 2.5, 0.0), Vector3(0.8, 0.8, 0.8), _L)
	b.set_glow(Pal.PAPER_GLOW, 4)
	for k in 4:
		var face := _t(0.0, 2.5, 0.0, 90.0 * k)
		b.quad(face * Vector3(-0.24, -0.27, 0.41), face * Vector3(0.24, -0.27, 0.41), face * Vector3(0.24, 0.27, 0.41), face * Vector3(-0.24, 0.27, 0.41),
				_L, _L, _L, _L)
	b.set_color(Pal.STONE)
	b.lathe(_t(0.0, 0.0, 0.0, 30.0), PackedVector2Array([Vector2(0.9, 2.9), Vector2(1.05, 3.06), Vector2(0.5, 3.3), Vector2(0.0, 3.8)]),
			6, _L, true, 40.0, false)
	return b.to_mesh()


# A rock: a lump with six sides and a ridge. Its white faces take the instance's stone.
static func _rock_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	var foot: Array[Vector3] = []
	var brow: Array[Vector3] = []
	var radii: Array[float] = [1.0, 0.82, 1.08, 0.9, 1.0, 0.78]
	var heights: Array[float] = [0.72, 0.9, 0.6, 0.84, 0.66, 0.94]
	for k in 6:
		var a := TAU * k / 6.0
		foot.append(Vector3(cos(a) * radii[k], -0.3, sin(a) * radii[k]))
		brow.append(Vector3(cos(a + 0.2) * radii[k] * 0.58, heights[k], sin(a + 0.2) * radii[k] * 0.58))
	var peak := Vector3(0.1, 1.06, -0.06)
	for k in 6:
		var k2 := (k + 1) % 6
		b.set_color(STONE_DARK if k == 2 or k == 5 else Color.WHITE)
		b.quad(foot[k], foot[k2], brow[k2], brow[k], 0.0, _L, _L, _L)
		b.set_color(Color.WHITE)
		b.tri(brow[k], brow[k2], peak, _L, _L, _L)
	return b.to_mesh()


# Lotus: three leaves on the water and a flower on its stem. The petals take the
# instance's colour.
static func _lotus_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	var pads: Array[Vector3] = [Vector3(0.0, 0.0, 0.95), Vector3(1.45, 0.75, 0.72), Vector3(-0.7, 1.4, 0.6)]     # x, z, radius
	var greens: Array[Color] = [Pal.FOLIAGE, Pal.FOLIAGE_LIGHT, Pal.FOLIAGE_DARK]
	for i in 3:
		var c := Vector3(pads[i].x, 0.05, pads[i].y)
		b.set_color(greens[i])
		# a round leaf with a notch
		for k in 7:
			var a0 := TAU * (k + i * 2.3) / 8.0
			var a1 := TAU * (k + 1 + i * 2.3) / 8.0
			b.tri(c, c + Vector3(cos(a0), 0.0, sin(a0)) * pads[i].z, c + Vector3(cos(a1), 0.0, sin(a1)) * pads[i].z,
					_L if k == 0 else 0.0, _L, _L if k == 6 else 0.0)
	var heart := Vector3(0.45, 0.62, -0.95)
	b.set_color(Pal.FOLIAGE_DARK)
	b.tri(Vector3(heart.x - 0.06, 0.05, heart.z), Vector3(heart.x + 0.06, 0.05, heart.z), heart)
	# the petals glow a little: a flower reads from the far shore, whichever way it is turned
	b.set_glow(Color.WHITE, 2)
	for k in 6:
		var a := TAU * k / 6.0
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-sin(a), 0.0, cos(a))
		b.tri(heart + side * 0.2, heart - side * 0.2, heart + out * 0.62 + Vector3(0.0, 0.3, 0.0), 0.0, _L, _L)
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-sin(a), 0.0, cos(a))
		b.tri(heart + side * 0.16, heart - side * 0.16, heart + out * 0.24 + Vector3(0.0, 0.52, 0.0), 0.0, _L, _L)
	return b.to_mesh()


# A lantern afloat: a paper box, open at the top, on a little raft. The paper takes the
# instance's colour.
static func _float_lantern_mesh() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD_DARK)
	b.box(_t(0.0, 0.04, 0.0), Vector3(0.82, 0.08, 0.82), _L)
	b.set_glow(Color.WHITE, 5)
	b.lathe(_t(0.0, 0.08, 0.0, 45.0), PackedVector2Array([Vector2(0.4, 0.0), Vector2(0.48, 0.46)]), 4, _L, true, 40.0, false)
	return b.to_mesh()


# Upright transform at (x, y, z), turned by yaw_deg.
static func _t(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))
