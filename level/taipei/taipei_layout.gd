class_name TaipeiLayout
extends RefCounted
## Neo Taipei: the lap as a TrackBuilder program, both branches of its fork, plus
## everything that is placed on it (batteries, boost pads, grid slots, sections).
## Data only, no nodes. DESIGN.md section 15 is the brief, section 12 the fork contract.
##
## World frame: the start line is at the origin, the Neon Boulevard runs north (-Z),
## +X is east, the street level is y = 0. The lap is clockwise. Top view:
##
##  north (-Z)
##    ^     Dragon Gate  Lantern Temple   Jade Garden          Sky Bridge (up a tower, 82 m, down the other)
##    |       .--------[steps, hall]-----~~S~~--koi bridge------|^|=======|v|-----.
##    |      /  z = -220                                                           \  Riverside
##    |     |                                                                       | Sweep
##    | Neon|           Scooter    Lantern    Ferris       NIGHT MARKET             | (180 deg, R 80)
##    | Boul|           Turn       Festival   Loop     .---Lantern Skyway (roofs)--./
##    | evard  Dragon  .-----------(corkscrew)-(O)----<                             >--'  z = -60
##    |     |  Run    /  z = -38                       '---Market Street (stalls)--'
##    | s=0-+-  |    |                                  (the fork: skyway north, street south)
##    |     |   v    |
##    |      \_Dragon/   x = 76
##    |       Hairpin
##    +----------------------------------------------------------------------------------> east (+X)
##
## The fork. The game keeps two closed laps that are the same road except between the
## split and the merge: the main lap (track()) runs through Market Street, the alt lap
## (alt_track()) over the Lantern Skyway. program(p, alt) lays both from one piece of
## code. Every `s` below is main-lap metres unless it says alt; after the merge an
## alt-lap s is the main-lap s plus alt.length - main.length.
##
## Authoring notes: TrackBuilder angles are degrees, yaw + = left, pitch + = nose up,
## twist + = roll right. Every number that shapes the lap lives in P. The seven marked
## "solved" come from `level/tools/taipei_report.gd --solve`: four make both branches
## of the fork reach the merge with the same transform, a whole number of builder steps
## apart; three make the program end 30 m straight behind its own start, so the closing
## connector is a plain straight.
##
## The two laps and the builder's arithmetic (DESIGN.md section 12, "Authoring the two
## laps"). The builder works in 32-bit floats with a step of total / n, so two programs
## of different length lay the same segments millimetres apart. Two things keep the
## road the laps share the same road, to a few tenths of a millimetre:
## - both programs end with a few centimetres of straight that bring their length to a
##   whole number of builder steps (pad()): the step is then exactly 0.25 m, and the
##   road before the split is laid by the very same steps in both laps;
## - the two branches differ in length by a whole number of steps (1.0 m), so the road
##   after the merge falls on the same steps in both laps too.

const TRACK_NAME := "Neo Taipei"

## Display name of the first bend of the lap: where the game names the drift button on
## lap 1 (main.gd reads it through LevelCatalog.constant()).
const DRIFT_HINT_SECTION := "Dragon Gate"

## Section marks of the main lap in lap order: [mark name, display name]. "start" is s = 0.
const SECTIONS: Array = [
	["start", "Neon Boulevard"],
	["dragon_gate", "Dragon Gate"],
	["temple", "Lantern Temple"],
	["jade_garden", "Jade Garden"],
	["sky_bridge", "Sky Bridge"],
	["riverside", "Riverside Sweep"],
	["night_market", "Night Market"],
	["ferris_loop", "Ferris Loop"],
	["lantern_festival", "Lantern Festival"],
	["dragon_hairpin", "Dragon Hairpin"],
]

## The alt lap has the same marks plus this one at the split (on the main lap
## `night_market` runs on through Market Street).
const ALT_MARK := "lantern_skyway"
const ALT_NAME := "Lantern Skyway"


const KIND_CELL := 0
const KIND_POWER := 1

