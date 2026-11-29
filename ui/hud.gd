class_name Hud
extends CanvasLayer
## VOLTLINE's heads-up display, menus and overlays, all vector-drawn (see HudDraw).
##
##   var hud := Hud.new()
##   add_child(hud)
##   hud.bind(race, player_kart, track)
##   hud.auto_wire()            # optional: battery popups and banners from signals
##
## Duck-typed: `race` and `player_kart` can be any objects with the property names of
## DESIGN.md sections 6 and 8; the Kart and RaceManager classes are never named. The
## HUD polls those properties every frame, so nothing has to be pushed into it except
## the calls of the public API below.
##
## This script holds the state and the timing; the drawing is done by three painters
## (hud_gauges.gd, hud_overlay.gd, hud_cards.gd) that read the fields marked "view".

const Gauges := preload("res://ui/hud_gauges.gd")
const Overlay := preload("res://ui/hud_overlay.gd")
const Cards := preload("res://ui/hud_cards.gd")

## RaceManager.State values (DESIGN.md section 8).
const STATE_NONE := -1
const STATE_TITLE := 0
const STATE_COUNTDOWN := 1
const STATE_RACING := 2
const STATE_FINISHED := 3

## What the Overdrive gauge is showing.
enum Gauge { CHARGING, READY, ACTIVE }

const POPUP_LIFE := 1.4
const BANNER_LIFE := 2.1
const BANNER_LIFE_QUEUED := 1.25
const GO_LIFE := 1.1
const OD_READY_TEXT := "OVERDRIVE READY"
const MAP_POINTS := 360
const MAP_TILT := 0.5            # radians the minimap camera leans back from straight down
const MAP_MIN_SPAN := 6.0        # metres of height from the dimmest to the brightest road, at least: a flat street is one tone
const MAP_ALT := Color("#91a1ff")   # the other branch of a fork on the minimap: the lap's cyan three quarters of the way to violet

# --- texts the game may change -------------------------------------------------------
var game_title: String = "VOLTLINE"
var track_title: String = "Coilspire Circuit"
var track_count: int = 1          # how many tracks there are to choose from: with more than one the title card shows the selector
var tagline: String = "ANTI-GRAVITY KART RACING"
var title_prompt: String = "PRESS  ENTER  TO  START"
var results_prompt: String = "PRESS  ENTER  TO  RACE  AGAIN"
var pause_prompt: String = "PRESS  ESC  OR  P  TO  RESUME"
var overdrive_key: String = "E"
var drift_key: String = "SPACE"
var respawn_key: String = "R"
var settings_key: String = "O"    # what opens the settings menu: named on the title and the pause card
var pad_mode: bool = false        # true: the cards show gamepad buttons, not keys
var drift_hold: bool = false      # true: the drift button is held, not tapped (the title card words it so)

# --- view: read by the painters ----------------------------------------------------
var race: Object
var kart: Object
var track: TrackPath
var time: float = 0.0             # UI clock; keeps running while paused
var frames_drawn: int = 0         # incremented by every painter _draw()

var state: int = STATE_NONE
var hud_a: float = 0.0            # racing HUD opacity
var total_laps: int = 3
var kart_count: int = 0
var race_time: float = 0.0
var lap: int = 0
var rank: int = 1
var rank_t: float = 9.0           # seconds since the rank changed
var rank_gain: int = 0            # +1 = moved up, -1 = lost a place
var lap_t: float = 9.0
var best_lap: float = -1.0
var last_lap: float = -1.0
var best_t: float = 9.0           # seconds since the best lap improved
var speed_kmh: float = 0.0        # eased for display
var top_kmh: float = 144.0
var boost_time: float = 0.0
var boost_max: float = 1.0
var boost_color: Color = HudDraw.LIME
var boost_label: String = "BOOST"
var boost_a: float = 0.0

var od_charge: float = 0.0        # the kart's meter
var od_shown: float = 0.0         # what the gauge displays (eases up to od_charge)
var od_active: bool = false
var od_ready: bool = false
var od_ready_t: float = 0.0       # seconds in the READY state
var od_active_t: float = 0.0
var od_fx: float = 0.0            # 0..1 screen-edge effect while active
var od_gain_color: Color = HudDraw.CELL
var od_gain_t: float = 9.0        # seconds since the last popup_charge()
var popups: Array[Dictionary] = []          # {kind, t, lift}

