extends Node2D
const FlowPresentation = preload("res://coast_markers.gd")

var game
# Optional projection for this eye. Simulation and UI keep their original coordinates.
var eye_camera: Camera3D
var gallery_eye: SubViewport
var _guide_camera: Camera3D
var laser_glow_layer: Node2D
var font = preload("res://assets/SkyBreakRead.otf")
var display_font = preload("res://assets/SkyBreakDisplay.otf")
const WHITE = Color("e4f3ff")
const CYAN = Color("6bdbf3")
const BLUE = Color("3679ff")
const DIM = Color("a8c5e2")
const AMBER = Color("dfb466")
const ORANGE = Color("ff713a")
const RED = Color("ff426e")
const DARK = Color("05172f")
const ShowcaseUI = preload("res://showcase_ui.gd")
const TITLE_ART = preload("res://assets/title_skybreak.svg")
const BURST_ART = preload("res://assets/burst_po.svg")
const BossWarningArt = preload("res://boss_warning_art.gd")
var boss_warning_art: Node2D
const FocusThreats = preload("res://focus_threats.gd")
const CampaignProjectiles = preload("res://campaign_projectiles.gd")
var focus_threats = FocusThreats.new()
# The legacy diagnostics counter follows the one shared spatial batch.
var projectile_renderer
const PHASE_NAMES = ["掠空形态", "裂翼形态", "机甲形态"]

# Title and display Latin/digits are traced from the approved UI reference.
# Body/CJK labels retain embedded Noto. Both font resources are MSDF, with
# no OS fallback; no bitmap guide or giant texture atlas is loaded at runtime.
# These helpers retain top-based placement and intentional label tracking.
func _display_size(height: float) -> int:
	return maxi(14,roundi(height*1.37))

func display_width(text: String, height: float, tracking: float = 1.8) -> float:
	var width := 0.0
	var size: int = _display_size(height)
	for letter in text.to_upper():
		width += display_font.get_string_size(letter,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x + tracking
	return maxf(0,width-tracking)

func display(text: String, pos: Vector2, height: float, color: Color = WHITE, tracking: float = 1.8) -> void:
	var x := pos.x
	var size: int = _display_size(height)
	var baseline: float = pos.y+maxf(height,10.2)
	for letter in text.to_upper():
		draw_string(display_font,Vector2(x,baseline),letter,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)
		x += display_font.get_string_size(letter,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x+tracking

func display_center(text: String, y: float, height: float, color: Color = WHITE, tracking: float = 1.8) -> void:
	display(text,Vector2((540-display_width(text,height,tracking))*.5,y),height,color,tracking)

func _wing_mark(pos: Vector2, size: float, color: Color) -> void:
	# Folded paper / jet silhouette shared by the title, milestones, and results.
	var points := PackedVector2Array([Vector2(0,-1),Vector2(.18,-.18),Vector2(1,.29),Vector2(.35,.20),Vector2(.17,.64),Vector2(0,.34),Vector2(-.17,.64),Vector2(-.35,.20),Vector2(-1,.29),Vector2(-.18,-.18)])
	for j in range(points.size()): points[j]=pos+points[j]*size
	draw_colored_polygon(points,color)
	draw_line(pos+Vector2(0,-size*.7),pos+Vector2(0,size*.2),Color(DARK,.5),maxf(1,size*.045),true)

func txt(text: String, pos: Vector2, size: int, color: Color = WHITE, bold: bool = false) -> void:
	draw_string(display_font if bold else font,pos,text,HORIZONTAL_ALIGNMENT_LEFT,-1,maxi(12,size),color)

# Keep boss labels legible on the original pearl paint and bright effects.
func core_label(text: String, pos: Vector2, size: int, color: Color) -> void:
	draw_string_outline(font,pos,text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,3,Color("061524"))
	txt(text,pos,size,color)

func center(text: String, y: float, size: int, color: Color = WHITE, bold: bool = false) -> void:
	var width: float = (display_font if bold else font).get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,maxi(12,size)).x
	txt(text,Vector2((540-width)*.5,y),size,color,bold)

func right(text: String, pos: Vector2, size: int, color: Color = WHITE) -> void:
	var width: float = font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,maxi(12,size)).x
	txt(text,pos-Vector2(width,0),size,color)

# Restrained instrument surfaces are shared by menus, results, and overlays.
# Cache style resources: no per-frame panel allocation in the flight HUD.
var _surface_styles: Dictionary = {}
func panel(rect: Rect2, color: Color = Color(.025,.075,.10,.94), stroke: Color = Color(.38,.65,.75,.65)) -> void:
	var p := rect.position
	var e := rect.end
	var cut: float = minf(11,rect.size.y*.21)
	var points := PackedVector2Array([p+Vector2(cut,0),Vector2(e.x-cut,p.y),Vector2(e.x,p.y+cut),e-Vector2(0,cut),e-Vector2(cut,0),Vector2(p.x+cut,e.y),Vector2(p.x,e.y-cut),p+Vector2(0,cut)])
	draw_colored_polygon(points,color)
	# Blue alloy face, silver inner bevel, and restrained cyan/gold corners.
	var sheen := PackedVector2Array([p+Vector2(cut+1,2),Vector2(e.x-cut,2+p.y),Vector2(e.x-2,p.y+cut),Vector2(e.x-2,p.y+rect.size.y*.42),p+Vector2(2,rect.size.y*.70),p+Vector2(2,cut)])
	draw_colored_polygon(sheen,Color(.24,.48,.64,.10*color.a))
	points.append(points[0])
	draw_polyline(points,stroke,1.35,true)
	draw_polyline(PackedVector2Array([p+Vector2(3,cut+1),p+Vector2(3,rect.size.y-cut-1),p+Vector2(cut+1,rect.size.y-3),Vector2(e.x-cut-1,e.y-3)]),Color(.63,.80,.89,.39*color.a),1,true)
	draw_polyline(PackedVector2Array([p+Vector2(cut+1,3),Vector2(e.x-cut-1,p.y+3),Vector2(e.x-3,p.y+cut+1)]),Color(.83,.95,1,.42*color.a),1,true)
	if rect.size.y>=44:
		draw_colored_polygon(PackedVector2Array([e-Vector2(10,1),e-Vector2(1,10),e-Vector2(1,17),e-Vector2(17,1)]),Color(AMBER,.84*color.a))
		draw_line(p+Vector2(1,cut+4),p+Vector2(1,cut+18),Color(AMBER,.72*color.a),2,true)

