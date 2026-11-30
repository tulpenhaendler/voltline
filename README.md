# VOLTLINE

A neon-wireframe anti-gravity kart racer for **Godot 4.7.2**. Six karts, three laps,
two tracks, and gravity that always pulls toward the road, so you stay glued on
wherever it points. Everything you see and hear is generated in code; there are no
imported assets.

- **Coilspire Circuit** (2233 m): a power grid in orbit, pure neon wireframe. The road
  loops, corkscrews, climbs the outside of a tower and runs upside down under an island.
- **Neo Taipei** (2597 m): a night city, cel-shaded, with the neon grid kept on the road
  to steer by. Through the Dragon Gate and the nave of the Lantern Temple, down the Jade
  Garden's terraces, through a moon gate and over the rail-less Koi Bridge, straight up
  one tower face, across the Sky Bridge 82 m up and down the other, round the river, and
  into the **Night Market**, where the road **splits**: Market Street runs at street level
  between food trucks, carts and stalls under strings of lanterns; the Lantern Skyway
  climbs onto the rooftops, jumps a 14 m gap over an alley (a Power Cell hangs in the
  gap) and crosses an open roof with no rails. Then the loop inside a Ferris wheel, a
  barrel roll through a cloud of sky lanterns, and the hairpin round the dragon.

On the title screen, **Left / Right** (pad: **LB / RB** or the D-pad) change the track; the
race behind the title card switches to it, and the choice is remembered.

## Run it

- **Editor:** open this folder in Godot 4.7.2 (Import, then *Run Project* / F5).
- **Command line:**

  ```sh
  /Applications/Godot.app/Contents/MacOS/Godot --path .
  ```

  The first run of a fresh checkout needs the class cache once:
  `Godot --headless --path . --import`.

The game opens on the title screen with the field racing behind it. **Enter** (or **A**
on a gamepad) starts.

## Controls

| | Keyboard | Gamepad |
|---|---|---|
| Accelerate | W / Up | RT (analog: part trigger, part speed) |
| Brake, then reverse | S / Down | LT / B |
| Steer | A D / Left Right | left stick / D-pad |
| Drift (hop) | Space / Left Shift | A |
| Overdrive | E / Right Shift | X / LB |
| Respawn on the road | R | Back |
| Pause | Esc / P | Start |
| Mute / Fullscreen | M / F | |
| Start, race again | Enter | A / Start |
| Change track (title screen) | Left / Right, A / D | LB / RB, D-pad left / right |
| In the pause menu: restart race / quit to title | Backspace / Q | Y / Back |
| Settings (on the title screen and in the pause menu) | O | X |
| Quit the game (on the title screen) | Esc / Q | Back |

Esc or Back on the results screen returns to the title.

**Gamepad only.** The game is fully playable and quittable with a pad and no keyboard
(a handheld): A or Start starts, Start pauses and resumes, in the pause menu Y restarts
and Back returns to the title, and Back on the title screen quits. Any controller slot
works. Every prompt on screen (title card, controls table, pause and results cards,
Overdrive gauge, banners) shows the buttons of the device used last; a pad that is
connected, or turns up, before a key is pressed counts as used. The left stick steers
directly (keys and the D-pad wind the wheel on over a moment), the player's kart
rumbles (boosts, Overdrive, rail hits, landings, batteries), the race pauses by itself
when the game loses the focus, and driving back up the lap raises a WRONG WAY notice
that names the respawn button. An exported build opens fullscreen.

## Settings and 3D glasses

**O** (pad: **X**) on the title screen or in the pause menu opens the settings; both
cards show the prompt. Up / down selects a row (D-pad, left stick, arrow keys, W S),
left / right changes it (also A D; pad **A** or **Enter** steps to the next value), and
**B**, **Back**, **Start** or **Esc** closes it and returns to where you were: the
title, or the pause menu with the race still paused. Every change takes effect at
once and is saved when the menu closes (`user://settings.cfg`).

