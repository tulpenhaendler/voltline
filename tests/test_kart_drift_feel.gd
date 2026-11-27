extends SceneTree
## The shape of the drift, in numbers. What the owner asked for after driving it: "enter
## into the drift straight and then increase the drift angle over time". Twice the entry
## was too sharp: first the path turned from the first tick (28 degrees in after 0.43 s),
## then the nose snapped to 45 degrees within 0.4 s and the turn bit hardest right at
## the start ("basically a 90 degree action"). A change that brings either back fails
## here. kart/tools/drift_curves.gd prints the same numbers and the whole curves.
##
## A kart on a flat plane at top speed, throttle held. The drift button goes down at
## t = 0 with the stick toward the drift side; from the next tick the stick is held
## fully in, neutral or fully out. "Path" is the direction of travel against its
## direction at the press, positive toward the drift side; "slide" is how far the nose
## points inside the path.
##
##   1  the path does not move during the hop (0.22 s), and the kart lands almost
##      straight: the nose at most 9 degrees in
##   2  stick in: the path is at 0 .. 6 degrees at 0.43 s, 25 .. 40 at 1.0 s, and reaches
##      90 degrees between 1.5 and 2.0 s after the press
##   3  the slide angle builds over time: 12 .. 26 degrees a quarter of a second after
##      the landing, within a degree of its target 0.8 .. 1.4 s after the press, never
##      shrinking on the way, never above the target
##   4  the turn eases in: the path's turn rate keeps rising from the landing until it is
##      steady and never exceeds the steady rate (no bite at the start)
##   5  the path never turns outward and the kart is never carried to the outside of the
##      line it was on, wherever the stick is
##   6  steady nose turn rate within 5 % of drift_yaw x 1.0 / 0.6 / 0.2 (in / neutral / out)
##   7  the direction of travel never jumps (the per-tick change never changes by more
##      than 0.3 degrees from one tick to the next: the release is 0.24), from the press to a second and a
##      half after the release, with the stick let go or still held
##   8  release: the nose does not move, and the slide angle is back at zero 0.5 .. 0.9 s
##      later
##   9  1, 5, 7 and 8 hold at 60 % of top speed and in Overdrive as well

const DT := 1.0 / 120.0
const STICKS: Array = [["in", 1.0], ["neutral", 0.0], ["out", -1.0]]
const RELEASE_AT := 1.5

var _fails: PackedStringArray = PackedStringArray()
var _plane: TrackPath


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


# One run: {t, nose, path, slide (the kart's own state), real (nose minus path), phase,
# dir, out (metres the kart is to the outside of the line it was on at the press)} per
# tick, angles in degrees. The button comes up at `release_s` (never if < 0).
# opts: "after" = the stick after the release, relative to the drift side (default 0: let
# go with the button); "throttle" (default 1: top speed); "overdrive" (62 m/s).
func _run(stick: float, seconds: float, release_s: float, side: int = 1, opts: Dictionary = {}) -> Array:
	var k := Kart.new()
	k.visuals_enabled = false
	k.setup(_plane, 1200.0, 0.0)
	var throttle: float = opts.get("throttle", 1.0)
	k.vel = k.heading * k.tuning.top_speed * throttle
	k.in_throttle = throttle
	if bool(opts.get("overdrive", false)):
		k.overdrive_charge = 1.0
		k.in_overdrive = true
	for _i in 240 if opts.has("overdrive") else 30:
		k.tick(DT)
		if k.overdrive_active:
			k.overdrive_charge = 1.0                   # held full: the whole run is in Overdrive
	var up := k.up_dir
	var prev_nose := k.heading
	var prev_path := k.vel.normalized()
	var out_dir := -prev_path.cross(up) * side
	var p0 := k.pos
	var nose := 0.0
	var path := 0.0
	var rows: Array = []
	var n_release := int(round(release_s * 120.0)) if release_s >= 0.0 else -1
	var after: float = opts.get("after", 0.0)
	for i in int(round(seconds * 120.0)):
		var released := n_release >= 0 and i >= n_release
		k.in_drift = not released
		k.in_steer = after * side if released else (float(side) if i == 0 else stick * side)
		k.tick(DT)
		if k.overdrive_active:
			k.overdrive_charge = 1.0
		var pd := k.vel.normalized()
		nose += rad_to_deg(prev_nose.signed_angle_to(k.heading, -up)) * side
		path += rad_to_deg(prev_path.signed_angle_to(pd, -up)) * side
		prev_nose = k.heading
		prev_path = pd
		rows.append({"t": (i + 1) * DT, "nose": nose, "path": path, "slide": rad_to_deg(k.slide_angle) * side, "real": nose - path,
				"phase": k.drift_phase, "dir": k.drift_dir, "speed": k.vel.length(), "out": (k.pos - p0).dot(out_dir)})
	k.free()
	return rows


