class_name TempleParts
extends RefCounted
## The shapes of the Lantern Temple of Neo Taipei (TaipeiTemple says where they stand):
## tiled roofs with a curved ridge and swallowtail ends, the skirt roofs of a double
## eave, the pagoda, the guardian lions, the incense burner, the drum and bell towers,
## the ridge dragons, and the small meshes that are drawn many times through a MultiMesh
## (columns, round lanterns, stone lanterns, banyans, balustrades, altars, round
## windows, lantern posts).
##
## Everything is written into a ToonBuf in the frame it is given: +Y up, +Z the front
## (the side a visitor looks at), +X to that visitor's right. Sizes are metres. No nodes,
## no randomness: the same call always gives the same triangles.

const Pal := LevelMat.Taipei
const _L := WireBuf.LINE
const _E := WireBuf.EDGE
const _D := WireBuf.DETAIL

## Dark bronze of the incense burner and the bell (nothing in the palette is a metal
## between WOOD and GOLD).
const BRONZE := Color("#86662e")
## How far a gold fascia hangs below the lip of a roof(): the lowest point of a roof is
## its lip minus this.
const FASCIA := 0.25


## Upright frame at (x, y, z) turned yaw_deg about Y.
static func at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


# ---------------------------------------------------------------------------
# roofs
# ---------------------------------------------------------------------------

## The form of a tiled roof whose ridge runs along local X: two hollow slopes falling to
## an eave lip that turns up a little, the ridge rising towards its two ends and the
## eaves towards their corners (the roof line of a Taiwanese temple). The origin of the
## roof is under the middle of the ridge at the height of the eave lip.
## With `hip` > 0 it is a hip-and-gable roof: above row `hip_row` it ends in upright
## gables at +-half_len, below it the ends are hipped out to an end eave `hip` metres
## beyond the gables.
class Roof extends RefCounted:
	var half_len: float = 10.0       ## ridge (and gables) from -half_len to +half_len
	var half_span: float = 6.0       ## horizontal distance from the ridge to the eave lip
	var rise: float = 3.0            ## the middle of the ridge above the eave lip
	var ridge_lift: float = 1.0      ## the ends of the ridge above its middle
	var corner_lift: float = 0.6     ## the corners of the eave above its middle
	var corner_reach: float = 5.0    ## metres from a corner over which the eave rises
	var curl: float = 0.3            ## depth of the hollow just above the lip
	var hip: float = 0.0             ## hip-and-gable: the end eaves stand this far beyond the gables
	var hip_row: int = 0             ## hip-and-gable: the first of the nv rows that is hipped
	var nu: int = 12                 ## columns of tiles along the ridge
	var nv: int = 5                  ## rows from ridge to lip
	var color: Color = LevelMat.Taipei.JADE_ROOF

	func _init(length_half: float, span_half: float, ridge_rise: float) -> void:
		half_len = length_half
		half_span = span_half
		rise = ridge_rise
		corner_reach = minf(5.0, length_half * 0.5)

	## Half length of the roof at slope position v (0 ridge .. 1 lip).
	func end_x(v: float) -> float:
		if hip <= 0.0:
			return half_len
		var v0 := float(hip_row) / nv
		return half_len + hip * clampf((v - v0) / maxf(1.0 - v0, 1.0e-3), 0.0, 1.0)

	## Height above the lip of the slope at v, with no lift of ridge or corner.
	func slope(v: float) -> float:
		var w := 1.0 - v
		var c := clampf((v - 0.75) / 0.25, 0.0, 1.0)
		return rise * (0.7 * w + 0.3 * w * w) + curl * (c * c - v)

	## Height above the lip at u (-1 .. 1 along the roof) and v (0 ridge .. 1 lip).
	func height(u: float, v: float) -> float:
		var au := absf(u)
		var from := 1.0 - corner_reach / maxf(end_x(v), 0.1)
		var cu := clampf((au - from) / maxf(1.0 - from, 1.0e-3), 0.0, 1.0)
		return slope(v) + ridge_lift * pow(au, 2.2) * pow(1.0 - v, 1.5) + corner_lift * v * v * cu * cu

	## Point of the roof surface; side +1 is the front slope (+Z), -1 the back.
	func point(u: float, v: float, side: float) -> Vector3:
		return Vector3(u * end_x(v), height(u, v), side * v * half_span)


