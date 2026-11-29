extends Node3D
## VOLTLINE — the game. Builds a level (one of LevelCatalog's: Coilspire Circuit until the
## player chooses another), the six karts, camera, HUD and sound, and runs the flow:
## title (the field races on AI behind the card) -> countdown -> race -> results -> again.
##
##   Main (this node, always processing so the keys work while paused)
##     World (pausable)
##       Level            road, scenery, batteries, sky; replaced when the player chooses another (load_level)
##       Race             RaceManager; the karts are its children
##       ChaseCamera
##     Hud                CanvasLayer
##     Stereo             StereoRig: side-by-side picture for 3D glasses (off unless the settings say so)
##     Audio              AudioDirector
##
## Keys beyond driving (GameInput): Enter starts / restarts, Esc or P pauses (Esc on the
## title quits), Backspace restarts and Q returns to the title while paused, M mutes,
## F toggles fullscreen, O opens the settings on the title and in the pause menu.
## Gamepad only (handhelds): A or Start starts / restarts, Start pauses, Y restarts and
## Back returns to the title while paused, Back on the title quits, X opens the settings
## on the title and in the pause menu. The prompts follow whichever device was used last
## (a pad that is there, or turns up, before any key is pressed counts as used), and an
## exported build opens fullscreen unless the settings say otherwise.
## With more than one level the title screen is also where the track is chosen: the left
## and right arrows or A and D, on a pad the D-pad or LB and RB, go through the levels
## (the stick does not), the race behind the card moves to the level shown, and the
## choice is kept with the settings.
## Settings (GameSettings, user://settings.cfg) are loaded before the first frame and
## applied at once when they change; the menu itself is a SettingsMenu shown on a HUD card.
## The race pauses by itself when the game loses the focus (a system overlay, another
## window), and a player driving back up the lap is told so, with the way out.
##
## Environment switches for automated runs (normal play sets none of them):
##   VOLTLINE_AUTOPILOT=1      the player's kart is driven by its AIDriver
##   VOLTLINE_AUTOSTART=1      skip the title, straight to the countdown
##   VOLTLINE_QUIT_AFTER=12    print the average frame time after that many seconds and quit
##   VOLTLINE_VSYNC=0          switch vsync and the frame-rate cap off (so the frame time is the real cost, not the display's)
##   VOLTLINE_LEVEL=<level>    start on that level, whatever the settings remember: an id of LevelCatalog
##                             ("coilspire", "neo_taipei") or its place in the menu (0 = the first)
##   VOLTLINE_SETTINGS=<file>  keep the settings in that file ("memory": in none). Without it a run with
##                             AUTOPILOT, AUTOSTART, QUIT_AFTER, WINDOWED or LEVEL, like every headless run, keeps
##                             them in memory: automated runs neither read nor write the player's settings

const MAX_FPS := 120                 ## frame-rate cap; vsync stays on, so a 60 Hz display still shows 60
const ATTRACT_SWITCH := 9.0          ## seconds the title-screen camera stays with one kart
const WRONG_WAY_AFTER := 1.0         ## seconds of driving back up the lap before the notice shows
const WRONG_WAY_SPEED := 5.0         ## m/s back up the lap that counts as driving, not as turning round
## The first bend of the lap, where the drift button is named, for a level whose layout
## does not say (a layout names its own with a constant DRIFT_HINT_SECTION): Coilspire's.
const DRIFT_HINT_SECTION := "Capacitor Curve"
const MENU_GUARD := 0.6              ## seconds after the settings close in which a press cannot restart, leave or quit
## GameSettings.sbs_mode -> StereoRig.mode
const STEREO_MODES: Array[int] = [StereoRig.Mode.OFF, StereoRig.Mode.AUTO, StereoRig.Mode.FULL, StereoRig.Mode.HALF]
## Metres ahead of the camera that sit at screen depth in 3D. The HUD is drawn at screen
## depth, so this is kept nearer than anything the HUD covers: the road at the bottom
## edge of the picture is about 4 m from the lens and the kart about 5 m, both then lie
## behind the HUD instead of poking through it.
const STEREO_CONVERGENCE := 4.2
## The settings that are about the window: applied before anything is built, the others once everything is.
const WINDOW_KEYS: Array[StringName] = [&"screen", &"fullscreen"]