## Shape parameters (metres / degrees). After changing any of them run
##   level/tools/taipei_report.gd -- --solve
## and paste the seven solved values back in, then tests/test_level_taipei_layout.gd.
const P: Dictionary = {
	"pre": 100.0,              # straight before the line (grid slots stand here)
	"grid_len": 150.0,         # straight after the line
	"hw_wide": 10.0,           # Neon Boulevard and hairpin half-width
	"hw": 8.0,                 # default half-width
	# Dragon Gate
	"gate_angle": 90.0, "gate_radius": 70.0, "gate_bank": 14.0,
	"gate_out": 24.0,
	# Lantern Temple: steps up to the terrace, the hall
	"steps_angle": 10.0, "steps_radius": 60.0, "steps_len": 27.0,
	"hall_len": 106.0,
	# Jade Garden: S-bends coming down what the steps climbed, moon gate, Koi Bridge
	"garden_in": 20.0, "garden_angle": 45.0, "garden_radius": 42.0, "garden_bank": 10.0,
	"garden_slope": 2.82603,     # solved (closure: degrees below level)
	"moon_in": 12.0, "moon_out": 24.0,
	"hw_bridge": 6.0, "bridge_len": 70.0, "hump_angle": 6.0, "hump_radius": 100.0,
	"bridge_out": 49.9353,       # solved (closure: the east-west straight)
	# Sky Bridge: run-up, quarter pipe up, straight up, over the edge, deck, and the mirror image
	"sky_run": 30.0, "sky_radius": 28.0, "sky_rise": 35.5, "sky_top_radius": 18.5, "deck_len": 70.0,
	"sky_out": 30.0,
	# Riverside Sweep
	"river_radius": 80.0, "river_bank": 16.0,
	"river_out": 20.0,
	# Night Market: approach (the arch stands arch_at into it), the fork, run-out
	"market_in": 50.0, "arch_at": 20.0, "market_out": 20.0,
	# the fork: each branch leaves by an S-bend and comes back by its mirror image
	"fork_angle": 22.0, "fork_radius": 60.0, "fork_mid": 12.0,
	# Market Street (main lap, the left branch)
	"hw_street": 6.5, "street_in": 34.0,
	"chic_angle": 16.0, "chic_radius": 45.0, "street_mid": 58.0,
	"street_out": 45.0934,       # solved (fork: same advance as the skyway)
	# Lantern Skyway (alt lap, the right branch)
	"skyway_in": 13.0,
	"ramp_angle": 15.0, "ramp_radius": 30.0,
	"ramp_up_len": 24.3299,      # solved (fork: both branches a whole number of builder steps apart)
	"roof_in": 4.0,
	"kick_angle": 11.0, "kick_radius": 40.0, "kick_len": 10.0,
	"gap_lead": 0.5, "crest_radius": 18.0, "gap_tail": 7.35,
	"land_angle": 7.0, "land_len": 30.0, "land_radius": 60.0, "land_out": 14.0,
	"hw_roof": 6.0, "open_len": 50.0, "open_out": 4.0,
	"ramp_down_len": 16.3644,    # solved (fork: back down to y = 0)
	"skyway_out": 13.0,
	"skyway_back_mid": 11.9995,  # solved (fork: sideways; fork_mid give or take the turtle's rounding)
	# Ferris Loop
	"loop_in": 40.0, "loop_radius": 22.0, "loop_shift": 22.0, "loop_out": 36.0,
	# Lantern Festival
	"cork_in": 10.0, "cork_len": 100.0, "cork_out": 20.0,
	# Dragon Hairpin: Scooter Turn, Dragon Run, the hairpin
	"turn_radius": 45.0,
	"run_len": 132.8947,         # solved (closure: the north-south straight)
	"hair_radius": 38.0, "hair_bank": 20.0,
	"home": 10.0,
}

## Straight laid after the merge by fork_fragment(), and how far into it the design
## tool reads the transform a branch arrives with.
const FRAGMENT_TAIL := 16.0
const FRAGMENT_PROBE := 8.0

static var _cache: Dictionary = {}


## The cached laps:
##   track, alt          the main lap and the alt lap (TrackPath)
##   feat, alt_feat      feature name -> s on that lap
##   bends, alt_bends    [{name, s0, s1}] every real bend of that lap, in lap order
static func lap() -> Dictionary:
	if _cache.is_empty():
		_cache = build_with(P)
		_link(_cache["track"], _cache["alt"])
	return _cache


## The main lap (through Market Street), with its fork linked (track().forks[0]).
static func track() -> TrackPath:
	return lap()["track"]


## The alt lap (over the Lantern Skyway).
static func alt_track() -> TrackPath:
	return lap()["alt"]


## The fork (DESIGN.md section 12): Market Street is on the main lap, the Lantern Skyway
## on fork().alt.
static func fork() -> TrackFork:
	var forks: Array = track().forks
	return forks[0] if not forks.is_empty() else null


## Where the set pieces begin and end on the main lap, name -> s in metres, in lap order:
##   gate_in gate_out                  the Dragon Gate arc
##   steps_in hall_in hall_out         foot of the temple steps, the hall on the terrace
##   garden_1 garden_2 garden_3 garden_out   start of each garden bend, end of the last
##   moon_gate bridge_in bridge_out    the gate, the Koi Bridge (no rails between these two)
##   sky_in sky_up_in sky_up_out       foot of the tower, the vertical climb
##   deck_in deck_out                  the level bridge 82 m up
##   sky_down_in sky_down_out sky_out  the vertical descent, back on the street
##   river_in river_out                the Riverside Sweep arc
##   market_arch                       the arch on the approach
##   fork_split fork_merge             the NOMINAL ends of the fork: the centre lines part
##                                     6 m before the first and are one again 6 m after the second
##   street_in street_out              Market Street between its two S-bends
##   chicane_in chicane_1_out chicane_2_in chicane_out   the two chicanes
##   loop_in loop_out                  bottom of the loop on the way in and out (top = midway)
##   cork_in cork_out                  the 360 degree roll
##   turn_in turn_out                  the Scooter Turn arc
##   run_in hair_in hair_out           the Dragon Run, the hairpin arc
static func features() -> Dictionary:
	return lap()["feat"]


