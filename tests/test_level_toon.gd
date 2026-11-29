extends SceneTree
## Toon kit: colour packing, ToonBuf geometry (vertex format, closed solids, edge codes),
## the LevelMat toon materials (their shaders are compiled here, headless too) and the
## palette. What the shaders draw is checked by tests/shot_level_toon.

const Pal := LevelMat.Taipei
const LINE := WireBuf.LINE
const EDGE := WireBuf.EDGE
const DETAIL := WireBuf.DETAIL

var _fails: PackedStringArray = PackedStringArray()
var _one := PackedFloat32Array([0.0])


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	_test_pack()
	_test_tri_format()
	_test_solids()
	_test_edge_codes()
	_test_append_and_strokes()
	_test_materials()
	_test_multimesh()
	_test_shader_sources()
	_test_palette()
	if _fails.is_empty():
		print("TEST level_toon: PASS")
	else:
		print("TEST level_toon: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


# --- helpers -------------------------------------------------------------------

# x as a 32-bit float (what a vertex attribute and a shader hold)
func _f32(x: float) -> float:
	_one[0] = x
	return _one[0]


# the vertex shader's decoding of UV2.y (toon.gdshaderinc), step by step in 32-bit floats
func _shader_decode(uv2_y: float) -> Array:
	var p := _f32(_f32(uv2_y) - 1.0)
	var level := floorf(_f32(p / 2097152.0))
	p = _f32(p - _f32(level * 2097152.0))
	var r := floorf(_f32(p / 16384.0))
	p = _f32(p - _f32(r * 16384.0))
	var g := floorf(_f32(p / 128.0))
	return [r, g, _f32(p - _f32(g * 128.0)), level]


func _key(p: Vector3) -> Vector3i:
	return Vector3i((p * 2000.0).round())


# Checks a buffer as a solid. Returns {tris, open (edges with one triangle), lines (edges
# with a code >= 0.5), soft (edges with a soft code), codes (set of codes seen)}.
func _inspect(buf: ToonBuf, label: String, bounds: AABB, want_closed: bool = true) -> Dictionary:
	var out := {"tris": buf.tri_count(), "open": 0, "lines": 0, "soft": 0, "codes": {}}
	var v := buf.verts
	_check(v.size() % 3 == 0 and v.size() > 0, label + ": vertex count %d" % v.size())
	_check(buf.colors.size() == v.size() and buf.uvs.size() == v.size() and buf.uv2s.size() == v.size(), label + ": attribute sizes differ")
	if buf.colors.size() != v.size() or buf.uvs.size() != v.size() or buf.uv2s.size() != v.size():
		return out
	var grown := bounds.grow(0.002)
	var ok_finite := true
	var ok_inside := true
	var ok_area := true
	var ok_bary := true
	var ok_flat := true
	var edges: Dictionary = {}          # [key a, key b] sorted -> Array of codes
	for t in buf.tri_count():
		var i := t * 3
		for k in 3:
			var p := v[i + k]
			if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
				ok_finite = false
			elif not grown.has_point(p):
				ok_inside = false
		if (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).length() < 1.0e-6:
			ok_area = false
		if not (buf.colors[i] == Color(1, 0, 0) and buf.colors[i + 1] == Color(0, 1, 0) and buf.colors[i + 2] == Color(0, 0, 1)):
			ok_bary = false
		if buf.uvs[i] != buf.uvs[i + 1] or buf.uvs[i] != buf.uvs[i + 2] or buf.uv2s[i] != buf.uv2s[i + 1] or buf.uv2s[i] != buf.uv2s[i + 2]:
			ok_flat = false
		# codes of ab, bc, ca
		var codes: Array[float] = [buf.uv2s[i].x, buf.uvs[i].x, buf.uvs[i].y]
		for e in 3:
			var ka := _key(v[i + e])
			var kb := _key(v[i + (e + 1) % 3])
			var key: Array = [ka, kb] if ka < kb else [kb, ka]
			if not edges.has(key):
				edges[key] = []
			(edges[key] as Array).append(codes[e])
			(out["codes"] as Dictionary)[codes[e]] = true
	_check(ok_finite, label + ": a vertex is not finite")
	_check(ok_inside, label + ": a vertex is outside %s" % str(bounds))
	_check(ok_area, label + ": degenerate triangle")
	_check(ok_bary, label + ": vertex colours are not the barycentric corners")
	_check(ok_flat, label + ": codes or colour differ inside a triangle")
	var mismatched := 0
	var crowded := 0
	for key: Array in edges:
		var codes: Array = edges[key]
		if codes.size() == 1:
			out["open"] = int(out["open"]) + 1
		elif codes.size() == 2:
			if not is_equal_approx(float(codes[0]), float(codes[1])):
				mismatched += 1
		else:
			crowded += 1
		var reach := fmod(float(codes[0]), 4.0)
		if reach >= 0.5:
			out["lines"] = int(out["lines"]) + 1
		elif reach > 0.0:
			out["soft"] = int(out["soft"]) + 1
	_check(mismatched == 0, label + ": %d shared edges are coded differently by their two triangles" % mismatched)
	_check(crowded == 0, label + ": %d edges belong to more than two triangles" % crowded)
	if want_closed:
		_check(int(out["open"]) == 0, label + ": not closed (%d open edges)" % int(out["open"]))
	return out


func _at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


func _box_around(centre: Vector3, size: Vector3) -> AABB:
	return AABB(centre - size * 0.5, size)


# --- tests ---------------------------------------------------------------------

func _test_pack() -> void:
	_check(ToonBuf.pack(Color.BLACK, 0) == 1.0, "pack: black at level 0 should be 1 (0 is reserved)")
	_check(ToonBuf.pack(Color.WHITE, 7) == 16777216.0, "pack: white at level 7 should be 2^24, got %f" % ToonBuf.pack(Color.WHITE, 7))
	_check(ToonBuf.unpack(0.0) == Color(0, 0, 0, 0) and ToonBuf.unpack_level(0.0) == 0, "unpack(0): the material's fill")
	_check(ToonBuf.pack(Color(2, -1, 0.5), 12) == ToonBuf.pack(Color(1, 0, 0.5), 7), "pack: out-of-range input is clamped")
	var rng := RandomNumberGenerator.new()
	rng.seed = 14
	var colors: Array[Color] = [Color.WHITE, Color.BLACK, Color(1, 0, 0), Color(0, 1, 0), Color(0, 0, 1), Color("#c8323c")]
	while colors.size() < 200:
		colors.append(Color(rng.randf(), rng.randf(), rng.randf()))
	var seen: Dictionary = {}
	var ok_range := true
	var ok_round := true
	var ok_shader := true
	var worst := 0.0
	for c in colors:
		for level in 8:
			var p := ToonBuf.pack(c, level)
			if p != floorf(p) or p < 1.0 or p > 16777216.0 or _f32(p) != p:
				ok_range = false
			var back := ToonBuf.unpack(p)
			worst = maxf(worst, maxf(absf(back.r - c.r), maxf(absf(back.g - c.g), absf(back.b - c.b))))
			if ToonBuf.unpack_level(p) != level or ToonBuf.pack(back, level) != p or back.a != 1.0:
				ok_round = false
			# what the vertex shader makes of it, in 32-bit arithmetic
			var d := _shader_decode(p)
			if not (is_equal_approx(float(d[0]) / 127.0, back.r) and is_equal_approx(float(d[1]) / 127.0, back.g)
					and is_equal_approx(float(d[2]) / 127.0, back.b) and int(d[3]) == level):
				ok_shader = false
			seen[p] = true
	_check(ok_range, "pack: values must be whole numbers in 1 .. 2^24 that a 32-bit float holds exactly")
	_check(ok_round, "pack / unpack / unpack_level do not round-trip")
	_check(ok_shader, "the shader's 32-bit decoding of a packed colour gives another colour or level")
	_check(worst <= 0.5 / 127.0 + 1.0e-6, "pack: quantisation error %.5f is more than half a 7-bit step" % worst)
	_check(seen.size() > 1500, "pack: too many collisions (%d distinct values of 1600)" % seen.size())
	# the code a soft edge carries: its bend in turns, below 0.5, nothing for a flat or unlined edge
	_check(is_equal_approx(ToonBuf.soft(deg_to_rad(36.0)), 0.1), "soft(36 deg) should be 0.1")
	_check(ToonBuf.soft(0.0) == 0.0 and ToonBuf.soft(1.0, 0.0) == 0.0, "soft: flat edges and edge 0 give no code")
	_check(ToonBuf.soft(PI) < 0.5 and ToonBuf.soft(0.02) > 0.0, "soft: code must stay inside (0, 0.5)")
	_check(is_equal_approx(ToonBuf.soft(deg_to_rad(36.0), LINE + DETAIL), 4.1), "soft: DETAIL is carried over")


func _test_tri_format() -> void:
	var a := Vector3(0, 0, 0)
	var b := Vector3(1, 0, 0)
	var c := Vector3(0, 1, 0)
	var wire := WireBuf.new()
	wire.tri(a, b, c, 1.0, 2.0, 5.0)
	var toon := ToonBuf.new()
	toon.tri(a, b, c, 1.0, 2.0, 5.0)
	_check(toon.verts == wire.verts and toon.colors == wire.colors and toon.uvs == wire.uvs, "tri: positions, barycentrics and UV codes must be WireBuf's")
	_check(toon.uv2s == wire.uv2s, "tri: a new ToonBuf writes UV2.y = 0 (the material's fill), like WireBuf")
	toon.set_color(Color("#c8323c"))
	_check(toon.color == Color("#c8323c") and toon.level == 0, "set_color: colour and level 0")
	toon.tri(a, b, c, 1.0, 2.0, 5.0)
	var want := ToonBuf.pack(Color("#c8323c"))
	var ok := true
	for k in 3:
		if toon.uv2s[3 + k] != Vector2(1.0, want) or toon.uvs[3 + k] != Vector2(2.0, 5.0):
			ok = false
	_check(ok, "tri: the packed colour goes to UV2.y of all three vertices, the codes stay where they were")
	_check(toon.set_glow(Color("#ff4a2a"), 5) == toon and toon.level == 5, "set_glow: returns the buffer, sets the level")
	toon.tri(a, b, c)
	_check(toon.uv2s[8].y == ToonBuf.pack(Color("#ff4a2a"), 5) and ToonBuf.unpack_level(toon.uv2s[8].y) == 5, "set_glow: emissive triangles carry their level")
	toon.set_glow(Color.WHITE, 99)
	_check(toon.level == 7, "set_glow: the level is clamped to 7")
	toon.set_glow(Color.WHITE, 0)
	_check(toon.level == 1, "set_glow: an emissive fill is at least level 1")
	toon.color = Color(0, 1, 0)
	toon.level = 0
	toon.tri(a, b, c)
	_check(toon.uv2s[11].y == ToonBuf.pack(Color(0, 1, 0)), "assigning color / level directly takes effect")
	toon.use_fill()
	toon.tri(a, b, c)
	_check(toon.uv2s[14].y == 0.0, "use_fill: back to the material's fill")
	var before := toon.tri_count()
	toon.tri(a, b, a.lerp(b, 0.5))
	_check(toon.tri_count() == before, "tri: degenerate triangles are dropped")
	# quad, poly, ribbon and box are WireBuf's and must all come through tri()
	var all := ToonBuf.new()
	all.set_color(Color("#2fae6b"))
	all.quad(a, b, Vector3(1, 1, 0), c, 1.0, 1.0, 1.0, 1.0)
	all.poly(PackedVector3Array([a, b, Vector3(1.5, 0.5, 0), Vector3(1, 1, 0), c]))
	all.ribbon(PackedVector3Array([a, b, Vector3(2, 0, 0)]), PackedVector3Array([c, c, c]))
	all.box(Transform3D.IDENTITY, Vector3.ONE)
	_check(all.tri_count() == 2 + 3 + 4 + 12, "quad / poly / ribbon / box: %d triangles, expected 21" % all.tri_count())
	var packed := ToonBuf.pack(Color("#2fae6b"))
	var carried := true
	for uv2 in all.uv2s:
		if uv2.y != packed:
			carried = false
	_check(carried, "quad / poly / ribbon / box do not all carry the current colour")
	# the mesh keeps the number exactly, and a wire material still takes it
	var mesh := all.to_mesh(Wire.material(Color.WHITE))
	var uv2_back: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	_check(uv2_back.size() == all.uv2s.size() and uv2_back[0].y == packed, "to_mesh: the packed colour changed in the mesh")
	var big := ToonBuf.new()
	big.set_glow(Color.WHITE, 7)
	big.tri(a, b, c)
	_check((big.to_mesh().surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)[0].y == 16777216.0, "to_mesh: 2^24 does not survive")


func _test_solids() -> void:
	var buf := ToonBuf.new()
	buf.set_color(Pal.VERMILION)
	buf.cylinder(_at(3, 1, 0), 0.5, 2.0, 10)
	var info := _inspect(buf, "cylinder", _box_around(Vector3(3, 1, 0), Vector3(1, 2, 1)))
	_check(int(info["tris"]) == 40, "cylinder: %d triangles, expected 40" % int(info["tris"]))
	_check(absf(buf.to_mesh().get_aabb().size.y - 2.0) < 1.0e-4 and absf(buf.to_mesh().get_aabb().size.x - 1.0) < 1.0e-4, "cylinder: wrong size")

	buf = ToonBuf.new()
	buf.cylinder(_at(0, 0, 0), 0.5, 2.0, 10, LINE, false)
	info = _inspect(buf, "open cylinder", _box_around(Vector3.ZERO, Vector3(1, 2, 1)), false)
	_check(int(info["tris"]) == 20 and int(info["open"]) == 20, "open cylinder: 20 triangles and 20 rim edges (got %d / %d)" % [int(info["tris"]), int(info["open"])])
	_check((info["codes"] as Dictionary).has(EDGE) and not (info["codes"] as Dictionary).has(LINE), "open cylinder: its rims are open borders (code 2)")

	buf = ToonBuf.new()
	buf.cone(_at(0, 5, 0), 1.0, 2.0, 10)
	info = _inspect(buf, "cone", _box_around(Vector3(0, 5, 0), Vector3(2, 2, 2)))
	_check(int(info["tris"]) == 20, "cone: %d triangles, expected 20" % int(info["tris"]))
	var tip := false
	for p in buf.verts:
		if p.is_equal_approx(Vector3(0, 6, 0)):
			tip = true
	_check(tip, "cone: no tip at +height/2")

	buf = ToonBuf.new()
	buf.frustum(_at(0, 0, 0), 1.0, 0.5, 2.0, 8)
	info = _inspect(buf, "frustum", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	_check(int(info["tris"]) == 32, "frustum: %d triangles, expected 32" % int(info["tris"]))

	buf = ToonBuf.new()
	buf.sphere(_at(1, 2, 3), 1.5, 5, 10)
	info = _inspect(buf, "sphere", _box_around(Vector3(1, 2, 3), Vector3(3, 3, 3)))
	_check(int(info["tris"]) == 80, "sphere: %d triangles, expected 80" % int(info["tris"]))
	var on_ball := true
	for p in buf.verts:
		if absf(p.distance_to(Vector3(1, 2, 3)) - 1.5) > 1.0e-4:
			on_ball = false
	_check(on_ball, "sphere: vertices off the sphere")

	buf = ToonBuf.new()
	var lantern := PackedVector2Array([Vector2(0.17, -0.44), Vector2(0.37, -0.3), Vector2(0.47, 0.0), Vector2(0.37, 0.3), Vector2(0.17, 0.44)])
	buf.lathe(_at(0, 0, 0), lantern, 8)
	info = _inspect(buf, "lathe", _box_around(Vector3.ZERO, Vector3(0.94, 0.88, 0.94)))
	_check(int(info["tris"]) == 80, "lathe: %d triangles, expected 80 (4 bands of 16 and two caps of 8)" % int(info["tris"]))
	var down := ToonBuf.new()
	var reversed := lantern.duplicate()
	reversed.reverse()
	down.lathe(_at(0, 0, 0), reversed, 8)
	var info_down := _inspect(down, "lathe, outline given top to bottom", _box_around(Vector3.ZERO, Vector3(0.94, 0.88, 0.94)))
	_check(int(info_down["tris"]) == 80 and int(info_down["lines"]) == int(info["lines"]) and int(info_down["soft"]) == int(info["soft"]),
			"lathe: the same outline top to bottom must give the same edges")
	buf = ToonBuf.new()
	buf.lathe(_at(0, 0, 0), lantern, 8, LINE, false, 40.0, false)
	info = _inspect(buf, "open lathe", _box_around(Vector3.ZERO, Vector3(0.94, 0.88, 0.94)), false)
	_check(int(info["tris"]) == 64 and int(info["open"]) == 16, "open lathe: 64 triangles, 16 rim edges (got %d / %d)" % [int(info["tris"]), int(info["open"])])

	buf = ToonBuf.new()
	var chevron := PackedVector2Array([Vector2(-1.2, -0.9), Vector2(0, -0.2), Vector2(1.2, -0.9), Vector2(1.2, 0.1), Vector2(0, 0.9), Vector2(-1.2, 0.1)])
	buf.prism(_at(0, 0, 4), chevron, 1.0)
	info = _inspect(buf, "prism", _box_around(Vector3(0, 0, 4), Vector3(2.4, 1.8, 1.0)))
	_check(int(info["tris"]) == 2 * 4 + 6 * 2, "prism: %d triangles, expected 20" % int(info["tris"]))
	_check(int(info["lines"]) == 18 and int(info["soft"]) == 0, "prism: 18 hard edges (got %d, %d soft)" % [int(info["lines"]), int(info["soft"])])

	buf = ToonBuf.new()
	buf.tube(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 2, 0), Vector3(1, 3, 0), Vector3(3, 3, 0)]), 0.2, 6, LINE)
	info = _inspect(buf, "tube", AABB(Vector3(-0.3, 0, -0.3), Vector3(3.3, 3.3, 0.6)))
	_check(int(info["tris"]) == 3 * 6 * 2 + 2 * 4, "tube: %d triangles, expected 44" % int(info["tris"]))
	_check(int(info["lines"]) == 12, "tube: 12 hard edges, the two end rims (got %d)" % int(info["lines"]))
	# the tube keeps its radius round a bend: every ring vertex is 0.2 from a segment's axis
	var near_axis := true
	for p in buf.verts:
		var best := 1.0e9
		for pair: Array in [[Vector3(0, 0, 0), Vector3(0, 2, 0)], [Vector3(0, 2, 0), Vector3(1, 3, 0)], [Vector3(1, 3, 0), Vector3(3, 3, 0)]]:
			var along: Vector3 = ((pair[1] as Vector3) - (pair[0] as Vector3)).normalized()
			best = minf(best, absf(((p - (pair[0] as Vector3)).cross(along)).length() - 0.2))
		if best > 0.01:
			near_axis = false
	_check(near_axis, "tube: a ring is not at the tube's radius from its axis")

	buf = ToonBuf.new()
	var hoop := PackedVector3Array()
	for i in 8:
		hoop.append(Vector3(cos(TAU * i / 8.0), 0.3 * sin(TAU * i / 4.0), sin(TAU * i / 8.0)) * 2.0)
	buf.tube(hoop, 0.15, 5, LINE, true)
	info = _inspect(buf, "closed tube", AABB(Vector3(-2.4, -1.0, -2.4), Vector3(4.8, 2.0, 4.8)))
	_check(int(info["tris"]) == 8 * 5 * 2 and int(info["lines"]) == 0, "closed tube: 80 triangles, no rims (got %d / %d)" % [int(info["tris"]), int(info["lines"])])

	buf = ToonBuf.new()
	buf.box(Transform3D(Basis(Vector3.UP, 0.4), Vector3(1, 2, 3)), Vector3(2, 1, 3), LINE)
	info = _inspect(buf, "box", _box_around(Vector3(1, 2, 3), Vector3(4, 1, 4)))
	_check(int(info["tris"]) == 12 and int(info["lines"]) == 12, "box: 12 triangles, 12 edges")

	# a transform moves and turns a solid
	buf = ToonBuf.new()
	buf.cylinder(Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(5, 5, 5)), 0.5, 2.0, 8)
	info = _inspect(buf, "cylinder on its side", _box_around(Vector3(5, 5, 5), Vector3(2, 1, 1)))
	# empty and silly input adds nothing
	buf = ToonBuf.new()
	buf.prism(_at(0, 0, 0), PackedVector2Array([Vector2.ZERO, Vector2.ONE]), 1.0)
	buf.lathe(_at(0, 0, 0), PackedVector2Array([Vector2(1, 0)]))
	buf.tube(PackedVector3Array([Vector3.ZERO]), 0.1)
	buf.strokes([], Transform3D.IDENTITY)
	_check(buf.is_empty(), "degenerate input should add no triangles")


