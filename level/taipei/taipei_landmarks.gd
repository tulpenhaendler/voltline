class_name TaipeiLandmarks
extends RefCounted
## The landmarks of Neo Taipei (DESIGN.md section 15): the structures the road's set
## pieces need. One node, "Landmarks", with a child for each:
##
##   Towers    the twin towers of the Sky Bridge, which the road climbs and comes down,
##             and the bridge between them (landmark_towers.gd)
##   River     the river east of the Riverside Sweep with its banks, boats and bridge,
##             and the plaza inside the sweep (landmark_river.gd)
##   Wheel     the Ferris wheel the loop turns inside (landmark_wheel.gd)
##   Lanterns  the sky lanterns round the barrel roll and their launch fields
##             (landmark_lanterns.gd)
##   Dragon    the dragon in the hairpin, the banners along the Dragon Run and the
##             grandstand (landmark_dragon.gd)
##
## Every position comes from the lap and its feature marks, so the landmarks follow the
## road if the layout is tuned. Nothing is inside the driving corridor (TaipeiKit), and
## each landmark keeps to its zone of the city:
##   towers      x 545 .. 760, z -300 .. -152
##   river       x >= 760, and within 62 m of the centre of the sweep
##   wheel and lanterns   x 130 .. 335, z -130 .. 30
##   dragon      x -60 .. 135, z 105 .. 240, and along the run x 62 .. 135, z -30 .. 105


static func build(level: Level) -> Node3D:
	var root := Node3D.new()
	root.name = "Landmarks"
	root.add_child(LandmarkTowers.build(level))
	root.add_child(LandmarkRiver.build(level))
	root.add_child(LandmarkWheel.build(level))
	root.add_child(LandmarkLanterns.build(level))
	root.add_child(LandmarkDragon.build(level))
	return root


## Every text the landmarks carry (the test checks the font has each character).
static func texts() -> PackedStringArray:
	var out := PackedStringArray()
	out.append_array(LandmarkTowers.texts())
	out.append_array(LandmarkRiver.texts())
	out.append_array(LandmarkWheel.texts())
	out.append_array(LandmarkLanterns.texts())
	out.append_array(LandmarkDragon.texts())
	return out
