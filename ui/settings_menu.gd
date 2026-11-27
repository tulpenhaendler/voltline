class_name SettingsMenu
extends RefCounted
## The settings menu as a list: which rows there are, what each one shows, which one is
## selected, and what up, down, left and right do to it. It draws nothing (the card is
## painted by ui/hud_cards.gd from rows() and hint()) and sees no input events (main.gd
## turns keys, buttons and the stick into press(), release(), stick() and change()).
##
## Every change goes straight into the GameSettings, whose `changed` signal is what
## makes the game follow: nothing waits for the menu to close.

## The rows, top to bottom, by their GameSettings key.
const ROWS: Array[StringName] = [&"sbs_mode", &"sbs_depth", &"swap_eyes", &"screen", &"fullscreen",
		&"drift_tap", &"vibration", &"sound"]
const LABELS: Dictionary = {&"sbs_mode": "3D SBS", &"sbs_depth": "3D DEPTH", &"swap_eyes": "SWAP EYES", &"screen": "SCREEN",
		&"fullscreen": "FULLSCREEN", &"drift_tap": "DRIFT BUTTON", &"vibration": "VIBRATION", &"sound": "SOUND"}
const SBS_NAMES: Array[String] = ["OFF", "AUTO", "FULL", "HALF"]
const DEPTH_NAMES: Array[String] = ["LOW", "MEDIUM", "HIGH"]
## How to put the glasses into their 3D mode (they forget it when they lose power).
const GLASSES_HINT := "On the glasses:   XREAL One: hold X.   Air: hold brightness + for 3 s."

const REPEAT_DELAY := 0.45           ## s a direction is held before the selection starts to run
const REPEAT_EVERY := 0.2            ## s between its steps from then on
const STICK_ON := 0.6                ## stick deflection that counts as a push ...
const STICK_OFF := 0.35              ## ... until it is back inside this (so one flick is one push)

var settings: GameSettings
var window: GameWindow
var index: int = 0                   ## the selected row

var _held: Vector2i = Vector2i.ZERO          # direction being held, for the repeat
var _wait: float = 0.0                       # s until its next step
var _stick_dir: Vector2i = Vector2i.ZERO     # direction the stick is pushed in


func _init(p_settings: GameSettings, p_window: GameWindow) -> void:
	settings = p_settings
	window = p_window


## The menu comes up: the first row is selected. `stick_now` is where the stick stands
## at that moment: a stick that is already over (the player was steering) is not a
## push, it has to come back to the centre first.
func open(stick_now: Vector2 = Vector2.ZERO) -> void:
	index = 0
	release_all()
	_stick_dir = _direction_of(stick_now, STICK_OFF)


## Dimmed rows mean nothing right now and cannot be selected: the two that tune the 3D
## picture while there is none.
func is_enabled(row: int) -> bool:
	var key := ROWS[row]
	if key == &"sbs_depth" or key == &"swap_eyes":
		return settings.sbs_mode != GameSettings.SBS_OFF
	return true


## A row that can be selected but has nothing to change to: SCREEN with one screen.
func can_change(row: int) -> bool:
	if not is_enabled(row):
		return false
	return ROWS[row] != &"screen" or window.screen_count() > 1


## Moves the selection up (-1) or down (+1) to the next row that is not dimmed,
## round the ends.
func move(dir: int) -> void:
	var n := ROWS.size()
	for step in range(1, n + 1):
		var row := posmod(index + dir * step, n)
		if is_enabled(row):
			index = row
			return


## Steps the selected row's value back (-1) or forward (+1), round the ends. False when
## that row has nothing to change to.
func change(dir: int) -> bool:
	if not can_change(index):
		return false
	var s := settings
	match ROWS[index]:
		&"sbs_mode":
			s.sbs_mode = posmod(s.sbs_mode + dir, SBS_NAMES.size())
		&"sbs_depth":
			s.sbs_depth = posmod(s.sbs_depth + dir, DEPTH_NAMES.size())
		&"swap_eyes":
			s.swap_eyes = not s.swap_eyes
		&"screen":
			# from where the window really is (it can be dragged, and screens come and go)
			var now := window.current_screen()
			s.adopt(&"screen", now)
			s.screen = posmod(now + dir, window.screen_count())
		&"fullscreen":
			s.adopt(&"fullscreen", window.is_fullscreen())
			s.fullscreen = not s.fullscreen
		&"drift_tap":
			s.drift_tap = not s.drift_tap
		&"vibration":
			s.vibration = not s.vibration
		&"sound":
			s.sound = not s.sound
	return true


func value_text(row: int) -> String:
	var s := settings
	match ROWS[row]:
		&"sbs_mode":
			return SBS_NAMES[s.sbs_mode]
		&"sbs_depth":
			return DEPTH_NAMES[s.sbs_depth]
		&"swap_eyes":
			return "ON" if s.swap_eyes else "OFF"
		&"screen":
			var now := window.current_screen()
			var size := window.screen_size(now)
			return "%d  ·  %d x %d" % [now + 1, size.x, size.y]
		&"fullscreen":
			return "ON" if s.fullscreen else "OFF"
		&"drift_tap":
			return "TAP" if s.drift_tap else "HOLD"
		&"vibration":
			return "ON" if s.vibration else "OFF"
		&"sound":
			return "ON" if s.sound else "MUTED"
	return ""


