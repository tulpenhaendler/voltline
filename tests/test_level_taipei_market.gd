extends SceneTree
## The Night Market of Neo Taipei (TaipeiMarket, level/taipei/taipei_market.gd): built by
## the level's dresser under Level.scenery, inside its zone, out of the driving corridor
## of both laps, within its budgets and the same on every build; trucks, carts and stalls
## along Market Street; roofs under the skyway and an open alley under its gap; lanterns
## high over the street; lettering the stroke font has.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_market.gd
##
## A headless run cannot read a MultiMesh back. Where the instances are is read from the
## meta "xforms" that LevelMat.toon_multimesh() leaves on its node (as TaipeiKit does);
## their tints come from TaipeiMarket.census().

const MAX_TRIANGLES := 60000
const MAX_MESHES := 14
const MAX_MULTIMESHES := 12
const MAX_BUILD_MS := 300
const MIN_TRUCKS := 10
const MIN_CARTS := 30
const MIN_SCHEMES := 4
## What stands in a row beside Market Street.
const STALL_NODES: Array[String] = ["CartsA", "CartsB", "Trucks", "Vans", "StallsA", "StallsB", "Seats", "Crates"]
## The inside of the Riverside Sweep (the landmarks' zone): within this of its centre.
const SWEEP_RADIUS := 62.0

var _fails: PackedStringArray = PackedStringArray()
var _level: Level
var _market: Node3D
var _main: TrackPath
var _alt: TrackPath


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(what)


