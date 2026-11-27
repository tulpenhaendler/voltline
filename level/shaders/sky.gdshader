// VOLTLINE sky: everything that is infinitely far away, drawn analytically so it
// never depends on a camera far plane.
//   below the horizon: the grid sea, an endless rolling wireframe plane at sea_level
//   at the horizon:    a glowing haze line (the reference that shows the world roll)
//   above:             stars and a huge ringed wireframe planet
shader_type sky;

uniform float sea_level = -150.0;
uniform float sea_cell = 50.0;                 // metres between grid lines
uniform vec3 sea_color : source_color = vec3(0.16, 0.16, 1.0);
uniform vec3 sea_major_color : source_color = vec3(0.55, 0.28, 1.0);
uniform float sea_energy = 0.95;
uniform float wave_height = 13.0;              // metres, crest above mean
uniform vec3 sky_top : source_color = vec3(0.02, 0.004, 0.05);
uniform vec3 sky_low : source_color = vec3(0.07, 0.012, 0.13);
uniform vec3 haze_color : source_color = vec3(1.0, 0.17, 0.78);
uniform vec3 planet_dir = vec3(-0.42, 0.26, -1.0);       // towards the planet centre
uniform vec3 planet_axis = vec3(0.34, 0.9, 0.27);        // spin axis / ring normal
uniform float planet_size = 0.30;              // angular radius, radians
uniform vec3 planet_color : source_color = vec3(1.0, 0.42, 0.2);
uniform vec3 planet_shade : source_color = vec3(0.75, 0.1, 0.5);
uniform vec3 ring_color : source_color = vec3(1.0, 0.82, 0.4);
uniform float planet_energy = 1.25;
uniform float star_energy = 1.6;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float swell(vec2 p, float time) {
	float a = sin(dot(p, vec2(0.0105, 0.0061)) + time * 0.42);
	float b = sin(dot(p, vec2(-0.0047, 0.0122)) - time * 0.31 + 1.7);
	float c = sin(dot(p, vec2(0.0210, -0.0170)) + time * 0.66);
	return a * 0.55 + b * 0.35 + c * 0.10;
}

// one family of grid lines: g in cells -> coverage. px = line half-width in pixels.
vec2 grid_lines(vec2 g, vec2 fw, float px) {
	vec2 a = abs(fract(g - 0.5) - 0.5) / fw;
	vec2 l = vec2(1.0) - smoothstep(vec2(px - 0.5), vec2(px + 0.5), a);
	// once a cell is only a couple of pixels the lines merge into an even glow
	return l * (vec2(1.0) - smoothstep(vec2(0.18), vec2(0.5), fw));
}

// Screen-space derivatives (fwidth) are only defined where every pixel of a 2 x 2
// block runs the same code. So everything a derivative is taken of is worked out for
// every sky pixel, outside any branch (sea_point(), planet_point(), and the fwidth()
// calls in sky()), and the branches only use the results. Otherwise the pixels along
// the horizon, the planet's limb and the ring edges get whatever the driver makes of it.

// Where the view ray meets the rolling sea: the grid coordinate there (in cells), the
// ray length t and the swell w. Defined for every direction: a ray that looks up gets
// a point very far away, which nothing draws.
vec2 sea_point(vec3 d, vec3 cam, float time, out float t, out float w) {
	float height = max(cam.y - sea_level, 4.0);
	float sink = max(-d.y, 1.0e-4);
	t = height / sink;
	vec2 p = cam.xz + d.xz * t;
	// swells: step along the ray to where the rolling surface really is
	float amp = wave_height * exp(-t / 3500.0);
	w = swell(p, time);
	t -= w * amp / max(sink, 0.07);
	p = cam.xz + d.xz * t;
	w = swell(p, time);
	return p / sea_cell;
}

// g, t, w from sea_point(); fw = fwidth(g).
vec3 sea(vec2 g, vec2 fw, float t, float w) {
	vec2 fine = grid_lines(g, fw, 0.8);
	vec2 major = grid_lines(g / 5.0, fw / 5.0, 1.1);
	float crest = 0.5 + 0.5 * w;                          // 0 trough .. 1 crest
	float lit = mix(0.35, 1.25, crest * crest);
	float far = exp(-t / 2600.0);
	vec3 col = sea_color * max(fine.x, fine.y) * lit;
	col = max(col, sea_major_color * max(major.x, major.y) * (0.6 + 0.6 * crest));
	// a little light in the water itself, so the swells show between the lines
	col += sea_color * 0.035 * crest * crest;
	return col * sea_energy * far;
}

vec3 stars(vec3 d, float time) {
	vec3 q = d * 150.0;
	vec3 ip = floor(q);
	vec3 fp = fract(q);
	float rnd = hash31(ip);
	if (rnd < 0.9) {
		return vec3(0.0);
	}
	vec3 at = vec3(hash31(ip + 11.0), hash31(ip + 23.0), hash31(ip + 37.0)) * 0.6 + 0.2;
	float dist = length(fp - at);
	float mag = (rnd - 0.9) * 10.0;                       // 0 .. 1
	float core = 1.0 - smoothstep(0.03 + 0.05 * mag, 0.13 + 0.07 * mag, dist);
	float twinkle = 0.8 + 0.2 * sin(time * (1.5 + 4.0 * mag) + rnd * 60.0);
	vec3 tint = mix(vec3(0.7, 0.85, 1.0), vec3(1.0, 0.75, 0.9), hash31(ip + 51.0));
	return tint * core * (0.25 + 1.0 * mag * mag) * twinkle;
}