func _test_edge_codes() -> void:
	# a cylinder: two rims in the given code, the side smooth (soft), nothing on the caps
	var buf := ToonBuf.new()
	buf.cylinder(_at(0, 0, 0), 1.0, 2.0, 10)
	var info := _inspect(buf, "cylinder codes", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	_check(int(info["lines"]) == 20 and int(info["soft"]) == 10, "cylinder: 20 rim edges and 10 soft side edges (got %d / %d)" % [int(info["lines"]), int(info["soft"])])
	var soft_ok := true
	for code: float in (info["codes"] as Dictionary):
		if code != 0.0 and code != LINE and not is_equal_approx(code, 0.1):
			soft_ok = false
	_check(soft_ok, "cylinder: codes should be 0, LINE and 0.1 (36 degrees), got %s" % str((info["codes"] as Dictionary).keys()))
	# facets: every facet edge inked
	buf = ToonBuf.new()
	buf.cylinder(_at(0, 0, 0), 1.0, 2.0, 10, LINE, true, true)
	info = _inspect(buf, "faceted cylinder", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	_check(int(info["lines"]) == 30 and int(info["soft"]) == 0, "faceted cylinder: 30 hard edges (got %d, %d soft)" % [int(info["lines"]), int(info["soft"])])
	# edge 0: no ink of any kind
	buf = ToonBuf.new()
	buf.cylinder(_at(0, 0, 0), 1.0, 2.0, 10, 0.0)
	buf.sphere(_at(4, 0, 0), 1.0, 5, 10, 0.0)
	buf.prism(_at(8, 0, 0), PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]), 1.0, 0.0)
	buf.tube(PackedVector3Array([Vector3(0, 4, 0), Vector3(2, 4, 0)]), 0.2)
	info = _inspect(buf, "unlined solids", AABB(Vector3(-2, -2, -2), Vector3(12, 8, 4)))
	_check(int(info["lines"]) == 0 and int(info["soft"]) == 0, "edge 0 must give solids with no codes at all")
	# a sphere is smooth all over; faceted, every edge is a line
	buf = ToonBuf.new()
	buf.sphere(_at(0, 0, 0), 1.0, 5, 10)
	info = _inspect(buf, "sphere codes", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	_check(int(info["lines"]) == 0 and int(info["soft"]) == 10 * 5 + 10 * 4, "sphere: 90 soft edges, no lines (got %d / %d)" % [int(info["soft"]), int(info["lines"])])
	buf = ToonBuf.new()
	buf.sphere(_at(0, 0, 0), 1.0, 5, 10, LINE, true)
	info = _inspect(buf, "faceted sphere", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	_check(int(info["lines"]) == 90 and int(info["soft"]) == 0, "faceted sphere: 90 lines (got %d)" % int(info["lines"]))
	# DETAIL travels with the given code, on hard and on soft edges
	buf = ToonBuf.new()
	buf.cylinder(_at(0, 0, 0), 1.0, 2.0, 10, LINE + DETAIL)
	info = _inspect(buf, "detail cylinder", _box_around(Vector3.ZERO, Vector3(2, 2, 2)))
	var detail_ok := true
	for code: float in (info["codes"] as Dictionary):
		if code != 0.0 and code != LINE + DETAIL and not is_equal_approx(code, 4.1):
			detail_ok = false
	_check(detail_ok, "detail cylinder: codes should be 0, 5 and 4.1, got %s" % str((info["codes"] as Dictionary).keys()))
	# a lathe: sharp corners of the outline are rings, gentle ones are not; a hollow is never soft
	buf = ToonBuf.new()
	buf.lathe(_at(0, 0, 0), PackedVector2Array([Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.6, 1.2), Vector2(0.9, 1.5), Vector2(0.0, 2.0)]), 8)
	info = _inspect(buf, "lathe codes", AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2)))
	# rings: the base rim (90 deg), the shoulder at y = 1 (63 deg), the waist (hollow, 108 deg: a crease), the hip (74 deg)
	_check(int(info["lines"]) == 4 * 8, "lathe: 4 rings of 8 hard edges (got %d)" % int(info["lines"]))
	buf = ToonBuf.new()
	buf.lathe(_at(0, 0, 0), PackedVector2Array([Vector2(1.0, 0.0), Vector2(0.8, 0.5), Vector2(0.75, 1.0), Vector2(0.8, 1.5), Vector2(1.0, 2.0)]), 8)
	info = _inspect(buf, "hollow lathe", AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2)))
	# only the two cap rims are hard; the gently hollow side has no ring codes at all, only its 4 x 8 meridians are soft
	_check(int(info["lines"]) == 16 and int(info["soft"]) == 32, "hollow lathe: 16 hard and 32 soft edges (got %d / %d)" % [int(info["lines"]), int(info["soft"])])
	# a prism: gentle convex corners are soft, the two outlines and sharp corners hard
	var arc := PackedVector2Array()
	for i in 13:
		arc.append(Vector2(cos(PI * i / 12.0), sin(PI * i / 12.0)))
	buf = ToonBuf.new()
	buf.prism(_at(0, 0, 0), arc, 2.0)
	info = _inspect(buf, "arch prism", AABB(Vector3(-1, 0, -1), Vector3(2, 1, 2)))
	_check(int(info["tris"]) == 2 * 11 + 13 * 2, "arch prism: %d triangles, expected 48" % int(info["tris"]))
	_check(int(info["lines"]) == 2 * 13 + 2 and int(info["soft"]) == 11, "arch prism: 28 hard and 11 soft edges (got %d / %d)" % [int(info["lines"]), int(info["soft"])])