var results_delay: float = 2.8       ## seconds between the player's finish and the results card

var world: Node3D
var level: Level
var race: RaceManager
var player: Kart
var player_driver: PlayerDriver
var camera: ChaseCamera
var hud: Hud
var audio: AudioDirector
var meter: FrameMeter
var settings: GameSettings           ## what the player has chosen; every change is applied by _apply_setting()
var window: GameWindow               ## fullscreen and the screen the game is on
var stereo: StereoRig                ## 3D for display glasses; follows the settings
var menu: SettingsMenu               ## the settings menu's list and selection
var settings_open: bool = false      ## the settings card is up (over the title or over the pause card)
var drift_hint_section: String = DRIFT_HINT_SECTION     ## display name of the first bend of the level that is up

var _results_in: float = -1.0
var _results_shown: bool = false
var _results_refresh: float = 0.0
var _attract_t: float = 0.0
var _attract_index: int = 0
var _quit_after: float = -1.0
var _quitting: bool = false
var _uptime: float = 0.0

var pad_mode: bool = false           ## the last input came from a gamepad: prompts show pad buttons
var _pad_device: int = 0
var _key_used: bool = false          ## a key has been pressed: a pad that connects later does not take the prompts over
var _wrong_way_t: float = 0.0        ## seconds the player has been driving back up the lap
var _results_at: float = 0.0         ## _uptime when the results card appeared
var _title_at: float = 0.0           ## _uptime when the title screen was entered
var _settings_closed_at: float = -10.0       ## _uptime when the settings menu was last closed
var _stick_device: int = -1          ## the pad whose stick is pushed in the settings menu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false
	GameInput.ensure_actions()
	_ensure_menu_actions()
	_load_settings()                 # first: the window is on its screen and at its size before anything is drawn

	world = Node3D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	_build_level(_start_level())

	race = RaceManager.new()
	race.name = "Race"
	world.add_child(race)
	race.setup(level.track, level.placements, level.battery_nodes)
	race.spawn_field()
	player = race.player
	player_driver = PlayerDriver.new(player)
	race.set_player_driver(player_driver)
	race.player_autopilot = _env_on("VOLTLINE_AUTOPILOT")

	camera = ChaseCamera.new(player)
	camera.name = "ChaseCamera"
	world.add_child(camera)
	camera.make_current()

	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	_bind_hud()
	pad_mode = not Input.get_connected_joypads().is_empty()
	if pad_mode:
		_pad_device = Input.get_connected_joypads()[0]
	_apply_prompts()
	# a pad the system only reports after this moment (or one plugged in later)
	Input.joy_connection_changed.connect(_on_joy_connection)
	hud.auto_wire()                  # +15% / +30% popups, section banners, LAP n / FINAL LAP, FINISH

	stereo = StereoRig.new()
	stereo.name = "Stereo"
	add_child(stereo)
	stereo.setup(camera, hud)
	stereo.convergence = STEREO_CONVERGENCE

	audio = AudioDirector.new()
	audio.name = "Audio"
	add_child(audio)
	audio.auto_wire(race, player)    # every kart and race signal to its sound; the engine follows the kart
	audio.start_music()

	# everything a setting reaches exists now: the rest of them, then every later change
	menu = SettingsMenu.new(settings, window)
	for key in GameSettings.KEYS:
		if not WINDOW_KEYS.has(key):
			_apply_setting(key)
	settings.changed.connect(_on_setting_changed)

	race.kart_finished.connect(_on_kart_finished)
	race.karts_bumped.connect(_on_karts_bumped)
	race.section_entered.connect(_on_section_entered)
	player.boost_started.connect(_on_player_boost)
	player.overdrive_started.connect(_on_player_overdrive)
	player.wall_hit.connect(_on_player_wall)
	player.landed.connect(_on_player_landed)
	player.battery_collected.connect(_on_player_battery)

	# frame-rate cap: the simulation ticks 120 times a second, so more frames than that
	# show nothing new and only cost battery. Not in headless runs (the tests step
	# frames as fast as they can), and the vsync-off measurement lifts it
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = MAX_FPS
	if OS.get_environment("VOLTLINE_VSYNC") == "0":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	var quit_after := OS.get_environment("VOLTLINE_QUIT_AFTER")
	if quit_after.is_valid_float():
		_quit_after = quit_after.to_float()
	# the frame-time report is only made (and the renderer only asked to time itself)
	# in a run that will print it
	if _quit_after > 0.0:
		meter = FrameMeter.new(get_viewport())

	if _env_on("VOLTLINE_AUTOSTART"):
		start_race()
	else:
		go_title()


