extends SceneTree
## The drift under abuse. Seeded random input sequences (drift press / hold / release /
## re-press, side changes, stick flicks, throttle lifts, brake taps, Overdrive, boost
## pads, respawns) on a flat plane, a flat railed straight and every section of
## Coilspire: rails, the loop, the tower, the jump, the corkscrew, upside-down road, the
## stretch without rails. Each tick is checked against the drift's invariants:
##
##   - the direction of travel never jumps while hopping, drifting or unwinding (away
##     from a rail's own bounce), and never turns faster than the model's rates allow
##   - the velocity stays on Kart.travel_dir()
##   - the slide angle never exceeds KartTuning.drift_slide_max(), rails and landings
##     included, and a kart in a drift never has its nose against its motion
##   - a drift never turns against its side, never spins a kart on the spot, never adds speed
##   - the state is consistent (phase, drift_dir, hop, stage, bonus) and a respawn clears it
##   - nothing is left over once the button is up and the slide has had time to unwind
##
## Violations are counted and the first few of each kind are printed with label, seed
## and tick, so they can be replayed:
##
##   godot --headless --path . --script res://tests/test_kart_drift_abuse.gd -- seeds=40
##   ... -- only=<label> seed=<n> trace=<from>:<to>      (tick-by-tick dump of one episode)
##
## The direction of travel is Kart.vel in the road plane; its change over a tick is
## measured after carrying the old direction onto the new tangent plane with the
## smallest rotation between the two road normals (own implementation, not Kart's).
## Written by the drift's verifier as test_dv_abuse.gd; before Kart._knock_out() existed
## it counted 320,000 ticks with the slide angle above 60 degrees in 2.8 million.

const DT := 1.0 / 120.0
const STEP_LIMIT_DEG := 1.60        # 3.3 rad/s: above every rate the model has (2.4 + 0.84 = 3.24)
const LAG_LIMIT_DEG := 6.0          # velocity against Kart.travel_dir(): 3.24 / 40 rad = 4.6 deg is the most a legal rate leaves
const JUMP_LIMIT_DEG := 0.5         # change of the path's per-tick step ("a jump") above 25 m/s, away from a press. The largest the model makes by itself is where a rate switches on or off: 0.33 deg where the slide ramp ends, 0.40 where the unwind does
const JUMP_LIMIT_SLOW_DEG := 0.75   # the same at any speed (steering is quicker at low speed, so the same switches weigh more: 0.58 seen)
# The press tick itself is left out: the hop freezes the path, so a kart that was steering
# (or braking in a bend) stops turning there. That is the design, and its size is whatever
# the kart was doing before the press; nothing moves the direction of travel on that tick.

var _seeds := 4
var _only := ""
var _one_seed := -1
var _trace_from := -1
var _trace_to := -1
var _episode_s := 6.0

var _respawned := false
var _wall := 0.0
var _counts: Dictionary = {}
var _examples: Dictionary = {}
var _max: Dictionary = {}
var _max_ctx: Dictionary = {}
var _ticks := 0
var _phase_ticks := [0, 0, 0, 0]
var _events: Dictionary = {}
var _by_case: Dictionary = {}
var _label := ""
var verbose := false


func _viol(kind: String, ctx: String) -> void:
	_counts[kind] = int(_counts.get(kind, 0)) + 1
	var key := _label + " | " + kind
	_by_case[key] = int(_by_case.get(key, 0)) + 1
	if not _examples.has(kind):
		_examples[kind] = []
	if (_examples[kind] as Array).size() < 6:
		(_examples[kind] as Array).append(ctx)


func _peak(kind: String, value: float, ctx: String) -> void:
	if value > float(_max.get(kind, -1.0)):
		_max[kind] = value
		_max_ctx[kind] = ctx


func _ev(name: String) -> void:
	_events[name] = int(_events.get(name, 0)) + 1


