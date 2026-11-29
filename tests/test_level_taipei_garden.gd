extends SceneTree
## The Jade Garden of Neo Taipei (level/taipei/taipei_garden.gd), as the level builds it:
## nothing in the driving corridor, nothing outside the garden's zone, the moon gate's
## opening clear round the whole corridor and its wall all the way round the road, water
## under both edges of the Koi Bridge, the budgets, two builds alike, and lettering the
## stroke font has.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_garden.gd

const MAX_TRIANGLES := 32000
const MAX_MESHES := 12             ## MeshInstance3D
const MAX_MULTIMESHES := 8         ## MultiMeshInstance3D
const MAX_BUILD_MS := 200.0
const EXPECTED: PackedStringArray = ["Lawns", "Terraces", "MoonGate", "Walls", "Pond", "Pavilion", "TeaHouse", "Planting", "Water",
		"KoiNorth", "KoiSouth", "Rocks", "Bamboo", "Cherries", "Pines", "Trees", "StoneLanterns", "Lotus", "FloatLanterns"]
## Water under the bridge's edges: below the street's deck (0.5 m thick) at the bridge's
## ends, and no further below the road than that plus the bridge's hump (1.06 m).
const WATER_MIN := 0.6
const WATER_MAX := 1.9
const WATER_MAX_AT_ENDS := 0.9

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(what)


func _initialize() -> void:
	var level := Level.new()
	level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(level)
	level.build()
	var garden: Node3D = level.scenery.get_node_or_null("Garden") if level.scenery != null else null
	_check(garden != null, "there is no node 'Garden' under the level's scenery")
	if garden != null:
		_test_nodes(garden)
		_test_corridor(garden)
		_test_zone(garden)
		_test_moon_gate(level, garden)
		_test_water(level, garden)
		_test_build(level, garden)
	_test_lettering()
	level.free()
	if _fails.is_empty():
		print("TEST level_taipei_garden: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_garden: FAIL (%d)" % _fails.size())
		quit(1)


# --- what is there, and what it costs -------------------------------------------------

func _test_nodes(garden: Node3D) -> void:
	for nm in EXPECTED:
		_check(garden.get_node_or_null(nm) != null, "the garden has no node '%s'" % nm)
	var meshes := 0
	var multimeshes := 0
	var triangles := 0
	for c in garden.get_children():
		_check(c.get_child_count() == 0, "%s has children: the budget counts the garden's own children" % c.name)
		if c is MeshInstance3D:
			meshes += 1
			triangles += _triangles((c as MeshInstance3D).mesh)
		elif c is MultiMeshInstance3D:
			multimeshes += 1
			var mm := (c as MultiMeshInstance3D).multimesh
			triangles += _triangles(mm.mesh) * mm.instance_count
			_check(mm.instance_count > 0, "MultiMesh %s is empty" % c.name)
			_check(_xforms(c).size() == mm.instance_count, "MultiMesh %s does not know where its instances are" % c.name)
			# the OpenGL renderer multiplies COLOR by an unset instance colour
			if mm.use_custom_data:
				_check(mm.use_colors, "MultiMesh %s has custom data without instance colours" % c.name)
	print("  garden: %d triangles, %d MeshInstance3D, %d MultiMeshInstance3D" % [triangles, meshes, multimeshes])
	_check(triangles <= MAX_TRIANGLES and triangles > 10000, "%d triangles (budget %d)" % [triangles, MAX_TRIANGLES])
	_check(meshes <= MAX_MESHES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESHES])
	_check(multimeshes <= MAX_MULTIMESHES, "%d MultiMeshInstance3D (budget %d)" % [multimeshes, MAX_MULTIMESHES])
	# the floating lanterns are a MultiMesh, and there are koi in two turning schools
	var lanterns := garden.get_node_or_null("FloatLanterns") as MultiMeshInstance3D
	_check(lanterns != null and lanterns.multimesh.instance_count >= 30 and lanterns.multimesh.use_custom_data,
			"the floating lanterns are not a MultiMesh of 30 or more with tints")
	for nm: String in ["KoiNorth", "KoiSouth"]:
		var school := garden.get_node_or_null(nm) as TaipeiGarden.KoiSchool
		_check(school != null and school.mesh != null and absf(school.turn) > 0.01, "%s is not a turning school of koi" % nm)


