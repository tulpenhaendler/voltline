class_name Scenery
extends Node3D
## Set pieces of Coilspire Circuit, all generated from the track and its feature marks:
##
##   Grid            grandstand and pit boxes beside the Grid Straight
##   CapacitorBanks  rows of giant capacitors inside and outside the Capacitor Curve
##   Pylons          transmission towers and wires along the AC Wave
##   Stator          the dynamo stator round the loop (its field visibly rotates)
##   Coilspire       the tower the road wraps: lattice core, coil windings that run
##                   parallel to the road, Tesla top-load with arcs, pulse rings
##   SparkGap        electrodes at lip and landing with lightning across the gap
##   Tunnel          ring tunnel round the Flux Corkscrew (twists against the road)
##   Island          circuit board over the Undercurrent; the road hangs beneath it
##   LiveWire        insulator strings and crackle under the bare road
##   Reactor         a tokamak the dive passes through, and hoops down the descent
##   Discharge       Tesla ball in the middle of the final hairpin
##   Relays          drifting relay satellites and a line of sea pylons, for depth
##
## Nothing here collides or affects the race; every position comes from the track, so
## a layout change moves the scenery with it. Repeated props are MultiMeshes.

const SEA := LevelSky.SEA_LEVEL

var track: TrackPath
var feat: Dictionary

var _rng := RandomNumberGenerator.new()
var _time: float = 0.0
var _pulse_rings: Array[Node3D] = []
var _pulse_base: float = 0.0
var _pulse_span: float = 1.0
var _spinners: Array = []                 # [Node3D, axis, rad per second]


func build(t: TrackPath, features: Dictionary) -> void:
	name = "Scenery"
	track = t
	feat = features
	_rng.seed = 0x51ED
	_grid()
	_floats()
	_capacitor_banks()
	_pylons()
	_stator()
	_coilspire()
	_spark_gap()
	_tunnel()
	_island()
	_live_wire()
	_reactor()
	_discharge()
	_relays()


