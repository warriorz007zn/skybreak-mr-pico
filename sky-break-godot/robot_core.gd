extends RefCounted
## Normal robots only. Two monotonic opportunities; no HP floor to force either.
## All scheduling uses accepted world seconds; telemetry also records real time.
const Geometry=preload("res://boss_geometry.gd")
const Patterns=preload("res://robot_core_patterns.gd")
const THRESHOLDS := [.80,.40]
const SETTLE := 1.2
const WARNING := 1.05
const PREFIRE := .65 # Minimum sealed travel time, not a fixed opening delay.
const PREFIRE_MAX := 2.2
const HANDOVER_TAIL_Y := 3.0
const OPEN := 2.6
const RECOVERY := .75
const MULTIPLIER := 7.5
const RADIUS := .40

static func reset(g) -> void:
 g.robot_core_state={}
 g.robot_core_kill=false

static func eligible(g) -> bool:
 return g.boss_spawned and not g.boss_dead and g.boss_hp>0.0 and g.boss_phase==2 and g.boss_transform<=0.0

static func _new_state() -> Dictionary:
 return {"mode":"idle","slot":-1,"slots_started":0,"windows_opened":0,"settled":0.0,"elapsed":0.0,"world_elapsed":0.0,"real_elapsed":0.0,"pulse":0,"next_pulse":0.0,"attack_elapsed":0.0,"aim":Vector2.ZERO,"events":[],"events_total":0,"events_dropped":0,"core_hits":0,"body_hits":0,"core_damage":0.0,"body_damage":0.0,"beam_core_hits":0,"beam_core_damage":0.0,"immune_hits":0,"immune_until":0.0,"hit_until":0.0,"immune_notice_at":-1.0,"kill_source":"","warning_retries":0,"attack_bullets":0,"attack_blocked":0,"needs_rewarn":false,"slot_metrics":[],"handover_elapsed":0.0,"prefire_duration":PREFIRE}

static func event(g, kind: String, extra: Dictionary={}) -> void:
 if g.robot_core_state.is_empty():return
 var s: Dictionary=g.robot_core_state
 var e: Dictionary={"event":kind,"slot":int(s.slot),"world":float(s.world_elapsed),"real":float(s.real_elapsed),"hp":float(g.boss_hp)}
 e.merge(extra,true)
 s.events_total+=1
 if s.events.size()>=64:s.events.pop_front();s.events_dropped+=1
 s.events.append(e)

static func owns_attack(g) -> bool:
 return not g.robot_core_state.is_empty() and str(g.robot_core_state.mode) in ["handover","warning","charging","open","recovery"]

static func is_open(g) -> bool:
 return eligible(g) and g.state==g.State.PLAYING and not g.restart_confirmation and g.respawn<=0.0 and not g.robot_core_state.is_empty() and str(g.robot_core_state.mode)=="open"