## The same on the alt lap (alt-lap s): every feature above that is not in Market
## Street, and between fork_split and fork_merge
##   ramp_up_in roof_in                the ramp up to the roofs, its top
##   kicker gap landing                the kicker, the lip, the far edge of the gap
##   open_in open_out                  the roof without rails
##   ramp_down_in ramp_down_out        the ramp back down to the street
static func alt_features() -> Dictionary:
	return lap()["alt_feat"]


## Builds both laps from an explicit parameter set (the design tool varies them).
## The laps are not linked: lap() does that for the cached pair.
static func build_with(p: Dictionary) -> Dictionary:
	var main := _build(p, false)
	var other := _build(p, true)
	return {"track": main["track"], "feat": main["feat"], "bends": main["bends"],
			"alt": other["track"], "alt_feat": other["feat"], "alt_bends": other["bends"]}


static func _build(p: Dictionary, alt: bool) -> Dictionary:
	var t := program(p, alt).build(true)
	# feature marks ("@name") and bend marks ("#name", "#name/") are not sections: move
	# them out of the track's marks
	var feat: Dictionary = {}
	var bend_s0: Dictionary = {}
	var bend_s1: Dictionary = {}
	for nm: String in t.marks.keys():
		if nm.begins_with("@"):
			feat[nm.substr(1)] = float(t.marks[nm])
			t.marks.erase(nm)
		elif nm.begins_with("#"):
			if nm.ends_with("/"):
				bend_s1[nm.substr(1, nm.length() - 2)] = float(t.marks[nm])
			else:
				bend_s0[nm.substr(1)] = float(t.marks[nm])
			t.marks.erase(nm)
	t.finalize()
	var bends: Array[Dictionary] = []
	for nm: String in bend_s0:
		bends.append({"name": nm, "s0": float(bend_s0[nm]), "s1": float(bend_s1[nm])})
	bends.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s0"]) < float(b["s0"]))
	return {"track": t, "feat": feat, "bends": bends}


# TrackFork measures the split, the gores and the merge from the two laps, marks the
# inner edges of the overlap zones soft and hangs the fork on the main lap.
static func _link(main: TrackPath, alt: TrackPath) -> void:
	TrackFork.link(main, alt)


# ---------------------------------------------------------------------------
# the program
# ---------------------------------------------------------------------------

## The turtle program of one lap: the main lap, or with `alt` the lap over the skyway.
## Everything outside the fork is the same code for both. `padded` = false leaves the
## closing pad off, for the design tool: it calls pad() itself to learn its length.
static func program(p: Dictionary, alt: bool = false, padded: bool = true) -> TrackBuilder:
	var b := _begin(p)
	_lay_to_fork(b, p)
	_lay_branch(b, p, alt)
	_lay_from_fork(b, p)
	if padded:
		pad(b)
	return b


## The program of one lap up to the merge, plus FRAGMENT_TAIL metres of straight, padded.
## For the design tool: build(false) of it, read FRAGMENT_PROBE metres past the mark
## "@fork_merge", gives the transform that branch reaches the merge with.
static func fork_fragment(p: Dictionary, alt: bool) -> TrackBuilder:
	var b := _begin(p)
	_lay_to_fork(b, p)
	_lay_branch(b, p, alt)
	b.straight(FRAGMENT_TAIL)
	pad(b)
	return b


## Turtle length of one lap's program at the merge. The two laps' differ by a whole
## number of builder steps (ramp_up_len is solved for it), so the road after the merge
## is laid in the same steps in both laps and comes out the same, to the last metre of
## its length.
static func merge_cursor(p: Dictionary, alt: bool) -> float:
	var b := _begin(p)
	_lay_to_fork(b, p)
	_lay_branch(b, p, alt)
	return b.cursor()


## Ends a program with the straight that brings its turtle length to a whole number of
## builder steps (see the header). Returns the length it added (at most a step or so).
static func pad(b: TrackBuilder) -> float:
	var length := ceilf(b.cursor() / TrackBuilder.STEP) * TrackBuilder.STEP - b.cursor()
	if length == 0.0:
		return 0.0
	if length <= 1.0e-6:
		# the builder drops a segment this short: go one step further instead
		length += TrackBuilder.STEP
	b.straight(length)
	return length


