extends HudLayer
## The four full-screen cards: title (kind 0), results (kind 1), pause (kind 2) and
## settings (kind 4). Hud creates one instance per kind and fades each through its modulate.
##
## The title card is painted in two layers: everything that stands still (logo, panels,
## controls table: most of the card, and all of its expensive lettering) is painted once
## and again only when a text or the input device changes; a child item (TITLE_LIVE)
## carries the few things that move and is repainted every frame.

const D := preload("res://ui/hud_draw.gd")

const TITLE := 0
const RESULTS := 1
const PAUSE := 2
const TITLE_LIVE := 3             # the animated layer of the title card (a child of it)
const SETTINGS := 4

const SETTINGS_W := 1000.0        # settings card: its width
const SETTINGS_ROW_H := 50.0      # ...the height of one row of its list
const SETTINGS_TEXT_W := 880.0    # ...the widest a line of explanation may be (between the two rules)
const SETTINGS_HINT_SIZE := 20    # ...and the size it is set in (small labels are 20 units or more: the 7 inch screen)
const TRACK_SIZE := 32            # title card: the size of the track's name
const TRACK_ARROW_GAP := 46.0     # ...the space between the name and the selector's arrows
const TRACK_ARROW_REACH := 216.0  # ...and how far from the middle the arrows stand at least (a name of 340 units fits between them)

## Controls, straight from the input table in DESIGN.md section 6:
## [action, keys, gamepad buttons, accent colour or null]
const CONTROLS: Array = [
	["ACCELERATE", ["W", "^"], ["RT"], null],
	["BRAKE  /  REVERSE", ["S", "v"], ["LT", "B"], null],
	["STEER", ["A", "D", "<", ">"], ["L STICK", "D-PAD"], null],
	["DRIFT", ["SPACE", "L SHIFT"], ["A"], Color("#ffe94a")],
	["OVERDRIVE", ["E", "R SHIFT"], ["X", "LB"], Color("#b98cff")],
	["RESPAWN", ["R"], ["BACK"], null],
	["PAUSE", ["ESC", "P"], ["START"], null],
	["MUTE  /  FULLSCREEN", ["M", "F"], [], null],
]

## The two lines of the title card's drift panel that depend on how the drift button
## is set: [word before the button, last line]. Tapped twice (the default), or held.
const DRIFT_HELP_TAP: Array[String] = ["Tap ", "Tap again to fire the boost."]
const DRIFT_HELP_HOLD: Array[String] = ["Hold ", "Let go to fire the boost."]

var kind: int = TITLE

var _live: HudLayer               # title card only: its TITLE_LIVE child
var _sig: Array = []              # title card only: what the still layer showed when last painted


## Repaints the card. The title's still layer only when what it shows has changed.
func refresh() -> void:
	if kind != TITLE:
		queue_redraw()
		return
	if _live == null:
		_live = (get_script() as GDScript).new()
		_live.name = "Live"
		_live.hud = hud
		_live.set("kind", TITLE_LIVE)
		add_child(_live)
	_live.queue_redraw()
	var sig: Array = [size, hud.game_title, hud.tagline, hud.track_title, hud.total_laps, hud.kart_count, hud.race != null,
			hud.pad_mode, hud.drift_key, hud.overdrive_key, hud.settings_key, hud.drift_hold, hud.track_count]
	if sig != _sig:
		_sig = sig
		queue_redraw()


func _draw() -> void:
	if not begin():
		return
	hud.frames_drawn += 1
	match kind:
		TITLE: _title()
		TITLE_LIVE: _title_live()
		RESULTS: _results()
		PAUSE: _pause()
		SETTINGS: _settings()
	origin()


# ---------------------------------------------------------------------------
# title
# ---------------------------------------------------------------------------

# Where the pieces of the title card are (both layers use these).
func _logo_metrics() -> Dictionary:
	var font := D.wide_font()
	var size := 150
	var name_text := hud.game_title
	@warning_ignore("integer_division")
	var cut := (name_text.length() + 1) / 2
	var first := name_text.substr(0, cut)
	var second := name_text.substr(cut)
	var w1 := D.text_width(first, size, font)
	var w2 := D.text_width(second, size, font)
	var bolt_w := 74.0
	var total := w1 + bolt_w + w2 + 20.0
	return {"font": font, "size": size, "first": first, "second": second, "w1": w1, "bolt_w": bolt_w,
			"lx": cx - total * 0.5, "base": (h - 900.0) * 0.5 + 200.0}