func control(rect: Rect2, label: String, primary: bool = false, available: bool = true, focused: bool = false, detail: String = "", value: String = "", toggle: int = -1, danger: bool = false) -> void:
	var fill:Color=Color("38202b") if danger and available else Color("17445b") if primary and available else Color("102c40") if available else Color("112431")
	var ink:Color=Color("f7b28d") if danger and available else WHITE if available else Color("8ca1b0")
	var edge:Color=Color("cc775f") if danger and available else AMBER if primary or focused else CYAN if available else Color("536d7a")
	panel(rect,fill,edge)
	if primary and available:
		draw_line(rect.position+Vector2(15,3),rect.position+Vector2(rect.size.x*.56,3),Color("fff0bd"),2,true)
		draw_colored_polygon(PackedVector2Array([rect.position+Vector2(21,rect.size.y*.5-8),rect.position+Vector2(21,rect.size.y*.5+8),rect.position+Vector2(31,rect.size.y*.5)]),AMBER)
	if focused:draw_polyline(PackedVector2Array([rect.position+Vector2(5,24),rect.position+Vector2(5,11),rect.position+Vector2(12,5),rect.position+Vector2(31,5)]),WHITE,3,true)
	var left:float=rect.position.x+24
	var label_size:int=26 if rect.size.y>=80 else 22
	var label_width:float=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,label_size).x
	if value.is_empty():
		var center_x:float=rect.get_center().x
		var baseline:float=rect.get_center().y+9 if detail.is_empty() else rect.position.y+34
		txt(label,Vector2(center_x-label_width*.5,baseline),label_size,ink)
	else:
		txt(label,Vector2(left,rect.position.y+30 if not detail.is_empty() else rect.get_center().y+9),label_size,ink)
		var on:bool=toggle==1
		var vw:float=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x
		var badge_width:float=maxf(80,vw+24) if rect.size.x>300 else 80.0
		var badge:=Rect2(rect.end.x-24-badge_width,rect.position.y+6 if not detail.is_empty() else rect.get_center().y-23,badge_width,40 if not detail.is_empty() else 46)
		panel(badge,Color("153d4b") if on else Color("091c2b"),AMBER if on else Color("668398"))
		txt(value,Vector2(badge.get_center().x-vw*.5,badge.get_center().y+7),20,AMBER if on else DIM)
	if not detail.is_empty():
		var detail_size:int=18
		var dw:float=font.get_string_size(detail,HORIZONTAL_ALIGNMENT_LEFT,-1,detail_size).x
		txt(detail,Vector2(rect.get_center().x-dw*.5,rect.position.y+65),detail_size,DIM)

func chevron(pos: Vector2, scale: float, color: Color) -> void:
	draw_polyline(PackedVector2Array([pos+Vector2(-scale,-scale),pos,pos+Vector2(-scale,scale)]),color,2.5,true)

func button(label: String, rect: Rect2, filled: bool = false) -> void:
	control(rect,label.replace(" ",""),filled)

func gallery_texture(showcase) -> Texture2D:
	return gallery_eye.get_texture() if is_instance_valid(gallery_eye) else showcase.get_texture()

func _ready() -> void:
	font=font.duplicate()
	font.fallbacks=[preload("res://assets/CopilotReadSupplement.otf"),preload("res://assets/SkyBreakVisualControls.otf"),preload("res://assets/MRReadSupplement.otf")]
	laser_glow_layer=preload("res://selective_combat_fx.gd").LaserGlowLayer.new()
	laser_glow_layer.visible=false
	add_child(laser_glow_layer)
	boss_warning_art=BossWarningArt.new()
	add_child(boss_warning_art)

func _draw() -> void:
	if is_instance_valid(laser_glow_layer):laser_glow_layer.clear_zones()
	var profile_begin: int=Time.get_ticks_usec()
	if boss_warning_art!=null: boss_warning_art.visible=false
	if game==null: return
	# The large vector title is minified at both MR resolutions. Its
	# mip chain suppresses shimmer; keep the normal HUD sampler in flight.
	var title: bool = game.state == game.State.MENU and game.menu_page == "title"
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if title else TEXTURE_FILTER_PARENT_NODE
	if game.get("result_ui")!=null and game.result_ui.owns_surface(game):
		game.result_ui.draw(self,game)
	else:
		_draw_base()
	if game.state!=game.State.PAUSED and not game.settings_open and not game.result_ui.owns_surface(game):game.cpu_demo.draw(self,game)
	if game.settings_open:game.menu_ui.draw_settings(self,game)
	if game.get("performance_overlay")!=null and not game.settings_open and not game.restart_confirmation and game.state in [game.State.PLAYING,game.State.BOSS_DEFEAT,game.State.DEPARTING,game.State.PAUSED,game.State.STAGE_CLEAR,game.State.LOST]:game.performance_overlay.draw(self)
	# The launch still contains the fading title for its first quarter second.
	if game.state != game.State.LAUNCHING or game.launch_t >= .25:
		game.time_controls.draw(self,game)
		game.visual_controls.draw(self,game)
	# Destructive-action confirmation always remains the topmost surface.
	if game.restart_confirmation:
		if boss_warning_art!=null: boss_warning_art.visible=false
		game.RestartConfirmation.draw(self,game)
	game.profile_hud_us+=Time.get_ticks_usec()-profile_begin

