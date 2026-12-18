extends RefCounted
## One navigation surface owns title, CPU, pause, and settings. Drawing and
## pointer/keyboard dispatch share these rectangles; covered pages never click
const CPUProfiles = preload("res://cpu_profiles.gd")
const SETTINGS_SECTIONS := ["assists","audio_choices"]
const FOOTER_LEFT := Rect2(36,856,226,80)
const FOOTER_RIGHT := Rect2(278,856,226,80)
const FLIGHT_PAUSE := Rect2(456,12,76,80)
const MODEL_RECT := Rect2(0,175,540,348)
const TITLE_NEW := Rect2(36,532,468,80)
const BACK := Rect2(36,856,468,80)
const ROW_1 := Rect2(36,176,468,80)
const ROW_2 := Rect2(36,272,468,80)
const ROW_3 := Rect2(36,368,468,80)
const ROW_4 := Rect2(36,464,468,80)
const PAUSE_RESUME := BACK
const PAUSE_SETTINGS := Rect2(36,260,468,80)
const PAUSE_RETRY := Rect2(36,356,468,80)
var settings_section := "general"
var focus := ""
var focused_page := ""
var show_focus := false
var _keys_down: Dictionary={}
var _pointer_action := ""
var _pointer_page := ""
var _pointer_id := ""
var _last_touch_ms := -1000
var _last_touch_position := Vector2(-1000,-1000)

func suppress_duplicate_pointer(event: InputEvent) -> bool:
	if event is InputEventMouseMotion and (event.button_mask&MOUSE_BUTTON_MASK_LEFT)==0 and _pointer_id=="mouse:left":clear_pointer()
	# Some browsers/backends still emit a compatibility mouse pair after a
	# touch. Ignore only the same location, never a genuine mouse elsewhere.
	if event is InputEventKey:
		var key: int=event.keycode if event.keycode!=0 else event.physical_keycode
		if event.pressed:
			if _keys_down.has(key):return true
			_keys_down[key]=true
		else:_keys_down.erase(key)
	if event is InputEventScreenTouch:
		_last_touch_ms=Time.get_ticks_msec();_last_touch_position=event.position
	elif event is InputEventMouseButton:
		if Time.get_ticks_msec()-_last_touch_ms<450 and event.position.distance_to(_last_touch_position)<3.0:return true
	return false

func clear_pointer() -> void:
	_pointer_id="";_pointer_action="";_pointer_page=""

func suspend() -> void:
	_keys_down.clear();clear_pointer()

func _pointer_press(g, event: InputEvent, identifier: String) -> bool:
	if page(g)=="title" and g.showcase!=null and g.showcase.dragging:
		var owner:String="mouse:left" if g.showcase.pointer_id==-1 else "touch:%d"%g.showcase.pointer_id
		if identifier!=owner:return true
	if (event is InputEventMouseButton and event.double_click) or (event is InputEventScreenTouch and event.double_tap):return true
	var action: String=action_at(g,event.position)
	if not action.is_empty():
		if _pointer_id.is_empty():_pointer_id=identifier;_pointer_action=action;_pointer_page=page(g)
		return true
	return page(g)!="title" or not MODEL_RECT.has_point(event.position)

func _pointer_release(g, event: InputEvent, identifier: String) -> void:
	if _pointer_id!=identifier:return
	var action: String=_pointer_action
	var original_page: String=_pointer_page
	_pointer_id="";_pointer_action="";_pointer_page=""
	if original_page!=page(g) or action_at(g,event.position)!=action:return
	focus=action;show_focus=false;_activate(g,action)

func page(g) -> String:
	if g.settings_open:return settings_section if settings_section in SETTINGS_SECTIONS else "settings"
	if g.state==g.State.PAUSED:return "pause"
	return g.menu_page

func active(g) -> bool:
	return not g.restart_confirmation and (g.settings_open or g.state in [g.State.MENU,g.State.PAUSED])

func rects(g) -> Dictionary:
	match page(g):
		"audio_choices":return _settings_footer(g,{"hero_sound":ROW_1,"alert_sound":ROW_2,"mute":ROW_3})
		"assists":
			var out: Dictionary={"cpu_profile":ROW_1}
			out["infinite"]=ROW_2;out["invulnerable"]=ROW_3
			if not g.cpu_demo.active:out["copilot"]=ROW_4
			return _settings_footer(g,out)
	return {}

