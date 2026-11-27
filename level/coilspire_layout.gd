class_name CoilspireLayout
extends RefCounted
## Coilspire Circuit: the lap as a TrackBuilder program, plus everything that is placed
## on it (batteries, boost pads, grid slots, sections). Data only, no nodes.
##
## World frame: the start line is at the origin, the Grid Straight runs north (-Z),
## +X is east, y = 0 is the start level and the grid sea lies far below. Top view:
##
##      north (-Z)
##        ^        .--------.  Undercurrent: upside down under the island (y = 33)
##        |       /   .--.   \
##        |      |   / CC \   \  Flux Corkscrew
##        |  Live|  | curve \   \
##        |  Wire|  |        \AC \  Spark Gap     (return leg, 33 .. 49 m up)
##        |      |  ^ Grid    \Wave\
##        | Reactor | Straight  \    \
##        |  Ring \ |            O    \
##        |        ||          Loop    (@) Coilspire: 1.5 turns round the tower, +38 m
##        |  Final \/          Dynamo
##        |  Discharge
##        +---------------------------------> east (+X)
##
## Authoring notes: TrackBuilder angles are degrees, yaw + = left, pitch + = nose up,
## twist + = roll right. Every number that shapes the lap lives in P. The three marked
## "solved" come from `level/tools/layout_report.gd --solve`, which adjusts them until
## the program ends 30 m straight behind its own start, so the closing connector is a
## plain 30 m straight.

const TRACK_NAME := "Coilspire Circuit"

## Section marks in lap order: [mark name, display name]. "start" is s = 0.
const SECTIONS: Array = [
	["start", "Grid Straight"],
	["capacitor_curve", "Capacitor Curve"],
	["ac_wave", "AC Wave"],
	["loop_dynamo", "Loop Dynamo"],
	["coilspire", "Coilspire"],
	["spark_gap", "Spark Gap"],
	["flux_corkscrew", "Flux Corkscrew"],
	["undercurrent", "Undercurrent"],
	["live_wire", "Live Wire"],
	["reactor_ring", "Reactor Ring"],
	["final_discharge", "Final Discharge"],
]

const KIND_CELL := 0
const KIND_POWER := 1

## Shape parameters (metres / degrees). After changing any of them run
##   level/tools/layout_report.gd -- --solve
## and paste the three solved values back in, then tests/test_level_layout.gd.
const P: Dictionary = {
	"pre": 100.0,              # straight before the line (grid slots stand here)
	"grid_len": 140.0,         # straight after the line
	"hw_wide": 10.0,           # Grid Straight and hairpin half-width
	"hw": 8.0,                 # default half-width
	"hw_narrow": 5.0,          # Live Wire
	"cap_angle": 150.0, "cap_radius": 60.0, "cap_bank": 18.0,
	"cap_out": 14.0,
	"ac_angle": 46.0, "ac_radius": 36.0, "ac_bank": 12.0,
	"ac_out": 10.0,
	"loop_in": 50.0, "loop_radius": 22.0, "loop_shift": 22.0, "loop_out": 36.0,
	"coil_in": 10.0, "coil_twist_len": 30.0, "coil_radius": 30.0, "coil_turns": 1.5,
	"coil_climb": 38.0, "coil_out": 8.0,
	"gap_in": 16.0, "ramp_angle": 16.0, "ramp_radius": 70.0, "ramp_len": 30.0,
	"gap_lead": 2.5, "crest_angle": 28.0, "crest_radius": 18.0, "gap_tail": 4.0,
	"land_len": 70.0, "land_radius": 80.0,
	"gap_out": 8.0,
	"cork_in": 10.0, "cork_len": 108.0, "cork_out": 34.0,
	"under_twist_len": 54.0, "under_in": 8.0, "under_angle": 150.0, "under_radius": 52.0,
	"under_out": 8.0,
	"live_in": 10.0, "live_angle": 18.0, "live_radius": 75.0,
	"live_out": 12.737,          # solved
	"reactor_slope": 14.433,     # solved (degrees below level)
	"dive_in": 10.0, "reactor_angle": 20.0, "reactor_radius": 100.0, "reactor_bank": 10.0,
	"reactor_mid": 23.838,       # solved
	"kink_angle": 20.0, "kink_radius": 100.0,
	"hair_in": 14.0, "hair_radius": 38.0, "hair_bank": 20.0,
	"home": 10.0,
}

