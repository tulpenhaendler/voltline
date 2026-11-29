extends SceneTree
## The landmarks of Neo Taipei (level/taipei/taipei_landmarks.gd and landmark_*.gd): the
## twin towers of the Sky Bridge, the river, the Ferris wheel, the sky lanterns and the
## dragon. Checked on the built level: nothing in the driving corridor of either lap
## (the wheel at several angles of its turn), every landmark inside its zone of the city
## and above the city's ground, the structure the road needs where it leaves the street
## (the wall behind the upright road, the roof under the deck, a bridge between the
## towers, the wheel's rims either side of the loop, an empty tube round the barrel
## roll), budgets, build time, determinism, the MultiMeshes and the lettering. What it
## looks like is checked by tests/shot_level_taipei_landmarks.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_landmarks.gd

const MAX_TRIANGLES := 75000
const MAX_MESH_NODES := 18
const MAX_MULTIMESH_NODES := 12
const MAX_BUILD_MS := 400.0
const PARTS: Array[String] = ["Towers", "River", "Wheel", "Lanterns", "Dragon"]
## The zones of the art brief: [x0, x1, z0, z1] in world metres.
const ZONE_TOWERS: Array[float] = [545.0, 760.0, -300.0, -152.0]
const ZONE_WHEEL: Array[float] = [130.0, 335.0, -130.0, 30.0]
const ZONE_DRAGON: Array[float] = [-60.0, 135.0, 105.0, 240.0]
const ZONE_RUN: Array[float] = [62.0, 135.0, -30.0, 105.0]
const RIVER_FROM_X := 760.0
const SWEEP_CENTRE := Vector2(766.0, -140.0)
const SWEEP_INSIDE := 62.0
const TUBE := 14.5                 ## nothing closer to the centre line of the barrel roll

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(what)


