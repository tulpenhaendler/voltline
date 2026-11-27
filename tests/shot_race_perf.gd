extends Node
## Windowed timing run of the real game (never run by tools/test.sh): what the main
## thread spends per frame in script work, which is the part of a 8.3 ms frame at 120 Hz
## that the game itself decides.
##
##   PERF_SECONDS=10 $GODOT --path . --audio-driver Dummy --resolution 1920x1080 \
##       --position 40,40 res://tests/shot_race_perf.tscn
##
## The player's kart is on its autopilot and vsync is off. Measured every frame with the
## clock: the "process phase" (from the first _process of the frame to the renderer's
## frame_pre_draw: every script's _process and every HUD _draw) and the simulation tick.
## Printed at the end: average, median and 99th percentile of both, and the frames whose
## process phase ran long, with what the HUD was showing (the countdown digits and GO!
## used to cost 10 ms the first time they were drawn).
##   PERF_TITLE=1 stays on the title screen; PERF_TITLE=<seconds> starts the race from
##   the title after that long (the way a player gets there). PERF_SECONDS defaults to 10.

var _main: Node
var _race: RaceManager
var _hud: Hud
var _seconds: float = 10.0
var _t: float = 0.0
var _t_frame: int = 0
var _phase: PackedFloat32Array = PackedFloat32Array()
var _sim: PackedFloat32Array = PackedFloat32Array()
var _last_sim_usec: int = 0
var _last_sim_ticks: int = 0
var _spikes: Array = []
var _done: bool = false
var _start_at: float = -1.0


func _ready() -> void:
	process_priority = -1000          # first in the frame
	var s := OS.get_environment("PERF_SECONDS")
	if s.is_valid_float():
		_seconds = s.to_float()
	var title := OS.get_environment("PERF_TITLE")
	OS.set_environment("VOLTLINE_AUTOSTART", "1" if title.is_empty() else "0")
	if title.is_valid_float() and title.to_float() > 1.0:
		_start_at = title.to_float()
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	OS.set_environment("VOLTLINE_VSYNC", "0")
	var t0 := Time.get_ticks_msec()
	# not the player's run: it starts from the default settings and saves none
	if OS.get_environment(GameSettings.ENV).is_empty():
		OS.set_environment(GameSettings.ENV, GameSettings.MEMORY)
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(_main)
	print("perf: main ready in %d ms" % (Time.get_ticks_msec() - t0))
	_race = _main.get("race")
	_hud = _main.get("hud")
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)


func _process(delta: float) -> void:
	_t_frame = Time.get_ticks_usec()
	_t += delta
	if _start_at > 0.0 and _t >= _start_at:
		_start_at = -1.0
		_main.call(&"start_race")
	if _t >= _seconds and not _done:
		_done = true
		_report()
		_main.call(&"quit_game")


func _on_pre_draw() -> void:
	if _done or _t_frame == 0 or _t < 0.5:
		return
	var ms := (Time.get_ticks_usec() - _t_frame) / 1000.0
	_phase.append(ms)
	if _race.sim_ticks > _last_sim_ticks:
		_sim.append(float(_race.sim_usec - _last_sim_usec) / float(_race.sim_ticks - _last_sim_ticks) / 1000.0)
	_last_sim_usec = _race.sim_usec
	_last_sim_ticks = _race.sim_ticks
	if ms > 4.0 and _spikes.size() < 24:
		_spikes.append("%.1f ms at %.2f s (state %d, countdown '%s', banner '%s')" % [ms, _t, int(_race.state), _hud.countdown_text(), _hud.banner])


static func _stats(a: PackedFloat32Array) -> String:
	if a.is_empty():
		return "no samples"
	var sorted := a.duplicate()
	sorted.sort()
	var sum := 0.0
	for v in a:
		sum += v
	return "avg %.2f ms, median %.2f ms, 99 %% under %.2f ms, worst %.2f ms" % [sum / a.size(), sorted[sorted.size() / 2],
			sorted[mini(int(sorted.size() * 0.99), sorted.size() - 1)], sorted[sorted.size() - 1]]


func _report() -> void:
	print("perf: %d frames in %.1f s, window %s" % [_phase.size(), _t, str(get_window().size)])
	print("perf: process phase (all scripts + HUD drawing): ", _stats(_phase))
	print("perf: simulation tick: ", _stats(_sim))
	var gauges: Object = _hud.get("_gauges")
	if gauges != null and gauges.get("redraws") != null:
		print("perf: HUD parts repainted: ", gauges.get("redraws"))
	print("perf: %d frames with a process phase over 4 ms%s" % [_spikes.size(), ":" if not _spikes.is_empty() else ""])
	for line: String in _spikes:
		print("perf:   ", line)
