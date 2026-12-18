extends RefCounted
## Original six luminous streaks, in the common airspace frame.
## One persistent MultiMesh per profile. Both eyes share all transforms.
const DESIGN_HEIGHT := 960.
const LIGHT := preload("res://mr/pulse_trails.gdshader")
const LENGTH := [.90, .95, 1.12, 1.55, 1.27, 2.85]
const WIDTH := [3.2, 3.6, 4.5, 5.4, 3.4, 8.0]
const CYAN := Color("6bdbf3")
const WHITE := Color("e4f3ff")
const TINT := [CYAN, Color("f7c083"), Color("91bdff"), Color("7bfff1"), Color("7ad9ff"), Color("d5ff84")]
# The six batches share one origin. Preserve the original within-group draw
# order (0 or 3, then 1, 2, 4) without depth ties. Pickup trails begin at 71.
const PROFILE_PRIORITY := [60, 62, 63, 61, 64, 65]
var _root: Node3D
var _batches: Array[MultiMesh] = []
var _counts := PackedInt32Array([0, 0, 0, 0, 0, 0])


class Crystal:
	var surface := SurfaceTool.new()
	var tint: Color

	# A station gives radius in half-widths, fractional distance from the
	# leading tip, then lateral and longitudinal offsets in design pixels.
	func point(station: Vector4, height: float, color: Color, dye := 0., depth := 0.) -> void:
		surface.set_uv(Vector2(station.z, station.w))
		surface.set_uv2(Vector2(depth, dye))
		surface.set_color(color)
		surface.add_vertex(Vector3(station.x, station.y, height))

	# A pair of faceted cones on a single closed, elliptical girdle.
	func shard(a: Vector4, b: Vector4, ring: Vector4, radius: float, thickness: float, halo: bool) -> void:
		const RING := [-1., -.9, -.4, -.29, 0., .29, .4, .9, 1., .66, 0., -.66, -1.]
		for i in RING.size() - 1:
			var x: float = RING[i]
			var y: float = RING[i+1]
			var z := thickness if i < 8 else -thickness
			var u := ring + Vector4(x * radius, 0, 0, 0)
			var v := ring + Vector4(y * radius, 0, 0, 0)
			var h := z * sqrt(1.-x*x)
			var k := z * sqrt(1.-y*y)
			var heat: float = [.05, .08, .52, .95, 1., .59, .15, .33, .09, .4, .33, .06][i]
			var color := tint.lerp(WHITE, heat)
			var alpha := .80 + .20 * heat
			if i == 1: color *= .82
			var edge := Color(color, alpha)
			var nose := Color(color.lerp(Color.WHITE, .54), .97)
			var tail := Color(tint.lerp(WHITE, heat * .77), .84)
			var dye := 1. - heat
			if halo:
				nose = Color(tint, .24)
				edge = Color(tint, .145)
				tail = Color(tint, .095)
				dye = 1.
			point(a, 0., nose, dye * .39)
			point(v, k, edge, dye)
			point(u, h, edge, dye)
			point(b, 0., tail, dye)
			point(u, h, edge, dye)
			point(v, k, edge, dye)

	# The matching fine accents are narrow, solid prismatic rods.
	func line(a: Vector4, b: Vector4, width: float, color: Color, dye := 0.) -> void:
		# Use the original nominal width and span to bevel the tips of
		# each stroke. Its two centre points stay exactly on their stations.
		var axis := Vector2((a.x - b.x) * 8. + a.z - b.z, (b.y - a.y) * 42. + a.w - b.w).normalized()
		var reach := Vector4(0, 0, axis.y, -axis.x) * width * .67
		for i in 4:
			var d: float = [-1., 0., 1., 0.][i]
			var e: float = [0., 1., 0., -1.][i]
			var f: float = [0., 1., 0., -1.][i] * width * .5
			var g: float = [1., 0., -1., 0.][i] * width * .5
			point(a+reach*d, 0., color, dye, f)
			point(a+reach*e, 0., color, dye, g)
			point(b+reach*d, 0., color, dye, f)
			point(b+reach*d, 0., color, dye, f)
			point(a+reach*e, 0., color, dye, g)
			point(b+reach*e, 0., color, dye, g)
		for sign: float in [-1., 1.]:
			point(a+reach*sign, 0., color, dye)
			point(a, 0., color, dye, sign*width*.5)
			point(a-reach*sign, 0., color, dye)
			point(b+reach*sign, 0., color, dye)
			point(b-reach*sign, 0., color, dye)
			point(b, 0., color, dye, sign*width*.5)

	func build(kind: int) -> ArrayMesh:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		tint = TINT[kind]
		var end := Vector4(0, 1, 0, 0)
		var ridge := Vector4(0, 0, 0, -7.)
		shard(Vector4(0, 0, 0, 3.), end, ridge, 1.65, .5, true)
		shard(Vector4(0, 0, 0, 2.), end, ridge, 1., .37, false)
		for sign: float in [-1., 1.]:
			line(Vector4(0, .38, 0, 6), Vector4(sign, .38, sign*2., 0), 1.5, Color("dfb466", .8), -1.)
			if kind == 5:
				line(Vector4(sign, 0, 0, -7), Vector4(0, .88, sign*1.4, 0), 1.7, Color(tint, .86), 1.)
				for t: float in [.65, .32]:
					line(Vector4(0, t, 0, 4), Vector4(0, t, sign*9., -4), 1.6, Color(CYAN, .75))
			elif kind == 3:
				line(Vector4(sign, 0, 0, -7), Vector4(0, .75, sign*2., 0), 1.5, Color(tint, .68), 1.)
			elif kind == 2:
				line(Vector4(0, 1, 0, 12.), Vector4(0, 1, sign*5., 0), 1.72, Color(tint, .80), 1.)
		match kind:
			5: line(Vector4(0, 0, 0, 11), Vector4(0, .92, 0, 0), 3.1, Color(WHITE, .98))
			2: line(end, Vector4(0, 1, 0, -12), 2., Color(CYAN, .42))
			3: line(Vector4(0, 0, 0, 5), Vector4(0, .7, 0, 0), 2.1, Color(WHITE, .97))
			4: line(ridge, Vector4(0, 1, 0, -7), 1.25, Color(CYAN, .65))
			_: line(Vector4.ZERO, Vector4(0, .57, 0, 0), 1.3, Color(1, 1, 1, .92))
		surface.index()
		return surface.commit()


