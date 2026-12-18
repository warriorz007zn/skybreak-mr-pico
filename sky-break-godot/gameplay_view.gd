extends RefCounted
## Optional rendering/input projection only. Combat remains on the same X/Z plane.
## Classic mode is the original camera and original relative-input expression.
const CLASSIC := 0
const SHOULDER := 2
const MODE_NAMES := {CLASSIC:"经典俯视",SHOULDER:"低空越肩"}
const PLANE_Y := 1.25
const PerspectivePresentation = preload("res://perspective_presentation.gd")
var presentation = PerspectivePresentation.new()
const AirspacePresentation = preload("res://airspace_presentation.gd")
var airspace = AirspacePresentation.new()
# Stable legacy IDs: removed mode 1 is never remapped to shoulder mode 2.
var mode: int = CLASSIC:
	set(value):mode=normalize_mode(value)

static func normalize_mode(value: int) -> int:
	return SHOULDER if value==SHOULDER else CLASSIC
var classic_base: Transform3D
var classic_ready := false

const TRANSITION_SECONDS := .7
var transitioning := false
var transition_age := 0.0
var _source: Dictionary = {}
var _destination: Dictionary = {}
var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var fade_alpha := 0.0
var _initial_fade := 0.0
var _cross_projection := false
var _source_mode := CLASSIC
var _main_camera: Camera3D
var _intended_mode := CLASSIC
var _presentation_weight := 0.0
var _source_presentation_weight := 0.0

func restore_render_context(game) -> void:
	if transitioning and is_instance_valid(_main_camera):
		game.camera=_main_camera
		mode=_intended_mode

func world_render_mode() -> int:
	return _source_mode if transitioning and transition_age<TRANSITION_SECONDS*.5 else mode

func next_mode() -> int:
	return CLASSIC if mode==SHOULDER else SHOULDER

func _set_backdrop_fade(game,alpha: float) -> void:
	if not is_instance_valid(_fade_rect):
		if alpha<=0:return
		_fade_layer=CanvasLayer.new();_fade_layer.name="ViewTransitionFade";_fade_layer.layer=0
		game.add_child(_fade_layer)
		_fade_rect=ColorRect.new();_fade_rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
		_fade_layer.add_child(_fade_rect)
	_fade_rect.size=game.get_viewport().get_visible_rect().size
	_fade_rect.color=Color(.018,.035,.055,alpha);_fade_rect.visible=alpha>0

func reset_fade() -> void:
	if is_instance_valid(_fade_rect):_fade_rect.hide();_fade_rect.color.a=0

func release_presentation() -> void:
	reset_fade()
	if is_instance_valid(_fade_layer):_fade_layer.queue_free()
	_fade_layer=null;_fade_rect=null

func _exact(camera: Camera3D) -> Dictionary:
	return {"transform":camera.transform,"projection":camera.projection,"size":camera.size,
		"fov":camera.fov,"near":camera.near,"far":camera.far,"keep_aspect":camera.keep_aspect,
		"frustum_offset":camera.frustum_offset,"h_offset":camera.h_offset,"v_offset":camera.v_offset}

func _restore_exact(camera: Camera3D,state: Dictionary) -> void:
	camera.projection=state.projection;camera.keep_aspect=state.keep_aspect
	camera.size=state.size;camera.fov=state.fov;camera.near=state.near;camera.far=state.far
	camera.frustum_offset=state.frustum_offset;camera.transform=state.transform
	camera.h_offset=state.h_offset;camera.v_offset=state.v_offset

func _optics(camera: Camera3D) -> Dictionary:
	var anchor: Vector3=plane_point(camera,camera.get_viewport().get_visible_rect().size*.5)
	if not anchor.is_finite():anchor=camera.position-camera.basis.z*25.0
	var distance: float=maxf(.1,(camera.position-anchor).dot(camera.basis.z))
	anchor=camera.position-camera.basis.z*distance # Retain the actual optical axis even with render shake.
	var projection: Projection=camera.get_camera_projection()
	var width: float=2.0/projection.x.x if camera.projection==Camera3D.PROJECTION_ORTHOGONAL else 2.0*distance/projection.x.x
	return {"anchor":anchor,"basis":camera.basis,"width":width,"distance":distance,"exact":_exact(camera)}

func start_transition(game,next_mode: int) -> void:
	restore_render_context(game)
	var was_transitioning: bool=transitioning
	_main_camera=game.camera
	_initial_fade=fade_alpha if was_transitioning else 0.0
	_source_presentation_weight=_presentation_weight if was_transitioning else (0.0 if mode==CLASSIC else 1.0)
	_source_mode=world_render_mode() if was_transitioning else mode
	reset_fade()
	game.camera.transform=game.graze_focus.camera_base
	game.camera.size=game.graze_focus.camera_size
	_source=_optics(game.camera)
	mode=normalize_mode(next_mode);_intended_mode=mode
	apply(game.camera)
	if mode==SHOULDER:apply_shoulder(game.camera,game.player_pos)
	_destination=_optics(game.camera)
	_cross_projection=(_source.exact.projection==Camera3D.PROJECTION_ORTHOGONAL)!=(_destination.exact.projection==Camera3D.PROJECTION_ORTHOGONAL)
	transition_age=0.0;transitioning=true
	_apply_transition(game.camera,0.0)
	game.graze_focus.bind(game.camera)
	game.graze_focus.refresh_view(game.camera,Vector3(game.player_pos.x,PLANE_Y,game.player_pos.y))

