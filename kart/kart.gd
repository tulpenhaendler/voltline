class_name Kart
extends Node3D
## One kart: analytic physics in track coordinates (DESIGN.md section 6).
##
## The kart lives on a TrackPath. Its state is (s, x, h) plus a world-space heading and
## velocity that are carried along the road surface by parallel transport, so the road
## may loop, roll and wrap freely: curvature never costs speed, and steering is the only
## thing that turns the kart within the surface. No physics engine is involved.
##
## Drive it by writing the in_* fields (a PlayerDriver or AIDriver does that) and calling
## tick(dt), or leave auto_tick on and it ticks itself in _physics_process.
##
## The drift shapes the path, it is not a grip effect (see _drive and DESIGN.md section 6):
##   press    a hop of tuning.hop_time: the kart keeps going where it was going, the first
##            stick input locks the side and the nose swings toward it
##   landing  button still held, a side locked and fast enough: the drift starts. The slide
##            angle (nose against direction of travel) grows from what the nose gained in
##            the hop to tuning.drift_slide_target, the path still straight. Until it is
##            set the stick has no say: the entry is the same every time
##   arc      the path is the nose turned outward by the slide angle; the stick only makes
##            the nose turn faster or slower, never the other way
##   release  the boost fires, the nose stays, the slide angle runs back to zero and the
##            path comes round to the nose
## The direction of travel never jumps: wherever something else has changed it (a rail, a
## landing) the slide angle is read off the kart again and carries on from there. A kart
## that a rail has knocked out of shape (its nose aimed back into the rail, or further
## sideways than a slide goes) is out of its slide instead: _knock_out() points the nose
## the way the kart now goes, so it drives off the rail, not back into it.
##
## Forks (DESIGN.md section 12). Where the road splits in two the level has two laps that
## share the rest of the road: the main lap (lap_track) and the fork's alt lap. `track`
## is the lap the kart is on now, and s, x, h are in ITS coordinates; lap_s is the same
## place in main-lap metres, and progress and laps are counted in those. Which branch a
## kart takes is decided by where it drives: in the stretches where the two roads
## overlap it is on the lap on whose road it has more room (_follow_fork), a change that
## moves nothing but the bookkeeping. On a track without forks none of this runs.

signal drift_started(dir: int)
signal drift_stage_changed(stage: int)               ## 1, 2, 3 (never 0, never more)
signal boost_started(kind: StringName, stage: int)   ## &"drift" (stage 1..3), &"pad", &"start" (stage 0)
signal battery_collected(kind: int, charge: float)
signal overdrive_ready
signal overdrive_started
signal overdrive_ended
signal wall_hit(strength: float)                     ## sideways m/s at impact
signal jumped                                        ## left the road over a gap
signal landed(impact: float)                         ## downward m/s at touchdown
signal fell_off
signal respawned
# not in the original contract
signal drift_ended(stage: int)                       ## stage that was cashed in (0 = nothing / cancelled)
signal lap_completed(lap: int, lap_time: float)      ## lap = number of the lap just finished (1-based)
signal lap_switched(fork: TrackFork, to_alt: bool)   ## the kart changed lap at a fork (emitted at the end of that tick; not by setup or a respawn's placement)

const KIND_DRIFT := &"drift"
const KIND_PAD := &"pad"
const KIND_START := &"start"

const STICK_RETURNING := 0.02        ## a stick that moved this much toward the centre in a tick is on its way back
const FOLLOW_EASE := 0.5             ## s over which the velocity's follow stiffness eases from tuning.drift_follow back to tuning.grip after a slide

## drift_phase
const PHASE_NONE := 0                ## driving normally
const PHASE_HOP := 1                 ## the hop after the drift button: direction of travel frozen, nose swinging in
const PHASE_DRIFT := 2               ## drifting (drift_dir is set): the slide angle grows to its target, then the arc
const PHASE_UNWIND := 3              ## after a drift or a bare hop: the slide angle runs back to zero

## forks
const SWITCH_HYST := 0.1             ## m: a kart changes lap when it has this much more room on the other road (keep it under tuning.edge_margin)...
const SWITCH_MIN := 0.02             ## ...or, where the two centre lines are closer than twice that, half their distance, but not less than this (see _more_room)
const SWITCH_HEIGHT := 1.5           ## m: no change onto a road that is further than this above or below the kart
const GORE_EASE_SLOPE := 0.2         ## a kart that overlaps a rail beginning at a gore is moved clear by at most this share of the distance it drives in the tick (and never faster than tuning.rail_ease_speed)

# --- setup --------------------------------------------------------------------------
var track: TrackPath                 ## the lap the kart is on now: lap_track, or between a split and its merge a fork's alt lap
var lap_track: TrackPath             ## the main lap (what setup() was given)
var fork: TrackFork = null           ## the fork whose alt lap the kart is on; null on the main lap
var tuning: KartTuning = KartTuning.new():
	set(value):
		tuning = value
		if value != null:
			top_speed = value.top_speed
var auto_tick: bool = true           ## RaceManager sets false and calls tick itself
var kart_color: Color = Color("#7df9ff"):
	set(value):
		kart_color = value
		if model != null:
			model.set_color(value)
var display_name: String = "VOLT"
var is_player: bool = false
var visuals_enabled: bool = true     ## set false before setup() for a simulation-only kart
var driver: RefCounted = null        ## optional: its update(dt) runs before every automatic tick

# --- inputs, written each tick by a driver ----------------------------------------------
var in_throttle: float = 0.0         ## 0..1
var in_brake: float = 0.0            ## 0..1 (brakes, then reverses)
var in_steer: float = 0.0            ## -1..1, + = right
var in_drift: bool = false           ## held
var in_overdrive: bool = false       ## held; acts on the rising edge
var control_locked: bool = false     ## countdown: the kart ignores driving inputs

