extends SceneTree
## The settings: the GameSettings object and its file, and the settings menu on the real
## main scene, driven by synthetic gamepad events from controller slot 1 and by key
## events (as tests/test_race_gamepad.gd and tests/test_race_pad_drive.gd do).
##   - the file: defaults, round trip, one `changed` per real change; a missing, strange
##     or broken file gives the defaults (and no error line: tools/test.sh fails this
##     test on any ERROR: or WARNING: in its output); a headless run keeps its settings
##     in memory unless VOLTLINE_SETTINGS names a file
##   - the menu opens from the title and from the pause menu, on the pad (X) and on the
##     keyboard (O), and closes back to exactly where it was opened (B, Back, Start, Esc)
##   - every row changes and its effect is real: 3D SBS / 3D DEPTH / SWAP EYES reach the
##     StereoRig, SCREEN moves the window (pretend screens), FULLSCREEN asks the window,
##     DRIFT BUTTON reaches the PlayerDriver, the kart and the help texts, VIBRATION gates
##     the rumble, SOUND mutes; M and F stay in step with their rows
##   - dimmed rows are skipped; one stick flick is one step, a held stick runs on calmly
##   - nothing leaks while it is open: a seeded burst of every other button and key over
##     a paused race with a full Overdrive meter leaves the race exactly as it was
##   - the settings are written when the menu closes and are back in a second main built
##     on the same file, the 3D mode applied to the rig at the start; a corrupt file
##     starts a third main on the defaults
##   - the player's real user://settings.cfg is neither created nor changed
##
##   godot --headless --path . --script res://tests/test_race_settings.gd

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 1
const Cards := preload("res://ui/hud_cards.gd")

const SBS := 0            # rows of the menu, top to bottom
const DEPTH := 1
const SWAP := 2
const SCREEN := 3
const FULLSCREEN := 4
const DRIFT := 5
const VIBRATION := 6
const SOUND := 7

