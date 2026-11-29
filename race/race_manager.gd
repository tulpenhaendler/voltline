class_name RaceManager
extends Node
## The race itself (DESIGN.md section 8): grid, countdown, laps and ranks, finish and
## results, plus everything karts do to the world and to each other — battery pickups,
## boost pads and kart-to-kart bumps. All of it happens in tick(dt), which is pure
## simulation (no Input, no clock, no unseeded randomness), so a headless test can run
## a whole race in a loop.
##
##   var race := RaceManager.new()
##   add_child(race)
##   race.setup(level.track, Level.make_placements(level.track), level.battery_nodes)
##   race.spawn_field()                       # six karts from RaceRoster
##   race.set_player_driver(PlayerDriver.new(race.player))
##   race.start_attract()                     # title screen: everyone on AI
##   race.start_race()                        # grid, countdown, GO
##
## Drivers: every kart has an AIDriver. The player's kart is driven by the driver given
## to set_player_driver() while racing, and by its AIDriver ("autopilot") on the title
## screen, after the finish, and whenever player_autopilot is set.
##
## Forks (DESIGN.md section 12). `track` is the main lap: the grid, progress, ranks and
## the finish are in its metres whichever branch a kart takes. A kart that is between a
## split and its merge on the other branch is on that fork's alt lap (Kart.track,
## Kart.fork), and its s and x are that lap's: batteries and boost pads that carry
## "fork": i are only met by karts on that lap, the others only by karts on the main
## lap; karts on different laps are compared by where they are in the world; and the
## player's section is read from the lap the player is on. On a track without forks
## none of that runs.

enum State { TITLE, COUNTDOWN, RACING, FINISHED }

signal state_changed(state: int)
signal countdown_beat(n: int)                         ## 3, 2, 1, 0 = GO
signal lap_completed(kart: Kart, lap: int, lap_time: float)   ## lap = number of the lap just finished
signal kart_finished(kart: Kart, place: int)
signal section_entered(name: String)                  ## player only, display name
# not in the original contract
signal battery_taken(kart: Kart, index: int, kind: int)
signal battery_respawned(index: int)
signal pad_hit(kart: Kart, index: int)
signal karts_bumped(a: Kart, b: Kart, strength: float)    ## closing speed in m/s
signal all_finished

const COUNTDOWN_TIME := 3.0          ## the 3-2-1
const COUNTDOWN_LEAD := 1.2          ## quiet seconds on the grid before the "3"
const PAD_MARGIN := 0.6              ## metres a kart's centre may be outside a pad's painted width
const BUMP_LENGTH := 2.9             ## centre distance at which two karts touch nose to tail
const BUMP_WIDTH := 1.95             ## ... and side by side
const BUMP_RESTITUTION := 0.25
const BUMP_PUSH := 7.0               ## 1/s: how fast overlapping karts are pushed apart
const BUMP_MAX := 9.0                ## m/s, largest velocity change from one contact
const BUMP_SIGNAL_MIN := 1.5         ## m/s closing speed before karts_bumped is emitted
const COOLDOWN_CAP := 0.8            ## throttle share of a kart driving on after its finish

# --- contract -----------------------------------------------------------------------
var state: State = State.TITLE
var countdown: float = 0.0           ## seconds until GO (3 -> 0; above 3 during the lead-in)
var race_time: float = 0.0           ## the player's clock: stops when the player finishes
var total_laps: int = 3
var track: TrackPath
var karts: Array = []                ## all Kart nodes, in grid order
var player: Kart
var paused: bool = false

# --- extras --------------------------------------------------------------------------
var auto_tick: bool = true           ## _physics_process calls tick(); tests switch it off or just stay out of the tree
var race_seed: int = 1               ## same seed, same inputs -> same race
var player_autopilot: bool = false   ## true: the player's kart is always driven by its AIDriver
var section_laps: int = 1            ## section_entered is emitted on the player's first this-many laps (a track tour, not a ticker)
var clock: float = 0.0               ## seconds since GO; keeps running until everyone is home
var field: BatteryField = BatteryField.new()
var boost_pads: Array = []           ## {s0, s1, x, half_width, where}; with "fork": on that fork's alt lap
var grid_slots: Array = []           ## {s, x}, pole first
var sections: Array = []             ## {name, mark, s0, s1}
var finish_order: Array = []         ## karts in the order they finished
var everyone_finished: bool = false
var sim_usec: int = 0                ## microseconds spent in tick() from _physics_process, and how many ticks
var sim_ticks: int = 0

