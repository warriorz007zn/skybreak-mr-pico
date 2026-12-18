extends RefCounted
const WHITE := Color("e4f3ff")
const CYAN := Color("6bdbf3")
const AMBER := Color("dfb466")
const DIM := Color("a8c5e2")
const INK := Color("08141e")
static func shot_total_text(value: int) -> String:
	return _grouped_score(value)

static func shot_total_size(hud, text: String, width: float=120.0, maximum: int=44) -> int:
	var size:=maximum
	while size>14 and hud.font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width:size-=1
	return size

static func _backdrop(hud, opacity: float = 1.0) -> void:
	hud.draw_rect(Rect2(0,0,540,960),Color(INK,opacity))
	for n in range(7):hud.draw_line(Vector2(0,70+n*136),Vector2(540,n*136-66),Color(CYAN,.025*opacity),1,true)
	hud.draw_line(Vector2(27,27),Vector2(27,76),Color(AMBER,.52*opacity),1.4,true)
	hud.draw_line(Vector2(27,27),Vector2(73,27),Color(AMBER,.8*opacity),1.4,true)

static func _live_view(hud, showcase, opacity: float = 1.0) -> void:
	var texture: Texture2D = hud.gallery_texture(showcase)
	if texture==null: return
	var rect: Rect2 = showcase.display_rect()
	hud.draw_texture_rect(texture,rect,false,Color(1,1,1,opacity))
	# Blend the live viewport's boundaries into the page, never cover the model.
	for j in range(10):
		var alpha: float = pow(1-float(j)/10,1.7)*.96*opacity
		hud.draw_rect(Rect2(0,rect.position.y+j*2,540,2),Color(INK,alpha))
		hud.draw_rect(Rect2(0,rect.end.y-(j+1)*2,540,2),Color(INK,alpha))

static func draw_menu(hud, _showcase) -> void:
	hud.game.menu_ui.draw_title(hud,hud.game)

static func draw_launch(hud, showcase) -> void:
	var t: float = float(hud.game.get("launch_t"))
	var duration: float = float(hud.game.LAUNCH_DURATION)
	var backdrop_alpha: float = clampf((duration-t)/.65,0,1)
	if t<.25:
		draw_menu(hud,showcase)
		var menu_fade: float = 1.0-pow(1.0-clampf(t/.25,0,1),3.0)
		hud.draw_rect(Rect2(0,0,540,960),Color(INK,menu_fade))
	else:
		_backdrop(hud,backdrop_alpha)
	_live_view(hud,showcase,backdrop_alpha)
	var alpha: float = clampf((t-.50)/.4,0,1)*clampf((duration-t)/.5,0,1)
	if alpha>0:
		hud.draw_line(Vector2(207,862),Vector2(247,862),Color(CYAN,.65*alpha),1,true)
		hud.draw_line(Vector2(293,862),Vector2(333,862),Color(CYAN,.65*alpha),1,true)
		hud._wing_mark(Vector2(270,860),15,Color(AMBER,alpha))
		hud.display_center("LAUNCH",888,18,Color(WHITE,alpha),4)
		hud.center("突破长空",940,15,Color(CYAN,alpha))

static func _grouped_score(value: int) -> String:
	var digits: String = str(value)
	var grouped := ""
	for j in range(digits.length()):
		if j>0 and (digits.length()-j)%3==0: grouped+=","
		grouped+=digits[j]
	return grouped

static func _percent_text(result: Dictionary) -> String:
	var total: int=int(result.get("eligible_total",0))
	var destroyed: int=clampi(int(result.get("eligible_destroyed",0)),0,maxi(0,total))
	# Truncate the shown decimal as well: 94.95% must never appear as 95.0%.
	var tenths: int=int((destroyed*1000)/total) if total>0 else 0
	return "%.1f%%"%(tenths/10.0)

static func _draw_grade_badge(hud, result: Dictionary, rect: Rect2) -> void:
	preload("res://core_award.gd").draw_compact(hud,result,rect)
