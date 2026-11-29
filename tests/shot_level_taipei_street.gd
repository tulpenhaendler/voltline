extends Node3D
## Windowed screenshot run for the street of Neo Taipei (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       res://tests/shot_level_taipei_street.tscn
## Builds the level (whatever pieces of it are in the project) and saves:
##   chase_main_<s>.png   the chase camera's view (5.8 m behind and 2.45 m above a point
##                        of the road, looking 9 m ahead, up = the road's up) every
##                        SHOT_STEP metres (default 40) round the whole main lap
##   chase_alt_<s>.png    the same along the alt branch of the fork
##   close_<name>.png     the start gate from the grid, a section bar with its name, the
##                        trunk before the split, the split from above, a nose, the
##                        merge, the gap, banked bends with kerbs and embankments, the
##                        ends of the temple terrace, the Koi Bridge's open edges, the
##                        Sky Bridge's vertical road, the loop, the roll
##   far_<name>.png       the whole lap from 300 m up and from straight above, the fork
##                        from 60 m up, the road seen from the Sky Bridge's deck, and
##                        from 400 m away at ground level
## SHOT_ONLY=word,word limits the run to shots whose name contains one of the words.
##
## SHOT_GAME=1 runs the real game on Neo Taipei instead (res://main.tscn, the player's
## kart on its autopilot, the simulation fast-forwarded between moments) and saves
## game_<nn>_<name>.png: the grid under the gate, GO, and what the player sees coming
## up to and through the fork and round the rest of the first lap.
## Quits by itself.

const DT := 1.0 / 120.0

var _dir: String
var _only: PackedStringArray
var _level: Level
var _main: TrackPath
var _alt: TrackPath
var _fork: TrackFork
var _cam: Camera3D


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_only = only.split(",")
	if OS.get_environment("SHOT_GAME") == "1":
		_run_game.call_deferred()
		return
	var t0 := Time.get_ticks_msec()
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	add_child(_level)
	_level.build()
	_main = _level.track
	_fork = _main.forks[0]
	_alt = _fork.alt
	print("neo_taipei built in %d ms: %s" % [Time.get_ticks_msec() - t0, str(_level.stats())])
	_cam = Camera3D.new()
	_cam.near = 0.15
	_cam.far = 6000.0
	add_child(_cam)
	_cam.make_current()
	await _run()
	get_tree().quit()


