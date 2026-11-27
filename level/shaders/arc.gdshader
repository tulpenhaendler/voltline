// Electric arc. The mesh is two crossed ribbons along local -Z (from the origin to
// (0, 0, -length)); the vertex shader throws every cross-section sideways by a hash
// that changes `rate` times a second, so the bolt re-strikes like lightning.
// UV.x = 0 .. 1 along the arc, UV.y = -1 .. 1 across the ribbon, UV2.x = joint index.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 color : source_color = vec4(0.72, 0.6, 1.0, 1.0);
uniform float energy = 4.0;
uniform float amplitude = 1.2;     // metres of sideways throw in the middle
uniform float rate = 12.0;         // re-strikes per second
uniform float seed = 0.0;
uniform float duty : hint_range(0.0, 1.0) = 0.85;   // share of strikes that are bright

varying float v_across;
varying flat float v_flick;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	float u = UV.x;
	float joint = UV2.x;
	float strike = floor(TIME * rate + seed * 7.31);
	float env = pow(max(sin(3.14159265 * u), 0.0), 0.6);
	vec2 jag = vec2(hash21(vec2(joint + seed * 13.7, strike)), hash21(vec2(joint + 57.0 + seed * 3.1, strike * 1.37 + 5.0))) - 0.5;
	// a slower sway under the jitter keeps the bolt from looking like pure noise
	vec2 sway = vec2(sin(u * 5.0 + TIME * 2.3 + seed), cos(u * 3.7 - TIME * 1.9 + seed * 2.0)) * 0.35;
	VERTEX.xy += (jag * 2.0 + sway) * amplitude * env;
	v_across = UV.y;
	float f = hash21(vec2(strike, seed * 17.0 + 3.0));
	v_flick = f < duty ? mix(0.55, 1.0, hash21(vec2(strike * 0.7, seed))) : 0.12;
}

void fragment() {
	float core = 1.0 - smoothstep(0.0, 1.0, abs(v_across));
	float a = pow(core, 3.0) + core * 0.22;
	ALBEDO = mix(color.rgb, vec3(1.0), pow(core, 6.0) * 0.6) * energy * v_flick;
	ALPHA = clamp(a, 0.0, 1.0);
}
