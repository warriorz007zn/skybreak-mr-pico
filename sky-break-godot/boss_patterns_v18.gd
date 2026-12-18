extends RefCounted
const Direction=preload("res://swan_sequence.gd")
const Projectiles=preload("res://campaign_projectiles.gd")
const Barrages=preload("res://boss_barrages_v34.gd")
const BossGeometry=preload("res://boss_geometry.gd")
const MIN_WARNING := .82
const LASER_WARNING := 1.50
const MAX_AUTHORED_BULLETS := 640
const MAX_AUTHORED_LASERS := 17
const BULLET_LIFETIME := 8.0
const STATE_KEY := "skybreak_boss_patterns_v18"

static func health_profile() -> Dictionary:
	var total: float=2400.0
	return {"total":total,"phases":[total*.32,total*.34,total*.34],"thresholds":[.68,.34,0.0]}

static func composition_registry() -> Dictionary:
	return Barrages.catalog()

static func phase_composition(stage: int, phase: int) -> Dictionary:
	return Barrages.phase_composition(stage,phase)

static func phase_health_remaining(game) -> float:
	var health: Variant=game.get("boss_health")
	var hp: Variant=game.get("boss_hp")
	if health==null or hp==null or float(health)<=0:return 1.0
	var floors: Array=[.68,.34,0.0]
	var spans: Array=[.32,.34,.34]
	return clampf((float(hp)/float(health)-float(floors[game.boss_phase]))/float(spans[game.boss_phase]),0.0,1.0)

static func hp_tier(game) -> int:
	var remaining: float=phase_health_remaining(game)
	return 0 if remaining>.66 else (1 if remaining>.33 else 2)

static func gameplay_spec(game, mode: int) -> Dictionary:
	var tier := hp_tier(game)
	var spec := attack_spec(0,game.boss_phase,mode)
	var registry: Dictionary=composition_registry()
	var band: Dictionary=registry.hp_tiers[clampi(tier,0,2)]
	spec.hp_tier=clampi(tier,0,2)
	spec.speed_headroom=float(band.speed_headroom)
	spec.count=int(spec.count)+int(band.extra_pulses)
	spec.interval=float(spec.interval)*float(band.interval_ratio)
	if spec.has("weapon"):
		spec.weapon.count=int(spec.weapon.count_by_tier[tier])
	return normalize_spec(spec)

static func attack_spec(stage: int, phase: int, mode: int) -> Dictionary:
	var s: int=clampi(stage,0,2)
	var p: int=clampi(phase,0,2)
	var m: int=clampi(mode,0,2)
	var composition: Dictionary=phase_composition(s,p)
	var spec: Dictionary=Barrages.phrase(s,p,m)
	if spec.is_empty():
		push_error("Missing canonical boss composition.")
		return {}
	spec.merge({"composition_id":composition.id,"family":composition.name,"identity":composition.identity,"stage":s,"phase":p,"mode":m,"patterns":[0,1,2],"speed_ratio":1.0,"speed":5.5,"safe_half":0.0,"route_half":0.0,"lifetime":BULLET_LIFETIME,"cue_kind":"ring","beam":false,"retarget":false,"laser_width":0.0,"laser_warning":LASER_WARNING,"laser_duration":0.0,"canonical":true})
	if spec.has("weapon"):
		spec.laser_width=float(spec.weapon.width)
		spec.laser_warning=float(spec.weapon.warning)
		spec.laser_duration=float(spec.weapon.duration)
	return normalize_spec(spec)

