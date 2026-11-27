extends Node
## Windowed proof of the side-by-side stereo rig (core/stereo_rig.gd) on the real game
## (never run by tools/test.sh). It instances res://main.tscn with the player's kart on
## its autopilot, adds a StereoRig the way main.gd does, and saves stereo_<name>.png.
##
##   SHOT_PART=tour SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy \
##       --resolution 1920x540 --position 60,60 res://tests/shot_stereo.tscn
##
## Parts (each under 15 s), picked with SHOT_PART:
##
##   tour       32:9 window (1920x540). One frozen moment on the Grid Straight as the
##              mono picture and as FULL at depth 0.5, 0 and 1; then the pause card, the
##              title and the countdown in FULL. Three checks on the way, printed:
##              the window's halves are the two eye pictures of the same frame, the
##              HUD is the same picture in both halves, and the eyes show the source
##              camera of the same frame even when it is moved after every _process
##              (a picture one frame late would show).
##   results    32:9 window: a one-lap race fast-forwarded, the results card in FULL.
##   half       16:9 window (1280x720): the same moment, the pause card and the title
##              in HALF.
##   look       1600x450 window, which the part itself shrinks to 800x450. With the
##              convergence at nothing the two eyes stand in one place and each eye's
##              picture is the mono picture moved sideways by half the budget: the left
##              half of a FULL frame is compared, pixel by pixel, with the mono picture
##              of an 800x450 window (the world and the HUD separately). Last, the
##              window is resized with the rig on.
##   perf_mono  the game as it is, for VOLTLINE_QUIT_AFTER seconds (default 8, vsync
##   perf_full  off, autostart): main prints its frame time. The same with FULL, and
##   perf_half  with HALF.
##   measure    no window needed (--headless works): reads the PNGs and the
##              stereo_points_<part>.json that tour and half left in SHOT_DIR, finds
##              each listed feature of the left half again in the right half and prints
##              the disparity it measured next to the one the eye cameras predict.

const DT := 1.0 / 120.0
const MOMENT_S := 70.0               ## metres into lap 1: the kart near, the field ahead, towers and planet far

## Moves a camera after every _process of the frame, the rig's included.
class LateMover extends Node:
	var camera: Camera3D
	var next: Variant = null

	func _init(cam: Camera3D) -> void:
		camera = cam
		process_mode = Node.PROCESS_MODE_ALWAYS
		process_priority = StereoRig.LATE + 1

	func _process(_delta: float) -> void:
		if next != null:
			camera.global_transform = next
			next = null


var _dir: String
var _part: String
var _main: Node
var _race: RaceManager
var _player: Kart
var _camera: ChaseCamera
var _hud: Hud
var _level: Level
var _rig: StereoRig
var _points: Dictionary = {}


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_part = OS.get_environment("SHOT_PART")
	if _part.is_empty():
		_part = "tour"
	if _part == "measure":
		_measure()
		get_tree().quit()
		return
	var defaults := {"VOLTLINE_AUTOPILOT": "1"}
	if _part.begins_with("perf"):
		defaults = {"VOLTLINE_AUTOPILOT": "1", "VOLTLINE_AUTOSTART": "1", "VOLTLINE_VSYNC": "0", "VOLTLINE_QUIT_AFTER": "8"}
	for key: String in defaults:
		if OS.get_environment(key).is_empty():
			OS.set_environment(key, defaults[key])
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(_main)
	_race = _main.get("race")
	_player = _main.get("player")
	_camera = _main.get("camera")
	_hud = _main.get("hud")
	_level = _main.get("level")
	# exactly what main.gd does once the rig is wired in
	_rig = StereoRig.new()
	_rig.name = "Stereo"
	_main.add_child(_rig)
	_rig.setup(_camera, _hud)
	_run.call_deferred()


func _run() -> void:
	print("shot_stereo[%s] window %s" % [_part, str(get_window().size)])
	match _part:
		"tour":
			await _part_tour()
		"results":
			await _part_results()
		"half":
			await _part_half()
		"look":
			await _part_look()
		"perf_mono":
			return                       # main quits by itself after VOLTLINE_QUIT_AFTER
		"perf_full", "perf_half":
			_rig.mode = StereoRig.Mode.FULL if _part == "perf_full" else StereoRig.Mode.HALF
			print("shot_stereo[%s] each eye %s" % [_part, str(_rig.eye_size())])
			return
		_:
			push_error("unknown SHOT_PART '%s' (tour, results, half, look, perf_mono, perf_full, perf_half, measure)" % _part)
	if not _points.is_empty():
		var file := FileAccess.open("%s/stereo_points_%s.json" % [_dir, _part], FileAccess.WRITE)
		file.store_string(JSON.stringify(_points, "\t"))
		file.close()
	await _main.call(&"quit_game")


