// Cel-shaded building faces with windows that cost no geometry: a plain box becomes a
// tower block at night. Everything toon.gdshader does (banded wall in the triangle's
// packed colour or fill_color, emissive triangles, ink), plus, on faces that stand
// upright, a grid of windows: floors every floor_height metres of world height (a
// floor line at y = 0, so floors line up from building to building), a window every
// window_pitch metres along the wall. Each window is lit or dark by a hash of its
// place in the world, so the pattern does not move with the camera.
//
// Stability: nothing the grid is anchored to comes from a screen-space derivative
// (they are too noisy for that). The axis along a wall is the direction between two
// points of the face a long way apart, snapped to 7.5 degree steps; positions are world
// positions from vertex().
// Where a face is an upright rectangle (the side of a box, of a prism, of a faceted
// cylinder: one quad from top to bottom) its own edges are known exactly, and the
// windows are laid out on it: as many columns as fit between the margins, centred on
// the face, and no window that would cross its top or bottom. Any other upright face
// is simply tiled from the world origin. No windows on roofs or on any face tilted
// more than about 15 degrees from upright. Far away, where a window is no more than a
// pixel or two, the pattern fades into its average, so distant towers glow instead of
// aliasing.
shader_type spatial;
render_mode unshaded, cull_disabled;

#define TOON_WORLD
#include "toon.gdshaderinc"

uniform float floor_height = 3.4;                 // metres from floor to floor
uniform float window_pitch = 2.6;                 // metres from window to window along the wall
uniform vec2 window_size = vec2(1.5, 1.7);        // width and height of a window (metres)
uniform float sill = 0.9;                         // bottom of a window above its floor line (metres)
// keep-out: x from the vertical edges of the face, y from its top and bottom (metres)
uniform vec2 margin = vec2(0.7, 0.35);
uniform float lit_share : hint_range(0.0, 1.0) = 0.42;    // share of the windows that are lit
uniform float warm_share : hint_range(0.0, 1.0) = 0.7;    // share of the lit ones that take lit_a
uniform vec4 lit_a = vec4(1.0, 0.784, 0.471, 1.0);        // warm light (display colour)
uniform vec4 lit_b = vec4(0.624, 0.847, 1.0, 1.0);        // cool light
uniform float lit_level = 2.0;                            // emission level of a lit window (1..7)
uniform vec4 dark_color = vec4(0.045, 0.065, 0.125, 1.0); // glass of an unlit window

const float SNAP = 0.1308996939;     // 7.5 degrees: the steps the wall axis is snapped to

float window_hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

