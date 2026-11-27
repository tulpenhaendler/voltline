extends SceneTree
## QA regression: a kart that leaves the road BACKWARDS into the Spark Gap (from the
## landing side) must respawn at the gap, not 400 m further down the lap.
##
## Input script (pad only): miss the jump (arrive at the lip at ~10 m/s), get respawned
## 6 m past the gap, hold LT/B (brake = reverse) for 2 s. The kart rolls back into the
## gap, falls, and Kart._respawn_point() walks 400 m FORWARD looking for "the gap ahead".
##
## Also measured: what that is worth against driving the same stretch honestly.

const QA := preload("res://tests/kart_fuzz_lib.gd")
const DT := 1.0 / 120.0


func _initialize() -> void:
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var feat := Level.make_features()
	var gap_s0: float = track.gaps()[0]["s0"]
	var gap_s1: float = track.gaps()[0]["s1"]
	var fails: Array[String] = []

	# ---- A: the minimal case: stand 6 m past the gap (where a gap respawn puts you), reverse ----
	var pair := QA.solo_race(track, pl)
	var race: RaceManager = pair[0]
	var kart: Kart = pair[1]
	kart.setup(track, gap_s1 + 6.0, 0.0)
	var p0 := kart.progress
	race.set_player_driver(QA.ScriptedDriver.new(kart, func(_k: Kart, _t: float) -> Dictionary: return {"brake": 1.0}))
	var respawn_s := PackedFloat32Array()
	kart.respawned.connect(func() -> void: respawn_s.append(kart.s))
	var t := 0.0
	while respawn_s.is_empty() and t < 10.0:
		race.tick(DT)
		t += DT
	print("A: standing at s=%.1f (6 m past the gap), brake held: respawned after %.2f s at s=%.1f (%s), progress %+.1f m" % [
			gap_s1 + 6.0, t, respawn_s[0] if not respawn_s.is_empty() else -1.0, track.section_of(kart.s), kart.progress - p0])
	if respawn_s.is_empty():
		fails.append("A: never respawned")
	elif kart.progress - p0 > 30.0:
		fails.append("A: reversing into the gap from the landing side moved the kart %.1f m forward (s=%.1f -> s=%.1f, %s)" % [
				kart.progress - p0, gap_s1 + 6.0, kart.s, track.section_of(kart.s)])
	race.free()

	# ---- B: the whole mishap with buttons only, and what it is worth -----------------------------
	# honest: full throttle from the start of the ramp section at 40 m/s
	var target_s: float = 1570.0
	var times := {}
	for mode: String in ["honest", "exploit"]:
		pair = QA.solo_race(track, pl)
		race = pair[0]
		kart = pair[1]
		kart.setup(track, float(feat["ramp"]) - 30.0, 0.0)
		kart.vel = kart.heading * 40.0
		var phase := PackedInt32Array([0])
		var n_resp := PackedInt32Array([0])
		kart.respawned.connect(func() -> void: n_resp[0] += 1)
		var drv := QA.ScriptedDriver.new(kart, func(k: Kart, _t: float) -> Dictionary:
			var steer := QA.lane_steer(track, k, 0.0)
			if mode == "honest" or n_resp[0] >= 2:
				return {"throttle": 1.0, "steer": steer}
			if n_resp[0] == 0:
				# brake on the ramp so the jump is missed
				if k.grounded and k.speed > 12.0:
					return {"brake": 1.0}
				return {"throttle": 0.35}
			# respawned past the gap: reverse into it
			return {"brake": 1.0})
		race.set_player_driver(drv)
		t = 0.0
		var p_start := kart.progress
		while kart.progress - p_start < target_s - (float(feat["ramp"]) - 30.0) + 60.0 and t < 40.0:
			race.tick(DT)
			t += DT
		times[mode] = t
		print("B %s: from s=%.1f at 40 m/s to s=%.0f: %.2f s (%d respawns, speed there %.1f m/s)" % [mode, float(feat["ramp"]) - 30.0,
				target_s + 60.0, t, n_resp[0], kart.speed])
		race.free()
	print("B: missing the jump on purpose and reversing into the gap is %+.2f s against driving it" % (float(times["exploit"]) - float(times["honest"])))

	for f in fails:
		print("  FAIL: ", f)
	if fails.is_empty():
		print("TEST kart_gap_reverse: PASS")
		quit(0)
	else:
		print("TEST kart_gap_reverse: FAIL %d" % fails.size())
		quit(1)