var _fails: PackedStringArray = PackedStringArray()
var _file: String                    # this run's settings file (VOLTLINE_SETTINGS)
var _real_file: String               # the player's own: must not be touched
var _real_before: String
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _track: TrackPath
var _settings: GameSettings
var _stereo: StereoRig
var _menu: SettingsMenu
var _window: GameWindow
var _driver: PlayerDriver
var _changes: Array[StringName] = []


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 60:
		_fails.append(msg)
		print("  FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


# ---------------------------------------------------------------------------
# input
# ---------------------------------------------------------------------------

func _button(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = button
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _tap(button: JoyButton) -> void:
	_button(button, true)
	_button(button, false)


func _axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _key_event(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _key(code: Key) -> void:
	_key_event(code, true)
	_key_event(code, false)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _ff(seconds: float) -> void:
	for _i in int(seconds * 120.0):
		_race.tick(DT)
		_hud.advance(DT)


func _until(cond: Callable, max_seconds: float) -> bool:
	for _i in int(max_seconds * 120.0):
		if cond.call():
			return true
		_race.tick(DT)
		_hud.advance(DT)
	return cond.call()


# ---------------------------------------------------------------------------
# what the game shows
# ---------------------------------------------------------------------------

func _open() -> bool:
	return bool(_main.get("settings_open"))


# What the settings card was given for a row: its value text, and whether it is dimmed.
func _value(row: int) -> String:
	return str((_hud.settings_rows[row] as Dictionary)["value"])


func _dimmed(row: int) -> bool:
	return not bool((_hud.settings_rows[row] as Dictionary)["enabled"])


func _sel() -> int:
	return _hud.settings_index


func _hint() -> String:
	return "  |  ".join(_hud.settings_hint)


# Moves the selection to a row with D-pad down (the menu is open).
func _goto(row: int) -> void:
	for _i in 10:
		if _sel() == row:
			return
		_tap(JOY_BUTTON_DPAD_DOWN)
	_check(false, "could not reach row %d with D-pad down (at %d)" % [row, _sel()])


func _banner_texts() -> String:
	var texts := PackedStringArray([_hud.banner])
	for b: Dictionary in _hud.get("_banner_queue"):
		texts.append(str(b["text"]))
	return " | ".join(texts)


# The player's own settings file: "absent", or its modification time and size.
func _real_state() -> String:
	if not FileAccess.file_exists(_real_file):
		return "absent"
	var f := FileAccess.open(_real_file, FileAccess.READ)
	return "%d / %d bytes" % [FileAccess.get_modified_time(_real_file), f.get_length() if f != null else -1]


func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _build_main() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(3)
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_track = (_main.get("level") as Level).track
	_settings = _main.get("settings")
	_stereo = _main.get("stereo")
	_menu = _main.get("menu")
	_window = _main.get("window")
	_driver = _main.get("player_driver")
	_audio.wait_until_ready()


func _free_main() -> void:
	await _audio.shutdown()
	_main.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------

func _run() -> void:
	await process_frame
	_real_file = ProjectSettings.globalize_path(GameSettings.FILE)
	_real_before = _real_state()
	print("   the player's settings file before: %s (%s)" % [_real_before, _real_file])
	_file = OS.get_temp_dir().path_join("voltline_test_settings_%d.cfg" % OS.get_process_id())
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)

	_test_object()
	_test_broken_files()
	_test_texts_fit()

	OS.set_environment(GameSettings.ENV, _file)
	OS.set_environment("VOLTLINE_AUTOPILOT", "")
	await _build_main()
	_check(_race != null and _hud != null and _settings != null and _stereo != null and _menu != null and _window != null and _driver != null,
			"main did not build the settings, the menu, the window object and the stereo rig")
	if _fails.is_empty():
		await _test_title_pad()
		await _test_rows()
		await _test_keyboard()
		await _test_stick()
		await _test_pause_and_leaks()
		await _test_persistence()

	_check(_real_state() == _real_before, "the player's own settings file was touched: %s -> %s" % [_real_before, _real_state()])
	print("   the player's settings file after:  %s" % _real_state())
	OS.set_environment(GameSettings.ENV, "")
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)
	await _free_main()
	if _fails.is_empty():
		print("TEST race_settings: PASS")
		quit(0)
	else:
		print("TEST race_settings: FAIL %d checks" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# GameSettings by itself
# ---------------------------------------------------------------------------

func _test_object() -> void:
	var s := GameSettings.new()
	_check(s.sbs_mode == GameSettings.SBS_OFF and s.sbs_depth == 1 and is_equal_approx(s.depth_value(), 0.5) and not s.swap_eyes
			and s.screen == GameSettings.SCREEN_ANY and not s.fullscreen and s.drift_tap and s.vibration and s.sound,
			"defaults: 3D off, depth MEDIUM, eyes not swapped, no screen chosen, drift TAP, vibration and sound on")
	# where a run keeps its settings
	OS.set_environment(GameSettings.ENV, "")
	_check(GameSettings.resolve_path() == "" and GameSettings.resolve_path(true) == "", "a headless run with no %s must keep its settings in memory (got '%s')" % [GameSettings.ENV, GameSettings.resolve_path()])
	OS.set_environment(GameSettings.ENV, "/some/where.cfg")
	_check(GameSettings.resolve_path() == "/some/where.cfg" and GameSettings.resolve_path(true) == "/some/where.cfg", "%s does not name the file" % GameSettings.ENV)
	OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)
	_check(GameSettings.resolve_path() == "", "%s=memory should mean no file" % GameSettings.ENV)
	OS.set_environment(GameSettings.ENV, "")
	# memory only: nothing is read, nothing is written
	_check(not s.load() and not s.save() and s.path == "", "a memory-only GameSettings read or wrote a file")

	# one `changed` per real change
	s.changed.connect(func(key: StringName) -> void: _changes.append(key))
	_changes.clear()
	s.sbs_mode = GameSettings.SBS_FULL
	s.sbs_mode = GameSettings.SBS_FULL
	s.sound = true
	s.sound = false
	s.sbs_depth = 99                     # clamped to HIGH
	s.adopt(&"fullscreen", true)         # taken over quietly
	_check(_changes == [&"sbs_mode", &"sound", &"sbs_depth"], "changed was emitted for %s" % str(_changes))
	_check(s.sbs_depth == 2 and is_equal_approx(s.depth_value(), 1.0) and s.fullscreen and s.dirty, "clamp / adopt / dirty are wrong")

	# round trip through the file
	s.swap_eyes = true
	s.screen = 3
	s.drift_tap = false
	s.vibration = false
	s.path = _file
	_check(s.save() and not s.dirty and FileAccess.file_exists(_file), "save() did not write %s" % _file)
	var back := GameSettings.new()
	back.path = _file
	_check(back.load(), "load() did not read the file save() wrote")
	for key in GameSettings.KEYS:
		_check(back.get(key) == s.get(key), "round trip: %s came back as %s, saved as %s" % [key, back.get(key), s.get(key)])
	print("   the file as written:  %s" % FileAccess.get_file_as_string(_file).replace("\n", " ").strip_edges())
	# load() announces what it changes, and falls back to the caller's defaults
	back.changed.connect(func(key: StringName) -> void: _changes.append(key))
	_changes.clear()
	DirAccess.remove_absolute(_file)
	back.defaults[&"fullscreen"] = true
	_check(not back.load(), "load() of a missing file said it read one")
	_check(back.sbs_mode == GameSettings.SBS_OFF and back.fullscreen and back.sound and back.drift_tap and back.screen == GameSettings.SCREEN_ANY,
			"a missing file did not give the defaults")
	_check(_changes.has(&"sbs_mode") and _changes.has(&"sound") and not _changes.has(&"fullscreen"), "load() announced %s" % str(_changes))


# Files that are not ours, or not whole: the defaults, key by key where the rest is
# sound, and never a line in the log.
func _test_broken_files() -> void:
	var good := "[settings]\n\nsbs_mode=2\nsbs_depth=0\nswap_eyes=true\nscreen=1\nfullscreen=true\ndrift_tap=false\nvibration=false\nsound=false\n"
	var whole: Array = [
		["empty", ""],
		["only spaces", "   \n\n\t\n"],
		["no section", "sbs_mode=2\nsound=false\n"],
		["another section", "[video]\nsbs_mode=2\nsound=false\n"],
		["an unclosed header", "[settings\nsbs_mode=2\n"],
		["cut off in a value", "[settings]\nsbs_mode=2\nswap_eyes=tr"],
		["a string value", "[settings]\nsbs_mode=\"full\"\nsound=false\n"],
		["an object", "[settings]\nsound=false\nx=Object(Node,\"name\":\"a\")\n"],
		["an expression", "[settings]\nsbs_mode=1+1\nsound=false\n"],
		["a real number", "[settings]\nsbs_mode=1.0\nsound=false\n"],
		["JSON", "{\"settings\": {\"sbs_mode\": 2}}"],
		["a line of prose", "[settings]\nsbs_mode=2\nthis is not a setting\n"],
		["too large", good + "; padding\n".repeat(600)],
	]
	for item: Array in whole:
		_write(_file, str(item[1]).to_utf8_buffer())
		var s := GameSettings.new()
		s.path = _file
		var read := s.load()
		var is_default := true
		for key in GameSettings.KEYS:
			is_default = is_default and s.get(key) == s.defaults[key]
		_check(not read and is_default, "a file that is %s was not read as the defaults (read %s, sbs_mode %d, sound %s)" % [item[0], read, s.sbs_mode, s.sound])
	# bytes that are not text at all
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	for i in 120:
		var bytes := PackedByteArray()
		if i % 3 == 0:
			bytes = good.to_utf8_buffer()
			for _j in 1 + rng.randi() % 6:
				bytes[rng.randi() % bytes.size()] = rng.randi() % 256      # our own file, damaged
		elif i % 3 == 1:
			bytes = good.to_utf8_buffer().slice(0, rng.randi() % good.length())   # ...or cut short
		else:
			for _j in 1 + rng.randi() % 300:
				bytes.append(rng.randi() % 256)
		_write(_file, bytes)
		var s := GameSettings.new()
		s.path = _file
		s.load()
		var sane := s.sbs_mode >= 0 and s.sbs_mode <= 3 and s.sbs_depth >= 0 and s.sbs_depth <= 2 and s.screen >= -1 and s.screen <= 31
		_check(sane, "a damaged file (%d) left a value out of range: sbs_mode %d, sbs_depth %d, screen %d" % [i, s.sbs_mode, s.sbs_depth, s.screen])
	# a sound file with single bad entries: those keys get their default, the rest is read
	_write(_file, "; a comment\n[other]\nsound=true\n[settings]\nsbs_mode=17\nsbs_depth=true\nswap_eyes=1\nscreen=-5\nfullscreen=true\ndrift_tap=false\nmade_up=3\nsound=false\n".to_utf8_buffer())
	var part := GameSettings.new()
	part.path = _file
	_check(part.load(), "a file with a few bad entries was thrown away whole")
	_check(part.sbs_mode == GameSettings.SBS_OFF and part.sbs_depth == 1 and not part.swap_eyes and part.screen == GameSettings.SCREEN_ANY,
			"out-of-range and wrong-kind entries were not replaced by their defaults (sbs_mode %d, depth %d, swap %s, screen %d)" % [part.sbs_mode, part.sbs_depth, part.swap_eyes, part.screen])
	_check(part.fullscreen and not part.drift_tap and not part.sound and part.vibration, "the good entries of that file were not read")
	# a directory where the file should be, and a file that cannot be written
	part.path = OS.get_temp_dir()
	_check(not part.load(), "load() of a directory said it read a file")
	part.path = OS.get_temp_dir().path_join("voltline_no_such_dir_%d/settings.cfg" % OS.get_process_id())
	_check(not part.save(), "save() into a directory that is not there said it wrote")
	DirAccess.remove_absolute(_file)


# The explanation under the list and the values have a fixed space on the card.
func _test_texts_fit() -> void:
	var s := GameSettings.new()
	var win := GameWindow.new(root)
	var m := SettingsMenu.new(s, win)
	var widest_hint := 0.0
	var widest_value := 0.0
	for screens: Array in [[Vector2i(1920, 1080)], [Vector2i(1920, 1080), Vector2i(3840, 1080)], [Vector2i(5120, 2880), Vector2i(10240, 4320)]]:
		win.pretend_screens.assign(screens)
		for mode in 4:
			s.sbs_mode = mode
			for row in SettingsMenu.ROWS.size():
				m.index = row
				for turn in 3:
					var lines := m.hint()
					_check(lines.size() >= 1 and lines.size() <= 2, "row %d has %d lines of explanation" % [row, lines.size()])
					for line in lines:
						var lw := HudDraw.text_width(line, Cards.SETTINGS_HINT_SIZE)
						widest_hint = maxf(widest_hint, lw)
						_check(lw <= Cards.SETTINGS_TEXT_W, "explanation too wide for the card (%.0f of %.0f units): %s" % [lw, Cards.SETTINGS_TEXT_W, line])
					var vw := HudDraw.text_width(m.value_text(row), 24, HudDraw.display_font())
					widest_value = maxf(widest_value, vw)
					_check(vw <= 320.0, "value too wide for its column (%.0f units): %s" % [vw, m.value_text(row)])
					m.change(1)
				s.sbs_mode = mode
		for i in screens.size():
			win.move_to_screen(i)
			var sw := HudDraw.text_width(m.value_text(SCREEN), 24, HudDraw.display_font())
			widest_value = maxf(widest_value, sw)
			_check(sw <= 320.0, "value too wide for its column (%.0f units): %s" % [sw, m.value_text(SCREEN)])
	print("   widest explanation %.0f of %.0f units, widest value %.0f of 320" % [widest_hint, Cards.SETTINGS_TEXT_W, widest_value])
	_check(Cards.drift_help(false)[0] == "Tap " and Cards.drift_help(false)[1].contains("Tap again") and Cards.drift_help(true)[0] == "Hold "
			and Cards.drift_help(true)[1].contains("Let go"), "the title card's drift help does not follow TAP / HOLD")


# ---------------------------------------------------------------------------
# the menu on the title, pad only
# ---------------------------------------------------------------------------

func _test_title_pad() -> void:
	_check(_settings.path == _file and not FileAccess.file_exists(_file), "main is not on this run's settings file (%s)" % _settings.path)
	_check(_stereo.get_parent() == _main and _stereo.name == &"Stereo" and not _stereo.is_active() and _stereo.mode == StereoRig.Mode.OFF,
			"the stereo rig should be a child of main called Stereo, and off")
	_check(is_equal_approx(_stereo.depth, 0.5) and not _stereo.swap_eyes and _driver.drift_toggle and not _audio.is_muted() and not _hud.drift_hold,
			"the defaults were not applied at the start")
	_axis(JOY_AXIS_LEFT_X, 0.9)          # a stick flick: the prompts go to the pad
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _frames(2)
	_check(_hud.pad_mode and _hud.settings_key == "X", "pad mode: the cards should name X for the settings (%s)" % _hud.settings_key)
	_check(_race.state == S.TITLE and not _open() and not _hud.is_settings_visible(), "the settings are up before anyone asked")

	# X opens, over the title
	_tap(JOY_BUTTON_X)
	_check(_open() and _hud.is_settings_visible(), "X on the title did not open the settings")
	_check(_race.state == S.TITLE and _hud.is_title_visible() and not _race.paused and not paused, "opening the settings on the title changed the game underneath")
	_check(_hud.settings_rows.size() == 8, "the card has %d rows, 8 expected" % _hud.settings_rows.size())
	var labels := PackedStringArray()
	for row: Dictionary in _hud.settings_rows:
		labels.append(str(row["label"]))
	_check(labels == PackedStringArray(["3D SBS", "3D DEPTH", "SWAP EYES", "SCREEN", "FULLSCREEN", "DRIFT BUTTON", "VIBRATION", "SOUND"]), "rows: %s" % str(labels))
	_check(_sel() == SBS and _value(SBS) == "OFF" and _value(DEPTH) == "MEDIUM" and _value(SWAP) == "OFF" and _value(DRIFT) == "TAP"
			and _value(VIBRATION) == "ON" and _value(SOUND) == "ON", "the card does not show the defaults: %s" % str(_hud.settings_rows))
	_check(_dimmed(DEPTH) and _dimmed(SWAP) and not _dimmed(SBS) and not _dimmed(SCREEN), "with 3D off, 3D DEPTH and SWAP EYES should be dimmed and nothing else")
	_check(not _hint().is_empty() and _hint().contains("FULL") and _hint().contains("HALF") and not _hint().contains("hold X"), "3D SBS, off: explanation is '%s'" % _hint())
	# the card takes the title card's place within a moment
	for _i in 60:
		_hud.advance(DT)
	_check(_hud.settings_a > 0.99 and _hud.title_a < 0.01, "the settings card did not replace the title card (settings %.2f, title %.2f)" % [_hud.settings_a, _hud.title_a])

	# dimmed rows are skipped, the ends wrap
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SCREEN, "down from 3D SBS with 3D off should skip to SCREEN (at %d)" % _sel())
	_tap(JOY_BUTTON_DPAD_UP)
	_check(_sel() == SBS, "up from SCREEN with 3D off should skip to 3D SBS (at %d)" % _sel())
	_tap(JOY_BUTTON_DPAD_UP)
	_check(_sel() == SOUND, "up from the first row should wrap to SOUND (at %d)" % _sel())
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SBS, "down from the last row should wrap to 3D SBS (at %d)" % _sel())

	# each of the four ways out, back to the title and nothing else
	for closer: JoyButton in [JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START]:
		if not _open():
			_tap(JOY_BUTTON_X)
		_check(_open(), "X did not open the settings again")
		_tap(closer)
		_check(not _open() and not _hud.is_settings_visible(), "pad button %d did not close the settings" % closer)
		_check(_race.state == S.TITLE and _hud.is_title_visible() and not _race.paused and not bool(_main.get("_quitting")),
				"closing with pad button %d did more than close (state %d, quitting %s)" % [closer, _race.state, _main.get("_quitting")])
		# the same button again in the same moment: Back must not quit the game
		if closer == JOY_BUTTON_BACK:
			_tap(JOY_BUTTON_BACK)
			_check(not bool(_main.get("_quitting")), "Back twice (close the settings, then again at once) quit the game")
	for _i in 60:
		_hud.advance(DT)
	_check(_hud.settings_a < 0.01 and _hud.title_a > 0.99, "the title card did not come back (settings %.2f, title %.2f)" % [_hud.settings_a, _hud.title_a])
	_check(not FileAccess.file_exists(_file), "closing the menu with nothing changed wrote a file")