func _panel_rect(i: int) -> Rect2:
	var pw := 432.0
	return Rect2(cx - (pw * 3.0 + 44.0) * 0.5 + (pw + 22.0) * i, (h - 900.0) * 0.5 + 344.0, pw, 196.0)


# The still layer.
func _title() -> void:
	var yb := (h - 900.0) * 0.5
	draw_rect(Rect2(0.0, 0.0, w, h), D.with_alpha(D.BG, 0.62))

	# logo: the name split in two around a lightning bolt (the bolt is on the live layer)
	var m := _logo_metrics()
	var font: Font = m["font"]
	var size: int = m["size"]
	var lx: float = m["lx"]
	var base: float = m["base"]
	var w1: float = m["w1"]
	var bolt_w: float = m["bolt_w"]
	# a magenta echo behind the cyan tube
	draw_string_outline(font, Vector2(lx + 7.0, base + 7.0), m["first"], HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, D.with_alpha(D.MAGENTA, 0.75))
	draw_string_outline(font, Vector2(lx + w1 + bolt_w + 27.0, base + 7.0), m["second"], HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, D.with_alpha(D.MAGENTA, 0.75))
	D.neon_text(self, Vector2(lx, base), m["first"], size, D.CYAN, D.LEFT, font, 6)
	D.neon_text(self, Vector2(lx + w1 + bolt_w + 20.0, base), m["second"], size, D.CYAN, D.LEFT, font, 6)

	# tagline between two rules
	var tag_w := D.text(self, Vector2(cx, yb + 244.0), hud.tagline, 20, D.INK, D.CENTER)
	for side in 2:
		var dir := -1.0 if side == 0 else 1.0
		D.line(self, Vector2(cx + dir * (tag_w * 0.5 + 18.0), yb + 237.0), Vector2(cx + dir * (tag_w * 0.5 + 220.0), yb + 237.0),
				D.with_alpha(D.CYAN, 0.8), 2.0)
	# the track (with more than one to choose from, the live layer puts an arrow either side of it)
	var track_line := hud.track_title.to_upper()
	D.glow_text(self, Vector2(cx, yb + 292.0), track_line, TRACK_SIZE, D.MAGENTA.lerp(Color.WHITE, 0.25), D.MAGENTA, D.CENTER)
	if hud.race != null:
		var sub := "%d LAPS" % hud.total_laps
		if hud.kart_count > 0:
			sub += "   ·   %d KARTS" % hud.kart_count
		D.text(self, Vector2(cx, yb + 320.0), sub, 17, D.DIM, D.CENTER)

	# the three things to know
	_panel_gravity(_panel_rect(0))
	_panel_drift(_panel_rect(1))
	_panel_overdrive(_panel_rect(2))
	var first_panel := _panel_rect(0)
	_controls(Rect2(first_panel.position.x, yb + 562.0, first_panel.size.x * 3.0 + 44.0, 196.0))
	# under the prompt (which is on the live layer): the way into the settings menu, and
	# before it, when there is another track, the buttons that change the track
	var hint: Array = [["k", hud.settings_key, D.INK], ["t", "  settings", D.INK]]
	if hud.track_count > 1:
		var change: Array = [["k", "LB", D.INK], ["k", "RB", D.INK]] if hud.pad_mode else [["k", "<", D.INK], ["k", ">", D.INK]]
		hint = change + [["t", "  change track", D.INK], ["t", "      ", D.DIM]] + hint
	_rich(Vector2(cx, yb + 868.0), hint, 19, null, D.CENTER)


