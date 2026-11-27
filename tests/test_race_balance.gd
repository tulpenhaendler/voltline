extends SceneTree
## The field is the right strength (RaceRoster): two stand-ins for human players race
## the five computer karts over three laps of Coilspire Circuit.
##   - "ace": drifts every worthwhile bend, collects every battery it can reach and
##     spends Overdrive. Must win.
##   - "casual": a tidy line, but never drifts and never fires Overdrive. Must finish
##     mid-pack (3rd or 4th).
## Both start last on the grid, like the player. The stand-ins are AIDrivers with those
## habits; a real player is not this consistent, so the margins are checked too.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 20:
		_fails.append(msg)


func _race(track: TrackPath, pl: Dictionary, seed_value: int, skill: float, boosts: bool) -> Dictionary:
	var race := RaceManager.new()
	race.race_seed = seed_value
	race.setup(track, pl)
	race.spawn_field(null, false)
	race.player_autopilot = true
	race.start_race()
	var ai := AIDriver.new(race.player, track, skill, 4242)
	if not boosts:
		ai.drift_max_stage = 0
		ai.use_overdrive = false
	ai.battery_reach = 4.0
	ai.line_width = 0.7
	ai.analyse()
	race.replace_ai(race.player, ai)
	var ticks := 0
	while not race.everyone_finished and ticks < 120 * 400:
		race.tick(DT)
		ticks += 1
	var rows := race.results()
	var out := {"finished": race.everyone_finished, "place": race.player.rank, "time": race.player.finish_time, "rows": rows,
			"stats": race.stats_of(race.player).duplicate(true), "order": ""}
	for row: Dictionary in rows:
		out["order"] += "%s %.1f  " % [row["name"], row["time"]]
	race.free()
	return out


func _initialize() -> void:
	var track := Level.make_track()
	var pl := Level.make_placements(track)
	for seed_value: int in [3, 11]:
		var ace := _race(track, pl, seed_value, 1.0, true)
		var st: Dictionary = ace["stats"]
		print("  seed %d  ace:    place %d in %.1f s (Overdrive x%d, boosts %s)   %s" % [seed_value, ace["place"], ace["time"],
				st["overdrives"], str(st["boosts"]), ace["order"]])
		_check(ace["finished"], "seed %d ace: the race did not finish" % seed_value)
		_check(int(ace["place"]) == 1, "seed %d: a driver who drifts and uses Overdrive finished %d, not 1st" % [seed_value, ace["place"]])
		_check(int(st["overdrives"]) >= 2, "seed %d ace: only %d Overdrives" % [seed_value, st["overdrives"]])
		var rows: Array = ace["rows"]
		if rows.size() >= 2 and int(ace["place"]) == 1:
			var margin := float(rows[1]["time"]) - float(rows[0]["time"])
			_check(margin < 25.0, "seed %d: the ace won by %.1f s; the fastest computer kart is no challenge" % [seed_value, margin])
		var casual := _race(track, pl, seed_value, 0.55, false)
		st = casual["stats"]
		print("  seed %d  casual: place %d in %.1f s (Overdrive x%d, boosts %s)   %s" % [seed_value, casual["place"], casual["time"],
				st["overdrives"], str(st["boosts"]), casual["order"]])
		_check(casual["finished"], "seed %d casual: the race did not finish" % seed_value)
		_check(int(casual["place"]) == 3 or int(casual["place"]) == 4,
				"seed %d: a driver who neither drifts nor uses Overdrive finished %d, expected mid-pack" % [seed_value, casual["place"]])
		_check(int(st["overdrives"]) == 0 and (st["boosts"] as Array) == [0, 0, 0], "seed %d: the casual stand-in boosted" % seed_value)
	if _fails.is_empty():
		print("TEST race_balance: PASS")
		quit(0)
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_balance: FAIL %d checks" % _fails.size())
		quit(1)
