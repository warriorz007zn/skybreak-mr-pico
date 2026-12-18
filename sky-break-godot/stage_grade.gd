extends RefCounted
const THRESHOLD_NUMERATOR := 95
const THRESHOLD_DENOMINATOR := 100
static func valid_result(result: Dictionary) -> bool:
	var killed = result.get("eligible_destroyed",-1)
	var total = result.get("eligible_total",0)
	return (killed is int) and (total is int) and total>0 and killed>=0 and killed<=total and bool(result.get("schedule_valid",false)) and bool(result.get("boss_destroyed",false))
static func grade(result: Dictionary) -> String:
	if not valid_result(result): return "none"
	var killed: int=result.eligible_destroyed
	var total: int=result.eligible_total
	if killed==total:return "perfect"
	if killed*THRESHOLD_DENOMINATOR>=total*THRESHOLD_NUMERATOR:return "break"
	return "none"
