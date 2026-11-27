class_name Wire
extends RefCounted
## Wireframe kit: meshes that carry per-triangle edge codes plus the material that
## turns them into crisp, glowing, constant-width lines (see shaders/wire.gdshaderinc).
##
## Typical use:
##   var mesh := Wire.box(Vector3(2, 1, 3))                 # or from_polys / from_mesh
##   var node := Wire.instance(mesh, Wire.material(Color("#18e0ff")))
##   add_child(node)
##
## Every triangle owns its three vertices (nothing is indexed or shared), so a mesh
## costs 3 vertices per triangle. Keep meshes coarse; that is the look anyway.

const SHADER_PATH := "res://core/shaders/wire.gdshader"
const SHADER_SEE_THROUGH_PATH := "res://core/shaders/wire_see_through.gdshader"

## Bits of the per-triangle flag byte taken by from_tris(): which edges get a line.
const EDGE_AB := 1
const EDGE_BC := 2
const EDGE_CA := 4
const EDGE_ALL := 7
## Shift a drawn-edge bit left by 3 to also mark the line as "detail": it fades out
## between the material's detail_fade_start and detail_fade_end distances.
const DETAIL_AB := 8
const DETAIL_BC := 16
const DETAIL_CA := 32
const DETAIL_ALL := 56

const _WELD := 2000.0              # vertices closer than 0.5 mm count as the same point


# ---------------------------------------------------------------------------
# material, nodes, environment
# ---------------------------------------------------------------------------

## line: line colour (sRGB). energy: HDR multiplier (2-4 glows). fill: colour of the
## faces between the lines (hidden-line look). line_px: line width in pixels.
## see_through = true draws lines only, additive, so things behind stay visible.
## Further shader parameters can be set on the result with set_shader_parameter():
## detail_fade_start / detail_fade_end (metres), far_dim (0..1), back_dim (0..1).
static func material(line: Color, energy := 3.0, fill := Color(0.02, 0.004, 0.05),
		line_px := 1.6, see_through := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_SEE_THROUGH_PATH if see_through else SHADER_PATH) as Shader
	mat.set_shader_parameter("line_color", line)
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("fill_color", fill)
	mat.set_shader_parameter("line_px", line_px)
	return mat


