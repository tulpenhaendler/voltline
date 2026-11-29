extends SceneTree
## More than one level (DESIGN.md section 13): the catalogue, Level by id, and the level
## select of the title screen on the real main scene, headless, with real key and pad
## events (as tests/test_race_main.gd and tests/test_race_gamepad.gd send them).
##
## A small second level (tests/fake_level_layout.gd: DemoTrack as a layout) is registered
## before the main scene is made. It is the last level of the catalogue and Coilspire the
## first, and every step taken here goes BACK from Coilspire (round to the last) or ON
## from the test level (round to the first): the test is the same however many levels
## the game has in between.
##   - LevelCatalog: ids in menu order, titles, layouts, wrapping, register / unregister;
##     the Level statics by id (an unknown id means Coilspire, silently); a level without
##     a dresser gets the plain road, one with a dresser is dressed by it, and the
##     batteries come after either; a battery that carries "fork" stands on that fork's
##     alt lap; GameSettings.level and its file (a file without the key still loads)
##   - the game opens on Coilspire; with two levels the title card has the selector
##   - a step changes the level, the race's track, the title, the minimap and the battery
##     nodes; the race, the karts, the camera, the HUD, the sound and the stereo rig are
##     the objects they were; the title stays up and the attract race runs on the new lap;
##     a step back gives Coilspire exactly as it was. Arrows, A D, D-pad, LB RB step;
##     the stick, the other keys and buttons, a held key and a release do not
##   - nothing steps while the settings are open, in the countdown, in a race, in the
##     pause menu or on the results
##   - Enter on the second level: a clean grid, its own section names, and the player (on
##     the autopilot) completes the lap; back on the title a step works at once; two steps
##     in one moment, a step and Enter in one moment
##   - ten round trips leave the same count of nodes, orphans and signal connections, and
##     a race replays exactly after a trip through the other level
##   - the choice is written with the settings when a race starts, when the settings menu
##     closes and when the game quits (not by a step alone, and nothing at start-up); a
##     second run on the file opens on the second level; VOLTLINE_LEVEL overrides the file
##     (by id and by place) without changing it; a place that is not there opens Coilspire
##   - the player's real user://settings.cfg is neither created nor changed
##
##   godot --headless --path . --script res://tests/test_race_levels.gd

const DT := 1.0 / 120.0
const S := RaceManager.State
const PAD := 1
const FakeLayout := preload("res://tests/fake_level_layout.gd")
const FAKE := FakeLayout.ID
const COIL := LevelCatalog.COILSPIRE
const TAIPEI_LAYOUT := "res://level/taipei/taipei_layout.gd"

## Stands in for a TrackFork: all Level looks at is its alt lap.
class FakeFork extends RefCounted:
	var alt: TrackPath