func _test_corridor(garden: Node3D) -> void:
	var rep := TaipeiKit.corridor_report(garden)
	_check(int(rep["probes"]) > 50000, "the corridor check probed only %d points" % int(rep["probes"]))
	_check(int(rep["unchecked"]) == 0, "MultiMesh %s cannot be checked against the corridor" % str(rep["first_unchecked"]))
	if int(rep["hits"]) > 0:
		var c: Dictionary = rep["first_coords"]
		_check(false, "%d probes inside the driving corridor, first in %s at %s (lap %d s %.1f x %.1f h %.1f)" % [int(rep["hits"]),
				str(rep["first_node"]), str(rep["first"]), int(c["lap"]), float(c["s"]), float(c["x"]), float(c["h"])])


func _test_zone(garden: Node3D) -> void:
	for c in garden.get_children():
		var node := c as Node3D
		var verts := PackedVector3Array()
		var places: Array = [Transform3D.IDENTITY]
		if c is MeshInstance3D:
			verts = _vertices((c as MeshInstance3D).mesh)
		elif c is MultiMeshInstance3D:
			verts = _vertices((c as MultiMeshInstance3D).multimesh.mesh)
			places = _xforms(c)
		var worst := 0.0
		var where := Vector3.ZERO
		for place: Transform3D in places:
			var xf := garden.transform * node.transform * place
			for v in verts:
				var w := xf * v
				var out := maxf(maxf(TaipeiGarden.ZONE_X0 - w.x, w.x - TaipeiGarden.ZONE_X1), maxf(TaipeiGarden.ZONE_Z0 - w.z, w.z - TaipeiGarden.ZONE_Z1))
				if out > worst:
					worst = out
					where = w
		_check(worst <= 0.0, "%s is %.2f m outside the garden's zone at %s" % [c.name, worst, str(where)])
		if c is TaipeiGarden.KoiSchool:
			# it turns about its own Y axis: the circle it sweeps stays in the zone
			var reach := 0.0
			for v in verts:
				reach = maxf(reach, Vector2(v.x, v.z).length())
			var o := garden.transform * node.position
			_check(o.x - reach >= TaipeiGarden.ZONE_X0 and o.x + reach <= TaipeiGarden.ZONE_X1 and o.z - reach >= TaipeiGarden.ZONE_Z0
					and o.z + reach <= TaipeiGarden.ZONE_Z1, "%s leaves the zone as it turns" % c.name)


# --- the moon gate -----------------------------------------------------------------------

# Every point of the gate's mesh (probed on a 0.4 m grid) in the road's frame at the gate:
# a circle of radius 11 m, 3.6 m above the road, is clear, the corridor's cross-section is
# inside that circle, and there is wall close round the circle from one side of the road
# over the top to the other.
func _test_moon_gate(level: Level, garden: Node3D) -> void:
	var gate := garden.get_node_or_null("MoonGate") as MeshInstance3D
	if gate == null:
		return
	var t := level.track
	var s_gate := float(level.features["moon_gate"])
	var half := t.half_width_at(s_gate) + TaipeiKit.CORRIDOR_SIDE
	var centre := Vector2(0.0, TaipeiGarden.OPEN_HEIGHT)
	var clear := 11.0
	for corner: Vector2 in [Vector2(half, TaipeiKit.CORRIDOR_BOTTOM), Vector2(half, TaipeiKit.CORRIDOR_TOP),
			Vector2(-half, TaipeiKit.CORRIDOR_BOTTOM), Vector2(-half, TaipeiKit.CORRIDOR_TOP)]:
		_check(corner.distance_to(centre) < clear, "the corridor's corner %s is outside the gate's opening" % str(corner))
	var to_road := t.frame_at(s_gate).affine_inverse() * garden.transform * gate.transform
	var verts := _vertices(gate.mesh)
	var nearest := INF
	var widest := 0.0
	var highest := -INF
	var sectors := PackedInt32Array()          # every 10 degrees round the upper half of the circle
	sectors.resize(18)
	var left := 0
	var right := 0
	var above := 0
	var k := 0
	while k + 2 < verts.size():
		var a := to_road * verts[k]
		var b := to_road * verts[k + 1]
		var c := to_road * verts[k + 2]
		k += 3
		var longest := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
		var steps := clampi(int(ceil(longest / 0.4)), 1, 60)
		for i in steps + 1:
			for j in steps + 1 - i:
				var p := a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
				# x to the right of the road, y above it, -z along it
				var q := Vector2(p.x, p.y)
				var r := q.distance_to(centre)
				nearest = minf(nearest, r)
				if absf(p.z) > 0.7:
					continue
				widest = maxf(widest, absf(p.x))
				highest = maxf(highest, p.y)
				if r < clear + 1.5:
					var angle := (q - centre).angle()
					if angle >= 0.0 and angle < PI:
						sectors[mini(int(angle / PI * 18.0), 17)] += 1
				if p.y > 0.5 and p.y < 7.0:
					if p.x < -half and p.x > -half - 4.0:
						left += 1
					elif p.x > half and p.x < half + 4.0:
						right += 1
				if absf(p.x) < 3.0 and p.y > TaipeiKit.CORRIDOR_TOP and p.y < 20.0:
					above += 1
	_check(nearest >= clear, "the moon gate comes within %.2f m of the centre of its opening (clear radius %.1f)" % [nearest, clear])
	_check(nearest < clear + 0.5, "the opening is wider than it need be: nothing within %.2f m of its centre" % nearest)
	_check(left > 20 and right > 20, "no wall beside the road at the moon gate (left %d, right %d probes)" % [left, right])
	_check(above > 20, "no wall over the road at the moon gate (%d probes)" % above)
	for i in sectors.size():
		_check(sectors[i] > 0, "the moon gate's wall has a gap round the opening at %d degrees" % (i * 10 + 5))
	_check(widest > clear + 4.0, "the gate's wall is only %.1f m wide to a side" % widest)
	_check(highest > TaipeiGarden.OPEN_HEIGHT + clear + 3.0, "the gate's wall is only %.1f m high" % highest)