func _apply_pose(camera: Camera3D,u: float,orthogonal: bool) -> void:
	var amount: float=smoothstep(0.0,1.0,u)
	if u<=0.0 and orthogonal==(_source.exact.projection==Camera3D.PROJECTION_ORTHOGONAL):
		_restore_exact(camera,_source.exact);return
	if u>=1.0 and orthogonal==(_destination.exact.projection==Camera3D.PROJECTION_ORTHOGONAL):
		_restore_exact(camera,_destination.exact);return
	var anchor: Vector3=_source.anchor.lerp(_destination.anchor,amount)
	var basis: Basis=_source.basis.orthonormalized().slerp(_destination.basis.orthonormalized(),amount).orthonormalized()
	var width: float=lerpf(_source.width,_destination.width,amount)
	var distance: float=lerpf(_source.distance,_destination.distance,amount)
	var near_plane: float=lerpf(_source.exact.near,_destination.exact.near,amount)
	var far_plane: float=maxf(distance+30.0,lerpf(_source.exact.far,_destination.exact.far,amount))
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	if orthogonal:camera.set_orthogonal(width,near_plane,far_plane)
	else:
		var viewport_size: Vector2=camera.get_viewport().get_visible_rect().size
		camera.set_frustum(width*near_plane/distance*viewport_size.y/viewport_size.x,Vector2.ZERO,near_plane,far_plane)
	camera.transform=Transform3D(basis,anchor+basis.z*distance)
	camera.h_offset=lerpf(_source.exact.h_offset,_destination.exact.h_offset,amount)
	camera.v_offset=lerpf(_source.exact.v_offset,_destination.exact.v_offset,amount)

func _apply_transition(camera: Camera3D,u: float) -> void:
	var amount: float=smoothstep(0.0,1.0,u)
	_presentation_weight=lerpf(_source_presentation_weight,0.0 if mode==CLASSIC else 1.0,amount)
	var orthogonal: bool=(_source.exact if u<.5 else _destination.exact).projection==Camera3D.PROJECTION_ORTHOGONAL
	_apply_pose(camera,u,orthogonal)
	fade_alpha=0.0
	if _cross_projection:
		# The projection seam is covered, including uneven/low-refresh frames.
		fade_alpha=lerpf(_initial_fade,1.0,smoothstep(0.0,.40,u)) if u<.5 else 1.0-smoothstep(.60,1.0,u)
	else:fade_alpha=_initial_fade*(1.0-amount)

func cancel_transition(game) -> void:
	restore_render_context(game)
	reset_fade();fade_alpha=0.0
	if not transitioning:return
	transitioning=false
	apply(game.camera)
	if mode==SHOULDER:apply_shoulder(game.camera,game.player_pos)
	game.graze_focus.bind(game.camera)
	game.graze_focus.refresh_view(game.camera,Vector3(game.player_pos.x,PLANE_Y,game.player_pos.y))

func tick_transition(game,dt: float) -> void:
	if not transitioning:return
	restore_render_context(game)
	var next_age: float=minf(TRANSITION_SECONDS,transition_age+maxf(0.0,dt))
	# A dropped frame must not skip the opaque seam. Submit a fully covered
	# midpoint frame, discarding excess presentation time (never combat time).
	if _cross_projection and transition_age<TRANSITION_SECONDS*.5 and next_age>=TRANSITION_SECONDS*.5-.000001:
		next_age=TRANSITION_SECONDS*.5
	transition_age=next_age
	var u: float=transition_age/TRANSITION_SECONDS
	_apply_transition(game.camera,u)
	if game is Node:
		# Normal combat HUD covers both world and projected hazards in one pass.
		# Opaque/early-return UI surfaces instead need a curtain behind fixed UI.
		var combat_surface: bool=not game.settings_open and (game.state in [game.State.PLAYING,game.State.BOSS_DEFEAT,game.State.DEPARTING,game.State.LOST] or (game.state==game.State.PAUSED and game.paused_from_state in [game.State.PLAYING,game.State.BOSS_DEFEAT,game.State.DEPARTING]))
		_set_backdrop_fade(game,0.0 if combat_surface else fade_alpha)
	game.graze_focus.bind(game.camera)
	game.graze_focus.refresh_view(game.camera,Vector3(game.player_pos.x,PLANE_Y,game.player_pos.y))
	if transition_age>=TRANSITION_SECONDS:
		transitioning=false;fade_alpha=0.0;reset_fade()
		game._clear_input()

