extends RefCounted
## Stage 1 only. Baked districts share one material and one mesh per variant.
## A single stationary sea meets the sky in the shoulder camera. Its chart
## scrolls at exactly the same speed as the original route, even during pauses.

const ATLAS := preload("res://mr/coast_atlas.res")
const Ocean := preload("res://mr/ocean.gd")
const LAND := preload("res://mr/coast_land.gdshader")
static var _weather: ImageTexture
static var _materials: ImageTexture
static var _shadows := {}


static func weather_texture() -> ImageTexture:
	if not _weather:
		_weather = ImageTexture.create_from_image(ATLAS.weather)
	return _weather


static func surface_texture() -> ImageTexture:
	if not _materials:
		_materials = ImageTexture.create_from_image(ATLAS.materials)
	return _materials


static func populate(root: Node3D, index: int, district: int, districts: Dictionary) -> void:
	var key := ATLAS.mesh_key(index, district)
	if ATLAS.land.has(key):
		if not districts.has(key):
			var surface := ShaderMaterial.new()
			surface.shader = LAND
			surface.set_shader_parameter(&"weather", weather_texture())
			if not _shadows.has(key):
				_shadows[key] = ImageTexture.create_from_image(ATLAS.shadows[key])
			surface.set_shader_parameter(&"ground_shadow", _shadows[key])
			surface.set_shader_parameter(&"materials", surface_texture())
			surface.set_shader_parameter(&"runway", district <= 3)
			districts[key] = surface
		_piece(root, "BatchedArchitecture", ATLAS.land[key], districts[key])
		root.set_meta(&"dawn_land", districts[key])
	if index == 0:
		Ocean.populate(root, weather_texture())


static func _piece(root: Node3D, label: String, mesh: Mesh, surface: ShaderMaterial) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = label
	piece.mesh = mesh
	piece.material_override = surface
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(piece)
	return piece
