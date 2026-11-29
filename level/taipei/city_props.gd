class_name CityProps
extends RefCounted
## The things of Neo Taipei's city piece (TaipeiCity) that are drawn many times from one
## mesh (scooters, street lamps, potted trees, bollards, air conditioners, balcony
## plants, roof tanks), the train of the elevated railway, and the sign boards.
##
## Every mesh here is a ToonBuf mesh for LevelMat.toon(). Faces left pure white take the
## tint of their MultiMesh instance (LevelMat.toon_multimesh): a scooter's body, a
## lamp's banner, a tree's crown.
##
## A sign is written through write() / write_column(), which also note the text in the
## list they are given: TaipeiCity keeps that list so a test can check every character
## against StrokeFont.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## Board of a neon sign, and glass with no light behind it.
const SIGN_DARK := Color("#11152a")
const DARK_GLASS := Color("#0d1424")
const STAINLESS := Color("#8d99ad")

## Stroke width of sign lettering as a share of its height: a little heavier than the
## font's own weights, so strokes hold at the far end of the street.
const WEIGHT_HANZI := 0.09
const WEIGHT_LATIN := 0.135

## Height a line of a sign takes, as a multiple of its letter height.
const LINE_PITCH := 1.16

## How a sign board is made.
const NEON := 0        ## dark board, a frame of neon tube, neon strokes
const LIGHTBOX := 1    ## a lit panel with lettering on it


static func at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


# ---------------------------------------------------------------------------
# boxes and rectangles
# ---------------------------------------------------------------------------

## Which faces of a cuboid() are drawn.
const FRONT := 1       ## the face across +z
const BACK := 2        ## across -z
const LEFT := 4        ## across -x
const RIGHT := 8       ## across +x
const TOP := 16
const BOTTOM := 32
const SIDES := 15
const ALL := 63


## The box from corner `lo` to corner `hi` in the frame `xf`, only the faces named in
## `faces` (a house standing in a row shows its neighbours nothing; a wall with windows
## is drawn by storey()).
static func cuboid(buf: ToonBuf, xf: Transform3D, lo: Vector3, hi: Vector3, faces: int = ALL, edge: float = _L) -> void:
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * Vector3(hi.x if i & 1 else lo.x, hi.y if i & 2 else lo.y, hi.z if i & 4 else lo.z))
	if faces & BACK:
		buf.quad(c[0], c[1], c[3], c[2], edge, edge, edge, edge)
	if faces & FRONT:
		buf.quad(c[4], c[6], c[7], c[5], edge, edge, edge, edge)
	if faces & BOTTOM:
		buf.quad(c[0], c[4], c[5], c[1], edge, edge, edge, edge)
	if faces & TOP:
		buf.quad(c[2], c[3], c[7], c[6], edge, edge, edge, edge)
	if faces & LEFT:
		buf.quad(c[0], c[2], c[6], c[4], edge, edge, edge, edge)
	if faces & RIGHT:
		buf.quad(c[1], c[5], c[7], c[3], edge, edge, edge, edge)


## The rectangle x0..x1, y0..y1 in the plane z of the frame `xf`, with the edge codes of
## its bottom, right, top and left side.
static func rect(buf: ToonBuf, xf: Transform3D, x0: float, x1: float, y0: float, y1: float, z: float = 0.0,
		e_bottom: float = 0.0, e_right: float = 0.0, e_top: float = 0.0, e_left: float = 0.0) -> void:
	buf.quad(xf * Vector3(x0, y0, z), xf * Vector3(x1, y0, z), xf * Vector3(x1, y1, z), xf * Vector3(x0, y1, z),
			e_bottom, e_right, e_top, e_left)


# ---------------------------------------------------------------------------
# lettering and sign boards
# ---------------------------------------------------------------------------

## True if the text has a signage character (those are set taller and lighter than Latin).
static func is_hanzi(text: String) -> bool:
	for ch in text:
		if ch.unicode_at(0) >= 0x2E80:
			return true
	return false


