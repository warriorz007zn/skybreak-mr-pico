extends RefCounted
## Local input preference; never capture/lock the OS pointer. Touch remains in main.
var drag_required := false
var anchored := false

# A hand ray may hover over the board to select a menu or a flight control.
# Only a pinch that started on the field owns a steering gesture.
const MR_POINTER_DEVICE := 803
var _mr_drag := false

const SETTINGS_PATH := "user://skybreak_controls.cfg"
var persistence_status := ""

func initialize(path: String=SETTINGS_PATH) -> void:
	var config:=ConfigFile.new()
	var error:=config.load(path)
	drag_required=false
	if error==OK:
		var value: Variant=config.get_value("controls","drag_required",false)
		drag_required=value is bool and value
	elif error!=ERR_FILE_NOT_FOUND:persistence_status="无法读取鼠标设置"

func set_drag_required(value: bool,path: String=SETTINGS_PATH) -> bool:
	drag_required=value;reset()
	var config:=ConfigFile.new()
	config.set_value("controls","drag_required",value)
	var saved: bool=config.save(path)==OK
	persistence_status="" if saved else "鼠标设置仅本次有效"
	return saved

func reset() -> void:
	anchored=false
	_mr_drag=false

func _release_mr(g) -> void:
	reset()
	g.mouse_held=false
	g.flight.end_gesture()
	g.player_target=g.player_pos

func _handle_mr(g, event: InputEvent) -> bool:
	var pos:Vector2=event.position
	var in_field:bool=g.get_viewport().get_visible_rect().has_point(pos) and not g.MenuUI.FLIGHT_PAUSE.has_point(pos) and not g.time_controls.over_controls(g,pos) and not g.visual_controls.over_controls(g,pos)
	if event is InputEventMouseButton:
		if event.button_index!=MOUSE_BUTTON_LEFT:return false
		if not event.pressed or not in_field:
			_release_mr(g)
			return true
		_mr_drag=true
		g.mouse_held=true
		g.player_target=g.player_pos
		anchored=true
		g.last_pointer=pos
		g.flight.begin_gesture(pos)
	elif _mr_drag:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT)==0:
			_release_mr(g)
		else:
			# Flight captures a relative drag until release, even across a
			# button or the screen edge. Opening the fingers always stops it.
			g._drag(pos)
	return true

func handle_input(g, event: InputEvent) -> bool:
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):return false
	if not g.application_focused or g.pointer!=-1:
		reset();return true
	if g.state not in [g.State.PLAYING,g.State.BOSS_DEFEAT]:reset();return false
	if event.device==MR_POINTER_DEVICE:return _handle_mr(g,event)
	if _mr_drag:return true
	if event is InputEventMouseButton:
		if event.button_index!=MOUSE_BUTTON_LEFT:return false
		if event.pressed:
			if g._press_ui(event.position):reset();return true
			g.mouse_held=true;anchored=true;g.last_pointer=event.position
			g.flight.begin_gesture(event.position)
		else:
			g.mouse_held=false
			if drag_required:reset();g.flight.end_gesture();g.player_target=g.player_pos
		return true
	if not Rect2(Vector2.ZERO,g.get_viewport().get_visible_rect().size).has_point(event.position) or g.MenuUI.FLIGHT_PAUSE.has_point(event.position) or g.time_controls.over_controls(g,event.position):
		reset();return true
	if drag_required and not g.mouse_held:reset();return true
	if not anchored:
		anchored=true;g.last_pointer=event.position;g.flight.begin_gesture(event.position)
		return true # Never jump on entry, focus return, or a covered UI boundary.
	g._drag(event.position)
	return true
