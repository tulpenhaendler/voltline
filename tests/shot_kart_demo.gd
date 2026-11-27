extends Node3D
## Windowed screenshot run for the kart (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_kart_demo.tscn
## Drives one kart round DemoTrack with the real ChaseCamera and saves kart_<nn>_<name>.png:
## rest, model close-ups, speed, left drift at stage 1 / 2 / 3, boost, Overdrive, inside
## the loop, upside down (chase and side view), mid-jump. Quits by itself (about 10 s).
## SHOT_ONLY=name1,name2 limits the run to some shots.

const DT := 1.0 / 120.0

var _dir: String
var _track: TrackPath
var _kart: Kart
var _ai: AIDriver
var _cam: ChaseCamera
var _side_cam: Camera3D
var _label: Label
var _live: bool = false
var _use_ai: bool = true
var _only: PackedStringArray = PackedStringArray()
var _shot_no: int = 0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	if not OS.get_environment("SHOT_ONLY").is_empty():
		_only = OS.get_environment("SHOT_ONLY").split(",")
	_track = DemoTrack.build()
	add_child(Wire.basic_environment())
	add_child(TrackDebug.ribbon(_track))
	_kart = Kart.new()
	_kart.auto_tick = false
	_kart.kart_color = Color("#7df9ff")
	add_child(_kart)
	_kart.setup(_track, 6.0, 0.0)
	_ai = AIDriver.new(_kart, _track, 1.0, 4)
	_ai.lane_bias = 0.0
	_ai.wobble = 0.0
	_cam = ChaseCamera.new(_kart)
	add_child(_cam)
	_cam.make_current()
	_side_cam = Camera3D.new()
	_side_cam.near = 0.1
	_side_cam.far = 3000.0
	_side_cam.fov = 50.0
	add_child(_side_cam)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(20, 14)
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color("#f2f6ff"))
	layer.add_child(_label)
	_run.call_deferred()


func _physics_process(_delta: float) -> void:
	if _live:
		_step()


func _step() -> void:
	if _use_ai:
		_ai.update(DT)
	_kart.tick(DT)


func _process(_delta: float) -> void:
	var k := _kart
	_label.text = "%s  s %.0f  %.0f m/s  drift %d stage %d (%.2f)  boost x%.2f %.1fs  overdrive %.0f%% %s  %s" % [
			_track.section_of(k.s), k.s, k.speed, k.drift_dir, k.drift_stage, k.drift_level, k.boost_factor, k.boost_time,
			k.overdrive_charge * 100.0, "ON" if k.overdrive_active else "", "" if k.grounded else "AIR h=%.1f" % k.h]


# --- helpers ---------------------------------------------------------------------

func _want(shot: String) -> bool:
	return _only.is_empty() or shot in _only


func _put(s: float, x: float, speed: float) -> void:
	_kart.setup(_track, s, x)
	_kart.vel = _kart.heading * speed
	_kart.speed = speed
	_kart.in_throttle = 1.0
	_cam.snap()


# the AI clears in_overdrive every update, so press the button after it
func _fire_overdrive() -> void:
	_ai.use_overdrive = false
	_ai.update(DT)
	_kart.in_overdrive = true
	_kart.tick(DT)
	_kart.in_overdrive = false


# simulate without rendering (camera and animation keep up)
func _skip(seconds: float) -> void:
	for _i in int(round(seconds * 120.0)):
		_step()
		_kart.update_visuals(DT)
		_cam.update(DT)


func _skip_until(cond: Callable, max_seconds: float) -> void:
	for _i in int(round(max_seconds * 120.0)):
		if cond.call():
			return
		_step()
		_kart.update_visuals(DT)
		_cam.update(DT)


# simulate in real time, rendering
func _play(seconds: float) -> void:
	_live = true
	var n := int(round(seconds * 120.0))
	for _i in n:
		await get_tree().physics_frame
	_live = false


func _play_until(cond: Callable, max_seconds: float) -> void:
	_live = true
	for _i in int(round(max_seconds * 120.0)):
		if cond.call():
			break
		await get_tree().physics_frame
	_live = false


func _shoot(shot: String) -> void:
	_shot_no += 1
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("kart_%02d_%s.png" % [_shot_no, shot]))


