extends SceneTree
## Wire kit and TrackDebug: mesh validity (vertex counts, barycentrics, edge codes),
## materials, and the debug ribbon. Rendering itself is checked by shot_core_viewer.

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 16:
		_fails.append(msg)


func _initialize() -> void:
	_test_from_tris()
	_test_from_polys()
	_test_primitives()
	_test_from_mesh()
	_test_lines_and_merge()
	_test_material_and_nodes()
	_test_ribbon()
	if _fails.is_empty():
		print("TEST core_wire: PASS")
	else:
		print("TEST core_wire: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


# --- helpers -------------------------------------------------------------------

func _verts(mesh: Mesh, surface: int = 0) -> PackedVector3Array:
	return mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]


# edge codes per triangle as [AB, BC, CA]
func _codes(mesh: Mesh, tri: int, surface: int = 0) -> Array:
	var arr := mesh.surface_get_arrays(surface)
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	return [uv2[tri * 3].x, uv[tri * 3].x, uv[tri * 3].y]


# checks structure; returns {tris, drawn (edge slots with a line), codes (set of codes seen)}
func _inspect(mesh: Mesh, label: String, surface: int = 0) -> Dictionary:
	var out := {"tris": 0, "drawn": 0, "codes": {}}
	if mesh == null or mesh.get_surface_count() <= surface:
		_check(false, label + ": no surface")
		return out
	var arr := mesh.surface_get_arrays(surface)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if arr[Mesh.ARRAY_COLOR] == null or arr[Mesh.ARRAY_TEX_UV] == null or arr[Mesh.ARRAY_TEX_UV2] == null:
		_check(false, label + ": missing COLOR / UV / UV2")
		return out
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	_check(v.size() > 0 and v.size() % 3 == 0, label + ": vertex count %d not a multiple of 3" % v.size())
	_check(col.size() == v.size() and uv.size() == v.size() and uv2.size() == v.size(), label + ": attribute sizes differ")
	if col.size() != v.size() or uv.size() != v.size() or uv2.size() != v.size():
		return out
	@warning_ignore("integer_division")
	var ntri: int = v.size() / 3
	out["tris"] = ntri
	var ok_bary := true
	var ok_flat := true
	var ok_codes := true
	var ok_area := true
	var seen: Dictionary = out["codes"]
	for t in ntri:
		var i := t * 3
		if not (col[i].is_equal_approx(Color(1, 0, 0)) and col[i + 1].is_equal_approx(Color(0, 1, 0)) and col[i + 2].is_equal_approx(Color(0, 0, 1))):
			ok_bary = false
		if uv[i] != uv[i + 1] or uv[i] != uv[i + 2] or uv2[i] != uv2[i + 1] or uv2[i] != uv2[i + 2]:
			ok_flat = false
		if (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).length() < 1.0e-7:
			ok_area = false
		for code: float in [uv2[i].x, uv[i].x, uv[i].y]:
			if not (code in [0.0, 1.0, 2.0, 5.0, 6.0]):
				ok_codes = false
			seen[code] = true
			if code > 0.0:
				out["drawn"] = int(out["drawn"]) + 1
	_check(ok_bary, label + ": vertex colours are not (1,0,0) (0,1,0) (0,0,1) per triangle")
	_check(ok_flat, label + ": edge codes differ inside a triangle")
	_check(ok_codes, label + ": unknown edge code")
	_check(ok_area, label + ": degenerate triangle")
	return out


func _size_ok(mesh: Mesh, expected: Vector3, label: String) -> void:
	var size := mesh.get_aabb().size
	_check(size.distance_to(expected) < 0.02 * maxf(expected.length(), 1.0), "%s: aabb size %s, expected %s" % [label, str(size), str(expected)])
	_check(mesh.get_aabb().get_center().length() < 0.02 * maxf(expected.length(), 1.0), label + ": not centred")


# --- tests ---------------------------------------------------------------------