# ---------------------------------------------------------------------------
# flow
# ---------------------------------------------------------------------------

## Title screen: the race runs as an attract mode behind the title card.
func go_title() -> void:
	_set_paused(false)
	_results_in = -1.0
	_results_shown = false
	hud.hide_results()
	hud.show_title(true)
	_title_at = _uptime
	audio.sfx_volume = 0.0           # the karts behind the card race in silence
	audio.engine_volume = 1.0
	race.start_attract()
	_attract_t = 0.0
	_attract_index = race.karts.find(player)
	_frame_attract()
	camera.follow(player)


## Grid, countdown, GO.
func start_race() -> void:
	_set_paused(false)
	_results_in = -1.0
	_results_shown = false
	_wrong_way_t = 0.0
	hud.hide_results()
	hud.show_title(false)
	audio.sfx_volume = 1.0
	audio.engine_volume = 1.0
	race.player_autopilot = _env_on("VOLTLINE_AUTOPILOT")
	race.start_race()
	_bind_hud()                      # clears the last race's lap times, popups and banners
	_frame_race()
	camera.follow(player)
	_save_settings()                 # the level chosen on the title is the one the game opens on from now on


## The title screen's track selector: on to the next level of the catalogue (step +1) or
## back to the one before (-1), round and round. Nothing when there is only one.
func select_level(step: int) -> void:
	if step == 0 or LevelCatalog.ids().size() < 2:
		return
	var at := LevelCatalog.index_of(level.level_id)
	if at < 0:
		at = 0 if step < 0 else -1       # the level that is up has left the catalogue: on to the first, back to the last
	load_level(LevelCatalog.id_at(at + step))


## Another level under the same game. Only on the title screen (and not under the
## settings menu, nor once the game is closing): the Level node is replaced by a new one,
## the race is set up on its lap, the six karts go to its grid and the attract race
## starts again behind the title card. The race, the karts, the camera, the HUD, the
## sound and the stereo rig stay the objects they were. The choice goes into the
## settings, which are written when a race starts or the game closes.
func load_level(id: StringName) -> void:
	if _quitting or settings_open or race.paused or race.state != RaceManager.State.TITLE:
		return
	if id == level.level_id or not LevelCatalog.has(id):
		return
	_build_level(id)
	# at once: the race still holds the batteries of the level that has just gone
	race.setup(level.track, level.placements, level.battery_nodes)
	_bind_hud()
	settings.adopt(&"level", LevelCatalog.index_of(level.level_id))    # nothing to apply: it is up
	go_title()


func toggle_pause() -> void:
	_set_paused(not race.paused)


## The M key. The same switch as SOUND in the settings menu: it goes through the
## setting, so the menu shows it and the next run starts with it.
func toggle_mute() -> void:
	settings.adopt(&"sound", not audio.is_muted())
	settings.sound = not settings.sound
	if settings_open:
		return                       # the row says it, and the menu saves when it closes
	hud.flash_banner("SOUND OFF" if audio.is_muted() else "SOUND ON", Color("#f2f6ff"))
	_save_settings()


## The F key. The same switch as FULLSCREEN in the settings menu.
func toggle_fullscreen() -> void:
	settings.adopt(&"fullscreen", window.is_fullscreen())      # the system's own button may have changed it
	settings.fullscreen = not settings.fullscreen
	if not settings_open:
		_save_settings()


