extends RefCounted
## A read-only, delayed-perception pilot. The only actuator is an analog stick.
## Coordinates are Vector2(world_x, world_z); -z is the firing direction.
## No game reference, schedules, health, difficulty, or collision setters are used.
## Observations contain copied visible geometry, never the live combat dictionaries.

const FocusClock = preload("res://graze_focus.gd")
const Profiles = preload("res://cpu_profiles.gd")
const MAX_SPEED := 8.1
const ACCELERATION := 32.0
const REACTION_DELAY := 0.12
const DECISION_INTERVAL := 0.10
const HORIZON := 0.90
const SLICE := 0.075
const SLICES := 12
const DEFAULT_BOUNDS := Rect2(-5.25, -7.6, 10.5, 18.0)
const PLAYER_RADIUS := 0.085

var profile_id := "advanced"
var profile_config: Dictionary = Profiles.config("advanced")
var _motion_time := 0.0
var _focus_age := -1.0
var _manual_world_scale := 1.0
var _protection_remaining := 0.0
var _world_future_times := PackedFloat64Array()
var _reaction_delay := REACTION_DELAY
var _decision_interval := DECISION_INTERVAL
var _horizon := HORIZON
var _slices := SLICES
var _directions := 16
var _brake_candidates := 8
var _predict_curvature := true
var _aim_lead := 1.0
var _follow_targets := true
var _max_aim_targets := 64

var velocity := Vector2.ZERO
var desired_velocity := Vector2.ZERO
var target_position := Vector2(0, 6.6)
var target_velocity := Vector2.ZERO
var _aim_targets: Array[Dictionary] = []
var _rollout_follow := false
var _follow_goal := Vector2.ZERO
var _follow_motion := Vector2.ZERO
var target_kind := "hold"
var decisions := 0
var elapsed := 0.0
var observed_time := -1.0
var min_predicted_clearance := INF
var _until_decision := 0.0
var _frames: Array[Dictionary] = []
var _seen: Dictionary = {}
var _perceived: Dictionary = {}
var _target_id := ""
var _target_since := -10.0
var _bounds := DEFAULT_BOUNDS
var _player_radius := PLAYER_RADIUS
var _last_input := Vector2.ZERO
var _laser_tracks: Dictionary = {}
var _seed := 0
var _corridor_seen_at := -INF
var _corridor_goal := Vector2.ZERO
var _attention_diagnostics: Dictionary = {}
var _objective_diagnostics:Dictionary={}
var _sequence_grid:Array=[]
var _sequence_grid_origin:=Vector2i.ZERO
var _sequence_grid_size:=Vector2i.ZERO
var _sequence_goals:Array[Vector2]=[]
var _sequence_aim:Array[Array]=[]
var _sequence_starts:Array[PackedVector2Array]=[]
var _sequence_ends:Array[PackedVector2Array]=[]
var _sequence_radii:=PackedFloat64Array()
var _sequence_bodies:=PackedByteArray()
var _sequence_query_cache:Array[Dictionary]=[]
var _sequence_marks:=PackedInt32Array()
var _sequence_serial:=0
# Decision-local immutable inputs, shared by every candidate rollout. No
# prediction or scoring precision is reduced; their order stays unchanged.
var _sequence_times:=PackedFloat64Array()
var _sequence_discounts:=PackedFloat64Array()
var _sequence_beam_from:=PackedVector2Array()
var _sequence_beam_to:=PackedVector2Array()
var _sequence_beam_radius:=PackedFloat64Array()
var _sequence_beam_activation:=PackedFloat64Array()
var _sequence_beam_active:=PackedByteArray()
var _sequence_boss_visible:=false
var _sequence_boss_pos:=Vector2.ZERO
const SEQUENCE_CELL:=1.8

func configure(id: String = "advanced") -> void:
	profile_id = Profiles.normalize_id(id)
	profile_config = Profiles.config(profile_id)
	_reaction_delay = float(profile_config.reaction_delay)
	_decision_interval = float(profile_config.decision_interval)
	_horizon = float(profile_config.horizon)
	_slices = int(profile_config.slices)
	_directions = int(profile_config.directions)
	_brake_candidates = int(profile_config.brake_candidates)
	_predict_curvature = bool(profile_config.predict_curvature)
	_aim_lead = float(profile_config.aim_lead)
	_follow_targets = bool(profile_config.follow_targets)
	_max_aim_targets = int(profile_config.aim_targets)

func reset(seed_value: int = 0) -> void:
	_seed = seed_value
	velocity = Vector2.ZERO
	desired_velocity = Vector2.ZERO
	target_position = Vector2(0, 6.6)
	target_velocity = Vector2.ZERO
	target_kind = "hold"
	decisions = 0
	elapsed = 0.0
	observed_time = -1.0
	_until_decision = 0.0
	_motion_time=0.0;_focus_age=-1.0;_manual_world_scale=1.0;_protection_remaining=0.0
	_world_future_times.clear()
	_frames.clear()
	_seen.clear()
	_laser_tracks.clear()
	_perceived.clear()
	_target_id = ""
	_target_since = -10.0
	_last_input = Vector2.ZERO
	min_predicted_clearance = INF
	_attention_diagnostics.clear()
	_objective_diagnostics.clear()
	_corridor_seen_at = -INF
	_corridor_goal = Vector2.ZERO

## observation: player {pos,radius,power,max_power}, bounds:Rect2;
## enemies/scenery/drops/bullets arrays of {id,pos,velocity,radius,kind,ground};
## lasers {id,origin,direction,length,width,warning,active}, boss {visible,pos}.
## Optional velocity is measured per real second. Bullet motion_velocity is
## the same visible displacement per accepted world second; motion_time labels
## that sample. Self focus_age/manual_world_scale are current proprioception.
## Bullet turn/acceleration are estimated from past visible velocity, never supplied
## through catalog or future-motion parameters. IDs are stable opaque identities.
func command(observation: Dictionary, real_dt: float) -> Vector2:
	var command_started:int=Time.get_ticks_usec() if profile_id=="advanced" else 0
	if real_dt <= 0.0 or not is_finite(real_dt):
		return _last_input
	var dt: float = minf(real_dt, 0.05)
	elapsed += dt
	var player: Dictionary = observation.get("player", {})
	var position: Vector2 = player.get("pos", Vector2.ZERO)
	if not position.is_finite():
		return Vector2.ZERO
	_bounds = observation.get("bounds", DEFAULT_BOUNDS)
	_player_radius = clampf(float(player.get("radius", PLAYER_RADIUS)), 0.0, 0.5)
	var next_motion_time:float=float(observation.get("motion_time",elapsed))
	if next_motion_time<_motion_time-0.000001:
		_frames.clear();_seen.clear();_perceived.clear();_laser_tracks.clear()
	_motion_time=next_motion_time
	_focus_age=float(player.get("focus_age",-1.0))
	_manual_world_scale=clampf(float(player.get("manual_world_scale",1.0)),0.0,1.0)
	_protection_remaining=maxf(0.0,(FocusClock.TOTAL_SECONDS-_focus_age)/maxf(_manual_world_scale,0.000001)) if _focus_age>=0.0 else 0.0
	# Do not assume an extra protection tick: production's end-step grace is
	# shorter than one planning slice and conservative expiry is safer.
	# Proprioception is current. Visual object changes are delayed in their entirety.
	_frames.append({"time": elapsed, "view": observation.duplicate(true)})
	var ready: Dictionary = {}
	while not _frames.is_empty() and float(_frames[0].time) <= elapsed - _reaction_delay + 0.000001:
		ready = _frames.pop_front()
	_until_decision -= dt
	if not ready.is_empty():
		_perceived = ready.view
		observed_time = float(ready.time)
	if _until_decision <= 0.000001 and not _perceived.is_empty():
		_until_decision += _decision_interval
		if _until_decision < 0.0:
			_until_decision = _decision_interval
		var decision_started:int=Time.get_ticks_usec() if profile_id=="advanced" else 0
		_decide(position, player)
		if profile_id=="advanced":_attention_diagnostics.decision_usec=Time.get_ticks_usec()-decision_started
	desired_velocity = _wall_braking(position, desired_velocity)
	velocity = velocity.move_toward(desired_velocity, ACCELERATION * dt).limit_length(MAX_SPEED)
	_last_input = velocity / MAX_SPEED
	if profile_id=="advanced":_attention_diagnostics.command_usec=Time.get_ticks_usec()-command_started
	return _last_input

func diagnostics() -> Dictionary:
	return {"profile": Profiles.metadata(profile_id), "reaction_delay": _reaction_delay, "decision_interval": _decision_interval,
		"max_speed": MAX_SPEED, "acceleration": ACCELERATION, "decisions": decisions,
		"velocity": velocity, "target": target_position, "target_kind": target_kind,
		"min_predicted_clearance": min_predicted_clearance, "seed": _seed,
		"attention": _attention_diagnostics.duplicate(true),"objective":_objective_diagnostics.duplicate(true)}

