extends SceneTree
## The parts around the physics: ChaseCamera (locked to the kart's up, never in the
## road or the kart), the model and effects (animate in every state without errors and
## show the right things), how a drift looks from the press to the end of its unwind
## (the hop, sparks from the landing, a view that never snaps), GameInput and PlayerDriver.

const DT := 1.0 / 120.0

var _fails: PackedStringArray = PackedStringArray()


func _check(ok: bool, msg: String) -> void:
	if not ok and _fails.size() < 24:
		_fails.append(msg)


func _initialize() -> void:
	var track := DemoTrack.build()
	_test_camera(track)
	_test_visuals(track)
	_test_drift_view()
	_test_input(track)
	if _fails.is_empty():
		print("TEST kart_view: PASS")
		quit(0)
	else:
		for f in _fails:
			print("  - ", f)
		print("TEST kart_view: FAIL %d problem(s)" % _fails.size())
		quit(1)


func _test_camera(track: TrackPath) -> void:
	var kart := Kart.new()
	kart.auto_tick = false
	kart.setup(track, track.length - 10.0, 0.0)
	# (inside _initialize() nothing is in the tree yet; kart and camera then work
	# through their local transforms, which is all this test needs)
	var cam := ChaseCamera.new(kart)
	cam.auto_update = false
	cam.snap()
	var ai := AIDriver.new(kart, track, 1.0, 2)
	# at rest: straight behind and above, looking at the kart
	var rel := kart.transform.affine_inverse() * cam.position
	_check(absf(rel.x) < 0.01 and rel.y > 1.5 and rel.y < 4.0 and rel.z > 4.0 and rel.z < 9.0, "camera at rest sits at %s in kart space" % str(rel))

	var min_up := 1.0
	var min_h := 1.0e9
	var min_dist := 1.0e9
	var max_dist := 0.0
	var max_angle := 0.0
	var min_world_up_y := 1.0
	var inverted_up := 1.0
	var max_fov := 0.0
	var seen_drift := false
	var ticks := 0
	var charged := false
	while kart.lap_times.size() < 1 and ticks < 120 * 60:
		if not charged and kart.s > 20.0 and kart.s < 25.0:
			charged = true
			for _i in 4:
				kart.add_battery(1)
		ai.update(DT)
		kart.tick(DT)
		cam.update(DT)
		ticks += 1
		var ct := cam.transform
		if not ct.origin.is_finite() or not ct.basis.x.is_finite():
			_check(false, "camera transform went non-finite at s = %.1f" % kart.s)
			break
		var cam_up := ct.basis.y
		min_up = minf(min_up, cam_up.dot(kart.up_dir))
		min_world_up_y = minf(min_world_up_y, cam_up.y)
		var to_kart := kart.pos + kart.up_dir * 0.6 - ct.origin
		var dist := to_kart.length()
		min_dist = minf(min_dist, dist)
		max_dist = maxf(max_dist, dist)
		max_angle = maxf(max_angle, rad_to_deg((-ct.basis.z).angle_to(to_kart)))
		var pr := track.project(ct.origin, kart.s - 6.0)
		if track.has_surface(pr.x) and absf(pr.y) < track.half_width_at(pr.x):
			min_h = minf(min_h, pr.z)
		if track.section_of(kart.s) == "inverted":
			inverted_up = minf(inverted_up, -cam_up.y)
		max_fov = maxf(max_fov, cam.fov)
		if kart.drift_dir != 0:
			seen_drift = true
	_check(kart.lap_times.size() == 1, "camera lap: the kart did not finish a lap")
	_check(min_up > 0.9, "camera up strayed from the kart's up (min dot %.3f)" % min_up)
	_check(min_world_up_y < -0.95, "camera never went upside down with the kart (min up.y %.2f)" % min_world_up_y)
	_check(inverted_up > 0.97, "on the upside-down stretch the camera's up must point at the ground (dot %.3f)" % inverted_up)
	_check(min_h >= 0.9, "camera came within %.2f m of the road surface" % min_h)
	_check(min_dist > 3.5 and max_dist < 12.0, "camera distance to the kart ranged %.1f .. %.1f m" % [min_dist, max_dist])
	_check(max_angle < 32.0, "the kart was up to %.0f deg off the camera axis" % max_angle)
	_check(max_fov > cam.base_fov + 6.0, "FOV never opened up with boost (max %.1f)" % max_fov)
	_check(seen_drift, "camera lap: the AI never drifted")
	print("  camera over one lap: up dot %.3f, clearance %.2f m, distance %.1f..%.1f m, kart within %.0f deg, FOV up to %.0f"
			% [min_up, min_h, min_dist, max_dist, max_angle, max_fov])

	# a respawn snaps the camera to the new place
	kart.respawn()
	var rel2 := kart.transform.affine_inverse() * cam.position
	_check(absf(rel2.x) < 0.05 and rel2.z > 4.0 and rel2.z < 9.0, "camera did not snap on respawn (%s in kart space)" % str(rel2))
	cam.free()
	kart.free()


