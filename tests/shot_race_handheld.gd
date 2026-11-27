extends Node
## Windowed screenshot tour of the real game as a handheld shows it: 1920x1080, the HUD
## in gamepad mode, every input a synthetic pad event. Never run by tools/test.sh.
##
##   SHOT_PART=<part> SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy \
##       --resolution 1920x1080 --position 40,40 res://tests/shot_race_handheld.tscn
##
## Parts (each about 15 s or less; the window opens on the user's screen):
##   pad_title    title card in pad mode, countdown burst, GO burst, pause card in pad mode
##   pad_boosts   first Cell (burst) with the drift hint banner, first drift (bursts)
##   pad_overdrive  Overdrive READY (burst), Overdrive start (burst), Overdrive active, Overdrive + drift
##   pad_results  1-lap race, FINISH banner, results card in pad mode
##   camera_b     real pad input: drive off the Live Wire edge, the fall, the respawn (burst), reversing
##   wrong_way    real pad input: the kart turned round and driven back up the lap, then Back
##   sizes        HUD stress states for runs at other sizes (title, countdown, banner, READY, pause, results)
##   od_live      Overdrive + drift in the hairpin, eight live frames
##   gap_live     the Spark Gap and the corkscrew in real time
##   spots        any moments of the lap: SHOT_SPOTS="name:progress,name:feature+offset"
##   settings     the settings menu: title card with its prompt, the settings card (3D off, two rows dimmed),
##                3D SBS FULL (the line for the glasses), DRIFT BUTTON HOLD, the title card worded for HOLD,
##                the pause card with its prompt, the settings card over the pause menu
##
## SHOT_PAD=0 keeps the keyboard prompts. Bursts are consecutive rendered frames, held in
## memory and saved afterwards (the frame times are printed). Sparks in shots taken after
## a fast-forward are stale (particles do not advance while the race is stepped by hand):
## judge effects in the live parts only.

const DT := 1.0 / 120.0
const MainScene := preload("res://main.tscn")
const PAD := 0

var _dir: String
var _part: String
var _main: Node
var _race: RaceManager
var _player: Kart
var _camera: ChaseCamera
var _hud: Hud
var _shot_no: int = 0
var _got_cell: bool = false
var _got_power: bool = false
var _respawned: bool = false
var _fell: bool = false
var _pad_mode: bool = true


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_part = OS.get_environment("SHOT_PART")
	if _part.is_empty():
		_part = "pad_title"
	_pad_mode = OS.get_environment("SHOT_PAD") != "0"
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
	_player.battery_collected.connect(func(kind: int, _charge: float) -> void:
		if kind == 1:
			_got_power = true
		else:
			_got_cell = true)
	_player.respawned.connect(func() -> void: _respawned = true)
	_player.fell_off.connect(func() -> void: _fell = true)
	_run.call_deferred()


func _run() -> void:
	await _wait_frames(2)
	if _pad_mode:
		# a stick flick: the prompts switch to the pad, nothing else happens
		_axis(JOY_AXIS_LEFT_X, 0.9)
		_axis(JOY_AXIS_LEFT_X, 0.0)
		await _wait_frames(2)
	print("handheld[%s] pad_mode=%s canvas=%s" % [_part, str(_hud.pad_mode), str(get_viewport().get_visible_rect().size)])
	match _part:
		"pad_title": await _part_pad_title()
		"pad_boosts": await _part_pad_boosts()
		"pad_overdrive": await _part_pad_overdrive()
		"pad_results": await _part_pad_results()
		"camera_a": await _part_camera_a()
		"camera_b": await _part_camera_b()
		"camera_c": await _part_camera_c()
		"rival_od": await _part_rival_od()
		"sizes": await _part_sizes()
		"od_live": await _part_od_live()
		"gap_live": await _part_gap_live()
		"wrong_way": await _part_wrong_way()
		"spots": await _part_spots()
		"settings": await _part_settings()
		_: push_error("unknown SHOT_PART '%s'" % _part)
	await _main.call(&"quit_game")


