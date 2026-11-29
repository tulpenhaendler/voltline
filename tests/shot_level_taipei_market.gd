extends Node3D
## Windowed screenshot run for the Night Market of Neo Taipei (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir xvfb-run -a -s "-screen 0 1280x720x24" $GODOT --path . --audio-driver Dummy \
##       --rendering-driver opengl3 --resolution 1280x720 res://tests/shot_level_taipei_market.tscn
## Builds the level and saves market_<nn>_<name>.png:
##   street_<s>, skyway_<s>     the chase camera every 20 m along Market Street (main lap)
##                              and along the Lantern Skyway (alt lap)
##   street_<s>_left / _right   the same looking 35 degrees to a side, every 60 m (and skyway_)
##   arch, split                the arch from the Riverside side at 80 m, the split from the trunk
##   jump_lip, jump_air, open_roof    the skyway's set pieces
##   close_truck, close_cart, close_stall, close_signs    from 3 to 5 m
##   from_street_*              the skyway's houses seen from Market Street
##   above, far, far_east, side the whole market from 80 m up, from 300 m away, from beyond the arch, from the south
## SHOT_ONLY=word,word limits the run to the shots whose name contains one of the words.
## While the street piece is not in the project the plain wire road shows the main lap
## only: the alt lap is then drawn here as a debug ribbon. Quits by itself.

const BACK := 5.8                  # the chase camera: metres behind its point on the road ...
const HEIGHT := 2.45               # ... above it ...
const AHEAD := 9.0                 # ... and looking this far ahead of it
const FOV := 72.0

var _dir: String
var _only: PackedStringArray
var _level: Level
var _main: TrackPath
var _alt: TrackPath
var _market: Node3D
var _fork: TrackFork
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
	_main = _level.track
	_alt = TaipeiLayout.alt_track()
	_fork = TaipeiLayout.fork()
	_market = _level.scenery.get_node_or_null("Market") as Node3D
	print("level built in %d ms; market: %s" % [Time.get_ticks_msec() - t0, str(TaipeiMarket.counts(_market))])
	if TaipeiDresser.piece(TaipeiDresser.STREET) == null:
		add_child(TrackDebug.ribbon(_alt))
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	await _run()
	get_tree().quit()