var _entries: Array[Entry] = []
var _section_names: Dictionary = {}  # mark -> display name
var _player_mark: String = ""
var _player_on_alt: bool = false     # the player's mark was last read on an alt lap
var _forked: bool = false            # the track has forks
var _pad_fork: PackedInt32Array = PackedInt32Array()   # per boost pad: -1 = main lap, else its fork
var _beat: int = 4
var _bump_cooldown: Dictionary = {}  # pair key -> seconds


## Per-kart bookkeeping.
class Entry extends RefCounted:
	var kart: Kart
	var def: Dictionary
	var index: int = 0
	var ai: AIDriver                 # this kart's computer driver (the autopilot, for the player)
	var roster_ai: AIDriver          # the one built from the roster; `ai` unless replace_ai() swapped it
	var human: RefCounted = null     # the player's own driver, if any
	var prev_s: float = 0.0
	var prev_fork: int = -1          # the lap prev_s is on: -1 the main lap, else that fork's alt lap
	var alt_run: bool = false        # it is on an alt branch, past the gore (counted in stats.alt_laps)
	var on_pad: int = -1
	var stats: Dictionary = {}
	var appetite: float = 1.0        # share of the batteries this kart goes for each lap
	var rest: float = 0.0            # seconds it leaves batteries alone after an Overdrive
	var rest_left: float = 0.0
	var wants: PackedByteArray       # per battery: on this lap's shopping list (empty = all)
	var wants_lap: int = -999
	var pickups: Array[Dictionary] = []   # what its AIDriver steers for: {s, x, available}
	var alt_pickups: Array = []      # the same per fork, for that fork's alt lap: [{s, x, available, index}]


# ---------------------------------------------------------------------------
# setup
# ---------------------------------------------------------------------------

## placements: Level.make_placements(track) — {batteries, boost_pads, grid_slots,
## sections} and, for a track with forks, section_names (mark -> display name for the
## marks of every lap). battery_nodes: the level's battery nodes (optional; headless
## races pass none).
func setup(p_track: TrackPath, placements: Dictionary, battery_nodes: Array = []) -> void:
	track = p_track
	boost_pads = placements.get("boost_pads", [])
	grid_slots = placements.get("grid_slots", [])
	sections = placements.get("sections", [])
	_section_names.clear()
	for sec: Dictionary in sections:
		_section_names[str(sec["mark"])] = str(sec["name"])
	var names: Dictionary = placements.get("section_names", {})
	for mark: Variant in names:
		_section_names[str(mark)] = str(names[mark])
	_forked = not track.forks.is_empty()
	_pad_fork.resize(boost_pads.size())
	for i in boost_pads.size():
		var fork := int((boost_pads[i] as Dictionary).get("fork", -1))
		_pad_fork[i] = fork if fork >= 0 and fork < track.forks.size() else -1
	field.setup(track, placements.get("batteries", []), battery_nodes)


## Creates the six karts of RaceRoster as children of `parent` (default: this node)
## and puts them on the grid. visuals = false makes simulation-only karts.
func spawn_field(parent: Node = null, visuals: bool = true) -> void:
	var host: Node = parent if parent != null else self
	for def: Dictionary in RaceRoster.entries():
		var k := Kart.new()
		k.name = str(def["name"]).capitalize()
		k.visuals_enabled = visuals
		k.auto_tick = false
		k.display_name = str(def["name"])
		k.kart_color = Color(str(def["color"]))
		k.is_player = bool(def["is_player"])
		var tune := KartTuning.new()
		if not k.is_player:
			tune.top_speed = RaceRoster.BASE_TOP_SPEED * float(def["pace"])
		k.tuning = tune
		host.add_child(k)
		add_kart(k, def)
	_place_on_grid()


