class_name TaipeiCity
extends RefCounted
## The city of Neo Taipei (DESIGN.md section 15): the street fronts of the Neon
## Boulevard and the buildings that fill the view everywhere the level's set pieces do
## not. build() returns one node, "City", with three children:
##
##   Boulevard   the start straight (CityBoulevard): two rows of shophouses with arcades,
##               lit shops and stacked sign boards, the pavements with their scooters,
##               the elevated railway with its station and its train
##   Midtown     the row of mid-rise blocks between the lap's two long legs (CityBlocks)
##   Far         the ring of tower blocks 80 to 450 m outside the lap (CityBlocks)
##
## The meshes that repeat and the sign boards are CityProps; the train is a CityTrain.
## Everything stands outside the driving corridor of both laps (TaipeiKit) and at least
## 5 m beyond the road's edges; only the railway crosses the road, 12 m up.

## The city's zones, from the art brief's table (world x, z; Rect2 position and size).
const BOULEVARD := Rect2(-80.0, -150.0, 138.0, 250.0)      ## x -80 .. 58, z -150 .. 100
const MIDTOWN := Rect2(20.0, -150.0, 740.0, 38.0)          ## x 20 .. 760, z -150 .. -112
## The outer ring is everything beyond these lines: west of x, north of z, south of z,
## east of x (the far bank of the river) ...
const OUTER_WEST := -80.0
const OUTER_NORTH := -345.0
const OUTER_SOUTH := 240.0
const OUTER_EAST := 1000.0
## ... and, south of the Night Market, what is east of this x and south of this z.
const OUTER_MARKET := Vector2(135.0, 30.0)
## The river is the landmarks': nothing of the city from this x to OUTER_EAST.
const RIVER := 760.0
## The landmarks' wheel and sky lanterns reach into the band of Midtown: x 130 .. 335,
## z -130 .. 30.
const WHEEL := Rect2(130.0, -130.0, 205.0, 160.0)


## Builds the city for `level` (its track and features are read; nothing is added to
## it). The node carries the meta "words": every text written on a sign, in order.
static func build(level: Level) -> Node3D:
	var city := Node3D.new()
	city.name = "City"
	var texts: Array[String] = []
	city.add_child(CityBoulevard.new().build(level, texts))
	city.add_child(CityBlocks.midtown(level, texts))
	city.add_child(CityBlocks.far(level))
	city.set_meta(&"words", texts)
	return city


## Every text written on the signs of a built city (the node build() returned).
static func words(city: Node) -> Array[String]:
	var out: Array[String] = []
	var held: Variant = city.get_meta(&"words", null)
	if held is Array:
		out.assign(held as Array)
	return out


## What a built city holds: {scooters, signs, far_towers, far_podiums, midtown_blocks}.
static func counts(city: Node) -> Dictionary:
	var out := {"scooters": 0, "signs": 0, "far_towers": 0, "far_podiums": 0, "midtown_blocks": 0}
	var boulevard := city.get_node_or_null("Boulevard")
	if boulevard != null:
		out["signs"] = int(boulevard.get_meta(&"signs", 0))
		var scooters := boulevard.get_node_or_null("Scooters") as MultiMeshInstance3D
		if scooters != null and scooters.multimesh != null:
			out["scooters"] = scooters.multimesh.instance_count
	var midtown := city.get_node_or_null("Midtown")
	if midtown != null:
		out["midtown_blocks"] = int(midtown.get_meta(&"blocks", 0))
	var far := city.get_node_or_null("Far")
	if far != null:
		out["far_towers"] = int(far.get_meta(&"towers", 0))
		out["far_podiums"] = int(far.get_meta(&"podiums", 0))
	return out


## True if the world point (x, z) is in the city's outer ring, at least `margin` metres
## inside it.
static func in_outer(x: float, z: float, margin: float = 0.0) -> bool:
	if x > RIVER - margin and x < OUTER_EAST + margin:
		return false
	return x < OUTER_WEST - margin or z < OUTER_NORTH - margin or z > OUTER_SOUTH + margin or x > OUTER_EAST + margin \
			or (x > OUTER_MARKET.x + margin and z > OUTER_MARKET.y + margin)
