// Boost pad: lime chevrons that run forward along the road.
// Mesh: a strip lying on the road. UV.x = -1 .. 1 across the pad, UV.y = metres from
// the start of the pad, UV2.x = pad length in metres, UV2.y = pad half-width in metres.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 color : source_color = vec4(0.784, 1.0, 0.169, 1.0);
uniform float energy = 2.6;
uniform float speed = 16.0;        // metres per second the chevrons travel
uniform float period = 4.0;        // metres between chevrons
uniform float sweep = 0.75;        // how far the tips trail behind the point, in half-widths
uniform float fade_start = 220.0;
uniform float fade_end = 420.0;

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float len = UV2.x;
	float half_w = UV2.y;
	// chevron coordinate: constant along a "V" whose point leads in the middle
	float q = (v + abs(u) * half_w * sweep - TIME * speed) / period;
	float f = fract(q);
	float fw = max(fwidth(q), 1e-5);
	// each chevron is a band covering 45 % of the period: outline plus a soft fill
	float band = smoothstep(0.0, fw, f) * (1.0 - smoothstep(0.45, 0.45 + fw, f));
	float d_edge = min(abs(f), min(abs(f - 0.45), abs(f - 1.0))) / fw;
	float outline = 1.0 - smoothstep(0.6, 1.6, d_edge);
	// brighter at the leading edge of every band
	float lead = band * (1.0 - f / 0.45);
	// frame round the pad
	float fu = max(fwidth(u), 1e-5);
	float fv = max(fwidth(v), 1e-5);
	float frame = 1.0 - smoothstep(0.8, 1.8, min((1.0 - abs(u)) / fu, min(v, len - v) / fv));
	// soften the chevrons toward both ends so they do not pop in and out
	float ends = smoothstep(0.0, 1.2, v) * smoothstep(0.0, 1.2, len - v);
	float a = max(frame, ends * max(outline * 0.9, band * (0.07 + 0.3 * lead * lead)));
	float dist = length(VERTEX);
	a *= 1.0 - smoothstep(fade_start, fade_end, dist);
	ALBEDO = color.rgb * energy;
	ALPHA = clamp(a, 0.0, 1.0);
}
