extends SceneTree
## Karts on a road that forks (DESIGN.md section 12), on DemoFork: which lap a kart is
## on is decided by where it drives, a change of lap moves nothing but the bookkeeping,
## the point of the gore eases a kart to one side, progress and laps are counted in
## main-lap metres on either branch, and falls and respawns stay on the branch.
## Everything is driven by tick(1/120) on bare karts: no race, no frames, no Input.
##
##   godot --headless --path . --script res://tests/test_kart_fork.gd
##   ... -- seed=7 laps=40        # another clumsy driver, for longer

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _main: TrackPath
var _alt: TrackPath
var _f: TrackFork
var _args: Dictionary = {}


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# ---------------------------------------------------------------------------
# what every tick of every kart here must satisfy
# ---------------------------------------------------------------------------

## Counts a kart's signals and checks, tick by tick, what must hold on a forked track
## whatever the driver does. Call before() and after() around every Kart.tick().
class Probe extends RefCounted:
	var label: String = ""
	var main: TrackPath
	var fork: TrackFork                  ## the one fork of `main` (null: check against main.forks[0..] by the kart's own)
	var fails: Array[String] = []
	var ticks: int = 0
	# signals
	var to_alt: int = 0
	var to_main: int = 0
	var jumped: int = 0
	var landed: int = 0
	var fell: int = 0
	var respawned: int = 0
	var wall_hits: int = 0
	var laps: int = 0
	var drifts_lost: int = 0             ## drift_ended with nothing paid
	var switched: bool = false           ## a lap change in the tick just made
	var respawn_tick: bool = false
	var land_tick: bool = false
	# measures
	var max_step: float = 0.0            ## most the position moved beyond |vel| * dt in a tick
	var max_lap_jump: float = 0.0        ## most lap_s moved beyond |vel| * dt in a tick with a change
	var max_turn: float = 0.0            ## most the heading turned beyond what steering and the road explain
	var max_speed_step: float = 0.0      ## most |vel| changed in a tick with a change
	var eased_ticks: int = 0             ## ticks spent being eased clear of a rail that began at a gore
	var max_eased_step: float = -1.0     ## most such a tick moved the kart sideways beyond its own sideways speed or the ease
	var air_in_zone: int = 0
	var _pos: Vector3
	var _vel: Vector3
	var _heading: Vector3
	var _progress: float = 0.0
	var _lap_s: float = 0.0
	var _grounded: bool = true
	var _x: float = 0.0
	var _vlat: float = 0.0
	var _fork: TrackFork = null

	func _init(p_main: TrackPath, p_label: String) -> void:
		main = p_main
		label = p_label

	func watch(k: Kart) -> void:
		k.lap_switched.connect(func(_fk: TrackFork, alt_now: bool) -> void:
			switched = true
			if alt_now:
				to_alt += 1
			else:
				to_main += 1)
		k.jumped.connect(func() -> void: jumped += 1)
		k.landed.connect(func(_impact: float) -> void:
			landed += 1
			land_tick = true)
		k.fell_off.connect(func() -> void: fell += 1)
		k.respawned.connect(func() -> void:
			respawned += 1
			respawn_tick = true)
		k.wall_hit.connect(func(_st: float) -> void: wall_hits += 1)
		k.lap_completed.connect(func(_lap: int, _time: float) -> void: laps += 1)
		k.drift_ended.connect(func(stage: int) -> void:
			if stage == 0:
				drifts_lost += 1)

	func fail(k: Kart, msg: String) -> void:
		if fails.size() < 8:
			fails.append("[%s tick %d, %s lap s=%.2f x=%.2f h=%.2f v=%.1f] %s" % [label, ticks, "alt" if k.fork != null else "main", k.s, k.x, k.h, k.vel.length(), msg])

	func before(k: Kart) -> void:
		switched = false
		respawn_tick = false
		land_tick = false
		_pos = k.pos
		_vel = k.vel
		_heading = k.heading
		_progress = k.progress
		_lap_s = k.lap_s
		_grounded = k.grounded
		_x = k.x
		_vlat = k.vel.dot(k.track.right_at(k.s))
		_fork = k.fork

	func after(k: Kart) -> void:
		ticks += 1
		var t := k.tuning
		if not (k.pos.is_finite() and k.vel.is_finite() and k.heading.is_finite() and k.up_dir.is_finite() and is_finite(k.s)
				and is_finite(k.x) and is_finite(k.h) and is_finite(k.speed) and is_finite(k.progress) and is_finite(k.lap_s)):
			fail(k, "non-finite state")
			return
		# ---- the kart is on exactly one lap, and that lap is its fork's --------------------
		if k.lap_track != main:
			fail(k, "lap_track is not the main lap")
		if k.fork == null:
			if k.track != main:
				fail(k, "no fork, but track is not the main lap")
			if absf(k.lap_s - k.s) > 1.0e-6:
				fail(k, "on the main lap lap_s (%.3f) should be s" % k.lap_s)
		else:
			if not main.forks.has(k.fork) or k.track != k.fork.alt:
				fail(k, "fork is set, but track is not that fork's alt lap")
			elif not k.fork.alt_on_branch(k.s):
				fail(k, "on the alt lap outside its branch (%.2f .. %.2f)" % [k.fork.split_s, k.fork.merge_alt])
			elif absf(k.lap_s - k.fork.to_main(k.s)) > 1.0e-4:
				fail(k, "on the alt lap lap_s (%.3f) should be to_main(s) (%.3f)" % [k.lap_s, k.fork.to_main(k.s)])
		if k.s < 0.0 or k.s >= k.track.length + 1.0e-3:
			fail(k, "s out of range")
		# ---- progress is lap_s, laps and all ------------------------------------------------
		if absf(main.s_diff(fposmod(k.progress, main.length), k.lap_s)) > 1.0e-2:
			fail(k, "progress %.3f and lap_s %.3f are not the same place" % [k.progress, k.lap_s])
		var speed := maxf(_vel.length(), k.vel.length())
		if not respawn_tick:
			# nothing moves a kart but its own velocity (and a rail, by less than a centimetre
			# more; a touchdown lifts a kart that came in just under the road onto it)
			var step := 0.0 if land_tick else k.pos.distance_to(_pos) - speed * DT
			max_step = maxf(max_step, step)
			if step > 0.01:
				fail(k, "moved %.3f m in a tick at %.1f m/s (%.3f m more than its velocity)" % [k.pos.distance_to(_pos), speed, step])
			var dp := absf(k.progress - _progress)
			if dp > 3.0:
				fail(k, "progress jumped %.2f m in a tick" % dp)
			if switched:
				max_lap_jump = maxf(max_lap_jump, dp - speed * DT)
				max_speed_step = maxf(max_speed_step, absf(k.vel.length() - _vel.length()))
				if k.grounded != _grounded:
					fail(k, "a change of lap %s" % ("put the kart on the ground" if k.grounded else "took the kart off the ground"))
			elif dp > speed * DT * 2.6 + 0.05:
				fail(k, "progress moved %.3f m in a tick at %.1f m/s without a change of lap" % [dp, speed])
			# the heading turns by steering (in a drift, by the drift) and with the road, never by a change of lap
			var turn := _heading.angle_to(k.heading) - (maxf(t.steer_rate_low, t.drift_yaw) + speed * 0.05) * DT
			max_turn = maxf(max_turn, turn)
			# its sideways place on its own lap: its sideways speed, plus at most the easing at a gore
			if not switched and k.fork == _fork:
				var vlat := maxf(absf(_vlat), absf(k.vel.dot(k.track.right_at(k.s))))
				var side_step := absf(k.x - _x) - vlat * DT
				if side_step > t.rail_ease_speed * DT + 3.0e-3:
					fail(k, "moved %.3f m sideways on its lap in a tick, %.3f m more than its sideways speed (%.1f m/s)" % [absf(k.x - _x), side_step, vlat])
				if k._rail_ease and k._soft_start:
					max_eased_step = maxf(max_eased_step, absf(k.x - _x) - maxf(vlat, t.rail_ease_speed) * DT)
		# ---- on the road, inside the rails ---------------------------------------------------
		var hw := k.track.half_width_at(k.s)
		var sd := 1 if k.x > 0.0 else -1
		var easing: bool = k._rail_ease and k._soft_start
		if easing:
			eased_ticks += 1
		if k.grounded:
			if absf(k.h) > 1.0e-5:
				fail(k, "grounded with h = %.4f" % k.h)
			if not k.track.has_surface(k.s):
				fail(k, "grounded where there is no road")
			if absf(k.x) > hw + t.edge_margin + 1.0e-3 and not (k.track.is_soft(k.s, sd) or easing):
				fail(k, "grounded beyond the edge (|x| %.2f, half-width %.2f)" % [absf(k.x), hw])
			if k.track.is_soft(k.s, sd) and absf(k.x) > hw + 1.0:
				fail(k, "a metre beyond a soft edge and still on this lap (|x| %.2f)" % absf(k.x))
			var limit := hw + k.track.rail_out_at(k.s, sd) - t.radius
			if k.track.has_wall(k.s, sd) and absf(k.x) > limit + 0.02 and not k._rail_ease:
				fail(k, "through a rail (|x| %.3f, the rail holds at %.3f)" % [absf(k.x), limit])
		# ---- nothing takes a kart off the ground where the two roads overlap -------------------
		for fk: TrackFork in main.forks:
			var in_zone := fk.main_in_zone(k.s) if k.fork == null else (k.fork == fk and fk.alt_in_zone(k.s))
			if in_zone and not k.grounded:
				air_in_zone += 1
				fail(k, "off the ground in an overlap zone")

	func no_fails() -> bool:
		return fails.is_empty()


