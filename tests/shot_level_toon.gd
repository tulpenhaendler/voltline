extends Node3D
## Windowed screenshot run for the toon kit (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir SHOT_PART=<part> $GODOT --path . --audio-driver Dummy \
##       --resolution 1920x1080 res://tests/shot_level_toon.tscn
## Parts (SHOT_PART, default "sheet"):
##   pipeline  what the renderer does to an unshaded ALBEDO: a ramp of raw values with
##             the level's environment, glow on and off, and the halo of bright faces.
##             The numbers toon_encode() in toon.gdshaderinc was built from; run it again
##             on another renderer (Forward+) to check that branch.
##   sheet     toon_swatches.png: flat swatches of five reference colours and the palette
##             (base, lit and shade tone), MultiMesh tints, the emission ladder 0..7 of
##             three colours, a light colour under four values of fill_max, neon strips
##             next to wire lines. Every one of them is read back from the picture and
##             printed: authored against seen, and the halo outside each face.
##             toon_sheet.png: the palette as cubes, round solids, the ladder on cubes,
##             balls and thin tubes, wire boxes at energy 2.5 and 3 for reference.
##   diorama   toon_diorama_<view>_<lines>.png: a strip of real road (TrackMesher) with a
##             temple gate, a pavilion, trees, stone lanterns, carts, a truck, strings of
##             lanterns, signs, towers, a pond and a bridge, built with ToonBuf and the
##             toon materials only. Views road, near (3 m) and far (80 m) at any size;
##             garden, pond, gate, towers, truck and skyline on a picture of 1080 lines.
##             SHOT_VIEW=<names> renders only the views named.
## Quits by itself. The run log should hold nothing but the lines printed here.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _B := WireBuf.BOLD
const _D := WireBuf.DETAIL

var _dir: String
var _cam: Camera3D
var _env: WorldEnvironment
var _stage: Node3D
var _img_size := Vector2(1920, 1080)
var _raw_shader: Shader


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	print("renderer: ", RenderingServer.get_current_rendering_method(), " / ", RenderingServer.get_current_rendering_driver_name(),
			" / ", RenderingServer.get_video_adapter_name())
	_cam = Camera3D.new()
	_cam.near = 0.1
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	var part := OS.get_environment("SHOT_PART")
	match part:
		"pipeline":
			await _run_pipeline()
		"diorama":
			await _run_diorama()
		_:
			await _run_sheet()
	get_tree().quit()


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _reset(black_background: bool) -> void:
	if _stage != null:
		_stage.queue_free()
	_stage = Node3D.new()
	add_child(_stage)
	_env = LevelSky.environment()
	if black_background:
		_env.environment.background_mode = Environment.BG_COLOR
		_env.environment.background_color = Color(0, 0, 0)
	_stage.add_child(_env)


func _ortho(lines_m: float) -> void:
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = lines_m
	_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, 50))


func _look(eye: Vector3, target: Vector3, fov: float = 60.0) -> void:
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)


func _grab(frames: int = 4) -> Image:
	for _i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_img_size = Vector2(img.get_size())
	return img


func _save(img: Image, file_name: String) -> void:
	img.save_png(_dir.path_join(file_name))
	print("saved ", file_name, " ", img.get_size())


# pixel of a world point (any camera)
func _px(p: Vector3) -> Vector2i:
	var view := get_viewport().get_visible_rect().size
	var q := _cam.unproject_position(p)
	return Vector2i(int(q.x / view.x * _img_size.x), int(q.y / view.y * _img_size.y))


func _at(img: Image, p: Vector3, offset: Vector2i = Vector2i.ZERO) -> Color:
	var q := _px(p) + offset
	return img.get_pixel(clampi(q.x, 0, img.get_width() - 1), clampi(q.y, 0, img.get_height() - 1))


func _hex(c: Color) -> String:
	return "#" + c.to_html(false)


func _rgb(c: Color) -> String:
	return "%.3f %.3f %.3f" % [c.r, c.g, c.b]