var _fails: PackedStringArray = PackedStringArray()
var _file: String                    # this run's settings file (VOLTLINE_SETTINGS)
var _real_file: String               # the player's own: must not be touched
var _real_before: String
var _ids_before: Array[StringName] = []      # the catalogue before the test level went in
var _fake_index: int = -1            # its place in the catalogue: the last
var _main: Node
var _race: RaceManager
var _hud: Hud
var _audio: AudioDirector
var _player: Kart
var _camera: ChaseCamera
var _stereo: StereoRig
var _driver: PlayerDriver
var _settings: GameSettings
var _karts: Array = []
var _coil: TrackPath                 # Coilspire as the game first built it
var _coil_map: PackedVector2Array
var _coil_children: PackedStringArray
var _starts: int = 0                 # countdowns begun, and how many of them on a clean grid
var _clean_starts: int = 0
var _sections: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 60:
		_fails.append(msg)
		print("  FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


# ---------------------------------------------------------------------------
# input and time
# ---------------------------------------------------------------------------

func _key_event(code: Key, pressed: bool, echo: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	ev.echo = echo
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _key(code: Key) -> void:
	_key_event(code, true)
	_key_event(code, false)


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
# the game
# ---------------------------------------------------------------------------

func _level() -> Level:
	return _main.get("level")


func _boot() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(3)
	_race = _main.get("race")
	_hud = _main.get("hud")
	_audio = _main.get("audio")
	_player = _main.get("player")
	_camera = _main.get("camera")
	_stereo = _main.get("stereo")
	_driver = _main.get("player_driver")
	_settings = _main.get("settings")
	_karts = _race.karts.duplicate()
	_main.set("results_delay", 0.05)
	_audio.wait_until_ready()
	_starts = 0
	_clean_starts = 0
	_race.state_changed.connect(_on_state)
	_race.section_entered.connect(func(section_name: String) -> void: _sections.append(section_name))


func _free_main() -> void:
	await _audio.shutdown()
	_main.queue_free()
	await _frames(2)


# Every countdown must begin on a clean grid of the level that is up.
func _on_state(st: int) -> void:
	if st != S.COUNTDOWN:
		return
	_starts += 1
	var lv := _level()
	var ok := _race.track == lv.track and _race.field.items.size() == lv.batteries.size() \
			and _race.field.available_count() == _race.field.items.size() and absf(_race.countdown - 4.2) < 1.0e-6 and _race.clock == 0.0
	for k: Kart in _race.karts:
		ok = ok and k.track == lv.track and k.control_locked and not k.finished and k.overdrive_charge == 0.0 and k.progress < 0.0 \
				and k.speed == 0.0 and k.lap == 0 and k.lap_times.is_empty() and not k.respawning and k.grounded and k.drift_dir == 0 \
				and k.boost_time == 0.0 and k.pos.is_finite() and lv.track.has_surface(k.s) and absf(k.x) < lv.track.half_width_at(k.s)
	if ok:
		_clean_starts += 1
	else:
		_check(false, "a start on '%s' did not hand out a clean grid (batteries %d of %d, countdown %.2f, player progress %.1f, speed %.2f)" % [
				lv.level_id, _race.field.available_count(), lv.batteries.size(), _race.countdown, _player.progress, _player.speed])


func _banner_texts() -> String:
	var texts := PackedStringArray([_hud.banner])
	for b: Dictionary in _hud.get("_banner_queue"):
		texts.append(str(b["text"]))
	return " | ".join(texts)


func _child_names(node: Node) -> PackedStringArray:
	var names := PackedStringArray()
	for c in node.get_children():
		names.append(String(c.name))
	return names


func _same_nodes(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not is_same(a[i], b[i]):
			return false
	return true


# What a step must leave alone: the same race, karts, camera, HUD, sound and stereo rig,
# the title up, nothing paused, one Level (the first child of World), every kart on its lap.
func _same_game(what: String) -> void:
	var lv := _level()
	_check(is_same(_main.get("race"), _race) and is_same(_main.get("player"), _player) and is_same(_main.get("hud"), _hud)
			and is_same(_main.get("audio"), _audio) and is_same(_main.get("camera"), _camera) and is_same(_main.get("stereo"), _stereo)
			and is_same(_main.get("player_driver"), _driver) and is_same(_main.get("settings"), _settings),
			"%s: the race, the player, the HUD, the sound, the camera, the stereo rig, the driver or the settings are not the objects they were" % what)
	_check(_same_nodes(_race.karts, _karts) and is_same(_race.player, _player) and _race.driver_of(_player) != null,
			"%s: the karts of the race are not the six it had" % what)
	_check(_race.state == S.TITLE and _hud.is_title_visible() and not _race.paused and not paused and not _hud.is_results_visible()
			and not bool(_main.get("settings_open")) and not bool(_main.get("_quitting")),
			"%s: not on the plain title screen (state %d, paused %s)" % [what, _race.state, _race.paused])
	var world: Node = _main.get("world")
	_check(_child_names(world) == PackedStringArray(["Level", "Race", "ChaseCamera"]) and world.get_child(0) == lv,
			"%s: World holds %s" % [what, str(_child_names(world))])
	_check(lv.built and lv.is_inside_tree() and lv.battery_nodes.size() == lv.batteries.size() and _same_nodes(_race.field.nodes, lv.battery_nodes),
			"%s: the race's battery nodes are not the level's" % what)
	for node in lv.battery_nodes:
		_check(is_instance_valid(node) and node.is_inside_tree() and lv.is_ancestor_of(node), "%s: a battery node is not under the level" % what)
	_check(_race.track == lv.track and _hud.track == lv.track and _race.grid_slots == lv.grid_slots and _race.sections == lv.sections
			and _race.boost_pads == lv.boost_pads, "%s: the race or the HUD is not on the level's lap and placements" % what)
	for k: Kart in _race.karts:
		_check(k.track == lv.track and k.pos.is_finite() and k.vel.is_finite(), "%s: %s is not on the level's lap" % [what, k.display_name])
	_check(_camera.current and _race.karts.has(_camera.kart), "%s: the camera is not with a kart of the race" % what)
	_check(_hud.track_count == LevelCatalog.ids().size() and _hud.track_title == LevelCatalog.title(lv.level_id),
			"%s: the title card says '%s', %d tracks" % [what, _hud.track_title, _hud.track_count])


func _on_coilspire(what: String) -> void:
	var lv := _level()
	_check(lv.level_id == COIL, "%s: the level is '%s', not Coilspire" % [what, lv.level_id])
	if lv.level_id != COIL:
		return
	_check(lv.track == _coil and _race.track == _coil and lv.battery_nodes.size() == 23 and _race.field.items.size() == 23
			and lv.sections.size() == 11, "%s: Coilspire is not as it was (%d battery nodes, lap %.1f m)" % [what, lv.battery_nodes.size(), lv.track.length])
	_check(_hud.track_title == "Coilspire Circuit" and _hud.map_pts == _coil_map, "%s: the title or the minimap is not Coilspire's" % what)
	_check(_child_names(lv) == _coil_children and lv.scenery != null, "%s: the level's nodes are %s, at first %s" % [what, str(_child_names(lv)), str(_coil_children)])
	_check(str(_main.get("drift_hint_section")) == "Capacitor Curve", "%s: the drift hint is given at '%s'" % [what, _main.get("drift_hint_section")])
	_same_game(what)


func _on_fake(what: String) -> void:
	var lv := _level()
	_check(lv.level_id == FAKE, "%s: the level is '%s', not the test level" % [what, lv.level_id])
	if lv.level_id != FAKE:
		return
	var lap: TrackPath = FakeLayout.track()
	_check(lv.track == lap and _race.track == lap and lap != _coil and lv.battery_nodes.size() == 5 and _race.field.items.size() == 5
			and lv.sections.size() == FakeLayout.SECTIONS.size() and lv.grid_slots.size() == 8 and lv.boost_pads.size() == 1,
			"%s: the test level is not what its layout says (%d battery nodes, lap %.1f m)" % [what, lv.battery_nodes.size(), lv.track.length])
	_check(_hud.track_title == "Demo Loop" and _hud.map_pts != _coil_map and _hud.map_pts.size() > 100 and _hud.map_start.size() == 2,
			"%s: the title ('%s') or the minimap (%d points) is not the test level's" % [what, _hud.track_title, _hud.map_pts.size()])
	_check(_child_names(lv).slice(1) == PackedStringArray(["Sun", "Track", "Batteries"]) and lv.scenery == null and lv.environment != null,
			"%s: a level without a dresser should be sky, Sun, Track and Batteries, it is %s" % [what, str(_child_names(lv))])
	_check(lv.placements.has("section_names"), "%s: the level did not keep the layout's section_names" % what)
	_check(str(_main.get("drift_hint_section")) == "Right Turn", "%s: the drift hint is given at '%s'" % [what, _main.get("drift_hint_section")])
	_same_game(what)


# The attract race runs on the lap that is up: every kart moves, and stays finite.
# `fresh`: called in the moment of a step, when every kart must be standing on the grid
# of the new lap and the camera be with the player.
func _attract_runs(what: String, fresh: bool = true) -> void:
	var from: Array[float] = []
	for k: Kart in _race.karts:
		from.append(k.progress)
		if fresh:
			_check(k.progress < 0.0 and absf(k.speed) < 0.01, "%s: %s is not on the grid (progress %.1f, speed %.1f)" % [what, k.display_name, k.progress, k.speed])
	if fresh:
		_check(_camera.kart == _player, "%s: the camera is not with the player" % what)
	_ff(4.0)
	for i in _race.karts.size():
		var k: Kart = _race.karts[i]
		_check(k.progress - from[i] > 20.0 and k.pos.is_finite() and k.vel.is_finite() and k.track == _race.track,
				"%s: %s covered %.1f m of the attract race in 4 s" % [what, k.display_name, k.progress - from[i]])
	_check(_race.state == S.TITLE and _hud.is_title_visible(), "%s: the attract race left the title" % what)


# Keys and buttons that must not change the level where the game is now.
func _nothing_steps(what: String) -> void:
	var lv := _level()
	var state := _race.state
	for code: Key in [KEY_LEFT, KEY_RIGHT, KEY_A, KEY_D]:
		_key(code)
	for button: JoyButton in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		_tap(button)
	_check(is_instance_valid(lv) and is_same(_level(), lv) and _race.track == lv.track, "%s: a key or a button changed the level" % what)
	_check(_race.state == state, "%s: the level keys changed the state of the race (%d -> %d)" % [what, state, _race.state])


# The player's own settings file: "absent", or its modification time and size.
func _real_state() -> String:
	if not FileAccess.file_exists(_real_file):
		return "absent"
	var f := FileAccess.open(_real_file, FileAccess.READ)
	return "%d / %d bytes" % [FileAccess.get_modified_time(_real_file), f.get_length() if f != null else -1]


# The level this run's settings file holds: -1 without a file.
func _file_level() -> int:
	if not FileAccess.file_exists(_file):
		return -1
	var s := GameSettings.new()
	s.path = _file
	return s.level if s.load() else -1


# ---------------------------------------------------------------------------

func _run() -> void:
	await process_frame
	_real_file = ProjectSettings.globalize_path(GameSettings.FILE)
	_real_before = _real_state()
	_file = OS.get_temp_dir().path_join("voltline_test_levels_%d.cfg" % OS.get_process_id())
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)

	_test_catalog()                  # leaves the test level registered
	_test_level()
	_test_fork_battery()
	_test_settings_key()

	OS.set_environment(GameSettings.ENV, _file)
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	OS.set_environment("VOLTLINE_LEVEL", "")
	var quitting := false
	if _fails.is_empty():
		await _boot()
		_check(_race != null and _hud != null and _audio != null and _player != null and _level() != null, "main did not build everything")
	if _fails.is_empty():
		await _test_default()
		await _test_steps()
		await _test_not_elsewhere()
		await _test_race_on_second()
		await _test_hammered()
		await _test_round_trips()
		await _test_persistence()
		quitting = bool(_main.get("_quitting"))

	_check(_real_state() == _real_before, "the player's own settings file was touched: %s -> %s" % [_real_before, _real_state()])
	OS.set_environment(GameSettings.ENV, "")
	OS.set_environment("VOLTLINE_AUTOPILOT", "")
	OS.set_environment("VOLTLINE_LEVEL", "")
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)
	LevelCatalog.unregister(FAKE)
	_check(not LevelCatalog.has(FAKE) and LevelCatalog.ids() == _ids_before, "unregister() did not take the test level out: %s" % str(LevelCatalog.ids()))
	if _fails.is_empty():
		print("TEST race_levels: PASS")
	else:
		print("TEST race_levels: FAIL %d checks" % _fails.size())
	if quitting:
		return                           # the last part closed the game the way the player does: it quits by itself
	if _main != null:
		await _free_main()
	quit(0 if _fails.is_empty() else 1)


# ---------------------------------------------------------------------------
# the catalogue and Level, without the game
# ---------------------------------------------------------------------------

func _test_catalog() -> void:
	_ids_before = LevelCatalog.ids()
	var taipei := ResourceLoader.exists(TAIPEI_LAYOUT)
	var want: Array[StringName] = [COIL]
	if taipei:
		want.append(LevelCatalog.NEO_TAIPEI)
	_check(_ids_before == want and LevelCatalog.DEFAULT == COIL, "the catalogue lists %s, expected %s" % [str(_ids_before), str(want)])
	_check(LevelCatalog.has(COIL) and LevelCatalog.title(COIL) == "Coilspire Circuit" and LevelCatalog.layout(COIL) == CoilspireLayout
			and LevelCatalog.dresser(COIL) == null and LevelCatalog.index_of(COIL) == 0, "Coilspire's entry is wrong")
	_check(LevelCatalog.has(LevelCatalog.NEO_TAIPEI) == taipei, "Neo Taipei must be listed exactly when its layout script is in the project")
	_check(not LevelCatalog.has(&"nowhere") and LevelCatalog.index_of(&"nowhere") == -1 and LevelCatalog.title(&"nowhere") == ""
			and LevelCatalog.layout(&"nowhere") == null and LevelCatalog.dresser(&"nowhere") == null, "an unknown id is not unknown")
	_check(not LevelCatalog.has(FAKE), "the test level is in the catalogue before it was registered")
	# an entry without a layout script is not taken
	LevelCatalog.register(FAKE, {"title": "No Layout"})
	LevelCatalog.register(FAKE, {"layout": "res://tests/no_such_layout.gd"})
	_check(not LevelCatalog.has(FAKE) and LevelCatalog.ids() == _ids_before, "an entry without a layout script was registered")

	LevelCatalog.register(FAKE, {"layout": FakeLayout})
	var ids := LevelCatalog.ids()
	_fake_index = LevelCatalog.index_of(FAKE)
	_check(ids.size() == _ids_before.size() + 1 and ids.slice(0, _ids_before.size()) == _ids_before and _fake_index == ids.size() - 1,
			"a registered level should be listed after the built-in ones: %s" % str(ids))
	_check(LevelCatalog.has(FAKE) and LevelCatalog.title(FAKE) == "Demo Loop" and LevelCatalog.layout(FAKE) == FakeLayout
			and LevelCatalog.dresser(FAKE) == null, "the registered entry is wrong (title '%s')" % LevelCatalog.title(FAKE))
	_check(LevelCatalog.id_at(_fake_index) == FAKE and LevelCatalog.id_at(_fake_index + 1) == COIL and LevelCatalog.id_at(-1) == FAKE
			and LevelCatalog.id_at(0) == COIL and LevelCatalog.id_at(ids.size() * 3) == COIL, "id_at() does not wrap round")
	_check(str(LevelCatalog.constant(FAKE, &"DRIFT_HINT_SECTION", "none")) == "Right Turn"
			and str(LevelCatalog.constant(COIL, &"DRIFT_HINT_SECTION", "none")) == "none", "constant() does not read the layout's constants")
	# the same id again: a new entry in the same place; a title of its own wins over the layout's
	LevelCatalog.register(FAKE, {"title": "Demo Loop II", "layout": FakeLayout, "dresser": FakeLayout})
	_check(LevelCatalog.ids() == ids and LevelCatalog.title(FAKE) == "Demo Loop II" and LevelCatalog.dresser(FAKE) == FakeLayout,
			"registering an id again should replace its entry where it is")

	# the statics of Level by id; without one they mean Coilspire, as they always have
	var coil := Level.make_track()
	var lap := Level.make_track(FAKE)
	_check(coil == CoilspireLayout.track() and coil == Level.make_track(COIL) and lap == FakeLayout.track() and lap != coil,
			"Level.make_track(id) does not give the level's cached lap")
	_check(Level.make_placements(coil)["batteries"].size() == 23 and Level.make_placements(lap, FAKE)["batteries"].size() == 5
			and Level.make_placements(lap, FAKE).has("section_names"), "Level.make_placements(t, id) is not the layout's")
	_check(Level.make_features().has("loop_in") and Level.make_features(FAKE).has("turn_right") and not Level.make_features(FAKE).has("loop_in"),
			"Level.make_features(id) is not the layout's")
	var keys: Array = Level.make_hints(coil).keys()
	var fake_keys: Array = Level.make_hints(lap, FAKE).keys()
	keys.sort()
	fake_keys.sort()
	_check(keys == fake_keys and keys.size() == 5, "Level.make_hints(t, id): keys %s, Coilspire's are %s" % [str(fake_keys), str(keys)])
	# an id the catalogue does not know means Coilspire too, and says nothing (an error
	# line in the log would fail this test)
	_check(Level.make_track(&"nowhere") == coil and Level.make_placements(coil, &"nowhere")["batteries"].size() == 23
			and Level.make_features(&"nowhere").has("loop_in") and Level.make_hints(coil, &"nowhere").has("corners"),
			"the Level statics should fall back to Coilspire for an unknown id")
	# the test level is sound: grid behind the line on road, batteries and the pad on road
	var pl := Level.make_placements(lap, FAKE)
	for slot: Dictionary in pl["grid_slots"]:
		_check(lap.s_diff(float(slot["s"]), 0.0) < 0.0 and lap.has_surface(slot["s"]) and absf(float(slot["x"])) < lap.half_width_at(slot["s"]) - 1.0,
				"test level: the grid slot at s %.1f is not on road behind the line" % float(slot["s"]))
	for b: Dictionary in pl["batteries"]:
		_check(lap.has_surface(b["s"]) and absf(float(b["x"])) < lap.half_width_at(b["s"]), "test level: the battery at s %.1f is off the road" % float(b["s"]))
	var sec: Array = pl["sections"]
	_check(sec.size() == 13 and float(sec[0]["s0"]) == 0.0 and is_equal_approx(float(sec[12]["s1"]), lap.length), "test level: the sections do not cover the lap")


func _test_level() -> void:
	# with a dresser (the entry registered last): the dresser is given the level complete
	# but for its batteries, and Level adds those afterwards
	var dressed := Level.new()
	dressed.level_id = FAKE
	root.add_child(dressed)
	dressed.build()
	var holder := dressed.get_node_or_null("FakeDress")
	_check(_child_names(dressed) == PackedStringArray(["FakeDress", "Batteries"]) and holder != null,
			"a level with a dresser should hold what the dresser added, then the batteries: %s" % str(_child_names(dressed)))
	if holder != null:
		_check(holder.get_meta(&"had") == [FAKE, true, true, true, 0], "the dresser was called with %s" % str(holder.get_meta(&"had")))
	_check(dressed.battery_nodes.size() == 5 and dressed.track_root != null and dressed.environment == null and dressed.scenery == null,
			"a dressed level: %d battery nodes" % dressed.battery_nodes.size())
	for i in dressed.battery_nodes.size():
		var want := dressed.track.to_world(dressed.batteries[i]["s"], dressed.batteries[i]["x"], dressed.batteries[i]["h"])
		_check(dressed.battery_nodes[i].transform.origin.distance_to(want) < 0.01 and dressed.battery_position(i).distance_to(want) < 0.001
				and dressed.battery_nodes[i].get_node_or_null("Marker") != null, "dressed level: battery %d is not on its (s, x, h) with a marker under it" % i)
	var count := dressed.get_child_count()
	dressed.build()
	_check(dressed.get_child_count() == count, "build() twice added nodes")
	dressed.free()

	# back to the plain entry: the game below runs on that one
	LevelCatalog.register(FAKE, {"layout": FakeLayout})
	_check(LevelCatalog.title(FAKE) == "Demo Loop" and LevelCatalog.dresser(FAKE) == null and LevelCatalog.index_of(FAKE) == _fake_index,
			"registering the plain entry again did not replace the dressed one")

	# a level that is not there builds as Coilspire, and its id says so
	var lost := Level.new()
	lost.level_id = &"nowhere"
	root.add_child(lost)
	lost.build()
	_check(lost.level_id == COIL and lost.track == Level.make_track() and lost.battery_nodes.size() == 23 and lost.scenery != null
			and _child_names(lost).slice(1) == PackedStringArray(["Sun", "Track", "Scenery", "Batteries"]),
			"a Level with an unknown id should build Coilspire: it is '%s' with %s" % [lost.level_id, str(_child_names(lost))])
	lost.free()


# The settings key the choice is kept in: a whole number, 0 unless the file says otherwise.
func _test_settings_key() -> void:
	var s := GameSettings.new()
	_check(s.level == 0 and GameSettings.KEYS.back() == &"level" and int(s.defaults[&"level"]) == 0, "GameSettings.level should be the last key and 0 by default")
	var seen: Array[StringName] = []
	s.changed.connect(func(key: StringName) -> void: seen.append(key))
	s.level = 2
	s.level = 2
	s.level = 99                     # clamped to the range
	_check(seen == [&"level", &"level"] and s.level == int(GameSettings.RANGES[&"level"][1]) and s.dirty, "setting level: changed %s, value %d" % [str(seen), s.level])
	s.level = -4
	_check(s.level == 0, "a negative level should clamp to 0, it is %d" % s.level)
	s.level = 3
	s.path = _file
	_check(s.save() and FileAccess.get_file_as_string(_file).contains("level=3"), "save() did not write level=3: %s" % FileAccess.get_file_as_string(_file).replace("\n", " "))
	# a file from before the key (every settings file there is) loads, with level 0; a
	# value of the wrong kind or out of range gives 0 and leaves the rest of the file alone
	for item: Array in [["sound=false\n", 0], ["sound=false\nlevel=1\n", 1], ["sound=false\nlevel=15\n", 15], ["sound=false\nlevel=99\n", 0],
			["sound=false\nlevel=-1\n", 0], ["sound=false\nlevel=true\n", 0]]:
		var f := FileAccess.open(_file, FileAccess.WRITE)
		f.store_string("[settings]\n\n" + str(item[0]))
		f.close()
		var back := GameSettings.new()
		back.path = _file
		_check(back.load() and back.level == int(item[1]) and not back.sound and not back.dirty,
				"a settings file with '%s' loaded as level %d, sound %s" % [str(item[0]).replace("\n", " ").strip_edges(), back.level, back.sound])
	DirAccess.remove_absolute(_file)


# A copy of a lap that has a `forks` list (TrackPath gets one with DESIGN.md section 12;
# until it has, a subclass made here stands in).
func _with_forks(src: TrackPath, forks: Array) -> TrackPath:
	var dst: TrackPath
	if &"forks" in src:
		dst = TrackPath.new()
	else:
		var script := GDScript.new()
		script.source_code = "extends TrackPath\nvar forks: Array = []\n"
		script.reload()
		dst = script.new()
	for p: Dictionary in src.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			dst.set(p["name"], src.get(p["name"]))
	dst.set(&"forks", forks)
	return dst


# A battery that carries "fork": <index> stands on track.forks[index].alt, and the ring
# on the road under it is there when THAT lap has road there.
func _test_fork_battery() -> void:
	# the alt lap: a strip 60 m up with a hole from 20 to 30 m (the main lap has road at those s)
	var b := TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(0.0, 60.0, 0.0)), 1.0, 8.0)
	b.straight(20.0)
	b.surface(false)
	b.straight(10.0)
	b.surface(true)
	b.straight(20.0)
	var fork := FakeFork.new()
	fork.alt = b.build(false)
	var lap := _with_forks(FakeLayout.track(), [fork])
	var lv := Level.new()
	root.add_child(lv)
	lv.track = lap
	var list: Array[Dictionary] = [
		{"s": 12.0, "x": 1.0, "h": 0.9, "kind": 0, "where": ""},
		{"s": 10.0, "x": 2.0, "h": 0.9, "kind": 0, "where": "", "fork": 0},
		{"s": 25.0, "x": 0.0, "h": 1.0, "kind": 1, "where": "", "fork": 0},
		{"s": 14.0, "x": 0.0, "h": 0.9, "kind": 0, "where": "", "fork": 7},
	]
	lv.batteries = list
	lv.call(&"_build_batteries")
	_check(lv.lap_of(list[0]) == lap and lv.lap_of(list[1]) == fork.alt and lv.lap_of(list[2]) == fork.alt and lv.lap_of(list[3]) == lap,
			"lap_of(): a battery with \"fork\" belongs to that fork's alt lap, one without (or with a fork that is not there) to the main lap")
	_check(lv.battery_nodes.size() == 4, "%d battery nodes for 4 batteries" % lv.battery_nodes.size())
	for i in lv.battery_nodes.size():
		var on: TrackPath = fork.alt if (i == 1 or i == 2) else lap
		var want := on.to_world(list[i]["s"], list[i]["x"], list[i]["h"])
		var node := lv.battery_nodes[i]
		_check(node.transform.origin.distance_to(want) < 0.01 and lv.battery_position(i).distance_to(want) < 0.001
				and lv.battery_transform(i).basis.y.dot(on.up_at(list[i]["s"])) > 0.999, "battery %d is not on its lap at its (s, x, h)" % i)
		_check((node.get_node_or_null("Marker") != null) == (i != 2), "battery %d: the ring on the road should be there exactly when its own lap has road under it" % i)
	lv.free()


