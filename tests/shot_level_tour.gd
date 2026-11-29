extends Node3D
## Windowed screenshot tour of a level (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_level_tour.tscn
## Coilspire Circuit, unless SHOT_LEVEL=<an id of LevelCatalog> names another level.
## Coilspire: saves level_<nn>_<name>.png: a view from just behind and above the road in
## the middle of every section (camera up = road up, like the chase camera), plus
## establishing shots of the whole circuit, the Coilspire, the loop and other set
## pieces.
## Another level: saves <id>_<nn>_<name>.png: the same view in the middle of every
## section (and of the other branch of every fork), then the whole lap from a corner
## above it and from straight above, north up.
## SHOT_ONLY=name,name limits the run to shots whose name contains one of the given
## words. Quits by itself.

var _dir: String
var _only: PackedStringArray
var _prefix: String = "level"        # what the file names begin with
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
	var id := StringName(OS.get_environment("SHOT_LEVEL"))
	if id.is_empty():
		id = LevelCatalog.DEFAULT
	if not LevelCatalog.has(id):
		print("shot_level_tour: there is no level '%s' (the levels are %s)" % [id, str(LevelCatalog.ids())])
		get_tree().quit(1)
		return
	var t0 := Time.get_ticks_msec()
	_level = Level.new()
	_level.level_id = id
	add_child(_level)
	_level.build()
	_track = _level.track
	print("level '%s' built in %d ms: %s" % [id, Time.get_ticks_msec() - t0, str(_level.stats())])
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	if id == LevelCatalog.COILSPIRE:
		_run()
	else:
		_prefix = String(id)
		_run_any()