static func tick(g, dt: float, real_dt: float) -> void:
 if g.state!=g.State.PLAYING or dt<=0.0 or not is_finite(dt) or not is_finite(real_dt):return
 if not eligible(g):return
 if g.robot_core_state.is_empty():g.robot_core_state=_new_state()
 var s: Dictionary=g.robot_core_state
 s.world_elapsed+=dt
 s.real_elapsed+=maxf(0.0,real_dt)
 if g.respawn>0.0:
  if str(s.mode) in ["warning","charging"] and not bool(s.needs_rewarn):
   s.mode="handover";s.elapsed=0.0;s.warning_retries+=1;s.needs_rewarn=true;s.pulse=0;s.next_pulse=0.0;s.attack_elapsed=0.0
   event(g,"warning_interrupted")
  elif str(s.mode)=="open":
   s.mode="recovery";s.elapsed=0.0
   event(g,"closed",{"reason":"player_death"})
  return
 s.settled+=dt
 if str(s.mode) in ["idle","done"]:
  var next: int=int(s.slots_started)
  if next>=2:s.mode="done";return
  if float(s.settled)<SETTLE or g.boss_hp/(g.boss_health*.34)>float(THRESHOLDS[next]):return
  s.slot=next;s.slots_started=next+1;s.slot_metrics.append({"slot":next,"core_hits":0,"body_hits":0,"core_damage":0.0,"body_damage":0.0,"beam_core_hits":0,"beam_core_damage":0.0});s.mode="warning";s.elapsed=0.0;s.aim=g.player_pos;s.pulse=0;s.next_pulse=0.0;s.attack_elapsed=0.0
  # Stop scheduling ordinary volleys, but preserve every existing projectile,
  # warning and beam. Their normal motion/TTL/laser lifecycle remains authoritative.
  s.mode="handover";s.handover_elapsed=0.0
  g.boss_pattern_previous=-1;g.boss_warned=false;g.boss_resting=true
  event(g,"handover",{"retained_bullets":g.bullets.size(),"retained_lasers":g.lasers.size(),"retained_telegraphs":g.telegraphs.size(),"threshold":THRESHOLDS[next]})
  g.toast="核心接管 · 旧攻击退场";g.toast_timer=2.0
  if _handover_ready(g):_begin_warning(g,s)
  return
 if str(s.mode)=="handover":
  s.handover_elapsed+=dt
  g.boss_warned=false;g.boss_resting=true
  if _handover_ready(g):_begin_warning(g,s)
  return
 s.elapsed+=dt
 g.boss_warned=str(s.mode)=="warning"
 g.boss_resting=str(s.mode)=="recovery"
 if g.boss_warned:g.boss_shot_timer=maxf(0.0,WARNING-float(s.elapsed))
 if str(s.mode)=="warning" and float(s.elapsed)>=WARNING:
  s.mode="charging";s.elapsed=0.0
  event(g,"prefire",{"sealed_seconds":float(s.prefire_duration)})
  _attack_tick(g,s,0.0)
 elif str(s.mode)=="charging":
  _attack_tick(g,s,dt)
  if float(s.elapsed)>=float(s.prefire_duration):
   s.mode="open";s.elapsed=0.0;s.windows_opened+=1
   event(g,"opened")
 elif str(s.mode)=="open":
  _attack_tick(g,s,dt)
  if float(s.elapsed)>=OPEN:
   s.mode="recovery";s.elapsed=0.0
   event(g,"closed",{"reason":"timeout"})
 elif str(s.mode)=="recovery" and float(s.elapsed)>=RECOVERY:
  s.mode="done" if int(s.slots_started)>=2 else "idle";s.elapsed=0.0
  g.boss_pattern_previous=-1;g.boss_shot_timer=.95
  event(g,"recovered")

static func _handover_ready(g) -> bool:
 # A previously announced laser completes warning, active damage and its fade.
 # No second bank is layered over it; nothing is erased or made harmless.
 if not g.telegraphs.is_empty():return false
 for beam in g.lasers:
  # For bullet-only reactor patterns, start the new cue over the old beam's
  # final safe-to-schedule tail; it still finishes before the first new shot.
  if float(beam.warning)+float(beam.active)+.18-float(beam.age)>WARNING-.10:return false
 var data: Dictionary=Patterns.spec()
 var source: Vector2=Geometry.muzzle(g)
 var incoming_time: float=WARNING+maxf(0.0,HANDOVER_TAIL_Y-source.y)/(float(data.speed)*.88)
 for bullet in g.bullets:
  var pos: Vector2=bullet.pos
  var vel: Vector2=bullet.vel
  # Outbound tails may remain visible while the new cue starts, only
  # if they leave the field before the new front reaches the lower arena.
  # Curved/stationary/reverse threats drain by their original motion and TTL.
  var motion: Dictionary=bullet.get("campaign_motion",{})
  var forward: bool=absf(float(bullet.get("curve",0.0)))<.000001 and str(motion.get("motion","straight"))!="curve"
  if not forward:return false
  # Ignore only demonstrably outbound straight projectiles, including authored
  # acceleration/deceleration. Do not make a cosmetic assumption about speed.
  var travel: Vector2=vel*incoming_time
  if not motion.is_empty():
   var initial: float=float(bullet.get("flight_initial_speed",vel.length()))
   var age: float=float(bullet.age)
   var distance: float=Patterns.Projectiles.Motion.primitive(motion,age+incoming_time,initial)-Patterns.Projectiles.Motion.primitive(motion,age,initial)
   travel=vel.normalized()*distance if vel.length_squared()>.000001 else Vector2.ZERO
  var will_exit: bool=(pos.y>=source.y+2.0 and vel.y>0.0 and pos.y+travel.y>12.3) or (pos.x>5.5 and vel.x>0.0 and pos.x+travel.x>8.3) or (pos.x< -5.5 and vel.x<0.0 and pos.x+travel.x< -8.3)
  if not will_exit:return false
 return true