func _process(delta: float) -> void:
	_time += delta
	# charge rings climbing the Coilspire
	for i in _pulse_rings.size():
		var k := fposmod(_time * 0.11 + float(i) / _pulse_rings.size(), 1.0)
		_pulse_rings[i].position.y = _pulse_base + _pulse_span * k
		var squeeze := 1.0 - 0.25 * k
		_pulse_rings[i].scale = Vector3(squeeze, 1.0, squeeze)
	for sp: Array in _spinners:
		(sp[0] as Node3D).rotate_object_local(sp[1], float(sp[2]) * delta)


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _group(group_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = group_name
	add_child(node)
	return node


func _add(parent: Node3D, buf: WireBuf, node_name: String, mat: Material) -> MeshInstance3D:
	var node := buf.to_node(node_name, mat)
	if node != null:
		parent.add_child(node)
	return node


static func _mat(color: Color, energy: float, fill_amount: float = 0.06, line_px: float = 1.5) -> ShaderMaterial:
	var mat := Wire.material(color, energy, Color(color.r * fill_amount, color.g * fill_amount, color.b * fill_amount + 0.012), line_px)
	mat.set_shader_parameter("far_dim", 0.75)
	return mat


# basis whose +Y points along `axis`
static func _align_y(axis: Vector3) -> Basis:
	var y := axis.normalized()
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	return Basis(x, y, x.cross(y))


# upright frame at s: origin on the centre line, y = world up, -z = horizontal heading
func _upright(s: float) -> Transform3D:
	var f := track.fwd_at(s)
	var flat := Vector3(f.x, 0.0, f.z).normalized()
	return Transform3D(Basis(flat.cross(Vector3.UP), Vector3.UP, -flat), track.pos_at(s))


# open lattice tube round a vertical axis: quads between rings, optional cross bracing
static func _lattice(buf: WireBuf, centre: Vector3, y0: float, y1: float, r0: float, r1: float,
		sides: int, levels: int, brace: bool = false) -> void:
	for lv in levels:
		var ya := lerpf(y0, y1, float(lv) / levels)
		var yb := lerpf(y0, y1, float(lv + 1) / levels)
		var ra := lerpf(r0, r1, float(lv) / levels)
		var rb := lerpf(r0, r1, float(lv + 1) / levels)
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var p00 := centre + Vector3(cos(a0) * ra, ya, sin(a0) * ra)
			var p01 := centre + Vector3(cos(a1) * ra, ya, sin(a1) * ra)
			var p10 := centre + Vector3(cos(a0) * rb, yb, sin(a0) * rb)
			var p11 := centre + Vector3(cos(a1) * rb, yb, sin(a1) * rb)
			var diag := (WireBuf.LINE + WireBuf.DETAIL) if (brace and (lv + i) % 2 == 0) else 0.0
			buf.quad(p00, p01, p11, p10, WireBuf.LINE, WireBuf.LINE, WireBuf.LINE, WireBuf.LINE, diag)


# ---------------------------------------------------------------------------
# 1. Grid Straight: grandstand and pit boxes
# ---------------------------------------------------------------------------

func _grid() -> void:
	var g := _group("Grid")
	var hw := track.half_width_at(0.0)
	var frame := track.frame_at(0.0)
	var stand := WireBuf.new()
	var roof := WireBuf.new()
	# grandstand on the right: stepped tiers along the straight, in the start frame
	# (x right, y up, z back)
	var tiers := 6
	var x0 := hw + 9.0
	for bay in 6:
		var z_a := 62.0 - bay * 20.0
		var z_b := z_a - 18.5
		for k in tiers:
			var xa := x0 + k * 2.6
			var ya := 0.6 + k * 1.5
			stand.box(frame * Transform3D(Basis.IDENTITY, Vector3(xa + 1.3, ya * 0.5 - 1.0, (z_a + z_b) * 0.5)),
					Vector3(2.6, ya + 2.0, absf(z_a - z_b)), WireBuf.LINE)
		# canopy
		var top := 0.6 + tiers * 1.5 + 4.0
		roof.quad(frame * Vector3(x0 - 2.0, top - 1.2, z_a), frame * Vector3(x0 + tiers * 2.6 + 1.0, top + 1.0, z_a),
				frame * Vector3(x0 + tiers * 2.6 + 1.0, top + 1.0, z_b), frame * Vector3(x0 - 2.0, top - 1.2, z_b),
				WireBuf.EDGE, WireBuf.EDGE, WireBuf.EDGE, WireBuf.EDGE)
		stand.box(frame * Transform3D(Basis.IDENTITY, Vector3(x0 + tiers * 2.6 + 0.6, top * 0.5, z_a - 0.4)), Vector3(0.5, top + 1.5, 0.5), WireBuf.LINE)
	_add(g, stand, "Grandstand", _mat(LevelMat.DECK, 1.3, 0.08))
	_add(g, roof, "Canopy", _mat(LevelMat.VIOLET, 1.5, 0.05))
	# pit boxes on the left: a row of garages with a control tower
	var pits := WireBuf.new()
	for k in 7:
		var zc := 58.0 - k * 15.0
		pits.box(frame * Transform3D(Basis.IDENTITY, Vector3(-(hw + 15.0), 0.9, zc)), Vector3(9.0, 3.8, 11.0), WireBuf.LINE)
	pits.box(frame * Transform3D(Basis.IDENTITY, Vector3(-(hw + 15.0), 9.0, -44.0)), Vector3(6.0, 20.0, 6.0), WireBuf.LINE)
	pits.box(frame * Transform3D(Basis.IDENTITY, Vector3(-(hw + 15.0), 20.5, -44.0)), Vector3(10.0, 3.0, 10.0), WireBuf.LINE)
	_add(g, pits, "Pits", _mat(LevelMat.STEEL, 1.3, 0.07))
	# antenna with a spinning dish on the control tower
	var pivot := Node3D.new()
	pivot.name = "DishPivot"
	pivot.transform = frame * Transform3D(Basis.IDENTITY, Vector3(-(hw + 15.0), 23.6, -44.0))
	g.add_child(pivot)
	var dish := Wire.instance(Wire.frustum(0.6, 3.2, 1.6, 8, false), _mat(LevelMat.WHITE, 1.6, 0.05))
	dish.name = "Dish"
	dish.transform = Transform3D(Basis(Vector3(1, 0, 0), 1.0), Vector3(0, 1.2, 0))
	pivot.add_child(dish)
	_spinners.append([pivot, Vector3.UP, 0.7])


# thruster pods under the road wherever it is the right way up: the circuit hangs in
# the sky on these
func _floats() -> void:
	var g := _group("Floats")
	var xforms: Array[Transform3D] = []
	var phases := PackedFloat32Array()
	var step := 42.0
	var count := int(floor(track.length / step))
	for k in count:
		var s := (k + 0.5) * step
		var f := track.frame_at(s)
		if not track.has_surface(s) or f.basis.y.y < 0.9:
			continue
		# not where another part of the lap passes close underneath
		if _floor_below(f.origin, 22.0, s) > f.origin.y - 16.0:
			continue
		f.origin -= f.basis.y * 3.6
		xforms.append(f)
		phases.append(k * 0.37)
	var pod := Wire.merged([
		[Wire.frustum(3.0, 1.4, 4.0, 6), Transform3D(Basis.IDENTITY, Vector3(0, 0, 0))],
		[Wire.frustum(0.6, 2.2, 2.4, 6, false), Transform3D(Basis.IDENTITY, Vector3(0, -3.2, 0))],
		[Wire.box(Vector3(14.0, 0.5, 1.2)), Transform3D(Basis.IDENTITY, Vector3(0, 2.2, 0))],
	])
	g.add_child(LevelMat.multimesh("Pods", pod,
			LevelMat.pulse(LevelMat.DECK, 1.7, 0.6, 0.45, false, Color(0.02, 0.012, 0.07), 1.4), xforms, phases))


# How high a prop standing near p may reach (world y) before it gets in the way of a
# part of the lap that passes overhead. Only road more than 10 m above p counts.
# Under an ordinary stretch (within `reach`) it has to stay 18 m below the road: the
# Flux Corkscrew carries hoops of 13 m radius. Under the upside-down Undercurrent the
# island spreads much wider (island_reach) but only hangs a few metres down.
# INF where the sky is clear.
func _headroom(p: Vector3, reach: float, island_reach: float = 46.0) -> float:
	var best := INF
	var r2 := reach * reach
	var i2 := island_reach * island_reach
	for i in range(0, track.count, 2):
		var q := track.pos[i]
		if q.y < p.y + 10.0:
			continue
		var dx := q.x - p.x
		var dz := q.z - p.z
		var d2 := dx * dx + dz * dz
		if track.up[i].y < -0.5:
			if d2 < i2:
				best = minf(best, q.y - 9.0)
		elif d2 < r2:
			best = minf(best, q.y - 18.0)
	return best


# Highest road within `reach` metres (horizontally) of p that is below p.y - 2 and
# belongs to another part of the lap. -INF if there is none.
func _floor_below(p: Vector3, reach: float, s_own: float) -> float:
	var best := -INF
	var r2 := reach * reach
	for i in range(0, track.count, 2):
		var q := track.pos[i]
		if q.y > p.y - 2.0 or q.y <= best:
			continue
		var dx := q.x - p.x
		var dz := q.z - p.z
		if dx * dx + dz * dz > r2:
			continue
		if absf(track.s_diff(i * track.ds, s_own)) < 60.0:
			continue
		best = q.y
	return best


# horizontal distance from p to the nearest road that is not more than `band` metres
# above or below it
func _road_distance(p: Vector3, band: float = 30.0) -> float:
	var best := INF
	for i in range(0, track.count, 2):
		var q := track.pos[i]
		if absf(q.y - p.y) > band:
			continue
		var dx := q.x - p.x
		var dz := q.z - p.z
		best = minf(best, dx * dx + dz * dz)
	return sqrt(best)


# ---------------------------------------------------------------------------
# 2. Capacitor Curve: capacitor banks
# ---------------------------------------------------------------------------

func _capacitor_banks() -> void:
	var g := _group("CapacitorBanks")
	var s_in: float = feat["cap_in"]
	var s_out: float = feat["cap_out"]
	var radius: float = CoilspireLayout.P["cap_radius"]
	# the curve turns right, so its centre lies `radius` to the right of the road
	var mid := (s_in + s_out) * 0.5
	var centre := track.pos_at(mid) + track.right_at(mid).slide(Vector3.UP).normalized() * radius
	centre.y = track.pos_at(mid).y
	var hw := track.half_width_at(mid)

	# unit capacitor: can with a crimped shoulder, vent cap and two terminals (1 x 1 x 1)
	var can := Wire.merged([
		[Wire.cylinder(1.0, 0.8, 12, false), Transform3D(Basis.IDENTITY, Vector3(0, 0.4, 0))],
		[Wire.frustum(1.0, 0.86, 0.06, 12, false), Transform3D(Basis.IDENTITY, Vector3(0, 0.83, 0))],
		[Wire.cylinder(0.94, 0.12, 12), Transform3D(Basis.IDENTITY, Vector3(0, 0.92, 0))],
		[Wire.cylinder(0.14, 0.07, 6), Transform3D(Basis.IDENTITY, Vector3(0.42, 1.0, 0))],
		[Wire.cylinder(0.14, 0.07, 6), Transform3D(Basis.IDENTITY, Vector3(-0.42, 1.0, 0))],
	])
	var halo := Wire.torus(1.12, 0.035, 14, 3)
	var pad_mesh := Wire.cylinder(1.0, 1.0, 6)
	var cans: Array[Transform3D] = []
	var halos: Array[Transform3D] = []
	var pads: Array[Transform3D] = []
	var phases := PackedFloat32Array()
	var bus := WireBuf.new()
	var base_y := centre.y - 9.0
	# outside of the curve: two staggered rows that follow the sweep
	var sweep := deg_to_rad(float(CoilspireLayout.P["cap_angle"]))
	var a_start := atan2(track.pos_at(s_in).z - centre.z, track.pos_at(s_in).x - centre.x)
	var dir := signf(wrapf(atan2(track.pos_at(s_in + 20.0).z - centre.z, track.pos_at(s_in + 20.0).x - centre.x) - a_start, -PI, PI))
	for row in 2:
		var r := radius + hw + 9.5 + row * 15.0
		var count := 10 + row
		var prev := Vector3.ZERO
		for k in count:
			var a := a_start + dir * sweep * (k + 0.5 * row + 0.25) / (count - 0.5)
			var rad := 5.0 + 1.6 * row + _rng.randf_range(-0.6, 0.6)
			var height := 22.0 + 12.0 * row + _rng.randf_range(-4.0, 5.0)
			var p := Vector3(centre.x + cos(a) * r, base_y, centre.z + sin(a) * r)
			# stay well under whatever part of the lap passes overhead here
			height = minf(height, _headroom(Vector3(p.x, centre.y, p.z), rad + 22.0) - base_y)
			if height < 12.0 or _road_distance(p) < rad + 12.0:
				prev = Vector3.ZERO
				continue
			cans.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(rad, height, rad)), p))
			halos.append(Transform3D(Basis.from_scale(Vector3(rad, rad, rad)), p + Vector3(0, height * 0.93, 0)))
			pads.append(Transform3D(Basis.from_scale(Vector3(rad + 2.2, 1.6, rad + 2.2)), p - Vector3(0, 0.8, 0)))
			phases.append((k + row * 0.5) * 0.11)
			if prev != Vector3.ZERO:
				var side := (p - prev).normalized().cross(Vector3.UP) * 0.8
				bus.quad(prev - side + Vector3(0, -0.4, 0), prev + side + Vector3(0, -0.4, 0), p + side + Vector3(0, -0.4, 0), p - side + Vector3(0, -0.4, 0),
						0.0, WireBuf.EDGE, 0.0, WireBuf.EDGE)
			prev = p
	# inside of the curve: a hexagonal cluster of tall ones
	for k in 7:
		var off := Vector3.ZERO
		if k > 0:
			var a := TAU * k / 6.0
			off = Vector3(cos(a), 0, sin(a)) * 15.5
		var rad := 6.2 if k == 0 else 5.2
		var height := 46.0 if k == 0 else 30.0 + _rng.randf_range(-3.0, 4.0)
		var p := Vector3(centre.x, base_y, centre.z) + off
		height = minf(height, _headroom(Vector3(p.x, centre.y, p.z), rad + 22.0) - base_y)
		if height < 12.0 or _road_distance(p) < rad + 12.0:
			continue
		cans.append(Transform3D(Basis.from_scale(Vector3(rad, height, rad)), p))
		halos.append(Transform3D(Basis.from_scale(Vector3(rad, rad, rad)), p + Vector3(0, height * 0.93, 0)))
		pads.append(Transform3D(Basis.from_scale(Vector3(rad + 2.2, 1.6, rad + 2.2)), p - Vector3(0, 0.8, 0)))
		phases.append(k * 0.14)
	var can_mat := _mat(LevelMat.STEEL, 1.55, 0.07)
	g.add_child(LevelMat.multimesh("Cans", can, can_mat, cans))
	g.add_child(LevelMat.multimesh("Halos", halo, LevelMat.pulse(Color("#9fe8ff"), 3.0, 0.5, 0.85, true, Color.BLACK, 1.8, 3.0), halos, phases))
	g.add_child(LevelMat.multimesh("Pads", pad_mesh, _mat(LevelMat.BOARD, 1.1, 0.05), pads))
	_add(g, bus, "BusBars", _mat(LevelMat.COPPER, 1.8, 0.12))


