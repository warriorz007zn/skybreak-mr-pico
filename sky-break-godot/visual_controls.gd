extends RefCounted
## Player-facing, presentation-only A/B switches. Opening the panel holds the
## world through main's presentation gate, without rewriting its pause state.
const KEYS := ["laser_glow","impacts","unit_outlines"]
const DEFAULT_VALUES := {"laser_glow":true,"impacts":true,"unit_outlines":false}
const LABELS := ["激光光效","命中光效","单位轮廓"]
const SETTINGS_PATH := "user://skybreak_visual_controls.cfg"
const BUTTON := Rect2(300,10,66,60)
const PAUSE_BUTTON := Rect2(10,677,66,60)

static func button_rect(game) -> Rect2:
	return PAUSE_BUTTON if game.state==game.State.PAUSED else BUTTON

const PANEL := Rect2(88,381,348,309)
const DEFAULTS := Rect2(110,628,146,44)
const CLOSE := Rect2(268,628,146,44)
var open := false
var values: Dictionary=DEFAULT_VALUES.duplicate()
var captured: Dictionary={}

func enabled(key: String) -> bool:
	return key in KEYS and bool(values.get(key,DEFAULT_VALUES.get(key,false)))

func initialize() -> void:
	var config:=ConfigFile.new()
	if config.load(SETTINGS_PATH)!=OK:return
	for key in KEYS:
		var value=config.get_value("visual",key,DEFAULT_VALUES[key])
		values[key]=value if value is bool else DEFAULT_VALUES[key]

func save() -> void:
	var config:=ConfigFile.new()
	for key in KEYS:config.set_value("visual",key,enabled(key))
	config.save(SETTINGS_PATH)

static func visible(game) -> bool:
	return game.state in [game.State.PLAYING,game.State.PAUSED,game.State.BOSS_DEFEAT,game.State.DEPARTING,game.State.LAUNCHING] and not game.restart_confirmation and not game.settings_open and not game.victory_flyby.active

static func row_rect(index: int) -> Rect2:
	return Rect2(110,437+index*57,304,49)

func set_value(game,key: String,value: Variant) -> void:
	if key not in KEYS or not value is bool:return
	values[key]=value
	save();apply(game)

func apply(game) -> void:
	if is_instance_valid(game.selective_combat_fx):
		game.selective_combat_fx.enabled=enabled("impacts")
		preload("res://mr/ambient.gd").set_impacts(game.chunks, enabled("impacts"))
	var outlines=game.get("unit_outlines")
	if outlines!=null:outlines.apply(game,enabled("unit_outlines"))
	game.hud.queue_redraw()

func sync(game) -> void:
	if open and not visible(game):
		open=false;captured.clear();game._clear_input();game.simulation_accumulator=0.0

func set_open(game,value: bool) -> void:
	open=value
	game._clear_input();game.mouse_controls.reset();game.time_controls.reset()
	game.simulation_accumulator=0.0
	apply(game)

func over_controls(game,position: Vector2) -> bool:
	return visible(game) and (button_rect(game).has_point(position) or open)

func handle_input(game,event: InputEvent) -> bool:
	sync(game)
	if not game.application_focused:return false
	if event is InputEventKey:
		if not event.pressed or event.echo:return open
		if event.keycode==KEY_F and visible(game):set_open(game,not open);return true
		if open and event.keycode in [KEY_ESCAPE,KEY_SPACE]:set_open(game,false);return true
		return open
	var id: int=-1
	if event is InputEventScreenTouch or event is InputEventScreenDrag:id=event.index
	if event is InputEventScreenDrag or event is InputEventMouseMotion:return open or captured.has(id)
	if not (event is InputEventScreenTouch or event is InputEventMouseButton):return open
	if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT:return open
	if not event.pressed:
		if captured.has(id):captured.erase(id);return true
		return open
	if event is InputEventScreenTouch and event.canceled:return open
	if not visible(game):return false
	if button_rect(game).has_point(event.position):
		set_open(game,not open);captured[id]=true;return true
	if not open:return false
	captured[id]=true
	if CLOSE.has_point(event.position):set_open(game,false);captured[id]=true;return true
	if DEFAULTS.has_point(event.position):
		for key in KEYS:values[key]=DEFAULT_VALUES[key]
		save();apply(game);return true
	for index in range(KEYS.size()):
		if row_rect(index).has_point(event.position):
			if KEYS[index]=="unit_outlines" and game.mr_depth>0:return true
			set_value(game,KEYS[index],not enabled(KEYS[index]));return true
	# Consume outside touches rather than moving the aircraft behind the panel.
	return true

func draw(canvas,game) -> void:
	if not visible(game):return
	game.time_controls._draw_button(canvas,button_rect(game),"FX",open,Color("6bdbf3"),"特效")
	if not open:return
	canvas.panel(PANEL,Color("102c40"),Color("6bdbf3"))
	canvas.txt("视觉对比",Vector2(110,412),23,Color("e4f3ff"))
	canvas.txt("游戏暂停",Vector2(304,412),17,Color("dfb466"))
	for index in range(KEYS.size()):
		if KEYS[index]=="unit_outlines" and game.mr_depth>0:
			canvas.control(row_rect(index),"轮廓仅平面生效",false,false)
			continue
		var active: bool=enabled(KEYS[index])
		canvas.control(row_rect(index),LABELS[index],false,true,false,"","ON" if active else "OFF",1 if active else 0)
	canvas.control(DEFAULTS,"恢复默认")
	canvas.control(CLOSE,"返回游戏",true)