# ---------------------------------------------------------------------------
# the parts
# ---------------------------------------------------------------------------

func _part_tour() -> void:
	_rig.mode = StereoRig.Mode.FULL
	await _to_moment()
	await _check_halves_are_eyes()           # while the race is moving
	await _check_hud_twice()
	_freeze(true)
	await _wait_frames(3)
	_rig.mode = StereoRig.Mode.OFF
	await _wait_frames(4)
	await _shoot("01_mono")
	_rig.mode = StereoRig.Mode.FULL
	await _wait_frames(4)
	await _shoot("02_full", true)
	for d: float in [0.0, 1.0]:
		_rig.depth = d
		await _wait_frames(2)
		await _shoot("03_full_depth%d" % int(d), true)
	_rig.depth = 0.5
	await _check_same_frame()
	_freeze(false)
	# the pause card over the frozen race, with the real key
	_key(KEY_P)
	await _live(0.7)
	await _shoot("04_full_pause")
	_rig.mode = StereoRig.Mode.OFF           # switching while paused
	await _wait_frames(2)
	_rig.mode = StereoRig.Mode.FULL
	# Q: back to the title, the field racing behind the card
	_key(KEY_Q)
	await _live(1.6)
	await _shoot("05_full_title")
	# Enter: the countdown
	_key(KEY_ENTER)
	await _live(0.15)
	_forward_until(func() -> bool: return _race.countdown <= 2.75, 3.0)
	await _live(0.35)
	await _shoot("06_full_countdown", true)


func _part_results() -> void:
	_main.set("results_delay", 0.3)
	_main.call(&"start_race")
	_race.total_laps = 1
	_forward_until(func() -> bool: return _player.finished, 200.0, false)
	_rig.mode = StereoRig.Mode.FULL
	await _live_until(func() -> bool: return _hud.is_results_visible(), 4.0)
	await _live(1.5)
	await _shoot("07_full_results")


func _part_half() -> void:
	_rig.mode = StereoRig.Mode.HALF
	await _to_moment()
	_freeze(true)
	await _wait_frames(4)
	await _shoot("half_01_race", true)
	_freeze(false)
	_key(KEY_P)
	await _live(0.7)
	await _shoot("half_02_pause")
	_key(KEY_Q)
	await _live(1.6)
	await _shoot("half_03_title")


func _part_look() -> void:
	await _to_moment()
	_freeze(true)
	await _wait_frames(3)
	_still(true)
	_rig.depth = 1.0
	_rig.convergence = 0.0001            # the eyes in one place: only the frustums differ
	_rig.mode = StereoRig.Mode.FULL
	_hud.visible = false
	await _wait_frames(6)
	var full_world := await _shoot("look_01_full_world")
	_hud.visible = true
	(_rig.get_node("Out") as CanvasLayer).visible = false
	await _wait_frames(4)
	var full_hud := await _shoot("look_02_full_hud")
	var eye := _rig.eye_size()
	var shift := int(round(_rig.budget() * 0.5 * eye.x))
	_rig.mode = StereoRig.Mode.OFF
	get_window().size = eye
	for _i in 90:
		await get_tree().process_frame
		if get_window().size == eye and get_viewport().get_texture().get_size() == Vector2(eye):
			break
	_hud.visible = false
	await _wait_frames(6)
	var mono_world := await _shoot("look_03_mono_world")
	_hud.visible = true
	get_viewport().disable_3d = true
	await _wait_frames(4)
	var mono_hud := await _shoot("look_04_mono_hud")
	get_viewport().disable_3d = false
	_still(false)
	if mono_world.get_size() != eye or full_world.get_size() != Vector2i(eye.x * 2, eye.y):
		print("look: the window did not take the sizes (%s, then %s): nothing compared" % [str(full_world.get_size()), str(mono_world.get_size())])
		return
	# far things sit `shift` pixels further left in the left eye and further right in
	# the right eye than in the picture from the middle. 64 pixels at each side are
	# left out: the glow there is fed by what lies beyond the edge, which differs.
	var edge := 64
	for e in 2:
		var dx := shift if e == 0 else -shift
		var from_full := full_world.get_region(Rect2i(eye.x * e + edge, 0, eye.x - 2 * edge, eye.y))
		var from_mono := mono_world.get_region(Rect2i(edge + dx, 0, eye.x - 2 * edge, eye.y))
		print("look: world, %s eye against the mono picture moved by %+d px: %s" % ["left" if e == 0 else "right", -dx, _diff_text(from_full, from_mono)])
		var unmoved := mono_world.get_region(Rect2i(edge, 0, eye.x - 2 * edge, eye.y))
		print("look:        (not moved, for scale: %s)" % _diff_text(from_full, unmoved))
		var hud_half := full_hud.get_region(Rect2i(eye.x * e, 0, eye.x, eye.y))
		print("look: HUD, %s half against the mono HUD: %s" % ["left" if e == 0 else "right", _diff_text(hud_half, mono_hud)])
	# the window is resized with the rig on: the eyes and the HUD follow
	_rig.convergence = 6.5
	_rig.depth = 0.5
	_rig.mode = StereoRig.Mode.FULL
	var wide := Vector2i(1280, 450)
	get_window().size = wide
	for _i in 90:
		await get_tree().process_frame
		if get_window().size == wide and get_viewport().get_texture().get_size() == Vector2(wide):
			break
	await _wait_frames(4)
	var resized := await _shoot("look_05_full_resized")
	print("look: window resized to %s with the rig on: each eye %s, shown at %s and %s, HUD canvas %s units" % [
			str(resized.get_size()), str(_rig.eye_size()), str(_rig.eye_rect(0)), str(_rig.eye_rect(1)), str((_rig.get_node("HudView") as SubViewport).size_2d_override)])