func _decide(position: Vector2, player: Dictionary) -> void:
	decisions += 1
	_world_future_times.clear()
	for step in range(_slices+1):_world_future_times.append(_future_world_elapsed(float(step)*SLICE))
	if _steer_visible_corridor(position, player): return
	if profile_id == "beginner":
		position = _coarse_position(position)
		_limit_beginner_attention(position)
	var age: float = maxf(0.0, elapsed - observed_time)
	var enemies: Array[Dictionary] = _observe_objects("enemies", age)
	var scenery: Array[Dictionary] = _observe_objects("scenery", age)
	var drops: Array[Dictionary] = _observe_objects("drops", age)
	var bullets: Array[Dictionary] = _observe_objects("bullets", age)
	_choose_objective(position, player, enemies, scenery, drops)
	if _steer_visible_core_contact(position,player,bullets,enemies):return
	var projection_started:int=Time.get_ticks_usec() if profile_id=="advanced" else 0
	var hazards: Array[Dictionary] = _project_hazards(position, bullets, enemies)
	var beams: Array[Dictionary] = _project_lasers()
	if profile_id == "advanced" and bool(profile_config.get("sequence_planning",false)):
		var projection_usec:int=Time.get_ticks_usec()-projection_started
		var route: Dictionary = _plan_action_sequences(position,hazards,beams)
		_attention_diagnostics.projection_usec=projection_usec
		desired_velocity=Vector2(route.first).limit_length(MAX_SPEED)
		min_predicted_clearance=float(route.clearance)
		var stale_keys:Array=[]
		for key in _seen:
			if elapsed-float(_seen[key].time)>3.0:stale_keys.append(key)
		for key in stale_keys:_seen.erase(key)
		return
	# The sequence planner returns above; only the ordinary planner uses
	# these single-direction candidates.
	var goal_delta: Vector2 = target_position - position
	var goal_velocity: Vector2 = (goal_delta / 0.24 + target_velocity).limit_length(MAX_SPEED)
	var candidates: Array[Vector2] = [goal_velocity, (goal_delta / 0.55 + target_velocity).limit_length(MAX_SPEED),
		(goal_delta / 0.90 + target_velocity).limit_length(MAX_SPEED), Vector2.ZERO, desired_velocity, velocity]
	# Full and fine movement include a deterministic stationary option. Candidate
	# rollout uses exactly the same acceleration-limited motor as the final output.
	var fine_boss: bool = bool(_perceived.get("boss", {}).get("visible", false))
	for speed in ([MAX_SPEED, 3.8, 1.8] if fine_boss else [MAX_SPEED, 3.8]):
		for index in range(_directions):
			candidates.append(Vector2.from_angle(TAU * float(index) / float(_directions)) * speed)
	var evaluation_inputs:Dictionary=_prepare_evaluation_inputs(hazards)
	var best_score := INF
	var best_velocity := Vector2.ZERO
	var best_clearance := INF
	var prefixes: Array[Dictionary] = []
	for candidate: Vector2 in candidates:
		var evaluation: Vector3 = _evaluate(position, candidate, hazards, beams, HORIZON, evaluation_inputs)
		prefixes.append({"score": evaluation.z, "candidate": candidate})
		if evaluation.x < best_score:
			best_score = evaluation.x
			best_clearance = evaluation.y
			best_velocity = candidate
	prefixes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.score) < float(b.score))
	for prefix: Dictionary in prefixes.slice(0, _brake_candidates if fine_boss else 0):
		var evaluation: Vector3 = _evaluate(position, prefix.candidate, hazards, beams, 0.30, evaluation_inputs)
		if evaluation.x < best_score:
			best_score = evaluation.x
			best_clearance = evaluation.y
			best_velocity = prefix.candidate
	# A human can brake onto a firing lane instead of holding a direction forever.
	_rollout_follow = true
	for actor: Dictionary in (_aim_targets if _follow_targets else []):
		var q: Vector2 = actor.pos
		var av: Vector2 = actor.velocity
		if q.y > position.y + 1.0: continue
		var flight: float = maxf(0.0, position.y - q.y - 0.52) / maxf(10.0, 23.0 + av.y)
		_follow_goal = Vector2(q.x + av.x * flight, target_position.y)
		_follow_motion = Vector2(av.x * 23.0 / maxf(10.0, 23.0 + av.y), target_velocity.y)
		var seeking: Vector2 = ((_follow_goal - position) / 0.20 + _follow_motion).limit_length(MAX_SPEED)
		var evaluation: Vector3 = _evaluate(position, seeking, hazards, beams, HORIZON, evaluation_inputs)
		if evaluation.x < best_score:
			best_score = evaluation.x
			best_clearance = evaluation.y
			best_velocity = seeking
	_rollout_follow = false
	desired_velocity = best_velocity.limit_length(MAX_SPEED)
	min_predicted_clearance = best_clearance
	# Only short-lived visible histories are needed; disappeared IDs reveal nothing.
	var stale: Array = []
	for key in _seen:
		if elapsed - float(_seen[key].time) > 3.0:
			stale.append(key)
	for key in stale:
		_seen.erase(key)

## Recognize only the visible silhouette: two full-depth curtains with one
## narrow opening. No phase, weapon ID, wave number or future gap is supplied.
## A center-seeking controller avoids the generic planner's coarse candidate
## lattice in this unusually tight corridor. It still uses the same delayed
## decisions, acceleration-limited motor and normal analog movement actuator.
func _steer_visible_corridor(position: Vector2, player: Dictionary) -> bool:
	var curtains: Array[Vector2] = []
	for beam: Dictionary in _perceived.get("lasers", []):
		if not bool(beam.get("warning", false)) and not bool(beam.get("active", false)): continue
		var origin: Vector2 = beam.get("origin", Vector2.ZERO)
		var direction: Vector2 = beam.get("direction", Vector2.DOWN)
		var finish: Vector2 = origin + direction * float(beam.get("length", 0.0))
		if absf(direction.x) > .001: continue
		if minf(origin.y, finish.y) > _bounds.position.y or maxf(origin.y, finish.y) < _bounds.end.y: continue
		var half_width: float = float(beam.get("width", 0.0)) * .5
		if half_width < 1.0: continue
		curtains.append(Vector2(origin.x - half_width, origin.x + half_width))
	curtains.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	if curtains.size() == 2:
		var gap: float = curtains[1].x - curtains[0].y
		if curtains[0].x <= _bounds.position.x and curtains[1].y >= _bounds.end.x and gap > _player_radius * 2.0 and gap <= .65:
			_corridor_goal = Vector2((curtains[0].y + curtains[1].x) * .5, position.y)
			_corridor_seen_at = elapsed
			target_kind = "visible_laser_gap"
	elif curtains.size() == 1 and curtains[0].x <= _bounds.position.x and curtains[0].y >= _bounds.end.x:
		# Only a previously observed corridor series and a full visible charge
		# justify accepting the unavoidable full-field exposure. Uncharged
		# pilots retain ordinary hazard avoidance; this never grants charge.
		if elapsed - _corridor_seen_at < 3.0 and int(player.get("charge", 0)) >= 8:
			target_position = position
			target_velocity = Vector2.ZERO
			target_kind = "charged_full_field_hold"
			_corridor_seen_at = elapsed # Keep accepting this still-visible charged cue.
			desired_velocity = Vector2.ZERO
			return true
		return false
	# Keep the last visible lane through the short dark interval. Do not
	# anticipate the next gap, and release the strategy once the cue is stale.
	if elapsed - _corridor_seen_at > .9: return false
	target_position = _corridor_goal
	target_velocity = Vector2.ZERO
	target_kind = "visible_laser_gap"
	desired_velocity = ((target_position - position) / .24).limit_length(MAX_SPEED)
	min_predicted_clearance = .0
	return true

func _coarse_position(point: Vector2) -> Vector2:
	return point.snapped(Vector2.ONE * float(profile_config.position_step))

