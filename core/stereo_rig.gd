class_name StereoRig
extends Node
## Side-by-side stereo output for 3D display glasses. One instance, a child of main.
##
##   stereo = StereoRig.new()
##   add_child(stereo)
##   stereo.setup(camera, hud)          # once, after both are in the tree
##   stereo.mode = StereoRig.Mode.FULL  # any time; OFF puts everything back
##
## What the glasses want (XREAL and the like): switched to their 3D mode they are ONE
## display of 3840 x 1080, whose left half goes to the left eye and whose right half
## goes to the right eye ("full" side by side). Some also take a 1920 x 1080 signal
## whose halves they stretch back to full width ("half" side by side).
##
## OFF     nothing of the rig exists: no viewport, no camera, no processing.
## FULL    each eye's picture is half the window wide and as tall, drawn 1:1.
## HALF    each eye's picture has the whole window's size and is squeezed into its
##         half, two pixels into one, because the glasses stretch it back.
##
## While it is on, the rig owns five nodes and borrows two things:
##
##   Stereo (this node)
##     EyeL, EyeR     SubViewport, each with a Camera3D "Camera": the two eyes, in the
##                    source camera's World3D, with the window's own MSAA, scaling ...
##     HudView        SubViewport, transparent, one eye's size: the HUD is moved in here
##                    (the borrowed CanvasLayer), so it is laid out for one eye's picture
##                    and drawn once
##     Out            CanvasLayer under everything 2D: the two eye pictures, left | right
##     HudOut         CanvasLayer on the HUD's own layer: the HUD's picture over each half
##
## and the window stops drawing 3D itself (Viewport.disable_3d on the root, the other
## borrowed thing): the source camera stays the current camera, it just is not drawn.
## Switching to OFF frees the five nodes at once, puts the HUD back under its parent at
## its old place and gives the window its 3D back.
##
## The geometry. Two cameras side by side on the source camera's right axis, looking the
## same way (parallel axes, no toe-in, which would tilt the two pictures against each
## other), each with its frustum shifted sideways so that both frame the same rectangle
## `convergence` metres ahead. A point at that distance lands on the same pixel in both
## pictures and is seen at the depth of the glasses' screen; anything further is seen
## behind it, anything nearer in front. How far apart the eyes are is not a number of
## centimetres but follows from a budget: the disparity of a point infinitely far away,
## as a fraction of the picture's width. The glasses show their picture about 4 m away
## and 40 to 50 degrees wide; a point whose picture sits about 0.9 degrees (about 2 %
## of the width) further right in the right eye is looked at with parallel eyes, so it
## is infinitely far. More than that and the eyes would have to turn outward, which
## hurts: 2.2 % is the hard limit, and `depth` moves the budget between 0.7 % and 2.0 %.
##
##   budget       = disparity of infinity / picture width           (0.007 .. 0.020)
##   separation   = budget * convergence * 2 * tan(horizontal fov / 2)
##   frustum shift of an eye at the near plane = -/+ budget * near * tan(horizontal fov / 2)
##   disparity of a point z metres ahead = budget * (1 - convergence / z) of the width,
##                  positive = further right in the right eye's picture
##
## Recomputed every frame, so the budget holds while the boost opens the field of view
## and when the window changes shape.
##
## Timing. The eye cameras copy the source camera in _process with a late priority and
## once more when the renderer is about to draw (RenderingServer.frame_pre_draw), so
## they always show the source camera of the same frame, whoever moved it and when,
## also while the tree is paused.

enum Mode { OFF, FULL, HALF, AUTO }

## AUTO: a window at least this many times as wide as it is tall is a display that takes
## two whole pictures side by side (3840 x 1080 is 3.56) and gets FULL. Anything narrower
## is an ordinary picture (1920 x 1080 is 1.78) whose halves the glasses, or the graphics
## card scaling it up, stretch to an eye each: it gets HALF. FULL on such a picture is
## what looks stretched to twice its width.
const AUTO_WIDE := 2.7

const BUDGET_LOW := 0.007            ## depth 0: disparity of infinity as a share of the picture's width
const BUDGET_MID := 0.013            ## depth 0.5
const BUDGET_HIGH := 0.020           ## depth 1
const BUDGET_LIMIT := 0.022          ## beyond this the eyes would have to turn outward: never exceeded
const OUT_LAYER := -128              ## canvas layer of the eye pictures: where the 3D picture was, under all 2D
const LATE := 1 << 20                ## process priority: after everything that moves a camera

