extends SceneTree
## Tuning tool: how long a drift each corner of Coilspire Circuit allows. Not a test.
##
##   $GODOT --headless --path . --script res://kart/tools/drift_corners.gd -- [skill=1.0] [laps=3] [seed=5]
##           [pace=1.0] [od=0] [long=0] [hand=0] [verbose=0] [out=/abs/file.json] [ai.<knob>=<value> ...] [tune.<name>=<value> ...]
##
## One kart alone on the real lap with the real pads, driven by an AIDriver (skill 1.0 by
## default: it drifts every bend it can and hangs on for the highest stage). Every drift
## is put down to the corner it was mostly in, and the table shows per corner: how many
## of the laps it was drifted, how long the drift lasted from landing to release, the
## charge it gathered and the stages paid out. Use it to set KartTuning.drift_thresholds:
## SPARK easy on any real corner, SURGE for a committed drift, PLASMA on the two or three
## longest bends only.
##
## "charge" is in the unit of the thresholds (seconds at neutral stick) and is counted
## here from the stick, so it does not stop at the last threshold: it is what the corner
## allows, whatever the thresholds are. Each column is lowest / mean / highest.
##
## long=1 takes the stages out of it: the thresholds are put out of reach and the driver
## hangs on to every drift for as long as the road still bends, so the table shows the
## longest drift each corner allows (no boosts are paid, so the laps are slower).
##
## hand=1 adds a second table: every corner taken on its own with the inputs a human has
## (a ScriptDriver: stick and drift button only), the button going down 8, 14 and 20 m
## before the bend and coming up 10, 18 and 26 m before its end. It covers the corners
## the computer driver does not drift (the AC Wave) and shows what pressing late costs.

const DT := 1.0 / 120.0

# hand=1: [name, feature at the bend's start, feature at its end, drift side, lane before, lane in the bend,
#          feature the run starts 60 m before, lanes on the way there [[feature, lane] ...]]
const HAND: Array = [
	["Capacitor Curve", "cap_in", "cap_out", 1, -3.0, 2.5, "cap_in", []],
	["AC Wave 1", "ac_1", "ac_2", -1, 3.0, -4.5, "ac_1", []],
	["AC Wave 2", "ac_2", "ac_3", 1, -4.5, 5.0, "ac_1", []],
	["AC Wave 3", "ac_3", "ac_4", -1, 5.0, -5.0, "ac_1", [["ac_1", -4.5], ["ac_2", 5.0]]],
	["AC Wave 4", "ac_4", "ac_out", 1, -5.0, 4.5, "ac_1", [["ac_1", -4.5], ["ac_2", 5.0], ["ac_3", -5.0]]],
	["Undercurrent", "inv_in", "inv_out", 1, -3.0, 4.0, "inv_in", []],
	["Final Discharge", "hair_in", "hair_out", -1, 4.5, -3.5, "hair_in", []],
]

# [name, feature at its start, feature at its end, what it is]
const CORNERS: Array = [
	["Capacitor Curve", "cap_in", "cap_out", "150 deg right, radius 60, banked"],
	["AC Wave 1", "ac_1", "ac_2", "46 deg left, radius 36"],
	["AC Wave 2", "ac_2", "ac_3", "92 deg right, radius 36"],
	["AC Wave 3", "ac_3", "ac_4", "92 deg left, radius 36"],
	["AC Wave 4", "ac_4", "ac_out", "46 deg right, radius 36"],
	["Undercurrent", "inv_in", "inv_out", "150 deg right, radius 52, upside down"],
	["Live Wire 1-3", "live_1", "live_4", "18 / 36 / 18 deg, radius 75, no rails"],
	["Reactor sweep", "sweep_in", "sweep_out", "20 deg left, radius 100, downhill"],
	["Reactor kink", "kink_in", "kink_out", "20 deg right, radius 100, downhill"],
	["Final Discharge", "hair_in", "hair_out", "180 deg left, radius 38, banked hairpin"],
]


