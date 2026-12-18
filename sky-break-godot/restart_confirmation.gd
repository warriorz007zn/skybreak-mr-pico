extends RefCounted
## A persistent, explicit-intent modal. Only a fresh press AND its matching
## release can commit. Opening gestures, held keys and browser input cleanup
## never act as confirmation or dismissal.
const PANEL := Rect2(36,282,468,394)
const CANCEL := Rect2(60,565,202,80)
const CONFIRM := Rect2(278,565,202,80)
const ARM_SECONDS := .35
const CHECKPOINT := "checkpoint"
const TITLE := "title"

var intent := CHECKPOINT
var _down: Dictionary = {}
var _opening_inputs: Dictionary = {}
var _pressed_actions: Dictionary = {}
var _authorized := false
var _return_target := Vector2.ZERO
var _return_gallery_pause := 0.0

func request(game, requested_intent: String = CHECKPOINT) -> void:
	# Repeated UI refresh/request calls cannot replace a pending decision or
	# reset its arming time. The gameplay state stays owned by the game.
	if game.restart_confirmation: return
	intent = TITLE if requested_intent==TITLE else CHECKPOINT
	game.restart_confirmation=true
	game.restart_choice=0
	game.restart_opened_at=game.clock
	_return_target=game.player_target
	_return_gallery_pause=game.showcase.drag_pause if game.showcase!=null else 0.0
	_opening_inputs=_down.duplicate()
	_pressed_actions.clear()
	_authorized=false
	_release_game_input(game)
	_refresh(game)

func cancel(game) -> void:
	if not game.restart_confirmation: return
	game.restart_confirmation=false
	game.restart_choice=0
	_pressed_actions.clear()
	_opening_inputs.clear()
	_authorized=false
	_release_game_input(game)
	_refresh(game)

func confirm(game) -> void:
	# Callers cannot skip the event lifecycle by invoking the reset directly.
	if not game.restart_confirmation or not _authorized: return
	_authorized=false
	game.restart_confirmation=false
	game.restart_choice=0
	_pressed_actions.clear()
	_opening_inputs.clear()
	if intent==TITLE:game.return_to_title()
	else:game.retry_stage()
	_refresh(game)

func suspend(game) -> void:
	# pointercancel/lostpointercapture/blur are input cleanup, not user consent
	# to close the dialog. Invalidate an unfinished gesture before resuming.
	if not game.restart_confirmation: return
	_pressed_actions.clear()
	_down.clear()
	_opening_inputs.clear()
	_authorized=false
	game.restart_opened_at=game.clock
	_release_game_input(game)
	_refresh(game)

func release_input(game) -> void:
	# Browser capture cleanup can run before Godot dispatches touch-up. Keep
	# the matching press candidate intact; the touch event owns cancellation.
	if game.restart_confirmation: _release_game_input(game)

func _release_game_input(game) -> void:
	game._clear_input()
	# A canceled dialog must also preserve the pending movement target.
	game.player_target=_return_target
	if game.showcase!=null: game.showcase.drag_pause=_return_gallery_pause

func _refresh(game) -> void:
	if is_instance_valid(game.hud): game.hud.queue_redraw()

func _event_id(event: InputEvent) -> String:
	if event is InputEventKey:
		return "key:%d"%(event.keycode if event.keycode!=0 else event.physical_keycode)
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT: return "mouse:left"
	if event is InputEventScreenTouch: return "touch:%d"%event.index
	return ""

func _action_at(position: Vector2) -> int:
	if CANCEL.has_point(position): return 0
	if CONFIRM.has_point(position): return 1
	return -1

func reset_tracking() -> void:
	_down.clear()
	_opening_inputs.clear()
	_pressed_actions.clear()
	_authorized=false

