class_name TaipeiDresser
extends RefCounted
## What you see of Neo Taipei (DESIGN.md section 15): the night sky and its ground, the
## street, and the pieces of the city. LevelCatalog names this script as the level's
## dresser; Level.build() calls dress() and then adds the batteries itself.
##
## Every piece is a file level/taipei/taipei_<name>.gd with
##   static func build(level: Level) -> Node3D
## that returns one node holding everything of that piece. A piece whose file is not in
## the project is left out (so the level builds while pieces are still being made), and
## without the street piece the road is the plain wire road of TrackMesher.

const PIECE_DIR := "res://level/taipei/"
## The road itself: surface, paint, rails, pads, start gate. Becomes Level.track_root.
const STREET := "street"
## Everything else, in build order, under Level.scenery.
const PIECES: Array[String] = ["signs", "temple", "garden", "market", "landmarks", "city"]


## Adds the environment, the light, the road and the scenery under `level`.
static func dress(level: Level) -> void:
	level.environment = TaipeiSky.environment()
	level.add_child(level.environment)
	# nothing of the level needs light (all unshaded); this is for lit materials of others
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(0.8, 0.85, 1.0)
	sun.light_energy = 0.6
	sun.shadow_enabled = false
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	level.add_child(sun)

	var street := piece(STREET)
	if street != null:
		level.track_root = street.call(&"build", level)
	else:
		level.track_root = TrackMesher.build(level.track, level.placements)
	level.add_child(level.track_root)

	level.scenery = Node3D.new()
	level.scenery.name = "Scenery"
	level.add_child(level.scenery)
	for nm in PIECES:
		var script := piece(nm)
		if script == null:
			continue
		var node: Node3D = script.call(&"build", level)
		if node != null:
			level.scenery.add_child(node)


## The script of a piece, or null if its file is not in the project.
static func piece(nm: String) -> Script:
	var path := PIECE_DIR + "taipei_" + nm + ".gd"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Script
