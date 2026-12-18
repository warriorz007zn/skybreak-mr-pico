extends Node
## One unchanged 60 Hz simulation, two views of its World3D. Each eye gets a
## separate HUD so projected bullets, hit marker and telegraphs match its camera.
## The head pose belongs exclusively to the outside world, never the simulation.

const GAME := preload("res://main.tscn")
const HUD := preload("res://hud.gd")
const PIXELS := Vector2i(540, 960)
const CLEAR_PIXELS := Vector2i(900, 1600)
const PLANE_Y := 1.25
# Per-eye angles at full strength. The gentle preset halves both.
const CLASSIC_ANGLE := 0.014
const SHOULDER_ANGLE := 0.0038

var game
var left: SubViewport
var right: SubViewport
var left_eye: Camera3D
var right_eye: Camera3D
# Projection helpers for HUD geometry only. Neither renders another pass.
var left_hud_eye: Camera3D
var right_hud_eye: Camera3D
var right_hud: Node2D
var gallery := preload("res://mr/showcase_pair.gd").new()
var flyby := preload("res://mr/flyby_pair.gd").new()
var stereo := false
var material: ShaderMaterial


func setup(screen: ShaderMaterial) -> void:
	process_priority = 100 # Sync after simulation, before CanvasItem redraw.
	material = screen
	var world := World3D.new()
	left = _viewport("Left", world)
	right = _viewport("Right", world)
	game = GAME.instantiate()
	left.add_child(game)
	game._update_render_activity()
	left_eye = _lens(left)
	right_eye = _lens(right)
	left_hud_eye = _lens(left, false)
	right_hud_eye = _lens(right, false)
	var layer := CanvasLayer.new()
	right.add_child(layer)
	right_hud = HUD.new()
	right_hud.game = game
	right_hud.projectile_renderer = game.hud.projectile_renderer
	layer.add_child(right_hud)
	gallery.setup(game.showcase, right, right_hud)
	material.set_shader_parameter("left_image", left.get_texture())
	material.set_shader_parameter("right_image", right.get_texture())
	right.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sync()


func _viewport(label: String, world: World3D) -> SubViewport:
	var view := SubViewport.new()
	view.name = label
	view.size_2d_override = PIXELS
	view.size_2d_override_stretch = true
	view.size = CLEAR_PIXELS
	view.world_3d = world
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	return view


func _lens(view: SubViewport, render := true) -> Camera3D:
	var lens := Camera3D.new()
	view.add_child(lens)
	if render:
		lens.make_current()
	return lens


func _process(_delta: float) -> void:
	_sync()


func _sync() -> void:
	# Increase actual samples in both eyes, keeping UI, aiming, depth and
	# collision projection in the same logical coordinate space throughout.
	var pixels := CLEAR_PIXELS if game.mr_quality == 1 else PIXELS
	game.showcase.set_pixel_scale(float(pixels.x) / PIXELS.x)
	var aa := Viewport.MSAA_2X if game.mr_quality == 1 else Viewport.MSAA_DISABLED
	if left.size != pixels or left.msaa_3d != aa:
		for view in [left, right]:
			view.size = pixels
			view.msaa_3d = aa
	# A single center-camera mask would put both silhouettes at screen depth.
	var stereo_selected: bool = game.mr_depth > 0
	if game.unit_outlines.stereo_selected != stereo_selected:
		game.unit_outlines.stereo_selected = stereo_selected
		game.unit_outlines.update(game, 0.0)
	# The hangar lenses are independent of the stage cameras and the stationary
	# menus. Never advance a simulation or turntable twice for a stereo pair.
	var strength := 0.5 if game.mr_depth == 1 else 1.0
	gallery.sync(game, strength if stereo_selected else 0.0)
	flyby.sync(game.victory_flyby, right, strength if stereo_selected else 0.0)
	var active: bool = stereo_selected and not left.disable_3d and not game.settings_open and not game.victory_flyby.active
	active = active and game.state in [game.State.PLAYING, game.State.BOSS_DEFEAT, game.State.DEPARTING, game.State.LAUNCHING]
	var pair: bool = active or gallery.active or flyby.active
	if pair != stereo or active != is_instance_valid(game.hud.eye_camera):
		stereo = pair
		right.render_target_update_mode = SubViewport.UPDATE_ALWAYS if pair else SubViewport.UPDATE_DISABLED
		material.set_shader_parameter("stereo", pair)
		game.hud.eye_camera = left_hud_eye if active else null
		right_hud.eye_camera = right_hud_eye if active else null
		game.hud.queue_redraw()
	right.disable_3d = left.disable_3d
	if pair:
		right_hud.queue_redraw()
	if not active:
		_copy_lens(left_eye, game.camera)
		return
	var lift: Transform3D = game.gameplay_view.airspace.boss_transform
	_update_lens(left_eye, left_hud_eye, game.camera, lift, -strength)
	_update_lens(right_eye, right_hud_eye, game.camera, lift, strength)
	game.hud.queue_redraw()


