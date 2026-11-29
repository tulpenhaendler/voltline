// VOLTLINE, Neo Taipei: the night over the city. Everything that is infinitely far
// away, drawn analytically from the view direction (no geometry), so it never depends
// on a camera far plane and is there whichever way up the road happens to be.
//   below the horizon: the city's ground, an endless flat plane at ground_level with a
//                      sparse grid of streets, fading into haze
//   on the horizon:    a ring of mountains and, in front of it, a skyline in two layers
//                      with lit windows, warning lights, a tiered tower and a mast
//   above:             the glow of the city in the haze, a cel-shaded moon, a few
//                      stars, and sky lanterns drifting up in one quarter of the sky
// All of it is worked out in linear light, and stays low: only the moon, the lanterns
// and the window dots go above the glow threshold of the environment (0.5), so what
// glows in the world stays the brightest. World frame: +X is east, -Z is north.
shader_type sky;

// the city's ground
uniform float ground_level = -0.6;               // world y of the plane
uniform float block_size = 72.0;                 // metres from street to street
uniform float street_width = 14.0;               // metres
uniform vec2 block_origin = vec2(0.0, 0.0);      // world x, z of a street crossing
uniform vec3 block_color : source_color = vec3(0.075, 0.085, 0.14);
uniform vec3 street_color : source_color = vec3(0.115, 0.125, 0.2);
uniform vec3 lane_color : source_color = vec3(0.17, 0.175, 0.25);
uniform vec3 ground_haze : source_color = vec3(0.17, 0.13, 0.25);   // what the ground fades into
uniform float ground_haze_distance = 1100.0;     // metres to 63 % haze

// the sky and the glow of the city
uniform vec3 sky_top : source_color = vec3(0.045, 0.055, 0.15);
uniform vec3 sky_low : source_color = vec3(0.13, 0.11, 0.24);
uniform vec3 glow_dir = vec3(-0.35, 0.0, -1.0);  // towards the city centre
uniform vec3 glow_low : source_color = vec3(1.0, 0.56, 0.3);      // on the horizon
uniform vec3 glow_high : source_color = vec3(0.6, 0.16, 0.5);     // above it
uniform float glow_energy = 0.28;                // the horizon over the city centre
uniform float glow_height = 0.12;                // sine of the elevation where the low colour gives way to the high one
uniform float glow_spread = 0.18;                // share of the glow on the far side
uniform float star_energy = 0.35;                // the brightest star

// the moon
uniform vec3 moon_dir = vec3(0.786103, 0.438371, 0.435744);   // towards its centre
uniform float moon_size = 0.07;                  // angular radius, radians
uniform vec3 moon_light = vec3(0.8, -0.3, 0.45); // where its light comes from, on the disc: x right, y up, z towards the viewer
uniform vec3 moon_lit : source_color = vec3(0.96, 0.92, 0.8);
uniform vec3 moon_mid : source_color = vec3(0.7, 0.72, 0.8);
uniform vec3 moon_shade : source_color = vec3(0.13, 0.15, 0.3);
uniform vec3 moon_ink : source_color = vec3(0.04, 0.05, 0.11);
uniform float moon_outline = 1.5;                // ink outline, pixels (0 = none)
uniform float moon_energy = 0.78;
uniform vec3 moon_halo_color : source_color = vec3(0.55, 0.62, 0.85);
uniform float moon_halo = 0.08;                  // at the limb

// mountains and skyline (heights are tangents of the elevation: 0.1 is 5.7 degrees)
uniform float mountain_height = 0.13;            // the highest ridge
uniform vec3 mountain_color : source_color = vec3(0.09, 0.135, 0.3);
uniform float skyline_height = 0.11;             // the tallest ordinary tower
uniform float skyline_density = 0.6;             // share of plots with a tower
uniform float skyline_plots = 104.0;             // plots round the horizon (near layer)
uniform vec3 skyline_color : source_color = vec3(0.055, 0.06, 0.12);
uniform vec3 window_warm : source_color = vec3(1.0, 0.78, 0.45);
uniform vec3 window_cool : source_color = vec3(0.55, 0.85, 1.0);
uniform float window_energy = 0.7;
uniform float window_lit = 0.2;                  // share of windows with the light on
uniform vec3 beacon_color : source_color = vec3(1.0, 0.16, 0.12);
uniform float beacon_energy = 0.5;
uniform vec3 tower_dir = vec3(0.4, 0.0, -1.0);   // towards the tiered tower
uniform float tower_height = 0.23;               // 0 = none
uniform vec3 mast_dir = vec3(-1.0, 0.0, 0.3);    // towards the mast
uniform float mast_height = 0.17;                // 0 = none

