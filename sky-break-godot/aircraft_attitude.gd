extends RefCounted
## Visual-only ordinary aircraft steering. Authored positions, muzzle directions,
## contact circles and rotor-local animation remain owned by their existing code.
## Keep heading and yaw velocity per actor, never infer them from Euler extraction.
const Encounters = preload("res://campaign_encounters.gd")
const HELICOPTERS := ["ah1z", "ka52"]
const MIN_SPEED_SQUARED := .0001
const INTEGRATION_STEP := 1.0 / 120.0
const HELICOPTER_RATE := deg_to_rad(150.0)
const HELICOPTER_ACCELERATION := deg_to_rad(720.0)
const FIXED_WING_RATE := deg_to_rad(180.0)
const FIXED_WING_ACCELERATION := deg_to_rad(900.0)

static func preview_seconds(kind: String) -> float:
	# Aim along a short chord of the unchanged path, beginning the visible turn
	# before insertion/shelf/withdrawal corners instead of sliding after them.
	return .40 if kind in HELICOPTERS else .16

static func tick_campaign(e: Dictionary, velocity: Vector2, dt: float) -> void:
	if bool(e.get("ground",false)): return
	var future: Vector2 = Encounters.position_at(e,float(e.age)+preview_seconds(str(e.kind)))
	tick(e,velocity,dt,heading(future-Vector2(e.pos),float(e.get("visual_heading_target",PI))))

static func heading(velocity: Vector2, fallback: float = PI) -> float:
	return atan2(-velocity.x, -velocity.y) if velocity.length_squared() > MIN_SPEED_SQUARED else fallback

static func initialize(e: Dictionary, velocity: Vector2, initial_heading: float = NAN) -> void:
	if bool(e.get("ground", false)): return
	var yaw := initial_heading if is_finite(initial_heading) else heading(velocity)
	e.visual_heading = yaw
	e.visual_heading_target = yaw
	e.visual_yaw_velocity = 0.0
	e.node.rotation.y = yaw

static func tick(e: Dictionary, velocity: Vector2, dt: float, target_heading: float = NAN) -> void:
	if bool(e.get("ground", false)) or dt <= 0.0 or not is_finite(dt): return
	if not e.has("visual_heading"): initialize(e, velocity)
	var helicopter: bool = str(e.kind) in HELICOPTERS
	var max_rate := HELICOPTER_RATE if helicopter else FIXED_WING_RATE
	var max_acceleration := HELICOPTER_ACCELERATION if helicopter else FIXED_WING_ACCELERATION
	var response := .065 if helicopter else .045
	var rate_response := .055 if helicopter else .045
	var target := target_heading if is_finite(target_heading) else heading(velocity, float(e.visual_heading_target))
	e.visual_heading_target = target
	var yaw: float = e.visual_heading
	var rate: float = e.visual_yaw_velocity
	var remaining := dt
	# Fixed small integration steps make the limit stable in 30/60/120 Hz labs.
	# The game passes simulation time only, so pause/resume adds no wall-time jump.
	while remaining > .0000001:
		var step := minf(remaining, INTEGRATION_STEP)
		var error := wrapf(target - yaw, -PI, PI)
		# An exact 180-degree retreat has two equivalent shortest arcs. Preserve
		# the current turn direction, or choose the authored side deterministically.
		if absf(absf(error) - PI) < .00001:
			var turn_side := signf(rate) if absf(rate) > .0001 else signf(float(e.get("side", 1.0)))
			error = PI * (turn_side if turn_side != 0.0 else 1.0)
		var desired_rate := clampf(error / response, -max_rate, max_rate)
		var acceleration := clampf((desired_rate - rate) / rate_response, -max_acceleration, max_acceleration)
		var next_rate := clampf(rate + acceleration * step, -max_rate, max_rate)
		yaw += (rate + next_rate) * .5 * step
		rate = next_rate
		remaining -= step
	e.visual_heading = yaw
	e.visual_yaw_velocity = rate
	e.node.rotation.y = yaw
	# Preserve the existing modest roll/pitch presentation; yaw is independent.
	e.node.rotation.z = lerpf(e.node.rotation.z, clampf(-velocity.x * .11, -.38, .38), minf(1.0, dt * 9.0))
	e.node.rotation.x = lerpf(e.node.rotation.x, clampf(velocity.y * .014, -.08, .08), minf(1.0, dt * 5.0))