static func _begin_warning(g, s: Dictionary) -> void:
 s.mode="warning";s.elapsed=0.0;s.aim=g.player_pos;s.needs_rewarn=false
 s.pulse=0;s.next_pulse=0.0;s.attack_elapsed=0.0
 var data: Dictionary=Patterns.spec()
 # One snapshot, never chase the moving player or extend the exposure window.
 # .88 is the already-authored projectile tempo. Flight delay gives the first
 # fan time to reach the locked player's row before the 2.6s weak point opens.
 s.prefire_duration=clampf(Vector2(s.aim).distance_to(Geometry.muzzle(g))/(float(data.speed)*.88),PREFIRE,PREFIRE_MAX)
 g.boss_warned=true;g.boss_resting=false;g.boss_shot_timer=WARNING
 Patterns.warn(g,s)
 event(g,"warning",{"attack":data.id,"natural_handover_seconds":float(s.handover_elapsed),"retained_tail_bullets":g.bullets.size(),"prefire_seconds":float(s.prefire_duration)})
 g.toast=("保留蓄能，激光击核心 · 普通弹对核心无效  /  CORE %d/2")%(int(s.slot)+1);g.toast_timer=WARNING+float(s.prefire_duration)+OPEN

static func _attack_tick(g, s: Dictionary, dt: float) -> void:
 s.attack_elapsed+=dt
 var data: Dictionary=Patterns.spec()
 if int(s.pulse)>=int(data.pulses) or float(s.attack_elapsed)+.000001<float(s.next_pulse):return
 # At most one volley per accepted tick; a long tick never catches up a wall.
 var emitted: int=Patterns.fire(g,s,int(s.pulse))
 s.attack_bullets+=emitted
 if emitted==0:s.attack_blocked+=1
 event(g,"attack",{"pulse":int(s.pulse),"emitted":emitted})
 s.pulse+=1;s.next_pulse=float(s.attack_elapsed)+float(data.interval)

static func target(g) -> Dictionary:
 if not eligible(g) or not is_instance_valid(g.boss):return {}
 var torso: Node3D=g.boss.get_node_or_null("robotTorso")
 if torso==null or not torso.is_visible_in_tree():return {}
 var anchor_world: Vector3=torso.to_global(preload("res://campaign_robots.gd").core_local_anchor(g.boss))
 var anchor: Vector2=Geometry.project_world(g,anchor_world)
 # R11 live rig puts its chest aperture exactly on the canonical shot plane.
 # No view-dependent target or floating foreground bonus surface remains.
 var center: Vector2=anchor
 return {"pos":center,"anchor":anchor,"anchor_world":anchor_world,"radius":RADIUS,"visible":true}

static func _on_screen(g, point: Vector2, simulation: bool=false) -> bool:
 # Render-only camera travel cannot enable/disable an authoritative hit surface.
 var pixel: Vector2=g.simulation_screen_pos(point) if simulation and g.has_method("simulation_screen_pos") else g.screen_pos(point)
 return pixel.is_finite() and Rect2(Vector2.ZERO,Vector2(540,960)).has_point(pixel)

static func visible_target(g) -> Dictionary:
 if not is_open(g):return {}
 var result: Dictionary=target(g)
 if result.is_empty() or not _on_screen(g,result.pos,true):return {}
 return {"pos":result.pos,"radius":result.radius,"visible":true}