func _initialize() -> void:
	var level := Level.new()
	level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(level)
	level.build()
	var node := level.scenery.get_node_or_null("Landmarks") as Node3D
	_check(node != null, "there is no node Landmarks under the level's scenery")
	if node != null:
		var names := PackedStringArray()
		for c in node.get_children():
			names.append(String(c.name))
		_check(names == PackedStringArray(PARTS), "the children of Landmarks are %s, not %s" % [str(names), str(PARTS)])
		if names == PackedStringArray(PARTS):
			_test_budgets(level, node)
			_test_corridor(level, node)
			_test_zones(level, node)
			_test_towers(level, node.get_node("Towers"))
			_test_wheel(level, node.get_node("Wheel"))
			_test_lanterns(level, node)
			_test_dragon(level, node.get_node("Dragon"))
			_test_water(level, node)
			_test_multimeshes(node)
			_test_determinism(level, node)
	_test_texts()
	level.free()
	if _fails.is_empty():
		print("TEST level_taipei_landmarks: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_landmarks: FAIL (%d)" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

# Every triangle under `node` as world-space corners (three to a triangle); the instances
# of a MultiMesh where LevelMat left them on the node.
func _triangles(node: Node, xf: Transform3D, out: PackedVector3Array) -> void:
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			for si in mesh.get_surface_count():
				var v: PackedVector3Array = mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				for p in v:
					out.append(xf * p)
	elif node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		var spots: Array = node.get_meta(&"xforms", [])
		if mm != null and mm.mesh != null:
			var v: PackedVector3Array = mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for spot: Transform3D in spots:
				var at := xf * spot
				for p in v:
					out.append(at * p)
	for c in node.get_children():
		_triangles(c, xf * (c as Node3D).transform if c is Node3D else xf, out)


func _all(node: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	_triangles(node, node.transform, out)
	return out


func _count(node: Node, kind: String) -> int:
	var n := 1 if node.get_class() == kind else 0
	for c in node.get_children():
		n += _count(c, kind)
	return n


# Distances at which the ray from `from` along the unit vector `dir` meets the triangles
# `tris`, up to `reach`.
func _ray(tris: PackedVector3Array, from: Vector3, dir: Vector3, reach: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var to := from + dir * reach
	var lo := from.min(to) - Vector3.ONE * 0.01
	var hi := from.max(to) + Vector3.ONE * 0.01
	var k := 0
	var n := tris.size()
	while k + 2 < n:
		var a := tris[k]
		var b := tris[k + 1]
		var c := tris[k + 2]
		k += 3
		if maxf(a.x, maxf(b.x, c.x)) < lo.x or minf(a.x, minf(b.x, c.x)) > hi.x or maxf(a.y, maxf(b.y, c.y)) < lo.y \
				or minf(a.y, minf(b.y, c.y)) > hi.y or maxf(a.z, maxf(b.z, c.z)) < lo.z or minf(a.z, minf(b.z, c.z)) > hi.z:
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, dir, a, b, c)
		if hit == null:
			# (the triangle seen from behind: Geometry3D tests one side only)
			hit = Geometry3D.ray_intersects_triangle(from, dir, a, c, b)
		if hit != null:
			var d := from.distance_to(hit)
			if d <= reach:
				out.append(d)
	return out


func _in_box(p: Vector3, box: Array[float], slack: float = 0.01) -> bool:
	return p.x >= box[0] - slack and p.x <= box[1] + slack and p.z >= box[2] - slack and p.z <= box[3] + slack


# The s between s0 and s1 at which the road is y metres above the street (the road rises
# from s0 to s1, or falls: either way).
func _s_at_height(t: TrackPath, s0: float, s1: float, y: float) -> float:
	var a := s0
	var b := s1
	var rising := t.pos_at(s1).y > t.pos_at(s0).y
	for _i in 30:
		var m := (a + b) * 0.5
		if (t.pos_at(m).y < y) == rising:
			a = m
		else:
			b = m
	return (a + b) * 0.5


# ---------------------------------------------------------------------------
# the tests
# ---------------------------------------------------------------------------

func _test_budgets(level: Level, node: Node3D) -> void:
	var total := 0
	for c in node.get_children():
		@warning_ignore("integer_division")
		var tris := _all(c as Node3D).size() / 3
		total += tris
		print("  %-8s %6d triangles, %d meshes, %d multimeshes" % [c.name, tris, _count(c, "MeshInstance3D"), _count(c, "MultiMeshInstance3D")])
	var meshes := _count(node, "MeshInstance3D")
	var multis := _count(node, "MultiMeshInstance3D")
	print("  landmarks: %d triangles, %d MeshInstance3D, %d MultiMeshInstance3D" % [total, meshes, multis])
	_check(total > 20000 and total <= MAX_TRIANGLES, "%d triangles (budget %d)" % [total, MAX_TRIANGLES])
	_check(meshes <= MAX_MESH_NODES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESH_NODES])
	_check(multis <= MAX_MULTIMESH_NODES, "%d MultiMeshInstance3D (budget %d)" % [multis, MAX_MULTIMESH_NODES])
	# build time: each landmark alone and the whole piece, the best of three
	var whole := 1.0e9
	for script: Script in [LandmarkTowers, LandmarkRiver, LandmarkWheel, LandmarkLanterns, LandmarkDragon, TaipeiLandmarks]:
		var best := 1.0e9
		for _i in 3:
			var t0 := Time.get_ticks_usec()
			var built: Node3D = script.call(&"build", level)
			best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
			built.free()
		print("  build %-22s %6.1f ms" % [script.resource_path.get_file(), best])
		whole = best
	_check(whole < MAX_BUILD_MS, "the landmarks build in %.0f ms (budget %.0f)" % [whole, MAX_BUILD_MS])


func _test_corridor(level: Level, node: Node3D) -> void:
	for c in node.get_children():
		var t0 := Time.get_ticks_msec()
		var rep := TaipeiKit.corridor_report(c)
		print("  %-8s %d probes, %d in the corridor (%d ms)" % [c.name, int(rep["probes"]), int(rep["hits"]), Time.get_ticks_msec() - t0])
		_check(int(rep["unchecked"]) == 0, "%s: MultiMesh %s was not made by LevelMat, its instances cannot be checked" % [c.name, str(rep["first_unchecked"])])
		if int(rep["hits"]) > 0:
			var at: Dictionary = rep["first_coords"]
			_check(false, "%s: %d probes inside the corridor, first in %s at %s (lap %d s %.1f x %.1f h %.1f)" % [c.name, int(rep["hits"]),
					str(rep["first_node"]), str(rep["first"]), int(at["lap"]), float(at["s"]), float(at["x"]), float(at["h"])])
	# the wheel turns: what turns must be clear of the corridor wherever it is
	var spin := node.get_node("Wheel/Spin") as LandmarkWheelSpin
	var gondolas := node.get_node("Wheel/Gondolas") as MultiMeshInstance3D
	var fr := LandmarkWheel.frame(level)
	var cabin: PackedVector3Array = gondolas.multimesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	# (it looks the same every sixteenth of a turn: three places inside one such step, in
	# different quarters of the turn, and it has been at 0 above)
	var step := TAU / LandmarkWheel.GONDOLAS
	for angle: float in [step * 0.25, PI * 0.5 + step * 0.5, PI + step * 0.75]:
		spin.place(angle)
		var rep := TaipeiKit.corridor_report(spin)
		_check(int(rep["hits"]) == 0 and int(rep["unchecked"]) == 0, "the wheel turned by %.2f rad: %d probes of its rims inside the corridor" % [angle, int(rep["hits"])])
		var inside := 0
		for spot in LandmarkWheelSpin.gondola_spots(fr["xf"], LandmarkWheel.RADIUS, LandmarkWheel.RIM_OUT + LandmarkWheel.GONDOLA_OUT, LandmarkWheel.GONDOLAS, angle):
			for p in cabin:
				if TaipeiKit.in_corridor(spot * p):
					inside += 1
		_check(inside == 0, "the wheel turned by %.2f rad: %d gondola vertices inside the corridor" % [angle, inside])
	spin.place(0.0)


# Every vertex inside its landmark's zone of the city, and nothing under the city's
# ground (it is drawn by the sky: whatever is under it shows through), except in the river.
func _test_zones(level: Level, node: Node3D) -> void:
	var river := LandmarkRiver.frame(level)
	var river_xf: Transform3D = river["xf"]
	var bank_x := float(river["radius"]) + LandmarkRiver.BANK
	for c in node.get_children():
		var outside := 0
		var under := 0
		var first := Vector3.ZERO
		var lowest := 0.0
		for p in _all(c as Node3D):
			var ok := true
			match String(c.name):
				"Towers":
					ok = _in_box(p, ZONE_TOWERS)
				"River":
					ok = p.x >= RIVER_FROM_X - 0.01 or Vector2(p.x, p.z).distance_to(SWEEP_CENTRE) <= SWEEP_INSIDE
				"Wheel", "Lanterns":
					ok = _in_box(p, ZONE_WHEEL)
				"Dragon":
					ok = _in_box(p, ZONE_DRAGON) or _in_box(p, ZONE_RUN)
			if not ok:
				if outside == 0:
					first = p
				outside += 1
			var floor_y := TaipeiSky.GROUND_Y - 0.25
			if String(c.name) == "River" and (river_xf.affine_inverse() * p).x >= bank_x - 0.5:
				floor_y = LandmarkRiver.WATER_Y - 0.05
			if p.y < floor_y:
				under += 1
				lowest = minf(lowest, p.y)
		_check(outside == 0, "%s: %d vertices outside its zone, the first at %s" % [c.name, outside, str(first)])
		_check(under == 0, "%s: %d vertices under the city's ground, down to y = %.2f" % [c.name, under, lowest])


func _test_towers(level: Level, towers: Node3D) -> void:
	var t := level.track
	var f := level.features
	var tris := _all(towers)
	# the wall behind the upright road, across the whole road, on the way up and on the way down
	for stretch: Array in [["climb", "sky_up_in", "sky_up_out"], ["descent", "sky_down_in", "sky_down_out"]]:
		var s0 := float(f[stretch[1]])
		var s1 := float(f[stretch[2]])
		var missing := 0
		var y := 30.0
		while y <= 62.0:
			var s := _s_at_height(t, s0, s1, y)
			for x: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
				var hits := _ray(tris, t.to_world(s, x, 0.0), -t.up_at(s), 3.0)
				var nearest := INF
				for d in hits:
					nearest = minf(nearest, d)
				if nearest < 0.5 or nearest > 1.2:
					missing += 1
			y += 4.0
		_check(missing == 0, "the %s: at %d of 45 places there is no wall 0.5 to 1.2 m behind the road" % [stretch[0], missing])
	# a roof under the deck where it lies on a tower
	var deck_in := float(f["deck_in"])
	var deck_out := float(f["deck_out"])
	for s: float in [deck_in + 2.0, deck_in + 8.0, deck_in + 14.0, deck_out - 14.0, deck_out - 8.0, deck_out - 2.0]:
		for x: float in [-8.0, 0.0, 8.0]:
			var nearest := INF
			for d in _ray(tris, t.to_world(s, x, 0.0), -t.up_at(s), 3.0):
				nearest = minf(nearest, d)
			_check(nearest >= 0.5 and nearest <= 1.2, "no roof 0.5 to 1.2 m under the deck at s = %.0f, x = %.0f (nearest %.2f)" % [s, x, nearest])
	# between the towers it is a bridge: what carries the deck in the middle of the span is
	# within 6 m of the road, and under that there is air down to the street
	var mid := (deck_in + deck_out) * 0.5
	var carried := false
	for x: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
		var from := t.to_world(mid, x, 0.0)
		for d in _ray(tris, from, Vector3.DOWN, from.y - TaipeiSky.GROUND_Y + 1.0):
			_check(d <= 6.0, "under the middle of the span (x = %.0f) there is something %.1f m below the road" % [x, d])
			if d >= 0.5:
				carried = true
	_check(carried, "nothing carries the deck in the middle of the span")
	# nothing of the towers stands in the air over the deck inside the corridor's width, lower than a jump reaches
	for s: float in [deck_in + 4.0, mid, deck_out - 4.0]:
		for x: float in [-9.0, 0.0, 9.0]:
			for d in _ray(tris, t.to_world(s, x, 0.3), Vector3.UP, 30.0):
				_check(d >= TaipeiKit.CORRIDOR_TOP - 0.3, "over the deck at s = %.0f, x = %.0f there is something %.1f m above the road" % [s, x, d + 0.3])
	# each tower is tall: a spire well over the deck
	var top_west := 0.0
	var top_east := 0.0
	var split := (t.pos_at(deck_in).x + t.pos_at(deck_out).x) * 0.5
	for p in tris:
		if p.x < split:
			top_west = maxf(top_west, p.y)
		else:
			top_east = maxf(top_east, p.y)
	_check(top_west >= 125.0 and top_west <= 142.0 and top_east >= 125.0 and top_east <= 142.0, "the spires end at %.0f and %.0f m (125 to 140)" % [top_west, top_east])


func _test_wheel(level: Level, wheel: Node3D) -> void:
	var t := level.track
	var s_in := float(level.features["loop_in"])
	var s_out := float(level.features["loop_out"])
	var fr := LandmarkWheel.frame(level)
	var xf: Transform3D = fr["xf"]
	var inv := xf.affine_inverse()
	var loop_mid: Vector3 = fr["loop"]
	var loop_r: float = fr["loop_radius"]
	# how far the road's corridor reaches along the loop's axis, to either side
	var reach := 0.0
	var s := s_in - 30.0
	while s <= s_out + 30.0:
		var hw := t.half_width_at(s) + TaipeiKit.CORRIDOR_SIDE
		for x: float in [-hw, hw]:
			reach = maxf(reach, absf((inv * t.to_world(s, x, 0.0)).z))
		s += 2.0
	var rims := wheel.get_node("Spin/Rims") as MeshInstance3D
	var near := 0
	var far := 0
	var closest := INF
	var rim_r := 0.0
	for p in _all(rims):
		var q := (wheel.get_node("Spin") as Node3D).transform * p
		var local := inv * q
		closest = minf(closest, absf(local.z))
		rim_r = maxf(rim_r, Vector2(local.x, local.y).length())
		if local.z > 0.0:
			near += 1
		else:
			far += 1
	_check(near > 300 and far > 300, "the wheel does not have a rim on each side of the loop (%d and %d vertices)" % [near, far])
	_check(closest > reach, "a rim comes within %.1f m of the loop's middle along its axis; the corridor reaches %.1f m" % [closest, reach])
	_check(rim_r > loop_r + 4.0, "the rims (radius %.1f) are not bigger than the loop (radius %.1f)" % [rim_r, loop_r])
	# The axle goes through the loop, from beyond one rim to beyond the other, inside the
	# core the corridor leaves free (the road's corridor reaches CORRIDOR_TOP in from the
	# loop). It is above the loop's middle: see LandmarkWheel on why the hub is where it is.
	var core := loop_r - TaipeiKit.CORRIDOR_TOP
	var axle := _all(wheel.get_node("Axle") as Node3D)
	var z_lo := INF
	var z_hi := -INF
	var off_middle := 0.0
	for p in axle:
		var local := inv * p
		z_lo = minf(z_lo, local.z)
		z_hi = maxf(z_hi, local.z)
		off_middle = maxf(off_middle, Vector2(local.x - loop_mid.x, local.y - loop_mid.y).length())
	print("  wheel: hub %.1f m above the middle of the loop, the axle reaches %.1f m from it; the free core is %.1f m" % [-loop_mid.y, off_middle, core])
	_check(not axle.is_empty() and z_lo < -LandmarkWheel.RIM_OUT and z_hi > LandmarkWheel.RIM_OUT, "the axle does not reach from rim to rim")
	_check(off_middle < core - 1.0, "the axle reaches %.1f m from the middle of the loop: the free core is only %.1f m" % [off_middle, core])
	# gondolas: on both rims, upright, none under the street at any angle
	var spots := LandmarkWheelSpin.gondola_spots(xf, LandmarkWheel.RADIUS, LandmarkWheel.RIM_OUT + LandmarkWheel.GONDOLA_OUT, LandmarkWheel.GONDOLAS, 0.7)
	_check(spots.size() >= 20, "%d gondolas" % spots.size())
	var lowest := INF
	for spot in spots:
		_check(spot.basis.y.dot(Vector3.UP) > 0.999, "a gondola does not hang upright")
		lowest = minf(lowest, spot.origin.y)
	_check(xf.origin.y - LandmarkWheel.RADIUS - LandmarkWheel.GONDOLA_DROP > TaipeiSky.GROUND_Y, "the lowest gondola goes under the city's ground")
	_check(lowest > TaipeiSky.GROUND_Y + LandmarkWheel.GONDOLA_DROP, "a gondola's pivot is at y = %.1f" % lowest)


func _test_lanterns(level: Level, node: Node3D) -> void:
	var t := level.track
	var a := t.pos_at(float(level.features["cork_in"]))
	var b := t.pos_at(float(level.features["cork_out"]))
	# nothing of any landmark inside the tube the rolling road sweeps: every triangle is
	# probed at its corners, the middles of its sides and its middle
	var close := 0
	var nearest := INF
	var first := Vector3.ZERO
	var reach := a.distance_to(b)
	for c in node.get_children():
		var tris := _all(c as Node3D)
		var k := 0
		while k + 2 < tris.size():
			var p0 := tris[k]
			var p1 := tris[k + 1]
			var p2 := tris[k + 2]
			k += 3
			if minf(p0.distance_to(a), minf(p1.distance_to(a), p2.distance_to(a))) > reach + 120.0:
				continue
			for p: Vector3 in [p0, p1, p2, (p0 + p1) * 0.5, (p1 + p2) * 0.5, (p2 + p0) * 0.5, (p0 + p1 + p2) / 3.0]:
				var d := p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b))
				if d < TUBE:
					if close == 0:
						first = p
					close += 1
				nearest = minf(nearest, d)
	_check(close == 0, "%d points closer than %.1f m to the centre line of the barrel roll, the first at %s" % [close, TUBE, str(first)])
	# the lanterns: a cloud round the tube
	var sky := node.get_node("Lanterns/SkyLanterns") as MultiMeshInstance3D
	var spots: Array = sky.get_meta(&"xforms", [])
	var within := 0
	var flying := 0
	var top := 0.0
	var low := INF
	for spot: Transform3D in spots:
		var d := spot.origin.distance_to(Geometry3D.get_closest_point_to_segment(spot.origin, a, b))
		if d <= 60.0:
			within += 1
		if spot.origin.y > 2.0:
			flying += 1
			top = maxf(top, spot.origin.y)
			low = minf(low, spot.origin.y)
	print("  lanterns: %d instances, %d within 60 m of the barrel roll, %d in the air from %.1f to %.1f m; nothing closer than %.1f m" % [spots.size(),
			within, flying, low, top, nearest])
	_check(within >= 120, "%d lantern instances within 60 m of the barrel roll (at least 120)" % within)
	_check(flying >= 120 and flying <= 160, "%d lanterns in the air (120 to 160)" % flying)
	_check(low >= 3.0 and top <= 70.0, "the lanterns fly from %.1f to %.1f m (3 to 70)" % [low, top])
	_check(sky.multimesh.use_custom_data, "the sky lanterns carry no tints and flicker phases")


