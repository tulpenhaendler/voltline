extends RefCounted
## Plain stand-ins for RaceManager and Kart, used by tests/test_ui_*.gd and
## tests/shot_ui_hud.gd. They expose exactly the property and signal names of
## DESIGN.md sections 6 and 8 and no behaviour, which is all Hud and AudioDirector
## rely on (both are duck-typed).
##
##   const Fakes := preload("res://tests/shot_ui_fakes.gd")
##   var kart := Fakes.FakeKart.new()


class FakeKart extends RefCounted:
	signal drift_started(dir: int)
	signal drift_stage_changed(stage: int)
	signal boost_started(kind: StringName, stage: int)
	signal battery_collected(kind: int, charge: float)
	signal overdrive_ready
	signal overdrive_started
	signal overdrive_ended
	signal wall_hit(strength: float)
	signal jumped
	signal landed(impact: float)
	signal fell_off
	signal respawned

	var kart_color: Color = Color("#7df9ff")
	var display_name: String = "VOLT"
	var is_player: bool = false
	var s: float = 0.0
	var x: float = 0.0
	var h: float = 0.0
	var speed: float = 0.0
	var top_speed: float = 40.0
	var grounded: bool = true
	var drift_dir: int = 0
	var drift_stage: int = 0
	var drift_level: float = 0.0
	var boost_time: float = 0.0
	var boost_factor: float = 1.0
	var overdrive_charge: float = 0.0
	var overdrive_active: bool = false
	var progress: float = 0.0
	var lap: int = 0
	var lap_times: Array[float] = []
	var rank: int = 1
	var finished: bool = false
	var finish_time: float = 0.0
	var respawning: bool = false


## FakeKart plus the optional extras of the real Kart that Hud and AudioDirector use
## when they are there: what kind of boost is running, and the kart's own lap signal.
class FakeKartExtra extends FakeKart:
	signal lap_completed(lap: int, lap_time: float)

	var boost_kind: StringName = &""
	var boost_stage: int = 0


## FakeKart plus the lap it is on, which the real Kart has since a track can fork
## (DESIGN.md section 12): `track` is the lap its s and x are measured on, the main lap
## or, on the other branch of a fork, that fork's alt lap. Hud puts the kart's dot on
## the minimap by it; a kart without one is taken to be on the track Hud was bound to.
class FakeLapKart extends FakeKart:
	var track: TrackPath


class FakeRace extends RefCounted:
	enum State { TITLE, COUNTDOWN, RACING, FINISHED }

	signal state_changed(state: int)
	signal countdown_beat(n: int)
	signal lap_completed(kart, lap: int, lap_time: float)
	signal kart_finished(kart, place: int)
	signal section_entered(name: String)

	var state: int = State.TITLE
	var countdown: float = 3.0
	var race_time: float = 0.0
	var total_laps: int = 3
	var track: TrackPath
	var karts: Array = []
	var player: FakeKart
	var paused: bool = false


const NAMES: Array[String] = ["VOLT", "OHM", "FARAD", "JOULE", "HERTZ", "GAUSS"]
const COLORS: Array[String] = ["#7df9ff", "#ff4d6d", "#ffd23f", "#7dff5a", "#ff8c2b", "#c77dff"]


## A race with six karts spread along the track; karts[0] is the player. lap_karts:
## the karts are FakeLapKarts, on `track` to begin with.
static func make_race(track: TrackPath, lap_karts: bool = false) -> FakeRace:
	var race := FakeRace.new()
	race.track = track
	for i in 6:
		var k: FakeKart = FakeLapKart.new() if lap_karts else FakeKart.new()
		if lap_karts:
			(k as FakeLapKart).track = track
		k.display_name = NAMES[i]
		k.kart_color = Color(COLORS[i])
		k.is_player = i == 0
		k.rank = i + 1
		k.s = 0.0 if track == null else track.wrap_s(-8.0 * i)
		k.x = 3.0 if i % 2 == 0 else -3.0
		race.karts.append(k)
	race.player = race.karts[0]
	return race


## Result rows in the shape Hud.show_results() takes.
static func make_results() -> Array:
	var rows: Array = []
	var order: Array[int] = [1, 0, 3, 2, 5, 4]
	var t := 131.482
	for place in 6:
		var i := order[place]
		rows.append({
			"place": place + 1, "name": NAMES[i], "time": t, "best_lap": 42.1 + 0.37 * place + (0.2 if i == 0 else 0.0),
			"is_player": i == 0, "color": Color(COLORS[i]),
		})
		t += 0.8 + 1.37 * place
	return rows
