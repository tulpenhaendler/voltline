extends HudLayer
## The racing HUD: position, lap and times, minimap, speedometer with boost timer, the
## Overdrive battery, the drift meter and the charge popups. Reads Hud's view fields.
##
## Layout (HUD units, see HudLayer). The middle of the screen and the bottom centre
## stay empty: that is where the road and the player's kart are.
##   top-left      position                 top-right     lap / time / best
##                                          right, middle minimap
##   bottom-left   Overdrive battery        bottom-right  speedometer, with the drift
##                 (popups rise above it)                 arc around it and the boost
##                                                        timer in its mouth
##
## The picture is cut into parts, one CanvasItem each (the children of the instance Hud
## creates, which itself draws nothing). A part is repainted only when what it shows
## has changed: Godot keeps the draw commands of an item that is not redrawn, so the
## plates, the minimap's track and the dial face cost no script time at all, and the
## rest only while it moves. refresh() does the comparing, once a frame.

const D := preload("res://ui/hud_draw.gd")

const CELLS := 10                 # Overdrive battery segments, 10 % each
const ARC_START := deg_to_rad(135.0)
const ARC_SWEEP := deg_to_rad(270.0)

## Draw order, bottom first.
const PARTS: Array[StringName] = [&"edge_fx", &"position", &"clock", &"clock_time", &"map_track", &"map_dots",
		&"dial_face", &"dial_live", &"overdrive", &"drift", &"popups"]

var part: StringName = &""        # which part this item paints; empty = the coordinator
var redraws: Dictionary = {}      # coordinator: part -> how often it was repainted

var _parts: Dictionary = {}       # coordinator: part -> HudLayer
var _sigs: Dictionary = {}        # coordinator: part -> what it showed when last painted


## Coordinator: repaints the parts whose picture has changed since they were painted.
func refresh() -> void:
	if part != &"":
		queue_redraw()
		return
	if not layout():
		return
	if _parts.is_empty():
		for p in PARTS:
			var item: HudLayer = (get_script() as GDScript).new()
			item.name = String(p)
			item.hud = hud
			item.set("part", p)
			add_child(item)
			_parts[p] = item
	for p in PARTS:
		var sig := _signature(p)
		if sig != _sigs.get(p):
			_sigs[p] = sig
			(_parts[p] as HudLayer).queue_redraw()
			redraws[p] = int(redraws.get(p, 0)) + 1


# Everything a part's picture depends on. The UI clock is in it while the part is
# animating, which makes it repaint every frame for exactly that long.
func _signature(p: StringName) -> Array:
	var now := hud.time
	match p:
		&"edge_fx":
			return [size, hud.od_fx, int(now * 14.0) if hud.od_fx > 0.01 else 0]
		&"position":
			return [size, hud.rank, hud.rank_gain, hud.kart_count, now if hud.rank_t < 1.0 else 0.0]
		&"clock":
			return [size, hud.lap, hud.total_laps, int(round(hud.best_lap * 1000.0)),
					now if (hud.best_t < 3.1 or hud.lap_t < 0.4) else 0.0]
		&"clock_time":
			return [size, int(round(hud.race_time * 1000.0))]
		&"map_track":
			return [size, hud.map_pts, hud.map_branches]
		&"map_dots":
			return [size, now]
		&"dial_face":
			return [size]
		&"dial_live":
			return [size, snappedf(hud.speed_kmh, 0.2), hud.top_kmh, hud.od_active, hud.boost_color, hud.boost_label,
					now if hud.boost_a > 0.01 else 0.0]
		&"overdrive":
			var mode := hud.gauge_mode()
			var moving := mode != Hud.Gauge.CHARGING or hud.od_gain_t < 0.65
			return [size, mode, hud.od_shown, hud.od_charge, hud.overdrive_key, hud.od_gain_color, now if moving else 0.0]
		&"drift":
			var moving := hud.drift_a > 0.0 or (hud.release_stage > 0 and hud.release_t < 0.85) \
					or hud.stage_t[0] < 0.5 or hud.stage_t[1] < 0.5 or hud.stage_t[2] < 0.5
			return [size, hud.drift_stage, hud.drift_dir, now if moving else 0.0]
		&"popups":
			return [size, hud.popups.size(), now if not hud.popups.is_empty() else 0.0]
	return [size, now]