func _prepare(game) -> void:
	_batches.clear()
	_root = Node3D.new()
	_root.name = "PulseTrails"
	game.add_child(_root)
	for i in TINT.size():
		var node := MultiMeshInstance3D.new()
		node.name = "Profile%d" % i
		var mat := ShaderMaterial.new()
		mat.shader = LIGHT
		mat.render_priority = PROFILE_PRIORITY[i]
		var bright := Color("ffe6a0") if i == 3 or i == 5 else Color("b5edff")
		var delta: Color = bright - TINT[i]
		mat.set_shader_parameter("bright_delta", Vector3(delta.r, delta.g, delta.b))
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		# GLES3 multiplies the per-vertex tint by the packed instance color.
		# Write white explicitly, including the alpha channel.
		batch.use_colors = true
		batch.mesh = Crystal.new().build(i)
		batch.custom_aabb = AABB(Vector3(-48., -8., -48.), Vector3(96., 16., 96.))
		batch.instance_count = 32
		batch.visible_instance_count = 0
		node.multimesh = batch
		_root.add_child(node)
		_batches.append(batch)


func clear() -> void:
	if is_instance_valid(_root):
		_root.hide()
		_root.queue_free()
	_root = null
	_batches.clear()


func _place(kind: int, pose: Transform3D, data: Color) -> void:
	var index := _counts[kind]
	var batch := _batches[kind]
	batch.set_instance_transform(index, pose)
	batch.set_instance_color(index, Color.WHITE)
	batch.set_instance_custom_data(index, data)
	_counts[kind] += 1


func update(game) -> void:
	var state: int = game.paused_from_state if game.state == game.State.PAUSED else game.state
	if game.settings_open or state not in [game.State.PLAYING, game.State.DEPARTING, game.State.BOSS_DEFEAT, game.State.LOST]:
		if is_instance_valid(_root): _root.hide()
		return
	if not is_instance_valid(_root): _prepare(game)
	_root.show()
	_root.global_transform = game.gameplay_view.airspace.boss_transform
	_counts.fill(0)
	for kind in _batches.size():
		if game.shots.size() > _batches[kind].instance_count:
			_batches[kind].instance_count = nearest_po2(game.shots.size())
	var camera: Camera3D = game.camera
	var view := camera.get_camera_transform()
	var ortho := camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	var low: bool = game.gameplay_view.world_render_mode() == game.GameplayView.SHOULDER
	var unit := 2. / (DESIGN_HEIGHT * camera.get_camera_projection().y.y)
	var near := camera.near + .02
	for shot: Dictionary in game.shots:
		var alpha: float = game.gameplay_view.presentation.shot_alpha(shot) if low else 1.
		if alpha <= 0.: continue
		var kind := clampi(int(shot.type), 0, 5)
		var head := Vector3(shot.pos.x, game.GameplayView.PLANE_Y, shot.pos.y)
		var offset: Vector2 = shot.vel.normalized() * LENGTH[kind]
		var tail := head - Vector3(offset.x, 0., offset.y)
		var dh := (view.origin-head).dot(view.basis.z)
		if dh <= near: continue
		var dt := (view.origin-tail).dot(view.basis.z)
		if dt < near:
			tail = tail.lerp(head, (near-dt) / (dh-dt))
			dt = near
		var track := camera.unproject_position(head) - camera.unproject_position(tail)
		var span := track.length()
		if not is_finite(span) or span < .01: continue
		# The long axis is the original 3D path. A physical transverse
		# section supplies the old pixel width and genuine facet depth.
		var pixel := unit if ortho else unit * dh
		var side := -(view.basis.x * track.y + view.basis.y * track.x) / span
		var along := head - tail
		var up := side.cross(along).normalized()
		var pose := Transform3D(Basis(side*pixel, along, up*pixel), head)
		var width: float = WIDTH[kind] * shot.get("visual_width", 1.)
		if int(shot.get("power_tier", 0)) >= 6: alpha = -alpha
		_place(kind, pose, Color(width, span, 1. if ortho else dt/dh, alpha))
	for i in _batches.size():
		_batches[i].visible_instance_count = _counts[i]