static func normalize_spec(source: Dictionary) -> Dictionary:
	var spec: Dictionary=source.duplicate(true)
	spec.count=clampi(int(spec.get("count",10)),1,36)
	spec.interval=clampf(float(spec.get("interval",.34)),.085,2.0)
	spec.cue=clampf(float(spec.get("cue",MIN_WARNING)),MIN_WARNING,4.0)
	spec.rest=clampf(float(spec.get("rest",1.12)),.2,8.0)
	spec.speed=5.5
	spec.speed_ratio=float(spec.get("speed_ratio",1.0))
	spec.safe_half=0.0;spec.route_half=0.0;spec.beam=false
	spec.lifetime=BULLET_LIFETIME
	if spec.has("weapon"):
		var registered: Dictionary=Projectiles.Registry.weapon(str(spec.weapon.weapon_id))
		if registered.is_empty() or str(registered.id)!="SB-W001":
			push_error("Unregistered campaign boss weapon.")
			spec.erase("weapon")
		else:
			var limits: Dictionary=registered.limits
			var safety: Dictionary=registered.campaign_safety
			spec.laser_width=clampf(float(spec.get("laser_width",spec.weapon.width)),float(limits.width[0]),float(limits.width[1]))
			spec.laser_warning=clampf(float(spec.get("laser_warning",spec.weapon.warning)),maxf(LASER_WARNING,float(safety.warning_minimum)),float(limits.warning[1]))
			spec.laser_duration=clampf(float(spec.get("laser_duration",spec.weapon.duration)),float(limits.active[0]),float(limits.active[1]))
			spec.weapon.width=spec.laser_width;spec.weapon.warning=spec.laser_warning;spec.weapon.duration=spec.laser_duration
			spec.weapon.recovery=maxf(float(safety.recovery_seconds),float(spec.weapon.get("recovery",.45)))
			spec.weapon.drain="all_bullets_clear"
	spec.active=float(spec.cue)+(int(spec.count)-1)*float(spec.interval)+.08
	spec.duration=float(spec.active)+float(spec.rest)
	return spec

static func _identity(game) -> String:
	return "%d:%d:%d"%[game.boss.get_instance_id() if is_instance_valid(game.boss) else 0,game.stage_index,game.boss_phase]

static func preview_state(stage: int, phase: int, mode: int, sampled: Vector2, section: int=-1) -> Dictionary:
	var serial: int=mode if section<0 else section
	return {"pulse":0,"mode":mode,"section":serial,"gap":0.0,"side":1.0,"escape_x":0.0,"aim":sampled,"target_snapshots":[{"pulse":-1,"kind":"warning_lock","target":sampled}],"emission_times":[],"scheduled_times":[],"emitted_bullets":0,"emitted_lasers":0,"blocked":0}

static func append_cue(game, spec: Dictionary, state: Dictionary) -> void:
	var kind: String=str(spec.get("cue_kind","fan"))
	var cue_origin: Vector2=BossGeometry.muzzle(game)
	game.telegraphs.append({"pos":cue_origin,"angle":(Vector2(state.aim)-cue_origin).angle(),"life":float(spec.cue),"max":float(spec.cue),"type":kind,"width":.48 if kind=="fan" else 1.2})

static func _begin_phrase(game, spec: Dictionary, section: int, base: float) -> Dictionary:
	spec=spec.duplicate(true)
	spec.laser_seed=int(game.rng.seed)
	var state: Dictionary=preview_state(game.stage_index,game.boss_phase,int(spec.mode),game.player_pos,section)
	state.merge({"identity":_identity(game),"base":base,"next":base+float(spec.cue),"previous_cycle":game.boss_cycle,"cancelled":false,"spec":spec,"last_actual":-1.0,"warning_at":game.boss_time,"rest_at":-1.0})
	game.set_meta(STATE_KEY,state)
	game.boss_gap_x=0.0
	game.boss_volley=0;game.boss_pattern_previous=section
	game.boss_pattern_index=int(spec.mode)
	game.boss_resting=false;game.boss_warned=true
	game.boss_warning_started=game.boss_time;game.boss_shot_timer=float(spec.cue)
	game.boss_aim_target=state.aim
	append_cue(game,spec,state)
	return state

