extends Node3D
## Windowed screenshot run for the HUD (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_ui_hud.tscn
## Drives a Hud with the fake race and kart of shot_ui_fakes.gd over a moving wireframe
## backdrop (DemoTrack ribbon, rings, pylons, stand-in karts) and saves, in this order:
##   ui_title, ui_countdown, ui_go, ui_racing, ui_popup_30, ui_popup_15, ui_ready,
##   ui_active, ui_drift_stage2, ui_drift_stage3, ui_boost, ui_banner, ui_respawn,
##   ui_results, ui_pause
## Quits by itself after about 13 seconds. An AudioDirector is wired to the same fakes
## (silent: the Dummy driver puts it in dry_run) and its start-up times and play
## counts are printed at the end.
## SHOT_TAG=_uw appends to the file names (ui_racing_uw.png), for runs at other sizes.
## SHOT_ONLY=racing,title saves just those.
## SHOT_PART=fork is another run, of a few seconds: the racing HUD on a track that
## forks (DESIGN.md section 12), which is Neo Taipei with the two branches of its Night
## Market (SHOT_TRACK=demo: DemoFork). The fake karts carry the lap they are on
## (FakeLapKart); the backdrop is the ribbon of both roads. Saves
##   ui_fork_empty  the field still at the start line: the fork with no dot on it
##   ui_fork_main   the field spread over the fork, two karts on each branch, one before
##                  the split and one after the merge; the player on the lap's own branch
##   ui_fork_alt    the same with the player on the other branch
## What to look at is the minimap: in the first the road dividing and coming together
## again (on Neo Taipei the two lines are a few pixels apart, and the dots of karts in
## the fork cover most of them), in the other two every dot on the branch its kart is on.

const Fakes := preload("res://tests/shot_ui_fakes.gd")
const State := Fakes.FakeRace.State

var _dir: String
var _tag: String
var _only: PackedStringArray
var _part: String
var _track: TrackPath
var _fork: TrackFork              # SHOT_PART=fork: the fork the karts are spread over
var _race: Fakes.FakeRace
var _kart: Fakes.FakeKart
var _hud: Hud
var _audio: AudioDirector
var _cam: Camera3D
var _boxes: Array[MeshInstance3D] = []
var _drift_rate: float = 0.0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_tag = OS.get_environment("SHOT_TAG")
	_only = OS.get_environment("SHOT_ONLY").split(",", false)
	_part = OS.get_environment("SHOT_PART")
	if _part == "fork":
		_track = DemoFork.build() if OS.get_environment("SHOT_TRACK") == "demo" else Level.make_track(LevelCatalog.NEO_TAIPEI)
		_fork = _track.forks[0]
	else:
		_track = DemoTrack.build()
	add_child(Wire.basic_environment())
	add_child(TrackDebug.ribbon(_track))
	if _fork != null:
		add_child(TrackDebug.ribbon(_branch_strip(_fork)))
	_build_scenery()
	_cam = Camera3D.new()
	_cam.fov = 78.0
	_cam.near = 0.2
	_cam.far = 3000.0
	add_child(_cam)
	_cam.make_current()

	_race = Fakes.make_race(_track, _fork != null)
	_kart = _race.player
	for i in _race.karts.size():
		var k: Fakes.FakeKart = _race.karts[i]
		k.s = _track.wrap_s(8.0 + 11.0 * i if i > 0 else 0.0)
		k.speed = 31.0 + i
		var box := Wire.instance(Wire.box(Vector3(1.7, 0.7, 2.7)), Wire.material(k.kart_color, 3.2))
		add_child(box)
		_boxes.append(box)
	_hud = Hud.new()
	add_child(_hud)
	_hud.bind(_race, _kart, _track)
	_hud.auto_wire()
	_audio = AudioDirector.new()
	add_child(_audio)
	_audio.auto_wire(_race, _kart)
	_audio.start_music()
	_place()
	if _fork != null:
		_run_fork()
	else:
		_run()


func _process(delta: float) -> void:
	if _race.state == State.COUNTDOWN:
		_race.countdown = maxf(_race.countdown - delta, 0.0)
	if _race.state == State.RACING:
		_race.race_time += delta
	for i in _race.karts.size():
		var k: Fakes.FakeKart = _race.karts[i]
		if _race.state != State.COUNTDOWN:
			k.s = _lap(k).wrap_s(k.s + k.speed * delta)
	_kart.boost_time = maxf(_kart.boost_time - delta, 0.0)
	if _kart.overdrive_active:
		_kart.overdrive_charge = maxf(_kart.overdrive_charge - delta / 5.0, 0.0)
	if _kart.drift_dir != 0:
		_kart.drift_level = minf(_kart.drift_level + _drift_rate * delta, 3.0)
		_kart.drift_stage = int(_kart.drift_level + 1.0e-4)
	_place()


