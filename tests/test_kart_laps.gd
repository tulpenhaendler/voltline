extends SceneTree
## Lap bookkeeping: progress, lap and lap_times across the s = 0 wrap, including a kart
## that reverses back over the line, and across a respawn.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _laps_signalled: Array = []


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 20:
		_fails.append(msg)


# progress and s must always describe the same place
func _consistent(k: Kart, track: TrackPath) -> bool:
	var d := fposmod(k.progress - k.s + track.length * 0.5, track.length) - track.length * 0.5
	return absf(d) < 2.0e-3


func _drive(k: Kart, ai: AIDriver, track: TrackPath, until_progress: float, label: String) -> void:
	var guard := 0
	while k.progress < until_progress and guard < 120 * 90:
		ai.update(DT)
		k.tick(DT)
		guard += 1
		if not _consistent(k, track):
			_check(false, "%s: progress %.3f and s %.3f disagree" % [label, k.progress, k.s])
			return
	_check(k.progress >= until_progress, "%s: never reached progress %.0f (at %.1f)" % [label, until_progress, k.progress])


func _reverse(k: Kart, track: TrackPath, until_progress: float, label: String) -> void:
	var guard := 0
	while k.progress > until_progress and guard < 120 * 30:
		k.in_throttle = 0.0
		k.in_brake = 1.0
		k.in_steer = 0.0
		k.in_drift = false
		k.tick(DT)
		guard += 1
		if not _consistent(k, track):
			_check(false, "%s: progress %.3f and s %.3f disagree while reversing" % [label, k.progress, k.s])
			return
	_check(k.progress <= until_progress, "%s: could not reverse to progress %.0f (at %.1f)" % [label, until_progress, k.progress])
	_check(k.speed < 0.0, "%s: the kart should be going backwards (%.1f m/s)" % [label, k.speed])


