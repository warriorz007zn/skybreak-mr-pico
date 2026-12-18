extends RefCounted
## The title, manual take-off and result galleries share the actual hangar,
## hero, animation clock, camera target and shadow casters. Only the lenses
## differ. The HUD continues to compose the menu at zero disparity.

const HALF_ANGLE := .009
var active := false
var second: SubViewport
var left_lens: Camera3D
var right_lens: Camera3D
var _strength := 0.0


func setup(bay, right: SubViewport, right_hud) -> void:
	second = SubViewport.new()
	second.name = "HangarRight"
	second.size = Vector2i(2, 2)
	second.size_2d_override_stretch = true
	second.render_target_update_mode = SubViewport.UPDATE_DISABLED
	second.handle_input_locally = false
	second.world_3d = bay.viewport.find_world_3d()
	right.add_child(second)
	left_lens = Camera3D.new()
	right_lens = Camera3D.new()
	bay.viewport.add_child(left_lens)
	second.add_child(right_lens)
	bay.camera.make_current()
	right_lens.make_current()
	right_hud.gallery_eye = second


func sync(game, strength: float) -> void:
	var bay = game.showcase
	var view: SubViewport = bay.viewport
	var eligible: bool = strength > 0.0 and bay.is_active and is_instance_valid(bay.active_model)
	eligible = eligible and not game.settings_open and not game.restart_confirmation
	eligible = eligible and (game.state == game.State.LAUNCHING or
		(game.state == game.State.MENU and game.menu_page == "title") or
		(game.state == game.State.STAGE_CLEAR and game.result_ui.page in ["summary", "model"]))
	if not eligible:
		if active:
			bay.camera.make_current()
			second.render_target_update_mode = SubViewport.UPDATE_DISABLED
			second.size = Vector2i(2, 2)
			if bay.is_active and view.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
				view.render_target_update_mode = SubViewport.UPDATE_ONCE
			active = false
		return
	var continuous := view.render_target_update_mode == SubViewport.UPDATE_ALWAYS
	if not active or _strength != strength or second.size != view.size:
		active = true
		_strength = strength
		left_lens.make_current()
		second.size_2d_override = view.size_2d_override
		second.size = view.size
		second.msaa_3d = view.msaa_3d
		if not continuous:
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
	# Respect the original reduced presentation cadence. Keep the two cached
	# images from exactly the same tick, even while dragging the turntable.
	second.render_target_update_mode = view.render_target_update_mode
	if view.render_target_update_mode == SubViewport.UPDATE_DISABLED:
		return
	var anchor: Vector3 = bay.active_model.global_position
	place(left_lens, bay.camera, anchor, -strength * HALF_ANGLE)
	place(right_lens, bay.camera, anchor, strength * HALF_ANGLE)


static func place(eye: Camera3D, source: Camera3D, anchor: Vector3, angle: float) -> void:
	var pose := source.global_transform
	eye.h_offset = source.h_offset
	eye.v_offset = source.v_offset
	eye.cull_mask = source.cull_mask
	if source.projection == Camera3D.PROJECTION_ORTHOGONAL:
		eye.keep_aspect = source.keep_aspect
		eye.set_orthogonal(source.size, source.near, source.far)
		var turn := Basis(pose.basis.y, angle)
		pose = Transform3D(turn * pose.basis, anchor + turn * (pose.origin - anchor))
	else:
		# Asymmetric parallel frusta give matching vertical rows. Godot measures
		# the frustum by its height, including during the launch dolly zoom.
		var distance := maxf(source.near, (pose.origin - anchor).dot(pose.basis.z))
		var height := 2.0 * source.near / source.get_camera_projection().y.y
		eye.keep_aspect = Camera3D.KEEP_HEIGHT
		eye.set_frustum(height, Vector2(-angle * source.near, 0.0), source.near, source.far)
		pose.origin += pose.basis.x * (angle * distance)
	eye.global_transform = pose
