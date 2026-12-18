extends RefCounted
## A single virtual pointer for a 540 x 960 SubViewport. Hover is absolute.
## Flight is a relative drag. Only clamp the drawn cursor, not drag events.

const Stick := preload("res://mr/flight_stick.gd")
enum Mode { PINCH, FOLLOW, STICK, PRECISION }
const GAINS := [0.78, 1.0, 1.28]
# main._drag converts virtual pixels into world units (Y has a 1.1 multiplier).
# A standard, open-hand sweep of ~12.5 x 18 cm spans the whole flight area.
const FOLLOW_GAIN := Vector2(3200.0, 3450.0)
const MAX_FOLLOW_SPEED := 1750.0
const STICK_DEAD_ZONE := 0.008
const STICK_THROW := 0.056
const STICK_SPEED := 540.0
const STICK_CENTRE := Vector3(0.19, -0.14, -0.425)
const VIEW := Vector2(540.0, 960.0)
const TURN_ON := 0.023  # Fingertip separation in metres.
const TURN_OFF := 0.037
const OPEN_TIME := 0.050
const CLOSE_TIME := 0.016
# Menu taps only. Never extend a flight drag or infer a press/release.
const AIM_GAP := 0.045  # Stabilise aim before contact, without changing TURN_ON.
const AIM_HOLD := 0.18
const TAP_TRAVEL := 0.020  # Metres in the plane of the panel.
const TIP_GRACE := 0.050
const DRAG_PX_PER_METRE := 2600.0
const REQUIRED := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
const INDEX_BASE := XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL
const INDEX := XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP
const THUMB := XRHandTracker.HAND_JOINT_THUMB_TIP

# Unscaled OpenXR tracking space. Use the knuckle to point so closing the
# fingertips does not pull the cursor off a small button.
class Sample:
	var knuckle: Vector3
	var gap: float
	var grip: Vector3
	var tips_tracked := true

	func _init(point: Vector3, separation: float, contact := Vector3.INF) -> void:
		knuckle = point
		gap = separation
		grip = contact if contact.is_finite() else point

var _mode: int = Mode.PINCH
var _gain := 1.0
var _steering := false
var _steer_cursor := VIEW * 0.5
var _steer_axes := Basis.IDENTITY
var _reference := Vector3.ZERO
var _settle := 0.0
var _fine := false
var _stick: Stick
var _stick_frame := Transform3D.IDENTITY
var _stick_side := 1
var _placed := false
var _stick_offset := Vector2.ZERO
var _near_stick := false
var _last_contact := Vector3.ZERO
var _ui_hold := false
var _side := 0  # 1 right, -1 left. The other hand cannot steal an active drag.
var _cursor := VIEW * 0.5
var _open_time := 0.0
var _close_time := 0.0
var _closing := 0.0
var _button_held := false
var _missing_tips := 0.0
var _down := false
var _resume_hover := false
var _last := Vector3.ZERO
var _grab_point := Vector3.ZERO
var _grab_cursor := Vector2.ZERO
var _grab_axes := Basis.IDENTITY


func tick(delta: float, panel: Node3D, panel_size: Vector2, head: Node3D,
		game = null, mode: int = Mode.PINCH, sensitivity := 1) -> Dictionary:
	if not is_instance_valid(panel) or not is_instance_valid(head):
		return reset()
	# Match XRPose.get_adjusted_transform() and XROrigin3D. XRHandTracker
	# provides unadjusted play-space joints, not world or palm-local poses.
	var origin := XRServer.world_origin * XRServer.get_reference_frame()
	var to_tracking := origin.scaled_local(Vector3.ONE * XRServer.world_scale).affine_inverse()
	var surface := to_tracking * panel.global_transform
	var eye := to_tracking * head.global_position
	var axes := surface.basis.orthonormalized()
	var distance := axes.z.dot(eye - surface.origin)
	if distance < 0.1 or not eye.is_finite() or not surface.is_finite():
		return reset()
	# At a 1.2 m panel, cover the entire UI with ~20 x 34 cm of seated reach.
	var span := (panel_size * 0.38 / distance).clamp(Vector2(0.18, 0.28), Vector2(0.28, 0.38))
	# Menus and view transitions always retain the original point-and-pinch UI.
	var flying: bool = game != null and game.state in [game.State.PLAYING, game.State.BOSS_DEFEAT] \
		and not (game.settings_open or game.restart_confirmation or game.cpu_demo.active \
		or game.gameplay_view.transitioning or game.visual_controls.open or game.time_controls.expanded)
	var scheme: int = mode if flying else Mode.PINCH
	var gain: int = sensitivity if flying else 1
	var allow_partial := scheme in [Mode.FOLLOW, Mode.PRECISION] and not _down
	if scheme == Mode.PINCH:
		allow_partial = _button_held or (not _down and _open_time >= OPEN_TIME)
	var result := advance(delta, _sample(&"/user/hand_tracker/right", allow_partial),
		_sample(&"/user/hand_tracker/left", allow_partial), eye, axes, span, scheme, gain, game)
	if _mode == Mode.STICK and _placed:
		if not is_instance_valid(_stick):
			_stick = Stick.new()
			panel.add_child(_stick)
		# Keep the grip on the same side through a brief tracking dropout.
		var frame := _stick_frame.translated_local(_stick_position(_stick_side))
		var aim := frame.affine_inverse() * _last_contact if _side else Vector3.INF
		_stick.display(to_tracking.affine_inverse() * frame, _stick_offset, _near_stick, _steering, aim)
	return result


