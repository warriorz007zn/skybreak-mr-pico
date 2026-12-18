extends RefCounted
## Artistic landing/hover locator, not a sun-direction shadow. A fixed world
## drop with a short world offset uses authored ground planes; depth testing clips
## buildings naturally. No collision nodes, terrain raycasts or particle copies.
const CAPACITY:=64
const MAX_SCREEN_AREA:=80000.0
const BIAS:=.012
const WORLD_OFFSET:=Vector2(.15,.25)
const RECEIVER_INSET:=.04 # Conservative guard for Compatibility half-float custom-data rounding.
var node:MultiMeshInstance3D
var pool:MultiMesh
var material:ShaderMaterial
var _cache:Dictionary={}
var active:=0
var screen_area:=0.0
var built_receivers:=0
var last_positions:Array=[]

func _ensure(game)->void:
 if is_instance_valid(node):return
 var shader:=Shader.new()
 shader.code="""
shader_type spatial;
render_mode unshaded,blend_mix,cull_disabled,depth_draw_never;
varying vec4 bounds;
varying vec4 shadow_data;
varying vec3 ground_world;
void vertex(){bounds=INSTANCE_CUSTOM;shadow_data=COLOR;ground_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
void fragment(){
 vec2 p=ground_world.xz;
 if(p.x<bounds.x+.04||p.y<bounds.y+.04||p.x>bounds.z-.04||p.y>bounds.w-.04)discard;
 float radius=length(UV*2.0-1.0);
 float soft=1.0-smoothstep(.10,1.0,radius);
 ALBEDO=vec3(.025,.035,.045);
 ALPHA=soft*soft*shadow_data.a;
}
"""
 material=ShaderMaterial.new();material.shader=shader
 var quad:=QuadMesh.new();quad.size=Vector2(2,2);quad.material=material
 pool=MultiMesh.new();pool.transform_format=MultiMesh.TRANSFORM_3D;pool.use_colors=true;pool.use_custom_data=true
 pool.mesh=quad;pool.instance_count=CAPACITY;pool.visible_instance_count=0
 pool.custom_aabb=AABB(Vector3(-40,-10,-80),Vector3(80,40,160))
 node=MultiMeshInstance3D.new();node.name='LocalAirShadowPool';node.multimesh=pool
 node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;game.add_child(node)

func _definitions(chunk:Node3D)->Array:
 var id:int=chunk.get_instance_id()
 if _cache.has(id):return _cache[id].defs
 var defs:Array=[]
 var district:int=int(chunk.get_meta('district',-1))
 if district<0:return []
 defs.append({'y':-.38,'rect':Rect2(-11.98 if district<=3 else -12.98,-9,19.96 if district<=3 else 25.96,18),'kind':0})
 if district<=3:
  defs.append({'y':-.30,'rect':Rect2(-3.5,-9,15.48,18),'kind':0})
  defs.append({'y':-.25,'rect':Rect2(-1.39,-9,2.78,18),'kind':0})
 _cache[id]={'source':weakref(chunk),'defs':defs};built_receivers+=defs.size()
 return defs

func receiver_at_world(game,xz:Vector2)->Dictionary:
 var best:Dictionary={};var highest:float=-INF
 for chunk in game.chunks:
  if not is_instance_valid(chunk) or not chunk.visible:continue
  for surface in _definitions(chunk):
   var y:float=float(surface.y)+chunk.global_position.y
   if y<=highest:continue
   var point:=Vector3(xz.x,y+BIAS,xz.y)
   if not point.is_finite():continue
   var rect:Rect2=surface.rect;rect.position+=Vector2(chunk.global_position.x,chunk.global_position.z)
   if not rect.grow(-.065).has_point(Vector2(point.x,point.z)):continue
   var kind:int=surface.kind
   best={'point':point,'rect':rect,'kind':kind,'y':y};highest=y
 return best

