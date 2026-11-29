extends Node3D
## Windowed specimen sheets of StrokeFont (never run by tools/test.sh):
##   SHOT_DIR=/abs/dir $GODOT --path . --audio-driver Dummy --resolution 1280x720 \
##       --position 60,60 res://tests/shot_level_font.tscn
## Saves, drawn with the level's wire paint on the dark background:
##   font_1_latin.png    the Latin set, digits, punctuation, arrows, sample lines
##   font_2_hanzi.png    every hanzi large, its code point underneath
##   font_3_signs.png    sample signs: hanzi (one in three at a heavier weight), hanzi
##                       in a line with Latin, and hanzi over a small Latin line
##   font_4_far.png      sign-sized lettering far away: letters 1 m (and 2 m, 1.5 m,
##                       0.6 m) tall seen from 40 m through the chase camera's lens, at
##                       the drawn weight and 1.4 times heavier
##   font_5_oblique.png  a sign with 2 m letters seen from the side, close: on top as
##                       write() makes it (all strokes in one plane: crossing outlines
##                       fight for depth), below with its `lift` (strokes stacked)
## Pages 1 to 3 are flat (orthographic, 100 pixels to the metre at 720 lines).
## SHOT_ONLY=latin,far limits the run to pages whose name contains one of the words.
## Quits by itself.

const SAMPLES: Array[String] = ["NEO TAIPEI", "NIGHT MARKET 250 M", "← MARKET STREET   LANTERN SKYWAY →", "SPEED 40"]
const SIGNS: Array[String] = ["台北", "夜市", "小吃", "牛肉", "豆花", "包子", "冰", "茶", "平安", "大吉", "入口", "出口", "東西南北", "山水", "龍"]
const GUIDE := Color("#3a2a6a")
const FAR_DISTANCE := 40.0

enum View { FLAT, FAR, OBLIQUE }

var _dir: String
var _only: PackedStringArray
var _cam: Camera3D
var _bufs: Dictionary = {}          # colour (html) -> WireBuf of the page being drawn
var _guides: PackedVector3Array = PackedVector3Array()


func _ready() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_only = only.split(",")
	add_child(Wire.basic_environment())
	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 500.0
	add_child(_cam)
	_cam.make_current()
	_run()


func _run() -> void:
	# name, what draws the page, where the camera stands
	var pages: Array = [
		["1_latin", _latin_page, View.FLAT],
		["2_hanzi", _hanzi_page, View.FLAT],
		["3_signs", _signs_page, View.FLAT],
		["4_far", _far_page, View.FAR],
		["5_oblique", _oblique_page, View.OBLIQUE],
	]
	for entry: Array in pages:
		var page_name: String = entry[0]
		if not _wanted(page_name):
			continue
		var page: Node3D = (entry[1] as Callable).call()
		add_child(page)
		_aim(entry[2])
		await _shoot(page_name)
		page.queue_free()
		await get_tree().process_frame
	get_tree().quit()


func _wanted(page_name: String) -> bool:
	if _only.is_empty():
		return true
	for word in _only:
		if page_name.contains(word):
			return true
	return false


func _aim(view: int) -> void:
	if view == View.FLAT:
		# the page fills the picture: 12.8 x 7.2 m
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = 7.2
		_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 10.0))
		return
	# the chase camera's lens
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.fov = 72.0
	if view == View.FAR:
		_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, FAR_DISTANCE))
	else:
		# 8 m in front of the near end of the sign, looking along it
		var eye := Vector3(-13.5, -1.4, 8.0)
		_cam.global_transform = Transform3D(Basis.looking_at(Vector3(-4.5, -0.1, 0.0) - eye, Vector3.UP), eye)


func _shoot(shot_name: String) -> void:
	for _i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("font_%s.png" % shot_name))


# --- drawing -------------------------------------------------------------------