# The live layer: the bolt's flicker, the three little animations, the prompt.
func _title_live() -> void:
	var t := hud.time
	var yb := (h - 900.0) * 0.5
	var m := _logo_metrics()
	var flicker := 0.9 + 0.1 * D.hash01(int(t * 18.0))
	D.bolt(self, Rect2(float(m["lx"]) + float(m["w1"]) + 12.0, float(m["base"]) - 124.0, float(m["bolt_w"]) - 6.0, 150.0),
			D.with_alpha(D.POWER, flicker), 3.5, 2.0, true)

	# gravity: arrows pointing outward, onto the road of a loop, and a kart on the ceiling
	var r := _panel_rect(0)
	var c := r.position + Vector2(74.0, 118.0)
	var radius := 42.0
	var spin := t * 0.9
	for i in 3:
		var ang := spin + TAU * i / 3.0
		var dir := Vector2(cos(ang), sin(ang))
		var tip := c + dir * (radius - 9.0)
		var side := Vector2(-dir.y, dir.x)
		D.line(self, c + dir * 10.0, tip, D.with_alpha(D.INK, 0.8), 1.5, 0.5)
		draw_colored_polygon(PackedVector2Array([tip + dir * 5.0, tip - dir * 4.0 + side * 4.5, tip - dir * 4.0 - side * 4.5]), D.INK)
	var kang := -spin * 1.7
	var kdir := Vector2(cos(kang), sin(kang))
	var kpos := c + kdir * (radius - 6.0)
	var kside := Vector2(-kdir.y, kdir.x)
	draw_colored_polygon(PackedVector2Array([kpos + kside * 9.0, kpos - kside * 7.0 + kdir * 3.0, kpos - kside * 7.0 - kdir * 5.0]), D.POWER)

	# drift: the three pips charging up in turn
	r = _panel_rect(1)
	var phase := fmod(t * 0.7, 1.3) * 3.0 / 1.0
	for i in 3:
		var p := r.position + Vector2(38.0 + i * 36.0, 112.0 - (10.0 if i == 1 else 0.0))
		D.diamond(self, p, 12.0, D.STAGE[i], clampf(phase - i, 0.0, 1.0), 1.2)

	# overdrive: the two batteries bobbing
	r = _panel_rect(2)
	var bob := 2.0 * sin(t * 3.0)
	D.battery(self, Rect2(r.position + Vector2(24.0, 76.0 + bob), Vector2(30.0, 20.0)), D.CELL, 2, 2)
	D.text(self, r.position + Vector2(64.0, 93.0 + bob), "+15%", 19, D.CELL, D.LEFT, D.display_font(), 0.0)
	D.battery(self, Rect2(r.position + Vector2(20.0, 124.0 - bob), Vector2(40.0, 28.0)), D.POWER, 3, 3)
	D.text(self, r.position + Vector2(70.0, 146.0 - bob), "+30%", 21, D.POWER, D.LEFT, D.display_font(), 0.0)

	# the track selector: an arrow either side of the track's name. They keep their place
	# as the names go by (only a very long name pushes them further out)
	var beat := 0.5 + 0.5 * sin(t * 4.0)
	if hud.track_count > 1:
		var name_w := D.text_width(hud.track_title.to_upper(), TRACK_SIZE, D.display_font())
		var reach := maxf(name_w * 0.5 + TRACK_ARROW_GAP, TRACK_ARROW_REACH)
		var arrow_col := D.MAGENTA.lerp(Color.WHITE, 0.25)
		for side in 2:
			var dir := -1.0 if side == 0 else 1.0
			# solid, on a dark edge: the race goes by behind them, full of lines of their colour
			var mid := Vector2(cx + dir * (reach + 5.0 * beat), yb + 281.0)
			var arrow := PackedVector2Array([mid + Vector2(dir * 11.0, 0.0), mid + Vector2(-dir * 7.0, -12.0), mid + Vector2(-dir * 7.0, 12.0)])
			draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[0]]), D.with_alpha(D.BG, 0.7), 9.0)
			draw_colored_polygon(arrow, D.with_alpha(arrow_col, 0.75 + 0.25 * beat))
			D.polyline(self, arrow, D.with_alpha(arrow_col, 0.75 + 0.25 * beat), 1.5, 1.0, true)

	# prompt
	var prompt_w := D.glow_text(self, Vector2(cx, yb + 822.0), hud.title_prompt, 30, D.with_alpha(Color.WHITE, 0.78 + 0.22 * beat), D.CYAN, D.CENTER)
	for side in 2:
		var dir := 1.0 if side == 0 else -1.0
		D.chevrons(self, Vector2(cx - dir * (prompt_w * 0.5 + 40.0 - 8.0 * beat), yb + 812.0), dir, 12.0, D.with_alpha(D.CYAN, 0.5 + 0.5 * beat), 2)


