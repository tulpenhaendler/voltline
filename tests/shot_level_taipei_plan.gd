extends Node3D
## Windowed plan views of the Neo Taipei layout (never run by tools/test.sh): both laps
## as plain TrackDebug ribbons, with a marker on every battery and a bar on every pad.
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       res://tests/shot_level_taipei_plan.tscn
## Saves taipei_plan_<name>.png for: top (the whole lap from above, north up), side
## (from the south), fork_top, split_top, merge_top (the fork from above), skyway (the
## roofs and the gap), market (the chicanes), sky_bridge, garden, loop, hairpin.
## Quits by itself.

const CELL_COLOR := Color("#5dff6a")
const POWER_COLOR := Color("#ffb428")
const PAD_COLOR := Color("#c8ff2b")

var _dir: String
var _cam: Camera3D
var _main: TrackPath
var _alt: TrackPath


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_main = TaipeiLayout.track()
	_alt = TaipeiLayout.alt_track()
	add_child(Wire.basic_environment())
	# the shared road is drawn twice (once per lap): the two ribbons coincide there
	for t: TrackPath in [_main, _alt]:
		var ribbon := TrackDebug.ribbon(t)
		var road_mat := ribbon.mesh.surface_get_material(0) as ShaderMaterial
		road_mat.set_shader_parameter("detail_fade_start", 2000.0)
		road_mat.set_shader_parameter("detail_fade_end", 3000.0)
		add_child(ribbon)
	_add_placements()
	_cam = Camera3D.new()
	_cam.near = 0.5
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _add_placements() -> void:
	var pl := TaipeiLayout.placements(_main)
	var cell_mat := Wire.material(CELL_COLOR, 3.0)
	var power_mat := Wire.material(POWER_COLOR, 3.0)
	var pad_mat := Wire.material(PAD_COLOR, 3.0)
	for b: Dictionary in pl["batteries"]:
		var t := _alt if b.has("fork") else _main
		var is_power := int(b["kind"]) == TaipeiLayout.KIND_POWER
		var node := Wire.instance(Wire.sphere(1.3 if is_power else 0.8, 4, 8), power_mat if is_power else cell_mat)
		add_child(node)
		node.global_position = t.to_world(b["s"], b["x"], b["h"])
	for p: Dictionary in pl["boost_pads"]:
		var t := _alt if p.has("fork") else _main
		var s0: float = p["s0"]
		var s1: float = p["s1"]
		var node := Wire.instance(Wire.box(Vector3(float(p["half_width"]) * 2.0, 0.3, s1 - s0)), pad_mat)
		add_child(node)
		var frame := t.frame_at((s0 + s1) * 0.5)
		frame.origin = t.to_world((s0 + s1) * 0.5, p["x"], 0.2)
		node.global_transform = frame


func _run() -> void:
	var f: Dictionary = TaipeiLayout.features()
	var af: Dictionary = TaipeiLayout.alt_features()
	var north := Vector3(0.0, 0.0, -1.0)
	# whole lap from above (north up, east right) and from the south
	_ortho(Vector3(420.0, 900.0, -40.0), Vector3(420.0, 0.0, -40.0), north, 520.0)
	await _shoot("top")
	_ortho(Vector3(420.0, 60.0, 1500.0), Vector3(420.0, 60.0, 0.0), Vector3.UP, 500.0)
	await _shoot("side")
	# the fork from above: all of it, then the split and the merge
	var split := _main.pos_at(f["fork_split"])
	var merge := _main.pos_at(f["fork_merge"])
	var mid := (split + merge) * 0.5
	_ortho(mid + Vector3(0.0, 600.0, 0.0), mid, north, 220.0)
	await _shoot("fork_top")
	_ortho(split + Vector3(-25.0, 300.0, 0.0), split + Vector3(-25.0, 0.0, 0.0), north, 60.0)
	await _shoot("split_top")
	_ortho(merge + Vector3(25.0, 300.0, 0.0), merge + Vector3(25.0, 0.0, 0.0), north, 60.0)
	await _shoot("merge_top")
	# the skyway: ramp, roofs, gap, open roof, seen from the south-east and above
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.fov = 55.0
	var gap := _alt.pos_at(af["gap"])
	_look(gap + Vector3(120.0, 55.0, 95.0), gap + Vector3(-25.0, 0.0, 12.0), Vector3.UP)
	await _shoot("skyway")
	_look(gap + Vector3(22.0, 9.0, 34.0), gap + Vector3(-9.0, -1.0, 0.0), Vector3.UP)
	await _shoot("gap")
	var chicane := _main.pos_at((float(f["chicane_in"]) + float(f["chicane_out"])) * 0.5)
	_look(chicane + Vector3(125.0, 60.0, 70.0), chicane + Vector3(0.0, 0.0, -8.0), Vector3.UP)
	await _shoot("market")
	# the set pieces
	var deck := _main.pos_at((float(f["deck_in"]) + float(f["deck_out"])) * 0.5)
	_look(Vector3(deck.x - 40.0, 60.0, deck.z + 210.0), Vector3(deck.x, 40.0, deck.z), Vector3.UP)
	await _shoot("sky_bridge")
	var garden := _main.pos_at(f["garden_3"])
	_look(garden + Vector3(-60.0, 110.0, 150.0), garden + Vector3(30.0, 0.0, 10.0), Vector3.UP)
	await _shoot("garden")
	var loop := _main.pos_at((float(f["loop_in"]) + float(f["loop_out"])) * 0.5)
	_look(Vector3(loop.x + 110.0, 40.0, loop.z + 120.0), Vector3(loop.x - 30.0, 18.0, loop.z), Vector3.UP)
	await _shoot("loop")
	var apex := _main.pos_at((float(f["hair_in"]) + float(f["hair_out"])) * 0.5)
	_look(apex + Vector3(60.0, 120.0, 90.0), apex + Vector3(0.0, 0.0, -60.0), Vector3.UP)
	await _shoot("hairpin")
	get_tree().quit()


func _ortho(eye: Vector3, target: Vector3, up_vec: Vector3, size: float) -> void:
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = size
	_look(eye, target, up_vec)


func _look(eye: Vector3, target: Vector3, up_vec: Vector3) -> void:
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up_vec), eye)


func _shoot(shot_name: String) -> void:
	for _i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("taipei_plan_%s.png" % shot_name))