func _sample(path: StringName, allow_partial := false) -> Sample:
	var hand := XRServer.get_tracker(path) as XRHandTracker
	if hand == null or not hand.has_tracking_data:
		return null
	# Some runtimes do not expose the optional hand-tracking data-source extension.
	if hand.hand_tracking_source in [XRHandTracker.HAND_TRACKING_SOURCE_NOT_TRACKED, XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER]:
		return null
	if (hand.get_hand_joint_flags(INDEX_BASE) & REQUIRED) != REQUIRED:
		return null
	var point := hand.get_hand_joint_transform(INDEX_BASE).origin
	for joint in [INDEX, THUMB]:
		if (hand.get_hand_joint_flags(joint) & REQUIRED) != REQUIRED:
			# A visible knuckle can maintain a button capture briefly. Only
			# two tracked tips can start a pinch or confirm its release.
			if allow_partial:
				var partial := Sample.new(point, (TURN_OFF + TURN_ON) * 0.5)
				partial.tips_tracked = false
				return partial
			return null
	var index := hand.get_hand_joint_transform(INDEX).origin
	var thumb := hand.get_hand_joint_transform(THUMB).origin
	if not point.is_finite() or not index.is_finite() or not thumb.is_finite():
		return null
	if point.distance_to(index) > 0.18 or point.distance_to(thumb) > 0.21:
		return null
	return Sample.new(point, index.distance_to(thumb), (index + thumb) * 0.5)


func _usable(hand: Sample, eye: Vector3, axes: Basis) -> bool:
	if hand == null or not hand.knuckle.is_finite() or not is_finite(hand.gap):
		return false
	var offset := hand.knuckle - eye
	return hand.gap >= 0.0 and hand.gap < 0.22 and offset.dot(axes.z) < -0.08 and offset.length() < 1.0


# Public for deterministic input tests. A missing or occluded hand is null.
func advance(delta: float, right: Sample, left: Sample, eye := Vector3.ZERO,
		axes := Basis.IDENTITY, span := Vector2(0.20, 0.34), mode: int = Mode.PINCH,
		sensitivity := 1, game = null) -> Dictionary:
	var gain: float = GAINS[clampi(sensitivity, 0, GAINS.size() - 1)]
	if _mode != mode or _gain != gain:
		_mode = mode
		_gain = gain
		var prior := reset()
		if prior.cancelled:
			return prior
	if mode == Mode.STICK and not _placed:
		_stick_frame = Transform3D(axes, eye)
		_placed = true
	var was_pinched := _down
	var point := _pointer(delta, right, left, eye, axes, span, game)
	if mode == Mode.PINCH or not point.tracked:
		return point

	var hand := right if _side == 1 else left
	var over_button: bool = game != null and (game.MenuUI.FLIGHT_PAUSE.has_point(point.position) \
		or game.time_controls.over_controls(game, point.position) \
		or game.visual_controls.over_controls(game, point.position))
	if mode == Mode.STICK:
		_stick_side = _side
		_last_contact = hand.grip
		_near_stick = _at_grip(hand, _side)
	# A synthetic drag never presses a button. Hover with an open hand to
	# disengage it first. A physical press owns its gesture until release.
	if not _down:
		_ui_hold = false
	elif not was_pinched:
		_ui_hold = over_button and not _steering
	if _ui_hold or (not _down and over_button):
		_end_steering()
		return point
	if mode == Mode.STICK:
		if not _down or (not _steering and (was_pinched or not _near_stick)):
			_end_steering()
			point.down = false
			return point
	else:
		_settle += minf(delta, 0.025)
		if _settle < OPEN_TIME:
			point.down = false
			return point

	var precision := mode == Mode.PRECISION and _down
	if not _steering:
		_steering = true
		_steer_axes = axes
		_steer_cursor = VIEW * 0.5
		_reference = hand.knuckle
	if precision != _fine:
		# Changing gain is a clutch. Never multiply the entire prior drag.
		_fine = precision
		_reference = hand.knuckle
	var offset := _steer_axes.transposed() * (hand.knuckle - _reference)
	var plane := Vector2(offset.x, -offset.y)
	if mode == Mode.STICK:
		_stick_offset = (plane * _gain / STICK_THROW).limit_length()
		var drive := stick_response(_stick_offset)
		_steer_cursor += Vector2(drive.x, drive.y / 1.1) * STICK_SPEED * minf(delta, 0.05)
	else:
		_follow_hand(plane, delta)
	point.position = _steer_cursor
	point.down = true
	return point


