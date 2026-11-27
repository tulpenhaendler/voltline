class_name KartTuning
extends Resource
## Every number the kart uses (DESIGN.md section 6). One instance per kart, so a test or
## the race can change a value on one kart without touching the others.
##
## Units: metres, seconds, radians. "Fixed" marks values the design pins down.

# --- engine -----------------------------------------------------------------------
@export var top_speed: float = 40.0          ## m/s, unboosted
@export var reverse_speed: float = 12.0      ## m/s
@export var accel: float = 13.2              ## m/s^2 at full throttle well below top speed
@export var accel_taper: float = 0.25        ## acceleration fades over the last 25 % of the target speed
@export var accel_floor: float = 0.08        ## ...but never below this share, so top speed is reached, not approached
@export var brake_decel: float = 38.0        ## m/s^2
@export var reverse_accel: float = 16.0      ## m/s^2
@export var coast_decel: float = 4.0         ## m/s^2 with no throttle...
@export var coast_drag: float = 0.15         ## ...plus this much per m/s
@export var overspeed_rate: float = 2.2      ## 1/s: how fast speed above the current top speed bleeds off
@export var overspeed_decel: float = 1.0     ## m/s^2 on top of that, so it really arrives

# --- steering and grip --------------------------------------------------------------
@export var steer_rate_low: float = 1.7      ## rad/s at walking pace
@export var steer_rate_high: float = 1.0     ## rad/s at top speed and above
@export var steer_full_speed: float = 6.0    ## m/s at which steering reaches full authority (no spinning on the spot)
@export var grip: float = 11.0               ## 1/s: how fast side slip is pulled back in line
@export var turn_scrub: float = 0.08         ## share of the slip energy lost while gripping (0 = turning is free)

# --- air ------------------------------------------------------------------------------
@export var gravity: float = 38.0            ## m/s^2 along -up while airborne
@export var gravity_rise_from: float = 2.5   ## above this height the pull toward the road grows...
@export var gravity_rise: float = 0.3        ## ...by this share of gravity per metre (0 = off): reels in a kart that overshoots a crest
@export var air_steer_rate: float = 0.5      ## rad/s
@export var air_grip: float = 0.6            ## 1/s
@export var land_window: float = 1.5         ## a falling kart this far below the road still lands on it
@export var fall_depth: float = 14.0         ## below this (m under the road) the kart respawns
@export var max_air_time: float = 3.0        ## s

# --- body, rails ------------------------------------------------------------------------
@export var radius: float = 1.1              ## collision radius
@export var edge_margin: float = 0.35        ## how far the kart centre may hang over an edge with no rail
@export var wall_bounce: float = 0.35        ## restitution of the sideways speed
@export var wall_scrub: float = 0.20         ## share of speed lost in a hard hit
@export var wall_scrub_ref: float = 14.0     ## sideways m/s that counts as a hard hit
@export var wall_align: float = 0.5          ## share of the nose-into-rail angle removed per hit
@export var wall_hit_min: float = 2.0        ## sideways m/s before wall_hit is emitted
@export var wall_drift_cancel: float = 0.0   ## sideways m/s into a rail that ends a drift, charge lost. 0 = any touch
@export var bump_drift_cancel: float = 1.0   ## m/s of knock from another kart that ends a drift, charge lost (rubbing along is less)
@export var rail_snap: float = 0.5           ## a kart further than this into a rail's line when the rail begins is eased in...
@export var rail_ease_speed: float = 8.0     ## ...at this many m/s, instead of being moved there in one tick