# ---------------------------------------------------------------------------
# parts
# ---------------------------------------------------------------------------

func _part_pad_title() -> void:
	await _live(1.3)
	await _shoot("title_pad")
	_pad(JOY_BUTTON_A)
	await _wait_frames(3)
	print("  after A: state %d" % int(_race.state))
	_forward_until(func() -> bool: return _race.countdown <= 3.02, 3.0)
	await _burst("count3", 6)
	_forward_until(func() -> bool: return _race.countdown <= 2.02, 3.0)
	await _burst("count2", 4)
	_forward_until(func() -> bool: return _race.countdown <= 0.02, 5.0)
	await _burst("go", 6)
	_forward_until(func() -> bool: return _player.progress >= 150.0, 20.0)
	await _wait_frames(3)
	_pad(JOY_BUTTON_START)
	await _wait_frames(40)
	await _shoot("pause_pad", false)
	_pad(JOY_BUTTON_START)
	await _wait_frames(4)


func _part_pad_boosts() -> void:
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	var ai := _race.ai_of(_player)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	# the first Cell: the frames right after the pickup
	_got_cell = false
	_forward_until(func() -> bool: return _got_cell, 30.0)
	await _burst("cell_pickup", 6)
	await _live(0.25)
	await _shoot("cell_popup")
	# the first drift: from the first drifting tick
	ai.use_overdrive = false
	_forward_until(func() -> bool: return _player.drift_dir != 0, 60.0)
	await _burst("drift_start", 6)
	_forward_until(func() -> bool: return _player.drift_stage >= 1 or _player.drift_dir == 0, 3.0)
	await _burst("drift_stage1", 4)
	_forward_until(func() -> bool: return _player.drift_dir == 0, 5.0)
	await _burst("drift_release", 6)


func _part_pad_overdrive() -> void:
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	var ai := _race.ai_of(_player)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	ai.use_overdrive = false
	# Overdrive ready: the frames in which the banner and the gauge change
	_forward_until(func() -> bool: return _player.is_overdrive_full(), 90.0)
	await _burst("od_ready", 6)
	await _live(0.45)
	await _shoot("od_ready_pad")
	ai.use_overdrive = true
	_forward_until(func() -> bool: return _player.overdrive_active, 40.0)
	await _burst("od_start", 6)
	await _live(0.8)
	await _shoot("od_active")
	_forward_until(func() -> bool: return (_player.drift_stage >= 1 and _player.overdrive_active) or not _player.overdrive_active, 8.0)
	if _player.overdrive_active and _player.drift_dir != 0:
		await _frozen_shoot("od_drift")
	else:
		print("  no drift happened while Overdrive ran")


func _part_pad_results() -> void:
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_race.total_laps = 1
	var goal := _race.total_laps * _race.track.length
	_forward_until(func() -> bool: return _player.progress >= goal - 45.0, 200.0, false)
	_forward(0.3)
	await _live_until(func() -> bool: return _player.finished, 4.0)
	await _live(0.45)
	await _shoot("finish")
	await _live_until(func() -> bool: return _hud.is_results_visible(), 5.0)
	await _live(1.6)
	await _shoot("results_pad")


func _part_camera_a() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	var loop_in := float(f["loop_in"])
	var moments: Array = []
	for d: float in [-12.0, 6.0, 24.0, 42.0, 60.0, 78.0, 96.0, 114.0, 132.0, 150.0]:
		moments.append(["loop_%+04d" % int(d), loop_in + d])
	var tw := float(f["coil_twist_in"])
	for d: float in [0.0, 14.0, 28.0, 42.0]:
		moments.append(["coiltwist_%+04d" % int(d), tw + d])
	var wrap := float(f["wrap_in"])
	for d: float in [10.0, 60.0, 180.0, 260.0]:
		moments.append(["wrap_%+04d" % int(d), wrap + d])
	var cork := float(f["cork_in"])
	for d: float in [0.0, 18.0, 36.0, 54.0, 72.0, 90.0, 108.0]:
		moments.append(["cork_%+04d" % int(d), cork + d])
	var inv := float(f["inv_in"])
	for d: float in [-40.0, -20.0, 0.0, 40.0, 90.0]:
		moments.append(["inv_%+04d" % int(d), inv + d])
	moments.append(["inv_out_%+04d" % 10, float(f["inv_out"]) + 10.0])
	moments.append(["inv_out_%+04d" % 30, float(f["inv_out"]) + 30.0])
	for m: Array in moments:
		_forward_until(func() -> bool: return _player.progress >= float(m[1]), 40.0)
		await _wait_frames(2)
		await _shoot(str(m[0]))


