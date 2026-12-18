extends Node

const Models = preload("res://models.gd")
const MENU_RECT := Rect2(0,175,540,348)
const VICTORY_RECT := Rect2(0,178,540,432)
const AUTO_SECONDS := 7.5
const HERO = {"kind":"f16", "code":"F-16", "name":"战隼", "role":"FIGHTING FALCON", "detail":"单座轻型战斗机 · 出击待命", "form":-1}
const GALLERY = [
	{"stage":0, "kind":"mig29", "code":"MIG-29", "name":"支点", "role":"INTERCEPTOR", "detail":"双发截击机 / 双垂尾 · 中距拦截", "form":-1},
	{"stage":0, "kind":"mirage2000", "code":"MIRAGE 2000", "name":"幻影", "role":"DELTA FIGHTER", "detail":"三角翼战斗机 / 高速斜切突袭", "form":-1},
	{"stage":0, "kind":"f14", "code":"F-14", "name":"雄猫", "role":"SWING-WING FIGHTER", "detail":"重型战斗机 / 变后掠翼 · 双发双尾", "form":-1},
	{"stage":0, "kind":"su25", "code":"SU-25", "name":"蛙足", "role":"ARMORED ATTACKER", "detail":"装甲攻击机 / 双发短舱 · 多挂点机翼", "form":-1},
	{"stage":0, "kind":"a10", "code":"A-10", "name":"雷电", "role":"HEAVY ATTACKER", "detail":"重型攻击机 / 高置双发 · 宽直翼", "form":-1},
	{"stage":0, "kind":"ah1z", "code":"AH-1Z", "name":"蝰蛇", "role":"ATTACK HELICOPTER", "detail":"串列座舱 / 四叶旋翼 · 悬停火力点", "form":-1},
	{"stage":0, "kind":"ka52", "code":"KA-52", "name":"短吻鳄", "role":"COAXIAL HELICOPTER", "detail":"并列双座 / 共轴反转旋翼 · 悬停火力点", "form":-1},
	{"stage":0, "kind":"t72", "code":"T-72", "name":"铁甲", "role":"BATTLE TANK", "detail":"履带战车 / 低轮廓炮塔 · 重装甲", "form":-1},
	{"stage":0, "kind":"s300", "code":"S-300", "name":"防空阵地", "role":"MISSILE LAUNCHER", "detail":"轮式防空车 / 四联装垂直发射筒", "form":-1},
	{"stage":0, "kind":"tu160", "code":"TU-160 / I", "name":"白天鹅 · 掠空形态", "role":"WHITE SWAN", "detail":"最终目标 / 后掠主翼 · 轰炸机机体", "form":0},
	{"stage":0, "kind":"tu160", "code":"TU-160 / II", "name":"白天鹅 · 裂翼形态", "role":"WING SHIFT", "detail":"第二形态 / 主翼展开 · 导弹舱解锁", "form":1},
	{"stage":0, "kind":"tu160", "code":"TU-160 / III", "name":"白天鹅 · 机甲形态", "role":"MECHA AWAKEN", "detail":"架空机甲 / 核心装甲 · 双臂与双腿", "form":2},
]