func _run() -> void:
	var f: Dictionary = _level.features
	var af: Dictionary = TaipeiLayout.alt_features()
	var step := 40.0
	if not OS.get_environment("SHOT_STEP").is_empty():
		step = maxf(float(OS.get_environment("SHOT_STEP")), 5.0)

	# ---- the chase camera round both laps ------------------------------------------
	var s := 0.0
	while s < _main.length:
		_chase(_main, s)
		await _shoot("chase_main_%04d" % int(s))
		s += step
	s = _fork.split_s - 40.0
	while s < _fork.merge_alt + 40.0:
		_chase(_alt, s)
		await _shoot("chase_alt_%04d" % int(s))
		s += step

	# ---- close views ------------------------------------------------------------------
	var length := _main.length
	_chase(_main, length - 8.0)
	await _shoot("close_gate_from_pole")
	_chase(_main, length - 29.0)
	await _shoot("close_gate_from_row_four")
	_chase(_main, length - 57.0)
	await _shoot("close_gate_from_last_row")
	_look(_main.to_world(length - 34.0, 9.0, 9.0), _main.to_world(0.0, 0.0, 8.5), Vector3.UP, 60.0)
	await _shoot("close_gate_whole")
	_look(_main.to_world(length - 12.0, -4.0, 5.0), _main.to_world(0.0, 2.0, 10.0), Vector3.UP, 62.0)
	await _shoot("close_gate_board")
	_look(_main.to_world(30.0, 14.0, 12.0), _main.to_world(0.0, 0.0, 8.0), Vector3.UP, 62.0)
	await _shoot("close_gate_back")

	var gate_s: float = _main.marks["dragon_gate"]
	_chase(_main, gate_s - 30.0)
	await _shoot("close_section_bar_chase")
	_look(_main.to_world(gate_s - 34.0, 0.0, 11.0), _main.to_world(gate_s - 4.0, 0.0, 0.0), Vector3.UP, 62.0)
	await _shoot("close_section_bar_above")
	var temple_s: float = _main.marks["temple"]
	_look(_main.to_world(temple_s - 30.0, -3.0, 9.0), _main.to_world(temple_s - 4.0, 0.0, 0.0), Vector3.UP, 62.0)
	await _shoot("close_section_bar_temple")

	var split := _fork.split_s
	_chase(_main, split - 100.0)
	await _shoot("close_trunk_row_one")
	_chase(_main, split - 52.0)
	await _shoot("close_trunk_row_two")
	_look(_main.to_world(split - 78.0, 0.0, 16.0), _main.to_world(split - 30.0, 0.0, 0.0), Vector3.UP, 64.0)
	await _shoot("close_trunk_above")
	_chase(_main, split - 14.0)
	await _shoot("close_split_chase")
	var mid_split := (split + _fork.gore_main) * 0.5
	_look(_main.to_world(mid_split + 6.0, 6.0, 52.0), _main.to_world(mid_split + 6.0, 6.0, 0.0), _main.fwd_at(mid_split), 60.0)
	await _shoot("close_split_above")
	_look(_main.to_world(split - 16.0, 2.0, 18.0), _main.to_world(_fork.gore_main + 8.0, 9.0, 0.0), Vector3.UP, 62.0)
	await _shoot("close_split_oblique")
	var nose := _main.to_world(_fork.gore_main + 10.0, 14.0, 1.2)
	_look(_main.to_world(_fork.gore_main - 9.0, 7.0, 3.0), nose, Vector3.UP, 60.0)
	await _shoot("close_nose_split")
	_look(_main.to_world(_fork.gore_main + 22.0, 30.0, 7.0), nose, Vector3.UP, 56.0)
	await _shoot("close_nose_split_side")

	var merge := _fork.merge_main
	var mid_merge := (_fork.join_main + merge) * 0.5
	_look(_main.to_world(mid_merge - 6.0, 6.0, 52.0), _main.to_world(mid_merge - 6.0, 6.0, 0.0), _main.fwd_at(mid_merge), 60.0)
	await _shoot("close_merge_above")
	_chase(_main, _fork.join_main - 26.0)
	await _shoot("close_merge_chase_main")
	_chase(_alt, _fork.join_alt - 26.0)
	await _shoot("close_merge_chase_alt")
	_look(_main.to_world(_fork.join_main - 34.0, 5.0, 5.0), _main.to_world(_fork.join_main - 8.0, 13.0, 1.2), Vector3.UP, 56.0)
	await _shoot("close_nose_merge")
	_chase(_main, merge + 2.0)
	await _shoot("close_merge_zebra")

	var gap_s: float = af["gap"]
	_chase(_alt, gap_s - 16.0)
	await _shoot("close_gap_run_up")
	_chase(_alt, gap_s - 3.0)
	await _shoot("close_gap_lip")
	var gap_mid := _alt.pos_at(gap_s + 7.0)
	_look(gap_mid + _alt.right_at(gap_s) * -34.0 + Vector3(0, 7, 0) - _alt.fwd_at(gap_s) * 14.0, gap_mid, Vector3.UP, 58.0)
	await _shoot("close_gap_side")
	_chase(_alt, float(af["open_in"]) + 8.0)
	await _shoot("close_open_roof")
	_look(_alt.to_world(float(af["ramp_up_in"]) - 16.0, -17.0, 7.0), _alt.to_world(float(af["ramp_up_in"]) + 22.0, 0.0, 3.0), Vector3.UP, 60.0)
	await _shoot("close_ramp_up_side")

	for bend: Array in [["gate", (float(f["gate_in"]) + float(f["gate_out"])) * 0.5, 1.0],
			["river", (float(f["river_in"]) + float(f["river_out"])) * 0.5, 1.0],
			["hairpin", (float(f["hair_in"]) + float(f["hair_out"])) * 0.5, 1.0],
			["garden", (float(f["garden_2"]) + float(f["garden_3"])) * 0.5, 1.0]]:
		var at: float = bend[1]
		var inside: float = bend[2]
		var hw := _main.half_width_at(at)
		_chase(_main, at - 20.0)
		await _shoot("close_bank_%s_chase" % bend[0])
		var eye := _main.to_world(at - 26.0, inside * (hw + 15.0), 0.0)
		_look(Vector3(eye.x, 4.5, eye.z), _main.to_world(at + 6.0, inside * (hw - 3.0), 0.0), Vector3.UP, 62.0)
		await _shoot("close_bank_%s_inside" % bend[0])
		eye = _main.to_world(at - 26.0, -inside * (hw + 17.0), 0.0)
		_look(Vector3(eye.x, 7.5, eye.z), _main.to_world(at + 6.0, -inside * (hw - 3.0), 0.0), Vector3.UP, 62.0)
		await _shoot("close_bank_%s_outside" % bend[0])

	# where the road leaves the ground for somebody else's structure, and comes back
	_look(_main.to_world(float(f["steps_in"]) - 8.0, 24.0, 5.0), _main.to_world(float(f["hall_in"]) - 6.0, 0.0, 4.0), Vector3.UP, 62.0)
	await _shoot("close_terrace_steps")
	_look(_main.to_world(float(f["hall_out"]) + 44.0, 26.0, 9.0), _main.to_world(float(f["hall_out"]) + 6.0, 0.0, 5.0), Vector3.UP, 62.0)
	await _shoot("close_terrace_garden_end")
	_chase(_main, float(f["hall_in"]) + 20.0)
	await _shoot("close_terrace_chase")

	var bridge := (float(f["bridge_in"]) + float(f["bridge_out"])) * 0.5
	_chase(_main, float(f["bridge_in"]) - 4.0)
	await _shoot("close_koi_entry")
	_chase(_main, bridge)
	await _shoot("close_koi_chase")
	_look(_main.to_world(bridge - 30.0, 18.0, 5.0), _main.to_world(bridge + 4.0, 0.0, 0.0), Vector3.UP, 60.0)
	await _shoot("close_koi_side")
	_look(_main.to_world(float(f["bridge_out"]) + 14.0, -12.0, 3.2), _main.to_world(float(f["bridge_out"]) - 12.0, -5.0, 0.0), Vector3.UP, 60.0)
	await _shoot("close_koi_abutment")

	_chase(_main, float(f["sky_in"]) + 6.0)
	await _shoot("close_sky_foot")
	_chase(_main, (float(f["sky_up_in"]) + float(f["sky_up_out"])) * 0.5)
	await _shoot("close_sky_vertical_chase")
	var wall := _main.pos_at((float(f["sky_up_in"]) + float(f["sky_up_out"])) * 0.5)
	_look(wall + Vector3(-58, -22, 46), wall + Vector3(0, -4, 0), Vector3.UP, 62.0)
	await _shoot("close_sky_vertical")
	_look(wall + Vector3(-20, 60, 60), _main.pos_at((float(f["deck_in"]) + float(f["deck_out"])) * 0.5), Vector3.UP, 62.0)
	await _shoot("close_sky_deck")
	_chase(_main, float(f["deck_out"]) - 6.0)
	await _shoot("close_sky_crest")

	_chase(_main, float(f["loop_in"]) - 24.0)
	await _shoot("close_loop_entry")
	_chase(_main, (float(f["loop_in"]) + float(f["loop_out"])) * 0.5 - 30.0)
	await _shoot("close_loop_inside")
	var loop_top := _main.pos_at((float(f["loop_in"]) + float(f["loop_out"])) * 0.5)
	var loop_c := Vector3(loop_top.x, loop_top.y * 0.5, loop_top.z)
	_look(loop_c + Vector3(34, -8, 70), loop_c, Vector3.UP, 60.0)
	await _shoot("close_loop_side")
	_chase(_main, float(f["cork_in"]) + 4.0)
	await _shoot("close_roll_entry")
	var roll := _main.pos_at(float(f["cork_in"]) + 10.0)
	_look(roll + Vector3(34, 9, 26), roll + Vector3(-12, 0, 0), Vector3.UP, 60.0)
	await _shoot("close_roll_side")

	# ---- far views --------------------------------------------------------------------
	_cam.near = 2.0
	var lo := _main.pos[0]
	var hi := _main.pos[0]
	for p in _main.pos:
		lo = lo.min(p)
		hi = hi.max(p)
	var centre := (lo + hi) * 0.5
	_look(Vector3(lo.x - 90.0, 300.0, hi.z + 130.0), Vector3(centre.x - 90.0, 0.0, centre.z + 10.0), Vector3.UP, 76.0)
	await _shoot("far_lap_300_up_south_west")
	_look(Vector3(hi.x + 70.0, 300.0, hi.z + 110.0), Vector3(centre.x + 130.0, 0.0, centre.z + 10.0), Vector3.UP, 76.0)
	await _shoot("far_lap_300_up_south_east")
	_look(Vector3(centre.x, 300.0, hi.z + 240.0), Vector3(centre.x, 0.0, centre.z + 30.0), Vector3.UP, 76.0)
	await _shoot("far_lap_300_up_south")
	_look(Vector3(centre.x, 300.0, centre.z + 40.0), Vector3(centre.x, 0.0, centre.z + 39.0), Vector3(0, 0, -1), 100.0)
	await _shoot("far_lap_300_straight_down")
	var aspect := float(get_viewport().size.x) / maxf(float(get_viewport().size.y), 1.0)
	var tan_half := tan(deg_to_rad(25.0))
	var up_by := maxf((hi.z - lo.z) * 0.5 + 30.0, ((hi.x - lo.x) * 0.5 + 30.0) / aspect) / tan_half
	_look(Vector3(centre.x, up_by, centre.z), Vector3(centre.x, 0.0, centre.z), Vector3(0, 0, -1), 50.0)
	await _shoot("far_lap_plan")
	var fork_mid := (_main.pos_at(split) + _main.pos_at(merge)) * 0.5
	_look(_main.pos_at(split - 70.0) + Vector3(0, 60, 0), fork_mid + Vector3(60, 0, -6), Vector3.UP, 62.0)
	await _shoot("far_fork_60_up_from_trunk")
	_look(fork_mid + Vector3(0, 60, 150), fork_mid + Vector3(0, 0, -10), Vector3.UP, 70.0)
	await _shoot("far_fork_60_up_side")
	_look(_main.pos_at(merge + 70.0) + Vector3(0, 60, 0), fork_mid + Vector3(-60, 0, -6), Vector3.UP, 62.0)
	await _shoot("far_fork_60_up_from_merge")
	var deck := _main.to_world(float(f["deck_in"]) + 30.0, 5.0, 3.0)
	_look(deck, _main.pos_at(bridge), Vector3.UP, 72.0)
	await _shoot("far_from_sky_bridge_west")
	_look(deck, _main.pos_at((float(f["river_in"]) + float(f["river_out"])) * 0.5), Vector3.UP, 72.0)
	await _shoot("far_from_sky_bridge_east")
	_look(deck, fork_mid, Vector3.UP, 72.0)
	await _shoot("far_from_sky_bridge_fork")
	_chase(_main, float(f["deck_in"]) + 30.0)
	await _shoot("far_from_sky_bridge_chase")
	_look(Vector3(lo.x - 330.0, 4.0, centre.z + 180.0), Vector3(centre.x - 150.0, 20.0, centre.z), Vector3.UP, 60.0)
	await _shoot("far_ground_400_west")
	_look(Vector3(centre.x + 60.0, 4.0, hi.z + 330.0), Vector3(centre.x + 60.0, 25.0, centre.z), Vector3.UP, 70.0)
	await _shoot("far_ground_400_south")
	_look(_main.pos_at(120.0) + Vector3(-6, 2.5, 0), _main.pos_at(0.0) + Vector3(0, 6, 300), Vector3.UP, 60.0)
	await _shoot("far_ground_boulevard")