func _panel(r: Rect2, heading: String, col: Color) -> void:
	D.plate(self, r, col, 16.0, 0.8)
	D.glow_text(self, Vector2(r.position.x + 24.0, r.position.y + 38.0), heading, 22, col.lerp(Color.WHITE, 0.3), col, D.LEFT)


func _panel_gravity(r: Rect2) -> void:
	_panel(r, "TRACK GRAVITY", D.CYAN)
	# a loop standing on a piece of road (the arrows and the kart are on the live layer)
	var c := r.position + Vector2(74.0, 118.0)
	D.ring(self, c, 42.0, D.CYAN, 2.5)
	D.line(self, r.position + Vector2(20.0, 160.0), r.position + Vector2(128.0, 160.0), D.CYAN, 2.5)
	var tx := r.position.x + 140.0
	var ty := r.position.y + 82.0
	_rich(Vector2(tx, ty), [["t", "The road is always down.", D.INK]], 17)
	_rich(Vector2(tx, ty + 27.0), [["t", "Drive loops, corkscrews and", D.DIM]], 17)
	_rich(Vector2(tx, ty + 54.0), [["t", "ceilings: you stay glued on.", D.DIM]], 17)
	_rich(Vector2(tx, ty + 81.0), [["t", "Gaps and open edges let go.", D.DIM]], 17)


func _panel_drift(r: Rect2) -> void:
	_panel(r, "DRIFT BOOST", D.STAGE[1])
	D.chevrons(self, r.position + Vector2(74.0, 152.0), 1.0, 9.0, D.with_alpha(D.INK, 0.7), 3, 0.5)
	var tx := r.position.x + 140.0
	var ty := r.position.y + 82.0
	# worded for the drift button as the player has set it
	var help := drift_help(hud.drift_hold)
	_rich(Vector2(tx, ty), [["t", help[0], D.INK], ["k", hud.drift_key, D.STAGE[1]], ["t", " + steer to slide.", D.INK]], 17)
	_rich(Vector2(tx, ty + 27.0), [["t", "The charge has three stages:", D.DIM]], 17)
	_rich(Vector2(tx, ty + 54.0), [["t", "SPARK", D.STAGE[0]], ["t", "   SURGE", D.STAGE[1]], ["t", "   PLASMA", D.STAGE[2]]], 17, D.display_font())
	_rich(Vector2(tx, ty + 81.0), [["t", help[1], D.DIM]], 17)


static func drift_help(hold: bool) -> Array[String]:
	return DRIFT_HELP_HOLD if hold else DRIFT_HELP_TAP


func _panel_overdrive(r: Rect2) -> void:
	_panel(r, "OVERDRIVE", D.VIOLET)
	var tx := r.position.x + 140.0
	var ty := r.position.y + 82.0
	_rich(Vector2(tx, ty), [["t", "Batteries charge the meter.", D.INK]], 17)
	_rich(Vector2(tx, ty + 27.0), [["t", "Cell", D.CELL], ["t", " small,  ", D.DIM], ["t", "Power Cell", D.POWER], ["t", " big.", D.DIM]], 17)
	_rich(Vector2(tx, ty + 54.0), [["t", "At 100% press ", D.INK], ["k", hud.overdrive_key, D.VIOLET], ["t", " for a long,", D.INK]], 17)
	_rich(Vector2(tx, ty + 81.0), [["t", "far stronger boost.", D.INK]], 17)


