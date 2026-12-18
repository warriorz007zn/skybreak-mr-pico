extends RefCounted
## R25 optional presentation only. Explicit source roots, shared rigid meshes,
## no main-depth sampler, no scene-wide per-frame search, no material_overlay writes.
const Encoding=preload("res://unit_outline_encoding.gd")
const Policy=preload("res://unit_outline_policy.gd")
const MASK=preload("res://unit_outline_mask.gdshader")
const LAND=preload("res://mr/coast_land.gdshader")
const WIND:=3 # Beyond CULL_BACK/FRONT/DISABLED. A time-dependent land mesh.
const COMPOSITE=preload("res://unit_outline_composite.gdshader")
const APPEAR_SECONDS:=0.12
var enabled:=false
var stereo_selected:=false
var _root:Node3D
var _mask:SubViewport
var _camera:Camera3D
var _screen:MeshInstance3D
var _tree:SceneTree
var _roots:Dictionary={}
var _owners:Dictionary={}
var _bindings:Dictionary={}
var _materials:Dictionary={}
var _shaders:Dictionary={0:MASK}
var _free_ids:Array[int]=[]
var _policy=Policy.new()
var _discard:ShaderMaterial
var created:=0
var retired:=0
var scans:=0
var syncs:=0
var peak_proxies:=0
var _unsupported:Array[String]=[]
var _suppressed:=0
var _unit_meshes:=0
var _occluder_meshes:=0
var _surfaces:=0

func apply(game,value:bool)->void:
 enabled=value
 if not value:clear();return
 update(game,0.0)

static func render_target_size(viewport:Viewport)->Vector2i:
 return Vector2i((viewport.get_visible_rect().size*viewport.get_stretch_transform().get_scale()).round()).max(Vector2i(1,1))
static func internal_size(target:Vector2i,scale:float)->Vector2i:
 var value:float=Vector2(scale,0).x
 var epsilon:float=Vector2(0.0001,0).x
 if value>=1.0-epsilon and value<=1.0+epsilon:return target
 var scaled:=Vector2(target)*value
 return Vector2i(clampf(scaled.x,1.0,16384.0),clampf(scaled.y,1.0,16384.0))
func _combat(game)->bool:
 return is_instance_valid(game) and is_instance_valid(game.camera) and game.state in [game.State.PLAYING,game.State.PAUSED,game.State.LAUNCHING,game.State.BOSS_DEFEAT,game.State.DEPARTING] and not game.victory_flyby.active
func _ensure(game)->void:
 if is_instance_valid(_root):return
 _root=Node3D.new();_root.name="UnitOutlinePresentation";game.add_child(_root)
 _mask=SubViewport.new();_mask.name="VisibleUnitIDs";_mask.own_world_3d=true;_mask.transparent_bg=true
 _mask.scaling_3d_scale=1.0;_mask.msaa_3d=Viewport.MSAA_DISABLED
 _mask.render_target_update_mode=SubViewport.UPDATE_ALWAYS;_root.add_child(_mask)
 var env:=WorldEnvironment.new();env.environment=Encoding.data_environment();_mask.add_child(env)
 _camera=Camera3D.new();_mask.add_child(_camera);_camera.current=true
 _screen=MeshInstance3D.new();_screen.name="VisibleUnitBoundary"
 var quad:=QuadMesh.new();quad.size=Vector2(2,2);_screen.mesh=quad
 _screen.extra_cull_margin=16384;_screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 var composite:=ShaderMaterial.new();composite.shader=COMPOSITE;composite.render_priority=-100
 composite.set_shader_parameter("actor_mask",_mask.get_texture());_screen.material_override=composite;_root.add_child(_screen)
 var discard_shader:=Shader.new();discard_shader.code="shader_type spatial;render_mode unshaded;void fragment(){discard;}"
 _discard=ShaderMaterial.new();_discard.shader=discard_shader
 _free_ids.clear()
 for id in range(255,0,-1):_free_ids.append(id)
 _tree=game.get_tree();_tree.node_added.connect(_node_added);_tree.node_removed.connect(_node_removed)

func clear()->void:
 if is_instance_valid(_tree):
  if _tree.node_added.is_connected(_node_added):_tree.node_added.disconnect(_node_added)
  if _tree.node_removed.is_connected(_node_removed):_tree.node_removed.disconnect(_node_removed)
 _tree=null
 retired+=_bindings.size();_bindings.clear();_roots.clear();_owners.clear();_materials.clear();_free_ids.clear()
 _policy.clear();_discard=null;_shaders={0:MASK}
 if is_instance_valid(_screen):_screen.hide()
 if is_instance_valid(_root):_root.free()
 _root=null;_mask=null;_camera=null;_screen=null
 _unsupported.clear();_suppressed=0;_unit_meshes=0;_occluder_meshes=0;_surfaces=0

func _node_added(node:Node)->void:
 var cursor:Node=node
 while is_instance_valid(cursor):
  if cursor==_root:return
  var id:int=cursor.get_instance_id()
  if _roots.has(id):_roots[id].dirty=true;return
  cursor=cursor.get_parent()
