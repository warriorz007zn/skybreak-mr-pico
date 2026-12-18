extends RefCounted
const Compositions=preload("res://enemy_compositions.gd")
static func role(pattern: int) -> String:
	if pattern<0: return "payoff"
	return str(Compositions.definition(pattern).get("role","unregistered"))

static func arm(actor: Dictionary, _stage: int) -> void:
	actor.fire_times=[]
	actor.fire_warnings=[]
	var pattern: int=int(actor.pattern)
	if pattern<0: return
	var formation: Dictionary=actor.get("formation",{})
	if bool(formation.get("v32",false)) and str(formation.get("route",""))=="cross":
		# Cues start after x=±5.0. Two snapshot rounds are a short interception,
		# not an infinite stream; killing any follower cancels its own rounds.
		var entry: float=1.05/absf(Vector2(formation.velocity).x)
		actor.warning=.34
		actor.fire_times=[entry+.44,entry+.92]
		actor.fire_warnings=[.34,.32]
		return
	var speed: float=Vector2(actor.get("formation",{}).get("velocity",Vector2(0,4.6))).y
	# Cues start with the whole aircraft below the transient status strip.
	var entry: float=maxf(0,(-7.45-float(actor.pos.y))/speed)
	var cue: float=.48 if pattern == 102 else .38
	var first: float=entry+cue+.18+float(actor.get("formation",{}).get("member_index",0))*.07
	actor.warning=cue
	actor.fire_times=[first]
	actor.fire_warnings=[cue]
	if pattern==101:
		actor.fire_times.append(first+.46)
		actor.fire_warnings.append(.30)
static func fire(game, e: Dictionary) -> void:
	Compositions.emit(game,e,[Vector2(e.pos)+Vector2(0,.2)])