func _draw_base() -> void:
	if boss_warning_art!=null: boss_warning_art.visible=false
	if game==null: return
	if game.settings_open:return
	if game.state==game.State.get("LAUNCHING",-1) or (game.state==game.State.PAUSED and game.get("paused_from_state")==game.State.get("LAUNCHING",-1)):
		ShowcaseUI.draw_launch(self,game.showcase)
		if game.state==game.State.PAUSED: _draw_pause()
		return
	if game.state==game.State.MENU:
		game.menu_ui.draw_title(self,game)
		return
	var requested_mode: int=game.gameplay_view.mode
	game.gameplay_view.mode=game.gameplay_view.world_render_mode()
	var center_camera: Camera3D = game.camera
	_guide_camera = center_camera
	if is_instance_valid(eye_camera):
		game.camera = eye_camera
	_draw_world()
	game.camera = center_camera
	game.gameplay_view.mode=requested_mode
	var view_fade: float=game.gameplay_view.fade_alpha
	if view_fade>0:draw_rect(Rect2(0,0,540,960),Color(.018,.035,.055,view_fade))
	var defeat_view: bool = game.state==game.State.get("BOSS_DEFEAT",-1) or (game.state==game.State.PAUSED and game.get("paused_from_state")==game.State.get("BOSS_DEFEAT",-1))
	if defeat_view: _draw_boss_defeat()
	else: _draw_header()
	if game.boss_spawned and not game.boss_dead: _draw_boss_bar()
	var transforming: float = _transform_time()
	if game.toast_timer>0 and game.warning_timer<=0 and transforming<=0 and game.state==game.State.PLAYING:
		var alpha: float = minf(1,game.toast_timer)
		# Regular-stage status stays below the header, clear of body-linked plates.
		var toast_y: float=206.0 if game.boss_spawned else 113.0
		draw_rect(Rect2(57,toast_y,426,44),Color(.02,.075,.10,.80*alpha))
		draw_line(Vector2(57,toast_y),Vector2(131,toast_y),Color(CYAN,alpha),2,true)
		var toast_size: int = 19
		while toast_size>14 and font.get_string_size(game.toast,HORIZONTAL_ALIGNMENT_LEFT,-1,toast_size).x>390:
			toast_size-=1
		center(game.toast,toast_y+29.0,toast_size,Color(WHITE,alpha))
	if transforming>0 and game.warning_timer<=0: _draw_transform(transforming)
	if game.warning_timer>0: _draw_warning()
	if game.flash>0: draw_rect(Rect2(4,4,532,952),Color(1,.62,.34,game.flash*.62),false,8)
	if game.state==game.State.PAUSED: _draw_pause()

func _draw_world() -> void:
	_draw_perspective_boundary()
	_draw_unit_identifiers()
	FlowPresentation.draw(self,game)
	game.CampaignEncounters.SilentAir.draw(self,game)
	_draw_telegraphs()
	_draw_lasers()
	_draw_weapons()
	game.RobotCore.draw(self,game)
	game.focus_burst.draw(self,game)
	_draw_effects()
	game.rewards.draw(self,game)
	_draw_focus()
	_draw_bullets()
	_draw_pickups()
	_draw_hitbox()

func _draw_perspective_boundary() -> void:
	if game.gameplay_view.mode==0:return
	# Approach-only instrument ticks mark the unchanged flight envelope. They
	# precede every hazard draw and never cover or alter collision geometry.
	var alpha: float=(1.0-smoothstep(-7.1,-5.7,game.player_pos.y))*.48
	if alpha<=0:return
	for i in range(15):
		var x: float=-5.25+float(i)*.75
		var a: Vector2=game.screen_pos(Vector2(x,-7.6))
		var b: Vector2=game.screen_pos(Vector2(x+.18,-7.6))
		draw_line(a,b,Color(CYAN,alpha),1.25,true)
		if i%3==0:
			draw_line(a,game.screen_pos(Vector2(x,-7.43)),Color(CYAN,alpha*.7),1.0,true)

