extends RefCounted
## V32: one visible-silhouette target for ordinary fire and the focus beam.
## Mesh-local compound hulls are baked from the actual GLB vertex components.
const SHOT_HEIGHT := 1.25
const CACHE_KEY := "v32_boss_geometry"
const PENDING_KEY := "v32_pending_muzzles"
const EPSILON := .000001
static var _data: Dictionary = {}

static func _load_data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://boss_geometry_data.json"))
		if parsed is Dictionary: _data=parsed.get("models",{})
	return _data

static func _view_direction(game) -> Vector3:
	var camera = game.gameplay_camera() if game.has_method("gameplay_camera") else game.get("camera")
	if camera is Camera3D and is_instance_valid(camera):
		var direction: Vector3=camera.global_basis.z
		if absf(direction.y)>EPSILON:return direction
	# Headless attack fixtures without a camera use the production view, not XZ.
	return Vector3(0,23,15).normalized()

static func project_world(game, world: Vector3) -> Vector2:
	return _project(world,_view_direction(game))

static func _project(world: Vector3, direction: Vector3) -> Vector2:
	var projected: Vector3=world+direction*((SHOT_HEIGHT-world.y)/direction.y)
	return Vector2(projected.x,projected.z)

static func _new_cache(actor: Node3D) -> Dictionary:
	var parts: Array[Dictionary]=[]
	var kind: String=str(actor.get_meta("model_kind",""))
	var model: Dictionary=_load_data().get(kind,{})
	for node in actor.find_children("*","MeshInstance3D",true,false):
		var name: String=str(node.name)
		if not model.has(name):continue
		var pieces: Array[Dictionary]=[]
		for component in range(model[name].size()):
			var vertices:Array=model[name][component]
			var local:=PackedVector3Array()
			for v in vertices:local.append(Vector3(v[0],v[1],v[2]))
			var projected:=PackedVector2Array()
			projected.resize(local.size())
			pieces.append({"local":local,"projected":projected,"polygon":PackedVector2Array(),"normals":PackedVector2Array(),"offsets":PackedFloat32Array(),"bounds":Rect2()})
		parts.append({"node":node,"name":name,"pieces":pieces,"transform":Transform3D.IDENTITY,"visible":false,"ready":false,"bounds":Rect2(),"coarse_transform":Transform3D.IDENTITY,"coarse_ready":false,"local_bounds":node.mesh.get_aabb(),"needs_exact":true})
	var cache: Dictionary={"parts":parts,"direction":Vector3.ZERO,"frame":-1,"bounds":Rect2(),"refreshes":0,"vertices":0,"polygons":0}
	actor.set_meta(CACHE_KEY,cache)
	return cache

static func prepare(game) -> Dictionary:
	# Exact broadphase from each visible mesh's transformed native AABB. Only a
	# mesh touched by a shot needs its expensive connected-component hulls.
	if not is_instance_valid(game.boss):return {}
	var actor: Node3D=game.boss
	var cache: Dictionary=actor.get_meta(CACHE_KEY,{})
	if cache.is_empty():cache=_new_cache(actor)
	var direction:=_view_direction(game)
	var view_changed: bool=not direction.is_equal_approx(cache.direction)
	var first:=true
	for part in cache.parts:
		var node: MeshInstance3D=part.node
		var visible: bool=is_instance_valid(node) and node.is_visible_in_tree()
		if not visible:part.visible=false;continue
		var transform: Transform3D=node.global_transform
		if view_changed or not part.coarse_ready or not part.visible or not transform.is_equal_approx(part.coarse_transform):
			var box: AABB=transform*part.local_bounds
			var bounds:=Rect2(_project(box.position,direction),Vector2.ZERO)
			for corner in range(8):bounds=bounds.expand(_project(box.get_endpoint(corner),direction))
			part.bounds=bounds.grow(.00001)
			part.coarse_transform=transform;part.coarse_ready=true
			part.needs_exact=true
		part.visible=true
		cache.bounds=part.bounds if first else cache.bounds.merge(part.bounds)
		first=false
	cache.direction=direction;cache.frame=Engine.get_process_frames()
	return cache