# The controls table shows the device in the player's hands: on a gamepad only the
# pad's buttons, as bright caps (a handheld has no keyboard to look for); on the
# keyboard the keys as caps, with the pad's buttons listed beside them.
func _controls(r: Rect2) -> void:
	D.plate(self, r, D.CYAN, 16.0, 0.8)
	var col_w := r.size.x * 0.5
	var pad := hud.pad_mode
	for col in 2:
		var bx := r.position.x + col * col_w
		D.text(self, Vector2(bx + 24.0, r.position.y + 32.0), "CONTROLS" if col == 0 else "", 15, D.DIM, D.LEFT, null, 0.0)
		if pad:
			D.text(self, Vector2(bx + 290.0, r.position.y + 32.0), "GAMEPAD", 15, D.DIM, D.LEFT, null, 0.0)
		else:
			D.text(self, Vector2(bx + 250.0, r.position.y + 32.0), "KEYBOARD", 15, D.DIM, D.LEFT, null, 0.0)
			D.text(self, Vector2(bx + col_w - 26.0, r.position.y + 32.0), "GAMEPAD", 15, D.DIM, D.RIGHT, null, 0.0)
		for row in 4:
			var entry: Array = CONTROLS[col * 4 + row]
			var buttons: Array = entry[2]
			if pad and buttons.is_empty():
				continue                      # nothing on the pad does this: not shown
			var y := r.position.y + 72.0 + row * 36.0
			var accent: Variant = entry[3]
			var label_col: Color = accent if accent is Color else D.INK
			D.text(self, Vector2(bx + 24.0, y), entry[0], 20 if pad else 17, label_col, D.LEFT, null, 0.0)
			if pad:
				var kx := bx + 290.0
				for i in buttons.size():
					if i > 0:
						kx += D.text(self, Vector2(kx + 3.0, y), "or", 15, D.DIM, D.LEFT, null, 0.0) + 13.0
					kx += D.key_cap(self, Vector2(kx, y - 23.0), buttons[i], 32.0, label_col) + 7.0
			else:
				var kx := bx + 250.0
				var keys: Array = entry[1]
				for key: String in keys:
					kx += D.key_cap(self, Vector2(kx, y - 21.0), key, 29.0, label_col) + 7.0
				D.text(self, Vector2(bx + col_w - 26.0, y), "  /  ".join(PackedStringArray(buttons)), 16, D.DIM, D.RIGHT, null, 0.0)
	draw_line(Vector2(r.position.x + col_w, r.position.y + 20.0), Vector2(r.position.x + col_w, r.end.y - 20.0), D.with_alpha(D.CYAN, 0.3), 1.0)


# ---------------------------------------------------------------------------
# results
# ---------------------------------------------------------------------------

func _place_color(place: int) -> Color:
	match place:
		1: return D.POWER
		2: return D.SILVER
		3: return D.BRONZE
	return D.INK