func _limit_beginner_attention(position: Vector2) -> void:
	# Attention is allocated from the delayed image only. It cannot use hidden
	# hitboxes, future trajectories, health, outcome quotas, or random misses.
	# One offensive object, one nearby pickup and a few salient hazards may be
	# attended at once. Unattended motion is not silently tracked elsewhere.
	var view: Dictionary = _perceived.duplicate(true)
	var target_choices: Array[Dictionary] = []
	var dangers: Array[Dictionary] = []
	for group in ["enemies", "scenery"]:
		for item: Dictionary in view.get(group, []):
			var p: Vector2 = _coarse_position(item.get("pos", Vector2.ZERO))
			var key: String = group + ":" + str(item.get("id", ""))
			var priority: float = absf(p.x - position.x) * 1.4 + position.distance_to(p) * 0.20
			if key == _target_id: priority -= 1.5
			target_choices.append({"group":group, "item":item, "priority":priority})
			if group == "enemies" and not bool(item.get("ground", false)):
				dangers.append({"group":group, "item":item, "priority":position.distance_to(p) - 0.45})
	for item: Dictionary in view.get("bullets", []):
		var bp:Vector2=_coarse_position(item.get("pos",Vector2.ZERO))
		var bv:Vector2=Vector2(item.get("velocity",Vector2.ZERO)).snapped(Vector2.ONE*float(profile_config.velocity_step))
		# Attend approaching motion before equally close receding bullets.
		# This uses only the delayed visible sample, with the same coarse view.
		var closest:Vector2=Geometry2D.get_closest_point_to_segment(position,bp,bp+bv*_horizon)
		dangers.append({"group":"bullets", "item":item, "priority":position.distance_to(closest)+position.distance_to(bp)*.15})
	for beam: Dictionary in view.get("lasers", []):
		if not bool(beam.get("active", false)) and not bool(beam.get("warning", false)): continue
		var origin: Vector2 = _coarse_position(beam.get("origin", Vector2.ZERO))
		var end: Vector2 = origin + Vector2(beam.get("direction", Vector2.DOWN)).normalized() * float(beam.get("length", 24.0))
		var distance: float = position.distance_to(Geometry2D.get_closest_point_to_segment(position, origin, end))
		dangers.append({"group":"lasers", "item":beam, "priority":distance - 0.6})
	target_choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.priority) < float(b.priority))
	dangers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.priority) < float(b.priority))
	for group in ["enemies", "scenery", "bullets", "lasers"]: view[group] = []
	var target_count := 0
	var attended := 0
	if not target_choices.is_empty():
		var choice: Dictionary = target_choices[0]
		choice.item.attention_objective = true
		view[choice.group].append(choice.item)
		target_count = 1
		if choice.group == "enemies" and not bool(choice.item.get("ground", false)): attended = 1
	for choice: Dictionary in dangers:
		if attended >= int(profile_config.attention_hazards): break
		if float(choice.priority) > float(profile_config.attention_radius): continue
		if view[choice.group].has(choice.item): continue
		view[choice.group].append(choice.item)
		attended += 1
	var pickups: Array = view.get("drops", [])
	pickups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return position.distance_squared_to(_coarse_position(a.get("pos", Vector2.ZERO))) < position.distance_squared_to(_coarse_position(b.get("pos", Vector2.ZERO))))
	view.drops = pickups.slice(0, 1)
	if view.get("boss", {}).get("visible", false):
		view.boss.pos = _coarse_position(view.boss.get("pos", Vector2.ZERO))
		if not view.boss.get("core", {}).is_empty():
			view.boss.core.pos = _coarse_position(view.boss.core.get("pos", Vector2.ZERO))
	_attention_diagnostics = {"visible_hazards":dangers.size(), "attended_hazards":attended, "visible_targets":target_choices.size(), "attended_targets":target_count, "attended_pickups":view.drops.size(), "estimated_self_position":position}
	_perceived = view

func _observe_objects(group: String, age: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var entries: Array = _perceived.get(group, [])
	for index in range(entries.size()):
		var object: Dictionary = entries[index]
		var p: Vector2 = object.get("pos", Vector2.ZERO)
		if not p.is_finite():
			continue
		if profile_id == "beginner": p = _coarse_position(p)
		var identity := group + ":" + str(object.get("id", index))
		var normalized_motion:bool=group=="bullets" and object.has("motion_velocity")
		var sample_time:float=float(_perceived.get("motion_time",observed_time)) if normalized_motion else observed_time
		var v: Vector2 = object.get("motion_velocity",Vector2.ZERO) if normalized_motion else object.get("velocity", object.get("vel", Vector2.ZERO))
		# Visible motion is a coarse first impression, refined from attended
		# samples below. Precision is limited even on the first sighting.
		if profile_id == "beginner": v = v.snapped(Vector2.ONE * float(profile_config.velocity_step))
		var omega := 0.0
		var acceleration := 0.0
		var first_seen: float = observed_time
		if _seen.has(identity):
			var old: Dictionary = _seen[identity]
			first_seen = float(old.get("first_seen", observed_time))
			var sample_dt: float = sample_time - float(old.get("motion_time",old.time))
			if normalized_motion and not bool(object.get("motion_sample_valid",false)):
				v=old.velocity
			# Coarse positions must not be divided by a tiny resumed world
			# interval; that would amplify their quantization into fake speed.
			if sample_dt > (0.000001 if normalized_motion and profile_id!="beginner" else 0.015):
				var measured: Vector2 = (p - Vector2(old.pos)) / sample_dt
				if profile_id == "beginner":
					v = Vector2(old.velocity).lerp(measured, float(profile_config.motion_smoothing))
				elif not normalized_motion and not object.has("velocity") and not object.has("vel"):
					v = measured
				if group == "bullets" and v.length() > 0.25 and Vector2(old.velocity).length() > 0.25:
					omega = clampf(Vector2(old.velocity).angle_to(v) / sample_dt, -2.2, 2.2)
					acceleration = clampf((v.length() - Vector2(old.velocity).length()) / sample_dt, -20.0, 20.0)
			else:
				omega = float(old.get("omega", 0.0))
				acceleration = float(old.get("acceleration", 0.0))
		if not v.is_finite():
			v = Vector2.ZERO
		v = v.limit_length(30.0)
		if profile_id == "beginner":
			v = v.snapped(Vector2.ONE * float(profile_config.velocity_step))
		if not _predict_curvature:omega=0.0;acceleration=0.0
		_seen[identity] = {"time": observed_time, "motion_time":sample_time, "pos": p, "velocity": v,
			"omega": omega, "acceleration": acceleration, "first_seen": first_seen}
		var item: Dictionary = object.duplicate()
		item.id = identity
		item.visible_age = observed_time - first_seen
		item.velocity = v
		item.omega = omega
		item.acceleration = acceleration
		item.normalized_motion=normalized_motion
		var estimated_age: float = age * float(profile_config.latency_compensation) if profile_id == "beginner" else age
		if normalized_motion:
			estimated_age=maxf(0.0,_motion_time-sample_time)* (float(profile_config.latency_compensation) if profile_id=="beginner" else 1.0)
		item.pos = _future_position(p, v, omega, acceleration, estimated_age)
		item.velocity = v.rotated(omega * estimated_age).normalized() * clampf(v.length() + acceleration * estimated_age, 0.0, 30.0)
		result.append(item)
	return result

func _future_world_elapsed(real_seconds:float)->float:
	# Integrate the known self-triggered slowdown, not any enemy future state.
	# Midpoint steps <= 1/120 s keep the smooth easing error small. This table
	# is built once per decision and shared by all projectile projections.
	if _focus_age<0.0:return real_seconds*_manual_world_scale
	var count:int=maxi(1,int(ceil(real_seconds*120.0)))
	var dt:float=real_seconds/float(count)
	var total:=0.0
	for i in range(count):
		var age:float=_focus_age+(float(i)+.5)*dt*_manual_world_scale
		var strength:=0.0
		if age<FocusClock.EASE_IN:strength=smoothstep(0.0,FocusClock.EASE_IN,age)
		elif age<FocusClock.EASE_IN+FocusClock.HOLD_SECONDS:strength=1.0
		elif age<FocusClock.TOTAL_SECONDS:strength=1.0-smoothstep(FocusClock.EASE_IN+FocusClock.HOLD_SECONDS,FocusClock.TOTAL_SECONDS,age)
		total+=minf(_manual_world_scale,lerpf(1.0,FocusClock.MIN_WORLD_SCALE,strength))*dt
	return total

func _exposure_fraction(step:int)->float:
	# Clip the swept segment at protection expiry. Checking only the slice's
	# endpoint would accidentally excuse a collision just after expiry.
	return clampf((_protection_remaining-float(step)*SLICE)/SLICE,0.0,1.0)

func _future_position(p: Vector2, v: Vector2, omega: float, acceleration: float, time: float) -> Vector2:
	# Midpoint quadrature is accurate for a short visible trajectory extrapolation;
	# it handles observed curvature without an oracle for later direction changes.
	if absf(omega) < 0.0001:
		# Once a slowing projectile reaches zero speed, it stays at its stopping
		# point. Integrating a negative speed beyond that point would falsely
		# send the predicted projectile backwards toward its observed origin.
		var moving_time: float = minf(time, v.length() / -acceleration) if acceleration < -0.0001 else time
		return p + v.normalized() * maxf(0.0, v.length() * moving_time + 0.5 * acceleration * moving_time * moving_time)
	var count: int = maxi(1, int(ceil(time / 0.075)))
	var step: float = time / float(count)
	var point := p
	for i in range(count):
		var t: float = (float(i) + 0.5) * step
		point += v.rotated(omega * t).normalized() * clampf(v.length() + acceleration * t, 0.0, 30.0) * step
	return point

## An intentional, short charged touch is an input choice, not a collision or
## shield override. It requires an already observed open aperture; no future
## window clock, enemy HP, script identity or unseen projectile is consulted.
func _steer_visible_core_contact(position:Vector2,player:Dictionary,bullets:Array[Dictionary],enemies:Array[Dictionary])->bool:
	var stats:Dictionary={"active":false,"reason":"not_advanced","projectiles_examined":0,"nearby_candidates":0,"motor_rollouts":0}
	_objective_diagnostics.core_contact=stats
	if profile_id!="advanced" or not bool(profile_config.get("core_contact_planning",false)):return false
	stats.reason="charge_not_full"
	if int(player.get("charge",0))<8:return false
	stats.reason="already_protected"
	if bool(player.get("focus_active",false)) or _focus_age>=0.0:return false
	stats.reason="respawn_or_blink"
	if not bool(player.get("attack_contact_ready",true)):return false
	var boss:Dictionary=_perceived.get("boss",{})
	var core:Dictionary=boss.get("core",{})
	stats.reason="no_observed_open_core"
	if not bool(boss.get("visible",false)) or core.is_empty():return false
	var aperture:Vector2=core.get("pos",Vector2.ZERO)
	var boss_pos:Vector2=boss.get("pos",aperture)
	# Keep a firing lane and ample body separation. The contact candidate is
	# always an observed projectile, never the boss or an aircraft collider.
	stats.reason="outside_safe_firing_lane"
	if position.y<boss_pos.y+3.0 or absf(position.x-aperture.x)>.7:return false
	stats.reason="no_reachable_visible_projectile"
	var best:=Vector2.ZERO
	var best_velocity:=Vector2.ZERO
	var best_cost:=INF
	var nearby:Array[Dictionary]=[]
	for bullet:Dictionary in bullets:
		stats.projectiles_examined+=1
		if float(bullet.get("visible_age",0.0))<.10:continue
		var point:Vector2=bullet.pos
		if point.distance_to(position)>1.25 or absf(float(bullet.get("omega",0.0)))>1.0:continue
		nearby.append(bullet)
	stats.nearby_candidates=nearby.size()
	# Bounded planning work even in a dense aperture attack. Ranking is only
	# distance to our own position; no hidden projectile identities or outcomes.
	nearby.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return Vector2(a.pos).distance_squared_to(position)<Vector2(b.pos).distance_squared_to(position))
	var budget:int=clampi(int(profile_config.get("core_contact_candidates",12)),1,12)
	stats.considered_candidates=mini(nearby.size(),budget)
	for bullet:Dictionary in nearby.slice(0,budget):
		var point:Vector2=bullet.pos
		var motion:Vector2=bullet.get("velocity",Vector2.ZERO)
		var scale:float=_manual_world_scale if bool(bullet.get("normalized_motion",false)) else 1.0
		for contact_time:float in [.10,.20,.30]:
			var guess:Vector2=_future_position(point,motion,float(bullet.get("omega",0.0)),float(bullet.get("acceleration",0.0)),contact_time*scale)
			if guess.distance_to(position)>1.1 or absf(guess.x-aperture.x)>.36:continue
			if guess.y<boss_pos.y+3.0 or _clamp_point(guess,.35)!=guess:continue
			for gain:float in [1.0,1.5,2.0]:
				stats.motor_rollouts+=1
				var wanted:Vector2=((guess-position)/contact_time*gain).limit_length(MAX_SPEED)
				var motor:Vector2=velocity
				var predicted:Vector2=position
				var steps:int=roundi(contact_time*60.0)
				for step in range(steps):
					motor=motor.move_toward(_wall_braking(predicted,wanted),ACCELERATION/60.0)
					predicted+=motor/60.0
				var contact_radius:float=_player_radius+float(bullet.get("radius",.12))
				if predicted.distance_to(guess)>contact_radius*.85:continue
				var body_clear:=true
				for enemy:Dictionary in enemies:
					var body:Vector2=enemy.pos
					var body_radius:float=float(enemy.get("radius",.66))+_player_radius+.3
					var end:Vector2=body+Vector2(enemy.get("velocity",Vector2.ZERO))*contact_time
					if _segment_distance(position,predicted,body,end)<body_radius:body_clear=false;break
				if not body_clear:continue
				var cost:float=contact_time+predicted.distance_squared_to(guess)+absf(guess.x-aperture.x)*.4
				if cost<best_cost:best_cost=cost;best=guess;best_velocity=wanted
	if not is_finite(best_cost):return false
	target_position=best;target_velocity=Vector2.ZERO;target_kind="charged_core_contact"
	desired_velocity=best_velocity
	stats.active=true;stats.reason="reachable_projectile_contact";stats.target=best;stats.charge=int(player.charge);stats.source="delayed_visible_projectile"
	return true