## Writes the roof `r` at `xf`: both slopes with a line down every column of tiles (the
## lines fade with distance), a gilt fascia under the eaves, barge boards on plain gable
## ends, and for a hip-and-gable roof the hipped ends and the two gables. Gilding is
## glowing paint (emission 1-2): it shows as gold whichever way it faces the moon, and
## the eaves read as lines of light.
## soffit_front / soffit_back: from this slope position (0 .. 1) to the lip the
## underside of that slope is lined with red rafters; a negative value leaves it out.
static func roof(buf: ToonBuf, xf: Transform3D, r: Roof, soffit_front: float = -1.0, soffit_back: float = -1.0) -> void:
	var tile := _L + _D
	var down := -xf.basis.y
	var hipped_roof := r.hip > 0.0
	for side: float in [1.0, -1.0]:
		var rows: Array[PackedVector3Array] = []
		for i in r.nv + 1:
			var row := PackedVector3Array()
			var v := float(i) / r.nv
			for j in r.nu + 1:
				row.append(xf * r.point(2.0 * j / r.nu - 1.0, v, side))
			rows.append(row)
		buf.set_color(r.color)
		for i in r.nv:
			# the end of a row is a hip line or meets a gable (shared), or is the open verge
			var end_code := _L if hipped_roof else _E
			for j in r.nu:
				buf.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j],
						_L if i == 0 else 0.0, end_code if j == r.nu - 1 else tile,
						_E if i == r.nv - 1 else 0.0, end_code if j == 0 else tile)
		# fascia under the lip: a line of light along the eave
		buf.set_glow(Pal.GOLD_GLOW, 2)
		var lip := rows[r.nv]
		for j in r.nu:
			buf.quad(lip[j], lip[j + 1], lip[j + 1] + down * FASCIA, lip[j] + down * FASCIA,
					0.0, _L if j == r.nu - 1 else 0.0, _E, _L if j == 0 else 0.0)
		# barge boards along the verges of a plain gable roof
		buf.set_glow(Pal.GOLD_GLOW, 1)
		if not hipped_roof:
			for i in r.nv:
				for j: int in [0, r.nu]:
					buf.quad(rows[i][j], rows[i + 1][j], rows[i + 1][j] + down * 0.3, rows[i][j] + down * 0.3,
							0.0, _L if i == r.nv - 1 else 0.0, _E, 0.0)
		# rafters under the eave
		var from := soffit_front if side > 0.0 else soffit_back
		if from >= 0.0:
			buf.set_color(Pal.DEEP_RED)
			for i in r.nv:
				if float(i) / r.nv < from - 1.0e-3:
					continue
				for j in r.nu:
					buf.quad(rows[i][j] + down * 0.14, rows[i][j + 1] + down * 0.14,
							rows[i + 1][j + 1] + down * 0.14, rows[i + 1][j] + down * 0.14, 0.0, tile, 0.0, tile)
	if not hipped_roof:
		return
	# hipped ends: from the foot of the gable out and down to the end eave
	var nz := 4
	for end: float in [1.0, -1.0]:
		var rows: Array[PackedVector3Array] = []
		for i in range(r.hip_row, r.nv + 1):
			var v := float(i) / r.nv
			var row := PackedVector3Array()
			for k in nz + 1:
				var w := 2.0 * k / nz - 1.0
				var cw := clampf((absf(w) - 0.5) / 0.5, 0.0, 1.0)
				var y := r.slope(v) + r.ridge_lift * pow(1.0 - v, 1.5) + r.corner_lift * v * v * cw * cw
				row.append(xf * Vector3(end * r.end_x(v), y, w * v * r.half_span))
			rows.append(row)
		buf.set_color(r.color)
		var n := rows.size() - 1
		for i in n:
			for k in nz:
				buf.quad(rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k],
						_L if i == 0 else 0.0, _L if k == nz - 1 else tile, _E if i == n - 1 else 0.0, _L if k == 0 else tile)
		buf.set_glow(Pal.GOLD_GLOW, 2)
		for k in nz:
			buf.quad(rows[n][k], rows[n][k + 1], rows[n][k + 1] + down * FASCIA, rows[n][k] + down * FASCIA, 0.0, 0.0, _E, 0.0)
		# the gable: an upright wall under the end of the ridge
		buf.set_color(Pal.VERMILION)
		for i in r.hip_row:
			var v0 := float(i) / r.nv
			var v1 := float(i + 1) / r.nv
			buf.quad(xf * r.point(end, v0, -1.0), xf * r.point(end, v0, 1.0), xf * r.point(end, v1, 1.0), xf * r.point(end, v1, -1.0),
					0.0, _L, _L if i == r.hip_row - 1 else 0.0, _L)


## The ridge beam of the roof `r`: a red wall with a gold cap that follows the curve of
## the ridge and sweeps up beyond each end into a forked swallowtail. `tall` and `wide`
## are its section, tail_left / tail_right the reach of the swallowtail at the -X / +X
## end (0: none, the beam just ends), from_u .. to_u the part of the ridge it covers
## (-1 .. 1 is all of it: a roof whose middle is hidden by a higher one has two beams).
static func ridge(buf: ToonBuf, xf: Transform3D, r: Roof, tall: float = 0.9, wide: float = 0.5, tail_left: float = 3.0,
		tail_right: float = 3.0, segs: int = 8, from_u: float = -1.0, to_u: float = 1.0) -> void:
	var hw := wide * 0.5
	var band := tall * 0.62
	for k in segs:
		var u0 := lerpf(from_u, to_u, float(k) / segs)
		var u1 := lerpf(from_u, to_u, float(k + 1) / segs)
		var a := Vector3(u0 * r.half_len, r.height(u0, 0.0) - 0.2, 0.0)
		var b := Vector3(u1 * r.half_len, r.height(u1, 0.0) - 0.2, 0.0)
		var up0 := Vector3(0.0, band + 0.2, 0.0)
		var up1 := Vector3(0.0, tall + 0.2, 0.0)
		for sz: float in [1.0, -1.0]:
			var z := Vector3(0.0, 0.0, sz * hw)
			var zc := Vector3(0.0, 0.0, sz * (hw + 0.08))
			buf.set_glow(Pal.VERMILION, 2)
			buf.quad(xf * (a + z), xf * (b + z), xf * (b + z + up0), xf * (a + z + up0), 0.0, 0.0, 0.0, 0.0)
			buf.set_glow(Pal.GOLD_GLOW, 1)
			buf.quad(xf * (a + zc + up0), xf * (b + zc + up0), xf * (b + zc + up1), xf * (a + zc + up1), _L, 0.0, _L, 0.0)
		buf.quad(xf * (a + Vector3(0, tall + 0.2, hw + 0.08)), xf * (b + Vector3(0, tall + 0.2, hw + 0.08)),
				xf * (b + Vector3(0, tall + 0.2, -hw - 0.08)), xf * (a + Vector3(0, tall + 0.2, -hw - 0.08)), _L, 0.0, _L, 0.0)
	for end: float in [1.0, -1.0]:
		var reach := tail_right if end > 0.0 else tail_left
		var u_end := to_u if end > 0.0 else from_u
		var root := Vector3(u_end * r.half_len, r.height(u_end, 0.0) - 0.2, 0.0)
		if reach <= 0.0:
			# a plain end: close the wall
			buf.set_glow(Pal.GOLD_GLOW, 1)
			buf.quad(xf * (root + Vector3(0, 0, hw)), xf * (root + Vector3(0, 0, -hw)),
					xf * (root + Vector3(0, tall + 0.2, -hw)), xf * (root + Vector3(0, tall + 0.2, hw)), 0.0, _L, _L, _L)
			continue
		swallowtail(buf, xf, root, end, reach, tall + 0.2, wide)