func _draw() -> void:
	if part == &"" or not begin():
		return
	hud.frames_drawn += 1
	match part:
		&"edge_fx": _edge_fx()
		&"position": _position()
		&"clock": _clock()
		&"clock_time": _clock_time()
		&"map_track": _map_track()
		&"map_dots": _map_dots()
		&"dial_face": _dial_face()
		&"dial_live": _dial_live()
		&"overdrive": _overdrive()
		&"drift": _drift()
		&"popups": _popups()
	origin()


# ---------------------------------------------------------------------------
# position (top-left)
# ---------------------------------------------------------------------------

func _rank_color(rank: int) -> Color:
	match rank:
		1: return D.POWER
		2: return D.SILVER
		3: return D.BRONZE
	return D.INK


func _position() -> void:
	var col := _rank_color(hud.rank)
	var flash := 1.0 - smoothstep(0.0, 0.9, hud.rank_t)
	var accent := col
	if flash > 0.0:
		accent = col.lerp(D.CELL if hud.rank_gain > 0 else D.RED, flash)
	var r := Rect2(x0, y0, 240.0, 112.0)
	D.plate(self, r, accent, 16.0)
	D.text(self, Vector2(x0 + 20.0, y0 + 30.0), "POSITION", 20, D.DIM, D.LEFT, null, 0.0)
	var digits := str(hud.rank)
	var font := D.display_font()
	var dw := D.text_width(digits, 80, font)
	var pop := 1.0 + 0.35 * (1.0 - D.ease_out(hud.rank_t / 0.3))
	var anchor := Vector2(x0 + 22.0 + dw * 0.5, y0 + 75.0)
	pivot(anchor, pop)
	D.glow_text(self, Vector2(-dw * 0.5, 26.0), digits, 80, accent, accent, D.LEFT, font)
	origin()
	D.text(self, Vector2(x0 + 28.0 + dw, y0 + 69.0), HudFormat.ordinal_suffix(hud.rank), 32, accent, D.LEFT, font, 0.0)
	if hud.kart_count > 0:
		D.text(self, Vector2(r.end.x - 20.0, y0 + 100.0), "/ %d" % hud.kart_count, 28, D.DIM, D.RIGHT, font, 0.0)
	if flash > 0.02:
		# an arrow for the place just won or lost
		var dir := -1.0 if hud.rank_gain > 0 else 1.0
		var c := Vector2(r.end.x - 34.0, y0 + 40.0 + dir * 6.0 * (1.0 - flash))
		var a := D.with_alpha(D.CELL if hud.rank_gain > 0 else D.RED, flash)
		D.polyline(self, PackedVector2Array([c + Vector2(-11.0, -dir * 7.0), c + Vector2(0.0, dir * 7.0), c + Vector2(11.0, -dir * 7.0)]), a, 3.0)


# ---------------------------------------------------------------------------
# lap and times (top-right)
# ---------------------------------------------------------------------------