# Text in the page plane; returns its width.
func _write(text: String, at: Vector2, height: float, color: Color, weight: float = StrokeFont.WEIGHT,
		align: int = StrokeFont.ALIGN_LEFT, tracking: float = 0.0, lift: float = 0.0) -> float:
	var key := color.to_html()
	if not _bufs.has(key):
		_bufs[key] = WireBuf.new()
	var buf: WireBuf = _bufs[key]
	return StrokeFont.write(buf, text, Transform3D(Basis.IDENTITY, Vector3(at.x, at.y, 0.0)), height, height * weight,
			WireBuf.LINE, align, tracking, lift)


func _guide(from: Vector2, to: Vector2) -> void:
	_guides.append(Vector3(from.x, from.y, -0.05))
	_guides.append(Vector3(to.x, to.y, -0.05))


func _frame(rect: Rect2) -> void:
	_guide(rect.position, Vector2(rect.end.x, rect.position.y))
	_guide(Vector2(rect.end.x, rect.position.y), rect.end)
	_guide(rect.end, Vector2(rect.position.x, rect.end.y))
	_guide(Vector2(rect.position.x, rect.end.y), rect.position)


# Everything drawn since the last call, as one node: a surface of paint per colour.
func _finish(node_name: String) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	var mesh := ArrayMesh.new()
	for key: String in _bufs:
		var buf: WireBuf = _bufs[key]
		buf.add_to(mesh, LevelMat.paint(Color.html(key), 2.4, 0.3))
	if mesh.get_surface_count() > 0:
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
	# guide lines: pairs of points, each a 1 px line just behind the page
	var guide_mat := Wire.material(GUIDE, 1.0)
	for i in range(0, _guides.size(), 2):
		root.add_child(Wire.instance(Wire.polyline(PackedVector3Array([_guides[i], _guides[i + 1]])), guide_mat))
	_bufs.clear()
	_guides.clear()
	return root


# --- pages ---------------------------------------------------------------------

func _latin_page() -> Node3D:
	var x := -6.15
	var y := 2.78
	var cap := 0.56
	for row: String in ["ABCDEFGHIJKLM", "NOPQRSTUVWXYZ", "0123456789 ←→↑↓↖↗", ".,:;!?-+/'\"&%#()<>=*"]:
		_guide(Vector2(-6.3, y), Vector2(6.3, y))
		_guide(Vector2(-6.3, y + cap), Vector2(6.3, y + cap))
		_write(row, Vector2(x, y), cap, LevelMat.ROAD, StrokeFont.WEIGHT, StrokeFont.ALIGN_LEFT, 0.14)
		y -= 0.84
	# the sample lines beside the set and below it
	_write(SAMPLES[0], Vector2(6.15, 2.72), 0.62, LevelMat.RAIL, StrokeFont.WEIGHT, StrokeFont.ALIGN_RIGHT)
	_write(SAMPLES[3], Vector2(6.15, 1.82), 0.62, LevelMat.PAD, StrokeFont.WEIGHT, StrokeFont.ALIGN_RIGHT)
	y -= 0.12
	_write(SAMPLES[1], Vector2(x, y), 0.5, LevelMat.POWER)
	y -= 0.72
	_write(SAMPLES[2], Vector2(x, y), 0.36, LevelMat.WHITE)
	y -= 0.6
	_write("THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG. 0123456789", Vector2(x, y), 0.24, LevelMat.CELL)
	y -= 0.4
	var all := " ".join(SAMPLES)
	for small: float in [0.16, 0.12, 0.08]:
		_write(all, Vector2(x, y), small, LevelMat.WHITE)
		y -= small + 0.12
	return _finish("Latin")


