class_name PlayerDriver
extends RefCounted
## Human driver: reads the input actions and writes the kart's in_* fields. The drift
## button is a toggle here (drift_toggle): the kart itself still reads in_drift as "held".
## Call update(dt) once per physics tick, before Kart.tick() (or set kart.driver to
## this object and the kart does it itself). The kart's tick never reads Input.

const PAD_SLOTS := 8                 ## controller slots looked at for a left stick

var kart: Kart
var enabled: bool = true
var steer_rise: float = 6.5          ## 1/s: how fast a key (or the D-pad) winds on lock
var steer_return: float = 10.0       ## 1/s: how fast it centres or reverses
var stick_rate: float = 40.0         ## 1/s: how fast the steering follows a stick (25 ms end to end: only takes the edge off noise)
var drift_toggle: bool = true        ## true: one press hops into the drift, the next press lets it go (nothing to hold). false: hold to drift, let go to boost
var drift_wait: float = 0.35         ## s a press may wait on the road for the kart to hop (it can be out of shape off a rail) before it is dropped

var _steer: float = 0.0
var _on_stick: bool = false          # the steering last came from a stick, not from keys or the D-pad
var _drift_on: bool = false          # toggle: the drift button counts as held for the kart
var _drift_seen: bool = false        # ...and the kart has hopped or drifted since that press
var _drift_idle: float = 0.0         # ...seconds that press has waited on the road with no hop
var _drift_down: bool = false        # the button as it was at the last update
var _tap_frame: int = -1             # engine frame of the last press counted


func _init(p_kart: Kart) -> void:
	kart = p_kart
	GameInput.ensure_actions()


func update(dt: float) -> void:
	var k := kart
	if k == null:
		return
	if not enabled:
		k.in_throttle = 0.0
		k.in_brake = 0.0
		k.in_steer = 0.0
		k.in_drift = false
		k.in_overdrive = false
		_steer = 0.0
		_drift_on = false
		_drift_down = Input.is_action_pressed(&"drift")
		return
	# Keys and the D-pad are all-or-nothing, so the wheel is wound on over a moment. A
	# stick is already a position: the steering follows it at once (the stick decides
	# while it is off centre, and afterwards until a key or the D-pad steers).
	var raw := Input.get_axis(&"steer_left", &"steer_right")
	if _stick_moved():
		_on_stick = true
	elif raw != 0.0:
		_on_stick = false
	if _on_stick:
		_steer = move_toward(_steer, raw, stick_rate * dt)
	else:
		var toward_centre := absf(raw) < absf(_steer) or signf(raw) != signf(_steer)
		_steer = move_toward(_steer, raw, (steer_return if toward_centre else steer_rise) * dt)
	k.in_steer = _steer
	k.in_throttle = Input.get_action_strength(&"accelerate")
	k.in_brake = Input.get_action_strength(&"brake")
	k.in_drift = _drift_input(dt)
	k.in_overdrive = Input.is_action_pressed(&"overdrive")
	if Input.is_action_just_pressed(&"respawn") and not k.control_locked and not k.respawning:
		k.respawn()


# What the kart gets as "drift button held". With drift_toggle the player does not hold
# anything: a press hops into the drift and the kart is told the button stays down; the
# next press lets it go, which is what pays the boost. When the kart ends the drift
# itself (a rail, a knock, too slow, a hop with no side picked) the hold ends with it,
# so the next press is a new hop and never a late "release".
func _drift_input(dt: float) -> bool:
	var k := kart
	var down := Input.is_action_pressed(&"drift")
	var pressed := down and not _drift_down
	_drift_down = down
	var frame := Engine.get_physics_frames() if Engine.is_in_physics_frame() else Engine.get_process_frames()
	# a tap that begins and ends inside one tick never shows as "down": Input still
	# reports it for the frame it happened in. Counted once.
	if not pressed and not down and frame != _tap_frame and Input.is_action_just_pressed(&"drift"):
		pressed = true
	if pressed:
		_tap_frame = frame
	if not drift_toggle:
		_drift_on = false
		return down
	var live := not (k.control_locked or k.respawning)
	if _drift_on:
		var active := k.drift_phase == Kart.PHASE_HOP or k.drift_phase == Kart.PHASE_DRIFT
		if pressed or not live:
			_drift_on = false                 # the second press (or a respawn): let go
		elif active:
			_drift_seen = true
			_drift_idle = 0.0
		elif _drift_seen:
			_drift_on = false                 # the kart ended it by itself
		elif k.grounded:
			_drift_idle += dt
			if _drift_idle >= drift_wait:
				_drift_on = false             # the kart never took the press
	elif pressed and live:
		_drift_on = true
		_drift_seen = false
		_drift_idle = 0.0
	return _drift_on


# True while a left stick is held outside the steering dead zone.
func _stick_moved() -> bool:
	var dead := InputMap.action_get_deadzone(&"steer_right")
	for device in PAD_SLOTS:
		if absf(Input.get_joy_axis(device, JOY_AXIS_LEFT_X)) > dead:
			return true
	return false
