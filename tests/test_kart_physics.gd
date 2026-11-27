extends SceneTree
## Kart physics on the track: glue, curvature costs no speed, coasting runs wide, the
## jump, falling and respawning, rails, engine / brake / reverse, countdown lock.
## Everything is driven by tick(1/120); no frames, no Input.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _events: Array = []


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 20:
		_fails.append(msg)


func _kart(track: TrackPath, s0: float, x0: float = 0.0) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, x0)
	return k


func _watch(k: Kart) -> void:
	_events = []
	k.jumped.connect(func() -> void: _events.append("jumped"))
	k.landed.connect(func(_impact: float) -> void: _events.append("landed"))
	k.fell_off.connect(func() -> void: _events.append("fell_off"))
	k.respawned.connect(func() -> void: _events.append("respawned"))
	k.wall_hit.connect(func(strength: float) -> void: _events.append("wall:%.2f" % strength))
	k.boost_started.connect(func(kind: StringName, _stage: int) -> void: _events.append("boost:%s" % kind))


# keeps the kart near the middle of the road without caring where the road goes
func _steer_to_centre(k: Kart, track: TrackPath) -> void:
	var fr := track.frame_at(k.s)
	var nose := atan2(k.heading.dot(fr.basis.x), k.heading.dot(-fr.basis.z))
	k.in_steer = clampf(-0.3 * k.x - 2.5 * nose, -1.0, 1.0)


func _initialize() -> void:
	var track := DemoTrack.build()
	var m := track.marks
	_test_glue(track, m)
	_test_curvature_is_free(track)
	_test_coasting_runs_wide(track, m)
	_test_jump(track, m)
	_test_edge(track, m)
	_test_rails(track)
	_test_engine(track)
	_test_lock_and_bump(track)
	if _fails.is_empty():
		print("TEST kart_physics: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_physics: FAIL %d problem(s)" % _fails.size())
		quit(1)


func _test_glue(track: TrackPath, m: Dictionary) -> void:
	# stationary upside down, and stationary on the ceiling of the loop
	var spots: Array = [float(m["inverted"]) + 25.0, float(m["loop"]) + PI * DemoTrack.LOOP_RADIUS]
	for s0: float in spots:
		var k := _kart(track, s0, 2.0)
		_check(k.up_dir.y < -0.9, "glue: the road at s=%.0f should face down (up.y = %.2f)" % [s0, k.up_dir.y])
		var p0 := k.pos
		for _i in 720:
			k.tick(DT)
		_check(k.pos.distance_to(p0) < 1.0e-4, "glue: a parked kart moved %.5f m at s=%.0f" % [k.pos.distance_to(p0), s0])
		_check(k.grounded and k.h == 0.0 and absf(k.x - 2.0) < 1.0e-3, "glue: parked kart left the road at s=%.0f" % s0)
		_check(k.speed == 0.0, "glue: parked kart has speed %.4f" % k.speed)
		k.free()

	# crawl through the whole loop at 5 m/s
	var k2 := _kart(track, float(m["loop"]) - 4.0)
	var loop_len := float(m["corkscrew"]) - float(m["loop"])
	var start_progress := k2.progress
	var min_up_y := 1.0
	var ticks := 0
	while k2.progress - start_progress < loop_len + 8.0 and ticks < 120 * 60:
		k2.in_throttle = 0.125
		_steer_to_centre(k2, track)
		k2.tick(DT)
		ticks += 1
		min_up_y = minf(min_up_y, k2.up_dir.y)
		if not k2.grounded or k2.h != 0.0:
			_check(false, "slow loop: kart came off the road at s=%.1f" % k2.s)
			break
	_check(k2.progress - start_progress >= loop_len + 8.0, "slow loop: only got %.1f m" % (k2.progress - start_progress))
	_check(min_up_y < -0.95, "slow loop: never went upside down (min up.y %.2f)" % min_up_y)
	_check(k2.speed > 4.5 and k2.speed < 5.5, "slow loop: crawl speed was %.2f, expected 5" % k2.speed)
	print("  slow loop: %.1f m in %.1f s at %.2f m/s, upside down at the top (up.y %.2f)"
			% [k2.progress - start_progress, ticks * DT, k2.speed, min_up_y])
	k2.free()