func _take(p: Probe) -> void:
	for msg in p.fails:
		_check(false, msg)


# ---------------------------------------------------------------------------
# karts and drivers
# ---------------------------------------------------------------------------

func _kart(track: TrackPath, s0: float, x0: float, v0: float = 0.0) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, x0)
	k.vel = k.heading * v0
	return k


# A kart at a world point, going `dir` at v0 (it starts on the main lap, as every kart does).
func _kart_at(point: Vector3, dir: Vector3, v0: float, s_hint: float, main: TrackPath = null) -> Kart:
	if main == null:
		main = _main
	var c := main.project(point, s_hint)
	var k := _kart(main, c.x, c.y)
	k.heading = (dir - k.up_dir * dir.dot(k.up_dir)).normalized()
	k.vel = k.heading * v0
	return k


# A kart on the alt lap at (s, x), going along it at v0. Every kart starts on the main
# lap and gets onto the alt lap by driving there; a test that wants to begin in the
# middle of the alt branch writes the state a kart has there.
func _kart_on_alt(s_alt: float, x_alt: float, v0: float = 0.0) -> Kart:
	var k := _kart(_main, _f.split_s - 10.0, 0.0)
	var fr := _alt.frame_at(s_alt)
	k.track = _alt
	k.fork = _f
	k.s = s_alt
	k.x = x_alt
	k.h = 0.0
	k.pos = fr.origin + fr.basis.x * x_alt
	k.up_dir = fr.basis.y
	k.heading = -fr.basis.z
	k.vel = k.heading * v0
	k.lap_s = _f.to_main(s_alt)
	k.progress = k.lap_s
	k._rail_side = 0
	return k


# The stick that takes a kart to lane x of `track`, where it is at (s, x_now): toward the
# lane, along the road, with the bend fed forward. Reversing flips the stick.
static func _lane_on(track: TrackPath, k: Kart, s: float, x_now: float, lane: float) -> float:
	var fr := track.frame_at(s)
	var nose := atan2(k.heading.dot(fr.basis.x), k.heading.dot(-fr.basis.z))
	var v := absf(k.speed)
	var look := clampf(v * 0.45, 8.0, 24.0)
	var want := atan2(lane - x_now, look)
	var bend := -track.curv_yaw_at(s + v * 0.2)
	var st := clampf((3.0 * (want - nose) + bend * v) / maxf(k.tuning.steer_rate_at(v), 0.1), -1.0, 1.0)
	return st if k.speed >= -0.5 else -st


# ...on the lap the kart is on.
static func _lane(k: Kart, lane: float) -> float:
	return _lane_on(k.track, k, k.s, k.x, lane)


# Full throttle (or `throttle`) along the lap. `pick` chooses the branch on the way into
# a fork: +1 keeps to the alt branch's side of the trunk (the right on DemoFork), -1 to
# the main branch's; from the gore on the kart holds the middle of whichever road it is on.
func _steer_lap(k: Kart, pick: float, throttle: float = 1.0) -> void:
	var lane := 0.0
	for fk: TrackFork in k.lap_track.forks:
		if k.fork == null and k.s > fk.split_s - 90.0 and k.s < fk.gore_main:
			lane = 4.0 * pick * fk.side
		elif k.fork == fk and k.s < fk.gore_alt:
			lane = 3.0 * pick * fk.side
	k.in_throttle = throttle
	k.in_brake = 0.0
	k.in_drift = false
	k.in_steer = _lane(k, lane) if k.grounded else 0.0


# Where the kart is against the line between the two roads: metres to the alt side of
# it (negative: on the main road's side). Both laps are asked; the kart's own
# bookkeeping is not.
func _past_seam(k: Kart) -> float:
	var s_main := k.lap_s
	var pm := _main.project(k.pos, s_main)
	var pa := _alt.project(k.pos, _f.to_alt(pm.x))
	return (pm.y + pa.y) * 0.5 * _f.side


# The point of the V after the split: where the two roads' inner edges cross.
func _tip(main: TrackPath, f: TrackFork) -> Dictionary:
	var hw := main.half_width_at(f.gore_main)
	var lo := f.gore_main - 2.0
	var hi := f.gore_main + 0.01
	for _it in 40:
		var mid := (lo + hi) * 0.5
		var pa := f.alt.project(main.to_world(mid, hw * f.side, 0.0), f.gore_alt)
		if pa.y * f.side > -f.alt.half_width_at(pa.x):
			lo = mid
		else:
			hi = mid
	var point := main.to_world(lo, hw * f.side, 0.0)
	var s_alt := f.alt.project(point, f.gore_alt).x
	var dir := (main.fwd_at(lo) + f.alt.fwd_at(s_alt)).normalized()
	return {"point": point, "dir": dir, "right": dir.cross(main.up_at(lo)), "s_main": lo, "s_alt": s_alt}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	_main = DemoFork.build()
	_f = DemoFork.fork()
	_alt = _f.alt
	_test_plain_track()
	_test_branches()
	_test_full_lap()
	_test_weave()
	_test_along_the_rail()
	_test_gore_head_on()
	_test_gore_between_samples()
	_test_gore_alongside()
	_test_gore_drift()
	_test_gap()
	_test_respawn()
	_test_reverse()
	_test_three_laps()
	_test_lap_number_on_alt()
	_test_two_forks()
	_test_clumsy()
	if _fails.is_empty():
		print("TEST kart_fork: PASS")
		quit(0)
	else:
		for msg in _fails:
			print("  - ", msg)
		print("TEST kart_fork: FAIL %d problem(s)" % _fails.size())
		quit(1)


# ---------------------------------------------------------------------------
# a track without forks: nothing of this runs
# ---------------------------------------------------------------------------

