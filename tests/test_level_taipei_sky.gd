extends SceneTree
## TaipeiSky: the sky material (its shader compiles, has the uniforms a level designer
## tunes, and gets the script's constants), the environment (everything but the sky
## equal to LevelSky.environment(), field by field: the cel shading is calibrated
## against that tonemap and glow) and the constants other scripts lean on (MOON_DIR,
## GROUND_Y). The picture itself is checked by shot_level_taipei_sky.

## Uniforms of the shader that are part of its interface.
const UNIFORMS: PackedStringArray = [
	"ground_level", "block_size", "street_width", "block_origin", "block_color", "street_color",
	"lane_color", "ground_haze", "ground_haze_distance",
	"sky_top", "sky_low", "glow_dir", "glow_low", "glow_high", "glow_energy", "glow_height",
	"glow_spread", "star_energy",
	"moon_dir", "moon_size", "moon_light", "moon_lit", "moon_mid", "moon_shade", "moon_ink",
	"moon_outline", "moon_energy", "moon_halo_color", "moon_halo",
	"mountain_height", "mountain_color", "skyline_height", "skyline_density", "skyline_plots",
	"skyline_color", "window_warm", "window_cool", "window_energy", "window_lit",
	"beacon_color", "beacon_energy", "tower_dir", "tower_height", "mast_dir", "mast_height",
	"lantern_count", "lantern_dir", "lantern_spread", "lantern_color", "lantern_energy",
	"dither",
]

## Environment properties that must be compared, whatever else the engine lists.
const MUST_COMPARE: PackedStringArray = [
	"background_mode", "ambient_light_source", "ambient_light_color", "reflected_light_source",
	"tonemap_mode", "tonemap_exposure", "tonemap_white",
	"glow_enabled", "glow_levels/1", "glow_levels/2", "glow_levels/3", "glow_levels/4",
	"glow_levels/5", "glow_levels/6", "glow_levels/7", "glow_intensity", "glow_strength",
	"glow_bloom", "glow_blend_mode", "glow_hdr_threshold", "glow_hdr_scale",
	"glow_hdr_luminance_cap",
]

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 16:
		_fails.append(msg)


func _initialize() -> void:
	_test_constants()
	_test_material()
	_test_environment()
	if _fails.is_empty():
		print("TEST level_taipei_sky: PASS")
	else:
		print("TEST level_taipei_sky: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


func _test_constants() -> void:
	_check(is_equal_approx(TaipeiSky.GROUND_Y, -0.6), "GROUND_Y is %f, not -0.6" % TaipeiSky.GROUND_Y)
	var moon: Vector3 = TaipeiSky.MOON_DIR
	_check(absf(moon.length() - 1.0) < 1.0e-4, "MOON_DIR has length %f" % moon.length())
	var elevation := rad_to_deg(asin(clampf(moon.y / moon.length(), -1.0, 1.0)))
	_check(elevation >= 25.0 and elevation <= 35.0, "moon elevation %.1f deg, not 25 to 35" % elevation)
	# +X is east, -Z is north: south-east is +X and +Z
	_check(moon.x > 0.0 and moon.z > 0.0, "moon not in the south-east: %s" % str(moon))
	# the lanterns are in the south, the glow is not behind the moon
	_check(TaipeiSky.LANTERN_DIR.z > absf(TaipeiSky.LANTERN_DIR.x), "lanterns not in the south: %s" % str(TaipeiSky.LANTERN_DIR))
	_check(TaipeiSky.GLOW_DIR.dot(moon) < 0.0, "the glow is on the moon's side: %s" % str(TaipeiSky.GLOW_DIR))


func _test_material() -> void:
	var mat := TaipeiSky.sky_material()
	_check(mat != null and mat.shader != null, "no sky material or shader")
	if mat == null or mat.shader == null:
		return
	_check(mat.shader.resource_path == TaipeiSky.SKY_SHADER, "shader is %s" % mat.shader.resource_path)
	_check(mat.shader.get_mode() == Shader.MODE_SKY, "shader mode %d is not sky" % mat.shader.get_mode())
	var found := {}
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		found[String(u["name"])] = true
	_check(not found.is_empty(), "the shader lists no uniforms (did it compile?)")
	for uniform_name in UNIFORMS:
		_check(found.has(uniform_name), "shader has no uniform %s" % uniform_name)
	_check(is_equal_approx(float(mat.get_shader_parameter("ground_level")), TaipeiSky.GROUND_Y), "ground_level not set to GROUND_Y")
	_check(is_equal_approx(float(mat.get_shader_parameter("block_size")), TaipeiSky.BLOCK_SIZE), "block_size not set to BLOCK_SIZE")
	_check(mat.get_shader_parameter("moon_dir") == TaipeiSky.MOON_DIR, "moon_dir not set to MOON_DIR")
	_check(mat.get_shader_parameter("glow_dir") == TaipeiSky.GLOW_DIR, "glow_dir not set to GLOW_DIR")
	_check(mat.get_shader_parameter("lantern_dir") == TaipeiSky.LANTERN_DIR, "lantern_dir not set to LANTERN_DIR")
	_check(TaipeiSky.BLOCK_SIZE >= 60.0 and TaipeiSky.BLOCK_SIZE <= 80.0, "streets %.0f m apart, not 60 to 80" % TaipeiSky.BLOCK_SIZE)


func _test_environment() -> void:
	var mine := TaipeiSky.environment()
	var theirs := LevelSky.environment()
	_check(mine != null and mine.environment != null, "no environment")
	if mine != null and mine.environment != null:
		var a := mine.environment
		var b := theirs.environment
		# everything but the sky itself, field by field
		var compared := {}
		for prop: Dictionary in a.get_property_list():
			var prop_name := String(prop["name"])
			if (int(prop["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
				continue
			if prop_name == "sky" or prop_name == "script" or prop_name.begins_with("resource_") or prop_name.begins_with("metadata/"):
				continue
			compared[prop_name] = true
			_check(_same(a.get(prop_name), b.get(prop_name)),
					"%s is %s, LevelSky has %s" % [prop_name, str(a.get(prop_name)), str(b.get(prop_name))])
		for prop_name in MUST_COMPARE:
			_check(compared.has(prop_name), "environment property %s was not compared" % prop_name)
		for i in 7:
			_check(is_equal_approx(a.get_glow_level(i), b.get_glow_level(i)), "glow level %d differs" % i)
		_check(a.background_mode == Environment.BG_SKY, "background is not the sky")
		_check(a.sky != null, "no sky")
		if a.sky != null:
			_check(a.sky.radiance_size == b.sky.radiance_size, "radiance size differs")
			_check(a.sky.process_mode == b.sky.process_mode, "sky process mode differs")
			var mat := a.sky.sky_material as ShaderMaterial
			_check(mat != null and mat.shader != null and mat.shader.resource_path == TaipeiSky.SKY_SHADER,
					"the environment's sky is not the Taipei sky shader")
	if mine != null:
		mine.free()
	theirs.free()


static func _same(x: Variant, y: Variant) -> bool:
	if typeof(x) != typeof(y):
		return false
	if typeof(x) == TYPE_FLOAT:
		return is_equal_approx(float(x), float(y))
	if typeof(x) == TYPE_COLOR:
		return (x as Color).is_equal_approx(y as Color)
	return x == y
