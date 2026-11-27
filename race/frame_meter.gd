class_name FrameMeter
extends RefCounted
## Measures what a frame costs over a stretch of play.
##
##   var meter := FrameMeter.new(get_viewport())
##   meter.sample(delta)          # once per frame, from _process
##   print(meter.report())
##
## What it reports:
##   - the time between frames (average, percentiles and worst) and the engine's FPS
##     monitor. The time is read from the clock between calls of sample(): the delta
##     that _process gets is no use for this, because near the physics rate the engine
##     snaps it to whole physics steps. With vsync on the time between frames is the
##     display's refresh interval, not the cost of a frame;
##   - the renderer's own measured CPU and GPU time for the viewport, per frame;
##   - Performance.TIME_PROCESS and TIME_PHYSICS_PROCESS. Godot refreshes these once a
##     second with the *longest* step of that second, so they are worst cases;
##   - draw calls and primitives of the last frame.
## The first `warmup` seconds are ignored (start-up hitches are not frame time).

var warmup: float = 1.0
var frames: int = 0
var seconds: float = 0.0
var worst_frame: float = 0.0
var render_cpu_sum: float = 0.0      # ms
var render_gpu_sum: float = 0.0      # ms
var process_worst: float = 0.0       # s, largest TIME_PROCESS seen
var physics_worst: float = 0.0       # s, largest TIME_PHYSICS_PROCESS seen
var fps_monitor: float = 0.0
var draw_calls: int = 0
var primitives: int = 0

const MAX_SAMPLES := 216000          ## frames kept for the percentiles (half an hour at 120 Hz)

var _viewport: RID
var _age: float = 0.0
var _deltas: PackedFloat32Array = PackedFloat32Array()
var _last_usec: int = -1


func _init(viewport: Viewport = null, warmup_seconds: float = 1.0) -> void:
	warmup = warmup_seconds
	if viewport != null:
		_viewport = viewport.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_viewport, true)


func reset(warmup_seconds: float = 0.0) -> void:
	warmup = warmup_seconds
	_age = 0.0
	frames = 0
	seconds = 0.0
	worst_frame = 0.0
	_deltas = PackedFloat32Array()
	render_cpu_sum = 0.0
	render_gpu_sum = 0.0
	process_worst = 0.0
	physics_worst = 0.0


## Call once per frame. The time since the previous call is what gets counted (the very
## first call only starts the clock); the delta passed in is not used.
func sample(_delta: float = 0.0) -> void:
	var now := Time.get_ticks_usec()
	if _last_usec < 0:
		_last_usec = now
		return
	var frame := (now - _last_usec) / 1000000.0
	_last_usec = now
	_age += frame
	if _age < warmup:
		return
	frames += 1
	seconds += frame
	if _deltas.size() < MAX_SAMPLES:
		_deltas.append(frame)
	worst_frame = maxf(worst_frame, frame)
	if _viewport.is_valid():
		render_cpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(_viewport)
		render_gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(_viewport)
	process_worst = maxf(process_worst, Performance.get_monitor(Performance.TIME_PROCESS))
	physics_worst = maxf(physics_worst, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	fps_monitor = Performance.get_monitor(Performance.TIME_FPS)
	draw_calls = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	primitives = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))


## Leaves a frame out (one that is known to be long for a reason of the caller's own):
## the next sample() only restarts the clock.
func skip() -> void:
	_last_usec = -1


## Average time between frames, milliseconds.
func frame_ms() -> float:
	return seconds * 1000.0 / float(frames) if frames > 0 else 0.0


## Frame time (ms) that `share` of the frames stayed under: 0.5 = median, 0.99 = all
## but the slowest 1 %.
func percentile_ms(share: float) -> float:
	if _deltas.is_empty():
		return 0.0
	var sorted := _deltas.duplicate()
	sorted.sort()
	return sorted[clampi(int(share * sorted.size()), 0, sorted.size() - 1)] * 1000.0


## Average renderer time per frame (CPU + GPU), milliseconds.
func render_ms() -> float:
	return (render_cpu_sum + render_gpu_sum) / float(frames) if frames > 0 else 0.0


func report() -> String:
	if frames == 0:
		return "frame time: no frames sampled"
	var n := float(frames)
	return ("frame time: avg %.2f ms between frames over %d frames (%.0f fps; engine FPS monitor %.0f), "
			+ "fastest tenth under %.2f ms, median %.2f ms, 99 %% under %.2f ms, worst %.1f ms  |  "
			+ "render avg %.2f ms cpu + %.2f ms gpu  |  worst process step %.2f ms, worst physics tick %.2f ms  |  "
			+ "%d draw calls, %d primitives  |  vsync %s") % [
			frame_ms(), frames, n / maxf(seconds, 1.0e-6), fps_monitor, percentile_ms(0.1), percentile_ms(0.5), percentile_ms(0.99),
			worst_frame * 1000.0,
			render_cpu_sum / n, render_gpu_sum / n, process_worst * 1000.0, physics_worst * 1000.0,
			draw_calls, primitives,
			"off" if DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED else "on"]
