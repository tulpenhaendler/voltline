extends Node
## Windowed screenshot tour of the real game (never run by tools/test.sh):
##
##   VOLTLINE_AUTOPILOT=1 SHOT_PART=lap SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy \
##       --resolution 1280x720 --position 60,60 res://tests/shot_race_tour.tscn
##
## It instances res://main.tscn (the game exactly as shipped), with the player's kart
## on its autopilot (VOLTLINE_AUTOPILOT; the tour sets it itself if it is missing),
## presses the real keys through the input system, fast-forwards the simulation between
## moments by calling RaceManager.tick() in a loop, lets a few real frames render and
## saves race_<nn>_<name>.png. Three parts, each under 15 s, picked with SHOT_PART:
##
##   lap      title, countdown, GO, fifteen moments round lap 1 (loop, tower, mid-air
##            over the Spark Gap, corkscrew, upside down, Live Wire, hairpin ...), pause
##   boosts   a +15 % and a +30 % pickup, one drift at stage 1 / 2 / 3, the PLASMA
##            boost, Overdrive ready, Overdrive active, a drift with Overdrive running
##   finish   FINAL LAP, the finish, the results screen
##
## Every part ends by printing the average frame time of its live (rendered in real
## time) stretches. VOLTLINE_VSYNC=0 switches vsync off so that number is the real cost.

const DT := 1.0 / 120.0
const MainScene := preload("res://main.tscn")

var _dir: String
var _part: String
var _main: Node
var _race: RaceManager
var _player: Kart
var _camera: ChaseCamera
var _hud: Hud
var _shot_no: int = 0
var _meter: FrameMeter
var _measure: bool = false
var _skip_frames: int = 0
var _got_cell: bool = false
var _got_power: bool = false


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_part = OS.get_environment("SHOT_PART")
	if _part.is_empty():
		_part = "lap"
	if OS.get_environment("VOLTLINE_AUTOPILOT").is_empty():
		OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	# not the player's run: it starts from the default settings and saves none
	if OS.get_environment(GameSettings.ENV).is_empty():
		OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)
	_main = MainScene.instantiate()
	add_child(_main)
	_race = _main.get("race")
	_player = _main.get("player")
	_camera = _main.get("camera")
	_hud = _main.get("hud")
	_meter = FrameMeter.new(get_viewport(), 0.0)
	_player.battery_collected.connect(func(kind: int, _charge: float) -> void:
		if kind == 1:
			_got_power = true
		else:
			_got_cell = true)
	_run.call_deferred()


func _process(delta: float) -> void:
	if _skip_frames > 0:
		_skip_frames -= 1
		_meter.skip()
	elif _measure:
		_meter.sample(delta)
	else:
		_meter.skip()


func _run() -> void:
	match _part:
		"lap":
			_shot_no = 0
			await _part_lap()
		"boosts":
			_shot_no = 20
			await _part_boosts()
		"finish":
			_shot_no = 30
			await _part_finish()
		_:
			push_error("unknown SHOT_PART '%s' (lap, boosts, finish)" % _part)
	print("shot_race_tour[%s] %s" % [_part, _meter.report()])
	if _race.sim_ticks > 0:
		print("shot_race_tour[%s] simulation: %.0f us per tick over %d live ticks" % [_part, float(_race.sim_usec) / _race.sim_ticks, _race.sim_ticks])
	await _main.call(&"quit_game")


# ---------------------------------------------------------------------------
# the three parts
# ---------------------------------------------------------------------------

func _part_lap() -> void:
	var f: Dictionary = Level.make_features()
	# title: the field races behind the card
	await _live(1.6)
	await _shoot("title")
	# Enter starts the race
	_key(KEY_ENTER)
	await _live(0.15)
	_forward_until(func() -> bool: return _race.countdown <= 2.75, 3.0)
	await _live(0.35)
	await _shoot("countdown")
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 5.0)
	await _live(0.4)
	await _shoot("go")
	var moments: Array = [
		["grid_straight", 70.0], ["capacitor_curve", 205.0], ["ac_wave", 372.0],
		["loop_entry", float(f["loop_in"]) + 12.0], ["loop_top", float(f["loop_in"]) + 60.0],
		["coil_twist", float(f["coil_twist_in"]) + 20.0], ["coilspire_wrap", float(f["wrap_in"]) + 120.0],
		["coilspire_power_cell", float(f["wrap_in"]) + 235.0], ["spark_gap_ramp", float(f["ramp"]) + 8.0],
	]
	for m: Array in moments:
		await _moment(str(m[0]), float(m[1]))
	# mid-air over the Spark Gap
	_forward_until(func() -> bool: return not _player.grounded and _player.s > float(f["gap"]) + 3.0, 6.0)
	await _live(0.07)
	await _shoot("spark_gap_air")
	moments = [
		["flux_corkscrew", float(f["cork_in"]) + 50.0], ["undercurrent", float(f["inv_in"]) + 60.0],
		["live_wire", float(f["live_2"]) + 20.0], ["reactor_ring", float(f["sweep_out"]) + 4.0],
		["hairpin", float(f["hair_in"]) + 55.0],
	]
	for m: Array in moments:
		await _moment(str(m[0]), float(m[1]))
	# pause
	_key(KEY_P)
	await _wait_frames(40)
	await _shoot("pause", false)
	_key(KEY_P)
	await _wait_frames(4)