# ---------------------------------------------------------------------------
# 3. AC Wave: transmission towers
# ---------------------------------------------------------------------------

func _pylons() -> void:
	var g := _group("Pylons")
	var s0: float = feat["ac_1"]
	var s1: float = feat["ac_out"]
	# one tower: tapered lattice mast with three cross-arms and hanging insulators
	var buf := WireBuf.new()
	_lattice(buf, Vector3.ZERO, -16.0, 30.0, 3.4, 0.9, 4, 6, true)
	var arm_y: Array[float] = [16.0, 22.0, 28.0]
	var arm_w: Array[float] = [9.0, 7.5, 6.0]
	for k in 3:
		buf.box(Transform3D(Basis.IDENTITY, Vector3(0, arm_y[k], 0)), Vector3(arm_w[k] * 2.0, 0.5, 0.7), WireBuf.LINE)
		for side: float in [-1.0, 1.0]:
			buf.box(Transform3D(Basis.IDENTITY, Vector3(arm_w[k] * side, arm_y[k] - 1.2, 0)), Vector3(0.45, 2.0, 0.45), WireBuf.LINE)
	buf.append_mesh(Wire.frustum(4.6, 2.0, 3.0, 6), Transform3D(Basis.IDENTITY, Vector3(0, -17.5, 0)))
	var tower := buf.to_mesh()
	var xforms: Array[Transform3D] = []
	var stations := 6
	var wires := PackedVector3Array()
	for side: float in [-1.0, 1.0]:
		var prev_tips: Array[Vector3] = []
		for k in stations:
			var s := lerpf(s0 - 8.0, s1 + 8.0, float(k) / (stations - 1))
			var up_f := _upright(s)
			var offset := track.half_width_at(s) + 19.0
			var xf := Transform3D(up_f.basis, up_f.origin + up_f.basis.x * offset * side)
			if _headroom(xf.origin, 30.0) < xf.origin.y + 36.0 or _road_distance(xf.origin) < 16.0:
				prev_tips = []
				continue
			xforms.append(xf)
			var tips: Array[Vector3] = []
			for a in 3:
				for e: float in [-1.0, 1.0]:
					tips.append(xf * Vector3(arm_w[a] * e, arm_y[a] - 2.2, 0))
			if not prev_tips.is_empty():
				for w in tips.size():
					# sagging conductor between this tower and the previous one
					var pts := 9
					for q in pts:
						var u0 := float(q) / pts
						var u1 := float(q + 1) / pts
						wires.append(prev_tips[w].lerp(tips[w], u0) - Vector3(0, 4.0 * sin(PI * u0), 0))
						wires.append(prev_tips[w].lerp(tips[w], u1) - Vector3(0, 4.0 * sin(PI * u1), 0))
			prev_tips = tips
	g.add_child(LevelMat.multimesh("Towers", tower, _mat(LevelMat.STEEL, 1.5, 0.05), xforms))
	# wires: plain 1 px lines
	var mesh := ArrayMesh.new()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	colors.resize(wires.size())
	uv.resize(wires.size())
	uv2.resize(wires.size())
	for i in wires.size():
		colors[i] = Color(0, 0, 0)
		uv[i] = Vector2(1, 1)
		uv2[i] = Vector2(1, 0)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = wires
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var wire_node := Wire.instance(mesh, Wire.material(Color("#9fb8ff"), 1.5, Color.BLACK, 1.5, true))
	wire_node.name = "Wires"
	g.add_child(wire_node)


# ---------------------------------------------------------------------------
# 4. Loop Dynamo: stator
# ---------------------------------------------------------------------------