static func _refresh_part(part: Dictionary, direction: Vector3, cache: Dictionary) -> void:
	if not bool(part.needs_exact):return
	var transform: Transform3D=part.coarse_transform
	for piece in part.pieces:
		var local: PackedVector3Array=piece.local
		var points: PackedVector2Array=piece.projected
		for i in range(local.size()):points[i]=_project(transform*local[i],direction)
		piece.projected=points
		var polygon: PackedVector2Array=Geometry2D.convex_hull(points)
		if polygon.size()>1 and polygon[0].is_equal_approx(polygon[-1]):polygon.remove_at(polygon.size()-1)
		piece.polygon=polygon
		var normals: PackedVector2Array=piece.normals
		var offsets: PackedFloat32Array=piece.offsets
		normals.resize(polygon.size());offsets.resize(polygon.size())
		var centre:=Vector2.ZERO
		for point in polygon:centre+=point
		if not polygon.is_empty():centre/=polygon.size()
		var bounds:=Rect2(centre,Vector2.ZERO)
		for i in range(polygon.size()):
			var edge: Vector2=polygon[(i+1)%polygon.size()]-polygon[i]
			var normal:=Vector2(edge.y,-edge.x).normalized()
			if normal.dot(centre-polygon[i])>0:normal=-normal
			normals[i]=normal;offsets[i]=normal.dot(polygon[i])
			bounds=bounds.expand(polygon[i])
		piece.normals=normals;piece.offsets=offsets;piece.bounds=bounds
	part.transform=transform;part.ready=true;part.needs_exact=false
	cache.refreshes+=1

static func refresh(game) -> Dictionary:
	# Full silhouette consumers (focus beam/laboratory) retain exact geometry.
	var cache:=prepare(game)
	if cache.is_empty():return cache
	var vertices:=0
	var polygons:=0
	for part in cache.parts:
		if not part.visible:continue
		_refresh_part(part,cache.direction,cache)
		for piece in part.pieces:
			vertices+=piece.polygon.size();polygons+=1
	cache.vertices=vertices;cache.polygons=polygons
	return cache

static func trace(game, start: Vector2, finish: Vector2, radius: float=0.0) -> Dictionary:
	var result: Dictionary={}
	trace_into(game,start,finish,radius,result)
	return result

static func trace_into(game, start: Vector2, finish: Vector2, radius: float, result: Dictionary) -> void:
	result.hit=false;result.t=1.0;result.pos=finish;result.surface_pos=finish;result.normal=Vector2.ZERO;result.height=SHOT_HEIGHT;result.part=""
	if not start.is_finite() or not finish.is_finite() or not is_finite(radius) or not is_instance_valid(game.boss):return
	radius=maxf(0.0,radius)
	var cache: Dictionary=game.boss.get_meta(CACHE_KEY,{})
	if cache.is_empty() or int(cache.frame)!=Engine.get_process_frames():cache=prepare(game)
	if cache.is_empty():return
	var delta:=finish-start
	var swept:=Rect2(start,Vector2.ZERO).expand(finish).grow(radius+EPSILON)
	if not swept.intersects(cache.bounds,true):return
	var best:=1.0+EPSILON
	for part in cache.parts:
		if not part.visible or not swept.intersects(part.bounds,true):continue
		_refresh_part(part,cache.direction,cache)
		for piece in part.pieces:
			var polygon: PackedVector2Array=piece.polygon
			if polygon.size()<3 or not swept.intersects(piece.bounds,true):continue
			var normals: PackedVector2Array=piece.normals
			var offsets: PackedFloat32Array=piece.offsets
			var enter:=0.0
			var leave:=minf(1.0,best)
			var normal: Vector2=-delta.normalized()
			var rejected:=false
			for i in range(polygon.size()):
				var distance: float=normals[i].dot(start)-offsets[i]-radius
				var velocity: float=normals[i].dot(delta)
				if absf(velocity)<EPSILON:
					if distance>EPSILON:rejected=true;break
				elif velocity<0:
					var t: float=-distance/velocity
					if t>enter:enter=t;normal=normals[i]
				else:leave=minf(leave,-distance/velocity)
				if enter>leave+EPSILON:rejected=true;break
			if rejected or enter>best or leave<0 or enter>1.0:continue
			# Offset edges alone create square corner padding. Validate the exact
			# round cap, then intersect the nearest vertex circle when necessary.
			if radius>EPSILON:
				var point: Vector2=start+delta*enter
				var closest:=Vector2.ZERO
				var distance_squared:=INF
				var inside:=true
				for i in range(polygon.size()):
					inside=inside and normals[i].dot(point)-offsets[i]<=EPSILON
					var q:=Geometry2D.get_closest_point_to_segment(point,polygon[i],polygon[(i+1)%polygon.size()])
					var ds: float=point.distance_squared_to(q)
					if ds<distance_squared:distance_squared=ds;closest=q
				if not inside and distance_squared>radius*radius+EPSILON:
					var corrected:=INF
					var length_squared:=delta.length_squared()
					if length_squared<EPSILON:continue
					for vertex in polygon:
						var offset:=start-vertex
						var b: float=offset.dot(delta)
						var determinant: float=b*b-length_squared*(offset.length_squared()-radius*radius)
						if determinant<0:continue
						var t: float=(-b-sqrt(determinant))/length_squared
						if t>=enter-EPSILON and t<=leave+EPSILON and t<corrected:corrected=t;closest=vertex
					if not is_finite(corrected):continue
					enter=corrected;point=start+delta*enter
				if not inside:normal=(point-closest).normalized()
			if enter<best:
				best=enter;result.hit=true;result.t=clampf(enter,0.0,1.0);result.pos=start+delta*result.t;result.normal=normal;result.part=part.name
				result.surface_pos=result.pos-normal*radius if enter>EPSILON else result.pos