func _draw_header() -> void:
	# Keep the three flight buttons in the instrument strip, clear of bullets.
	draw_rect(Rect2(0,0,540,109),Color("08141ef7"))
	var assisted: bool = game.run_infinite_lives or game.run_invulnerable_used
	var mode_label := "无敌模式" if game.run_invulnerable else "试飞" if assisted else "辅助" if game.run_copilot_used else "得分"
	txt(mode_label,Vector2(20,28),16,AMBER if game.run_invulnerable else DIM)
	txt("%07d" % game.score,Vector2(20,65),26,WHITE.lerp(AMBER,minf(1,game.rewards.score_pulse*2)))
	txt("生命",Vector2(390,28),16,DIM)
	txt("∞" if game.run_infinite_lives else "%02d"%game.lives,Vector2(390,65),26,WHITE)
	panel(game.MenuUI.FLIGHT_PAUSE,Color("162c39"),Color("526c79"))
	draw_rect(Rect2(484,37,6,28),WHITE)
	draw_rect(Rect2(499,37,6,28),WHITE)
	txt("火力",Vector2(20,96),14,DIM)
	var maximum: int=game.max_power()
	var level: int=clampi(int(game.power),1,maximum)
	var step: float=minf(16.0,80.0/float(maximum))
	for i in range(maximum):
		draw_rect(Rect2(60+i*step,85,step-4,10),(AMBER if level>=5 else CYAN) if i<level else Color("263b47"))
	var power_label: String="MAX+%d"%(level-5) if level>5 else "MAX" if level==5 else "P%d"%level
	txt(power_label,Vector2(148,96),14,AMBER if level>=5 else CYAN)
	var stage_name: String=str(game.stage_info().boss_name)+" / BOSS" if game.boss_spawned else str(game.stage_info().name)
	if not game.boss_spawned and game.get("stage_label")!=null:stage_name=str(game.get("stage_label"))
	if not game.boss_spawned and "/" in stage_name:stage_name=stage_name.get_slice("/",1).strip_edges()
	right("MR  01  "+stage_name,Vector2(448,96),14,WHITE)
	draw_rect(Rect2(0,107,540,2),Color("263b47"))
	draw_rect(Rect2(0,107,540*minf(game.stage_time/game.stage_length,1),2),CYAN)
	if game.run_copilot_used and not game.cpu_demo.active:
		var assist_label: String="Copilot · 满能让行" if game.graze_focus.is_full() else "Copilot · 轻推" if game.player_copilot.feedback_remaining>0.0 else "Copilot · 待命"
		draw_rect(Rect2(350,111,181,23),Color("08141ed9"))
		right(assist_label,Vector2(523,128),13,AMBER if game.player_copilot.feedback_remaining>0.0 else CYAN)
	draw_rect(Rect2(0,917,540,43),Color("08141ef0"))
	var full: bool=game.graze_focus.is_full()
	var active: bool=game.graze_focus.active_age>=0.0
	var charge: float=float(game.graze_focus.energy)/game.graze_focus.REQUIRED_GRAZES
	if active:charge=1.0-game.graze_focus.active_age/game.graze_focus.TOTAL_SECONDS
	var energy_color: Color=AMBER if full else WHITE if active else CYAN
	if game.performance_overlay_enabled:
		txt("破空" if active else "待命" if full else "蓄能",Vector2(16,933),18,energy_color)
		draw_rect(Rect2(64,921,118,11),Color("263b47"))
		draw_rect(Rect2(64,921,118*clampf(charge,0,1),11),energy_color)
		txt("%d / %d"%[game.graze_focus.energy,game.graze_focus.REQUIRED_GRAZES],Vector2(192,934),18,energy_color)
		right("擦弹 %03d"%game.grazes,Vector2(523,934),18,CYAN)
	else:
		txt("破空" if active else "待命" if full else "蓄能",Vector2(20,937),16,energy_color)
		draw_rect(Rect2(65,924,196,7),Color("263b47"))
		draw_rect(Rect2(65,924,196*clampf(charge,0,1),7),energy_color)
		txt("完全无敌" if active else "受击触发 · 碰撞除外" if full else "擦弹蓄能 %d / %d"%[game.graze_focus.energy,game.graze_focus.REQUIRED_GRAZES],Vector2(66,950),12,energy_color)
		txt("擦弹",Vector2(365,945),14,DIM)
		right("%03d"%game.grazes,Vector2(520,945),24,WHITE)
	if game.stage_time<6:
		var alpha: float=minf(1,6-game.stage_time)
		panel(Rect2(70,842,400,40),Color("08141e",.84*alpha),Color(CYAN,.1*alpha))
		center("轻拖闪避，只有白点判定命中",868,16,Color(WHITE,alpha))

func _draw_weapons() -> void:
	# These are the only remaining player shot guides on the HUD.
	game.GameplayView.draw_collision_plane(self,game)
	if is_instance_valid(game.selective_combat_fx) and game.selective_combat_fx.enabled:
		game.selective_combat_fx.ricochets.draw(self,game)

func _draw_telegraphs() -> void:
	var warnings = game.get("telegraphs")
	if warnings==null: return
	for mark in warnings:
		if str(mark.type)=="gap":
			# Cyan inward brackets mark the real fixed safe corridor. Aimed-fire
			# charges keep their existing amber fan/ring language.
			var gap_x: float = float(mark.get("gap_x",0.0))
			var gap_half: float = float(mark.get("gap_width",2.7))*.5
			var fade: float = minf(1,float(mark.life)*4)
			for side in [-1,1]:
				var edge_x: float = gap_x+gap_half*side
				var top: Vector2 = game.screen_pos(Vector2(edge_x,-5.0),1.25)
				var bottom: Vector2 = game.screen_pos(Vector2(edge_x,7.2),1.25)
				top.y=clampf(top.y,217,822)
				bottom.y=clampf(bottom.y,217,822)
				for dash in range(8):
					var start: Vector2 = top.lerp(bottom,float(dash)/8)
					var end: Vector2 = top.lerp(bottom,(float(dash)+.24)/8)
					draw_line(start,end,Color("143a50",.36*fade),2.4,true)
					draw_line(start,end,Color(CYAN,.38*fade),1,true)
				for place in [.13,.77]:
					var p: Vector2 = top.lerp(bottom,place)
					draw_polyline(PackedVector2Array([p+Vector2(side*5,-7),p+Vector2(-side*3,0),p+Vector2(side*5,7)]),Color("12344b",.65*fade),3.6,true)
					draw_polyline(PackedVector2Array([p+Vector2(side*5,-7),p+Vector2(-side*3,0),p+Vector2(side*5,7)]),Color(CYAN,.92*fade),1.7,true)
			continue
		var p: Vector2 = game.screen_pos(mark.pos,1.25)
		var urgency: float = 1-clampf(float(mark.life)/maxf(.01,float(mark.max)),0,1)
		var col: Color = RED if str(mark.type).contains("boss") else AMBER
		var direction := Vector2.RIGHT.rotated(float(mark.angle))
		var end: Vector2 = game.screen_pos(mark.pos+direction*20,1.25)
		var across: Vector2 = (end-p).orthogonal().normalized()
		var width: float = maxf(3,float(mark.width)*25)
		if str(mark.type).contains("ring") or str(mark.type).contains("radial"):
			var radius: float = 19+urgency*28
			draw_arc(p,radius,0,TAU,40,Color("172334",.46),3.6,true)
			draw_arc(p,radius,0,TAU,40,Color(col,.50+urgency*.25),1.4,true)
			for k in range(8):
				var a: float = float(mark.angle)+k*TAU/8
				var v := Vector2(cos(a),sin(a))
				draw_line(p+v*(radius+4),p+v*(radius+12),Color("172334",.46),4.0,true)
				draw_line(p+v*(radius+4),p+v*(radius+12),Color(col,.8),2,true)
		else:
			draw_colored_polygon(PackedVector2Array([p-across*3,p+across*3,end+across*width,end-across*width]),Color(col,.04+urgency*.065))
			draw_line(p,end,Color("172334",.40),3.2,true)
			draw_line(p,end,Color(col,.38+urgency*.30),1.2,true)
			var offset: float = fposmod(game.clock*1.3,1)
			for k in range(7):
				var t: float = (k+offset)/7
				var q: Vector2 = p.lerp(end,t)
				draw_line(q-across*4,q+across*4,Color("172334",.42),3.3,true)
				draw_line(q-across*4,q+across*4,Color(col,.42+urgency*.35),1.5,true)
		draw_arc(p,11,0,TAU,20,Color(col,.8),1.6,true)