var drift_dir: int = 0
var drift_stage: int = 0
var drift_level: float = 0.0
var drift_a: float = 0.0          # 0 idle .. 1 drifting
var stage_t: Array[float] = [9.0, 9.0, 9.0]     # seconds since each stage lit
var release_t: float = 9.0        # seconds since a charged drift was released
var release_stage: int = 0

var respawn_a: float = 0.0        # opacity of the RESPAWNING notice
var respawning: bool = false
var wrong_way: bool = false       # set by the game while the player drives back up the lap
var wrong_way_a: float = 0.0      # opacity of the WRONG WAY notice

var count_n: int = 0              # 3, 2, 1 or 0 = nothing
var count_t: float = 0.0
var go_t: float = 9.0             # seconds since GO

var banner: String = ""
var banner_color: Color = Color.WHITE
var banner_t: float = 0.0
var banner_life: float = BANNER_LIFE

var title_a: float = 0.0
var results_a: float = 0.0
var results_t: float = 0.0
var results_rows: Array = []
var pause_a: float = 0.0
var settings_a: float = 0.0
var settings_rows: Array = []     # the settings card's list, see set_settings()
var settings_index: int = 0       # ...its selected row
var settings_hint: PackedStringArray = PackedStringArray()     # ...and the explanation under it

var map_pts: PackedVector2Array = PackedVector2Array()     # minimap polyline, unit square
var map_cols: PackedColorArray = PackedColorArray()
var map_start: PackedVector2Array = PackedVector2Array()   # the start line, two points
var map_branches: Array[PackedVector2Array] = []           # the other branch of every fork of the track, split to merge, same square
var map_branch_cols: Array[PackedColorArray] = []          # ...and its colours

# --- private ---------------------------------------------------------------------------
var _title_mode: int = 0          # 0 follow race.state, 1 forced on, -1 forced off
var _results_on: bool = false
var _pause_on: bool = false
var _settings_on: bool = false
var _banner_queue: Array[Dictionary] = []
var _banner_min: float = 0.0             # seconds the banner on screen stays up even when others wait (flash_banner's min_life)
var _prev_boost: float = 0.0
var _prev_od_active: bool = false
var _map_centre: Vector3 = Vector3.ZERO
var _map_scale: float = 1.0
var _map_mid: Vector2 = Vector2.ZERO
var _map_cos: float = 1.0
var _map_sin: float = 0.0
var _gauges: HudLayer
var _overlay: HudLayer
var _cards: Array[HudLayer] = []
var _warm_size: Vector2 = Vector2.ZERO      # canvas size the big lettering was last rasterised for


func _init() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS     # the pause card must animate while paused
	_gauges = Gauges.new()
	_overlay = Overlay.new()
	for kind: int in [Cards.TITLE, Cards.RESULTS, Cards.PAUSE, Cards.SETTINGS]:
		var card: HudLayer = Cards.new()
		card.set("kind", kind)
		_cards.append(card)
	var layers: Array[HudLayer] = [_gauges, _overlay]
	layers.append_array(_cards)
	for l in layers:
		l.hud = self
		l.visible = false
		add_child(l)


func _process(delta: float) -> void:
	advance(delta)


# ---------------------------------------------------------------------------
# public API (DESIGN.md section 9)
# ---------------------------------------------------------------------------

## race: RaceManager-like, player_kart: Kart-like (both may be null to unbind).
func bind(race_obj: Object, player_kart: Object, track_path: TrackPath) -> void:
	race = race_obj
	kart = player_kart
	if track_path != track or map_pts.is_empty():
		track = track_path
		_build_minimap()            # 4 ms: only for a track it has not drawn yet
	state = STATE_NONE
	_reset_kart_view()
	_poll(0.0)
	od_shown = od_charge


## Title card. Until this is called the card simply follows race.state == TITLE.
func show_title(on: bool) -> void:
	_title_mode = 1 if on else -1


## rows: [{place, name, time, best_lap, is_player, color}], best first. A negative
## time means "did not finish".
func show_results(rows: Array) -> void:
	results_rows = rows.duplicate(true)
	if not _results_on:
		results_t = 0.0
	_results_on = true


func hide_results() -> void:
	_results_on = false


