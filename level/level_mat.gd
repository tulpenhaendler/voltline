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
	# a MultiMesh cannot be read back under --headless (the transforms come back as
	# identity): the node remembers where its instances are, for checks such as
	# TaipeiKit.corridor_report()
	node.set_meta(&"xforms", xforms)
	return node


# ---------------------------------------------------------------------------
# toon kit (DESIGN.md section 14): cel-shaded materials on the wire kit's vertex format
# ---------------------------------------------------------------------------

const TOON_SHADER := "res://level/shaders/toon.gdshader"
const TOON_WINDOWS_SHADER := "res://level/shaders/toon_windows.gdshader"
const TOON_WATER_SHADER := "res://level/shaders/toon_water.gdshader"

## The level's moon: world-space direction from a surface towards the light. Tops are
## lit, walls facing +x / +z take the base tone, walls facing -x / -z the shade tone.
const TOON_LIGHT := Vector3(0.35, 0.80, 0.50)
## Brightest channel a cel fill can show (display sRGB; the shaders' fill_max): above
## it the environment's glow picks the face up. A brighter colour is drawn scaled down
## to it, hue kept, so author fills at or under it (lit tones need room too: a colour
## whose brightest channel is over about 0.62 gets a paler lit tone, not a brighter one).
## For a light surface that should be brighter, use emission level 1 or 2 instead.
const TOON_MAX := 0.80
## Darkest "brightest channel" a fill colour should have: below it the shade tone is
## nothing but the night tint and the face no longer reads next to the neon road.
const TOON_MIN := 0.10
## Ink of the cel outlines.
const INK := Color("#0a0d1c")
## Where far fills fade to (toon materials with a haze range): the night's horizon.
const TOON_HAZE := Color("#130f30")


## Night-city palette of Neo Taipei (`const Pal := LevelMat.Taipei`, then Pal.VERMILION).
## Colours are display colours: a fill shows as its hex on screen (three tones are
## derived from it), a glow colour is what an emissive face shows. Every fill is under
## TOON_MAX and sits next to the road's cyan and the rails' magenta. fills() and glows()
## list them by name.
class Taipei:
	# road and street
	const ASPHALT := Color("#1b2233")
	const ASPHALT_LIGHT := Color("#2a3349")
	const KERB_RED := Color("#b5303a")
	const KERB_WHITE := Color("#b9bec7")
	const CONCRETE := Color("#4a5368")
	const STEEL := Color("#5b6c84")
	# temple and garden
	const VERMILION := Color("#c7321f")
	const DEEP_RED := Color("#8c1c22")
	const GOLD := Color("#c4922b")
	const JADE_ROOF := Color("#1b7a72")
	const CREAM_WALL := Color("#c6b795")
	const STONE := Color("#6c7186")
	const WOOD := Color("#6e4428")
	const WOOD_DARK := Color("#3c2a26")
	const GRASS := Color("#16402f")
	const FOLIAGE_DARK := Color("#1d5a3c")
	const FOLIAGE := Color("#2f8f5a")
	const FOLIAGE_LIGHT := Color("#57b06a")
	const BAMBOO := Color("#7aa646")
	const BLOSSOM := Color("#c7799b")
	const WATER_DEEP := Color("#0f2848")
	const WATER_LIGHT := Color("#2a6c96")
	# market
	const PAPER := Color("#c5bca4")
	const AWNING_RED := Color("#b82a3a")
	const AWNING_BLUE := Color("#2f6fb8")
	const TRUCK_YELLOW := Color("#c59a23")
	const TRUCK_MINT := Color("#6fbf9a")
	const RUBBER := Color("#20222e")
	# city
	const NAVY := Color("#1a2440")
	const NAVY_LIGHT := Color("#26345a")
	const SLATE := Color("#3a4460")
	const TOWER_GLASS := Color("#1d3d62")
	# glows (use with ToonBuf.set_glow)
	const LANTERN_RED := Color("#ff4a2a")
	const LANTERN_ORANGE := Color("#ff8a2b")
	const PAPER_GLOW := Color("#ffe0a6")
	const GOLD_GLOW := Color("#ffc23d")
	const WINDOW_WARM := Color("#ffc878")
	const WINDOW_COOL := Color("#9fd8ff")
	const NEON_MAGENTA := Color("#ff2bd6")
	const NEON_CYAN := Color("#18e0ff")
	const NEON_LIME := Color("#c8ff2b")
	const NEON_ORANGE := Color("#ff8c2b")
	const ROAD_PAINT := Color("#f2f6ff")

	## The fill colours: [[name, Color], ...] in the order above.
	static func fills() -> Array:
		return [["ASPHALT", ASPHALT], ["ASPHALT_LIGHT", ASPHALT_LIGHT], ["KERB_RED", KERB_RED], ["KERB_WHITE", KERB_WHITE],
				["CONCRETE", CONCRETE], ["STEEL", STEEL], ["VERMILION", VERMILION], ["DEEP_RED", DEEP_RED], ["GOLD", GOLD],
				["JADE_ROOF", JADE_ROOF], ["CREAM_WALL", CREAM_WALL], ["STONE", STONE], ["WOOD", WOOD], ["WOOD_DARK", WOOD_DARK],
				["GRASS", GRASS], ["FOLIAGE_DARK", FOLIAGE_DARK], ["FOLIAGE", FOLIAGE], ["FOLIAGE_LIGHT", FOLIAGE_LIGHT], ["BAMBOO", BAMBOO],
				["BLOSSOM", BLOSSOM], ["WATER_DEEP", WATER_DEEP], ["WATER_LIGHT", WATER_LIGHT], ["PAPER", PAPER],
				["AWNING_RED", AWNING_RED], ["AWNING_BLUE", AWNING_BLUE], ["TRUCK_YELLOW", TRUCK_YELLOW], ["TRUCK_MINT", TRUCK_MINT],
				["RUBBER", RUBBER], ["NAVY", NAVY], ["NAVY_LIGHT", NAVY_LIGHT], ["SLATE", SLATE], ["TOWER_GLASS", TOWER_GLASS]]

	## The glow colours: [[name, Color], ...].
	static func glows() -> Array:
		return [["LANTERN_RED", LANTERN_RED], ["LANTERN_ORANGE", LANTERN_ORANGE], ["PAPER_GLOW", PAPER_GLOW], ["GOLD_GLOW", GOLD_GLOW],
				["WINDOW_WARM", WINDOW_WARM], ["WINDOW_COOL", WINDOW_COOL], ["NEON_MAGENTA", NEON_MAGENTA], ["NEON_CYAN", NEON_CYAN],
				["NEON_LIME", NEON_LIME], ["NEON_ORANGE", NEON_ORANGE], ["ROAD_PAINT", ROAD_PAINT]]