static func stick_response(unit: Vector2) -> Vector2:
	# Radial response keeps diagonal speed equal to axis speed. A shallow
	# slope just after the dead zone permits deliberate fine corrections.
	var dead := STICK_DEAD_ZONE / STICK_THROW
	var t := clampf((unit.length() - dead) / (1.0 - dead), 0.0, 1.0)
	return unit.normalized() * t * (0.25 + 0.75 * t)


func _follow_hand(delta_xy: Vector2, dt: float) -> void:
	# Filter in physical space. A small resting radius absorbs tremor, while
	# quick sweeps lower the time constant and avoid trailing the hand.
	var length := delta_xy.length()
	if length <= 0.0009:
		return
	var tau := lerpf(0.024, 0.009, smoothstep(0.001, 0.012, length))
	var step := delta_xy * ((length - 0.0009) / length) * (1.0 - exp(-dt / tau))
	var scale := FOLLOW_GAIN * _gain * (0.33 if _fine else 1.0)
	var pixels := (step * scale).limit_length(MAX_FOLLOW_SPEED * minf(dt, 0.05))
	# Retain a small clipped remainder so a quick stroke reaches the same
	# endpoint without building up an unbounded tail after a tracking jump.
	var residual := (delta_xy - pixels / scale).limit_length(0.012)
	var consumed := delta_xy - residual
	_reference += _steer_axes * Vector3(consumed.x, -consumed.y, 0.0)
	_steer_cursor += pixels


static func _stick_position(side: int) -> Vector3:
	return Vector3(STICK_CENTRE.x * side, STICK_CENTRE.y, STICK_CENTRE.z)


func _at_grip(hand: Sample, side: int) -> bool:
	var offset := _stick_frame.affine_inverse() * hand.grip - _stick_position(side)
	return Vector2(offset.x, offset.y).length() < 0.069 and absf(offset.z) < 0.112


func _end_steering() -> void:
	_steering = false
	_stick_offset = Vector2.ZERO
	_fine = false
	_settle = 0.0


func _over_button(game) -> bool:
	if game == null or _mode != Mode.PINCH or game.restart_confirmation:
		return false
	if game.menu_ui.active(game):
		return not game.menu_ui.action_at(game, _cursor).is_empty()
	return game.result_ui.owns_surface(game) and not game.result_ui.action_at(game, _cursor).is_empty()