// sky lanterns
uniform int lantern_count = 10;                  // at most 32
uniform vec3 lantern_dir = vec3(0.0, 0.0, 1.0);  // middle of their quarter of the sky
uniform float lantern_spread = 0.7;              // half width of that quarter, radians
uniform vec3 lantern_color : source_color = vec3(1.0, 0.62, 0.25);
uniform float lantern_energy = 1.4;

uniform float dither = 1.0;                      // noise that hides the steps of the dark gradients (0 = off)

// Forward+ and Mobile hand a sky shader its source_color uniforms in linear light and
// take COLOR in linear light. The Compatibility renderer hands them over as written
// (sRGB) and reads COLOR as sRGB, turning it to linear light itself with a cubic. So
// that all of them draw the same picture, every colour uniform is read through lin()
// and the result leaves through encode(), the inverse of that cubic. (Measured on the
// Compatibility renderer: with these two, a linear value comes out on screen as the
// tonemapper's curve says it should.)
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec3 encode(vec3 l) {
	// solves c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878) = l, from above
	l = max(l, vec3(0.0));
	vec3 c = sqrt(l / 0.682171111);
	for (int i = 0; i < 3; i++) {
		vec3 f = c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878) - l;
		c -= f / (c * (c * 0.915918033 + 1.364342222) + 0.012522878);
	}
	return c;
}
#else
vec3 lin(vec3 c) {
	return c;
}

vec3 encode(vec3 l) {
	return l;
}
#endif

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

// Screen-space derivatives (fwidth) are only defined where every pixel of a 2 x 2
// block runs the same code. So everything a derivative is taken of is worked out for
// every sky pixel, outside any branch, at the top of sky(): the view direction, the
// ground point, the height above the horizon and the ridge lines. Nothing with a jump
// in it is ever differentiated: the azimuth has a seam (due south), so its footprint
// comes from the direction instead, and plots, towers, windows, the moon and the
// lanterns measure their edges in pixels with those footprints.

// ---------------------------------------------------------------------------
// the ground
// ---------------------------------------------------------------------------

// Where the view ray meets the ground plane: the point there in blocks, and the ray
// length t. Exact for a camera anywhere above the plane. Defined for every direction:
// a ray that looks up gets a point very far away, which nothing draws.
vec2 ground_point(vec3 d, vec3 cam, out float t) {
	float height = max(cam.y - ground_level, 0.5);
	float sink = max(-d.y, 1.0e-4);
	t = height / sink;
	return (cam.xz + d.xz * t - block_origin) / block_size;
}

// Share of [x - w/2, x + w/2] covered by stripes of width duty that start at every
// whole number: a stripe pattern seen through a pixel w wide. Far away, where a pixel
// spans many stripes, it settles on duty instead of flickering.
float stripes(float x, float w, float duty) {
	x -= floor(x);
	float a = x - 0.5 * w;
	float b = x + 0.5 * w;
	float ia = floor(a) * duty + min(fract(a), duty);
	float ib = floor(b) * duty + min(fract(b), duty);
	return (ib - ia) / w;
}

// g, t from ground_point(); fw = fwidth(g); haze = the city's light in the haze here.
vec3 ground(vec2 g, vec2 fw, float t, vec3 haze) {
	float duty = street_width / block_size;
	// streets run along both axes, centred on the whole numbers
	vec2 st = vec2(stripes(g.x + 0.5 * duty, fw.x, duty), stripes(g.y + 0.5 * duty, fw.y, duty));
	float street = 1.0 - (1.0 - st.x) * (1.0 - st.y);
	// lane ticks: a dashed centre line, left out where streets cross
	float lane = 0.5 / block_size;
	float dashes = floor(block_size / 12.0);
	float tick_x = stripes(g.y + 0.5 * lane, fw.y, lane) * stripes(g.x * dashes, fw.x * dashes, 0.4) * (1.0 - st.x);
	float tick_z = stripes(g.x + 0.5 * lane, fw.x, lane) * stripes(g.y * dashes, fw.y * dashes, 0.4) * (1.0 - st.y);
	// every block its own flat tone, while a block is still several pixels across
	float tone = mix(0.62, 1.42, hash21(floor(g)));
	tone = mix(tone, 1.0, smoothstep(0.12, 0.45, max(fw.x, fw.y)));
	vec3 col = mix(lin(block_color) * tone, lin(street_color), street);
	col = mix(col, lin(lane_color), max(tick_x, tick_z));
	float fog = 1.0 - exp(-t / ground_haze_distance);
	return mix(col, lin(ground_haze) + haze * 0.07, fog);
}