func _worst(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


# a flat quad of side `size` centred on `at`, its normal along `normal`
func _swatch(buf: ToonBuf, at: Vector3, size: float, normal: Vector3 = Vector3(0, 0, 1)) -> void:
	var n := normal.normalized()
	var u := Vector3.UP.cross(n)
	u = u.normalized() if u.length_squared() > 1.0e-6 else Vector3.RIGHT
	var v := n.cross(u)
	var h := size * 0.5
	buf.quad(at - u * h - v * h, at + u * h - v * h, at + u * h + v * h, at - u * h + v * h)


# ---------------------------------------------------------------------------
# pipeline: raw ALBEDO in, pixel out
# ---------------------------------------------------------------------------

func _raw(v: Vector3) -> ShaderMaterial:
	if _raw_shader == null:
		_raw_shader = Shader.new()
		_raw_shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nuniform vec3 v = vec3(0.0);\nvoid fragment() { ALBEDO = v; }"
	var mat := ShaderMaterial.new()
	mat.shader = _raw_shader
	mat.set_shader_parameter("v", v)
	return mat


func _raw_quad(at: Vector3, size: float, v: Vector3) -> void:
	var buf := WireBuf.new()
	var h := size * 0.5
	buf.quad(at + Vector3(-h, -h, 0), at + Vector3(h, -h, 0), at + Vector3(h, h, 0), at + Vector3(-h, h, 0))
	_stage.add_child(buf.to_node("Raw", _raw(v)))


func _run_pipeline() -> void:
	_ortho(10.8)
	for glow_on: bool in [true, false]:
		_reset(true)
		_env.environment.glow_enabled = glow_on
		for i in 100:
			@warning_ignore("integer_division")
			_raw_quad(Vector3(-9.0 + (i % 25) * 0.75, 4.0 - (i / 25) * 0.75, 0), 0.5, Vector3.ONE * (0.01 * i))
		var img: Image = await _grab()
		var line := "PIPELINE ramp, ALBEDO 0.00 .. 0.99 in steps of 0.01, pixel * 255, glow %s:" % ("on" if glow_on else "off")
		for i in 100:
			@warning_ignore("integer_division")
			line += " %d" % roundi(_at(img, Vector3(-9.0 + (i % 25) * 0.75, 4.0 - (i / 25) * 0.75, 0)).r * 255.0)
		print(line)
	for v: float in [0.7, 0.8, 0.9, 1.0, 1.2, 1.5, 2.0, 2.6, 3.0]:
		for tint: Vector3 in [Vector3(1, 1, 1), Vector3(1, 0.3, 0.1)]:
			_reset(true)
			_raw_quad(Vector3.ZERO, 3.0, tint * v)
			var img: Image = await _grab()
			var c := _at(img, Vector3.ZERO)
			var line := "PIPELINE face of ALBEDO %.2f * %s, 3 m (300 px): centre %s, halo" % [v, str(tint), _rgb(c)]
			for d: int in [2, 4, 8, 16, 32]:
				line += "  +%d px %.3f" % [d, _at(img, Vector3(1.5, 0, 0), Vector2i(d, 0)).r]
			_env.environment.glow_enabled = false
			img = await _grab()
			print(line, "  | glow off: centre ", _rgb(_at(img, Vector3.ZERO)))


# ---------------------------------------------------------------------------
# sheet: swatches (measured) and specimen cubes
# ---------------------------------------------------------------------------

const REFERENCE: Array[String] = ["#1b2233", "#3a4460", "#c8323c", "#2fae6b", "#e9d8b4"]
const LADDER: Array[String] = ["#ff4a2a", "#ffc878", "#18e0ff"]
# normals that put a face in the lit / base / shade band (all turned to a camera on +z)
const N_LIT := Vector3(0.25, 0.75, 0.6)
const N_BASE := Vector3(0, 0, 1)
const N_SHADE := Vector3(-0.8, -0.3, 0.52)


func _run_sheet() -> void:
	await _sheet_swatches()
	await _sheet_cubes()


func _sheet_swatches() -> void:
	_reset(true)
	_ortho(10.8)
	var buf := ToonBuf.new()
	var spots: Array = []          # [name, Color, Vector3 base, lit, shade]
	var names: Array = []
	for hex in REFERENCE:
		names.append([hex, Color(hex)])
	names.append_array(Pal.fills())
	for i in names.size():
		var c: Color = names[i][1]
		@warning_ignore("integer_division")
		var at := Vector3(-8.7 + (i % 12) * 1.55, 4.6 - (i / 12) * 1.35, 0)
		buf.set_color(c)
		_swatch(buf, at, 0.7, N_BASE)
		_swatch(buf, at + Vector3(0.62, 0.2, 0), 0.4, N_LIT)
		_swatch(buf, at + Vector3(0.62, -0.2, 0), 0.4, N_SHADE)
		spots.append([names[i][0], c, at, at + Vector3(0.62, 0.2, 0), at + Vector3(0.62, -0.2, 0)])
	# the ladder: levels 0..7 of three colours, far enough apart for their halos
	var rungs: Array = []          # [hex, level, Vector3]
	for row in LADDER.size():
		for lv in 8:
			var at := Vector3(-8.2 + lv * 2.3, -0.6 - row * 1.6, 0)
			if lv == 0:
				buf.set_color(Color(LADDER[row]))
			else:
				buf.set_glow(Color(LADDER[row]), lv)
			_swatch(buf, at, 0.9, N_BASE)
			rungs.append([LADDER[row], lv, at])
	_stage.add_child(buf.to_node("Swatches", LevelMat.toon()))
	# MultiMesh tints: a white swatch (banded, and emissive level 3) in six instance colours,
	# with and without a flicker phase in the same custom data
	var tints := PackedColorArray([Color("#c8323c"), Color("#2f6fb8"), Color("#2fae6b"), Color("#ff4a2a"), Color("#ffc878"), Color("#18e0ff")])
	var tint_spots: Array = []     # [label, Color, Vector3]
	for kind in 4:
		var one := ToonBuf.new()
		if kind < 2:
			one.set_color(Color.WHITE)
		else:
			one.set_glow(Color.WHITE, 3)
		_swatch(one, Vector3.ZERO, 0.45, N_BASE)
		var xforms: Array[Transform3D] = []
		var phases := PackedFloat32Array()
		for i in tints.size():
			var at := Vector3(-6.4 + kind * 3.9 + i * 0.6, 0.55, 0)
			xforms.append(Transform3D(Basis.IDENTITY, at))
			phases.append(0.13 + 0.11 * i)
			tint_spots.append(["%s%s" % ["fill" if kind < 2 else "glow 3", " + phase" if kind % 2 == 1 else ""], tints[i], at])
		_stage.add_child(LevelMat.toon_multimesh("Tints%d" % kind, one.to_mesh(), LevelMat.toon(), xforms, tints,
				phases if kind % 2 == 1 else PackedFloat32Array()))
	# a light colour under the default fill_max and with the cap raised: what it costs
	var light_spots: Array = []    # [fill_max, Vector3]
	var caps: Array[float] = [LevelMat.TOON_MAX, 0.87, 0.92, 1.0]
	for i in caps.size():
		var one := ToonBuf.new()
		var at := Vector3(-8.2 + i * 2.3, -4.95, 0)
		one.set_color(Color(REFERENCE[4]))
		_swatch(one, at, 0.7, N_BASE)
		var mat := LevelMat.toon()
		mat.set_shader_parameter("fill_max", caps[i])
		_stage.add_child(one.to_node("Light%d" % i, mat))
		light_spots.append([caps[i], at])
	# neon: a 2.4 px strip at emission levels 5..7 next to the game's own wire lines
	var neon_spots: Array = []     # [label, Vector3 of the right edge]
	var strip := ToonBuf.new()
	for i in 3:
		var x := 1.6 + i * 1.3
		strip.set_glow(LevelMat.ROAD, 5 + i)
		strip.quad(Vector3(x - 0.024, -5.3, 0), Vector3(x, -5.3, 0), Vector3(x, -4.6, 0), Vector3(x - 0.024, -4.6, 0))
		neon_spots.append(["toon strip, level %d" % (5 + i), Vector3(x, -4.95, 0)])
	_stage.add_child(strip.to_node("Neon", LevelMat.toon()))
	for i in 2:
		var x := 5.9 + i * 1.6
		var wire := WireBuf.new()
		wire.quad(Vector3(x - 0.7, -5.3, 0), Vector3(x, -5.3, 0), Vector3(x, -4.6, 0), Vector3(x - 0.7, -4.6, 0), _E, _E, _E, _E)
		_stage.add_child(wire.to_node("Wire%d" % i, Wire.material(LevelMat.ROAD, 2.5 + 0.5 * i)))
		neon_spots.append(["wire line, energy %.1f" % (2.5 + 0.5 * i), Vector3(x, -4.95, 0)])
	var img: Image = await _grab()
	_save(img, "toon_swatches.png")
	print("NEON (cyan, 2.4 px wide): the line, halo 3 px / 8 px / 16 px outside (brightest channel)")
	for s: Array in neon_spots:
		var at: Vector3 = s[1]
		var line := "  %-22s %s" % [s[0], _hex(_at(img, at, Vector2i(-1, 0)))]
		for d: int in [3, 8, 16]:
			var h := _at(img, at, Vector2i(d, 0))
			line += "  +%d %.3f" % [d, maxf(h.r, maxf(h.g, h.b))]
		print(line)
	print("LIGHT FILL %s by fill_max: seen, halo 3 px / 8 px outside (brightest channel)" % REFERENCE[4])
	for s: Array in light_spots:
		var at: Vector3 = s[1]
		var h3 := _at(img, at + Vector3(-0.35, 0, 0), Vector2i(-3, 0))
		var h8 := _at(img, at + Vector3(-0.35, 0, 0), Vector2i(-8, 0))
		print("  fill_max %.2f: %s  err %.3f  halo %.3f / %.3f" % [float(s[0]), _hex(_at(img, at)), _worst(_at(img, at), Color(REFERENCE[4])),
				maxf(h3.r, maxf(h3.g, h3.b)), maxf(h8.r, maxf(h8.g, h8.b))])
	print("TINTS (MultiMesh instance colour on a white face) tint -> seen:")
	for s: Array in tint_spots:
		print("  %-14s %s -> %s" % [s[0], _hex(s[1]), _hex(_at(img, s[2]))])
	print("SWATCHES authored -> seen (base tone; lit and shade as drawn):")
	var worst_ref := 0.0
	for s: Array in spots:
		var seen := _at(img, s[2])
		var err := _worst(seen, s[1])
		var halo := _at(img, (s[2] as Vector3) + Vector3(-0.35, 0, 0), Vector2i(-3, 0))
		print("  %-14s %s -> %s  err %.3f   lit %s  shade %s   halo %.3f" % [s[0], _hex(s[1]), _hex(seen), err,
				_hex(_at(img, s[3])), _hex(_at(img, s[4])), maxf(halo.r, maxf(halo.g, halo.b))])
		if (s[0] as String).begins_with("#"):
			worst_ref = maxf(worst_ref, err)
	print("  worst error of the five reference colours: %.3f (the last is above fill_max: see LIGHT FILL)" % worst_ref)
	print("LADDER level: face centre, halo 3 px / 8 px / 16 px outside the face (brightest channel)")
	for r: Array in rungs:
		var at: Vector3 = r[2]
		var line := "  %s level %d: %s" % [r[0], int(r[1]), _hex(_at(img, at))]
		for d: int in [3, 8, 16]:
			var h := _at(img, at + Vector3(0.45, 0, 0), Vector2i(d, 0))
			line += "  +%d %.3f" % [d, maxf(h.r, maxf(h.g, h.b))]
		print(line)


func _sheet_cubes() -> void:
	_reset(false)
	var buf := ToonBuf.new()
	# floor
	buf.set_color(Pal.ASPHALT)
	buf.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.1, 0)), Vector3(40, 0.2, 27), _L)
	# the palette as cubes, three rows
	var fills := Pal.fills()
	for i in fills.size():
		@warning_ignore("integer_division")
		var at := Vector3(-16.5 + (i % 11) * 2.5, 0.65, -11.0 + (i / 11) * 3.1)
		buf.set_color(fills[i][1])
		buf.box(Transform3D(Basis.IDENTITY, at), Vector3(1.3, 1.3, 1.3), _L)
	# round things in a few colours: tones on facets, outlines on the silhouette only
	var round_cols: Array[Color] = [Pal.VERMILION, Pal.FOLIAGE, Pal.STONE, Pal.GOLD, Pal.CREAM_WALL, Pal.JADE_ROOF]
	for i in round_cols.size():
		var x := 12.0 + (i % 3) * 2.5
		@warning_ignore("integer_division")
		var z := -11.0 + (i / 3) * 3.1
		buf.set_color(round_cols[i])
		if i % 3 == 0:
			buf.sphere(Transform3D(Basis.IDENTITY, Vector3(x, 0.8, z)), 0.8, 6, 12)
		elif i % 3 == 1:
			buf.cylinder(Transform3D(Basis.IDENTITY, Vector3(x, 0.9, z)), 0.6, 1.8, 12)
		else:
			buf.cone(Transform3D(Basis.IDENTITY, Vector3(x, 0.9, z)), 0.8, 1.8, 12)
	buf.set_color(Pal.STONE)
	buf.lathe(Transform3D(Basis.IDENTITY, Vector3(12.0, 0.0, -4.8)), PackedVector2Array([Vector2(0.7, 0.0), Vector2(0.8, 0.3), Vector2(0.45, 0.6),
			Vector2(0.4, 1.3), Vector2(0.75, 1.7), Vector2(0.55, 2.0)]), 10)
	buf.set_color(Pal.WOOD)
	buf.tube(PackedVector3Array([Vector3(14.0, 0.2, -4.8), Vector3(14.6, 1.0, -4.8), Vector3(15.6, 1.2, -5.2), Vector3(16.6, 0.4, -4.6)]), 0.2, 8, _L)
	buf.set_color(Pal.AWNING_BLUE)
	buf.prism(Transform3D(Basis(Vector3.UP, 0.5), Vector3(18.0, 0.7, -4.8)), PackedVector2Array([Vector2(-0.8, -0.7), Vector2(0.8, -0.7),
			Vector2(0.8, 0.0), Vector2(0.56, 0.5), Vector2(0.0, 0.72), Vector2(-0.56, 0.5), Vector2(-0.8, 0.0)]), 1.2)
	# the emission ladder: cubes, balls and thin tubes, levels 0..7 of three colours
	for row in LADDER.size():
		for lv in 8:
			var at := Vector3(-16.5 + lv * 3.0, 0.5, 0.6 + row * 3.4)
			if lv == 0:
				buf.set_color(Color(LADDER[row]))
			else:
				buf.set_glow(Color(LADDER[row]), lv)
			buf.box(Transform3D(Basis.IDENTITY, at), Vector3(1.0, 1.0, 1.0), _L)
			buf.sphere(Transform3D(Basis.IDENTITY, at + Vector3(1.1, -0.15, 0.3)), 0.35, 5, 8)
			buf.tube(PackedVector3Array([at + Vector3(-0.6, 0.0, 1.2), at + Vector3(0.4, 0.0, 1.45), at + Vector3(1.5, 0.0, 1.2)]), 0.035, 5)
	_stage.add_child(buf.to_node("Sheet", LevelMat.toon()))
	# wire reference: the game's own lines at energy 2.5 and 3
	var k := 0
	for e: float in [2.5, 3.0]:
		for c: Color in [LevelMat.ROAD, LevelMat.RAIL]:
			var node := Wire.instance(Wire.box(Vector3(1.0, 1.0, 1.0)), Wire.material(c, e))
			node.position = Vector3(9.5 + k * 2.4, 0.5, 4.0)
			_stage.add_child(node)
			k += 1
	_look(Vector3(-9.0, 25.0, 23.0), Vector3(0.0, 0.0, -0.5), 50.0)
	var img: Image = await _grab()
	_save(img, "toon_sheet.png")


