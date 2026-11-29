class_name ToonBuf
extends WireBuf
## WireBuf with a current colour: the triangle buffer of the cel-shaded ("toon") things
## of a level. Everything WireBuf has works as before (tri, quad, poly, ribbon, box,
## append_mesh, to_mesh, to_node ...), and every triangle added also carries the fill
## colour that was current when it was added, packed into UV2.y. One buffer, one
## surface and one LevelMat.toon() material therefore draw a whole many-coloured object.
##
##   var buf := ToonBuf.new()
##   buf.set_color(LevelMat.Taipei.VERMILION)
##   buf.cylinder(Transform3D(Basis.IDENTITY, Vector3(0, 3, 0)), 0.4, 6.0)     # a column
##   buf.set_glow(LevelMat.Taipei.LANTERN_RED, 4)
##   buf.lathe(Transform3D(Basis.IDENTITY, Vector3(0, 7, 0)), lantern_profile, 8)
##   add_child(buf.to_node("Gate", LevelMat.toon()))
##
## Colours are display colours: Color("#c8323c") comes out as #c8323c on screen (the
## shader undoes the tonemapper), as long as its brightest channel is at most
## LevelMat.TOON_MAX (0.80): a brighter fill is dimmed to that, or it would bloom. A
## fill is drawn in three flat tones by how its face is turned to the light; an emissive
## fill (set_glow) is one tone and glows. Faces in pure Color.WHITE take the tint of
## their instance when the mesh is drawn through LevelMat.toon_multimesh().
##
## Solids (prism, cylinder, cone, frustum, sphere, lathe, tube) are closed and centred
## on the origin of the transform they are given, with +Y as their axis (prism: outline
## in XY, extruded along Z; tube: along its points), like the Wire kit's primitives.
## Their `edge` argument is the code of the hard edges (rims, corners sharper than the
## crease angle), written on both triangles that share the edge. Smooth edges get a
## SOFT code instead: the toon shaders ink those only where they are on the silhouette,
## so a column has its two rims and an outline, not a line on every facet. `edge` 0
## gives a solid with no ink at all; `facets` = true inks every facet edge.
##
## Edge codes (WireBuf): 0 none, LINE (1) shared line, EDGE (2) open border, BOLD (3),
## + DETAIL (4) fades with distance. A ToonBuf mesh also renders with the wire
## materials (they ignore the colour and draw no soft edges).

const _EPS := 1.0e-5

## Fill of the triangles added from now on. Assigning it (or calling set_color /
## set_glow) makes the triangles carry it; a new buffer starts on the material's own
## fill_color (see use_fill()).
var color: Color = Color.WHITE:
	set(value):
		color = value
		_packed = pack(color, level)

## Emission level of the triangles added from now on: 0 = ordinary banded fill,
## 1 (dim glowing paint) .. 7 (neon).
var level: int = 0:
	set(value):
		level = clampi(value, 0, 7)
		_packed = pack(color, level)

var _packed: float = 0.0


# ---------------------------------------------------------------------------
# colour
# ---------------------------------------------------------------------------

## Triangles added from now on are an ordinary cel fill of colour `c` (three flat tones
## by the light). Returns the buffer, so calls chain.
func set_color(c: Color) -> ToonBuf:
	level = 0
	color = c
	return self


## Triangles added from now on are emissive: one unbanded tone of colour `c` that the
## glow picks up. glow_level 1-2: glowing paint with no halo (road lines, lit windows),
## 3-5: a soft halo (lantern skins, shop light), 6-7: neon (thin tubes; a large face
## turns pale at these levels).
func set_glow(c: Color, glow_level: int = 4) -> ToonBuf:
	level = clampi(glow_level, 1, 7)
	color = c
	return self


## Triangles added from now on carry no colour of their own: they take the material's
## fill_color (white unless LevelMat.toon() was given another). The state of a new buffer.
func use_fill() -> ToonBuf:
	_packed = 0.0
	return self


