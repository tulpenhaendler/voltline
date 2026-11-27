extends SceneTree
## AudioDirector, SfxSynth and MusicSynth.
##   - every effect of DESIGN.md section 9 exists; start-up time is measured
##   - every buffer: length, peak below 0.8, not silent, no DC offset, soft start and
##     end; loops meet at the loop point in value and in slope
##   - brightness ordering (zero-crossing rate and RMS frequency): blips high, thumps low
##   - the theme has bass and lead content where the arrangement puts them
##   - play / set_engine / start_music / stop_music / set_muted / auto_wire / shutdown
##     run on the Dummy driver with real playback forced on
##
## AUDIO_DUMP_DIR=/abs/dir additionally writes every buffer there as a .wav file.

const Fakes := preload("res://tests/shot_ui_fakes.gd")

const SECTION_9: Array[StringName] = [
	&"countdown", &"go", &"cell", &"power_cell", &"drift_1", &"drift_2", &"drift_3", &"boost",
	&"pad", &"overdrive_ready", &"overdrive_start", &"overdrive_end", &"wall", &"land", &"fall",
	&"respawn", &"lap", &"final_lap", &"finish",
]

var _fails: PackedStringArray = PackedStringArray()
var _stats: Dictionary = {}


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	# the root only enters the tree after _initialize(); _ready() needs it there
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var audio := AudioDirector.new()
	_check(audio.dry_run, "dry_run should default to true on the Dummy driver")
	audio.dry_run = false
	var t0 := Time.get_ticks_usec()
	root.add_child(audio)
	var main_ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("start-up: main thread blocked %.0f ms (effects + engine, %.0f ms of worker time)" % [main_ms, audio.synth_cpu_ms])
	_check(main_ms < 1000.0, "main-thread start-up took %.0f ms" % main_ms)
	_check(absf(main_ms - audio.synth_main_ms) < 50.0, "synth_main_ms %.0f does not match the measured %.0f" % [audio.synth_main_ms, main_ms])

	for sfx in SECTION_9:
		_check(audio.has_sfx(sfx), "effect %s missing" % sfx)
	_check(SfxSynth.NAMES.size() == SECTION_9.size(), "SfxSynth.NAMES has %d effects, section 9 lists %d" % [SfxSynth.NAMES.size(), SECTION_9.size()])
	_check(not audio.has_sfx(&"nope"), "has_sfx true for an unknown effect")

	# the theme renders in the background; frames keep running meanwhile
	_check(not audio.music_ready or audio.music_ms > 0.0, "music_ready without a time")
	var frames := 0
	while not audio.music_ready and Time.get_ticks_usec() - t0 < 20000000:
		await process_frame
		frames += 1
	print("music: ready %.0f ms after start (%.0f ms of worker time), %d frames ran meanwhile" % [audio.music_ms, audio.music_cpu_ms, frames])
	_check(audio.music_ready, "music was not ready after 20 s")
	_check(audio.music_ms < 8000.0, "music took %.0f ms" % audio.music_ms)
	if not audio.music_ready:
		await _end(audio)
		return

	_test_effects(audio)
	_test_engine_loops(audio)
	_test_music(audio)
	_test_brightness()
	_dump(audio)
	await _test_playback(audio)
	await _test_wiring(audio)
	await _end(audio)


