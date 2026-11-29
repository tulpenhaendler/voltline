class_name MarketProps
extends RefCounted
## Meshes of the things that repeat in the night market of Neo Taipei (TaipeiMarket):
## food carts, food trucks, stalls, scooters, stools, crates, lanterns, bulbs, roof
## units. One ToonBuf mesh each, drawn many times through LevelMat.toon_multimesh().
##
## Every mesh stands on its origin (y = 0 is the ground it stands on; a lantern and a
## bulb hang from theirs). Its front, the side it serves from, is +Z and its length runs
## along X. Faces left pure white take the tint of the instance: awning stripes, truck
## bodies, tarpaulins, scooter bodies, stools, lantern skins.
## FRONT_* is how far the mesh reaches towards +Z (awning included): what the market
## keeps between the mesh's origin and the edge of the space a stall may use.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE

const FRONT_CART := 1.52
const FRONT_TRUCK := 1.62
const FRONT_VAN := 1.58
const FRONT_STALL := 1.36
const FRONT_SEATS := 0.9

## What the signs of the meshes say (every character must be in StrokeFont).
const WORDS: Array[String] = ["小吃", "豆花", "牛肉", "茶", "TEA", "大吉", "冰"]


static func _at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


## Upright rectangle in the XY plane of `xf`, centred on its origin, `w` by `h`.
static func panel(buf: ToonBuf, xf: Transform3D, w: float, h: float, edge: float = _E) -> void:
	var x := w * 0.5
	var y := h * 0.5
	buf.quad(xf * Vector3(-x, -y, 0.0), xf * Vector3(x, -y, 0.0), xf * Vector3(x, y, 0.0), xf * Vector3(-x, y, 0.0),
			edge, edge, edge, edge)


## A striped awning: from the line z = top.x, y = top.y down to z = low.x, y = low.y,
## between x0 and x1, in `stripes` stripes that are white (the instance's tint) and
## paper in turn, each ending in a pennant `drop` long.
static func awning(buf: ToonBuf, xf: Transform3D, x0: float, x1: float, top: Vector2, low: Vector2, stripes: int, drop: float) -> void:
	var step := (x1 - x0) / stripes
	for k in stripes:
		var a := x0 + k * step
		var b := a + step
		buf.set_color(Color.WHITE if k % 2 == 0 else Pal.PAPER)
		buf.quad(xf * Vector3(a, top.y, top.x), xf * Vector3(b, top.y, top.x), xf * Vector3(b, low.y, low.x), xf * Vector3(a, low.y, low.x),
				_E, _E if k == stripes - 1 else _L, _L, _E if k == 0 else _L)
		buf.tri(xf * Vector3(a, low.y, low.x), xf * Vector3(b, low.y, low.x), xf * Vector3((a + b) * 0.5, low.y - drop, low.x), _L, _E, _E)


# two wheels on one axle across the vehicle (along Z): a drum whose ends show on either side
static func _axle(buf: ToonBuf, x: float, radius: float, length: float, hub: Color = Pal.STEEL) -> void:
	buf.set_color(Pal.RUBBER)
	buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, radius, 0.0)), radius, length, 8)
	buf.set_color(hub)
	for sz: float in [-1.0, 1.0]:
		var disc := PackedVector3Array()
		for k in 6:
			var ang := TAU * k / 6.0
			disc.append(Vector3(x + cos(ang) * radius * 0.45, radius + sin(ang) * radius * 0.45, sz * (length * 0.5 + 0.012)))
		buf.poly(disc, _L)