func _part_camera_b() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_forward_until(func() -> bool: return _player.progress >= float(f["live_2"]) + 6.0, 80.0)
	# a human takes over on the pad: full throttle, stick hard right, off the open edge
	_race.player_autopilot = false
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_fell = false
	_respawned = false
	await _wait_frames(2)
	var t0 := Time.get_ticks_msec()
	var n := 0
	while Time.get_ticks_msec() - t0 < 4000 and not _respawned:
		await _wait_frames(12)
		n += 1
		if n <= 5:
			await _shoot("edge_fall_%d" % n)
	print("  fell=%s respawned=%s after %d ms" % [str(_fell), str(_respawned), Time.get_ticks_msec() - t0])
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _burst("respawn", 6)
	await _live(0.5)
	await _shoot("respawn_notice")
	# reversing: LT only
	await _live(0.9)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	for i in 2:
		await _live(0.8)
		await _shoot("reverse_%d" % (i + 1))
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	# Back on the pad: manual respawn
	_respawned = false
	_pad(JOY_BUTTON_BACK)
	await _wait_frames(3)
	print("  Back while racing: respawned=%s" % str(_respawned))
	await _shoot("respawn_back")


func _part_camera_c() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_forward_until(func() -> bool: return _player.progress >= float(f["ramp"]) - 30.0, 80.0)
	# a human brakes on the ramp and drops into the gap
	_race.player_autopilot = false
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_forward_until(func() -> bool: return _player.speed < 14.0, 5.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.4)
	_fell = false
	_respawned = false
	_forward_until(func() -> bool: return not _player.grounded, 12.0)
	var n := 0
	while n < 6 and not _respawned:
		n += 1
		await _wait_frames(2)
		await _shoot("gap_fall_%d" % n)
		_forward_until(func() -> bool: return _respawned, 0.3)
	_forward_until(func() -> bool: return _respawned, 4.0)
	print("  fell=%s respawned=%s" % [str(_fell), str(_respawned)])
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _burst("gap_respawn", 3)
	await _live(0.4)
	await _shoot("gap_respawn_notice")


func _part_rival_od() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_race.ai_of(_player).use_overdrive = false
	# the nearest rival ahead is put into Overdrive (state forced: the look is what is tested)
	_forward_until(func() -> bool: return _player.progress >= 60.0, 30.0)
	var rival := _rival_ahead(6.0, 80.0)
	if rival != null:
		rival.overdrive_charge = 1.0
		rival.overdrive_active = true
		for i in 4:
			_forward(0.35)
			await _wait_frames(2)
			await _shoot("rival_od_%d" % (i + 1), true, rival)
	else:
		print("  no rival ahead")
	# a rival further up the road
	var far := _rival_ahead(45.0, 200.0)
	if far != null:
		far.overdrive_charge = 1.0
		far.overdrive_active = true
		for i in 2:
			_forward(0.5)
			await _wait_frames(2)
			await _shoot("rival_far_od_%d" % (i + 1), true, far)
	else:
		print("  no far rival")
	# the player at Overdrive speed into Live Wire: Cells and the Power Cell on the edge
	var live := float(f["live_1"])
	_forward_until(func() -> bool: return _player.progress >= live - 150.0, 80.0)
	_player.overdrive_charge = 1.0
	_player.overdrive_active = true
	for d: float in [-90.0, -50.0, -10.0, 30.0, 70.0]:
		_forward_until(func() -> bool: return _player.progress >= live + d, 10.0)
		_player.overdrive_charge = maxf(_player.overdrive_charge, 0.6)
		await _wait_frames(2)
		await _shoot("live_od_%+04d" % int(d))


