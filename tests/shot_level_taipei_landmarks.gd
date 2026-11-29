extends Node3D
## Windowed screenshot run for the landmarks of Neo Taipei (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --rendering-driver opengl3 \
##       --resolution 1280x720 res://tests/shot_level_taipei_landmarks.tscn
## Builds the level and saves, for each landmark (towers, river, wheel, lanterns, dragon):
##   <part>_chase_<s>_c / _l / _r.png   the chase camera's view every SHOT_STEP metres
##                                      through its stretch of road (5.8 m behind and
##                                      2.45 m above the road, up = the road's up),
##                                      straight ahead and 35 degrees to either side
##   <part>_<name>.png                  views from 150 m and 400 m at ground level, from
##                                      above, and from the places the landmark has to
##                                      read from (the boulevard, the Night Market, the
##                                      grid ...)
## SHOT_PART=towers,wheel limits the run to those landmarks, SHOT_ONLY=word,word to
## shots whose name contains one of the words, SHOT_STEP=<m> sets the spacing of the
## chase views (default 20), SHOT_SIDES=0 leaves the side views out. Quits by itself.

const CHASE_BACK := 5.8
const CHASE_UP := 2.45
const CHASE_AHEAD := 9.0
const CHASE_LOOK_UP := 1.1
const CHASE_FOV := 72.0

var _dir: String
var _only: PackedStringArray
var _parts: PackedStringArray
var _step: float = 20.0
var _sides: bool = true
var _level: Level
var _track: TrackPath
var _cam: Camera3D
var _count: int = 0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_only = only.split(",")
	var parts := OS.get_environment("SHOT_PART")
	if not parts.is_empty():
		_parts = parts.split(",")
	var step := OS.get_environment("SHOT_STEP")
	if step.is_valid_float():
		_step = maxf(step.to_float(), 2.0)
	_sides = OS.get_environment("SHOT_SIDES") != "0"
	var t0 := Time.get_ticks_msec()
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	add_child(_level)
	_level.build()
	_track = _level.track
	print("neo_taipei built in %d ms: %s" % [Time.get_ticks_msec() - t0, str(_level.stats())])
	_cam = Camera3D.new()
	_cam.near = 0.15
	_cam.far = 6000.0
	add_child(_cam)
	_cam.make_current()
	await _run()
	print("%d pictures in %s" % [_count, _dir])
	get_tree().quit()


