extends RefCounted
## One damage scale shared by ordinary shots and the temporary focus weapon.
## All-stream DPS assumes every projectile hits; narrow silhouettes receive less.
const MAX_POWER := 5
const GAINS := [1.0,1.0,1.0,1.12,1.15]
const DPS := [16.0,22.0,28.0,38.08,46.0]
static func gain(power: int) -> float:
	return GAINS[clampi(power,1,MAX_POWER)-1]