## One swallowtail: from `root` (the foot of the ridge's end, in the frame of `xf`) the
## ridge runs on outwards (dir +1 / -1 along X) and curls up into two points, the upper
## one long and steep, the lower one short.
static func swallowtail(buf: ToonBuf, xf: Transform3D, root: Vector3, dir: float, reach: float, tall: float, wide: float) -> void:
	# centre lines of the two blades as (out, up, blade height, blade width)
	var upper: Array[Vector4] = [Vector4(0.0, tall * 0.5, tall, wide), Vector4(0.36 * reach, tall * 0.5 + 0.1 * reach, tall * 0.8, wide * 0.8),
			Vector4(0.7 * reach, tall * 0.5 + 0.38 * reach, tall * 0.5, wide * 0.5), Vector4(0.93 * reach, tall * 0.5 + 0.98 * reach, 0.04, 0.05)]
	var lower: Array[Vector4] = [Vector4(0.34 * reach, tall * 0.34 + 0.06 * reach, tall * 0.5, wide * 0.7),
			Vector4(0.78 * reach, tall * 0.3 + 0.2 * reach, tall * 0.34, wide * 0.45), Vector4(1.12 * reach, tall * 0.3 + 0.52 * reach, 0.04, 0.05)]
	buf.set_glow(Pal.GOLD_GLOW, 1)
	for blade: Array[Vector4] in [upper, lower]:
		for k in blade.size() - 1:
			var p := blade[k]
			var q := blade[k + 1]
			var p_lo := root + Vector3(dir * p.x, p.y - p.z * 0.5, 0.0)
			var p_hi := root + Vector3(dir * p.x, p.y + p.z * 0.5, 0.0)
			var q_lo := root + Vector3(dir * q.x, q.y - q.z * 0.5, 0.0)
			var q_hi := root + Vector3(dir * q.x, q.y + q.z * 0.5, 0.0)
			for sz: float in [1.0, -1.0]:
				var zp := Vector3(0.0, 0.0, sz * p.w * 0.5)
				var zq := Vector3(0.0, 0.0, sz * q.w * 0.5)
				buf.quad(xf * (p_lo + zp), xf * (q_lo + zq), xf * (q_hi + zq), xf * (p_hi + zp), _E, 0.0, _L, 0.0)
			var zp2 := Vector3(0.0, 0.0, p.w * 0.5)
			var zq2 := Vector3(0.0, 0.0, q.w * 0.5)
			buf.quad(xf * (p_hi + zp2), xf * (q_hi + zq2), xf * (q_hi - zq2), xf * (p_hi - zp2), _L, 0.0, _L, 0.0)


## Skirt roof: the lower eave of a double-eaved hall, a hollow tiled slope running all
## round a rectangle. It falls `drop` metres from the wall line `inner` (half sizes along
## X and Z) to the lip `outer`, and its corners turn up by corner_lift. The origin is
## the centre of the rectangle at the height of the lip. soffit lines the underside of
## the front slope (+Z) with rafters.
static func skirt(buf: ToonBuf, xf: Transform3D, inner: Vector2, outer: Vector2, drop: float, corner_lift: float,
		nu_x: int, nu_z: int, nv: int = 3, soffit: bool = false, color: Color = Pal.JADE_ROOF) -> void:
	var tile := _L + _D
	var down := -xf.basis.y
	for q in 4:
		# q 0: front (+Z), 1: right (+X), 2: back, 3: left; each side in its own turned frame
		var along_x := q % 2 == 0
		var turn := xf * Transform3D(Basis(Vector3.UP, PI * 0.5 * q), Vector3.ZERO)
		var i_half := inner.x if along_x else inner.y
		var i_out := inner.y if along_x else inner.x
		var o_half := outer.x if along_x else outer.y
		var o_out := outer.y if along_x else outer.x
		var nu := nu_x if along_x else nu_z
		var reach := minf(5.0, o_half * 0.5)
		var from := 1.0 - reach / o_half
		var rows: Array[PackedVector3Array] = []
		for i in nv + 1:
			var v := float(i) / nv
			var w := 1.0 - v
			var c := clampf((v - 0.75) / 0.25, 0.0, 1.0)
			var y := drop * (0.7 * w + 0.3 * w * w) + 0.3 * (c * c - v)
			var row := PackedVector3Array()
			for j in nu + 1:
				var t := 2.0 * j / nu - 1.0
				var ct := clampf((absf(t) - from) / (1.0 - from), 0.0, 1.0)
				row.append(turn * Vector3(t * lerpf(i_half, o_half, v), y + corner_lift * v * v * ct * ct, lerpf(i_out, o_out, v)))
			rows.append(row)
		buf.set_color(color)
		for i in nv:
			for j in nu:
				buf.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j],
						_L if i == 0 else 0.0, _L if j == nu - 1 else tile, _E if i == nv - 1 else 0.0, _L if j == 0 else tile)
		buf.set_glow(Pal.GOLD_GLOW, 2)
		for j in nu:
			buf.quad(rows[nv][j], rows[nv][j + 1], rows[nv][j + 1] + down * FASCIA, rows[nv][j] + down * FASCIA, 0.0, 0.0, _E, 0.0)
		if soffit and q == 0:
			buf.set_color(Pal.DEEP_RED)
			for i in nv:
				for j in nu:
					buf.quad(rows[i][j] + down * 0.14, rows[i][j + 1] + down * 0.14, rows[i + 1][j + 1] + down * 0.14,
							rows[i + 1][j] + down * 0.14, 0.0, tile, 0.0, tile)


## A roof on a round or many-sided body (pagoda tier, tower, canopy), origin on the axis
## at the height of the eave's underside: out from the wall (radius `wall`) to an
## upturned lip at `reach`, then up a hollow slope to radius `top` at height `tall`.
static func round_roof(buf: ToonBuf, xf: Transform3D, wall: float, reach: float, top: float, tall: float, sides: int,
		color: Color = Pal.JADE_ROOF) -> void:
	var profile := PackedVector2Array([Vector2(wall, 0.0), Vector2(reach * 0.88, 0.12), Vector2(reach, 0.62),
			Vector2(lerpf(top, reach, 0.72), 0.5), Vector2(lerpf(top, reach, 0.4), 0.5 + (tall - 0.5) * 0.3),
			Vector2(lerpf(top, reach, 0.14), 0.5 + (tall - 0.5) * 0.68), Vector2(top, tall)])
	buf.set_color(color)
	buf.lathe(xf, profile, sides, _L, true, 40.0, false)


# ---------------------------------------------------------------------------
# set pieces
# ---------------------------------------------------------------------------