static var _cache: Dictionary = {}


## The cached lap: {"track": TrackPath, "feat": Dictionary of feature name -> s}.
static func lap() -> Dictionary:
	if _cache.is_empty():
		_cache = build_with(P)
	return _cache


static func track() -> TrackPath:
	return lap()["track"]


## Where the set pieces begin and end, name -> s in metres, in lap order:
##   cap_in cap_out               the Capacitor Curve arc
##   ac_1 ac_2 ac_3 ac_4 ac_out   start of each AC Wave bend, end of the last
##   loop_in loop_out             bottom of the loop on the way in and out (top = midway)
##   coil_twist_in wrap_in wrap_out coil_twist_out   roll, 1.5 turns round the tower, roll back
##   ramp gap landing landing_out ramp straight, lip, far edge, end of the landing slope
##   cork_in cork_out             the 360 degree roll
##   inv_in inv_out               fully upside down between these
##   live_1 live_2 live_3 live_4  start of each Live Wire bend, end of the last
##   dive_in sweep_in sweep_out kink_in kink_out dive_out   the Reactor Ring descent
##   hair_in hair_out             the hairpin arc
static func features() -> Dictionary:
	return lap()["feat"]


## Builds the lap from an explicit parameter set (the design tool varies them).
static func build_with(p: Dictionary) -> Dictionary:
	var t := program(p).build(true)
	# feature marks ("@name") are not sections: move them out of the track's marks
	var feat: Dictionary = {}
	for nm: String in t.marks.keys():
		if nm.begins_with("@"):
			feat[nm.substr(1)] = float(t.marks[nm])
			t.marks.erase(nm)
	t.finalize()
	return {"track": t, "feat": feat}


