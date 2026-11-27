extends SceneTree
## Drift, the rules (DESIGN.md section 6): the hop and what its landing turns into, the
## side lock, the three stages and their thresholds, steering in a drift, the boost each
## stage pays out, the ways a drift ends without one, chained drifts, and the invariant
## that the direction of travel never jumps (press, landing, release, cancel, chain, a
## rail, leaving the ground and coming down again). Then the same drift on banked,
## upside-down, looping and twisting road. What a rail does to a kart in a slide (and
## that it never leaves it sideways or backwards) is in test_kart_drift_rails.gd.
## The shape of the drift in numbers (how late it bites, how far it turns) is asserted
## by test_kart_drift_feel.gd. Most of this runs on a 400 m wide flat plane.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _plane: TrackPath
var _stages: Array = []
var _starts: Array = []
var _boosts: Array = []
var _ends: Array = []


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# a kart doing `speed` on `track`, throttle held
func _kart_on(track: TrackPath, s0: float, speed: float) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, 0.0)
	k.vel = k.heading * speed
	k.in_throttle = 1.0
	_stages = []
	_starts = []
	_boosts = []
	_ends = []
	k.drift_started.connect(func(dir: int) -> void: _starts.append(dir))
	k.drift_stage_changed.connect(func(stage: int) -> void: _stages.append(stage))
	k.boost_started.connect(func(kind: StringName, stage: int) -> void: _boosts.append([kind, stage]))
	k.drift_ended.connect(func(stage: int) -> void: _ends.append(stage))
	k.tick(DT)
	return k


func _kart(speed: float) -> Kart:
	return _kart_on(_plane, 300.0, speed)


# ticks of hop a press gives
func _hop_ticks(t: KartTuning) -> int:
	return int(ceil(t.hop_time / DT - 1.0e-6))


# Presses drift with the stick toward `dir`, rides the hop out, then holds `steer_after`
# (relative to the drift side: +1 = into it) for `seconds` of drift. Returns the time
# after the landing at which each stage was reached.
func _drift(k: Kart, dir: int, steer_after: float, seconds: float) -> Array:
	var times: Array = [-1.0, -1.0, -1.0]
	k.in_drift = true
	k.in_steer = float(dir)
	for _i in _hop_ticks(k.tuning):
		k.tick(DT)
	var n := int(round(seconds * 120.0))
	for i in n:
		k.in_steer = steer_after * dir
		k.tick(DT)
		for st in 3:
			if float(times[st]) < 0.0 and k.drift_stage >= st + 1:
				times[st] = (i + 1) * DT
	return times


# direction of travel in the road plane, as an angle against the road's own direction (+ = right)
func _course(k: Kart) -> float:
	var fr := k.track.frame_at(k.s)
	return atan2(k.vel.dot(fr.basis.x), k.vel.dot(-fr.basis.z))


# Watches the direction of travel from tick to tick: the largest change of its per-tick
# change is the largest jump (a kart turning steadily shows none).
class Watch extends RefCounted:
	var kart: Kart
	var last := Vector3.ZERO
	var step := 0.0
	var jump := 0.0              # largest jump so far, radians
	var jump_at := -1
	var n := 0
	var skip := 0                # ticks to leave out (a rail's own bounce)

	func _init(k: Kart) -> void:
		kart = k
		last = _dir()

	func _dir() -> Vector3:
		var f := kart.vel - kart.up_dir * kart.vel.dot(kart.up_dir)
		return f.normalized() if f.length() > 0.5 else last

	# `bounced`: something outside the drift turned the kart's motion on this tick (a
	# rail's bounce): this tick and the next do not count
	func tick(bounced: bool = false) -> void:
		kart.tick(1.0 / 120.0)
		var d := _dir()
		var st := last.signed_angle_to(d, -kart.up_dir)
		if bounced:
			skip = 2
		if skip > 0 or n == 0:
			skip = maxi(skip - 1, 0)
		elif absf(st - step) > jump:
			jump = absf(st - step)
			jump_at = n
		step = st
		last = d
		n += 1


func _initialize() -> void:
	_plane = TrackBuilder.new(Transform3D.IDENTITY, 1.0, 200.0).straight(1500.0).build(false)
	_test_hop()
	_test_landing()
	_test_stages()
	_test_steering()
	_test_payout()
	_test_endings()
	_test_chain()
	_test_never_jumps()
	_test_any_road()
	if _fails.is_empty():
		print("TEST kart_drift: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_drift: FAIL %d problem(s)" % _fails.size())
		quit(1)