## Pagoda of `tiers` storeys on a stepped stone base, origin on the ground under its
## axis, a face towards +Z. Cream walls with a lit doorway in every face, a red balcony
## and a jade roof to every storey, the lip of every eave a line of light, a gold spire.
## Returns its height.
static func pagoda(buf: ToonBuf, xf: Transform3D, tiers: int = 7, base_radius: float = 8.2) -> float:
	var sides := 8
	# the lathe has its corners on the axes: turn it so a flat face looks along +Z
	var turned := xf * Transform3D(Basis(Vector3.UP, PI / sides), Vector3.ZERO)
	buf.set_color(Pal.STONE)
	buf.lathe(turned, PackedVector2Array([Vector2(base_radius + 5.5, 0.0), Vector2(base_radius + 5.5, 1.2),
			Vector2(base_radius + 3.2, 1.2), Vector2(base_radius + 3.2, 2.4)]), sides, _L, true)
	var y := 2.4
	var apothem := cos(PI / sides)
	for i in tiers:
		var rad := base_radius - 0.6 * i
		var next := base_radius - 0.6 * (i + 1)
		var tall := 7.2 - 0.4 * i
		var wall_top := y + tall - 1.9
		buf.set_color(Pal.CREAM_WALL)
		buf.lathe(turned, PackedVector2Array([Vector2(rad, y), Vector2(rad - 0.2, wall_top)]), sides, _L, true, 40.0, false)
		buf.set_color(Pal.VERMILION)
		buf.lathe(turned, PackedVector2Array([Vector2(rad + 0.7, y), Vector2(rad + 0.7, y + 1.0)]), sides, _L, true, 40.0, false)
		# a lit doorway in every face
		buf.set_glow(Pal.WINDOW_WARM, 3)
		for k in sides:
			var face := xf * Transform3D(Basis(Vector3.UP, TAU * k / sides), Vector3.ZERO)
			var d := (rad - 0.1) * apothem + 0.08
			var hw := rad * 0.2
			buf.quad(face * Vector3(-hw, y + 1.3, d), face * Vector3(hw, y + 1.3, d),
					face * Vector3(hw, wall_top - 0.9, d), face * Vector3(-hw, wall_top - 0.9, d), _L, _L, _L, _L)
		round_roof(buf, turned * at(0.0, wall_top, 0.0), rad - 0.2, rad + 3.3, next + 0.1, 1.9, sides)
		# the lit eave
		buf.set_glow(Pal.GOLD_GLOW, 5)
		buf.lathe(turned, PackedVector2Array([Vector2(rad + 3.32, wall_top + 0.36), Vector2(rad + 3.32, wall_top + 0.64)]), sides, 0.0, false, 40.0, false)
		y += tall
	buf.set_color(Pal.GOLD)
	buf.lathe(turned, PackedVector2Array([Vector2(1.5, y), Vector2(0.6, y + 0.9), Vector2(1.1, y + 1.6), Vector2(0.5, y + 2.3),
			Vector2(0.95, y + 3.0), Vector2(0.4, y + 3.7), Vector2(0.75, y + 4.4), Vector2(0.3, y + 5.2), Vector2(0.55, y + 5.9),
			Vector2(0.12, y + 7.0), Vector2(0.0, y + 9.6)]), 6, _L)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.sphere(xf * at(0.0, y + 9.4, 0.0), 0.45, 2, 4, _L)
	return y + 9.85


## Guardian lion of stone on a plinth, seated, looking along +Z; origin on the ground
## under the middle of the plinth. `ball_side` (+1 / -1) is the side of the paw that
## rests on the ball. About 5.6 m to the top of its head.
static func lion(buf: ToonBuf, xf: Transform3D, ball_side: float = 1.0) -> void:
	buf.set_color(Pal.STONE)
	buf.box(xf * at(0.0, 0.9, 0.0), Vector3(2.7, 1.8, 3.6), _L)
	buf.box(xf * at(0.0, 1.93, 0.0), Vector3(3.0, 0.26, 3.9), _L)
	buf.set_color(Pal.CONCRETE)
	for sx: float in [-1.0, 1.0]:
		buf.quad(xf * Vector3(sx * 1.37, 0.35, -1.4), xf * Vector3(sx * 1.37, 0.35, 1.4), xf * Vector3(sx * 1.37, 1.45, 1.4),
				xf * Vector3(sx * 1.37, 1.45, -1.4), _L, _L, _L, _L)
	buf.quad(xf * Vector3(-0.95, 0.35, 1.82), xf * Vector3(0.95, 0.35, 1.82), xf * Vector3(0.95, 1.45, 1.82), xf * Vector3(-0.95, 1.45, 1.82), _L, _L, _L, _L)
	var y0 := 2.06
	buf.set_color(Pal.STONE)
	# haunches, chest, forelegs with their paws
	buf.sphere(xf * Transform3D(Basis.from_scale(Vector3(1.15, 0.9, 1.25)), Vector3(0.0, y0 + 0.82, -0.75)), 1.0, 3, 7)
	buf.sphere(xf * Transform3D(Basis.from_scale(Vector3(0.96, 1.35, 0.86)), Vector3(0.0, y0 + 1.5, 0.15)), 1.0, 4, 7)
	for sx: float in [-1.0, 1.0]:
		buf.box(xf * at(sx * 0.56, y0 + 0.75, 0.9), Vector3(0.5, 1.5, 0.56), _L)
		buf.box(xf * at(sx * 0.56, y0 + 0.17, 1.2), Vector3(0.62, 0.34, 0.68), _L)
	# the mane: a ruff behind the head and a row of curls over it
	var head := xf * at(0.0, y0 + 2.85, 0.5)
	buf.set_color(Pal.CONCRETE)
	buf.sphere(head * Transform3D(Basis.from_scale(Vector3(1.22, 1.16, 0.8)), Vector3(0.0, -0.1, -0.45)), 1.0, 3, 6)
	for k in 5:
		var a := PI * k / 4.0
		buf.sphere(head * at(cos(a) * 1.08, sin(a) * 0.95 + 0.05, -0.12), 0.46, 3, 6)
	# the broad face: muzzle, nose, open mouth with two fangs, ears
	buf.set_color(Pal.STONE)
	buf.sphere(head * Transform3D(Basis.from_scale(Vector3(1.1, 1.0, 0.85)), Vector3.ZERO), 0.9, 4, 8)
	buf.box(head * at(0.0, -0.4, 0.72), Vector3(1.06, 0.52, 0.46), _L)
	for sx: float in [-1.0, 1.0]:
		buf.cone(head * at(sx * 0.64, 0.82, 0.12), 0.22, 0.42, 4)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(head * at(0.0, -0.1, 0.92), Vector3(0.36, 0.2, 0.2), _L)
	buf.quad(head * Vector3(-0.43, -0.56, 0.96), head * Vector3(0.43, -0.56, 0.96), head * Vector3(0.43, -0.36, 0.96), head * Vector3(-0.43, -0.36, 0.96))
	buf.set_color(Pal.PAPER)
	for sx: float in [-1.0, 1.0]:
		buf.tri(head * Vector3(sx * 0.36, -0.36, 0.97), head * Vector3(sx * 0.2, -0.36, 0.97), head * Vector3(sx * 0.28, -0.52, 0.97))
	# eyes that catch the lantern light
	buf.set_glow(Pal.GOLD_GLOW, 4)
	for sx: float in [-1.0, 1.0]:
		buf.quad(head * Vector3(sx * 0.4 - 0.14, 0.12, 0.74), head * Vector3(sx * 0.4 + 0.14, 0.12, 0.74),
				head * Vector3(sx * 0.4 + 0.14, 0.32, 0.74), head * Vector3(sx * 0.4 - 0.14, 0.32, 0.74), _L, _L, _L, _L)
	# the bell on its chest, the ball under one paw, the tail
	buf.set_color(Pal.GOLD)
	buf.sphere(xf * at(0.0, y0 + 1.72, 1.02), 0.26, 2, 5)
	buf.sphere(xf * at(ball_side * 0.56, y0 + 0.5, 1.5), 0.5, 3, 6)
	buf.set_color(Pal.CONCRETE)
	buf.lathe(xf * at(0.0, y0 + 1.1, -1.75), PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.48, 0.5), Vector2(0.3, 1.0), Vector2(0.0, 1.5)]), 5, _L, true)