func _draw_lasers() -> void:
	var halo_zones: Array[Dictionary]=[]
	var controls=game.get("visual_controls")
	var halo_enabled: bool=controls==null or controls.enabled("laser_glow")
	var lasers = game.get("lasers")
	if lasers==null: return
	for beam in lasers:
		var age: float = float(beam.age)
		var warning: float = maxf(.001,float(beam.warning))
		var active: float = maxf(.001,float(beam.active))
		var x: float = float(beam.x)
		var half_width: float = float(beam.width)*.5
		var z_from: float = float(beam.z_from)
		var z_to: float = float(beam.z_to)
		if game.gameplay_view.mode==game.GameplayView.SHOULDER:
			# Clip only drawing beyond the viewport bottom, before the trailing
			# camera near plane. The authoritative beam still ends at z=24.
			z_to=minf(z_to,game.LaserGeometry.measured_bottom_z(game)+.4)
			if z_to<=z_from:continue # Entire beam is behind the visible lower plane.
		if age<0 or age>=warning+active+.18 or half_width<=0 or absf(z_to-z_from)<.001: continue
		# The outer ribbon is exactly the collision strip, not an estimated pixel
		# width. All four corners use the same world height as hostile bullets.
		var a: Vector2 = game.screen_pos(Vector2(x-half_width,z_from),1.25)
		var b: Vector2 = game.screen_pos(Vector2(x+half_width,z_from),1.25)
		var c: Vector2 = game.screen_pos(Vector2(x+half_width,z_to),1.25)
		var d: Vector2 = game.screen_pos(Vector2(x-half_width,z_to),1.25)
		var source: Vector2 = (a+b)*.5
		var end: Vector2 = (c+d)*.5
		var axis: Vector2 = (end-source).normalized()
		var side: Vector2 = (b-a).normalized()
		var length: float = source.distance_to(end)
		var radius: float = source.distance_to(b)
		var phase: int = clampi(int(beam.phase),0,2)
		var color: Color = [Color("ff526a"),Color("ff48b0"),Color("bf81ff")][phase]
		if age<warning:
			# Hollow, dashed amber rails are SAFE charging lanes for the whole
			# warning interval. No continuous white core appears before activation.
			var charge: float = clampf(age/warning,0,1)
			var pulse: float = .72+.18*sin(age*26)
			draw_colored_polygon(PackedVector2Array([a,b,c,d]),Color("301b1e",.13))
			for edge in [[a,d],[b,c]]:
				draw_line(edge[0],edge[1],Color("271725",.72),3.6,true)
				draw_line(edge[0],edge[1],Color(AMBER,pulse),1.2,true)
			var offset: float = fposmod(age*36,30)
			for k in range(int(length/30)+1):
				var distance: float = k*30+offset
				if distance>=length: continue
				var p: Vector2 = source+axis*distance
				var q: Vector2 = source+axis*minf(length,distance+11)
				draw_line(p,q,Color("271725",.90),3.7,true)
				draw_line(p,q,Color("ffd49a",.62+charge*.28),1.4,true)
				if k%3==0:
					draw_line(p-side*radius*.64,p+side*radius*.64+axis*5,Color(AMBER,.44),1,true)
			# Compact charge turbine, kept at the real emitter instead of a large
			# full-screen flare that would cover the aircraft or nearby bullets.
			draw_circle(source,radius+5,Color("261a2c",.80))
			draw_arc(source,radius+5,-PI*.5,-PI*.5+TAU*charge,32,Color(AMBER,.96),2.2,true)
			for k in range(4):
				var spoke: Vector2 = Vector2.RIGHT.rotated(age*2+k*PI*.5)
				draw_line(source+spoke*(radius+8),source+spoke*(radius+12),Color(AMBER,.80),1.5,true)
			draw_circle(source,2+charge*2.5,Color("ffd49a"))
		elif age<warning+active:
			# Abrupt solid-on/solid-off matches the active collision interval.
			# Local additive bloom is below this exact saturated hazard boundary.
			var firing: float = age-warning
			var pulse: float = .88+.12*sin(firing*81)
			if halo_enabled:
				halo_zones.append_array(preload("res://selective_combat_fx.gd").laser_fringe_layers(a,b,c,d,color,firing))
			draw_colored_polygon(PackedVector2Array([a,b,c,d]),Color("391a39"))
			draw_colored_polygon(PackedVector2Array([a.lerp(b,.055),a.lerp(b,.945),d.lerp(c,.945),d.lerp(c,.055)]),Color(color,.96))
			draw_line(a,d,Color("261a32"),1.4,true)
			draw_line(b,c,Color("261a32"),1.4,true)
			draw_colored_polygon(PackedVector2Array([a.lerp(b,.27),a.lerp(b,.73),d.lerp(c,.73),d.lerp(c,.27)]),Color("fff2cf",pulse))
			draw_line(source,end,Color("ffffff",.97),maxf(1,radius*.27),true)
			for k in range(int(length/64)+1):
				var distance: float = fposmod(k*64+firing*330,length)
				var p: Vector2 = source+axis*distance
				draw_line(p-side*radius*.72,p+side*radius*.72-axis*5,Color(WHITE,.56),1.3,true)
			var flare: float = 1-clampf(firing/.15,0,1)
			draw_circle(source,radius+5,Color(color,.24+flare*.22))
			draw_arc(source,radius+6+flare*7,0,TAU,32,Color(color,.88),1.8,true)
			draw_circle(source,radius*.65,Color("fff5d7"))
			draw_line(source-side*(radius+9),source+side*(radius+9),Color(WHITE,.76),1.7,true)
		else:
			# Safe afterglow is deliberately broken and faint, never the solid
			# white firing ribbon. It disappears over the .18-second cleanup tail.
			var fade: float = 1-clampf((age-warning-active)/.18,0,1)
			for k in range(int(length/42)+1):
				var distance: float = k*42
				if distance>=length: continue
				draw_line(source+axis*distance,source+axis*minf(length,distance+17),Color(color,.26*fade),maxf(1,radius*.40*fade),true)
			draw_arc(source,radius+9+(1-fade)*8,0,TAU,28,Color(color,.45*fade),1.2,true)

	if not halo_zones.is_empty():
		if not is_instance_valid(laser_glow_layer):
			laser_glow_layer=preload("res://selective_combat_fx.gd").LaserGlowLayer.new()
			add_child(laser_glow_layer)
		laser_glow_layer.set_zones(halo_zones)

