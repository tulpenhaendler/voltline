# VOLTLINE — design & architecture contract

Neon-wireframe anti-gravity kart racer for **Godot 4.7.2** (GDScript, Forward+; Metal on
the Mac it is built on, Vulkan on the Windows handheld it ships to, see §10).
Two levels: **Coilspire Circuit**, a power-grid in orbit, pure wireframe (§7), and **Neo
Taipei**, a cel-shaded night city whose road forks in the night market (§12 to §15).
6 karts (1 player + 5 AI), 3 laps.

This file is the source of truth for conventions, file ownership, public APIs, tuning
numbers and test recipes. If code must deviate from an API written here, the code's
owner updates this file (see "Ownership") or reports the deviation.

---

## 1. The three pillars

1. **Track gravity.** Gravity always pulls toward the road surface, wherever it points.
   Karts drive loops, corkscrews, the outside of a tower, and upside-down stretches.
   A kart on the road is glued to it (it can sit still upside down). Karts only leave
   the road over **gaps** (jumps) or by sliding off an edge that has **no rail**.
2. **Drift boost, 3 stages.** Press drift while steering to slide (a toggle for the
   player: nothing is held); a charge builds and
   passes three stages — **SPARK** (cyan), **SURGE** (yellow), **PLASMA** (magenta).
   The second press fires a boost whose strength and length depend on the stage reached.
3. **Overdrive.** A meter (0–100 %) charged only by **batteries** on the track:
   **Cell** (small, green) = **+15 %**, **Power Cell** (large, gold) = **+30 %**.
   At 100 % the driver can unleash Overdrive: a long, much stronger boost that drains
   the meter. Large cells sit on risky lines.

Art direction: glowing wireframe on near-black, generated in code; on Neo Taipei the
solid things are cel-shaded (§14) and the wire language is kept for what glows and for
what the player steers by. No imported assets of any kind (no textures, models, fonts or
audio files).

---

## 2. Rules for every contributor

- Godot binary: `/Applications/Godot.app/Contents/MacOS/Godot` (4.7.2 stable). Never open the editor GUI.
- GDScript only, static typing wherever practical, **tabs** for indentation.
- Build node trees **in code**. The only `.tscn` files are `main.tscn` and tiny test
  scenes, each just a root node with a script (see recipe in §10).
- **No autoloads.** Only the foundation and integration owners edit `project.godot`.
- Karts, pickups and pads do **not** use the physics engine (no bodies, areas or
  raycasts). All of it is analytic math in track coordinates (§4, §5).
- Simulation code lives in explicit `tick(dt)` methods that tests can call directly in
  a loop with a fixed `dt = 1.0 / 120.0`. `tick` must not read the `Input` singleton,
  wall-clock time or unseeded randomness. `_physics_process` just calls `tick`.
- The physics rate is 120 Hz (`physics/common/physics_ticks_per_second=120`).
- The run log must be clean: no errors and no warnings from project scripts.
- Units: metres, seconds, radians internally (degrees only in builder/authoring APIs).

### Godot 4.7 pitfalls

- A script with `class_name` is only visible to other scripts after the class cache is
  refreshed: run `--headless --import` (§10) after adding or renaming one.
- `var x := some_dictionary[key]` fails type inference (Variant). Write the type.
- Packed arrays are **shared references** between script variables (verified in 4.7.2):
  `var b := a` and passing one to a function both alias the same array, so a callee
  that appends changes the caller's. Use `duplicate()` for a private copy. Only
  engine properties (`mesh.surface_get_arrays()`, `curve.points` ...) hand out copies.
- `look_at` / `Basis.looking_at` error when the direction is zero or parallel to `up`.
- Nodes must be inside the tree before reading `global_transform`. Tests add nodes under `root`.
- Meshes whose vertices move in a vertex shader need `custom_aabb`, or they get culled.
- A `Node` created in a headless test and neither added to the tree nor `free()`d
  prints leak `ERROR:` / `WARNING:` lines at exit, which `tools/test.sh` counts as a
  failure. Free what you create (`TrackDebug.ribbon()`, `Wire.instance()` ...).
- A script error inside a test's `_initialize()` aborts it before `quit()`, so the
  process would idle forever; `tools/test.sh` notices the `SCRIPT ERROR` and kills it.
- `Vector3` components are 32-bit floats: compare values that went through one with a
  tolerance (≥ 1e-3 for an `s` in metres). `"%e"` is not a valid format specifier.

---

## 3. Conventions

- **Track frame** at arc position `s`: unit vectors `fwd` (direction of travel),
  `up` (surface normal, the side karts drive on) and `right = fwd.cross(up)`.
  As a transform: `Basis(right, up, -fwd)`, origin on the centre line (Godot: −Z is forward).
- **Track coordinates** `(s, x, h)`: `s` = arc length along the centre line in
  `[0, length)`, increasing in race direction; `x` = lateral offset, **+x = right**;
  `h` = height above the road along `up`. World position = `pos + right*x + up*h`.
- `s = 0` is the start/finish line.
- **Steering**: `steer ∈ [-1, 1]`, **+1 = right**. Drift direction: `-1` left, `+1` right.
- **Builder angles** (degrees): yaw `+` = turn **left**; pitch `+` = nose **up**
  (valley / inside of a loop), `−` = nose down (crest / outside wrap); twist `+` =
  roll **right** (clockwise seen from behind).

### Palette (HDR emission; multiply by 2–4 for glow)

| Use | Colour |
|---|---|
| Background / fill | `#05010d` near-black indigo |
| Road grid | `#18e0ff` cyan |
| Rails | `#ff2bd6` magenta |
| Boost pad chevrons | `#c8ff2b` lime |
| Start line, UI text | `#f2f6ff` |
| Cell (small battery, +15 %) | `#5dff6a` green |
| Power Cell (large battery, +30 %) | `#ffb428` gold |
| Overdrive | `#b98cff` violet → white |
| Drift SPARK / SURGE / PLASMA | `#3df2ff` / `#ffe94a` / `#ff4df0` |
| Karts | player `#7df9ff`; AI `#ff4d6d`, `#ffd23f`, `#7dff5a`, `#ff8c2b`, `#c77dff` |

Racers: the player is **VOLT**; AI are **OHM, FARAD, JOULE, HERTZ, GAUSS**.

---

## 4. Files and ownership

```
project.godot            foundation, later integration
main.tscn, main.gd       foundation writes a placeholder track viewer; integration replaces it
DESIGN.md                this file
README.md                integration
tools/test.sh            foundation (runs --import, then every tests/test_*.gd headless)
tools/export.sh, export.ps1  release builds per target (windows, windows-arm64, linux, linux-arm64, macos, all; presets in export_presets.cfg)
tools/export_windows.sh  the Windows x86_64 build (calls export.sh windows)
.github/workflows/       ci.yml (the test suite on every push to main and every pull request),
                         release.yml (a `v*` tag or a manual run: tests, builds and smoke-tests every platform, publishes a GitHub Release)
core/                    foundation
  track_path.gd            class_name TrackPath
  track_builder.gd         class_name TrackBuilder
  wire.gd                  class_name Wire            (wireframe mesh + material kit)
  shaders/wire.gdshader, wire_see_through.gdshader, wire.gdshaderinc
  track_fork.gd            class_name TrackFork       (a road that splits and rejoins; §12)
  track_debug.gd           class_name TrackDebug      (plain ribbon mesh for tests)
  demo_track.gd            class_name DemoTrack       (small test circuit with every feature)
  demo_fork.gd             class_name DemoFork        (small test circuit with a fork)
  game_settings.gd         class_name GameSettings    (the player's settings and their file; integration, §11)
  game_window.gd           class_name GameWindow      (fullscreen and which screen; integration, §11)
  stereo_rig.gd            class_name StereoRig       (side-by-side picture for 3D glasses; §11)
level/                   level owner
  level.gd                 class_name Level           (a level by id: data, then its dresser, then batteries)
  level_catalog.gd         class_name LevelCatalog    (the levels there are; §13)
  coilspire_layout.gd      Coilspire's lap: turtle program, marks, placements
  track_mesher.gd, scenery.gd, sky.gd, battery.gd, shaders/      Coilspire's road, scenery and sky; the battery model
  level_mat.gd             class_name LevelMat        (the level materials; the toon materials and the Taipei palette, §14)
  wire_buf.gd, toon_buf.gd class_name WireBuf, ToonBuf (triangle buffers in the wire format; ToonBuf adds a colour per triangle)
  stroke_font.gd           class_name StrokeFont      (lettering as strokes: Latin, digits, arrows, signage characters; §14)
  taipei/                  Neo Taipei (§15)
    taipei_layout.gd         class_name TaipeiLayout    (both laps of the fork, features, placements, hints)
    taipei_dresser.gd        class_name TaipeiDresser   (sky, street, pieces: what LevelCatalog names as the dresser)
    taipei_kit.gd            class_name TaipeiKit       (placing things by the road; the driving corridor)
    taipei_sky.gd            class_name TaipeiSky       (night sky, moon, far skyline and the city ground: one sky shader)
    taipei_<piece>.gd        the pieces: street, temple, garden, market, landmarks, city (each `static build(level) -> Node3D`)
  tools/layout_report.gd, taipei_report.gd            (design tools with --solve, not tests)
kart/                    kart owner
  kart.gd                  class_name Kart
  kart_tuning.gd           class_name KartTuning      (all numbers in §6)
  kart_model.gd, kart_fx.gd, chase_camera.gd (class_name ChaseCamera)
  player_driver.gd         class_name PlayerDriver
  ai_driver.gd             class_name AIDriver
  game_input.gd            class_name GameInput
  tools/drift_curves.gd, drift_corners.gd             (headless tuning tools for the drift, not tests)
ui/                      ui+audio owner
  hud.gd                   class_name Hud
  settings_menu.gd         class_name SettingsMenu    (the settings menu's rows, selection and texts; integration, §11)
audio/                   ui+audio owner
  audio_director.gd        class_name AudioDirector
race/                    integration
  race_manager.gd          class_name RaceManager     (flow, laps, ranks, pads, kart-kart bumps)
  battery_field.gd         class_name BatteryField    (pickups, 6 s respawn)
  race_roster.gd           class_name RaceRoster      (the six racers: skill, pace, appetite, rest)
  script_driver.gd         class_name ScriptDriver    (scripted player for tests and demos)
  frame_meter.gd           class_name FrameMeter      (frame-time report)
  tools/calibrate.gd, solo_probe.gd                   (headless tuning tools, not tests)
tests/
  test_<module>_<name>.gd  headless, auto-discovered by tools/test.sh
  shot_<module>_<name>.tscn/.gd   windowed screenshot scenes (never run by test.sh)
  kart_fuzz_lib.gd, shot_ui_fakes.gd   helpers shared by tests (preloaded, no class_name)
```

Module prefixes for tests: `core`, `level`, `kart`, `ui`, `race`.

---

## 5. Core API (foundation) — as built

### TrackPath (`core/track_path.gd`, RefCounted) — immutable sampled closed track

```gdscript
var ds: float                      # sample spacing (≈1.0 m, exactly length / count)
var count: int                     # samples; closed: index count wraps to 0
var length: float
var closed: bool                   # true for every real track; false only for build(false) test strips
var pos: PackedVector3Array        # centre line
var fwd: PackedVector3Array        # unit
var up: PackedVector3Array         # unit
var right: PackedVector3Array      # unit, = fwd.cross(up)
var half_width: PackedFloat32Array
var surface: PackedByteArray       # 1 = road, 0 = gap (no road: jump)
var wall_l: PackedByteArray        # 1 = solid rail on the left edge
var wall_r: PackedByteArray
var curv_yaw: PackedFloat32Array   # 1/m, + = bends left
var curv_pitch: PackedFloat32Array # 1/m, + = concave (valley / inside loop)
var curv_twist: PackedFloat32Array # rad/m, + = road rolls right (twist and bank changes)
var marks: Dictionary              # String -> s
var build_report: Dictionary       # see TrackBuilder.build

func wrap_s(s: float) -> float                      # [0, length)
func s_diff(a: float, b: float) -> float            # signed shortest a - b, in (-length/2, length/2]
func index_at(s: float) -> int                      # i with i*ds <= s < (i+1)*ds
func frame_at(s: float) -> Transform3D              # interpolated, orthonormal: Basis(right, up, -fwd)
func pos_at(s: float) -> Vector3                    # also up_at, fwd_at, right_at
func half_width_at(s: float) -> float
func has_surface(s: float) -> bool
func has_wall(s: float, side: int) -> bool          # side -1 left, +1 right
func rail_out_at(s: float, side: int) -> float      # metres the rail stands outside the road edge (flare); rail_out(i, side) per sample
func curv_yaw_at(s: float) -> float                 # also curv_pitch_at, curv_twist_at
func to_world(s: float, x: float, h: float) -> Vector3
func project(p: Vector3, s_hint: float) -> Vector3  # -> Vector3(s, x, h); local search near s_hint
func project_global(p: Vector3) -> Vector3          # brute force; for initial placement only
func section_of(s: float) -> String                 # name of the last mark at or before s
func sorted_marks() -> Array[Dictionary]            # [{name, s}] in lap order
func gaps() -> Array[Dictionary]                    # [{s0, s1}]: no road for s0 <= s < s1
func validate() -> PackedStringArray                # human-readable problems; empty = ok
func clearance_report(min_gap: float, skip_s: float) -> Array  # [{s_a, s_b, distance}], one per cluster
```