# The press: a hop of hop_time in which the path is frozen, the first stick input locks
# the side, and the nose swings toward it whatever the stick does afterwards.
func _test_hop() -> void:
	var tune := KartTuning.new()
	var hop := _hop_ticks(tune)
	for dir: int in [-1, 1]:
		var k := _kart(40.0)
		var d0 := k.vel.normalized()
		var h0 := k.heading
		k.in_drift = true
		k.in_steer = float(dir)
		k.tick(DT)
		_check(k.drift_phase == Kart.PHASE_HOP and k.hop_dir == dir and k.hop_left > 0.0,
				"hop: after the press tick phase %d, hop_dir %d, hop_left %.3f" % [k.drift_phase, k.hop_dir, k.hop_left])
		_check(k.drift_dir == 0 and _starts.is_empty(), "hop: the drift started on the press tick, before the hop landed")
		# the stick is ignored once the side is locked: hold it the other way
		var worst := 0.0
		for i in hop - 1:
			_check(k.hop_left > 0.0 and k.drift_phase == Kart.PHASE_HOP, "hop: over after %d ticks, expected %d" % [i + 1, hop])
			k.in_steer = -float(dir)
			k.tick(DT)
			worst = maxf(worst, rad_to_deg(d0.angle_to(k.vel.normalized())))
		_check(worst < 0.01, "hop: the direction of travel moved %.3f deg during the hop" % worst)
		_check(k.hop_left == 0.0 and k.hop_dir == 0, "hop: still hopping after %d ticks (hop_left %.3f)" % [hop, k.hop_left])
		_check(k.drift_dir == dir and _starts == [dir], "hop: landing with the button held gave drift_dir %d, signals %s" % [k.drift_dir, str(_starts)])
		_check(k.drift_stage == 0 and k.drift_level == 0.0, "hop: charge built during the hop (level %.3f)" % k.drift_level)
		# the nose turned toward the side at hop_yaw_scale x the normal steering rate
		var turned := h0.signed_angle_to(k.heading, -k.up_dir) * dir
		var want := tune.hop_yaw_scale * tune.steer_rate_at(40.0) * hop * DT
		_check(absf(turned - want) < 0.01, "hop: the nose turned %.1f deg toward the side, expected %.1f" % [rad_to_deg(turned), rad_to_deg(want)])
		_check(absf(k.slide_angle * dir - turned) < 1.0e-3, "hop: slide angle %.2f deg at landing, the nose gained %.2f" % [rad_to_deg(k.slide_angle), rad_to_deg(turned)])
		_check(absf(k.speed - 40.0) < 0.2, "hop: the speed reading fell to %.1f in the hop (it is the speed along the path)" % k.speed)
		k.free()
	# no stick at the press: the first stick input during the hop still picks the side
	var k2 := _kart(40.0)
	k2.in_drift = true
	for _i in 10:
		k2.tick(DT)
	_check(k2.drift_phase == Kart.PHASE_HOP and k2.hop_dir == 0, "hop: a side was locked with no stick")
	k2.in_steer = tune.drift_steer_min * 0.6
	k2.tick(DT)
	_check(k2.hop_dir == 0, "hop: stick %.2f (below drift_steer_min) locked a side" % (tune.drift_steer_min * 0.6))
	k2.in_steer = -0.6
	k2.tick(DT)
	_check(k2.hop_dir == -1, "hop: stick -0.6 during the hop did not lock the left side")
	for _i in hop:
		k2.tick(DT)
	_check(k2.drift_dir == -1, "hop: a side picked late in the hop did not give a drift (drift_dir %d)" % k2.drift_dir)
	k2.free()
	# not during the countdown, not in the air; a press in the air is acted on at touchdown
	var k3 := _kart(30.0)
	k3.control_locked = true
	k3.in_drift = true
	k3.in_steer = 1.0
	k3.tick(DT)
	_check(k3.drift_phase == Kart.PHASE_NONE and k3.drift_dir == 0, "hop: a hop started while the controls were locked")
	k3.free()
	var k4 := _kart(40.0)
	k4.grounded = false
	k4.h = 0.4
	k4.pos += k4.up_dir * 0.4
	k4.in_drift = true
	k4.in_steer = 1.0
	k4.tick(DT)
	_check(k4.drift_phase == Kart.PHASE_NONE, "hop: a hop started in the air")
	var guard := 0
	while not k4.grounded and guard < 120:
		k4.tick(DT)
		guard += 1
	k4.tick(DT)
	_check(k4.grounded and k4.drift_phase == Kart.PHASE_HOP, "hop: a button pressed in the air and still held did not hop at touchdown (phase %d)" % k4.drift_phase)
	k4.free()
	# reversing: no hop
	var k5 := _kart(0.0)
	k5.in_throttle = 0.0
	k5.in_brake = 1.0
	for _i in 120:
		k5.tick(DT)
	k5.in_drift = true
	k5.in_steer = 1.0
	k5.tick(DT)
	_check(k5.speed < -3.0 and k5.drift_phase == Kart.PHASE_NONE, "hop: a kart reversing at %.1f m/s hopped" % k5.speed)
	k5.free()
	# A stick on its way back does not pick the side. Keys are wound off over a moment
	# (PlayerDriver: 10 per second), so right after steering left the stick still reads
	# left for 0.1 s after the right key went down: the hop must wait for it to arrive.
	for lag: int in [0, 3, 6, 9, 14]:
		var k6 := _kart(40.0)
		var stick := -1.0
		for _i in 30:
			k6.in_steer = stick
			k6.tick(DT)
		var locked := 0
		for i in 60:
			stick = move_toward(stick, 1.0, 10.0 * DT)     # the left key up, the right key down
			k6.in_steer = stick
			k6.in_drift = i >= lag                         # the drift button `lag` ticks later
			k6.tick(DT)
			if locked == 0 and k6.hop_dir != 0:
				locked = k6.hop_dir
			if locked == 0 and k6.drift_dir != 0:
				locked = k6.drift_dir
		_check(locked == 1, "hop: left key up, right key down, drift %d ticks later: the hop locked side %d (the stick was still on its way over)" % [lag, locked])
		k6.free()
	# ...a stick that is held still does, at once, and so does one that is being pushed over
	var k7 := _kart(40.0)
	for _i in 30:
		k7.in_steer = -0.3
		k7.tick(DT)
	k7.in_drift = true
	k7.tick(DT)
	_check(k7.hop_dir == -1, "hop: a stick held still at -0.3 did not lock the left side on the press tick (hop_dir %d)" % k7.hop_dir)
	k7.free()
	# ...and one that is let go as the button goes down picks none: a bare hop
	var k8 := _kart(40.0)
	var st8 := 1.0
	for _i in 30:
		k8.in_steer = st8
		k8.tick(DT)
	k8.in_drift = true
	for _i in hop + 2:
		st8 = move_toward(st8, 0.0, 10.0 * DT)
		k8.in_steer = st8
		k8.tick(DT)
	_check(k8.drift_dir == 0 and _starts.is_empty(), "hop: a stick let go as the button went down still started a drift")
	k8.free()
	# A hop with no side picked: plain steering turns the nose over the frozen path, but
	# never further off it than the full slide angle, however often the button is tapped.
	var k9 := _kart(40.0)
	k9.tuning.drift_steer_min = 0.9                       # so that a stick at 0.8 picks no side
	var d9 := k9.vel.normalized()
	var worst9 := 0.0
	var moved9 := 0.0
	for i in 120 * 8:
		k9.in_steer = 0.8
		k9.in_drift = (i % 27) < 26
		k9.tick(DT)
		worst9 = maxf(worst9, absf(k9.slide_angle))
		moved9 = maxf(moved9, rad_to_deg(d9.angle_to(k9.vel.normalized())))
	_check(_starts.is_empty(), "hop: tapping the button with no side picked started a drift")
	_check(worst9 <= tune.drift_slide_target + 1.0e-4, "hop: tapping the button with no side picked wound the slide angle up to %.1f deg (the full slide is %.1f)" % [rad_to_deg(worst9), rad_to_deg(tune.drift_slide_target)])
	k9.free()
	# A press while the kart is not going where it points (it has just come off a rail)
	# waits until grip has pulled it straight, as a press in the air waits for the road.
	var k10 := _kart(30.0)
	k10.vel = k10.heading.rotated(k10.up_dir, deg_to_rad(80.0)) * 30.0
	k10.in_drift = true
	k10.in_steer = 1.0
	k10.tick(DT)
	_check(k10.drift_phase == Kart.PHASE_NONE, "hop: a kart sliding 80 deg off its nose hopped on the press tick")
	var waited := 0
	var at_start := 0.0
	while k10.drift_phase == Kart.PHASE_NONE and waited < 240:
		k10.tick(DT)
		waited += 1
		at_start = absf(k10.slide_angle)
	_check(k10.drift_phase == Kart.PHASE_HOP and at_start <= tune.drift_slide_max() + 1.0e-4,
			"hop: the press did not wait for the kart to come straight (phase %d after %d ticks, slide %.1f deg when it began)" % [k10.drift_phase, waited, rad_to_deg(at_start)])
	k10.free()