# --- state (read-only for everyone else, except where noted) ------------------------------
var s: float = 0.0                   ## track coordinates on `track`
var x: float = 0.0
var h: float = 0.0
var lap_s: float = 0.0               ## main-lap equivalent of s (== s on the main lap)
var speed: float = 0.0               ## signed speed along the direction of travel, m/s (the nose's direction unless sliding)
var top_speed: float = 40.0          ## current unboosted top speed (writable: handicaps)
var grounded: bool = true
var drift_dir: int = 0               ## -1 left, +1 right, 0 = not drifting (set when the hop lands)
var drift_stage: int = 0             ## 0..3
var drift_level: float = 0.0         ## continuous 0..3
var boost_time: float = 0.0          ## seconds of drift / pad boost left
var boost_factor: float = 1.0        ## current total top-speed multiplier
var overdrive_charge: float = 0.0    ## 0..1
var overdrive_active: bool = false
var progress: float = 0.0            ## metres since the start line (negative on the grid)
var lap: int = 0                     ## 1-based lap the kart is on; 0 before the line
var lap_times: Array[float] = []
var rank: int = 1                    ## written by RaceManager
var finished: bool = false           ## written by RaceManager
var finish_time: float = 0.0         ## written by RaceManager
var respawning: bool = false         ## true during the respawn penalty

# extra state for the camera, effects, AI and tests
var pos: Vector3 = Vector3.ZERO      ## world position of the point under the kart's centre
var vel: Vector3 = Vector3.ZERO      ## world velocity (writable while placing a kart)
var heading: Vector3 = Vector3.FORWARD   ## unit, in the road's tangent plane
var up_dir: Vector3 = Vector3.UP     ## road normal at s
var slip: float = 0.0                ## sideways speed against the nose, + = sliding to the kart's right
var yaw_rate: float = 0.0            ## rad/s, + = turning right
var air_time: float = 0.0
var race_clock: float = 0.0          ## seconds ticked with controls unlocked
var boost_kind: StringName = &""     ## kind of the running drift / pad / start boost
var boost_stage: int = 0             ## its stage (drift boosts only)
var drift_phase: int = PHASE_NONE    ## PHASE_NONE, PHASE_HOP, PHASE_DRIFT or PHASE_UNWIND
var slide_angle: float = 0.0         ## rad: the nose against the direction of travel, + = nose to the right of it (a right drift is +)
var hop_dir: int = 0                 ## side locked in during a hop (-1 / +1); 0 = none yet, or not hopping
var hop_left: float = 0.0            ## seconds of hop left; 0 = not hopping
var drift_bonus: float = 0.0         ## what is left of the entry bonus on the drift's turn rate (tuning.drift_entry_bonus, fading)

var model: KartModel = null
var fx: KartFx = null

var _drift_charge: float = 0.0
var _drift_press: bool = false       # the button went down and has not been acted on yet (it waits for the road)
var _prev_steer: float = 0.0         # the stick on the last tick (a stick on its way back does not pick a drift side)
var _follow: float = 0.0             # 1/s: how stiffly the velocity follows the direction of travel right now (tuning.drift_follow in a slide, easing back to tuning.grip after it)
var _prev_drift: bool = false
var _prev_overdrive: bool = false
var _boost_mult: float = 1.0
var _boost_target: float = 1.0
var _od_bonus: float = 0.0
var _was_full: bool = false
var _was_locked: bool = false
var _start_hold: float = 0.0
var _respawn_left: float = 0.0
var _wall_cooldown: float = 0.0
var _left_s: float = 0.0
var _left_gap: bool = false
var _gap_s: float = 0.0              # a point inside the gap the kart fell into
var _rail_side: int = 0              # side (-1 / +1) on which a rail stood beside the kart last tick, 0 = none
var _rail_out: bool = false          # the kart is on the far side of that rail: it does not hold it
var _rail_ease: bool = false         # it overlapped the rail when the rail began: being moved in gently
var _soft_start: bool = false        # that rail began after a soft edge (the gore of a fork)
var _forked: bool = false            # lap_track has forks
var _switch_fork: TrackFork = null   # a change of lap this tick, to be signalled at its end
var _switch_to_alt: bool = false
var _laps_done: int = 0
var _lap_start_clock: float = 0.0
var _xf_prev: Transform3D = Transform3D.IDENTITY
var _xf_cur: Transform3D = Transform3D.IDENTITY


# ---------------------------------------------------------------------------
# setup
# ---------------------------------------------------------------------------

## Puts the kart on the track at (s0, x0), stopped, facing along the road, and resets
## every bit of race state. May be called again (restart).
func setup(p_track: TrackPath, s0: float, x0: float) -> void:
	track = p_track
	lap_track = p_track
	fork = null
	_forked = not p_track.forks.is_empty()
	_switch_fork = null
	top_speed = tuning.top_speed
	in_throttle = 0.0
	in_brake = 0.0
	in_steer = 0.0
	in_drift = false
	in_overdrive = false
	_prev_drift = false
	_prev_overdrive = false
	_drift_press = false
	_prev_steer = 0.0
	overdrive_charge = 0.0
	overdrive_active = false
	_od_bonus = 0.0
	_was_full = false
	_was_locked = control_locked
	_start_hold = 0.0
	respawning = false
	_respawn_left = 0.0
	finished = false
	finish_time = 0.0
	race_clock = 0.0
	lap_times = []
	_laps_done = 0
	_lap_start_clock = 0.0
	_place(track.wrap_s(s0), x0)
	progress = track.s_diff(s, 0.0)
	lap_s = s
	lap = maxi(int(floor(progress / track.length)) + 1, 0)
	if visuals_enabled and model == null:
		_build_visuals()
	if model != null:
		model.reset(self)
	if fx != null:
		fx.reset(self)