var is_active := false
var mode := "hidden"
var index := 0
var stats: Dictionary = {}
var auto_advance := false
var auto_finished := false
var dwell := 0.0
var time := 0.0
var dragging := false
var pointer_id := -2
var last_pointer := Vector2.ZERO
var viewport: SubViewport
var world: Node3D
var camera: Camera3D
var turntable: Node3D
var active_model: Node3D
var yaw := -.38
var tilt := 0.0
var drag_pause := 0.0
var entry_time := 0.0
var _target_height := 1.1
var _camera_elevation := .53
var _camera_distance := 8.5
var _built := false
var ui_rect_override:=Rect2()
var ui_camera_scale:=1.0
var ui_camera_vertical:=0.0
var _render_accumulator := 0.0
var render_requests := 0
var model_pose_updates := 0
const PRESENTATION_FPS := 60.0
const ORBIT_MIN_ELEVATION := .14
const ORBIT_MAX_ELEVATION := 1.36
var _fit_bounds := AABB()
var _menu_orbit := PackedVector3Array()
const BANDS := 24
var _pixel_scale := 1.0
var _launch_rect := MENU_RECT
var _launch_origin := Transform3D.IDENTITY
var _launch_screen := Vector2.ZERO
var _launch_depth := 8.0
var _launch_rotation := Quaternion.IDENTITY
var _launch_scale := Vector3.ONE
var _launch_camera_origin := Transform3D.IDENTITY
var _launch_camera_focus := Vector3.ZERO
var _launch_start_width := 1.0
var _launch_game_camera := Transform3D.IDENTITY
var _launch_game_size := 11.8
var _launch_game_scale := 1.35
var _launch_game_screen := Vector2(270,700)
const Plume := preload("res://mr/jet_plume.gd")
var _launch_exhaust: Plume
var _key: DirectionalLight3D
var _hangar_finish: ShaderMaterial
var _launch_wall_parts: Array[MeshInstance3D]=[]
var _cradle: MeshInstance3D
var _launch_meshes: Array[MeshInstance3D]=[]
const LAUNCH_CAMERA_SETTLED := 1.70
const LAUNCH_IGNITION := 1.86
const LAUNCH_FLIGHT := 2.12

func _ready() -> void:
	_build()
	set_process(false) # The owner calls tick; there is no second update loop.

func set_pixel_scale(scale: float) -> void:
	if is_equal_approx(scale, _pixel_scale): return
	_pixel_scale = scale
	if _built and is_active:
		_resize(display_rect().size)
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _resize(logical: Vector2) -> void:
	var grid := Vector2i(logical.round())
	var pixels := Vector2i((logical * _pixel_scale).round())
	if viewport.size_2d_override != grid:
		viewport.size_2d_override = grid
	if viewport.size != pixels:
		viewport.size = pixels

func _build() -> void:
	if _built: return
	_built = true
	viewport = SubViewport.new()
	viewport.name = "LiveModelViewport"
	viewport.size_2d_override_stretch = true
	_resize(MENU_RECT.size)
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.handle_input_locally = false
	add_child(viewport)
	world = Node3D.new()
	world.name = "HangarWorld"
	viewport.add_child(world)
	_build_hangar()
	camera = Camera3D.new()
	camera.name = "ShowcasePerspective"
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 35.0
	camera.near = .08
	camera.far = 60
	world.add_child(camera)
	camera.current = true
	turntable = Node3D.new()
	turntable.name = "SingleModelTurntable"
	world.add_child(turntable)
	_update_camera()

