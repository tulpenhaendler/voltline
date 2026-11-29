extends SceneTree
## Neo Taipei, data only: both laps against the brief (DESIGN.md section 15) and against
## the fork contract (section 12: two closed laps that are one road outside the fork),
## the placements, and a point-mass jump over the skyway's gap.
##
## The fork's geometry (split, gores, joins, merge) is measured here from the two laps,
## with the design tool's functions; what needs TrackFork itself runs only when
## core/track_fork.gd is in the tree.

const Report := preload("res://level/tools/taipei_report.gd")

const TOP_SPEED := 40.0
const PAD_SPEED := 52.0                # 40 * 1.30
const OVERDRIVE_SPEED := 62.0          # 40 * 1.55
const ZONE_CLEAR := 5.0                # nothing is placed this close to an overlap zone
const SPREAD := 6.0                    # the builder spreads curvature this far beyond a segment

const MAIN_FEATURES: Array[String] = [
	"gate_in", "gate_out", "steps_in", "hall_in", "hall_out",
	"garden_1", "garden_2", "garden_3", "garden_out", "moon_gate", "bridge_in", "bridge_out",
	"sky_in", "sky_up_in", "sky_up_out", "deck_in", "deck_out", "sky_down_in", "sky_down_out", "sky_out",
	"river_in", "river_out", "market_arch", "fork_split", "street_in", "chicane_in", "chicane_out",
	"street_out", "fork_merge", "loop_in", "loop_out", "cork_in", "cork_out",
	"turn_in", "turn_out", "run_in", "hair_in", "hair_out"]
const STREET_FEATURES: Array[String] = ["street_in", "chicane_in", "chicane_1_out", "chicane_2_in", "chicane_out", "street_out"]
const ALT_FEATURES: Array[String] = [
	"fork_split", "ramp_up_in", "roof_in", "kicker", "gap", "landing", "open_in", "open_out",
	"ramp_down_in", "ramp_down_out", "fork_merge"]

var _fails: PackedStringArray = PackedStringArray()
var _main: TrackPath
var _alt: TrackPath
var _f: Dictionary
var _af: Dictionary
var _fk: Dictionary
var _shift: float = 0.0


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 30:
		_fails.append(msg)