const float PLANET_LINES = 12.0 / 3.14159265;         // a line every 15 degrees

// The planet and its ring along a view ray, for every direction (the planet's radius
// is 1). lines = (latitude, longitude, limb distance, ring radius), each scaled so that
// its line pattern has period 1 (limb: plain distance); the caller takes fwidth() of it.
// n = point on the planet (the ray's closest point, where it misses), t_body / t_ring =
// ray lengths to the body (1e9 = missed) and to the ring plane (negative = behind).
vec4 planet_point(vec3 d, float time, out vec3 n, out float t_body, out float t_ring) {
	vec3 c = normalize(planet_dir);
	vec3 axis = normalize(planet_axis);
	float dist_c = 1.0 / sin(planet_size);
	vec3 centre = c * dist_c;
	float b = dot(d, centre);
	float disc = b * b - (dist_c * dist_c - 1.0);
	float rim = sqrt(max(disc, 0.0));
	bool hit = disc > 0.0 && b > 0.0;
	t_body = hit ? b - rim : 1.0e9;
	n = d * (b - rim) - centre;
	vec3 e1 = normalize(cross(axis, vec3(0.2, 0.1, 1.0)));
	vec3 e2 = cross(axis, e1);
	float spin = time * 0.025;
	float lat = asin(clamp(dot(n, axis), -1.0, 1.0));
	float nx = dot(n, e1);
	float ny = dot(n, e2);
	float lon = atan(ny * cos(spin) + nx * sin(spin), nx * cos(spin) - ny * sin(spin));
	// ring: flat annulus in the equatorial plane
	float denom = dot(d, axis);
	float safe = abs(denom) > 1.0e-4 ? denom : 1.0e-4;
	t_ring = abs(denom) > 1.0e-4 ? dot(centre, axis) / safe : -1.0;
	float r = length(d * (dot(centre, axis) / safe) - centre);
	return vec4(lat * PLANET_LINES, lon * PLANET_LINES, rim, r * 9.0);
}

// rgb = light, a = 1 where the planet or its ring covers the sky.
// lines, n, t_body, t_ring from planet_point(); fw = fwidth(lines).
vec4 planet(vec4 lines, vec4 fw, vec3 n, float t_body, float t_ring) {
	vec3 col = vec3(0.0);
	float cover = 0.0;
	vec3 sun = normalize(vec3(0.55, 0.45, 0.7));
	if (t_body < 1.0e8) {
		float lat = lines.x / PLANET_LINES;
		float la = abs(fract(lines.x - 0.5) - 0.5) / max(fw.x, 1.0e-4);
		float lo = abs(fract(lines.y - 0.5) - 0.5) / max(fw.y, 1.0e-4);
		float grid = 1.0 - smoothstep(0.5, 1.5, min(la, lo));
		// the poles are a tangle of meridians: let them fade out there
		grid *= 1.0 - smoothstep(1.2, 1.45, abs(lat));
		float limb = 1.0 - smoothstep(0.6, 1.8, lines.z / max(fw.z, 1.0e-4));
		float day = smoothstep(-0.25, 0.65, dot(n, sun));
		vec3 body = mix(planet_shade * 0.5, planet_color, day);
		col = body * (max(grid * mix(0.3, 1.0, day), limb) * planet_energy + 0.035 * day);
		cover = 1.0;
	}
	if (t_ring > 0.0 && t_ring < t_body) {
		float r = lines.w / 9.0;
		if (r > 1.45 && r < 2.45) {
			float rl = abs(fract(lines.w - 0.5) - 0.5) / max(fw.w, 1.0e-4);
			float line = 1.0 - smoothstep(0.5, 1.5, rl);
			// a wide dark gap, like Cassini's
			line *= 1.0 - smoothstep(1.86, 1.9, r) * (1.0 - smoothstep(2.0, 2.04, r));
			col = mix(col, ring_color * planet_energy, line);
			cover = max(cover, line);
		}
	}
	return vec4(col, cover);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col;
	if (AT_CUBEMAP_PASS) {
		// nothing in the game is lit by the sky: keep the radiance pass trivial
		col = sky_top;
	} else {
		float low = exp(-abs(d.y) * 5.0);
		col = mix(sky_top, sky_low, low);
		// derivative inputs first, for every pixel (see sea_point())
		float sea_t;
		float sea_w;
		vec2 sea_g = sea_point(d, POSITION, TIME, sea_t, sea_w);
		vec2 sea_fw = max(fwidth(sea_g), vec2(1.0e-5));
		vec3 planet_n;
		float t_body;
		float t_ring;
		vec4 planet_lines = planet_point(d, TIME, planet_n, t_body, t_ring);
		vec4 planet_fw = fwidth(planet_lines);
		if (d.y < 0.0) {
			col = mix(col, sky_low * 0.6, 0.5) + sea(sea_g, sea_fw, sea_t, sea_w);
		} else {
			vec4 pl = planet(planet_lines, planet_fw, planet_n, t_body, t_ring);
			vec3 st = stars(d, TIME) * star_energy * smoothstep(0.01, 0.12, d.y);
			col += st * (1.0 - pl.a);
			col = mix(col, pl.rgb, pl.a);
		}
		// horizon: a soft band and a hard bright line
		float band = exp(-abs(d.y) * 16.0);
		float line = exp(-abs(d.y) * 140.0);
		col += haze_color * (band * 0.16 + line * 0.75);
	}
	COLOR = col;
}
