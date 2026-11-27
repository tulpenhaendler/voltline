class_name HudDraw
extends RefCounted
## Neon vector primitives for the HUD: glowing lines, arcs and outlines, dark backing
## plates, text with a halo, hollow "neon tube" lettering, key caps and small icons.
## Everything is drawn with CanvasItem draw calls on the item passed in (no textures,
## no fonts besides the engine's built-in one).
##
## The 2D canvas does not get the 3D glow pass, so glow is faked: every line is drawn
## as two wide, faint passes under a bright antialiased core.

# palette (DESIGN.md section 3)
const INK := Color("#f2f6ff")
const DIM := Color("#97a1c4")
const BG := Color("#05010d")
const CYAN := Color("#18e0ff")
const MAGENTA := Color("#ff2bd6")
const LIME := Color("#c8ff2b")
const CELL := Color("#5dff6a")
const POWER := Color("#ffb428")
const VIOLET := Color("#b98cff")
const RED := Color("#ff4d6d")
const SILVER := Color("#cfdcff")
const BRONZE := Color("#ff9d5c")
const STAGE: Array[Color] = [Color("#3df2ff"), Color("#ffe94a"), Color("#ff4df0")]
const STAGE_NAMES: Array[String] = ["SPARK", "SURGE", "PLASMA"]

const LEFT := 0
const CENTER := 1
const RIGHT := 2

static var _display: FontVariation
static var _label: FontVariation
static var _wide: FontVariation


## Bold italic: numbers and headings.
static func display_font() -> Font:
	if _display == null:
		_display = FontVariation.new()
		_display.base_font = ThemeDB.fallback_font
		_display.variation_embolden = 0.85
		_display.variation_transform = Transform2D(Vector2(1.0, 0.2), Vector2(0.0, 1.0), Vector2.ZERO)
		_display.spacing_glyph = 1
	return _display


## Semi-bold, slightly spaced: small captions and body text.
static func label_font() -> Font:
	if _label == null:
		_label = FontVariation.new()
		_label.base_font = ThemeDB.fallback_font
		_label.variation_embolden = 0.4
		_label.spacing_glyph = 1
	return _label


## Bold italic with wide tracking: the logo and the big overlays.
static func wide_font() -> Font:
	if _wide == null:
		_wide = FontVariation.new()
		_wide.base_font = ThemeDB.fallback_font
		_wide.variation_embolden = 1.0
		_wide.variation_transform = Transform2D(Vector2(1.0, 0.2), Vector2(0.0, 1.0), Vector2.ZERO)
		_wide.spacing_glyph = 6
	return _wide


static func text_width(s: String, size: int, font: Font = null) -> float:
	var f := font if font != null else label_font()
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Text with its baseline at pos; align shifts it relative to pos.x. halo is the
## opacity of the dark outline that keeps it readable over the scene. Returns the width.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align: int = LEFT,
		font: Font = null, halo: float = 0.85) -> float:
	var f := font if font != null else label_font()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := Vector2(pos.x - w * 0.5 * align, pos.y)
	if halo > 0.0:
		@warning_ignore("integer_division")
		ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(3, size / 5), Color(BG.r, BG.g, BG.b, halo * col.a))
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w


## Text with a coloured glow around it (on top of a dark halo).
static func glow_text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, glow: Color,
		align: int = LEFT, font: Font = null) -> float:
	var f := font if font != null else display_font()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := Vector2(pos.x - w * 0.5 * align, pos.y)
	var a := col.a
	@warning_ignore("integer_division")
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 3), Color(BG.r, BG.g, BG.b, 0.5 * a))
	@warning_ignore("integer_division")
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(3, size / 5), Color(glow.r, glow.g, glow.b, 0.22 * a))
	@warning_ignore("integer_division")
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, size / 11), Color(glow.r, glow.g, glow.b, 0.4 * a))
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w


## Hollow lettering: a glowing tube along the glyph outlines with a white-hot core,
## over a dark backing (the outline pass is a band centred on the glyph edge).
static func neon_text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align: int = CENTER,
		font: Font = null, tube: int = 3) -> float:
	var f := font if font != null else wide_font()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := Vector2(pos.x - w * 0.5 * align, pos.y)
	var a := col.a
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(BG.r, BG.g, BG.b, 0.8 * a))
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tube + 14, Color(BG.r, BG.g, BG.b, 0.45 * a))
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tube + 10, Color(col.r, col.g, col.b, 0.14 * a))
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tube + 5, Color(col.r, col.g, col.b, 0.3 * a))
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tube, col)
	# white-hot core; never thinner than 2 (a 1 px outline pass renders as a filled glyph)
	@warning_ignore("integer_division")
	ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, tube / 3), Color(1.0, 1.0, 1.0, 0.85 * a))
	return w


static func line(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, width: float = 2.0, glow: float = 1.0) -> void:
	if glow > 0.0:
		ci.draw_line(a, b, Color(col.r, col.g, col.b, col.a * 0.1 * glow), width + 8.0)
		ci.draw_line(a, b, Color(col.r, col.g, col.b, col.a * 0.2 * glow), width + 3.5)
	ci.draw_line(a, b, col, width, true)


