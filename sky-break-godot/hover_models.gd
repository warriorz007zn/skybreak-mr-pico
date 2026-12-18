extends RefCounted
## Original Blender-authored AH-1Z and Ka-52. Nose -Z, dorsal +Y.
## create(kind) -> Node3D; animate(root, simulation_time) -> void.
## Three meshes / four opaque material surfaces per model; no particles.
## Rotors alone move: roots, fuselage positions, collision and muzzle anchors stay fixed.

static var _scene_cache: Dictionary = {}

static func create(kind: String) -> Node3D:
	var key := kind.to_lower().replace("-", "").replace("_", "").replace(" ", "")
	if key == "viper": key = "ah1z"
	if key == "alligator": key = "ka52"
	if key != "ah1z" and key != "ka52":
		push_error("Unknown hover model: " + kind)
		return null
	if not _scene_cache.has(key):
		var scene := load("res://assets/models/" + key + ".glb") as PackedScene
		if scene == null:
			push_error("Hover GLB is missing or not imported: " + key)
			return null
		_scene_cache[key] = scene
	var root := (_scene_cache[key] as PackedScene).instantiate() as Node3D
	root.name = key.to_upper()
	root.set_meta("model_kind", key)
	root.set_meta("asset_pipeline", "original_blender_glb")
	# Resolve two fixed rotor references once at creation, never in animate().
	var first_name := "MainRotor" if key == "ah1z" else "RotorUpper"
	var second_name := "TailRotor" if key == "ah1z" else "RotorLower"
	var first := root.find_child(first_name, true, false) as MeshInstance3D
	var second := root.find_child(second_name, true, false) as MeshInstance3D
	if first == null or second == null:
		push_error("Hover GLB has missing rotor pivots: " + key)
		root.free()
		return null
	first.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	second.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.set_meta("hover_rotor_a", first)
	root.set_meta("hover_rotor_b", second)
	root.set_meta("hover_rotor_a_base", first.transform)
	root.set_meta("hover_rotor_b_base", second.transform)
	root.set_meta("hover_coaxial", key == "ka52")
	animate(root, 0.0)
	return root

static func animate(root: Node3D, time: float) -> void:
	if root == null or not root.has_meta("hover_rotor_a"): return
	# Absolute time and base transforms guarantee repeatable pause/resume poses.
	var t := fmod(time, TAU * 100.0) if is_finite(time) else 0.0
	var a: Node3D = root.get_meta("hover_rotor_a")
	var b: Node3D = root.get_meta("hover_rotor_b")
	var a_base: Transform3D = root.get_meta("hover_rotor_a_base")
	var b_base: Transform3D = root.get_meta("hover_rotor_b_base")
	a.transform = Transform3D(a_base.basis * Basis(Vector3.UP, fposmod(t * 15.0, TAU)), a_base.origin)
	if root.get_meta("hover_coaxial", false):
		b.transform = Transform3D(b_base.basis * Basis(Vector3.UP, fposmod(-t * 15.0, TAU)), b_base.origin)
	else:
		b.transform = Transform3D(b_base.basis * Basis(Vector3.RIGHT, fposmod(t * 23.0, TAU)), b_base.origin)
