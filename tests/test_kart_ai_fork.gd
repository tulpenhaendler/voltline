extends SceneTree
## AIDriver on a road that forks (DESIGN.md section 12), on DemoFork, one kart at a
## time and no race: the driver steers along a route (the main lap or the fork's alt
## lap), chooses its branch before each split, reads its place on the route while the
## kart is still on the other lap, and goes with the lap the kart is really on from the
## gore.
##   - alt_share 0 never leaves the main lap, alt_share 1 takes the alt branch every lap
##     and clears its gap every time; neither falls; lap times agree with the lengths of
##     the two laps
##   - the choice replays for a seed, and with alt_share 0.5 both branches get used
##   - every lap is analysed once, however many laps are driven; a track without forks
##     is analysed once and its route is the track
##   - a driver on the wrong side of the trunk 60 m before the split still gets to its
##     branch; one that is too late (20 m before the gore, far side) drives the branch
##     the kart is on, without meeting the point of the gore and without a fall
##   - a kart knocked across the line between the two roads in the split zone recovers
##   - after a respawn the driver goes with the lap the kart is on: a kart too slow for
##     the gap falls in, is put down beyond it and drives on along the alt branch; a kart
##     reset on the way to the split stays on the main lap
##   - skill 0.2 and 1.0 drive four clean laps on either branch
##   - batteries: the driver steers for the list of its route; a slow kart on the other
##     branch at the same place of the lap is not steered round
##   - a lap with two forks (one to the right, one to the left, the first 34 m after the
##     line): three laps analysed, each fork chosen by itself
##
##   godot --headless --path . --script res://tests/test_kart_ai_fork.gd

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _main: TrackPath
var _alt: TrackPath
var _f: TrackFork


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


## What a kart did, counted from its signals, and what must hold on every tick.
class Watch extends RefCounted:
	var to_alt: int = 0
	var to_main: int = 0
	var falls: int = 0
	var respawns: int = 0
	var jumps: int = 0
	var landings: int = 0
	var walls: int = 0
	var hardest: float = 0.0             ## hardest rail hit, m/s
	var bad: String = ""
	var alt_passes: int = 0              ## times it went past the gore on the alt lap
	var main_passes: int = 0             ## ...and on the main lap
	var branch_by_lap: Dictionary = {}   ## kart.lap -> "A" / "M"
	var target_step: float = 0.0         ## most the driver's target moved across the road in one tick, on the way into a fork and out of it
	var target_step_at: float = 0.0      ## ...and where (lap metres)
	var _past: bool = false
	var _target: float = 0.0
	var _driving: bool = false

	func watch(k: Kart) -> void:
		k.lap_switched.connect(func(_fk: TrackFork, alt_now: bool) -> void:
			if alt_now:
				to_alt += 1
			else:
				to_main += 1)
		k.fell_off.connect(func() -> void: falls += 1)
		k.respawned.connect(func() -> void: respawns += 1)
		k.jumped.connect(func() -> void: jumps += 1)
		k.landed.connect(func(_impact: float) -> void: landings += 1)
		k.wall_hit.connect(func(strength: float) -> void:
			walls += 1
			hardest = maxf(hardest, strength))

	# after every Kart.tick()
	func after(k: Kart, ai: AIDriver, f: TrackFork) -> void:
		var gore := f.gore_main if k.fork == null else f.gore_alt
		var join := f.join_main if k.fork == null else f.join_alt
		var between := k.s >= gore and k.s < join
		if between and not _past:
			if k.fork != null:
				alt_passes += 1
			else:
				main_passes += 1
			branch_by_lap[k.lap] = "A" if k.fork != null else "M"
		_past = between
		# the line the driver steers for is one line: nothing in the route's bookkeeping
		# (the choice, a change of lap, the merge, the main lap's line again) makes it
		# jump. Looked at from the choice to the gore and from the join to 100 m after
		# the merge (elsewhere the line has jumps of its own: at a gap, and at the line).
		var driving := not (k.respawning or k.control_locked)
		var near_fork := (k.lap_s > f.split_s - 260.0 and k.lap_s < f.gore_main) or (k.lap_s > f.join_main and k.lap_s < f.merge_main + 100.0)
		if driving and _driving and near_fork and absf(ai.target_x - _target) > target_step:
			target_step = absf(ai.target_x - _target)
			target_step_at = k.lap_s
		_target = ai.target_x
		_driving = driving
		if bad != "":
			return
		if not (k.pos.is_finite() and k.vel.is_finite() and is_finite(k.s) and is_finite(k.x) and is_finite(k.h)
				and is_finite(k.in_steer) and is_finite(k.in_throttle)):
			bad = "non-finite state at s = %.1f" % k.s
		elif k.grounded and k.h != 0.0:
			bad = "grounded with h = %.4f at s = %.1f" % [k.h, k.s]
		elif k.grounded and not k.track.has_surface(k.s):
			bad = "grounded over the gap at s = %.1f" % k.s
		elif between and not k.respawning and ai.route != k.track and k.s > gore + 1.0:
			# from the gore on the driver steers along the lap the kart is really on
			bad = "past the gore at s = %.1f the route is not the lap the kart is on" % k.s


