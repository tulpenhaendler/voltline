class_name TaipeiSky
extends RefCounted
## Sky and environment of Neo Taipei. Everything infinitely far away (the city's
## ground, the far skyline, the mountains round the basin, the moon, the stars, the sky
## lanterns) is drawn by shaders/taipei_sky.gdshader: no geometry, so it does not depend
## on any camera's far plane and is there whichever way up the road happens to be.
## World frame: +X is east, -Z is north. What a level designer tunes are the shader's
## uniforms (set_shader_parameter on sky_material()'s result); the constants here are
## the values other scripts need too.

const SKY_SHADER := "res://level/shaders/taipei_sky.gdshader"
const GROUND_Y := -0.6             ## world y of the city's ground plane (the street level is y = 0; the road deck is 0.5 m thick)
const BLOCK_SIZE := 72.0           ## metres from street to street on the ground

## Unit vector from the track towards the moon: 26 degrees up, 29 degrees south of east
## (low enough to be whole in the chase camera's picture on a level road heading east).
## Behind the grid, ahead and to the right on the temple straight.
const MOON_DIR := Vector3(0.786103, 0.438371, 0.435744)

## Towards the city centre, where the glow is strongest and the skyline tallest:
## north-north-west, ahead and a little to the left of the grid.
const GLOW_DIR := Vector3(-0.35, 0.0, -1.0)

## Middle of the quarter of the sky the lanterns rise in: south, over the Lantern Festival.
const LANTERN_DIR := Vector3(0.0, 0.0, 1.0)


static func sky_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SKY_SHADER) as Shader
	mat.set_shader_parameter("ground_level", GROUND_Y)
	mat.set_shader_parameter("block_size", BLOCK_SIZE)
	mat.set_shader_parameter("moon_dir", MOON_DIR)
	mat.set_shader_parameter("glow_dir", GLOW_DIR)
	mat.set_shader_parameter("lantern_dir", LANTERN_DIR)
	return mat


## WorldEnvironment with the sky. Tonemap and glow are LevelSky.environment()'s, value
## for value (the cel shading is calibrated against them; tests/test_level_taipei_sky.gd
## compares the two), and there is no sky lighting: every material is unshaded.
static func environment() -> WorldEnvironment:
	var sky := Sky.new()
	sky.sky_material = sky_material()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.25, 0.35)
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 0.5
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 3.0
	env.glow_intensity = 2.0
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	var levels: Array[float] = [0.0, 1.0, 1.0, 0.6, 0.3, 0.0, 0.0]
	for i in levels.size():
		env.set_glow_level(i, levels[i])
	var node := WorldEnvironment.new()
	node.name = "Environment"
	node.environment = env
	return node