## A hand cart: two wheels, a wooden body with a coloured panel, a counter, a lit back
## wall under a roof board, a striped awning towards the street, a sign on the roof, a
## push bar and a gas bottle. glass_case: a lit display case on the counter and the
## sign for tofu pudding; otherwise a griddle and the sign for snacks.
static func cart(glass_case: bool) -> ArrayMesh:
	var buf := ToonBuf.new()
	_axle(buf, 0.0, 0.42, 1.34, Pal.WOOD)
	buf.set_color(Pal.WOOD)
	buf.box(_at(0.0, 0.92, 0.0), Vector3(2.3, 0.7, 1.1), _L)
	buf.set_color(Color.WHITE)
	panel(buf, _at(0.0, 0.94, 0.56), 2.06, 0.44, _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(_at(0.0, 1.31, 0.1), Vector3(2.44, 0.08, 1.34), _L)                  # counter
	for sx: float in [-1.0, 1.0]:
		buf.cylinder(_at(sx * 1.12, 1.93, 0.68), 0.04, 1.16, 4, _L, false)      # front posts
	buf.box(_at(0.0, 2.54, 0.06), Vector3(2.5, 0.09, 1.36), _L)                  # roof board
	# the back wall: paper outside, and inside the light the hatch is lit by
	buf.set_color(Pal.PAPER)
	panel(buf, _at(0.0, 1.93, -0.57), 2.3, 1.15)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	panel(buf, _at(0.0, 1.93, -0.53), 2.2, 1.08, 0.0)
	if glass_case:
		buf.set_glow(Pal.WINDOW_COOL, 2)
		buf.box(_at(-0.3, 1.61, 0.32), Vector3(1.5, 0.52, 0.6), _L)
		var wares: Array[Color] = [Pal.VERMILION, Pal.GOLD, Pal.FOLIAGE_LIGHT]
		for k in 3:
			buf.set_color(wares[k])
			panel(buf, _at(-0.78 + k * 0.48, 1.53, 0.63), 0.36, 0.2, _L)
	else:
		buf.set_color(Pal.STEEL)
		buf.box(_at(-0.35, 1.39, 0.2), Vector3(1.2, 0.08, 0.8), _L)                # griddle
		buf.set_color(Pal.GOLD)
		buf.box(_at(-0.5, 1.48, 0.2), Vector3(0.5, 0.1, 0.5), _L)
		buf.set_color(Pal.VERMILION)
		buf.box(_at(0.72, 1.5, 0.25), Vector3(0.4, 0.3, 0.4), _L)                  # a pot
	awning(buf, Transform3D.IDENTITY, -1.3, 1.3, Vector2(0.74, 2.57), Vector2(FRONT_CART - 0.02, 2.14), 5, 0.2)
	# sign on the roof
	buf.set_color(Pal.NAVY)
	buf.box(_at(0.0, 2.93, 0.42), Vector3(1.9, 0.68, 0.08), _L)
	buf.set_glow(Pal.NEON_CYAN if glass_case else Pal.GOLD_GLOW, 6)
	buf.text(WORDS[1] if glass_case else WORDS[0], _at(0.0, 2.7, 0.47), 0.48)
	# push bar at one end, gas bottle at the other
	buf.set_color(Pal.STEEL)
	buf.tube(PackedVector3Array([Vector3(1.15, 1.2, -0.4), Vector3(1.52, 1.2, -0.4), Vector3(1.52, 1.2, 0.4), Vector3(1.15, 1.2, 0.4)]), 0.025, 3)
	buf.set_color(Pal.AWNING_BLUE)
	buf.cylinder(_at(-1.46, 0.31, -0.1), 0.17, 0.62, 5)
	buf.set_color(Pal.STEEL)
	buf.cone(_at(-1.46, 0.7, -0.1), 0.15, 0.16, 5)
	return buf.to_mesh()


## A kei truck made into a food truck (nose towards +X): cab, a box body in the
## instance's tint with its side opened as a lit counter under a striped awning, a neon
## sign on the roof.
static func truck() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.RUBBER)
	buf.box(_at(0.0, 0.5, 0.0), Vector3(3.3, 0.2, 1.3), _L)
	_axle(buf, 1.1, 0.3, 1.52)
	_axle(buf, -1.0, 0.3, 1.52)
	# cab: its side view pushed across the truck
	buf.set_color(Color.WHITE)
	buf.prism(Transform3D.IDENTITY, PackedVector2Array([Vector2(1.75, 0.42), Vector2(1.75, 1.08), Vector2(1.5, 1.84),
			Vector2(0.62, 1.84), Vector2(0.62, 0.42)]), 1.46, _L)
	buf.set_color(Pal.TOWER_GLASS)
	var slope := Vector3(-0.25, 0.76, 0.0)
	var out := Vector3(0.95, 0.31, 0.0) * 0.015
	var foot := Vector3(1.75, 1.08, 0.0) + out
	buf.quad(foot + slope * 0.12 + Vector3(0, 0, -0.62), foot + slope * 0.12 + Vector3(0, 0, 0.62),
			foot + slope * 0.9 + Vector3(0, 0, 0.62), foot + slope * 0.9 + Vector3(0, 0, -0.62), _L, _L, _L, _L)
	for sz: float in [-1.0, 1.0]:
		panel(buf, _at(1.06, 1.45, sz * 0.74), 0.62, 0.5, _L)
	buf.set_glow(Pal.PAPER_GLOW, 4)
	for sz: float in [-1.0, 1.0]:
		panel(buf, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(1.762, 0.77, sz * 0.5)), 0.26, 0.17, _L)
	# the box and its open side
	buf.set_color(Color.WHITE)
	buf.box(_at(-0.56, 1.475, 0.0), Vector3(2.3, 1.75, 1.5), _L)
	buf.set_color(Pal.SLATE)
	panel(buf, _at(-0.56, 0.84, 0.757), 2.26, 0.4, _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	panel(buf, _at(-0.58, 1.72, 0.762), 1.86, 0.84, _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(_at(-0.58, 1.26, 0.98), Vector3(1.96, 0.06, 0.44), _L)                # counter shelf
	buf.set_color(Pal.VERMILION)
	buf.box(_at(-1.1, 1.42, 0.92), Vector3(0.34, 0.26, 0.26), _L)
	buf.set_color(Pal.STEEL)
	buf.frustum(_at(-0.3, 1.42, 0.94), 0.14, 0.18, 0.26, 5)
	awning(buf, Transform3D.IDENTITY, -1.62, 0.5, Vector2(0.76, 2.3), Vector2(FRONT_TRUCK - 0.02, 1.96), 4, 0.18)
	buf.set_color(Pal.NAVY)
	buf.box(_at(-0.56, 2.71, 0.5), Vector3(2.0, 0.7, 0.08), _L)
	buf.set_glow(Pal.LANTERN_ORANGE, 6)
	buf.text(WORDS[2], _at(-0.56, 2.47, 0.55), 0.5)
	buf.set_glow(Pal.LANTERN_RED, 3)
	for sz: float in [-1.0, 1.0]:
		panel(buf, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-1.722, 0.78, sz * 0.56)), 0.2, 0.14, _L)
	return buf.to_mesh()


