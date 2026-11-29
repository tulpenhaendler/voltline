class_name GameSettings
extends RefCounted
## What the player has chosen in the settings menu, kept from run to run in a small
## ConfigFile (user://settings.cfg).
##
##   var settings := GameSettings.new()
##   settings.path = GameSettings.resolve_path(automated)
##   settings.load()                      # no file, a strange file, a broken file: the defaults, and no error line
##   settings.changed.connect(apply)      # after every real change of a value, with its key
##   settings.sbs_mode = GameSettings.SBS_FULL
##   settings.save()
##
## It only holds the values. What a value does is main.gd's business (StereoRig, the
## window, PlayerDriver, AudioDirector); how it is shown is ui/settings_menu.gd's.
## `level` is not a row of that menu: it is the level chosen on the title screen.

## A value has changed. Not emitted when a value is set to what it already is.
signal changed(key: StringName)

const FILE := "user://settings.cfg"
const SECTION := "settings"
const ENV := "VOLTLINE_SETTINGS"     ## environment variable that names another file for a run
const MEMORY := "memory"             ## ...or, with this value, no file at all
const MAX_FILE_BYTES := 4096         ## the real file is about 150 bytes: anything much larger is not ours

const SBS_OFF := 0                   ## values of sbs_mode
const SBS_AUTO := 1                  ## on, the layout picked from the window's shape (StereoRig.Mode.AUTO)
const SBS_FULL := 2                  ## 3840 x 1080 for glasses in 3D mode: 1920 x 1080 per eye
const SBS_HALF := 3                  ## 1920 x 1080: each eye's picture squeezed to half width
const DEPTHS: Array[float] = [0.0, 0.5, 1.0]     ## sbs_depth LOW / MEDIUM / HIGH as StereoRig.depth
const SCREEN_ANY := -1               ## screen: not chosen, the window stays where the system opened it

## Every key, in the order the file lists them.
const KEYS: Array[StringName] = [&"sbs_mode", &"sbs_depth", &"swap_eyes", &"screen", &"fullscreen",
		&"drift_tap", &"vibration", &"sound", &"level"]
## Lowest and highest value of the keys that are numbers.
const RANGES: Dictionary = {&"sbs_mode": [SBS_OFF, SBS_HALF], &"sbs_depth": [0, 2], &"screen": [SCREEN_ANY, 31],
		&"level": [0, 15]}

## What load() falls back to, key by key. The game may change an entry before load()
## (an exported build starts fullscreen, a run from the editor does not).
var defaults: Dictionary = {&"sbs_mode": SBS_OFF, &"sbs_depth": 1, &"swap_eyes": false, &"screen": SCREEN_ANY,
		&"fullscreen": false, &"drift_tap": true, &"vibration": true, &"sound": true, &"level": 0}

var path: String = ""                ## the file; empty = this run keeps its settings in memory only
var dirty: bool = false              ## a value has changed since the last load() or save()

var sbs_mode: int = SBS_OFF:         ## 3D side by side for display glasses: SBS_OFF / SBS_AUTO / SBS_FULL / SBS_HALF
	set(v):
		v = clampi(v, SBS_OFF, SBS_HALF)
		if v != sbs_mode:
			sbs_mode = v
			_announce(&"sbs_mode")
var sbs_depth: int = 1:              ## strength of the 3D effect: 0 LOW, 1 MEDIUM, 2 HIGH (depth_value())
	set(v):
		v = clampi(v, 0, DEPTHS.size() - 1)
		if v != sbs_depth:
			sbs_depth = v
			_announce(&"sbs_depth")
var swap_eyes: bool = false:         ## the left and the right picture exchanged
	set(v):
		if v != swap_eyes:
			swap_eyes = v
			_announce(&"swap_eyes")
var screen: int = SCREEN_ANY:        ## the screen the player moved the game to (0 = first), or SCREEN_ANY
	set(v):
		v = clampi(v, SCREEN_ANY, int(RANGES[&"screen"][1]))
		if v != screen:
			screen = v
			_announce(&"screen")
var fullscreen: bool = false:
	set(v):
		if v != fullscreen:
			fullscreen = v
			_announce(&"fullscreen")
var drift_tap: bool = true:          ## drift button: true = tap to drift and tap again to boost, false = hold and let go
	set(v):
		if v != drift_tap:
			drift_tap = v
			_announce(&"drift_tap")
var vibration: bool = true:          ## gamepad rumble
	set(v):
		if v != vibration:
			vibration = v
			_announce(&"vibration")
var sound: bool = true:              ## false = everything muted
	set(v):
		if v != sound:
			sound = v
			_announce(&"sound")