func _results() -> void:
	draw_rect(Rect2(0.0, 0.0, w, h), D.with_alpha(D.BG, 0.66))
	var rows := hud.results_rows
	var n := rows.size()
	var row_h := 50.0
	var head_h := 156.0
	var card_w := 920.0
	var card_h := head_h + 40.0 + n * row_h + 74.0
	var r := Rect2(cx - card_w * 0.5, maxf(y0, (h - card_h) * 0.5), card_w, card_h)
	D.plate(self, r, D.CYAN, 22.0, 0.88)
	var font := D.display_font()
	var left := r.position.x + 36.0
	var right := r.end.x - 36.0
	D.text(self, Vector2(left, r.position.y + 40.0), "RACE RESULTS", 17, D.DIM, D.LEFT, null, 0.0)
	D.text(self, Vector2(right, r.position.y + 40.0), hud.track_title.to_upper(), 17, D.DIM, D.RIGHT, null, 0.0)

	# headline: how the player did
	var mine: Dictionary = {}
	var fastest := -1.0
	for row: Dictionary in rows:
		if bool(row.get("is_player", false)):
			mine = row
		var bl := float(row.get("best_lap", -1.0))
		if bl > 0.0 and (fastest < 0.0 or bl < fastest):
			fastest = bl
	if not mine.is_empty():
		var place := int(mine.get("place", 0))
		var pc := _place_color(place)
		var pop := 0.6 + 0.4 * D.ease_back(hud.results_t / 0.35)
		var digits := str(place)
		var dw := D.text_width(digits, 96, font)
		pivot(Vector2(left + dw * 0.5, r.position.y + 100.0), pop)
		D.glow_text(self, Vector2(-dw * 0.5, 32.0), digits, 96, pc, pc, D.LEFT, font)
		origin()
		D.text(self, Vector2(left + dw + 8.0, r.position.y + 100.0), HudFormat.ordinal_suffix(place), 40, pc, D.LEFT, font, 0.0)
		D.text(self, Vector2(left + dw + 10.0, r.position.y + 134.0), "PLACE", 22, D.INK, D.LEFT, font, 0.0)
		D.text(self, Vector2(right, r.position.y + 92.0), "YOUR TIME", 15, D.DIM, D.RIGHT, null, 0.0)
		D.glow_text(self, Vector2(right, r.position.y + 136.0), HudFormat.time_text(float(mine.get("time", -1.0))), 44, D.INK, D.CYAN, D.RIGHT, font)
	else:
		D.glow_text(self, Vector2(left, r.position.y + 118.0), "FINISH", 64, D.INK, D.CYAN, D.LEFT, font)
	draw_line(Vector2(left, r.position.y + head_h), Vector2(right, r.position.y + head_h), D.with_alpha(D.CYAN, 0.5), 1.5)

	# table
	var hy := r.position.y + head_h + 28.0
	var x_pos := left + 6.0
	var x_name := left + 132.0
	var x_time := right - 200.0
	var x_best := right - 6.0
	D.text(self, Vector2(x_pos, hy), "POS", 15, D.DIM, D.LEFT, null, 0.0)
	D.text(self, Vector2(x_name, hy), "RACER", 15, D.DIM, D.LEFT, null, 0.0)
	D.text(self, Vector2(x_time, hy), "TIME", 15, D.DIM, D.RIGHT, null, 0.0)
	D.text(self, Vector2(x_best, hy), "BEST LAP", 15, D.DIM, D.RIGHT, null, 0.0)
	for i in n:
		var row: Dictionary = rows[i]
		var appear := clampf((hud.results_t - 0.3 - 0.09 * i) / 0.3, 0.0, 1.0)
		if appear <= 0.0:
			continue
		var slide := (1.0 - D.ease_out(appear)) * 46.0
		var top := r.position.y + head_h + 40.0 + i * row_h
		var base := top + 35.0
		var place := int(row.get("place", i + 1))
		var kc: Color = row.get("color", D.INK)
		var is_player := bool(row.get("is_player", false))
		if is_player:
			var band := Rect2(left - 14.0 + slide, top + 4.0, card_w - 44.0, row_h - 8.0)
			draw_colored_polygon(D.chamfer(band, 10.0), D.with_alpha(kc, 0.16 * appear))
			D.polyline(self, D.chamfer(band, 10.0), D.with_alpha(kc, 0.9 * appear), 1.5, 1.0, true)
		D.text(self, Vector2(x_pos + slide, base), HudFormat.ordinal(place), 26, D.with_alpha(_place_color(place), appear), D.LEFT, font, 0.0)
		D.diamond(self, Vector2(x_name - 28.0 + slide, top + 25.0), 9.0, D.with_alpha(kc, appear), 1.0, 0.8)
		var name_w := D.text(self, Vector2(x_name + slide, base), str(row.get("name", "?")), 26,
				D.with_alpha(Color.WHITE if is_player else D.INK, appear), D.LEFT, font, 0.0)
		if is_player:
			var tag := Rect2(x_name + slide + name_w + 14.0, top + 14.0, 50.0, 23.0)
			draw_rect(tag, D.with_alpha(kc, 0.9 * appear), false, 1.5)
			D.text(self, Vector2(tag.get_center().x, tag.end.y - 6.0), "YOU", 14, D.with_alpha(kc, appear), D.CENTER, null, 0.0)
		D.text(self, Vector2(x_time + slide, base), HudFormat.time_text(float(row.get("time", -1.0))), 26, D.with_alpha(D.INK, appear), D.RIGHT, font, 0.0)
		var bl := float(row.get("best_lap", -1.0))
		var is_fastest := bl > 0.0 and is_equal_approx(bl, fastest)
		D.text(self, Vector2(x_best + slide, base), HudFormat.time_text(bl), 22,
				D.with_alpha(D.MAGENTA.lerp(Color.WHITE, 0.2) if is_fastest else D.DIM, appear), D.RIGHT, font, 0.0)
	var beat := 0.5 + 0.5 * sin(hud.time * 4.0)
	D.glow_text(self, Vector2(cx, r.end.y - 28.0), hud.results_prompt, 24, D.with_alpha(Color.WHITE, 0.55 + 0.45 * beat), D.CYAN, D.CENTER)


