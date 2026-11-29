class_name LevelCatalog
extends RefCounted
## The levels of the game, in the order the title screen offers them (DESIGN.md
## section 13). A level is an id and an entry:
##
##   title     what the title card and the results card call it (left out: the layout's TRACK_NAME)
##   layout    the script whose statics are the lap: TRACK_NAME, SECTIONS, track(), features(),
##             placements(t), drive_hints(t), and optionally DRIFT_HINT_SECTION (the display name
##             of the first bend, where the drift button is named)
##   dresser   the script whose static dress(level) builds what you see of it, or nothing: Level
##             dresses it itself (the Coilspire scenery for the Coilspire lap, a bare road otherwise)
##
## layout and dresser are a Script or the path of one. A level whose layout script is not
## in the project is not listed, so a level can be added before its files are.
##
##   for id in LevelCatalog.ids():
##       print(LevelCatalog.title(id))
##   var lap: TrackPath = LevelCatalog.layout(id).call(&"track")      # or Level.make_track(id)

const COILSPIRE := &"coilspire"
const NEO_TAIPEI := &"neo_taipei"
const DEFAULT := COILSPIRE

## The levels that ship, in menu order. Another level is one more line.
const BUILT_IN: Array[Dictionary] = [
	{"id": COILSPIRE, "title": "Coilspire Circuit", "layout": "res://level/coilspire_layout.gd"},
	{"id": NEO_TAIPEI, "title": "Neo Taipei", "layout": "res://level/taipei/taipei_layout.gd",
			"dresser": "res://level/taipei/taipei_dresser.gd"},
]

static var _registered: Dictionary = {}      # id -> entry, in the order they were registered


## Every level there is, in menu order: the built-in ones, then the registered ones.
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in BUILT_IN:
		var id: StringName = entry["id"]
		if _registered.has(id) or _script_exists(entry.get("layout")):
			out.append(id)
	for id: StringName in _registered:
		if not out.has(id):
			out.append(id)
	return out


static func has(id: StringName) -> bool:
	return not _entry(id).is_empty()


## The name the player reads, "" for a level that is not there.
static func title(id: StringName) -> String:
	var entry := _entry(id)
	if entry.is_empty():
		return ""
	var given := str(entry.get("title", ""))
	if not given.is_empty():
		return given
	var named := str(constant(id, &"TRACK_NAME", ""))
	return named if not named.is_empty() else String(id).capitalize()


## The layout script (statics, see above), null for a level that is not there.
static func layout(id: StringName) -> Script:
	return _as_script(_entry(id).get("layout"))


## The script whose static dress(level) builds what you see, or null: Level's own.
static func dresser(id: StringName) -> Script:
	return _as_script(_entry(id).get("dresser"))


## A constant of the level's layout script (TRACK_NAME, DRIFT_HINT_SECTION ...), or
## `fallback` when the layout does not define it.
static func constant(id: StringName, constant_name: StringName, fallback: Variant = null) -> Variant:
	var script := layout(id)
	if script == null:
		return fallback
	return script.get_script_constant_map().get(constant_name, fallback)


## Place in ids(), -1 if unknown.
static func index_of(id: StringName) -> int:
	return ids().find(id)


## The id at a place in ids(); wraps round, so id_at(index_of(id) + 1) is the next level
## and the one after the last is the first.
static func id_at(index: int) -> StringName:
	var all := ids()
	return all[posmod(index, all.size())]


## Adds a level (tests add small ones): {title, layout, dresser}, see the top of this
## file. It is listed after the built-in levels. An id that is there already gets the
## new entry and keeps its place. An entry without a layout script is not taken (the
## catalogue stays as it was: look at has(id)).
static func register(id: StringName, entry: Dictionary) -> void:
	if _as_script(entry.get("layout")) != null:
		_registered[id] = entry.duplicate()


## Takes a registered level out again (a built-in one that was registered over is back as it was).
static func unregister(id: StringName) -> void:
	_registered.erase(id)


# The entry of a level: the registered one, else the built-in one if its layout is in
# the project, else an empty dictionary.
static func _entry(id: StringName) -> Dictionary:
	if _registered.has(id):
		return _registered[id]
	for entry in BUILT_IN:
		if entry["id"] == id:
			return entry if _script_exists(entry.get("layout")) else {}
	return {}


static func _script_exists(what: Variant) -> bool:
	if what is Script:
		return true
	return (what is String or what is StringName) and not str(what).is_empty() and ResourceLoader.exists(str(what))


static func _as_script(what: Variant) -> Script:
	if what is Script:
		return what
	if _script_exists(what):
		return load(str(what)) as Script
	return null
