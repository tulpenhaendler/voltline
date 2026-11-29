extends SceneTree
## The street of Neo Taipei (TaipeiStreet): that what is drawn is what TrackPath and
## TrackFork answer. The driving surface over every interval of both laps that has road
## and none over the gap, the two roads of the fork meeting without overlap and without
## a hole, rails exactly where the wall byte is WALL_RAIL, the alt lap's geometry on its
## branch only, a boost pad patch per placement on its own lap, a bar at every section
## start, lettering made of StrokeFont glyphs, paint above the road everywhere, the gate
## and the crash cushions clear of the driving corridor, the budgets, the build time
## and that two builds are the same.
##
##   Godot --headless --path . --script res://tests/test_level_taipei_street.gd

const MAX_TRIANGLES := 130000
const MAX_MESH_NODES := 14
const MAX_MULTIMESH_NODES := 6
const MAX_BUILD_MS := 400

var _fails: PackedStringArray = PackedStringArray()
var _level: Level
var _street: Node3D
var _main: TrackPath
var _alt: TrackPath
var _fork: TrackFork
var _from: int = 0                 # the alt branch: first interval and one past the last
var _to: int = 0
var _surface: TriGrid              # the driving surfaces of both laps
var _alt_surface: PackedVector3Array


func _check(ok: bool, what: String) -> void:
	if not ok and _fails.size() < 40:
		_fails.append(what)


## Triangles in a grid of cells, for "what is under this point".
class TriGrid:
	const CELL := 2.0
	var verts := PackedVector3Array()
	var cells: Dictionary = {}

	func add(tris: PackedVector3Array) -> void:
		var base := verts.size()
		verts.append_array(tris)
		for k in range(0, tris.size() - 2, 3):
			var lo := (tris[k].min(tris[k + 1]).min(tris[k + 2]) / CELL).floor()
			var hi := (tris[k].max(tris[k + 1]).max(tris[k + 2]) / CELL).floor()
			for x in range(int(lo.x), int(hi.x) + 1):
				for y in range(int(lo.y), int(hi.y) + 1):
					for z in range(int(lo.z), int(hi.z) + 1):
						var key := Vector3i(x, y, z)
						var lst: PackedInt32Array = cells.get(key, PackedInt32Array())
						lst.append(base + k)
						cells[key] = lst

	## Distance from `from` to the first triangle the segment from -> to meets; -1 if none.
	func hit(from: Vector3, to: Vector3) -> float:
		var lo := (from.min(to) / CELL).floor()
		var hi := (from.max(to) / CELL).floor()
		var best := -1.0
		for x in range(int(lo.x), int(hi.x) + 1):
			for y in range(int(lo.y), int(hi.y) + 1):
				for z in range(int(lo.z), int(hi.z) + 1):
					var found: Variant = cells.get(Vector3i(x, y, z))
					if found == null:
						continue
					var lst: PackedInt32Array = found
					for k in lst:
						var p: Variant = Geometry3D.segment_intersects_triangle(from, to, verts[k], verts[k + 1], verts[k + 2])
						if p != null:
							var d := from.distance_to(p as Vector3)
							if best < 0.0 or d < best:
								best = d
		return best


## Points, for "is this corner in the mesh" (to a centimetre or two).
class PointSet:
	var keys: Dictionary = {}

	func add(points: PackedVector3Array) -> void:
		for p in points:
			keys[Vector3i((p * 100.0).round())] = true

	func has(p: Vector3) -> bool:
		var c := Vector3i((p * 100.0).round())
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					if keys.has(c + Vector3i(dx, dy, dz)):
						return true
		return false