## The settings menu comes up over the title card or over the pause card (a paused race
## stays paused under it). Nowhere else: not in a running race, not on the results.
func open_settings() -> void:
	if settings_open or _quitting or not (race.paused or race.state == RaceManager.State.TITLE):
		return
	settings_open = true
	settings.adopt(&"fullscreen", window.is_fullscreen())
	_stick_device = _pad_device
	menu.open(Vector2(Input.get_joy_axis(_pad_device, JOY_AXIS_LEFT_X), Input.get_joy_axis(_pad_device, JOY_AXIS_LEFT_Y)))
	_show_settings()
	hud.show_settings(true)


## Back to exactly where it was opened, and the settings go to their file.
func close_settings() -> void:
	if not settings_open:
		return
	settings_open = false
	menu.release_all()
	hud.show_settings(false)
	_settings_closed_at = _uptime
	_save_settings()


## Stops the sound cleanly, then quits.
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	_save_settings()                 # the window was closed with the menu still up: what was changed is kept
	await audio.quit_game()


func _set_paused(on: bool) -> void:
	close_settings()                 # whatever pauses or resumes the race from outside also puts the menu away
	_settings_closed_at = -10.0      # ...and the guard after it only covers the card the menu was closed onto
	race.paused = on
	get_tree().paused = on
	hud.show_pause(on)
	if on:
		Input.stop_joy_vibration(_pad_device)


func _show_results() -> void:
	_results_shown = true
	_results_refresh = 0.0
	_results_at = _uptime
	hud.show_results(race.results())
	audio.sfx_volume = 0.0           # the cool-down lap behind the card is quiet
	audio.engine_volume = 0.3


# ---------------------------------------------------------------------------
# level
# ---------------------------------------------------------------------------

# The level this run opens on: the one VOLTLINE_LEVEL names (an id, or a place in the
# catalogue) if it is set, otherwise the one the settings remember; the first level of
# the catalogue when that is not there (a level that was taken out, a file from elsewhere).
func _start_level() -> StringName:
	var ids := LevelCatalog.ids()
	var named := OS.get_environment("VOLTLINE_LEVEL")
	if not named.is_empty():
		if LevelCatalog.has(StringName(named)):
			return StringName(named)
		if named.is_valid_int() and named.to_int() >= 0 and named.to_int() < ids.size():
			return ids[named.to_int()]
		print("VOLTLINE level: there is no level '%s' (the levels are %s): starting on '%s'" % [named, str(ids), ids[0]])
		return ids[0]
	return ids[settings.level] if settings.level < ids.size() else ids[0]


# Puts the level `id` under World, as its first child, in place of the one that is
# there (none at the start). The caller sets the race up on it.
func _build_level(id: StringName) -> void:
	if level != null:
		# out of the tree before the new one goes in: there is never a second sky, and
		# the new node is called "Level" like the old one
		world.remove_child(level)
		level.free()
	level = Level.new()
	level.level_id = id
	world.add_child(level)
	world.move_child(level, 0)
	level.build()
	drift_hint_section = str(LevelCatalog.constant(level.level_id, &"DRIFT_HINT_SECTION", DRIFT_HINT_SECTION))


# The HUD on the race, the player's kart and the level that is up: its name (and, with
# more than one level, the selector) on the title card, its lap on the minimap.
func _bind_hud() -> void:
	hud.track_title = LevelCatalog.title(level.level_id)
	hud.track_count = LevelCatalog.ids().size()
	hud.bind(race, player, level.track)


# ---------------------------------------------------------------------------
# settings
# ---------------------------------------------------------------------------

# Reads the settings and puts the window where they say, before anything is built.
func _load_settings() -> void:
	window = GameWindow.new(get_window())
	settings = GameSettings.new()
	# with nothing chosen yet an exported build opens fullscreen (as it always has), and
	# a run from the editor or the command line stays the way it was started
	settings.defaults[&"fullscreen"] = OS.has_feature("template") or window.is_fullscreen()
	settings.path = GameSettings.resolve_path(_automated())
	settings.load()
	if _env_on("VOLTLINE_WINDOWED"):
		settings.fullscreen = false
		settings.dirty = false       # the switch's doing, not a choice to keep
	for key in WINDOW_KEYS:
		_apply_setting(key)


