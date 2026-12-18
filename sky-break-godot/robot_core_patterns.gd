extends RefCounted
## Avoid a catch-up burst: the owner admits at most one volley per world tick.
const Projectiles=preload("res://campaign_projectiles.gd")
const Geometry=preload("res://boss_geometry.gd")
const SPECS := [
 {"id":"prism_split","name":"棱镜裂阵","body":"SB-B001","count":12,"spread":112.0,"pulses":9,"interval":.36,"speed":7.0},
]
static func spec() -> Dictionary:
 return SPECS[0].duplicate(true)

static func warn(g, state: Dictionary) -> void:
 var origin: Vector2=Geometry.muzzle(g)
 g.telegraphs.append({"pos":origin,"angle":(Vector2(state.aim)-origin).angle(),"life":1.05,"max":1.05,"type":"fan","width":1.15})

static func fire(g, state: Dictionary, pulse: int) -> int:
 var data: Dictionary=spec()
 var direction: float=0.0
 var source: Vector2=Geometry.muzzle(g)
 var params: Dictionary={"count":int(data.count),"spread_deg":float(data.spread),"direction_deg":direction,"aim_mode":"locked_first"}
 var before: int=g.bullets.size()
 var emitted: int=Projectiles.emit(g,source,Vector2(state.aim),"SB-P002",pulse,params,str(data.body),{"speed":float(data.speed)},8.0,.88)
 for i in range(before,g.bullets.size()):
  g.bullets[i].robot_core_attack=str(data.id)
  g.bullets[i].robot_core_slot=int(state.slot)
 g.boss_attack_recoil=1.0
 return emitted