## Adds a kart to the race. def: {name, color, skill, pace, knobs, is_player}.
func add_kart(kart: Kart, def: Dictionary) -> void:
	var e := Entry.new()
	e.kart = kart
	e.def = def
	e.index = _entries.size()
	_entries.append(e)
	karts.append(kart)
	if kart.is_player:
		player = kart
	e.stats = _fresh_stats()
	kart.lap_completed.connect(func(lap: int, lap_time: float) -> void:
		if state == State.RACING or state == State.FINISHED:
			lap_completed.emit(kart, lap, lap_time))
	kart.respawned.connect(func() -> void: e.stats["respawns"] += 1)
	kart.fell_off.connect(func() -> void: e.stats["falls"] += 1)
	kart.wall_hit.connect(func(_strength: float) -> void: e.stats["wall_hits"] += 1)
	kart.jumped.connect(func() -> void: e.stats["jumps"] += 1)
	kart.landed.connect(func(_impact: float) -> void: e.stats["landings"] += 1)
	kart.overdrive_started.connect(func() -> void: e.stats["overdrives"] += 1)
	kart.overdrive_ended.connect(func() -> void:
		if e.rest > 0.0:
			e.rest_left = e.rest
			_refresh_wants(e))
	kart.drift_stage_changed.connect(func(stage: int) -> void:
		e.stats["drift_stage_max"] = maxi(int(e.stats["drift_stage_max"]), stage))
	kart.boost_started.connect(func(kind: StringName, stage: int) -> void:
		if kind == Kart.KIND_DRIFT and stage >= 1 and stage <= 3:
			(e.stats["boosts"] as Array)[stage - 1] += 1
		elif kind == Kart.KIND_START:
			e.stats["start_boost"] = true)


## The human (or scripted) driver of the player's kart: anything with update(dt).
func set_player_driver(driver: RefCounted) -> void:
	var e := _entry_of(player)
	if e != null:
		e.human = driver


## The driver in charge of a kart right now.
func driver_of(kart: Kart) -> RefCounted:
	var e := _entry_of(kart)
	if e == null:
		return null
	return e.human if _human_drives(e) else e.ai


## The computer driver of a kart (for the player: the autopilot).
func ai_of(kart: Kart) -> AIDriver:
	var e := _entry_of(kart)
	return e.ai if e != null else null


## Swaps a kart's computer driver for another one (design tools and tests: a stand-in
## for a kind of human). The new driver gets this kart's battery list and the field.
## Lasts until the next start, which puts every kart back on its roster driver.
func replace_ai(kart: Kart, ai: AIDriver, appetite: float = 1.0) -> void:
	var e := _entry_of(kart)
	if e == null:
		return
	e.appetite = clampf(appetite, 0.0, 1.0)
	e.rest = 0.0
	e.rest_left = 0.0
	_refresh_wants(e)
	ai.set_pickups(e.pickups)
	for fi in e.alt_pickups.size():
		ai.set_route_pickups(fi, e.alt_pickups[fi])
	ai.set_rivals(karts)
	e.ai = ai


## Counters since the last start: respawns, falls, wall_hits, jumps, landings, cells,
## power_cells, pads, overdrives, boosts [SPARK, SURGE, PLASMA], drift_stage_max,
## bumps, start_boost, and for a track with forks alt_laps (how many times the kart
## went through an alt branch: past its gore on the alt lap) and lap_changes (how many
## times it changed lap, either way).
func stats_of(kart: Kart) -> Dictionary:
	var e := _entry_of(kart)
	return e.stats if e != null else {}


# ---------------------------------------------------------------------------
# flow
# ---------------------------------------------------------------------------

## Title screen: the whole field races on AI behind the title card, with no end.
func start_attract() -> void:
	_reset_field()
	for k: Kart in karts:
		k.control_locked = false
	countdown = 0.0
	_set_state(State.TITLE)


## Everyone to the grid, controls locked, countdown running.
func start_race() -> void:
	_reset_field()
	for k: Kart in karts:
		k.control_locked = true
	countdown = COUNTDOWN_TIME + COUNTDOWN_LEAD
	_beat = int(COUNTDOWN_TIME) + 1
	_set_state(State.COUNTDOWN)