func _build_visuals() -> void:
	model = KartModel.new()
	model.name = "Model"
	add_child(model)
	model.build(kart_color)
	fx = KartFx.new()
	fx.name = "Fx"
	add_child(fx)
	fx.build(self)


func _place(s_new: float, x_new: float) -> void:
	s = s_new
	x = x_new
	h = 0.0
	var fr := track.frame_at(s)
	up_dir = fr.basis.y
	heading = -fr.basis.z
	pos = fr.origin + fr.basis.x * x
	vel = Vector3.ZERO
	speed = 0.0
	slip = 0.0
	yaw_rate = 0.0
	grounded = true
	air_time = 0.0
	drift_dir = 0
	drift_stage = 0
	drift_level = 0.0
	_drift_charge = 0.0
	drift_phase = PHASE_NONE
	slide_angle = 0.0
	hop_dir = 0
	hop_left = 0.0
	drift_bonus = 0.0
	_follow = tuning.grip
	boost_time = 0.0
	boost_kind = &""
	boost_stage = 0
	_boost_mult = 1.0
	_boost_target = 1.0
	boost_factor = 1.0 + _od_bonus
	_wall_cooldown = 0.0
	var side := 1 if x > 0.0 else -1
	_rail_side = side if track.has_wall(s, side) else 0
	_rail_out = false
	_rail_ease = false
	_soft_start = false
	_xf_cur = _pose()
	_xf_prev = _xf_cur
	_apply_transform(_xf_cur)


func _pose() -> Transform3D:
	return Transform3D(Basis(heading.cross(up_dir), up_dir, -heading), pos)


func _apply_transform(xf: Transform3D) -> void:
	if is_inside_tree():
		global_transform = xf
	else:
		transform = xf


## The pose the kart is drawn at this frame (interpolated between physics ticks).
func visual_transform() -> Transform3D:
	return global_transform if is_inside_tree() else transform


# ---------------------------------------------------------------------------
# public actions
# ---------------------------------------------------------------------------

## kind 0 = Cell (+15 %), 1 = Power Cell (+30 %). The meter clamps at 1.0. While
## Overdrive is running the charge simply extends it.
func add_battery(kind: int) -> void:
	var amount := tuning.battery_power_cell if kind == 1 else tuning.battery_cell
	overdrive_charge = minf(overdrive_charge + amount, 1.0)
	battery_collected.emit(kind, overdrive_charge)
	if overdrive_charge >= 1.0 and not overdrive_active and not _was_full:
		_was_full = true
		overdrive_ready.emit()


func apply_pad_boost() -> void:
	_start_boost(KIND_PAD, 0, tuning.pad_boost_factor, tuning.pad_boost_time)


## Rocket start. tick() calls it by itself when the throttle went down at most
## tuning.start_boost_window seconds before control_locked was released.
func apply_start_boost() -> void:
	_start_boost(KIND_START, 0, tuning.start_boost_factor, tuning.start_boost_time)


## Kart-kart contact: an instant change of velocity (m/s, world space).
func bump(world_impulse: Vector3) -> void:
	if not world_impulse.is_finite():
		return
	if grounded:
		world_impulse -= up_dir * world_impulse.dot(up_dir)
	vel += world_impulse
	# a real knock ends a drift, and what it had charged is lost
	if drift_dir != 0 and world_impulse.length() >= tuning.bump_drift_cancel:
		_end_drift(false)


## Manual reset: back onto the middle of the road, stopped, with the usual penalty.
## The kart stays on the lap it is on (on a branch of a fork: on that branch).
func respawn() -> void:
	if track == null:
		return
	_do_respawn(_road_near(s) if grounded else _respawn_point())


func is_overdrive_full() -> bool:
	return overdrive_charge >= 1.0


## Where the kart is meant to be going: the nose turned outward by the slide angle
## (unit, in the road plane). The nose itself unless hopping, drifting or unwinding.
func travel_dir() -> Vector3:
	if slide_angle == 0.0:
		return heading
	return heading.rotated(up_dir, slide_angle)


# ---------------------------------------------------------------------------
# simulation
# ---------------------------------------------------------------------------

