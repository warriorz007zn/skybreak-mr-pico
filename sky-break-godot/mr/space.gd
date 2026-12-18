extends Node3D
## A seated, world-fixed stereo display. Gameplay cameras live in a different
## World3D. No head tracking, camera shake or focus zoom crosses that boundary.
const Stage := preload("res://mr/stereo_stage.gd")
const HandPointer := preload("res://mr/hand_pointer.gd")
const ControllerPointer := preload("res://mr/controller_pointer.gd")
const Bridge := preload("res://mr/input_bridge.gd")
const PORTAL := preload("res://mr/portal.gdshader")
const PANEL_SIZE := Vector2(0.62, 0.62 * 960.0 / 540.0)
const DISTANCE := 1.2
const HAND_PERMISSION := "com.picovr.permission.HAND_TRACKING"

var stage: Stage
var xr: OpenXRInterface
var origin: XROrigin3D
var head: Camera3D
var panel: MeshInstance3D
var material: ShaderMaterial
var hands := HandPointer.new()
var controllers := ControllerPointer.new()
var bridge := Bridge.new()
var preview := false
var focused := true
var _placement_frames := 0
var _requested_permission := false
var _lost_tracking := false
var _passthrough := false
var _background := Environment.new()


func _ready() -> void:
	process_priority = -100 # Sample controls before the fixed simulation ticks.
	preview = "--mr-preview" in OS.get_cmdline_user_args()
	xr = XRServer.find_interface("OpenXR") as OpenXRInterface
	if not preview and (xr == null or not xr.is_initialized()):
		# Ordinary desktop play remains available for QA without a headset.
		if OS.has_feature("android"):
			push_error("SkyBreak MR: OpenXR runtime unavailable, falling back to the flat scene.")
		set_process(false)
		get_tree().change_scene_to_file.call_deferred("res://main.tscn")
		return
	# No viewport stretching on the headset. The game retains its own pixel grid.
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	_background.background_mode = Environment.BG_COLOR
	_background.background_color = Color("061321")
	var room := WorldEnvironment.new()
	room.environment = _background
	add_child(room)
	if preview:
		head = Camera3D.new()
		head.fov = 55
		add_child(head)
	else:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		origin = XROrigin3D.new()
		add_child(origin)
		origin.current = true
		head = XRCamera3D.new()
		origin.add_child(head)
		controllers.setup(origin)
		# Multiview MSAA is optional. Only the panel frame would benefit.
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		get_viewport().use_xr = true
		xr.pose_recentered.connect(_recenter)
		xr.session_focussed.connect(_focus)
		xr.session_visible.connect(_blur)
		xr.session_stopping.connect(_blur)
		xr.session_loss_pending.connect(_blur)
	head.make_current()
	head.near = 0.04
	head.far = 20.0
	_build_display()
	stage = Stage.new()
	add_child(stage)
	stage.setup(material)
	_place()
	if not preview:
		_recenter()
		_enable_passthrough()


func _enable_passthrough() -> void:
	if _passthrough:
		return
	var alpha := XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
	if alpha in xr.get_supported_environment_blend_modes():
		_passthrough = xr.set_environment_blend_mode(alpha)
	if _passthrough:
		_background.background_color = Color.BLACK # Zero RGB for premultiplied alpha.
	get_viewport().transparent_bg = _passthrough
	print("SkyBreak MR | OpenXR blend modes ", xr.get_supported_environment_blend_modes(),
		" | passthrough ", _passthrough)


func _build_display() -> void:
	panel = MeshInstance3D.new()
	panel.name = "PortraitStage"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	panel.mesh = quad
	material = ShaderMaterial.new()
	material.shader = PORTAL
	panel.material_override = material
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(panel)
	# A narrow chassis makes the game boundary legible against a bright room.
	_trim(Vector3(0, 0, -0.010), Vector3(PANEL_SIZE.x + .019, PANEL_SIZE.y + .019, .017), Color("10283a"))
	for side in [-1.0, 1.0]:
		_trim(Vector3(side * (PANEL_SIZE.x * .5 + .004), 0, -.001),
			Vector3(.002, PANEL_SIZE.y, .002), Color("316177"))
		for end in [-1.0, 1.0]:
			var y: float = end * (PANEL_SIZE.y * .5 + .004)
			_trim(Vector3(side * (PANEL_SIZE.x * .5 - .026), y, -.001),
				Vector3(.062, .0025, .002), Color("53e4ee") if end > 0 else Color("ffac58"))