## Settings of the window's viewport that decide what a 3D picture looks like: every
## eye gets the same (MSAA 4x comes from the project setting through the root).
const EYE_LOOK: Array[StringName] = [&"msaa_3d", &"screen_space_aa", &"use_taa", &"use_debanding",
		&"scaling_3d_mode", &"scaling_3d_scale", &"fsr_sharpness", &"texture_mipmap_bias",
		&"anisotropic_filtering_level", &"mesh_lod_threshold", &"use_occlusion_culling", &"use_hdr_2d",
		&"positional_shadow_atlas_size"]
## The same for the 2D picture of the HUD.
const HUD_LOOK: Array[StringName] = [&"msaa_2d", &"use_hdr_2d", &"canvas_item_default_texture_filter",
		&"canvas_item_default_texture_repeat", &"snap_2d_transforms_to_pixel", &"snap_2d_vertices_to_pixel",
		&"gui_snap_controls_to_pixels", &"oversampling", &"oversampling_override"]

## Applies at once, any time after setup().
var mode: int = Mode.OFF:
	set(value):
		value = clampi(value, Mode.OFF, Mode.AUTO)
		if value == mode:
			return
		mode = value
		_apply()

## 0..1, strength of the 3D effect (see budget()). Applies at once.
var depth: float = 0.5:
	set(value):
		depth = clampf(value, 0.0, 1.0)
		_sync()

## Left and right pictures exchanged (for a device that hands the halves to the wrong
## eyes). The pictures change places, the geometry stays.
var swap_eyes: bool = false:
	set(value):
		if value == swap_eyes:
			return
		swap_eyes = value
		if _built:
			_layout()

## Metres in front of the camera that sit at screen depth (zero parallax), which is
## where the HUD is. The chase camera keeps the kart about 6 m ahead (its tail under 5):
## with 6.5 the kart stands just in front of the screen and the road runs away behind it.
var convergence: float = 6.5

var _source: Camera3D
var _hud: CanvasLayer
var _root: Window
var _built: bool = false
var _eye_views: Array[SubViewport] = []
var _eye_cams: Array[Camera3D] = []
var _hud_view: SubViewport
var _out: CanvasLayer
var _hud_out: CanvasLayer
var _eye_pictures: Array[TextureRect] = []       # by place on the window: 0 left half, 1 right half
var _hud_pictures: Array[TextureRect] = []
var _hud_home: Node                              # where the HUD lives when the rig is off
var _hud_index: int = 0
var _root_3d_off: bool = false                   # the window's disable_3d as it was found
var _separation: float = 0.0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS      # the pause card is shown over a frozen race
	process_priority = LATE


func _ready() -> void:
	_listen(_built)
	_apply()


func _exit_tree() -> void:
	# the game is being taken down with the rig on: the window outlives it and gets its
	# 3D back. (The HUD is not moved now: its parent is busy removing its children.)
	if _built and is_instance_valid(_root):
		_root.disable_3d = _root_3d_off


func _enter_tree() -> void:
	if _built and is_instance_valid(_root):
		_root.disable_3d = true


## Once, after both are in the tree. `source` is the camera the game moves (it stays
## the current camera of its viewport); `hud` is the layer with everything 2D.
func setup(source: Camera3D, hud: CanvasLayer) -> void:
	_source = source
	_hud = hud
	_apply()


## Set up and mode != OFF.
func is_active() -> bool:
	return _built


## The layout in use: FULL or HALF (OFF when off). AUTO reads it off the window's shape,
## again whenever the window changes size.
func format() -> int:
	if mode != Mode.AUTO or not is_inside_tree():
		return mode
	var win := get_tree().root.size
	return Mode.FULL if float(win.x) >= AUTO_WIDE * float(maxi(win.y, 1)) else Mode.HALF


## Pixel size of one eye's picture (the window size when off). In HALF this is the
## picture before it is squeezed into its half of the window.
func eye_size() -> Vector2i:
	if not is_inside_tree():
		return Vector2i.ZERO
	var win := get_tree().root.size
	if _built and format() == Mode.FULL:
		return Vector2i(maxi(win.x / 2, 2), maxi(win.y, 2))
	return win


## Disparity of a point infinitely far away, as a fraction of the picture's width:
## 0.7 % at depth 0, 1.3 % at 0.5, 2.0 % at 1.
func budget() -> float:
	var b := lerpf(BUDGET_LOW, BUDGET_MID, depth * 2.0) if depth < 0.5 else lerpf(BUDGET_MID, BUDGET_HIGH, depth * 2.0 - 1.0)
	return minf(b, BUDGET_LIMIT)


## Metres between the two eye cameras, as of the last frame (0 when off).
func separation() -> float:
	return _separation if _built else 0.0


