class_name KartModel
extends Node3D
## The kart you see: a low wedge hull with side pods and a front wing, four chunky
## wheels, a robot driver with a visor and an antenna, and a battery pack on the tail
## whose five cells show the Overdrive charge. All wireframe, built in code.
##
## Local space: -Z forward, +Y up, origin on the road under the middle of the kart.
## Kart.update_visuals() calls animate() every frame.

const LINE_PX := 1.9
const WHITE := Color("#f2f6ff")
const CELL_GREEN := Color("#5dff6a")
const OVERDRIVE := Color("#b98cff")
const CELLS := 5
const HULL_ENERGY := 2.3

const REAR_WHEEL_R := 0.42
const FRONT_WHEEL_R := 0.34
const REAR_WHEEL_POS := Vector3(0.94, REAR_WHEEL_R, 0.95)      ## right wheel; mirror x for the left
const FRONT_WHEEL_POS := Vector3(0.88, FRONT_WHEEL_R, -0.98)
const EXHAUST_POS := Vector3(0.34, 0.33, 1.52)                 ## right pipe mouth; mirror x
const ANTENNA_TIP := Vector3(0.11, 1.84, 0.50)

var body_root: Node3D              ## everything that leans, hops and pitches with the body
var color: Color = Color("#7df9ff")

var _hull: MeshInstance3D
var _wheels: Array[Node3D] = []    # FL, FR, RL, RR pivots
var _wheel_spin: Array[Node3D] = []
var _driver: Node3D
var _head: Node3D
var _antenna: Node3D
var _steering: Node3D
var _cells: Array[MeshInstance3D] = []
var _cell_mats: Array[ShaderMaterial] = []
var _mat_hull: ShaderMaterial
var _mat_wheel: ShaderMaterial
var _mat_driver: ShaderMaterial
var _mat_accent: ShaderMaterial
var _mat_pack: ShaderMaterial

var _spin: float = 0.0
var _steer: float = 0.0
var _roll: float = 0.0
var _pitch: float = 0.0
var _bounce: float = 0.0
var _bounce_vel: float = 0.0
var _prev_speed: float = 0.0
var _accel: float = 0.0
var _was_hopping: bool = false
var _was_grounded: bool = true
var _was_boosting: bool = false
var _wheelie: float = 0.0
var _clock: float = 0.0
var _ant_x: float = 0.0
var _ant_z: float = 0.0
var _ant_vx: float = 0.0
var _ant_vz: float = 0.0
var _cell_flash: float = 0.0
var _last_charge: float = 0.0


