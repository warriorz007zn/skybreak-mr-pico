extends "res://performance_overlay.gd"
## Local, optional game-loop timing. One tick per main._process, never per eye
## or physics step. This is not compositor FPS, GPU time or headset refresh.

const WINDOW_USEC := 2_000_000
const REPORT := "SkyBreak-MR.txt"
const MAX_WINDOWS := 120
const COLUMNS := ["frame_us", "simulation_us", "pilot_us", "shots_us", "bullets_us",
	"presentation_us", "hud_both_us", "steps", "shots", "bullets"]
const SLOW_USEC := 25_000
const PAUSE_STRIP := Rect2(84, 701, 420, 44) # Clear of FX on the left.
const RESULT_STRIP := Rect2(36, 912, 468, 44)

class Sample:
	var frames := 0
	var elapsed_us := 0
	var peak_us := 0
	var over25 := 0
	# Nearest millisecond. The final bin is an overflow sentinel.
	var histogram := PackedInt32Array()

	func _init() -> void:
		histogram.resize(1002)

	func add(us: int) -> void:
		frames += 1
		elapsed_us += us
		peak_us = maxi(us, peak_us)
		over25 += int(us > SLOW_USEC)
		histogram[mini(roundi(us * 0.001), 1001)] += 1

	func stats() -> Dictionary:
		if frames == 0:
			return {}
		var remaining := ceili(frames * 0.95)
		var p95 := 0
		while histogram[p95] < remaining:
			remaining -= histogram[p95]
			p95 += 1
		return {
			"frames": frames, "seconds": snappedf(elapsed_us * 0.000001, 0.001),
			"fps": snappedf(frames * 1_000_000.0 / elapsed_us, 0.1),
			"p95_ms": p95 if p95 <= 1000 else null,
			"max_ms": snappedf(peak_us * 0.001, 0.1), "over25": over25,
		}

var _run := Sample.new()
var _period := Sample.new()
var _context: Dictionary = {}
var _summary := ""
var _suspended := false
var _run_id := 0
var _max_bullets := 0
var _samples := PackedInt32Array()
var _pending: Array[String] = []
var _saved := ""
var _dirty := false
var _session := Time.get_datetime_string_from_system(true) + "Z"

# No storage calls during play. Keep only a bounded tail if the player
# never pauses. Each line is one self-contained JSON timing window.
func _append_report(text: String) -> String:
	if OS.has_feature("android"):
		var runtime = Engine.get_singleton("AndroidRuntime")
		var writer = JavaClassWrapper.wrap("com.warriorz007zn.skybreakmr.SkyBreakReport")
		if runtime == null or writer == null:
			return ""
		var path = writer.save(runtime.getActivity(), text)
		return path if path is String else ""
	var path := "user://" + REPORT
	var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if file == null:
		return ""
	file.seek_end()
	if file.get_position() + text.length() > 4 * 1024 * 1024:
		file = FileAccess.open(path, FileAccess.WRITE)
	return path if file != null and file.store_string(text) else ""

func finish(reason: String) -> void:
	_close(reason)
	if not _dirty:
		return
	_dirty = false
	_saved = _append_report("\n".join(_pending) + "\n")
	if not _saved.is_empty():
		_pending.clear()
	else:
		_saved = "Export failed"
		push_warning("SkyBreak MR could not save the local performance report.")

# Timings refer to the preceding frame, as does the observed loop interval.
# Pilot, shot and bullet updates are included in simulation_us.
func _record(g, us: int) -> void:
	_samples.append(us)
	_samples.append(g.profile_simulation_us)
	_samples.append(g.profile_pilot_us)
	_samples.append(g.profile_shots_us)
	_samples.append(g.profile_bullet_us)
	_samples.append(g.profile_view_us)
	_samples.append(g.profile_hud_us)
	_samples.append(g.profile_steps)
	_samples.append(g.shots.size())
	_samples.append(g.bullets.size())

func reset_run() -> void:
	finish("restart")
	_run_id += 1
	_run = Sample.new()
	_summary = ""
	_saved = ""
	_reset_sample()

func _reset_sample() -> void:
	super._reset_sample()
	_line = "游戏 FPS —"

func set_enabled(value: bool, persist: bool = true) -> bool:
	if value != _enabled:
		reset_run()
	return super.set_enabled(value, persist)

func suspend() -> void:
	_suspended = true
	finish("focus")

func resume() -> void:
	_suspended = false

func _close(reason: String) -> void:
	# Only close once per transition. No paused or menu wall time enters
	# either sample, including a headset being removed for several minutes.
	if _last_frame_usec < 0:
		return
	_flush(reason)
	_context.clear()
	if _run.frames > 0:
		var stats := _run.stats()
		var p95 := "%d" % stats.p95_ms if stats.p95_ms != null else ">1000"
		_summary = "本局均 %.1f FPS    P95 %s ms    >25ms %d 帧" % [stats.fps, p95, stats.over25]
	_reset_sample()