func _kart(s0: float, x0: float, v0: float = 0.0) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(_main, s0, x0)
	k.vel = k.heading * v0
	return k


# Drives `laps` laps from the grid. Returns what happened.
func _laps(share: float, skill: float, seed_value: int, laps: int, track: TrackPath = null) -> Dictionary:
	if track == null:
		track = _main
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, track.length - 14.0, -2.0)
	var ai := AIDriver.new(k, track, skill, seed_value)
	ai.alt_share = share
	var w := Watch.new()
	w.watch(k)
	var ticks := 0
	var forked := not track.forks.is_empty()
	while k.lap_times.size() < laps and ticks < 120 * 60 * laps:
		ai.update(DT)
		k.tick(DT)
		ticks += 1
		if forked:
			w.after(k, ai, track.forks[0])
	var order := ""
	for lap in range(1, laps + 1):
		order += str(w.branch_by_lap.get(lap, "-"))
	var out := {"watch": w, "laps": k.lap_times.duplicate(), "finished": k.lap_times.size() >= laps, "order": order,
			"analyses": ai.analyses, "route_main": ai.route == track, "final": Vector3(k.s, k.x, k.speed)}
	k.free()
	return out


func _mean(times: Array, from: int = 1) -> float:
	var total := 0.0
	var n := 0
	for i in range(from, times.size()):
		total += float(times[i])
		n += 1
	return total / maxi(n, 1)