## Pause card. It also shows by itself whenever race.paused is true.
func show_pause(on: bool) -> void:
	_pause_on = on


## Settings card. It stands in for the card it was opened over (title or pause), which
## fades out under it and comes back when it goes; what is_title_visible() and
## is_pause_visible() say does not change.
func show_settings(on: bool) -> void:
	_settings_on = on


## What the settings card shows. rows: [{label, value, enabled, arrows}], top to bottom
## (enabled false = dimmed; arrows = the value can be changed); selected: the row the
## player is on; hint: the lines of explanation under the list (two at most).
func set_settings(rows: Array, selected: int, hint: PackedStringArray) -> void:
	settings_rows = rows
	settings_index = selected
	settings_hint = hint


## Queues a banner in the top strip of the screen, between the position and the lap
## plates ("FINAL LAP", section names). A banner identical to the one showing or
## waiting is ignored. min_life: once it is up it stays at least this long, even when
## others are waiting (they normally cut it short).
func flash_banner(text: String, color := Color.WHITE, min_life: float = 0.0) -> void:
	if text.is_empty():
		return
	if banner == text and banner_t < banner_life:
		return
	for b in _banner_queue:
		if b.text == text:
			return
	if _banner_queue.size() >= 3:
		_banner_queue.pop_front()
	_banner_queue.append({"text": text, "color": color, "min": min_life})
	if not banner.is_empty():
		# something is waiting: the banner on screen makes way sooner (not before the
		# time it was promised)
		banner_life = minf(banner_life, maxf(maxf(BANNER_LIFE_QUEUED, banner_t + 0.4), _banner_min))


## "+15%" (kind 0, Cell, green) or "+30%" (kind 1, Power Cell, gold) next to the
## Overdrive gauge. A repeat of the same kind within 50 ms is ignored.
func popup_charge(kind: int) -> void:
	var k := 1 if kind == 1 else 0
	for p in popups:
		if p.kind == k and p.t < 0.05:
			return
	for p in popups:
		p.lift += 46.0
	popups.append({"kind": k, "t": 0.0, "lift": 0.0})
	if popups.size() > 4:
		popups.pop_front()
	od_gain_color = HudDraw.POWER if k == 1 else HudDraw.CELL
	od_gain_t = 0.0


# ---------------------------------------------------------------------------
# extras
# ---------------------------------------------------------------------------

## Optional wiring by signal name: the kart's battery_collected -> popup_charge, the
## race's section_entered / lap_completed / kart_finished -> banners (without a race
## lap_completed signal, the kart's own lap_completed(lap, lap_time) is used). Uses the
## objects given to bind(). Safe to call more than once, harmless next to manual calls.
func auto_wire() -> void:
	if kart != null:
		_link(kart, &"battery_collected", _on_battery)
	if race != null:
		_link(race, &"section_entered", _on_section)
		_link(race, &"lap_completed", _on_lap)
		_link(race, &"kart_finished", _on_finished)
	if kart != null and (race == null or not race.has_signal(&"lap_completed")):
		_link(kart, &"lap_completed", _on_own_lap)          # the kart's own (lap, lap_time)


## One frame: polls the race and the kart, advances every animation, requests a
## redraw. _process() calls it; tests call it directly with a fixed dt.
func advance(dt: float) -> void:
	time += dt
	if race != null and not is_instance_valid(race):
		race = null
	if kart != null and not is_instance_valid(kart):
		kart = null
	# game-side animation holds while the pause card is up or the tree is paused
	var paused := is_pause_visible() or (is_inside_tree() and get_tree().paused)
	_poll(0.0 if paused else dt)
	_animate(dt, 0.0 if paused else dt)
	_gauges.visible = hud_a > 0.01
	_gauges.modulate.a = hud_a * (1.0 - settings_a)     # the settings card is wide: no gauges poking out from under it
	# The countdown digits, GO! and the banner letters are big: the first time one is
	# drawn at a new canvas size its glyphs are rasterised, which costs several
	# milliseconds. That is done here, once per size, behind a card (the title, on a
	# normal start), and not on the frame the lights go out.
	var warm := _overlay.size != _warm_size and _overlay.size.x >= 16.0
	if warm:
		_warm_size = _overlay.size
		_overlay.set("warm_up", true)
	_overlay.visible = warm or count_n > 0 or go_t < GO_LIFE or not banner.is_empty() or respawn_a > 0.01 or wrong_way_a > 0.01
	_overlay.modulate.a = 1.0 - maxf(maxf(title_a, results_a), maxf(pause_a, settings_a))     # no banners across the cards
	var alphas: Array[float] = [title_a, results_a, pause_a, settings_a]
	for i in _cards.size():
		_cards[i].visible = alphas[i] > 0.01
		_cards[i].modulate.a = alphas[i]
	# the painters repaint what has changed (HudLayer.refresh)
	if _gauges.visible:
		_gauges.refresh()
	if _overlay.visible:
		_overlay.refresh()
	for c in _cards:
		if c.visible:
			c.refresh()


