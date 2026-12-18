extends RefCounted
## x_s(t)=x(s*t): speed/floors/caps ×s, acceleration ×s², turn rate ×s.
## This keeps acceleration from erasing the slow/fast distinction mid-flight.
const BASELINE_SCALE := .88
const ROLE_SCALES := {"slow":.60,"middle":.78,"baseline":1.0}

static func resolve(body: Dictionary, layer: Dictionary, spec: Dictionary) -> Dictionary:
	var canonical: float=lerpf(float(body.speed),float(body.max_speed),float(spec.get("speed_headroom",0.0)))
	var role: String=str(layer.get("speed_role","baseline"))
	var role_scale: float=float(ROLE_SCALES.get(role,1.0))
	return {"canonical_speed":canonical,"role":role,"time_scale":BASELINE_SCALE*role_scale,"launch_speed":canonical*BASELINE_SCALE*role_scale}

static func apply(movement: Dictionary, scale: float) -> void:
	movement.speed=float(movement.speed)*scale
	movement.min_speed=float(movement.min_speed)*scale
	movement.max_speed=float(movement.max_speed)*scale
	movement.acceleration=float(movement.acceleration)*scale*scale
	movement.curve_deg=float(movement.curve_deg)*scale
	movement.motion_delay=float(movement.motion_delay)/scale