func _fmt(times: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for lt: float in times:
		parts.append("%.2f" % lt)
	return "[" + ", ".join(parts) + "]"


# A kart put down at a point of the world going `dir` at v0 (on the main lap, as every
# kart starts; the first tick finds the lap it is really on), driven by a new driver
# until it is 80 m beyond the merge. `knock`, if given, is called with the kart and the
# driver before every tick until it returns true (it moves the kart). `top`, if given,
# is the kart's top speed. Returns the Watch, the lap the kart and the route were on
# 12 m after the gore, and how near the kart came to the point of the gore.
func _from(point: Vector3, dir: Vector3, v0: float, s_hint: float, share: float, skill: float, knock: Callable = Callable(), top: float = 0.0) -> Dictionary:
	var c := _main.project(point, s_hint)
	var k := Kart.new()
	k.visuals_enabled = false
	if top > 0.0:
		var tune := KartTuning.new()
		tune.top_speed = top
		k.tuning = tune
	k.setup(_main, c.x, c.y)
	k.heading = (dir - k.up_dir * dir.dot(k.up_dir)).normalized()
	k.vel = k.heading * v0
	var ai := AIDriver.new(k, _main, skill, 9)
	ai.alt_share = share
	var w := Watch.new()
	w.watch(k)
	var branch := ""
	var route_at_gore := ""
	var ticks := 0
	var knocked := false
	var closest := 1.0e9                 # to the point of the V, in metres across the road it is on
	while ticks < 120 * (90 if top > 0.0 else 30):
		if knock.is_valid() and not knocked and knock.call(k, ai):
			knocked = true
		ai.update(DT)
		k.tick(DT)
		ticks += 1
		w.after(k, ai, _f)
		var gore := _f.gore_main if k.fork == null else _f.gore_alt
		if absf(k.s - gore) < 0.4:
			var inner := float(_f.side if k.fork == null else -_f.side)
			closest = minf(closest, k.track.half_width_at(k.s) - k.x * inner)
		if branch == "" and k.s >= gore + 12.0 and k.lap_s < _f.merge_main:
			branch = "alt" if k.fork != null else "main"
			route_at_gore = "alt" if ai.route == _alt else "main"
		if k.fork == null and k.s > _f.merge_main + 80.0:
			break
	var out := {"watch": w, "branch": branch, "route": route_at_gore, "done": k.fork == null and k.s > _f.merge_main + 80.0, "room": closest}
	k.free()
	return out


func _initialize() -> void:
	_main = DemoFork.build()
	_f = DemoFork.fork()
	_alt = _f.alt
	_test_branches()
	_test_route_coordinates()
	_test_choice()
	_test_skills()
	_test_wrong_side()
	_test_back_across()
	_test_too_late()
	_test_knocked()
	_test_respawns()
	_test_pickups()
	_test_rival_on_other_branch()
	_test_two_forks()
	_test_plain_track()
	if _fails.is_empty():
		print("TEST kart_ai_fork: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST kart_ai_fork: FAIL %d checks" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# one branch every lap
# ---------------------------------------------------------------------------

func _test_branches() -> void:
	var laps := 6
	var on_main := _laps(0.0, 0.8, 3, laps)
	var on_alt := _laps(1.0, 0.8, 3, laps)
	var wm: Watch = on_main["watch"]
	var wa: Watch = on_alt["watch"]
	_check(on_main["finished"] and on_alt["finished"], "branches: %d laps were not finished (main %s, alt %s)" % [laps, str(on_main["finished"]), str(on_alt["finished"])])
	_check(wm.bad == "" and wa.bad == "", "branches: %s %s" % [wm.bad, wa.bad])
	_check(wm.to_alt == 0 and wm.to_main == 0 and wm.alt_passes == 0 and wm.main_passes == laps,
			"alt_share 0: the kart left the main lap (%d changes to the alt lap, %d back; branch per lap %s)" % [wm.to_alt, wm.to_main, on_main["order"]])
	_check(wa.to_alt == laps and wa.to_main == laps and wa.alt_passes == laps and wa.main_passes == 0,
			"alt_share 1: %d changes to the alt lap and %d back in %d laps (branch per lap %s)" % [wa.to_alt, wa.to_main, laps, on_alt["order"]])
	_check(wm.falls == 0 and wm.respawns == 0 and wa.falls == 0 and wa.respawns == 0,
			"branches: falls / respawns: main %d / %d, alt %d / %d" % [wm.falls, wm.respawns, wa.falls, wa.respawns])
	# the gap of the alt branch, every lap; the main branch has none
	_check(wa.jumps == laps and wa.landings == laps, "alt_share 1: %d jumps and %d landings in %d laps" % [wa.jumps, wa.landings, laps])
	_check(wm.jumps == 0, "alt_share 0: %d jumps on a lap without a gap" % wm.jumps)
	# the laps differ by the fork's shift and nothing else: so should the lap times
	var tm := _mean(on_main["laps"])
	var ta := _mean(on_alt["laps"])
	var want_alt := tm * _alt.length / _main.length
	_check(absf(ta - want_alt) < 0.15 * want_alt and absf(tm - ta * _main.length / _alt.length) < 0.15 * tm,
			"branches: flying laps of %.2f s on the main lap (%.1f m) and %.2f s on the alt lap (%.1f m) are more than 15 %% off each other's pace" % [
			tm, _main.length, ta, _alt.length])
	# into the fork, through it and out of it the target is one continuous line (a lap
	# takes it across the road and back at up to 0.15 m a tick)
	_check(wm.target_step < 0.2 and wa.target_step < 0.2, "branches: the driver's target jumped %.2f m in a tick at s = %.0f on the main branch, %.2f m at s = %.0f on the alt branch" % [
			wm.target_step, wm.target_step_at, wa.target_step, wa.target_step_at])
	# every lap analysed once, whatever was driven
	_check(int(on_main["analyses"]) == 2 and int(on_alt["analyses"]) == 2, "analyses: %d and %d after %d laps, want 2 (one per lap of the track)" % [
			on_main["analyses"], on_alt["analyses"], laps])
	_check(on_main["route_main"] and on_alt["route_main"], "branches: on the home straight the route should be the main lap again")
	print("  alt_share 0: laps %s  rail hits %d" % [_fmt(on_main["laps"]), wm.walls])
	print("  alt_share 1: laps %s  rail hits %d  jumps %d" % [_fmt(on_alt["laps"]), wa.walls, wa.jumps])
	print("  flying laps: main %.2f s over %.1f m, alt %.2f s over %.1f m (alt at the main lap's pace: %.2f s)" % [tm, _main.length, ta, _alt.length, want_alt])
	print("  largest move of the target in a tick: %.3f m (main branch, at s = %.0f), %.3f m (alt branch, at s = %.0f)" % [wm.target_step, wm.target_step_at,
			wa.target_step, wa.target_step_at])


# ---------------------------------------------------------------------------
# where the kart is on the route
# ---------------------------------------------------------------------------

# While the route is not the lap the kart is on, the driver steers by the kart's place
# on the ROUTE. Seen from outside in the 60 m after the merge: the kart is on the main
# lap again, the route is still the alt lap, and the two laps' s differ by the fork's
# shift there. A driver without weaving or a lane of its own aims exactly at its line,
# look-ahead metres on from where the kart is on the alt lap.
func _test_route_coordinates() -> void:
	var k := _kart(_f.split_s - 150.0, 0.0, 34.0)
	var ai := AIDriver.new(k, _main, 0.8, 3)
	ai.alt_share = 1.0
	ai.wobble = 0.0
	ai.lane_bias = 0.0
	var worst := 0.0
	var worst_main := 0.0                # the same against the main lap's s: what a driver reading the kart's own s would aim at
	var seen := 0
	var approach := 0
	for _i in 120 * 14:
		var s0 := k.s
		var v0 := k.speed
		var on_main := k.fork == null
		ai.update(DT)
		if ai.route == _alt and on_main and not k.respawning:
			var look := clampf(absf(v0) * ai.look_time, 7.0, 30.0)
			if s0 >= _f.merge_main:
				seen += 1
				worst = maxf(worst, absf(ai.target_x - ai.line_at(_f.to_alt(s0) + look)))
				worst_main = maxf(worst_main, absf(ai.target_x - ai.line_at(s0 + look)))
			elif s0 < _f.split_s:
				# before the split the two laps are one road with one s
				approach += 1
				worst = maxf(worst, absf(ai.target_x - ai.line_at(s0 + look)))
		k.tick(DT)
	_check(seen >= 100 and approach >= 300, "route coordinates: the route was the alt lap with the kart on the main lap for %d ticks before the split and %d after the merge" % [approach, seen])
	_check(worst < 0.02, "route coordinates: the target was up to %.3f m off the route's line at the kart's place on the route" % worst)
	_check(_f.shift > 2.0 and worst_main > 0.1, "route coordinates: with a shift of %.2f m the line at the kart's main-lap s should differ (%.3f m)" % [_f.shift, worst_main])
	print("  route = alt lap with the kart on the main lap: %d ticks before the split, %d after the merge; target within %.4f m of the line at the kart's place on the route (%.2f m off at its main-lap s)" % [
			approach, seen, worst, worst_main])
	k.free()


# ---------------------------------------------------------------------------
# the choice
# ---------------------------------------------------------------------------

func _test_choice() -> void:
	var laps := 12
	var a := _laps(0.5, 0.7, 21, laps)
	var b := _laps(0.5, 0.7, 21, laps)
	var wa: Watch = a["watch"]
	var order: String = a["order"]
	_check(a["finished"], "choice: 12 laps with alt_share 0.5 were not finished")
	_check(order == b["order"] and a["laps"] == b["laps"] and a["final"] == b["final"],
			"choice: the same seed gave %s and then %s (laps %s / %s)" % [order, b["order"], _fmt(a["laps"]), _fmt(b["laps"])])
	_check(order.count("A") >= 2 and order.count("M") >= 2 and order.count("A") + order.count("M") == laps,
			"choice: with alt_share 0.5 the branches over %d laps were %s: both should be used" % [laps, order])
	_check(wa.falls == 0 and wa.bad == "", "choice: %d falls; %s" % [wa.falls, wa.bad])
	_check(wa.jumps == wa.alt_passes and wa.landings == wa.alt_passes, "choice: %d jumps and %d landings for %d passes of the alt branch" % [wa.jumps, wa.landings, wa.alt_passes])
	_check(int(a["analyses"]) == 2, "choice: %d analyses after %d laps with both branches, want 2" % [a["analyses"], laps])
	# another seed, another order (three seeds: one may happen to agree)
	var others: Array = []
	for seed_value: int in [22, 23, 24]:
		others.append(str(_laps(0.5, 0.7, seed_value, laps)["order"]))
	_check(others[0] != order or others[1] != order or others[2] != order, "choice: seeds 21..24 all gave the order %s" % order)
	# the share is a share: over many laps and seeds about half
	var alt_n := order.count("A")
	for o: String in others:
		alt_n += o.count("A")
	_check(alt_n >= 14 and alt_n <= 34, "choice: alt_share 0.5 took the alt branch %d times in 48 laps" % alt_n)
	print("  alt_share 0.5, 12 laps: seed 21 %s (twice), seeds 22..24 %s; alt branch %d of 48" % [order, " ".join(others), alt_n])


# ---------------------------------------------------------------------------
# every skill, either branch
# ---------------------------------------------------------------------------

func _test_skills() -> void:
	var laps := 4
	for skill: float in [0.2, 1.0]:
		for share: float in [0.0, 1.0]:
			var r := _laps(share, skill, 11, laps)
			var w: Watch = r["watch"]
			var tag := "skill %.1f on the %s branch" % [skill, "alt" if share > 0.5 else "main"]
			_check(r["finished"], "%s: did not finish %d laps" % [tag, laps])
			_check(w.bad == "", "%s: %s" % [tag, w.bad])
			_check(w.falls == 0 and w.respawns == 0, "%s: %d falls, %d respawns" % [tag, w.falls, w.respawns])
			_check(w.hardest <= 6.0, "%s: hit a rail at %.1f m/s" % [tag, w.hardest])
			if share > 0.5:
				_check(w.alt_passes == laps and w.jumps == laps and w.landings == laps, "%s: %d passes, %d jumps, %d landings in %d laps" % [
						tag, w.alt_passes, w.jumps, w.landings, laps])
			else:
				_check(w.main_passes == laps and w.to_alt == 0, "%s: %d passes of the main branch, %d changes of lap" % [tag, w.main_passes, w.to_alt])
			_check(int(r["analyses"]) == 2, "%s: %d analyses" % [tag, r["analyses"]])
			print("  %s: laps %s  rail hits %d" % [tag, _fmt(r["laps"]), w.walls])


# ---------------------------------------------------------------------------
# on the wrong side, in time and too late
# ---------------------------------------------------------------------------

func _test_wrong_side() -> void:
	# 60 m before the split, 5.5 m to the side of the other branch
	for share: float in [0.0, 1.0]:
		var want := "alt" if share > 0.5 else "main"
		var far := float(-_f.side if share > 0.5 else _f.side) * 5.5
		for v0: float in [26.0, 38.0]:
			var s0 := _f.split_s - 60.0
			var r := _from(_main.to_world(s0, far, 0.0), _main.fwd_at(s0), v0, s0, share, 0.8)
			var w: Watch = r["watch"]
			var tag := "wrong side (x %+.1f, %.0f m/s, heading for the %s branch)" % [far, v0, want]
			_check(r["branch"] == want, "%s: it took the %s branch" % [tag, r["branch"]])
			_check(r["done"] and w.falls == 0 and w.bad == "", "%s: done %s, falls %d %s" % [tag, str(r["done"]), w.falls, w.bad])
			_check(w.hardest <= 6.0, "%s: hit a rail at %.1f m/s" % [tag, w.hardest])
			print("  %s: took %s, %.1f m from the point of the gore, rail hits %d" % [tag, r["branch"], r["room"], w.walls])
	# 25 m before the split: there is road enough at these speeds, but the kart only gets
	# across after the split, where its place on its route is not its place on the lap it
	# is on. It gets to its branch, or sees in time that it will not: never the point of
	# the gore.
	for share: float in [0.0, 1.0]:
		var want := "alt" if share > 0.5 else "main"
		var far := float(-_f.side if share > 0.5 else _f.side) * 5.5
		for v0: float in [16.0, 22.0, 28.0]:
			var s0 := _f.split_s - 25.0
			var r := _from(_main.to_world(s0, far, 0.0), _main.fwd_at(s0), v0, s0, share, 0.8)
			var w: Watch = r["watch"]
			var tag := "wrong side, late (x %+.1f 25 m before the split, %.0f m/s, heading for the %s branch)" % [far, v0, want]
			_check(r["done"] and w.falls == 0 and w.bad == "", "%s: done %s, falls %d %s" % [tag, str(r["done"]), w.falls, w.bad])
			_check(r["route"] == r["branch"] and r["branch"] != "", "%s: branch %s, route %s" % [tag, r["branch"], r["route"]])
			_check(w.hardest <= 6.0 and float(r["room"]) > 1.5, "%s: hit a rail at %.1f m/s, passed %.2f m from the point of the gore" % [tag, w.hardest, r["room"]])
			_check(v0 > 20.0 or r["branch"] == want, "%s: at this speed it should have got across, it took the %s branch" % [tag, r["branch"]])
			print("  %s: took %s, %.1f m from the point of the gore, hardest rail hit %.1f m/s" % [tag, r["branch"], r["room"], w.hardest])


# A slow kart (9 m/s at best) is moved 1.5 m across the line between the two roads 8 and
# 12 m after the split. From 8 m there is time at that speed to cross back before the
# gore, and the driver does: steering by where the kart is on its ROUTE, for its own
# lap's s and x are another road's by now. From 12 m it is a near thing: it may stay.
# (At 9 m/s the alt branch means a fall into its gap: that is the kart, not the driver.)
func _test_back_across() -> void:
	for share: float in [0.0, 1.0]:
		var want := "alt" if share > 0.5 else "main"
		for depth: float in [8.0, 12.0]:
			var s0 := _f.split_s - 40.0
			var knock := func(k: Kart, _ai: AIDriver) -> bool:
				if k.lap_s < _f.split_s + depth:
					return false
				var other := _alt if k.fork == null else _main
				var po := other.project(k.pos, _f.to_alt(k.s) if k.fork == null else _f.to_main(k.s))
				var inner := float(_f.side if k.fork == null else -_f.side)
				var seam := (k.x - po.y) * 0.5 * inner
				k.pos += k.track.right_at(k.s) * (inner * (seam + 1.5 - k.x * inner))
				return true
			var r := _from(_main.to_world(s0, 0.0, 0.0), _main.fwd_at(s0), 9.0, s0, share, 0.8, knock, 9.0)
			var w: Watch = r["watch"]
			var tag := "back across (moved 1.5 m over the line %.0f m after the split at 9 m/s, heading for the %s branch)" % [depth, want]
			_check(w.to_alt + w.to_main >= 2, "%s: the kart changed lap %d times: it should have been put on the other lap and come back" % [tag, w.to_alt + w.to_main])
			_check(r["route"] == r["branch"] and (r["branch"] == want or depth > 10.0), "%s: branch %s, route %s" % [tag, r["branch"], r["route"]])
			_check(r["done"] and w.falls == (1 if r["branch"] == "alt" else 0) and w.bad == "" and w.hardest <= 6.0, "%s: done %s, falls %d, hardest rail hit %.1f m/s %s" % [
					tag, str(r["done"]), w.falls, w.hardest, w.bad])
			_check(float(r["room"]) > 1.5, "%s: passed %.2f m from the point of the gore" % [tag, r["room"]])
			print("  %s: took %s, %.1f m from the point of the gore, %d changes of lap" % [tag, r["branch"], r["room"], w.to_alt + w.to_main])


func _test_too_late() -> void:
	# The driver comes up to the fork on the line of the branch it has chosen. 20 m before
	# the gore the kart is put on the far side of the OTHER road, going along it (as if
	# it had been carried there): the driver stays on that road.
	for share: float in [0.0, 1.0]:
		var to_alt := share < 0.5            # the driver that wants the main branch is put on the alt road, and the other way round
		var lap := _alt if to_alt else _main
		var gore := _f.gore_alt if to_alt else _f.gore_main
		var outer := float(_f.side if to_alt else -_f.side)
		for v0: float in [24.0, 38.0]:
			var s0 := _f.split_s - 120.0
			var routes: Array = []
			var put := func(k: Kart, ai: AIDriver) -> bool:
				if k.lap_s < _f.gore_main - 20.0:
					return false
				routes.append("alt" if ai.route == _alt else "main")
				var at := lap.to_world(gore - 20.0, outer * 5.5, 0.0)
				var dir := lap.fwd_at(gore - 20.0)
				k.pos = at
				k.heading = dir
				k.vel = dir * k.vel.length()
				return true
			var r := _from(_main.to_world(s0, 0.0, 0.0), _main.fwd_at(s0), v0, s0, share, 0.8, put)
			var w: Watch = r["watch"]
			var have := "alt" if to_alt else "main"
			var want := "main" if to_alt else "alt"
			var tag := "too late (put on the far side of the %s road 20 m before the gore, having chosen the %s branch, from %.0f m/s)" % [have, want, v0]
			_check(routes == [want], "%s: before that its route was %s" % [tag, str(routes)])
			_check(r["branch"] == have and r["route"] == have, "%s: branch %s, route %s" % [tag, r["branch"], r["route"]])
			_check(r["done"] and w.falls == 0 and w.respawns == 0 and w.bad == "", "%s: done %s, falls %d %s" % [tag, str(r["done"]), w.falls, w.bad])
			_check(w.hardest <= 6.0, "%s: hit a rail at %.1f m/s (the point of the gore is not to be met head on)" % [tag, w.hardest])
			_check(float(r["room"]) > 1.5, "%s: passed %.2f m from the point of the gore" % [tag, r["room"]])
			if to_alt:
				_check(w.jumps == 1 and w.landings == 1, "%s: %d jumps, %d landings over the gap of the branch it did not choose" % [tag, w.jumps, w.landings])
			print("  %s: stayed, %.1f m from the point of the gore, hardest rail hit %.1f m/s" % [tag, r["room"], w.hardest])


# ---------------------------------------------------------------------------
# knocked across the line between the two roads
# ---------------------------------------------------------------------------

func _test_knocked() -> void:
	# The kart comes up to the fork on its line; `depth` metres into the split zone (30 m
	# long) it is moved sideways, 3 m beyond the line between the roads. Its velocity is
	# what it was: along the branch it came for. With road left before the gore the
	# driver turns it along the road it is now on, or brings it back. 8 m before the gore
	# (0.2 s) nothing can: the kart is 1.5 m from the inside rail of its new road and
	# going for it at 20 m/s. It meets that rail, and must not fall or get stuck.
	for share: float in [0.0, 1.0]:
		for depth: float in [6.0, 14.0, 22.0]:
			var s0 := _f.split_s - 120.0
			var state := {"moved": 0.0}
			var knock := func(k: Kart, _ai: AIDriver) -> bool:
				if k.lap_s < _f.split_s + depth:
					return false
				# where the line between the roads is, across the lap the kart is on
				var other := _alt if k.fork == null else _main
				var po := other.project(k.pos, _f.to_alt(k.s) if k.fork == null else _f.to_main(k.s))
				var inner := float(_f.side if k.fork == null else -_f.side)
				var seam := (k.x - po.y) * 0.5 * inner          # half-way between the centre lines
				var move := seam + 3.0 - k.x * inner
				k.pos += k.track.right_at(k.s) * (inner * move)
				state["moved"] = move
				return true
			var r := _from(_main.to_world(s0, 0.0, 0.0), _main.fwd_at(s0), 36.0, s0, share, 0.8, knock)
			var w: Watch = r["watch"]
			var want := "alt" if share > 0.5 else "main"
			var tag := "knocked %.1f m across, %.0f m into the split, wanting the %s branch" % [state["moved"], depth, want]
			_check(float(state["moved"]) > 3.0, "%s: the kart was not moved" % tag)
			_check(r["done"] and w.falls == 0 and w.respawns == 0 and w.bad == "", "%s: done %s, falls %d %s" % [tag, str(r["done"]), w.falls, w.bad])
			_check(r["route"] == r["branch"] and r["branch"] != "", "%s: branch %s, route %s" % [tag, r["branch"], r["route"]])
			_check(w.hardest <= 6.0 or depth > 20.0, "%s: hit a rail at %.1f m/s" % [tag, w.hardest])
			print("  %s: took %s, %.1f m from the point of the gore, hardest rail hit %.1f m/s" % [tag, r["branch"], r["room"], w.hardest])


# ---------------------------------------------------------------------------
# respawns
# ---------------------------------------------------------------------------

func _test_respawns() -> void:
	# a kart that cannot clear the gap (22 m/s at best; it takes 28): every lap it falls
	# in, is put down beyond the gap on the alt lap, and drives on to the merge
	var laps := 2
	var k := Kart.new()
	k.visuals_enabled = false
	var slow := KartTuning.new()
	slow.top_speed = 22.0
	k.tuning = slow
	k.setup(_main, _main.length - 14.0, -2.0)
	var ai := AIDriver.new(k, _main, 0.8, 3)
	ai.alt_share = 1.0
	var w := Watch.new()
	w.watch(k)
	var after_respawn: Array = []        # the lap the kart and the route are on, the tick the penalty ends
	var was_respawning := false
	var ticks := 0
	while k.lap_times.size() < laps and ticks < 120 * 90 * laps:
		ai.update(DT)
		k.tick(DT)
		ticks += 1
		w.after(k, ai, _f)
		if was_respawning and not k.respawning:
			after_respawn.append(k.fork != null and ai.route == _alt)
		was_respawning = k.respawning
	_check(k.lap_times.size() >= laps and w.bad == "", "respawn in the gap: %d laps; %s" % [k.lap_times.size(), w.bad])
	_check(w.falls == laps and w.respawns == laps and w.jumps == laps, "respawn in the gap: %d falls, %d respawns, %d jumps in %d laps" % [w.falls, w.respawns, w.jumps, laps])
	_check(after_respawn == [true, true], "respawn in the gap: kart and route on the alt lap after the respawn: %s" % str(after_respawn))
	_check(w.to_alt == laps and w.to_main == laps and w.alt_passes == laps, "respawn in the gap: %d changes to the alt lap, %d back" % [w.to_alt, w.to_main])
	print("  too slow for the gap: %d falls and respawns in %d laps, on along the alt branch each time; laps %s" % [w.falls, laps, _fmt(k.lap_times)])
	k.free()
	# a kart reset by hand 60 m before the split, with the alt branch chosen: the driver
	# goes with the lap the kart is on (the main lap) from there
	var s0 := _f.split_s - 150.0
	var state := {"route_before": "", "route_after": ""}
	var reset := func(kart: Kart, driver: AIDriver) -> bool:
		if kart.lap_s < _f.split_s - 60.0:
			return false
		state["route_before"] = "alt" if driver.route == _alt else "main"
		kart.respawn()
		return true
	var r := _from(_main.to_world(s0, 0.0, 0.0), _main.fwd_at(s0), 34.0, s0, 1.0, 0.8, reset)
	var w2: Watch = r["watch"]
	_check(state["route_before"] == "alt" and r["branch"] == "main" and r["route"] == "main", "reset before the split: route %s before, then branch %s and route %s" % [
			state["route_before"], r["branch"], r["route"]])
	_check(r["done"] and w2.falls == 0 and w2.respawns == 1 and w2.bad == "", "reset before the split: done %s, falls %d, respawns %d %s" % [str(r["done"]), w2.falls, w2.respawns, w2.bad])
	print("  reset 60 m before the split with the alt branch chosen: took the %s branch" % r["branch"])


# ---------------------------------------------------------------------------
# batteries and rivals
# ---------------------------------------------------------------------------

# How near (in x) a kart driven by `ai` passes the point (s, x) of the lap `lap`, while
# it is on that lap; 1e9 if it never comes by.
func _pass_dx(share: float, lap: TrackPath, at_s: float, at_x: float, main_list: Array, alt_list: Array) -> float:
	var s0 := _f.split_s - 140.0
	var k := _kart(s0, 0.0, 34.0)
	var ai := AIDriver.new(k, _main, 0.8, 4)
	ai.alt_share = share
	ai.battery_reach = 6.0
	ai.set_pickups(main_list)
	ai.set_route_pickups(0, alt_list)
	var best := 1.0e9
	var prev := k.s
	for _i in 120 * 14:
		ai.update(DT)
		k.tick(DT)
		if k.track == lap and prev < at_s and k.s >= at_s:
			best = absf(k.x - at_x)
		prev = k.s
	k.free()
	return best


func _test_pickups() -> void:
	# one battery on the straight of each branch, 3 m off the centre line
	var s_main := _f.gore_main + 60.0
	var s_alt := _f.join_alt - 34.0
	var main_list: Array = [{"s": s_main, "x": 3.0, "available": true}]
	var alt_list: Array = [{"s": s_alt, "x": -3.0, "available": true}]
	var none: Array = []
	var got_main := _pass_dx(0.0, _main, s_main, 3.0, main_list, alt_list)
	var got_alt := _pass_dx(1.0, _alt, s_alt, -3.0, main_list, alt_list)
	var no_main := _pass_dx(0.0, _main, s_main, 3.0, none, alt_list)
	var no_alt := _pass_dx(1.0, _alt, s_alt, -3.0, main_list, none)
	_check(got_main < 1.0 and got_alt < 1.0, "pickups: passed %.2f m from the battery of the main branch and %.2f m from the one of the alt branch" % [got_main, got_alt])
	_check(no_main > 1.5 and no_alt > 1.5, "pickups: without a battery in its own route's list it still passed %.2f / %.2f m from those places" % [no_main, no_alt])
	print("  batteries: main route passed %.2f m from its battery (%.2f m without), alt route %.2f m (%.2f m without)" % [got_main, no_main, got_alt, no_alt])


# A slow kart on the alt branch, at the same place of the lap as the driver passes on
# the main branch: its s and x mean nothing on the main lap, and it is 20 m away.
func _test_rival_on_other_branch() -> void:
	var s_alt := _f.gore_alt + 40.0
	var slow := _kart(_f.split_s - 10.0, 0.0)
	var fr := _alt.frame_at(s_alt)
	slow.track = _alt
	slow.fork = _f
	slow.s = s_alt
	slow.x = 0.0
	slow.pos = fr.origin
	slow.lap_s = _f.to_main(s_alt)
	var traces: Array = []
	for with_rival: bool in [false, true]:
		var k := _kart(_f.split_s - 140.0, 0.0, 34.0)
		var ai := AIDriver.new(k, _main, 0.8, 4)
		ai.alt_share = 0.0
		if with_rival:
			ai.set_rivals([k, slow])
		var xs := PackedFloat32Array()
		for _i in 120 * 9:
			ai.update(DT)
			k.tick(DT)
			xs.append(k.x)
		traces.append(xs)
		k.free()
	slow.free()
	_check(traces[0] == traces[1], "rivals: a slow kart on the other branch changed the line of a kart on the main branch")


# ---------------------------------------------------------------------------
# two forks on one lap
# ---------------------------------------------------------------------------

# A stadium whose two straights each split in two mirror-image branches (as
# tests/test_kart_fork.gd builds it): at the first fork the alt branch is the one to the
# right, at the second the one to the left.
func _double(first_alt: bool, second_alt: bool) -> TrackPath:
	var b := TrackBuilder.new()
	b.straight(30.0)
	b.mark("start")
	b.straight(40.0)
	_mirror_branch(b, -1.0 if first_alt else 1.0)
	b.straight(40.0)
	b.turn(180.0, 45.0)
	b.straight(110.0)
	_mirror_branch(b, 1.0 if second_alt else -1.0)
	b.straight(40.0)
	b.turn(180.0, 45.0)
	b.straight(10.0)
	var pad := ceilf(b.cursor() / TrackBuilder.STEP) * TrackBuilder.STEP - b.cursor()
	if pad > 1.0e-6:
		b.straight(pad)
	return b.build(true)


func _mirror_branch(b: TrackBuilder, dir: float) -> void:
	b.turn(22.0 * dir, 60.0).straight(12.0).turn(-22.0 * dir, 60.0)
	b.straight(30.0)
	b.turn(-22.0 * dir, 60.0).straight(12.0).turn(22.0 * dir, 60.0)


func _test_two_forks() -> void:
	var main := _double(false, false)
	var fa := TrackFork.link(main, _double(true, false))
	var fb := TrackFork.link(main, _double(false, true))
	_check(fa != null and fb != null and main.forks.size() == 2, "two forks: both should link")
	if fa == null or fb == null:
		return
	var laps := 4
	var orders: Dictionary = {}
	for share: float in [0.0, 1.0, 0.5]:
		var k := Kart.new()
		k.visuals_enabled = false
		k.setup(main, main.length - 14.0, 0.0)
		var ai := AIDriver.new(k, main, 0.8, 31)
		ai.alt_share = share
		var seen: Array = []
		var falls := PackedInt32Array([0])
		var hardest := PackedFloat32Array([0.0])
		k.lap_switched.connect(func(fk: TrackFork, alt_now: bool) -> void: seen.append([fk.index, alt_now]))
		k.fell_off.connect(func() -> void: falls[0] += 1)
		k.wall_hit.connect(func(strength: float) -> void: hardest[0] = maxf(hardest[0], strength))
		var ticks := 0
		var wrong_route := 0
		while k.lap_times.size() < laps and ticks < 120 * 60 * laps:
			ai.update(DT)
			k.tick(DT)
			ticks += 1
			# on a branch, past its gore, the route is the lap the kart is on
			if k.fork != null and k.s > k.fork.gore_alt + 1.0 and k.s < k.fork.join_alt and ai.route != k.track:
				wrong_route += 1
		var order := ""
		for ev: Array in seen:
			if bool(ev[1]):
				order += str(ev[0])
		orders[share] = order
		var tag := "two forks, alt_share %.1f" % share
		_check(k.lap_times.size() >= laps and falls[0] == 0 and hardest[0] <= 6.0, "%s: %d laps, %d falls, hardest rail hit %.1f m/s" % [tag, k.lap_times.size(), falls[0], hardest[0]])
		_check(ai.analyses == 3, "%s: %d analyses, the track has 3 laps" % [tag, ai.analyses])
		_check(wrong_route == 0, "%s: %d ticks on a branch with another lap as the route" % [tag, wrong_route])
		_check(seen.size() == 2 * order.length(), "%s: changes of lap were %s" % [tag, str(seen)])
		# at the line the first fork is 34 m ahead and already chosen
		_check(ai.route == (fa.alt if share > 0.9 else main) or share == 0.5, "%s: at the line the route should be the lap chosen for the first fork" % tag)
		k.free()
	_check(orders[0.0] == "", "two forks, alt_share 0: alt branches taken: %s" % orders[0.0])
	_check(orders[1.0] == "01".repeat(laps), "two forks, alt_share 1: alt branches taken were %s, want %s" % [orders[1.0], "01".repeat(laps)])
	var mixed: String = orders[0.5]
	_check(mixed.length() >= 2 and mixed.length() <= 2 * laps - 2, "two forks, alt_share 0.5: alt branches taken were %s of %d" % [mixed, 2 * laps])
	print("  two forks on one lap, 4 laps: alt branches taken (fork index, in order) with alt_share 1: %s, with 0.5: %s, with 0: none" % [orders[1.0], mixed])


# ---------------------------------------------------------------------------
# a track without forks
# ---------------------------------------------------------------------------

func _test_plain_track() -> void:
	var plain := DemoTrack.build()
	var r := _laps(1.0, 0.7, 5, 2, plain)
	_check(r["finished"] and int(r["analyses"]) == 1 and r["route_main"], "plain track: finished %s, %d analyses, route is the track: %s" % [
			str(r["finished"]), r["analyses"], str(r["route_main"])])
	_check(_fmt(r["laps"]) == "[25.42, 23.50]", "plain track: laps %s with alt_share 1, test_kart_ai has [25.42, 23.50] for this seed" % _fmt(r["laps"]))
