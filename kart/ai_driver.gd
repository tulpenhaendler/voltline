class_name AIDriver
extends RefCounted
## Computer driver. update(dt) writes the kart's in_* fields; it never touches the
## kart's state (except a respawn request after being stuck for seconds).
##
## At construction the track is analysed once: a racing line (inside of each bend,
## a little to the outside before it, centred where there is no rail or a jump), the
## curvature of that line, where the gaps are, and which bends are worth a drift.
## Every update then steers toward the line with feed-forward on its curvature, picks
## a speed that the kart can still turn at, drifts through the bends that are worth it,
## fires Overdrive on open road, detours for batteries (set_pickups) and pulls out to
## pass slower karts (set_rivals).
##
## Drifting (Kart._drive, DESIGN.md section 6): the path only turns in once the hop is
## over and the slide angle is set, so the button goes down that much before the bend,
## with the stick over to pick the side. In the drift the path turns exactly as fast as
## the nose, so the stick is simply set to the turn rate the line asks for. The button
## comes up at the end of the bend, or early enough before the road bends the other way
## (the path keeps coming round to the nose while the slide unwinds).
##
## Deterministic: same track, skill, seed and inputs give the same outputs. reset(seed)
## puts a driver back exactly as new, so a race keeps its drivers from start to start
## and only the first one pays for the track analysis.
##
## Forks (DESIGN.md section 12). Where the road splits the level has two laps, and the
## driver steers along one of them, its `route`: `track` (the main lap) or a fork's alt
## lap. Every lap is analysed once, and the analyses are kept: changing route swaps one
## for the other. CHOOSE_AHEAD metres before a split the driver picks a branch (a hash
## of its seed, the kart's lap and the fork against `alt_share`, so a race replays
## exactly and the stream of random numbers is the one it always was). Each lap's line
## keeps to its own side of the trunk before the split and to its own road where the
## two overlap, so the kart is carried onto the branch by where it drives (which is how
## a kart changes lap). While the route is not the lap the kart is on (the alt route
## before the split, a kart that was pushed across) the driver reads its place on the
## route by projecting the kart onto it. From the gore on it goes with the lap the kart
## is really on, and before that it gives the other branch up as soon as it could no
## longer get across. After the merge it keeps to its route until the two laps' lines
## are one again (FORK_TAIL), and then it is on the main lap as before. On a track
## without forks none of this runs: route is track.

var kart: Kart
var track: TrackPath                 ## the main lap (the level's lap)
var route: TrackPath                 ## the lap it steers along: track, or around a fork that fork's alt lap
var skill: float                     ## 0 = Sunday driver, 1 = ace
var rng_seed: int

# --- knobs (set from skill in _init; free to override afterwards) ---------------------
var throttle_cap: float              ## share of top speed aimed for on open road
var corner_margin: float             ## share of the kart's yaw rate the speed plan counts on
var line_width: float                ## share of the usable half-width the racing line uses
var edge_safety: float               ## metres kept clear of an edge that has no rail
var open_caution: float              ## bends with a rail missing are planned as if this much tighter
var wobble: float                    ## metres of slow weaving around the line
var lane_bias: float                 ## metres, constant sideways preference
var drift_min_angle: float           ## radians of bend left before a drift is worth starting (1.9 to 1.7, some 100 degrees: in less than that a drift does not reach SPARK before the button has to come up)
var drift_max_stage: int             ## cashes the drift in once this stage is reached
var battery_reach: float             ## metres off the line it will go for a battery
var alt_share: float                 ## 0..1: how often it takes the alt branch at a fork (0 never, 1 always; from skill 0.3 to 0.7)
var use_overdrive: bool = true
var plan_brake: float                ## m/s^2 the speed plan assumes it can shed (18)
var plan_road_share: float           ## the plan never assumes a bend wider than the road's own radius / this (0.8)
var look_time: float                 ## seconds ahead of the steering target (0.5)
var steer_gain: float                ## 1/s on the course error (3.2)
var drift_steer_gain: float          ## 1/s on the course error while drifting (2.4)
var drift_anticipation: float        ## seconds ahead the bend's curvature is fed forward while drifting (0.15)
var drift_margin: float              ## share of the tightest drift the speed plan counts on
var drift_lead: float                ## seconds the drift button goes down before the kart's own entry time (hop + slide ramp) would have the path turn in at the bend (0.05)
var drift_curv: float                ## line curvature (1/m) above which a bend counts as drift-worthy (1/80; analyse() reads it)
var drift_need: float                ## a drift starts when the bend asks for this many times the slowest turn a fresh drift makes (1.72: a bend asking for 0.55 rad/s; the slowest turn is the steady one with the stick fully out)
var drift_exit: float                ## radians of bend left at which the drift is let go (0.06)
var drift_unwind_share: float        ## share of the slide's unwind time the button comes up before the road bends the other way (0.8)
var drift_greed: float               ## share of a stage: this close to the next one, it hangs on while the road still bends
var drift_rest: float                ## seconds between the end of one drift and the button going down for the next (a lesser driver does not chain them)

# --- outputs for debugging / tests -----------------------------------------------------
var target_x: float = 0.0
var target_speed: float = 0.0
var drifts_started: int = 0
var analyses: int = 0                ## how many laps have been analysed (about 8 ms each; a track with forks has one lap more per fork)

const CHOOSE_AHEAD := 250.0          ## metres before a split at which the branch is chosen
const FORK_KEEP := 1.8               ## metres the line keeps on its own side of the line between the two roads of a fork (and of the trunk's centre at the split and the merge)
const FORK_APPROACH := 90.0          ## metres before a split over which the line moves over to its side of the trunk
const FORK_EXIT := 40.0              ## metres after a merge over which the line gets the whole road back
const FORK_TAIL := 60.0              ## metres after a merge for which a driver that came along the alt branch stays on that lap's line (by then the two laps' lines are the same)
const FORK_COMMIT := 0.4             ## seconds before a gore from which the driver goes with the lap the kart is on
const FORK_REACT := 0.25             ## seconds a change of mind takes to show in the kart's path
const FORK_CROSS_RATE := 0.5         ## rad/s the driver counts on for getting across to its branch (a kart turns faster: this leaves room for the branch bending away and for straightening up)
const RIVAL_NEAR := 60.0             ## metres within which a kart on another lap is looked at (placed on the route by projection)
const RIVAL_HEIGHT := 3.0            ## ...unless it is this far above or below the route's road (another level of the track)

