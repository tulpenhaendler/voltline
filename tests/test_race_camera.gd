extends SceneTree
## The chase camera over a whole autopilot lap of the real main scene, headless. Every
## tick: where the kart's centre lands on screen (normalised device coordinates, 16:9),
## how big it is compared with the unboosted framing, and how far the lens is above the
## road it is over. Then a manual respawn and a reverse.
## Prints the extremes per section and fails if the kart leaves the frame, the lens
## dips under 0.5 m, or the kart shrinks below two thirds of its normal size (it was
## 61 % under a pad boost on top of Overdrive, too small on a 7 inch screen).

const MIN_SIZE := 0.66

const DT := 1.0 / 120.0
const ASPECT := 16.0 / 9.0

var _fails: PackedStringArray = PackedStringArray()


class BrakeDriver extends RefCounted:
	var kart: Kart
	func update(_dt: float) -> void:
		kart.in_throttle = 0.0
		kart.in_brake = 1.0
		kart.in_steer = 0.0
		kart.in_drift = false
		kart.in_overdrive = false

func _initialize() -> void:
	_run.call_deferred()

func _ndc(cam: Camera3D, p: Vector3) -> Vector3:
	var q := cam.global_transform.affine_inverse() * p
	var t := tan(deg_to_rad(cam.fov) * 0.5)
	if q.z > -0.01:
		return Vector3(9.0, 9.0, q.z)
	return Vector3(q.x / (-q.z * t * ASPECT), q.y / (-q.z * t), -q.z)

func _run() -> void:
	await process_frame
	OS.set_environment("VOLTLINE_AUTOPILOT", "1")
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for _i in 3:
		await process_frame
	var race: RaceManager = main.get("race")
	var cam: ChaseCamera = main.get("camera")
	var hud: Hud = main.get("hud")
	var p: Kart = race.player
	var track := race.track
	main.call(&"start_race")
	cam.auto_update = false
	var base_scale := 1.0 / (cam.distance * tan(deg_to_rad(cam.base_fov) * 0.5))
	var stats := {}          # section -> [min_x, max_x, min_y, max_y, min_clear, min_size, max_fov]
	var order: Array = []
	var worst_size := 9.0
	var worst_size_note := ""
	for _i in int(75.0 / DT):
		race.tick(DT)
		hud.advance(DT)
		p.update_visuals(DT)
		cam.update(DT)
		if race.state != RaceManager.State.RACING:
			continue
		var n := _ndc(cam, p.global_position + p.up_dir * 0.6)
		var eye := cam.global_position
		var pr := track.project(eye, p.s - cam.distance)
		var clear := pr.z if (track.has_surface(pr.x) and absf(pr.y) < track.half_width_at(pr.x) + 2.0) else 99.0
		var size := (1.0 / (n.z * tan(deg_to_rad(cam.fov) * 0.5))) / base_scale
		var sec := track.section_of(p.s)
		if not stats.has(sec):
			stats[sec] = [9.0, -9.0, 9.0, -9.0, 99.0, 9.0, 0.0]
			order.append(sec)
		var st: Array = stats[sec]
		st[0] = minf(st[0], n.x); st[1] = maxf(st[1], n.x)
		st[2] = minf(st[2], n.y); st[3] = maxf(st[3], n.y)
		st[4] = minf(st[4], clear); st[5] = minf(st[5], size); st[6] = maxf(st[6], cam.fov)
		if size < worst_size:
			worst_size = size
			worst_size_note = "s=%.0f %s boost x%.2f%s fov %.1f" % [p.s, sec, p.boost_factor, " OD" if p.overdrive_active else "", cam.fov]
		if p.lap >= 2 and p.s > 120.0:
			break
	print("section            kart x on screen     kart y on screen     lens over road   smallest kart   widest fov")
	for sec: String in order:
		var st: Array = stats[sec]
		print("%-18s %+.2f .. %+.2f        %+.2f .. %+.2f        %5.2f m          %3.0f %%           %.1f" % [sec, st[0], st[1], st[2], st[3], st[4], float(st[5]) * 100.0, st[6]])
		if float(st[0]) < -0.9 or float(st[1]) > 0.9 or float(st[2]) < -0.95 or float(st[3]) > 0.9:
			_fails.append("kart leaves the frame in %s" % sec)
		if float(st[4]) < 0.5:
			_fails.append("lens %.2f m over the road in %s" % [st[4], sec])
	print("smallest kart of the lap: %.0f %% of the unboosted size (%s)" % [worst_size * 100.0, worst_size_note])
	if worst_size < MIN_SIZE:
		_fails.append("the kart shrinks to %.0f %% of its normal size (%s); at least %.0f %% wanted" % [worst_size * 100.0, worst_size_note, MIN_SIZE * 100.0])

	# manual respawn: the frame right after
	p.respawn()
	cam.update(DT)
	var n1 := _ndc(cam, p.global_position + p.up_dir * 0.6)
	print("after respawn: kart at (%+.2f, %+.2f), %.1f m from the lens" % [n1.x, n1.y, n1.z])
	if absf(n1.x) > 0.9 or absf(n1.y) > 0.95:
		_fails.append("kart out of frame right after a respawn")
	# reverse for 3 s (driven directly: the kart's own inputs)
	race.player_autopilot = false
	var brake := BrakeDriver.new()
	brake.kart = p
	race.set_player_driver(brake)
	var lo := Vector2(9, 9)
	var hi := Vector2(-9, -9)
	for _i in int(5.5 / DT):
		race.tick(DT)
		p.update_visuals(DT)
		cam.update(DT)
		var n := _ndc(cam, p.global_position + p.up_dir * 0.6)
		lo = lo.min(Vector2(n.x, n.y))
		hi = hi.max(Vector2(n.x, n.y))
	if p.speed > -5.0:
		_fails.append("the kart did not reverse (%.1f m/s)" % p.speed)
	print("reversing at %.0f m/s: kart x %+.2f .. %+.2f, y %+.2f .. %+.2f" % [p.speed, lo.x, hi.x, lo.y, hi.y])
	if lo.x < -0.9 or hi.x > 0.9 or lo.y < -0.95 or hi.y > 0.9:
		_fails.append("kart leaves the frame while reversing")
	if _fails.is_empty():
		print("TEST race_camera: PASS")
	else:
		for m in _fails:
			print("  FAIL: ", m)
		print("TEST race_camera: FAIL %d checks" % _fails.size())
	await main.call(&"quit_game")
