extends RefCounted
## Continuous short-range player assistance, never an objective-seeking pilot. The only output is a
## small additive steering correction. Does not mutate combat or consume RNG.
const Motion = preload("res://combat/bullet_motion.gd")
const LOOKAHEAD := .15
const MAX_DURATION := .10
const MAX_DISTANCE := .24
const SPEED := 2.4
const COOLDOWN := .18 # Explicit player override / protected-state cancellation only.
const RETRY_SECONDS := 1.0/60.0
const FEEDBACK_SECONDS := .25 # Display-only; never extends the motor burst.
const STEP := 1.0/60.0
const SLICES := 9
const MAX_HAZARDS := 192
const MAX_EVALUATION_SLICES := 4096 # Deterministic work ceiling, never a timer.
const CLEARANCE := .004 # Numeric guard only, not the graze radius.
const QUANTUM := 1.0/65536.0 # Exactly representable signed 16-bit correction.
var active := false
var feedback_remaining := 0.0
var remaining := 0.0
var cooldown := 0.0
var direction := Vector2.ZERO
var intervention_distance := 0.0
var interventions := 0
var duration_seconds := 0.0
var distance_world := 0.0
var skipped_full_charge := 0
var skipped_capacity := 0
var skipped_budget := 0
var last_evaluation_slices := 0
var peak_evaluation_slices := 0
var _budget_exhausted := false
var _threat_tangent := Vector2.LEFT
var cancelled_input := 0
var cancelled_unsafe := 0
var _full_blocked := false
var _bullets: Array[Dictionary] = []
var _lasers: Array[Dictionary] = []
var _bodies: Array[Dictionary] = []
var _bounds := Rect2(-5.25,-7.6,10.5,18.0)
var _boss_box := Rect2()
var _has_boss := false
var _world_scale := 1.0

func reset_run() -> void:
	reset_stage()
	interventions=0;duration_seconds=0.0;distance_world=0.0
	skipped_full_charge=0;skipped_capacity=0;skipped_budget=0;last_evaluation_slices=0;peak_evaluation_slices=0;cancelled_input=0;cancelled_unsafe=0

func reset_stage() -> void:
	active=false;feedback_remaining=0.0;remaining=0.0;cooldown=0.0;direction=Vector2.ZERO;intervention_distance=0.0;_full_blocked=false
	_bullets.clear();_lasers.clear();_bodies.clear()

func cancel(clear_feedback: bool = true) -> void:
	if clear_feedback:feedback_remaining=0.0
	if active:cooldown=maxf(cooldown,COOLDOWN)
	active=false;remaining=0.0;direction=Vector2.ZERO

func snapshot() -> Dictionary:
	return {"interventions":interventions,"duration_seconds":duration_seconds,"distance_world":distance_world,"skipped_full_charge":skipped_full_charge,"skipped_capacity":skipped_capacity,"skipped_budget":skipped_budget,"peak_evaluation_slices":peak_evaluation_slices,"max_evaluation_slices":MAX_EVALUATION_SLICES,"cancelled_input":cancelled_input,"cancelled_unsafe":cancelled_unsafe,"active":active,"max_duration_seconds":MAX_DURATION,"max_distance_world":MAX_DISTANCE,"cooldown_seconds":COOLDOWN}

static func quantize(value: Vector2) -> Vector2:
	# Towards zero: representation can never increase the allowed displacement.
	return Vector2(signf(value.x)*floor(absf(value.x)/QUANTUM),signf(value.y)*floor(absf(value.y)/QUANTUM))*QUANTUM