static func program(p: Dictionary) -> TrackBuilder:
	var pre: float = p["pre"]
	var hw: float = p["hw"]
	var hw_wide: float = p["hw_wide"]
	var b := TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, pre)), 1.0, hw_wide)

	# --- home straight before the line (belongs to Final Discharge) -------------
	b.straight(pre)

	# --- 1. Grid Straight ---------------------------------------------------------
	b.mark("start")
	var grid_len: float = p["grid_len"]
	b.straight(grid_len - 30.0)
	b.width(hw, 30.0)
	b.straight(30.0)

	# --- 2. Capacitor Curve: long banked right sweeper ---------------------------
	b.mark("capacitor_curve")
	b.mark("@cap_in")
	b.turn(-float(p["cap_angle"]), p["cap_radius"], p["cap_bank"])
	b.mark("@cap_out")
	b.straight(p["cap_out"])

	# --- 3. AC Wave: left, right, left, right ------------------------------------
	b.mark("ac_wave")
	var ac: float = p["ac_angle"]
	var ac_r: float = p["ac_radius"]
	var ac_b: float = p["ac_bank"]
	b.mark("@ac_1")
	b.turn(ac, ac_r, ac_b)
	b.mark("@ac_2")
	b.turn(-2.0 * ac, ac_r, ac_b)
	b.mark("@ac_3")
	b.turn(2.0 * ac, ac_r, ac_b)
	b.mark("@ac_4")
	b.turn(-ac, ac_r, ac_b)
	b.mark("@ac_out")
	b.straight(p["ac_out"])

	# --- 4. Loop Dynamo -----------------------------------------------------------
	b.mark("loop_dynamo")
	b.straight(p["loop_in"])
	b.mark("@loop_in")
	b.loop(p["loop_radius"], p["loop_shift"])
	b.mark("@loop_out")
	b.straight(p["loop_out"])

	# --- 5. Coilspire: roll left 90, wrap the outside of the tower, roll back -------
	b.mark("coilspire")
	b.straight(p["coil_in"])
	b.mark("@coil_twist_in")
	b.twist(-90.0, p["coil_twist_len"])
	b.mark("@wrap_in")
	var wrap_deg: float = 360.0 * float(p["coil_turns"])
	var wrap_len: float = deg_to_rad(wrap_deg) * float(p["coil_radius"])
	# up points away from the tower axis, right points to the sky: shift_right climbs
	b.segment(wrap_len, 0.0, -wrap_deg, 0.0, p["coil_climb"], 0.0)
	b.mark("@wrap_out")
	b.twist(90.0, p["coil_twist_len"])
	b.mark("@coil_twist_out")
	b.straight(p["coil_out"])

	# --- 6. Spark Gap: ramp, gap over a crest, landing ---------------------------
	b.mark("spark_gap")
	b.straight(p["gap_in"])
	b.pitch(p["ramp_angle"], p["ramp_radius"])
	b.mark("@ramp")
	b.straight(p["ramp_len"])
	b.mark("@gap")
	b.surface(false)
	b.straight(p["gap_lead"])
	b.pitch(-float(p["crest_angle"]), p["crest_radius"])
	b.straight(p["gap_tail"])
	b.surface(true)
	b.mark("@landing")
	b.straight(p["land_len"])
	b.pitch(float(p["crest_angle"]) - float(p["ramp_angle"]), p["land_radius"])
	b.mark("@landing_out")
	b.straight(p["gap_out"])

	# --- 7. Flux Corkscrew: 360 degree barrel roll -------------------------------
	b.mark("flux_corkscrew")
	b.straight(p["cork_in"])
	b.mark("@cork_in")
	b.twist(360.0, p["cork_len"])
	b.mark("@cork_out")
	b.straight(p["cork_out"])

	# --- 8. Undercurrent: roll 180, sweep upside down, roll back -----------------
	b.mark("undercurrent")
	b.twist(180.0, p["under_twist_len"])
	b.mark("@inv_in")
	b.straight(p["under_in"])
	# upside down, turtle right is world left: this sweeps west and then south
	b.turn(-float(p["under_angle"]), p["under_radius"])
	b.straight(p["under_out"])
	b.mark("@inv_out")
	b.twist(-180.0, p["under_twist_len"])

	# --- 9. Live Wire: narrow, no rails, a slow S ---------------------------------
	b.mark("live_wire")
	b.walls(false, false)
	b.width(p["hw_narrow"], 24.0)
	b.straight(p["live_in"])
	b.mark("@live_1")
	b.turn(p["live_angle"], p["live_radius"])
	b.mark("@live_2")
	b.turn(-2.0 * float(p["live_angle"]), p["live_radius"])
	b.mark("@live_3")
	b.turn(p["live_angle"], p["live_radius"])
	b.mark("@live_4")
	b.straight(p["live_out"])
	b.walls(true, true)

	# --- 10. Reactor Ring: fast descending sweeper --------------------------------
	# The turtle stays level and the road creeps down its own up axis (a helix), so
	# turning on the slope leaves no roll behind.
	b.mark("reactor_ring")
	b.width(hw, 20.0)
	b.straight(10.0)
	var slope: float = p["reactor_slope"]
	_descend(b, 12.0, 0.0, slope / 3.0)
	_descend(b, 12.0, 0.0, slope * 2.0 / 3.0)
	b.mark("@dive_in")
	_descend(b, p["dive_in"], 0.0, slope)
	b.bank(-float(p["reactor_bank"]))
	b.mark("@sweep_in")
	_descend(b, deg_to_rad(float(p["reactor_angle"])) * float(p["reactor_radius"]), p["reactor_angle"], slope)
	b.mark("@sweep_out")
	b.bank(0.0)
	_descend(b, p["reactor_mid"], 0.0, slope)
	b.bank(float(p["reactor_bank"]))
	b.mark("@kink_in")
	_descend(b, deg_to_rad(float(p["kink_angle"])) * float(p["kink_radius"]), -float(p["kink_angle"]), slope)
	b.mark("@kink_out")
	b.bank(0.0)
	_descend(b, 12.0, 0.0, slope * 2.0 / 3.0)
	_descend(b, 12.0, 0.0, slope / 3.0)
	b.mark("@dive_out")
	b.straight(6.0)

	# --- 11. Final Discharge: wide banked left hairpin ----------------------------
	b.mark("final_discharge")
	b.width(hw_wide, 24.0)
	b.straight(p["hair_in"])
	b.mark("@hair_in")
	b.turn(180.0, p["hair_radius"], p["hair_bank"])
	b.mark("@hair_out")
	b.straight(p["home"])
	return b



# ---------------------------------------------------------------------------
# placements
# ---------------------------------------------------------------------------