const _LINE_RADIUS := 42.0           # bend radius at which the line is fully on the inside
const _GAP_CLEAR := 70.0             # no braking / drifting / weaving this close before a jump
const BEND_OVER := 0.2               ## rad/s: the line turns slower than this where a bend is over (and a new drift may be taken)
const _HORIZON := 96.0               # metres the speed plan looks ahead

var _n: int = 0
var _ds: float = 1.0
var _line: PackedFloat32Array        # racing line x per sample
var _avail: PackedFloat32Array       # usable half-width per sample (looks ahead)
var _kpath: PackedFloat32Array       # curvature of the line, + = bends left
var _kplan: PackedFloat32Array       # unsigned curvature the speed plan assumes
var _gap_ahead: PackedFloat32Array   # metres to the next gap (0 inside one)
var _turn_rem: PackedFloat32Array    # radians of drift-worthy bend left from here
var _turn_ok: PackedByteArray        # 1 = that bend has rails all the way and no jump
var _open: PackedByteArray           # 1 = a rail is missing here
var _x_lo: PackedFloat32Array        # forks: the line's side of the road per sample, as the range of x it may use
var _x_hi: PackedFloat32Array        # (both empty on a track without forks)

var _rng := RandomNumberGenerator.new()
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _pickups: Array = []
var _rivals: Array = []
var _steer: float = 0.0
var _od_pulse: bool = false
var _od_wait: float = 0.0
var _stuck: float = 0.0
var _reverse: float = 0.0
var _was_locked: bool = false
var _drift_hold: float = 0.0
var _hop_side: float = 0.0           # the side the stick is held to during the hop it started
var _since_drift: float = 99.0       # seconds since its last drift ended
var _bend_spent: bool = false        # it has drifted in the bend it is in: one drift per bend (a drift begun part-way round goes straight on for the hop and starts gently, which carries the kart wide)
var _analysed_for: Array = []        # what the analysis was made from (see prepare())
# speed plan per track sample, filled as the kart gets there: [not drifting, drifting]
# (64-bit, so a cached plan is bit for bit the one that would be worked out)
var _plan: Array[PackedFloat64Array] = [PackedFloat64Array(), PackedFloat64Array()]
var _plan_for: Array = []            # the knobs those plans were made with
var _plan_lo: float = 0.0            # part of a sample in which a cached plan is exact
var _plan_hi: float = 1.0
# forks
var _forked: bool = false            # track has forks
var _laps: Array[LapPlan] = []       # the analysis of every lap: [0] the main lap, [1 + i] the alt lap of fork i (empty without forks)
var _route_fork: TrackFork = null    # the fork whose alt lap the route is; null: the main lap
var _at_fork: TrackFork = null       # the fork the kart is at: from CHOOSE_AHEAD before its split to FORK_TAIL after its merge
var _settled: bool = false           # at that fork the branch is no longer a choice: the route is the lap the kart is on
var _alt_pickups: Array = []         # per fork: the batteries along its alt lap (set_route_pickups)


## The analysis of one lap and its speed plans, as a bundle: what the driver swaps when
## its route changes. The arrays are the ones the driver works with while that lap is
## its route (packed arrays are shared, not copied).
class LapPlan extends RefCounted:
	var n: int = 0
	var ds: float = 1.0
	var line: PackedFloat32Array
	var avail: PackedFloat32Array
	var kpath: PackedFloat32Array
	var kplan: PackedFloat32Array
	var gap_ahead: PackedFloat32Array
	var turn_rem: PackedFloat32Array
	var turn_ok: PackedByteArray
	var open: PackedByteArray
	var x_lo: PackedFloat32Array
	var x_hi: PackedFloat32Array
	var plan: Array[PackedFloat64Array] = []
	var plan_for: Array = []
	var plan_lo: float = 0.0
	var plan_hi: float = 1.0


## track may be null: set it later and call prepare() (or analyse()) before update().
func _init(p_kart: Kart, p_track: TrackPath, p_skill: float = 0.7, p_seed: int = 1) -> void:
	kart = p_kart
	track = p_track
	route = p_track
	skill = clampf(p_skill, 0.0, 1.0)
	reset(p_seed)
	if track != null:
		analyse()


## Back to a newly made driver with this seed: every knob at its value for the skill,
## the random numbers from their start, nothing remembered from the last race, the
## route the main lap. The track analysis is kept; call prepare() after setting knobs.
func reset(p_seed: int) -> void:
	rng_seed = p_seed
	_rng.seed = p_seed
	_phase_a = _rng.randf() * TAU
	_phase_b = _rng.randf() * TAU
	throttle_cap = lerpf(0.90, 1.0, skill)
	corner_margin = lerpf(0.74, 0.92, skill)
	drift_margin = lerpf(0.62, 0.82, skill)
	line_width = lerpf(0.45, 0.85, skill)
	edge_safety = lerpf(2.6, 1.3, skill)
	open_caution = lerpf(1.8, 1.3, skill)
	wobble = lerpf(1.1, 0.15, skill)
	lane_bias = _rng.randf_range(-1.0, 1.0) * lerpf(1.2, 0.5, skill)
	drift_min_angle = lerpf(1.9, 1.7, skill)
	drift_max_stage = 0 if skill < 0.15 else clampi(1 + int(skill * 2.6), 1, 3)
	battery_reach = lerpf(2.0, 6.0, skill)
	alt_share = lerpf(0.3, 0.7, skill)
	drift_greed = lerpf(0.0, 0.7, skill)
	drift_rest = lerpf(1.6, 0.0, skill)
	use_overdrive = true
	plan_brake = 18.0
	plan_road_share = 0.8
	look_time = 0.5
	steer_gain = 3.2
	drift_steer_gain = 2.4
	drift_anticipation = 0.15
	drift_lead = 0.05
	drift_curv = 1.0 / 80.0
	drift_need = 1.72
	drift_exit = 0.06
	drift_unwind_share = 0.8
	target_x = 0.0
	target_speed = 0.0
	drifts_started = 0
	_pickups = []
	_rivals = []
	_steer = 0.0
	_od_pulse = false
	_od_wait = 0.0
	_stuck = 0.0
	_reverse = 0.0
	_was_locked = false
	_drift_hold = 0.0
	_hop_side = 0.0
	_since_drift = 99.0
	_bend_spent = false
	_alt_pickups = []
	_at_fork = null
	_settled = false
	if _forked and not _laps.is_empty():
		_use_route(null)
	else:
		route = track