func build(p_color: Color) -> void:
	color = p_color
	body_root = Node3D.new()
	body_root.name = "Body"
	add_child(body_root)
	var fill := Color(0.02, 0.004, 0.05)
	_mat_hull = Wire.material(color, HULL_ENERGY, fill, LINE_PX)
	_mat_wheel = Wire.material(color, 1.5, fill, LINE_PX)
	_mat_driver = Wire.material(WHITE, 2.0, fill, LINE_PX)
	_mat_accent = Wire.material(color, 4.2, fill, LINE_PX)
	_mat_pack = Wire.material(WHITE, 1.3, fill, LINE_PX)
	_apply_colors()

	_hull = Wire.instance(_hull_mesh(), _mat_hull)
	_hull.name = "Hull"
	body_root.add_child(_hull)

	# wheels: pivot (steers) -> spinner (rolls)
	var spots: Array = [
		[Vector3(-FRONT_WHEEL_POS.x, FRONT_WHEEL_POS.y, FRONT_WHEEL_POS.z), FRONT_WHEEL_R, 0.30],
		[FRONT_WHEEL_POS, FRONT_WHEEL_R, 0.30],
		[Vector3(-REAR_WHEEL_POS.x, REAR_WHEEL_POS.y, REAR_WHEEL_POS.z), REAR_WHEEL_R, 0.42],
		[REAR_WHEEL_POS, REAR_WHEEL_R, 0.42],
	]
	for spot: Array in spots:
		var pivot := Node3D.new()
		pivot.position = spot[0]
		body_root.add_child(pivot)
		var wheel := Wire.instance(_wheel_mesh(spot[1], spot[2]), _mat_wheel)
		pivot.add_child(wheel)
		_wheels.append(pivot)
		_wheel_spin.append(wheel)

	# driver
	_driver = Node3D.new()
	_driver.name = "Driver"
	_driver.position = Vector3(0.0, 0.50, 0.34)
	body_root.add_child(_driver)
	_driver.add_child(Wire.instance(_torso_mesh(), _mat_driver))
	_head = Node3D.new()
	_head.position = Vector3(0.0, 0.60, -0.02)
	_driver.add_child(_head)
	_head.add_child(Wire.instance(Wire.box(Vector3(0.36, 0.30, 0.34)), _mat_driver))
	var visor := Wire.instance(Wire.merged([
		[Wire.box(Vector3(0.40, 0.11, 0.22)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.03, -0.09))],
		[Wire.cylinder(0.075, 0.46, 6), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0.0, 0.0, 0.03))],
	]), _mat_accent)
	_head.add_child(visor)
	_antenna = Node3D.new()
	_antenna.position = Vector3(0.11, 0.15, 0.12)
	_head.add_child(_antenna)
	_antenna.add_child(Wire.instance(Wire.merged([
		[Wire.box(Vector3(0.022, 0.50, 0.022)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.25, 0.0))],
	]), _mat_driver))
	var tip := Wire.instance(Wire.sphere(0.065, 2, 4), _mat_accent)
	tip.position = Vector3(0.0, 0.54, 0.0)
	_antenna.add_child(tip)
	_steering = Node3D.new()
	_steering.position = Vector3(0.0, 0.62, -0.10)
	_steering.rotation = Vector3(deg_to_rad(-62.0), 0.0, 0.0)
	body_root.add_child(_steering)
	_steering.add_child(Wire.instance(Wire.torus(0.14, 0.022, 8, 3), _mat_driver))

	# battery pack on the tail: casing plus five cells facing backwards
	var pack := Wire.instance(Wire.merged([
		[Wire.box(Vector3(0.84, 0.40, 0.24)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.72, 1.22))],
		[Wire.box(Vector3(0.16, 0.07, 0.10)), Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.955, 1.22))],
		[Wire.box(Vector3(0.16, 0.07, 0.10)), Transform3D(Basis.IDENTITY, Vector3(0.22, 0.955, 1.22))],
	]), _mat_pack)
	pack.name = "BatteryPack"
	body_root.add_child(pack)
	var cell_mesh := Wire.box(Vector3(0.115, 0.29, 0.05))
	for i in CELLS:
		var mat := Wire.material(CELL_GREEN, 0.3, Color(0.0, 0.0, 0.0), LINE_PX)
		var cell := Wire.instance(cell_mesh, mat)
		cell.position = Vector3((i - (CELLS - 1) * 0.5) * 0.15, 0.72, 1.355)
		body_root.add_child(cell)
		_cells.append(cell)
		_cell_mats.append(mat)


func set_color(p_color: Color) -> void:
	color = p_color
	if _mat_hull != null:
		_apply_colors()


func _apply_colors() -> void:
	# faces carry a dark tint of the kart colour, so the body reads as a solid thing
	var tint := Color(0.015 + color.r * 0.10, 0.004 + color.g * 0.10, 0.03 + color.b * 0.10)
	_mat_hull.set_shader_parameter("line_color", color)
	_mat_hull.set_shader_parameter("fill_color", tint)
	_mat_wheel.set_shader_parameter("line_color", color.lerp(WHITE, 0.45))
	_mat_accent.set_shader_parameter("line_color", color.lerp(WHITE, 0.25))
	_mat_accent.set_shader_parameter("fill_color", Color(color.r * 0.25, color.g * 0.25, color.b * 0.25))