func _stator() -> void:
	var g := _group("Stator")
	var s_in: float = feat["loop_in"]
	var s_out: float = feat["loop_out"]
	var top := track.pos_at((s_in + s_out) * 0.5)
	var bottom := (track.pos_at(s_in) + track.pos_at(s_out)) * 0.5
	var centre := (top + bottom) * 0.5
	var axis := track.right_at(s_in - 6.0).slide(Vector3.UP).normalized()
	# stator frame: x = loop axis, y = up, z = back along the approach
	g.transform = Transform3D(Basis(axis, Vector3.UP, axis.cross(Vector3.UP)), centre)
	var loop_r: float = CoilspireLayout.P["loop_radius"]
	var shift: float = absf(float(CoilspireLayout.P["loop_shift"]))
	var hw := track.half_width_at(s_in)
	var half_len := shift * 0.5 + hw + 5.5          # the hoops clear the road's rails
	var ring_r := loop_r + 12.0
	# two hoops, one on each side of the loop
	var hoops := WireBuf.new()
	var hoop := Wire.torus(ring_r, 1.7, 40, 6)
	var lay := Basis(Vector3(0, 0, 1), PI * 0.5)     # torus axis y -> x
	for side: float in [-1.0, 1.0]:
		hoops.append_mesh(hoop, Transform3D(lay, Vector3(half_len * side, 0, 0)))
	_add(g, hoops, "Hoops", _mat(LevelMat.STEEL, 1.7, 0.07))
	# pole pieces between the hoops, left out near the bottom where the road goes through
	var pole := Wire.box(Vector3(half_len * 2.0 - 1.0, 4.5, 6.0))
	var winding := Wire.merged([
		[Wire.box(Vector3(half_len * 1.25, 6.4, 8.4)), Transform3D.IDENTITY],
		[Wire.box(Vector3(half_len * 1.05, 7.6, 9.6)), Transform3D.IDENTITY],
	])
	var poles: Array[Transform3D] = []
	var phases := PackedFloat32Array()
	var slots := 12
	for k in slots:
		var phi := TAU * k / slots                     # 0 = top
		var from_top := absf(wrapf(phi, -PI, PI))
		if from_top > deg_to_rad(100.0):
			continue
		var rot := Basis(Vector3(1, 0, 0), phi)
		poles.append(Transform3D(rot, rot * Vector3(0, ring_r, 0)))
		phases.append(float(k) / slots * 2.0)           # two pole pairs: the field goes round twice
	g.add_child(LevelMat.multimesh("Poles", pole, _mat(LevelMat.STEEL, 1.5, 0.08), poles))
	g.add_child(LevelMat.multimesh("Windings", winding,
			LevelMat.pulse(LevelMat.COPPER, 2.6, 0.7, 0.8, false, Color(0.05, 0.016, 0.0), 1.6, 2.5), poles, phases))
	# spokes that hold the two hoops together under the loop
	var ties := WireBuf.new()
	for phi_deg: float in [150.0, 180.0, 210.0]:
		var rot := Basis(Vector3(1, 0, 0), deg_to_rad(phi_deg))
		ties.box(Transform3D(rot, rot * Vector3(0, ring_r, 0)), Vector3(half_len * 2.0, 1.2, 1.2), WireBuf.LINE)
	_add(g, ties, "Ties", _mat(LevelMat.STEEL, 1.4, 0.07))


# ---------------------------------------------------------------------------
# 5. Coilspire
# ---------------------------------------------------------------------------

## World position of the tower axis at sea level, and the road's wrap radius.
func coilspire_axis() -> Vector3:
	var w0: float = feat["wrap_in"]
	var w1: float = feat["wrap_out"]
	var radius: float = CoilspireLayout.P["coil_radius"]
	var sum := Vector3.ZERO
	var n := 24
	for k in n:
		var s := lerpf(w0 + 12.0, w1 - 12.0, float(k) / (n - 1))
		var out := track.up_at(s).slide(Vector3.UP).normalized()
		sum += track.pos_at(s) - out * radius
	sum /= n
	return Vector3(sum.x, SEA, sum.z)


func _coilspire() -> void:
	var g := _group("Coilspire")
	var axis := coilspire_axis()
	g.position = Vector3(axis.x, 0.0, axis.z)
	var w0: float = feat["wrap_in"]
	var w1: float = feat["wrap_out"]
	var road_r: float = CoilspireLayout.P["coil_radius"]
	var y_low := track.pos_at(w0).y
	var y_high := track.pos_at(w1).y
	var core_r := road_r - 9.0
	var top_y := y_high + 112.0

	# core: braced lattice shaft, flaring into a foot that stands in the sea
	var core := WireBuf.new()
	_lattice(core, Vector3.ZERO, y_low - 60.0, top_y, core_r, core_r - 3.0, 16, 21, true)
	_lattice(core, Vector3.ZERO, SEA, y_low - 60.0, core_r + 22.0, core_r, 16, 6, true)
	_add(g, core, "Core", _mat(LevelMat.VIOLET, 1.25, 0.05))

	# coil windings: copper bands on the same helix as the road, so the road reads as
	# one more turn of the coil
	var a0 := atan2(track.pos_at(w0).z - axis.z, track.pos_at(w0).x - axis.x)
	var a_probe := atan2(track.pos_at(w0 + 10.0).z - axis.z, track.pos_at(w0 + 10.0).x - axis.x)
	var turn_dir := signf(wrapf(a_probe - a0, -PI, PI))
	var turns: float = CoilspireLayout.P["coil_turns"]
	var lead := (y_high - y_low) / turns                 # climb per turn
	var coil := WireBuf.new()
	var coil_r := road_r - 4.2
	var starts := 3
	var band := 1.5
	var seg_per_turn := 36
	var y_from := y_low - 42.0
	var y_to := top_y - 16.0
	for st in starts:
		# winding st passes through height y_low + lead * st / starts at angle a0
		var total_turns := (y_to - y_from) / lead
		var count := int(total_turns * seg_per_turn)
		var pts := PackedVector3Array()
		var sides := PackedVector3Array()
		for i in count + 1:
			var y := y_from + lead * float(i) / seg_per_turn
			var ang := a0 + turn_dir * TAU * ((y - y_low) / lead - float(st) / starts - 0.5 / starts)
			pts.append(Vector3(cos(ang) * coil_r, y, sin(ang) * coil_r))
			sides.append(Vector3(0, band, 0))
		coil.ribbon(pts, sides, WireBuf.EDGE, 0.0)
	_add(g, coil, "Windings", _mat(LevelMat.COPPER, 2.0, 0.14, 1.6))

	# brackets that carry the road off the core
	var bracket := Wire.merged([
		[Wire.box(Vector3(1.0, road_r - core_r - 0.6, 1.0)), Transform3D(Basis.IDENTITY, Vector3(0, -(road_r - core_r - 0.6) * 0.5 - 0.5, 0))],
		[Wire.box(Vector3(15.0, 0.7, 1.0)), Transform3D(Basis.IDENTITY, Vector3(0, -1.0, 0))],
	])
	var brackets: Array[Transform3D] = []
	var s := w0 + 6.0
	while s < w1 - 4.0:
		var f := track.frame_at(s)
		f.origin -= Vector3(axis.x, 0.0, axis.z)
		brackets.append(f)
		s += 9.5
	g.add_child(LevelMat.multimesh("Brackets", bracket, _mat(LevelMat.VIOLET, 1.5, 0.07), brackets))

	# top-load: Tesla torus, dome and spire
	var crown := WireBuf.new()
	crown.append_mesh(Wire.torus(core_r + 15.0, 9.0, 28, 8), Transform3D(Basis.IDENTITY, Vector3(0, top_y + 4.0, 0)))
	crown.append_mesh(Wire.sphere(core_r - 2.0, 8, 16), Transform3D(Basis.IDENTITY, Vector3(0, top_y + 12.0, 0)))
	crown.append_mesh(Wire.frustum(2.6, 0.2, 64.0, 6), Transform3D(Basis.IDENTITY, Vector3(0, top_y + 60.0, 0)))
	_add(g, crown, "Crown", _mat(Color("#bfe9ff"), 1.8, 0.05, 1.6))
	# corona: arcs from the torus out into the air
	var arcs := 7
	for k in arcs:
		var ang := TAU * k / arcs + 0.4
		var out := Vector3(cos(ang), 0, sin(ang))
		var from := out * (core_r + 23.0) + Vector3(0, top_y + 4.0 + _rng.randf_range(-3.0, 3.0), 0)
		var to := out.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5)) * (core_r + 62.0 + _rng.randf_range(0.0, 26.0)) \
				+ Vector3(0, top_y + _rng.randf_range(-44.0, 22.0), 0)
		var arc := LevelMat.arc_node(from, to, LevelMat.arc(Color(0.72, 0.6, 1.0), 2.8, 7.0, 9.0, float(k) * 1.7), 1.1, 20)
		arc.name = "Corona%d" % k
		g.add_child(arc)

	# charge rings that climb the windings (moved in _process)
	var ring_mesh := Wire.torus(coil_r + 1.6, 0.5, 32, 4)
	_pulse_base = y_from
	_pulse_span = y_to - y_from
	for k in 5:
		var ring := Wire.instance(ring_mesh, LevelMat.pulse(Color("#ffe2a8"), 1.9, 2.0, 0.4, true, Color.BLACK, 1.8))
		ring.name = "Charge%d" % k
		g.add_child(ring)
		_pulse_rings.append(ring)


