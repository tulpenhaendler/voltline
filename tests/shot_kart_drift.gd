extends Node
## Windowed burst of one drift in the real game (never run by tools/test.sh):
##
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_kart_drift.tscn
##
## It instances res://main.tscn, starts the race, puts the player's kart on the way into
## a corner (SHOT_CORNER=hairpin | capacitor | undercurrent, default hairpin) and drives
## one drift with a ScriptDriver: the same inputs a human has. The simulation is stepped
## by hand, so the frames are exact moments: every 4 ticks (1/30 s) from just before the
## button goes down until the slide is set, every 0.2 s through the steady drift, every
## 4 ticks again over the release and every 8 until the slide has unwound. Each frame is
## saved as drift_<nn>_<phase>_t<ms>.png and one line per frame is printed: time since
## the press, phase, slide angle, the kart's angle on screen, camera yaw. About 10 s.
## SHOT_STICK=<-1..1> holds the stick there in the drift instead of following the bend
## (to look at the widest and the tightest drift on open road).

const DT := 1.0 / 120.0
const MainScene := preload("res://main.tscn")
const PHASES: Array = ["drive", "hop", "drift", "unwind"]

var _dir: String
var _main: Node
var _race: RaceManager
var _player: Kart
var _camera: ChaseCamera
var _hud: Hud
var _shot_no: int = 0
var _t: float = 0.0                  # seconds since the drift button went down
var _cam_prev := Vector3.ZERO
var _cam_yaw: float = 0.0
var _worst_cam_jump: float = 0.0
var _cam_step: float = 0.0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	# not the player's run: it starts from the default settings and saves none
	if OS.get_environment(GameSettings.ENV).is_empty():
		OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)
	_main = MainScene.instantiate()
	add_child(_main)
	_race = _main.get("race")
	_player = _main.get("player")
	_camera = _main.get("camera")
	_hud = _main.get("hud")
	_run.call_deferred()


func _run() -> void:
	var f: Dictionary = Level.make_features()
	var track := _race.track
	var corner := OS.get_environment("SHOT_CORNER")
	var s_bend: float = float(f["hair_in"])
	var s_end: float = float(f["hair_out"])
	var side := -1
	var lane_in := 4.0
	var lane := -3.5
	if corner == "capacitor":
		s_bend = float(f["cap_in"])
		s_end = float(f["cap_out"]) - 40.0
		side = 1
		lane_in = -3.0
		lane = 2.5
	elif corner == "undercurrent":
		s_bend = float(f["inv_in"]) + 8.0
		s_end = float(f["inv_out"]) - 20.0
		side = 1
		lane_in = -3.0
		lane = 3.0
	await get_tree().process_frame
	_main.call(&"start_race")
	_race.auto_tick = false
	_camera.auto_update = false
	for _i in 120 * 6:
		if _race.state == RaceManager.State.RACING:
			break
		_step()
	# the player's kart alone on the way into the corner, at top speed, the others far away
	_race.player_autopilot = false
	for k: Kart in _race.karts:
		if k != _player:
			k.setup(track, track.wrap_s(s_bend + 700.0 + 20.0 * _race.karts.find(k)), 0.0)
	_player.setup(track, s_bend - 75.0, lane_in)
	_player.vel = _player.heading * _player.tuning.top_speed
	_camera.snap()
	var press_s := s_bend - 14.0
	var d := ScriptDriver.new(_player, track)
	d.add({"s0": 0.0, "s1": press_s, "lane": lane_in})
	d.add({"s0": press_s, "s1": s_end, "lane": lane, "drift": side, "stage": 3})
	d.add({"s0": s_end, "s1": s_end + 200.0, "lane": 0.0})
	_race.set_player_driver(d)
	var fixed_stick := OS.get_environment("SHOT_STICK")
	# run up to a moment before the press
	while _player.s < press_s - 5.0:
		_step()
	_cam_prev = _cam_dir()
	await _shoot("drive")
	var pressed := false
	var released_at := -1.0
	var next_shot := 0.0
	var guard := 0
	while guard < 120 * 8:
		guard += 1
		_step()
		if not fixed_stick.is_empty() and _player.drift_dir != 0:
			_player.in_steer = float(fixed_stick) * _player.drift_dir   # (takes effect next tick)
		if not pressed and _player.drift_phase == Kart.PHASE_HOP:
			pressed = true
			_t = DT
			next_shot = 0.0
		elif pressed:
			_t += DT
		if not pressed:
			if guard % 4 == 0:
				await _shoot("drive")
			continue
		if released_at < 0.0 and _player.drift_phase == Kart.PHASE_UNWIND and _t > 0.5:
			released_at = _t
			next_shot = _t
		# when is the next frame due?
		var steady := _player.drift_phase == Kart.PHASE_DRIFT and absf(_player.slide_angle) >= _player.tuning.drift_slide_target - 1.0e-4 and _t > 0.7
		if _t >= next_shot - 1.0e-6:
			await _shoot(PHASES[_player.drift_phase])
			# 1/30 s apart through the entry and the release, wider once things are steady
			var step := 4.0 * DT
			if steady:
				step = 0.2
			elif released_at >= 0.0 and _t > released_at + 0.3:
				step = 8.0 * DT
			next_shot = _t + step
		if released_at >= 0.0 and _t > released_at + 1.1:
			break
	print("shot_kart_drift: %d frames in %s; released %.2f s after the press at stage %s; largest jump of the camera's view between two ticks %.3f deg" % [
			_shot_no, _dir, released_at, str(d.drift_releases), rad_to_deg(_worst_cam_jump)])
	await _main.call(&"quit_game")


func _cam_dir() -> Vector3:
	var up := _player.up_dir
	var fwd := -_camera.global_transform.basis.z
	return (fwd - up * fwd.dot(up)).normalized()


# one tick of the whole game, camera and effects with it
func _step() -> void:
	_race.tick(DT)
	_hud.advance(DT)
	for k: Kart in _race.karts:
		k.update_visuals(DT)
	_camera.update(DT)
	if _cam_prev != Vector3.ZERO:
		var cd := _cam_dir()
		var st := _cam_prev.signed_angle_to(cd, -_player.up_dir)
		_worst_cam_jump = maxf(_worst_cam_jump, absf(st - _cam_step))
		_cam_step = st
		_cam_yaw += st
		_cam_prev = cd


func _shoot(phase: String) -> void:
	_shot_no += 1
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/drift_%02d_%s_t%04d.png" % [_dir, _shot_no, phase, int(round(maxf(_t, 0.0) * 1000.0))]
	img.save_png(path)
	var k := _player
	var up := k.up_dir
	var on_screen := rad_to_deg(_cam_dir().signed_angle_to(k.heading, -up))
	print("frame %s: t %+.3f s  %-6s s=%.0f x=%+.1f  %.0f m/s  slide %+.1f deg  kart on screen %+.1f deg  camera yaw %+.1f deg  stick %+.2f  stage %d  boost x%.2f" % [
			path.get_file(), _t, phase, k.s, k.x, k.vel.length(), rad_to_deg(k.slide_angle), on_screen, rad_to_deg(_cam_yaw), k.in_steer, k.drift_stage, k.boost_factor])