# ---------------------------------------------------------------------------
# the game opens on Coilspire
# ---------------------------------------------------------------------------

func _test_default() -> void:
	var lv := _level()
	_coil = lv.track
	_coil_map = _hud.map_pts.duplicate()
	_coil_children = _child_names(lv)
	_check(lv.level_id == COIL and _coil == Level.make_track() and is_same(_race.track, _coil), "the game did not open on Coilspire (level '%s')" % lv.level_id)
	_check(_coil_children.size() == 5 and _coil_children.slice(1) == PackedStringArray(["Sun", "Track", "Scenery", "Batteries"]),
			"Coilspire's nodes are %s" % str(_coil_children))
	_check(_hud.track_count == LevelCatalog.ids().size() and _hud.track_count >= 2, "the title card knows of %d tracks, the catalogue has %d" % [_hud.track_count, LevelCatalog.ids().size()])
	_check(_settings.path == _file and _settings.level == 0 and not _settings.dirty and not FileAccess.file_exists(_file),
			"start-up touched the settings (level %d, dirty %s, file there: %s)" % [_settings.level, _settings.dirty, FileAccess.file_exists(_file)])
	_on_coilspire("at the start")
	_attract_runs("at the start", false)
	# the selector is drawn: a second or so of real frames with it up, keys and pad prompts
	await _frames(20)
	_tap(JOY_BUTTON_DPAD_UP)
	_check(_hud.pad_mode, "a pad button did not bring the pad prompts")
	await _frames(20)
	_key(KEY_F13)
	_check(not _hud.pad_mode, "a key did not bring the keyboard prompts back")
	_on_coilspire("after the prompts changed")