## Writes `text` on one line in the XY plane of `xf` (centred on its origin, the baseline
## at y = 0) in the buffer's current colour, and notes it in `words`. Returns its width.
static func write(buf: ToonBuf, words: Array[String], text: String, xf: Transform3D, height: float) -> float:
	words.append(text)
	return buf.text(text, xf, height, height * (WEIGHT_HANZI if is_hanzi(text) else WEIGHT_LATIN))


## Writes `text` downwards, one character to a line, as on a vertical sign board: the
## first character's top is at the origin of `xf`, every character is centred on x = 0
## and takes `pitch` metres of height.
static func write_column(buf: ToonBuf, words: Array[String], text: String, xf: Transform3D, height: float, pitch: float) -> void:
	words.append(text)
	var weight := height * (WEIGHT_HANZI if is_hanzi(text) else WEIGHT_LATIN)
	var row := 0
	for ch in text:
		if ch != " ":
			buf.text(ch, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -pitch * row - 0.5 * (pitch + height), 0.0)), height, weight)
		row += 1


## Width of the widest character of `text` set `height` tall (a hanzi takes a whole em,
## a Latin capital less).
static func column_width(text: String, height: float) -> float:
	var widest := 0.0
	for ch in text:
		widest = maxf(widest, StrokeFont.advance(ch))
	return widest * height


## A box `size` in the frame `xf` whose two big faces (the ones across z) are `face`
## (emissive at `face_level` if that is above 0) and whose rim is `rim`.
static func slab(buf: ToonBuf, xf: Transform3D, size: Vector3, face: Color, face_level: int, rim: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z))
	if face_level > 0:
		buf.set_glow(face, face_level)
	else:
		buf.set_color(face)
	buf.quad(c[0], c[1], c[3], c[2], _L, _L, _L, _L)
	buf.quad(c[4], c[6], c[7], c[5], _L, _L, _L, _L)
	buf.set_color(rim)
	buf.quad(c[0], c[4], c[5], c[1], _L, _L, _L, _L)
	buf.quad(c[2], c[3], c[7], c[6], _L, _L, _L, _L)
	buf.quad(c[0], c[2], c[6], c[4], _L, _L, _L, _L)
	buf.quad(c[1], c[5], c[7], c[3], _L, _L, _L, _L)


## A rectangle of neon tube (four thin glowing strips) in the XY plane of `xf`, centred
## on its origin.
static func tube_frame(buf: ToonBuf, xf: Transform3D, w: float, h: float, color: Color, thick: float = 0.07, level: int = 6) -> void:
	var x := w * 0.5
	var y := h * 0.5
	buf.set_glow(color, level)
	buf.quad(xf * Vector3(-x, -y, 0), xf * Vector3(x, -y, 0), xf * Vector3(x, -y + thick, 0), xf * Vector3(-x, -y + thick, 0))
	buf.quad(xf * Vector3(-x, y - thick, 0), xf * Vector3(x, y - thick, 0), xf * Vector3(x, y, 0), xf * Vector3(-x, y, 0))
	buf.quad(xf * Vector3(-x, -y + thick, 0), xf * Vector3(-x + thick, -y + thick, 0), xf * Vector3(-x + thick, y - thick, 0), xf * Vector3(-x, y - thick, 0))
	buf.quad(xf * Vector3(x - thick, -y + thick, 0), xf * Vector3(x, -y + thick, 0), xf * Vector3(x, y - thick, 0), xf * Vector3(x - thick, y - thick, 0))