## The UV2.y value of a fill: 1 + level * 2097152 + r * 16384 + g * 128 + b with 7-bit
## channels, a whole number of at most 2^24 (exact in a 32-bit float). 0 is reserved
## for "the material's fill_color".
static func pack(c: Color, glow_level: int = 0) -> float:
	var r := clampi(roundi(c.r * 127.0), 0, 127)
	var g := clampi(roundi(c.g * 127.0), 0, 127)
	var b := clampi(roundi(c.b * 127.0), 0, 127)
	return float(1 + clampi(glow_level, 0, 7) * 2097152 + r * 16384 + g * 128 + b)


## The colour of a packed value (as the shader will read it: 7 bits a channel).
## Color(0, 0, 0, 0) for 0, "the material's fill_color".
static func unpack(packed: float) -> Color:
	var p := roundi(packed) - 1
	if p < 0:
		return Color(0, 0, 0, 0)
	return Color(((p >> 14) & 127) / 127.0, ((p >> 7) & 127) / 127.0, (p & 127) / 127.0, 1.0)


## The emission level (0..7) of a packed value; 0 for "the material's fill_color".
static func unpack_level(packed: float) -> int:
	var p := roundi(packed) - 1
	return 0 if p < 0 else (p >> 21) & 7


## Edge code of a smooth edge whose two faces meet at `bend` radians (0 = flat, the
## surface bending away from the viewer: a convex edge). The toon shaders ink it only
## where it is on the silhouette; the wire shaders draw nothing. `edge` lends its
## DETAIL bit, and 0 means no ink at all. Write it on both triangles that share the edge.
static func soft(bend: float, edge: float = LINE) -> float:
	if edge <= 0.0 or bend < 0.009:
		return 0.0
	return clampf(bend / TAU, 0.002, 0.49) + (DETAIL if edge >= 3.5 else 0.0)


# ---------------------------------------------------------------------------
# triangles
# ---------------------------------------------------------------------------

## Triangle a, b, c with the edge codes of ab, bc and ca, in the current colour.
## (quad, poly, ribbon and box all come through here.)
func tri(a: Vector3, b: Vector3, c: Vector3, e_ab: float = 0.0, e_bc: float = 0.0, e_ca: float = 0.0) -> void:
	if (b - a).cross(c - a).length_squared() < 1.0e-12:
		return
	verts.append(a)
	verts.append(b)
	verts.append(c)
	colors.append(Color(1, 0, 0))
	colors.append(Color(0, 1, 0))
	colors.append(Color(0, 0, 1))
	# the shader wants the code of the edge opposite each vertex: bc, ca, ab
	var uv := Vector2(e_bc, e_ca)
	var uv2 := Vector2(e_ab, _packed)
	uvs.append(uv)
	uvs.append(uv)
	uvs.append(uv)
	uv2s.append(uv2)
	uv2s.append(uv2)
	uv2s.append(uv2)


## Appends a mesh of the Wire kit (Wire.box(), Wire.torus(), Wire.from_mesh() ...) or of
## a WireBuf, transformed by `xf`, in the current colour. (append_mesh() instead keeps
## the colours a ToonBuf mesh already has.)
func append_colored(mesh: Mesh, xf: Transform3D = Transform3D.IDENTITY) -> void:
	for si in mesh.get_surface_count():
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arr: Array = mesh.surface_get_arrays(si)
		if arr[Mesh.ARRAY_COLOR] == null or arr[Mesh.ARRAY_TEX_UV] == null or arr[Mesh.ARRAY_TEX_UV2] == null:
			continue
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for p in v:
			verts.append(xf * p)
		colors.append_array(arr[Mesh.ARRAY_COLOR] as PackedColorArray)
		uvs.append_array(arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)
		var src: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		for q in src:
			uv2s.append(Vector2(q.x, _packed))


