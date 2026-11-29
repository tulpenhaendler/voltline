// Shared body of the VOLTLINE toon (cel) shaders: toon.gdshader, toon_windows.gdshader
// and toon_water.gdshader include this file and add their own fragment().
//
// Vertex data is the wire kit's own (Wire / WireBuf / ToonBuf):
//   COLOR.rgb           barycentric coordinate of the vertex inside its triangle
//   UV.x, UV.y, UV2.x   per-triangle edge code of the edge OPPOSITE vertex A, B, C
//                       0 none, 1 line, 2 open border, 3 bold, +4 "detail" (fades with
//                       distance): exactly as in core/shaders/wire.gdshaderinc. On top of
//                       those, a code in (0, 0.5) is a SOFT edge (ToonBuf writes them on
//                       round solids): it is inked only where it is on the silhouette,
//                       and its value is the bend of the surface there in turns.
//   UV2.y               the triangle's fill: 0 = the material's fill_color, otherwise
//                       1 + level * 2097152 + r * 16384 + g * 128 + b (7-bit channels,
//                       level 0 = banded cel fill, 1..7 = emissive). See ToonBuf.pack().
//   INSTANCE_CUSTOM     MultiMesh only: rgb replaces the colour of faces that are pure
//                       white, a is the phase of the flicker (in cycles).
//
// Everything is unshaded: no scene light is read. The face normal is the flat normal
// from the screen-space derivatives of the view-space position, turned to face the
// camera, so it does not depend on the winding or on the sign of dFdy.
//
// COLOURS ARE DISPLAY COLOURS. Fill colours (uniforms, the packed colour, the instance
// tint) are the sRGB values the picture should show: all tone maths happens on them and
// toon_encode() then turns the result into the ALBEDO the renderer needs. That is why
// the colour uniforms are plain vec4 (no source_color hint: the engine must not convert
// them). Only line_color keeps the hint, because ink is written out exactly as the wire
// shaders write their lines (line_color.rgb * energy).

// --- ink: same names and meaning as in the wire shaders -----------------------------
uniform vec4 line_color : source_color = vec4(0.039, 0.051, 0.110, 1.0);
uniform float energy = 1.0;
uniform float line_px = 1.5;
// lines flagged as detail fade out between these distances from the camera (metres)
uniform float detail_fade_start = 70.0;
uniform float detail_fade_end = 160.0;
// strength of ink on triangles that have shrunk to a few pixels (1 = unchanged): keeps
// far objects from turning into a blot of ink
uniform float far_dim : hint_range(0.0, 1.0) = 0.35;

// --- fill ---------------------------------------------------------------------------
// colour of triangles that carry no packed colour (display sRGB, see above)
uniform vec4 fill_color = vec4(1.0, 1.0, 1.0, 1.0);
// world-space direction from a surface towards the light (the level's moon)
uniform vec3 light_dir = vec3(0.35, 0.80, 0.50);
uniform float band_hi = 0.70;           // n.l above this: the lit tone
uniform float band_lo = -0.10;          // n.l below this: the shade tone
uniform float band_soft = 0.02;         // half-width of the blend between two tones
uniform float lit_gain = 1.28;          // lit tone = colour * lit_gain (kept under fill_max)
uniform float shade_gain = 0.6;         // shade tone = colour * shade_gain, pulled toward...
uniform vec4 shade_tint = vec4(0.055, 0.075, 0.24, 0.3);    // ...this colour by its alpha
// brightest channel a banded fill may show: above it the environment's glow picks the
// face up. Brighter colours are scaled down to it, hue kept. (Measured: no halo at all
// up to 0.80; at 0.87 a halo of 0.06 three pixels out, at 0.92 one of 0.15.)
uniform float fill_max : hint_range(0.0, 1.0) = 0.8;

// --- emission -----------------------------------------------------------------------
// HDR value of the brightest channel of a level 7 face; levels 1..6 take a share of it
uniform float glow = 2.6;
// emissive faces breathe by this much (0 = steady), flicker_speed times a second;
// INSTANCE_CUSTOM.a shifts the phase per MultiMesh instance
uniform float flicker_amount : hint_range(0.0, 1.0) = 0.0;
uniform float flicker_speed = 1.3;

// --- distance -----------------------------------------------------------------------
// fills turn into haze_color (by its alpha) between these distances (haze_end 0 = off)
uniform vec4 haze_color = vec4(0.075, 0.06, 0.19, 1.0);
uniform float haze_start = 0.0;
uniform float haze_end = 0.0;

// line_px is the width on a 720-line picture; on a taller one the lines of geometry that
// is big on screen are scaled up with it, as in wire.gdshaderinc. Use inside fragment().
#define TOON_PX_SCALE clamp(VIEWPORT_SIZE.y / 720.0, 1.0, 3.0)