- Every `*_at(s)` accepts any `s` (negative, beyond `length`): it wraps.
- **Flags are per interval.** `surface[i]`, `wall_l[i]`, `wall_r[i]` describe the road
  between sample `i` and `i + 1`; `has_surface(s)` / `has_wall(s)` read interval
  `floor(s / ds)`. A mesh that emits one quad per interval agrees exactly with the
  queries. Flag boundaries land within half a sample of where they were authored.
  Wall flags are always 0 inside a gap (no road, no rail).
- **Rail flare.** A rail that begins after an edge without one (a gap, an open
  stretch) starts `RAIL_FLARE_OUT` (1.45 m) outside the road edge and swings in over
  `RAIL_FLARE_LENGTH` (12 m), like the flared end of a crash barrier. The rail is at
  `|x| = half_width_at(s) + rail_out_at(s, side)`; karts and the fence mesh both use it.
- `pos_at` is a cubic through the samples (smooth, at most a few mm off the straight
  chord between samples); `frame_at` blends `fwd` / `up` and re-orthonormalises.
- `project` is the exact inverse of `to_world` (same interpolated frame): a curvature-
  aware Newton search from `s_hint`, at most 6 m per iteration and 16 iterations, so
  it stays on the part of the track the hint is on. Feed it the previous `s` every
  tick. It also works for points off the road, in the air and over gaps. The result
  is a `Vector3`, so `s` is 32-bit: good to about 0.1 mm, compare with a tolerance.
- `clearance_report` measures centre line to centre line; `skip_s` is how far apart
  along the lap two points must be before they count as "different parts".
- `validate` checks orthonormal frames, `up` turning ≤ 6°/m, radius ≥ 10 m, uniform
  spacing, half-width steps, the closing connector (radius ≥ 25 m, length ≤ 400 m,
  untwist rate) and that the program begins and ends with a straight.

### TrackBuilder (`core/track_builder.gd`) — turtle that lays track

A moving frame is advanced in 0.25 m steps; segments set constant yaw / pitch / twist
rates. Bank is an overlay tilt of the road about `fwd` that does not bend the path.
Rates are smoothed where segments join so there are no kinks.

```gdscript
var smoothing: float = 12.0        # rate-smoothing window (m)
var bank_smoothing: float = 24.0   # bank ease-in/out window (m)

func _init(start: Transform3D = Transform3D.IDENTITY, ds: float = 1.0, half_width: float = 8.0)
func straight(length: float) -> TrackBuilder
func turn(angle_deg: float, radius: float, bank_deg: float = 0.0) -> TrackBuilder   # bank > 0 = banked INTO the turn
func pitch(angle_deg: float, radius: float) -> TrackBuilder
func twist(angle_deg: float, length: float) -> TrackBuilder
func segment(length: float, yaw_deg := 0.0, pitch_deg := 0.0, twist_deg := 0.0,
		shift_right := 0.0, shift_up := 0.0) -> TrackBuilder    # general; shifts are total sideways creep (helix)
func loop(radius: float, shift_right: float) -> TrackBuilder    # full vertical loop, offset sideways so exit clears entry
func width(half_width: float, blend: float = 20.0) -> TrackBuilder
func walls(left: bool, right: bool) -> TrackBuilder
func surface(on: bool) -> TrackBuilder                          # false = gap until switched back on
func mark(name: String) -> TrackBuilder                         # names the section starting here
func bank(roll_deg: float) -> TrackBuilder                      # persistent overlay roll, + = roll right; 0 = off
func cursor() -> float                                          # turtle metres laid so far
func build(close: bool = true) -> TrackPath
```

Semantics that matter when authoring:

- **Angles**: yaw `+` left, pitch `+` nose up, twist `+` roll right. Each segment's
  total angle and shift are preserved exactly; smoothing only spreads them, so the
  curvature of a segment starts `smoothing/2` before it and ends `smoothing/2` after
  it, and a segment shorter than `smoothing` never reaches its nominal radius.
- **`twist` really rolls the turtle.** After `twist(90)` a `turn` bends in a vertical
  plane and a `pitch` bends sideways: that is how the road wraps a tower. Bank
  (`turn(..., bank_deg)` or `bank()`) is only a visual/physical tilt of the surface;
  later segments are unaffected by it.
- **Shift** creeps the path along the turtle's own right / up axes. With pitch it
  offsets a loop sideways; with yaw, `shift_up` makes a climbing helix. Lengths are
  turtle lengths: the road of a shifted segment is `sqrt(length² + shift²)` long.
- **`surface(false)`**, `walls` and `width` apply to everything laid after the call,
  so split a segment where a flag should change.
- **Marks** are exact in `s`. `"start"` becomes `s = 0`; a mark laid before `"start"`
  ends up near the end of the lap.
- **Begin and end the program with a straight** of at least `smoothing/2` metres, and
  end it 20–200 m short of the start, pointing at it. `build(true)` then adds a
  smooth connector (zero curvature at both ends; position, direction and up all
  match; leftover roll is spread along it; width blends back to the starting width;
  it gets the wall flags of the last segment). A program that already ends within
  5 cm of its start gets no connector; the last millimetres are spread over the lap.
- `build(false)` returns an open strip (`closed = false`, `s` clamps instead of
  wrapping, marks are plain distances). Meant for unit tests.

`build_report`: `closed`, `raw_length`, `length`, `count`, `ds`, `closure_distance`,
`closure_offset` (Vector3 right / up / forward: where the start is, seen from the end
of the program, in the start frame — the numbers to tune a layout with),
`closure_angle_deg`, `connector_length`, `connector_min_radius`,
`twist_correction_deg`, `connector_s0`, `connector_s1`, `min_radius`, `min_radius_s`,
`max_up_step_deg` (per metre), `max_up_step_s`, `ends_straight`, `gaps` (`[{s0, s1}]`).

### Wire (`core/wire.gd`) — wireframe look

Static helpers. Lines are drawn in the fragment shader from per-triangle edge codes,
so they are anti-aliased and the same width at any distance, with an opaque dark fill
by default (hidden-line look) and HDR emission so the glow picks them up. `line_px`
(1.6) is the width on a 720-line picture; on a taller one the lines of geometry that is
big on screen scale up with it (x1.5 at 1080p), so the picture keeps its weight on a
dense screen. Triangles a few pixels across keep the plain width.

```gdscript
static func material(line: Color, energy := 3.0, fill := Color(0.02, 0.004, 0.05), line_px := 1.6, see_through := false) -> ShaderMaterial
static func from_mesh(mesh: Mesh, crease_deg := 15.0) -> ArrayMesh      # any triangle mesh -> feature-edge wire mesh
static func from_polys(polys: Array) -> ArrayMesh                       # Array of PackedVector3Array convex polygons, each outlined
static func from_tris(verts: PackedVector3Array, flags: PackedByteArray) -> ArrayMesh   # 3 verts + 1 flag byte per triangle
static func arrays_from_tris(verts: PackedVector3Array, flags: PackedByteArray) -> Array   # surface arrays, for multi-surface meshes
static func merged(parts: Array) -> ArrayMesh                           # [[mesh, Transform3D], ...] -> one surface, one draw call
static func box(size: Vector3) -> ArrayMesh
static func cylinder(radius: float, height: float, sides := 12, caps := true) -> ArrayMesh
static func cone(radius: float, height: float, sides := 12) -> ArrayMesh
static func frustum(radius_bottom: float, radius_top: float, height: float, sides := 12, caps := true) -> ArrayMesh
static func sphere(radius: float, rings := 6, segments := 12) -> ArrayMesh
static func torus(ring_radius: float, tube_radius: float, ring_segments := 24, tube_sides := 8) -> ArrayMesh
static func prism(profile: PackedVector2Array, depth: float) -> ArrayMesh   # XY outline (may be concave) extruded along Z
static func grid(size_x: float, size_z: float, cells_x: int, cells_z: int) -> ArrayMesh
static func polyline(points: PackedVector3Array, closed := false) -> ArrayMesh   # PRIMITIVE_LINES, for arcs / lightning
static func circle(radius: float, sides := 32) -> ArrayMesh             # line circle in the XZ plane
static func instance(mesh: Mesh, mat: Material) -> MeshInstance3D
static func basic_environment() -> WorldEnvironment                     # dark + glow, for tests and screenshots
```

- Primitives are centred on the origin with +Y as their axis.
- `from_tris` flag bits: `Wire.EDGE_AB | EDGE_BC | EDGE_CA` choose which edges get a
  line; `Wire.DETAIL_AB | DETAIL_BC | DETAIL_CA` additionally mark a line as detail:
  it fades out between the material's `detail_fade_start` (70 m) and
  `detail_fade_end` (160 m). Use detail for dense grid lines so far road does not
  turn into a shimmering solid.
- A line is drawn inside each triangle that flags it. Flag a line from **both**
  triangles that share the edge (as `from_polys` does for neighbouring polygons);
  an edge only one triangle draws is treated as an open border and drawn at double
  reach, but it vanishes when that one face is hidden or ends in a thin corner.
- Vertex format: `COLOR.rgb` barycentric, `UV.xy` + `UV2.x` edge codes. Normals and
  tangents are not written. Three vertices per triangle, nothing shared.
- Shaders: `core/shaders/wire.gdshader` (hidden-line) and
  `core/shaders/wire_see_through.gdshader` (lines only, additive, no depth write),
  both including `wire.gdshaderinc`. Parameters: `line_color`, `energy`, `fill_color`,
  `line_px`, `detail_fade_start`, `detail_fade_end`, `far_dim` (dims lines on
  triangles a few pixels small; 1 = off), `back_dim` (see-through only: brightness of
  faces pointing away, default 0.3). Both are unshaded and two-sided.
- One material = one line colour. For several colours use several meshes or surfaces.

### TrackDebug, DemoTrack

`TrackDebug.ribbon(track, grid_step := 4) -> MeshInstance3D` draws a plain wire ribbon
(cyan road with a dashed centre line and a cross line every `grid_step` samples,
magenta see-through rails where the wall flags are set, gaps left open) so other
modules can see a track before the real mesher exists. The node is not in the tree
yet: add it, or `free()` it.

`DemoTrack.build() -> TrackPath` is a 897 m closed circuit containing every feature.
Marks in lap order (`track.marks[name]` is the `s` where the feature begins):
`start` (straight, rails, level) · `loop` (radius 18 m, exit 22 m to the right) ·
`corkscrew` (360° roll over 96 m) · `ramp` · `gap` (12 m, on a crest) · `landing` ·
`wrap` (convex, −180° pitch, radius 20 m) · `inverted` (50 m upside down under the
upper deck) · `untwist` (180° roll over 56 m) · `norail` (70 m, no rails, half-width
5 m) · `turn_right` (90°, radius 30 m, banked 22°) · `climb` (270° left helix, radius
30 m, +40 m, banked 18°) · `home`. Constants: `DemoTrack.LOOP_RADIUS`, `WRAP_RADIUS`,
`GAP_LENGTH`, `NARROW_HALF_WIDTH`.

---

## 6. Kart (kart owner)

### Model

State lives in track coordinates plus a world-space heading. Per tick:

1. Read the track frame at `s`; `U = up`.
2. Re-project the heading onto the tangent plane: `fwd = (fwd - U * fwd.dot(U)).normalized()`.
   This alone carries the heading through loops, twists and banks.
3. **Grounded:** steer by rotating `fwd` about `U`; split velocity into the part along
   the direction of travel and the part across it; engine / brake / drag act on the
   first; grip bleeds the second. The direction of travel is the nose, or in a drift
   the nose turned outward by the slide angle (see "Drift"). No velocity along `U`.
   **Airborne:** `vel += -U * gravity * dt`, a little air steering.
4. Move, then `track.project(pos, s)` → `(s, x, h)`.
5. Rails: a rail holds a kart that is **inside** it: where `|x| > half_width +
   rail_out - radius`, clamp `x`, bounce the lateral velocity (damped), scrub some
   speed, nudge the heading along the rail. A kart that is already off the road where a
   rail begins (it flew wide over a gap, slid off an open edge) is on the far side of
   it: nothing pulls it back, it has no road under it and falls. A kart is never moved
   sideways by more than its own motion in a tick: the flare (§5) steers the outer
   metre of the road in, and a kart that meets a rail's plain end coming the wrong way
   is eased in at 8 m/s.