## A small van as a tea bar (nose towards +X): body in the instance's tint, the side
## opened under its lifted door, a lit box sign on the roof.
static func van() -> ArrayMesh:
	var buf := ToonBuf.new()
	_axle(buf, 1.05, 0.29, 1.54)
	_axle(buf, -1.05, 0.29, 1.54)
	buf.set_color(Color.WHITE)
	buf.prism(Transform3D.IDENTITY, PackedVector2Array([Vector2(1.7, 0.36), Vector2(1.7, 0.96), Vector2(1.36, 1.16),
			Vector2(1.02, 1.92), Vector2(-1.7, 1.92), Vector2(-1.7, 0.36)]), 1.5, _L)
	buf.set_color(Pal.TOWER_GLASS)
	var slope := Vector3(-0.34, 0.76, 0.0)
	var foot := Vector3(1.36, 1.16, 0.0) + Vector3(0.91, 0.41, 0.0) * 0.015
	buf.quad(foot + slope * 0.1 + Vector3(0, 0, -0.64), foot + slope * 0.1 + Vector3(0, 0, 0.64),
			foot + slope * 0.9 + Vector3(0, 0, 0.64), foot + slope * 0.9 + Vector3(0, 0, -0.64), _L, _L, _L, _L)
	for sz: float in [-1.0, 1.0]:
		panel(buf, _at(0.62, 1.5, sz * 0.757), 0.6, 0.5, _L)
	buf.set_glow(Pal.PAPER_GLOW, 4)
	for sz: float in [-1.0, 1.0]:
		panel(buf, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(1.712, 0.72, sz * 0.5)), 0.26, 0.16, _L)
	buf.set_glow(Pal.LANTERN_RED, 3)
	for sz: float in [-1.0, 1.0]:
		panel(buf, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-1.712, 0.9, sz * 0.58)), 0.18, 0.3, _L)
	# the open side, its shelf and the door lifted over it
	buf.set_glow(Pal.WINDOW_WARM, 3)
	panel(buf, _at(-0.62, 1.38, 0.762), 1.76, 0.8, _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(_at(-0.62, 0.95, 0.94), Vector3(1.86, 0.06, 0.38), _L)
	buf.set_color(Pal.PAPER)
	buf.box(_at(-1.0, 1.1, 0.92), Vector3(0.5, 0.24, 0.22), _L)
	buf.set_color(Color.WHITE)
	buf.quad(Vector3(-1.52, 1.82, 0.76), Vector3(0.28, 1.82, 0.76), Vector3(0.28, 2.3, FRONT_VAN - 0.02), Vector3(-1.52, 2.3, FRONT_VAN - 0.02),
			_E, _E, _E, _E)
	# a lit box on the roof, dark lettering
	buf.set_glow(Pal.GOLD_GLOW, 2)
	buf.box(_at(-0.5, 2.2, 0.34), Vector3(1.7, 0.54, 0.3), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.text(WORDS[3], _at(-0.98, 2.01, 0.497), 0.4, 0.045)
	buf.text(WORDS[4], _at(-0.12, 2.05, 0.497), 0.3, 0.05)
	return buf.to_mesh()


## A market stall: a tarpaulin tent on four poles in the instance's tint, a table with
## wares and a cloth, a bare bulb, a banner across the front, a crate. ice: the banner
## says ice and a lit block of it stands on the table; otherwise great luck and baskets.
static func stall(ice: bool) -> ArrayMesh:
	var buf := ToonBuf.new()
	var a := 2.1
	var b := FRONT_STALL - 0.06
	buf.set_color(Pal.STEEL)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			buf.cylinder(_at(sx * (a - 0.12), 1.1, sz * (b - 0.12)), 0.035, 2.2, 3, _L, false)
	var eave: Array[Vector3] = [Vector3(-a, 2.2, -b), Vector3(a, 2.2, -b), Vector3(a, 2.2, b), Vector3(-a, 2.2, b)]
	var apex := Vector3(0.0, 2.95, 0.0)
	var drop := Vector3(0.0, 0.3, 0.0)
	for k in 4:
		var p := eave[k]
		var q := eave[(k + 1) % 4]
		buf.set_color(Color.WHITE)
		buf.tri(p, q, apex, _L, _L, _L)
		buf.set_color(Pal.PAPER)
		buf.quad(p, q, q - drop, p - drop, _L, _L, _E, _L)
	# table, cloth, wares
	buf.set_color(Pal.WOOD)
	buf.box(_at(0.0, 0.8, 0.5), Vector3(3.5, 0.06, 0.9), _L)
	# (the cloth is dark: it hangs at kart height behind the rails)
	buf.set_color(Pal.TOWER_GLASS if ice else Pal.DEEP_RED)
	panel(buf, _at(0.0, 0.5, 0.955), 3.5, 0.58)
	if ice:
		buf.set_glow(Pal.WINDOW_COOL, 2)
		buf.box(_at(-0.9, 1.08, 0.5), Vector3(0.7, 0.5, 0.5), _L)
		buf.set_color(Pal.BLOSSOM)
		buf.box(_at(0.2, 0.93, 0.5), Vector3(0.7, 0.2, 0.6), _L)
		buf.set_color(Pal.TRUCK_MINT)
		buf.frustum(_at(1.15, 0.98, 0.5), 0.2, 0.34, 0.3, 5)
	else:
		buf.set_color(Pal.VERMILION)
		buf.box(_at(-1.0, 0.94, 0.5), Vector3(0.9, 0.22, 0.6), _L)
		buf.set_color(Pal.FOLIAGE_LIGHT)
		buf.box(_at(0.1, 0.93, 0.5), Vector3(0.8, 0.2, 0.6), _L)
		buf.set_color(Pal.GOLD)
		buf.frustum(_at(1.15, 0.98, 0.5), 0.26, 0.38, 0.3, 5)
	buf.set_glow(Pal.PAPER_GLOW, 6)
	buf.sphere(_at(0.0, 2.02, 0.2), 0.11, 2, 4, 0.0)
	# banner under the front eave
	buf.set_color(Pal.TOWER_GLASS if ice else Pal.DEEP_RED)
	panel(buf, _at(0.0, 2.2, b + 0.03), 2.6, 0.56)
	buf.set_glow(Pal.WINDOW_COOL if ice else Pal.GOLD_GLOW, 5)
	buf.text(WORDS[6] if ice else WORDS[5], _at(0.0, 2.0, b + 0.06), 0.4)
	buf.set_color(Pal.WOOD)
	buf.box(_at(-1.55, 0.24, -0.62), Vector3(0.62, 0.48, 0.5), _L)
	return buf.to_mesh()


## A scooter on its stand (nose towards +X): body in the instance's tint.
static func scooter() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.RUBBER)
	for wx: float in [0.62, -0.58]:
		buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(wx, 0.24, 0.0)), 0.24, 0.13, 6)
	buf.set_color(Color.WHITE)
	buf.prism(Transform3D.IDENTITY, PackedVector2Array([Vector2(0.56, 0.3), Vector2(0.66, 0.98), Vector2(0.5, 1.0),
			Vector2(0.36, 0.44), Vector2(-0.08, 0.38), Vector2(-0.14, 0.72), Vector2(-0.8, 0.8), Vector2(-0.86, 0.5),
			Vector2(-0.32, 0.28)]), 0.34, _L)
	buf.set_color(Pal.RUBBER)
	buf.box(_at(-0.44, 0.8, 0.0), Vector3(0.62, 0.08, 0.3), _L)                  # seat
	buf.set_color(Pal.STEEL)
	buf.cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.6, 1.04, 0.0)), 0.035, 0.66, 3, _L, false)      # handlebar
	buf.set_color(Pal.PAPER)
	panel(buf, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.672, 0.8, 0.0)), 0.16, 0.14, _L)
	buf.set_color(Pal.KERB_RED)
	panel(buf, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-0.862, 0.62, 0.0)), 0.2, 0.1, _L)
	return buf.to_mesh()


