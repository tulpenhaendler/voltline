extends SceneTree
## A kart must never be moved sideways by metres in a single tick.
## Rails are "infinitely tall", and Kart.tick() step 5 used to clamp x for ANY kart
## beyond a rail, however far outside it was. A kart off the side of the road in the air
## where there is no rail (over the Spark Gap, or having slid off the open edge of Live
## Wire) was snapped back onto the road in one tick when the rails started again (up to
## 19.6 m), and one on the outer metre of Live Wire was moved 1.2 m at the first rail post.
## Now a rail only holds a kart that is inside it, a kart that is off the road where a
## rail begins falls, and a rail that begins after an open edge or a gap is flared
## (TrackPath.rail_out_at) so the outer metre of the road is steered in, not moved.
##
##   godot --headless --path . --script res://tests/test_kart_rail_snap.gd

const QA := preload("res://tests/kart_fuzz_lib.gd")
const DT := 1.0 / 120.0
const LIMIT := 1.0     ## metres of sideways movement in one tick that is clearly a teleport (60 m/s sideways = 0.5 m)


func _case(track: TrackPath, pl: Dictionary, s0: float, x0: float, v0: float, yaw_deg: float, steer_from: float, steer: float, seconds: float) -> Dictionary:
	var pair := QA.solo_race(track, pl)
	var race: RaceManager = pair[0]
	var kart: Kart = pair[1]
	kart.setup(track, s0, x0)
	kart.heading = kart.heading.rotated(kart.up_dir, -deg_to_rad(yaw_deg))      # + = nose to the right
	kart.vel = kart.heading * v0
	race.set_player_driver(QA.ScriptedDriver.new(kart, func(k: Kart, _t: float) -> Dictionary:
		if k.s >= steer_from and k.grounded and not k.respawning and k.s < steer_from + 60.0:
			return {"throttle": 1.0, "steer": steer}
		return {"throttle": 1.0, "steer": QA.lane_steer(track, k, 0.0) if (steer_from < 1.0e8 and k.grounded) else 0.0}))
	var out := {"jump": 0.0, "jump_s": 0.0, "from_x": 0.0, "to_x": 0.0, "falls": 0, "landed": false, "h": 0.0}
	kart.fell_off.connect(func() -> void: out["falls"] += 1)
	kart.landed.connect(func(_i: float) -> void: out["landed"] = true)
	var t := 0.0
	while t < seconds:
		var x_prev := kart.x
		var h_prev := kart.h
		var resp := kart.respawning
		race.tick(DT)
		t += DT
		if not resp and not kart.respawning and absf(kart.x - x_prev) > float(out["jump"]):
			out["jump"] = absf(kart.x - x_prev)
			out["jump_s"] = kart.s
			out["from_x"] = x_prev
			out["to_x"] = kart.x
			out["h"] = h_prev
	race.free()
	return out