# ---------------------------------------------------------------------------
# 6. Spark Gap
# ---------------------------------------------------------------------------

func _spark_gap() -> void:
	var g := _group("SparkGap")
	var masts := WireBuf.new()
	var balls := WireBuf.new()
	var ball := Wire.sphere(1.5, 5, 10)
	var index := 0
	for gap: Dictionary in track.gaps():
		var s0: float = gap["s0"]
		var s1: float = gap["s1"]
		var tips: Array[Vector3] = []                   # lip left, lip right, landing left, landing right
		for end in 2:
			var s := s0 - 3.5 if end == 0 else s1 + 3.5
			var f := track.frame_at(s)
			var hw := track.half_width_at(s)
			for side: float in [-1.0, 1.0]:
				# electrode mast: leans in over the road and towards the gap
				var foot := f * Vector3((hw + 2.6) * side, -1.0, 0.0)
				var lean := (f.basis * Vector3(-0.22 * side, 1.0, -0.3 if end == 0 else 0.3)).normalized()
				var tip := foot + lean * 12.5
				var basis := _align_y(lean)
				masts.append_mesh(Wire.frustum(1.3, 0.35, 12.0, 5), Transform3D(basis, foot + lean * 6.0))
				masts.append_mesh(Wire.frustum(2.2, 1.3, 1.6, 5), Transform3D(basis, foot - lean * 0.6))
				for k in 3:
					masts.append_mesh(Wire.cylinder(1.25 - 0.22 * k, 0.3, 8), Transform3D(basis, foot + lean * (3.0 + 2.6 * k)))
				balls.append_mesh(ball, Transform3D(basis, tip))
				tips.append(tip)
		# lightning: along both sides, across both ends, and low across the gap itself
		# [from, to, sideways throw, energy, ribbon half-width]
		var pairs: Array = [[tips[0], tips[2], 1.5, 3.0, 0.3], [tips[1], tips[3], 1.5, 3.0, 0.3],
				[tips[0], tips[1], 1.2, 3.0, 0.3], [tips[2], tips[3], 1.2, 3.0, 0.3]]
		var lip := track.frame_at(s0 - 0.3)
		var far := track.frame_at(s1 + 0.3)
		# the low ones pass right under a jumping kart and its camera: keep them finer
		for x: float in [-5.0, 0.5, 5.5]:
			pairs.append([lip * Vector3(x, -1.2, 0.0), far * Vector3(x * 0.8, -1.2, 0.0), 0.9, 2.2, 0.17])
		for pr: Array in pairs:
			var arc := LevelMat.arc_node(pr[0], pr[1],
					LevelMat.arc(Color(0.66, 0.62, 1.0), float(pr[3]), float(pr[2]), 13.0, index * 2.3), float(pr[4]), 18)
			arc.name = "Arc%d" % index
			g.add_child(arc)
			index += 1
	_add(g, masts, "Electrodes", _mat(LevelMat.STEEL, 1.6, 0.07))
	_add(g, balls, "Terminals", LevelMat.pulse(Color("#d9ccff"), 1.9, 6.0, 0.35, false, Color(0.05, 0.03, 0.1), 1.6))


# ---------------------------------------------------------------------------
# 7. Flux Corkscrew: ring tunnel
# ---------------------------------------------------------------------------

func _tunnel() -> void:
	var g := _group("Tunnel")
	var s0: float = feat["cork_in"]
	var s1: float = feat["cork_out"]
	var radius := 13.0
	# an octagonal hoop with four fins, so the eye can see which way round it sits
	var hoop_buf := WireBuf.new()
	hoop_buf.append_mesh(Wire.torus(radius, 0.6, 8, 4), Transform3D(Basis(Vector3(1, 0, 0), PI * 0.5), Vector3.ZERO))
	for k in 4:
		var rot := Basis(Vector3(0, 0, 1), TAU * k / 4.0)
		hoop_buf.box(Transform3D(rot, rot * Vector3(radius - 1.6, 0, 0)), Vector3(2.4, 0.7, 0.7), WireBuf.LINE)
	var hoop := hoop_buf.to_mesh()
	# the hoops keep to the world, not the road, and turn the other way: inside, the
	# whole tunnel seems to spin as the road rolls
	var base := _upright(s0 - 2.0).basis
	var step := 9.0
	var count := int(floor((s1 - s0) / step)) + 1
	var twist_per_ring := deg_to_rad(-15.0)
	var sets: Array = [[], []]
	var phase_sets: Array = [PackedFloat32Array(), PackedFloat32Array()]
	var spine_pts: Array = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	var spine_sides: Array = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	for k in count:
		var s := s0 + k * step
		var rot := base * Basis(Vector3(0, 0, 1), twist_per_ring * k)
		var xf := Transform3D(rot, track.pos_at(s))
		var which := k % 2
		var list: Array = sets[which]
		list.append(xf)
		var ph: PackedFloat32Array = phase_sets[which]
		ph.append(-float(k) / count * 3.0)
		phase_sets[which] = ph
	# four spiral stringers through the fins
	var sub := 3
	for i in (count - 1) * sub + 1:
		var u := float(i) / sub
		var s := s0 + u * step
		var rot := base * Basis(Vector3(0, 0, 1), twist_per_ring * u)
		for q in 4:
			var radial := rot * Basis(Vector3(0, 0, 1), TAU * q / 4.0) * Vector3(1, 0, 0)
			var pts: PackedVector3Array = spine_pts[q]
			var sides: PackedVector3Array = spine_sides[q]
			pts.append(track.pos_at(s) + radial * radius)
			sides.append(radial * 0.22)
			spine_pts[q] = pts
			spine_sides[q] = sides
	var spines := WireBuf.new()
	for q in 4:
		spines.ribbon(spine_pts[q], spine_sides[q], WireBuf.EDGE, 0.0)
	var colors: Array[Color] = [LevelMat.VIOLET, Color("#4fd8ff")]
	for which in 2:
		var xforms: Array[Transform3D] = []
		for xf: Transform3D in sets[which]:
			xforms.append(xf)
		g.add_child(LevelMat.multimesh("Hoops%d" % which, hoop,
				LevelMat.pulse(colors[which], 2.7, 1.1, 0.7, false, Color(0.03, 0.012, 0.07), 1.7, 2.0), xforms, phase_sets[which]))
	_add(g, spines, "Stringers", _mat(LevelMat.VIOLET, 1.5, 0.1))


