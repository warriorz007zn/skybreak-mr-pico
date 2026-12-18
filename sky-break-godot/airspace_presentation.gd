extends RefCounted
## R12: cached, common projectively neutral altitude cue. Authoritative nodes/cameras remain
## untouched. Shared-resource render proxies move along viewing rays, preserving
## every projected vertex while changing depth, occlusion and shadow placement.
## This is not a change to screen-space flight geometry or collision height.
const LocalAirShadows=preload("res://local_air_shadows.gd")
var local_shadows=LocalAirShadows.new()
var flight_shadows=preload("res://mr/flight_shadows.gd").new()
const LIFT := 4.25
const PLANE_HEIGHT := 1.25
const CANONICAL_LAYER := 1 << 19
var _root: Node3D
var _camera: WeakRef
var _camera_mask := 0
var _entries: Dictionary = {}
var created := 0
var retired := 0
var boss_transform := Transform3D.IDENTITY
var _actors: Dictionary = {}
var scans := 0
var bindings := 0

static func projection_transform(camera: Camera3D, lift: float=LIFT) -> Transform3D:
	if not is_instance_valid(camera) or lift<=0.0:return Transform3D.IDENTITY
	var c: Vector3=camera.global_position
	if camera.projection==Camera3D.PROJECTION_ORTHOGONAL:
		var direction: Vector3=camera.global_basis.z
		if direction.y<=.00001:return Transform3D.IDENTITY
		return Transform3D(Basis.IDENTITY,direction*(lift/direction.y))
	# Includes finite-frustum transition frames and focused shoulder cameras.
	# Never cross the eye/near plane, even when a future camera is unusually low.
	var separation: float=c.y-PLANE_HEIGHT
	if separation<=.1:return Transform3D.IDENTITY
	var safe_lift: float=minf(lift,separation*.65)
	var scale: float=(separation-safe_lift)/separation
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale),c*(1.0-scale))

static func world(game, canonical: Vector3, lift: float=LIFT) -> Vector3:
	return projection_transform(game.camera,lift)*canonical

func _ensure(game) -> void:
	if not is_instance_valid(_root):
		_root=Node3D.new();_root.name="AirspaceRenderProxies";game.add_child(_root)
	if _camera==null or _camera.get_ref()!=game.camera:
		_restore_camera()
		_camera=weakref(game.camera);_camera_mask=game.camera.cull_mask
	game.camera.cull_mask=_camera_mask & ~CANONICAL_LAYER

func _restore_camera() -> void:
	if _camera!=null:
		var camera=_camera.get_ref()
		if is_instance_valid(camera):camera.cull_mask=_camera_mask
	_camera=null

func _retire(id: int) -> void:
	var entry: Dictionary=_entries[id]
	var source=entry.source.get_ref()
	if is_instance_valid(source):
		source.layers=entry.layers;source.cast_shadow=entry.shadow
	if is_instance_valid(entry.proxy):
		# Detach the render instance before releasing shared material references.
		# Retired nodes may wait in the deletion queue while sources swap/fade.
		entry.proxy.hide();entry.proxy.mesh=null
		entry.proxy.material_override=null;entry.proxy.material_overlay=null
		entry.proxy.queue_free()
	_entries.erase(id);retired+=1

func clear() -> void:
	flight_shadows.clear()
	local_shadows.clear()
	for id in _entries.keys():_retire(id)
	_restore_camera()
	_actors.clear()
	if is_instance_valid(_root):_root.queue_free()
	_root=null

# Legacy diagnostic helper only; the R12 runtime applies common_guard once.
static func safe_mesh_transform(camera: Camera3D,source: MeshInstance3D,desired: Transform3D) -> Transform3D:
	# Preserve the source's near-clip status. Extremely close effect fragments
	# receive a smaller lift (or none), never disappear by moving through the eye.
	var bounds: AABB=source.get_aabb()
	var nearest: float=INF
	for corner in range(8):
		var point: Vector3=source.global_transform*bounds.get_endpoint(corner)
		nearest=minf(nearest,(camera.global_position-point).dot(camera.global_basis.z))
	var guard: float=camera.near+.002
	if nearest<=guard:return Transform3D.IDENTITY
	if camera.projection==Camera3D.PROJECTION_ORTHOGONAL:
		var depth_shift: float=desired.origin.dot(camera.global_basis.z)
		if depth_shift>nearest-guard:
			return Transform3D(Basis.IDENTITY,desired.origin*((nearest-guard)/depth_shift))
		return desired
	var scale: float=maxf(desired.basis.x.length(),guard/nearest)
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale),camera.global_position*(1.0-scale))