func apply(camera: Camera3D) -> void:
	if not classic_ready:
		camera.position=Vector3(0,23,15)
		camera.look_at_from_position(camera.position,Vector3.ZERO)
		classic_base=camera.transform;classic_ready=true
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.near=.1;camera.far=90.0
	camera.h_offset=0.0;camera.v_offset=0.0
	if mode==CLASSIC:
		camera.projection=Camera3D.PROJECTION_ORTHOGONAL
		camera.size=11.8
		camera.transform=classic_base
		return
	apply_shoulder(camera,Vector2(0,6.6))

func apply_shoulder(camera: Camera3D,player: Vector2) -> void:
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	# Symmetric lateral tracking, not a fixed world-center camera. Eye and aim
	# share exactly the same X: no bias or movement-dependent yaw/roll. Keeping
	# the existing .72 follow preserves low/near framing and legal-edge visibility.
	var follow_x: float=player.x*.72
	var eye:=Vector3(follow_x,6.5,player.y+10.5)
	camera.position=eye
	camera.look_at_from_position(eye,Vector3(follow_x,PLANE_Y,eye.z-18.3))
	# R13 uses local ground locator shadows, not wider framing to chase distant shadows.
	camera.fov=30.0;camera.far=150.0
	# Focus binding must not recursively capture the prior zoomed size.
	camera.size=11.8

func update_camera(game) -> void:
	if mode!=SHOULDER or transitioning:return
	var anchor: Vector2=game.departure_origin if game.state==game.State.DEPARTING or (game.state==game.State.PAUSED and game.paused_from_state==game.State.DEPARTING) else game.player_pos
	apply_shoulder(game.camera,anchor)
	# Rebase presentation focus to this frame's trailing camera. Neither
	# energy, active time nor the canonical simulation camera is changed.
	game.graze_focus.bind(game.camera)
	game.graze_focus.refresh_view(game.camera,Vector3(game.player_pos.x,PLANE_Y,game.player_pos.y))

static func plane_point(camera: Camera3D,screen: Vector2) -> Vector3:
	var origin:=camera.project_ray_origin(screen)
	var direction:=camera.project_ray_normal(screen)
	if absf(direction.y)<.00001:return Vector3(INF,INF,INF)
	var distance: float=(PLANE_Y-origin.y)/direction.y
	if distance<0:return Vector3(INF,INF,INF)
	return origin+direction*distance

func drag_delta(camera: Camera3D,player: Vector2,delta: Vector2) -> Vector2:
	# Anchor to the ship, never the finger: grabbing anywhere cannot teleport.
	# Re-evaluate the current camera so focus zoom cannot accumulate drift.
	var screen:=camera.unproject_position(Vector3(player.x,PLANE_Y,player.y))
	var a:=plane_point(camera,screen)
	var b:=plane_point(camera,screen+delta*1.22)
	if not a.is_finite() or not b.is_finite():return Vector2.ZERO
	return Vector2(b.x-a.x,b.z-a.z)

static func sync_canonical(game, camera: Camera3D) -> void:
	# Retain the classic camera's original floating-point path for gameplay
	# systems whose historical muzzle/hull or visibility tests use projection.
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.near=.1;camera.far=90.0
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.transform=game.gameplay_view.classic_base
	camera.size=11.8;camera.h_offset=game.camera.h_offset;camera.v_offset=game.camera.v_offset
	var focus: Vector3=game.graze_focus.projection_focus
	var lateral: float=1.0-smoothstep(2.6,4.35,absf(focus.x))
	var lower: float=1.0-smoothstep(6.0,9.6,focus.z)
	var upper: float=1.0-smoothstep(4.0,7.2,-focus.z)
	var center_weight: float=minf(lateral,minf(lower,upper))
	var amount: float=lerpf(.16,.23,center_weight)*game.graze_focus.visual_strength()
	var base: Transform3D=camera.transform
	var relative: Vector3=focus-base.origin
	var screen_plane: Vector3=base.basis.x*relative.dot(base.basis.x)+base.basis.y*relative.dot(base.basis.y)
	base.origin+=screen_plane*amount
	camera.transform=base;camera.size=camera.size*(1.0-amount) # Read back float32 base exactly like GrazeFocus.bind.

static func draw_collision_plane(_canvas: CanvasItem,_game) -> void:
	# Collision contours belong in diagnostic tools, never over production art.
	# BossGeometry remains the authoritative hull in every camera mode.
	pass

func update_backdrop(game) -> void:
	# Activity/UI synchronization must not run the full frame presentation twice.
	# Preserve the pre-simulation shoulder-camera input basis; the normal frame
	# tail (or transition branch) performs the single material/airspace update.
	update_camera(game)
func update_presentation(game,dt: float=0.0) -> void:
	tick_transition(game,dt)
	update_camera(game)
	presentation.update(game,_presentation_weight if transitioning else (0.0 if mode==CLASSIC else 1.0))
	airspace.update(game)
	var outlines=game.get("unit_outlines")
	if outlines!=null:outlines.update(game,dt)