func _flush(reason: String) -> void:
	if _context.is_empty():
		return
	# Pausing directly after a sampling window still warrants a run summary.
	# Leave the interval metrics absent in that case to avoid double counts.
	var report := _period.stats()
	report.merge(_context)
	report.event = reason
	if _period.frames > 0:
		report.bullets_max = _max_bullets
		report.draw_calls_sample = _snapshot.get("draw_calls")
	if reason != "window":
		report.run = _run.stats()
	if OS.is_debug_build():
		print("SkyBreakPerf ", JSON.stringify(report))
	report.columns = COLUMNS
	report.samples = _samples
	_pending.append(JSON.stringify(report))
	_dirty = true
	if _pending.size() > MAX_WINDOWS:
		_pending.pop_front()
	_samples.clear()
	_period = Sample.new()
	_max_bullets = 0

func _begin_period(g) -> void:
	var xr := XRServer.primary_interface as OpenXRInterface
	var hz := xr.display_refresh_rate if xr != null and xr.is_initialized() else 0.0
	_context = {
		"session_utc": _session, "run_frame": _run.frames, "refresh_hz": hz if hz > 0 else null,
		"build": "debug" if OS.is_debug_build() else "release",
		"version": ProjectSettings.get_setting("application/config/version"),
		"run_id": _run_id, "stage_s": snappedf(float(g.stage_time), 0.1),
		"cpu": g.cpu_demo.active, "cpu_profile": g.cpu_demo.profile_id if g.cpu_demo.active else null,
		"boss": g.boss_spawned,
		"view": g.gameplay_view.mode, "quality": g.mr_quality,
		"depth": g.mr_depth, "control": g.mr_control_mode, "sensitivity": g.mr_sensitivity,
		"speed": g.manual_world_scale, "fx": g.visual_controls.values.duplicate(),
	}

func tick(g, now_usec: int = -1) -> bool:
	if not _enabled or _suspended:
		return false
	if g.state != g.State.PLAYING and g.state != g.State.BOSS_DEFEAT and g.state != g.State.DEPARTING:
		finish("pause" if g.state == g.State.PAUSED else "end")
		return false
	if not g.application_focused or g.settings_open or g.restart_confirmation or g.gameplay_view.transitioning \
			or g.visual_controls.open or g.victory_flyby.active:
		_close("hold")
		return false
	var now := Time.get_ticks_usec() if now_usec < 0 else now_usec
	if _last_frame_usec < 0:
		_last_frame_usec = now
		return false
	if now <= _last_frame_usec:
		return false
	if _period.frames > 0 and (_context.speed != g.manual_world_scale or _context.boss != g.boss_spawned):
		_flush("phase")
	if _period.frames == 0:
		_begin_period(g)
	var us := now - _last_frame_usec
	_period.add(us)
	_run.add(us)
	_record(g, us)
	_max_bullets = maxi(_max_bullets, g.bullets.size())
	var sampled := super.tick(g, now)
	if sampled:
		if DisplayServer.get_name() != "headless":
			var viewport: Viewport = g.get_viewport()
			_context.primitives_sample = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			_context.left_2d_calls = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			_context.left_3d_calls = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		_line = "游戏 %.0f FPS    %.1f ms    >25ms %d 帧    敌弹 %d" % [
			_snapshot.render_fps, _snapshot.render_frame_ms, _run.over25, g.bullets.size()]
	if _period.elapsed_us >= WINDOW_USEC:
		_flush("window")
	return sampled

func draw(hud) -> void:
	if not _enabled:
		return
	var g = hud.game
	if g.settings_open or g.visual_controls.open or g.restart_confirmation or g.victory_flyby.active:
		return
	var strip := DISPLAY_RECT
	var label := _line
	if g.state == g.State.PAUSED:
		strip = PAUSE_STRIP
		label = _summary
	elif g.result_ui.owns_surface(g):
		if g.result_ui.page != "summary":
			return
		strip = RESULT_STRIP
		label = _summary
	elif g.time_controls.expanded:
		return
	if label.is_empty():
		return
	hud.draw_rect(strip, Color("071624"))
	var show_file := strip != DISPLAY_RECT and not _saved.is_empty()
	if show_file:
		var location := _saved if _saved.length() <= 46 else "App files / " + REPORT
		hud.draw_string(FONT, strip.position + Vector2(0, 39), location,
			HORIZONTAL_ALIGNMENT_CENTER, strip.size.x, 15, Color("86dfcf"))
	hud.draw_string(FONT, strip.position + Vector2(0, 18 if show_file else strip.size.y * 0.5 + 6),
		label, HORIZONTAL_ALIGNMENT_CENTER, strip.size.x, FONT_SIZE, Color("bceaf7"))