func invalidate_actor(actor: Node3D) -> void:
	if is_instance_valid(actor):_actors.erase(actor.get_instance_id())

func _actor_meshes(actor: Node3D) -> Array:
	var id: int=actor.get_instance_id()
	if not _actors.has(id) or int(_actors[id].children)!=actor.get_child_count():
		var meshes: Array=[]
		if actor is MeshInstance3D:meshes.append(actor)
		meshes.append_array(actor.find_children("*","MeshInstance3D",true,false))
		var records: Array=[]
		for mesh in meshes:records.append({"source":weakref(mesh),"mesh":null,"bounds":AABB()})
		_actors[id]={"source":weakref(actor),"children":actor.get_child_count(),"records":records}
		scans+=1
	return _actors[id].records

static func minimum_depth(camera: Camera3D,world_transform: Transform3D,bounds: AABB) -> float:
	# Exact support function of the transformed local box: three axes, not eight corners.
	var direction: Vector3=camera.global_basis.z
	var center: Vector3=world_transform*bounds.get_center()
	var extent: Vector3=bounds.size*.5
	return (camera.global_position-center).dot(direction)-absf(world_transform.basis.x.dot(direction))*extent.x-absf(world_transform.basis.y.dot(direction))*extent.y-absf(world_transform.basis.z.dot(direction))*extent.z

static func common_guard(camera: Camera3D,desired: Transform3D,nearest: float) -> Transform3D:
	var guard: float=camera.near+.002
	if not is_finite(nearest):return desired
	if nearest<=guard:return Transform3D.IDENTITY
	if camera.projection==Camera3D.PROJECTION_ORTHOGONAL:
		var shift: float=desired.origin.dot(camera.global_basis.z)
		if shift>nearest-guard:return Transform3D(Basis.IDENTITY,desired.origin*((nearest-guard)/shift))
		return desired
	var scale: float=maxf(desired.basis.x.length(),guard/nearest)
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale),camera.global_position*(1.0-scale))

func _sync_mesh(source: MeshInstance3D,world_transform: Transform3D,transform: Transform3D,alive: Dictionary) -> void:
	var id: int=source.get_instance_id();alive[id]=true
	if not _entries.has(id):
		if not source.is_visible_in_tree():return
		var proxy:=MeshInstance3D.new();proxy.name="Airspace_"+str(source.name);_root.add_child(proxy)
		_entries[id]={"source":weakref(source),"proxy":proxy,"layers":source.layers,"shadow":source.cast_shadow,"mesh":null,"surfaces":[],"override":null,"overlay":null}
		proxy.layers=source.layers & ~CANONICAL_LAYER;proxy.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		source.layers=CANONICAL_LAYER;source.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		created+=1
	var entry: Dictionary=_entries[id]
	var proxy: MeshInstance3D=entry.proxy
	if entry.mesh!=source.mesh:
		proxy.mesh=source.mesh;entry.mesh=source.mesh;entry.surfaces=[];bindings+=1
		entry.surfaces.resize(source.mesh.get_surface_count())
		for surface in range(source.mesh.get_surface_count()):entry.surfaces[surface]=proxy.get_surface_override_material(surface)
	if entry.override!=source.material_override:
		proxy.material_override=source.material_override;entry.override=source.material_override;bindings+=1
	if entry.overlay!=source.material_overlay:
		proxy.material_overlay=source.material_overlay;entry.overlay=source.material_overlay;bindings+=1
	for surface in range(source.mesh.get_surface_count()):
		var material=source.get_surface_override_material(surface)
		if entry.surfaces[surface]!=material:
			proxy.set_surface_override_material(surface,material);entry.surfaces[surface]=material;bindings+=1
	proxy.global_transform=transform*world_transform
	if proxy.transparency!=source.transparency:proxy.transparency=source.transparency
	if proxy.extra_cull_margin!=source.extra_cull_margin:proxy.extra_cull_margin=source.extra_cull_margin
	var shown: bool=source.is_visible_in_tree()
	if proxy.visible!=shown:proxy.visible=shown