# The landing: a drift only with the button still held, a side locked and enough speed.
# Otherwise it was just a hop, and what the nose gained is unwound.
func _test_landing() -> void:
	var tune := KartTuning.new()
	var hop := _hop_ticks(tune)
	var need := tune.drift_min_speed * tune.top_speed
	# too slow at the landing
	var k := _kart(need - 3.0)
	k.in_throttle = (need - 3.0) / tune.top_speed
	k.in_drift = true
	k.in_steer = -1.0
	for _i in 90:
		k.tick(DT)
	_check(k.drift_dir == 0 and _starts.is_empty(), "landing: a drift started at %.1f m/s (needs %.1f)" % [k.speed, need])
	# ...and holding the button on does not start one later: it takes a new press
	k.in_throttle = 1.0
	for _i in 360:
		k.tick(DT)
	_check(k.speed > need + 5.0 and k.drift_dir == 0 and k.drift_phase == Kart.PHASE_NONE,
			"landing: a held button started a drift by itself once the kart was fast enough")
	k.free()
	# no side picked
	var k2 := _kart(40.0)
	k2.in_drift = true
	for _i in hop + 30:
		k2.tick(DT)
	_check(k2.drift_dir == 0 and k2.drift_phase == Kart.PHASE_NONE and absf(k2.slide_angle) == 0.0, "landing: a hop with no stick did something (phase %d)" % k2.drift_phase)
	k2.in_steer = 1.0
	for _i in 30:
		k2.tick(DT)
	_check(k2.drift_dir == 0, "landing: a drift started when the stick arrived after the hop was over")
	k2.free()
	# button let go during the hop: the hop finishes, no drift, the nose's gain is unwound
	var k3 := _kart(40.0)
	var d0 := k3.vel.normalized()
	k3.in_drift = true
	k3.in_steer = 1.0
	for _i in 8:
		k3.tick(DT)
	k3.in_drift = false
	k3.in_steer = 0.0
	for _i in hop - 8:
		k3.tick(DT)
	var gained := k3.slide_angle
	_check(k3.drift_dir == 0 and _starts.is_empty() and k3.drift_phase == Kart.PHASE_UNWIND,
			"landing: a hop whose button was let go ended in phase %d, drift_dir %d" % [k3.drift_phase, k3.drift_dir])
	var hop_gain := tune.hop_yaw_scale * tune.steer_rate_at(40.0) * tune.hop_time
	_check(gained > 0.8 * hop_gain and gained < 1.2 * hop_gain, "landing: the nose gained %.1f deg in the hop, the tuning says %.1f" % [rad_to_deg(gained), rad_to_deg(hop_gain)])
	var nose := k3.heading
	var ticks := 0
	while k3.drift_phase != Kart.PHASE_NONE and ticks < 240:
		k3.tick(DT)
		ticks += 1
	_check(absf(ticks * DT - gained / tune.drift_slide_unwind) < 0.03, "landing: unwinding %.1f deg took %.2f s, tuned for %.2f" % [rad_to_deg(gained), ticks * DT, gained / tune.drift_slide_unwind])
	_check(k3.heading.angle_to(nose) < 1.0e-4, "landing: the nose moved while the hop's gain was unwound")
	for _i in 60:
		k3.tick(DT)
	_check(absf(d0.signed_angle_to(k3.vel.normalized(), -k3.up_dir) - gained) < 0.01, "landing: after a bare hop the path did not come round to the nose")
	_check(_boosts.is_empty() and _ends.is_empty(), "landing: a bare hop gave signals %s %s" % [str(_boosts), str(_ends)])
	k3.free()


