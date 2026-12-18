extends Node3D
## One bounded, purely cosmetic core rupture. No clocks feed back into combat.
## Three staggered fracture clusters replace an undifferentiated bigger flash.
const PIECES := 24
const LIFE := 1.25
var age := 0.0
var active := false
var reduced_flash := false
var actor: Node3D
var carrier: Node3D
var presentation: Node3D
var pieces: Array[MeshInstance3D] = []
var _airspace := Transform3D.IDENTITY

func begin(boss: Node3D, reduce_flash: bool=false) -> void:
	clear()
	if not is_instance_valid(boss) or boss.get_node_or_null("robotTorso")==null:return
	actor=boss;reduced_flash=reduce_flash;active=true;age=0.0
	carrier=Node3D.new();add_child(carrier)
	presentation=Node3D.new();carrier.add_child(presentation)
	var mesh:=PrismMesh.new()
	mesh.size=Vector3(.075,.035,.22)
	for i in range(PIECES):
		var piece:=MeshInstance3D.new()
		piece.mesh=mesh
		piece.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material:=StandardMaterial3D.new()
		material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color=Color("6bdbf3") if i%3 else Color("ffd16c")
		piece.material_override=material
		presentation.add_child(piece);pieces.append(piece)
	_pose()

func tick(dt: float) -> void:
	if not active:return
	age+=maxf(dt,0.0)
	if age>=LIFE:clear();return
	_pose()

func _pose() -> void:
	# Follow the actual chest, not the Boss origin or screen center. This anchor
	# stays valid after RobotCore.close; target() would reject a dead actor.
	if is_instance_valid(actor):
		var torso: Node3D=actor.get_node_or_null("robotTorso")
		if is_instance_valid(torso):carrier.global_position=torso.to_global(preload("res://campaign_robots.gd").core_local_anchor(actor))
	for i in range(pieces.size()):
		var piece: MeshInstance3D=pieces[i]
		var cluster: int=i/8
		var t: float=age-float(cluster)*.15
		piece.visible=t>=0.0 and t<.88
		if not piece.visible:continue
		var angle: float=float(i%8)*TAU/8.0+float(cluster)*.24
		# Brief contraction makes the chest fracture legible before fragments fly.
		var travel: float=.27*(1.0-smoothstep(0.0,.11,t))+maxf(0.0,t-.11)*(1.4+float(cluster)*.35)
		piece.position=Vector3(cos(angle)*travel,.03+sin(t*PI)*.17,sin(angle)*travel)
		piece.rotation=Vector3(.3*sin(angle),-angle+t*2.4,.25*cos(angle))
		piece.scale=Vector3.ONE*(1.0-smoothstep(.50,.88,t))
		piece.material_override.albedo_color.a=(.48 if reduced_flash else .85)*(1.0-smoothstep(.35,.88,t))
	_map()

func set_airspace_transform(value: Transform3D) -> void:
	_airspace=value
	if active:_map()

func _map() -> void:
	var frame: Transform3D=carrier.global_transform
	presentation.transform=frame.affine_inverse()*_airspace*frame

func clear() -> void:
	active=false;actor=null;pieces.clear()
	if is_instance_valid(carrier):
		remove_child(carrier);carrier.free()
	carrier=null;presentation=null