static func _begin(p: Dictionary) -> TrackBuilder:
	return TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, float(p["pre"]))), 1.0, p["hw_wide"])


# The fork, from the mark at the split to the mark at the merge: Market Street on the
# main lap, the Lantern Skyway on the alt lap.
static func _lay_branch(b: TrackBuilder, p: Dictionary, alt: bool) -> void:
	if alt:
		_lantern_skyway(b, p)
	else:
		_market_street(b, p)


# The common road from the builder's start (pre metres before the line) to the fork.
static func _lay_to_fork(b: TrackBuilder, p: Dictionary) -> void:
	var hw: float = p["hw"]

	# --- home straight before the line (belongs to the Dragon Hairpin) ------------
	b.straight(p["pre"])

	# --- 1. Neon Boulevard --------------------------------------------------------
	b.mark("start")
	b.straight(float(p["grid_len"]) - 30.0)
	b.width(hw, 30.0)
	b.straight(30.0)

	# --- 2. Dragon Gate: banked right-hander through the temple's gate -----------
	b.mark("dragon_gate")
	b.mark("@gate_in")
	_bend(b, "dragon_gate", -float(p["gate_angle"]), p["gate_radius"], p["gate_bank"])
	b.mark("@gate_out")

	# --- 3. Lantern Temple: up the steps onto the terrace, through the hall -------
	b.mark("temple")
	b.straight(p["gate_out"])
	b.mark("@steps_in")
	b.pitch(p["steps_angle"], p["steps_radius"])
	b.straight(p["steps_len"])
	b.pitch(-float(p["steps_angle"]), p["steps_radius"])
	b.mark("@hall_in")
	b.straight(p["hall_len"])
	b.mark("@hall_out")

	# --- 4. Jade Garden: S-bends down to the street, moon gate, Koi Bridge --------
	# The turtle stays level and the road creeps down its own up axis (a helix), so
	# turning on the slope leaves no roll behind.
	b.mark("jade_garden")
	b.straight(p["garden_in"])
	var g_angle: float = p["garden_angle"]
	var g_radius: float = p["garden_radius"]
	var g_bank: float = p["garden_bank"]
	var g_slope: float = p["garden_slope"]
	b.bank(-g_bank)
	b.mark("@garden_1")
	_bend_down(b, "garden_1", g_angle, g_radius, g_slope)
	b.bank(g_bank)
	b.mark("@garden_2")
	_bend_down(b, "garden_2", -2.0 * g_angle, g_radius, g_slope)
	b.bank(-g_bank)
	b.mark("@garden_3")
	_bend_down(b, "garden_3", g_angle, g_radius, g_slope)
	b.bank(0.0)
	b.mark("@garden_out")
	b.straight(p["moon_in"])
	b.mark("@moon_gate")
	# the road narrows between the gate and the bridge, still between rails
	var moon_out: float = p["moon_out"]
	b.width(p["hw_bridge"], moon_out - 2.0)
	b.straight(moon_out)
	# Koi Bridge: no rails, a gentle hump (three pitches that cancel)
	b.mark("@bridge_in")
	b.walls(false, false)
	var hump: float = p["hump_angle"]
	var hump_r: float = p["hump_radius"]
	var bridge_flat := (float(p["bridge_len"]) - 4.0 * deg_to_rad(hump) * hump_r) * 0.5
	b.straight(bridge_flat)
	b.pitch(hump, hump_r)
	b.pitch(-2.0 * hump, hump_r)
	b.pitch(hump, hump_r)
	b.straight(bridge_flat)
	b.walls(true, true)
	b.mark("@bridge_out")
	b.width(hw, 20.0)
	b.straight(p["bridge_out"])

	# --- 5. Sky Bridge: up the face of a tower, across 82 m up, down the other ----
	# A pitch of +90 stands the road on end: on the way up its surface faces west (back
	# down the street), on the way down east.
	b.mark("sky_bridge")
	b.straight(p["sky_run"])
	b.mark("@sky_in")
	b.pitch(90.0, p["sky_radius"])
	b.mark("@sky_up_in")
	b.straight(p["sky_rise"])
	b.mark("@sky_up_out")
	b.pitch(-90.0, p["sky_top_radius"])
	b.mark("@deck_in")
	b.straight(p["deck_len"])
	b.mark("@deck_out")
	b.pitch(-90.0, p["sky_top_radius"])
	b.mark("@sky_down_in")
	b.straight(p["sky_rise"])
	b.mark("@sky_down_out")
	b.pitch(90.0, p["sky_radius"])
	b.mark("@sky_out")
	b.straight(p["sky_out"])

	# --- 6. Riverside Sweep: long banked right-hander along the river -------------
	b.mark("riverside")
	b.mark("@river_in")
	_bend(b, "riverside", -180.0, p["river_radius"], p["river_bank"])
	b.mark("@river_out")
	b.straight(p["river_out"])

	# --- 7. Night Market: under the arch, to the fork -----------------------------
	b.mark("night_market")
	b.straight(p["arch_at"])
	b.mark("@market_arch")
	b.straight(float(p["market_in"]) - float(p["arch_at"]))


