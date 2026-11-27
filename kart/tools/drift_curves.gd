extends SceneTree
## Tuning tool: what a drift does to the nose and to the path, tick by tick. Not a test.
##
##   $GODOT --headless --path . --script res://kart/tools/drift_curves.gd -- [out=/abs/file.json]
##           [hold=2.5] [release=1.5] [after=1.5] [steady=6.0] [speed=1.0] [side=1] [camera=0]
##           [tune.<name>=<value> ...]
##
## The real Kart on a flat plane at (speed x top speed), throttle held. The drift button
## goes down at t = 0 with the stick fully toward `side` (that picks the side); from the
## next tick the stick is held fully in, neutral or fully out. Two runs per stick:
##   hold     button held; logged for `hold` seconds, run on to `steady` seconds
##   release  button let go at `release` seconds (stick to neutral), logged `after` more
## Every tick is logged: time since the press, nose angle, path angle (direction of
## travel), both relative to the direction of travel at the press and positive toward
## the drift side, their rates, the slide angle (nose minus path), the distance from the
## original line (positive toward the drift side), speed along the path, the kart's own
## speed reading and the drift stage. A summary with the numbers the drift is tuned by
## is printed and stored with the curves.
##
## tune.<name>=<value> sets a KartTuning value for the run, to try a number before
## writing it into kart_tuning.gd:  ... -- tune.drift_yaw=1.8 tune.hop_time=0.18
##
## camera=1 follows the kart with the real ChaseCamera and adds three columns: where the
## camera looks (cam_deg, same zero and sign as the path), how far the kart's nose is
## turned from that on screen (screen_deg) and the camera's roll (cam_roll_deg). The
## summary then also says how much the camera's view jumps.

const DT := 1.0 / 120.0
const STICKS: Array = [["in", 1.0], ["neutral", 0.0], ["out", -1.0]]
const COLUMNS: Array = ["t", "nose_deg", "path_deg", "nose_rate", "path_rate", "slide_deg", "side_m", "path_speed", "speed", "stage"]

const CAMERA_COLUMNS: Array = ["cam_deg", "screen_deg", "cam_roll_deg"]

var _opts := {"out": "", "hold": "2.5", "release": "1.5", "after": "1.5", "steady": "6.0", "speed": "1.0", "side": "1", "camera": "0"}
var _tune: Dictionary = {}
var _plane: TrackPath


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		if kv[0].begins_with("tune."):
			_tune[kv[0].substr(5)] = float(kv[1])
		else:
			_opts[kv[0]] = kv[1]
	_plane = TrackBuilder.new(Transform3D.IDENTITY, 1.0, 500.0).straight(3000.0).build(false)
	var hold := float(_opts["hold"])
	var release := float(_opts["release"])
	var after := float(_opts["after"])
	var steady := maxf(float(_opts["steady"]), hold)
	var cases: Dictionary = {}
	var summary: Dictionary = {}
	for stick: Array in STICKS:
		var nm: String = stick[0]
		var held := _run(float(stick[1]), hold, -1.0, steady)
		var let_go := _run(float(stick[1]), release + after, release, 0.0)
		cases["hold_" + nm] = held["rows"]
		cases["release_" + nm] = let_go["rows"]
		summary[nm] = _summarise(held, let_go, release)
	var tune := KartTuning.new()
	for key: String in _tune:
		tune.set(key, _tune[key])
	var out := {
		"tool": "kart/tools/drift_curves.gd",
		"dt": DT,
		"top_speed": tune.top_speed,
		"speed_share": float(_opts["speed"]),
		"release_at": release,
		"overrides": _tune,
		"units": "t s; *_deg degrees, + = toward the drift side; *_rate rad/s; side_m metres from the original line, + = toward the drift side; speeds m/s",
		"columns": COLUMNS + (CAMERA_COLUMNS if _opts["camera"] == "1" else []),
		"summary": summary,
		"cases": cases,
	}
	_print_summary(summary, release)
	var path := str(_opts["out"])
	if not path.is_empty():
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			print("drift_curves: cannot write ", path)
			quit(1)
			return
		f.store_string(JSON.stringify(out))
		f.close()
		print("wrote ", path)
	quit(0)