func _part_sizes() -> void:
	await _live(1.2)
	await _shoot("title")
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_race.total_laps = 1
	_forward_until(func() -> bool: return _race.countdown <= 2.75, 3.0)
	await _wait_frames(3)
	await _shoot("countdown")
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 5.0)
	var ai := _race.ai_of(_player)
	ai.use_overdrive = false
	_got_cell = false
	_forward_until(func() -> bool: return _got_cell, 30.0)
	await _live(0.2)
	await _shoot("banner_popup")
	_forward_until(func() -> bool: return _player.is_overdrive_full(), 90.0)
	await _live(0.5)
	await _shoot("od_ready")
	_player.respawn()
	await _live(0.35)
	await _shoot("respawn")
	await _live(1.0)
	ai.use_overdrive = true
	_forward_until(func() -> bool: return _player.overdrive_active, 40.0)
	_forward_until(func() -> bool: return _player.boost_time > 0.2 or not _player.overdrive_active, 6.0)
	await _live(0.15)
	await _shoot("od_active_boost")
	_pad(JOY_BUTTON_START)
	await _wait_frames(40)
	await _shoot("pause", false)
	_pad(JOY_BUTTON_START)
	await _wait_frames(4)
	var goal := _race.total_laps * _race.track.length
	_forward_until(func() -> bool: return _player.progress >= goal - 30.0, 200.0, false)
	_forward(0.2)
	await _live_until(func() -> bool: return _hud.is_results_visible(), 6.0)
	await _live(1.5)
	await _shoot("results")


# The settings menu, opened and worked with the device in use (pad buttons, or keys with
# SHOT_PAD=0). The window itself is left alone: FULLSCREEN and SCREEN are not touched.
func _part_settings() -> void:
	await _live(1.2)
	await _shoot("title", false)
	_menu_press(JOY_BUTTON_X, KEY_O)
	await _live(0.5)
	print("  settings open: %s, rows %s" % [str(_main.get("settings_open")), str(_hud.settings_rows)])
	await _shoot("settings_3d_off", false)
	_menu_press(JOY_BUTTON_DPAD_RIGHT, KEY_RIGHT)
	await _live(0.3)
	print("  3D SBS FULL: rig mode %d, hint %s" % [int((_main.get("stereo") as StereoRig).mode), str(_hud.settings_hint)])
	await _shoot("settings_3d_full", false)
	for _i in 5:
		_menu_press(JOY_BUTTON_DPAD_DOWN, KEY_DOWN)
	_menu_press(JOY_BUTTON_A, KEY_ENTER)
	await _live(0.3)
	print("  DRIFT BUTTON: row %d, hint %s" % [_hud.settings_index, str(_hud.settings_hint)])
	await _shoot("settings_drift_hold", false)
	_menu_press(JOY_BUTTON_B, KEY_ESCAPE)
	await _live(0.7)
	await _shoot("title_hold", false)
	_menu_press(JOY_BUTTON_A, KEY_ENTER)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _player.progress >= 150.0, 20.0)
	await _wait_frames(3)
	_menu_press(JOY_BUTTON_START, KEY_P)
	await _live(0.5)
	await _shoot("pause", false)
	_menu_press(JOY_BUTTON_X, KEY_O)
	await _live(0.5)
	print("  over the pause menu: settings open %s, race paused %s" % [str(_main.get("settings_open")), str(_race.paused)])
	await _shoot("settings_over_pause", false)
	_menu_press(JOY_BUTTON_B, KEY_ESCAPE)
	_menu_press(JOY_BUTTON_START, KEY_P)
	await _wait_frames(4)


# One press with the device the shots are made for: the pad button, or the key.
func _menu_press(button: JoyButton, code: Key) -> void:
	if _pad_mode:
		_pad(button)
		return
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


