extends SceneTree
## The Dragon Gate and the Lantern Temple of Neo Taipei (TaipeiTemple): the piece is in
## the level, keeps out of the driving corridor of both laps and inside its zone, the
## gate and the halls really stand over the road, the podium is under it, the pagoda is
## a landmark, and the budgets, the build time and the determinism hold.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_temple.gd
##
## A MultiMesh's instance transforms cannot be read back from a headless renderer: where
## the instances are is read from what LevelMat.toon_multimesh() leaves on the node
## (meta "xforms"), as TaipeiKit.corridor_report() does.

const XFORMS := &"xforms"          ## the instance transforms LevelMat leaves on a MultiMesh node
const MAX_TRIANGLES := 34000
const MAX_MESH_NODES := 12
const MAX_MULTIMESH_NODES := 8
const MAX_BUILD_MS := 200.0
const MIN_ROOFED := 0.6            ## share of hall_in .. hall_out with a roof over the centre line

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(what)


func _initialize() -> void:
	_test_lettering()
	var level := Level.new()
	level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(level)
	level.build()
	var node: Node3D = level.scenery.get_node_or_null("Temple") if level.scenery != null else null
	_check(node != null, "the level has no Temple node under its scenery")
	if node != null:
		_test_budgets(node)
		_test_zone(node)
		_test_corridor(node)
		_test_over_the_road(level, node)
		_test_landmarks(level, node)
		_test_rebuild(level, node)
	level.free()
	if _fails.is_empty():
		print("TEST level_taipei_temple: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_temple: FAIL (%d)" % _fails.size())
		quit(1)


# --- helpers ---------------------------------------------------------------------------

# [mesh, transform] of everything drawn under `node`: one entry per MeshInstance3D and
# one per MultiMesh instance.
func _drawn(node: Node3D) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is MeshInstance3D:
			out.append([(c as MeshInstance3D).mesh, node.transform * (c as MeshInstance3D).transform])
		elif c is MultiMeshInstance3D:
			var mmi := c as MultiMeshInstance3D
			var local: Array = mmi.get_meta(XFORMS, [])
			for xf: Transform3D in local:
				out.append([mmi.multimesh.mesh, node.transform * mmi.transform * xf])
	return out