# One run. Logs `log_s` seconds from the press; lets go of the button at `release_s`
# (never if negative); runs on unlogged until `run_s` and reports the mean nose rate of
# the last half second as "steady".
func _run(stick: float, log_s: float, release_s: float, run_s: float) -> Dictionary:
	var side := float(int(_opts["side"]))
	var k := Kart.new()
	k.visuals_enabled = false
	for key: String in _tune:
		k.tuning.set(key, _tune[key])
	k.top_speed = k.tuning.top_speed
	k.setup(_plane, 1200.0, 0.0)
	var v0 := k.tuning.top_speed * float(_opts["speed"])
	k.vel = k.heading * v0
	k.in_throttle = float(_opts["speed"])
	for _i in 30:
		k.tick(DT)
	var up := k.up_dir
	var p0 := k.pos
	var d0 := _flat_dir(k.vel, up, k.heading)
	var right0 := d0.cross(up)
	var cam: ChaseCamera = null
	var cam_prev := d0
	var cam_yaw := 0.0
	if _opts["camera"] == "1":
		cam = ChaseCamera.new()
		cam.auto_update = false
		cam.follow(k)
		for _i in 240:                               # let it settle behind the kart
			k.tick(DT)
			cam.update(DT)
		p0 = k.pos
		cam_prev = _flat_dir(-cam.transform.basis.z, up, d0)
	var prev_nose := k.heading
	var prev_path := d0
	var nose := 0.0
	var path := 0.0
	var rows: Array = []
	var n_log := int(round(log_s * 120.0))
	var n_run := maxi(int(round(run_s * 120.0)), n_log)
	var n_release := int(round(release_s * 120.0)) if release_s >= 0.0 else -1
	var steady_sum := 0.0
	var steady_n := 0
	for i in n_run:
		var released := n_release >= 0 and i >= n_release
		k.in_drift = not released
		if released:
			k.in_steer = 0.0
		else:
			k.in_steer = side if i == 0 else stick * side
		k.tick(DT)
		if cam != null:
			cam.update(DT)
		var pd := _flat_dir(k.vel, up, prev_path)
		var d_nose := prev_nose.signed_angle_to(k.heading, -up) * side
		var d_path := prev_path.signed_angle_to(pd, -up) * side
		nose += d_nose
		path += d_path
		prev_nose = k.heading
		prev_path = pd
		if i >= n_run - 60:
			steady_sum += d_nose / DT
			steady_n += 1
		var cam_cols: Array = []
		if cam != null:
			var cd := _flat_dir(-cam.transform.basis.z, up, cam_prev)
			cam_yaw += cam_prev.signed_angle_to(cd, -up) * side
			cam_prev = cd
			# roll: how far the road's up leans from the camera's own, seen on screen
			var roll := atan2(up.dot(cam.transform.basis.x), up.dot(cam.transform.basis.y)) * side
			cam_cols = [snappedf(rad_to_deg(cam_yaw), 0.001), snappedf(rad_to_deg(nose - cam_yaw), 0.001), snappedf(rad_to_deg(roll), 0.001)]
		if i < n_log:
			rows.append([
				snappedf((i + 1) * DT, 0.0001),
				snappedf(rad_to_deg(nose), 0.001),
				snappedf(rad_to_deg(path), 0.001),
				snappedf(d_nose / DT, 0.0001),
				snappedf(d_path / DT, 0.0001),
				snappedf(rad_to_deg(nose - path), 0.001),
				snappedf((k.pos - p0).dot(right0) * side, 0.001),
				snappedf(k.vel.length(), 0.001),
				snappedf(k.speed, 0.001),
				k.drift_stage,
			] + cam_cols)
	var out := {"rows": rows, "steady_nose_rate": steady_sum / float(maxi(steady_n, 1)), "steady_from": (n_run - 60) * DT}
	if cam != null:
		cam.free()
	k.free()
	return out


static func _flat_dir(v: Vector3, up: Vector3, fallback: Vector3) -> Vector3:
	var f := v - up * v.dot(up)
	return f.normalized() if f.length() > 0.5 else fallback


