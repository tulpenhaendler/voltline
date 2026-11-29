extends SceneTree
## StrokeFont: the glyph tables (every glyph of the Latin set, the box and the stroke
## lengths of each, sane advances; the hanzi: a full em wide, a body that fills the
## square and sits in its middle), measuring, alignment, the stroke-to-quad geometry and
## what write() puts into a WireBuf. How the lettering looks is checked by eye on the
## specimen sheets of shot_level_font.

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const DIGITS := "0123456789"
const PUNCTUATION := ".,:;!?-+/'\"&%#()<>=*"
const ARROWS := "←→↑↓↖↗"
## The characters the level was promised (DESIGN.md section 15 signage). One that is
## taken out of StrokeFont.HANZI has to be taken out here too: that is a decision.
const HANZI := "台北夜市小吃大中山水火天口入出門寺吉平安冰茶牛肉包子米光月東西南花豆龍"
const EPS := 1.0e-4

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	_test_latin_set()
	_test_hanzi()
	_test_lookup()
	_test_measure()
	_test_alignment()
	_test_quads()
	_test_joints()
	_test_write()
	if _fails.is_empty():
		print("TEST level_font: PASS")
	else:
		print("TEST level_font: FAIL ", "; ".join(_fails))
	quit(0 if _fails.is_empty() else 1)


# --- helpers -------------------------------------------------------------------

func _segments(lines: Array) -> int:
	var count := 0
	for line: PackedVector2Array in lines:
		count += line.size() - 1
	return count