## Analyses the track unless that has been done for exactly this track, kart radius and
## set of knobs (the ones analyse() reads). On a track with forks that is every lap.
func prepare() -> void:
	if track != null and _analysed_for != _analysis_inputs():
		analyse()


func _analysis_inputs() -> Array:
	return [track, kart.tuning.radius if kart != null else 1.1, edge_safety, line_width, drift_curv, plan_road_share]


## Batteries the AI may steer for: Array of Dictionary {s, x} (extra keys are ignored;
## an entry with "available": false is skipped). The list is kept by reference, so the
## race can flip "available" in place. On a track with forks this is the main lap's
## list.
func set_pickups(list: Array) -> void:
	_pickups = list


## The same for the alt lap of fork `fork_index` (s and x on that lap): what the driver
## steers for while that lap is its route. It should hold the batteries of the alt
## branch and those of the road the two laps share (at their alt-lap s), and none of
## the main branch.
func set_route_pickups(fork_index: int, list: Array) -> void:
	if fork_index < 0:
		return
	while _alt_pickups.size() <= fork_index:
		_alt_pickups.append([])
	_alt_pickups[fork_index] = list


## Optional: other karts to avoid running into from behind (anything with s, x, speed;
## on a track with forks also track and pos, as a Kart has: s and x are on that lap).
func set_rivals(karts: Array) -> void:
	_rivals = karts


# ---------------------------------------------------------------------------
# track analysis (once)
# ---------------------------------------------------------------------------

## Re-reads the track and the knobs. Call again after changing line_width, edge_safety
## or the kart's tuning. A track with forks has a lap more per fork: all are analysed
## here, once, and the route is the main lap afterwards.
func analyse() -> void:
	_analysed_for = _analysis_inputs()
	_forked = not track.forks.is_empty()
	_laps.clear()
	_route_fork = null
	_at_fork = null
	_settled = false
	route = track
	_x_lo = PackedFloat32Array()
	_x_hi = PackedFloat32Array()
	_analyse_lap(track, null)
	if not _forked:
		return
	_laps.append(_stash(LapPlan.new()))
	for f: TrackFork in track.forks:
		_plan = [PackedFloat64Array(), PackedFloat64Array()]
		_analyse_lap(f.alt, f)
		_laps.append(_stash(LapPlan.new()))
	_load(_laps[0])


# Analyses one lap into the working arrays. `fork` is the fork whose alt lap this is
# (null: the main lap).
func _analyse_lap(lap: TrackPath, fork: TrackFork) -> void:
	analyses += 1
	_plan_for = []
	_n = lap.count
	_ds = lap.ds
	var n := _n
	var radius := kart.tuning.radius if kart != null else 1.1

	# curvature prefix sums for window averages
	var kcum := PackedFloat64Array()
	kcum.resize(n + 1)
	kcum[0] = 0.0
	for i in n:
		kcum[i + 1] = kcum[i] + lap.curv_yaw[i]

	# gaps and missing rails
	_open = PackedByteArray()
	_open.resize(n)
	_gap_ahead = PackedFloat32Array()
	_gap_ahead.resize(n)
	var raw_avail := PackedFloat32Array()
	raw_avail.resize(n)
	for i in n:
		var is_road := lap.surface[i] != 0
		var open := is_road and (lap.wall_l[i] == 0 or lap.wall_r[i] == 0)
		_open[i] = 1 if open else 0
		var margin := edge_safety if open else 0.6
		raw_avail[i] = maxf(lap.half_width[i] - radius - margin, 0.0)
	var dist := 1.0e6
	for pass_i in 2:
		for k in n:
			var i := n - 1 - k
			if lap.surface[i] == 0:
				dist = 0.0
			else:
				dist += _ds
			if pass_i == 1 or dist < 1.0e5:
				_gap_ahead[i] = minf(dist, 1.0e6)
	# usable width: the minimum over the next 45 m, so the kart is already tucked in
	# when a narrow or open stretch begins
	_avail = PackedFloat32Array()
	_avail.resize(n)
	var win := maxi(int(45.0 / _ds), 1)
	for i in n:
		var m := raw_avail[i]
		for d in range(3, win + 1, 3):
			m = minf(m, raw_avail[(i + d) % n])
		_avail[i] = m

	# forks: the side of the road this lap's line keeps to, into and out of each fork
	var sided := false
	var lo_raw := PackedFloat32Array()
	var hi_raw := PackedFloat32Array()
	if _forked:
		var spans := _fork_sides(lap, fork)
		sided = true
		# the line is smoothed over 18 m either side below: held to the narrowest range
		# within that reach before the smoothing, it is inside the range after it
		var reach := int(18.0 / _ds) + 1
		lo_raw = _x_lo.duplicate()
		hi_raw = _x_hi.duplicate()
		for span: Vector2i in spans:
			for q in range(span.x - reach, span.y + reach + 1):
				var i := posmod(q, n)
				var lo := _x_lo[i]
				var hi := _x_hi[i]
				for d in range(-reach, reach + 1):
					var j := posmod(q + d, n)
					lo = maxf(lo, _x_lo[j])
					hi = minf(hi, _x_hi[j])
				lo_raw[i] = lo
				hi_raw[i] = maxf(hi, lo)

	# racing line
	var raw_line := PackedFloat32Array()
	raw_line.resize(n)
	for i in n:
		# inside while in a bend; on the way to one, out wide on the other side, so the
		# turn-in comes late and the kart has room to rotate into it
		var k_near := _window(kcum, i - int(8.0 / _ds), i + int(8.0 / _ds))
		var k_far := _window(kcum, i + int(14.0 / _ds), i + int(50.0 / _ds))
		var inside := clampf(k_near * _LINE_RADIUS, -1.0, 1.0)
		var outside := clampf(k_far * _LINE_RADIUS, -1.0, 1.0) * (1.0 - absf(inside))
		var amount := -inside + 0.6 * outside
		# straight and centred into and out of a jump
		var g := _gap_ahead[i]
		var calm := smoothstep(20.0, _GAP_CLEAR, g)
		var behind := _gap_ahead[(i - int(20.0 / _ds) + n * 4) % n]
		if behind < 20.0:
			calm = 0.0
		raw_line[i] = _avail[i] * line_width * amount * calm
		if sided:
			raw_line[i] = clampf(raw_line[i], lo_raw[i], hi_raw[i])
	_line = _smooth(_smooth(raw_line, int(9.0 / _ds)), int(9.0 / _ds))
	for i in n:
		_line[i] = clampf(_line[i], -_avail[i], _avail[i])
	if sided:
		for i in n:
			_line[i] = clampf(_line[i], _x_lo[i], maxf(_x_hi[i], _x_lo[i]))

	# curvature of the line itself: k / (1 + k x) - x''
	_kpath = PackedFloat32Array()
	_kpath.resize(n)
	_kplan = PackedFloat32Array()
	_kplan.resize(n)
	var k_s := PackedFloat32Array()
	k_s.resize(n)
	for i in n:
		k_s[i] = _window(kcum, i - 2, i + 3)
	for i in n:
		var x0 := _line[(i - 2 + n) % n]
		var x1 := _line[i]
		var x2 := _line[(i + 2) % n]
		var xpp := (x0 - 2.0 * x1 + x2) / (4.0 * _ds * _ds)
		_kpath[i] = k_s[i] / maxf(1.0 + k_s[i] * x1, 0.3) - xpp
	_kpath = _smooth(_kpath, int(4.0 / _ds))
	# what the speed plan counts on: the line, but never much less than the road itself
	# (a kart is rarely exactly on its line, least of all between two opposite bends)
	for i in n:
		_kplan[i] = maxf(absf(_kpath[i]), absf(k_s[i]) * plan_road_share)

	# drift-worthy bends: remaining angle, and whether the whole bend is safe
	_turn_rem = PackedFloat32Array()
	_turn_rem.resize(n)
	_turn_ok = PackedByteArray()
	_turn_ok.resize(n)
	var rem := 0.0
	var ok := 1
	var sgn := 0.0
	for pass_i in 2:
		for k in n:
			var i := n - 1 - k
			var kp := _kpath[i]
			if absf(kp) >= drift_curv and lap.surface[i] != 0:
				if signf(kp) != sgn:
					rem = 0.0
					ok = 1
					sgn = signf(kp)
				rem += absf(kp) * _ds
				if _open[i] != 0 or _gap_ahead[i] < 40.0:
					ok = 0
			else:
				rem = 0.0
				ok = 1
				sgn = 0.0
			_turn_rem[i] = rem
			_turn_ok[i] = ok
	# a bend is only as safe as its worst part: spread "not ok" forward through each run
	for pass_i in 2:
		for i in n:
			var p := (i - 1 + n) % n
			if _turn_rem[i] > 0.0 and _turn_rem[p] > 0.0 and signf(_kpath[i]) == signf(_kpath[p]) and _turn_ok[p] == 0:
				_turn_ok[i] = 0