// ---------------------------------------------------------------------------
// the sky: glow, stars, moon
// ---------------------------------------------------------------------------

// How much of the city's glow a compass direction has: 1 over the city centre,
// glow_spread on the far side. dir = unit vector (x, z).
float glow_at(vec2 dir) {
	float c = dot(dir, normalize(glow_dir.xz)) * 0.5 + 0.5;
	return mix(glow_spread, 1.0, c * c * (3.0 - 2.0 * c));
}

// The glow at sine-of-elevation up: rgb = its light there (glow_low on the horizon,
// glow_high above), a = how much of the sky it takes over. Nothing of it is left
// straight up, where all compass directions meet.
vec4 glow_light(float up, float amount) {
	vec3 tint = mix(lin(glow_high), lin(glow_low), exp(-up / glow_height));
	float reach = exp(-up / (glow_height * 2.2)) * (1.0 - smoothstep(0.55, 0.95, up));
	return vec4(tint * glow_energy, amount * reach);
}

const float STAR_CELLS = 80.0;

// px = size of a pixel in radians. A star is never drawn smaller than a pixel (it
// would flicker as the camera turns); a small one is spread out and dimmed instead.
vec3 stars(vec3 d, float time, float px) {
	vec3 q = d * STAR_CELLS;
	vec3 ip = floor(q);
	float rnd = hash31(ip);
	if (rnd < 0.945) {
		return vec3(0.0);
	}
	vec3 at = vec3(hash31(ip + 11.0), hash31(ip + 23.0), hash31(ip + 37.0)) * 0.5 + 0.25;
	float dist = length(q - ip - at) / STAR_CELLS;
	float mag = (rnd - 0.945) / 0.055;                    // 0 .. 1
	float size = mix(0.0007, 0.0017, mag);
	float r = max(size, 0.7 * px);
	float core = 1.0 - smoothstep(r - 0.6 * px, r + 0.6 * px, dist);
	float twinkle = 0.8 + 0.2 * sin(time * (0.5 + 1.1 * mag) + rnd * 60.0);
	vec3 tint = mix(vec3(0.7, 0.82, 1.0), vec3(1.0, 0.84, 0.72), hash31(ip + 51.0));
	return tint * (core * (size / r) * (0.15 + 0.85 * mag * mag) * twinkle);
}

// A flat patch on the moon (a sea, a crater): everything within radius (radians on
// the ball) of the point above disc position c. n = point on the ball, fp = size of a
// pixel on the disc.
float moon_patch(vec3 n, vec2 c, float radius, float fp) {
	vec3 cn = vec3(c, sqrt(max(1.0 - dot(c, c), 0.0)));
	float v = dot(n, cn) - cos(radius);
	float slope = length(cn.xy - cn.z * n.xy / max(n.z, 0.08));
	return clamp(v / max(slope * fp, 1.0e-5) + 0.5, 0.0, 1.0);
}

// The moon: a ball in three flat tones with a hard terminator, flat darker patches
// and an ink outline. p = position on its disc (centre 0, limb 1, x right and y up as
// seen from the track), fp = size of a pixel in the same units. rgb, a = cover.
vec4 moon(vec2 p, float fp) {
	float r = length(p);
	float cover = clamp((1.0 - r) / fp + 0.5, 0.0, 1.0);
	vec3 n = vec3(p, sqrt(max(1.0 - r * r, 0.0)));
	vec3 l = normalize(moon_light);
	float ndl = dot(n, l);
	float slope = length(l.xy - l.z * n.xy / max(n.z, 0.08)) * fp;
	float day = clamp(ndl / max(slope, 1.0e-5) + 0.5, 0.0, 1.0);
	float full = clamp((ndl - 0.34) / max(slope, 1.0e-5) + 0.5, 0.0, 1.0);
	vec3 col = mix(lin(moon_shade), mix(lin(moon_mid), lin(moon_lit), full), day);
	// two seas made of overlapping rounds, and three craters
	float sea = max(max(moon_patch(n, vec2(-0.28, 0.32), 0.34, fp), moon_patch(n, vec2(0.02, 0.5), 0.24, fp)),
			moon_patch(n, vec2(-0.5, 0.08), 0.2, fp));
	sea = max(sea, max(moon_patch(n, vec2(0.3, -0.12), 0.26, fp), moon_patch(n, vec2(0.12, -0.36), 0.17, fp)));
	float crater = max(max(moon_patch(n, vec2(0.52, 0.42), 0.1, fp), moon_patch(n, vec2(-0.3, -0.52), 0.12, fp)),
			moon_patch(n, vec2(0.66, -0.3), 0.07, fp));
	col *= 1.0 - 0.36 * sea;
	col *= 1.0 - 0.5 * crater * (1.0 - sea);
	col *= moon_energy;
	float ink = clamp((r - 1.0) / fp + moon_outline, 0.0, 1.0) * step(0.01, moon_outline);
	col = mix(col, lin(moon_ink), ink);
	return vec4(col, cover);
}

