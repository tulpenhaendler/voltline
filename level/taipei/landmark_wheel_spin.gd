class_name LandmarkWheelSpin
extends Node3D
## Turns the Ferris wheel of Neo Taipei (LandmarkWheel). The node itself carries what
## turns rigidly (the rims and their lights, as its children) and is rotated about the
## Z axis of the wheel's frame; the gondolas are a MultiMesh outside it, and every frame
## each of them is put back under its pivot on the rim, upright. 32 transforms a frame;
## it stops with the tree when the game is paused.
##
## The transforms LevelMat.toon_multimesh() leaves on the gondolas' node (what
## TaipeiKit.corridor_report() probes) stay those of the wheel as it was built;
## gondola_spots() gives them for any other angle.

var period: float = 100.0            ## seconds for one turn (0 = stands still)
var angle: float = 0.0               ## radians turned so far

var _frame: Transform3D = Transform3D.IDENTITY
var _gondolas: MultiMeshInstance3D
var _radius: float = 0.0
var _side: float = 0.0
var _per_rim: int = 0


## Where the gondolas are when the wheel has turned by `at_angle`: the wheel's frame
## (origin at its hub, Z its axis), a circle of `radius` about that axis, `side` metres
## to either side of the hub, per_rim gondolas on each side. The first per_rim are on
## +Z, the rest on -Z, half a step round from them. Every gondola hangs upright; one on
## the far rim is turned half round, so its axle points at its own rim.
static func gondola_spots(frame: Transform3D, radius: float, side: float, per_rim: int, at_angle: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var near := frame.basis
	var far := frame.basis * Basis(Vector3.UP, PI)
	for i in per_rim * 2:
		var on_near := i < per_rim
		var a := at_angle + TAU * (i % per_rim + (0.0 if on_near else 0.5)) / per_rim
		var pivot := frame * Vector3(cos(a) * radius, sin(a) * radius, side if on_near else -side)
		out.append(Transform3D(near if on_near else far, pivot))
	return out


## frame, radius, side, per_rim: as for gondola_spots(). `gondolas` is their MultiMesh,
## a node in the same space as `frame` (not a child of this one).
func setup(frame: Transform3D, gondolas: MultiMeshInstance3D, radius: float, side: float, per_rim: int, turn_period: float) -> void:
	_frame = frame
	_gondolas = gondolas
	_radius = radius
	_side = side
	_per_rim = per_rim
	period = turn_period
	place(0.0)


func _process(delta: float) -> void:
	if period > 0.0:
		place(fposmod(angle + delta * TAU / period, TAU))


## Puts the wheel at `to` radians of its turn.
func place(to: float) -> void:
	angle = to
	transform = Transform3D(_frame.basis * Basis(Vector3(0, 0, 1), angle), _frame.origin)
	if _gondolas == null or _gondolas.multimesh == null:
		return
	var mm := _gondolas.multimesh
	var spots := gondola_spots(_frame, _radius, _side, _per_rim, angle)
	for i in mini(mm.instance_count, spots.size()):
		mm.set_instance_transform(i, spots[i])