# ---------------------------------------------------------------------------
# every row, and what it does
# ---------------------------------------------------------------------------

func _test_rows() -> void:
	_tap(JOY_BUTTON_X)
	_check(_open() and _sel() == SBS, "the menu should open on its first row")

	# ---- 3D SBS -> StereoRig.mode ------------------------------------------------------------
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(SBS) == "AUTO" and _stereo.mode == StereoRig.Mode.AUTO and _stereo.is_active() and _settings.sbs_mode == GameSettings.SBS_AUTO,
			"right on 3D SBS: AUTO expected at once (card %s, rig mode %d)" % [_value(SBS), _stereo.mode])
	# AUTO says what picture it found and so which layout it took (this window is not 32:9: squeezed)
	var win_px := root.size
	_check(_hint().contains("AUTO: this picture is %d x %d" % [win_px.x, win_px.y]) and _hint().contains("squeezed") and _stereo.format() == StereoRig.Mode.HALF,
			"AUTO on a %d x %d window: the explanation should name the picture and the squeeze, and the rig take HALF: '%s', format %d" % [win_px.x, win_px.y, _hint(), _stereo.format()])
	_check(not _dimmed(DEPTH) and not _dimmed(SWAP), "with 3D on AUTO, 3D DEPTH and SWAP EYES should be lit")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(SBS) == "FULL" and _stereo.mode == StereoRig.Mode.FULL and _stereo.format() == StereoRig.Mode.FULL and _stereo.is_active() and _settings.sbs_mode == GameSettings.SBS_FULL,
			"right again: FULL expected (card %s, rig mode %d)" % [_value(SBS), _stereo.mode])
	_check(_hint().contains("3840 x 1080") and _hint().contains("1920 x 1080") and _hint().contains("XREAL One: hold X") and _hint().contains("brightness + for 3 s"),
			"FULL: the explanation should say what it is and how to switch the glasses: '%s'" % _hint())
	_check(not _dimmed(DEPTH) and not _dimmed(SWAP), "with 3D on, 3D DEPTH and SWAP EYES should be lit")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(SBS) == "HALF" and _stereo.mode == StereoRig.Mode.HALF and _stereo.is_active(), "right again: HALF expected (card %s, rig mode %d)" % [_value(SBS), _stereo.mode])
	_check(_hint().contains("1920 x 1080") and _hint().contains("squeezed") and _hint().contains("XREAL One: hold X"), "HALF: explanation is '%s'" % _hint())
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(SBS) == "OFF" and _stereo.mode == StereoRig.Mode.OFF and not _stereo.is_active() and _dimmed(DEPTH), "right again: OFF expected, round the end")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(_value(SBS) == "HALF" and _stereo.mode == StereoRig.Mode.HALF, "left from OFF: HALF expected")
	_tap(JOY_BUTTON_A)
	_check(_value(SBS) == "OFF" and _stereo.mode == StereoRig.Mode.OFF, "A should step the value forward (HALF -> OFF)")
	_tap(JOY_BUTTON_A)
	_check(_value(SBS) == "AUTO" and _stereo.mode == StereoRig.Mode.AUTO, "A should step the value forward (OFF -> AUTO)")
	_check(_race.state == S.TITLE, "A in the settings started the race")

	# ---- 3D DEPTH -> StereoRig.depth ---------------------------------------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == DEPTH and _value(DEPTH) == "MEDIUM" and is_equal_approx(_stereo.depth, 0.5), "down from 3D SBS with 3D on should be 3D DEPTH, MEDIUM")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(DEPTH) == "HIGH" and is_equal_approx(_stereo.depth, 1.0), "3D DEPTH HIGH should be rig depth 1.0 (%.2f)" % _stereo.depth)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(DEPTH) == "LOW" and is_equal_approx(_stereo.depth, 0.0), "3D DEPTH LOW should be rig depth 0.0 (%.2f)" % _stereo.depth)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(DEPTH) == "MEDIUM" and is_equal_approx(_stereo.depth, 0.5), "3D DEPTH MEDIUM should be rig depth 0.5 (%.2f)" % _stereo.depth)
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(_value(DEPTH) == "LOW" and is_equal_approx(_stereo.depth, 0.0), "left from MEDIUM: LOW expected")
	_check(not _hint().is_empty(), "3D DEPTH has no explanation")

	# ---- SWAP EYES -> StereoRig.swap_eyes ----------------------------------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SWAP and _value(SWAP) == "OFF", "down from 3D DEPTH should be SWAP EYES")
	_tap(JOY_BUTTON_A)
	_check(_value(SWAP) == "ON" and _stereo.swap_eyes, "SWAP EYES ON did not reach the rig")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(_value(SWAP) == "OFF" and not _stereo.swap_eyes, "SWAP EYES OFF did not reach the rig")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_stereo.swap_eyes and _stereo.mode == StereoRig.Mode.AUTO and is_equal_approx(_stereo.depth, 0.0), "the rig lost a value while another changed")

	# ---- SCREEN: one screen shows and cannot change; with two the window moves -----------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SCREEN and _value(SCREEN).begins_with("1  ·  "), "SCREEN with one screen should show '1  ·  w x h' (%s)" % _value(SCREEN))
	_check(not bool((_hud.settings_rows[SCREEN] as Dictionary)["arrows"]) and not _dimmed(SCREEN), "SCREEN with one screen: selectable, but nothing to change to")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_tap(JOY_BUTTON_A)
	_check(_value(SCREEN).begins_with("1  ·  ") and _settings.screen == GameSettings.SCREEN_ANY, "SCREEN changed with only one screen there")
	_window.pretend_screens.assign([Vector2i(1920, 1080), Vector2i(3840, 1080)])
	_main.call(&"_process", 0.01)
	_check(_value(SCREEN) == "1  ·  1920 x 1080" and bool((_hud.settings_rows[SCREEN] as Dictionary)["arrows"]), "a second screen turning up did not reach the open card (%s)" % _value(SCREEN))
	_window.set_fullscreen(true)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_window.current_screen() == 1 and _value(SCREEN) == "2  ·  3840 x 1080" and _settings.screen == 1, "right on SCREEN did not move the window to screen 2 (%s)" % _value(SCREEN))
	_check(_window.is_fullscreen(), "moving to another screen dropped the fullscreen state")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_window.current_screen() == 0 and _value(SCREEN) == "1  ·  1920 x 1080" and _settings.screen == 0, "right on the last screen should wrap to the first")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(_window.current_screen() == 1 and _settings.screen == 1, "left on the first screen should wrap to the last")
	# the window dragged to the other screen behind the game's back: the next step starts from where it is
	_window.move_to_screen(0)
	_main.call(&"_process", 0.01)
	_check(_value(SCREEN) == "1  ·  1920 x 1080", "the card does not show the screen the window is on (%s)" % _value(SCREEN))
	_tap(JOY_BUTTON_A)
	_check(_window.current_screen() == 1 and _settings.screen == 1, "A on SCREEN did not step from the screen the window is on")
	_window.set_fullscreen(false)

	# ---- FULLSCREEN: the row and the F key are one switch ----------------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == FULLSCREEN and _value(FULLSCREEN) == "OFF" and not _window.is_fullscreen(), "FULLSCREEN should start OFF in a test run")
	_tap(JOY_BUTTON_A)
	_check(_value(FULLSCREEN) == "ON" and _window.is_fullscreen() and _settings.fullscreen, "FULLSCREEN ON did not ask the window for fullscreen")
	_key(KEY_F)
	_check(_value(FULLSCREEN) == "OFF" and not _window.is_fullscreen() and not _settings.fullscreen and _open(), "F with the menu open: the window, the setting and the row should all be OFF")
	_key(KEY_F)
	_check(_value(FULLSCREEN) == "ON" and _window.is_fullscreen() and _settings.fullscreen, "F again: all three ON")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(_value(FULLSCREEN) == "OFF" and not _window.is_fullscreen() and not _settings.fullscreen, "FULLSCREEN OFF did not ask the window back")
	# gone fullscreen some other way (the system's own button): the next press goes by the window
	_window.set_fullscreen(true)
	_tap(JOY_BUTTON_A)
	_check(not _window.is_fullscreen() and not _settings.fullscreen and _value(FULLSCREEN) == "OFF", "a press on FULLSCREEN did not toggle from what the window is")

	# ---- DRIFT BUTTON -> PlayerDriver.drift_toggle and the texts ---------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == DRIFT and _value(DRIFT) == "TAP" and _driver.drift_toggle and _hint().contains("TAP"), "DRIFT BUTTON should start as TAP")
	var tap_banner: String = _main.call(&"drift_hint")
	_check(tap_banner.contains("A  +  STEER") and tap_banner.contains("A  AGAIN"), "TAP: the first-bend banner is '%s'" % tap_banner)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(DRIFT) == "HOLD" and not _driver.drift_toggle and not _settings.drift_tap, "HOLD did not reach the PlayerDriver (drift_toggle %s)" % _driver.drift_toggle)
	_check(_hud.drift_hold and _hint().contains("HOLD") and _hint().contains("let go"), "HOLD: the title card and the explanation should say hold and let go ('%s')" % _hint())
	var hold_banner: String = _main.call(&"drift_hint")
	_check(hold_banner.contains("HOLD  A") and hold_banner.contains("LET  GO") and not hold_banner.contains("AGAIN"), "HOLD: the first-bend banner is '%s'" % hold_banner)
	_player.lap = mini(_player.lap, 1)       # the banner is for the first lap (the title's attract race may be past it)
	_main.call(&"_on_section_entered", "Capacitor Curve")
	_check(_banner_texts().contains("HOLD  A  +  STEER"), "HOLD: the banner raised on the first bend is '%s'" % _banner_texts())

	# ---- VIBRATION -------------------------------------------------------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == VIBRATION and _value(VIBRATION) == "ON" and _settings.vibration, "VIBRATION should start ON")
	_tap(JOY_BUTTON_A)
	_check(_value(VIBRATION) == "OFF" and not _settings.vibration, "VIBRATION OFF did not reach the settings")

	# ---- SOUND: the row and the M key are one switch -----------------------------------------
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SOUND and _value(SOUND) == "ON" and not _audio.is_muted(), "SOUND should start ON")
	_tap(JOY_BUTTON_A)
	_check(_value(SOUND) == "MUTED" and _audio.is_muted() and not _settings.sound, "SOUND MUTED did not mute")
	_key(KEY_M)
	_check(_value(SOUND) == "ON" and not _audio.is_muted() and _settings.sound and _open(), "M with the menu open: sound, setting and row should all be ON")
	_key(KEY_M)
	_check(_value(SOUND) == "MUTED" and _audio.is_muted() and not _settings.sound, "M again: all three MUTED")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(_value(SOUND) == "ON" and not _audio.is_muted() and _settings.sound, "SOUND ON did not unmute")
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(_sel() == SBS, "down from SOUND should wrap to 3D SBS")
	_check(_race.state == S.TITLE and _open() and not bool(_main.get("_quitting")), "working through the rows changed the game (state %d)" % _race.state)

	# nothing is written until the menu closes; then it is
	_check(not FileAccess.file_exists(_file), "the settings were written before the menu closed")
	_tap(JOY_BUTTON_B)
	_check(not _open() and FileAccess.file_exists(_file), "closing the menu did not write the settings")


