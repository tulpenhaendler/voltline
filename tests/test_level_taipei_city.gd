extends SceneTree
## The city of Neo Taipei (TaipeiCity, level/taipei/taipei_city.gd): built by the level's
## dresser under Level.scenery with its three parts; inside the city's zones and in no
## other piece's; out of the driving corridor of both laps and off the verge beside every
## road; street fronts along both sides of the Neon Boulevard; its scooters; the railway
## high over the road; Midtown low where the Sky Bridge's towers and the wheel must show;
## the far towers well away from the roads and low south of the grid; budgets, build time,
## the same city on every build; lettering the stroke font has.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_city.gd
##
## A headless run cannot read a MultiMesh back: where the instances are is read from the
## meta "xforms" that LevelMat.toon_multimesh() leaves on its node (as TaipeiKit does).

const MAX_TRIANGLES := 70000
const MAX_MESHES := 14
const MAX_MULTIMESHES := 10
const MAX_BUILD_MS := 350
const MIN_SCOOTERS := 80
const VERGE := 5.0                 ## clear of ground-level things beyond every road edge
const RAIL_CLEAR := 9.0            ## the railway's underside over the road, at least
const LOW_ROOF := 35.0             ## Midtown in front of the towers and the wheel, at most
const FAR_ROAD := 80.0             ## a far tower from every road edge, at least
const SOUTH_NEAR := 150.0          ## within this of a road edge, south of the start line ...
const SOUTH_ROOF := 60.0           ## ... nothing of the far city is higher than this
const FRONT_SHARE := 0.85          ## the street fronts cover this share of the boulevard ...
const FRONT_FROM := -140.0         ## ... from here (world z) ...
const FRONT_TO := 95.0             ## ... to here, probed every FRONT_STEP metres
const FRONT_STEP := 10.0
const FRONT_HEIGHT := 10.0         ## a front is at least this tall

## The city's zones (world x, z as Rect2 position and size): the boulevard and the band
## between the lap's two long legs. The outer ring is everything further out: west of
## x -80, north of z -345, south of z 240, east of x 1000, and south of z 30 east of x 135.
const BOULEVARD := Rect2(-80.0, -150.0, 138.0, 250.0)
const MIDTOWN := Rect2(20.0, -150.0, 740.0, 38.0)
## The other pieces' zones: [name, Rect2]. The river is the landmarks' from x 760 to the
## city's far bank at x 1000.
const OTHERS: Array = [
	["temple", Rect2(-45.0, -345.0, 300.0, 193.0)],
	["garden", Rect2(255.0, -345.0, 290.0, 193.0)],
	["towers", Rect2(545.0, -300.0, 215.0, 148.0)],
	["river", Rect2(760.0, -5000.0, 240.0, 10000.0)],
	["market", Rect2(335.0, -112.0, 425.0, 112.0)],
	["wheel and sky lanterns", Rect2(130.0, -130.0, 205.0, 160.0)],
	["dragon", Rect2(-60.0, 105.0, 195.0, 135.0)],
	["dragon run", Rect2(62.0, -30.0, 73.0, 135.0)],
]
## The inside of the Riverside Sweep (the landmarks'): within this of its centre.
const SWEEP_RADIUS := 62.0
## Where Midtown stays low (world x ranges): in front of the wheel, and of the towers.
const LOW_RANGES: Array[Vector2] = [Vector2(130.0, 335.0), Vector2(545.0, 760.0)]
## The texts the brief puts on the boulevard's signs.
const BRIEF_WORDS: PackedStringArray = ["台北", "茶", "小吃", "冰", "牛肉", "包子", "大吉", "東", "西", "南", "北", "山", "水", "月", "光", "花",
		"HOTEL", "KTV", "24H", "TEA", "BAR", "NOODLES", "PHARMACY", "TAIPEI"]

const _ROAD_CELL := 64.0           # metres: the grid the road's samples are filed in