func _settings_footer(g, controls: Dictionary) -> Dictionary:
	# A visible escape route never closes the current page before confirmation.
	if g.state!=g.State.MENU:
		controls["back"]=FOOTER_LEFT;controls["title"]=FOOTER_RIGHT
	else:controls["back"]=BACK
	return controls

func request_title(g) -> void:
	if g.state==g.State.MENU:g.return_to_title()
	else:g.restart_controller.request(g,"title")

func enabled(g, action: String) -> bool:
	if action=="dynamic_rank":return g.state==g.State.MENU and not g.cpu_demo.active
	if action=="copilot":return g._can_choose_copilot()
	return true

func action_at(g, pos: Vector2) -> String:
	var buttons: Dictionary=rects(g)
	for action in buttons:
		if buttons[action].has_point(pos):return str(action)
	return ""

func _refresh(g) -> void:
	g._clear_input();g.hud.queue_redraw()

func open_cpu(g) -> void:
	if not active(g) or page(g)!="title":return
	g.menu_page="cpu";focus="cpu_start";focused_page="cpu";show_focus=false
	_refresh(g)

func open_settings(g) -> void:
	g.settings_open=true;settings_section="general";focus="mouse_drag";focused_page="settings";show_focus=false
	_refresh(g)

func back(g) -> void:
	if g.settings_open:
		if settings_section in SETTINGS_SECTIONS:focus=settings_section;settings_section="general"
		else:g.settings_open=false;focus="settings"
	elif g.state==g.State.MENU and g.menu_page!="title":g.menu_page="title";focus="cpu"
	elif g.state==g.State.PAUSED:g.toggle_pause()
	show_focus=false
	_refresh(g)

func _activate(g, action: String) -> void:
	if not enabled(g,action):return
	match action:
		"new":g.request_launch()
		"cpu":open_cpu(g)
		"cpu_profile":
			g.cpu_skill_profile=CPUProfiles.cycle_next(g.cpu_skill_profile)
		"settings":open_settings(g)
		"assists","audio_choices":
			settings_section=action;focused_page=action;focus=_default_focus(g);clear_pointer()
		"hero_sound","alert_sound":
			var group: String="hero_shoot" if action=="hero_sound" else "boss_alert"
			var choices=g.audio_runtime.choices
			choices.set_choice(group,int(choices.values[group])%3+1)
		"dynamic_rank":
			g.dynamic_difficulty_enabled=not g.dynamic_difficulty_enabled
		"mute":
			g._toggle_mute()
			if g.cpu_demo.active:g.cpu_demo.settings["muted"]=g.muted
		"view":g.toggle_gameplay_view()
		"mouse_drag":
			g.mouse_controls.set_drag_required(not g.mouse_controls.drag_required)
			g._clear_input()
		"unit_outlines":g.visual_controls.set_value(g,"unit_outlines",not g.visual_controls.enabled("unit_outlines"))
		"performance":g._set_performance_overlay_enabled(not g.performance_overlay_enabled)
		"copilot":g._set_copilot_enabled(not g.copilot_enabled)
		"invulnerable":g._set_player_invulnerable(not g.run_invulnerable if g.state==g.State.PAUSED else not g.player_invulnerable,g.state==g.State.PAUSED)
		"resume":g.toggle_pause()
		"retry":g._request_restart("checkpoint")
		"title":request_title(g)
		"back":back(g)
	g.hud.queue_redraw()

func press(g, pos: Vector2) -> bool:
	if not active(g):return false
	var action: String=action_at(g,pos)
	if not action.is_empty():
		focus=action;show_focus=false;_activate(g,action);return true
	return page(g)!="title" or not MODEL_RECT.has_point(pos)

func _default_focus(g) -> String:
	match page(g):
		"pause":return "resume"
		"assists":return "cpu_profile"
		"audio_choices":return "hero_sound"
	return "back"

func _ensure_focus(g) -> void:
	if focused_page!=page(g) or not rects(g).has(focus):
		focused_page=page(g);focus=_default_focus(g);show_focus=false