func _test_curvature_is_free(track: TrackPath) -> void:
	# (a) full throttle from rest: 300 m of connector + loop + corkscrew + ramp against
	# 300 m of dead straight road
	var flat := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(420.0).build(false)
	var marks_at: Array = [40.0, 90.0, 150.0, 220.0, 300.0]
	var res: Array = []
	for which in 2:
		var tr := track if which == 0 else flat
		var k := _kart(tr, tr.length - 30.0 if which == 0 else 10.0)
		var p0 := k.progress
		var speeds: Array = []
		var times: Array = []
		var ticks := 0
		while speeds.size() < marks_at.size() and ticks < 120 * 40:
			k.in_throttle = 1.0
			_steer_to_centre(k, tr)
			k.tick(DT)
			ticks += 1
			if k.progress - p0 >= float(marks_at[speeds.size()]):
				speeds.append(k.speed)
				times.append(ticks * DT)
			if not k.grounded:
				_check(false, "curvature: kart left the road at s=%.1f" % k.s)
				break
		res.append([speeds, times])
		k.free()
	var sp_curvy: Array = res[0][0]
	var sp_flat: Array = res[1][0]
	var tm_curvy: Array = res[0][1]
	var tm_flat: Array = res[1][1]
	if sp_curvy.size() == marks_at.size() and sp_flat.size() == marks_at.size():
		for i in marks_at.size():
			var a: float = sp_curvy[i]
			var b: float = sp_flat[i]
			_check(absf(a - b) <= 0.01 * b, "curvature: at %.0f m the speed is %.3f on the loop/twist track, %.3f on the straight" % [marks_at[i], a, b])
			var ta: float = tm_curvy[i]
			var tb: float = tm_flat[i]
			_check(absf(ta - tb) <= 0.01 * tb, "curvature: %.0f m took %.3f s on the loop/twist track, %.3f s on the straight" % [marks_at[i], ta, tb])
		print("  300 m from rest: loop/twist %.3f m/s in %.3f s, straight %.3f m/s in %.3f s"
				% [sp_curvy[4], tm_curvy[4], sp_flat[4], tm_flat[4]])
	else:
		_check(false, "curvature: a run did not reach 300 m")

	# (b) with all drag switched off a coasting kart keeps its exact speed through the
	# loop, the corkscrew and the ramp
	var k2 := _kart(track, track.length - 30.0)
	k2.tuning.coast_decel = 0.0
	k2.tuning.coast_drag = 0.0
	k2.tuning.turn_scrub = 0.0
	k2.vel = k2.heading * 25.0
	var p1 := k2.progress
	var lo := 25.0
	var hi := 25.0
	while k2.progress - p1 < 300.0:
		_steer_to_centre(k2, track)
		k2.tick(DT)
		lo = minf(lo, k2.vel.length())
		hi = maxf(hi, k2.vel.length())
	_check(lo > 24.99 and hi < 25.01, "curvature: a drag-free kart went from 25 to between %.4f and %.4f m/s" % [lo, hi])
	print("  drag-free coast over loop + corkscrew: speed stayed within %.5f .. %.5f of 25" % [lo, hi])
	k2.free()


func _test_coasting_runs_wide(track: TrackPath, m: Dictionary) -> void:
	# (a) a flat, unbanked right-hander with no hands on the wheel: the kart's direction
	# in the world must not change at all until it meets the outside rail
	var bend := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(30.0).turn(-90.0, 30.0).straight(30.0).build(false)
	var k := _kart(bend, 26.0)
	_watch(k)
	k.vel = k.heading * 30.0
	var world_dir0 := k.heading
	var track_dir0 := bend.fwd_at(k.s)
	var world_turn := 0.0
	var track_turn := 0.0
	for _i in 480:
		k.tick(DT)
		if not _events.is_empty():
			break
		world_turn = maxf(world_turn, rad_to_deg(world_dir0.angle_to(k.vel.normalized())))
		track_turn = rad_to_deg(track_dir0.angle_to(bend.fwd_at(k.s)))
	_check(not _events.is_empty() and str(_events[0]).begins_with("wall"), "coasting (flat bend): the kart never reached a rail")
	_check(k.x < -(bend.half_width_at(k.s) - k.tuning.radius) + 0.05, "coasting (flat bend): expected the outside (left) rail, x = %.2f" % k.x)
	_check(track_turn > 15.0, "coasting (flat bend): the road only turned %.1f deg before the hit" % track_turn)
	_check(world_turn < 0.2, "coasting (flat bend): the kart's direction turned %.2f deg with no steering" % world_turn)
	print("  coasting into a flat right-hander: road turned %.1f deg, kart %.3f deg, hit the outside rail at x = %.2f"
			% [track_turn, world_turn, k.x])
	k.free()

	# (b) the banked right-hander of the demo track: same outcome (the kart climbs the
	# banking, so its direction tilts with the surface, but it is not steered round)
	var k2 := _kart(track, float(m["turn_right"]) - 4.0)
	_watch(k2)
	k2.vel = k2.heading * 30.0
	var min_x := 0.0
	for _i in 480:
		k2.tick(DT)
		min_x = minf(min_x, k2.x)
		if not _events.is_empty():
			break
	_check(not _events.is_empty() and str(_events[0]).begins_with("wall"), "coasting (banked bend): the kart never reached a rail")
	_check(min_x < -(track.half_width_at(k2.s) - k2.tuning.radius) + 0.05, "coasting (banked bend): expected the outside (left) rail, x = %.2f" % min_x)
	k2.free()


