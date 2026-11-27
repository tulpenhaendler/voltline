// Wire look (same vertex format and line maths as core/shaders/wire.gdshaderinc) with
// a brightness pulse that can run along MultiMesh instances.
//
// Vertex data: COLOR.rgb barycentric, UV.xy + UV2.x edge codes (see Wire / WireBuf).
// MultiMesh instances may set INSTANCE_CUSTOM.x = phase (in cycles) so the pulse
// travels from instance to instance; plain meshes get phase 0.

uniform vec4 line_color : source_color = vec4(0.094, 0.878, 1.0, 1.0);
uniform float energy = 3.0;
uniform vec4 fill_color : source_color = vec4(0.02, 0.004, 0.05, 1.0);
uniform float line_px = 1.6;
uniform float detail_fade_start = 70.0;
uniform float detail_fade_end = 160.0;
uniform float far_dim : hint_range(0.0, 1.0) = 1.0;
uniform float back_dim : hint_range(0.0, 1.0) = 0.3;
// pulse: brightness swings between (1 - pulse_depth) and 1, pulse_speed times a second
uniform float pulse_speed = 1.0;
uniform float pulse_depth : hint_range(0.0, 1.0) = 0.6;
uniform float pulse_sharp = 2.0;
// lines dim to nothing between these distances (0 = never)
uniform float fade_start = 0.0;
uniform float fade_end = 0.0;
// the fill turns into far_fill_color between these distances (0 = never): a surface
// whose lines are too fine to see from far away still reads as a glowing band
uniform vec4 far_fill_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float far_fill_start = 0.0;
uniform float far_fill_end = 0.0;

varying vec3 v_bary;
varying flat vec3 v_edge;
varying flat float v_phase;

void vertex() {
	v_bary = COLOR.rgb;
	v_edge = vec3(UV.x, UV.y, UV2.x);
	v_phase = INSTANCE_CUSTOM.x;
}

// px_scale: how much wider than line_px the lines are drawn (see fragment()). Only
// where a triangle is big on screen: far geometry, whose triangles are a few pixels
// across, keeps the plain width, or its lines would merge into a solid glowing band.
float wire_coverage(vec3 bary, vec3 edge, float dist, float px_scale) {
	vec3 detail = step(vec3(3.5), edge);
	vec3 reach = edge - detail * 4.0;
	vec3 fw = max(fwidth(bary), vec3(1e-6));
	vec3 px = bary / fw;
	vec3 half_px = reach * line_px * 0.5 * mix(vec3(px_scale), vec3(1.0), smoothstep(vec3(0.03), vec3(0.10), fw));
	vec3 c = vec3(1.0) - smoothstep(half_px - vec3(0.5), half_px + vec3(0.5), px);
	c *= step(vec3(0.5), reach);
	c *= mix(vec3(1.0), vec3(1.0 - smoothstep(detail_fade_start, detail_fade_end, dist)), detail);
	c *= mix(vec3(1.0), vec3(far_dim), smoothstep(vec3(0.12), vec3(0.6), fw));
	return max(c.x, max(c.y, c.z));
}

void fragment() {
	float dist = length(VERTEX);
	// line_px is the width on a 720-line picture, scaled up with a taller one (as in wire.gdshaderinc)
	float cov = wire_coverage(v_bary, v_edge, dist, clamp(VIEWPORT_SIZE.y / 720.0, 1.0, 3.0));
	float wave = pow(0.5 + 0.5 * sin(6.2831853 * (TIME * pulse_speed - v_phase)), pulse_sharp);
	float level = mix(1.0 - pulse_depth, 1.0, wave);
	if (fade_end > 0.0) {
		level *= 1.0 - smoothstep(fade_start, fade_end, dist);
	}
	vec3 glow = line_color.rgb * energy * level;
#ifdef SEE_THROUGH
	ALBEDO = glow;
	ALPHA = cov * line_color.a * (FRONT_FACING ? 1.0 : back_dim);
#else
	vec3 fill = fill_color.rgb;
	if (far_fill_end > 0.0) {
		fill = mix(fill, far_fill_color.rgb, smoothstep(far_fill_start, far_fill_end, dist));
	}
	ALBEDO = mix(fill, glow, cov);
#endif
}