# Largest change of the path's per-tick step in a run (the largest jump), degrees.
func _jump(rows: Array) -> Array:
	var worst := 0.0
	var at := 0.0
	var prev_step := 0.0
	for i in rows.size():
		var step := float(rows[i]["path"]) - (float(rows[i - 1]["path"]) if i > 0 else 0.0)
		if absf(step - prev_step) > worst:
			worst = absf(step - prev_step)
			at = float(rows[i]["t"])
		prev_step = step
	return [worst, at]


func _at(rows: Array, t: float, key: String) -> float:
	return float(rows[clampi(int(round(t * 120.0)) - 1, 0, rows.size() - 1)][key])


func _initialize() -> void:
	_plane = TrackBuilder.new(Transform3D.IDENTITY, 1.0, 500.0).straight(3000.0).build(false)
	var tune := KartTuning.new()
	var target := rad_to_deg(tune.drift_slide_target)
	var hop := tune.hop_time
	var held: Dictionary = {}
	var let_go: Dictionary = {}
	for st: Array in STICKS:
		held[st[0]] = _run(float(st[1]), 6.0, -1.0)
		let_go[st[0]] = _run(float(st[1]), RELEASE_AT + 1.5, RELEASE_AT)
	var rows_in: Array = held["in"]

	# ---- 1: straight through the hop, and landing almost straight ------------------------------
	for nm: String in held:
		var worst := 0.0
		for r: Dictionary in held[nm]:
			if float(r["t"]) <= hop + 1.0e-6:
				worst = maxf(worst, absf(float(r["path"])))
		_check(worst < 0.05, "1: stick %s, the path moved %.2f deg before the hop ended (%.2f s)" % [nm, worst, hop])
		var nose_land := _at(held[nm], hop, "nose")
		_check(nose_land > 2.0 and nose_land <= 9.0, "1: stick %s, the nose is %.1f deg in at the landing (2 .. 9: almost straight)" % [nm, nose_land])
	# the same when the kart was already steering at the press (its path trails its nose then)
	for pre: float in [1.0, -1.0]:
		var k := Kart.new()
		k.visuals_enabled = false
		k.setup(_plane, 1200.0, 0.0)
		k.vel = k.heading * 40.0
		k.in_throttle = 1.0
		for _i in 90:
			k.in_steer = pre
			k.tick(DT)
		var d0 := k.vel.normalized()
		var worst_pre := 0.0
		k.in_drift = true
		k.in_steer = 1.0
		for i in 26:
			k.tick(DT)
			worst_pre = maxf(worst_pre, rad_to_deg(d0.angle_to(k.vel.normalized())))
		_check(worst_pre < 1.0, "1: pressed while steering %+.0f, the path moved %.2f deg during the hop" % [pre, worst_pre])
		k.free()

	# ---- 2: the path comes round gradually --------------------------------------------------
	var p043 := _at(rows_in, 0.43, "path")
	var p100 := _at(rows_in, 1.0, "path")
	var t90 := -1.0
	for r: Dictionary in rows_in:
		if float(r["path"]) >= 90.0:
			t90 = float(r["t"])
			break
	_check(p043 >= 0.0 and p043 <= 6.0, "2: stick in, the path is at %+.2f deg at 0.43 s (0 .. 6)" % p043)
	_check(p100 >= 25.0 and p100 <= 40.0, "2: stick in, the path is at %+.1f deg at 1.0 s (25 .. 40; the snap gave 70)" % p100)
	_check(t90 >= 1.5 and t90 <= 2.0, "2: stick in, the path reaches 90 deg after %.3f s (1.5 .. 2.0)" % t90)

	# ---- 3: the slide angle builds over time ----------------------------------------------------
	var t_slide: Dictionary = {}
	for nm: String in held:
		var rows: Array = held[nm]
		var t_set := -1.0
		var shrank := 0.0
		var over := 0.0
		var prev := 0.0
		for r: Dictionary in rows:
			var a := float(r["slide"])
			if float(r["t"]) > hop:
				shrank = maxf(shrank, prev - a)
			over = maxf(over, a - target)
			if t_set < 0.0 and a >= target - 1.0:
				t_set = float(r["t"])
			prev = a
		t_slide[nm] = t_set
		_check(shrank < 1.0e-3, "3: stick %s, the slide angle shrank by %.3f deg while it was building" % [nm, shrank])
		_check(over < 1.0e-3, "3: stick %s, the slide angle went %.3f deg above its target" % [nm, over])
	var early := _at(rows_in, hop + 0.25, "slide")
	_check(early >= 12.0 and early <= 26.0, "3: stick in, the slide angle is %.1f deg a quarter of a second after the landing (12 .. 26: building, not snapped to %.0f)" % [early, target])
	_check(float(t_slide["in"]) >= 0.8 and float(t_slide["in"]) <= 1.4, "3: stick in, the slide angle is within a degree of its target after %.3f s (0.8 .. 1.4)" % float(t_slide["in"]))

	# ---- 4: the turn eases in, and never bites harder than the steady drift ----------------------
	var steady_in := rad_to_deg(tune.drift_rate(1.0)) * DT             # degrees per tick when steady
	var peak := 0.0
	var drop := 0.0
	var prev_step := 0.0
	for i in rows_in.size():
		var step := float(rows_in[i]["path"]) - (float(rows_in[i - 1]["path"]) if i > 0 else 0.0)
		peak = maxf(peak, step)
		if float(rows_in[i]["t"]) > hop + DT:
			drop = maxf(drop, prev_step - step)
		prev_step = step
	_check(peak <= steady_in * 1.02, "4: stick in, the path turned %.3f deg in a tick at its fastest; the steady drift turns %.3f (no bite at the start)" % [peak, steady_in])
	_check(drop < 0.01, "4: stick in, the path's turn rate fell by %.3f deg per tick while the drift was building" % drop)
	var r03 := (_at(rows_in, 0.35, "path") - _at(rows_in, 0.25, "path")) / 0.1
	var r10 := (_at(rows_in, 1.05, "path") - _at(rows_in, 0.95, "path")) / 0.1
	var r30 := (_at(rows_in, 3.05, "path") - _at(rows_in, 2.95, "path")) / 0.1
	_check(r03 < 0.35 * r30 and r10 > 0.6 * r30 and r10 < 0.97 * r30, "4: stick in, the path turns at %.0f / %.0f / %.0f deg/s at 0.3 / 1.0 / 3.0 s: it should start under a third of the steady rate and still be rising at 1 s" % [r03, r10, r30])

	# ---- 5: never outward ------------------------------------------------------------------------
	var out_worst := 0.0
	var swing_worst := 0.0
	for stick: float in [1.0, 0.5, 0.0, -0.5, -1.0]:
		for r: Dictionary in _run(stick, 3.0, -1.0):
			swing_worst = minf(swing_worst, float(r["path"]))
			out_worst = maxf(out_worst, float(r["out"]))
	_check(swing_worst > -0.05, "5: the path swung %.2f deg outward on the way in" % -swing_worst)
	_check(out_worst < 0.05, "5: the kart was carried %.2f m to the outside of its line" % out_worst)

	# ---- 6: steady rates -------------------------------------------------------------------------
	var rates: Dictionary = {}
	for st: Array in STICKS:
		var rows: Array = held[st[0]]
		var rate := deg_to_rad(_at(rows, 6.0, "nose") - _at(rows, 5.5, "nose")) / 0.5
		rates[st[0]] = rate
		var want := tune.drift_rate(float(st[1]))
		_check(absf(rate - want) <= 0.05 * want, "6: stick %s, steady nose rate %.3f rad/s, want %.3f within 5 %%" % [st[0], rate, want])

	# ---- 7: nothing jumps --------------------------------------------------------------------------
	var worst_jump := 0.0
	var where := ""
	for nm: String in let_go:
		for rows: Array in [held[nm], let_go[nm], _run(float({"in": 1.0, "neutral": 0.0, "out": -1.0}[nm]), RELEASE_AT + 1.5, RELEASE_AT, 1, {"after": 1.0})]:
			var j := _jump(rows)
			if float(j[0]) > worst_jump:
				worst_jump = float(j[0])
				where = "stick %s at %.3f s" % [nm, j[1]]
	_check(worst_jump <= 0.3, "7: the direction of travel jumped %.3f deg (%s); at most 0.3" % [worst_jump, where])

	# ---- 8: the release ----------------------------------------------------------------------------
	var t_back: Dictionary = {}
	var i_r := int(round(RELEASE_AT * 120.0))
	for nm: String in let_go:
		var rows: Array = let_go[nm]
		_check(absf(float(rows[i_r]["nose"]) - float(rows[i_r - 1]["nose"])) < 0.01, "8: stick %s, the nose moved on the release tick" % nm)
		var back := -1.0
		for jx in range(i_r, rows.size()):
			if absf(float(rows[jx]["real"])) > 0.5:
				back = -1.0
			elif back < 0.0:
				back = float(rows[jx]["t"]) - RELEASE_AT
		t_back[nm] = back
		_check(back >= 0.4 and back <= 0.9, "8: stick %s, the slide angle is back at zero %.3f s after the release (0.4 .. 0.9)" % [nm, back])

	# ---- 9: other speeds -----------------------------------------------------------------------------
	var other: PackedStringArray = PackedStringArray()
	for cfg: Array in [["60 % of top speed", {"throttle": 0.6}], ["Overdrive", {"overdrive": true}]]:
		var rows := _run(1.0, RELEASE_AT + 1.5, RELEASE_AT, 1, cfg[1])
		var moved := 0.0
		var outward := 0.0
		for r: Dictionary in rows:
			if float(r["t"]) <= hop + 1.0e-6:
				moved = maxf(moved, absf(float(r["path"])))
			outward = minf(outward, float(r["path"]))
		_check(moved < 0.05, "9: %s: the path moved %.2f deg during the hop" % [cfg[0], moved])
		_check(outward > -0.05, "9: %s: the path swung %.2f deg outward" % [cfg[0], -outward])
		var j := _jump(rows)
		_check(float(j[0]) <= 0.3, "9: %s: the direction of travel jumped %.3f deg at %.3f s; at most 0.3" % [cfg[0], j[0], j[1]])
		_check(absf(float(rows[i_r]["nose"]) - float(rows[i_r - 1]["nose"])) < 0.01, "9: %s: the nose moved on the release tick" % cfg[0])
		other.append("%s (%.0f m/s): path %.1f deg at 1.0 s, largest jump %.3f deg" % [cfg[0], rows[0]["speed"], _at(rows, 1.0, "path"), j[0]])

	print("  stick in: nose %.1f deg in at the landing; path %+.2f deg at 0.43 s, %+.1f at 1.0 s, 90 deg at %.3f s" % [_at(rows_in, hop, "nose"), p043, p100, t90])
	print("  slide angle (target %.0f deg): %.1f deg a quarter of a second after the landing, within a degree of the target after %.2f / %.2f / %.2f s (in / neutral / out)" % [target, early,
			t_slide["in"], t_slide["neutral"], t_slide["out"]])
	print("  path turn rate, stick in: %.0f / %.0f / %.0f deg/s at 0.3 / 1.0 / 3.0 s; fastest tick %.3f deg (steady %.3f)" % [r03, r10, r30, peak, steady_in])
	print("  steady nose rate in / neutral / out: %.3f / %.3f / %.3f rad/s" % [rates["in"], rates["neutral"], rates["out"]])
	print("  never outward: widest swing %.2f deg, at most %.2f m outside the line; largest jump %.3f deg (%s)" % [-swing_worst, out_worst, worst_jump, where])
	print("  release: nose still, slide angle back at zero after %.3f / %.3f / %.3f s" % [t_back["in"], t_back["neutral"], t_back["out"]])
	for line: String in other:
		print("  ", line)

	if _fails.is_empty():
		print("TEST kart_drift_feel: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_drift_feel: FAIL %d problem(s)" % _fails.size())
		quit(1)