func _initialize() -> void:
	_level = Level.new()
	_level.level_id = LevelCatalog.NEO_TAIPEI
	root.add_child(_level)
	_level.build()
	_street = _level.track_root
	_main = _level.track
	_check(_street != null and _street.name == "Track" and _street.get_parent() == _level, "level.track_root is not the street's node")
	_check(_main.forks.size() == 1, "the lap has %d forks, this test is written for one" % _main.forks.size())
	if _street == null or _main.forks.size() != 1 or _street.get_node_or_null("Road") == null:
		_check(false, "there is no street to test")
	else:
		_fork = _main.forks[0]
		_alt = _fork.alt
		_from = int(floor(_fork.split_s / _alt.ds + 1.0e-4))
		_to = int(ceil(_fork.merge_alt / _alt.ds - 1.0e-4))
		_test_surface()
		_test_zones()
		_test_alt_range()
		_test_rails()
		_test_pads()
		_test_paint()
		_test_props()
		_test_budget()
	_level.free()
	if _fails.is_empty():
		print("TEST level_taipei_street: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  FAIL ", f)
		print("TEST level_taipei_street: FAIL (%d)" % _fails.size())
		quit(1)


func _verts(node_name: String, surface_name: String = "") -> PackedVector3Array:
	var out := PackedVector3Array()
	var node := _street.get_node_or_null(node_name) as MeshInstance3D
	if node == null or node.mesh == null:
		return out
	var mesh := node.mesh as ArrayMesh
	for si in mesh.get_surface_count():
		if surface_name != "" and mesh.surface_get_name(si) != surface_name:
			continue
		out.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return out


# Road under every interval of both laps that has road, nothing under the gap.
func _test_surface() -> void:
	var road := _street.get_node("Road") as MeshInstance3D
	var names: Array[String] = []
	for si in road.mesh.get_surface_count():
		names.append((road.mesh as ArrayMesh).surface_get_name(si))
	_check(names == ["main", "alt", "deck"], "Road's surfaces are %s, not main, alt, deck" % str(names))
	_alt_surface = _verts("Road", "alt")
	_surface = TriGrid.new()
	_surface.add(_verts("Road", "main"))
	_surface.add(_alt_surface)
	var missing := 0
	var extra := 0
	var first := ""
	var gaps := 0
	for lap: int in [0, 1]:
		var t := _main if lap == 0 else _alt
		var i0 := 0 if lap == 0 else _from
		var i1 := t.count if lap == 0 else _to
		for i in range(i0, i1):
			var s := (i + 0.5) * t.ds
			var up := t.up_at(s)
			var p := t.to_world(s, 0.3, 0.0)
			if t.has_surface(s):
				# a triangle within 5 cm below the road's own surface
				var d := _surface.hit(p + up * 0.03, p - up * 0.05)
				if d < 0.0:
					missing += 1
					if first == "":
						first = "lap %d s=%.1f" % [lap, s]
			else:
				gaps += 1
				if _surface.hit(p + up * 0.5, p - up * 1.5) >= 0.0:
					extra += 1
	_check(missing == 0, "%d intervals with road have no surface triangle under the centre line (first: %s)" % [missing, first])
	_check(gaps >= 10, "the alt lap has no gap to test (%d intervals)" % gaps)
	_check(extra == 0, "%d intervals of the gap have a surface" % extra)


