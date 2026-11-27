class_name KartFx
extends Node3D
## Kart effects, all additive glow:
##   - sparks at the rear wheels while drifting, in the stage colour
##     (dim white before stage 1, then SPARK cyan, SURGE yellow, PLASMA magenta)
##   - light trails on the road behind the rear wheels (drift: stage colour,
##     boost: boost colour, Overdrive: violet)
##   - exhaust flames: a small idle flicker under throttle, a long jet on boost
##   - electric arcs crawling over the kart during Overdrive
##   - bursts: stage up, rail hit, landing
## Child of the Kart; Kart.update_visuals() calls animate() every frame.

const SHADER_PATH := "res://kart/shaders/glow.gdshader"
const STAGE_COLORS: Array[Color] = [Color("#aab4c8"), Color("#3df2ff"), Color("#ffe94a"), Color("#ff4df0")]
const PAD_COLOR := Color("#c8ff2b")
const OVERDRIVE_COLOR := Color("#b98cff")
const IDLE_FLAME := Color("#4aa8ff")
const TRAIL_POINTS := 40
# Overdrive lights the whole kart (hull, pack, arcs, flames, trails). Everything that
# can pile on top of that (drift sparks, the stage-up burst) is turned down while it
# runs, so a drift in Overdrive still shows a kart and not a white blob.
const BURST_ENERGY := 4.5
const OD_BURST_ENERGY := 3.0
const OD_BURST_SHARE := 0.6          ## share of the burst's particles
const OD_SPARK_DIM := 0.5
const OD_FLAME_DIM := 0.32           ## flame cores; the flame wires get about 0.58
const ARC_ENERGY := 1.8
const TRAIL_ENERGY := 1.2
const OD_TRAIL_ENERGY := 0.8

var _kart: Kart
var _sparks: Array[CPUParticles3D] = []
var _spark_mat: ShaderMaterial
var _burst: CPUParticles3D
var _burst_mat: ShaderMaterial
var _flames: Array[MeshInstance3D] = []
var _flame_cores: Array[MeshInstance3D] = []
var _flame_mat: ShaderMaterial
var _core_mat: ShaderMaterial
var _trail_node: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _trail_mat: ShaderMaterial
var _trail_l: PackedVector3Array = PackedVector3Array()   # pairs: outer edge, inner edge
var _trail_r: PackedVector3Array = PackedVector3Array()
var _trail_age: PackedFloat32Array = PackedFloat32Array()
var _trail_color: Color = Color.WHITE
var _trail_life: float = 0.4
var _arc_node: MeshInstance3D
var _arc_mesh: ImmediateMesh
var _arc_mat: ShaderMaterial
var _arc_timer: float = 0.0
var _flame_len: float = 0.0
var _flame_color: Color = IDLE_FLAME
var _clock: float = 0.0
var _rng := RandomNumberGenerator.new()
var _last_boost_color: Color = STAGE_COLORS[1]