# One setting into the game. Called for every key at the start and for a key whenever
# its value changes (GameSettings.changed), wherever the change came from. (`level` is
# not applied here: it is read once, before the world is built, and load_level() keeps
# it in step with the level that is up.)
func _apply_setting(key: StringName) -> void:
	match key:
		&"sbs_mode":
			stereo.mode = STEREO_MODES[settings.sbs_mode]
		&"sbs_depth":
			stereo.depth = settings.depth_value()
		&"swap_eyes":
			stereo.swap_eyes = settings.swap_eyes
		&"screen":
			# a screen that is not there now (the glasses are unplugged) is left alone
			if settings.screen != GameSettings.SCREEN_ANY:
				window.move_to_screen(settings.screen)
		&"fullscreen":
			window.set_fullscreen(settings.fullscreen)
		&"drift_tap":
			player_driver.drift_toggle = settings.drift_tap
			hud.drift_hold = not settings.drift_tap
		&"vibration":
			if not settings.vibration:
				Input.stop_joy_vibration(_pad_device)
		&"sound":
			audio.set_muted(not settings.sound)


func _on_setting_changed(key: StringName) -> void:
	_apply_setting(key)
	if settings_open:
		_show_settings()             # also when the change came from outside the menu (M, F)


func _save_settings() -> void:
	if settings.dirty:
		settings.save()


# The settings card shows what the menu holds now.
func _show_settings() -> void:
	hud.set_settings(menu.rows(), menu.index, menu.hint())


# A run that sets one of the automation switches is not the player's: it must neither
# read nor write the player's settings (see GameSettings.resolve_path).
static func _automated() -> bool:
	return _env_on("VOLTLINE_AUTOPILOT") or _env_on("VOLTLINE_AUTOSTART") or _env_on("VOLTLINE_WINDOWED") \
			or OS.get_environment("VOLTLINE_QUIT_AFTER").is_valid_float() or not OS.get_environment("VOLTLINE_LEVEL").is_empty()


# ---------------------------------------------------------------------------
# input
# ---------------------------------------------------------------------------

## Prompts follow the device used last.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		_set_pad_mode(true, event.device)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) > 0.5:
			_set_pad_mode(true, event.device)
	elif event is InputEventKey:
		_key_used = true
		_set_pad_mode(false, _pad_device)


# A pad that appears counts as the device in use until a key has been pressed: on a
# handheld the pad is all there is, and it may only be reported after the game is up.
# When the pad in use goes away the prompts fall back to another pad, or the keyboard.
func _on_joy_connection(device: int, connected: bool) -> void:
	if connected:
		if not _key_used:
			_set_pad_mode(true, device)
	elif pad_mode and device == _pad_device:
		var left := Input.get_connected_joypads()
		left.erase(device)
		if left.is_empty():
			_set_pad_mode(false, _pad_device)
		else:
			_pad_device = left[0]


func _set_pad_mode(on: bool, device: int) -> void:
	_pad_device = device
	if on == pad_mode:
		return
	pad_mode = on
	if not on:
		Input.stop_joy_vibration(_pad_device)
	_apply_prompts()