# --- drift --------------------------------------------------------------------------------
# A drift shapes the PATH, in four steps (DESIGN.md section 6). Press: a hop, during
# which the kart keeps going where it was going while its nose swings to the chosen side.
# Landing: the slide angle (nose against direction of travel) grows to its target; the
# path is still straight, or a touch outward. Then the arc: the path is the nose turned
# outward by the slide angle, and the stick only widens or tightens it. Release: the
# nose stays, the slide angle runs back to zero and the path comes round to the nose.
@export var hop_time: float = 0.22           ## s the hop lasts (path frozen). Up = the drift bites later; down = sooner
@export var hop_yaw_scale: float = 0.5       ## nose turn during the hop, as a multiple of normal full-lock steering. Small: the kart lands almost straight (about 6 deg in) and the angle builds from there. Up = more angle at the landing
@export var drift_min_speed: float = 0.55    ## share of top speed needed at landing for the hop to become a drift (Mario Kart Wii: 0.55)
@export var drift_cancel_speed: float = 0.55 ## a drift ends, charge lost, below this share of top speed (not above drift_min_speed)
@export var drift_steer_min: float = 0.05    ## stick needed during the hop to pick the drift side: any stick outside the pad's dead zone (it steers the kart from there, so it must pick the side from there too)
@export var drift_slide_target: float = 0.56    ## rad (32 deg): how far the nose ends up pointing inside the path in a drift. Up = more sideways when the drift has built
@export var drift_slide_rate: float = 2.0    ## rad/s: the fastest the slide angle may grow (it also never grows faster than the nose is turning, so the path never swings outward)
@export var drift_slide_ease: float = 4.0    ## 1/s: the slide angle closes this share of what is missing every second, so it builds quickly at first and settles over about a second. Up = the angle is there sooner (the old snap was about 17); down = builds more slowly
@export var drift_slide_unwind: float = 0.84 ## rad/s the slide angle runs back after release. Up = the path comes round to the nose faster (0.94 s from 45 deg as it is)
@export var drift_slide_slack: float = 0.2618  ## rad (15 deg): how far beyond drift_slide_target a rail or a landing may leave the kart and still be in its slide. Further than that it is knocked out: no boost, nose pointed the way it is going. Not a feel number
@export var drift_follow: float = 40.0       ## 1/s: how stiffly the direction of travel follows "nose turned outward by the slide angle" while hopping, drifting and unwinding. Down = softer, laggier; grip (11) would feel like ice
@export var drift_yaw: float = 1.6           ## rad/s the nose (and so the path) turns in a steady drift with the stick fully in. Up = turns tighter, down = wider (radius = speed / this: 25 m at top speed)
@export var drift_out_share: float = 0.2     ## share of drift_yaw left with the stick fully out; neutral is halfway between this and 1. Up = the widest drift is tighter (0.2 to 0.35)
@export var drift_entry_bonus: float = -0.4  ## turn rate at the landing against the steady rate (times speed / top speed). NEGATIVE = the drift starts gentle and tightens: -0.4 starts at 60 % of drift_yaw, about what plain steering does. 0 = full rate at once, positive = sharpest at the start
@export var drift_bonus_decay: float = 3.2   ## 1/s that entry difference fades at (half of it is gone after 0.69 / this = 0.22 s). Down = the drift takes longer to tighten
# Charge builds from the landing on, per second of drift, faster with the stick in. What
# Coilspire's corners allow (kart/tools/drift_corners.gd hand=1), driven by hand: the
# short bends of the AC Wave 0.2 to 0.9, its long ones 0.9 to 1.4, the hairpin and the
# Undercurrent 2.5 to 3.0, the Capacitor Curve 2.9 to 3.3. The computer drivers, who let
# go early where the road bends back, get 2.1 to 2.5 out of the three long corners.
#   SPARK   a real drift of about a second: 0.64 s with the stick in, 0.9 s neutral,
#           1.3 s out. In reach in the long bends of the AC Wave, not in its short ones.
#           It must cost more than its boost lasts (0.7 s): at 0.5 a chain of short
#           drifts down a straight kept the boost alive and took 400 m in 8.5 s against
#           10.0 s for driving straight (tests/test_kart_drift_exploit.gd); at 0.9 the
#           best such chain gains 0.3 s and needs the rails to do it.
#   SURGE   half a long corner, or a long bend of the AC Wave held to its end.
#   PLASMA  most of the hairpin or of a long sweeper, and nothing else.
# Lower = that stage comes sooner.
@export var drift_thresholds: Array[float] = [0.9, 1.3, 2.0]    ## charge needed for stage 1 / 2 / 3 (fixed: 3 stages)
@export var drift_charge_out: float = 0.7    ## charge per second steering out of the drift
@export var drift_charge_neutral: float = 1.0
@export var drift_charge_in: float = 1.4     ## charge per second steering into the drift
@export var drift_boost_factor: Array[float] = [1.25, 1.30, 1.36]    ## SPARK / SURGE / PLASMA
@export var drift_boost_time: Array[float] = [0.7, 1.3, 2.0]

