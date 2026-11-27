class_name Level
extends Node3D
## Coilspire Circuit: the track data plus everything you see of it (DESIGN.md section 7).
##
##   var level := Level.new()
##   add_child(level)
##   level.build()            # also fine before add_child, and under --headless
##
## Data only (no nodes): Level.make_track() and Level.make_placements(track).

var track: TrackPath
var batteries: Array[Dictionary] = []     ## {s, x, h, kind, where}   kind 0 = Cell, 1 = Power Cell
var battery_nodes: Array[Node3D] = []     ## same order; each is a LevelBattery with set_available(on)
var boost_pads: Array[Dictionary] = []    ## {s0, s1, x, half_width, where}
var grid_slots: Array[Dictionary] = []    ## {s, x}, pole position first, 8 slots behind the line
var sections: Array[Dictionary] = []      ## {name, mark, s0, s1} in lap order, covering the lap
var features: Dictionary = {}             ## name -> s of the set pieces (CoilspireLayout.features())

var track_root: Node3D                    ## road, rails, markings, pads, gantry
var battery_root: Node3D
var scenery: Node3D
var environment: WorldEnvironment
var built: bool = false


## The lap, data only (no nodes). Pure and deterministic; built once and cached.
static func make_track() -> TrackPath:
	return CoilspireLayout.track()


## {batteries, boost_pads, grid_slots, sections} for the track from make_track().
static func make_placements(t: TrackPath) -> Dictionary:
	return CoilspireLayout.placements(t)


## Where the set pieces are: feature name -> s (loop_in, loop_out, wrap_in, wrap_out,
## ramp, gap, landing, cork_in, cork_out, inv_in, inv_out, hair_in, hair_out ...).
static func make_features() -> Dictionary:
	return CoilspireLayout.features()


## For AI drivers: {no_rail, gaps, corners, blind, inverted}, see
## CoilspireLayout.drive_hints().
static func make_hints(t: TrackPath) -> Dictionary:
	return CoilspireLayout.drive_hints(t)


## Builds road, rails, pads, batteries, scenery, sky, environment and light as
## children of this node. Call once.
func build() -> void:
	if built:
		return
	built = true
	name = "Level"
	track = make_track()
	features = make_features()
	var pl := make_placements(track)
	batteries = pl["batteries"]
	boost_pads = pl["boost_pads"]
	grid_slots = pl["grid_slots"]
	sections = pl["sections"]

	environment = LevelSky.environment()
	add_child(environment)
	# nothing of the level needs light (all unshaded); this is for lit materials of others
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(0.8, 0.85, 1.0)
	sun.light_energy = 0.6
	sun.shadow_enabled = false
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	add_child(sun)

	track_root = TrackMesher.build(track, pl)
	add_child(track_root)

	scenery = Scenery.new()
	add_child(scenery)
	(scenery as Scenery).build(track, features)

	battery_root = Node3D.new()
	battery_root.name = "Batteries"
	add_child(battery_root)
	for i in batteries.size():
		var b: Dictionary = batteries[i]
		var node := LevelBattery.new()
		node.name = "%s%02d" % ["PowerCell" if int(b["kind"]) == 1 else "Cell", i]
		battery_root.add_child(node)
		node.transform = battery_transform(i)
		# a marker ring goes on the road under every battery that has road under it
		var ground: float = float(b["h"]) if track.has_surface(b["s"]) else -1.0
		node.setup(int(b["kind"]), fposmod(i * 0.381, 1.0), ground)
		battery_nodes.append(node)


## World transform of battery i: on its (s, x, h), upright on the road there.
func battery_transform(index: int) -> Transform3D:
	var b: Dictionary = batteries[index]
	var f := track.frame_at(b["s"])
	f.origin = track.to_world(b["s"], b["x"], b["h"])
	return f


## World position of battery i (the same point the race code should test against).
func battery_position(index: int) -> Vector3:
	var b: Dictionary = batteries[index]
	return track.to_world(b["s"], b["x"], b["h"])


## Triangles and nodes under this level (for budgets and tests).
func stats() -> Dictionary:
	var out := {"nodes": 0, "triangles": 0, "meshes": 0, "multimesh_instances": 0}
	_count(self, out)
	return out


func _count(node: Node, out: Dictionary) -> void:
	out["nodes"] = int(out["nodes"]) + 1
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			out["meshes"] = int(out["meshes"]) + 1
			out["triangles"] = int(out["triangles"]) + _mesh_tris(mesh)
	elif node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			out["multimesh_instances"] = int(out["multimesh_instances"]) + mm.instance_count
			out["triangles"] = int(out["triangles"]) + _mesh_tris(mm.mesh) * mm.instance_count
	for child in node.get_children():
		_count(child, out)


static func _mesh_tris(mesh: Mesh) -> int:
	var total := 0
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var prim := Mesh.PRIMITIVE_TRIANGLES
		if mesh is ArrayMesh:
			prim = (mesh as ArrayMesh).surface_get_primitive_type(si)
		if prim != Mesh.PRIMITIVE_TRIANGLES:
			continue
		if arr[Mesh.ARRAY_INDEX] != null and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
			@warning_ignore("integer_division")
			total += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		else:
			@warning_ignore("integer_division")
			total += v.size() / 3
	return total