# The overlap zones: the alt road is not drawn over the main road, and there is no
# hole between the two.
func _test_zones() -> void:
	var side := _fork.side
	# main samples of the two zones, to find where an alt triangle is on the main lap
	var near: PackedInt32Array = PackedInt32Array()
	for zone: Vector2 in [Vector2(_fork.split_s, _fork.gore_main), Vector2(_fork.join_main, _fork.merge_main)]:
		for i in range(int(zone.x / _main.ds) - 2, int(zone.y / _main.ds) + 3):
			near.append(i)
	var doubled := 0
	for k in range(0, _alt_surface.size() - 2, 3):
		var c := (_alt_surface[k] + _alt_surface[k + 1] + _alt_surface[k + 2]) / 3.0
		var best := -1
		var best_d := 400.0
		for i in near:
			var d := c.distance_squared_to(_main.pos[i])
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			continue
		var on := _main.project(c, best * _main.ds)
		if absf(on.y) < _main.half_width_at(on.x) - 0.02 and absf(on.z) < 0.3:
			doubled += 1
	_check(doubled == 0, "%d triangles of the alt road lie on the main road's surface" % doubled)

	var holes := 0
	var probes := 0
	var first := ""
	for zone: Vector2 in [Vector2(_fork.split_s, _fork.gore_alt), Vector2(_fork.join_alt, _fork.merge_alt)]:
		var s := zone.x + 1.0
		while s <= zone.y - 1.0:
			var hw := _alt.half_width_at(s)
			var seam := clampf(_fork.alt_inner_edge(s), -hw, hw)      # towards the alt road's inner side
			var up := _alt.up_at(s)
			for off: float in [-0.05, -0.025, 0.025, 0.05]:
				var u := seam + off
				if u < -hw + 0.01:
					continue
				var p := _alt.to_world(s, u * -side, 0.0)
				probes += 1
				if _surface.hit(p + up * 0.03, p - up * 0.07) < 0.0:
					holes += 1
					if first == "":
						first = "alt s=%.1f, %.3f m from the seam" % [s, off]
			s += 1.0
	_check(probes > 200, "only %d probes across the seam" % probes)
	_check(holes == 0, "%d of %d probes across the seam of the two roads find no surface (first: %s)" % [holes, probes, first])


# Everything of the alt lap's own surface and pads lies on its branch.
func _test_alt_range() -> void:
	_check(_alt_surface.size() >= (_to - _from) * 12, "the alt branch has %d surface vertices for %d intervals" % [_alt_surface.size(), _to - _from])
	for which: String in ["surface", "pads"]:
		var pts := _alt_surface if which == "surface" else _verts("PadsAlt")
		_check(not pts.is_empty(), "the alt lap has no %s" % which)
		var hint := _fork.split_s
		var lo := INF
		var hi := -INF
		var wide := 0.0
		for p in pts:
			var c := _alt.project(p, hint)
			hint = c.x
			lo = minf(lo, c.x)
			hi = maxf(hi, c.x)
			wide = maxf(wide, absf(c.y) - _alt.half_width_at(c.x))
		_check(lo >= _fork.split_s - 1.0 and hi <= _fork.merge_alt + 1.0,
				"the alt lap's %s runs from s=%.1f to %.1f, its branch from %.1f to %.1f" % [which, lo, hi, _fork.split_s, _fork.merge_alt])
		_check(wide < 0.02, "the alt lap's %s reaches %.2f m beyond its road's edge" % [which, wide])