## Great bronze incense burner under a little roof, origin on the ground under its axis:
## a three-legged bowl on a stone drum, heaped with glowing embers and set with sticks
## of incense, its sides pierced so the fire shows. About 8 m tall.
static func burner(buf: ToonBuf, xf: Transform3D) -> void:
	buf.set_color(Pal.STONE)
	buf.lathe(xf, PackedVector2Array([Vector2(4.2, 0.0), Vector2(4.2, 0.5), Vector2(3.3, 0.5), Vector2(3.3, 1.1)]), 8, _L, true)
	buf.set_color(BRONZE)
	for k in 3:
		var leg := xf * Transform3D(Basis(Vector3.UP, TAU * k / 3.0 + 0.5), Vector3.ZERO)
		buf.frustum(leg * Transform3D(Basis(Vector3(0, 0, 1), 0.22), Vector3(1.55, 1.75, 0.0)), 0.3, 0.52, 1.4, 5, _L, false)
	buf.lathe(xf, PackedVector2Array([Vector2(0.0, 2.2), Vector2(1.5, 2.3), Vector2(2.35, 3.0), Vector2(2.5, 3.9), Vector2(2.3, 4.2)]), 10, _L, false, 40.0, false)
	buf.set_color(Pal.GOLD)
	buf.lathe(xf, PackedVector2Array([Vector2(2.3, 4.2), Vector2(2.75, 4.3), Vector2(2.75, 4.55), Vector2(2.2, 4.55)]), 10, _L, false, 40.0, false)
	# the fire seen through the pierced bowl
	buf.set_glow(Pal.LANTERN_ORANGE, 4)
	for k in 5:
		var face := xf * Transform3D(Basis(Vector3.UP, TAU * k / 5.0), Vector3.ZERO)
		buf.quad(face * Vector3(-0.42, 3.15, 2.5), face * Vector3(0.42, 3.15, 2.5), face * Vector3(0.42, 3.75, 2.56), face * Vector3(-0.42, 3.75, 2.56), _L, _L, _L, _L)
	# two upright handles
	buf.set_color(BRONZE)
	for sx: float in [-1.0, 1.0]:
		buf.prism(xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(sx * 2.62, 4.4, 0.0)), PackedVector2Array([Vector2(-0.7, 0.0), Vector2(-0.7, 1.2),
				Vector2(0.7, 1.2), Vector2(0.7, 0.0), Vector2(0.4, 0.0), Vector2(0.4, 0.86), Vector2(-0.4, 0.86), Vector2(-0.4, 0.0)]), 0.26, _L)
	# embers heaped above the rim, a brighter heart, sticks of incense with glowing tips
	buf.set_glow(Pal.LANTERN_RED, 4)
	buf.lathe(xf, PackedVector2Array([Vector2(2.2, 4.5), Vector2(1.5, 4.95), Vector2(0.0, 5.2)]), 10, _L, true, 40.0, false)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.lathe(xf, PackedVector2Array([Vector2(1.0, 5.02), Vector2(0.5, 5.3), Vector2(0.0, 5.38)]), 6, 0.0, false, 40.0, false)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		var foot := Vector3(cos(a) * 1.2, 4.95, sin(a) * 1.2)
		var tip := foot + Vector3(cos(a) * 0.35, 1.5, sin(a) * 0.35)
		buf.set_color(Pal.WOOD)
		buf.tube(PackedVector3Array([xf * foot, xf * tip]), 0.05, 3)
		buf.set_glow(Pal.LANTERN_ORANGE, 6)
		buf.sphere(xf * Transform3D(Basis.IDENTITY, tip), 0.12, 2, 4, 0.0)
	# the little roof over it on four posts
	buf.set_color(Pal.VERMILION)
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		buf.cylinder(xf * at(cos(a) * 3.4, 3.6, sin(a) * 3.4), 0.17, 5.0, 5, _L, false)
	round_roof(buf, xf * at(0.0, 6.1, 0.0, 45.0), 2.2, 5.3, 0.5, 1.9, 4)
	buf.set_color(Pal.GOLD)
	buf.lathe(xf, PackedVector2Array([Vector2(0.55, 8.0), Vector2(0.2, 8.4), Vector2(0.4, 8.75), Vector2(0.0, 9.5)]), 6, _L)


