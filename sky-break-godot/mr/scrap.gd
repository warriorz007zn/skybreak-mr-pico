extends RefCounted
## A sheared rib, a folded panel and a short piece of trim. A real fold
## catches the key light on rotation. No extra effect nodes or random calls.

static var _sheets: Array[ArrayMesh] = []
static var _finishes: Array[StandardMaterial3D] = []


static func _prepare() -> void:
	for i in 3:
		var sheet := SurfaceTool.new()
		sheet.begin(Mesh.PRIMITIVE_TRIANGLES)
		var bend: float = [.26, -.38, .18][i]
		var points := PackedVector3Array([
			Vector3(-.46, -.04, -.42), Vector3(-.48, .03, .32),
			Vector3(.17, -.02, -.53), Vector3(.19, .08, .46),
			Vector3(.42, bend, -.27), Vector3(.49, bend, .28)
		])
		for face in [[0, 2, 1], [1, 2, 3], [2, 4, 3], [3, 4, 5]]:
			for index: int in face:
				sheet.set_color(Color("565c62") if index < 2 else (Color("b38062") if index == 4 else Color("272d36")))
				sheet.add_vertex(points[index])
		sheet.generate_normals()
		_sheets.append(sheet.commit())
	for i in 5:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.metallic = .62
		mat.roughness = .4
		mat.emission_enabled = true
		mat.emission = Color("fb692c")
		mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		mat.emission_energy_multiplier = 1.6 * float(i * i) / 16.
		_finishes.append(mat)


static func shape(node: MeshInstance3D, index: int, scale: float) -> void:
	if _sheets.is_empty(): _prepare()
	var variant := index % 3
	node.mesh = _sheets[variant]
	node.material_override = _finishes.back()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.rotation = Vector3(.4 + variant, index * 2.4, .76 * index)
	node.scale = [Vector3(.055,.048,.22), Vector3(.128,.074,.14), Vector3(.065,.037,.134)][variant] * scale


static func cool(node: MeshInstance3D, life: float, dt: float) -> void:
	var mat := _finishes[clampi(roundi((life - .6) * 8.), 0, 4)]
	if node.material_override != mat: node.material_override = mat
	if life < .25: node.scale *= maxf(.05, life / maxf(life + dt, .001))