# The common road from the merge to the end of the program (home metres up the
# boulevard from the hairpin; the closing connector does the rest).
static func _lay_from_fork(b: TrackBuilder, p: Dictionary) -> void:
	b.straight(p["market_out"])

	# --- 8. Ferris Loop: vertical loop inside the wheel, leaving to the left ------
	b.mark("ferris_loop")
	b.straight(p["loop_in"])
	b.mark("@loop_in")
	b.loop(p["loop_radius"], -float(p["loop_shift"]))
	b.mark("@loop_out")
	b.straight(p["loop_out"])

	# --- 9. Lantern Festival: 360 degree barrel roll among the sky lanterns -------
	b.mark("lantern_festival")
	b.straight(p["cork_in"])
	b.mark("@cork_in")
	b.twist(360.0, p["cork_len"])
	b.mark("@cork_out")
	b.straight(p["cork_out"])

	# --- 10. Dragon Hairpin: Scooter Turn, Dragon Run, wide banked right hairpin --
	b.mark("dragon_hairpin")
	b.mark("@turn_in")
	_bend(b, "scooter", 90.0, p["turn_radius"], 0.0)
	b.mark("@turn_out")
	b.mark("@run_in")
	b.straight(float(p["run_len"]) - 24.0)
	b.width(p["hw_wide"], 24.0)
	b.straight(24.0)
	b.mark("@hair_in")
	_bend(b, "hairpin", -180.0, p["hair_radius"], p["hair_bank"])
	b.mark("@hair_out")
	b.straight(p["home"])


# Market Street, the left branch (main lap): S-bend out, the street narrows between the
# stalls, two chicanes with a straight for the pad between them, it widens, S-bend back.
# Flat all the way; `night_market` runs on.
static func _market_street(b: TrackBuilder, p: Dictionary) -> void:
	var a: float = p["fork_angle"]
	var r: float = p["fork_radius"]
	var ca: float = p["chic_angle"]
	var cr: float = p["chic_radius"]
	b.mark("@fork_split")
	_bend(b, "fork_out_1", a, r, 0.0)
	b.straight(p["fork_mid"])
	_bend(b, "fork_out_2", -a, r, 0.0)
	b.mark("@street_in")
	b.width(p["hw_street"], 20.0)
	b.straight(p["street_in"])
	# both chicanes swing left, away from the island between the branches
	b.mark("@chicane_in")
	_bend(b, "chicane_1", ca, cr, 0.0)
	_bend(b, "chicane_2", -2.0 * ca, cr, 0.0)
	_bend(b, "chicane_3", ca, cr, 0.0)
	b.mark("@chicane_1_out")
	b.straight(p["street_mid"])
	b.mark("@chicane_2_in")
	_bend(b, "chicane_4", ca, cr, 0.0)
	_bend(b, "chicane_5", -2.0 * ca, cr, 0.0)
	_bend(b, "chicane_6", ca, cr, 0.0)
	b.mark("@chicane_out")
	b.width(p["hw"], 20.0)
	b.straight(p["street_out"])
	b.mark("@street_out")
	_bend(b, "fork_back_1", -a, r, 0.0)
	b.straight(p["fork_mid"])
	_bend(b, "fork_back_2", a, r, 0.0)
	b.mark("@fork_merge")