# ---------------------------------------------------------------------------
# 8. Undercurrent: the circuit-board island
# ---------------------------------------------------------------------------

func _island() -> void:
	var g := _group("Island")
	var sweep0: float = float(feat["inv_in"]) + float(CoilspireLayout.P["under_in"])
	var sweep1: float = float(feat["inv_out"]) - float(CoilspireLayout.P["under_out"])
	var mid := (sweep0 + sweep1) * 0.5
	var radius: float = CoilspireLayout.P["under_radius"]
	var road_y := track.pos_at(mid).y
	# upside down the sweep is a right-hander in road terms: its centre is to the right
	var centre := track.pos_at(mid) + track.right_at(mid).slide(Vector3.UP).normalized() * radius
	centre.y = road_y
	g.position = centre
	var a0 := atan2(track.pos_at(sweep0).z - centre.z, track.pos_at(sweep0).x - centre.x)
	var a_mid := atan2(track.pos_at(mid).z - centre.z, track.pos_at(mid).x - centre.x)
	var dir := signf(wrapf(a_mid - a0, -PI, PI))
	var span := deg_to_rad(float(CoilspireLayout.P["under_angle"]))
	var margin := deg_to_rad(5.0)
	var a_from := a0 - dir * margin
	var a_span := (span + 2.0 * margin) * dir
	var r_in := 17.0
	var r_out := radius + 36.0
	var under_y := TrackMesher.DECK_DEPTH + 0.5          # board underside, above the hanging road's deck
	var thick := 3.6

	# board outline: an arc of PCB with a notched outer edge, like a card edge connector
	var outline := PackedVector2Array()
	var steps := 30
	for i in steps + 1:
		var a := a_from + a_span * float(i) / steps
		var notch := 0.0
		if i % 5 == 2 or i % 5 == 3:
			notch = -5.0
		if i > 11 and i < 15:
			notch = 9.0
		outline.append(Vector2(cos(a), sin(a)) * (r_out + notch))
	for i in steps + 1:
		var a := a_from + a_span * float(steps - i) / steps
		outline.append(Vector2(cos(a), sin(a)) * r_in)
	# prism() extrudes an XY outline along Z: stand it up so the outline lies in XZ
	var stand_up := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
	var board := Wire.instance(Wire.prism(outline, thick), _mat(LevelMat.BOARD, 1.35, 0.045, 1.6))
	board.name = "Board"
	board.transform = Transform3D(stand_up, Vector3(0, under_y + thick * 0.5, 0))
	g.add_child(board)

	# copper traces on both faces: arcs and radial jogs in the board's own polar grid
	var traces := WireBuf.new()
	var vias := WireBuf.new()
	for face in 2:
		var y := under_y - 0.06 if face == 0 else under_y + thick + 0.06
		var lanes := 13
		for lane in lanes:
			var r := lerpf(r_in + 3.0, r_out - 9.0, float(lane) / (lanes - 1))
			# keep the strip the road hangs from clear of clutter underneath
			if face == 0 and absf(r - radius) < 11.5:
				continue
			var u := _rng.randf_range(0.0, 0.2)
			while u < 0.96:
				var run := _rng.randf_range(0.08, 0.3)
				var u_end := minf(u + run, 0.985)
				var pts := PackedVector3Array()
				var sides := PackedVector3Array()
				var n := maxi(2, int((u_end - u) * 40.0))
				for i in n + 1:
					var a := a_from + a_span * lerpf(u, u_end, float(i) / n)
					var out := Vector3(cos(a), 0, sin(a))
					pts.append(out * r + Vector3(0, y, 0))
					sides.append(out * 0.45)
				# a jog to the next lane at the end of the run
				var a_end := a_from + a_span * u_end
				var out_end := Vector3(cos(a_end), 0, sin(a_end))
				var jog := _rng.randf_range(2.0, 4.2) * (1.0 if _rng.randf() < 0.5 else -1.0)
				pts.append(out_end * (r + jog) + Vector3(0, y, 0))
				sides.append(out_end.cross(Vector3.UP) * 0.45)
				traces.ribbon(pts, sides, WireBuf.EDGE, 0.0)
				var disc := PackedVector3Array()
				for q in 6:
					var b := TAU * q / 6.0
					disc.append(out_end * (r + jog) + Vector3(cos(b) * 1.1, y, sin(b) * 1.1))
				vias.poly(disc, WireBuf.EDGE)
				u = u_end + _rng.randf_range(0.03, 0.12)
	var trace_mat := _mat(Color("#7dffc4"), 1.5, 0.12, 1.4)
	trace_mat.set_shader_parameter("detail_fade_end", 400.0)
	_add(g, traces, "Traces", trace_mat)
	_add(g, vias, "Vias", _mat(LevelMat.POWER, 1.8, 0.2, 1.4))

	# components. Underneath they hang like a city for the upside-down driver; on top
	# they are what you see of the island from the rest of the lap.
	var chips := WireBuf.new()
	var caps: Array[Transform3D] = []
	var pins: Array[Transform3D] = []
	var can := Wire.cylinder(1.0, 1.0, 10)
	for face in 2:
		var sign_y := -1.0 if face == 0 else 1.0
		var y_face := under_y if face == 0 else under_y + thick
		var count := 15 if face == 0 else 11
		for k in count:
			var r := _rng.randf_range(r_in + 7.0, r_out - 9.0)
			if face == 0 and absf(r - radius) < 17.0:
				r = radius + (20.0 + _rng.randf_range(0.0, 9.0)) * (1.0 if _rng.randf() < 0.5 else -1.0)
			var a := a_from + a_span * _rng.randf_range(0.05, 0.95)
			var p := Vector3(cos(a) * r, y_face, sin(a) * r)
			var yaw := Basis(Vector3.UP, -a + (PI * 0.5 if _rng.randf() < 0.5 else 0.0))
			if _rng.randf() < 0.62:
				var size := Vector3(_rng.randf_range(6.0, 13.0), _rng.randf_range(1.6, 4.5) * (1.6 if face == 1 else 1.0), _rng.randf_range(5.0, 10.0))
				chips.box(Transform3D(yaw, p + Vector3(0, sign_y * size.y * 0.5, 0)), size, WireBuf.LINE)
				# legs along the two long sides
				var legs := int(size.x / 1.6)
				for q in legs:
					for e: float in [-1.0, 1.0]:
						pins.append(Transform3D(yaw * Basis.from_scale(Vector3(0.5, 0.9, 0.9)),
								p + yaw * Vector3(-size.x * 0.5 + 0.8 + q * 1.6, sign_y * 0.45, e * (size.z * 0.5 + 0.45))))
			else:
				var rad := _rng.randf_range(2.2, 4.0)
				var tall := _rng.randf_range(5.0, 12.0) * (1.5 if face == 1 else 0.7)
				caps.append(Transform3D(Basis.from_scale(Vector3(rad, tall, rad)), p + Vector3(0, sign_y * tall * 0.5, 0)))
	_add(g, chips, "Chips", _mat(Color("#8a9cff"), 1.5, 0.06))
	g.add_child(LevelMat.multimesh("Cans", can, _mat(LevelMat.STEEL, 1.5, 0.07), caps))
	g.add_child(LevelMat.multimesh("Legs", Wire.box(Vector3.ONE), _mat(Color("#c8d4ff"), 1.3, 0.1), pins))

	# runway studs on the underside along both sides of the road, chasing forwards
	var studs: Array[Transform3D] = []
	var stud_phase := PackedFloat32Array()
	var n_studs := 44
	for side: float in [-1.0, 1.0]:
		for k in n_studs:
			var u := float(k) / (n_studs - 1)
			var a := a_from + a_span * lerpf(0.03, 0.97, u)
			var r := radius + side * (track.half_width_at(mid) + 3.4)
			studs.append(Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * r, under_y - 0.35, sin(a) * r)))
			stud_phase.append(u * 6.0)
	g.add_child(LevelMat.multimesh("Runway", Wire.box(Vector3(0.6, 0.45, 1.6)),
			LevelMat.pulse(Color("#9fe8ff"), 2.8, 1.6, 0.9, false, Color(0.01, 0.03, 0.05), 1.5, 3.0), studs, stud_phase))

	# a tall mast on top with a slow beacon
	var mast := WireBuf.new()
	var a_mast := a_from + a_span * 0.5
	var foot := Vector3(cos(a_mast) * (r_in + 9.0), under_y + thick, sin(a_mast) * (r_in + 9.0))
	_lattice(mast, foot, 0.0, 34.0, 2.2, 0.5, 4, 5, true)
	_add(g, mast, "Mast", _mat(LevelMat.BOARD, 1.4, 0.05))
	var lamp := Wire.instance(Wire.sphere(1.6, 4, 8), LevelMat.pulse(Color("#ff4d6d"), 3.4, 0.5, 0.95, false, Color(0.08, 0.0, 0.01), 1.6, 4.0))
	lamp.name = "Beacon"
	lamp.position = foot + Vector3(0, 35.5, 0)
	g.add_child(lamp)