func _test_from_tris() -> void:
	var tri := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	var all := Wire.from_tris(tri, PackedByteArray([Wire.EDGE_ALL]))
	_check(_verts(all).size() == 3, "from_tris: 3 vertices")
	_check(_codes(all, 0) == [2.0, 2.0, 2.0], "from_tris: a lone triangle is all open border (code 2), got %s" % str(_codes(all, 0)))
	var ab := Wire.from_tris(tri, PackedByteArray([Wire.EDGE_AB]))
	_check(_codes(ab, 0) == [2.0, 0.0, 0.0], "from_tris: EDGE_AB only, got %s" % str(_codes(ab, 0)))
	var bc := Wire.from_tris(tri, PackedByteArray([Wire.EDGE_BC | Wire.DETAIL_BC]))
	_check(_codes(bc, 0) == [0.0, 6.0, 0.0], "from_tris: detail BC, got %s" % str(_codes(bc, 0)))
	var ca := Wire.from_tris(tri, PackedByteArray([Wire.EDGE_CA | Wire.EDGE_AB | Wire.DETAIL_AB]))
	_check(_codes(ca, 0) == [6.0, 0.0, 2.0], "from_tris: CA + detail AB, got %s" % str(_codes(ca, 0)))
	# the vertex opposite a drawn edge carries the barycentric that is zero on that edge:
	# UV.x belongs to A (edge BC), UV.y to B (edge CA), UV2.x to C (edge AB)
	var arr := bc.surface_get_arrays(0)
	_check((arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[0] == Vector2(6, 0) and (arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)[0] == Vector2(0, 0),
			"from_tris: code layout in UV / UV2")
	# shared edge: two triangles drawing the same edge get code 1 there
	var two := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)])
	var both := Wire.from_tris(two, PackedByteArray([Wire.EDGE_ALL, Wire.EDGE_ALL]))
	_check(_codes(both, 0) == [2.0, 1.0, 2.0] and _codes(both, 1) == [2.0, 2.0, 1.0], "from_tris: shared edge should be code 1: %s %s" % [str(_codes(both, 0)), str(_codes(both, 1))])
	# degenerate triangles are dropped, empty input gives an empty mesh
	var degenerate := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	_check(_verts(Wire.from_tris(degenerate, PackedByteArray([7, 7]))).size() == 3, "from_tris: degenerate triangle not dropped")
	_check(Wire.from_tris(PackedVector3Array(), PackedByteArray()).get_surface_count() == 0, "from_tris: empty input")


func _test_from_polys() -> void:
	var quad := PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 1), Vector3(0, 0, 1)])
	var one := Wire.from_polys([quad])
	var info := _inspect(one, "quad")
	_check(int(info["tris"]) == 2 and int(info["drawn"]) == 4, "from_polys quad: 2 triangles, 4 outline edges (got %d / %d)" % [int(info["tris"]), int(info["drawn"])])
	_check(_codes(one, 0) == [2.0, 2.0, 0.0] and _codes(one, 1) == [0.0, 2.0, 2.0], "from_polys quad: diagonal must not be drawn")
	var quad2 := PackedVector3Array([Vector3(2, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, 1), Vector3(2, 0, 1)])
	var pair := Wire.from_polys([quad, quad2])
	var codes: Dictionary = _inspect(pair, "quad pair")["codes"]
	_check(codes.has(1.0) and codes.has(2.0) and codes.has(0.0), "from_polys pair: expected shared (1), border (2) and hidden (0) edges")
	_check(_codes(pair, 0)[1] == 1.0 and _codes(pair, 3)[2] == 1.0, "from_polys pair: the shared edge should be code 1 on both sides")
	var hexagon := PackedVector3Array()
	for i in 6:
		hexagon.append(Vector3(cos(TAU * i / 6.0), 0, sin(TAU * i / 6.0)))
	var hex := _inspect(Wire.from_polys([hexagon]), "hexagon")
	_check(int(hex["tris"]) == 4 and int(hex["drawn"]) == 6, "from_polys hexagon: 4 triangles, 6 outline edges")
	_check(Wire.from_polys([]).get_surface_count() == 0, "from_polys: empty")