# Compatibility diagnostic API only; production uses one fixed common lift.
static func robot_lift(_actor: Node3D,_form: float) -> float:return LIFT

func update(game) -> void:
	if not is_instance_valid(game.camera):return
	_ensure(game)
	var actors: Array=[]
	if is_instance_valid(game.player):actors.append(game.player)
	for enemy in game.enemies:
		if not bool(enemy.get("ground",false)) and is_instance_valid(enemy.node):actors.append(enemy.node)
	if is_instance_valid(game.boss):
		actors.append(game.boss)
	var actor_ids: Dictionary={};var visible_records: Array=[];var nearest: float=INF
	for actor in actors:
		actor_ids[actor.get_instance_id()]=true
		for record in _actor_meshes(actor):
			var source=record.source.get_ref()
			if not is_instance_valid(source) or source.mesh==null:continue
			if record.mesh!=source.mesh:record.mesh=source.mesh;record.bounds=source.get_aabb()
			var world_transform: Transform3D=source.global_transform
			visible_records.append({"source":source,"world":world_transform,"weight":1.0})
			if source.is_visible_in_tree():nearest=minf(nearest,minimum_depth(game.camera,world_transform,record.bounds))
	boss_transform=common_guard(game.camera,projection_transform(game.camera),nearest)
	var alive: Dictionary={}
	for record in visible_records:
		var transform: Transform3D=boss_transform
		# A surface ship crosses into the air layer only during deployment.
		# All already-airborne actors and fully deployed robots use identical T.
		# Derive from form (also deterministic for editor partial-pose fixtures),
		# never extend or change the existing boss_transform damage lock window.
		if record.weight<1.0:
			var scale: float=lerpf(1.0,boss_transform.basis.x.length(),record.weight)
			transform=Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale),boss_transform.origin*record.weight)
		_sync_mesh(record.source,record.world,transform,alive)
	for id in _entries.keys():
		if not alive.has(id):_retire(id)
	# Cosmetic FX own their presentation parent; never create per-particle proxies.
	if is_instance_valid(game.selective_combat_fx) and game.selective_combat_fx.has_method("set_airspace_transform"):
		game.selective_combat_fx.set_airspace_transform(boss_transform)

	if flight_shadows.wanted(game):
		if is_instance_valid(local_shadows.node): local_shadows.clear()
		# Ground meshes belong to the sun pass only. Do not lift them.
		for enemy in game.enemies:
			if enemy.get("ground",false): _ground_casters(enemy.node, actor_ids, visible_records)
		for target in game.scenery_targets:
			_ground_casters(target.node, actor_ids, visible_records)
		flight_shadows.update(game, visible_records)
	else:
		if is_instance_valid(flight_shadows._map): flight_shadows.clear()
		local_shadows.update(game,actors,_entries,_actors)
	for id in _actors.keys():
		if not actor_ids.has(id):_actors.erase(id)

func _ground_casters(actor: Node3D, actor_ids: Dictionary, records: Array) -> void:
	if not is_instance_valid(actor) or not actor.is_visible_in_tree(): return
	actor_ids[actor.get_instance_id()] = true
	for record in _actor_meshes(actor):
		var source = record.source.get_ref()
		if is_instance_valid(source) and source.mesh != null:
			records.append({"source": source, "world": source.global_transform})

func diagnostics() -> Dictionary:
	return {"active_proxies":_entries.size(),"created":created,"retired":retired,"shared_meshes":true,"shared_materials":true,"lift":LIFT,"actor_scans":scans,"resource_bindings":bindings}