# ---------------------------------------------------------------------------
# the steps
# ---------------------------------------------------------------------------

func _test_steps() -> void:
	var nodes0 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans0 := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var first: Level = _level()
	var first_battery: Node3D = first.battery_nodes[0]

	# Left from the first level: round to the last, the test level
	_key(KEY_LEFT)
	_check(not is_instance_valid(first) and not is_instance_valid(first_battery), "the level that was left is still there")
	_on_fake("Left")
	_attract_runs("Left")
	await _frames(3)
	_on_fake("Left, three frames on")
	_check(_settings.level == _fake_index and _settings.dirty and not FileAccess.file_exists(_file),
			"a step should note the choice (level %d, dirty %s) and write nothing yet" % [_settings.level, _settings.dirty])
	# the drift hint is the new level's: at its first bend, not at Coilspire's
	_player.lap = mini(_player.lap, 1)
	_main.call(&"_on_section_entered", "Capacitor Curve")
	_check(not _banner_texts().contains("DRIFT"), "the test level raised the drift hint at Coilspire's bend: %s" % _banner_texts())
	# through the race's own signal, which the HUD hears first (it queues the bend's name)
	_race.section_entered.emit("Right Turn")
	_check(_banner_texts().contains("STEER  TO  DRIFT"), "the test level did not raise the drift hint at its own first bend: %s" % _banner_texts())
	# the hint goes up as the bend begins, before the section's name, and the name follows it
	var order := _banner_texts().split(" | ")
	var hint_at := -1
	var name_at := -1
	for i in order.size():
		if hint_at < 0 and order[i].contains("STEER  TO  DRIFT"):
			hint_at = i
		if name_at < 0 and order[i] == "RIGHT TURN":
			name_at = i
	_check(hint_at >= 0 and name_at > hint_at, "the drift hint should come first and the bend's name after it: %s" % _banner_texts())

	# Right from the last: round to the first, and Coilspire is exactly as it was
	var second: Level = _level()
	_key(KEY_RIGHT)
	_check(not is_instance_valid(second), "the test level is still there after the step back")
	_on_coilspire("Right")
	_attract_runs("Right")
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) == nodes0 and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans0,
			"there and back left nodes behind: %d nodes (%d before), %d orphans (%d before)" % [int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), nodes0,
			int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), orphans0])
	_check(_settings.level == 0 and not FileAccess.file_exists(_file), "back on Coilspire: the settings say level %d" % _settings.level)

	# with exactly two levels, Right also goes from the first to the second and Left back
	if LevelCatalog.ids().size() == 2:
		_key(KEY_RIGHT)
		_on_fake("Right, two levels")
		_key(KEY_LEFT)
		_on_coilspire("Left, two levels")

	# A / D, the D-pad, LB / RB: each press one step
	_key(KEY_A)
	_on_fake("A")
	_key(KEY_D)
	_on_coilspire("D")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_on_fake("D-pad left")
	_check(_hud.pad_mode, "a D-pad press did not bring the pad prompts")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_on_coilspire("D-pad right")
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_on_fake("LB")
	_attract_runs("LB")
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_on_coilspire("RB")

	# select_level() and load_level() are what the keys call
	_main.call(&"select_level", -1)
	_on_fake("select_level(-1)")
	_main.call(&"select_level", 0)
	_main.call(&"load_level", FAKE)
	_main.call(&"load_level", &"nowhere")
	_on_fake("select_level(0), load_level() of the level that is up and of one that is not there")
	_main.call(&"load_level", COIL)
	_on_coilspire("load_level(coilspire)")

	# what does not step: the stick, the other sticks and triggers, every other key and
	# button of the title, a held key repeating, a release
	var lv := _level()
	for axis: JoyAxis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		for value: float in [-1.0, 1.0, 0.6, 0.0]:
			_axis(axis, value)
	for code: Key in [KEY_UP, KEY_DOWN, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT, KEY_E, KEY_R, KEY_TAB, KEY_F1, KEY_BACKSPACE, KEY_P]:
		_key(code)
	for button: JoyButton in [JOY_BUTTON_B, JOY_BUTTON_Y, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK]:
		_tap(button)
	_key_event(KEY_RIGHT, true, true)
	_key_event(KEY_RIGHT, false)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	_check(is_instance_valid(lv) and is_same(_level(), lv), "something other than a press of a level key changed the level")
	_on_coilspire("after everything that does not step")
	_check(not FileAccess.file_exists(_file), "the steps wrote the settings file")


