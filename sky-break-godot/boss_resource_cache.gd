extends RefCounted
## Move the existing lazy Boss resource/model preparation to stage setup.
## Use the exact production factory, never a simplified mesh or replacement rig.
## The temporary root never enters a SceneTree or CombatVisuals. Only existing
## immutable factory caches survive; every actual Boss is still a fresh instance.
const Models = preload("res://models.gd")
const KINDS := ["tu160"]
static var _prepared: Dictionary = {}

static func prepare(kind: String) -> bool:
	if kind not in KINDS or _prepared.has(kind):return false
	var model: Node3D=Models.create(kind)
	if model==null:return false
	model.free()
	_prepared[kind]=true
	return true