# --- the pond ----------------------------------------------------------------------------

# A water triangle under both edges of the Koi Bridge, every metre of its length.
func _test_water(level: Level, garden: Node3D) -> void:
	var water := garden.get_node_or_null("Water") as MeshInstance3D
	if water == null:
		return
	var mat := water.mesh.surface_get_material(0) as ShaderMaterial
	_check(mat != null and mat.shader != null and mat.shader.resource_path == LevelMat.TOON_WATER_SHADER, "the pond is not drawn with the toon water shader")
	var t := level.track
	var verts := _vertices(water.mesh)
	var xf := garden.transform * water.transform
	for i in verts.size():
		verts[i] = xf * verts[i]
	var b_in := float(level.features["bridge_in"])
	var b_out := float(level.features["bridge_out"])
	var steps := int(ceil(b_out - b_in))
	var dry := 0
	var shallowest := INF
	var deepest := -INF
	for i in steps + 1:
		var s := lerpf(b_in, b_out, float(i) / steps)
		for x: float in [-7.0, 7.0]:
			var p := t.to_world(s, x, 0.0)
			var y := _surface_under(verts, p)
			if is_nan(y):
				dry += 1
				if dry == 1:
					_check(false, "no water under the bridge's edge at s %.1f x %.1f" % [s, x])
				continue
			var depth := p.y - y
			shallowest = minf(shallowest, depth)
			deepest = maxf(deepest, depth)
			if i == 0 or i == steps:
				_check(depth <= WATER_MAX_AT_ENDS, "the water is %.2f m below the road at the bridge's end (s %.1f)" % [depth, s])
	_check(dry == 0, "%d points under the bridge's edges have no water below them" % dry)
	_check(shallowest >= WATER_MIN, "the water comes to %.2f m below the road (at least %.1f: the deck is 0.5 m thick)" % [shallowest, WATER_MIN])
	_check(deepest <= WATER_MAX, "the water is %.2f m below the road somewhere (at most %.1f)" % [deepest, WATER_MAX])
	# the lawns: there to either side of the road before the pond and after it, and
	# nowhere over the water the bridge crosses
	var lawns := garden.get_node_or_null("Lawns") as MeshInstance3D
	if lawns == null:
		return
	var ground := _vertices(lawns.mesh)
	var lawn_xf := garden.transform * lawns.transform
	for i in ground.size():
		ground[i] = lawn_xf * ground[i]
	var s_gate := float(level.features["moon_gate"])
	for spot: Vector2 in [Vector2(s_gate - 30.0, -26.0), Vector2(s_gate - 30.0, 26.0), Vector2(b_out + 30.0, -32.0), Vector2(b_out + 30.0, 36.0)]:
		var y := _surface_under(ground, t.to_world(spot.x, spot.y, 0.0))
		_check(not is_nan(y) and absf(y - TaipeiSky.GROUND_Y) < 0.2, "no lawn at the city's ground level at s %.0f x %.0f" % [spot.x, spot.y])
	for i in steps + 1:
		var s := lerpf(b_in, b_out, float(i) / steps)
		for x: float in [-7.0, 7.0]:
			if not is_nan(_surface_under(ground, t.to_world(s, x, 0.0))):
				_check(false, "the lawn covers the water under the bridge's edge at s %.1f x %.1f" % [s, x])
				return


