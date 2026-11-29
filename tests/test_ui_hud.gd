extends SceneTree
## Hud against fake race and kart objects (tests/shot_ui_fakes.gd): formatting
## helpers, then every HUD state driven for several hundred frames with the painters
## really drawing (the headless renderer accepts the draw calls), at four canvas sizes.
## Then the minimap of a track that forks (DemoFork, Neo Taipei): the other branch as a
## line of its own, fake karts that carry the lap they are on, and real Karts driven
## through the fork with their dots watched tick by tick.

const Fakes := preload("res://tests/shot_ui_fakes.gd")
const DT := 1.0 / 60.0
const State := Fakes.FakeRace.State

var _fails: PackedStringArray = PackedStringArray()
var _hud: Hud
var _race: Fakes.FakeRace
var _kart: Fakes.FakeKart
var _track: TrackPath
var _frames: int = 0
var _plain_pts: PackedVector2Array          # the minimap of _track, which has no fork
var _fork_race: Fakes.FakeRace              # six karts that carry the lap they are on, on DemoFork


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _eq(got: Variant, want: Variant, what: String) -> void:
	_check(got == want, "%s: got %s, want %s" % [what, str(got), str(want)])


func _initialize() -> void:
	# the root only enters the tree after _initialize(); painters need it there
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_test_format()
	_track = DemoTrack.build()
	_race = Fakes.make_race(_track)
	_kart = _race.player
	_hud = Hud.new()
	root.add_child(_hud)
	_hud.set_process(false)          # this test drives advance() itself with a fixed dt

	await _test_unbound()
	_hud.bind(_race, _kart, _track)
	_hud.auto_wire()
	_hud.auto_wire()                 # twice on purpose: must not double anything
	_test_minimap()
	await _test_title()
	await _test_countdown()
	await _test_racing()
	await _test_drift()
	await _test_boost_kind()
	await _test_overdrive()
	await _test_banners()
	await _test_results()
	await _test_pause()
	await _test_sizes()
	await _test_parts()
	_test_fork_map()
	_test_fork_karts()
	await _test_fork_parts()
	await _test_city_map()
	await _test_two_forks()
	await _test_coilspire_map()
	await _test_unbind()

	print("ui_hud: %d frames driven, %d painter draws" % [_frames, _hud.frames_drawn])
	_check(_frames >= 600, "only %d frames were driven" % _frames)
	_check(_hud.frames_drawn >= 400, "painters drew only %d times: _draw is not running" % _hud.frames_drawn)
	_hud.queue_free()
	await process_frame
	if _fails.is_empty():
		print("TEST ui_hud: PASS")
	else:
		print("TEST ui_hud: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


## n HUD frames at a fixed dt. The engine renders a real frame (painters draw) for
## every third one: headless frames are paced at about 7 ms each, and a redraw per
## update would only make the test slow.
func _step(n: int = 1) -> void:
	for i in n:
		_hud.advance(DT)
		_frames += 1
		if _frames % 3 == 0:
			await process_frame


# --- formatting -------------------------------------------------------------------

func _test_format() -> void:
	_eq(HudFormat.time_text(0.0), "0:00.000", "time 0")
	_eq(HudFormat.time_text(83.4567), "1:23.457", "time 83.4567")
	_eq(HudFormat.time_text(59.9996), "1:00.000", "time rounds up into the next minute")
	_eq(HudFormat.time_text(9.05), "0:09.050", "time 9.05")
	_eq(HudFormat.time_text(600.0), "10:00.000", "time 600")
	_eq(HudFormat.time_text(3599.999), "59:59.999", "time 3599.999")
	_eq(HudFormat.time_text(-1.0), "-:--.---", "negative time")
	_eq(HudFormat.time_text(INF), "-:--.---", "infinite time")
	_eq(HudFormat.time_text(NAN), "-:--.---", "nan time")
	_eq(HudFormat.gap_text(1.37), "+1.370", "gap")
	_eq(HudFormat.gap_text(-0.5), "-0.500", "negative gap")
	_eq(HudFormat.gap_text(75.25), "+1:15.250", "long gap")
	_eq(HudFormat.gap_text(0.0), "+0.000", "zero gap")
	var want := {1: "1st", 2: "2nd", 3: "3rd", 4: "4th", 5: "5th", 6: "6th", 10: "10th", 11: "11th", 12: "12th", 13: "13th",
			21: "21st", 22: "22nd", 23: "23rd", 24: "24th", 101: "101st", 111: "111th", 112: "112th", 113: "113th", 0: "0th"}
	for n: int in want:
		_eq(HudFormat.ordinal(n), want[n], "ordinal %d" % n)
	_eq(HudFormat.ordinal_suffix(2), "nd", "suffix 2")
	_eq(HudFormat.percent(0.0), 0, "percent 0")
	_eq(HudFormat.percent(0.15), 15, "percent 0.15")
	_eq(HudFormat.percent(0.3), 30, "percent 0.3")
	_eq(HudFormat.percent(0.999), 99, "percent 0.999 must not read 100")
	_eq(HudFormat.percent(1.0), 100, "percent 1")
	_eq(HudFormat.percent(1.7), 100, "percent above 1")
	_eq(HudFormat.percent(-0.2), 0, "percent below 0")
	_eq(HudFormat.percent(NAN), 0, "percent nan")
	# the meter as the kart builds it: every sum of +0.15 and +0.30 steps must read exactly
	var charge := 0.0
	var reads: Array[int] = []
	for add: float in [0.15, 0.15, 0.3, 0.15, 0.15]:
		charge += add
		reads.append(HudFormat.percent(charge))
	_eq(reads, [15, 30, 60, 75, 90] as Array[int], "percent of accumulated charge")
	_eq(HudFormat.percent_text(0.45), "45%", "percent_text")
	_eq(HudFormat.charge_text(0), "+15%", "Cell popup text")
	_eq(HudFormat.charge_text(1), "+30%", "Power Cell popup text")
	_eq(HudFormat.kmh(40.0), 144, "km/h at top speed")
	_eq(HudFormat.kmh(-12.0), 43, "km/h in reverse")
	_eq(HudFormat.kmh(0.0), 0, "km/h at rest")
	_eq(HudFormat.lap_text(0, 3), "1/3", "lap before the first crossing")
	_eq(HudFormat.lap_text(2, 3), "2/3", "lap 2")
	_eq(HudFormat.lap_text(5, 3), "3/3", "lap past the end")
	_eq(HudFormat.seconds_text(1.26), "1.3", "seconds")
	_eq(HudFormat.seconds_text(-2.0), "0.0", "negative seconds")


# --- states --------------------------------------------------------------------------

func _test_unbound() -> void:
	await _step(5)
	_check(not _hud.is_racing_hud_visible() and not _hud.is_title_visible(), "something visible before bind()")
	_eq(_hud.countdown_text(), "", "countdown text before bind()")
	_hud.popup_charge(0)             # the public calls must be safe without a race
	_hud.flash_banner("HELLO")
	await _step(5)
	_eq(_hud.banner, "HELLO", "banner without a race")


func _test_minimap() -> void:
	_check(_hud.map_pts.size() > 100 and _hud.map_pts.size() <= Hud.MAP_POINTS + 2, "minimap has %d points" % _hud.map_pts.size())
	_eq(_hud.map_cols.size(), _hud.map_pts.size(), "minimap colours")
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in _hud.map_pts:
		lo = lo.min(p)
		hi = hi.max(p)
	_check(lo.x >= -0.501 and lo.y >= -0.501 and hi.x <= 0.501 and hi.y <= 0.501, "minimap leaves the unit square: %s .. %s" % [lo, hi])
	_check(maxf(hi.x - lo.x, hi.y - lo.y) > 0.99, "minimap does not fill its box")
	_check(absf(lo.x + hi.x) < 0.01 and absf(lo.y + hi.y) < 0.01, "minimap is not centred")
	# a kart on the centre line sits on the drawn line, wherever it is on the lap
	var worst := 0.0
	for i in 40:
		_kart.s = _track.length * i / 40.0
		_kart.x = 0.0
		var p := _hud.map_kart(_kart)
		var best := INF
		for q in _hud.map_pts:
			best = minf(best, p.distance_to(q))
		worst = maxf(worst, best)
	_check(worst < 0.012, "kart dot is %.3f map units off the track line" % worst)
	_eq(_hud.map_start.size(), 2, "start line")
	_kart.s = 0.0


func _test_title() -> void:
	_race.state = State.TITLE
	await _step(40)
	_check(_hud.is_title_visible() and _hud.title_a > 0.99, "title card does not follow race.state == TITLE")
	_check(not _hud.is_racing_hud_visible() and _hud.hud_a < 0.01, "gauges visible behind the title card")
	_hud.show_title(false)
	await _step(30)
	_check(not _hud.is_title_visible() and _hud.title_a < 0.01, "show_title(false) did not hide the card")
	_hud.show_title(true)
	_race.state = State.RACING
	await _step(30)
	_check(_hud.is_title_visible() and not _hud.is_racing_hud_visible(), "show_title(true) must win over the race state")
	_hud.show_title(false)


func _test_countdown() -> void:
	_race.state = State.COUNTDOWN
	_race.countdown = 3.5
	_kart.lap = 0
	_race.section_entered.emit("Grid Straight")        # must wait until GO has gone
	var seen: Array[String] = []
	while _race.countdown > 0.0:
		_race.countdown -= DT
		await _step()
		var label := _hud.countdown_text()
		if seen.is_empty() or seen[seen.size() - 1] != label:
			seen.append(label)
	_eq(seen, ["", "3", "2", "1", ""] as Array[String], "countdown sequence")
	_check(_hud.is_racing_hud_visible() and _hud.hud_a > 0.99, "gauges hidden during the countdown")
	_race.countdown = 0.0
	_race.state = State.RACING
	await _step()
	_eq(_hud.countdown_text(), "GO!", "GO after the countdown")
	_check(_hud.banner.is_empty() and _hud.pending_banners() == 1, "a banner showed over the countdown")
	await _step(int(Hud.GO_LIFE / DT) + 3)
	_eq(_hud.countdown_text(), "", "GO must go away")
	_eq(_hud.banner, "GRID STRAIGHT", "the banner queued during the countdown")
	await _step(int(Hud.BANNER_LIFE / DT) + 3)


func _test_racing() -> void:
	_kart.lap = 1
	_kart.rank = 6
	await _step()
	_eq(_hud.rank, 6, "rank")
	var rank_changes := 0
	var draws0 := _hud.frames_drawn
	var t0 := Time.get_ticks_usec()
	for i in 360:
		_race.race_time += DT
		_kart.speed = minf(40.0, _kart.speed + 14.0 * DT)
		_kart.s = _track.wrap_s(_kart.s + _kart.speed * DT)
		_kart.progress += _kart.speed * DT
		for j in range(1, 6):
			var other: Fakes.FakeKart = _race.karts[j]
			other.s = _track.wrap_s(other.s + (30.0 + j) * DT)
		if i % 60 == 59 and _kart.rank > 1:
			_kart.rank -= 1
			rank_changes += 1
			await _step()
			_check(_hud.rank_gain == 1 and _hud.rank_t < 0.05, "gaining a place did not flash")
		if i == 200:
			_kart.lap = 2
			_kart.lap_times.append(41.5)
		if i == 300:
			_kart.lap = 3
			_kart.lap_times.append(39.75)
		await _step()
	print("ui_hud: 365 racing updates with %d painter draws took %.0f ms including the engine's own frame pacing" % [
			_hud.frames_drawn - draws0, (Time.get_ticks_usec() - t0) / 1000.0])
	_eq(_hud.rank, 1, "rank after %d overtakes" % rank_changes)
	_eq(_hud.lap, 3, "lap")
	_check(is_equal_approx(_hud.best_lap, 39.75) and is_equal_approx(_hud.last_lap, 39.75), "best / last lap: %.3f / %.3f" % [_hud.best_lap, _hud.last_lap])
	_check(absf(_hud.speed_kmh - 144.0) < 1.0, "speed reads %.1f km/h at 40 m/s" % _hud.speed_kmh)
	_check(absf(_hud.race_time - _race.race_time) < 1.0e-6, "race time not followed")
	_kart.rank = 3
	await _step()
	_check(_hud.rank_gain == -1, "losing places did not register")
	_kart.respawning = true
	await _step(20)
	_check(_hud.respawn_a > 0.99, "no respawn notice while respawning")
	_kart.respawning = false
	await _step(20)
	_check(_hud.respawn_a < 0.01, "respawn notice stuck")
	_kart.lap_times.append(45.0)                         # a slower lap: best stays
	await _step(40)
	_check(is_equal_approx(_hud.best_lap, 39.75) and is_equal_approx(_hud.last_lap, 45.0), "best lap changed on a slower lap")
	_check(_hud.best_t > 0.5, "a slower lap flashed the best time")


func _test_drift() -> void:
	_kart.drift_dir = -1
	_kart.drift_level = 0.0
	_kart.drift_stage = 0
	var stages_seen: Array[int] = []
	for i in 200:
		_kart.drift_level = minf(3.0, _kart.drift_level + 1.1 * DT)
		var stage := int(_kart.drift_level + 1.0e-6)
		if stage != _kart.drift_stage:
			_kart.drift_stage = stage
			_kart.drift_stage_changed.emit(stage)
			await _step()
			_check(_hud.stage_t[stage - 1] < 0.05, "stage %d did not flash its pip" % stage)
			stages_seen.append(_hud.drift_stage)
		await _step()
	_eq(stages_seen, [1, 2, 3] as Array[int], "drift stages shown")
	_check(_hud.drift_a > 0.99 and _hud.drift_dir == -1, "drift meter not live while drifting")
	_check(is_equal_approx(_hud.drift_level, 3.0), "drift level %.2f" % _hud.drift_level)
	# release at stage 3: the boost bar takes the stage's colour and name
	_kart.drift_dir = 0
	_kart.drift_stage = 0
	_kart.drift_level = 0.0
	_kart.boost_time = 2.0
	_kart.boost_factor = 1.36
	await _step()
	_eq(_hud.release_stage, 3, "released stage")
	_eq(_hud.boost_label, "PLASMA", "boost label after a stage 3 drift")
	_check(_hud.boost_color == HudDraw.STAGE[2], "boost colour after a stage 3 drift")
	_check(is_equal_approx(_hud.boost_max, 2.0), "boost timer scale")
	while _kart.boost_time > 0.0:
		_kart.boost_time = maxf(0.0, _kart.boost_time - DT)
		await _step()
	_kart.boost_factor = 1.0
	await _step(20)
	_check(_hud.boost_a < 0.01, "boost timer still showing after the boost")
	# a boost pad, no drift involved
	_kart.boost_time = 1.0
	_kart.boost_factor = 1.3
	await _step(10)
	_eq(_hud.boost_label, "BOOST", "pad boost label")
	_check(_hud.boost_color == HudDraw.LIME, "pad boost colour")
	_kart.boost_time = 0.0
	_kart.boost_factor = 1.0
	# a charged drift that is cancelled (a wall) fires no boost: no "BOOST!" flash
	_kart.drift_dir = 1
	_kart.drift_level = 1.5
	_kart.drift_stage = 1
	await _step(20)
	_kart.drift_dir = 0
	_kart.drift_level = 0.0
	_kart.drift_stage = 0
	await _step(70)
	_check(_hud.release_t > 1.0, "a cancelled drift flashed a boost")
	# a short drift that never reaches stage 1 releases nothing
	_kart.drift_dir = 1
	_kart.drift_level = 0.4
	await _step(10)
	_kart.drift_dir = 0
	_kart.drift_level = 0.0
	await _step(70)
	_check(_hud.release_t > 1.0, "an uncharged drift counted as a release")


## The real Kart also says what kind of boost is running; when it does, that wins.
func _test_boost_kind() -> void:
	var extra := Fakes.FakeKartExtra.new()
	extra.lap = 1
	_hud.bind(_race, extra, _track)
	_hud.auto_wire()
	await _step(5)
	extra.boost_kind = &"start"
	extra.boost_time = 1.2
	await _step(3)
	_eq(_hud.boost_label, "START", "start boost label")
	extra.boost_kind = &"drift"
	extra.boost_stage = 2
	extra.boost_time = 1.3
	await _step(3)
	_eq(_hud.boost_label, "SURGE", "drift boost label from boost_kind")
	_check(_hud.boost_color == HudDraw.STAGE[1], "drift boost colour from boost_kind")
	extra.boost_kind = &"pad"
	extra.boost_stage = 0
	await _step(3)
	_eq(_hud.boost_label, "BOOST", "pad boost label from boost_kind")
	# a stage 1 drift cashed in while a longer boost is still running: the timer does
	# not rise, the kind and stage still say the drift paid out
	extra.boost_time = 2.0
	await _step(3)
	extra.drift_dir = 1
	extra.drift_stage = 1
	extra.drift_level = 1.2
	await _step(10)
	extra.drift_dir = 0
	extra.drift_stage = 0
	extra.drift_level = 0.0
	extra.boost_kind = &"drift"
	extra.boost_stage = 1
	await _step(2)
	_check(_hud.release_stage == 1 and _hud.release_t < 0.1, "a cashed drift under a running boost was missed")
	extra.boost_time = 0.0
	# the HUD is bound to this kart only, so laps come from its own signal
	var race_without_laps := RefCounted.new()
	_hud.bind(race_without_laps, extra, _track)
	_hud.auto_wire()
	await _step(int(Hud.BANNER_LIFE / DT) + 5)
	extra.lap_completed.emit(2, 40.0)
	await _step(3)
	_eq(_hud.banner, "FINAL LAP", "banner from the kart's own lap signal")
	await _step(int(Hud.BANNER_LIFE / DT) + 5)
	_hud.bind(_race, _kart, _track)
	await _step(5)


func _test_overdrive() -> void:
	_eq(_hud.gauge_mode(), Hud.Gauge.CHARGING, "gauge mode when empty")
	_eq(_hud.popups.size(), 0, "no popups before a pickup")       # the one from _test_unbound has expired
	# Cell: +15 %, through the kart's signal (auto_wire)
	_kart.overdrive_charge = 0.15
	_kart.battery_collected.emit(0, 0.15)
	_eq(_hud.popups.size(), 1, "popup after a Cell")
	_eq(int(_hud.popups[0].kind), 0, "Cell popup kind")
	_check(_hud.od_gain_color == HudDraw.CELL, "Cell popup colour")
	await _step()
	_check(_hud.od_shown > 0.0 and _hud.od_shown < 0.15, "gauge should fill up, not jump (shown %.3f)" % _hud.od_shown)
	await _step(30)
	_check(is_equal_approx(_hud.od_shown, 0.15), "gauge shows %.3f after a Cell" % _hud.od_shown)
	# Power Cell: +30 %, called directly; a duplicate call in the same instant is dropped
	_kart.overdrive_charge = 0.45
	_hud.popup_charge(1)
	_hud.popup_charge(1)
	_eq(_hud.popups.size(), 2, "popups after a Power Cell (duplicate dropped)")
	_eq(int(_hud.popups[1].kind), 1, "Power Cell popup kind")
	_check(_hud.od_gain_color == HudDraw.POWER, "Power Cell popup colour")
	_check(float(_hud.popups[0].lift) > 0.0, "the older popup did not make room")
	await _step(40)
	_check(is_equal_approx(_hud.od_shown, 0.45), "gauge shows %.3f after a Power Cell" % _hud.od_shown)
	await _step(int(Hud.POPUP_LIFE / DT) + 2)
	_eq(_hud.popups.size(), 0, "popups expire")
	# full
	_kart.overdrive_charge = 0.99
	await _step(50)
	_eq(_hud.gauge_mode(), Hud.Gauge.CHARGING, "99 % is not ready")
	_kart.overdrive_charge = 1.0
	_kart.overdrive_ready.emit()
	await _step(60)
	_eq(_hud.gauge_mode(), Hud.Gauge.READY, "gauge mode at 100 %")
	_eq(_hud.banner, "OVERDRIVE READY   ·   PRESS E", "ready callout")
	_check(_hud.banner_color == HudDraw.VIOLET, "ready callout colour")
	_check(_hud.od_ready and _hud.od_ready_t > 0.5, "ready timer not running")
	# active: drains over 5 s, the gauge follows it straight down
	_kart.overdrive_active = true
	_kart.overdrive_started.emit()
	await _step()
	_eq(_hud.gauge_mode(), Hud.Gauge.ACTIVE, "gauge mode while active")
	var steps := 0
	while _kart.overdrive_charge > 0.0:
		_kart.overdrive_charge = maxf(0.0, _kart.overdrive_charge - DT / 5.0)
		await _step()
		steps += 1
		if steps == 150:
			_check(_hud.od_fx > 0.99, "edge streaks not up while active")
			_check(absf(_hud.od_shown - _kart.overdrive_charge) < 1.0e-6, "gauge lags the drain")
			_kart.overdrive_charge += 0.15                # a Cell picked up mid-Overdrive
			_hud.popup_charge(0)
	_kart.overdrive_active = false
	_kart.overdrive_ended.emit()
	await _step(30)
	_eq(_hud.gauge_mode(), Hud.Gauge.CHARGING, "gauge mode after Overdrive")
	_check(_hud.od_fx < 0.01 and is_zero_approx(_hud.od_shown), "gauge not back to empty")


func _test_banners() -> void:
	await _step(int(Hud.BANNER_LIFE / DT) + 5)           # let "HELLO" from earlier run out
	_eq(_hud.banner, "", "banner expires")
	_race.section_entered.emit("Loop Dynamo")
	await _step()
	_eq(_hud.banner, "LOOP DYNAMO", "section banner")
	_race.section_entered.emit("Loop Dynamo")            # same again: ignored
	_eq(_hud.pending_banners(), 0, "duplicate banner queued")
	_race.lap_completed.emit(_race.karts[2], 2, 40.0)     # somebody else's lap: nothing
	_eq(_hud.pending_banners(), 0, "an AI lap raised a banner")
	_race.lap_completed.emit(_kart, 1, 41.5)
	_race.lap_completed.emit(_kart, 2, 39.75)
	_eq(_hud.pending_banners(), 2, "lap banners queued")
	await _step(int(Hud.BANNER_LIFE_QUEUED / DT) + 2)
	_eq(_hud.banner, "LAP 2   0:41.500", "lap banner")
	await _step(int(Hud.BANNER_LIFE_QUEUED / DT) + 2)
	_eq(_hud.banner, "FINAL LAP", "final lap banner")
	_check(_hud.banner_color == HudDraw.MAGENTA, "final lap banner colour")
	_race.kart_finished.emit(_kart, 2)
	await _step(int(Hud.BANNER_LIFE / DT) + 2)
	_eq(_hud.banner, "FINISH!   2ND", "finish banner")
	_hud.flash_banner("")
	_eq(_hud.pending_banners(), 0, "an empty banner was queued")
	await _step(int(Hud.BANNER_LIFE / DT) + 5)
	# a banner given a minimum life keeps it although another one waits behind it (the drift
	# hint at the first bend), and the one behind it follows
	_hud.flash_banner("HOLD ME", HudDraw.LIME, Hud.BANNER_LIFE)
	_hud.flash_banner("THEN ME")
	await _step(int(Hud.BANNER_LIFE_QUEUED / DT) + 10)
	_eq(_hud.banner, "HOLD ME", "a banner with a minimum life was cut short by the one queued behind it")
	await _step(int((Hud.BANNER_LIFE - Hud.BANNER_LIFE_QUEUED) / DT) + 4)
	_eq(_hud.banner, "THEN ME", "the banner queued behind a held one")
	_hud.retire_banner("THEN")
	await _step(int(0.3 / DT) + 2)
	_eq(_hud.banner, "", "retire_banner() did not take the banner down")


func _test_results() -> void:
	_race.state = State.FINISHED
	_kart.finished = true
	await _step(20)
	_check(_hud.is_racing_hud_visible(), "gauges should stay up until the results are shown")
	var rows := Fakes.make_results()
	_hud.show_results(rows)
	rows[0]["name"] = "CHANGED"                          # the HUD keeps its own copy
	await _step(90)
	_check(_hud.is_results_visible() and _hud.results_a > 0.99, "results not shown")
	_check(not _hud.is_racing_hud_visible() and _hud.hud_a < 0.01, "gauges visible behind the results")
	_eq(_hud.results_rows.size(), 6, "result rows")
	_eq(str(_hud.results_rows[0]["name"]), "OHM", "results were not copied")
	_hud.show_results([{"place": 1, "name": "SOLO", "time": -1.0, "best_lap": -1.0, "is_player": false, "color": Color.WHITE}])
	await _step(20)
	_hud.show_results([])
	await _step(20)
	_hud.hide_results()
	await _step(30)
	_check(not _hud.is_results_visible() and _hud.results_a < 0.01, "hide_results() did not hide the table")
	_race.state = State.RACING
	_kart.finished = false
	await _step(20)


func _test_pause() -> void:
	_hud.popup_charge(0)
	await _step(5)
	var popup_t := float(_hud.popups[0].t)
	var clock := _hud.time
	_hud.show_pause(true)
	await _step(30)
	_check(_hud.is_pause_visible() and _hud.pause_a > 0.99, "pause card not shown")
	_check(is_equal_approx(float(_hud.popups[0].t), popup_t), "gameplay animations keep running while paused")
	_check(_hud.time > clock + 0.4, "the UI clock stopped while paused")
	_hud.show_pause(false)
	await _step(20)
	_check(not _hud.is_pause_visible() and _hud.pause_a < 0.01, "show_pause(false) did not hide the card")
	_race.paused = true                                  # the card also follows race.paused
	await _step(20)
	_check(_hud.is_pause_visible() and _hud.pause_a > 0.99, "pause card does not follow race.paused")
	_race.paused = false
	await _step(20)
	_check(not _hud.is_pause_visible(), "pause card stuck")


## Everything at once at 1280x720, the 3456x2234 display, ultrawide and the project default.
func _test_sizes() -> void:
	_kart.drift_dir = 1
	_kart.drift_stage = 2
	_kart.drift_level = 2.4
	_kart.overdrive_charge = 1.0
	_kart.boost_time = 0.8
	_hud.popup_charge(1)
	_hud.flash_banner("SIZE CHECK", HudDraw.LIME)
	_hud.show_results(Fakes.make_results())
	_hud.show_pause(true)
	_hud.show_title(true)
	var want := {
		Vector2i(1280, 720): [Vector2(1600, 900), 1544.0],
		Vector2i(3456, 2234): [Vector2(1600, 2234.0 / (3456.0 / 1600.0)), 1544.0],
		Vector2i(2560, 1080): [Vector2(900.0 * 2560.0 / 1080.0, 900), 1744.0],
		Vector2i(1600, 900): [Vector2(1600, 900), 1544.0],
	}
	for size: Vector2i in want:
		root.size = size
		await _step(6)
		_hud.show_title(false)                           # the gauges only redraw while visible
		_hud.hide_results()
		await _step(40)
		var units := _hud.canvas_units()
		var expect: Vector2 = want[size][0]
		var safe := _hud.safe_rect()
		_check(units.distance_to(expect) < 3.0, "%s: canvas is %s units, want %s" % [size, units, expect])
		_check(units.x >= 1599.0 and units.y >= 899.0, "%s: canvas smaller than 1600 x 900 units" % size)
		_check(absf(safe.size.x - float(want[size][1])) < 2.0, "%s: safe width %.0f, want %.0f" % [size, safe.size.x, float(want[size][1])])
		_check(safe.position.x >= 27.9 and safe.end.x <= units.x - 27.9 and safe.end.y <= units.y - 27.9, "%s: safe rect %s leaves the canvas" % [size, safe])
		_check(safe.size.x / (safe.size.y + 56.0) <= 2.0, "%s: gauges spread wider than 2:1" % size)
		_hud.show_title(true)
		_hud.show_results(Fakes.make_results())
	_hud.show_title(false)
	_hud.hide_results()
	_hud.show_pause(false)
	_kart.drift_dir = 0
	_kart.boost_time = 0.0
	await _step(10)


# The gauges are painted in parts, and a part only when its picture has changed: the
# plates, the minimap's track and the dial face once, the rest while it moves. (Every
# gauge used to be repainted every frame: 1.6 ms of a 8.3 ms frame at 120 Hz.) The
# title card keeps its still layer too.
func _test_parts() -> void:
	_hud.show_title(false)
	_hud.hide_results()
	_hud.show_pause(false)
	_race.state = State.RACING
	_kart.drift_dir = 0
	_kart.drift_stage = 0
	_kart.boost_time = 0.0
	_kart.overdrive_active = false
	_kart.overdrive_charge = 0.3
	_kart.respawning = false
	await _step(150)                                    # every animation has run out
	var gauges: HudLayer = _hud.get("_gauges")
	var counts: Dictionary = gauges.get("redraws")
	var before := counts.duplicate()
	var draws0 := _hud.frames_drawn
	var n := 120
	for i in n:
		_race.race_time += DT
		_kart.speed = 30.0 + 5.0 * sin(i * 0.2)
		_kart.s = _track.wrap_s(_kart.s + _kart.speed * DT)
		await _step()
	var d: Dictionary = {}
	for p: StringName in counts:
		d[p] = int(counts[p]) - int(before.get(p, 0))
	print("ui_hud: %d steady racing frames repainted the parts %s" % [n, str(d)])
	for p: StringName in [&"position", &"clock", &"map_track", &"dial_face", &"overdrive", &"drift", &"popups", &"edge_fx"]:
		_check(int(d.get(p, 0)) == 0, "part '%s' was repainted %d times in %d frames in which it did not change" % [p, int(d.get(p, 0)), n])
	for p: StringName in [&"clock_time", &"map_dots"]:
		_check(int(d.get(p, 0)) >= n - 2, "part '%s' was repainted only %d times in %d frames in which it changed" % [p, int(d.get(p, 0)), n])
	# (the reading is in steps of 0.2 km/h: where the speed turns round it stands still for a frame or two)
	_check(int(d.get(&"dial_live", 0)) >= n * 3 / 4, "the dial was repainted only %d times in %d frames of changing speed" % [int(d.get(&"dial_live", 0)), n])
	_check(_hud.frames_drawn - draws0 <= n * 4, "%d painter draws in %d steady frames (3 parts change per frame)" % [_hud.frames_drawn - draws0, n])
	# a change repaints exactly the part it belongs to
	before = counts.duplicate()
	_kart.rank = 2 if _kart.rank != 2 else 3
	_kart.overdrive_charge = 0.45
	await _step(2)
	_check(int(counts[&"position"]) > int(before[&"position"]), "a new rank did not repaint the position plate")
	_check(int(counts[&"overdrive"]) > int(before[&"overdrive"]), "a new charge did not repaint the Overdrive gauge")
	_check(int(counts[&"dial_face"]) == int(before[&"dial_face"]) and int(counts[&"map_track"]) == int(before[&"map_track"]),
			"a new rank repainted the dial face or the minimap's track")
	await _step(120)

	# title card: the still layer once, the live layer every frame; a change of device repaints it
	_hud.show_title(true)
	await _step(40)
	var title: HudLayer = (_hud.get("_cards") as Array)[0]
	var live: Node = title.get_node_or_null("Live")
	_check(live != null, "the title card has no live layer")
	var counter := [0, 0]
	title.draw.connect(func() -> void: counter[0] += 1)
	if live != null:
		(live as CanvasItem).draw.connect(func() -> void: counter[1] += 1)
	for _i in 30:
		await _step(3)                                  # three advances, one rendered frame
	print("ui_hud: 30 title frames repainted the still layer %d times and the live layer %d times" % [counter[0], counter[1]])
	_check(counter[0] == 0, "the still layer of the title card was repainted %d times in 30 frames" % counter[0])
	_check(counter[1] >= 25, "the live layer of the title card was repainted only %d times in 30 frames" % counter[1])
	_hud.pad_mode = not _hud.pad_mode
	_hud.drift_key = "RB" if _hud.pad_mode else "SPACE"
	for _i in 3:
		await _step(3)
	_check(counter[0] >= 1, "switching the input device did not repaint the title card's controls")
	# so does another track, and so does the selector coming (a second track to choose
	# from): its arrows are on the live layer, its buttons in the hint line of the still one
	var painted: int = counter[0]
	_hud.track_title = "Demo Loop"
	for _i in 3:
		await _step(3)
	_check(counter[0] == painted + 1, "a new track title repainted the title card's still layer %d times, once expected" % (counter[0] - painted))
	painted = counter[0]
	_hud.track_count = 2
	for _i in 3:
		await _step(3)
	_check(counter[0] == painted + 1, "a second track to choose from repainted the title card's still layer %d times, once expected" % (counter[0] - painted))
	painted = counter[0]
	_hud.pad_mode = not _hud.pad_mode                   # the selector with the other device's buttons
	for _i in 10:
		await _step(3)
	_check(counter[0] == painted + 1, "the title card with the selector: %d repaints of the still layer in 10 frames after a change of device" % (counter[0] - painted))
	_hud.track_title = "Coilspire Circuit"
	_hud.track_count = 1
	_hud.pad_mode = false
	_hud.drift_key = "SPACE"
	_hud.show_title(false)
	await _step(40)


# --- a track that forks (DESIGN.md section 12) ---------------------------------------

const KART_DT := 1.0 / 120.0          # the game's physics step


## A fork as Hud reads it, by name: the lap through the other branch, and where that
## branch leaves the common road and is back on it, in that lap's metres.
class StubFork extends RefCounted:
	var alt: TrackPath
	var split_s: float = 0.0
	var merge_alt: float = 0.0


## What a real kart's dot on the minimap does over a drive: before() and after() go
## around every Kart.tick().
class DotWatch extends RefCounted:
	var hud: Hud
	var scale: float = 1.0           # map units per metre (the most: the map's view shortens some directions)
	var step: float = 0.0            # the most the dot moved in a tick, map units
	var excess: float = 0.0          # the most it moved further than the kart itself did, metres
	var off: float = 0.0             # the furthest it was from the kart's own place while the kart was on the road, map units
	var changes: int = 0             # changes of lap
	var respawns: int = 0
	var ticks: int = 0
	var _dot: Vector2
	var _pos: Vector3
	var _lap: TrackPath

	func watch(k: Kart) -> void:
		k.respawned.connect(func() -> void: respawns += 1)

	func before(k: Kart) -> void:
		_dot = hud.map_kart(k)
		_pos = k.pos
		_lap = k.track

	func after(k: Kart) -> void:
		var dot := hud.map_kart(k)
		var moved := dot.distance_to(_dot)
		ticks += 1
		step = maxf(step, moved)
		excess = maxf(excess, moved / scale - k.pos.distance_to(_pos))
		if k.grounded:
			off = maxf(off, dot.distance_to(hud.map_point(k.pos)))
		if k.track != _lap:
			changes += 1


# Distance from a point of the map to the nearest point of one of its lines.
func _off_line(p: Vector2, line: PackedVector2Array) -> float:
	var best := INF
	for q in line:
		best = minf(best, p.distance_to(q))
	return best


# The map, branches and all, is inside the unit square, fills it and is centred in it.
func _check_map_box(what: String) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in _hud.map_pts:
		lo = lo.min(p)
		hi = hi.max(p)
	for line in _hud.map_branches:
		for p in line:
			lo = lo.min(p)
			hi = hi.max(p)
	_check(lo.x >= -0.501 and lo.y >= -0.501 and hi.x <= 0.501 and hi.y <= 0.501, "%s: the minimap leaves the unit square: %s .. %s" % [what, lo, hi])
	_check(maxf(hi.x - lo.x, hi.y - lo.y) > 0.99, "%s: the minimap does not fill its box" % what)
	_check(absf(lo.x + hi.x) < 0.01 and absf(lo.y + hi.y) < 0.01, "%s: the minimap is not centred" % what)


# Another TrackPath with the same road as `src`, and so with the same minimap.
func _copy_track(src: TrackPath) -> TrackPath:
	var dst := TrackPath.new()
	for p: Dictionary in src.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			dst.set(p["name"], src.get(p["name"]))
	return dst


# A real kart at (s0, x0) of a lap, going along it at v0.
func _real_kart(track: TrackPath, s0: float, x0: float, v0: float) -> Kart:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(track, s0, x0)
	k.vel = k.heading * v0
	return k


# The stick that takes a kart to lane x of the lap it is on: toward the lane, along the
# road, with the bend fed forward (as tests/test_kart_fork.gd steers).
func _steer_to(k: Kart, lane: float) -> float:
	var fr := k.track.frame_at(k.s)
	var nose := atan2(k.heading.dot(fr.basis.x), k.heading.dot(-fr.basis.z))
	var v := absf(k.speed)
	var want := atan2(lane - k.x, clampf(v * 0.45, 8.0, 24.0))
	var bend := -k.track.curv_yaw_at(k.s + v * 0.2)
	return clampf((3.0 * (want - nose) + bend * v) / maxf(k.tuning.steer_rate_at(v), 0.1), -1.0, 1.0)


## The map of a track that forks: the other branch is a line of its own from the split
## to the merge, in the lap's view and square. And the height shading has a least span.
func _test_fork_map() -> void:
	# the fork-less track bound until now: no branches, and its 76 m of height still
	# run from the dimmest to the brightest
	_plain_pts = _hud.map_pts.duplicate()
	_check(_hud.map_branches.is_empty() and _hud.map_branch_cols.is_empty(), "a track without forks has %d branches on its map" % _hud.map_branches.size())
	var dim := 1.0
	var bright := 0.0
	for c in _hud.map_cols:
		dim = minf(dim, c.a)
		bright = maxf(bright, c.a)
	_check(dim < 0.51 and bright > 0.99, "a track with hills is drawn from alpha %.2f to %.2f, want 0.5 to 1" % [dim, bright])

	var main := DemoFork.build()
	var fork := DemoFork.fork()
	_fork_race = Fakes.make_race(main, true)
	_fork_race.state = State.RACING
	_hud.bind(_fork_race, _fork_race.player, main)
	_check(_hud.map_pts.size() > 100 and _hud.map_pts.size() <= Hud.MAP_POINTS + 2, "fork: the lap has %d points on the minimap" % _hud.map_pts.size())
	_eq(_hud.map_cols.size(), _hud.map_pts.size(), "fork: the lap's colours")
	_eq(_hud.map_start.size(), 2, "fork: start line")
	_eq(_hud.map_branches.size(), 1, "fork: branches on the minimap")
	_eq(_hud.map_branch_cols.size(), _hud.map_branches.size(), "fork: lists of branch colours")
	if _hud.map_branches.size() != 1 or _hud.map_branch_cols.size() != 1:
		return
	var branch := _hud.map_branches[0]
	var cols := _hud.map_branch_cols[0]
	_check(branch.size() > 20, "fork: the branch has only %d points" % branch.size())
	_eq(cols.size(), branch.size(), "fork: the branch's colours")
	_check_map_box("fork")
	# sampled with the lap's step: as many points to the metre
	var lap_rate := (_hud.map_pts.size() - 1) / main.length
	var branch_rate := (branch.size() - 1) / (fork.merge_alt - fork.split_s)
	_check(absf(branch_rate / lap_rate - 1.0) < 0.1, "fork: the branch has %.3f points to the metre, the lap %.3f" % [branch_rate, lap_rate])
	# it leaves the lap's line at the split and is back on it at the merge...
	var last := branch.size() - 1
	var ends := maxf(_off_line(branch[0], _hud.map_pts), _off_line(branch[last], _hud.map_pts))
	_check(ends < 0.02, "fork: the branch begins or ends %.4f map units off the lap's line" % ends)
	var places := maxf(branch[0].distance_to(_hud.map_point(main.pos_at(fork.split_s))), branch[last].distance_to(_hud.map_point(main.pos_at(fork.merge_main))))
	_check(places < 0.005, "fork: the branch begins or ends %.4f map units from the split or the merge" % places)
	# ...and is another road in between
	var apart := 0.0
	for p in branch:
		apart = maxf(apart, _off_line(p, _hud.map_pts))
	_check(apart > 0.05, "fork: the branch is never more than %.3f map units from the lap's own line" % apart)
	# the lap is flat: one tone. The branch climbs 7.5 m: it starts in the lap's
	# brightness, brightens on the way up, and its gap is in the gap colour
	var gap_col := Color(HudDraw.MAGENTA.r, HudDraw.MAGENTA.g, HudDraw.MAGENTA.b, 0.55)
	var tones := {}
	for c in _hud.map_cols:
		tones[c] = true
	_eq(tones.size(), 1, "fork: tones of a flat lap")
	var gap_points := 0
	var top := 0.0
	for c in cols:
		if c == gap_col:
			gap_points += 1
		else:
			top = maxf(top, c.a)
	_check(gap_points >= 2 and gap_points <= 5, "fork: %d points of the branch are in the gap colour (the gap is 11 m, a point every 3 m)" % gap_points)
	_check(absf(cols[0].a - _hud.map_cols[0].a) < 0.01 and top > 0.9, "fork: the branch goes from alpha %.2f to %.2f, want the lap's %.2f to nearly 1" % [cols[0].a, top, _hud.map_cols[0].a])
	print("ui_hud: DemoFork's minimap has %d points for the lap and %d for the branch, which is up to %.3f map units from the lap and joins it within %.4f" % [
			_hud.map_pts.size(), branch.size(), apart, ends])

	# a street that is level to a few centimetres is one tone too: its heights are not
	# spread from the dimmest to the brightest
	var street := _copy_track(main)
	street.forks = []
	var pos := main.pos.duplicate()
	for i in pos.size():
		var p := pos[i]
		p.y += 0.02 * sin(i * 0.37)
		pos[i] = p
	street.pos = pos
	_hud.bind(_fork_race, _fork_race.player, street)
	dim = 1.0
	bright = 0.0
	for c in _hud.map_cols:
		dim = minf(dim, c.a)
		bright = maxf(bright, c.a)
	_check(dim > 0.499 and bright < 0.51, "a street with 4 cm between its lowest and highest road is drawn from alpha %.3f to %.3f, want one tone near 0.5" % [dim, bright])
	_check(_hud.map_branches.is_empty(), "the same road without its fork still has a branch on the map")

	# a branch that runs on from the far end of the lap, outside the lap's own box and
	# above its highest road, is inside the map's square all the same and is the
	# brightest road on it
	var b := TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(0.0, 50.0, -300.0)), 1.0, 8.0)
	b.straight(200.0)
	var spur := StubFork.new()
	spur.alt = b.build(false)
	spur.merge_alt = spur.alt.length
	var hills := _copy_track(_track)
	hills.forks = [spur]
	_hud.bind(_fork_race, _fork_race.player, hills)
	_eq(_hud.map_branches.size(), 1, "a branch outside the lap's box: branches on the minimap")
	_check_map_box("a branch outside the lap's box")
	if _hud.map_branch_cols.size() == 1:
		dim = 1.0
		for c in _hud.map_branch_cols[0]:
			dim = minf(dim, c.a)
		bright = 0.0
		for c in _hud.map_cols:
			bright = maxf(bright, c.a)
		_check(dim > 0.99 and bright < 0.95, "a branch above the lap's highest road is drawn at alpha %.2f and the lap up to %.2f, want 1 and less" % [dim, bright])
	_hud.bind(_fork_race, _fork_race.player, main)