func _end(audio: AudioDirector) -> void:
	await audio.shutdown()
	_check(audio.active_voices() == 0 and not audio.is_music_playing(), "sound still playing after shutdown()")
	audio.play(&"cell")
	audio.start_music()
	_check(audio.active_voices() == 0 and not audio.is_music_playing(), "shutdown() did not close the director")
	audio.queue_free()
	await process_frame
	await process_frame
	if _fails.is_empty():
		print("TEST ui_audio: PASS")
	else:
		print("TEST ui_audio: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


# --- buffers ---------------------------------------------------------------------

## Mono samples of a stream (one channel of a stereo stream).
func _samples(stream: AudioStreamWAV, channel: int = 0) -> PackedFloat32Array:
	var all := SfxSynth.from_pcm16(stream.data)
	if not stream.stereo:
		return all
	@warning_ignore("integer_division")
	var n := all.size() / 2
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = all[i * 2 + channel]
	return out


## {n, seconds, peak, rms, dc, zcr (per second), f_rms (Hz), head (peak of the first
## millisecond), first, last}
func _measure(x: PackedFloat32Array, rate: int) -> Dictionary:
	var n := x.size()
	var peak := 0.0
	var sum := 0.0
	var sq := 0.0
	var dsq := 0.0
	var crossings := 0
	var head := 0.0
	var head_n := int(0.001 * rate)
	var prev := x[0]
	for i in n:
		var v := x[i]
		var a := absf(v)
		peak = maxf(peak, a)
		sum += v
		sq += v * v
		var d := v - prev
		dsq += d * d
		if (v >= 0.0) != (prev >= 0.0):
			crossings += 1
		if i < head_n:
			head = maxf(head, a)
		prev = v
	var seconds := float(n) / rate
	# RMS frequency from the energy of the first difference: |1 - e^-jw|^2 = 4 sin^2(w/2)
	var ratio := clampf(sqrt(dsq / maxf(sq, 1.0e-12)) * 0.5, 0.0, 1.0)
	return {
		"n": n, "seconds": seconds, "peak": peak, "rms": sqrt(sq / n), "dc": sum / n,
		"zcr": crossings / seconds, "f_rms": asin(ratio) * rate / PI, "head": head,
		"first": x[0], "last": x[n - 1],
	}


## How the loop point compares with the neighbourhood: the step and the change of
## slope across the seam, each divided by the RMS of the same quantity over the 4000
## samples on either side. Around 1 = indistinguishable from any other sample.
func _seam(x: PackedFloat32Array) -> Dictionary:
	var n := x.size()
	var step_sq := 0.0
	var bend_sq := 0.0
	var count := 0
	for k in range(-4000, 4000):
		var a := x[posmod(k - 1, n)]
		var b := x[posmod(k, n)]
		var c := x[posmod(k + 1, n)]
		if k == 0 or k == -1:
			continue                     # the seam itself is what gets judged
		step_sq += (c - b) * (c - b)
		bend_sq += (c - 2.0 * b + a) * (c - 2.0 * b + a)
		count += 1
	var step_rms := sqrt(step_sq / count)
	var bend_rms := sqrt(bend_sq / count)
	var jump := absf(x[0] - x[n - 1])
	var bend_in := absf(x[0] - 2.0 * x[n - 1] + x[n - 2])
	var bend_out := absf(x[1] - 2.0 * x[0] + x[n - 1])
	return {
		"jump": jump, "step_rms": step_rms, "value_ratio": jump / maxf(step_rms, 1.0e-6),
		"slope_ratio": maxf(bend_in, bend_out) / maxf(bend_rms, 1.0e-6),
	}


func _test_effects(audio: AudioDirector) -> void:
	print("effect            secs  peak   rms     dc    zcr  f_rms")
	for sfx in SECTION_9:
		var stream := audio.get_stream(sfx)
		if stream == null:
			continue
		_check(stream.format == AudioStreamWAV.FORMAT_16_BITS and not stream.stereo and stream.mix_rate == SfxSynth.RATE,
				"%s: wrong format" % sfx)
		_check(stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s: one-shot must not loop" % sfx)
		var m := _measure(_samples(stream), stream.mix_rate)
		_stats[sfx] = m
		print("%-16s %5.2f  %.2f  %.3f  %+.4f %5d  %5d" % [sfx, m.seconds, m.peak, m.rms, m.dc, int(m.zcr), int(m.f_rms)])
		_check(m.seconds >= 0.15 and m.seconds <= 2.5, "%s: length %.2f s" % [sfx, m.seconds])
		_check(m.peak < 0.8 and m.peak > 0.5, "%s: peak %.3f, want 0.5..0.8" % [sfx, m.peak])
		_check(m.rms > 0.04, "%s: nearly silent (rms %.4f)" % [sfx, m.rms])
		_check(absf(m.dc) < 0.005, "%s: DC offset %.4f" % [sfx, m.dc])
		_check(absf(m.first) < 0.004 and absf(m.last) < 0.004, "%s: does not start and end at zero (%.4f, %.4f)" % [sfx, m.first, m.last])
		_check(m.head < 0.5 * m.peak, "%s: hard attack (%.2f of peak within 1 ms)" % [sfx, m.head / m.peak])


func _test_engine_loops(audio: AudioDirector) -> void:
	for layer in SfxSynth.ENGINE_LAYERS:
		var stream := audio.get_stream(layer)
		_check(stream != null, "%s missing" % layer)
		if stream == null:
			continue
		var x := _samples(stream)
		var m := _measure(x, stream.mix_rate)
		_stats[layer] = m
		var seam := _seam(x)
		print("%-16s %5.2f  %.2f  %.3f  %+.4f %5d  %5d   seam: value x%.2f slope x%.2f" % [layer, m.seconds, m.peak, m.rms, m.dc,
				int(m.zcr), int(m.f_rms), seam.value_ratio, seam.slope_ratio])
		_check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_begin == 0 and stream.loop_end == x.size(),
				"%s: loop points are not the whole buffer" % layer)
		_check(x.size() == SfxSynth.RATE, "%s: %d samples, want exactly one second" % [layer, x.size()])
		_check(m.peak < 0.8 and m.peak > 0.5, "%s: peak %.3f" % [layer, m.peak])
		_check(m.rms > 0.1, "%s: rms %.3f" % [layer, m.rms])
		_check(absf(m.dc) < 0.005, "%s: DC offset %.4f" % [layer, m.dc])
		_check(seam.value_ratio < 3.0, "%s: step of %.4f at the loop point (x%.1f the usual)" % [layer, seam.jump, seam.value_ratio])
		_check(seam.slope_ratio < 4.0, "%s: slope breaks at the loop point (x%.1f)" % [layer, seam.slope_ratio])
	if _stats.has(&"engine_hum") and _stats.has(&"engine_whine") and _stats.has(&"engine_boost"):
		_check(_stats[&"engine_hum"].f_rms < _stats[&"engine_whine"].f_rms
				and _stats[&"engine_whine"].f_rms < _stats[&"engine_boost"].f_rms, "engine layers are not hum < whine < boost in brightness")


func _test_music(audio: AudioDirector) -> void:
	var stream := audio.get_stream(&"music")
	_check(stream != null, "music stream missing")
	if stream == null:
		return
	_check(stream.stereo and stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.mix_rate == MusicSynth.RATE, "music: wrong format")
	@warning_ignore("integer_division")
	var frames := stream.data.size() / 4
	_check(frames == MusicSynth.FRAMES, "music: %d frames, want %d" % [frames, MusicSynth.FRAMES])
	_check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_begin == 0 and stream.loop_end == frames, "music: loop points")
	for ch in 2:
		var x := _samples(stream, ch)
		var m := _measure(x, stream.mix_rate)
		var seam := _seam(x)
		print("music %s          %5.2f  %.2f  %.3f  %+.4f %5d  %5d   seam: value x%.2f slope x%.2f" % ["LR"[ch], m.seconds, m.peak, m.rms, m.dc,
				int(m.zcr), int(m.f_rms), seam.value_ratio, seam.slope_ratio])
		_check(m.peak < 0.8 and m.peak > 0.4, "music %d: peak %.3f" % [ch, m.peak])
		_check(m.rms > 0.08, "music %d: rms %.3f" % [ch, m.rms])
		_check(absf(m.dc) < 0.005, "music %d: DC offset %.4f" % [ch, m.dc])
		_check(seam.value_ratio < 3.0, "music %d: step at the loop point (x%.1f)" % [ch, seam.value_ratio])
		_check(seam.slope_ratio < 4.0, "music %d: slope breaks at the loop point (x%.1f)" % [ch, seam.slope_ratio])
		if ch == 0:
			_music_content(x, stream.mix_rate)

	# the stems themselves: each one sounds, bass is low, lead is high and enters late
	var names := MusicSynth.STEMS
	var rms_f: Dictionary = {}
	for i in names.size():
		var pair: Array = MusicSynth.render_stem(i)
		var left: PackedFloat32Array = pair[0]
		_check(left.size() == MusicSynth.FRAMES, "stem %s: wrong length" % names[i])
		var m := _measure(left, MusicSynth.RATE)
		rms_f[names[i]] = m.f_rms
		print("stem %-6s rms %.3f  f_rms %5d Hz" % [names[i], m.rms * MusicSynth.STEM_GAIN[i], int(m.f_rms)])
		_check(m.rms * MusicSynth.STEM_GAIN[i] > 0.02, "stem %s is nearly silent" % names[i])
		if names[i] == &"lead":
			var intro := _rms_range(left, 0, 4 * MusicSynth.BAR - MusicSynth.BEAT)
			var late := _rms_range(left, 8 * MusicSynth.BAR, 16 * MusicSynth.BAR)
			_check(late > 0.05 and intro < late * 0.25, "lead should rest in bars 1-4 and sing in bars 9-16 (rms %.3f / %.3f)" % [intro, late])
	_check(rms_f[&"bass"] < 400.0, "bass stem is not low (%.0f Hz)" % rms_f[&"bass"])
	_check(rms_f[&"lead"] > 600.0 and rms_f[&"lead"] > 2.5 * rms_f[&"bass"], "lead stem is not clearly above the bass (%.0f Hz)" % rms_f[&"lead"])