func _clock() -> void:
	var r := Rect2(x1 - 304.0, y0, 304.0, 136.0)
	var final_lap := hud.lap >= hud.total_laps and hud.total_laps > 1
	D.plate(self, r, D.MAGENTA if final_lap else D.CYAN, 16.0)
	var font := D.display_font()
	var lx := r.position.x + 20.0
	var rx := r.end.x - 20.0
	# lap
	var lap_w := D.text(self, Vector2(lx, y0 + 42.0), "LAP", 20, D.DIM, D.LEFT, null, 0.0)
	var total := "/%d" % hud.total_laps
	var tw := D.text(self, Vector2(rx, y0 + 52.0), total, 30, D.DIM, D.RIGHT, font, 0.0)
	var lap_digits := str(clampi(hud.lap, 1, hud.total_laps))
	var lw := D.text_width(lap_digits, 50, font)
	var pop := 1.0 + 0.4 * (1.0 - D.ease_out(hud.lap_t / 0.35))
	var lap_col := D.MAGENTA if final_lap else D.INK
	pivot(Vector2(rx - tw - 4.0 - lw * 0.5, y0 + 36.0), pop)
	D.glow_text(self, Vector2(-lw * 0.5, 16.0), lap_digits, 50, lap_col, lap_col, D.LEFT, font)
	origin()
	if final_lap:
		D.text(self, Vector2(lx + lap_w + 12.0, y0 + 42.0), "FINAL", 20, D.MAGENTA, D.LEFT, null, 0.0)
	draw_line(Vector2(lx, y0 + 66.0), Vector2(rx, y0 + 66.0), D.with_alpha(D.CYAN, 0.3), 1.0)
	D.text(self, Vector2(lx, y0 + 97.0), "TIME", 20, D.DIM, D.LEFT, null, 0.0)
	# best lap; lights up when it has just been beaten
	var fresh := 1.0 - smoothstep(1.5, 3.0, hud.best_t)
	var best_col := D.DIM.lerp(D.LIME, fresh)
	D.text(self, Vector2(lx, y0 + 125.0), "BEST", 20, D.DIM.lerp(D.LIME, fresh), D.LEFT, null, 0.0)
	D.text(self, Vector2(rx, y0 + 125.0), HudFormat.time_text(hud.best_lap), 22, best_col, D.RIGHT, font, 0.0)


# The race time on the clock plate: the one thing there that changes every frame.
func _clock_time() -> void:
	D.text(self, Vector2(x1 - 20.0, y0 + 98.0), HudFormat.time_text(hud.race_time), 32, D.INK, D.RIGHT, D.display_font(), 0.0)


# ---------------------------------------------------------------------------
# minimap (right, under the lap plate)
# ---------------------------------------------------------------------------

func _map_rect() -> Rect2:
	return Rect2(x1 - 236.0, y0 + 152.0, 236.0, 220.0)


# The plate and the lap, with the other branch of every fork: painted once.
func _map_track() -> void:
	var r := _map_rect()
	D.plate(self, r, D.CYAN, 16.0, 0.72)
	if hud.map_pts.size() < 2:
		return
	var side := 188.0
	var c := r.get_center() + Vector2(0.0, 2.0)
	var pts := _map_line(hud.map_pts, c, side)
	var branches: Array[PackedVector2Array] = []
	for b in hud.map_branches:
		branches.append(_map_line(b, c, side))
	# the glow of every line first, then the lines: the lap's own last, so it runs
	# unbroken past the places where a branch leaves it and comes back. A branch has
	# only the narrow glow, a little stronger: the two roads of a fork are a few pixels
	# apart on the map, and a wide glow on both would fill the space between them
	draw_polyline(pts, D.with_alpha(D.CYAN, 0.12), 8.0)
	draw_polyline(pts, D.with_alpha(D.CYAN, 0.2), 4.5)
	for b in branches:
		draw_polyline(b, D.with_alpha(Hud.MAP_ALT, 0.28), 4.5)
	for i in branches.size():
		draw_polyline_colors(branches[i], hud.map_branch_cols[i], 2.0, true)
	draw_polyline_colors(pts, hud.map_cols, 2.0, true)
	if hud.map_start.size() == 2:
		draw_line(c + hud.map_start[0] * side, c + hud.map_start[1] * side, D.INK, 3.0)