## Kart dots on a track that forks: each on the lap its kart is on, and over the seam
## between the two laps without a jump.
func _test_fork_karts() -> void:
	if _hud.map_branches.size() != 1:
		return
	var main := DemoFork.build()
	var fork := DemoFork.fork()
	var alt := fork.alt
	var branch := _hud.map_branches[0]
	var k := _fork_race.player as Fakes.FakeLapKart
	k.x = 0.0
	var worst_alt := 0.0
	var worst_main := 0.0
	var mixed := 0
	var on_main := Vector2.ZERO
	for i in 20:
		var along := (i + 0.5) / 20.0
		k.track = alt
		k.s = lerpf(fork.split_s, fork.merge_alt, along)
		var on_alt := _hud.map_kart(k)
		worst_alt = maxf(worst_alt, _off_line(on_alt, branch))
		k.track = main
		k.s = lerpf(fork.split_s, fork.merge_main, along)
		on_main = _hud.map_kart(k)
		worst_main = maxf(worst_main, _off_line(on_main, _hud.map_pts))
		# in the middle of the fork the roads are apart: each dot on its own line, clear of the other
		if i >= 5 and i < 15 and (_off_line(on_alt, _hud.map_pts) < 0.03 or _off_line(on_main, branch) < 0.03):
			mixed += 1
	_check(worst_alt < 0.012, "fork: a kart on the alt lap is %.4f map units off the branch's line" % worst_alt)
	_check(worst_main < 0.012, "fork: a kart on the main branch is %.4f map units off the lap's line" % worst_main)
	_eq(mixed, 0, "fork: places in the middle of the fork where a dot is on the other branch's line")
	# a kart that does not say which lap it is on is on the track Hud was bound to
	var plain := Fakes.FakeKart.new()
	plain.s = k.s
	k.track = null
	_check(_hud.map_kart(plain).distance_to(on_main) < 1.0e-6 and _hud.map_kart(k).distance_to(on_main) < 1.0e-6,
			"fork: a kart without a track of its own is not placed on the bound track")
	# the seam: where the two roads overlap a kart is on one lap or the other by a
	# hand's width, and the same place counted on either lap is the same dot
	var seam := 0.0
	for zone: Array in [[fork.split_s, fork.gore_main], [fork.join_main, fork.merge_main]]:
		for i in 10:
			var s := lerpf(zone[0], zone[1], (i + 0.5) / 10.0)
			k.track = main
			k.s = s
			k.x = 3.0 * fork.side
			var as_main := _hud.map_kart(k)
			var there := alt.project(main.to_world(k.s, k.x, 0.0), fork.to_alt(s))
			k.track = alt
			k.s = there.x
			k.x = there.y
			seam = maxf(seam, as_main.distance_to(_hud.map_kart(k)))
	_check(seam < 0.001, "fork: the same place counted on the main lap and on the alt lap is %.5f map units apart on the map" % seam)

	# a real kart down the alt side of the trunk at top speed: onto the alt lap at the
	# split, over the gap, back onto the main lap at the merge
	var through := _real_kart(main, fork.split_s - 80.0, 4.0 * fork.side, 40.0)
	var w := DotWatch.new()
	w.hud = _hud
	w.scale = float(_hud.get("_map_scale"))
	w.watch(through)
	while not (through.fork == null and through.s > fork.merge_main + 30.0) and w.ticks < 1500:
		var lane := 0.0
		if through.fork == null and through.s < fork.gore_main:
			lane = 4.0 * fork.side
		elif through.fork != null and through.s < fork.gore_alt:
			lane = 3.0 * fork.side
		through.in_throttle = 1.0
		through.in_steer = _steer_to(through, lane) if through.grounded else 0.0
		w.before(through)
		through.tick(KART_DT)
		w.after(through)
	_check(w.changes == 2 and w.respawns == 0 and through.fork == null and through.s > fork.merge_main + 30.0,
			"fork: the kart should take the alt branch and come back (%d changes of lap, %d respawns, s=%.0f after %d ticks)" % [w.changes, w.respawns, through.s, w.ticks])
	_check(w.step < 0.012, "fork: the dot of a kart through the alt branch moved %.4f map units in one tick" % w.step)
	_check(w.excess < 0.05, "fork: the dot of a kart through the alt branch moved %.3f m further in a tick than the kart did" % w.excess)
	_check(w.off < 0.001, "fork: the dot of a kart on the road was %.5f map units from the kart" % w.off)
	through.free()
	# and a slow one that weaves across the line between the two roads on the way to
	# the gore: whichever lap it is on, it steers for the other road
	var weaver := _real_kart(main, fork.split_s - 30.0, 0.0, 6.0)
	var v := DotWatch.new()
	v.hud = _hud
	v.scale = w.scale
	v.watch(weaver)
	while weaver.lap_s < fork.gore_main + 25.0 and v.ticks < 3000:
		var lane := 0.0
		if weaver.lap_s < fork.gore_main - 3.0:
			lane = 9.0 * fork.side * (1.0 if weaver.fork == null else -1.0)
		weaver.in_throttle = 6.0 / weaver.tuning.top_speed
		weaver.in_steer = _steer_to(weaver, lane) if weaver.grounded else 0.0
		v.before(weaver)
		weaver.tick(KART_DT)
		v.after(weaver)
	_check(v.changes >= 3 and v.respawns == 0, "fork: the weaving kart should cross the line between the roads several times (%d changes of lap, %d respawns)" % [v.changes, v.respawns])
	_check(v.step < 0.012, "fork: the dot of a kart weaving across the seam moved %.4f map units in one tick" % v.step)
	_check(v.excess < 0.05, "fork: the dot of a kart weaving across the seam moved %.3f m further in a tick than the kart did" % v.excess)
	_check(v.off < 0.001, "fork: the dot of a weaving kart on the road was %.5f map units from the kart" % v.off)
	weaver.free()
	print("ui_hud: dots on DemoFork are within %.4f (alt lap) and %.4f (main branch) map units of their line; the same place on either lap is %.6f apart; a real kart's dot moved at most %.4f map units a tick through the alt branch (%d changes of lap, %.4f m further than the kart, %.6f from it) and %.4f weaving over the split (%d changes, %.4f m, %.6f)" % [
			worst_alt, worst_main, seam, w.step, w.changes, w.excess, w.off, v.step, v.changes, v.excess, v.off])
	k.track = main
	k.s = 0.0
	k.x = 3.0