## The camera of one eye (0 = left, 1 = right), null when off.
func eye_camera(eye: int) -> Camera3D:
	return _eye_cams[eye] if _built else null


## Where on the window (pixels) that eye's picture is shown, swap_eyes included.
func eye_rect(eye: int) -> Rect2i:
	if not _built:
		return Rect2i()
	var place := 1 - eye if swap_eyes else eye
	return Rect2i(Vector2i(_eye_pictures[place].position), Vector2i(_eye_pictures[place].size))


# ---------------------------------------------------------------------------
# on and off
# ---------------------------------------------------------------------------

func _apply() -> void:
	var want := mode != Mode.OFF and is_inside_tree() and is_instance_valid(_source) and is_instance_valid(_hud) \
			and _source.is_inside_tree() and _hud.is_inside_tree()
	if want and not _built:
		_build()
	elif _built and not want:
		_take_down()
	if _built:
		_layout()
		_sync()


func _build() -> void:
	_root = get_tree().root
	for i in 2:
		var view := SubViewport.new()
		view.name = "EyeL" if i == 0 else "EyeR"
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		view.world_3d = _source.get_world_3d()       # the same world, environment and sky
		for prop in EYE_LOOK:
			view.set(prop, _root.get(prop))
		add_child(view)
		var cam := Camera3D.new()
		cam.name = "Camera"
		# an off-axis frustum's `size` is the height of the near plane with KEEP_HEIGHT;
		# with KEEP_WIDTH the node and the renderer do not agree on what it means
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.cull_mask = _source.cull_mask
		cam.environment = _source.environment
		cam.attributes = _source.attributes
		cam.compositor = _source.compositor
		view.add_child(cam)
		cam.make_current()
		_eye_views.append(view)
		_eye_cams.append(cam)

	_hud_view = SubViewport.new()
	_hud_view.name = "HudView"
	_hud_view.transparent_bg = true
	_hud_view.disable_3d = true
	_hud_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_hud_view.handle_input_locally = false       # an event a HUD node marks as handled is handled for the window
	for prop in HUD_LOOK:
		_hud_view.set(prop, _root.get(prop))
	add_child(_hud_view)
	_hud_home = _hud.get_parent()
	_hud_index = _hud.get_index()
	_hud_home.remove_child(_hud)
	_hud_view.add_child(_hud)

	_out = CanvasLayer.new()
	_out.name = "Out"
	_out.layer = OUT_LAYER
	add_child(_out)
	_hud_out = CanvasLayer.new()
	_hud_out.name = "HudOut"
	_hud_out.layer = _hud.layer
	add_child(_hud_out)
	# A transparent viewport holds colour already multiplied by its alpha: drawn with
	# plain alpha blending the soft edges of the lettering and every glow would be
	# multiplied twice and come out darker than they are without the rig.
	var premultiplied := CanvasItemMaterial.new()
	premultiplied.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	for i in 2:
		var eye := _picture("Left" if i == 0 else "Right")
		_out.add_child(eye)
		_eye_pictures.append(eye)
		var hud_picture := _picture("Left" if i == 0 else "Right")
		hud_picture.texture = _hud_view.get_texture()
		hud_picture.material = premultiplied
		_hud_out.add_child(hud_picture)
		_hud_pictures.append(hud_picture)

	_root_3d_off = _root.disable_3d
	_root.disable_3d = true                      # the two eyes draw the world; a third picture nobody sees would cost a third
	_root.size_changed.connect(_layout)
	RenderingServer.frame_pre_draw.connect(_sync)
	_built = true
	_listen(true)


func _take_down() -> void:
	_built = false
	_listen(false)
	RenderingServer.frame_pre_draw.disconnect(_sync)
	if is_instance_valid(_root):
		_root.size_changed.disconnect(_layout)
		_root.disable_3d = _root_3d_off
	# the HUD goes home first (if its home is still there: otherwise it goes with its
	# viewport), then everything the rig made is freed here and now
	if is_instance_valid(_hud) and _hud.get_parent() == _hud_view and is_instance_valid(_hud_home):
		_hud_view.remove_child(_hud)
		_hud_home.add_child(_hud)
		_hud_home.move_child(_hud, mini(_hud_index, _hud_home.get_child_count() - 1))
	_out.free()
	_hud_out.free()
	_hud_view.free()
	for view in _eye_views:
		view.free()                              # its camera goes with it
	_eye_views.clear()
	_eye_cams.clear()
	_eye_pictures.clear()
	_hud_pictures.clear()
	_out = null
	_hud_out = null
	_hud_view = null
	_hud_home = null
	_separation = 0.0