## Goertzel power of the mastered track at note frequencies: the bass note of each
## bar's chord must stand out, and so must the lead's long notes.
func _music_content(x: PackedFloat32Array, rate: int) -> void:
	# Bass, bars 1-4 (A, F, C, G): one eighth note on beat 2, where no drum plays.
	# Judged at the second harmonic, which a 0.19 s window can tell apart.
	var roots: Array[float] = [110.0, 87.31, 130.81, 98.0]
	var hits := 0
	for bar in 4:
		var best := -1
		var best_p := 0.0
		for k in roots.size():
			var p := _goertzel(x, bar * MusicSynth.BAR + 4 * MusicSynth.STEP, 6000, roots[k], rate)
			if p > best_p:
				best_p = p
				best = k
		if best == bar:
			hits += 1
	print("music: bass note is the strongest of A/F/C/G in %d of the first 4 bars" % hits)
	_check(hits == 4, "bass notes found in only %d of 4 bars" % hits)
	# lead: E5 held for the first half of bar 11, A5 for the first half of bar 15;
	# compare each with the same span one bar earlier, where the lead plays other notes
	var half := MusicSynth.BAR / 2
	var e5_on := _goertzel(x, 10 * MusicSynth.BAR, half, 659.26, rate)
	var e5_off := _goertzel(x, 9 * MusicSynth.BAR, half, 659.26, rate)
	var a5_on := _goertzel(x, 14 * MusicSynth.BAR, half, 880.0, rate)
	var a5_off := _goertzel(x, 13 * MusicSynth.BAR, half, 880.0, rate)
	print("music: lead E5 bar 11 vs bar 10: x%.1f   lead A5 bar 15 vs bar 14: x%.1f" % [e5_on / maxf(e5_off, 1.0e-12), a5_on / maxf(a5_off, 1.0e-12)])
	_check(e5_on > 4.0 * e5_off, "lead note E5 not found in bar 11")
	_check(a5_on > 4.0 * a5_off, "lead note A5 not found in bar 15")
	# overall balance: what is left below 160 Hz and above 500 Hz (two-pole filters)
	var a_low := 1.0 - exp(-TAU * 160.0 / rate)
	var a_mid := 1.0 - exp(-TAU * 500.0 / rate)
	var l1 := 0.0
	var l2 := 0.0
	var m1 := 0.0
	var m2 := 0.0
	var low_sq := 0.0
	var high_sq := 0.0
	for i in x.size():
		var v := x[i]
		l1 += (v - l1) * a_low
		l2 += (l1 - l2) * a_low
		m1 += (v - m1) * a_mid
		m2 += (m1 - m2) * a_mid
		low_sq += l2 * l2
		high_sq += (v - m2) * (v - m2)
	var low := sqrt(low_sq / x.size())
	var high := sqrt(high_sq / x.size())
	print("music: rms below 160 Hz %.3f, above 500 Hz %.3f" % [low, high])
	_check(low > 0.04 and high > 0.04, "the theme lacks bass or treble (%.3f / %.3f)" % [low, high])
	_check(low < 6.0 * high and high < 6.0 * low, "bass and treble are out of balance (%.3f / %.3f)" % [low, high])


