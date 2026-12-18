extends "res://menu_ui.gd"
## All visible actions share their hit boxes between both eyes and desktop.

const MODES := ["捏合拖动","随手飞行","虚拟摇杆","双速精飞"]
const HINTS := ["捏合后移动手 · 松开即停", "张手平移 · 手移出追踪区即停",
	"靠近握柄变绿 · 捏住推动 · 松开回中", "张手快速移动 · 捏合精准微调"]
const DEPTH := ["平面","柔和","原版"]
const GAIN := ["平稳","标准","灵敏"]

func rects(g) -> Dictionary:
	match page(g):
		"title":
			return {"new":TITLE_NEW, "cpu":Rect2(36,628,226,80), "settings":Rect2(278,628,226,80),
				"view":Rect2(36,724,226,80), "control":Rect2(278,724,226,80), "infinite":Rect2(36,820,226,80), "invulnerable":Rect2(278,820,226,80)}
		"cpu":
			return {"cpu_start":ROW_1, "cpu_profile":ROW_2, "view":ROW_3,
				"infinite":ROW_4, "invulnerable":Rect2(36,560,468,80), "back":BACK}
		"pause":
			return {"settings":PAUSE_SETTINGS, "retry":PAUSE_RETRY, "view":Rect2(36,452,226,80), "control":Rect2(278,452,226,80),
				"infinite":Rect2(36,548,226,80), "invulnerable":Rect2(278,548,226,80),
				"title":Rect2(36,752,468,80), "resume":PAUSE_RESUME}
		"settings":
			var buttons := {"control":ROW_1}
			var rows := [["sensitivity","depth"], ["quality","performance"], ["view"],
				["dynamic_rank","assists"], ["mute","audio_choices"], ["mouse_drag","unit_outlines"]]
			for row in range(rows.size()):
				for col in rows[row].size():
					buttons[rows[row][col]] = Rect2(36+242*col,272+96*row,468 if rows[row].size()==1 else 226,80)
			return _settings_footer(g, buttons)
		"assists","audio_choices":
			return super.rects(g)
	return {}

func enabled(g, action: String) -> bool:
	if action=="unit_outlines": return g.mr_depth==0
	return super.enabled(g, action)

func open_settings(g) -> void:
	super.open_settings(g)
	focus="control"

func _default_focus(g) -> String:
	if page(g)=="title":return "new"
	if page(g)=="settings":return "control"
	if page(g)=="cpu":return "cpu_start"
	return super._default_focus(g)

func _activate(g, action: String) -> void:
	if not rects(g).has(action) or not enabled(g,action):return
	match action:
		"control": g.mr_control_mode=(g.mr_control_mode+1)%MODES.size()
		"sensitivity": g.mr_sensitivity=(g.mr_sensitivity+1)%GAIN.size()
		"depth": g.mr_depth=(g.mr_depth+1)%DEPTH.size()
		"quality":
			g.mr_quality=1-g.mr_quality
			g.apply_mr_quality()
		"cpu_start":
			g.cpu_demo.start(g)
		"infinite":
			g.infinite_lives=not g.infinite_lives
			if g.state==g.State.PAUSED:
				g.run_infinite_lives=g.infinite_lives
				if g.cpu_demo.active:g.cpu_demo.assists_used=g.cpu_demo.assists_used or g.infinite_lives
		_:
			super._activate(g,action)
			return
	_refresh(g)

func _choice(h,g,key:String,label:String,detail:String) -> void:
	h.control(rects(g)[key],label,false,enabled(g,key),show_focus and focus==key,detail)

func _flight_controls(h,g) -> void:
	if rects(g).has("control"):
		_choice(h,g,"view","视角",g.GameplayView.MODE_NAMES[g.gameplay_view.mode])
		_choice(h,g,"control","操控",MODES[g.mr_control_mode])
	else:
		_button(h,g,"view","视角："+g.GameplayView.MODE_NAMES[g.gameplay_view.mode])
	var paused:bool=g.state==g.State.PAUSED
	var infinite:bool=g.run_infinite_lives if paused else g.infinite_lives
	var invulnerable:bool=g.run_invulnerable if paused else g.player_invulnerable
	for item in [["infinite","无限生命",infinite],["invulnerable","无敌模式",invulnerable]]:
		var key:String=item[0]
		var value:String="开启" if item[2] else "关闭"
		var rect:Rect2=rects(g)[key]
		if rect.size.x>300:
			_button(h,g,key,item[1]+"："+value)
		else:
			h.control(rect,item[1],item[2],true,show_focus and focus==key,value)