func _place() -> void:
	for i in _boxes.size():
		var k: Fakes.FakeKart = _race.karts[i]
		var lap := _lap(k)
		var frame := lap.frame_at(k.s)
		frame.origin = lap.to_world(k.s, k.x, 0.45)
		_boxes[i].global_transform = frame
	var road := _lap(_kart)
	var s := _kart.s
	var eye := road.to_world(s - 7.0, _kart.x * 0.6, 3.2)
	var target := road.to_world(s + 12.0, _kart.x * 0.6, 1.0)
	var up_vec := road.up_at(s)
	var dir := target - eye
	if dir.length_squared() > 1.0e-6 and absf(dir.normalized().dot(up_vec)) < 0.999:
		_cam.global_transform = Transform3D(Basis.looking_at(dir, up_vec), eye)


# The lap a fake kart's s and x are on: its own if it carries one.
func _lap(k: Fakes.FakeKart) -> TrackPath:
	var lap_kart := k as Fakes.FakeLapKart
	return lap_kart.track if lap_kart != null else _track


# SHOT_PART=fork: the player and one rival on the lap's own branch, two rivals on the
# other one (they are on the fork's alt lap, in its metres), one before the split and
# one after the merge. No two are side by side, so the map shows which line each dot
# is on.
func _spread_over_fork() -> void:
	var on_alt: Array[bool] = [false, true, false, true, false, false]
	var along: Array[float] = [0.4, 0.14, 0.76, 0.58, -0.25, 1.3]      # 0 = the split, 1 = the merge
	for i in _race.karts.size():
		var k: Fakes.FakeLapKart = _race.karts[i]
		k.track = _fork.alt if on_alt[i] else _track
		k.s = lerpf(_fork.split_s, _fork.merge_alt if on_alt[i] else _fork.merge_main, along[i])


# The alt branch of a fork from its gore to its join, where it is a road of its own, as
# an open strip: enough of a TrackPath for TrackDebug.ribbon().
func _branch_strip(fork: TrackFork) -> TrackPath:
	var alt := fork.alt
	var a := int(ceil(fork.gore_alt / alt.ds))
	var b := int(floor(fork.join_alt / alt.ds)) + 1
	var strip := TrackPath.new()
	strip.closed = false
	strip.ds = alt.ds
	strip.count = b - a
	strip.length = alt.ds * (b - a - 1)
	strip.pos = alt.pos.slice(a, b)
	strip.up = alt.up.slice(a, b)
	strip.right = alt.right.slice(a, b)
	strip.half_width = alt.half_width.slice(a, b)
	strip.surface = alt.surface.slice(a, b)
	strip.wall_l = alt.wall_l.slice(a, b)
	strip.wall_r = alt.wall_r.slice(a, b)
	return strip


func _run_fork() -> void:
	_race.state = State.RACING
	_kart.speed = 35.6
	_kart.lap = 2
	_kart.rank = 3
	_race.race_time = 83.2
	_kart.lap_times.append(41.527)
	_kart.overdrive_charge = 0.45
	# the field where the race begins, far from the fork: both of its lines, bare
	await _hold_hud(1.2)
	await _shoot("fork_empty")
	_spread_over_fork()
	await _hold_hud(0.4)
	await _shoot("fork_main")
	# the player on the other branch
	var player := _kart as Fakes.FakeLapKart
	player.track = _fork.alt
	player.s = lerpf(_fork.split_s, _fork.merge_alt, 0.4)
	await _hold_hud(0.4)
	await _shoot("fork_alt")
	await _audio.shutdown()
	get_tree().quit()