func _verts(mesh: Mesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _mesh_of(node: Node3D, child: String) -> PackedVector3Array:
	var mi := node.get_node_or_null(child) as MeshInstance3D
	_check(mi != null and mi.mesh != null, "no mesh '%s'" % child)
	return _verts(mi.mesh) if mi != null and mi.mesh != null else PackedVector3Array()


# Heights (relative to the road surface) of the triangles of `verts` that lie over or
# under points of the road: every (s, x) of the grid s0 .. s1 by `ds`, x in `xs`, on a
# stretch that is straight or nearly so. Returns two PackedFloat32Arrays with one value
# per grid point: the lowest height above the corridor's floor (INF: nothing overhead)
# and the highest height of anything at all (-INF: nothing over or under the point).
func _over_road(t: TrackPath, verts: PackedVector3Array, s0: float, s1: float, ds: float, xs: PackedFloat32Array) -> Array:
	var ns := int(floor((s1 - s0) / ds)) + 1
	var low := PackedFloat32Array()
	var high := PackedFloat32Array()
	low.resize(ns * xs.size())
	high.resize(ns * xs.size())
	low.fill(INF)
	high.fill(-INF)
	var reach := absf(xs[0])
	for x in xs:
		reach = maxf(reach, absf(x))
	var mid := (s0 + s1) * 0.5
	var here := t.pos_at(mid)
	var along := t.fwd_at(mid)
	var far := (s1 - s0) * 0.5 + 60.0
	var k := 0
	while k + 2 < verts.size():
		var a := verts[k]
		var b := verts[k + 1]
		var c := verts[k + 2]
		k += 3
		if a.distance_to(here) > far and b.distance_to(here) > far and c.distance_to(here) > far:
			continue
		# the triangle in track coordinates (s, x, h); each corner is looked for from
		# where the straight through the middle of the stretch would have it
		var ta := t.project(a, mid + clampf((a - here).dot(along), -far, far))
		var tb := t.project(b, mid + clampf((b - here).dot(along), -far, far))
		var tc := t.project(c, mid + clampf((c - here).dot(along), -far, far))
		var smin := minf(ta.x, minf(tb.x, tc.x))
		var smax := maxf(ta.x, maxf(tb.x, tc.x))
		if smax < s0 or smin > s1 or smax - smin > 400.0:
			continue
		if minf(ta.y, minf(tb.y, tc.y)) > reach or maxf(ta.y, maxf(tb.y, tc.y)) < -reach:
			continue
		var den := (tb.x - ta.x) * (tc.y - ta.y) - (tc.x - ta.x) * (tb.y - ta.y)
		if absf(den) < 1.0e-9:
			continue
		for i in range(maxi(0, int(ceil((smin - s0) / ds))), mini(ns - 1, int(floor((smax - s0) / ds))) + 1):
			var s := s0 + i * ds
			for j in xs.size():
				var u := ((s - ta.x) * (tc.y - ta.y) - (tc.x - ta.x) * (xs[j] - ta.y)) / den
				var v := ((tb.x - ta.x) * (xs[j] - ta.y) - (s - ta.x) * (tb.y - ta.y)) / den
				if u < 0.0 or v < 0.0 or u + v > 1.0:
					continue
				var h := ta.z + (tb.z - ta.z) * u + (tc.z - ta.z) * v
				var at := i * xs.size() + j
				if h > TaipeiKit.CORRIDOR_BOTTOM:
					low[at] = minf(low[at], h)
				high[at] = maxf(high[at], h)
	return [low, high]


# --- tests -----------------------------------------------------------------------------

func _test_lettering() -> void:
	_check(TaipeiTemple.LETTERING.size() >= 6, "the lettering list is short")
	var seen := {}
	for text in TaipeiTemple.LETTERING:
		for ch in text:
			seen[ch] = true
			_check(StrokeFont.has(ch), "StrokeFont has no '%s' (in '%s')" % [ch, text])
	# the characters the brief asks for: temple, peace, great luck, dragon, gate, mountain, water
	for ch in "寺平安大吉龍門山水":
		_check(seen.has(ch), "the temple's lettering lacks '%s'" % ch)


func _test_budgets(node: Node3D) -> void:
	_check(node.name == "Temple", "the node is called '%s'" % node.name)
	var meshes := 0
	var multis := 0
	var tris := 0
	for c in node.get_children():
		if c is MeshInstance3D:
			meshes += 1
			@warning_ignore("integer_division")
			tris += _verts((c as MeshInstance3D).mesh).size() / 3
		elif c is MultiMeshInstance3D:
			multis += 1
			var mmi := c as MultiMeshInstance3D
			var mm := mmi.multimesh
			@warning_ignore("integer_division")
			tris += _verts(mm.mesh).size() / 3 * mm.instance_count
			_check(mm.instance_count > 0, "MultiMesh %s is empty" % c.name)
			# the OpenGL renderer needs instance colours wherever there is custom data
			_check(mm.use_colors or not mm.use_custom_data, "MultiMesh %s has custom data without instance colours" % c.name)
			var local: Array = mmi.get_meta(XFORMS, [])
			_check(local.size() == mm.instance_count, "MultiMesh %s: %d instances, %d transforms on the node" % [c.name, mm.instance_count, local.size()])
		_check(c.get_child_count() == 0, "%s has children" % c.name)
	print("  temple: %d triangles, %d meshes, %d multimeshes" % [tris, meshes, multis])
	_check(tris <= MAX_TRIANGLES and tris > 15000, "%d triangles (budget %d)" % [tris, MAX_TRIANGLES])
	_check(meshes <= MAX_MESH_NODES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESH_NODES])
	_check(multis <= MAX_MULTIMESH_NODES, "%d MultiMeshInstance3D (budget %d)" % [multis, MAX_MULTIMESH_NODES])
	var lanterns := node.get_node_or_null("Lanterns") as MultiMeshInstance3D
	_check(lanterns != null and lanterns.multimesh.use_custom_data and lanterns.multimesh.instance_count >= 80, "fewer than 80 round lanterns")
	var columns := node.get_node_or_null("Columns") as MultiMeshInstance3D
	_check(columns != null and columns.multimesh.instance_count >= 40, "fewer than 40 columns")