func gauge_mode() -> Gauge:
	if od_active:
		return Gauge.ACTIVE
	return Gauge.READY if od_ready else Gauge.CHARGING


## "3", "2", "1", "GO!" or "".
func countdown_text() -> String:
	if count_n > 0:
		return str(count_n)
	return "GO!" if go_t < GO_LIFE else ""


func is_title_visible() -> bool:
	if _title_mode != 0:
		return _title_mode > 0
	return state == STATE_TITLE


func is_results_visible() -> bool:
	return _results_on


func is_pause_visible() -> bool:
	if _pause_on:
		return true
	return race != null and is_instance_valid(race) and _num(race, &"paused", 0.0) > 0.5


func is_settings_visible() -> bool:
	return _settings_on


## True while the gauges (speed, lap, Overdrive ...) are meant to be on screen.
func is_racing_hud_visible() -> bool:
	return race != null and kart != null and state >= STATE_COUNTDOWN and state <= STATE_FINISHED \
			and not is_title_visible() and not _results_on


func pending_banners() -> int:
	return _banner_queue.size()


## Takes a banner that begins with `prefix` off the screen (it fades out at once) and
## out of the queue.
func retire_banner(prefix: String) -> void:
	_retire_banner(prefix)


func _retire_banner(prefix: String) -> void:
	if banner.begins_with(prefix):
		banner_life = minf(banner_life, banner_t + 0.3)
	var i := 0
	while i < _banner_queue.size():
		if str(_banner_queue[i].text).begins_with(prefix):
			_banner_queue.remove_at(i)
		else:
			i += 1


## Canvas size in HUD units (1600 x 900 or larger), as of the last gauge redraw.
func canvas_units() -> Vector2:
	return Vector2(_gauges.w, _gauges.h)


## The rect the gauges are laid out in (HUD units, margins taken off; at most 2:1).
func safe_rect() -> Rect2:
	return Rect2(_gauges.x0, _gauges.y0, _gauges.x1 - _gauges.x0, _gauges.y1 - _gauges.y0)


## World position -> minimap position in a unit square centred on (0, 0).
func map_point(world: Vector3) -> Vector2:
	return (_map_raw(world) - _map_mid) * _map_scale


## Compass direction (radians about world up) the minimap is viewed from.
func map_yaw() -> float:
	return atan2(_map_sin, _map_cos)


## Where a kart-like object is on the minimap: at its s and x on the lap it is on. That
## is its own `track` when it has one (on the other branch of a fork, the fork's alt
## lap, whose metres its s then counts) and the bound track otherwise.
func map_kart(k: Object) -> Vector2:
	if track == null or k == null:
		return Vector2.ZERO
	var lap := track
	var own: Variant = k.get(&"track")
	if own is TrackPath:
		lap = own
	return map_point(lap.to_world(_num(k, &"s", 0.0), _num(k, &"x", 0.0), 0.0))


# ---------------------------------------------------------------------------
# polling
# ---------------------------------------------------------------------------

static func _num(obj: Object, prop: StringName, fallback: float) -> float:
	var v: Variant = obj.get(prop)
	if v == null:
		return fallback
	return float(v)


func _reset_kart_view() -> void:
	rank_t = 9.0
	lap_t = 9.0
	best_t = 9.0
	best_lap = -1.0
	last_lap = -1.0
	release_t = 9.0
	stage_t = [9.0, 9.0, 9.0]
	boost_a = 0.0
	_prev_boost = 0.0
	_prev_od_active = false
	od_ready = false
	respawning = false
	popups.clear()
	count_n = 0
	go_t = 9.0
	banner = ""
	banner_t = 0.0
	banner_life = BANNER_LIFE
	_banner_min = 0.0
	_banner_queue.clear()
	wrong_way = false
	if kart != null:
		rank = int(_num(kart, &"rank", 1.0))
		lap = int(_num(kart, &"lap", 0.0))