# Forks: fills _x_lo / _x_hi, the range of x this lap's line may use at each sample (the
# whole road wherever no fork is near). `fork`: the fork whose alt lap `lap` is; null:
# the main lap, which has a side at every fork of the track.
#
# A kart is on the lap on whose road it has more room, so between the split and the
# gore (and between the join and the merge) the line between the two roads runs half-way
# between their centre lines. This lap's line stays FORK_KEEP inside it. Before the
# split it moves over to its side of the trunk, and after the merge it gets the whole
# road back, gradually both times: the two streams of karts part and come together side
# by side. Returns the stretches that have a side, as sample numbers (first, last; they
# may run below 0 or beyond the lap's count: the lap is closed).
func _fork_sides(lap: TrackPath, fork: TrackFork) -> Array[Vector2i]:
	var n := lap.count
	_x_lo = PackedFloat32Array()
	_x_lo.resize(n)
	_x_hi = PackedFloat32Array()
	_x_hi.resize(n)
	for i in n:
		_x_lo[i] = -lap.half_width[i]
		_x_hi[i] = lap.half_width[i]
	var spans: Array[Vector2i] = []
	if fork != null:
		spans.append_array(_fork_side(lap, track, fork, true))
	else:
		for f: TrackFork in track.forks:
			spans.append_array(_fork_side(lap, f.alt, f, false))
	return spans


# One fork's part of _fork_sides. `other` is the lap through the other branch. Between
# the gore and the join the lap has its road to itself: the two stretches with a side
# are the way in (to the gore) and the way out (from the join).
func _fork_side(lap: TrackPath, other: TrackPath, f: TrackFork, on_alt: bool) -> Array[Vector2i]:
	var n := lap.count
	var ds := lap.ds
	var inner := float(-f.side if on_alt else f.side)        # the side the other branch is on
	var gore := f.gore_alt if on_alt else f.gore_main
	var join := f.join_alt if on_alt else f.join_main
	var merge := f.merge_alt if on_alt else f.merge_main
	var i0 := int(floor((f.split_s - FORK_APPROACH) / ds))
	var i1 := int(ceil((merge + FORK_EXIT) / ds))
	for q in range(i0, i1 + 1):
		var i := posmod(q, n)
		var s := q * ds
		var hw := lap.half_width[i]
		var lim := hw                                        # x * inner may be at most this
		if s < f.split_s:
			lim = lerpf(hw, -FORK_KEEP, clampf((s - (f.split_s - FORK_APPROACH)) / FORK_APPROACH, 0.0, 1.0))
		elif s < gore or (s >= join and s < merge):
			var pr := other.project(lap.pos[i], f.to_main(s) if on_alt else f.to_alt(s))
			lim = minf(0.5 * absf(pr.y) - FORK_KEEP, hw)
		elif s >= merge:
			lim = lerpf(-FORK_KEEP, hw, clampf((s - merge) / FORK_EXIT, 0.0, 1.0))
		if inner > 0.0:
			_x_hi[i] = minf(_x_hi[i], lim)
		else:
			_x_lo[i] = maxf(_x_lo[i], -lim)
	return [Vector2i(i0, int(ceil(gore / ds))), Vector2i(int(floor(join / ds)), i1)]


# The working analysis into a bundle, and a bundle back into the working arrays.
func _stash(b: LapPlan) -> LapPlan:
	b.n = _n
	b.ds = _ds
	b.line = _line
	b.avail = _avail
	b.kpath = _kpath
	b.kplan = _kplan
	b.gap_ahead = _gap_ahead
	b.turn_rem = _turn_rem
	b.turn_ok = _turn_ok
	b.open = _open
	b.x_lo = _x_lo
	b.x_hi = _x_hi
	b.plan = _plan
	b.plan_for = _plan_for
	b.plan_lo = _plan_lo
	b.plan_hi = _plan_hi
	return b