func _run() -> void:
	var f := _level.features
	# one chase view in the middle of every section
	for sec: Dictionary in _level.sections:
		var s0: float = sec["s0"]
		var s1: float = sec["s1"]
		var mid := (s0 + s1) * 0.5
		match String(sec["mark"]):
			"start":
				mid = 40.0
			"loop_dynamo":
				mid = float(f["loop_in"]) - 26.0
			"coilspire":
				mid = float(f["wrap_in"]) + 120.0
			"spark_gap":
				mid = float(f["gap"]) - 24.0
			"flux_corkscrew":
				mid = float(f["cork_in"]) + 30.0
			"undercurrent":
				mid = (float(f["inv_in"]) + float(f["inv_out"])) * 0.5 - 20.0
			"final_discharge":
				mid = float(f["hair_in"]) + 30.0
		_chase(mid, 8.0, 3.4, 16.0, 74.0)
		await _shoot(String(sec["mark"]))

	# extra chase views of the set pieces
	_chase(_track.length - 60.0, 8.0, 3.4, 16.0, 74.0)
	await _shoot("grid")
	_chase(_track.length - 20.0, 8.0, 3.0, 16.0, 74.0)
	await _shoot("start_line")
	_chase(float(f["loop_in"]) + 40.0, 8.0, 3.4, 16.0, 74.0)
	await _shoot("loop_inside")
	_chase(float(f["coil_twist_in"]) + 12.0, 8.0, 3.4, 16.0, 74.0)
	await _shoot("coil_twist_in")
	_chase(float(f["gap"]) - 4.0, 8.0, 3.6, 18.0, 74.0)
	await _shoot("gap_lip")
	_chase(float(f["inv_in"]) - 20.0, 8.0, 3.4, 16.0, 74.0)
	await _shoot("under_twist")
	_chase(float(f["dive_in"]) + 6.0, 8.0, 3.4, 16.0, 74.0)
	await _shoot("dive")

	# both battery kinds, each available and taken (ghost), side by side on the straight
	var demo: Array[LevelBattery] = []
	var demo_x: Array[float] = [-6.0, -2.4, 1.6, 6.4]
	for i in 4:
		var bat := LevelBattery.new()
		_level.add_child(bat)
		var kind := 0 if i < 2 else 1
		var h := 0.9 if kind == 0 else 1.25
		var fr := _track.frame_at(74.0)
		fr.origin = _track.to_world(74.0, demo_x[i], h)
		bat.transform = fr
		bat.setup(kind, 0.3 * i, h)
		bat.set_available(i % 2 == 0)
		demo.append(bat)
	_chase(66.0, 5.0, 2.2, 10.0, 62.0)
	await _shoot("batteries")
	for bat in demo:
		bat.queue_free()

	# establishing shots
	_look(Vector3(-250, 170, 300), Vector3(70, 8, -40), Vector3.UP, 54.0)
	await _shoot("overview")
	_look(Vector3(60, 620, -30), Vector3(60, 0, -40), Vector3(0, 0, -1), 50.0)
	await _shoot("overview_top")
	var tower := _track.pos_at(float(f["wrap_in"]) + 140.0)
	_look(tower + Vector3(-150, 20, -120), tower + Vector3(20, 40, 10), Vector3.UP, 62.0)
	await _shoot("coilspire_far")
	# the loop seen along its own axis, through the stator hoops
	var loop_top := _track.pos_at((float(f["loop_in"]) + float(f["loop_out"])) * 0.5)
	var loop_low := (_track.pos_at(float(f["loop_in"])) + _track.pos_at(float(f["loop_out"]))) * 0.5
	var loop_c := (loop_top + loop_low) * 0.5
	var loop_axis := _track.right_at(float(f["loop_in"]) - 6.0).slide(Vector3.UP).normalized()
	var loop_fwd := _track.fwd_at(float(f["loop_in"]) - 6.0)
	_look(loop_c - loop_axis * 92.0 - loop_fwd * 34.0 + Vector3(0, 10, 0), loop_c + Vector3(0, -2, 0), Vector3.UP, 58.0)
	await _shoot("loop_far")
	var gap_mid := _track.pos_at(float(f["gap"]) + 7.0)
	_look(gap_mid + Vector3(34, 8, 20), gap_mid, Vector3.UP, 60.0)
	await _shoot("gap_side")
	var inv_mid := _track.pos_at((float(f["inv_in"]) + float(f["inv_out"])) * 0.5)
	_look(Vector3(0, 3, -90), inv_mid + Vector3(10, 0, 0), Vector3.UP, 62.0)
	await _shoot("island_from_grid")
	var live := _track.pos_at(float(f["live_2"]))
	_look(live + Vector3(-50, 16, 40), live + Vector3(0, -6, 60), Vector3.UP, 60.0)
	await _shoot("west_leg")
	# frame cost at a busy spot (chase view on the AC Wave, everything in sight)
	if _only.is_empty() or "perf" in _only:
		# The display caps the frame rate (vsync cannot be relied on to switch off), so
		# time whole frames drawn and read back instead: draw + GPU finish + copy out.
		_chase(float(f["ac_3"]), 8.0, 3.4, 16.0, 74.0)
		for i in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var frames := 30
		var t_start := Time.get_ticks_usec()
		for i in frames:
			RenderingServer.force_draw(false)
			get_viewport().get_texture().get_image()
		var ms := (Time.get_ticks_usec() - t_start) / 1000.0 / frames
		print("frame cost at the AC Wave, %dx%d: %.2f ms to draw, finish and read back one frame; %d draw calls, %d primitives" % [
				get_viewport().size.x, get_viewport().size.y, ms,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()


# The tour of a level this script knows nothing about: every section, the other branch
# of every fork (DESIGN.md section 12), and the whole lap twice.
func _run_any() -> void:
	for sec: Dictionary in _level.sections:
		_chase((float(sec["s0"]) + float(sec["s1"])) * 0.5, 8.0, 3.4, 16.0, 74.0)
		await _shoot(String(sec["mark"]))
	var lo := _track.pos[0]
	var hi := _track.pos[0]
	for p in _track.pos:
		lo = lo.min(p)
		hi = hi.max(p)
	var forks: Variant = _track.get(&"forks")
	if forks is Array:
		for i in (forks as Array).size():
			var fork: Object = (forks as Array)[i]
			var alt: Variant = fork.get(&"alt")
			if not (alt is TrackPath):
				continue
			var branch: TrackPath = alt
			# the middle of the stretch that is the alt lap's own
			var from: Variant = fork.get(&"split_s")
			var to: Variant = fork.get(&"merge_alt")
			var mid := branch.length * 0.5
			if from is float and to is float:
				mid = (float(from) + float(to)) * 0.5
			_chase(mid, 8.0, 3.4, 16.0, 74.0, branch)
			await _shoot("fork%d_alt" % i)
			for p in branch.pos:
				lo = lo.min(p)
				hi = hi.max(p)
	# the whole lap: from a corner above it, and from straight above with north up
	var centre := (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	var reach := maxf(half.length(), 40.0)
	_look(centre + Vector3(-0.62, 0.5, 0.6).normalized() * reach * 1.7, centre, Vector3.UP, 54.0)
	await _shoot("overview")
	var aspect := float(get_viewport().size.x) / maxf(float(get_viewport().size.y), 1.0)
	var tan_half := tan(deg_to_rad(25.0))
	var up_by := maxf((half.z + 20.0) / tan_half, (half.x + 20.0) / (tan_half * aspect))
	_look(Vector3(centre.x, hi.y + up_by, centre.z), centre, Vector3(0, 0, -1), 50.0)
	await _shoot("overview_top")
	get_tree().quit()


# camera just behind and above the road at s, using the road's own up (`lap`: on that
# lap instead of the level's main one)
func _chase(s: float, back: float, height: float, ahead: float, fov: float, lap: TrackPath = null) -> void:
	var on := lap if lap != null else _track
	var eye := on.to_world(s - back, 0.0, height)
	var target := on.to_world(s + ahead, 0.0, 1.0)
	_look(eye, target, on.up_at(s), fov)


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
	img.save_png(_dir.path_join("%s_%02d_%s.png" % [_prefix, _index, shot_name]))
