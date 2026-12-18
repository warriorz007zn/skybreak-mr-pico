extends RefCounted
const Registry = preload("res://combat_registry.gd")
const Waves = preload("res://coast_waves.gd")
const NormalPatterns = preload("res://normal_patterns_v18.gd")
const SilentAir = preload("res://silent_air_approach.gd")
const MAX_STAGE_BULLETS := 160
const MAX_ENEMIES := 40

static func ground_kind(kind: String) -> bool:
	return kind in ["t72","s300"]

static func chapter(time: float) -> String:
	for beat in Waves.BEATS:
		if time<float(beat[1]): return str(beat[2])
	return "决战空域"

static func _slots(shape: String, size: int, pitch: float, velocity: Vector2) -> Array[Vector2]:
	var slots: Array[Vector2]=[]
	for member in range(size):
		match shape:
			"train": slots.append(-velocity.normalized()*float(member)*2.85)
			"column": slots.append(Vector2(0,-float(member)*2.85))
			"vee": slots.append([Vector2.ZERO,Vector2(-pitch,-2.85),Vector2(pitch,-2.85)][member])
			"row": slots.append(Vector2((member-(size-1)*.5)*pitch,0))
			_:
				var columns: int=3 if size>=5 and shape!="grid2" else 2
				slots.append(Vector2((member%columns-(columns-1)*.5)*pitch,-floorf(float(member)/columns)*2.85))
	return slots

static func _smooth(value: float) -> float:
	var u: float=clampf(value,0.0,1.0)
	return u*u*(3.0-2.0*u)

static func _leader(path: Dictionary, t: float) -> Vector2:
	var p: Vector2=Vector2(path.start)+Vector2(path.velocity)*t
	match str(path.route):
		"bank":
			# A single purposeful transfer starts as the aircraft enters. No bobbing.
			p.x+=float(path.bend)*_smooth((t-.10)/1.65)
		"cross":
			# Every follower executes this complete upper-field arch at its own age.
			# The deep on-screen arch keeps the fast lateral turn readable.
			var u: float=clampf(t/float(path.cross_duration),0.0,1.0)
			p=Vector2(float(path.start.x)+float(path.velocity.x)*t,
				-7.4+5.1*sin(PI*u)+.48*t)
		"attack_run", "bank_hold":
			var direction: float=-signf(float(path.start.x))
			var bank: float=float(path.bend)*_smooth((t-.18)/1.35)
			p.x+=direction*bank
			if str(path.route)=="bank_hold":
				# Fast insertion, one stable firing shelf, then a finite withdrawal.
				p.y=-10.2+4.8*minf(t,1.0)+.48*maxf(0,t-1.0)
			var retreat: float=_smooth((t-3.65)/1.95)
			p.x=lerpf(p.x,signf(float(path.start.x))*7.6,retreat)
	return p

static func _base(stage: int, id: String, at: float, kind: String, hp: float, path: Dictionary, slot: Vector2, entry_delay: float, drop: bool, pattern: int) -> Dictionary:
	var formation: Dictionary=path.duplicate(true)
	formation.slot=slot
	formation.entry_delay=entry_delay
	var start: Vector2=_leader(path,entry_delay)+slot
	return {"at":at,"kind":kind,"pos":start,"hp":hp,"route":"v32_"+str(path.route),"side":signf(start.x),"pattern":pattern,"fire_times":[],"fire_warnings":[],"lifetime":(12.2-start.y)/float(path.velocity.y),"drop":drop,"role":"supply" if drop and pattern<0 else NormalPatterns.role(pattern),"gap_x":0.0,"warning":.4,"metric_id":id,"source_id":path.id,"encounter":chapter(at),"formation":formation,"design_id":path.id}