# Lantern Skyway, the right branch (alt lap): the mirrored S-bend out, a ramp up to the
# roofs of the shophouses, a kicker and a gap over the cross alley, a railed landing
# that falls away, 50 m of narrow roof with no rails, a ramp down, the S-bend back.
# Every pitch is more than a smoothing window away from every turn: the road stays in
# one vertical plane between the S-bends, so it comes back exactly as it left.
static func _lantern_skyway(b: TrackBuilder, p: Dictionary) -> void:
	var a: float = p["fork_angle"]
	var r: float = p["fork_radius"]
	var ramp: float = p["ramp_angle"]
	var ramp_r: float = p["ramp_radius"]
	var kick: float = p["kick_angle"]
	var land: float = p["land_angle"]
	b.mark(ALT_MARK)
	b.mark("@fork_split")
	_bend(b, "fork_out_1", -a, r, 0.0)
	b.straight(p["fork_mid"])
	_bend(b, "fork_out_2", a, r, 0.0)
	b.straight(p["skyway_in"])
	b.mark("@ramp_up_in")
	b.pitch(ramp, ramp_r)
	b.straight(p["ramp_up_len"])
	b.pitch(-ramp, ramp_r)
	b.mark("@roof_in")
	b.straight(p["roof_in"])
	b.mark("@kicker")
	b.pitch(kick, p["kick_radius"])
	b.straight(p["kick_len"])
	# the gap: the road is missing over a small crest
	b.mark("@gap")
	b.surface(false)
	b.straight(p["gap_lead"])
	b.pitch(-(kick + land), p["crest_radius"])
	b.straight(p["gap_tail"])
	b.surface(true)
	b.mark("@landing")
	# the landing falls away, between rails; it narrows to the roof's width only where
	# a boosted kart has long since touched down
	b.straight(p["land_len"])
	b.pitch(land, p["land_radius"])
	b.width(p["hw_roof"], p["land_out"])
	b.straight(p["land_out"])
	b.mark("@open_in")
	b.walls(false, false)
	b.straight(p["open_len"])
	b.walls(true, true)
	b.mark("@open_out")
	b.width(p["hw"], 20.0)
	b.straight(p["open_out"])
	b.mark("@ramp_down_in")
	b.pitch(-ramp, ramp_r)
	b.straight(p["ramp_down_len"])
	b.pitch(ramp, ramp_r)
	b.mark("@ramp_down_out")
	b.straight(p["skyway_out"])
	_bend(b, "fork_back_1", a, r, 0.0)
	b.straight(p["skyway_back_mid"])
	_bend(b, "fork_back_2", -a, r, 0.0)
	b.mark("@fork_merge")


# A flat turn that drive_hints() lists as a corner.
static func _bend(b: TrackBuilder, name: String, angle_deg: float, radius: float, bank_deg: float) -> void:
	b.mark("#" + name)
	b.turn(angle_deg, radius, bank_deg)
	b.mark("#" + name + "/")


# The same on a slope: a helix that descends slope_deg below level (bank comes from b.bank()).
static func _bend_down(b: TrackBuilder, name: String, angle_deg: float, radius: float, slope_deg: float) -> void:
	var length := absf(deg_to_rad(angle_deg)) * radius
	b.mark("#" + name)
	b.segment(length, angle_deg, 0.0, 0.0, 0.0, -length * tan(deg_to_rad(slope_deg)))
	b.mark("#" + name + "/")


# ---------------------------------------------------------------------------
# placements
# ---------------------------------------------------------------------------

const CELL_H := 0.9                ## hover height of a Cell above the road
const POWER_H := 1.25              ## hover height of a Power Cell above the road
const GAP_POWER_H := 0.2           ## the Power Cell over the skyway gap: on the flight path at 40 m/s
const GRID_SLOTS := 8
const FORK_INDEX := 0              ## index of the skyway's fork in track().forks