var level: int = 0:                  ## the level chosen on the title screen: its place in LevelCatalog.ids() (one that is not there: the first)
	set(v):
		v = clampi(v, 0, int(RANGES[&"level"][1]))
		if v != level:
			level = v
			_announce(&"level")

var _quiet: bool = false


## Where the settings of this run live: the file named by VOLTLINE_SETTINGS if there is
## one (the value "memory": nowhere), nowhere in a headless run and in a run the caller
## calls automated, otherwise user://settings.cfg. So tests, screenshot tours and
## measurements never read what the player has chosen and never write over it.
static func resolve_path(automated: bool = false) -> String:
	var named := OS.get_environment(ENV)
	if named == MEMORY:
		return ""
	if not named.is_empty():
		return named
	if automated or DisplayServer.get_name() == "headless":
		return ""
	return FILE


## StereoRig.depth for sbs_depth.
func depth_value() -> float:
	return DEPTHS[sbs_depth]


## Every value back to its default.
func reset() -> void:
	for key in KEYS:
		set(key, defaults[key])


## Reads the file. Keys it does not hold, or holds with a value of the wrong kind or out
## of range, get their default; a file that is missing, empty, too large or not a plain
## settings file gives the defaults for everything, without a line in the log. True
## when the file was read.
func load() -> bool:
	var values := defaults.duplicate()
	var ok := _read_into(values)
	for key in KEYS:
		set(key, values[key])
	dirty = false
	return ok


## Writes the file (nothing in a memory-only run). True when it was written.
func save() -> bool:
	if path.is_empty():
		return false
	var cf := ConfigFile.new()
	for key in KEYS:
		cf.set_value(SECTION, String(key), get(key))
	var err := cf.save(path)
	if err != OK:
		# no error line: a game that cannot remember its settings still plays
		print("VOLTLINE settings: could not write %s (%s)" % [path, error_string(err)])
		return false
	dirty = false
	return true


## Takes over a value the world already has (the player left fullscreen with the
## system's own button, say) without announcing a change: there is nothing to apply.
func adopt(key: StringName, value: Variant) -> void:
	_quiet = true
	set(key, value)
	_quiet = false


func _announce(key: StringName) -> void:
	dirty = true
	if not _quiet:
		changed.emit(key)


func _read_into(values: Dictionary) -> bool:
	if path.is_empty():
		return false
	var text := _read_text(path)
	if text.is_empty() or not _is_plain_config(text):
		return false
	var cf := ConfigFile.new()
	if cf.parse(text) != OK or not cf.has_section(SECTION):
		return false
	for key in KEYS:
		if not cf.has_section_key(SECTION, String(key)):
			continue
		var v: Variant = cf.get_value(SECTION, String(key))
		if typeof(v) != typeof(defaults[key]):
			continue
		if RANGES.has(key) and (int(v) < int(RANGES[key][0]) or int(v) > int(RANGES[key][1])):
			continue
		values[key] = v
	return true


# The file as text, or "" when it is not there, not a file, too large, or holds
# anything but printable ASCII (ours never does; a half-written or foreign file may).
static func _read_text(file: String) -> String:
	if not FileAccess.file_exists(file):
		return ""
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return ""
	var n := f.get_length()
	if n <= 0 or n > MAX_FILE_BYTES:
		return ""
	var bytes := f.get_buffer(n)
	f.close()
	for b in bytes:
		if b != 9 and b != 10 and b != 13 and (b < 32 or b > 126):
			return ""
	return bytes.get_string_from_ascii()


# ConfigFile prints an error for text it cannot parse, and builds whatever a value
# spells (objects included). So it is only given text made of nothing but section
# headers, comments and `word = true | false | whole number` lines, which it reads
# without complaint.
static func _is_plain_config(text: String) -> bool:
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with(";"):
			continue
		if line.begins_with("["):
			if not line.ends_with("]") or not _is_word(line.substr(1, line.length() - 2)):
				return false
			continue
		var eq := line.find("=")
		if eq < 1 or not _is_word(line.substr(0, eq).strip_edges()):
			return false
		var value := line.substr(eq + 1).strip_edges()
		if value != "true" and value != "false" and not _is_whole_number(value):
			return false
	return true


static func _is_word(s: String) -> bool:
	if s.is_empty() or s.length() > 40:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 65 and c <= 90) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


static func _is_whole_number(s: String) -> bool:
	var digits := s.substr(1) if s.begins_with("-") else s
	if digits.is_empty() or digits.length() > 9:
		return false
	for i in digits.length():
		var c := digits.unicode_at(i)
		if c < 48 or c > 57:
			return false
	return true