func _part_boosts() -> void:
	_key(KEY_ENTER)
	await _wait_frames(4)
	var ai := _race.ai_of(_player)       # (the race rebuilds its drivers on every start)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	# the first Cell
	_got_cell = false
	_forward_until(func() -> bool: return _got_cell, 30.0)
	await _live(0.22)
	await _shoot("cell_plus_15")
	# the first Power Cell that does not fill the meter (a full meter shows READY
	# instead of the popup)
	var found := false
	for _try in 8:
		_got_power = false
		_forward_until(func() -> bool: return _got_power, 60.0)
		if _got_power and not _player.is_overdrive_full():
			found = true
			break
	if found:
		await _live(0.22)
		await _shoot("power_cell_plus_30")
	else:
		_shot_no += 1
		print("shot skipped: power_cell_plus_30 (no Power Cell pickup left the meter below 100 %)")
	ai.use_overdrive = false            # from here on keep the meter for the Overdrive shots
	# one drift, stage by stage. The simulation is stopped on the very tick a stage is
	# reached (the autopilot lets go the moment it has stage 3), a few frames render,
	# and it carries on. Each new drift overwrites the earlier stages' shots until one
	# makes it to stage 3, so the three images are the same drift.
	var number := _shot_no
	var done := false
	var guard := 0
	while not done and guard < 12:
		guard += 1
		_forward_until(func() -> bool: return _player.drift_stage >= 1, 60.0)
		_shot_no = number
		await _frozen_shoot("drift_stage1_spark")
		_forward_until(func() -> bool: return _player.drift_stage >= 2 or _player.drift_dir == 0, 3.0)
		if _player.drift_stage >= 2:
			await _frozen_shoot("drift_stage2_surge")
			_forward_until(func() -> bool: return _player.drift_stage >= 3 or _player.drift_dir == 0, 3.0)
			if _player.drift_stage >= 3:
				await _frozen_shoot("drift_stage3_plasma")
				done = true
		if not done:
			_forward_until(func() -> bool: return _player.drift_dir == 0, 5.0)
	_shot_no = number + 3
	await _live_until(func() -> bool: return _player.boost_kind == Kart.KIND_DRIFT, 3.0)
	await _live(0.3)
	await _shoot("plasma_boost")
	# Overdrive
	_forward_until(func() -> bool: return _player.is_overdrive_full(), 60.0)
	await _live(0.5)
	await _shoot("overdrive_ready")
	ai.use_overdrive = true
	_forward_until(func() -> bool: return _player.overdrive_active, 40.0)
	await _live(0.9)
	await _shoot("overdrive_active")
	# the brightest case: sliding with Overdrive still running
	_forward_until(func() -> bool: return (_player.drift_stage >= 1 and _player.overdrive_active) or not _player.overdrive_active, 8.0)
	if _player.overdrive_active and _player.drift_dir != 0:
		await _frozen_shoot("overdrive_drift")


func _part_finish() -> void:
	_key(KEY_ENTER)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _player.lap >= _race.total_laps, 400.0, false)
	_forward(0.2)
	await _live(0.55)
	await _shoot("final_lap")
	var goal := _race.total_laps * _race.track.length
	_forward_until(func() -> bool: return _player.progress >= goal - 45.0, 200.0, false)
	_forward(0.3)
	await _live_until(func() -> bool: return _player.finished, 4.0)
	await _live(0.45)
	await _shoot("finish")
	await _live_until(func() -> bool: return _main.get("hud").is_results_visible(), 5.0)
	await _live(1.5)
	await _shoot("results")


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

# Fast-forward to a point of lap 1, let it play for a moment, shoot.
func _moment(shot: String, s_target: float) -> void:
	_forward_until(func() -> bool: return _player.progress >= s_target - 10.0, 30.0)
	await _live_until(func() -> bool: return _player.progress >= s_target, 0.6)
	await _shoot(shot)


# A real key press and release through the input system (physical key).
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)


# Simulate without rendering until cond() is true (at most max_seconds of race time).
# The camera and the player's effects keep up, so the next frame looks right.
func _forward_until(cond: Callable, max_seconds: float, with_visuals: bool = true) -> void:
	_measure = false
	for _i in int(round(max_seconds * 120.0)):
		if cond.call():
			break
		_race.tick(DT)
		_hud.advance(DT)                 # banners, popups and GO! age with race time
		if with_visuals:
			_player.update_visuals(DT)
			_camera.update(DT)
	_skip_frames = 2


func _forward(seconds: float) -> void:
	_measure = false
	for _i in int(round(seconds * 120.0)):
		_race.tick(DT)
		_hud.advance(DT)
		for k: Kart in _race.karts:
			k.update_visuals(DT)
		_camera.update(DT)
	_skip_frames = 2


# Let the game run in real time.
func _live(seconds: float) -> void:
	_measure = true
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _live_until(cond: Callable, max_seconds: float) -> void:
	_measure = true
	var until := Time.get_ticks_msec() + int(max_seconds * 1000.0)
	while Time.get_ticks_msec() < until and not cond.call():
		await get_tree().process_frame


# Holds the simulation still for a moment (effects and HUD keep animating), shoots.
func _frozen_shoot(shot: String) -> void:
	_race.auto_tick = false
	await _wait_frames(14)
	await _shoot(shot)
	_race.auto_tick = true


func _wait_frames(n: int) -> void:
	_measure = false
	for _i in n:
		await get_tree().process_frame


func _shoot(shot: String, describe: bool = true) -> void:
	_shot_no += 1
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/race_%02d_%s.png" % [_dir, _shot_no, shot]
	img.save_png(path)
	if describe:
		var k := _player
		print("shot %s: %s s=%.0f x=%.1f h=%.1f %.0f m/s lap %d rank %d drift %d/%d boost x%.2f overdrive %.0f%%%s state %d" % [
				path.get_file(), _race.track.section_of(k.s), k.s, k.x, k.h, k.speed, k.lap, k.rank, k.drift_dir, k.drift_stage,
				k.boost_factor, k.overdrive_charge * 100.0, " ON" if k.overdrive_active else "", int(_race.state)])
	else:
		print("shot %s" % path.get_file())