func _test_plain_track() -> void:
	var track := DemoTrack.build()
	var k := _kart(track, 5.0, 2.0)
	var switches := PackedInt32Array([0])
	k.lap_switched.connect(func(_fk: TrackFork, _alt_now: bool) -> void: switches[0] += 1)
	_check(k.lap_track == track and k.track == track and k.fork == null and k.lap_s == k.s, "plain track: setup should leave the kart on its one lap")
	var ok := true
	for _i in 600:
		k.in_throttle = 1.0
		k.in_steer = _lane(k, 0.0)
		k.tick(DT)
		if k.track != track or k.lap_track != track or k.fork != null or k.lap_s != k.s:
			ok = false
	_check(ok and switches[0] == 0, "plain track: track, lap_track and lap_s == s should never change (changes signalled: %d)" % switches[0])
	_check(k.progress > 100.0, "plain track: the kart should have driven (%.1f m)" % k.progress)
	k.free()


# ---------------------------------------------------------------------------
# (a) (b): left half stays on the main lap, right half takes the alt branch; a change
# of lap is not felt
# ---------------------------------------------------------------------------

func _test_branches() -> void:
	for pick: float in [-1.0, 1.0]:
		var name := "right half" if pick > 0.0 else "left half"
		var k := _kart(_main, _f.split_s - 80.0, 4.0 * pick, 40.0)
		var p := Probe.new(_main, name)
		p.watch(k)
		var seen_alt := false
		var alt_before_gore := true
		var guard := 0
		while not (k.fork == null and k.s > _f.merge_main + 40.0) and guard < 120 * 12:
			_steer_lap(k, pick)
			p.before(k)
			k.tick(DT)
			p.after(k)
			guard += 1
			seen_alt = seen_alt or k.fork != null
			# past the gore a kart is on the lap of the road it is on, whatever happened before
			if k.fork == null and k.s > _f.gore_main + 5.0 and k.s < _f.join_main - 5.0 and pick > 0.0:
				alt_before_gore = false
		_take(p)
		_check(k.fork == null and k.track == _main and k.s > _f.merge_main + 40.0, "%s: should be on the main lap 40 m after the merge (s=%.1f, %s lap)" % [name, k.s, "alt" if k.fork != null else "main"])
		if pick < 0.0:
			_check(p.to_alt == 0 and p.to_main == 0 and not seen_alt, "%s: should stay on the main lap all the way (%d changes)" % [name, p.to_alt + p.to_main])
			_check(p.jumped == 0 and p.landed == 0, "%s: nothing to jump on the main branch (%d / %d)" % [name, p.jumped, p.landed])
		else:
			_check(p.to_alt == 1 and p.to_main == 1, "%s: should change to the alt lap once and back once (%d / %d)" % [name, p.to_alt, p.to_main])
			_check(alt_before_gore, "%s: should be on the alt lap all along the alt branch" % name)
			_check(p.jumped == 1 and p.landed == 1, "%s: the gap is jumped and landed once (%d / %d)" % [name, p.jumped, p.landed])
		_check(p.fell == 0 and p.respawned == 0 and p.wall_hits == 0, "%s: no fall, respawn or rail hit (%d / %d / %d)" % [name, p.fell, p.respawned, p.wall_hits])
		_check(p.air_in_zone == 0, "%s: off the ground in an overlap zone" % name)
		_check(p.max_step < 2.0e-3, "%s: the position moved %.4f m beyond the kart's velocity in a tick" % [name, p.max_step])
		_check(p.max_turn <= 0.0, "%s: the heading turned %.5f rad more in a tick than steering and the road allow" % [name, p.max_turn])
		_check(p.max_speed_step < 0.35, "%s: the speed changed by %.3f m/s in the tick of a change of lap" % [name, p.max_speed_step])
		_check(p.max_lap_jump < 3.0, "%s: lap_s jumped %.2f m at a change of lap" % [name, p.max_lap_jump])
		print("  %s of the trunk at 40 m/s: %d to the alt lap, %d back; jumps %d; largest step beyond the velocity %.4f m, lap_s moved at most %.3f m more than the kart at a change" % [
				name, p.to_alt, p.to_main, p.jumped, p.max_step, p.max_lap_jump])
		k.free()


# ---------------------------------------------------------------------------
# (c): a lap by either branch is one lap of the main lap's length
# ---------------------------------------------------------------------------

func _test_full_lap() -> void:
	var length := _main.length
	for pick: float in [-1.0, 1.0]:
		var name := "a lap by the %s branch" % ("alt" if pick > 0.0 else "main")
		var k := _kart(_main, 5.0, 0.0)
		var p := Probe.new(_main, name)
		p.watch(k)
		_check(k.lap == 1 and absf(k.progress - 5.0) < 1.0e-3, "%s: starts on lap 1 at progress 5" % name)
		var on_alt := 0.0
		var guard := 0
		while k.progress < length + 5.0 and guard < 120 * 60:
			_steer_lap(k, pick, 0.9)
			p.before(k)
			k.tick(DT)
			p.after(k)
			guard += 1
			if k.fork != null:
				on_alt += k.vel.length() * DT
		_take(p)
		_check(k.progress >= length + 5.0, "%s: never came round (progress %.1f of %.1f)" % [name, k.progress, length + 5.0])
		_check(k.fork == null and absf(k.s - 5.0) < 0.5 and absf(k.progress - 5.0 - length) < 0.5,
				"%s: back at s=5 the progress should be one main lap more (s=%.2f, progress %.2f, lap %.2f)" % [name, k.s, k.progress, length])
		_check(k.lap == 2 and k.lap_times.size() == 1 and p.laps == 1, "%s: one lap counted (lap %d, %d times, %d signals)" % [name, k.lap, k.lap_times.size(), p.laps])
		_check(p.max_lap_jump < 3.0, "%s: lap_s jumped %.2f m at a change of lap" % [name, p.max_lap_jump])
		_check(p.fell == 0 and p.respawned == 0, "%s: no falls" % name)
		if pick > 0.0:
			_check(p.to_alt == 1 and p.to_main == 1, "%s: one change each way (%d / %d)" % [name, p.to_alt, p.to_main])
			_check(absf(on_alt - (_f.merge_alt - _f.split_s)) < 6.0, "%s: drove %.1f m on the alt lap, the alt branch is %.1f m" % [name, on_alt, _f.merge_alt - _f.split_s])
		else:
			_check(p.to_alt == 0 and on_alt == 0.0, "%s: never on the alt lap" % name)
		print("  %s: %.2f s, progress %.2f = 5 + %.2f + %.2f; %.1f m of it on the alt lap" % [name, k.lap_times[0] if k.lap_times.size() > 0 else 0.0, k.progress, length, k.progress - 5.0 - length, on_alt])
		k.free()


# ---------------------------------------------------------------------------
# (d): weaving across the line between the two roads
# ---------------------------------------------------------------------------

