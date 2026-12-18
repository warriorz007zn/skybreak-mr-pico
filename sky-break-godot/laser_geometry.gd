extends RefCounted
## Shared endpoint contract: the same finite rectangle feeds render/hit/graze.
## The endpoint is beyond every bottom-edge ray on the hostile-bullet plane.
const PLANE_HEIGHT := 1.25
const MIN_END_Z := 24.0
static func bottom_z(_game, fallback:float=MIN_END_Z) -> float:
 # Camera-independent simulation geometry keeps the contact plane identical in both views.
 return maxf(MIN_END_Z,fallback)

static func measured_bottom_z(game) -> float:
 # Project the visible end into the current viewport for drawing only.
 var end_z:float=-INF
 var camera:Camera3D=game.get("camera")
 if not is_instance_valid(camera) or not camera.is_inside_tree():return end_z
 var size:Vector2=camera.get_viewport().get_visible_rect().size
 for fraction in [0.0,.25,.5,.75,1.0]:
  var pixel:=Vector2(size.x*fraction,size.y+2.0)
  var origin:Vector3=camera.project_ray_origin(pixel)
  var direction:Vector3=camera.project_ray_normal(pixel)
  if direction.y>=-.00001:continue
  var t:float=(PLANE_HEIGHT-origin.y)/direction.y
  if t>0.0:end_z=maxf(end_z,(origin+direction*t).z+.20)
 return end_z