// ---------------------------------------------------------------------------
// mountains
// ---------------------------------------------------------------------------

// A ridge line round the horizon: hashed heights at n evenly spaced compass points,
// joined by straight lines. u = 0 .. 1 round the horizon; the ring closes.
float polyline(float u, float n, float seed) {
	float x = u * n;
	float i = floor(x);
	float a = hash11(mod(i, n) + seed);
	float b = hash11(mod(i + 1.0, n) + seed);
	return mix(a, b, x - i);
}

// Heights (0 .. 1) of the far and the near ridge at u.
vec2 ridges(float u) {
	float swell_far = 0.62 + 0.24 * sin(u * TAU + 2.4) + 0.14 * sin(u * TAU * 3.0 + 0.7);
	float swell_near = 0.6 + 0.25 * sin(u * TAU * 2.0 + 4.1) + 0.15 * sin(u * TAU * 5.0 + 1.3);
	float far_ridge = swell_far * (0.42 + 0.38 * polyline(u, 47.0, 3.0) + 0.2 * polyline(u, 131.0, 71.0));
	float near_ridge = swell_near * (0.22 + 0.3 * polyline(u, 71.0, 131.0) + 0.12 * polyline(u, 173.0, 311.0));
	return vec2(far_ridge, near_ridge);
}

// ---------------------------------------------------------------------------
// skyline
// ---------------------------------------------------------------------------

// One layer of the skyline at x (in plots; n plots go round the horizon): the height
// of its silhouette there, 0 .. about 1.3. Every plot has a row of four low blocks,
// and most have a tower in front of them: flat-topped, stepped, slanted or with an
// aerial (spire = half width of an aerial in plots). tower = (centre in the plot,
// half width, height, id) of the plot's tower, height 0 where there is none; low =
// height of the low block at x.
float skyline_top(float x, float n, float seed, float spire, out vec4 tower, out float low) {
	float i = floor(x);
	float f = x - i;
	float id = mod(i, n) + seed;
	low = mix(0.1, 0.3, hash21(vec2(id, 10.0 + floor(f * 4.0))));
	float half_w = mix(0.12, 0.34, hash21(vec2(id, 2.0)));
	float centre = 0.5 + (hash21(vec2(id, 3.0)) - 0.5) * (0.94 - 2.0 * half_w);
	float tall = mix(0.4, 1.0, pow(hash21(vec2(id, 4.0)), 1.7));
	float style = hash21(vec2(id, 5.0));
	if (hash21(vec2(id, 1.0)) > skyline_density) {
		tall = 0.0;
	}
	tower = vec4(centre, half_w, tall, id);
	float ax = abs(f - centre);
	float top = 0.0;
	if (ax < half_w) {
		top = tall;
		// under 0.3 the roof is flat
		if (style >= 0.85) {
			top *= ax < spire ? 1.3 : (ax < half_w * 0.3 ? 1.07 : 1.0);
		} else if (style >= 0.7) {
			float side = style < 0.775 ? 1.0 : -1.0;
			top *= 1.0 + 0.07 * side * (f - centre) / half_w;
		} else if (style >= 0.52) {
			top *= ax < half_w * 0.38 ? 1.18 : (ax < half_w * 0.72 ? 1.09 : 1.0);
		} else if (style >= 0.3) {
			top *= ax < half_w * 0.6 ? 1.1 : 1.0;
		}
	}
	return max(low, top);
}

