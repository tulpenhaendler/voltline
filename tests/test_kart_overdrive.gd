extends SceneTree
## Overdrive and boosts: battery charge, the full-meter rule, the top-speed bonus on
## top of a drift boost, draining, extending, boost ordering, easing down, boost pads.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()
var _road: TrackPath
var _plane: TrackPath
var _events: Array = []


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 20:
		_fails.append(msg)


func _kart(track: TrackPath, s0: float, speed: float) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, 0.0)
	k.vel = k.heading * speed
	k.in_throttle = 1.0
	_events = []
	k.battery_collected.connect(func(kind: int, charge: float) -> void: _events.append("battery:%d:%.2f" % [kind, charge]))
	k.overdrive_ready.connect(func() -> void: _events.append("ready"))
	k.overdrive_started.connect(func() -> void: _events.append("started"))
	k.overdrive_ended.connect(func() -> void: _events.append("ended"))
	k.boost_started.connect(func(kind: StringName, stage: int) -> void: _events.append("boost:%s:%d" % [kind, stage]))
	return k


func _press_overdrive(k: Kart) -> void:
	k.in_overdrive = true
	k.tick(DT)
	k.in_overdrive = false


func _fill(k: Kart) -> void:
	for _i in 4:
		k.add_battery(1)


# drift right at neutral steer until `stage`, then release
func _drift_to(k: Kart, stage: int) -> void:
	k.in_drift = true
	k.in_steer = 1.0
	k.tick(DT)
	var guard := 0
	while k.drift_stage < stage and guard < 1200:
		k.in_steer = 0.0
		k.tick(DT)
		guard += 1
	k.in_drift = false
	k.in_steer = 0.0
	k.tick(DT)


func _initialize() -> void:
	_road = TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0).straight(1400.0).build(false)
	_plane = TrackBuilder.new(Transform3D.IDENTITY, 1.0, 1500.0).straight(3000.0).build(false)
	_test_batteries()
	_test_overdrive()
	_test_stacking()
	_test_ordering()
	_test_pad()
	if _fails.is_empty():
		print("TEST kart_overdrive: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_overdrive: FAIL %d problem(s)" % _fails.size())
		quit(1)


func _test_batteries() -> void:
	var k := _kart(_road, 10.0, 0.0)
	_check(k.overdrive_charge == 0.0, "batteries: a new kart starts with charge %.3f" % k.overdrive_charge)
	k.add_battery(0)
	_check(absf(k.overdrive_charge - 0.15) < 1.0e-12, "batteries: a Cell added %.6f, must be exactly 0.15" % k.overdrive_charge)
	k.add_battery(1)
	_check(absf(k.overdrive_charge - 0.45) < 1.0e-12, "batteries: a Power Cell added %.6f, must be exactly 0.30" % (k.overdrive_charge - 0.15))
	_check(_events == ["battery:0:0.15", "battery:1:0.45"], "batteries: signals were %s" % str(_events))
	# pressing Overdrive below full does nothing
	_press_overdrive(k)
	k.add_battery(1)
	k.add_battery(0)
	_check(absf(k.overdrive_charge - 0.90) < 1.0e-12, "batteries: charge should be 0.90, is %.6f" % k.overdrive_charge)
	_press_overdrive(k)
	for _i in 30:
		k.tick(DT)
	_check(not k.overdrive_active and not ("started" in _events) and absf(k.overdrive_charge - 0.90) < 1.0e-12 and k.boost_factor == 1.0,
			"batteries: Overdrive must not start at 90 %")
	_check(not ("ready" in _events), "batteries: overdrive_ready fired below full")
	# the meter clamps at 1.0 and reports ready exactly once
	k.add_battery(0)
	_check(k.overdrive_charge == 1.0, "batteries: the meter should clamp at 1.0, is %.6f" % k.overdrive_charge)
	k.add_battery(1)
	k.add_battery(0)
	_check(k.overdrive_charge == 1.0, "batteries: the meter went past 1.0 (%.6f)" % k.overdrive_charge)
	_check(_events.count("ready") == 1, "batteries: overdrive_ready fired %d times" % _events.count("ready"))
	_check(k.is_overdrive_full(), "batteries: is_overdrive_full() is false at 1.0")
	k.free()