func _test_weave() -> void:
	# [name, where the kart starts (s, x), on the alt lap?]. The kart swings 0.4 m to either
	# side of the line between the two roads, as that line is measured on both laps
	var cases: Array = [
		["weave through the split", _f.split_s - 12.0, 0.0, false],
		["weave through the join from the main branch", _f.join_main - 12.0, 0.0, false],
		["weave through the join from the alt branch", _f.join_alt - 12.0, 0.0, true],
	]
	for c: Array in cases:
		for speed: float in [5.0, 8.0]:
			var name := "%s at %.0f m/s" % [c[0], speed]
			var k: Kart = _kart_on_alt(c[1], c[2], speed) if c[3] else _kart(_main, c[1], c[2], speed)
			var p := Probe.new(_main, name)
			p.watch(k)
			var aim := 1.0                       # +1: steering for the alt side of the line, -1: for the main side
			var crossings := 0
			var wrong := 0
			var was_past := _past_seam(k)
			var guard := 0
			var in_split: bool = String(c[0]).ends_with("split")
			while guard < 120 * 12:
				var past := _past_seam(k)
				var zone := (k.lap_s > _f.split_s + 3.0 and k.lap_s < _f.gore_main - 1.5) if in_split else (k.lap_s > _f.join_main + 1.5 and k.lap_s < _f.merge_main - 3.0)
				if past * aim > 0.4:
					aim = -aim
				if zone and signf(past) != signf(was_past):
					crossings += 1
				was_past = past
				# across the line at about 25 degrees, along the trunk's axis otherwise
				var axis := _main.fwd_at(_f.split_s) if in_split else _main.fwd_at(_f.merge_main)
				var right := axis.cross(k.up_dir)
				var nose := atan2(k.heading.dot(right), k.heading.dot(axis))
				k.in_throttle = speed / k.tuning.top_speed
				k.in_brake = 0.0
				k.in_steer = clampf(4.0 * (deg_to_rad(25.0) * aim * _f.side - nose), -1.0, 1.0)
				p.before(k)
				k.tick(DT)
				p.after(k)
				guard += 1
				# clear of the line by more than the margin: the kart is on that road's lap
				past = _past_seam(k)
				if zone and absf(past) > 0.15 and (k.fork != null) != (past > 0.0):
					wrong += 1
				if in_split and k.lap_s > _f.gore_main + 12.0:
					break
				if not in_split and k.fork == null and k.s > _f.merge_main + 10.0:
					break
			_take(p)
			_check(crossings >= 2, "%s: only crossed the line %d times" % [name, crossings])
			_check(p.to_alt + p.to_main >= crossings and p.to_alt + p.to_main <= crossings + 2, "%s: crossed the line %d times but changed lap %d times" % [name, crossings, p.to_alt + p.to_main])
			_check(wrong == 0, "%s: %d ticks on the lap of the other road" % [name, wrong])
			_check(p.air_in_zone == 0 and p.jumped == 0 and p.landed == 0 and p.fell == 0 and p.respawned == 0, "%s: the kart left the ground" % name)
			_check(p.max_lap_jump < 3.0 and p.max_step < 0.01, "%s: a change of lap moved lap_s by %.2f m, the kart by %.4f m" % [name, p.max_lap_jump, p.max_step])
			if in_split:
				# past the gore: on the lap whose road it is on
				var on_main := absf(_main.project(k.pos, k.lap_s).y) <= _main.half_width_at(k.lap_s)
				var on_alt := absf(_alt.project(k.pos, _f.to_alt(k.lap_s)).y) <= _alt.half_width_at(_f.to_alt(k.lap_s))
				_check(on_main != on_alt and (k.fork != null) == on_alt and k.grounded, "%s: past the gore the kart is on the %s lap, the road under it is the %s branch" % [
						name, "alt" if k.fork != null else "main", "alt" if on_alt else ("main" if on_main else "neither")])
			else:
				_check(k.fork == null and k.grounded, "%s: after the merge the kart should be on the main lap" % name)
			print("  %s: crossed the line %d times, %d changes of lap, ends on the %s lap" % [name, crossings, p.to_alt + p.to_main, "alt" if k.fork != null else "main"])
			k.free()


# ---------------------------------------------------------------------------
# along the trunk's rail into the fork
# ---------------------------------------------------------------------------

# Running along a rail of the trunk with the nose turned into it, into the fork: the
# rail goes on along one branch only. On the alt branch's side the main lap's edge
# turns soft at the split, and for the first metres the two centre lines are
# millimetres apart: the kart must be on the alt lap, held by its rail, at once.
func _test_along_the_rail() -> void:
	for outer: float in [1.0, -1.0]:
		for speed: float in [4.0, 12.0, 40.0]:
			for nose_deg: float in [15.0, 45.0]:
				var name := "along the trunk's %s rail into the fork at %.0f m/s, nose %.0f deg into it" % ["right" if outer > 0.0 else "left", speed, nose_deg]
				var k := _kart(_main, _f.split_s - 14.0, 0.0)
				var limit := _main.half_width_at(k.s) - k.tuning.radius
				k.free()
				k = _kart(_main, _f.split_s - 14.0, limit * outer)
				k.heading = k.heading.rotated(k.up_dir, -deg_to_rad(nose_deg) * outer)
				k.vel = k.heading * speed
				var p := Probe.new(_main, name)
				p.watch(k)
				var worst := 0.0
				var guard := 0
				while k.lap_s < _f.gore_main + 8.0 and guard < 120 * 30:
					# holding the stick into the rail
					k.in_throttle = speed / k.tuning.top_speed
					k.in_steer = outer if k.heading.dot(k.track.fwd_at(k.s)) > 0.75 else 0.0
					p.before(k)
					k.tick(DT)
					p.after(k)
					guard += 1
					# the rail that is really there: the outer rail of the branch on that side
					var lap := _alt if outer * _f.side > 0.0 else _main
					var c := lap.project(k.pos, _f.to_alt(k.lap_s) if lap == _alt else k.lap_s)
					worst = maxf(worst, c.y * outer - (lap.half_width_at(c.x) - k.tuning.radius))
				_take(p)
				_check(k.lap_s >= _f.gore_main + 8.0, "%s: did not get past the gore" % name)
				_check((k.fork != null) == (outer * _f.side > 0.0), "%s: should be on the %s lap past the gore" % [name, "alt" if outer * _f.side > 0.0 else "main"])
				_check(worst < 0.03, "%s: was %.3f m through the rail that goes on along that branch" % [name, worst])
				_check(p.fell == 0 and p.respawned == 0 and p.air_in_zone == 0 and k.grounded, "%s: the kart left the road" % name)
				_check(p.to_alt == (1 if outer * _f.side > 0.0 else 0) and p.to_main == 0, "%s: changes of lap %d / %d" % [name, p.to_alt, p.to_main])
				k.free()
	print("  along either rail of the trunk into the fork, nose into the rail: held by the rail of the branch on that side all the way")


# ---------------------------------------------------------------------------
# (e): the gore
# ---------------------------------------------------------------------------

# Aimed dead at the point of the V, and up to a metre to either side of it.
func _test_gore_head_on() -> void:
	var tip := _tip(_main, _f)
	var point: Vector3 = tip["point"]
	var dir: Vector3 = tip["dir"]
	var right: Vector3 = tip["right"]
	var radius := 0.0
	var summary := ""
	for speed: float in [20.0, 40.0]:
		var took := ""
		for step in range(-4, 5):
			var off := step * 0.25
			var name := "aimed %+.2f m off the point of the gore at %.0f m/s" % [off, speed]
			var k := _kart_at(point - dir * 45.0 + right * off, dir, speed, _f.split_s - 15.0)
			radius = k.tuning.radius
			var p := Probe.new(_main, name)
			p.watch(k)
			var guard := 0
			var deepest := 0.0               # furthest past its own lap's edge
			while k.lap_s < _f.gore_main + 30.0 and guard < 120 * 6:
				k.in_throttle = speed / k.tuning.top_speed
				k.in_steer = 0.0
				p.before(k)
				k.tick(DT)
				p.after(k)
				guard += 1
				deepest = maxf(deepest, absf(k.x) - k.track.half_width_at(k.s))
			_take(p)
			_check(k.lap_s >= _f.gore_main + 30.0, "%s: did not get past the gore (lap_s %.1f)" % [name, k.lap_s])
			_check(p.fell == 0 and p.respawned == 0 and p.jumped == 0 and p.landed == 0 and k.grounded and not k.respawning, "%s: the kart left the road (fell %d, respawned %d)" % [name, p.fell, p.respawned])
			var sd := 1 if k.x > 0.0 else -1
			var limit := k.track.half_width_at(k.s) + k.track.rail_out_at(k.s, sd) - radius
			_check(absf(k.x) <= limit + 0.02 and not k._rail_ease, "%s: should end inside the rails of its branch (|x| %.2f, rail at %.2f)" % [name, absf(k.x), limit])
			_check(k.fork != null if off > 0.3 else (k.fork == null if off < -0.3 else true), "%s: ended on the %s lap" % [name, "alt" if k.fork != null else "main"])
			_check(deepest < 0.9, "%s: was %.2f m past the edge of its own road" % [name, deepest])
			took += "%s" % ("A" if k.fork != null else "M")
			k.free()
		summary += "  %.0f m/s: %s" % [speed, took]
	print("  aimed at the gore from -1.0 to +1.0 m (M = took the main branch, A = the alt branch):%s" % summary)