func _load(b: LapPlan) -> void:
	_n = b.n
	_ds = b.ds
	_line = b.line
	_avail = b.avail
	_kpath = b.kpath
	_kplan = b.kplan
	_gap_ahead = b.gap_ahead
	_turn_rem = b.turn_rem
	_turn_ok = b.turn_ok
	_open = b.open
	_x_lo = b.x_lo
	_x_hi = b.x_hi
	_plan = b.plan
	_plan_for = b.plan_for
	_plan_lo = b.plan_lo
	_plan_hi = b.plan_hi


# Makes the alt lap of `f` (null: the main lap) the route: its analysis and its speed
# plans become the working ones, and what the plans of the old route have learnt is kept.
func _use_route(f: TrackFork) -> void:
	if f == _route_fork:
		return
	_stash(_laps[0 if _route_fork == null else 1 + _route_fork.index])
	_route_fork = f
	route = track if f == null else f.alt
	_load(_laps[0 if f == null else 1 + f.index])


# The fork the kart, on the main lap at s, is at: from CHOOSE_AHEAD before its split to
# FORK_TAIL after its merge. For a fork that comes soon after the line that begins
# before the line, at the end of the lap before.
func _fork_near(s: float) -> TrackFork:
	for f: TrackFork in track.forks:
		var from := f.split_s - CHOOSE_AHEAD
		if (s >= from and s < f.merge_main + FORK_TAIL) or (from < 0.0 and s >= from + track.length):
			return f
	return null


# s (on the main lap) as the fork f counts it: from the line of the lap on which the
# fork is driven, so negative for a kart that is coming up to it before the line.
func _fork_s(s: float, f: TrackFork) -> float:
	return s - track.length if s >= f.merge_main + FORK_TAIL else s


# A start: the route is the lap the kart is on, and every fork is still to be chosen.
func _begin() -> void:
	_use_route(kart.fork)
	_at_fork = null
	_settled = false


# A respawn: the route is the lap the kart is on, and at a fork that is settled.
func _adopt() -> void:
	var kf := kart.fork
	_use_route(kf)
	_at_fork = kf if kf != null else _fork_near(kart.s)
	_settled = _at_fork != null


# Forks, every tick: which lap is the route?
#   Coming up to a split (CHOOSE_AHEAD before it) a branch is chosen. A driver that
#   finds itself at a fork past the split (it has only just taken the kart over) has
#   no choice to make: it is on the lap the kart is on.
#   From the gore on, and whenever the choice has been given up (update(), _gives_up),
#   the route is the lap the kart is on.
#   After the merge the route stays what it was for FORK_TAIL metres, then it is the
#   main lap.
func _follow_route() -> void:
	var k := kart
	var kf := k.fork
	if kf == null:
		var f := _fork_near(k.s)
		if f == null:
			_at_fork = null
			_settled = false
			_use_route(null)
			return
		var at := _fork_s(k.s, f)
		if f != _at_fork:
			_at_fork = f
			_settled = false
			# the lap the fork is driven on: the next one, for a kart still before the line
			var lap := k.lap + 1 if at < 0.0 else k.lap
			_use_route(f if at < f.split_s and _hash01(rng_seed, lap, f.index) < alt_share else null)
		if at >= f.merge_main - 1.0:
			return                                   # past the merge: as it came
		if at >= f.gore_main:
			_settled = true
	else:
		if kf != _at_fork:
			_at_fork = kf
			_settled = true
		if k.s >= kf.gore_alt:
			_settled = true
	if _settled and k.track != route:
		_use_route(kf)


# The route is not the lap the kart is on, and the gore is still ahead: is the route's
# branch out of reach? (s_r, x_r) is the kart on the route, v its speed. It is, when the
# gore is closer than FORK_COMMIT seconds, or when the kart is further from its side of
# the fork than it can get in the road that is left: across at FORK_CROSS_RATE and
# straight again, from the sideways speed it has now.
func _gives_up(s_r: float, x_r: float, v: float) -> bool:
	var f := _at_fork
	var on_alt := _route_fork != null
	if s_r >= (f.merge_alt if on_alt else f.merge_main) + FORK_TAIL:
		s_r -= route.length                          # before the line, coming up to a fork just after it
	var left := (f.gore_alt if on_alt else f.gore_main) - s_r
	var vv := maxf(v, 8.0)
	if left <= vv * FORK_COMMIT:
		return true
	var q := maxf(s_r, f.split_s)
	var over := x_r - _lerp_arr(_x_hi, q)            # too far right by this much...
	var under := _lerp_arr(_x_lo, q) - x_r           # ...or too far left
	var need := maxf(maxf(over, under), 0.0)
	if need <= 0.3:
		return false
	# sideways speed toward its side, and the time to cover `need` and be straight again
	var toward := kart.vel.dot(route.right_at(s_r)) * (-1.0 if over > under else 1.0)
	var a := vv * FORK_CROSS_RATE
	var time: float
	if toward <= 0.0:
		time = -toward / a + 2.0 * sqrt((need + toward * toward / (2.0 * a)) / a)
	elif toward * toward >= 2.0 * a * need:
		time = need / toward
	else:
		time = (2.0 * sqrt(a * need + toward * toward * 0.5) - toward) / a
	return left < vv * (FORK_REACT + time)


static func _hash01(a: int, b: int, c: int) -> float:
	var v := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	v = (v ^ (v >> 15)) * 2246822519
	v = (v ^ (v >> 13)) * 3266489917
	v = v ^ (v >> 16)
	return float(v & 0xffffff) / 16777216.0


func _window(cum: PackedFloat64Array, a: int, b: int) -> float:
	# mean of the per-sample values in [a, b) on the closed track
	var n := _n
	var cnt := maxi(b - a, 1)
	var total := 0.0
	var a0 := posmod(a, n)
	var whole := 0
	var b0 := a0 + cnt
	while b0 > n:
		total += cum[n] - cum[a0]
		b0 -= n
		a0 = 0
		whole += 1
		if whole > 3:
			break
	total += cum[b0] - cum[a0]
	return total / float(cnt)


func _smooth(src: PackedFloat32Array, half: int) -> PackedFloat32Array:
	var n := src.size()
	var out := PackedFloat32Array()
	out.resize(n)
	if half <= 0:
		for i in n:
			out[i] = src[i]
		return out
	var acc := 0.0
	for d in range(-half, half + 1):
		acc += src[posmod(d, n)]
	var w := float(2 * half + 1)
	for i in n:
		out[i] = acc / w
		acc += src[(i + half + 1) % n] - src[posmod(i - half, n)]
	return out