func _test_primitives() -> void:
	var box := Wire.box(Vector3(2, 1, 3))
	var bi := _inspect(box, "box")
	_check(int(bi["tris"]) == 12 and int(bi["drawn"]) == 24, "box: 12 triangles, 24 edge slots (got %d / %d)" % [int(bi["tris"]), int(bi["drawn"])])
	_check(not (bi["codes"] as Dictionary).has(2.0), "box: a closed mesh has no open border edges")
	_size_ok(box, Vector3(2, 1, 3), "box")

	var cyl := Wire.cylinder(1.0, 2.0, 12)
	var ci := _inspect(cyl, "cylinder")
	_check(int(ci["tris"]) == 12 * 2 + 2 * 10, "cylinder: %d triangles, expected 44" % int(ci["tris"]))
	_check(int(ci["drawn"]) == 36 * 2 and not (ci["codes"] as Dictionary).has(2.0), "cylinder: 36 closed edges")
	_size_ok(cyl, Vector3(2, 2, 2), "cylinder")
	var tube := _inspect(Wire.cylinder(1.0, 2.0, 12, false), "tube")
	_check(int(tube["tris"]) == 24 and (tube["codes"] as Dictionary).has(2.0), "tube: 24 triangles with open rims")

	var cone := Wire.cone(1.0, 2.0, 12)
	var ki := _inspect(cone, "cone")
	_check(int(ki["tris"]) == 12 + 10 and int(ki["drawn"]) == 24 * 2, "cone: 22 triangles, 24 closed edges (got %d / %d)" % [int(ki["tris"]), int(ki["drawn"])])
	_size_ok(cone, Vector3(2, 2, 2), "cone")
	_check(int(_inspect(Wire.frustum(1.0, 0.5, 2.0, 8), "frustum")["tris"]) == 16 + 12, "frustum triangles")

	var sph := Wire.sphere(1.5, 6, 12)
	var si := _inspect(sph, "sphere")
	_check(int(si["tris"]) == 4 * 12 * 2 + 2 * 12, "sphere: %d triangles, expected 120" % int(si["tris"]))
	_check(not (si["codes"] as Dictionary).has(2.0), "sphere: closed")
	_size_ok(sph, Vector3(3, 3, 3), "sphere")
	var on_sphere := true
	for p in _verts(sph):
		if absf(p.length() - 1.5) > 1.0e-4:
			on_sphere = false
	_check(on_sphere, "sphere: vertices off the sphere")

	var tor := Wire.torus(2.0, 0.5, 16, 6)
	var ti := _inspect(tor, "torus")
	_check(int(ti["tris"]) == 16 * 6 * 2 and int(ti["drawn"]) == 16 * 6 * 2 * 2, "torus: 192 triangles, every quad edge shared")
	_size_ok(tor, Vector3(5, 1, 5), "torus")

	var chevron := PackedVector2Array([Vector2(-1.2, -0.9), Vector2(0, -0.2), Vector2(1.2, -0.9),
			Vector2(1.2, 0.1), Vector2(0, 0.9), Vector2(-1.2, 0.1)])
	var pri := Wire.prism(chevron, 1.0)
	var pi := _inspect(pri, "prism")
	_check(int(pi["tris"]) == 2 * 4 + 6 * 2, "prism: %d triangles, expected 20" % int(pi["tris"]))
	_check(int(pi["drawn"]) == 18 * 2 and not (pi["codes"] as Dictionary).has(2.0), "prism: 18 closed edges (got %d slots)" % int(pi["drawn"]))
	_size_ok(pri, Vector3(2.4, 1.8, 1.0), "prism")

	var grd := Wire.grid(8.0, 6.0, 4, 3)
	var gi := _inspect(grd, "grid")
	_check(int(gi["tris"]) == 24, "grid: 24 triangles")
	_check(int(gi["drawn"]) == 48 and (gi["codes"] as Dictionary).has(1.0) and (gi["codes"] as Dictionary).has(2.0), "grid: inner lines shared, rim open")
	_size_ok(grd, Vector3(8, 0, 6), "grid")


