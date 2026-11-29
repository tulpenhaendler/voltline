class_name ScriptDriver
extends RefCounted
## A scripted player: a list of simple instructions keyed by track position, turned
## into the same inputs a human has (throttle, brake, steer, drift button, Overdrive
## button). Used by the scripted-player test and handy for demos. It is not an AI: it
## knows no racing line, it only holds the lane it is told to and lifts for bends it
## could not steer through.
##
##   var d := ScriptDriver.new(kart, track)
##   d.add({"s0": 150.0, "s1": 300.0, "lane": 5.5})                        # hold x = +5.5
##   d.add({"s0": 336.0, "s1": 398.0, "lane": 4.0, "drift": 1, "stage": 1})  # drift right, let go at SPARK
##   d.overdrive_from = 0.0            # press Overdrive as soon as the meter is full ...
##   d.overdrive_blocked = [Vector2(800.0, 1170.0)]   # ... but not on these stretches
##   race.set_player_driver(d)
##
## Step keys: s0, s1 (the stretch it applies to, in lap metres), lane (target x),
## throttle (0..1, default 1), drift (-1 left / +1 right: hold the drift button),
## stage (let go once this drift stage is reached; without it, at s1).
##
## Forks (DESIGN.md section 12): `track` is the main lap, and s0, s1 are main-lap metres
## (Kart.lap_s) whichever branch the kart is on, so a lane held into a split takes the
## kart onto the branch on that side. A step that carries "fork": i only applies while
## the kart is on the alt lap of track.forks[i], and its s0, s1 and lane are that lap's.
## The road (frames, bends) is read from the lap the kart is on.
##
## A drift step presses the button at s0 with the stick over to that side. The kart
## hops, and its path only turns in about 0.4 s later (Kart, DESIGN.md section 6): put
## s0 that far before the bend.

var kart: Kart
var track: TrackPath
var steps: Array[Dictionary] = []
var default_lane: float = 0.0
var steer_gain: float = 3.0          ## 1/s on the angle to the lane point ahead
var drift_gain: float = 2.2
var corner_share: float = 0.85       ## share of the kart's steering rate a bend may use before it lifts
var overdrive_from: float = -1.0     ## >= 0: press Overdrive when the meter is full and s is past this point of lap 1
var overdrive_blocked: Array[Vector2] = []   ## [s0, s1] stretches (lap metres) where it will not press it

# what it did, for tests
var drift_releases: Array = []       ## [{s, stage}] every time it let go of a drift
var overdrive_presses: int = 0

var _drift_done: Dictionary = {}     # step index -> lap it was finished on
var _od_held: bool = false


func _init(p_kart: Kart, p_track: TrackPath) -> void:
	kart = p_kart
	track = p_track


func add(step: Dictionary) -> ScriptDriver:
	steps.append(step)
	return self


func update(_dt: float) -> void:
	var k := kart
	if k == null or track == null:
		return
	var t := k.tuning
	var s := k.s
	var v := maxf(k.speed, 0.0)
	# with forks: the road is the lap the kart is on, the script is in main-lap metres
	var road := track
	var lap_s := s
	var forked := not track.forks.is_empty()
	if forked:
		road = k.track
		lap_s = k.lap_s

	# the instruction for this stretch
	var lane := default_lane
	var throttle := 1.0
	var want_drift := 0
	var step_index := -1
	for i in steps.size():
		var st: Dictionary = steps[i]
		var at := lap_s
		if st.has("fork"):
			# a step of an alt lap: only there, and in that lap's own metres
			if not forked or k.fork == null or k.fork.index != int(st["fork"]):
				continue
			at = s
		if at >= float(st["s0"]) and at < float(st["s1"]):
			lane = float(st.get("lane", default_lane))
			throttle = float(st.get("throttle", 1.0))
			if st.has("drift") and int(_drift_done.get(i, -1)) != k.lap:
				want_drift = int(st["drift"])
				step_index = i
			break

	# where the nose and the course point, relative to the road (+ = to the right)
	var fr := road.frame_at(s)
	var fwd_t := -fr.basis.z
	var right_t := fr.basis.x
	var nose := atan2(k.heading.dot(right_t), k.heading.dot(fwd_t))
	var course := nose
	var flat := k.vel - k.up_dir * k.vel.dot(k.up_dir)
	if flat.length() > 5.0:
		var dir := flat.normalized()
		course = atan2(dir.dot(right_t), dir.dot(fwd_t))
	var look := clampf(v * 0.45, 8.0, 24.0)
	var want := atan2(lane - k.x, look)
	var bend := -road.curv_yaw_at(s + v * 0.2)           # 1/m, + = the road bends right

	var steer := 0.0
	var hold := false
	if k.drift_dir != 0:
		# sliding: the path turns with the nose (less whatever the slide angle is still
		# growing by), and the stick only chooses how fast the nose turns
		var rate := drift_gain * (want - course) + bend * v
		var growing := t.drift_slide_growth(k.slide_angle * k.drift_dir)
		steer = k.drift_dir * t.drift_stick_for(rate * k.drift_dir + growing, k.drift_bonus)
		hold = true
		var done := step_index < 0                        # left the stretch: let go
		if step_index >= 0:
			var target_stage := int(steps[step_index].get("stage", 99))
			done = k.drift_stage >= target_stage
		if done:
			hold = false
			drift_releases.append({"s": lap_s, "stage": k.drift_stage})
			if step_index >= 0:
				_drift_done[step_index] = k.lap
	elif want_drift != 0 and k.grounded and (k.drift_phase == Kart.PHASE_HOP or not k.in_drift):
		# press the button with the wheel turned the way the slide should go, and keep
		# both there through the hop (a hop that did not turn into a drift: let go, so
		# that the next tick presses again)
		steer = float(want_drift)
		hold = true
	else:
		# a slide that is still unwinding brings the path round to the nose by itself
		var unwind := signf(k.slide_angle) * t.drift_slide_unwind if k.slide_angle != 0.0 else 0.0
		var rate := steer_gain * (want - (course if k.slide_angle != 0.0 else nose)) + bend * v - unwind
		steer = clampf(rate / maxf(t.steer_rate_at(v), 0.1), -1.0, 1.0)

	# lift for a bend the steering could not follow at this speed
	var brake := 0.0
	if k.drift_dir == 0 and want_drift == 0:
		var tightest := 0.0
		for d in range(0, 40, 4):
			tightest = maxf(tightest, absf(road.curv_yaw_at(s + d)))
		if tightest > 1.0e-4:
			var v_max := t.steer_rate_high * corner_share / tightest
			if v > v_max + 1.0:
				throttle = 0.0
				brake = clampf((v - v_max - 1.0) / 6.0, 0.0, 1.0)
			elif v > v_max - 1.0:
				throttle = minf(throttle, 0.5)

	# Overdrive: a press is one tick down, then up
	var press := false
	if overdrive_from >= 0.0 and k.overdrive_charge >= 1.0 and not k.overdrive_active and not _od_held \
			and k.grounded and k.progress >= overdrive_from:
		press = true
		for span in overdrive_blocked:
			if lap_s >= span.x and lap_s < span.y:
				press = false
	if press:
		overdrive_presses += 1
	_od_held = press

	k.in_throttle = throttle
	k.in_brake = brake
	k.in_steer = steer
	k.in_drift = hold
	k.in_overdrive = press
