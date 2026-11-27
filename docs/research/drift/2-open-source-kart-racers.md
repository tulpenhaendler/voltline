# Drift research: Open-source kart racers and public kart controllers

Research report from 26 November 2026, written before the drift rework. Figures marked as calculated were derived from the quoted rules, not measured in a running game. "Our kart" and "now" refer to the drift model that existed before the rework.

## Mechanism

None of this is Nintendo code. These are five open implementations that copy the Mario Kart feel, read line by line. Frame counts are converted with each project's own tick rate. "Normal lock" means the heading turn rate at full stick, no drift, at racing speed.

A. SuperTuxKart (physics 120 Hz, medium kart, top speed 25 m/s, normal lock about 1.45 rad/s from the 17.25 m radius at 25 m/s)
1. Before any drift, the stick is already rate-limited: 0 to full lock takes about 0.225 s (0.17 s per unit below half lock, 0.28 s per unit above), back to centre 0.1 s (player_controller.cpp, kart_characteristics.xml).
2. Press skid while steering above 10 m/s (40 percent of top speed): state goes to SKID_ACCUMULATE at once. A hop starts, but it is graphics only (graphical-jump-time 0.4 s, physical-jump-time 0). No new skid can start for 0.4 s.
3. From that tick the stick no longer maps to -1..1 of the steering angle but to 0.2..0.8 toward the skid side (reduce-turn-min/max). So the physical path turns at 0.2x (stick out), 0.5x (neutral) or 0.8x (stick in) of normal lock: slower than normal full lock, never straight.
4. In parallel a visual-only nose rotation grows linearly for 0.7 s (visual-time) up to 1.25 x the steering fraction: 14 degrees (out), 36 degrees (neutral), 57 degrees (in). The physics body is not rotated; wheel sliding is disabled globally (friction slip 10000000). The camera follows the visual nose (camera-follow-skid true).
5. A "skid factor" ramps from 1.0 to 2.5 in about 0.71 s (+2.1 per second) and decays x0.95 per tick. In current master it only feeds the camera side offset and particle rate; it is not applied to steering (I grepped the whole src tree).
6. Skid time counts up in real time (stick position does not matter). Bonus level 1 after 1.0 s, level 2 after 3.0 s. Master has two levels, not three.
7. Release: the chassis is physically rotated by the current visual angle, spread over min(skid time, 0.7 s); the visual angle counts down to zero over the same time, so the picture does not jump. Bonus: +4.5 m/s top speed (+18 percent) for 3.0 s or +6.5 m/s (+26 percent) for 4.0 s, half of that added to speed at once, 1.0 s fade.

B. Unity Karting Microgame ArcadeKart.cs (50 Hz fixed step)
1. Normal: turningPower = stick x Steer. The heading's angular velocity moves toward turningPower x 0.4 rad/s at no more than 20 rad/s per second. The velocity vector is rotated separately each tick by turningPower x 25 x grip degrees per second, so with grip near 1 heading and velocity turn together.
2. Drift starts when brake is pressed while moving forward above a speed share (script default 50 percent). There is no hop, no charge, no boost.
3. At that tick m_DriftTurningPower = turningPower + sign x DriftAdditionalSteer and grip switches to DriftGrip. Script defaults (Steer 5, +5, grip 0.95 to 0.4): heading target doubles from 2.0 to 4.0 rad/s, velocity rotation falls to 1.75 rad/s, so the nose out-turns the path by 2.25 rad/s. Base prefab (Steer 3, +2): 1.2 to 2.0 rad/s (1.67x). Shipped player prefab (Steer 4, +0, grip 0.97 to 0.85): heading stays at 1.6 rad/s (1.0x), path turns at 1.48 rad/s (0.88x). Unity's own shipped tuning removed the extra steer entirely.
4. During the drift the stick does not set the turn rate, it pushes it: turn power changes by DriftControl units per second (10 default, 16 shipped), clamped to plus or minus (Steer + additional). With no stick it decays to zero at DriftDampening units per second (10 default, 8 shipped). Shipped kart: full drift to straight in 0.25 s of counter-steer, 0.5 s hands-off.
5. Drift ends by itself when brake is released, the nose is within MinAngleToFinishDrift of the travel direction, and there is no stick (or speed is low).

C. SRB2Kart (35 tics per second; angle units 65536 per turn per tic; normal lock at top speed about 513 units = 1.72 rad/s for a mid kart) and Ring Racers
1. Normal steering on keyboard has a two-stage ramp: quarter rate for the first 6 tics (0.17 s), then full. Ring Racers replaces this with eased steering for every device: 266 of 800 units per tic, about 3 tics (0.09 s) to full lock, instant when crossing zero.
2. Press drift while steering above minspeed: k_drift is set to 1 and counts up one per tic to 5. Everything about the drift is proportional to k_drift, so it arrives as 40, 60, 80, 100 percent over 4 tics (0.114 s).
3. Turn rate while drifting = basedrift + driftangle x stick, both times k_drift/5. Mid weight: 359 plus or minus 182 units, so 177 (stick out), 359 (neutral), 541 (stick in) = 0.59 / 1.21 / 1.82 rad/s = 0.35x / 0.70x / 1.05x normal lock. Lightest: 0.33x / 0.78x / 1.23x. Heaviest: 0.36x / 0.61x / 0.86x. The stick-out value is 177 for every weight; the kart cannot go straight.
4. The slide: engine thrust is aimed 9 degrees x k_drift (45 degrees at full drift) to the outside of the nose (p_user.c). Momentum is multiplied by 0.96 every tic and thrust re-added, so the travel direction chases the thrust direction slowly (my estimate: time constant about 0.7 s). The source comment: "Drifting is actually straffing + automatic turning."
5. Charge per tic: 24 neutral, 32 stick fully in, 14 stick fully out. Thresholds for a mid kart 944 / 1888 / 3776: 1.12 / 2.25 / 4.50 s neutral, 0.84 / 1.69 / 3.37 s stick in, 1.93 / 3.85 / 7.71 s stick out.
6. Release: k_drift counts back down one per tic; during those tics the nose is kicked back out by 266 x k_drift units per tic (about 15 to 22 degrees in total). Ring Racers eases this kick into normal steering with an InSine curve. Boost: +25 percent top speed, 5x acceleration, for 20 / 50 / 125 tics (0.57 / 1.43 / 3.57 s).