func _move_focus(g, key: int, reverse: bool=false) -> void:
	var buttons: Dictionary=rects(g)
	var keys: Array=[]
	for action in buttons:
		if enabled(g,action):keys.append(action)
	if keys.is_empty():return
	if key==KEY_TAB:
		focus=keys[posmod(keys.find(focus)+(-1 if reverse else 1),keys.size())]
	else:
		var direction: Vector2=Vector2.LEFT if key==KEY_LEFT else Vector2.RIGHT if key==KEY_RIGHT else Vector2.UP if key==KEY_UP else Vector2.DOWN
		var origin: Vector2=buttons[focus].get_center()
		var best:=INF
		var found: String=focus
		for action in keys:
			var delta: Vector2=buttons[action].get_center()-origin
			if delta.dot(direction)<=0:continue
			var cost: float=absf(delta.dot(direction))+absf(delta.cross(direction))*3.0
			if cost<best:best=cost;found=action
		focus=found
	show_focus=true;g.hud.queue_redraw()

func _model_position(pos: Vector2) -> Vector2:
	return pos

func handle_input(g, event: InputEvent) -> bool:
	if not active(g):return false
	_ensure_focus(g)
	g.get_viewport().set_input_as_handled()
	if event is InputEventKey:
		if not event.pressed or event.echo:return true
		match event.keycode:
			KEY_ESCAPE,KEY_BACKSPACE:back(g)
			KEY_TAB,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT:_move_focus(g,event.keycode,event.shift_pressed)
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:_activate(g,focus)
			KEY_P:
				if page(g)=="pause":g.toggle_pause()
			KEY_Q:
				if page(g)=="pause":
					if g.cpu_demo.active:g.restart_controller.request(g,"title")
			KEY_V:g.toggle_gameplay_view()
			KEY_M:g._toggle_mute()
			KEY_C:
				if page(g)=="title":open_cpu(g)
			KEY_R:
				if page(g)=="pause":g._request_restart("checkpoint")
			KEY_T:
				if page(g)=="pause":g.restart_controller.request(g,"title")
		return true
	var gallery: bool=page(g)=="title" and g.showcase!=null
	if event is InputEventScreenTouch:
		if event.canceled:
			_pointer_id="";_pointer_action="";_pointer_page=""
			if gallery:g.showcase.handle_pointer(_model_position(event.position),false,event.index)
		elif event.pressed:
			if not _pointer_press(g,event,"touch:%d"%event.index) and gallery:g.showcase.handle_pointer(_model_position(event.position),true,event.index)
		else:
			_pointer_release(g,event,"touch:%d"%event.index)
			if gallery:g.showcase.handle_pointer(_model_position(event.position),false,event.index)
	elif event is InputEventScreenDrag:
		if gallery:g.showcase.handle_drag(_model_position(event.position),event.index)
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not _pointer_press(g,event,"mouse:left") and gallery:g.showcase.handle_pointer(_model_position(event.position),true,-1)
		else:
			_pointer_release(g,event,"mouse:left")
			if gallery:g.showcase.handle_pointer(_model_position(event.position),false,-1)
	elif event is InputEventMouseMotion and gallery:
		if event.button_mask&MOUSE_BUTTON_MASK_LEFT:g.showcase.handle_drag(_model_position(event.position),-1)
		else:g.showcase.handle_pointer(_model_position(event.position),false,-1)
	return true

func _button(h, g, action: String, label: String, primary: bool=false) -> void:
	var r: Rect2=rects(g)[action]
	var available: bool=enabled(g,action)
	var selected: bool=show_focus and focus==action
	var detail: String=""
	var value: String=""
	var toggle: int=-1
	if action in ["mute","performance","infinite","invulnerable","copilot","view","mouse_drag","dynamic_rank","unit_outlines"] and label.contains("："):
		value=label.get_slice("：",1);label=label.get_slice("：",0)
		toggle=(-1 if action=="view" else 1 if value=="开启" else 0)
	elif action=="cpu_profile":
		value=label.get_slice("：",1);label=label.get_slice("：",0)
	if page(g)=="pause" and action=="resume":detail="Esc / P"
	elif action=="mouse_drag":detail="关闭后移动鼠标即可控制；触控仍拖动"
	# Half-width settings use a stacked state, avoiding the fixed 80px badge
	# overlapping four-character labels or the former full-width rank help.
	if action in ["dynamic_rank","unit_outlines"]:
		detail=value+(" · 仅新出击" if action=="dynamic_rank" else " · 即时生效")
		value=""
	h.control(r,label,primary,available,selected,detail,value,toggle)

func _page_header(h, title: String, subtitle: String) -> void:
	h.ShowcaseUI._backdrop(h)
	var english:String={"CPU 演示":"CPU FLIGHT","飞行选项":"FLIGHT ASSISTS","设置":"SETTINGS"}.get(title,"FLIGHT SYSTEMS")
	h.display(english,Vector2(36,32),31,h.WHITE,1.2)
	h.txt(title,Vector2(36,112),28,h.CYAN)
	h.txt(subtitle,Vector2(36,152),20,h.DIM)