# A line of the map (unit square) in the plate's units.
func _map_line(unit: PackedVector2Array, c: Vector2, side: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(unit.size())
	for i in pts.size():
		pts[i] = c + unit[i] * side
	return pts


# The karts on it: every frame.
func _map_dots() -> void:
	if hud.map_pts.size() < 2 or hud.race == null:
		return
	var side := 188.0
	var c := _map_rect().get_center() + Vector2(0.0, 2.0)
	var karts: Variant = hud.race.get(&"karts")
	if not (karts is Array):
		return
	# opponents first, the player on top
	for k: Variant in karts:
		if k == null or not is_instance_valid(k) or is_same(k, hud.kart):
			continue
		var p := c + hud.map_kart(k) * side
		var col: Variant = (k as Object).get(&"kart_color")
		draw_circle(p, 5.6, D.with_alpha(D.BG, 0.9))
		draw_circle(p, 4.0, col if col is Color else D.RED)
	if hud.kart != null:
		var p := c + hud.map_kart(hud.kart) * side
		var col: Variant = hud.kart.get(&"kart_color")
		var pulse := 0.5 + 0.5 * sin(hud.time * 6.0)
		draw_circle(p, 8.5, D.with_alpha(D.BG, 0.9))
		draw_circle(p, 5.5, col if col is Color else D.CYAN)
		D.ring(self, p, 9.0 + 3.0 * pulse, D.with_alpha(D.INK, 1.0 - 0.6 * pulse), 2.0, 0.8)


# ---------------------------------------------------------------------------
# speedometer and boost timer (bottom-right)
# ---------------------------------------------------------------------------

# The dial's face: painted once.
func _dial_face() -> void:
	var c := Vector2(x1 - 118.0, y1 - 118.0)
	var radius := 98.0
	draw_circle(c, 118.0, D.with_alpha(D.BG, 0.72))
	D.ring(self, c, 118.0, D.with_alpha(D.CYAN, 0.35), 1.5, 0.6)
	var a_mid := ARC_START + ARC_SWEEP * 0.5
	var a_end := ARC_START + ARC_SWEEP
	# scale: the first half is 0 .. top speed, the second half is boost territory
	D.arc(self, c, radius, ARC_START, a_mid, D.with_alpha(D.CYAN, 0.25), 7.0, 0.0)
	D.arc(self, c, radius, a_mid, a_end, D.with_alpha(D.MAGENTA, 0.25), 7.0, 0.0)
	for i in 13:
		var a := ARC_START + ARC_SWEEP * i / 12.0
		var dir := Vector2(cos(a), sin(a))
		var major := i % 3 == 0
		draw_line(c + dir * (radius - (16.0 if major else 12.0)), c + dir * (radius - 7.0),
				D.with_alpha(D.INK, 0.7 if major else 0.35), 2.0 if major else 1.5)
	D.text(self, Vector2(c.x, c.y + 45.0), "km/h", 20, D.DIM, D.CENTER, null, 0.0)


# Needle arc, reading and boost timer: whenever the speed or the boost changes.
func _dial_live() -> void:
	var c := Vector2(x1 - 118.0, y1 - 118.0)
	var radius := 98.0
	var a_mid := ARC_START + ARC_SWEEP * 0.5
	var hot := D.VIOLET if hud.od_active else hud.boost_color
	var frac := clampf(hud.speed_kmh / (hud.top_kmh * 2.0), 0.0, 1.0)
	var a_now := ARC_START + ARC_SWEEP * frac
	D.arc(self, c, radius, ARC_START, minf(a_now, a_mid), D.CYAN, 7.0)
	if frac > 0.5:
		D.arc(self, c, radius, a_mid, a_now, hot, 7.0, 1.4)
	var tip := c + Vector2(cos(a_now), sin(a_now)) * radius
	draw_circle(tip, 6.5, D.with_alpha(D.BG, 0.9))
	draw_circle(tip, 4.5, D.INK)
	# reading
	var boosted := hud.boost_a > 0.3 or hud.od_active
	var num_col := D.INK.lerp(hot, 0.35) if boosted else D.INK
	D.glow_text(self, Vector2(c.x, c.y + 20.0), str(int(round(hud.speed_kmh))), 64, num_col, hot if boosted else D.CYAN, D.CENTER)
	# boost timer in the mouth of the dial
	if hud.boost_a > 0.01:
		var a := hud.boost_a
		var bar := Rect2(c.x - 56.0, c.y + 58.0, 112.0, 9.0)
		var left := clampf(hud.boost_time / maxf(hud.boost_max, 0.01), 0.0, 1.0)
		draw_rect(bar, D.with_alpha(hud.boost_color, 0.18 * a))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * left, bar.size.y)), D.with_alpha(hud.boost_color, a))
		draw_rect(bar.grow(2.0), D.with_alpha(hud.boost_color, 0.7 * a), false, 1.5)
		D.text(self, Vector2(c.x, c.y + 94.0), "%s  %s" % [hud.boost_label, HudFormat.seconds_text(hud.boost_time)], 19,
				D.with_alpha(hud.boost_color, a), D.CENTER, D.display_font(), 0.0)