varying vec3 v_bary;
varying flat vec3 v_edge;
varying flat vec4 v_fill;       // rgb: display colour of the triangle, a: emission level
varying flat float v_phase;
#ifdef TOON_WORLD
varying vec3 v_world;           // world position
varying flat vec3 v_anchor;     // world position of one corner of the triangle
varying flat vec3 v_corner;     // barycentric of that corner
#endif

void vertex() {
	v_bary = COLOR.rgb;
	v_edge = vec3(UV.x, UV.y, UV2.x);
	vec4 fill = vec4(fill_color.rgb, 0.0);
	float packed = UV2.y - 1.0;
	if (packed > -0.5) {
		// whole numbers below 2^24 and divisions by powers of two: all exact in a 32-bit
		// float (do not add a rounding half: above 2^23 a float has no halves)
		float level = floor(packed / 2097152.0);
		packed -= level * 2097152.0;
		float r = floor(packed / 16384.0);
		packed -= r * 16384.0;
		float g = floor(packed / 128.0);
		fill = vec4(vec3(r, g, packed - g * 128.0) / 127.0, level);
	}
	// a MultiMesh instance recolours the faces that were left pure white
	if (min(fill.r, min(fill.g, fill.b)) > 0.996 && dot(INSTANCE_CUSTOM.rgb, vec3(1.0)) > 0.0001) {
		fill.rgb = INSTANCE_CUSTOM.rgb;
	}
	v_fill = fill;
	v_phase = INSTANCE_CUSTOM.a;
#ifdef TOON_WORLD
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_anchor = v_world;
	v_corner = COLOR.rgb;
#endif
}

// ---------------------------------------------------------------------------------------
// What the renderer does to ALBEDO. THE ONE PLACE TO ADJUST PER RENDERER.
//
// toon_encode(d): the ALBEDO that makes the pixel show the sRGB colour d, with the
// level's environment (filmic tonemapper, white 4, glow on; LevelSky.environment()).
// toon_display(a): the other way, for one channel.
//
// Compatibility (OpenGL), measured in Godot 4.7.2 (tests/shot_level_toon, part
// "pipeline"): an unshaded ALBEDO is taken as sRGB. The scene pass turns it linear with
// a cheap cubic and stores it sRGB-encoded; the post pass (glow) decodes it with the
// same cubic, tonemaps and encodes again. The cubic is what crushes dark tones: an
// ALBEDO of 0.05 is black on screen. The chain is  d = S(T(C(S(C(a)))))  with
// C(s) = s(s(0.3053 s + 0.6822) + 0.0125), S(x) = 1.055 x^(1/2.4) - 0.055, T = filmic;
// it reproduces a measured ramp of 100 greys to within 1/255 below the glow threshold.
//
// With that undone, 36 swatches (the palette and four reference colours, base tone)
// come out within 0.02 per channel of their hex; without it #1b2233 is black.
//
// Forward+ / Mobile: ALBEDO is linear and the output conversion is the exact sRGB
// curve, so only the tonemapper has to be undone. NOT MEASURED (no Vulkan on the
// machine this was written on): this branch is what the renderer is documented to do,
// not an observation. Run tests/shot_level_toon there (parts "pipeline" and "sheet")
// and adjust this block if the printed numbers are off.
// ---------------------------------------------------------------------------------------

const float TOON_WHITE = 4.0;        // Environment.tonemap_white of the level

vec3 toon_filmic(vec3 x) {
	// Godot's filmic curve (exposure bias 2 folded into A and B), not yet divided by white
	return (x * (0.88 * x + 0.06) + 0.002) / (x * (0.88 * x + 0.6) + 0.06) - 0.0333333;
}

vec3 toon_filmic_inv(vec3 y) {
	vec3 t = y * toon_filmic(vec3(TOON_WHITE)) + 0.0333333;
	vec3 a = 0.88 * (1.0 - t);
	vec3 b = 0.06 - 0.6 * t;
	vec3 c = 0.002 - 0.06 * t;
	return -2.0 * c / max(b + sqrt(max(b * b - 4.0 * a * c, vec3(0.0))), vec3(1e-6));
}

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 toon_cubic(vec3 s) {
	return s * (s * (s * 0.305306011 + 0.682171111) + 0.012522878);
}

vec3 toon_cubic_inv(vec3 x) {
	// exact for the quadratic part, then two Newton steps for the cubic term
	vec3 s = (sqrt(x * 2.728684444 + 0.000156822) - 0.012522878) / 1.364342222;
	s -= (toon_cubic(s) - x) / (s * (s * 0.915918033 + 1.364342222) + 0.012522878);
	s -= (toon_cubic(s) - x) / (s * (s * 0.915918033 + 1.364342222) + 0.012522878);
	return s;
}
#endif

