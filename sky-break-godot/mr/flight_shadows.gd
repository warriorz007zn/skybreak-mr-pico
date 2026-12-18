extends RefCounted
## A single orthographic light-space map for both eyes. Reuse the exact mesh
## and animated part transforms *before* the camera-dependent depth lift.
## Thus switching view cannot drag the shadows across the runway.

const CASTER := preload("res://mr/flight_caster.gdshader")
const Encoding := preload("res://unit_outline_encoding.gd")
var _map: SubViewport
var _surface: ShaderMaterial
var _pieces := {}
var _receivers: Array[ShaderMaterial] = []
var _route := 0
var _stamp := 0


func wanted(game) -> bool:
	return "mr_quality" in game and game.mr_quality == 1 and not game.chunks.is_empty() \
		and is_instance_valid(game.chunks[0]) and game.chunks[0].has_meta(&"dawn_ocean")


func _ensure(game) -> void:
	if not is_instance_valid(_map):
		_map = SubViewport.new()
		_map.name = "DawnShadowMap"
		_map.size = Vector2i(512, 768)
		_map.world_3d = World3D.new()
		_map.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_map.gui_disable_input = true
		game.add_child(_map)
		var lens := Camera3D.new()
		lens.environment = Encoding.data_environment()
		lens.set_orthogonal(30., .1, 30.)
		lens.keep_aspect = Camera3D.KEEP_HEIGHT
		lens.position = Vector3(0., 15., 0.)
		lens.rotation.x = -PI * .5
		_map.add_child(lens)
		lens.make_current()
		_surface = ShaderMaterial.new()
		_surface.shader = CASTER
	if _route == game.chunks[0].get_instance_id():
		return
	_unbind()
	_route = game.chunks[0].get_instance_id()
	for chunk in game.chunks:
		for key in [&"dawn_land", &"dawn_ocean"]:
			if not chunk.has_meta(key):
				continue
			var mat: ShaderMaterial = chunk.get_meta(key)
			if mat not in _receivers:
				mat.set_shader_parameter(&"flight_shadow", _map.get_texture())
				mat.set_shader_parameter(&"flight_shadow_active", true)
				_receivers.append(mat)


func _unbind() -> void:
	for mat in _receivers:
		mat.set_shader_parameter(&"flight_shadow_active", false)
		mat.set_shader_parameter(&"flight_shadow", null)
	_receivers.clear()
	_route = 0


func clear() -> void:
	_unbind()
	_pieces.clear()
	_surface = null
	if is_instance_valid(_map):
		_map.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_map.queue_free()
	_map = null


func update(game, records: Array) -> void:
	if game.get_viewport().disable_3d:
		if is_instance_valid(_map):
			clear()
		return
	_ensure(game)
	_stamp += 1
	for record in records:
		var source: MeshInstance3D = record.source
		if not source.is_visible_in_tree() or source.transparency > .5 or source.is_queued_for_deletion():
			continue
		var paint := source.get_active_material(0)
		if paint is BaseMaterial3D and paint.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and paint.albedo_color.a <= .001:
			continue
		var id := source.get_instance_id()
		if not _pieces.has(id):
			# The mask has no emissive exhaust, muzzle flashes or hit overlays.
			var parent := source.get_parent()
			if source.name == &"MuzzleFlash" or parent.name in [&"FlightAfterburner", &"MuzzleFlash"]:
				continue
			var piece := MeshInstance3D.new()
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			piece.extra_cull_margin = 4.
			piece.material_override = _surface
			_map.add_child(piece)
			_pieces[id] = {"node": piece, "stamp": 0, "mesh": null}
		var entry: Dictionary = _pieces[id]
		var plane: MeshInstance3D = entry.node
		if entry.mesh != source.mesh:
			var mesh := source.mesh
			if mesh is ArrayMesh and mesh.shadow_mesh != null:
				mesh = mesh.shadow_mesh
			plane.mesh = mesh
			entry.mesh = source.mesh
		entry.stamp = _stamp
		plane.transform = record.world
	for id in _pieces.keys():
		if _pieces[id].stamp != _stamp:
			var retired: MeshInstance3D = _pieces[id].node
			retired.visible = false
			retired.mesh = null
			retired.queue_free()
			_pieces.erase(id)
	# No per-eye redraw and no continuous processing once presentation stops.
	_map.render_target_update_mode = SubViewport.UPDATE_ONCE