# The numbers the drift is tuned by (DESIGN.md section 6), from one hold run and one
# release run of the same stick position.
func _summarise(held: Dictionary, let_go: Dictionary, release_s: float) -> Dictionary:
	var rows: Array = held["rows"]
	var rel: Array = let_go["rows"]
	var s := {}
	# path while the hop would run, and just after the slide is set
	s["path_max_abs_until_0.22_deg"] = _max_abs(rows, 2, 0.0, 0.22)
	s["path_at_0.22_deg"] = _at(rows, 2, 0.22)
	s["path_at_0.43_deg"] = _at(rows, 2, 0.43)
	s["path_at_1.0_deg"] = _at(rows, 2, 1.0)
	s["path_min_deg"] = _min(rows, 2)
	s["t_path_90_s"] = _first_at_least(rows, 2, 90.0)
	s["nose_at_0.22_deg"] = _at(rows, 1, 0.22)
	s["side_at_0.43_m"] = _at(rows, 6, 0.43)
	s["side_min_m"] = _min(rows, 6)
	# steady turning
	s["nose_rate_steady"] = snappedf(float(held["steady_nose_rate"]), 0.0001)
	s["nose_rate_steady_from_s"] = snappedf(float(held["steady_from"]), 0.01)
	s["nose_rate_at_end_of_log"] = _mean(rows, 3, float(rows[rows.size() - 1][0]) - 0.1, 99.0)
	s["path_rate_at_end_of_log"] = _mean(rows, 4, float(rows[rows.size() - 1][0]) - 0.1, 99.0)
	# the slide angle: where it settles, and when it gets there
	var slide_final := _mean(rows, 5, float(rows[rows.size() - 1][0]) - 0.25, 99.0)
	s["slide_final_deg"] = snappedf(slide_final, 0.01)
	s["slide_max_deg"] = _max(rows, 5)
	var t_slide := -1.0
	for r: Array in rows:
		if absf(float(r[5]) - slide_final) > 1.0:
			t_slide = -1.0
		elif t_slide < 0.0:
			t_slide = float(r[0])
	s["t_slide_within_1deg_s"] = t_slide
	# continuity of the direction of travel: the largest change in one tick, and the
	# largest change of that change (a jump of J degrees shows as J here)
	s["path_max_tick_change_deg"] = maxf(_max_step(rows, 2), _max_step(rel, 2))
	s["path_max_tick_jump_deg"] = maxf(_max_jump(rows, 2), _max_jump(rel, 2))
	s["nose_max_tick_change_deg"] = maxf(_max_step(rows, 1), _max_step(rel, 1))
	s["nose_max_tick_jump_deg"] = maxf(_max_jump(rows, 1), _max_jump(rel, 1))
	# release
	var i_rel := int(round(release_s * 120.0))
	if i_rel >= 2 and i_rel < rel.size():
		var before := float(rel[i_rel - 1][1]) - float(rel[i_rel - 2][1])
		var at := float(rel[i_rel][1]) - float(rel[i_rel - 1][1])
		s["release_nose_step_deg"] = snappedf(at, 0.001)
		s["release_nose_jump_deg"] = snappedf(at - before, 0.001)
		s["release_path_step_deg"] = snappedf(float(rel[i_rel][2]) - float(rel[i_rel - 1][2]), 0.001)
		s["release_slide_deg"] = float(rel[i_rel - 1][5])
		s["release_stage"] = int(rel[i_rel - 1][9])
		var t_zero := -1.0
		for j in range(i_rel, rel.size()):
			if absf(float(rel[j][5])) > 1.0:
				t_zero = -1.0
			elif t_zero < 0.0:
				t_zero = float(rel[j][0]) - release_s
		s["t_slide_zero_after_release_s"] = snappedf(t_zero, 0.0001)
		s["path_turned_after_release_deg"] = snappedf(float(rel[rel.size() - 1][2]) - float(rel[i_rel - 1][2]), 0.01)
		s["nose_turned_after_release_deg"] = snappedf(float(rel[rel.size() - 1][1]) - float(rel[i_rel - 1][1]), 0.01)
	# the chase camera (camera=1): its view direction, and the kart's angle on screen
	if _opts["camera"] == "1":
		var c := COLUMNS.size()
		s["cam_max_tick_change_deg"] = maxf(_max_step(rows, c), _max_step(rel, c))
		s["cam_max_tick_jump_deg"] = maxf(_max_jump(rows, c), _max_jump(rel, c))
		s["cam_at_0.22_deg"] = _at(rows, c, 0.22)
		s["cam_at_0.43_deg"] = _at(rows, c, 0.43)
		s["screen_at_0.22_deg"] = _at(rows, c + 1, 0.22)
		s["screen_at_0.43_deg"] = _at(rows, c + 1, 0.43)
		s["screen_max_deg"] = _max(rows, c + 1)
		s["screen_at_end_of_log_deg"] = _mean(rows, c + 1, float(rows[rows.size() - 1][0]) - 0.1, 99.0)
		s["screen_max_tick_jump_deg"] = maxf(_max_jump(rows, c + 1), _max_jump(rel, c + 1))
		s["cam_roll_max_tick_change_deg"] = maxf(_max_step(rows, c + 2), _max_step(rel, c + 2))
		if i_rel >= 2 and i_rel < rel.size():
			s["release_cam_jump_deg"] = snappedf((float(rel[i_rel][c]) - float(rel[i_rel - 1][c])) - (float(rel[i_rel - 1][c]) - float(rel[i_rel - 2][c])), 0.001)
			s["release_screen_step_deg"] = snappedf(float(rel[i_rel][c + 1]) - float(rel[i_rel - 1][c + 1]), 0.001)
			s["screen_1s_after_release_deg"] = _at(rel, c + 1, release_s + 1.0)
	return s


