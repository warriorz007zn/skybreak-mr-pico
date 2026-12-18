extends RefCounted
## Route tracked input to the menu and aircraft once, independently of
## rendering. In particular the second viewport never receives input.
const MR_MOUSE := 803
const HIDDEN := Vector2(-100, -100)
const VIEW := Vector2(540, 960)

var pressed := false
var position := HIDDEN


func submit(game, sample: Dictionary) -> void:
	if sample.cancelled or not sample.visible:
		cancel(game)
		return
	var next: Vector2 = sample.position
	if not next.is_finite():
		cancel(game)
		return
	if pressed != sample.down:
		pressed = sample.down
		_button(game, next, pressed)
	elif next != position:
		var motion := InputEventMouseMotion.new()
		motion.device = MR_MOUSE
		motion.position = next
		motion.global_position = next
		motion.relative = next - position if position != HIDDEN else Vector2.ZERO
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		game._input(motion)
	position = next


func cancel(game) -> void:
	if pressed:
		game.menu_ui.clear_pointer()
		_button(game, HIDDEN, false)
		game._clear_input()
	pressed = false
	position = HIDDEN


func _button(game, point: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.device = MR_MOUSE
	event.position = point
	event.global_position = point
	event.pressed = down
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.button_index = MOUSE_BUTTON_LEFT
	game._input(event)


func cursor(game) -> Vector2:
	if position == HIDDEN:
		return HIDDEN
	# The aircraft itself is the indicator during flight. The original white
	# hit point stays readable even when the user pinches near the aircraft.
	if pressed and game.mouse_held and game.state == game.State.PLAYING:
		return HIDDEN
	return position.clamp(Vector2(2, 2), VIEW - Vector2(2, 2))