# ---------------------------------------------------------------------------
# diorama: a strip of real road dressed with ToonBuf only
# ---------------------------------------------------------------------------

const ROAD_START := 100.0          # the strip runs from z = +100 down to z = -220


func _xf(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


func _run_diorama() -> void:
	_reset(false)
	var b := TrackBuilder.new(Transform3D(Basis.IDENTITY, Vector3(0, 0, ROAD_START)))
	b.straight(320.0)
	var track := b.build(false)
	_stage.add_child(TrackMesher.road(track))
	_stage.add_child(TrackMesher.rails(track))

	var rng := RandomNumberGenerator.new()
	rng.seed = 20
	var scene := ToonBuf.new()
	_ground(scene)
	_gate(scene, _xf(0, 0, -62))
	_pavilion(scene, _xf(24, 0, -40, 45))
	_round_tree(scene, _xf(-13.5, 0, -6), 1.0)
	_round_tree(scene, _xf(-36, 0, -30, 40), 1.25)
	_pine(scene, _xf(-16, 0, -38), 1.0)
	_pine(scene, _xf(-20.5, 0, -44, 30), 1.3)
	_bamboo(scene, _xf(-12.6, 0, -15), rng)
	_bamboo(scene, _xf(16.5, 0, -30), rng)
	_blossom(scene, _xf(-31, 0, -12))
	_stone_lantern(scene, _xf(-12.2, 0, -22))
	_stone_lantern(scene, _xf(-19, 0, -9.5, 30))
	_truck(scene, _xf(13.6, 0, -2.5, 8))
	_sign(scene, _xf(-10.6, 0, 3.0))
	_neon_sign(scene, _xf(11.2, 0, -24, -90))
	_bridge(scene, _xf(-25, -0.05, -24, 20))
	_pond_rim(scene)
	_lantern_strings(scene)
	_stage.add_child(scene.to_node("Scenery", LevelMat.toon_haze(LevelMat.toon(), 150.0, 700.0)))

	# water
	var water := ToonBuf.new()
	water.poly(_pond_outline(0.0), 0.0)
	_stage.add_child(water.to_node("Pond", LevelMat.toon_water()))

	# towers: plain boxes, the windows are the material's
	var towers := ToonBuf.new()
	towers.set_color(Pal.NAVY)
	towers.box(_xf(36, 30, -74), Vector3(20, 60, 20), _L)
	towers.set_color(Pal.SLATE)
	towers.box(_xf(36, 61.5, -74), Vector3(12, 3, 12), _L)
	towers.set_color(Pal.NAVY_LIGHT)
	towers.box(_xf(-44, 21, -78, 20), Vector3(24, 42, 16), _L)
	towers.set_color(Pal.TOWER_GLASS)
	towers.cylinder(_xf(60, 26, -120), 11.0, 52.0, 6, _L, true, true)
	towers.set_color(Pal.SLATE)
	towers.box(_xf(-30, 55, -262), Vector3(34, 110, 34), _L)
	towers.set_color(Pal.NAVY)
	towers.box(_xf(40, 40, -230, 30), Vector3(28, 80, 22), _L)
	towers.box(_xf(-90, 35, -170, 7.5), Vector3(30, 70, 30), _L)
	# a neon crown on the near tower: emissive faces on a windows material stay plain
	towers.set_glow(Pal.NEON_MAGENTA, 6)
	towers.box(_xf(36, 60.4, -74), Vector3(20.3, 0.5, 20.3), 0.0)
	_stage.add_child(towers.to_node("Towers", LevelMat.toon_haze(LevelMat.toon_windows(Pal.NAVY), 150.0, 700.0)))

	# carts: one mesh, awnings tinted per instance
	var cart := _cart_mesh()
	var cart_xf: Array[Transform3D] = [_xf(12.4, 0, -14), _xf(12.6, 0, -20.5, 6), _xf(-12.4, 0, -30, 180), _xf(12.3, 0, 12, -5)]
	_stage.add_child(LevelMat.toon_multimesh("Carts", cart, LevelMat.toon(), cart_xf,
			PackedColorArray([Pal.AWNING_RED, Pal.AWNING_BLUE, Pal.TRUCK_MINT, Pal.TRUCK_YELLOW])))

	# lanterns: one mesh, glowing skins tinted per instance, each with its own flicker
	var lantern := _lantern_mesh()
	var l_xf: Array[Transform3D] = []
	var l_tint := PackedColorArray()
	var l_phase := PackedFloat32Array()
	var glows: Array[Color] = [Pal.LANTERN_RED, Pal.LANTERN_ORANGE, Pal.LANTERN_RED, Pal.PAPER_GLOW]
	for row in 5:
		var z := -8.0 - row * 12.0
		for k in 9:
			var u := (k - 4) / 4.0
			l_xf.append(_xf(u * 9.4, 7.6 - 1.5 * (1.0 - u * u) - 0.55, z))
			l_tint.append(glows[(k + row) % glows.size()])
			l_phase.append(rng.randf())
	var l_mat := LevelMat.toon()
	l_mat.set_shader_parameter("flicker_amount", 0.25)
	_stage.add_child(LevelMat.toon_multimesh("Lanterns", lantern, l_mat, l_xf, l_tint, l_phase))

	var views: Array = [
		["road", Vector3(1.6, 3.2, 14.0), Vector3(0.0, 5.2, -50.0), 72.0],
		["near", Vector3(9.3, 2.1, -11.2), Vector3(12.6, 1.7, -15.0), 68.0],
		["far", Vector3(0.5, 6.0, 82.0), Vector3(0.0, 9.0, -40.0), 62.0],
	]
	var only := OS.get_environment("SHOT_VIEW")
	var first := true
	for view: Array in views + [
			["garden", Vector3(-15.5, 3.6, -8.0), Vector3(-26.0, 0.6, -25.0), 70.0],
			["pond", Vector3(-27.0, 9.0, -11.0), Vector3(-25.0, 0.0, -24.0), 62.0],
			["gate", Vector3(4.0, 2.6, -42.0), Vector3(-3.0, 9.5, -62.0), 72.0],
			["towers", Vector3(4.0, 3.0, -52.0), Vector3(30.0, 30.0, -80.0), 78.0],
			["truck", Vector3(10.0, 2.0, 1.5), Vector3(13.6, 1.2, -2.5), 60.0],
			["skyline", Vector3(0.0, 4.0, -70.0), Vector3(-6.0, 26.0, -200.0), 70.0]]:
		if not only.is_empty() and not only.contains(view[0]):
			continue
		_look(view[1], view[2], view[3])
		var img: Image = await _grab(8 if first else 4)
		first = false
		# the three main views at every size, the detail views only on a 1080-line picture
		if img.get_height() < 1000 and not views.has(view) and only.is_empty():
			continue
		_save(img, "toon_diorama_%s_%d.png" % [view[0], img.get_height()])


# --- ground -------------------------------------------------------------------------

func _pond_outline(y: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in 14:
		var a := TAU * i / 14.0
		var r := 1.0 + 0.12 * sin(a * 3.0 + 0.6) + 0.07 * sin(a * 5.0)
		pts.append(Vector3(-25.0 + cos(a) * 9.5 * r, y, -24.0 + sin(a) * 6.5 * r))
	return pts


func _pond_rim(buf: ToonBuf) -> void:
	buf.set_color(Pal.STONE)
	buf.tube(_pond_outline(0.05), 0.32, 6, _L, true)


func _ground(buf: ToonBuf) -> void:
	# pavement either side of the road: slabs with joints that fade with distance
	for side: float in [-1.0, 1.0]:
		for i in 80:
			var z0 := ROAD_START - i * 4.0
			var x0 := side * 9.4
			var x1 := side * 13.4
			buf.set_color(Pal.CONCRETE if i % 2 == 0 else Pal.ASPHALT_LIGHT)
			buf.quad(Vector3(x0, -0.04, z0), Vector3(x1, -0.04, z0), Vector3(x1, -0.04, z0 - 4.0), Vector3(x0, -0.04, z0 - 4.0),
					_L + _D, _L, _L + _D, _L)
			# kerb: red and white blocks
			buf.set_color(Pal.KERB_RED if i % 2 == 0 else Pal.KERB_WHITE)
			buf.box(_xf(side * 9.0, 0.06, z0 - 2.0), Vector3(0.8, 0.3, 4.0), _L)
		# the land beyond: garden on the left, a dark plaza on the right
		buf.set_color(Pal.GRASS if side < 0.0 else Pal.ASPHALT)
		buf.quad(Vector3(side * 13.4, -0.05, ROAD_START), Vector3(side * 140.0, -0.05, ROAD_START),
				Vector3(side * 140.0, -0.05, -300.0), Vector3(side * 13.4, -0.05, -300.0))
	# road paint on the plaza: a loading bay, glowing dimly (emission level 1, no outline)
	buf.set_glow(Pal.ROAD_PAINT, 1)
	for i in 5:
		buf.box(_xf(14.4 + i * 1.1, -0.03, 6.5, 30), Vector3(0.3, 0.02, 3.4), 0.0)


# --- temple gate ---------------------------------------------------------------------

# a gabled roof with a sagging slope, ridge along local X: prism of its cross-section
func _roof(buf: ToonBuf, xf: Transform3D, half_len: float, half_depth: float, rise: float, tiles: bool) -> void:
	var top := PackedVector2Array()
	var steps := 7
	for i in steps + 1:
		var s := float(i) / steps
		top.append(Vector2(s * half_depth, rise * (1.0 - s) * (1.0 - s) + 0.45 * s * s * s))
	var profile := PackedVector2Array()
	for i in range(steps, -1, -1):
		profile.append(Vector2(-top[i].x, top[i].y))
	for i in range(1, steps + 1):
		profile.append(top[i])
	# underside: follows the eave, then flat under the middle
	for i in range(steps, 2, -1):
		profile.append(Vector2(top[i].x, top[i].y - 0.28))
	for i in range(3, steps + 1):
		profile.append(Vector2(-top[i].x, top[i].y - 0.28))
	# the prism's z (extrusion) along the ridge, its x across the roof
	var across := xf * Transform3D(Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3.ZERO)
	buf.set_color(Pal.JADE_ROOF)
	buf.prism(across, profile, half_len * 2.0, _L)
	if tiles:
		# rows of round tiles from ridge to eave
		var n := int(half_len * 2.0 / 1.1)
		for k in n + 1:
			var x := -half_len + 0.35 + (half_len * 2.0 - 0.7) * k / n
			for side: float in [-1.0, 1.0]:
				var pts := PackedVector3Array()
				for i in steps + 1:
					pts.append(xf * Vector3(x, top[i].y + 0.05, side * top[i].x))
				buf.tube(pts, 0.11, 5, _L)
	# gold trim: the ridge, its two ends and the eaves
	buf.set_color(Pal.GOLD)
	buf.box(xf * _xf(0, rise + 0.12, 0), Vector3(half_len * 2.0 + 0.3, 0.42, 0.5), _L)
	for side: float in [-1.0, 1.0]:
		buf.sphere(xf * _xf(side * (half_len + 0.15), rise + 0.45, 0), 0.42, 4, 8)
		buf.box(xf * _xf(0, top[steps].y - 0.1, side * (half_depth + 0.02)), Vector3(half_len * 2.0 + 0.1, 0.2, 0.16), _L)


# stand-ins for stroke-font text: `count` glyph-like blocks in a row, centred on the origin
func _bars(count: int, width: float, height: float) -> Array:
	var quads: Array = []
	var cell := width / count
	for i in count:
		var x0 := -width * 0.5 + i * cell + cell * 0.12
		var x1 := x0 + cell * 0.76
		var t := height * 0.16
		quads.append(PackedVector2Array([Vector2(x0, -height * 0.5), Vector2(x0 + t, -height * 0.5), Vector2(x0 + t, height * 0.5), Vector2(x0, height * 0.5)]))
		quads.append(PackedVector2Array([Vector2(x0, height * 0.5 - t), Vector2(x1, height * 0.5 - t), Vector2(x1, height * 0.5), Vector2(x0, height * 0.5)]))
		if i % 2 == 0:
			quads.append(PackedVector2Array([Vector2(x0, -t * 0.5), Vector2(x1, -t * 0.5), Vector2(x1, t * 0.5), Vector2(x0, t * 0.5)]))
		if i % 3 != 1:
			quads.append(PackedVector2Array([Vector2(x1 - t, -height * 0.5), Vector2(x1, -height * 0.5), Vector2(x1, height * 0.5), Vector2(x1 - t, height * 0.5)]))
	return quads


func _gate(buf: ToonBuf, at: Transform3D) -> void:
	for sx: float in [-1.0, 1.0]:
		buf.set_color(Pal.STONE)
		buf.frustum(at * _xf(sx * 11.2, 0.55, 0), 1.35, 1.05, 1.1, 8)
		buf.set_color(Pal.VERMILION)
		buf.cylinder(at * _xf(sx * 11.2, 6.0, 0), 0.72, 9.8, 12)
		buf.set_color(Pal.GOLD)
		buf.cylinder(at * _xf(sx * 11.2, 1.35, 0), 0.86, 0.36, 12)
		buf.cylinder(at * _xf(sx * 11.2, 10.7, 0), 0.9, 0.5, 12)
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _xf(0, 11.6, 0), Vector3(26.0, 1.3, 1.5), _L)
	buf.set_color(Pal.VERMILION)
	buf.box(at * _xf(0, 9.5, 0), Vector3(21.6, 0.8, 0.9), _L)
	for k in 7:
		buf.box(at * _xf(-9.0 + k * 3.0, 10.4, 0), Vector3(0.5, 1.1, 0.7), _L)
	# name board: gold frame, dark panel, glowing strokes
	buf.set_color(Pal.GOLD)
	buf.box(at * _xf(0, 10.55, 0.75), Vector3(6.6, 2.0, 0.3), _L)
	buf.set_color(Pal.NAVY)
	buf.box(at * _xf(0, 10.55, 0.9), Vector3(6.0, 1.45, 0.1), _L)
	buf.set_glow(Pal.GOLD_GLOW, 3)
	buf.strokes(_bars(4, 5.0, 0.95), at * _xf(0, 10.55, 0.97))
	_roof(buf, at * _xf(0, 12.25, 0), 14.6, 3.3, 2.3, true)
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _xf(0, 14.9, 0), Vector3(15.0, 1.0, 1.2), _L)
	_roof(buf, at * _xf(0, 15.4, 0), 9.4, 2.5, 1.9, true)


