class_name SfxSynth
extends RefCounted
## Synthesises every VOLTLINE sound effect and the three engine loop layers as mono
## float buffers. Pure functions of their arguments (own seeded noise, no globals),
## so they can run on worker threads in parallel.
##
## Sound design rules, because nobody can listen while this is written:
##   - only sines, low-index FM and filtered noise: no naive saw / square, no aliasing
##   - every layer has a smoothstep attack of a few milliseconds and a closing fade
##   - every buffer is DC-free, faded at both ends and normalised to PEAK (< 0.8)
##   - loops are built from integer-Hz partials (period = buffer) or a cross-faded tail

const RATE := 44100
const PEAK := 0.7

## Every one-shot effect AudioDirector.play() knows, in DESIGN.md section 9 order.
const NAMES: Array[StringName] = [
	&"countdown", &"go", &"cell", &"power_cell", &"drift_1", &"drift_2", &"drift_3",
	&"boost", &"pad", &"overdrive_ready", &"overdrive_start", &"overdrive_end",
	&"wall", &"land", &"fall", &"respawn", &"lap", &"final_lap", &"finish",
]
## Looping engine layers, cross-mixed by AudioDirector.set_engine().
const ENGINE_LAYERS: Array[StringName] = [&"engine_hum", &"engine_whine", &"engine_boost"]

const WAVE_SINE := 0
const WAVE_TRIANGLE := 1   # sine + two odd harmonics, mellow
const WAVE_SQUARE := 2     # sine + 3rd + 5th, hollow
const WAVE_SAW := 3        # six harmonics, 1/n: buzzy but band-limited

# note frequencies (Hz)
const C3 := 130.81
const E3 := 164.81
const A4 := 440.0
const C5 := 523.25
const D5 := 587.33
const E5 := 659.26
const G5 := 783.99
const A5 := 880.0
const B5 := 987.77
const C6 := 1046.5
const E6 := 1318.51
const G6 := 1567.98
const A6 := 1760.0
const B6 := 1975.53
const C7 := 2093.0
const E7 := 2637.02
const G7 := 3135.96


## One-shot effect by name; an empty array for an unknown name.
static func render(sfx: StringName) -> PackedFloat32Array:
	match sfx:
		&"countdown": return _countdown()
		&"go": return _go()
		&"cell": return _cell()
		&"power_cell": return _power_cell()
		&"drift_1": return _drift(1)
		&"drift_2": return _drift(2)
		&"drift_3": return _drift(3)
		&"boost": return _boost()
		&"pad": return _pad()
		&"overdrive_ready": return _overdrive_ready()
		&"overdrive_start": return _overdrive_start()
		&"overdrive_end": return _overdrive_end()
		&"wall": return _wall()
		&"land": return _land()
		&"fall": return _fall()
		&"respawn": return _respawn()
		&"lap": return _lap()
		&"final_lap": return _final_lap()
		&"finish": return _finish_fanfare()
		&"engine_hum": return _engine_hum()
		&"engine_whine": return _engine_whine()
		&"engine_boost": return _engine_boost()
	return PackedFloat32Array()


## 16-bit little-endian PCM for AudioStreamWAV.
static func to_pcm16(buf: PackedFloat32Array) -> PackedByteArray:
	var n := buf.size()
	var out := PackedByteArray()
	out.resize(n * 2)
	for i in n:
		out.encode_s16(i * 2, int(round(clampf(buf[i], -1.0, 1.0) * 32767.0)))
	return out


## Inverse of to_pcm16, for tests and analysis.
static func from_pcm16(pcm: PackedByteArray) -> PackedFloat32Array:
	@warning_ignore("integer_division")
	var n := pcm.size() / 2
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = pcm.decode_s16(i * 2) / 32767.0
	return out


static func make_stream(pcm: PackedByteArray, rate: int, stereo: bool, looped: bool) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = stereo
	s.data = pcm
	if looped:
		@warning_ignore("integer_division")
		var frames := pcm.size() / (4 if stereo else 2)
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = frames
	return s


# ---------------------------------------------------------------------------
# effects
# ---------------------------------------------------------------------------

static func _countdown() -> PackedFloat32Array:
	var b := _buffer(0.28)
	_fm(b, 0.0, 0.27, A4, 2.0, 0.5, 0.05, 1.0, 0.006, 0.065)
	_tone(b, 0.0, 0.27, A5, A5, 0.22, 0.006, 0.04)
	return _finish(b)