## One simulation step. Does nothing while paused.
func tick(dt: float) -> void:
	if paused or track == null or dt <= 0.0:
		return
	if state == State.COUNTDOWN:
		countdown -= dt
		while _beat > 1 and countdown <= float(_beat - 1):
			_beat -= 1
			countdown_beat.emit(_beat)
		if countdown <= 0.0:
			countdown = 0.0
			_beat = 0
			for k: Kart in karts:
				k.control_locked = false
			_set_state(State.RACING)
			countdown_beat.emit(0)
			# the karts are released and drive in this very tick: it is the first tick of
			# the race, for the race clock as for their own lap clocks
			clock += dt
			race_time = clock
	elif state == State.RACING or state == State.FINISHED:
		if not everyone_finished:
			clock += dt
		if state == State.RACING:
			race_time = clock

	# drivers, then karts, in grid order
	for e in _entries:
		e.prev_s = e.kart.s
		var respawns := 0
		if _forked:
			e.prev_fork = _fork_of(e.kart)
			respawns = int(e.stats["respawns"])
		var drv: RefCounted = e.human if _human_drives(e) else e.ai
		if drv != null:
			drv.call(&"update", dt)
		e.kart.tick(dt)
		if _forked:
			_count_laps(e, respawns)

	_bump_karts(dt)
	_collect_batteries(dt)
	_check_pads()
	if state == State.RACING or state == State.FINISHED:
		_check_finishes()
	_update_ranks()
	_update_section()


## Rows for Hud.show_results(), best first: {place, name, time, best_lap, is_player,
## color, finished}. A kart still racing has time -1 and its current position.
func results() -> Array:
	var rows: Array = []
	var order: Array = karts.duplicate()
	order.sort_custom(func(a: Kart, b: Kart) -> bool: return a.rank < b.rank)
	for k: Kart in order:
		var best := -1.0
		for lt: float in k.lap_times:
			if best < 0.0 or lt < best:
				best = lt
		rows.append({"place": k.rank, "name": k.display_name, "time": k.finish_time if k.finished else -1.0,
				"best_lap": best, "is_player": k.is_player, "color": k.kart_color, "finished": k.finished})
	return rows


func _physics_process(delta: float) -> void:
	if auto_tick:
		var t0 := Time.get_ticks_usec()
		tick(delta)
		sim_usec += Time.get_ticks_usec() - t0
		sim_ticks += 1


# ---------------------------------------------------------------------------
# internals
# ---------------------------------------------------------------------------

func _set_state(new_state: State) -> void:
	state = new_state
	state_changed.emit(int(state))


func _entry_of(kart: Kart) -> Entry:
	for e in _entries:
		if e.kart == kart:
			return e
	return null


func _human_drives(e: Entry) -> bool:
	if e.human == null or player_autopilot or e.kart.finished:
		return false
	return state == State.COUNTDOWN or state == State.RACING


static func _fresh_stats() -> Dictionary:
	return {"respawns": 0, "falls": 0, "wall_hits": 0, "jumps": 0, "landings": 0, "cells": 0, "power_cells": 0,
			"pads": 0, "overdrives": 0, "boosts": [0, 0, 0], "drift_stage_max": 0, "bumps": 0, "start_boost": false,
			"alt_laps": 0, "lap_changes": 0}


# The lap a kart is on, as BatteryField and the pads count it: -1 the main lap, else
# the index of the fork whose alt lap it is.
static func _fork_of(kart: Kart) -> int:
	return -1 if kart.fork == null else kart.fork.index


# Forks, after a kart's tick: its changes of lap and its passes of an alt branch.
# `respawns` is its count of respawns before the tick: where a respawn puts a kart is
# not a change of lap by driving. A kart has gone through an alt branch once it is past
# the gore on the alt lap: before that it may still cross back to the main road.
func _count_laps(e: Entry, respawns: int) -> void:
	var k := e.kart
	if _fork_of(k) != e.prev_fork and int(e.stats["respawns"]) == respawns:
		e.stats["lap_changes"] += 1
	if k.fork == null:
		e.alt_run = false
	elif not e.alt_run and k.s >= k.fork.gore_alt and k.s < k.fork.join_alt:
		# a pass of the branch counts between its gore and its join: a kart that only
		# touches the alt lap where the two roads come together again drove the other one
		e.alt_run = true
		e.stats["alt_laps"] += 1