func _apply_prompts() -> void:
	hud.pad_mode = pad_mode
	if pad_mode:
		hud.title_prompt = "PRESS  A  TO  START     ·     BACK  TO  QUIT"
		hud.results_prompt = "PRESS  A  TO  RACE  AGAIN     ·     BACK  FOR  TITLE"
		hud.pause_prompt = "PRESS  START  TO  RESUME"
		hud.overdrive_key = "X"
		hud.drift_key = "A"
		hud.respawn_key = "BACK"
		hud.settings_key = "X"
	else:
		hud.title_prompt = "PRESS  ENTER  TO  START     ·     ESC  TO  QUIT"
		hud.results_prompt = "PRESS  ENTER  TO  RACE  AGAIN     ·     ESC  FOR  TITLE"
		hud.pause_prompt = "BACKSPACE  RESTART RACE     ·     Q  QUIT TO TITLE"
		hud.overdrive_key = "E"
		hud.drift_key = "SPACE"
		hud.respawn_key = "R"
		hud.settings_key = "O"
	# no pointer over the race while driving on a pad
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pad_mode else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if _quitting or event.is_echo():
		return
	if event.is_action_pressed(&"mute"):
		toggle_mute()
	elif event.is_action_pressed(&"fullscreen"):
		toggle_fullscreen()
	elif settings_open:
		_settings_input(event)       # everything else belongs to the menu: nothing gets past it
	elif race.paused:
		# Back and Esc close the settings: a second press of the same button in the next
		# moment must not throw the race away
		var guarded := _uptime - _settings_closed_at <= MENU_GUARD
		if event.is_action_pressed(&"pause"):
			_set_paused(false)
		elif event.is_action_pressed(&"settings"):
			open_settings()
		elif event.is_action_pressed(&"restart"):
			if not guarded:
				start_race()
		elif event.is_action_pressed(&"quit_to_title"):
			if not guarded:
				go_title()
	elif race.state == RaceManager.State.TITLE:
		var guarded := _uptime - _settings_closed_at <= MENU_GUARD
		if event.is_action_pressed(&"confirm"):
			start_race()
		elif event.is_action_pressed(&"settings"):
			open_settings()
		elif event.is_action_pressed(&"quit_to_title"):
			# Back on a pad (or Q): the only way out without a keyboard. Not in the first
			# moment, so the press that left the pause menu (or the settings) cannot also
			# close the game.
			if _uptime - _title_at > 0.6 and not guarded:
				quit_game()
		elif event.is_action_pressed(&"pause") and event is InputEventKey \
				and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			if not guarded:
				quit_game()
		else:
			select_level(_level_step(event))
	elif _results_shown:
		if event.is_action_pressed(&"confirm"):
			# A is also the drift button: an A press in the first moment is the player still racing
			var racing_a := event is InputEventJoypadButton \
					and (event as InputEventJoypadButton).button_index == JOY_BUTTON_A
			if not racing_a or _uptime - _results_at > 0.8:
				start_race()
		elif event.is_action_pressed(&"pause") or event.is_action_pressed(&"quit_to_title"):
			go_title()
	elif event.is_action_pressed(&"pause"):
		_set_paused(true)


# The settings menu has the input. Up / down (D-pad, stick, arrows, W S) move the
# selection, left / right (D-pad, stick, arrows, A D) change the value, pad A or Enter
# steps it forward, pad B, Back, Start or Esc close. Raw keys and buttons, not the
# driving actions: in here A is not "drift" and Start is not "confirm".
func _settings_input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.axis != JOY_AXIS_LEFT_X and motion.axis != JOY_AXIS_LEFT_Y:
			return
		# one stick at a time: a second pad lying still must not let go of a push
		if menu.stick_pushed() and motion.device != _stick_device:
			return
		_stick_device = motion.device
		var at := Vector2(Input.get_joy_axis(motion.device, JOY_AXIS_LEFT_X), Input.get_joy_axis(motion.device, JOY_AXIS_LEFT_Y))
		if motion.axis == JOY_AXIS_LEFT_X:
			at.x = motion.axis_value
		else:
			at.y = motion.axis_value
		menu.stick(at)
		_show_settings()
		return
	var dir := _menu_direction(event)
	if dir != Vector2i.ZERO:
		if event.is_pressed():
			menu.press(dir)
		else:
			menu.release(dir)
		_show_settings()
		return
	if not event.is_pressed():
		return
	var key := (event as InputEventKey).physical_keycode if event is InputEventKey else KEY_NONE
	var button := (event as InputEventJoypadButton).button_index if event is InputEventJoypadButton else JOY_BUTTON_INVALID
	if key == KEY_ESCAPE or button == JOY_BUTTON_B or button == JOY_BUTTON_BACK or button == JOY_BUTTON_START:
		close_settings()
	elif key == KEY_ENTER or key == KEY_KP_ENTER or button == JOY_BUTTON_A:
		menu.change(1)
		_show_settings()