static func polyline(ci: CanvasItem, pts: PackedVector2Array, col: Color, width: float = 2.0, glow: float = 1.0,
		closed: bool = false) -> void:
	if pts.size() < 2:
		return
	var p := pts
	if closed:
		p = pts.duplicate()
		p.append(pts[0])
	if glow > 0.0:
		ci.draw_polyline(p, Color(col.r, col.g, col.b, col.a * 0.1 * glow), width + 8.0)
		ci.draw_polyline(p, Color(col.r, col.g, col.b, col.a * 0.2 * glow), width + 3.5)
	ci.draw_polyline(p, col, width, true)


## Arc from angle a0 to a1 (radians, screen convention: 0 = right, PI/2 = down).
static func arc(ci: CanvasItem, center: Vector2, radius: float, a0: float, a1: float, col: Color,
		width: float = 2.0, glow: float = 1.0) -> void:
	if absf(a1 - a0) < 0.0005 or radius <= 0.0:
		return
	var n := maxi(int(absf(a1 - a0) * radius / 6.0), 4)
	if glow > 0.0:
		ci.draw_arc(center, radius, a0, a1, n, Color(col.r, col.g, col.b, col.a * 0.1 * glow), width + 8.0)
		ci.draw_arc(center, radius, a0, a1, n, Color(col.r, col.g, col.b, col.a * 0.2 * glow), width + 3.5)
	ci.draw_arc(center, radius, a0, a1, n, col, width, true)


static func ring(ci: CanvasItem, center: Vector2, radius: float, col: Color, width: float = 2.0, glow: float = 1.0) -> void:
	arc(ci, center, radius, 0.0, TAU, col, width, glow)


## Rectangle with the top-left and bottom-right corners cut.
static func chamfer(rect: Rect2, cut: float) -> PackedVector2Array:
	var c := minf(cut, minf(rect.size.x, rect.size.y) * 0.5)
	var a := rect.position
	var b := rect.end
	return PackedVector2Array([Vector2(a.x + c, a.y), Vector2(b.x, a.y), Vector2(b.x, b.y - c),
			Vector2(b.x - c, b.y), Vector2(a.x, b.y), Vector2(a.x, a.y + c)])


## Dark backing plate with a neon border: what makes the HUD readable over the world.
static func plate(ci: CanvasItem, rect: Rect2, col: Color, cut: float = 14.0, fill: float = 0.8, border: float = 0.8) -> void:
	var pts := chamfer(rect, cut)
	ci.draw_colored_polygon(pts, Color(BG.r, BG.g, BG.b, fill))
	if border > 0.0:
		polyline(ci, pts, Color(col.r, col.g, col.b, border * col.a), 1.5, 0.8, true)
		# accent ticks on the two cut corners
		var c := minf(cut, minf(rect.size.x, rect.size.y) * 0.5)
		var a := rect.position
		var b := rect.end
		ci.draw_line(Vector2(a.x + c + 6.0, a.y + 5.0), Vector2(a.x + c + 34.0, a.y + 5.0), Color(col.r, col.g, col.b, 0.55 * col.a), 2.0)
		ci.draw_line(Vector2(b.x - c - 34.0, b.y - 5.0), Vector2(b.x - c - 6.0, b.y - 5.0), Color(col.r, col.g, col.b, 0.55 * col.a), 2.0)


## Square-ish pip standing on a corner. fill 0..1 fills it from the bottom.
static func diamond(ci: CanvasItem, center: Vector2, r: float, col: Color, fill: float = 0.0, glow: float = 1.0) -> void:
	var pts := PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)])
	ci.draw_colored_polygon(pts, Color(BG.r, BG.g, BG.b, 0.8 * col.a))
	if fill >= 0.999:
		ci.draw_colored_polygon(pts, col)
	elif fill > 0.02:
		# the part of the diamond below the fill line
		var y := center.y + r - 2.0 * r * fill
		var half := r - absf(y - center.y)
		if y >= center.y:
			ci.draw_colored_polygon(PackedVector2Array([Vector2(center.x - half, y), Vector2(center.x + half, y),
					center + Vector2(0, r)]), Color(col.r, col.g, col.b, 0.75 * col.a))
		else:
			ci.draw_colored_polygon(PackedVector2Array([Vector2(center.x - half, y), Vector2(center.x + half, y),
					center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)]), Color(col.r, col.g, col.b, 0.75 * col.a))
	polyline(ci, pts, col, 2.0, glow, true)