func _bounds(lines: Array) -> Rect2:
	var box := Rect2()
	var first := true
	for line: PackedVector2Array in lines:
		for p in line:
			if first:
				box = Rect2(p, Vector2.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box


func _same_lines(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var la: PackedVector2Array = a[i]
		var lb: PackedVector2Array = b[i]
		if la.size() != lb.size():
			return false
		for k in la.size():
			if not la[k].is_equal_approx(lb[k]):
				return false
	return true


# every stroke: at least two points, none repeated, all inside the box
func _check_strokes(ch: String, box: Rect2) -> void:
	var lines := StrokeFont.strokes(ch)
	_check(not lines.is_empty(), "'%s' has no strokes" % ch)
	for line: PackedVector2Array in lines:
		_check(line.size() >= 2, "'%s': a stroke of %d point(s)" % [ch, line.size()])
		for i in line.size():
			var p := line[i]
			_check(p.x >= box.position.x and p.x <= box.end.x and p.y >= box.position.y and p.y <= box.end.y,
					"'%s': point %s outside the glyph box" % [ch, str(p)])
			if i > 0:
				_check(p.distance_to(line[i - 1]) > 0.005, "'%s': zero-length segment at %s" % [ch, str(p)])


# --- the tables ------------------------------------------------------------------

func _test_latin_set() -> void:
	var box := Rect2(-0.05, -0.25, 1.1, 1.3)          # x -0.05 .. 1.05, y -0.25 .. 1.05
	for ch in LETTERS + DIGITS + PUNCTUATION + ARROWS:
		_check(StrokeFont.has(ch), "glyph '%s' is missing" % ch)
		if not StrokeFont.has(ch):
			continue
		_check_strokes(ch, box)
		var adv := StrokeFont.advance(ch)
		_check(adv >= 0.25 - EPS and adv <= 1.2 + EPS, "advance of '%s' is %.3f" % [ch, adv])
		# the strokes sit inside the advance, with air on both sides
		var b := _bounds(StrokeFont.strokes(ch))
		_check(b.position.x > 0.05 and b.end.x < adv - 0.05, "'%s' has no side bearing: x %.3f .. %.3f of %.3f" % [ch, b.position.x, b.end.x, adv])
	# a space is a glyph without strokes
	_check(StrokeFont.has(" "), "the space is missing")
	_check(StrokeFont.strokes(" ").is_empty(), "the space has strokes")
	_check(StrokeFont.advance(" ") >= 0.25 and StrokeFont.advance(" ") <= 1.2, "advance of the space")
	# capitals stand on the baseline and reach the cap height; digits too
	for ch in LETTERS + DIGITS:
		var b := _bounds(StrokeFont.strokes(ch))
		_check(absf(b.end.y - 1.0) < EPS, "'%s' does not reach the cap height: top %.3f" % [ch, b.end.y])
		if ch != "Q":
			_check(absf(b.position.y) < EPS, "'%s' does not stand on the baseline: bottom %.3f" % [ch, b.position.y])
	# widths: I and 1 narrow, M and W wide, the rest in between
	_check(StrokeFont.advance("I") < StrokeFont.advance("1") and StrokeFont.advance("1") < StrokeFont.advance("E"), "I and 1 are not the narrow ones")
	_check(StrokeFont.advance("M") > StrokeFont.advance("H") and StrokeFont.advance("W") > StrokeFont.advance("M"), "M and W are not the wide ones")
	_check(StrokeFont.advance("I") < 0.5 * StrokeFont.advance("H"), "I is as wide as half an H")
	# round letters are polygons of 8 to 12 corners
	for ch in "OCGS089":
		var most := 0
		for line: PackedVector2Array in StrokeFont.strokes(ch):
			most = maxi(most, line.size())
		_check(most >= 8 and most <= 13, "'%s' is drawn with a polyline of %d points" % [ch, most])
	# mirrored pairs really are mirror images
	for pair: String in ["←→", "↖↗", "()", "<>"]:
		var a := _bounds(StrokeFont.strokes(pair[0]))
		var b := _bounds(StrokeFont.strokes(pair[1]))
		_check(a.size.is_equal_approx(b.size) and is_equal_approx(StrokeFont.advance(pair[0]), StrokeFont.advance(pair[1])), "'%s' is not a mirrored pair" % pair)


func _test_hanzi() -> void:
	var box := Rect2(0.0, 0.0, 1.0, 1.0)
	for ch in HANZI:
		_check(StrokeFont.has(ch), "hanzi '%s' (U+%04X) is missing" % [ch, ch.unicode_at(0)])
	_check(StrokeFont.HANZI.size() == HANZI.length(), "the font has %d hanzi, this test knows %d" % [StrokeFont.HANZI.size(), HANZI.length()])
	for ch: String in StrokeFont.HANZI:
		var label := "'%s' (U+%04X)" % [ch, ch.unicode_at(0)]
		_check(ch.length() == 1 and ch.unicode_at(0) >= 0x4E00 and ch.unicode_at(0) <= 0x9FFF, label + " is not one CJK character")
		_check(StrokeFont.has(ch), label + ": has() is false")
		_check(is_equal_approx(StrokeFont.advance(ch), 1.0), label + ": advance %.3f" % StrokeFont.advance(ch))
		_check_strokes(ch, box)
		var lines := StrokeFont.strokes(ch)
		# 入 is two strokes and a 口 is drawn as two polylines, so two is the floor; no
		# character is fewer than three straight segments
		_check(lines.size() >= 2 and lines.size() <= 40, label + ": %d strokes" % lines.size())
		_check(_segments(lines) >= 3, label + ": %d segments" % _segments(lines))
		var b := _bounds(lines)
		_check(b.size.x >= 0.6 and b.size.y >= 0.6, label + ": body %.2f x %.2f em" % [b.size.x, b.size.y])
		var centre := b.get_center()
		_check(absf(centre.x - 0.5) <= 0.12 and absf(centre.y - 0.5) <= 0.12, label + ": body centred on %s" % str(centre))
		# air between two characters set side by side
		_check(b.position.x >= 0.05 and b.end.x <= 0.95, label + ": body touches the side of the em: x %.3f .. %.3f" % [b.position.x, b.end.x])


func _test_lookup() -> void:
	# lower case is upper case
	for ch in LETTERS:
		var low := ch.to_lower()
		_check(StrokeFont.has(low), "'%s' is missing" % low)
		_check(is_equal_approx(StrokeFont.advance(low), StrokeFont.advance(ch)), "advance of '%s' differs from '%s'" % [low, ch])
		_check(_same_lines(StrokeFont.strokes(low), StrokeFont.strokes(ch)), "strokes of '%s' differ from '%s'" % [low, ch])
	_check(_same_lines(StrokeFont.polylines("Neo Taipei", 2.0), StrokeFont.polylines("NEO TAIPEI", 2.0)), "mixed case is laid out differently")
	_check(is_equal_approx(StrokeFont.measure("night market", 1.5), StrokeFont.measure("NIGHT MARKET", 1.5)), "lower case measures differently")
	# characters the font lacks: skipped like a space, never an error
	for ch: String in ["é", "龘", "@", "_", "\n", "\t", "😀", ""]:
		_check(not StrokeFont.has(ch), "has('%s') is true" % ch.c_escape())
		_check(StrokeFont.strokes(ch).is_empty(), "'%s' has strokes" % ch.c_escape())
		_check(is_equal_approx(StrokeFont.advance(ch), StrokeFont.advance(" ")), "an unknown character does not advance like a space")
	_check(is_equal_approx(StrokeFont.measure("A@B", 1.0), StrokeFont.measure("A B", 1.0)), "an unknown character is not measured like a space")
	_check(_same_lines(StrokeFont.polylines("A龘@B", 1.0, StrokeFont.ALIGN_LEFT), StrokeFont.polylines("A  B", 1.0, StrokeFont.ALIGN_LEFT)), "unknown characters are not laid out like spaces")
	# the empty string
	_check(StrokeFont.measure("", 3.0) == 0.0 and StrokeFont.measure("", 3.0, 0.2) == 0.0, "the empty string has a width")
	_check(StrokeFont.polylines("", 1.0).is_empty() and StrokeFont.quads("", 1.0, 0.1).is_empty(), "the empty string has strokes")
	_check(StrokeFont.polylines("   ", 1.0).is_empty() and StrokeFont.quads("   ", 1.0, 0.1).is_empty(), "spaces have strokes")
	# only the first character of a longer string counts
	_check(_same_lines(StrokeFont.strokes("AB"), StrokeFont.strokes("A")), "strokes() of two characters")
	# what strokes() and polylines() hand out is the caller's own
	var mine := StrokeFont.strokes("A")
	var first: PackedVector2Array = mine[0]
	first[0] = Vector2(99.0, 99.0)
	first.append(Vector2(7.0, 7.0))
	mine.clear()
	var again := StrokeFont.strokes("A")
	_check(again.size() == 2 and (again[0] as PackedVector2Array).size() == 3 and (again[0] as PackedVector2Array)[0].x < 1.0, "strokes() hands out the font's own arrays")
	var laid := StrokeFont.polylines("A", 1.0, StrokeFont.ALIGN_LEFT)
	(laid[0] as PackedVector2Array)[0] = Vector2(99.0, 99.0)
	_check((StrokeFont.strokes("A")[0] as PackedVector2Array)[0].x < 1.0, "polylines() hands out the font's own arrays")


# --- layout ----------------------------------------------------------------------

func _test_measure() -> void:
	for text: String in ["NEO TAIPEI", "NIGHT MARKET 250 M", "← MARKET STREET   LANTERN SKYWAY →", "SPEED 40", "台北", "夜市 NIGHT MARKET", "I", " "]:
		var ems := 0.0
		for ch in text:
			ems += StrokeFont.advance(ch)
		_check(absf(StrokeFont.measure(text, 1.0) - ems) < EPS, "measure('%s') is not the sum of the advances" % text)
		# linear in the height
		_check(absf(StrokeFont.measure(text, 2.5) - 2.5 * ems) < EPS * 10.0, "measure('%s') is not linear in the height" % text)
		_check(absf(StrokeFont.measure(text, 0.2) - 0.2 * ems) < EPS, "measure('%s') at a small height" % text)
		# tracking: extra air between neighbours, in em
		var gaps := text.length() - 1
		_check(absf(StrokeFont.measure(text, 2.0, 0.1) - 2.0 * (ems + 0.1 * gaps)) < EPS * 10.0, "measure('%s') with tracking" % text)
		_check(absf(StrokeFont.measure(text, 2.0, -0.05) - 2.0 * (ems - 0.05 * gaps)) < EPS * 10.0, "measure('%s') with negative tracking" % text)
	_check(is_equal_approx(StrokeFont.measure("台北夜市", 3.0), 12.0), "four hanzi 3 m tall are not 12 m wide")
	_check(StrokeFont.measure("WIDE", 1.0) > StrokeFont.measure("ILL1", 1.0), "widths do not follow the glyphs")
	# tracking moves the glyphs apart, not the first one
	var tight := _bounds(StrokeFont.polylines("HH", 1.0, StrokeFont.ALIGN_LEFT))
	var loose := _bounds(StrokeFont.polylines("HH", 1.0, StrokeFont.ALIGN_LEFT, 0.25))
	_check(absf(loose.position.x - tight.position.x) < EPS and absf(loose.end.x - tight.end.x - 0.25) < EPS, "tracking does not move the second glyph by its amount")


func _test_alignment() -> void:
	# H: stems at the two ends of the glyph, so the ink of "HOTH" ends a bearing inside its width
	var bearing := StrokeFont.BEARING / StrokeFont.LATIN_GRID
	for height: float in [1.0, 2.5]:
		for tracking: float in [0.0, 0.1]:
			var width := StrokeFont.measure("HOTH", height, tracking)
			var left := _bounds(StrokeFont.polylines("HOTH", height, StrokeFont.ALIGN_LEFT, tracking))
			var centre := _bounds(StrokeFont.polylines("HOTH", height, StrokeFont.ALIGN_CENTER, tracking))
			var right := _bounds(StrokeFont.polylines("HOTH", height, StrokeFont.ALIGN_RIGHT, tracking))
			var tol := EPS * 10.0
			_check(absf(left.position.x - bearing * height) < tol and absf(left.end.x - (width - bearing * height)) < tol,
					"left-aligned text does not start at the origin: x %.3f .. %.3f of %.3f" % [left.position.x, left.end.x, width])
			_check(absf(centre.position.x + centre.end.x) < tol and absf(centre.size.x - left.size.x) < tol,
					"centred text is not centred: x %.3f .. %.3f" % [centre.position.x, centre.end.x])
			_check(absf(right.end.x + bearing * height) < tol and absf(right.position.x + width - bearing * height) < tol,
					"right-aligned text does not end at the origin: x %.3f .. %.3f" % [right.position.x, right.end.x])
			# the baseline is y = 0 and the text is `height` tall, whatever the alignment
			for b: Rect2 in [left, centre, right]:
				_check(absf(b.position.y) < tol and absf(b.end.y - height) < tol, "text is not `height` tall on the baseline: y %.3f .. %.3f" % [b.position.y, b.end.y])
	# the default is centred
	_check(_same_lines(StrokeFont.polylines("TAIPEI", 1.0), StrokeFont.polylines("TAIPEI", 1.0, StrokeFont.ALIGN_CENTER)), "the default alignment is not the centre")
	# a hanzi fills its em: left-aligned it sits in 0 .. height
	var hanzi := _bounds(StrokeFont.polylines("門", 4.0, StrokeFont.ALIGN_LEFT))
	_check(hanzi.position.x > 0.0 and hanzi.end.x < 4.0 and hanzi.position.y > 0.0 and hanzi.end.y < 4.0, "a hanzi is not inside its em square")
	# glyph by glyph: the pen moves by the advance
	var both := StrokeFont.polylines("LT", 1.0, StrokeFont.ALIGN_LEFT)
	var second := StrokeFont.polylines("T", 1.0, StrokeFont.ALIGN_LEFT)
	var shifted: Array = []
	for line: PackedVector2Array in second:
		var moved := PackedVector2Array()
		for p in line:
			moved.append(p + Vector2(StrokeFont.advance("L"), 0.0))
		shifted.append(moved)
	_check(_same_lines(both.slice(StrokeFont.strokes("L").size()), shifted), "the second glyph is not one advance after the first")


# --- strokes to quads --------------------------------------------------------------

# 4 points, convex, the two long sides parallel and `thickness` apart
func _check_quad(q: PackedVector2Array, thickness: float, label: String) -> void:
	_check(q.size() == 4, label + ": a quad of %d points" % q.size())
	if q.size() != 4:
		return
	var turn := 0.0
	for i in 4:
		var a := q[i]
		var b := q[(i + 1) % 4]
		var c := q[(i + 2) % 4]
		var z := (b - a).cross(c - b)
		_check(absf(z) > 1.0e-9, label + ": degenerate corner")
		if turn == 0.0:
			turn = signf(z)
		_check(signf(z) == turn, label + ": not convex")
	var along := (q[1] - q[0]).normalized()
	_check(absf(along.cross((q[2] - q[3]).normalized())) < 1.0e-4, label + ": long sides not parallel")
	_check(absf(absf(along.cross(q[3] - q[0])) - thickness) < thickness * 1.0e-3, label + ": not %.3f thick" % thickness)
	_check(absf(absf(along.cross(q[2] - q[0])) - thickness) < thickness * 1.0e-3, label + ": not %.3f thick at its end" % thickness)


func _test_quads() -> void:
	var total := 0
	for text: String in ["ABCDEFGHIJKLM", "NOPQRSTUVWXYZ", DIGITS, PUNCTUATION, ARROWS, HANZI, "NEO TAIPEI 250 M"]:
		for height: float in [1.0, 3.0]:
			for weight: float in [0.05, StrokeFont.WEIGHT_HANZI, StrokeFont.WEIGHT, 0.2]:
				var thickness := height * weight
				var quads := StrokeFont.quads(text, height, thickness, StrokeFont.ALIGN_LEFT)
				var lines := StrokeFont.polylines(text, height, StrokeFont.ALIGN_LEFT)
				_check(quads.size() >= _segments(lines), "'%s': %d quads for %d segments" % [text, quads.size(), _segments(lines)])
				for i in quads.size():
					_check_quad(quads[i], thickness, "'%s' at %.2f, quad %d" % [text, weight, i])
				total += quads.size()
				# the ink stays within half a thickness (a mitre: a little more) of the strokes
				var ink := _bounds(quads)
				var bones := _bounds(lines)
				_check(ink.position.x >= bones.position.x - thickness and ink.end.x <= bones.end.x + thickness
						and ink.position.y >= bones.position.y - thickness and ink.end.y <= bones.end.y + thickness,
						"'%s' at %.2f: ink far outside the strokes" % [text, weight])
				_check(ink.position.x <= bones.position.x - thickness * 0.49 and ink.end.y >= bones.end.y + thickness * 0.49,
						"'%s' at %.2f: ink thinner than the strokes" % [text, weight])
	_check(total > 5000, "only %d quads checked" % total)
	# alignment and tracking move quads like polylines
	var a := _bounds(StrokeFont.quads("HOTH", 2.0, 0.2, StrokeFont.ALIGN_LEFT, 0.1))
	var b := _bounds(StrokeFont.quads("HOTH", 2.0, 0.2, StrokeFont.ALIGN_RIGHT, 0.1))
	_check(absf(a.position.x - b.position.x - StrokeFont.measure("HOTH", 2.0, 0.1)) < EPS * 10.0, "quads() does not follow the alignment")
	_check(_bounds(StrokeFont.quads("HOTH", 2.0, 0.2)).get_center().x < EPS * 10.0, "quads() is not centred by default")


func _test_joints() -> void:
	var t := 0.12
	# one segment: a rectangle, cut square half a thickness beyond its ends
	var bar := _bounds(StrokeFont.quads("-", 1.0, t, StrokeFont.ALIGN_LEFT))
	var bone := _bounds(StrokeFont.polylines("-", 1.0, StrokeFont.ALIGN_LEFT))
	_check(StrokeFont.quads("-", 1.0, t).size() == 1, "a hyphen is not one quad")
	_check(bar.is_equal_approx(bone.grow(t * 0.5)), "a single segment is not a rectangle with square ends half a thickness out")
	# L: two segments that share their corner (a mitre): the ink is exactly the box of
	# the strokes grown by half a thickness, the two quads share two points
	var ell := StrokeFont.quads("L", 1.0, t, StrokeFont.ALIGN_LEFT)
	_check(ell.size() == 2, "L is not two quads")
	_check(_bounds(ell).is_equal_approx(_bounds(StrokeFont.polylines("L", 1.0, StrokeFont.ALIGN_LEFT)).grow(t * 0.5)), "the corner of L is not square")
	if ell.size() == 2:
		var q0: PackedVector2Array = ell[0]
		var q1: PackedVector2Array = ell[1]
		_check(q0[1].is_equal_approx(q1[0]) and q0[2].is_equal_approx(q1[3]), "the two quads of L do not share their mitre")
	# O: a closed loop, every joint a shared mitre, nothing sticks out of the octagon
	var ring := StrokeFont.quads("O", 1.0, t, StrokeFont.ALIGN_LEFT)
	_check(ring.size() == 8, "O is %d quads" % ring.size())
	for i in ring.size():
		var q: PackedVector2Array = ring[i]
		var next: PackedVector2Array = ring[(i + 1) % ring.size()]
		_check(q[1].is_equal_approx(next[0]) and q[2].is_equal_approx(next[3]), "the ring of O is open at joint %d" % i)
	_check(_bounds(ring).is_equal_approx(_bounds(StrokeFont.polylines("O", 1.0, StrokeFont.ALIGN_LEFT)).grow(t * 0.5)), "O does not fit its box")
	# V and A: the point is cut flat, level with square ends (half a thickness out)
	var vee := _bounds(StrokeFont.quads("V", 1.0, t, StrokeFont.ALIGN_LEFT))
	_check(absf(vee.position.y + t * 0.5) < EPS, "the point of V ends at %.3f" % vee.position.y)
	var ay := _bounds(StrokeFont.quads("A", 1.0, t, StrokeFont.ALIGN_LEFT))
	_check(absf(ay.end.y - 1.0 - t * 0.5) < EPS, "the point of A ends at %.3f" % ay.end.y)
	# N, Z: the stem and the bar keep their square corner, the diagonal ends inside it
	for ch: String in ["N", "Z", "M", "4"]:
		var ink := _bounds(StrokeFont.quads(ch, 1.0, t, StrokeFont.ALIGN_LEFT))
		var bones := _bounds(StrokeFont.polylines(ch, 1.0, StrokeFont.ALIGN_LEFT))
		_check(ink.is_equal_approx(bones.grow(t * 0.5)), "the corners of %s stick out: %s" % [ch, str(ink)])
	# a stroke far too fat for its short segments still gives sound quads
	for q: PackedVector2Array in StrokeFont.quads("S%&龍", 1.0, 0.6):
		_check_quad(q, 0.6, "fat stroke")
	# text of no height has no strokes to make quads of (and divides by nothing)
	_check(StrokeFont.quads("NEO 台北", 0.0, 0.1).is_empty(), "text of height 0 gave quads")
	_check(StrokeFont.measure("NEO 台北", 0.0) == 0.0, "text of height 0 has a width")


# --- write() -----------------------------------------------------------------------

func _test_write() -> void:
	var xf := Transform3D(Basis(Vector3(0.3, 1.0, -0.2).normalized(), 0.8), Vector3(12.0, 30.0, -7.0))
	var inv := xf.affine_inverse()
	for text: String in ["NEO TAIPEI", "← 夜市 NIGHT MARKET 250 M", "牛肉 & 豆花"]:
		for align: int in [StrokeFont.ALIGN_LEFT, StrokeFont.ALIGN_CENTER, StrokeFont.ALIGN_RIGHT]:
			var buf := WireBuf.new()
			var height := 1.4
			var thickness := 0.12
			var width := StrokeFont.write(buf, text, xf, height, thickness, WireBuf.EDGE, align, 0.05)
			var quads := StrokeFont.quads(text, height, thickness, align, 0.05)
			_check(absf(width - StrokeFont.measure(text, height, 0.05)) < EPS, "write('%s') returns %.3f" % [text, width])
			_check(buf.tri_count() == 2 * quads.size(), "write('%s'): %d triangles for %d quads" % [text, buf.tri_count(), quads.size()])
			_check(buf.colors.size() == buf.verts.size() and buf.uvs.size() == buf.verts.size() and buf.uv2s.size() == buf.verts.size(), "write() leaves the buffer uneven")
			# everything in the XY plane of xf, covering the same ground as quads()
			var flat := Rect2()
			var first := true
			var off_plane := 0.0
			for v in buf.verts:
				var local := inv * v
				off_plane = maxf(off_plane, absf(local.z))
				var p := Vector2(local.x, local.y)
				if first:
					flat = Rect2(p, Vector2.ZERO)
					first = false
				else:
					flat = flat.expand(p)
			_check(off_plane < 1.0e-3, "write('%s') leaves the plane by %.4f" % [text, off_plane])
			var want := _bounds(quads)
			_check(flat.position.distance_to(want.position) < 2.0e-3 and flat.end.distance_to(want.end) < 2.0e-3, "write('%s') covers %s, quads() %s" % [text, str(flat), str(want)])
	# the outline: the given code on the long sides, nothing on a mitre cut
	var o := WireBuf.new()
	StrokeFont.write(o, "O", Transform3D.IDENTITY, 1.0, 0.12, WireBuf.BOLD)
	_check(o.tri_count() == 16, "O is %d triangles" % o.tri_count())
	var lines := 0
	var bare := 0
	for i in o.tri_count():
		for code: float in [o.uv2s[i * 3].x, o.uvs[i * 3].x, o.uvs[i * 3].y]:
			_check(code == WireBuf.BOLD or code == WireBuf.NONE, "edge code %.1f in O" % code)
			if code == WireBuf.BOLD:
				lines += 1
			else:
				bare += 1
	# per quad: two long sides drawn; two mitre cuts and the diagonal (twice) bare
	_check(lines == 16 and bare == 32, "O draws %d edges and leaves %d bare" % [lines, bare])
	var dash := WireBuf.new()
	StrokeFont.write(dash, "-", Transform3D.IDENTITY, 1.0, 0.12)
	lines = 0
	for i in dash.tri_count():
		for code: float in [dash.uv2s[i * 3].x, dash.uvs[i * 3].x, dash.uvs[i * 3].y]:
			if code == WireBuf.LINE:
				lines += 1
	_check(dash.tri_count() == 2 and lines == 4, "a hyphen is outlined with %d edges (default code LINE)" % lines)
	# lift: by default every quad at z = 0 exactly; with it each quad a step above the
	# one before, never more than 31 steps up, the footprint unchanged
	var level_buf := WireBuf.new()
	var lifted := WireBuf.new()
	StrokeFont.write(level_buf, "龍 NIGHT", Transform3D.IDENTITY, 1.0, 0.08, WireBuf.LINE, StrokeFont.ALIGN_LEFT)
	StrokeFont.write(lifted, "龍 NIGHT", Transform3D.IDENTITY, 1.0, 0.08, WireBuf.LINE, StrokeFont.ALIGN_LEFT, 0.0, 0.002)
	_check(lifted.verts.size() == level_buf.verts.size() and lifted.tri_count() > 60, "lift changes the number of triangles")
	var highest := 0.0
	for i in mini(level_buf.verts.size(), lifted.verts.size()):
		_check(level_buf.verts[i].z == 0.0, "write() without lift leaves z = 0")
		var up := lifted.verts[i]
		highest = maxf(highest, up.z)
		@warning_ignore("integer_division")
		var quad_index := i / 6
		_check(absf(up.z - 0.002 * (quad_index % 32)) < 1.0e-6, "quad %d is lifted to %.4f" % [quad_index, up.z])
		_check(absf(up.x - level_buf.verts[i].x) < 1.0e-6 and absf(up.y - level_buf.verts[i].y) < 1.0e-6, "lift moves a quad sideways")
	_check(absf(highest - 0.002 * 31.0) < 1.0e-6, "the highest quad is at %.4f" % highest)
	# nothing to write: nothing written, no width
	var empty := WireBuf.new()
	_check(StrokeFont.write(empty, "", xf, 1.0, 0.1) == 0.0 and empty.is_empty(), "write('') wrote something")
	_check(absf(StrokeFont.write(empty, "  ", xf, 2.0, 0.1) - 2.0 * 2.0 * StrokeFont.advance(" ")) < EPS and empty.is_empty(), "write() of spaces")
	_check(absf(StrokeFont.write(empty, "@_", xf, 1.0, 0.1) - StrokeFont.measure("  ", 1.0)) < EPS and empty.is_empty(), "write() of unknown characters")
	# the buffer makes a mesh the wire materials can draw
	var sign_buf := WireBuf.new()
	StrokeFont.write(sign_buf, "夜市", Transform3D.IDENTITY, 2.0, 0.14)
	var mesh := sign_buf.to_mesh(LevelMat.paint(LevelMat.RAIL))
	_check(mesh.get_surface_count() == 1 and mesh.get_aabb().size.x > 3.0 and mesh.get_aabb().size.z < 1.0e-3, "the written text does not make a flat mesh")