# The direction a key or a D-pad button stands for in a menu, or zero.
static func _menu_direction(event: InputEvent) -> Vector2i:
	if event is InputEventKey:
		match (event as InputEventKey).physical_keycode:
			KEY_UP, KEY_W: return Vector2i.UP
			KEY_DOWN, KEY_S: return Vector2i.DOWN
			KEY_LEFT, KEY_A: return Vector2i.LEFT
			KEY_RIGHT, KEY_D: return Vector2i.RIGHT
	elif event is InputEventJoypadButton:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_DPAD_UP: return Vector2i.UP
			JOY_BUTTON_DPAD_DOWN: return Vector2i.DOWN
			JOY_BUTTON_DPAD_LEFT: return Vector2i.LEFT
			JOY_BUTTON_DPAD_RIGHT: return Vector2i.RIGHT
	return Vector2i.ZERO


# What a key or a pad button does to the track selector of the title screen: -1 back,
# +1 on, 0 nothing. Left and right as in a menu (arrows, A D, the D-pad) and LB / RB, on
# the press only. Not the stick: it gets pushed for other reasons (a thumb at rest, the
# flick that wakes a pad up), and every step builds a level.
static func _level_step(event: InputEvent) -> int:
	if not event.is_pressed() or event.is_echo():
		return 0
	if event is InputEventJoypadButton:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: return -1
			JOY_BUTTON_RIGHT_SHOULDER: return 1
	return _menu_direction(event).x


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if menu != null:
			menu.release_all()       # a key held as the focus goes never reports its release
		_pause_for_focus_loss()


# The game has lost the focus (a system overlay, the Windows key, another window): a
# race in progress pauses and waits on the pause card. Not in the automated runs, whose
# window may never have had the focus.
func _pause_for_focus_loss() -> void:
	if race == null or _quitting or race.paused or _results_shown or _quit_after > 0.0 or race.player_autopilot:
		return
	if race.state == RaceManager.State.TITLE:
		return
	_set_paused(true)


# Menu actions on top of GameInput's driving actions.
func _ensure_menu_actions() -> void:
	_menu_action(&"confirm", [KEY_ENTER, KEY_KP_ENTER], [JOY_BUTTON_A, JOY_BUTTON_START])
	_menu_action(&"restart", [KEY_BACKSPACE], [JOY_BUTTON_Y])
	_menu_action(&"quit_to_title", [KEY_Q], [JOY_BUTTON_BACK])
	_menu_action(&"settings", [KEY_O], [JOY_BUTTON_X])