| Row | Values | |
|---|---|---|
| 3D SBS | OFF / FULL / HALF | side-by-side picture for 3D display glasses, see below |
| 3D DEPTH | LOW / MEDIUM / HIGH | strength of the 3D effect (only with 3D on) |
| SWAP EYES | OFF / ON | exchanges the two pictures, if near and far look the wrong way round (only with 3D on) |
| SCREEN | 1 .. N, with its size | moves the game to another screen, fullscreen or not |
| FULLSCREEN | ON / OFF | the same switch as the F key |
| DRIFT BUTTON | TAP / HOLD | TAP: press to drift, press again to boost. HOLD: hold to drift, let go to boost |
| VIBRATION | ON / OFF | gamepad rumble |
| SOUND | ON / MUTED | the same switch as the M key |

**3D glasses (XREAL and similar).** These glasses are a display. In their 3D mode they
show the left half of the picture to the left eye and the right half to the right eye:

- **FULL** is for glasses in 3D mode, where they are one display of **3840 x 1080**:
  the game draws two 1920 x 1080 pictures side by side, one per eye, at full sharpness.
- **HALF** is for a display that stays at **1920 x 1080** and stretches each half back
  to full width (XREAL One series): two pictures of 960 x 1080, squeezed.

To use them:

1. Put the glasses into 3D mode. **XREAL One series: press and hold the X button.
   XREAL Air / Air 2: hold the brightness-up button for about 3 seconds.** The glasses
   forget this when they lose power, so it is needed after every plug-in. The settings
   menu shows this line while 3D SBS is on.
2. The game has to be **fullscreen on the glasses' screen**: if the glasses are a
   second display, pick them with SCREEN, then set FULLSCREEN to ON.
3. Set 3D SBS to FULL (or HALF). If the picture looks inside out, SWAP EYES; if it
   strains the eyes, set 3D DEPTH to LOW.

## The two boosts

**Drift boost, three stages.** Press *Drift* once with the stick over to one side, a
little before the bend; there is nothing to hold (the DRIFT BUTTON setting changes that
to hold and let go: wherever this text says "press again", read "let go"). The kart hops (0.22 s: it keeps going straight and its nose
turns only about 6 degrees), lands almost straight, and eases into the drift: its slide
angle builds to 32 degrees over the next second, and its turn starts gentle and
tightens over the first half second (34 degrees turned after one second, 90 after 1.6). The
path never swings outward on the way in. In the drift the kart always
turns to the side it was started on: stick in tightens the arc (radius 25 m at top
speed), stick out widens it (125 m), neither straightens it. A charge builds from the
landing on, faster when you steer into the drift, and passes three stages, shown by
the spark colour and the arc around the speedometer:

| Stage | Colour | Charge (steering neutral) | Boost on the second press |
|---|---|---|---|
| SPARK | cyan | 0.9 s | x1.25 for 0.7 s |
| SURGE | yellow | 1.3 s | x1.30 for 1.3 s |
| PLASMA | magenta | 2.0 s | x1.36 for 2.0 s |

Press *Drift* again to fire the boost of the stage you reached. The nose stays where it
points and the path comes round to it over the next second; a new drift can be chained
on straight away, to either side. SPARK takes a real drift of about a second,
SURGE half a long corner, PLASMA most of the hairpin or of a long sweeper (Capacitor
Curve, Undercurrent). Touching a rail, a real knock from another kart, or dropping
under 55 % of top speed ends the drift and pays nothing; the next press is a new hop. Boost pads on the road (lime chevrons) give x1.30
for a second. A throttle press in the last 0.45 s before GO gives a rocket start.

The feel of the drift is a handful of numbers in `kart/kart_tuning.gd`, each with a
comment saying which way to turn it: *eases in sooner or later* `drift_slide_ease` (how fast
the angle builds), `drift_entry_bonus` (negative: how gentle the turn starts) and
`drift_bonus_decay` (how fast it tightens); *turns tighter or wider* `drift_yaw` (and
`drift_out_share` for the widest drift); *more or less sideways* `drift_slide_target`
(`hop_yaw_scale` for the angle at the landing); *stages sooner or later* `drift_thresholds`. To see what a change
does before playing it:

```sh
Godot --headless --path . --script res://kart/tools/drift_curves.gd -- tune.drift_yaw=1.8
Godot --headless --path . --script res://kart/tools/drift_corners.gd -- hand=1
```

**Overdrive.** The meter in the bottom-left corner is charged only by batteries:

- **Cell** — small, green: **+15 %**
- **Power Cell** — large, gold, with a beacon: **+30 %**. On Coilspire five per lap: two
  on the set pieces (the top of the loop, mid-air over the Spark Gap) and three on risky
  lines (against the rail round the Coilspire, on the open edge of Live Wire, deep in the
  hairpin apex). On Neo Taipei six: the top of the Ferris loop, mid-air over the
  Skyway's gap, the open edge of the Koi Bridge, against the inner rail of the Riverside
  Sweep, a chicane apex in Market Street and deep in the Dragon Hairpin

**The fork in the Night Market.** About 90 m before it, arrows painted on the road
point MARKET left and SKYWAY right; keep to that half of the road and the kart takes
that branch (until the two roads part, you can still change your mind by crossing the
dashed line). **Market Street** is safe and has more Cells; the **Lantern Skyway** is a
touch quicker for a clean run and has the mid-air Power Cell, but its gap needs about
110 km/h and its roof has no rails. The computer karts pick a branch per lap, the
better ones the Skyway more often.

At 100 % press *Overdrive*: +55 % top speed on top of any other boost and double
acceleration, draining the meter over 5 seconds. Batteries collected while it runs
extend it. A battery is gone for 6 seconds after anyone takes it; the computer karts
take them too, though each only goes for a share of them.

The fastest computer kart (OHM) is beaten by drifting the bends and spending Overdrive
well. Driving cleanly without either lands you mid-pack.

## Building and releases

### Automated GitHub Releases

Push a version tag (`v*`) or run the **Release Binaries** workflow manually in GitHub
Actions (`.github/workflows/release.yml`):

```sh
git tag v1.0.0
git push origin v1.0.0
```

The workflow runs the full headless test suite (`tools/test.sh`), exports and smoke-tests
native binaries on **Windows** (`x86_64` + `arm64`), **Linux** (`x86_64` + `arm64`), and
**macOS** (Universal `arm64` + `x86_64` `.dmg`), generates `SHA256SUMS.txt`, and publishes
the GitHub Release automatically. Running **Release Binaries** manually with an empty tag
performs a dry-run build and uploads downloadable workflow artifacts without creating a
release.

Optional code-signing secrets (not required; macOS builds are ad-hoc signed by default):

- **macOS Developer ID & notarization:** `MACOS_SIGNING_CERT_P12_BASE64`,
  `MACOS_SIGNING_CERT_PASSWORD`, `MACOS_SIGNING_IDENTITY`, and (for notarization)
  `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_SPECIFIC_PASSWORD`.
- **Windows Authenticode:** `WINDOWS_CERT_PFX_BASE64`, `WINDOWS_CERT_PASSWORD`.

### Local builds

```sh
tools/export.sh all          # Windows (x86_64, arm64), Linux (x86_64, arm64), macOS
tools/export.sh linux        # single target: windows | windows-arm64 | linux | linux-arm64 | macos
tools/export_windows.sh      # -> build/windows/VOLTLINE.exe (one file, game data embedded)
```

On Windows PowerShell:

```powershell
.\tools\export.ps1 -Target windows
.\tools\export.ps1 -Target all -GodotPath C:\path\to\Godot_v4.7.2-stable_win64_console.exe
```

Local exports need the Godot 4.7.2 export templates (`Godot_v4.7.2-stable_export_templates.tpz`
from the Godot download page) installed for your OS (`export_presets.cfg` defines all five
presets). On Windows the game renders with Vulkan (Forward+), falling back to Direct3D 12
and then OpenGL.