func _place_on_grid() -> void:
	for e in _entries:
		var slot: Dictionary = grid_slots[e.index % grid_slots.size()] if not grid_slots.is_empty() \
				else {"s": track.length - 8.0 - 7.0 * e.index, "x": 0.0}
		e.kart.setup(track, float(slot["s"]), float(slot["x"]))
		e.prev_s = e.kart.s
		e.prev_fork = -1
		e.alt_run = false
		e.on_pad = -1


# Back to the grid with fresh drivers, batteries and counters.
func _reset_field() -> void:
	clock = 0.0
	race_time = 0.0
	finish_order.clear()
	everyone_finished = false
	_bump_cooldown.clear()
	field.reset()
	_place_on_grid()
	for e in _entries:
		e.stats = _fresh_stats()
		var k := e.kart
		k.rank = e.index + 1
		# The driver is put back exactly as new, so that a restart replays exactly (it
		# holds a seeded RNG, and knobs the race changes). It is not rebuilt: analysing
		# the track costs about 8 ms per driver, which was a 100 ms stall on every start.
		var ai_seed := race_seed * 97 + e.index * 13 + 5
		var ai := e.roster_ai
		if ai == null:
			ai = AIDriver.new(k, null, float(e.def.get("skill", 0.7)), ai_seed)
			e.roster_ai = ai
		else:
			ai.reset(ai_seed)
		ai.track = track
		var knobs: Dictionary = e.def.get("knobs", {})
		for key: String in knobs:
			ai.set(key, knobs[key])
		ai.prepare()                     # analyses the track on the first start only
		e.appetite = clampf(float(e.def.get("appetite", 1.0)), 0.0, 1.0)
		e.rest = maxf(float(e.def.get("rest", 0.0)), 0.0)
		e.rest_left = 0.0
		e.wants = PackedByteArray()
		e.wants_lap = -999
		e.pickups = []
		for it in field.items:
			e.pickups.append({"s": it["s"], "x": it["x"], "available": true})
		e.alt_pickups = _alt_pickups() if _forked else []
		_refresh_wants(e)
		ai.set_pickups(e.pickups)
		for fi in e.alt_pickups.size():
			ai.set_route_pickups(fi, e.alt_pickups[fi])
		ai.set_rivals(karts)
		e.ai = ai
	_player_mark = track.section_of(player.s) if player != null else ""
	_player_on_alt = false
	_update_ranks()


# What a computer driver steers for along each fork's alt lap, in that lap's metres:
# the batteries of the alt branch, and those of the main lap that are not on the main
# branch (the road before the split and after the merge is the same road).
func _alt_pickups() -> Array:
	var out: Array = []
	for f: TrackFork in track.forks:
		var list: Array[Dictionary] = []
		for it in field.items:
			var on := int(it["fork"])
			var s: float = it["s"]
			if on == f.index:
				list.append({"s": s, "x": it["x"], "available": true, "index": it["index"]})
			elif on < 0 and not f.main_on_branch(s):
				list.append({"s": f.to_alt(s), "x": it["x"], "available": true, "index": it["index"]})
		out.append(list)
	return out


# A computer driver only goes for (and only takes) a share of the batteries, drawn
# afresh every lap: its appetite. And for a while after an Overdrive it leaves them all
# alone: its rest. Batteries are shared and take 6 s to come back, so without this the
# kart in front would strip the lap bare for everyone behind it, and a lucky run of
# Power Cells would decide the race.
func _refresh_wants(e: Entry) -> void:
	var n := field.items.size()
	if e.appetite >= 1.0 and e.rest_left <= 0.0:
		e.wants = PackedByteArray()
	else:
		e.wants.resize(n)
		for i in n:
			e.wants[i] = 1 if e.rest_left <= 0.0 and _hash01(race_seed, e.index, e.kart.lap, i) < e.appetite else 0
	e.wants_lap = e.kart.lap
	_refresh_pickups(e)