static func instance(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Dark background + glow tuned for the wire look. For tests and screenshots; the
## level owns the real environment.
static func basic_environment() -> WorldEnvironment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#05010d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 0.5
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 3.0
	env.glow_intensity = 2.0
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	var levels: Array[float] = [0.0, 1.0, 1.0, 0.6, 0.3, 0.0, 0.0]
	for i in levels.size():
		env.set_glow_level(i, levels[i])
	var node := WorldEnvironment.new()
	node.environment = env
	return node


# ---------------------------------------------------------------------------
# mesh construction
# ---------------------------------------------------------------------------

## Lowest level. verts: 3 per triangle (A, B, C). flags: one byte per triangle,
## EDGE_* bits choose which edges get a line, DETAIL_* bits mark distance-faded lines.
## Returns the surface arrays (for meshes with several surfaces).
## A drawn edge that no other triangle also draws (an open border) automatically gets
## double reach so it is as thick as a line shared by two faces.
static func arrays_from_tris(verts: PackedVector3Array, flags: PackedByteArray) -> Array:
	@warning_ignore("integer_division")
	var ntri: int = mini(verts.size() / 3, flags.size())
	# weld ids
	var ids := PackedInt32Array()
	ids.resize(ntri * 3)
	var lookup: Dictionary = {}
	for i in ntri * 3:
		var key := Vector3i((verts[i] * _WELD).round())
		var id: int = lookup.get(key, -1)
		if id < 0:
			id = lookup.size()
			lookup[key] = id
		ids[i] = id
	# how many triangles draw each geometric edge
	var counts: Dictionary = {}
	for t in ntri:
		var fl: int = flags[t]
		for e in 3:
			if fl & (1 << e):
				var key := _edge_key(ids[t * 3 + e], ids[t * 3 + (e + 1) % 3])
				counts[key] = int(counts.get(key, 0)) + 1
	var out_v := PackedVector3Array()
	var out_c := PackedColorArray()
	var out_uv := PackedVector2Array()
	var out_uv2 := PackedVector2Array()
	for t in ntri:
		var a := verts[t * 3]
		var b := verts[t * 3 + 1]
		var c := verts[t * 3 + 2]
		if (b - a).cross(c - a).length_squared() < 1.0e-14:
			continue
		var fl: int = flags[t]
		var code := [0.0, 0.0, 0.0]      # AB, BC, CA
		for e in 3:
			if fl & (1 << e):
				var key := _edge_key(ids[t * 3 + e], ids[t * 3 + (e + 1) % 3])
				var w := 2.0 if int(counts[key]) <= 1 else 1.0
				if fl & (8 << e):
					w += 4.0
				code[e] = w
		# shader wants the code of the edge opposite A, B, C = BC, CA, AB
		var uv := Vector2(code[1], code[2])
		var uv2 := Vector2(code[0], 0.0)
		out_v.append(a)
		out_v.append(b)
		out_v.append(c)
		out_c.append(Color(1, 0, 0))
		out_c.append(Color(0, 1, 0))
		out_c.append(Color(0, 0, 1))
		for _k in 3:
			out_uv.append(uv)
			out_uv2.append(uv2)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_v
	arrays[Mesh.ARRAY_COLOR] = out_c
	arrays[Mesh.ARRAY_TEX_UV] = out_uv
	arrays[Mesh.ARRAY_TEX_UV2] = out_uv2
	return arrays


## Like arrays_from_tris() but returns a ready one-surface mesh.
static func from_tris(verts: PackedVector3Array, flags: PackedByteArray) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := arrays_from_tris(verts, flags)
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if v.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Array of PackedVector3Array convex polygons (3 or more corners, any winding).
## Each polygon is filled and outlined; no lines are drawn across its interior.
static func from_polys(polys: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var flags := PackedByteArray()
	for poly: PackedVector3Array in polys:
		_append_poly(verts, flags, poly)
	return from_tris(verts, flags)


## Any triangle mesh -> wire mesh that shows only its feature edges: open borders and
## edges where the two faces meet at more than crease_deg degrees.
static func from_mesh(mesh: Mesh, crease_deg := 15.0) -> ArrayMesh:
	var verts := PackedVector3Array()
	if mesh is PrimitiveMesh:
		_append_surface_tris(verts, (mesh as PrimitiveMesh).get_mesh_arrays())
	else:
		for si in mesh.get_surface_count():
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			_append_surface_tris(verts, mesh.surface_get_arrays(si))
	@warning_ignore("integer_division")
	var ntri: int = verts.size() / 3
	var ids := PackedInt32Array()
	ids.resize(ntri * 3)
	var lookup: Dictionary = {}
	for i in ntri * 3:
		var key := Vector3i((verts[i] * _WELD).round())
		var id: int = lookup.get(key, -1)
		if id < 0:
			id = lookup.size()
			lookup[key] = id
		ids[i] = id
	var normals := PackedVector3Array()
	normals.resize(ntri)
	var owners: Dictionary = {}        # edge key -> PackedInt32Array of triangle indices
	for t in ntri:
		var nrm := (verts[t * 3 + 1] - verts[t * 3]).cross(verts[t * 3 + 2] - verts[t * 3])
		normals[t] = nrm.normalized() if nrm.length_squared() > 1.0e-14 else Vector3.ZERO
		if normals[t] == Vector3.ZERO:
			continue
		for e in 3:
			var key := _edge_key(ids[t * 3 + e], ids[t * 3 + (e + 1) % 3])
			var lst: PackedInt32Array = owners.get(key, PackedInt32Array())
			lst.append(t)
			owners[key] = lst
	var cos_crease := cos(deg_to_rad(crease_deg))
	var flags := PackedByteArray()
	flags.resize(ntri)
	for t in ntri:
		var fl := 0
		if normals[t] != Vector3.ZERO:
			for e in 3:
				var key := _edge_key(ids[t * 3 + e], ids[t * 3 + (e + 1) % 3])
				var lst: PackedInt32Array = owners[key]
				var draw := lst.size() != 2
				if not draw:
					var other: int = lst[1] if lst[0] == t else lst[0]
					draw = normals[t].dot(normals[other]) < cos_crease
				if draw:
					fl |= 1 << e
		flags[t] = fl
	return from_tris(verts, flags)


## PRIMITIVE_LINES mesh (1 px hardware lines) for arcs, lightning, orbits. Works with
## Wire.material(); the whole line takes the line colour.
static func polyline(points: PackedVector3Array, closed := false) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var n := points.size()
	if n < 2:
		return mesh
	var out_v := PackedVector3Array()
	var segs := n if closed else n - 1
	for i in segs:
		out_v.append(points[i])
		out_v.append(points[(i + 1) % n])
	var out_c := PackedColorArray()
	var out_uv := PackedVector2Array()
	var out_uv2 := PackedVector2Array()
	out_c.resize(out_v.size())
	out_uv.resize(out_v.size())
	out_uv2.resize(out_v.size())
	for i in out_v.size():
		out_c[i] = Color(0, 0, 0)
		out_uv[i] = Vector2(1, 1)
		out_uv2[i] = Vector2(1, 0)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_v
	arrays[Mesh.ARRAY_COLOR] = out_c
	arrays[Mesh.ARRAY_TEX_UV] = out_uv
	arrays[Mesh.ARRAY_TEX_UV2] = out_uv2
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


## Joins wire meshes into one single-surface mesh (one draw call, one material).
## parts: Array of [Mesh, Transform3D] pairs (a bare Mesh counts as identity).
## Only triangle surfaces made by this kit are taken.
static func merged(parts: Array) -> ArrayMesh:
	var out_v := PackedVector3Array()
	var out_c := PackedColorArray()
	var out_uv := PackedVector2Array()
	var out_uv2 := PackedVector2Array()
	for part: Variant in parts:
		var mesh: Mesh = null
		var xf := Transform3D.IDENTITY
		if part is Mesh:
			mesh = part
		elif part is Array and (part as Array).size() >= 1:
			mesh = (part as Array)[0]
			if (part as Array).size() >= 2:
				xf = (part as Array)[1]
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr: Array = mesh.surface_get_arrays(si)
			if arr.size() < Mesh.ARRAY_MAX or arr[Mesh.ARRAY_COLOR] == null \
					or arr[Mesh.ARRAY_TEX_UV] == null or arr[Mesh.ARRAY_TEX_UV2] == null:
				continue
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for p in v:
				out_v.append(xf * p)
			out_c.append_array(arr[Mesh.ARRAY_COLOR] as PackedColorArray)
			out_uv.append_array(arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)
			out_uv2.append_array(arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)
	var result := ArrayMesh.new()
	if out_v.size() == 0:
		return result
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_v
	arrays[Mesh.ARRAY_COLOR] = out_c
	arrays[Mesh.ARRAY_TEX_UV] = out_uv
	arrays[Mesh.ARRAY_TEX_UV2] = out_uv2
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


# ---------------------------------------------------------------------------
# primitives (all centred on the origin; "up" axis is +Y)
# ---------------------------------------------------------------------------

static func box(size: Vector3) -> ArrayMesh:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for i in 8:
		c.append(Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z))
	var faces: Array = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	var polys: Array = []
	for f: Array in faces:
		polys.append(PackedVector3Array([c[f[0]], c[f[1]], c[f[2]], c[f[3]]]))
	return from_polys(polys)


## Upright cylinder (axis Y). caps = false leaves a tube.
static func cylinder(radius: float, height: float, sides := 12, caps := true) -> ArrayMesh:
	return frustum(radius, radius, height, sides, caps)


## Cone with its base at -height/2 and its tip at +height/2.
static func cone(radius: float, height: float, sides := 12) -> ArrayMesh:
	return frustum(radius, 0.0, height, sides, true)


## Truncated cone: radius_bottom at -height/2, radius_top at +height/2 (0 = pointed).
static func frustum(radius_bottom: float, radius_top: float, height: float, sides := 12, caps := true) -> ArrayMesh:
	sides = maxi(sides, 3)
	var polys: Array = []
	var bottom := PackedVector3Array()
	var top := PackedVector3Array()
	for i in sides:
		var a := TAU * i / sides
		bottom.append(Vector3(cos(a) * radius_bottom, -height * 0.5, sin(a) * radius_bottom))
		top.append(Vector3(cos(a) * radius_top, height * 0.5, sin(a) * radius_top))
	for i in sides:
		var j := (i + 1) % sides
		if radius_top <= 1.0e-6:
			polys.append(PackedVector3Array([bottom[i], bottom[j], top[i]]))
		elif radius_bottom <= 1.0e-6:
			polys.append(PackedVector3Array([bottom[i], top[j], top[i]]))
		else:
			polys.append(PackedVector3Array([bottom[i], bottom[j], top[j], top[i]]))
	if caps:
		if radius_bottom > 1.0e-6:
			polys.append(bottom)
		if radius_top > 1.0e-6:
			polys.append(top)
	return from_polys(polys)


## Latitude / longitude sphere. rings = bands from pole to pole.
static func sphere(radius: float, rings := 6, segments := 12) -> ArrayMesh:
	rings = maxi(rings, 2)
	segments = maxi(segments, 3)
	var polys: Array = []
	for j in rings:
		var p0 := -PI * 0.5 + PI * j / rings
		var p1 := -PI * 0.5 + PI * (j + 1) / rings
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			var v00 := _sph(radius, p0, a0)
			var v01 := _sph(radius, p0, a1)
			var v10 := _sph(radius, p1, a0)
			var v11 := _sph(radius, p1, a1)
			if j == 0:
				polys.append(PackedVector3Array([v00, v11, v10]))
			elif j == rings - 1:
				polys.append(PackedVector3Array([v00, v01, v10]))
			else:
				polys.append(PackedVector3Array([v00, v01, v11, v10]))
	return from_polys(polys)


## Torus lying flat (axis Y): ring_radius to the tube centre, tube_radius of the tube.
static func torus(ring_radius: float, tube_radius: float, ring_segments := 24, tube_sides := 8) -> ArrayMesh:
	ring_segments = maxi(ring_segments, 3)
	tube_sides = maxi(tube_sides, 3)
	var polys: Array = []
	for i in ring_segments:
		var a0 := TAU * i / ring_segments
		var a1 := TAU * (i + 1) / ring_segments
		for j in tube_sides:
			var b0 := TAU * j / tube_sides
			var b1 := TAU * (j + 1) / tube_sides
			polys.append(PackedVector3Array([
				_tor(ring_radius, tube_radius, a0, b0), _tor(ring_radius, tube_radius, a1, b0),
				_tor(ring_radius, tube_radius, a1, b1), _tor(ring_radius, tube_radius, a0, b1)]))
	return from_polys(polys)


## Extrusion: a 2D outline in the XY plane (convex or concave, no holes) pushed
## depth metres along Z (from -depth/2 to +depth/2). Good for wedges, chevrons, fins.
static func prism(profile: PackedVector2Array, depth: float) -> ArrayMesh:
	var n := profile.size()
	var verts := PackedVector3Array()
	var flags := PackedByteArray()
	if n < 3:
		return ArrayMesh.new()
	var zf := depth * 0.5
	# caps
	var tri_idx := Geometry2D.triangulate_polygon(profile)
	@warning_ignore("integer_division")
	for t in tri_idx.size() / 3:
		var ia := tri_idx[t * 3]
		var ib := tri_idx[t * 3 + 1]
		var ic := tri_idx[t * 3 + 2]
		var fl := 0
		if _adjacent(ia, ib, n):
			fl |= EDGE_AB
		if _adjacent(ib, ic, n):
			fl |= EDGE_BC
		if _adjacent(ic, ia, n):
			fl |= EDGE_CA
		for z: float in [zf, -zf]:
			verts.append(Vector3(profile[ia].x, profile[ia].y, z))
			verts.append(Vector3(profile[ib].x, profile[ib].y, z))
			verts.append(Vector3(profile[ic].x, profile[ic].y, z))
			flags.append(fl)
	# sides
	for i in n:
		var j := (i + 1) % n
		var a := Vector3(profile[i].x, profile[i].y, zf)
		var b := Vector3(profile[j].x, profile[j].y, zf)
		var c := Vector3(profile[j].x, profile[j].y, -zf)
		var d := Vector3(profile[i].x, profile[i].y, -zf)
		_append_poly(verts, flags, PackedVector3Array([a, b, c, d]))
	return from_tris(verts, flags)


## Flat grid in the XZ plane, cells_x by cells_z cells.
static func grid(size_x: float, size_z: float, cells_x: int, cells_z: int) -> ArrayMesh:
	cells_x = maxi(cells_x, 1)
	cells_z = maxi(cells_z, 1)
	var polys: Array = []
	for i in cells_x:
		var x0 := -size_x * 0.5 + size_x * i / cells_x
		var x1 := -size_x * 0.5 + size_x * (i + 1) / cells_x
		for j in cells_z:
			var z0 := -size_z * 0.5 + size_z * j / cells_z
			var z1 := -size_z * 0.5 + size_z * (j + 1) / cells_z
			polys.append(PackedVector3Array([Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)]))
	return from_polys(polys)


