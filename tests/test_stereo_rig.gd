extends SceneTree
## The side-by-side stereo rig (core/stereo_rig.gd) on the real main scene, headless:
## res://main.tscn as shipped, a StereoRig added and set up the way main.gd does it.
##
##   - geometry, by numbers through the eye cameras' own projection: parallel axes, the
##     eyes side by side on the source camera's right axis, a point at `convergence`
##     on the same pixel in both eyes, a point very far away further right in the right
##     eye by exactly the budget (0.7 / 1.3 / 2.0 % of the picture's width at depth
##     0 / 0.5 / 1, at fov 72 and 87, in FULL and in HALF), a point at half the
##     convergence distance as far the other way, no vertical disparity anywhere;
##   - swap_eyes exchanges the pictures, not the cameras;
##   - eye sizes, aspects and places on the window for 3840x1080, 1920x1080 and 1600x900
##     in FULL and HALF, and the HUD's layout for one eye (units, safe rect, real pixels),
##     also after the window changed size with the rig on;
##   - the eyes are where the source camera is after every frame: racing, paused (the
##     source moved by hand) and on the title;
##   - OFF puts everything back: a snapshot of the tree before the rig is switched on
##     equals the one after, over 20 switches on the title, in the countdown, racing,
##     paused and on the results card, with no viewport, camera or node left over;
##   - a HUD node with an input callback still gets its keys while the HUD is in the
##     rig's viewport, and taking the game down with the rig on gives the window its
##     3D back.
##
## Headless has no renderer: nothing here says what the pictures look like, and the
## RenderingServer.frame_pre_draw signal (the rig's second, later copy of the camera)
## never fires. tests/shot_stereo.tscn covers both in a window.

const DT := 1.0 / 120.0
const S := RaceManager.State
const M := StereoRig.Mode
const BUDGETS := {0.0: 0.007, 0.5: 0.013, 1.0: 0.020}       ## depth -> disparity of infinity / picture width
const LIMIT := 0.022                                        ## the eyes would have to turn outward beyond this

## A HUD node that listens for keys, as a menu card might.
class KeyProbe extends Node:
	var keys: int = 0

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventKey and event.is_pressed():
			keys += 1


var _fails: PackedStringArray = PackedStringArray()
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _camera: ChaseCamera
var _rig: StereoRig


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 40:
		_fails.append(msg)


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)


func _forward_until(cond: Callable, max_seconds: float) -> void:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return
		_race.tick(DT)
		_hud.advance(DT)


