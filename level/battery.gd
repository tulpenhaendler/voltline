class_name LevelBattery
extends Node3D
## A battery pickup as the player sees it. Two kinds that must never be confused at
## speed:
##   Cell (kind 0, +15 %)        small green can, about 1.3 m tall, spinning upright
##   Power Cell (kind 1, +30 %)  gold, twice the size, inside two tumbling gyro rings
##                               and under a tall beacon line
## set_available(false) hides the battery and leaves a faint see-through ghost (so the
## spot stays readable while it respawns); set_available(true) brings it back with a
## short pop. Purely visual: collecting is decided by the race code from Level.batteries.

const KIND_CELL := 0
const KIND_POWER := 1

var kind: int = KIND_CELL
var available: bool = true

var _body: Node3D
var _ghost: MeshInstance3D
var _rings: Array[MeshInstance3D] = []
var _ghost_mat: ShaderMaterial
var _marker_mat: ShaderMaterial
var _time: float = 0.0
var _phase: float = 0.0
var _pop: float = 0.0              # 1 -> 0 after reappearing
var _burst: float = 0.0            # 1 -> 0 after being taken
var _burst_ring: MeshInstance3D

static var _meshes: Dictionary = {}


## Builds the model. `phase` (0..1) offsets the spin and bob so a row of batteries
## does not move in lockstep. `ground` is how far below this node the road is (the
## battery's h); a marker ring is painted there. Negative = no road underneath.
func setup(battery_kind: int, phase: float = 0.0, ground: float = -1.0) -> void:
	kind = battery_kind
	_phase = phase
	_time = phase * 10.0
	var color := LevelMat.POWER if kind == KIND_POWER else LevelMat.CELL
	if ground >= 0.0:
		_marker_mat = Wire.material(color, 1.5, Color.BLACK, 1.5, true)
		_marker_mat.set_shader_parameter("back_dim", 1.0)
		var marker := Wire.instance(_mesh("marker_power" if kind == KIND_POWER else "marker_cell"), _marker_mat)
		marker.name = "Marker"
		marker.position = Vector3(0.0, -ground + 0.1, 0.0)
		add_child(marker)
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	var shell := Wire.instance(_mesh("power" if kind == KIND_POWER else "cell"),
			LevelMat.paint(color, 2.6 if kind == KIND_POWER else 3.0, 0.12, 1.7))
	shell.name = "Shell"
	_body.add_child(shell)
	if kind == KIND_POWER:
		for i in 2:
			var ring := Wire.instance(_mesh("ring"), Wire.material(color, 2.2, Color.BLACK, 1.5, true))
			ring.name = "Ring%d" % i
			_body.add_child(ring)
			_rings.append(ring)
		var beam := Wire.instance(_mesh("beam"), Wire.material(color, 1.8, Color.BLACK, 1.4, true))
		beam.name = "Beacon"
		_body.add_child(beam)
		var core := Wire.instance(_mesh("bolt"), LevelMat.paint(LevelMat.WHITE, 3.0, 0.5))
		core.name = "Bolt"
		_body.add_child(core)
	_ghost_mat = Wire.material(color, 0.55, Color.BLACK, 1.2, true)
	_ghost_mat.set_shader_parameter("back_dim", 0.6)
	_ghost = Wire.instance(_mesh("power" if kind == KIND_POWER else "cell"), _ghost_mat)
	_ghost.name = "Ghost"
	_ghost.visible = false
	add_child(_ghost)
	_burst_ring = Wire.instance(_mesh("burst"), Wire.material(color, 3.5, Color.BLACK, 2.0, true))
	_burst_ring.name = "Burst"
	_burst_ring.visible = false
	add_child(_burst_ring)
	_apply(0.0)


## false = taken (a faint ghost stays), true = back on the track.
func set_available(on: bool) -> void:
	if on == available:
		return
	available = on
	if _body == null:
		return
	_body.visible = on
	_ghost.visible = not on
	if _marker_mat != null:
		_marker_mat.set_shader_parameter("energy", 1.5 if on else 0.45)
	if on:
		_pop = 1.0
		_burst = 0.0
		_burst_ring.visible = false
	else:
		_burst = 1.0
		_burst_ring.visible = true
	_apply(0.0)


func _process(delta: float) -> void:
	_apply(delta)