func _goertzel(x: PackedFloat32Array, from: int, count: int, freq: float, rate: int) -> float:
	var coeff := 2.0 * cos(TAU * freq / rate)
	var s1 := 0.0
	var s2 := 0.0
	for i in range(from, from + count):
		var s0 := x[i] + coeff * s1 - s2
		s2 = s1
		s1 = s0
	return (s1 * s1 + s2 * s2 - coeff * s1 * s2) / (float(count) * count)


func _rms_range(x: PackedFloat32Array, from: int, to: int) -> float:
	var sq := 0.0
	for i in range(from, to):
		sq += x[i] * x[i]
	return sqrt(sq / maxi(to - from, 1))


func _test_brightness() -> void:
	if _stats.size() < SECTION_9.size():
		return
	var blips: Array[StringName] = [&"cell", &"power_cell", &"drift_1", &"drift_2", &"drift_3"]
	var thumps: Array[StringName] = [&"wall", &"land"]
	for b in blips:
		_check(_stats[b].zcr > 1500.0 and _stats[b].f_rms > 900.0, "%s is not bright (zcr %.0f, f_rms %.0f)" % [b, _stats[b].zcr, _stats[b].f_rms])
		for t in thumps:
			_check(_stats[b].zcr > 3.0 * _stats[t].zcr, "%s is not clearly brighter than %s" % [b, t])
	for t in thumps:
		_check(_stats[t].zcr < 700.0, "%s is not low (zcr %.0f)" % [t, _stats[t].zcr])
	_check(_stats[&"drift_1"].zcr < _stats[&"drift_2"].zcr and _stats[&"drift_2"].zcr < _stats[&"drift_3"].zcr,
			"drift stages do not rise in pitch")
	_check(_stats[&"power_cell"].seconds > 2.0 * _stats[&"cell"].seconds, "power_cell should be the bigger sound")
	_check(_stats[&"countdown"].zcr < _stats[&"go"].zcr, "go should be higher than the countdown beeps")
	_check(_stats[&"land"].zcr < _stats[&"wall"].zcr, "land should be the lower thump")