# Rails exactly on the intervals whose wall byte is WALL_RAIL, at TrackPath.rail_out().
func _test_rails() -> void:
	var rails := _verts("Rails")
	var have := PointSet.new()
	have.add(rails)
	var want := 0
	var absent := 0
	var soft := 0
	var open := 0
	var flared := 0
	for lap: int in [0, 1]:
		var t := _main if lap == 0 else _alt
		var i0 := 0 if lap == 0 else _from
		var i1 := t.count if lap == 0 else _to
		for i in range(i0, i1):
			var j := (i + 1) % t.count
			for side: int in [-1, 1]:
				var flag := t.wall_l[i] if side < 0 else t.wall_r[i]
				if flag == TrackPath.WALL_SOFT:
					soft += 1
				elif flag == TrackPath.WALL_NONE and t.surface[i] != 0:
					open += 1
				if flag != TrackPath.WALL_RAIL:
					continue
				want += 1
				if t.rail_out(i, side) > 1.0:
					flared += 1
				var top0 := t.pos[i] + t.right[i] * ((t.half_width[i] + t.rail_out(i, side)) * side) + t.up[i] * TaipeiStreet.RAIL_HEIGHT
				var top1 := t.pos[j] + t.right[j] * ((t.half_width[j] + t.rail_out(j, side)) * side) + t.up[j] * TaipeiStreet.RAIL_HEIGHT
				if not (have.has(top0) and have.has(top1)):
					absent += 1
	@warning_ignore("integer_division")
	var tris := rails.size() / 3
	_check(soft > 100 and open > 100 and flared > 0, "the laps have %d soft, %d open and %d flared rail intervals: nothing to tell apart" % [soft, open, flared])
	_check(absent == 0, "%d of %d railed intervals have no rail where TrackPath puts it" % [absent, want])
	# four triangles a railed interval, so with every one of them there, there is none elsewhere
	_check(tris == want * 4, "the rails have %d triangles, %d railed intervals need %d" % [tris, want, want * 4])
	var rails_node := _street.get_node_or_null("Rails") as MeshInstance3D
	_check(rails_node != null and rails_node.mesh.get_surface_count() >= 8, "the rails are not coloured by section")
	# posts: on the rail line, as many tints as posts, each the colour of a section
	var posts := _street.get_node_or_null("Posts") as MultiMeshInstance3D
	_check(posts != null, "no rail posts")
	if posts != null:
		var origins: PackedVector3Array = posts.get_meta("origins", PackedVector3Array())
		var tints: PackedColorArray = posts.get_meta("tints", PackedColorArray())
		_check(posts.multimesh.instance_count == origins.size() and origins.size() == tints.size() and origins.size() > want / 20,
				"%d posts, %d origins, %d tints for %d railed intervals" % [posts.multimesh.instance_count, origins.size(), tints.size(), want])
		var foot := PointSet.new()
		foot.add(rails)
		var off := 0
		for o in origins:
			if not foot.has(o):
				off += 1
		_check(off == 0, "%d posts do not stand on a rail's line" % off)
		var known: Dictionary = {}
		for mark: String in TaipeiStreet.RAIL_COLORS:
			known[(TaipeiStreet.RAIL_COLORS[mark][1] as Color).to_html(false)] = true
		var strange := 0
		for c in tints:
			if not known.has(c.to_html(false)):
				strange += 1
		_check(strange == 0, "%d posts are tinted in no section's colour" % strange)
	# the OpenGL renderer needs instance colours wherever a MultiMesh has custom data
	for child in _street.get_children():
		if child is MultiMeshInstance3D:
			var mm := (child as MultiMeshInstance3D).multimesh
			_check(mm != null and mm.instance_count > 0, "MultiMesh %s is empty" % child.name)
			if mm != null and mm.use_custom_data:
				_check(mm.use_colors, "MultiMesh %s has custom data without instance colours" % child.name)


# One patch per boost pad, on the lap the pad is on.
func _test_pads() -> void:
	var sets: Array[PointSet] = [PointSet.new(), PointSet.new()]
	var counts: Array[int] = [0, 0]
	var names: Array[String] = ["Pads", "PadsAlt"]
	for k in 2:
		var v := _verts(names[k])
		sets[k].add(v)
		counts[k] = v.size()
	var want: Array[int] = [0, 0]
	for pad: Dictionary in _level.boost_pads:
		var lap := 1 if pad.has("fork") else 0
		var t := _alt if lap == 1 else _main
		var s0: float = pad["s0"]
		var s1: float = pad["s1"]
		var x: float = pad["x"]
		var hw: float = pad["half_width"]
		want[lap] += maxi(1, int(ceil(s1 - s0))) * 6
		for corner: Vector2 in [Vector2(s0, x - hw), Vector2(s0, x + hw), Vector2(s1, x - hw), Vector2(s1, x + hw)]:
			var p := t.to_world(corner.x, corner.y, TrackMesher.PAD_H)
			_check(sets[lap].has(p), "the pad at s=%.0f on lap %d has no corner at %s in %s" % [s0, lap, str(corner), names[lap]])
			_check(not sets[1 - lap].has(p), "the pad at s=%.0f on lap %d is also in %s" % [s0, lap, names[1 - lap]])
	_check(want[0] > 0 and want[1] > 0, "pads on both laps expected")
	_check(counts == want, "pad meshes have %s vertices, the placements need %s" % [str(counts), str(want)])