func _test_stages() -> void:
	var tune := KartTuning.new()
	_check(tune.drift_thresholds.size() == 3, "stages: there must be exactly three thresholds")
	_check(tune.drift_thresholds[0] < tune.drift_thresholds[1] and tune.drift_thresholds[1] < tune.drift_thresholds[2], "stages: thresholds %s are not rising" % str(tune.drift_thresholds))
	var k := _kart(40.0)
	var times := _drift(k, -1, 0.0, 6.0)
	for st in 3:
		var want: float = tune.drift_thresholds[st] / tune.drift_charge_neutral
		_check(absf(float(times[st]) - want) < 0.03, "stages: stage %d reached %.3f s after landing, tuned for %.3f" % [st + 1, times[st], want])
	_check(_stages == [1, 2, 3], "stages: drift_stage_changed gave %s" % str(_stages))
	_check(k.drift_stage == 3 and absf(k.drift_level - 3.0) < 1.0e-6, "stages: after 6 s the stage is %d, level %.3f" % [k.drift_stage, k.drift_level])
	_check(k.drift_dir == -1, "stages: the drift ended by itself")
	print("  neutral stick: stages %.2f / %.2f / %.2f s after the landing (the hop adds %.2f s), then held at 3" % [times[0], times[1], times[2], _hop_ticks(tune) * DT])
	k.free()
	# drift_level is continuous and monotonic
	var k2 := _kart(40.0)
	_drift(k2, 1, 0.0, 0.0)
	var prev := 0.0
	var mono := true
	var seen_mid := false
	for _i in 360:
		k2.in_steer = 0.0
		k2.tick(DT)
		if k2.drift_level < prev - 1.0e-9 or k2.drift_level - prev > 0.05:
			mono = false
		if absf(k2.drift_level - 1.5) < 0.02:
			seen_mid = true
			_check(k2.drift_stage == 1, "stages: level 1.5 but stage %d" % k2.drift_stage)
		prev = k2.drift_level
	_check(mono and seen_mid, "stages: drift_level is not a smooth 0..3 ramp")
	k2.free()


func _test_steering() -> void:
	var tune := KartTuning.new()
	var rows: Array = []
	for steer_rel: float in [1.0, 0.0, -1.0]:
		var k := _kart(40.0)
		var times := _drift(k, 1, steer_rel, 6.0)
		rows.append({"steer": steer_rel, "t1": times[0], "yaw": k.yaw_rate, "slide": k.slide_angle, "slip": k.slip, "speed": k.speed,
				"path": k.vel.length(), "bonus": k.drift_bonus})
		_check(k.drift_dir == 1, "steering: stick %+.0f for 6 s ended the drift" % steer_rel)
		k.free()
	var into: Dictionary = rows[0]
	var neutral: Dictionary = rows[1]
	var out: Dictionary = rows[2]
	_check(float(into["t1"]) > 0.0 and float(into["t1"]) < float(neutral["t1"]) - 0.1, "steering: into the drift should charge faster (%.3f vs %.3f s)" % [into["t1"], neutral["t1"]])
	_check(absf(float(into["t1"]) - tune.drift_thresholds[0] / tune.drift_charge_in) < 0.03, "steering: stage 1 steering in took %.3f s" % float(into["t1"]))
	_check(float(out["t1"]) > float(neutral["t1"]) + 0.1, "steering: out of the drift should charge slower")
	# the nose turns at drift_yaw x (out share .. 1) by the stick, plus what is left of the entry bonus
	for r: Dictionary in rows:
		var want := tune.drift_rate(float(r["steer"]), float(r["bonus"]) * exp(tune.drift_bonus_decay * DT))
		_check(absf(float(r["yaw"]) - want) < 1.0e-5, "steering: stick %+.0f turns the nose at %.4f rad/s, tuned %.4f" % [r["steer"], r["yaw"], want])
		_check(float(r["yaw"]) > 0.0, "steering: stick %+.0f stopped or reversed the drift's turn" % r["steer"])
		# the slide angle is the same wherever the stick is, and the kart really slides
		_check(absf(float(r["slide"]) - tune.drift_slide_target) < 1.0e-6, "steering: slide angle %.2f deg with stick %+.0f, target %.2f" % [rad_to_deg(float(r["slide"])), r["steer"], rad_to_deg(tune.drift_slide_target)])
		_check(float(r["slip"]) < -20.0, "steering: no slide in a right drift (sideways speed %.1f)" % float(r["slip"]))
		# and it costs no speed: the speed reading is the speed along the path
		_check(absf(float(r["path"]) - 40.0) < 0.3 and absf(float(r["speed"]) - float(r["path"])) < 0.3,
				"steering: 6 s into a drift the kart does %.1f m/s (reading %.1f), expected 40" % [r["path"], r["speed"]])
	_check(absf(tune.drift_rate(0.0) - tune.drift_yaw * (1.0 + tune.drift_out_share) * 0.5) < 1.0e-6 and absf(tune.drift_rate(-1.0) - tune.drift_yaw * tune.drift_out_share) < 1.0e-6
			and absf(tune.drift_rate(1.0) - tune.drift_yaw) < 1.0e-6, "steering: KartTuning.drift_rate is not drift_yaw x (out share .. 1)")
	for into_v: float in [-1.0, -0.4, 0.0, 0.3, 1.0]:
		_check(absf(tune.drift_stick_for(tune.drift_rate(into_v, 0.3), 0.3) - into_v) < 1.0e-5, "steering: drift_stick_for is not the inverse of drift_rate at %+.1f" % into_v)

	# the line can be tightened and widened mid-drift: path radius from the turn rate of the velocity
	var radii: Array = []
	for steer_rel: float in [1.0, 0.0, -1.0]:
		var k2 := _kart(40.0)
		_drift(k2, -1, -steer_rel, 4.0)          # settle with the stick the other way first
		for _i in 60:
			k2.in_steer = -steer_rel
			k2.tick(DT)
		var d0 := k2.vel.normalized()
		for _i in 60:
			k2.in_steer = -steer_rel
			k2.tick(DT)
		var rate := d0.angle_to(k2.vel.normalized()) / 0.5
		radii.append(k2.vel.length() / maxf(rate, 1.0e-6))
		k2.free()
	_check(float(radii[0]) < float(radii[1]) - 8.0 and float(radii[1]) < float(radii[2]) - 30.0,
			"steering: drift radius in / neutral / out is %.0f / %.0f / %.0f m" % [radii[0], radii[1], radii[2]])
	print("  steady drift at 40 m/s: radius %.0f m stick in, %.0f m neutral, %.0f m out; slide angle %.0f deg at every stick position"
			% [radii[0], radii[1], radii[2], rad_to_deg(tune.drift_slide_target)])