# ---------------------------------------------------------------------------
# keyboard alone
# ---------------------------------------------------------------------------

func _test_keyboard() -> void:
	_key(KEY_F13)
	await _frames(2)
	_check(not _hud.pad_mode and _hud.settings_key == "O", "keyboard mode: the cards should name O for the settings (%s)" % _hud.settings_key)
	_key(KEY_O)
	_check(_open() and _hud.is_settings_visible() and _race.state == S.TITLE, "O on the title did not open the settings")
	_check(_sel() == SBS and _value(SBS) == "AUTO", "the menu should open on 3D SBS, still AUTO")
	_key(KEY_DOWN)
	_check(_sel() == DEPTH, "Down did not move the selection")
	_key(KEY_S)
	_check(_sel() == SWAP, "S did not move the selection")
	_key(KEY_UP)
	_key(KEY_W)
	_check(_sel() == SBS, "Up / W did not move the selection back")
	_key(KEY_RIGHT)
	_check(_value(SBS) == "FULL" and _stereo.mode == StereoRig.Mode.FULL, "Right did not change the value")
	_key(KEY_D)
	_check(_value(SBS) == "HALF" and _stereo.mode == StereoRig.Mode.HALF, "D did not change the value")
	_key(KEY_LEFT)
	_check(_value(SBS) == "FULL", "Left did not change the value")
	_key(KEY_A)
	_check(_value(SBS) == "AUTO", "A did not change the value")
	_key(KEY_ENTER)
	_check(_value(SBS) == "FULL" and _race.state == S.TITLE, "Enter should step the value forward, and not start the race (state %d)" % _race.state)
	_key(KEY_KP_ENTER)
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_check(_value(SBS) == "AUTO" and _stereo.mode == StereoRig.Mode.AUTO, "Enter three more times, round the end: AUTO expected (%s)" % _value(SBS))
	# keys that mean something elsewhere mean nothing here
	for code: Key in [KEY_O, KEY_P, KEY_Q, KEY_BACKSPACE, KEY_SPACE, KEY_E, KEY_R, KEY_TAB]:
		_key(code)
	_check(_open() and _race.state == S.TITLE and not _race.paused and not bool(_main.get("_quitting")) and _value(SBS) == "AUTO" and _sel() == SBS,
			"a key that is not the menu's did something in it")
	# Esc closes; the same key again at once must not quit the game from the title
	_key(KEY_ESCAPE)
	_check(not _open() and _race.state == S.TITLE and _hud.is_title_visible(), "Esc did not close the settings back to the title")
	_key(KEY_ESCAPE)
	_check(not bool(_main.get("_quitting")), "Esc twice (close the settings, then again at once) quit the game")
	_key(KEY_Q)
	_check(not bool(_main.get("_quitting")), "Q straight after closing the settings quit the game")