static func _compile(stage: int,flights: Array,firepoints: Array,budget: int) -> Array[Dictionary]:
	var events: Array[Dictionary]=[]
	for row in flights:
		var id: String="S%d-%s"%[stage+1,row[0]]
		var kind: String=str(row[2])
		var size: int=int(row[3])
		var shape: String=str(row[4])
		var route: String=str(row[5])
		if kind not in Registry.ENEMY_KINDS or shape not in Registry.FLIGHT_SHAPES or route not in Registry.FLIGHT_ROUTES:
			push_error("Uncatalogued formation/enemy in campaign card: " + id)
			return []
		var flow: Dictionary = row[14] if row.size()>14 else {}
		var pitch: float = float(flow.get("slot_pitch",3.0 if kind=="f14" else 2.7))
		var speed: float=float(row[12])
		var role: String=str(row[11])
		var crossing: bool=route=="cross"
		var cross_duration: float=18.6/speed
		var velocity:=Vector2(float(row[7])*12.0/cross_duration,.48) if crossing else Vector2(0,speed)
		var path: Dictionary={"v29":true,"v32":true,"id":id,"leader_at":float(row[1]),"start":Vector2(float(row[6]),-7.4 if crossing else -10.2),"velocity":velocity,"route":route,"bend":float(row[7]),"shape":"delayed_path" if crossing else shape,"size":size,"attack_profile":int(row[8]),"role":role,"role_tags":[role],"travel_speed":speed,"follow_path":crossing}
		if crossing:
			path.direction=float(row[7]);path.cross_duration=cross_duration
			path.fire_stop_age=11.12/absf(velocity.x) # x=±5.12, strictly inside the existing firing seal.
		var slots: Array[Vector2]=_slots(shape,size,pitch,velocity)
		for member in range(size):
			var delay: float=float(member)*.70 if crossing else -slots[member].y/speed
			var attack: int=int(row[8]) if member<int(row[9]) else -1
			var carrier: bool=member==int(row[10])
			var actor: Dictionary=_base(stage,id+"-M%02d"%(member+1),float(row[1])+delay,kind,float(row[13]),path,Vector2.ZERO if crossing else slots[member],0.0 if crossing else delay,carrier,attack)
			actor.formation.member_index=member
			actor.formation.follow_delay=delay
			actor.formation.role_tags=["ordinary","power_carrier"] if carrier else (["ordinary"] if role=="power_carrier" else [role])
			actor.role_tags=actor.formation.role_tags.duplicate()
			actor.formation.mesh_width=float({"mig29":2.012,"mirage2000":2.345,"f14":2.742}[kind])
			actor.formation.row_pitch=pitch
			if flow.has("cadence"): actor.flow_cadence=flow.cadence.duplicate(true)
			if crossing:actor.lifetime=13.6/absf(velocity.x)
			NormalPatterns.arm(actor,stage)
			events.append(actor)
	for row in firepoints:
		var id: String="S%d-%s"%[stage+1,row[0]]
		var kind: String=str(row[2])
		if kind not in Registry.ENEMY_KINDS:
			push_error("Uncatalogued firepoint enemy: " + kind)
			return []
		var ground: bool=ground_kind(kind)
		var speed: float=2.75 if ground else (2.8 if kind=="su25" else 2.4)
		var route: String="ground" if ground else ("attack_run" if kind=="su25" else "bank_hold")
		var path: Dictionary={"v29":true,"v32":true,"id":id,"leader_at":float(row[1]),"start":Vector2(float(row[3]),-10.4 if ground else -10.2),"velocity":Vector2(0,speed),"route":route,"bend":0.0 if ground else 2.25,"shape":"firepoint","size":1,"member_index":0,"attack_profile":int(row[5])}
		var actor: Dictionary=_base(stage,id,float(row[1]),kind,float(row[4]),path,Vector2.ZERO,0.0,bool(row[7]),int(row[5]))
		actor.formation.role="ground" if ground else ("elite" if int(row[5])>=0 else "score")
		actor.formation.role_tags=[actor.formation.role]
		if bool(row[7]):actor.formation.role_tags.append("power_carrier")
		actor.role_tags=actor.formation.role_tags.duplicate()
		if not ground:
			actor.lifetime=5.65
			actor.formation.fire_stop_age=4.35
		if row.size()>9 and row[9].has("cadence"): actor.flow_cadence=row[9].cadence.duplicate(true)
		actor.gap_x=float(row[6])
		actor.role="gap" if int(row[5])==10 else ("priority" if int(row[5])>=0 else "supply")
		actor.warning=.7 if int(row[5])==10 else .55
		actor.fire_times=Array(row[8]).duplicate()
		for _shot in actor.fire_times: actor.fire_warnings.append(actor.warning)
		events.append(actor)
	events.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return float(a.at)<float(b.at) if not is_equal_approx(float(a.at),float(b.at)) else str(a.metric_id)<str(b.metric_id))
	assert(events.size()<=budget,"Authored count exceeds upper design budget")
	return events

