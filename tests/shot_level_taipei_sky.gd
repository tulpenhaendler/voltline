extends Node3D
## Windowed screenshots of Neo Taipei's sky on its own (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_level_taipei_sky.tscn
## Saves sky_<nn>_<name>.png: the four compass views from chase-camera height, the moon,
## the city centre and the two landmarks, the ground from the height of the Sky Bridge,
## the views from inside a loop (upside down, rolled, straight up) and a pair of views
## 2 degrees apart (compare them to judge shimmer). For scale there is the demo track
## and a few dark boxes 30 to 80 m high. SHOT_ONLY=name,name limits the run to shots
## whose name contains one of the given words; --resolution 1920x1080 gives the
## handheld's picture. SHOT_GLOW=0 switches the environment's glow off: the
## Compatibility renderer (--rendering-driver opengl3) takes about 0.002 of linear
## light off the whole picture while glow is on, so its darkest tones come out darker
## than Forward+ draws them; without glow they are right. Quits by itself.

const EYE := Vector3(0.0, 2.5, 30.0)
const EYE_SIDE := Vector3(-60.0, 2.5, 30.0)       # beside the road, clear of the loop

var _dir: String
var _only: PackedStringArray
var _cam: Camera3D
var _index: int = 0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_only = only.split(",")
	var env := TaipeiSky.environment()
	if OS.get_environment("SHOT_GLOW") == "0":
		env.environment.glow_enabled = false
	add_child(env)
	add_child(TrackDebug.ribbon(DemoTrack.build()))
	# a foreground for the horizon: [x, z, width, depth, height]
	var boxes: Array = [
		[-70.0, -150.0, 36.0, 30.0, 46.0], [-150.0, -260.0, 44.0, 40.0, 78.0], [175.0, -200.0, 30.0, 34.0, 62.0],
		[210.0, -60.0, 40.0, 30.0, 54.0], [260.0, 70.0, 34.0, 44.0, 80.0], [150.0, 190.0, 38.0, 30.0, 40.0],
		[-40.0, 230.0, 46.0, 34.0, 66.0], [-190.0, 120.0, 30.0, 36.0, 32.0], [-240.0, -40.0, 42.0, 32.0, 72.0],
	]
	var mat := Wire.material(Color(0.3, 0.36, 0.7), 0.5, Color(0.035, 0.04, 0.085), 1.4)
	for b: Array in boxes:
		var node := Wire.instance(Wire.box(Vector3(b[2], b[4], b[3])), mat)
		node.position = Vector3(b[0], TaipeiSky.GROUND_Y + float(b[4]) * 0.5, b[1])
		add_child(node)
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _run() -> void:
	# the four compass views from chase-camera height, a touch below level
	_look(EYE, Vector3(0.0, -0.04, -1.0), Vector3.UP, 72.0)
	await _shoot("north")
	_look(EYE, Vector3(1.0, -0.04, 0.0), Vector3.UP, 72.0)
	await _shoot("east")
	_look(EYE, Vector3(0.0, -0.04, 1.0), Vector3.UP, 72.0)
	await _shoot("south")
	_look(EYE, Vector3(-1.0, -0.04, 0.0), Vector3.UP, 72.0)
	await _shoot("west")
	# the moon, as the chase camera would frame it and close up
	_look(EYE, TaipeiSky.MOON_DIR * Vector3(1.0, 0.55, 1.0), Vector3.UP, 72.0)
	await _shoot("moon")
	_look(EYE, TaipeiSky.MOON_DIR, Vector3.UP, 22.0)
	await _shoot("moon_close")
	# the city centre with the tiered tower, and the two landmarks close up
	_look(EYE_SIDE, Vector3(0.1, 0.04, -1.0), Vector3.UP, 72.0)
	await _shoot("city_centre")
	_look(EYE_SIDE, Vector3(0.4, 0.1, -1.0), Vector3.UP, 26.0)
	await _shoot("tower_close")
	_look(EYE, Vector3(-1.0, 0.07, 0.3), Vector3.UP, 26.0)
	await _shoot("mast_close")
	# from the height of the Sky Bridge, looking down 30 degrees
	var high := Vector3(40.0, 85.0, 60.0)
	_look(high, Vector3(-0.35, 0.0, -1.0).normalized() * cos(deg_to_rad(30.0)) + Vector3.DOWN * sin(deg_to_rad(30.0)), Vector3.UP, 72.0)
	await _shoot("high_down")
	_look(high, Vector3(0.7, -0.12, 0.7), Vector3.UP, 72.0)
	await _shoot("high_level")
	_look(high, Vector3(0.02, -1.0, -0.05), Vector3(0.0, 0.0, -1.0), 72.0)
	await _shoot("high_straight_down")
	# inside a loop: 20 m up, upside down, then rolled on its side, then nose up
	_look(Vector3(0.0, 20.0, -40.0), Vector3(0.0, 0.1, -1.0), Vector3.DOWN, 72.0)
	await _shoot("upside_down")
	_look(Vector3(0.0, 20.0, -40.0), Vector3(0.8, 0.0, 0.6), Vector3(0.6, -0.5, -0.6), 72.0)
	await _shoot("rolled")
	_look(Vector3(0.0, 20.0, -40.0), Vector3(0.03, 1.0, -0.05), Vector3(0.0, 0.0, 1.0), 72.0)
	await _shoot("straight_up")
	# a slow pan: two views 2 degrees apart
	for i in 2:
		var yaw := deg_to_rad(-12.0 + 2.0 * i)
		_look(EYE, Vector3(sin(yaw), 0.02, -cos(yaw)), Vector3.UP, 72.0)
		await _shoot("pan_%d" % i)
	get_tree().quit()


func _look(eye: Vector3, toward: Vector3, up_vec: Vector3, fov: float) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis.looking_at(toward, up_vec), eye)


func _shoot(shot_name: String) -> void:
	_index += 1
	if not _only.is_empty():
		var wanted := false
		for w in _only:
			if shot_name.contains(w):
				wanted = true
		if not wanted:
			return
	for _i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("sky_%02d_%s.png" % [_index, shot_name]))
