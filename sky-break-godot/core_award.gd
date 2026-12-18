extends RefCounted
## Presentation metadata only: never replaces the exact campaign grade/gates.
const Campaign = preload("res://stage_grade.gd")
const CYAN := Color("6bdbf3")
const GOLD := Color("ffd16c")
const PERFECT_CORE := Color("ffe9a3")
static func describe(result: Dictionary) -> Dictionary:
	var grade: String=Campaign.grade(result)
	var core: bool=result.get("robot_core_kill",false)==true
	return {"grade":grade,"core":core,"gold_break":grade=="break" and core,"perfect_core":grade=="perfect" and core,
		"text":"完美" if grade=="perfect" else "破" if grade=="break" else "",
		"color":PERFECT_CORE if grade=="perfect" and core else GOLD if core or grade=="perfect" else CYAN,
		"caption":"完美 · 核心击破" if grade=="perfect" and core else "破 · 核心击破" if grade=="break" and core else "核心击破" if core else "普通击破 · 核心未击破"}

static func death_title(core: bool) -> String:
	return "核心击破 / CORE SHATTER" if core else "装甲击破 / ARMOR DESTROYED"

static func death_rings(g, final: bool=false) -> void:
	# Fixed geometry, no gameplay RNG/state/rewards. Core death has twin gold
	# shock rings plus a cyan inner ring; ordinary death keeps its original FX.
	if not g.robot_core_kill:return
	for i in range(3):
		g.rings.append({"pos":g.boss_pos,"age":0.0,"max":1.05+float(i)*.18,"scale":(10.0 if final else 3.1)+float(i)*1.5,"color":CYAN if i==1 else GOLD})

static func death_pose(g) -> void:
	# Called after restoring the original death transform each frame: the
	# ruptured core pulls the armor inward instead of the ordinary slow fall.
	if not g.robot_core_kill or not is_instance_valid(g.boss):return
	var collapse:float=smoothstep(.20,2.0,g.boss_defeat_t)
	g.boss.scale*=Vector3(1.0-.22*collapse,1.0-.12*collapse,1.0-.22*collapse)
	# A single short backward recoil, then loss of chest support. No strobe or
	# repeated shaking; original defeat clock and authoritative root are intact.
	var recoil: float=sin(clampf(g.boss_defeat_t/.34,0.0,1.0)*PI)*.16
	g.boss.rotate_object_local(Vector3.RIGHT,recoil-.23*collapse)
	var head: Node3D=g.boss.get_node_or_null("robotHead")
	if head!=null:head.rotation.x+=.32*collapse
	for part_name in ["wingL","wingR"]:
		var wing: Node3D=g.boss.get_node_or_null(part_name)
		if wing!=null:wing.rotation.z+=(.24 if part_name=="wingL" else -.24)*collapse

# Shared award typography. A flat, crisp face replaces the old stacked bevels.
# The wing engraving is reserved for perfect + core; color alone is not relied on.
const FACE = preload("res://assets/SkyBreakDisplay.otf")
const READ = preload("res://assets/SkyBreakRead.otf")
const FALLBACK = preload("res://assets/PresentationDisplaySupplement.otf")

static func ink(grade: String, core: bool) -> Color:
	return PERFECT_CORE if grade=="perfect" and core else GOLD if grade=="perfect" or (grade=="break" and core) else CYAN

static func label(h, text: String, center: Vector2, size: int, color: Color, display: bool=false) -> void:
	var face:Font=FACE if display else READ
	if display and face.fallbacks.is_empty():face.fallbacks=[FALLBACK]
	var x:float=center.x-face.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x*.5
	if display:
		h.draw_string_outline(face,Vector2(x,center.y),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,2,Color("06131e",color.a*.9))
	h.draw_string(face,Vector2(x,center.y),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

static func core_mark(h, center: Vector2, size: float, color: Color) -> void:
	# Split diamond: not a crown, and not another grade.
	for side in [-1.0,1.0]:
		h.draw_polyline(PackedVector2Array([center+Vector2(side*2,-size),center+Vector2(side*size,0),center+Vector2(side*2,size)]),color,1.6,true)
	h.draw_line(center+Vector2(-size*.3,size*.3),center+Vector2(size*.3,-size*.3),color,1.4,true)

static func wings(h, center: Vector2, width: float, color: Color) -> void:
	for side in [-1.0,1.0]:
		for i in range(3):
			var x:float=width*.5+float(i)*8
			var p:=center+Vector2(side*x,float(i)*3)
			h.draw_colored_polygon(PackedVector2Array([p+Vector2(0,-3),p+Vector2(side*7,-7),p+Vector2(side*10,-5),p+Vector2(side*3,0)]),color)

static func draw_compact(h, result: Dictionary, rect: Rect2) -> void:
	var a:=describe(result)
	if a.grade=="none":
		if a.core:core_mark(h,rect.get_center(),minf(8,rect.size.y*.25),CYAN)
		return
	var c:Color=ink(a.grade,a.core)
	var size:int=30 if rect.size.y>=46 else 22 if rect.size.y>30 else 14
	h.draw_rect(rect,Color("102b3c"),true)
	h.draw_line(rect.position+Vector2(0,rect.size.y),rect.end,Color(c,.7),1.3,true)
	label(h,a.text,rect.get_center()+Vector2(0,size*.35),size,c,true)
	if a.perfect_core:
		h.draw_line(rect.position+Vector2(4,3),Vector2(rect.end.x-4,rect.position.y+3),c,1,true)
	if a.core:core_mark(h,rect.end-Vector2(6,6),3.0,c)

static func draw_hero(h, result: Dictionary, rect: Rect2) -> void:
	var a:=describe(result);var c:Color=ink(a.grade,a.core)
	h.panel(rect,Color("102a3b"),Color(c,.70))
	var left:float=rect.position.x;var top:float=rect.position.y
	var grade_text:String=a.text if not a.text.is_empty() else "通关"
	var size:int=56 if a.grade=="break" else 40 if a.grade=="perfect" else 28
	label(h,grade_text,Vector2(left+85,top+68),size,c,true)
	if a.perfect_core:wings(h,Vector2(left+85,top+72),90,Color(GOLD,.85))
	h.draw_line(Vector2(left+170,top+18),Vector2(left+170,rect.end.y-18),Color(c,.24),1,true)
	h.txt("本关战果",Vector2(left+190,top+22),16,Color("a8c5e2"))
	var core:bool=a.core
	if core:core_mark(h,Vector2(left+200,top+49),8,c)
	h.txt("核心击破" if core else "装甲击破" if result.get("boss_destroyed",false) else "核心未击破",Vector2(left+218 if core else left+190,top+55),22,c if core else Color("e4f3ff"))
	var subtitle:String="击破率 100%" if a.grade=="perfect" else "击破率 95%+" if a.grade=="break" else "击破率 <95%"
	h.txt(subtitle,Vector2(left+190,top+84),16,Color("a8c5e2"))