func tick(dt: float) -> void:
	if track == null or dt <= 0.0:
		return
	var t := tuning
	_xf_prev = _xf_cur

	# ---- gating ---------------------------------------------------------------------
	if respawning:
		_respawn_left -= dt
		if _respawn_left <= 0.0:
			respawning = false
	if control_locked:
		_start_hold = _start_hold + dt if in_throttle > 0.5 else 0.0
	else:
		race_clock += dt
		if _was_locked and _start_hold > 0.0 and _start_hold <= t.start_boost_window:
			apply_start_boost()
		_start_hold = 0.0
	_was_locked = control_locked
	var driving := not (control_locked or respawning)
	var throttle := clampf(in_throttle, 0.0, 1.0) if driving else 0.0
	var brake := clampf(in_brake, 0.0, 1.0) if driving else 0.0
	var steer := clampf(in_steer, -1.0, 1.0) if driving else 0.0
	var drift_held := in_drift and driving
	# a press is acted on at the first tick on the road with the controls live, if the
	# button is still down then: so it may go down in the air, just before touchdown
	if in_drift and not _prev_drift:
		_drift_press = true
	if not in_drift:
		_drift_press = false
	var drift_pressed := _drift_press and driving and grounded
	if drift_pressed:
		_drift_press = false
	var od_pressed := in_overdrive and not _prev_overdrive
	_prev_drift = in_drift
	_prev_overdrive = in_overdrive
	if _wall_cooldown > 0.0:
		_wall_cooldown -= dt

	# ---- overdrive and boost timers ----------------------------------------------------
	if od_pressed and driving and not overdrive_active and overdrive_charge >= 1.0:
		overdrive_active = true
		overdrive_started.emit()
	if overdrive_active:
		overdrive_charge -= dt / t.overdrive_duration
		if overdrive_charge <= 0.0:
			overdrive_charge = 0.0
			overdrive_active = false
			overdrive_ended.emit()
	if overdrive_charge < 1.0:
		_was_full = false
	if boost_time > 0.0:
		boost_time -= dt
		if boost_time <= 0.0:
			boost_time = 0.0
			_boost_target = 1.0
			boost_kind = &""
			boost_stage = 0
	# factors jump up and ease down
	if _boost_target >= _boost_mult:
		_boost_mult = _boost_target
	else:
		_boost_mult = move_toward(_boost_mult, _boost_target, t.boost_fade * dt)
	var od_target := t.overdrive_bonus if overdrive_active else 0.0
	if od_target >= _od_bonus:
		_od_bonus = od_target
	else:
		_od_bonus = move_toward(_od_bonus, od_target, t.overdrive_fade * dt)
	boost_factor = _boost_mult + _od_bonus

	# ---- 1-3: steer, grip, engine (ground) or gravity (air) -------------------------------
	var up_old := up_dir
	if grounded:
		_drive(dt, throttle, brake, steer, drift_held, drift_pressed)
	else:
		_fly(dt, steer)
	_prev_steer = steer

	# ---- 4: move and re-project ---------------------------------------------------------
	var s_old := s
	pos += vel * dt
	var pr := track.project(pos, s)
	s = pr.x
	x = pr.y
	h = pr.z
	if _forked:
		s_old = _follow_fork(s_old)
	var fr := track.frame_at(s)
	var right_t := fr.basis.x
	var up_new := fr.basis.y
	var half_w := track.half_width_at(s)

	# carry the heading (and, on the ground, the velocity) onto the new tangent plane
	# with the smallest rotation that takes the old road normal to the new one: this
	# keeps the speed and never yaws the kart, whatever the road does
	heading = _transport(heading, up_old, up_new)
	heading = (heading - up_new * heading.dot(up_new)).normalized()
	if grounded:
		var len0 := vel.length()
		if len0 > 1.0e-6:
			var v := _transport(vel, up_old, up_new)
			v -= up_new * v.dot(up_new)
			var len1 := v.length()
			vel = v * (len0 / len1) if len1 > 1.0e-9 else Vector3.ZERO
	up_dir = up_new

	# ---- 5: rails ---------------------------------------------------------------------------
	# A rail holds a kart that is inside it. Where a rail begins (after a gap, after a
	# stretch with open edges) a kart that is already off the road is on the far side of
	# it: nothing pulls it back, it falls like any other miss.
	var sd := 1 if x > 0.0 else -1
	var railed := h > -t.land_window and track.has_wall(s, sd)
	if not railed:
		_rail_out = false
		_rail_ease = false
	else:
		# the rail's line; flared outward where the rail begins (TrackPath.rail_out_at)
		var flare := track.rail_out_at(s, sd)
		var limit := half_w + flare - t.radius
		if _rail_side != sd:
			# the rail starts here for this kart: which side of it is the kart on?
			_rail_out = absf(x) > maxf(limit, half_w + t.edge_margin) + 0.01
			_rail_ease = not _rail_out and absf(x) > limit + t.rail_snap
			if _forked:
				# A rail that begins after a soft edge is one side of the V at a gore, and
				# it begins with no flare. A kart on the ground there came along the road:
				# it is on this side of the rail however close to the point it is, and
				# whatever of it overlaps the rail's line is eased clear, never moved in
				# one step.
				_soft_start = track.is_soft(s_old, sd)
				if _soft_start:
					if grounded:
						_rail_out = false
					_rail_ease = not _rail_out and absf(x) > limit
		if not _rail_out and absf(x) > limit:
			var pen := absf(x) - limit
			var move := pen
			if _rail_ease:
				# it was well into the rail's line when the rail began (it met the rail's
				# plain end coming the wrong way): eased in, not moved in one step
				move = minf(pen, t.rail_ease_speed * dt)
				if _soft_start:
					# ...and at a gore by no more than a share of its own motion, less what
					# that motion already carries it toward the road: the point of the V
					# turns a kart aside like a flare, at any speed, and a kart that is
					# clearing the rail by itself is left alone
					var own := maxf(-vel.dot(right_t) * float(sd), 0.0)
					move = minf(pen, maxf(minf(t.rail_ease_speed, GORE_EASE_SLOPE * vel.length()) - own, 0.0) * dt)
			var side_dir := right_t * float(sd)
			pos -= side_dir * move
			x -= move * sd
			# the flared part of a rail closes in along the road: its face is turned
			# toward oncoming karts by the same angle
			var out_dir := side_dir
			if flare > 0.0:
				out_dir = (side_dir - fr.basis.z * (TrackPath.RAIL_FLARE_OUT / TrackPath.RAIL_FLARE_LENGTH)).normalized()
			var v_out := vel.dot(out_dir)
			if v_out > 0.0:
				vel -= out_dir * (v_out * (1.0 + t.wall_bounce))
				vel *= 1.0 - t.wall_scrub * clampf(v_out / t.wall_scrub_ref, 0.0, 1.0)
				var nose_out := heading.dot(out_dir)
				if nose_out > 0.0:
					heading = (heading - out_dir * (nose_out * t.wall_align)).normalized()
				if drift_dir != 0 and v_out >= t.wall_drift_cancel:
					_end_drift(false)
				# The rail has turned the kart's motion: a slide carries on from the angle
				# that is there now. Unless that leaves the kart out of shape: further
				# sideways than a slide goes, or with the drift over and its nose still
				# aimed into this rail, so that unwinding would only drive it back in.
				# Then the slide is over and the kart is pointed the way it is going.
				if drift_phase != PHASE_NONE:
					var a := _measured_slide()
					if absf(a) > t.drift_slide_max() or (drift_phase == PHASE_UNWIND and heading.dot(out_dir) > 0.0):
						_knock_out()
					else:
						slide_angle = a
				if v_out >= t.wall_hit_min and _wall_cooldown <= 0.0:
					_wall_cooldown = 0.25
					wall_hit.emit(v_out)
		elif _rail_ease:
			_rail_ease = false
	_rail_side = sd if railed else 0

	# ---- 6-7: ground, landing, falling ---------------------------------------------------------
	var road := track.has_surface(s) and absf(x) <= half_w + t.edge_margin and not _rail_out
	if _forked and grounded and not road and track.has_surface(s):
		# Beyond a soft edge there is no drop: a kart on the ground stays on it (between
		# the point of a gore and the first post of the rails the two roads are a
		# hand's width apart). And one that the point of the V is easing onto this side
		# has not left the road either.
		road = track.is_soft(s, sd) or (_rail_ease and _soft_start)
	var fell := false
	if grounded:
		if road:
			h = 0.0
			pos = fr.origin + right_t * x
		else:
			grounded = false
			air_time = 0.0
			_left_s = s_old
			_left_gap = not track.has_surface(s)
			if _left_gap:
				_gap_s = s
				jumped.emit()
	else:
		air_time += dt
		var v_up := vel.dot(up_new)
		if road and v_up <= 0.0 and h <= 0.0 and h > -t.land_window:
			grounded = true
			air_time = 0.0
			vel -= up_new * v_up
			h = 0.0
			pos = fr.origin + right_t * x
			# the slide goes on from the angle the kart comes down with (out of shape: no slide)
			if drift_phase != PHASE_NONE:
				var a := _measured_slide()
				if absf(a) > t.drift_slide_max():
					_knock_out()
				else:
					slide_angle = a
			landed.emit(-v_up)
		elif h < -t.fall_depth or air_time > t.max_air_time or absf(x) > half_w + t.fall_depth:
			# gone: far below the road, in the air too long, or as far out to the side as
			# that (beside a road that rolls or wraps, h alone does not say how lost a kart is)
			fell = true

	# ---- 8: progress and laps ---------------------------------------------------------------------
	if _forked:
		# counted in main-lap metres, whichever lap the kart is on
		var lap_before := lap_s
		lap_s = s if fork == null else fork.to_main(s)
		progress += lap_track.s_diff(lap_s, lap_before)
	else:
		progress += track.s_diff(s, s_old)
		lap_s = s
	speed = vel.dot(travel_dir())
	slip = vel.dot(heading.cross(up_dir))
	if fell:
		fell_off.emit()
		_do_respawn(_respawn_point())
	_update_lap()
	_xf_cur = _pose()
	_apply_transform(_xf_cur)
	if _switch_fork != null:
		var changed := _switch_fork
		_switch_fork = null
		lap_switched.emit(changed, _switch_to_alt)