static func _carry(v: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var axis := a.cross(b)
	var sn := axis.length()
	if sn < 1.0e-9:
		return v
	return v.rotated(axis / sn, atan2(sn, a.dot(b)))


# signed angle a -> b in the plane with normal up, + = to the right
static func _ang(a: Vector3, b: Vector3, up: Vector3) -> float:
	return atan2(a.cross(b).dot(-up), a.dot(b))


static func _at_rail(k: Kart) -> bool:
	var sd := 1 if k.x > 0.0 else -1
	if not k.track.has_wall(k.s, sd):
		return false
	var limit := k.track.half_width_at(k.s) + k.track.rail_out_at(k.s, sd) - k.tuning.radius
	return absf(k.x) >= limit - 2.0e-3


func _centre_steer(k: Kart) -> float:
	var fr := k.track.frame_at(k.s)
	var course := atan2(k.vel.dot(fr.basis.x), k.vel.dot(-fr.basis.z))
	return clampf(-k.x * 0.12 - course * 2.5, -1.0, 1.0)


# One episode. persona: 0 mixed, 1 drift spam, 2 committed drifts, 3 slow / brake heavy
func _episode(label: String, track: TrackPath, s0: float, x0: float, v0: float, sd: int, persona: int, strict_end: bool) -> void:
	_label = label
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/%d/%d" % [label, sd, persona])
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, x0)
	k.vel = k.heading * v0
	k.in_throttle = 1.0
	_respawned = false
	k.respawned.connect(func() -> void: _respawned = true)
	k.wall_hit.connect(func(st: float) -> void: _wall = st)
	var tracing := _trace_from >= 0
	var n := int(_episode_s * 120.0)
	var seg_left := 0
	var steer_mode := 0
	var steer_val := 0.0
	var flick_n := 3
	var drift := false
	var drift_left := 0
	var throttle := 1.0
	var brake := 0.0
	var brake_left := 0
	var od_pulse := 0
	var prev_step := 0.0
	var prev_clean := false
	var steady_ticks := 0
	var last_event := ""
	var last_event_tick := -999
	var boosts_seen := 0
	var settle_need := int(ceil((k.tuning.drift_slide_max() / k.tuning.drift_slide_unwind + 0.15) * 120.0))    # the largest slide there is, unwound
	var settle_clean := 0
	var settle_rail := false
	var i := 0
	while i < n + 720:
		var settling := i >= n
		if settling:
			# release, one second of driving straight
			k.in_drift = false
			k.in_brake = 0.0
			k.in_throttle = 1.0
			k.in_overdrive = false
			k.in_steer = 0.0 if strict_end else _centre_steer(k)
		else:
			if seg_left <= 0:
				seg_left = rng.randi_range(3, 110)
				steer_mode = rng.randi_range(0, 6)
				steer_val = [-1.0, 1.0, 0.0, rng.randf_range(-1.0, 1.0), -1.0, 1.0][rng.randi_range(0, 5)]
				flick_n = rng.randi_range(1, 8)
				throttle = 1.0
				var r := rng.randf()
				if r < (0.25 if persona == 3 else 0.1):
					throttle = 0.0
				elif r < (0.45 if persona == 3 else 0.2):
					throttle = 0.5
				if rng.randf() < (0.3 if persona == 3 else 0.08):
					brake_left = rng.randi_range(2, 40)
			seg_left -= 1
			if drift_left <= 0:
				drift = not drift
				if persona == 1:
					drift_left = rng.randi_range(1, 30)
				elif persona == 2:
					drift_left = rng.randi_range(60, 360) if drift else rng.randi_range(1, 40)
				else:
					drift_left = rng.randi_range(1, 12) if rng.randf() < 0.3 else rng.randi_range(12, 240)
			drift_left -= 1
			var steer := steer_val
			if steer_mode == 4:
				steer = _centre_steer(k)
			elif steer_mode == 5:
				steer = steer_val * (1.0 if (i / flick_n) % 2 == 0 else -1.0)
			elif steer_mode == 6:
				# into the drift / hop side, or centring when none
				if k.drift_dir != 0:
					steer = float(k.drift_dir) * steer_val
				else:
					steer = _centre_steer(k)
			brake = 0.0
			if brake_left > 0:
				brake_left -= 1
				brake = 1.0
			k.in_steer = steer
			k.in_drift = drift
			k.in_throttle = throttle
			k.in_brake = brake
			k.in_overdrive = false
			if od_pulse > 0:
				od_pulse -= 1
				k.in_overdrive = true
			var e := rng.randf()
			if e < 0.004:
				k.overdrive_charge = 1.0
				od_pulse = 2
				last_event = "overdrive(phase %d)" % k.drift_phase
				last_event_tick = i
				_ev("overdrive in phase %d" % k.drift_phase)
			elif e < 0.007:
				k.apply_pad_boost()
				last_event = "pad(phase %d)" % k.drift_phase
				last_event_tick = i
				_ev("pad in phase %d" % k.drift_phase)
			elif e < 0.0077:
				_ev("manual respawn in phase %d" % k.drift_phase)
				k.respawn()
				last_event = "respawn"
				last_event_tick = i

		# ---- state before -----------------------------------------------------------------
		var pre_phase := k.drift_phase
		var pre_dir := k.drift_dir
		var pre_grounded := k.grounded
		var pre_up := k.up_dir
		var pre_flat := k.vel - pre_up * k.vel.dot(pre_up)
		var pre_sp := pre_flat.length()
		var pre_head := k.heading
		var pre_slide := k.slide_angle
		var pre_stage := k.drift_stage
		var pre_boost := k.boost_factor
		var was_respawned := _respawned
		_respawned = false
		_wall = 0.0
		k.tick(DT)
		_ticks += 1
		_phase_ticks[k.drift_phase] += 1
		var ctx := "%s seed %d persona %d tick %d (s %.1f x %+.2f v %.1f phase %d->%d dir %d slide %+.1f->%+.1f deg steer %+.2f drift %s thr %.1f brk %.0f grounded %s->%s last event %s @%d)" % [
				label, sd, persona, i, k.s, k.x, k.vel.length(), pre_phase, k.drift_phase, k.drift_dir, rad_to_deg(pre_slide), rad_to_deg(k.slide_angle),
				k.in_steer, str(k.in_drift), k.in_throttle, k.in_brake, str(pre_grounded), str(k.grounded), last_event, last_event_tick]
		var respawn_tick := _respawned or was_respawned
		_respawned = false

		# ---- I6: state sanity ---------------------------------------------------------------
		if not is_finite(k.slide_angle) or not k.vel.is_finite() or not k.heading.is_finite():
			_viol("not finite", ctx)
		if k.drift_stage < 0 or k.drift_stage > 3 or k.drift_level < 0.0 or k.drift_level > 3.0:
			_viol("stage out of 0..3", ctx)
		if (k.drift_dir != 0) != (k.drift_phase == Kart.PHASE_DRIFT):
			_viol("drift_dir and phase disagree", ctx)
		if k.drift_phase != Kart.PHASE_HOP and (k.hop_left != 0.0 or k.hop_dir != 0):
			_viol("hop state outside a hop", ctx)
		if k.drift_phase == Kart.PHASE_NONE and k.slide_angle != 0.0 and k.grounded:
			_viol("slide angle left over in PHASE_NONE", ctx)
		if k.drift_phase != Kart.PHASE_DRIFT and (k.drift_stage != 0 or k.drift_bonus != 0.0 or k.drift_level != 0.0):
			_viol("stage / bonus outside a drift", ctx)
		# (the entry difference: negative when the drift starts gentle and tightens, fading toward 0)
		if k.drift_bonus < minf(k.tuning.drift_entry_bonus, 0.0) - 1.0e-6 or k.drift_bonus > maxf(k.tuning.drift_entry_bonus, 0.0) + 1.0e-6:
			_viol("bonus out of range", ctx)
		_peak("abs slide angle (deg)", absf(rad_to_deg(k.slide_angle)), ctx)
		var over := absf(k.slide_angle) > k.tuning.drift_slide_target + deg_to_rad(1.0)
		if over and absf(pre_slide) <= k.tuning.drift_slide_target + deg_to_rad(1.0):
			var cause := "other"
			if _at_rail(k):
				cause = "rail bounce"
			elif not pre_grounded and k.grounded:
				cause = "touchdown"
			elif pre_phase == Kart.PHASE_NONE and k.drift_phase == Kart.PHASE_HOP:
				cause = "press (read off the kart)"
			elif not k.grounded:
				cause = "in the air"
			_ev("slide angle went above target + 1 deg: " + cause)
			_peak("slide angle right after: " + cause + " (deg)", absf(rad_to_deg(k.slide_angle)), ctx)
		if over:
			_ev("ticks with the slide angle above target + 1 deg")
		if absf(k.slide_angle) > deg_to_rad(90.0) and k.vel.length() > 20.0 and k.grounded:
			_ev("ticks above 20 m/s with the nose more than 90 deg off the direction of travel")
		if absf(k.slide_angle) > k.tuning.drift_slide_max() + 1.0e-3:
			_viol("slide angle above drift_slide_max (%.0f deg)" % rad_to_deg(k.tuning.drift_slide_max()), ctx)
		if respawn_tick:
			if k.drift_phase != Kart.PHASE_NONE or k.slide_angle != 0.0 or k.drift_dir != 0 or k.drift_stage != 0 or k.hop_left != 0.0:
				_viol("drift state survived a respawn", ctx)
			prev_clean = false
			steady_ticks = 0
			if settling:
				settle_clean = 0
			i += 1
			continue

		var up := k.up_dir
		var flat := k.vel - up * k.vel.dot(up)
		var sp := flat.length()
		var rail := _at_rail(k)
		var in_phase := pre_phase != Kart.PHASE_NONE or k.drift_phase != Kart.PHASE_NONE
		var clean := pre_grounded and k.grounded and pre_sp > 5.0 and sp > 5.0
		var step := 0.0
		if clean:
			var carried := _carry(pre_flat / pre_sp, pre_up, up)
			carried = (carried - up * carried.dot(up)).normalized()
			step = rad_to_deg(_ang(carried, flat / sp, up))
		if tracing and i >= _trace_from and i <= _trace_to:
			var hd := _carry(pre_head, pre_up, up)
			print("  tick %4d  phase %d dir %+d hop_dir %+d  slide %+7.2f  path step %+.3f  nose step %+.3f  yaw_rate %+.3f  lag %+.2f  v %.2f kspeed %.2f  x %+.3f s %.2f  rail %s wall %.1f grounded %s  steer %+.2f drift %s brk %.0f thr %.1f  stage %d boost %.2f" % [
					i, k.drift_phase, k.drift_dir, k.hop_dir, rad_to_deg(k.slide_angle), step, rad_to_deg(_ang(hd, k.heading, up)), k.yaw_rate,
					rad_to_deg(_ang(k.travel_dir(), flat.normalized(), up)) if sp > 0.1 else 0.0, k.vel.length(), k.speed, k.x, k.s, str(rail), _wall, str(k.grounded),
					k.in_steer, str(k.in_drift), k.in_brake, k.in_throttle, k.drift_stage, k.boost_factor])

		# ---- I1: the direction of travel never jumps -------------------------------------------
		if clean and in_phase and not rail:
			_peak("path step in a drift phase, no rail (deg/tick)", absf(step), ctx)
			if absf(step) > STEP_LIMIT_DEG:
				_viol("path step above %.2f deg/tick in a drift phase (no rail)" % STEP_LIMIT_DEG, ctx + " step %+.3f" % step)
			if prev_clean:
				_peak("path jump (change of step) in a drift phase, no rail (deg)", absf(step - prev_step), ctx)
				var jump := absf(step - prev_step)
				if pre_phase != Kart.PHASE_HOP and k.drift_phase == Kart.PHASE_HOP:
					_peak("path's change of step on a press tick (the path stops turning), no rail (deg)", jump, ctx)
				else:
					_peak("path jump (change of step) away from a press, no rail (deg)", jump, ctx)
					if jump > JUMP_LIMIT_SLOW_DEG:
						_viol("path jump above %.2f deg (no rail)" % JUMP_LIMIT_SLOW_DEG, ctx + " step %+.3f after %+.3f" % [step, prev_step])
					if sp > 25.0:
						_peak("path jump (change of step) away from a press above 25 m/s, no rail (deg)", jump, ctx)
						if jump > JUMP_LIMIT_DEG:
							_viol("path jump above %.2f deg above 25 m/s (no rail)" % JUMP_LIMIT_DEG, ctx + " step %+.3f after %+.3f" % [step, prev_step])
			if k.drift_phase == Kart.PHASE_HOP and pre_phase == Kart.PHASE_HOP:
				_peak("path step inside a hop (deg/tick)", absf(step), ctx)
		if clean and in_phase and rail:
			_peak("path step on a rail tick in a drift phase (deg/tick)", absf(step), ctx)
		# the tick after a rail contact: must not be pulled back
		# ---- I2: velocity against the model's own direction of travel ----------------------------
		if k.grounded and pre_grounded and sp > 5.0 and k.drift_phase != Kart.PHASE_NONE:
			# (a kart reversing out of a slide goes backwards along its direction of travel)
			var lag := absf(rad_to_deg(_ang(k.travel_dir() * (1.0 if k.speed >= 0.0 else -1.0), flat / sp, up)))
			_peak("velocity off travel_dir() in a drift phase (deg)", lag, ctx)
			if lag > LAG_LIMIT_DEG:
				_viol("velocity more than %.0f deg off travel_dir()" % LAG_LIMIT_DEG, ctx + " lag %.2f" % lag)
		# ---- I4: never the other way ------------------------------------------------------------------
		if pre_phase == Kart.PHASE_DRIFT and k.drift_phase == Kart.PHASE_DRIFT and pre_grounded and k.grounded:
			if k.yaw_rate * k.drift_dir <= 0.0:
				_viol("yaw_rate not toward the drift side", ctx + " yaw %.3f" % k.yaw_rate)
			var hd2 := _carry(pre_head, pre_up, up)
			var nose_step := rad_to_deg(_ang(hd2, k.heading, up)) * k.drift_dir
			if not rail:
				_peak("slowest nose turn toward the drift side (negated, deg/tick)", -nose_step, ctx)
				if nose_step <= 0.0:
					_viol("nose turned away from the drift side in a drift (no rail)", ctx + " nose step %+.4f" % nose_step)
				if absf(absf(k.slide_angle) - k.tuning.drift_slide_target) < 1.0e-5 and absf(absf(pre_slide) - k.tuning.drift_slide_target) < 1.0e-5:
					steady_ticks += 1
				else:
					steady_ticks = 0
				if steady_ticks >= 8 and clean and step * k.drift_dir < -0.02:
					_viol("path turned away from the drift side with the slide set (no rail)", ctx + " step %+.3f" % step)
			else:
				steady_ticks = 0
				_peak("nose pushed back by a rail in a drift (deg/tick)", -nose_step, ctx)
			if sp < 8.0:
				_viol("drifting below 8 m/s", ctx)
			if flat.dot(k.heading) < 0.0:
				_viol("drifting with the nose pointing against the motion", ctx)
		else:
			steady_ticks = 0
		if pre_phase == Kart.PHASE_DRIFT and k.drift_phase == Kart.PHASE_DRIFT and not (pre_grounded and k.grounded):
			var hd3 := _carry(pre_head, pre_up, up)
			var ns := rad_to_deg(_ang(hd3, k.heading, up)) * k.drift_dir
			if ns < -1.0e-4:
				_ev("nose steered away from the drift side in the air (ticks)")
		# ---- I5: no spinning on the spot ------------------------------------------------------------------
		# (steering has no authority at a standstill: it comes on with speed, in a hop too)
		var yaw_cap := maxf(k.tuning.hop_yaw_scale, 1.0) * k.tuning.steer_rate_low * maxf(pre_sp, sp) / k.tuning.steer_full_speed + 0.05
		if k.grounded and pre_grounded and k.drift_phase != Kart.PHASE_DRIFT and maxf(pre_sp, sp) < 2.0 and absf(k.yaw_rate) > yaw_cap:
			_viol("spinning on the spot (yaw above its share of authority under 2 m/s)", ctx + " yaw %.3f, cap %.3f" % [k.yaw_rate, yaw_cap])
		if k.grounded and absf(k.yaw_rate) > 2.6:
			_viol("yaw rate above 2.6 rad/s", ctx + " yaw %.3f" % k.yaw_rate)
		# ---- I7: no speed out of a drift ---------------------------------------------------------------------
		if pre_grounded and k.grounded and sp > pre_sp + 0.02:
			var allowed := k.top_speed * maxf(k.boost_factor, pre_boost) + 0.5
			if sp > allowed:
				_peak("speed gained above top speed x boost (m/s over)", sp - allowed + 0.5, ctx)
				_viol("speed gained above the boosted top speed", ctx + " %.2f -> %.2f, allowed %.2f" % [pre_sp, sp, allowed - 0.5])
		# stage only goes up inside one drift, and by one
		if pre_phase == Kart.PHASE_DRIFT and k.drift_phase == Kart.PHASE_DRIFT and pre_dir == k.drift_dir and (k.drift_stage < pre_stage or k.drift_stage > pre_stage + 1):
			_viol("stage moved wrongly inside a drift", ctx)
		if k.drift_phase == Kart.PHASE_DRIFT and pre_phase != Kart.PHASE_DRIFT:
			_ev("drift started")
			if pre_phase != Kart.PHASE_HOP:
				_viol("drift started without a hop", ctx)
			if signf(pre_slide) * k.drift_dir < 0.0 and absf(pre_slide) > 0.01:
				_ev("drift started with the slide still on the other side")
		if k.drift_phase == Kart.PHASE_HOP and pre_phase == Kart.PHASE_UNWIND:
			_ev("hop started while unwinding")
		if k.drift_phase == Kart.PHASE_HOP and rail:
			_ev("rail tick in a hop")
		if k.drift_phase == Kart.PHASE_DRIFT and rail:
			_ev("rail tick in a drift")
			if absf(k.slide_angle) < k.tuning.drift_slide_target - 0.02:
				_ev("rail tick in the slide build-up")
			else:
				_ev("rail tick in a set drift")
		if k.drift_phase == Kart.PHASE_UNWIND and rail:
			_ev("rail tick while unwinding")
		if pre_grounded and not k.grounded and pre_phase != Kart.PHASE_NONE:
			_ev("left the ground in phase %d" % pre_phase)
		if not pre_grounded and k.grounded and k.drift_phase != Kart.PHASE_NONE:
			_ev("landed in phase %d" % k.drift_phase)
		if k.boost_factor > pre_boost + 0.01:
			boosts_seen += 1

		prev_step = step
		prev_clean = clean and in_phase and not rail

		# ---- I8: nothing left stuck ----------------------------------------------------------------------------
		if settling:
			if rail or not k.grounded:
				settle_rail = true             # (or a landing: the same goes for a kart that has just come down)
			if k.grounded and not k.respawning and k.drift_phase != Kart.PHASE_HOP:
				settle_clean += 1
			if settle_clean >= settle_need:
				var stuck := ""
				if k.drift_phase != Kart.PHASE_NONE:
					stuck += " phase %d" % k.drift_phase
				if k.slide_angle != 0.0:
					stuck += " slide %.2f deg" % rad_to_deg(k.slide_angle)
				if k.drift_dir != 0 or k.hop_dir != 0 or k.hop_left != 0.0 or k.drift_stage != 0 or k.drift_level != 0.0 or k.drift_bonus != 0.0:
					stuck += " drift state"
				# (off a rail the kart is back in plain driving, where grip takes its own time)
				if sp > 5.0 and not settle_rail:
					var off := absf(rad_to_deg(_ang(k.heading, flat / sp, up)))
					if off > (1.0 if strict_end else 6.0):
						stuck += " nose %.2f deg off the path" % off
				if not stuck.is_empty():
					_viol("not neutral %.2f s after release" % (settle_need / 120.0) + (" (rail touched meanwhile)" if settle_rail else ""), ctx + " ->" + stuck)
				break
		i += 1
	k.free()


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seeds="):
			_seeds = int(a.substr(6))
		elif a.begins_with("only="):
			_only = a.substr(5)
		elif a.begins_with("seed="):
			_one_seed = int(a.substr(5))
		elif a.begins_with("trace="):
			var p := a.substr(6).split(":")
			_trace_from = int(p[0])
			_trace_to = int(p[1])
		elif a.begins_with("seconds="):
			_episode_s = float(a.substr(8))
		elif a == "verbose=1":
			verbose = true
	var plane := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 3000.0).straight(8000.0).build(false)
	var railed := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(8000.0).build(false)
	var coil := Level.make_track()
	var f: Dictionary = Level.make_features()
	# label, track, s0, x0, v0, strict end (steer 0 for the settle second)
	var cases: Array = [
		["flat_plane", plane, 4000.0, 0.0, 40.0, true],
		["flat_plane_slow", plane, 4000.0, 0.0, 18.0, true],
		["flat_railed", railed, 500.0, 0.0, 40.0, false],
		["flat_railed_edge", railed, 500.0, 5.5, 40.0, false],
		["coil_grid", coil, 20.0, 0.0, 40.0, false],
		["coil_capacitor_banked", coil, float(f["cap_in"]) + 10.0, 0.0, 40.0, false],
		["coil_ac_wave", coil, float(f["ac_1"]) - 10.0, 0.0, 40.0, false],
		["coil_loop", coil, float(f["loop_in"]) - 15.0, 0.0, 40.0, false],
		["coil_loop_top", coil, float(f["loop_in"]) + 45.0, 0.0, 40.0, false],
		["coil_twist_in", coil, float(f["coil_twist_in"]) - 5.0, 0.0, 40.0, false],
		["coil_wrap", coil, float(f["wrap_in"]) + 30.0, 0.0, 40.0, false],
		["coil_wrap_late", coil, float(f["wrap_in"]) + 150.0, 0.0, 40.0, false],
		["coil_ramp_gap", coil, float(f["ramp"]) - 35.0, 0.0, 40.0, false],
		["coil_ramp_gap_close", coil, float(f["ramp"]) + 5.0, 0.0, 40.0, false],
		["coil_corkscrew", coil, float(f["cork_in"]) - 5.0, 0.0, 40.0, false],
		["coil_upside_down", coil, float(f["inv_in"]) - 15.0, 0.0, 40.0, false],
		["coil_upside_down_mid", coil, float(f["inv_in"]) + 60.0, 0.0, 40.0, false],
		["coil_live_wire", coil, float(f["live_1"]) - 25.0, 0.0, 40.0, false],
		["coil_reactor_banked", coil, float(f["dive_in"]) - 20.0, 0.0, 40.0, false],
		["coil_hairpin", coil, float(f["hair_in"]) - 20.0, 0.0, 40.0, false],
	]
	verbose = verbose or not _only.is_empty() or _one_seed >= 0
	var per_label: Dictionary = {}
	for c: Array in cases:
		if not _only.is_empty() and c[0] != _only:
			continue
		var before := _ticks
		var before_v := 0
		for kk: String in _counts:
			before_v += int(_counts[kk])
		for sd in (range(1, _seeds + 1) if _one_seed < 0 else [_one_seed]):
			for persona in 4:
				_episode(c[0], c[1], c[2], c[3], c[4], sd, persona, c[5])
		var after_v := 0
		for kk: String in _counts:
			after_v += int(_counts[kk])
		per_label[c[0]] = [_ticks - before, after_v - before_v]
	print("  %d seeds x 4 input styles x %d places, %.0f s of abuse each plus the settle: %d ticks (driving %d, hop %d, drift %d, unwind %d)" % [_seeds, per_label.size(), _episode_s, _ticks,
			_phase_ticks[0], _phase_ticks[1], _phase_ticks[2], _phase_ticks[3]])
	if verbose:
		print("coverage:")
		var ev_keys := _events.keys()
		ev_keys.sort()
		for e: String in ev_keys:
			print("    %-62s %d" % [e, _events[e]])
	else:
		print("  drifts started %d; rail ticks in a hop / slide build-up / set drift / unwind: %d / %d / %d / %d; left the ground mid-drift %d times" % [
				int(_events.get("drift started", 0)), int(_events.get("rail tick in a hop", 0)), int(_events.get("rail tick in the slide build-up", 0)),
				int(_events.get("rail tick in a set drift", 0)), int(_events.get("rail tick while unwinding", 0)), int(_events.get("left the ground in phase 2", 0))])
	var total := 0
	for v: String in _counts:
		total += int(_counts[v])
	if total > 0 or verbose:
		print("ticks and violations per case:")
		for l: String in per_label:
			print("    %-26s %8d ticks  %d violations" % [l, per_label[l][0], per_label[l][1]])
		print("violations per case and kind:")
		var bk := _by_case.keys()
		bk.sort()
		for b: String in bk:
			print("    %-100s %d" % [b, _by_case[b]])
	print("  peaks:")
	var mk := _max.keys()
	mk.sort()
	for m: String in mk:
		print("    %-72s %.3f%s" % [m, _max[m], ("   at " + str(_max_ctx[m])) if verbose else ""])
	var vk := _counts.keys()
	vk.sort()
	for v: String in vk:
		print("  - %s: %d" % [v, _counts[v]])
		for ex: String in _examples[v]:
			print("        e.g. ", ex)
	# the fuzz must really have been at the rails, in the air and through every phase
	var thin := ""
	for need: String in ["drift started", "hop started while unwinding", "rail tick in a hop", "rail tick in a drift", "rail tick while unwinding", "left the ground in phase 2"]:
		if int(_events.get(need, 0)) == 0 and _only.is_empty() and _one_seed < 0:
			thin += " [%s]" % need
	if not thin.is_empty():
		print("  - the fuzz never produced:%s" % thin)
		total += 1
	if total == 0:
		print("TEST kart_drift_abuse: PASS")
		quit(0)
	else:
		print("TEST kart_drift_abuse: FAIL %d violation(s)" % total)
		quit(1)