## The map's track is painted once for a track, its branches included, and the dots
## every frame, on a track that forks as on any other.
func _test_fork_parts() -> void:
	var main := DemoFork.build()
	var fork := DemoFork.fork()
	var gauges: HudLayer = _hud.get("_gauges")
	var counts: Dictionary = gauges.get("redraws")
	_hud.bind(_race, _kart, _track)
	await _step(6)
	var painted := int(counts.get(&"map_track", 0))
	_hud.bind(_fork_race, _fork_race.player, main)
	await _step(6)
	_eq(int(counts[&"map_track"]) - painted, 1, "repaints of the map's track for a track that forks")
	# karts on both branches, moving: the track is not painted again, the dots every frame
	for i in _fork_race.karts.size():
		var k: Fakes.FakeLapKart = _fork_race.karts[i]
		k.track = fork.alt if i % 2 == 1 else main
		k.s = fork.split_s + 20.0 * i
	var before := counts.duplicate()
	var n := 60
	for _i in n:
		for k: Fakes.FakeLapKart in _fork_race.karts:
			k.s = k.track.wrap_s(k.s + 30.0 * DT)
		await _step()
	_eq(int(counts[&"map_track"]) - int(before[&"map_track"]), 0, "repaints of the map's track in %d frames of karts on both branches" % n)
	_check(int(counts[&"map_dots"]) - int(before[&"map_dots"]) >= n - 2, "the map's dots were repainted only %d times in %d frames" % [int(counts[&"map_dots"]) - int(before[&"map_dots"]), n])

	# the same lap without a fork, then with one whose branch runs along the lap itself:
	# nothing but the branch tells the two maps apart, and the track is repainted for it
	var twin := _copy_track(_track)
	_hud.bind(_race, _kart, twin)
	await _step(6)
	_check(_hud.map_pts == _plain_pts and _hud.map_branches.is_empty(), "a track without forks bound after one with: %d points (%d before), %d branches" % [
			_hud.map_pts.size(), _plain_pts.size(), _hud.map_branches.size()])
	painted = int(counts[&"map_track"])
	var along_lap := StubFork.new()
	along_lap.alt = twin
	along_lap.split_s = 120.5 * twin.ds
	along_lap.merge_alt = 221.5 * twin.ds
	var forked := _copy_track(_track)
	forked.forks = [along_lap]
	_hud.bind(_race, _kart, forked)
	await _step(6)
	_check(_hud.map_pts == _plain_pts and _hud.map_branches.size() == 1, "a branch along the lap itself: the lap's line should not change (%d points, %d before) and there should be one branch (%d)" % [
			_hud.map_pts.size(), _plain_pts.size(), _hud.map_branches.size()])
	_eq(int(counts[&"map_track"]) - painted, 1, "repaints of the map's track when only a branch is new")
	# things in `forks` that are not forks, or have no branch to show, draw nothing
	painted = int(counts[&"map_track"])
	var no_range := StubFork.new()
	no_range.alt = twin
	var odd := _copy_track(_track)
	odd.forks = [null, 7, RefCounted.new(), StubFork.new(), no_range]
	_hud.bind(_race, _kart, odd)
	await _step(6)
	_check(_hud.map_pts == _plain_pts and _hud.map_branches.is_empty(), "a `forks` list without a fork in it gave %d branches" % _hud.map_branches.size())
	_eq(int(counts[&"map_track"]) - painted, 1, "repaints of the map's track when its only branch is gone")
	# and a track with the picture that is already there is not painted again
	painted = int(counts[&"map_track"])
	_hud.bind(_race, _kart, _track)
	await _step(6)
	_eq(int(counts[&"map_track"]) - painted, 0, "repaints of the map's track for the same picture")