// Cover of a layer at x, height h (as a share of the layer's height): the silhouette
// averaged over the pixel (fx wide, fh high), so vertical edges are as smooth as roofs.
float skyline_cover(float x, float fx, float h, float fh, float n, float seed, out vec4 tower, out float low) {
	float spire = max(0.022, 0.6 * fx);
	vec4 unused;
	float cover = 0.0;
	for (int k = 0; k < 4; k++) {
		float top = skyline_top(x + (float(k) - 1.5) * 0.25 * fx, n, seed, spire, unused, low);
		cover += clamp((top - h) / fh + 0.5, 0.0, 1.0);
	}
	skyline_top(x, n, seed, spire, tower, low);
	return cover * 0.25;
}

// Lit windows on a face: square dots on a grid, most of them dark. p = position on
// the face in window pitches, fw = size of a pixel in pitches, cells = how many
// windows the face has each way, share = how many are lit. Returns their light.
vec3 windows(vec2 p, vec2 fw, vec2 cells, float id, float share) {
	vec2 cell = floor(p);
	if (cell.x < 0.0 || cell.y < 0.0 || cell.x >= cells.x || cell.y >= cells.y) {
		return vec3(0.0);
	}
	float r = hash31(vec3(cell, id));
	if (r > share) {
		return vec3(0.0);
	}
	vec2 q = abs(p - cell - 0.5);
	vec2 edge = min(clamp((vec2(0.3) - q) / fw + 0.5, 0.0, 1.0), min(vec2(1.0), 0.6 / fw));
	// windows much smaller than a pixel would only make noise: they fade out
	float small = 1.0 - smoothstep(0.5, 1.0, max(fw.x, fw.y));
	vec3 tint = hash31(vec3(cell, id + 31.0)) < 0.68 ? lin(window_warm) : lin(window_cool);
	return tint * (edge.x * edge.y * small * mix(0.3, 1.0, r / share));
}

// A warning light: a round dot, never smaller than a pixel. q = offset from its
// centre and radius, both in radians; px = size of a pixel.
float light_dot(vec2 q, float radius, float px) {
	float r = max(radius, 0.75 * px);
	return clamp((r - length(q)) / px + 0.5, 0.0, 1.0);
}

// Slow blinking: 0.08 .. 1, every light at its own pace.
float blink(float time, float id) {
	return 0.08 + 0.92 * smoothstep(-0.1, 0.5, sin(time * mix(0.8, 1.3, hash11(id + 7.0)) + id * 1.7));
}

const float WINDOW_PITCH = 0.0058;                    // radians from window to window

// rgb = colour, a = cover of one layer. x = position in plots (n go round), fx =
// width of a pixel in plots, h = height above the horizon, fh = height of a pixel,
// scale = height of the layer, tone = its flat colour, near = 1 for the near layer
// (brighter and larger windows, lights on the roofs), 0 for the far one.
vec4 skyline_layer(float x, float fx, float h, float fh, float n, float seed, float scale,
		vec3 tone, float near, float time) {
	vec4 tower;
	float low;
	float cover = skyline_cover(x, fx, h / scale, fh / scale, n, seed, tower, low);
	float plot = TAU / n;
	float f = x - floor(x);
	float pitch = WINDOW_PITCH * mix(0.87, 1.0, near);
	// the tower's face stands in front of the low blocks
	float face = tower.z > 0.0 ? clamp((tower.y - abs(f - tower.x)) / fx + 0.5, 0.0, 1.0) : 0.0;
	vec3 tower_lights = vec3(0.0);
	if (face > 0.0) {
		float width = 2.0 * tower.y * plot;
		vec2 cells = vec2(max(floor(width / pitch), 1.0), floor(tower.z * scale * 0.86 / pitch));
		vec2 p = vec2((f - tower.x + tower.y) * plot / width * cells.x, h / pitch);
		vec2 fw = vec2(fx * plot / width * cells.x, fh / pitch);
		float share = window_lit * mix(0.25, 1.9, hash21(vec2(tower.w, 6.0)));
		tower_lights = windows(p, fw, cells, tower.w, share);
	}
	vec3 low_lights = vec3(0.0);
	if (face < 1.0) {
		// a few lights in the low blocks, every block with its own columns
		float block = floor(f * 4.0);
		vec2 cells = vec2(max(floor(plot * 0.25 / pitch), 1.0), floor(low * scale * 0.9 / pitch));
		vec2 p = vec2((f * 4.0 - block) * cells.x, h / pitch);
		vec2 fw = vec2(fx * 4.0 * cells.x, fh / pitch);
		low_lights = windows(p, fw, cells, tower.w * 4.0 + block + 613.0, window_lit * 0.6) * 0.6;
	}
	vec3 col = tone + mix(low_lights, tower_lights, face) * (window_energy * mix(0.27, 1.0, near));
	vec4 result = vec4(col, cover);
	// a red light on the roofs of the tallest
	if (tower.z > 0.8 && near > 0.5) {
		float radius = 0.0021;
		float px = max(fx * plot, fh);
		vec4 unused;
		float unused_low;
		float roof = skyline_top(floor(x) + tower.x, n, seed, 1.0, unused, unused_low) * scale;
		vec2 q = vec2((f - tower.x) * plot, h - roof - radius);
		float on = light_dot(q, radius, px);
		result.rgb = mix(result.rgb, lin(beacon_color) * (beacon_energy * blink(time, tower.w)), on);
		result.a = max(result.a, on);
	}
	return result;
}