# ---------------------------------------------------------------------------
# checks
# ---------------------------------------------------------------------------

# The window shows this frame's eye pictures, not the last frame's: with the race
# running and the HUD's picture off, each half of the window is compared with the eye
# viewport's own picture.
func _check_halves_are_eyes() -> void:
	var hud_out := _rig.get_node("HudOut") as CanvasLayer
	hud_out.visible = false
	await _wait_frames(3)
	await RenderingServer.frame_post_draw
	var window := get_viewport().get_texture().get_image()
	for e in 2:
		var view := _rig.get_node("EyeL" if e == 0 else "EyeR") as SubViewport
		var own := view.get_texture().get_image()
		print("check: %s half of the window against that eye's own picture of the frame (%.0f m/s): %s" % [
				"left" if e == 0 else "right", _player.speed, _diff_text(window.get_region(_rig.eye_rect(e)), own)])
	hud_out.visible = true


# The HUD is the same picture in both halves (zero disparity): with the eye pictures
# off, the window's left half is compared with its right half.
func _check_hud_twice() -> void:
	var out := _rig.get_node("Out") as CanvasLayer
	out.visible = false
	await _wait_frames(3)
	await RenderingServer.frame_post_draw
	var window := get_viewport().get_texture().get_image()
	var left := window.get_region(_rig.eye_rect(0))
	var blank := Image.create_empty(left.get_width(), left.get_height(), false, left.get_format())
	blank.fill(RenderingServer.get_default_clear_color())
	print("check: the HUD alone, left half against right half: %s  (against an empty picture, to show there is a HUD in it: %s)" % [
			_diff_text(left, window.get_region(_rig.eye_rect(1))), _diff_text(left, blank)])
	out.visible = true


# The eyes show the source camera of the same frame. Everything stands still; the
# source camera is put in one of two places AFTER every _process of the frame (the
# rig's own included), frame by frame in turn, and each frame must be the picture of
# the place it was just given, not of the one before.
func _check_same_frame() -> void:
	_still(true)
	var home := _camera.global_transform
	var places: Array[Transform3D] = [home, home.translated_local(Vector3(1.2, 0.3, 0.0)).rotated_local(Vector3.UP, 0.05)]
	var pictures: Array[Image] = []
	for place in places:
		_camera.global_transform = place
		await _wait_frames(3)
		await RenderingServer.frame_post_draw
		pictures.append(get_viewport().get_texture().get_image())
	await RenderingServer.frame_post_draw
	print("check: two frames of one place: %s; the two places: %s" % [
			_diff_text(get_viewport().get_texture().get_image(), pictures[1]), _diff_text(pictures[0], pictures[1])])
	var mover := LateMover.new(_camera)
	add_child(mover)
	var late := 0
	for k in 6:
		var want := k % 2
		mover.next = places[want]
		await RenderingServer.frame_post_draw
		var picture := get_viewport().get_texture().get_image()
		var to_want := float(picture.compute_image_metrics(pictures[want], false)["mean"])
		var to_other := float(picture.compute_image_metrics(pictures[1 - want], false)["mean"])
		if to_want > to_other:
			late += 1
		print("check: camera moved to place %d after every _process: the frame is %.3f from that place's picture, %.3f from the other's" % [want, to_want, to_other])
	print("check: %d of 6 frames showed the camera's place of the frame before" % late)
	mover.free()
	_camera.global_transform = home
	_still(false)


