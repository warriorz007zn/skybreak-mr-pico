extends RefCounted
## Shared three-dimensional threat markers. One update and one closed
## geometry batch per active silhouette serve both eyes. No gameplay state
## or collision data is changed. All distances start in the original atlas.

const Catalog := preload("res://threat_catalog.gd")
const GLASS := preload("res://mr/threat_shapes.gdshader")
const PLANE_Y := 1.25
const UNIT := Vector2(.1, 0.)
const EMPTY := {}

static var _forms: Array[ArrayMesh] = []
static var _extent := PackedFloat32Array()

var _root: Node3D
var _batches: Array[MultiMesh] = []
var _counts := PackedInt32Array()
var _footprints := PackedVector3Array()
var submitted := 0
var offscreen := 0
var peak_submitted := 0
var draw_calls := 0


func _init() -> void:
	_counts.resize(Catalog.TYPES)
	_footprints.resize(Catalog.CAPACITY)
	if _forms.is_empty():
		for kind in Catalog.TYPES:
			_forms.append(_form(kind))
			# The asymmetric tips rotate with the path. A half-width can
			# leave corners under a label. Measure the actual radial reach.
			var vertices: PackedVector3Array = _forms[kind].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var reach := 0.0
			for p: Vector3 in vertices:
				reach = maxf(reach, p.x * p.x + p.y * p.y)
			_extent.append(sqrt(reach))


func _attach(game: Node3D) -> void:
	_root = Node3D.new()
	_root.name = "ThreatShapes"
	_root.top_level = true
	game.add_child(_root)
	_batches.clear()
	for kind in Catalog.TYPES:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = _forms[kind]
		batch.instance_count = Catalog.CAPACITY
		batch.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.name = "Form%02d" % (kind + 1)
		node.multimesh = batch
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.ignore_occlusion_culling = true
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_root.add_child(node)
		_batches.append(batch)


func clear() -> void:
	submitted = 0
	offscreen = 0
	draw_calls = 0
	for batch in _batches:
		if batch.visible_instance_count:
			batch.visible_instance_count = 0


func label_opacity(rect: Rect2) -> float:
	# Optional identity tags are drawn on the UI layer, after the world.
	# Leave a soft margin around the true projected solids. Use the same
	# centre-camera decision for both eyes to avoid monocular flicker.
	var opacity := 1.0
	for i in submitted:
		var p := _footprints[i]
		var dx := maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.)
		var dy := maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.)
		var d2 := dx * dx + dy * dy
		if d2 < (p.z + 3.) * (p.z + 3.):
			return 0.0
		if d2 < (p.z + 10.) * (p.z + 10.):
			opacity = minf(opacity, smoothstep(3., 10., sqrt(d2) - p.z))
	return opacity


func update(game) -> void:
	if game.bullets.is_empty() or not is_instance_valid(game.camera):
		clear()
		return
	if not is_instance_valid(_root):
		_attach(game)
	_counts.fill(0)
	submitted = 0
	offscreen = 0
	draw_calls = 0
	var camera: Camera3D = game.camera
	var perspective := camera.projection != Camera3D.PROJECTION_ORTHOGONAL
	var pose := camera.get_camera_transform()
	var inverse := pose.affine_inverse()
	var lift: Transform3D = game.gameplay_view.airspace.boss_transform
	var origin: Vector2 = game.screen_pos(Vector2.ZERO, PLANE_Y)
	var across: Vector2 = game.screen_pos(Vector2.RIGHT, PLANE_Y) - origin
	var forward: Vector2 = game.screen_pos(Vector2.DOWN, PLANE_Y) - origin
	var scale_x := across.length()
	if game.bullets.size() > _footprints.size():
		_footprints.resize(game.bullets.size())
	for bullet: Dictionary in game.bullets:
		var definition: Dictionary = bullet.get("campaign_body", EMPTY)
		var id: String = definition.get("id", bullet.get("catalog_id", ""))
		var kind: int = Catalog.CATALOG_TYPES.get(id, -1)
		if kind < 0:
			kind = int(bullet.type)
			if kind < 0 or kind > 3:
				push_error("Uncatalogued threat marker: " + str(kind))
				continue
		var p: Vector2 = bullet.pos
		var centre := Vector3(p.x, PLANE_Y, p.y)
		var point := origin + across * p.x + forward * p.y
		var axis_x := across
		var axis_y := forward
		var pixels := scale_x
		var oriented := kind == 2 or kind >= 4
		var eye := pose.basis.z
		if perspective:
			var depth := -(inverse * centre).z
			if depth <= camera.near + .02:
				offscreen += 1
				continue
			point = game.screen_pos(p, PLANE_Y)
			axis_x = (game.screen_pos(p + UNIT, PLANE_Y) - point) * 10.0
			if oriented:
				axis_y = (game.screen_pos(p + Vector2(0, .1), PLANE_Y) - point) * 10.0
			pixels = axis_x.length()
			# A pole above the centre must follow its sightline. A constant
			# camera normal would displace the core at the edge of the frustum.
			eye = (pose.origin - centre) / depth
		if not point.is_finite() or not is_finite(pixels) or pixels <= .0001 \
				or point.x < -40. or point.x > 580. or point.y < -40. or point.y > 1000.:
			offscreen += 1
			continue
		var visual: Dictionary = definition.get("visual", EMPTY)
		var radius := maxf(float(visual.get("minimum_radius_px", 3.5)), float(bullet.radius) * pixels)
		var step := _atlas_scale(kind, visual, radius) / pixels
		var x := pose.basis.x
		var y := pose.basis.y
		if oriented:
			var velocity: Vector2 = bullet.vel
			var direction := axis_x * velocity.x + axis_y * velocity.y
			# Same Y convention as the canvas atlas. Local +Y points up, and
			# catalogue tips point down until rotated into the projected motion.
			var angle := Catalog.rotation_for_velocity(direction) if kind >= 4 else direction.angle() + PI * .5
			var turn := Vector2.from_angle(angle)
			x = pose.basis.x * turn.x - pose.basis.y * turn.y
			y = pose.basis.x * turn.y + pose.basis.y * turn.x
		var axes := Basis(x * step.x, y * step.y, eye * minf(step.x, step.y))
		var batch := _batches[kind]
		var slot := _counts[kind]
		if slot == 0 and game.bullets.size() > batch.instance_count:
			batch.instance_count = game.bullets.size()
		batch.set_instance_transform(slot, lift * Transform3D(axes, centre))
		_counts[kind] = slot + 1
		_footprints[submitted] = Vector3(point.x, point.y, _extent[kind] * maxf(step.x, step.y) * pixels)
		submitted += 1
	for kind in Catalog.TYPES:
		var count := _counts[kind]
		if count != _batches[kind].visible_instance_count:
			_batches[kind].visible_instance_count = count
		if count:
			draw_calls += 1
	peak_submitted = maxi(peak_submitted, submitted)