func _test_jump(track: TrackPath, m: Dictionary) -> void:
	var gap := float(m["gap"])
	var landing := float(m["landing"])
	# at top speed: clears it
	var k := _kart(track, gap - 30.0)
	_watch(k)
	k.vel = k.heading * 40.0
	k.in_throttle = 1.0
	var max_h := 0.0
	for _i in 360:
		k.tick(DT)
		if not k.grounded:
			max_h = maxf(max_h, absf(k.h))
		_check(k.pos.is_finite(), "jump: position went non-finite")
	_check(_events == ["jumped", "landed"], "jump at top speed: events were %s" % str(_events))
	_check(k.grounded and track.s_diff(k.s, landing) > 20.0, "jump at top speed: kart is at s=%.1f, grounded=%s" % [k.s, k.grounded])
	_check(k.speed > 38.0, "jump at top speed: speed after landing is %.1f" % k.speed)
	print("  jump at 40 m/s: %s, now at s=%.1f (landing lip at %.1f), speed %.1f" % [str(_events), k.s, landing, k.speed])
	k.free()

	# far too fast (PLASMA + Overdrive, 76 m/s) off the crest, with a convex wrap right
	# behind the landing: gravity toward the road grows with height and reels the kart
	# back in, so it comes down on the road instead of sailing off for a respawn
	var k3 := _kart(track, gap - 3.0)
	_watch(k3)
	k3.vel = k3.heading * 76.0
	var top_h := 0.0
	var air := 0.0
	for _i in 120 * 5:
		k3.tick(DT)
		if not k3.grounded:
			top_h = maxf(top_h, k3.h)
			air += DT
		elif air > 0.0:
			break
	_check(_events == ["jumped", "landed"], "jump at 76 m/s: events were %s" % str(_events))
	_check(top_h > 4.0 and top_h < 30.0 and air < k3.tuning.max_air_time, "jump at 76 m/s: peaked %.1f m above the road, %.2f s in the air" % [top_h, air])
	_check(absf(k3.x) < track.half_width_at(k3.s), "jump at 76 m/s: came down beside the road (x = %.2f)" % k3.x)
	print("  jump at 76 m/s: peaked %.1f m above the road, landed after %.2f s at s=%.0f (%s)" % [top_h, air, k3.s, track.section_of(k3.s)])
	k3.free()

	# crawling off the lip: falls, respawns past the gap, drives on
	var k2 := _kart(track, gap - 6.0)
	_watch(k2)
	k2.in_throttle = 0.2
	var respawn_s := -1.0
	var ticks := 0
	while respawn_s < 0.0 and ticks < 120 * 10:
		k2.tick(DT)
		ticks += 1
		if "respawned" in _events:
			respawn_s = k2.s
	_check(_events == ["jumped", "fell_off", "respawned"], "slow jump: events were %s" % str(_events))
	_check(absf(respawn_s - (landing + k2.tuning.respawn_gap_ahead)) < 1.5, "slow jump: respawned at s=%.2f, expected about %.2f" % [respawn_s, landing + 6.0])
	_check(k2.respawning and k2.grounded and k2.speed == 0.0 and k2.x == 0.0 and k2.h == 0.0, "slow jump: respawn state is wrong")
	var held := true
	for _i in int(k2.tuning.respawn_time * 120.0) - 3:
		k2.in_throttle = 1.0
		k2.tick(DT)
		if k2.speed != 0.0:
			held = false
	_check(held, "slow jump: the kart moved during the respawn penalty")
	for _i in 360:
		k2.in_throttle = 1.0
		k2.tick(DT)
	_check(not k2.respawning and k2.grounded and track.s_diff(k2.s, respawn_s) > 30.0, "slow jump: kart could not drive on after respawning (s=%.1f)" % k2.s)
	_check(absf(fposmod(k2.progress - k2.s + 1.0, track.length) - 1.0) < 1.0e-3, "slow jump: progress and s disagree after the respawn")
	print("  crawling off the lip: %s, respawned at s=%.1f, then drove on to s=%.1f" % [str(_events), respawn_s, k2.s])
	k2.free()