func _initialize() -> void:
	var opts := {"skill": "1.0", "laps": "3", "seed": "5", "pace": "1.0", "od": "0", "long": "0", "hand": "0", "verbose": "0", "out": ""}
	var knobs: Dictionary = {}
	var tune_over: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		if kv[0].begins_with("ai."):
			knobs[kv[0].substr(3)] = float(kv[1])
		elif kv[0].begins_with("tune."):
			tune_over[kv[0].substr(5)] = float(kv[1])
		else:
			opts[kv[0]] = kv[1]
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var feat := Level.make_features()
	var laps := int(opts["laps"])
	var verbose: bool = opts["verbose"] == "1"

	var k := Kart.new()
	k.visuals_enabled = false
	var tune := KartTuning.new()
	tune.top_speed = 40.0 * float(opts["pace"])
	for key: String in tune_over:
		tune.set(key, tune_over[key])
	k.tuning = tune
	k.setup(track, track.length - 8.0, 0.0)
	var ai := AIDriver.new(k, track, float(opts["skill"]), int(opts["seed"]))
	for key: String in knobs:
		ai.set(key, knobs[key])
	ai.use_overdrive = opts["od"] == "1"
	if opts["long"] == "1":
		tune.drift_thresholds = [1000.0, 2000.0, 3000.0]
		ai.drift_max_stage = 3
		ai.drift_greed = 1.0
	ai.analyse()

	# what happened, per drift
	var drifts: Array = []
	var cur := {}
	var st := {"t": 0.0, "walls": 0, "falls": 0, "respawns": 0}
	k.drift_started.connect(func(dir: int) -> void:
		cur.clear()
		cur.merge({"lap": k.lap, "dir": dir, "s0": k.s, "t0": st["t"], "v0": k.vel.length(), "level": 0.0, "into": 0.0, "n": 0, "charge": 0.0}))
	k.drift_ended.connect(func(stage: int) -> void:
		if cur.is_empty():
			return
		var d := cur.duplicate()
		d["s1"] = k.s
		d["time"] = float(st["t"]) - float(cur["t0"])
		d["stage"] = stage
		d["v1"] = k.vel.length()
		d["into"] = float(cur["into"]) / float(maxi(int(cur["n"]), 1))
		drifts.append(d)
		cur.clear())
	k.wall_hit.connect(func(v: float) -> void:
		st["walls"] += 1
		if verbose:
			print("    rail %.1f m/s at s = %.0f x = %.1f (%s), lap %d" % [v, k.s, k.x, track.section_of(k.s), k.lap]))
	k.fell_off.connect(func() -> void: st["falls"] += 1)
	k.respawned.connect(func() -> void: st["respawns"] += 1)

	var pads: Array = pl["boost_pads"]
	var on_pad := -1
	var ticks := 0
	while k.lap_times.size() < laps and ticks < 120 * 100 * laps:
		ai.update(DT)
		k.tick(DT)
		ticks += 1
		st["t"] = ticks * DT
		if not cur.is_empty() and k.drift_dir != 0:
			var into := clampf(k.in_steer * k.drift_dir, -1.0, 1.0)
			var rate := tune.drift_charge_neutral
			rate += ((tune.drift_charge_in - tune.drift_charge_neutral) if into > 0.0 else (tune.drift_charge_neutral - tune.drift_charge_out)) * into
			cur["charge"] = float(cur["charge"]) + rate * DT
			cur["level"] = k.drift_level
			cur["into"] = float(cur["into"]) + into
			cur["n"] = int(cur["n"]) + 1
		var on := -1
		if k.grounded:
			for i in pads.size():
				var pad: Dictionary = pads[i]
				if k.s >= float(pad["s0"]) and k.s <= float(pad["s1"]) and absf(k.x - float(pad["x"])) <= float(pad["half_width"]) + 0.6:
					on = i
		if on >= 0 and on != on_pad:
			k.apply_pad_boost()
		on_pad = on

	# ---- the table ------------------------------------------------------------------------
	var th: Array = tune.drift_thresholds
	var laps_txt := ""
	for lt: float in k.lap_times:
		laps_txt += "%.2f " % lt
	print("Coilspire Circuit, %.0f m: skill %s, seed %s, pace %s, Overdrive %s; laps %s; rail hits %d, falls %d, respawns %d" % [
			track.length, opts["skill"], opts["seed"], opts["pace"], "on" if ai.use_overdrive else "off", laps_txt, st["walls"], st["falls"], st["respawns"]])
	print("thresholds %s (charge per second: %.1f stick out, %.1f neutral, %.1f in)" % [str(th), tune.drift_charge_out, tune.drift_charge_neutral, tune.drift_charge_in])
	print("  %-16s %-40s %7s  %-17s %-17s %-6s %s" % ["corner", "", "drifted", "drift time s", "charge", "stick", "stages paid"])
	var table: Array = []
	var used: Dictionary = {}
	for c: Array in CORNERS:
		var a := float(feat[c[1]])
		var b := float(feat[c[2]])
		var mine: Array = []
		for i in drifts.size():
			var d: Dictionary = drifts[i]
			var mid := float(d["s0"]) + track.s_diff(float(d["s1"]), float(d["s0"])) * 0.5
			if track.s_diff(mid, a) >= -25.0 and track.s_diff(mid, b) <= 25.0 and not used.has(i):
				used[i] = true
				mine.append(d)
		var times: Array = []
		var charges: Array = []
		var sticks: Array = []
		var paid := [0, 0, 0, 0]
		var lap_set: Dictionary = {}
		for d: Dictionary in mine:
			times.append(float(d["time"]))
			charges.append(float(d["charge"]))
			sticks.append(float(d["into"]))
			paid[int(d["stage"])] += 1
			lap_set[int(d["lap"])] = true
			if verbose:
				print("    lap %d  %s  s %.0f -> %.0f  %.2f s  charge %.2f  stage %d  stick %+.2f  %.1f -> %.1f m/s" % [d["lap"], c[0], d["s0"], d["s1"],
						d["time"], d["charge"], d["stage"], d["into"], d["v0"], d["v1"]])
		var row := {"corner": c[0], "what": c[3], "laps_drifted": lap_set.size(), "drifts": mine.size(), "time": _span(times), "charge": _span(charges),
				"stick": _span(sticks), "paid": paid}
		table.append(row)
		print("  %-16s %-40s %d of %d   %-17s %-17s %-6s %s" % [c[0], c[3], lap_set.size(), laps, _span_txt(times), _span_txt(charges),
				"-" if sticks.is_empty() else "%+.2f" % _mean(sticks), _paid_txt(paid)])
	var loose := 0
	for i in drifts.size():
		if not used.has(i):
			loose += 1
			var d: Dictionary = drifts[i]
			print("  elsewhere: lap %d  s %.0f -> %.0f (%s)  %.2f s  charge %.2f  stage %d" % [d["lap"], d["s0"], d["s1"], track.section_of(float(d["s0"])),
					d["time"], d["charge"], d["stage"]])
	var total := [0, 0, 0, 0]
	for d: Dictionary in drifts:
		total[int(d["stage"])] += 1
	print("  all drifts: %d (%d outside the corners above); paid out: none %d, SPARK %d, SURGE %d, PLASMA %d  = per lap %.1f / %.1f / %.1f" % [
			drifts.size(), loose, total[0], total[1], total[2], total[3], total[1] / float(laps), total[2] / float(laps), total[3] / float(laps)])
	var by_hand: Array = []
	if opts["hand"] == "1":
		by_hand = _by_hand(track, feat, tune_over)
	var path := str(opts["out"])
	if not path.is_empty():
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"laps": k.lap_times, "rail_hits": st["walls"], "falls": st["falls"], "respawns": st["respawns"],
					"thresholds": th, "corners": table, "drifts": drifts, "by_hand": by_hand}, "\t"))
			f.close()
			print("wrote ", path)
	k.free()
	quit(0)