# ---------------------------------------------------------------------------
# only on the title
# ---------------------------------------------------------------------------

func _test_not_elsewhere() -> void:
	# the settings menu has the keys: left / right change its value there (and back), LB / RB nothing
	_key(KEY_O)
	_check(bool(_main.get("settings_open")), "O did not open the settings")
	var lv := _level()
	_key(KEY_UP)                     # round to the last row, SOUND: left and right switch it off and on again
	_key(KEY_RIGHT)
	_check(not _settings.sound, "in the settings menu Right should change the value of the row (SOUND)")
	_key(KEY_LEFT)
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_main.call(&"select_level", 1)
	_main.call(&"load_level", FAKE)
	_check(bool(_main.get("settings_open")) and is_instance_valid(lv) and is_same(_level(), lv) and _settings.sound and _race.state == S.TITLE,
			"with the settings open a level key changed the level (or the menu lost the keys)")
	_tap(JOY_BUTTON_B)
	_check(not bool(_main.get("settings_open")), "B did not close the settings")
	# the menu closing writes the settings, the level with them
	_check(_file_level() == 0, "closing the settings should have written the file, with level 0 (it holds %d)" % _file_level())
	_on_coilspire("after the settings")

	# in the countdown, in the race, in the pause menu, on the results
	_key(KEY_ENTER)
	_check(_race.state == S.COUNTDOWN and _starts == 1 and _clean_starts == 1, "Enter did not start a clean countdown on Coilspire")
	_nothing_steps("countdown")
	_main.call(&"select_level", 1)
	_main.call(&"load_level", FAKE)
	_check(_level().level_id == COIL and _race.state == S.COUNTDOWN, "load_level() changed the level outside the title")
	_race.total_laps = 1
	_until(func() -> bool: return _race.state == S.RACING, 8.0)
	_ff(1.5)
	_nothing_steps("race")
	_key(KEY_P)
	_check(_race.paused, "P did not pause")
	_nothing_steps("pause menu")
	_main.call(&"load_level", FAKE)
	_check(_race.paused and _level().level_id == COIL, "load_level() changed the level under the pause menu")
	_key(KEY_P)
	_check(not _race.paused, "P did not resume")
	_until(func() -> bool: return _player.finished, 150.0)
	_check(_player.finished and _race.state == S.FINISHED, "the autopilot did not finish a lap of Coilspire")
	for _i in 60:
		if _hud.is_results_visible():
			break
		await process_frame
	_check(_hud.is_results_visible(), "the results card never came up")
	_nothing_steps("results")
	_check(_hud.is_results_visible() and _level().level_id == COIL, "the level keys did something on the results")
	_key(KEY_ESCAPE)
	_check(_race.state == S.TITLE, "Esc on the results did not go to the title")
	_on_coilspire("back from a race")