func _refresh_pickups(e: Entry) -> void:
	for i in e.pickups.size():
		e.pickups[i]["available"] = field.is_available(i) and (e.wants.is_empty() or e.wants[i] != 0)
	if not _forked:
		return
	# the main lap's list has an entry for every battery: those of an alt lap are never
	# there for a driver on the main lap
	for i in e.pickups.size():
		if field.fork_of(i) >= 0:
			e.pickups[i]["available"] = false
	for list: Array in e.alt_pickups:
		for p: Dictionary in list:
			var i := int(p["index"])
			p["available"] = field.is_available(i) and (e.wants.is_empty() or e.wants[i] != 0)


static func _hash01(a: int, b: int, c: int, d: int) -> float:
	var v := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791) ^ (d * 49979687)
	v = (v ^ (v >> 15)) * 2246822519
	v = (v ^ (v >> 13)) * 3266489917
	v = v ^ (v >> 16)
	return float(v & 0xffffff) / 16777216.0


func _collect_batteries(dt: float) -> void:
	var changed := false
	for idx in field.tick(dt):
		changed = true
		battery_respawned.emit(idx)
	for e in _entries:
		var k := e.kart
		if e.rest_left > 0.0:
			e.rest_left -= dt
			if e.rest_left <= 0.0:
				e.rest_left = 0.0
				_refresh_wants(e)
		if e.wants_lap != k.lap:
			_refresh_wants(e)
		if k.respawning:
			continue
		var hit: int
		if _forked:
			# after a change of lap the kart's s is in other metres than a tick ago (at a
			# merge it jumps by the fork's shift): nothing is swept on that tick
			var on := _fork_of(k)
			hit = field.find_hit(k.s, e.prev_s if on == e.prev_fork else k.s, k.x, k.h, e.wants, on)
		else:
			hit = field.find_hit(k.s, e.prev_s, k.x, k.h, e.wants)
		if hit < 0:
			continue
		var kind := field.take(hit)
		changed = true
		e.stats["power_cells" if kind == 1 else "cells"] += 1
		k.add_battery(kind)
		battery_taken.emit(k, hit, kind)
	if changed:
		for e in _entries:
			_refresh_pickups(e)


func _check_pads() -> void:
	for e in _entries:
		var k := e.kart
		var on := -1
		if k.grounded and not k.respawning:
			var lap := _fork_of(k) if _forked else -1
			for i in boost_pads.size():
				if _forked and _pad_fork[i] != lap:
					continue                     # a pad of another lap
				var pad: Dictionary = boost_pads[i]
				if k.s >= float(pad["s0"]) and k.s <= float(pad["s1"]) \
						and absf(k.x - float(pad["x"])) <= float(pad["half_width"]) + PAD_MARGIN:
					on = i
					break
		if on >= 0 and on != e.on_pad:
			e.stats["pads"] += 1
			k.apply_pad_boost()
			pad_hit.emit(k, on)
		e.on_pad = on