## Flat quads in the XY plane of `xf` (x right, y up, facing +Z), in the current colour
## with no outline: the strokes a stroke font returns, a logo, a pictogram. `quads` is
## an Array of PackedVector2Array, four corners each, in order round the quad. Put
## `xf` a few centimetres in front of the board the strokes sit on.
func strokes(quads: Array, xf: Transform3D) -> void:
	for q: PackedVector2Array in quads:
		if q.size() < 4:
			continue
		quad(xf * Vector3(q[0].x, q[0].y, 0.0), xf * Vector3(q[1].x, q[1].y, 0.0),
				xf * Vector3(q[2].x, q[2].y, 0.0), xf * Vector3(q[3].x, q[3].y, 0.0))


## Lettering in the current colour (StrokeFont: Latin, digits, arrows and the signage
## characters; anything else is skipped like a space): the strokes of `text` as flat quads
## in the XY plane of `xf`, x to the right and y up, the baseline at y = 0 and the
## alignment point at the origin, with no outline. `height` is the cap height (and the em
## of a hanzi); `thickness` is the stroke width, by default StrokeFont.WEIGHT times the
## height (WEIGHT_HANZI where the text has no Latin letters or digits, about 0.085 for a
## mixed line). Returns the width of the text. Put it a few centimetres in front of the
## board it is written on, and pick the glow level by size: 6-7 for neon strokes, 2-3 for
## painted lettering.
func text(text_: String, xf: Transform3D, height: float, thickness: float = -1.0,
		align: int = StrokeFont.ALIGN_CENTER, tracking: float = 0.0) -> float:
	if thickness <= 0.0:
		thickness = height * default_weight(text_)
	strokes(StrokeFont.quads(text_, height, thickness, align, tracking), xf)
	return StrokeFont.measure(text_, height, tracking)


## The stroke width (as a share of the height) that suits `text_`: StrokeFont.WEIGHT for
## Latin, WEIGHT_HANZI for a text of signage characters only, 0.085 for a mix.
static func default_weight(text_: String) -> float:
	var latin := false
	var hanzi := false
	for ch in text_:
		if ch == " ":
			continue
		if ch.unicode_at(0) >= 0x2E80:
			hanzi = true
		else:
			latin = true
	if hanzi and latin:
		return 0.085
	return StrokeFont.WEIGHT_HANZI if hanzi else StrokeFont.WEIGHT


# ---------------------------------------------------------------------------
# solids
# ---------------------------------------------------------------------------

## Extrusion: the outline `profile` (XY plane of `xf`, convex or concave, no holes, either
## way round) pushed `depth` metres along Z, from -depth/2 to +depth/2, with both ends
## closed. Roof sections, awnings, kerbs, arches, wedges. The two outlines and every
## corner of at least `crease_deg` degrees get `edge`; gentler corners are smooth (a
## curved eave made of many short segments has no line on each of them).
func prism(xf: Transform3D, profile: PackedVector2Array, depth: float, edge: float = LINE, crease_deg: float = 30.0) -> void:
	var n := profile.size()
	if n < 3:
		return
	var zf := depth * 0.5
	var front := PackedVector3Array()
	var back := PackedVector3Array()
	front.resize(n)
	back.resize(n)
	var area := 0.0
	for i in n:
		front[i] = xf * Vector3(profile[i].x, profile[i].y, zf)
		back[i] = xf * Vector3(profile[i].x, profile[i].y, -zf)
		area += profile[i].cross(profile[(i + 1) % n])
	# the two ends
	var idx := Geometry2D.triangulate_polygon(profile)
	@warning_ignore("integer_division")
	for t in idx.size() / 3:
		var ia := idx[t * 3]
		var ib := idx[t * 3 + 1]
		var ic := idx[t * 3 + 2]
		var e_ab := edge if _adjacent(ia, ib, n) else 0.0
		var e_bc := edge if _adjacent(ib, ic, n) else 0.0
		var e_ca := edge if _adjacent(ic, ia, n) else 0.0
		tri(front[ia], front[ib], front[ic], e_ab, e_bc, e_ca)
		tri(back[ia], back[ib], back[ic], e_ab, e_bc, e_ca)
	# the corners: hard, smooth and convex (soft: silhouette only), or smooth and hollow
	var corner := PackedFloat32Array()
	corner.resize(n)
	var crease := deg_to_rad(crease_deg)
	var way := 1.0 if area >= 0.0 else -1.0
	for i in n:
		var d0 := profile[i] - profile[(i - 1 + n) % n]
		var d1 := profile[(i + 1) % n] - profile[i]
		var turn := d0.angle_to(d1) * way
		if absf(turn) >= crease:
			corner[i] = edge
		elif turn > 0.0:
			corner[i] = soft(turn, edge)
		else:
			corner[i] = 0.0
	for i in n:
		var j := (i + 1) % n
		quad(front[i], front[j], back[j], back[i], edge, corner[j], edge, corner[i])


