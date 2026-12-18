extends RefCounted
## The original gold chips in the shared world. Fixed pools draw all tails
## behind all chips, even when many chips converge.
const FINISH := preload("res://mr/reward_gems.gdshader")
const HEIGHT := 960.
const PLANE_Y := 1.25
var rendered_chip_count := 0
var _root: Node3D
var _gems: MultiMesh
var _tails: MultiMesh


static func _diamond(scale: float) -> ArrayMesh:
	# Clockwise outline as seen from the front. A closed dark girdle,
	# inset shoulder, polished ridge, then the back point of the cut.
	var sections := [
		Vector3(6.5, 8., 0.), Vector3(4.7, 6.3, .72), Vector3(3.9, 5.5, 1.24)
	]
	var points := PackedVector3Array([Vector3(0., 0., -1.55)])
	var indices := PackedInt32Array()
	var last := 0
	for section: Vector3 in sections:
		var start := points.size()
		for d: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			points.append(Vector3(d.x * section.x, -d.y * section.y, section.z))
		for i in 4:
			var j := (i + 1) % 4
			if last == 0:
				indices.append_array([0, start + j, start + i])
			else:
				indices.append_array([start + i, last + i, last + j, start + i, last + j, start + j])
		last = start
	var crown := points.size()
	points.append(Vector3(0., 0., 2.68))
	for i in 4:
		indices.append_array([crown, last + i, last + (i + 1) % 4])
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in points.size():
		var p := points[i]
		points[i] = p * scale
		normals.append(Vector3(p.x * .19, p.y * .108, 1.).normalized())
		uv.append(Vector2(p.x, p.y))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# The simulation keeps its original pool object and scaled mesh across
# resets. Construct resources here without attaching anything to the tree.
static func batch(rewards, trail: bool) -> MultiMesh:
	var mesh: Mesh
	if trail:
		var bar := BoxMesh.new()
		bar.size = Vector3(2., 2., 1.)
		mesh = bar
	else:
		mesh = _diamond(rewards.CHIP_VISUAL_SCALE)
	var finish := ShaderMaterial.new()
	finish.shader = FINISH
	finish.render_priority = 71 if trail else 72
	finish.set_shader_parameter(&"trail", trail)
	var tones := {&"gold": rewards.GOLD, &"light": rewards.GOLD_LIGHT,
		&"dark": rewards.GOLD_DARK, &"ink": rewards.INK}
	for key in tones:
		var tone: Color = tones[key]
		finish.set_shader_parameter(key, Vector3(tone.r, tone.g, tone.b))
	mesh.surface_set_material(0, finish)
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = rewards.MAX_PICKUPS
	instances.visible_instance_count = 0
	return instances


func _attach(instances: MultiMesh, label: String) -> void:
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = instances
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_root.add_child(node)


func clear() -> void:
	if rendered_chip_count == 0: return
	rendered_chip_count = 0
	if is_instance_valid(_root):
		_gems.visible_instance_count = 0
		_tails.visible_instance_count = 0


func update(game) -> void:
	var state: int = game.paused_from_state if game.state == game.State.PAUSED else game.state
	if game.rewards.pickups.is_empty() or game.settings_open or state not in [
			game.State.PLAYING, game.State.DEPARTING, game.State.BOSS_DEFEAT, game.State.LOST]:
		clear()
		return
	if not is_instance_valid(_root):
		_root = Node3D.new()
		_root.name = "RewardGems"
		_root.top_level = true
		game.add_child(_root)
		_tails = batch(game.rewards, true)
		_gems = game.rewards._chip_instances
		_attach(_tails, "Trails")
		_attach(_gems, "Diamonds")
	_root.global_transform = game.gameplay_view.airspace.boss_transform
	var camera: Camera3D = game.camera
	var frame := camera.get_camera_transform()
	var perspective := camera.projection != Camera3D.PROJECTION_ORTHOGONAL
	var unit := 2. / (HEIGHT * camera.get_camera_projection().y.y)
	var visible := 0
	var trails := 0
	for chip: Dictionary in game.rewards.pickups:
		if chip.graze and chip.age >= game.rewards.GRAZE_PICKUP_LIFETIME: continue
		var centre := Vector3(chip.pos.x, PLANE_Y, chip.pos.y)
		var point := camera.unproject_position(centre)
		if not point.is_finite() or point.x < -16. or point.x > 556. or point.y < 98. or point.y > 924.: continue
		var eye := frame.basis.z
		var pixel := unit
		if perspective:
			var depth := (frame.origin - centre).dot(eye)
			if depth <= camera.near + .02: continue
			# Keep the raised gem along the original sightline in the low view.
			eye = (frame.origin - centre) / depth
			pixel *= depth
		var tilt := Vector2.from_angle(.10 * sin(chip.age * 6. + chip.phase))
		var x := frame.basis.x * tilt.x - frame.basis.y * tilt.y
		var y := frame.basis.x * tilt.y + frame.basis.y * tilt.x
		var body := Basis(x, y, eye) * pixel
		_gems.set_instance_transform(visible, Transform3D(body, centre))
		visible += 1
		var delta := point - camera.unproject_position(Vector3(chip.previous.x, PLANE_Y, chip.previous.y))
		var length := minf(18., 4. + delta.length() * 1.1)
		if not delta.is_finite() or length <= 6.: continue # Entirely inside the ink silhouette.
		var heading := delta.normalized()
		var backward := frame.basis.y * heading.y - frame.basis.x * heading.x
		var side := frame.basis.x * heading.y + frame.basis.y * heading.x
		var tail := Basis(side * .6, backward * ((length - 3.) * .5), eye * .5) * pixel
		_tails.set_instance_transform(trails, Transform3D(tail, centre + backward * ((length + 3.) * .5 * pixel)))
		trails += 1
	_gems.visible_instance_count = visible
	_tails.visible_instance_count = trails
	rendered_chip_count = visible
