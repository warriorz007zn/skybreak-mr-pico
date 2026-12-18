extends RefCounted
## Versioned controller capabilities, never gameplay difficulty or damage modifiers.
## Outcome descriptions are calibration goals, not guarantees or forced results.
const VERSION := "cpu-capabilities-dev-robot-core-20261025-r3"
const ADVANCED_VERSION := "cpu-capabilities-l1-core-contact-20261030-r16"
const PROFILE_VERSIONS := {"advanced":ADVANCED_VERSION,"intermediate":VERSION,"beginner":VERSION}
const LEGACY_ADVANCED_CONFIG := {"reaction_delay":0.12,"decision_interval":0.10,"horizon":0.90,"slices":12,"directions":16,"brake_candidates":8,"predict_curvature":true,"aim_lead":1.0,"follow_targets":true,"aim_targets":0}
const IDS := ["advanced", "intermediate", "beginner"]
# UI traversal is ascending capability; IDS remains stable for stored IDs/tests.
const CYCLE_ORDER := ["beginner", "intermediate", "advanced"]
const LABELS := {"advanced":"高级", "intermediate":"中级", "beginner":"初级"}
## aim_targets=0 means all visible targets, matching the original advanced pilot.
const CONFIGS := {
	"advanced": {"core_contact_planning":true,"core_contact_candidates":12,"reaction_delay":0.12,"decision_interval":0.10,"horizon":1.50,"slices":20,"directions":16,"brake_candidates":8,"predict_curvature":true,"aim_lead":1.0,"follow_targets":true,"aim_targets":0,"sequence_planning":true,"beam_width":8,"sequence_full_directions":8,"sequence_fine_directions":4,"segment_slices":4,"safety_margin":0.035},
	"intermediate": {"reaction_delay":0.22,"decision_interval":0.16,"horizon":0.60,"slices":8,"directions":12,"brake_candidates":3,"predict_curvature":true,"aim_lead":0.7,"follow_targets":true,"aim_targets":3},
	"beginner": {"reaction_delay":0.30,"decision_interval":0.20,"horizon":0.60,"slices":8,"directions":8,"brake_candidates":0,"predict_curvature":false,"aim_lead":0.3,"follow_targets":false,"aim_targets":1,"attention_hazards":32,"attention_radius":7.0,"position_step":0.05,"velocity_step":0.4,"motion_smoothing":0.5,"latency_compensation":1.0,"sampled_danger":false,"estimate_laser_charge":false},
}
static func normalize_id(value: Variant) -> String:
	return str(value) if str(value) in IDS else "advanced"
static func cycle_next(value: Variant) -> String:
	var current: String=normalize_id(value)
	return CYCLE_ORDER[(CYCLE_ORDER.find(current)+1)%CYCLE_ORDER.size()]

static func config(id: String) -> Dictionary:
	return CONFIGS[normalize_id(id)].duplicate(true)
static func version_for(id: String) -> String:
	return PROFILE_VERSIONS[normalize_id(id)]
static func metadata(id: String) -> Dictionary:
	id=normalize_id(id)
	return {"id":id,"version":version_for(id),"label":LABELS[id],"config":config(id)}
static func valid_metadata(value: Variant) -> bool:
	if not value is Dictionary or value.get("id") not in IDS or value.get("version")!=version_for(str(value.get("id"))) or not value.get("config") is Dictionary:return false
	var expected: Dictionary=CONFIGS[value.id].duplicate(true)
	if value.config.size()!=expected.size():return false
	for key in expected:
		if not value.config.has(key):return false
		var actual: Variant=value.config[key]
		if expected[key] is bool:
			if not actual is bool or actual!=expected[key]:return false
		elif not (actual is int or actual is float) or not is_finite(float(actual)) or float(actual)!=float(expected[key]):return false
	return true