# ---------------------------------------------------------------------------
# pause
# ---------------------------------------------------------------------------

func _pause() -> void:
	draw_rect(Rect2(0.0, 0.0, w, h), D.with_alpha(D.BG, 0.62))
	# on a pad the card has one line more: the pad's menu buttons are all named here
	var card_h := 454.0 if hud.pad_mode else 400.0
	var r := Rect2(cx - 350.0, (h - card_h) * 0.5, 700.0, card_h)
	D.plate(self, r, D.CYAN, 22.0, 0.9)
	D.neon_text(self, Vector2(cx, r.position.y + 138.0), "PAUSED", 104, D.CYAN, D.CENTER, D.wide_font(), 5)
	draw_line(Vector2(r.position.x + 60.0, r.position.y + 176.0), Vector2(r.end.x - 60.0, r.position.y + 176.0), D.with_alpha(D.CYAN, 0.5), 1.5)
	if hud.pad_mode:
		_rich(Vector2(cx, r.position.y + 222.0), [["k", "START", D.INK], ["t", "  resume", D.INK], ["t", "      ", D.DIM],
				["k", "Y", D.INK], ["t", "  restart race", D.INK], ["t", "      ", D.DIM],
				["k", "BACK", D.INK], ["t", "  quit to title", D.INK]], 19, null, D.CENTER)
		_rich(Vector2(cx, r.position.y + 276.0), [["k", hud.settings_key, D.INK], ["t", "  settings", D.INK]], 19, null, D.CENTER)
		# Back does something else out on the road, and a stuck player looks for it here
		_rich(Vector2(cx, r.position.y + 330.0), [["t", "in the race:   ", D.DIM], ["k", hud.respawn_key, D.INK],
				["t", "  puts you back on the road", D.INK]], 19, null, D.CENTER)
	else:
		_rich(Vector2(cx, r.position.y + 226.0), [["k", "ESC", D.INK], ["t", "  or  ", D.DIM], ["k", "P", D.INK], ["t", "  resume", D.INK],
				["t", "      ", D.DIM], ["k", "R", D.INK], ["t", "  respawn", D.INK]], 19, null, D.CENTER)
		_rich(Vector2(cx, r.position.y + 276.0), [["k", "M", D.INK], ["t", "  mute", D.INK], ["t", "      ", D.DIM],
				["k", "F", D.INK], ["t", "  fullscreen", D.INK], ["t", "      ", D.DIM],
				["k", hud.settings_key, D.INK], ["t", "  settings", D.INK]], 19, null, D.CENTER)
	var beat := 0.5 + 0.5 * sin(hud.time * 4.0)
	D.glow_text(self, Vector2(cx, r.end.y - 40.0), hud.pause_prompt, 22, D.with_alpha(Color.WHITE, 0.55 + 0.45 * beat), D.CYAN, D.CENTER)


# ---------------------------------------------------------------------------
# settings
# ---------------------------------------------------------------------------

