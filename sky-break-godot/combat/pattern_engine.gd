extends RefCounted
## Shared canonical launch geometry. It never creates, moves or draws bullets.
## All angles are degrees: 0 = down (+z), +90 = right (+x), 180 = up (-z).
## `index` is a scheduled micro-volley index, not necessarily a round index.

const MAX_BULLETS_PER_EVENT := 64
const Registry = preload("res://combat_registry.gd")
const KINDS = Registry.PATTERN_KINDS
const BASE_DEFAULTS := {
	"pattern_id":"SB-P001", "count":1, "spread_deg":0.0, "direction_deg":0.0,
	"rotation_deg":0.0, "rounds":8, "aim_mode":"fixed"
}
const NUMBER_LIMITS := {
	"count":[1.0,32.0], "spread_deg":[0.0,300.0], "direction_deg":[-180.0,180.0],
	"rotation_deg":[-90.0,90.0], "rounds":[1.0,48.0]
}
const INTEGER_FIELDS := ["count","rounds"]
static var _catalog: Array[Dictionary] = []

static func load_catalog() -> Array[Dictionary]:
	if _catalog.is_empty(): _catalog = Registry.patterns()
	return _catalog.duplicate(true)

static func definition_by_id(pattern_id: String, catalog: Array[Dictionary] = []) -> Dictionary:
	if _catalog.is_empty() and catalog.is_empty():
		load_catalog()
	# Read cached definitions internally; duplicate only the chosen public item.
	var source: Array[Dictionary] = _catalog if catalog.is_empty() else catalog
	for definition in source:
		if str(definition.get("id", "")) == pattern_id:
			return definition.duplicate(true)
	return {}

static func normalize(options: Dictionary) -> Dictionary:
	var warnings: Array[String] = []
	var errors: Array[String] = []
	var pattern_id: String = str(options.get("pattern_id", BASE_DEFAULTS.pattern_id))
	if not KINDS.has(pattern_id):
		errors.append("未登记的弹幕基础 ID：" + pattern_id)
		pattern_id = "SB-P001"
	var definition: Dictionary = definition_by_id(pattern_id)
	var defaults: Dictionary = BASE_DEFAULTS.duplicate(true)
	defaults.merge(definition.get("defaults", {}), true)
	var config: Dictionary = {"pattern_id": pattern_id, "kind": KINDS[pattern_id]}
	for field in NUMBER_LIMITS:
		var raw: Variant = options.get(field, defaults[field])
		var number: float = float(defaults[field])
		if (raw is int or raw is float) and is_finite(float(raw)):
			number = float(raw)
		else:
			warnings.append("%s 必须是有限数值，已恢复默认值。" % field)
		var bounded: float = clampf(number, float(NUMBER_LIMITS[field][0]), float(NUMBER_LIMITS[field][1]))
		if field in INTEGER_FIELDS:
			bounded = float(roundi(bounded))
		if not is_equal_approx(number, bounded):
			warnings.append("%s 已限制为 %s。" % [field, str(bounded)])
		config[field] = int(bounded) if field in INTEGER_FIELDS else bounded
	var aim_mode: String = str(options.get("aim_mode", defaults.aim_mode))
	if not aim_mode in ["fixed", "snapshot", "locked_first"]:
		warnings.append("未知瞄准模式，已恢复默认值。")
		aim_mode = str(defaults.aim_mode)
	config["aim_mode"] = aim_mode
	# The authored field list is also the canonical control contract. Inactive
	# numeric fields have their documented neutral value, never hidden behavior.
	var active_fields: Array = definition.get("active_fields", [])
	for field in NUMBER_LIMITS:
		if not field in active_fields:
			_neutralize(config, field, BASE_DEFAULTS[field], warnings)
	if not "aim_mode" in active_fields:
		_neutralize(config, "aim_mode", str(defaults.aim_mode), warnings)
	var per_event: int = _shots_per_event(config)
	if per_event > MAX_BULLETS_PER_EVENT:
		errors.append("请求每次齐射 %d 弹超过上限 %d；本次未启动。" % [per_event, MAX_BULLETS_PER_EVENT])
	if definition.is_empty():
		errors.append("缺少弹幕配置 %s；本次未启动。" % pattern_id)
	config["warnings"] = warnings
	config["_errors"] = errors
	config["_valid"] = errors.is_empty()
	config["catalog_valid"] = not definition.is_empty()
	return config

static func _neutralize(config: Dictionary, field: String, value: Variant, warnings: Array[String]) -> void:
	if config[field] != value:
		warnings.append("当前弹幕的 %s 固定为 %s。" % [field, str(value)])
	config[field] = value

static func _shots_per_event(config: Dictionary) -> int:
	return int(config.count)

## Continuous and finite configurations share field ranges. Cumulative launches
## are intentionally unlimited; only the runtime's live occupancy is bounded.
static func normalize_continuous(options: Dictionary) -> Dictionary:
	return normalize(options)

static func shots_per_event(options: Dictionary) -> int:
	return _shots_per_event(normalize(options))

static func direction_from_degrees(angle_deg: float) -> Vector2:
	var radians: float = deg_to_rad(angle_deg)
	return Vector2(sin(radians), cos(radians))

static func volley_continuous(options: Dictionary, index: int, origin: Vector2, target: Vector2) -> Array[Dictionary]:
	var config: Dictionary = normalize_continuous(options)
	if index < 0:
		return []
	return _volley_normalized(config, index, origin, target, true)

static func _phase(index: int, step_deg: float) -> float:
	# Reduce only the angle, never the event index or finite rounds. Continuous
	# event 32 is genuinely phase 32, including after any recording buffer fills.
	return fposmod(float(index) * step_deg, 360.0)

static func _aim_angle(config: Dictionary, origin: Vector2, target: Vector2) -> float:
	var angle: float = float(config.direction_deg)
	if str(config.aim_mode) != "fixed" and target.is_finite():
		var delta: Vector2 = target - origin
		if delta.length_squared() > 0.000001:
			angle += rad_to_deg(atan2(delta.x, delta.y))
	return angle

static func _fan_offset(config: Dictionary, shot: int) -> float:
	return 0.0 if int(config.count) == 1 else lerpf(-float(config.spread_deg) * 0.5, float(config.spread_deg) * 0.5, float(shot) / float(int(config.count) - 1))

static func _volley_normalized(config: Dictionary, index: int, origin: Vector2, target: Vector2, _continuous: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not config._valid or not config.catalog_valid or not origin.is_finite(): return result
	var angle: float = _aim_angle(config, origin, target)
	var kind: String = config.kind
	var count: int = int(config.count)
	if kind == "spiral": angle += _phase(index, float(config.rotation_deg))
	match kind:
		"ring", "spiral":
			for shot in range(count): result.append(_spec(origin, angle + 360.0 * float(shot) / float(count), 1.0))
		"single", "fan":
			for shot in range(count): result.append(_spec(origin, angle + _fan_offset(config, shot), 1.0))
		_: return []
	if result.size() > MAX_BULLETS_PER_EVENT or result.size() != count:
		push_error("Primitive exact-count contract violated")
		return []
	return result

static func _spec(origin: Vector2, angle: float, speed_factor: float) -> Dictionary:
	return {"pos": origin, "direction": direction_from_degrees(angle), "speed_factor": speed_factor}
