extends RefCounted
## Geometry, aim and body remain separate. Capacity admits one complete volley.
const Patterns = preload("res://combat/pattern_engine.gd")
const Motion = preload("res://combat/bullet_motion.gd")
const NEUTRAL := Vector2(0,-4.5)
const Registry = preload("res://combat_registry.gd")
const BossSpeed = preload("res://boss_speed_policy.gd")

static func body(id: String) -> Dictionary:
	return Registry.body(id)

static func limit(game) -> int:
	return int(game._projectile_limit())

static func emit(game, origin: Vector2, target: Vector2, preset_id: String, pulse_index: int, options: Dictionary = {}, body_id: String = "SB-B001", motion: Dictionary = {}, _lifetime: float = 8.0, boss_time_scale: float = 1.0) -> int:
	if not is_finite(boss_time_scale) or boss_time_scale<=0.0 or boss_time_scale>1.0:
		push_error("Invalid Boss tempo")
		return 0
	var errors: Array[String] = Registry.layer_errors(preset_id, body_id, options, motion)
	if not errors.is_empty():
		push_error("Rejected uncatalogued combat layer: " + "; ".join(errors))
		return 0
	var config: Dictionary = options.duplicate()
	config.pattern_id = preset_id
	# Continuous phase index preserves spiral geometry throughout the campaign.
	var specs: Array[Dictionary] = Patterns.volley_continuous(config, pulse_index, NEUTRAL, target-origin+NEUTRAL)
	for spec in specs: spec.pos = Vector2(spec.pos)-NEUTRAL+origin
	return _commit_registered(game, specs, preset_id, body_id, motion, boss_time_scale)

static func _commit_registered(game, specs: Array, pattern_id: String, body_id: String, motion: Dictionary, boss_time_scale: float = 1.0) -> int:
	if specs.is_empty(): return 0
	var definition: Dictionary = body(body_id)
	if definition.is_empty(): return 0
	if game.bullets.size()+specs.size()>limit(game):
		if game.boss_spawned: game.rejected_boss_volleys += 1
		else: game.rejected_enemy_volleys += 1
		return 0
	# Runtime may use the exposed launch speed; body radius, shape, colour,
	# acceleration, curve, bounds and lifetime always come from the same catalog.
	# Boss tempo is explicit and applied once to the whole normalized trajectory.
	var movement: Dictionary = Motion.normalize(motion,definition)
	if boss_time_scale!=1.0: BossSpeed.apply(movement,boss_time_scale)
	var ttl: float = float(definition.ttl_seconds)
	for spec in specs:
		if not spec.get("pos") is Vector2 or not spec.get("direction") is Vector2: return 0
		if not Vector2(spec.pos).is_finite() or not Vector2(spec.direction).is_finite(): return 0
	var before: int = game.bullets.size()
	for spec in specs:
		var direction: Vector2 = spec.direction
		var velocity: Vector2 = direction*float(movement.speed)
		var old_count: int = game.bullets.size()
		game._bullet(Vector2(spec.pos),velocity,float(definition.radius),maxi(0,int(definition.production_type)))
		if game.bullets.size() == old_count: continue
		var shot: Dictionary = game.bullets[-1]
		shot.catalog_id = body_id
		shot.pattern_id = pattern_id
		shot.campaign_body = definition
		shot.campaign_motion = movement
		shot.campaign_lifetime = ttl
		shot.flight_initial_speed = velocity.length()
		shot.flight_direction = direction
	return game.bullets.size()-before