## A sign board with lettering on its faces. `xf`: origin at the middle of the board, x
## across it, y up, z through it (its faces look along +z and -z; `faces` 1 writes the +z
## face only, for a board that hangs on a wall). `lines` are set one under the other
## when `upright` is false; when it is true there is one line and its characters are
## stacked. `style` is NEON (board SIGN_DARK, a tube frame in `second`, strokes in
## `first`) or LIGHTBOX (a panel glowing in `first`, lettering in `second`: emissive
## when `second_level` is above 0, paint otherwise). `height` is the letter height.
## Returns the size of the board (x, y).
static func board(buf: ToonBuf, words: Array[String], xf: Transform3D, lines: PackedStringArray, upright: bool,
		height: float, style: int, first: Color, second: Color, second_level: int = 0, faces: int = 2, thick: float = 0.22) -> Vector2:
	var size := board_size(lines, upright, height)
	var pitch := height * LINE_PITCH
	if style == NEON:
		slab(buf, xf, Vector3(size.x, size.y, thick), SIGN_DARK, 0, SIGN_DARK)
	else:
		slab(buf, xf, Vector3(size.x, size.y, thick), first, 3, SIGN_DARK)
	for face in faces:
		var f := xf * Transform3D(Basis(Vector3.UP, PI * face), Vector3(0.0, 0.0, (thick * 0.5 + 0.05) * (1.0 - 2.0 * face)))
		if style == NEON:
			tube_frame(buf, f, size.x - 0.2, size.y - 0.2, second, clampf(height * 0.06, 0.05, 0.16))
			buf.set_glow(first, 6)
		elif second_level > 0:
			buf.set_glow(second, second_level)
		else:
			buf.set_color(second)
		if upright:
			write_column(buf, words, lines[0], f * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5 * lines[0].length() * pitch, 0.0)), height, pitch)
		else:
			for i in lines.size():
				var y := 0.5 * lines.size() * pitch - (i + 1) * pitch + 0.5 * (pitch - height)
				write(buf, words, lines[i], f * Transform3D(Basis.IDENTITY, Vector3(0.0, y, 0.0)), height)
	return size


## Size (x, y) of the board that board() makes for this lettering.
static func board_size(lines: PackedStringArray, upright: bool, height: float) -> Vector2:
	var pitch := height * LINE_PITCH
	if upright:
		return Vector2(column_width(lines[0], height) + height * 0.42, lines[0].length() * pitch + height * 0.3)
	var widest := 0.0
	for line in lines:
		widest = maxf(widest, StrokeFont.measure(line, height))
	return Vector2(widest + height * 0.5, lines.size() * pitch + height * 0.3)


# ---------------------------------------------------------------------------
# the meshes that repeat
# ---------------------------------------------------------------------------

