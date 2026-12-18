extends RefCounted
## V17: the imported weapon geometry is articulated once per actor; its actual
## muzzle is projected onto the existing 1.25-high gameplay plane before firing.
## No global actor references, per-shot resources, duplicated barrels or homing.

const PLANE_HEIGHT := 1.25
const KINDS := ["t72", "s300"]
const FLASH_SECONDS := .095
const RECOIL_SECONDS := .24
const Compositions=preload("res://enemy_compositions.gd")
static var _parts: Dictionary = {}
static var _flash_mesh: SphereMesh
static var _flash_material: StandardMaterial3D

static func _spec(kind: String) -> Dictionary:
	match kind:
		"t72": return {"pivot":Vector3(0,.33,-.332),"tips":[Vector3(0,.342,-1.247)],"axis":Vector3(0,.012,-.915).normalized(),"recoil":.082}
		"s300":
			var axis := Vector3(0,.972,.235).normalized()
			return {"pivot":Vector3(0,.361,.333),"tips":[Vector3(-.142,.361,.143)+axis*.923,Vector3(.142,.361,.143)+axis*.923,Vector3(-.142,.361,.419)+axis*.923,Vector3(.142,.361,.419)+axis*.923],"axis":axis,"recoil":.042}
		_: return {}

static func _weapon_vertex(kind: String, p: Vector3) -> bool:
	# These bounds follow the verified Blender export coordinates. A triangle
	# moves only if all three vertices belong to that weapon region. Every
	# source triangle is placed in exactly one of the two cached index buffers.
	match kind:
		"t72": return absf(p.x)<.081 and p.y>.245 and p.y<.43 and p.z<-.325
		"s300": return absf(p.x)<.301 and p.y>.32 and p.z>.015
	return false

static func _split_mesh(source: Mesh, kind: String) -> Dictionary:
	var body := ArrayMesh.new()
	var weapon := ArrayMesh.new()
	var total := 0
	var moved := 0
	for surface in range(source.get_surface_count()):
		var arrays: Array = source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for vertex in range(vertices.size()): indices.append(vertex)
		var body_indices := PackedInt32Array()
		var weapon_indices := PackedInt32Array()
		for index in range(0,indices.size(),3):
			var selected := true
			for corner in range(3):
				if not _weapon_vertex(kind,vertices[indices[index+corner]]): selected=false
			for corner in range(3):
				if selected: weapon_indices.append(indices[index+corner])
				else: body_indices.append(indices[index+corner])
			total+=1
			if selected: moved+=1
		# Keep the original arrays (normals, UVs, colors, tangents, etc.) and
		# exact imported materials. Only triangle membership is changed.
		for piece in [[body,body_indices],[weapon,weapon_indices]]:
			if piece[1].is_empty(): continue
			var destination: ArrayMesh=piece[0]
			var copy: Array=arrays.duplicate()
			copy[Mesh.ARRAY_INDEX]=piece[1]
			destination.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,copy)
			destination.surface_set_material(destination.get_surface_count()-1,source.surface_get_material(surface))
	return {"body":body,"weapon":weapon,"triangles":total,"weapon_triangles":moved}

static func _prepare_flash() -> void:
	if _flash_mesh!=null: return
	_flash_material=StandardMaterial3D.new()
	_flash_material.resource_name="GroundMuzzleFlashShared"
	_flash_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_material.albedo_color=Color("ffdb87")
	_flash_material.emission_enabled=true
	_flash_material.emission=Color("ffad43")
	_flash_material.emission_energy_multiplier=1.25
	_flash_mesh=SphereMesh.new()
	_flash_mesh.radius=.067
	_flash_mesh.height=.134
	_flash_mesh.radial_segments=8
	_flash_mesh.rings=4
	_flash_mesh.material=_flash_material

