class_name BatteryField
extends RefCounted
## The batteries of a lap as game state: which are there, who takes them, when they
## come back (DESIGN.md sections 1 and 8). Pure track-coordinate maths, no physics
## engine and no nodes of its own; the level's battery nodes are only told to show or
## hide.
##
## A kart takes a battery when the battery's s lies in the stretch the kart covered
## this tick (plus REACH_S either side), it is within REACH_X[kind] sideways and
## within REACH_H of the kart's body in height. So a kart at any speed cannot step
## over one, and the Power Cell hanging over the Spark Gap is reachable from any
## flight that clears the gap.

const RESPAWN_TIME := 6.0            ## seconds until a taken battery is back
const REACH_S := 1.6                 ## metres along the road, each side of the swept stretch
const REACH_X: Array[float] = [1.9, 2.1]   ## metres sideways, kart centre to battery: Cell, Power Cell
const REACH_H := 1.8                 ## metres between the kart's body centre and the battery
const BODY_H := 0.6                  ## height of a kart's body centre above its wheels
const MAX_STEP := 3.0                ## a kart that moved further than this in one tick teleported: no sweep

var track: TrackPath
## One entry per battery, same order as the level's list:
## {s, x, h, kind, where, index, available, timer}. AIDriver.set_pickups() takes this
## very array: it reads s, x and available.
var items: Array[Dictionary] = []
var nodes: Array = []                ## optional, same order: anything with set_available(on)
var respawn_time: float = RESPAWN_TIME
var taken_count: int = 0             ## batteries taken since the last reset

# the same data as flat arrays, for the per-tick sweep
var _s: PackedFloat32Array = PackedFloat32Array()
var _x: PackedFloat32Array = PackedFloat32Array()
var _h: PackedFloat32Array = PackedFloat32Array()
var _reach: PackedFloat32Array = PackedFloat32Array()
var _free: PackedByteArray = PackedByteArray()
var _away: int = 0                   # how many are waiting to come back


func setup(p_track: TrackPath, batteries: Array, battery_nodes: Array = []) -> void:
	track = p_track
	nodes = battery_nodes
	items = []
	var n := batteries.size()
	_s.resize(n)
	_x.resize(n)
	_h.resize(n)
	_reach.resize(n)
	_free.resize(n)
	for i in n:
		var b: Dictionary = batteries[i]
		items.append({"s": float(b["s"]), "x": float(b["x"]), "h": float(b["h"]), "kind": int(b["kind"]),
				"where": str(b.get("where", "")), "index": i, "available": true, "timer": 0.0})
		_s[i] = float(b["s"])
		_x[i] = float(b["x"])
		_h[i] = float(b["h"])
		_reach[i] = REACH_X[clampi(int(b["kind"]), 0, 1)]
	reset()


## Everything back on the track.
func reset() -> void:
	taken_count = 0
	_away = 0
	_free.fill(1)
	for it in items:
		it["available"] = true
		it["timer"] = 0.0
		_show(int(it["index"]), true)


## Counts the respawn timers down. Returns the indices that came back this tick.
func tick(dt: float) -> PackedInt32Array:
	var back := PackedInt32Array()
	if _away == 0:
		return back
	for it in items:
		if bool(it["available"]):
			continue
		var left: float = float(it["timer"]) - dt
		if left <= 0.0:
			it["available"] = true
			it["timer"] = 0.0
			_free[int(it["index"])] = 1
			_away -= 1
			_show(int(it["index"]), true)
			back.append(int(it["index"]))
		else:
			it["timer"] = left
	return back


## Index of an available battery the kart reaches this tick, or -1. `s_prev` is where
## the kart was before the tick. `mask`, if given, has one byte per battery: only those
## with a non-zero byte count (a computer driver's shopping list). Does not take it:
## call take().
func find_hit(s_now: float, s_prev: float, x: float, h: float, mask: PackedByteArray = PackedByteArray()) -> int:
	var length := track.length
	var half := length * 0.5
	var back := track.s_diff(s_prev, s_now)          # negative when driving forward
	if absf(back) > MAX_STEP:
		back = 0.0
	var lo := minf(back, 0.0) - REACH_S
	var hi := maxf(back, 0.0) + REACH_S
	var body := h + BODY_H
	var masked := not mask.is_empty()
	for i in _s.size():
		if _free[i] == 0 or (masked and mask[i] == 0):
			continue
		var rel := _s[i] - s_now
		if rel > half:
			rel -= length
		elif rel < -half:
			rel += length
		if rel < lo or rel > hi:
			continue
		if absf(x - _x[i]) > _reach[i] or absf(body - _h[i]) > REACH_H:
			continue
		return i
	return -1


## Marks battery `index` as taken; it returns after respawn_time. Returns its kind.
func take(index: int) -> int:
	var it: Dictionary = items[index]
	it["available"] = false
	it["timer"] = respawn_time
	_free[index] = 0
	_away += 1
	taken_count += 1
	_show(index, false)
	return int(it["kind"])


func is_available(index: int) -> bool:
	return bool(items[index]["available"])


func available_count() -> int:
	var n := 0
	for it in items:
		if bool(it["available"]):
			n += 1
	return n


func _show(index: int, on: bool) -> void:
	if index < nodes.size():
		var node: Variant = nodes[index]
		if node != null and is_instance_valid(node):
			node.call(&"set_available", on)
