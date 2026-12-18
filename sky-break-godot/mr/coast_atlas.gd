extends Resource
## One opaque, indexed mesh per district.
@export var land: Dictionary
@export var shadows: Dictionary  # ground-contact and penumbra maps
@export var weather: Image
@export var materials: Image  # tileable albedo, erosion and normal slopes


func mesh_key(index: int, district: int) -> int:
	# An alternate dressing includes its own real lightmap and shoreline.
	if land.has(index + 100):
		return index + 100
	return district if index < 10 else index