func build(kart: Kart) -> void:
	_kart = kart
	_rng.seed = 12345 + kart.get_instance_id() % 1000
	var shader := load(SHADER_PATH) as Shader

	# drift sparks: one emitter per rear wheel, in the kart's own space so the spray
	# stays readable at any speed
	_spark_mat = _glow(shader, STAGE_COLORS[1], 4.0)
	var streak := BoxMesh.new()
	streak.size = Vector3(0.035, 0.26, 0.035)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	for sx: float in [-1.0, 1.0]:
		var p := CPUParticles3D.new()
		p.name = "SparksL" if sx < 0.0 else "SparksR"
		p.position = Vector3(sx * KartModel.REAR_WHEEL_POS.x, 0.06, KartModel.REAR_WHEEL_POS.z + 0.25)
		p.emitting = false
		p.amount = 26
		p.lifetime = 0.34
		p.randomness = 0.7
		p.local_coords = true
		p.mesh = streak
		p.material_override = _spark_mat
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.direction = Vector3(sx * 0.45, 0.75, 1.0).normalized()
		p.spread = 26.0
		p.gravity = Vector3(0.0, -16.0, 0.0)
		p.initial_velocity_min = 3.5
		p.initial_velocity_max = 7.5
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.3
		p.color_ramp = fade
		p.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
		add_child(p)
		_sparks.append(p)

	# one-shot burst (stage up, rail hit, landing)
	_burst_mat = _glow(shader, Color.WHITE, BURST_ENERGY)
	_burst = CPUParticles3D.new()
	_burst.name = "Burst"
	_burst.emitting = false
	_burst.one_shot = true
	_burst.explosiveness = 0.95
	_burst.amount = 28
	_burst.lifetime = 0.42
	_burst.local_coords = true
	_burst.mesh = streak
	_burst.material_override = _burst_mat
	_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_burst.direction = Vector3.UP
	_burst.spread = 70.0
	_burst.gravity = Vector3(0.0, -14.0, 0.0)
	_burst.initial_velocity_min = 4.0
	_burst.initial_velocity_max = 9.0
	_burst.color_ramp = fade
	_burst.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	add_child(_burst)

	# exhaust flames ride on the body
	_flame_mat = Wire.material(IDLE_FLAME, 3.5, Color.BLACK, 1.6, true)
	_flame_mat.set_shader_parameter("back_dim", 1.0)
	_core_mat = _glow(shader, IDLE_FLAME, 2.2)
	_core_mat.set_shader_parameter("tint", Color(IDLE_FLAME, 0.55))
	var cone := Wire.merged([[Wire.cone(0.13, 1.0, 6), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, 0.5))]])
	var core := CylinderMesh.new()
	core.top_radius = 0.0
	core.bottom_radius = 0.085
	core.height = 1.0
	core.radial_segments = 6
	core.rings = 1
	var flame_parent: Node3D = kart.model.body_root if kart.model != null and kart.model.body_root != null else self
	for sx: float in [-1.0, 1.0]:
		var f := Wire.instance(cone, _flame_mat)
		f.name = "FlameL" if sx < 0.0 else "FlameR"
		f.position = Vector3(sx * KartModel.EXHAUST_POS.x, KartModel.EXHAUST_POS.y, KartModel.EXHAUST_POS.z)
		f.visible = false
		flame_parent.add_child(f)
		_flames.append(f)
		var c := MeshInstance3D.new()
		c.mesh = core
		c.material_override = _core_mat
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# cylinder axis +Y -> +Z, base at the pipe
		c.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, 0.5))
		f.add_child(c)
		_flame_cores.append(c)

	# light trails: world-space ribbons lying on the road
	_trail_mat = _glow(shader, Color.WHITE, TRAIL_ENERGY)
	_trail_mesh = ImmediateMesh.new()
	_trail_node = MeshInstance3D.new()
	_trail_node.name = "Trails"
	_trail_node.mesh = _trail_mesh
	_trail_node.material_override = _trail_mat
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_node.top_level = true
	add_child(_trail_node)

	# overdrive arcs
	_arc_mat = _glow(shader, OVERDRIVE_COLOR.lerp(Color.WHITE, 0.2), ARC_ENERGY)
	_arc_mesh = ImmediateMesh.new()
	_arc_node = MeshInstance3D.new()
	_arc_node.name = "Arcs"
	_arc_node.mesh = _arc_mesh
	_arc_node.material_override = _arc_mat
	_arc_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_node.visible = false
	add_child(_arc_node)

	kart.drift_stage_changed.connect(_on_stage)
	kart.wall_hit.connect(_on_wall_hit)
	kart.landed.connect(_on_landed)
	kart.boost_started.connect(_on_boost)
	kart.respawned.connect(_on_respawned)


