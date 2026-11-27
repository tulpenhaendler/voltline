extends SceneTree
## Design tool: one kart alone on Coilspire Circuit, section by section.
##   $GODOT --headless --path . --script res://race/tools/solo_probe.gd -- [skill=0.9] [pace=1.0] [laps=2] [drift=1] [od=1] [cells=1] [verbose=1]

const DT := 1.0 / 120.0


func _initialize() -> void:
	var opts := {"skill": "0.9", "pace": "1.0", "laps": "2", "drift": "1", "od": "1", "cells": "1", "verbose": "1", "seed": "5"}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			opts[kv[0]] = kv[1]
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	var field := BatteryField.new()
	field.setup(track, pl["batteries"])
	var k := Kart.new()
	k.visuals_enabled = false
	var tune := KartTuning.new()
	tune.top_speed = 40.0 * float(opts["pace"])
	k.tuning = tune
	k.setup(track, track.length - 8.0, -3.5)
	var ai := AIDriver.new(k, track, float(opts["skill"]), int(opts["seed"]))
	var dirty := false
	for key: String in opts:
		if key.begins_with("ai."):
			ai.set(key.substr(3), float(opts[key]))
			dirty = true
	if dirty:
		ai.analyse()
	if opts["drift"] == "0":
		ai.drift_max_stage = 0
	if opts["od"] == "0":
		ai.use_overdrive = false
	if opts["cells"] == "1":
		ai.set_pickups(field.items)
	var verbose: bool = opts["verbose"] == "1"
	var laps := int(opts["laps"])
	var pads: Array = pl["boost_pads"]
	var on_pad := -1
	var sec := track.section_of(k.s)
	var sec_t0 := 0.0
	var sec_times: Dictionary = {}
	var events: Array = []
	var dstate := {"s0": 0.0, "t0": 0.0, "level": 0.0, "v0": 0.0, "t": 0.0}
	k.drift_started.connect(func(_d: int) -> void:
		dstate["s0"] = k.s
		dstate["t0"] = dstate["t"]
		dstate["v0"] = k.speed)
	k.drift_ended.connect(func(st: int) -> void: events.append("drift %.0f->%.0f  %.2f s  stage %d (level %.2f)  speed %.1f->%.1f  x=%.1f (%s)" % [
			dstate["s0"], k.s, float(dstate["t"]) - float(dstate["t0"]), st, dstate["level"], dstate["v0"], k.speed, k.x, track.section_of(k.s)]))
	k.wall_hit.connect(func(v: float) -> void: events.append("WALL %.1f m/s at s=%.0f x=%.1f (%s)" % [v, k.s, k.x, track.section_of(k.s)]))
	k.fell_off.connect(func() -> void: events.append("FELL at s=%.0f (%s)" % [k.s, track.section_of(k.s)]))
	k.overdrive_started.connect(func() -> void: events.append("OD at s=%.0f (%s)" % [k.s, track.section_of(k.s)]))
	var t := 0.0
	var ticks := 0
	var cells := 0
	var pcells := 0
	var prev_s := k.s
	var min_speed: Dictionary = {}
	while k.lap_times.size() < laps and ticks < 120 * 100 * laps:
		prev_s = k.s
		ai.update(DT)
		k.tick(DT)
		field.tick(DT)
		t += DT
		ticks += 1
		dstate["t"] = t
		if k.drift_dir != 0:
			dstate["level"] = k.drift_level
		var hit := field.find_hit(k.s, prev_s, k.x, k.h)
		if hit >= 0:
			var kind := field.take(hit)
			k.add_battery(kind)
			if kind == 1:
				pcells += 1
			else:
				cells += 1
		var on := -1
		if k.grounded:
			for i in pads.size():
				var pad: Dictionary = pads[i]
				if k.s >= float(pad["s0"]) and k.s <= float(pad["s1"]) and absf(k.x - float(pad["x"])) <= float(pad["half_width"]) + 0.6:
					on = i
		if on >= 0 and on != on_pad:
			k.apply_pad_boost()
		on_pad = on
		if opts.has("trace"):
			var rng: PackedStringArray = str(opts["trace"]).split(":")
			if k.lap == 2 and k.s >= float(rng[0]) and k.s <= float(rng[1]) and ticks % 6 == 0:
				print("    s %.1f x %.2f tx %.2f line %.2f v %.1f (plan %.1f) steer %.2f thr %.2f brk %.2f drift %d lvl %.2f slip %.1f" % [
						k.s, k.x, ai.target_x, ai.line_at(k.s), k.speed, ai.target_speed, k.in_steer, k.in_throttle, k.in_brake, k.drift_dir, k.drift_level, k.slip])
		var now := track.section_of(k.s)
		min_speed[now] = minf(float(min_speed.get(now, 999.0)), k.speed)
		if now != sec:
			var key := "%d %s" % [k.lap, sec]
			sec_times[key] = t - sec_t0
			if verbose:
				print("  lap %d  %-16s %6.2f s   min speed %.1f" % [k.lap if sec != "final_discharge" else k.lap - 1, sec, t - sec_t0, float(min_speed.get(sec, 0.0))])
				for ev: String in events:
					print("        ", ev)
			events.clear()
			min_speed.erase(sec)
			sec = now
			sec_t0 = t
	var txt := ""
	for lt: float in k.lap_times:
		txt += "%.2f " % lt
	print("skill %s pace %s drift %s od %s cells %s: laps %s  cells %d  power %d" % [opts["skill"], opts["pace"], opts["drift"], opts["od"], opts["cells"], txt, cells, pcells])
	k.free()
	quit(0)