func correction(g, dt: float, target: Vector2, direct: bool) -> Vector2:
	if dt<=0.0 or not is_finite(dt):return Vector2.ZERO
	cooldown=maxf(0.0,cooldown-dt)
	feedback_remaining=maxf(0.0,feedback_remaining-dt)
	if not g.run_copilot_used or g.cpu_demo.active or g.state!=g.State.PLAYING or g.restart_confirmation or g.settings_open or g.respawn>0.0 or g.player_entry_remaining>0.0 or g.invulnerable>0.0 or g.run_invulnerable or g.boss_dead or g.boss_transform>0.0 or g.warning_timer>0.0 or g._focus_protected():
		cancel();_full_blocked=false;return Vector2.ZERO
	# A player who has earned full charge owns the intentional attack hit.
	# Never carry a previously started correction through the arming boundary.
	if g.graze_focus.is_full():
		if not _full_blocked:skipped_full_charge+=1
		_full_blocked=true;cancel();return Vector2.ZERO
	_full_blocked=false
	if not active and cooldown>0.0:return Vector2.ZERO
	var origin: Vector2=g.player_pos
	var intent: Vector2=target-origin
	if active and intent.length()>.008 and intent.normalized().dot(direction)<-.15:
		cancelled_input+=1;cancel();return Vector2.ZERO
	last_evaluation_slices=0;_budget_exhausted=false
	if not _observe(g,target,direct,dt):
		skipped_capacity+=1;cancel();cooldown=maxf(cooldown,RETRY_SECONDS);return Vector2.ZERO
	var velocity: Vector2=intent/maxf(dt,.001) if direct else Vector2.ZERO
	# Receding-horizon steering: stop as soon as the player's own path is safe.
	# This compares hit geometry only; a safe graze never requests assistance.
	if _evaluate(origin,target,direct,velocity,Vector2.ZERO,0.0,true)>=0.0:
		active=false;remaining=0.0;direction=Vector2.ZERO;cooldown=0.0
		return Vector2.ZERO
	var was_active:=active
	if active and _evaluate(origin,target,direct,velocity,direction,remaining,false)<CLEARANCE:
		# New nearby hazards invalidate an old plan. Replan in this same frame
		# rather than going blind for a one-second cooldown.
		cancelled_unsafe+=1;active=false;remaining=0.0
	if not active:
		var chosen:=Vector2.ZERO
		var chosen_seconds:=0.0
		var candidates: Array[Vector2]=[]
		if was_active and direction.length_squared()>.5:candidates.append(direction)
		candidates.append(_threat_tangent);candidates.append(-_threat_tangent)
		for index in range(16):
			var candidate:=Vector2.from_angle(TAU*float(index)/16.0)
			if absf(candidate.dot(_threat_tangent))<.999:candidates.append(candidate)
		for candidate: Vector2 in candidates:
			if _budget_exhausted:break
			if intent.length()>.008 and intent.normalized().dot(candidate)<-.15:continue
			if _evaluate(origin,target,direct,velocity,candidate,MAX_DURATION,false)>=CLEARANCE:
				chosen=candidate;chosen_seconds=MAX_DURATION;break
		if chosen_seconds<=0.0:
			active=false;direction=Vector2.ZERO;cooldown=RETRY_SECONDS;return Vector2.ZERO
		# Binary shortening retains a certified path while limiting detours.
		var low:=0.0
		var high:=chosen_seconds
		for attempt in range(3):
			if _budget_exhausted:break
			var seconds: float=(low+high)*.5
			if _evaluate(origin,target,direct,velocity,chosen,seconds,false)>=CLEARANCE:
				high=seconds;chosen_seconds=seconds
			else:low=seconds
		direction=chosen;remaining=chosen_seconds;intervention_distance=0.0
		active=true;interventions+=1
	var applied_seconds: float=minf(dt,remaining)
	var amount: float=minf(SPEED*applied_seconds,MAX_DISTANCE-intervention_distance)
	var result: Vector2=quantize(direction*maxf(0.0,amount))
	remaining=maxf(0.0,remaining-applied_seconds)
	intervention_distance+=result.length();duration_seconds+=applied_seconds;distance_world+=result.length()
	if result!=Vector2.ZERO:feedback_remaining=FEEDBACK_SECONDS
	if remaining<.000001 or intervention_distance>=MAX_DISTANCE-.000001:
		# Completed micro-corrections can chain on the very next fixed tick.
		active=false;remaining=0.0;cooldown=0.0
	return result

