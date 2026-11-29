extends Node3D
## Windowed screenshot run for the fork (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_core_fork.tscn
## Draws DemoFork with the plain ribbon: the main lap whole (cyan), the alt lap between
## its split and its merge (lime, a hand's width lower so the main road wins where the
## two overlap), rails magenta. Small balls mark what TrackFork.link() measured, on the
## inner edge of each lap: white = split and merge (centre line), yellow = the gores,
## orange = the joins. Saves fork_<name>.png for: top, split_top, gore, join_top,
## alt_side, approach. Quits by itself.

const ALT_COLOR := Color("#c8ff2b")
const ALT_DROP := 0.03

var _dir: String
var _main: TrackPath
var _alt: TrackPath
var _fork: TrackFork
var _cam: Camera3D


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_main = DemoFork.build()
	_fork = DemoFork.fork()
	_alt = _fork.alt
	add_child(Wire.basic_environment())
	var main_ribbon := TrackDebug.ribbon(_main)
	add_child(main_ribbon)
	var alt_ribbon := TrackDebug.ribbon(_slice(_alt, _fork.split_s, _fork.merge_alt))
	(alt_ribbon.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("line_color", ALT_COLOR)
	alt_ribbon.position = Vector3(0.0, -ALT_DROP, 0.0)
	add_child(alt_ribbon)
	for rib: MeshInstance3D in [main_ribbon, alt_ribbon]:
		var road_mat := rib.mesh.surface_get_material(0) as ShaderMaterial
		road_mat.set_shader_parameter("detail_fade_start", 400.0)
		road_mat.set_shader_parameter("detail_fade_end", 600.0)
	var f := _fork
	var hw := _main.half_width_at(f.split_s)
	_ball(_main.to_world(f.split_s, 0.0, 0.4), Color("#f2f6ff"))
	_ball(_main.to_world(f.merge_main, 0.0, 0.4), Color("#f2f6ff"))
	_ball(_main.to_world(f.gore_main, hw * f.side, 0.4), Color("#ffe94a"))
	_ball(_alt.to_world(f.gore_alt, -hw * f.side, 0.4), Color("#ffe94a"))
	_ball(_main.to_world(f.join_main, hw * f.side, 0.4), Color("#ff8c2b"))
	_ball(_alt.to_world(f.join_alt, -hw * f.side, 0.4), Color("#ff8c2b"))
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 3000.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _run() -> void:
	var f := _fork
	var mid := (_main.pos_at(f.split_s) + _main.pos_at(f.merge_main)) * 0.5
	var along := (_main.pos_at(f.merge_main) - _main.pos_at(f.split_s)).normalized()
	var right := along.cross(Vector3.UP) * float(f.side)      # toward the alt branch
	# the whole fork from above: travel is up the picture, the alt branch on its right
	_cam.fov = 50.0
	_look(mid + Vector3.UP * 235.0, mid, along)
	await _shoot("top")
	# the split zone and the gore, from above
	var gore := _main.to_world(f.gore_main, _main.half_width_at(f.gore_main) * f.side, 0.0)
	var split := _main.pos_at(f.split_s)
	_look((split + gore) * 0.5 + along * 4.0 + Vector3.UP * 62.0, (split + gore) * 0.5 + along * 4.0, along)
	await _shoot("split_top")
	# the point of the V, seen from the trunk
	_cam.fov = 60.0
	_look(split - along * 6.0 + Vector3.UP * 9.0, gore + along * 10.0, Vector3.UP)
	await _shoot("gore")
	# the join and the merge, from above
	_cam.fov = 50.0
	var join := _main.to_world(f.join_main, _main.half_width_at(f.join_main) * f.side, 0.0)
	var merge := _main.pos_at(f.merge_main)
	_look((join + merge) * 0.5 - along * 4.0 + Vector3.UP * 62.0, (join + merge) * 0.5 - along * 4.0, along)
	await _shoot("join_top")
	# the alt branch from its outer side: the climb, the crest with the gap, the descent
	_cam.fov = 40.0
	var gap: Dictionary = _alt.gaps()[0]
	var crest := _alt.pos_at((float(gap["s0"]) + float(gap["s1"])) * 0.5)
	_look(crest + right * 95.0 + Vector3.UP * 14.0, crest - Vector3.UP * 3.0, Vector3.UP)
	await _shoot("alt_side")
	# a driver's view coming up to the split
	_cam.fov = 78.0
	_look(_main.to_world(f.split_s - 34.0, 0.0, 5.0), _main.to_world(f.split_s + 6.0, 0.0, 1.0), Vector3.UP)
	await _shoot("approach")
	get_tree().quit()


# The samples of a lap from s0 to s1 as an open strip (for the ribbon only).
func _slice(t: TrackPath, s0: float, s1: float) -> TrackPath:
	var i0 := int(floor(s0 / t.ds))
	var i1 := int(ceil(s1 / t.ds)) + 1
	var o := TrackPath.new()
	o.closed = false
	o.ds = t.ds
	o.count = i1 - i0
	o.length = (o.count - 1) * t.ds
	o.pos = t.pos.slice(i0, i1)
	o.fwd = t.fwd.slice(i0, i1)
	o.up = t.up.slice(i0, i1)
	o.right = t.right.slice(i0, i1)
	o.half_width = t.half_width.slice(i0, i1)
	o.surface = t.surface.slice(i0, i1)
	o.wall_l = t.wall_l.slice(i0, i1)
	o.wall_r = t.wall_r.slice(i0, i1)
	o.curv_yaw = t.curv_yaw.slice(i0, i1)
	o.curv_pitch = t.curv_pitch.slice(i0, i1)
	o.curv_twist = t.curv_twist.slice(i0, i1)
	o.finalize()
	return o


func _ball(at: Vector3, color: Color) -> void:
	var node := Wire.instance(Wire.sphere(0.45, 4, 8), Wire.material(color, 3.0))
	node.position = at
	add_child(node)


func _look(eye: Vector3, target: Vector3, up_vec: Vector3) -> void:
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up_vec), eye)


func _shoot(shot_name: String) -> void:
	for _i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("fork_%s.png" % shot_name))