## A folding table with three plastic stools in the instance's tint.
static func seats() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STEEL)
	buf.box(_at(0.0, 0.72, 0.0), Vector3(1.5, 0.05, 0.8), _L)
	for sx: float in [-1.0, 1.0]:
		buf.quad(Vector3(sx * 0.6, 0.0, -0.32), Vector3(sx * 0.6, 0.0, 0.32), Vector3(sx * 0.6, 0.7, 0.32), Vector3(sx * 0.6, 0.7, -0.32),
				_E, _E, 0.0, _E)
	buf.set_color(Color.WHITE)
	for p: Vector2 in [Vector2(-0.5, 0.72), Vector2(0.45, 0.76), Vector2(1.12, 0.05)]:
		buf.frustum(_at(p.x, 0.22, p.y), 0.19, 0.15, 0.44, 5)
	buf.set_color(Pal.PAPER)
	buf.frustum(_at(0.2, 0.8, 0.05), 0.08, 0.12, 0.12, 4, _L, false)             # a bowl
	return buf.to_mesh()


## A stack of crates (wood, dark wood, one plastic crate in the instance's tint) and a
## stack of plastic stools beside it.
static func crates() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.WOOD)
	buf.box(_at(0.0, 0.24, 0.0), Vector3(0.74, 0.48, 0.56), _L)
	buf.set_color(Color.WHITE)
	buf.box(_at(0.05, 0.69, 0.02, 12.0), Vector3(0.66, 0.42, 0.5), _L)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(_at(0.78, 0.2, 0.08, -8.0), Vector3(0.6, 0.4, 0.5), _L)
	# three stools, one in the other: each shows its rim over the one below
	buf.set_color(Pal.AWNING_RED)
	for k in 2:
		buf.frustum(_at(-0.72, 0.22 + k * 0.14, 0.05, 24.0 * k), 0.19, 0.15, 0.44, 5, _L, false)
	buf.frustum(_at(-0.72, 0.5, 0.05, 48.0), 0.19, 0.15, 0.44, 5)
	return buf.to_mesh()