# --- other boosts -----------------------------------------------------------------------------
@export var pad_boost_factor: float = 1.30
@export var pad_boost_time: float = 1.0
@export var start_boost_factor: float = 1.25
@export var start_boost_time: float = 0.6
@export var start_boost_window: float = 0.45 ## throttle must go down this long (or less) before GO
@export var boost_accel: float = 32.0        ## m/s^2 while a drift / pad boost is running: the kick
@export var boost_fade: float = 0.5          ## multiplier units per second the factor eases down after a boost

# --- overdrive (fixed) --------------------------------------------------------------------------
@export var battery_cell: float = 0.15
@export var battery_power_cell: float = 0.30
@export var overdrive_bonus: float = 0.55    ## added to the top-speed multiplier
@export var overdrive_duration: float = 5.0  ## full meter to empty
@export var overdrive_accel_mult: float = 2.0
@export var overdrive_fade: float = 0.6      ## multiplier units per second the bonus eases down afterwards

# --- respawn ---------------------------------------------------------------------------------------
@export var respawn_time: float = 1.2
@export var respawn_gap_ahead: float = 6.0   ## past the first road after a missed jump
@export var respawn_edge_back: float = 6.0   ## before the point where the kart slid off an edge
@export var respawn_search: float = 80.0     ## how far ahead a respawn may look for the far side of a gap


const SLIDE_SETTLE := 0.06           ## rad/s: the slowest the slide angle closes on its target (the last 2 degrees)


## Charge (seconds at neutral steer) -> continuous level 0..3.
func drift_level_for(charge: float) -> float:
	var prev := 0.0
	for i in drift_thresholds.size():
		var th: float = drift_thresholds[i]
		if charge < th:
			return float(i) + (charge - prev) / maxf(th - prev, 1.0e-6)
		prev = th
	return float(drift_thresholds.size())


## The most sideways a kart can be and still be in a slide (see drift_slide_slack).
func drift_slide_max() -> float:
	return drift_slide_target + drift_slide_slack


## Steering rate without drift at a given forward speed.
func steer_rate_at(forward_speed: float) -> float:
	return lerpf(steer_rate_low, steer_rate_high, clampf(absf(forward_speed) / top_speed, 0.0, 1.0))


## Nose turn rate in a drift (rad/s toward the drift side). `into` is the stick toward
## the drift side, -1..1; `bonus` the entry bonus still left (Kart.drift_bonus).
func drift_rate(into: float, bonus: float = 0.0) -> float:
	return drift_yaw * (1.0 + bonus) * lerpf(drift_out_share, 1.0, (clampf(into, -1.0, 1.0) + 1.0) * 0.5)


## The stick position toward the drift side (-1..1, clamped) that turns the nose at
## `rate` rad/s: the inverse of drift_rate().
func drift_stick_for(rate: float, bonus: float = 0.0) -> float:
	var share := rate / maxf(drift_yaw * (1.0 + bonus), 1.0e-6)
	return clampf(2.0 * (share - drift_out_share) / maxf(1.0 - drift_out_share, 1.0e-6) - 1.0, -1.0, 1.0)


## Seconds from the drift button to the moment the path starts to turn in (the hop, then
## the slide angle growing from what the nose gained in the hop to its target).
## `slide_toward` is the slide angle already there, counted toward the new drift's side
## (negative: still sliding the other way, which takes longer to turn round).
func drift_entry_time(_forward_speed: float, slide_toward: float = 0.0) -> float:
	# the hop, any slide the other way turned round first, then half of the build-up
	var back := maxf(-slide_toward, 0.0) / maxf(drift_slide_rate, 1.0e-6)
	return hop_time + back + 0.69 / maxf(drift_slide_ease, 1.0e-6)


## How fast (rad/s) the slide angle grows from `slide_toward` (the angle it has, counted
## toward the drift side) on its way to drift_slide_target: a share of what is missing,
## capped. The kart also never lets it grow faster than the nose is turning.
func drift_slide_growth(slide_toward: float) -> float:
	var gap := drift_slide_target - slide_toward
	if gap <= 0.0:
		return 0.0
	# (never slower than SLIDE_SETTLE, so that it arrives instead of creeping up for ever)
	return minf(maxf(gap * drift_slide_ease, SLIDE_SETTLE), drift_slide_rate)
