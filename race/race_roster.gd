class_name RaceRoster
extends RefCounted
## Who races: the player's kart and the five computer karts (DESIGN.md section 3), with
## the numbers that set each one's pace on Coilspire Circuit.
##
##   skill   AIDriver skill 0..1: line, corner speed, how long it holds a drift, how
##           far it goes for batteries.
##   pace    share of the standard top speed (40 m/s) this kart has.
##   appetite  share of the batteries it goes for (and takes) each lap. Batteries are
##           shared and take 6 s to come back; this is what leaves some for the karts
##           behind, and it sets how often a computer kart gets to fire Overdrive.
##   rest    seconds it leaves every battery alone after an Overdrive of its own.
##   knobs   optional AIDriver properties set after construction ({name: value}).
##           On a level with a fork "alt_share" (0..1) is how often the kart takes the
##           alt branch; left out, it comes from the skill (0.3 to 0.7).
##
## The player's entry describes the autopilot that drives VOLT on the title screen,
## after the finish, and in automated runs; a human at the keys has the standard kart.
## The spread is tuned (race/tools/calibrate.gd) so that a driver who drifts every bend
## and spends Overdrive well beats OHM, and one who does neither lands mid-pack.

const PLAYER: Dictionary = {"name": "VOLT", "color": "#7df9ff", "skill": 0.9, "pace": 1.0, "appetite": 1.0,
		"knobs": {"battery_reach": 4.0, "line_width": 0.7}}

## Fastest first: that is also the grid order (the player starts last).
const RIVALS: Array[Dictionary] = [
	{"name": "OHM", "color": "#ff4d6d", "skill": 0.90, "pace": 1.0, "appetite": 0.50, "rest": 20.0,
			"knobs": {"battery_reach": 4.0, "line_width": 0.7}},
	{"name": "FARAD", "color": "#ffd23f", "skill": 0.78, "pace": 0.99, "appetite": 0.44, "rest": 26.0,
			"knobs": {"battery_reach": 4.0, "line_width": 0.68}},
	{"name": "JOULE", "color": "#7dff5a", "skill": 0.64, "pace": 0.975, "appetite": 0.38, "rest": 32.0,
			"knobs": {"battery_reach": 4.0}},
	{"name": "HERTZ", "color": "#ff8c2b", "skill": 0.50, "pace": 0.955, "appetite": 0.32, "rest": 40.0,
			"knobs": {"battery_reach": 4.0}},
	{"name": "GAUSS", "color": "#c77dff", "skill": 0.36, "pace": 0.93, "appetite": 0.28, "rest": 50.0,
			"knobs": {"battery_reach": 4.0}},
]

const BASE_TOP_SPEED := 40.0


## All six, in grid order: the rivals fastest first, then the player.
static func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r in RIVALS:
		var e := r.duplicate(true)
		e["is_player"] = false
		out.append(e)
	var p := PLAYER.duplicate(true)
	p["is_player"] = true
	out.append(p)
	return out