static func _go() -> PackedFloat32Array:
	var b := _buffer(1.0)
	_fm(b, 0.0, 0.85, A5, 1.0, 0.9, 0.2, 1.0, 0.008, 0.2)
	_fm(b, 0.0, 0.85, E6, 1.0, 0.6, 0.2, 0.45, 0.008, 0.18)
	_tone(b, 0.0, 0.85, A4, A4, 0.4, 0.012, 0.25)
	_noise(b, 0.0, 0.3, 0.12, 0.02, 0.08, 3000.0, 6000.0, 1500.0, 7)
	_echo(b, 0.11, 0.25)
	return _finish(b)


static func _cell() -> PackedFloat32Array:
	var b := _buffer(0.26)
	_fm(b, 0.0, 0.08, E6, 2.0, 0.4, 0.03, 0.8, 0.004, 0.035)
	_fm(b, 0.065, 0.18, B6, 2.0, 0.4, 0.04, 1.0, 0.004, 0.05)
	return _finish(b)


static func _power_cell() -> PackedFloat32Array:
	var b := _buffer(0.85)
	var notes: Array[float] = [C6, E6, G6, C7]
	for i in 4:
		var last := i == 3
		_fm(b, 0.055 * i, 0.5 if last else 0.2, notes[i], 2.0, 0.5, 0.05,
				1.0 if last else 0.75, 0.004, 0.2 if last else 0.07)
	_tone(b, 0.0, 0.5, C3, C3 * 2.0, 0.5, 0.03, 0.18, WAVE_TRIANGLE)   # weight: a rising "charge"
	_tone(b, 0.165, 0.4, C7 * 2.0, C7 * 2.0, 0.05, 0.005, 0.1)       # sparkle
	_echo(b, 0.09, 0.28)
	return _finish(b)


## Drift stage reached: a rising zip plus 1 / 2 / 3 blips, each stage a fifth-ish higher.
static func _drift(stage: int) -> PackedFloat32Array:
	var zip0: Array[float] = [520.0, 780.0, 1040.0]
	var lengths: Array[float] = [0.22, 0.28, 0.4]
	var b := _buffer(lengths[stage - 1])
	var f0: float = zip0[stage - 1]
	_tone(b, 0.0, 0.09, f0, f0 * 2.0, 0.8, 0.005, 0.08, WAVE_TRIANGLE)
	_noise(b, 0.0, 0.05, 0.22, 0.003, 0.015, 5000.0, 3000.0, 2000.0, 10 + stage)
	match stage:
		1:
			_fm(b, 0.07, 0.14, C6, 3.0, 0.5, 0.03, 0.9, 0.004, 0.04)
		2:
			_fm(b, 0.07, 0.08, G6, 3.0, 0.5, 0.03, 0.9, 0.004, 0.035)
			_fm(b, 0.13, 0.14, G6, 3.0, 0.5, 0.03, 0.75, 0.004, 0.045)
		_:
			_fm(b, 0.07, 0.07, C7, 2.0, 0.5, 0.03, 0.9, 0.004, 0.03)
			_fm(b, 0.125, 0.07, E7, 2.0, 0.5, 0.03, 0.85, 0.004, 0.03)
			_fm(b, 0.18, 0.2, G7, 2.0, 0.4, 0.04, 0.8, 0.004, 0.06)
	return _finish(b)


## Drift boost released: a whoosh with a low surge under it.
static func _boost() -> PackedFloat32Array:
	var b := _buffer(0.75)
	_noise(b, 0.0, 0.3, 2.2, 0.07, 0.3, 500.0, 4500.0, 250.0, 21)
	_noise(b, 0.16, 0.56, 2.0, 0.1, 0.16, 4500.0, 700.0, 250.0, 22)
	_tone(b, 0.0, 0.5, 180.0, 540.0, 0.4, 0.03, 0.15, WAVE_SAW)
	_tone(b, 0.0, 0.3, 100.0, 55.0, 0.4, 0.008, 0.09)
	return _finish(b)


