extends RefCounted
## Authored catalog files remain the source; runtime cannot invent body variants.
const BULLET_IDS: Array[String] = ["SB-B001","SB-B002","SB-B003","SB-B004","SB-B005","SB-B006","SB-B007","SB-B008","SB-B009"]
const PATTERN_IDS: Array[String] = ["SB-P001","SB-P002","SB-P003","SB-P004"]
const PATTERN_KINDS := {"SB-P001":"single","SB-P002":"fan","SB-P003":"ring","SB-P004":"spiral"}
const ENEMY_KINDS: Array[String] = ["mig29","mirage2000","f14","su25","t72","s300","ah1z","ka52"]
const FLIGHT_SHAPES: Array[String] = ["column","grid","grid2","train","vee","row"]
const FLIGHT_ROUTES: Array[String] = ["straight","bank","cross"]
static var _json: Dictionary = {}

static func _read(path: String) -> Dictionary:
	if not _json.has(path):
		if not FileAccess.file_exists(path):
			push_error("Combat registry file missing: " + path)
			return {}
		var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not value is Dictionary:
			push_error("Combat registry must be an object: " + path)
			return {}
		_json[path] = value
	return _json[path].duplicate(true)

static func body(id: String) -> Dictionary:
	if id not in BULLET_IDS: return {}
	return _read("res://combat/bodies/" + id + ".json")

static func patterns() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in PATTERN_IDS: result.append(_read("res://combat/patterns/" + id + ".json"))
	return result

static func pattern(id: String) -> Dictionary:
	if id not in PATTERN_IDS: return {}
	return _read("res://combat/patterns/" + id + ".json")

static func boss_compositions() -> Dictionary:
	return _read("res://combat/boss_compositions.json")

static func enemy_compositions() -> Dictionary:
	var result: Dictionary = _read("res://combat/enemy_compositions.json")
	return result

static func layer_errors(pattern_id: String, body_id: String, options: Dictionary, movement: Dictionary = {}) -> Array[String]:
	var errors: Array[String] = []
	if body_id not in BULLET_IDS: errors.append("Uncatalogued bullet: " + body_id)
	if pattern_id not in PATTERN_IDS:
		errors.append("Uncatalogued primitive: " + pattern_id)
		return errors
	var definition: Dictionary = pattern(pattern_id)
	var active: Array = definition.get("active_fields", [])
	if str(options.get("aim_mode", "fixed")) not in ["fixed", "snapshot", "locked_first"]: errors.append("Unknown aiming mode")
	for key in options:
		if key not in active and key not in ["pattern_id"]:
			if options[key] != definition.get("defaults", {}).get(key, null): errors.append("Hidden primitive parameter: " + str(key))
	if body_id == "SB-B003" and str(options.get("aim_mode", "fixed")) == "fixed":
		errors.append("SB-B003 is reserved for aimed shots; use snapshot or locked_first")
	for key in movement:
		if key != "speed": errors.append("Body motion override forbidden: " + str(key))
	if movement.has("speed") and body_id in BULLET_IDS:
		var b: Dictionary = body(body_id)
		var speed: float = float(movement.speed)
		if not is_finite(speed) or speed < float(b.min_speed) or speed > float(b.max_speed): errors.append("Body speed outside catalog range")
	return errors

static func weapons() -> Dictionary:
	return _read("res://combat/weapon_catalog.json")

static func weapon(id: String) -> Dictionary:
	for entry in weapons().get("weapons", []):
		if str(entry.id) == id: return entry.duplicate(true)
	return {}