func _test_edge(track: TrackPath, m: Dictionary) -> void:
	# slide off the open edge of the narrow stretch
	var k := _kart(track, float(m["norail"]) + 25.0)
	_watch(k)
	k.vel = k.heading * 22.0
	var left_s := -1.0
	var respawn_s := -1.0
	var ticks := 0
	while respawn_s < 0.0 and ticks < 120 * 10:
		k.in_throttle = 0.5
		k.in_steer = 1.0
		k.tick(DT)
		ticks += 1
		if left_s < 0.0 and not k.grounded:
			left_s = k.s
		if "respawned" in _events:
			respawn_s = k.s
	_check(_events == ["fell_off", "respawned"], "edge: events were %s" % str(_events))
	_check(left_s > 0.0 and respawn_s > 0.0, "edge: the kart never fell off")
	var back := track.s_diff(left_s, respawn_s)
	_check(back > 4.0 and back < 8.0, "edge: respawned %.2f m before the point it left (expected about 6)" % back)
	_check(k.x == 0.0 and k.grounded and k.respawning, "edge: respawn state is wrong")
	print("  slid off the open edge at s=%.1f, respawned %.1f m back" % [left_s, back])
	k.free()


func _test_rails(track: TrackPath) -> void:
	# 25 m/s at 30 degrees into the right-hand rail of the start straight
	var k := _kart(track, 8.0)
	_watch(k)
	k.heading = k.heading.rotated(k.up_dir, -deg_to_rad(30.0))
	k.vel = k.heading * 25.0
	var limit := track.half_width_at(8.0) - k.tuning.radius
	var max_x := 0.0
	var speed_before := 0.0
	var speed_after := 0.0
	var out_before := 0.0
	var out_after := 0.0
	var x_after := 0.0
	var hit := false
	for i in 240:
		if not hit:
			speed_before = k.vel.length()
			out_before = k.vel.dot(track.right_at(k.s))
		k.tick(DT)
		max_x = maxf(max_x, k.x)
		if not hit and not _events.is_empty():
			hit = true
			speed_after = k.vel.length()
			out_after = k.vel.dot(track.right_at(k.s))
			x_after = k.x
		_check(k.grounded and k.h == 0.0, "rails: kart left the road")
	_check(hit, "rails: wall_hit never fired")
	if hit:
		var strength := float(str(_events[0]).split(":")[1])
		_check(absf(strength - out_before) < 0.5, "rails: wall_hit strength %.2f, sideways speed was %.2f" % [strength, out_before])
		_check(out_before > 8.0 and out_after < -0.2 * out_before, "rails: no bounce (sideways speed %.2f -> %.2f)" % [out_before, out_after])
		_check(speed_after < speed_before - 1.0, "rails: no speed scrubbed (%.2f -> %.2f)" % [speed_before, speed_after])
	_check(max_x <= limit + 1.0e-3, "rails: x reached %.3f, limit is %.3f" % [max_x, limit])
	_check(k.x < x_after, "rails: the kart did not come back off the rail")
	print("  rail hit: %s, x never beyond %.3f (limit %.3f), sideways %.1f -> %.1f, speed %.1f -> %.1f"
			% [str(_events), max_x, limit, out_before, out_after, speed_before, speed_after])
	k.free()

	# grinding along a rail under power never gets through it
	var k2 := _kart(track, 4.0)
	var worst := 0.0
	for _i in 600:
		k2.in_throttle = 1.0
		k2.in_steer = -1.0
		k2.tick(DT)
		var lim := track.half_width_at(k2.s) - k2.tuning.radius
		worst = maxf(worst, absf(k2.x) - lim)
	_check(worst <= 1.0e-3, "rails: a kart steering into the left rail got %.3f m past it" % worst)
	_check(k2.progress > 20.0, "rails: a kart held against the rail should still make progress (%.1f m)" % k2.progress)
	k2.free()