6. Ground: road exists under the kart if `has_surface(s)` and `|x| <= half_width + margin`.
   Grounded and road exists → `h = 0` (glued). Grounded and no road → airborne.
   Airborne, road exists, moving down, `-1.5 < h <= 0` → land.
7. Fell (`h < -14`, airborne > 3 s, or more than 14 m out to the side of the road) →
   respawn: 6 m past the far edge of the gap it fell into, whichever way it went in;
   off an edge, ~6 m before where it left; centred, stopped, ~1.2 s penalty. The
   respawn button does the same, and within 3 m of a lip it also puts the kart past
   the gap. A respawn never looks more than 80 m ahead.
8. `progress += track.s_diff(s_new, s_old)`.

Invariant: surface curvature costs no speed. A lap through a loop at full throttle is
exactly as fast as the same distance on a flat straight. Steering turns the heading,
not the velocity; grip then pulls the velocity round.

### Drift (as built)

A drift shapes the **path**; it is not a grip effect. One state carries it, the **slide
angle**: the nose against the direction of travel, about the road's up vector (so it
works the same on loops, twists, banked and upside-down road).

1. **Press** (rising edge, on the road, controls live, not reversing): a **hop** of
   `hop_time`. The direction of travel is frozen. The first tick with `|steer| >=
   drift_steer_min` locks the side; from then on the stick is ignored and the nose
   swings to that side at `hop_yaw_scale` x the normal steering rate (no further than
   the full slide angle). No charge. A press in the air waits for touchdown.
2. **Landing:** button still held, a side locked and `speed >= drift_min_speed x top
   speed` → the drift starts (`drift_dir` set, `drift_started`). Otherwise it was just a
   hop: nothing more happens until the next press, and what the nose gained unwinds.
3. **Slide angle:** from the small angle that is there at the landing it EASES to
   `drift_slide_target`: every second it closes `drift_slide_ease` of what is missing
   (`KartTuning.drift_slide_growth()`; never faster than `drift_slide_rate`, never
   faster than the nose itself is turning, so the path never swings outward). The kart
   lands almost straight and goes sideways over the next second. Direction
   of travel = nose turned outward by the angle, followed at `drift_follow` per second.
4. **The arc:** nose yaw = `drift_dir x drift_yaw x (1 + bonus) x share`, the share
   running from `drift_out_share` (stick fully out) to 1 (fully in). It never reaches
   zero: a drift cannot go straight. `bonus` starts at `drift_entry_bonus x min(1,
   speed / top speed)` and fades at `drift_bonus_decay` per second; it is NEGATIVE, so
   the drift starts at about the rate of plain steering and tightens over the first second. Speed does not
   scale the rate, and a drift costs no speed. Charge and stages run from the landing.
5. **Release / cancel:** letting go pays the boost of the stage reached. Speed under
   `drift_cancel_speed` (0.55), any touch of a rail (`wall_drift_cancel` 0) or a knock
   of `bump_drift_cancel` m/s from another kart ends the drift with no boost. The kart
   reads `in_drift` as "held"; `PlayerDriver.drift_toggle` turns the player's presses
   into that hold (press: on, next press: off, off by itself when the kart ends it). The nose does not move; the slide
   angle unwinds at `drift_slide_unwind` under normal steering, so the path comes round
   to the nose. A new hop may start while it unwinds (chained drifts, either side).

Invariant: the direction of travel never jumps (respawn excepted). Where something
else turns the kart's motion (a rail's bounce, a landing after air steering) the
slide angle is read off the kart again and carries on from there.

What to turn in `KartTuning` (each has a comment saying which way):
**eases in sooner or later** `drift_slide_ease`, `drift_entry_bonus` (negative = gentle
start), `drift_bonus_decay` (and `hop_yaw_scale` for the angle at the landing) ·
**turns tighter or wider** `drift_yaw` (all drifts), `drift_out_share` (the widest) · **more or less sideways** `drift_slide_target`
(on screen also `ChaseCamera.velocity_weight`) · **how soon the stages come**
`drift_thresholds`. `kart/tools/drift_curves.gd` prints what a change does to the path;
`tests/test_kart_drift_feel.gd` holds the targets the shape was built to.

### Tuning (`KartTuning`; starting values, tune for feel, but the marked ones are fixed)

| | |
|---|---|
| Top speed | 40 m/s; reverse 12 m/s |
| 0 → 90 % top speed | ≈ 3 s |
| Gravity (airborne) | 38 m/s² along −up |
| Collision radius | 1.1 m |
| Steering | ≈ 1.7 rad/s at low speed → ≈ 1.0 rad/s at top speed |
| Drift | hop 0.22 s (nose turns about 6°), then the slide angle eases to 32° (4 per second of what is missing: 21° a quarter of a second after the landing, set after about 1.1 s) while the turn rate rises from 60 % to 100 % of the steady rate (half-life 0.22 s): path 0° at 0.43 s, 34° at 1.0 s, 90° at 1.6 s, never outward. Needs speed > 55 % top at the landing, and ends unpaid below it. Nose yaw 1.6 rad/s × 1.0 / 0.6 / 0.2 for stick in / neutral / out, Unwind after release 0.84 rad/s (0.65 s). The computer drivers take one drift per bend |
| Drift stages **(fixed: exactly 3)** | charge thresholds 0.9 / 1.3 / 2.0 s of drift at neutral steer (×1.4 faster steering in, ×0.7 steering out), counted from the landing. As measured on Coilspire (`kart/tools/drift_corners.gd hand=1`), driven by hand: AC Wave bends allow 0.2–0.8 (the two short ones) and 0.9–1.35 (the two long ones), the hairpin and the Undercurrent 2.4–2.9, the Capacitor Curve 2.8–3.2; the computer drivers get 2.0–2.4 out of the three long corners. So SPARK takes a real drift of about a second (a chain of short drifts down a straight must not pay), SURGE half a long corner, PLASMA the hairpin and the two long sweepers only |
| Drift boost | SPARK ×1.25 for 0.7 s · SURGE ×1.30 for 1.3 s · PLASMA ×1.36 for 2.0 s |
| Boost pad | ×1.30 for 1.0 s |
| Rocket start | throttle pressed ≤ 0.45 s before GO: ×1.25 for 0.6 s (worth about two grid slots) |
| Battery **(fixed)** | Cell +0.15, Power Cell +0.30, meter clamps at 1.0 |
| Overdrive **(fixed: needs a full meter)** | +0.55 top speed on top of any other boost, ×2 acceleration, drains full → empty in 5 s; cells collected while active add to the meter |

Drift and pad boosts do not stack with each other (strongest wins, timers refresh);
Overdrive stacks on top. When a boost ends, speed eases down, it does not snap.

### Public API (`class_name Kart extends Node3D`)

```gdscript
# setup
func setup(track: TrackPath, s0: float, x0: float) -> void
var auto_tick := true            # RaceManager sets false and calls tick itself
func tick(dt: float) -> void
var tuning: KartTuning
var kart_color: Color
var display_name: String
var is_player: bool

# inputs, written each tick by a driver
var in_throttle: float           # 0..1
var in_brake: float              # 0..1 (brakes, then reverses)
var in_steer: float              # -1..1, + = right
var in_drift: bool               # held
var in_overdrive: bool           # held; kart acts on the rising edge
var control_locked: bool         # true during countdown: kart ignores driving inputs

# state, read by HUD / race / camera / audio
var s: float; var x: float; var h: float
var speed: float                 # signed speed along the direction of travel, m/s
var top_speed: float             # current unboosted top speed
var grounded: bool
var drift_dir: int               # 0 = not drifting (set when the hop lands)
var drift_stage: int             # 0..3
var drift_level: float           # continuous 0..3 (1.4 = stage 1, 40 % of the way to 2)
var boost_time: float            # seconds of drift/pad boost left
var boost_factor: float          # current total top-speed multiplier (1.0 = none)
var overdrive_charge: float      # 0..1
var overdrive_active: bool
var progress: float              # metres since the start line, monotonic when driving forward
var lap: int                     # 1-based current lap (0 before first crossing the line)
var lap_times: Array[float]
var rank: int                    # 1-based, written by RaceManager
var finished: bool
var finish_time: float
var respawning: bool

func add_battery(kind: int) -> void          # 0 = Cell (+15 %), 1 = Power Cell (+30 %)
func apply_pad_boost() -> void
func bump(world_impulse: Vector3) -> void    # kart-kart contact
func respawn() -> void                       # manual reset

signal drift_started(dir: int)
signal drift_stage_changed(stage: int)
signal boost_started(kind: StringName, stage: int)   # &"drift" (stage 1..3), &"pad", &"start"
signal battery_collected(kind: int, charge: float)
signal overdrive_ready
signal overdrive_started
signal overdrive_ended
signal wall_hit(strength: float)
signal jumped
signal landed(impact: float)
signal fell_off
signal respawned
```

Drivers: `PlayerDriver.new(kart)` and `AIDriver.new(kart, track, skill)` each expose
`update(dt)` which writes the kart's `in_*` fields; `AIDriver` is deterministic for a
given seed and also has `set_pickups(list)` (battery `{s, x}` it may steer toward).
`GameInput.ensure_actions()` registers the input map in code:

| Action | Keys | Gamepad |
|---|---|---|
| `accelerate` | W, Up | RT (analog) |
| `brake` | S, Down | LT, B |
| `steer_left` / `steer_right` | A / D, Left / Right | left stick |
| `drift` | Space, Left Shift | A |
| `overdrive` | E, Right Shift | X, LB |
| `respawn` | R | Back |
| `pause` | Esc, P | Start |
| `mute` / `fullscreen` | M / F | — |

Pad events answer from any controller slot. `main.gd` adds the menu actions: `confirm`
(Enter; A, Start), `restart` (Backspace; Y) and `quit_to_title` (Q; Back). **The game is
fully playable and quittable with a pad alone:** A or Start starts and races again,
Start pauses and resumes, in the pause menu Y restarts and Back returns to the title,
Back on the title quits (not in its first 0.6 s). `PlayerDriver` follows a stick at
once (40 /s) and winds keys and the D-pad on (6.5 /s). The player's kart rumbles on
boosts, Overdrive, rail hits, landings and batteries (a human on a pad, racing, only).

As built, beyond the list above (see the header comments of each file):

- `Kart`: `visuals_enabled` (false = simulation only), `driver`, `pos`, `vel`,
  `heading`, `up_dir`, `slip`, `race_clock`, `boost_kind`, `boost_stage`,
  `apply_start_boost()`, `is_overdrive_full()`, signals `drift_ended(stage)` and
  `lap_completed(lap, lap_time)`. Heading and velocity are carried along the road by
  parallel transport; gravity grows with height above 2.5 m; rails are infinitely tall.
  For the drift: `drift_phase` (`Kart.PHASE_NONE / PHASE_HOP / PHASE_DRIFT /
  PHASE_UNWIND`), `slide_angle` (rad, + = nose right of the path), `hop_dir`,
  `hop_left` (s), `drift_bonus`, `travel_dir()`. `KartTuning.drift_rate(into, bonus)`,
  `drift_stick_for(rate, bonus)` and `drift_entry_time(speed)` are the stick ↔ turn
  rate mapping and the press-to-turn-in time, for drivers.
- `AIDriver.new(kart, track, skill, seed)`: `set_pickups(list)` (reads `s`, `x`,
  `available`), `set_rivals(karts)`, `analyse()` after changing knobs, or `prepare()`,
  which only analyses when something the analysis reads has changed. `reset(seed)`
  puts a driver back exactly as new (knobs, random numbers, memory) and keeps the
  analysis (8 ms). The speed plan is cached per track sample. Knobs set from
  skill: `throttle_cap`, `corner_margin`, `drift_margin`, `line_width`, `edge_safety`,
  `open_caution`, `wobble`, `lane_bias`, `drift_min_angle`, `drift_max_stage`,
  `battery_reach`, `drift_greed` (hangs on to a drift when the next stage is close and
  the road still bends), `drift_rest` (seconds between drifts: lesser drivers do not
  chain them). Others: `drift_curv`, `drift_need`, `drift_exit`, `drift_lead`,
  `drift_unwind_share`, `use_overdrive`. It presses the drift button `drift_entry_time`
  before the bend with the stick over, sets the stick to the turn rate its line asks
  for, lets go at the end of the bend or early enough before the road bends the other
  way, and bails out of a drift that is carrying it into the inside rail. On Coilspire
  a `line_width` of about 0.7 is both faster and cleaner through the AC Wave than the
  skill default (see `RaceRoster`).

