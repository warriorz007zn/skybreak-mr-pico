extends RefCounted
const Registry=preload("res://combat_registry.gd")
const Projectiles=preload("res://campaign_projectiles.gd")
const SpeedPolicy=preload("res://boss_speed_policy.gd")
const PRIMITIVE_IDS = Registry.PATTERN_IDS

static func catalog() -> Dictionary:
	return Registry.boss_compositions()

static func phase_composition(stage: int, phase: int) -> Dictionary:
	var data: Dictionary=catalog()
	for boss in data.get("bosses",[]):
		if int(boss.stage_index)!=clampi(stage,0,2):continue
		for entry in boss.phases:
			if int(entry.phase_index)==clampi(phase,0,2):return entry.duplicate(true)
	return {}

static func phrase(stage: int, phase: int, mode: int) -> Dictionary:
	var composition: Dictionary=phase_composition(stage,phase)
	var phrases: Array=composition.get("phrases",[])
	return phrases[clampi(mode,0,2)].duplicate(true) if phrases.size()==3 else {}

static func plan(spec: Dictionary, state: Dictionary, origins: Array[Vector2]) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	var pulse: int=int(state.pulse)
	for layer in spec.get("layers",[]):
		if int(layer.get("minimum_tier",0))>int(spec.get("hp_tier",0)):continue
		var every: int=maxi(1,int(layer.every))
		var offset: int=int(layer.offset)
		if pulse<offset or (pulse-offset)%every!=0:continue
		var pattern_id: String=str(layer.pattern_id)
		if pattern_id not in PRIMITIVE_IDS:
			push_error("Boss composition contains a noncanonical primitive: "+pattern_id)
			return []
		var parameters: Dictionary=layer.parameters.duplicate(true)
		var aim_mode: String=str(parameters.get("aim_mode","fixed"))
		if str(layer.body_id)=="SB-B003" and aim_mode not in ["snapshot","locked_first"]:
			push_error("A diamond boss layer must be an aimed shot.")
			return []
		var body: Dictionary=Projectiles.body(str(layer.body_id))
		if body.is_empty():return []
		var tempo: Dictionary=SpeedPolicy.resolve(body,layer,spec)
		var launch_speed: float=tempo.canonical_speed
		# Reject an invalid policy instead of silently clipping speed ratios.
		if not is_finite(launch_speed) or launch_speed<float(body.min_speed) or launch_speed>float(body.max_speed):
			push_error("Boss speed policy exceeds canonical range: "+str(layer.body_id))
			return []
		var muzzle: int=clampi(int(layer.muzzle),-1,1)
		parameters.rounds=48
		var movement: Dictionary={"speed":launch_speed}
		var errors: Array[String]=Registry.layer_errors(pattern_id,str(layer.body_id),parameters,movement)
		var normalized: Dictionary=Projectiles.Patterns.normalize(parameters.merged({"pattern_id":pattern_id},true))
		if not errors.is_empty() or not bool(normalized.get("_valid",false)):
			push_error("Invalid boss layer rejected before any composite emission: "+str(layer.id))
			return []
		var index: int=int((pulse-offset)/every)
		var target: Vector2=state.get("emission_target",state.aim) if aim_mode=="snapshot" else state.aim
		result.append({"layer_id":layer.id,"pattern_id":pattern_id,"body_id":layer.body_id,"muzzle":muzzle,"origin":origins[muzzle+1],"target":target,"index":index,"parameters":parameters,"motion":movement,"time_scale":tempo.time_scale,"speed_role":tempo.role,"realized_launch_speed":tempo.launch_speed,"lifetime":float(body.get("ttl_seconds",8.0)),"count":1 if pattern_id=="SB-P001" else int(parameters.get("count",1))})
	return result