const CELL_H := 0.9                ## hover height of a Cell above the road
const POWER_H := 1.25              ## hover height of a Power Cell above the road
const GRID_SLOTS := 8

## Everything that sits on the lap:
##   batteries   Array[Dictionary] {s, x, h, kind, where}   kind 0 = Cell, 1 = Power Cell
##   boost_pads  Array[Dictionary] {s0, s1, x, half_width, where}
##   grid_slots  Array[Dictionary] {s, x}   pole position first, all behind the line
##   sections    Array[Dictionary] {name, mark, s0, s1}   in lap order, covering the lap
## `t` must be the track returned by track() / Level.make_track().
static func placements(t: TrackPath) -> Dictionary:
	var f: Dictionary = features()
	var batteries: Array[Dictionary] = []
	var pads: Array[Dictionary] = []

	# 2. Capacitor Curve: three Cells on the inside (right) line of the sweeper
	for d: float in [45.0, 80.0, 115.0]:
		_cell(batteries, t, float(f["cap_in"]) + d, 5.5, "capacitor_curve")

	# 3. AC Wave: one Cell on the inside of every apex, so they alternate sides
	_cell(batteries, t, _mid(f, "ac_1", "ac_2"), -5.0, "ac_wave")
	_cell(batteries, t, _mid(f, "ac_2", "ac_3"), 5.5, "ac_wave")
	_cell(batteries, t, _mid(f, "ac_3", "ac_4"), -5.5, "ac_wave")
	_cell(batteries, t, _mid(f, "ac_4", "ac_out"), 5.0, "ac_wave")

	# 4. Loop Dynamo: pad on the run-up, Power Cell hanging at the very top of the loop
	var loop_s: float = t.marks["loop_dynamo"]
	_pad(pads, loop_s + 12.0, loop_s + 26.0, 0.0, 3.5, "loop_dynamo")
	_power(batteries, t, _mid(f, "loop_in", "loop_out"), 0.0, POWER_H, "loop_dynamo")

	# 5. Coilspire: pad as the road goes vertical. Round the tower the road falls away
	# under the nose, so nothing is seen until it is close: the three Cells keep to one
	# lane (the sea side), and the Power Cell is right across the road against the
	# sky-side rail just before the road rolls back, its beacon showing over the curve.
	var wrap: float = f["wrap_in"]
	_pad(pads, wrap + 14.0, wrap + 28.0, 0.0, 3.5, "coilspire")
	_cell(batteries, t, wrap + 75.0, -4.0, "coilspire")
	_cell(batteries, t, wrap + 120.0, -4.0, "coilspire")
	_cell(batteries, t, wrap + 165.0, -4.0, "coilspire")
	_power(batteries, t, wrap + 252.0, 6.3, POWER_H, "coilspire")

	# 6. Spark Gap: pad on the ramp, Power Cell in mid-air over the gap. The height is
	# where a kart that left the lip at pad speed (about 52 m/s) flies; at an unboosted
	# 40 m/s it passes 0.6 m lower, at 62 m/s 0.3 m higher.
	var ramp: float = f["ramp"]
	_pad(pads, ramp + 6.0, ramp + 20.0, 0.0, 4.0, "spark_gap")
	_power(batteries, t, float(f["gap"]) + 11.0, 0.0, 1.0, "spark_gap")

	# 7. Flux Corkscrew: two Cells on opposite sides of the rolling road, then a pad on
	# the short straight before the road rolls again
	var cork: float = f["cork_in"]
	_cell(batteries, t, cork + 36.0, -4.5, "flux_corkscrew")
	_cell(batteries, t, cork + 72.0, 4.5, "flux_corkscrew")
	_pad(pads, float(f["cork_out"]) + 10.0, float(f["cork_out"]) + 24.0, 0.0, 3.5, "flux_corkscrew")

	# 8. Undercurrent: three Cells on the inside of the upside-down sweep. Upside down
	# the turn is a right-hander in road terms, so the inside is +x.
	var sweep0: float = float(f["inv_in"]) + 8.0
	var sweep1: float = float(f["inv_out"]) - 8.0
	for k: float in [0.25, 0.5, 0.75]:
		_cell(batteries, t, lerpf(sweep0, sweep1, k), 5.0, "undercurrent")

	# 9. Live Wire (half-width 5, no rails): Cells along the edges, and a Power Cell on
	# the very edge, outside of the middle bend, where a drifting kart slides off
	_cell(batteries, t, float(f["live_1"]) + 10.0, -3.6, "live_wire")
	_cell(batteries, t, float(f["live_2"]) + 10.0, 3.6, "live_wire")
	_power(batteries, t, _mid(f, "live_2", "live_3") + 6.0, -4.3, POWER_H, "live_wire")
	_cell(batteries, t, float(f["live_3"]) + 16.0, -3.6, "live_wire")

	# 10. Reactor Ring: three pads down the dive, staggered left and right
	_pad(pads, float(f["dive_in"]), float(f["dive_in"]) + 13.0, 0.0, 3.5, "reactor_ring")
	_pad(pads, float(f["sweep_out"]) + 5.0, float(f["sweep_out"]) + 19.0, 2.5, 3.0, "reactor_ring")
	_pad(pads, float(f["kink_in"]) + 18.0, float(f["kink_in"]) + 32.0, -2.5, 3.0, "reactor_ring")

	# 11. Final Discharge: Power Cell deep on the inside of the hairpin apex, 1.7 m from
	# the inner rail: only a tight, committed drift line reaches it
	var apex := _mid(f, "hair_in", "hair_out")
	_power(batteries, t, apex, -(t.half_width_at(apex) - 1.7), POWER_H, "final_discharge")

	# grid: two staggered columns behind the line, pole on the left (outside of turn 1)
	var slots: Array[Dictionary] = []
	for i in GRID_SLOTS:
		slots.append({"s": t.length - 8.0 - 7.0 * i, "x": -3.5 if i % 2 == 0 else 3.5})

	return {"batteries": batteries, "boost_pads": pads, "grid_slots": slots, "sections": sections(t)}