func _listen(on: bool) -> void:
	set_process(on)
	set_process_unhandled_input(on)


static func _picture(node_name: String) -> TextureRect:
	var rect := TextureRect.new()
	rect.name = node_name
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


# ---------------------------------------------------------------------------
# the window: sizes and places
# ---------------------------------------------------------------------------

# Called when the rig goes on, when the mode changes and when the window changes size
# (resize, fullscreen switch).
func _layout() -> void:
	if not _built:
		return
	var win := _root.size
	var eye := eye_size()
	var half := Vector2i(maxi(win.x / 2, 2), maxi(win.y, 2))
	for view in _eye_views:
		view.size = eye
	# the HUD: one eye's real pixels, laid out in the units the window would give a
	# picture of that shape (so the lettering is rasterised at the size it is shown)
	_hud_view.size = eye
	_hud_view.size_2d_override = _canvas_units(eye)
	_hud_view.size_2d_override_stretch = true
	# both output layers work in window pixels, whatever the window's own stretch is
	var to_pixels := _root.get_final_transform().affine_inverse()
	_out.transform = to_pixels
	_hud_out.transform = to_pixels
	# FULL is pixel for pixel; HALF folds two pixels into one, which is what the linear
	# filter does when the picture is exactly twice as wide as its place
	var filter := CanvasItem.TEXTURE_FILTER_NEAREST if eye == half else CanvasItem.TEXTURE_FILTER_LINEAR
	for place in 2:
		var shown := 1 - place if swap_eyes else place
		var at := Vector2(half.x * place, 0.0)
		_eye_pictures[place].texture = _eye_views[shown].get_texture()
		for picture: TextureRect in [_eye_pictures[place], _hud_pictures[place]]:
			picture.texture_filter = filter
			picture.position = at
			picture.size = Vector2(half)
	_sync()


# The canvas size (in canvas units, which are HUD units) the window's stretch setting
# gives a picture of `pixels`: the project's canvas_items / expand, where the base
# size (1600 x 900) is the least and the longer side grows.
func _canvas_units(pixels: Vector2i) -> Vector2i:
	var factor := maxf(_root.content_scale_factor, 0.001)
	var base := Vector2(_root.content_scale_size)
	if _root.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or base.x < 1.0 or base.y < 1.0:
		return Vector2i(Vector2(pixels) / factor)
	var units := base
	var aspect := float(pixels.x) / float(maxi(pixels.y, 1))
	if is_equal_approx(aspect, base.aspect()):
		pass
	elif aspect > base.aspect():
		units.x = base.y * aspect
	else:
		units.y = base.x / aspect
	return Vector2i(units.floor() / factor)


# ---------------------------------------------------------------------------
# the eyes
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	_sync()


# Puts the two eye cameras where the source camera is now.
func _sync() -> void:
	if not _built or not is_inside_tree() or not is_instance_valid(_source) or not _source.is_inside_tree():
		return
	var eye := Vector2(_eye_views[0].size)
	var aspect := eye.x / eye.y
	var tan_v := tan(deg_to_rad(_source.fov) * 0.5)
	var tan_h := tan_v * aspect
	if _source.keep_aspect == Camera3D.KEEP_WIDTH:
		tan_h = tan_v
		tan_v = tan_h / aspect
	var near := _source.near
	var share := budget()
	_separation = share * maxf(convergence, 0.0) * 2.0 * tan_h
	var shift := share * near * tan_h              # half the budget, in metres on the near plane
	var xf := _source.get_camera_transform()
	var right := xf.basis.x.normalized()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var cam := _eye_cams[i]
		# the right eye's window on the world sits to its left (and the other way round):
		# what is far away lands further right in the right eye's picture
		cam.set_frustum(2.0 * near * tan_v, Vector2(-side * shift, 0.0), near, _source.far)
		cam.global_transform = Transform3D(xf.basis, xf.origin + right * (side * 0.5 * _separation))
		# Without this the camera would hand its new place to the renderer only when the
		# tree next flushes its transform notifications: a frame late when this runs
		# just before the draw.
		cam.force_update_transform()


# ---------------------------------------------------------------------------
# input
# ---------------------------------------------------------------------------

# A viewport that is not the window gets no input, so a node of the HUD with an input
# callback would go deaf the moment the HUD moves into its viewport. Keys and pad
# events are passed on (not the pointer: the picture is shown twice).
func _unhandled_input(event: InputEvent) -> void:
	if not _built:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction:
		_hud_view.push_input(event)
