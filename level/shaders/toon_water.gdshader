// Flat cel water (a pond, a river, a canal): two flat tones with hard edges that drift,
// rings that open and fade, and small glints that can glow. All of it is drawn from the
// world position (xz) and TIME: the surface itself does not move, so any flat mesh of
// the wire kit will do, and neighbouring meshes join without a seam. Edge codes are
// inked as in toon.gdshader (a shore line, a basin rim); packed colours are ignored:
// the water takes its colours from the uniforms. Meant to be looked at from above:
// both sides show the same.
shader_type spatial;
render_mode unshaded, cull_disabled;

#define TOON_WORLD
#include "toon.gdshaderinc"

uniform vec4 deep_color = vec4(0.059, 0.157, 0.282, 1.0);     // the water (display colour)
uniform vec4 light_color = vec4(0.165, 0.424, 0.588, 1.0);    // bands and rings
uniform vec4 glint_color = vec4(0.72, 0.9, 1.0, 1.0);         // sparkles
uniform float glint_level = 2.0;        // emission level of the glints (0 = plain light_color, no glow)
uniform float pattern_scale = 3.0;      // metres: size of the bands
uniform vec2 drift = vec2(0.35, 0.1);   // metres per second the bands travel (world x, z)
uniform float band_share : hint_range(0.0, 1.0) = 0.3;     // how much of the surface is the light tone
uniform float ring_share : hint_range(0.0, 1.0) = 0.5;     // how many cells of the surface have a ring
uniform float glint_share : hint_range(0.0, 1.0) = 0.35;   // how many glints (0 = none)

float water_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	// derivatives first, outside any branch
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec3 bx = dFdx(v_bary);
	vec3 by = dFdy(v_bary);
	float dist = length(VERTEX);
	vec3 n = toon_normal(dpx, dpy, VERTEX);
	float haze = toon_haze(dist);

	vec2 p = (v_world.xz - drift * TIME) / pattern_scale;
	float t = TIME;
	// how many pattern units a pixel covers: the hard edges are softened over one pixel,
	// and the whole pattern melts into its average before it can alias
	float px = max(length(dFdx(v_world.xz)), length(dFdy(v_world.xz))) / pattern_scale;
	float far = smoothstep(0.12, 0.45, px);

	// bands: long wobbling stripes across the drift
	float wave = sin(p.y * 4.4 + 1.3 * sin(p.x * 1.1 + t * 0.5) + 2.1 * sin(p.x * 0.31 - t * 0.17))
			+ 0.55 * sin(p.y * 9.7 + p.x * 1.7 + t * 0.8);
	float level = mix(1.25, -0.6, band_share);
	float soft = px * 6.0 + 0.002;
	float band = smoothstep(level - soft, level + soft, wave);

	// rings: one per cell of the still surface, opening from a point and thinning out
	vec2 q = v_world.xz / (pattern_scale * 1.7);
	vec2 cell = floor(q);
	float seed = water_hash(cell);
	float age = fract(t * (0.22 + 0.2 * seed) + seed * 9.0);
	vec2 centre = cell + 0.5 + (vec2(water_hash(cell + 7.3), water_hash(cell + 19.1)) - 0.5) * 0.3;
	float radius = age * 0.33;
	float width = 0.045 * (1.0 - age);
	float off = abs(length(q - centre) - radius);
	float soft_r = px * 1.2 + 0.001;
	float ring = (1.0 - smoothstep(width - soft_r, width + soft_r, off)) * step(seed, ring_share) * step(0.06, age);

	// glints: short dashes along the drift, on the bands only
	float crest = sin(p.x * 6.0 + t * 1.6 + 2.0 * sin(p.y * 3.7)) * sin(p.y * 29.0 - t * 1.1 + 1.5 * sin(p.x * 2.3));
	float g_level = mix(1.02, 0.6, glint_share);
	float soft_g = px * 15.0 + 0.002;
	float glint = smoothstep(g_level - soft_g, g_level + soft_g, crest) * band * step(0.001, glint_share);

	float light = max(band, ring);
	light = mix(light, band_share, far);
	glint *= 1.0 - far;
	vec3 face = toon_fill(mix(mix(deep_color.rgb, light_color.rgb, light), haze_color.rgb, haze));
	if (glint_level > 0.5) {
		face = mix(face, toon_emit(glint_color.rgb, glint_level, v_phase, TIME, haze * 0.6), glint);
	} else {
		face = mix(face, toon_fill(mix(glint_color.rgb, haze_color.rgb, haze)), glint);
	}
	float ink = toon_ink(v_bary, bx, by, v_edge, n, dpx, dpy, VERTEX, dist, TOON_PX_SCALE);
	ALBEDO = mix(face, line_color.rgb * energy, ink * line_color.a * (1.0 - 0.85 * haze));
}