# Forks: which lap is the kart on? Called right after it has moved and been projected
# onto `track`, before the rails.
#   On the main lap, in or next to an overlap zone of a fork: the alt lap, if the kart
#   is on its branch there and has more room on it.
#   On an alt lap: the main lap once it is off the branch (past the merge, or back
#   before the split), and inside a zone when it has more room there.
# "More room" is half_width - |x|, by a margin (_more_room) so that a kart on the line
# between the two roads stays where it is.
# A change keeps the world position, velocity and heading and replaces track, fork, s, x
# and h; the points remembered on the old lap move with it and the rail memory is
# cleared, so a rail on the new lap is met as one that begins here. Returns s_old in the
# metres of the lap the kart is now on.
func _follow_fork(s_old: float) -> float:
	var to: TrackPath = null
	var via: TrackFork = null
	var pr := Vector3.ZERO
	if fork == null:
		for f: TrackFork in lap_track.forks:
			if not f.main_in_zone(s):
				continue
			var pa := f.alt.project(pos, f.to_alt(s))
			if f.alt_on_branch(pa.x) and _more_room(f.alt, pa):
				to = f.alt
				via = f
				pr = pa
			break
	elif not fork.alt_on_branch(s):
		to = lap_track
		pr = lap_track.project(pos, fork.to_main(s))
	elif fork.alt_in_zone(s):
		var pm := lap_track.project(pos, fork.to_main(s))
		if _more_room(lap_track, pm):
			to = lap_track
			pr = pm
	if to == null:
		return s_old
	var moved := pr.x - s
	_switch_fork = via if via != null else fork
	_switch_to_alt = via != null
	track = to
	fork = via
	s = pr.x
	x = pr.y
	h = 0.0 if grounded else pr.z
	_left_s = track.wrap_s(_left_s + moved)
	_gap_s = track.wrap_s(_gap_s + moved)
	_rail_side = 0
	_rail_out = false
	_rail_ease = false
	_soft_start = false
	return track.wrap_s(s_old + moved)


