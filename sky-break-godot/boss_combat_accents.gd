extends Node3D
## Bounded local presentation only: no lights, gameplay projectiles or world RNG.
const MAX_EVENTS:=14
const CONTACT_INTERVAL:=.10
var events:Array[Dictionary]=[]
var reject_cooldown:=0.0
var beam_cooldown:=0.0
var _halo_mesh:QuadMesh
var _halo_material:ShaderMaterial
var _shard_mesh:BoxMesh
var _materials:Dictionary={}
var _airspace_transform:=Transform3D.IDENTITY
var _open_presentation:Node3D
var open_core:MeshInstance3D

func _ready()->void:
 set_meta("airspace_boss_fx",true) # Semantic Boss marker retained; R12 display uses the shared entity transform.
 _halo_mesh=QuadMesh.new();_halo_mesh.size=Vector2.ONE
 var shader:=Shader.new()
 shader.code="""
shader_type spatial;
render_mode unshaded,blend_add,cull_disabled,depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0,.55,.12,1.0);
uniform float strength=1.0;
void fragment(){
 vec2 p=UV*2.0-1.0;
 float r=length(p);
 float soft=pow(max(0.0,1.0-r),2.5);
 float cross=max(exp(-abs(p.x)*28.0),exp(-abs(p.y)*28.0))*(1.0-smoothstep(.15,.88,r));
 ALBEDO=tint.rgb;
 ALPHA=(soft*.24+cross*.08)*strength*tint.a;
}
"""
 _halo_material=ShaderMaterial.new();_halo_material.shader=shader
 _shard_mesh=BoxMesh.new();_shard_mesh.size=Vector3(.025,.025,.16)
 for kind in ["reject","beam","rupture","core"]:
  var m:=StandardMaterial3D.new();m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
  m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;m.albedo_color=_color(kind)
  _materials[kind]=m

func _color(kind:String)->Color:
 return Color("b9e9ff") if kind=="reject" else Color("fff1a0") if kind=="beam" else Color("fff0bc") if kind=="core" else Color("ffb957")

func contact(world:Vector3,effective:bool)->void:
 if not world.is_finite():return
 if (beam_cooldown if effective else reject_cooldown)>0:return
 if effective:beam_cooldown=CONTACT_INTERVAL
 else:reject_cooldown=CONTACT_INTERVAL
 _spawn(world,"beam" if effective else "reject",1.35 if effective else 1.10,.26 if effective else .20,8 if effective else 0)

func rupture(world:Vector3,core_kill:bool=false,final:bool=false,airborne:bool=true)->void:
 if not world.is_finite():return
 var extent:=2.8 if final else 1.45
 var life:=.56 if final else .32
 if core_kill:extent*=1.35;life*=1.15
 _spawn(world,"core" if core_kill else "rupture",extent,life,18 if core_kill and final else 12 if final else 8,airborne)

func _spawn(world:Vector3,kind:String,extent:float,life:float,count:int,airborne:bool=true)->void:
 if _halo_mesh==null:_ready()
 if events.size()>=MAX_EVENTS:
  var old:Dictionary=events.pop_front();remove_child(old.node);old.node.queue_free()
 var carrier:=Node3D.new();carrier.name="LocalBossAccent";carrier.set_meta("airspace_ground_fx",not airborne);add_child(carrier);carrier.global_position=world
 var presentation:=Node3D.new();presentation.name="BossAccentPresentation";carrier.add_child(presentation)
 var halo:=MeshInstance3D.new();halo.name="LocalLightHalo";halo.mesh=_halo_mesh
 halo.material_override=_halo_material.duplicate();halo.material_override.set_shader_parameter("tint",_color(kind))
 halo.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;presentation.add_child(halo)
 var shards:Array[MeshInstance3D]=[]
 for i in range(count):
  var shard:=MeshInstance3D.new();shard.name="CosmeticRicochet" if kind=="reject" else "CosmeticFracture"
  shard.mesh=_shard_mesh;shard.material_override=_materials[kind].duplicate();shard.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  presentation.add_child(shard);shards.append(shard)
 events.append({"node":carrier,"presentation":presentation,"halo":halo,"shards":shards,"kind":kind,"age":0.0,"life":life,"extent":extent})
 _pose(events.back())

