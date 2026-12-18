extends Node3D
## A single tapered light volume at the hero's actual exhaust. Local +Z
## follows bank, pitch and roll, including the hand-off from the hangar.
const OPTICS := preload("res://mr/jet_plume.gdshader")
var light := ShaderMaterial.new()


func _init(label: String, extent: float) -> void:
	name = label
	position = Vector3(0, -.005, .788)
	var sleeve := CylinderMesh.new()
	sleeve.bottom_radius = .059
	sleeve.top_radius = .003
	sleeve.height = extent
	sleeve.radial_segments = 16
	sleeve.rings = 10
	sleeve.cap_top = false
	sleeve.cap_bottom = false
	light.shader = OPTICS
	light.render_priority = 22
	var mesh := MeshInstance3D.new()
	mesh.mesh = sleeve
	mesh.material_override = light
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.rotation.x = PI * .5
	mesh.position.z = extent * .5
	add_child(mesh)
	visible = false


func ignite(clock: float, power: float, launch := false) -> void:
	var scale_z := lerpf(.14, 1.85, power) if launch else lerpf(.47, 1.75, power)
	scale_z *= 1.0 + sin(clock * 44.0) * .055 + sin(clock * 19.0) * .033
	var diameter := lerpf(.42 if launch else .89, 1.0, power)
	scale = Vector3(diameter, diameter, scale_z)
	light.set_shader_parameter(&"cycle", fposmod(clock * 7., TAU))
	light.set_shader_parameter(&"power", power)