# Has the kart, which is at `pr` (s, x, h) on the lap `other`, more room on that road
# than on the one it is on? By SWITCH_HYST; where the two centre lines have only just
# parted (or have all but met) by half their distance, or the first metres of a split
# would belong to neither lap; and by SWITCH_MIN at least, so that the last millimetres
# between the laps decide nothing. That floor does not hold for a kart that is where
# its own lap's rail would stand, beside a soft edge: at a split that is the kart
# running along the trunk's rail, and the rail goes on along the other lap only.
func _more_room(other: TrackPath, pr: Vector3) -> bool:
	if absf(pr.z - h) > SWITCH_HEIGHT:
		return false
	var room := track.half_width_at(s) - absf(x)
	var gain := other.half_width_at(pr.x) - absf(pr.y) - room
	var margin := minf(0.5 * absf(pr.y - x), SWITCH_HYST)
	if room >= tuning.radius or not track.is_soft(s, 1 if x > 0.0 else -1):
		margin = maxf(margin, SWITCH_MIN)
	return gain > margin


func _drive(dt: float, throttle: float, brake: float, steer: float, drift_held: bool, drift_pressed: bool) -> void:
	var t := tuning
	var up := up_dir
	var vf := vel.dot(travel_dir())      # speed along the direction of travel

	# ---- drift: press, hop, landing, charge, release ------------------------------------------
	if drift_pressed and drift_phase != PHASE_HOP and drift_dir == 0 and vf >= 0.0:
		# The hop. From here the kart keeps going where it IS going, while the nose is
		# free to swing: the slide angle is read off the kart, so the direction of travel
		# is the one it has (grip lets it trail the nose a little in a bend). A hop may
		# also start while an earlier slide is still unwinding: that one carries on from
		# the angle it has reached.
		var a0 := slide_angle if drift_phase != PHASE_NONE else _measured_slide()
		if absf(a0) <= t.drift_slide_max():
			slide_angle = a0
			drift_phase = PHASE_HOP
			hop_left = t.hop_time
			hop_dir = 0
		else:
			# not going where it points (it has just come off a rail): the press waits
			# until grip has pulled the kart straight, as it waits for the road in the air
			_drift_press = true
	if drift_phase == PHASE_HOP:
		# The first stick input picks the side; after that the stick is ignored. A stick
		# that is on its way back toward the centre does not count: keys are wound off
		# over a moment, and a kart that has just steered left must not hop left when
		# the right key and the drift button go down together.
		if hop_dir == 0 and absf(steer) >= t.drift_steer_min and absf(steer) >= absf(_prev_steer) - STICK_RETURNING:
			hop_dir = 1 if steer > 0.0 else -1
	elif drift_phase == PHASE_DRIFT:
		if not drift_held:
			_end_drift(true)
		elif vf < t.drift_cancel_speed * top_speed:
			_end_drift(false)
		else:
			var into := steer * drift_dir
			var rate := t.drift_charge_neutral
			if into > 0.0:
				rate += (t.drift_charge_in - t.drift_charge_neutral) * into
			else:
				rate += (t.drift_charge_neutral - t.drift_charge_out) * into
			_drift_charge += rate * dt
			drift_level = t.drift_level_for(_drift_charge)
			var st := mini(int(drift_level), 3)
			while drift_stage < st:
				drift_stage += 1
				drift_stage_changed.emit(drift_stage)

	# ---- steering: turns the nose only -----------------------------------------------------------
	var authority := clampf(absf(vf) / t.steer_full_speed, 0.0, 1.0)
	if drift_phase == PHASE_DRIFT:
		# Always toward the drift side; the stick only chooses how fast, speed does not.
		# The rate starts low and tightens over the first second (drift_bonus is negative
		# at the landing and fades): the kart eases into the drift.
		yaw_rate = drift_dir * t.drift_rate(steer * drift_dir, drift_bonus)
	elif drift_phase == PHASE_HOP and hop_dir != 0:
		# toward the locked side, faster than steering could, but no further than the
		# full slide angle: a kart that is already that far sideways (a drift chained
		# onto the last one) has nowhere left to swing
		var room := maxf(t.drift_slide_target - slide_angle * hop_dir, 0.0)
		yaw_rate = hop_dir * minf(t.hop_yaw_scale * t.steer_rate_at(vf) * authority, room / dt)
	else:
		yaw_rate = steer * t.steer_rate_at(vf) * authority * (1.0 if vf >= 0.0 else -1.0)
		if drift_phase == PHASE_HOP and yaw_rate != 0.0:
			# a hop with no side picked: plain steering turns the nose over the frozen
			# path, but no further off it than the full slide angle either
			var room := maxf(t.drift_slide_target - slide_angle * signf(yaw_rate), 0.0)
			yaw_rate = signf(yaw_rate) * minf(absf(yaw_rate), room / dt)
	if yaw_rate != 0.0:
		heading = heading.rotated(up, -yaw_rate * dt)
		heading = (heading - up * heading.dot(up)).normalized()

	# ---- the slide angle: where the kart goes, against where its nose points ---------------------
	if drift_phase == PHASE_HOP:
		# direction of travel frozen: all of the nose's turn goes into the slide angle
		slide_angle += yaw_rate * dt
		hop_left -= dt
		if hop_left <= 0.0:
			# landing: a drift, or it was just a hop (what the nose gained is unwound)
			hop_left = 0.0
			if drift_held and hop_dir != 0 and vf >= t.drift_min_speed * top_speed:
				drift_dir = hop_dir
				drift_phase = PHASE_DRIFT
				_drift_charge = 0.0
				drift_level = 0.0
				drift_stage = 0
				drift_bonus = t.drift_entry_bonus * clampf(vf / top_speed, 0.0, 1.0)
				drift_started.emit(drift_dir)
			else:
				drift_phase = PHASE_UNWIND if slide_angle != 0.0 else PHASE_NONE
			hop_dir = 0
	elif drift_phase == PHASE_DRIFT:
		# Eases toward the target (from the far side too, through zero, when a chained
		# drift changes sides): quickest at the landing, slower as it arrives, so the kart
		# lands almost straight and goes sideways over the next second instead of snapping
		# to its angle. Never faster than the nose itself is turning: the path can hold
		# straight while the angle builds, it never swings outward. Gently back down if
		# it is above the target.
		var a := slide_angle * drift_dir
		if a < t.drift_slide_target:
			a = minf(a + minf(t.drift_slide_growth(a), absf(yaw_rate)) * dt, t.drift_slide_target)
		else:
			a = maxf(a - t.drift_slide_unwind * dt, t.drift_slide_target)
		slide_angle = a * drift_dir
		drift_bonus *= exp(-t.drift_bonus_decay * dt)
	elif drift_phase == PHASE_UNWIND:
		slide_angle = move_toward(slide_angle, 0.0, t.drift_slide_unwind * dt)
		if slide_angle == 0.0:
			drift_phase = PHASE_NONE

	# ---- grip: pulls the velocity round to the direction of travel, keeping (most of) its size ---
	# Normally that is the nose. While hopping, drifting or unwinding it is the nose turned
	# outward by the slide angle, followed stiffly: the slide is steered, not skidded.
	var tdir := travel_dir()
	var side := tdir.cross(up)
	vf = vel.dot(tdir)
	var vs := vel.dot(side)
	var sp0 := sqrt(vf * vf + vs * vs)
	# (after a slide the stiffness eases back to plain grip over FOLLOW_EASE seconds, by
	# its time constant: switched in one tick, a kart still steering as its slide runs
	# out would stop turning for a moment while the grip lag built up from nothing)
	if drift_phase != PHASE_NONE:
		_follow = maxf(t.drift_follow, t.grip)
	elif _follow > t.grip:
		_follow = 1.0 / minf(1.0 / _follow + (1.0 / t.grip - 1.0 / maxf(t.drift_follow, t.grip)) * dt / FOLLOW_EASE, 1.0 / t.grip)
	else:
		_follow = t.grip
	var vs1 := vs * exp(-_follow * dt)
	if sp0 > 0.01:
		var keep := 1.0 - t.turn_scrub
		keep *= smoothstep(0.3, 0.8, absf(vf) / sp0)
		var vf_full := sqrt(maxf(sp0 * sp0 - vs1 * vs1, 0.0)) * (1.0 if vf >= 0.0 else -1.0)
		vf = lerpf(vf, vf_full, keep)
	vs = vs1

	# ---- engine, brake, drag: act along the direction of travel ----------------------------------
	var top := top_speed * boost_factor
	if brake > 0.01:
		if vf > 0.3:
			vf = maxf(vf - t.brake_decel * brake * dt, 0.0)
		else:
			var v_rev := -t.reverse_speed * brake
			if vf > v_rev:
				vf = maxf(vf - t.reverse_accel * dt, v_rev)
			else:
				vf = minf(vf + t.coast_decel * dt, v_rev)
	elif throttle > 0.01:
		var target := top * throttle
		if vf < 0.0:
			vf = minf(vf + t.brake_decel * dt, 0.0)
		elif vf < target:
			var a := t.accel
			if overdrive_active:
				a *= t.overdrive_accel_mult
			if boost_time > 0.0:
				a = maxf(a, t.boost_accel)
			var share := clampf((target - vf) / (t.accel_taper * top), t.accel_floor, 1.0)
			vf = minf(vf + a * share * dt, target)
		else:
			vf = maxf(vf - (t.overspeed_decel + (vf - target) * t.overspeed_rate) * dt, target)
	else:
		vf = move_toward(vf, 0.0, (t.coast_decel + absf(vf) * t.coast_drag) * dt)
	if control_locked:
		vf = 0.0
		vs = 0.0
	vel = tdir * vf + side * vs