func reset(_kart: Kart) -> void:
	_steer = 0.0
	_roll = 0.0
	_pitch = 0.0
	_bounce = 0.0
	_bounce_vel = 0.0
	_prev_speed = 0.0
	_accel = 0.0
	_was_hopping = false
	_was_grounded = true
	_wheelie = 0.0
	visible = true
	if body_root != null:
		body_root.transform = Transform3D.IDENTITY


# ---------------------------------------------------------------------------
# animation
# ---------------------------------------------------------------------------

func animate(kart: Kart, delta: float) -> void:
	if body_root == null or delta <= 0.0:
		return
	_clock += delta
	var speed := kart.speed
	var top := maxf(kart.top_speed, 1.0)

	# wheels
	_spin = fposmod(_spin - speed * delta / REAR_WHEEL_R, TAU)
	_steer = lerpf(_steer, kart.in_steer if not (kart.control_locked or kart.respawning) else 0.0, 1.0 - exp(-14.0 * delta))
	for i in 4:
		_wheel_spin[i].rotation.x = _spin * (REAR_WHEEL_R / FRONT_WHEEL_R if i < 2 else 1.0)
	# how far into a slide the kart is: -1 .. 1, the sign is the side. It follows the
	# slide angle, so everything it drives comes on with the hop and goes with the unwind
	var slide := clampf(kart.slide_angle / maxf(kart.tuning.drift_slide_target, 0.01), -1.0, 1.0)
	var steer_angle := -_steer * 0.42
	if slide != 0.0:
		# opposite lock while sliding: the front wheels point where the kart is going
		steer_angle = lerpf(steer_angle, slide * 0.36, 0.7 * absf(slide))
	_wheels[0].rotation.y = steer_angle
	_wheels[1].rotation.y = steer_angle
	_steering.rotation.z = _steer * 0.9

	# body attitude
	_accel = lerpf(_accel, (speed - _prev_speed) / delta, 1.0 - exp(-8.0 * delta))
	_prev_speed = speed
	var boosting := kart.boost_time > 0.0 or kart.overdrive_active
	if boosting and not _was_boosting:
		_wheelie = 1.0
	_was_boosting = boosting
	_wheelie = maxf(_wheelie - delta * 2.4, 0.0)
	# the body leans into a slide; it does not yaw by itself: the model points where the
	# kart's nose points, and the slide angle is the kart's own
	var roll_target := clampf(-kart.yaw_rate * clampf(absf(speed) / top, 0.0, 1.3) * 0.07, -0.16, 0.16)
	roll_target = lerpf(roll_target, -signf(slide) * 0.13, absf(slide))
	var pitch_target := clampf(_accel * 0.0035, -0.07, 0.06) + _wheelie * _wheelie * 0.15
	if not kart.grounded:
		pitch_target = clampf(kart.vel.dot(kart.up_dir) * 0.012, -0.28, 0.20)
		roll_target = 0.0
	_roll = lerpf(_roll, roll_target, 1.0 - exp(-9.0 * delta))
	_pitch = lerpf(_pitch, pitch_target, 1.0 - exp(-10.0 * delta))

	# the hop: the kart's own (it lasts tuning.hop_time, and the drift starts as it lands);
	# a little squat on that landing, a bigger one after a real jump
	var hop := 0.0
	var hopping := kart.hop_left > 0.0
	if hopping:
		var u := clampf(1.0 - kart.hop_left / maxf(kart.tuning.hop_time, 0.01), 0.0, 1.0)
		hop = 0.22 * 4.0 * u * (1.0 - u)
	elif _was_hopping:
		_bounce_vel = -1.0
	_was_hopping = hopping
	if kart.grounded and not _was_grounded:
		_bounce_vel = -2.2
	_was_grounded = kart.grounded
	_bounce_vel += (-_bounce * 260.0 - _bounce_vel * 16.0) * delta
	_bounce += _bounce_vel * delta
	_bounce = clampf(_bounce, -0.12, 0.2)

	var idle := sin(_clock * 31.0) * 0.004 * clampf(1.0 - absf(speed) / 6.0, 0.0, 1.0)
	body_root.position = Vector3(0.0, hop + _bounce + idle, 0.0)
	body_root.rotation = Vector3(_pitch, 0.0, _roll)

	# driver: leans and looks into the turn; the antenna whips
	_driver.rotation.z = -_roll * 0.8 - _steer * 0.10
	_head.rotation.y = -_steer * 0.35
	var lateral := kart.yaw_rate * speed * 0.004
	_ant_vx += ((clampf(_accel * 0.012, -0.5, 0.5) + absf(speed) / top * 0.22 - _ant_x) * 120.0 - _ant_vx * 9.0) * delta
	_ant_vz += ((clampf(lateral, -0.5, 0.5) - _ant_z) * 120.0 - _ant_vz * 9.0) * delta
	_ant_x = clampf(_ant_x + _ant_vx * delta, -0.8, 0.8)
	_ant_z = clampf(_ant_z + _ant_vz * delta, -0.8, 0.8)
	_antenna.rotation = Vector3(_ant_x, 0.0, _ant_z)

	_animate_pack(kart, delta)

	# respawn: blink in
	if kart.respawning:
		visible = fposmod(_clock * 9.0, 1.0) < 0.6
	else:
		visible = true

	# overdrive: the whole kart runs hot
	var hot := HULL_ENERGY
	if kart.overdrive_active:
		# hot, but below the level at which the hull's own lines bloom into each other
		hot = 2.1 + 0.2 * sin(_clock * 38.0)
	elif kart.boost_time > 0.0:
		hot = 2.9
	_mat_hull.set_shader_parameter("energy", hot)