## A paper lantern hanging from its origin, a metre long: the skin is emissive white (the
## instance's tint is its light; the phase of the instance its flicker), caps top and bottom.
static func lantern() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 5)
	buf.lathe(_at(0.0, -0.52, 0.0), PackedVector2Array([Vector2(0.17, -0.36), Vector2(0.41, -0.17), Vector2(0.41, 0.17),
			Vector2(0.17, 0.36)]), 6, _L, false, 15.0)
	buf.set_color(Pal.WOOD_DARK)
	buf.frustum(_at(0.0, -0.12, 0.0), 0.18, 0.12, 0.1, 4, _L, false)
	buf.set_color(Pal.GOLD)
	buf.frustum(_at(0.0, -0.95, 0.0), 0.05, 0.18, 0.14, 4, _L, false)
	return buf.to_mesh()


## A bare bulb hanging from its origin: emissive white, tinted by the instance.
static func bulb() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 6)
	buf.sphere(_at(0.0, -0.14, 0.0), 0.11, 2, 4, 0.0)
	return buf.to_mesh()


## The outdoor unit of an air conditioner, its fan towards +Z: stands on a roof or
## hangs on a wall (its origin is the middle of its underside).
static func ac_unit() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.KERB_WHITE)
	buf.box(_at(0.0, 0.32, 0.0), Vector3(0.95, 0.64, 0.4), _L)
	buf.set_color(Pal.RUBBER)
	var fan := PackedVector3Array()
	for k in 6:
		var ang := TAU * k / 6.0
		fan.append(Vector3(-0.14 + cos(ang) * 0.24, 0.32 + sin(ang) * 0.24, 0.206))
	buf.poly(fan, _L)
	return buf.to_mesh()


## A steel water tank on its frame, into the buffer of a roof (not a mesh of its own:
## there are only a few).
static func water_tank(buf: ToonBuf, xf: Transform3D, size: float = 1.0) -> void:
	buf.set_color(Pal.STEEL)
	buf.box(xf * _at(0.0, 0.3 * size, 0.0), Vector3(1.5, 0.6, 1.5) * size, _L)
	buf.set_color(Pal.KERB_WHITE)
	buf.lathe(xf * _at(0.0, 0.6 * size, 0.0), PackedVector2Array([Vector2(0.95 * size, 0.0), Vector2(0.95 * size, 1.6 * size),
			Vector2(0.3 * size, 1.9 * size)]), 8, _L)