func _future_points(p:Vector2,v:Vector2,omega:float,acceleration:float,times:PackedFloat64Array=PackedFloat64Array())->PackedVector2Array:
	# Cache only exactly identical quadrature step sizes. Prefix additions stay
	# in original order, including the floating-point ceil/time edge cases.
	var out:=PackedVector2Array()
	if absf(omega)<.0001:
		var speed:float=v.length()
		var direction:Vector2=v.normalized()
		for n in range(_slices+1):
			var time:float=float(n)*SLICE if times.is_empty() else times[n]
			var moving_time:float=minf(time,speed/-acceleration) if acceleration<-.0001 else time
			out.append(p+direction*maxf(0.0,speed*moving_time+.5*acceleration*moving_time*moving_time))
		return out
	var cached:Dictionary={}
	for n in range(_slices+1):
		var time:float=float(n)*SLICE if times.is_empty() else times[n]
		var count:int=maxi(1,int(ceil(time/.075)))
		var dt:float=time/float(count)
		var prefix:Array=cached.get(dt,[p])
		for i in range(prefix.size()-1,count):
			var t:float=(float(i)+.5)*dt
			prefix.append(Vector2(prefix[-1])+v.rotated(omega*t).normalized()*clampf(v.length()+acceleration*t,0.0,30.0)*dt)
		cached[dt]=prefix
		out.append(prefix[count])
	return out

func _choose_objective(position: Vector2, player: Dictionary, enemies: Array[Dictionary], scenery: Array[Dictionary], drops: Array[Dictionary]) -> void:
	_objective_diagnostics={"visible_targets":enemies.size()+scenery.size(),"outside_view":0,"closing_window":0,"candidates":[]}
	var best_score := -INF
	var best := Vector2(clampf(position.x, -3.6, 3.6), 7.2)
	var best_motion := Vector2.ZERO
	var best_id := ""
	var best_kind := "hold"
	var targets: Array[Dictionary] = []
	targets.append_array(enemies)
	targets.append_array(scenery)
	if profile_id == "beginner":
		targets = targets.filter(func(item: Dictionary) -> bool: return bool(item.get("attention_objective", false)))
	_aim_targets = targets if profile_id=="advanced" else targets.slice(0,_max_aim_targets)
	for target: Dictionary in targets:
		var p: Vector2 = target.pos
		var v: Vector2 = target.velocity
		var radius: float = float(target.get("radius", 0.45))
		if p.y > _bounds.end.y + radius or absf(p.x) > _bounds.end.x + 1.0:
			_objective_diagnostics.outside_view+=1
			continue
		var flight_time: float = maxf(0.0, position.y - p.y) / (23.0 + maxf(-10.0, v.y))
		var aim_x: float = clampf(p.x + v.x * minf(0.85, flight_time + 0.14) * _aim_lead, _bounds.position.x + 0.12, _bounds.end.x - 0.12)
		var remaining := 8.0
		if v.y > 0.2:
			remaining = minf(remaining, (9.6 - p.y) / v.y)
		elif v.y < -0.4:
			remaining = minf(remaining, (p.y + 12.0) / -v.y)
		if absf(v.x) > 0.4:
			var x_edge: float = 6.0 if v.x > 0.0 else -6.0
			remaining = minf(remaining, maxf(0.1, (x_edge - p.x) / v.x))
		var travel: float = absf(aim_x - position.x) / MAX_SPEED
		# Advanced planning abandons a visibly escaping target if there is no
		# time left to reach the near edge of its visible firing lane. The old
		# extra .30s buffer could discard a shot already within silhouette range.
		# Chasing an impossible shot paints us into the rear
		# edge without enough time for even one ordinary shot to arrive.
		if profile_id == "advanced" and remaining <= maxf(0.0, travel - radius / MAX_SPEED) + flight_time:
			_objective_diagnostics.closing_window+=1
			continue
		var urgency: float = 10.0 / maxf(0.35, remaining - travel - flight_time)
		var score: float = 8.0 + urgency - travel * 1.6
		if not str(target.id).begins_with("scenery:"):
			score += minf(7.0, float(target.get("visible_age", 0.0)) * 1.2)
			if radius > 0.60:
				score += 4.0
		# Existing straight shots continue travelling: hold the lane until a visible
		# disappearance, with modest stickiness rather than health-based last hits.
		if str(target.id) == _target_id:
			score += 3.0 if elapsed - _target_since < 0.55 else 1.4
		if str(target.id).begins_with("scenery:"):
			score += 1.2 # Homing rounds do not select passive facilities.
		# A broad lane naturally works through several aligned targets.
		for other: Dictionary in targets:
			if absf(Vector2(other.pos).x - aim_x) < radius + 0.2:
				score += 0.5
		_objective_diagnostics.candidates.append({"id":str(target.id),"remaining":remaining,"travel":travel,"flight":flight_time,"score":score})
		if score > best_score:
			best_score = score
			best_id = str(target.id)
			best_kind = "scenery" if best_id.begins_with("scenery:") else "enemy"
			best = Vector2(aim_x, clampf(maxf(4.2, p.y + 2.2), 3.0, _bounds.end.y - 0.2))
			best_motion = Vector2(v.x, v.y if p.y + 2.2 > 4.2 else 0.0)
	var power: int = int(player.get("power", 1))
	var maximum_power: int = int(player.get("max_power", 5))
	if power < maximum_power:
		for drop: Dictionary in drops:
			var p: Vector2 = drop.pos
			if p.y > _bounds.end.y + 0.5 or p.y < _bounds.position.y - 1.5:
				continue
			var distance: float = position.distance_to(p)
			# Power growth is essential to later kill coverage. Approach the visible
			# pickup's magnet radius, rather than racing directly through its centre.
			var pickup_value: float = (28.0 if power < 3 else 18.0) if profile_id == "advanced" else (22.0 if power < 3 else 13.0)
			var score: float = pickup_value - distance * 1.45
			if str(drop.id) == _target_id:
				score += 2.0
			if score > best_score:
				best_score = score
				best_id = str(drop.id)
				best_kind = "power"
				best = p + Vector2(0, 0.7)
				best_motion = Vector2(drop.velocity) * 0.25
	var boss: Dictionary = _perceived.get("boss", {})
	var core: Dictionary = boss.get("core", {}) if bool(boss.get("visible", false)) else {}
	if not core.is_empty() and (_max_aim_targets==0 or _aim_targets.size()<_max_aim_targets):
		# Respect the profile's simultaneous aim-target budget.
		# A delayed visual firing opportunity, not a forecast of opening/closing.
		# No privileged velocity or perfect intercept: aim at the last seen center.
		_aim_targets.append({"id":"boss_core","pos":core.pos,"radius":float(core.radius),"velocity":Vector2.ZERO})
	if best_id.is_empty() and bool(boss.get("visible", false)):
		var boss_pos: Vector2 = boss.get("pos", Vector2.ZERO)
		var aim_pos: Vector2 = core.get("pos", boss_pos)
		best = Vector2(aim_pos.x, maxf(7.0, boss_pos.y + 3.0))
		best_id = "boss" if core.is_empty() else "boss_core"
		best_kind = "boss" if core.is_empty() else "boss_core"
	if best_id != _target_id:
		_target_id = best_id
		_target_since = elapsed
	target_position = _clamp_point(best, 0.12)
	target_velocity = best_motion
	target_kind = best_kind
	_objective_diagnostics.selected={"id":best_id,"kind":best_kind,"score":best_score if is_finite(best_score) else 0.0}