func _run() -> void:
	await process_frame
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	root.size = Vector2i(3840, 1080)                 # the glasses in their 3D mode
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(3)
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_camera = _main.get("camera")
	_main.set("results_delay", 0.05)
	_audio.wait_until_ready()

	# ---- set up and OFF: nothing changes ------------------------------------------------
	_rig = StereoRig.new()
	_rig.name = "Stereo"
	_main.add_child(_rig)
	await _frames(2)
	var before := _snapshot(false)
	_rig.setup(_camera, _hud)
	await _frames(2)
	_same(before, _snapshot(false), "setup() with the rig OFF")
	_check(not _rig.is_active() and _rig.get_child_count() == 0 and not _rig.is_processing() and not _rig.is_processing_unhandled_input(),
			"OFF: the rig is not idle (active %s, %d children, processing %s)" % [str(_rig.is_active()), _rig.get_child_count(), str(_rig.is_processing())])
	_check(_rig.eye_size() == Vector2i(3840, 1080), "OFF: eye_size() is %s, want the window's 3840x1080" % str(_rig.eye_size()))
	# (main never pauses, so a rig that inherited its process mode would pass the paused checks below)
	_check(_rig.process_mode == Node.PROCESS_MODE_ALWAYS, "the rig would stand still under a parent that pauses")
	_check(_rig.eye_camera(0) == null and _rig.separation() == 0.0 and _rig.eye_rect(0) == Rect2i(), "OFF: the rig still reports eyes")

	# ---- FULL on the title: what exists -------------------------------------------------
	_rig.mode = M.FULL
	_check(_rig.is_active(), "FULL: is_active() is false right after the mode was set")
	await _frames(2)
	_check_structure("FULL")
	_check(_camera.current and root.get_camera_3d() == _camera, "FULL: the source camera is no longer the window's current camera")
	_check(root.disable_3d, "FULL: the window still draws the world itself, a third time")
	var on := _snapshot(false)                       # FULL at 3840x1080: what every later switch to FULL must give again
	await _switches("title", [M.OFF, M.HALF, M.OFF, M.FULL], on)

	# ---- geometry ---------------------------------------------------------------------------
	_camera.auto_update = false                      # the camera stands still while it is measured
	for mode: int in [M.FULL, M.HALF]:
		_rig.mode = mode
		for fov: float in [72.0, 87.0]:
			_camera.fov = fov
			for depth: float in BUDGETS:
				_rig.depth = depth
				await _frames(2)
				_check_geometry("%s, fov %.0f, depth %.1f" % ["FULL" if mode == M.FULL else "HALF", fov, depth], BUDGETS[depth])
	# another convergence distance, and a source camera that keeps its width
	_rig.mode = M.FULL
	_rig.depth = 0.5
	_rig.convergence = 11.0
	await _frames(2)
	_check_geometry("convergence 11 m", 0.013)
	_rig.convergence = 6.5
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	await _frames(2)
	_check_geometry("source camera KEEP_WIDTH", 0.013)
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.fov = 72.0
	# the budget over the whole range of the setting
	var last := 0.0
	for i in 101:
		_rig.depth = i / 100.0
		var b := _rig.budget()
		_check(b > last and b <= LIMIT, "depth %.2f: budget %.4f is not above the one before or beyond the %.1f %% limit" % [i / 100.0, b, LIMIT * 100.0])
		last = b
	_rig.depth = 7.0
	_check(_rig.depth == 1.0 and _rig.budget() <= LIMIT, "depth 7 was not clamped to 1 (%.2f)" % _rig.depth)
	_rig.depth = -3.0
	_check(_rig.depth == 0.0, "depth -3 was not clamped to 0 (%.2f)" % _rig.depth)
	_rig.depth = 0.5
	await _frames(2)

	# ---- swap_eyes: the pictures change places, the cameras do not ------------------------------
	var left_eye := _rig.get_node("EyeL") as SubViewport
	var right_eye := _rig.get_node("EyeR") as SubViewport
	var out_left := _rig.get_node("Out/Left") as TextureRect
	var out_right := _rig.get_node("Out/Right") as TextureRect
	_check(out_left.texture == left_eye.get_texture() and out_right.texture == right_eye.get_texture(), "the left half does not show the left eye")
	_check(_rig.eye_rect(0).position.x == 0 and _rig.eye_rect(1).position.x == 1920, "eye_rect: left eye %s, right eye %s" % [str(_rig.eye_rect(0)), str(_rig.eye_rect(1))])
	var cam_places: Array[Vector3] = [_rig.eye_camera(0).global_position, _rig.eye_camera(1).global_position]
	_rig.swap_eyes = true
	await _frames(2)
	_check(out_left.texture == right_eye.get_texture() and out_right.texture == left_eye.get_texture(), "swap_eyes: the halves did not exchange their pictures")
	_check(_rig.eye_rect(0).position.x == 1920 and _rig.eye_rect(1).position.x == 0, "swap_eyes: eye_rect did not follow")
	_check(_rig.eye_camera(0).global_position.is_equal_approx(cam_places[0]) and _rig.eye_camera(1).global_position.is_equal_approx(cam_places[1]),
			"swap_eyes moved the cameras")
	_check_geometry("swap_eyes", 0.013)
	_check((_rig.get_node("HudOut/Left") as TextureRect).texture == (_rig.get_node("HudOut/Right") as TextureRect).texture, "swap_eyes: the HUD is no longer the same picture in both halves")
	_rig.swap_eyes = false
	await _frames(2)
	_check(out_left.texture == left_eye.get_texture(), "swap_eyes off: the left half does not show the left eye again")

	# ---- sizes, places and the HUD's layout ------------------------------------------------------
	# window -> [FULL eye, FULL HUD units, HALF eye, HALF HUD units]
	var sizes := {
		Vector2i(3840, 1080): [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(3840, 1080), Vector2i(3200, 900)],
		Vector2i(1920, 1080): [Vector2i(960, 1080), Vector2i(1600, 1800), Vector2i(1920, 1080), Vector2i(1600, 900)],
		Vector2i(1600, 900): [Vector2i(800, 900), Vector2i(1600, 1800), Vector2i(1600, 900), Vector2i(1600, 900)],
	}
	for window: Vector2i in sizes:
		root.size = window
		for mode: int in [M.FULL, M.HALF]:
			_rig.mode = mode
			await _frames(3)
			var k := 0 if mode == M.FULL else 2
			_check_sizes("%s in %dx%d" % ["FULL" if mode == M.FULL else "HALF", window.x, window.y], window, sizes[window][k], sizes[window][k + 1])
	# the window changes size while the rig is on (a resize, a fullscreen switch):
	# nothing but the window's own size_changed signal tells the rig
	root.size = Vector2i(2560, 720)
	await _frames(3)
	_check_sizes("HALF, window resized to 2560x720", Vector2i(2560, 720), Vector2i(2560, 720), Vector2i(3200, 900))
	_rig.mode = M.FULL
	root.size = Vector2i(1280, 800)
	await _frames(3)
	_check_sizes("FULL, window resized to 1280x800", Vector2i(1280, 800), Vector2i(640, 800), Vector2i(1600, 2000))
	_check_geometry("FULL, window resized to 1280x800", 0.013)
	# AUTO takes the layout from the window's shape, and again when the shape changes: a
	# 32:9 display holds two whole pictures (FULL); a 16:9 one is stretched over both eyes
	# by the glasses, so each half has to be squeezed (HALF). FULL there is the picture
	# that looks stretched to twice its width.
	_rig.mode = M.AUTO
	for window: Vector2i in sizes:
		root.size = window
		await _frames(3)
		var wide := window.x >= 2.7 * window.y
		var k := 0 if wide else 2
		_check(_rig.mode == M.AUTO and _rig.format() == (M.FULL if wide else M.HALF), "AUTO in %dx%d: format() is %d" % [window.x, window.y, _rig.format()])
		_check_sizes("AUTO in %dx%d" % [window.x, window.y], window, sizes[window][k], sizes[window][k + 1])
	_check_geometry("AUTO, back at 1600x900", 0.013)
	root.size = Vector2i(3840, 1080)
	_rig.mode = M.OFF
	await _frames(2)
	_camera.auto_update = true
	_same(before, _snapshot(false), "OFF after the geometry and size checks")

	# ---- the eyes are where the camera is, frame by frame ------------------------------------------
	_rig.mode = M.FULL
	await _frames(2)
	await _check_follows("title (attract camera)", 12, true)
	_key(KEY_ENTER)
	await _frames(3)
	_check(_race.state == S.COUNTDOWN, "Enter did not start the countdown with the rig on (state %d)" % _race.state)
	_race.total_laps = 1
	await _switches("countdown", [M.HALF, M.OFF, M.FULL, M.OFF], on)
	_rig.mode = M.FULL
	_forward_until(func() -> bool: return _race.state == S.RACING and _player.s > 60.0 and _player.lap >= 1, 20.0)
	await _frames(3)
	await _check_follows("racing", 30, true)
	# the boost kick: the eyes take the source camera's field of view of the same frame
	_camera.auto_update = false
	_camera.fov = 81.0
	await _frames(2)
	_check_geometry("racing, fov 81 (boost kick)", 0.013)
	_camera.auto_update = true
	await _switches("racing", [M.OFF, M.FULL, M.HALF, M.OFF], on)
	_rig.mode = M.FULL

	# paused: the world stands still, the rig does not
	_key(KEY_P)
	await _frames(3)
	_check(_race.paused and paused, "P did not pause with the rig on")
	_camera.global_transform = _camera.global_transform.translated_local(Vector3(2.0, 1.0, -3.0)).rotated_local(Vector3.UP, 0.2)
	await _frames(2)
	await _check_follows("paused, camera moved by hand", 3, false)
	await _switches("paused", [M.OFF, M.HALF, M.OFF, M.FULL], on)
	_check(_hud.is_pause_visible() and _hud.get_viewport() == _rig.get_node("HudView"), "paused: the pause card is not in the rig's HUD viewport")

	# a HUD node with an input callback is not deaf in there
	var probe := KeyProbe.new()
	probe.process_mode = Node.PROCESS_MODE_ALWAYS
	_hud.add_child(probe)
	_key(KEY_F9)
	await _frames(3)
	_check(probe.keys == 1, "FULL: a HUD node got %d of 1 key presses" % probe.keys)
	_rig.mode = M.OFF
	_key(KEY_F9)
	await _frames(3)
	_check(probe.keys == 2, "OFF: a HUD node got %d of 2 key presses" % probe.keys)
	probe.free()
	_rig.mode = M.FULL
	_key(KEY_P)
	await _frames(3)
	_check(not _race.paused and not paused, "P did not resume with the rig on")

	# to the finish: the results card
	_forward_until(func() -> bool: return _player.finished, 200.0)
	_check(_player.finished, "the one-lap race did not finish")
	for _i in 60:
		await process_frame
		if _hud.is_results_visible():
			break
	_check(_hud.is_results_visible(), "the results card did not come up")
	await _switches("results", [M.HALF, M.OFF, M.FULL, M.OFF], on)
	_check(_switch_count == 20, "%d mode switches were made, the test wants 20" % _switch_count)

	# ---- OFF for good: everything as it was before the rig was ever on -----------------------------
	_key(KEY_ESCAPE)                                 # results -> title
	await _frames(3)
	_check(_race.state == S.TITLE, "Esc on the results did not return to the title (state %d)" % _race.state)
	_rig.mode = M.OFF
	await _frames(2)
	_same(before, _snapshot(false), "OFF at the end")

	# ---- the game is taken down with the rig on ------------------------------------------------------
	_rig.mode = M.HALF
	await _frames(2)
	_check(root.disable_3d, "HALF: the window still draws the world itself")
	_finish()