`ChaseCamera` follows a kart using the **kart's up vector** (never world up), eases
position and rotation, widens FOV with boost, and leans a little into drifts. It looks
mostly along the direction of travel (`velocity_weight`), so a drifting kart is seen
angled into the turn (about 35–50° off the view axis); lean and sideways shift follow
the slide angle. Nothing in it switches on a drift state, so nothing snaps.

Kart look: an original low wedge kart with four chunky wheels, a robot driver with a
visor and antenna, and a visible battery pack at the rear that fills with the Overdrive
charge. The model points where the nose points; it hops for exactly `hop_time` on a
drift press. Sparks at the rear wheels in the stage colour from the landing on, exhaust
flame on boost, electric arcs and a trail in Overdrive.

---

## 7. Level (level owner)

```gdscript
class_name Level extends Node3D
var track: TrackPath
var batteries: Array[Dictionary]     # {s, x, h, kind}   kind 0 = Cell, 1 = Power Cell
var battery_nodes: Array[Node3D]     # same order; each has set_available(on: bool)
var boost_pads: Array[Dictionary]    # {s0, s1, x, half_width}
var grid_slots: Array[Dictionary]    # {s, x}, pole position first, 8 slots behind the line
var sections: Array[Dictionary]      # {name, s0, s1}
static func make_track() -> TrackPath       # data only, no nodes (headless tests, AI tuning)
static func make_placements(track: TrackPath) -> Dictionary   # batteries, boost_pads, grid_slots, sections
func build() -> void                        # road, rails, pads, batteries, scenery, sky, environment, lights
```

As built: the dictionaries also carry `where` (batteries, pads: the section mark) and
`mark` (sections); `Level` adds `features` / `make_features()` (set-piece name → `s`),
`make_hints(track)` (no-rail stretches, gaps, corners), `battery_position(i)`, and its
own `WorldEnvironment` (do not add another). The lap is 2233.2 m with 18 Cells, 5 Power
Cells and 7 pads; section marks are `start`, `capacitor_curve`, `ac_wave`,
`loop_dynamo`, `coilspire`, `spark_gap`, `flux_corkscrew`, `undercurrent`, `live_wire`,
`reactor_ring`, `final_discharge`. Three of the Power Cells are on risky lines (against
the rail round the tower, on the open edge of Live Wire, deep in the hairpin apex); the
two the brief puts on set pieces (top of the loop, mid-air over the gap) are on the
middle of the road. MultiMeshes with a pulse phase also carry white instance colours
(the OpenGL fallback renderer needs them: the wire shaders read `COLOR`).

### Coilspire Circuit — brief

A circuit floating high above a rolling wireframe "grid sea", built around the
**Coilspire**, a colossal wireframe coil tower. Lap length 1900–2400 m, road half-width
8 m by default. The lap, in order (adjust numbers freely, keep every beat):

1. **Grid Straight** — wide start straight with the start gantry; `s = 0` on it.
2. **Capacitor Curve** — long banked sweeper past capacitor banks; cells on the inside line.
3. **AC Wave** — S-bends, cells on alternating apexes.
4. **Loop Dynamo** — boost pad into a vertical loop through a giant stator ring; a Power Cell at the top.
5. **Coilspire** — the road rolls 90° and wraps around the outside of the tower for more than a full turn, then rolls back.
6. **Spark Gap** — boosted ramp, a real gap with arcs jumping across it, a Power Cell in mid-air.
7. **Flux Corkscrew** — a 360° barrel roll through a tunnel of rings.
8. **Undercurrent** — the road twists 180° and runs upside down beneath a circuit-board island, then twists back.
9. **Live Wire** — narrow, no rails, cells along the edges and a Power Cell on the very edge.
10. **Reactor Ring** — fast descent through rings with boost pads.
11. **Final Discharge** — wide banked hairpin made for a full three-stage drift onto the straight.

Constraints: centre-line turn radius ≥ 26 m, loop radius ≥ 16 m, a 360° twist takes
≥ 90 m; far-apart parts of the track keep ≥ 14 m clear of each other; the last 80 m
before the line and the first 100 m after it are straight; every gap is clearable at
top speed without a boost and karts that miss respawn past it; closing connector
< 250 m with radius ≥ 40 m. Rails everywhere except where the brief says otherwise.
Batteries per lap: 14–20 Cells and 4–6 Power Cells. Boost pads: 5–8.

Scenery sells the gravity trick: a strong horizon (grid sea below, a huge wireframe
sun/planet, stars) so the player sees the world roll when the road does.

---

## 8. Race (integration owner) — as built

```gdscript
class_name RaceManager extends Node
enum State { TITLE, COUNTDOWN, RACING, FINISHED }
var state: State
var countdown: float             # seconds until GO (3 → 0; starts at 4.2: a 1.2 s lead-in)
var race_time: float             # the player's clock: stops when the player finishes
var total_laps: int = 3
var track: TrackPath
var karts: Array                 # all Kart nodes, in grid order (rivals fastest first, player last)
var player: Kart
var paused: bool                 # tick() does nothing while true
func tick(dt: float) -> void
signal state_changed(state: int)
signal countdown_beat(n: int)    # 3, 2, 1, 0 = GO
signal lap_completed(kart, lap: int, lap_time: float)     # lap = the lap just finished (1-based)
signal kart_finished(kart, place: int)
signal section_entered(name: String)      # player only, display name, on the first `section_laps` laps

# additions
func setup(track, placements: Dictionary, battery_nodes := []) -> void   # Level.make_placements(track)
func spawn_field(parent: Node = null, visuals := true) -> void           # the six karts of RaceRoster
func add_kart(kart: Kart, def: Dictionary) -> void                       # {name, skill, pace, appetite, rest, knobs, is_player}
func set_player_driver(driver: RefCounted) -> void                       # PlayerDriver, ScriptDriver ...
func start_attract() -> void     # TITLE: everyone on AI, no end
func start_race() -> void        # grid, controls locked, COUNTDOWN
func results() -> Array          # rows for Hud.show_results(); time -1 while still racing
func driver_of(kart) -> RefCounted; func ai_of(kart) -> AIDriver; func stats_of(kart) -> Dictionary
func replace_ai(kart, ai: AIDriver, appetite := 1.0) -> void             # tools and tests
var clock: float                 # seconds since GO, runs until everyone is home
var race_seed: int = 1           # same seed and inputs → the identical race
var player_autopilot: bool       # the player's kart stays on its AIDriver
var auto_tick: bool = true       # _physics_process calls tick()
var field: BatteryField; var boost_pads; var grid_slots; var sections
var finish_order: Array; var everyone_finished: bool; var section_laps: int = 1
signal battery_taken(kart, index, kind); signal battery_respawned(index)
signal pad_hit(kart, index); signal karts_bumped(a, b, strength); signal all_finished
```

- **Order of a tick:** countdown / clocks → for each kart in grid order its driver's
  `update(dt)` then `Kart.tick(dt)` → bumps → batteries → pads → finishes → ranks →
  section. Ranking is by `progress`; finished karts keep their place.
- **Drivers:** every kart has an `AIDriver`, kept from start to start and put back with
  `reset(seed)`, so a restart replays exactly and costs no track analysis. The race
  clock counts the tick on which the karts are released, as their own lap clocks do:
  lap times add up to the finish time. The player's kart is driven by the driver from `set_player_driver()` during
  COUNTDOWN and RACING, and by its AIDriver in TITLE, after its finish, and whenever
  `player_autopilot` is set. A finished kart eases off (throttle cap 0.8, no drifting,
  no Overdrive).
- **Finish:** a kart finishes when `progress >= total_laps * track.length`;
  `finish_time` is `clock` on that tick. The state goes to FINISHED when the player
  finishes; the others keep racing until `everyone_finished`.
- **Batteries** (`BatteryField`): a kart takes a battery when the battery's `s` lies in
  the stretch it covered this tick ± 1.6 m, within 1.9 m (Cell) / 2.1 m (Power Cell)
  sideways and 1.8 m in height of the kart's body. Taken batteries return after exactly
  6 s; the level's nodes are told through `set_available()`.
- **Computer karts and batteries:** batteries are shared, so each computer kart only
  goes for, and only takes, a share of them, drawn afresh every lap (`appetite`), and
  leaves them all alone for a while after an Overdrive of its own (`rest`). This keeps
  the kart in front from stripping the lap for everyone behind it and sets how often
  each computer kart fires Overdrive. The player's kart always takes what it touches.
- **Boost pads:** a grounded kart inside a pad's `s` range and within its half-width
  + 0.6 m gets `apply_pad_boost()` once per pass.
- **Bumps:** karts are 2.9 × 1.95 m ellipses in the road plane; touching karts exchange
  velocity along the contact normal (restitution 0.25) and are pushed apart.
- **Field** (`RaceRoster`, tuned with `race/tools/calibrate.gd`): OHM 0.90 skill / pace
  1.00, FARAD 0.78 / 0.99, JOULE 0.64 / 0.975, HERTZ 0.50 / 0.955, GAUSS 0.36 / 0.93.
  Typical laps 50–52 s (OHM) to 58–61 s (GAUSS); a clean lap without drifting or
  Overdrive is about 56 s, with both about 45–48 s.

`main.gd` builds `World` (Level, RaceManager with the karts, ChaseCamera; pausable)
plus `Hud` and `AudioDirector`, wires them with `hud.auto_wire()` and
`audio.auto_wire(race, player)`, and runs the flow: title (attract race, effects
silenced) → Enter → countdown → race → results 2.8 s after the player's finish → Enter.
Pause pauses the tree and sets `race.paused`. It also keeps the prompts on the device
used last (`pad_mode`, `_apply_prompts()`; a pad that is connected or connects before
any key press counts), pauses a race when the game loses the focus, raises the HUD's
WRONG WAY notice after a second of driving back up the lap, and names the drift button
in a banner on the first bend of lap 1. An exported build opens fullscreen unless the
settings say otherwise. It also owns the settings, the settings menu and the stereo rig
(§11).

---

## 9. UI and audio (ui+audio owner)

`Hud` and `AudioDirector` are **duck-typed**: they never name `Kart` or `RaceManager`
as types, they only read the properties listed in §6 and §8, so they can be built and
tested against plain fake objects.

```gdscript
class_name Hud extends CanvasLayer
func bind(race, player_kart, track: TrackPath) -> void
func show_title(on: bool) -> void
func show_results(rows: Array) -> void      # [{place, name, time, best_lap, is_player, color}]
func hide_results() -> void
func show_pause(on: bool) -> void
func flash_banner(text: String, color := Color.WHITE) -> void     # "FINAL LAP", section names
func popup_charge(kind: int) -> void                              # "+15 %" / "+30 %"
func show_settings(on: bool) -> void        # the settings card (§11); it takes the place of the title / pause card under it
func set_settings(rows: Array, selected: int, hint: PackedStringArray) -> void   # [{label, value, enabled, arrows}]
```

HUD (vector-drawn, same neon language as the world): speed in km/h, lap `2/3`,
position `1st / 6`, race time and best lap, the **Overdrive gauge** (a battery with
segments and a percentage, pulsing "OVERDRIVE READY" with the key when full, draining
while active), the **drift meter** (three pips in the stage colours and a charge arc),
boost timer, minimap with every kart, countdown, results table, title card with controls.

