extends RefCounted
## Distances integrate the configured speed over each physics step.
## production still owns swept collision, aging, turning and bounds.
static func number(value: Variant, fallback: float) -> float:
 if not (value is float or value is int):return fallback
 var n:=float(value)
 return n if is_finite(n) else fallback
static func normalize(options: Dictionary, body: Dictionary) -> Dictionary:
 var mode:=str(options.get("motion",body.get("default_motion","straight")))
 if mode not in ["straight","curve","accelerate","decelerate"]:mode="straight"
 var speed:=clampf(number(options.get("speed",body.get("speed",5.5)),5.5),0,14)
 var default_rate:=absf(float(body.get("acceleration",0)))
 if default_rate<.001:default_rate=2.5
 var default_curve:=float(body.get("curve_rad_s",.42))
 if absf(default_curve)<.000001:default_curve=.42
 var minimum:=clampf(number(options.get("min_speed",body.get("min_speed",0)),0),0,speed)
 var maximum:=clampf(number(options.get("max_speed",body.get("max_speed",14)),14),speed,14)
 return {"motion":mode,"speed":speed,"acceleration":clampf(number(options.get("acceleration",default_rate),default_rate),0,20),"min_speed":minimum,"max_speed":maximum,"motion_delay":clampf(number(options.get("motion_delay",0),0),0,5),"curve_deg":clampf(number(options.get("curve_deg",-rad_to_deg(default_curve)),24),-120,120)}
static func direction(b: Dictionary) -> Vector2:
 var velocity: Vector2=b.get("vel",Vector2.ZERO)
 if velocity.length_squared()>.0000001:return velocity.normalized()
 var heading: Vector2=b.get("flight_direction",Vector2.DOWN)
 return heading.normalized() if heading.is_finite() and heading.length_squared()>.0000001 else Vector2.DOWN
static func speed_at(config: Dictionary, age: float, initial: float) -> float:
 var active:=maxf(0,age-float(config.motion_delay))
 var rate:=float(config.acceleration)
 match str(config.motion):
  "accelerate":return minf(initial+rate*active,maxf(initial,float(config.max_speed)))
  "decelerate":return maxf(initial-rate*active,minf(initial,float(config.min_speed)))
 return initial
static func primitive(config: Dictionary, age: float, initial: float) -> float:
 var t:=maxf(0,age);var delay:=float(config.motion_delay)
 var active:=maxf(0,t-delay);var base:=initial*minf(t,delay)
 var rate:=float(config.acceleration)
 if rate<=.000001 or str(config.motion) not in ["accelerate","decelerate"]:return initial*t
 var end:=maxf(initial,float(config.max_speed)) if str(config.motion)=="accelerate" else minf(initial,float(config.min_speed))
 var sign_rate:=rate if str(config.motion)=="accelerate" else -rate
 var ramp:=minf(active,absf(end-initial)/rate)
 return base+initial*ramp+.5*sign_rate*ramp*ramp+end*(active-ramp)
static func prepare(b: Dictionary, config: Dictionary, dt: float) -> void:
 var initial:=float(b.get("flight_initial_speed",b.vel.length()))
 var age:=float(b.age)
 var heading: Vector2=direction(b)
 var average: float=maxf(0,(primitive(config,age+dt,initial)-primitive(config,age,initial))/dt)
 b.vel=heading*average
 b.curve=-deg_to_rad(float(config.curve_deg)) if str(config.motion)=="curve" and age+.00000001>=float(config.motion_delay) else 0.0
 b["flight_direction"]=heading.rotated(float(b.curve)*dt)
 b["flight_end_speed"]=speed_at(config,age+dt,initial)
static func finish(b: Dictionary) -> void:
 var heading: Vector2=direction(b)
 b["flight_direction"]=heading
 b.vel=heading*float(b.get("flight_end_speed",b.vel.length()))