var _fails: PackedStringArray = PackedStringArray()
var _level: Level
var _city: Node3D
var _main: TrackPath
var _road: Dictionary = {}         # Vector2i cell -> Array of Vector3 (x, z, half-width) samples of both laps


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(what)


func _initialize() -> void:
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(_level)
	_level.build()
	_main = _level.track
	_city = _level.scenery.get_node_or_null("City") as Node3D if _level.scenery != null else null
	_check(_city != null, "there is no node 'City' under the level's scenery")
	if _city != null:
		for part: String in ["Boulevard", "Midtown", "Far"]:
			_check(_city.get_node_or_null(part) != null, "the city has no part '%s'" % part)
		if _fails.is_empty():
			_file_roads()
			_test_budgets()
			_test_build()
			_test_zones()
			_test_corridor()
			_test_fronts()
			_test_railway()
			_test_midtown()
			_test_far()
			_test_words()
	_level.free()
	if _fails.is_empty():
		print("TEST level_taipei_city: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_city: FAIL (%d)" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# reading a built city
# ---------------------------------------------------------------------------

# Every MeshInstance3D and MultiMeshInstance3D under `node`, depth first.
func _drawn(node: Node) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	for child in node.get_children():
		if child is MeshInstance3D or child is MultiMeshInstance3D:
			out.append(child)
		out.append_array(_drawn(child))
	return out


func _mesh_verts(mesh: Mesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	for si in mesh.get_surface_count():
		out.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return out


# The node's transform in the world (the level, its scenery and the city sit at the origin).
func _world_xf(node: Node3D) -> Transform3D:
	var xf := node.transform
	var up := node.get_parent()
	while up != null and up != _level and up is Node3D:
		xf = (up as Node3D).transform * xf
		up = up.get_parent()
	return xf


# Where the instances of a MultiMesh node are in the world (what LevelMat left on the node).
func _instances(node: MultiMeshInstance3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var held: Variant = node.get_meta(&"xforms", null)
	if held is Array:
		var xf := _world_xf(node)
		for local: Transform3D in (held as Array):
			out.append(xf * local)
	return out


# Every vertex drawn by `node` in world space, three to a triangle (all instances of a MultiMesh).
func _world_points(node: GeometryInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if node is MeshInstance3D:
		var xf := _world_xf(node)
		for v in _mesh_verts((node as MeshInstance3D).mesh):
			out.append(xf * v)
	else:
		var verts := _mesh_verts((node as MultiMeshInstance3D).multimesh.mesh)
		for xf in _instances(node as MultiMeshInstance3D):
			for v in verts:
				out.append(xf * v)
	return out


# The samples of both laps (the alt lap where it is its own road), every 2 m, filed by cell.
func _file_roads() -> void:
	var laps := TaipeiKit.laps()
	var af: Dictionary = TaipeiLayout.alt_features()
	for li in laps.size():
		var t := laps[li]
		var s := 0.0 if li == 0 else float(af["fork_split"]) - 20.0
		var end := t.length if li == 0 else float(af["fork_merge"]) + 20.0
		while s < end:
			var p := t.pos_at(s)
			var key := Vector2i(floori(p.x / _ROAD_CELL), floori(p.z / _ROAD_CELL))
			if not _road.has(key):
				_road[key] = []
			(_road[key] as Array).append(Vector3(p.x, p.z, t.half_width_at(s)))
			s += 2.0


# Metres from the world point (x, z) to the nearest road edge, looking no further than
# `reach` (INF if no road is that near).
func _to_road(x: float, z: float, reach: float) -> float:
	var best := INF
	var span := int(ceil(reach / _ROAD_CELL))
	var cx := floori(x / _ROAD_CELL)
	var cz := floori(z / _ROAD_CELL)
	for i in range(cx - span, cx + span + 1):
		for j in range(cz - span, cz + span + 1):
			var key := Vector2i(i, j)
			if not _road.has(key):
				continue
			for q: Vector3 in (_road[key] as Array):
				best = minf(best, Vector2(x - q.x, z - q.y).length() - q.z)
	return best if best <= reach else INF


# Half-width of the boulevard at world z (the start straight runs north on x = 0).
func _boulevard_hw(z: float) -> float:
	return _main.half_width_at(_main.wrap_s(-z))


# ---------------------------------------------------------------------------
# budgets, build time, the same every time
# ---------------------------------------------------------------------------

func _test_budgets() -> void:
	var triangles := 0
	var meshes := 0
	var multis := 0
	for node in _drawn(_city):
		if node is MeshInstance3D:
			meshes += 1
			@warning_ignore("integer_division")
			triangles += _mesh_verts((node as MeshInstance3D).mesh).size() / 3
		else:
			multis += 1
			var mm := (node as MultiMeshInstance3D).multimesh
			@warning_ignore("integer_division")
			triangles += _mesh_verts(mm.mesh).size() / 3 * mm.instance_count
			# the OpenGL renderer needs instance colours wherever there is custom data
			_check(not mm.use_custom_data or mm.use_colors, "MultiMesh %s has custom data without instance colours" % node.name)
			_check(_instances(node as MultiMeshInstance3D).size() == mm.instance_count, "MultiMesh %s was not made by LevelMat.toon_multimesh()" % node.name)
	var counts := TaipeiCity.counts(_city)
	print("  city: %d triangles, %d meshes, %d multimeshes; %s" % [triangles, meshes, multis, str(counts)])
	_check(triangles <= MAX_TRIANGLES, "%d triangles (budget %d)" % [triangles, MAX_TRIANGLES])
	_check(triangles > 30000, "only %d triangles: is the city built?" % triangles)
	_check(meshes <= MAX_MESHES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESHES])
	_check(multis <= MAX_MULTIMESHES, "%d MultiMeshInstance3D (budget %d)" % [multis, MAX_MULTIMESHES])
	_check(int(counts["scooters"]) >= MIN_SCOOTERS, "%d scooters, fewer than %d" % [int(counts["scooters"]), MIN_SCOOTERS])
	_check(int(counts["signs"]) >= 150, "only %d sign boards on the boulevard" % int(counts["signs"]))
	_check(int(counts["midtown_blocks"]) >= 8, "only %d blocks in Midtown" % int(counts["midtown_blocks"]))
	_check(int(counts["far_towers"]) >= 70 and int(counts["far_towers"]) <= 120, "%d far towers (the brief: about 70 to 110)" % int(counts["far_towers"]))
	# the scooters come in colours: each instance carries its tint
	var scooters := _city.get_node_or_null("Boulevard/Scooters") as MultiMeshInstance3D
	_check(scooters != null and scooters.multimesh.use_custom_data and scooters.multimesh.use_colors, "the scooters carry no tints")


func _test_build() -> void:
	# two more builds: timed, and the same as each other and as the level's own
	var times: Array[int] = []
	var builds: Array[Node3D] = []
	for i in 2:
		var t0 := Time.get_ticks_usec()
		builds.append(TaipeiCity.build(_level))
		@warning_ignore("integer_division")
		times.append((Time.get_ticks_usec() - t0) / 1000)
	print("  city builds in %s ms" % str(times))
	_check(mini(times[0], times[1]) < MAX_BUILD_MS, "build takes %d ms (budget %d)" % [mini(times[0], times[1]), MAX_BUILD_MS])
	_check(builds[0].name == "City", "build() returns a node called '%s'" % builds[0].name)
	var mine := _drawn(_city)
	for other: Node3D in builds:
		var theirs := _drawn(other)
		_check(theirs.size() == mine.size(), "two builds have different numbers of mesh nodes")
		for k in mini(mine.size(), theirs.size()):
			var a := mine[k]
			var b := theirs[k]
			if a.name != b.name:
				_check(false, "two builds differ: %s against %s" % [a.name, b.name])
			elif a is MeshInstance3D:
				_check(_mesh_verts((a as MeshInstance3D).mesh) == _mesh_verts((b as MeshInstance3D).mesh), "two builds differ in mesh %s" % a.name)
			else:
				_check((a as Node).get_meta(&"xforms") == (b as Node).get_meta(&"xforms"), "two builds place %s differently" % a.name)
		_check(TaipeiCity.words(other) == TaipeiCity.words(_city), "two builds write different signs")
		other.free()


# ---------------------------------------------------------------------------
# zones and the road
# ---------------------------------------------------------------------------

func _in_mine(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	if BOULEVARD.grow(0.01).has_point(p) or MIDTOWN.grow(0.01).has_point(p):
		return true
	return x < -80.0 or z < -345.0 or z > 240.0 or x > 1000.0 or (x > 135.0 and z > 30.0)


# The name of the other piece whose zone the point (x, z) is in, or "".
func _in_other(x: float, z: float, sweep: Vector2) -> String:
	var p := Vector2(x, z)
	for zone: Array in OTHERS:
		if (zone[1] as Rect2).grow(-0.01).has_point(p):
			return zone[0]
	if p.distance_to(sweep) < SWEEP_RADIUS - 0.01:
		return "the inside of the Riverside Sweep"
	return ""


func _test_zones() -> void:
	var f: Dictionary = _level.features
	var a := _main.pos_at(float(f["river_in"]))
	var b := _main.pos_at(float(f["river_out"]))
	var sweep := Vector2(a.x + b.x, a.z + b.z) * 0.5
	var outside := 0
	var trespass := 0
	var first_out := ""
	var first_in := ""
	var points := 0
	for node in _drawn(_city):
		for p in _world_points(node):
			points += 1
			if not _in_mine(p.x, p.z):
				if outside == 0:
					first_out = "%s at %s" % [node.name, str(p)]
				outside += 1
			var other := _in_other(p.x, p.z, sweep)
			if not other.is_empty():
				if trespass == 0:
					first_in = "%s at %s, in the zone of the %s" % [node.name, str(p), other]
				trespass += 1
	print("  zones: %d vertices, %d outside the city's zones, %d in another piece's" % [points, outside, trespass])
	_check(outside == 0, "%d vertices outside the city's zones, first: %s" % [outside, first_out])
	_check(trespass == 0, "%d vertices in another piece's zone, first: %s" % [trespass, first_in])


func _test_corridor() -> void:
	# One probe of everything, with the corridor grown to the verge: VERGE metres beyond
	# every road edge (the corridor reaches CORRIDOR_SIDE) and as much higher. Empty, it
	# says both that nothing is in the driving corridor and that nothing stands on the
	# verge at street level (the lamps' heads reach over it, the railway crosses it, both
	# higher than that).
	var margin := VERGE - TaipeiKit.CORRIDOR_SIDE - 0.05
	var t0 := Time.get_ticks_msec()
	var rep := TaipeiKit.corridor_report(_city, margin)
	print("  corridor and verge: %d probes, %d inside, %d MultiMeshes unchecked (%d ms)" % [int(rep["probes"]), int(rep["hits"]),
			int(rep["unchecked"]), Time.get_ticks_msec() - t0])
	_check(int(rep["unchecked"]) == 0, "the corridor check could not see where the instances of %s are" % str(rep["first_unchecked"]))
	if int(rep["hits"]) > 0:
		var c: Dictionary = rep["first_coords"]
		var hw := TaipeiKit.laps()[int(c["lap"])].half_width_at(float(c["s"]))
		var where := "in the driving corridor" if absf(float(c["x"])) < hw + TaipeiKit.CORRIDOR_SIDE and float(c["h"]) < TaipeiKit.CORRIDOR_TOP \
				else "on the verge (within %.0f m of the road edge, %.2f m up)" % [VERGE, TaipeiKit.CORRIDOR_TOP + margin]
		_check(false, "%d probes inside the corridor or on the verge, first in %s at %s: %s (lap %d s %.1f x %.2f h %.2f)" % [int(rep["hits"]),
				str(rep["first_node"]), str(rep["first"]), where, int(c["lap"]), float(c["s"]), float(c["x"]), float(c["h"])])


# ---------------------------------------------------------------------------
# the boulevard
# ---------------------------------------------------------------------------

func _test_fronts() -> void:
	# a probe every FRONT_STEP metres of world z on each side: covered if a triangle of
	# the boulevard at least FRONT_HEIGHT tall lies 5 to 25 m beyond the road edge there
	var count := int(floor((FRONT_TO - FRONT_FROM) / FRONT_STEP)) + 1
	var covered: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	for side in 2:
		covered[side].resize(count)
	for node in _drawn(_city.get_node("Boulevard")):
		if not node is MeshInstance3D:
			continue
		var tris := _world_points(node)
		var k := 0
		while k + 2 < tris.size():
			var a := tris[k]
			var b := tris[k + 1]
			var c := tris[k + 2]
			k += 3
			if maxf(a.y, maxf(b.y, c.y)) < FRONT_HEIGHT:
				continue
			var x0 := minf(a.x, minf(b.x, c.x))
			var x1 := maxf(a.x, maxf(b.x, c.x))
			var z0 := minf(a.z, minf(b.z, c.z))
			var z1 := maxf(a.z, maxf(b.z, c.z))
			for i in range(maxi(int(ceil((z0 - FRONT_FROM) / FRONT_STEP)), 0), mini(int(floor((z1 - FRONT_FROM) / FRONT_STEP)), count - 1) + 1):
				var hw := _boulevard_hw(FRONT_FROM + i * FRONT_STEP)
				if x1 > -(hw + 25.0) and x0 < -(hw + 5.0):
					covered[0][i] = 1
				if x1 > hw + 5.0 and x0 < hw + 25.0:
					covered[1][i] = 1
	for side in 2:
		var served := 0
		var gaps := PackedStringArray()
		for i in count:
			if covered[side][i] != 0:
				served += 1
			else:
				gaps.append("%.0f" % (FRONT_FROM + i * FRONT_STEP))
		var share := float(served) / count
		print("  street front on the %s side: %d of %d probes (open at z %s)" % ["west" if side == 0 else "east", served, count, ", ".join(gaps)])
		_check(share >= FRONT_SHARE, "a street front along only %.0f %% of the %s side of the boulevard" % [share * 100.0, "west" if side == 0 else "east"])


func _test_railway() -> void:
	# the viaduct and the train over the road's corridor: high enough, and really there
	var lowest := INF
	var over := 0
	for node_name: String in ["Boulevard/Viaduct", "Boulevard/Train"]:
		var node := _city.get_node_or_null(node_name) as MeshInstance3D
		_check(node != null, "the boulevard has no %s" % node_name)
		if node == null:
			continue
		for p in _world_points(node):
			if p.z < -150.0 or p.z > 100.0 or absf(p.x) > _boulevard_hw(p.z) + TaipeiKit.CORRIDOR_SIDE:
				continue
			over += 1
			lowest = minf(lowest, p.y - _main.pos_at(_main.wrap_s(-p.z)).y)
	print("  railway: %d vertices over the corridor, the lowest %.2f m over the road" % [over, lowest])
	_check(over > 100, "the railway does not cross the boulevard")
	_check(lowest >= RAIL_CLEAR, "the railway is only %.2f m over the road (at least %.0f)" % [lowest, RAIL_CLEAR])
	# the train stays in the zone from one end of its run to the other
	var train := _city.get_node_or_null("Boulevard/Train") as CityTrain
	if train != null:
		var box := train.mesh.get_aabb()
		var home := train.position.x - train.travel * CityTrain.place_at(train.clock)
		for u: float in [0.0, 1.0]:
			var x := home + train.travel * u
			_check(x + box.position.x >= BOULEVARD.position.x and x + box.end.x <= BOULEVARD.end.x,
					"the train runs out of the boulevard's zone (from x %.1f to %.1f)" % [x + box.position.x, x + box.end.x])
		_check(train.travel > 40.0, "the train's run is only %.1f m long" % train.travel)
		_check(is_equal_approx(CityTrain.place_at(0.0), 0.0) and is_equal_approx(CityTrain.place_at(CityTrain.DWELL_HOME + CityTrain.RUN + 1.0), 1.0),
				"the train is not at the station at the start of its cycle and at the end of the line half a cycle later")


# ---------------------------------------------------------------------------
# Midtown and the far city
# ---------------------------------------------------------------------------

func _test_midtown() -> void:
	var highest: Array[float] = [-INF, -INF]
	var tallest := -INF
	for node in _drawn(_city.get_node("Midtown")):
		for p in _world_points(node):
			tallest = maxf(tallest, p.y)
			for r in LOW_RANGES.size():
				if p.x > LOW_RANGES[r].x and p.x < LOW_RANGES[r].y:
					highest[r] = maxf(highest[r], p.y)
	print("  midtown: %.1f m high in front of the wheel, %.1f m in front of the towers, %.1f m at most" % [highest[0], highest[1], tallest])
	for r in LOW_RANGES.size():
		_check(highest[r] <= LOW_ROOF, "Midtown is %.1f m high between x %.0f and %.0f (at most %.0f)" % [highest[r], LOW_RANGES[r].x, LOW_RANGES[r].y, LOW_ROOF])
	_check(tallest >= 40.0 and tallest <= 70.0, "Midtown's highest point is %.1f m (blocks of 20 to 60 m, a sign on a roof)" % tallest)


func _test_far() -> void:
	var start_z := _main.pos_at(0.0).z
	# every place (to half a metre) where the far city has a vertex, with the height of the highest
	var tops: Dictionary = {}
	for node in _drawn(_city.get_node("Far")):
		for p in _world_points(node):
			var key := Vector2i(roundi(p.x * 2.0), roundi(p.z * 2.0))
			tops[key] = maxf(float(tops.get(key, -INF)), p.y)
	var near := 0
	var nearest := INF
	var near_first := ""
	var high := 0
	var high_first := ""
	var tallest := -INF
	for key: Vector2i in tops:
		var x := key.x * 0.5
		var z := key.y * 0.5
		var y: float = tops[key]
		tallest = maxf(tallest, y)
		var d := _to_road(x, z, _ROAD_CELL * 2.0)
		nearest = minf(nearest, d)
		if d < FAR_ROAD:
			if near == 0:
				near_first = "(%.1f, %.1f), %.1f m from a road edge" % [x, z, d]
			near += 1
		if z > start_z and y > SOUTH_ROOF and _to_road(x, z, SOUTH_NEAR) < SOUTH_NEAR:
			if high == 0:
				high_first = "(%.1f, %.1f) %.1f m high" % [x, z, y]
			high += 1
	print("  far city: %d places, the nearest %s from a road edge, the highest %.1f m" % [tops.size(),
			"%.1f m" % nearest if nearest < INF else "more than %.0f m" % (_ROAD_CELL * 2.0), tallest])
	_check(near == 0, "%d places of the far city nearer than %.0f m to a road edge, first %s" % [near, FAR_ROAD, near_first])
	_check(high == 0, "%d places of the far city south of the grid higher than %.0f m within %.0f m of the lap, first %s"
			% [high, SOUTH_ROOF, SOUTH_NEAR, high_first])
	_check(tallest >= 100.0 and tallest <= 140.0, "the far city's highest point is %.1f m (towers of 40 to 130 m)" % tallest)


# ---------------------------------------------------------------------------
# lettering
# ---------------------------------------------------------------------------

func _test_words() -> void:
	var words := TaipeiCity.words(_city)
	_check(words.size() > 200, "only %d texts written on the city's signs" % words.size())
	var missing := PackedStringArray()
	for w in words:
		for ch in w:
			if ch != " " and not StrokeFont.has(ch) and not missing.has(ch):
				missing.append(ch)
	_check(missing.is_empty(), "characters StrokeFont does not have: %s" % " ".join(missing))
	var absent := PackedStringArray()
	for w in BRIEF_WORDS:
		if not words.has(w):
			absent.append(w)
	_check(absent.is_empty(), "the brief's words that are on no sign: %s" % " ".join(absent))
