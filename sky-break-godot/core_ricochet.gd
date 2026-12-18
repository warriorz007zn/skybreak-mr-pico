extends RefCounted
## Render-only continuation of consumed friendly rounds. Never a gameplay shot.
const CAPACITY:=24
const LIFE:=.28
const LENGTHS:=[.90,.95,1.12,1.55,1.27,2.85]
const WIDTHS:=[3.2,3.6,4.5,5.4,3.4,8.0]
const COLORS:=[Color("6bdbf3"),Color("f7c083"),Color("91bdff"),Color("7bfff1"),Color("7ad9ff"),Color("d5ff84")]
var slots:Array[Dictionary]=[]
var cursor:=0
func _init():
 for i in range(CAPACITY):slots.append({"active":false,"age":0.,"point":Vector2.ZERO,"incoming":Vector2.UP,"velocity":Vector2.DOWN,"kind":0,"width":1.,"overdrive":false})
func clear()->void:
 for slot in slots:slot.active=false
 cursor=0
func add(info:Dictionary)->void:
 var point:Vector2=info.get("pos",Vector2(INF,INF))
 var velocity:Vector2=info.get("vel",Vector2.ZERO)
 if not point.is_finite() or not velocity.is_finite() or velocity.length_squared()<.01:return
 var incoming:=velocity.normalized()
 var normal:Vector2=info.get("normal",Vector2.DOWN)
 if not normal.is_finite() or normal.length_squared()<.01:normal=Vector2.DOWN
 normal=normal.normalized()
 var reflected:=incoming-2.*incoming.dot(normal)*normal
 # Clear sideways deflection even for a perfectly central normal-incidence hit.
 var side:float=-1. if point.x<0. else 1.
 reflected=(reflected+Vector2(side*.55,0)).normalized()
 if reflected.dot(incoming)>-.1:reflected=(-incoming+Vector2(side*.55,0)).normalized()
 var slot:Dictionary=slots[cursor];cursor=(cursor+1)%CAPACITY
 slot.active=true;slot.age=0.;slot.point=point;slot.incoming=incoming
 slot.velocity=reflected*clampf(velocity.length()*.48,7.,13.)
 slot.kind=clampi(int(info.get("type",0)),0,5);slot.width=clampf(float(info.get("visual_width",1.)),.5,3.)
 slot.overdrive=int(info.get("power_tier",0))>=6
func tick(dt:float)->void:
 for slot in slots:
  if not slot.active:continue
  slot.age+=maxf(0.,dt)
  if slot.age>=LIFE:slot.active=false
func draw(canvas:CanvasItem,game)->void:
 var inverse:Transform3D=game.camera.global_transform.affine_inverse()
 for slot in slots:
  if not slot.active:continue
  var direction:Vector2=slot.velocity.normalized()
  var travelled:float=slot.velocity.length()*slot.age
  var head:Vector2=slot.point+direction*travelled
  var length:float=LENGTHS[slot.kind]
  var tail:Vector2=head-direction*length if travelled>=length else slot.point-slot.incoming*(length-travelled)
  var col:Color=COLORS[slot.kind]
  if slot.overdrive:col=Color("ffe6a0") if slot.kind in [3,5] else Color("b5edff")
  var alpha:float=1.-smoothstep(.14,LIFE,slot.age)
  var width:float=WIDTHS[slot.kind]*slot.width
  if travelled<length:
   _project_segment(canvas,game,inverse,tail,slot.point,col,width,alpha)
   _project_segment(canvas,game,inverse,slot.point,head,col,width,alpha)
  else:_project_segment(canvas,game,inverse,tail,head,col,width,alpha)
func _project_segment(canvas:CanvasItem,game,inverse:Transform3D,tail:Vector2,head:Vector2,col:Color,width:float,alpha:float)->void:
 var clipped:=clip_segment(inverse,game.camera.near+.02,tail,head)
 if clipped.is_empty():return
 var a:Vector2=game.screen_pos(clipped[0],1.25);var b:Vector2=game.screen_pos(clipped[1],1.25)
 if a.is_finite() and b.is_finite():_segment(canvas,a,b,col,width,alpha)
static func clip_segment(inverse:Transform3D,guard:float,tail:Vector2,head:Vector2)->PackedVector2Array:
 var td:float=-(inverse*Vector3(tail.x,1.25,tail.y)).z
 var hd:float=-(inverse*Vector3(head.x,1.25,head.y)).z
 if td<=guard and hd<=guard:return PackedVector2Array()
 if td<guard:tail=tail.lerp(head,(guard-td)/maxf(.00001,hd-td))
 elif hd<guard:head=head.lerp(tail,(guard-hd)/maxf(.00001,td-hd))
 return PackedVector2Array([tail,head])
func _segment(canvas:CanvasItem,tail:Vector2,head:Vector2,col:Color,width:float,alpha:float)->void:
 if head.distance_squared_to(tail)<.01:return
 var axis:Vector2=(head-tail).normalized();var side:=Vector2(-axis.y,axis.x)
 var shoulder:Vector2=head-axis*minf(7.,head.distance_to(tail)*.4)
 canvas.draw_colored_polygon(PackedVector2Array([head+axis*2,shoulder+side*width,tail,shoulder-side*width]),Color(col,.77*alpha))
 canvas.draw_colored_polygon(PackedVector2Array([head+axis*2,shoulder+side*width*.38,tail.lerp(head,.15),shoulder-side*width*.38]),Color(1,1,1,alpha))