func _test_from_mesh() -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3(2, 1, 3)
	var box := Wire.from_mesh(bm)
	var bi := _inspect(box, "from_mesh box")
	_check(int(bi["tris"]) == 12 and int(bi["drawn"]) == 24, "from_mesh box: 12 triangles, 12 feature edges drawn twice (got %d / %d)" % [int(bi["tris"]), int(bi["drawn"])])
	_check(not (bi["codes"] as Dictionary).has(2.0), "from_mesh box: closed")
	_size_ok(box, Vector3(2, 1, 3), "from_mesh box")

	var qm := QuadMesh.new()
	qm.size = Vector2(2, 2)
	var quad := _inspect(Wire.from_mesh(qm), "from_mesh quad")
	_check(int(quad["tris"]) == 2 and int(quad["drawn"]) == 4 and not (quad["codes"] as Dictionary).has(1.0), "from_mesh quad: border only, diagonal hidden")

	var cm := CylinderMesh.new()
	cm.radial_segments = 8
	cm.rings = 0
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 2.0
	var cyl := _inspect(Wire.from_mesh(cm, 15.0), "from_mesh cylinder")
	# 8 vertical creases + 16 rim edges, each drawn by two triangles
	_check(int(cyl["drawn"]) == 24 * 2, "from_mesh cylinder: 24 feature edges (got %d slots)" % int(cyl["drawn"]))
	# a crease angle above the 45 deg between side faces leaves only the two rims
	var rims := _inspect(Wire.from_mesh(cm, 60.0), "from_mesh cylinder rims")
	_check(int(rims["drawn"]) == 16 * 2, "from_mesh cylinder at 60 deg: only the rims (got %d slots)" % int(rims["drawn"]))

	var sm := SphereMesh.new()
	sm.radial_segments = 12
	sm.rings = 6
	var sph := _inspect(Wire.from_mesh(sm, 10.0), "from_mesh sphere")
	_check(int(sph["tris"]) > 100 and int(sph["drawn"]) > 100, "from_mesh sphere: has lines")

	# an ArrayMesh made by the kit can be fed back in
	var again := _inspect(Wire.from_mesh(Wire.box(Vector3.ONE)), "from_mesh(wire box)")
	_check(int(again["tris"]) == 12 and int(again["drawn"]) == 24, "from_mesh of a wire box")