func _test_dragon(level: Level, dragon: Node3D) -> void:
	var at := LandmarkDragon.place(level)
	var centre: Vector3 = at["centre"]
	var free: float = at["free"]
	var body := _all(dragon.get_node("Body") as Node3D)
	var widest := 0.0
	var top := 0.0
	for p in body:
		widest = maxf(widest, Vector2(p.x - centre.x, p.z - centre.z).length())
		top = maxf(top, p.y)
	print("  dragon: %.1f m tall, within %.1f m of the middle of the hairpin (the free disc is %.1f m)" % [top, widest, free])
	_check(not body.is_empty() and widest <= free + 0.05, "the dragon reaches %.1f m from the middle of the hairpin: the free disc is %.1f m" % [widest, free])
	_check(top >= 18.0, "the dragon is %.1f m tall (at least 18)" % top)
	_check(free > 15.0, "the hairpin leaves a disc of only %.1f m" % free)


# Water (LevelMat.toon_water) where the river and the dragon's pool are.
func _test_water(level: Level, node: Node3D) -> void:
	var river := LandmarkRiver.frame(level)
	var river_xf: Transform3D = river["xf"]
	var mid_river := river_xf * Vector3(float(river["radius"]) + LandmarkRiver.BANK + LandmarkRiver.WIDTH * 0.5, 0.0, 0.0)
	var pool: Vector3 = LandmarkDragon.place(level)["centre"]
	for spot: Array in [["River/Water", mid_river, "the river"], ["Dragon/Pool", pool, "the dragon's pool"]]:
		var mi := node.get_node_or_null(String(spot[0])) as MeshInstance3D
		_check(mi != null and mi.mesh != null, "there is no %s" % spot[0])
		if mi == null or mi.mesh == null:
			continue
		var mat := mi.mesh.surface_get_material(0) as ShaderMaterial
		_check(mat != null and mat.shader != null and mat.shader.resource_path == LevelMat.TOON_WATER_SHADER, "%s is not drawn with the water shader" % spot[0])
		var where: Vector3 = spot[1]
		_check(not _ray(_all(mi), Vector3(where.x, 50.0, where.z), Vector3.DOWN, 60.0).is_empty(), "there is no water in the middle of %s" % spot[2])