func _run() -> void:
	# title card over a fly-by
	_race.state = State.TITLE
	await _hold(1.0)
	await _shoot("title")

	# countdown: "3" a good half second in, then GO
	_race.state = State.COUNTDOWN
	_race.countdown = 2.95
	_race.countdown_beat.emit(3)
	_race.section_entered.emit("Grid Straight")        # shown once GO has cleared
	_kart.speed = 0.0
	await _hold(0.55)
	await _shoot("countdown")
	_race.state = State.RACING
	_race.countdown = 0.0
	_race.countdown_beat.emit(0)
	_kart.speed = 20.0
	await _hold(0.22)
	await _shoot("go")

	# racing, gauge part filled
	_kart.speed = 35.6
	_kart.lap = 2
	_kart.rank = 3
	_race.race_time = 83.2
	_kart.lap_times.append(41.527)
	_kart.overdrive_charge = 0.45
	await _hold(0.9)
	await _shoot("racing")

	# Power Cell, then Cell
	_kart.overdrive_charge = 0.75
	_kart.battery_collected.emit(1, 0.75)
	await _hold(0.26)
	await _shoot("popup_30")
	_kart.overdrive_charge = 0.9
	_kart.battery_collected.emit(0, 0.9)
	await _hold(0.26)
	await _shoot("popup_15")

	# full: OVERDRIVE READY
	_kart.overdrive_charge = 1.0
	await _hold(1.35)
	await _shoot("ready")

	# Overdrive active, draining
	_kart.overdrive_active = true
	_kart.speed = 68.0
	_kart.rank = 2
	await _hold(1.3)
	await _shoot("active")
	_kart.overdrive_active = false
	_kart.overdrive_charge = 0.3
	_kart.speed = 37.0

	# drift: on the way to stage 3, then at stage 3
	_kart.drift_dir = 1
	_kart.drift_level = 2.2
	_drift_rate = 0.85
	await _hold(0.5)
	await _shoot("drift_stage2")
	await _hold(0.75)
	await _shoot("drift_stage3")
	# release: PLASMA boost
	_kart.drift_dir = 0
	_kart.drift_level = 0.0
	_kart.drift_stage = 0
	_kart.boost_time = 2.0
	_kart.speed = 54.0
	await _hold(0.3)
	await _shoot("boost")

	# banner
	_kart.lap = 3
	_kart.lap_times.append(39.914)
	_race.lap_completed.emit(_kart, 2, 39.914)
	await _hold(0.6)
	await _shoot("banner")

	# respawn notice
	_kart.respawning = true
	_kart.speed = 0.0
	await _hold(0.3)
	await _shoot("respawn")
	_kart.respawning = false

	# results
	_race.state = State.FINISHED
	_kart.speed = 30.0
	_hud.show_results(Fakes.make_results())
	await _hold(1.3)
	await _shoot("results")
	_hud.hide_results()

	# pause over the race
	_race.state = State.RACING
	await _hold(0.35)
	_hud.show_pause(true)
	await _hold(0.45)
	await _shoot("pause")
	print("audio: main thread %.0f ms, music ready after %.0f ms, dry_run %s, music %s, engine %s" % [_audio.synth_main_ms,
			_audio.music_ms, _audio.dry_run, _audio.is_music_playing(), _audio.engine_state()])
	print("audio: plays ", _audio.play_count)
	await _audio.shutdown()
	get_tree().quit()


func _hold(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


# Waits by the HUD's own clock, and for one frame at least. While frames are slow (the
# first ones of a run are) the wall clock runs ahead of it: a picture taken a second
# after the start can have the gauges half faded in and the Overdrive gauge still filling.
func _hold_hud(seconds: float) -> void:
	var until := _hud.time + seconds
	await get_tree().process_frame
	while _hud.time < until:
		await get_tree().process_frame


func _shoot(shot_name: String) -> void:
	if not _only.is_empty() and not _only.has(shot_name):
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("ui_%s%s.png" % [shot_name, _tag]))


## Rings over the road and pylons beside it, so the backdrop is as busy as the real level.
func _build_scenery() -> void:
	var ring := Wire.torus(15.0, 0.7, 20, 4)
	var ring_mat := Wire.material(Color("#b98cff"), 2.6, Color(0.02, 0.004, 0.05), 1.6, true)
	var pylon_mat := Wire.material(Color("#ffb428"), 2.4)
	var cell_mat := Wire.material(Color("#5dff6a"), 3.0)
	var s := 30.0
	var i := 0
	while s < _track.length - 10.0:
		var f := _track.frame_at(s)
		var right := f.basis.x
		var up := f.basis.y
		var fwd := -f.basis.z
		if i % 2 == 0:
			var node := Wire.instance(ring, ring_mat)
			add_child(node)
			node.global_transform = Transform3D(Basis(right, fwd, up), f.origin + up * 4.0)
		var hw := _track.half_width_at(s)
		for side in 2:
			var height := 5.0 + 9.0 * HudDraw.hash01(i * 2 + side)
			var p := Wire.instance(Wire.box(Vector3(1.6, height, 1.6)), pylon_mat)
			add_child(p)
			p.global_transform = Transform3D(f.basis, f.origin + right * (hw + 5.0) * (1.0 if side == 0 else -1.0) + up * (height * 0.5 - 1.0))
		var cell := Wire.instance(Wire.cylinder(0.5, 1.4, 8), cell_mat)
		add_child(cell)
		cell.global_transform = Transform3D(f.basis, _track.to_world(s + 14.0, 3.0 * sin(i * 1.3), 1.2))
		s += 28.0
		i += 1