static func attach(actor: Node3D, kind: String) -> void:
	if kind not in KINDS or actor.has_meta("ground_weapon"): return
	var source: MeshInstance3D
	for child in actor.find_children("*","MeshInstance3D",true,false):
		if child.name!="GroundFoundation":
			source=child
			break
	if source==null or source.mesh==null: return
	if not _parts.has(kind): _parts[kind]=_split_mesh(source.mesh,kind)
	var cached: Dictionary=_parts[kind]
	if int(cached.weapon_triangles)==0:
		push_error("Ground weapon region is empty: "+kind)
		return
	_prepare_flash()
	var spec:=_spec(kind)
	var pivot:=Node3D.new()
	pivot.name="GroundWeaponAim"
	source.add_child(pivot)
	pivot.position=spec.pivot
	var recoil:=Node3D.new()
	recoil.name="GroundWeaponRecoil"
	pivot.add_child(recoil)
	var weapon:=MeshInstance3D.new()
	weapon.name="ImportedWeapon"
	weapon.mesh=cached.weapon
	weapon.position=-Vector3(spec.pivot)
	weapon.cast_shadow=source.cast_shadow
	recoil.add_child(weapon)
	source.mesh=cached.body
	var muzzles: Array[Node3D]=[]
	var flashes: Array[MeshInstance3D]=[]
	for index in range(spec.tips.size()):
		var muzzle:=Marker3D.new()
		muzzle.name="Muzzle%d"%index
		muzzle.position=Vector3(spec.tips[index])-Vector3(spec.pivot)
		recoil.add_child(muzzle)
		muzzles.append(muzzle)
		var flash:=MeshInstance3D.new()
		flash.name="MuzzleFlash"
		flash.mesh=_flash_mesh
		flash.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.visible=false
		muzzle.add_child(flash)
		flashes.append(flash)
	actor.set_meta("ground_weapon",{"kind":kind,"pivot":pivot,"recoil":recoil,"muzzles":muzzles,"flashes":flashes,"axis":spec.axis,"kick":spec.recoil,"recoil_age":RECOIL_SECONDS,"flash_left":0.0,"active":0,"yaw":0.0,"pitch":0.0,"warning":{},"last_world":Vector3.ZERO,"last_origin":Vector2.ZERO,"emitted":0})

static func _state(e: Dictionary) -> Dictionary:
	var actor: Node3D=e.get("node")
	if not is_instance_valid(actor): return {}
	return actor.get_meta("ground_weapon",{})

static func muzzle_world(e: Dictionary, index: int=-1) -> Vector3:
	var state:=_state(e)
	if state.is_empty(): return Vector3(e.pos.x,.02,e.pos.y)
	var selected: int=int(state.active) if index<0 else posmod(index,state.muzzles.size())
	return state.muzzles[selected].global_position

static func project_world(camera: Camera3D, world: Vector3) -> Vector2:
	# Ray/plane intersection works with camera pitch, translation, and zoom.
	# Copying X/Z alone incorrectly raises ground rounds by up to ~45 pixels.
	var pixel:=camera.unproject_position(world)
	var origin:=camera.project_ray_origin(pixel)
	var direction:=camera.project_ray_normal(pixel)
	if absf(direction.y)<.00001: return Vector2(world.x,world.z)
	var point:=origin+direction*((PLANE_HEIGHT-origin.y)/direction.y)
	return Vector2(point.x,point.z)

static func origin(game, e: Dictionary, index: int=-1) -> Vector2:
	return project_world(game.gameplay_camera() if game.has_method("gameplay_camera") else game.camera,muzzle_world(e,index)) if not _state(e).is_empty() else Vector2(e.pos)

static func can_fire(game, e: Dictionary) -> bool:
	var state:=_state(e)
	if state.is_empty(): return false
	var camera: Camera3D=game.gameplay_camera() if game.has_method("gameplay_camera") else game.camera
	var viewport: Vector2=camera.get_viewport().get_visible_rect().size
	# Header ends at 109; the transient status strip ends at 157. All muzzle
	# positions used by a volley must be visible below both with a small margin.
	for index in range(state.muzzles.size()):
		var world:=muzzle_world(e,index)
		if camera.is_position_behind(world): return false
		var pixel: Vector2=camera.unproject_position(world)
		if pixel.x<8 or pixel.x>viewport.x-8 or pixel.y<164 or pixel.y>viewport.y-20: return false
	return true

