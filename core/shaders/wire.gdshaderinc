// Shared body of the VOLTLINE wire shaders. Included by wire.gdshader (hidden-line:
// opaque dark fill) and wire_see_through.gdshader (lines only, additive).
//
// Vertex data, written by Wire.arrays_from_tris():
//   COLOR.rgb  barycentric coordinate of the vertex inside its triangle
//   UV.x, UV.y, UV2.x   per-triangle edge code for the edge OPPOSITE vertex A, B, C
//                       0 = no line, 1 = line, 2 = line at double reach (open border)
//                       +4 = "detail" line that fades out with distance
// Lines are measured in pixels with screen-space derivatives, so they keep their
// width at any distance and are anti-aliased without MSAA. line_px is the width on a
// 720-line picture; on a taller one the lines are scaled up with it (x1.5 at 1080p), so
// the picture keeps its weight instead of thinning out on a dense screen.

uniform vec4 line_color : source_color = vec4(0.094, 0.878, 1.0, 1.0);
uniform float energy = 3.0;
uniform vec4 fill_color : source_color = vec4(0.02, 0.004, 0.05, 1.0);
uniform float line_px = 1.6;
// lines flagged as detail fade out between these distances from the camera (metres)
uniform float detail_fade_start = 70.0;
uniform float detail_fade_end = 160.0;
// brightness of lines on triangles that have shrunk to a few pixels (1 = unchanged)
uniform float far_dim : hint_range(0.0, 1.0) = 1.0;
// see-through only: brightness of lines on faces that point away from the camera
uniform float back_dim : hint_range(0.0, 1.0) = 0.3;

varying vec3 v_bary;
varying flat vec3 v_edge;

void vertex() {
	v_bary = COLOR.rgb;
	v_edge = vec3(UV.x, UV.y, UV2.x);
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
	float cov = wire_coverage(v_bary, v_edge, length(VERTEX), clamp(VIEWPORT_SIZE.y / 720.0, 1.0, 3.0));
	vec3 glow = line_color.rgb * energy;
#ifdef SEE_THROUGH
	ALBEDO = glow;
	ALPHA = cov * line_color.a * (FRONT_FACING ? 1.0 : back_dim);
#else
	ALBEDO = mix(fill_color.rgb, glow, cov);
#endif
}
