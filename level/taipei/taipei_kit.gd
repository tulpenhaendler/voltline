class_name TaipeiKit
extends RefCounted
## Helpers shared by the pieces of Neo Taipei: where a thing stands relative to the road,
## and the rule that keeps it out of the road.
##
## THE DRIVING CORRIDOR. Karts are points on the track (they drive through anything put
## on the road) and the chase camera has no collision. So around both laps, in track
## coordinates, the space
##     |x| < half_width + CORRIDOR_SIDE   and   CORRIDOR_BOTTOM < h < CORRIDOR_TOP
## stays empty of scenery: the lens sits up to 3 m off the kart's lane, 1.7 to 3.7 m
## above the road and up to 7.5 m behind, and a boosted jump peaks at about 7.5 m. Only
## the street's own furniture (road, paint, kerbs, rails, pads) is inside it. Where the
## road is banked, vertical or upside down the corridor is in the road's own frame.
## in_corridor() answers for a point, corridor_report() for everything under a node.

const CORRIDOR_SIDE := 2.2         ## metres beyond the road edge
const CORRIDOR_TOP := 7.5          ## metres above the road
const CORRIDOR_BOTTOM := -0.2      ## metres below the road surface (a deck's own thickness is the street's business)
const SAMPLE_STEP := 1.5           ## corridor_report() probes every triangle on a grid this fine (m)

const _CELL := 16.0                # metres; must be at least the corridor's reach from the centre line
const _OTHER_PART := 40            # samples apart that count as another part of the lap (a loop passing its own entry)

static var _maps: Dictionary = {}  # lap instance id -> {"near": Dictionary, "cells": Dictionary}


# ---------------------------------------------------------------------------
# placing
# ---------------------------------------------------------------------------

## The two laps of the level: [main, alt]. The alt lap (Lantern Skyway) is the same road
## as the main lap (Market Street) outside the fork.
static func laps() -> Array[TrackPath]:
	return [TaipeiLayout.track(), TaipeiLayout.alt_track()]


## The road's own frame at s, moved to lateral x (+ = right) and height h above the
## road, and turned about the road's up by yaw_deg (0 = facing along the road, + = turned
## to the left). X right, Y the road's up, -Z forward: for things that belong to the road
## and tilt with it (a sign on a banked bend, a ring round a loop).
static func frame(t: TrackPath, s: float, x: float = 0.0, h: float = 0.0, yaw_deg: float = 0.0) -> Transform3D:
	var f := t.frame_at(s)
	f.origin += f.basis.x * x + f.basis.y * h
	if yaw_deg != 0.0:
		f.basis = f.basis.rotated(f.basis.y.normalized(), deg_to_rad(yaw_deg))
	return f


## A frame that stands upright in the world beside (or on) the road: its origin is the
## road point (s, x) at world height y (default: the city's ground), Y is world up and
## -Z points along the road as seen from above, turned by yaw_deg (+ = to the left). For
## things that stand on the ground however the road tilts: buildings, trees, lamp posts.
static func standing(t: TrackPath, s: float, x: float, y: float = TaipeiSky.GROUND_Y, yaw_deg: float = 0.0) -> Transform3D:
	var p := t.to_world(s, x, 0.0)
	var along := t.fwd_at(s)
	along.y = 0.0
	if along.length_squared() < 1.0e-4:
		# the road is vertical here: use its up, which then points along the ground
		along = t.up_at(s)
		along.y = 0.0
	if along.length_squared() < 1.0e-4:
		along = Vector3.FORWARD
	var b := Basis.looking_at(along.normalized(), Vector3.UP)
	if yaw_deg != 0.0:
		b = b.rotated(Vector3.UP, deg_to_rad(yaw_deg))
	return Transform3D(b, Vector3(p.x, y, p.z))


## World height of the road surface at (s, x) of lap t.
static func road_y(t: TrackPath, s: float, x: float = 0.0) -> float:
	return t.to_world(s, x, 0.0).y


# ---------------------------------------------------------------------------
# the corridor
# ---------------------------------------------------------------------------

## True if world point p is inside the driving corridor of either lap, grown by
## `margin` metres to the sides and upward.
static func in_corridor(p: Vector3, margin: float = 0.0) -> bool:
	return not corridor_coords(p, margin).is_empty()


## Where in the corridor p is: {lap (0 main, 1 alt), s, x, h}, or {} if it is outside.
static func corridor_coords(p: Vector3, margin: float = 0.0) -> Dictionary:
	var tracks := laps()
	for li in tracks.size():
		var t := tracks[li]
		if t == null:
			continue
		var s0 := -INF
		var s1 := INF
		if li == 1:
			# the alt lap is its own road only round the fork
			var af: Dictionary = TaipeiLayout.alt_features()
			s0 = float(af["fork_split"]) - 20.0
			s1 = float(af["fork_merge"]) + 20.0
		var hit := _in_lap(t, p, margin, s0, s1)
		if not hit.is_empty():
			hit["lap"] = li
			return hit
	return {}