# ---------------------------------------------------------------------------
# checks
# ---------------------------------------------------------------------------

# What the rig owns while it is on, and where the HUD is.
func _check_structure(tag: String) -> void:
	var names: Array = []
	for c in _rig.get_children():
		names.append("%s:%s" % [c.name, c.get_class()])
	_check(str(names) == str(["EyeL:SubViewport", "EyeR:SubViewport", "HudView:SubViewport", "Out:CanvasLayer", "HudOut:CanvasLayer"]),
			"%s: the rig's children are %s" % [tag, str(names)])
	if _rig.get_child_count() != 5:
		return
	var hud_view := _rig.get_node("HudView") as SubViewport
	_check(_hud.get_parent() == hud_view and _hud.get_viewport() == hud_view, "%s: the HUD is not in the rig's HUD viewport" % tag)
	_check(hud_view.transparent_bg and hud_view.disable_3d, "%s: the HUD viewport is not a transparent 2D picture" % tag)
	for i in 2:
		var view := _rig.get_child(i) as SubViewport
		_check(view.find_world_3d() == _camera.get_world_3d(), "%s: %s does not show the game's world" % [tag, view.name])
		_check(view.msaa_3d == root.msaa_3d and view.msaa_3d == Viewport.MSAA_4X, "%s: %s has MSAA %d, the window %d (4x = %d)" % [tag, view.name, view.msaa_3d, root.msaa_3d, Viewport.MSAA_4X])
		_check(view.get_camera_3d() == _rig.eye_camera(i) and not view.transparent_bg and not view.disable_3d, "%s: %s does not draw its eye camera" % [tag, view.name])
		_check(view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "%s: %s is not drawn every frame" % [tag, view.name])
		_check(_rig.eye_camera(i).cull_mask == _camera.cull_mask, "%s: eye %d does not see the layers the source camera sees" % [tag, i])
	var hud_mat := (_rig.get_node("HudOut/Left") as TextureRect).material as CanvasItemMaterial
	_check(hud_mat != null and hud_mat.blend_mode == CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA, "%s: the HUD's picture is not blended as premultiplied alpha" % tag)
	_check((_rig.get_node("HudOut") as CanvasLayer).layer == _hud.layer and (_rig.get_node("Out") as CanvasLayer).layer < 0,
			"%s: the output layers are not under / on the HUD's layer" % tag)