## Boost pad: a quick bright "zwoop" with a ping at the top.
static func _pad() -> PackedFloat32Array:
	var b := _buffer(0.5)
	_tone(b, 0.0, 0.22, 330.0, 1320.0, 0.7, 0.01, 0.12, WAVE_SQUARE)
	_tone(b, 0.0, 0.22, 495.0, 1980.0, 0.3, 0.01, 0.12)
	_noise(b, 0.0, 0.4, 0.45, 0.03, 0.12, 1500.0, 6000.0, 800.0, 23)
	_fm(b, 0.2, 0.28, E6, 2.0, 0.4, 0.05, 0.5, 0.005, 0.07)
	return _finish(b)


static func _overdrive_ready() -> PackedFloat32Array:
	var b := _buffer(1.1)
	_fm(b, 0.0, 0.3, E5, 2.0, 0.6, 0.08, 0.8, 0.005, 0.12)
	_fm(b, 0.09, 0.3, B5, 2.0, 0.6, 0.08, 0.85, 0.005, 0.12)
	_fm(b, 0.18, 0.85, E6, 2.0, 0.6, 0.12, 1.0, 0.005, 0.32)
	_tone(b, 0.18, 0.85, E7, E7, 0.07, 0.02, 0.25, WAVE_SINE, 9.0, 0.012)
	_tone(b, 0.0, 0.6, E3, E3, 0.3, 0.03, 0.2, WAVE_TRIANGLE)
	_echo(b, 0.12, 0.3)
	return _finish(b)


## Riser into an impact with a held bright chord.
static func _overdrive_start() -> PackedFloat32Array:
	var b := _buffer(1.5)
	_tone(b, 0.0, 0.47, 82.41, E5, 0.55, 0.1, 3.0, WAVE_SAW)
	_noise(b, 0.0, 0.47, 0.5, 0.35, 3.0, 400.0, 7000.0, 300.0, 31)
	_tone(b, 0.45, 0.7, 140.0, 50.0, 0.6, 0.006, 0.22)
	_fm(b, 0.45, 1.0, E5, 1.0, 1.2, 0.3, 0.8, 0.006, 0.32)
	_fm(b, 0.45, 1.0, B5, 1.0, 1.0, 0.3, 0.6, 0.006, 0.3)
	_fm(b, 0.45, 1.0, E6, 1.0, 0.8, 0.3, 0.45, 0.006, 0.28)
	_noise(b, 0.45, 0.8, 1.2, 0.004, 0.2, 6000.0, 800.0, 200.0, 33)
	_echo(b, 0.13, 0.3)
	return _finish(b)


## Power-down glide.
static func _overdrive_end() -> PackedFloat32Array:
	var b := _buffer(0.85)
	_tone(b, 0.0, 0.75, D5, 82.41, 0.8, 0.02, 0.3, WAVE_SAW)
	_tone(b, 0.0, 0.75, A5, 123.47, 0.25, 0.02, 0.25)
	_noise(b, 0.0, 0.6, 0.3, 0.02, 0.2, 4000.0, 400.0, 200.0, 41)
	return _finish(b)


static func _wall() -> PackedFloat32Array:
	var b := _buffer(0.26)
	_tone(b, 0.0, 0.24, 130.0, 58.0, 0.6, 0.004, 0.055)
	_tone(b, 0.0, 0.12, 330.0, 150.0, 0.9, 0.003, 0.03, WAVE_SQUARE)   # the knock small speakers can play
	_noise(b, 0.0, 0.1, 3.0, 0.002, 0.024, 1800.0, 500.0, 0.0, 51)
	return _finish(b)


static func _land() -> PackedFloat32Array:
	var b := _buffer(0.36)
	_tone(b, 0.0, 0.34, 95.0, 44.0, 0.8, 0.006, 0.085)
	_tone(b, 0.0, 0.16, 210.0, 95.0, 0.7, 0.005, 0.04, WAVE_TRIANGLE)
	_noise(b, 0.0, 0.16, 2.4, 0.004, 0.04, 1300.0, 350.0, 0.0, 53)
	return _finish(b)


## Falling off the track: a descending whistle with vibrato.
static func _fall() -> PackedFloat32Array:
	var b := _buffer(1.0)
	_tone(b, 0.0, 0.97, 1174.66, 174.61, 0.8, 0.06, 0.6, WAVE_SINE, 7.0, 0.02)
	_tone(b, 0.0, 0.97, 587.33, 87.31, 0.3, 0.06, 0.6, WAVE_TRIANGLE, 7.0, 0.02)
	return _finish(b)