func _project_hazards(position: Vector2, bullets: Array[Dictionary], enemies: Array[Dictionary]) -> Array[Dictionary]:
	var hazards: Array[Dictionary] = []
	var margin:float=float(profile_config.get("safety_margin",0.055 if bool(_perceived.get("boss", {}).get("visible",false)) else 0.12))
	for bullet: Dictionary in bullets:
		var speed: float = Vector2(bullet.velocity).length()
		var radius: float = _player_radius + float(bullet.get("radius", 0.12))
		# A reachability sphere is conservative even if the bullet curves toward us.
		if position.distance_to(bullet.pos) > (MAX_SPEED + speed + 20.0 * _horizon) * _horizon + radius + 0.4:
			continue
		var points := PackedVector2Array()
		if profile_id=="advanced":points=_future_points(bullet.pos,bullet.velocity,float(bullet.omega),float(bullet.acceleration),_world_future_times if bool(bullet.get("normalized_motion",false)) else PackedFloat64Array())
		else:
			for step in range(_slices + 1):
				points.append(_future_position(bullet.pos, bullet.velocity, float(bullet.omega), float(bullet.acceleration), _world_future_times[step] if bool(bullet.get("normalized_motion",false)) else float(step) * SLICE))
		# Advanced sequence planning can deliberately use a narrow observed
		# gap. The former ordinary .12 padding falsely sealed many legal lanes;
		# collision geometry and lower-profile caution remain unchanged.
		hazards.append({"points": points, "radius": radius + margin, "body": false})
	for enemy: Dictionary in enemies:
		if bool(enemy.get("ground", false)):
			continue
		var p: Vector2 = enemy.pos
		if position.distance_to(p) > 16.0:
			continue
		var points := PackedVector2Array()
		for step in range(_slices + 1):
			points.append(p + Vector2(enemy.velocity) * float(step) * SLICE)
		hazards.append({"points": points, "radius": 0.43, "body": true})
	return hazards

func _project_lasers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for beam: Dictionary in _perceived.get("lasers", []):
		if not bool(beam.get("active", false)) and not bool(beam.get("warning", false)):
			continue
		var origin: Vector2 = beam.get("origin", Vector2(float(beam.get("x", 0.0)), float(beam.get("z_from", -12.0))))
		if profile_id == "beginner": origin = _coarse_position(origin)
		var direction: Vector2 = Vector2(beam.get("direction", Vector2.DOWN)).normalized()
		var length: float = float(beam.get("length", float(beam.get("z_to", 12.0)) - origin.y))
		var activation_in := 0.0
		if bool(beam.get("warning", false)) and beam.has("charge") and bool(profile_config.get("estimate_laser_charge", true)):
			var key: String = str(beam.get("id", origin))
			var charge: float = clampf(float(beam.charge), 0.0, 1.0)
			var old: Dictionary = _laser_tracks.get(key, {})
			var rates: Array = old.get("rates", []).duplicate()
			var rate := 1.0
			if not old.is_empty() and observed_time - float(old.time) > 0.02:
				rates.append(maxf(0.0, (charge - float(old.charge)) / (observed_time - float(old.time))))
				if rates.size() > 4: rates.pop_front()
				if rates.size() >= 3:
					rate = 0.25
					for measured: float in rates: rate = maxf(rate, measured)
			if bool(_perceived.get("player", {}).get("focus_active", false)):
				rate = maxf(rate, 1.0)
			activation_in = maxf(0.0, (1.0 - charge) / maxf(rate, 0.25) - (elapsed - observed_time) - 0.20)
			_laser_tracks[key] = {"charge": charge, "time": observed_time, "rates": rates}
		result.append({"activation_in": activation_in, "from": origin, "to": origin + direction * length,
			"radius": float(beam.get("width", 0.44)) * 0.5 + _player_radius + 0.10,
			"active": bool(beam.get("active", false))})
	return result

func _prepare_evaluation_inputs(hazards:Array[Dictionary])->Dictionary:
	var points:Array[PackedVector2Array]=[]
	var radii:=PackedFloat64Array()
	var collision_costs:=PackedFloat64Array()
	for hazard:Dictionary in hazards:
		points.append(hazard.points)
		radii.append(float(hazard.radius))
		collision_costs.append(8000.0 if profile_id=="advanced" and bool(hazard.body) else 1000000.0)
	return {"points":points,"radii":radii,"collision_costs":collision_costs}