# Everything about the two eye cameras that can be said in numbers, for the source
# camera as it stands. `budget` is what the test expects (its own number).
func _check_geometry(tag: String, budget: float) -> void:
	var l := _rig.eye_camera(0)
	var r := _rig.eye_camera(1)
	var eye := Vector2(_rig.eye_size())
	var src := _camera.global_transform
	var right := src.basis.x.normalized()
	_check(absf(_rig.budget() - budget) < 1.0e-6, "%s: budget() is %.4f, want %.4f" % [tag, _rig.budget(), budget])
	# parallel axes, no toe-in: both eyes look exactly where the source camera looks
	_check(l.global_transform.basis.is_equal_approx(src.basis) and r.global_transform.basis.is_equal_approx(src.basis),
			"%s: an eye is turned against the source camera" % tag)
	# side by side on its right axis, the left eye on the left, the source in the middle
	var sep := (r.global_position - l.global_position).dot(right)
	_check((l.global_position - src.origin).distance_to(right * (-0.5 * sep)) < 2.0e-3 and (r.global_position - src.origin).distance_to(right * (0.5 * sep)) < 2.0e-3,
			"%s: the eyes are not either side of the source camera on its right axis" % tag)
	var tan_v := tan(deg_to_rad(_camera.fov) * 0.5)
	var tan_h := tan_v * eye.x / eye.y
	if _camera.keep_aspect == Camera3D.KEEP_WIDTH:
		tan_h = tan_v
		tan_v = tan_h * eye.y / eye.x
	var want_sep := budget * _rig.convergence * 2.0 * tan_h
	_check(absf(sep - want_sep) < 1.0e-3 and absf(_rig.separation() - want_sep) < 1.0e-5,
			"%s: the eyes are %.4f m apart (separation() %.4f), want budget x convergence x 2 tan(hfov / 2) = %.4f" % [tag, sep, _rig.separation(), want_sep])
	_check(is_equal_approx(l.near, _camera.near) and is_equal_approx(l.far, _camera.far) and is_equal_approx(r.near, _camera.near) and is_equal_approx(r.far, _camera.far),
			"%s: near / far of the eyes differ from the source camera's" % tag)
	_check(l.projection == Camera3D.PROJECTION_FRUSTUM and r.projection == Camera3D.PROJECTION_FRUSTUM and l.frustum_offset.x > 0.0 and r.frustum_offset.x < 0.0,
			"%s: the eyes do not have off-axis frustums shifted towards each other" % tag)
	# points, by the eye cameras' own projection. `at` is where in the picture (-1..1).
	var c := _rig.convergence
	var worst := 0.0
	for at: Vector2 in [Vector2.ZERO, Vector2(0.6, 0.3), Vector2(-0.8, -0.5), Vector2(0.9, 0.7)]:
		# [metres ahead, disparity wanted as a fraction of the picture's width]
		for want: Array in [[c, 0.0], [c * 0.5, -budget], [1.0e5, budget * (1.0 - c / 1.0e5)], [c * 4.0, budget * 0.75]]:
			var z: float = want[0]
			var p := src * Vector3(at.x * z * tan_h, at.y * z * tan_v, -z)
			var a := l.unproject_position(p)
			var b := r.unproject_position(p)
			var disparity := (b.x - a.x) / eye.x
			worst = maxf(worst, absf(disparity - float(want[1])))
			_check(absf(disparity - float(want[1])) < 1.0e-4, "%s: a point %.1f m ahead at %s has a disparity of %+.4f %% of the width, want %+.4f %%" % [
					tag, z, str(at), disparity * 100.0, float(want[1]) * 100.0])
			_check(absf(b.y - a.y) < 0.05, "%s: a point %.1f m ahead at %s is %.3f px higher in one eye" % [tag, z, str(at), b.y - a.y])
			# the two eyes frame what one camera of this field of view frames
			var middle := (a + b) * 0.5
			var mono := Vector2((at.x * 0.5 + 0.5) * eye.x, (-at.y * 0.5 + 0.5) * eye.y)
			_check(middle.distance_to(mono) < 0.3, "%s: a point at %s of the picture lands at %s between the eyes, want %s" % [tag, str(at), str(middle), str(mono)])
	# sign, said once more in pixels: what is far away sits further RIGHT in the right eye
	var far := src * Vector3(0.0, 0.0, -1.0e5)
	_check(r.unproject_position(far).x > l.unproject_position(far).x + 0.006 * eye.x, "%s: a far point is not further right in the right eye's picture" % tag)
	print("geometry %-34s eye %4.0fx%-4.0f  %.3f m apart  infinity %+.2f %% = %+.2f px  worst error %.5f %%" % [
			tag, eye.x, eye.y, sep, budget * 100.0, budget * eye.x, worst * 100.0])