func _pointer(delta: float, right: Sample, left: Sample, eye: Vector3, axes: Basis, span: Vector2, game) -> Dictionary:
	if delta <= 0.0 or delta > 0.15 or not is_finite(delta):
		return _lose_hand()
	# Let the hand reaching the lever take ownership over an idle second hand.
	if _mode == Mode.STICK and not _down and not _steering and _side != 0:
		var other := left if _side == 1 else right
		var owner := right if _side == 1 else left
		if _usable(other, eye, axes) and _at_grip(other, -_side) and (not _usable(owner, eye, axes) or not _at_grip(owner, _side)):
			_side = -_side
			_open_time = 0.0
			_close_time = 0.0
			_resume_hover = true
			_last = other.knuckle
	var fresh := _side == 0
	if fresh:
		var has_right := _usable(right, eye, axes)
		var has_left := _usable(left, eye, axes)
		if not has_left and not has_right:
			return _lose_hand()
		# An open left hand takes priority over a resting closed right hand.
		_side = -1 if has_left and (not has_right or (left.gap >= TURN_OFF and right.gap < TURN_OFF)) else 1
	var hand := right if _side == 1 else left
	if not _usable(hand, eye, axes):
		return _lose_hand()
	# Reject implausible steps from tracking resets rather than steering across the room.
	if not fresh and hand.knuckle.distance_to(_last) > 0.07 + 4.0 * delta:
		return _lose_hand()
	# The first sample of a fast pinch can already be occluded. Keep an
	# armed hover only on the same hand and only over a menu button.
	if not hand.tips_tracked and _mode == Mode.PINCH and not _button_held:
		if fresh or not _over_button(game):
			return _lose_hand()
		_button_held = true
		_grab_point = _last
		_grab_axes = axes
	_last = hand.knuckle

	if _button_held:
		# Cancel a swipe even if the last movement and release share one
		# frame. As in flight, depth motion does not move the pointer.
		var drift := _grab_axes.transposed() * (hand.knuckle - _grab_point)
		if Vector2(drift.x, drift.y).length() > TAP_TRAVEL:
			if _down or not hand.tips_tracked or hand.gap <= TURN_ON:
				return _lose_hand()
			_button_held = false
		elif not hand.tips_tracked:
			_missing_tips += delta
			_close_time = 0.0
			return _state() if _missing_tips <= TIP_GRACE else _lose_hand()
	_missing_tips = 0.0

	if _down:
		if hand.gap >= TURN_OFF:
			_down = false
			_button_held = false
			_closing = 0.0
			_resume_hover = true
			_open_time = 0.0
			_close_time = 0.0
			# No motion on release, even if the filtered cursor was still catching up.
			return _state()
		if _button_held:
			return _state()
		# Freeze the basis on press. Turning the head or moving the panel must
		# not move the aircraft. Hand motion in depth does not steer it either.
		var offset := _grab_axes.transposed() * (hand.knuckle - _grab_point)
		var target := _grab_cursor + Vector2(offset.x, -offset.y) * DRAG_PX_PER_METRE * _gain
		_follow(target, delta, 0.016)
		return _state()

	if _open_time < OPEN_TIME:
		# Require a deliberate open hand on initial acquisition, after every
		# interruption and after release. A hand returning closed cannot click.
		_open_time = _open_time + minf(delta, 0.025) if hand.gap >= TURN_OFF else 0.0
	# Keep the last visible aim while the fingertips come together. A
	# relaxed, half-open hand must still be able to move across the menu.
	if _mode == Mode.PINCH and hand.gap < AIM_GAP:
		if _closing == 0.0 and _open_time >= OPEN_TIME:
			_button_held = _over_button(game)
			if _button_held:
				_grab_point = hand.knuckle
				_grab_axes = axes
		_closing += delta
		if _closing > AIM_HOLD:
			_button_held = false
	else:
		_closing = 0.0
		_button_held = false
	if _open_time >= OPEN_TIME and hand.gap <= TURN_ON:
		_close_time += minf(delta, 0.011)
		if _close_time >= CLOSE_TIME:
			_down = true
			_button_held = _over_button(game)
			_grab_point = hand.knuckle
			_grab_cursor = _cursor
			_grab_axes = axes
		return _state()
	_close_time = 0.0
	if _button_held:
		return _state()
	var p := axes.transposed() * (hand.knuckle - eye)
	# Controls are centred at chest height, on the side of the active hand.
	var hover := (Vector2(p.x - _side * 0.11, -p.y - 0.20) / span + Vector2.ONE * 0.5) * VIEW
	hover = hover.clamp(Vector2.ZERO, VIEW - Vector2.ONE)
	if fresh or _resume_hover:
		_cursor = hover
		_resume_hover = false
	else:
		_follow(hover, delta, 0.032)
	return _state()


func _follow(target: Vector2, delta: float, tau: float) -> void:
	# A small radial dead zone suppresses sub-millimetre tremor without
	# accumulating drift. The filter is independent of the display refresh rate.
	var d := target - _cursor
	if d.length() > 3.0:
		_cursor += (d - d.normalized() * 3.0) * (1.0 - exp(-delta / tau))


func reset() -> Dictionary:
	_placed = false
	if is_instance_valid(_stick):
		_stick.hide()
	return _lose_hand()


func _lose_hand() -> Dictionary:
	var was_down := _down or _steering
	_end_steering()
	_ui_hold = false
	_near_stick = false
	_side = 0
	_button_held = false
	_closing = 0.0
	_missing_tips = 0.0
	_resume_hover = false
	_down = false
	_open_time = 0.0
	_close_time = 0.0
	return _state(was_down)


func _state(cancelled := false) -> Dictionary:
	return {"visible": _side != 0, "position": _cursor, "down": _down,
		"cancelled": cancelled, "tracked": _side != 0}