func _test_zone(node: Node3D) -> void:
	var zone := TaipeiTemple.ZONE
	var out := 0
	var example := Vector3.ZERO
	for d: Array in _drawn(node):
		var xf: Transform3D = d[1]
		for v in _verts(d[0]):
			var p := xf * v
			if p.x < zone.position.x or p.x > zone.end.x or p.z < zone.position.y or p.z > zone.end.y:
				out += 1
				example = p
	_check(out == 0, "%d vertices outside the zone, e.g. %s" % [out, str(example)])


func _test_corridor(node: Node3D) -> void:
	var rep := TaipeiKit.corridor_report(node)
	print("  corridor: %d probes, %d inside it, %d MultiMeshes unchecked" % [int(rep["probes"]), int(rep["hits"]), int(rep["unchecked"])])
	_check(int(rep["hits"]) == 0, "corridor_report: %d hits, first in %s at %s %s" % [int(rep["hits"]), str(rep["first_node"]),
			str(rep["first"]), str(rep["first_coords"])])
	_check(int(rep["unchecked"]) == 0, "corridor_report could not check MultiMesh %s" % str(rep["first_unchecked"]))


func _test_over_the_road(level: Level, node: Node3D) -> void:
	var t := level.track
	var f := level.features
	var hw := t.half_width_at(float(f["hall_in"]) + 10.0)
	var edge := hw + TaipeiKit.CORRIDOR_SIDE - 0.05
	var across := PackedFloat32Array([-edge, -hw, -hw * 0.5, 0.0, hw * 0.5, hw, edge])
	var centre := 3                    # index of x = 0 in `across`
	var ds := 0.4

	# the halls: roofed over the centre line for most of hall_in .. hall_out, with open sky
	# in between, and nothing of them lower than the corridor's top
	var halls := _mesh_of(node, "Halls")
	var s0 := float(f["hall_in"])
	var s1 := float(f["hall_out"])
	var res := _over_road(t, halls, s0, s1, ds, across)
	var low: PackedFloat32Array = res[0]
	@warning_ignore("integer_division")
	var ns := low.size() / across.size()
	var roofed := 0
	var open_runs := 0
	var run := 0
	var lowest := INF
	for i in ns:
		for j in across.size():
			lowest = minf(lowest, low[i * across.size() + j])
		# a roof, not a lantern string: over this point and the next one too
		var here := low[i * across.size() + centre] < INF
		var next := i + 1 < ns and low[(i + 1) * across.size() + centre] < INF
		if here and next:
			roofed += 1
			if run * ds >= 6.0:
				open_runs += 1
			run = 0
		else:
			run += 1
	var share := float(roofed) / float(ns)
	print("  halls: roofed over %.0f %% of hall_in .. hall_out, %d open courts, lowest point over the corridor %.2f m" % [share * 100.0, open_runs, lowest])
	_check(share >= MIN_ROOFED, "a roof over only %.0f %% of the hall's road" % (share * 100.0))
	_check(open_runs >= 2, "%d courts open to the sky along the hall (at least 2)" % open_runs)
	_check(lowest >= TaipeiKit.CORRIDOR_TOP, "the halls come down to %.2f m over the corridor" % lowest)

	# the gate: beams and roofs right across the corridor where it stands, above its top
	var gate := _mesh_of(node, "Gate")
	var sg := float(f["gate_in"]) + TaipeiTemple.GATE_AFTER
	res = _over_road(t, gate, sg - 6.0, sg + 6.0, ds, across)
	low = res[0]
	@warning_ignore("integer_division")
	ns = low.size() / across.size()
	var spanned := 0
	lowest = INF
	for j in across.size():
		var over := false
		for i in ns:
			var h := low[i * across.size() + j]
			lowest = minf(lowest, h)
			over = over or h < INF
		if over:
			spanned += 1
	_check(spanned == across.size(), "the gate is over only %d of %d lines across the road" % [spanned, across.size()])
	_check(lowest >= TaipeiKit.CORRIDOR_TOP, "the gate comes down to %.2f m over the corridor" % lowest)

	# the podium: under the terrace road from hall_in to hall_out, just below its surface
	var terrace := _mesh_of(node, "Terrace")
	res = _over_road(t, terrace, s0 + 0.5, s1, 2.0, across)
	var high: PackedFloat32Array = res[1]
	var missing := 0
	var top := -INF
	var deepest := INF
	for h in high:
		if h == -INF:
			missing += 1
			continue
		top = maxf(top, h)
		deepest = minf(deepest, h)
	print("  podium: its top is %.2f .. %.2f m under the road surface" % [-top, -deepest])
	_check(missing == 0, "no podium under %d of %d points of the terrace road" % [missing, high.size()])
	_check(top <= TaipeiKit.CORRIDOR_BOTTOM, "the podium comes up to %.2f m of the road surface in the corridor" % top)
	_check(deepest >= -0.6, "the podium's top is %.2f m under the road" % -deepest)
	# and the ramp under the climbing road
	res = _over_road(t, terrace, float(f["steps_in"]), s0, 2.0, PackedFloat32Array([-hw, 0.0, hw]))
	high = res[1]
	for h in high:
		_check(h > -0.6 and h <= TaipeiKit.CORRIDOR_BOTTOM, "the ramp under the steps is %.2f m under the road" % -h)


