class_name Level
extends Node3D
## A level of the game: the track data plus everything you see of it (DESIGN.md sections
## 7 and 13). Which level is `level_id`, an id of LevelCatalog; Coilspire Circuit unless
## it is set.
##
##   var level := Level.new()
##   level.level_id = LevelCatalog.NEO_TAIPEI     # before build(); left out: Coilspire
##   add_child(level)
##   level.build()            # also fine before add_child, and under --headless
##
## Data only (no nodes): Level.make_track(id) and Level.make_placements(track, id). Every
## static takes the level's id last and means Coilspire without it (and for an id the
## catalogue does not know).
##
## What you see is built by the level's dresser (LevelCatalog.dresser(id)), a script with
##   static func dress(level: Level) -> void
## which is called when the level has its id, track, features and placements and adds the
## environment, the light, the road and the scenery as children of the level (and may
## fill `environment`, `track_root` and `scenery`). A level without one is dressed here:
## sky, a light and the road from TrackMesher, plus the Coilspire scenery if its lap is
## the Coilspire lap. The battery nodes are added here in either case, after the dresser.

var level_id: StringName = LevelCatalog.DEFAULT    ## which level; set before build()
var track: TrackPath                      ## the main lap
var placements: Dictionary = {}           ## everything the layout placed, as it gave it (section_names included, if any): what RaceManager.setup() takes
var batteries: Array[Dictionary] = []     ## {s, x, h, kind, where}   kind 0 = Cell, 1 = Power Cell; with "fork": on that fork's alt lap (lap_of())
var battery_nodes: Array[Node3D] = []     ## same order; each is a LevelBattery with set_available(on)
var boost_pads: Array[Dictionary] = []    ## {s0, s1, x, half_width, where}
var grid_slots: Array[Dictionary] = []    ## {s, x}, pole position first, 8 slots behind the line
var sections: Array[Dictionary] = []      ## {name, mark, s0, s1} in lap order, covering the lap
var features: Dictionary = {}             ## name -> s of the set pieces (the layout's features())

var track_root: Node3D                    ## road, rails, markings, pads, gantry
var battery_root: Node3D
var scenery: Node3D
var environment: WorldEnvironment
var built: bool = false


## The lap, data only (no nodes). Pure and deterministic; built once and cached.
static func make_track(id: StringName = LevelCatalog.DEFAULT) -> TrackPath:
	return layout_of(id).call(&"track")


## {batteries, boost_pads, grid_slots, sections} (and section_names, for a level with
## more than one lap) for the track from make_track(id).
static func make_placements(t: TrackPath, id: StringName = LevelCatalog.DEFAULT) -> Dictionary:
	return layout_of(id).call(&"placements", t)


## Where the set pieces are: feature name -> s (on Coilspire: loop_in, loop_out, wrap_in,
## wrap_out, ramp, gap, landing, cork_in, cork_out, inv_in, inv_out, hair_in, hair_out ...).
static func make_features(id: StringName = LevelCatalog.DEFAULT) -> Dictionary:
	return layout_of(id).call(&"features")


## For AI drivers: {no_rail, gaps, corners, blind, inverted}, see
## CoilspireLayout.drive_hints().
static func make_hints(t: TrackPath, id: StringName = LevelCatalog.DEFAULT) -> Dictionary:
	return layout_of(id).call(&"drive_hints", t)


## The layout script of a level. An id the catalogue does not know (a level that was
## taken out, a name from somewhere else) gives Coilspire's, without a word.
static func layout_of(id: StringName) -> Script:
	var script := LevelCatalog.layout(id)
	return script if script != null else LevelCatalog.layout(LevelCatalog.DEFAULT)


## Builds road, rails, pads, batteries, scenery, sky, environment and light as
## children of this node. Call once.
func build() -> void:
	if built:
		return
	built = true
	name = "Level"
	if not LevelCatalog.has(level_id):
		level_id = LevelCatalog.DEFAULT      # a level that is not there: Coilspire, and the id says so
	track = make_track(level_id)
	features = make_features(level_id)
	placements = make_placements(track, level_id)
	batteries = placements["batteries"]
	boost_pads = placements["boost_pads"]
	grid_slots = placements["grid_slots"]
	sections = placements["sections"]

	var dresser := LevelCatalog.dresser(level_id)
	if dresser != null:
		dresser.call(&"dress", self)
	else:
		_dress()
	_build_batteries()


# One LevelBattery per entry of `batteries`, under a node called Batteries: each on the
# lap it belongs to (lap_of()).
func _build_batteries() -> void:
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
		var ground: float = float(b["h"]) if lap_of(b).has_surface(b["s"]) else -1.0
		node.setup(int(b["kind"]), fposmod(i * 0.381, 1.0), ground)
		battery_nodes.append(node)


# What a level without a dresser looks like: the sky, a light and the road. Coilspire is
# such a level, and its lap gets its scenery as well (Scenery is made for that lap and
# no other: it reads CoilspireLayout's numbers and feature names).
func _dress() -> void:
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

	track_root = TrackMesher.build(track, placements)
	add_child(track_root)

	if LevelCatalog.layout(level_id) == CoilspireLayout:
		scenery = Scenery.new()
		add_child(scenery)
		(scenery as Scenery).build(track, features)


## The lap a battery or a boost pad is on: the level's main lap, or, if it carries
## "fork": <index in track.forks>, the alt lap of that fork (DESIGN.md section 12). Its
## s, x and h are coordinates on that lap.
func lap_of(item: Dictionary) -> TrackPath:
	if not item.has("fork"):
		return track
	var forks: Variant = track.get(&"forks")
	var index := int(item["fork"])
	if forks is Array and index >= 0 and index < (forks as Array).size():
		var fork: Variant = (forks as Array)[index]
		if fork is Object:
			var alt: Variant = (fork as Object).get(&"alt")
			if alt is TrackPath:
				return alt
	return track


## World transform of battery i: on its (s, x, h), upright on the road there.
func battery_transform(index: int) -> Transform3D:
	var b: Dictionary = batteries[index]
	var lap := lap_of(b)
	var f := lap.frame_at(b["s"])
	f.origin = lap.to_world(b["s"], b["x"], b["h"])
	return f


## World position of battery i (the same point the race code should test against).
func battery_position(index: int) -> Vector3:
	var b: Dictionary = batteries[index]
	return lap_of(b).to_world(b["s"], b["x"], b["h"])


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