func _test_multimeshes(node: Node3D) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MultiMeshInstance3D:
			var mm := (n as MultiMeshInstance3D).multimesh
			_check(mm != null and mm.mesh != null and mm.instance_count > 0, "MultiMesh %s is empty" % n.name)
			if mm == null:
				continue
			_check(not mm.use_custom_data or mm.use_colors, "MultiMesh %s has custom data without instance colours" % n.name)
			var spots: Array = n.get_meta(&"xforms", [])
			_check(spots.size() == mm.instance_count, "MultiMesh %s: %d transforms known for %d instances" % [n.name, spots.size(), mm.instance_count])
		for c in n.get_children():
			stack.append(c)


# Two builds are the same, vertex for vertex.
func _test_determinism(level: Level, node: Node3D) -> void:
	var again := TaipeiLandmarks.build(level)
	var a := _all(node)
	var b := _all(again)
	_check(a.size() == b.size(), "a second build has %d vertices, the first %d" % [b.size(), a.size()])
	if a.size() == b.size():
		var differ := 0
		for i in a.size():
			if not a[i].is_equal_approx(b[i]):
				differ += 1
		_check(differ == 0, "a second build differs in %d vertices" % differ)
	_check(_signature(node) == _signature(again), "a second build has other nodes, colours or instance data")
	again.free()


# names, kinds, fill colours and instance counts of everything under node
func _signature(node: Node) -> String:
	var out := "%s:%s" % [node.name, node.get_class()]
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			out += "/%d" % hash(mesh.surface_get_arrays(si)[Mesh.ARRAY_TEX_UV2])
	elif node is MultiMeshInstance3D:
		out += "/%d/%d" % [(node as MultiMeshInstance3D).multimesh.instance_count, hash(node.get_meta(&"xforms", []))]
	for c in node.get_children():
		out += " " + _signature(c)
	return out


func _test_texts() -> void:
	var texts := TaipeiLandmarks.texts()
	_check(texts.size() >= 8, "the landmarks name only %d texts" % texts.size())
	for text in texts:
		for ch in text:
			_check(StrokeFont.has(ch), "the font has no '%s' (in \"%s\")" % [ch, text])
