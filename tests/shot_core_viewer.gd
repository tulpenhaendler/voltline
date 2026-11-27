extends Node3D
## Windowed screenshot run for the foundation (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_core_viewer.tscn
## Saves core_<name>.png for: overview, overview_top, loop, loop_outside, corkscrew,
## corkscrew_outside, wrap, wrap_outside, inverted, gap, gap_outside, norail, climb,
## primitives (front row hidden-line, back row see-through). Quits by itself.

var _dir: String
var _track: TrackPath
var _cam: Camera3D
var _ribbon: MeshInstance3D
var _prims: Node3D


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_track = DemoTrack.build()
	add_child(Wire.basic_environment())
	_ribbon = TrackDebug.ribbon(_track)
	add_child(_ribbon)
	_prims = _build_primitives()
	_prims.position = Vector3(0, 1000, 0)
	_prims.visible = false
	add_child(_prims)
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 3000.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _run() -> void:
	var m := _track.marks
	var loop_len := TAU * DemoTrack.LOOP_RADIUS

	# whole circuit (grid lines kept visible at this distance)
	var road_mat := _ribbon.mesh.surface_get_material(0) as ShaderMaterial
	road_mat.set_shader_parameter("detail_fade_start", 900.0)
	road_mat.set_shader_parameter("detail_fade_end", 1200.0)
	_cam.fov = 50.0
	_look(Vector3(235, 120, 40), Vector3(-2, -14, -92), Vector3.UP)
	await _shoot("overview")
	_look(Vector3(-4, 330, -90), Vector3(-4, 0, -91), Vector3(1, 0, 0))
	await _shoot("overview_top")
	road_mat.set_shader_parameter("detail_fade_start", 70.0)
	road_mat.set_shader_parameter("detail_fade_end", 160.0)

	_cam.fov = 78.0
	# loop: on the way up, and from outside
	_chase(float(m["loop"]) + loop_len * 0.12, 7.0, 3.0, 14.0)
	await _shoot("loop")
	_cam.fov = 60.0
	_look(Vector3(-52, 26, -18), Vector3(11, 17, -62), Vector3.UP)
	await _shoot("loop_outside")

	_cam.fov = 78.0
	_chase(float(m["corkscrew"]) + 26.0, 7.0, 3.0, 14.0)
	await _shoot("corkscrew")
	_cam.fov = 60.0
	var cork_mid := _track.pos_at(float(m["corkscrew"]) + 48.0)
	_look(cork_mid + Vector3(46, 16, 52), cork_mid, Vector3.UP)
	await _shoot("corkscrew_outside")

	_cam.fov = 78.0
	_chase(float(m["wrap"]) + 22.0, 7.0, 3.4, 14.0)
	await _shoot("wrap")
	_cam.fov = 60.0
	var wrap_mid := _track.pos_at(float(m["wrap"]) + 31.0) - Vector3(0, 0, -18)
	_look(wrap_mid + Vector3(70, 6, 26), wrap_mid + Vector3(0, 0, 14), Vector3.UP)
	await _shoot("wrap_outside")

	_cam.fov = 78.0
	_chase(float(m["inverted"]) + 6.0, 9.0, 4.5, 14.0)
	await _shoot("inverted")

	_chase(float(m["gap"]) - 5.0, 9.0, 5.0, 16.0)
	await _shoot("gap")
	_cam.fov = 60.0
	var gap_mid := _track.pos_at(float(m["gap"]) + 6.0)
	_look(gap_mid + Vector3(34, 9, 12), gap_mid, Vector3.UP)
	await _shoot("gap_outside")

	_cam.fov = 78.0
	_chase(float(m["norail"]) + 4.0, 7.0, 3.0, 14.0)
	await _shoot("norail")
	_chase(float(m["climb"]) + 40.0, 7.0, 3.0, 14.0)
	await _shoot("climb")

	# primitives: front row hidden-line, back row see-through
	_ribbon.visible = false
	_prims.visible = true
	_cam.fov = 40.0
	_look(Vector3(0, 1007.5, 26), Vector3(0, 1001.6, 0), Vector3.UP)
	await _shoot("primitives")
	get_tree().quit()


func _chase(s: float, back: float, height: float, ahead: float) -> void:
	var eye := _track.to_world(s - back, 0.0, height)
	var target := _track.to_world(s + ahead, 0.0, 1.0)
	_look(eye, target, _track.up_at(s))


func _look(eye: Vector3, target: Vector3, up_vec: Vector3) -> void:
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up_vec), eye)


func _shoot(shot_name: String) -> void:
	for _i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("core_%s.png" % shot_name))


func _build_primitives() -> Node3D:
	var root := Node3D.new()
	var zig := PackedVector3Array()
	for i in 9:
		zig.append(Vector3(-1.2 + 0.3 * i, 0.9 if i % 2 == 0 else -0.9, 0.3 * sin(i * 1.7)))
	var chevron := PackedVector2Array([Vector2(-1.2, -0.9), Vector2(0, -0.2), Vector2(1.2, -0.9),
			Vector2(1.2, 0.1), Vector2(0, 0.9), Vector2(-1.2, 0.1)])
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.7
	capsule.height = 2.6
	capsule.radial_segments = 10
	capsule.rings = 3
	var items: Array = [
		[Wire.box(Vector3(2.0, 2.0, 2.0)), Color("#18e0ff")],
		[Wire.cylinder(1.0, 2.4, 12), Color("#5dff6a")],
		[Wire.cone(1.1, 2.4, 10), Color("#ffb428")],
		[Wire.sphere(1.3, 6, 12), Color("#ff2bd6")],
		[Wire.torus(1.1, 0.42, 16, 6), Color("#b98cff")],
		[Wire.prism(chevron, 1.0), Color("#c8ff2b")],
		[Wire.from_mesh(capsule, 12.0), Color("#ff4d6d")],
		[Wire.merged([[Wire.box(Vector3(1.6, 0.5, 2.4)), Transform3D.IDENTITY],
				[Wire.cylinder(0.45, 0.4, 8), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0.95, -0.2, 0.8))],
				[Wire.cylinder(0.45, 0.4, 8), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(-0.95, -0.2, 0.8))],
				[Wire.cylinder(0.45, 0.4, 8), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0.95, -0.2, -0.8))],
				[Wire.cylinder(0.45, 0.4, 8), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(-0.95, -0.2, -0.8))]]),
			Color("#7df9ff")],
		[Wire.polyline(zig), Color("#f2f6ff")],
	]
	var spacing := 3.6
	var x0 := -spacing * (items.size() - 1) * 0.5
	for i in items.size():
		var mesh: Mesh = items[i][0]
		var col: Color = items[i][1]
		for row in 2:
			var node := Wire.instance(mesh, Wire.material(col, 3.0, Color(0.02, 0.004, 0.05), 1.6, row == 1))
			node.position = Vector3(x0 + spacing * i, 1.4 + 3.6 * row, -5.0 * row)
			node.rotation = Vector3(0.35, 0.6 + 0.2 * i, 0.1)
			root.add_child(node)
	var floor_mesh := Wire.instance(Wire.grid(40.0, 16.0, 20, 8), Wire.material(Color("#18e0ff"), 1.2))
	floor_mesh.position = Vector3(0, -0.4, -2.0)
	root.add_child(floor_mesh)
	return root