func _run() -> void:
	var f := _level.features
	if _wanted("towers"):
		await _chase_run("towers", float(f["sky_in"]) - 30.0, float(f["river_in"]))
		var mid := (_track.pos_at(float(f["deck_in"])) + _track.pos_at(float(f["deck_out"]))) * 0.5
		var base := Vector3(mid.x, 0.0, mid.z)
		await _far("towers_150_ground", base, 215.0, 150.0, 2.5, 55.0, 70.0)
		await _far("towers_400_ground", base, 200.0, 400.0, 2.5, 60.0, 50.0)
		await _far("towers_above", base, 225.0, 230.0, 190.0, 55.0, 60.0)
		await _far("towers_side_south", base, 180.0, 170.0, 30.0, 62.0, 68.0)
		await _far("towers_from_east", base, 90.0, 210.0, 12.0, 60.0, 62.0)
		await _far("towers_gate_close", base + Vector3(-40.0, 0, 0), 250.0, 62.0, 96.0, 92.0, 62.0)
		# from the boulevard (the grid and the end of the straight), from the Koi Bridge
		# and from both branches of the Night Market
		await _from("towers_from_boulevard_grid", _track.to_world(_track.length - 40.0, 0.0, 2.5), base + Vector3(0, 60, 0), 40.0)
		await _from("towers_from_boulevard_end", _track.to_world(140.0, 0.0, 2.5), base + Vector3(0, 60, 0), 40.0)
		await _from("towers_from_koi_bridge", _track.to_world(float(f["bridge_in"]) + 20.0, 0.0, 2.5), base + Vector3(0, 55, 0), 62.0)
		await _from("towers_from_market_street", _track.to_world(float(f["chicane_in"]), 0.0, 2.5), base + Vector3(0, 55, 0), 62.0)
		var alt := TaipeiLayout.alt_track()
		var af: Dictionary = TaipeiLayout.alt_features()
		await _from("towers_from_skyway", alt.to_world(float(af["open_in"]), 0.0, 2.5), base + Vector3(0, 55, 0), 62.0)
		await _from("towers_from_market_arch", _track.to_world(float(f["market_arch"]) - 10.0, 0.0, 2.5), base + Vector3(0, 55, 0), 68.0)
	if _wanted("river"):
		await _chase_run("river", float(f["river_in"]), float(f["river_out"]) + 20.0)
		var apex := _track.pos_at((float(f["river_in"]) + float(f["river_out"])) * 0.5)
		var centre := (_track.pos_at(float(f["river_in"])) + _track.pos_at(float(f["river_out"]))) * 0.5
		var bank := Vector3(apex.x + 60.0, 0.0, apex.z)
		await _far("river_150_ground", bank, 255.0, 150.0, 3.0, 4.0, 70.0)
		await _far("river_400_ground", bank, 262.0, 400.0, 3.0, 12.0, 50.0)
		await _far("river_above", bank, 235.0, 230.0, 200.0, 0.0, 62.0)
		await _far("river_above_north", bank + Vector3(0, 0, -150.0), 200.0, 220.0, 120.0, 0.0, 62.0)
		await _far("river_plaza_above", Vector3(centre.x + 28.0, 0.0, centre.z), 250.0, 60.0, 60.0, 0.0, 66.0)
		await _far("river_plaza_ground", Vector3(centre.x + 28.0, 0.0, centre.z), 70.0, 48.0, 2.0, 5.0, 70.0)
		await _far("river_bridge", Vector3(apex.x + 80.0, 0.0, apex.z - 160.0), 215.0, 130.0, 6.0, 14.0, 66.0)
		await _far("river_boats", Vector3(apex.x + 40.0, 0.0, apex.z + 30.0), 285.0, 46.0, 7.0, 0.0, 66.0)
		# from the deck of the Sky Bridge, and looking down the face the road descends
		await _from("river_from_sky_bridge", _track.to_world(float(f["deck_out"]) - 20.0, 0.0, 3.0), bank + Vector3(0, 0, -30.0), 72.0)
		await _chase("river_from_descent", float(f["sky_down_in"]) + 6.0, 0.0)
	if _wanted("wheel"):
		await _chase_run("wheel", float(f["loop_in"]) - 40.0, float(f["cork_in"]) - 10.0)
		var top := _track.pos_at((float(f["loop_in"]) + float(f["loop_out"])) * 0.5)
		var foot := (_track.pos_at(float(f["loop_in"])) + _track.pos_at(float(f["loop_out"]))) * 0.5
		var base := Vector3(foot.x, 0.0, foot.z)
		var look := top.y * 0.5
		await _far("wheel_150_south", base, 180.0, 150.0, 2.5, look, 62.0)
		await _far("wheel_150_north", base, 0.0, 150.0, 2.5, look, 62.0)
		await _far("wheel_150_southwest", base, 225.0, 150.0, 2.5, look, 62.0)
		await _far("wheel_400_ground", base, 215.0, 400.0, 2.5, look, 40.0)
		await _far("wheel_above", base, 150.0, 130.0, 110.0, look, 64.0)
		await _far("wheel_station", base + Vector3(26.0, 0, -22.0), 110.0, 40.0, 4.0, 6.0, 70.0)
		# from the market's trunk: both branches, the merge, and the boulevard's grid
		await _from("wheel_from_market_street", _track.to_world(float(f["street_out"]) - 40.0, 0.0, 2.5), base + Vector3(0, look, 0), 62.0)
		await _from("wheel_from_fork_merge", _track.to_world(float(f["fork_merge"]), 0.0, 2.5), base + Vector3(0, look, 0), 72.0)
		var alt := TaipeiLayout.alt_track()
		var af: Dictionary = TaipeiLayout.alt_features()
		await _from("wheel_from_skyway", alt.to_world(float(af["open_out"]) - 20.0, 0.0, 2.5), base + Vector3(0, look, 0), 62.0)
		await _from("wheel_from_boulevard_grid", _track.to_world(_track.length - 40.0, 0.0, 2.5), base + Vector3(0, look, 0), 40.0)
		await _from("wheel_from_boulevard_end", _track.to_world(130.0, 0.0, 2.5), base + Vector3(0, look, 0), 40.0)
	if _wanted("lanterns"):
		await _chase_run("lanterns", float(f["cork_in"]) - 10.0, float(f["cork_out"]) + 20.0)
		var mid := (_track.pos_at(float(f["cork_in"])) + _track.pos_at(float(f["cork_out"]))) * 0.5
		var base := Vector3(mid.x, 0.0, mid.z)
		await _far("lanterns_150_south", base, 180.0, 150.0, 2.5, 22.0, 62.0)
		await _far("lanterns_150_north", base, 0.0, 150.0, 2.5, 22.0, 62.0)
		await _far("lanterns_400_ground", base, 200.0, 400.0, 2.5, 25.0, 40.0)
		await _far("lanterns_above", base, 160.0, 120.0, 120.0, 10.0, 62.0)
		await _far("lanterns_field_north", base + Vector3(0, 0, -30.0), 20.0, 42.0, 5.0, 3.0, 70.0)
		await _far("lanterns_field_south", base + Vector3(0, 0, 30.0), 160.0, 42.0, 5.0, 3.0, 70.0)
		await _far("lanterns_close", base + Vector3(10.0, 0, 0), 140.0, 30.0, 9.0, 12.0, 66.0)
	if _wanted("dragon"):
		await _chase_run("dragon", float(f["run_in"]), float(f["hair_out"]) + 14.0)
		var centre := (_track.pos_at(float(f["hair_in"])) + _track.pos_at(float(f["hair_out"]))) * 0.5
		var base := Vector3(centre.x, 0.0, centre.z)
		await _far("dragon_150_north", base, 0.0, 150.0, 2.5, 12.0, 50.0)
		await _far("dragon_400_north", base, 355.0, 400.0, 2.5, 14.0, 30.0)
		await _far("dragon_above", base, 30.0, 90.0, 60.0, 8.0, 62.0)
		await _far("dragon_close", base, 20.0, 46.0, 9.0, 12.0, 62.0)
		await _far("dragon_head", base, 40.0, 30.0, 20.0, 17.0, 62.0)
		await _far("dragon_side_east", base, 90.0, 60.0, 4.0, 11.0, 62.0)
		await _far("dragon_side_south", base, 180.0, 54.0, 6.0, 11.0, 62.0)
		await _far("dragon_grandstand", base + Vector3(0, 0, 62.0), 320.0, 46.0, 9.0, 2.0, 70.0)
		await _far("dragon_run_banners", _track.pos_at(float(f["run_in"]) + 60.0) * Vector3(1, 0, 1), 300.0, 44.0, 5.0, 5.0, 70.0)
		# from the grid: the start line looking back down the boulevard, and a grid slot
		await _from("dragon_from_start_gate", _track.to_world(0.0, 0.0, 3.0), base + Vector3(0, 11, 0), 40.0)
		await _from("dragon_from_grid_slot", _track.to_world(_track.length - 49.0, 3.5, 2.0), base + Vector3(0, 11, 0), 50.0)
		await _from("dragon_from_boulevard_end", _track.to_world(150.0, 0.0, 3.0), base + Vector3(0, 12, 0), 24.0)


