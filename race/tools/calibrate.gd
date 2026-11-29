extends SceneTree
## Design tool: runs whole races headless and prints what happened, for tuning
## RaceRoster. Not a test.
##
##   $GODOT --headless --path . --script res://race/tools/calibrate.gd -- [human=none|casual|ace|auto] [seed=N] [laps=N] [runs=N] [level=<id>]
##
## level=<id>    the level to race on, an id of LevelCatalog (coilspire, neo_taipei); default coilspire
## human=auto    VOLT is driven by its autopilot (RaceRoster.PLAYER)
## human=casual  a stand-in for a player who never drifts and never fires Overdrive
## human=ace     a stand-in for a player who drifts every bend and spends Overdrive well

const DT := 1.0 / 120.0

var opts_verbose: bool = false


func _initialize() -> void:
	var opts := {"human": "auto", "seed": "1", "laps": "3", "runs": "1", "verbose": "0", "level": str(LevelCatalog.DEFAULT)}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			opts[kv[0]] = kv[1]
	opts_verbose = opts["verbose"] == "1"
	var level := StringName(str(opts["level"]))
	var track := Level.make_track(level)
	var pl := Level.make_placements(track, level)
	for r in int(opts["runs"]):
		_run(track, pl, str(opts["human"]), int(opts["seed"]) + r, int(opts["laps"]))
	quit(0)


func _run(track: TrackPath, pl: Dictionary, human: String, seed_value: int, laps: int) -> void:
	var race := RaceManager.new()
	race.race_seed = seed_value
	race.total_laps = laps
	race.setup(track, pl)
	race.spawn_field(null, false)
	race.player_autopilot = true
	race.start_race()
	var ai := race.ai_of(race.player)
	match human:
		"casual":
			_restyle(race, 0.55, false)
		"ace":
			_restyle(race, 1.0, true)
	if human == "none":
		pass
	var ticks := 0
	var od_sections: Dictionary = {}
	for k: Kart in race.karts:
		k.overdrive_started.connect(func() -> void:
			var sec := k.track.section_of(k.s)       # on the lap the kart is on (a fork has two)
			od_sections[sec] = int(od_sections.get(sec, 0)) + 1)
	var fall_at: Array = []
	var walls: Array = []
	for k: Kart in race.karts:
		k.fell_off.connect(func() -> void: fall_at.append("%s@%.0f%s" % [k.display_name, k.s, "" if k.fork == null else " (alt)"]))
		k.wall_hit.connect(func(v: float) -> void:
			var near := ""
			for o: Kart in race.karts:
				if o != k and absf(track.s_diff(o.lap_s, k.lap_s)) < 12.0:
					near += o.display_name + " "
			walls.append("%s lap %d s=%.0f x=%.1f %.1f m/s drift=%d near=[%s]" % [k.display_name, k.lap, k.s, k.x, v, k.drift_dir, near.strip_edges()]))
	while not race.everyone_finished and ticks < 120 * 400:
		race.tick(DT)
		ticks += 1
	print("--- human=%s seed=%d laps=%d: %.1f s simulated, autopilot skill %.2f" % [human, seed_value, laps, race.clock, ai.skill])
	print("  pos name   skill pace   time     best   laps                      resp wall bump cell pwr  pad  OD  boosts(S/U/P) start alt")
	for row: Dictionary in race.results():
		var k: Kart = null
		for kk: Kart in race.karts:
			if kk.display_name == row["name"]:
				k = kk
		var st := race.stats_of(k)
		var laps_txt := ""
		for lt: float in k.lap_times.slice(0, laps):
			laps_txt += "%6.2f " % lt
		var e_ai := race.ai_of(k)
		print("  %d   %-6s %.2f  %.3f %7.2f  %6.2f  %-25s %3d  %3d  %3d  %3d  %3d  %3d  %2d  %s %s     %d" % [
				row["place"], row["name"], e_ai.skill, k.tuning.top_speed / 40.0, row["time"], row["best_lap"], laps_txt,
				st["respawns"], st["wall_hits"], st["bumps"], st["cells"], st["power_cells"], st["pads"], st["overdrives"],
				str(st["boosts"]), "Y" if st["start_boost"] else "-", st["alt_laps"]])
	print("  overdrive fired in: %s   falls: %s" % [str(od_sections), str(fall_at)])
	if opts_verbose:
		for w: String in walls:
			print("    wall: ", w)
	race.free()


# Replaces VOLT's autopilot with a stand-in for a human of a given kind.
func _restyle(race: RaceManager, skill: float, boosts: bool) -> void:
	var ai := AIDriver.new(race.player, race.track, skill, 4242)
	if not boosts:
		ai.drift_max_stage = 0
		ai.use_overdrive = false
	ai.battery_reach = 4.0
	ai.line_width = 0.7
	ai.analyse()
	race.replace_ai(race.player, ai)
