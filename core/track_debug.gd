class_name TrackDebug
extends RefCounted
## Plain wire ribbon of a TrackPath, so a track can be seen before the real mesher
## exists: cyan road with a dashed centre line and a cross line every grid_step
## samples, magenta see-through rails where the wall bytes say rail, gaps left open.

const ROAD_COLOR := Color("#18e0ff")
const RAIL_COLOR := Color("#ff2bd6")
const RAIL_HEIGHT := 1.2


## Returns a MeshInstance3D (not yet in the tree) in track/world space.
static func ribbon(track: TrackPath, grid_step: int = 4) -> MeshInstance3D:
	grid_step = maxi(grid_step, 1)
	var n := track.count
	var intervals := n if track.closed else n - 1
	var road_v := PackedVector3Array()
	var road_f := PackedByteArray()
	var rail_v := PackedVector3Array()
	var rail_f := PackedByteArray()
	for i in intervals:
		var j := (i + 1) % n
		var c0 := track.pos[i]
		var c1 := track.pos[j]
		var l0 := c0 - track.right[i] * track.half_width[i]
		var r0 := c0 + track.right[i] * track.half_width[i]
		var l1 := c1 - track.right[j] * track.half_width[j]
		var r1 := c1 + track.right[j] * track.half_width[j]
		var prev := i - 1
		if prev < 0:
			prev = n - 1 if track.closed else 0
		if track.surface[i] != 0:
			var lip_start := track.surface[prev] == 0 or (not track.closed and i == 0)
			var lip_end := (track.surface[j] == 0 and (track.closed or j < intervals)) \
					or (not track.closed and i == intervals - 1)
			var cross0 := 0
			if lip_start:
				cross0 = Wire.EDGE_AB
			elif i % grid_step == 0:
				cross0 = Wire.EDGE_AB | Wire.DETAIL_AB
			# every cross line is drawn by the quads on both sides of it, so it survives
			# when one of them is hidden or tapers into a thin triangle corner
			var cross1 := 0
			if lip_end:
				cross1 = Wire.EDGE_BC
			elif j % grid_step == 0:
				cross1 = Wire.EDGE_BC | Wire.DETAIL_BC
			@warning_ignore("integer_division")
			var dash := Wire.EDGE_BC if (i / grid_step) % 2 == 0 else 0
			@warning_ignore("integer_division")
			var dash_ca := Wire.EDGE_CA if (i / grid_step) % 2 == 0 else 0
			# left half: (l0, c0, c1) + (l0, c1, l1)
			_tri(road_v, road_f, l0, c0, c1, cross0 | dash)
			_tri(road_v, road_f, l0, c1, l1, cross1 | Wire.EDGE_CA)
			# right half: (c0, r0, r1) + (c0, r1, c1)
			_tri(road_v, road_f, c0, r0, r1, cross0 | Wire.EDGE_BC)
			_tri(road_v, road_f, c0, r1, c1, cross1 | dash_ca)
		for side: int in [-1, 1]:
			var flags_arr := track.wall_l if side < 0 else track.wall_r
			if flags_arr[i] != TrackPath.WALL_RAIL:
				continue
			var e0 := l0 if side < 0 else r0
			var e1 := l1 if side < 0 else r1
			var t0 := e0 + track.up[i] * RAIL_HEIGHT
			var t1 := e1 + track.up[j] * RAIL_HEIGHT
			var starts := flags_arr[prev] != TrackPath.WALL_RAIL or (not track.closed and i == 0)
			var ends := flags_arr[j] != TrackPath.WALL_RAIL or (not track.closed and i == intervals - 1)
			var post0 := Wire.EDGE_CA if (starts or i % grid_step == 0) else 0
			var post1 := Wire.EDGE_BC if (ends or j % grid_step == 0) else 0
			_tri(rail_v, rail_f, e0, e1, t1, post1)
			_tri(rail_v, rail_f, e0, t1, t0, Wire.EDGE_BC | post0)
	var mesh := ArrayMesh.new()
	if road_v.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Wire.arrays_from_tris(road_v, road_f))
		mesh.surface_set_material(mesh.get_surface_count() - 1, Wire.material(ROAD_COLOR, 2.6))
	if rail_v.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Wire.arrays_from_tris(rail_v, rail_f))
		var rail_mat := Wire.material(RAIL_COLOR, 2.6, Color.BLACK, 1.6, true)
		rail_mat.set_shader_parameter("back_dim", 1.0)      # rails look the same from both sides
		mesh.surface_set_material(mesh.get_surface_count() - 1, rail_mat)
	var node := MeshInstance3D.new()
	node.name = "TrackRibbon"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func _tri(verts: PackedVector3Array, flags: PackedByteArray, a: Vector3, b: Vector3, c: Vector3, fl: int) -> void:
	verts.append(a)
	verts.append(b)
	verts.append(c)
	flags.append(fl)
