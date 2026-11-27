class_name AudioDirector
extends Node
## All of VOLTLINE's sound. Nothing is loaded from disk: SfxSynth and MusicSynth
## render every buffer into AudioStreamWAV when this node enters the tree.
##
##   var audio := AudioDirector.new()
##   add_child(audio)                       # effects and engine exist when this returns
##   audio.start_music()                    # starts as soon as the theme is rendered
##   audio.auto_wire(race, player_kart)     # optional: signals -> sounds, engine follows the kart
##
## Start-up: the effects and the engine layers are rendered on the worker pool while
## _ready() waits for them (synth_main_ms, about 0.2 s); the music is rendered in the
## background and installed by _process() when it is done (music_ms, about a second).
##
## Quitting: Godot reports playbacks that are still active when the process exits as
## "ObjectDB instances were leaked at exit". Quit with
##     await audio.shutdown()
##     get_tree().quit()
## to keep the log clean. With the Dummy audio driver (every --headless run and every
## --audio-driver Dummy screenshot run) the director is in dry_run and starts no
## playback at all, so tests of other modules need no shutdown.
##
## Duck-typed like the Hud: auto_wire() only uses the signal and property names of
## DESIGN.md sections 6 and 8 and never names the Kart or RaceManager classes.

signal music_became_ready

const BUS := &"Voltline"
const VOICES := 12
const MASTER_CHUNKS := 8

## Per-effect level (linear) on top of the normalised buffers. Balanced by A-weighted
## loudness so that bright blips do not shout over low thumps.
const GAIN := {
	&"countdown": 0.6, &"go": 0.7, &"cell": 0.31, &"power_cell": 0.5,
	&"drift_1": 0.38, &"drift_2": 0.44, &"drift_3": 0.44, &"boost": 0.7, &"pad": 0.46,
	&"overdrive_ready": 0.5, &"overdrive_start": 1.0, &"overdrive_end": 0.57,
	&"wall": 1.0, &"land": 1.0, &"fall": 0.35, &"respawn": 0.37, &"lap": 0.38,
	&"final_lap": 0.53, &"finish": 0.95,
}
## Minimum milliseconds between two plays of the same effect (default 40): a second
## request inside the window is dropped, so double wiring or a rail scrape cannot stack.
const RETRIGGER_MS := {&"wall": 120, &"land": 120, &"boost": 80, &"pad": 80}
const RETRIGGER_DEFAULT_MS := 40

## auto_wire(): sideways speed into a rail / downward speed at touchdown (m/s) that
## plays the thump at full volume.
const WALL_FULL_SPEED := 14.0
const LAND_FULL_SPEED := 22.0

const ENGINE_GAIN := 0.6
const MUSIC_GAIN := 0.4

## Linear trims (0..1+) for an options menu or integration tuning.
var sfx_volume: float = 1.0
var engine_volume: float = 1.0
var music_volume: float = 1.0:
	set(v):
		music_volume = v
		_apply_music_volume()

## true = render everything and keep all bookkeeping (play_count, engine_state(),
## is_music_playing()), but never start an AudioStreamPlayer. Defaults to true when
## nothing can be heard anyway (Dummy driver). Set false to force real playback.
var dry_run: bool = AudioServer.get_driver_name() == "Dummy"
## How often each effect was accepted by play() (also counted in dry_run).
var play_count: Dictionary = {}

## True once the theme has been rendered and installed.
var music_ready: bool = false
## Measured at start-up, milliseconds.
var synth_main_ms: float = 0.0     # main thread blocked in _ready()
var synth_cpu_ms: float = 0.0      # summed worker time for the effects and engine layers
var music_ms: float = 0.0          # wall time from _ready() until the theme was installed
var music_cpu_ms: float = 0.0      # summed worker time for the theme

var _streams: Dictionary = {}                 # StringName -> AudioStreamWAV
var _voices: Array[AudioStreamPlayer] = []
var _voice_started: PackedInt64Array = PackedInt64Array()
var _last_play: Dictionary = {}               # StringName -> ticks msec
var _engine: Array[AudioStreamPlayer] = []
var _engine_on: bool = false
var _engine_speed: float = 0.0                # targets
var _engine_boost: float = 0.0
var _cur_speed: float = 0.0                   # smoothed
var _cur_boost: float = 0.0
var _cur_level: float = 0.0
var _music: AudioStreamPlayer
var _music_wanted: bool = false
var _muted: bool = false
var _closed: bool = false
var _ever_played: bool = false
var _t_start: int = 0

# background jobs (shared with the worker threads; see _Job)
var _job: _Job
var _stem_task: int = -1
var _master_task: int = -1
var _join_task: int = -1

