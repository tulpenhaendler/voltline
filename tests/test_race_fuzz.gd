extends SceneTree
## The clumsy human in a real race. Six karts of RaceRoster under RaceManager, the
## player's kart driven by seeded nonsense (kart_fuzz_lib.gd) for `fuzz` seconds of race
## time, then handed to its autopilot (a competent driver picks up the pad) until the
## race is over. Checked on every tick:
##   - every kart: the Checker invariants (finite, grounded h = 0, rails, drift 0..3,
##     meter only raised by batteries, boost bounded, respawn lands on the road ...)
##   - ranks are a permutation of 1..6; nobody moves during the countdown
##   - a kart is only `finished` with progress >= laps * length; places are 1..n in order
##   - progress cannot be farmed: a kart's progress never exceeds the distance it really
##     drove forward plus 25 m per respawn
##   - the race ends: everyone home within `home` seconds of the hand-over
##
##   godot --headless --path . --script res://tests/test_race_fuzz.gd -- from=1 seeds=24 fuzz=150 laps=2

const QA := preload("res://tests/kart_fuzz_lib.gd")
const DT := 1.0 / 120.0
const S := RaceManager.State

var _fails: Array[String] = []
var _args: Dictionary = {}


func _arg(name: String, def: float) -> float:
	return float(_args.get(name, def))