static func tick_attack(game, dt: float) -> void:
	if dt<=0.0 or not is_finite(dt) or game.state!=game.State.PLAYING or game.boss_dead or game.boss_transform>0.0:return
	if game._robot_core_owns_attack():return
	var state: Dictionary=game.get_meta(STATE_KEY,{})
	if game.respawn>0.0:
		if not state.is_empty():state.cancelled=true
		game.boss_warned=false;game.boss_warning_started=-1.0
		return
	var restart: bool=state.is_empty() or str(state.get("identity",""))!=_identity(game) or game.boss_pattern_previous<0 or game.boss_cycle+.00001<float(state.get("previous_cycle",0.0))
	if restart or bool(state.get("cancelled",false)):
		var section: int=0 if restart else int(state.section)
		# L1 reactor interruption consumes a beat only after actual successful
		# fire. An interrupted cue is retried; death/respawn retains its beat.
		# The next phrase always gets its full cue at the current HP tier.
		if restart and not state.is_empty() and str(state.get("identity",""))==_identity(game) and game.boss_cycle+.00001>=float(state.get("previous_cycle",0.0)):
			section=int(state.section)
			if not bool(state.get("cancelled",false)) and (int(state.get("emitted_bullets",0))>0 or int(state.get("emitted_lasers",0))>0):
				section+=1
		var mode: int=int(Direction.beat(game.stage_index,game.boss_phase,section).mode)
		var first: Dictionary=gameplay_spec(game,mode)
		state=_begin_phrase(game,first,section,game.boss_cycle)
	var spec: Dictionary=state.spec
	if hp_tier(game)>int(spec.get("hp_tier",0)) and not spec.has("weapon"):
		if game.boss_cycle>=float(state.next):
			# At the original tier interruption boundary, an actually fired L1
			# beat is consumed once instead of repeating indefinitely. Pure warnings
			# retry the beat; independent weapon codas stay protected.
			var section: int=int(state.section)
			if (int(state.get("emitted_bullets",0))>0 or int(state.get("emitted_lasers",0))>0):section+=1
			var mode: int=int(Direction.beat(game.stage_index,game.boss_phase,section).mode)
			spec=gameplay_spec(game,mode)
			state=_begin_phrase(game,spec,section,game.boss_cycle)
	game.boss_cycle+=dt
	state.previous_cycle=game.boss_cycle
	if int(state.pulse)>=int(spec.count) and spec.has("weapon"):
		if _tick_weapon_coda(game,spec,state):return
	# Late frames never flush catch-up walls or steal the last actual pulse's rest.
	if int(state.pulse)>=int(spec.count) and game.boss_cycle>=float(state.rest_at)+float(spec.rest):
		# This is outside the canonical phrase: all its pulses, native rest,
		# weapon warning/active/recovery and natural drain have finished first.
		var extra_rest: float=float(Direction.beat(game.stage_index,game.boss_phase,int(state.section)).rest)
		if extra_rest>0.0:
			if not state.has("direction_rest_until"):
				state.direction_rest_until=game.boss_cycle+extra_rest
			if game.boss_cycle+.000001<float(state.direction_rest_until):
				game.boss_resting=true;game.boss_warned=false;game.boss_warning_started=-1.0
				game.boss_shot_timer=maxf(0.0,float(state.direction_rest_until)-game.boss_cycle)
				return
		var section: int=int(state.section)+1
		var mode: int=int(Direction.beat(game.stage_index,game.boss_phase,section).mode)
		spec=gameplay_spec(game,mode)
		state=_begin_phrase(game,spec,section,game.boss_cycle)
	state.previous_cycle=game.boss_cycle
	game.boss_shot_timer=maxf(0.0,float(state.next)-game.boss_cycle)
	game.boss_resting=int(state.pulse)>=int(spec.count)
	if game.boss_resting:
		game.boss_warned=false;game.boss_warning_started=-1.0
		return
	if game.boss_cycle+.000001<float(state.next) or game.boss_time-float(state.warning_at)+.000001<float(spec.cue):return
	var scheduled: float=float(state.base)+float(spec.cue)+int(state.pulse)*float(spec.interval)
	var before_bullets: int=game.bullets.size()
	var before_lasers: int=game.lasers.size()
	_emit_pulse(game,spec,state)
	var emitted: int=game.bullets.size()-before_bullets
	var beams: int=game.lasers.size()-before_lasers
	state.emission_times.append(game.boss_cycle);state.scheduled_times.append(scheduled)
	state.emitted_bullets+=emitted;state.emitted_lasers+=beams
	game.boss_attack_recoil=1.0;game.boss_volley=int(state.pulse)+1
	state.last_actual=game.boss_cycle;state.pulse+=1
	state.next=maxf(float(state.base)+float(spec.cue)+int(state.pulse)*float(spec.interval),game.boss_cycle+float(spec.interval))
	if int(state.pulse)>=int(spec.count):state.rest_at=game.boss_cycle+.08