## Upright cylinder: `radius`, `height` (from -height/2 to +height/2 along Y). The two
## rims get `edge`; the side is smooth (outline on the silhouette only) unless `facets`.
## caps = false leaves an open tube whose rims are open borders.
func cylinder(xf: Transform3D, radius: float, height: float, sides: int = 10, edge: float = LINE,
		caps: bool = true, facets: bool = false) -> void:
	lathe(xf, PackedVector2Array([Vector2(radius, -height * 0.5), Vector2(radius, height * 0.5)]),
			sides, edge, facets, 40.0, caps)


## Cone with its base (radius) at -height/2 and its tip at +height/2.
func cone(xf: Transform3D, radius: float, height: float, sides: int = 10, edge: float = LINE, facets: bool = false) -> void:
	lathe(xf, PackedVector2Array([Vector2(radius, -height * 0.5), Vector2(0.0, height * 0.5)]),
			sides, edge, facets, 40.0, true)


## Truncated cone: radius_bottom at -height/2, radius_top at +height/2 (either may be 0).
func frustum(xf: Transform3D, radius_bottom: float, radius_top: float, height: float, sides: int = 10,
		edge: float = LINE, caps: bool = true, facets: bool = false) -> void:
	lathe(xf, PackedVector2Array([Vector2(radius_bottom, -height * 0.5), Vector2(radius_top, height * 0.5)]),
			sides, edge, facets, 40.0, caps)


## Latitude / longitude ball. `rings` = bands from pole to pole, `segments` round the
## equator. Smooth all over: it is outlined on its silhouette only, unless `facets`
## (then every edge gets `edge`). Scale `xf` for an egg or a flattened crown.
func sphere(xf: Transform3D, radius: float, rings: int = 5, segments: int = 10, edge: float = LINE, facets: bool = false) -> void:
	rings = maxi(rings, 2)
	var profile := PackedVector2Array()
	for j in rings + 1:
		var lat := -PI * 0.5 + PI * j / rings
		profile.append(Vector2(0.0 if j == 0 or j == rings else cos(lat) * radius, sin(lat) * radius))
	lathe(xf, profile, segments, edge, facets, 0.0 if facets else 181.0, true)