## A parked scooter: nose towards -z, 1.9 m long, standing upright on y = 0 (the
## instance leans it on its stand). Body, leg shield and mudguard are white for the
## instance's tint; the tail lamp glows.
static func scooter() -> ArrayMesh:
	var b := ToonBuf.new()
	# the side view is an outline pushed across the scooter: its x runs back along it, y up
	var side := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)
	var axle := Basis(Vector3(0, 0, 1), PI * 0.5)
	b.set_color(Pal.RUBBER)
	b.cylinder(Transform3D(axle, Vector3(0, 0.25, -0.66)), 0.25, 0.11, 6)
	b.cylinder(Transform3D(axle, Vector3(0, 0.25, 0.62)), 0.25, 0.14, 6)
	b.set_color(Color.WHITE)
	# the step-through body: leg shield, footboard, the hump under the seat, the tail
	b.prism(side, PackedVector2Array([Vector2(-0.6, 0.46), Vector2(-0.5, 0.26), Vector2(0.14, 0.28), Vector2(0.96, 0.56),
			Vector2(0.86, 0.8), Vector2(0.1, 0.76), Vector2(0.0, 0.4), Vector2(-0.32, 0.38), Vector2(-0.34, 1.0), Vector2(-0.46, 1.0)]), 0.36)
	# the leg shield is wider than the body
	b.quad(Vector3(-0.3, 0.44, -0.64), Vector3(0.3, 0.44, -0.64), Vector3(0.26, 1.02, -0.5), Vector3(-0.26, 1.02, -0.5), _E, _E, _E, _E)
	b.set_color(Pal.RUBBER)
	b.prism(side, PackedVector2Array([Vector2(0.06, 0.76), Vector2(0.88, 0.8), Vector2(0.84, 0.9), Vector2(0.12, 0.88)]), 0.3)     # seat
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.33, 1.02, -0.45), Vector3(0.33, 1.09, -0.36), FRONT | BACK | TOP | LEFT | RIGHT)   # handlebar
	b.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		# a mirror on its stalk
		b.quad(Vector3(sx * 0.3, 1.09, -0.4), Vector3(sx * 0.34, 1.09, -0.4), Vector3(sx * 0.4, 1.3, -0.4), Vector3(sx * 0.24, 1.3, -0.4), _E, _E, _E, _E)
	b.set_color(Pal.KERB_WHITE)
	b.quad(Vector3(-0.11, 0.78, -0.59), Vector3(0.11, 0.78, -0.59), Vector3(0.11, 0.94, -0.55), Vector3(-0.11, 0.94, -0.55), _E, _E, _E, _E)
	b.set_glow(Pal.LANTERN_RED, 4)
	b.quad(Vector3(-0.12, 0.6, 1.02), Vector3(0.12, 0.6, 1.02), Vector3(0.1, 0.72, 1.01), Vector3(-0.1, 0.72, 1.01))
	return b.to_mesh()


## A street lamp of the boulevard: the pole stands on y = 0 at the origin, the arm
## reaches towards +z with the lamp at its end, a banner hangs on the pole (white, for
## the instance's tint).
static func lamp() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.CONCRETE)
	b.frustum(at(0, 0.3, 0), 0.2, 0.16, 0.6, 5, _L, false)
	b.set_color(Pal.STEEL)
	b.frustum(at(0, 5.65, 0), 0.11, 0.08, 9.9, 5, _L, false)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.06, 10.54, 0.0), Vector3(0.06, 10.66, 2.1), TOP | BOTTOM | LEFT | RIGHT)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.23, 10.47, 1.5), Vector3(0.23, 10.63, 2.5), TOP | SIDES)
	b.set_glow(Pal.PAPER_GLOW, 5)
	b.quad(Vector3(-0.23, 10.47, 1.5), Vector3(0.23, 10.47, 1.5), Vector3(0.23, 10.47, 2.5), Vector3(-0.23, 10.47, 2.5), _L, _L, _L, _L)
	# the banner, across the street's direction so it is seen face on from the road
	b.set_color(Pal.STEEL)
	b.quad(Vector3(0, 6.97, 0.0), Vector3(0, 6.97, -0.86), Vector3(0, 7.03, -0.86), Vector3(0, 7.03, 0.0))
	b.set_color(Color.WHITE)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.03, 5.05, -0.82), Vector3(0.03, 6.95, -0.12), LEFT | RIGHT)
	return b.to_mesh()


## A tree in a planter on the pavement. The crown is white for the instance's tint.
static func tree() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.CONCRETE)
	b.box(at(0, 0.3, 0), Vector3(1.2, 0.6, 1.2), _L)
	b.set_color(Pal.WOOD)
	b.frustum(at(0, 1.8, 0), 0.15, 0.1, 2.4, 6, _L, false)
	b.set_color(Color.WHITE)
	b.sphere(Transform3D(Basis.from_scale(Vector3(1.0, 0.85, 1.0)), Vector3(0, 3.7, 0)), 1.25, 4, 7)
	b.set_color(Pal.FOLIAGE_DARK)
	b.sphere(at(0.55, 3.05, 0.4), 0.72, 3, 6)
	return b.to_mesh()