static func _respawn() -> PackedFloat32Array:
	var b := _buffer(0.7)
	var notes: Array[float] = [A4, C5, E5, A5, C6, E6]
	for i in 6:
		var last := i == 5
		_fm(b, 0.045 * i, 0.4 if last else 0.18, notes[i], 2.0, 0.5, 0.04,
				0.9 if last else 0.65, 0.004, 0.15 if last else 0.05)
	_noise(b, 0.0, 0.3, 0.22, 0.18, 0.1, 1500.0, 7000.0, 1000.0, 61)
	_echo(b, 0.08, 0.3)
	return _finish(b)


static func _lap() -> PackedFloat32Array:
	var b := _buffer(0.8)
	_fm(b, 0.0, 0.3, G5, 2.0, 0.7, 0.08, 0.8, 0.005, 0.12)
	_fm(b, 0.12, 0.6, C6, 2.0, 0.7, 0.1, 1.0, 0.005, 0.2)
	_tone(b, 0.12, 0.55, C5, C5, 0.25, 0.01, 0.2)
	_echo(b, 0.1, 0.25)
	return _finish(b)


static func _final_lap() -> PackedFloat32Array:
	var b := _buffer(1.15)
	for i in 3:
		_fm(b, 0.1 * i, 0.09, C6, 2.0, 0.6, 0.04, 0.85, 0.004, 0.04)
	_fm(b, 0.3, 0.75, G6, 2.0, 0.6, 0.1, 1.0, 0.005, 0.25)
	_fm(b, 0.3, 0.75, E6, 2.0, 0.5, 0.1, 0.5, 0.005, 0.22)
	_tone(b, 0.3, 0.7, C5, C5, 0.25, 0.01, 0.22)
	_echo(b, 0.11, 0.28)
	return _finish(b)


static func _finish_fanfare() -> PackedFloat32Array:
	var b := _buffer(2.0)
	var run: Array[float] = [C5, E5, G5, C6]
	for i in 4:
		_fm(b, 0.1 * i, 0.3, run[i], 2.0, 0.7, 0.08, 0.8, 0.005, 0.12)
	var chord: Array[float] = [C5, E5, G5, C6, E6]
	var amps: Array[float] = [0.7, 0.55, 0.55, 0.7, 0.4]
	for i in 5:
		_fm(b, 0.42, 1.5, chord[i], 2.0, 0.7, 0.3, amps[i], 0.006, 0.5)
	_tone(b, 0.42, 1.5, C3, C3, 0.6, 0.01, 0.5, WAVE_TRIANGLE)
	_tone(b, 0.42, 1.2, C7 * 2.0, C7 * 2.0, 0.035, 0.01, 0.3, WAVE_SINE, 8.0, 0.01)
	_echo(b, 0.13, 0.3)
	return _finish(b)


# ---------------------------------------------------------------------------
# engine loops: exactly one second each, every partial an integer number of Hz
# ---------------------------------------------------------------------------

## Low motor hum: harmonics of 64 Hz, a 65 Hz twin for a slow beat, 8 Hz flutter on top.
static func _engine_hum() -> PackedFloat32Array:
	var n := RATE
	var b := PackedFloat32Array()
	b.resize(n)
	var w := TAU / float(n)
	for i in n:
		var p := w * i
		var low := 0.8 * sin(64.0 * p) + 0.6 * sin(128.0 * p + 0.7) \
				+ 0.3 * sin(65.0 * p + 1.3) + 0.25 * sin(130.0 * p + 2.1)
		# a soft formant around the 4th-6th harmonic gives the motor its voice
		var high := 0.5 * sin(192.0 * p + 1.9) + 0.55 * sin(256.0 * p + 0.3) \
				+ 0.5 * sin(320.0 * p + 2.6) + 0.36 * sin(384.0 * p + 1.1) \
				+ 0.22 * sin(448.0 * p + 0.5) + 0.15 * sin(512.0 * p + 2.2) \
				+ 0.1 * sin(640.0 * p + 0.9) + 0.06 * sin(768.0 * p + 1.7)
		b[i] = low + high * (1.0 + 0.25 * sin(8.0 * p))
	return _normalise(b)