# --- pavilion: lathe roofs with turned-up corners -------------------------------------

func _pagoda_roof(buf: ToonBuf, xf: Transform3D, reach: float, height: float) -> void:
	# outline from under the eave, out to its turned-up tip, back up the hollow slope
	var profile := PackedVector2Array([Vector2(reach * 0.84, 0.0), Vector2(reach, 0.42), Vector2(reach * 0.8, 0.34),
			Vector2(reach * 0.56, 0.5 + height * 0.1), Vector2(reach * 0.36, height * 0.52), Vector2(reach * 0.22, height)])
	buf.set_color(Pal.JADE_ROOF)
	buf.lathe(xf, profile, 4, _L, true)
	# gold hips: a tube down each corner
	buf.set_color(Pal.GOLD)
	for k in 4:
		var a := TAU * k / 4.0
		var pts := PackedVector3Array()
		for i in range(1, profile.size()):
			pts.append(xf * Vector3(cos(a) * profile[i].x, profile[i].y + 0.04, sin(a) * profile[i].x))
		buf.tube(pts, 0.13, 5, _L)


func _pavilion(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.STONE)
	buf.box(at * _xf(0, 0.3, 0), Vector3(7.4, 0.6, 7.4), _L)
	buf.box(at * _xf(0, 0.75, 0), Vector3(6.4, 0.3, 6.4), _L)
	buf.set_color(Pal.CREAM_WALL)
	buf.box(at * _xf(0, 2.5, 0), Vector3(3.8, 3.2, 3.8), _L)
	buf.set_color(Pal.VERMILION)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			buf.cylinder(at * _xf(sx * 2.6, 2.55, sz * 2.6), 0.24, 3.3, 8)
	buf.set_color(Pal.DEEP_RED)
	buf.box(at * _xf(0, 4.3, 0), Vector3(5.9, 0.4, 5.9), _L)
	# a lit doorway
	buf.set_glow(Pal.WINDOW_WARM, 3)
	buf.box(at * _xf(0, 2.0, 1.92), Vector3(1.3, 2.2, 0.06), _L)
	# the lathe has its corners on the axes: the pavilion is placed turned 45 degrees,
	# so here the roofs are turned back to put their corners over the pavilion's
	var corner := at * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3.ZERO)
	_pagoda_roof(buf, corner * _xf(0, 4.5, 0), 6.0, 2.6)
	buf.set_color(Pal.CREAM_WALL)
	buf.box(at * _xf(0, 7.5, 0), Vector3(2.6, 1.7, 2.6), _L)
	_pagoda_roof(buf, corner * _xf(0, 8.3, 0), 3.9, 2.2)
	buf.set_color(Pal.GOLD)
	buf.lathe(at * _xf(0, 10.4, 0), PackedVector2Array([Vector2(0.5, 0.0), Vector2(0.42, 0.25), Vector2(0.16, 0.5),
			Vector2(0.3, 0.8), Vector2(0.12, 1.1), Vector2(0.0, 1.9)]), 8)