# Rails begin on sample boundaries, so the first post of each inner rail is up to a
# metre past the point of the V, and for that metre the two roads are already apart
# with both edges still soft. On a fork laid so that the point falls just after a
# sample, a kart driven straight at it is past the edge of its own road by more than
# an open edge allows when the rail begins: it must neither fall into the crack nor
# count as being on the far side of the rail.
func _test_gore_between_samples() -> void:
	# the same fork, moved along the lap in steps of 20 cm: take the one whose point is
	# furthest before its first rail post
	var main: TrackPath = null
	var fk: TrackFork = null
	var tip: Dictionary = {}
	var crack := -1.0
	for step in 5:
		var m := _double(false, false, step * 0.2)
		var f := TrackFork.link(m, _double(true, false, step * 0.2))
		if f == null:
			_check(false, "gore between samples: the laps did not link")
			return
		var t := _tip(m, f)
		if f.gore_main - float(t["s_main"]) > crack:
			crack = f.gore_main - float(t["s_main"])
			main = m
			fk = f
			tip = t
	_check(crack > 0.7, "gore between samples: the point of the V is only %.2f m before the first rail post" % crack)
	var point: Vector3 = tip["point"]
	var dir: Vector3 = tip["dir"]
	var right: Vector3 = tip["right"]
	var margin := KartTuning.new().edge_margin
	var deepest := 0.0
	var runs := 0
	for speed: float in [20.0, 40.0, 76.0]:
		for step in range(-5, 6):
			var off := step * 0.02
			var name := "aimed %+.2f m off a gore whose point is %.2f m before its rail, at %.0f m/s" % [off, crack, speed]
			var k := _kart_at(point - dir * 40.0 + right * off, dir, speed, fk.split_s - 8.0, main)
			k.top_speed = maxf(speed, k.tuning.top_speed)
			var p := Probe.new(main, name)
			p.watch(k)
			var guard := 0
			while k.lap_s < fk.gore_main + 30.0 and guard < 120 * 5:
				k.in_throttle = speed / k.top_speed
				k.in_steer = 0.0
				p.before(k)
				k.tick(DT)
				p.after(k)
				guard += 1
				if k.grounded:
					deepest = maxf(deepest, absf(k.x) - k.track.half_width_at(k.s))
			_take(p)
			runs += 1
			_check(p.fell == 0 and p.respawned == 0 and p.jumped == 0 and p.landed == 0 and p.air_in_zone == 0 and k.grounded, "%s: the kart left the road" % name)
			var sd := 1 if k.x > 0.0 else -1
			_check(absf(k.x) <= k.track.half_width_at(k.s) + k.track.rail_out_at(k.s, sd) - k.tuning.radius + 0.02 and not k._rail_ease, "%s: should end inside the rails of its branch (|x| %.2f)" % [name, absf(k.x)])
			_check(p.max_step < 0.01, "%s: moved %.4f m more than its velocity in a tick" % [name, p.max_step])
			k.free()
	_check(deepest > margin + 0.02, "gore between samples: no kart was further past its road's edge than an open edge allows (%.2f m, an open edge allows %.2f): the case was not driven" % [deepest, margin])
	print("  a gore whose point is %.2f m before its first rail post: %d karts straight at it, up to %.2f m past their own road's edge where the rail begins, none fell" % [crack, runs, deepest])


# Going along its own road with its centre less than a kart's radius from the line
# between the two: hands off, straight, parallel to the road's inner edge. When the
# rail begins there, without a flare, what overlaps it is eased clear: no snap, no rail
# hit. (Six metres earlier that place is still the other road's: the kart changes lap
# on the way in.)
func _test_gore_alongside() -> void:
	var eased_cases := 0
	var cases := 0
	var worst := -1.0
	for on_alt: bool in [false, true]:
		var lap := _alt if on_alt else _main
		var inner := -_f.side if on_alt else _f.side
		var gore := _f.gore_alt if on_alt else _f.gore_main
		for speed: float in [20.0, 40.0]:
			for clear: float in [0.2, 0.45, 0.7, 0.95]:
				var name := "%.2f m inside the %s road's inner edge into the gore at %.0f m/s" % [clear, "alt" if on_alt else "main", speed]
				var s0 := gore - 6.0
				var k := _kart_at(lap.to_world(s0, (lap.half_width_at(s0) - clear) * inner, 0.0), lap.fwd_at(s0), speed, s0)
				var p := Probe.new(_main, name)
				p.watch(k)
				var was_other := false
				for _i in int(18.0 / speed * 120.0):
					k.in_throttle = speed / k.tuning.top_speed
					k.in_steer = 0.0
					p.before(k)
					k.tick(DT)
					p.after(k)
					if (k.fork != null) != on_alt:
						was_other = true
				_take(p)
				cases += 1
				if p.eased_ticks > 0:
					eased_cases += 1
				worst = maxf(worst, p.max_eased_step)
				# (every kart starts on the main lap: the one on the main road is first sorted
				# onto the alt lap, whose road it is on six metres before the gore)
				_check(was_other and p.to_alt == 1 and p.to_main == (0 if on_alt else 1), "%s: should change onto its road's lap on the way in (%d to alt, %d to main)" % [name, p.to_alt, p.to_main])
				_check((k.fork != null) == on_alt and k.grounded, "%s: should end on that road's lap, on the ground" % name)
				_check(p.wall_hits == 0, "%s: %d rail hits from the mere start of the rail" % [name, p.wall_hits])
				_check(p.fell == 0 and p.respawned == 0 and p.air_in_zone == 0 and p.jumped == 0 and p.landed == 0, "%s: the kart left the road" % name)
				_check(p.max_step < 0.01, "%s: moved %.4f m more than its velocity in a tick" % [name, p.max_step])
				_check(p.max_eased_step <= 3.0e-3, "%s: while the rail eased it clear a tick moved it %.3f m further sideways than its own speed or the ease (%.3f m) explain" % [name, p.max_eased_step, k.tuning.rail_ease_speed * DT])
				_check(absf(k.vel.length() - speed) < 0.5, "%s: the start of the rail changed the speed to %.2f m/s" % [name, k.vel.length()])
				var sd := 1 if k.x > 0.0 else -1
				_check(absf(k.x) <= k.track.half_width_at(k.s) + k.track.rail_out_at(k.s, sd) - k.tuning.radius + 0.02 and not k._rail_ease, "%s: should end clear of the rail (|x| %.2f)" % [name, absf(k.x)])
				k.free()
	_check(eased_cases == cases, "gore, alongside: only %d of %d karts overlapped the rail's line when it began" % [eased_cases, cases])
	print("  alongside the inner edge into the gore: %d of %d karts overlapped the rail's line where it began and were eased clear; no tick moved one sideways by more than its own speed or the ease (%.4f m over)" % [eased_cases, cases, worst])


# The same in a drift that is carrying the kart away from the rail: the start of the
# rail is not a touch, the drift goes on.
func _test_gore_drift() -> void:
	var s0 := _f.gore_main - 6.0
	var k := _kart_at(_main.to_world(s0, (_main.half_width_at(s0) - 0.5) * _f.side, 0.0), _main.fwd_at(s0), 40.0, s0)
	var p := Probe.new(_main, "gore, drifting away")
	p.watch(k)
	var drifting := false
	for _i in 60:
		if not drifting and k.fork == null and p.to_main == 1 and k.s < _f.gore_main:
			# put the kart into a drift away from the inner edge (the state a hop that has
			# just landed leaves: nose turned in, direction of travel as it was)
			var going := k.vel.normalized()
			k.drift_phase = Kart.PHASE_DRIFT
			k.drift_dir = -_f.side
			k.slide_angle = -0.3 * _f.side
			k.heading = going.rotated(k.up_dir, -k.slide_angle)
			drifting = true
		k.in_throttle = 1.0
		k.in_drift = drifting
		k.in_steer = float(k.drift_dir) if drifting else 0.0
		p.before(k)
		k.tick(DT)
		p.after(k)
	_take(p)
	_check(drifting, "gore, drifting away: the kart was never on the main lap just before the gore")
	_check(p.eased_ticks > 0, "gore, drifting away: the kart did not overlap the rail's line when the rail began")
	_check(k.drift_dir != 0 and p.drifts_lost == 0 and k.drift_level > 0.3, "gore, drifting away: the start of the rail ended the drift")
	_check(p.wall_hits == 0 and p.fell == 0 and k.grounded and not k._rail_ease, "gore, drifting away: rail hits %d, falls %d" % [p.wall_hits, p.fell])
	print("  drifting away from the inner rail as it begins at the gore: eased for %d ticks, the drift goes on (level %.2f)" % [p.eased_ticks, k.drift_level])
	k.free()