static func update(game, e: Dictionary, dt: float) -> void:
	var state:=_state(e)
	if state.is_empty(): return
	var pivot: Node3D=state.pivot
	var local_target: Vector3=pivot.get_parent().to_local(Vector3(game.player_pos.x,PLANE_HEIGHT,game.player_pos.y))-pivot.position
	var target_yaw:=atan2(-local_target.x,-local_target.z)
	if e.kind=="s300": target_yaw=atan2(local_target.x,local_target.z)
	state.yaw=rotate_toward(float(state.yaw),target_yaw,maxf(0,dt)*2.8)
	var rest_pitch:=atan2(Vector3(state.axis).y,Vector2(Vector3(state.axis).x,Vector3(state.axis).z).length())
	var target_pitch:=clampf(atan2(local_target.y,Vector2(local_target.x,local_target.z).length())-rest_pitch,-.22,.32)
	if e.kind=="s300": target_pitch=.055*sin(float(e.age)*1.8)
	state.pitch=move_toward(float(state.pitch),target_pitch,maxf(0,dt)*.7)
	pivot.basis=Basis(Vector3.UP,float(state.yaw))*Basis(Vector3.RIGHT,float(state.pitch))
	state.recoil_age=minf(RECOIL_SECONDS,float(state.recoil_age)+maxf(0,dt))
	var pulse:=sin(PI*clampf(float(state.recoil_age)/RECOIL_SECONDS,0,1))
	state.recoil.position=-Vector3(state.axis)*float(state.kick)*pulse
	state.flash_left=maxf(0,float(state.flash_left)-maxf(0,dt))
	for flash in state.flashes:
		if state.flash_left<=0: flash.visible=false
		flash.scale=Vector3.ONE*(.65+.65*float(state.flash_left)/FLASH_SECONDS)
	var warning: Dictionary=state.warning
	if not warning.is_empty():
		if not bool(e.get("warned",false)) or float(warning.get("life",0))<=0: state.warning={}
		else:
			warning.pos=origin(game,e)
			warning.angle=(Compositions.target_for(game,e,Compositions.definition(int(e.get("pattern",0))))-Vector2(warning.pos)).angle()
	# Useful to shot logs and visual diagnostics without accumulating history.
	e.muzzle_pos=origin(game,e)

static func bind_warning(game, e: Dictionary, warning: Dictionary) -> void:
	var state:=_state(e)
	if state.is_empty(): return
	warning.pos=origin(game,e)
	warning.angle=(Compositions.target_for(game,e,Compositions.definition(int(e.get("pattern",0))))-Vector2(warning.pos)).angle()
	# Canonical opening fans expose an angular safe sector. Retire the old
	# horizontal lane brackets, which described hand-spaced uncatalogued shots.
	if int(e.get("pattern",0)) in [10,20]: warning.type="ring"
	state.warning=warning

static func fire(game, e: Dictionary) -> void:
	var state:=_state(e)
	if state.is_empty() or not can_fire(game,e): return
	var first: int=int(state.active)
	var starts: Array[Vector2]=[]
	for index in range(state.muzzles.size()): starts.append(origin(game,e,first+index))
	var before: int=game.bullets.size()
	var accepted: int=Compositions.emit(game,e,starts)
	if accepted<=0: return
	# Visual attribution and recoil retain the actual imported muzzle. Canonical
	# bullet body/motion/radius are never patched after the shared emit call.
	for index in range(before,game.bullets.size()):
		var bullet: Dictionary=game.bullets[index]
		var selected: int=first
		for candidate in range(starts.size()):
			if Vector2(bullet.pos).distance_to(starts[candidate])<.00001:
				selected=posmod(first+candidate,state.muzzles.size())
				break
		var world:=muzzle_world(e,selected)
		bullet.muzzle_world=world
		bullet.muzzle_origin=bullet.pos
		bullet.ground_kind=e.kind
		state.flashes[selected].visible=true
		state.last_world=world
		state.last_origin=bullet.pos
	state.flash_left=FLASH_SECONDS
	state.recoil_age=0.0
	state.emitted=int(state.emitted)+accepted
	e.muzzle_pos=starts[0]
	state.active=posmod(first+1,state.muzzles.size())

static func diagnostics() -> Dictionary:
	var kinds: Dictionary={}
	for kind in _parts:
		var cached: Dictionary=_parts[kind]
		kinds[kind]={"triangles":cached.triangles,"weapon_triangles":cached.weapon_triangles,"body_mesh":cached.body.get_instance_id(),"weapon_mesh":cached.weapon.get_instance_id()}
	return {"kinds":kinds,"shared_flash_materials":1 if _flash_material!=null else 0,"retained_actor_references":0}