func _test_engine(track: TrackPath) -> void:
	var flat := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(600.0).build(false)
	var k := _kart(flat, 20.0)
	var t90 := -1.0
	var t_top := -1.0
	for i in 120 * 9:
		k.in_throttle = 1.0
		k.tick(DT)
		if t90 < 0.0 and k.speed >= 0.9 * k.top_speed:
			t90 = (i + 1) * DT
		if t_top < 0.0 and k.speed >= k.top_speed - 1.0e-6:
			t_top = (i + 1) * DT
	_check(t90 > 2.5 and t90 < 3.5, "engine: 0 -> 90 %% took %.2f s (design: about 3)" % t90)
	_check(absf(k.speed - 40.0) < 1.0e-3, "engine: top speed is %.3f, expected 40" % k.speed)
	_check(t_top > 0.0, "engine: never reached top speed")
	print("  engine: 0 -> 90 %% in %.2f s, top speed %.2f m/s reached after %.2f s" % [t90, k.speed, t_top])
	# brake to a stop, then reverse
	var t_stop := -1.0
	for i in 600:
		k.in_throttle = 0.0
		k.in_brake = 1.0
		k.tick(DT)
		if t_stop < 0.0 and k.speed <= 0.0:
			t_stop = (i + 1) * DT
	_check(t_stop > 0.6 and t_stop < 1.6, "engine: braking from top speed took %.2f s" % t_stop)
	_check(absf(k.speed + k.tuning.reverse_speed) < 1.0e-3, "engine: reverse speed is %.3f, expected -12" % k.speed)
	# coasting slows down but takes its time
	var k2 := _kart(flat, 20.0)
	k2.vel = k2.heading * 40.0
	for _i in 120:
		k2.tick(DT)
	_check(k2.speed > 25.0 and k2.speed < 36.0, "engine: after 1 s of coasting from 40 the speed is %.1f" % k2.speed)
	# half throttle settles at half speed
	for _i in 1200:
		k2.in_throttle = 0.5
		k2.tick(DT)
	_check(absf(k2.speed - 20.0) < 0.05, "engine: half throttle settled at %.2f m/s, expected 20" % k2.speed)
	k.free()
	k2.free()


func _test_lock_and_bump(track: TrackPath) -> void:
	# countdown lock: inputs are ignored
	var k := _kart(track, 10.0)
	_watch(k)
	k.control_locked = true
	var p0 := k.pos
	for _i in 240:
		k.in_throttle = 1.0
		k.in_steer = 1.0
		k.in_drift = true
		k.in_overdrive = true
		k.tick(DT)
	_check(k.pos.distance_to(p0) < 1.0e-5 and k.speed == 0.0, "lock: a locked kart moved")
	_check(k.race_clock == 0.0, "lock: the race clock ran during the countdown")
	# throttle held for 2 s is too early for a rocket start
	k.control_locked = false
	k.tick(DT)
	_check(not ("boost:start" in _events), "lock: a rocket start was given for holding the throttle all countdown")
	k.free()
	# throttle pressed 0.3 s before GO earns one
	var k2 := _kart(track, 10.0)
	_watch(k2)
	k2.control_locked = true
	for i in 240:
		k2.in_throttle = 1.0 if i >= 240 - 36 else 0.0
		k2.tick(DT)
	k2.control_locked = false
	k2.tick(DT)
	_check("boost:start" in _events, "lock: no rocket start for a well-timed throttle press")
	_check(absf(k2.boost_factor - k2.tuning.start_boost_factor) < 1.0e-6, "lock: rocket start factor is %.3f" % k2.boost_factor)
	k2.free()

	# bump: an instant sideways shove that grip then eats
	var flat := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(200.0).build(false)
	var k3 := _kart(flat, 10.0)
	k3.vel = k3.heading * 30.0
	k3.in_throttle = 0.75
	k3.tick(DT)
	k3.bump(flat.right_at(k3.s) * 6.0 + k3.up_dir * 50.0)
	k3.tick(DT)
	_check(k3.grounded and k3.h == 0.0, "bump: a bump must not lift a kart off the road")
	_check(k3.slip > 4.0, "bump: sideways speed after the bump is %.2f" % k3.slip)
	for _i in 120:
		k3.tick(DT)
	_check(k3.x > 0.3 and absf(k3.slip) < 0.05, "bump: after 1 s x = %.2f, slip = %.3f" % [k3.x, k3.slip])
	# respawn(): manual reset
	k3.respawn()
	_check(k3.respawning and k3.x == 0.0 and k3.speed == 0.0, "manual respawn did not reset the kart")
	k3.free()