## A bollard at the kerb: a steel post with a white cap (tinted by the instance).
static func bollard() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.STEEL)
	b.cylinder(at(0, 0.36, 0), 0.11, 0.72, 6, _L, false)
	b.set_color(Color.WHITE)
	b.frustum(at(0, 0.81, 0), 0.13, 0.09, 0.18, 6)
	return b.to_mesh()


## The outdoor unit of an air conditioner: hangs on a wall whose face is the plane
## z = 0, the fan towards +z.
static func aircon() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.KERB_WHITE)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.43, -0.29, 0.0), Vector3(0.43, 0.29, 0.34), ALL - BACK)
	b.set_color(Pal.CONCRETE)
	var fan := PackedVector3Array()
	for i in 6:
		var a := TAU * i / 6.0
		fan.append(Vector3(-0.14 + cos(a) * 0.21, sin(a) * 0.21, 0.36))
	b.poly(fan, _E)
	return b.to_mesh()


## A plant in a pot (a balcony, a doorstep): stands on y = 0. The leaves are white for
## the instance's tint.
static func plant() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD)
	b.frustum(at(0, 0.16, 0), 0.15, 0.2, 0.32, 5, _L, false)
	b.set_color(Color.WHITE)
	b.lathe(at(0, 0.28, 0), PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.34, 0.2), Vector2(0.26, 0.56), Vector2(0.0, 0.8)]), 5, _L, true)
	return b.to_mesh()


## A stainless water tank on its stand, as on every roof in Taipei: stands on y = 0.
static func tank() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.RUBBER)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.65, 0.0, -0.65), Vector3(0.65, 0.6, 0.65), SIDES)
	b.set_color(STAINLESS)
	b.lathe(at(0, 0.6, 0), PackedVector2Array([Vector2(0.78, 0.0), Vector2(0.78, 1.55), Vector2(0.0, 1.84)]), 6, _L, false, 20.0, false)
	return b.to_mesh()


## A paper lantern under the beam of an arcade: hangs from its origin. The skin is a
## glowing white for the instance's tint.
static func lantern() -> ArrayMesh:
	var b := ToonBuf.new()
	b.set_color(Pal.WOOD_DARK)
	cuboid(b, Transform3D.IDENTITY, Vector3(-0.1, -0.2, -0.1), Vector3(0.1, -0.12, 0.1), SIDES)
	b.set_glow(Color.WHITE, 4)
	b.lathe(at(0, -0.5, 0), PackedVector2Array([Vector2(0.13, -0.32), Vector2(0.34, -0.1), Vector2(0.34, 0.1), Vector2(0.13, 0.32)]), 5, _L, false, 15.0)
	return b.to_mesh()


# ---------------------------------------------------------------------------
# the train
# ---------------------------------------------------------------------------

const CAR_LENGTH := 11.2
const CAR_GAP := 0.6
const CAR_WIDTH := 2.9
const CAR_HEIGHT := 3.5


## Length of a train of `cars` cars.
static func train_length(cars: int) -> float:
	return cars * CAR_LENGTH + (cars - 1) * CAR_GAP