## Solid of revolution: the outline `profile` (x = radius, y = height) turned about Y
## in `sides` steps. Lanterns, urns, tree crowns, domes, bollards, round roofs. Give the
## points from bottom to top (or top to bottom); an end that is not on the axis is
## closed with a flat disc when `caps` (otherwise left open, its rim an open border).
## Corners of the outline of at least `crease_deg` degrees become rings in `edge`;
## gentler ones stay smooth. The facets round the axis are smooth too (outlined on the
## silhouette only) unless `facets`.
func lathe(xf: Transform3D, profile: PackedVector2Array, sides: int = 10, edge: float = LINE,
		facets: bool = false, crease_deg: float = 40.0, caps: bool = true) -> void:
	sides = maxi(sides, 3)
	var pts := PackedVector2Array()
	for p in profile:
		var q := Vector2(p.x if p.x > _EPS else 0.0, p.y)
		if pts.is_empty() or pts[pts.size() - 1].distance_squared_to(q) > _EPS * _EPS:
			pts.append(q)
	if pts.size() < 2:
		return
	if caps:
		if pts[0].x > 0.0:
			pts.insert(0, Vector2(0.0, pts[0].y))
		if pts[pts.size() - 1].x > 0.0:
			pts.append(Vector2(0.0, pts[pts.size() - 1].y))
	var n := pts.size()
	# which way round the outline runs, closed along the axis: decides which bends are convex
	var area := pts[n - 1].x * pts[n - 1].y - pts[0].x * pts[0].y
	for k in n - 1:
		area += pts[k].cross(pts[k + 1])
	var way := 1.0 if area >= 0.0 else -1.0
	# a facet is flat between the two meridians: its slope is that of the outline with the
	# radius taken at the middle of the facet
	var apothem := cos(PI / sides)
	var dirs := PackedVector2Array()
	dirs.resize(n - 1)
	for k in n - 1:
		dirs[k] = Vector2((pts[k + 1].x - pts[k].x) * apothem, pts[k + 1].y - pts[k].y)
	# code of the ring at every outline point
	var ring := PackedFloat32Array()
	ring.resize(n)
	var crease := deg_to_rad(crease_deg)
	for k in n:
		if pts[k].x <= 0.0:
			ring[k] = 0.0
		elif k == 0 or k == n - 1:
			ring[k] = _border(edge)
		else:
			var turn := dirs[k - 1].angle_to(dirs[k]) * way
			if absf(turn) >= crease:
				ring[k] = edge
			elif turn > 0.0:
				ring[k] = soft(turn, edge)
			else:
				ring[k] = 0.0
	# code of the meridian edges of every band
	var step := TAU / sides
	var meridian := PackedFloat32Array()
	meridian.resize(n - 1)
	for k in n - 1:
		var along := dirs[k].y * dirs[k].y
		var total := along + dirs[k].x * dirs[k].x
		var bend := 0.0 if total <= 0.0 else acos(clampf((along * cos(step) + dirs[k].x * dirs[k].x) / total, -1.0, 1.0))
		meridian[k] = (edge if bend >= 0.009 else 0.0) if facets else soft(bend, edge)
	var cs := PackedFloat32Array()
	var sn := PackedFloat32Array()
	cs.resize(sides + 1)
	sn.resize(sides + 1)
	for j in sides + 1:
		cs[j] = cos(step * (j % sides))
		sn[j] = sin(step * (j % sides))
	for k in n - 1:
		var r0 := pts[k].x
		var r1 := pts[k + 1].x
		if r0 <= 0.0 and r1 <= 0.0:
			continue
		var y0 := pts[k].y
		var y1 := pts[k + 1].y
		var mer := meridian[k]
		for j in sides:
			if r0 <= 0.0:
				tri(xf * Vector3(0.0, y0, 0.0), xf * Vector3(cs[j + 1] * r1, y1, sn[j + 1] * r1), xf * Vector3(cs[j] * r1, y1, sn[j] * r1),
						mer, ring[k + 1], mer)
			elif r1 <= 0.0:
				tri(xf * Vector3(cs[j] * r0, y0, sn[j] * r0), xf * Vector3(cs[j + 1] * r0, y0, sn[j + 1] * r0), xf * Vector3(0.0, y1, 0.0),
						ring[k], mer, mer)
			else:
				quad(xf * Vector3(cs[j] * r0, y0, sn[j] * r0), xf * Vector3(cs[j + 1] * r0, y0, sn[j + 1] * r0),
						xf * Vector3(cs[j + 1] * r1, y1, sn[j + 1] * r1), xf * Vector3(cs[j] * r1, y1, sn[j] * r1),
						ring[k], mer, ring[k + 1], mer)


