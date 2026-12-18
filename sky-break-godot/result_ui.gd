extends RefCounted
const ShowcaseUI=preload("res://showcase_ui.gd")
const StageGrade=preload("res://stage_grade.gd")
const MODEL_RECT:=Rect2(0,112,540,260)
const PRIMARY_RECT:=Rect2(36,724,468,80)
const DETAILS_RECT:=Rect2(36,824,226,80)
const TITLE_RECT:=Rect2(278,824,226,80)
const BACK_RECT:=Rect2(36,856,468,80)
var page:="summary"
var focus:="primary"
var _pointer:Dictionary={}
var _active:=false
var _stage_key:=""
func owns_surface(g)->bool:
	return g.state in [g.State.STAGE_CLEAR,g.State.LOST] and not g.settings_open and not g.restart_confirmation

func synchronize(g)->void:
	# Confirmation is a temporary overlay, not leaving the result context.
	if g.restart_confirmation and g.state in [g.State.STAGE_CLEAR,g.State.LOST]:return
	if not owns_surface(g):
		if _active:close(g)
		return
	var key:="%d:%s:%s"%[g.state,g.cpu_demo.active,g.cpu_demo.finished]
	if not _active or _stage_key!=key:
		page="summary";focus="primary";_pointer.clear();_stage_key=key;_active=true
	if g.showcase!=null:
		g.showcase.set_ui_presentation(MODEL_RECT,.84,-.25)

func close(g)->void:
	page="summary";focus="primary";_pointer.clear();_stage_key="";_active=false
	if g.showcase!=null:g.showcase.cancel_pointer();g.showcase.set_ui_presentation()

func suspend()->void:_pointer.clear()
func _redraw(g)->void:
	if is_instance_valid(g.hud):g.hud.queue_redraw()
func _open(g,value:String)->void:
	page=value;_pointer.clear();focus=str(rects(g).keys()[0]);synchronize(g);_redraw(g)
func back(g)->void:_open(g,"summary")

func rects(g)->Dictionary:
	match page:
		"summary":
			return {"primary":PRIMARY_RECT,"details":DETAILS_RECT,"title":TITLE_RECT}
	return {"back":BACK_RECT}
func action_at(g,pos:Vector2)->String:
	var controls:=rects(g)
	for action in controls:
		if controls[action].has_point(pos):return str(action)
	return ""
func _activate(g,action:String)->void:
	if not rects(g).has(action):return
	if action=="title":g.return_to_title();return
	if action=="primary":g.start_game();return
	if action=="details":_open(g,"details")
	elif action=="back":back(g)

func press(g,pos:Vector2)->bool:
	if not owns_surface(g):return false
	synchronize(g)
	var action:=action_at(g,pos)
	if not action.is_empty():_activate(g,action)
	return true
func handle_input(g,event:InputEvent)->bool:
	if not owns_surface(g):return false
	synchronize(g)
	if g.cpu_demo.active:
		if not g.cpu_demo.finished:return true
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE,KEY_Q,KEY_M]:
			if page!="summary" and event.keycode==KEY_ESCAPE:back(g);return true
			return g.cpu_demo.handle_input(g,event)
	g.get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo:
		var keys:Array=rects(g).keys()
		match event.keycode:
			KEY_ESCAPE,KEY_BACKSPACE:
				if page!="summary":back(g)
				else:_activate(g,"primary")
			KEY_UP,KEY_LEFT,KEY_W:focus=str(keys[posmod(keys.find(focus)-1,keys.size())])
			KEY_DOWN,KEY_RIGHT,KEY_S,KEY_TAB:focus=str(keys[posmod(keys.find(focus)+1,keys.size())])
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:_activate(g,focus if keys.has(focus) else str(keys[0]))
			KEY_R:g.start_game()
			KEY_M:g._toggle_mute()
		_redraw(g)
	elif event is InputEventScreenDrag:
		if page=="summary":g.showcase.handle_drag(event.position,event.index)
	elif event is InputEventMouseMotion:
		if page=="summary":
			if (event.button_mask&MOUSE_BUTTON_MASK_LEFT)==0:g.showcase.cancel_pointer();_pointer.clear()
			else:g.showcase.handle_drag(event.position,-1)
	elif event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):
		var id:int=event.index if event is InputEventScreenTouch else -1
		if event is InputEventScreenTouch and event.canceled:_pointer.clear();g.showcase.cancel_pointer();return true
		if event.pressed:
			# One pointer owns the whole gesture. A second finger cannot fire a
			# button while the first is inspecting a model.
			if g.showcase.dragging and g.showcase.pointer_id!=id:return true
			if not _pointer.is_empty() and _pointer.get("id",-99)!=id:return true
			var action:=action_at(g,event.position)
			if not action.is_empty():_pointer={"id":id,"action":action,"page":page};focus=action
			elif page=="summary":g.showcase.handle_pointer(event.position,true,id)
		else:
			g.showcase.handle_pointer(event.position,false,id)
			var candidate:=_pointer.duplicate();_pointer.clear()
			if candidate.get("id",-99)==id and candidate.get("page","")==page and candidate.get("action","")==action_at(g,event.position):_activate(g,str(candidate.action))
	return true

func _stage_result(g)->Dictionary:
	if g.state==g.State.LOST:return g.stage_metrics.snapshot()
	for result in g.stage_results:
		if int(result.get("stage",-1))==g.stage_index:return result
	return {}
func _button(h,g,action:String,label:String,primary:bool=false,enabled:bool=true)->void:
	var detail:String=""
	h.control(rects(g)[action],label,primary,enabled,focus==action,detail)