func _test_visuals(track: TrackPath) -> void:
	var kart := Kart.new()
	kart.auto_tick = false
	kart.kart_color = Color("#ff4d6d")
	kart.setup(track, float(track.marks["climb"]) - 22.0, -4.0)
	_check(kart.model != null and kart.fx != null, "visuals: setup() did not build the model and effects")
	if kart.model == null or kart.fx == null:
		kart.free()
		return
	var hull: MeshInstance3D = kart.model.get_node("Body/Hull")
	_check(hull.mesh.get_surface_count() == 1, "visuals: hull mesh is empty")
	var col: Color = (hull.material_override as ShaderMaterial).get_shader_parameter("line_color")
	_check(col.is_equal_approx(Color("#ff4d6d")), "visuals: hull colour is %s" % str(col))
	kart.kart_color = Color("#7dff5a")
	col = (hull.material_override as ShaderMaterial).get_shader_parameter("line_color")
	_check(col.is_equal_approx(Color("#7dff5a")), "visuals: kart_color setter did not recolour the hull")
	_check(kart.model.get_node("Body/BatteryPack") != null, "visuals: no battery pack")

	var sparks: CPUParticles3D = kart.fx.get_node("SparksL")
	var trails: MeshInstance3D = kart.fx.get_node("Trails")
	var arcs: MeshInstance3D = kart.fx.get_node("Arcs")
	var flame: MeshInstance3D = kart.model.get_node("Body/FlameL")
	var spark_mat := sparks.material_override as ShaderMaterial
	_check(not sparks.emitting and not arcs.visible, "visuals: effects are on at rest")

	# drive the helix with the AI: drift through all three stages, then boost
	var ai := AIDriver.new(kart, track, 1.0, 2)
	kart.vel = kart.heading * 40.0
	var stage_colors: Dictionary = {}
	var saw_trail := false
	var saw_boost_flame := false
	var ticks := 0
	var plasma_ticks := 0
	while ticks < 120 * 8:
		ai.update(DT)
		# the pictures are what is checked here, not the driver: once PLASMA has shown for
		# a moment the drift is let go, wherever the driver would have taken it from there
		if kart.drift_stage == 3:
			plasma_ticks += 1
		if plasma_ticks > 12:
			kart.in_drift = false
		kart.tick(DT)
		if ticks % 2 == 0:
			kart.update_visuals(1.0 / 60.0)
			if kart.drift_dir != 0:
				_check(sparks.emitting, "visuals: no sparks while drifting")
				stage_colors[kart.drift_stage] = spark_mat.get_shader_parameter("tint")
				if kart.drift_stage >= 1 and trails.mesh.get_surface_count() > 0:
					saw_trail = true
			else:
				_check(not sparks.emitting, "visuals: sparks while not drifting")
			if kart.boost_time > 0.3 and flame.visible and flame.scale.z > 0.6:
				saw_boost_flame = true
		ticks += 1
		if kart.boost_time > 0.0 and kart.boost_time < 0.2:
			break
	_check(stage_colors.size() == 4, "visuals: saw spark colours for stages %s only" % str(stage_colors.keys()))
	if stage_colors.size() == 4:
		_check((stage_colors[1] as Color).is_equal_approx(Color("#3df2ff")), "visuals: SPARK sparks are %s" % str(stage_colors[1]))
		_check((stage_colors[2] as Color).is_equal_approx(Color("#ffe94a")), "visuals: SURGE sparks are %s" % str(stage_colors[2]))
		_check((stage_colors[3] as Color).is_equal_approx(Color("#ff4df0")), "visuals: PLASMA sparks are %s" % str(stage_colors[3]))
	_check(saw_trail, "visuals: no light trail during a staged drift")
	_check(saw_boost_flame, "visuals: no exhaust flame during the boost")

	# battery pack follows the charge; Overdrive shows arcs
	kart.setup(track, 5.0, 0.0)
	kart.add_battery(1)
	kart.update_visuals(1.0 / 60.0)
	var cells: Array = []
	for child in kart.model.body_root.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null and child.name != "Hull" and child.name != "BatteryPack" \
				and not String(child.name).begins_with("Flame"):
			cells.append(child)
	_check(cells.size() == KartModel.CELLS, "visuals: found %d battery cells" % cells.size())
	if cells.size() == KartModel.CELLS:
		var e: Array = []
		for c: MeshInstance3D in cells:
			e.append(float((c.material_override as ShaderMaterial).get_shader_parameter("energy")))
		# 30 %: the first cell full, the second half, the rest dark
		_check(float(e[0]) > 3.0 and float(e[1]) > 1.0 and float(e[1]) < float(e[0]) and float(e[2]) < 0.5 and float(e[4]) < 0.5,
				"visuals: cell brightness at 30 %% charge is %s" % str(e))
	for _i in 3:
		kart.add_battery(1)
	kart.in_throttle = 1.0
	kart.in_overdrive = true
	kart.tick(DT)
	kart.in_overdrive = false
	_check(kart.overdrive_active, "visuals: overdrive did not start")
	for _i in 30:
		kart.tick(DT)
		kart.tick(DT)
		kart.update_visuals(1.0 / 60.0)
	_check(arcs.visible and arcs.mesh.get_surface_count() > 0, "visuals: no arcs during Overdrive")
	_check(flame.visible, "visuals: no flame during Overdrive")
	_check(trails.mesh.get_surface_count() > 0, "visuals: no trail during Overdrive")

	# A drift on top of Overdrive must not white the kart out: sparks, flames, trail and
	# the stage-up burst are turned down while Overdrive runs, the hull is not hotter
	# than under a plain boost, and the same drift without Overdrive is as bright as ever.
	var hull_mat := hull.material_override as ShaderMaterial
	var flame_mat := flame.material_override as ShaderMaterial
	var trail_mat := trails.material_override as ShaderMaterial
	var burst_mat := (kart.fx.get_node("Burst") as CPUParticles3D).material_override as ShaderMaterial
	var seen: Dictionary = {}
	for od: bool in [true, false]:
		kart.overdrive_active = od
		kart.drift_dir = 1
		kart.drift_stage = 2
		kart.boost_time = 0.0 if od else 1.0
		for _i in 20:
			kart.update_visuals(1.0 / 60.0)
		kart.drift_stage_changed.emit(3)
		seen[od] = {"spark": float(spark_mat.get_shader_parameter("energy")), "flame": float(flame_mat.get_shader_parameter("energy")),
				"trail": float(trail_mat.get_shader_parameter("energy")), "burst": float(burst_mat.get_shader_parameter("energy")),
				"hull": float(hull_mat.get_shader_parameter("energy"))}
	kart.drift_dir = 0
	kart.drift_stage = 0
	kart.boost_time = 0.0
	var hot: Dictionary = seen[true]
	var plain: Dictionary = seen[false]
	print("  effect energies, drift at SURGE: in Overdrive %s, with a plain boost %s" % [str(hot), str(plain)])
	_check(float(hot["spark"]) <= 0.55 * float(plain["spark"]), "visuals: drift sparks are not turned down in Overdrive (%.2f against %.2f)" % [hot["spark"], plain["spark"]])
	_check(float(hot["flame"]) < 0.7 * float(plain["flame"]), "visuals: flames are not turned down in Overdrive (%.2f against %.2f)" % [hot["flame"], plain["flame"]])
	_check(float(hot["trail"]) < float(plain["trail"]), "visuals: the trail is not turned down in Overdrive")
	_check(float(hot["burst"]) < float(plain["burst"]), "visuals: the stage-up burst is not turned down in Overdrive")
	_check(float(hot["hull"]) <= 2.35, "visuals: the hull runs at energy %.2f in Overdrive (its lines bloom into each other above about 2.3)" % hot["hull"])
	_check(is_equal_approx(float(plain["spark"]), 5.2) and is_equal_approx(float(plain["burst"]), 4.5), "visuals: a drift without Overdrive lost its sparks (%s)" % str(plain))

	# jump, land, fall, respawn blink, rail hit: nothing may error
	kart.setup(track, float(track.marks["gap"]) - 20.0, 0.0)
	kart.vel = kart.heading * 50.0
	kart.in_throttle = 1.0
	for _i in 120:
		kart.tick(DT)
		kart.update_visuals(DT)
	kart.setup(track, float(track.marks["gap"]) - 5.0, 0.0)
	kart.in_throttle = 0.2
	var blinked := false
	for _i in 360:
		kart.tick(DT)
		kart.update_visuals(DT)
		if kart.respawning and not kart.model.visible:
			blinked = true
	_check(blinked, "visuals: the model does not blink while respawning")
	kart.setup(track, 8.0, 5.0)
	kart.heading = kart.heading.rotated(kart.up_dir, -0.6)
	kart.vel = kart.heading * 30.0
	for _i in 60:
		kart.tick(DT)
		kart.update_visuals(DT)
	_check(kart.model.visible, "visuals: model hidden after the respawn ended")
	_check(arcs.visible == kart.overdrive_active, "visuals: arcs left on")
	kart.free()

	# a simulation-only kart builds nothing
	var bare := Kart.new()
	bare.visuals_enabled = false
	bare.setup(track, 0.0, 0.0)
	_check(bare.model == null and bare.fx == null and bare.get_child_count() == 0, "visuals: visuals_enabled = false still built nodes")
	bare.update_visuals(DT)
	bare.free()