# --- trees ---------------------------------------------------------------------------

func _round_tree(buf: ToonBuf, at: Transform3D, size: float) -> void:
	buf.set_color(Pal.WOOD)
	buf.frustum(at * _xf(0, 1.5 * size, 0), 0.36 * size, 0.24 * size, 3.0 * size, 7)
	buf.set_color(Pal.FOLIAGE)
	buf.sphere(at * _xf(0, 4.4 * size, 0), 2.3 * size, 5, 9)
	buf.set_color(Pal.FOLIAGE_LIGHT)
	buf.sphere(at * _xf(1.2 * size, 5.5 * size, 0.9 * size, 25), 1.4 * size, 4, 8)
	buf.set_color(Pal.FOLIAGE_DARK)
	buf.sphere(at * _xf(-1.5 * size, 3.7 * size, -0.6 * size, 50), 1.5 * size, 4, 8)


func _pine(buf: ToonBuf, at: Transform3D, size: float) -> void:
	buf.set_color(Pal.WOOD_DARK)
	buf.cylinder(at * _xf(0, 1.0 * size, 0), 0.26 * size, 2.0 * size, 7)
	buf.set_color(Pal.FOLIAGE_DARK)
	buf.cone(at * _xf(0, 3.1 * size, 0), 2.5 * size, 2.8 * size, 8)
	buf.set_color(Pal.FOLIAGE)
	buf.cone(at * _xf(0, 4.8 * size, 0, 22), 1.95 * size, 2.5 * size, 8)
	buf.set_color(Pal.FOLIAGE_DARK)
	buf.cone(at * _xf(0, 6.4 * size, 0, 44), 1.35 * size, 2.3 * size, 8)


