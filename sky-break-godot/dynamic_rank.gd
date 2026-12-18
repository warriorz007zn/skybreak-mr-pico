extends RefCounted
## All effects apply to ordinary future volleys; Boss weapons and old bullets stay fixed.
const VERSION := 1
const START := 0.35
const NEUTRAL := 0.5
const RISE_PER_SECOND := 0.006
const FALL_PER_SECOND := 0.025
const DEATH_RELIEF_SECONDS := 12.0

static func fresh(fixed: float=-1.0, mode: String="") -> Dictionary:
	return {"version":VERSION,"mode":("adaptive" if fixed<0.0 else "fixed") if mode.is_empty() else mode,"value":START if fixed<0.0 else clampf(fixed,0.0,1.0),"target":START if fixed<0.0 else clampf(fixed,0.0,1.0),"survival":0.0,"relief":0.0,"fixed":-1.0 if fixed<0.0 else clampf(fixed,0.0,1.0),"deaths":0}

static func valid(value: Variant) -> bool:
	if not value is Dictionary or value.size()!=8 or value.get("version")!=VERSION:return false
	if value.get("mode") not in ["adaptive","off","fixed"]:return false
	if value.mode=="adaptive" and value.get("fixed")!=-1.0:return false
	if value.mode in ["off"] and value.get("fixed")!=NEUTRAL:return false
	for key in ["value","target","survival","relief","fixed","deaths"]:
		if not (value.get(key) is float or value.get(key) is int) or not is_finite(float(value[key])):return false
	if value.mode=="fixed" and float(value.get("fixed",-1))<0:return false
	if value.value<0 or value.value>1 or value.target<0 or value.target>1:return false
	if value.survival<0 or value.survival>120 or value.relief<0 or value.relief>DEATH_RELIEF_SECONDS:return false
	if value.fixed!=-1.0 and (value.fixed<0 or value.fixed>1):return false
	if value.fixed>=0.0 and (value.value!=value.fixed or value.target!=value.fixed):return false
	return value.deaths>=0 and value.deaths==floor(value.deaths)

static func reset(g) -> void:
	if not g.dynamic_difficulty_enabled:g.dynamic_rank_state=fresh(NEUTRAL,"off")
	else:g.dynamic_rank_state=fresh()

static func tick(g,dt:float) -> void:
	if dt<=0.0 or g.respawn>0.0:return
	var s:Dictionary=g.dynamic_rank_state
	if not valid(s):s=fresh();g.dynamic_rank_state=s
	if float(s.fixed)>=0.0:s.value=float(s.fixed);s.target=float(s.fixed);return
	s.survival=minf(120.0,float(s.survival)+dt)
	s.relief=maxf(0.0,float(s.relief)-dt)
	var target:float=clampf(.20+.40*clampf((float(g.power)-1.0)/4.0,0.0,1.0)+.25*(float(s.survival)/120.0),0.0,1.0)
	if float(s.relief)>0.0:target=minf(target,.25)
	s.target=target
	s.value=move_toward(float(s.value),target,dt*(RISE_PER_SECOND if target>float(s.value) else FALL_PER_SECOND))

static func died(g) -> void:
	var s:Dictionary=g.dynamic_rank_state
	s.deaths=int(s.deaths)+1
	if float(s.fixed)>=0.0:return
	s.survival=0.0;s.relief=DEATH_RELIEF_SECONDS
	s.value=maxf(0.0,float(s.value)-.35);s.target=minf(float(s.value),.25)

static func value(g) -> float:
	return float(g.dynamic_rank_state.get("value",START))

static func speed_multiplier(rank:float)->float:
	rank=clampf(rank,0.0,1.0)
	return lerpf(.90,1.0,rank*2.0) if rank<=NEUTRAL else lerpf(1.0,1.15,(rank-NEUTRAL)*2.0)

static func firing_distance(g)->float:
	return 3.2+.9*maxf(0.0,1.0-value(g)*2.0)