# One drift on a flat plane, seen through the model, the effects and the chase camera:
# press (hop), landing (sparks, slide building), a second of drift, release, unwind.
func _test_drift_view() -> void:
	var plane := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 300.0).straight(1500.0).build(false)
	var kart := Kart.new()
	kart.auto_tick = false
	kart.setup(plane, 300.0, 0.0)
	kart.vel = kart.heading * 40.0
	kart.in_throttle = 1.0
	var cam := ChaseCamera.new(kart)
	cam.auto_update = false
	for _i in 240:
		kart.tick(DT)
		kart.update_visuals(DT)
		cam.update(DT)
	var tune := kart.tuning
	var sparks: CPUParticles3D = kart.fx.get_node("SparksL")
	var body := kart.model.body_root
	var up := kart.up_dir
	var hop_ticks := int(ceil(tune.hop_time / DT - 1.0e-6))
	var release_tick := 180
	var cam_prev := -cam.transform.basis.z
	cam_prev = (cam_prev - up * cam_prev.dot(up)).normalized()
	var cam_yaw := 0.0
	var cam_step := 0.0
	var cam_jump := 0.0
	var cam_jump_at := 0
	var roll_prev := 0.0
	var roll_jump := 0.0
	var eye_prev := cam.position - kart.pos       # where the camera sits against the kart
	var eye_step := Vector3.ZERO
	var eye_jump := 0.0
	var hop_peak := 0.0
	var hop_peak_at := -1
	var body_yaw := 0.0
	var cam_at_landing := 0.0
	var screen_steady := 0.0
	var screen_prev := 0.0
	var screen_jump := 0.0
	var roll_drift := 0.0
	for i in release_tick + 180:
		kart.in_drift = i < release_tick
		kart.in_steer = 0.0 if i >= release_tick else (1.0 if i == 0 else 0.0)
		kart.tick(DT)
		kart.update_visuals(DT)
		cam.update(DT)
		# the hop is the kart's own: up for hop_time, down as the drift starts
		var lift := body.position.y
		if lift > hop_peak:
			hop_peak = lift
			hop_peak_at = i
		if i < hop_ticks - 1:
			_check(lift > 0.0, "drift view: the body is not off the ground %d ticks into the hop" % (i + 1))
			_check(not sparks.emitting, "drift view: sparks during the hop (tick %d)" % (i + 1))
		elif i >= hop_ticks - 1 and i < release_tick:
			_check(lift < 0.03, "drift view: the body is still %.2f m up after the hop (tick %d)" % [lift, i + 1])
			_check(sparks.emitting, "drift view: no sparks at tick %d (the hop lands at tick %d)" % [i + 1, hop_ticks])
		elif i > release_tick:
			_check(not sparks.emitting, "drift view: sparks after the release (tick %d)" % (i + 1))
		body_yaw = maxf(body_yaw, absf(body.rotation.y))
		# the camera's view direction, its roll and where it sits against the kart
		var cd := -cam.transform.basis.z
		cd = (cd - up * cd.dot(up)).normalized()
		var st := cam_prev.signed_angle_to(cd, -up)
		if absf(st - cam_step) > cam_jump:
			cam_jump = absf(st - cam_step)
			cam_jump_at = i + 1
		cam_step = st
		cam_yaw += st
		cam_prev = cd
		var roll := atan2(up.dot(cam.transform.basis.x), up.dot(cam.transform.basis.y))
		roll_jump = maxf(roll_jump, absf(roll - roll_prev))
		roll_prev = roll
		var eye := cam.position - kart.pos
		if i > 0:
			eye_jump = maxf(eye_jump, (eye - eye_prev - eye_step).length())
		eye_step = eye - eye_prev
		eye_prev = eye
		var on_screen := cd.signed_angle_to(kart.heading, -up)
		if i > 0:
			screen_jump = maxf(screen_jump, absf(on_screen - screen_prev))
		screen_prev = on_screen
		if i == hop_ticks - 1:
			cam_at_landing = cam_yaw
		if i == release_tick - 1:
			screen_steady = on_screen
			roll_drift = roll
	_check(absf(hop_peak - 0.22) < 0.02 and absi(hop_peak_at + 1 - hop_ticks / 2) <= 2,
			"drift view: the hop peaks at %.2f m on tick %d; expected 0.22 m half way through its %d ticks" % [hop_peak, hop_peak_at + 1, hop_ticks])
	_check(body_yaw < 1.0e-6, "drift view: the body is turned %.1f deg against the kart; the model must point where the nose points" % rad_to_deg(body_yaw))
	# no snap: the view direction never leaves its smooth course, the horizon does not flick, the eye does not hop
	_check(rad_to_deg(cam_jump) < 0.1, "drift view: the camera's view jumped %.3f deg in one tick (tick %d; press 1, landing %d, release %d)" % [rad_to_deg(cam_jump), cam_jump_at, hop_ticks, release_tick + 1])
	_check(rad_to_deg(roll_jump) < 0.15, "drift view: the camera's roll moved %.3f deg in one tick" % rad_to_deg(roll_jump))
	# (3 cm is the boost's pull-back setting off on the release tick, as after any boost)
	_check(eye_jump < 0.05, "drift view: the camera's place behind the kart jumped %.3f m in one tick" % eye_jump)
	_check(rad_to_deg(screen_jump) < 1.6, "drift view: the kart turned %.2f deg on screen in one tick" % rad_to_deg(screen_jump))
	# the view holds still while the kart hops and its nose swings in...
	_check(absf(rad_to_deg(cam_at_landing)) < 4.0, "drift view: the camera turned %.1f deg during the hop" % rad_to_deg(cam_at_landing))
	# ...and in the drift the kart is seen clearly angled into the turn, leaning with it
	_check(rad_to_deg(screen_steady) > 25.0 and rad_to_deg(screen_steady) < 60.0, "drift view: in a steady drift the kart is %.0f deg off the camera's axis (25 .. 60 wanted)" % rad_to_deg(screen_steady))
	_check(absf(roll_drift) > 0.03, "drift view: the camera does not lean in a drift (%.3f rad)" % roll_drift)
	# all of it gone again once the slide has unwound
	_check(absf(screen_prev) < deg_to_rad(8.0) and kart.drift_phase == Kart.PHASE_NONE, "drift view: 1.5 s after the release the kart is still %.0f deg off the camera's axis" % rad_to_deg(screen_prev))
	print("  a drift on screen: hop %.2f m; camera turned %.1f deg by the landing; kart %.0f deg off the camera's axis when steady; largest jump of the view %.3f deg per tick, of the kart on screen %.2f"
			% [hop_peak, rad_to_deg(cam_at_landing), rad_to_deg(screen_steady), rad_to_deg(cam_jump), rad_to_deg(screen_jump)])
	cam.free()
	kart.free()


