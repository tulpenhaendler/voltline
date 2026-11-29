extends SceneTree
## Neo Taipei as a built level: Level.build() with its dresser (sky, street, scenery
## pieces), the batteries on the lap each belongs to, the budgets, and the rule that
## nothing of the scenery is inside the driving corridor of either lap (TaipeiKit).
##
##   Godot --headless --path . --script res://tests/test_level_taipei_build.gd

const MAX_TRIANGLES := 420000
const MAX_MESH_NODES := 260        ## MeshInstance3D + MultiMeshInstance3D outside the batteries
const MAX_BUILD_MS := 8000

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _initialize() -> void:
	_test_kit()
	_test_level()
	if _fails.is_empty():
		print("TEST level_taipei_build: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_build: FAIL (%d)" % _fails.size())
		quit(1)


# TaipeiKit: frames and the corridor.
func _test_kit() -> void:
	var laps := TaipeiKit.laps()
	_check(laps.size() == 2 and laps[0] == TaipeiLayout.track() and laps[1] == TaipeiLayout.alt_track(), "laps() is not [main, alt]")
	var t := laps[0]
	var alt := laps[1]
	var f: Dictionary = TaipeiLayout.features()
	var af: Dictionary = TaipeiLayout.alt_features()
	# on, beside and above the road, all round the lap (the loop, the vertical faces and the barrel roll included)
	var s := 0.0
	while s < t.length:
		var hw := t.half_width_at(s)
		_check(TaipeiKit.in_corridor(t.to_world(s, 0.0, 1.0)), "a point 1 m over the centre line at s=%.0f is not in the corridor" % s)
		_check(TaipeiKit.in_corridor(t.to_world(s, hw + 1.5, 3.0)), "a point 1.5 m beside the road at s=%.0f is not in the corridor" % s)
		_check(not TaipeiKit.in_corridor(t.to_world(s, hw + 3.5, 14.0)), "a point 3.5 m beside and 14 m over the road at s=%.0f is in the corridor" % s)
		s += 37.0
	# both branches of the fork
	var mid_alt := (float(af["roof_in"]) + float(af["open_out"])) * 0.5
	var on_roof := TaipeiKit.corridor_coords(alt.to_world(mid_alt, 0.0, 2.0))
	_check(not on_roof.is_empty() and int(on_roof.get("lap", -1)) == 1, "a point over the skyway is not in the alt lap's corridor")
	var mid_main := (float(f["chicane_in"]) + float(f["chicane_out"])) * 0.5
	var on_street := TaipeiKit.corridor_coords(t.to_world(mid_main, 0.0, 2.0))
	_check(not on_street.is_empty() and int(on_street.get("lap", -1)) == 0, "a point over Market Street is not in the main lap's corridor")
	# the island between the branches is free
	var a := t.to_world(mid_main, 0.0, 2.0)
	var b := alt.to_world(mid_alt, 0.0, 2.0)
	var island := Vector3((a.x + b.x) * 0.5, 2.0, (a.z + b.z) * 0.5)
	_check(not TaipeiKit.in_corridor(island), "the middle of the island between the branches counts as corridor")
	# frames
	var fr := TaipeiKit.frame(t, 100.0, 3.0, 2.0)
	_check(fr.origin.distance_to(t.to_world(100.0, 3.0, 2.0)) < 1.0e-3, "frame() origin")
	_check(fr.basis.y.dot(t.up_at(100.0)) > 0.9999 and (-fr.basis.z).dot(t.fwd_at(100.0)) > 0.9999, "frame() axes")
	var turned := TaipeiKit.frame(t, 100.0, 0.0, 0.0, 90.0)
	_check((-turned.basis.z).dot(-t.right_at(100.0)) > 0.999, "frame() yaw + is not a turn to the left")
	var st := TaipeiKit.standing(t, float(f["hair_in"]) + 40.0, 14.0)
	_check(absf(st.origin.y - TaipeiSky.GROUND_Y) < 1.0e-4 and st.basis.y.dot(Vector3.UP) > 0.9999, "standing() is not upright on the ground")
	var wall := TaipeiKit.standing(t, (float(f["sky_up_in"]) + float(f["sky_up_out"])) * 0.5, 0.0)
	_check(wall.basis.is_finite() and wall.basis.y.dot(Vector3.UP) > 0.9999, "standing() on the vertical road")
	# corridor_report on a box put on the road, and on one put well aside
	var box := MeshInstance3D.new()
	box.mesh = Wire.box(Vector3(2.0, 2.0, 2.0))
	box.position = t.to_world(60.0, 0.0, 1.5)
	var rep := TaipeiKit.corridor_report(box)
	_check(int(rep["hits"]) > 0 and int(rep["probes"]) >= int(rep["hits"]), "a box on the road is not reported")
	box.position = t.to_world(60.0, 30.0, 1.5)
	_check(TaipeiKit.corridor_hits(box) == 0, "a box 30 m beside the road is reported")
	box.free()
	# MultiMesh instances are probed where LevelMat put them (they cannot be read back headless)
	var spots: Array[Transform3D] = [Transform3D(Basis.IDENTITY, t.to_world(60.0, 30.0, 1.5)), Transform3D(Basis.IDENTITY, t.to_world(90.0, 1.0, 1.5))]
	var many := LevelMat.toon_multimesh("Probe", Wire.box(Vector3(1.0, 1.0, 1.0)), LevelMat.toon(), spots)
	var mrep := TaipeiKit.corridor_report(many)
	_check(int(mrep["hits"]) > 0 and int(mrep["unchecked"]) == 0, "a MultiMesh instance on the road is not reported")
	spots[1] = Transform3D(Basis.IDENTITY, t.to_world(90.0, 30.0, 1.5))
	var aside := LevelMat.toon_multimesh("Probe", Wire.box(Vector3(1.0, 1.0, 1.0)), LevelMat.toon(), spots)
	_check(TaipeiKit.corridor_hits(aside) == 0, "MultiMesh instances beside the road are reported")
	many.free()
	aside.free()