# ---------------------------------------------------------------------------
# a race on the second level
# ---------------------------------------------------------------------------

func _test_race_on_second() -> void:
	_key(KEY_LEFT)
	_on_fake("before the race")
	_check(_file_level() == 0, "the step wrote the settings file (it holds level %d)" % _file_level())
	var starts := _starts
	var clean := _clean_starts
	_sections.clear()
	_key(KEY_ENTER)
	_check(_race.state == S.COUNTDOWN and _starts == starts + 1 and _clean_starts == clean + 1 and not _hud.is_title_visible() and _hud.is_racing_hud_visible(),
			"Enter on the test level did not start a clean countdown (state %d)" % _race.state)
	_check(_file_level() == _fake_index, "starting a race should write the chosen level (%d) to the settings, the file holds %d" % [_fake_index, _file_level()])
	_check(_camera.kart == _player and _race.driver_of(_player) is AIDriver, "the camera or the autopilot is not with the player")
	_race.total_laps = 1
	_check(_until(func() -> bool: return _race.state == S.RACING, 8.0), "the countdown on the test level never ended")
	_check(_until(func() -> bool: return _player.finished, 150.0), "the autopilot did not complete a lap of the test level (lap %d, s %.0f of %.0f)" % [
			_player.lap, _player.s, _race.track.length])
	_check(_player.lap_times.size() == 1 and _player.lap_times[0] > 10.0 and _player.lap_times[0] < 100.0 and _race.state == S.FINISHED,
			"the lap of the test level: times %s" % str(_player.lap_times))
	for k: Kart in _race.karts:
		_check(k.pos.is_finite() and k.vel.is_finite() and k.track == _race.track, "%s left the test level" % k.display_name)
	print("   a lap of the test level on the autopilot: %s s; sections announced: %s" % [str(_player.lap_times), ", ".join(_sections)])
	for want: String in ["Loop", "Corkscrew", "Narrows", "Right Turn", "Climb"]:
		_check(_sections.has(want), "the section '%s' of the test level was never announced: %s" % [want, ", ".join(_sections)])
	_check(not _sections.has("Capacitor Curve"), "a Coilspire section was announced on the test level")
	for _i in 60:
		if _hud.is_results_visible():
			break
		await process_frame
	_check(_hud.is_results_visible(), "the results card never came up on the test level")
	# to the title, and at once a step on: Coilspire again
	_key(KEY_ESCAPE)
	_on_fake("back from the race")
	_key(KEY_RIGHT)
	_on_coilspire("a step straight after the race")
	_attract_runs("a step straight after the race")