# The list comes from the game (Hud.set_settings): this only paints it. One row is
# selected (a lit band, arrows either side of a value that can change); rows that mean
# nothing right now are dimmed; under the list, the explanation of the selected row.
func _settings() -> void:
	draw_rect(Rect2(0.0, 0.0, w, h), D.with_alpha(D.BG, 0.62))
	var rows := hud.settings_rows
	var n := rows.size()
	var head_h := 116.0
	var list_h := n * SETTINGS_ROW_H + 24.0
	var hint_h := 94.0
	var card_h := head_h + list_h + hint_h + 66.0
	var r := Rect2(cx - SETTINGS_W * 0.5, maxf(y0, (h - card_h) * 0.5), SETTINGS_W, card_h)
	D.plate(self, r, D.CYAN, 22.0, 0.94)          # a little denser than the pause card: this one is read, not glanced at
	D.neon_text(self, Vector2(cx, r.position.y + 84.0), "SETTINGS", 60, D.CYAN, D.CENTER, D.wide_font(), 4)
	draw_line(Vector2(r.position.x + 60.0, r.position.y + head_h), Vector2(r.end.x - 60.0, r.position.y + head_h), D.with_alpha(D.CYAN, 0.5), 1.5)

	var font := D.display_font()
	var label_x := r.position.x + 76.0
	var value_x := r.end.x - 250.0                # the values are centred on this line
	var beat := 0.5 + 0.5 * sin(hud.time * 4.0)
	for i in n:
		var row: Dictionary = rows[i]
		var top := r.position.y + head_h + 12.0 + i * SETTINGS_ROW_H
		var selected := i == hud.settings_index
		var label_col := D.INK
		var value_col := D.CYAN.lerp(Color.WHITE, 0.4)
		if not bool(row.get("enabled", true)):
			label_col = D.with_alpha(D.DIM, 0.42)
			value_col = label_col
		elif selected:
			var band := D.chamfer(Rect2(r.position.x + 40.0, top + 4.0, SETTINGS_W - 80.0, SETTINGS_ROW_H - 8.0), 10.0)
			draw_colored_polygon(band, D.with_alpha(D.CYAN, 0.16))
			D.polyline(self, band, D.with_alpha(D.CYAN, 0.9), 1.5, 1.0, true)
			label_col = Color.WHITE
			value_col = Color.WHITE
			if bool(row.get("arrows", false)):
				for side in 2:
					var dir := -1.0 if side == 0 else 1.0
					D.chevrons(self, Vector2(value_x + dir * (178.0 + 4.0 * beat), top + SETTINGS_ROW_H * 0.5), dir, 11.0,
							D.with_alpha(D.CYAN, 0.6 + 0.4 * beat), 1)
		D.text(self, Vector2(label_x, top + 34.0), str(row.get("label", "")), 24, label_col, D.LEFT, font, 0.0)
		D.text(self, Vector2(value_x, top + 34.0), str(row.get("value", "")), 24, value_col, D.CENTER, font, 0.0)

	var hint_y := r.position.y + head_h + list_h
	draw_line(Vector2(r.position.x + 60.0, hint_y), Vector2(r.end.x - 60.0, hint_y), D.with_alpha(D.CYAN, 0.3), 1.0)
	for i in mini(hud.settings_hint.size(), 2):
		D.text(self, Vector2(cx, hint_y + 38.0 + i * 31.0), hud.settings_hint[i], SETTINGS_HINT_SIZE, D.INK if i == 0 else D.DIM, D.CENTER, null, 0.0)

	var gap: Array = ["t", "      ", D.DIM]
	if hud.pad_mode:
		_rich(Vector2(cx, r.end.y - 28.0), [["k", "D-PAD", D.INK], ["t", "  choose", D.INK], gap,
				["k", "A", D.INK], ["t", "  change", D.INK], gap, ["k", "B", D.INK], ["t", "  back", D.INK]], 19, null, D.CENTER)
	else:
		_rich(Vector2(cx, r.end.y - 28.0), [["k", "^", D.INK], ["k", "v", D.INK], ["t", "  choose", D.INK], gap,
				["k", "<", D.INK], ["k", ">", D.INK], ["t", "  change", D.INK], gap, ["k", "ESC", D.INK], ["t", "  back", D.INK]], 19, null, D.CENTER)


# ---------------------------------------------------------------------------
# one line of mixed text and key caps
# ---------------------------------------------------------------------------

## tokens: [["t", text, colour], ["k", key label, colour], ...]. pos = baseline.
func _rich(pos: Vector2, tokens: Array, size: int, font: Font = null, align: int = D.LEFT) -> void:
	var f := font if font != null else D.label_font()
	var key_h := size * 1.6
	var total := 0.0
	for tk: Array in tokens:
		total += D.key_width(tk[1], key_h) + 4.0 if tk[0] == "k" else D.text_width(tk[1], size, f)
	var x := pos.x - total * 0.5 * align
	for tk: Array in tokens:
		if tk[0] == "k":
			x += D.key_cap(self, Vector2(x + 2.0, pos.y - key_h * 0.74), tk[1], key_h, tk[2]) + 4.0
		else:
			x += D.text(self, Vector2(x, pos.y), tk[1], size, tk[2], D.LEFT, f, 0.0)