# The Spark Gap and the corkscrew in real time (no fast-forward after the ramp, so every
# particle effect is on screen exactly when the game shows it): the approach, the jump,
# a burst at the landing, then three shots inside the corkscrew.
func _part_gap_live() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_forward_until(func() -> bool: return _player.progress >= float(f["ramp"]) - 45.0, 80.0)
	await _live(0.25)
	await _shoot("gap_approach")
	await _live_until(func() -> bool: return _player.progress >= float(f["ramp"]) + 22.0, 3.0)
	await _shoot("gap_lip")
	await _live_until(func() -> bool: return not _player.grounded, 3.0)
	await _wait_frames(6)
	await _shoot("gap_air_early")
	await _live_until(func() -> bool: return _player.grounded, 3.0)
	await _burst("gap_landing", 6)
	for d: float in [36.0, 54.0, 72.0]:
		await _live_until(func() -> bool: return _player.progress >= float(f["cork_in"]) + d, 4.0)
		await _shoot("cork_live_%+04d" % int(d))


# Overdrive + drift in the hairpin, running live: eight frames over about half a second.
func _part_od_live() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_race.ai_of(_player).use_overdrive = false
	_forward_until(func() -> bool: return _player.progress >= float(f["hair_in"]) - 20.0, 80.0)
	_player.overdrive_charge = 1.0
	_player.overdrive_active = true
	_forward_until(func() -> bool: return _player.drift_stage >= 1, 6.0)
	await _live(0.3)
	var imgs: Array[Image] = []
	var notes: PackedStringArray = PackedStringArray()
	for i in 8:
		await _wait_frames(3)
		await RenderingServer.frame_post_draw
		imgs.append(get_viewport().get_texture().get_image())
		var scr := _camera.unproject_position(_player.global_position) * (float(imgs[i].get_width()) / get_viewport().get_visible_rect().size.x)
		notes.append("s=%.1f drift %d/%d od=%.2f%s kart at px (%.0f, %.0f)" % [_player.s, _player.drift_dir, _player.drift_stage,
				_player.overdrive_charge, " ON" if _player.overdrive_active else "", scr.x, scr.y])
	_race.auto_tick = false
	for i in imgs.size():
		var path := "%s/od_live_f%d.png" % [_dir, i]
		imgs[i].save_png(path)
		print("frame %s: %s" % [path.get_file(), notes[i]])
	_race.auto_tick = true


# A human on the pad, turned round on the Capacitor Curve and driving back up the lap:
# the WRONG WAY notice, then Back (respawn) and the notice gone.
func _part_wrong_way() -> void:
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	_forward_until(func() -> bool: return _player.progress >= 230.0, 30.0)
	_race.player_autopilot = false
	_player.heading = -_player.heading
	_player.vel = _player.heading * 12.0
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await _live(1.7)
	await _shoot("wrong_way")
	await _live(0.5)
	await _shoot("wrong_way_2")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_pad(JOY_BUTTON_BACK)
	await _live(0.5)
	await _shoot("after_back")
	print("  wrong way shown: %s; after Back: nose.fwd %.2f" % [str(_hud.wrong_way), _player.heading.dot(_race.track.fwd_at(_player.s))])