# ---------------------------------------------------------------------------
# Overdrive battery (bottom-left)
# ---------------------------------------------------------------------------

func _cell_color(i: int) -> Color:
	return D.VIOLET.lerp(Color.WHITE, 0.55 * i / float(CELLS - 1))


func _overdrive() -> void:
	var mode := hud.gauge_mode()
	var ready := mode == Hud.Gauge.READY
	var active := mode == Hud.Gauge.ACTIVE
	var t := hud.time
	var pulse := 0.5 + 0.5 * sin(hud.od_ready_t * 7.0)
	var gain := 1.0 - smoothstep(0.0, 0.6, hud.od_gain_t)          # flash after a pickup
	var gx := x0 + 252.0                                             # centre of the gauge
	var plate_rect := Rect2(gx - 252.0, y1 - 114.0, 504.0, 114.0)
	var frame_col := D.VIOLET
	if ready:
		frame_col = D.VIOLET.lerp(Color.WHITE, 0.35 + 0.65 * pulse)
	elif active:
		frame_col = D.VIOLET.lerp(Color.WHITE, 0.3 + 0.5 * D.hash01(int(t * 30.0)))
	if gain > 0.0:
		frame_col = frame_col.lerp(hud.od_gain_color, gain)
	D.plate(self, plate_rect, frame_col, 16.0, 0.78, 1.0 if (ready or active or gain > 0.0) else 0.75)
	if ready:
		# a second, breathing outline: impossible to miss in the corner of the eye
		var grown := plate_rect.grow(5.0 + 4.0 * pulse)
		D.polyline(self, D.chamfer(grown, 18.0), D.with_alpha(D.VIOLET, 0.75 - 0.5 * pulse), 2.0, 1.6, true)

	# --- battery body -------------------------------------------------------------
	var body := Rect2(gx - 234.0, y1 - 62.0, 452.0, 48.0)
	var nub := Rect2(body.end.x, body.position.y + 12.0, 12.0, 24.0)
	draw_rect(body, D.with_alpha(D.BG, 0.85))
	var inner := body.grow(-6.0)
	var skew := 7.0
	var gap := 4.0
	var cw := (inner.size.x - skew - gap * (CELLS - 1)) / CELLS
	var shown := hud.od_shown
	var target := hud.od_charge
	for i in CELLS:
		var xl := inner.position.x + i * (cw + gap)
		var fill := clampf(shown * CELLS - i, 0.0, 1.0)
		var pending := clampf(target * CELLS - i, 0.0, 1.0)
		var col := _cell_color(i)
		if ready:
			col = col.lerp(Color.WHITE, 0.5 + 0.5 * sin(t * 9.0 - i * 0.7))
		elif active:
			col = Color.WHITE.lerp(D.VIOLET, 0.35 * D.hash01(i * 7 + int(t * 24.0)))
		draw_colored_polygon(_cell_poly(xl, inner.position.y, cw, inner.size.y, skew, 0.0, 1.0), D.with_alpha(D.VIOLET, 0.09))
		if pending > fill + 0.01:
			# charge that was just collected, in the battery's own colour, about to be absorbed
			draw_colored_polygon(_cell_poly(xl, inner.position.y, cw, inner.size.y, skew, fill, pending), D.with_alpha(hud.od_gain_color, 0.8))
		if fill > 0.01:
			draw_colored_polygon(_cell_poly(xl, inner.position.y, cw, inner.size.y, skew, 0.0, fill), col)
		var outline := _cell_poly(xl, inner.position.y, cw, inner.size.y, skew, 0.0, 1.0)
		outline.append(outline[0])
		draw_polyline(outline, D.with_alpha(col if fill >= 0.99 else D.VIOLET, 0.9 if fill >= 0.99 else 0.4), 1.2, true)
	var body_pts := PackedVector2Array([body.position, Vector2(body.end.x, body.position.y), body.end, Vector2(body.position.x, body.end.y)])
	D.polyline(self, body_pts, frame_col, 2.5, 1.8 if (ready or active) else 1.0, true)
	draw_rect(nub, frame_col)

	if active:
		# the head of the draining charge spits sparks, lightning runs along the body
		var head_x := inner.position.x + (inner.size.x - skew) * shown + skew * 0.5
		var seed_v := int(t * 22.0)
		for edge in 2:
			var y := body.position.y - 3.0 if edge == 0 else body.end.y + 3.0
			var zig := PackedVector2Array()
			var steps := 14
			for k in steps + 1:
				var px := lerpf(body.position.x, maxf(head_x, body.position.x + 30.0), k / float(steps))
				var off := (D.hash01(seed_v * 31 + k * 17 + edge * 101) - 0.5) * 12.0
				zig.append(Vector2(px, y + (0.0 if k == 0 or k == steps else off)))
			D.polyline(self, zig, D.with_alpha(Color.WHITE, 0.85), 1.5, 1.6)
		for k in 5:
			var ang := D.hash01(seed_v * 13 + k) * TAU
			var reach := 10.0 + 22.0 * D.hash01(seed_v * 7 + k * 3)
			var from := Vector2(head_x, body.get_center().y)
			D.line(self, from, from + Vector2(cos(ang), sin(ang) * 0.8) * reach, D.with_alpha(Color.WHITE, 0.9), 1.5, 1.2)

	# --- caption row ----------------------------------------------------------------
	var base_y := y1 - 78.0
	var font := D.display_font()
	if ready:
		# [E] OVERDRIVE READY, breathing, with chevrons running in from both sides
		var label := "OVERDRIVE READY"
		var zoom := 1.0 + 0.045 * sin(hud.od_ready_t * 7.0)
		var lw := D.text_width(label, 28, font)
		var key_w := maxf(36.0, D.text_width(hud.overdrive_key, 18, D.label_font()) + 22.0)
		var total := key_w + 14.0 + lw
		pivot(Vector2(gx, base_y - 10.0), zoom)
		D.key_cap(self, Vector2(-total * 0.5, -19.0), hud.overdrive_key, 36.0, Color.WHITE)
		D.glow_text(self, Vector2(-total * 0.5 + key_w + 14.0, 10.0), label, 28, Color.WHITE, D.VIOLET, D.LEFT, font)
		origin()
		var run := fmod(hud.od_ready_t * 1.6, 1.0)
		for side in 2:
			var dir := 1.0 if side == 0 else -1.0
			var xc := gx - dir * (total * 0.5 + 44.0 - 18.0 * run)
			D.chevrons(self, Vector2(xc, base_y - 10.0), dir, 13.0, D.with_alpha(D.VIOLET, 0.35 + 0.65 * run), 2)
	elif active:
		var jitter := Vector2(D.hash01(int(t * 40.0)) - 0.5, D.hash01(int(t * 40.0) + 9) - 0.5) * 2.5
		D.bolt(self, Rect2(gx - 232.0, base_y - 26.0, 18.0, 30.0), Color.WHITE, 2.0, 1.5, true)
		D.glow_text(self, Vector2(gx - 204.0, base_y) + jitter, "OVERDRIVE", 30, Color.WHITE, D.VIOLET, D.LEFT, font)
		D.glow_text(self, Vector2(gx + 232.0, base_y), HudFormat.percent_text(shown), 32, D.VIOLET.lerp(Color.WHITE, 0.4), D.VIOLET, D.RIGHT, font)
	else:
		D.bolt(self, Rect2(gx - 232.0, base_y - 22.0, 15.0, 25.0), D.VIOLET, 2.0, 0.8)
		D.text(self, Vector2(gx - 208.0, base_y - 1.0), "OVERDRIVE", 24, D.VIOLET, D.LEFT, null, 0.0)
		var pct_col := D.INK.lerp(hud.od_gain_color, gain)
		D.glow_text(self, Vector2(gx + 232.0, base_y), HudFormat.percent_text(shown), 32, pct_col, D.VIOLET.lerp(hud.od_gain_color, gain), D.RIGHT, font)