func _test_append_and_strokes() -> void:
	var red := ToonBuf.pack(Color("#c8323c"))
	var buf := ToonBuf.new()
	buf.set_color(Color("#c8323c"))
	var wire_box := Wire.box(Vector3(2, 1, 3))
	buf.append_colored(wire_box, _at(10, 0, 0))
	_check(buf.tri_count() == 12, "append_colored: 12 triangles of a wire box")
	var ok := true
	for uv2 in buf.uv2s:
		if uv2.y != red:
			ok = false
	_check(ok, "append_colored: the appended mesh did not take the current colour")
	var src_uv2: PackedVector2Array = wire_box.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	var src_uv: PackedVector2Array = wire_box.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var codes_kept := buf.uvs == src_uv
	for i in src_uv2.size():
		if buf.uv2s[i].x != src_uv2[i].x:
			codes_kept = false
	_check(codes_kept, "append_colored: edge codes changed")
	_check(absf(buf.to_mesh().get_aabb().get_center().x - 10.0) < 1.0e-4, "append_colored: transform not applied")
	# line meshes are skipped
	buf.append_colored(Wire.circle(1.0))
	_check(buf.tri_count() == 12, "append_colored: a line mesh must be skipped")
	# append_mesh keeps the colours a toon mesh has, whatever the current colour is
	var part := ToonBuf.new()
	part.set_color(Color("#2fae6b"))
	part.box(Transform3D.IDENTITY, Vector3.ONE)
	part.set_glow(Color("#ff4a2a"), 6)
	part.box(_at(2, 0, 0), Vector3.ONE)
	var whole := ToonBuf.new()
	whole.set_color(Color.WHITE)
	whole.append_mesh(part.to_mesh(), _at(0, 5, 0))
	_check(whole.tri_count() == 24, "append_mesh: 24 triangles")
	_check(whole.uv2s[0].y == ToonBuf.pack(Color("#2fae6b")) and whole.uv2s[36].y == ToonBuf.pack(Color("#ff4a2a"), 6),
			"append_mesh: a toon mesh must keep its own colours and levels")
	whole.append_mesh(wire_box)
	_check(whole.uv2s[72].y == 0.0, "append_mesh: a wire mesh keeps UV2.y = 0 (the material's fill)")
	# strokes: 2 triangles per quad, in the transform's XY plane, no edge codes
	var quads: Array = [PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.2), Vector2(0, 0.2)]),
			PackedVector2Array([Vector2(0, 0), Vector2(0.2, 0), Vector2(0.2, 1), Vector2(0, 1)]),
			PackedVector2Array([Vector2(2, 0), Vector2(3, 0), Vector2(3, 1), Vector2(2, 1)])]
	var text := ToonBuf.new()
	text.set_glow(Color("#18e0ff"), 6)
	text.strokes(quads, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 4, 7)))
	_check(text.tri_count() == 6, "strokes: %d triangles for 3 quads" % text.tri_count())
	var plain := true
	var flat := true
	for i in text.verts.size():
		if text.uvs[i] != Vector2.ZERO or text.uv2s[i].x != 0.0 or text.uv2s[i].y != ToonBuf.pack(Color("#18e0ff"), 6):
			plain = false
		# turned 90 degrees about Y: the quads' x runs along world -z, their plane is x = 0
		if absf(text.verts[i].x) > 1.0e-5 or text.verts[i].y < 4.0 - 1.0e-5 or text.verts[i].y > 5.0 + 1.0e-5:
			flat = false
	_check(plain, "strokes: quads must carry the current colour and no edge codes")
	_check(flat, "strokes: quads are not in the XY plane of the transform")
	var box := text.to_mesh().get_aabb()
	_check(absf(box.size.z - 3.0) < 1.0e-4 and absf(box.position.z - 4.0) < 1.0e-4, "strokes: x of the quads should run along the transform's x axis: %s" % str(box))