D. Powerslide Kart Physics (Unity, 100 Hz, Default presets: top speed 40 m/s, normal lock 70 degrees per second = 1.22 rad/s above 30 m/s)
1. Press drift: the kart hops (jump thrust for 0.1 s). The flag drifting is set, but the drift direction is only chosen once the kart is grounded again with the jump finished. During the hop steering is ordinary and the body is pre-yawed toward the stick by up to 0.2 rad (11 degrees).
2. On landing: driftDir = sign of stick; turn target becomes normal lock x lerp(minDriftAngle, maxDriftAngle, stick): Default 0.4x / 0.95x / 1.5x, Sharp 0.7x / 1.2x / 1.7x, Wide 0.3x / 0.6x / 0.9x. With the default steerRate the switch is immediate.
3. Side friction is not reduced (lateral speed still decays at 10 per second). Instead a "drift swing" pushes the kart sideways toward the outside: 100 x driftSwingForce x remaining time, i.e. 24 m/s2 fading linearly to zero over 0.3 s (Default preset).
4. The body yaws visually to 0.5 x the same lerp in radians (11 / 27 / 43 degrees), eased at 10 percent per 100 Hz tick (time constant about 0.1 s).
5. Auto boost: a stage every 1.5 s of drift regardless of stick (max 3). Release adds stages x 1.5 s of boost reserve: +10 m/s on 40 (+25 percent) while reserve lasts, plus an instant push of 1 / 2 / 3 m/s.

E. GodotUmaKart (Godot 4, script defaults, top speed 25, normal lock 80 degrees per second, turn rate limited to 800 degrees per second squared)
1. Press brake while accelerating: 0.15 s hop. During the hop the turn target is boosted up to 1.5x and the drift side is taken from the current turn. The drift only begins when the hop lands.
2. In drift the stick maps to 0.5x (out) / 0.85x (neutral) / 1.2x (in) of normal lock.
3. "Outside drift" karts: the travel direction is offset from the nose by an angle that moves toward 45 degrees at 2 rad/s (0.39 s), and back at 1.5 rad/s after the drift. Grip itself is not reduced.
4. One-tier charge, filled in 0.91 s (stick in), 1.21 s (neutral) or 1.82 s (stick out).

F. Ishaan35 Unity Mario Kart 8 look-alike (hobby): at the hop the turn strength is reset to 5 and eased back to its normal value at 3 per second (time constant about 0.33 s); drift multiplier 2.1 (stick in) or 0.5 (stick out); body child yaws to 20 degrees at 8 per second; boost tiers at 1.5 / 4 / 7 s of drift giving 0.75 / 1.5 / 2.5 s of boost.

G. Disney Speedstorm (developer diary, design level): hold drift while turning; "the player has control over tightening or loosening the curved path"; "The tighter the drift, the more speed a kart loses"; boost "activates after around 1.5 seconds of continuous drifting".

What they have in common
- At neutral stick the drift turns at or below normal full lock (0.5x to 1.0x). Stick fully in is 0.8x to 1.5x (1.7x in one preset; 2.0x only in Unity's unshipped script default and Mix and Jam). Stick fully out is 0.2x to 0.5x. Ours is 0.7x / 1.45x / 2.2x, sharper than every one of them.
- Nothing arrives in one step. There is always a lead-in of 0.1 to 0.7 s: a ramped drift variable (SRB2Kart 0.11 s), a rate limit (Unity 20 rad/s2, GodotUmaKart 800 deg/s2), an exponential ease (Mix and Jam 4 per second, Ishaan35 3 per second), a hop that must land first (Powerslide, GodotUmaKart 0.15 s), or a slow visual ramp (SuperTuxKart 0.7 s).
- The drama comes from the body angle and the slide, not from a tighter path. The body angle is a separate visual quantity (11 to 57 degrees) and is the most visibly eased part.
- The slide is made by one device at a time: visual angle only (SuperTuxKart), an eased travel-direction offset (SRB2Kart, GodotUmaKart), a fading outward kick (Powerslide), or a mild grip cut (Unity shipped: 0.97 to 0.85). None combines a large yaw jump with a large instant grip cut, which is what we do.
- Counter-steer widens the arc but cannot straighten it in four of five (minimum 0.2x to 0.5x). Only Unity's integrating model (and Mix and Jam's remap to 0) reach straight.

## Easing into the drift

What is gradual and what is instant at drift start, per source.

SuperTuxKart
- Gradual: visual nose angle, linear over 0.7 s. Code: m_visual_rotation = kp->getSkidVisual() * steer_result * skid_time_float / kp->getSkidVisualTime(), then held at getSkidVisual() * steer_result. Hop height follows a parabola over 0.4 s. Skid factor (camera only) +2.1 per second up to 2.5.
- Already eased before the drift: the stick itself, steer += dt / time-full-steer (about 0.225 s to full lock).
- Instant: the remap of the stick to 0.2..0.8 of the steering angle. Because that is below 1.0, a kart at full lock turns less sharply at the moment the skid starts (1.0x drops to 0.8x).