// Half width of the tiered tower at height y (both as shares of its height): a
// tapered base, eight tiers that each widen upwards like the eaves of a pagoda, a
// crown and a spire. Negative = nothing there.
float tiered_half_width(float y, float spire) {
	if (y < 0.0 || y > 1.0) {
		return -1.0;
	}
	if (y < 0.26) {
		return mix(0.115, 0.082, y / 0.26);
	}
	if (y < 0.82) {
		float k = (y - 0.26) / 0.07;
		return mix(0.068, 0.1, fract(k)) * mix(1.0, 0.86, floor(k) / 7.0);
	}
	if (y < 0.86) {
		return 0.05;
	}
	if (y < 0.89) {
		return 0.026;
	}
	return spire;
}

// Half width of the mast at height y: a tapered shaft, a pod, an aerial.
float mast_half_width(float y, float spire) {
	if (y < 0.0 || y > 1.0) {
		return -1.0;
	}
	if (y < 0.56) {
		return mix(0.032, 0.015, y / 0.56);
	}
	if (y < 0.6) {
		return mix(0.02, 0.062, (y - 0.56) / 0.04);
	}
	if (y < 0.66) {
		return 0.062;
	}
	if (y < 0.7) {
		return 0.036;
	}
	if (y < 0.84) {
		return 0.011;
	}
	return spire;
}

// The two landmarks. dir = compass direction of the pixel (unit x, z), h = height
// above the horizon, fa / fh = width / height of a pixel, tone = the flat colour of
// the near layer. rgb = colour, a = cover.
vec4 landmarks(vec2 dir, float h, float fa, float fh, vec3 tone, float time) {
	vec4 result = vec4(tone, 0.0);
	float px = max(fa, fh);
	if (tower_height > 0.0) {
		vec2 at = normalize(tower_dir.xz);
		float lx = atan(dir.x * at.y - dir.y * at.x, dot(dir, at));
		if (abs(lx) < tower_height * 0.2) {
			float spire = max(0.008, 0.6 * fa / tower_height);
			float cover = 0.0;
			for (int k = 0; k < 3; k++) {
				float y = (h + (float(k) - 1.0) * 0.33 * fh) / tower_height;
				cover += clamp((tiered_half_width(y, spire) * tower_height - abs(lx)) / fa + 0.5, 0.0, 1.0);
			}
			result.a = cover / 3.0;
			// windows up the middle of the tiers, a light on the spire
			vec2 cells = vec2(max(floor(tower_height * 0.116 / WINDOW_PITCH), 1.0), floor(tower_height * 0.8 / WINDOW_PITCH));
			vec2 p = vec2(lx / WINDOW_PITCH + 0.5 * cells.x, h / WINDOW_PITCH);
			result.rgb += windows(p, vec2(fa, fh) / WINDOW_PITCH, cells, 977.0, window_lit * 1.5) * window_energy;
			float on = light_dot(vec2(lx, h - tower_height - 0.002), 0.0023, px);
			result.rgb = mix(result.rgb, lin(beacon_color) * (beacon_energy * blink(time, 3.0)), on);
			result.a = max(result.a, on);
		}
	}
	if (mast_height > 0.0) {
		vec2 at = normalize(mast_dir.xz);
		float lx = atan(dir.x * at.y - dir.y * at.x, dot(dir, at));
		if (abs(lx) < mast_height * 0.2) {
			float spire = max(0.004, 0.6 * fa / mast_height);
			float cover = 0.0;
			for (int k = 0; k < 3; k++) {
				float y = (h + (float(k) - 1.0) * 0.33 * fh) / mast_height;
				cover += clamp((mast_half_width(y, spire) * mast_height - abs(lx)) / fa + 0.5, 0.0, 1.0);
			}
			cover /= 3.0;
			// a lit strip round the pod, lights on the pod and on the tip
			float strip = clamp((mast_height * 0.012 - abs(h - mast_height * 0.63)) / fh + 0.5, 0.0, 1.0)
					* clamp((mast_height * 0.05 - abs(lx)) / fa + 0.5, 0.0, 1.0);
			vec3 col = mix(tone, lin(window_warm) * (window_energy * 0.45), strip);
			float on = max(light_dot(vec2(lx, h - mast_height - 0.002), 0.0023, px),
					light_dot(vec2(lx, h - mast_height * 0.72), 0.0019, px));
			col = mix(col, lin(beacon_color) * (beacon_energy * blink(time, 5.0)), on);
			cover = max(cover, on);
			result.rgb = mix(result.rgb, col, cover);
			result.a = max(result.a, cover);
		}
	}
	return result;
}