# a fixed camera placed in the kart's own frame (right, up, forward offsets)
func _outside(offset: Vector3, look_at_offset: Vector3, fov_deg: float) -> void:
	var xf := _kart.visual_transform()
	var eye := xf.origin + xf.basis.x * offset.x + xf.basis.y * offset.y - xf.basis.z * offset.z
	var target := xf.origin + xf.basis.x * look_at_offset.x + xf.basis.y * look_at_offset.y - xf.basis.z * look_at_offset.z
	_side_cam.fov = fov_deg
	_side_cam.global_transform = Transform3D(Basis.looking_at(target - eye, xf.basis.y), eye)
	_side_cam.make_current()


# a fixed camera with WORLD up, to show which way up the kart really is
func _outside_world(offset_world: Vector3, fov_deg: float) -> void:
	var xf := _kart.visual_transform()
	var eye := xf.origin + offset_world
	_side_cam.fov = fov_deg
	_side_cam.global_transform = Transform3D(Basis.looking_at(xf.origin - eye, Vector3.UP), eye)
	_side_cam.make_current()


# --- the run -----------------------------------------------------------------------

func _run() -> void:
	var m := _track.marks
	for _i in 4:
		await get_tree().process_frame

	# 1: at rest, chase view; then the model from the front and the rear
	_use_ai = false
	_put(6.0, 0.0, 0.0)
	_kart.in_throttle = 0.0
	_kart.add_battery(1)
	_kart.add_battery(1)
	# a rival in another colour, parked a little ahead, to check that colours read
	var rival := Kart.new()
	rival.auto_tick = false
	rival.kart_color = Color("#ff4d6d")
	add_child(rival)
	rival.setup(_track, 13.0, 3.6)
	if _want("rest"):
		await _play(0.25)
		await _shoot("rest")
	if _want("model"):
		_outside(Vector3(-2.6, 1.5, 3.6), Vector3(0.0, 0.55, 0.0), 42.0)
		await _shoot("model_front")
		_outside(Vector3(-2.2, 1.7, -3.9), Vector3(0.0, 0.6, 0.0), 42.0)
		await _shoot("model_rear")
		_outside(Vector3(-4.6, 0.7, 0.0), Vector3(0.0, 0.55, 0.0), 42.0)
		await _shoot("model_side")
		_cam.make_current()
	rival.queue_free()

	# 2: at speed
	_use_ai = true
	if _want("speed"):
		_put(float(m["home"]) - 6.0, 0.0, 40.0)
		_skip(0.25)
		await _play(0.4)
		await _shoot("speed")

	# 3: left drift through the helix: stage 1, 2, 3, then the boost
	if _want("drift"):
		_put(float(m["climb"]) - 22.0, -4.0, 40.0)
		for stage in range(1, 4):
			_skip_until(func() -> bool: return _kart.drift_level >= stage - 0.28, 6.0)
			await _play_until(func() -> bool: return _kart.drift_stage >= stage, 2.0)
			await _play(0.2)
			await _shoot("drift_stage%d" % stage)
		await _play_until(func() -> bool: return _kart.drift_dir == 0, 3.0)
		await _play(0.3)
		await _shoot("boost")

	# 4: overdrive
	if _want("overdrive"):
		_put(float(m["home"]) - 4.0, 0.0, 40.0)
		for _i in 4:
			_kart.add_battery(1)
		_skip(0.05)
		_fire_overdrive()
		await _play(0.7)
		await _shoot("overdrive")

	# 5: inside the loop, chase view and from outside with world up
	if _want("loop"):
		_put(float(m["loop"]) + 20.0, 0.0, 40.0)
		_skip(0.55)
		await _play(0.3)
		await _shoot("loop")
		_outside_world(Vector3(-16.0, -3.0, 9.0), 55.0)
		await _shoot("loop_outside")
		_cam.make_current()

	# 6: upside down
	if _want("inverted"):
		_put(float(m["inverted"]) - 12.0, 1.5, 40.0)
		_skip(0.3)
		await _play(0.35)
		await _shoot("inverted")
		_outside_world(Vector3(7.0, -1.2, 5.0), 50.0)
		await _shoot("inverted_outside")
		_cam.make_current()

	# 7: mid-jump, under Overdrive for a proper flight
	if _want("jump"):
		_put(float(m["ramp"]) - 30.0, 0.0, 56.0)
		for _i in 4:
			_kart.add_battery(1)
		_fire_overdrive()
		_skip_until(func() -> bool: return _track.s_diff(float(m["gap"]), _kart.s) < 14.0, 3.0)
		await _play_until(func() -> bool: return not _kart.grounded and _kart.h > 0.9, 1.0)
		await _shoot("jump")
		_outside_world(Vector3(9.0, 2.0, -6.0), 55.0)
		await _shoot("jump_outside")
		_cam.make_current()

	get_tree().quit()