## What Hud.set_settings() takes: [{label, value, enabled, arrows}], top to bottom.
## `arrows`: the value can be changed (the card flanks it with arrows when selected).
func rows() -> Array:
	var out: Array = []
	for row in ROWS.size():
		out.append({"label": LABELS[ROWS[row]], "value": value_text(row), "enabled": is_enabled(row), "arrows": can_change(row)})
	return out


## The explanation under the list for the selected row: one line, and for 3D SBS a
## second one (what the other choice is, or how to switch the glasses over).
func hint() -> PackedStringArray:
	var s := settings
	match ROWS[index]:
		&"sbs_mode":
			match s.sbs_mode:
				GameSettings.SBS_AUTO:
					# says what it found, so a picture that looks wrong can be traced to the signal
					var px := window.window.size
					if float(px.x) >= StereoRig.AUTO_WIDE * float(maxi(px.y, 1)):
						return PackedStringArray(["AUTO: this picture is %d x %d, wide enough for two: %d x %d per eye." % [px.x, px.y, px.x / 2, px.y], GLASSES_HINT])
					return PackedStringArray(["AUTO: this picture is %d x %d: each eye's half is squeezed to fit." % [px.x, px.y],
							"Sharper: glasses in 3D mode and their display set to 3840 x 1080 in Windows."])
				GameSettings.SBS_FULL:
					return PackedStringArray(["FULL: two 1920 x 1080 pictures in 3840 x 1080. Stretched on a 16:9 signal.", GLASSES_HINT])
				GameSettings.SBS_HALF:
					return PackedStringArray(["HALF: a 1920 x 1080 picture, each eye's half squeezed to half its width.", GLASSES_HINT])
			return PackedStringArray(["3D for display glasses: one picture per eye, side by side.",
					"AUTO picks the layout from the picture's shape. FULL and HALF force one."])
		&"sbs_depth":
			return PackedStringArray(["How strong the 3D effect is. Take LOW if it strains your eyes."])
		&"swap_eyes":
			return PackedStringArray(["Exchanges the two pictures. For when near and far look the wrong way round."])
		&"screen":
			if window.screen_count() > 1:
				return PackedStringArray(["Moves the game to another screen: this is how it gets onto the glasses."])
			return PackedStringArray(["The only screen there is. Glasses that are plugged in show up here."])
		&"fullscreen":
			return PackedStringArray(["Fills the screen. For 3D the game has to be fullscreen on the glasses."])
		&"drift_tap":
			if s.drift_tap:
				return PackedStringArray(["TAP: press once to drift, press again to fire the boost."])
			return PackedStringArray(["HOLD: hold the button to drift, let go to fire the boost."])
		&"vibration":
			return PackedStringArray(["Gamepad rumble: boosts, Overdrive, rails, landings, batteries."])
		&"sound":
			return PackedStringArray(["Music, engine and effects, all of it."])
	return PackedStringArray()


# ---------------------------------------------------------------------------
# directions: one push is one step; up and down run on while they are held
# ---------------------------------------------------------------------------

## A direction goes down (a key, the D-pad, the stick): one step now. Up and down
## repeat while held; left and right never do, so a stick left leaning cannot flap the
## window in and out of fullscreen or the glasses from one mode to the next.
func press(dir: Vector2i) -> void:
	_step(dir)
	_held = dir if dir.y != 0 else Vector2i.ZERO
	_wait = REPEAT_DELAY


func release(dir: Vector2i) -> void:
	if _held == dir:
		_held = Vector2i.ZERO


func release_all() -> void:
	_held = Vector2i.ZERO
	_stick_dir = Vector2i.ZERO


## The left stick's position, whenever it moves. Past STICK_ON it is a push in its main
## direction, and it stays that push until it is back inside STICK_OFF or leans another way.
func stick(v: Vector2) -> void:
	var dir := _direction_of(v, STICK_ON)
	if dir == Vector2i.ZERO and _stick_dir != Vector2i.ZERO and _direction_of(v, STICK_OFF) == _stick_dir:
		dir = _stick_dir                  # eased off a little, still the same push
	if dir == _stick_dir:
		return
	if _stick_dir != Vector2i.ZERO:
		release(_stick_dir)
	_stick_dir = dir
	if dir != Vector2i.ZERO:
		press(dir)


## True while the stick counts as pushed.
func stick_pushed() -> bool:
	return _stick_dir != Vector2i.ZERO


## Once a frame while the menu is open: the repeat of a held up or down. Never more
## than one step a frame, however long the frame was.
func tick(delta: float) -> void:
	if _held == Vector2i.ZERO:
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = REPEAT_EVERY
		_step(_held)


func _step(dir: Vector2i) -> void:
	if dir.y != 0:
		move(dir.y)
	elif dir.x != 0:
		change(dir.x)


# The main direction of a stick position that is at least `threshold` out, else zero.
static func _direction_of(v: Vector2, threshold: float) -> Vector2i:
	if maxf(absf(v.x), absf(v.y)) < threshold:
		return Vector2i.ZERO
	if absf(v.y) >= absf(v.x):
		return Vector2i(0, 1 if v.y > 0.0 else -1)
	return Vector2i(1 if v.x > 0.0 else -1, 0)