func _uniforms(mat: ShaderMaterial) -> Dictionary:
	var names: Dictionary = {}
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		names[u["name"]] = true
	return names


func _test_materials() -> void:
	var mat := LevelMat.toon()
	_check(mat.shader != null and mat.shader.resource_path == LevelMat.TOON_SHADER and mat.shader.resource_path == "res://level/shaders/toon.gdshader", "toon: shader path")
	_check(mat.shader.get_mode() == Shader.MODE_SPATIAL, "toon: a spatial shader")
	_check((mat.get_shader_parameter("line_color") as Color).is_equal_approx(LevelMat.INK), "toon: ink is INK by default")
	_check(LevelMat.INK.is_equal_approx(Color("#0a0d1c")), "INK should be #0a0d1c")
	_check(is_equal_approx(float(mat.get_shader_parameter("energy")), 1.0) and is_equal_approx(float(mat.get_shader_parameter("line_px")), 1.5), "toon: default energy 1, line_px 1.5")
	_check((mat.get_shader_parameter("fill_color") as Color).is_equal_approx(Color.WHITE) and is_equal_approx(float(mat.get_shader_parameter("glow")), 2.6), "toon: default fill white, glow 2.6")
	_check((mat.get_shader_parameter("light_dir") as Vector3).is_equal_approx(LevelMat.TOON_LIGHT), "toon: light_dir is TOON_LIGHT")
	var neon := LevelMat.toon(Color("#ff2bd6"), 2.6, 2.0, Color("#3a2a6a"), 3.0)
	_check((neon.get_shader_parameter("line_color") as Color).is_equal_approx(Color("#ff2bd6")) and is_equal_approx(float(neon.get_shader_parameter("energy")), 2.6)
			and is_equal_approx(float(neon.get_shader_parameter("line_px")), 2.0) and (neon.get_shader_parameter("fill_color") as Color).is_equal_approx(Color("#3a2a6a"))
			and is_equal_approx(float(neon.get_shader_parameter("glow")), 3.0), "toon: arguments not passed on")
	var hazed := LevelMat.toon_haze(mat, 120.0, 600.0)
	_check(hazed == mat and is_equal_approx(float(mat.get_shader_parameter("haze_start")), 120.0) and is_equal_approx(float(mat.get_shader_parameter("haze_end")), 600.0)
			and (mat.get_shader_parameter("haze_color") as Color).is_equal_approx(LevelMat.TOON_HAZE), "toon_haze: start, end and colour")

	var win := LevelMat.toon_windows(Pal.NAVY, Color("#ffc878"), Color("#9fd8ff"), 0.5, 3.0, 2.2, Vector2(1.2, 1.4), 3)
	_check(win.shader != null and win.shader.resource_path == LevelMat.TOON_WINDOWS_SHADER and win.shader.resource_path == "res://level/shaders/toon_windows.gdshader", "toon_windows: shader path")
	_check((win.get_shader_parameter("fill_color") as Color).is_equal_approx(Pal.NAVY), "toon_windows: the wall colour is fill_color")
	_check((win.get_shader_parameter("lit_a") as Color).is_equal_approx(Color("#ffc878")) and (win.get_shader_parameter("lit_b") as Color).is_equal_approx(Color("#9fd8ff")), "toon_windows: lit colours")
	_check(is_equal_approx(float(win.get_shader_parameter("lit_share")), 0.5) and is_equal_approx(float(win.get_shader_parameter("floor_height")), 3.0)
			and is_equal_approx(float(win.get_shader_parameter("window_pitch")), 2.2) and (win.get_shader_parameter("window_size") as Vector2).is_equal_approx(Vector2(1.2, 1.4))
			and is_equal_approx(float(win.get_shader_parameter("lit_level")), 3.0), "toon_windows: grid parameters")
	_check((win.get_shader_parameter("line_color") as Color).is_equal_approx(LevelMat.INK) and (win.get_shader_parameter("light_dir") as Vector3).is_equal_approx(LevelMat.TOON_LIGHT), "toon_windows: ink and light")
	var win_default := LevelMat.toon_windows(Pal.SLATE)
	_check((win_default.get_shader_parameter("lit_a") as Color).is_equal_approx(Pal.WINDOW_WARM) and (win_default.get_shader_parameter("lit_b") as Color).is_equal_approx(Pal.WINDOW_COOL), "toon_windows: default lights are the palette's")

	var water := LevelMat.toon_water(Pal.WATER_DEEP, Pal.WATER_LIGHT, Color("#b8e6ff"), 3, 5.0, Vector2(0.5, 0.2))
	_check(water.shader != null and water.shader.resource_path == LevelMat.TOON_WATER_SHADER and water.shader.resource_path == "res://level/shaders/toon_water.gdshader", "toon_water: shader path")
	_check((water.get_shader_parameter("deep_color") as Color).is_equal_approx(Pal.WATER_DEEP) and (water.get_shader_parameter("light_color") as Color).is_equal_approx(Pal.WATER_LIGHT)
			and (water.get_shader_parameter("glint_color") as Color).is_equal_approx(Color("#b8e6ff")), "toon_water: colours")
	_check(is_equal_approx(float(water.get_shader_parameter("glint_level")), 3.0) and is_equal_approx(float(water.get_shader_parameter("pattern_scale")), 5.0)
			and (water.get_shader_parameter("drift") as Vector2).is_equal_approx(Vector2(0.5, 0.2)), "toon_water: pattern parameters")
	_check(LevelMat.toon_water().shader == water.shader and LevelMat.toon().shader == mat.shader, "materials of one kind share one shader")

	# the compiled shaders list the uniforms the kit promises (an include that failed to compile lists none)
	var shared: Array[String] = ["line_color", "energy", "line_px", "detail_fade_start", "detail_fade_end", "far_dim", "fill_color", "light_dir",
			"band_hi", "band_lo", "band_soft", "lit_gain", "shade_gain", "shade_tint", "fill_max", "glow", "flicker_amount", "flicker_speed",
			"haze_color", "haze_start", "haze_end"]
	var per_shader: Dictionary = {
		"toon": [mat, []],
		"toon_windows": [win, ["floor_height", "window_pitch", "window_size", "sill", "margin", "lit_share", "warm_share", "lit_a", "lit_b", "lit_level", "dark_color"]],
		"toon_water": [water, ["deep_color", "light_color", "glint_color", "glint_level", "pattern_scale", "drift", "band_share", "ring_share", "glint_share"]],
	}
	for shader_name: String in per_shader:
		var names := _uniforms(per_shader[shader_name][0])
		for u: String in shared + (per_shader[shader_name][1] as Array):
			_check(names.has(u), "%s: no uniform %s" % [shader_name, u])
	# a toon mesh on a node, and a ToonBuf surface next to a wire one in the same mesh
	var buf := ToonBuf.new()
	buf.set_color(Pal.VERMILION)
	buf.box(Transform3D.IDENTITY, Vector3.ONE)
	var node := buf.to_node("Toon", mat)
	_check(node != null and node.mesh.surface_get_material(0) == mat and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "to_node with a toon material")
	var mesh := node.mesh as ArrayMesh
	var wire := WireBuf.new()
	wire.box(Transform3D.IDENTITY, Vector3.ONE * 2.0)
	_check(wire.add_to(mesh, Wire.material(Color.WHITE)) and mesh.get_surface_count() == 2, "a toon surface and a wire surface share a mesh")
	node.free()