func _initialize() -> void:
	_main = TaipeiLayout.track()
	_alt = TaipeiLayout.alt_track()
	_f = TaipeiLayout.features()
	_af = TaipeiLayout.alt_features()
	_shift = _alt.length - _main.length
	_fk = Report.measure_fork(_main, _alt)
	_check(not _fk.is_empty(), "the two laps never part, or never come together again (within 1 mm)")
	var pl := TaipeiLayout.placements(_main)
	_test_cache_and_determinism()
	_test_constraints(_main, TaipeiLayout.lap()["bends"], "main lap")
	_test_constraints(_alt, TaipeiLayout.lap()["alt_bends"], "alt lap")
	_test_sections(pl)
	_test_features()
	if not _fk.is_empty():
		_test_two_laps()
		_test_fork_shape()
		_test_rails()
		_test_batteries(pl["batteries"])
		_test_pads(pl["boost_pads"])
	_test_widths()
	_test_sky_bridge()
	_test_jump()
	_test_grid(pl["grid_slots"])
	_test_hints()
	_test_brief()
	_test_track_fork()
	if _fails.is_empty():
		print("TEST level_taipei_layout: PASS")
	else:
		print("TEST level_taipei_layout: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


func _test_cache_and_determinism() -> void:
	_check(TaipeiLayout.track() == _main and TaipeiLayout.alt_track() == _alt, "track() / alt_track() are not cached")
	_check(_main != _alt, "the main lap and the alt lap are the same object")
	_check(TaipeiLayout.TRACK_NAME == "Neo Taipei", "TRACK_NAME is '%s'" % TaipeiLayout.TRACK_NAME)
	var again := TaipeiLayout.build_with(TaipeiLayout.P)
	for pair: Array in [[_main, again["track"], "main"], [_alt, again["alt"], "alt"]]:
		var t: TrackPath = pair[0]
		var u: TrackPath = pair[1]
		_check(u != t, "build_with() should build a fresh %s lap" % pair[2])
		_check(u.count == t.count and u.length == t.length, "rebuilt %s lap differs in size" % pair[2])
		var worst := 0.0
		for i in mini(u.count, t.count):
			worst = maxf(worst, u.pos[i].distance_to(t.pos[i]))
			worst = maxf(worst, u.up[i].distance_to(t.up[i]))
		_check(worst == 0.0, "rebuilt %s lap is not bit-identical (max difference %.6f)" % [pair[2], worst])
	_check(str(again["feat"]) == str(_f) and str(again["alt_feat"]) == str(_af), "features differ between two builds")
	var a := TaipeiLayout.placements(_main)
	var b := TaipeiLayout.placements(_main)
	_check(str(a) == str(b), "placements() is not deterministic")


# limits that hold for either lap
func _test_constraints(t: TrackPath, bends: Array, tag: String) -> void:
	var r := t.build_report
	print("  %s: length %.2f m, %d samples" % [tag, t.length, t.count])
	_check(t.closed, tag + " is not closed")
	_check(t.length >= 2200.0 and t.length <= 2700.0, "%s length %.1f outside 2200..2700" % [tag, t.length])
	var problems := t.validate()
	_check(problems.is_empty(), "%s validate(): %s" % [tag, "; ".join(problems)])

	# the program is padded to whole builder steps (DESIGN.md section 12)
	var steps: float = float(r["raw_length"]) / TrackBuilder.STEP
	_check(absf(steps - roundf(steps)) < 1.0e-9, "%s: the program is %.6f m long, not a whole number of builder steps" % [tag, float(r["raw_length"])])

	# the closing connector: a plain 30 m straight (less the pad), or none
	var c_len: float = r["connector_length"]
	var c_rad: float = r["connector_min_radius"]
	print("    connector %.3f m, min radius %.0f m, closure offset %s" % [c_len, c_rad, str(r["closure_offset"])])
	_check(c_len <= 0.5 or absf(c_len - 30.0) <= 0.5, "%s connector is %.2f m long, want 30 +- 0.5" % [tag, c_len])
	_check(c_len <= 0.5 or c_rad >= 40.0, "%s connector radius %.1f m < 40" % [tag, c_rad])
	_check(absf(float(r["twist_correction_deg"])) < 1.0, "%s connector untwists %.2f deg" % [tag, float(r["twist_correction_deg"])])

	# radii and twist rate, from the per-sample curvature arrays. The fork's S-bends
	# (where the two roads overlap) are held to 50 m, every other bend to 26 m.
	var fork_spans: Array = []
	for bd: Dictionary in bends:
		if String(bd["name"]).begins_with("fork_"):
			fork_spans.append(Vector2(float(bd["s0"]) - SPREAD - 0.5, float(bd["s1"]) + SPREAD + 0.5))
	_check(fork_spans.size() == 4, "%s: expected 4 fork S-bend arcs, found %d" % [tag, fork_spans.size()])
	var k_yaw := 0.0
	var k_yaw_s := 0.0
	var k_fork := 0.0
	var k_fork_s := 0.0
	var k_pitch := 0.0
	var k_pitch_s := 0.0
	var k_twist := 0.0
	var k_twist_s := 0.0
	for i in t.count:
		var s := i * t.ds
		var in_fork := false
		for span: Vector2 in fork_spans:
			in_fork = in_fork or (s >= span.x and s <= span.y)
		if in_fork:
			if absf(t.curv_yaw[i]) > k_fork:
				k_fork = absf(t.curv_yaw[i])
				k_fork_s = s
		elif absf(t.curv_yaw[i]) > k_yaw:
			k_yaw = absf(t.curv_yaw[i])
			k_yaw_s = s
		if absf(t.curv_pitch[i]) > k_pitch:
			k_pitch = absf(t.curv_pitch[i])
			k_pitch_s = s
		if absf(t.curv_twist[i]) > k_twist:
			k_twist = absf(t.curv_twist[i])
			k_twist_s = s
	var turn_radius := 1.0 / maxf(k_yaw, 1.0e-9)
	var fork_radius := 1.0 / maxf(k_fork, 1.0e-9)
	var pitch_radius := 1.0 / maxf(k_pitch, 1.0e-9)
	var twist_deg := rad_to_deg(k_twist)
	print("    min turn radius %.1f m (s=%.0f), in the fork's S-bends %.1f m (s=%.0f), min vertical radius %.2f m (s=%.0f), max twist %.2f deg/m (s=%.0f)" % [
			turn_radius, k_yaw_s, fork_radius, k_fork_s, pitch_radius, k_pitch_s, twist_deg, k_twist_s])
	_check(turn_radius >= 26.0, "%s turn radius %.1f m < 26 at s=%.0f" % [tag, turn_radius, k_yaw_s])
	_check(fork_radius >= 50.0, "%s fork S-bend radius %.1f m < 50 at s=%.0f" % [tag, fork_radius, k_fork_s])
	_check(pitch_radius >= 18.0, "%s vertical radius %.2f m < 18 at s=%.0f" % [tag, pitch_radius, k_pitch_s])
	_check(float(r["min_radius"]) >= 18.0, "%s total radius %.2f m < 18 at s=%.0f" % [tag, float(r["min_radius"]), float(r["min_radius_s"])])
	# a 360 degree twist takes at least 90 m: never more than 4 degrees per metre
	_check(twist_deg <= 4.0, "%s twist rate %.2f deg/m > 4 at s=%.0f" % [tag, twist_deg, k_twist_s])
	_check(float(r["max_up_step_deg"]) <= 4.0, "%s up turns %.2f deg/m at s=%.0f" % [tag, float(r["max_up_step_deg"]), float(r["max_up_step_s"])])

	# far-apart parts of one lap stay 14 m clear (centre line to centre line). Nothing
	# is expected at 14 m; at 22 m the only close pass is the Ferris Loop with itself
	# (its two feet are 22 m apart, as the brief asks).
	var close := t.clearance_report(14.0, 60.0)
	_check(close.is_empty(), "%s clearance < 14 m: %s" % [tag, str(close)])
	for c: Dictionary in t.clearance_report(22.0, 60.0):
		var ok: bool = t.section_of(c["s_a"]) == "ferris_loop" and t.section_of(c["s_b"]) == "ferris_loop"
		_check(ok, "%s: unexpected close pass (%.1f m) between s=%.0f and s=%.0f" % [tag, float(c["distance"]), float(c["s_a"]), float(c["s_b"])])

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
	_check(worst_off < 0.02, "%s start straight wanders %.3f m off its line" % [tag, worst_off])
	_check(worst_curv < 1.0e-4, "%s start straight has curvature %.6f" % [tag, worst_curv])
	_check(worst_tilt < 0.5, "%s start straight is tilted %.2f deg" % [tag, worst_tilt])
	_check(line_pos.length() < 0.01, "%s start line is not at the world origin" % tag)
	_check(line_dir.dot(Vector3(0.0, 0.0, -1.0)) > 0.99999, "%s start straight does not run north" % tag)

	# width sanity
	for i in t.count:
		if t.half_width[i] < 5.99 or t.half_width[i] > 10.01:
			_check(false, "%s half-width %.2f at s=%.0f" % [tag, t.half_width[i], i * t.ds])
			break


func _test_sections(pl: Dictionary) -> void:
	var want: Array = TaipeiLayout.SECTIONS
	var sections: Array = pl["sections"]
	_check(sections.size() == want.size(), "expected %d sections, got %d" % [want.size(), sections.size()])
	var marks := _main.sorted_marks()
	_check(marks.size() == want.size(), "the main lap has %d marks, expected one per section" % marks.size())
	_check(not _main.marks.has(TaipeiLayout.ALT_MARK), "the main lap has the skyway's mark")
	var prev_end := 0.0
	for i in mini(sections.size(), want.size()):
		var sec: Dictionary = sections[i]
		var s0: float = sec["s0"]
		var s1: float = sec["s1"]
		_check(sec["mark"] == want[i][0] and sec["name"] == want[i][1], "section %d is '%s' / '%s', expected '%s' / '%s'" % [
				i, sec["mark"], sec["name"], want[i][0], want[i][1]])
		_check(absf(s0 - prev_end) < 1.0e-3, "section '%s' starts at %.2f, previous ended at %.2f" % [sec["name"], s0, prev_end])
		_check(s1 - s0 >= 80.0, "section '%s' is only %.0f m long" % [sec["name"], s1 - s0])
		if i < marks.size():
			_check(marks[i]["name"] == sec["mark"], "mark %d is '%s', section says '%s'" % [i, marks[i]["name"], sec["mark"]])
		_check(_main.section_of((s0 + s1) * 0.5) == sec["mark"], "section_of() disagrees in the middle of '%s'" % sec["name"])
		prev_end = s1
		print("  %-16s s %7.1f .. %7.1f  (%5.1f m)" % [sec["name"], s0, s1, s1 - s0])
	_check(absf(prev_end - _main.length) < 1.0e-3, "sections end at %.2f, the lap is %.2f" % [prev_end, _main.length])
	_check(not sections.is_empty() and float(sections[0]["s0"]) == 0.0 and sections[0]["mark"] == "start", "first section must start at s = 0")

	# the alt lap: the same marks, plus the skyway's at the split
	var alt_marks := _alt.sorted_marks()
	var alt_want: Array[String] = []
	for sec: Array in want:
		alt_want.append(sec[0])
		if sec[0] == "night_market":
			alt_want.append(TaipeiLayout.ALT_MARK)
	_check(alt_marks.size() == alt_want.size(), "the alt lap has %d marks, expected %d" % [alt_marks.size(), alt_want.size()])
	for i in mini(alt_marks.size(), alt_want.size()):
		_check(alt_marks[i]["name"] == alt_want[i], "alt mark %d is '%s', expected '%s'" % [i, alt_marks[i]["name"], alt_want[i]])
	if _alt.marks.has(TaipeiLayout.ALT_MARK):
		_check(absf(float(_alt.marks[TaipeiLayout.ALT_MARK]) - float(_af["fork_split"])) < 1.0e-6, "the skyway's mark is not at the split")
		_check(_alt.section_of(_mid(_af, "open_in", "open_out")) == TaipeiLayout.ALT_MARK, "the open roof is not in the skyway's section")
	_check(_main.section_of(_mid(_f, "chicane_in", "chicane_out")) == "night_market", "Market Street is not in Night Market")
	for nm: String in _main.marks:
		if _alt.marks.has(nm):
			var d: float = float(_alt.marks[nm]) - float(_main.marks[nm])
			var after: bool = float(_main.marks[nm]) > float(_f["fork_merge"])
			_check(absf(d - (_shift if after else 0.0)) < 1.0e-3, "mark '%s' is %.4f further on the alt lap" % [nm, d])
	var alt_sections := TaipeiLayout.sections(_alt)
	_check(alt_sections.size() == alt_want.size(), "sections(alt) has %d entries" % alt_sections.size())
	var covered := 0.0
	var has_skyway := false
	for sec: Dictionary in alt_sections:
		_check(absf(float(sec["s0"]) - covered) < 1.0e-3, "alt section '%s' does not follow the one before" % sec["name"])
		covered = sec["s1"]
		has_skyway = has_skyway or (sec["mark"] == TaipeiLayout.ALT_MARK and sec["name"] == TaipeiLayout.ALT_NAME)
	_check(absf(covered - _alt.length) < 1.0e-3, "sections(alt) do not cover the alt lap")
	_check(has_skyway, "sections(alt) has no Lantern Skyway")

	# display names for the marks of both laps
	var names: Dictionary = pl["section_names"]
	for t: TrackPath in [_main, _alt]:
		for nm: String in t.marks:
			_check(names.has(nm) and not String(names[nm]).is_empty(), "section_names has no name for '%s'" % nm)
	_check(names.get(TaipeiLayout.ALT_MARK, "") == "Lantern Skyway", "the skyway's display name is '%s'" % names.get(TaipeiLayout.ALT_MARK, ""))
	_check(names.get("night_market", "") == "Night Market", "night_market is called '%s'" % names.get("night_market", ""))


func _test_features() -> void:
	_in_order(_main, _f, MAIN_FEATURES, "main lap")
	_in_order(_alt, _af, ALT_FEATURES, "alt lap")
	for nm: String in STREET_FEATURES:
		_check(_f.has(nm), "main lap feature '%s' is missing" % nm)
		_check(not _af.has(nm), "the alt lap has Market Street's feature '%s'" % nm)
	# everything outside the fork is on both laps: at the same s before the split, at
	# main s + shift after the merge
	var spread := 0.0
	for nm: String in MAIN_FEATURES:
		if STREET_FEATURES.has(nm) or not _f.has(nm):
			continue
		if not _af.has(nm):
			_check(false, "alt lap feature '%s' is missing" % nm)
			continue
		var d: float = float(_af[nm]) - float(_f[nm])
		if float(_f[nm]) <= float(_f["fork_split"]):
			_check(absf(d) < 1.0e-3, "feature '%s' is at s %.4f on the main lap and %.4f on the alt lap" % [nm, float(_f[nm]), float(_af[nm])])
		else:
			spread = maxf(spread, absf(d - _shift))
			_check(absf(d - _shift) < 1.0e-3, "feature '%s': alt s - main s = %.4f, the shift is %.4f" % [nm, d, _shift])
	print("  shift (alt length - main length) %.4f m; features after the merge keep it to %.3f mm" % [_shift, spread * 1000.0])


func _in_order(t: TrackPath, feat: Dictionary, names: Array[String], tag: String) -> void:
	var prev := -1.0
	var prev_name := ""
	for nm: String in names:
		if not feat.has(nm):
			_check(false, "%s feature '%s' is missing" % [tag, nm])
			continue
		var s: float = feat[nm]
		_check(s >= 0.0 and s < t.length, "%s feature '%s' at s=%.1f is outside the lap" % [tag, nm, s])
		_check(s >= prev, "%s feature '%s' (s=%.1f) comes before '%s' (s=%.1f)" % [tag, nm, s, prev_name, prev])
		prev = s
		prev_name = nm


# two closed laps that are one road outside the fork (DESIGN.md section 12)
func _test_two_laps() -> void:
	var split: float = _fk["split"]
	var merge: float = _fk["merge_main"]
	var split_mark: float = _f["fork_split"]
	var merge_mark: float = _f["fork_merge"]
	print("  fork: split %.2f, gore %.2f / %.2f, join %.2f / %.2f, merge %.2f / %.2f (main / alt)" % [
			split, float(_fk["gore_main"]), float(_fk["gore_alt"]), float(_fk["join_main"]), float(_fk["join_alt"]),
			merge, float(_fk["merge_alt"])])
	_check(int(_fk["side"]) == 1, "the alt branch (Lantern Skyway) must leave on the right")
	# the centre lines part within the builder's spread before the first turn's mark
	# and are one again within it after the last turn's end
	_check(split >= split_mark - SPREAD - 0.5 and split <= split_mark, "split measured at %.2f, the mark is at %.2f" % [split, split_mark])
	_check(merge >= merge_mark and merge <= merge_mark + SPREAD + 0.5, "merge measured at %.2f, the mark is at %.2f" % [merge, merge_mark])
	_check(absf(float(_af["fork_split"]) - split_mark) < 1.0e-3, "fork_split is not the same s on both laps")
	_check(absf(float(_af["fork_merge"]) - merge_mark - _shift) < 1.0e-3, "fork_merge: alt s - main s = %.4f, the shift is %.4f" % [
			float(_af["fork_merge"]) - merge_mark, _shift])
	_check(split > 100.0 and merge < _main.length - 100.0, "the fork must not straddle s = 0")

	# 300 probe points on the shared road: 150 before the real split, 150 after the
	# real merge. Same road: position, along-track, frame, width.
	var before := 0.0
	var after := 0.0
	var along := 0.0
	var frame := 0.0
	var width := 0.0
	for k in 300:
		var s: float
		var sa: float
		if k < 150:
			s = lerpf(0.0, split_mark - SPREAD - 0.5, k / 149.0)
			sa = s
		else:
			s = lerpf(merge_mark + SPREAD + 0.5, _main.length - 0.01, (k - 150) / 149.0)
			sa = s + _shift
		var d := _alt.pos_at(sa) - _main.pos_at(s)
		if k < 150:
			before = maxf(before, d.length())
		else:
			after = maxf(after, d.length())
		along = maxf(along, absf(d.dot(_main.fwd_at(s))))
		frame = maxf(frame, maxf(_alt.fwd_at(sa).angle_to(_main.fwd_at(s)), _alt.up_at(sa).angle_to(_main.up_at(s))))
		width = maxf(width, absf(_alt.half_width_at(sa) - _main.half_width_at(s)))
	var scan := Report.measure_agreement(_main, _alt, _fk, 1.0)
	before = maxf(before, float(scan["before"]))
	after = maxf(after, float(scan["after"]))
	print("  shared road (300 probes and every metre): %.3f mm apart before the split, %.3f mm after the merge; along the road %.3f mm; frames %.4f deg" % [
			before * 1000.0, after * 1000.0, along * 1000.0, rad_to_deg(frame)])
	_check(before < 0.0005, "the laps are %.3f mm apart before the split" % (before * 1000.0))
	_check(after < 0.002, "the laps are %.3f mm apart after the merge" % (after * 1000.0))
	_check(along < 0.001, "s on the alt lap is off by %.3f mm against s + shift" % (along * 1000.0))
	_check(rad_to_deg(frame) < 0.3, "the frames of the two laps differ by %.3f deg on the shared road" % rad_to_deg(frame))
	# (where the width blends, the two laps sample the blend at different places)
	_check(width < 0.005, "the half-widths of the two laps differ by %.4f m on the shared road" % width)

	# how the two branches arrive at the merge: the raw turtle transforms (open builds
	# of the two programs up to the merge), then the two closed laps
	var e := Report.merge_residual(TaipeiLayout.P)
	var pos_err := Vector3(e[0], e[1], e[2]).length()
	var ang_err := rad_to_deg(maxf(absf(e[3]), maxf(absf(e[4]), absf(e[5]))) / Report.ARM)
	print("  branches at the merge: %.3f mm apart (right %.3f up %.3f forward %.3f), %.5f deg; alt branch %.4f m of turtle longer" % [
			pos_err * 1000.0, e[0] * 1000.0, e[1] * 1000.0, e[2] * 1000.0, ang_err, Report.branch_difference(TaipeiLayout.P)])
	_check(pos_err < 0.001, "the branches arrive %.3f mm apart" % (pos_err * 1000.0))
	_check(ang_err < 0.01, "the branches arrive %.4f deg apart" % ang_err)
	# the two branches differ by a whole number of builder steps, so the road after the
	# merge falls on the same steps in both laps
	_check(absf(e[6]) < 0.001, "the branches differ by %.4f m of turtle: %.3f mm off a whole number of builder steps" % [
			Report.branch_difference(TaipeiLayout.P), e[6] * 1000.0])
	var sm := merge_mark + TaipeiLayout.FRAGMENT_PROBE
	var sa2 := float(_af["fork_merge"]) + TaipeiLayout.FRAGMENT_PROBE
	_check(_alt.pos_at(sa2).distance_to(_main.pos_at(sm)) < 0.001, "the closed laps are %.3f mm apart just past the merge" % (
			_alt.pos_at(sa2).distance_to(_main.pos_at(sm)) * 1000.0))
	_check(rad_to_deg(_alt.fwd_at(sa2).angle_to(_main.fwd_at(sm))) < 0.01, "the closed laps point %.4f deg apart just past the merge" %
			rad_to_deg(_alt.fwd_at(sa2).angle_to(_main.fwd_at(sm))))
	_check(absf(_main.pos_at(sm).y) < 0.01 and absf(_alt.pos_at(sa2).y) < 0.01, "the merge is not at street level")


# the Y of the fork: flat and full width where the roads overlap, an island between them
func _test_fork_shape() -> void:
	var split_real := float(_f["fork_split"]) - SPREAD
	# gores within 60 m of the split, joins within 60 m of the merge
	_check(float(_fk["gore_main"]) - split_real <= 60.0 and float(_fk["gore_alt"]) - split_real <= 60.0, "the roads separate %.1f m after the split" % (
			float(_fk["gore_alt"]) - split_real))
	_check(float(_f["fork_merge"]) + SPREAD - float(_fk["join_main"]) <= 60.0, "the roads meet %.1f m before the merge" % (
			float(_f["fork_merge"]) + SPREAD - float(_fk["join_main"])))
	# through the zones and 10 m beyond the gores: flat, half-width 8, on the road, a
	# rail on the outer side (the inner edge is a rail, or soft once TrackFork marked it)
	var zones: Array = [
		[_main, split_real, float(_fk["gore_main"]) + 10.0, -1, "main lap, split"],
		[_main, float(_fk["join_main"]) - 10.0, float(_f["fork_merge"]) + SPREAD, -1, "main lap, merge"],
		[_alt, split_real, float(_fk["gore_alt"]) + 10.0, 1, "alt lap, split"],
		[_alt, float(_fk["join_alt"]) - 10.0, float(_af["fork_merge"]) + SPREAD, 1, "alt lap, merge"]]
	for z: Array in zones:
		var t: TrackPath = z[0]
		var outer: int = z[3]
		var bad := ""
		var s: float = z[1]
		while s <= float(z[2]) and bad.is_empty():
			var i := t.index_at(s)
			var outer_byte: int = t.wall_l[i] if outer < 0 else t.wall_r[i]
			var inner_byte: int = t.wall_r[i] if outer < 0 else t.wall_l[i]
			if absf(t.half_width_at(s) - 8.0) > 0.005:
				bad = "half-width %.3f" % t.half_width_at(s)
			elif absf(t.pos_at(s).y) > 0.02 or t.up_at(s).angle_to(Vector3.UP) > deg_to_rad(0.2):
				bad = "not flat (y %.3f)" % t.pos_at(s).y
			elif t.surface[i] == 0 or outer_byte != 1:
				bad = "no rail on the outer side"
			elif inner_byte != 1 and inner_byte != 2:
				bad = "inner edge is open"
			s += 0.5
		_check(bad.is_empty(), "overlap zone (%s): %s at s=%.1f" % [z[4], bad, s])
	# the chase camera looks up to 19 m ahead along the kart's lap: no branch changes
	# height within 20 m of a gore or a join
	for z: Array in [[_main, float(_fk["gore_main"]), float(_fk["join_main"]), float(_fk["merge_main"])],
			[_alt, float(_fk["gore_alt"]), float(_fk["join_alt"]), float(_fk["merge_alt"])]]:
		var t: TrackPath = z[0]
		var worst := 0.0
		var s := split_real
		while s <= float(z[3]):
			if s <= float(z[1]) + 20.0 or s >= float(z[2]) - 20.0:
				worst = maxf(worst, absf(t.pos_at(s).y))
			s += 0.5
		_check(worst < 0.02, "a branch is %.2f m off street level within 20 m of a gore" % worst)

	# between the gores the two roads are compared with each other (clearance_report
	# only looks at one lap): edge to edge, seen in the main road's frame
	var isl := Report.measure_island(_main, _alt, _fk, 20.0)
	var rows: Array = isl["rows"]
	var overlap := 0.0
	for row: Dictionary in rows:
		overlap = minf(overlap, float(row["island"]))
	print("  branches: centre lines up to %.2f m apart; 20 m apart from %.0f m past the gore to %.0f m before the join; island up to %.2f m wide, at least %.2f m there" % [
			float(isl["centre_max"]), float(isl["apart_s0"]) - float(_fk["gore_alt"]), float(_fk["join_alt"]) - float(isl["apart_s1"]),
			float(isl["island_max"]), float(isl["island_min"])])
	_check(float(isl["centre_max"]) >= 22.0, "the branches are only %.1f m apart (centre lines) at their widest" % float(isl["centre_max"]))
	_check(overlap > -0.3, "the two roads overlap by %.2f m between the gores" % -overlap)
	_check(float(isl["apart_s0"]) >= 0.0 and float(isl["apart_s0"]) - float(_fk["gore_alt"]) <= 20.0, "the branches take %.0f m past the gore to be 20 m apart" % (
			float(isl["apart_s0"]) - float(_fk["gore_alt"])))
	_check(float(_fk["join_alt"]) - float(isl["apart_s1"]) <= 20.0, "the branches come within 20 m of each other %.0f m before the join" % (
			float(_fk["join_alt"]) - float(isl["apart_s1"])))
	_check(float(isl["island_min"]) >= 5.0, "the island between the branches narrows to %.2f m where the centre lines are 20 m apart" % float(isl["island_min"]))
	# and the roads are one above the other nowhere: the skyway's roofs stand north of the street
	for row: Dictionary in rows:
		if float(row["y"]) > 1.0:
			_check(float(row["island"]) >= 5.0, "the raised skyway is only %.2f m beside Market Street at alt s=%.0f" % [float(row["island"]), float(row["s_alt"])])
			break


func _test_widths() -> void:
	_check(absf(_main.half_width_at(0.0) - 10.0) < 0.005, "the Neon Boulevard is not 10 m wide at the line")
	_range(_main, float(_f["hair_in"]), float(_f["hair_out"]), 10.0, "the Dragon Hairpin")
	for pair: Array in [[_main, _f], [_alt, _af]]:
		_range(pair[0], float(pair[1]["bridge_in"]), float(pair[1]["bridge_out"]), 6.0, "the Koi Bridge")
		_range(pair[0], float(pair[1]["gate_in"]), float(pair[1]["garden_out"]), 8.0, "Dragon Gate to the garden")
		_range(pair[0], float(pair[1]["sky_in"]), float(pair[1]["market_arch"]), 8.0, "Sky Bridge to the market")
		_range(pair[0], float(pair[1]["loop_in"]), float(pair[1]["turn_out"]), 8.0, "Ferris Loop to the Scooter Turn")
	_range(_main, float(_f["chicane_in"]) - 10.0, float(_f["chicane_out"]), 6.5, "Market Street")
	_range(_alt, float(_af["open_in"]), float(_af["open_out"]), 6.0, "the skyway's open roof")
	_range(_alt, float(_af["ramp_up_in"]), float(_af["landing"]) + 30.0, 8.0, "the skyway from the ramp to the landing")


func _range(t: TrackPath, s0: float, s1: float, want: float, what: String) -> void:
	var s := s0
	while s <= s1:
		if absf(t.half_width_at(s) - want) > 0.005:
			_check(false, "%s: half-width %.3f at s=%.1f, want %.1f" % [what, t.half_width_at(s), s, want])
			return
		s += 1.0


# rails everywhere there is road, except on the Koi Bridge and the skyway's open roof
func _test_rails() -> void:
	var laps: Array = [
		[_main, [Vector2(float(_f["bridge_in"]), float(_f["bridge_out"]))], _f, float(_fk["gore_main"]), float(_fk["join_main"]), "main lap"],
		[_alt, [Vector2(float(_af["bridge_in"]), float(_af["bridge_out"])), Vector2(float(_af["open_in"]), float(_af["open_out"]))], _af,
				float(_fk["gore_alt"]), float(_fk["join_alt"]), "alt lap"]]
	for lap: Array in laps:
		var t: TrackPath = lap[0]
		var open_spans: Array = lap[1]
		var feat: Dictionary = lap[2]
		var zone_a := Vector2(float(feat["fork_split"]) - SPREAD - 1.5, float(lap[3]) + 1.5)
		var zone_b := Vector2(float(lap[4]) - 1.5, float(feat["fork_merge"]) + SPREAD + 1.5)
		var missing := 0
		var extra := 0
		var stray_soft := 0
		var open_len := PackedFloat32Array()
		open_len.resize(open_spans.size())
		for i in t.count:
			var mid := (i + 0.5) * t.ds
			var wl: int = t.wall_l[i]
			var wr: int = t.wall_r[i]
			if t.surface[i] == 0:
				_check(wl == 0 and wr == 0, "%s: rail over the gap at s=%.0f" % [lap[5], mid])
				continue
			_check(wl <= 2 and wr <= 2, "%s: unknown wall byte at s=%.0f" % [lap[5], mid])
			var in_open := -1
			var at_edge := false
			for k in open_spans.size():
				var span: Vector2 = open_spans[k]
				if mid > span.x and mid < span.y:
					in_open = k
				# an interval that straddles the end of a stretch may go either way
				at_edge = at_edge or absf(mid - span.x) <= t.ds or absf(mid - span.y) <= t.ds
			if in_open >= 0:
				if not at_edge and (wl != 0 or wr != 0):
					extra += 1
				if wl == 0 and wr == 0:
					open_len[in_open] += t.ds
				continue
			if at_edge:
				continue
			# a soft edge (2) is neither a rail nor open; only a fork's overlap zone may have one
			var in_zone := (mid >= zone_a.x and mid <= zone_a.y) or (mid >= zone_b.x and mid <= zone_b.y)
			for byte: int in [wl, wr]:
				if byte == 0:
					missing += 1
				elif byte == 2 and not in_zone:
					stray_soft += 1
		_check(missing == 0, "%s: %d road intervals outside the open stretches have a rail missing" % [lap[5], missing])
		_check(extra == 0, "%s: %d intervals of an open stretch have a rail" % [lap[5], extra])
		_check(stray_soft == 0, "%s: %d soft edges outside the fork's overlap zones" % [lap[5], stray_soft])
		_check(open_len[0] >= 68.0, "%s: the Koi Bridge has only %.0f m without rails" % [lap[5], open_len[0]])
		if open_len.size() > 1:
			_check(open_len[1] >= 48.0, "the skyway's open roof has only %.0f m without rails" % open_len[1])
			print("  rails: none for %.0f m (Koi Bridge) and %.0f m (the skyway's roof), everywhere else on both sides" % [open_len[0], open_len[1]])


func _test_sky_bridge() -> void:
	var t := _main
	var deck0: float = _f["deck_in"]
	var deck1: float = _f["deck_out"]
	_check(deck1 - deck0 >= 60.0, "the deck is only %.0f m long" % (deck1 - deck0))
	var lo := INF
	var hi := -INF
	var tilt := 0.0
	var s := deck0 + SPREAD + 1.0
	while s <= deck1 - SPREAD - 1.0:
		lo = minf(lo, t.pos_at(s).y)
		hi = maxf(hi, t.pos_at(s).y)
		tilt = maxf(tilt, rad_to_deg(t.up_at(s).angle_to(Vector3.UP)))
		_check(t.fwd_at(s).x > 0.9999, "the deck does not run east at s=%.0f" % s)
		s += 1.0
	print("  Sky Bridge: deck %.2f .. %.2f m up, level to %.3f deg" % [lo, hi, tilt])
	_check(lo >= 75.0 and hi <= 90.0, "the deck is %.1f .. %.1f m up, want 75..90" % [lo, hi])
	_check(hi - lo < 0.02 and tilt < 0.1, "the deck is not level (%.3f m, %.2f deg)" % [hi - lo, tilt])
	# straight up the west face of the first tower, straight down the east face of the second
	var up_mid := _mid(_f, "sky_up_in", "sky_up_out")
	var down_mid := _mid(_f, "sky_down_in", "sky_down_out")
	_check(t.fwd_at(up_mid).y > 0.999 and t.up_at(up_mid).x < -0.999, "the climb is not vertical with the road facing west")
	_check(t.fwd_at(down_mid).y < -0.999 and t.up_at(down_mid).x > 0.999, "the descent is not vertical with the road facing east")
	_check(float(_f["sky_up_out"]) - float(_f["sky_up_in"]) >= 30.0, "the vertical climb is short")
	# and back on the street, heading east as before, all the way to the fork
	var after := float(_f["sky_out"]) + SPREAD + 2.0
	_check(absf(t.pos_at(after).y) < 0.05, "the road is %.3f m off street level after the Sky Bridge" % t.pos_at(after).y)
	_check(t.fwd_at(after).x > 0.99999 and t.up_at(after).y > 0.99999, "the road does not come off the Sky Bridge level and heading east")
	_check(t.fwd_at(float(_f["sky_in"]) - SPREAD - 2.0).x > 0.99999, "the road does not run east into the Sky Bridge")
	var worst := 0.0
	s = after
	while s <= float(_f["fork_split"]):
		worst = maxf(worst, absf(t.pos_at(s).y))
		s += 1.0
	_check(worst < 0.05, "the road is %.3f m off street level between the Sky Bridge and the fork" % worst)


# --- the skyway's gap --------------------------------------------------------

func _test_jump() -> void:
	_check(_main.gaps().is_empty(), "the main lap has a gap")
	var gaps := _alt.gaps()
	_check(gaps.size() == 1, "the alt lap has %d gaps, want one" % gaps.size())
	if gaps.size() != 1:
		return
	var t := _alt
	var s0: float = gaps[0]["s0"]
	var s1: float = gaps[0]["s1"]
	_check(s1 - s0 >= 12.0 and s1 - s0 <= 14.01, "the gap is %.2f m, want 12..14" % (s1 - s0))
	_check(t.section_of(s0) == TaipeiLayout.ALT_MARK, "the gap is not on the Lantern Skyway")
	_check(s0 > float(_af["kicker"]) and s1 < float(_af["open_in"]), "the gap is not between the kicker and the open roof")
	_check(absf(s0 - float(_af["gap"])) <= t.ds and absf(s1 - float(_af["landing"])) <= t.ds, "the gap is not between the features gap and landing")
	# a kicker before the lip, the road missing over a crest, a landing that falls away
	_check(t.fwd_at(s0).y > 0.1, "the lip does not climb")
	_check(t.curv_pitch_at((s0 + s1) * 0.5) < 0.0, "the gap is not over a crest")
	_check(t.pos_at(s1).y < t.pos_at(s0).y and t.fwd_at(s1 + 3.0).y < -0.08, "the landing does not fall away")
	# railed road right up to the lip
	var q := s0 - 12.0
	while q <= s0 - 0.5:
		_check(t.has_surface(q) and t.has_wall(q, -1) and t.has_wall(q, 1), "no railed road before the lip at s=%.1f" % q)
		q += 0.5
	for v: float in [TOP_SPEED, PAD_SPEED, OVERDRIVE_SPEED]:
		for x0: float in [0.0, -5.0, 5.0]:
			var res := CoilspireLayout.simulate_jump(t, s0, v, false, x0)
			var tag := "jump at %.0f m/s, x=%.0f" % [v, x0]
			if not res["landed"]:
				_check(false, tag + ": does not land (s=%.1f h=%.2f after %.2f s)" % [float(res["s"]), float(res["h"]), float(res["time"])])
				continue
			var touch: float = res["s"]
			_check(touch >= s1, tag + ": lands before the road resumes")
			# railed road after the touchdown point: 20 m, or 10 m for a kart in Overdrive
			var need := 10.0 if v == OVERDRIVE_SPEED else 20.0
			var ok_len := 0.0
			while ok_len < need:
				var at := touch + ok_len
				if not (t.has_surface(at) and t.has_wall(at, -1) and t.has_wall(at, 1)):
					break
				ok_len += 0.5
			_check(ok_len >= need, tag + ": only %.1f m of railed road after touchdown" % ok_len)
			_check(absf(float(res["x"])) <= t.half_width_at(touch) - 1.0, tag + ": lands at x=%.1f on a road %.1f wide" % [float(res["x"]), t.half_width_at(touch)])
			if x0 == 0.0:
				print("  gap %.0f..%.0f (%.1f m) at %.0f m/s: %.2f s in the air, peak h %.2f m, lands %.1f m past the far edge" % [
						s0, s1, s1 - s0, v, float(res["time"]), float(res["peak"]), touch - s1])
			if v == TOP_SPEED and x0 == 0.0:
				# with margin: an unboosted kart comes down past the far edge, not onto it
				_check(float(res["peak"]) >= 0.2 and touch - s1 >= 0.5, tag + ": only just makes it (peak h %.2f, %.1f m past the edge)" % [
						float(res["peak"]), touch - s1])
	# it is a real gap: a slow kart falls in
	_check(not CoilspireLayout.simulate_jump(t, s0, 22.0)["landed"], "the gap can be crossed at 22 m/s")
	var v_min := TOP_SPEED
	while v_min > 10.0 and CoilspireLayout.simulate_jump(t, s0, v_min - 1.0)["landed"]:
		v_min -= 1.0
	print("  the gap clears from %.0f m/s up" % v_min)
	_check(v_min >= 30.0 and v_min <= 34.0, "the gap clears from %.0f m/s, want 30..34" % v_min)
	# a kart that misses is put back 6 m past the far edge of the gap (DESIGN.md
	# section 6, step 7): there must be full-width, railed road from there on
	q = s1 + 6.0
	while q <= s1 + 26.0:
		if not (t.has_surface(q) and t.has_wall(q, -1) and t.has_wall(q, 1) and t.half_width_at(q) >= 7.95):
			_check(false, "a kart that misses the gap respawns at s=%.1f, but the road at s=%.1f is not full-width and railed" % [s1 + 6.0, q])
			break
		q += 0.5
	# the roof without rails comes after the landing zone, not at it
	_check(float(_af["open_in"]) - s1 >= 40.0, "the open roof begins %.0f m after the gap" % (float(_af["open_in"]) - s1))


func _test_batteries(batteries: Array) -> void:
	var cells := 0
	var power := 0
	var airborne := 0
	var world: Array[Vector3] = []
	var gap := {}
	if _alt.gaps().size() == 1:
		gap = _alt.gaps()[0]
	for i in batteries.size():
		var b: Dictionary = batteries[i]
		var on_alt := b.has("fork")
		var t := _alt if on_alt else _main
		var s: float = b["s"]
		var x: float = b["x"]
		var h: float = b["h"]
		var kind: int = b["kind"]
		var tag := "battery %d (%s, %s s=%.0f)" % [i, b.get("where", "?"), "alt" if on_alt else "main", s]
		_check(not on_alt or int(b["fork"]) == 0, tag + ": fork must be 0")
		_check(kind == 0 or kind == 1, tag + ": kind must be 0 or 1")
		_check(s >= 0.0 and s < t.length, tag + ": s outside the lap")
		_check(b.get("where", "") == t.section_of(s), tag + ": 'where' is not its section (%s)" % t.section_of(s))
		_check(not _in_zone(on_alt, s, s), tag + ": inside an overlap zone of the fork")
		# a battery on the alt lap must be on the alt branch, where only that lap has road
		if on_alt:
			_check(s > float(_fk["gore_alt"]) and s < float(_fk["join_alt"]), tag + ": on the alt lap but not on its branch")
		if kind == 0:
			cells += 1
		else:
			power += 1
		if t.has_surface(s):
			_check(absf(x) <= t.half_width_at(s) - 0.8, tag + ": x %.1f is off the road (half-width %.1f)" % [x, t.half_width_at(s)])
			_check(h >= 0.6 and h <= 1.6, tag + ": h %.2f is not at kart height" % h)
		else:
			# deliberately in the air: the Power Cell on the flight path over the skyway's gap
			airborne += 1
			_check(kind == 1 and on_alt, tag + ": only the skyway's Power Cell may hang over a gap")
			_check(absf(x) <= t.half_width_at(s) - 0.8, tag + ": x %.1f is beside the road line" % x)
			_check(not gap.is_empty() and s > float(gap["s0"]) and s < float(gap["s1"]), tag + ": no road here and not over the gap")
			if not gap.is_empty():
				var miss := INF
				for q: Vector2 in CoilspireLayout.simulate_jump(t, float(gap["s0"]), TOP_SPEED, true, x)["path"]:
					miss = minf(miss, Vector2(q.x - s, q.y - h).length())
				print("  the mid-air Power Cell hangs at h %.2f, %.2f m from the flight path at 40 m/s" % [h, miss])
				_check(miss <= 0.3, tag + ": %.2f m from the unboosted flight path" % miss)
		world.append(t.to_world(s, x, h))
	for i in world.size():
		for j in range(i + 1, world.size()):
			_check(world[i].distance_to(world[j]) >= 5.0, "batteries %d and %d are closer than 5 m" % [i, j])
	print("  batteries: %d Cells, %d Power Cells (%d in mid-air)" % [cells, power, airborne])
	_check(cells >= 16 and cells <= 22, "%d Cells, want 16..22" % cells)
	_check(power >= 5 and power <= 6, "%d Power Cells, want 5..6" % power)
	# the Power Cells the brief names
	var loop_top := _mid(_f, "loop_in", "loop_out")
	_check(_power_near(batteries, false, loop_top, 6.0, 0.0, 99.0), "no Power Cell at the top of the Ferris Loop")
	_check(airborne == 1, "no Power Cell in mid-air over the skyway's gap")
	_check(_power_near(batteries, false, _mid(_f, "bridge_in", "bridge_out"), 35.0, 0.0, 1.0), "no Power Cell on the open edge of the Koi Bridge")
	_check(_power_near(batteries, false, _mid(_f, "hair_in", "hair_out"), 10.0, 1.0, 2.0), "no Power Cell deep in the hairpin apex (inside, within 2 m of the rail)")
	_check(_power_near(batteries, false, _mid(_f, "river_in", "river_out"), 30.0, 1.0, 1.0), "no Power Cell against the inner rail of the Riverside Sweep")
	# Cells where the brief puts them
	_check(_cells_between(batteries, false, _f["gate_in"], _f["gate_out"]) >= 2, "no Cells through the Dragon Gate")
	_check(_cells_between(batteries, false, _f["garden_1"], _f["garden_out"]) >= 3, "no Cells on the garden's apexes")
	_check(_cells_between(batteries, false, _f["street_in"], _f["street_out"]) >= 3, "Market Street needs Cells")
	_check(_cells_between(batteries, true, _af["open_in"], _af["open_out"]) >= 2, "the skyway's open roof needs Cells")
	_check(_cells_between(batteries, false, _f["street_in"], _f["street_out"]) > _cells_between(batteries, true, _af["fork_split"], _af["fork_merge"]),
			"Market Street must have more Cells than the skyway")
	# alternating sides in Market Street
	var last_side := 0.0
	var flips := 0
	for b: Dictionary in batteries:
		if not b.has("fork") and int(b["kind"]) == 0 and float(b["s"]) > float(_f["street_in"]) and float(b["s"]) < float(_f["street_out"]):
			if last_side != 0.0 and signf(b["x"]) != last_side:
				flips += 1
			last_side = signf(b["x"])
	_check(flips >= 2, "Market Street's Cells do not alternate sides")


# true if [s0, s1] on that lap touches an overlap zone of the fork, ZONE_CLEAR included.
# A zone runs from the real split (6 m before the mark) to the gore, and from the join
# to the real merge.
func _in_zone(on_alt: bool, s0: float, s1: float) -> bool:
	var feat := _af if on_alt else _f
	var gore: float = _fk["gore_alt"] if on_alt else _fk["gore_main"]
	var join: float = _fk["join_alt"] if on_alt else _fk["join_main"]
	var a0 := float(feat["fork_split"]) - SPREAD - ZONE_CLEAR
	var a1 := gore + ZONE_CLEAR
	var b0 := join - ZONE_CLEAR
	var b1 := float(feat["fork_merge"]) + SPREAD + ZONE_CLEAR
	return (s1 >= a0 and s0 <= a1) or (s1 >= b0 and s0 <= b1)


# a Power Cell on that lap within `within` metres of s; side > 0: on the right half;
# edge > 0: no further than that from the road's edge
func _power_near(batteries: Array, on_alt: bool, s: float, within: float, side: float, edge: float) -> bool:
	var t := _alt if on_alt else _main
	for b: Dictionary in batteries:
		if int(b["kind"]) != 1 or b.has("fork") != on_alt or absf(t.s_diff(b["s"], s)) > within:
			continue
		if side > 0.0 and float(b["x"]) <= 0.0:
			continue
		if t.half_width_at(b["s"]) - absf(float(b["x"])) <= edge:
			return true
	return false


func _cells_between(batteries: Array, on_alt: bool, s0: float, s1: float) -> int:
	var n := 0
	for b: Dictionary in batteries:
		if int(b["kind"]) == 0 and b.has("fork") == on_alt and float(b["s"]) >= s0 and float(b["s"]) <= s1:
			n += 1
	return n


func _test_pads(pads: Array) -> void:
	_check(pads.size() >= 6 and pads.size() <= 9, "%d boost pads, want 6..9" % pads.size())
	for i in pads.size():
		var p: Dictionary = pads[i]
		var on_alt := p.has("fork")
		var t := _alt if on_alt else _main
		var s0: float = p["s0"]
		var s1: float = p["s1"]
		var x: float = p["x"]
		var hw: float = p["half_width"]
		var tag := "pad %d (%s, %s s=%.0f)" % [i, p.get("where", "?"), "alt" if on_alt else "main", s0]
		_check(not on_alt or int(p["fork"]) == 0, tag + ": fork must be 0")
		_check(s0 >= 0.0 and s1 > s0 and s1 < t.length, tag + ": bad s range")
		_check(s1 - s0 >= 8.0 and s1 - s0 <= 24.0, tag + ": length %.1f" % (s1 - s0))
		_check(hw >= 2.0, tag + ": too narrow")
		_check(p.get("where", "") == t.section_of(s0) and t.section_of(s0) == t.section_of(s1), tag + ": 'where' is not its section")
		_check(not _in_zone(on_alt, s0, s1), tag + ": inside an overlap zone of the fork")
		if on_alt:
			_check(s0 > float(_fk["gore_alt"]) and s1 < float(_fk["join_alt"]), tag + ": on the alt lap but not on its branch")
		var s := s0
		while s <= s1:
			if not t.has_surface(s):
				_check(false, tag + ": no road at s=%.1f" % s)
				break
			if absf(x) + hw > t.half_width_at(s) - 0.4:
				_check(false, tag + ": sticks out of the road at s=%.1f" % s)
				break
			if t.wall_l[t.index_at(s)] != 1 or t.wall_r[t.index_at(s)] != 1:
				_check(false, tag + ": on a stretch without rails")
				break
			s += 0.5
		# in lap order on its own lap, with room between two pads
		for j in range(i + 1, pads.size()):
			var o: Dictionary = pads[j]
			if o.has("fork") == on_alt:
				_check(float(o["s0"]) > s1 + 20.0, tag + ": pad %d follows too closely or out of order" % j)
	print("  boost pads: %d" % pads.size())
	_check(_pads_between(pads, false, _main.marks["sky_bridge"], _f["sky_in"]) == 1, "no pad on the run-up to the Sky Bridge")
	_check(_pads_between(pads, false, _f["street_in"], _f["street_out"]) == 1, "no pad in Market Street")
	_check(_pads_between(pads, true, float(_af["ramp_up_in"]) - 15.0, _af["roof_in"]) == 1, "no pad up the skyway's ramp")
	_check(_pads_between(pads, false, _main.marks["ferris_loop"], _f["loop_in"]) == 1, "no pad into the Ferris Loop")
	_check(_pads_between(pads, false, _f["run_in"], _f["hair_in"]) == 2, "the Dragon Run needs two pads")


func _pads_between(pads: Array, on_alt: bool, s0: float, s1: float) -> int:
	var n := 0
	for p: Dictionary in pads:
		if p.has("fork") == on_alt and float(p["s0"]) >= s0 and float(p["s1"]) <= s1:
			n += 1
	return n


func _test_grid(slots: Array) -> void:
	var t := _main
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
	# pole on the outside of turn 1 (a right-hander): the left
	if not slots.is_empty():
		_check(float(slots[0]["x"]) < 0.0, "pole position is not on the left")


func _test_hints() -> void:
	var hm := TaipeiLayout.drive_hints(_main)
	var ha := TaipeiLayout.drive_hints(_alt)
	# no rails: the Koi Bridge on both laps, the open roof on the alt lap
	var nm: Array = hm["no_rail"]
	var na: Array = ha["no_rail"]
	_check(nm.size() == 1, "main lap: expected one stretch without rails, got %d" % nm.size())
	_check(na.size() == 2, "alt lap: expected two stretches without rails, got %d" % na.size())
	if nm.size() == 1:
		_check(absf(float(nm[0]["s0"]) - float(_f["bridge_in"])) <= 1.5 and absf(float(nm[0]["s1"]) - float(_f["bridge_out"])) <= 1.5,
				"the main lap's no-rail stretch is not the Koi Bridge")
		_check(absf(float(nm[0]["half_width"]) - 6.0) < 0.01, "the Koi Bridge hint is not 6 m wide")
	if na.size() == 2:
		_check(absf(float(na[1]["s0"]) - float(_af["open_in"])) <= 1.5 and absf(float(na[1]["s1"]) - float(_af["open_out"])) <= 1.5,
				"the alt lap's second no-rail stretch is not the open roof")
	# gaps: none on the main lap, the skyway's on the alt lap
	_check((hm["gaps"] as Array).is_empty(), "the main lap's hints list a gap")
	var gaps: Array = ha["gaps"]
	_check(gaps.size() == 1, "the alt lap's hints list %d gaps" % gaps.size())
	for g: Dictionary in gaps:
		_check(float(g["min_speed"]) >= 30.0 and float(g["min_speed"]) <= 34.0, "gap min_speed %.0f" % float(g["min_speed"]))
		_check(float(g["land_s"]) > float(g["s1"]), "gap land_s is not past the gap")
		_check(float(g["pad_land_s"]) > float(g["land_s"]), "a boosted kart should land further")
	# corners: every real bend of that lap, in lap order, turning the right way
	var want_main := {"dragon_gate": 1, "garden_1": -1, "garden_2": 1, "garden_3": -1, "riverside": 1,
			"fork_out_1": -1, "fork_out_2": 1, "chicane_1": -1, "chicane_2": 1, "chicane_3": -1,
			"chicane_4": -1, "chicane_5": 1, "chicane_6": -1, "fork_back_1": 1, "fork_back_2": -1, "scooter": -1, "hairpin": 1}
	var want_alt := {"dragon_gate": 1, "garden_1": -1, "garden_2": 1, "garden_3": -1, "riverside": 1,
			"fork_out_1": 1, "fork_out_2": -1, "fork_back_1": -1, "fork_back_2": 1, "scooter": -1, "hairpin": 1}
	for pair: Array in [[hm, want_main, _main, "main"], [ha, want_alt, _alt, "alt"]]:
		var want: Dictionary = pair[1]
		var t: TrackPath = pair[2]
		var corners: Array = pair[0]["corners"]
		_check(corners.size() == want.size(), "%s lap: %d corner hints, want %d" % [pair[3], corners.size(), want.size()])
		var prev := -1.0
		for c: Dictionary in corners:
			var corner: String = c["name"]
			_check(want.has(corner), "%s lap: unexpected corner '%s'" % [pair[3], corner])
			_check(float(c["s0"]) >= prev and float(c["s1"]) > float(c["s0"]), "%s lap: corner '%s' is out of order" % [pair[3], corner])
			prev = c["s1"]
			_check(float(c["radius"]) >= (50.0 if corner.begins_with("fork_") else 26.0), "%s lap: corner %s radius %.1f" % [pair[3], corner, float(c["radius"])])
			_check(c["section"] == t.section_of((float(c["s0"]) + float(c["s1"])) * 0.5), "%s lap: corner %s has the wrong section" % [pair[3], corner])
			if want.has(corner):
				_check(int(c["dir"]) == int(want[corner]), "%s lap: corner %s turns the wrong way" % [pair[3], corner])
		# blind: the two crests of the Sky Bridge
		var blind: Array = pair[0]["blind"]
		_check(blind.size() == 2, "%s lap: %d blind stretches, want the two crests of the Sky Bridge" % [pair[3], blind.size()])
		for b: Dictionary in blind:
			var mid := (float(b["s0"]) + float(b["s1"])) * 0.5
			_check(t.section_of(mid) == "sky_bridge" and t.curv_pitch_at(mid) < -0.04, "%s lap: a blind stretch is not a crest of the Sky Bridge" % pair[3])
			_check(float(b["s1"]) - float(b["s0"]) > 20.0, "%s lap: a blind stretch is too short" % pair[3])
		_check((pair[0]["inverted"] as Array).is_empty(), "%s lap: nothing should be listed as inverted" % pair[3])


# the beats of the brief that are about shape rather than limits
func _test_brief() -> void:
	var t := _main
	var north := Vector3(0.0, 0.0, -1.0)
	var east := Vector3(1.0, 0.0, 0.0)
	var south := Vector3(0.0, 0.0, 1.0)
	var west := Vector3(-1.0, 0.0, 0.0)
	# 1. Neon Boulevard: 150 m after the line, straight
	_check(float(t.marks["dragon_gate"]) >= 149.9, "the boulevard is only %.0f m after the line" % float(t.marks["dragon_gate"]))
	# 2. Dragon Gate: a banked right-hander, north to east
	var gate_mid := _mid(_f, "gate_in", "gate_out")
	_check(t.fwd_at(float(_f["gate_in"]) - 8.0).dot(north) > 0.9999 and t.fwd_at(float(_f["gate_out"]) + 8.0).dot(east) > 0.9999, "Dragon Gate does not turn north to east")
	_check(float(_f["gate_out"]) - float(_f["gate_in"]) >= 100.0, "Dragon Gate is short")
	_check(_bank_into(t, gate_mid) >= 10.0 and t.curv_yaw_at(gate_mid) < 0.0, "Dragon Gate is not a right-hander banked into the turn (%.1f deg)" % _bank_into(t, gate_mid))
	# 3. Lantern Temple: up the steps onto a terrace, straight through the hall
	var terrace := t.pos_at(float(_f["hall_in"]) + 8.0).y
	_check(terrace - t.pos_at(float(_f["steps_in"]) - 8.0).y >= 5.0 and terrace <= 8.0, "the temple steps climb %.1f m, want about 6.5" % terrace)
	_check(float(_f["hall_out"]) - float(_f["hall_in"]) >= 90.0, "the hall is only %.0f m long" % (float(_f["hall_out"]) - float(_f["hall_in"])))
	_check(absf(t.pos_at(float(_f["hall_out"]) - 2.0).y - terrace) < 0.02, "the hall is not level")
	# 4. Jade Garden: three bends that alternate, banked, coming down to the street
	var signs := ""
	for pair: Array in [["garden_1", "garden_2"], ["garden_2", "garden_3"], ["garden_3", "garden_out"]]:
		var mid := _mid(_f, pair[0], pair[1])
		signs += "L" if t.curv_yaw_at(mid) > 0.0 else "R"
		_check(_bank_into(t, mid) >= 7.0, "garden bend at s=%.0f is not banked into the turn (%.1f deg)" % [mid, _bank_into(t, mid)])
		_check(t.fwd_at(mid).y < -0.03, "the garden does not descend at s=%.0f" % mid)
	_check(signs == "LRL", "the garden's bends go %s, want left, right, left" % signs)
	_check(absf(t.pos_at(float(_f["garden_out"]) + 10.0).y) < 0.05, "the garden does not come down to street level")
	_check(float(_f["moon_gate"]) > float(_f["garden_out"]) and float(_f["moon_gate"]) < float(_f["bridge_in"]), "the moon gate is not between the garden and the bridge")
	# the Koi Bridge: 70 m, a gentle hump
	var bridge_len: float = float(_f["bridge_out"]) - float(_f["bridge_in"])
	var hump := t.pos_at(_mid(_f, "bridge_in", "bridge_out")).y
	_check(absf(bridge_len - 70.0) <= 2.0, "the Koi Bridge is %.0f m long" % bridge_len)
	_check(hump >= 0.5 and hump <= 2.0, "the Koi Bridge's hump is %.2f m" % hump)
	_check(absf(t.pos_at(_f["bridge_in"]).y) < 0.02 and absf(t.pos_at(_f["bridge_out"]).y) < 0.02, "the Koi Bridge does not begin and end at street level")
	# 6. Riverside Sweep: a long banked right-hander that turns the lap round
	var river_mid := _mid(_f, "river_in", "river_out")
	_check(t.fwd_at(float(_f["river_in"]) - 8.0).dot(east) > 0.9999 and t.fwd_at(float(_f["river_out"]) + 8.0).dot(west) > 0.9999, "the Riverside Sweep does not turn east to west")
	_check(float(_f["river_out"]) - float(_f["river_in"]) >= 240.0, "the Riverside Sweep is short")
	_check(_bank_into(t, river_mid) >= 12.0 and t.curv_yaw_at(river_mid) < 0.0, "the Riverside Sweep is not a right-hander banked into the turn")
	# 7. Night Market: the approach under the arch, Market Street's chicanes
	_check(float(_f["fork_split"]) - float(t.marks["night_market"]) >= 40.0, "the approach to the fork is short")
	_check(float(_f["market_arch"]) > float(t.marks["night_market"]) and float(_f["market_arch"]) < float(_f["fork_split"]) - SPREAD, "the market arch is not on the approach")
	var bends: Array = TaipeiLayout.lap()["bends"]
	var chicanes := ""
	for bd: Dictionary in bends:
		if String(bd["name"]).begins_with("chicane_"):
			chicanes += "L" if t.curv_yaw_at((float(bd["s0"]) + float(bd["s1"])) * 0.5) > 0.0 else "R"
	_check(chicanes == "LRLLRL", "Market Street's chicanes go %s, want left, right, left twice" % chicanes)
	# 8. Ferris Loop: upside down at the top, 44 m tall, leaving 22 m to the left
	var loop_top := _mid(_f, "loop_in", "loop_out")
	_check(t.up_at(loop_top).y < -0.95, "the loop is not upside down at its top")
	_check(t.pos_at(loop_top).y - t.pos_at(_f["loop_in"]).y >= 40.0, "the loop is less than 40 m tall")
	var out := t.pos_at(_f["loop_out"]) - t.pos_at(_f["loop_in"])
	_check(absf(out.dot(south) - 22.0) < 1.0 and absf(out.dot(west)) < 0.5, "the loop does not leave 22 m to the left (%.1f south, %.1f west)" % [out.dot(south), out.dot(west)])
	# 9. Lantern Festival: a full roll, right way up at both ends and upside down half way
	var c0: float = _f["cork_in"]
	var c1: float = _f["cork_out"]
	_check(c1 - c0 >= 90.0, "the barrel roll takes only %.0f m" % (c1 - c0))
	_check(t.up_at(c0 - 8.0).y > 0.999 and t.up_at(c1 + 8.0).y > 0.999, "the barrel roll's ends are not level")
	_check(t.up_at((c0 + c1) * 0.5).y < -0.95, "the barrel roll is not upside down half way")
	var rolled := 0.0
	var s := c0 - SPREAD
	while s < c1 + SPREAD:
		rolled += t.curv_twist_at(s)
		s += 1.0
	_check(absf(absf(rad_to_deg(rolled)) - 360.0) < 6.0, "the barrel roll rolls %.0f degrees" % rad_to_deg(rolled))
	# 10. Dragon Hairpin: Scooter Turn (left 90), Dragon Run (south, 100 m or more), hairpin
	_check(t.fwd_at(float(_f["turn_in"]) - 8.0).dot(west) > 0.9999 and t.fwd_at(float(_f["turn_out"]) + 8.0).dot(south) > 0.9999, "the Scooter Turn does not turn west to south")
	_check(float(_f["hair_in"]) - float(_f["run_in"]) >= 100.0, "the Dragon Run is only %.0f m" % (float(_f["hair_in"]) - float(_f["run_in"])))
	_check(absf(t.pos_at(_f["run_in"]).x - t.pos_at(_f["hair_in"]).x) < 0.1, "the Dragon Run is not straight")
	var h0: float = _f["hair_in"]
	var h1: float = _f["hair_out"]
	var apex := (h0 + h1) * 0.5
	_check(h1 - h0 >= 100.0, "the hairpin arc is only %.0f m" % (h1 - h0))
	_check(_bank_into(t, apex) >= 15.0 and t.curv_yaw_at(apex) < 0.0, "the hairpin is not a right-hander banked into the turn")
	_check(t.fwd_at(h0 - 8.0).dot(south) > 0.9999 and t.fwd_at(h1 + 8.0).dot(north) > 0.9999, "the hairpin does not turn south to north")
	_check(absf(t.pos_at(h1 + 8.0).x) < 0.01, "the hairpin does not come out on the boulevard")
	_check(t.section_of(apex) == "dragon_hairpin", "the hairpin is not in Dragon Hairpin")
	# the skyway's beats (alt lap): up a ramp onto the roofs, the open roof level and narrow
	var roof := _alt.pos_at(_af["roof_in"]).y
	_check(roof >= 7.0 and roof <= 11.0, "the skyway's roofs are %.1f m up, want about 9" % roof)
	_check(float(_af["open_out"]) - float(_af["open_in"]) >= 49.0, "the open roof is only %.0f m" % (float(_af["open_out"]) - float(_af["open_in"])))
	var open_y := _alt.pos_at(_mid(_af, "open_in", "open_out")).y
	_check(open_y >= 4.0 and absf(_alt.pos_at(float(_af["open_in"]) + SPREAD + 1.0).y - open_y) < 0.02, "the open roof is not a level roof (%.2f m up)" % open_y)


func _mid(feat: Dictionary, a: String, b: String) -> float:
	return (float(feat[a]) + float(feat[b])) * 0.5


# degrees the road at s leans toward the inside of the bend it is in (negative: away from it)
func _bank_into(t: TrackPath, s: float) -> float:
	var lean_right := t.up_at(s).dot(t.fwd_at(s).cross(Vector3.UP).normalized())
	var inside_right := -signf(t.curv_yaw_at(s))
	return rad_to_deg(asin(clampf(lean_right, -1.0, 1.0))) * inside_right


# what only TrackFork can show: the linked fork on the main lap
func _test_track_fork() -> void:
	if not ResourceLoader.exists(TaipeiLayout.FORK_SCRIPT):
		_check(TaipeiLayout.fork() == null, "fork() should be null while there is no TrackFork")
		print("  TrackFork (core/track_fork.gd) is not in this tree: the checks of the linked fork were skipped")
		return
	var fork := TaipeiLayout.fork()
	_check(fork != null, "TrackFork exists but fork() is null: the two laps were not linked")
	if fork == null or _fk.is_empty():
		return
	_check(fork.get("alt") == _alt, "the fork's alt lap is not alt_track()")
	_check(int(fork.get("side")) == 1, "the fork's alt branch should be on the right")
	_check(absf(float(fork.get("shift")) - _shift) < 1.0e-3, "the fork's shift is %.4f, the laps' is %.4f" % [float(fork.get("shift")), _shift])
	for key: Array in [["split_s", "split"], ["gore_main", "gore_main"], ["gore_alt", "gore_alt"], ["join_main", "join_main"],
			["join_alt", "join_alt"], ["merge_main", "merge_main"], ["merge_alt", "merge_alt"]]:
		var got: float = fork.get(key[0])
		_check(absf(got - float(_fk[key[1]])) <= 3.0, "the fork's %s is %.2f, measured here %.2f" % [key[0], got, float(_fk[key[1]])])
	print("  TrackFork: split %.2f, gore %.2f / %.2f, join %.2f / %.2f, merge %.2f / %.2f" % [float(fork.get("split_s")),
			float(fork.get("gore_main")), float(fork.get("gore_alt")), float(fork.get("join_main")), float(fork.get("join_alt")),
			float(fork.get("merge_main")), float(fork.get("merge_alt"))])