func _wanted(part: String) -> bool:
	return _parts.is_empty() or _parts.has(part)


# chase views from s0 to s1, every _step metres
func _chase_run(part: String, s0: float, s1: float) -> void:
	var s := s0
	while s <= s1 + 0.01:
		await _chase("%s_chase_%04d_c" % [part, roundi(s)], s, 0.0)
		if _sides:
			await _chase("%s_chase_%04d_l" % [part, roundi(s)], s, 35.0)
			await _chase("%s_chase_%04d_r" % [part, roundi(s)], s, -35.0)
		s += _step


# the chase camera behind a kart at s on the centre line, turned yaw_deg to the left
func _chase(shot_name: String, s: float, yaw_deg: float) -> void:
	var f := _track.frame_at(_track.wrap_s(s))
	var up := f.basis.y
	var fwd := -f.basis.z
	var eye := f.origin - fwd * CHASE_BACK + up * CHASE_UP
	var dir := (f.origin + fwd * CHASE_AHEAD + up * CHASE_LOOK_UP - eye).normalized()
	if yaw_deg != 0.0:
		dir = dir.rotated(up, deg_to_rad(yaw_deg))
	_cam.fov = CHASE_FOV
	_cam.global_transform = Transform3D(Basis.looking_at(dir, up), eye)
	await _shoot(shot_name)


# from `distance` metres away on compass bearing `bearing_deg` of `base` (0 = from the
# north, 90 = from the east), eye `eye_y` above the street, looking at `look_y` over base
func _far(shot_name: String, base: Vector3, bearing_deg: float, distance: float, eye_y: float, look_y: float, fov: float) -> void:
	var a := deg_to_rad(bearing_deg)
	var eye := Vector3(base.x + sin(a) * distance, eye_y, base.z - cos(a) * distance)
	await _from(shot_name, eye, Vector3(base.x, look_y, base.z), fov)


func _from(shot_name: String, eye: Vector3, target: Vector3, fov: float) -> void:
	_cam.fov = fov
	var dir := (target - eye).normalized()
	_cam.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3(0, 0, -1)), eye)
	await _shoot(shot_name)


func _shoot(shot_name: String) -> void:
	if not _only.is_empty():
		var wanted := false
		for w in _only:
			if shot_name.contains(w):
				wanted = true
		if not wanted:
			return
	for _i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_dir.path_join(shot_name + ".png"))
	_count += 1