func _test_landmarks(level: Level, node: Node3D) -> void:
	# the pagoda: the tallest thing of the piece, 45 to 55 m, north of the hall
	var north := _mesh_of(node, "North")
	var peak := Vector3(0.0, -INF, 0.0)
	for v in north:
		if v.y > peak.y:
			peak = v
	var tall := peak.y - TaipeiSky.GROUND_Y
	_check(tall >= 45.0 and tall <= 55.0, "the pagoda is %.1f m tall" % tall)
	var t := level.track
	var c := t.project(peak, float(level.features["hall_in"]) + 50.0)
	_check(c.y < -40.0 and c.x > float(level.features["hall_in"]) and c.x < float(level.features["hall_out"]),
			"the pagoda is not north of the hall (s %.0f, x %.0f)" % [c.x, c.y])
	# lanterns over the road: rows of them above the corridor between hall_in and hall_out
	var lanterns := node.get_node_or_null("Lanterns") as MultiMeshInstance3D
	var overhead := 0
	if lanterns != null:
		var local: Array = lanterns.get_meta(XFORMS, [])
		for inst: Transform3D in local:
			var p := t.project(node.transform * lanterns.transform * inst.origin, float(level.features["hall_in"]) + 50.0)
			if absf(p.y) < t.half_width_at(p.x) and p.z > TaipeiKit.CORRIDOR_TOP and p.x > float(level.features["hall_in"]) and p.x < float(level.features["hall_out"]):
				overhead += 1
	_check(overhead >= 40, "only %d lanterns hang over the road in the halls" % overhead)


func _signature(node: Node3D) -> Array:
	var tris := 0
	var sum := 0
	for c in node.get_children():
		var mesh: Mesh = null
		var count := 1
		if c is MeshInstance3D:
			mesh = (c as MeshInstance3D).mesh
		elif c is MultiMeshInstance3D:
			var mmi := c as MultiMeshInstance3D
			mesh = mmi.multimesh.mesh
			count = mmi.multimesh.instance_count
			sum = (sum * 31 + hash(mmi.get_meta(XFORMS, []))) & 0x7fffffff
		if mesh == null:
			continue
		var arr := mesh.surface_get_arrays(0)
		@warning_ignore("integer_division")
		tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3 * count
		sum = (sum * 31 + hash(arr[Mesh.ARRAY_VERTEX])) & 0x7fffffff
		sum = (sum * 31 + hash(arr[Mesh.ARRAY_TEX_UV2])) & 0x7fffffff
	return [tris, sum]


# Building it again gives the same piece, quickly.
func _test_rebuild(level: Level, node: Node3D) -> void:
	var first := _signature(node)
	var best := INF
	for i in 3:
		var t0 := Time.get_ticks_usec()
		var again := TaipeiTemple.build(level)
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
		var second := _signature(again)
		_check(second[0] == first[0], "a second build has %d triangles, the first %d" % [second[0], first[0]])
		_check(second[1] == first[1], "a second build is not the same geometry (checksum %d against %d)" % [second[1], first[1]])
		_check(again.get_child_count() == node.get_child_count(), "a second build has other nodes")
		again.free()
	print("  build: %.1f ms (best of 3)" % best)
	_check(best < MAX_BUILD_MS, "build took %.1f ms (budget %.0f)" % [best, MAX_BUILD_MS])