## Drum tower (bell = false) or bell tower (bell = true), origin on the ground under its
## axis, its doorway towards +Z: a red room on a stone base, an open storey above it with
## the drum or the bell, two jade roofs. About 15 m tall.
static func tower(buf: ToonBuf, xf: Transform3D, bell: bool) -> void:
	buf.set_color(Pal.STONE)
	buf.box(xf * at(0.0, 0.6, 0.0), Vector3(8.4, 1.2, 8.4), _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(xf * at(0.0, 3.6, 0.0), Vector3(6.0, 4.8, 6.0), _L)
	buf.set_glow(Pal.WINDOW_WARM, 3)
	for k in 4:
		var face := xf * Transform3D(Basis(Vector3.UP, PI * 0.5 * k), Vector3.ZERO)
		buf.quad(face * Vector3(-0.9, 1.25, 3.04), face * Vector3(0.9, 1.25, 3.04), face * Vector3(0.9, 4.2, 3.04), face * Vector3(-0.9, 4.2, 3.04), _L, _L, _L, _L)
	var corner := xf * Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3.ZERO)
	round_roof(buf, corner * at(0.0, 6.0, 0.0), 4.2, 7.4, 3.2, 1.7, 4)
	# the open storey
	buf.set_color(Pal.WOOD_DARK)
	buf.box(xf * at(0.0, 7.85, 0.0), Vector3(4.6, 0.3, 4.6), _L)
	buf.set_color(Pal.VERMILION)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			buf.cylinder(xf * at(sx * 1.95, 9.7, sz * 1.95), 0.2, 3.4, 5, _L, false)
	if bell:
		buf.set_color(BRONZE)
		buf.lathe(xf, PackedVector2Array([Vector2(1.25, 8.5), Vector2(1.05, 8.8), Vector2(1.0, 10.1), Vector2(0.6, 10.7), Vector2(0.0, 10.85)]), 8, _L)
		buf.set_color(Pal.GOLD)
		buf.lathe(xf, PackedVector2Array([Vector2(1.28, 8.5), Vector2(1.28, 8.72)]), 8, _L, false, 40.0, false)
	else:
		var lying := xf * Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(0.0, 9.7, 0.0))
		buf.set_color(Pal.VERMILION)
		buf.lathe(lying, PackedVector2Array([Vector2(1.15, -1.1), Vector2(1.4, 0.0), Vector2(1.15, 1.1)]), 8, _L, false, 40.0, false)
		buf.set_color(Pal.PAPER)
		buf.cylinder(lying, 1.15, 2.24, 8, _L)
	buf.set_color(Pal.DEEP_RED)
	buf.box(xf * at(0.0, 11.6, 0.0), Vector3(4.6, 0.4, 4.6), _L)
	round_roof(buf, corner * at(0.0, 11.8, 0.0), 3.0, 5.6, 0.4, 2.3, 4)
	buf.set_color(Pal.GOLD)
	buf.lathe(xf, PackedVector2Array([Vector2(0.45, 14.0), Vector2(0.2, 14.4), Vector2(0.36, 14.7), Vector2(0.0, 15.6)]), 6, _L)


## Ridge dragon: a green body in waves along +X, the head raised at the +X end and
## looking that way, gold horns and fins, all in glowing paint. Origin under the middle
## of the body.
static func dragon(buf: ToonBuf, xf: Transform3D, length: float = 6.0) -> void:
	var pts := PackedVector3Array()
	var n := 9
	for k in n + 1:
		var s := float(k) / n
		var lift := 1.5 * s * s * s
		pts.append(xf * Vector3((s - 0.5) * length, 0.42 + 0.36 * sin(s * 9.0 + 0.6) * (1.0 - 0.5 * s) + lift, 0.3 * sin(s * 7.0)))
	buf.set_glow(Pal.FOLIAGE_LIGHT, 2)
	buf.tube(pts, 0.26, 5, _L)
	var head := xf * Transform3D(Basis(Vector3(0, 0, 1), 0.35), Vector3(length * 0.5 + 0.35, 2.05, 0.0))
	buf.box(head, Vector3(1.1, 0.52, 0.56), _L)
	buf.box(head * at(0.5, -0.2, 0.0), Vector3(0.7, 0.2, 0.44), _L)
	buf.set_glow(Pal.GOLD_GLOW, 1)
	for sz: float in [-1.0, 1.0]:
		buf.cone(head * Transform3D(Basis(Vector3(0, 0, 1), 0.9), Vector3(-0.5, 0.5, sz * 0.2)), 0.1, 0.8, 4)
	# fins along the back
	for k in range(1, n):
		var p := pts[k]
		var q := pts[k + 1]
		var mid := (p + q) * 0.5
		buf.tri(p + xf.basis.y * 0.2, q + xf.basis.y * 0.2, mid + xf.basis.y * 0.75, 0.0, _E, _E)


## The flaming pearl two ridge dragons reach for, origin under it.
static func pearl(buf: ToonBuf, xf: Transform3D) -> void:
	buf.set_color(Pal.GOLD)
	buf.frustum(xf * at(0.0, 0.35, 0.0), 0.5, 0.26, 0.7, 6)
	buf.set_glow(Pal.GOLD_GLOW, 5)
	buf.sphere(xf * at(0.0, 1.25, 0.0), 0.62, 3, 6, _L)
	buf.set_glow(Pal.LANTERN_ORANGE, 4)
	for sx: float in [-1.0, 0.0, 1.0]:
		buf.tri(xf * Vector3(sx * 0.5 - 0.22, 1.6, 0.0), xf * Vector3(sx * 0.5 + 0.22, 1.6, 0.0), xf * Vector3(sx * 0.75, 2.5 + 0.3 * (1.0 - absf(sx)), 0.0), 0.0, _E, _E)


## A big barrel lantern of red paper with gold ends, hanging from its origin: `tall`
## from top to bottom of the skin. The flat middle of its front (+Z) takes lettering at
## z = radius + 0.03.
static func barrel_lantern(buf: ToonBuf, xf: Transform3D, radius: float, tall: float) -> void:
	var h := tall * 0.5
	var mid := xf * at(0.0, -0.5 - h, 0.0)
	buf.set_glow(Pal.LANTERN_RED, 4)
	buf.lathe(mid, PackedVector2Array([Vector2(radius * 0.5, -h), Vector2(radius * 0.94, -h * 0.62), Vector2(radius, 0.0),
			Vector2(radius * 0.94, h * 0.62), Vector2(radius * 0.5, h)]), 10, _L, false, 12.0, false)
	buf.set_color(Pal.GOLD)
	buf.cylinder(mid * at(0.0, h + 0.14, 0.0), radius * 0.52, 0.28, 8, _L, false)
	buf.cylinder(mid * at(0.0, -h - 0.14, 0.0), radius * 0.52, 0.28, 8, _L, false)
	buf.box(mid * at(0.0, -h - 0.75, 0.0), Vector3(0.12, 0.95, 0.12), 0.0)
	buf.set_color(Pal.WOOD_DARK)
	buf.box(xf * at(0.0, -0.14, 0.0), Vector3(0.08, 0.5, 0.08), 0.0)


