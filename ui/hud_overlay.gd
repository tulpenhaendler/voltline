extends HudLayer
## Countdown (3, 2, 1, GO!), the banner line ("FINAL LAP", section names), the respawn
## notice and the wrong-way notice.

const D := preload("res://ui/hud_draw.gd")

const COUNT_COLORS: Array[Color] = [Color("#5dff6a"), Color("#3df2ff"), Color("#ffe94a"), Color("#ff2bd6")]   # GO, 1, 2, 3
const COUNT_SIZE := 230
const GO_SIZE := 170
const BANNER_SIZE := 42

var warm_up: bool = false         # set by Hud: the next repaint also rasterises the big lettering


func _draw() -> void:
	if not begin():
		return
	hud.frames_drawn += 1
	if warm_up:
		warm_up = false
		_warm()
	_countdown()
	_banner()
	_respawn()
	_wrong_way()
	origin()


# Draws every big piece of lettering the race is going to need once, invisibly (alpha
# 1/500), so its glyphs and their outlines are in the font cache before the countdown
# starts. Without this the frame that shows "3" took about 10 ms and the GO! frame 12.
func _warm() -> void:
	var ghost := Color(1.0, 1.0, 1.0, 0.002)
	var at := Vector2(cx, h * 0.5)
	D.neon_text(self, at, "321", COUNT_SIZE, ghost, D.CENTER, D.wide_font(), 8)
	D.neon_text(self, at, "GO!", GO_SIZE, ghost, D.CENTER, D.wide_font(), 8)
	var letters := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var digits := "0123456789"
	var font := D.display_font()
	# banners; the drift and boost captions (28), the Overdrive captions (28, 30, 32),
	# the notices (26, 30), the charge popups (44); speed, lap and position digits
	D.glow_text(self, at, letters + digits + " ·!:.%+-/", BANNER_SIZE, ghost, ghost, D.CENTER, font)
	for size: int in [26, 28, 30]:
		D.glow_text(self, at, letters + "!", size, ghost, ghost, D.CENTER, font)
	D.glow_text(self, at, digits + "%", 32, ghost, ghost, D.CENTER, font)
	D.glow_text(self, at, digits + "+%", 44, ghost, ghost, D.CENTER, font)
	for size: int in [50, 64, 80]:
		D.glow_text(self, at, digits, size, ghost, ghost, D.CENTER, font)
	D.text(self, at, digits + ":.-", 32, ghost, D.CENTER, font, 0.0)


func _countdown() -> void:
	var label := hud.countdown_text()
	if label.is_empty():
		return
	var is_go := hud.count_n == 0
	var t := hud.go_t if is_go else hud.count_t
	var col := COUNT_COLORS[clampi(hud.count_n, 0, 3)]
	var centre := Vector2(cx, h * 0.36)
	var a := 1.0
	var zoom := 1.0
	if is_go:
		a = 1.0 - smoothstep(Hud.GO_LIFE - 0.45, Hud.GO_LIFE, t)
		zoom = 0.55 + 0.45 * D.ease_back(t / 0.2) + 0.12 * t
	else:
		a = 1.0 - smoothstep(0.78, 1.0, t)
		zoom = 1.0 + 0.75 * (1.0 - D.ease_out(t / 0.24))
	draw_circle(centre, 205.0, D.with_alpha(D.BG, 0.42 * a))
	if is_go:
		# a shock ring instead of the timer ring
		D.ring(self, centre, 150.0 + 260.0 * D.ease_out(t / 0.7), D.with_alpha(col, a * (1.0 - smoothstep(0.2, 0.7, t))), 4.0, 1.5)
	else:
		# the ring empties as the second runs out
		var left := clampf(1.0 - t, 0.0, 1.0)
		D.ring(self, centre, 172.0, D.with_alpha(col, 0.2 * a), 3.0, 0.0)
		D.arc(self, centre, 172.0, -PI * 0.5, -PI * 0.5 + TAU * left, D.with_alpha(col, a), 5.0, 1.4)
		for i in 3:
			# three lamps under the number, lit one by one
			var lit := (3 - hud.count_n) >= i
			D.diamond(self, centre + Vector2((i - 1) * 46.0, 118.0), 11.0, D.with_alpha(col if lit else D.DIM, a * (1.0 if lit else 0.5)),
					1.0 if lit else 0.0, 1.4 if lit else 0.0)
	var size := GO_SIZE if is_go else COUNT_SIZE
	pivot(centre, zoom)
	D.neon_text(self, Vector2(0.0, size * 0.34 - (0.0 if is_go else 18.0)), label, size, D.with_alpha(col, a), D.CENTER, D.wide_font(), 8)
	origin()