func _test_level() -> void:
	_check(LevelCatalog.has(LevelCatalog.NEO_TAIPEI), "Neo Taipei is not in the catalogue")
	_check(LevelCatalog.dresser(LevelCatalog.NEO_TAIPEI) == TaipeiDresser, "its dresser is not TaipeiDresser")
	var t0 := Time.get_ticks_msec()
	var level := Level.new()
	level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(level)
	level.build()
	var build_ms := Time.get_ticks_msec() - t0
	var stats := level.stats()
	print("  neo_taipei built in %d ms: %s" % [build_ms, str(stats)])
	_check(level.track == TaipeiLayout.track(), "level.track is not the layout's cached lap")
	_check(level.environment != null and level.is_ancestor_of(level.environment), "no environment")
	_check(level.track_root != null and level.is_ancestor_of(level.track_root), "no road")
	_check(level.scenery != null and level.is_ancestor_of(level.scenery), "no scenery node")
	_check(level.batteries.size() == level.battery_nodes.size() and level.batteries.size() >= 20, "batteries and their nodes do not match")
	_check(level.grid_slots.size() == 8, "grid slots")
	_check(level.sections.size() == TaipeiLayout.SECTIONS.size(), "sections")
	_check(int(stats["triangles"]) > 20000 and int(stats["triangles"]) < MAX_TRIANGLES, "triangle budget: %d" % int(stats["triangles"]))
	_check(build_ms < MAX_BUILD_MS, "build took %d ms" % build_ms)
	var sky_env := level.environment.environment
	_check(sky_env != null and sky_env.sky != null and (sky_env.sky.sky_material as ShaderMaterial).shader.resource_path == TaipeiSky.SKY_SHADER, "the sky is not Neo Taipei's")

	# every battery sits on its own lap, upright on that road
	var on_alt := 0
	for i in level.batteries.size():
		var b: Dictionary = level.batteries[i]
		var lap := level.lap_of(b)
		if b.has("fork"):
			on_alt += 1
		var node := level.battery_nodes[i]
		_check(node.transform.origin.distance_to(lap.to_world(b["s"], b["x"], b["h"])) < 0.01, "battery %d is not at its place on its lap" % i)
		_check(node.transform.basis.y.dot(lap.up_at(b["s"])) > 0.999, "battery %d is not upright on its road" % i)
	_check(on_alt >= 2, "no batteries on the skyway")

	# node budget (the batteries apart) and the MultiMesh rule of the OpenGL renderer
	var mesh_nodes := 0
	var stack: Array[Node] = [level]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == level.battery_root:
			continue
		if n is MeshInstance3D or n is MultiMeshInstance3D:
			mesh_nodes += 1
		if n is MultiMeshInstance3D:
			var mm := (n as MultiMeshInstance3D).multimesh
			if mm != null and mm.use_custom_data:
				_check(mm.use_colors, "MultiMesh %s has custom data without instance colours" % n.name)
		for c in n.get_children():
			stack.append(c)
	print("  %d mesh nodes outside the batteries" % mesh_nodes)
	_check(mesh_nodes <= MAX_MESH_NODES, "%d mesh nodes (budget %d)" % [mesh_nodes, MAX_MESH_NODES])

	# nothing of the scenery is in the driving corridor of either lap
	for piece in level.scenery.get_children():
		var t1 := Time.get_ticks_msec()
		var rep := TaipeiKit.corridor_report(piece)
		print("  %s: %d probes, %d in the corridor (%d ms)" % [piece.name, int(rep["probes"]), int(rep["hits"]), Time.get_ticks_msec() - t1])
		_check(int(rep["unchecked"]) == 0, "%s: MultiMesh %s was not made by LevelMat.multimesh() / toon_multimesh(), so where its instances are cannot be checked"
				% [piece.name, str(rep["first_unchecked"])])
		if int(rep["hits"]) > 0:
			var c: Dictionary = rep["first_coords"]
			_check(false, "%s: %d probes inside the corridor, first in %s at %s (lap %d s %.1f x %.1f h %.1f)" % [piece.name, int(rep["hits"]),
					str(rep["first_node"]), str(rep["first"]), int(c["lap"]), float(c["s"]), float(c["x"]), float(c["h"])])

	# a second build() does nothing
	var before := level.get_child_count()
	level.build()
	_check(level.get_child_count() == before, "a second build() added children")
	level.free()