# A bar at every section start, names in StrokeFont, kerbs on the bends, paint above the road.
func _test_paint() -> void:
	var node := _street.get_node_or_null("Paint") as MeshInstance3D
	_check(node != null, "no paint")
	if node == null:
		return
	var verts := _verts("Paint")
	var grid := TriGrid.new()
	grid.add(verts)
	var corners := PointSet.new()
	corners.add(verts)
	var laps: Array[TrackPath] = [_main, _alt]
	var pens: Array[StreetPaint] = [StreetPaint.new(), StreetPaint.new()]
	pens[0].on(_main, 0)
	pens[1].on(_alt, 1)

	# bars
	var bars: Array = node.get_meta("bars", [])
	var starts: Array[Vector2] = []            # (lap, s)
	for sec: Dictionary in _level.sections:
		starts.append(Vector2(0, float(sec["s0"])))
	for mk: Dictionary in _alt.sorted_marks():
		if not _main.marks.has(mk["name"]):
			starts.append(Vector2(1, float(mk["s"])))
	_check(starts.size() == _level.sections.size() + 1, "the alt lap should have one section of its own")
	for st in starts:
		var lap := int(st.x)
		var found: Dictionary = {}
		for bar: Dictionary in bars:
			if int(bar["lap"]) == lap and absf(float(bar["s"]) - st.y) < 0.01:
				found = bar
		_check(not found.is_empty(), "no bar at the section start s=%.1f of lap %d" % [st.y, lap])
		if found.is_empty():
			continue
		# paint is really there: just past the bar's first edge, off the middle of the road
		var t := laps[lap]
		var s := st.y + (StreetPaint.BAR * 0.5 if st.y > 0.5 else 1.8)
		var x := (float(found["x0"]) + float(found["x1"])) * 0.5 + 0.37
		var up := t.up_at(s)
		var p := t.to_world(s, x, 0.0)
		var d := grid.hit(p + up * 0.5, p - up * 0.1)
		_check(d > 0.3 and d < 0.5, "no paint on the bar at s=%.1f of lap %d (hit %.2f)" % [st.y, lap, d])

	# words: every character a StrokeFont glyph, every stroke of it in the mesh
	var words: Array = node.get_meta("words", [])
	var texts: Dictionary = {}
	var strokes := 0
	for w: Dictionary in words:
		var txt: String = w["text"]
		texts[txt] = true
		var ok := not txt.strip_edges().is_empty()
		for ch in txt:
			ok = ok and StrokeFont.has(ch)
		_check(ok, "'%s' is not made of StrokeFont glyphs" % txt)
		var lap := int(w["lap"])
		var height: float = w["height"]
		var lost := 0
		for q: PackedVector2Array in StrokeFont.quads(txt, height, height * StreetPaint.TEXT_WEIGHT, StrokeFont.ALIGN_CENTER):
			strokes += 1
			if not corners.has(pens[lap].at(float(w["s"]) + q[0].y * StreetPaint.TEXT_STRETCH, float(w["x"]) + q[0].x)):
				lost += 1
		_check(lost == 0, "%d strokes of '%s' are not in the paint" % [lost, txt])
	_check(strokes > 300, "only %d strokes of lettering" % strokes)
	var names: Dictionary = _level.placements["section_names"]
	for mark: String in names:
		var title := String(names[mark]).to_upper()
		var written := texts.has(title)
		if not written:
			written = true
			for part in title.split(" ", false):
				written = written and texts.has(part)
		_check(written, "the name of section '%s' is not on the road" % mark)

	# kerbs: one on the inside of every bend, with paint on it
	var kerbs: Array = node.get_meta("kerbs", [])
	var layout: Dictionary = TaipeiLayout.lap()
	var bends := 0
	for lap: int in [0, 1]:
		var t := laps[lap]
		for bd: Dictionary in layout["bends" if lap == 0 else "alt_bends"]:
			var s0: float = bd["s0"]
			var s1: float = bd["s1"]
			if lap == 1 and (s0 < _fork.split_s - 1.0 or s1 > _fork.merge_alt + 1.0):
				continue
			bends += 1
			var found: Dictionary = {}
			for kb: Dictionary in kerbs:
				if int(kb["lap"]) == lap and absf(float(kb["s0"]) - s0) < 0.01:
					found = kb
			_check(not found.is_empty(), "no kerb on bend '%s' of lap %d" % [bd["name"], lap])
			if found.is_empty():
				continue
			var mid := (s0 + s1) * 0.5
			var inside: int = found["side"]
			_check((t.curv_yaw_at(mid) > 0.0) == (inside < 0), "the kerb of bend '%s' is on the outside" % bd["name"])
			var p := t.to_world(mid, inside * (t.half_width_at(mid) - StreetPaint.KERB_INSET - 0.45), 0.0)
			var up := t.up_at(mid)
			var d := grid.hit(p + up * 0.5, p - up * 0.1)
			_check(d > 0.25 and d < 0.5, "no paint on the kerb of bend '%s' of lap %d (hit %.2f)" % [bd["name"], lap, d])
	_check(bends >= 20, "only %d bends" % bends)

	# paint lies above the road's mesh wherever the road twists, banks, climbs or loops
	# (in the barrel roll the mesh's flat triangles stand up to 6 cm off the true surface
	# either way, and the paint is lifted by as much: up to 17 cm over the lower ones)
	var low := 0
	var high := 0
	var lowest := 1.0
	var where := ""
	for lap: int in [0, 1]:
		var t := laps[lap]
		var i0 := 0 if lap == 0 else _from
		var i1 := t.count if lap == 0 else _to
		for i in range(i0, i1):
			var s := (i + 0.37) * t.ds
			if not t.has_surface(s) or not t.has_surface(s + 0.5):
				continue
			var hw := t.half_width_at(s)
			var up := t.up_at(s)
			for f: float in [-0.8, -0.3, 0.2, 0.7]:
				var p := pens[lap].at(s, hw * f)
				var d := _surface.hit(p, p - up * 0.4)
				if d < 0.0:
					d = 1.0
				if d < 0.02:
					low += 1
				elif d > 0.2:
					high += 1
				if d < lowest:
					lowest = d
					where = "lap %d s=%.1f" % [lap, s]
	_check(low == 0, "paint would lie less than 2 cm above the road in %d places (lowest %.3f m at %s)" % [low, lowest, where])
	_check(high == 0, "paint would lie more than 20 cm above the road in %d places" % high)