func _initialize() -> void:
	var track := DemoTrack.build()
	var length := track.length
	var k := Kart.new()
	k.visuals_enabled = false
	k.lap_completed.connect(func(lap: int, lap_time: float) -> void: _laps_signalled.append([lap, lap_time]))
	# on the grid, 12 m behind the line
	k.setup(track, length - 12.0, 1.5)
	var ai := AIDriver.new(k, track, 0.9, 3)
	_check(absf(k.progress + 12.0) < 1.0e-3, "grid: progress is %.3f, expected -12" % k.progress)
	_check(k.lap == 0 and k.lap_times.is_empty(), "grid: lap is %d before the line" % k.lap)
	_check(absf(k.s - (length - 12.0)) < 1.0e-3, "grid: s is %.3f" % k.s)

	# the countdown does not count
	k.control_locked = true
	for _i in 240:
		ai.update(DT)
		k.tick(DT)
	_check(k.race_clock == 0.0 and absf(k.progress + 12.0) < 1.0e-3, "countdown: clock %.3f, progress %.3f" % [k.race_clock, k.progress])
	k.control_locked = false

	# over the line for the first time: lap 1, nothing timed yet
	_drive(k, ai, track, 6.0, "first crossing")
	_check(k.lap == 1 and k.lap_times.is_empty(), "first crossing: lap %d, %d lap times" % [k.lap, k.lap_times.size()])
	_check(k.s > 5.0 and k.s < 12.0, "first crossing: s is %.2f" % k.s)

	# back over the line in reverse: lap 0 again; forward again: lap 1; still nothing timed
	_reverse(k, track, -5.0, "reverse over the start")
	_check(k.lap == 0 and k.lap_times.is_empty(), "reverse over the start: lap %d, %d lap times" % [k.lap, k.lap_times.size()])
	_check(k.s > length - 12.0, "reverse over the start: s is %.2f, expected just below %.1f" % [k.s, length])
	_drive(k, ai, track, 4.0, "second crossing")
	_check(k.lap == 1 and k.lap_times.is_empty() and _laps_signalled.is_empty(), "second crossing: lap %d, %d lap times" % [k.lap, k.lap_times.size()])

	# a full lap
	_drive(k, ai, track, length + 5.0, "lap 1")
	_check(k.lap == 2, "lap 1 done: lap is %d" % k.lap)
	_check(k.lap_times.size() == 1 and _laps_signalled.size() == 1, "lap 1 done: %d lap times, %d signals" % [k.lap_times.size(), _laps_signalled.size()])
	var lap1 := k.lap_times[0] if k.lap_times.size() > 0 else 0.0
	_check(lap1 > 18.0 and lap1 < 40.0 and lap1 <= k.race_clock, "lap 1 time is %.2f s (clock %.2f)" % [lap1, k.race_clock])
	if _laps_signalled.size() == 1:
		_check(_laps_signalled[0][0] == 1 and absf(float(_laps_signalled[0][1]) - lap1) < 1.0e-9, "lap 1: signal said %s" % str(_laps_signalled[0]))

	# reverse back over the line after a completed lap: the lap number steps back,
	# the finished lap stays finished and is not timed twice
	_reverse(k, track, length - 4.0, "reverse over the line on lap 2")
	_check(k.lap == 1, "reversed on lap 2: lap is %d, expected 1" % k.lap)
	_check(k.lap_times.size() == 1, "reversed on lap 2: %d lap times" % k.lap_times.size())
	_drive(k, ai, track, length + 6.0, "lap 2 again")
	_check(k.lap == 2 and k.lap_times.size() == 1 and _laps_signalled.size() == 1, "re-crossing: lap %d, %d lap times, %d signals" % [k.lap, k.lap_times.size(), _laps_signalled.size()])

	# two more laps: times add up to the clock at the moment of the last crossing
	var clock_at_cross := -1.0
	var guard := 0
	while k.lap_times.size() < 3 and guard < 120 * 120:
		ai.update(DT)
		k.tick(DT)
		guard += 1
		if k.lap_times.size() == 3:
			clock_at_cross = k.race_clock
	_check(k.lap_times.size() == 3 and k.lap == 4, "three laps: %d lap times, lap %d" % [k.lap_times.size(), k.lap])
	var total := 0.0
	for lt in k.lap_times:
		total += lt
	_check(absf(total - clock_at_cross) < 1.0e-6, "three laps: lap times sum to %.4f, clock at the line was %.4f" % [total, clock_at_cross])
	_check(k.progress >= 3.0 * length and k.progress < 3.0 * length + 1.0, "three laps: progress is %.2f, three laps are %.2f" % [k.progress, 3.0 * length])
	_check(_consistent(k, track), "three laps: progress and s disagree")
	print("  lap times %.2f / %.2f / %.2f s, progress %.1f m = 3 x %.1f" % [k.lap_times[0], k.lap_times[1], k.lap_times[2], k.progress, length])

	# a respawn past the gap keeps progress and s in step
	var gap := float(track.marks["gap"])
	k.setup(track, gap - 5.0, 0.0)
	_check(k.lap == 1 and k.lap_times.is_empty() and absf(k.progress - (gap - 5.0)) < 1.0e-3, "setup again: state not reset (lap %d, progress %.1f)" % [k.lap, k.progress])
	var respawned := false
	for _i in 120 * 6:
		k.in_throttle = 0.15
		k.in_brake = 0.0
		k.in_steer = 0.0
		k.tick(DT)
		if k.respawning:
			respawned = true
			break
	_check(respawned and _consistent(k, track) and k.progress > gap + 12.0, "respawn: progress %.2f, s %.2f" % [k.progress, k.s])

	# a kart placed just ahead of the line starts on lap 1
	k.setup(track, 3.0, 0.0)
	_check(k.lap == 1 and absf(k.progress - 3.0) < 1.0e-3, "ahead of the line: lap %d, progress %.2f" % [k.lap, k.progress])
	k.free()

	if _fails.is_empty():
		print("TEST kart_laps: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_laps: FAIL %d problem(s)" % _fails.size())
		quit(1)
