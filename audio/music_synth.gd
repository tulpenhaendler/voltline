class_name MusicSynth
extends RefCounted
## The VOLTLINE theme: a 16-bar synthwave loop in A minor at 116 BPM, rendered as five
## stereo stems (drums, bass, pad, arp, lead) and mastered into 16-bit PCM.
##
## Everything is laid out on a grid of 16th notes of exactly STEP samples and every
## voice writes with wrap-around, so release tails and echoes that run past the end
## land at the start: the loop is seamless by construction.
##
## Pure static functions with no shared state: render_stem() and master_chunk() are
## run on worker threads by AudioDirector.

const RATE := 32000
const STEP := 4138                    # samples per 16th note (116.0 BPM)
const BARS := 16
const STEPS := BARS * 16
const FRAMES := STEPS * STEP          # 33.1 s
const BEAT := STEP * 4
const BAR := STEP * 16

const STEMS: Array[StringName] = [&"drums", &"bass", &"pad", &"arp", &"lead"]
const STEM_GAIN: Array[float] = [1.0, 0.62, 0.3, 0.6, 0.28]
const MASTER_DRIVE := 0.8             # gain into the soft limiter
const MASTER_CEILING := 0.7           # output never exceeds this (tanh limiter)

const TABLE := 2048
const TABLE_MASK := 2047

# chords: 0 Am, 1 F, 2 C, 3 G, 4 Em, 5 E
const BAR_CHORD: Array[int] = [0, 1, 2, 3, 0, 1, 2, 3, 1, 3, 0, 4, 1, 3, 0, 5]
const BASS_NOTE: Array[int] = [33, 29, 36, 31, 28, 28]            # A1 F1 C2 G1 E1 E1
const PAD_NOTES: Array = [[57, 60, 64], [57, 60, 65], [55, 60, 64], [55, 59, 62], [55, 59, 64], [56, 59, 64]]
const ARP_NOTES: Array = [[69, 72, 76, 81], [69, 72, 77, 81], [67, 72, 76, 79], [67, 71, 74, 79], [67, 71, 76, 79], [68, 71, 76, 80]]
const ARP_ORDER: Array[int] = [0, 1, 2, 3, 2, 1, 0, 1, 2, 3, 2, 1, 0, 2, 3, 2]

# lead: [bar, step, length in steps, midi note, gain]
const LEAD: Array = [
	[4, 0, 15, 76, 0.5], [5, 0, 15, 77, 0.5], [6, 0, 15, 76, 0.5], [7, 0, 15, 74, 0.5],
	[8, 0, 6, 72, 1.0], [8, 6, 2, 69, 0.8], [8, 8, 4, 72, 0.9], [8, 12, 4, 77, 1.0],
	[9, 0, 6, 74, 1.0], [9, 6, 2, 71, 0.8], [9, 8, 4, 74, 0.9], [9, 12, 4, 79, 1.0],
	[10, 0, 8, 76, 1.0], [10, 8, 2, 74, 0.8], [10, 10, 2, 72, 0.8], [10, 12, 4, 76, 0.9],
	[11, 0, 10, 71, 1.0], [11, 12, 2, 67, 0.8], [11, 14, 2, 71, 0.8],
	[12, 0, 6, 72, 1.0], [12, 6, 2, 69, 0.8], [12, 8, 4, 72, 0.9], [12, 12, 4, 77, 1.0],
	[13, 0, 6, 74, 1.0], [13, 6, 2, 71, 0.8], [13, 8, 4, 74, 0.9], [13, 12, 4, 79, 1.0],
	[14, 0, 8, 81, 1.0], [14, 8, 4, 79, 0.9], [14, 12, 4, 76, 0.9],
	[15, 0, 4, 76, 1.0], [15, 4, 4, 74, 0.9], [15, 8, 4, 71, 0.9], [15, 12, 4, 68, 1.0],
]


