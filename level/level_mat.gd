class_name LevelMat
extends RefCounted
## Materials of the level: the Wire kit's own, plus the level's shaders (pulsing wire,
## boost pad chevrons, electric arcs).

const PULSE_SHADER := "res://level/shaders/wire_pulse.gdshader"
const PULSE_SEE_THROUGH_SHADER := "res://level/shaders/wire_pulse_see_through.gdshader"
const PAD_SHADER := "res://level/shaders/boost_pad.gdshader"
const ARC_SHADER := "res://level/shaders/arc.gdshader"

# palette (DESIGN.md section 3) plus the scenery colours
const ROAD := Color("#18e0ff")
const RAIL := Color("#ff2bd6")
const PAD := Color("#c8ff2b")
const WHITE := Color("#f2f6ff")
const CELL := Color("#5dff6a")
const POWER := Color("#ffb428")
const WARN := Color("#ff5a1f")
const DECK := Color("#5a4dff")
const VIOLET := Color("#b98cff")
const STEEL := Color("#4f8dff")
const COPPER := Color("#ff8a3c")
const BOARD := Color("#22d98a")
const FILL := Color(0.02, 0.004, 0.05)


## Hidden-line wire material whose faces are filled with a dim version of the line
## colour: reads as glowing paint (road markings, signs).
static func paint(color: Color, energy: float = 2.4, fill_amount: float = 0.3, line_px: float = 1.6) -> ShaderMaterial:
	return Wire.material(color, energy, Color(color.r * fill_amount, color.g * fill_amount, color.b * fill_amount), line_px)


## Wire material with a brightness pulse (see shaders/wire_pulse.gdshaderinc).
## speed = pulses per second, depth 0..1 = how dark it gets between pulses.
static func pulse(color: Color, energy: float = 3.0, speed: float = 1.0, depth: float = 0.6,
		see_through: bool = false, fill: Color = FILL, line_px: float = 1.6, sharp: float = 2.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(PULSE_SEE_THROUGH_SHADER if see_through else PULSE_SHADER) as Shader
	mat.set_shader_parameter("line_color", color)
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("fill_color", fill)
	mat.set_shader_parameter("line_px", line_px)
	mat.set_shader_parameter("pulse_speed", speed)
	mat.set_shader_parameter("pulse_depth", depth)
	mat.set_shader_parameter("pulse_sharp", sharp)
	return mat


static func pad(color: Color = PAD, energy: float = 2.6) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(PAD_SHADER) as Shader
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("energy", energy)
	return mat


static func arc(color: Color, energy: float = 4.0, amplitude: float = 1.2, rate: float = 12.0, seed_value: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(ARC_SHADER) as Shader
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("amplitude", amplitude)
	mat.set_shader_parameter("rate", rate)
	mat.set_shader_parameter("seed", seed_value)
	return mat


## Lightning between two points: two crossed ribbons that the arc shader throws about.
## The node sits at `from` and looks at `to`; amplitude is the sideways throw in metres.
static func arc_node(from: Vector3, to: Vector3, mat: ShaderMaterial, width: float = 0.35, joints: int = 18) -> MeshInstance3D:
	var length := from.distance_to(to)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	for ribbon in 2:
		var side := Vector3(width, 0, 0) if ribbon == 0 else Vector3(0, width, 0)
		for i in joints:
			var u0 := float(i) / joints
			var u1 := float(i + 1) / joints
			var p0 := Vector3(0, 0, -length * u0)
			var p1 := Vector3(0, 0, -length * u1)
			var quad: Array = [[p0 - side, u0, -1.0, i], [p0 + side, u0, 1.0, i], [p1 + side, u1, 1.0, i + 1],
					[p0 - side, u0, -1.0, i], [p1 + side, u1, 1.0, i + 1], [p1 - side, u1, -1.0, i + 1]]
			for q: Array in quad:
				verts.append(q[0])
				uvs.append(Vector2(q[1], q[2]))
				uv2s.append(Vector2(q[3], 0.0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var amp: float = float(mat.get_shader_parameter("amplitude")) * 1.6 + width
	mesh.custom_aabb = AABB(Vector3(-amp, -amp, -length), Vector3(amp * 2.0, amp * 2.0, length))
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := (to - from).normalized()
	var up_hint := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	node.transform = Transform3D(Basis.looking_at(dir, up_hint), from)
	return node


## MultiMeshInstance3D from a list of transforms. phases (optional, one per instance)
## go to INSTANCE_CUSTOM.x, which the pulse shader uses as the phase of its pulse.
static func multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D],
		phases: PackedFloat32Array = PackedFloat32Array()) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not phases.is_empty()
	# Instance colours go with the custom data, all white. The wire shaders read their
	# barycentrics from COLOR, and the OpenGL (Compatibility) renderer multiplies COLOR
	# by an unset instance colour when a MultiMesh has custom data without colours:
	# every face then came out as a filled slab.
	mm.use_colors = mm.use_custom_data
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_custom_data:
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, Color(phases[i % phases.size()], 0.0, 0.0, 0.0))
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