# auto_wire()
var _race: Object
var _kart: Object
var _combo: int = 0
var _combo_at: int = -100000


## Scratch shared with worker threads. Each task writes only its own slot.
class _Job extends RefCounted:
	var names: Array[StringName] = []
	var pcm: Array[PackedByteArray] = []
	var usec: Array[int] = []
	var stems: Array = []
	var stem_usec: Array[int] = []
	var chunks: Array[PackedByteArray] = []
	var stream: AudioStreamWAV = null    # the finished theme, built by join()

	func render_sfx(i: int) -> void:
		var t := Time.get_ticks_usec()
		pcm[i] = SfxSynth.to_pcm16(SfxSynth.render(names[i]))
		usec[i] = Time.get_ticks_usec() - t

	func render_stem(i: int) -> void:
		var t := Time.get_ticks_usec()
		stems[i] = MusicSynth.render_stem(i)
		stem_usec[i] = Time.get_ticks_usec() - t

	func master(i: int) -> void:
		var t := Time.get_ticks_usec()
		@warning_ignore("integer_division")
		var from := MusicSynth.FRAMES * i / chunks.size()
		@warning_ignore("integer_division")
		var to := MusicSynth.FRAMES * (i + 1) / chunks.size()
		chunks[i] = MusicSynth.master_chunk(stems, from, to)
		stem_usec[MusicSynth.STEMS.size() + i] = Time.get_ticks_usec() - t

	# Last stage, still on a worker: the chunks become one stream (4 MB to copy twice;
	# on the main thread that was a 7 ms frame a moment after start-up).
	func join(_i: int) -> void:
		var all := PackedByteArray()
		for chunk in chunks:
			all.append_array(chunk)
		stream = SfxSynth.make_stream(all, MusicSynth.RATE, true, true)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t_start = Time.get_ticks_usec()
	_ensure_bus()
	_job = _Job.new()
	_job.names.append_array(SfxSynth.NAMES)
	_job.names.append_array(SfxSynth.ENGINE_LAYERS)
	_job.pcm.resize(_job.names.size())
	_job.usec.resize(_job.names.size())
	_job.stems.resize(MusicSynth.STEMS.size())
	_job.chunks.resize(MASTER_CHUNKS)
	_job.stem_usec.resize(MusicSynth.STEMS.size() + MASTER_CHUNKS)
	# the short effects get every core while the main thread waits for them; the music
	# stems are queued behind them and finish in the background
	var sfx_task := WorkerThreadPool.add_group_task(_job.render_sfx, _job.names.size(), -1, true, "voltline sfx")
	WorkerThreadPool.wait_for_group_task_completion(sfx_task)
	_stem_task = WorkerThreadPool.add_group_task(_job.render_stem, MusicSynth.STEMS.size(), -1, false, "voltline music stems")
	for i in _job.names.size():
		var sfx := _job.names[i]
		_streams[sfx] = SfxSynth.make_stream(_job.pcm[i], SfxSynth.RATE, false, SfxSynth.ENGINE_LAYERS.has(sfx))
		synth_cpu_ms += _job.usec[i] / 1000.0
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		add_child(p)
		_voices.append(p)
	_voice_started.resize(VOICES)
	for layer in SfxSynth.ENGINE_LAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		p.stream = _streams[layer]
		p.volume_db = -80.0
		add_child(p)
		_engine.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = BUS
	add_child(_music)
	_apply_music_volume()
	synth_main_ms = (Time.get_ticks_usec() - _t_start) / 1000.0


func _exit_tree() -> void:
	_finish_jobs(true)


func _process(delta: float) -> void:
	advance(delta)


## One frame of housekeeping: installs the music when it is ready, follows the wired
## kart and eases the engine mix. _process() calls it; tests may call it directly.
func advance(delta: float) -> void:
	if _closed:
		return
	if not music_ready:
		_finish_jobs(false)
	if _kart != null:
		_follow_kart()
	_update_engine(delta)


# ---------------------------------------------------------------------------
# public API (DESIGN.md section 9)
# ---------------------------------------------------------------------------