# The gate, its lanterns and the crash cushions keep out of the driving corridor.
func _test_props() -> void:
	for nm: String in ["Gate", "Noses", "Banks"]:
		_check(_street.get_node_or_null(nm) is MeshInstance3D, "no %s" % nm)
	var gate := _street.get_node_or_null("Gate")
	if gate != null:
		var rep := TaipeiKit.corridor_report(gate)
		_check(int(rep["hits"]) == 0 and int(rep["probes"]) > 1000, "the gate is in the corridor: %s" % str(rep))
		var box := (gate as MeshInstance3D).mesh.get_aabb()
		var hw := _main.half_width_at(0.0)
		_check(box.position.x < -hw - TaipeiKit.CORRIDOR_SIDE and box.end.x > hw + TaipeiKit.CORRIDOR_SIDE and box.end.y > 12.0,
				"the gate does not span the start line: %s" % str(box))
	var noses := _street.get_node_or_null("Noses")
	if noses != null:
		var rep := TaipeiKit.corridor_report(noses)
		_check(int(rep["hits"]) == 0 and int(rep["probes"]) > 500, "a crash cushion is in the corridor: %s" % str(rep))
		# one in each wedge: between the two roads, near the gore and near the join
		var box := (noses as MeshInstance3D).mesh.get_aabb()
		var a := _main.pos_at(_fork.gore_main)
		var b := _main.pos_at(_fork.join_main)
		_check(box.grow(30.0).has_point(a) and box.grow(30.0).has_point(b) and box.get_longest_axis_size() > a.distance_to(b) - 60.0,
				"the crash cushions are not at the two noses of the fork")
	var lanterns := _street.get_node_or_null("GateLanterns") as MultiMeshInstance3D
	_check(lanterns != null, "the gate has no lanterns")
	if lanterns != null:
		var inside := 0
		for o: Vector3 in lanterns.get_meta("origins", PackedVector3Array()):
			if TaipeiKit.in_corridor(o) or TaipeiKit.in_corridor(o - Vector3(0, 2.8, 0)):
				inside += 1
		_check(inside == 0, "%d lanterns of the gate hang in the corridor" % inside)
	var bollards := _street.get_node_or_null("Bollards") as MultiMeshInstance3D
	_check(bollards != null, "no bollards along the open edges")
	if bollards != null:
		var origins: PackedVector3Array = bollards.get_meta("origins", PackedVector3Array())
		var hints: Dictionary = TaipeiLayout.drive_hints(_alt)
		var open_m := 0.0
		for run: Dictionary in hints["no_rail"]:
			open_m += float(run["s1"]) - float(run["s0"])
		_check(origins.size() >= int(open_m * 2.0 / TaipeiStreet.BOLLARD_STEP) - 8 and origins.size() <= int(open_m * 2.0 / TaipeiStreet.BOLLARD_STEP) + 4,
				"%d bollards along %.0f m of road without rails" % [origins.size(), open_m])