# ---------------------------------------------------------------------------
# (f): the gap on the alt branch
# ---------------------------------------------------------------------------

func _test_gap() -> void:
	var g0: float = _alt.gaps()[0]["s0"]
	var g1: float = _alt.gaps()[0]["s1"]
	# at full speed: jumped and landed, on the alt lap
	var k := _kart(_main, _f.split_s - 60.0, 4.0, 40.0)
	var p := Probe.new(_main, "the gap at full speed")
	p.watch(k)
	var events: Array[String] = []
	k.jumped.connect(func() -> void: events.append("jumped on the %s lap at s=%.1f" % ["alt" if k.fork != null else "main", k.s]))
	k.landed.connect(func(_i: float) -> void: events.append("landed on the %s lap at s=%.1f" % ["alt" if k.fork != null else "main", k.s]))
	var guard := 0
	while not (k.fork == null and k.s > _f.merge_main + 20.0) and guard < 120 * 10:
		_steer_lap(k, 1.0)
		p.before(k)
		k.tick(DT)
		p.after(k)
		guard += 1
	_take(p)
	_check(events.size() == 2 and events[0].begins_with("jumped on the alt") and events[1].begins_with("landed on the alt"), "the gap at full speed: %s" % str(events))
	_check(p.fell == 0 and p.respawned == 0 and k.fork == null, "the gap at full speed: no fall, and back on the main lap after the merge")
	print("  the gap at full speed: %s" % ", ".join(events))
	k.free()

	# at 15 m/s: falls, comes back on the alt lap past the gap, rejoins the main lap at the merge
	k = _kart(_main, _f.split_s - 30.0, 4.0, 15.0)
	p = Probe.new(_main, "the gap at 15 m/s")
	p.watch(k)
	var respawn_note := ""
	var progress_before := 0.0
	guard = 0
	while not (k.fork == null and k.s > _f.merge_main + 20.0) and guard < 120 * 40:
		_steer_lap(k, 1.0, 15.0 / k.tuning.top_speed if p.respawned == 0 else 1.0)
		var was := k.progress
		p.before(k)
		k.tick(DT)
		p.after(k)
		guard += 1
		if p.respawn_tick and respawn_note == "":
			progress_before = k.progress - was
			respawn_note = "respawned on the %s lap at s=%.1f" % ["alt" if k.fork != null else "main", k.s]
			_check(k.fork == _f and k.track == _alt, "the gap at 15 m/s: the respawn should be on the alt lap")
			_check(k.s > g1 + 4.0 and k.s < g1 + 9.0 and absf(k.x) < 1.0e-3 and k.grounded, "the gap at 15 m/s: the respawn should be about 6 m past the far edge %.1f (s=%.1f, x=%.2f)" % [g1, k.s, k.x])
			_check(k.progress > was and k.progress - was < 30.0, "the gap at 15 m/s: the respawn moved progress by %.1f m" % (k.progress - was))
	_take(p)
	_check(p.jumped == 1 and p.fell == 1 and p.respawned == 1 and p.landed == 0, "the gap at 15 m/s: jumped %d, fell %d, respawned %d, landed %d" % [p.jumped, p.fell, p.respawned, p.landed])
	_check(p.to_alt == 1 and p.to_main == 1 and k.fork == null and k.s > _f.merge_main, "the gap at 15 m/s: should rejoin the main lap at the merge (%d / %d changes)" % [p.to_alt, p.to_main])
	print("  the gap (%.1f .. %.1f) at 15 m/s: fell, %s (progress %+.1f m), back on the main lap after the merge" % [g0, g1, respawn_note, progress_before])
	k.free()


# ---------------------------------------------------------------------------
# (g): the respawn button, and where a respawn puts a kart
# ---------------------------------------------------------------------------

func _test_respawn() -> void:
	# on the alt branch, in its middle, in both zones: the button keeps the kart on it
	for s_alt: float in [_f.split_s + 6.0, _f.gore_alt - 3.0, _f.gore_alt + 20.0, _f.join_alt + 5.0, _f.merge_alt - 4.0]:
		var k := _kart_on_alt(s_alt, 2.5 * _f.side)
		var p := Probe.new(_main, "respawn button at alt s=%.1f" % s_alt)
		p.watch(k)
		p.before(k)
		k.tick(DT)
		p.after(k)
		_check(k.fork == _f, "respawn button at alt s=%.1f: a kart 2.5 m to the alt side should be on the alt lap after a tick" % s_alt)
		var before := k.progress
		k.respawn()
		_check(k.fork == _f and k.track == _alt and absf(k.s - s_alt) < 0.01 and absf(k.x) < 1.0e-6 and k.respawning,
				"respawn button at alt s=%.1f: should put the kart on the middle of the alt road where it is (%s lap, s=%.2f, x=%.2f)" % [s_alt, "alt" if k.fork != null else "main", k.s, k.x])
		_check(absf(k.progress - before) < 0.5 and absf(k.lap_s - _f.to_main(k.s)) < 1.0e-4, "respawn button at alt s=%.1f: progress moved %.2f m" % [s_alt, k.progress - before])
		_check(p.to_alt + p.to_main == 0, "respawn button at alt s=%.1f: a respawn's placement is not a signalled change of lap" % s_alt)
		# and it stays there while the penalty runs
		for _i in 150:
			p.before(k)
			k.tick(DT)
			p.after(k)
		_check(k.fork == _f and absf(k.s - s_alt) < 0.01, "respawn button at alt s=%.1f: the kart should stand on the alt lap through the penalty" % s_alt)
		_take(p)
		k.free()
	# on the main lap it stays on the main lap, in a zone too
	for s_main: float in [_f.split_s + 6.0, _f.gore_main + 20.0, _f.merge_main - 4.0]:
		var k := _kart(_main, s_main, -2.5 * _f.side)
		k.tick(DT)
		k.respawn()
		_check(k.fork == null and k.track == _main and absf(k.s - s_main) < 0.01 and absf(k.x) < 1.0e-6, "respawn button at main s=%.1f: should keep the kart on the main lap" % s_main)
		k.free()
	# a respawn that lands before the split, or past the merge, while on the alt lap: there
	# the road is the main lap's
	var back := KartTuning.new().respawn_edge_back
	for case: Array in [[_f.split_s + 2.0, _f.split_s + 2.0 - back], [_f.merge_alt + 3.0 + back, _f.merge_main + 3.0]]:
		var k := _kart_on_alt(_f.gore_alt + 10.0, 0.0)
		k.tick(DT)
		var switches := PackedInt32Array([0])
		k.lap_switched.connect(func(_fk: TrackFork, _alt_now: bool) -> void: switches[0] += 1)
		# as if it had slid off an edge at that alt-lap s and is now falling
		k.grounded = false
		k._left_gap = false
		k._left_s = float(case[0])
		k.respawn()
		_check(k.fork == null and k.track == _main and absf(k.s - float(case[1])) < 0.01 and absf(k.x) < 1.0e-6 and k.grounded,
				"a kart that left the alt road at s=%.1f: the respawn should put it on the main lap at s=%.1f (%s lap, s=%.2f)" % [float(case[0]), float(case[1]), "alt" if k.fork != null else "main", k.s])
		_check(absf(_main.s_diff(fposmod(k.progress, _main.length), k.s)) < 1.0e-2 and k.lap_s == k.s, "a respawn off the branch: progress %.2f and s %.2f should agree" % [k.progress, k.s])
		_check(switches[0] == 0, "a respawn off the branch is not a signalled change of lap")
		for _i in 10:
			k.tick(DT)
		_check(k.fork == null and switches[0] == 0, "a respawn off the branch: the kart should stay on the main lap")
		k.free()
	# the place a kart left the road is remembered in the metres of the lap it was on:
	# when it changes lap in the air the memory moves with it. Off the alt road 20 m
	# before the merge, over the merge in the air, then the respawn: 6 m before the place
	# it left, in main-lap metres now
	var flyer := _kart_on_alt(_f.merge_alt - 3.0, 0.0, 30.0)
	flyer.grounded = false
	flyer.h = 0.6
	flyer.pos += flyer.up_dir * 0.6
	flyer.vel += flyer.up_dir * 4.0
	flyer._left_gap = false
	flyer._left_s = _f.merge_alt - 20.0
	for _i in 30:
		if flyer.fork == null:
			break
		flyer.tick(DT)
	_check(flyer.fork == null and not flyer.grounded, "a kart in the air over the merge: should be on the main lap, still in the air (%s lap, grounded %s)" % ["alt" if flyer.fork != null else "main", flyer.grounded])
	flyer.respawn()
	var want := _f.merge_main - 20.0 - flyer.tuning.respawn_edge_back
	_check(flyer.fork == null and absf(flyer.s - want) < 0.5, "a kart that left the alt road 20 m before the merge and changed lap in the air: the respawn should be at main s=%.1f (s=%.1f)" % [want, flyer.s])
	flyer.free()