static func _tick_weapon_coda(game, spec: Dictionary, state: Dictionary) -> bool:
	var status: String=str(state.get("weapon_status","draining"))
	if status=="done":return false
	game.boss_resting=true
	game.boss_warned=false;game.boss_warning_started=-1.0
	var weapon: Dictionary=spec.weapon
	if status=="draining":
		# Old projectiles leave through normal motion, bounds and TTL. No purge.
		if not game.bullets.is_empty() or not game.lasers.is_empty():return true
		var layout: Dictionary=laser_layout(spec,game.player_pos,int(state.section))
		var origin: Vector2=BossGeometry.muzzle(game)
		var z: float=minf(origin.y,float(game.player_pos.y)-2.65)
		var before: int=game.lasers.size()
		for index in range(layout.positions.size()):game._spawn_laser(float(layout.positions[index]),z,float(weapon.width),float(weapon.warning)+float(layout.warning_offsets[index]),float(weapon.duration))
		var emitted: int=game.lasers.size()-before
		if emitted!=layout.positions.size():
			push_error("Incomplete registered laser array: %d / %d"%[emitted,layout.positions.size()])
		if emitted==0:return true
		state.weapon_layout=layout
		state.weapon_status="active"
		state.weapon_warning_at=game.boss_cycle
		state.weapon_done_at=game.boss_cycle+float(weapon.warning)+float(weapon.duration)+.32+float(weapon.recovery)
		state.weapon_target=game.player_pos
		state.emitted_lasers=int(state.get("emitted_lasers",0))+emitted
		game.boss_pattern_index=3
		game.boss_attack_recoil=1.0
		return true
	if game.boss_cycle<float(state.weapon_done_at) or not game.lasers.is_empty() or not game.bullets.is_empty():
		game.boss_shot_timer=maxf(0.0,float(state.weapon_done_at)-game.boss_cycle)
		return true
	state.weapon_status="done"
	state.rest_at=game.boss_cycle-float(spec.rest)
	return false