func _run() -> void:
	var f := _level.features
	var af: Dictionary = TaipeiLayout.alt_features()
	var arch := float(f["market_arch"])
	# driving through, both ways round the island
	for lap: int in [0, 1]:
		var t := _main if lap == 0 else _alt
		var label := "street" if lap == 0 else "skyway"
		var s := 1380.0
		var k := 0
		while s <= 1790.0:
			_chase(t, s, 0.0)
			await _shoot("%s_%d" % [label, int(s)])
			if k % 3 == 1:
				_chase(t, s, -35.0)
				await _shoot("%s_%d_left" % [label, int(s)])
				_chase(t, s, 35.0)
				await _shoot("%s_%d_right" % [label, int(s)])
			s += 20.0
			k += 1
	# the set pieces
	_chase(_main, arch - 80.0, 0.0)
	await _shoot("arch")
	_chase(_main, float(f["fork_split"]) - 14.0, 0.0)
	await _shoot("split")
	_chase(_alt, float(af["gap"]) - 1.0, 0.0)
	await _shoot("jump_lip")
	var gap_mid := (float(af["gap"]) + float(af["landing"])) * 0.5
	_look(_alt.to_world(gap_mid - 2.0, 0.0, 3.2), _alt.to_world(gap_mid + 5.0, 0.0, -9.0), Vector3.UP, 80.0)
	await _shoot("jump_air")
	_chase(_alt, float(af["open_in"]) + 6.0, 0.0)
	await _shoot("open_roof")
	_look(_alt.to_world(float(af["open_in"]) + 20.0, -3.0, 3.0), _alt.to_world(float(af["open_in"]) + 34.0, -22.0, -4.0), Vector3.UP, 72.0)
	await _shoot("open_roof_drop")
	# close to things
	await _close("Trucks", 3, Vector3(2.2, 1.9, 4.6), "close_truck")
	await _close("Vans", 2, Vector3(2.4, 1.8, 4.4), "close_van")
	await _close("CartsA", 6, Vector3(1.8, 1.9, 3.8), "close_cart")
	await _close("CartsB", 5, Vector3(-1.9, 1.8, 3.6), "close_cart_b")
	await _close("StallsA", 7, Vector3(2.6, 1.9, 4.4), "close_stall")
	await _close("Scooters", 4, Vector3(2.6, 1.5, 2.6), "close_scooters")
	var wall_s := float(f["chicane_1_out"]) + 20.0
	_look(_main.to_world(wall_s, 2.0, 2.2), _main.to_world(wall_s + 14.0, -22.0, 6.5), Vector3.UP, 72.0)
	await _shoot("close_signs")
	_look(_main.to_world(wall_s + 30.0, -2.0, 2.2), _main.to_world(wall_s + 44.0, 20.0, 6.0), Vector3.UP, 72.0)
	await _shoot("close_signs_island")
	var tower_s := float(f["street_in"])
	_look(_main.to_world(tower_s - 34.0, 6.0, 4.0), _main.to_world(tower_s, 14.0, 9.5), Vector3.UP, 62.0)
	await _shoot("tower")
	_look(_main.to_world(arch - 26.0, 2.0, 3.0), _main.to_world(arch, 0.0, 11.5), Vector3.UP, 72.0)
	await _shoot("arch_near")
	# the skyway's houses seen from Market Street: the ramp on its stilts, the kicker, the alley's mouth
	var ramp_s := _fork.to_main(float(af["ramp_up_in"]) + 12.0)
	_look(_main.to_world(ramp_s - 16.0, -2.0, 2.4), _main.to_world(ramp_s + 6.0, 24.0, 4.0), Vector3.UP, 72.0)
	await _shoot("from_street_ramp")
	var kick_s := _fork.to_main(float(af["kicker"]))
	_look(_main.to_world(kick_s - 18.0, -3.0, 2.4), _main.to_world(kick_s + 8.0, 24.0, 6.5), Vector3.UP, 72.0)
	await _shoot("from_street_kicker")
	var alley_s := _fork.to_main(gap_mid)
	_look(_main.to_world(alley_s - 4.0, -3.5, 2.4), _main.to_world(alley_s + 1.0, 30.0, 3.5), Vector3.UP, 72.0)
	await _shoot("from_street_alley")
	var down_s := _fork.to_main(float(af["ramp_down_in"]) + 8.0)
	_look(_main.to_world(down_s - 20.0, -2.0, 2.4), _main.to_world(down_s + 6.0, 24.0, 4.0), Vector3.UP, 72.0)
	await _shoot("from_street_ramp_down")
	# the whole of it
	var mid := (_main.pos_at(float(f["street_in"])) + _alt.pos_at(float(af["open_out"]))) * 0.5
	_look(mid + Vector3(40.0, 80.0, 70.0), mid + Vector3(-10.0, 0.0, 0.0), Vector3.UP, 70.0)
	await _shoot("above")
	_look(mid + Vector3(0.0, 300.0, 0.0), mid, Vector3(0, 0, -1), 60.0)
	await _shoot("top")
	_look(mid + Vector3(210.0, 70.0, 205.0), mid + Vector3(0.0, 6.0, 0.0), Vector3.UP, 56.0)
	await _shoot("far")
	var gate := _main.pos_at(arch)
	_look(gate + Vector3(150.0, 46.0, 30.0), gate + Vector3(-90.0, 4.0, 4.0), Vector3.UP, 50.0)
	await _shoot("far_east")
	_look(mid + Vector3(-30.0, 26.0, 120.0), mid + Vector3(0.0, 5.0, 0.0), Vector3.UP, 70.0)
	await _shoot("side")
	_look(mid + Vector3(60.0, 34.0, -110.0), mid + Vector3(0.0, 5.0, 0.0), Vector3.UP, 70.0)
	await _shoot("side_north")


# the chase camera on lap t at s, turned yaw_deg to the right about the road's up
func _chase(t: TrackPath, s: float, yaw_deg: float) -> void:
	var eye := t.to_world(s - BACK, 0.0, HEIGHT)
	var target := t.to_world(s + AHEAD, 0.0, 1.0)
	var up := t.up_at(s)
	if yaw_deg != 0.0:
		target = eye + (target - eye).rotated(up, -deg_to_rad(yaw_deg))
	_look(eye, target, up, FOV)


# a view of instance `index` of one of the market's MultiMeshes, from `from` in its own space
func _close(node_name: String, index: int, from: Vector3, shot_name: String) -> void:
	var node := _market.get_node_or_null(node_name) as MultiMeshInstance3D if _market != null else null
	if node == null or node.multimesh.instance_count == 0:
		return
	var xf := node.global_transform * node.multimesh.get_instance_transform(mini(index, node.multimesh.instance_count - 1))
	_look(xf * from, xf * Vector3(0.0, 1.5, 0.0), Vector3.UP, 62.0)
	await _shoot(shot_name)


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
	img.save_png(_dir.path_join("market_%02d_%s.png" % [_index, shot_name]))