func _menu_action(action: StringName, keys: Array, buttons: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key: int in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key as Key
		InputMap.action_add_event(action, ev)
	for button: int in buttons:
		var eb := InputEventJoypadButton.new()
		eb.device = -1                # any controller slot
		eb.button_index = button as JoyButton
		InputMap.action_add_event(action, eb)


# ---------------------------------------------------------------------------
# per frame
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_uptime += delta
	if meter != null:
		meter.sample(delta)
	if _quit_after > 0.0 and _uptime >= _quit_after and not _quitting:
		print("VOLTLINE ", meter.report())
		if race.sim_ticks > 0:
			print("VOLTLINE simulation: %.0f us per tick over %d ticks (6 karts, drivers, batteries, pads, bumps)"
					% [float(race.sim_usec) / race.sim_ticks, race.sim_ticks])
		quit_game()
		return
	if settings_open:
		menu.tick(delta)             # a held up or down runs on
		_show_settings()             # ...and the card follows whatever changed (M, F, a screen plugged in)
	if race.paused:
		return
	_watch_wrong_way(delta)
	if race.state == RaceManager.State.TITLE:
		# the title-screen camera rides with one kart after another
		_attract_t += delta
		if _attract_t >= ATTRACT_SWITCH:
			_attract_t = 0.0
			_attract_index = (_attract_index + 1) % race.karts.size()
			camera.follow(race.karts[_attract_index])
	if _results_in > 0.0:
		_results_in -= delta
		if _results_in <= 0.0:
			_show_results()
	elif _results_shown and not race.everyone_finished:
		# the others are still coming home: keep the table current
		_results_refresh += delta
		if _results_refresh >= 0.5:
			_results_refresh = 0.0
			hud.show_results(race.results())


func _on_kart_finished(kart: Kart, _place: int) -> void:
	if kart == player:
		_results_in = maxf(results_delay, 0.01)
	elif _results_shown:
		hud.show_results(race.results())


# The player has been driving back up the lap (nose and travel both against the lap,
# so not a spin and not reversing out of a corner) for a moment: the HUD says so and
# names the respawn button, which puts the kart back the right way round.
func _watch_wrong_way(delta: float) -> void:
	var wrong := false
	if race.state == RaceManager.State.RACING and not player.finished and not race.player_autopilot \
			and player.grounded and not player.respawning:
		var fwd := player.track.fwd_at(player.s)     # the lap the kart is on: at a fork that may be the other branch
		var nose := player.heading.dot(fwd)
		if hud.wrong_way:
			wrong = nose < -0.3                  # stays up, also at a standstill, until the nose is round
		else:
			wrong = nose < -0.5 and player.vel.dot(fwd) < -WRONG_WAY_SPEED
	_wrong_way_t = _wrong_way_t + delta if wrong else 0.0
	hud.wrong_way = _wrong_way_t >= WRONG_WAY_AFTER


# The first bend of the first lap: the one moment the drift button is named in the race.
# The HUD has just queued the section's name (it hears the signal first); the hint goes
# up before it, for its full time, as the bend begins, and the name follows.
func _on_section_entered(section_name: String) -> void:
	if section_name == drift_hint_section and player.lap <= 1:
		var title := section_name.to_upper()
		hud.retire_banner(title)
		hud.flash_banner(drift_hint(), HudDraw.STAGE[1], Hud.BANNER_LIFE)
		hud.flash_banner(title, HudDraw.CYAN)


## How to drift, in a line, with the button of the device in use and the way the drift
## button is set (tapped twice, or held and let go).
func drift_hint() -> String:
	if settings.drift_tap:
		return "%s  +  STEER  TO  DRIFT     ·     %s  AGAIN  TO  BOOST" % [hud.drift_key, hud.drift_key]
	return "HOLD  %s  +  STEER  TO  DRIFT     ·     LET  GO  TO  BOOST" % hud.drift_key


# A knock from another kart sounds like a soft rail hit.
func _on_karts_bumped(a: Kart, b: Kart, strength: float) -> void:
	if a == player or b == player:
		audio.play(&"wall", clampf(0.25 + strength / 12.0, 0.25, 0.8), 1.25)


# Rumble for the player's own kart, only while a human is racing it on a pad, and only
# if the settings allow it.
func _rumble(weak: float, strong: float, seconds: float) -> void:
	if not settings.vibration or not pad_mode or race.paused or race.player_autopilot or player.finished:
		return
	if race.state != RaceManager.State.RACING:
		return
	Input.start_joy_vibration(_pad_device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


func _on_player_boost(_kind: StringName, stage: int) -> void:
	_rumble(0.35, 0.15 + 0.15 * stage, 0.16 + 0.05 * stage)


func _on_player_overdrive() -> void:
	_rumble(0.8, 1.0, 0.5)


func _on_player_wall(strength: float) -> void:
	_rumble(0.0, clampf(strength / 14.0, 0.25, 1.0), 0.14)


func _on_player_landed(impact: float) -> void:
	_rumble(0.2, clampf(impact / 22.0, 0.2, 0.9), 0.14)


func _on_player_battery(kind: int, _charge: float) -> void:
	_rumble(0.3 + 0.3 * kind, 0.0, 0.07 + 0.05 * kind)


func _frame_attract() -> void:
	camera.distance = 8.5
	camera.height = 3.4
	camera.look_ahead = 12.0


func _frame_race() -> void:
	camera.distance = 5.8
	camera.height = 2.45
	camera.look_ahead = 9.0
	# much less zoom-out under boost than the camera's default: with a pad boost on top
	# of Overdrive the kart must still be about 70 % of its normal size on a 7 inch screen
	# (it was 61 % with 12 degrees and 1.1 m)
	camera.boost_fov = 9.0
	camera.boost_pullback = 0.6


static func _env_on(name_: String) -> bool:
	var v := OS.get_environment(name_)
	return not v.is_empty() and v != "0"
