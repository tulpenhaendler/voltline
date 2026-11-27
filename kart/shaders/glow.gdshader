// Additive glow for kart effects (sparks, flames, trails, arcs). Unshaded; the colour
// is tint * vertex colour * energy, alpha fades it out.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 3.0;

void fragment() {
	ALBEDO = tint.rgb * COLOR.rgb * energy;
	ALPHA = clamp(tint.a * COLOR.a, 0.0, 1.0);
}