func update(game,actors:Array,entries:Dictionary,actor_cache:Dictionary)->void:
 if not (game.get("chunks") is Array):return # Lightweight isolated actor fixtures have no terrain.
 _ensure(game);active=0;screen_area=0.;last_positions.clear();pool.visible_instance_count=0
 var chunk_ids:Dictionary={}
 for chunk in game.chunks:
  if is_instance_valid(chunk):chunk_ids[chunk.get_instance_id()]=true
 for id in _cache.keys():
  if not chunk_ids.has(id) or not is_instance_valid(_cache[id].source.get_ref()):_cache.erase(id)
 var ordered:Array=[]
 if is_instance_valid(game.player) and actors.has(game.player):ordered.append(game.player)
 if is_instance_valid(game.boss) and actors.has(game.boss):ordered.append(game.boss)
 for actor in actors:
  if actor!=game.player and actor!=game.boss:ordered.append(actor)
 var viewport:Rect2=game.get_viewport().get_visible_rect()
 for actor in ordered:
  if active>=CAPACITY:break
  if not actor.is_visible_in_tree() or (actor==game.player and game.respawn>0.):continue
  var id:int=actor.get_instance_id()
  if not actor_cache.has(id):continue
  var box:=AABB();var first:=true
  for record in actor_cache[id].records:
   var source=record.source.get_ref()
   if not is_instance_valid(source) or not source.is_visible_in_tree() or not entries.has(source.get_instance_id()):continue
   # Source bounds are canonical and view-independent; common T preserves projection.
   var b:AABB=source.global_transform*record.bounds
   if first:box=b;first=false
   else:box=box.merge(b)
  if first or game.camera.is_position_behind(box.get_center()):continue
  var pixels:=Rect2();first=true
  for corner in range(8):
   var point:Vector3=box.get_endpoint(corner)
   if game.camera.is_position_behind(point):continue
   var pixel:Vector2=game.camera.unproject_position(point)
   if not pixel.is_finite():continue
   if first:pixels=Rect2(pixel,Vector2.ZERO);first=false
   else:pixels=pixels.expand(pixel)
  if first or not pixels.intersects(viewport) or pixels.size.y>viewport.size.y*1.5:continue
  var xz:=Vector2(actor.global_position.x,actor.global_position.z)+WORLD_OFFSET
  var surface:Dictionary=receiver_at_world(game,xz)
  if surface.is_empty():continue
  # Stable actor-anchor clearance controls styling; not a mesh-foot altitude measurement.
  var height:float=maxf(0.,actor.global_position.y-float(surface.y))
  var width:float=clampf(maxf(box.size.x,box.size.z)*.45,.60,2.20)*clampf(1.+height*.025,1.,1.18)
  var depth:float=clampf(width*.45,.32,1.10)
  var point:Vector3=surface.point
  if game.camera.is_position_behind(point):continue
  var target:Vector2=game.camera.unproject_position(point)
  var right:=Vector3(width*.5,0,0)
  var down:=Vector3(0,0,depth*.5)
  var opacity:float=clampf(.29-height*.018,.13,.27)
  var transform:=Transform3D(Basis(right,down,right.cross(down).normalized()),point)
  var projected:=Rect2();var first_corner:=true
  for corner in [Vector3(-1,-1,0),Vector3(1,-1,0),Vector3(1,1,0),Vector3(-1,1,0)]:
   var pixel:Vector2=game.camera.unproject_position(transform*corner)
   if first_corner:projected=Rect2(pixel,Vector2.ZERO);first_corner=false
   else:projected=projected.expand(pixel)
  var actual_area:float=projected.get_area()
  if not projected.intersects(viewport) or screen_area+actual_area>MAX_SCREEN_AREA:continue
  pool.set_instance_transform(active,transform)
  pool.set_instance_color(active,Color(0.,0.,0.,opacity))
  var bounds:Rect2=surface.rect
  pool.set_instance_custom_data(active,Color(bounds.position.x,bounds.position.y,bounds.end.x,bounds.end.y))
  last_positions.append({'actor':id,'pixel':target,'world':point,'plane_y':surface.y,'kind':surface.kind,'width':width,'height':depth,'opacity':opacity,'transform':transform,'bounds':bounds})
  screen_area+=actual_area;active+=1
 pool.visible_instance_count=active

func clear()->void:
 if is_instance_valid(node):node.multimesh=null;node.queue_free()
 node=null;pool=null;material=null;_cache.clear();active=0;last_positions.clear()

func diagnostics()->Dictionary:
 return {'active':active,'capacity':CAPACITY,'screen_quad_area':screen_area,'receiver_cache':_cache.size(),'built_receivers':built_receivers,'nodes':1 if is_instance_valid(node) else 0}