static func _atlas_scale(kind: int, visual: Dictionary, radius_px: float) -> Vector2:
	if kind >= 4:
		return Vector2.ONE * (radius_px / 6.)
	if kind != 2:
		return Vector2.ONE * ((radius_px + 3.) / 16.)
	if visual.is_empty():
		return Vector2.ONE * ((radius_px + 3.) / 23.)
	return Vector2(
		(radius_px * float(visual.short_axis_radius) + float(visual.outline_px)) / (23. * .58),
		(radius_px * float(visual.long_axis_radius) + float(visual.outline_px)) / 23.
	)


static func _circle(radius: float, count: int) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for i in count:
		outline.append(Vector2.from_angle(TAU * i / count) * radius)
	return outline


static func _form(kind: int) -> ArrayMesh:
	var round_body := kind < 4 and kind != 2
	var shape := Catalog._catalog_polygon(kind)
	var outline := PackedVector2Array()
	if round_body:
		outline = _circle(17. if kind == 3 else 16., 16)
	elif kind == 2:
		outline = PackedVector2Array([Vector2(13.34, 0), Vector2(0, 23), Vector2(-13.34, 0), Vector2(0, -23)])
	else:
		# Preserve the actual concave notches, the original 1.4-unit external
		# outline and solid centre. All thirteen contours admit a radial fan.
		outline = Geometry2D.offset_polygon(shape, 1.4, Geometry2D.JOIN_ROUND)[0]
		outline = Geometry2D.merge_polygons(outline, _circle(6.18, 24))[0]
		if Geometry2D.is_polygon_clockwise(outline):
			outline.reverse()
	# A crown, shoulder, girdle and rear pavilion. Measured in the same
	# atlas units as the visible outline and the central collision cue.
	var profile := [Vector2(0., 1.), Vector2(.64, .83), Vector2(.86, .47), Vector2(1., 0.), Vector2(0., -.77)]
	if round_body:
		profile = [Vector2(0., 1.), Vector2(.60, .80), Vector2(.88, .475), Vector2(1., 0.), Vector2(.77, -.638), Vector2(0., -1.)]
	var depth := 14. if round_body else (10.8 if kind == 2 else 7.6)
	var n := outline.size()
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var cuts := PackedVector2Array()
	var indices := PackedInt32Array()
	var start := 0
	for ring in profile.size():
		var row: Vector2 = profile[ring]
		var next := points.size()
		for i in (n if row.x > 0. else 1):
			var p := outline[i] * row.x
			var edge := 0.
			if kind >= 4:
				edge = maxf(.0, -Catalog._polygon_distance(p, shape))
			var position := Vector3(p.x, p.y, depth * row.y)
			points.append(position)
			normals.append(position.normalized())
			uv.append(p)
			cuts.append(Vector2(row.x, edge))
		if ring > 0:
			for i in n:
				var j := (i + 1) % n
				if ring == 1:
					indices.append_array(PackedInt32Array([start, next + j, next + i]))
				elif row.x == 0.:
					indices.append_array(PackedInt32Array([start + i, start + j, next]))
				else:
					indices.append_array(PackedInt32Array([start + i, start + j, next + j, start + i, next + j, next + i]))
		start = next
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = cuts
	arrays[Mesh.ARRAY_INDEX] = indices
	var form := ArrayMesh.new()
	form.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface := ShaderMaterial.new()
	surface.shader = GLASS
	surface.render_priority = 125
	var paint: Color = Catalog.COLORS[kind]
	surface.set_shader_parameter(&"paint", Vector3(paint.r, paint.g, paint.b))
	surface.set_shader_parameter(&"style", kind)
	form.surface_set_material(0, surface)
	return form