func _node_removed(node:Node)->void:
 var id:int=node.get_instance_id()
 if _owners.has(id):
  var owner_id:int=_owners[id]
  if _roots.has(owner_id):_roots[owner_id].dirty=true
  _owners.erase(id);_retire_binding(id)
 if _roots.has(id):_retire_root(id)
func _retire_binding(id:int)->void:
 if not _bindings.has(id):return
 var proxy:MeshInstance3D=_bindings[id].proxy
 if is_instance_valid(proxy):proxy.hide();proxy.free()
 _bindings.erase(id);retired+=1
func _retire_root(id:int)->void:
 if not _roots.has(id):return
 var entry:Dictionary=_roots[id]
 for record in entry.records:
  _owners.erase(record.id);_retire_binding(record.id)
 var actor_id:int=entry.actor_id
 if actor_id>0:
  _free_ids.append(actor_id)
  for key in _materials.keys():
   if str(key).begins_with(str(actor_id)+":"):_materials.erase(key)
 _roots.erase(id)
func _scan(entry:Dictionary)->void:
 var source=entry.source.get_ref()
 if not is_instance_valid(source):return
 var meshes:Array=[]
 if source is MeshInstance3D:meshes.append(source)
 meshes.append_array(source.find_children("*","MeshInstance3D",true,false))
 var alive:Dictionary={};var records:Array=[]
 for mesh in meshes:
  var id:int=mesh.get_instance_id();alive[id]=true;_owners[id]=source.get_instance_id()
  records.append({"id":id,"source":weakref(mesh),"actor_id":entry.actor_id if entry.actor_id>0 and not Policy.attachment(mesh,source) else 0})
 for old in entry.records:
  if not alive.has(old.id):_owners.erase(old.id);_retire_binding(old.id)
 entry.records=records;entry.dirty=false;scans+=1
func _want(wanted:Dictionary,node,actor:bool)->void:
 if is_instance_valid(node) and not node.is_queued_for_deletion():wanted[node.get_instance_id()]={"node":node,"actor":actor}
func _collect_roots(game)->void:
 var wanted:Dictionary={}
 _want(wanted,game.player,true);_want(wanted,game.boss,true)
 for enemy in game.enemies:_want(wanted,enemy.get("node"),true)
 for chunk in game.chunks:_want(wanted,chunk,false)
 for item in game.scenery_targets:_want(wanted,item.get("node"),false)
 for item in game.debris:_want(wanted,item.get("node"),false)
 for id in _roots.keys():
  if not wanted.has(id):_retire_root(id)
 for id in wanted:
  if not _roots.has(id):
   var actor_id:=0
   if wanted[id].actor:
    if _free_ids.is_empty():_unsupported.append("actor ID capacity exceeded");continue
    actor_id=_free_ids.pop_back()
   _roots[id]={"source":weakref(wanted[id].node),"actor_id":actor_id,"records":[],"dirty":true,"opacity":1.0,"suppressed":false}
  if _roots[id].dirty:_scan(_roots[id])
func _visible_source(source:MeshInstance3D,airspace)->MeshInstance3D:
 var id:int=source.get_instance_id()
 if airspace._entries.has(id):
  var proxy=airspace._entries[id].proxy
  if is_instance_valid(proxy):return proxy
 return source
func _surface_policy(source:MeshInstance3D)->Array[int]:
 var result:Array[int]=[]
 if source.mesh==null:return result
 if source.skin!=null or source.get_blend_shape_count()>0:
  _unsupported.append(str(source.name)+": deforming mesh not audited");return result
 for surface in range(source.mesh.get_surface_count()):
  var material:=source.get_active_material(surface)
  var cull:int=_policy.material_cull(material)
  if cull==BaseMaterial3D.CULL_BACK and material is ShaderMaterial and material.shader==LAND:cull=WIND
  if cull==Policy.UNSUPPORTED:_unsupported.append(str(source.name)+": unsupported opaque material/geometry")
  result.append(cull)
 return result
func _material(actor_id:int,cull:int)->ShaderMaterial:
 var key:=str(actor_id)+":"+str(cull)
 if not _materials.has(key):
  if not _shaders.has(cull):
   var shader:=Shader.new()
   if cull==WIND:
    shader.code=MASK.code + """
#include "res://mr/architecture_wind.gdshaderinc"
void vertex() { VERTEX = coast_wind(VERTEX, UV, UV2); }
"""
   else:
    shader.code=MASK.code.replace("shadows_disabled;","shadows_disabled, "+("cull_front" if cull==1 else "cull_disabled")+";")
   _shaders[cull]=shader
  var material:=ShaderMaterial.new();material.shader=_shaders[cull];Encoding.apply(material)
  material.set_shader_parameter("actor_id",float(actor_id));material.set_shader_parameter("outline_opacity",1.0)
  _materials[key]=material
 return _materials[key]