## One stem as [left, right], each FRAMES long. index into STEMS.
static func render_stem(index: int) -> Array:
	var l := PackedFloat32Array()
	var r := PackedFloat32Array()
	l.resize(FRAMES)
	r.resize(FRAMES)
	l.fill(0.0)
	r.fill(0.0)
	match index:
		0: _drums(l, r)
		1: _bass(l, r)
		2: _pad(l, r)
		3: _arp(l, r)
		4: _lead(l, r)
	return [l, r]


## Mixes frames [from, to) of the stems (Array of [left, right]) through the soft
## limiter into interleaved 16-bit stereo PCM.
static func master_chunk(stems: Array, from: int, to: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize((to - from) * 4)
	var ls: Array[PackedFloat32Array] = []
	var rs: Array[PackedFloat32Array] = []
	for i in stems.size():
		var pair: Array = stems[i]
		ls.append(pair[0])
		rs.append(pair[1])
	var l0 := ls[0]
	var l1 := ls[1]
	var l2 := ls[2]
	var l3 := ls[3]
	var l4 := ls[4]
	var r0 := rs[0]
	var r1 := rs[1]
	var r2 := rs[2]
	var r3 := rs[3]
	var r4 := rs[4]
	var g0 := STEM_GAIN[0] * MASTER_DRIVE
	var g1 := STEM_GAIN[1] * MASTER_DRIVE
	var g2 := STEM_GAIN[2] * MASTER_DRIVE
	var g3 := STEM_GAIN[3] * MASTER_DRIVE
	var g4 := STEM_GAIN[4] * MASTER_DRIVE
	var scale := MASTER_CEILING * 32767.0
	var o := 0
	for i in range(from, to):
		var vl := l0[i] * g0 + l1[i] * g1 + l2[i] * g2 + l3[i] * g3 + l4[i] * g4
		var vr := r0[i] * g0 + r1[i] * g1 + r2[i] * g2 + r3[i] * g3 + r4[i] * g4
		out.encode_s16(o, int(round(tanh(vl) * scale)))
		out.encode_s16(o + 2, int(round(tanh(vr) * scale)))
		o += 4
	return out


## Whole track on the calling thread (tests, tools). Returns interleaved 16-bit stereo.
static func render_all() -> PackedByteArray:
	var stems: Array = []
	for i in STEMS.size():
		stems.append(render_stem(i))
	return master_chunk(stems, 0, FRAMES)


static func hz(midi: int) -> float:
	return 440.0 * pow(2.0, (midi - 69) / 12.0)


# ---------------------------------------------------------------------------
# stems
# ---------------------------------------------------------------------------

static func _drums(l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var kick := _kick()
	var snare := _snare()
	var hat := _hat(0.05, 0.011)
	var open_hat := _hat(0.22, 0.06)
	for bar in BARS:
		var base := bar * BAR
		var half_time := bar < 4
		for step in 16:
			var at := base + step * STEP
			if half_time:
				if step == 0 or step == 10:
					_mix(l, r, kick, at, 0.9, 0.9)
				if step == 8:
					_mix(l, r, snare, at, 0.5, 0.5)
				if step % 2 == 0:
					_mix(l, r, hat, at, 0.1, 0.15)
			else:
				if step % 4 == 0:
					_mix(l, r, kick, at, 0.9, 0.9)
				if step == 4 or (step == 12 and bar != BARS - 1):
					_mix(l, r, snare, at, 0.55, 0.55)
				var hat_gain := 0.2 if step % 4 == 2 else (0.07 if step % 2 == 1 else 0.11)
				_mix(l, r, hat, at, hat_gain * 0.7, hat_gain)
		if bar == 7 or bar == 15:
			_mix(l, r, open_hat, base + 14 * STEP, 0.12, 0.17)
		if bar == 3 or bar == 7:
			_mix(l, r, snare, base + 14 * STEP, 0.3, 0.3)          # pickup
		if bar == BARS - 1:
			var fill: Array[float] = [0.3, 0.4, 0.5, 0.62]
			for k in 4:                                               # turnaround fill
				_mix(l, r, snare, base + (12 + k) * STEP, fill[k], fill[k])


static func _bass(l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var bright := _table([1.0, 0.7, 0.5, 0.42, 0.3, 0.25, 0.18, 0.14, 0.1, 0.08])
	var dull := _table([1.0, 0.5, 0.25, 0.1])
	var notes := {}
	for bar in BARS:
		var root: int = BASS_NOTE[BAR_CHORD[bar]]
		for k in 8:
			var midi := root + (12 if k == 7 else 0)
			if not notes.has(midi):
				notes[midi] = _pluck(hz(midi), int(STEP * 1.8), bright, dull, 0.12, 0.3, 0.004)
			var note: PackedFloat32Array = notes[midi]
			var g := 0.72 if k % 2 == 0 else 1.0                      # duck under the kick
			_mix(l, r, note, bar * BAR + k * 2 * STEP, g, g)


## Detuned three-note chords with a slow attack, pumping on every beat.
static func _pad(l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var saw := _table([1.0, 0.48, 0.3, 0.2, 0.14, 0.1, 0.07, 0.05, 0.035, 0.025])
	var duck := PackedFloat32Array()
	duck.resize(BEAT)
	for i in BEAT:
		duck[i] = 1.0 - 0.5 * exp(-float(i) / (0.11 * RATE))
	var length := BAR + STEP * 2
	var atk := 0.14 * RATE
	var rel := float(STEP * 2)
	var cache := {}
	for bar in BARS:
		var chord: int = BAR_CHORD[bar]
		if not cache.has(chord):
			var cl := PackedFloat32Array()
			var cr := PackedFloat32Array()
			cl.resize(length)
			cr.resize(length)
			var ns: Array = PAD_NOTES[chord]
			var detune := pow(2.0, 5.0 / 1200.0)
			var k := float(TABLE) / RATE
			var i0 := hz(ns[0]) * k
			var i1 := hz(ns[1]) * k
			var i2 := hz(ns[2]) * k
			var a0 := 0.0
			var a1 := 300.0
			var a2 := 900.0
			var b0 := 500.0
			var b1 := 1200.0
			var b2 := 100.0
			for i in length:
				var a := minf(i / atk, 1.0)
				var rr := minf((length - 1 - i) / rel, 1.0)
				var e := a * a * (3.0 - 2.0 * a) * rr * rr * (3.0 - 2.0 * rr)
				cl[i] = (saw[int(a0) & TABLE_MASK] + saw[int(a1) & TABLE_MASK] + saw[int(a2) & TABLE_MASK]) * e
				cr[i] = (saw[int(b0) & TABLE_MASK] + saw[int(b1) & TABLE_MASK] + saw[int(b2) & TABLE_MASK]) * e
				a0 += i0 / detune
				a1 += i1 * detune
				a2 += i2 / detune
				b0 += i0 * detune
				b1 += i1 / detune
				b2 += i2 * detune
			cache[chord] = [cl, cr]
		var pair: Array = cache[chord]
		var src_l: PackedFloat32Array = pair[0]
		var src_r: PackedFloat32Array = pair[1]
		var start := bar * BAR
		for i in length:
			var j := start + i
			if j >= FRAMES:
				j -= FRAMES
			var d := duck[i % BEAT]
			# a little of each side in the other keeps it wide but mono-compatible
			l[j] += (src_l[i] * 0.8 + src_r[i] * 0.2) * d
			r[j] += (src_r[i] * 0.8 + src_l[i] * 0.2) * d


## Plucked 16th-note arpeggio with a ping-pong dotted-eighth echo. Thins out to
## eighths in the second half to leave room for the lead.
static func _arp(l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var bright := _table([1.0, 0.55, 0.4, 0.28, 0.2, 0.14, 0.1, 0.07])
	var dull := _table([1.0, 0.2])
	var notes := {}
	for bar in BARS:
		var tones: Array = ARP_NOTES[BAR_CHORD[bar]]
		var sparse := bar >= 8
		for step in 16:
			if sparse and step % 2 == 1:
				continue
			var midi: int = tones[ARP_ORDER[step]]
			if not notes.has(midi):
				notes[midi] = _pluck(hz(midi), int(0.24 * RATE), bright, dull, 0.05, 0.085, 0.003)
			var note: PackedFloat32Array = notes[midi]
			var g := 1.0 if step % 4 == 0 else (0.8 if step % 2 == 0 else 0.62)
			if sparse:
				g *= 0.7
			var at := bar * BAR + step * STEP
			var right_side := step % 2 == 1 if not sparse else step % 4 == 2
			var near := 0.75 * g
			var far := 0.45 * g
			if right_side:
				_mix(l, r, note, at, far, near)
				_mix(l, r, note, at + 3 * STEP, 0.36 * g, 0.1 * g)
				_mix(l, r, note, at + 6 * STEP, 0.05 * g, 0.16 * g)
			else:
				_mix(l, r, note, at, near, far)
				_mix(l, r, note, at + 3 * STEP, 0.1 * g, 0.36 * g)
				_mix(l, r, note, at + 6 * STEP, 0.16 * g, 0.05 * g)


## Singing lead with delayed vibrato and a quarter-note echo.
static func _lead(l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var tab := _table([1.0, 0.12, 0.34, 0.06, 0.18, 0.03, 0.09, 0.0, 0.04])
	for ev: Array in LEAD:
		var bar: int = ev[0]
		var step: int = ev[1]
		var steps: int = ev[2]
		var midi: int = ev[3]
		var gain: float = ev[4]
		var n := steps * STEP + int(0.05 * RATE)
		var note := PackedFloat32Array()
		note.resize(n)
		var inc := hz(midi) * TABLE / RATE
		var p := 0.0
		var atk := 0.03 * RATE
		var rel := 0.07 * RATE
		var decay := exp(-1.0 / (1.6 * RATE))
		var env := 1.0
		var vib_inc := TAU * 5.4 / RATE
		var vib_from := 0.16 * RATE
		var vib_ramp := 0.25 * RATE
		for i in n:
			var a := minf(i / atk, 1.0)
			var rr := minf((n - 1 - i) / rel, 1.0)
			note[i] = tab[int(p) & TABLE_MASK] * env * a * a * (3.0 - 2.0 * a) * rr * rr * (3.0 - 2.0 * rr)
			var depth := clampf((i - vib_from) / vib_ramp, 0.0, 1.0) * 0.0045
			p += inc * (1.0 + depth * sin(vib_inc * i))
			env *= decay
		var at := bar * BAR + step * STEP
		_mix(l, r, note, at, 0.8 * gain, 0.8 * gain)
		_mix(l, r, note, at + 4 * STEP, 0.26 * gain, 0.08 * gain)
		_mix(l, r, note, at + 8 * STEP, 0.04 * gain, 0.12 * gain)


# ---------------------------------------------------------------------------
# instruments
# ---------------------------------------------------------------------------

static func _kick() -> PackedFloat32Array:
	var n := int(0.34 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var atk := 0.003 * RATE
	var rel := 0.05 * RATE
	for i in n:
		var t := float(i) / RATE
		var f := 46.0 + 110.0 * exp(-t / 0.035)
		var a := minf(i / atk, 1.0)
		var rr := minf((n - 1 - i) / rel, 1.0)
		out[i] = sin(ph) * exp(-t / 0.13) * a * rr
		ph += TAU * f / RATE
	return out


## Tone plus band-passed noise with a short held tail (the gated-reverb snare).
static func _snare() -> PackedFloat32Array:
	var n := int(0.27 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := 424243
	var lp := 0.0
	var hs := 0.0
	var al := 1.0 - exp(-TAU * 6500.0 / RATE)
	var ah := 1.0 - exp(-TAU * 1200.0 / RATE)
	var ph := 0.0
	var atk := 0.002 * RATE
	var gate_end := 0.2 * RATE
	var gate_fade := 0.05 * RATE
	for i in n:
		var t := float(i) / RATE
		rng = (rng * 1103515245 + 12345) & 0x7fffffff
		var white := float(rng) * (1.0 / 1073741824.0) - 1.0
		lp += (white - lp) * al
		hs += (lp - hs) * ah
		var noise := lp - hs
		var a := minf(i / atk, 1.0)
		var gate := clampf((gate_end + gate_fade - i) / gate_fade, 0.0, 1.0)
		var body := sin(ph) * exp(-t / 0.045) * 0.7
		var hiss := noise * (exp(-t / 0.06) + 0.22) * 1.3
		out[i] = (body + hiss) * a * gate * gate
		ph += TAU * (160.0 + 40.0 * exp(-t / 0.02)) / RATE
	return out


## Hi-hat: twice-differenced noise (a steep high-pass) with a short decay.
static func _hat(seconds: float, tau: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := 808081
	var p1 := 0.0
	var p2 := 0.0
	var atk := 0.001 * RATE
	var rel := 0.01 * RATE
	for i in n:
		rng = (rng * 1103515245 + 12345) & 0x7fffffff
		var white := float(rng) * (1.0 / 1073741824.0) - 1.0
		var d1 := white - p1
		p1 = white
		var d2 := d1 - p2
		p2 = d1
		var a := minf(i / atk, 1.0)
		var rr := minf((n - 1 - i) / rel, 1.0)
		out[i] = d2 * 0.3 * exp(-float(i) / (tau * RATE)) * a * rr
	return out


## A plucked note: starts on the bright table and decays toward the dull one.
static func _pluck(freq: float, n: int, bright: PackedFloat32Array, dull: PackedFloat32Array,
		bright_tau: float, amp_tau: float, attack: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var inc := freq * TABLE / RATE
	var p := 0.0
	var atk := maxf(attack * RATE, 1.0)
	var rel := maxf(minf(0.03 * RATE, n * 0.3), 1.0)
	var decay := exp(-1.0 / (amp_tau * RATE))
	var bdecay := exp(-1.0 / (bright_tau * RATE))
	var env := 1.0
	var b := 1.0
	for i in n:
		var k := int(p) & TABLE_MASK
		var a := minf(i / atk, 1.0)
		var rr := minf((n - 1 - i) / rel, 1.0)
		var d := dull[k]
		out[i] = (d + (bright[k] - d) * b) * env * a * a * (3.0 - 2.0 * a) * rr * rr * (3.0 - 2.0 * rr)
		p += inc
		env *= decay
		b *= bdecay
	return out


## One cycle of a band-limited wave from harmonic amplitudes, normalised to peak 1.
static func _table(harmonics: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(TABLE)
	var top := 0.0
	for i in TABLE:
		var x := TAU * i / TABLE
		var v := 0.0
		for h in harmonics.size():
			var amp: float = harmonics[h]
			v += amp * sin((h + 1) * x)
		out[i] = v
		top = maxf(top, absf(v))
	for i in TABLE:
		out[i] /= top
	return out


## Adds src at start (any integer; wraps round the loop) with per-channel gain.
static func _mix(l: PackedFloat32Array, r: PackedFloat32Array, src: PackedFloat32Array,
		start: int, gain_l: float, gain_r: float) -> void:
	var total := l.size()
	var n := src.size()
	var s0 := posmod(start, total)
	var first := mini(n, total - s0)
	for i in first:
		var v := src[i]
		l[s0 + i] += v * gain_l
		r[s0 + i] += v * gain_r
	var j := 0
	for i in range(first, n):
		var v := src[i]
		l[j] += v * gain_l
		r[j] += v * gain_r
		j += 1