func _draw_bullets() -> void:
	# The shared FlightSignals node draws the solids behind this focus overlay.
	focus_threats.draw(self,game)

func _draw_hitbox() -> void:
	if game.state in [game.State.LOST] or game.respawn>0: return
	var p: Vector2 = game.screen_pos(game.player_pos,1.27)
	if game.invulnerable>0:
		draw_arc(p,31,game.clock*2,game.clock*2+TAU*.7,40,Color(.35,.88,1,.75),1.8,true)
		draw_arc(p,35,-game.clock*2,-game.clock*2+TAU*.3,24,Color(.5,.94,1,.48),1.3,true)
	# Only this exact white circle is vulnerable, the surrounding ring is a visual locator.
	var radius := p.distance_to(game.screen_pos(game.player_pos+Vector2(game.PLAYER_HIT_RADIUS,0),1.27))
	draw_circle(p,maxf(7.0, radius + 2.5),Color(.02,.07,.16,.95))
	draw_arc(p,maxf(6.5, radius + 2.0),0,TAU,24,CYAN,1.3,true)
	draw_circle(p,radius,WHITE)

func _draw_pickups() -> void:
	for drop in game.drops:
		var p: Vector2 = game.screen_pos(drop.pos,1.25)
		var pulse: float = sin(game.clock*5)*2
		draw_circle(p,23+pulse,Color(.2,.75,1,.18))
		draw_arc(p,21,game.clock,game.clock+TAU*.76,32,CYAN,1.7,true)
		draw_colored_polygon(PackedVector2Array([p+Vector2(0,-16),p+Vector2(16,0),p+Vector2(0,16),p+Vector2(-16,0)]),Color("08295b"))
		draw_polyline(PackedVector2Array([p+Vector2(0,-16),p+Vector2(16,0),p+Vector2(0,16),p+Vector2(-16,0),p+Vector2(0,-16)]),CYAN,2.4,true)
		display("P",p+Vector2(-6,-8),16,WHITE,0)
	for enemy in game.enemies:
		if enemy.drop:
			var p: Vector2 = game.screen_pos(enemy.pos,1.25)
			draw_arc(p,36,PI*1.12,PI*1.88,20,Color(.4,.89,1,.65),1.3,true)

func _draw_effects() -> void:
	for ring in game.rings:
		var t: float = clampf(ring.age/ring.max,0,1)
		var p: Vector2 = game.screen_pos(ring.pos,1.25)
		var radius: float = ring.scale*(1-pow(1-t,3))*39
		draw_arc(p,radius,0,TAU,48,Color(ring.color,(1-t)*.85),maxf(1,4*(1-t)),true)
		draw_arc(p,radius*.77,.25,4.5,40,Color(WHITE,(1-t)*.42),maxf(.8,2*(1-t)),true)
		if t<.22:
			draw_circle(p,radius*.55,Color(1,.86,.55,(.22-t)*2.8))
			draw_line(p-Vector2(radius*1.6,0),p+Vector2(radius*1.6,0),Color(1,.95,.78,(.22-t)*3.5),2,true)
	# Lit three-dimensional sparks already cover these impacts in both eyes.
	# Keep the original fallback for the player's reduced-effects setting.
	if is_instance_valid(game.selective_combat_fx) and game.selective_combat_fx.enabled:
		return
	for particle in game.particles:
		var p: Vector2 = game.screen_pos(particle.pos,particle.height)
		var t: float = clampf(particle.life/particle.max,0,1)
		var r: float = maxf(.4,particle.size*42*t)
		var tail: Vector2 = game.screen_pos(particle.pos-particle.vel*.055,particle.height)
		var axis: Vector2 = (p-tail).normalized()
		if axis.length_squared()<.1: axis=Vector2.UP
		var end: Vector2 = p-axis*maxf(r*3,p.distance_to(tail)*(0.5+t))
		draw_line(p,end,Color(particle.color,t*.26),r*3,true)
		draw_line(p,end,Color(particle.color,t*.9),maxf(1,r*1.05),true)
		draw_circle(p,r,Color(particle.color,t))
		if t>.3: draw_line(p,end.lerp(p,.35),Color(1,.98,.88,t),maxf(.7,r*.38),true)