# Height of the triangle of `verts` that is under (or over) world point p, NAN if none.
func _surface_under(verts: PackedVector3Array, p: Vector3) -> float:
	var q := Vector2(p.x, p.z)
	var k := 0
	while k + 2 < verts.size():
		var a := verts[k]
		var b := verts[k + 1]
		var c := verts[k + 2]
		k += 3
		if Geometry2D.point_is_inside_triangle(q, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)):
			var w := Geometry3D.get_triangle_barycentric_coords(Vector3(q.x, 0.0, q.y), Vector3(a.x, 0.0, a.z), Vector3(b.x, 0.0, b.z), Vector3(c.x, 0.0, c.z))
			return a.y * w.x + b.y * w.y + c.y * w.z
	return NAN


# --- building it -------------------------------------------------------------------------

# Two more builds: quick enough, and the same as each other and as the level's own.
func _test_build(level: Level, garden: Node3D) -> void:
	var best := INF
	var builds: Array[Node3D] = []
	for i in 2:
		var t0 := Time.get_ticks_usec()
		builds.append(TaipeiGarden.build(level))
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
	print("  garden: built in %.1f ms" % best)
	_check(best < MAX_BUILD_MS, "build took %.1f ms (budget %.0f)" % [best, MAX_BUILD_MS])
	_check(builds[0].name == "Garden", "build() returns a node called '%s'" % builds[0].name)
	_check(_fingerprint(builds[0]) == _fingerprint(builds[1]), "two builds of the garden differ")
	_check(_fingerprint(builds[0]) == _fingerprint(garden), "a build of the garden differs from the one in the level")
	for node in builds:
		node.free()


# Everything that makes a build what it is: names, kinds, vertices, colours, instances.
func _fingerprint(garden: Node3D) -> Array:
	var out: Array = []
	for c in garden.get_children():
		var node := c as Node3D
		# (where it is, not how it is turned: the schools of koi turn as the game runs)
		out.append([String(c.name), c.get_class(), node.position])
		var mesh: Mesh = null
		if c is MeshInstance3D:
			mesh = (c as MeshInstance3D).mesh
		elif c is MultiMeshInstance3D:
			mesh = (c as MultiMeshInstance3D).multimesh.mesh
			out.append((c as MultiMeshInstance3D).multimesh.instance_count)
			out.append(_xforms(c))
		if mesh != null and mesh.get_surface_count() > 0:
			var arr := mesh.surface_get_arrays(0)
			out.append(arr[Mesh.ARRAY_VERTEX])
			out.append(arr[Mesh.ARRAY_TEX_UV])
			out.append(arr[Mesh.ARRAY_TEX_UV2])
	return out


func _test_lettering() -> void:
	_check(not TaipeiGarden.LETTERING.is_empty(), "the garden lists no lettering")
	for text in TaipeiGarden.LETTERING:
		for ch in text:
			_check(StrokeFont.has(ch), "the stroke font has no '%s' (in '%s')" % [ch, text])
	# the brief's five: flower, water, mountain-water, moon, tea, and the one Latin board
	for text: String in ["花", "水", "山水", "月", "茶", "JADE", "GARDEN"]:
		_check(TaipeiGarden.LETTERING.has(text), "the garden does not write '%s'" % text)


# --- helpers -----------------------------------------------------------------------------

func _vertices(mesh: Mesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _triangles(mesh: Mesh) -> int:
	@warning_ignore("integer_division")
	return _vertices(mesh).size() / 3


# Where a MultiMesh's instances are (LevelMat leaves them on the node: a MultiMesh cannot
# be read back under --headless).
func _xforms(node: Node) -> Array:
	var known: Variant = node.get_meta(&"xforms", [])
	return known if known is Array else []
