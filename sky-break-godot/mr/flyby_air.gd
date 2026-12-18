extends RefCounted
## Reuse the level's light, open sea, moving cloud field and actual headlands.
## The victory camera and aircraft keep their original coordinate system.

const Ocean := preload("res://mr/ocean.gd")
const Coast := preload("res://mr/coast.gd")
const Air := preload("res://mr/ambient.gd")
const Exhaust := preload("res://mr/jet_plume.gd")
const REFLECTIONS := preload("res://mr/dawn_reflection.gdshader")
const TRAILS := preload("res://mr/flyby_air.gdshader")
var _sea: Node3D
var _mist: ShaderMaterial
var _plume: Exhaust


func dawn(world: Node3D, env: Environment) -> void:
	_sea = Node3D.new()
	_sea.name = "DepartureCoast"
	world.add_child(_sea)
	Ocean.populate(_sea, Coast.weather_texture())
	_sea.get_node("BatchedWater").position.y = -5.75
	var horizon := _sea.get_node("DistantCoast") as MeshInstance3D
	horizon.position.y = -5.75
	horizon.scale.y = 1.34
	var ocean: ShaderMaterial = _sea.get_meta(&"dawn_ocean")
	var lighting := ShaderMaterial.new()
	lighting.shader = REFLECTIONS
	lighting.set_shader_parameter(&"marine", ocean.get_shader_parameter(&"wind"))
	lighting.set_shader_parameter(&"cloud_field", ocean.get_shader_parameter(&"cloud"))
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky.sky_material = lighting
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_gusts(world)


func attach(aircraft: Node3D) -> void:
	_plume = Exhaust.new("FlybyAfterburner", .63)
	aircraft.add_child(_plume)
	_plume.visible = true


func pose(t: float) -> void:
	Ocean.tick(_sea, 320.0, t)
	_mist.set_shader_parameter(&"travel", 18.0 * t + 12.0 * t * t)
	_plume.ignite(t, .42 + .15 * smoothstep(.4, 1.28, t))


func _gusts(world: Node3D) -> void:
	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 2.0
	shell.radial_segments = 8
	shell.rings = 5
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = shell
	batch.instance_count = 24
	# Preserve the sparse side lanes and phases of the original speed marks.
	for i in 24:
		var side := -1.0 if i % 2 == 0 else 1.0
		var p := Vector3(side * (3.4 + i % 4 * 2.7), -2.0 + i % 7 * 1.7, 0.0)
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
		var diameter := .044 + .018 * (i % 3)
		if i % 4 in [1, 2]:
			diameter = .64 + .081 * (i % 5)
		var length := 2.3 + (i % 5) * .75
		batch.set_instance_custom_data(i, Color(diameter, length / 6.0, fposmod(i * 7.71, 70.0) / 70.0, 1.0))
	_mist = ShaderMaterial.new()
	_mist.shader = TRAILS
	_mist.set_shader_parameter(&"density_field", Air.density_field())
	var node := MultiMeshInstance3D.new()
	node.name = "Condensation"
	node.multimesh = batch
	node.custom_aabb = AABB(Vector3(-13, -3, -57), Vector3(26, 13, 84))
	node.material_override = _mist
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(node)