func _evaluate(position: Vector2, candidate: Vector2, hazards: Array[Dictionary], beams: Array[Dictionary], stop_after: float = HORIZON, prepared:Dictionary={}) -> Vector3:
	if prepared.is_empty():prepared=_prepare_evaluation_inputs(hazards)
	var all_points:Array[PackedVector2Array]=prepared.points
	var radii:PackedFloat64Array=prepared.radii
	var collision_costs:PackedFloat64Array=prepared.collision_costs
	var p := position
	var motor := velocity
	var score := 0.0
	var clearance := INF
	var prefix_score := 0.0
	var boss: Dictionary = _perceived.get("boss", {})
	var boss_visible: bool = bool(boss.get("visible", false))
	var boss_pos: Vector2 = boss.get("pos", Vector2.ZERO)
	var sampled_danger: bool = bool(profile_config.get("sampled_danger", false))
	for step in range(_slices):
		var previous := p
		# Three 25ms motor substeps keep acceleration effects in the rollout.
		for substep in range(3):
			var wanted: Vector2 = candidate if float(step) * SLICE < stop_after else Vector2.ZERO
			if _rollout_follow:
				var at: float = (float(step) + float(substep) / 3.0) * SLICE
				wanted = ((_clamp_point(_follow_goal + _follow_motion * at, 0.12) - p) / 0.20 + _follow_motion).limit_length(MAX_SPEED)
			motor = motor.move_toward(_wall_braking(p, wanted), ACCELERATION * SLICE / 3.0)
			p = _clamp_point(p + motor * SLICE / 3.0, 0.0)
		var time: float = float(step + 1) * SLICE
		var time_weight: float = 1.0 - 0.45 * time / _horizon
		var protected_fraction:float=_exposure_fraction(step)
		for hazard_index in range(all_points.size()):
			var points: PackedVector2Array = all_points[hazard_index]
			var relative0: Vector2 = points[step] - previous
			var relative1: Vector2 = points[step + 1] - p
			if protected_fraction>0.0 and not bool(hazards[hazard_index].body):
				var fraction:float=protected_fraction
				if fraction>=1.0:
					var protected_gap:float=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,relative0,relative1).length()-radii[hazard_index]
					score+=maxf(0.0,.35-protected_gap)*10.0*time_weight
					continue
				relative0=relative0.lerp(relative1,fraction)
			var closest: Vector2 = relative1 if sampled_danger else Geometry2D.get_closest_point_to_segment(Vector2.ZERO, relative0, relative1)
			var gap: float = closest.length() - radii[hazard_index]
			clearance = minf(clearance, gap)
			if gap < 0.0:
				# Airframe contact costs firepower under the actual V58 rules;
				# bullets cost a life. A visible body is still expensive to touch,
				# but must not herd the pilot into a lethal projectile instead.
				var collision_cost: float = collision_costs[hazard_index]
				score += collision_cost * time_weight + minf(1.0, -gap) * collision_cost * 0.1
			elif gap < 0.35:
				score += pow(1.0 - gap / 0.35, 2.0) * 100.0 * time_weight
		for beam: Dictionary in beams:
			if time < float(beam.get("activation_in", 0.0)): continue
			# Current and announced columns are both avoided; a human can see the
			# warning but does not need the hidden activation countdown to act.
			var fraction:float=protected_fraction
			if fraction>=1.0:
				score+=maxf(0.0,.2-(_segment_distance(previous,p,beam.from,beam.to)-float(beam.radius)))*10.0*time_weight
				continue
			fraction=maxf(fraction,clampf((float(beam.get("activation_in",0.0))-float(step)*SLICE)/SLICE,0.0,1.0))
			var line_gap: float = _segment_distance((previous.lerp(p,fraction) if fraction>0.0 else previous), p, beam.from, beam.to) - float(beam.radius)
			clearance = minf(clearance, line_gap)
			if line_gap < 0.0:
				score += (1000000.0 if bool(beam.active) else 160000.0) * time_weight
			elif line_gap < 0.2:
				score += (0.2 - line_gap) * 100.0
		if boss_visible:
			if absf(p.x - boss_pos.x) < 2.35 and absf(p.y - boss_pos.y) < 1.42:
				score += 2000000.0 * time_weight
		var goal: Vector2 = p - _clamp_point(target_position + target_velocity * time, 0.12)
		score += (goal.x * goal.x * 1.9 + goal.y * goal.y * (1.5 if target_kind == "power" else 0.75)) * SLICE * 5.0
		for actor: Dictionary in _aim_targets:
			var actor_pos: Vector2 = Vector2(actor.pos) + Vector2(actor.velocity) * time
			if actor_pos.y > p.y - 0.45:
				continue
			var flight: float = (p.y - actor_pos.y - 0.52) / maxf(10.0, 23.0 + Vector2(actor.velocity).y)
			var intercept_x: float = actor_pos.x + Vector2(actor.velocity).x * flight * _aim_lead
			var lane_gap: float = absf(p.x - intercept_x) / (float(actor.get("radius", 0.56)) + 0.15)
			var aim_weight: float = 40.0 * (0.20 if target_kind == "power" else 1.0)
			score -= exp(-lane_gap * lane_gap) * aim_weight * SLICE
		# Keep useful elbow room instead of slowly painting oneself into an edge.
		var wall_gap: float = minf(p.x - _bounds.position.x, _bounds.end.x - p.x)
		if wall_gap < 0.28:
			score += (0.28 - wall_gap) * 12.0
		if profile_id == "advanced" and not hazards.is_empty():
			# Preserve room for the next observed wave on both sides and behind.
			# This is a soft movement preference, never an altered playfield.
			score += pow(maxf(0.0, 1.1-wall_gap), 2.0) * 90.0 * SLICE
			var rear_gap: float = _bounds.end.y-p.y
			score += pow(maxf(0.0, 1.4-rear_gap), 2.0) * 160.0 * SLICE
		if step == 3: prefix_score = score
	# Reversals and arbitrary motion changes are costly only after safety/objective.
	score += candidate.distance_squared_to(desired_velocity) * 0.035
	score += candidate.length_squared() * 0.008
	return Vector3(score, clearance, prefix_score)

func _segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(a.distance_to(Geometry2D.get_closest_point_to_segment(a, c, d)),
		b.distance_to(Geometry2D.get_closest_point_to_segment(b, c, d))),
		minf(c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)),
		d.distance_to(Geometry2D.get_closest_point_to_segment(d, a, b))))

func _clamp_point(point: Vector2, margin: float) -> Vector2:
	return Vector2(clampf(point.x, _bounds.position.x + margin, _bounds.end.x - margin),
		clampf(point.y, _bounds.position.y + margin, _bounds.end.y - margin))

func _wall_braking(position: Vector2, wanted: Vector2) -> Vector2:
	if profile_id=="advanced":
		var safe:=wanted
		for axis in range(2):
			if wanted[axis]>=0.0:
				var space:float=maxf(0.0,_bounds.end[axis]-position[axis]-.08)
				if space<1.1:safe[axis]=minf(wanted[axis],sqrt(2.0*ACCELERATION*space))
			else:
				var space:float=maxf(0.0,position[axis]-_bounds.position[axis]-.08)
				if space<1.1:safe[axis]=maxf(wanted[axis],-sqrt(2.0*ACCELERATION*space))
		return safe
	var safe := wanted
	for axis in range(2):
		var low: float = sqrt(2.0 * ACCELERATION * maxf(0.0, position[axis] - _bounds.position[axis] - 0.08))
		var high: float = sqrt(2.0 * ACCELERATION * maxf(0.0, _bounds.end[axis] - position[axis] - 0.08))
		safe[axis] = clampf(safe[axis], -low, high)
	return safe