## Probes every triangle under `node` (MeshInstance3D and MultiMeshInstance3D, in the
## node's own space: build() results sit at the level's origin) on a grid of SAMPLE_STEP
## metres and counts the probes inside the corridor. Returns {hits, probes, first (world
## point), first_node (name), first_coords ({lap, s, x, h}), unchecked, first_unchecked}.
## hits must be 0 for scenery. A MultiMesh is probed at the instance transforms that
## LevelMat.multimesh() / toon_multimesh() leave on its node (meta "xforms"); one made
## any other way cannot be read under --headless and is counted in `unchecked` (which
## must be 0 too: build MultiMeshes with LevelMat).
static func corridor_report(node: Node, margin: float = 0.0) -> Dictionary:
	var out := {"hits": 0, "probes": 0, "first": Vector3.ZERO, "first_node": "", "first_coords": {}, "unchecked": 0, "first_unchecked": ""}
	if node != null:
		var xf := Transform3D.IDENTITY
		if node is Node3D:
			xf = (node as Node3D).transform
		_probe_node(node, xf, margin, out)
	return out


## corridor_report(node)["hits"].
static func corridor_hits(node: Node, margin: float = 0.0) -> int:
	return int(corridor_report(node, margin)["hits"])


static func _probe_node(node: Node, xf: Transform3D, margin: float, out: Dictionary) -> void:
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			_probe_mesh(mesh, xf, margin, out, node.name)
	elif node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			# where the instances are: what LevelMat.multimesh() / toon_multimesh() left on
			# the node (a MultiMesh cannot be read back under --headless)
			var known: Variant = node.get_meta(&"xforms", null)
			if known is Array and (known as Array).size() == mm.instance_count:
				for inst: Transform3D in known:
					_probe_mesh(mm.mesh, xf * inst, margin, out, node.name)
			elif DisplayServer.get_name() != "headless":
				for i in mm.instance_count:
					_probe_mesh(mm.mesh, xf * mm.get_instance_transform(i), margin, out, node.name)
			else:
				out["unchecked"] = int(out["unchecked"]) + 1
				if str(out["first_unchecked"]).is_empty():
					out["first_unchecked"] = str(node.name)
	for child in node.get_children():
		var cx := xf
		if child is Node3D:
			cx = xf * (child as Node3D).transform
		_probe_node(child, cx, margin, out)


static func _probe_mesh(mesh: Mesh, xf: Transform3D, margin: float, out: Dictionary, who: String) -> void:
	for si in mesh.get_surface_count():
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arr := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var index: Variant = arr[Mesh.ARRAY_INDEX]
		var ix := PackedInt32Array()
		if index != null:
			ix = index
		var n := ix.size() if not ix.is_empty() else verts.size()
		var k := 0
		while k + 2 < n:
			var a := xf * (verts[ix[k]] if not ix.is_empty() else verts[k])
			var b := xf * (verts[ix[k + 1]] if not ix.is_empty() else verts[k + 1])
			var c := xf * (verts[ix[k + 2]] if not ix.is_empty() else verts[k + 2])
			k += 3
			var longest := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
			var steps := clampi(int(ceil(longest / SAMPLE_STEP)), 1, 16)
			for i in steps + 1:
				for j in steps + 1 - i:
					var p := a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
					out["probes"] = int(out["probes"]) + 1
					var hit := corridor_coords(p, margin)
					if hit.is_empty():
						continue
					if int(out["hits"]) == 0:
						out["first"] = p
						out["first_node"] = who
						out["first_coords"] = hit
					out["hits"] = int(out["hits"]) + 1


# {s, x, h} if p is inside the corridor of lap t where s0 <= s <= s1, else {}.
static func _in_lap(t: TrackPath, p: Vector3, margin: float, s0: float, s1: float) -> Dictionary:
	var map := _map(t)
	var cell := Vector3i((p / _CELL).floor())
	if not (map["near"] as Dictionary).has(cell):
		return {}
	var cells: Dictionary = map["cells"]
	# the samples round p, nearest first, one per part of the lap that passes here
	var tried: Array[int] = []
	for _part in 3:
		var best := -1
		var best_d := INF
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var key := cell + Vector3i(dx, dy, dz)
					if not cells.has(key):
						continue
					var lst: PackedInt32Array = cells[key]
					for i in lst:
						var far := true
						for done in tried:
							var gap := absi(i - done)
							if mini(gap, t.count - gap) < _OTHER_PART:
								far = false
								break
						if not far:
							continue
						var d := p.distance_squared_to(t.pos[i])
						if d < best_d:
							best_d = d
							best = i
		if best < 0:
			break
		tried.append(best)
		var c := t.project(p, best * t.ds)
		if c.x < s0 or c.x > s1:
			continue
		if absf(c.y) < t.half_width_at(c.x) + CORRIDOR_SIDE + margin and c.z > CORRIDOR_BOTTOM and c.z < CORRIDOR_TOP + margin:
			return {"s": c.x, "x": c.y, "h": c.z}
	return {}


# Spatial index of a lap's samples: "cells" maps a cell to the samples in it, "near" holds
# every cell within one cell of a sample (a point elsewhere cannot be in the corridor).
static func _map(t: TrackPath) -> Dictionary:
	var id := t.get_instance_id()
	if _maps.has(id):
		return _maps[id]
	var cells: Dictionary = {}
	var near: Dictionary = {}
	for i in t.count:
		var key := Vector3i((t.pos[i] / _CELL).floor())
		if cells.has(key):
			var lst: PackedInt32Array = cells[key]
			lst.append(i)
			cells[key] = lst
		else:
			cells[key] = PackedInt32Array([i])
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					for dz in range(-1, 2):
						near[key + Vector3i(dx, dy, dz)] = true
	var map := {"cells": cells, "near": near}
	_maps[id] = map
	return map
