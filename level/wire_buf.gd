class_name WireBuf
extends RefCounted
## Fast triangle buffer in the Wire kit's vertex format (COLOR = barycentric, UV.xy +
## UV2.x = per-triangle edge codes), for geometry whose shared edges are known while
## it is being built (roads, ribbons, big generated props). Unlike
## Wire.arrays_from_tris() nothing is welded or counted, so the caller says how each
## edge is drawn:
##
##   0          no line
##   LINE (1)   line shared with the neighbouring triangle (each draws its half)
##   EDGE (2)   open border, drawn at double reach by this triangle alone
##   BOLD (3)   extra heavy line
##   + DETAIL   the line fades out with distance (material detail_fade_start / _end)
##
## The result renders with Wire.material() and with the level's own wire shaders.

const NONE := 0.0
const LINE := 1.0
const EDGE := 2.0
const BOLD := 3.0
const DETAIL := 4.0

var verts := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()


func is_empty() -> bool:
	return verts.is_empty()


func tri_count() -> int:
	@warning_ignore("integer_division")
	return verts.size() / 3


## Triangle a, b, c with the edge codes of ab, bc and ca.
func tri(a: Vector3, b: Vector3, c: Vector3, e_ab: float = 0.0, e_bc: float = 0.0, e_ca: float = 0.0) -> void:
	if (b - a).cross(c - a).length_squared() < 1.0e-12:
		return
	verts.append(a)
	verts.append(b)
	verts.append(c)
	colors.append(Color(1, 0, 0))
	colors.append(Color(0, 1, 0))
	colors.append(Color(0, 0, 1))
	# the shader wants the code of the edge opposite each vertex: bc, ca, ab
	var uv := Vector2(e_bc, e_ca)
	var uv2 := Vector2(e_ab, 0.0)
	uvs.append(uv)
	uvs.append(uv)
	uvs.append(uv)
	uv2s.append(uv2)
	uv2s.append(uv2)
	uv2s.append(uv2)


## Quad a, b, c, d (in order round the outline) with the codes of ab, bc, cd and da.
## diag draws the a-c diagonal.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, e_ab: float = 0.0, e_bc: float = 0.0,
		e_cd: float = 0.0, e_da: float = 0.0, diag: float = 0.0) -> void:
	tri(a, b, c, e_ab, e_bc, diag)
	tri(a, c, d, diag, e_cd, e_da)


## Convex polygon (fan), outlined with one code.
func poly(points: PackedVector3Array, edge: float = 2.0) -> void:
	var n := points.size()
	for i in range(1, n - 1):
		tri(points[0], points[i], points[i + 1], edge if i == 1 else 0.0, edge, edge if i == n - 2 else 0.0)


## Flat ribbon along a polyline: `side` is the half-width vector at every point (same
## size as points). Both long edges are drawn; `rungs` draws the cross lines too.
func ribbon(points: PackedVector3Array, sides: PackedVector3Array, edge: float = 2.0, rungs: float = 0.0,
		closed: bool = false) -> void:
	var n := points.size()
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		var cap0 := rungs
		var cap1 := rungs
		if not closed:
			if i == 0:
				cap0 = edge
			if i == segs - 1:
				cap1 = edge
		quad(points[i] - sides[i], points[i] + sides[i], points[j] + sides[j], points[j] - sides[j],
				cap0, edge, cap1, edge)


## Axis-aligned box in the space of `xf`, every face outlined.
func box(xf: Transform3D, size: Vector3, edge: float = 1.0) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z))
	for f: Array in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		quad(c[f[0]], c[f[1]], c[f[2]], c[f[3]], edge, edge, edge, edge)


## Appends another wire mesh (made by this class or the Wire kit), transformed.
func append_mesh(mesh: Mesh, xf: Transform3D = Transform3D.IDENTITY) -> void:
	for si in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(si)
		if arr[Mesh.ARRAY_COLOR] == null or arr[Mesh.ARRAY_TEX_UV] == null or arr[Mesh.ARRAY_TEX_UV2] == null:
			continue
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for p in v:
			verts.append(xf * p)
		colors.append_array(arr[Mesh.ARRAY_COLOR] as PackedColorArray)
		uvs.append_array(arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)
		uv2s.append_array(arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)


func arrays() -> Array:
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_TEX_UV2] = uv2s
	return out


## Adds this buffer to `mesh` as a new surface with `mat`. Returns false if empty.
func add_to(mesh: ArrayMesh, mat: Material) -> bool:
	if verts.is_empty():
		return false
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return true


func to_mesh(mat: Material = null) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not verts.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
		if mat != null:
			mesh.surface_set_material(0, mat)
	return mesh


## MeshInstance3D holding this buffer (shadows off). Null if the buffer is empty.
func to_node(node_name: String, mat: Material) -> MeshInstance3D:
	if verts.is_empty():
		return null
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = to_mesh(mat)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