func _poll(dt: float) -> void:
	var new_state := STATE_NONE
	if race != null:
		new_state = int(_num(race, &"state", STATE_NONE))
		total_laps = maxi(int(_num(race, &"total_laps", 3.0)), 1)
		race_time = _num(race, &"race_time", 0.0)
		var karts: Variant = race.get(&"karts")
		kart_count = (karts as Array).size() if karts is Array else 0
	if new_state != state:
		if state == STATE_COUNTDOWN and new_state == STATE_RACING:
			go_t = 0.0
		state = new_state
	_poll_countdown()
	if kart == null:
		return

	top_kmh = maxf(_num(kart, &"top_speed", 40.0) * 3.6, 1.0)
	var kmh := absf(_num(kart, &"speed", 0.0)) * 3.6
	speed_kmh += (kmh - speed_kmh) * (1.0 - exp(-dt * 14.0)) if dt > 0.0 else 0.0

	var new_rank := maxi(int(_num(kart, &"rank", 1.0)), 1)
	if new_rank != rank:
		rank_gain = 1 if new_rank < rank else -1
		rank_t = 0.0
		rank = new_rank
	var new_lap := int(_num(kart, &"lap", 0.0))
	if new_lap != lap:
		if new_lap > lap and new_lap > 1:
			lap_t = 0.0
		lap = new_lap
	_poll_lap_times()

	# boost timer; an optional boost_kind / boost_stage on the kart says what is running
	boost_time = maxf(_num(kart, &"boost_time", 0.0), 0.0)
	var rose := boost_time > _prev_boost + 0.05
	var kind_v: Variant = kart.get(&"boost_kind")
	var kind := StringName(kind_v) if (kind_v is StringName or kind_v is String) else &""
	var kind_stage := clampi(int(_num(kart, &"boost_stage", 0.0)), 0, 3)

	# drift
	var dir := int(_num(kart, &"drift_dir", 0.0))
	var stage := clampi(int(_num(kart, &"drift_stage", 0.0)), 0, 3)
	if drift_dir != 0 and dir == 0 and drift_stage > 0:
		# the slide ended with a stage in hand: cashed in if a boost started with it,
		# otherwise it was cancelled (a wall, a fall) and there is nothing to celebrate
		var cashed := rose or (kind == &"drift" and kind_stage == drift_stage and boost_time > 0.0)
		if cashed:
			release_stage = drift_stage
			release_t = 0.0
	if stage > drift_stage:
		for i in range(drift_stage, stage):
			stage_t[i] = 0.0
	drift_dir = dir
	drift_stage = stage if dir != 0 else 0
	drift_level = clampf(_num(kart, &"drift_level", float(stage)), 0.0, 3.0) if dir != 0 else 0.0

	if rose:
		boost_max = boost_time
	if boost_time > 0.0 and kind != &"":
		_style_boost(kind, kind_stage)
	elif rose:
		# no kind on offer: a boost right after a cashed drift is that drift's
		_style_boost(&"drift" if (release_t < 0.25 and release_stage > 0) else &"pad", release_stage)
	boost_max = maxf(boost_max, boost_time)
	_prev_boost = boost_time

	respawning = _num(kart, &"respawning", 0.0) > 0.5

	# overdrive
	od_charge = clampf(_num(kart, &"overdrive_charge", 0.0), 0.0, 1.0)
	od_active = _num(kart, &"overdrive_active", 0.0) > 0.5
	if od_active and not _prev_od_active:
		od_active_t = 0.0
		_retire_banner(OD_READY_TEXT)       # it has been pressed: stop asking for it
	_prev_od_active = od_active
	var ready := od_charge >= 0.999 and not od_active
	if ready and not od_ready:
		od_ready_t = 0.0
		if dt > 0.0:
			# the gauge sits in a corner: say it once at the top of the screen too
			flash_banner("%s   ·   PRESS %s" % [OD_READY_TEXT, overdrive_key], HudDraw.VIOLET)
	od_ready = ready