# ---------------------------------------------------------------------------
# 9. Live Wire
# ---------------------------------------------------------------------------

func _live_wire() -> void:
	var g := _group("LiveWire")
	var s0: float = track.marks["live_wire"]
	var s1: float = track.marks["reactor_ring"]
	# insulator strings under the bare road, each on a mast that drops out of sight
	var string := WireBuf.new()
	for k in 5:
		string.append_mesh(Wire.frustum(1.5, 0.8, 0.7, 8), Transform3D(Basis.IDENTITY, Vector3(0, -1.4 - k * 1.2, 0)))
	string.box(Transform3D(Basis.IDENTITY, Vector3(0, -24.0, 0)), Vector3(0.8, 34.0, 0.8), WireBuf.LINE)
	string.box(Transform3D(Basis.IDENTITY, Vector3(0, -9.0, 0)), Vector3(9.0, 0.6, 0.8), WireBuf.LINE)
	var xforms: Array[Transform3D] = []
	var feet: Array[Vector3] = []
	var s := s0 + 14.0
	while s < s1 - 8.0:
		var f := track.frame_at(s)
		f.origin -= f.basis.y * TrackMesher.DECK_DEPTH
		xforms.append(f)
		feet.append(f * Vector3(0, -2.6, 0))
		s += 22.0
	g.add_child(LevelMat.multimesh("Insulators", string.to_mesh(), _mat(Color("#9fb8ff"), 1.5, 0.07), xforms))
	# the wire is live: crackle between the insulators, under the deck
	for i in feet.size() - 1:
		var arc := LevelMat.arc_node(feet[i], feet[i + 1], LevelMat.arc(Color(1.0, 0.72, 0.4), 3.2, 1.1, 16.0, i * 3.1), 0.22, 14)
		(arc.material_override as ShaderMaterial).set_shader_parameter("duty", 0.45)
		arc.name = "Crackle%d" % i
		g.add_child(arc)


# ---------------------------------------------------------------------------
# 10. Reactor Ring
# ---------------------------------------------------------------------------

func _reactor() -> void:
	var g := _group("Reactor")
	var s_mid := (float(feat["sweep_out"]) + float(feat["kink_in"])) * 0.5
	var f := track.frame_at(s_mid)
	# reactor frame: y = along the road, so a torus lying in xz has the road through it
	var centre := f.origin + f.basis.y * 5.0
	var axis := -f.basis.z
	var frame := Transform3D(_align_y(axis), centre)
	var ring_r := 37.0
	var tube_r := 8.5
	var vessel := Wire.instance(Wire.torus(ring_r, tube_r, 36, 8), _mat(LevelMat.VIOLET, 1.4, 0.05))
	vessel.name = "Vessel"
	vessel.transform = frame
	g.add_child(vessel)
	var plasma := Wire.instance(Wire.torus(ring_r, 2.2, 48, 5), LevelMat.pulse(Color("#ff5ad1"), 3.0, 1.3, 0.5, true, Color.BLACK, 2.0, 1.5))
	plasma.name = "Plasma"
	plasma.transform = frame
	g.add_child(plasma)
	# field coils: square frames round the tube, lit one after another
	var coil_buf := WireBuf.new()
	var cr := tube_r + 2.6
	for q in 4:
		var rot := Basis(Vector3(0, 0, 1), TAU * q / 4.0)
		coil_buf.box(Transform3D(rot, rot * Vector3(cr, 0, 0)), Vector3(2.2, cr * 2.0 + 2.2, 3.2), WireBuf.LINE)
	var coil := coil_buf.to_mesh()
	var coils: Array[Transform3D] = []
	var phases := PackedFloat32Array()
	var n := 14
	for k in n:
		var a := TAU * k / n
		var out := Vector3(cos(a), 0, sin(a))
		# coil plane contains the reactor axis (y) and the radial direction
		var basis := Basis(out, Vector3.UP, out.cross(Vector3.UP))
		coils.append(frame * Transform3D(basis, out * ring_r))
		phases.append(float(k) / n * 2.0)
	g.add_child(LevelMat.multimesh("FieldCoils", coil,
			LevelMat.pulse(LevelMat.COPPER, 2.6, 0.9, 0.8, false, Color(0.05, 0.016, 0.0), 1.6, 2.5), coils, phases))

	# hoops down the dive: the pulse runs ahead of the driver
	var hoop_buf := WireBuf.new()
	hoop_buf.append_mesh(Wire.torus(13.5, 0.6, 12, 4), Transform3D(Basis(Vector3(1, 0, 0), PI * 0.5), Vector3.ZERO))
	for q in 3:
		var rot := Basis(Vector3(0, 0, 1), TAU * q / 3.0 + PI / 6.0)
		hoop_buf.box(Transform3D(rot, rot * Vector3(12.0, 0, 0)), Vector3(3.0, 0.6, 0.6), WireBuf.LINE)
	var hoops: Array[Transform3D] = []
	var hoop_phase := PackedFloat32Array()
	var s := float(track.marks["reactor_ring"]) + 14.0
	var s_end := float(feat["dive_out"]) + 2.0
	var idx := 0
	while s < s_end:
		if absf(s - s_mid) > 13.0:
			var hf := track.frame_at(s)
			hf.origin += hf.basis.y * 4.2
			hoops.append(hf)
			hoop_phase.append(-idx * 0.22)
		idx += 1
		s += 15.0
	g.add_child(LevelMat.multimesh("Hoops", hoop_buf.to_mesh(),
			LevelMat.pulse(Color("#ff4a2e"), 3.0, 1.8, 0.75, false, Color(0.06, 0.008, 0.0), 1.8, 2.0), hoops, hoop_phase))