func _test_payout() -> void:
	var tune := KartTuning.new()
	# neutral-stick seconds of drift that end inside stage 0, 1, 2, 3
	var th := tune.drift_thresholds
	var hold: Array = [th[0] * 0.5, (th[0] + th[1]) * 0.5, (th[1] + th[2]) * 0.5, th[2] + 0.5]
	var seen: Array = []
	for st in 4:
		var k := _kart(40.0)
		_drift(k, 1, 0.0, float(hold[st]))
		_check(k.drift_stage == st, "payout: after %.2f s of drift the stage is %d, expected %d" % [hold[st], k.drift_stage, st])
		var nose := k.heading
		k.in_drift = false
		k.in_steer = 0.0
		k.tick(DT)
		_check(k.drift_dir == 0 and k.drift_stage == 0 and k.drift_level == 0.0, "payout: drift state not cleared on release")
		_check(k.drift_phase == Kart.PHASE_UNWIND, "payout: after the release the phase is %d, expected the unwind" % k.drift_phase)
		_check(k.heading.angle_to(nose) < 1.0e-6, "payout: the nose moved %.2f deg on the release tick" % rad_to_deg(k.heading.angle_to(nose)))
		if st == 0:
			_check(_boosts.is_empty() and k.boost_factor == 1.0 and k.boost_time == 0.0, "payout: releasing before stage 1 gave a boost")
			_check(_ends == [0], "payout: drift_ended gave %s for an empty drift" % str(_ends))
		else:
			var f: float = tune.drift_boost_factor[st - 1]
			var d: float = tune.drift_boost_time[st - 1]
			_check(_boosts.size() == 1 and _boosts[0] == [&"drift", st], "payout: boost_started gave %s at stage %d" % [str(_boosts), st])
			_check(absf(k.boost_factor - f) < 1.0e-6, "payout: stage %d boost factor %.3f, tuned %.3f" % [st, k.boost_factor, f])
			_check(absf(k.boost_time - d) < 2.0 * DT, "payout: stage %d boost lasts %.3f s, tuned %.3f" % [st, k.boost_time, d])
			_check(_ends == [st], "payout: drift_ended gave %s at stage %d" % [str(_ends), st])
			# measure how long the factor really stays up
			var up := 0
			while k.boost_time > 0.0 and up < 1200:
				k.tick(DT)
				up += 1
			seen.append([k.boost_kind, f, up * DT])
			_check(absf(up * DT - d) < 0.03, "payout: stage %d boost ran for %.3f s, tuned %.3f" % [st, up * DT, d])
		k.free()
	_check(seen.size() == 3 and float(seen[0][1]) < float(seen[1][1]) and float(seen[1][1]) < float(seen[2][1])
			and float(seen[0][2]) < float(seen[1][2]) and float(seen[1][2]) < float(seen[2][2]),
			"payout: the three boosts are not three distinct, increasing results: %s" % str(seen))
	print("  payout: SPARK x%.2f for %.2f s, SURGE x%.2f for %.2f s, PLASMA x%.2f for %.2f s; nothing before stage 1"
			% [seen[0][1], seen[0][2], seen[1][1], seen[1][2], seen[2][1], seen[2][2]])


func _test_endings() -> void:
	var tune := KartTuning.new()
	# braking below the cancel speed kills the drift, with no boost
	var k := _kart(40.0)
	_drift(k, -1, 0.0, tune.drift_thresholds[0] + 0.2)
	_check(k.drift_stage == 1, "endings: setup failed")
	var ticks := 0
	while k.drift_dir != 0 and ticks < 600:
		k.in_throttle = 0.0
		k.in_brake = 1.0
		k.tick(DT)
		ticks += 1
	_check(k.drift_dir == 0 and _boosts.is_empty(), "endings: braking to %.1f m/s should cancel the drift without a boost" % k.speed)
	_check(k.speed < k.tuning.drift_cancel_speed * k.top_speed + 0.5, "endings: drift cancelled at %.1f m/s" % k.speed)
	_check(_ends == [0], "endings: drift_ended gave %s for a cancelled drift" % str(_ends))
	_check(k.drift_phase == Kart.PHASE_UNWIND, "endings: a cancelled drift does not unwind its slide (phase %d)" % k.drift_phase)
	# still holding the button: it must not start again by itself
	k.in_brake = 0.0
	k.in_throttle = 1.0
	for _i in 480:
		k.in_steer = -1.0
		k.tick(DT)
	_check(k.drift_dir == 0 and _starts.size() == 1 and k.drift_phase == Kart.PHASE_NONE, "endings: a cancelled drift restarted while the button was still held")
	# a fresh press works again
	k.in_drift = false
	k.tick(DT)
	k.in_drift = true
	for _i in _hop_ticks(tune):
		k.tick(DT)
	_check(k.drift_dir == -1, "endings: a fresh press did not start a new drift (speed %.1f)" % k.speed)
	k.free()

	# a hard rail hit knocks the kart out of the drift
	var road := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(400.0).build(false)
	var k2 := Kart.new()
	k2.visuals_enabled = false
	k2.setup(road, 20.0, 0.0)
	k2.vel = k2.heading * 40.0
	k2.in_throttle = 1.0
	var st := {"hit": 0.0, "boost": 0}
	k2.wall_hit.connect(func(strength: float) -> void: st["hit"] = maxf(st["hit"], strength))
	k2.boost_started.connect(func(_k: StringName, _s: int) -> void: st["boost"] += 1)
	k2.in_drift = true
	k2.in_steer = 1.0
	var was_drifting := false
	for _i in 480:
		k2.tick(DT)
		if k2.drift_dir != 0:
			was_drifting = true
		elif was_drifting:
			break
	_check(was_drifting and k2.drift_dir == 0 and float(st["hit"]) >= k2.tuning.wall_drift_cancel and int(st["boost"]) == 0,
			"endings: drifting into a rail (hit %.1f m/s) should end the drift with no boost" % float(st["hit"]))
	k2.free()