func _plan_action_sequences(position: Vector2, hazards: Array[Dictionary], beams: Array[Dictionary]) -> Dictionary:
	# Five genuine motor segments, with turns and braking between them. Every
	# path starts from the current acceleration-limited velocity; no teleport,
	# future spawn schedule or live game object enters the planner.
	var planner_started:int=Time.get_ticks_usec()
	_build_sequence_grid(hazards,position)
	var grid_usec:int=Time.get_ticks_usec()-planner_started
	var rollout_usec:=0;var sort_usec:=0
	var width:int=int(profile_config.get("beam_width",8))
	var segment_steps:int=int(profile_config.get("segment_slices",4))
	var direction_choices:Array[Vector2]=[]
	for speed:float in [MAX_SPEED,3.8]:
		var directions:int=int(profile_config.get("sequence_full_directions",16) if speed==MAX_SPEED else profile_config.get("sequence_fine_directions",16))
		for index in range(directions):direction_choices.append(Vector2.from_angle(TAU*float(index)/float(directions))*speed)
	_sequence_goals.clear()
	_sequence_aim.clear()
	_sequence_times.clear();_sequence_discounts.clear()
	_sequence_beam_from.clear();_sequence_beam_to.clear();_sequence_beam_radius.clear()
	_sequence_beam_activation.clear();_sequence_beam_active.clear()
	var boss:Dictionary=_perceived.get("boss",{})
	_sequence_boss_visible=bool(boss.get("visible",false))
	_sequence_boss_pos=boss.get("pos",Vector2.ZERO)
	for beam:Dictionary in beams:
		_sequence_beam_from.append(beam.from);_sequence_beam_to.append(beam.to)
		_sequence_beam_radius.append(float(beam.radius))
		_sequence_beam_activation.append(float(beam.get("activation_in",0.0)))
		_sequence_beam_active.append(1 if bool(beam.active) else 0)
	for step in range(_slices):
		var time:float=float(step+1)*SLICE
		_sequence_times.append(time);_sequence_discounts.append(1.0-.45*time/_horizon)
		_sequence_goals.append(_clamp_point(target_position+target_velocity*(float(step+1)*SLICE),.12))
		var lanes:Array=[]
		for actor:Dictionary in _aim_targets:
			var ap:Vector2=Vector2(actor.pos)+Vector2(actor.velocity)*float(step+1)*SLICE
			var av:Vector2=actor.velocity
			lanes.append(Vector4(ap.x,ap.y,av.x/maxf(10.0,23.0+av.y),1.0/(float(actor.get("radius",.56))+.15)))
		_sequence_aim.append(lanes)
	var frontier:Array[Dictionary]=[{"pos":position,"motor":velocity,"first":Vector2.ZERO,"last":desired_velocity,"score":0.0,"risk":0.0,"clearance":INF}]
	var expanded:=0
	for start in range(0,_slices,segment_steps):
		var next:Array[Dictionary]=[]
		var segment_started:=Time.get_ticks_usec()
		var incumbents:Array[Dictionary]=[]
		var cutoff:float=INF
		for path:Dictionary in frontier:
			var goal:Vector2=_clamp_point(target_position+target_velocity*float(start)*SLICE,.12)
			var aim:Vector2=((goal-Vector2(path.pos))/.40+target_velocity).limit_length(MAX_SPEED)
			var choices:Array[Vector2]=[Vector2.ZERO,Vector2(path.last),aim,aim*.5]
			choices.append_array(direction_choices)
			var tried:Dictionary={}
			for wanted:Vector2 in choices:
				# Identical motor requests yield identical rollouts; retain the
				# first request so stable tie ordering is unchanged.
				if tried.has(wanted):continue
				tried[wanted]=true
				var branch:Dictionary=_sequence_segment(path,wanted,start,mini(segment_steps,_slices-start),hazards,beams,cutoff)
				expanded+=1
				if branch.is_empty():continue
				if start==0:branch.first=wanted
				next.append(branch)
				var total:float=branch.total
				var bp:Vector2=branch.pos;var bv:Vector2=branch.motor
				var cell:=Vector3i(int(floor(bp.x/.65)),int(floor(bp.y/.65)),int(floor((bv.angle()+PI)/(PI*.5))))
				branch.cell=cell
				var improved:bool=true
				for i in range(incumbents.size()):
					if incumbents[i].cell==cell:
						if float(incumbents[i].total)<=total:improved=false
						else:incumbents.remove_at(i)
						break
				if improved and (incumbents.size()<width or total<cutoff):
					var at:=0
					while at<incumbents.size() and float(incumbents[at].total)<=total:at+=1
					incumbents.insert(at,{"cell":cell,"total":total})
					if incumbents.size()>width:incumbents.pop_back()
					if incumbents.size()==width:cutoff=float(incumbents[-1].total)
		rollout_usec+=Time.get_ticks_usec()-segment_started
		var sort_started:=Time.get_ticks_usec()
		next.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return float(a.total)<float(b.total))
		frontier.clear()
		var cells:Dictionary={}
		for path:Dictionary in next:
			# Keep spatial AND momentum diversity: arriving at the same point
			# while braking is different from arriving at maximum lateral speed.
			var p:Vector2=path.pos;var v:Vector2=path.motor
			var key:Vector3i=path.cell
			if cells.has(key):continue
			cells[key]=true;frontier.append(path)
			if frontier.size()>=width:break
		sort_usec+=Time.get_ticks_usec()-sort_started
	# A narrow beam can discard an escape prefix before warning/protection
	# expiry makes it lethal. Compare bounded COMPLETE escape routes only
	# when the ordinary search already predicts a hit. No retained execution.
	var best:Dictionary=frontier[0]
	var escape_started:int=Time.get_ticks_usec()
	var escape_count:=0
	if float(best.risk)>0.0 and not beams.is_empty():
		var gaps:Array[Vector2]=_visible_laser_escape_gaps(position,beams)
		gaps.sort_custom(func(a:Vector2,b:Vector2)->bool:return absf((a.x+a.y)*.5-position.x)<absf((b.x+b.y)*.5-position.x))
		for gap_index in range(mini(gaps.size(),width)):
			var gap:Vector2=gaps[gap_index]
			var goal:=Vector2((gap.x+gap.y)*.5,position.y)
			var path:Dictionary={"pos":position,"motor":velocity,"first":Vector2.ZERO,"last":desired_velocity,"score":0.0,"risk":0.0,"clearance":INF}
			escape_count+=1
			for start in range(0,_slices,segment_steps):
				# Same goal-request rule and original scorer as ordinary expansion.
				# Only a complete incumbent supplies this safe nonnegative bound.
				var wanted:Vector2=((goal-Vector2(path.pos))/.40).limit_length(MAX_SPEED)
				path=_sequence_segment(path,wanted,start,mini(segment_steps,_slices-start),hazards,beams,float(best.total))
				expanded+=1
				if path.is_empty():break
				if start==0:path.first=wanted
			if not path.is_empty() and float(path.total)<float(best.total):best=path
	var escape_usec:int=Time.get_ticks_usec()-escape_started
	_attention_diagnostics={"projection_usec":0,"grid_usec":grid_usec,"rollout_usec":rollout_usec,"sort_usec":sort_usec,"planner":"visible_motor_sequences","clearance_is_lower_bound":true,"expanded_segments":expanded,"beam_width":width,"horizon":_horizon,"escape_routes":escape_count,"escape_usec":escape_usec,"planner_usec":Time.get_ticks_usec()-planner_started}
	return best

func _visible_laser_escape_gaps(position:Vector2,beams:Array[Dictionary])->Array[Vector2]:
	# Visible, already projected geometry proposes targets only. The original
	# full-horizon scorer still checks every bullet/beam, expiry and y drift.
	var intervals:Array[Vector2]=[]
	var covered:=false
	for beam:Dictionary in beams:
		var a:Vector2=beam.from;var b:Vector2=beam.to;var radius:float=beam.radius
		if absf(a.x-b.x)>.001:continue
		if position.y<minf(a.y,b.y)-radius or position.y>maxf(a.y,b.y)+radius:continue
		var interval:=Vector2(a.x-radius,a.x+radius)
		intervals.append(interval)
		covered=covered or (position.x>=interval.x and position.x<=interval.y)
	var gaps:Array[Vector2]=[]
	if not covered:return gaps
	intervals.sort_custom(func(a:Vector2,b:Vector2)->bool:return a.x<b.x)
	var edge:float=_bounds.position.x
	for interval:Vector2 in intervals:
		if interval.x>edge and edge<_bounds.end.x:gaps.append(Vector2(edge,minf(interval.x,_bounds.end.x)))
		edge=maxf(edge,interval.y)
	if edge<_bounds.end.x:gaps.append(Vector2(edge,_bounds.end.x))
	return gaps