## Tests

```sh
tools/test.sh                # import + every tests/test_*.gd headless (about 10 minutes)
tools/test.sh . race_        # only the tests whose file name contains "race_"
```

A test is a script run with `Godot --headless --path . --script res://tests/<name>.gd`
that prints `TEST <name>: PASS`. The race tests:

- `test_race_taipei` — the same on Neo Taipei, two seeds: everyone finishes, both
  branches of the fork are used, falls stay rare, every battery is reachable.
- `test_race_fork`, `test_kart_ai_fork`, `test_kart_fork`, `test_core_fork` — the fork on
  a small test circuit: karts change lap by where they drive with no jump in position or
  speed, laps and ranks count in main-lap metres, batteries and pads belong to their
  branch, the computer drivers choose and keep a branch, the race replays exactly.
- `test_race_levels` — the level select on the real `main.tscn`: changing track on the
  title, the race on the new track, the choice saved and restored.
- `test_level_taipei_*` — Neo Taipei's lap against its brief (`_layout`), the sky, the
  street and each piece of scenery, and the whole level (`_build`): nothing of the
  scenery inside the space the karts and the camera drive through, on either branch.
- `test_race_full` — six karts, three laps through `RaceManager.tick()`; prints the
  per-kart table; checks finishing, lap times, respawns, batteries, Overdrive, all three
  drift stages, ranks, every section driven on the road, and that a seed replays exactly.
- `test_race_flow` — title, countdown, race, finish, restart; pause; battery respawn
  timing; +15 % / +30 % going to the right kart; boost pads.
- `test_race_player` — a scripted player (throttle, steering, drift and Overdrive
  buttons only) earns SPARK, SURGE and PLASMA on three real corners, fills the meter,
  fires Overdrive and takes the jump.
- `test_race_balance` — a stand-in who drifts and uses Overdrive wins; one who does
  neither finishes 3rd or 4th.
- `test_race_main` — the real `main.tscn` headless, driven with real key events:
  the whole flow, and every signal reaching its sound and its HUD call.
- `test_race_gamepad`, `test_race_pad_drive`, `test_race_handheld` — the real
  `main.tscn` with gamepad events only: the menus and the way out, every driving
  control reaching the kart, and what a handheld needs (pad prompts everywhere, a pad
  that connects late, stick steering, pause on focus loss, WRONG WAY, exact restarts).
- `test_race_settings` — the settings file (defaults, round trip, broken files) and the
  settings menu on the real `main.tscn`, pad only and keyboard only: every row and what
  it does, nothing leaking into a paused race, and the settings coming back in a second
  run.
- `test_race_camera` — the chase camera over a whole lap: the kart stays in frame and
  never shrinks below two thirds of its normal size.

The drift has two of its own: `test_kart_drift` (the rules: hop, side lock, landing,
stages, payout, cancel, chained drifts, no jump of the direction of travel at a rail or
over a jump, the same on banked, looping and upside-down road) and
`test_kart_drift_feel` (the shape in numbers: path frozen during the hop, straight
until the slide is set, 90 degrees turned 1.1 to 1.4 s after the press, turn rates,
slide angle, nothing jumps, the release). `test_kart_view` checks what a drift looks
like: the hop, sparks from the landing, a camera that never snaps.
- `test_race_restarts`, `test_race_menu_fuzz`, `test_race_fuzz` — pause, restart and
  leave at every awkward moment; a random walk of every key and pad button through the
  menus; a clumsy driver in a full race.

The kart tests include `test_kart_fuzz` (a seeded clumsy driver with the physics
invariants checked every tick), `test_kart_gap_reverse` and `test_kart_rail_snap`.

Screenshots of the real game (opens a window for about 12 s per part):

```sh
VOLTLINE_AUTOPILOT=1 SHOT_PART=lap SHOT_DIR=/abs/dir \
  /Applications/Godot.app/Contents/MacOS/Godot --path . --audio-driver Dummy \
  --resolution 1280x720 --position 60,60 res://tests/shot_race_tour.tscn
```

