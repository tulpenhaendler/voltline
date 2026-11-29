extends Node3D
## Windowed screenshot run for the Dragon Gate and the Lantern Temple of Neo Taipei
## (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir xvfb-run -a -s "-screen 0 1280x720x24" $GODOT --path . --audio-driver Dummy \
##       --rendering-driver opengl3 --resolution 1280x720 res://tests/shot_level_taipei_temple.tscn
## Saves temple_<name>.png:
##   chase_s<nnn>   the chase camera's view (5.8 m behind and 2.45 m above a point on the
##                  road, looking 9 m ahead, the road's own up) every 25 m from s = 100 to
##                  s = 460, and at s = 60 on the boulevard
##   gate_*, court, steps, hall_*, nave_up, pagoda_*   the set pieces
##   side_*, top, far_*   establishing views
## SHOT_ONLY=word,word limits the run to shots whose name contains one of the words.
## Also prints what only a run with a renderer can check: that every MultiMesh instance
## is drawn where its node says it is (the transforms TaipeiKit.corridor_report() and
## the headless test go by). Quits by itself.

var _dir: String
var _only: PackedStringArray
var _level: Level
var _track: TrackPath
var _cam: Camera3D


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_only = only.split(",")
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	add_child(_level)
	_level.build()
	_track = _level.track
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	var temple := _level.scenery.get_node_or_null("Temple")
	if temple == null:
		print("shot_level_taipei_temple: the level has no Temple node")
		get_tree().quit(1)
		return
	if _only.is_empty() or "report" in _only:
		var instances := 0
		var astray := 0
		for c in temple.get_children():
			if not (c is MultiMeshInstance3D):
				continue
			var mm := (c as MultiMeshInstance3D).multimesh
			var known: Array = c.get_meta(&"xforms", [])
			instances += mm.instance_count
			for i in mm.instance_count:
				if i >= known.size() or not mm.get_instance_transform(i).is_equal_approx(known[i]):
					astray += 1
		var rep := TaipeiKit.corridor_report(temple)
		print("%d MultiMesh instances, %d not drawn where their node says; corridor: %d probes, %d hits, %d unchecked" % [instances, astray,
				int(rep["probes"]), int(rep["hits"]), int(rep["unchecked"])])
	_run()


func _run() -> void:
	var f := _level.features
	var s_in := float(f["hall_in"])
	var gate := _track.pos_at(float(f["gate_in"]) + TaipeiTemple.GATE_AFTER)
	var terrace := _track.pos_at(s_in + 53.0)
	var pagoda := terrace + Vector3(-1.0, 20.0, -72.0)

	# driving through
	_chase(60.0)
	await _shoot("chase_s060")
	var s := 100.0
	while s <= 450.0:
		_chase(s)
		await _shoot("chase_s%03d" % int(s))
		s += 25.0
	_chase(460.0)
	await _shoot("chase_s460")

	# the gate
	_look(gate + Vector3(-3.0, 3.0, 62.0), gate + Vector3(0.0, 11.0, 0.0), Vector3.UP, 60.0)
	await _shoot("gate_front")
	_look(gate + Vector3(8.0, 2.2, 17.0), gate + Vector3(-2.0, 12.5, 0.0), Vector3.UP, 78.0)
	await _shoot("gate_under")
	_look(gate + Vector3(13.0, 3.2, 14.0), gate + Vector3(23.0, 3.6, 3.0), Vector3.UP, 62.0)
	await _shoot("gate_lion")
	_look(gate + Vector3(-60.0, 34.0, 20.0), gate + Vector3(20.0, 4.0, -40.0), Vector3.UP, 60.0)
	await _shoot("gate_above")

	# the court inside the bend, the steps
	var mid_bend := _track.pos_at((float(f["gate_in"]) + float(f["gate_out"])) * 0.5)
	_look(mid_bend + Vector3(-2.0, 7.0, -4.0), mid_bend + Vector3(34.0, 3.0, 26.0), Vector3.UP, 70.0)
	await _shoot("court")
	var foot := _track.pos_at(float(f["steps_in"]) - 20.0)
	_look(foot + Vector3(0.0, 5.0, 6.0), _track.pos_at(s_in + 10.0) + Vector3(0.0, 10.0, 0.0), Vector3.UP, 66.0)
	await _shoot("steps")
	_look(foot + Vector3(-12.0, 16.0, 44.0), _track.pos_at(s_in + 20.0) + Vector3(0.0, 12.0, 0.0), Vector3.UP, 62.0)
	await _shoot("hall_front")

	# inside
	var nave := _track.pos_at(s_in + 60.0)
	_look(nave + Vector3(-4.0, 1.6, 2.0), nave + Vector3(4.0, 11.0, -1.0), Vector3.UP, 84.0)
	await _shoot("nave_up")
	_look(_track.pos_at(s_in + 47.0) + Vector3(0.0, 2.2, 3.0), _track.pos_at(s_in + 66.0) + Vector3(0.0, 3.4, -18.0), Vector3.UP, 72.0)
	await _shoot("nave_aisle")
	_look(_track.pos_at(s_in + 27.0) + Vector3(0.0, 2.4, 5.0), _track.pos_at(s_in + 44.0) + Vector3(0.0, 12.0, 3.0), Vector3.UP, 78.0)
	await _shoot("court_sky")

	# establishing
	_look(terrace + Vector3(-30.0, 30.0, 140.0), terrace + Vector3(-10.0, 12.0, 0.0), Vector3.UP, 56.0)
	await _shoot("side_south")
	_look(terrace + Vector3(-150.0, 46.0, 30.0), terrace + Vector3(-20.0, 10.0, -20.0), Vector3.UP, 58.0)
	await _shoot("side_west")
	_look(terrace + Vector3(40.0, 60.0, -190.0), terrace + Vector3(0.0, 10.0, -30.0), Vector3.UP, 58.0)
	await _shoot("side_north")
	_look(Vector3(105.0, 330.0, -245.0), Vector3(105.0, 0.0, -246.0), Vector3(0, 0, -1), 50.0)
	await _shoot("top")
	_look(terrace + Vector3(-250.0, 90.0, 190.0), terrace + Vector3(-30.0, 12.0, -20.0), Vector3.UP, 50.0)
	await _shoot("far_300")

	# the pagoda
	var boulevard := _track.pos_at(120.0)
	_look(boulevard + Vector3(0.0, 2.6, 0.0), pagoda + Vector3(-60.0, 0.0, 0.0), Vector3.UP, 72.0)
	await _shoot("pagoda_boulevard")
	_look(pagoda + Vector3(-46.0, -16.0, 12.0), pagoda + Vector3(0.0, 6.0, 0.0), Vector3.UP, 70.0)
	await _shoot("pagoda_near")
	_look(pagoda + Vector3(300.0, 20.0, 60.0), pagoda, Vector3.UP, 40.0)
	await _shoot("pagoda_300")
	get_tree().quit()


# the chase camera's view of the point s of the road
func _chase(s: float) -> void:
	var eye := _track.to_world(s - 5.8, 0.0, 2.45)
	var target := _track.to_world(s + 9.0, 0.0, 1.0)
	_look(eye, target, _track.up_at(s), 72.0)


func _look(eye: Vector3, target: Vector3, up_vec: Vector3, fov: float) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up_vec), eye)


func _shoot(shot_name: String) -> void:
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
	get_viewport().get_texture().get_image().save_png(_dir.path_join("temple_%s.png" % shot_name))