func _bamboo(buf: ToonBuf, at: Transform3D, rng: RandomNumberGenerator) -> void:
	for k in 9:
		var foot := Vector3(rng.randf_range(-0.9, 0.9), 0.0, rng.randf_range(-0.9, 0.9))
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.09))
		var stalk := at * Transform3D(lean, foot)
		var joints := rng.randi_range(4, 6)
		var seg := rng.randf_range(1.15, 1.5)
		buf.set_color(Pal.BAMBOO)
		for j in joints:
			# one cylinder per joint: the rims are the knots
			buf.cylinder(stalk * _xf(0, (j + 0.5) * seg, 0), 0.085 - 0.007 * j, seg, 6)
		buf.set_color(Pal.FOLIAGE_LIGHT if k % 2 == 0 else Pal.FOLIAGE)
		for l in 5:
			var top := stalk * Vector3(0, joints * seg - rng.randf_range(0.0, 1.6), 0)
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.25), rng.randf_range(-1, 1)).normalized()
			var side := dir.cross(Vector3.UP).normalized() * 0.12
			buf.tri(top - side, top + side, top + dir * rng.randf_range(0.9, 1.4))


func _blossom(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.WOOD_DARK)
	buf.tube(PackedVector3Array([at * Vector3(0, 0, 0), at * Vector3(0.15, 1.4, 0.1), at * Vector3(-0.3, 2.6, 0.0), at * Vector3(0.2, 3.6, -0.2)]), 0.24, 6, _L)
	buf.tube(PackedVector3Array([at * Vector3(-0.3, 2.5, 0.0), at * Vector3(-1.5, 3.3, 0.6)]), 0.13, 5, _L)
	buf.tube(PackedVector3Array([at * Vector3(0.1, 3.0, -0.1), at * Vector3(1.4, 3.8, -0.7)]), 0.12, 5, _L)
	buf.set_color(Pal.BLOSSOM)
	buf.sphere(at * Transform3D(Basis.from_scale(Vector3(1.0, 0.7, 1.0)), Vector3(0.2, 4.3, -0.2)), 2.0, 4, 9)
	buf.sphere(at * Transform3D(Basis.from_scale(Vector3(1.0, 0.72, 1.0)), Vector3(-1.9, 3.7, 0.9)), 1.3, 4, 8)
	buf.sphere(at * Transform3D(Basis.from_scale(Vector3(1.0, 0.72, 1.0)), Vector3(1.9, 4.1, -1.0)), 1.2, 4, 8)


