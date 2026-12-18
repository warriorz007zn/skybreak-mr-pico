extends RefCounted
## Render-only depth framing. Never edits actor position/visibility, combat arrays,
## lifetime, hit overlays, RNG, or the canonical gameplay camera.
const ENTRY_FAR_Z := -10.2
const ENTRY_CLEAR_Z := -8.85 # Completely visible before the -8.8 firing seal.
const SIDE_CLEAR_X := 6.2 # Beyond player x=5.25 plus the .36 body contact radius.
const SIDE_FAR_X := 9.0
var _actors: Dictionary = {}
var _coastal_mist := false

static func actor_alpha(position: Vector2) -> float:
	return minf(smoothstep(ENTRY_FAR_Z,ENTRY_CLEAR_Z,position.y),1.0-smoothstep(SIDE_CLEAR_X,SIDE_FAR_X,absf(position.x)))

static func shot_alpha(shot: Dictionary) -> float:
	var end_z: float=float(shot.get("far_z",-13.0))
	return smoothstep(end_z+.08,end_z+1.8,float(shot.pos.y))

func update(game,weight: float) -> void:
	weight=clampf(weight,0.0,1.0)
	_coastal_mist = true
	var enabled: bool=weight>.00001
	if not enabled:
		_restore_all()
		return
	var alive: Dictionary={}
	for actor in game.enemies:
		if not is_instance_valid(actor.node):continue
		var id: int=actor.node.get_instance_id();alive[id]=true
		_apply_actor(actor.node,lerpf(1.0,actor_alpha(actor.pos),weight))
	# Boss entry uses the same unmodified root position and becomes solid well
	# before its normal attack location. All already-in-arena forms stay opaque.
	if is_instance_valid(game.boss):
		var id: int=game.boss.get_instance_id();alive[id]=true
		_apply_actor(game.boss,lerpf(1.0,actor_alpha(Vector2(game.boss.position.x,game.boss.position.z)),weight))
	for id in _actors.keys():
		if not alive.has(id):_restore_actor(id)

func _apply_actor(node: Node3D,alpha: float) -> void:
	var id: int=node.get_instance_id()
	if alpha>=.99999:
		if _actors.has(id):_restore_actor(id)
		return
	if not _actors.has(id):
		var rows: Array=[];var materials: Dictionary={}
		_collect(node,rows,materials)
		_actors[id]={"rows":rows,"materials":materials}
	var state: Dictionary=_actors[id]
	for entry in state.materials.values():
		var tint: Color = entry.color
		var coated: StandardMaterial3D = entry.clone
		if _coastal_mist and alpha > 0.0:
			# Keep the original visibility gate. As soon as a unit arrives,
			# shade solid paint through sea air. Never blend the wave texture
			# through the hull or sort the cockpit behind a transparent wing.
			var haze := 1.0 - alpha
			coated.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			coated.albedo_color = tint.lerp(Color("607e92"), .45 * haze)
			coated.emission_enabled = true
			coated.emission = entry.emission.lerp(Color("638297"), haze)
			coated.emission_energy_multiplier = lerpf(entry.energy, .48, haze)
		else:
			tint.a *= alpha
			coated.albedo_color = tint
			coated.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

func _collect(node: Node,rows: Array,materials: Dictionary) -> void:
	if node is MeshInstance3D and node.mesh!=null:
		var slots: Array=[-1] if node.material_override!=null else range(node.mesh.get_surface_count())
		for slot in slots:
			var original: Material=node.material_override if slot==-1 else node.get_surface_override_material(slot)
			var source: Material=original if original!=null else node.mesh.surface_get_material(slot)
			# Production models use StandardMaterial3D. Unknown custom shaders
			# remain intact rather than silently losing their visual semantics.
			if not source is StandardMaterial3D:continue
			var key: int=source.get_instance_id()
			if not materials.has(key):
				var clone: StandardMaterial3D=source.duplicate()
				clone.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
				materials[key]={"clone":clone,"color":source.albedo_color,
					"emission": source.emission if source.emission_enabled else Color.BLACK,
					"energy": source.emission_energy_multiplier if source.emission_enabled else 0.0}
			rows.append({"node":weakref(node),"slot":slot,"original":original})
			if slot==-1:node.material_override=materials[key].clone
			else:node.set_surface_override_material(slot,materials[key].clone)
	for child in node.get_children():_collect(child,rows,materials)

func _restore_actor(id: int) -> void:
	var state: Dictionary=_actors[id]
	for row in state.rows:
		var node=row.node.get_ref()
		if not is_instance_valid(node):continue
		if row.slot==-1:node.material_override=row.original
		else:node.set_surface_override_material(row.slot,row.original)
	_actors.erase(id)

func _restore_all() -> void:
	for id in _actors.keys():_restore_actor(id)
