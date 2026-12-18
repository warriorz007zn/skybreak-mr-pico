extends Node2D
## Canvas-only, deterministic clear celebration. Never mutates combat state.
const DISPLAY_FONT = preload("res://assets/SkyBreakDisplay.otf")
const SUPPLEMENT = preload("res://assets/PresentationDisplaySupplement.otf")
const CYAN := Color("6bdbf3")
const GOLD := Color("dfb466")
const LENGTH := .76
var grade := "none"
var core_kill := false
var age := -1.0
var reduced_motion := false
const REVEAL_CENTER := Vector2(270,460)

# Absolute-time envelope: interrupt/resume cannot spawn or stack tweens.
static func reveal_scale(t: float, reduced: bool=false) -> float:
	if reduced:return 1.0
	# Anticipation compresses before a fast, readable burst. One small recoil
	# settles by .33 s, leaving the existing hold/fade/total duration intact.
	if t<=0.0:return .58
	if t<.055:return lerpf(.58,.46,smoothstep(0.0,.055,t))
	if t<.14:
		var u:=clampf((t-.055)/.085,0.0,1.0)
		return lerpf(.46,1.18,1.0-pow(1.0-u,3.0))
	if t<.25:return lerpf(1.18,.98,smoothstep(.14,.25,t))
	return lerpf(.98,1.0,smoothstep(.25,.33,t))

static func reveal_alpha(t: float, reduced: bool=false) -> float:
	var entrance:float=smoothstep(0.0,.075,t) if reduced else lerpf(.22,.56,smoothstep(0.0,.055,t)) if t<.055 else lerpf(.56,1.0,smoothstep(.055,.10,t))
	return entrance*(1.0-smoothstep(.57,LENGTH,t))

static func streak_alpha(t: float, reduced: bool=false) -> float:
	return 0.0 if reduced else .65*smoothstep(.045,.075,t)*(1.0-smoothstep(.10,.22,t))

func set_reveal_time(t: float, reduced: bool=false) -> void:
	age=t;reduced_motion=reduced
	var amount:=reveal_scale(t,reduced)
	scale=Vector2.ONE*amount
	position=REVEAL_CENTER*(1.0-amount)
	queue_redraw()

func _draw() -> void:
	paint(self,grade,age,DISPLAY_FONT,core_kill,reduced_motion)

static func flash_alpha(t: float) -> float:
	# A single gently eased impulse, below an opaque white flash; no strobe.
	return .25*sin(PI*clampf(t/.16,0.0,1.0)) if t>=0.0 and t<.16 else 0.0

static func paint(h, award: String, t: float, font: Font = DISPLAY_FONT, core: bool=false, reduced: bool=false) -> void:
	if t<0.0 or t>=LENGTH:return
	if award not in ["break","perfect"] and not core:return
	var marks=preload("res://core_award.gd")
	var tint:Color=marks.ink(award,core)
	var alpha:float=reveal_alpha(t,reduced)
	var rise:float=0.0 if reduced else 16.0*(1.0-smoothstep(.055,.14,t))
	var center:=Vector2(270,460+rise)
	# Four short trailing cuts follow the aircraft's upper-left to lower-right
	# exit direction. Bounded outside the glyph, no full-screen flash/rings.
	var streak:float=streak_alpha(t,reduced)
	if streak>0.0:
		var travel:=smoothstep(.045,.22,t)
		for side in [-1.0,1.0]:
			for i in range(2):
				var tip:=center+Vector2(side*(142.0+float(i)*29.0),-63.0+float(i)*20.0)+Vector2(21,15)*travel
				h.draw_line(tip-Vector2(46,33)*(1.0-travel*.6),tip,Color(tint,streak),2.0-float(i)*.5,true)
	# One bounded instrument plaque. No screen flash, orbiting rings, stacked
	# glyphs or repeated rank in the secondary core label.
	var height:float=230 if award in ["break","perfect"] else 100
	var rect:=Rect2(center-Vector2(216,height*.5),Vector2(432,height))
	h.draw_rect(rect,Color("061522",.89*alpha))
	for side in [-1.0,1.0]:
		var x:float=center.x+side*216
		h.draw_polyline(PackedVector2Array([Vector2(x-side*32,rect.position.y),Vector2(x,rect.position.y),Vector2(x,rect.position.y+28)]),Color(tint,.8*alpha),1.5,true)
		h.draw_polyline(PackedVector2Array([Vector2(x,rect.end.y-28),Vector2(x,rect.end.y),Vector2(x-side*32,rect.end.y)]),Color(tint,.8*alpha),1.5,true)
	if award in ["break","perfect"]:
		var text:String="完美" if award=="perfect" else "破"
		var size:int=96 if award=="perfect" else 124
		marks.label(h,text,center+Vector2(0,30),size,Color(tint,alpha),true)
		if award=="perfect" and core:
			marks.wings(h,center+Vector2(0,50),220,Color(GOLD,.95*alpha))
			# Three quiet diamond glints, reserved for the combined highest award.
			for i in range(3):
				var p:Vector2=center+Vector2((i-1)*22,-87)
				var sparkle_size:float=5 if i==1 else 3
				h.draw_colored_polygon(PackedVector2Array([p+Vector2(0,-sparkle_size),p+Vector2(sparkle_size,0),p+Vector2(0,sparkle_size),p-Vector2(sparkle_size,0)]),Color(tint,alpha*.85))
		if core:
			marks.core_mark(h,center+Vector2(-64,84),8,Color(tint,alpha))
			marks.label(h,"核心击破",center+Vector2(15,92),24,Color(tint,alpha))
		else:
			marks.label(h,"击破率 100%" if award=="perfect" else "击破率 95%+",center+Vector2(0,92),20,Color("a8c5e2",alpha))
	else:
		marks.core_mark(h,center+Vector2(-82,0),10,Color(CYAN,alpha))
		marks.label(h,"核心击破",center+Vector2(17,11),32,Color(CYAN,alpha))
