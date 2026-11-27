extends RefCounted
## Helpers shared by the kart and race fuzz tests (preload this file; it has no
## class_name so no --import is needed).
##
##   const QA := preload("res://tests/kart_fuzz_lib.gd")
##   var d := QA.FuzzDriver.new(kart, track, seed, persona)
##   var c := QA.Checker.new(kart, track)       # c.after_tick() once per tick
##
## FuzzDriver is a "clumsy human": a seeded stream of inputs written to the kart's in_*
## fields, exactly what PlayerDriver writes (plus respawn presses with PlayerDriver's
## own gating). Checker holds the per-tick invariants of DESIGN.md section 6.

const DT := 1.0 / 120.0

enum Persona { RANDOM, LEADFOOT_LOCK, DRIFT_SPAM, REVERSER, EDGE_HUGGER, WRONG_WAY, SUNDAY, STOPPER, COUNT }
const PERSONA_NAMES: Array[String] = ["random", "leadfoot_lock", "drift_spam", "reverser", "edge_hugger", "wrong_way", "sunday", "stopper"]


class FuzzDriver extends RefCounted:
	var kart: Kart
	var track: TrackPath
	var rng := RandomNumberGenerator.new()
	var persona: int = 0
	var respawn_rate: float = 0.0        ## presses per second (Poisson)
	var enabled: bool = true
	var recover: bool = false            ## true: a plain "hold throttle, steer for the middle" human
	var recover_steer: bool = true       ## false with recover: throttle only, hands off the stick
	var recover_brake_first: bool = false ## with recover_steer: slow down before turning round
	var recover_turn_speed: float = 9.0
	var respawn_presses: int = 0
	var ticks: int = 0

	var _left: float = 0.0
	var _thr: float = 0.0
	var _brk: float = 0.0
	var _str: float = 0.0
	var _drift: bool = false
	var _od: bool = false
	var _side: float = 1.0
	var _phase: int = 0
	var _burst: float = 0.0
	var _uturn: float = 0.0

	func _init(p_kart: Kart, p_track: TrackPath, seed_value: int, p_persona: int) -> void:
		kart = p_kart
		track = p_track
		persona = p_persona
		rng.seed = seed_value

	# steering toward lane x (dir = +1 with the lap, -1 against it), as a human would
	func lane_steer(lane: float, dir: float) -> float:
		var k := kart
		var fr := track.frame_at(k.s)
		var fwd_t := -fr.basis.z * dir
		var right_t := fr.basis.x * dir
		var nose := atan2(k.heading.dot(right_t), k.heading.dot(fwd_t))
		var v := absf(k.speed)
		var look := clampf(v * 0.45, 8.0, 24.0)
		var want := atan2(lane * dir - k.x * dir, look)
		var bend := -track.curv_yaw_at(k.s + dir * v * 0.2) * dir
		var rate := 3.0 * (want - nose) + bend * v
		var st := clampf(rate / maxf(k.tuning.steer_rate_at(v), 0.1), -1.0, 1.0)
		# reversing flips the steering sense in the kart
		return st if k.speed >= -0.5 else -st

	func update(dt: float) -> void:
		var k := kart
		ticks += 1
		if not enabled:
			k.in_throttle = 0.0
			k.in_brake = 0.0
			k.in_steer = 0.0
			k.in_drift = false
			k.in_overdrive = false
			return
		if recover:
			k.in_throttle = 1.0
			k.in_brake = 0.0
			k.in_steer = 0.0
			if recover_steer:
				# pointing back up the lap: full lock toward the side with more room, and
				# hold it until the nose is round; then steer for the middle
				var fr := track.frame_at(k.s)
				if k.heading.dot(-fr.basis.z) < 0.2:
					if _uturn == 0.0:
						# turn the short way round; dead backwards: toward the side with more room
						var side := k.heading.cross(k.up_dir)
						var toward_fwd := side.dot(-fr.basis.z)
						if absf(toward_fwd) > 0.25:
							_uturn = signf(toward_fwd)
						else:
							var room := -fr.basis.x * (1.0 if k.x >= 0.0 else -1.0)
							_uturn = 1.0 if side.dot(room) >= 0.0 else -1.0
					k.in_steer = _uturn if k.speed >= -0.5 else -_uturn
					if recover_brake_first and k.vel.dot(-fr.basis.z) < -recover_turn_speed:
						k.in_throttle = 0.0
						k.in_brake = 1.0 if k.speed > 0.5 else 0.0
					elif recover_brake_first and absf(k.speed) > recover_turn_speed:
						k.in_throttle = 0.0
				else:
					_uturn = 0.0
					k.in_steer = lane_steer(0.0, 1.0)
			k.in_drift = false
			k.in_overdrive = false
			return
		_left -= dt
		if _left <= 0.0:
			_decide()
		match persona:
			Persona.EDGE_HUGGER:
				var hw := track.half_width_at(k.s)
				_str = lane_steer(_side * (hw + 0.25), 1.0)
			Persona.WRONG_WAY:
				_str = lane_steer(_side * 2.0, -1.0)
			Persona.SUNDAY:
				if _burst <= 0.0:
					_str = lane_steer(_side * 3.0, 1.0)
				else:
					_burst -= dt
			Persona.STOPPER:
				if _phase == 0:
					_str = lane_steer(_side * 3.0, 1.0)
			Persona.DRIFT_SPAM:
				if rng.randf() < 0.25:
					_drift = not _drift
				if rng.randf() < 0.5:
					_od = not _od
		k.in_throttle = _thr
		k.in_brake = _brk
		k.in_steer = _str
		k.in_drift = _drift
		k.in_overdrive = _od
		# the respawn button, gated exactly as PlayerDriver does it
		if respawn_rate > 0.0 and rng.randf() < respawn_rate * dt and not k.control_locked and not k.respawning:
			respawn_presses += 1
			k.respawn()

	func _pick(values: Array) -> float:
		return float(values[rng.randi() % values.size()])

	func _decide() -> void:
		match persona:
			Persona.RANDOM:
				_left = rng.randf_range(0.05, 1.2)
				_thr = _pick([0.0, 1.0, 1.0, 1.0, rng.randf()])
				_brk = _pick([0.0, 0.0, 0.0, 1.0, rng.randf()])
				_str = _pick([-1.0, -1.0, 0.0, 1.0, 1.0, rng.randf_range(-1.0, 1.0)])
				_drift = rng.randf() < 0.4
				_od = rng.randf() < 0.3
			Persona.LEADFOOT_LOCK:
				_left = rng.randf_range(1.0, 6.0)
				_thr = 1.0
				_brk = 0.0
				_str = _pick([-1.0, 1.0])
				_drift = rng.randf() < 0.3
				_od = true
			Persona.DRIFT_SPAM:
				_left = rng.randf_range(0.2, 2.0)
				_thr = 1.0
				_brk = 0.0
				_str = _pick([-1.0, 0.0, 1.0, rng.randf_range(-1.0, 1.0)])
			Persona.REVERSER:
				_left = rng.randf_range(0.5, 5.0)
				_phase = 1 - _phase
				_thr = 1.0 if _phase == 0 else 0.0
				_brk = 0.0 if _phase == 0 else 1.0
				_str = _pick([-1.0, 0.0, 0.0, 1.0, rng.randf_range(-1.0, 1.0)])
				_drift = rng.randf() < 0.2
				_od = rng.randf() < 0.2
			Persona.EDGE_HUGGER:
				_left = rng.randf_range(3.0, 20.0)
				_side = -_side if rng.randf() < 0.5 else _side
				_thr = _pick([1.0, 1.0, 0.6])
				_brk = 0.0
				_drift = false
				_od = rng.randf() < 0.3
			Persona.WRONG_WAY:
				_left = rng.randf_range(2.0, 12.0)
				_side = _pick([-1.0, 0.0, 1.0])
				_thr = 1.0
				_brk = 0.0
				_drift = rng.randf() < 0.15
				_od = rng.randf() < 0.3
			Persona.SUNDAY:
				_left = rng.randf_range(0.8, 5.0)
				_side = _pick([-1.0, 0.0, 1.0])
				_thr = 1.0
				_brk = 0.0
				_drift = false
				_od = rng.randf() < 0.5
				if rng.randf() < 0.45:
					# a mishap: a burst of nonsense
					_burst = rng.randf_range(0.2, 1.3)
					_left = _burst
					_str = _pick([-1.0, 1.0, rng.randf_range(-1.0, 1.0)])
					_thr = _pick([0.0, 1.0, 1.0])
					_brk = _pick([0.0, 0.0, 1.0])
					_drift = rng.randf() < 0.5
			Persona.STOPPER:
				# drive, stop dead, maybe reverse, go again
				_phase = (_phase + 1) % 3
				_side = _pick([-1.0, 0.0, 1.0])
				_od = rng.randf() < 0.3
				_drift = false
				if _phase == 0:
					_left = rng.randf_range(0.6, 5.0)
					_thr = 1.0
					_brk = 0.0
				elif _phase == 1:
					_left = rng.randf_range(0.8, 2.5)
					_thr = 0.0
					_brk = 0.0 if kart.speed < 0.5 else 1.0
					_str = 0.0
				else:
					_left = rng.randf_range(0.3, 4.0)
					_thr = 0.0
					_brk = 1.0
					_str = _pick([-1.0, 0.0, 0.0, 1.0])