# ---------------------------------------------------------------------------
# (h): reversing back out of the alt branch
# ---------------------------------------------------------------------------

func _test_reverse() -> void:
	for start_lane: float in [0.0, -3.0]:
		var name := "reversing out of the alt branch (lane %+.0f)" % start_lane
		var k := _kart(_main, _f.split_s - 40.0, 4.0, 30.0)
		var p := Probe.new(_main, name)
		p.watch(k)
		# in, to 12 m past the gore; stop; back out to 15 m before the split
		var guard := 0
		while not (k.fork == _f and k.s > _f.gore_alt + 12.0) and guard < 120 * 6:
			_steer_lap(k, 1.0, 0.6)
			p.before(k)
			k.tick(DT)
			p.after(k)
			guard += 1
		_check(k.fork == _f and p.to_alt == 1, "%s: should be on the alt lap past the gore" % name)
		var top := k.progress
		var slowest := 0.0
		guard = 0
		while not (k.fork == null and k.s < _f.split_s - 15.0) and guard < 120 * 20:
			k.in_throttle = 0.0
			k.in_brake = 1.0
			k.in_drift = false
			k.in_steer = _lane(k, start_lane if k.fork != null else 0.0)
			p.before(k)
			k.tick(DT)
			p.after(k)
			guard += 1
			slowest = minf(slowest, k.speed)
		_take(p)
		_check(k.fork == null and k.track == _main and k.s < _f.split_s - 15.0 and k.s > _f.split_s - 20.0, "%s: back on the trunk the kart should be on the main lap (%s lap, s=%.1f)" % [name, "alt" if k.fork != null else "main", k.s])
		_check(slowest < -8.0 and k.progress < top - 40.0, "%s: the kart should have reversed (slowest %.1f m/s, progress %.1f -> %.1f)" % [name, slowest, top, k.progress])
		_check(p.to_main >= 1 and p.to_alt == p.to_main, "%s: changes of lap %d to alt, %d to main" % [name, p.to_alt, p.to_main])
		_check(p.air_in_zone == 0 and p.fell == 0 and p.respawned == 0 and p.jumped == 0, "%s: the kart left the ground" % name)
		print("  %s: in to alt s=%.1f, back out to main s=%.1f at up to %.1f m/s; %d changes to the alt lap, %d back" % [name, _f.gore_alt + 12.0, k.s, -slowest, p.to_alt, p.to_main])
		k.free()


# ---------------------------------------------------------------------------
# (j): three laps, alternating branches
# ---------------------------------------------------------------------------

func _test_three_laps() -> void:
	var length := _main.length
	var k := _kart(_main, length - 12.0, 1.5)
	var p := Probe.new(_main, "three laps")
	p.watch(k)
	_check(k.lap == 0 and absf(k.progress + 12.0) < 1.0e-3, "three laps: on the grid, 12 m behind the line (lap %d, progress %.2f)" % [k.lap, k.progress])
	var clock_at_line := -1.0
	var branch_of_lap: Array[String] = ["", "", "", ""]
	var guard := 0
	while k.lap_times.size() < 3 and guard < 120 * 150:
		# main, alt, main
		var pick := 1.0 if k.lap == 2 else -1.0
		_steer_lap(k, pick, 0.9)
		p.before(k)
		k.tick(DT)
		p.after(k)
		guard += 1
		if k.fork != null and k.lap >= 1 and k.lap <= 3:
			branch_of_lap[k.lap] = "alt"
		if k.lap_times.size() == 3 and clock_at_line < 0.0:
			clock_at_line = k.race_clock
	_take(p)
	_check(k.lap_times.size() == 3 and p.laps == 3 and k.lap == 4, "three laps: %d lap times, %d lap_completed signals, lap %d" % [k.lap_times.size(), p.laps, k.lap])
	_check(branch_of_lap[1] == "" and branch_of_lap[2] == "alt" and branch_of_lap[3] == "", "three laps: the alt branch should be taken on lap 2 only (%s)" % str(branch_of_lap))
	_check(p.to_alt == 1 and p.to_main == 1 and p.fell == 0, "three laps: changes %d / %d, falls %d" % [p.to_alt, p.to_main, p.fell])
	_check(k.progress >= 3.0 * length and k.progress < 3.0 * length + 1.0, "three laps: progress is %.2f, three laps are %.2f" % [k.progress, 3.0 * length])
	if k.lap_times.size() == 3:
		var total := k.lap_times[0] + k.lap_times[1] + k.lap_times[2]
		_check(absf(total - clock_at_line) < 1.0e-6, "three laps: the lap times add up to %.4f, the clock at the line was %.4f" % [total, clock_at_line])
		print("  three laps (main, alt, main branch): %.2f / %.2f / %.2f s, progress %.1f = 3 x %.1f" % [k.lap_times[0], k.lap_times[1], k.lap_times[2], k.progress, length])
	k.free()


# Laps are counted against the main lap's length, on either lap: the alt lap is longer,
# and after enough laps progress / its length is a lap behind.
func _test_lap_number_on_alt() -> void:
	var laps := int(ceil(_main.length / absf(_f.shift))) + 20
	var k := _kart_on_alt(_f.gore_alt + 15.0, 0.0, 30.0)
	k.progress += laps * _main.length
	k._laps_done = laps
	var p := Probe.new(_main, "lap number on the alt lap")
	p.watch(k)
	var ok := true
	for _i in 60:
		k.in_throttle = 1.0
		p.before(k)
		k.tick(DT)
		p.after(k)
		if k.lap != laps + 1:
			ok = false
	_take(p)
	_check(k.fork == _f and ok and p.laps == 0, "lap number on the alt lap: after %d laps the kart on the alt branch should be on lap %d, it says %d" % [laps, laps + 1, k.lap])
	k.free()


# ---------------------------------------------------------------------------
# two forks on one lap
# ---------------------------------------------------------------------------