func _test_multimesh() -> void:
	var buf := ToonBuf.new()
	buf.set_color(Color.WHITE)
	buf.box(Transform3D.IDENTITY, Vector3.ONE)
	var mesh := buf.to_mesh()
	var mat := LevelMat.toon()
	var xforms: Array[Transform3D] = [_at(0, 0, 0), _at(3, 0, 0), _at(6, 0, 0)]
	var plain := LevelMat.toon_multimesh("Plain", mesh, mat, xforms)
	_check(plain.name == "Plain" and plain.multimesh.instance_count == 3 and plain.multimesh.mesh == mesh and plain.material_override == mat, "toon_multimesh: node, mesh, material")
	_check(not plain.multimesh.use_custom_data and not plain.multimesh.use_colors, "toon_multimesh: no tints and no phases, no custom data")
	# (the headless renderer keeps no instance data: check the buffer only where there is one)
	var plain_data := plain.multimesh.buffer
	if plain_data.size() == 3 * 12:
		_check(is_equal_approx(plain_data[12 + 3], 3.0) and is_equal_approx(plain_data[24 + 3], 6.0), "toon_multimesh: transforms")
	_check(plain.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "toon_multimesh: no shadows")
	plain.free()
	var tints := PackedColorArray([Color("#c8323c"), Color("#2f6fb8")])
	var tinted := LevelMat.toon_multimesh("Tinted", mesh, mat, xforms, tints, PackedFloat32Array([0.25, 0.5, 0.75]))
	var mm := tinted.multimesh
	# custom data without white instance colours would multiply the barycentrics (COLOR) away
	# in the OpenGL renderer, as in LevelMat.multimesh()
	_check(mm.use_custom_data and mm.use_colors, "toon_multimesh: custom data must come with instance colours")
	var data := mm.buffer
	if data.size() == 3 * 20:
		var ok := true
		for i in 3:
			var want := tints[i % 2]
			var colour := Color(data[i * 20 + 12], data[i * 20 + 13], data[i * 20 + 14], data[i * 20 + 15])
			var custom := Color(data[i * 20 + 16], data[i * 20 + 17], data[i * 20 + 18], data[i * 20 + 19])
			if not colour.is_equal_approx(Color.WHITE) or not custom.is_equal_approx(Color(want.r, want.g, want.b, 0.25 * (i + 1))):
				ok = false
		_check(ok, "toon_multimesh: instance colours must be white, custom data (tint, phase)")
	tinted.free()
	var phased := LevelMat.toon_multimesh("Phased", mesh, mat, xforms, PackedColorArray(), PackedFloat32Array([0.1]))
	_check(phased.multimesh.use_custom_data and phased.multimesh.use_colors, "toon_multimesh: phases alone also need custom data and colours")
	phased.free()