func _live_model(h,g)->void:
	var texture:Texture2D=h.gallery_texture(g.showcase)
	if texture!=null:h.draw_texture_rect(texture,g.showcase.display_rect(),false)
func draw(h,g)->void:
	synchronize(g);ShowcaseUI._backdrop(h)
	if page=="summary":_summary(h,g);return
	h.display("MISSION REPORT",Vector2(36,38),31,h.WHITE,1.2)
	h.txt("战斗统计",Vector2(36,134),28,h.CYAN)
	_details(h,g)
	_button(h,g,"back","返回")

func _details(h,g)->void:
	var result:=_stage_result(g)
	var top:=276.0
	var index:int=g.stage_index
	h.panel(Rect2(36,top,468,136),Color("0b253b"),Color(h.CYAN,.6))
	h.txt("%02d · %s"%[index+1,g.CampaignInfo.stage(index).name],Vector2(52,top+29),22,h.WHITE)
	h.right("核心击破" if result.get("robot_core_kill",false) else "普通击破" if result.get("boss_destroyed",false) else "核心未击破",Vector2(488,top+29),18,h.AMBER if result.get("robot_core_kill",false) else h.DIM)
	h.txt(ShowcaseUI._percent_text(result),Vector2(52,top+76),30,h.CYAN)
	h.txt("击破 %d / %d"%[result.get("eligible_destroyed",0),result.get("eligible_total",0)],Vector2(204,top+76),22,h.DIM)
	h.txt("全灭奖励 +%s"%ShowcaseUI._grouped_score(int(result.get("perfect_bonus",0))),Vector2(52,top+117),20,h.AMBER)
	ShowcaseUI._draw_grade_badge(h,result,Rect2(398,top+86,90,38))
	h.txt("含关卡内预定设施 · 精确数量判定",Vector2(36,751),18,h.DIM)
	h.txt("击破 %d · 擦弹 %d · 阵亡 %d"%[g.kills,g.grazes,g.deaths],Vector2(36,790),20,h.CYAN)
func _score_card(h,g,y:float=490.0)->void:
	h.panel(Rect2(36,y,468,118),Color("0b253b"),Color(h.CYAN,.48))
	h.txt("累计得分",Vector2(54,y+29),16,h.DIM)
	var result:=_stage_result(g)
	if g.state!=g.State.LOST and StageGrade.grade(result)=="perfect":h.right("全灭奖励 +"+ShowcaseUI._grouped_score(int(result.get("perfect_bonus",0))),Vector2(486,y+29),16,h.AMBER)
	var score_text:=ShowcaseUI._grouped_score(g.score);var score_size:=32
	while score_size>20 and h.font.get_string_size(score_text,HORIZONTAL_ALIGNMENT_LEFT,-1,score_size).x>432:score_size-=1
	h.txt(score_text,Vector2(54,y+76),score_size,h.WHITE)
	var best_label:String="MR · 破晓海岸 · 阵亡 %d · 擦弹 %d"%[g.deaths,g.grazes]
	if g.cpu_demo.active:
		best_label=g.cpu_demo.time_assist_label(g)+" · 不计最高分" if g.run_time_assist_used else "CPU · 阵亡 %d · %s · %s"%[g.deaths,"无敌开启" if g.run_invulnerable else "用过无敌" if g.run_invulnerable_used else "无敌关闭","无限生命" if g.run_infinite_lives else "有限生命"]
	h.txt(best_label,Vector2(54,y+107),16,h.DIM)

func _summary(h,g)->void:
	var result:=_stage_result(g)
	if g.state==g.State.LOST:
		h.display_center("GAME OVER" if g.state==g.State.LOST else "STAGE CLEAR",50,38,h.WHITE,1.2)
		h.center("MR · 破晓海岸",145,22,h.CYAN)
		h._wing_mark(Vector2(270,274),58,h.ORANGE if g.state==g.State.LOST else h.AMBER)
		h.center("击破 %d · 擦弹 %d · 生命 %s"%[g.kills,g.grazes,"∞" if g.run_infinite_lives else str(g.lives)],354,22,h.CYAN)
		h.center("使用关卡起点火力",419,22,h.DIM)
	else:
		h.txt("01 · 破晓海岸",Vector2(36,38),22,h.CYAN)
		h.right(str(g.showcase.current_entry().name),Vector2(504,38),22,h.DIM)
		h.display("MISSION CLEAR",Vector2(36,64),35,h.WHITE,1.2)
		_live_model(h,g)
		preload("res://core_award.gd").draw_hero(h,result,Rect2(36,378,468,96) )
	_score_card(h,g)
	h.panel(Rect2(36,620,468,70),Color("0b253b"),Color(h.CYAN,.35))
	var killed:int=int(result.get("eligible_destroyed",0));var total:int=int(result.get("eligible_total",0))
	h.txt("击破率 · %d/%d"%[killed,total],Vector2(52,645),15,h.DIM)
	h.txt(ShowcaseUI._percent_text(result),Vector2(52,679),22,h.CYAN)
	h.draw_line(Vector2(265,632),Vector2(265,672),Color(h.CYAN,.2),1,true)
	h.txt("敌军总弹数",Vector2(280,645),15,h.DIM)
	h.right("累计",Vector2(488,645),15,h.DIM)
	var shots:String=ShowcaseUI.shot_total_text(g.enemy_shots_total)
	h.txt(shots,Vector2(280,679),ShowcaseUI.shot_total_size(h,shots,208,22),h.AMBER)
	_button(h,g,"primary","再次演示" if g.cpu_demo.active else "再次出击",true)
	_button(h,g,"details","战斗统计")
	_button(h,g,"title","返回标题")