## Sections in lap order: {name (display), mark, s0, s1}. The last one ends at the lap
## length, so together they cover [0, length).
static func sections(t: TrackPath) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in SECTIONS.size():
		var mark: String = SECTIONS[i][0]
		var s0: float = t.marks[mark]
		var s1: float = t.length
		if i + 1 < SECTIONS.size():
			s1 = t.marks[SECTIONS[i + 1][0]]
		out.append({"name": SECTIONS[i][1], "mark": mark, "s0": s0, "s1": s1})
	return out



## What a driver needs to know about the lap, for AI lines:
##   no_rail  [{s0, s1, half_width}]                 no rails: sliding off an edge means a fall
##   gaps     [{s0, s1, min_speed, land_s, pad_land_s}]  slowest speed that clears the gap, and
##                                                   where a kart lands at 40 and at 52 m/s
##   corners  [{name, s0, s1, dir, radius, section}] dir is the steer sign: -1 left, +1 right,
##                                                   in road terms (so it is right while upside down)
##   blind    [{s0, s1}]                             round the tower the road drops away: ~18 m of sight
##   inverted [{s0, s1}]                             the road is upside down in world terms
static func drive_hints(t: TrackPath) -> Dictionary:
	var f: Dictionary = features()
	var no_rail: Array[Dictionary] = []
	var run_start := -1.0
	for i in t.count + 1:
		var open := i < t.count and t.surface[i] != 0 and t.wall_l[i] == 0 and t.wall_r[i] == 0
		if open and run_start < 0.0:
			run_start = i * t.ds
		elif not open and run_start >= 0.0:
			var mid := (run_start + i * t.ds) * 0.5
			no_rail.append({"s0": run_start, "s1": i * t.ds, "half_width": t.half_width_at(mid)})
			run_start = -1.0
	var gaps: Array[Dictionary] = []
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		var v_min := 40.0
		while v_min > 10.0 and simulate_jump(t, s0, v_min - 1.0)["landed"]:
			v_min -= 1.0
		gaps.append({"s0": s0, "s1": g["s1"], "min_speed": v_min,
				"land_s": simulate_jump(t, s0, 40.0)["s"], "pad_land_s": simulate_jump(t, s0, 52.0)["s"]})
	var corners: Array[Dictionary] = []
	var spans: Array = [
		["capacitor", "cap_in", "cap_out"], ["ac_1", "ac_1", "ac_2"], ["ac_2", "ac_2", "ac_3"],
		["ac_3", "ac_3", "ac_4"], ["ac_4", "ac_4", "ac_out"], ["undercurrent", "inv_in", "inv_out"],
		["live_1", "live_1", "live_2"], ["live_2", "live_2", "live_3"], ["live_3", "live_3", "live_4"],
		["reactor_sweep", "sweep_in", "sweep_out"], ["reactor_kink", "kink_in", "kink_out"],
		["hairpin", "hair_in", "hair_out"]]
	for sp: Array in spans:
		var s0: float = f[sp[1]]
		var s1: float = f[sp[2]]
		# mean yaw curvature over the middle half: + bends left
		var sum := 0.0
		var n := 0
		var s := lerpf(s0, s1, 0.25)
		while s <= lerpf(s0, s1, 0.75):
			sum += t.curv_yaw_at(s)
			n += 1
			s += 1.0
		var k := sum / maxi(n, 1)
		corners.append({"name": sp[0], "s0": s0, "s1": s1, "dir": -1 if k > 0.0 else 1,
				"radius": 1.0 / maxf(absf(k), 1.0e-6), "section": t.section_of((s0 + s1) * 0.5)})
	return {
		"no_rail": no_rail,
		"gaps": gaps,
		"corners": corners,
		"blind": [{"s0": float(f["wrap_in"]), "s1": float(f["wrap_out"])}],
		"inverted": [{"s0": float(f["inv_in"]), "s1": float(f["inv_out"])}],
	}