## One slanted battery cell, optionally only its part between fractions f0 and f1.
func _cell_poly(xl: float, top: float, cw: float, ch: float, skew: float, f0: float, f1: float) -> PackedVector2Array:
	var a := xl + cw * f0
	var b := xl + cw * f1
	return PackedVector2Array([Vector2(a + skew, top), Vector2(b + skew, top), Vector2(b, top + ch), Vector2(a, top + ch)])


# ---------------------------------------------------------------------------
# drift meter: an arc around the speedometer, three sections and three pips
# ---------------------------------------------------------------------------

func _drift() -> void:
	var live := hud.drift_a
	var boost_flash := 1.0 - smoothstep(0.0, 0.8, hud.release_t) if hud.release_stage > 0 else 0.0
	var a := lerpf(0.4, 1.0, maxf(live, boost_flash))
	var c := Vector2(x1 - 118.0, y1 - 118.0)
	var radius := 138.0
	var start := deg_to_rad(165.0)
	var section := deg_to_rad(40.0)
	var pad := deg_to_rad(1.6)
	# sized to be read in a glance on a small screen: a broad arc and big pips
	for i in 3:
		var a0 := start + section * i + pad
		var a1 := start + section * (i + 1) - pad
		var col := D.STAGE[i]
		D.arc(self, c, radius, a0, a1, D.with_alpha(col, 0.3 * a), 11.0, 0.0)
		var fill := clampf(hud.drift_level - i, 0.0, 1.0)
		if boost_flash > 0.0 and i < hud.release_stage:
			D.arc(self, c, radius, a0, a1, D.with_alpha(col.lerp(Color.WHITE, boost_flash), boost_flash), 11.0, 1.6)
		elif fill > 0.0:
			D.arc(self, c, radius, a0, lerpf(a0, a1, fill), D.with_alpha(col, a), 11.0, 1.3)
		# the pip at the end of the section lights when that stage is reached
		var pa := start + section * (i + 1)
		var p := c + Vector2(cos(pa), sin(pa)) * (radius + 27.0)
		var lit := hud.drift_stage > i or (boost_flash > 0.0 and hud.release_stage > i)
		var pop := 1.0 - D.ease_out(hud.stage_t[i] / 0.45)
		if lit:
			D.diamond(self, p, 16.0 + 6.0 * pop, col.lerp(Color.WHITE, pop), 1.0, 1.6)
			if pop > 0.02:
				D.ring(self, p, 17.0 + 30.0 * (1.0 - pop), D.with_alpha(col, pop), 2.0, 1.0)
		else:
			D.diamond(self, p, 13.0, D.with_alpha(col, 0.9 * a), 0.0, 0.5)
	# caption at the foot of the arc, left of the dial
	var caption_pos := Vector2(c.x - 136.0, c.y + 88.0)
	if boost_flash > 0.0:
		var col := D.STAGE[hud.release_stage - 1]
		var label := D.STAGE_NAMES[hud.release_stage - 1] + " BOOST!"
		var tw := D.text_width(label, 28, D.display_font())
		pivot(caption_pos - Vector2(tw * 0.5, 10.0), 1.0 + 0.3 * (1.0 - D.ease_out(hud.release_t / 0.2)))
		D.glow_text(self, Vector2(-tw * 0.5, 10.0), label, 28, D.with_alpha(Color.WHITE, boost_flash), col, D.LEFT)
		origin()
	elif live > 0.05:
		var tw := 0.0
		if hud.drift_stage > 0:
			var col := D.STAGE[hud.drift_stage - 1]
			tw = D.glow_text(self, caption_pos, D.STAGE_NAMES[hud.drift_stage - 1], 28, D.with_alpha(col, live), col, D.RIGHT)
		else:
			tw = D.text(self, caption_pos, "DRIFT", 28, D.with_alpha(D.INK, 0.85 * live), D.RIGHT, D.display_font())
		# which way the slide goes
		var dir := 1.0 if hud.drift_dir > 0 else -1.0
		var nudge := 3.0 * sin(hud.time * 10.0)
		D.chevrons(self, Vector2(caption_pos.x - tw - 30.0 + dir * nudge, caption_pos.y - 10.0), dir, 12.0, D.with_alpha(D.INK, 0.85 * live), 2, 0.8)