## Cel material for ToonBuf / Wire-kit meshes: every triangle in its own packed colour
## (three flat tones by TOON_LIGHT), emissive triangles glowing, the flagged edges inked.
##   ink, ink_energy   outline colour; INK at energy 1 for the cel look, a bright colour
##                     at 2-3 for a neon outline
##   line_px           outline width on a 720-line picture (scales up with the picture)
##   fill              colour of triangles that carry none (Wire-kit meshes, use_fill())
##   glow              HDR value of emission level 7; levels 1-6 take a share of it
## More on the result with set_shader_parameter(): haze_start / haze_end / haze_color
## (see toon_haze()), flicker_amount / flicker_speed, band_hi / band_lo, lit_gain,
## shade_gain, shade_tint, fill_max, light_dir, detail_fade_start / _end, far_dim.
static func toon(ink: Color = INK, ink_energy: float = 1.0, line_px: float = 1.5, fill: Color = Color.WHITE,
		glow: float = 2.6) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(TOON_SHADER) as Shader
	_toon_common(mat, ink, ink_energy, line_px, fill, glow)
	return mat


static func _toon_common(mat: ShaderMaterial, ink: Color, ink_energy: float, line_px: float, fill: Color, glow: float) -> void:
	mat.set_shader_parameter("line_color", ink)
	mat.set_shader_parameter("energy", ink_energy)
	mat.set_shader_parameter("line_px", line_px)
	mat.set_shader_parameter("fill_color", fill)
	mat.set_shader_parameter("glow", glow)
	mat.set_shader_parameter("light_dir", TOON_LIGHT)


## Makes the fills of a toon material fade to `color` between `start` and `end` metres
## from the camera (ink fades with them, glows fade less), so the city reads in depth.
## Returns the material.
static func toon_haze(mat: ShaderMaterial, start: float, end: float, color: Color = TOON_HAZE) -> ShaderMaterial:
	mat.set_shader_parameter("haze_color", color)
	mat.set_shader_parameter("haze_start", start)
	mat.set_shader_parameter("haze_end", end)
	return mat