## Motor whine: three detuned pairs (6th, 9th and 12th harmonic of the hum).
static func _engine_whine() -> PackedFloat32Array:
	var n := RATE
	var b := PackedFloat32Array()
	b.resize(n)
	var w := TAU / float(n)
	for i in n:
		var p := w * i
		var v := 0.5 * sin(384.0 * p) + 0.35 * sin(387.0 * p + 1.0) \
				+ 0.3 * sin(576.0 * p + 2.0) + 0.2 * sin(580.0 * p + 0.4) \
				+ 0.14 * sin(768.0 * p + 1.5) + 0.09 * sin(773.0 * p + 2.9)
		b[i] = v * (1.0 + 0.12 * sin(5.0 * p))
	return _normalise(b)


## Boost roar: band-passed noise, cross-faded so the tail runs into the head, over two
## low partials.
static func _engine_boost() -> PackedFloat32Array:
	var n := RATE
	var fade := RATE >> 3
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	# constant-level noise: the envelope stays at 1 (tau far longer than the buffer)
	var total := n + fade
	var a := 1.0 - exp(-TAU * 2400.0 / RATE)
	var ah := 1.0 - exp(-TAU * 260.0 / RATE)
	var rng := 97531
	var l1 := 0.0
	var l2 := 0.0
	var hs := 0.0
	# run the filters in before recording, so sample 0 is already in steady state
	for i in 2000 + total:
		rng = (rng * 1103515245 + 12345) & 0x7fffffff
		var white := float(rng) * (1.0 / 1073741824.0) - 1.0
		l1 += (white - l1) * a
		l2 += (l1 - l2) * a
		hs += (l2 - hs) * ah
		if i >= 2000:
			raw[i - 2000] = l2 - hs
	var b := PackedFloat32Array()
	b.resize(n)
	var w := TAU / float(n)
	for i in n:
		var v := raw[i]
		if i < fade:
			# equal-power: the head fades in while the samples that follow the end fade out
			var t := float(i) / float(fade)
			v = raw[i] * sin(t * PI * 0.5) + raw[n + i] * cos(t * PI * 0.5)
		var p := w * i
		b[i] = v * 3.0 + 0.16 * sin(128.0 * p) + 0.1 * sin(192.0 * p + 1.0)
	return _normalise(b)


# ---------------------------------------------------------------------------
# generators (all add into buf, in place)
# ---------------------------------------------------------------------------