func _sequence_segment(path:Dictionary, wanted:Vector2, first_step:int, count:int, hazards:Array[Dictionary], beams:Array[Dictionary],cutoff:float=INF)->Dictionary:
	var p:Vector2=path.pos
	var motor:Vector2=path.motor
	var cost:float=path.score
	var risk:float=path.risk
	var clearance:float=path.clearance
	var x0:float=_bounds.position.x;var x1:float=_bounds.end.x
	var y0:float=_bounds.position.y;var y1:float=_bounds.end.y
	var radii:PackedFloat64Array=_sequence_radii;var bodies:PackedByteArray=_sequence_bodies
	var goals:Array[Vector2]=_sequence_goals
	var goal_y_weight:float=1.5 if target_kind=="power" else .75
	var boss_visible:bool=_sequence_boss_visible
	var boss_pos:Vector2=_sequence_boss_pos
	for step in range(first_step,first_step+count):
		var previous:=p
		for substep in range(3):
			var safe:=wanted
			var space_x:float=maxf(0.0,x1-p.x-.08) if wanted.x>=0.0 else maxf(0.0,p.x-x0-.08)
			var space_y:float=maxf(0.0,y1-p.y-.08) if wanted.y>=0.0 else maxf(0.0,p.y-y0-.08)
			if space_x<1.1:safe.x=minf(wanted.x,sqrt(2.0*ACCELERATION*space_x)) if wanted.x>=0.0 else maxf(wanted.x,-sqrt(2.0*ACCELERATION*space_x))
			if space_y<1.1:safe.y=minf(wanted.y,sqrt(2.0*ACCELERATION*space_y)) if wanted.y>=0.0 else maxf(wanted.y,-sqrt(2.0*ACCELERATION*space_y))
			motor=motor.move_toward(safe,ACCELERATION*SLICE/3.0)
			p=p+motor*SLICE/3.0
			p=Vector2(clampf(p.x,x0,x1),clampf(p.y,y0,y1))
		var time:float=_sequence_times[step]
		var discount:float=_sequence_discounts[step]
		var protected_fraction:float=_exposure_fraction(step)
		var starts:PackedVector2Array=_sequence_starts[step];var ends:PackedVector2Array=_sequence_ends[step]
		for hazard_index:int in _sequence_candidates(step,previous,p):
			var relative0:Vector2=starts[hazard_index]-previous
			var relative1:Vector2=ends[hazard_index]-p
			if protected_fraction>0.0 and bodies[hazard_index]==0:
				var fraction:float=protected_fraction
				if fraction>=1.0:
					var protected_gap:float=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,relative0,relative1).length()-radii[hazard_index]
					cost+=maxf(0.0,.35-protected_gap)*10.0*discount
					continue
				relative0=relative0.lerp(relative1,fraction)
			# Axis-separation proof outside the entire soft-risk swept capsule.
			# Clearance is a conservative lower bound for these skipped pairs;
			# it is diagnostic only and never feeds movement or search scoring.
			var soft_radius:float=radii[hazard_index]+.35
			if minf(relative0.x,relative1.x)>soft_radius or maxf(relative0.x,relative1.x)<-soft_radius or minf(relative0.y,relative1.y)>soft_radius or maxf(relative0.y,relative1.y)<-soft_radius:
				clearance=minf(clearance,.35)
				continue
			var gap:float=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,relative0,relative1).length()-radii[hazard_index]
			clearance=minf(clearance,gap)
			if gap<0.0:
				# Earliest predicted lethal contact dominates later uncertainty.
				# A body remains avoidable/costly but never outranks saving a life.
				if bodies[hazard_index]!=0:cost+=8000.0*discount
				else:risk=maxf(risk,10000000.0*(2.0-time/_horizon))
			elif gap<.35:cost+=pow(1.0-gap/.35,2.0)*100.0*discount
			# Risk is a maximum and every cost is nonnegative; there is no
			# reason to finish testing an already dominated partial branch.
			if cost+risk>cutoff:return {}
		for beam_index in range(_sequence_beam_from.size()):
			if time<_sequence_beam_activation[beam_index]:continue
			var fraction:float=protected_fraction
			if fraction>=1.0:
				cost+=maxf(0.0,.2-(_segment_distance(previous,p,_sequence_beam_from[beam_index],_sequence_beam_to[beam_index])-_sequence_beam_radius[beam_index]))*10.0*discount
				continue
			fraction=maxf(fraction,clampf((_sequence_beam_activation[beam_index]-float(step)*SLICE)/SLICE,0.0,1.0))
			var gap:float=_segment_distance((previous.lerp(p,fraction) if fraction>0.0 else previous),p,_sequence_beam_from[beam_index],_sequence_beam_to[beam_index])-_sequence_beam_radius[beam_index]
			clearance=minf(clearance,gap)
			if gap<0.0:risk=maxf(risk,(10000000.0 if _sequence_beam_active[beam_index]!=0 else 1600000.0)*(2.0-time/_horizon))
			elif gap<.2:cost+=(.2-gap)*100.0
		if boss_visible and absf(p.x-boss_pos.x)<2.35 and absf(p.y-boss_pos.y)<1.42:cost+=16000.0*discount
		var goal:Vector2=p-goals[step]
		cost+=(goal.x*goal.x*1.9+goal.y*goal.y*goal_y_weight)*SLICE*5.0
		# A missed visible firing opportunity is a nonnegative cost, so the
		# strict branch bound remains valid. Targets behind us cost the full
		# opportunity rather than rewarding a retreat past their firing window.
		for lane:Vector4 in _sequence_aim[step]:
			var benefit:=0.0
			if lane.y<p.y-.45:
				var dx:float=(p.x-lane.x-lane.z*(p.y-lane.y-.52))*lane.w
				benefit=exp(-dx*dx)
			cost+=(1.0-benefit)*40.0*SLICE
		var wall_gap:float=minf(p.x-x0,x1-p.x)
		cost+=pow(maxf(0.0,1.1-wall_gap),2.0)*90.0*SLICE
		cost+=pow(maxf(0.0,1.4-(y1-p.y)),2.0)*160.0*SLICE
		# Every remaining term is nonnegative. A strict lower bound above
		# width distinct completed cells can never enter the next frontier.
		if cost+risk>cutoff:return {}
	cost+=wanted.distance_squared_to(Vector2(path.last))*.035
	cost+=wanted.length_squared()*.008
	return {"pos":p,"motor":motor,"first":path.first,"last":wanted,"score":cost,"risk":risk,"clearance":clearance,"total":cost+risk}

func _build_sequence_grid(hazards:Array[Dictionary],position:Vector2=Vector2.INF)->void:
	_sequence_grid.clear();_sequence_starts.clear();_sequence_ends.clear();_sequence_radii.clear();_sequence_bodies.clear()
	_sequence_query_cache.clear();_sequence_marks.resize(hazards.size());_sequence_marks.fill(0);_sequence_serial=0
	# Flatten the bounded playfield instead of hashing thousands of Vector2i keys.
	# The extra .7 border also supports swept diagnostic queries beyond an edge.
	_sequence_grid_origin=Vector2i(int(floor((_bounds.position.x-.7)/SEQUENCE_CELL)),int(floor((_bounds.position.y-.7)/SEQUENCE_CELL)))
	var last:=Vector2i(int(floor((_bounds.end.x+.7)/SEQUENCE_CELL)),int(floor((_bounds.end.y+.7)/SEQUENCE_CELL)))
	_sequence_grid_size=last-_sequence_grid_origin+Vector2i.ONE
	var projected_points:Array[PackedVector2Array]=[]
	for hazard:Dictionary in hazards:
		_sequence_radii.append(float(hazard.radius));_sequence_bodies.append(1 if bool(hazard.body) else 0)
		projected_points.append(hazard.points)
	for step in range(_slices):
		var grid:Array=[]
		if step%2==0:grid.resize(_sequence_grid_size.x*_sequence_grid_size.y)
		var starts:=PackedVector2Array();var ends:=PackedVector2Array()
		var first_cell:=_sequence_grid_origin;var last_cell:=last
		if position.is_finite():
			# This is a conservative actual motor reachability bound. It cannot
			# remove any cell touched by a bounded-speed branch at this slice.
			var distance:float=MAX_SPEED*float(mini(_slices,step+2))*SLICE+.001
			first_cell=first_cell.max(Vector2i(int(floor((position.x-distance)/SEQUENCE_CELL)),int(floor((position.y-distance)/SEQUENCE_CELL))))
			last_cell=last_cell.min(Vector2i(int(floor((position.x+distance)/SEQUENCE_CELL)),int(floor((position.y+distance)/SEQUENCE_CELL))))
		var cell_x0:float=float(first_cell.x)*SEQUENCE_CELL;var cell_x1:float=float(last_cell.x+1)*SEQUENCE_CELL
		var cell_y0:float=float(first_cell.y)*SEQUENCE_CELL;var cell_y1:float=float(last_cell.y+1)*SEQUENCE_CELL
		for index in range(hazards.size()):
			var points:PackedVector2Array=projected_points[index]
			var a:Vector2=points[step];var b:Vector2=points[step+1]
			starts.append(a);ends.append(b)
			if step%2==1:continue
			var later:Vector2=points[mini(_slices,step+2)]
			var minimum:Vector2=a.min(b).min(later);var maximum:Vector2=a.max(b).max(later)
			var pad:float=_sequence_radii[index]+.35
			var bx0:float=minimum.x-pad;var bx1:float=maximum.x+pad
			var by0:float=minimum.y-pad;var by1:float=maximum.y+pad
			if bx1<cell_x0 or bx0>=cell_x1 or by1<cell_y0 or by0>=cell_y1:continue
			var x0:int=maxi(first_cell.x,int(floor(bx0/SEQUENCE_CELL)))
			var x1:int=mini(last_cell.x,int(floor(bx1/SEQUENCE_CELL)))
			var y0:int=maxi(first_cell.y,int(floor(by0/SEQUENCE_CELL)))
			var y1:int=mini(last_cell.y,int(floor(by1/SEQUENCE_CELL)))
			for y in range(y0,y1+1):
				var row:int=(y-_sequence_grid_origin.y)*_sequence_grid_size.x-_sequence_grid_origin.x
				for x in range(x0,x1+1):
					var slot:int=row+x
					if grid[slot]==null:grid[slot]=[]
					grid[slot].append(index)
		# Paired slices use the identical conservative grid and query key space.
		_sequence_query_cache.append(_sequence_query_cache[-1] if step%2==1 else {})
		_sequence_grid.append(_sequence_grid[-1] if step%2==1 else grid);_sequence_starts.append(starts);_sequence_ends.append(ends)

func _sequence_candidates(step:int,a:Vector2,b:Vector2)->Array:
	var low:Vector2=a.min(b);var high:Vector2=a.max(b)
	var low_cell:=Vector2i(int(floor(low.x/SEQUENCE_CELL)),int(floor(low.y/SEQUENCE_CELL)))-_sequence_grid_origin
	var high_cell:=Vector2i(int(floor(high.x/SEQUENCE_CELL)),int(floor(high.y/SEQUENCE_CELL)))-_sequence_grid_origin
	if low_cell==high_cell:
		var value:Variant=_sequence_grid[step][low_cell.y*_sequence_grid_size.x+low_cell.x]
		return [] if value==null else value
	var key:int=(low_cell.y*_sequence_grid_size.x+low_cell.x)*(_sequence_grid_size.x*_sequence_grid_size.y)+(high_cell.y*_sequence_grid_size.x+high_cell.x)
	var cached:Variant=_sequence_query_cache[step].get(key)
	if cached!=null:return cached
	_sequence_serial+=1
	var out:Array=[]
	for y in range(low_cell.y,high_cell.y+1):
		for x in range(low_cell.x,high_cell.x+1):
			var value:Variant=_sequence_grid[step][y*_sequence_grid_size.x+x]
			if value==null:continue
			for index:int in value:
				if _sequence_marks[index]==_sequence_serial:continue
				_sequence_marks[index]=_sequence_serial;out.append(index)
	# Ascending original hazard order preserves floating-point accumulation.
	out.sort();_sequence_query_cache[step][key]=out
	return out
