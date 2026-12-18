extends RefCounted
## Only audited opaque geometry may contribute to the visibility-ID pass.
## Negative results: -1 transparent (no depth coverage), -2 unsupported (fail closed).
const TRANSPARENT:=-1
const UNSUPPORTED:=-2
const BACKDROP:=-3 # Below the lowest ground actor or entirely beyond combat.
const SHADER_CULL:={
 # Land uses the same wind function and time in the color and ID passes.
 "0ce97ce9dbc1ac33a5e977368a4ba9fc875d99568b46829dbffedd93cec3e45d":BaseMaterial3D.CULL_BACK, # coast_land
 "b97734306814500fb6e60d5d5f94b1164b6765437f0657daf3f686d2d42485df":BACKDROP, # coast_water
 "2e38d3652ab7c3c79256be3427d34a3f231fcd3ed6de3eab9428de0eee64a573":BACKDROP, # ocean_horizon
 "6680aa46c1adc272530d3665feddb8a81b338b969245f7429540daeabaae0191":TRANSPARENT, # ambient_lamps
 "6f9bc54479eeb8266e85315861041add4fba351ec6842f6514062ebd2725d740":TRANSPARENT, # ambient_smoke
 "43f82256915d965661237d9a95ca5f7ae0cbea3c1bb7e4faed15794dd7d6b250":TRANSPARENT, # jet_plume
}
const ATTACHMENT_NAMES:=["GroundFoundation","MuzzleFlash","FlightAfterburner"]
var _shader_cache:Dictionary={}
var _watches:Dictionary={}
static func attachment(mesh:Node,actor:Node)->bool:
 var cursor:Node=mesh
 while is_instance_valid(cursor):
  if str(cursor.name) in ATTACHMENT_NAMES:return true
  if cursor==actor:break
  cursor=cursor.get_parent()
 return false
func material_cull(material:Material)->int:
 if material==null:return BaseMaterial3D.CULL_BACK
 if material is BaseMaterial3D:
  if material.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA:return TRANSPARENT
  if material.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED:return UNSUPPORTED
  if material.depth_draw_mode==BaseMaterial3D.DEPTH_DRAW_DISABLED:return UNSUPPORTED
  if material.no_depth_test or material.billboard_mode!=BaseMaterial3D.BILLBOARD_DISABLED:return UNSUPPORTED
  if bool(material.get("grow")) or bool(material.get("fixed_size")):return UNSUPPORTED
  if material.distance_fade_mode!=BaseMaterial3D.DISTANCE_FADE_DISABLED or material.proximity_fade_enabled:return UNSUPPORTED
  return int(material.cull_mode)
 if material is ShaderMaterial and material.shader!=null:
  var shader:Shader=material.shader
  var id:int=shader.get_instance_id()
  if not _shader_cache.has(id):
   _shader_cache[id]=int(SHADER_CULL.get(shader.code.sha256_text(),UNSUPPORTED))
   if not _watches.has(id):
    var callback:=Callable(self,"_shader_changed").bind(id)
    shader.changed.connect(callback)
    _watches[id]={"shader":weakref(shader),"callback":callback}
  return int(_shader_cache[id])
 return UNSUPPORTED
func _shader_changed(id:int)->void:
 _shader_cache.erase(id)
func clear()->void:
 for entry in _watches.values():
  var shader=entry.shader.get_ref()
  if is_instance_valid(shader) and shader.changed.is_connected(entry.callback):shader.changed.disconnect(entry.callback)
 _watches.clear();_shader_cache.clear()