# ---------------------------------------------------------------------------
# the stick: one flick, one step; held, it runs on calmly
# ---------------------------------------------------------------------------

func _test_stick() -> void:
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	_tap(JOY_BUTTON_X)
	_check(_open() and _sel() == SBS and _value(SBS) == "AUTO", "X did not open the settings for the stick checks")
	# a flick down and back
	_axis(JOY_AXIS_LEFT_Y, 0.9)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	_check(_sel() == DEPTH, "a stick flick down should move one row (at %d)" % _sel())
	# the same flick as a real stick reports it: many small movements
	for v: float in [0.1, 0.3, 0.55, 0.7, 0.95, 1.0, 0.9, 0.62, 0.58, 0.61, 0.5, 0.4, 0.2, 0.05, 0.0]:
		_axis(JOY_AXIS_LEFT_Y, v)
	_check(_sel() == SWAP, "one slow flick down counted as %d steps" % (_sel() - DEPTH))
	for v: float in [-0.4, -0.8, -1.0, -0.3, 0.0]:
		_axis(JOY_AXIS_LEFT_Y, v)
	_check(_sel() == DEPTH, "a flick up should move one row up (at %d)" % _sel())
	# under the threshold: nothing
	_axis(JOY_AXIS_LEFT_Y, 0.5)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	_axis(JOY_AXIS_LEFT_X, -0.5)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_sel() == DEPTH and _value(DEPTH) == "LOW", "half a push of the stick did something")
	# sideways: one flick, one value
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_value(DEPTH) == "MEDIUM" and is_equal_approx(_stereo.depth, 0.5), "a stick flick right should step the value once (%s)" % _value(DEPTH))
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_value(DEPTH) == "LOW", "a stick flick left should step the value back once (%s)" % _value(DEPTH))
	# a slightly diagonal push goes by its main direction
	_axis(JOY_AXIS_LEFT_X, 0.3)
	_axis(JOY_AXIS_LEFT_Y, 0.9)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_sel() == SWAP and _value(DEPTH) == "LOW", "a push down and a little right should only move the selection")

	# held down: nothing more for the first moment, then a calm run, one step a frame at most
	_tap(JOY_BUTTON_DPAD_UP)
	_tap(JOY_BUTTON_DPAD_UP)
	_check(_sel() == SBS, "back to the first row")
	_axis(JOY_AXIS_LEFT_Y, 1.0)
	_check(_sel() == DEPTH, "a held stick should step once at once")
	var steps := 0
	var last := _sel()
	for _i in 8:                          # 0.4 s
		_main.call(&"_process", 0.05)
		if _sel() != last:
			steps += 1
			last = _sel()
	_check(steps == 0, "a held stick repeated within 0.4 s (%d steps)" % steps)
	for _i in 40:                         # 2.0 s more
		_main.call(&"_process", 0.05)
		if _sel() != last:
			steps += 1
			last = _sel()
	print("   stick held down: %d more steps in 2.4 s" % steps)
	_check(steps >= 6 and steps <= 11, "a held stick should run on at a calm rate: %d steps in 2.4 s" % steps)
	last = _sel()
	_main.call(&"_process", 5.0)          # one very long frame
	_check(posmod(_sel() - last, 8) <= 1, "one long frame made the held stick jump several rows")
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	last = _sel()
	for _i in 20:
		_main.call(&"_process", 0.05)
	_check(_sel() == last, "the selection ran on after the stick was let go")
	# the D-pad held does the same; a held left or right never repeats
	_button(JOY_BUTTON_DPAD_DOWN, true)
	steps = 0
	last = _sel()
	for _i in 30:
		_main.call(&"_process", 0.05)
		if _sel() != last:
			steps += 1
			last = _sel()
	_button(JOY_BUTTON_DPAD_DOWN, false)
	_check(steps >= 3 and steps <= 7, "the D-pad held down should run on like the stick: %d steps in 1.5 s" % steps)
	_goto(SOUND)
	var sound_before := _value(SOUND)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_check(_value(SOUND) != sound_before, "a push right on SOUND did not change it")
	var after_push := _value(SOUND)
	for _i in 40:
		_main.call(&"_process", 0.05)
	_check(_value(SOUND) == after_push, "a stick held right kept changing the value")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_value(SOUND) == sound_before and not _audio.is_muted(), "a second push right did not change SOUND back")
	_tap(JOY_BUTTON_B)
	_check(not _open(), "B did not close the settings")

	# a stick that is already over when the menu opens (the player was steering) is not a push
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_tap(JOY_BUTTON_X)
	_check(_open() and _value(SBS) == "AUTO", "the settings did not open with the stick held left")
	_axis(JOY_AXIS_LEFT_X, -0.9)
	_axis(JOY_AXIS_LEFT_X, -1.0)
	for _i in 30:
		_main.call(&"_process", 0.05)
	_check(_value(SBS) == "AUTO" and _sel() == SBS, "a stick held over from before the menu opened changed a value (%s)" % _value(SBS))
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_value(SBS) == "OFF", "after coming back to the centre the stick should work (%s)" % _value(SBS))
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_check(_value(SBS) == "AUTO" and _stereo.mode == StereoRig.Mode.AUTO, "a push right: AUTO again")
	_tap(JOY_BUTTON_START)
	_check(not _open() and _race.state == S.TITLE, "Start should close the settings and not start the race (state %d)" % _race.state)