## Plays a one-shot. Unknown names and retriggers inside the effect's window are ignored.
func play(sfx: StringName, volume := 1.0, pitch := 1.0) -> void:
	if _closed or not GAIN.has(sfx) or not _streams.has(sfx) or _voices.is_empty():
		return
	var now := Time.get_ticks_msec()
	var window: int = RETRIGGER_MS.get(sfx, RETRIGGER_DEFAULT_MS)
	if now - int(_last_play.get(sfx, -100000)) < window:
		return
	_last_play[sfx] = now
	var gain: float = GAIN[sfx]
	var level := maxf(volume, 0.0) * gain * sfx_volume
	if level <= 0.0005:
		return
	play_count[sfx] = int(play_count.get(sfx, 0)) + 1
	if dry_run:
		return
	var v := _pick_voice()
	var p := _voices[v]
	_voice_started[v] = now
	p.stream = _streams[sfx]
	p.volume_db = linear_to_db(level)
	p.pitch_scale = clampf(pitch, 0.25, 4.0)
	p.play()
	_ever_played = true


## speed01: |speed| / top speed (values above 1 are fine while boosting).
## boost01: 0 = no boost, 1 = Overdrive. on = false fades the engine out.
func set_engine(speed01: float, boost01: float, on: bool) -> void:
	_engine_speed = clampf(speed01, 0.0, 2.0)
	_engine_boost = clampf(boost01, 0.0, 1.0)
	_engine_on = on


## Starts the theme (from the top). If it is still being rendered it starts when ready.
func start_music() -> void:
	if _closed:
		return
	_music_wanted = true
	if music_ready and _music != null and not dry_run:
		_music.play()
		_ever_played = true


func stop_music() -> void:
	_music_wanted = false
	if _music != null:
		_music.stop()


func set_muted(on: bool) -> void:
	_muted = on
	var idx := AudioServer.get_bus_index(BUS)
	if idx >= 0:
		AudioServer.set_bus_mute(idx, on)


# ---------------------------------------------------------------------------
# extras
# ---------------------------------------------------------------------------

func is_muted() -> bool:
	return _muted


func has_sfx(sfx: StringName) -> bool:
	return GAIN.has(sfx) and _streams.has(sfx)


## The rendered buffer for an effect, an engine layer (SfxSynth.ENGINE_LAYERS) or
## &"music" (null until music_ready).
func get_stream(sfx: StringName) -> AudioStreamWAV:
	return _streams.get(sfx)


## True while the theme is audible (in dry_run: while it would be).
func is_music_playing() -> bool:
	if dry_run:
		return _music_wanted and music_ready and not _closed
	return _music != null and _music.playing


## Stops every sound for good and returns once the audio server has released the
## playbacks (about 0.1 s). Await it before get_tree().quit(), or before freeing the
## director just ahead of a quit; see the note at the top of this file.
func shutdown() -> void:
	_closed = true
	_music_wanted = false
	_engine_on = false
	set_process(false)
	var held: Array[AudioStreamPlayback] = []
	var players: Array[AudioStreamPlayer] = []
	players.append_array(_voices)
	players.append_array(_engine)
	if _music != null:
		players.append(_music)
	for p in players:
		if p.playing:
			held.append(p.get_stream_playback())
		p.stop()
	if not _ever_played or not is_inside_tree():
		return
	var after_stop: Array[int] = []
	for pb in held:
		after_stop.append(pb.get_reference_count())
	# the server lets go after one mix cycle plus one of its main-thread updates
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		await get_tree().process_frame
		var pending := false
		for i in held.size():
			if held[i].get_reference_count() >= after_stop[i]:
				pending = true
		if not pending and Time.get_ticks_msec() - t0 >= 100:
			break


## Number of one-shot voices currently sounding.
func active_voices() -> int:
	var n := 0
	for p in _voices:
		if p.playing:
			n += 1
	return n


## What the engine mix is doing right now: {pitch, hum, whine, boost, level}.
func engine_state() -> Dictionary:
	return {
		"pitch": _engine_pitch(), "level": _cur_level,
		"hum": _layer_gain(0), "whine": _layer_gain(1), "boost": _layer_gain(2),
	}


## Blocks until the theme is rendered and installed (tests; never needed in the game).
func wait_until_ready() -> void:
	_finish_jobs(true)


## shutdown(), then SceneTree.quit(): the clean way out of the game.
func quit_game(exit_code: int = 0) -> void:
	await shutdown()
	if is_inside_tree():
		get_tree().quit(exit_code)