func handle_input(game, event: InputEvent) -> bool:
	var modal: bool=game.restart_confirmation
	var event_id: String=_event_id(event)
	# Canceled touch may still carry pressed=true on some window backends.
	# Lost mouse capture can arrive as a buttonless motion without button-up.
	if event is InputEventScreenTouch and event.canceled:
		_down.erase(event_id);_opening_inputs.erase(event_id);_pressed_actions.erase(event_id)
		if modal: game.get_viewport().set_input_as_handled()
		return modal
	if event is InputEventMouseMotion and (event.button_mask&MOUSE_BUTTON_MASK_LEFT)==0:
		_down.erase("mouse:left");_opening_inputs.erase("mouse:left");_pressed_actions.erase("mouse:left")
	var was_down: bool=_down.has(event_id)
	if not event_id.is_empty():
		if event.is_pressed(): _down[event_id]=true
		else: _down.erase(event_id)
	if not modal: return false
	# This prevents the same event from reaching a GUI/unhandled listener.
	game.get_viewport().set_input_as_handled()
	if event_id.is_empty(): return true
	if not event.is_pressed():
		_opening_inputs.erase(event_id)
		var action: int=int(_pressed_actions.get(event_id,-1))
		_pressed_actions.erase(event_id)
		if event is InputEventScreenTouch and event.canceled: return true
		if action<0: return true
		if event is InputEventMouseButton or event is InputEventScreenTouch:
			if _action_at(event.position)!=action: return true
		if action==0: cancel(game)
		elif game.clock-game.restart_opened_at>=ARM_SECONDS:
			_authorized=true
			confirm(game)
		return true
	if was_down or not _opening_inputs.is_empty(): return true
	if event is InputEventKey and event.echo: return true
	if event is InputEventMouseButton and event.double_click: return true
	if event is InputEventScreenTouch and event.double_tap: return true
	var action := -1
	if event is InputEventKey:
		if event.keycode in [KEY_TAB,KEY_LEFT,KEY_RIGHT]:
			_pressed_actions.clear()
			game.restart_choice=1-game.restart_choice
			_refresh(game)
			return true
		if event.keycode in [KEY_ESCAPE,KEY_BACKSPACE]: action=0
		elif event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: action=game.restart_choice
	else:
		action=_action_at(event.position)
	# A hold that starts before the arm interval is never upgraded to consent.
	# Pointer cancellation is armed too: the pause retry button overlaps the
	# Cancel region, so an unflagged rapid second tap must not erase the modal.
	if game.clock-game.restart_opened_at<ARM_SECONDS and (action==1 or not event is InputEventKey): return true
	if action>=0 and _pressed_actions.is_empty(): _pressed_actions[event_id]=action
	return true

static func draw(hud, game) -> void:
	var title_return: bool=game.restart_controller.intent==TITLE
	var completed_context: bool=game.state in [game.State.STAGE_CLEAR,game.State.LOST]
	hud.draw_rect(Rect2(0,0,540,960),Color(.008,.020,.03,.82))
	hud.panel(PANEL,Color("112532"),Color("617782"))
	hud.display("RETURN TO TITLE" if title_return else "RETRY",Vector2(60,309),13,hud.AMBER,1.0)
	hud.txt(("返回标题？" if completed_context else "放弃本关，返回标题？") if title_return else "从本关起点重试？",Vector2(60,386),29,hud.WHITE)
	_paragraph(hud,"返回标题后不保存本次进度" if title_return else "从破晓海岸起点开始，重置积分与火力",Vector2(60,441),420,22,hud.DIM)
	hud.txt("取消后保留暂停状态与当前进度" if game.state==game.State.PAUSED else "取消后保留当前画面与全部进度",Vector2(60,530),22,hud.DIM)
	for option in range(2):
		var rect: Rect2=CANCEL if option==0 else CONFIRM
		var selected: bool=game.restart_choice==option
		var label: String="取消" if option==0 else ("返回标题" if title_return else "确认重试")
		hud.control(rect,label,option==0,true,selected,"","",-1,option==1)

static func _paragraph(hud, text: String, pos: Vector2, width: float, size: int, color: Color) -> void:
	var line:=""
	var y:=pos.y
	for character in text:
		if hud.font.get_string_size(line+character,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width:
			hud.txt(line,Vector2(pos.x,y),size,color);y+=size*1.45;line=character
		else:line+=character
	if not line.is_empty():hud.txt(line,Vector2(pos.x,y),size,color)
