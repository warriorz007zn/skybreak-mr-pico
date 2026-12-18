extends RefCounted
const SCORES := [
	[
		{"id":"swan_bait_and_turn","modes":[0,1,0,2,1,2],"rests":[0.0,.20,0.0,.55,0.0,.70]},
		{"id":"swan_counter_rotation_readback","modes":[1,0,1,2],"rests":[0.0,.35,0.0,.60]},
		{"id":"swan_heavy_answer","modes":[0,1,0,2,1,2],"rests":[0.0,0.0,.25,.40,0.0,.55]},
	],
]
static func beat(_stage: int, phase: int, section: int) -> Dictionary:
	var score: Dictionary=SCORES[0][clampi(phase,0,2)]
	var index: int=posmod(section,score.modes.size())
	return {"score_id":score.id,"beat":index,"length":score.modes.size(),"mode":int(score.modes[index]),"rest":float(score.rests[index])}