func _test_shader_sources() -> void:
	var inc := FileAccess.get_file_as_string("res://level/shaders/toon.gdshaderinc")
	# lines are line_px wide on a 720-line picture and scale up with a taller one, as the wire shaders' are
	_check(inc.contains("VIEWPORT_SIZE.y / 720.0"), "toon.gdshaderinc: the line width does not follow the viewport height")
	_check(inc.contains("floor(packed / 2097152.0)") and inc.contains("floor(packed / 16384.0)") and inc.contains("floor(packed / 128.0)"),
			"toon.gdshaderinc: the packed colour is not decoded as ToonBuf.pack() packs it")
	_check(not inc.contains("+ 0.5) / 2097152.0"), "toon.gdshaderinc: a rounding half breaks white at levels 4..7 (no halves above 2^23)")
	_check(inc.contains("dFdx") and inc.contains("dFdy") or inc.contains("toon_normal"), "toon.gdshaderinc: no derivative normal")
	_check(inc.contains("RENDERER_COMPATIBILITY"), "toon.gdshaderinc: the per-renderer colour handling is gone")
	for file: String in ["toon", "toon_windows", "toon_water"]:
		var code := FileAccess.get_file_as_string("res://level/shaders/%s.gdshader" % file)
		_check(code.contains("#include \"toon.gdshaderinc\""), file + ": does not include the shared body")
		_check(code.contains("render_mode unshaded, cull_disabled;"), file + ": must be unshaded and two-sided")
		_check(code.contains("TOON_PX_SCALE"), file + ": the ink does not use the viewport scale")
		_check(code.contains("dFdx(VERTEX)") and code.contains("dFdy(VERTEX)"), file + ": no derivative normal")
		for banned: String in ["blend_", "depth_draw_never", "ALPHA", "light()", "SCREEN_TEXTURE", "hint_screen_texture", "hint_depth_texture", "NORMAL_ROUGHNESS"]:
			_check(not code.contains(banned) and not inc.contains(banned), "%s: must stay opaque, unlit and free of screen textures (found %s)" % [file, banned])
	_check(FileAccess.get_file_as_string("res://level/shaders/toon_windows.gdshader").contains("MODEL_MATRIX") or inc.contains("MODEL_MATRIX * vec4(VERTEX, 1.0)"),
			"toon_windows: the world position must come from vertex()")


