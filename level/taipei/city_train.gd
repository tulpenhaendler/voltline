class_name CityTrain
extends MeshInstance3D
## The train of Neo Taipei's elevated railway: glides from the station out over the
## boulevard to the end of the line and back, for ever. It moves along its own x axis
## between x = home and x = home + travel (set by TaipeiCity), high above the driving
## corridor all the way. One node, a few lines of _process; it stands still while the
## tree is paused, as everything under the level does.

const DWELL_HOME := 6.0        ## seconds at the station
const DWELL_AWAY := 3.0        ## seconds at the end of the line
const RUN := 15.0              ## seconds from one to the other

var home: float = 0.0          ## x of the train's middle when it stands at the station
var travel: float = 0.0        ## metres from there to the end of the line (+x)
## Seconds into the cycle. A new train is just leaving the station, so it crosses the
## boulevard while the grid waits for the lights.
var clock: float = DWELL_HOME


## Where the train is `time` seconds into its cycle: 0 at the station .. 1 at the end
## of the line. It pulls away and brakes gently.
static func place_at(time: float) -> float:
	var t := fposmod(time, DWELL_HOME + RUN + DWELL_AWAY + RUN)
	if t < DWELL_HOME:
		return 0.0
	t -= DWELL_HOME
	if t < RUN:
		return smoothstep(0.0, 1.0, t / RUN)
	t -= RUN
	if t < DWELL_AWAY:
		return 1.0
	return 1.0 - smoothstep(0.0, 1.0, (t - DWELL_AWAY) / RUN)


## Puts the train where it is at `clock`.
func place() -> void:
	position.x = home + travel * place_at(clock)


func _process(delta: float) -> void:
	clock += delta
	place()