func _transform_time() -> float:
	var timer = game.get("boss_transform")
	return 0.0 if timer==null else float(timer)

static func boss_health_display(g) -> Dictionary:
	var health: float=clampf(g.boss_hp/g.boss_health,0.0,1.0)
	var dividers: Array=[.34,.68]
	return {"health":health,"dividers":dividers}

func _draw_boss_bar() -> void:
	var phase: int = clampi(int(game.boss_phase),0,2)
	var accent: Color = [AMBER,RED,Color("cf9dff"),Color("e8a6ff")][phase]
	panel(Rect2(18,121,504,65),Color(.025,.065,.10,.93),Color(CYAN,.48))
	draw_line(Vector2(18,121),Vector2(98,121),accent,2,true)
	display(str(game.stage_info().boss_code),Vector2(31,131),10,accent,1.0)
	txt(str(game.stage_info().boss_name),Vector2(172,144),17,WHITE)
	right(str(game.stage_info().forms[phase]),Vector2(508,143),15,WHITE)
	display("0%d"%(phase+1),Vector2(476,150),11,accent,.2)
	var hp_display: Dictionary=boss_health_display(game)
	var health: float=hp_display.health
	draw_rect(Rect2(31,169,477,7),Color("2d3745"))
	draw_rect(Rect2(31,169,477*health,7),accent)
	draw_rect(Rect2(31,169,477*health,2),Color(WHITE,.60))
	for fraction in hp_display.dividers: draw_line(Vector2(31+477*fraction,169),Vector2(31+477*fraction,176),DARK,3)

func _draw_transform(timer: float) -> void:
	if game.state!=game.State.PLAYING: return
	var phase: int = clampi(int(game.boss_phase),0,2)
	var alpha: float = minf(1,timer*2)
	var pulse: float = .55+.45*sin(game.clock*16)
	var accent: Color = RED if phase==1 else Color("cf9dff")
	# Leave the model visible in each lens. The shoulder view has room in
	# the sky, while the top-down view has room below the feet.
	var offset := 0.0
	offset = -180.0 if game.gameplay_view.world_render_mode() == game.gameplay_view.SHOULDER else 61.0
	var distance := absf(game.screen_pos(game.player_pos, 1.27).y - (476.0 + offset))
	alpha *= lerpf(.16, 1.0, smoothstep(55., 100., distance))
	draw_set_transform(Vector2(0, offset))
	draw_colored_polygon(PackedVector2Array([Vector2(32,447),Vector2(270,428),Vector2(508,447),Vector2(480,524),Vector2(60,524)]),Color(.025,.035,.085,.82*alpha))
	draw_line(Vector2(53,440),Vector2(170,431),Color(accent,.9*alpha),2,true)
	draw_line(Vector2(370,431),Vector2(487,440),Color(accent,.9*alpha),2,true)
	display_center(str(game.stage_info().shifts[maxi(0,phase-1)]),449,27,Color(WHITE,alpha),2.0)
	center(str(game.stage_info().forms[phase])+" / 武装重构",505,19,Color(accent,alpha))
	for side in [-1,1]:
		var x: float = 270+side*(225+pulse*5)
		chevron(Vector2(x,478),8,Color(accent,alpha))
	draw_set_transform(Vector2.ZERO)

func _draw_warning() -> void:
	# Read the existing warning timer: pause/retry/Boss timing remains owned by
	# the unchanged combat state machine. Never animate the whole banner.
	if game.state==game.State.PLAYING and not game.restart_confirmation:
		boss_warning_art.show_warning(4.1-game.warning_timer)

func _draw_boss_defeat() -> void:
	# The 3D sequence owns the spectacle. Keep the target legible and the centre clear.
	var elapsed: float = float(game.get("boss_defeat_t"))
	var alpha: float = clampf((elapsed-.65)/.65,0,1)
	var end_time: float = 3.6
	alpha *= clampf((end_time-elapsed)/.45,0,1)
	if alpha<=0: return
	draw_rect(Rect2(0,0,540,72),Color(.02,.055,.08,.72*alpha))
	draw_rect(Rect2(0,822,540,138),Color(.02,.055,.08,.77*alpha))
	draw_line(Vector2(179,852),Vector2(232,852),Color(CYAN,.65*alpha),1,true)
	draw_line(Vector2(308,852),Vector2(361,852),Color(CYAN,.65*alpha),1,true)
	_wing_mark(Vector2(270,851),18,Color(AMBER,alpha))
	display_center("TARGET DOWN",882,19,Color(WHITE,alpha),2.8)
	center(str(game.stage_info().boss_name)+" · 击破确认",936,16,Color(CYAN,alpha))

func _draw_pause() -> void:
	game.menu_ui.draw_pause(self,game)

func _identification_box(point: Vector2, width: float, below: bool) -> Rect2:
	var x := clampf(point.x - width * .5, 12., 528. - width)
	var y := clampf(point.y + (43. if below else -106.), 116., 823.)
	return Rect2(x, y, width, 70.)

func identification_layout(card: Dictionary) -> Dictionary:
	var point: Vector2=game.screen_pos(card.get("pos",Vector2.ZERO),float(card.get("height",1.25)))
	var label: String=str(game.CampaignInfo.NAMES.get(card.kind,str(card.kind).to_upper())).to_upper()
	var text_height:=24.0
	while text_height>19 and display_width(label,text_height,1.0)>293: text_height-=1.0
	var width: float=clampf(display_width(label,text_height,1.0)+41.0,190.0,335.0)
	var rect:=_identification_box(point, width, bool(card.get("below",false)))
	var endpoint:=Vector2(clampf(point.x,rect.position.x+12,rect.end.x-12),rect.end.y if point.y>rect.get_center().y else rect.position.y)
	return {"point":point,"rect":rect,"endpoint":endpoint,"label":label,"text_height":text_height}