func _pose(e:Dictionary)->void:
 e.presentation.transform=Transform3D.IDENTITY
 var u:float=e.age/e.life
 var halo:MeshInstance3D=e.halo
 halo.scale=Vector3.ONE*e.extent*(.55+.45*smoothstep(0.0,1.0,u))
 halo.material_override.set_shader_parameter("strength",pow(maxf(0,1-u),1.8))
 var camera:=get_viewport().get_camera_3d()
 if camera!=null and halo.global_position.distance_squared_to(camera.global_position)>.0001:halo.look_at(camera.global_position,Vector3.UP,true)
 for i in range(e.shards.size()):
  var shard:MeshInstance3D=e.shards[i]
  var angle:float=float(i)*2.399963
  var direction:=Vector3(cos(angle),.18+float(i%3)*.13,sin(angle))
  if e.kind=="reject":direction=Vector3(-1.0 if i%2==0 else 1.0,.10+float(i%2)*.10,.75+float(i%3)*.2)
  var travel:float=(.30+.70*u) if e.kind in ["reject","beam"] else u
  shard.position=direction*e.extent*travel*.52
  shard.scale=Vector3.ONE*(1-u)*(.65 if e.kind=="reject" else 1.0)
  shard.rotation=Vector3(.2,angle,angle*.3)
  shard.material_override.albedo_color.a=1-u

 _map_event(e)

func set_airspace_transform(value:Transform3D)->void:
 _airspace_transform=value
 for e in events:_map_event(e)
 _map_open()

func _map_event(e:Dictionary)->void:
 var carrier:Node3D=e.node
 var frame:Transform3D=carrier.global_transform
 e.presentation.transform=Transform3D.IDENTITY if bool(carrier.get_meta("airspace_ground_fx",false)) else frame.affine_inverse()*_airspace_transform*frame

func _map_open()->void:
 if is_instance_valid(_open_presentation):
  var frame:=global_transform
  _open_presentation.transform=frame.affine_inverse()*_airspace_transform*frame

func tick(dt:float)->void:
 if is_instance_valid(open_core) and open_core.visible:
  _open_presentation.transform=Transform3D.IDENTITY
  _face_camera(open_core);_map_open()
 var step:=maxf(0,dt)
 reject_cooldown=maxf(0,reject_cooldown-step);beam_cooldown=maxf(0,beam_cooldown-step)
 for i in range(events.size()-1,-1,-1):
  var e:Dictionary=events[i];e.age+=step
  if e.age>=e.life:
   remove_child(e.node);e.node.queue_free();events.remove_at(i)
  else:_pose(e)

func clear()->void:
 if is_instance_valid(open_core):open_core.hide()
 for e in events:
  if is_instance_valid(e.node):remove_child(e.node);e.node.queue_free()
 events.clear();reject_cooldown=0;beam_cooldown=0

func _face_camera(node:MeshInstance3D)->void:
 var camera:=get_viewport().get_camera_3d()
 if camera!=null and node.global_position.distance_squared_to(camera.global_position)>.0001:node.look_at(camera.global_position,Vector3.UP,true)

func set_open_anchor(world:Vector3,active:bool)->void:
 if not active or not world.is_finite():
  if is_instance_valid(open_core):open_core.hide()
  return
 if _halo_mesh==null:_ready()
 if not is_instance_valid(open_core):
  _open_presentation=Node3D.new();_open_presentation.name="CoreGlowPresentation";add_child(_open_presentation)
  open_core=MeshInstance3D.new();open_core.name="CoreOpenLocalGlow";open_core.mesh=_halo_mesh
  open_core.material_override=_halo_material.duplicate();open_core.material_override.set_shader_parameter("tint",Color("59efdf"))
  open_core.material_override.set_shader_parameter("strength",1.1)
  open_core.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;_open_presentation.add_child(open_core)
 _open_presentation.transform=Transform3D.IDENTITY
 open_core.global_position=world;open_core.scale=Vector3.ONE*1.6;open_core.show();_face_camera(open_core)

 _map_open()