func _lerp_arr(arr: PackedFloat32Array, s: float) -> float:
	var q := s / _ds
	var fl := floorf(q)
	var i := posmod(int(fl), _n)
	return lerpf(arr[i], arr[(i + 1) % _n], q - fl)


func _idx(s: float) -> int:
	return posmod(int(floorf(s / _ds)), _n)


## Racing line (metres from the centre line) at s, before per-kart offsets: of the
## route, at the route's s.
func line_at(s: float) -> float:
	return _lerp_arr(_line, s)


# ---------------------------------------------------------------------------
# per-tick driving
# ---------------------------------------------------------------------------

func update(dt: float) -> void:
	var k := kart
	if k == null or track == null or k.track == null:
		return
	k.in_overdrive = false
	if k.control_locked or k.respawning:
		k.in_throttle = 0.0
		k.in_brake = 0.0
		k.in_steer = 0.0
		k.in_drift = false
		_steer = 0.0
		_stuck = 0.0
		_was_locked = _was_locked or k.control_locked
		if _forked:
			if k.control_locked:
				_begin()
			else:
				_adopt()
		return
	if _was_locked:
		# rocket start: the better the driver, the more often it gets the timing right
		_was_locked = false
		if _rng.randf() < skill * 0.9:
			k.apply_start_boost()
	var t := k.tuning
	var v := k.speed
	# where the kart is on the route: s and kx
	var s := k.s
	var kx := k.x
	if _forked:
		_follow_route()
		if k.track != route:
			var pr := route.project(k.pos, _route_fork.to_alt(k.s) if k.fork == null else k.fork.to_main(k.s))
			s = pr.x
			kx = pr.y
			var past_merge := k.fork == null and _fork_s(k.s, _at_fork) >= _at_fork.merge_main - 1.0
			if not past_merge and _gives_up(s, kx, v):
				_settled = true
				_use_route(k.fork)
				s = k.s
				kx = k.x
	var i := _idx(s)
	var fr := route.frame_at(s)
	var fwd_t := -fr.basis.z
	var right_t := fr.basis.x
	var gap := _gap_ahead[i]

	# ---- stuck against something: back out, then give up and respawn -----------------
	var along := k.vel.dot(fwd_t)
	if k.grounded and along < 2.0:
		_stuck += dt
	else:
		_stuck = maxf(_stuck - dt * 2.0, 0.0)
	if _stuck > 4.0:
		_stuck = 0.0
		k.respawn()
		return
	if _stuck > 1.2 and _reverse <= 0.0 and k.heading.dot(fwd_t) < 0.5:
		_reverse = 0.9
	if _reverse > 0.0:
		_reverse -= dt
		var nose := atan2(k.heading.dot(right_t), k.heading.dot(fwd_t))
		k.in_throttle = 0.0
		k.in_brake = 1.0
		k.in_steer = clampf(nose * 2.0, -1.0, 1.0)      # reversing: steer the tail round
		k.in_drift = false
		return

	# ---- where to aim -----------------------------------------------------------------------
	var look := clampf(absf(v) * look_time, 7.0, 30.0)
	var s_t := s + look
	var avail := minf(_lerp_arr(_avail, s), _lerp_arr(_avail, s_t))
	var calm := smoothstep(20.0, _GAP_CLEAR, gap)
	var x_t := _lerp_arr(_line, s_t)
	x_t += (lane_bias + wobble * (sin(s * 0.021 + _phase_a) + 0.6 * sin(s * 0.047 + _phase_b))) * calm
	x_t = _aim_for_pickup(s, kx, x_t, avail, look)
	x_t = _avoid_rivals(s, kx, x_t)
	x_t = clampf(x_t, -avail, avail)
	if _forked:
		# nothing (a battery, a rival, its own weaving) takes it across to the other branch
		var lo := maxf(_lerp_arr(_x_lo, s), _lerp_arr(_x_lo, s_t))
		x_t = clampf(x_t, lo, maxf(minf(_lerp_arr(_x_hi, s), _lerp_arr(_x_hi, s_t)), lo))
	target_x = x_t

	# ---- steering: pursue the target, feed the line's curvature forward ---------------------------
	# Everything here is "+ = to the right". The course (where the kart is going) is what
	# has to follow the line. Driving normally the course follows the nose, so the nose is
	# steered. With a slide angle the course is the nose turned outward by that angle:
	# it turns with the nose, less whatever the slide angle is changing by just then.
	var nose := atan2(k.heading.dot(right_t), k.heading.dot(fwd_t))
	var course := nose
	var flat := k.vel - k.up_dir * k.vel.dot(k.up_dir)
	if flat.length() > 6.0 and v > 0.0:
		var dir := flat.normalized()
		course = atan2(dir.dot(right_t), dir.dot(fwd_t))
	var want := atan2(x_t - kx, look)
	var drifting := k.drift_phase == Kart.PHASE_DRIFT
	var hopping := k.drift_phase == Kart.PHASE_HOP
	var k_ff := _lerp_arr(_kpath, s + maxf(v, 0.0) * (drift_anticipation if drifting else 0.12))
	var course_rate := (drift_steer_gain if drifting else steer_gain) * (want - course) - k_ff * maxf(v, 0.0)
	var steer: float
	if drifting:
		var d := float(k.drift_dir)
		var a := k.slide_angle * d
		var slide_rate := 0.0                              # how fast the slide angle is growing
		if a < t.drift_slide_target - 1.0e-4:
			slide_rate = t.drift_slide_growth(a)
		elif a > t.drift_slide_target + 1.0e-4:
			slide_rate = -t.drift_slide_unwind
		steer = d * t.drift_stick_for(course_rate * d + slide_rate, k.drift_bonus)
	elif hopping:
		steer = _hop_side                                  # the path is frozen; the stick only picks the side
	else:
		# a slide that is unwinding brings the course round to the nose by itself
		var unwind := signf(k.slide_angle) * t.drift_slide_unwind if k.slide_angle != 0.0 else 0.0
		var auth := clampf(absf(v) / t.steer_full_speed, 0.15, 1.0)
		steer = clampf((course_rate - unwind) / (t.steer_rate_at(v) * auth), -1.0, 1.0)
	_steer = move_toward(_steer, steer, 12.0 * dt)

	# ---- drift -------------------------------------------------------------------------------------
	var hold_drift := false
	_since_drift = 0.0 if drifting else _since_drift + dt
	if drifting:
		_bend_spent = true
	elif absf(_kpath[_idx(s)]) * maxf(v, 0.0) < BEND_OVER:
		_bend_spent = false
	if drifting:
		_drift_hold += dt
		var j := _idx(s + maxf(v, 0.0) * 0.18)
		var same := signf(_kpath[j]) == -float(k.drift_dir)
		var need := absf(_kpath[j]) * maxf(v, 0.0) if same else 0.0
		var slowest := t.drift_rate(-1.0, k.drift_bonus)    # the widest this drift can go right now
		# stay in it while the bend still asks for at least the slowest drift turn (and
		# until the slide is set, when the bend may not have arrived yet)
		hold_drift = _drift_hold < 0.25 \
				or (need > slowest * 0.9 * minf(drift_need / 1.72, 1.0) and _turn_rem[j] > drift_exit and _turn_ok[j] != 0)
		# nearly at the next stage: hang on while the road itself still bends this way
		if not hold_drift and drift_greed > 0.0 and k.drift_stage < drift_max_stage \
				and k.drift_level - float(k.drift_stage) >= 1.0 - drift_greed:
			var road_k := route.curv_yaw[j] * -float(k.drift_dir)
			hold_drift = road_k * maxf(v, 0.0) > slowest * 0.75 and _open[j] == 0 and gap > _GAP_CLEAR
		# the path keeps coming round to the nose while the slide unwinds: let go that
		# long before the line bends the other way
		if hold_drift and _bends_away(s, maxf(v, 0.0) * absf(k.slide_angle) / t.drift_slide_unwind * drift_unwind_share, k.drift_dir, v):
			hold_drift = false
		# a drift cannot go straight: heading for the inside rail with the stick already
		# fully out, let go while there is still room to steer away
		if hold_drift and steer * float(k.drift_dir) <= -0.98:
			var inward := maxf(v, 0.0) * sin(course) * float(k.drift_dir)
			var room := route.half_width_at(s) - t.radius - kx * float(k.drift_dir)
			if inward > 1.5 and room < inward * 0.35 + 0.6:
				hold_drift = false
		# a lesser driver cashes in as soon as its best stage is reached
		if drift_max_stage < 3 and k.drift_stage >= drift_max_stage:
			hold_drift = false
	elif hopping:
		hold_drift = true
	elif not k.in_drift and drift_max_stage > 0 and _since_drift >= drift_rest and not _bend_spent and k.grounded and gap > _GAP_CLEAR \
			and v >= t.drift_min_speed * k.top_speed * 1.15:
		# the button goes down early: the path only turns in after the hop and the slide ramp
		var lead := t.drift_entry_time(v) + drift_lead
		var j2 := _idx(s + maxf(v, 0.0) * lead)
		var kp := _kpath[j2]
		var d2 := -1.0 if kp > 0.0 else 1.0
		if k.slide_angle != 0.0:
			# a slide is still unwinding: that way round the new one is set sooner, the
			# other way round it has to be turned round first
			lead = t.drift_entry_time(v, k.slide_angle * d2) + drift_lead
			j2 = _idx(s + maxf(v, 0.0) * lead)
			kp = _kpath[j2]
		# until then the kart goes straight on while the road may already bend: where
		# will that leave it?
		var run := maxf(v, 0.0) * lead
		var x_then := kx + run * sin(course) + 0.5 * route.curv_yaw_at(s + run * 0.5) * run * run
		if _turn_rem[j2] >= drift_min_angle and _turn_ok[j2] != 0 and (-1.0 if kp > 0.0 else 1.0) == d2 \
				and absf(kp) * v > t.drift_rate(-1.0) * drift_need and absf(kx) < avail + 0.5 \
				and absf(x_then) < avail + 0.5:
			hold_drift = true
			_drift_hold = 0.0
			# the kart needs a steer direction during the hop to pick the drift side
			_hop_side = d2
			_steer = d2
			drifts_started += 1

	# ---- speed --------------------------------------------------------------------------------------
	var v_plan := _plan_speed(s, drifting or hold_drift)
	if gap < _GAP_CLEAR:
		v_plan = maxf(v_plan, k.top_speed * 1.2)       # never lift before a jump
	target_speed = v_plan
	var throttle := throttle_cap
	var brake := 0.0
	if v > v_plan + 0.5:
		throttle = 0.0
		brake = clampf((v - v_plan - 0.5) / 5.0, 0.0, 1.0)
		if drifting and brake < 0.5:
			brake = 0.0                                   # lifting is enough; braking would kill the drift
	elif v > v_plan - 1.5:
		throttle = throttle_cap * clampf((v_plan - v) / 1.5 * 0.5 + 0.5, 0.0, 1.0)
	if gap < _GAP_CLEAR:
		throttle = 1.0

	# ---- overdrive: on open road, not into a jump or an open stretch ----------------------------------
	if use_overdrive and k.overdrive_charge >= 1.0 and not k.overdrive_active:
		_od_wait += dt
		var clear := gap > 260.0 and not drifting and k.grounded
		var bendy := 0.0
		var open_ahead := false
		for d in range(0, 90, 6):
			var j3 := _idx(s + d)
			bendy = maxf(bendy, absf(_kpath[j3]))
			if _open[j3] != 0:
				open_ahead = true
		var patience := lerpf(1.0, 8.0, skill)
		if clear and not open_ahead and (bendy < 1.0 / 90.0 or _od_wait > patience):
			_od_pulse = not _od_pulse
			k.in_overdrive = _od_pulse
	else:
		_od_wait = 0.0
		_od_pulse = false

	k.in_throttle = throttle
	k.in_brake = brake
	k.in_steer = _steer
	k.in_drift = hold_drift