# "max N, mean M" of the absolute difference per colour channel, 0..255.
static func _diff_text(a: Image, b: Image) -> String:
	if a.get_size() != b.get_size():
		return "sizes differ (%s, %s)" % [str(a.get_size()), str(b.get_size())]
	var m := a.compute_image_metrics(b, false)
	return "max %.0f, mean %.3f of 255" % [float(m["max"]), float(m["mean"])]


# ---------------------------------------------------------------------------
# what the geometry predicts, for the measurement
# ---------------------------------------------------------------------------

# Things with a known place in the world: the battery on each kart's tail (a flat,
# lit face towards the camera), the batteries on the road, and three points of the
# planet, which the sky shader draws infinitely far away (its middle is usually hidden
# behind scenery, so two points higher up on it as well).
func _features() -> Array:
	var list: Array = []
	for k: Kart in _race.karts:
		var pose := k.visual_transform()
		list.append(["the player's kart, tail" if k == _player else "kart %s, tail" % k.name, pose * Vector3(0.0, 0.72, 1.36)])
	for i in _level.battery_nodes.size():
		list.append(["battery %02d" % i, _level.battery_position(i)])
	var planet := LevelSky.PLANET_DIR.normalized()
	var cam_basis := _camera.global_transform.basis
	for at: Array in [["middle", Vector2.ZERO], ["upper part", Vector2(0.0, 0.17)], ["upper left", Vector2(-0.12, 0.12)]]:
		var offset: Vector2 = at[1]
		var dir := (planet + cam_basis.x * offset.x + cam_basis.y * offset.y).normalized()
		list.append(["planet, %s (sky, infinitely far)" % at[0], _camera.global_position + dir * 1.0e7])
	return list


# Where each feature should be in the two halves of the window, by the eye cameras'
# own projection.
func _note_points(shot: String) -> void:
	var eye := Vector2(_rig.eye_size())
	var rects: Array[Rect2i] = [_rig.eye_rect(0), _rig.eye_rect(1)]
	var to_half := Vector2(rects[0].size) / eye
	var view := _camera.global_transform.affine_inverse()
	var found: Array = []
	for f: Array in _features():
		var p: Vector3 = f[1]
		var z := -(view * p).z
		if z < 2.0 or (z > 400.0 and z < 1.0e6):
			continue
		var l := _rig.eye_camera(0).unproject_position(p) * to_half
		var r := _rig.eye_camera(1).unproject_position(p) * to_half
		found.append({"name": f[0], "z": z, "lx": l.x, "ly": l.y, "rx": r.x, "ry": r.y})
	_points[shot] = {
		"left": [rects[0].position.x, rects[0].position.y, rects[0].size.x, rects[0].size.y],
		"right": [rects[1].position.x, rects[1].position.y, rects[1].size.x, rects[1].size.y],
		"budget": _rig.budget(), "convergence": _rig.convergence, "separation": _rig.separation(),
		"fov": _camera.fov, "features": found,
	}


# ---------------------------------------------------------------------------
# measure: the disparity in the saved PNGs
# ---------------------------------------------------------------------------

func _measure() -> void:
	var names := DirAccess.get_files_at(_dir)
	names.sort()
	for file_name in names:
		if not (file_name.begins_with("stereo_points_") and file_name.ends_with(".json")):
			continue
		var shots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_dir.path_join(file_name)))
		for shot: String in shots:
			_measure_shot(shot, shots[shot])


