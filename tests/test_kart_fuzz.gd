extends SceneTree
## The clumsy human, solo. One real Kart on Coilspire Circuit under a real RaceManager
## (batteries, pads, laps), driven by seeded nonsense (kart_fuzz_lib.gd FuzzDriver) from
## random places on the lap, with the DESIGN.md section 6 invariants checked on every
## tick (kart_fuzz_lib.gd Checker): finite state, grounded means on the road and inside
## the rails, the meter only moves by batteries, a respawn never carries the kart down
## the lap, and the kart is never moved sideways by a metre in one tick.
##
## Each seed: put the kart somewhere (any s, any x on the road, any speed, sometimes
## facing backwards), then several episodes of [fuzz 2-25 s] + [recovery 6 s]. In the
## recovery the "human" just holds the throttle (odd episodes: and steers for the middle
## of the road). After it the kart must not be wedged.
##
## The default run is 40 seeds plus the seeds that found bugs (about 15 s). More:
##   godot --headless --path . --script res://tests/test_kart_fuzz.gd -- from=1 seeds=400 episodes=6
##   ... -- from=37 seeds=1 verbose=1        # replay one seed

const QA := preload("res://tests/kart_fuzz_lib.gd")
const DT := 1.0 / 120.0
const KNOWN_BAD: Array[int] = [27, 420, 471, 561]

var _fails: Array[String] = []
var _stuck: Array[String] = []
var _wrongway: Array[String] = []
var _args: Dictionary = {}