func _style_boost(kind: StringName, stage: int) -> void:
	if kind == &"drift" and stage >= 1 and stage <= 3:
		boost_color = HudDraw.STAGE[stage - 1]
		boost_label = HudDraw.STAGE_NAMES[stage - 1]
	elif kind == &"start":
		boost_color = HudDraw.CELL
		boost_label = "START"
	else:
		boost_color = HudDraw.LIME
		boost_label = "BOOST"


func _poll_countdown() -> void:
	var n := 0
	if state == STATE_COUNTDOWN and race != null:
		var left := _num(race, &"countdown", 0.0)
		if left > 0.0 and left <= 3.0:
			n = clampi(int(ceil(left)), 1, 3)
	if n != count_n:
		count_n = n
		count_t = 0.0


func _poll_lap_times() -> void:
	var times: Variant = kart.get(&"lap_times")
	if not (times is Array):
		return
	var list: Array = times
	var best := -1.0
	for t: Variant in list:
		var v := float(t)
		if v > 0.0 and (best < 0.0 or v < best):
			best = v
	last_lap = float(list[list.size() - 1]) if not list.is_empty() else -1.0
	if best > 0.0 and (best_lap < 0.0 or best < best_lap - 0.0005):
		best_t = 0.0
	best_lap = best


# ---------------------------------------------------------------------------
# animation
# ---------------------------------------------------------------------------

## dt: UI time, always running. gdt: game time, zero while the pause card is up.
func _animate(dt: float, gdt: float) -> void:
	hud_a = _approach(hud_a, 1.0 if is_racing_hud_visible() else 0.0, dt * 4.0)
	# the settings card takes the place of the title or the pause card under it
	title_a = _approach(title_a, 1.0 if (is_title_visible() and not _settings_on) else 0.0, dt * (9.0 if _settings_on else 3.5))
	results_a = _approach(results_a, 1.0 if _results_on else 0.0, dt * 4.0)
	pause_a = _approach(pause_a, 1.0 if (is_pause_visible() and not _settings_on) else 0.0, dt * 9.0)
	settings_a = _approach(settings_a, 1.0 if _settings_on else 0.0, dt * 9.0)
	results_t += dt

	rank_t += gdt
	lap_t += gdt
	best_t += gdt
	release_t += gdt
	for i in 3:
		stage_t[i] += gdt
	count_t += gdt
	go_t += gdt
	od_ready_t += gdt
	od_active_t += gdt
	od_gain_t += gdt
	drift_a = _approach(drift_a, 1.0 if drift_dir != 0 else 0.0, gdt * 8.0)
	boost_a = _approach(boost_a, 1.0 if boost_time > 0.0 else 0.0, gdt * 7.0)
	od_fx = _approach(od_fx, 1.0 if od_active else 0.0, gdt * 5.0)
	respawn_a = _approach(respawn_a, 1.0 if (respawning and is_racing_hud_visible()) else 0.0, gdt * 8.0)
	wrong_way_a = _approach(wrong_way_a, 1.0 if (wrong_way and not respawning and is_racing_hud_visible()) else 0.0, gdt * 6.0)

	# the gauge fills quickly toward the real charge and follows it straight down
	if od_shown < od_charge:
		od_shown = minf(od_charge, od_shown + gdt * 0.75)
	else:
		od_shown = od_charge

	var i := 0
	while i < popups.size():
		popups[i].t += gdt
		if popups[i].t >= POPUP_LIFE:
			popups.remove_at(i)
		else:
			i += 1

	if not banner.is_empty():
		banner_t += dt
		if banner_t >= banner_life:
			banner = ""
	# banners wait their turn behind the countdown and GO, which use the same space
	var centre_busy := state == STATE_COUNTDOWN or go_t < GO_LIFE
	if banner.is_empty() and not _banner_queue.is_empty() and not centre_busy:
		var next: Dictionary = _banner_queue.pop_front()
		banner = next.text
		banner_color = next.color
		banner_t = 0.0
		_banner_min = float(next.get("min", 0.0))
		banner_life = maxf(BANNER_LIFE if _banner_queue.is_empty() else BANNER_LIFE_QUEUED, _banner_min)


static func _approach(v: float, target: float, step: float) -> float:
	return move_toward(v, target, step)


# ---------------------------------------------------------------------------
# minimap
# ---------------------------------------------------------------------------