// The two edges (low, high) of a rectangular face along one axis. `runs` picks the
// barycentric whose level lines are the face's edges across that axis, `df` is how far
// this pixel is from the anchor corner in barycentrics, `here` and `anchor` are the
// coordinates of the pixel and of that corner on the axis. One edge passes through
// the corner; the size of the face is rounded to 5 cm, which makes it the same number
// at every pixel of the face.
vec2 window_span(vec3 runs, vec3 df, vec3 corner, float here, float anchor) {
	float per = dot(runs, vec3(here - anchor) / df);
	float size = floor(abs(per) * 20.0 + 0.5) * 0.05 * (per < 0.0 ? -1.0 : 1.0);
	float e0 = anchor - dot(runs, corner) * size;
	return vec2(min(e0, e0 + size), max(e0, e0 + size));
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
	float ndl = dot(n, normalize((VIEW_MATRIX * vec4(light_dir, 0.0)).xyz));
	vec3 wall = toon_tone(v_fill.rgb, ndl);

	// --- where on the wall: u along it (metres, world anchored), v = world height ---
	vec3 nw = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
	float upright = 1.0 - smoothstep(0.2, 0.3, abs(nw.y));
	vec2 tang = vec2(-nw.z, nw.x);
	tang *= inversesqrt(max(dot(tang, tang), 1e-12));
	// the direction of the wall from this pixel and a corner of the triangle; the
	// derivative normal only says which way round, and stands in next to that corner
	vec2 reach = v_world.xz - v_anchor.xz;
	vec2 dir = reach * (dot(reach, tang) < 0.0 ? -1.0 : 1.0) + tang * 0.02;
	// (48 steps to the turn; -24 and +24 are the same direction and must be the same number)
	float turn = mod(floor(atan(dir.y, dir.x) / SNAP + 0.5) + 48.0, 48.0);
	vec2 axis = vec2(cos(turn * SNAP), sin(turn * SNAP));
	float u = dot(v_world.xz, axis);
	float v = v_world.y;
	float ux = dFdx(u);
	float uy = dFdy(u);
	float vx = dFdx(v);
	float vy = dFdy(v);
	float au = abs(ux) + abs(uy);
	float av = abs(vx) + abs(vy);

	// --- is the face an upright rectangle? ---
	// One barycentric of such a triangle changes only along the wall (its level lines
	// are the vertical edges of the rectangle) and one only with height.
	float det = ux * vy - uy * vx;
	det = abs(det) > 1e-20 ? 1.0 / det : 0.0;
	vec3 b_u = (bx * vy - by * vx) * det;          // change of each barycentric per metre along the wall
	vec3 b_v = (by * ux - bx * uy) * det;          // ... and per metre of height
	vec3 runs_along = step(abs(b_v), 0.06 * abs(b_u)) * step(vec3(1e-9), abs(b_u));
	vec3 runs_up = step(abs(b_u), 0.06 * abs(b_v)) * step(vec3(1e-9), abs(b_v));
	vec3 df = v_bary - v_corner;
	df = mix(max(df, vec3(1e-4)), min(df, vec3(-1e-4)), step(df, vec3(0.0)));

	// --- the window of this pixel: lo and hi are its corners in (u, v) ---
	float keep = 1.0;
	vec2 lo = vec2(0.0, floor(v / floor_height) * floor_height + sill);
	if (runs_along.x + runs_along.y + runs_along.z > 0.5) {
		float ua = dot(v_anchor.xz, axis);
		vec2 edges = window_span(runs_along, df, v_corner, u, ua);
		float count = floor((edges.y - edges.x - 2.0 * margin.x + window_pitch - window_size.x) / window_pitch + 0.02);
		float first = 0.5 * (edges.x + edges.y - count * window_pitch);
		float column = floor((u - first) / window_pitch);
		lo.x = first + column * window_pitch + 0.5 * (window_pitch - window_size.x);
		keep = step(-0.5, column) * step(column, count - 0.5) * step(0.5 * margin.x, abs(u - ua));
	} else {
		lo.x = floor(u / window_pitch) * window_pitch + 0.5 * (window_pitch - window_size.x);
	}
	vec2 hi = lo + window_size;
	if (runs_up.x + runs_up.y + runs_up.z > 0.5) {
		vec2 edges = window_span(runs_up, df, v_corner, v, v_anchor.y);
		keep *= step(edges.x + margin.y, lo.y) * step(hi.y, edges.y - margin.y) * step(0.5 * margin.y, abs(v - v_anchor.y));
	}
	float inside = (smoothstep(lo.x - 0.5 * au, lo.x + 0.5 * au, u) - smoothstep(hi.x - 0.5 * au, hi.x + 0.5 * au, u))
			* (smoothstep(lo.y - 0.5 * av, lo.y + 0.5 * av, v) - smoothstep(hi.y - 0.5 * av, hi.y + 0.5 * av, v));

	// --- lit or dark, and in which light: by where the window is in the world ---
	// (the odd offsets keep walls and windows at round numbers of metres off the cell
	// boundaries, where the hash would flip from pixel to pixel)
	float plane = floor(dot(v_world.xz, vec2(-axis.y, axis.x)) / 7.3 + 0.37);
	vec3 cell = vec3(floor((lo.x + 0.5 * window_size.x) / window_pitch + 0.37), floor(v / floor_height), turn * 17.0 + plane);
	float lit = step(window_hash(cell), lit_share);
	float pick = window_hash(cell + vec3(31.7, 11.3, 5.1));
	float vary = window_hash(cell + vec3(7.9, 51.1, 23.7));
	vec3 light = mix(lit_b.rgb, lit_a.rgb, step(pick, warm_share)) * mix(0.72, 1.0, vary);
	// far away every window turns into the average window
	float far = smoothstep(0.3, 0.75, max(au / window_size.x, av / window_size.y));
	float cover = mix(inside * keep, window_size.x * window_size.y / (window_pitch * floor_height), far) * upright;
	lit = mix(lit, lit_share, far);
	light = mix(light, mix(lit_b.rgb, lit_a.rgb, warm_share) * 0.86, far);

	vec3 face;
	if (v_fill.a > 0.5) {
		face = toon_emit(v_fill.rgb, v_fill.a, v_phase, TIME, haze * 0.6);
	} else {
		vec3 glow_out = toon_emit(light, lit_level, v_phase + vary * 7.0, TIME, haze * 0.6);
		vec3 rest = toon_fill(mix(mix(wall, dark_color.rgb, cover * (1.0 - lit)), haze_color.rgb, haze));
		face = mix(rest, glow_out, cover * lit);
	}
	float ink = toon_ink(v_bary, bx, by, v_edge, n, dpx, dpy, VERTEX, dist, TOON_PX_SCALE);
	ALBEDO = mix(face, line_color.rgb * energy, ink * line_color.a * (1.0 - 0.85 * haze));
}