# A stadium whose two straights each split in two mirror-image branches: `first_alt` /
# `second_alt` choose the branch. At the first fork the alt branch is the one to the
# right, at the second the one to the left. `lead` moves the first fork along the lap.
func _double(first_alt: bool, second_alt: bool, lead: float = 0.0) -> TrackPath:
	var b := TrackBuilder.new()
	b.straight(30.0)
	b.mark("start")
	b.straight(40.0 + lead)
	_mirror_branch(b, -1.0 if first_alt else 1.0)
	b.straight(40.0)
	b.turn(180.0, 45.0)
	b.straight(110.0 + lead)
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
	_check(fa.side == 1 and fb.side == -1, "two forks: the first alt branch should leave on the right, the second on the left")
	# the alt branch at the first fork and the main branch at the second, the other way round, both
	for order: Array in [[1.0, -1.0], [-1.0, 1.0], [1.0, 1.0]]:
		var name := "two forks, %s then %s branch" % ["alt" if float(order[0]) > 0.0 else "main", "alt" if float(order[1]) > 0.0 else "main"]
		var k := _kart(main, 5.0, 0.0)
		var p := Probe.new(main, name)
		p.watch(k)
		var seen: Array = []
		k.lap_switched.connect(func(fk: TrackFork, alt_now: bool) -> void: seen.append([fk.index, alt_now]))
		var guard := 0
		while k.progress < main.length + 5.0 and guard < 120 * 60:
			var pick: float = order[0] if k.lap_s < (fa.merge_main + fb.split_s) * 0.5 else order[1]
			_steer_lap(k, pick, 0.9)
			p.before(k)
			k.tick(DT)
			p.after(k)
			guard += 1
		_take(p)
		var want: Array = []
		if float(order[0]) > 0.0:
			want.append_array([[0, true], [0, false]])
		if float(order[1]) > 0.0:
			want.append_array([[1, true], [1, false]])
		_check(seen == want, "%s: changes of lap were %s, want %s" % [name, str(seen), str(want)])
		_check(k.fork == null and absf(k.progress - 5.0 - main.length) < 0.5 and absf(k.s - 5.0) < 0.5 and k.lap == 2, "%s: one lap is one main lap (progress %.2f, s %.2f)" % [name, k.progress, k.s])
		_check(p.fell == 0 and p.wall_hits == 0 and p.air_in_zone == 0, "%s: falls %d, rail hits %d" % [name, p.fell, p.wall_hits])
		k.free()
	print("  two forks on one lap, one to the right and one to the left: each is taken or passed by where the kart drives")


# ---------------------------------------------------------------------------
# (i): a clumsy driver, for many laps
# ---------------------------------------------------------------------------

func _test_clumsy() -> void:
	var seed_value := int(_args.get("seed", 20261))
	var want_laps := int(_args.get("laps", 20))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var k := _kart(_main, 3.0, 0.0)
	var p := Probe.new(_main, "clumsy driver, seed %d" % seed_value)
	p.watch(k)
	var left := 0.0
	var mode := 0                # 0 a lane, 1 the stick wherever, 2 brake and reverse, 3 coast, 4 at the point of the gore
	var tip := _tip(_main, _f)
	var tip_off := 0.0
	var lane := 0.0
	var thr := 1.0
	var steer := 0.0
	var drift := false
	var uturn := 0.0
	var by_main := 0
	var by_alt := 0
	var was_branch := 0          # 0 not on a branch, 1 main, 2 alt
	var presses := 0
	var t0 := Time.get_ticks_msec()
	var max_ticks := 120 * 60 * 45
	var ticks := 0
	while k.lap_times.size() < want_laps and ticks < max_ticks and p.no_fails():
		left -= DT
		if left <= 0.0:
			# something else every 0.3 to 1.2 s
			left = rng.randf_range(0.3, 1.2)
			var r := rng.randf()
			mode = 0 if r < 0.6 else (1 if r < 0.82 else (2 if r < 0.92 else 3))
			lane = rng.randf_range(-6.8, 6.8)
			thr = [1.0, 1.0, 1.0, 0.75, 0.5, 0.36][rng.randi() % 6]
			steer = [-1.0, -0.5, 0.0, 0.5, 1.0, rng.randf_range(-1.0, 1.0)][rng.randi() % 6]
			drift = rng.randf() < 0.3
			if rng.randf() < 0.012 and not k.respawning:
				presses += 1
				k.respawn()
			# coming up to the fork: half the time, straight at the point of the V or near it
			if k.fork == null and k.s > _f.split_s - 70.0 and k.s < _f.split_s and rng.randf() < 0.5:
				mode = 4
				left = 3.0
				tip_off = rng.randf_range(-1.5, 1.5)
		var fwd_t := k.track.fwd_at(k.s)
		k.in_drift = drift
		k.in_brake = 0.0
		if mode == 0:
			k.in_throttle = thr
			if k.heading.dot(fwd_t) < 0.2:
				# pointing back up the lap: full lock the short way round
				if uturn == 0.0:
					var toward := k.heading.cross(k.up_dir).dot(fwd_t)
					uturn = signf(toward) if absf(toward) > 0.2 else (1.0 if k.x < 0.0 else -1.0)
				k.in_steer = uturn if k.speed >= -0.5 else -uturn
			else:
				uturn = 0.0
				k.in_steer = _lane(k, lane)
		elif mode == 1:
			k.in_throttle = thr
			k.in_steer = steer
		elif mode == 4:
			var to_tip: Vector3 = (tip["point"] as Vector3) + (tip["right"] as Vector3) * tip_off - k.pos
			k.in_throttle = thr
			k.in_steer = clampf(4.0 * k.heading.signed_angle_to(to_tip, -k.up_dir), -1.0, 1.0)
			if to_tip.dot(tip["dir"]) < 2.0:
				left = 0.0
		elif mode == 2:
			k.in_throttle = 0.0
			k.in_brake = 1.0
			k.in_steer = steer * 0.5
		else:
			k.in_throttle = 0.0
			k.in_steer = steer * 0.3
		p.before(k)
		k.tick(DT)
		p.after(k)
		ticks += 1
		# which branch each pass of the fork took
		var branch := 0
		if k.fork != null and k.s > _f.gore_alt and k.s < _f.join_alt:
			branch = 2
		elif k.fork == null and k.s > _f.gore_main and k.s < _f.join_main:
			branch = 1
		if branch != 0 and was_branch == 0:
			if branch == 1:
				by_main += 1
			else:
				by_alt += 1
		was_branch = branch
	_take(p)
	_check(k.lap_times.size() >= want_laps, "clumsy driver: only %d of %d laps in %.0f s" % [k.lap_times.size(), want_laps, ticks * DT])
	_check(by_main >= 3 and by_alt >= 3, "clumsy driver: should have used both branches (main %d, alt %d)" % [by_main, by_alt])
	_check(p.to_alt >= 3 and p.to_main >= 3, "clumsy driver: changes of lap %d / %d" % [p.to_alt, p.to_main])
	_check(p.fell >= 1 and p.landed >= 1, "clumsy driver: should have both fallen into the gap and cleared it (falls %d, landings %d)" % [p.fell, p.landed])
	_check(p.eased_ticks > 0, "clumsy driver: never met the point of the gore")
	print("  clumsy driver, seed %d: %d laps in %.0f s of driving (%.1f s to run); main branch %d times, alt branch %d times; %d changes to the alt lap, %d back; jumps %d, landings %d, falls %d, respawns %d (%d by the button), rail hits %d; eased at a gore for %d ticks" % [
			seed_value, k.lap_times.size(), ticks * DT, (Time.get_ticks_msec() - t0) / 1000.0, by_main, by_alt, p.to_alt, p.to_main, p.jumped, p.landed, p.fell, p.respawned, presses, p.wall_hits, p.eased_ticks])
	print("    most a tick moved the kart beyond its velocity %.4f m; lap_s at a change of lap %.3f m" % [p.max_step, p.max_lap_jump])
	k.free()
