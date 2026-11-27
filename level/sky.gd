class_name LevelSky
extends RefCounted
## Sky and environment of Coilspire Circuit. Everything infinitely far away (the grid
## sea, the horizon line, the ringed planet, the stars) is drawn by
## shaders/sky.gdshader, so it does not depend on any camera's far plane and is there
## whichever way up the road happens to be.

const SKY_SHADER := "res://level/shaders/sky.gdshader"
const SEA_LEVEL := -150.0          ## world y of the grid sea (the start line is y = 0)
const SEA_CELL := 50.0             ## metres between sea grid lines

## Unit vector from the track towards the planet (north-north-west, low in the sky:
## ahead and to the left of the grid).
const PLANET_DIR := Vector3(-0.42, 0.26, -1.0)


static func sky_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SKY_SHADER) as Shader
	mat.set_shader_parameter("sea_level", SEA_LEVEL)
	mat.set_shader_parameter("sea_cell", SEA_CELL)
	mat.set_shader_parameter("planet_dir", PLANET_DIR)
	return mat


## WorldEnvironment with the sky, glow tuned for the wire look (lines at energy 2.5-3
## bloom, fills do not) and no sky lighting (every material in the game is unshaded).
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
