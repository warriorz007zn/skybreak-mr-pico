extends RefCounted
## Optional, local-only render telemetry. Independent of the simulation.
## Call tick(game) ONCE per main._process, before fixed-step simulation. Cached
## text is laid out only on a sample (3 Hz); draw() is safe in the existing HUD.
## FPS and ms are observed wall-clock render-loop cadence, not fixed-60 ticks,
## CPU utilization, GPU execution time, or proof of a physical display refresh.
const SAMPLE_SECONDS := 1.0 / 3.0
const DISPLAY_RECT := Rect2(12,938,516,22)
const FONT_SIZE := 18
const SETTINGS_PATH := "user://skybreak_performance.cfg"
const FONT = preload("res://assets/SkyBreakRead.otf")
var persistence_status := ""
var _enabled := false
var _settings_path := SETTINGS_PATH
var _last_frame_usec := -1
var _elapsed := 0.0
var _frames := 0
var _sample_count := 0
var _line := "渲染 —FPS · 帧间隔—ms"
var _snapshot: Dictionary = {}

func initialize(_host=null, settings_path:String=SETTINGS_PATH) -> void:
	_settings_path=settings_path
	_enabled=false
	persistence_status=""
	var config:=ConfigFile.new()
	var error:=config.load(_settings_path)
	if error==OK:
		var value = config.get_value("display","enabled",false)
		_enabled=value if value is bool else false
	elif error!=ERR_FILE_NOT_FOUND:persistence_status="无法读取性能显示设置"
	_reset_sample()

func is_enabled() -> bool:
	return _enabled

func set_enabled(value: bool, persist: bool = true) -> bool:
	_enabled=value
	_reset_sample()
	if not persist:return true
	var saved:=false
	var config:=ConfigFile.new()
	config.set_value("display","enabled",value)
	if config.save(_settings_path)==OK:
		var verified:=ConfigFile.new()
		saved=verified.load(_settings_path)==OK and verified.get_value("display","enabled",null)==value
	persistence_status="" if saved else "性能显示设置仅本次有效"
	return saved

func _reset_sample() -> void:
	_last_frame_usec=-1
	_elapsed=0.0
	_frames=0
	_snapshot.clear()
	_line="渲染 —FPS · 帧间隔—ms"

func tick(game, now_usec: int = -1) -> bool:
	if not _enabled:return false
	var now: int=Time.get_ticks_usec() if now_usec<0 else now_usec
	if _last_frame_usec<0:
		_last_frame_usec=now
		return false
	var interval: float=float(now-_last_frame_usec)/1000000.0
	_last_frame_usec=now
	if not _advance_frame(interval):return false
	_publish(_capture(game))
	return true

func _advance_frame(seconds: float) -> bool:
	# Bounded arithmetic only between samples. A stalled frame publishes once;
	# there is no catch-up loop, moving layout or false fixed-60 FPS fallback.
	if not _enabled or not is_finite(seconds) or seconds<=0.0:return false
	_elapsed+=seconds
	_frames+=1
	return _elapsed+0.0000001>=SAMPLE_SECONDS

func _capture(game) -> Dictionary:
	var values: Dictionary={"draw_calls":null,"enemy_bullets":null,"engine_static_bytes":null}
	if game!=null:
		var bullets = game.get("bullets")
		if bullets is Array:values.enemy_bullets=bullets.size()
	# A headless/dummy renderer's zero is not a rendered-frame measurement.
	if DisplayServer.get_name()!="headless":
		values.draw_calls=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	# Godot documents this allocator counter as debug-only. Release zero is
	# unavailable, never 0 MiB, and it is not total process/browser/system RAM.
	if OS.is_debug_build():values.engine_static_bytes=OS.get_static_memory_usage()
	return values

static func _nonnegative_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)>=0.0

static func normalize_metrics(values: Dictionary) -> Dictionary:
	var out: Dictionary={"draw_calls":null,"enemy_bullets":null,"engine_static_bytes":null}
	for key in ["draw_calls","enemy_bullets"]:
		var value = values.get(key)
		if _nonnegative_number(value) and float(value)==floor(float(value)):out[key]=int(value)
	var memory = values.get("engine_static_bytes")
	if _nonnegative_number(memory) and float(memory)>0.0:out.engine_static_bytes=int(memory)
	return out

func _publish(values: Dictionary) -> void:
	if _frames<=0 or _elapsed<=0.0:return
	_snapshot=normalize_metrics(values)
	_snapshot.render_fps=float(_frames)/_elapsed
	_snapshot.render_frame_ms=1000.0*_elapsed/float(_frames)
	_snapshot.frame_intervals=_frames
	_snapshot.sample_seconds=_elapsed
	_sample_count+=1
	_line=_format_line(_snapshot)
	_elapsed=0.0
	_frames=0

static func _count(value: Variant) -> String:
	return "—" if value==null else str(value)

static func _format_line(values: Dictionary) -> String:
	var fps: String="—" if not _nonnegative_number(values.get("render_fps")) else "%.0f"%float(values.render_fps)
	var ms: String="—" if not _nonnegative_number(values.get("render_frame_ms")) else "%.1f"%float(values.render_frame_ms)
	var line: String="渲染 %sFPS · 帧间隔%sms"%[fps,ms]
	# Keep 18px type on a 540px portrait canvas. Optional details are omitted
	# instead of shrinking type or spilling into gameplay on small screens.
	var details: Array[String]=["敌弹 "+_count(values.get("enemy_bullets")),"绘制调用 "+_count(values.get("draw_calls"))]
	if values.get("engine_static_bytes")!=null:
		details.append("引擎静态 %.1fMiB"%(float(values.engine_static_bytes)/1048576.0))
	for detail in details:
		var candidate: String=line+"   "+detail
		if FONT.get_string_size(candidate,HORIZONTAL_ALIGNMENT_LEFT,-1,FONT_SIZE).x<=DISPLAY_RECT.size.x-12.0:line=candidate
	return line

func snapshot() -> Dictionary:
	return _snapshot.duplicate(true)

func cached_text() -> String:
	return _line

func sample_count() -> int:
	return _sample_count

func draw(hud) -> void:
	if not _enabled:return
	hud.draw_rect(DISPLAY_RECT,Color("071624"))
	hud.txt(_line,DISPLAY_RECT.position+Vector2(6,17),FONT_SIZE,Color("bcd8e8"))