As built for the handheld (7 inch, 1080p, pad only): the texts `title_prompt`,
`results_prompt`, `pause_prompt`, `overdrive_key`, `drift_key`, `respawn_key`,
`settings_key` and the flags `pad_mode` and `drift_hold` (the drift button is held, not
tapped: the title card's drift panel words it so) are set by the game for the device in
use and the settings; in pad mode the title card's controls table shows only pad
buttons, as key caps. Banners live in the top strip
between the position and lap plates (never over the road ahead); the RESPAWNING notice
is at the bottom centre; `wrong_way` shows the WRONG WAY notice with the respawn
button. Small labels are 20 units or more. The gauges are painted in parts (one
CanvasItem each) and a part is repainted only when what it shows has changed
(`HudLayer.refresh()`), the title card keeps a still layer, and the big lettering is
rasterised once per window size behind the title: about 0.7 ms of script work per
frame in a race instead of 2.1, and no 10 ms frame when the countdown digits appear.

```gdscript
class_name AudioDirector extends Node
func play(sfx: StringName, volume := 1.0, pitch := 1.0) -> void
func set_engine(speed01: float, boost01: float, on: bool) -> void
func start_music() -> void
func stop_music() -> void
func set_muted(on: bool) -> void
```

As built, both also offer one-call wiring by signal name, which is what `main.gd`
uses: `Hud.auto_wire()` (battery popups, section / lap / FINAL LAP / FINISH banners; it
raises OVERDRIVE READY by itself) and `AudioDirector.auto_wire(race, player_kart)`
(every kart and race signal to its effect; the engine tone follows the kart and is off
in TITLE and while paused). `Hud.advance(dt)` and `AudioDirector.shutdown()` /
`quit_game()` exist for tests and a clean exit. With the Dummy audio driver the
director runs dry (`play_count` still counts).

All sound is synthesised at start-up into `AudioStreamWAV` buffers (no audio files);
start-up cost under ~1 s on the main thread. Effects: `countdown`, `go`, `cell`,
`power_cell`, `drift_1`, `drift_2`, `drift_3`, `boost`, `pad`, `overdrive_ready`,
`overdrive_start`, `overdrive_end`, `wall`, `land`, `fall`, `respawn`, `lap`,
`final_lap`, `finish`, plus a looping engine tone and a short looping music track.

---

## 10. Build and test recipes (verified on this machine)

```sh
GODOT=/Applications/Godot.app/Contents/MacOS/Godot

# refresh the class_name cache (after adding/renaming a class_name script)
$GODOT --headless --path "$PROJ" --import

# headless test: a script that `extends SceneTree`, does its work in _initialize(),
# prints "TEST <name>: PASS" or "TEST <name>: FAIL <why>" and calls quit(0 or 1)
$GODOT --headless --path "$PROJ" --script res://tests/test_core_track.gd

# everything (also: tools/test.sh <project_dir> to test a private copy, and
# tools/test.sh <project_dir> <text> to run only tests whose file name contains <text>)
tools/test.sh

# windowed screenshot (real Metal renderer). The window opens on the user's screen:
# keep runs short (< 15 s), always auto-quit, always mute, use these flags.
SHOT_DIR=/abs/dir $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1280x720 --position 60,60 res://tests/shot_level_tour.tscn
# in the scene script, after letting some frames render:
#   get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT_DIR") + "/name.png")
#   get_tree().quit()

# the real game, toured: three parts of about 12 s each (SHOT_PART=lap | boosts | finish)
VOLTLINE_AUTOPILOT=1 SHOT_PART=lap SHOT_DIR=/abs/dir $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1280x720 --position 60,60 res://tests/shot_race_tour.tscn

# the same as a handheld shows it: 1920x1080, pad prompts, pad events (parts in the script's header)
SHOT_PART=pad_title SHOT_DIR=/abs/dir $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1920x1080 --position 40,40 res://tests/shot_race_handheld.tscn

# the settings menu: title and pause cards with their prompt, the settings card with 3D off / FULL / over the
# pause menu (SHOT_PAD=0 for the keyboard prompts; the window itself is not touched)
SHOT_PART=settings SHOT_DIR=/abs/dir $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1920x1080 --position 60,60 res://tests/shot_race_handheld.tscn

# what a frame costs the main thread (script work per frame, simulation tick, long frames)
PERF_SECONDS=10 $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1920x1080 --position 40,40 res://tests/shot_race_perf.tscn

# release builds: GitHub Actions makes them (.github/workflows/release.yml: push a tag v1.2.3, or
# run "Release Binaries" by hand; an empty tag is a dry run that only uploads the artifacts).
# Locally: tools/export.sh <windows|windows-arm64|linux|linux-arm64|macos|all> with GODOT set
# and the 4.7.2 export templates installed for the OS (Linux: ~/.local/share/godot/export_templates/4.7.2.stable/,
# Mac: ~/Library/Application Support/Godot/export_templates/4.7.2.stable/). Outputs land in build/,
# which git ignores: nothing built is committed.
tools/export.sh windows

# the real game for 12 s, then the frame-time report and a clean exit
VOLTLINE_QUIT_AFTER=12 $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1280x720 --position 60,60

# design tool: whole races headless, with a stand-in for a kind of human player
$GODOT --headless --path "$PROJ" --script res://race/tools/calibrate.gd -- human=casual seed=1 runs=3

# drift tuning: nose and path tick by tick on a flat plane (stick in / neutral / out,
# held and released), with a summary of the numbers the drift is tuned by; tune.<name>=
# tries a KartTuning value without editing the file, camera=1 adds the chase camera
$GODOT --headless --path "$PROJ" --script res://kart/tools/drift_curves.gd -- out=/abs/curves.json tune.drift_yaw=1.8

# drift tuning: how long a drift each corner of Coilspire allows, and the stages it pays
# (long=1: thresholds out of reach, every drift held as long as the road bends;
# hand=1: also every corner on its own with a human's inputs, pressed early and late)
$GODOT --headless --path "$PROJ" --script res://kart/tools/drift_corners.gd -- skill=1.0 laps=3 hand=1

# one drift in the real game as a burst of frames 1/30 s apart (hop, slide building,
# steady, release); SHOT_CORNER=hairpin | capacitor | undercurrent
SHOT_DIR=/abs/dir $GODOT --path "$PROJ" --audio-driver Dummy --resolution 1280x720 --position 60,60 res://tests/shot_kart_drift.tscn
```

Environment switches read by `main.gd` (normal play sets none): `VOLTLINE_AUTOPILOT=1`
(player's kart on its AIDriver), `VOLTLINE_AUTOSTART=1` (skip the title),
`VOLTLINE_QUIT_AFTER=<s>` (print `FrameMeter.report()` and quit), `VOLTLINE_VSYNC=0`
(vsync off, so the frame time is the cost of a frame and not the display's interval).
`VOLTLINE_LEVEL=<id or index>` starts on that level (`neo_taipei`, `1`; an unknown one
starts on the first) whatever the settings say.
`Performance.TIME_PROCESS` is the longest step of the last second, not an average.
`FrameMeter` times frames with the clock: near the physics rate the engine snaps the
delta of `_process` to whole physics steps. `VOLTLINE_WINDOWED=1` keeps an exported
build in a window.

**Automated runs and the player's settings.** `user://settings.cfg` belongs to the
player, and `user://` is the same directory for every copy of the project. So a run
only uses that file when it is a normal play session: every headless run, and every
run that sets `VOLTLINE_AUTOPILOT`, `VOLTLINE_AUTOSTART`, `VOLTLINE_QUIT_AFTER`,
`VOLTLINE_WINDOWED` or `VOLTLINE_LEVEL` (the frame-time run sets one; the screenshot
scenes ask for memory themselves), keeps its settings in memory and starts from the
defaults.
`VOLTLINE_SETTINGS=<file>` makes any run use that file instead (the settings test does,
with a file in the system's temp directory), and `VOLTLINE_SETTINGS=memory` forces
memory. A windowed run of `main.tscn` that sets none of these reads and may write the
player's file: give it one of them.

On Windows the project runs Forward+ on Vulkan, falling back to Direct3D 12 and then
to OpenGL (Compatibility). Nothing has been run on Windows from this machine: the exe
is checked by running its data pack with the Mac engine from an empty directory.

Any line containing `SCRIPT ERROR`, `ERROR:` or `WARNING:` in the output counts as a failure.
`--headless` cannot render: visuals are only verifiable with the windowed recipe, then
by opening the PNG and looking at it.

Minimal scene file for `main.tscn` and test scenes:

```
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://tests/shot_level_tour.gd" id="1"]

[node name="Root" type="Node3D"]
script = ExtResource("1")
```


---

## 11. Settings, the settings menu and 3D glasses (integration) — as built

### GameSettings (`core/game_settings.gd`, RefCounted) — the values and their file

```gdscript
signal changed(key: StringName)          # after every real change of a value
const KEYS                               # every key, in file order
var path: String                         # the file; "" = memory only
var defaults: Dictionary                 # what load() falls back to (main sets `fullscreen` before load())
var sbs_mode: int = SBS_OFF              # SBS_OFF / SBS_FULL / SBS_HALF
var sbs_depth: int = 1                   # 0 LOW, 1 MEDIUM, 2 HIGH; depth_value() -> 0.0 / 0.5 / 1.0
var swap_eyes: bool = false
var screen: int = SCREEN_ANY             # -1 = not chosen, else the screen the player moved the game to (0 = first)
var fullscreen: bool = false             # default: true in an exported build
var drift_tap: bool = true               # true TAP (press, press again), false HOLD (hold, let go)
var vibration: bool = true
var sound: bool = true                   # false = muted
static func resolve_path(automated := false) -> String    # see "Automated runs and the player's settings", §10
func load() -> bool                      # true when a file was read
func save() -> bool                      # true when it was written (never in a memory-only run)
func adopt(key, value) -> void           # take over a value the world already has, without `changed`
func reset() -> void
```

- The file is a ConfigFile with one section, `[settings]`, holding the nine keys as
  whole numbers and `true` / `false`: the eight of the menu and `level` (the index of
  the chosen level in `LevelCatalog.ids()`, 0 .. 15, default 0; not a row of the menu: it
  is chosen on the title card, §13). A file without `level` loads as before.
- **A file that is missing, empty, too large, not printable ASCII, or anything but
  section headers, comments and `word = true | false | whole number` lines gives the
  defaults, silently.** ConfigFile itself prints an `ERROR:` for text it cannot parse
  and builds whatever a value spells, so the text is checked before ConfigFile sees it.
  In a sound file a key with a value of the wrong kind or out of range gets its
  default and the rest is read.
- It holds values only. What a value does is `main._apply_setting(key)`: called for the
  window keys (`screen`, `fullscreen`) before anything is built, for the others once
  everything exists, and from then on by `changed`, wherever the change came from.

### GameWindow (`core/game_window.gd`, RefCounted) — the window on the desktop

`is_fullscreen()`, `set_fullscreen(on)`, `screen_count()` (at least 1),
`current_screen()`, `screen_size(i)`, `move_to_screen(i)`. Moving a fullscreen window
to another screen is left to the engine, which keeps it fullscreen at the new screen's
size. In a headless run it remembers what it was asked for instead of asking a window,
and `pretend_screens` gives a test screens that are not there.

### The menu (`ui/settings_menu.gd`, `main.gd`, the card in `ui/hud_cards.gd`)

`main.settings_open` is the menu state: a layer over **TITLE** or over a **paused
race**, never anything else, and it changes neither (`race.state`, `race.paused`, the
tree's pause and what `Hud.is_title_visible()` / `is_pause_visible()` say all stay as
they were; the settings card just takes the other card's place on screen).
`open_settings()` / `close_settings()`; anything that pauses, resumes, starts or leaves
a race closes it first.

| | Pad | Keyboard |
|---|---|---|
| Open (title screen, pause menu) | X | O |
| Select a row | D-pad or left stick up / down | Up / Down, W / S |
| Change the value | D-pad or left stick left / right; A steps forward | Left / Right, A / D; Enter steps forward |
| Close, back to where it was opened | B, Back, Start | Esc |

Rows, in order: **3D SBS** OFF / FULL / HALF, **3D DEPTH** LOW / MEDIUM / HIGH,
**SWAP EYES**, **SCREEN** `n · w x h` (the screen the window is on; cannot change with
one screen), **FULLSCREEN**, **DRIFT BUTTON** TAP / HOLD, **VIBRATION**, **SOUND** ON /
MUTED. 3D DEPTH and SWAP EYES are dimmed and skipped while 3D SBS is OFF. Under the
list: one line of explanation for the selected row, two for 3D SBS (while it is on the
second says how to put the glasses into 3D mode).

- **Input.** While the menu is open `main._unhandled_input` hands every event to
  `_settings_input()` and nothing else sees it, except M and F, which stay what they
  are everywhere and move their rows with them. It reads raw keys and buttons, not the
  driving actions. `SettingsMenu` does the list: `press(dir)` / `release(dir)` /
  `stick(position)` / `tick(delta)` / `change(dir)`. One push is one step. Up and down
  repeat while held (after 0.45 s, then every 0.2 s, one step a frame at most); left
  and right never repeat, so a stick left leaning cannot flap the window between
  fullscreen and windowed or the glasses between modes. The stick is a push beyond
  0.6 and stays that push until it is back inside 0.35; a stick that is already over
  when the menu opens is not a push.
- **Applied at once, saved on close.** Each change goes into `GameSettings` and from
  there into the game through `changed`. The file is written when the menu closes, and
  by M and F outside the menu (they are the same switches as SOUND and FULLSCREEN).
- **The moment after.** For 0.6 s after the menu closes, the card it closed onto does
  not act on the buttons that close the menu and would also throw something away:
  restart and quit-to-title in the pause menu, quit on the title (Back, Q, Esc).
- The first-bend banner (`main.drift_hint()`) and the title card's drift panel follow
  DRIFT BUTTON; `_rumble()` respects VIBRATION.

### StereoRig (`core/stereo_rig.gd`, Node) — the contract

```gdscript
class_name StereoRig
extends Node
## Side-by-side stereo output for 3D display glasses. One instance, a child of main.
enum Mode { OFF, FULL, HALF }
var mode: int = Mode.OFF          ## setter: applies at once, any time after setup()
var depth: float = 0.5            ## setter: 0..1, strength of the 3D effect, applies at once
var swap_eyes: bool = false       ## setter: left and right pictures exchanged
var convergence: float = 6.5      ## metres in front of the camera that sit at screen depth (zero parallax)
func setup(source: Camera3D, hud: CanvasLayer) -> void   ## once, after both are in the tree
func is_active() -> bool                                  ## set up and mode != OFF
func eye_size() -> Vector2i                               ## pixel size of one eye's picture (the window size when off)
```

`main.gd` creates it right after the HUD (`stereo`, node name `Stereo`), calls
`setup(camera, hud)`, and from then on only writes `mode`, `depth` and `swap_eyes` from
the settings (`sbs_mode` through `main.STEREO_MODES`, `depth_value()`, `swap_eyes`),
always after `setup()`. Nothing else in the settings work reads or calls the rig.

How the glasses work (XREAL's documentation): in 2D mode both lenses show one
1920x1080 picture. In 3D mode (XREAL One series: press and hold the X button; XREAL
Air / Air 2: hold brightness-up for about 3 s; the glasses forget the mode when they
lose power) they are **one display of 3840x1080 at 60 Hz**: the left half goes to the
left eye, the right half to the right eye, with no squeeze ("Full SBS"). The One series
also takes "Half SBS": a 1920x1080 picture whose halves are stretched back to full
width per eye. So for FULL the game has to be fullscreen on the glasses' screen (rows
SCREEN and FULLSCREEN) with the glasses in 3D mode.


---

## 12. Forks: a road that splits and comes together again (foundation + kart + race)

A level may have places where the road splits into two branches that rejoin later. The
model keeps everything else in the game as it is: **two closed laps that are the same
road except between the split and the merge.**

- The **main lap** is the level's `TrackPath`, as before (`Level.track`, `RaceManager.track`,
  `Kart.lap_track`). It runs through one branch. Progress, laps, ranks, the grid, the
  minimap's lap position and every `s` in a placement that does not say otherwise are
  in its metres.
- The **alt lap** is a second closed `TrackPath` built from the same `TrackBuilder`
  program with the other branch in the middle. Outside the fork it is the same road
  (same centre line to within a few millimetres); `s` is the same on both laps up to the
  split and differs by the constant `shift = alt.length - main.length` after the merge.
- The two branches leave the common road **tangentially and in one plane** (a Y: each
  bends away from the trunk's axis, both stay flat until they are apart), so for the
  first metres the two roads overlap. From the **split** (centre lines part) to the
  **gore** (the two roads no longer overlap; their inner rails begin there, as a V) and
  from the **join** (they touch again; inner rails end) to the **merge** (centre lines
  one again) there are two **overlap zones**. In a zone the inner edge of each lap has
  no rail and no drop: the other branch's road is behind it. That edge is marked
  **soft**: its wall byte is `TrackPath.WALL_SOFT` (2).
- A kart is always on exactly one lap (`Kart.track`): the main lap, or, between a split
  and its merge, that fork's alt lap. **Which branch a kart takes is decided by where it
  drives**: in an overlap zone it belongs to the lap on whose road it has more room
  (`half_width - |x|`), so it changes lap, invisibly, as it crosses the line between
  the two roads. At the gore the rails begin and it stays on the lap it is on. After the
  merge every kart is back on the main lap.

### TrackPath additions (`core/track_path.gd`)

```gdscript
const WALL_NONE := 0               # open edge: nothing there, a kart that slides off falls
const WALL_RAIL := 1               # solid rail
const WALL_SOFT := 2               # no rail and no drop: the other branch of a fork continues beyond this edge
var forks: Array = []              # TrackFork, in lap order. Only on a main lap; empty on every other track
func has_wall(s, side) -> bool     # true for WALL_RAIL only (was: != 0)
func is_soft(s, side) -> bool      # true for WALL_SOFT
func edge_at(s, side) -> int       # the wall byte of the interval s lies in
```

Wall bytes other than 0 and 1 are only ever written by `TrackFork.link()`. Code that
asks "is this edge open (a fall)?" tests `== WALL_NONE` (the AI's `_open`, hazard bands,
edge beacons); code that asks "is there a rail?" tests `== WALL_RAIL` (rail meshes,
`has_wall`). A soft edge is neither. `_build_flares()` treats a soft interval as "not
open", so a rail that begins at a gore or at the end of a merge gets **no flare**
(`rail_out_at` is 0 there and on the soft stretch itself).

### TrackFork (`core/track_fork.gd`, RefCounted)

```gdscript
class_name TrackFork
var alt: TrackPath            # the closed lap through the other branch (the main lap is not referenced: no reference cycle)
var index: int                # position in main.forks
var side: int                 # +1: the alt branch leaves on the right of the main road, -1: on the left
var main_length: float        # length of the main lap
var split_s: float            # last s at which the two centre lines are still one (the same number on both laps)
var gore_main: float          # main-lap s from which the roads no longer overlap (main's inner rail begins)
var gore_alt: float           # the same on the alt lap
var join_main: float          # main-lap s from which they overlap again (main's inner rail ends)
var join_alt: float
var merge_main: float         # main-lap s from which the centre lines are one again
var merge_alt: float          # the same point on the alt lap
var shift: float              # merge_alt - merge_main = alt.length - main_length

static func link(main: TrackPath, alt: TrackPath) -> TrackFork
	# Measures everything above from the geometry of the two laps, writes WALL_SOFT into
	# main's wall on `side` over [split_s, gore_main) and [join_main, merge_main) and into
	# alt's wall on `-side` over [split_s, gore_alt) and [join_alt, merge_alt), calls
	# finalize() on both, appends the fork to main.forks and returns it.
	# Pushes an error and returns null if the laps do not share their road outside one
	# stretch, or never separate inside it.
func to_main(s_alt: float) -> float       # main-lap equivalent of an alt-lap s: s before the split, linear across the branch, s - shift after the merge
func to_alt(s_main: float) -> float       # alt-lap s of a main-lap s on the shared road (s, or s + shift after the merge); linear across the branch
func main_on_branch(s: float) -> bool     # split_s <= s < merge_main
func alt_on_branch(s: float) -> bool      # split_s <= s < merge_alt
func main_in_zone(s: float) -> bool       # inside an overlap zone, padded by ZONE_PAD: where a kart on the main lap may change to the alt lap
func alt_in_zone(s: float) -> bool
func alt_inner_edge(s_alt: float) -> float  # for meshes: |x| on the alt lap's inner side where the alt road's OWN surface begins (half_width outside
                                            # the zones; less inside them, where the rest of its width is the main road's surface: draw alt's road
                                            # from there outward so the two meshes do not overlap). 
const ZONE_PAD := 2.0
```

`link()` finds the split and the merge by comparing the two centre lines (they agree to
well under a millimetre on the shared road), the side from where the alt centre line
goes, and the gore / join by walking the alt road's inner edge until it leaves /
re-enters the main road's width. Soft ranges are rounded outward to whole intervals, so
an inner rail never begins before its gore. A fork must not straddle `s = 0`, both
branches must be on the road (`surface`) and railed on their outer sides through the
zones, and half-widths must be equal and constant through the zones.

**Authoring the two laps** (measured, see the layout that uses it):

- **Pad both programs to a whole number of builder steps.** `TrackBuilder` integrates
  in 32-bit floats with a step `total / n`, so two programs of different length lay the
  *same* segments millimetres apart. When `cursor()` is an exact multiple of
  `TrackBuilder.STEP` the step is exactly 0.25 m and the shared road of the two laps is
  identical to the resampling floor (0.06 mm before the split, about 0.5 mm after the
  merge). The last call of each program is a straight that makes it so.
- The builder spreads curvature half a smoothing window (6 m) beyond every segment: the
  centre lines part 6 m before the first turn's mark and are one again 6 m after the
  last turn's end.
- Each branch's yaw angles and pitch angles cancel, with at least 12 m of straight
  between a yaw and a pitch segment and between any curve and the split / merge; one
  straight per branch (two if heights do not cancel by symmetry) is then solved so both
  reach the merge with the same transform, to 0.3 mm.
- A rail that begins right after a soft stretch has no flare; a kart overlapping its
  line there is eased in (never moved sideways in one tick by more than
  `rail_ease_speed * dt`), so the nose of a gore does not snap a kart or the camera.

### Kart (`kart/kart.gd`) with forks

```gdscript
var track: TrackPath          # the lap the kart is on now: lap_track, or between a split and its merge a fork's alt lap
var lap_track: TrackPath      # the main lap (what setup() was given)
var fork: TrackFork           # the fork whose alt lap the kart is on; null on the main lap
var lap_s: float              # main-lap equivalent of s (== s on the main lap)
signal lap_switched(fork: TrackFork, to_alt: bool)     # the kart changed lap (not emitted by setup / respawn placement)
```

Every tick, right after the kart has moved and been projected onto `track` (step 4 of
§6) and before the rails:

1. On the main lap with `forks` not empty: for the fork whose zone `s` is in
   (`main_in_zone`), project the kart's position onto `fork.alt` (hint `to_alt(s)`).
   If that lands on the alt branch (`alt_on_branch`), within 1.5 m of the kart's height,
   and the kart has more room there (`alt half_width - |x_alt| > main half_width - |x| +
   SWITCH_HYST`, 0.1 m), the kart changes to the alt lap.
2. On an alt lap: outside `[split_s, merge_alt)` it goes back to the main lap (hint
   `to_main(s)`); inside a zone (`alt_in_zone`) it goes back when it has more room on
   the main road by the same rule.
3. A change of lap keeps the world position, velocity and heading and replaces `track`,
   `fork`, `s`, `x`, `h` by the projection on the new lap (`h = 0` when grounded); the
   remembered points of the old lap (`_left_s`, `_gap_s`) move by the same `s` offset and
   the rail memory is cleared, so a rail on the new lap is met as one that begins here.
4. `lap_s` is updated every tick and `progress += lap_track.s_diff(lap_s, lap_s before)`;
   laps are counted against `lap_track.length`. On a track without forks all of this
   is the code as it was: `lap_s == s`, bit for bit the same results.

A respawn stays on the lap the kart is on (it fell on that branch). `setup()` always
puts the kart on the main lap.

### Race, batteries, AI with forks

- **Placements.** A battery or boost pad whose `(s, x)` is on a fork's alt lap carries
  `"fork": <index in track.forks>`; without the key it is on the main lap. A kart
  only meets the ones of the lap it is on (`BatteryField.find_hit(..., fork_index)`,
  `RaceManager._check_pads`). Nothing is placed inside an overlap zone.
- **Bumps** compare karts by world position, in the road frame of the first kart's own
  lap (`a.track.frame_at(a.s)`); karts on different laps only touch where their roads
  overlap. Two karts on the main lap are handled exactly as before.
- **Sections.** `RaceManager` reads the player's section from the lap it is on
  (`player.track.section_of(player.s)`); placements carry `section_names` (mark ->
  display name) covering the marks of both laps, so each branch can have its own name.
- **AIDriver** steers along a **route**: the main lap or a fork's alt lap. About 250 m
  before a split it chooses (a hash of its seed, the lap and the fork: the same race
  replays exactly; `alt_share` is the chance of taking the alt branch, from skill unless
  set), analyses each lap once and keeps both analyses. While its route is not the lap
  the kart is on (approaching the split) it reads its own position by projecting the
  kart onto its route. Past the gore it takes whatever lap the kart is really on as its
  route; after the merge its route is the main lap again. It only steers for batteries
  of its route and only reacts to rivals that are on the lap it is on.
  As built: the two streams keep to their own side of the trunk over the 90 m before the
  split and stay 1.8 m clear of the line between the roads in the zones (target clamped,
  so batteries and rivals cannot pull a kart across); a driver that cannot cross in the
  road left, or is under 0.4 s from the gore, drives the branch it is on; after the merge
  the route stays the alt lap for 60 m (the two lines are on opposite halves there) and
  then becomes the main lap. Analysing both laps of Neo Taipei costs a driver 23-29 ms,
  once. `RaceManager.stats_of()` adds `alt_laps` and `lap_changes`; `BatteryField.find_hit(
  ..., fork_index)` and `fork_of(i)`; `AIDriver.set_route_pickups(fork_index, list)` and the
  knob `alt_share` (default `lerp(0.3, 0.7, skill)`); a `ScriptDriver` step with `"fork": i`
  is in that alt lap's metres, any other step is matched on `kart.lap_s`. Section banners
  are not raised inside an overlap zone, and returning to the main lap is silent.
- Ranking stays by `progress`, which runs at the main lap's pace on either branch (a
  longer branch simply counts fewer main-lap metres per metre driven).

`core/demo_fork.gd` (`DemoFork.build() -> TrackPath`) is a small test circuit with one
fork (flat main branch, alt branch with a climb and a gap), for the tests of all this.

---

## 13. Levels and the level select (level owner + integration) — as built

The game has more than one level. A level is an entry of `LevelCatalog`
(`level/level_catalog.gd`):

```gdscript
class_name LevelCatalog
const COILSPIRE := &"coilspire"
const NEO_TAIPEI := &"neo_taipei"
const DEFAULT := COILSPIRE
const BUILT_IN: Array[Dictionary]                   # the levels that ship, one line each: {id, title, layout, dresser}
static func ids() -> Array[StringName]              # in menu order: the built-in ones, then registered ones
static func has(id: StringName) -> bool
static func title(id: StringName) -> String         # "Coilspire Circuit", "Neo Taipei"; "" for an id that is not there
static func layout(id: StringName) -> Script        # the layout script (statics, see below), or null
static func dresser(id: StringName) -> Script       # the script whose static dress(level) builds what you see, or null
static func constant(id: StringName, name: StringName, fallback: Variant = null) -> Variant   # a constant of the layout script
static func index_of(id: StringName) -> int         # -1 if unknown
static func id_at(index: int) -> StringName         # wraps round
static func register(id: StringName, entry: Dictionary) -> void    # tests add small levels: {title, layout, dresser}
static func unregister(id: StringName) -> void
```

An entry's `layout` and `dresser` are a Script or the path of one; a built-in level whose
layout file is not in the project is simply not listed. An id the catalogue does not
know is never an error: every query answers "not there" and `Level` falls back to
Coilspire without a word (a log line with `ERROR:` would fail the test runner).

A **layout** is a script with these statics (duck-typed; `CoilspireLayout` is the model):
`TRACK_NAME`, `SECTIONS` (`[[mark, display name], ...]` of the main lap), `track() ->
TrackPath` (cached; with `forks` linked if it has any), `features() -> Dictionary`,
`placements(t) -> Dictionary` (`batteries`, `boost_pads`, `grid_slots`, `sections`, and
`section_names`: mark -> display name for every mark of every lap), `drive_hints(t) ->
Dictionary`, and optionally `DRIFT_HINT_SECTION` (the display name of the first bend,
where the drift button is named on lap 1; "Capacitor Curve" on Coilspire, "Dragon Gate"
on Neo Taipei). A **dresser** has `static func dress(level: Level) -> void`: it is called
when the level has its id, `track`, `features` and `placements`, and adds the
environment, light, road and scenery under the level (it may fill `level.environment`,
`track_root` and `scenery`). `Level` adds the battery nodes itself afterwards, each on
the lap it is on (`Level.lap_of(item)`: the main lap, or with `"fork": i` that fork's alt
lap). A level without a dresser gets the plain dress: Coilspire's sky, a light and the
`TrackMesher` road, plus the Coilspire scenery if its lap is the Coilspire lap.

`Level` has `var level_id: StringName = LevelCatalog.DEFAULT` (set before `build()`),
`var placements: Dictionary` (the layout's whole dictionary: what `RaceManager.setup()`
takes), and every static takes the id last, defaulting to Coilspire, so all earlier
calls mean what they meant: `Level.make_track(id)`, `make_placements(t, id)`,
`make_features(id)`, `make_hints(t, id)`.

**Choosing a level.** `main.gd` builds the level of `settings.level` (the index in
`LevelCatalog.ids()`; out of range means the first) or of `VOLTLINE_LEVEL` (§10). On the
title screen `select_level(step)` / `load_level(id)` change it: **only the `Level` node
is replaced** (the old one is freed, the new one built as the first child of `World`),
then `race.setup(level.track, level.placements, level.battery_nodes)`, the HUD's title
and map are re-bound and `go_title()` restarts the attract race on the new lap. The
`RaceManager`, the six karts, the camera, the HUD, the audio director and the stereo rig
are the same objects before and after (every computer driver analyses the new lap once:
a switch takes about 0.1 to 0.2 s). The title card shows the track's name between two
arrows when there is more than one level (`Hud.track_count`), and its hint line names
the buttons:

| | Pad | Keyboard |
|---|---|---|
| Previous / next track (title screen only) | D-pad left / right, LB / RB | Left / Right, A / D |

Not the left stick (it is what switches the prompts to pad mode, and tests flick it on
the title). Nothing happens while the settings are open, in a race, while paused or on
the results. The choice is written to the settings file when a race starts, when the
settings menu closes and on quit; it never marks the settings dirty at start-up.

---

## 14. The toon kit: cel shading next to the wire look (level owner) — as built

Cel-shaded geometry uses **the Wire kit's vertex format and line maths**, so every
builder that exists (`WireBuf`, `Wire.box()` ... `Wire.prism()`, `Wire.merged()`) also
makes toon geometry: the same barycentric edge lines are the **ink outlines**, and the
dark fill between them is replaced by a **flat colour in three bands of light**.

- **Normal.** Meshes carry no normals. The toon shaders take the face normal from the
  screen-space derivatives of the view-space position (`cross(dFdx(VERTEX),
  dFdy(VERTEX))`, turned to face the camera), which is exactly a flat-shaded normal,
  survives any instance transform and works the same in both renderers. The light is a
  fixed world direction (`LevelMat.TOON_LIGHT`, uniform `light_dir`), not a scene light:
  everything stays `unshaded`. Tops are the lit tone, walls turned to the light the base
  tone, walls turned away the shade tone (`band_hi` 0.70, `band_lo` -0.10, `band_soft`
  0.02 so a face exactly on a threshold does not speckle).
- **Colour per triangle.** The fill colour of a triangle is packed into the one free
  vertex channel, `UV2.y`, the same on its three vertices: 7 bits each of red, green and
  blue and a 3-bit **emission level**, plus one so that `0` means "use the material's
  `fill_color`" (`1 + level * 2097152 + r * 16384 + g * 128 + b`: at most 2^24, exact in a
  32-bit float; `ToonBuf.pack()` does it). So one surface with one material draws a
  many-coloured object, and a MultiMesh of it a street of them. Level 0 is an ordinary
  banded fill. Levels 1 to 7 are **emissive**: not banded, brightened by a rising share
  of the material's `glow` and held near their own hue (not washed to white): 1-2 read as
  glowing paint with no halo (road paint, lit windows), 3-5 have a soft halo (lantern
  skins, shop light), 6-7 are neon, comparable to a wire line at energy 2.5 to 3. The
  halo grows with the size of the face: thin strokes take a level or two more than a
  metre-sized face.
- **What is authored is what is seen.** Colours are written as they should look on
  screen (`Color("#c8323c")`). All tone maths is done on display colours and one
  function of the shader include, `toon_encode()`, converts at the end for the renderer
  in use: on the OpenGL Compatibility renderer it inverts that renderer's own chain
  (measured: an unshaded `ALBEDO` is taken as sRGB there, linearised by a cheap cubic
  that crushes dark tones, twice with glow on, then filmic at white 4); otherwise it
  assumes linear `ALBEDO`. With it the palette's fills come out within 0.02 per channel
  of their hex. Ordinary fills are capped at `fill_max` (0.80, `LevelMat.TOON_MAX`): above
  that the environment's glow would pick them up, so a near-white fill comes out a
  little dimmer than written. **The Forward+ branch is written from theory and has not
  been rendered** (no GPU on the machine it was built on): check it there first.
- **Ink.** `line_color` / `energy` / `line_px` as in the wire shader. Dark ink
  (`LevelMat.INK`, energy 1) for the cel look; a bright colour at energy 2-3 gives
  neon-edged things, and on the street the game's grid. Edge codes mean what they mean
  for wire (LINE, EDGE, BOLD, +DETAIL; 0 on every edge: a face with no outline), plus
  one more: a **soft** code between 0 and 0.5 (`ToonBuf.soft(bend)`) marks a smooth
  convex edge, inked only where the face beyond it points away from the camera, which
  is how round solids get a silhouette line and no line on every facet.
- **Distance.** `haze_color` / `haze_start` / `haze_end` (`LevelMat.toon_haze()`) pull
  fills toward the horizon colour far away; ink fades with the DETAIL rules and with
  `far_dim` (0.35 here: far cel objects must not turn into ink blots).

```gdscript
# level/toon_buf.gd
class_name ToonBuf extends WireBuf          # tri / quad / poly / ribbon / box / append_mesh as WireBuf, each triangle in the current colour
var color: Color; var level: int            # the current fill and its emission level
func set_color(c: Color) -> ToonBuf         # ordinary (banded) fill from now on
func set_glow(c: Color, glow_level: int = 4) -> ToonBuf      # emissive fill, level 1 .. 7
func use_fill() -> ToonBuf                  # back to the material's fill_color
static func pack(c: Color, glow_level: int = 0) -> float     # also unpack(), unpack_level()
static func soft(bend: float, edge: float = LINE) -> float   # the code of a smooth convex edge bent by `bend` radians
func prism(xf, profile: PackedVector2Array, depth, edge := LINE, crease_deg := 30.0) -> void   # XY outline pushed along Z
func cylinder(xf, radius, height, sides := 10, edge := LINE, caps := true, facets := false) -> void
func cone(xf, radius, height, sides := 10, edge := LINE, facets := false) -> void
func frustum(xf, radius_bottom, radius_top, height, sides := 10, edge := LINE, caps := true, facets := false) -> void
func sphere(xf, radius, rings := 5, segments := 10, edge := LINE, facets := false) -> void
func lathe(xf, profile: PackedVector2Array, sides := 10, edge := LINE, facets := false, crease_deg := 40.0, caps := true) -> void
func tube(points: PackedVector3Array, radius, sides := 6, edge := 0.0, closed := false) -> void   # along a polyline, mitred
func append_colored(mesh: Mesh, xf := Transform3D.IDENTITY) -> void   # a Wire-kit mesh in the current colour
func strokes(quads: Array, xf: Transform3D) -> void                   # 2D quads (StrokeFont.quads) in xf's XY plane, no outline
func text(text, xf, height, thickness := -1.0, align := StrokeFont.ALIGN_CENTER, tracking := 0.0) -> float   # lettering; returns its width

# level/level_mat.gd
const INK := Color("#0a0d1c"); const TOON_LIGHT := Vector3(0.35, 0.80, 0.50); const TOON_MAX := 0.80; const TOON_MIN := 0.10
class Taipei                                # the night palette: ASPHALT, KERB_RED, CONCRETE, VERMILION, GOLD, JADE_ROOF, CREAM_WALL,
                                            # FOLIAGE, BAMBOO, WATER_DEEP, AWNING_RED, TRUCK_YELLOW, NAVY, TOWER_GLASS ... and the glows
                                            # LANTERN_RED, PAPER_GLOW, WINDOW_WARM, NEON_MAGENTA, NEON_CYAN, ROAD_PAINT ...; fills(), glows()
static func toon(ink := INK, ink_energy := 1.0, line_px := 1.5, fill := Color.WHITE, glow := 2.6) -> ShaderMaterial
static func toon_haze(mat: ShaderMaterial, start: float, end: float, color := TOON_HAZE) -> ShaderMaterial
static func toon_windows(wall: Color, lit_a := Taipei.WINDOW_WARM, lit_b := Taipei.WINDOW_COOL, lit_share := 0.42,
		floor_height := 3.4, window_pitch := 2.6, window_size := Vector2(1.5, 1.7), lit_level := 2, ...) -> ShaderMaterial
static func toon_water(deep := Taipei.WATER_DEEP, light := Taipei.WATER_LIGHT, glint := ..., glint_level := 2, pattern_scale := 3.0,
		drift := Vector2(0.35, 0.1), ...) -> ShaderMaterial
static func toon_multimesh(node_name, mesh, mat, xforms: Array[Transform3D], tints := PackedColorArray(),
		phases := PackedFloat32Array()) -> MultiMeshInstance3D
```

- Solids are centred on `xf`'s origin with +Y as their axis, like the Wire kit's; rims
  and corners sharper than the crease angle get `edge` from both triangles, smooth
  convex edges the soft code, `edge = 0` no ink at all (cables), `facets = true` a line
  on every facet.
- `toon_windows`: on near-vertical faces a world-space grid of windows, each lit or
  dark by a hash of its cell, so a plain box is a tower block at night with no geometry.
  The grid is anchored to the face's own edges on upright rectangular faces (whole
  windows, centred, margins kept) and fades into its average far away. Build each wall
  as one quad: stacked boxes are separate faces.
- `toon_water`: a flat surface in two blues with drifting bands, ripple rings and
  glints from `TIME` and world xz; no vertex motion.
- `toon_multimesh`: a tint per instance (`INSTANCE_CUSTOM.rgb`) recolours the faces
  whose packed colour is pure white; a phase (`.a`) offsets the flicker of emissive
  faces (`flicker_amount`). Instance colours are set white, as `LevelMat.multimesh()`
  does and for the same reason. Both builders leave the instance transforms on the node
  (meta `"xforms"`): **a MultiMesh cannot be read back under `--headless`**, and checks
  such as `TaipeiKit.corridor_report()` read them there.

Shaders: `level/shaders/toon.gdshaderinc` (the shared body), `toon.gdshader`,
`toon_windows.gdshader`, `toon_water.gdshader`. All `unshaded`, opaque, depth-writing.

### StrokeFont (`level/stroke_font.gd`) — lettering without a font file

Glyphs are polylines on a unit em square (baseline y = 0, cap height 1): a sign-painter's
sans for A-Z, 0-9, punctuation and the arrows `← → ↑ ↓ ↖ ↗`, and 35 traditional
characters for Taipei signage (台 北 夜 市 小 吃 大 中 山 水 火 天 口 入 出 門 寺 吉 平 安 冰 茶 牛 肉
包 子 米 光 月 東 西 南 花 豆 龍). Lower case is drawn as upper case; a character the font
lacks is skipped like a space (`StrokeFont.has(ch)` says which exist: a sign must not
use others).

```gdscript
static func has(ch) -> bool; static func strokes(ch) -> Array; static func advance(ch) -> float
static func measure(text, height, tracking := 0.0) -> float
static func polylines(text, height, align := ALIGN_CENTER, tracking := 0.0) -> Array
static func quads(text, height, thickness, align := ALIGN_CENTER, tracking := 0.0) -> Array   # one mitred quad per stroke segment
static func write(buf: WireBuf, text, xf, height, thickness, edge := WireBuf.LINE, align := ALIGN_CENTER, tracking := 0.0, lift := 0.0) -> float
```

`WEIGHT` (0.12 of the height) suits Latin, `WEIGHT_HANZI` (0.07) the characters, about
0.085 a line that mixes them (`ToonBuf.text()` picks it). A character fills 0.85 of its
em, so beside capitals of the same height it looks the smaller one: set it taller or on
its own line. At 40 m, 1 m Latin reads; characters want 1.5 m. Outlined text made with
`write()` z-fights where strokes cross unless `lift` is given; `ToonBuf.text()` has no
outline and no such problem.

---

## 15. Neo Taipei (level owner) — brief, then as built

A night city: neon boulevard, a temple, a classical garden, twin towers with a bridge
between them, a river, a night market, a Ferris wheel, sky lanterns, a dragon. It is the
first level that is **not pure wireframe**: buildings, carts, trees, water and the road
itself are cel-shaded (flat colour bands with ink outlines, §14), and neon, lanterns
and road paint glow as the wire lines do on Coilspire. The road keeps what the player
positions the kart by: lane lines, edge lines, cross lines at a fixed spacing, a bold
line and a sign at every section, kerbs and chevron boards on the bends.

World frame as on Coilspire: the start line is at the origin, the start straight runs
north (-Z), +X is east, the street level is y = 0. The lap is clockwise, about 2450 m.
Top view (not to scale):

```
 north (-Z)
   ^      Dragon Gate   Lantern Temple    Jade Garden     Sky Bridge (up a tower, across, down the other)
   |        .---------[steps, hall]----~~S~~--koi bridge--|^|=======|v|-----.
   |       /  z = -220                                                       \   Riverside
   |      |                                                                   |  Sweep
   | Neon |            Scooter       Lantern      Ferris     NIGHT MARKET     |  (180 deg, R 80)
   | Boul-|            Turn          Festival     Loop    .--Lantern Skyway--./
   | evard|  Dragon   .--------------(corkscrew)---(O)---<                   >---'  z = -60
   |      |  Run     /  z = -38                           '--Market Street---'
   | s=0 -+-   |    |                                      (the fork: skyway north, street south)
   |      |    v    |
   |       \_Dragon_/   x = 76
   |        Hairpin
   +-----------------------------------------------------------------------------> east (+X)
```

### The lap, in order (numbers are starting points: adjust freely, keep every beat)

| # | Mark (main lap) | Display name | What the road does |
|---|---|---|---|
| 1 | `start` | Neon Boulevard | 100 m before the line and 150 m after it, straight, half-width 10 narrowing to 8 |
| 2 | `dragon_gate` | Dragon Gate | right 90 deg, radius 70, banked 14: through the temple's gate (drift: SURGE) |
| 3 | `temple` | Lantern Temple | up the temple steps (pitch +10, 22 m, pitch -10: about 6.5 m) onto a terrace, 90 m straight through the hall (columns either side, roof above) |
| 4 | `jade_garden` | Jade Garden | S-bends left 45, right 90, left 45 at radius 42, banked 10, descending back to y = 0; through the moon gate; then the **Koi Bridge**: 70 m, half-width 6, **no rails**, a gentle hump, over the pond |
| 5 | `sky_bridge` | Sky Bridge | boost pad, then pitch +90 (radius 28) up the face of the east tower, 36 m straight up, pitch -90 (radius 18) onto the bridge 82 m up, 70 m level, pitch -90, 36 m straight down the west tower's far face, pitch +90 back to the street |
| 6 | `riverside` | Riverside Sweep | right 180 deg, radius 80, banked 16, along the river (drift: PLASMA) |
| 7 | `night_market` | Night Market | 50 m approach under the market arch, then **the fork** (below), then 40 m |
| 8 | `ferris_loop` | Ferris Loop | boost pad, vertical loop of radius 22 inside the Ferris wheel, leaving 22 m to the left; Power Cell at the top |
| 9 | `lantern_festival` | Lantern Festival | 360 deg barrel roll over 100 m among the sky lanterns |
| 10 | `dragon_hairpin` | Dragon Hairpin | left 90 (radius 45, the Scooter Turn), the 100 m Dragon Run south beside the boulevard with two boost pads, then right 180, radius 38, banked 20, half-width 10, round the dragon (drift: PLASMA), onto the boulevard |

**The fork** (heading west; main = left = south, alt = right = north; all flat until the
roads are apart):

- **Market Street** (main lap, mark `night_market` runs on): S-bend out to the left
  (turn 22 deg at radius 60, 12 m straight, turn back: about 13 m off the axis), narrows
  to half-width 6.5, a chicane between the stalls (12 / 24 / 12 deg at radius 55), a boost
  pad, Cells on alternating sides, widens, S-bend back. Safe, tight, the more batteries.
- **Lantern Skyway** (alt lap, mark `lantern_skyway` at the split): S-bend out to the
  right, boost pad up a ramp (pitch 15 deg, about 9 m up) onto the roofs of the market's
  shophouses, a kicker and a **gap** of 12 to 14 m over the cross alley with a Power Cell
  in mid-air (clearable at 40 m/s without a boost; a kart that misses respawns past it),
  50 m of roof with **no rails** at half-width 6, down a ramp, S-bend back. Shorter in time
  for a clean run, a fall for a clumsy one.
- One straight of each branch is solved so both reach the merge with the same
  transform; `TrackFork.link(main, alt)` does the rest.

Constraints: centre-line turn radius >= 26 m (the fork's S-bends >= 50 m), vertical
radius >= 18 m, the 360 deg twist over >= 90 m; far-apart parts of one lap keep >= 14 m
clear of each other (centre lines; the two branches of the fork are compared with each
other only beyond the gores, and must be >= 20 m apart there); the last 80 m before the
line and the first 100 m after it are straight; every gap is clearable at top speed
without a boost and karts that miss respawn past it; the program ends 30 m straight
behind its own start (three solved parameters, as on Coilspire). Rails everywhere except
the Koi Bridge and the skyway's open roof. Batteries per lap (both branches counted):
16-22 Cells and 5-6 Power Cells (top of the Ferris loop, mid-air over the skyway gap,
the open edge of the Koi Bridge, deep in the hairpin apex, against the inner rail of the
Riverside Sweep, and one of the layout's choosing). Boost pads: 6-9.

### Layout API (`level/taipei/taipei_layout.gd`, `class_name TaipeiLayout`)

The statics of §13, plus `alt_track() -> TrackPath`, `fork() -> TrackFork`,
`alt_features() -> Dictionary` (alt-lap `s`), and in `features()` (main-lap `s`):
`gate_in gate_out · steps_in hall_in hall_out · garden_1 garden_2 garden_3 garden_out
moon_gate bridge_in bridge_out · sky_in sky_up_in sky_up_out deck_in deck_out sky_down_in
sky_down_out sky_out · river_in river_out · market_arch fork_split street_in chicane_in
chicane_out street_out fork_merge · loop_in loop_out · cork_in cork_out · turn_in turn_out
run_in hair_in hair_out`; in `alt_features()`: `fork_split ramp_up_in roof_in kicker gap
landing open_in open_out ramp_down_in ramp_down_out fork_merge`. `drive_hints(t)` works for
either lap (`no_rail`, `gaps`, `corners`, `blind`: the two crests of the Sky Bridge,
`inverted`: none).

### As built

The brief above was the plan; these are the numbers of the lap that was laid
(`level/tools/taipei_report.gd` prints all of them, `--solve` re-solves the closing and
fork parameters after a change to `TaipeiLayout.P`).

- **Laps.** Main lap (Market Street) 2597.0 m, alt lap (Lantern Skyway) 2598.0 m; both
  close with a 29.9 m straight connector. Both programs are padded to whole builder
  steps and the alt branch is a whole number of steps longer, so the shared road of the
  two laps agrees to 0.3 mm and `s` after the merge differs by the shift (0.996 m) to
  0.07 mm. Seven solved parameters: three for the closure (`bridge_out`, `run_len`,
  `garden_slope`), four for the fork.
- **Sections** (main lap s): Neon Boulevard 0, Dragon Gate 150, Lantern Temple 260, Jade
  Garden 438, Sky Bridge 746, Riverside Sweep 1093, Night Market 1364 (Lantern Skyway on
  the alt lap from 1414), Ferris Loop 1788, Lantern Festival 2004, Dragon Hairpin 2134.
- **The fork** (as `TrackFork.link()` measures it): split 1412 (the same on both laps),
  roads apart from 1446, together again from 1736 / 1737, merge 1771 / 1772 (main / alt). It is 357 m of westward
  advance, longer than planned, because the Skyway needs its ramp, kicker, gap, a 51 m
  railed landing, the 50 m open roof and its ramp down, each with 12 m of straight
  between a bend and a slope. Market Street therefore has two chicanes (16/32/16 degrees
  at radius 45) instead of one. The island between the branches is 12 to 17 m wide.
- **The Skyway's gap**: 14 m on a crest 10.9 m up, clears from 31 m/s; at 40 m/s a kart
  lands 2.9 m past the far edge, with 51 m of railed road after it.
- **Placements**: 20 Cells, 6 Power Cells (one in mid-air over the gap), 6 boost pads
  (one on the Skyway's ramp, `"fork": 0`).
- **Balance** (`tests/test_race_taipei.gd`, two seeds, six computer karts): everyone
  finishes, nobody falls; laps from about 58 s (OHM) to 72 s (GAUSS); a clean Skyway
  pass is 0.1-0.2 s quicker than Market Street.
- **What you see** is assembled by `TaipeiDresser` from `TaipeiSky` and one file per
  piece, each `static func build(level: Level) -> Node3D` in its own zone of the map:
  `taipei_street` (the road of both laps as a cel-shaded street that keeps the neon grid,
  rails coloured by section, section bars with their names painted on the road, kerbs,
  the fork's arrows, wedges and crash cushions, the start gate, embankments), `_temple`
  (the Dragon Gate, the temple you drive through, the pagoda), `_garden` (terraces, the
  moon gate, the pond and koi under the Koi Bridge, pavilion, tea house), `_market` (the
  arch, food trucks, carts, stalls and sign walls along Market Street, lantern strings,
  the rooftops and the alley under the Skyway), `_landmarks` (the twin towers and the Sky
  Bridge, the river, the Ferris wheel round the loop, the sky lanterns round the barrel
  roll, the dragon in the hairpin) and `_city` (the boulevard's shophouses and signs, the
  MRT, the blocks between and beyond). `TaipeiKit.corridor_report()` checks that nothing
  of the scenery is inside the space the karts and the camera use on either lap
  (`|x| < half_width + 2.2`, `-0.2 < h < 7.5`); `tests/test_level_taipei_build.gd` runs it
  over every piece. The whole level is about 376,000 triangles (budget 420,000) and
  builds in about 0.9 s headless.
- **Not verified**: anything on the Forward+ renderer (Vulkan, Metal, D3D12). Every
  picture of this level was rendered with the OpenGL Compatibility renderer in software;
  the toon shader's colour handling has a branch for Forward+ written from theory
  (`toon_encode()` in `level/shaders/toon.gdshaderinc`), and the sky shader likewise.
  Check both on a real GPU before shipping. Frame time on the handheld is unmeasured.