func _test_input(track: TrackPath) -> void:
	GameInput.ensure_actions()
	var counts: Dictionary = {}
	for action in GameInput.ACTIONS:
		_check(InputMap.has_action(action), "input: action %s is missing" % action)
		counts[action] = InputMap.action_get_events(action).size()
		_check(int(counts[action]) >= 1, "input: action %s has no events" % action)
	GameInput.ensure_actions()
	for action in GameInput.ACTIONS:
		_check(InputMap.action_get_events(action).size() == int(counts[action]), "input: ensure_actions() twice duplicated %s" % action)
	_check(_has_key(&"accelerate", KEY_W) and _has_key(&"accelerate", KEY_UP), "input: accelerate needs W and Up")
	_check(_has_key(&"brake", KEY_S) and _has_key(&"brake", KEY_DOWN), "input: brake needs S and Down")
	_check(_has_key(&"steer_left", KEY_A) and _has_key(&"steer_right", KEY_D), "input: steering needs A / D")
	_check(_has_key(&"drift", KEY_SPACE) and _has_key(&"drift", KEY_SHIFT, KEY_LOCATION_LEFT), "input: drift needs Space and Left Shift")
	_check(_has_key(&"overdrive", KEY_E) and _has_key(&"overdrive", KEY_SHIFT, KEY_LOCATION_RIGHT), "input: overdrive needs E and Right Shift")
	_check(_has_key(&"respawn", KEY_R) and _has_key(&"pause", KEY_ESCAPE) and _has_key(&"pause", KEY_P)
			and _has_key(&"mute", KEY_M) and _has_key(&"fullscreen", KEY_F), "input: respawn / pause / mute / fullscreen keys")
	_check(_has_pad(&"accelerate") and _has_pad(&"brake") and _has_pad(&"steer_left") and _has_pad(&"drift")
			and _has_pad(&"overdrive") and _has_pad(&"respawn") and _has_pad(&"pause"), "input: gamepad bindings are missing")
	# left and right shift must not trigger each other's action
	var ls := InputEventKey.new()
	ls.physical_keycode = KEY_SHIFT
	ls.location = KEY_LOCATION_LEFT
	ls.pressed = true
	_check(ls.is_action(&"drift") and not ls.is_action(&"overdrive"), "input: Left Shift maps to drift only")
	var rs := InputEventKey.new()
	rs.physical_keycode = KEY_SHIFT
	rs.location = KEY_LOCATION_RIGHT
	rs.pressed = true
	_check(rs.is_action(&"overdrive") and not rs.is_action(&"drift"), "input: Right Shift maps to overdrive only")

	# PlayerDriver turns actions into kart inputs
	var kart := Kart.new()
	kart.visuals_enabled = false
	kart.setup(track, 5.0, 0.0)
	var drv := PlayerDriver.new(kart)
	drv.update(DT)
	_check(kart.in_throttle == 0.0 and kart.in_brake == 0.0 and kart.in_steer == 0.0 and not kart.in_drift and not kart.in_overdrive,
			"player: inputs are not zero with nothing pressed")
	Input.action_press(&"accelerate")
	Input.action_press(&"steer_right")
	Input.action_press(&"drift")
	drv.update(DT)
	_check(kart.in_throttle == 1.0 and kart.in_drift, "player: accelerate / drift not passed on")
	_check(kart.in_steer > 0.0 and kart.in_steer < 0.2, "player: a key press should wind the steering on, got %.2f at once" % kart.in_steer)
	var t_full := 0.0
	for i in 120:
		drv.update(DT)
		if kart.in_steer >= 1.0:
			t_full = (i + 2) * DT
			break
	_check(t_full > 0.08 and t_full < 0.3, "player: full lock after %.2f s" % t_full)
	Input.action_release(&"steer_right")
	Input.action_press(&"steer_left")
	for _i in 60:
		drv.update(DT)
	_check(kart.in_steer == -1.0, "player: steering did not swing to full left (%.2f)" % kart.in_steer)
	Input.action_release(&"steer_left")
	Input.action_release(&"accelerate")
	Input.action_release(&"drift")
	Input.action_press(&"brake")
	Input.action_press(&"overdrive")
	for _i in 60:
		drv.update(DT)
	_check(kart.in_steer == 0.0 and kart.in_throttle == 0.0 and kart.in_brake == 1.0 and kart.in_overdrive and not kart.in_drift,
			"player: release / brake / overdrive not passed on")
	Input.action_release(&"brake")
	Input.action_release(&"overdrive")
	drv.enabled = false
	drv.update(DT)
	_check(kart.in_brake == 0.0 and not kart.in_overdrive, "player: a disabled driver must write zeros")
	kart.free()


func _has_key(action: StringName, key: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> bool:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var k := ev as InputEventKey
			if k.physical_keycode == key and (location == KEY_LOCATION_UNSPECIFIED or k.location == location):
				return true
	return false


func _has_pad(action: StringName) -> bool:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
			return true
	return false