func _fail(msg: String) -> void:
	if _fails.size() < 60:
		_fails.append(msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	var from := int(_arg("from", 1))
	var seeds := int(_arg("seeds", 2))
	var fuzz_s := _arg("fuzz", 150.0)
	var laps := int(_arg("laps", 2))
	var home_s := _arg("home", 420.0)
	var verbose := int(_arg("verbose", 0)) != 0
	var only_persona := int(_arg("persona", -1))

	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var t0 := Time.get_ticks_msec()
	var sim := 0.0
	var worst_home := 0.0
	var total_bumps := PackedInt32Array([0])
	var bump_falls := 0
	var ai_falls := 0
	var ai_respawns := 0

	for seed_value in range(from, from + seeds):
		var race := RaceManager.new()
		race.race_seed = seed_value
		race.total_laps = laps
		race.setup(track, pl)
		race.spawn_field(null, false)
		var player: Kart = race.player
		var persona := only_persona if only_persona >= 0 else seed_value % QA.Persona.COUNT
		var drv := QA.FuzzDriver.new(player, track, seed_value * 31 + 7, persona)
		drv.respawn_rate = [0.0, 0.05, 0.4][seed_value % 3]
		race.set_player_driver(drv)
		var label := "race seed %d %s" % [seed_value, QA.PERSONA_NAMES[persona]]
		var n := race.karts.size()
		var checkers: Array = []
		var honest := PackedFloat64Array()        # metres really driven forward (no respawn jumps)
		var respawn_count := PackedInt32Array()
		var prev_prog := PackedFloat64Array()
		var resp_flag := PackedByteArray()
		honest.resize(n)
		respawn_count.resize(n)
		prev_prog.resize(n)
		resp_flag.resize(n)
		for i in n:
			var k: Kart = race.karts[i]
			var c := QA.Checker.new(k, track, "%s %s" % [label, k.display_name])
			c.solo = false
			checkers.append(c)
			var idx := i
			k.respawned.connect(func() -> void:
				resp_flag[idx] = 1
				respawn_count[idx] += 1)
		race.karts_bumped.connect(func(a: Kart, b: Kart, _st: float) -> void:
			total_bumps[0] += 1
			(checkers[race.karts.find(a)] as QA.Checker).note_bump()
			(checkers[race.karts.find(b)] as QA.Checker).note_bump())
		var states: Array = []
		race.state_changed.connect(func(st: int) -> void: states.append(st))
		var places: Array = []
		race.kart_finished.connect(func(k: Kart, place: int) -> void:
			places.append(place)
			if k.progress < laps * track.length - 0.5:
				_fail("%s: %s finished with progress %.1f of %.1f" % [label, k.display_name, k.progress, laps * track.length]))

		race.start_race()
		for c: QA.Checker in checkers:
			c.resync()
		for i in n:
			prev_prog[i] = (race.karts[i] as Kart).progress
		var grid_prog := prev_prog.duplicate()
		var ranks := PackedInt32Array()
		ranks.resize(n)
		var ticks := 0
		var handed := false
		var hand_tick := 0
		var fuzz_ticks := int(fuzz_s * 120.0)
		var limit := fuzz_ticks + int(home_s * 120.0) + 600
		var rank_bad := false
		var farm_bad := false
		while not race.everyone_finished and ticks < limit:
			if not handed and race.state == S.RACING and race.clock >= fuzz_s:
				handed = true
				hand_tick = ticks
				race.player_autopilot = true
				if verbose:
					print("  %s: hand-over at s=%.1f x=%.2f v=%.1f nose.fwd=%.2f lap %d rank %d" % [label, player.s, player.x, player.speed,
							player.heading.dot(track.fwd_at(player.s)), player.lap, player.rank])
			var counting := race.state == S.COUNTDOWN
			race.tick(DT)
			ticks += 1
			ranks.fill(0)
			for i in n:
				var k: Kart = race.karts[i]
				(checkers[i] as QA.Checker).after_tick()
				if counting and race.state == S.COUNTDOWN and (absf(k.speed) > 1.0e-6 or absf(k.progress - grid_prog[i]) > 1.0e-4):
					_fail("%s: %s moved during the countdown" % [label, k.display_name])
				if k.rank >= 1 and k.rank <= n:
					ranks[k.rank - 1] += 1
				var dp := k.progress - prev_prog[i]
				prev_prog[i] = k.progress
				if resp_flag[i] != 0:
					resp_flag[i] = 0
				elif dp > 0.0:
					honest[i] += dp
				if not farm_bad and k.progress - grid_prog[i] > honest[i] + 25.0 * respawn_count[i] + 1.0:
					farm_bad = true
					_fail("%s: %s has progress %.1f m but only drove %.1f m forward (%d respawns) at clock %.1f, s=%.1f" % [label,
							k.display_name, k.progress - grid_prog[i], honest[i], respawn_count[i], race.clock, k.s])
				if k.finished and k.progress < laps * track.length - 0.5 and not farm_bad:
					pass
			if not rank_bad:
				for i in n:
					if ranks[i] != 1:
						rank_bad = true
						_fail("%s: ranks are not a permutation at tick %d" % [label, ticks])
						break
		sim += ticks * DT
		# ---- the race ended --------------------------------------------------------------------
		if not race.everyone_finished:
			var txt := ""
			for k: Kart in race.karts:
				txt += "%s[lap %d s=%.0f x=%.1f v=%.1f fin=%s nose=%.2f] " % [k.display_name, k.lap, k.s, k.x, k.speed, k.finished,
						k.heading.dot(track.fwd_at(k.s))]
			_fail("%s: the race did not end within %.0f s of the hand-over: %s" % [label, home_s, txt])
		else:
			var home := (ticks - hand_tick) * DT
			worst_home = maxf(worst_home, home)
			if race.state != S.FINISHED:
				_fail("%s: everyone finished but the state is %d" % [label, race.state])
			for i in places.size():
				if int(places[i]) != i + 1:
					_fail("%s: finishing places out of order: %s" % [label, str(places)])
					break
			if places.size() != n:
				_fail("%s: %d kart_finished signals" % [label, places.size()])
			var want_states := [S.COUNTDOWN, S.RACING, S.FINISHED]
			if states != want_states:
				_fail("%s: state sequence %s" % [label, str(states)])
			for k: Kart in race.karts:
				if k.lap_times.size() < laps:
					_fail("%s: %s finished with %d lap times" % [label, k.display_name, k.lap_times.size()])
			if verbose:
				print("  %s: over at clock %.1f, %.1f s after the hand-over; player rank %d, respawns %d" % [label, race.clock, home,
						player.rank, respawn_count[n - 1]])
		for c: QA.Checker in checkers:
			for f in c.fails:
				_fail(f)
			bump_falls += c.falls
			if c.kart != player:
				ai_falls += c.falls
				ai_respawns += c.respawns
		# lap times add up to the finishing time
		for k: Kart in race.karts:
			if k.finished and k.lap_times.size() >= laps:
				var sum := 0.0
				for li in laps:
					sum += k.lap_times[li]
				if absf(sum - k.finish_time) > 0.03:
					_fail("%s: %s lap times sum to %.3f but it finished at %.3f" % [label, k.display_name, sum, k.finish_time])
		race.free()

	print("race fuzz: %d seeds from %d, %.0f s simulated in %.1f s; slowest finish %.1f s after the hand-over; %d bumps, %d falls (computer karts: %d falls, %d respawns)" % [
			seeds, from, sim, (Time.get_ticks_msec() - t0) / 1000.0, worst_home, total_bumps[0], bump_falls, ai_falls, ai_respawns])
	for f in _fails:
		print("  FAIL: ", f)
	if _fails.is_empty():
		print("TEST race_fuzz: PASS")
		quit(0)
	else:
		print("TEST race_fuzz: FAIL %d" % _fails.size())
		quit(1)
