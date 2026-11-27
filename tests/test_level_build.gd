extends SceneTree
## Level.build() under --headless: no errors, sane node tree, triangle budget.

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var level := Level.new()
	root.add_child(level)
	level.build()
	var ms := Time.get_ticks_msec() - t0
	var st := level.stats()
	print("  build() took %d ms: %d nodes, %d triangles, %d meshes, %d multimesh instances" % [
			ms, int(st["nodes"]), int(st["triangles"]), int(st["meshes"]), int(st["multimesh_instances"])])
	_check(level.track == Level.make_track(), "level.track is not the cached track")
	_check(level.batteries.size() == level.battery_nodes.size(), "battery_nodes does not match batteries")
	_check(level.boost_pads.size() >= 5, "no boost pads")
	_check(level.grid_slots.size() == 8, "no grid slots")
	_check(level.sections.size() == 11, "no sections")
	_check(int(st["triangles"]) > 20000, "suspiciously few triangles: %d" % int(st["triangles"]))
	_check(int(st["triangles"]) < 400000, "over the triangle budget: %d" % int(st["triangles"]))
	_check(ms < 8000, "build() took %d ms" % ms)
	for i in level.battery_nodes.size():
		var node := level.battery_nodes[i]
		_check(node.has_method("set_available"), "battery node %d has no set_available()" % i)
		_check(level.is_ancestor_of(node), "battery node %d is not under the level" % i)
		# (a SceneTree script's root is not "inside the tree" during _initialize(), so
		# compare local transforms: the level and its Batteries node sit at the origin)
		var want := level.track.to_world(level.batteries[i]["s"], level.batteries[i]["x"], level.batteries[i]["h"])
		_check(node.transform.origin.distance_to(want) < 0.01, "battery node %d is not at its (s, x, h)" % i)
		_check(level.battery_position(i).distance_to(want) < 0.001, "battery_position(%d) is off" % i)
		_check(node.transform.basis.y.normalized().dot(level.track.up_at(level.batteries[i]["s"])) > 0.999, "battery node %d is not upright on the road" % i)
		_check(int(node.get("kind")) == int(level.batteries[i]["kind"]), "battery node %d has the wrong kind" % i)
		node.set_available(false)
		node.set_available(true)
		node.set_available(false)
	# MultiMeshes whose instances carry a phase (custom data) must carry instance colours
	# too (LevelMat.multimesh sets them white; the headless renderer cannot read them
	# back): without them the OpenGL fallback renderer multiplies the wire shaders'
	# barycentrics (COLOR) away and draws every face as a filled slab
	var phased := 0
	var stack: Array[Node] = [level]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			var mm := (node as MultiMeshInstance3D).multimesh
			if mm.use_custom_data:
				phased += 1
				_check(mm.use_colors, "%s: custom data without instance colours" % node.name)
	_check(phased >= 1, "no MultiMesh with a pulse phase found (the check above tested nothing)")
	# building twice does nothing, a second level shares the cached track
	var before := level.get_child_count()
	level.build()
	_check(level.get_child_count() == before, "build() twice added nodes")
	level.free()
	if _fails.is_empty():
		print("TEST level_build: PASS")
	else:
		print("TEST level_build: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)