func _sync_mesh(id:int,source:MeshInstance3D,actor_id:int,policies:Array[int],opacity:float)->void:
 if not _bindings.has(id):
  var proxy:=MeshInstance3D.new();proxy.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;_mask.add_child(proxy)
  _bindings[id]={"proxy":proxy,"mesh":null,"policies":[],"actor_id":-1};created+=1
 var entry:Dictionary=_bindings[id];var proxy:MeshInstance3D=entry.proxy
 if entry.mesh!=source.mesh or entry.policies!=policies or entry.actor_id!=actor_id:
  proxy.mesh=source.mesh;entry.mesh=source.mesh;entry.policies=policies.duplicate();entry.actor_id=actor_id
  for surface in range(policies.size()):proxy.set_surface_override_material(surface,_material(actor_id,policies[surface]) if policies[surface]>=0 else _discard)
 for cull in policies:
  if cull>=0:
   var material:=_material(actor_id,cull)
   if cull==WIND:material.set_shader_parameter(&"elapsed",source.material_override.get_shader_parameter(&"elapsed"))
   if not is_equal_approx(float(material.get_shader_parameter("outline_opacity")),opacity):material.set_shader_parameter("outline_opacity",opacity)
   _surfaces+=1
 proxy.global_transform=source.global_transform;proxy.visible=true
 proxy.extra_cull_margin=source.extra_cull_margin;proxy.lod_bias=source.lod_bias
 proxy.visibility_range_begin=source.visibility_range_begin;proxy.visibility_range_end=source.visibility_range_end
 proxy.visibility_range_begin_margin=source.visibility_range_begin_margin;proxy.visibility_range_end_margin=source.visibility_range_end_margin
 if actor_id>0:_unit_meshes+=1
 else:_occluder_meshes+=1

func update(game,dt:float=0.0)->void:
 if not enabled:return
 if stereo_selected or not _combat(game):
  if is_instance_valid(_root):clear()
  return
 _ensure(game);syncs+=1
 _unsupported.clear();_suppressed=0;_unit_meshes=0;_occluder_meshes=0;_surfaces=0
 _collect_roots(game)
 var source_camera:Camera3D=game.camera
 _mask.size=internal_size(render_target_size(source_camera.get_viewport()),source_camera.get_viewport().scaling_3d_scale)
 for key in ["projection","keep_aspect","size","fov","near","far","frustum_offset","h_offset","v_offset"]:_camera.set(key,source_camera.get(key))
 _camera.global_transform=source_camera.global_transform
 var alive:Dictionary={}
 for entry in _roots.values():
  var root_node=entry.source.get_ref()
  if not is_instance_valid(root_node) or not root_node.is_visible_in_tree():continue
  var pending:Array=[];var faded:=false
  for record in entry.records:
   var canonical=record.source.get_ref()
   if not is_instance_valid(canonical) or canonical.is_queued_for_deletion():continue
   var source:=_visible_source(canonical,game.gameplay_view.airspace)
   if not source.is_visible_in_tree() or (source.layers & source_camera.cull_mask)==0:continue
   if source.transparency>0.00001:
    if record.actor_id>0:faded=true
    continue
   var policies:=_surface_policy(source)
   if record.actor_id>0 and Policy.TRANSPARENT in policies:faded=true
   if policies.is_empty() or not policies.any(func(cull):return cull>=0):continue
   pending.append({"id":record.id,"source":source,"actor_id":record.actor_id,"policies":policies})
  if faded:entry.suppressed=true;entry.opacity=0.0;_suppressed+=1
  elif entry.suppressed:
   entry.opacity=minf(1.0,float(entry.opacity)+maxf(dt,0.0)/APPEAR_SECONDS)
   if entry.opacity>=1.0:entry.suppressed=false
  for item in pending:
   if item.actor_id>0 and faded:continue
   alive[item.id]=true
   _sync_mesh(item.id,item.source,item.actor_id,item.policies,float(entry.opacity) if item.actor_id>0 else 0.0)
 for id in _bindings.keys():
  if not alive.has(id):_retire_binding(id)
 peak_proxies=maxi(peak_proxies,_bindings.size())
 var supported:bool=_unsupported.is_empty()
 _screen.visible=supported
 _mask.render_target_update_mode=SubViewport.UPDATE_ALWAYS if supported else SubViewport.UPDATE_DISABLED

func diagnostics()->Dictionary:
 return {"enabled":enabled,"active":is_instance_valid(_root) and _unsupported.is_empty(),"blocked":not _unsupported.is_empty(),"unsupported":_unsupported.duplicate(),"active_proxies":_bindings.size(),"unit_meshes":_unit_meshes,"occluder_meshes":_occluder_meshes,"opaque_surfaces":_surfaces,"roots":_roots.size(),"actor_ids":_roots.values().filter(func(entry):return entry.actor_id>0).size(),"suppressed_fades":_suppressed,"created":created,"retired":retired,"scans":scans,"syncs":syncs,"peak_proxies":peak_proxies,"mask_size":[_mask.size.x,_mask.size.y] if is_instance_valid(_mask) else [0,0],"width_px":0.5,"main_depth_sampler":false}