# ---------------------------------------------------------------------------
# keys faster than frames
# ---------------------------------------------------------------------------

func _test_hammered() -> void:
	var nodes0 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	# two steps in one moment
	_key(KEY_LEFT)
	_key(KEY_RIGHT)
	_on_coilspire("there and back in one moment")
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_on_fake("three steps in one moment")
	_attract_runs("three steps in one moment")
	# on to Coilspire and Enter in the same moment: the race is Coilspire's
	var starts := _starts
	var clean := _clean_starts
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_check(_race.state == S.COUNTDOWN and _level().level_id == COIL and _starts == starts + 1 and _clean_starts == clean + 1,
			"a step and Enter in one moment did not start a clean race on Coilspire")
	# pause, quit to the title, a step and Enter, all at once: the race is the test level's
	_key(KEY_P)
	_key(KEY_Q)
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	_check(_race.state == S.COUNTDOWN and _level().level_id == FAKE and _race.track == FakeLayout.track() and _starts == starts + 2 and _clean_starts == clean + 2,
			"quit to the title, a step and Enter in one moment did not start a clean race on the test level")
	_ff(6.0)
	_check(_race.state == S.RACING and _player.speed > 5.0, "the race started in one moment is not running (state %d, speed %.1f)" % [_race.state, _player.speed])
	_tap(JOY_BUTTON_START)
	_tap(JOY_BUTTON_BACK)
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_on_coilspire("Start, Back, RB in one moment")
	await _frames(3)
	_attract_runs("after the hammering", false)
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) == nodes0, "the hammering left nodes behind: %d, %d before" % [
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), nodes0])