func _mat(hex: String, metal := 0.0, rough := .65, emission := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.metallic = metal
	mat.roughness = rough
	if emission > 0:
		mat.emission_enabled = true
		mat.emission = Color(hex)
		mat.emission_energy_multiplier = emission
	return mat

func _mesh(mesh: Mesh, material: Material, at: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = material
	item.position = at
	(parent if parent != null else world).add_child(item)
	return item

func _cylinder(at: Vector3, radius: float, height: float, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 80
	return _mesh(mesh,material,at,parent)

func _ring(at: Vector3, radius: float, thickness: float, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius-thickness
	mesh.outer_radius = radius+thickness
	mesh.rings = 80
	mesh.ring_segments = 8
	return _mesh(mesh,material,at,parent)

func _build_hangar() -> void:
	var environment_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("071421")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c3d9f4")
	env.ambient_light_energy = .64
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# A real sky reflection makes painted metal readable in Compatibility/WebGL.
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	var sky_material := PanoramaSkyMaterial.new()
	sky_material.panorama = preload("res://mr/hangar_radiance.hdr")
	sky_material.energy_multiplier = .72
	sky.sky_material = sky_material
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	preload("res://visual_atmosphere.gd").configure(env,true)
	environment_node.environment = env
	world.add_child(environment_node)
	var key := DirectionalLight3D.new()
	_key = key
	key.rotation_degrees = Vector3(-57, -138, 0)
	key.light_color = Color("eaf2ff")
	key.light_energy = .78
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 24
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.shadow_bias = .045
	key.shadow_normal_bias = .52
	key.shadow_opacity = .82
	world.add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(3.7,3.1,2.2)
	rim.light_color = Color("73bcff")
	rim.light_energy = 2.6
	rim.omni_range = 10
	world.add_child(rim)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-3.5,3.5,-2)
	fill.light_color = Color("ffcf8d")
	fill.light_energy = 1.9
	fill.omni_range = 10
	world.add_child(fill)
	# All three pieces share a finish shader and a Cycles capture of this room.
	# The support and rear gate retract independently at launch.
	var hangar := preload("res://mr/hangar.glb").instantiate()
	world.add_child(hangar)
	var finish := ShaderMaterial.new()
	_hangar_finish = finish
	finish.shader = preload("res://mr/hangar.gdshader")
	finish.set_shader_parameter(&"gate_visibility", preload("res://mr/hangar_contact.png"))
	var coast := preload("res://mr/coast.gd")
	finish.set_shader_parameter(&"wear", coast.weather_texture())
	finish.set_shader_parameter(&"microstructure", coast.surface_texture())
	for part: MeshInstance3D in hangar.find_children("*", "MeshInstance3D", true, false):
		part.material_override = finish
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part.name == &"Cradle":
			_cradle = part
			_cradle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_cradle.visible = false
		elif part.name == &"Gate":
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			part.set_meta("hangar_rest_position", part.position)
			_launch_wall_parts.append(part)
	assert(_launch_wall_parts.size() == 1 and is_instance_valid(_cradle))

func show_menu() -> void:
	_build()
	mode = "menu"
	stats.clear()
	index = 0
	auto_advance = false
	auto_finished = false
	_activate(MENU_RECT)
	_set_entry(HERO)

func begin_launch(game_camera: Camera3D = null, game_scale: float = 1.35) -> void:
	if mode!="menu" or not is_instance_valid(active_model): return
	cancel_pointer()
	mode="launch"
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	auto_advance=false
	_launch_rect=MENU_RECT
	# Reparent the user's exact displayed mesh while retaining every transform.
	active_model.reparent(world,true)
	_launch_origin=active_model.global_transform
	_launch_rotation=active_model.quaternion
	_launch_scale=active_model.scale
	_launch_camera_origin=camera.global_transform
	_launch_screen=MENU_RECT.position+camera.unproject_position(active_model.global_position)
	_launch_depth=-camera.to_local(active_model.global_position).z
	_launch_camera_focus=camera.position-camera.basis.z*_launch_depth
	_launch_start_width=camera.project_position(Vector2(MENU_RECT.size.x,MENU_RECT.size.y*.5),_launch_depth).distance_to(camera.project_position(Vector2(0,MENU_RECT.size.y*.5),_launch_depth))
	_launch_game_scale=game_scale
	if game_camera!=null:
		_launch_game_camera=game_camera.global_transform
		_launch_game_size=game_camera.size
		_launch_game_screen=game_camera.unproject_position(Vector3(0,1.25,6.6))*Vector2(540,960)/Vector2(game_camera.get_viewport().get_visible_rect().size)
	else:
		_launch_game_camera=Transform3D(Basis.looking_at(-Vector3(0,23,15).normalized()),Vector3(0,23,15))
		_launch_game_size=11.8
	# Keep horizontal framing fixed while the viewport opens vertically.
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.fov=rad_to_deg(2.0*atan(_launch_start_width/(2.0*_launch_depth)))
	_build_launch_exhaust()
	_launch_meshes.clear()
	_collect_launch_meshes(active_model)
	tick_launch(0.0,3.8)

func _build_launch_exhaust() -> void:
	_launch_exhaust = Plume.new("LaunchAfterburner", 1.25)
	active_model.add_child(_launch_exhaust)

func tick_launch(elapsed: float, duration: float) -> void:
	if mode!="launch" or not is_instance_valid(active_model): return
	# The hangar rear gate retracts below deck before the overhead camera arrives.
	# This preserves the real camera orbit without an opaque wall cutting the hero.
	var drop := 10.0 * smoothstep(.065, .75, elapsed)
	for panel in _launch_wall_parts:
		panel.position=panel.get_meta("hangar_rest_position")-Vector3(0,drop,0)
	_hangar_finish.set_shader_parameter(&"gate_pose", Vector2(0., 1. - smoothstep(.0, .95, drop)))
	_cradle.position.y = -1.28 * smoothstep(0.0, .51, elapsed)
	_cradle.visible = elapsed < .48
	var opened: float=smoothstep(0.0,1.15,elapsed)
	_launch_rect=Rect2(MENU_RECT.position.lerp(Vector2.ZERO,opened),MENU_RECT.size.lerp(Vector2(540,960),opened))
	_resize(_launch_rect.size)
	var camera_u: float=smoothstep(0.0,LAUNCH_CAMERA_SETTLED,elapsed)
	var focus: Vector3=_launch_camera_focus.lerp(Vector3.ZERO,camera_u)
	var rotation: Quaternion=_launch_camera_origin.basis.get_rotation_quaternion().slerp(_launch_game_camera.basis.get_rotation_quaternion(),camera_u)
	var width: float=lerpf(_launch_start_width,_launch_game_size,camera_u)
	# Dolly-zoom approaches a parallel lens continuously. Only once its residual
	# perspective error is subpixel do we select the exact gameplay orthographic
	# projection/transform. The aircraft has not begun accelerating at this point.
	var lens: float=smoothstep(.70,LAUNCH_CAMERA_SETTLED,elapsed)
	var distance: float=lerpf(lerpf(_launch_depth,_launch_game_camera.origin.length(),camera_u),675.0,lens)
	if elapsed<LAUNCH_CAMERA_SETTLED:
		camera.projection=Camera3D.PROJECTION_PERSPECTIVE
		camera.keep_aspect=Camera3D.KEEP_WIDTH
		camera.quaternion=rotation
		var displayed_position: Vector3=_launch_origin.origin.lerp(Vector3(0,1.25,6.6),smoothstep(0.0,1.60,elapsed))
		var screen: Vector2=_launch_screen.lerp(_launch_game_screen,camera_u)
		var local_screen: Vector2=(screen-_launch_rect.position)/_launch_rect.size
		var right_offset: float=(local_screen.x-.5)*width
		var up_offset: float=(.5-local_screen.y)*width*_launch_rect.size.y/_launch_rect.size.x
		# The camera tracks the same aircraft while it orbits; the model never
		# slips out through a side edge before the intended upward departure.
		camera.position=displayed_position+camera.basis.z*distance-camera.basis.x*right_offset-camera.basis.y*up_offset
		camera.fov=rad_to_deg(2.0*atan(width/(2.0*distance)))
		camera.near=maxf(.08,distance-65.0)
		camera.far=distance+90.0
	else:
		camera.projection=Camera3D.PROJECTION_ORTHOGONAL
		camera.keep_aspect=Camera3D.KEEP_WIDTH
		camera.size=_launch_game_size
		camera.global_transform=_launch_game_camera
		camera.near=.1
		camera.far=90.0
	# The dolly moves well beyond the usual light reach. Follow the camera
	# near plane so contact on the deck survives the whole rise.
	_key.directional_shadow_max_distance = maxf(24., distance + 10.) if elapsed < LAUNCH_CAMERA_SETTLED else 48.0
	var aligned: float=smoothstep(0.0,1.60,elapsed)
	active_model.position=_launch_origin.origin.lerp(Vector3(0,1.25,6.6),aligned)
	active_model.quaternion=_launch_rotation.slerp(Quaternion.IDENTITY,aligned)
	active_model.scale=_launch_scale.lerp(Vector3.ONE*_launch_game_scale,aligned)
	var acceleration: float=pow(maxf(0.0,(elapsed-LAUNCH_FLIGHT)/maxf(.01,duration-LAUNCH_FLIGHT)),2.15)
	active_model.position.z-=27.0*acceleration
	if is_instance_valid(_launch_exhaust):
		_launch_exhaust.visible=elapsed>=LAUNCH_IGNITION
		var thrust: float=smoothstep(LAUNCH_IGNITION,LAUNCH_FLIGHT+.35,elapsed)
		_launch_exhaust.ignite(elapsed, thrust, true)
	Models.animate_actor(active_model,time+elapsed)
	active_model.set_meta("launch_progress",elapsed/duration)
	active_model.set_meta("launch_camera_settled",elapsed>=LAUNCH_CAMERA_SETTLED)
	active_model.set_meta("launch_thrust",elapsed>=LAUNCH_IGNITION)

func _collect_launch_meshes(node: Node) -> void:
	if node is MeshInstance3D:_launch_meshes.append(node)
	for child in node.get_children():_collect_launch_meshes(child)

func launch_has_exited_top() -> bool:
	if mode!="launch" or not is_instance_valid(active_model) or _launch_meshes.is_empty():return false
	if not bool(active_model.get_meta("launch_camera_settled",false)):return false
	# Check the aircraft and its live exhaust, not just the model origin. These
	# cached meshes are inspected only at launch's end, never in combat updates.
	for mesh in _launch_meshes:
		if not is_instance_valid(mesh) or not mesh.is_visible_in_tree():continue
		var bounds: AABB=mesh.get_aabb()
		for i in range(8):
			var point: Vector3=mesh.global_transform*bounds.get_endpoint(i)
			if camera.unproject_position(point).y>=-2.0:return false
	return true

func detach_launch_model() -> Node3D:
	if mode!="launch" or not is_instance_valid(active_model): return null
	var model: Node3D=active_model
	if is_instance_valid(_launch_exhaust): _launch_exhaust.free()
	_launch_exhaust=null
	model.get_parent().remove_child(model)
	active_model=null
	_launch_meshes.clear()
	hide()
	return model

func show_victory(result_stats: Dictionary = {}, entry_index: int=0) -> void:
	_build()
	mode = "victory"
	stats = result_stats.duplicate(true)
	index = clampi(entry_index,0,GALLERY.size()-1)
	auto_advance = entry_index==0
	auto_finished = false
	_activate(VICTORY_RECT)
	_set_entry(GALLERY[index])

func _clear_model() -> void:
	# Immediate release keeps mode changes and repeated retries at one model tree.
	if is_instance_valid(active_model): active_model.free()
	active_model=null
	_fit_bounds=AABB()
	_menu_orbit.clear()
	_launch_exhaust=null

func _activate(rect: Rect2) -> void:
	# A mode owns its layout. Result-page overrides must not leak into title
	# or leave the texture dimensions and displayed rectangle disagreeing.
	ui_rect_override=Rect2();ui_camera_scale=1.0;ui_camera_vertical=0.0
	for panel in _launch_wall_parts:
		panel.position=panel.get_meta("hangar_rest_position")
	_hangar_finish.set_shader_parameter(&"gate_pose", Vector2(0., 1.))
	_key.directional_shadow_max_distance = 24.0
	_cradle.visible = mode == "menu"
	_cradle.position = Vector3.ZERO
	is_active = true
	_resize(rect.size)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_render_accumulator=0.0
	dragging = false
	pointer_id = -2
	drag_pause = 0
	tilt = 0

func hide() -> void:
	ui_rect_override=Rect2();ui_camera_scale=1.0;ui_camera_vertical=0.0
	is_active = false
	mode = "hidden"
	auto_advance = false
	dragging = false
	pointer_id = -2
	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		viewport.size=Vector2i(2,2)
	_clear_model()

func _set_entry(entry: Dictionary) -> void:
	if viewport!=null:viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	_clear_model()
	active_model = Models.create(str(entry.kind))
	turntable.add_child(active_model)
	var boss_form: int = int(entry.form)
	if boss_form>=0: Models.set_boss_form(active_model,float(boss_form),0)
	var robot: bool = str(entry.kind) in ["tu160"] and boss_form==2
	if robot: active_model.rotation.x = deg_to_rad(-38.0)
	var bounds: AABB = _model_bounds(active_model,Transform3D.IDENTITY)
	var dimensions: Vector3 = bounds.size
	var unit_scale: float = 4.48/maxf(maxf(dimensions.x,dimensions.z),.01)
	if robot: unit_scale = minf(4.7/maxf(dimensions.x,.01),4.6/maxf(dimensions.y,.01))
	var ground: bool = str(entry.kind) in ["t72","s300"] or robot
	var bottom: float = .435 if ground else 1.10
	active_model.scale = Vector3.ONE*unit_scale
	active_model.position = Vector3(-bounds.get_center().x*unit_scale,bottom-bounds.position.y*unit_scale,-bounds.get_center().z*unit_scale)
	yaw = .20 if robot else -.38
	tilt = 0
	turntable.rotation = Vector3(0,yaw,0)
	_target_height = 3.0 if robot else 1.03
	_camera_elevation = .19 if robot else (.49 if ground else .56)
	_camera_distance = 10.70 if robot else (6.5 if mode=="menu" else 8.45)
	if mode=="victory" and not robot: _camera_distance = 8.9
	if mode=="victory" and not robot and str(entry.kind) in ["mig29","mirage2000","f14","su25","a10","ah1z","ka52"]:
		_target_height = 1.42
		_camera_distance = 9.15
	if str(entry.kind)=="s300":
		_target_height = 2.20
		_camera_distance = 11.30
	dwell = 0
	entry_time = 0
	_cache_pose_envelope(entry)
	_update_camera()

func _cache_pose_envelope(entry: Dictionary) -> void:
	# Rotor sweeps and articulated breathing need their complete motion hull.
	# Cache once when a model is installed, not a recursive traversal/frame.
	_fit_bounds=_model_bounds(active_model,Transform3D.IDENTITY)
	if mode == "menu":
		var radii := PackedFloat32Array()
		radii.resize(BANDS)
		radii.fill(-1.0)
		_accumulate_radii(active_model, Transform3D.IDENTITY, radii)
		for band in BANDS:
			if radii[band] < 0.: continue
			for edge in [band, band + 1]:
				var y := _fit_bounds.position.y + _fit_bounds.size.y * float(edge) / BANDS
				_menu_orbit.append(Vector3(_fit_bounds.get_center().x + sqrt(radii[band]), y, _fit_bounds.get_center().z))
		return
	var kind:=str(entry.kind)
	if kind in ["ah1z","ka52"] or int(entry.form)>=0:
		for i in range(32):
			var sample:float=float(i)*.137
			if int(entry.form)>=0:Models.set_boss_form(active_model,float(entry.form),sample)
			else:Models.animate_actor(active_model,sample)
			_fit_bounds=_fit_bounds.merge(_model_bounds(active_model,Transform3D.IDENTITY))
		if int(entry.form)>=0:Models.set_boss_form(active_model,float(entry.form),0.0)
		else:Models.animate_actor(active_model,0.0)

# The empty corners of an aircraft bounding box should not dictate how
# small the hero looks. Bound the actual painted mesh by 24 stacked cylinders
# once, retaining a conservative fit even when the player orbits the camera.
func _accumulate_radii(node: Node3D, parent: Transform3D, radii: PackedFloat32Array) -> void:
	var pose := parent * node.transform
	if node is MeshInstance3D and node.mesh != null:
		var center := _fit_bounds.get_center()
		for i in node.mesh.get_surface_count():
			var vertices: PackedVector3Array = node.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for pos in vertices:
				var d := pose * pos - center
				var band := clampi(int(BANDS * (d.y / maxf(.001, _fit_bounds.size.y) + .5)), 0, BANDS - 1)
				radii[band] = maxf(radii[band], d.x * d.x + d.z * d.z)
	for child in node.get_children():
		if child is Node3D and child.visible: _accumulate_radii(child, pose, radii)

func _model_bounds(node: Node3D, parent_transform: Transform3D) -> AABB:
	var transform_here: Transform3D = parent_transform*node.transform
	var result := AABB()
	var found := false
	if node is MeshInstance3D and node.visible and node.mesh != null:
		result = transform_here*node.get_aabb()
		found = true
	for child in node.get_children():
		if child is Node3D and child.visible:
			var child_bounds := _model_bounds(child,transform_here)
			if child_bounds.size.length_squared()>.000001:
				result = result.merge(child_bounds) if found else child_bounds
				found = true
	return result

# Cached real-mesh bounds, fitted against the actual displayed viewport.
# The menu fits the swept radial envelope below the labels, above the strip.
func orbit_safe_rect() -> Rect2:
	var size:=Vector2(viewport.size_2d_override)
	if mode=="menu":return Rect2(24,72,size.x-48,size.y-124)
	return Rect2(25,18,size.x-50,size.y-36)

func orbit_fit_points() -> PackedVector3Array:
	if mode=="menu" and not _menu_orbit.is_empty(): return _menu_orbit
	var points:=PackedVector3Array()
	for i in range(8):points.append(_fit_bounds.get_endpoint(i))
	return points

# Support of cached geometry swept through every horizontal orientation.
# No model traversal, Tween, mutable zoom accumulator or sampled-angle fit.
func _orbit_support(normal: Vector3) -> float:
	var horizontal:=Vector2(normal.x,normal.z).length()
	var envelope := _menu_orbit if mode=="menu" else PackedVector3Array()
	if envelope.is_empty():
		return Vector2(_fit_bounds.size.x,_fit_bounds.size.z).length()*.5*horizontal+_fit_bounds.size.y*.5*absf(normal.y)
	var center:=_fit_bounds.get_center()
	var support:float=-INF
	for point in envelope:
		var offset:Vector3=point-center
		support=maxf(support,Vector2(offset.x,offset.z).length()*horizontal+offset.y*normal.y)
	return support

func _update_camera() -> void:
	if mode == "menu": _cradle.rotation.y = turntable.rotation.y
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	camera.fov=35.0;camera.near=.08;camera.far=80.0
	camera.h_offset=0.0;camera.v_offset=0.0
	var elevation:=clampf(_camera_elevation+tilt,ORBIT_MIN_ELEVATION,ORBIT_MAX_ELEVATION)
	var target:=Vector3(0,_target_height+ui_camera_vertical,0)
	if _fit_bounds.has_volume():target=turntable.transform*_fit_bounds.get_center()
	var direction:=Vector3(.16,sin(elevation),-cos(elevation)).normalized()
	var distance:=maxf(_camera_distance*ui_camera_scale,.4)
	camera.look_at_from_position(target+direction*distance,target)
	if _fit_bounds.has_volume():
		var safe:=orbit_safe_rect();var size:=Vector2(viewport.size_2d_override)
		var tangent:=tan(deg_to_rad(camera.fov)*.5)
		var aspect:=size.x/maxf(1.0,size.y)
		var left:=((size.x*.5-safe.position.x)/(size.x*.5))*tangent*aspect
		var right:=((safe.end.x-size.x*.5)/(size.x*.5))*tangent*aspect
		var top:=((size.y*.5-safe.position.y)/(size.y*.5))*tangent
		var bottom:=((safe.end.y-size.y*.5)/(size.y*.5))*tangent
		# Center in the asymmetric title bay, below the F-16/type labels.
		var shift:float=(safe.get_center().y-size.y*.5)/(size.y*.5)*tangent
		# Every live display uses one full-yaw envelope, not the current pose.
		# Manual elevation/layout changes may reframe; yaw alone never zooms.
		distance=maxf(distance,_orbit_support(camera.basis.z+camera.basis.x/right))
		distance=maxf(distance,_orbit_support(camera.basis.z-camera.basis.x/left))
		var upper:=_orbit_support(camera.basis.y+camera.basis.z*top)
		var lower:=_orbit_support(-camera.basis.y+camera.basis.z*bottom)
		distance=maxf(distance,upper/maxf(.01,top+shift))
		distance=maxf(distance,lower/maxf(.01,bottom-shift))
		distance*=1.035
		camera.look_at_from_position(target+direction*distance,target)
		camera.v_offset=shift*distance

func tick(delta: float) -> void:
	if not is_active: return
	var dt: float = clampf(delta,0,.1)
	time += dt
	entry_time += dt
	_render_accumulator+=dt
	var render_due: bool=_render_accumulator>=1.0/PRESENTATION_FPS
	if render_due:
		_render_accumulator=fmod(_render_accumulator,1.0/PRESENTATION_FPS)
		viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		render_requests+=1
	drag_pause = maxf(0,drag_pause-dt)
	if not dragging and drag_pause<=0:
		yaw += dt*(.20 if mode=="menu" else .25)
	turntable.rotation.y = yaw
	_update_camera()
	if render_due and is_instance_valid(active_model):
		model_pose_updates+=1
		if int(current_entry().form)>=0:Models.set_boss_form(active_model,float(current_entry().form),time)
		else:Models.animate_actor(active_model,time)
	if mode=="victory" and auto_advance and not dragging:
		dwell += dt
		if dwell>=AUTO_SECONDS:
			if index<GALLERY.size()-1:
				index += 1
				_set_entry(GALLERY[index])
			else:
				auto_advance = false
				auto_finished = true

func next_unit() -> void:
	if mode!="victory": return
	_pause_auto()
	index = mini(index+1,GALLERY.size()-1)
	_set_entry(GALLERY[index])

func previous_unit() -> void:
	if mode!="victory": return
	_pause_auto()
	index = maxi(index-1,0)
	_set_entry(GALLERY[index])

func select_unit(unit_index: int) -> void:
	if mode!="victory": return
	_pause_auto()
	index = clampi(unit_index,0,GALLERY.size()-1)
	_set_entry(GALLERY[index])

func _pause_auto() -> void:
	auto_advance = false
	auto_finished = false

func handle_pointer(pos: Vector2, pressed: bool, identifier: int = -1) -> bool:
	if not is_active: return false
	if not pressed:
		if dragging and identifier==pointer_id:
			dragging = false
			pointer_id = -2
			drag_pause = 1.8
			return true
		return false
	if not display_rect().has_point(pos) or dragging: return false
	dragging = true
	pointer_id = identifier
	last_pointer = pos
	drag_pause = 0
	if mode=="victory": _pause_auto()
	return true

func handle_drag(pos: Vector2, identifier: int = -1) -> bool:
	if not is_active or not dragging or identifier!=pointer_id: return false
	var movement: Vector2 = pos-last_pointer
	last_pointer = pos
	yaw = wrapf(yaw+movement.x*.012,-PI,PI)
	tilt = clampf(tilt+movement.y*.006,ORBIT_MIN_ELEVATION-_camera_elevation,ORBIT_MAX_ELEVATION-_camera_elevation)
	turntable.rotation.y = yaw
	_update_camera()
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	return true

func cancel_pointer() -> void:
	dragging = false
	pointer_id = -2
	drag_pause = 1.8

func get_texture() -> Texture2D:
	return viewport.get_texture() if viewport != null else null

func display_rect() -> Rect2:
	if ui_rect_override.has_area():return ui_rect_override
	if mode=="launch": return _launch_rect
	return VICTORY_RECT if mode=="victory" else MENU_RECT

func current_entry() -> Dictionary:
	return GALLERY[index] if mode=="victory" else HERO

func auto_progress() -> float:
	return clampf(dwell/AUTO_SECONDS,0,1) if auto_advance else 0.0

# Presentation-only framing; never touches the battlefield or flyby cameras.
func set_ui_presentation(rect:Rect2=Rect2(), distance_scale:float=1.0, vertical:float=0.0)->void:
	if ui_rect_override==rect and is_equal_approx(ui_camera_scale,distance_scale) and is_equal_approx(ui_camera_vertical,vertical) and (not _built or viewport.size_2d_override==Vector2i(display_rect().size)):return
	ui_rect_override=rect;ui_camera_scale=distance_scale;ui_camera_vertical=vertical
	if not _built or not is_active:return
	_resize(display_rect().size)
	_update_camera()
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