## Circle outline in the XZ plane as a line mesh.
static func circle(radius: float, sides := 32) -> ArrayMesh:
	var pts := PackedVector3Array()
	for i in maxi(sides, 3):
		var a := TAU * i / maxi(sides, 3)
		pts.append(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
	return polyline(pts, true)


# ---------------------------------------------------------------------------
# internals
# ---------------------------------------------------------------------------

static func _edge_key(a: int, b: int) -> int:
	return (mini(a, b) << 32) | maxi(a, b)


static func _adjacent(a: int, b: int, n: int) -> bool:
	var d := absi(a - b)
	return d == 1 or d == n - 1


static func _sph(radius: float, lat: float, lon: float) -> Vector3:
	return Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon)) * radius


static func _tor(ring: float, tube: float, a: float, b: float) -> Vector3:
	var rr := ring + tube * cos(b)
	return Vector3(cos(a) * rr, tube * sin(b), sin(a) * rr)


# fan-triangulates a convex polygon, outlining it
static func _append_poly(verts: PackedVector3Array, flags: PackedByteArray, poly: PackedVector3Array) -> void:
	var n := poly.size()
	if n < 3:
		return
	for i in range(1, n - 1):
		verts.append(poly[0])
		verts.append(poly[i])
		verts.append(poly[i + 1])
		var fl := EDGE_BC
		if i == 1:
			fl |= EDGE_AB
		if i == n - 2:
			fl |= EDGE_CA
		flags.append(fl)


static func _append_surface_tris(verts: PackedVector3Array, arr: Array) -> void:
	if arr.size() <= Mesh.ARRAY_INDEX or arr[Mesh.ARRAY_VERTEX] == null:
		return
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if arr[Mesh.ARRAY_INDEX] != null:
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if idx.size() > 0:
			for i in idx:
				verts.append(v[i])
			return
	verts.append_array(v)