func _test_palette() -> void:
	var fills := Pal.fills()
	var glows := Pal.glows()
	_check(fills.size() >= 28 and glows.size() >= 10, "palette: %d fills and %d glows" % [fills.size(), glows.size()])
	var names: Dictionary = {}
	var consts: Dictionary = (Pal as Script).get_script_constant_map()
	for entry: Array in fills:
		var c: Color = entry[1]
		var top := maxf(c.r, maxf(c.g, c.b))
		names[entry[0]] = true
		_check(top <= LevelMat.TOON_MAX + 1.0e-6, "palette: %s is brighter than TOON_MAX (%.3f): it would be dimmed, or bloom" % [entry[0], top])
		_check(top >= LevelMat.TOON_MIN, "palette: %s is too dark to read (%.3f)" % [entry[0], top])
		_check(consts.get(entry[0]) == c, "palette: fills() and the constant %s differ" % entry[0])
		var back := ToonBuf.unpack(ToonBuf.pack(c))
		_check(maxf(absf(back.r - c.r), maxf(absf(back.g - c.g), absf(back.b - c.b))) < 0.005, "palette: %s does not survive packing" % entry[0])
	for entry: Array in glows:
		var c: Color = entry[1]
		names[entry[0]] = true
		_check(maxf(c.r, maxf(c.g, c.b)) >= 0.95, "palette: glow colour %s should have a full channel" % entry[0])
		_check(consts.get(entry[0]) == c, "palette: glows() and the constant %s differ" % entry[0])
	_check(names.size() == fills.size() + glows.size(), "palette: a name is listed twice")
	var listed := 0
	for const_name: String in consts:
		if consts[const_name] is Color:
			listed += 1
			_check(names.has(const_name), "palette: %s is in neither fills() nor glows()" % const_name)
	_check(listed == names.size(), "palette: %d colour constants, %d listed" % [listed, names.size()])
	for wanted: String in ["ASPHALT", "ASPHALT_LIGHT", "KERB_RED", "KERB_WHITE", "CONCRETE", "VERMILION", "DEEP_RED", "GOLD", "JADE_ROOF",
			"CREAM_WALL", "FOLIAGE_DARK", "FOLIAGE", "FOLIAGE_LIGHT", "BAMBOO", "WATER_DEEP", "WATER_LIGHT", "STONE", "BLOSSOM", "WOOD",
			"STEEL", "LANTERN_RED", "LANTERN_ORANGE", "PAPER", "WINDOW_WARM", "WINDOW_COOL", "NEON_MAGENTA", "NEON_CYAN", "NEON_LIME",
			"NEON_ORANGE", "NAVY", "NAVY_LIGHT", "SLATE", "TOWER_GLASS"]:
		_check(names.has(wanted), "palette: %s is missing" % wanted)
	# the neon of the road and rails is in the palette as it is on the road
	_check(Pal.NEON_CYAN == LevelMat.ROAD and Pal.NEON_MAGENTA == LevelMat.RAIL, "palette: neon cyan / magenta should be the road's and the rails'")
	_check(LevelMat.TOON_MAX < 0.9 and LevelMat.TOON_MIN > 0.05 and LevelMat.TOON_MIN < LevelMat.TOON_MAX, "TOON_MIN / TOON_MAX")
	# tops are lit, a wall is never lit, and the four walls of a box fall into two tones
	var light := LevelMat.TOON_LIGHT.normalized()
	_check(light.y > 0.70 and absf(light.x) < 0.70 and absf(light.z) < 0.70 and -absf(light.x) < -0.10 and -absf(light.z) < -0.10,
			"TOON_LIGHT does not give the tones the shader's default bands are set for")