static func laser_layout(spec: Dictionary, player: Vector2, section: int) -> Dictionary:
	var weapon: Dictionary=spec.weapon
	var count: int=clampi(int(weapon.get("count",1)),1,MAX_AUTHORED_LASERS)
	var seed_value: int=int(spec.get("laser_seed",63029))+int(spec.get("phase",0))*131+section*8191
	var random:=RandomNumberGenerator.new();random.seed=seed_value
	if count==1:return {"positions":[clampf(player.x,-5.1,5.1)],"safe_gaps":[],"warning_offsets":[0.0],"seed":seed_value,"theme":"prism_shutters","locked_at_warning":true}
	var positions: Array=[]
	var offsets: Array=[]
	var span: float=float(weapon.get("array_span",10.2))-random.randf_range(.06,.18)
	var slots: int=count
	var mirror: bool=posmod(section+int(spec.get("phase",0)),2)==1
	random.randf_range(-.12,.12) # Preserve the seeded variation of the beam spacing.
	var bend: float=random.randf_range(.045,.105)
	for index in range(slots):
		var u: float=float(index)/float(slots-1)
		var x: float=-span*.5+span*u
		# Bounded deterministic variation preserves ordering and exposed gaps.
		x+=signf(x)*bend*sin(u*PI)
		var delay := .12*float(mini(index,slots-1-index)%3)
		if mirror:x=-x
		positions.append(clampf(x,-5.1,5.1));offsets.append(delay)
	# Sort paired records together so geometry and staggered warning stay aligned.
	var paired:Array=[]
	for index in range(positions.size()):paired.append({"x":positions[index],"delay":offsets[index]})
	paired.sort_custom(func(a,b):return float(a.x)<float(b.x))
	positions.clear();offsets.clear()
	for item in paired:positions.append(item.x);offsets.append(item.delay)
	var gaps: Array=[]
	var half: float=float(weapon.width)*.5+.085
	var left: float=-5.25
	for x in positions:
		if float(x)-half-left>=float(weapon.get("safe_gap_minimum",.82))-.17:gaps.append([left,float(x)-half])
		left=float(x)+half
	if 5.25-left>=float(weapon.get("safe_gap_minimum",.82))-.17:gaps.append([left,5.25])
	return {"positions":positions,"safe_gaps":gaps,"warning_offsets":offsets,"collision_inflation":.085,"locked_at_warning":true,"seed":seed_value,"theme":"prism_shutters"}

static func _emit_pulse(game, spec: Dictionary, state: Dictionary) -> Dictionary:
	var muzzle_origins: Array[Vector2]=[BossGeometry.muzzle(game,-1.0),BossGeometry.muzzle(game),BossGeometry.muzzle(game,1.0)]
	state.emission_target=game.player_pos
	var requests: Array[Dictionary]=Barrages.plan(spec,state,muzzle_origins)
	var requested:=0
	for request in requests:requested+=int(request.count)
	# Reserve the complete interleaved pulse before committing any one layer.
	var cap: int=mini(MAX_AUTHORED_BULLETS,Projectiles.limit(game))
	if game.bullets.size()+requested>cap:
		state.blocked=int(state.get("blocked",0))+1
		game.rejected_boss_volleys+=1
		return {"blocked":true,"requested":requested,"emitted":0,"beams":0}
	var emitted:=0
	for request in requests:
		var before: int=game.bullets.size()
		emitted+=Projectiles.emit(game,request.origin,request.target,str(request.pattern_id),int(request.index),request.parameters,str(request.body_id),request.motion,float(request.lifetime),float(request.time_scale))
		for i in range(before,game.bullets.size()):
			var bullet: Dictionary=game.bullets[i]
			bullet.boss_authored=true
			bullet.boss_origin_kind="mounted"
			bullet.boss_origin=request.origin
			bullet.boss_composition_id=spec.composition_id
			bullet.boss_phrase_id=spec.id
			bullet.barrage_role=request.layer_id
			bullet.boss_speed_role=request.speed_role
			bullet.boss_time_scale=request.time_scale
			bullet.boss_canonical_speed=request.motion.speed
			bullet.canonical_pattern_id=request.pattern_id
			bullet.boss_aim_mode=request.parameters.get("aim_mode","fixed")
			bullet.boss_target_snapshot=request.target
			bullet.boss_muzzle_pending=true
			bullet.boss_muzzle_side=request.muzzle
			# Preserve launch direction. Pose synchronization only translates the
			# source to its displayed weapon; it never carves/steers a safe route.
			game.set_meta(BossGeometry.PENDING_KEY,int(game.get_meta(BossGeometry.PENDING_KEY,0))+1)
	return {"blocked":false,"requested":requested,"emitted":emitted,"beams":0}