# Where a control really is on the window, in pixels.
static func _window_rect(c: Control) -> Rect2:
	return (c.get_viewport_transform() * c.get_global_transform()) * Rect2(Vector2.ZERO, c.size)


func _check_sizes(tag: String, window: Vector2i, eye: Vector2i, units: Vector2i) -> void:
	_check(_rig.eye_size() == eye, "%s: eye_size() is %s, want %s" % [tag, str(_rig.eye_size()), str(eye)])
	var half := Rect2(0.0, 0.0, window.x / 2.0, window.y)
	var hud_view := _rig.get_node("HudView") as SubViewport
	for i in 2:
		var view := _rig.get_node("EyeL" if i == 0 else "EyeR") as SubViewport
		_check(view.size == eye, "%s: %s renders %s, want %s" % [tag, view.name, str(view.size), str(eye)])
		var place := Rect2(half.size.x * i, 0.0, half.size.x, half.size.y)
		for layer_name: String in ["Out", "HudOut"]:
			var picture := _rig.get_node("%s/%s" % [layer_name, "Left" if i == 0 else "Right"]) as TextureRect
			var shown := _window_rect(picture)
			_check(shown.position.distance_to(place.position) < 0.01 and shown.size.distance_to(place.size) < 0.01,
					"%s: %s/%s is shown at %s of the window, want %s" % [tag, layer_name, picture.name, str(shown), str(place)])
			# pixel for pixel in FULL; two pixels into one in HALF
			var want_filter := CanvasItem.TEXTURE_FILTER_NEAREST if eye.x == window.x / 2 else CanvasItem.TEXTURE_FILTER_LINEAR
			_check(picture.texture_filter == want_filter, "%s: %s/%s has texture filter %d, want %d" % [tag, layer_name, picture.name, picture.texture_filter, want_filter])
		_check(Rect2(_rig.eye_rect(i)) == place, "%s: eye_rect(%d) is %s, want %s" % [tag, i, str(_rig.eye_rect(i)), str(place)])
		# the eye camera's picture has the eye's aspect (a point at the edge of the field of view lands on the edge)
		var cam := _rig.eye_camera(i)
		var tan_h := tan(deg_to_rad(_camera.fov) * 0.5) * eye.x / eye.y
		var edge := cam.unproject_position(_camera.global_transform * Vector3(_rig.convergence * tan_h, 0.0, -_rig.convergence))
		_check(absf(edge.x - eye.x) < 0.5 and absf(edge.y - eye.y * 0.5) < 0.5, "%s: the right edge of the field of view lands at %s in eye %d, want (%d, %d)" % [tag, str(edge), i, eye.x, eye.y / 2])
	# the HUD: one eye's real pixels, laid out in the units a window of that shape would have
	_check(hud_view.size == eye, "%s: the HUD is rendered at %s, want the eye's %s" % [tag, str(hud_view.size), str(eye)])
	_check(hud_view.size_2d_override == units, "%s: the HUD's canvas is %s units, want %s" % [tag, str(hud_view.size_2d_override), str(units)])
	var scale := hud_view.get_final_transform().get_scale()
	_check((scale * Vector2(units)).distance_to(Vector2(eye)) < 1.5, "%s: the HUD's canvas times its scale %s does not fill the eye" % [tag, str(scale)])
	_check(absf(scale.x - scale.y) < 0.002, "%s: the HUD is drawn with unequal scales %s" % [tag, str(scale)])
	_check(absf(hud_view.get_oversampling() - scale.x) < 0.002, "%s: lettering is rasterised for a scale of %.3f, the HUD is drawn at %.3f" % [tag, hud_view.get_oversampling(), scale.x])
	var layers := 0
	for child in _hud.get_children():
		var layer := child as HudLayer
		if layer == null:
			continue
		layers += 1
		_check(layer.size.distance_to(Vector2(units)) < 0.5, "%s: HUD layer %d is %s, want %s" % [tag, layer.get_index(), str(layer.size), str(units)])
		_check(layer.layout(), "%s: HUD layer %d has nothing to draw on" % [tag, layer.get_index()])
		_check(layer.w >= 1599.5 and layer.h >= 899.5, "%s: HUD units are %.0f x %.0f, less than 1600 x 900" % [tag, layer.w, layer.h])
		_check(absf(layer.w * layer.u - units.x) < 0.5 and absf(layer.h * layer.u - units.y) < 0.5, "%s: the HUD's units do not fill one eye's canvas" % tag)
		_check(layer.x0 >= 27.9 and layer.x1 <= layer.w - 27.9 and layer.y0 >= 27.9 and layer.y1 <= layer.h - 27.9 and layer.x1 - layer.x0 > 1000.0,
				"%s: the safe rect %.0f..%.0f x %.0f..%.0f is not inside one eye's %.0f x %.0f" % [tag, layer.x0, layer.x1, layer.y0, layer.y1, layer.w, layer.h])
		_check((layer.x1 - layer.x0 + 56.0) / layer.h <= 2.001, "%s: the gauges spread wider than 2:1" % tag)
	_check(layers >= 5, "%s: only %d HUD layers found under the HUD" % [tag, layers])
	print("sizes %-18s eye %4dx%-4d aspect %.3f  HUD %4dx%-4d units at %.3f px per unit" % [tag, eye.x, eye.y, float(eye.x) / eye.y, units.x, units.y, scale.x])


