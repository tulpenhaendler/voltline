// Cel-shaded ("toon") faces with ink outlines, on the wire kit's vertex format: the
// solid, painted things of a level (temples, carts, trees, signs). One flat tone per
// face in three bands of light, the colour of every triangle from its own packed
// colour, emissive triangles that the environment's glow picks up. See
// toon.gdshaderinc for the vertex data, the uniforms and the colour handling.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "toon.gdshaderinc"

void fragment() {
	// derivatives first, outside any branch
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec3 bx = dFdx(v_bary);
	vec3 by = dFdy(v_bary);
	float dist = length(VERTEX);
	vec3 n = toon_normal(dpx, dpy, VERTEX);
	float haze = toon_haze(dist);
	vec3 face;
	if (v_fill.a > 0.5) {
		face = toon_emit(v_fill.rgb, v_fill.a, v_phase, TIME, haze * 0.6);
	} else {
		float ndl = dot(n, normalize((VIEW_MATRIX * vec4(light_dir, 0.0)).xyz));
		face = toon_fill(mix(toon_tone(v_fill.rgb, ndl), haze_color.rgb, haze));
	}
	float ink = toon_ink(v_bary, bx, by, v_edge, n, dpx, dpy, VERTEX, dist, TOON_PX_SCALE);
	ALBEDO = mix(face, line_color.rgb * energy, ink * line_color.a * (1.0 - 0.85 * haze));
}
