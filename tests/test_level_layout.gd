extends SceneTree
## Coilspire Circuit, data only: every constraint of DESIGN.md section 7, the placements
## and a point-mass jump over every gap.

const TOP_SPEED := 40.0
const OVERDRIVE_SPEED := 62.0          # 40 * 1.55
const GRAVITY := 38.0
const SECTION_NAMES: Array[String] = [
	"Grid Straight", "Capacitor Curve", "AC Wave", "Loop Dynamo", "Coilspire", "Spark Gap",
	"Flux Corkscrew", "Undercurrent", "Live Wire", "Reactor Ring", "Final Discharge"]

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	var t := Level.make_track()
	var pl := Level.make_placements(t)
	_test_cache_and_determinism(t)
	_test_constraints(t)
	_test_sections(t, pl["sections"])
	_test_rails(t)
	_test_batteries(t, pl["batteries"])
	_test_pads(t, pl["boost_pads"])
	_test_grid(t, pl["grid_slots"])
	_test_jumps(t)
	_test_hints(t)
	_test_brief(t, pl)
	if _fails.is_empty():
		print("TEST level_layout: PASS")
	else:
		print("TEST level_layout: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


func _test_cache_and_determinism(t: TrackPath) -> void:
	_check(Level.make_track() == t, "make_track() is not cached (returned a different object)")
	var again: TrackPath = CoilspireLayout.build_with(CoilspireLayout.P)["track"]
	_check(again != t, "build_with() should build a fresh track")
	_check(again.count == t.count and is_equal_approx(again.length, t.length), "rebuild differs in size")
	var worst := 0.0
	for i in mini(again.count, t.count):
		worst = maxf(worst, again.pos[i].distance_to(t.pos[i]))
		worst = maxf(worst, again.up[i].distance_to(t.up[i]))
	_check(worst == 0.0, "rebuild is not bit-identical (max difference %.6f)" % worst)
	var a := Level.make_placements(t)
	var b := Level.make_placements(t)
	_check(str(a) == str(b), "make_placements() is not deterministic")


func _test_constraints(t: TrackPath) -> void:
	var r := t.build_report
	print("  length %.1f m, %d samples" % [t.length, t.count])
	_check(t.closed, "track is not closed")
	_check(t.length >= 1900.0 and t.length <= 2400.0, "lap length %.1f outside 1900..2400" % t.length)
	var problems := t.validate()
	_check(problems.is_empty(), "validate(): " + "; ".join(problems))

	# radii and twist rate, from the per-sample curvature arrays
	var k_yaw := 0.0
	var k_yaw_s := 0.0
	var k_pitch := 0.0
	var k_pitch_s := 0.0
	var k_twist := 0.0
	var k_twist_s := 0.0
	for i in t.count:
		if absf(t.curv_yaw[i]) > k_yaw:
			k_yaw = absf(t.curv_yaw[i])
			k_yaw_s = i * t.ds
		if absf(t.curv_pitch[i]) > k_pitch:
			k_pitch = absf(t.curv_pitch[i])
			k_pitch_s = i * t.ds
		if absf(t.curv_twist[i]) > k_twist:
			k_twist = absf(t.curv_twist[i])
			k_twist_s = i * t.ds
	var turn_radius := 1.0 / maxf(k_yaw, 1.0e-9)
	var pitch_radius := 1.0 / maxf(k_pitch, 1.0e-9)
	var twist_deg := rad_to_deg(k_twist)
	print("  min turn radius %.1f m (s=%.0f), min loop/pitch radius %.1f m (s=%.0f), max twist %.2f deg/m (s=%.0f)" % [
			turn_radius, k_yaw_s, pitch_radius, k_pitch_s, twist_deg, k_twist_s])
	_check(turn_radius >= 26.0, "turn radius %.1f m < 26 at s=%.0f" % [turn_radius, k_yaw_s])
	_check(pitch_radius >= 16.0, "loop radius %.1f m < 16 at s=%.0f" % [pitch_radius, k_pitch_s])
	_check(float(r["min_radius"]) >= 16.0, "total radius %.1f m < 16 at s=%.0f" % [float(r["min_radius"]), float(r["min_radius_s"])])
	# a 360 degree twist takes at least 90 m: never more than 4 degrees per metre
	_check(twist_deg <= 4.0, "twist rate %.2f deg/m > 4 (360 in %.0f m) at s=%.0f" % [twist_deg, 360.0 / twist_deg, k_twist_s])
	_check(float(r["max_up_step_deg"]) <= 4.0, "up turns %.2f deg/m at s=%.0f" % [float(r["max_up_step_deg"]), float(r["max_up_step_s"])])

	# far-apart parts stay 14 m clear (centre line to centre line)
	var close := t.clearance_report(14.0, 40.0)
	_check(close.is_empty(), "clearance < 14 m: " + str(close))

	# straight for the last 80 m before the line and the first 100 m after it
	var line_dir := t.fwd_at(0.0)
	var line_pos := t.pos_at(0.0)
	var worst_off := 0.0
	var worst_curv := 0.0
	var worst_tilt := 0.0
	for i in t.count:
		var s := i * t.ds
		if s > 100.0 and s < t.length - 80.0:
			continue
		var d := t.pos[i] - line_pos
		worst_off = maxf(worst_off, (d - line_dir * d.dot(line_dir)).length())
		worst_curv = maxf(worst_curv, maxf(absf(t.curv_yaw[i]), absf(t.curv_pitch[i])))
		worst_tilt = maxf(worst_tilt, rad_to_deg(t.up[i].angle_to(Vector3.UP)))
	_check(worst_off < 0.02, "start straight wanders %.3f m off its line" % worst_off)
	_check(worst_curv < 1.0e-4, "start straight has curvature %.6f" % worst_curv)
	_check(worst_tilt < 0.5, "start straight is tilted %.2f deg" % worst_tilt)
	_check(absf(t.pos_at(0.0).length()) < 0.01, "start line is not at the world origin")

	# closing connector
	var c_len: float = r["connector_length"]
	var c_rad: float = r["connector_min_radius"]
	print("  connector %.1f m, min radius %.0f m, closure offset %s" % [c_len, c_rad, str(r["closure_offset"])])
	_check(c_len < 250.0, "connector is %.0f m long (limit 250)" % c_len)
	_check(c_rad >= 40.0, "connector radius %.1f m < 40" % c_rad)
	_check(absf(float(r["twist_correction_deg"])) < 1.0, "connector untwists %.2f deg" % float(r["twist_correction_deg"]))

	# width sanity
	for i in t.count:
		if t.half_width[i] < 4.9 or t.half_width[i] > 10.6:
			_check(false, "half-width %.2f at s=%.0f" % [t.half_width[i], i * t.ds])
			break


func _test_sections(t: TrackPath, sections: Array) -> void:
	_check(sections.size() == SECTION_NAMES.size(), "expected %d sections, got %d" % [SECTION_NAMES.size(), sections.size()])
	var marks := t.sorted_marks()
	_check(marks.size() == SECTION_NAMES.size(), "track has %d marks, expected one per section" % marks.size())
	var prev_end := 0.0
	for i in mini(sections.size(), SECTION_NAMES.size()):
		var sec: Dictionary = sections[i]
		var s0: float = sec["s0"]
		var s1: float = sec["s1"]
		_check(sec["name"] == SECTION_NAMES[i], "section %d is '%s', expected '%s'" % [i, sec["name"], SECTION_NAMES[i]])
		_check(absf(s0 - prev_end) < 1.0e-3, "section '%s' starts at %.2f, previous ended at %.2f" % [sec["name"], s0, prev_end])
		_check(s1 - s0 >= 80.0, "section '%s' is only %.0f m long" % [sec["name"], s1 - s0])
		if i < marks.size():
			_check(marks[i]["name"] == sec["mark"], "mark %d is '%s', section says '%s'" % [i, marks[i]["name"], sec["mark"]])
			_check(absf(float(marks[i]["s"]) - s0) < 1.0e-3, "mark '%s' is not at the section start" % sec["mark"])
		_check(t.section_of((s0 + s1) * 0.5) == sec["mark"], "section_of() disagrees in the middle of '%s'" % sec["name"])
		prev_end = s1
		print("  %-16s s %7.1f .. %7.1f  (%5.1f m)" % [sec["name"], s0, s1, s1 - s0])
	_check(absf(prev_end - t.length) < 1.0e-3, "sections end at %.2f, lap is %.2f" % [prev_end, t.length])
	_check(not sections.is_empty() and float(sections[0]["s0"]) == 0.0 and sections[0]["mark"] == "start", "first section must start at s = 0")


# rails everywhere there is road, except on Live Wire, which has none
func _test_rails(t: TrackPath) -> void:
	var live0: float = t.marks["live_wire"]
	var live1: float = t.marks["reactor_ring"]
	var missing := 0
	var extra := 0
	var open_len := 0.0
	for i in t.count:
		var mid := (i + 0.5) * t.ds
		if t.surface[i] == 0:
			_check(t.wall_l[i] == 0 and t.wall_r[i] == 0, "rail over the gap at s=%.0f" % mid)
			continue
		var in_live := mid > live0 and mid < live1
		# an interval that straddles a section boundary may go either way
		var at_edge := absf(mid - live0) <= t.ds or absf(mid - live1) <= t.ds
		if in_live:
			if not at_edge and (t.wall_l[i] != 0 or t.wall_r[i] != 0):
				extra += 1
			if t.wall_l[i] == 0 and t.wall_r[i] == 0:
				open_len += t.ds
		elif not at_edge and (t.wall_l[i] == 0 or t.wall_r[i] == 0):
			missing += 1
	_check(missing == 0, "%d road intervals outside Live Wire have a rail missing" % missing)
	_check(extra == 0, "%d Live Wire intervals have a rail" % extra)
	_check(open_len >= 90.0, "Live Wire has only %.0f m without rails" % open_len)
	# and it is the narrow part
	_check(t.half_width_at((live0 + live1) * 0.5) <= 5.01, "Live Wire is not narrow")
	print("  rails: none for %.0f m (Live Wire), everywhere else on both sides" % open_len)


func _test_batteries(t: TrackPath, batteries: Array) -> void:
	var cells := 0
	var power := 0
	var airborne := 0
	for i in batteries.size():
		var b: Dictionary = batteries[i]
		var s: float = b["s"]
		var x: float = b["x"]
		var h: float = b["h"]
		var kind: int = b["kind"]
		var tag := "battery %d (%s, s=%.0f)" % [i, b.get("where", "?"), s]
		_check(kind == 0 or kind == 1, tag + ": kind must be 0 or 1")
		_check(s >= 0.0 and s < t.length, tag + ": s outside the lap")
		if kind == 0:
			cells += 1
		else:
			power += 1
		if t.has_surface(s):
			# on the road: inside the edges with room for a kart, at kart height
			_check(absf(x) <= t.half_width_at(s) - 0.6, tag + ": x %.1f is off the road (half-width %.1f)" % [x, t.half_width_at(s)])
			_check(h >= 0.6 and h <= 1.6, tag + ": h %.2f is not at kart height" % h)
		else:
			# deliberately in the air: a Power Cell on the flight path over a gap
			airborne += 1
			_check(kind == 1, tag + ": only a Power Cell may hang over a gap")
			_check(absf(x) <= t.half_width_at(s) - 0.6, tag + ": x %.1f is beside the road line" % x)
			var gap := _gap_containing(t, s)
			_check(not gap.is_empty(), tag + ": no road here and not over a gap")
			if not gap.is_empty():
				var miss := INF
				for v: float in [TOP_SPEED, 52.0, OVERDRIVE_SPEED]:
					var res := _jump(t, float(gap["s0"]), v, x)
					for q: Vector2 in res["path"]:
						miss = minf(miss, Vector2(t.s_diff(q.x, s), q.y - h).length())
				_check(miss <= 0.75, tag + ": %.2f m from the nearest flight path" % miss)
		# no two batteries on top of each other
		var p := t.to_world(s, x, h)
		for j in range(i + 1, batteries.size()):
			var o: Dictionary = batteries[j]
			_check(p.distance_to(t.to_world(o["s"], o["x"], o["h"])) >= 5.0, tag + ": closer than 5 m to battery %d" % j)
	print("  batteries: %d Cells, %d Power Cells (%d in mid-air)" % [cells, power, airborne])
	_check(cells >= 14 and cells <= 20, "%d Cells, want 14..20" % cells)
	_check(power >= 4 and power <= 6, "%d Power Cells, want 4..6" % power)
	_check(airborne >= 1, "no Power Cell in mid-air over the Spark Gap")
	# the ones the brief names
	_check(_count_in(t, batteries, "loop_dynamo", 1) >= 1, "no Power Cell in Loop Dynamo")
	_check(_count_in(t, batteries, "live_wire", 1) >= 1, "no Power Cell on Live Wire")
	_check(_count_in(t, batteries, "spark_gap", 1) >= 1, "no Power Cell at the Spark Gap")
	_check(_count_in(t, batteries, "capacitor_curve", 0) >= 2, "no Cells on the Capacitor Curve")
	_check(_count_in(t, batteries, "ac_wave", 0) >= 3, "no Cells on the AC Wave")
	_check(_count_in(t, batteries, "live_wire", 0) >= 2, "no Cells on Live Wire")


func _count_in(t: TrackPath, batteries: Array, mark: String, kind: int) -> int:
	var n := 0
	for b: Dictionary in batteries:
		if int(b["kind"]) == kind and t.section_of(b["s"]) == mark:
			n += 1
	return n


func _gap_containing(t: TrackPath, s: float) -> Dictionary:
	for g: Dictionary in t.gaps():
		var s0: float = g["s0"]
		var s1: float = g["s1"]
		if (s >= s0 and s < s1) or (s + t.length >= s0 and s + t.length < s1):
			return g
	return {}


func _test_pads(t: TrackPath, pads: Array) -> void:
	_check(pads.size() >= 5 and pads.size() <= 8, "%d boost pads, want 5..8" % pads.size())
	for i in pads.size():
		var p: Dictionary = pads[i]
		var s0: float = p["s0"]
		var s1: float = p["s1"]
		var x: float = p["x"]
		var hw: float = p["half_width"]
		var tag := "pad %d (%s, s=%.0f)" % [i, p.get("where", "?"), s0]
		_check(s0 >= 0.0 and s1 > s0 and s1 < t.length, tag + ": bad s range")
		_check(s1 - s0 >= 8.0 and s1 - s0 <= 24.0, tag + ": length %.1f" % (s1 - s0))
		_check(hw >= 2.0, tag + ": too narrow")
		var s := s0
		while s <= s1:
			if not t.has_surface(s):
				_check(false, tag + ": no road at s=%.1f" % s)
				break
			if absf(x) + hw > t.half_width_at(s) - 0.4:
				_check(false, tag + ": sticks out of the road at s=%.1f" % s)
				break
			if not (t.has_wall(s, -1) and t.has_wall(s, 1)):
				_check(false, tag + ": on a stretch without rails")
				break
			s += 0.5
		for j in range(i + 1, pads.size()):
			var o: Dictionary = pads[j]
			_check(float(o["s0"]) > s1 + 20.0, tag + ": pad %d follows too closely or out of order" % j)
	print("  boost pads: %d" % pads.size())
	_check(_pads_in(t, pads, "loop_dynamo") >= 1, "no pad into the loop")
	_check(_pads_in(t, pads, "spark_gap") >= 1, "no pad on the Spark Gap ramp")
	_check(_pads_in(t, pads, "reactor_ring") >= 2, "Reactor Ring needs pads")


func _pads_in(t: TrackPath, pads: Array, mark: String) -> int:
	var n := 0
	for p: Dictionary in pads:
		if t.section_of(p["s0"]) == mark and t.section_of(p["s1"]) == mark:
			n += 1
	return n


func _test_grid(t: TrackPath, slots: Array) -> void:
	_check(slots.size() == 8, "%d grid slots, want 8" % slots.size())
	var prev_s := t.length
	for i in slots.size():
		var g: Dictionary = slots[i]
		var s: float = g["s"]
		var x: float = g["x"]
		# behind the line, on the 80 m that are guaranteed straight, in grid order
		_check(s < t.length - 4.0 and s > t.length - 80.0, "grid slot %d at s=%.1f is not on the straight behind the line" % [i, s])
		_check(s < prev_s, "grid slot %d is not behind slot %d" % [i, i - 1])
		_check(absf(x) <= t.half_width_at(s) - 2.0, "grid slot %d is too close to the rail" % i)
		_check(t.has_surface(s), "grid slot %d has no road" % i)
		for j in range(i + 1, slots.size()):
			var o: Dictionary = slots[j]
			_check(t.to_world(s, x, 0.0).distance_to(t.to_world(o["s"], o["x"], 0.0)) >= 6.0, "grid slots %d and %d overlap" % [i, j])
		prev_s = s


# --- jumps -------------------------------------------------------------------

# Point mass under the airborne rules of DESIGN.md section 6.
func _jump(t: TrackPath, s_lip: float, speed: float, x0: float = 0.0) -> Dictionary:
	var dt := 1.0 / 120.0
	var s := s_lip
	var pos := t.to_world(s, x0, 0.0)
	var vel := t.fwd_at(s) * speed
	var time := 0.0
	var peak := 0.0
	var path: Array = []
	var res := {"landed": false, "s": s, "x": x0, "h": 0.0, "time": 0.0, "peak": 0.0, "path": path}
	while time < 3.0:
		vel -= t.up_at(s) * GRAVITY * dt
		pos += vel * dt
		time += dt
		var c := t.project(pos, s)
		s = c.x
		peak = maxf(peak, c.z)
		path.append(Vector2(s, c.z))
		res["s"] = s
		res["x"] = c.y
		res["h"] = c.z
		res["time"] = time
		res["peak"] = peak
		var moving_down := vel.dot(t.up_at(s)) < 0.0
		if t.has_surface(s) and absf(c.y) <= t.half_width_at(s) and moving_down and c.z > -1.5 and c.z <= 0.0:
			res["landed"] = true
			break
		if c.z < -14.0:
			break
	return res


func _test_jumps(t: TrackPath) -> void:
	var gaps := t.gaps()
	_check(gaps.size() >= 1, "the Spark Gap is missing")
	for g: Dictionary in gaps:
		var s0: float = g["s0"]
		var s1: float = g["s1"]
		_check(s1 - s0 >= 10.0, "gap at s=%.0f is only %.1f m" % [s0, s1 - s0])
		_check(t.section_of(s0) == "spark_gap", "gap at s=%.0f is not in Spark Gap" % s0)
		# road and rails right up to the lip
		_check(t.has_surface(s0 - 1.0) and t.has_wall(s0 - 1.0, -1) and t.has_wall(s0 - 1.0, 1), "no railed road before the lip at s=%.0f" % s0)
		for v: float in [TOP_SPEED, OVERDRIVE_SPEED]:
			for x0: float in [0.0, -5.0, 5.0]:
				var res := _jump(t, s0, v, x0)
				var tag := "jump at s=%.0f, %.0f m/s, x=%.0f" % [s0, v, x0]
				if not res["landed"]:
					_check(false, tag + ": does not land (s=%.1f h=%.2f after %.2f s)" % [float(res["s"]), float(res["h"]), float(res["time"])])
					continue
				var touch: float = res["s"]
				_check(t.s_diff(touch, s1) >= 0.0, tag + ": lands before the road resumes")
				# at least 30 m of railed road after the touchdown point
				var ok_len := 0.0
				while ok_len < 30.0:
					var q := touch + ok_len
					if not (t.has_surface(q) and t.has_wall(q, -1) and t.has_wall(q, 1)):
						break
					ok_len += 0.5
				_check(ok_len >= 30.0, tag + ": only %.1f m of railed road after touchdown" % ok_len)
				if x0 == 0.0:
					print("  gap %.0f..%.0f (%.1f m) at %.0f m/s: %.2f s in the air, peak h %.2f m, lands %.1f m past the far edge" % [
							s0, s1, s1 - s0, v, float(res["time"]), float(res["peak"]), t.s_diff(touch, s1)])
				if v == TOP_SPEED and x0 == 0.0:
					_check(float(res["peak"]) >= 0.5, tag + ": only skims (peak h %.2f)" % float(res["peak"]))
		# it is a real gap: a slow kart falls in
		var slow := _jump(t, s0, 20.0)
		_check(not slow["landed"], "gap at s=%.0f can be crossed at 20 m/s" % s0)
		# slowest speed that still clears it, for the record
		var v_min := TOP_SPEED
		while v_min > 10.0 and _jump(t, s0, v_min - 1.0)["landed"]:
			v_min -= 1.0
		print("  gap %.0f: clears from %.0f m/s up" % [s0, v_min])
		_check(v_min <= 36.0, "gap at s=%.0f needs %.0f m/s, too close to top speed" % [s0, v_min])


func _test_hints(t: TrackPath) -> void:
	var h := Level.make_hints(t)
	var no_rail: Array = h["no_rail"]
	_check(no_rail.size() == 1, "expected one stretch without rails, got %d" % no_rail.size())
	if no_rail.size() == 1:
		_check(absf(float(no_rail[0]["s0"]) - float(t.marks["live_wire"])) <= 1.5, "no-rail stretch does not start at Live Wire")
		_check(absf(float(no_rail[0]["s1"]) - float(t.marks["reactor_ring"])) <= 1.5, "no-rail stretch does not end at Reactor Ring")
	var gaps: Array = h["gaps"]
	_check(gaps.size() == t.gaps().size(), "hints list %d gaps" % gaps.size())
	for g: Dictionary in gaps:
		_check(float(g["min_speed"]) <= 36.0 and float(g["min_speed"]) >= 20.0, "gap min_speed %.0f" % float(g["min_speed"]))
		_check(t.s_diff(float(g["land_s"]), float(g["s1"])) > 0.0, "gap land_s is not past the gap")
		_check(t.s_diff(float(g["pad_land_s"]), float(g["land_s"])) > 0.0, "a boosted kart should land further")
	var want_dir := {"capacitor": 1, "ac_1": -1, "ac_2": 1, "ac_3": -1, "ac_4": 1, "undercurrent": 1, "hairpin": -1}
	var seen := 0
	for c: Dictionary in h["corners"]:
		_check(float(c["radius"]) >= 26.0, "corner %s radius %.1f" % [c["name"], float(c["radius"])])
		if want_dir.has(c["name"]):
			seen += 1
			_check(int(c["dir"]) == int(want_dir[c["name"]]), "corner %s turns the wrong way" % c["name"])
	_check(seen == want_dir.size(), "corner hints are missing")
	# the Undercurrent really is upside down between the hints' marks
	for inv: Dictionary in h["inverted"]:
		var mid := (float(inv["s0"]) + float(inv["s1"])) * 0.5
		_check(t.up_at(mid).y < -0.95, "road is not upside down in the middle of the inverted stretch")
		_check(t.up_at(float(inv["s0"]) + 1.0).y < -0.9 and t.up_at(float(inv["s1"]) - 1.0).y < -0.9, "inverted marks are not on the upside-down part")
	# and round the Coilspire the road faces away from the tower axis, sideways
	for b: Dictionary in h["blind"]:
		var mid := (float(b["s0"]) + float(b["s1"])) * 0.5
		_check(absf(t.up_at(mid).y) < 0.15, "road is not on the tower wall in the middle of the wrap")
		_check(float(b["s1"]) - float(b["s0"]) > TAU * 30.0 * 1.2, "the wrap is not more than a full turn")


# the beats of the brief that are about shape rather than limits
func _test_brief(t: TrackPath, pl: Dictionary) -> void:
	var f: Dictionary = Level.make_features()
	var batteries: Array = pl["batteries"]
	# Grid Straight: wide
	_check(t.half_width_at(0.0) >= 10.0, "Grid Straight is not wide")
	# Capacitor Curve: a long banked sweeper
	var cap_mid := (float(f["cap_in"]) + float(f["cap_out"])) * 0.5
	_check(float(f["cap_out"]) - float(f["cap_in"]) >= 120.0, "Capacitor Curve is short")
	_check(rad_to_deg(t.up_at(cap_mid).angle_to(Vector3.UP)) >= 12.0, "Capacitor Curve is not banked")
	# AC Wave: four bends that alternate
	var last_sign := 0.0
	var flips := 0
	for nm: String in ["ac_1", "ac_2", "ac_3", "ac_4"]:
		var s := float(f[nm]) + 14.0
		var sg := signf(t.curv_yaw_at(s))
		if last_sign != 0.0 and sg != last_sign:
			flips += 1
		last_sign = sg
	_check(flips == 3, "AC Wave bends do not alternate (%d flips)" % flips)
	# Loop Dynamo: upside down at the top, pad before it, Power Cell at the very top
	var loop_top := (float(f["loop_in"]) + float(f["loop_out"])) * 0.5
	_check(t.up_at(loop_top).y < -0.95, "the loop is not upside down at its top")
	_check(t.pos_at(loop_top).y - t.pos_at(float(f["loop_in"])).y >= 32.0, "the loop is less than 32 m tall")
	_check(_has_battery(t, batteries, 1, loop_top, 6.0), "no Power Cell at the top of the loop")
	# Coilspire: rolled 90 degrees, more than a full turn round a vertical axis, climbing
	var w0: float = f["wrap_in"]
	var w1: float = f["wrap_out"]
	var turned := 0.0
	var s_walk := w0
	while s_walk < w1:
		turned += absf(t.curv_pitch_at(s_walk)) * 1.0
		s_walk += 1.0
	_check(rad_to_deg(turned) >= 450.0, "the road wraps the tower by only %.0f degrees" % rad_to_deg(turned))
	_check(absf(t.up_at((w0 + w1) * 0.5).y) < 0.15, "the road is not on the tower wall")
	_check(t.curv_pitch_at((w0 + w1) * 0.5) < 0.0, "the road is on the inside of the tower, not the outside")
	_check(t.pos_at(w1).y - t.pos_at(w0).y >= 25.0, "the wrap does not climb")
	_check(t.up_at(float(f["coil_twist_in"]) - 2.0).y > 0.99 and t.up_at(float(f["coil_twist_out"]) + 8.0).y > 0.99, "the road does not roll back after the tower")
	# Flux Corkscrew: a full roll, right way up at both ends and upside down half way
	var c0: float = f["cork_in"]
	var c1: float = f["cork_out"]
	_check(c1 - c0 >= 90.0, "the barrel roll takes only %.0f m" % (c1 - c0))
	_check(t.up_at(c0 - 4.0).y > 0.99 and t.up_at(c1 + 8.0).y > 0.99, "corkscrew ends are not level")
	_check(t.up_at((c0 + c1) * 0.5).y < -0.95, "corkscrew is not upside down half way")
	var rolled := 0.0
	s_walk = c0 - 6.0
	while s_walk < c1 + 6.0:
		rolled += t.curv_twist_at(s_walk)
		s_walk += 1.0
	_check(absf(absf(rad_to_deg(rolled)) - 360.0) < 6.0, "corkscrew rolls %.0f degrees" % rad_to_deg(rolled))
	# Undercurrent: upside down for a good stretch
	_check(float(f["inv_out"]) - float(f["inv_in"]) >= 100.0, "Undercurrent is upside down for less than 100 m")
	# Live Wire: Power Cell on the very edge
	var edge_ok := false
	for b: Dictionary in batteries:
		if int(b["kind"]) == 1 and t.section_of(b["s"]) == "live_wire":
			edge_ok = t.half_width_at(b["s"]) - absf(float(b["x"])) <= 1.0
	_check(edge_ok, "Live Wire Power Cell is not within 1 m of the edge")
	# Reactor Ring: a real descent
	var drop := t.pos_at(float(t.marks["reactor_ring"])).y - t.pos_at(float(t.marks["final_discharge"])).y
	_check(drop >= 25.0, "Reactor Ring drops only %.1f m" % drop)
	# Final Discharge: wide, banked, long enough to hold a drift through all three
	# stages (2.4 s at 40 m/s is 96 m) and it leads onto the straight
	var h0: float = f["hair_in"]
	var h1: float = f["hair_out"]
	var apex := (h0 + h1) * 0.5
	_check(h1 - h0 >= 100.0, "hairpin arc is only %.0f m" % (h1 - h0))
	_check(t.half_width_at(apex) >= 10.0, "hairpin is not wide")
	_check(rad_to_deg(t.up_at(apex).angle_to(Vector3.UP)) >= 15.0, "hairpin is not banked")
	_check(t.fwd_at(h0 - 2.0).dot(t.fwd_at(h1 + 2.0)) < -0.99, "hairpin does not turn back on itself")
	_check(t.section_of(apex) == "final_discharge", "hairpin is not in Final Discharge")
	_check(_has_battery(t, batteries, 1, apex, 10.0), "no Power Cell at the hairpin apex")


func _has_battery(t: TrackPath, batteries: Array, kind: int, s: float, within: float) -> bool:
	for b: Dictionary in batteries:
		if int(b["kind"]) == kind and absf(t.s_diff(b["s"], s)) <= within:
			return true
	return false