# After a frame the eyes are where the source camera is. The test wakes up at the start
# of a frame, when nothing has moved since the frame before was drawn.
func _check_follows(tag: String, frames: int, must_move: bool) -> void:
	var moved := 0.0
	var last := _camera.global_position
	var worst := 0.0
	for _i in frames:
		if must_move:
			_race.tick(DT)                   # headless frames are short: make sure the karts get somewhere
		await process_frame
		var src := _camera.global_transform
		var l := _rig.eye_camera(0).global_transform
		var r := _rig.eye_camera(1).global_transform
		worst = maxf(worst, ((l.origin + r.origin) * 0.5).distance_to(src.origin))
		_check(l.basis.is_equal_approx(src.basis) and r.basis.is_equal_approx(src.basis), "%s: the eyes look another way than the source camera" % tag)
		moved += src.origin.distance_to(last)
		last = src.origin
	_check(worst < 2.0e-3, "%s: the eyes were up to %.3f m from the source camera after a frame" % [tag, worst])
	_check(not must_move or moved > 0.3, "%s: the source camera only moved %.2f m in %d frames, nothing was tested" % [tag, moved, frames])
	print("follows %-30s camera moved %6.2f m over %2d frames, eyes at most %.5f m off" % [tag, moved, frames, worst])


var _switch_count: int = 0