# A new hop may start while the last slide is still unwinding, to either side. The slide
# angle stays continuous through it, passing through zero when the side changes.
func _test_chain() -> void:
	var tune := KartTuning.new()
	var hop := _hop_ticks(tune)
	var biggest := maxf(tune.drift_slide_rate, tune.hop_yaw_scale * tune.steer_rate_at(40.0)) * DT + 1.0e-4
	for second: int in [1, -1]:
		var k := _kart(40.0)
		_drift(k, 1, 0.0, 1.0)
		k.in_drift = false
		k.in_steer = 0.0
		for _i in 30:
			k.tick(DT)                                 # a quarter of a second of unwinding
		_check(k.drift_phase == Kart.PHASE_UNWIND and k.slide_angle > 0.2, "chain: setup failed (phase %d, slide %.1f deg)" % [k.drift_phase, rad_to_deg(k.slide_angle)])
		var w := Watch.new(k)
		var prev := k.slide_angle
		var worst := 0.0
		var crossed := false
		var over := 0.0
		k.in_drift = true
		k.in_steer = float(second)
		for i in hop + 420:                        # the slide eases to its angle over a second or two
			w.tick()
			if i == 0:
				_check(k.drift_phase == Kart.PHASE_HOP, "chain: no hop while unwinding (phase %d)" % k.drift_phase)
			worst = maxf(worst, absf(k.slide_angle - prev))
			if signf(k.slide_angle) != signf(prev) and prev != 0.0:
				crossed = true
			over = maxf(over, absf(k.slide_angle) - tune.drift_slide_target)
			prev = k.slide_angle
		var tag := "the same side" if second == 1 else "the other side"
		_check(k.drift_dir == second and _starts == [1, second], "chain to %s: drift_dir %d, started %s" % [tag, k.drift_dir, str(_starts)])
		_check(absf(k.slide_angle - second * tune.drift_slide_target) < 1.0e-6, "chain to %s: the slide angle ended at %.1f deg" % [tag, rad_to_deg(k.slide_angle)])
		_check(worst <= biggest, "chain to %s: the slide angle moved %.2f deg in one tick (at most %.2f expected)" % [tag, rad_to_deg(worst), rad_to_deg(biggest)])
		_check(crossed == (second == -1), "chain to %s: the slide angle %s zero" % [tag, "passed through" if crossed else "never passed"])
		_check(over < 1.0e-4, "chain to %s: the slide angle overshot its target by %.2f deg" % [tag, rad_to_deg(over)])
		_check(rad_to_deg(w.jump) < 0.5, "chain to %s: the direction of travel jumped %.2f deg (tick %d)" % [tag, rad_to_deg(w.jump), w.jump_at])
		print("  chained drift to %s: slide angle continuous (largest step %.2f deg per tick), path jump at most %.2f deg" % [tag, rad_to_deg(worst), rad_to_deg(w.jump)])
		k.free()