func _arg(name: String, def: float) -> float:
	return float(_args.get(name, def))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	var from := int(_arg("from", 1))
	var seeds := int(_arg("seeds", 40))
	var episodes := int(_arg("episodes", 5))
	var verbose := int(_arg("verbose", 0)) != 0
	var only_persona := int(_arg("persona", -1))

	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var feat := Level.make_features()
	var hot: Array[float] = []           # places worth starting at
	for key: String in feat:
		for off: float in [-12.0, -3.0, 0.5, 6.0]:
			hot.append(track.wrap_s(float(feat[key]) + off))
	hot.append_array([0.5, track.length - 0.5, track.length - 20.0, 1150.0, 1163.0, 1165.0, 1172.0, 614.0, 900.0, 1540.0, 1730.0])

	var visited := PackedByteArray()
	var stopped := PackedByteArray()
	var reversed := PackedByteArray()
	var sim_seconds := 0.0
	var total_respawns := 0
	var total_falls := 0
	var max_fwd := 0.0
	var max_speed := 0.0
	var max_boost := 0.0
	var batteries := 0
	var t0 := Time.get_ticks_msec()
	var snap_seeds := 0
	var snap_total := 0
	var snap_max := 0.0
	var snap_note := ""
	var snap_by := {}

	var seed_list: Array[int] = []
	for v in range(from, from + seeds):
		seed_list.append(v)
	if not _args.has("from") and not _args.has("seeds"):
		# seeds that once found a bug: 561 a 19.6 m sideways snap onto the road where the
		# rails return; 27, 420 and 471 a respawn 400 m down the lap after reversing into the gap
		for v: int in KNOWN_BAD:
			if not seed_list.has(v):
				seed_list.append(v)
	for seed_value: int in seed_list:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value * 7919 + 13
		var race := RaceManager.new()
		race.total_laps = 1000000
		race.setup(track, pl)
		var kart := Kart.new()
		kart.visuals_enabled = false
		kart.auto_tick = false
		kart.is_player = true
		kart.display_name = "VOLT"
		race.add_child(kart)
		race.add_kart(kart, {"name": "VOLT", "skill": 0.7, "pace": 1.0, "is_player": true})
		var persona := only_persona if only_persona >= 0 else seed_value % QA.Persona.COUNT
		var drv := QA.FuzzDriver.new(kart, track, seed_value, persona)
		race.set_player_driver(drv)
		race.start_race()
		drv.enabled = false
		while race.state != RaceManager.State.RACING:
			race.tick(DT)
		# somewhere on the lap
		var s0: float = hot[rng.randi() % hot.size()] if rng.randf() < 0.6 else rng.randf() * track.length
		while not track.has_surface(s0):
			s0 = track.wrap_s(s0 + 1.0)
		var hw := track.half_width_at(s0)
		var x0 := rng.randf_range(-1.0, 1.0) * (hw - 1.2)
		kart.setup(track, s0, x0)
		var backwards := rng.randf() < 0.2
		if backwards:
			kart.heading = -kart.heading
		kart.vel = kart.heading * (rng.randf_range(0.0, 50.0) if rng.randf() < 0.7 else 0.0)
		if rng.randf() < 0.3:
			kart.overdrive_charge = 1.0
		var chk := QA.Checker.new(kart, track, "seed %d %s" % [seed_value, QA.PERSONA_NAMES[persona]])
		chk.resync()
		drv.enabled = true
		drv.respawn_rate = [0.0, 0.0, 0.05, 0.3, 2.0][rng.randi() % 5]
		if verbose:
			print("seed %d persona %s start s=%.1f x=%.1f backwards=%s respawn_rate=%.2f" % [seed_value, QA.PERSONA_NAMES[persona], s0, x0, backwards, drv.respawn_rate])

		for ep in episodes:
			drv.recover = false
			if ep > 0 and only_persona < 0:
				drv.persona = rng.randi() % QA.Persona.COUNT
			var fuzz_ticks := int(rng.randf_range(2.0, 25.0) * 120.0)
			for _i in fuzz_ticks:
				race.tick(DT)
				chk.after_tick()
			sim_seconds += fuzz_ticks * DT
			# ---- recovery: a human who just wants to get going again ----------------------
			var snap := "s=%.1f x=%.2f h=%.2f v=%.1f grounded=%s nose.fwd=%.2f %s" % [kart.s, kart.x, kart.h, kart.speed, kart.grounded,
					kart.heading.dot(track.fwd_at(kart.s)), track.section_of(kart.s)]
			drv.recover = true
			drv._uturn = 0.0
			drv.recover_steer = ep % 2 == 1
			var saved_rate := drv.respawn_rate
			drv.respawn_rate = 0.0
			var p_mid := 0.0
			var moved := false
			for i in 720:
				if i == 420:
					p_mid = kart.progress
				race.tick(DT)
				chk.after_tick()
				if i >= 480 and absf(kart.speed) > 3.0:
					moved = true
			sim_seconds += 6.0
			var gain := kart.progress - p_mid
			var tag := "seed %d ep %d (%s, recover %s) from [%s] -> after 6 s: s=%.1f x=%.2f v=%.1f nose.fwd=%.2f gain(last 2.5 s)=%.1f m" % [
					seed_value, ep, QA.PERSONA_NAMES[drv.persona], "steering" if drv.recover_steer else "hands off", snap, kart.s, kart.x,
					kart.speed, kart.heading.dot(track.fwd_at(kart.s)), gain]
			if verbose:
				print("  ", tag)
			if not moved and not kart.respawning and kart.grounded:
				_stuck.append(tag)
			elif gain < 10.0 and drv.recover_steer:
				_wrongway.append(tag)
			drv.respawn_rate = saved_rate

		for f in chk.fails:
			_fails.append(f)
		total_respawns += chk.respawns
		total_falls += chk.falls
		max_fwd = maxf(max_fwd, chk.max_fwd_teleport)
		max_speed = maxf(max_speed, chk.max_speed)
		max_boost = maxf(max_boost, chk.max_boost)
		batteries += chk.batteries
		if chk.snaps > 0:
			snap_seeds += 1
			snap_total += chk.snaps
			if chk.max_snap > snap_max:
				snap_max = chk.max_snap
				snap_note = chk.snap_note
			var pn: String = QA.PERSONA_NAMES[persona]
			snap_by[pn] = int(snap_by.get(pn, 0)) + chk.snaps
		if visited.is_empty():
			visited.resize(chk.s_visited.size())
			stopped.resize(chk.s_visited.size())
			reversed.resize(chk.s_visited.size())
		for i in visited.size():
			visited[i] = visited[i] | chk.s_visited[i]
			stopped[i] = stopped[i] | chk.stopped_at[i]
			reversed[i] = reversed[i] | chk.reversed_at[i]
		race.free()

	# ---- coverage per section ----------------------------------------------------------------
	print("kart fuzz: %d seeds from %d, %.0f s simulated (%.1f h) in %.1f s; respawns %d, falls %d, batteries %d" % [
			seed_list.size(), from, sim_seconds, sim_seconds / 3600.0, (Time.get_ticks_msec() - t0) / 1000.0, total_respawns, total_falls, batteries])
	print("  max speed %.1f m/s, max boost factor %.3f, largest forward respawn teleport %.1f m" % [max_speed, max_boost, max_fwd])
	print("  sideways teleports (> 1 m in one tick, no respawn): %d in %d seeds, largest %.2f m [%s]; by first persona %s" % [snap_total, snap_seeds, snap_max, snap_note, str(snap_by)])
	for sec: Dictionary in pl["sections"]:
		var a := int(sec["s0"])
		var b := mini(int(sec["s1"]), visited.size() - 1)
		var nv := 0
		var ns := 0
		var nr := 0
		for i in range(a, b):
			nv += visited[i]
			ns += stopped[i]
			nr += reversed[i]
		print("  %-16s metres driven %4d / %4d   stood still on %4d   reversed over %4d" % [sec["name"], nv, b - a, ns, nr])
	print("  invariant failures: %d   stuck: %d   no headway after recovery: %d" % [_fails.size(), _stuck.size(), _wrongway.size()])
	for f in _fails.slice(0, 40):
		print("  FAIL: ", f)
	for f in _stuck.slice(0, 20):
		print("  STUCK: ", f)
	for f in _wrongway.slice(0, 25):
		print("  NO HEADWAY: ", f)
	if _fails.is_empty() and _stuck.is_empty() and snap_total == 0:
		print("TEST kart_fuzz: PASS")
		quit(0)
	else:
		print("TEST kart_fuzz: FAIL %d invariant failures, %d stuck, %d sideways teleports" % [_fails.size(), _stuck.size(), snap_total])
		quit(1)
