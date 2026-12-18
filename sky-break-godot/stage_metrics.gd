extends RefCounted
## One attempt's authored combat denominator. Spawn timing, escapes, supplies,
## and boss transformations cannot shrink or inflate it. No node ownership.

const PERFECT_BONUS_PER_STAGE := 25000
const BOSS_ID := "boss_final"

var stage_index := 0
var eligible_total := 0
var eligible_destroyed := 0
var scenery_total := 0
var scenery_destroyed := 0
var _scenery_ids: Dictionary = {}
var schedule_valid := false
var finished := false
var _eligible: Dictionary = {}
var _destroyed: Dictionary = {}
var _errors: Array[String] = []
var _result: Dictionary = {}
var _bonus_claimed := false

func reset_stage(index: int, schedule: Array, scenery_schedule: Array = []) -> void:
	stage_index=index
	eligible_total=0
	eligible_destroyed=0
	scenery_total=0
	scenery_destroyed=0
	_scenery_ids.clear()
	schedule_valid=false
	finished=false
	_eligible.clear()
	_destroyed.clear()
	_errors.clear()
	_result.clear()
	_bonus_claimed=false
	if index<0: _errors.append("Stage index must be nonnegative")
	for i in range(schedule.size()):
		if not schedule[i] is Dictionary:
			_errors.append("Scheduled entry %d is not a combat dictionary"%i)
			continue
		var spec: Dictionary=schedule[i]
		var kind: String=str(spec.get("kind",""))
		var hp: float=float(spec.get("hp",0.0))
		if kind.is_empty() or not is_finite(hp) or hp<=0.0:
			_errors.append("Scheduled entry %d has no valid combat kind/health"%i)
		# Invalid authored combat entries still count. Validation disables the
		# perfect award rather than quietly making a broken schedule easier.
		var identity: String="stage%d_enemy_%d"%[stage_index,i]
		spec.metric_id=identity
		_eligible[identity]=kind
	for i in range(scenery_schedule.size()):
		var spec: Dictionary=scenery_schedule[i]
		var identity: String="stage%d_scenery_%s"%[stage_index,str(spec.get("id",i))]
		if _eligible.has(identity): _errors.append("Duplicate scenery identity: "+identity)
		if str(spec.get("kind","")).is_empty() or float(spec.get("hp",0.0))<=0.0:
			_errors.append("Scenery entry %d has invalid kind/health"%i)
		spec.metric_id=identity
		_eligible[identity]=str(spec.get("kind",""))
		_scenery_ids[identity]=true
		scenery_total+=1
	_eligible[BOSS_ID]="boss"
	eligible_total=schedule.size()+scenery_schedule.size()+1
	schedule_valid=_errors.is_empty() and _eligible.size()==eligible_total

func record_destroy(identity: String) -> bool:
	# Escapes never call this. Duplicate deaths and boss phase IDs fail closed.
	if finished or not _eligible.has(identity) or _destroyed.has(identity): return false
	_destroyed[identity]=true
	eligible_destroyed+=1
	if _scenery_ids.has(identity): scenery_destroyed+=1
	return true

func record_boss_destroy() -> bool:
	return record_destroy(BOSS_ID)

func kill_rate() -> float:
	return float(eligible_destroyed)/float(eligible_total) if eligible_total>0 else 0.0

func validation_errors() -> Array[String]:
	return _errors.duplicate()

func snapshot() -> Dictionary:
	if finished: return _result.duplicate(true)
	var perfect: bool=schedule_valid and eligible_total>0 and eligible_destroyed==eligible_total
	return {"stage":stage_index,"eligible_destroyed":eligible_destroyed,"eligible_total":eligible_total,
		"scenery_total":scenery_total,"scenery_destroyed":scenery_destroyed,
		"kill_rate":kill_rate(),"kill_percent":kill_rate()*100.0,"perfect":perfect,
		"perfect_bonus":PERFECT_BONUS_PER_STAGE*(stage_index+1) if perfect else 0,
		"boss_destroyed":_destroyed.has(BOSS_ID),"schedule_valid":schedule_valid}

func finish() -> Dictionary:
	if not finished:
		_result=snapshot()
		finished=true
	return _result.duplicate(true)

func claim_perfect_bonus() -> int:
	# Returning a immutable result's bonus repeatedly must never pay it twice.
	# Only a committed finish may award; merely inspecting live progress cannot.
	if not finished or _bonus_claimed: return 0
	_bonus_claimed=true
	return int(_result.get("perfect_bonus",0))