# The direction of travel never jumps: not at a cancel, not at a rail (beyond the rail's
# own bounce on the tick of the touch), not on leaving the ground mid-drift or coming
# down again. (Press, landing, release and chain are covered above and in
# test_kart_drift_feel.gd.)
func _test_never_jumps() -> void:
	var tune := KartTuning.new()
	# cancel by braking
	var k := _kart(40.0)
	_drift(k, 1, 0.0, 0.8)
	var w := Watch.new(k)
	k.in_throttle = 0.0
	k.in_brake = 1.0
	var cancelled := false
	for _i in 240:
		w.tick()
		if k.drift_dir == 0:
			cancelled = true
			k.in_brake = 0.0
			k.in_throttle = 1.0
	_check(cancelled and rad_to_deg(w.jump) < 0.5, "never jumps: braking out of a drift, the direction of travel jumped %.2f deg (tick %d)" % [rad_to_deg(w.jump), w.jump_at])
	k.free()

	# The outside rail, mid-drift. The touch itself turns the kart's motion (that is the
	# rail's bounce, on the tick of the touch); nothing may snap before or after it, and
	# the slide must not pull the kart back into the rail. Two touches: a light one that
	# the drift lives through (the entry's outward swing), and a hard one that ends it
	# (the kart was already heading for that rail when the button went down). Its nose
	# points away from the rail, so the slide simply unwinds from the angle that is left.
	for hard: bool in [false, true]:
		var hw := 9.0
		var road := TrackBuilder.new(Transform3D.IDENTITY, 1.0, hw).straight(600.0).build(false)
		var limit := hw - tune.radius
		var k2 := Kart.new()
		k2.visuals_enabled = false
		k2.setup(road, 20.0, -limit + (2.6 if hard else 0.45))
		# aimed at the left rail: 12 degrees for the hard hit, 2 for the light touch (a drift
		# never swings outward by itself, so the touch has to come from the line it is on;
		# from 0.45 m it comes about a tenth of a second after the landing)
		k2.heading = k2.heading.rotated(k2.up_dir, deg_to_rad(12.0 if hard else 2.0))
		k2.vel = k2.heading * 40.0
		k2.in_throttle = 1.0
		k2.tick(DT)
		var hits: Array = []
		k2.wall_hit.connect(func(v: float) -> void: hits.append(snappedf(v, 0.1)))
		var w2 := Watch.new(k2)
		k2.in_drift = true
		k2.in_steer = 1.0
		var bounces := 0
		var first := -1
		var read_ok := true
		var drifted := false
		# (a second of it: after that the kart, its nose still pointing across this narrow
		# road, is on its way to the other rail)
		for i in (120 if hard else 100):
			drifted = drifted or k2.drift_dir != 0
			if hard and i > 0 and (k2.drift_dir != 0 or not drifted):
				k2.in_steer = -1.0
			elif hard and i > 0:
				k2.in_steer = 0.0                      # knocked out of the drift: hands off
				k2.in_drift = false
			var x0 := k2.x
			var out0 := -k2.vel.dot(road.right_at(k2.s))          # speed toward the left rail
			# is this the tick of a bounce? (the kart ends it on the rail's line with its
			# sideways speed turned round)
			var probe_x := k2.x - out0 * DT
			var bounce := out0 > 0.0 and probe_x <= -limit
			w2.tick(bounce)
			if bounce:
				bounces += 1
				if first < 0:
					first = i
				# the slide angle is read off the kart again (checked on the first bounce: on
				# the ticks after it the kart may sit on the rail's line without bouncing)
				var real := k2.vel.signed_angle_to(k2.heading, -k2.up_dir)
				if first == i and absf(k2.slide_angle - real) > 1.0e-4:
					read_ok = false
			_check(absf(k2.x - x0) < 1.0, "never jumps: the kart moved %.2f m sideways in a tick at the rail" % absf(k2.x - x0))
		var tag := "a hard rail hit" if hard else "a light rail touch"
		_check(first >= 0, "never jumps, %s: the kart never reached the rail" % tag)
		_check(read_ok, "never jumps, %s: the slide angle was not read off the kart after the bounce" % tag)
		_check(bounces <= 3, "never jumps, %s: the kart ground along the rail for %d ticks" % [tag, bounces])
		_check(rad_to_deg(w2.jump) < 0.5, "never jumps, %s: apart from the bounce itself the direction of travel jumped %.2f deg (tick %d, bounce at %d)" % [tag, rad_to_deg(w2.jump), w2.jump_at, first])
		if hard:
			_check(k2.drift_dir == 0 and not hits.is_empty() and float(hits[0]) >= tune.wall_drift_cancel, "never jumps: the hard hit (%s) should end the drift" % str(hits))
		else:
			_check(k2.drift_dir == 0 and k2.boost_time <= 0.0, "never jumps: a light touch (%s) should end the drift unpaid as well: any rail touch does" % str(hits))
		_check(k2.x > -limit + 0.5, "never jumps, %s: the kart is still on the rail at the end" % tag)
		if hard:
			_check(k2.drift_phase != Kart.PHASE_HOP and absf(k2.slide_angle) <= tune.drift_slide_target + 1.0e-4, "never jumps, %s: left in phase %d with a slide of %.1f deg" % [tag, k2.drift_phase, rad_to_deg(k2.slide_angle)])
		print("  drift into the outside rail, %s: bounce on %d tick(s) %s, largest jump otherwise %.2f deg" % [tag, bounces, str(hits), rad_to_deg(w2.jump)])
		k2.free()

	# leaving the ground mid-drift and landing again: a flat road with a hole in it
	var b := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 60.0)
	b.straight(120.0)
	b.surface(false)
	b.straight(9.0)
	b.surface(true)
	b.straight(400.0)
	var holed := b.build(false)
	for steer_air: float in [0.0, 1.0, -1.0]:
		var k4 := Kart.new()
		k4.visuals_enabled = false
		k4.setup(holed, 98.0, 0.0)
		k4.vel = k4.heading * 40.0
		k4.in_throttle = 1.0
		k4.tick(DT)
		k4.in_drift = true
		k4.in_steer = 1.0
		var w4 := Watch.new(k4)
		var flew := 0
		var landed_drifting := false
		var was_air := false
		var left_with := 0.0                       # the slide angle the kart took off with
		for i in 240:
			if i > 0:
				k4.in_steer = -1.0                     # the widest drift: it has to get to the hole
			if not k4.grounded:
				k4.in_steer = steer_air
			var nose4 := k4.heading
			var in_air := not k4.grounded
			if not in_air:
				left_with = k4.slide_angle
			w4.tick()
			if in_air:
				# a kart in a slide keeps its attitude in the air: the stick does not turn its nose
				_check(k4.heading.angle_to(nose4) < 1.0e-5, "never jumps: stick %+.0f turned the nose %.3f deg in a tick in the air, mid-drift" % [steer_air, rad_to_deg(k4.heading.angle_to(nose4))])
			if not k4.grounded:
				flew += 1
				was_air = true
				_check(k4.drift_dir == 1, "never jumps: the drift ended in the air")
			elif was_air:
				was_air = false
				landed_drifting = k4.drift_dir == 1
				var real := k4.vel.signed_angle_to(k4.heading, -k4.up_dir)
				_check(absf(k4.slide_angle - real) < 1.0e-3, "never jumps: at touchdown the slide angle is %.2f deg, the kart's own is %.2f" % [rad_to_deg(k4.slide_angle), rad_to_deg(real)])
				# a kart in a slide keeps its attitude in the air: it comes down as sideways as it left
				_check(absf(k4.slide_angle - left_with) < deg_to_rad(3.0), "never jumps: stick %+.0f in the air, the kart came down %.1f deg sideways (it left at %.1f)" % [steer_air, rad_to_deg(k4.slide_angle), rad_to_deg(left_with)])
		_check(flew > 10 and landed_drifting, "never jumps: the kart should fly the hole in a drift and land in it (air ticks %d)" % flew)
		_check(rad_to_deg(w4.jump) < 0.5, "never jumps: over a hole with stick %+.0f in the air the direction of travel jumped %.2f deg (tick %d)" % [steer_air, rad_to_deg(w4.jump), w4.jump_at])
		k4.free()
	# a hop that leaves the ground: its clock runs on in the air, and what its landing turns
	# into is decided on the first tick back on the road
	var k6 := Kart.new()
	k6.visuals_enabled = false
	k6.setup(holed, 119.2, 0.0)
	k6.vel = k6.heading * 40.0
	k6.in_throttle = 1.0
	k6.tick(DT)
	k6.in_drift = true
	k6.in_steer = 1.0
	var air6 := 0
	var ground6 := 0
	var back6 := 0
	for i in 120:
		k6.tick(DT)
		if not k6.grounded:
			air6 += 1
			_check(k6.drift_phase == Kart.PHASE_HOP and k6.drift_dir == 0, "never jumps: a hop that left the ground became phase %d in the air" % k6.drift_phase)
		elif air6 == 0:
			ground6 += 1
		else:
			back6 += 1
			if back6 == 2:
				# (the tick of the touchdown itself is flown; the next one is the first on the road)
				_check(k6.drift_dir == 1, "never jumps: a hop that flew %d ticks was still phase %d two ticks after touchdown (its clock must run in the air)" % [air6, k6.drift_phase])
	_check(ground6 <= 3 and ground6 + air6 > _hop_ticks(tune), "never jumps: the hop over the hole is not a test (%d ticks on the road, %d in the air, the hop lasts %d)" % [ground6, air6, _hop_ticks(tune)])
	k6.free()
	print("  no jump of the direction of travel: cancel, rail touch, take-off and landing mid-drift")