# A burst of mode switches, some with frames in between and some without; every time
# the rig is OFF the tree must be as it was before the burst, and in FULL it must be
# as `on` says (taken on the title, the first time the rig was on).
func _switches(tag: String, modes: Array, on: PackedStringArray) -> void:
	var start_mode := _rig.mode
	_rig.mode = M.OFF
	await _frames(1)
	var off := _snapshot(true)
	_rig.mode = start_mode
	for i in modes.size():
		_rig.mode = modes[i]
		_switch_count += 1
		if i % 2 == 0:
			await _frames(2)
		if _rig.mode == M.OFF:
			_same(off, _snapshot(true), "%s, switch %d to OFF" % [tag, i + 1])
		else:
			_check(_rig.is_active() and _hud.get_viewport() == _rig.get_node("HudView"), "%s, switch %d: the rig is not on" % [tag, i + 1])
			if _rig.mode == M.FULL:
				_same(on, _snapshot(false), "%s, switch %d to FULL" % [tag, i + 1])
	await _frames(2)
	print("switches %-10s %d switches, %d in all" % [tag, modes.size(), _switch_count])


# ---------------------------------------------------------------------------
# snapshots
# ---------------------------------------------------------------------------

# The nodes and properties the rig touches or could leave behind: every child of
# main, every viewport, camera, canvas layer and control anywhere (of the HUD its
# layers; the parts a layer makes for itself the first time it shows come and go with
# the game), the window's own state and the signal connections. count_nodes: also how
# many nodes exist at all, for two snapshots of the same moment of the game.
func _snapshot(count_nodes: bool) -> PackedStringArray:
	var out := PackedStringArray()
	for c in _main.get_children():
		out.append("main child %d: %s (%s)" % [c.get_index(), c.name, c.get_class()])
	_walk(root, out)
	out.append("window: disable_3d %s, size %s, canvas %s, camera %s" % [str(root.disable_3d), str(root.size), str(root.get_visible_rect().size), str(root.get_path_to(root.get_camera_3d()))])
	out.append("hud: parent %s, index %d, viewport %s, layer %d, visible %s" % [str(root.get_path_to(_hud.get_parent())), _hud.get_index(), str(_hud.get_viewport().name), _hud.layer, str(_hud.visible)])
	out.append("rig: active %s, %d children, processing %s, input %s, eye %s" % [str(_rig.is_active()), _rig.get_child_count(), str(_rig.is_processing()), str(_rig.is_processing_unhandled_input()), str(_rig.eye_size())])
	out.append("the rig listens to: window size_changed %d, frame_pre_draw %d" % [_listeners(root.size_changed), _listeners(RenderingServer.frame_pre_draw)])
	out.append("orphan nodes: %d" % int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)))
	if count_nodes:
		out.append("nodes in the tree: %d" % get_node_count())
	return out