func _print_summary(summary: Dictionary, release_s: float) -> void:
	var keys: Array = (summary["in"] as Dictionary).keys()
	print("drift curves at %.0f %% of top speed, release at %.2f s%s" % [float(_opts["speed"]) * 100.0, release_s,
			"" if _tune.is_empty() else "  overrides " + str(_tune)])
	print("  %-36s %10s %10s %10s" % ["", "stick in", "neutral", "out"])
	for key: String in keys:
		print("  %-36s %10s %10s %10s" % [key, _fmt(summary["in"][key]), _fmt(summary["neutral"][key]), _fmt(summary["out"][key])])


static func _fmt(v: Variant) -> String:
	if v is int:
		return str(v)
	return "%.3f" % float(v)


static func _at(rows: Array, col: int, t: float) -> float:
	var i := clampi(int(round(t * 120.0)) - 1, 0, rows.size() - 1)
	return float(rows[i][col])


static func _mean(rows: Array, col: int, t0: float, t1: float) -> float:
	var sum := 0.0
	var n := 0
	for r: Array in rows:
		if float(r[0]) >= t0 and float(r[0]) <= t1:
			sum += float(r[col])
			n += 1
	return snappedf(sum / float(maxi(n, 1)), 0.0001)


static func _max_abs(rows: Array, col: int, t0: float, t1: float) -> float:
	var m := 0.0
	for r: Array in rows:
		if float(r[0]) >= t0 and float(r[0]) <= t1 + 1.0e-6:
			m = maxf(m, absf(float(r[col])))
	return m


static func _min(rows: Array, col: int) -> float:
	var m := 1.0e9
	for r: Array in rows:
		m = minf(m, float(r[col]))
	return m


static func _max(rows: Array, col: int) -> float:
	var m := -1.0e9
	for r: Array in rows:
		m = maxf(m, float(r[col]))
	return m


static func _first_at_least(rows: Array, col: int, value: float) -> float:
	for r: Array in rows:
		if float(r[col]) >= value:
			return float(r[0])
	return -1.0


static func _max_step(rows: Array, col: int) -> float:
	var m := absf(float(rows[0][col]))
	for i in range(1, rows.size()):
		m = maxf(m, absf(float(rows[i][col]) - float(rows[i - 1][col])))
	return snappedf(m, 0.001)


static func _max_jump(rows: Array, col: int) -> float:
	var m := absf(float(rows[0][col]))
	var prev := float(rows[0][col])
	for i in range(1, rows.size()):
		var step := float(rows[i][col]) - float(rows[i - 1][col])
		m = maxf(m, absf(step - prev))
		prev = step
	return snappedf(m, 0.001)