static func _buffer(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	b.fill(0.0)
	return b


## Oscillator gliding exponentially from f0 to f1 over dur. atk = smoothstep attack (s),
## tau = exponential decay time constant (s). Optional vibrato (Hz, relative depth).
static func _tone(buf: PackedFloat32Array, t0: float, dur: float, f0: float, f1: float, amp: float,
		atk: float, tau: float, wave: int = WAVE_SINE, vib_hz: float = 0.0, vib_depth: float = 0.0) -> void:
	var start := int(t0 * RATE)
	var n := mini(int(dur * RATE), buf.size() - start)
	if n <= 0:
		return
	var glide := pow(f1 / f0, 1.0 / float(n))
	var inc := TAU * f0 / RATE
	var ph := 0.0
	var atk_n := maxf(atk * RATE, 1.0)
	var rel_n := maxf(minf(0.02 * RATE, n * 0.3), 1.0)
	var decay := exp(-1.0 / (tau * RATE))
	var env := amp
	var vph := 0.0
	var vinc := TAU * vib_hz / RATE
	for i in n:
		var a := minf(i / atk_n, 1.0)
		var r := minf((n - 1 - i) / rel_n, 1.0)
		var v := sin(ph)
		if wave == WAVE_TRIANGLE:
			v = v - sin(3.0 * ph) * 0.111 + sin(5.0 * ph) * 0.04
		elif wave == WAVE_SQUARE:
			v = (v + sin(3.0 * ph) * 0.333 + sin(5.0 * ph) * 0.2) * 0.8
		elif wave == WAVE_SAW:
			v = (v + sin(2.0 * ph) * 0.5 + sin(3.0 * ph) * 0.333 + sin(4.0 * ph) * 0.25
					+ sin(5.0 * ph) * 0.2 + sin(6.0 * ph) * 0.167) * 0.6
		buf[start + i] += v * env * a * a * (3.0 - 2.0 * a) * r * r * (3.0 - 2.0 * r)
		if vinc > 0.0:
			ph += inc * (1.0 + vib_depth * sin(vph))
			vph += vinc
		else:
			ph += inc
		inc *= glide
		env *= decay


## Two-operator FM bell: carrier fc, modulator fc * ratio, index decaying with index_tau.
static func _fm(buf: PackedFloat32Array, t0: float, dur: float, fc: float, ratio: float, index: float,
		index_tau: float, amp: float, atk: float, tau: float) -> void:
	var start := int(t0 * RATE)
	var n := mini(int(dur * RATE), buf.size() - start)
	if n <= 0:
		return
	var inc := TAU * fc / RATE
	var ph := 0.0
	var atk_n := maxf(atk * RATE, 1.0)
	var rel_n := maxf(minf(0.02 * RATE, n * 0.3), 1.0)
	var decay := exp(-1.0 / (tau * RATE))
	var idecay := exp(-1.0 / (index_tau * RATE))
	var env := amp
	var idx := index
	for i in n:
		var a := minf(i / atk_n, 1.0)
		var r := minf((n - 1 - i) / rel_n, 1.0)
		buf[start + i] += sin(ph + idx * sin(ph * ratio)) * env * a * a * (3.0 - 2.0 * a) * r * r * (3.0 - 2.0 * r)
		ph += inc
		env *= decay
		idx *= idecay


## White noise through a two-pole low-pass whose cutoff glides lp0 -> lp1, then a
## one-pole high-pass at hp (0 = none).
static func _noise(buf: PackedFloat32Array, t0: float, dur: float, amp: float, atk: float, tau: float,
		lp0: float, lp1: float, hp: float, noise_seed: int) -> void:
	var start := int(t0 * RATE)
	var n := mini(int(dur * RATE), buf.size() - start)
	if n <= 0:
		return
	var a0 := 1.0 - exp(-TAU * lp0 / RATE)
	var a1 := 1.0 - exp(-TAU * lp1 / RATE)
	var aglide := pow(a1 / a0, 1.0 / float(n))
	var lp := a0
	var ah := 1.0 - exp(-TAU * hp / RATE) if hp > 0.0 else 0.0
	var atk_n := maxf(atk * RATE, 1.0)
	var rel_n := maxf(minf(0.03 * RATE, n * 0.3), 1.0)
	var decay := exp(-1.0 / (tau * RATE))
	var env := amp
	var rng := (noise_seed * 7919 + 104729) & 0x7fffffff
	var l1 := 0.0
	var l2 := 0.0
	var hs := 0.0
	for i in n:
		rng = (rng * 1103515245 + 12345) & 0x7fffffff
		var white := float(rng) * (1.0 / 1073741824.0) - 1.0
		l1 += (white - l1) * lp
		l2 += (l1 - l2) * lp
		hs += (l2 - hs) * ah
		var a := minf(i / atk_n, 1.0)
		var r := minf((n - 1 - i) / rel_n, 1.0)
		buf[start + i] += (l2 - hs) * env * a * a * (3.0 - 2.0 * a) * r * r * (3.0 - 2.0 * r)
		lp *= aglide
		env *= decay


## Damped feedback echo: a little room around the chimes.
static func _echo(buf: PackedFloat32Array, delay: float, gain: float, damp: float = 0.45) -> void:
	var d := int(delay * RATE)
	var lp := 0.0
	for i in range(d, buf.size()):
		lp += (buf[i - d] - lp) * damp
		buf[i] += lp * gain


## One-shot master: remove DC, fade both ends to zero, normalise to PEAK.
static func _finish(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	if n == 0:
		return buf
	var mean := 0.0
	for i in n:
		mean += buf[i]
	mean /= float(n)
	var fade_in := mini(int(0.002 * RATE), n >> 2)
	var fade_out := mini(int(0.012 * RATE), n >> 2)
	var top := 0.0
	for i in n:
		var v := buf[i] - mean
		if i < fade_in:
			v *= float(i) / float(fade_in)
		if i >= n - fade_out:
			var t := float(n - 1 - i) / float(fade_out)
			v *= t * t * (3.0 - 2.0 * t)
		buf[i] = v
		top = maxf(top, absf(v))
	if top > 1.0e-6:
		var g := PEAK / top
		for i in n:
			buf[i] *= g
	return buf


## Loop master: remove DC and normalise, no fades (the loop point must stay intact).
static func _normalise(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	var mean := 0.0
	var i := 0
	while i < n:
		mean += buf[i]
		i += 1
	mean /= float(maxi(n, 1))
	var top := 0.0
	for j in n:
		top = maxf(top, absf(buf[j] - mean))
	if top > 1.0e-6:
		var g := PEAK / top
		for j in n:
			buf[j] = (buf[j] - mean) * g
	return buf