## Everything that sits on the lap:
##   batteries      Array[Dictionary] {s, x, h, kind, where[, fork]}   kind 0 = Cell, 1 = Power Cell
##   boost_pads     Array[Dictionary] {s0, s1, x, half_width, where[, fork]}
##   grid_slots     Array[Dictionary] {s, x}   pole position first, all behind the line
##   sections       Array[Dictionary] {name, mark, s0, s1}   of the main lap, in lap order, covering it
##   section_names  Dictionary mark -> display name, for the marks of both laps
## A battery or pad with "fork": 0 is on the Lantern Skyway and its s is ALT-lap s;
## everything else is on the main lap. Nothing stands in the fork's overlap zones (from
## 6 m before fork_split to the gore 31 m after it, and the mirror image at the merge).
## `t` must be the track returned by track().
static func placements(t: TrackPath) -> Dictionary:
	var f: Dictionary = features()
	var af: Dictionary = alt_features()
	var a := alt_track()
	var batteries: Array[Dictionary] = []
	var pads: Array[Dictionary] = []

	# 2. Dragon Gate: three Cells on the inside (right) line of the sweeper
	for d: float in [25.0, 55.0, 85.0]:
		_cell(batteries, t, float(f["gate_in"]) + d, 5.5, "dragon_gate")

	# 4. Jade Garden: one Cell on the inside of every apex, so they alternate sides
	_cell(batteries, t, _mid(f, "garden_1", "garden_2"), -5.0, "jade_garden")
	_cell(batteries, t, _mid(f, "garden_2", "garden_3"), 5.5, "jade_garden")
	_cell(batteries, t, _mid(f, "garden_3", "garden_out"), -5.0, "jade_garden")
	# Koi Bridge (half-width 6, no rails): two Cells down the left side, and a Power Cell
	# on the very edge of the right side at the top of the hump. A kart gets the Cells
	# or the Power Cell, and the Power Cell only with a wheel over the pond.
	var bridge: float = f["bridge_in"]
	var bridge_top := _mid(f, "bridge_in", "bridge_out")
	_cell(batteries, t, bridge + 12.0, -3.5, "jade_garden")
	_power(batteries, t, bridge_top, t.half_width_at(bridge_top) - 0.9, POWER_H, "jade_garden")
	_cell(batteries, t, bridge + 58.0, -3.5, "jade_garden")

	# 5. Sky Bridge: pad on the run-up to the tower; two Cells on the deck, well clear of
	# the two crests, where nothing is seen until it is close
	var sky: float = t.marks["sky_bridge"]
	_boost_pad(pads, sky + 6.0, sky + 20.0, 0.0, 3.5, "sky_bridge")
	_cell(batteries, t, float(f["deck_in"]) + 22.0, -3.0, "sky_bridge")
	_cell(batteries, t, float(f["deck_in"]) + 48.0, 3.0, "sky_bridge")

	# 6. Riverside Sweep: two Cells on the middle line, and a Power Cell at the apex
	# against the inner rail (0.9 m from it: a kart has to rub along the rail's line)
	var river: float = f["river_in"]
	var river_apex := _mid(f, "river_in", "river_out")
	_cell(batteries, t, river + 62.0, 3.0, "riverside")
	_power(batteries, t, river_apex, t.half_width_at(river_apex) - 0.9, POWER_H, "riverside")
	_cell(batteries, t, river + 190.0, 3.0, "riverside")

	# 7. Market Street (main lap): Cells on alternating sides through the two chicanes,
	# the pad on the straight between them, and a Power Cell tight against the stalls
	# at the apex of the second chicane
	_cell(batteries, t, float(f["chicane_in"]) - 6.0, -3.5, "night_market")
	_cell(batteries, t, _mid(f, "chicane_in", "chicane_1_out"), 3.8, "night_market")
	var street_mid: float = f["chicane_1_out"]
	_boost_pad(pads, street_mid + 16.0, street_mid + 30.0, 0.0, 3.0, "night_market")
	_cell(batteries, t, float(f["chicane_2_in"]) - 8.0, -3.5, "night_market")
	var stall_apex := _mid(f, "chicane_2_in", "chicane_out")
	_power(batteries, t, stall_apex, t.half_width_at(stall_apex) - 0.9, POWER_H, "night_market")
	_cell(batteries, t, float(f["chicane_out"]) + 14.0, -3.0, "night_market")

	# 7b. Lantern Skyway (alt lap, alt-lap s): pad up the ramp, the Power Cell in mid-air
	# over the middle of the gap, two Cells along the edges of the open roof
	var ramp: float = af["ramp_up_in"]
	_boost_pad(pads, ramp + 2.0, ramp + 16.0, 0.0, 3.5, ALT_MARK, FORK_INDEX)
	_power(batteries, a, _mid(af, "gap", "landing"), 0.0, GAP_POWER_H, ALT_MARK, FORK_INDEX)
	_cell(batteries, a, float(af["open_in"]) + 14.0, -3.6, ALT_MARK, FORK_INDEX)
	_cell(batteries, a, float(af["open_in"]) + 36.0, 3.6, ALT_MARK, FORK_INDEX)

	# 8. Ferris Loop: pad on the run-up, Power Cell hanging at the very top of the loop
	var loop_s: float = t.marks["ferris_loop"]
	_boost_pad(pads, loop_s + 10.0, loop_s + 24.0, 0.0, 3.5, "ferris_loop")
	_power(batteries, t, _mid(f, "loop_in", "loop_out"), 0.0, POWER_H, "ferris_loop")

	# 9. Lantern Festival: two Cells on opposite sides of the rolling road
	var cork: float = f["cork_in"]
	_cell(batteries, t, cork + 33.0, -4.5, "lantern_festival")
	_cell(batteries, t, cork + 67.0, 4.5, "lantern_festival")

	# 10. Dragon Hairpin: two pads down the Dragon Run, staggered left and right, and a
	# Power Cell deep on the inside of the hairpin apex, 1.7 m from the inner rail: only
	# a tight, committed drift line reaches it
	var run: float = f["run_in"]
	_boost_pad(pads, run + 14.0, run + 28.0, -2.5, 3.0, "dragon_hairpin")
	_boost_pad(pads, run + 62.0, run + 76.0, 2.5, 3.0, "dragon_hairpin")
	var apex := _mid(f, "hair_in", "hair_out")
	_power(batteries, t, apex, t.half_width_at(apex) - 1.7, POWER_H, "dragon_hairpin")

	# grid: two staggered columns behind the line, pole on the left (outside of turn 1)
	var slots: Array[Dictionary] = []
	for i in GRID_SLOTS:
		slots.append({"s": t.length - 8.0 - 7.0 * i, "x": -3.5 if i % 2 == 0 else 3.5})

	return {"batteries": batteries, "boost_pads": pads, "grid_slots": slots,
			"sections": sections(t), "section_names": section_names()}