# --- small things ---------------------------------------------------------------------

func _stone_lantern(buf: ToonBuf, at: Transform3D) -> void:
	buf.set_color(Pal.STONE)
	buf.frustum(at * _xf(0, 0.2, 0), 0.75, 0.6, 0.4, 6)
	buf.cylinder(at * _xf(0, 1.1, 0), 0.2, 1.4, 8)
	buf.frustum(at * _xf(0, 1.95, 0), 0.3, 0.62, 0.3, 6)
	buf.box(at * _xf(0, 2.5, 0), Vector3(0.78, 0.8, 0.78), _L)
	# the light inside, seen through the four openings
	buf.set_glow(Pal.PAPER_GLOW, 4)
	for k in 4:
		var face := at * _xf(0, 2.5, 0, 90.0 * k)
		buf.box(face * _xf(0, 0, 0.4), Vector3(0.44, 0.5, 0.02), _L)
	buf.set_color(Pal.STONE)
	buf.lathe(at * _xf(0, 2.9, 0, 30), PackedVector2Array([Vector2(0.86, 0.0), Vector2(1.0, 0.16), Vector2(0.56, 0.3),
			Vector2(0.26, 0.62), Vector2(0.12, 0.78)]), 6, _L, true)
	buf.sphere(at * _xf(0, 3.84, 0), 0.17, 4, 6)


func _truck(buf: ToonBuf, at: Transform3D) -> void:
	# a small flat-bed truck, nose towards -z
	buf.set_color(Pal.RUBBER)
	buf.box(at * _xf(0, 0.55, 0.2), Vector3(1.5, 0.22, 3.9), _L)
	for wz: float in [-1.25, 1.35]:
		for wx: float in [-0.78, 0.78]:
			var wheel := at * Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(wx, 0.36, wz))
			buf.set_color(Pal.RUBBER)
			buf.cylinder(wheel, 0.36, 0.24, 10)
			buf.set_color(Pal.STEEL)
			buf.cylinder(wheel, 0.17, 0.27, 8)
	buf.set_color(Pal.TRUCK_YELLOW)
	buf.box(at * _xf(0, 1.3, -1.25), Vector3(1.62, 1.3, 1.3), _L)        # cab
	buf.box(at * _xf(0, 0.86, 0.9), Vector3(1.62, 0.42, 2.5), _L)         # bed
	buf.set_color(Pal.TOWER_GLASS)
	buf.box(at * _xf(0, 1.56, -1.91), Vector3(1.36, 0.56, 0.04), _L)      # windscreen
	for sx: float in [-1.0, 1.0]:
		buf.box(at * _xf(sx * 0.815, 1.56, -1.2), Vector3(0.03, 0.5, 0.84), _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	for sx: float in [-1.0, 1.0]:
		buf.box(at * _xf(sx * 0.55, 0.9, -1.91), Vector3(0.3, 0.2, 0.04), _L)
	buf.set_glow(Pal.LANTERN_RED, 3)
	for sx: float in [-1.0, 1.0]:
		buf.box(at * _xf(sx * 0.62, 0.86, 2.16), Vector3(0.24, 0.16, 0.03), _L)
	# the load: crates and a gas bottle
	buf.set_color(Pal.WOOD)
	buf.box(at * _xf(-0.3, 1.42, 0.5), Vector3(0.8, 0.7, 0.9), _L)
	buf.box(at * _xf(0.25, 1.37, 1.5), Vector3(0.9, 0.6, 0.8), _L)
	buf.set_color(Pal.AWNING_BLUE)
	buf.cylinder(at * _xf(0.45, 1.57, 0.3), 0.2, 1.0, 8)
	buf.set_color(Pal.STEEL)
	buf.sphere(at * _xf(0.45, 2.1, 0.3), 0.2, 4, 8)


func _sign(buf: ToonBuf, at: Transform3D) -> void:
	# street sign facing up the road (+z): pole, board, placeholder text, an arrow
	buf.set_color(Pal.STEEL)
	buf.cylinder(at * _xf(0, 2.4, 0), 0.09, 4.8, 6)
	buf.set_color(Pal.KERB_WHITE)
	buf.box(at * _xf(-1.1, 4.1, 0.1), Vector3(3.4, 1.3, 0.08), _L)
	buf.set_color(Pal.AWNING_BLUE)
	buf.box(at * _xf(-1.1, 4.1, 0.15), Vector3(3.2, 1.1, 0.04), _L)
	buf.set_glow(Pal.ROAD_PAINT, 2)
	buf.strokes(_bars(5, 2.0, 0.34), at * _xf(-0.8, 4.32, 0.18))
	buf.strokes(_bars(7, 2.0, 0.2), at * _xf(-0.8, 3.86, 0.18))
	# arrow: a shaft and two barbs
	buf.strokes([PackedVector2Array([Vector2(-0.3, -0.06), Vector2(0.3, -0.06), Vector2(0.3, 0.06), Vector2(-0.3, 0.06)]),
			PackedVector2Array([Vector2(-0.34, 0.0), Vector2(-0.08, 0.26), Vector2(0.02, 0.18), Vector2(-0.2, -0.04)]),
			PackedVector2Array([Vector2(-0.34, 0.0), Vector2(-0.08, -0.26), Vector2(0.02, -0.18), Vector2(-0.2, 0.04)])],
			at * _xf(-2.25, 4.1, 0.18))


func _neon_sign(buf: ToonBuf, at: Transform3D) -> void:
	# a standing neon board (its face along local +z): dark panel, tube frame, glowing strokes
	buf.set_color(Pal.STEEL)
	buf.cylinder(at * _xf(0, 1.6, -0.12), 0.07, 3.2, 6)
	buf.set_color(Pal.NAVY)
	buf.box(at * _xf(0, 4.0, 0), Vector3(1.5, 3.4, 0.16), _L)
	buf.set_glow(Pal.NEON_MAGENTA, 7)
	var f := at * _xf(0, 4.0, 0.1)
	buf.tube(PackedVector3Array([f * Vector3(-0.62, -1.56, 0), f * Vector3(0.62, -1.56, 0), f * Vector3(0.62, 1.56, 0), f * Vector3(-0.62, 1.56, 0)]),
			0.03, 5, 0.0, true)
	buf.set_glow(Pal.NEON_CYAN, 6)
	for k in 3:
		buf.strokes(_bars(1, 0.8, 0.8), at * _xf(0, 5.0 - k * 1.0, 0.1))


func _bridge(buf: ToonBuf, at: Transform3D) -> void:
	# an arched footbridge along local X: the deck is a prism of its side view
	var half := 7.5
	var steps := 10
	var profile := PackedVector2Array()
	for i in steps + 1:
		var a := -1.0 + 2.0 * i / steps
		profile.append(Vector2(a * half, 2.0 * (1.0 - a * a) + 0.3))
	for i in range(steps, -1, -1):
		var a := -1.0 + 2.0 * i / steps
		profile.append(Vector2(a * half * 0.93, 1.8 * (1.0 - a * a) - 0.15))
	buf.set_color(Pal.WOOD)
	buf.prism(at, profile, 2.4, _L)
	# railings: posts, a rail and gold caps
	for side: float in [-1.0, 1.0]:
		var rail := PackedVector3Array()
		for i in steps + 1:
			var a := -1.0 + 2.0 * i / steps
			var foot := Vector3(a * half, 2.0 * (1.0 - a * a) + 0.3, side * 1.1)
			rail.append(at * (foot + Vector3(0, 0.9, 0)))
			if i % 2 == 0:
				buf.set_color(Pal.VERMILION)
				buf.box(at * Transform3D(Basis.IDENTITY, foot + Vector3(0, 0.5, 0)), Vector3(0.16, 1.0, 0.16), _L)
				buf.set_color(Pal.GOLD)
				buf.sphere(at * Transform3D(Basis.IDENTITY, foot + Vector3(0, 1.1, 0)), 0.13, 4, 6)
		buf.set_color(Pal.VERMILION)
		buf.tube(rail, 0.07, 6, _L)


func _lantern_strings(buf: ToonBuf) -> void:
	# poles either side of the road and the sagging cables the lanterns hang from
	for row in 5:
		var z := -8.0 - row * 12.0
		buf.set_color(Pal.STEEL)
		for sx: float in [-1.0, 1.0]:
			buf.cylinder(_xf(sx * 10.0, 3.9, z), 0.1, 7.8, 6)
		var cable := PackedVector3Array()
		for k in 17:
			var u := (k - 8) / 8.0
			cable.append(Vector3(u * 10.0, 7.6 - 1.5 * (1.0 - u * u), z))
		buf.set_color(Pal.RUBBER)
		buf.tube(cable, 0.025, 4)


func _lantern_mesh() -> ArrayMesh:
	# hangs from its origin. The skin is emissive white: the MultiMesh tints it
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 5)
	buf.lathe(_xf(0, -0.1, 0), PackedVector2Array([Vector2(0.17, -0.44), Vector2(0.37, -0.3), Vector2(0.47, 0.0),
			Vector2(0.37, 0.3), Vector2(0.17, 0.44)]), 8, _L, false, 15.0)
	buf.set_color(Pal.WOOD_DARK)
	buf.cylinder(_xf(0, 0.38, 0), 0.19, 0.1, 8)
	buf.cylinder(_xf(0, -0.58, 0), 0.19, 0.1, 8)
	buf.set_color(Pal.GOLD)
	buf.box(_xf(0, -0.85, 0), Vector3(0.05, 0.45, 0.05), 0.0)
	return buf.to_mesh()