func _observe(g, target: Vector2, direct: bool, dt: float) -> bool:
	_bullets.clear();_lasers.clear();_bodies.clear()
	_bounds=Rect2(-g.HALF_WIDTH,g.PLAYER_MIN_Z,g.HALF_WIDTH*2.0,g.PLAYER_MAX_Z-g.PLAYER_MIN_Z)
	_world_scale=lerpf(1.0,g.graze_focus.MIN_WORLD_SCALE,g.graze_focus.strength)
	var world_dt: float=STEP*_world_scale
	# Include the entire commanded path, not just the current collision circle.
	var commanded: float=g.player_pos.distance_to(target)
	var travel: float=(commanded*LOOKAHEAD/maxf(dt,.001) if direct else commanded)+MAX_DISTANCE
	# Pointer input approaches its current relative target; it does not coast
	# at keyboard speed. This exact reachable envelope excludes distant safe
	# bullets without discarding any hazard a bounded correction can meet.
	for source: Dictionary in g.bullets:
		var speed: float=maxf(Vector2(source.vel).length(),14.0 if source.has("campaign_motion") else 0.0)
		if g.player_pos.distance_to(source.pos)>travel+speed*LOOKAHEAD+g.PLAYER_HIT_RADIUS+float(source.radius)+CLEARANCE+.03:continue
		if _bullets.size()>=MAX_HAZARDS:return false # Fail closed, never sample unsafe omissions.
		var points:=PackedVector2Array([source.pos])
		var live:=PackedByteArray()
		var moving: bool=source.has("campaign_motion") and str(source.campaign_motion.motion)!="straight"
		var curve: float=float(source.get("curve",0.0))
		var lifetime: float=float(source.get("campaign_lifetime",source.get("lifetime",10.0 if g.boss_spawned else 8.0)))
		if not moving and absf(curve)<=.000001:
			# The common straight path needs no deep copy or per-slice dictionary
			# mutation. Repeated additions preserve production integration order.
			var position: Vector2=source.pos
			var advance: Vector2=Vector2(source.vel)*world_dt
			var age: float=source.age
			for i in range(SLICES):
				age+=world_dt;position+=advance
				points.append(position);live.append(1 if age>.12 and age<=lifetime else 0)
		else:
			var b: Dictionary=source.duplicate(true)
			for i in range(SLICES):
				if moving:Motion.prepare(b,b.campaign_motion,world_dt)
				b.age+=world_dt
				if absf(curve)>.000001:b.vel=Vector2(b.vel).rotated(curve*world_dt)
				b.pos+=b.vel*world_dt
				if moving:Motion.finish(b)
				points.append(b.pos)
				live.append(1 if b.age>.12 and b.age<=lifetime else 0)
		_bullets.append({"points":points,"live":live,"radius":g.PLAYER_HIT_RADIUS+float(source.radius)})

	for beam: Dictionary in g.lasers:
		if _lasers.size()>=MAX_HAZARDS:return false
		var start: float=(float(beam.warning)-float(beam.age))/_world_scale
		var end: float=(float(beam.warning)+float(beam.active)-float(beam.age))/_world_scale
		if start>LOOKAHEAD or end<=0.0:continue
		var half: float=float(beam.width)*.5+g.PLAYER_HIT_RADIUS
		_lasers.append({"minimum":Vector2(float(beam.x)-half,float(beam.z_from)-g.PLAYER_HIT_RADIUS),"maximum":Vector2(float(beam.x)+half,float(beam.get("z_to",12.0))+g.PLAYER_HIT_RADIUS),"start":start,"end":end})
	for enemy: Dictionary in g.enemies:
		if bool(enemy.get("ground",false)):continue
		if _bodies.size()>=MAX_HAZARDS:return false
		# The ordinary air contact radius is .36, independent of visual size.
		var v: Vector2=(Vector2(enemy.pos)-Vector2(enemy.get("previous",enemy.pos)))/world_dt
		_bodies.append({"pos":enemy.pos,"velocity":v,"radius":.36+.08})
	_has_boss=g.boss_spawned and not g.boss_dead
	if _has_boss:
		var extents: Vector2=Vector2(2.2,1.25)
		# Expand over current motion plus a short acceleration allowance. Boss
		# forecasts never read the next attack or any future schedule.
		var boss_velocity: Vector2=g.boss_motion_velocity
		extents+=Vector2.ONE*.14+boss_velocity.abs()*LOOKAHEAD*_world_scale
		_boss_box=Rect2(Vector2(g.boss_pos)-extents,extents*2.0)
	return true

func _consume_slice() -> bool:
	if last_evaluation_slices>=MAX_EVALUATION_SLICES:
		if not _budget_exhausted:skipped_budget+=1
		_budget_exhausted=true
		return false
	last_evaluation_slices+=1
	peak_evaluation_slices=maxi(peak_evaluation_slices,last_evaluation_slices)
	return true