## Optional one-call wiring. Connects every signal the race and the player's kart
## have (by name, see DESIGN.md sections 6 and 8) to its sound, and from then on
## drives the engine tone from the kart every frame. Either argument may be null.
## Wire sounds by hand instead if you prefer; doing both is harmless because play()
## drops retriggers.
func auto_wire(race: Object, player_kart: Object) -> void:
	_race = race
	_kart = player_kart
	if player_kart != null:
		_link(player_kart, &"drift_stage_changed", _on_drift_stage)
		_link(player_kart, &"boost_started", _on_boost)
		_link(player_kart, &"battery_collected", _on_battery)
		_link(player_kart, &"overdrive_ready", _on_overdrive_ready)
		_link(player_kart, &"overdrive_started", _on_overdrive_started)
		_link(player_kart, &"overdrive_ended", _on_overdrive_ended)
		_link(player_kart, &"wall_hit", _on_wall)
		_link(player_kart, &"landed", _on_landed)
		_link(player_kart, &"fell_off", _on_fell_off)
		_link(player_kart, &"respawned", _on_respawned)
	if race != null:
		_link(race, &"countdown_beat", _on_countdown_beat)
		_link(race, &"lap_completed", _on_lap)
		_link(race, &"kart_finished", _on_finished)
	if player_kart != null and (race == null or not race.has_signal(&"lap_completed")):
		_link(player_kart, &"lap_completed", _on_own_lap)   # the kart's own (lap, lap_time)


# ---------------------------------------------------------------------------
# signal handlers
# ---------------------------------------------------------------------------

func _link(obj: Object, sig: StringName, target: Callable) -> void:
	if obj.has_signal(sig) and not obj.is_connected(sig, target):
		obj.connect(sig, target)


func _on_drift_stage(stage: int) -> void:
	if stage >= 1 and stage <= 3:
		play(StringName("drift_%d" % stage))


func _on_boost(kind: StringName, stage: int) -> void:
	if kind == &"pad":
		play(&"pad")
	elif kind == &"drift":
		var st := clampi(stage, 1, 3)
		play(&"boost", 0.7 + 0.1 * st, 0.9 + 0.08 * st)
	else:
		play(&"boost", 0.9, 1.1)


func _on_overdrive_ready() -> void:
	play(&"overdrive_ready")


func _on_overdrive_started() -> void:
	play(&"overdrive_start")


func _on_overdrive_ended() -> void:
	play(&"overdrive_end")


func _on_fell_off() -> void:
	play(&"fall")


func _on_respawned() -> void:
	play(&"respawn")


## Cells picked up in quick succession climb a pentatonic scale.
func _on_battery(kind: int, _charge: float) -> void:
	if kind == 1:
		play(&"power_cell")
		return
	var now := Time.get_ticks_msec()
	_combo = _combo + 1 if now - _combo_at < 1600 else 0
	_combo_at = now
	var steps: Array[int] = [0, 2, 4, 7, 9, 12]
	var semis: int = steps[mini(_combo, steps.size() - 1)]
	play(&"cell", 1.0, pow(2.0, semis / 12.0))


## strength: sideways m/s into the rail, as the kart reports it. Harder = louder, lower.
func _on_wall(strength: float) -> void:
	var k := clampf(strength / WALL_FULL_SPEED, 0.0, 1.0)
	play(&"wall", 0.35 + 0.65 * k, 1.12 - 0.22 * k)


## impact: downward m/s at touchdown.
func _on_landed(impact: float) -> void:
	var k := clampf(impact / LAND_FULL_SPEED, 0.0, 1.0)
	play(&"land", 0.3 + 0.7 * k, 1.08 - 0.16 * k)


func _on_countdown_beat(n: int) -> void:
	play(&"go" if n <= 0 else &"countdown")


func _on_lap(kart: Variant, lap: int, _lap_time: float) -> void:
	if not is_same(kart, _kart):
		return
	var total := 3
	if _race != null and _race.get(&"total_laps") != null:
		total = int(_race.get(&"total_laps"))
	if lap >= total:
		return                      # the finish fanfare covers the last line crossing
	play(&"final_lap" if lap == total - 1 else &"lap")


func _on_own_lap(lap: int, lap_time: float) -> void:
	_on_lap(_kart, lap, lap_time)


func _on_finished(kart: Variant, _place: int) -> void:
	if is_same(kart, _kart):
		play(&"finish")


func _follow_kart() -> void:
	if not is_instance_valid(_kart):
		_kart = null
		_engine_on = false
		return
	var top := maxf(_prop(_kart, &"top_speed", 40.0), 1.0)
	var speed01 := absf(_prop(_kart, &"speed", 0.0)) / top
	var boost01 := clampf((_prop(_kart, &"boost_factor", 1.0) - 1.0) / 0.5, 0.0, 0.8)
	if _prop(_kart, &"overdrive_active", 0.0) > 0.5:
		boost01 = 1.0
	var running := _prop(_kart, &"respawning", 0.0) < 0.5
	if _race != null and is_instance_valid(_race):
		var state := int(_prop(_race, &"state", 2.0))
		running = running and state != 0 and _prop(_race, &"paused", 0.0) < 0.5
	set_engine(speed01, boost01, running)