SRB2Kart / Ring Racers
- Gradual: k_drift counts 1 to 5, one per tic; turn value and the 45 degree thrust offset are both multiplied by it, so 40 / 60 / 80 / 100 percent over 4 tics = 0.114 s, linear. Code: basedrift = 83*k_drift - (driftweight - 14)*k_drift/5; movepushangle = angle - (ANGLE_45/5)*k_drift.
- Gradual, longer: the travel direction. Momentum x 0.96 per tic plus thrust gives a first-order lag of about 0.7 s (my calculation: 1 / (0.04 x 35)). This applies to all driving, not only drifts.
- Ring Racers adds eased steering input (266 of 800 per tic) and a drawn body angle of +9 degrees per k_drift step (45 degrees in 5 tics = 0.14 s).
- Instant: drift state itself and the charge counter.

Unity Karting Microgame
- Gradual: heading angular velocity, Mathf.MoveTowards(angularVel.y, turningPower * 0.4, dt * 20): at most 20 rad/s per second, so +2 rad/s takes 0.1 s. During the drift the stick integrates the turn power at DriftControl units per second rather than setting it.
- Instant: the jump of the turn power target (turningPower + sign * DriftAdditionalSteer) and the grip switch to DriftGrip. In the shipped player prefab the additional steer is 0, so there is no jump at all.

Powerslide Kart Physics
- Delay instead of ease: the drift direction is only assigned when the hop has landed (if (grounded && jumpTime == 0 && driftDir == 0)). Hop air time not established.
- Gradual: outward swing force fading linearly over 0.3 s (0.2 to 0.5 s across presets); visual body yaw lerped 10 percent per 10 ms tick (about 0.1 s time constant, 90 percent in about 0.22 s); body pre-yaw during the hop.
- Instant with default settings: the turn rate target (steerRate 1.0 makes the Lerp factor 1.0 at 100 Hz).

GodotUmaKart
- Delay: drift starts only when the 0.15 s hop lands.
- Gradual: turn speed, move_toward(turn_speed, turn_target, 800 * delta) (80 to 96 degrees per second takes 0.02 s; 0 to 96 takes 0.12 s); slide offset angle, move_toward(drift_offset, 45 degrees, delta * 2) = 0.39 s linear.

Ishaan35 look-alike
- Gradual: turn strength reset to 5 at the hop, then rotate_strength = Lerp(rotate_strength, desired_rotate_strength, 3 * dt) (time constant about 0.33 s, about 95 percent after 1 s). Body yaw to 20 degrees at 8 per second.

Mix and Jam (already read, for comparison): currentRotate = Lerp(currentRotate, rotate, dt * 4), time constant 0.25 s.

Our kart, for contrast (project code plus my own 120 Hz simulation of the model at a steady 40 m/s, stick held in; simplified: constant speed, no scrub): the heading rate steps from 1.0 to 2.2 rad/s inside one 1/120 s tick (144 rad/s2) and grip drops from 11 to 3.4 in the same tick. Result: the nose has turned 63 degrees after 0.5 s while the path has turned 39 degrees, and the path's own turn rate first dips from 1.0 to about 0.6 rad/s before climbing to 2.2. So the kart briefly runs wide while the nose whips in. No reference does this.

## Steering during the drift

Ratio of drift heading rate to normal full-lock rate at racing speed (stick fully out / neutral / fully in):
- SuperTuxKart: 0.2 / 0.5 / 0.8 (0.29 / 0.72 / 1.16 rad/s against 1.45 at 25 m/s; radius 86 / 34.5 / 21.6 m against 17.25 m). Linear in stick. Must keep turning. The 14 to 57 degree visual nose angle is cashed in as a real rotation on release, so a 1.5 s full-in skid nets about 1.26x normal lock overall (my calculation).
- SRB2Kart, mid kart: 0.35 / 0.70 / 1.05 (177 / 359 / 541 units against about 513). Lightest 0.33 / 0.78 / 1.23, heaviest 0.36 / 0.61 / 0.86. Linear in stick. Must keep turning (177 units minimum for every weight). Drift turn rate does not depend on speed; normal steering does. Ring Racers adds up to +25 percent inward turn for heavy karts as charge builds.
- Powerslide: Default 0.4 / 0.95 / 1.5; Sharp 0.7 / 1.2 / 1.7; Wide 0.3 / 0.6 / 0.9. Linear in stick, scaled by the same speed curve as normal steering. Must keep turning.
- GodotUmaKart: 0.5 / 0.85 / 1.2. Linear. Must keep turning.
- Unity Karting Microgame: different model. The stick adds to a turn-power state at 10 to 20 units per second, clamped to plus or minus (Steer + DriftAdditionalSteer). Entry value 2.0x (script default), 1.67x (base prefab), 1.0x (shipped player prefab). Counter-steer brings it to zero (straight) and on to the opposite side; hands-off it decays to straight in 0.5 to 1.0 s.
- Ishaan35: multiplier 2.1 in or 0.5 out (binary), times a drift factor 1.2 against 1.3 to 1.75 normal: roughly 0.35x to 1.9x. Must keep turning.
- Mix and Jam (already read): 0 / 1.0 / 2.0, eased.
- Ours: 0.7 / 1.45 / 2.2, not eased, not speed-scaled.

Stick changes during the drift are themselves smoothed in SuperTuxKart (0.1 to 0.225 s input ramp), Ring Racers (about 3 tics), Unity (integrator), Mix and Jam (4 per second) and GodotUmaKart (800 deg/s2). In SRB2Kart v1 analog input and Powerslide default they are immediate.

## Slide and body angle