# ---------------------------------------------------------------------------
# +15% / +30% popups: they rise from the "+" end of the battery, clear of the kart
# ---------------------------------------------------------------------------

func _popups() -> void:
	var font := D.display_font()
	for p in hud.popups:
		var t: float = p.t
		var kind: int = p.kind
		var lift: float = p.lift
		var col := D.POWER if kind == 1 else D.CELL
		var a := 1.0 - smoothstep(Hud.POPUP_LIFE - 0.45, Hud.POPUP_LIFE, t)
		var zoom := (1.25 if kind == 1 else 1.0) * (0.4 + 0.6 * D.ease_back(t / 0.22))
		var pos := Vector2(x0 + 394.0, y1 - 156.0 - lift - 58.0 * D.ease_out(t / Hud.POPUP_LIFE))
		pivot(pos, zoom)
		var label := HudFormat.charge_text(kind)
		var tw := D.text_width(label, 44, font)
		var icon_w := 34.0 if kind == 1 else 26.0
		var total := icon_w + 10.0 + tw
		D.battery(self, Rect2(-total * 0.5, -15.0, icon_w, 24.0 if kind == 1 else 19.0), D.with_alpha(col, a), 3 if kind == 1 else 2, 3)
		D.glow_text(self, Vector2(-total * 0.5 + icon_w + 10.0, 14.0), label, 44, D.with_alpha(col.lerp(Color.WHITE, 0.25), a), col, D.LEFT, font)
		# a ring bursting out of the pickup
		if t < 0.4:
			D.ring(self, Vector2.ZERO, 30.0 + 150.0 * t, D.with_alpha(col, 1.0 - t / 0.4), 2.0, 1.0)
		origin()


# ---------------------------------------------------------------------------
# Overdrive: streaks rushing in from the screen edges
# ---------------------------------------------------------------------------

func _edge_fx() -> void:
	var k := hud.od_fx
	if k <= 0.01:
		return
	var centre := Vector2(w * 0.5, h * 0.52)
	var tick := int(hud.time * 14.0)
	for i in 26:
		var seed_v := i * 97 + tick * 131
		var ang := (i + D.hash01(seed_v)) / 26.0 * TAU
		var dir := Vector2(cos(ang), sin(ang))
		# start on an ellipse hugging the screen border, run toward the centre
		var from := centre + Vector2(dir.x * w * 0.56, dir.y * h * 0.58)
		var reach := 60.0 + 190.0 * D.hash01(seed_v + 5)
		var col := D.VIOLET.lerp(Color.WHITE, D.hash01(seed_v + 9) * 0.6)
		D.line(self, from, from - dir * reach, D.with_alpha(col, 0.5 * k), 2.0, 1.2)