func _hanzi_page() -> Node3D:
	var chars: Array = StrokeFont.HANZI.keys()
	var per_row := 9
	var size := 1.12
	var pitch := Vector2(1.38, 1.72)
	var rows := ceili(float(chars.size()) / per_row)
	var top := 0.5 * rows * pitch.y - 0.1
	for i in chars.size():
		var ch: String = chars[i]
		@warning_ignore("integer_division")
		var cell := Vector2((i % per_row - 0.5 * (per_row - 1)) * pitch.x, top - (i / per_row) * pitch.y - size)
		_frame(Rect2(cell.x - 0.5 * size, cell.y, size, size))
		_write(ch, Vector2(cell.x, cell.y), size, LevelMat.RAIL if (i % 2) == 0 else LevelMat.ROAD, StrokeFont.WEIGHT_HANZI, StrokeFont.ALIGN_CENTER)
		_write("U+%04X" % ch.unicode_at(0), Vector2(cell.x, cell.y - 0.3), 0.15, LevelMat.WHITE, StrokeFont.WEIGHT, StrokeFont.ALIGN_CENTER)
	return _finish("Hanzi")


func _signs_page() -> Node3D:
	var colors: Array[Color] = [LevelMat.RAIL, LevelMat.POWER, LevelMat.ROAD, LevelMat.PAD, LevelMat.WARN, LevelMat.CELL, LevelMat.VIOLET]
	var size := 0.85
	var pad := 0.14
	var gap := 0.2
	var y := 2.55
	var index := 0
	for row: Array in [[0, 5], [5, 11], [11, 15]]:
		# width of the row, to centre it
		var widths: Array[float] = []
		var total := 0.0
		for k in range(row[0], row[1]):
			var text: String = SIGNS[k]
			var w := StrokeFont.measure(text, size, 0.3 if text.length() > 2 else 0.0) + 2.0 * pad
			widths.append(w)
			total += w
		total += gap * (widths.size() - 1)
		var x := -0.5 * total
		for k in range(row[0], row[1]):
			var text: String = SIGNS[k]
			var w := widths[k - int(row[0])]
			_frame(Rect2(x, y - pad, w, size + 2.0 * pad))
			# one sign in three at a heavier weight, to see what the strokes stand
			var weight := StrokeFont.WEIGHT_HANZI if index % 3 != 2 else 0.095
			_write(text, Vector2(x + 0.5 * w, y), size, colors[index % colors.size()], weight, StrokeFont.ALIGN_CENTER, 0.3 if text.length() > 2 else 0.0)
			x += w + gap
			index += 1
		y -= size + 2.0 * pad + gap
	# hanzi beside Latin at one height and one weight, and the way a street sign sets
	# them: the hanzi large, the Latin small beneath
	y += 0.24
	_write("夜市 NIGHT MARKET →", Vector2(-6.1, y), 0.5, LevelMat.WHITE, 0.085)
	_write("← 出口 EXIT", Vector2(6.1, y), 0.5, LevelMat.PAD, 0.085, StrokeFont.ALIGN_RIGHT)
	y -= 0.58
	_write("台北 TAIPEI 101   牛肉 BEEF NOODLES   豆花 & 冰   茶 40", Vector2(0.0, y), 0.3, LevelMat.POWER, 0.085, StrokeFont.ALIGN_CENTER)
	y -= 1.0
	var pairs: Array = [["夜市", "NIGHT MARKET"], ["寺", "TEMPLE"], ["花市", "FLOWER MARKET"], ["月光茶", "MOONLIGHT TEA"], ["出口", "EXIT"]]
	var board_widths: Array[float] = []
	var boards := 0.0
	for pair: Array in pairs:
		var w := maxf(StrokeFont.measure(pair[0], 0.52, 0.12), StrokeFont.measure(pair[1], 0.15)) + 0.3
		board_widths.append(w)
		boards += w + 0.3
	var x2 := -0.5 * (boards - 0.3)
	for i in pairs.size():
		var w := board_widths[i]
		_frame(Rect2(x2, y - 0.38, w, 1.02))
		_write(pairs[i][0], Vector2(x2 + 0.5 * w, y), 0.52, LevelMat.WHITE, 0.08, StrokeFont.ALIGN_CENTER, 0.12)
		_write(pairs[i][1], Vector2(x2 + 0.5 * w, y - 0.27), 0.15, LevelMat.WHITE, StrokeFont.WEIGHT, StrokeFont.ALIGN_CENTER)
		x2 += w + 0.3
	return _finish("Signs")