func _test_overdrive() -> void:
	var tune := KartTuning.new()
	var k := _kart(_road, 10.0, 40.0)
	for _i in 60:
		k.tick(DT)
	_check(absf(k.speed - 40.0) < 0.01, "overdrive: setup speed %.2f" % k.speed)
	_fill(k)
	# holding the button while locked or pressing during the countdown must not fire it
	_press_overdrive(k)
	_check(k.overdrive_active and _events.count("started") == 1, "overdrive: a press at full charge did not start it")
	_check(absf(k.boost_factor - (1.0 + tune.overdrive_bonus)) < 1.0e-6, "overdrive: boost_factor is %.3f, expected %.3f" % [k.boost_factor, 1.0 + tune.overdrive_bonus])
	var ticks := 1
	var top := k.speed
	var t_95 := -1.0
	while k.overdrive_active and ticks < 120 * 20:
		# pressing again while it runs changes nothing
		k.in_overdrive = (ticks % 40) < 20
		k.tick(DT)
		ticks += 1
		top = maxf(top, k.speed)
		if t_95 < 0.0 and k.speed >= 0.95 * 62.0:
			t_95 = ticks * DT
	k.in_overdrive = false
	var want_top := tune.top_speed * (1.0 + tune.overdrive_bonus)
	_check(absf(ticks * DT - tune.overdrive_duration) < 0.03, "overdrive: lasted %.3f s, tuned %.1f" % [ticks * DT, tune.overdrive_duration])
	_check(_events.count("started") == 1 and _events.count("ended") == 1, "overdrive: signals were %s" % str(_events))
	_check(k.overdrive_charge == 0.0 and not k.overdrive_active, "overdrive: charge after the end is %.4f" % k.overdrive_charge)
	_check(top <= want_top + 1.0e-3 and top >= 0.995 * want_top, "overdrive: top speed %.2f, tuned %.2f" % [top, want_top])
	print("  overdrive: %.2f s, top speed %.2f m/s (x%.2f), 95 %% of it after %.2f s" % [ticks * DT, top, top / tune.top_speed, t_95])
	# afterwards the speed eases back down
	var after_03 := 0.0
	var worst_drop := 0.0
	var prev := k.speed
	var back := -1.0
	for i in 120 * 6:
		k.tick(DT)
		worst_drop = maxf(worst_drop, prev - k.speed)
		prev = k.speed
		if i == 35:
			after_03 = k.speed
		if back < 0.0 and k.speed <= 40.0 + 0.05:
			back = (i + 1) * DT
	_check(after_03 > 40.0 + 10.0, "overdrive: 0.3 s after the end the speed is already %.1f (it must ease, not snap)" % after_03)
	_check(worst_drop < 0.25, "overdrive: speed dropped %.2f m/s in one tick" % worst_drop)
	_check(back > 0.8 and back < 4.0 and absf(k.speed - 40.0) < 0.01, "overdrive: back to top speed after %.2f s (speed %.2f)" % [back, k.speed])
	print("  after overdrive: %.1f m/s at +0.3 s, back to 40 after %.2f s" % [after_03, back])
	# ready again after refilling, and it can be used again
	_fill(k)
	_check(_events.count("ready") == 2, "overdrive: no second overdrive_ready after refilling")
	_press_overdrive(k)
	_check(k.overdrive_active, "overdrive: second use did not start")
	k.free()

	# a battery collected while it runs extends it
	var k2 := _kart(_road, 10.0, 40.0)
	_fill(k2)
	_press_overdrive(k2)
	var n := 1
	while k2.overdrive_active and n < 120 * 20:
		if n == 300:
			k2.add_battery(1)
		if n == 420:
			k2.add_battery(0)
		k2.tick(DT)
		n += 1
	var want := tune.overdrive_duration * 1.45
	_check(absf(n * DT - want) < 0.03, "extend: with +0.45 collected on the way it lasted %.3f s, expected %.3f" % [n * DT, want])
	_check(_events.count("ready") == 1, "extend: overdrive_ready must not fire while Overdrive runs")
	print("  overdrive with a Power Cell and a Cell collected on the way: %.2f s" % (n * DT))
	k2.free()

	# during the countdown the button does nothing, and holding it through GO does not fire it
	var k3 := _kart(_road, 10.0, 0.0)
	_fill(k3)
	k3.control_locked = true
	for _i in 60:
		k3.in_overdrive = true
		k3.tick(DT)
	k3.control_locked = false
	for _i in 30:
		k3.tick(DT)
	_check(not k3.overdrive_active, "overdrive: fired from a press made during the countdown")
	k3.in_overdrive = false
	k3.tick(DT)
	_press_overdrive(k3)
	_check(k3.overdrive_active, "overdrive: a fresh press after GO did not fire")
	k3.free()


func _test_stacking() -> void:
	var tune := KartTuning.new()
	# PLASMA first, then Overdrive on top
	var k := _kart(_plane, 1500.0, 40.0)
	_fill(k)
	_drift_to(k, 3)
	_check(absf(k.boost_factor - tune.drift_boost_factor[2]) < 1.0e-6, "stacking: PLASMA factor %.3f" % k.boost_factor)
	_press_overdrive(k)
	var want: float = tune.drift_boost_factor[2] + tune.overdrive_bonus
	_check(absf(k.boost_factor - want) < 1.0e-6, "stacking: PLASMA + Overdrive factor is %.3f, expected %.3f" % [k.boost_factor, want])
	var top := 0.0
	for _i in 200:
		k.tick(DT)
		top = maxf(top, k.speed)
	_check(top > tune.top_speed * (1.0 + tune.overdrive_bonus) + 6.0 and top <= tune.top_speed * want + 1.0e-3,
			"stacking: PLASMA + Overdrive reached %.1f m/s (Overdrive alone is %.1f, both together %.1f)" % [top, 62.0, tune.top_speed * want])
	print("  PLASMA + Overdrive: factor %.2f, reached %.1f m/s" % [want, top])
	# when the drift boost runs out the Overdrive bonus stays
	while k.boost_time > 0.0:
		k.tick(DT)
	for _i in 120:
		k.tick(DT)
	_check(k.overdrive_active and absf(k.boost_factor - (1.0 + tune.overdrive_bonus)) < 1.0e-6, "stacking: after the drift boost the factor is %.3f" % k.boost_factor)
	k.free()