static func build() -> Array[Dictionary]:
	var events:=_compile(0,Waves.FLIGHTS,Waves.FIREPOINTS,240)
	for actor in events:
		_set_attack_timing(actor)
	return events

static func _set_attack_timing(actor: Dictionary) -> void:
	if int(actor.pattern)<0 or actor.fire_times.is_empty():return
	var formation:Dictionary=actor.formation
	var route:String=str(formation.route)
	var slow:bool=str(formation.shape)=="firepoint"
	var original:Array=actor.fire_times.duplicate()
	var cue:float=float(actor.fire_warnings[0])
	var velocity:Vector2=formation.velocity
	var entry:float=maxf(0.0,(-8.55-float(actor.pos.y))/maxf(.1,velocity.y))
	if route=="cross":entry=1.05/maxf(.1,absf(velocity.x))
	elif route=="bank_hold":entry=.36
	var first:float=entry+cue+.06
	var stop:float=minf(float(actor.lifetime)-.12,(.65-float(actor.pos.y))/maxf(.1,velocity.y))
	stop=minf(stop,float(formation.get("fire_stop_age",stop)))
	# Do not fill authored recovery beats. Existing bullets disperse naturally.
	var leader_at:float=float(formation.leader_at)
	for beat in Waves.BEATS:
		if float(beat[0])>leader_at and str(beat[3]) in ["recover","payoff","rest"]:
			stop=minf(stop,float(beat[0])-float(actor.at)-.15);break
	var interval:float=maxf(cue+.20,.82 if slow else .68)
	var pulses:int=maxi(original.size(),3 if slow else 2)
	# Apply the formation rhythm inside the warning and recovery windows.
	var cadence: Dictionary = actor.get("flow_cadence",{})
	first += maxf(0.0,float(cadence.get("first_delay",0.0))) + maxf(0.0,float(cadence.get("member_phase",0.0)))*int(formation.get("member_index",0))
	interval=maxf(cue+.20,float(cadence.get("interval",interval)))
	pulses=clampi(int(cadence.get("max_pulses",pulses)),0,8)
	if int(formation.get("member_index",0))==0: pulses=clampi(int(cadence.get("leader_pulses",pulses)),0,8)
	actor.r18_base_fire_times=original
	actor.fire_times=[];actor.fire_warnings=[]
	for pulse in range(pulses):
		var at:float=first+pulse*interval
		if at>stop:break
		actor.fire_times.append(at);actor.fire_warnings.append(cue)

static func position_at(e: Dictionary, age: float) -> Vector2:
	if SilentAir.active(e,age):return SilentAir.position_at(e,age)
	var path: Dictionary=e.get("formation",{})
	return _leader(path,age+float(path.entry_delay))+Vector2(path.slot)

static func velocity_at(e: Dictionary, age: float) -> Vector2:
	return (position_at(e,age+.001)-position_at(e,age))/.001

static func enemy_fire(game, e: Dictionary) -> void:
	NormalPatterns.fire(game,e)