func _dump(audio: AudioDirector) -> void:
	var dir := OS.get_environment("AUDIO_DUMP_DIR")
	if dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var names: Array[StringName] = []
	names.append_array(SECTION_9)
	names.append_array(SfxSynth.ENGINE_LAYERS)
	names.append(&"music")
	for sfx in names:
		var copy := audio.get_stream(sfx).duplicate() as AudioStreamWAV
		copy.loop_mode = AudioStreamWAV.LOOP_DISABLED
		var err := copy.save_to_wav(dir.path_join(String(sfx) + ".wav"))
		_check(err == OK, "could not write %s.wav" % sfx)
	print("wrote %d .wav files to %s" % [names.size(), dir])


# --- playback on the Dummy driver ---------------------------------------------------

func _test_playback(audio: AudioDirector) -> void:
	_check(audio.active_voices() == 0, "voices active before anything was played")
	audio.play(&"cell")
	await process_frame
	_check(audio.active_voices() == 1, "play() started %d voices" % audio.active_voices())
	audio.play(&"cell")                       # inside the retrigger window: dropped
	_check(int(audio.play_count.get(&"cell", 0)) == 1, "retrigger inside the window was not dropped")
	audio.play(&"no_such_sound")
	audio.play(&"engine_hum")                 # loops are not playable as one-shots
	_check(not audio.play_count.has(&"no_such_sound") and not audio.play_count.has(&"engine_hum"), "unknown effect was accepted")
	for sfx in SECTION_9:
		audio.play(sfx, 0.8, 1.1)
		await process_frame
	_check(audio.play_count.size() == SECTION_9.size(), "only %d of %d effects played" % [audio.play_count.size(), SECTION_9.size()])
	_check(audio.active_voices() >= 6 and audio.active_voices() <= AudioDirector.VOICES, "voice pool: %d active" % audio.active_voices())
	audio.play(&"lap", 0.0)                   # zero volume: nothing to play
	_check(int(audio.play_count.get(&"lap", 0)) == 1, "zero-volume play was counted")

	# engine: silent until switched on, pitch and layers follow speed and boost
	_check(is_zero_approx(audio.engine_state().level), "engine audible before set_engine()")
	audio.set_engine(0.0, 0.0, true)
	for i in 30:
		audio.advance(1.0 / 60.0)
	var idle := audio.engine_state()
	audio.set_engine(1.0, 0.0, true)
	for i in 60:
		audio.advance(1.0 / 60.0)
	var fast := audio.engine_state()
	audio.set_engine(1.4, 1.0, true)
	for i in 60:
		audio.advance(1.0 / 60.0)
	var boosted := audio.engine_state()
	print("engine: idle pitch %.2f  top speed %.2f (whine %.2f)  overdrive %.2f (boost layer %.2f)" % [idle.pitch, fast.pitch, fast.whine, boosted.pitch, boosted.boost])
	_check(idle.level > 0.9, "engine did not fade in (level %.2f)" % idle.level)
	_check(fast.pitch > idle.pitch * 2.0, "engine pitch does not follow speed")
	_check(fast.whine > idle.whine + 0.2, "whine layer does not follow speed")
	_check(is_zero_approx(fast.boost) and boosted.boost > 0.5, "boost layer does not follow boost")
	_check(boosted.pitch > fast.pitch, "boost does not raise the pitch")
	audio.set_engine(1.0, 0.0, false)
	for i in 120:
		audio.advance(1.0 / 60.0)
	_check(is_zero_approx(audio.engine_state().level), "engine did not fade out")

	# music
	_check(not audio.is_music_playing(), "music playing before start_music()")
	audio.start_music()
	await process_frame
	_check(audio.is_music_playing(), "start_music() did not start the theme")
	audio.music_volume = 0.5
	audio.stop_music()
	_check(not audio.is_music_playing(), "stop_music() did not stop the theme")
	audio.start_music()

	# mute acts on the director's own bus
	var bus := AudioServer.get_bus_index(AudioDirector.BUS)
	_check(bus > 0, "the Voltline bus does not exist")
	audio.set_muted(true)
	_check(audio.is_muted() and AudioServer.is_bus_mute(bus), "set_muted(true) did not mute the bus")
	audio.set_muted(false)
	_check(not audio.is_muted() and not AudioServer.is_bus_mute(bus), "set_muted(false) did not unmute the bus")