static func trace(g, start: Vector2, finish: Vector2, shot_radius: float=0.0) -> Dictionary:
 var aperture: Dictionary=visible_target(g)
 if aperture.is_empty() or not start.is_finite() or not finish.is_finite() or not is_finite(shot_radius):return {}
 var center: Vector2=aperture.pos
 var radius: float=RADIUS+maxf(0.0,shot_radius)
 var offset: Vector2=start-center
 var delta: Vector2=finish-start
 var a: float=delta.length_squared()
 var t: float=0.0
 if offset.length_squared()>radius*radius:
  if a<.00000001:return {}
  var b: float=offset.dot(delta)
  var discriminant: float=b*b-a*(offset.length_squared()-radius*radius)
  if discriminant<0.0:return {}
  t=(-b-sqrt(discriminant))/a
  if t<0.0 or t>1.0:return {}
 return {"hit":true,"t":t,"pos":start+delta*t,"robot_core":true,"part":"exposed_reactor","height":1.25}

static func damage(g, amount: float, core_hit: bool, source: String, cosmetic_contact: Dictionary={}) -> float:
 if g.boss_dead or g.boss_transform>0.0 or g.state!=g.State.PLAYING or amount<=0.0 or not is_finite(amount):return 0.0
 var feedback_target: Dictionary=target(g) if core_hit and is_open(g) else {}
 var floor_hp: float=g.boss_health*.68 if g.boss_phase==0 else (g.boss_health*.34 if g.boss_phase==1 else 0.0)
 # Aperture is a real foreground surface: normal fire is consumed here, not
 # redirected into the armor behind it. Only the charged special beam qualifies.
 if core_hit and is_open(g) and source!="focus_beam":
  var blocked: Dictionary=g.robot_core_state
  blocked.immune_hits=int(blocked.get("immune_hits",0))+1
  blocked.immune_until=float(blocked.world_elapsed)+.35
  if float(blocked.world_elapsed)-float(blocked.get("immune_notice_at",-1.0))>=.6:
   blocked.immune_notice_at=blocked.world_elapsed
   event(g,"immune",{"source":source})
  _contact_feedback(g,feedback_target,false,cosmetic_contact)
  return 0.0
 var amplified: bool=core_hit and is_open(g) and source=="focus_beam"
 var before: float=g.boss_hp
 g.boss_hp=maxf(floor_hp,g.boss_hp-amount*(MULTIPLIER if amplified else 1.0))
 var applied: float=before-g.boss_hp
 if applied<=0.0:return 0.0
 if amplified:_contact_feedback(g,feedback_target,true)
 if not g.robot_core_state.is_empty() and g.boss_phase==2:
  var s: Dictionary=g.robot_core_state
  var label: String="core" if amplified else "body"
  s[label+"_hits"]+=1;s[label+"_damage"]+=applied
  if amplified:
   s.beam_core_hits+=1;s.beam_core_damage+=applied
   s.hit_until=float(s.world_elapsed)+.18
  if int(s.slot)>=0 and int(s.slot)<s.slot_metrics.size():
   var slot: Dictionary=s.slot_metrics[int(s.slot)]
   slot[label+"_hits"]+=1;slot[label+"_damage"]+=applied
   if amplified and source=="focus_beam":slot.beam_core_hits+=1;slot.beam_core_damage+=applied
  if g.boss_hp<=0.0:
   # Sequential damage batches use the actual final lethal contact, never any
   # earlier core touch or a nonlethal beam sample from the same frame.
   g.robot_core_kill=amplified;s.kill_source=source+"_"+label
   event(g,"killed",{"source":s.kill_source,"core_kill":amplified,"amount":applied})
   s.mode="done"
 return applied

# Feedback consumes the accepted hit surface, never a guessed mesh position.
# These calls do not change the target, damage, timers, RNG or projectile lists.
static func _contact_feedback(g, aperture: Dictionary,effective: bool, cosmetic_contact: Dictionary={}) -> void:
 if aperture.is_empty():return
 var point: Vector2=cosmetic_contact.get("pos",aperture.pos)
 if not cosmetic_contact.is_empty():
  cosmetic_contact=cosmetic_contact.duplicate()
  cosmetic_contact.normal=(point-Vector2(aperture.pos)).normalized()
 var world:=Vector3(point.x,1.25,point.y)
 var fx=g.get("selective_combat_fx")
 if is_instance_valid(fx) and fx.has_method("core_contact"):fx.core_contact(world,effective,cosmetic_contact)
 if g.has_method("sfx"):g.sfx("core_pierce" if effective else "core_reject",-13.0 if effective else -19.0,1.0)