# Karts are ellipses in the road plane (long along the road). Touching karts exchange
# velocity along the contact normal and are pushed apart. With one of the two on the
# alt lap of a fork their s are not on one scale: they are compared by where they are
# in the world, in the road frame of the first kart's own lap, so karts on different
# laps touch where their roads overlap and nowhere else.
func _bump_karts(dt: float) -> void:
	for key: int in _bump_cooldown.keys():
		var left: float = float(_bump_cooldown[key]) - dt
		if left <= 0.0:
			_bump_cooldown.erase(key)
		else:
			_bump_cooldown[key] = left
	var n := karts.size()
	for i in n:
		var a: Kart = karts[i]
		if a.respawning:
			continue
		for j in range(i + 1, n):
			var b: Kart = karts[j]
			var fr: Transform3D
			if _forked and (a.fork != null or b.fork != null):
				if b.respawning or a.pos.distance_squared_to(b.pos) > 25.0:
					continue
				fr = a.track.frame_at(a.s)
			else:
				if b.respawning or absf(track.s_diff(a.s, b.s)) > 5.0:
					continue
				fr = track.frame_at(a.s)
			var d := b.pos - a.pos
			if absf(d.dot(fr.basis.y)) > 1.3:
				continue
			var dl := d.dot(-fr.basis.z) / BUMP_LENGTH
			var dw := d.dot(fr.basis.x) / BUMP_WIDTH
			var q := sqrt(dl * dl + dw * dw)
			if q >= 1.0:
				continue
			# contact normal: gradient of the ellipse, from a toward b
			var nl := dl / BUMP_LENGTH
			var nw := dw / BUMP_WIDTH
			var nlen := sqrt(nl * nl + nw * nw)
			var normal: Vector3
			if nlen < 1.0e-5:
				normal = fr.basis.x if i % 2 == 0 else -fr.basis.x
			else:
				normal = (-fr.basis.z * nl + fr.basis.x * nw) / nlen
			var closing := (a.vel - b.vel).dot(normal)
			var overlap := (1.0 - q) * BUMP_WIDTH
			var impulse := maxf(closing * (1.0 + BUMP_RESTITUTION) * 0.5, (closing + overlap * BUMP_PUSH) * 0.5)
			if impulse <= 0.0:
				continue
			impulse = minf(impulse, BUMP_MAX)
			a.bump(-normal * impulse)
			b.bump(normal * impulse)
			if closing >= BUMP_SIGNAL_MIN:
				var key := i * 64 + j
				if not _bump_cooldown.has(key):
					_bump_cooldown[key] = 0.4
					_entries[i].stats["bumps"] += 1
					_entries[j].stats["bumps"] += 1
					karts_bumped.emit(a, b, closing)


func _check_finishes() -> void:
	var goal := total_laps * track.length
	# several karts crossing in the same tick: the one further past the line was first
	var crossed: Array = []
	for k: Kart in karts:
		if not k.finished and k.progress >= goal:
			crossed.append(k)
	if crossed.is_empty():
		return
	crossed.sort_custom(func(a: Kart, b: Kart) -> bool:
		if a.progress != b.progress:
			return a.progress > b.progress
		return karts.find(a) < karts.find(b))
	for k: Kart in crossed:
		k.finished = true
		k.finish_time = clock
		finish_order.append(k)
		k.rank = finish_order.size()
		var e := _entry_of(k)
		# the cool-down lap: on AI (the player's autopilot takes over), easing off
		e.ai.use_overdrive = false
		e.ai.throttle_cap = minf(e.ai.throttle_cap, COOLDOWN_CAP)
		e.ai.drift_max_stage = 0
		kart_finished.emit(k, k.rank)
		if k == player and state == State.RACING:
			race_time = clock
			_set_state(State.FINISHED)
	if finish_order.size() == karts.size() and not everyone_finished:
		everyone_finished = true
		if state == State.RACING:
			_set_state(State.FINISHED)
		all_finished.emit()


# Finished karts keep their place; the rest are ordered by distance covered.
func _update_ranks() -> void:
	var running: Array = []
	for k: Kart in karts:
		if not k.finished:
			running.append(k)
	running.sort_custom(func(a: Kart, b: Kart) -> bool:
		if a.progress != b.progress:
			return a.progress > b.progress
		return karts.find(a) < karts.find(b))
	var place := finish_order.size()
	for k: Kart in running:
		place += 1
		k.rank = place


func _update_section() -> void:
	if player == null:
		return
	var mark: String
	if _forked:
		# Read on the lap the player is on, so each branch of a fork has its own name. In
		# the stretches where the two roads overlap the player can still change lap by
		# drifting across: nothing is announced there. And coming back to the main lap
		# is not entering a section: the one the merge lies in began before the fork.
		var pf := player.fork
		if pf != null:
			if player.s < pf.gore_alt or player.s >= pf.join_alt:
				return
		else:
			for f: TrackFork in track.forks:
				if (player.s >= f.split_s and player.s < f.gore_main) or (player.s >= f.join_main and player.s < f.merge_main):
					return
		mark = player.track.section_of(player.s)
		var was_alt := _player_on_alt
		_player_on_alt = pf != null
		if was_alt and pf == null:
			_player_mark = mark
			return
	else:
		mark = track.section_of(player.s)
	if mark == _player_mark:
		return
	_player_mark = mark
	if state == State.RACING and not player.finished and player.lap <= section_laps:
		section_entered.emit(str(_section_names.get(mark, mark)))
