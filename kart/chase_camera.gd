class_name ChaseCamera
extends Camera3D
## Chase camera that lives in the kart's own frame: "up" is always the kart's up, so
## loops, corkscrews and upside-down road stay level on screen while the world rolls.
##
## The view direction follows where the kart is going (mostly; not where its nose
## points), so a drift shows the kart angled across the screen. Position and rotation
## are eased; FOV and distance open up with boost; the horizon leans a little into
## drifts. Nothing here switches on a drift state: the view follows the direction of
## travel, and lean and shift follow the kart's slide angle, both of which move without
## a jump through the hop, the drift and its release.
##
## Add it to the tree and call follow(kart). It updates itself every frame after the
## karts (process priority 100); a test can switch auto_update off and call update(dt).

var kart: Kart
var auto_update: bool = true

# --- framing --------------------------------------------------------------------
var distance: float = 5.8            ## metres behind the kart
var height: float = 2.45              ## metres above the road
var look_ahead: float = 9.0          ## metres ahead of the kart the camera aims at
var look_height: float = 1.1
var base_fov: float = 72.0
var boost_fov: float = 15.0          ## extra degrees at full boost
var boost_pullback: float = 1.6      ## extra metres behind at full boost
var min_clearance: float = 1.0       ## the camera never gets closer to the road than this
# --- easing (1/s) -----------------------------------------------------------------
var up_rate: float = 14.0            ## how tightly the camera's up follows the kart's
var dir_rate: float = 5.5            ## how tightly it swings round behind the kart
var velocity_weight: float = 0.75    ## 0 = look along the nose, 1 = along the direction of travel
var drift_lean: float = 0.07         ## radians of roll into a drift (at the full slide angle)
var drift_shift: float = 0.9         ## metres the camera slides to the outside of a drift (at the full slide angle)

var _up: Vector3 = Vector3.UP
var _dir: Vector3 = Vector3.FORWARD
var _boost: float = 0.0
var _lean: float = 0.0
var _shift: float = 0.0
var _elev: float = 0.0
var _ready_done: bool = false


func _init(target: Kart = null) -> void:
	near = 0.15
	far = 6000.0
	fov = base_fov
	process_priority = 100
	if target != null:
		follow(target)


func _ready() -> void:
	_ready_done = true
	if kart != null:
		snap()


## Starts following a kart and jumps straight to its chase position.
func follow(target: Kart) -> void:
	if kart != null and kart.respawned.is_connected(_on_respawned):
		kart.respawned.disconnect(_on_respawned)
	kart = target
	if kart != null:
		kart.respawned.connect(_on_respawned)
		snap()


func _on_respawned() -> void:
	snap()


## Jumps to the settled chase position (no easing): after a teleport or a respawn.
func snap() -> void:
	if kart == null or kart.track == null:
		return
	var xf := _kart_pose()
	_up = xf.basis.y
	_dir = -xf.basis.z
	_boost = 0.0
	_lean = 0.0
	_shift = 0.0
	_elev = 0.0
	fov = base_fov
	_place(xf)


func _process(delta: float) -> void:
	if auto_update:
		update(delta)


func update(dt: float) -> void:
	if kart == null or kart.track == null or dt <= 0.0:
		return
	var xf := _kart_pose()
	var up := xf.basis.y
	var nose := -xf.basis.z

	# where the kart is going, in its own road plane
	var want_dir := nose
	var flat := kart.vel - up * kart.vel.dot(up)
	var sp := flat.length()
	if sp > 3.0 and kart.speed > 0.0:
		var w := clampf((sp - 3.0) / 10.0, 0.0, 1.0) * velocity_weight
		want_dir = nose.lerp(flat / sp, w)
	want_dir -= up * want_dir.dot(up)
	if want_dir.length_squared() < 1.0e-6:
		want_dir = nose
	want_dir = want_dir.normalized()

	_up = _up.lerp(up, 1.0 - exp(-up_rate * dt))
	if _up.length_squared() < 1.0e-6:
		_up = up
	_up = _up.normalized()
	_dir = _dir.lerp(want_dir, 1.0 - exp(-dir_rate * dt))
	_dir -= _up * _dir.dot(_up)
	if _dir.length_squared() < 1.0e-6:
		_dir = want_dir - _up * want_dir.dot(_up)
	_dir = _dir.normalized()

	var boost_target := clampf((kart.boost_factor - 1.0) / 0.55, 0.0, 1.3)
	_boost = lerpf(_boost, boost_target, 1.0 - exp(-(5.0 if boost_target > _boost else 2.0) * dt))
	# -1 .. 1: how far the kart is into a slide, and to which side
	var drift := clampf(kart.slide_angle / maxf(kart.tuning.drift_slide_target, 0.01), -1.0, 1.0) if kart.grounded else 0.0
	_lean = lerpf(_lean, -drift * drift_lean, 1.0 - exp(-5.0 * dt))
	_shift = lerpf(_shift, -drift * drift_shift, 1.0 - exp(-3.5 * dt))
	fov = lerpf(fov, base_fov + boost_fov * minf(_boost, 1.2), 1.0 - exp(-8.0 * dt))

	# how much the road ahead rises or falls away, so crests and loops stay in view
	var track := kart.track
	var elev := 0.0
	if kart.h > -1.0:
		var ahead := track.to_world(kart.s + look_ahead * 1.6, kart.x, 0.0)
		elev = clampf((ahead - xf.origin).dot(up), -6.0, 6.0)
	_elev = lerpf(_elev, elev, 1.0 - exp(-6.0 * dt))
	_place(xf)


func _kart_pose() -> Transform3D:
	return kart.visual_transform()


func _place(xf: Transform3D) -> void:
	var p := xf.origin
	var right := _dir.cross(_up)
	var back := distance + boost_pullback * _boost
	var eye := p + _up * (height + maxf(-_elev, 0.0) * 0.35) - _dir * back + right * _shift
	# aim a little with the road: more over a crest (the road drops out of view) than
	# inside a loop (the road already fills the screen)
	var target := p + _dir * look_ahead + _up * (look_height + _elev * (0.2 if _elev > 0.0 else 0.45))

	# keep the lens out of the road (inside of a loop, a rising ramp behind the kart)
	var track := kart.track
	if kart.h > -1.0:
		var pr := track.project(eye, kart.s - back)
		if track.has_surface(pr.x) and absf(pr.y) < track.half_width_at(pr.x) + 2.0 and pr.z < min_clearance:
			eye += track.up_at(pr.x) * (min_clearance - pr.z)

	var look := target - eye
	if look.length_squared() < 1.0e-6 or absf(look.normalized().dot(_up)) > 0.995:
		return
	var b := Basis.looking_at(look, _up)
	if _lean != 0.0:
		b = b.rotated(b.z, _lean)
	var out := Transform3D(b, eye)
	if is_inside_tree():
		global_transform = out
	else:
		transform = out
