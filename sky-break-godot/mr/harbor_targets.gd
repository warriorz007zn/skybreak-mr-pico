extends Resource
## One immutable opaque surface per model, with one shared finish for both.

@export var models: Dictionary
@export var pigment: Image
@export var orm: Image
@export var relief: Image


static func baked() -> Dictionary:
	# Preload when the stage scripts initialize, before the first bank appears.
	const PATH := "res://mr/harbor_targets.res"
	if not ResourceLoader.exists(PATH):
		return {}
	var data = load(PATH)
	var finish := ORMMaterial3D.new()
	finish.resource_name = "Quay enamel, galvanized bands and concrete"
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.albedo_texture = ImageTexture.create_from_image(data.pigment)
	finish.orm_texture = ImageTexture.create_from_image(data.orm)
	finish.ao_light_affect = 0.68
	finish.normal_enabled = true
	finish.normal_texture = ImageTexture.create_from_image(data.relief)
	finish.normal_scale = 0.74
	finish.texture_repeat = false
	for mesh: ArrayMesh in data.models.values():
		mesh.surface_set_material(0, finish)
	return data.models