func _evaluate(origin: Vector2, target: Vector2, direct: bool, velocity: Vector2, nudge: Vector2, seconds: float, trigger_only: bool) -> float:
	var p:=origin
	var motor_target:=target
	var left:=seconds
	var minimum:=INF
	for index in range(SLICES):
		var before:=p
		var portion: float=minf(STEP,left)
		left=maxf(0.0,left-portion)
		var shift:=quantize(nudge*SPEED*portion)
		if direct:p+=velocity*STEP+shift
		else:
			var follow: float=1.0-exp(-STEP*42)
			var effective_target: Vector2=motor_target+shift/follow
			if not trigger_only and (effective_target.x<_bounds.position.x or effective_target.x>_bounds.end.x or effective_target.y<_bounds.position.y or effective_target.y>_bounds.end.y):return -INF
			p=p.lerp(motor_target,follow)+shift
			motor_target+=shift
		# Refuse a correction whose motor path would touch/clip an arena wall.
		if not trigger_only and (p.x<_bounds.position.x or p.x>_bounds.end.x or p.y<_bounds.position.y or p.y>_bounds.end.y):return -INF
		for bullet: Dictionary in _bullets:
			if int(bullet.live[index])==0:continue
			if not _consume_slice():return -INF
			var a: Vector2=bullet.points[index]
			var b: Vector2=bullet.points[index+1]
			var radius: float=float(bullet.radius)
			var limit: float=radius+(0.0 if trigger_only else CLEARANCE)
			# Native segment projection with squared distances avoids both square
			# roots on every safe pair. No threat is sampled or discarded.
			var gap_squared: float=p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,a,b))
			if not trigger_only:
				gap_squared=minf(gap_squared,Geometry2D.get_closest_point_to_segment(Vector2.ZERO,a-before,b-p).length_squared())

			if gap_squared<limit*limit:
				if trigger_only:
					var travel: Vector2=b-a
					_threat_tangent=travel.orthogonal().normalized() if travel.length_squared()>.000001 else (p-b).normalized()
					if _threat_tangent.length_squared()<.5:_threat_tangent=Vector2.LEFT
				return sqrt(gap_squared)-radius

		var t0: float=index*STEP
		var t1: float=(index+1)*STEP
		for beam: Dictionary in _lasers:
			var live_start: float=maxf(t0,float(beam.start))
			var live_end: float=minf(t1,float(beam.end))
			if live_end<=live_start:continue
			if not _consume_slice():return -INF
			var a:=before.lerp(p,clampf((live_start-t0)/STEP,0,1))
			var b:=before.lerp(p,clampf((live_end-t0)/STEP,0,1))
			var margin: float=0.0 if trigger_only else CLEARANCE
			if _intersects_box(a,b,Vector2(beam.minimum)-Vector2.ONE*margin,Vector2(beam.maximum)+Vector2.ONE*margin):
				if trigger_only:_threat_tangent=Vector2.LEFT if p.x<(float(beam.minimum.x)+float(beam.maximum.x))*.5 else Vector2.RIGHT
				return -1.0
		if trigger_only:continue
		for body: Dictionary in _bodies:
			if not _consume_slice():return -INF
			var a: Vector2=body.pos+body.velocity*t0*_world_scale-before
			var b: Vector2=body.pos+body.velocity*t1*_world_scale-p
			if Geometry2D.get_closest_point_to_segment(Vector2.ZERO,a,b).length()<float(body.radius)+CLEARANCE:return -1.0
		if _has_boss:
			if not _consume_slice():return -INF
			if _intersects_box(before,p,_boss_box.position,_boss_box.end):return -1.0
	return minimum

static func _intersects_box(from: Vector2, to: Vector2, minimum: Vector2, maximum: Vector2) -> bool:
	var low:=0.0
	var high:=1.0
	var delta:=to-from
	for axis in range(2):
		if absf(delta[axis])<.0000001:
			if from[axis]<minimum[axis] or from[axis]>maximum[axis]:return false
		else:
			var a: float=(minimum[axis]-from[axis])/delta[axis]
			var b: float=(maximum[axis]-from[axis])/delta[axis]
			low=maxf(low,minf(a,b));high=minf(high,maxf(a,b))
			if low>high:return false
	return true