func draw_pause(h,g) -> void:
	_ensure_focus(g)
	h.draw_rect(Rect2(0,0,540,960),Color(.015,.035,.065,.88))
	h.display("FLIGHT PAUSED",Vector2(36,36),34,h.WHITE,1.3)
	h.txt("CPU 演示暂停" if g.cpu_demo.active else "航行暂停",Vector2(36,119),28,h.CYAN)
	h.panel(Rect2(36,148,468,88),Color("0b253b"),Color(h.CYAN,.55))
	var time_assisted_cpu: bool=g.cpu_demo.active and g.run_time_assist_used
	h.txt(h.ShowcaseUI._grouped_score(g.score),Vector2(54,190 if time_assisted_cpu else 205),34,h.WHITE)
	h.right("生命 %s · P%d"%["∞" if g.run_infinite_lives else str(g.lives),g.power],Vector2(486,190 if time_assisted_cpu else 205),22,h.CYAN)
	if time_assisted_cpu:h.txt(g.cpu_demo.time_assist_label(g),Vector2(54,222),18,h.AMBER)
	_button(h,g,"resume","继续飞行",true)
	_button(h,g,"settings","设置")
	_button(h,g,"retry","本关重试")
	_button(h,g,"title","返回标题")

func draw_settings(h,g) -> void:
	_ensure_focus(g)
	var labels: Dictionary={"general":"设置","assists":"演示与辅助","audio_choices":"音效选择"}
	_page_header(h,str(labels.get(settings_section,"设置")),"")
	match settings_section:
		"audio_choices":
			var choices=g.audio_runtime.choices
			_button(h,g,"hero_sound","主角开火："+choices.label("hero_shoot"))
			_button(h,g,"alert_sound","Boss 警报："+choices.label("boss_alert"))
			_button(h,g,"mute","声音："+("关闭" if g.muted else "开启"))
			_lines(h,"点击切换音效，自动保存。\n开火使用 hero-shoot1 / 2 / 3。\n警报 1 保留原版，2 / 3 使用新文件。",Vector2(36,500),468,22,h.DIM)
			if not choices.persistence_status.is_empty():_lines(h,choices.persistence_status,Vector2(36,760),468,18,h.AMBER)
		"assists":
			_button(h,g,"cpu_profile","CPU 水平："+str(CPUProfiles.LABELS.get(g.cpu_skill_profile,"高级")))
			var immediate: bool=g.state==g.State.PAUSED
			var infinite: bool=g.run_infinite_lives if immediate else g.infinite_lives
			_button(h,g,"infinite","无限生命："+("开启" if infinite else "关闭"))
			_button(h,g,"invulnerable","无敌模式："+("开启" if (g.run_invulnerable if immediate else g.player_invulnerable) else "关闭"))
			if not g.cpu_demo.active:_button(h,g,"copilot","Copilot 辅助："+("开启" if (g.copilot_enabled if g._can_choose_copilot() else g.run_copilot_used) else "关闭"))
			_lines(h,"CPU 水平仅用于新演示。\n无限生命保留受击与重生。\n无敌模式下受击不消耗生命。",Vector2(36,600),468,21,h.DIM)
			if not g.cpu_demo.active:_lines(h,"Copilot 仅出发前可选。",Vector2(36,740),468,20,h.DIM)
	_button(h,g,"back","返回设置" if settings_section in SETTINGS_SECTIONS else "返回")
	if rects(g).has("title"):_button(h,g,"title","返回标题")

func _fit_line(h, text: String, pos: Vector2, width: float, size: int, color: Color) -> void:
	var label:=text
	while label.length()>0 and h.font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width:label=label.left(label.length()-1)
	if label.length()<text.length() and label.length()>1:label=label.left(label.length()-1)+"…"
	h.txt(label,pos,size,color)

func _lines(h, text: String, pos: Vector2, width: float, size: int, color: Color) -> void:
	var line:=""
	var y:=pos.y
	for character in text:
		if character=="\n" or h.font.get_string_size(line+character,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width:
			h.txt(line,Vector2(pos.x,y),size,color);y+=size*1.6;line="" if character=="\n" else character
		else:line+=character
	if not line.is_empty():h.txt(line,Vector2(pos.x,y),size,color)