// ---------------------------------------------------------------------------
// sky lanterns
// ---------------------------------------------------------------------------

// lantern_count warm dots that rise slowly in the quarter of the sky round
// lantern_dir, each on its own loop: lit low over the roofs, drifting up and a little
// sideways, fading out high up. px = size of a pixel in radians.
vec3 lanterns(vec3 d, float time, float px) {
	vec3 mid = normalize(vec3(lantern_dir.x, 0.0, lantern_dir.z));
	vec3 side = vec3(-mid.z, 0.0, mid.x);
	float sum = 0.0;
	int count = min(lantern_count, 32);
	for (int i = 0; i < count; i++) {
		float k = float(i) * 3.17 + 1.3;
		float depth = hash11(k + 4.0);                    // 0 far .. 1 near
		float life = fract(time * mix(0.006, 0.011, depth) + hash11(k + 2.0));
		float az = (hash11(k) * 2.0 - 1.0) * lantern_spread + (hash11(k + 6.0) - 0.5) * 0.16 * life
				+ 0.012 * sin(time * 0.23 + k * 2.4);
		float el = mix(0.035, mix(0.4, 0.62, hash11(k + 8.0)), life);
		vec3 out_dir = mid * cos(az) + side * sin(az);
		vec3 at = out_dir * cos(el) + vec3(0.0, sin(el), 0.0);
		// a lantern is a little taller than it is wide
		vec3 off = d - at;
		vec3 across = side * cos(az) - mid * sin(az);
		vec3 upward = vec3(0.0, cos(el), 0.0) - out_dir * sin(el);
		float dist = dot(d, at) > 0.0 ? length(vec2(dot(off, across), dot(off, upward) * 0.76)) : 10.0;
		float size = max(mix(0.0026, 0.0052, depth), 1.1 * px);
		float core = clamp((size - dist) / px + 0.5, 0.0, 1.0);
		float halo = exp(-dist / size) * 0.09;
		float fade = smoothstep(0.0, 0.07, life) * (1.0 - smoothstep(0.66, 1.0, life));
		float flicker = 0.88 + 0.12 * sin(time * 2.6 + k * 5.0);
		sum += (core + halo) * fade * flicker * mix(0.35, 1.0, depth);
	}
	return lin(lantern_color) * (sum * lantern_energy);
}