func _test_ordering() -> void:
	var tune := KartTuning.new()
	var tops: Array = []
	# base
	var k0 := _kart(_plane, 1500.0, 0.0)
	var base := 0.0
	for _i in 120 * 9:
		k0.tick(DT)
		base = maxf(base, k0.speed)
	tops.append(base)
	k0.free()
	# the three drift boosts, each from top speed
	var ease_ok := true
	for st in range(1, 4):
		var k := _kart(_plane, 1500.0, 40.0)
		_drift_to(k, st)
		var top := 0.0
		var prev := k.speed
		var at_end := 0.0
		var after := 0.0
		var end_tick := -1
		for i in 120 * 6:
			k.tick(DT)
			top = maxf(top, k.speed)
			if end_tick < 0 and k.boost_time <= 0.0:
				end_tick = i
				at_end = k.speed
			if end_tick >= 0:
				if prev - k.speed > 0.15:
					ease_ok = false
				if i == end_tick + 30:
					after = k.speed
			prev = k.speed
		tops.append(top)
		_check(absf(k.speed - 40.0) < 0.01, "ordering: stage %d never settled back to 40 (%.2f)" % [st, k.speed])
		_check(after > 40.0 + 0.45 * (at_end - 40.0), "ordering: stage %d speed went %.1f -> %.1f in 0.25 s after the boost: that is a snap" % [st, at_end, after])
		if st == 3:
			print("  after PLASMA: %.1f m/s when the boost ends, %.1f m/s 0.25 s later, 40.0 in the end" % [at_end, after])
		k.free()
	_check(ease_ok, "ordering: the speed dropped by more than 0.15 m/s in a single tick after a boost")
	# overdrive from top speed
	var k4 := _kart(_plane, 1500.0, 40.0)
	_fill(k4)
	_press_overdrive(k4)
	var od := 0.0
	while k4.overdrive_active:
		k4.tick(DT)
		od = maxf(od, k4.speed)
	tops.append(od)
	k4.free()
	var names: Array = ["base", "SPARK", "SURGE", "PLASMA", "Overdrive"]
	var line := ""
	for i in tops.size():
		line += "%s %.1f  " % [names[i], tops[i]]
		if i > 0:
			_check(float(tops[i]) > float(tops[i - 1]) + 1.0, "ordering: %s (%.2f) should be clearly faster than %s (%.2f)" % [names[i], tops[i], names[i - 1], tops[i - 1]])
	_check(absf(float(tops[0]) - tune.top_speed) < 1.0e-3, "ordering: base top speed is %.3f" % float(tops[0]))
	print("  measured top speeds (m/s): ", line)


func _test_pad() -> void:
	var tune := KartTuning.new()
	var k := _kart(_road, 10.0, 40.0)
	k.apply_pad_boost()
	_check(_events == ["boost:pad:0"], "pad: signals were %s" % str(_events))
	_check(absf(k.boost_factor - tune.pad_boost_factor) < 1.0e-6 and absf(k.boost_time - tune.pad_boost_time) < 1.0e-6, "pad: factor %.2f for %.2f s" % [k.boost_factor, k.boost_time])
	k.free()
	# drift and pad boosts do not stack: the strongest wins, the timer is refreshed
	var k2 := _kart(_plane, 1500.0, 40.0)
	_drift_to(k2, 3)
	for _i in 200:
		k2.tick(DT)
	var left := k2.boost_time
	k2.apply_pad_boost()
	_check(absf(k2.boost_factor - tune.drift_boost_factor[2]) < 1.0e-6, "pad: a pad during PLASMA changed the factor to %.3f" % k2.boost_factor)
	_check(left < 0.5 and absf(k2.boost_time - tune.pad_boost_time) < 1.0e-6, "pad: timer should refresh to %.1f s (was %.2f, is %.2f)" % [tune.pad_boost_time, left, k2.boost_time])
	k2.free()
	# a pad during SPARK takes over (it is stronger)
	var k3 := _kart(_plane, 1500.0, 40.0)
	_drift_to(k3, 1)
	k3.apply_pad_boost()
	_check(absf(k3.boost_factor - tune.pad_boost_factor) < 1.0e-6 and k3.boost_kind == &"pad", "pad: a pad during SPARK should win (factor %.3f, kind %s)" % [k3.boost_factor, k3.boost_kind])
	k3.free()