## Projects the centre line once. The view is a top view leaned back by MAP_TILT, so
## loops and stacked decks read as shapes instead of collapsing onto one line, and it
## is turned to whichever compass direction shows the most of the lap. Higher road is
## drawn brighter; gaps are magenta. Where the track forks (DESIGN.md section 12) the
## other branch is a line of its own from the split to the merge, in the same view and
## the same square, so the map shows the road dividing and coming together again.
func _build_minimap() -> void:
	map_pts = PackedVector2Array()
	map_cols = PackedColorArray()
	map_start = PackedVector2Array()
	# new arrays, not the old ones emptied: the painter holds on to what it painted
	# last and repaints the map's track when these are no longer the same lines
	map_branches = []
	map_branch_cols = []
	_map_mid = Vector2.ZERO
	_map_scale = 1.0
	_map_cos = 1.0
	_map_sin = 0.0
	if track == null or track.count < 2:
		return
	var n := track.count
	var lo := track.pos[0]
	var hi := track.pos[0]
	for p in track.pos:
		lo = lo.min(p)
		hi = hi.max(p)
	var branches := _map_fork_branches()
	for b in branches:
		var alt: TrackPath = b[0]
		for j in range(int(b[1]), int(b[2]) + 1):
			lo = lo.min(alt.pos[j])
			hi = hi.max(alt.pos[j])
	_map_centre = (lo + hi) * 0.5
	var step := maxi(1, int(ceil(float(n) / MAP_POINTS)))
	var sample := PackedVector3Array()
	var i := 0
	while i < n:
		sample.append(track.pos[i])
		i += step
	for b in branches:
		var alt: TrackPath = b[0]
		i = int(b[1])
		while i <= int(b[2]):
			sample.append(alt.pos[i])
			i += step
	# pick the view direction that covers the most cells of a coarse grid; turning
	# away from "north up" has to earn it
	var best_yaw := 0.0
	var best_score := -1.0
	for k in 24:
		var yaw := TAU * k / 24.0
		var score := _map_coverage(sample, yaw) * (1.08 if k == 0 else 1.0)
		if score > best_score:
			best_score = score
			best_yaw = yaw
	_map_cos = cos(best_yaw)
	_map_sin = sin(best_yaw)
	var raw := PackedVector2Array()
	var raw_lo := Vector2(INF, INF)
	var raw_hi := Vector2(-INF, -INF)
	# a street that is flat but for a kerb's height is one tone: without a least span
	# its few centimetres would be spread from the dimmest to the brightest
	var span := maxf(hi.y - lo.y, MAP_MIN_SPAN)
	i = 0
	while i < n:
		var q := _map_raw(track.pos[i])
		raw.append(q)
		raw_lo = raw_lo.min(q)
		raw_hi = raw_hi.max(q)
		map_cols.append(_map_tone((track.pos[i].y - lo.y) / span, track.surface[i] != 0, false))
		i += step
	if track.closed:
		raw.append(raw[0])
		map_cols.append(map_cols[0])
	# the branches: the same step, the last sample always (it is where the branch is
	# back on the lap), and no closing point
	var branch_raw: Array[PackedVector2Array] = []
	for b in branches:
		var alt: TrackPath = b[0]
		var last := int(b[2])
		var line := PackedVector2Array()
		var cols := PackedColorArray()
		i = int(b[1])
		while true:
			var q := _map_raw(alt.pos[i])
			line.append(q)
			raw_lo = raw_lo.min(q)
			raw_hi = raw_hi.max(q)
			cols.append(_map_tone((alt.pos[i].y - lo.y) / span, alt.surface[i] != 0, true))
			if i >= last:
				break
			i = mini(i + step, last)
		branch_raw.append(line)
		map_branch_cols.append(cols)
	_map_mid = (raw_lo + raw_hi) * 0.5
	_map_scale = 1.0 / maxf(maxf(raw_hi.x - raw_lo.x, raw_hi.y - raw_lo.y), 0.001)
	for q in raw:
		map_pts.append((q - _map_mid) * _map_scale)
	for line in branch_raw:
		var pts := PackedVector2Array()
		for q in line:
			pts.append((q - _map_mid) * _map_scale)
		map_branches.append(pts)
	var half := track.half_width[0] * 1.6
	map_start.append(map_point(track.pos[0] - track.right[0] * half))
	map_start.append(map_point(track.pos[0] + track.right[0] * half))