## Neo Taipei: the map fills its box, both branches of the Night Market are on it, and
## a kart on either is on its own line.
func _test_city_map() -> void:
	var city: TrackPath = Level.make_track(LevelCatalog.NEO_TAIPEI)
	_eq(city.forks.size(), 1, "Neo Taipei: forks")
	if city.forks.size() != 1:
		return
	var fork: TrackFork = city.forks[0]
	var race := Fakes.make_race(city, true)
	race.state = State.RACING
	_hud.bind(race, race.player, city)
	await _step(6)
	_check(_hud.map_pts.size() > 100 and _hud.map_pts.size() <= Hud.MAP_POINTS + 2, "Neo Taipei: the lap has %d points on the minimap" % _hud.map_pts.size())
	_eq(_hud.map_branches.size(), 1, "Neo Taipei: branches on the minimap")
	if _hud.map_branches.size() == 1:
		var branch := _hud.map_branches[0]
		_check(branch.size() > 20, "Neo Taipei: the branch has only %d points" % branch.size())
		_check_map_box("Neo Taipei")
		var ends := maxf(_off_line(branch[0], _hud.map_pts), _off_line(branch[branch.size() - 1], _hud.map_pts))
		_check(ends < 0.02, "Neo Taipei: the branch begins or ends %.4f map units off the lap's line" % ends)
		var gap_col := Color(HudDraw.MAGENTA.r, HudDraw.MAGENTA.g, HudDraw.MAGENTA.b, 0.55)
		_check(_hud.map_branch_cols[0].has(gap_col), "Neo Taipei: the skyway's gap is not on the map")
		# Market Street and the Lantern Skyway: a kart on each, at the same way through
		# the fork, are two dots, each on its own line
		var k := race.player as Fakes.FakeLapKart
		k.x = 0.0
		var worst_alt := 0.0
		var worst_main := 0.0
		var closest := INF
		for i in 20:
			var along := (i + 0.5) / 20.0
			k.track = fork.alt
			k.s = lerpf(fork.split_s, fork.merge_alt, along)
			var on_alt := _hud.map_kart(k)
			worst_alt = maxf(worst_alt, _off_line(on_alt, branch))
			k.track = city
			k.s = lerpf(fork.split_s, fork.merge_main, along)
			var on_main := _hud.map_kart(k)
			worst_main = maxf(worst_main, _off_line(on_main, _hud.map_pts))
			if i >= 5 and i < 15:
				closest = minf(closest, on_alt.distance_to(on_main))
		_check(worst_alt < 0.012, "Neo Taipei: a kart on the skyway is %.4f map units off the branch's line" % worst_alt)
		_check(worst_main < 0.012, "Neo Taipei: a kart on Market Street is %.4f map units off the lap's line" % worst_main)
		_check(closest > 0.02, "Neo Taipei: karts on the two branches are only %.4f map units apart on the map in the middle of the fork" % closest)
		print("ui_hud: Neo Taipei's minimap has %d points for the lap and %d for the skyway; dots are within %.4f (skyway) and %.4f (Market Street) of their line, and the branches %.3f map units (%.1f px of the 188) apart or more in the middle of the fork" % [
				_hud.map_pts.size(), branch.size(), worst_alt, worst_main, closest, closest * 188.0])
	# back to the track without a fork: its map as it was, no branch left over
	_hud.bind(_race, _kart, _track)
	await _step(5)
	_check(_hud.map_pts == _plain_pts and _hud.map_branches.is_empty() and _hud.map_branch_cols.is_empty(),
			"back on the track without forks: %d points (%d before), %d branches" % [_hud.map_pts.size(), _plain_pts.size(), _hud.map_branches.size()])