func role_opacity(pos: Vector2, ground: bool, key: bool) -> float:
	if projectile_renderer == null or not is_instance_valid(_guide_camera): return 1.0
	var point := _guide_camera.unproject_position(Vector3(pos.x, .02 if ground else 1.25, pos.y))
	var mark := FlowPresentation.cue_anchor(point, key)
	var half := Vector2(12., 12.) if key else Vector2(7., 5.)
	return projectile_renderer.label_opacity(Rect2(mark - half, half * 2.))

func _draw_unit_identifiers() -> void:
	if game.unit_cards.is_empty() or game.warning_timer>0 or game.boss_spawned: return
	var card: Dictionary=game.unit_cards[0]
	var layout: Dictionary=identification_layout(card)
	var alpha: float=minf(smoothstep(0.0,.13,card.age),1.0-smoothstep(card.duration-.25,card.duration,card.age))
	alpha*=1.0-clampf(float(card.get("dead_time",0.0))/.16,0.0,1.0)
	var point: Vector2=layout.point
	var rect: Rect2=layout.rect
	if projectile_renderer != null and is_instance_valid(_guide_camera):
		var pos: Vector2 = card.get("pos",Vector2.ZERO)
		var anchor := _guide_camera.unproject_position(Vector3(pos.x, float(card.get("height",1.25)), pos.y))
		var card_box := _identification_box(anchor, rect.size.x, bool(card.get("below",false)))
		alpha *= projectile_renderer.label_opacity(card_box)
		if alpha < .001: return
	var roles: Dictionary={"mig29":"制空战斗机","mirage2000":"三角翼截击机","f14":"舰载截击机","su25":"重装攻击机","a10":"低空攻击机","t72":"主战坦克","s300":"防空导弹阵地","ah1z":"武装直升机","ka52":"共轴武装直升机"}
	# The connector shares the tag's visibility. A disappearing target fades
	# here instead of teleporting.
	draw_line(layout.endpoint,point,Color(CYAN,.58*alpha),1.2,true)
	for side in [-1,1]:
		draw_polyline(PackedVector2Array([point+Vector2(side*22,-9),point+Vector2(side*27,-9),point+Vector2(side*27,1)]),Color(AMBER,.8*alpha),1.3,true)
	panel(rect,Color(.02,.07,.105,.76*alpha),Color(.45,.76,.89,.84*alpha))
	draw_colored_polygon(PackedVector2Array([rect.position+Vector2(3,14),rect.position+Vector2(8,6),rect.position+Vector2(12,6),rect.position+Vector2(7,14)]),Color(AMBER,alpha))
	display("CONTACT",rect.position+Vector2(18,5),8,Color(CYAN,alpha),1.6)
	display(layout.label,rect.position+Vector2(17,23),layout.text_height,Color(WHITE,alpha),1.0)
	txt(str(roles.get(card.kind,"敌方单位")),rect.position+Vector2(18,63),14,Color(AMBER,alpha))
	chevron(Vector2(rect.end.x-14,rect.position.y+39),5,Color(CYAN,alpha))

func _draw_focus() -> void:
	var focus=game.graze_focus
	if focus.strength<=.001: return
	var a: float=focus.strength
	var p: Vector2=game.screen_pos(game.player_pos)
	# Fine arcs sit behind live bullets; the actual hit marker follows camera projection.
	var r: float=39.0+(1.0-a)*14.0
	for side in [0,1]:
		var angle: float=game.clock*.7+side*PI
		draw_arc(p,r,angle,angle+1.15,18,Color(CYAN,.46*a),1.4,true)
	draw_line(Vector2(18,904),Vector2(18+106*a,904),Color(CYAN,.8*a),2,true)
	display("SLOW",Vector2(20,883),13,Color(WHITE,.9*a),1.2)
	if game.focus_burst.eligible(game):
		_draw_burst_pop(p,focus.active_age)
		display("LASER X3",Vector2(164,888),14,Color("ffd477"),1.2)
		var left: float=clampf(1.0-focus.active_age/focus.TOTAL_SECONDS,0,1)
		draw_line(Vector2(164,910),Vector2(164+140*left,910),Color("ffd477"),2,true)

func _draw_burst_pop(hero: Vector2, age: float) -> void:
	if age<0.0 or age>=.72: return
	var alpha: float=smoothstep(0,.045,age)*(1.0-smoothstep(.40,.72,age))
	var width: float=lerpf(300.0,174.0,smoothstep(0,.20,age))
	var size:=Vector2(width,width*2.0/3.0)
	var center:=hero+Vector2(0,-111.0-smoothstep(0,.72,age)*21.0)
	center.x=clampf(center.x,105.0,435.0)
	center.y=clampf(center.y,246.0,777.0)
	# A short fixed set of streaks and a reused vector texture; no particles,
	# new meshes or materials. Hostile bullets and the hitbox paint afterwards.
	for i in range(10):
		var angle: float=TAU*i/10.0+.12
		var direction:=Vector2.from_angle(angle)
		var near: Vector2=center+direction*width*.38
		var far: Vector2=center+direction*width*(.54+.12*(i%2))
		draw_line(near,far,Color(AMBER,.52*alpha),1.8,true)
	draw_texture_rect(BURST_ART,Rect2(center-size*.5+Vector2(2,3),size),false,Color(.03,.15,.18,.55*alpha))
	draw_texture_rect(BURST_ART,Rect2(center-size*.5,size),false,Color(1,1,1,.90*alpha))