## The train of the elevated railway: `cars` cars along x, centred on the origin, the
## floors of the cars at y = 0 (the bogies hang below, behind the viaduct's parapet).
## Pale body, a blue stripe with a line of light, a row of lit windows on either side,
## lamps at both ends.
static func train(cars: int) -> ArrayMesh:
	var b := ToonBuf.new()
	var w := CAR_WIDTH * 0.5
	# the car's cross-section, pushed along x
	var across := Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), Vector3.ZERO)
	var section := PackedVector2Array([Vector2(-w + 0.1, 0.0), Vector2(w - 0.1, 0.0), Vector2(w, 0.5), Vector2(w, 2.7),
			Vector2(w - 0.3, 3.3), Vector2(w - 0.8, CAR_HEIGHT), Vector2(-w + 0.8, CAR_HEIGHT), Vector2(-w + 0.3, 3.3), Vector2(-w, 2.7), Vector2(-w, 0.5)])
	var total := train_length(cars)
	for k in cars:
		var x := -total * 0.5 + CAR_LENGTH * 0.5 + k * (CAR_LENGTH + CAR_GAP)
		var half := CAR_LENGTH * 0.5
		b.set_color(Pal.KERB_WHITE)
		b.prism(Transform3D(across.basis, Vector3(x, 0.0, 0.0)), section, CAR_LENGTH, _L)
		b.set_color(Pal.RUBBER)
		b.box(at(x, -0.3, 0), Vector3(CAR_LENGTH - 1.6, 0.6, CAR_WIDTH - 0.7), _L)
		b.set_color(Pal.STEEL)
		for dx: float in [-2.6, 2.6]:
			b.box(at(x + dx, CAR_HEIGHT + 0.14, 0), Vector3(2.8, 0.28, 1.5), _L)
		for sz: float in [-1.0, 1.0]:
			var z := sz * (w + 0.03)
			# the stripe and the line of light under the windows
			b.set_color(Pal.AWNING_BLUE)
			b.quad(Vector3(x - half, 0.62, z), Vector3(x + half, 0.62, z), Vector3(x + half, 1.12, z), Vector3(x - half, 1.12, z))
			b.set_glow(Pal.NEON_CYAN, 5)
			b.quad(Vector3(x - half, 1.12, z), Vector3(x + half, 1.12, z), Vector3(x + half, 1.2, z), Vector3(x - half, 1.2, z))
			# windows between the three doors
			for i in 7:
				var x0 := x - half + 0.5 + i * (CAR_LENGTH - 1.0) / 7.0
				var x1 := x0 + (CAR_LENGTH - 1.0) / 7.0 - 0.22
				if i % 2 == 1:
					b.set_color(Pal.STEEL)
					b.quad(Vector3(x0 + 0.1, 0.2, z), Vector3(x1 - 0.1, 0.2, z), Vector3(x1 - 0.1, 2.5, z), Vector3(x0 + 0.1, 2.5, z), _E, _E, _E, _E)
					b.set_glow(Pal.WINDOW_COOL, 2)
					b.quad(Vector3(x0 + 0.28, 1.4, z + sz * 0.02), Vector3(x1 - 0.28, 1.4, z + sz * 0.02),
							Vector3(x1 - 0.28, 2.3, z + sz * 0.02), Vector3(x0 + 0.28, 2.3, z + sz * 0.02), _E, _E, _E, _E)
				else:
					b.set_glow(Pal.WINDOW_WARM, 3)
					b.quad(Vector3(x0, 1.4, z), Vector3(x1, 1.4, z), Vector3(x1, 2.45, z), Vector3(x0, 2.45, z), _E, _E, _E, _E)
	# both ends: a dark windscreen, two lamps, a red line
	for end: float in [-1.0, 1.0]:
		var x := end * (total * 0.5 + 0.03)
		b.set_color(DARK_GLASS)
		b.quad(Vector3(x, 1.5, -w + 0.3), Vector3(x, 1.5, w - 0.3), Vector3(x, 2.7, w - 0.3), Vector3(x, 2.7, -w + 0.3), _E, _E, _E, _E)
		b.set_glow(Pal.PAPER_GLOW, 5)
		for sz: float in [-1.0, 1.0]:
			b.quad(Vector3(x, 0.7, sz * 0.75 - 0.2), Vector3(x, 0.7, sz * 0.75 + 0.2), Vector3(x, 0.95, sz * 0.75 + 0.2), Vector3(x, 0.95, sz * 0.75 - 0.2))
		b.set_glow(Pal.LANTERN_RED, 4)
		b.quad(Vector3(x, 2.85, -0.8), Vector3(x, 2.85, 0.8), Vector3(x, 2.98, 0.8), Vector3(x, 2.98, -0.8))
	return b.to_mesh()