static func _prop(obj: Object, prop: StringName, fallback: float) -> float:
	var v: Variant = obj.get(prop)
	if v == null:
		return fallback
	return float(v)


# ---------------------------------------------------------------------------
# engine mix
# ---------------------------------------------------------------------------

func _engine_pitch() -> float:
	return clampf(0.6 + 1.2 * pow(minf(_cur_speed, 1.6), 0.9) + 0.3 * _cur_boost, 0.5, 3.2)


func _layer_gain(layer: int) -> float:
	var sp := minf(_cur_speed, 1.0)
	match layer:
		0: return lerpf(0.55, 0.8, sp) * (1.0 - 0.25 * _cur_boost)
		1: return 0.45 * pow(sp, 1.6) + 0.15 * _cur_boost
		_: return 0.9 * _cur_boost
	return 0.0


func _update_engine(delta: float) -> void:
	if _engine.is_empty():
		return
	var on := _engine_on and not (is_inside_tree() and get_tree().paused)
	var k := 1.0 - exp(-delta * 9.0)
	_cur_speed += (_engine_speed - _cur_speed) * k
	_cur_boost += (_engine_boost - _cur_boost) * (1.0 - exp(-delta * 6.0))
	_cur_level += ((1.0 if on else 0.0) - _cur_level) * (1.0 - exp(-delta * 7.0))
	if _cur_level < 0.002 and not on:
		_cur_level = 0.0
		for p in _engine:
			if p.playing:
				p.stop()
		return
	if dry_run:
		return
	var pitch := _engine_pitch()
	for i in _engine.size():
		var p := _engine[i]
		var g := _layer_gain(i) * _cur_level * ENGINE_GAIN * engine_volume
		p.volume_db = linear_to_db(maxf(g, 0.0001))
		p.pitch_scale = pitch
		if not p.playing:
			p.play()
			_ever_played = true


# ---------------------------------------------------------------------------
# internals
# ---------------------------------------------------------------------------

func _apply_music_volume() -> void:
	if _music != null:
		_music.volume_db = linear_to_db(maxf(MUSIC_GAIN * music_volume, 0.0001))


func _pick_voice() -> int:
	var oldest := 0
	for i in _voices.size():
		if not _voices[i].playing:
			return i
		if _voice_started[i] < _voice_started[oldest]:
			oldest = i
	return oldest


## Own bus with a limiter, so stacked effects over engine and music cannot clip.
## The bus outlives the director, so a mute survives a scene reload.
func _ensure_bus() -> void:
	var existing := AudioServer.get_bus_index(BUS)
	if existing >= 0:
		_muted = AudioServer.is_bus_mute(existing)
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, BUS)
	AudioServer.set_bus_send(idx, &"Master")
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.pre_gain_db = 0.0
	AudioServer.add_bus_effect(idx, limiter)
	AudioServer.set_bus_mute(idx, _muted)


## Advances the background music pipeline: stems -> master chunks -> one stream, all
## on worker threads; the main thread only installs the result.
## block = true waits for each stage instead of polling.
func _finish_jobs(block: bool) -> void:
	if music_ready or _job == null:
		return
	if _stem_task >= 0:
		if not block and not WorkerThreadPool.is_group_task_completed(_stem_task):
			return
		WorkerThreadPool.wait_for_group_task_completion(_stem_task)
		_stem_task = -1
		_master_task = WorkerThreadPool.add_group_task(_job.master, MASTER_CHUNKS, -1, false, "voltline music master")
	if _master_task >= 0:
		if not block and not WorkerThreadPool.is_group_task_completed(_master_task):
			return
		WorkerThreadPool.wait_for_group_task_completion(_master_task)
		_master_task = -1
		_join_task = WorkerThreadPool.add_group_task(_job.join, 1, 1, false, "voltline music join")
	if _join_task >= 0:
		if not block and not WorkerThreadPool.is_group_task_completed(_join_task):
			return
		WorkerThreadPool.wait_for_group_task_completion(_join_task)
		_join_task = -1
		for t in _job.stem_usec:
			music_cpu_ms += t / 1000.0
		_job.stems.clear()
		_job.chunks.clear()
		var stream := _job.stream
		_job.stream = null
		_streams[&"music"] = stream
		music_ready = true
		music_ms = (Time.get_ticks_usec() - _t_start) / 1000.0
		if _music != null and is_inside_tree() and not _closed:
			_music.stream = stream
			if _music_wanted and not dry_run:
				_music.play()
				_ever_played = true
		music_became_ready.emit()