func draw_title(h,g) -> void:
	_ensure_focus(g)
	if g.menu_page=="cpu":
		_page_header(h,"CPU 演示","第一关 · 破晓海岸")
		_button(h,g,"cpu_start","开始演示",true)
		_button(h,g,"cpu_profile","CPU 水平："+CPUProfiles.LABELS[g.cpu_skill_profile])
		_flight_controls(h,g)
		_lines(h,"点击 CPU 水平切换初级、中级、高级。\n演示中可暂停，调整视角与辅助。",Vector2(36,708),468,21,h.DIM)
		_button(h,g,"back","返回标题")
		return
	h.ShowcaseUI._backdrop(h)
	var texture:Texture2D=h.gallery_texture(g.showcase)
	if texture!=null:h.draw_texture_rect(texture,MODEL_RECT,false)
	h.draw_texture_rect(h.TITLE_ART,Rect2(54,2,432,190),false)
	h.draw_rect(Rect2(24,192,112,70),Color("08141ec0"))
	h.draw_rect(Rect2(352,197,164,40),Color("08141ec0"))
	h.display("F-16",Vector2(36,202),20,h.CYAN,1.0)
	h.txt("战隼",Vector2(36,251),18,h.DIM)
	h.right("拖动 · 360° 旋转",Vector2(504,224),18,h.DIM)
	h.draw_rect(Rect2(0,474,540,49),Color("08141eed"))
	h.txt("MR   /   第一关   ·   破晓海岸",Vector2(36,508),22,h.CYAN)
	h.right("不保存进度",Vector2(504,506),18,h.DIM)
	_button(h,g,"new","开始游戏",true)
	_button(h,g,"cpu","CPU 演示")
	_button(h,g,"settings","设置")
	_flight_controls(h,g)
	h.center(HINTS[g.mr_control_mode],938,21,h.CYAN)

func draw_pause(h,g) -> void:
	super.draw_pause(h,g)
	_flight_controls(h,g)
	h.center("%s · %s · %s" % [DEPTH[g.mr_depth],"流畅" if g.mr_quality==0 else "清晰",
		GAIN[g.mr_sensitivity]],658,18,h.CYAN)
	h.center(HINTS[g.mr_control_mode],688,19,h.DIM)

func draw_settings(h,g) -> void:
	if settings_section!="general":
		super.draw_settings(h,g)
		return
	_ensure_focus(g)
	_page_header(h,"设置","点击切换选项 · 菜单始终使用捏合确认")
	_choice(h,g,"control","操控 · "+MODES[g.mr_control_mode],HINTS[g.mr_control_mode])
	_choice(h,g,"sensitivity","手部灵敏度",GAIN[g.mr_sensitivity])
	_choice(h,g,"depth","立体深度",DEPTH[g.mr_depth])
	_choice(h,g,"quality","画质","流畅" if g.mr_quality==0 else "清晰")
	_choice(h,g,"performance","性能显示","开启 · 自动保存" if g.performance_overlay_enabled else "关闭")
	_choice(h,g,"view","视角",g.GameplayView.MODE_NAMES[g.gameplay_view.mode])
	_choice(h,g,"dynamic_rank","动态难度",("开启" if g.dynamic_difficulty_enabled else "关闭")+" · 仅新出击")
	_button(h,g,"assists","演示与辅助")
	_choice(h,g,"mute","声音","关闭" if g.muted else "开启")
	_button(h,g,"audio_choices","音效选择")
	_choice(h,g,"mouse_drag","鼠标控制","按住左键拖动" if g.mouse_controls.drag_required else "移动即控制")
	var outline := "开启" if g.visual_controls.enabled("unit_outlines") else "关闭"
	_choice(h,g,"unit_outlines","单位轮廓",outline if enabled(g,"unit_outlines") else "仅平面生效")
	_button(h,g,"back","返回")
	if rects(g).has("title"):_button(h,g,"title","返回标题")
