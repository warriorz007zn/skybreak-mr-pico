extends RefCounted
## This module never creates shot geometry, assigns a radius or edits kinematics.
const Registry = preload("res://combat_registry.gd")
const Projectiles = preload("res://campaign_projectiles.gd")
const PRIMITIVES := ["SB-P001", "SB-P002", "SB-P003", "SB-P004"]

static func compositions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in Registry.enemy_compositions().get("compositions", []):
		result.append(item.duplicate(true))
	return result

static func definition(pattern: int) -> Dictionary:
	if pattern < 0: return {}
	for item in compositions():
		for candidate in item.get("patterns", []):
			if int(candidate) == pattern: return item
	push_error("Unregistered ordinary enemy attack: %d" % pattern)
	return {}

static func profile(pattern: int, shots: int = 1, pulse: int = 0, side: float = 1.0) -> Dictionary:
	var result: Dictionary = definition(pattern)
	if result.is_empty(): return {}
	var selected: Array=[]
	for layer in result.layers:
		var every: int=maxi(1,int(layer.get("every",1)))
		var offset: int=int(layer.get("offset",0))
		if pulse<offset or (pulse-offset)%every!=0:continue
		var options: Dictionary = layer.options.duplicate(true)
		options.rounds = clampi(maxi(shots, pulse + 1), 1, 48)
		if layer.has("direction_steps_deg"):
			var sequence: Array = layer.direction_steps_deg
			if not sequence.is_empty(): options.direction_deg = float(options.get("direction_deg", 0.0)) + float(sequence[posmod(pulse, sequence.size())])
		if bool(layer.get("mirror_side", false)):
			options.direction_deg = float(options.get("direction_deg", 0.0)) * (-1.0 if side < 0.0 else 1.0)
		var body: Dictionary = Projectiles.body(str(layer.body_id))
		var speed: float = float(body.get("speed", 5.5))
		layer.options = options
		layer.motion = {"speed": speed}
		layer.lifetime = float(body.get("ttl_seconds", 8.0))
		layer.preset_id = layer.pattern_id
		selected.append(layer)
	result.layers=selected
	return result

static func target_for(game, actor: Dictionary, spec: Dictionary) -> Vector2:
	match str(spec.get("target", "player")):
		"warning_snapshot": return Vector2(actor.get("locked_target", game.player_pos))
		"gap_snapshot": return Vector2(float(actor.get("gap_x", 0.0)), Vector2(actor.get("locked_target", game.player_pos)).y)
	return Vector2(game.player_pos)

static func emit(game, actor: Dictionary, origins: Array[Vector2]) -> int:
	if origins.is_empty(): return 0
	var pulse: int = int(actor.get("shot_cursor", 0))
	var spec: Dictionary = profile(int(actor.get("pattern", 100)), maxi(pulse + 1, actor.get("fire_times", []).size()), pulse, float(actor.get("side", 1.0)))
	if spec.is_empty(): return 0
	# Explicit ordinary launch-speed choice, still inside each registered body's
	# supported bounds. The normalized motion keeps its true initial speed.
	var rank_scale:float=game._rank_speed_for_enemy(actor) if game.has_method("_rank_speed_for_enemy") else 1.0
	if rank_scale!=1.0:
		for layer in spec.layers:
			var body:Dictionary=Projectiles.body(str(layer.body_id))
			layer.motion.speed=clampf(float(layer.motion.speed)*rank_scale,float(body.min_speed),float(body.max_speed))
	var target: Vector2 = target_for(game, actor, spec)
	if not target.is_finite(): return 0
	var needed := 0
	for layer in spec.layers:
		if str(layer.pattern_id) not in PRIMITIVES or Projectiles.body(str(layer.body_id)).is_empty(): return 0
		var options: Dictionary = layer.options.duplicate(true)
		options.pattern_id = layer.pattern_id
		if not Registry.layer_errors(str(layer.pattern_id), str(layer.body_id), options, layer.motion).is_empty(): return 0
		var normalized: Dictionary = Projectiles.Patterns.normalize(options)
		if not bool(normalized.get("_valid", false)): return 0
		if str(layer.body_id) == "SB-B003" and str(normalized.aim_mode) not in ["snapshot", "locked_first"]: return 0
		needed += Projectiles.Patterns.shots_per_event(options)
	for origin in origins:
		if not origin.is_finite(): return 0
	# Reserve all JSON layers together. A full-capacity field never emits just
	# one bank or loses the aimed center of a registered composition.
	if game.bullets.size() + needed > Projectiles.limit(game):
		if bool(game.boss_spawned): game.rejected_boss_volleys += 1
		else: game.rejected_enemy_volleys += 1
		return 0
	var before: int = game.bullets.size()
	for index in range(spec.layers.size()):
		var layer: Dictionary = spec.layers[index]
		var origin: Vector2 = origins[index % origins.size()]
		var layer_start: int = game.bullets.size()
		Projectiles.emit(game, origin, target, str(layer.pattern_id), pulse, layer.options, str(layer.body_id), layer.motion, float(layer.lifetime))
		for shot_index in range(layer_start, game.bullets.size()):
			var bullet: Dictionary = game.bullets[shot_index]
			bullet.campaign_composition_id = spec.id
			bullet.campaign_layer_id = layer.id
			bullet.normal_role = str(spec.role)
	actor.locked_aim = (target - origins[0]).normalized()
	actor.composition_id = spec.id
	return game.bullets.size() - before