# Every corner on its own, with a human's inputs: a kart at top speed 60 m before, the
# drift button down `lead` metres before the bend and up `tail` metres before its end.
func _by_hand(track: TrackPath, feat: Dictionary, tune_over: Dictionary) -> Array:
	var out: Array = []
	print("by hand (stick and drift button only), every corner on its own, from top speed:")
	print("  %-16s %-12s %-28s %s" % ["corner", "press before", "drift time s by release", "charge by release 10 / 18 / 26 m before the end   (* = touched a rail)"])
	for c: Array in HAND:
		var a := float(feat[c[1]])
		var b := float(feat[c[2]])
		if c[0] == "Undercurrent":
			a += 8.0                                  # the bend itself starts and ends 8 m inside the upside-down stretch
			b -= 8.0
		for lead: float in [8.0, 14.0, 20.0]:
			var times := ""
			var charges := ""
			for tail: float in [10.0, 18.0, 26.0]:
				var k := Kart.new()
				k.visuals_enabled = false
				for key: String in tune_over:
					k.tuning.set(key, tune_over[key])
				var s_from := float(feat[c[6]]) - 60.0
				var first_lane: float = c[4] if (c[7] as Array).is_empty() else 3.0
				k.setup(track, s_from, first_lane)
				k.vel = k.heading * k.tuning.top_speed
				var d := ScriptDriver.new(k, track)
				var s_at := s_from
				var lane_now := first_lane
				for step: Array in c[7]:
					d.add({"s0": s_at, "s1": float(feat[step[0]]) - 8.0, "lane": lane_now})
					s_at = float(feat[step[0]]) - 8.0
					lane_now = float(step[1])
				d.add({"s0": s_at, "s1": a - lead, "lane": lane_now if not (c[7] as Array).is_empty() else float(c[4])})
				d.add({"s0": a - lead, "s1": b - tail, "lane": float(c[5]), "drift": int(c[3]), "stage": 9})
				d.add({"s0": b - tail, "s1": b + 60.0, "lane": 0.0})
				var res := {"hits": 0, "time": 0.0, "charge": 0.0}
				k.wall_hit.connect(func(_v: float) -> void: res["hits"] += 1)
				var ticks := 0
				while k.s < b + 30.0 and k.s >= s_from - 1.0 and ticks < 120 * 20:
					d.update(DT)
					k.tick(DT)
					ticks += 1
					if k.drift_dir != 0:
						var into := clampf(k.in_steer * k.drift_dir, -1.0, 1.0)
						var rate := k.tuning.drift_charge_neutral
						rate += ((k.tuning.drift_charge_in - k.tuning.drift_charge_neutral) if into > 0.0 else (k.tuning.drift_charge_neutral - k.tuning.drift_charge_out)) * into
						res["charge"] += rate * DT
						res["time"] += DT
				var mark := "*" if int(res["hits"]) > 0 else " "
				times += "%.2f%s  " % [res["time"], mark]
				charges += "%.2f%s  " % [res["charge"], mark]
				out.append({"corner": c[0], "press_before_m": lead, "release_before_end_m": tail, "time": res["time"], "charge": res["charge"], "rail_hits": res["hits"]})
				k.free()
			print("  %-16s %4.0f m       %-28s %s" % [c[0], lead, times, charges])
	return out


static func _mean(v: Array) -> float:
	var sum := 0.0
	for x: float in v:
		sum += x
	return sum / float(maxi(v.size(), 1))


static func _span(v: Array) -> Array:
	if v.is_empty():
		return []
	var lo := 1.0e9
	var hi := -1.0e9
	for x: float in v:
		lo = minf(lo, x)
		hi = maxf(hi, x)
	return [lo, _mean(v), hi]


static func _span_txt(v: Array) -> String:
	if v.is_empty():
		return "-"
	var sp := _span(v)
	return "%.2f / %.2f / %.2f" % [sp[0], sp[1], sp[2]]


static func _paid_txt(paid: Array) -> String:
	var parts := PackedStringArray()
	var names := ["none", "SPARK", "SURGE", "PLASMA"]
	for i in 4:
		if int(paid[i]) > 0:
			parts.append("%s x%d" % [names[i], paid[i]])
	return "-" if parts.is_empty() else ", ".join(parts)