func _animate_pack(kart: Kart, delta: float) -> void:
	var charge := kart.overdrive_charge
	if charge > _last_charge + 0.01 and not kart.overdrive_active:
		_cell_flash = 1.0
	_last_charge = charge
	_cell_flash = maxf(_cell_flash - delta * 3.0, 0.0)
	var full := charge >= 1.0 and not kart.overdrive_active
	for i in CELLS:
		var level := clampf(charge * CELLS - i, 0.0, 1.0)
		var col := CELL_GREEN
		var energy := lerpf(0.25, 3.4, level)
		if kart.overdrive_active:
			col = OVERDRIVE.lerp(Color.WHITE, 0.5 + 0.5 * sin(_clock * 40.0 + i * 1.3))
			energy = lerpf(0.25, 2.4, level)
		elif full:
			# ready: a violet wave runs across the cells
			col = OVERDRIVE.lerp(Color.WHITE, 0.5 + 0.5 * sin(_clock * 9.0 - i * 0.9))
			energy = 4.2
		energy += _cell_flash * 3.0 * level
		_cell_mats[i].set_shader_parameter("line_color", col)
		_cell_mats[i].set_shader_parameter("energy", energy)
		_cell_mats[i].set_shader_parameter("fill_color", Color(col.r, col.g, col.b) * (0.5 * level * (1.0 + _cell_flash)))


# ---------------------------------------------------------------------------
# meshes
# ---------------------------------------------------------------------------