# ---------------------------------------------------------------------------
# 11. Final Discharge
# ---------------------------------------------------------------------------

func _discharge() -> void:
	var g := _group("Discharge")
	var s_in: float = feat["hair_in"]
	var s_out: float = feat["hair_out"]
	var mid := (s_in + s_out) * 0.5
	var radius: float = CoilspireLayout.P["hair_radius"]
	# the hairpin turns left: its centre is `radius` to the left of the apex
	var centre := track.pos_at(mid) - track.right_at(mid).slide(Vector3.UP).normalized() * radius
	centre.y = track.pos_at(mid).y
	g.position = centre
	var hw := track.half_width_at(mid)
	var inner := radius - hw - 5.0
	var coil := WireBuf.new()
	_lattice(coil, Vector3.ZERO, -14.0, 20.0, 4.6, 3.0, 8, 5, true)
	coil.append_mesh(Wire.frustum(9.0, 4.6, 5.0, 8), Transform3D(Basis.IDENTITY, Vector3(0, -16.5, 0)))
	_add(g, coil, "Mast", _mat(LevelMat.VIOLET, 1.4, 0.06))
	var ball := Wire.instance(Wire.sphere(7.5, 8, 16), LevelMat.pulse(Color("#d9ccff"), 2.0, 3.0, 0.3, false, Color(0.05, 0.03, 0.1), 1.6))
	ball.name = "Terminal"
	ball.position = Vector3(0, 27.0, 0)
	g.add_child(ball)
	_spinners.append([ball, Vector3.UP, 0.35])
	# lightning rods round the inside of the corner, struck from the terminal
	var rods := WireBuf.new()
	var n := 6
	var a_apex := atan2(track.pos_at(mid).z - centre.z, track.pos_at(mid).x - centre.x)
	for k in n:
		var a := a_apex + deg_to_rad(-75.0 + 150.0 * k / (n - 1))
		var foot := Vector3(cos(a) * inner, -2.0, sin(a) * inner)
		rods.append_mesh(Wire.frustum(1.0, 0.15, 12.0, 4), Transform3D(Basis.IDENTITY, foot + Vector3(0, 6.0, 0)))
		rods.append_mesh(Wire.frustum(2.0, 1.0, 1.4, 6), Transform3D(Basis.IDENTITY, foot + Vector3(0, -0.5, 0)))
		var tip := foot + Vector3(0, 12.2, 0)
		var from := Vector3(cos(a), 0.0, sin(a)) * 7.0 + Vector3(0, 26.0, 0)
		var arc := LevelMat.arc_node(from, tip, LevelMat.arc(Color(0.7, 0.62, 1.0), 3.0, 2.4, 11.0, k * 1.9), 0.36, 18)
		(arc.material_override as ShaderMaterial).set_shader_parameter("duty", 0.6)
		arc.name = "Strike%d" % k
		g.add_child(arc)
	_add(g, rods, "Rods", _mat(LevelMat.STEEL, 1.6, 0.07))


# ---------------------------------------------------------------------------
# 12. far scenery
# ---------------------------------------------------------------------------

func _relays() -> void:
	var g := _group("Relays")
	# relay satellites: a bus, two panel wings and a dish, scattered round the circuit
	var sat := WireBuf.new()
	sat.box(Transform3D.IDENTITY, Vector3(6.0, 6.0, 9.0), WireBuf.LINE)
	for side: float in [-1.0, 1.0]:
		for k in 3:
			sat.box(Transform3D(Basis.IDENTITY, Vector3((7.5 + k * 8.2) * side, 0, 0)), Vector3(7.6, 0.4, 8.0), WireBuf.LINE)
	sat.append_mesh(Wire.frustum(0.6, 4.0, 2.4, 8, false), Transform3D(Basis(Vector3(1, 0, 0), PI * 0.5), Vector3(0, 0, -6.0)))
	var xforms: Array[Transform3D] = []
	var bounds_c := Vector3(70, 40, -30)
	for k in 16:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(650.0, 1500.0)
		var p := bounds_c + Vector3(cos(a) * r, _rng.randf_range(40.0, 520.0), sin(a) * r)
		var scale := _rng.randf_range(1.6, 3.6)
		var basis := Basis.from_euler(Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)).scaled(Vector3.ONE * scale)
		xforms.append(Transform3D(basis, p))
	g.add_child(LevelMat.multimesh("Satellites", sat.to_mesh(), _mat(Color("#8aa0ff"), 1.4, 0.04), xforms))

	# a transmission line marching over the sea to the horizon, past the Coilspire
	var tower := WireBuf.new()
	_lattice(tower, Vector3.ZERO, 0.0, 190.0, 22.0, 3.0, 4, 8, true)
	tower.box(Transform3D(Basis.IDENTITY, Vector3(0, 150.0, 0)), Vector3(90.0, 3.0, 4.0), WireBuf.LINE)
	tower.box(Transform3D(Basis.IDENTITY, Vector3(0, 178.0, 0)), Vector3(60.0, 3.0, 4.0), WireBuf.LINE)
	var line: Array[Transform3D] = []
	var axis := coilspire_axis()
	var along := Vector3(0.83, 0, 0.56).normalized()
	var lamps: Array[Transform3D] = []
	var lamp_phase := PackedFloat32Array()
	for k in 9:
		for dirn: float in [-1.0, 1.0]:
			var d := 320.0 + k * 300.0
			var p := Vector3(axis.x, SEA, axis.z) + along * d * dirn + along.cross(Vector3.UP) * 240.0
			if _road_distance(p, 1.0e6) < 110.0:
				continue
			line.append(Transform3D(Basis(Vector3.UP, atan2(along.x, along.z)), p))
			lamps.append(Transform3D(Basis.from_scale(Vector3.ONE * 5.0), p + Vector3(0, 194.0, 0)))
			lamp_phase.append(k * 0.2)
	g.add_child(LevelMat.multimesh("SeaPylons", tower.to_mesh(), _mat(Color("#5a6dff"), 1.2, 0.04), line))
	g.add_child(LevelMat.multimesh("SeaPylonLamps", Wire.sphere(1.0, 3, 6),
			LevelMat.pulse(Color("#ff4d6d"), 3.2, 0.4, 0.95, false, Color(0.06, 0.0, 0.01), 1.6, 4.0), lamps, lamp_phase))