func _measure_shot(shot: String, info: Dictionary) -> void:
	var img := Image.load_from_file("%s/stereo_%s.png" % [_dir, shot])
	if img == null:
		print("measure %s: no picture" % shot)
		return
	img.convert(Image.FORMAT_L8)
	var data := img.get_data()
	var width := img.get_width()
	var left := Rect2i(int(info["left"][0]), int(info["left"][1]), int(info["left"][2]), int(info["left"][3]))
	var right := Rect2i(int(info["right"][0]), int(info["right"][1]), int(info["right"][2]), int(info["right"][3]))
	var budget_px := float(info["budget"]) * left.size.x
	print("measure %s: halves %d x %d, budget %.2f %% = %.2f px for infinity, eyes %.3f m apart, fov %.1f" % [
			shot, left.size.x, left.size.y, float(info["budget"]) * 100.0, budget_px, float(info["separation"]), float(info["fov"])])
	var hx := maxi(12, int(round(left.size.x * 0.022)))
	var hy := 16
	var reach := int(ceil(left.size.x * 0.045))
	for f: Dictionary in info["features"]:
		var cx := int(round(float(f["lx"])))
		var cy := int(round(float(f["ly"])))
		var predicted := float(f["rx"]) - float(f["lx"])
		var where := "%-30s z %7.1f m  predicted %+6.2f px" % [str(f["name"]), minf(float(f["z"]), 99999.0), predicted]
		if cx - hx - reach < 0 or cx + hx + reach >= left.size.x or cy - hy < 0 or cy + hy >= left.size.y:
			print("  %s  (too close to the edge of the picture, or outside it)" % where)
			continue
		# the patch of the left half, and how much there is to see in it
		var patch := PackedFloat32Array()
		var mean := 0.0
		for y in range(cy - hy, cy + hy + 1):
			var row := (left.position.y + y) * width + left.position.x
			for x in range(cx - hx, cx + hx + 1):
				var v := float(data[row + x])
				patch.append(v)
				mean += v
		mean /= patch.size()
		var contrast := 0.0
		for v in patch:
			contrast += absf(v - mean)
		contrast /= patch.size()
		# the same patch looked for along the row in the right half
		var costs := PackedFloat32Array()
		var best := 0
		for d in range(-reach, reach + 1):
			var cost := 0.0
			var i := 0
			for y in range(cy - hy, cy + hy + 1):
				var row := (right.position.y + y) * width + right.position.x + d
				for x in range(cx - hx, cx + hx + 1):
					cost += absf(float(data[row + x]) - patch[i])
					i += 1
			costs.append(cost / patch.size())
			if costs[costs.size() - 1] < costs[best]:
				best = costs.size() - 1
		var measured := float(best - reach)
		if best > 0 and best < costs.size() - 1:
			var curve := costs[best - 1] - 2.0 * costs[best] + costs[best + 1]
			if curve > 1.0e-6:
				measured += 0.5 * (costs[best - 1] - costs[best + 1]) / curve
		var note := ""
		if contrast < 4.0:
			note = "  (little to see in the patch)"
		elif costs[best] > contrast * 0.6:
			note = "  (poor match: hidden in one eye, or something nearer in front)"
		print("  %s  measured %+6.2f px  off by %+5.2f%s" % [where, measured, measured - predicted, note])


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

# Starts the race and brings it to the Grid Straight, running.
func _to_moment() -> void:
	_main.call(&"start_race")
	_forward_until(func() -> bool: return _race.state == RaceManager.State.RACING, 8.0)
	_forward_until(func() -> bool: return _player.progress >= MOMENT_S, 30.0)
	await _live(0.5)


# Holds the race and the camera exactly where they are (effects keep animating).
func _freeze(on: bool) -> void:
	_race.auto_tick = not on
	_camera.auto_update = not on


# Nothing in the picture moves by itself: shader TIME stands still and the karts stop
# animating (flames, sparks, the idle bob), so two frames of one view are one picture.
func _still(on: bool) -> void:
	Engine.time_scale = 0.0 if on else 1.0
	for k: Kart in _race.karts:
		k.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


# A real key press and release through the input system (physical key).
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)


# Simulate without rendering until cond() is true (at most max_seconds of race time).
func _forward_until(cond: Callable, max_seconds: float, with_visuals: bool = true) -> void:
	for _i in int(round(max_seconds * 120.0)):
		if cond.call():
			break
		_race.tick(DT)
		_hud.advance(DT)
		if with_visuals:
			_player.update_visuals(DT)
			_camera.update(DT)


func _live(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _live_until(cond: Callable, max_seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(max_seconds * 1000.0)
	while Time.get_ticks_msec() < until and not cond.call():
		await get_tree().process_frame


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


# with_points: also note where the eye cameras put each feature, for the measurement
# (not for a frame with a card over the world).
func _shoot(shot: String, with_points: bool = false) -> Image:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/stereo_%s.png" % [_dir, shot])
	var what := "mono"
	if _rig.is_active():
		what = "%s, each eye %s, depth %.1f" % ["FULL" if _rig.mode == StereoRig.Mode.FULL else "HALF", str(_rig.eye_size()), _rig.depth]
		if with_points:
			_note_points(shot)
	print("shot stereo_%s.png  %s  %s  s=%.0f state %d" % [shot, str(img.get_size()), what, _player.s, int(_race.state)])
	return img