func _banner() -> void:
	if hud.banner.is_empty():
		return
	var t := hud.banner_t
	var life := hud.banner_life
	var a := smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(life - 0.35, life, t))
	var slide := (1.0 - D.ease_out(t / 0.28)) * 90.0
	var col := hud.banner_color
	var font := D.display_font()
	# the banner lives in the top strip, between the position plate and the lap plate,
	# where it is over sky on flat road and never over the road ahead in a loop or a
	# roll: shrink long text to fit
	var room := (x1 - x0) - 2.0 * 320.0
	var size := BANNER_SIZE
	var tw := D.text_width(hud.banner, size, font)
	if tw + 112.0 > room:
		size = maxi(int(size * (room - 112.0) / tw), 20)
		tw = D.text_width(hud.banner, size, font)
	var centre := Vector2(cx + slide, y0 + 46.0)
	var band := Rect2(centre.x - tw * 0.5 - 56.0, centre.y - 34.0, tw + 112.0, 68.0)
	var rule := clampf((room - band.size.x) * 0.5 - 14.0, 0.0, 170.0)
	draw_colored_polygon(D.chamfer(band, 18.0), D.with_alpha(D.BG, 0.72 * a))
	D.polyline(self, D.chamfer(band, 18.0), D.with_alpha(col, 0.9 * a), 2.0, 1.2, true)
	# rules running out to both sides
	for side in 2:
		var dir := -1.0 if side == 0 else 1.0
		var from := Vector2(band.get_center().x + dir * (band.size.x * 0.5 + 12.0), centre.y)
		var reach := rule * D.ease_out(t / 0.5)
		D.line(self, from, from + Vector2(dir * reach, 0.0), D.with_alpha(col, 0.8 * a), 2.0)
		D.line(self, from + Vector2(dir * 10.0, 9.0), from + Vector2(dir * reach * 0.6, 9.0), D.with_alpha(col, 0.4 * a), 1.5, 0.0)
	D.glow_text(self, Vector2(centre.x, centre.y + size * 0.36), hud.banner, size, D.with_alpha(Color.WHITE.lerp(col, 0.25), a), col, D.CENTER, font)


## Shown while the kart is being put back on the road. Bottom centre: clear of the
## kart it is about (which blinks in at about 65 % of the screen height).
func _respawn() -> void:
	if hud.respawn_a <= 0.01:
		return
	var a := hud.respawn_a
	var centre := Vector2(cx, h * 0.84)
	var label := "RESPAWNING"
	var tw := D.text_width(label, 26, D.display_font())
	var band := Rect2(centre.x - tw * 0.5 - 60.0, centre.y - 24.0, tw + 120.0, 48.0)
	draw_colored_polygon(D.chamfer(band, 12.0), D.with_alpha(D.BG, 0.7 * a))
	D.polyline(self, D.chamfer(band, 12.0), D.with_alpha(D.RED, 0.9 * a), 1.5, 1.0, true)
	D.glow_text(self, Vector2(centre.x, centre.y + 9.0), label, 26, D.with_alpha(Color.WHITE, a), D.RED, D.CENTER)
	# a spinner on each side
	var spin := hud.time * 7.0
	for side in 2:
		var c := Vector2(centre.x + (tw * 0.5 + 30.0) * (-1.0 if side == 0 else 1.0), centre.y)
		D.arc(self, c, 9.0, spin, spin + 4.2, D.with_alpha(D.RED, a), 2.5, 0.8)


## Shown while the player drives back up the lap: what is wrong, and the way out.
func _wrong_way() -> void:
	if hud.wrong_way_a <= 0.01:
		return
	var a := hud.wrong_way_a
	var beat := 0.5 + 0.5 * sin(hud.time * 8.0)
	var centre := Vector2(cx, h * 0.24)
	var label := "WRONG WAY"
	var font := D.display_font()
	var tw := D.text_width(label, 64, font)
	var band := Rect2(centre.x - tw * 0.5 - 96.0, centre.y - 50.0, tw + 192.0, 132.0)
	draw_colored_polygon(D.chamfer(band, 18.0), D.with_alpha(D.BG, 0.74 * a))
	D.polyline(self, D.chamfer(band, 18.0), D.with_alpha(D.RED, (0.55 + 0.45 * beat) * a), 2.5, 1.4, true)
	D.glow_text(self, Vector2(centre.x, centre.y + 20.0), label, 64, D.with_alpha(Color.WHITE.lerp(D.RED, 0.3 * beat), a), D.RED, D.CENTER, font)
	# a U-turn arrow on each side
	for side in 2:
		var dir := -1.0 if side == 0 else 1.0
		var c := Vector2(centre.x + dir * (tw * 0.5 + 50.0), centre.y - 2.0)
		D.arc(self, c, 15.0, PI, TAU, D.with_alpha(D.RED, a), 3.0, 1.0)
		D.line(self, c + Vector2(-15.0, 0.0), c + Vector2(-15.0, 16.0), D.with_alpha(D.RED, a), 3.0)
		D.line(self, c + Vector2(15.0, 0.0), c + Vector2(15.0, 16.0), D.with_alpha(D.RED, a), 3.0)
		draw_colored_polygon(PackedVector2Array([c + Vector2(15.0, 26.0), c + Vector2(6.0, 14.0), c + Vector2(24.0, 14.0)]), D.with_alpha(D.RED, a))
	# the way out: the respawn button turns the kart round
	var hint := "  PUTS YOU BACK ON THE ROAD"
	var key_h := 34.0
	var key_w := D.key_width(hud.respawn_key, key_h)
	var hw := D.text_width(hint, 22, D.label_font())
	var x := centre.x - (key_w + hw) * 0.5
	D.key_cap(self, Vector2(x, centre.y + 40.0), hud.respawn_key, key_h, D.with_alpha(D.INK, a))
	D.text(self, Vector2(x + key_w, centre.y + 64.0), hint, 22, D.with_alpha(D.INK, a), D.LEFT, null, 0.0)