func _cart_mesh() -> ArrayMesh:
	# a night-market cart, serving side towards -x, origin on the ground under its middle
	var buf := ToonBuf.new()
	for wz: float in [-0.75, 0.75]:
		var wheel := Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(0.0, 0.42, wz))
		buf.set_color(Pal.RUBBER)
		buf.cylinder(wheel, 0.42, 1.9, 10)
		buf.set_color(Pal.WOOD)
		buf.cylinder(wheel, 0.2, 1.96, 6)
	buf.set_color(Pal.WOOD)
	buf.box(_xf(0, 0.95, 0), Vector3(1.6, 0.7, 2.7), _L)                 # counter body
	buf.set_color(Pal.WOOD_DARK)
	buf.box(_xf(-0.95, 1.32, 0), Vector3(0.5, 0.07, 2.7), _L)            # serving shelf
	for sz: float in [-1.0, 1.0]:
		for sx: float in [-1.0, 1.0]:
			buf.box(_xf(sx * 0.74, 1.9, sz * 1.29), Vector3(0.09, 1.2, 0.09), _L)
	buf.box(_xf(0, 2.54, 0), Vector3(1.7, 0.1, 2.8), _L)                 # roof board
	buf.set_color(Pal.PAPER)
	buf.box(_xf(0.76, 1.9, 0), Vector3(0.05, 1.2, 2.5), _L)              # back wall
	# the lit inside, seen through the open front: a glowing panel and the wares
	buf.set_glow(Pal.WINDOW_WARM, 3)
	buf.box(_xf(0.7, 1.9, 0), Vector3(0.04, 1.1, 2.4), 0.0)
	buf.set_color(Pal.STEEL)
	buf.cylinder(_xf(-0.2, 1.42, -0.7), 0.26, 0.24, 8)
	buf.set_color(Pal.VERMILION)
	buf.box(_xf(-0.1, 1.42, 0.5), Vector3(0.5, 0.24, 0.7), _L)
	# the awning: stripes, every other one pure white so the instance tint colours it
	for k in 6:
		var z0 := -1.5 + k * 0.5
		buf.set_color(Color.WHITE if k % 2 == 0 else Pal.PAPER)
		buf.quad(Vector3(-0.8, 2.62, z0), Vector3(-0.8, 2.62, z0 + 0.5), Vector3(-2.1, 2.08, z0 + 0.5), Vector3(-2.1, 2.08, z0),
				_E, _E if k == 5 else _L, _L, _E if k == 0 else _L)
		buf.tri(Vector3(-2.1, 2.08, z0), Vector3(-2.1, 2.08, z0 + 0.5), Vector3(-2.1, 1.84, z0 + 0.25), _L, _E, _E)
	# a lantern on the corner and a sign on the roof
	buf.set_glow(Pal.LANTERN_RED, 4)
	buf.sphere(Transform3D(Basis.from_scale(Vector3(1, 1.25, 1)), Vector3(-1.9, 1.62, 1.5)), 0.17, 4, 8)
	buf.set_color(Pal.NAVY)
	buf.box(_xf(-0.5, 2.95, 0), Vector3(0.1, 0.7, 2.2), _L)
	buf.set_glow(Pal.NEON_LIME, 5)
	buf.strokes(_bars(4, 1.9, 0.42), Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-0.56, 2.95, 0)))
	return buf.to_mesh()