How travel direction is made to differ from where the kart points:
- SuperTuxKart: it does not differ in the physics. Wheels cannot slide (friction slip 10000000). The whole "slide" is the visual nose rotation; skidding.hpp says "This is only a graphical effect, the actual physics body is not rotated."
- SRB2Kart / Ring Racers: thrust is aimed 45 degrees outside the nose (ramped 9 degrees per tic), and momentum only follows thrust with a lag of about 0.7 s. Friction is not changed for drifting.
- Unity Karting Microgame: the velocity vector is rotated at turningPower x 25 x grip degrees per second while the body turns at turningPower x 0.4 rad/s. With grip 0.95 to 0.97 they match; with DriftGrip the velocity lags. Script default (0.4): slide angle grows at 2.25 rad/s, which spins the kart unless corrected. Shipped player (0.85): grows at about 0.12 rad/s (7 degrees per second). WheelCollider side friction also acts; not quantified.
- Powerslide: side friction stays at 10 per second. The slide is a fading sideways push toward the outside (24 m/s2 to zero over 0.3 s), a brief tail-out rather than a sustained slip.
- GodotUmaKart: travel direction = nose rotated by drift_offset, which eases to 45 degrees outward in 0.39 s; grip unchanged.
- Ishaan35: a constant outward force while drifting, plus top speed reduced by 10 of 75.

How the visible body angle is produced and eased:
- SuperTuxKart: 1.25 x steering fraction radians = 14 / 36 / 57 degrees, linear over 0.7 s, follows the stick afterwards; on release it is converted to a real chassis rotation over up to 0.7 s while the visual part counts down, and the camera stays behind the visual nose.
- Ring Racers: drawangle = physical angle + 9 degrees x drift, 45 degrees into the turn after 5 tics (0.14 s). The drawn body therefore sits 90 degrees from the thrust direction. SRB2Kart v1 uses drift sprite frames instead.
- Powerslide: lerp(minDriftAngle, maxDriftAngle, stick) x visualDriftFactor 0.5 = 0.2 / 0.475 / 0.75 rad (11 / 27 / 43 degrees), Quaternion.Lerp at 10 percent per 10 ms tick; 11 degrees of pre-yaw toward the stick during the hop.
- Ishaan35: fixed 20 degrees, Lerp at 8 per second.
- GodotUmaKart: optional 20 degree roll tilt at 3 rad/s; yaw is the real heading.
- Unity Karting Microgame: none; you see the rigid body's real slip.
- Mix and Jam (already read): 7.5 to 30 degrees, lerp 0.2 per frame.

For our model (velocity relaxes to heading at a grip rate), the steady slip angle is atan(yaw rate / grip): at grip 3.4 it is 32 / 22 / 11 degrees for 2.2 / 1.45 / 0.7 rad/s (my simulation). Our slide is real, and its size is tied to the yaw rate, so lowering the yaw rate also shrinks the visible angle unless a visual body angle is added.

## Charge and boost

SuperTuxKart: charge is plain skid time, unaffected by the stick. Two levels in master: 1.0 s and 3.0 s. Boost +4.5 m/s on 25 (+18 percent) for 3.0 s, or +6.5 m/s (+26 percent) for 4.0 s; half of the gain is added to current speed instantly; 1.0 s linear fade; extra engine force 250 / 350.

SRB2Kart: charge per tic 24 neutral, +stick/100 inward (32 at full), -stick/75 outward (14 at full), so 0.58 : 1 : 1.33 out : neutral : in. No charge until speed exceeds twice the drift minimum, or off-road. Thresholds (26*4 + speed*2 + (9 - weight))*8, then x2 and x4: mid kart 944 / 1888 / 3776 = 1.12 / 2.25 / 4.50 s neutral, 0.84 / 1.69 / 3.37 s full in, 1.93 / 3.85 / 7.71 s full out. Boost is the same strength for every stage, +25 percent top speed and 5x acceleration, lasting 20 / 50 / 125 tics = 0.57 / 1.43 / 3.57 s; the speed part eases out over about half a second. Ring Racers: thresholds x1 / x2 / x3 / x4, durations 20 / 50 / 85 / 125 tics scaled by (38 + weight + speed)/40.

Powerslide (Drift Auto Boost preset): a stage every 1.5 s of drift, max 3, stick has no effect. Release gives stages x 1.5 s of reserve burning 1 per second; +10 m/s on 40 (+25 percent) scaled down during the last second, 10 m/s2 push, and an instant 1 / 2 / 3 m/s kick.

GodotUmaKart: one tier; gauge fills at 55 to 110 per second toward 100 depending on stick (1 : 1.5 : 2 out : neutral : in) = 1.82 / 1.21 / 0.91 s.

Ishaan35: drift time only; 1.5 / 4 / 7 s give 0.75 / 1.5 / 2.5 s at top speed 90 instead of 75 (+20 percent).

Unity Karting Microgame: no charge, no boost.

Speedstorm (dev diary): boost available "after around 1.5 seconds of continuous drifting"; tighter drift loses more speed.

Mix and Jam (already read): 5x faster charge steering in than out; 50 / 100 / 150 frames.

Against ours (0.7 / 1.0 / 1.4 per second; stages at 0.6 / 1.3 / 2.0; x1.25 for 0.7 s, x1.30 for 1.3 s, x1.36 for 2.0 s): our stick weighting matches SRB2Kart closely and our boost strength and length sit inside the reference range. Our stage times are the shortest of all (first stage 0.6 s against 0.84 to 1.5 s elsewhere). That fits the current very tight drift arcs; it will need lengthening if the arcs are widened.

## Recommendations for VOLTLINE

The owner's complaint has two measurable causes in our code. First, the drift band is 0.7x / 1.45x / 2.2x of normal lock; every reference sits at about 0.2 to 0.5x / 0.5 to 1.0x / 0.8 to 1.5x. Second, the whole change (yaw step and grip cut from 11 to 3.4) lands in one 1/120 s tick; every reference spreads it over 0.1 to 0.7 s. Changes in order of expected effect, all in kart/kart_tuning.gd and the drift branch of _drive in kart/kart.gd:

1. Narrow the band. drift_yaw_min 0.7 to 0.40 rad/s, drift_yaw_max 2.2 to 1.50 rad/s. The existing lerp then gives 0.95 at neutral. That is Powerslide's Default preset (0.4 / 0.95 / 1.5), which also runs a 40 m/s kart. Radii at 40 m/s become 100 / 42 / 27 m (now 57 / 28 / 18 m; normal lock is 40 m). If a corner can no longer be made, raise the max toward 1.7 (Powerslide Sharp) before anything else. I did not check track geometry.

2. Ease the yaw in instead of stepping it. Keep a _drift_yaw state:
   on drift start: _drift_yaw = clampf(yaw_rate * drift_dir, 0.0, t.drift_yaw_max)   (carry the current turn over, no step)
   each tick: _drift_yaw = lerpf(_drift_yaw, target, 1.0 - exp(-t.drift_ease_rate * dt)); yaw_rate = drift_dir * _drift_yaw
   Start with drift_ease_rate = 5 per second (90 percent in 0.46 s); try 4 to 8. Mix and Jam uses 4, Ishaan35 uses 3, SRB2Kart is a 0.11 s linear ramp, SuperTuxKart takes 0.7 s on the nose. The same smoothing also softens stick flicks mid-drift, as Ring Racers and Mix and Jam do. If mid-drift response then feels dull, use 5 for the first 0.5 s and 10 afterwards.

3. Ease the grip over the same period (11 to 3.4 with the same rate) instead of switching it. In my simulation of our model the instant cut makes the path's turn rate dip from 1.0 to about 0.6 rad/s right after the button press; with eased grip it only dips to about 0.9.

4. Add a visual-only body yaw toward the drift side on top of the real slip: 10 / 20 / 30 degrees for stick out / neutral / in, eased at about 8 per second. This is how the references make a drift look dramatic without a tight path (Mix and Jam 7.5 to 30 degrees, Powerslide 11 to 43, Ishaan35 20, SuperTuxKart 14 to 57). It also replaces the slip angle lost in step 1 (steady slip falls from 32 / 22 / 11 to 23 / 15 / 6 degrees). The existing visual_yaw variable, which already decays at 9 per second, can carry it.

5. Let the hop be the lead-in. Start the ease at button press so the yaw is partly there when the hop lands. Do not copy Powerslide and GodotUmaKart literally (drift only after landing) unless the eased version still feels abrupt; that adds input delay.