func _trim(at: Vector3, size: Vector3, color: Color) -> void:
	var strip := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	strip.mesh = shape
	strip.position = at
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var surface := StandardMaterial3D.new()
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.albedo_color = color
	strip.material_override = surface
	panel.add_child(strip)


func _place() -> void:
	# Keep yaw, discard pitch and roll. Position once, not head-locked.
	var ahead := -head.global_basis.z
	ahead.y = 0.0
	if ahead.length_squared() < .01:
		ahead = Vector3.FORWARD
	ahead = ahead.normalized()
	panel.global_transform = Transform3D(Basis.looking_at(ahead, Vector3.UP),
		head.global_position + ahead * DISTANCE)


func _recenter() -> void:
	_cancel()
	# Re-centering can be signalled before the new tracking pose is available.
	_placement_frames = 4


func _focus() -> void:
	focused = true
	if stage != null:
		stage.game.application_focused = true
		stage.game.performance_overlay.resume()
		if not preview:
			_enable_passthrough()
		_recenter()


func _blur() -> void:
	focused = false
	_cancel()
	if stage != null:
		stage.game.performance_overlay.suspend()
		stage.game._auto_pause()


func _cancel() -> void:
	hands.reset()
	controllers.reset()
	if stage != null:
		bridge.cancel(stage.game)
		material.set_shader_parameter("cursor_px", Bridge.HIDDEN)


func _process(delta: float) -> void:
	if preview or not focused or stage == null:
		return
	# The head pose is refreshed by OpenXRInterface.process() in Godot 4.6.
	# Wait for a valid pose before locking the display into the room.
	var tracker := XRServer.get_tracker(&"head") as XRPositionalTracker
	var pose := tracker.get_pose(&"default") if tracker else null
	if pose == null or not pose.has_tracking_data or pose.tracking_confidence == XRPose.XR_TRACKING_CONFIDENCE_NONE:
		if _placement_frames == 0 and not _lost_tracking:
			_lost_tracking = true
			_cancel()
			stage.game._auto_pause()
		return
	_lost_tracking = false
	if _placement_frames > 0:
		_place()
		_placement_frames -= 1
		return
	if not _requested_permission and OS.has_feature("android"):
		_requested_permission = true
		if HAND_PERMISSION not in OS.get_granted_permissions():
			OS.request_permission(HAND_PERMISSION)
	var sample := hands.tick(delta, panel, PANEL_SIZE, head, stage.game,
		stage.game.mr_control_mode, stage.game.mr_sensitivity)
	if sample.tracked or sample.cancelled:
		var stopped := controllers.reset()
		if stopped.cancelled:
			sample = stopped
			hands.reset()
	else:
		sample = controllers.tick(panel, PANEL_SIZE)
	_submit(sample)


func _submit(sample: Dictionary) -> void:
	bridge.submit(stage.game, sample)
	material.set_shader_parameter("cursor_px", bridge.cursor(stage.game))
	material.set_shader_parameter("pressed", bridge.pressed)


func _input(event: InputEvent) -> void:
	if stage == null:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_R:
		if preview:
			_place()
		else:
			_recenter()
	if not preview:
		return
	# A software-rendered preview exercises the same game, lenses and input bridge.
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var ray := head.project_ray_normal(event.position)
		var point: Variant = Plane(panel.global_basis.z, panel.global_position).intersects_ray(head.global_position, ray)
		if point == null:
			return
		var local := panel.to_local(point)
		var pixel := (Vector2(local.x, -local.y) / PANEL_SIZE + Vector2.ONE * 0.5) * Bridge.VIEW
		var down: bool = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		_submit({"visible": true, "position": pixel, "down": down, "cancelled": false})