# ---------------------------------------------------------------------------
# meshes drawn many times
# ---------------------------------------------------------------------------

## Vermilion column `tall` metres high on a stone drum, with a gold neck and a bracket
## block; origin on the floor under its axis.
static func column_mesh(tall: float, radius: float = 0.6) -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.frustum(at(0.0, 0.35, 0.0), radius * 1.6, radius * 1.22, 0.7, 6, _L, false)
	buf.set_color(Pal.VERMILION)
	buf.cylinder(at(0.0, tall * 0.5 + 0.05, 0.0), radius, tall - 1.3, 8, _L, false)
	buf.set_color(Pal.GOLD)
	buf.frustum(at(0.0, tall - 0.43, 0.0), radius * 1.04, radius * 1.4, 0.36, 6, _L, false)
	buf.set_color(Pal.DEEP_RED)
	buf.box(at(0.0, tall - 0.125, 0.0), Vector3(radius * 2.7, 0.25, radius * 2.7), _L)
	return buf.to_mesh()


## Round paper lantern hanging from its origin (about 1.15 m from hook to tassel). The
## skin is glowing white: the MultiMesh tints it.
static func lantern_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_glow(Color.WHITE, 5)
	# (open at both ends: a glowing skin is one flat tone, inside and out)
	buf.lathe(at(0.0, -0.6, 0.0), PackedVector2Array([Vector2(0.2, -0.4), Vector2(0.48, -0.17), Vector2(0.48, 0.17), Vector2(0.2, 0.4)]),
			6, _L, false, 15.0, false)
	buf.set_color(Pal.GOLD)
	buf.frustum(at(0.0, -0.13, 0.0), 0.21, 0.13, 0.14, 4, _L, false)
	buf.quad(Vector3(-0.07, -1.0, 0.0), Vector3(0.07, -1.0, 0.0), Vector3(0.05, -1.14, 0.0), Vector3(-0.05, -1.14, 0.0))
	return buf.to_mesh()


## Stone lantern with glowing panes, origin on the ground; 3.3 m tall.
static func stone_lantern_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.frustum(at(0.0, 0.2, 0.0, 45.0), 0.8, 0.62, 0.4, 4, _L, false)
	buf.cylinder(at(0.0, 1.05, 0.0), 0.2, 1.3, 5, _L, false)
	buf.frustum(at(0.0, 1.82, 0.0, 45.0), 0.3, 0.7, 0.26, 4, _L, false)
	buf.box(at(0.0, 2.3, 0.0), Vector3(0.74, 0.72, 0.74), _L)
	buf.set_glow(Pal.PAPER_GLOW, 5)
	for k in 4:
		var face := at(0.0, 2.3, 0.0, 90.0 * k)
		buf.quad(face * Vector3(-0.22, -0.24, 0.38), face * Vector3(0.22, -0.24, 0.38), face * Vector3(0.22, 0.24, 0.38), face * Vector3(-0.22, 0.24, 0.38), _L, _L, _L, _L)
	buf.set_color(Pal.STONE)
	buf.lathe(at(0.0, 2.66, 0.0, 30.0), PackedVector2Array([Vector2(0.82, 0.0), Vector2(0.96, 0.15), Vector2(0.5, 0.3), Vector2(0.0, 0.66)]), 6, _L, true, 40.0, false)
	return buf.to_mesh()


## Banyan: a thick trunk with roots hanging from its boughs, a wide flat crown in three
## greens, red lanterns in the branches. Origin on the ground; about 10 m tall, 14 wide.
static func banyan_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.WOOD)
	buf.frustum(at(0.0, 2.7, 0.0), 1.15, 0.65, 5.4, 7, _L, false)
	for k in 3:
		var a := TAU * k / 3.0 + 0.4
		buf.frustum(Transform3D(Basis(Vector3(sin(a), 0.0, -cos(a)), 0.5), Vector3(cos(a) * 1.25, 1.0, sin(a) * 1.25)), 0.5, 0.26, 2.3, 4, _L, false)
	# hanging roots
	buf.set_color(Pal.WOOD_DARK)
	for k in 4:
		var a := TAU * k / 4.0 + 1.1
		var rr := 3.0 + 0.9 * (k % 2)
		var x := cos(a) * rr
		var z := sin(a) * rr
		buf.quad(Vector3(x - 0.07, 0.0, z), Vector3(x + 0.07, 0.0, z), Vector3(x + 0.07, 5.4, z), Vector3(x - 0.07, 5.4, z))
	var crowns: Array = [[Vector3(0.0, 7.6, 0.0), 4.7, Pal.FOLIAGE], [Vector3(3.7, 6.6, 1.6), 3.6, Pal.FOLIAGE_DARK],
			[Vector3(-3.5, 6.7, -1.2), 3.8, Pal.FOLIAGE_DARK], [Vector3(0.6, 8.8, -2.2), 3.0, Pal.FOLIAGE_LIGHT]]
	for i in crowns.size():
		var c: Array = crowns[i]
		buf.set_color(c[2])
		buf.sphere(Transform3D(Basis(Vector3.UP, 0.7 * i) * Basis.from_scale(Vector3(1.0, 0.56, 1.0)), c[0]), c[1], 3, 7)
	# lanterns in the branches
	for k in 4:
		var a := TAU * k / 4.0 + 0.2
		var rr := 3.9 + 1.2 * (k % 2)
		var p := Vector3(cos(a) * rr, 4.5 + 0.3 * (k % 3), sin(a) * rr)
		buf.set_glow(Pal.LANTERN_RED if k % 2 == 0 else Pal.LANTERN_ORANGE, 5)
		buf.lathe(Transform3D(Basis.IDENTITY, p), PackedVector2Array([Vector2(0.0, -0.4), Vector2(0.4, 0.0), Vector2(0.0, 0.4)]), 4, _L)
	return buf.to_mesh()