func _apply(delta: float) -> void:
	_time += delta
	if _body == null:
		return
	var big := kind == KIND_POWER
	var bob := sin(_time * (2.2 if big else 3.0)) * (0.16 if big else 0.1)
	if available:
		_pop = maxf(0.0, _pop - delta * 3.0)
		var scale_now := 1.0 + 0.5 * _pop * _pop
		_body.position = Vector3(0.0, bob, 0.0)
		_body.basis = Basis(Vector3.UP, _time * (1.4 if big else 2.4)).scaled(Vector3.ONE * scale_now)
		for i in _rings.size():
			var spin := _time * (1.9 if i == 0 else -1.5)
			var tilt := Basis(Vector3(1, 0, 0), 1.05) if i == 0 else Basis(Vector3(0, 0, 1), 1.05)
			_rings[i].basis = Basis(Vector3.UP, spin) * tilt
	else:
		# ghost: barely there, breathing slowly
		_ghost.position = Vector3(0.0, bob * 0.4, 0.0)
		_ghost.basis = Basis(Vector3.UP, _time * 0.5)
		_ghost_mat.set_shader_parameter("energy", 0.42 + 0.16 * sin(_time * 2.0))
		if _burst > 0.0:
			_burst = maxf(0.0, _burst - delta * 3.5)
			var grow := 1.0 + (1.0 - _burst) * (3.4 if big else 2.2)
			_burst_ring.scale = Vector3.ONE * grow
			_burst_ring.visible = _burst > 0.0
			(_burst_ring.material_override as ShaderMaterial).set_shader_parameter("energy", 3.5 * _burst)


static func _mesh(key: String) -> ArrayMesh:
	if _meshes.has(key):
		return _meshes[key]
	var mesh: ArrayMesh
	match key:
		"cell":
			# a can with a collar and a terminal nub: reads as a battery cell
			mesh = Wire.merged([
				[Wire.cylinder(0.42, 0.95, 8), Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0))],
				[Wire.cylinder(0.46, 0.14, 8), Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0))],
				[Wire.cylinder(0.17, 0.2, 6), Transform3D(Basis.IDENTITY, Vector3(0, 0.57, 0))],
			])
		"power":
			# a fat six-sided pack with shoulders, two terminals and a base plate
			mesh = Wire.merged([
				[Wire.cylinder(0.82, 1.25, 6), Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0))],
				[Wire.frustum(0.82, 0.5, 0.32, 6), Transform3D(Basis.IDENTITY, Vector3(0, 0.785, 0))],
				[Wire.frustum(0.5, 0.82, 0.32, 6), Transform3D(Basis.IDENTITY, Vector3(0, -0.785, 0))],
				[Wire.cylinder(0.2, 0.3, 6), Transform3D(Basis.IDENTITY, Vector3(0.0, 1.09, 0))],
				[Wire.cylinder(0.94, 0.12, 6), Transform3D(Basis.IDENTITY, Vector3(0, 0.36, 0))],
				[Wire.cylinder(0.94, 0.12, 6), Transform3D(Basis.IDENTITY, Vector3(0, -0.36, 0))],
			])
		"ring":
			mesh = Wire.torus(1.55, 0.07, 20, 3)
		"beam":
			# thin tall prism: a beacon line that marks a Power Cell from far away
			mesh = Wire.merged([[Wire.frustum(0.1, 0.02, 7.0, 3, false), Transform3D(Basis.IDENTITY, Vector3(0, 5.0, 0))]])
		"bolt":
			var zig := PackedVector2Array([Vector2(0.1, 0.5), Vector2(-0.24, -0.05), Vector2(-0.02, -0.05),
					Vector2(-0.12, -0.5), Vector2(0.24, 0.07), Vector2(0.02, 0.07)])
			mesh = Wire.merged([
				[Wire.prism(zig, 0.06), Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.72))],
				[Wire.prism(zig, 0.06), Transform3D(Basis(Vector3.UP, TAU / 3.0), Vector3(0, 0, 0.72).rotated(Vector3.UP, TAU / 3.0))],
				[Wire.prism(zig, 0.06), Transform3D(Basis(Vector3.UP, 2.0 * TAU / 3.0), Vector3(0, 0, 0.72).rotated(Vector3.UP, 2.0 * TAU / 3.0))],
			])
		"marker_cell":
			# ring painted on the road under a Cell
			mesh = Wire.torus(1.05, 0.03, 16, 3)
		"marker_power":
			# double ring under a Power Cell
			mesh = Wire.merged([[Wire.torus(1.9, 0.04, 20, 3), Transform3D.IDENTITY], [Wire.torus(1.45, 0.03, 20, 3), Transform3D.IDENTITY]])
		_:
			mesh = Wire.torus(0.8, 0.03, 16, 3)
	_meshes[key] = mesh
	return mesh