// ---------------------------------------------------------------------------

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col;
	if (AT_CUBEMAP_PASS) {
		// nothing in the game is lit by the sky: keep the radiance pass trivial
		col = lin(sky_top);
	} else {
		// derivative inputs first, for every pixel (see the note above ground_point())
		vec3 ddx = dFdx(d);
		vec3 ddy = dFdy(d);
		float px = max(0.5 * (length(ddx) + length(ddy)), 1.0e-5);     // radians per pixel
		float flat_len = max(length(d.xz), 1.0e-3);
		vec2 dir = d.xz / flat_len;                           // compass direction
		float h = d.y / flat_len;                             // tangent of the elevation
		float fh = max(fwidth(h), 1.0e-6);
		float fa = max((abs(dir.x * ddx.z - dir.y * ddx.x) + abs(dir.x * ddy.z - dir.y * ddy.x)) / flat_len, 1.0e-6);
		float u = atan(d.x, -d.z) / TAU + 0.5;                // round the horizon: 0.5 north, 0.75 east
		vec2 ridge = ridges(u) * mountain_height - h;
		vec2 ridge_fw = max(fwidth(ridge), vec2(1.0e-6));
		float ground_t;
		vec2 ground_g = ground_point(d, POSITION, ground_t);
		vec2 ground_fw = max(fwidth(ground_g), vec2(1.0e-5));

		float amount = glow_at(dir);
		vec4 horizon_glow = glow_light(0.0, amount);
		vec3 warm = horizon_glow.rgb * horizon_glow.a;        // the city's light on the horizon here
		// the same light in the haze in front of things: paler than the glow itself
		vec3 haze = warm * 0.45 + vec3(dot(warm, vec3(0.1)));
		float above = clamp(d.y / px + 0.5, 0.0, 1.0);        // 1 above the horizon, 0 below
		vec3 below_col = vec3(0.0);
		if (above < 1.0) {
			below_col = ground(ground_g, ground_fw, ground_t, haze);
		}
		vec3 above_col = vec3(0.0);
		if (above > 0.0) {
			float up = max(d.y, 0.0);
			vec3 sk = mix(lin(sky_low), lin(sky_top), 1.0 - exp(-up * 3.5));
			vec4 lit = glow_light(up, amount);
			sk = mix(sk, lit.rgb, lit.a);
			// stars fade out towards the glow and the horizon
			float clear = smoothstep(0.06, 0.42, d.y) * (1.0 - 0.85 * lit.a);
			sk += stars(d, TIME, px) * (star_energy * clear);
			// moon
			vec3 m = normalize(moon_dir);
			vec3 m_right = abs(m.y) < 0.999 ? normalize(cross(m, vec3(0.0, 1.0, 0.0))) : vec3(1.0, 0.0, 0.0);
			vec3 m_up = cross(m_right, m);
			float m_scale = 1.0 / sin(moon_size);
			vec2 mp = vec2(dot(d, m_right), dot(d, m_up)) * m_scale;
			float mr = dot(d, m) > 0.0 ? length(mp) : 1.0e3;
			float out_r = max(mr - 1.0, 0.0);
			sk += lin(moon_halo_color) * (moon_halo * (0.75 * exp(-out_r / 0.45) + 0.25 * exp(-out_r / 1.8)));
			if (mr < 1.0 + 2.0 * px * m_scale) {
				vec4 mo = moon(mp, px * m_scale);
				sk = mix(sk, mo.rgb, mo.a);
			}
			// mountains: flat tones, the farther the paler, lifted by the city's light.
			// Only near the horizon: straight up, h and its footprint both run away.
			if (h < mountain_height * 1.05 + 0.01) {
				vec2 mc = clamp(ridge / ridge_fw + 0.5, 0.0, 1.0);
				vec3 rock = lin(mountain_color);
				sk = mix(sk, rock + haze, mc.x);
				sk = mix(sk, rock * 0.42 + haze * 0.32, mc.y);
			}
			// lanterns, far beyond the skyline
			vec3 l_mid = normalize(vec3(lantern_dir.x, 0.0, lantern_dir.z));
			if (d.y < 0.72 && dot(dir, l_mid.xz) > cos(min(lantern_spread + 0.25, PI))) {
				sk += lanterns(d, TIME, px);
			}
			// skyline: the far layer paler and lower, the near one darker and taller
			if (h < max(max(skyline_height * 1.45, tower_height), mast_height) + 0.02) {
				float n_near = floor(skyline_plots + 0.5);
				float n_far = floor(skyline_plots * 1.6 + 0.5);
				float downtown = mix(0.62, 1.0, amount);          // taller towards the city centre
				vec3 dark = lin(skyline_color);
				vec3 far_tone = dark * 0.8 + haze * 0.09;
				vec3 near_tone = dark * 0.4 + haze * 0.012;
				vec4 far_layer = skyline_layer(u * n_far + 0.37, fa / TAU * n_far, h, fh, n_far, 400.0,
						skyline_height * 0.62 * downtown, far_tone, 0.0, TIME);
				sk = mix(sk, far_layer.rgb, far_layer.a);
				vec4 near_layer = skyline_layer(u * n_near, fa / TAU * n_near, h, fh, n_near, 0.0,
						skyline_height * downtown, near_tone, 1.0, TIME);
				sk = mix(sk, near_layer.rgb, near_layer.a);
				vec4 marks = landmarks(dir, h, fa, fh, near_tone, TIME);
				sk = mix(sk, marks.rgb, marks.a);
			}
			above_col = sk;
		}
		col = mix(below_col, above_col, above);
		// a little noise, fixed to the screen and half a step of an 8-bit picture
		// either way, so the dark gradients do not band
		float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
		col += grain * dither * 0.0086 * pow(max(col, vec3(1.0e-4)), vec3(0.545));
	}
	COLOR = encode(col);
}