func _test_lines_and_merge() -> void:
	var pts := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)])
	var open := Wire.polyline(pts)
	_check(open.surface_get_primitive_type(0) == Mesh.PRIMITIVE_LINES and _verts(open).size() == 6, "polyline open: 3 segments")
	var closed := Wire.polyline(pts, true)
	_check(_verts(closed).size() == 8, "polyline closed: 4 segments")
	var arr := closed.surface_get_arrays(0)
	_check((arr[Mesh.ARRAY_COLOR] as PackedColorArray)[0].is_equal_approx(Color(0, 0, 0))
			and (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[0] == Vector2(1, 1), "polyline: attributes that light the whole line")
	_check(Wire.polyline(PackedVector3Array([Vector3.ZERO])).get_surface_count() == 0, "polyline: one point gives nothing")
	_check(_verts(Wire.circle(2.0, 16)).size() == 32, "circle: 16 segments")

	var a := Wire.box(Vector3.ONE)
	var b := Wire.cylinder(0.5, 1.0, 8)
	var merged := Wire.merged([a, [b, Transform3D(Basis.IDENTITY, Vector3(10, 0, 0))], [closed, Transform3D.IDENTITY]])
	var mi := _inspect(merged, "merged")
	_check(merged.get_surface_count() == 1, "merged: one surface")
	_check(_verts(merged).size() == _verts(a).size() + _verts(b).size(), "merged: vertex count is the sum (line meshes skipped)")
	_check(absf(merged.get_aabb().end.x - 10.5) < 1.0e-3 and absf(merged.get_aabb().position.x + 0.5) < 1.0e-3, "merged: transform applied")
	_check(int(mi["drawn"]) == 24 + (8 * 3) * 2, "merged: edge codes carried over")
	_check(Wire.merged([]).get_surface_count() == 0, "merged: empty")


func _test_material_and_nodes() -> void:
	var mat := Wire.material(Color("#18e0ff"))
	_check(mat.shader != null and mat.shader.resource_path == Wire.SHADER_PATH, "material: hidden-line shader")
	_check((mat.get_shader_parameter("line_color") as Color).is_equal_approx(Color("#18e0ff")), "material: line_color")
	_check(is_equal_approx(float(mat.get_shader_parameter("energy")), 3.0) and is_equal_approx(float(mat.get_shader_parameter("line_px")), 1.6), "material: defaults")
	var see := Wire.material(Color.RED, 2.0, Color.BLACK, 2.5, true)
	_check(see.shader != null and see.shader.resource_path == Wire.SHADER_SEE_THROUGH_PATH, "material: see-through shader")
	_check(is_equal_approx(float(see.get_shader_parameter("line_px")), 2.5), "material: line_px")
	_check(mat.shader.get_mode() == Shader.MODE_SPATIAL and see.shader.get_mode() == Shader.MODE_SPATIAL, "material: spatial shaders")
	var code := FileAccess.get_file_as_string("res://core/shaders/wire.gdshaderinc")
	# lines are 1.6 px on a 720-line picture and scale up with a taller one (a 1080p
	# handheld screen): both wire shader bodies must do it
	_check(code.contains("VIEWPORT_SIZE.y / 720.0"), "wire.gdshaderinc: the line width does not follow the viewport height")
	_check(FileAccess.get_file_as_string("res://level/shaders/wire_pulse.gdshaderinc").contains("VIEWPORT_SIZE.y / 720.0"),
			"wire_pulse.gdshaderinc: the line width does not follow the viewport height")
	for uniform_name: String in ["line_color", "energy", "fill_color", "line_px", "detail_fade_start", "detail_fade_end", "far_dim", "back_dim"]:
		_check(code.contains(" " + uniform_name), "shader include lacks uniform " + uniform_name)

	var mesh := Wire.box(Vector3.ONE)
	var node := Wire.instance(mesh, mat)
	_check(node.mesh == mesh and node.material_override == mat, "instance: mesh and material")
	_check(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "instance: no shadows")
	node.free()

	var we := Wire.basic_environment()
	_check(we.environment != null and we.environment.glow_enabled and we.environment.background_mode == Environment.BG_COLOR, "basic_environment")
	we.free()


func _test_ribbon() -> void:
	var t := DemoTrack.build()
	var rib := TrackDebug.ribbon(t)
	_check(rib != null and rib.mesh != null and rib.mesh.get_surface_count() == 2, "ribbon: road + rails surfaces")
	if rib != null and rib.mesh != null and rib.mesh.get_surface_count() == 2:
		var road_iv := 0
		var rail_iv := 0
		for i in t.count:
			road_iv += 1 if t.surface[i] != 0 else 0
			rail_iv += (1 if t.wall_l[i] != 0 else 0) + (1 if t.wall_r[i] != 0 else 0)
		var road := _inspect(rib.mesh, "ribbon road", 0)
		var rails := _inspect(rib.mesh, "ribbon rails", 1)
		_check(int(road["tris"]) == road_iv * 4, "ribbon: 4 triangles per road interval (%d vs %d)" % [int(road["tris"]), road_iv * 4])
		_check(int(rails["tris"]) == rail_iv * 2, "ribbon: 2 triangles per rail interval")
		_check(road_iv == t.count - 12, "ribbon: the 12 gap intervals are left open (road intervals %d of %d)" % [road_iv, t.count])
		_check((road["codes"] as Dictionary).has(5.0), "ribbon: cross lines should be detail lines")
		# no road triangle lies inside the gap
		var g0 := t.pos_at(float(t.marks["gap"]) + 2.0)
		var g1 := t.pos_at(float(t.marks["landing"]) - 2.0)
		var centre := (g0 + g1) * 0.5
		var inside := 0
		for p in _verts(rib.mesh, 0):
			if p.distance_to(centre) < 3.0:
				inside += 1
		_check(inside == 0, "ribbon: %d road vertices inside the gap" % inside)
		var box := rib.mesh.get_aabb().grow(0.01)
		var all_in := true
		for i in t.count:
			if not box.has_point(t.pos[i]):
				all_in = false
		_check(all_in, "ribbon: aabb does not contain the whole centre line")
		_check((rib.mesh.surface_get_material(0) as ShaderMaterial).shader.resource_path == Wire.SHADER_PATH
				and (rib.mesh.surface_get_material(1) as ShaderMaterial).shader.resource_path == Wire.SHADER_SEE_THROUGH_PATH,
				"ribbon: road hidden-line, rails see-through")
	rib.free()
	# open strip ribbon
	var b := TrackBuilder.new()
	b.straight(30.0)
	var strip := TrackDebug.ribbon(b.build(false))
	_check(_verts(strip.mesh, 0).size() == (b.build(false).count - 1) * 12, "ribbon: open strip has count - 1 intervals")
	strip.free()