# Any moments of the lap: SHOT_SPOTS="name:progress,name:progress" (metres since the
# start line; a feature name of Level.make_features() with an offset also works:
# "loop:loop_in-12,landing:landing+4").
func _part_spots() -> void:
	var f: Dictionary = Level.make_features()
	_pad(JOY_BUTTON_A)
	await _wait_frames(4)
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 6.0)
	for spot: String in OS.get_environment("SHOT_SPOTS").split(",", false):
		var kv := spot.split(":")
		var where := kv[1] if kv.size() > 1 else kv[0]
		var at := 0.0
		for sign_text: String in ["+", "-"]:
			var cut := where.rfind(sign_text)
			if cut > 0 and f.has(where.substr(0, cut)):
				at = float(f[where.substr(0, cut)]) + float(where.substr(cut))
				where = ""
				break
		if not where.is_empty():
			at = float(f[where]) if f.has(where) else float(where)
		_forward_until(func() -> bool: return _player.progress >= at, 80.0)
		await _wait_frames(3)
		await _shoot(kv[0])


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _rival_ahead(min_gap: float, max_gap: float) -> Kart:
	var best: Kart = null
	for k: Kart in _race.karts:
		if k == _player:
			continue
		var gap := k.progress - _player.progress
		if gap >= min_gap and gap <= max_gap and (best == null or gap < best.progress - _player.progress):
			best = k
	return best


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _forward_until(cond: Callable, max_seconds: float, with_visuals: bool = true) -> void:
	for _i in int(round(max_seconds * 120.0)):
		if cond.call():
			break
		_race.tick(DT)
		_hud.advance(DT)
		if with_visuals:
			_player.update_visuals(DT)
			_camera.update(DT)


func _forward(seconds: float) -> void:
	for _i in int(round(seconds * 120.0)):
		_race.tick(DT)
		_hud.advance(DT)
		for k: Kart in _race.karts:
			k.update_visuals(DT)
		_camera.update(DT)


func _live(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _live_until(cond: Callable, max_seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(max_seconds * 1000.0)
	while Time.get_ticks_msec() < until and not cond.call():
		await get_tree().process_frame


func _frozen_shoot(shot: String) -> void:
	_race.auto_tick = false
	await _wait_frames(14)
	await _shoot(shot)
	_race.auto_tick = true


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _describe(k: Kart) -> String:
	return "%s s=%.0f x=%.1f h=%.1f %.0f m/s lap %d rank %d drift %d/%d boost x%.2f overdrive %.0f%%%s state %d fov %.1f" % [
			_race.track.section_of(k.s), k.s, k.x, k.h, k.speed, k.lap, k.rank, k.drift_dir, k.drift_stage,
			k.boost_factor, k.overdrive_charge * 100.0, " ON" if k.overdrive_active else "", int(_race.state), _camera.fov]


func _shoot(shot: String, describe: bool = true, other: Kart = null) -> void:
	_shot_no += 1
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s_%02d_%s.png" % [_dir, _part, _shot_no, shot]
	img.save_png(path)
	if describe:
		var extra := ""
		if other != null:
			extra = "  | rival %s gap %.1f m boost x%.2f%s" % [other.display_name, other.progress - _player.progress, other.boost_factor,
					" OD" if other.overdrive_active else ""]
		print("shot %s: %s%s" % [path.get_file(), _describe(_player), extra])
	else:
		print("shot %s" % path.get_file())


# n consecutive rendered frames, kept in memory and saved afterwards with the
# simulation held (so the saving does not eat race time).
func _burst(shot: String, n: int) -> void:
	_shot_no += 1
	var imgs: Array[Image] = []
	var stamps: PackedInt64Array = PackedInt64Array()
	var notes: PackedStringArray = PackedStringArray()
	for i in n:
		await RenderingServer.frame_post_draw
		imgs.append(get_viewport().get_texture().get_image())
		stamps.append(Time.get_ticks_usec())
		notes.append("s=%.1f v=%.1f od=%.2f%s drift %d/%d banner='%s' count=%d popups=%d resp=%s" % [_player.s, _player.speed,
				_player.overdrive_charge, " ON" if _player.overdrive_active else "", _player.drift_dir, _player.drift_stage,
				_hud.banner, _hud.count_n, _hud.popups.size(), str(_player.respawning)])
	_race.auto_tick = false
	for i in n:
		var path := "%s/%s_%02d_%s_f%d.png" % [_dir, _part, _shot_no, shot, i]
		imgs[i].save_png(path)
		var gap_ms := 0.0 if i == 0 else float(stamps[i] - stamps[i - 1]) / 1000.0
		print("burst %s (+%.1f ms): %s" % [path.get_file(), gap_ms, notes[i]])
	_race.auto_tick = true
	await _wait_frames(1)