## Lightning bolt outline inside rect.
static func bolt(ci: CanvasItem, rect: Rect2, col: Color, width: float = 2.0, glow: float = 1.0, filled: bool = false) -> void:
	var unit := PackedVector2Array([Vector2(0.58, 0.0), Vector2(0.08, 0.57), Vector2(0.44, 0.57), Vector2(0.3, 1.0),
			Vector2(0.92, 0.38), Vector2(0.56, 0.38), Vector2(0.8, 0.0)])
	var pts := PackedVector2Array()
	for p in unit:
		pts.append(rect.position + p * rect.size)
	if filled:
		# two convex halves: the upper and the lower blade
		ci.draw_colored_polygon(PackedVector2Array([pts[0], pts[6], pts[5], pts[2], pts[1]]), Color(col.r, col.g, col.b, 0.85 * col.a))
		ci.draw_colored_polygon(PackedVector2Array([pts[5], pts[4], pts[3], pts[2]]), Color(col.r, col.g, col.b, 0.85 * col.a))
	polyline(ci, pts, col, width, glow, true)


## Small battery: body, terminal and `cells` segments of which `lit` are filled.
static func battery(ci: CanvasItem, rect: Rect2, col: Color, cells: int = 3, lit: int = 3, glow: float = 1.0) -> void:
	var nub := minf(rect.size.x * 0.08, 6.0)
	var body := Rect2(rect.position, Vector2(rect.size.x - nub, rect.size.y))
	ci.draw_rect(body, Color(BG.r, BG.g, BG.b, 0.8 * col.a))
	var pad := maxf(rect.size.y * 0.16, 2.0)
	var inner := body.grow(-pad)
	var gap := maxf(pad * 0.7, 1.5)
	var cw := (inner.size.x - gap * (cells - 1)) / cells
	for i in cells:
		var cell := Rect2(inner.position.x + i * (cw + gap), inner.position.y, cw, inner.size.y)
		if i < lit:
			ci.draw_rect(cell, col)
		else:
			ci.draw_rect(cell, Color(col.r, col.g, col.b, 0.3 * col.a), false, 1.0)
	polyline(ci, PackedVector2Array([body.position, Vector2(body.end.x, body.position.y), body.end,
			Vector2(body.position.x, body.end.y)]), col, 2.0, glow, true)
	ci.draw_rect(Rect2(body.end.x, rect.position.y + rect.size.y * 0.3, nub, rect.size.y * 0.4), col)


## Width key_cap() gives a key of this height.
static func key_width(label: String, height: float = 30.0) -> float:
	if label == "<" or label == ">" or label == "^" or label == "v":
		return height
	return maxf(height, text_width(label, int(height * 0.52), label_font()) + height * 0.6)


## Keyboard key. label "<", ">", "^" or "v" draws an arrow. pos = top-left. Returns the width.
static func key_cap(ci: CanvasItem, pos: Vector2, label: String, height: float = 30.0, col: Color = INK) -> float:
	var size := int(height * 0.52)
	var is_arrow := label == "<" or label == ">" or label == "^" or label == "v"
	var w := key_width(label, height)
	var rect := Rect2(pos, Vector2(w, height))
	var pts := chamfer(rect, height * 0.2)
	ci.draw_colored_polygon(pts, Color(0.1, 0.07, 0.2, 0.92 * col.a))
	polyline(ci, pts, col, 1.5, 0.6, true)
	ci.draw_line(Vector2(rect.position.x + height * 0.2, rect.end.y - 3.0), Vector2(rect.end.x - height * 0.3, rect.end.y - 3.0),
			Color(col.r, col.g, col.b, 0.4 * col.a), 1.5)
	var c := rect.get_center()
	if is_arrow:
		var r := height * 0.2
		var dir := Vector2.RIGHT
		match label:
			"<": dir = Vector2.LEFT
			"^": dir = Vector2.UP
			"v": dir = Vector2.DOWN
		var side := Vector2(-dir.y, dir.x)
		ci.draw_colored_polygon(PackedVector2Array([c + dir * r * 1.2, c - dir * r * 0.8 + side * r, c - dir * r * 0.8 - side * r]), col)
	else:
		text(ci, Vector2(c.x, c.y + size * 0.36), label, size, col, CENTER, label_font(), 0.0)
	return w


## Two chevrons pointing along dir (+1 right, -1 left), centred on c.
static func chevrons(ci: CanvasItem, c: Vector2, dir: float, size: float, col: Color, count: int = 2, glow: float = 1.0) -> void:
	for i in count:
		var x := c.x + (i - (count - 1) * 0.5) * size * 0.9 * dir
		polyline(ci, PackedVector2Array([Vector2(x - size * 0.35 * dir, c.y - size * 0.6), Vector2(x + size * 0.35 * dir, c.y),
				Vector2(x - size * 0.35 * dir, c.y + size * 0.6)]), col, 2.5, glow)


## Deterministic 0..1 noise from an integer (flicker, lightning).
static func hash01(n: int) -> float:
	var x := (n * 374761393 + 668265263) & 0x7fffffff
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
	return float(x ^ (x >> 16)) / 2147483647.0


static func ease_out(t: float) -> float:
	var k := 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - k * k * k


## Overshooting ease for pops: 0 -> 1 with a bounce past 1.
static func ease_back(t: float) -> float:
	var k := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + k * k * (2.7 * k + 1.7)


static func with_alpha(col: Color, a: float) -> Color:
	return Color(col.r, col.g, col.b, col.a * a)
