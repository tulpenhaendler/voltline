class_name DemoFork
extends RefCounted
## Small closed test circuit with one fork (DESIGN.md section 12): a flat stadium,
## half-width 8 m, rails on every outer side, whose back straight splits in two.
##
##   main branch   bends LEFT and back, flat
##   alt branch    bends RIGHT and back, climbs CLIMB metres on the way, has a GAP_LENGTH
##                 gap over a small crest at the top (cleared at top speed, not at half
##                 of it) and comes down again. A few metres longer than the main branch.
##
## build() is the main lap, already linked: build().forks[0] is the fork and its `alt`
## the lap through the other branch. Both are cached.
##
## Marks, in lap order (the same on both laps except for the branch):
##   start      the line, s = 0, on the front straight
##   turn_1     180 degrees left
##   back       the back straight up to the fork
##   fork       the main branch (main lap only)
##   fork_alt   the alt branch (alt lap only)
##   rejoin     the rest of the back straight, from 20 m after the last bend of the fork
##   turn_2     180 degrees left
##   home       the straight back to the line

const HALF_WIDTH := 8.0
const TURN_RADIUS := 45.0
const GRID := 40.0                 ## straight before the line
const FRONT := 110.0               ## straight after it
const BACK_IN := 50.0              ## back straight before the fork
const BACK_OUT := 50.0             ## ...and after it
const REJOIN_AFTER := 20.0         ## the "rejoin" mark is this far after the fork's last bend
const CONNECTOR := 30.0            ## the program ends this far behind its own start

## Each branch leaves and returns with an S-bend: [degrees, radius, straight between its two arcs].
const MAIN_S: Array[float] = [22.0, 50.0, 8.0]
const ALT_S: Array[float] = [30.0, 40.0, 6.0]
const MAIN_STRAIGHT := 84.0        ## the main branch between its two S-bends

## The alt branch between its S-bends, all of it straight in plan. It rises and falls by
## creeping along the turtle's up axis (TrackBuilder shift_up), never by pitching the
## turtle, so its heights add up to exactly nothing and it comes back to the trunk
## exactly level, whatever the smoothing mixes.
const CLIMB := 6.0                 ## metres up...
const CLIMB_LENGTH := 22.0         ## ...over this length (and down again at the end)
const TOP_IN := 8.0                ## level road before the crest
const CREST := 1.5                 ## the road rises this much more to the lip of the gap...
const CREST_LENGTH := 5.0          ## ...over this length, and falls the same way after the far edge
const GAP_LENGTH := 11.0           ## no road: the top of the crest, where the road falls away under a kart's flight
const STRIP_LEAD := 12.0           ## straight on either end of a branch built on its own

static var _main: TrackPath = null


## The main lap, with the fork linked (forks[0]).
static func build() -> TrackPath:
	if _main == null:
		_main = _make()
	return _main


## The lap through the other branch.
static func alt() -> TrackPath:
	return fork().alt


static func fork() -> TrackFork:
	return build().forks[0]


## Level road after the crest of the alt branch: the one free length, solved so that
## both branches reach the merge at the same place.
static func solve_top_out() -> float:
	var want := _branch_advance(false, 0.0)
	var top := 10.0
	# the alt branch advances along the trunk by exactly what this straight is long, so
	# one step lands on it; the second takes off what rounding left
	for _it in 2:
		top += want - _branch_advance(true, top)
	return top


static func _make() -> TrackPath:
	var top := solve_top_out()
	# what the fork adds to the back straight, so that the lap ends CONNECTOR metres
	# behind its start, pointing at it: the closing connector is then a plain straight
	var home := BACK_IN + _branch_advance(false, 0.0) + BACK_OUT - (GRID + FRONT) - CONNECTOR
	var main := _program(false, top, home).build(true)
	var alt_lap := _program(true, top, home).build(true)
	if TrackFork.link(main, alt_lap) == null:
		push_error("DemoFork: the two laps do not make a fork")
	return main


static func _program(alt_branch: bool, top: float, home: float) -> TrackBuilder:
	var b := TrackBuilder.new(Transform3D.IDENTITY, 1.0, HALF_WIDTH)
	b.straight(GRID)
	b.mark("start")
	b.straight(FRONT)
	b.mark("turn_1")
	b.turn(180.0, TURN_RADIUS)
	b.mark("back")
	b.straight(BACK_IN)
	b.mark("fork_alt" if alt_branch else "fork")
	_branch(b, alt_branch, top)
	b.straight(REJOIN_AFTER)
	b.mark("rejoin")
	b.straight(BACK_OUT - REJOIN_AFTER)
	b.mark("turn_2")
	b.turn(180.0, TURN_RADIUS)
	b.mark("home")
	b.straight(home)
	_pad(b)
	return b


# One branch, from the trunk's axis back to the trunk's axis.
static func _branch(b: TrackBuilder, alt_branch: bool, top: float) -> void:
	if not alt_branch:
		_s_bend(b, MAIN_S, 1.0)
		b.straight(MAIN_STRAIGHT)
		_s_bend(b, MAIN_S, -1.0)
		return
	_s_bend(b, ALT_S, -1.0)
	b.segment(CLIMB_LENGTH, 0.0, 0.0, 0.0, 0.0, CLIMB)
	b.straight(TOP_IN)
	b.segment(CREST_LENGTH, 0.0, 0.0, 0.0, 0.0, CREST)
	b.surface(false)
	b.straight(GAP_LENGTH)
	b.surface(true)
	b.segment(CREST_LENGTH, 0.0, 0.0, 0.0, 0.0, -CREST)
	b.straight(top)
	b.segment(CLIMB_LENGTH, 0.0, 0.0, 0.0, 0.0, -CLIMB)
	_s_bend(b, ALT_S, 1.0)


# Away from the axis and parallel to it again. dir +1 = to the left first.
static func _s_bend(b: TrackBuilder, shape: Array[float], dir: float) -> void:
	b.turn(shape[0] * dir, shape[1])
	b.straight(shape[2])
	b.turn(-shape[0] * dir, shape[1])


# Makes the program a whole number of builder steps long, as its last call. The builder
# integrates in steps of total / n: only then is that exactly TrackBuilder.STEP, and the
# road the two laps share laid the same to the last bit in both (DESIGN.md section 12).
static func _pad(b: TrackBuilder) -> void:
	var pad := ceilf(b.cursor() / TrackBuilder.STEP) * TrackBuilder.STEP - b.cursor()
	if pad > 1.0e-6:
		b.straight(pad)


# How far along the trunk's axis a branch takes the road: built on its own as an open
# strip from the origin (heading -Z), with a straight before and after it.
static func _branch_advance(alt_branch: bool, top: float) -> float:
	var b := TrackBuilder.new(Transform3D.IDENTITY, 1.0, HALF_WIDTH)
	b.straight(STRIP_LEAD)
	_branch(b, alt_branch, top)
	var tail := b.cursor()
	b.straight(STRIP_LEAD)
	_pad(b)
	tail = b.cursor() - tail
	var strip := b.build(false)
	return -strip.pos[strip.count - 1].z - STRIP_LEAD - tail