## A lap with two forks: a branch for each, in the order of `forks`, each with its own
## colours, both inside the map's square, and a kart on either one on its own line. And
## karts that carry a lap, on a HUD that has no track: no map, nothing to place them on.
func _test_two_forks() -> void:
	var main := DemoFork.build()
	var fork := DemoFork.fork()
	# the second branch: a road of its own beside the lap, outside the lap's box
	var b := TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(140.0, 3.0, -60.0)), 1.0, 8.0)
	b.straight(90.0)
	var spur := StubFork.new()
	spur.alt = b.build(false)
	spur.merge_alt = spur.alt.length
	var both := _copy_track(main)
	both.forks = [fork, spur]
	var gauges: HudLayer = _hud.get("_gauges")
	var counts: Dictionary = gauges.get("redraws")
	_hud.bind(_fork_race, _fork_race.player, main)
	await _step(6)
	var painted := int(counts[&"map_track"])
	_hud.bind(_fork_race, _fork_race.player, both)
	await _step(6)
	_eq(int(counts[&"map_track"]) - painted, 1, "two forks: repaints of the map's track")
	_eq(_hud.map_branches.size(), 2, "two forks: branches on the minimap")
	_eq(_hud.map_branch_cols.size(), 2, "two forks: lists of branch colours")
	if _hud.map_branches.size() == 2 and _hud.map_branch_cols.size() == 2:
		for i in 2:
			_check(_hud.map_branches[i].size() > 20, "two forks: branch %d has only %d points" % [i, _hud.map_branches[i].size()])
			_eq(_hud.map_branch_cols[i].size(), _hud.map_branches[i].size(), "two forks: colours of branch %d" % i)
		_check_map_box("two forks")
		# each kart on the line of the branch it is on, clear of the other branch's
		var k := _fork_race.player as Fakes.FakeLapKart
		k.x = 0.0
		var laps: Array[TrackPath] = [fork.alt, spur.alt]
		var from: Array[float] = [fork.split_s, 0.0]
		var to: Array[float] = [fork.merge_alt, spur.merge_alt]
		var worst := 0.0
		var nearest_other := INF
		for i in 2:
			k.track = laps[i]
			for j in 10:
				k.s = lerpf(from[i], to[i], (j + 0.5) / 10.0)
				var dot := _hud.map_kart(k)
				worst = maxf(worst, _off_line(dot, _hud.map_branches[i]))
				if j >= 3 and j < 7:
					nearest_other = minf(nearest_other, _off_line(dot, _hud.map_branches[1 - i]))
		_check(worst < 0.012, "two forks: a kart on a branch is %.4f map units off that branch's line" % worst)
		_check(nearest_other > 0.03, "two forks: a kart in the middle of one branch is %.4f map units from the other branch's line" % nearest_other)
		# karts on the lap and on both branches: the dots are painted, the track is not painted again
		for i in _fork_race.karts.size():
			var rival: Fakes.FakeLapKart = _fork_race.karts[i]
			rival.track = [main, fork.alt, spur.alt][i % 3]
			rival.s = [40.0 * i, fork.split_s + 30.0 + 10.0 * i, 10.0 * i][i % 3]
		painted = int(counts[&"map_track"])
		await _step(12)
		_eq(int(counts[&"map_track"]) - painted, 0, "two forks: repaints of the map's track in 12 frames of karts on the lap and both branches")
		print("ui_hud: two forks give branches of %d and %d points; dots on them are within %.4f map units of their own line and %.3f or more from the other's" % [
				_hud.map_branches[0].size(), _hud.map_branches[1].size(), worst, nearest_other])
	# no track: no lines, and karts that carry a lap of their own have nowhere to be
	_hud.bind(_fork_race, _fork_race.player, null)
	await _step(6)
	_check(_hud.map_pts.is_empty() and _hud.map_branches.is_empty() and _hud.map_branch_cols.is_empty(), "no track: %d points and %d branches on the minimap" % [
			_hud.map_pts.size(), _hud.map_branches.size()])
	for rival: Fakes.FakeLapKart in _fork_race.karts:
		_check(_hud.map_kart(rival) == Vector2.ZERO, "no track: a kart with a lap of its own is at %s on the map" % _hud.map_kart(rival))
	for rival: Fakes.FakeLapKart in _fork_race.karts:
		rival.track = main
		rival.s = 0.0
	_hud.bind(_race, _kart, _track)
	await _step(5)


