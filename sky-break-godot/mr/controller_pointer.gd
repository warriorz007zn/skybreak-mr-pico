extends RefCounted
## Fallback only. The caller resets this pointer while a hand owns input.
## Godot creates the default OpenXR bindings at runtime, including on Android.
const VIEW := Vector2(540.0, 960.0)
const TRIGGER_ON := 0.65
const TRIGGER_OFF := 0.25

var _origin: XROrigin3D
var _owner: XRControllerTracker
var _armed := false
var _down := false
var _cursor := VIEW * 0.5


func setup(origin: XROrigin3D) -> void:
	reset()
	_origin = origin


func tick(panel: Node3D, panel_size: Vector2) -> Dictionary:
	if not is_instance_valid(_origin) or not is_instance_valid(panel) or panel_size.x <= 0 or panel_size.y <= 0:
		return reset()
	var local := panel.global_transform.affine_inverse() * _origin.global_transform
	for path in [&"right_hand", &"left_hand"]:
		var device := XRServer.get_tracker(path) as XRControllerTracker
		if device == null or (_owner != null and _owner != device):
			continue
		# OpenXR can leave stale poses behind when a profile disconnects.
		if device.profile.is_empty() or device.profile == "/interaction_profiles/none" or "hand_interaction" in device.profile:
			continue
		var pose := device.get_pose(&"aim")
		if pose == null or not pose.has_tracking_data or pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_HIGH:
			continue
		var aim := local * pose.get_adjusted_transform()
		var ray := -aim.basis.z.normalized()
		if aim.origin.z <= 0.0 or ray.z >= -0.05:
			continue
		var hit := aim.origin - ray * (aim.origin.z / ray.z)
		var pixel := (Vector2(hit.x, -hit.y) / panel_size + Vector2.ONE * 0.5) * VIEW
		if not pixel.is_finite() or (not _down and not Rect2(Vector2.ZERO, VIEW).has_point(pixel)):
			continue

		# Keep the visible pointer's owner until its ray leaves. While dragging,
		# continue across the edge so the game receives uninterrupted deltas.
		_owner = device
		var value: Variant = device.get_input(&"trigger")
		var trigger := float(value) if value != null else 0.0
		if device.get_input(&"select_button") or (trigger == 0.0 and device.get_input(&"trigger_click")):
			trigger = 1.0
		if not is_finite(trigger):
			return reset()
		if trigger <= TRIGGER_OFF:
			_armed = true
			_down = false
		elif _armed and trigger >= TRIGGER_ON:
			_down = true
		_cursor = pixel
		return _state()
	return reset()


func reset() -> Dictionary:
	var was_down := _down
	_owner = null
	_armed = false
	_down = false
	return _state(was_down)


func _state(cancelled := false) -> Dictionary:
	return {"visible": _owner != null, "position": _cursor, "down": _down,
		"cancelled": cancelled, "tracked": _owner != null}