# ---------------------------------------------------------------------------
# from the pause menu; nothing leaks
# ---------------------------------------------------------------------------

func _race_snapshot() -> Dictionary:
	return {"state": _race.state, "paused": _race.paused, "tree": paused, "lap": _player.lap, "s": _player.s, "x": _player.x, "h": _player.h,
			"speed": _player.speed, "progress": _player.progress, "clock": _race.clock, "time": _race.race_time, "charge": _player.overdrive_charge,
			"od": _player.overdrive_active, "phase": _player.drift_phase, "drift": _player.drift_dir, "boost": _player.boost_time,
			"respawning": _player.respawning, "quitting": bool(_main.get("_quitting")), "title": _hud.is_title_visible(),
			"pause_card": _hud.is_pause_visible(), "results": _hud.is_results_visible()}


func _test_pause_and_leaks() -> void:
	# a race, the player's own kart at speed on the pad, the Overdrive meter full
	await _frames(2)
	_tap(JOY_BUTTON_A)
	_check(_race.state == S.COUNTDOWN and not _open(), "A on the title did not start the race")
	_check(not _race.player_autopilot and _race.driver_of(_player) is PlayerDriver, "this part needs the player's kart on its PlayerDriver")
	_until(func() -> bool: return _race.state == S.RACING, 6.0)
	# the settings do not open in a running race: X is Overdrive there, O is nothing
	_key(KEY_O)
	_check(not _open(), "O opened the settings in a running race")
	# the kart on open road at speed, the rivals out of the way (as tests/test_race_pad_drive.gd does)
	_player.setup(_track, 20.0, 0.0)
	_player.vel = _player.heading * 38.0
	for k: Kart in _race.karts:
		if k != _player:
			k.setup(_track, _track.wrap_s(920.0 + 20.0 * _race.karts.find(k)), 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)

	# HOLD (set on the title) is what the kart gets: drifting while A is down, over when it comes up
	_axis(JOY_AXIS_LEFT_X, -1.0)
	_button(JOY_BUTTON_A, true)
	_ff(_player.tuning.hop_time + 0.25)
	_check(_player.drift_dir == -1 and _player.in_drift, "HOLD: A held + stick left did not drift (drift_dir %d, speed %.1f)" % [_player.drift_dir, _player.speed])
	_button(JOY_BUTTON_A, false)
	_ff(0.1)
	_check(_player.drift_dir == 0 and not _player.in_drift, "HOLD: letting A go did not end the drift")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_player.setup(_track, 20.0, 0.0)
	_player.vel = _player.heading * 38.0
	_ff(0.5)
	_check(_player.speed > 30.0, "the kart is not at speed (%.1f m/s)" % _player.speed)

	# VIBRATION is OFF (set on the title): no rumble, where everything else would allow it
	_check(bool(_main.get("pad_mode")) and _race.state == S.RACING and not _race.paused and not _race.player_autopilot and not _player.finished,
			"the rumble check needs a human racing on a pad")
	Input.stop_joy_vibration(PAD)
	_main.call(&"_on_player_overdrive")
	_check(Input.get_joy_vibration_strength(PAD) == Vector2.ZERO, "rumble with VIBRATION OFF: %s" % str(Input.get_joy_vibration_strength(PAD)))

	_player.overdrive_charge = 1.0
	_ff(0.05)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_tap(JOY_BUTTON_START)
	_check(_race.paused and paused and _hud.is_pause_visible(), "Start did not pause")
	await _frames(2)
	var before := _race_snapshot()

	# X opens the settings over the pause menu; the race stays paused under it
	_tap(JOY_BUTTON_X)
	_check(_open() and _hud.is_settings_visible(), "X in the pause menu did not open the settings")
	_check(_race.paused and paused and _hud.is_pause_visible() and _race.state == S.RACING, "opening the settings from the pause menu unpaused the race")
	_check(not _player.overdrive_active, "the X that opened the settings fired Overdrive")
	for _i in 60:
		_hud.advance(DT)
	_check(_hud.settings_a > 0.99 and _hud.pause_a < 0.01, "the settings card did not replace the pause card (settings %.2f, pause %.2f)" % [_hud.settings_a, _hud.pause_a])
	_check(_value(VIBRATION) == "OFF" and _value(DRIFT) == "HOLD", "the menu over the pause card does not show what was set on the title")

	# ---- a burst of everything except the four ways out --------------------------------------
	var keys: Array[Key] = [KEY_ENTER, KEY_KP_ENTER, KEY_P, KEY_BACKSPACE, KEY_Q, KEY_M, KEY_F, KEY_R, KEY_W, KEY_S, KEY_A, KEY_D, KEY_UP,
			KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_SHIFT, KEY_E, KEY_O, KEY_TAB, KEY_F1, KEY_X, KEY_Y]
	var buttons: Array[JoyButton] = [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK,
			JOY_BUTTON_GUIDE]
	var axes: Array[JoyAxis] = [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var held_keys: Dictionary = {}
	var held_buttons: Dictionary = {}
	var leaked := ""
	var events := 0
	for i in 600:
		var roll := rng.randf()
		if roll < 0.4:
			var code: Key = keys[rng.randi() % keys.size()]
			_key_event(code, true)
			if rng.randf() < 0.8:
				_key_event(code, false)
			else:
				held_keys[code] = true
		elif roll < 0.8:
			var b: JoyButton = buttons[rng.randi() % buttons.size()]
			_button(b, true)
			if rng.randf() < 0.8:
				_button(b, false)
			else:
				held_buttons[b] = true
		elif roll < 0.92:
			_axis(axes[rng.randi() % axes.size()], [-1.0, 0.0, 1.0, rng.randf_range(-1.0, 1.0)][rng.randi() % 4] as float)
		else:
			# time: real frames (the tree's own physics ticks included) and the game's own clock
			await _frames(1)
			_main.call(&"_process", rng.randf_range(0.01, 0.6))
			for _j in 12:
				_race.tick(DT)
		events += 1
		var now := _race_snapshot()
		if leaked.is_empty() and (now != before or not _open()):
			leaked = "event %d: settings open %s; before %s; now %s" % [i, _open(), str(before), str(now)]
	for code: Key in held_keys:
		_key_event(code, false)
	for b: JoyButton in held_buttons:
		_button(b, false)
	for a in axes:
		_axis(a, 0.0)
	await _frames(2)
	print("   burst over the paused race: %d events, settings still open: %s, race untouched: %s" % [events, _open(), leaked.is_empty()])
	_check(leaked.is_empty(), "something leaked out of the settings menu: %s" % leaked)
	_check(_race_snapshot() == before, "after the burst the race is not as it was: %s -> %s" % [str(before), str(_race_snapshot())])
	# (the burst has been through the rows at random) VIBRATION back ON, for the rumble check after the pause
	_goto(VIBRATION)
	if _value(VIBRATION) != "ON":
		_tap(JOY_BUTTON_A)
	_check(_value(VIBRATION) == "ON" and _settings.vibration, "VIBRATION ON through the menu over the pause card")

	# ---- B closes, back in the pause menu, still paused -------------------------------------
	_tap(JOY_BUTTON_B)
	_check(not _open() and not _hud.is_settings_visible(), "B did not close the settings")
	_check(_race.paused and paused and _hud.is_pause_visible() and _race.state == S.RACING, "closing the settings did not return to the pause menu with the race paused")
	_check(_race_snapshot() == before, "closing the settings changed the race")
	for _i in 60:
		_hud.advance(DT)
	_check(_hud.settings_a < 0.01 and _hud.pause_a > 0.99, "the pause card did not come back")
	# the same button again in the same moment must not throw the race away
	_tap(JOY_BUTTON_X)
	_tap(JOY_BUTTON_BACK)
	_check(not _open() and _race.paused, "Back did not close the settings over the pause menu")
	_tap(JOY_BUTTON_BACK)
	_tap(JOY_BUTTON_Y)
	_check(_race.state == S.RACING and _race.paused and _race_snapshot() == before, "Back / Y straight after closing the settings left or restarted the race")

	# ---- resume: no Overdrive, no hop, no respawn from anything pressed in the menu ------------
	await _frames(2)
	_tap(JOY_BUTTON_START)
	_check(not _race.paused and not paused and not _hud.is_pause_visible(), "Start did not resume")
	_ff(0.3)
	_check(not _player.overdrive_active and is_equal_approx(_player.overdrive_charge, 1.0), "Overdrive fired after the settings were closed (active %s, meter %.2f)" % [_player.overdrive_active, _player.overdrive_charge])
	_check(_player.drift_phase == Kart.PHASE_NONE and _player.drift_dir == 0 and not _player.in_drift and not _player.respawning,
			"a drift press or a respawn from the settings menu reached the kart (phase %d)" % _player.drift_phase)
	_check(_player.s > float(before["s"]) and _race.state == S.RACING, "the race did not go on after the pause")
	# and the rumble is back, as set in the menu
	Input.stop_joy_vibration(PAD)
	_main.call(&"_on_player_overdrive")
	_check(Input.get_joy_vibration_strength(PAD) != Vector2.ZERO, "no rumble with VIBRATION back ON")
	Input.stop_joy_vibration(PAD)

	# ---- keyboard: P pauses, O opens, Esc closes to the pause menu, Esc again resumes -----
	_key(KEY_P)
	_check(_race.paused, "P did not pause")
	_key(KEY_O)
	_check(_open() and _race.paused and paused, "O in the pause menu did not open the settings")
	_key(KEY_ESCAPE)
	_check(not _open() and _race.paused and paused and _hud.is_pause_visible(), "Esc should close the settings and leave the race paused")
	_key(KEY_ESCAPE)
	_check(not _race.paused and not paused, "Esc in the pause menu did not resume")
	# the old way out still works once the moment has passed: Start, X, B, wait, Back -> title
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_X)
	_tap(JOY_BUTTON_B)
	_main.call(&"_process", 0.7)
	_tap(JOY_BUTTON_BACK)
	_check(_race.state == S.TITLE and not _race.paused and _hud.is_title_visible(), "Back in the pause menu no longer returns to the title (state %d)" % _race.state)
	# a call from outside while the menu is up puts it away
	await _frames(2)
	_tap(JOY_BUTTON_X)
	_check(_open(), "X on the title did not open the settings")
	_main.call(&"start_race")
	_check(not _open() and not _hud.is_settings_visible() and _race.state == S.COUNTDOWN, "start_race() left the settings up")
	_main.call(&"go_title")
	_check(_race.state == S.TITLE, "go_title() did not return to the title")