## Coilspire, the lap the game opens on: no fork, so no branch, as many points as its
## length gives, the whole square, and its 50 m of height from the dimmest tone to the
## brightest (the least span of the height shading is far below that).
func _test_coilspire_map() -> void:
	var coil: TrackPath = Level.make_track(LevelCatalog.COILSPIRE)
	_eq(coil.forks.size(), 0, "Coilspire: forks")
	_hud.bind(_race, _kart, coil)
	await _step(6)
	var step := maxi(1, int(ceil(float(coil.count) / Hud.MAP_POINTS)))
	_eq(_hud.map_pts.size(), int(ceil(float(coil.count) / step)) + 1, "Coilspire: points on the minimap (every %d m and the closing point)" % step)
	_eq(_hud.map_cols.size(), _hud.map_pts.size(), "Coilspire: colours")
	_check(_hud.map_branches.is_empty() and _hud.map_branch_cols.is_empty(), "Coilspire: %d branches on the minimap" % _hud.map_branches.size())
	_check_map_box("Coilspire")
	var lo := INF
	var hi := -INF
	for p in coil.pos:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	_check(hi - lo > 4.0 * Hud.MAP_MIN_SPAN, "Coilspire is %.1f m high: the least span of the height shading (%.1f m) is not far below it" % [hi - lo, Hud.MAP_MIN_SPAN])
	var gap_col := Color(HudDraw.MAGENTA.r, HudDraw.MAGENTA.g, HudDraw.MAGENTA.b, 0.55)
	var dim := 1.0
	var bright := 0.0
	for c in _hud.map_cols:
		if c != gap_col:
			dim = minf(dim, c.a)
			bright = maxf(bright, c.a)
	_check(dim < 0.51 and bright > 0.97, "Coilspire is drawn from alpha %.3f to %.3f, want 0.5 to nearly 1" % [dim, bright])
	_check(_hud.map_cols.has(gap_col), "Coilspire: the Spark Gap is not on the map")
	var worst := 0.0
	_kart.x = 0.0
	for i in 40:
		_kart.s = coil.length * i / 40.0
		worst = maxf(worst, _off_line(_hud.map_kart(_kart), _hud.map_pts))
	_check(worst < 0.012, "Coilspire: a kart dot is %.4f map units off the track line" % worst)
	print("ui_hud: Coilspire's minimap has %d points, alpha %.3f to %.3f over %.1f m of height, dots within %.4f of the line" % [
			_hud.map_pts.size(), dim, bright, hi - lo, worst])
	_kart.s = 0.0
	_hud.bind(_race, _kart, _track)
	await _step(5)


func _test_unbind() -> void:
	# properties that are missing or null must not break the poll
	var bare := RefCounted.new()
	_hud.bind(bare, bare, null)
	await _step(10)
	_check(not _hud.is_racing_hud_visible(), "a race without a state shows gauges")
	_eq(_hud.map_pts.size(), 0, "minimap without a track")
	_hud.bind(_race, _kart, _track)
	await _step(10)
	_check(_hud.is_racing_hud_visible(), "rebinding did not bring the gauges back")
	_hud.bind(null, null, null)
	await _step(10)
	_check(not _hud.is_racing_hud_visible() and _hud.hud_a < 0.99, "unbinding left the gauges up")