## The other branch of every fork of the bound track, as [alt lap, first sample, last
## sample] of the lap that runs through it. Read from `track.forks` by name: each fork
## has `alt` (that lap) and `split_s` / `merge_alt` (where its branch leaves the common
## road and is back on it, in its own metres). The first sample is at or just before
## the split and the last at or just after the merge, so both are on the main lap too.
func _map_fork_branches() -> Array[Array]:
	var found: Array[Array] = []
	var forks: Variant = track.get(&"forks")
	if not (forks is Array):
		return found
	for f: Variant in (forks as Array):
		if not (f is Object):
			continue
		var fork: Object = f
		var lap: Variant = fork.get(&"alt")
		if not (lap is TrackPath):
			continue
		var alt: TrackPath = lap
		if alt.count < 2 or alt.ds <= 0.0:
			continue
		var first := maxi(int(floor(_num(fork, &"split_s", 0.0) / alt.ds)), 0)
		var last := mini(int(ceil(_num(fork, &"merge_alt", 0.0) / alt.ds)), alt.count - 1)
		if last > first:
			found.append([alt, first, last])
	return found


## The colour of a point of the minimap's lines: brighter and more solid the higher the
## road (`height` 0 .. 1 over the map's span of heights), magenta where there is no
## road. The other branch of a fork is as bright, in a tone of its own.
static func _map_tone(height: float, road: bool, branch: bool) -> Color:
	if not road:
		return Color(HudDraw.MAGENTA.r, HudDraw.MAGENTA.g, HudDraw.MAGENTA.b, 0.55)
	var col := (MAP_ALT if branch else HudDraw.CYAN).lerp(HudDraw.INK, 0.45 * height)
	return Color(col.r, col.g, col.b, 0.5 + 0.5 * height)


## Unscaled minimap projection: turn about world up, then lean the camera back.
func _map_raw(world: Vector3) -> Vector2:
	var p := world - _map_centre
	var xr := p.x * _map_cos + p.z * _map_sin
	var zr := p.z * _map_cos - p.x * _map_sin
	return Vector2(xr, zr * cos(MAP_TILT) - p.y * sin(MAP_TILT))


## How many cells of a 40 x 40 grid the lap touches when viewed from `yaw`.
func _map_coverage(sample: PackedVector3Array, yaw: float) -> float:
	_map_cos = cos(yaw)
	_map_sin = sin(yaw)
	var pts := PackedVector2Array()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in sample:
		var q := _map_raw(p)
		pts.append(q)
		lo = lo.min(q)
		hi = hi.max(q)
	var extent := maxf(maxf(hi.x - lo.x, hi.y - lo.y), 0.001)
	var seen := PackedByteArray()
	seen.resize(1600)
	seen.fill(0)
	var count := 0
	for q in pts:
		var gx := clampi(int((q.x - lo.x) / extent * 39.99), 0, 39)
		var gy := clampi(int((q.y - lo.y) / extent * 39.99), 0, 39)
		if seen[gy * 40 + gx] == 0:
			seen[gy * 40 + gx] = 1
			count += 1
	return float(count)


# ---------------------------------------------------------------------------
# auto_wire handlers
# ---------------------------------------------------------------------------

func _link(obj: Object, sig: StringName, target: Callable) -> void:
	if obj.has_signal(sig) and not obj.is_connected(sig, target):
		obj.connect(sig, target)


func _on_battery(kind: int, _charge: float) -> void:
	popup_charge(kind)


func _on_section(section_name: String) -> void:
	flash_banner(section_name.to_upper(), HudDraw.CYAN)


func _on_lap(who: Variant, lap_done: int, lap_time: float) -> void:
	if not is_same(who, kart):
		return
	if lap_done >= total_laps:
		return
	if lap_done == total_laps - 1:
		flash_banner("FINAL LAP", HudDraw.MAGENTA)
	else:
		flash_banner("LAP %d   %s" % [lap_done + 1, HudFormat.time_text(lap_time)], HudDraw.INK)


func _on_own_lap(lap_done: int, lap_time: float) -> void:
	_on_lap(kart, lap_done, lap_time)


func _on_finished(who: Variant, place: int) -> void:
	if is_same(who, kart):
		flash_banner("FINISH!   %s" % HudFormat.ordinal(place).to_upper(), HudDraw.LIME)
