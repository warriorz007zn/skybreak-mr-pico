extends RefCounted
const INK := Color("071823")
const ARMED := Color("d9bd83")
const ESCORT := Color("91acb5")
const OMEN := Color(.13,.21,.29,.55)
static var SWAN := PackedVector2Array([Vector2(-46,3),Vector2(-13,-4),Vector2(-4,-13),Vector2(4,-13),Vector2(13,-4),Vector2(46,3),Vector2(16,7),Vector2(5,5),Vector2(0,13),Vector2(-5,5),Vector2(-16,7)])
static func omen_visible(g) -> bool:
 return not g.boss_spawned and not g.boss_dead and g.stage_time>=75.0 and g.warning_timer<=0.0

static func armed(e: Dictionary) -> bool:
 return not e.fire_times.is_empty()

static func key_target(e: Dictionary) -> bool:
 return str(e.formation.get("shape",""))=="firepoint"

static func cue_visible(p: Vector2) -> bool:
 # Include the entry margin BEFORE full prefire. The old y>=185 filter hid
 # role marks at real first warnings (y=129.45 and y=127.53). No firing gate
 # is changed. Offscreen-margin cues are clamped below the 109px HUD header.
 return p.is_finite() and p.x>=-36.0 and p.x<=576.0 and p.y>=70.0 and p.y<=800.0

static func cue_anchor(p: Vector2,is_key: bool) -> Vector2:
 return Vector2(clampf(p.x,18.0,522.0),clampf(p.y+(20.0 if is_key else 13.0),122.0,800.0))

static func draw(canvas: Node2D,g) -> void:
 if omen_visible(g):
  canvas.draw_set_transform(Vector2(270,147))
  canvas.draw_colored_polygon(SWAN,OMEN)
  canvas.draw_set_transform(Vector2.ZERO)
  canvas.txt("前方大型目标 · 继续回收",Vector2(188,175),12,ESCORT)
 if g.boss_spawned:return
 for e in g.enemies:
  var ground: bool=bool(e.ground)
  var p: Vector2=g.screen_pos(e.pos,.02 if ground else 1.25)
  if not cue_visible(p):continue
  var is_key: bool=key_target(e)
  var is_armed: bool=armed(e)
  var mark: Vector2=cue_anchor(p,is_key)
  var opacity: float=canvas.role_opacity(e.pos,ground,is_key) if canvas.has_method("role_opacity") else 1.0
  if opacity<=0.:continue
  var color: Color=ARMED if is_armed else ESCORT
  color.a*=opacity
  canvas.draw_line(mark+Vector2(-5,0),mark+Vector2(5,0),Color(INK,INK.a*opacity),5.0,true)
  if not is_armed:
   canvas.draw_line(mark+Vector2(-4,0),mark+Vector2(4,0),color,1.5,true)
  else:
   canvas.draw_line(mark+Vector2(-3,-2),mark+Vector2(-3,4),color,2.0,true)
   canvas.draw_line(mark+Vector2(3,-2),mark+Vector2(3,4),color,2.0,true)
  if is_key:
   if ground:
    canvas.draw_line(mark+Vector2(-10,-4),mark+Vector2(-10,6),color,1.5,true)
    canvas.draw_line(mark+Vector2(-10,6),mark+Vector2(10,6),color,1.5,true)
    canvas.draw_line(mark+Vector2(10,6),mark+Vector2(10,-4),color,1.5,true)
   else:
    canvas.draw_line(mark+Vector2(-10,2),mark+Vector2(0,-6),color,1.5,true)
    canvas.draw_line(mark+Vector2(0,-6),mark+Vector2(10,2),color,1.5,true)
   if int(e.pattern)==20:canvas.draw_arc(mark,12,-PI*.85,-PI*.15,10,color,1.5,true)
  if str(e.formation.get("route",""))=="cross" and int(e.formation.get("member_index",-1))==0 and float(e.age)<2.2:
   var direction: float=float(e.formation.get("direction",1.0))
   var tip: Vector2=Vector2(clampf(p.x+direction*18,18,522),clampf(p.y,122,800))
   canvas.draw_line(tip-Vector2(direction*6,4),tip,color,2.0,true)
   canvas.draw_line(tip-Vector2(direction*6,-4),tip,color,2.0,true)
