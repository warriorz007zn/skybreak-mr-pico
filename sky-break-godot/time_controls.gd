extends RefCounted
## Runtime presentation control. It changes world time, never the player motor.
const RATES := [1.0,.75,.50,.25,0.0]
const LABELS := ["100%","75%","50%","25%","0%"]
const X := 154.0
const Y := 10.0
const WIDTH := 66.0
const HEIGHT := 60.0
const GAP := 7.0
var expanded := false
var captured: Dictionary = {}
var styles: Dictionary = {}

func reset() -> void:
	captured.clear();expanded=false

static func visible(game) -> bool:
	return game.state in [game.State.PLAYING,game.State.BOSS_DEFEAT,game.State.DEPARTING,game.State.LAUNCHING] and not game.restart_confirmation and not game.settings_open and not game.victory_flyby.active

static func button_rect(index: int) -> Rect2:
	return Rect2(X,Y+float(index+1)*(HEIGHT+GAP),WIDTH,HEIGHT)

static func speed_rect() -> Rect2:
	return Rect2(X,Y,WIDTH,HEIGHT)

static func view_rect() -> Rect2:
	return Rect2(X+WIDTH+GAP,Y,WIDTH,HEIGHT)

func over_controls(game,position: Vector2) -> bool:
	if not visible(game):return false
	if speed_rect().has_point(position) or view_rect().has_point(position):return true
	if expanded:
		for index in range(RATES.size()):
			if button_rect(index).has_point(position):return true
	return false

func handle_input(game,event: InputEvent) -> bool:
	var id: int=-1
	if event is InputEventScreenTouch or event is InputEventScreenDrag:id=event.index
	if event is InputEventScreenDrag:return captured.has(id)
	if event is InputEventMouseMotion:return captured.has(-1)
	if not (event is InputEventScreenTouch or event is InputEventMouseButton):return false
	if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT:return false
	if not event.pressed:
		if captured.has(id):captured.erase(id);return true
		return false
	if event is InputEventScreenTouch and event.canceled:return false
	if not visible(game):return false
	if speed_rect().has_point(event.position):
		captured[id]=true;expanded=not expanded;game._clear_input();return true
	if view_rect().has_point(event.position):
		captured[id]=true;expanded=false;game.toggle_gameplay_view();return true
	if expanded:
		for index in range(RATES.size()):
			if button_rect(index).has_point(event.position):
				captured[id]=true;expanded=false
				game.set_manual_world_scale(RATES[index])
				game._clear_input();return true
		# Dismiss consumes the first press, never moves the aircraft underneath.
		expanded=false;captured[id]=true;game._clear_input();return true
	return false

func draw(canvas,game) -> void:
	if not visible(game):return
	_draw_button(canvas,speed_rect(),"SPEED",true,Color("6bdbf3"),str(roundi(game.manual_world_scale*100))+"%")
	_draw_button(canvas,view_rect(),"VIEW",game.gameplay_view.transitioning,Color("6bdbf3"),"低空" if game.gameplay_view.mode==game.GameplayView.SHOULDER else "俯视")
	if not expanded:return
	for index in range(RATES.size()):
		var selected: bool=is_equal_approx(game.manual_world_scale,RATES[index])
		_draw_button(canvas,button_rect(index),LABELS[index],selected,Color("dfb466") if RATES[index]==0.0 else Color("6bdbf3"))

func _draw_button(canvas,box: Rect2,label: String,selected: bool,color: Color,detail: String="") -> void:
	canvas.draw_style_box(_style(color,selected),box)
	var size: int=15 if not detail.is_empty() else 18
	var width: float=canvas.font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	canvas.txt(label,Vector2(box.position.x+(WIDTH-width)*.5,box.position.y+(23 if not detail.is_empty() else 36)),size,Color("f2fbff"))
	if not detail.is_empty():
		width=canvas.font.get_string_size(detail,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
		canvas.txt(detail,Vector2(box.position.x+(WIDTH-width)*.5,box.position.y+46),16,color)
	if selected:canvas.draw_line(box.position+Vector2(12,HEIGHT-4),box.position+Vector2(WIDTH-12,HEIGHT-4),color,2.0)

func _style(color: Color,selected: bool) -> StyleBoxFlat:
	var key: String=str(color)+str(selected)
	if styles.has(key):return styles[key]
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(.015,.04,.065,.77 if selected else .47)
	style.border_color=Color(color,.87 if selected else .33)
	style.set_border_width_all(2 if selected else 1)
	style.set_corner_radius_all(6)
	styles[key]=style
	return style