## Display name of every section mark of both laps.
static func section_names() -> Dictionary:
	var out: Dictionary = {}
	for sec: Array in SECTIONS:
		out[sec[0]] = sec[1]
	out[ALT_MARK] = ALT_NAME
	return out


## Sections of a lap in lap order: {name (display), mark, s0, s1}. The last one ends at
## the lap length, so together they cover [0, length). On the alt lap the Lantern
## Skyway is a section of its own, from the split to the Ferris Loop.
static func sections(t: TrackPath) -> Array[Dictionary]:
	var names := section_names()
	var marks := t.sorted_marks()
	var out: Array[Dictionary] = []
	for i in marks.size():
		var mark: String = marks[i]["name"]
		var s0: float = t.marks[mark]
		var s1: float = t.length
		if i + 1 < marks.size():
			s1 = t.marks[marks[i + 1]["name"]]
		out.append({"name": names.get(mark, mark), "mark": mark, "s0": s0, "s1": s1})
	return out


## What a driver needs to know about a lap, for AI lines. `t` is track() or alt_track().
##   no_rail  [{s0, s1, half_width}]                 no rails: sliding off an edge means a fall
##                                                   (the Koi Bridge; on the alt lap also the open roof)
##   gaps     [{s0, s1, min_speed, land_s, pad_land_s}]  slowest speed that clears the gap, and
##                                                   where a kart lands at 40 and at 52 m/s (alt lap only)
##   corners  [{name, s0, s1, dir, radius, section}] dir is the steer sign: -1 left, +1 right
##   blind    [{s0, s1}]                             the two crests of the Sky Bridge: the road
##                                                   drops away over the edge of the deck
##   inverted []                                     nothing runs upside down for long: the Ferris
##                                                   Loop and the barrel roll only pass through it
static func drive_hints(t: TrackPath) -> Dictionary:
	var on_alt := t == alt_track()
	var f: Dictionary = alt_features() if on_alt else features()
	var bends: Array = lap()["alt_bends" if on_alt else "bends"]
	# open on both sides. A wall byte of 2 is a fork's soft edge (the other branch's road
	# lies beyond it): not a rail, but not open either.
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
		while v_min > 10.0 and CoilspireLayout.simulate_jump(t, s0, v_min - 1.0)["landed"]:
			v_min -= 1.0
		gaps.append({"s0": s0, "s1": g["s1"], "min_speed": v_min,
				"land_s": CoilspireLayout.simulate_jump(t, s0, 40.0)["s"],
				"pad_land_s": CoilspireLayout.simulate_jump(t, s0, 52.0)["s"]})
	var corners: Array[Dictionary] = []
	for bd: Dictionary in bends:
		var s0: float = bd["s0"]
		var s1: float = bd["s1"]
		# mean yaw curvature over the middle half: + bends left
		var sum := 0.0
		var n := 0
		var s := lerpf(s0, s1, 0.25)
		while s <= lerpf(s0, s1, 0.75):
			sum += t.curv_yaw_at(s)
			n += 1
			s += 1.0
		var k := sum / maxi(n, 1)
		corners.append({"name": bd["name"], "s0": s0, "s1": s1, "dir": -1 if k > 0.0 else 1,
				"radius": 1.0 / maxf(absf(k), 1.0e-6), "section": t.section_of((s0 + s1) * 0.5)})
	return {
		"no_rail": no_rail,
		"gaps": gaps,
		"corners": corners,
		"blind": [{"s0": float(f["sky_up_out"]), "s1": float(f["deck_in"])},
				{"s0": float(f["deck_out"]), "s1": float(f["sky_down_in"])}],
		"inverted": [],
	}


static func _mid(f: Dictionary, a: String, b: String) -> float:
	return (float(f[a]) + float(f[b])) * 0.5


# `fork` >= 0: the battery is on that fork's alt lap (and `t`, `s` are that lap's).
static func _cell(list: Array[Dictionary], t: TrackPath, s: float, x: float, where: String, fork: int = -1) -> void:
	_battery(list, t, s, x, CELL_H, KIND_CELL, where, fork)


static func _power(list: Array[Dictionary], t: TrackPath, s: float, x: float, h: float, where: String, fork: int = -1) -> void:
	_battery(list, t, s, x, h, KIND_POWER, where, fork)


static func _battery(list: Array[Dictionary], t: TrackPath, s: float, x: float, h: float, kind: int, where: String, fork: int) -> void:
	var item := {"s": t.wrap_s(s), "x": x, "h": h, "kind": kind, "where": where}
	if fork >= 0:
		item["fork"] = fork
	list.append(item)


static func _boost_pad(list: Array[Dictionary], s0: float, s1: float, x: float, half_width: float, where: String, fork: int = -1) -> void:
	var item := {"s0": s0, "s1": s1, "x": x, "half_width": half_width, "where": where}
	if fork >= 0:
		item["fork"] = fork
	list.append(item)