func _initialize() -> void:
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(_level)
	_level.build()
	_main = _level.track
	_alt = TaipeiLayout.alt_track()
	_market = _level.scenery.get_node_or_null("Market") as Node3D if _level.scenery != null else null
	_check(_market != null, "there is no node 'Market' under the level's scenery")
	if _market != null:
		_test_budgets()
		_test_build()
		_test_zone_and_corridor()
		_test_stalls()
		_test_skyway()
		_test_lanterns()
		_test_words()
	_level.free()
	if _fails.is_empty():
		print("TEST level_taipei_market: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_market: FAIL (%d)" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# reading a built market
# ---------------------------------------------------------------------------

func _mesh_nodes(market: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in market.get_children():
		if child is MeshInstance3D:
			out.append(child)
	return out


func _multi_nodes(market: Node) -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for child in market.get_children():
		if child is MultiMeshInstance3D:
			out.append(child)
	return out


# the triangles of a mesh node as world points, three to a triangle
func _world_verts(node: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var xf := _market.transform * node.transform
	for si in node.mesh.get_surface_count():
		var verts: PackedVector3Array = node.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for v in verts:
			out.append(xf * v)
	return out


func _mesh_verts(mesh: Mesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	for si in mesh.get_surface_count():
		out.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return out


# where the instances of a MultiMesh node are in the world (what LevelMat left on the node)
func _instances(node: MultiMeshInstance3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var held: Variant = node.get_meta(&"xforms", null)
	if held is Array:
		var xf := _market.transform * node.transform
		for local: Transform3D in (held as Array):
			out.append(xf * local)
	return out


# (s, x, h) of a world point on lap t, searched from the nearest sample of the stretch
# of the lap the market stands on
func _on_lap(t: TrackPath, p: Vector3) -> Vector3:
	var f: Dictionary = _level.features
	var best := 0.0
	var best_d := INF
	var s := float(f["river_out"]) - 20.0
	var end := float(f["fork_merge"]) + 60.0
	while s <= end:
		var d := p.distance_squared_to(t.pos_at(s))
		if d < best_d:
			best_d = d
			best = s
		s += 2.0
	return t.project(p, best)


# ---------------------------------------------------------------------------
# budgets, build time, the same every time
# ---------------------------------------------------------------------------

func _test_budgets() -> void:
	var triangles := 0
	for node in _mesh_nodes(_market):
		@warning_ignore("integer_division")
		triangles += _mesh_verts(node.mesh).size() / 3
	for node in _multi_nodes(_market):
		var mm := node.multimesh
		@warning_ignore("integer_division")
		triangles += _mesh_verts(mm.mesh).size() / 3 * mm.instance_count
		# the OpenGL renderer needs instance colours wherever there is custom data
		_check(not mm.use_custom_data or mm.use_colors, "MultiMesh %s has custom data without instance colours" % node.name)
		_check(_instances(node).size() == mm.instance_count, "MultiMesh %s was not made by LevelMat.toon_multimesh()" % node.name)
	var meshes := _mesh_nodes(_market).size()
	var multis := _multi_nodes(_market).size()
	var counts := TaipeiMarket.counts(_market)
	print("  market: %d triangles, %d meshes, %d multimeshes; %s" % [triangles, meshes, multis, str(counts)])
	_check(triangles <= MAX_TRIANGLES, "%d triangles (budget %d)" % [triangles, MAX_TRIANGLES])
	_check(triangles > 20000, "only %d triangles: is the market built?" % triangles)
	_check(meshes <= MAX_MESHES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESHES])
	_check(multis <= MAX_MULTIMESHES, "%d MultiMeshInstance3D (budget %d)" % [multis, MAX_MULTIMESHES])
	_check(int(counts["trucks"]) >= MIN_TRUCKS, "%d food trucks, fewer than %d" % [int(counts["trucks"]), MIN_TRUCKS])
	_check(int(counts["carts"]) >= MIN_CARTS, "%d food carts, fewer than %d" % [int(counts["carts"]), MIN_CARTS])
	_check(int(counts["stalls"]) >= 20, "%d stalls" % int(counts["stalls"]))
	_check(int(counts["lanterns"]) >= 80, "%d lanterns" % int(counts["lanterns"]))
	_check(int(counts["scooters"]) >= 20, "%d scooters" % int(counts["scooters"]))
	# trucks, carts and stalls come in several colours (the tint of each instance)
	var census := TaipeiMarket.census(_level)
	for node in _multi_nodes(_market):
		var tints: Variant = census.get(String(node.name))
		_check(tints is PackedColorArray and (tints as PackedColorArray).size() == node.multimesh.instance_count,
				"census() and the built market disagree about %s" % node.name)
	for group: Array in [["Trucks", "Vans"], ["CartsA", "CartsB"], ["StallsA", "StallsB"]]:
		var seen: Dictionary = {}
		for node_name: String in group:
			var tints: Variant = census.get(node_name)
			if tints is PackedColorArray:
				for c: Color in (tints as PackedColorArray):
					_check(c.r + c.g + c.b > 0.01, "%s has an instance without a tint" % node_name)
					seen[c.to_html(false)] = true
		_check(seen.size() >= MIN_SCHEMES, "%s come in %d colours, fewer than %d" % [str(group), seen.size(), MIN_SCHEMES])
	_check(census == TaipeiMarket.census(_level), "two builds tint their instances differently")


func _test_build() -> void:
	# two more builds: timed, and the same as each other and as the level's own
	var times: Array[int] = []
	var builds: Array[Node3D] = []
	for i in 2:
		var t0 := Time.get_ticks_usec()
		builds.append(TaipeiMarket.build(_level))
		@warning_ignore("integer_division")
		times.append((Time.get_ticks_usec() - t0) / 1000)
	print("  market builds in %s ms" % str(times))
	_check(mini(times[0], times[1]) < MAX_BUILD_MS, "build takes %d ms (budget %d)" % [mini(times[0], times[1]), MAX_BUILD_MS])
	_check(builds[0].name == "Market", "build() returns a node called '%s'" % builds[0].name)
	for other: Node3D in builds:
		_check(other.get_child_count() == _market.get_child_count(), "two builds have different numbers of nodes")
		for child in _market.get_children():
			var twin := other.get_node_or_null(String(child.name))
			if twin == null:
				_check(false, "a second build has no node %s" % child.name)
			elif child is MeshInstance3D:
				_check(_mesh_verts((child as MeshInstance3D).mesh) == _mesh_verts((twin as MeshInstance3D).mesh),
						"two builds differ in mesh %s" % child.name)
			elif child is MultiMeshInstance3D:
				_check(_instances(child as MultiMeshInstance3D) == _instances(twin as MultiMeshInstance3D), "two builds place %s differently" % child.name)
		other.free()


# ---------------------------------------------------------------------------
# the zone and the corridor
# ---------------------------------------------------------------------------

func _test_zone_and_corridor() -> void:
	var f: Dictionary = _level.features
	var sweep := (_main.pos_at(float(f["river_in"])) + _main.pos_at(float(f["river_out"]))) * 0.5
	var outside := 0
	var in_sweep := 0
	var first := Vector3.ZERO
	var first_node := ""
	# every mesh, and every instance of every MultiMesh, vertex by vertex
	var clouds: Array = []                 # [node name, PackedVector3Array of world points]
	for node in _mesh_nodes(_market):
		clouds.append([String(node.name), _world_verts(node)])
	for node in _multi_nodes(_market):
		var verts := _mesh_verts(node.multimesh.mesh)
		var points := PackedVector3Array()
		for xf in _instances(node):
			for v in verts:
				points.append(xf * v)
		clouds.append([String(node.name), points])
	for cloud: Array in clouds:
		for p: Vector3 in (cloud[1] as PackedVector3Array):
			if p.x < TaipeiMarket.ZONE_X0 or p.x > TaipeiMarket.ZONE_X1 or p.z < TaipeiMarket.ZONE_Z0 or p.z > TaipeiMarket.ZONE_Z1:
				if outside == 0:
					first = p
					first_node = cloud[0]
				outside += 1
			if Vector2(p.x - sweep.x, p.z - sweep.z).length() < SWEEP_RADIUS:
				in_sweep += 1
	_check(outside == 0, "%d vertices outside the zone, first in %s at %s" % [outside, first_node, str(first)])
	_check(in_sweep == 0, "%d vertices inside the Riverside Sweep (the landmarks' zone)" % in_sweep)
	# the kit's report: every mesh and every MultiMesh instance, both laps
	var t0 := Time.get_ticks_msec()
	var rep := TaipeiKit.corridor_report(_market)
	print("  corridor: %d probes, %d inside, %d MultiMeshes unchecked (%d ms)" % [int(rep["probes"]), int(rep["hits"]), int(rep["unchecked"]),
			Time.get_ticks_msec() - t0])
	_check(int(rep["unchecked"]) == 0, "the corridor check could not see where the instances of %s are" % str(rep["first_unchecked"]))
	_check(int(rep["hits"]) == 0, "%d probes inside the driving corridor, first in %s at %s %s" % [int(rep["hits"]), str(rep["first_node"]),
			str(rep["first"]), str(rep["first_coords"])])
	# what stands beside a road at street level keeps the verge (3.2 m) clear, not just the corridor
	var on_verge := 0
	var verge_first := ""
	for node_name: String in STALL_NODES + (["Scooters"] as Array[String]):
		var node := _market.get_node_or_null(node_name) as MultiMeshInstance3D
		if node == null:
			continue
		var verts := _mesh_verts(node.multimesh.mesh)
		for xf in _instances(node):
			for v in verts:
				if TaipeiKit.in_corridor(xf * v, TaipeiMarket.VERGE - TaipeiKit.CORRIDOR_SIDE - 0.05):
					if on_verge == 0:
						verge_first = "%s at %s" % [node_name, str(xf * v)]
					on_verge += 1
	_check(on_verge == 0, "%d vertices of stalls within %.1f m of a road edge, first: %s" % [on_verge, TaipeiMarket.VERGE, verge_first])


# ---------------------------------------------------------------------------
# Market Street: stalls on both sides
# ---------------------------------------------------------------------------

func _test_stalls() -> void:
	var f: Dictionary = _level.features
	var s0 := float(f["street_in"])
	var s1 := float(f["street_out"])
	# every thing of a stall row, as (s, x) on the main lap
	var places: Array[Vector3] = []
	for node_name in STALL_NODES:
		var node := _market.get_node_or_null(node_name) as MultiMeshInstance3D
		if node == null:
			continue
		for xf in _instances(node):
			var c := _on_lap(_main, xf.origin)
			if c.x > s0 - 20.0 and c.x < s1 + 20.0 and absf(c.z) < 1.0:
				places.append(c)
	for side: float in [-1.0, 1.0]:
		var probes := 0
		var served := 0
		var s := s0
		while s <= s1:
			var hw := _main.half_width_at(s)
			probes += 1
			for c in places:
				if absf(c.x - s) <= 5.0 and c.y * side >= hw + 3.0 and c.y * side <= hw + 12.0:
					served += 1
					break
			s += 10.0
		var share := float(served) / maxf(probes, 1.0)
		print("  stalls on the %s side of Market Street: %d of %d probes" % ["south" if side < 0.0 else "north", served, probes])
		_check(share >= 0.8, "stalls along only %.0f %% of the %s side of Market Street" % [share * 100.0, "south" if side < 0.0 else "north"])


# ---------------------------------------------------------------------------
# the skyway: roofs under the road, the alley under the gap
# ---------------------------------------------------------------------------

# height of the highest triangle of `tris` (world points, three to a triangle) over or
# under the point (x, z) and below `ceiling`; -INF if there is none
func _height_at(tris: PackedVector3Array, x: float, z: float, ceiling: float) -> float:
	var best := -INF
	var k := 0
	while k + 2 < tris.size():
		var a := tris[k]
		var b := tris[k + 1]
		var c := tris[k + 2]
		k += 3
		if (a.x < x and b.x < x and c.x < x) or (a.x > x and b.x > x and c.x > x):
			continue
		if (a.z < z and b.z < z and c.z < z) or (a.z > z and b.z > z and c.z > z):
			continue
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1.0e-9:
			continue
		var w0 := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var w1 := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		var w2 := 1.0 - w0 - w1
		if w0 < -1.0e-5 or w1 < -1.0e-5 or w2 < -1.0e-5:
			continue
		var y := a.y * w0 + b.y * w1 + c.y * w2
		if y <= ceiling:
			best = maxf(best, y)
	return best


func _test_skyway() -> void:
	var af: Dictionary = TaipeiLayout.alt_features()
	var houses := PackedVector3Array()
	for node_name: String in ["SkywayBlocks", "SkywayTrim"]:
		var node := _market.get_node_or_null(node_name) as MeshInstance3D
		_check(node != null, "there is no mesh %s" % node_name)
		if node != null:
			houses.append_array(_world_verts(node))
	# a roof between 0.5 and 1.6 m under the road, from the top of the ramp to the lip of
	# the gap and from the landing to the end of the open roof
	var bare := 0
	var probes := 0
	for stretch: Array in [[float(af["roof_in"]), float(af["gap"]) - 0.6], [float(af["landing"]) + 0.6, float(af["open_out"])]]:
		var s: float = stretch[0]
		while s <= float(stretch[1]):
			var road := _alt.pos_at(s)
			var roof := _height_at(houses, road.x, road.z, road.y - 0.05)
			probes += 1
			if roof < road.y - 1.6 or roof > road.y - 0.5:
				bare += 1
				_check(bare > 1, "no roof under the skyway at alt s %.0f: the road is at %.2f, the highest thing under it at %.2f" % [s, road.y, roof])
			s += 2.0
	_check(bare == 0, "%d of %d places along the skyway have no roof 0.5 to 1.6 m under the road" % [bare, probes])
	# under the gap it is an alley: nothing higher than 4 m below the road
	var all := PackedVector3Array()
	var points := PackedVector3Array()
	for node in _mesh_nodes(_market):
		all.append_array(_world_verts(node))
	points.append_array(all)
	for node in _multi_nodes(_market):
		var verts := _mesh_verts(node.multimesh.mesh)
		for xf in _instances(node):
			for v in verts:
				points.append(xf * v)
	var g0 := float(af["gap"]) + 0.5
	var g1 := float(af["landing"]) - 0.5
	var hw := _alt.half_width_at((g0 + g1) * 0.5) + TaipeiKit.CORRIDOR_SIDE
	var lip := _alt.pos_at(g0)
	var far := _alt.pos_at(g1)
	var high := 0
	var highest := -INF
	var in_alley := 0
	for p in points:
		# (a quick box first: the alley is a few metres of a market 400 m long)
		if absf(p.x - (lip.x + far.x) * 0.5) > absf(lip.x - far.x) * 0.5 + 1.0 or absf(p.z - lip.z) > hw + 1.0:
			continue
		var c := _alt.project(p, (g0 + g1) * 0.5)
		if c.x < g0 or c.x > g1 or absf(c.y) > hw:
			continue
		in_alley += 1
		highest = maxf(highest, p.y)
		if p.y > _alt.pos_at(c.x).y - 4.0:
			high += 1
	_check(high == 0, "%d vertices under the gap less than 4 m below the road (the highest at y = %.2f)" % [high, highest])
	_check(in_alley > 50, "the alley under the gap is empty (%d vertices)" % in_alley)
	var s := g0
	while s <= g1:
		for x: float in [-6.0, 0.0, 6.0]:
			var p := _alt.to_world(s, x, 0.0)
			var top := _height_at(all, p.x, p.z, p.y + 20.0)
			_check(top < _alt.pos_at(s).y - 4.0, "something stands %.2f high under the gap at alt s %.1f x %.0f" % [top, s, x])
		s += 2.0
	print("  alley under the gap: %d vertices, the highest at y = %.2f (the road is at %.2f to %.2f)" % [in_alley, highest, far.y, lip.y])


# ---------------------------------------------------------------------------
# what hangs over the road hangs high
# ---------------------------------------------------------------------------

func _test_lanterns() -> void:
	var over := 0
	var low := 0
	var lowest := INF
	for node_name: String in ["Lanterns", "Bulbs"]:
		var node := _market.get_node_or_null(node_name) as MultiMeshInstance3D
		_check(node != null, "there is no MultiMesh %s" % node_name)
		if node == null:
			continue
		var verts := _mesh_verts(node.multimesh.mesh)
		for xf in _instances(node):
			# the lowest point of this lantern, and where that is over each lap
			var foot := xf * verts[0]
			for v in verts:
				var p := xf * v
				if p.y < foot.y:
					foot = p
			for t: TrackPath in [_main, _alt]:
				var c := _on_lap(t, foot)
				if absf(c.y) < t.half_width_at(c.x) + TaipeiKit.CORRIDOR_SIDE and c.z > TaipeiKit.CORRIDOR_BOTTOM:
					over += 1
					lowest = minf(lowest, c.z)
					if c.z < TaipeiKit.CORRIDOR_TOP:
						low += 1
	print("  %d lanterns and bulbs hang over a road, the lowest %.2f m above it" % [over, lowest])
	_check(over >= 60, "only %d lanterns and bulbs hang over a road" % over)
	_check(low == 0, "%d lanterns or bulbs hang lower than %.1f m over a road (the lowest at %.2f m)" % [low, TaipeiKit.CORRIDOR_TOP, lowest])


# ---------------------------------------------------------------------------
# lettering
# ---------------------------------------------------------------------------

func _test_words() -> void:
	var words := TaipeiMarket.words()
	_check(words.size() >= 20, "the market has only %d texts" % words.size())
	var hanzi := 0
	for word in words:
		_check(not word.is_empty(), "an empty text")
		for ch in word:
			if not StrokeFont.has(ch):
				_check(false, "'%s' in '%s' is not in StrokeFont" % [ch, word])
			elif ch.unicode_at(0) >= 0x2E80:
				hanzi += 1
	_check(hanzi >= 30, "only %d signage characters in the market's texts" % hanzi)