func _fly(dt: float, steer: float) -> void:
	var t := tuning
	var up := up_dir
	# plain gravity toward the road; a kart that has got well above it (a boosted
	# launch off a crest) is pulled harder the higher it is, so it comes back down
	var pull := t.gravity * (1.0 + maxf(h - t.gravity_rise_from, 0.0) * t.gravity_rise)
	vel -= up * (pull * dt)
	# a kart in a slide keeps its attitude in the air: the stick has no say over the nose
	# in a hop, a drift cannot be steered against, and all three carry on at touchdown
	# from the angle they left the ground with. The hop's clock runs on; what its
	# landing turns into is decided on the road.
	yaw_rate = steer * t.air_steer_rate if drift_phase == PHASE_NONE else 0.0
	if drift_phase == PHASE_HOP:
		hop_left = maxf(hop_left - dt, 1.0e-4)
	if yaw_rate != 0.0:
		heading = heading.rotated(up, -yaw_rate * dt)
		heading = (heading - up * heading.dot(up)).normalized()
	# a little air control: the sideways part eases toward the direction of travel (the
	# nose, or in a slide the nose turned outward by the slide angle, which holds in the air)
	var tdir := travel_dir()
	var side := tdir.cross(up)
	var v_up := vel.dot(up)
	var vf := vel.dot(tdir)
	var vs := vel.dot(side)
	var sp0 := sqrt(vf * vf + vs * vs)
	var vs1 := vs * exp(-t.air_grip * dt)
	if sp0 > 0.01 and absf(vf) > absf(vs):
		vf = sqrt(maxf(sp0 * sp0 - vs1 * vs1, 0.0)) * (1.0 if vf >= 0.0 else -1.0)
	vel = tdir * vf + side * vs1 + up * v_up