# Highest speed now from which every bend ahead can still be taken.
#
# The answer only depends on which track samples the look-ahead lands on, so it is
# worked out once per sample and kept (a third of a simulation tick went into this).
# The samples are not exactly a metre apart, so for a sliver of each sample the
# look-ahead lands one sample differently: there, and whenever a knob the plan reads
# has changed, it is worked out afresh. The result is always the one _scan_speed gives.
func _plan_speed(s: float, drift_now: bool) -> float:
	var t := kart.tuning
	var key: Array = [t.top_speed, t.steer_rate_low, t.steer_rate_high, t.drift_yaw, corner_margin, open_caution,
			drift_margin, drift_min_angle, drift_max_stage, plan_brake]
	if key != _plan_for:
		_plan_for = key
		for table in _plan:
			table.resize(_n)
			table.fill(-1.0)
		# where in a sample every look-ahead step lands on the same sample as from its start
		_plan_lo = 0.0
		_plan_hi = 1.0
		var d := 0.0
		while d < _HORIZON:
			var off := d / _ds - roundf(d / _ds)
			_plan_lo = maxf(_plan_lo, -off)
			_plan_hi = minf(_plan_hi, 1.0 - off)
			d += 3.0
		_plan_lo += 1.0e-6
		_plan_hi -= 1.0e-6
	var q := s / _ds
	var part := q - floorf(q)
	if part < _plan_lo or part > _plan_hi:
		return _scan_speed(s, drift_now)
	var table := _plan[1 if drift_now else 0]
	var i := _idx(s)
	var cached := table[i]
	if cached < 0.0:
		cached = _scan_speed(s, drift_now)
		table[i] = cached
	return cached