## Round tube of `radius` along the polyline `points` (world or buffer space: there is
## no transform), mitred at the bends, both ends closed with a flat cap; closed = true
## joins the last point to the first instead (a hoop, a wheel rim). Cables, railings,
## a dragon's body, tails. `edge` is the code of the two end rims; the length of the
## tube is smooth (outlined on the silhouette only), and with the default `edge` 0 the
## tube has no ink at all, which is right for thin cables.
func tube(points: PackedVector3Array, radius: float, sides: int = 6, edge: float = 0.0, closed: bool = false) -> void:
	sides = maxi(sides, 3)
	var pts := PackedVector3Array()
	for p in points:
		if pts.is_empty() or pts[pts.size() - 1].distance_squared_to(p) > 1.0e-10:
			pts.append(p)
	if closed and pts.size() > 2 and pts[0].distance_squared_to(pts[pts.size() - 1]) <= 1.0e-10:
		pts.resize(pts.size() - 1)
	var n := pts.size()
	if n < 2 or (closed and n < 3):
		return
	# a frame at every point, carried along without twisting; the ring of a bend lies in
	# the plane that halves it and is stretched so the tube keeps its radius
	var rings := PackedVector3Array()
	rings.resize(n * sides)
	var normals := PackedVector3Array()
	var tangents := PackedVector3Array()
	var bends := PackedVector3Array()          # direction of the bend, times (stretch - 1)
	normals.resize(n)
	tangents.resize(n)
	bends.resize(n)
	for i in n:
		var d_in := (pts[i] - pts[(i - 1 + n) % n]).normalized() if (closed or i > 0) else (pts[1] - pts[0]).normalized()
		var d_out := (pts[(i + 1) % n] - pts[i]).normalized() if (closed or i < n - 1) else d_in
		var t := d_in + d_out
		t = t.normalized() if t.length_squared() > 1.0e-8 else d_out
		tangents[i] = t
		var across := d_out - d_in
		var stretch := minf(1.0 / maxf(t.dot(d_out), 0.34), 3.0)
		bends[i] = across.normalized() * (stretch - 1.0) if across.length_squared() > 1.0e-10 else Vector3.ZERO
		var nrm: Vector3
		if i == 0:
			var ref := Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT
			nrm = ref - t * ref.dot(t)
		else:
			nrm = normals[i - 1] - t * normals[i - 1].dot(t)
			if nrm.length_squared() < 1.0e-8:
				nrm = t.cross(Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
		normals[i] = nrm.normalized()
	# a closed tube: spread the twist left over after the round trip along the loop
	var twist := 0.0
	if closed:
		var back := normals[n - 1] - tangents[0] * normals[n - 1].dot(tangents[0])
		if back.length_squared() > 1.0e-8:
			back = back.normalized()
			twist = atan2(normals[0].cross(back).dot(tangents[0]), normals[0].dot(back))
	var step := TAU / sides
	for i in n:
		var nrm := normals[i]
		var bin := tangents[i].cross(nrm)
		var offset := -twist * i / n
		var bend := bends[i]
		var bend_dir := bend.normalized() if bend != Vector3.ZERO else Vector3.ZERO
		var amount := bend.length()
		for j in sides:
			var a := step * j + offset
			var o := (nrm * cos(a) + bin * sin(a)) * radius
			rings[i * sides + j] = pts[i] + o + bend_dir * (o.dot(bend_dir) * amount)
	var mer := soft(step, edge)
	var segs := n if closed else n - 1
	for i in segs:
		var i2 := (i + 1) % n
		var e0 := edge if (not closed and i == 0) else 0.0
		var e1 := edge if (not closed and i2 == n - 1) else 0.0
		for j in sides:
			var j2 := (j + 1) % sides
			quad(rings[i * sides + j], rings[i * sides + j2], rings[i2 * sides + j2], rings[i2 * sides + j], e0, mer, e1, mer)
	if not closed:
		for end: int in [0, n - 1]:
			var base := end * sides
			for j in range(1, sides - 1):
				tri(rings[base], rings[base + j], rings[base + j + 1],
						edge if j == 1 else 0.0, edge, edge if j == sides - 2 else 0.0)


# ---------------------------------------------------------------------------
# internals
# ---------------------------------------------------------------------------

static func _adjacent(a: int, b: int, n: int) -> bool:
	var d := absi(a - b)
	return d == 1 or d == n - 1


# the code of an edge only one triangle draws: a plain line becomes an open border
static func _border(edge: float) -> float:
	var reach := fmod(edge, 4.0)
	return edge + 1.0 if reach > 0.5 and reach < 1.5 else edge