# Ends the drift: the boost of the stage reached (cash_in), or nothing (cancelled). The
# nose does not move; the slide angle unwinds from where it is.
func _end_drift(cash_in: bool) -> void:
	var st := drift_stage if cash_in else 0
	drift_dir = 0
	drift_stage = 0
	drift_level = 0.0
	_drift_charge = 0.0
	drift_bonus = 0.0
	drift_phase = PHASE_UNWIND if slide_angle != 0.0 else PHASE_NONE
	if st >= 1:
		_start_boost(KIND_DRIFT, st, tuning.drift_boost_factor[st - 1], tuning.drift_boost_time[st - 1])
	drift_ended.emit(st)


# Out of shape (a rail, a landing: see tick): whatever slide the kart was in is over, a
# drift without a boost, and the nose is pointed the way the kart is now going, so that
# it drives on from there under plain grip. The direction of travel does not move.
func _knock_out() -> void:
	if drift_dir != 0:
		_end_drift(false)
	drift_phase = PHASE_NONE
	slide_angle = 0.0
	hop_dir = 0
	hop_left = 0.0
	_follow = tuning.grip
	var flat := vel - up_dir * vel.dot(up_dir)
	if flat.length_squared() >= 1.0:
		heading = flat.normalized()


# The slide angle as it really is: the nose against the kart's own motion in the road
# plane. Read when a hop starts and after a rail or a landing has changed that motion.
func _measured_slide() -> float:
	var flat := vel - up_dir * vel.dot(up_dir)
	if flat.length_squared() < 1.0:
		return slide_angle
	return flat.signed_angle_to(heading, -up_dir)


# Drift, pad and start boosts share one slot: the strongest factor wins and the timer
# is refreshed. Overdrive is a separate bonus on top.
func _start_boost(kind: StringName, stage: int, factor: float, duration: float) -> void:
	if boost_time <= 0.0 or factor >= _boost_target:
		_boost_target = factor
		boost_kind = kind
		boost_stage = stage
	boost_time = maxf(boost_time, duration)
	if _boost_target > _boost_mult:
		_boost_mult = _boost_target
	boost_factor = _boost_mult + _od_bonus
	boost_started.emit(kind, stage)


# Rotates v by the smallest rotation that takes unit vector a to unit vector b.
static func _transport(v: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var c := a.cross(b)
	var d := a.dot(b)
	if d < -0.999:
		return v
	var cv := c.cross(v)
	return v + cv + c.cross(cv) / (1.0 + d)


# ---------------------------------------------------------------------------
# respawn
# ---------------------------------------------------------------------------

# Where a kart that fell goes: past the gap it fell into (whichever way it went in), or
# a little before the point where it slid off an edge.
func _respawn_point() -> float:
	if _left_gap:
		return _road_near(_gap_s)
	return _road_near(_left_s - tuning.respawn_edge_back)


# q itself when there is road under it and for the next 3 m. Otherwise q is in a gap or
# on its lip: then tuning.respawn_gap_ahead past the far edge of that gap. The search is
# bounded, so the answer is never far down the lap.
func _road_near(q: float) -> float:
	var step := track.ds * 0.5
	var budget := int(tuning.respawn_search / step)
	while budget > 0 and not (track.has_surface(q) and track.has_surface(q + 3.0)):
		while budget > 0 and track.has_surface(q):
			q += step
			budget -= 1
		while budget > 0 and not track.has_surface(q):
			q += step
			budget -= 1
		q += tuning.respawn_gap_ahead
	return track.wrap_s(q)


func _do_respawn(s_new: float) -> void:
	var s_before := s
	if fork != null and not fork.alt_on_branch(s_new):
		# the place is on the shared road: there the kart is on the main lap
		s_new = fork.to_main(s_new)
		track = lap_track
		fork = null
	_place(s_new, 0.0)
	if _forked:
		var lap_before := lap_s
		lap_s = s if fork == null else fork.to_main(s)
		progress += lap_track.s_diff(lap_s, lap_before)
	else:
		progress += track.s_diff(s, s_before)
		lap_s = s
	respawning = true
	_respawn_left = tuning.respawn_time
	_update_lap()
	respawned.emit()


# ---------------------------------------------------------------------------
# laps
# ---------------------------------------------------------------------------

# lap follows progress (it steps back if the kart reverses over the line); each lap is
# timed once, the first time its end is reached. Lap 1 is timed from the moment the
# controls unlock, so the lap times add up to the race time.
func _update_lap() -> void:
	var n := int(floor(progress / lap_track.length))
	lap = maxi(n + 1, 0)
	while n > _laps_done:
		_laps_done += 1
		var lt := race_clock - _lap_start_clock
		_lap_start_clock = race_clock
		lap_times.append(lt)
		lap_completed.emit(_laps_done, lt)


# ---------------------------------------------------------------------------
# node callbacks
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not auto_tick or track == null:
		return
	if driver != null:
		driver.call(&"update", delta)
	tick(delta)


func _process(delta: float) -> void:
	if track == null:
		return
	var f := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	_apply_transform(_xf_prev.interpolate_with(_xf_cur, f))
	update_visuals(delta)


## Animates the model and the effects from the current state. _process calls it every
## frame; tests call it directly.
func update_visuals(delta: float) -> void:
	if model != null:
		model.animate(self, delta)
	if fx != null:
		fx.animate(self, delta)