func _initialize() -> void:
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var gap_s0: float = track.gaps()[0]["s0"]
	var lw1: float = track.marks["reactor_ring"]
	var fails: Array[String] = []
	# ---- the flare itself: only where a rail begins, and gone after RAIL_FLARE_LENGTH ----
	var gap_s1: float = track.gaps()[0]["s1"]
	for side: int in [-1, 1]:
		var at_start := track.rail_out_at(gap_s1 + 0.01, side)
		var at_live := track.rail_out_at(lw1 + 0.01, side)
		if absf(at_start - TrackPath.RAIL_FLARE_OUT) > 0.05 or absf(at_live - TrackPath.RAIL_FLARE_OUT) > 0.05:
			fails.append("side %d: the rail is %.2f m (landing) / %.2f m (after Live Wire) outside the road where it begins, want %.2f" % [
					side, at_start, at_live, TrackPath.RAIL_FLARE_OUT])
		var half := track.rail_out_at(gap_s1 + TrackPath.RAIL_FLARE_LENGTH * 0.5, side)
		if absf(half - TrackPath.RAIL_FLARE_OUT * 0.5) > 0.08:
			fails.append("side %d: half way down the flare the rail is %.2f m out" % [side, half])
		for s: float in [gap_s1 + TrackPath.RAIL_FLARE_LENGTH + 1.0, gap_s0 - 0.5, gap_s0 - 10.0, 50.0, 600.0, lw1 - 5.0, lw1 + 40.0]:
			if track.rail_out_at(s, side) != 0.0:
				fails.append("side %d: rail_out_at(%.1f) is %.2f, want 0 (no flare there)" % [side, s, track.rail_out_at(s, side)])
	# the fence is drawn where the karts feel it: wider than the road at the landing
	var fence := TrackMesher.rails(track)
	var widest := 0.0
	var fence_verts: PackedVector3Array = fence.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var landing := track.pos_at(gap_s1 + 1.0)
	for v in fence_verts:
		if v.distance_to(landing) > 14.0:
			continue
		var c := track.project(v, gap_s1 + 1.0)
		if c.x > gap_s1 - 0.5 and c.x < gap_s1 + 3.0:
			widest = maxf(widest, absf(c.y) - track.half_width_at(c.x))
	fence.free()
	print("-- rail flare: %.2f m outside the road where a rail begins, over %.0f m; the fence mesh stands %.2f m outside the road at the landing --" % [
			TrackPath.RAIL_FLARE_OUT, TrackPath.RAIL_FLARE_LENGTH, widest])
	if widest < TrackPath.RAIL_FLARE_OUT - 0.2:
		fails.append("the fence mesh is not flared at the landing (%.2f m outside the road edge)" % widest)
	print("-- Spark Gap taken at an angle (kart 4 m before the lip at 40 m/s, nose turned) --")
	for c: Array in [[5.0, 15.0], [5.0, 25.0], [5.0, 35.0], [-5.0, -25.0], [0.0, 35.0], [0.0, 45.0], [6.5, 10.0]]:
		var r := _case(track, pl, gap_s0 - 4.0, c[0], 40.0, c[1], 1.0e9, 0.0, 2.5)
		print("   x0 = %+.1f, nose %+.0f deg: largest sideways move in one tick %.2f m (x %.2f -> %.2f at s=%.1f, h=%.2f); landed %s, falls %d" % [
				c[0], c[1], float(r["jump"]), float(r["from_x"]), float(r["to_x"]), float(r["jump_s"]), float(r["h"]), r["landed"], int(r["falls"])])
		if float(r["jump"]) > LIMIT:
			fails.append("Spark Gap, x0 %+.1f nose %+.0f deg: the kart was moved %.2f m sideways in one tick" % [c[0], c[1], float(r["jump"])])
	# the same thing with nothing but buttons: a player who starts a drift on the ramp and holds it over the jump
	print("-- Spark Gap with buttons only: up the middle of the ramp at 44 m/s, drift (RB + full stick) from N metres before the lip, held through the jump --")
	for c: Array in [[10.0, -1.0], [16.0, -1.0], [22.0, -1.0], [28.0, -1.0], [22.0, 1.0], [16.0, 1.0]]:
		var pair := QA.solo_race(track, pl)
		var race: RaceManager = pair[0]
		var kart: Kart = pair[1]
		kart.setup(track, gap_s0 - 60.0, 0.0)
		kart.vel = kart.heading * 44.0
		var from_s: float = gap_s0 - float(c[0])
		var dir: float = c[1]
		race.set_player_driver(QA.ScriptedDriver.new(kart, func(k: Kart, _t: float) -> Dictionary:
			if k.s >= from_s and k.s < gap_s0 + 40.0:
				return {"throttle": 1.0, "steer": dir, "drift": true}
			return {"throttle": 1.0}))
		var jump := 0.0
		var from_x := 0.0
		var to_x := 0.0
		var falls := PackedInt32Array([0])
		kart.fell_off.connect(func() -> void: falls[0] += 1)
		var lip_x := 0.0
		var was_grounded := true
		for _i in 300:
			var x_prev := kart.x
			var resp := kart.respawning
			race.tick(DT)
			if was_grounded and not kart.grounded:
				lip_x = kart.x
			was_grounded = kart.grounded
			if not resp and not kart.respawning and absf(kart.x - x_prev) > jump:
				jump = absf(kart.x - x_prev)
				from_x = x_prev
				to_x = kart.x
		print("   drift %s from %2.0f m before the lip: left the lip at x=%+.2f; largest sideways move in one tick %.2f m (x %+.2f -> %+.2f); falls %d" % [
				"left" if dir < 0.0 else "right", float(c[0]), lip_x, jump, from_x, to_x, falls[0]])
		if jump > LIMIT:
			fails.append("Spark Gap, drift %s from %.0f m before the lip: the kart was moved %.2f m sideways in one tick" % ["left" if dir < 0.0 else "right", float(c[0]), jump])
		race.free()
	print("-- Live Wire: full lock right from s, sliding off the open edge shortly before the rails return (s=%.1f) --" % lw1)
	for back: float in [44.0, 38.0, 34.0, 32.0, 30.0, 28.0, 26.0, 24.0, 22.0, 18.0]:
		var r := _case(track, pl, lw1 - 80.0, 0.0, 40.0, 0.0, lw1 - back, 1.0, 4.0)
		print("   lock from %.0f m before the rails: largest sideways move in one tick %.2f m (x %.2f -> %.2f at s=%.1f, h=%.2f); falls %d" % [
				back, float(r["jump"]), float(r["from_x"]), float(r["to_x"]), float(r["jump_s"]), float(r["h"]), int(r["falls"])])
		if float(r["jump"]) > LIMIT:
			fails.append("Live Wire, lock from %.0f m before the rails: the kart was moved %.2f m sideways in one tick" % [back, float(r["jump"])])
	# a kart that never left the road: Live Wire lets the centre run to 5.35 m, the rail that starts at its end only to 3.9 m
	print("-- Live Wire: holding a lane near the open edge, on the road all the way, into the first metre of rail --")
	for lane: float in [3.6, 4.2, 4.6, -4.2]:
		var pair := QA.solo_race(track, pl)
		var race: RaceManager = pair[0]
		var kart: Kart = pair[1]
		kart.setup(track, lw1 - 60.0, lane)
		kart.vel = kart.heading * 36.0
		race.set_player_driver(QA.ScriptedDriver.new(kart, func(k: Kart, _t: float) -> Dictionary:
			return {"throttle": 0.9, "steer": QA.lane_steer(track, k, lane)}))
		var jump := 0.0
		var from_x := 0.0
		var to_x := 0.0
		var at_s := 0.0
		var airborne := false
		var hits := PackedInt32Array([0])
		kart.wall_hit.connect(func(_st: float) -> void: hits[0] += 1)
		for _i in 300:
			var x_prev := kart.x
			var resp := kart.respawning
			race.tick(DT)
			airborne = airborne or not kart.grounded
			if not resp and not kart.respawning and absf(kart.x - x_prev) > jump:
				jump = absf(kart.x - x_prev)
				from_x = x_prev
				to_x = kart.x
				at_s = kart.s
		print("   lane %+.1f: largest sideways move in one tick %.2f m (x %+.2f -> %+.2f at s=%.1f); ever off the ground: %s; wall_hit signals %d" % [lane, jump, from_x, to_x, at_s, airborne, hits[0]])
		if jump > 0.5:
			fails.append("Live Wire, lane %+.1f held on the road: the kart was moved %.2f m sideways in one tick where the rails start" % [lane, jump])
		race.free()
	# and the manual respawn next to the lip
	print("-- the respawn button on the ramp, standing still N metres before the lip --")
	for back: float in [8.0, 4.0, 3.0, 2.0, 0.5]:
		var pair := QA.solo_race(track, pl)
		var race: RaceManager = pair[0]
		var kart: Kart = pair[1]
		kart.setup(track, gap_s0 - back, 0.0)
		kart.respawn()
		print("   %.1f m before the lip (s=%.1f): respawn puts the kart at s=%.1f (%+.1f m)" % [back, gap_s0 - back, kart.s, kart.s - (gap_s0 - back)])
		# either where it stands, or well clear of the far edge: never on an edge
		var stays := absf(kart.s - (gap_s0 - back)) < 0.01 and back > 3.0
		var past := kart.s >= gap_s1 + kart.tuning.respawn_gap_ahead - 1.0 and kart.s <= gap_s1 + kart.tuning.respawn_gap_ahead + 1.0
		if not (stays or past):
			fails.append("the respawn button %.1f m before the lip puts the kart at s=%.1f (lip %.1f, far edge %.1f)" % [back, kart.s, gap_s0, gap_s1])
		race.free()
	for f in fails:
		print("  FAIL: ", f)
	if fails.is_empty():
		print("TEST kart_rail_snap: PASS")
		quit(0)
	else:
		print("TEST kart_rail_snap: FAIL %d" % fails.size())
		quit(1)