# ---------------------------------------------------------------------------
# nothing piles up, nothing is carried over
# ---------------------------------------------------------------------------

func _connections(obj: Object) -> int:
	var n := 0
	for sig: Dictionary in obj.get_signal_list():
		n += obj.get_signal_connection_list(sig["name"]).size()
	return n


# What there is of the game (as tests/test_race_restarts.gd counts it).
func _census() -> Dictionary:
	var conn := _connections(_race) + _connections(_hud) + _connections(_audio) + _connections(_main) + _connections(_level())
	for k: Kart in _race.karts:
		conn += _connections(k)
	return {
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"connections": conn,
		"tree": root.get_child_count() + _main.find_children("*", "", true, false).size(),
	}


# The race as it goes, tick by tick: where every kart is and how fast.
func _trace(ticks: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for _i in ticks:
		_race.tick(DT)
		for k: Kart in _race.karts:
			out.append(Vector3(k.s, k.x, k.speed))
	return out


func _test_round_trips() -> void:
	# ten times there and back: the same count of everything
	await _frames(4)
	var base := _census()
	for i in 10:
		if i % 2 == 0:
			_key(KEY_LEFT)
		else:
			_tap(JOY_BUTTON_LEFT_SHOULDER)
		_ff(0.4)
		_key(KEY_D)
		_ff(0.4)
	_on_coilspire("ten round trips")
	await _frames(4)
	var last := _census()
	print("   on Coilspire's title: %s" % str(base))
	print("   after ten round trips: %s" % str(last))
	_check(int(last["nodes"]) == int(base["nodes"]) and int(last["tree"]) == int(base["tree"]) and int(last["orphans"]) <= int(base["orphans"])
			and int(last["connections"]) == int(base["connections"]) and int(last["resources"]) <= int(base["resources"]) + 20,
			"ten round trips left something behind: %s -> %s" % [str(base), str(last)])

	# a race replays exactly after a trip through the other level: no driver, kart or
	# battery remembers the lap it was on in between
	for id: StringName in [COIL, FAKE]:
		if _level().level_id != id:
			_main.call(&"load_level", id)
		_key(KEY_ENTER)
		var first := _trace(120 * 10)
		_key(KEY_P)
		_key(KEY_Q)
		_main.call(&"select_level", -1 if id == COIL else 1)
		_check(_level().level_id != id, "the step away from '%s' was not taken" % id)
		_trace(120 * 2)
		_main.call(&"load_level", id)
		_key(KEY_ENTER)
		var again := _trace(120 * 10)
		_check(_race.state == S.RACING and _level().level_id == id and first.size() == again.size() and first == again,
				"the race on '%s' did not replay exactly after a trip through another level" % id)
		_key(KEY_P)
		_key(KEY_Q)
	_main.call(&"load_level", COIL)
	_on_coilspire("after the replays")


# ---------------------------------------------------------------------------
# from run to run
# ---------------------------------------------------------------------------

func _test_persistence() -> void:
	# the first run ends with the test level chosen and a race started on it
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	_check(_level().level_id == FAKE and _file_level() == _fake_index, "the file should hold level %d now, it holds %d" % [_fake_index, _file_level()])
	await _free_main()

	# ---- a second run on that file: it opens on the second level -------------------------
	await _boot()
	_check(_settings.level == _fake_index and not _settings.dirty, "second run: the settings did not bring the level back (%d)" % _settings.level)
	_on_fake("second run")
	_attract_runs("second run", false)
	var text := FileAccess.get_file_as_string(_file)
	await _free_main()

	# ---- VOLTLINE_LEVEL, an id: that level, and the file is left alone -------------------
	OS.set_environment("VOLTLINE_LEVEL", String(COIL))
	await _boot()
	_check(_level().level_id == COIL and _settings.level == _fake_index and not _settings.dirty and _settings.path == _file,
			"VOLTLINE_LEVEL=coilspire: the level is '%s', the settings say %d" % [_level().level_id, _settings.level])
	_on_coilspire("VOLTLINE_LEVEL=coilspire")
	_key(KEY_ENTER)
	_check(_race.state == S.COUNTDOWN and _clean_starts == 1 and FileAccess.get_file_as_string(_file) == text,
			"VOLTLINE_LEVEL=coilspire: starting a race on the level it named rewrote the settings file")
	await _free_main()

	# ---- a place that is not there (a level that was taken out): Coilspire -----------------
	OS.set_environment("VOLTLINE_LEVEL", "")
	var f := FileAccess.open(_file, FileAccess.WRITE)
	f.store_string("[settings]\n\nsound=false\nlevel=9\n")
	f.close()
	await _boot()
	_check(_level().level_id == COIL and _settings.level == 9 and not _settings.sound and not _settings.dirty,
			"a stored level that is not there: the level is '%s', the settings say %d" % [_level().level_id, _settings.level])
	_on_coilspire("a stored level that is not there")
	await _free_main()

	# ---- VOLTLINE_LEVEL, a place; then the choice is written when the game closes ----------
	OS.set_environment("VOLTLINE_LEVEL", str(_fake_index))
	await _boot()
	_check(_settings.level == 9, "VOLTLINE_LEVEL=%d changed the stored level to %d" % [_fake_index, _settings.level])
	_on_fake("VOLTLINE_LEVEL=%d" % _fake_index)
	_key(KEY_RIGHT)
	_on_coilspire("the last step")
	_check(_file_level() == 9, "a step wrote the settings file (it holds level %d)" % _file_level())
	_main.call(&"quit_game")
	_check(bool(_main.get("_quitting")) and _file_level() == 0, "closing the game should write the chosen level (0), the file holds %d" % _file_level())
	# closing: no more steps
	_key(KEY_LEFT)
	_main.call(&"load_level", FAKE)
	_check(_level().level_id == COIL, "a step was taken while the game was closing")