## Per-tick invariants of one kart. Call after_tick() once after every Kart.tick().
class Checker extends RefCounted:
	var kart: Kart
	var track: TrackPath
	var label: String = ""
	var fails: Array[String] = []
	var max_fails: int = 12
	var tick: int = 0
	var solo: bool = true                ## no other karts: nothing but the kart itself moves it

	# statistics
	var respawns: int = 0
	var falls: int = 0
	var max_fwd_teleport: float = 0.0    ## largest forward jump of progress in one tick
	var max_back_teleport: float = 0.0
	var max_boost: float = 0.0
	var max_speed: float = 0.0
	var min_h: float = 0.0
	var max_h: float = 0.0
	var max_air: float = 0.0
	var batteries: int = 0
	var s_visited: PackedByteArray = PackedByteArray()    ## per metre: grounded there at least once
	var stopped_at: PackedByteArray = PackedByteArray()   ## per metre: stood still there
	var reversed_at: PackedByteArray = PackedByteArray()  ## per metre: drove backwards there

	var snaps: int = 0                   ## ticks in which the kart moved more than 1 m sideways without a respawn
	var max_snap: float = 0.0
	var snap_note: String = ""
	var _prev_x: float = 0.0
	var _prev_progress: float = 0.0
	var _prev_s: float = 0.0
	var _prev_charge: float = 0.0
	var _prev_od: bool = false
	var _prev_respawning: bool = false
	var _resp_flag: bool = false
	var _fell_flag: bool = false
	var _bat_flag: int = -1
	var _since_respawn: float = 99.0
	var _bumped: bool = false
	var _ground_progress: float = 0.0
	var _ground_s: float = 0.0

	func _init(p_kart: Kart, p_track: TrackPath, p_label: String = "") -> void:
		kart = p_kart
		track = p_track
		label = p_label
		var n := int(ceil(track.length)) + 1
		s_visited.resize(n)
		stopped_at.resize(n)
		reversed_at.resize(n)
		kart.respawned.connect(func() -> void:
			_resp_flag = true
			respawns += 1)
		kart.fell_off.connect(func() -> void:
			_fell_flag = true
			falls += 1)
		kart.battery_collected.connect(func(kind: int, _c: float) -> void:
			_bat_flag = kind
			batteries += 1)
		resync()

	func resync() -> void:
		_prev_x = kart.x
		_prev_progress = kart.progress
		_prev_s = kart.s
		_prev_charge = kart.overdrive_charge
		_prev_od = kart.overdrive_active
		_prev_respawning = kart.respawning
		_resp_flag = false
		_fell_flag = false
		_bat_flag = -1
		if kart.grounded:
			_ground_progress = kart.progress
			_ground_s = kart.s

	func note_bump() -> void:
		_bumped = true

	func fail(msg: String) -> void:
		if fails.size() < max_fails:
			fails.append("[%s tick %d s=%.2f x=%.2f h=%.2f v=%.2f %s] %s" % [label, tick, kart.s, kart.x, kart.h, kart.speed,
					track.section_of(kart.s), msg])

	func after_tick() -> void:
		tick += 1
		var k := kart
		var t := k.tuning
		# ---- finite ---------------------------------------------------------------------
		if not (k.pos.is_finite() and k.vel.is_finite() and k.heading.is_finite() and k.up_dir.is_finite()
				and is_finite(k.s) and is_finite(k.x) and is_finite(k.h) and is_finite(k.speed) and is_finite(k.slip)
				and is_finite(k.progress) and is_finite(k.boost_factor) and is_finite(k.overdrive_charge)
				and is_finite(k.drift_level) and is_finite(k.boost_time) and is_finite(k.yaw_rate)):
			fail("non-finite state")
			resync()
			return
		# ---- frame ----------------------------------------------------------------------
		if absf(k.heading.length() - 1.0) > 1.0e-3:
			fail("heading is not unit length (%.5f)" % k.heading.length())
		if absf(k.heading.dot(k.up_dir)) > 2.0e-3:
			fail("heading is not in the road plane (dot up = %.4f)" % k.heading.dot(k.up_dir))
		if k.s < 0.0 or k.s >= track.length + 1.0e-3:
			fail("s out of range")
		# ---- ground ---------------------------------------------------------------------
		var hw := track.half_width_at(k.s)
		if k.grounded:
			if absf(k.h) > 1.0e-5:
				fail("grounded with h = %.4f" % k.h)
			if not track.has_surface(k.s):
				fail("grounded where there is no road")
			if absf(k.x) > hw + t.edge_margin + 1.0e-3:
				fail("grounded beyond the edge (|x| %.2f, half width %.2f)" % [absf(k.x), hw])
			var sd := 1 if k.x > 0.0 else -1
			# the rail's line (flared where a rail begins); a kart that met a rail's plain
			# end while already in its line is eased in over a few ticks
			var rail := hw + track.rail_out_at(k.s, sd) - t.radius
			if track.has_wall(k.s, sd) and absf(k.x) > rail + 1.0e-2 and not k._rail_ease:
				fail("grounded through a rail (|x| %.3f, limit %.3f)" % [absf(k.x), rail])
			var vu := k.vel.dot(k.up_dir)
			if absf(vu) > 0.05 + absf(k.speed) * 0.02:
				fail("grounded with velocity along up (%.3f)" % vu)
			var i := clampi(int(k.s), 0, s_visited.size() - 1)
			s_visited[i] = 1
			if absf(k.speed) < 0.05 and k.vel.length() < 0.05:
				stopped_at[i] = 1
			if k.speed < -2.0:
				reversed_at[i] = 1
		else:
			if k.h < -t.fall_depth - 1.0e-3:
				fail("under the road by %.2f m after a tick (no respawn)" % -k.h)
			if k.air_time > t.max_air_time + 2.0 * DT:
				fail("airborne for %.2f s" % k.air_time)
		min_h = minf(min_h, k.h)
		max_h = maxf(max_h, k.h)
		max_air = maxf(max_air, k.air_time)
		# ---- drift / boost / meter ------------------------------------------------------------
		if k.drift_stage < 0 or k.drift_stage > 3:
			fail("drift_stage %d" % k.drift_stage)
		if k.drift_level < 0.0 or k.drift_level > 3.0 + 1.0e-6:
			fail("drift_level %.3f" % k.drift_level)
		if k.drift_dir == 0 and (k.drift_stage != 0 or k.drift_level != 0.0):
			fail("drift stage %d / level %.2f while not drifting" % [k.drift_stage, k.drift_level])
		if k.drift_dir < -1 or k.drift_dir > 1:
			fail("drift_dir %d" % k.drift_dir)
		# ---- the slide (hop, drift, unwind) ---------------------------------------------------
		if (k.drift_dir != 0) != (k.drift_phase == Kart.PHASE_DRIFT):
			fail("drift_dir %d in phase %d" % [k.drift_dir, k.drift_phase])
		if k.drift_phase != Kart.PHASE_HOP and (k.hop_left != 0.0 or k.hop_dir != 0):
			fail("hop state left over outside a hop (hop_left %.3f, hop_dir %d)" % [k.hop_left, k.hop_dir])
		if k.drift_phase == Kart.PHASE_NONE and k.slide_angle != 0.0:
			fail("slide angle %.2f deg left over while driving normally" % rad_to_deg(k.slide_angle))
		# a kart is never further sideways than a slide goes: a rail or a landing that
		# leaves it more sideways than that knocks it out of the slide (Kart._knock_out)
		if not is_finite(k.slide_angle) or absf(k.slide_angle) > t.drift_slide_max() + 1.0e-3:
			fail("slide angle %.1f deg (the most a slide goes is %.1f)" % [rad_to_deg(k.slide_angle), rad_to_deg(t.drift_slide_max())])
		if solo and k.grounded and k.drift_phase != Kart.PHASE_NONE:      # (alone: another kart's bump is not the slide's doing)
			var flat := k.vel - k.up_dir * k.vel.dot(k.up_dir)
			if k.speed > 10.0 and flat.length() > 10.0 and flat.normalized().dot(k.heading) < cos(t.drift_slide_max() + deg_to_rad(15.0)):
				fail("in a slide (phase %d) with the nose %.0f deg off the direction of travel" % [k.drift_phase, rad_to_deg(flat.normalized().angle_to(k.heading))])
		var max_factor: float = t.drift_boost_factor[2] + t.overdrive_bonus + 1.0e-4
		if k.boost_factor < 1.0 - 1.0e-6 or k.boost_factor > max_factor:
			fail("boost_factor %.4f outside [1, %.2f]" % [k.boost_factor, max_factor])
		max_boost = maxf(max_boost, k.boost_factor)
		if k.boost_time < 0.0 or k.boost_time > 2.0 + 1.0e-4:
			fail("boost_time %.3f" % k.boost_time)
		if k.overdrive_charge < 0.0 or k.overdrive_charge > 1.0 + 1.0e-6:
			fail("overdrive_charge %.4f" % k.overdrive_charge)
		var d_charge := k.overdrive_charge - _prev_charge
		if _bat_flag >= 0:
			var want: float = t.battery_power_cell if _bat_flag == 1 else t.battery_cell
			var drain := DT / t.overdrive_duration if (k.overdrive_active or _prev_od) else 0.0
			var expect := minf(_prev_charge + want, 1.0)
			# a battery during Overdrive: the tick may also have drained one step
			if absf(k.overdrive_charge - expect) > drain + 1.0e-5:
				fail("battery kind %d changed the meter %.4f -> %.4f (expected %.4f)" % [_bat_flag, _prev_charge, k.overdrive_charge, expect])
		elif d_charge > 1.0e-7:
			fail("meter rose by %.5f with no battery" % d_charge)
		elif d_charge < -1.0e-7 and not (k.overdrive_active or _prev_od):
			fail("meter fell by %.5f outside Overdrive" % -d_charge)
		if k.overdrive_active and not _prev_od and _prev_charge < 1.0 - 1.0e-6:
			fail("Overdrive started with the meter at %.3f" % _prev_charge)
		# ---- speed --------------------------------------------------------------------------------
		var sp := k.vel.length()
		max_speed = maxf(max_speed, sp)
		if solo and sp > k.top_speed * max_factor + 12.0:
			fail("speed %.1f m/s" % sp)
		# ---- progress and teleports ---------------------------------------------------------------
		var dp := k.progress - _prev_progress
		var ds_ := track.s_diff(k.s, _prev_s)
		if absf(dp - ds_) > 0.02:
			fail("progress moved %.3f but s moved %.3f" % [dp, ds_])
		if _resp_flag:
			max_back_teleport = minf(max_back_teleport, dp)
			var adv := k.progress - _ground_progress
			max_fwd_teleport = maxf(max_fwd_teleport, adv)
			if adv > 30.0:
				fail("a respawn put the kart %.1f m FURTHER DOWN the lap than where it left the road (left at s=%.1f, was at s=%.1f, now s=%.1f)" % [adv, _ground_s, _prev_s, k.s])
			# on the road, centred, stopped, facing down the road
			if not k.grounded or not track.has_surface(k.s) or absf(k.x) > 1.0e-3 or absf(k.h) > 1.0e-5:
				fail("respawn did not land on the middle of the road")
			if k.heading.dot(track.fwd_at(k.s)) < 0.999:
				fail("respawn faces the wrong way (dot %.3f)" % k.heading.dot(track.fwd_at(k.s)))
			if k.vel.length() > 1.0e-3:
				fail("respawn is not stopped")
			if not track.has_surface(k.s + 3.0):
				fail("respawn within 3 m of a gap")
			if _fell_flag and _since_respawn < t.respawn_time and solo and not _bumped:
				fail("fell again %.2f s after a respawn (respawn loop)" % _since_respawn)
			_since_respawn = 0.0
			_bumped = false
		else:
			_since_respawn += DT
			var dx := absf(k.x - _prev_x)
			if dx > 1.0:
				snaps += 1
				if dx > max_snap:
					max_snap = dx
					snap_note = "%s tick %d: x %.2f -> %.2f at s=%.1f (%s)" % [label, tick, _prev_x, k.x, k.s, track.section_of(k.s)]
			# one tick of driving cannot cover more than this
			var limit := sp * DT * 2.6 + 0.05
			if absf(dp) > limit and solo:
				fail("progress jumped %.2f m in a tick at %.1f m/s" % [dp, sp])
		if k.grounded:
			_ground_progress = k.progress
			_ground_s = k.s
		resync()