static func sync_visual_feedback(g) -> void:
 var fx=g.get("selective_combat_fx")
 if not is_instance_valid(fx) or not fx.has_method("set_core_open_anchor"):return
 var aperture: Dictionary=target(g)
 var opened: bool=not aperture.is_empty() and not g.robot_core_state.is_empty() and str(g.robot_core_state.mode)=="open" and g.respawn<=0.0
 if opened:opened=_on_screen(g,aperture.pos)
 var point: Vector2=aperture.get("pos",Vector2.ZERO)
 fx.set_core_open_anchor(Vector3(point.x,1.25,point.y),opened)

static func close(g) -> void:
 if g.robot_core_state.is_empty():return
 if str(g.robot_core_state.mode)!="done":event(g,"closed",{"reason":"boss_death"})
 g.robot_core_state.mode="done"

static func draw(canvas: Node2D, g) -> void:
 if not eligible(g) or g.robot_core_state.is_empty() or not str(g.robot_core_state.mode) in ["handover","warning","charging","open"]:return
 var aperture: Dictionary=target(g)
 if aperture.is_empty() or not _on_screen(g,aperture.pos):return
 var p: Vector2=g.screen_pos(aperture.pos)
 var r: float=maxf(6.0,p.distance_to(g.screen_pos(Vector2(aperture.pos)+Vector2(RADIUS,0))))
 var opened: bool=str(g.robot_core_state.mode)=="open" and g.respawn<=0.0
 var color:=Color("46f4ed") if opened else Color("ffb443")
 var immune: bool=opened and float(g.robot_core_state.get("immune_until",0.0))>float(g.robot_core_state.world_elapsed)
 var struck: bool=opened and float(g.robot_core_state.get("hit_until",0.0))>float(g.robot_core_state.world_elapsed)
 if struck:color=Color("fff49b")
 elif immune:color=Color("b8c6da")
 if canvas.has_method("core_label"):
  canvas.core_label("CORE TRANSITION" if str(g.robot_core_state.mode)=="handover" else ("CORE · LASER ONLY" if opened else "CORE SEALED"),p+Vector2(-58,-r-14),12,color)
  if struck:canvas.core_label("核心命中 ×7.5",p+Vector2(-43,r+30),14,Color("fff49b"))
  elif immune:canvas.core_label("无效 · 需蓄能激光",p+Vector2(-55,r+30),13,Color("e6edff"))
  elif opened:canvas.core_label("蓄能激光击破",p+Vector2(-43,r+30),13,color)
 if immune and not struck:
  canvas.draw_arc(p,r+10,-PI*.85,-PI*.15,24,Color("dbe7ff"),3.0,true)
  canvas.draw_arc(p,r+10,PI*.15,PI*.85,24,Color("dbe7ff"),3.0,true)
 if struck:canvas.draw_arc(p,r+10,0,TAU,48,Color("fff49b"),3.5,true)
 # Stable high contrast, no flashing/strobing and no full-screen bloom.
 canvas.draw_circle(p,r+4,Color("071823"))
 canvas.draw_arc(p,r+2,0,TAU,48,color,2.5,true)
 if opened:
  canvas.draw_circle(p,r*.82,color)
  canvas.draw_circle(p,r*.48,Color("fffce6"))
 else:
  canvas.draw_line(p+Vector2(-r*.7,-r*.45),p+Vector2(r*.7,r*.45),color,3.0,true)
  canvas.draw_line(p+Vector2(-r*.7,r*.45),p+Vector2(r*.7,-r*.45),color,3.0,true)
 for side in [-1.0,1.0]:
  canvas.draw_line(p+Vector2(side*(r+8),-r*.7),p+Vector2(side*(r+8),r*.7),color,2.0,true)

static func summary(g) -> Dictionary:
 var result: Dictionary=g.robot_core_state.duplicate(true)
 result.erase("aim")
 return result
