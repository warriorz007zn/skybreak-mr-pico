extends Node3D
## A small flight stick in the room, separate from both game cameras.
## The hub is the pinch target. A peripheral pip guides an approaching hand.
## Vertex-lit geometry keeps the entire assembly to three opaque surfaces.

const SHAFT := 0.060
const GUNMETAL := Color("33465f")
const STEEL := Color("93abc0")
const DARK := Color("0b192a")
const INK := Color("14273b")
const WHITE := Color("f1feff")
const CYAN := Color("39deff")

var _lever: MeshInstance3D
var _pip: MeshInstance3D
var _grip_paint: StandardMaterial3D
var _pip_paint: StandardMaterial3D


class Builder:
	const SECTIONS := 36
	var st := SurfaceTool.new()

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func polar(radius: float, angle: float, z: float) -> Vector3:
		return Vector3(cos(angle) * radius, sin(angle) * radius, z)

	func vertex(p: Vector3, color: Color) -> void:
		st.set_color(color)
		st.add_vertex(p)

	# Revolve a profile around the grip axis. Bake soft key and rim lighting
	# into the facets instead of adding dynamic lights to the headset world.
	func band(r0: float, z0: float, r1: float, z1: float, color: Color, lit := true) -> void:
		for i in SECTIONS:
			var a := TAU * i / SECTIONS
			var b := TAU * (i + 1) / SECTIONS
			var paint := color
			if lit:
				var light := 0.68 + 0.22 * sin(a - 0.75) + 0.1 * sin(3.0 * a)
				paint = Color(color.r * light, color.g * light, color.b * light)
			var p := polar(r0, a, z0)
			var q := polar(r1, a, z1)
			var s := polar(r0, b, z0)
			var t := polar(r1, b, z1)
			if r0 > 0:
				vertex(p, paint)
				vertex(q, paint)
				vertex(s, paint)
			if r1 > 0:
				vertex(s, paint)
				vertex(q, paint)
				vertex(t, paint)

	func index_marks() -> void:
		for i in 16:
			var a := TAU * i / 16.0
			var cardinal := i % 4 == 0
			var half_width := 0.112 if cardinal else 0.037
			var color := Color("ffb33b") if i == 4 else CYAN if cardinal else STEEL
			vertex(polar(0.038, a + half_width, 0.001), color)
			vertex(polar(0.038, a - half_width, 0.001), color)
			vertex(polar(0.029 if cardinal else 0.034, a, 0.001), color)

	func build(label: String, parent: Node3D) -> MeshInstance3D:
		var painted := StandardMaterial3D.new()
		painted.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		painted.vertex_color_use_as_albedo = true
		painted.vertex_color_is_srgb = true
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
		var part := MeshInstance3D.new()
		part.name = label
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		st.index()
		part.mesh = st.commit()
		part.material_override = painted
		parent.add_child(part)
		return part


func _ready() -> void:
	name = "FlightStick"
	var base := Builder.new()
	base.band(0, -0.016, 0.042, -0.016, DARK, false)
	base.band(0.042, -0.016, 0.047, -0.011, GUNMETAL)
	base.band(0.047, -0.011, 0.047, -0.005, INK)
	base.band(0.047, -0.005, 0.043, 0, STEEL)
	base.band(0.043, 0, 0.040, 0, CYAN, false)
	base.band(0.040, 0, 0.026, 0, DARK, false)
	base.index_marks()
	base.band(0.026, 0, 0.022, 0.004, STEEL)
	base.band(0.022, 0.004, 0.015, 0.006, GUNMETAL)
	base.band(0.015, 0.006, 0, 0.009, INK)
	base.build("Gimbal", self).position.z = -SHAFT

	var stick := Builder.new()
	stick.band(0.010, 0, 0.006, 0.035, STEEL)
	stick.band(0.006, 0.035, 0.011, 0.041, CYAN, false)
	stick.band(0.011, 0.041, 0.019, 0.047, GUNMETAL)
	stick.band(0.019, 0.047, 0.022, 0.058, INK)
	stick.band(0.022, 0.058, 0.021, 0.061, WHITE, false)
	stick.band(0.021, 0.061, 0.017, 0.065, STEEL)
	stick.band(0.017, 0.065, 0.013, 0.066, DARK)
	stick.band(0.013, 0.066, 0.011, 0.066, WHITE, false)
	stick.band(0.011, 0.066, 0.006, 0.065, INK)
	stick.band(0.006, 0.065, 0, 0.065, WHITE, false)
	_lever = stick.build("Grip", self)
	_lever.position.z = -SHAFT
	_grip_paint = _lever.material_override as StandardMaterial3D

	var pip := Builder.new()
	pip.band(0.006, 0, 0.004, 0, DARK, false)
	pip.band(0.004, 0, 0, 0.001, WHITE, false)
	_pip = pip.build("Hand", self)
	_pip_paint = _pip.material_override as StandardMaterial3D


func display(frame: Transform3D, tilt: Vector2, near_grip: bool, held: bool, aim: Vector3) -> void:
	global_transform = frame
	show()
	var shaft := Vector3(tilt.x * 0.55, -tilt.y * 0.55, 1.0).normalized()
	_lever.quaternion = Quaternion(Vector3.BACK, shaft)
	_grip_paint.albedo_color = Color("ffad38") if held else Color("65ff9d") if near_grip else CYAN
	_pip.visible = not held and aim.is_finite()
	if _pip.visible:
		var guidance := Vector2(aim.x, aim.y).limit_length(0.045)
		_pip.position = Vector3(guidance.x, guidance.y, 0.008)
		_pip_paint.albedo_color = Color("86ffd5") if near_grip else Color("ffac48")
