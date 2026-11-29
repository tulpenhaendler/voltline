extends Node
## Windowed screenshots of the title screen's track selector (never run by tools/test.sh).
## A small second level (tests/fake_level_layout.gd) is registered before the real main
## scene is made, so the selector is there whatever levels the game has.
##
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1920x1080 \
##       --position 40,40 res://tests/shot_race_levels.tscn
##
## Saves levels_<pad|keys>_<nn>_<name>.png: the title card on the first level, then on
## every other level in turn (one step of the selector each, the last being the test
## level), then back on the first. About 10 s.
##   SHOT_PAD=0      keyboard prompts and key presses (default: a gamepad)
##   SHOT_LEVELS=1   do not register the test level: the title card as the game has it
##                   (with a single level: no selector)

const MainScene := preload("res://main.tscn")
const FakeLayout := preload("res://tests/fake_level_layout.gd")
const PAD := 0

var _dir: String
var _pad_mode: bool = true
var _main: Node
var _hud: Hud
var _shot_no: int = 0


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_pad_mode = OS.get_environment("SHOT_PAD") != "0"
	if OS.get_environment("SHOT_LEVELS") != "1":
		LevelCatalog.register(FakeLayout.ID, {"layout": FakeLayout})
	if OS.get_environment("VOLTLINE_AUTOPILOT").is_empty():
		OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	# not the player's run: it starts from the default settings and saves none
	if OS.get_environment(GameSettings.ENV).is_empty():
		OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)
	_main = MainScene.instantiate()
	add_child(_main)
	_hud = _main.get("hud")
	_run.call_deferred()


func _run() -> void:
	await _wait_frames(2)
	if _pad_mode:
		# a stick flick: the prompts switch to the pad, nothing else happens
		_axis(JOY_AXIS_LEFT_X, 0.9)
		_axis(JOY_AXIS_LEFT_X, 0.0)
	else:
		_key(KEY_F13)
	await _wait_frames(2)
	var count := LevelCatalog.ids().size()
	print("levels: %s, pad_mode=%s, canvas=%s" % [str(LevelCatalog.ids()), str(_hud.pad_mode), str(get_viewport().get_visible_rect().size)])
	await _live(1.5)
	await _shoot(String((_main.get("level") as Level).level_id))
	for _i in count - 1:
		var t0 := Time.get_ticks_msec()
		if _pad_mode:
			_pad(JOY_BUTTON_RIGHT_SHOULDER)
		else:
			_key(KEY_RIGHT)
		print("  the step to '%s' took %d ms" % [(_main.get("level") as Level).level_id, Time.get_ticks_msec() - t0])
		await _live(1.5)
		await _shoot(String((_main.get("level") as Level).level_id))
	if count > 1:
		if _pad_mode:
			_pad(JOY_BUTTON_DPAD_RIGHT)
		else:
			_key(KEY_D)
		await _live(1.0)
		await _shoot("%s_again" % String((_main.get("level") as Level).level_id))
	LevelCatalog.unregister(FakeLayout.ID)
	await _main.call(&"quit_game")


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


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


func _live(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _shoot(shot: String) -> void:
	_shot_no += 1
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/levels_%s_%02d_%s.png" % [_dir, "pad" if _pad_mode else "keys", _shot_no, shot]
	img.save_png(path)
	print("shot %s: title '%s', %d tracks" % [path.get_file(), _hud.track_title, _hud.track_count])