static func muzzle_node(game, side: float=0.0) -> MeshInstance3D:
	if not is_instance_valid(game.boss):return null
	var actor: Node3D=game.boss
	var names := ["missilePodL","missilePodR"]
	var chosen: MeshInstance3D=null
	var best: float=-INF
	for name in names:
		var node:=actor.find_child(name,true,false) as MeshInstance3D
		if node==null:continue
		var pos:=project_world(game,node.global_position)
		var rank: float=pos.x*side if absf(side)>=.1 else pos.y
		if rank>best:best=rank;chosen=node
	return chosen

static func muzzle_local(node: MeshInstance3D) -> Vector3:
	if node.has_meta("v32_muzzle_local"):return node.get_meta("v32_muzzle_local")
	# The authored gun/rocket models point along local -Z. Use the centre of
	# the frontmost actual triangle, not a pivot or an average between barrels.
	var faces: PackedVector3Array=node.mesh.get_faces()
	var centre:=Vector3.ZERO
	var best:=INF
	for i in range(0,faces.size(),3):
		var candidate: Vector3=(faces[i]+faces[i+1]+faces[i+2])/3.0
		if candidate.z<best:best=candidate.z;centre=candidate
	node.set_meta("v32_muzzle_local",centre)
	return centre

static func muzzle(game, side: float=0.0) -> Vector2:
	var node:=muzzle_node(game,side)
	if node==null:return game.boss_pos
	return project_world(game,node.global_transform*muzzle_local(node))

static func sync_spawned_muzzles(game) -> void:
	# Production sets the base form before firing, then layers the displayed
	# windup/recoil. Call once after that final pose and before bullet motion.
	# Only this frame's new rounds move; live projectiles never track a weapon.
	if int(game.get_meta(PENDING_KEY,0))<=0:return
	game.set_meta(PENDING_KEY,0)
	if not is_instance_valid(game.boss):return
	var bullets = game.get("bullets")
	if not bullets is Array:return
	var origins: Array[Vector2]=[muzzle(game,-1.),muzzle(game),muzzle(game,1.)]
	var displayed = game.get("emission_origins")
	for bullet in bullets:
		if not bool(bullet.get("boss_muzzle_pending",false)):continue
		bullet.boss_muzzle_pending=false
		if float(bullet.get("age",0.0))>EPSILON:continue
		var previous: Vector2=bullet.pos
		var actual: Vector2=origins[clampi(int(bullet.boss_muzzle_side)+1,0,2)]
		bullet.pos=actual;bullet.boss_origin=actual
		if bullet.has("boss_muzzle_target"):
			var direction: Vector2=(Vector2(bullet.boss_muzzle_target)-actual).normalized()
			if direction.y<.18:direction=Vector2(direction.x,.18).normalized()
			bullet.vel=direction.rotated(float(bullet.get("boss_muzzle_angle",0.0)))*Vector2(bullet.vel).length()
		if displayed is Array:
			for i in range(displayed.size()):
				if Vector2(displayed[i]).is_equal_approx(previous):displayed[i]=actual