## A plain scripted driver: a Callable(kart, time) -> Dictionary {throttle, brake, steer,
## drift, overdrive, respawn} evaluated every tick. Missing keys are 0 / false.
class ScriptedDriver extends RefCounted:
	var kart: Kart
	var fn: Callable
	var time: float = 0.0
	var _resp_prev: bool = false

	func _init(p_kart: Kart, p_fn: Callable) -> void:
		kart = p_kart
		fn = p_fn

	func update(dt: float) -> void:
		var k := kart
		var d: Dictionary = fn.call(k, time)
		time += dt
		k.in_throttle = float(d.get("throttle", 0.0))
		k.in_brake = float(d.get("brake", 0.0))
		k.in_steer = float(d.get("steer", 0.0))
		k.in_drift = bool(d.get("drift", false))
		k.in_overdrive = bool(d.get("overdrive", false))
		var resp := bool(d.get("respawn", false))
		if resp and not _resp_prev and not k.control_locked and not k.respawning:
			k.respawn()
		_resp_prev = resp


## One real Kart alone under a real RaceManager, already past GO. Returns [race, kart].
## Free the race when done (the kart is its child).
static func solo_race(track: TrackPath, placements: Dictionary, laps: int = 1000000) -> Array:
	var race := RaceManager.new()
	race.total_laps = laps
	race.setup(track, placements)
	var kart := Kart.new()
	kart.visuals_enabled = false
	kart.auto_tick = false
	kart.is_player = true
	kart.display_name = "VOLT"
	race.add_child(kart)
	race.add_kart(kart, {"name": "VOLT", "skill": 0.7, "pace": 1.0, "is_player": true})
	race.start_race()
	while race.state != RaceManager.State.RACING:
		race.tick(DT)
	return [race, kart]


## Steering toward lane x going with the lap, as FuzzDriver.lane_steer does it.
static func lane_steer(track: TrackPath, k: Kart, lane: float) -> float:
	var fr := track.frame_at(k.s)
	var fwd_t := -fr.basis.z
	var right_t := fr.basis.x
	var nose := atan2(k.heading.dot(right_t), k.heading.dot(fwd_t))
	var v := absf(k.speed)
	var look := clampf(v * 0.45, 8.0, 24.0)
	var want := atan2(lane - k.x, look)
	var bend := -track.curv_yaw_at(k.s + v * 0.2)
	var rate := 3.0 * (want - nose) + bend * v
	return clampf(rate / maxf(k.tuning.steer_rate_at(v), 0.1), -1.0, 1.0)