# Budgets, build time, and that two builds are the same.
func _test_budget() -> void:
	var meshes := 0
	var multis := 0
	var tris := 0
	var stack: Array[Node] = [_street]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			meshes += 1
			tris += Level._mesh_tris((n as MeshInstance3D).mesh)
		elif n is MultiMeshInstance3D:
			multis += 1
			var mm := (n as MultiMeshInstance3D).multimesh
			tris += Level._mesh_tris(mm.mesh) * mm.instance_count
		for c in n.get_children():
			stack.append(c)
	var best_ms := 1.0e9
	var sums: Array[int] = []
	for k in 3:
		var t0 := Time.get_ticks_usec()
		var again := TaipeiStreet.build(_level)
		best_ms = minf(best_ms, (Time.get_ticks_usec() - t0) / 1000.0)
		sums.append(_checksum(again))
		again.free()
	print("  street: %d triangles, %d meshes, %d multimeshes, built in %.0f ms" % [tris, meshes, multis, best_ms])
	_check(tris <= MAX_TRIANGLES and tris > 40000, "%d triangles (budget %d)" % [tris, MAX_TRIANGLES])
	_check(meshes <= MAX_MESH_NODES, "%d MeshInstance3D (budget %d)" % [meshes, MAX_MESH_NODES])
	_check(multis <= MAX_MULTIMESH_NODES, "%d MultiMeshInstance3D (budget %d)" % [multis, MAX_MULTIMESH_NODES])
	_check(best_ms < MAX_BUILD_MS, "the street takes %.0f ms to build (budget %d)" % [best_ms, MAX_BUILD_MS])
	_check(sums[0] == _checksum(_street) and sums[1] == sums[0] and sums[2] == sums[0], "two builds of the street differ: %s" % str(sums))


# Everything a build decides: every vertex with its colour, every instance of a MultiMesh.
func _checksum(node: Node) -> int:
	var parts: Array = []
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		parts.append(String(n.name))
		if n is MeshInstance3D:
			var mesh := (n as MeshInstance3D).mesh
			for si in mesh.get_surface_count():
				var arr := mesh.surface_get_arrays(si)
				parts.append(hash(arr[Mesh.ARRAY_VERTEX]))
				parts.append(hash(arr[Mesh.ARRAY_TEX_UV2]))
		elif n is MultiMeshInstance3D:
			parts.append((n as MultiMeshInstance3D).multimesh.instance_count)
			parts.append(hash(n.get_meta("origins", PackedVector3Array())))
			parts.append(hash(n.get_meta("tints", PackedColorArray())))
		var kids := n.get_children()
		kids.reverse()
		for c in kids:
			stack.append(c)
	return hash(parts)