# ---------------------------------------------------------------------------
# from run to run
# ---------------------------------------------------------------------------

func _test_persistence() -> void:
	# a known set, through the menu: AUTO, HIGH, eyes swapped, screen 2, HOLD, no rumble, muted
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _frames(2)
	_tap(JOY_BUTTON_X)
	_check(_open() and _sel() == SBS, "X did not open the settings")
	var wanted: Array = [[SBS, "AUTO"], [DEPTH, "HIGH"], [SWAP, "ON"], [SCREEN, "2  ·  3840 x 1080"], [FULLSCREEN, "ON"], [DRIFT, "HOLD"],
			[VIBRATION, "OFF"], [SOUND, "MUTED"]]
	for want: Array in wanted:
		_goto(int(want[0]))
		for _i in 3:
			if _value(int(want[0])) != str(want[1]):
				_tap(JOY_BUTTON_A)
		_check(_value(int(want[0])) == str(want[1]), "could not set row %d to %s (it shows %s)" % [want[0], want[1], _value(int(want[0]))])
	_tap(JOY_BUTTON_B)
	var written := FileAccess.get_file_as_string(_file)
	print("   the file after the menu closed:  %s" % written.replace("\n", " ").strip_edges())
	for line: String in ["[settings]", "sbs_mode=1", "sbs_depth=2", "swap_eyes=true", "screen=1", "fullscreen=true", "drift_tap=false", "vibration=false", "sound=false"]:
		_check(written.contains(line), "closing the menu did not write '%s': %s" % [line, written.replace("\n", " ")])
	await _free_main()

	# ---- a second run on the same file ------------------------------------------------------
	await _build_main()
	_check(_settings.sbs_mode == GameSettings.SBS_AUTO and _settings.sbs_depth == 2 and _settings.swap_eyes and _settings.screen == 1 and _settings.fullscreen
			and not _settings.drift_tap and not _settings.vibration and not _settings.sound, "second run: the settings did not come back from the file")
	_check(_stereo.mode == StereoRig.Mode.AUTO and _stereo.is_active(), "second run: the 3D mode was not applied to the rig at the start (mode %d)" % _stereo.mode)
	_check(is_equal_approx(_stereo.depth, 1.0) and _stereo.swap_eyes, "second run: depth and swap were not applied to the rig (%.2f, %s)" % [_stereo.depth, _stereo.swap_eyes])
	_check(not _driver.drift_toggle and _hud.drift_hold and _audio.is_muted() and _window.is_fullscreen(),
			"second run: drift HOLD / muted / fullscreen were not applied at the start (toggle %s, muted %s, fullscreen %s)" % [_driver.drift_toggle, _audio.is_muted(), _window.is_fullscreen()])
	_check(_race.state == S.TITLE and not _open(), "second run: not on the title")
	_axis(JOY_AXIS_LEFT_X, 0.9)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_tap(JOY_BUTTON_X)
	_check(_open() and _value(SBS) == "AUTO" and _value(DEPTH) == "HIGH" and _value(SWAP) == "ON" and _value(FULLSCREEN) == "ON" and _value(DRIFT) == "HOLD"
			and _value(VIBRATION) == "OFF" and _value(SOUND) == "MUTED", "second run: the card does not show the saved values: %s" % str(_hud.settings_rows))
	# screen 2 was saved, there is one screen now: the window stays, the choice is kept
	_check(_value(SCREEN).begins_with("1  ·  ") and _settings.screen == 1, "second run: a saved screen that is not there should be left alone (%s, saved %d)" % [_value(SCREEN), _settings.screen])
	_tap(JOY_BUTTON_B)
	# M outside the menu writes through, and to the file
	_key(KEY_M)
	_check(not _audio.is_muted() and _settings.sound and FileAccess.get_file_as_string(_file).contains("sound=true"), "M did not write through to the settings and their file")
	_key(KEY_F)
	_check(not _window.is_fullscreen() and not _settings.fullscreen and FileAccess.get_file_as_string(_file).contains("fullscreen=false"), "F did not write through to the settings and their file")
	await _free_main()

	# ---- a third run on a file that is not a settings file any more -----------------------------
	_write(_file, PackedByteArray([0x5b, 0x73, 0x65, 0x74, 0x00, 0xff, 0xfe, 0x3d, 0x3d, 0x0a, 0x22, 0x22, 0x22, 0x5b]))
	await _build_main()
	_check(_settings.sbs_mode == GameSettings.SBS_OFF and _settings.sbs_depth == 1 and not _settings.swap_eyes and _settings.screen == GameSettings.SCREEN_ANY
			and _settings.drift_tap and _settings.vibration and _settings.sound and not _settings.fullscreen, "third run: a corrupt file did not load as the defaults")
	_check(_stereo.mode == StereoRig.Mode.OFF and not _stereo.is_active() and _driver.drift_toggle and not _audio.is_muted() and not _hud.drift_hold,
			"third run: the defaults were not applied (rig mode %d)" % _stereo.mode)
	# and the next change replaces it with a sound one
	_axis(JOY_AXIS_LEFT_X, 0.9)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_tap(JOY_BUTTON_X)
	_tap(JOY_BUTTON_A)
	_tap(JOY_BUTTON_B)
	var mended := GameSettings.new()
	mended.path = _file
	_check(mended.load() and mended.sbs_mode == GameSettings.SBS_AUTO, "the corrupt file was not replaced by a sound one on the next change")