static func _copy_lens(eye: Camera3D, source: Camera3D) -> void:
	eye.keep_aspect = Camera3D.KEEP_HEIGHT if source.projection == Camera3D.PROJECTION_FRUSTUM else source.keep_aspect
	match source.projection:
		Camera3D.PROJECTION_ORTHOGONAL:
			eye.set_orthogonal(source.size, source.near, source.far)
		Camera3D.PROJECTION_PERSPECTIVE:
			eye.set_perspective(source.fov, source.near, source.far)
		Camera3D.PROJECTION_FRUSTUM:
			eye.set_frustum(source.size, source.frustum_offset, source.near, source.far)
	eye.h_offset = source.h_offset
	eye.v_offset = source.v_offset
	eye.cull_mask = source.cull_mask
	eye.global_transform = source.global_transform


static func _update_lens(eye: Camera3D, hud: Camera3D, source: Camera3D, lift: Transform3D, strength: float) -> void:
	# AirspacePresentation applies a common transform to flying meshes but
	# hit markers and bullets use simulation coordinates. Conjugate the eye
	# pose by the same lift so eye(lift * point) == hud(point) for either eye.
	var pose := source.global_transform
	var distance := clampf((pose.origin.y - PLANE_Y) / maxf(0.01, pose.basis.z.y), 1.0, 100.0)
	eye.cull_mask = source.cull_mask
	hud.h_offset = source.h_offset
	hud.v_offset = source.v_offset
	var scale := lift.basis.x.length()
	eye.h_offset = source.h_offset * scale
	eye.v_offset = source.v_offset * scale
	if source.projection == Camera3D.PROJECTION_ORTHOGONAL:
		# Parallel orthographic lenses have no depth. Rotate about the
		# optical center on the flight plane, with the up axis held fixed.
		hud.keep_aspect = source.keep_aspect
		eye.keep_aspect = source.keep_aspect
		hud.set_orthogonal(source.size, source.near, source.far)
		eye.set_orthogonal(source.size, source.near, source.far)
		var pivot := pose.origin - pose.basis.z * distance
		pose.basis = pose.basis.rotated(pose.basis.y.normalized(), strength * CLASSIC_ANGLE)
		pose.origin = pivot + pose.basis.z * distance
		hud.global_transform = pose
		# Preserve near/far clipping by removing the irrelevant axial shift.
		pose.origin += lift.origin.slide(pose.basis.z.normalized())
	else:
		# Parallel, off-axis perspective keeps every row at the same height
		# in both eyes, including the edges during a view transition.
		# Godot 4.6.3 computes unproject_position using frustum height, but
		# the renderer treats it as width under KEEP_WIDTH. Force agreement.
		hud.keep_aspect = Camera3D.KEEP_HEIGHT
		eye.keep_aspect = Camera3D.KEEP_HEIGHT
		var separation := strength * SHOULDER_ANGLE * distance
		var height := 2.0 * source.near / source.get_camera_projection().y.y
		var offset := source.frustum_offset if source.projection == Camera3D.PROJECTION_FRUSTUM else Vector2.ZERO
		offset.x -= separation * source.near / distance
		hud.set_frustum(height, offset, source.near, source.far)
		eye.set_frustum(height, offset, source.near, source.far)
		pose.origin += pose.basis.x * separation
		hud.global_transform = pose
		pose.origin = lift * pose.origin
	eye.global_transform = pose