## Cel material for building bodies: toon(), plus lit and dark windows drawn on every
## upright face from its world position, with no geometry (see toon_windows.gdshader).
## A plain ToonBuf box with this material is a tower block at night.
##   wall                colour of triangles that carry none (a packed colour is the
##                       wall colour of its triangle; an emissive triangle has no windows)
##   lit_a, lit_b        warm and cool window light (display colours)
##   lit_share           share of the windows that are lit
##   floor_height        metres from floor to floor (world y = 0 is a floor line)
##   window_pitch        metres from window to window along a wall
##   window_size         width and height of a window in metres
##   lit_level           emission level of a lit window (1-2: no halo)
## More with set_shader_parameter(): sill (window bottom above the floor line, 0.9),
## margin (Vector2: keep-out from a face's vertical edges and from its top and bottom),
## warm_share (0.7), dark_color (unlit glass), and everything toon() has.
static func toon_windows(wall: Color, lit_a: Color = Taipei.WINDOW_WARM, lit_b: Color = Taipei.WINDOW_COOL,
		lit_share: float = 0.42, floor_height: float = 3.4, window_pitch: float = 2.6,
		window_size: Vector2 = Vector2(1.5, 1.7), lit_level: int = 2, ink: Color = INK, ink_energy: float = 1.0,
		line_px: float = 1.5, glow: float = 2.6) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(TOON_WINDOWS_SHADER) as Shader
	_toon_common(mat, ink, ink_energy, line_px, wall, glow)
	mat.set_shader_parameter("lit_a", lit_a)
	mat.set_shader_parameter("lit_b", lit_b)
	mat.set_shader_parameter("lit_share", lit_share)
	mat.set_shader_parameter("floor_height", floor_height)
	mat.set_shader_parameter("window_pitch", window_pitch)
	mat.set_shader_parameter("window_size", window_size)
	mat.set_shader_parameter("lit_level", float(lit_level))
	return mat


## Cel material for a flat water surface (pond, river): `deep` with drifting bands and
## opening rings in `light`, and glints in `glint` at emission level glint_level (0 =
## no glow). pattern_scale is the size of the bands in metres, drift their speed in
## metres per second along world x and z. The pattern comes from world position and
## time: any flat mesh will do and the surface does not move. Edge codes are inked;
## packed colours are ignored.
## More with set_shader_parameter(): band_share, ring_share, glint_share, haze_*.
static func toon_water(deep: Color = Taipei.WATER_DEEP, light: Color = Taipei.WATER_LIGHT,
		glint: Color = Color("#b8e6ff"), glint_level: int = 2, pattern_scale: float = 3.0,
		drift: Vector2 = Vector2(0.35, 0.1), ink: Color = INK, ink_energy: float = 1.0, line_px: float = 1.5,
		glow: float = 2.6) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(TOON_WATER_SHADER) as Shader
	_toon_common(mat, ink, ink_energy, line_px, deep, glow)
	mat.set_shader_parameter("deep_color", deep)
	mat.set_shader_parameter("light_color", light)
	mat.set_shader_parameter("glint_color", glint)
	mat.set_shader_parameter("glint_level", float(glint_level))
	mat.set_shader_parameter("pattern_scale", pattern_scale)
	mat.set_shader_parameter("drift", drift)
	return mat


## MultiMeshInstance3D of a toon mesh. tints (optional, one per instance, cycled) go to
## INSTANCE_CUSTOM.rgb: the faces of the mesh that were left pure white (Color.WHITE as
## the ToonBuf colour, banded or emissive) take the instance's tint, so one cart mesh
## comes with awnings of several colours. phases (optional) go to INSTANCE_CUSTOM.a,
## the phase in cycles of the material's flicker (flicker_amount). A tint of pure black
## means "no tint".
static func toon_multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D],
		tints: PackedColorArray = PackedColorArray(), phases: PackedFloat32Array = PackedFloat32Array()) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not (tints.is_empty() and phases.is_empty())
	# Instance colours go with the custom data, all white, as in multimesh() and for the
	# same reason: the toon shaders read their barycentrics from COLOR, and the OpenGL
	# (Compatibility) renderer multiplies COLOR by an unset instance colour when a
	# MultiMesh has custom data without colours.
	mm.use_colors = mm.use_custom_data
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_custom_data:
			var tint := Color(0, 0, 0) if tints.is_empty() else tints[i % tints.size()]
			var phase := 0.0 if phases.is_empty() else phases[i % phases.size()]
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, Color(tint.r, tint.g, tint.b, phase))
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# a MultiMesh cannot be read back under --headless (the transforms come back as
	# identity): the node remembers where its instances are, for checks such as
	# TaipeiKit.corridor_report()
	node.set_meta(&"xforms", xforms)
	return node
