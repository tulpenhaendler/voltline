class_name HudLayer
extends Control
## Base of the HUD's painter controls. Each one is a full-rect Control that draws in
## "HUD units": the canvas is at least 1600 x 900 units whatever the window size, and
## the HUD keeps to a safe rect of at most 2:1 so nothing drifts into the far corners
## of an ultrawide screen.
##
## With the project's stretch mode (canvas_items, expand) one unit is one canvas
## pixel and `u` is 1; without it `u` rescales everything, so the layout holds either way.

const BASE := Vector2(1600.0, 900.0)
const MARGIN := 28.0
const MAX_ASPECT := 2.0

var hud: Hud
var u: float = 1.0          # canvas pixels per HUD unit
var w: float = 1600.0       # canvas size in HUD units
var h: float = 900.0
var x0: float = 28.0        # safe rect, margins already taken off
var x1: float = 1572.0
var y0: float = 28.0
var y1: float = 872.0
var cx: float = 800.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Call first in _draw(). False when there is nothing to draw on.
func begin() -> bool:
	if not layout():
		return false
	origin()
	return true


## Works out the HUD units for the current size (no drawing). False when there is
## nothing to draw on.
func layout() -> bool:
	if hud == null or size.x < 16.0 or size.y < 16.0:
		return false
	u = minf(size.x / BASE.x, size.y / BASE.y)
	w = size.x / u
	h = size.y / u
	var safe_w := minf(w, h * MAX_ASPECT)
	x0 = (w - safe_w) * 0.5 + MARGIN
	x1 = (w + safe_w) * 0.5 - MARGIN
	y0 = MARGIN
	y1 = h - MARGIN
	cx = w * 0.5
	return true


## Asks for a repaint. Painters that are made of parts override this and repaint only
## the parts whose picture has changed.
func refresh() -> void:
	queue_redraw()


## Back to plain HUD units.
func origin() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(u, u))


## Draw around `center` (which becomes 0, 0), scaled: for pops and pulses.
func pivot(center: Vector2, zoom: float, rotation_rad: float = 0.0) -> void:
	draw_set_transform(center * u, rotation_rad, Vector2(u * zoom, u * zoom))
