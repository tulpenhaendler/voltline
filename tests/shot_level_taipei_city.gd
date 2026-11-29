extends Node3D
## Windowed screenshots of Neo Taipei's city piece (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir xvfb-run -a -s "-screen 0 1280x720x24" $GODOT --path . --audio-driver Dummy \
##       --rendering-driver opengl3 --resolution 1280x720 res://tests/shot_level_taipei_city.tscn
## Builds the level (with whatever other pieces are in the project) and saves
## city_<nn>_<name>.png:
##   chase_<s>          the chase camera's view (5.8 m behind and 2.45 m above a point on
##                      the road, looking 9 m ahead) every 20 m along the boulevard, from
##                      the end of the hairpin to the Dragon Gate's bend
##   grid_*             what the player sees on the grid: north, and 35 degrees to either
##                      side; grid_south looks back
##   close_*            shop fronts and an arcade, a stack of signs, a row of scooters,
##                      the viaduct, the train
##   back_*             the backdrop from the temple straight (south), Market Street
##                      (north) and the Dragon Run (west to the backs of the east row,
##                      north, and the chase camera's view)
##   far_*              the far city from the Sky Bridge's deck, in four directions
##   above_*            the whole city from 500 m up, and the boulevard from above
## SHOT_ONLY=name,name limits the run to shots whose name contains one of the words.
## SHOT_TRAIN=<seconds> puts the train that far into its cycle (default: over the road).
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
	print("neo taipei built in %d ms: %s" % [Time.get_ticks_msec() - t0, str(_level.stats())])
	var city := _level.scenery.get_node_or_null("City")
	if city == null:
		print("shot_level_taipei_city: the level has no City")
		get_tree().quit(1)
		return
	print("city: ", TaipeiCity.counts(city))
	# the train: stopped where the shots want it
	var train := city.get_node_or_null("Boulevard/Train") as CityTrain
	if train != null:
		train.set_process(false)
		var at := OS.get_environment("SHOT_TRAIN")
		train.clock = float(at) if not at.is_empty() else CityTrain.DWELL_HOME + CityTrain.RUN * 0.52
		train.place()
	_cam = Camera3D.new()
	_cam.near = 0.15
	_cam.far = 6000.0
	add_child(_cam)
	_cam.make_current()
	await _run(train)
	get_tree().quit()


func _run(train: CityTrain) -> void:
	var f: Dictionary = _level.features
	var length := _track.length

	# --- the boulevard as it is driven ---
	var s := float(f["hair_out"]) + 13.0
	while s < length + float(f["gate_in"]) + 1.0:
		_chase(s)
		await _shoot("chase_%04d" % roundi(fposmod(s, length)))
		s += 20.0

	# --- the grid ---
	var grid := length - 20.0
	for view: Array in [["grid_north", 0.0], ["grid_left35", 35.0], ["grid_right35", -35.0], ["grid_south", 180.0]]:
		var eye := _track.to_world(grid, 0.0, 2.45)
		var fwd := _track.fwd_at(grid).rotated(Vector3.UP, deg_to_rad(float(view[1])))
		_look(eye, eye + fwd * 20.0 + Vector3(0, -0.6, 0), Vector3.UP, 72.0)
		await _shoot(view[0])

	# --- close-ups (world positions on the boulevard: x east, z south, the line at z = 0) ---
	_look(Vector3(-11.5, 2.2, -31.0), Vector3(-21.0, 2.6, -40.0), Vector3.UP, 60.0)
	await _shoot("close_shop_west")
	_look(Vector3(11.5, 2.0, 46.0), Vector3(21.0, 2.4, 36.0), Vector3.UP, 60.0)
	await _shoot("close_shop_east")
	_look(Vector3(-17.2, 1.7, 52.0), Vector3(-20.5, 2.2, 30.0), Vector3.UP, 66.0)
	await _shoot("close_arcade")
	_look(Vector3(-9.0, 4.0, 30.0), Vector3(-19.0, 11.5, 2.0), Vector3.UP, 60.0)
	await _shoot("close_signs")
	_look(Vector3(-12.6, 1.2, -28.0), Vector3(-16.5, 0.7, -36.0), Vector3.UP, 50.0)
	await _shoot("close_scooters")
	_look(Vector3(3.0, 3.0, -58.0), Vector3(-4.0, 13.0, -100.0), Vector3.UP, 66.0)
	await _shoot("close_viaduct")
	if train != null:
		_look(Vector3(train.position.x + 16.0, 17.0, -70.0), Vector3(train.position.x - 4.0, 15.0, -100.0), Vector3.UP, 56.0)
		await _shoot("close_train")

	# --- the backdrops: from the temple straight, Market Street and the Dragon Run ---
	var temple := _track.to_world(300.0, 0.0, 2.45)
	_look(temple, temple + Vector3(0, 6.0, 30.0), Vector3.UP, 72.0)
	await _shoot("back_temple_south")
	var market := _track.to_world(1550.0, 0.0, 2.45)
	_look(market, market + Vector3(0, 6.0, -30.0), Vector3.UP, 72.0)
	await _shoot("back_market_north")
	var run := 2260.0
	for view: Array in [["back_run_west", -90.0], ["back_run_north", 180.0]]:
		var eye := _track.to_world(run, 0.0, 2.45)
		_look(eye, eye + _track.fwd_at(run).rotated(Vector3.UP, deg_to_rad(float(view[1]))) * 20.0 + Vector3(0, 3.0, 0), Vector3.UP, 72.0)
		await _shoot(view[0])
	_chase(2230.0)
	await _shoot("back_run_chase")

	# --- the far city from the Sky Bridge's deck (east and west are the towers' gates:
	# the diagonals look past them) ---
	var deck := _track.to_world(920.0, 0.0, 2.45)
	for view: Array in [["far_deck_north", Vector3(0, -0.12, -1)], ["far_deck_south", Vector3(0, -0.12, 1)],
			["far_deck_northeast", Vector3(0.75, -0.12, -1)], ["far_deck_southwest", Vector3(-0.75, -0.12, 1)]]:
		_look(deck, deck + (view[1] as Vector3) * 30.0, Vector3.UP, 72.0)
		await _shoot(view[0])

	# --- from above ---
	_look(Vector3(380.0, 500.0, 420.0), Vector3(380.0, 0.0, -60.0), Vector3.UP, 62.0)
	await _shoot("above_500")
	_look(Vector3(-10.0, 170.0, -20.0), Vector3(-9.9, 0.0, -25.0), Vector3(0, 0, -1), 62.0)
	await _shoot("above_boulevard")


# the chase camera's still view of the point s of the road
func _chase(s: float) -> void:
	var eye := _track.to_world(s - 5.8, 0.0, 2.45)
	var target := _track.to_world(s + 9.0, 0.0, 1.1)
	_look(eye, target, _track.up_at(s), 72.0)


func _look(eye: Vector3, target: Vector3, up_vec: Vector3, fov: float) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up_vec), eye)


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
	img.save_png(_dir.path_join("city_%02d_%s.png" % [_index, shot_name]))