# How many of a signal's connections lead to the rig. (Others use these signals too:
# the karts' CPUParticles3D connect to frame_pre_draw while they emit.)
func _listeners(sig: Signal) -> int:
	var n := 0
	for c: Dictionary in sig.get_connections():
		if (c["callable"] as Callable).get_object() == _rig:
			n += 1
	return n


func _walk(node: Node, out: PackedStringArray) -> void:
	var line := ""
	if node is Viewport:
		var v := node as Viewport
		line = "viewport, disable_3d %s, size %s" % [str(v.disable_3d), str(v.get_visible_rect().size)]
	elif node is Camera3D:
		line = "camera, current %s" % str((node as Camera3D).current)
	elif node is CanvasLayer:
		line = "canvas layer %d" % (node as CanvasLayer).layer
	elif node is Control:
		line = "control, size %s at %s" % [str((node as Control).size), str((node as Control).position)]
	if not line.is_empty():
		out.append("%s [%d]: %s" % [str(root.get_path_to(node)), node.get_index(), line])
	if node is HudLayer:
		return
	for c in node.get_children():
		_walk(c, out)


func _same(want: PackedStringArray, got: PackedStringArray, tag: String) -> void:
	if want == got:
		return
	var lines := 0
	for i in maxi(want.size(), got.size()):
		var a := want[i] if i < want.size() else "(nothing)"
		var b := got[i] if i < got.size() else "(nothing)"
		if a != b and lines < 4:
			lines += 1
			_check(false, "%s: the tree is not as it was: '%s' is now '%s'" % [tag, a, b])


func _finish() -> void:
	if _audio != null:
		await _audio.shutdown()
	if _main != null:
		_main.queue_free()               # with the rig on
	await process_frame
	await process_frame
	_check(not root.disable_3d, "the game was taken down with the rig on and the window is left without 3D")
	_check(root.get_child_count() == 0, "%d nodes are left under the window" % root.get_child_count())
	if _fails.is_empty():
		print("TEST stereo_rig: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST stereo_rig: FAIL %d checks" % _fails.size())
		quit(1)