func _scan_speed(s: float, drift_now: bool) -> float:
	var t := kart.tuning
	var top := t.top_speed
	var lo := t.steer_rate_low * corner_margin
	var hi := t.steer_rate_high * corner_margin
	var best := 1.0e6
	var d := 0.0
	var first_run := true
	while d < _HORIZON:
		var j := _idx(s + d)
		var kap := _kplan[j]
		if _open[j] != 0:
			kap *= open_caution                     # no rail to lean on: leave more in hand
		if kap > 1.0e-4:
			var v_c: float
			var drift_here := false
			if _turn_rem[j] > 0.0 and _turn_ok[j] != 0 and drift_max_stage > 0:
				# a bend it will drift through (or is drifting through already)
				drift_here = drift_now and first_run or _turn_rem[j] >= drift_min_angle
			if drift_here:
				v_c = t.drift_yaw * drift_margin / kap
			else:
				v_c = lo / (kap + (lo - hi) / top)
				if v_c > top:
					v_c = hi / kap
			best = minf(best, sqrt(v_c * v_c + 2.0 * plan_brake * d))
		if _turn_rem[j] <= 0.0:
			first_run = false
		d += 3.0
	return best


# True when, within `dist` metres, the line bends away from a drift to side `dir` by
# more than a kart can follow while that drift's slide is still unwinding.
func _bends_away(s: float, dist: float, dir: int, v: float) -> bool:
	var t := kart.tuning
	var spare := maxf(t.steer_rate_high - t.drift_slide_unwind, 0.05)    # rad/s it can still turn the other way
	var limit := spare / maxf(v, 1.0)
	var d := 0.0
	while d <= dist:
		if _kpath[_idx(s + d)] * float(dir) > limit:
			return true
		d += 3.0
	return false


# The target with a battery worth going for taken into account. (s, kx) is the kart on
# the route, `look` how far ahead the target is. Toward a battery that sits beside a
# rail the kart never crosses the road more steeply than it could straighten out of in
# the room behind the battery (crossing early and steeply is how karts meet the rail on
# the inside of the AC Wave).
func _aim_for_pickup(s: float, kx: float, x_line: float, avail: float, look: float) -> float:
	var pickups := _pickups
	if _route_fork != null:
		# on a fork's alt lap: that lap's batteries
		pickups = _alt_pickups[_route_fork.index] if _route_fork.index < _alt_pickups.size() else []
	if pickups.is_empty():
		return x_line
	var best_d := 60.0
	var best_x := 0.0
	var best_slope := 1.0e6
	var found := false
	for p: Variant in pickups:
		var pd: Dictionary = p
		if not bool(pd.get("available", true)):
			continue
		var ps: float = pd["s"]
		var px: float = pd["x"]
		var d := route.s_diff(ps, s)
		if d < 1.0 or d >= best_d:
			continue
		if absf(px - x_line) > battery_reach:
			continue
		var j := _idx(ps)
		if absf(px) > _avail[j] + 0.4:
			continue                                 # too close to an edge for this driver
		if _gap_ahead[j] < 12.0 and _gap_ahead[j] > 0.0:
			continue
		# beside a rail: the steepest crossing the kart could still straighten out of
		# before that rail; a battery it cannot get to that way is left alone
		var slope := 1.0e6
		var dx := px - kx
		if dx * px > 0.0 and route.has_wall(ps, 1 if px > 0.0 else -1):
			var room := maxf(route.half_width[j] - kart.tuning.radius - absf(px), 0.2)
			slope = tan(minf(sqrt(2.0 * kart.tuning.steer_rate_high * room / maxf(kart.speed, 10.0)), 1.0))
			if absf(dx) - d * slope > 1.2:
				continue
		best_d = d
		best_x = px
		best_slope = slope
		found = true
	if not found:
		return x_line
	var w := 1.0 - smoothstep(30.0, 60.0, best_d)
	var x_bat := clampf(best_x, -avail - 0.4, avail + 0.4)
	x_bat = kx + clampf(x_bat - kx, -look * best_slope, look * best_slope)
	return lerpf(x_line, x_bat, w)


# (s, kx) is the kart on the route. On a track with forks a rival only counts where it
# is on the route: one on another lap is placed on it by projection if it is near (on
# the road the laps share, and where their roads overlap, that is beside the kart), and
# left out if it is not.
func _avoid_rivals(s: float, kx: float, x_t: float) -> float:
	if _rivals.is_empty():
		return x_t
	var k := kart
	var best_d := 1.0e9
	var out := x_t
	for r: Variant in _rivals:
		if r == null or r == k:
			continue
		var rs: float = r.s
		var rx: float = r.x
		var rv: float = r.speed
		var closing := k.speed - rv
		if closing < 1.0:
			continue                                 # not catching it: nothing to do
		if _forked and r.track != route:
			var rp: Vector3 = r.pos
			if rp.distance_squared_to(k.pos) > RIVAL_NEAR * RIVAL_NEAR:
				continue
			var pr := route.project(rp, s)
			if absf(pr.z) > RIVAL_HEIGHT:
				continue
			rs = pr.x
			rx = pr.y
		var d := route.s_diff(rs, s)
		if d < 0.5 or d > 8.0 + closing * 0.9 or d >= best_d:
			continue
		if absf(rx - x_t) > 2.8 and absf(rx - kx) > 2.8:
			continue                                 # already clear of it
		# pass on the side the kart is already on, or where there is more road
		var side := 1.0 if kx >= rx else -1.0
		if absf(kx - rx) < 0.4:
			side = -1.0 if rx > 0.0 else 1.0
		best_d = d
		out = rx + side * 3.2
	return out