func _glow(shader: Shader, tint: Color, energy: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("energy", energy)
	return mat


func reset(_k: Kart) -> void:
	_trail_l = PackedVector3Array()
	_trail_r = PackedVector3Array()
	_trail_age = PackedFloat32Array()
	if _trail_mesh != null:
		_trail_mesh.clear_surfaces()
	if _arc_mesh != null:
		_arc_mesh.clear_surfaces()
	for p in _sparks:
		p.emitting = false
	_flame_len = 0.0


# ---------------------------------------------------------------------------
# events
# ---------------------------------------------------------------------------

func _on_stage(stage: int) -> void:
	_pop(STAGE_COLORS[clampi(stage, 0, 3)], Vector3(0.0, 0.35, 1.0), Vector3(0.0, 0.8, 0.6), 30, 9.0)


func _on_wall_hit(strength: float) -> void:
	var side := 1.0 if _kart.x > 0.0 else -1.0
	_pop(Color("#ff8be9"), Vector3(side * 1.0, 0.4, 0.0), Vector3(-side, 0.7, 0.3), clampi(int(8.0 + strength * 2.0), 8, 36), 5.0 + strength * 0.5)


func _on_landed(impact: float) -> void:
	if impact > 3.0:
		_pop(Color("#bfe9ff"), Vector3(0.0, 0.1, 0.4), Vector3.UP, clampi(int(impact * 2.0), 10, 36), 4.0 + impact * 0.3)


func _on_boost(kind: StringName, stage: int) -> void:
	if kind == Kart.KIND_DRIFT:
		_last_boost_color = STAGE_COLORS[clampi(stage, 1, 3)]
	elif kind == Kart.KIND_PAD:
		_last_boost_color = PAD_COLOR
	else:
		_last_boost_color = STAGE_COLORS[1]


func _on_respawned() -> void:
	reset(_kart)


func _pop(color: Color, at: Vector3, dir: Vector3, amount: int, speed: float) -> void:
	var od := _kart != null and _kart.overdrive_active
	_burst_mat.set_shader_parameter("tint", color)
	_burst_mat.set_shader_parameter("energy", OD_BURST_ENERGY if od else BURST_ENERGY)
	_burst.position = at
	_burst.direction = dir.normalized()
	_burst.amount = maxi(int(amount * OD_BURST_SHARE), 6) if od else amount
	_burst.initial_velocity_min = speed * 0.45
	_burst.initial_velocity_max = speed
	_burst.restart()
	_burst.emitting = true


# ---------------------------------------------------------------------------
# per frame
# ---------------------------------------------------------------------------

func animate(kart: Kart, delta: float) -> void:
	if _trail_mesh == null or delta <= 0.0:
		return
	_clock += delta
	var drifting := kart.drift_dir != 0 and kart.grounded
	var stage := clampi(kart.drift_stage, 0, 3)
	var boosting := kart.boost_time > 0.0

	# ---- sparks --------------------------------------------------------------------
	var spark_color := STAGE_COLORS[stage]
	_spark_mat.set_shader_parameter("tint", spark_color)
	_spark_mat.set_shader_parameter("energy", (1.6 if stage == 0 else 4.0 + stage * 0.6) * (OD_SPARK_DIM if kart.overdrive_active else 1.0))
	for i in _sparks.size():
		var p := _sparks[i]
		p.emitting = drifting
		p.initial_velocity_max = 5.5 + stage * 1.6
		p.scale_amount_max = 0.9 + stage * 0.25

	# ---- flames ----------------------------------------------------------------------
	var want_len := 0.0
	var want_color := IDLE_FLAME
	if kart.overdrive_active:
		want_len = 1.4
		want_color = OVERDRIVE_COLOR.lerp(Color.WHITE, 0.15)
	elif boosting:
		want_len = 1.3 + 0.35 * kart.boost_stage
		want_color = _last_boost_color
	elif kart.boost_factor > 1.02:
		want_len = 0.7
		want_color = _last_boost_color
	elif kart.in_throttle > 0.1 and not kart.control_locked and not kart.respawning:
		want_len = 0.22 + 0.16 * clampf(kart.speed / maxf(kart.top_speed, 1.0), 0.0, 1.0)
	_flame_len = lerpf(_flame_len, want_len, 1.0 - exp(-(16.0 if want_len > _flame_len else 6.0) * delta))
	_flame_color = _flame_color.lerp(want_color, 1.0 - exp(-14.0 * delta))
	_flame_mat.set_shader_parameter("line_color", _flame_color)
	# seen from the chase camera the flames point straight at the lens: kept dim enough
	# that two overlapping jets and the bloom do not white out the kart
	_core_mat.set_shader_parameter("tint", Color(_flame_color.r, _flame_color.g, _flame_color.b, 0.4))
	# ... least of all in Overdrive, when arcs, trails and often drift sparks pile on top
	var od_dim := OD_FLAME_DIM if kart.overdrive_active else 1.0
	_core_mat.set_shader_parameter("energy", lerpf(0.8, 1.25, clampf(_flame_len / 1.2, 0.0, 1.0)) * od_dim)
	_flame_mat.set_shader_parameter("energy", lerpf(1.6, 2.6, clampf(_flame_len / 1.2, 0.0, 1.0)) * lerpf(od_dim, 1.0, 0.38))
	for i in _flames.size():
		var f := _flames[i]
		var flick := 0.82 + 0.18 * sin(_clock * 61.0 + i * 2.1) + _rng.randf_range(-0.08, 0.08)
		var length := _flame_len * flick
		f.visible = length > 0.05
		var wide := 1.0 + minf(_flame_len, 2.6) * 0.28
		f.scale = Vector3(wide, wide, maxf(length, 0.01))

	# ---- trails ---------------------------------------------------------------------------
	var emit := false
	if kart.grounded and not kart.respawning:
		if kart.overdrive_active:
			emit = true
			_trail_color = OVERDRIVE_COLOR
			_trail_life = 0.24
		elif drifting and stage >= 1:
			emit = true
			_trail_color = STAGE_COLORS[stage]
			_trail_life = 0.22
		elif boosting:
			emit = true
			_trail_color = _last_boost_color
			_trail_life = 0.16
	_update_trails(kart, delta, emit)

	# ---- overdrive arcs ----------------------------------------------------------------------
	if kart.overdrive_active:
		_arc_node.visible = true
		_arc_timer -= delta
		if _arc_timer <= 0.0:
			_arc_timer = 0.045
			_rebuild_arcs()
	elif _arc_node.visible:
		_arc_node.visible = false
		_arc_mesh.clear_surfaces()


func _update_trails(kart: Kart, delta: float, emit: bool) -> void:
	var n := _trail_age.size()
	for i in n:
		_trail_age[i] += delta
	# drop expired points from the front
	var drop := 0
	while drop < n and _trail_age[drop] > _trail_life:
		drop += 1
	if drop > 0:
		_trail_l = _trail_l.slice(drop * 2)
		_trail_r = _trail_r.slice(drop * 2)
		_trail_age = _trail_age.slice(drop)
	if emit:
		var xf := kart.visual_transform()
		var right := xf.basis.x
		var up := xf.basis.y
		var back := xf.basis.z
		var half := 0.11
		var mid := xf.origin + back * KartModel.REAR_WHEEL_POS.z + up * 0.05
		var cl := mid - right * KartModel.REAR_WHEEL_POS.x
		var cr := mid + right * KartModel.REAR_WHEEL_POS.x
		_trail_l.append(cl - right * half)
		_trail_l.append(cl + right * half)
		_trail_r.append(cr - right * half)
		_trail_r.append(cr + right * half)
		_trail_age.append(0.0)
		if _trail_age.size() > TRAIL_POINTS:
			_trail_l = _trail_l.slice(2)
			_trail_r = _trail_r.slice(2)
			_trail_age = _trail_age.slice(1)
	_trail_mesh.clear_surfaces()
	var count := _trail_age.size()
	if count < 2:
		return
	_trail_mat.set_shader_parameter("tint", _trail_color)
	_trail_mat.set_shader_parameter("energy", OD_TRAIL_ENERGY if kart.overdrive_active else TRAIL_ENERGY)
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for arr: PackedVector3Array in [_trail_l, _trail_r]:
		for i in count - 1:
			var a0 := 1.0 - _trail_age[i] / _trail_life
			var a1 := 1.0 - _trail_age[i + 1] / _trail_life
			var c0 := Color(1, 1, 1, clampf(a0 * a0, 0.0, 1.0))
			var c1 := Color(1, 1, 1, clampf(a1 * a1, 0.0, 1.0))
			var p0 := arr[i * 2]
			var p1 := arr[i * 2 + 1]
			var q0 := arr[i * 2 + 2]
			var q1 := arr[i * 2 + 3]
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(p0)
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(p1)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(q1)
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(p0)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(q1)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(q0)
	_trail_mesh.surface_end()


# Jagged bolts between points on the kart, redrawn many times a second.
func _rebuild_arcs() -> void:
	var anchors: Array[Vector3] = [
		KartModel.ANTENNA_TIP,
		Vector3(-0.42, 0.92, 1.22), Vector3(0.42, 0.92, 1.22),
		Vector3(-KartModel.REAR_WHEEL_POS.x, 0.84, KartModel.REAR_WHEEL_POS.z), Vector3(KartModel.REAR_WHEEL_POS.x, 0.84, KartModel.REAR_WHEEL_POS.z),
		Vector3(-KartModel.FRONT_WHEEL_POS.x, 0.68, KartModel.FRONT_WHEEL_POS.z), Vector3(KartModel.FRONT_WHEEL_POS.x, 0.68, KartModel.FRONT_WHEEL_POS.z),
		Vector3(0.0, 0.30, -1.60), Vector3(-0.98, 0.30, -1.60), Vector3(0.98, 0.30, -1.60),
	]
	_arc_mesh.clear_surfaces()
	_arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for _b in 5:
		var a := anchors[_rng.randi() % anchors.size()]
		var b := anchors[_rng.randi() % anchors.size()]
		if a.distance_squared_to(b) < 0.05:
			b = a + Vector3(_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.2, 0.9), _rng.randf_range(-0.8, 0.8))
		var prev := a
		var segs := 5
		for sgi in range(1, segs + 1):
			var u := float(sgi) / segs
			var p := a.lerp(b, u)
			if sgi < segs:
				p += Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf_range(-0.05, 0.3), _rng.randf_range(-0.2, 0.2))
			_bolt(prev, p, 0.022)
			prev = p
	_arc_mesh.surface_end()


# one bolt segment as two crossed quads, so it shows from any side
func _bolt(a: Vector3, b: Vector3, w: float) -> void:
	var d := b - a
	if d.length_squared() < 1.0e-8:
		b = a + Vector3(0.0, 0.01, 0.0)
		d = b - a
	var n1 := d.cross(Vector3.UP)
	if n1.length_squared() < 1.0e-8:
		n1 = d.cross(Vector3.RIGHT)
	n1 = n1.normalized() * w
	var n2 := d.cross(n1).normalized() * w
	for n: Vector3 in [n1, n2]:
		_arc_mesh.surface_set_color(Color.WHITE)
		_arc_mesh.surface_add_vertex(a - n)
		_arc_mesh.surface_add_vertex(a + n)
		_arc_mesh.surface_add_vertex(b + n)
		_arc_mesh.surface_add_vertex(a - n)
		_arc_mesh.surface_add_vertex(b + n)
		_arc_mesh.surface_add_vertex(b - n)