# The drift is worked out about the road's own up vector: on banked, upside-down and
# looping road the path against the road is the one a flat road gives, and on a road
# that twists under the kart the rules still hold.
func _test_any_road() -> void:
	var tune := KartTuning.new()
	var hop := _hop_ticks(tune)
	var roads: Array = []
	roads.append(["flat", TrackBuilder.new(Transform3D.IDENTITY, 1.0, 120.0).straight(700.0).build(false), 100.0, 0.02])
	var b1 := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 120.0)
	b1.bank(35.0)
	b1.straight(700.0)
	roads.append(["banked 35 deg", b1.build(false), 100.0, 0.02])
	var b2 := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 120.0)
	b2.straight(20.0).twist(180.0, 60.0).straight(700.0)
	roads.append(["upside down", b2.build(false), 140.0, 0.02])
	var b3 := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 120.0)
	b3.straight(40.0).pitch(300.0, 70.0).straight(40.0)
	roads.append(["inside a loop", b3.build(false), 70.0, 0.6])
	var b4 := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 120.0)
	b4.straight(40.0).pitch(-200.0, 80.0).straight(40.0)
	roads.append(["over a crest", b4.build(false), 60.0, 0.6])
	var flat_curve: Array = []
	for r: Array in roads:
		var k := _kart_on(r[1], float(r[2]), 40.0)
		var curve: Array = []
		k.in_drift = true
		k.in_steer = -1.0
		for i in 300:
			if i == 200:
				k.in_drift = false                     # release, and the unwind
				k.in_steer = 0.0
			elif i > 0 and i < 200:
				k.in_steer = -0.3
			k.tick(DT)
			curve.append(_course(k))
		_check(k.grounded and absf(k.vel.length() - 40.0) < 14.0, "any road, %s: the kart left the road or lost its speed (%.1f m/s)" % [r[0], k.vel.length()])
		if flat_curve.is_empty():
			flat_curve = curve
		else:
			var worst := 0.0
			for i in curve.size():
				worst = maxf(worst, absf(wrapf(float(curve[i]) - float(flat_curve[i]), -PI, PI)))
			_check(rad_to_deg(worst) < float(r[3]), "any road, %s: the path differs from the flat road's by up to %.3f deg" % [r[0], rad_to_deg(worst)])
			print("  %s: hop, drift, release: path against the road within %.3f deg of the flat road's" % [r[0], rad_to_deg(worst)])
		k.free()
	# a road that rolls under the kart (a corkscrew): the hop still freezes the path, the
	# slide still reaches its target, nothing jumps
	var b5 := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 40.0)
	b5.straight(30.0).twist(360.0, 240.0).straight(60.0)
	var cork := b5.build(false)
	var k5 := _kart_on(cork, 40.0, 40.0)
	var w := Watch.new(k5)
	var cork_hits := [0]
	k5.wall_hit.connect(func(_v: float) -> void: cork_hits[0] += 1)
	k5.in_drift = true
	k5.in_steer = 1.0
	var c0 := _course(k5)
	var moved := 0.0
	for i in 150:
		if i > 0:
			k5.in_steer = -0.6
		w.tick()
		if i < hop:
			moved = maxf(moved, absf(_course(k5) - c0))
	_check(k5.drift_dir == 1 and k5.slide_angle > 0.6 * tune.drift_slide_target and k5.slide_angle <= tune.drift_slide_target + 1.0e-6, "any road, corkscrew: no steady drift (drift_dir %d, slide %.1f deg)" % [k5.drift_dir, rad_to_deg(k5.slide_angle)])
	_check(rad_to_deg(moved) < 1.0, "any road, corkscrew: the path moved %.2f deg against the road during the hop" % rad_to_deg(moved))
	# (the road itself turns under a kart that is off its centre line here, so the bar is a little higher)
	_check(rad_to_deg(w.jump) < 0.8, "any road, corkscrew: the direction of travel jumped %.2f deg" % rad_to_deg(w.jump))
	k5.in_drift = false
	for _i in 118:
		w.tick()
	_check(cork_hits[0] == 0, "any road, corkscrew: the kart reached a rail (the test is about open road)")
	_check(k5.drift_phase == Kart.PHASE_NONE and rad_to_deg(w.jump) < 0.8, "any road, corkscrew: after the release the slide did not unwind cleanly (phase %d, jump %.2f deg)" % [k5.drift_phase, rad_to_deg(w.jump)])
	print("  corkscrew: path frozen in the hop within %.2f deg, largest jump %.2f deg" % [rad_to_deg(moved), rad_to_deg(w.jump)])
	k5.free()
