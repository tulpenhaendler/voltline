extends RefCounted
## A small second level for tests: DemoTrack (about 900 m, every track feature once) as a
## layout script with the statics of DESIGN.md section 13, so the level select and
## Level.build() can be tried on something that is not Coilspire and costs little.
##
##   const FakeLayout := preload("res://tests/fake_level_layout.gd")
##   LevelCatalog.register(FakeLayout.ID, {"layout": FakeLayout})     # listed after the built-in levels
##   ...
##   LevelCatalog.unregister(FakeLayout.ID)
##
## Registered like that it has no dresser: Level gives it the plain sky, light and road.
## It can also be its own dresser ({"layout": FakeLayout, "dresser": FakeLayout}), for a
## test of that path: see dress().

const ID := &"demo_loop"             ## the id the tests register it under
const TRACK_NAME := "Demo Loop"

## Section marks in lap order: [mark name, display name]. "start" is s = 0.
const SECTIONS: Array = [
	["start", "Start Straight"],
	["loop", "Loop"],
	["corkscrew", "Corkscrew"],
	["ramp", "Ramp"],
	["gap", "Gap"],
	["landing", "Landing"],
	["wrap", "Wrap"],
	["inverted", "Inverted"],
	["untwist", "Untwist"],
	["norail", "Narrows"],
	["turn_right", "Right Turn"],
	["climb", "Climb"],
	["home", "Home"],
]

## The first bend: where the game names the drift button.
const DRIFT_HINT_SECTION := "Right Turn"

const CELL_H := 0.9
const POWER_H := 1.25
const GRID_SLOTS := 8

static var _track: TrackPath


## The lap, built once.
static func track() -> TrackPath:
	if _track == null:
		_track = DemoTrack.build()
	return _track


## Feature name -> s: here simply the marks.
static func features() -> Dictionary:
	return track().marks.duplicate()


## {batteries, boost_pads, grid_slots, sections, section_names} as CoilspireLayout's,
## all of it on plain road: five batteries, one pad, eight grid slots behind the line.
static func placements(t: TrackPath) -> Dictionary:
	var m: Dictionary = t.marks
	var batteries: Array[Dictionary] = [
		{"s": 12.0, "x": -3.0, "h": CELL_H, "kind": 0, "where": "start"},
		{"s": 22.0, "x": 3.0, "h": CELL_H, "kind": 0, "where": "start"},
		{"s": float(m["inverted"]) + 25.0, "x": 0.0, "h": POWER_H, "kind": 1, "where": "inverted"},
		{"s": float(m["norail"]) + 50.0, "x": -2.0, "h": CELL_H, "kind": 0, "where": "norail"},
		{"s": float(m["turn_right"]) - 8.0, "x": 3.0, "h": CELL_H, "kind": 0, "where": "norail"},
	]
	var pads: Array[Dictionary] = [
		{"s0": float(m["turn_right"]) - 30.0, "s1": float(m["turn_right"]) - 16.0, "x": 0.0, "half_width": 3.5, "where": "norail"},
	]
	var slots: Array[Dictionary] = []
	for i in GRID_SLOTS:
		slots.append({"s": t.length - 8.0 - 7.0 * i, "x": -3.5 if i % 2 == 0 else 3.5})
	var names: Dictionary = {}
	for pair: Array in SECTIONS:
		names[pair[0]] = pair[1]
	return {"batteries": batteries, "boost_pads": pads, "grid_slots": slots, "sections": sections(t), "section_names": names}


## Sections in lap order: {name (display), mark, s0, s1}, covering [0, length).
static func sections(t: TrackPath) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in SECTIONS.size():
		var mark: String = SECTIONS[i][0]
		var s1: float = t.length
		if i + 1 < SECTIONS.size():
			s1 = t.marks[SECTIONS[i + 1][0]]
		out.append({"name": SECTIONS[i][1], "mark": mark, "s0": float(t.marks[mark]), "s1": s1})
	return out


## As a dresser: the road and nothing else, under a node called "FakeDress". Notes what
## the level had when it was called, in the node's metadata, for the test to look at.
static func dress(level: Level) -> void:
	var holder := Node3D.new()
	holder.name = "FakeDress"
	holder.set_meta(&"had", [level.level_id, level.track != null, not level.features.is_empty(), level.placements.has("batteries"),
			level.battery_nodes.size()])
	level.add_child(holder)
	level.track_root = TrackMesher.build(level.track, level.placements)
	holder.add_child(level.track_root)


## {no_rail, gaps, corners, blind, inverted}, the keys of CoilspireLayout.drive_hints().
static func drive_hints(t: TrackPath) -> Dictionary:
	var m: Dictionary = t.marks
	var gaps: Array[Dictionary] = []
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		gaps.append({"s0": s0, "s1": g["s1"], "min_speed": 30.0,
				"land_s": CoilspireLayout.simulate_jump(t, s0, 40.0)["s"], "pad_land_s": CoilspireLayout.simulate_jump(t, s0, 52.0)["s"]})
	return {
		"no_rail": [{"s0": float(m["norail"]), "s1": float(m["norail"]) + 70.0, "half_width": DemoTrack.NARROW_HALF_WIDTH}],
		"gaps": gaps,
		"corners": [
			{"name": "turn_right", "s0": float(m["turn_right"]), "s1": float(m["turn_right"]) + deg_to_rad(90.0) * 30.0, "dir": 1,
					"radius": 30.0, "section": "turn_right"},
			{"name": "climb", "s0": float(m["climb"]), "s1": float(m["home"]), "dir": -1, "radius": 30.0, "section": "climb"},
		],
		"blind": [],
		"inverted": [{"s0": float(m["inverted"]), "s1": float(m["untwist"])}],
	}
