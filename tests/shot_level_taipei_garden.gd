extends Node3D
## Windowed screenshot run for the Jade Garden of Neo Taipei (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir xvfb-run -a -s "-screen 0 1280x720x24" $GODOT --path . --audio-driver Dummy \
##       --rendering-driver opengl3 --resolution 1280x720 res://tests/shot_level_taipei_garden.tscn
## Builds the level and saves garden_<nn>_<name>.png:
##   chase_<s>     the chase camera's view (5.8 m behind and 2.45 m above a point of the
##                 road, looking 9 m ahead, up = the road's up) every 25 m from s 430 to 755
##   gate_60, gate_15          the moon gate from 60 m and from 15 m before it
##   bridge_start, bridge_side, bridge_above, bridge_koi    the Koi Bridge
##   pavilion, teahouse, slope_side, slope_above, gate_side, gate_back
##   above         the whole garden from 150 m up
##   far           the garden from 300 m away
## SHOT_ONLY=name,name limits the run to shots whose name contains one of the words.
## Quits by itself.

var _dir: String
var _only: PackedStringArray
var _level: Level
var _track: TrackPath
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
	var t0 := Time.get_ticks_msec()
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	add_child(_level)
	_level.build()
	_track = _level.track
	print("neo_taipei built in %d ms: %s" % [Time.get_ticks_msec() - t0, str(_level.stats())])
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _run() -> void:
	var f := _level.features
	var s := 430.0
	while s <= 755.0:
		_chase(s)
		await _shoot("chase_%d" % int(s))
		s += 25.0
	var gate := float(f["moon_gate"])
	_chase(gate - 60.0 + 5.8)
	await _shoot("gate_60")
	_chase(gate - 15.0 + 5.8)
	await _shoot("gate_15")
	var b_in := float(f["bridge_in"])
	var b_out := float(f["bridge_out"])
	var mid := (b_in + b_out) * 0.5
	_chase(b_in + 2.0)
	await _shoot("bridge_start")
	# from the south shore, a metre over the water
	_look(_track.to_world(mid - 20.0, 33.0, 1.3), _track.to_world(mid + 6.0, 0.0, 0.2), 62.0)
	await _shoot("bridge_side")
	_look(_track.to_world(b_in - 22.0, 9.0, 34.0), _track.to_world(mid, -6.0, 0.0), 62.0)
	await _shoot("bridge_above")
	# what a driver sees of the water: from the deck's edge, looking down along it
	_look(_track.to_world(b_in + 14.0, 3.0, 3.2), _track.to_world(b_in + 34.0, 17.0, -0.7), 64.0)
	await _shoot("bridge_koi")
	_look(_track.to_world(mid - 4.0, -6.5, 3.0), _track.to_world(mid + 18.0, -29.0, 4.0), 58.0)
	await _shoot("pavilion")
	_look(_track.to_world(b_out - 2.0, 2.0, 3.0), _track.to_world(b_out + 39.0, 27.0, 2.6), 58.0)
	await _shoot("teahouse")
	# the slope: from the south over the terraces, and from above
	var g2 := float(f["garden_2"])
	_look(_track.to_world(g2 - 20.0, 52.0, 9.0), _track.to_world(g2 + 22.0, 0.0, -1.0), 62.0)
	await _shoot("slope_side")
	_look(_track.to_world(g2 + 30.0, 30.0, 95.0), _track.to_world(g2 + 28.0, 0.0, 0.0), 60.0)
	await _shoot("slope_above")
	_look(_track.to_world(gate - 34.0, 30.0, 9.0), _track.to_world(gate, -2.0, 7.0), 62.0)
	await _shoot("gate_side")
	_look(_track.to_world(gate + 40.0, -5.0, 3.0), _track.to_world(gate, 0.0, 6.0), 66.0)
	await _shoot("gate_back")
	# the whole garden from 150 m up, and from 300 m away
	var centre := _track.pos_at(gate)
	_look(centre + Vector3(-20.0, 150.0, 120.0), centre + Vector3(0.0, 0.0, -8.0), 66.0)
	await _shoot("above")
	_look(centre + Vector3(60.0, 70.0, 300.0), centre + Vector3(0.0, 0.0, -20.0), 50.0)
	await _shoot("far")
	get_tree().quit()


# the chase camera for a kart at s
func _chase(s: float) -> void:
	var eye := _track.to_world(s - 5.8, 0.0, 2.45)
	var target := _track.to_world(s + 9.0, 0.0, 1.0)
	_cam.fov = 74.0
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, _track.up_at(s)), eye)


func _look(eye: Vector3, target: Vector3, fov: float) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)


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
	img.save_png(_dir.path_join("garden_%02d_%s.png" % [_index, shot_name]))
	print("saved garden_%02d_%s.png" % [_index, shot_name])