## One bay of a stone balustrade, `length` metres along +X from its origin (the foot of
## its post): a post with a cap, a rail and a panel.
static func balustrade_mesh(length: float = 4.0) -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.box(at(0.0, 0.62, 0.0), Vector3(0.44, 1.24, 0.44), _L)
	buf.lathe(at(0.0, 1.24, 0.0, 45.0), PackedVector2Array([Vector2(0.3, 0.0), Vector2(0.0, 0.36)]), 4, _L, true, 40.0, false)
	var x0 := 0.22
	var x1 := length - 0.22
	buf.quad(Vector3(x0, 1.08, -0.12), Vector3(x1, 1.08, -0.12), Vector3(x1, 1.08, 0.12), Vector3(x0, 1.08, 0.12), _L, 0.0, _L, 0.0)
	for sz: float in [-1.0, 1.0]:
		buf.quad(Vector3(x0, 0.92, sz * 0.12), Vector3(x1, 0.92, sz * 0.12), Vector3(x1, 1.08, sz * 0.12), Vector3(x0, 1.08, sz * 0.12), _E, 0.0, 0.0, 0.0)
	buf.set_color(Pal.CONCRETE)
	buf.quad(Vector3(0.22, 0.12, 0.0), Vector3(length - 0.22, 0.12, 0.0), Vector3(length - 0.22, 0.92, 0.0), Vector3(0.22, 0.92, 0.0), _E, 0.0, 0.0, 0.0)
	return buf.to_mesh()


## Altar against a wall, its front towards +Z, origin on the floor under the middle of
## its back: a glowing shrine panel on the wall, a red table, an incense bowl and two
## offering lamps.
static func altar_mesh() -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.GOLD)
	buf.box(at(0.0, 3.3, 0.14), Vector3(3.6, 4.6, 0.24), _L)
	buf.set_glow(Pal.GOLD_GLOW, 2)
	buf.quad(Vector3(-1.5, 1.4, 0.28), Vector3(1.5, 1.4, 0.28), Vector3(1.5, 5.3, 0.28), Vector3(-1.5, 5.3, 0.28), _L, _L, _L, _L)
	buf.set_color(Pal.DEEP_RED)
	for sx: float in [-1.0, 1.0]:
		buf.quad(Vector3(sx * 0.62 - 0.08, 1.4, 0.3), Vector3(sx * 0.62 + 0.08, 1.4, 0.3), Vector3(sx * 0.62 + 0.08, 5.3, 0.3), Vector3(sx * 0.62 - 0.08, 5.3, 0.3))
	buf.quad(Vector3(-1.5, 4.2, 0.3), Vector3(1.5, 4.2, 0.3), Vector3(1.5, 4.36, 0.3), Vector3(-1.5, 4.36, 0.3))
	buf.box(at(0.0, 0.65, 1.3), Vector3(4.2, 1.3, 1.5), _L)
	buf.set_color(Pal.GOLD)
	buf.quad(Vector3(-2.1, 0.95, 2.06), Vector3(2.1, 0.95, 2.06), Vector3(2.1, 1.3, 2.06), Vector3(-2.1, 1.3, 2.06), _L, 0.0, 0.0, 0.0)
	buf.set_color(BRONZE)
	buf.lathe(at(0.0, 1.3, 1.3), PackedVector2Array([Vector2(0.22, 0.0), Vector2(0.55, 0.34), Vector2(0.5, 0.6)]), 6, _L, false, 40.0, false)
	buf.set_glow(Pal.LANTERN_ORANGE, 5)
	buf.lathe(at(0.0, 1.9, 1.3), PackedVector2Array([Vector2(0.44, 0.0), Vector2(0.0, 0.2)]), 6, 0.0, false, 40.0, false)
	for sx: float in [-1.0, 1.0]:
		buf.set_color(Pal.GOLD)
		buf.frustum(at(sx * 1.5, 1.6, 1.3), 0.2, 0.08, 0.6, 4, _L, false)
		buf.set_glow(Pal.PAPER_GLOW, 6)
		buf.lathe(at(sx * 1.5, 2.16, 1.3), PackedVector2Array([Vector2(0.0, -0.26), Vector2(0.24, 0.0), Vector2(0.0, 0.3)]), 4, _L)
	return buf.to_mesh()


## Round window of a wall, origin at its middle on the wall face, looking along +Z: a
## gold ring, a lit pane and a dark lattice. radius is that of the pane.
static func window_mesh(radius: float = 1.05) -> ArrayMesh:
	var buf := ToonBuf.new()
	var n := 8
	var pane := PackedVector3Array()
	for k in n:
		var a := TAU * k / n
		var a1 := TAU * (k + 1) / n
		var p0 := Vector3(cos(a), sin(a), 0.0)
		var p1 := Vector3(cos(a1), sin(a1), 0.0)
		pane.append(p0 * radius + Vector3(0, 0, 0.05))
		buf.set_color(Pal.GOLD)
		buf.quad(p0 * radius + Vector3(0, 0, 0.07), p1 * radius + Vector3(0, 0, 0.07), p1 * radius * 1.24 + Vector3(0, 0, 0.07),
				p0 * radius * 1.24 + Vector3(0, 0, 0.07), _L, 0.0, _E, 0.0)
	buf.set_glow(Pal.WINDOW_WARM, 2)
	buf.poly(pane, 0.0)
	buf.set_color(Pal.WOOD_DARK)
	var b := radius * 0.07
	var d := radius * 0.93
	buf.quad(Vector3(-b, -d, 0.08), Vector3(b, -d, 0.08), Vector3(b, d, 0.08), Vector3(-b, d, 0.08))
	buf.quad(Vector3(-d, -b, 0.08), Vector3(d, -b, 0.08), Vector3(d, b, 0.08), Vector3(-d, b, 0.08))
	return buf.to_mesh()


## Lantern post: a red mast `tall` metres high on a stone foot with a gold tip and an
## arm of `arm` metres along +X at its top (a lantern hangs from the end of the arm, at
## (arm, tall - 0.2, 0)). Origin on the ground.
static func post_mesh(tall: float = 5.0, arm: float = 1.1) -> ArrayMesh:
	var buf := ToonBuf.new()
	buf.set_color(Pal.STONE)
	buf.box(at(0.0, 0.3, 0.0), Vector3(0.6, 0.6, 0.6), _L)
	buf.set_color(Pal.VERMILION)
	buf.cylinder(at(0.0, tall * 0.5 + 0.3, 0.0), 0.13, tall - 0.6, 5, _L, false)
	buf.box(at(arm * 0.5, tall - 0.12, 0.0), Vector3(arm + 0.2, 0.14, 0.14), _L)
	buf.set_color(Pal.GOLD)
	buf.lathe(at(0.0, tall, 0.0), PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.2, 0.22), Vector2(0.0, 0.6)]), 4, _L)
	return buf.to_mesh()