func _test_wiring(audio: AudioDirector) -> void:
	var race := Fakes.make_race(null)
	var kart: Fakes.FakeKart = race.player
	audio.auto_wire(race, kart)
	audio.auto_wire(race, kart)               # wiring twice must not double anything
	audio.play_count.clear()
	OS.delay_msec(130)                        # let every retrigger window from above pass
	race.countdown_beat.emit(3)
	race.countdown_beat.emit(0)
	kart.drift_stage_changed.emit(0)
	kart.drift_stage_changed.emit(1)
	kart.drift_stage_changed.emit(2)
	kart.drift_stage_changed.emit(3)
	kart.boost_started.emit(&"drift", 3)
	kart.boost_started.emit(&"pad", 0)
	kart.battery_collected.emit(0, 0.15)
	kart.battery_collected.emit(1, 0.45)
	kart.overdrive_ready.emit()
	kart.overdrive_started.emit()
	kart.overdrive_ended.emit()
	kart.wall_hit.emit(9.0)                   # m/s, as the kart reports them
	kart.landed.emit(15.0)
	kart.fell_off.emit()
	kart.respawned.emit()
	race.lap_completed.emit(kart, 1, 41.0)
	race.lap_completed.emit(race.karts[1], 1, 40.0)      # an AI lap: no sound
	race.kart_finished.emit(race.karts[1], 1)             # an AI finish: no sound
	race.kart_finished.emit(kart, 2)
	var want: Array[StringName] = [&"countdown", &"go", &"drift_1", &"drift_2", &"drift_3", &"boost", &"pad", &"cell",
			&"power_cell", &"overdrive_ready", &"overdrive_start", &"overdrive_end", &"wall", &"land", &"fall",
			&"respawn", &"lap", &"finish"]
	for sfx in want:
		_check(int(audio.play_count.get(sfx, 0)) == 1, "auto_wire: %s played %d times, want 1" % [sfx, int(audio.play_count.get(sfx, 0))])
	_check(not audio.play_count.has(&"final_lap"), "final_lap played too early")
	OS.delay_msec(60)
	race.lap_completed.emit(kart, 2, 40.5)                # two of three done: final lap
	race.lap_completed.emit(kart, 3, 40.2)                # the finish line: fanfare only
	_check(int(audio.play_count.get(&"final_lap", 0)) == 1, "final_lap did not play when lap 2 of 3 was completed")
	_check(int(audio.play_count.get(&"lap", 0)) == 1, "lap played again on the final laps")

	# the engine follows the wired kart
	race.state = Fakes.FakeRace.State.RACING
	kart.speed = 40.0
	for i in 60:
		audio.advance(1.0 / 60.0)
	var cruising := audio.engine_state()
	kart.overdrive_active = true
	kart.speed = 60.0
	for i in 60:
		audio.advance(1.0 / 60.0)
	var overdrive := audio.engine_state()
	_check(cruising.level > 0.9 and cruising.pitch > 1.5, "engine does not follow the wired kart")
	_check(overdrive.boost > 0.5 and overdrive.pitch > cruising.pitch, "engine does not react to Overdrive")
	race.paused = true
	for i in 120:
		audio.advance(1.0 / 60.0)
	_check(is_zero_approx(audio.engine_state().level), "engine keeps running while the race is paused")
	await process_frame

	# without a race, the kart's own lap_completed(lap, lap_time) drives the lap chimes
	var solo := Fakes.FakeKartExtra.new()
	audio.auto_wire(null, solo)
	audio.play_count.clear()
	OS.delay_msec(60)
	solo.lap_completed.emit(1, 40.0)
	solo.lap_completed.emit(2, 40.0)
	_check(int(audio.play_count.get(&"lap", 0)) == 1 and int(audio.play_count.get(&"final_lap", 0)) == 1,
			"the kart's own lap signal did not play lap / final_lap: %s" % str(audio.play_count))
	audio.auto_wire(null, null)