# Hull, side pods, front wing, axles, seat back and exhaust pipes as one mesh.
func _hull_mesh() -> ArrayMesh:
	# [z, half-width at the bottom, half-width at the top, y bottom, y top]
	var hull := _loft([
		[-1.58, 0.20, 0.16, 0.17, 0.25],
		[-0.72, 0.40, 0.33, 0.14, 0.40],
		[-0.04, 0.50, 0.44, 0.14, 0.52],
		[0.62, 0.54, 0.48, 0.15, 0.50],
		[1.36, 0.48, 0.42, 0.22, 0.50],
	])
	var parts: Array = [[hull, Transform3D.IDENTITY]]
	for sx: float in [-1.0, 1.0]:
		# side pod
		parts.append([_loft([
			[-0.52, 0.10, 0.08, 0.15, 0.30],
			[-0.10, 0.15, 0.13, 0.15, 0.38],
			[0.46, 0.15, 0.13, 0.15, 0.36],
		]), Transform3D(Basis.IDENTITY, Vector3(sx * 0.66, 0.0, 0.0))])
		# front wing end plate
		parts.append([Wire.box(Vector3(0.04, 0.20, 0.42)), Transform3D(Basis.IDENTITY, Vector3(sx * 0.98, 0.21, -1.60))])
		# exhaust pipe
		parts.append([Wire.frustum(0.075, 0.10, 0.22, 6), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(sx * EXHAUST_POS.x, EXHAUST_POS.y, 1.42))])
	parts.append([Wire.box(Vector3(1.96, 0.035, 0.34)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.13, -1.62))])     # front wing
	parts.append([Wire.box(Vector3(1.58, 0.05, 0.07)), Transform3D(Basis.IDENTITY, Vector3(0.0, FRONT_WHEEL_R, FRONT_WHEEL_POS.z))])   # front axle
	parts.append([Wire.box(Vector3(1.62, 0.07, 0.09)), Transform3D(Basis.IDENTITY, Vector3(0.0, REAR_WHEEL_R, REAR_WHEEL_POS.z))])     # rear axle
	parts.append([Wire.box(Vector3(0.50, 0.46, 0.07)), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-10.0)), Vector3(0.0, 0.74, 0.62))]) # seat back
	return Wire.merged(parts)


func _wheel_mesh(radius: float, width: float) -> ArrayMesh:
	var lay := Basis(Vector3.FORWARD, PI * 0.5)       # cylinder axis Y -> X
	return Wire.merged([
		[Wire.cylinder(radius, width, 10), Transform3D(lay, Vector3.ZERO)],
		[Wire.cylinder(radius * 0.52, width + 0.05, 5), Transform3D(lay, Vector3.ZERO)],
	])


func _torso_mesh() -> ArrayMesh:
	var parts: Array = [
		[_loft([[-0.13, 0.17, 0.22, 0.0, 0.42], [0.13, 0.17, 0.22, 0.0, 0.42]]), Transform3D.IDENTITY],
		[Wire.box(Vector3(0.14, 0.08, 0.14)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.45, -0.02))],     # neck
	]
	for sx: float in [-1.0, 1.0]:
		# arm: shoulder to the steering wheel
		var a := Vector3(sx * 0.25, 0.36, -0.04)
		var b := Vector3(sx * 0.14, 0.14, -0.42)
		var mid := (a + b) * 0.5
		var arm_basis := Basis.looking_at(b - a, Vector3.UP)
		parts.append([Wire.box(Vector3(0.075, 0.075, a.distance_to(b))), Transform3D(arm_basis, mid)])
	return Wire.merged(parts)


# Box-section body through a list of [z, half_width_bottom, half_width_top, y_bottom, y_top].
static func _loft(sections: Array) -> ArrayMesh:
	var polys: Array = []
	var rings: Array = []
	for sec: Array in sections:
		var z: float = sec[0]
		var wb: float = sec[1]
		var wt: float = sec[2]
		var yb: float = sec[3]
		var yt: float = sec[4]
		rings.append([Vector3(-wb, yb, z), Vector3(wb, yb, z), Vector3(wt, yt, z), Vector3(-wt, yt, z)])
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		for e in 4:
			var f := (e + 1) % 4
			polys.append(PackedVector3Array([a[e], a[f], b[f], b[e]]))
	var first: Array = rings[0]
	var last: Array = rings[rings.size() - 1]
	polys.append(PackedVector3Array([first[0], first[1], first[2], first[3]]))
	polys.append(PackedVector3Array([last[0], last[1], last[2], last[3]]))
	return Wire.from_polys(polys)
