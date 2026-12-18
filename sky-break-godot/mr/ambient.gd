extends RefCounted
## Coast-only light housings and wisps. Anchors are local to the same 18-unit
## blocks as the structures. One stage clock drives the same plumes in both eyes.

const LAMPS := preload("res://mr/ambient_lamps.gdshader")
const SMOKE := preload("res://mr/ambient_smoke.gdshader")
const AFTER_LIMIT := 3
const AFTER_SECONDS := 1.8
const SMOKE_END := 24.0
const AIR := &"dawn_air"
static var _field: ImageTexture3D
static var _mark: ArrayMesh


class Route:
	var lamps := ShaderMaterial.new()
	var smoke := ShaderMaterial.new()
	var plumes: Array[MeshInstance3D] = []
	var residuals: Array[MeshInstance3D] = []
	var enabled := true
	var next := 0
	var seconds := 0.0


class Batch:
	var lights := SurfaceTool.new()
	var wisps := SurfaceTool.new()
	var has_lights := false
	var has_smoke := false

	func _init() -> void:
		lights.begin(Mesh.PRIMITIVE_TRIANGLES)
		wisps.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Perpendicular half-axes form an actual world-space face or light pool.
	func lamp(at: Vector3, across: Vector3, along: Vector3, kind: float, phase: float) -> void:
		has_lights = true
		for uv in [Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
			lights.set_uv(uv)
			lights.set_uv2(Vector2(kind, phase))
			lights.add_vertex(at + across * uv.x + along * uv.y)

	# Taper the volume towards its source to skip empty air. UV2 and
	# vertex green store the local ray entry before wind shear.
	func plume(at: Vector3, height: float, phase: float, soot: float) -> void:
		has_smoke = true
		for i in [4,6,5, 5,6,7, 0,1,2, 1,3,2, 0,4,1, 1,4,5,
				2,3,6, 3,7,6, 0,2,4, 2,6,4, 1,5,3, 5,7,3]:
			var y := float((i >> 1) & 1)
			var ring := Vector2((i & 1) - 0.5, ((i >> 2) & 1) - 0.5) * (0.5 + 0.5 * y)
			wisps.set_color(Color(0.0, y, 0.0))
			wisps.set_uv(Vector2(phase, soot))
			wisps.set_uv2(ring)
			wisps.add_vertex(at + height * Vector3(ring.x + 0.66 * y, y, ring.y + 0.37 * y))

	func finish(block: Node3D, route: Route) -> void:
		if has_lights:
			_attach(block, lights, route.lamps, "QuayLighting")
		if has_smoke:
			route.plumes.append(_attach(block, wisps, route.smoke, "CoastalAir"))

	func _attach(block: Node3D, faces: SurfaceTool, material: ShaderMaterial, label: String) -> MeshInstance3D:
		faces.index()
		var node := MeshInstance3D.new()
		node.name = label
		node.mesh = faces.commit()
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		block.add_child(node)
		return node


static func density_field() -> ImageTexture3D:
	# One small, seamless 32 KiB density field per process. The fixed seed
	# does not consume the game's random stream, including on a restart.
	if not _field:
		var noise := FastNoiseLite.new()
		noise.seed = 4919
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = 3
		noise.frequency = 0.13
		var slices := noise.get_seamless_image_3d(32, 32, 32, false, false, 0.25)
		_field = ImageTexture3D.new()
		_field.create(Image.FORMAT_L8, 32, 32, 32, false, slices)
	return _field


static func install(chunks: Array[Node3D]) -> void:
	if chunks.is_empty() or chunks[0].has_meta(AIR):
		return
	if not _mark:
		var mark := Batch.new()
		mark.plume(Vector3.ZERO, 1.0, 0.0, 1.0)
		mark.wisps.index()
		_mark = mark.wisps.commit()
	var route := Route.new()
	route.lamps.shader = LAMPS
	route.lamps.render_priority = -12
	route.smoke.shader = SMOKE
	route.smoke.render_priority = -11
	route.smoke.set_shader_parameter(&"density_field", density_field())
	route.smoke.set_shader_parameter(&"fade_end", SMOKE_END)
	chunks[0].set_meta(AIR, route)
	for i in chunks.size():
		var b := Batch.new()
		var district: int = chunks[i].get_meta(&"district")
		if district <= 3:
			for k in 12:
				var z := -8.575 + 1.5 * k
				for side in [-1.0, 1.0]:
					b.lamp(Vector3(side * 1.48, -0.226, z), Vector3.RIGHT * 0.17, Vector3.BACK * 0.39, 0, k - 12 * i)
		match district:
			2:
				for z in [-5.5, 4.7]:
					b.lamp(Vector3(3.08, 0.216, z + 1.489), Vector3.RIGHT * 0.69, Vector3.UP * 0.065, 1, 0)
				b.lamp(Vector3(-2.63, 0.216, 3.514), Vector3.RIGHT * 0.51, Vector3.UP * 0.065, 1, 0)
				if i == 1:
					b.plume(Vector3(-2.60, 0.158, -0.897), 1.22, 2.35, 0.25)
				elif i == 2:
					# Both fire positions also feed ambient_bounce.gdshaderinc.
					b.plume(Vector3(4.30, -0.065, 2.73), 1.72, 3.18, 1.0)
			1:
				var z := -2.65 if i == 3 else 0.35
				b.plume(Vector3(3.83, 0.66, z), 1.70, 1.72 * i, 0.03)
				b.lamp(Vector3(3.05, 0.171, 6.572), Vector3.RIGHT * 0.68, Vector3.UP * 0.07, 1, 0)
			3:
				# Sweep around the octagonal lantern, behind the rail.
				for k in 8:
					var phase := TAU * (k + 0.5) / 8
					var radial := Vector3(sin(phase), 0.0, cos(phase))
					var side := Vector3(radial.z, 0.0, -radial.x)
					b.lamp(Vector3(-5.65, 0.814, 4.5) + radial * 0.179, side * 0.074, Vector3.UP * 0.087, 2, phase)
			0:
				for z in [-3.6, 3.3]:
					b.lamp(Vector3(-5.65, 1.09, z + 0.218), Vector3.RIGHT * 0.17, Vector3.UP * 0.14, 1, 0)
				for z in [-2.878, 5.122]:
					b.lamp(Vector3(3.22, 0.32, z), Vector3.RIGHT * 0.62, Vector3.UP * 0.07, 1, 0)
				if i == 6:
					b.plume(Vector3(-2.82, 0.119, -2.85), 1.85, 1.57, 1.0)
				elif i == 8:
					b.plume(Vector3(2.74, 0.77, 3.67), 1.36, 0.63, 0.05)
			5:
				if i == 10:
					b.plume(Vector3(-4.0, 0.47, 0.76), 1.55, 3.9, 0.53)
				else:
					b.plume(Vector3(5.08, 0.455, 0.20), 1.36, 0.36, 0.4)
		b.finish(chunks[i], route)


static func _route(chunks: Array) -> Route:
	if chunks.is_empty() or not is_instance_valid(chunks[0]) or not chunks[0].has_meta(AIR):
		return null
	return chunks[0].get_meta(AIR)


static func tick(chunks: Array, stage_time: float) -> void:
	var route := _route(chunks)
	if not route:
		return
	route.seconds = stage_time
	route.lamps.set_shader_parameter(&"seconds", stage_time)
	route.smoke.set_shader_parameter(&"seconds", stage_time)
	# Districts translate only. Skip both eyes' volume integration only when
	# the nearest corner of this entire batch is beyond the zero-alpha plane.
	for plume in route.plumes:
		var block := plume.get_parent_node_3d()
		if block.visible:
			plume.visible = block.position.z + plume.mesh.get_aabb().end.z > -SMOKE_END
	for mark in route.residuals:
		var age: float = (stage_time - float(mark.get_meta(&"born"))) / AFTER_SECONDS
		mark.visible = route.enabled and age >= 0.0 and age < 1.0
		if age >= 0.0 and age < 1.0:
			mark.material_override.set_shader_parameter(&"age", age)


static func set_impacts(chunks: Array, enabled: bool) -> void:
	var route := _route(chunks)
	if route:
		route.enabled = enabled
		if not route.residuals.is_empty():
			tick(chunks, route.seconds)


static func aftermath(chunks: Array, pos: Vector2, size: float, stage_time: float) -> void:
	var route := _route(chunks)
	if not route or not route.enabled:
		return
	# Ground events alone leave a smouldering footprint. It inherits the
	# route's exact displacement, including braking at the arena.
	var mark: MeshInstance3D
	if route.residuals.size() < AFTER_LIMIT:
		mark = MeshInstance3D.new()
		mark.name = "CoolingAsh%d" % route.next
		mark.mesh = _mark
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.material_override = route.smoke.duplicate()
		chunks[0].add_child(mark)
		route.residuals.append(mark)
	else:
		mark = route.residuals[route.next]
	route.next = (route.next + 1) % AFTER_LIMIT
	mark.position = Vector3(pos.x, -0.16, pos.y - chunks[0].position.z)
	mark.scale = Vector3.ONE * clampf(size * 1.38, 0.84, 1.65)
	mark.set_meta(&"born", stage_time)
	# Offset simultaneous hits without advancing any random generator.
	mark.material_override.set_shader_parameter(&"seconds", stage_time + route.next * 2.13)
	mark.material_override.set_shader_parameter(&"age", 0.0)
	mark.visible = true
