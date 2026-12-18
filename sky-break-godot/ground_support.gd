extends RefCounted
## One cached concrete emplacement mesh per project, attached only to land armor.
## Tall piles reach beneath sea level; ships keep their actual hulls and wakes.
const Batch=preload("res://scenery.gd").Batch
static var _mesh: ArrayMesh
static func attach(actor: Node3D, kind: String) -> void:
	if kind not in ["t72","s300"]: return
	if _mesh==null:
		var b=Batch.new()
		b.box(Vector3(0,-.105,0),Vector3(1.75,.18,3.10),Color("9baaad"))
		b.box(Vector3(0,-.018,0),Vector3(1.52,.02,2.91),Color("687e86"))
		for side in [-1,1]:
			b.box(Vector3(side*.82,-.002,0),Vector3(.075,.028,3.06),Color("c3cbc6"))
			for end in [-1,1]:
				b.box(Vector3(side*.68,-.46,end*1.18),Vector3(.25,.70,.31),Color("516772"))
				b.box(Vector3(side*.60,.004,end*1.40),Vector3(.26,.028,.10),Color("d8b968"))
		_mesh=b.finish(false)
	var platform:=MeshInstance3D.new();platform.name="GroundFoundation";platform.mesh=_mesh
	actor.add_child(platform);actor.set_meta("supported_land_unit",true)