vec3 toon_encode(vec3 d) {
	d = clamp(d, vec3(0.0), vec3(0.985));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 x = toon_filmic_inv(pow((d + 0.055) / 1.055, vec3(2.4)));
	x = pow((toon_cubic_inv(x) + 0.055) / 1.055, vec3(2.4));
	return toon_cubic_inv(x);
#else
	vec3 lin = mix(d / 12.92, pow((d + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), d));
	return toon_filmic_inv(lin);
#endif
}

float toon_display(float a) {
	vec3 x = vec3(max(a, 0.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	x = toon_cubic(max(1.055 * pow(toon_cubic(x), vec3(0.416666667)) - 0.055, vec3(0.0)));
	x = toon_filmic(x) / toon_filmic(vec3(TOON_WHITE));
	return clamp(1.055 * pow(max(x.r, 0.0), 0.416666667) - 0.055, 0.0, 1.0);
#else
	x = toon_filmic(x) / toon_filmic(vec3(TOON_WHITE));
	return clamp(x.r < 0.0031308 ? x.r * 12.92 : 1.055 * pow(x.r, 0.416666667) - 0.055, 0.0, 1.0);
#endif
}

// ---------------------------------------------------------------------------------------
// tones
// ---------------------------------------------------------------------------------------

// Flat normal of the face in view space, turned to face the camera. dpx / dpy are
// dFdx(VERTEX) and dFdy(VERTEX), taken in fragment() outside any branch.
vec3 toon_normal(vec3 dpx, vec3 dpy, vec3 view_pos) {
	vec3 nx = cross(dpx, dpy);
	vec3 n = nx * inversesqrt(max(dot(nx, nx), 1e-30));
	return dot(n, view_pos) > 0.0 ? -n : n;
}

float toon_max3(vec3 c) {
	return max(c.r, max(c.g, c.b));
}

// The three flat tones of a colour, chosen by how the face is turned to the light.
vec3 toon_tone(vec3 base, float ndl) {
	float m = max(toon_max3(base), 1e-4);
	vec3 mid = base * min(1.0, fill_max / m);
	// lit: brighter; what does not fit under fill_max turns the tone paler instead
	float lm = m * lit_gain;
	float over = max(lm - fill_max, 0.0) / lm;
	vec3 lit = mix(base * lit_gain * (1.0 - over), vec3(fill_max), over * 0.55);
	vec3 shade = mix(mid * shade_gain, shade_tint.rgb, shade_tint.a);
	vec3 tone = mix(mid, lit, smoothstep(band_hi - band_soft, band_hi + band_soft, ndl));
	return mix(tone, shade, 1.0 - smoothstep(band_lo - band_soft, band_lo + band_soft, ndl));
}

// 0..1: how far the fill at this distance has turned into haze_color.
float toon_haze(float dist) {
	return haze_end > 0.0 ? smoothstep(haze_start, haze_end, dist) * haze_color.a : 0.0;
}

// Share of `glow` each emission level takes. Measured on Compatibility with glow 2.6
// (tests/shot_level_toon, part "sheet"): brightest channel of the halo 3 / 8 / 16 px
// outside a 90 px face at 1080 lines:
//   1  0.00 / 0.00 / 0.00    glowing paint, no halo (road lines)
//   2  0.03 / 0.01 / 0.00    glowing paint (lit windows)
//   3  0.11 / 0.04 / 0.00    a soft halo (shop light, lit doorways)
//   4  0.26 / 0.13 / 0.02    (lantern skins)
//   5  0.55 / 0.35 / 0.08
//   6  0.99 / 0.86 / 0.36    neon
//   7  1.00 / 0.89 / 0.44    neon: a 2.4 px strip of it has the halo of a wire line at
//                            energy 2.5 to 3 (0.28 / 0.22 against 0.20 / 0.14 and 0.33 / 0.25)
// The halo grows with the size of the face: thin things need a level or two more than
// big ones, and a face of a metre or more at 6 or 7 fills with its own glow.
float toon_level_share(float level) {
	return level < 1.5 ? 0.325 : level < 2.5 ? 0.36 : level < 3.5 ? 0.405 : level < 4.5 ? 0.465
			: level < 5.5 ? 0.56 : level < 6.5 ? 0.81 : 1.0;
}

// The glow adds a share of a face's own light back onto the face (measured on
// Compatibility: a face whose brightest channel is `a` comes out about this much
// brighter in every channel, a 300 px face somewhat more, a thin one less). Fills and
// the weaker channels of emissive faces are divided by it, so bright colours keep
// their hue instead of turning pale.
float toon_self_glow(float a) {
	return 1.0 + 0.9 * smoothstep(0.5, 2.5, a);
}

const float TOON_PAINT_MAX = 1.2;    // the ALBEDO beyond which a face only gets whiter, not brighter
const float TOON_HOT = 5.0;          // how fast the extra energy of a strong glow leaves the weaker channels

// ALBEDO of an emissive face of `color` at emission `level` (1..7). The brightest
// channel gets the level's HDR value (that is what the glow sees), scaled by how bright
// the colour was authored. Up to TOON_PAINT_MAX the face is that colour shown brighter,
// hue as authored; what the level adds beyond goes to the channels in proportion to
// hue^TOON_HOT, so a strong glow saturates toward the colour instead of washing every
// channel out to white (pure colours stay pure, near-white ones go white-hot).
// `dim` 0..1 lowers it (haze). Unbanded: an emissive face looks the same from every side.
vec3 toon_emit(vec3 color, float level, float phase, float time, float dim) {
	float m = max(toon_max3(color), 1e-3);
	vec3 hue = color / m;
	float e = glow * toon_level_share(level) * m * (1.0 - dim);
	if (flicker_amount > 0.0) {
		float t = (time * flicker_speed + phase) * 6.2831853;
		e *= 1.0 - flicker_amount * (0.5 + 0.3 * sin(t) + 0.2 * sin(t * 2.63 + 1.7));
	}
	float self_glow = toon_self_glow(e);
	float paint = min(e, TOON_PAINT_MAX);
	vec3 a = toon_encode(hue * toon_display(paint)) / self_glow;
	return a + (e - paint / self_glow) * pow(hue, vec3(TOON_HOT));
}

// ALBEDO of a cel fill that should show the display colour d.
vec3 toon_fill(vec3 d) {
	vec3 a = toon_encode(d);
	float m = toon_max3(a);
	// (the face that is drawn glows by its own, lower, brightness: one step closer)
	return a / toon_self_glow(m / toon_self_glow(m));
}

// ---------------------------------------------------------------------------------------
// ink
// ---------------------------------------------------------------------------------------

// Coverage 0..1 of the ink at this pixel. The maths of wire_coverage() in
// core/shaders/wire.gdshaderinc, plus the soft (silhouette) edges.
//   bary, bx, by   v_bary and its dFdx / dFdy
//   n, dpx, dpy    toon_normal() and the derivatives of VERTEX it was made from
//   view_pos       VERTEX
//   px_scale       TOON_PX_SCALE
float toon_ink(vec3 bary, vec3 bx, vec3 by, vec3 edge, vec3 n, vec3 dpx, vec3 dpy, vec3 view_pos,
		float dist, float px_scale) {
	vec3 detail = step(vec3(3.5), edge);
	vec3 reach = edge - detail * 4.0;
	vec3 soft = step(vec3(0.0005), reach) * (vec3(1.0) - step(vec3(0.4995), reach));
	if (soft.x + soft.y + soft.z > 0.5) {
		// A soft edge is inked where the face beyond it points away from the camera.
		// That face is this one turned by the edge's bend about the edge: its normal is
		// n cos(bend) + m sin(bend), with m the in-plane direction across the edge.
		vec3 c1 = cross(dpy, n);
		vec3 c2 = cross(n, dpx);
		float j = dot(dpx, c1) < 0.0 ? -1.0 : 1.0;
		vec3 to_cam = -normalize(view_pos);
		float facing = dot(n, to_cam);
		// (bx c1 + by c2) j is the in-plane gradient of a barycentric: it points away
		// from that barycentric's edge, so m is minus its direction
		vec3 inward = vec3(
				dot(normalize((bx.x * c1 + by.x * c2) * j), to_cam),
				dot(normalize((bx.y * c1 + by.y * c2) * j), to_cam),
				dot(normalize((bx.z * c1 + by.z * c2) * j), to_cam));
		vec3 bend = reach * 6.2831853;
		vec3 beyond = cos(bend) * facing - sin(bend) * inward;
		vec3 on_rim = vec3(1.0) - smoothstep(vec3(-0.03), vec3(0.0), beyond);
		// a rim is drawn by this face alone: double reach, like an open border
		reach = mix(reach, 2.0 * on_rim, soft);
	}
	vec3 fw = max(abs(bx) + abs(by), vec3(1e-6));
	vec3 px = bary / fw;
	vec3 half_px = reach * line_px * 0.5 * mix(vec3(px_scale), vec3(1.0), smoothstep(vec3(0.03), vec3(0.10), fw));
	vec3 c = vec3(1.0) - smoothstep(half_px - vec3(0.5), half_px + vec3(0.5), px);
	c *= step(vec3(0.5), reach);
	c *= mix(vec3(1.0), vec3(1.0 - smoothstep(detail_fade_start, detail_fade_end, dist)), detail);
	c *= mix(vec3(1.0), vec3(far_dim), smoothstep(vec3(0.12), vec3(0.6), fw));
	return max(c.x, max(c.y, c.z));
}