# The real game on Neo Taipei: frames of the first lap as the player's camera has them.
func _run_game() -> void:
	OS.set_environment("VOLTLINE_LEVEL", String(LevelCatalog.NEO_TAIPEI))
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	OS.set_environment("VOLTLINE_AUTOSTART", "1")
	if OS.get_environment(GameSettings.ENV).is_empty():
		OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)      # not the player's run: no settings read or saved
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(game)
	var race: RaceManager = game.get("race")
	var player: Kart = game.get("player")
	var camera: ChaseCamera = game.get("camera")
	var hud: Hud = game.get("hud")
	var fork: TrackFork = race.track.forks[0]
	var f: Dictionary = TaipeiLayout.features()
	var moments: Array = [["boulevard", 60.0], ["dragon_gate", float(f["gate_in"]) + 30.0], ["temple_steps", float(f["steps_in"]) + 10.0],
			["garden", float(f["garden_2"]) + 20.0], ["koi_bridge", float(f["bridge_in"]) + 20.0], ["sky_foot", float(f["sky_in"]) - 20.0],
			["sky_wall", float(f["sky_up_in"]) + 10.0], ["sky_deck", float(f["deck_in"]) + 20.0], ["riverside", float(f["river_in"]) + 120.0],
			["trunk_arrows", fork.split_s - 70.0], ["trunk", fork.split_s - 30.0], ["split", fork.split_s - 4.0], ["gore", fork.gore_main - 6.0],
			["branch", fork.gore_main + 60.0], ["branch_far", fork.gore_main + 160.0], ["merge", fork.join_main - 10.0],
			["loop", float(f["loop_in"]) + 30.0], ["roll", float(f["cork_in"]) + 40.0], ["hairpin", float(f["hair_in"]) + 60.0],
			["home", race.track.length - 60.0]]
	var number := 0
	for step: Array in [["grid", -1.0], ["go", -2.0]] + moments:
		var target: float = step[1]
		for _i in int(45.0 / DT):
			if target == -1.0 and race.countdown <= 2.75:
				break
			if target == -2.0 and race.state == RaceManager.State.RACING:
				break
			if target >= 0.0 and player.progress >= target:
				break
			race.tick(DT)
			hud.advance(DT)
			for k: Kart in race.karts:
				k.update_visuals(DT)
			camera.update(DT)
		race.auto_tick = false
		number += 1
		var shot_name := "game_%02d_%s" % [number, step[0]]
		for _i in 4:
			await get_tree().process_frame
		await _shoot(shot_name)
		print("%s: %s s=%.0f x=%.1f %.0f m/s on %s" % [shot_name, race.track.section_of(player.lap_s), player.lap_s, player.x, player.speed,
				"the alt lap" if player.fork != null else "the main lap"])
		race.auto_tick = true
	await game.call(&"quit_game")


# the chase camera on `lap` at s
func _chase(lap: TrackPath, s: float) -> void:
	_look(lap.to_world(s - 5.8, 0.0, 2.45), lap.to_world(s + 9.0, 0.0, 1.0), lap.up_at(s), 72.0)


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
	get_viewport().get_texture().get_image().save_png(_dir.path_join(shot_name + ".png"))