static func _mid(f: Dictionary, a: String, b: String) -> float:
	return (float(f[a]) + float(f[b])) * 0.5


static func _cell(list: Array[Dictionary], t: TrackPath, s: float, x: float, where: String) -> void:
	list.append({"s": t.wrap_s(s), "x": x, "h": CELL_H, "kind": KIND_CELL, "where": where})


static func _power(list: Array[Dictionary], t: TrackPath, s: float, x: float, h: float, where: String) -> void:
	list.append({"s": t.wrap_s(s), "x": x, "h": h, "kind": KIND_POWER, "where": where})


static func _pad(list: Array[Dictionary], s0: float, s1: float, x: float, half_width: float, where: String) -> void:
	list.append({"s0": s0, "s1": s1, "x": x, "half_width": half_width, "where": where})

static func _descend(b: TrackBuilder, length: float, yaw_deg: float, slope_deg: float) -> void:
	b.segment(length, yaw_deg, 0.0, 0.0, 0.0, -length * tan(deg_to_rad(slope_deg)))


## Point mass leaving the road at s_lip with forward speed `speed`, under the airborne
## rules of DESIGN.md section 6: gravity along -up(s) of the track below, landing where
## there is road, the mass is moving down and -1.5 < h <= 0.
## Returns {landed, s, x, h, time, peak, impact, path (Array of Vector2(s, h) if keep_path)}.
static func simulate_jump(t: TrackPath, s_lip: float, speed: float, keep_path: bool = false,
		x0: float = 0.0, gravity: float = 38.0) -> Dictionary:
	const DT := 1.0 / 120.0
	const EDGE_MARGIN := 0.5
	var s := s_lip
	var pos := t.to_world(s, x0, 0.0)
	var vel := t.fwd_at(s) * speed
	var time := 0.0
	var peak := 0.0
	var h := 0.0
	var x := x0
	var path: Array = []
	var landed := false
	var impact := 0.0
	while time < 4.0:
		var up := t.up_at(s)
		vel -= up * gravity * DT
		pos += vel * DT
		time += DT
		var c := t.project(pos, s)
		s = c.x
		x = c.y
		h = c.z
		peak = maxf(peak, h)
		if keep_path:
			path.append(Vector2(s if s >= s_lip - 1.0 else s + t.length, h))
		var up_now := t.up_at(s)
		var down_speed := -vel.dot(up_now)
		if t.has_surface(s) and absf(x) <= t.half_width_at(s) + EDGE_MARGIN and down_speed > 0.0 \
				and h > -1.5 and h <= 0.0:
			landed = true
			impact = down_speed
			break
		if h < -14.0:
			break
	return {"landed": landed, "s": s, "x": x, "h": h, "time": time, "peak": peak, "impact": impact, "path": path}
