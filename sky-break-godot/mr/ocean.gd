extends RefCounted
## A single continuous sheet and one distant mesh (islands + atmosphere).
## The two eye cameras look at one simulation. They never advance the waves.

const DATA := preload("res://mr/ocean.res")
const WATER := preload("res://mr/coast_water.gdshader")
const SKY := preload("res://mr/ocean_horizon.gdshader")

static var _wind: ImageTexture
static var _capillary: ImageTexture
static var _littoral: ImageTexture
static var _cloud: ImageTexture


static func populate(root: Node3D, weather: ImageTexture) -> void:
	if not _wind:
		_wind = ImageTexture.create_from_image(DATA.wind)
		_capillary = ImageTexture.create_from_image(DATA.capillary)
		_littoral = ImageTexture.create_from_image(DATA.littoral)
		_cloud = ImageTexture.create_from_image(DATA.cloud)
	var sea := _piece(root, "BatchedWater", DATA.surface, WATER)
	sea.set_shader_parameter(&"weather", weather)
	sea.set_shader_parameter(&"wind", _wind)
	sea.set_shader_parameter(&"capillary", _capillary)
	sea.set_shader_parameter(&"littoral", _littoral)
	sea.set_shader_parameter(&"cloud", _cloud)
	root.set_meta(&"dawn_ocean", sea)
	var sky := _piece(root, "DistantCoast", DATA.horizon, SKY)
	sky.set_shader_parameter(&"weather", weather)
	sky.set_shader_parameter(&"cloud", _cloud)
	root.set_meta(&"dawn_sky", sky)


static func tick(root: Node3D, scroll: float, stage_time: float) -> void:
	# Camera travel stops in the arena. Waves and clouds continue until pause.
	var sea: ShaderMaterial = root.get_meta(&"dawn_ocean")
	sea.set_shader_parameter(&"scroll", scroll)
	sea.set_shader_parameter(&"sea_time", stage_time)
	root.get_meta(&"dawn_sky").set_shader_parameter(&"sea_time", stage_time)


static func _piece(root: Node3D, label: String, mesh: ArrayMesh, shader: Shader) -> ShaderMaterial:
	var surface := ShaderMaterial.new()
	surface.shader = shader
	var piece := MeshInstance3D.new()
	piece.name = label
	piece.mesh = mesh
	piece.material_override = surface
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.top_level = true
	piece.extra_cull_margin = 0.04
	root.add_child(piece)
	return surface