`SHOT_PART` is `lap`, `boosts` or `finish`. `tests/shot_race_handheld.tscn` is the same
idea at 1920x1080 with the HUD in gamepad mode (parts in its header), and
`tests/shot_race_perf.tscn` prints what a frame costs the main thread. Environment switches for automated runs
(normal play sets none): `VOLTLINE_AUTOPILOT=1` puts the player's kart on its AI,
`VOLTLINE_AUTOSTART=1` skips the title, `VOLTLINE_LEVEL=neo_taipei` starts on that track, `VOLTLINE_QUIT_AFTER=<seconds>` prints the frame
time and quits, `VOLTLINE_VSYNC=0` switches vsync off for that measurement. Runs with
one of the first three (or `VOLTLINE_WINDOWED=1`), the screenshot scenes and all
headless runs leave your settings file alone (they start from the defaults and save
nothing); `VOLTLINE_SETTINGS=<file>` gives a run a settings file of its own. `SHOT_PART=settings` of the handheld tour shows the settings menu.

## Map of the code

`DESIGN.md` is the architecture contract: conventions, APIs and tuning numbers.

| Folder | What is in it |
|---|---|
| `main.tscn`, `main.gd` | The game: builds everything, the flow (title, countdown, race, results), menu keys, the settings menu's input, applying the settings |
| `core/` | `TrackPath` (the sampled road and its coordinate system), `TrackBuilder` (the turtle that lays track), `TrackFork` (a road that splits and rejoins), `Wire` (the wireframe look: meshes, materials, shaders), `GameSettings` (the settings and their file), `GameWindow` (fullscreen, screens), `StereoRig` (side-by-side picture for 3D glasses) |
| `level/` | `Level` builds a level by id from `LevelCatalog`. Coilspire Circuit: `coilspire_layout.gd` (the lap and what sits on it), `track_mesher.gd`, `scenery.gd`, `sky.gd`. Shared: `battery.gd`, `LevelMat` (materials, the cel-shading ones too), `WireBuf` / `ToonBuf` (geometry buffers), `StrokeFont` (lettering) and the shaders |
| `level/taipei/` | Neo Taipei: `taipei_layout.gd` (both laps of the fork, placements), `taipei_dresser.gd` (puts the pieces together), `taipei_sky.gd`, and one file per piece: `taipei_street`, `_temple`, `_garden`, `_market`, `_landmarks`, `_city` (with their `street_*`, `temple_*` ... helpers); `level/tools/taipei_report.gd` prints the lap's tables and solves its closing numbers |
| `kart/` | `Kart` (physics in track coordinates, drift, boosts, Overdrive), `KartTuning` (every number), `KartModel`, `KartFx`, `ChaseCamera`, `PlayerDriver`, `AIDriver`, `GameInput` |
| `race/` | `RaceManager` (grid, countdown, laps, ranks, finish, pads, kart-to-kart bumps), `BatteryField` (pickups and their 6 s respawn), `RaceRoster` (the six racers and their pace), `ScriptDriver` (scripted player), `FrameMeter`; `race/tools/` holds the tuning tools |
| `ui/` | `Hud`: gauges, minimap, countdown, banners, title / results / pause / settings cards, all vector-drawn; `SettingsMenu`: the rows of the settings menu and what they say |
| `audio/` | `AudioDirector`: every sound and the music, synthesised at start-up |
| `tests/` | `test_*.gd` headless tests, `shot_*.tscn` windowed screenshot scenes |
| `tools/test.sh` | The test runner |

Tuning the field: `race/race_roster.gd` holds each computer kart's skill, top speed,
battery appetite and rest. `race/tools/calibrate.gd` runs whole races headless and
prints the table (`-- human=casual|ace|auto seed=N runs=N level=neo_taipei`); `race/tools/solo_probe.gd`
times one kart section by section.