6. If step 1 is adopted, lengthen the charge stages by about 1.5x: drift_thresholds 0.6 / 1.3 / 2.0 to 0.9 / 2.0 / 3.0. A 90 degree corner at neutral stick takes 1.65 s instead of 1.08 s, so this keeps the reward per corner the same. Leave the stick weighting (0.7 / 1.0 / 1.4, close to SRB2Kart's 0.58 / 1 / 1.33) and the boosts alone (x1.25 to x1.36 for 0.7 to 2.0 s is inside the reference range).

7. Optional: scale the drift band with speed the way normal steering is (multiply by steer_rate_at(vf) / steer_rate_high), as SuperTuxKart and Powerslide do, so the ratios hold at 16 to 40 m/s.

8. Leave the release as is (60 percent realign hidden by visual_yaw). References spread it over 0.11 to 0.7 s; revisit only if the exit still feels like a snap.

What to measure (log per tick for 1.5 s from the button press, at a steady 40 m/s out of a full-lock turn, for stick in / neutral / out: yaw_rate, the turn rate of the velocity direction, and slip angle):
- Largest single-tick change in yaw_rate. Now 1.2 rad/s in one tick (144 rad/s2). Target under 0.12 rad/s per tick (about 14 rad/s2; GodotUmaKart 800 deg/s2, Unity 20 rad/s2). The proposal gives about 2.4 rad/s2.
- Time for yaw_rate to reach 90 percent of its drift value: now 0 s; target 0.3 to 0.6 s.
- Stick in, first 0.5 s: nose turned 63 degrees now, target about 38; path turned 39 degrees now, target about 28.
- Path turn rate in the first 0.3 s must not fall below 85 percent of its pre-drift value (now it falls to about 60 percent).
- Steady ratios to normal lock 0.40 / 0.95 / 1.50; radii 100 / 42 / 27 m; steady slip 6 / 15 / 23 degrees plus the visual yaw.
- A reference 90 degree corner: time through it and which charge stage is reached, before and after, to retune step 6.
The "now" and "target" figures come from my own simplified simulation (constant speed, no scrub, 120 Hz), script at /private/tmp/claude-501/-Users-jota-Developer-johann-Racer/4655bdd6-4b3f-48b1-8f6d-615dac7c6f81/scratchpad/research/opensource-karts-scripts/sim.py. Confirm them in the real game. Downloaded sources are under /private/tmp/claude-501/-Users-jota-Developer-johann-Racer/4655bdd6-4b3f-48b1-8f6d-615dac7c6f81/scratchpad/research/opensource-karts/.

## Key numbers

| Name | Value | Source | Quote |
|---|---|---|---|
| STK: stick range while skidding (share of normal steering angle) | 0.2 to 0.8, so drift turn is 0.2x / 0.5x / 0.8x normal lock | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | reduce-turn-min="0.2" reduce-turn-max="0.8" enabled="true" /> |
| STK: stick remap code | steer_result = min + (max - min) * (1 + steer) / 2 | https://github.com/supertuxkart/stk-code/blob/master/src/karts/skidding.cpp | float f = (1.0f+steer)*0.5f;   // map [-1,1] --> [0, 1] |
| STK: visual nose angle and its ramp | 1.25 x steering fraction rad (14 / 36 / 57 deg), linear over 0.7 s; reverted over 0.7 s | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | visual="1.25" visual-time="0.7" revert-visual-time="0.7" |
| STK: nose angle is visual only | physics body not rotated during the skid | https://github.com/supertuxkart/stk-code/blob/master/src/karts/skidding.hpp | is only a graphical effect, the actual physics body is not rotated. */ |
| STK: skid factor ramp | +1.05 * dt / 0.5 = +2.1 per second from 1.0, capped 2.5 (0.71 s); x0.95 per 120 Hz tick down; camera and particles only | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | <skid increase="1.05" decrease="0.95" max="2.5" time-till-max="0.5" |
| STK: hop | graphical only, 0.4 s; no physical jump | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | physical-jump-time="0" graphical-jump-time="0.4" |
| STK: min skid speed and bonus thresholds | 10 m/s of 25 (40 percent); levels at 1.0 s and 3.0 s (two levels) | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | min-speed="10"  time-till-bonus="1.0 3.0" |
| STK: bonus strength and length | +4.5 / +6.5 m/s on 25 m/s (+18 / +26 percent) for 3.0 / 4.0 s | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | bonus-speed="4.5 6.5" bonus-time="3.0 4.0" |
| STK: post-skid rotation | chassis rotated by the visual angle x factor 1 over min(skid time, 0.7 s) | https://github.com/supertuxkart/stk-code/blob/master/src/karts/skidding.cpp | m_visual_rotation * kp->getSkidPostSkidRotateFactor()); |
| STK: normal steering input ramp | 0.17 s per unit below half lock, 0.28 s above: about 0.225 s to full lock; 0.1 s back to centre | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | time-full-steer="0:0.17 0.5:0.17 0.5:0.28 1.0:0.28" |
| STK: medium kart turn radius table (speed:radius) | 17.25 m at 25 m/s, so normal lock about 1.45 rad/s | https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml | <turn radius="0:2.3 10:8.625 25:17.25 45:34.5" /> |
| STK: wheel sliding disabled | slip 10000000 | https://github.com/supertuxkart/stk-code/blob/master/data/stk_config.xml | <friction slip="10000000"/> |
| Unity ArcadeKart: turn power at drift start | normal + DriftAdditionalSteer (script default +5 on Steer 5 = 2.0x; shipped player prefab +0 = 1.0x) | https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Scripts/KartSystems/ArcadeKart.cs | m_DriftTurningPower = turningPower + (Mathf.Sign(turningPower) * DriftAdditionalSteer); |
| Unity ArcadeKart: heading rate limiter | target = turningPower x 0.4 rad/s, approached at 20 rad/s per second | https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Scripts/KartSystems/ArcadeKart.cs | angularVel.y = Mathf.MoveTowards(angularVel.y, turningPower * angularVelocitySteering, Time.fixedDeltaTime * angularVelocitySmoothSpeed); |
| Unity ArcadeKart: stick integrates the drift turn | DriftControl units per second (10 default, 16 shipped), clamped to plus or minus (Steer + additional) | https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Scripts/KartSystems/ArcadeKart.cs | m_DriftTurningPower = Mathf.Clamp(m_DriftTurningPower + (turnInput * Mathf.Clamp01(DriftControl * Time.fixedDeltaTime)), -driftMaxSteerValue, driftMaxSteerValue); |
| Unity ArcadeKart: slide through grip-scaled velocity rotation | velocity turns at turningPower x 25 x grip deg/s; DriftGrip 0.4 default, 0.85 shipped | https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Scripts/KartSystems/ArcadeKart.cs | Rigidbody.velocity = Quaternion.AngleAxis(turningPower * Mathf.Sign(localVel.z) * velocitySteering * m_CurrentGrip * Time.fixedDeltaTime, transform.up) * Rigidbody.velocity; |
| Unity Karting shipped player kart: extra drift steer | 0 (also DriftGrip 0.85, DriftControl 16, DriftDampening 8, Steer 4, Grip 0.97) | https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Prefabs/KartClassic/KartClassic_Player.prefab | propertyPath: DriftAdditionalSteer (next line) value: 0 |
| SRB2Kart: tick rate | 35 tics per second | https://github.com/STJr/Kart-Public/blob/master/src/doomdef.h | #define TICRATE 35 |
| SRB2Kart: drift turn value | mid kart 359 +/- 182 units per tic at k_drift 5: 0.35x / 0.70x / 1.05x normal lock | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | basedrift = 83*player->kartstuff[k_drift] - (driftweight - 14)*player->kartstuff[k_drift]/5; // 415 - 303 |
| SRB2Kart: stick part of the drift turn | +/- (252 - weight*14) * k_drift / 5 | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | driftangle = abs((252 - driftweight)*player->kartstuff[k_drift]/5); |
| SRB2Kart: normal steering scale with speed | about 0.64 of 800 units at top speed for a mid kart (513 units = 1.72 rad/s; my calculation) | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | fixed_t adjustangle = FixedDiv((p_maxspeed>>16) - (p_curspeed>>16), (p_maxspeed>>16) + player->kartweight); |
| SRB2Kart: thrust aimed outside the nose | 9 deg per k_drift step, 45 deg at full drift, reached in 4 tics (0.114 s) | https://github.com/STJr/Kart-Public/blob/master/src/p_user.c | movepushangle = player->mo->angle-(ANGLE_45/5)*player->kartstuff[k_drift]; |
| SRB2Kart: momentum kept per tic | 62914/65536 = 0.96, giving a travel-direction lag of about 0.7 s (my calculation) | https://github.com/STJr/Kart-Public/blob/master/src/p_spec.h | #define ORIG_FRICTION          (62914) ///< Original value. |
| SRB2Kart: charge per tic | 24 neutral, 32 full in, 14 full out | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | driftadditive += abs(player->cmd.driftturn)/100; |
| SRB2Kart: stage 1 threshold (x2, x4 for stages 2, 3) | 944 for speed 5 weight 5: 1.12 s neutral, 0.84 s in, 1.93 s out | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | return (26*4 + kartspeed*2 + (9 - player->kartweight))*8; |
| SRB2Kart: drift boost | +25 percent top speed for 20 / 50 / 125 tics (0.57 / 1.43 / 3.57 s) | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | speedboost = max(speedboost, FRACUNIT/4); // + 25% |
| SRB2Kart: nose kick-back on release | -266 units x k_drift per tic while k_drift counts down (about 15 to 22 deg total) | https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c | return -266*player->kartstuff[k_drift]; // Drift has ended and we are tweaking their angle back a bit |
| Ring Racers: eased steering | 266 of 800 units per tic, about 3 tics (0.09 s) to full lock | https://github.com/KartKrewDev/RingRacers/blob/master/src/k_kart.c | int16_t amount = KART_FULLTURN/3; |
| Ring Racers: drawn body angle in a drift | +9 deg per drift step, 45 deg into the turn after 5 tics | https://github.com/KartKrewDev/RingRacers/blob/master/src/p_user.c | int32_t a = (ANGLE_45 / 5) * player->drift; |
| Powerslide: drift turn band | normal lock x lerp(min, max, stick): Default preset 0.4 / 0.95 / 1.5 | https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Scripts/Kart/Kart.cs | * Mathf.Lerp(minDriftAngle, maxDriftAngle, Mathf.Abs((steerInput + driftDir) * 0.5f)) * driftDir |
| Powerslide: Default Drift preset values | min 0.4, max 1.5, swing 0.3 s at force 0.8 (Sharp 0.7 / 1.7 / 0.2 s; Wide 0.3 / 0.9 / 0.4 s) | https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Prefabs/KartPresets/Drift/Default%20Drift.asset | minDriftAngle: 0.4 |
| Powerslide: outward swing and unchanged side friction | side friction 10 per second; extra outward 100 x 0.8 x remaining swing time m/s2 (24 fading to 0 over 0.3 s) | https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Scripts/Kart/Kart.cs | rb.AddForce(rightDir * (-localVel.x * sidewaysFriction * (grounded ? maxGroundFriction : 1.0f) * brakeSlipFactor - Mathf.Clamp01(driftSwingTime) * driftDir * 100f * driftSwingForce), ForceMode.Acceleration); |
| Powerslide: drift direction only set after the hop lands | gate on grounded and jump finished | https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Scripts/Kart/Kart.cs | if (grounded && jumpTime == 0 && driftDir == 0) { |
| Powerslide: visual body angle | 0.5 x drift band in radians: 11 / 27 / 43 deg, eased 10 percent per 10 ms tick | https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Scripts/Kart/Kart.cs | float angle = Mathf.Lerp(minDriftAngle, maxDriftAngle, Mathf.Abs((steerInput + driftDir) * 0.5f)) * driftDir * visualDriftFactor; |
| GodotUmaKart: drift turn band | 0.5x / 0.85x / 1.2x of normal lock (80 deg/s) | https://github.com/KevinVG207/GodotUmaKart/blob/main/scenes/vehicles/vehicle_4.gd | steering = drift_dir * remap(steering * drift_dir, -1, 1, drift_turn_min_multiplier, drift_turn_multiplier) |
| GodotUmaKart: slide offset eased in | toward 45 deg at 2 rad/s (0.39 s) | https://github.com/KevinVG207/GodotUmaKart/blob/main/scenes/vehicles/vehicle_4.gd | drift_offset = move_toward(drift_offset, max_drift_offset * -drift_dir, delta * drift_offset_multi * 2) |
| GodotUmaKart: hop length before the drift can begin | 0.15 s | https://github.com/KevinVG207/GodotUmaKart/blob/main/scenes/vehicles/vehicle_4.gd | var hop_time: float = 0.15 |
| Ishaan35: turn strength eased back in after the hop | reset to 5, then exponential at 3 per second (time constant about 0.33 s) | https://github.com/Ishaan35/Unity3D-Mario-Kart-Racing-Game/blob/main/3D%20Mario%20Kart/Assets/Scripts/Player.cs | rotate_strength = Mathf.Lerp(rotate_strength, desired_rotate_strength, 3 * Time.deltaTime); |
| Our kart today (project code, for comparison) | drift 0.7 / 1.45 / 2.2 rad/s against normal lock 1.0 rad/s = 0.7x / 1.45x / 2.2x, applied in one 1/120 s tick | /Users/jota/Developer/johann/Racer/kart/kart.gd | yaw_rate = drift_dir * lerpf(t.drift_yaw_min, t.drift_yaw_max, (into2 + 1.0) * 0.5) |

## Not established

- Real Mario Kart behaviour: outside this lens. Everything here is clone or look-alike code; none of these projects documents how closely it matches Nintendo's numbers.
- SuperTuxKart 'three bonus levels': master data defines two (time-till-bonus="1.0 3.0"). The code supports any number, but only two are configured.
- SuperTuxKart skid factor effect on steering: the XML comment calls it the 'maximum increase of steering angle', but in current master it is read only by the camera and particle code. Whether older versions applied it to steering was not checked.
- Unity's own repository or version number for the Karting Microgame: not found. ArcadeKart.cs and the prefab values come from two third-party GitHub mirrors that agree with each other.
- Unity Karting Microgame: how much the WheelCollider side friction (stiffness 1) adds to or removes from the slide was not quantified.
- Powerslide Kart Physics: hop air time (so the exact delay before the drift direction is set), and which presets the demo karts actually combine.
- GodotUmaKart: per-vehicle scene overrides of the exported drift values were not read; physics rate assumed to be Godot's default 60 Hz because project.godot does not set it.
- Ishaan35 project: the serialized value of desired_rotate_strength (so absolute turn rates), and its behaviour is partly frame-rate dependent.
- 80.lv article: contains no description of the mechanism. The developer's Reddit thread it links was blocked to my fetch, and I found no public source for that Unreal project.
- GDC talks or detailed developer write-ups on kart drift design with numbers: none retrieved. A Skylanders SuperChargers vehicle physics talk surfaced only as a search mention; the Speedstorm diary is design-level and was read through a summarising tool, so its quotes are unverified against the raw page.
- SRB2Kart travel-direction lag of about 0.7 s and all rad/s conversions are my calculations from the quoted code, not numbers stated by the authors; map scale and surface friction change them.
- Whether our tracks' tightest corners can still be taken with the narrower drift band: track geometry was not examined.
- The 'now' and 'target' entry figures for our kart come from a simplified simulation of the model, not from the running game.

## Sources

- https://github.com/supertuxkart/stk-code/blob/master/src/karts/skidding.cpp — SuperTuxKart skid state machine: steering remap while skidding, visual skid rotation, skid factor ramp, hop, bonus levels, post-skid timed rotation. Read at master commit b2a9f22 (3 Nov 2026). Header skidding.hpp in the same folder. (primary code)
- https://github.com/supertuxkart/stk-code/blob/master/data/kart_characteristics.xml — SuperTuxKart shipped tuning: skid block, turn radius table, time-full-steer, medium kart type, max speed. (primary code (shipped data file of the game))
- https://github.com/supertuxkart/stk-code/blob/master/src/karts/controller/player_controller.cpp — SuperTuxKart player steering ramp (time-full-steer / time-reset-steer applied per tick). (primary code)
- https://github.com/supertuxkart/stk-code/blob/master/data/stk_config.xml — SuperTuxKart global config: physics fps=120, friction slip=10000000 (wheel sliding disabled), camera-follow-skid. (primary code (shipped data file of the game))
- https://github.com/supertuxkart/stk-code/blob/master/src/physics/btKart.hpp — SuperTuxKart setTimedRotation (rotation spread over N ticks) used after a skid; btKart.cpp applies it and the wheel friction. (primary code)
- https://github.com/supertuxkart/stk-code/blob/master/src/graphics/camera/camera_normal.cpp — SuperTuxKart camera: the only gameplay-visible consumer of the skid factor (sideways camera offset) and of camera-follow-skid. (primary code)
- https://github.com/PubNubDevelopers/unity-karting-game/blob/base/Assets/Karting/Scripts/KartSystems/ArcadeKart.cs — Unity Karting Microgame ArcadeKart.cs (600 lines). Third-party GitHub mirror of Unity's sample; a second mirror (github.com/aaronatSAE/Karting_Microgame_Framework, same path, branch main) has identical drift code and identical prefab values. Prefabs read: Assets/Karting/Prefabs/KartClassic/BaseKartClassic.prefab and KartClassic_Player.prefab; ProjectSettings/TimeManager.asset (Fixed Timestep 0.02). (primary code (via two matching third-party mirrors; Unity's own repository was not found))
- https://github.com/STJr/Kart-Public/blob/master/src/k_kart.c — SRB2Kart (shipped open-source kart racer): K_GetKartDriftValue, K_GetKartTurnValue, K_KartDrift, drift spark thresholds, drift boost. Also read p_user.c (thrust direction during drift), g_game.c (input turn ramp), p_mobj.c (friction), doomdef.h (TICRATE 35), p_spec.h (ORIG_FRICTION). (primary code)
- https://github.com/KartKrewDev/RingRacers/blob/master/src/k_kart.c — Dr. Robotnik's Ring Racers (SRB2Kart successor): same drift formula plus K_UpdateSteeringValue (steering easing) and eased drift exit; p_user.c for the drawn body angle and thrust angle. (primary code)
- https://github.com/JustInvoke/PowerslideKartPhysics/blob/main/Assets/PowerslideKartPhysics/Scripts/Kart/Kart.cs — Powerslide Kart Physics (former Unity Asset Store kart controller, open-sourced by its author): drift turn band, outward 'drift swing' kick, visual drift angle, hop gating, auto drift boost. Preset assets read under Assets/PowerslideKartPhysics/Prefabs/KartPresets (Default/Sharp/Wide Drift, Default Steer, Default Speed, Drift Auto Boost); fixed timestep 0.01. (primary code)
- https://github.com/KevinVG207/GodotUmaKart/blob/main/scenes/vehicles/vehicle_4.gd — Godot 4 kart racer (hobby fan game, Mario Kart Wii style: hop, drift on landing, inside/outside drift). Script defaults only; per-vehicle scene overrides not read. (primary code (hobby project, small))
- https://github.com/Ishaan35/Unity3D-Mario-Kart-Racing-Game/blob/main/3D%20Mario%20Kart/Assets/Scripts/Player.cs — Unity Mario Kart 8 look-alike (hobby project, about 465 stars): drift turn multipliers, turn strength eased back in after the hop, 3 boost tiers. Parts of it are frame-rate dependent. (primary code (hobby project, lower rigour))
- https://disneyspeedstorm.com/news/disney-speedstorm-dev-diary-drift-mechanics — Gameloft dev diary on Disney Speedstorm drift (design level, no formulas). Read through a page-summarising fetch tool, so the quotes were not checked against the raw HTML. (official data (developer statement, design level only))
- https://80.lv/articles/mario-kart-8-style-drifting-physics-in-unreal-engine-5 — News item about an Unreal Engine 5 Mario Kart 8 style kart by juliengamedev. Contains no implementation detail (only 'reverse-engineered', 'FPS-independent physics', 'written in C++'); links to a Reddit thread that could not be fetched. (hearsay (news summary, nothing usable about the mechanism))