# Lettering on a plane 40 m in front of the camera (12 pixels to the metre at 720
# lines): letters 1 m and 2 m tall, each at the drawn weight and at a heavier one, and
# the whole font at 1 m.
func _far_page() -> Node3D:
	var latin := "   ".join(SAMPLES)
	var hanzi := " ".join(SIGNS)
	var x := -37.0
	var y := 25.0
	for bold: float in [1.0, 1.4]:
		_write("1 M  X%.1f" % bold, Vector2(-50.0, y), 1.0, LevelMat.CELL, StrokeFont.WEIGHT * bold)
		_write(latin, Vector2(x, y), 1.0, LevelMat.WHITE, StrokeFont.WEIGHT * bold)
		y -= 2.0
		_write(hanzi, Vector2(x, y), 1.0, LevelMat.RAIL, StrokeFont.WEIGHT_HANZI * bold)
		y -= 2.6
	y -= 1.4
	for bold: float in [1.0, 1.4]:
		_write("2 M  X%.1f" % bold, Vector2(-50.0, y), 1.0, LevelMat.CELL, StrokeFont.WEIGHT * bold)
		_write(SAMPLES[1] + "   ← MARKET STREET", Vector2(x, y), 2.0, LevelMat.WHITE, StrokeFont.WEIGHT * bold)
		y -= 3.6
		_write("台北 夜市 小吃 牛肉 豆花 包子 冰 茶 平安 大吉 入口 出口 龍", Vector2(x, y), 2.0, LevelMat.RAIL, StrokeFont.WEIGHT_HANZI * bold)
		y -= 4.4
	y += 0.6
	_write("1 M", Vector2(-50.0, y), 1.0, LevelMat.CELL)
	_write("ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789 .,:;!?-+/'\"&%#()<>=* ←→↑↓↖↗", Vector2(x, y), 1.0, LevelMat.ROAD)
	y -= 2.2
	_write("".join(StrokeFont.HANZI.keys()), Vector2(x, y), 1.0, LevelMat.POWER, StrokeFont.WEIGHT_HANZI, StrokeFont.ALIGN_LEFT, 0.1)
	y -= 3.2
	_write("1.5 M", Vector2(-50.0, y), 1.0, LevelMat.CELL)
	_write("".join(StrokeFont.HANZI.keys()), Vector2(x, y), 1.5, LevelMat.POWER, StrokeFont.WEIGHT_HANZI, StrokeFont.ALIGN_LEFT, 0.1)
	y -= 2.6
	_write("0.6 M", Vector2(-50.0, y), 1.0, LevelMat.CELL)
	_write(latin, Vector2(x, y), 0.6, LevelMat.WHITE)
	_write(hanzi, Vector2(x + 44.0, y), 0.6, LevelMat.RAIL, StrokeFont.WEIGHT_HANZI)
	return _finish("Far")


func _oblique_page() -> Node3D:
	var width := StrokeFont.measure("夜市 NIGHT MARKET", 2.0)
	_frame(Rect2(-0.5 * width - 0.4, -3.9, width + 0.8, 6.4))
	# the upper line as write() makes it by default (every stroke at z = 0), the lower
	# line with its strokes stacked 2 mm apart
	_write("夜市 NIGHT MARKET", Vector2(0.0, 0.0), 2.0, LevelMat.RAIL, 0.1, StrokeFont.ALIGN_CENTER)
	_write("夜市 NIGHT MARKET", Vector2(0.0, -3.4), 2.0, LevelMat.POWER, 0.1, StrokeFont.ALIGN_CENTER, 0.0, 0.002)
	return _finish("Oblique")
