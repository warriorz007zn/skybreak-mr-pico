extends RefCounted
## Nodes stay resident. Pose is absolute and attack is layered from its saved base.
static var _meshes: Dictionary = {}
const SwanR26 = preload("res://swan_robot_r26.gd")
const PARTS := {"robotTorso":"torso", "robotHead":"head", "robotPelvis":"pelvis", "upperArmL":"upper_arm", "upperArmR":"upper_arm", "forearmL":"forearm", "forearmR":"forearm", "thighL":"thigh", "thighR":"thigh", "shinL":"shin", "shinR":"shin", "robotBackpack":"backpack", "backFinL":"back_fin", "backFinR":"back_fin"}

static func _collect(node: Node, out: Dictionary) -> void:
	if node is MeshInstance3D: out[String(node.name)]=node.mesh
	for child in node.get_children(): _collect(child,out)

static func attach(root: Node3D, kind: String) -> void:
	if not _meshes.has(kind):
		var scene: PackedScene=load("res://assets/models/white_swan_robot_r26.glb")
		if scene==null:
			push_error("Missing imported campaign robot asset: "+kind)
			return
		var source: Node3D=scene.instantiate()
		var loaded: Dictionary={}
		_collect(source,loaded)
		_meshes[kind]=loaded
		source.free()
	var nodes: Dictionary={}
	for vehicle in root.find_children("*","MeshInstance3D",true,false): nodes[String(vehicle.name)]=vehicle
	for name in PARTS:
		var part: MeshInstance3D=nodes.get(name) as MeshInstance3D
		if part==null:
			part=MeshInstance3D.new()
			part.name=name
			root.add_child(part)
		part.mesh=_meshes[kind][name]
		part.set_meta("asset_pipeline","User GLB / R26 lossless rigid partition")
		nodes[name]=part
	root.set_meta("campaign_robot_parts",nodes)
	root.set_meta("robot_asset","res://assets/models/white_swan_robot_r26.glb")
	root.set_meta("robot_reference_version",26)

static func _tf(p: Vector3, r:=Vector3.ZERO, size:=1.0) -> Transform3D:
	return Transform3D(Basis.from_euler(r).scaled(Vector3.ONE*size),p)

static func _move(parts: Dictionary, name: String, target: Transform3D, weight: float) -> void:
	if not parts.has(name): return
	var node: Node3D=parts[name]
	node.transform=node.transform.interpolate_with(target,weight)

static func _mounted(node: Node3D, local: Transform3D, final_basis: Basis) -> Transform3D:
	# A fixed final orientation avoids quaternion sign crossings during unfolding.
	return Transform3D(final_basis*local.basis,node.transform*local.origin)

static func _upper_basis(side: float) -> Basis:
	return Basis.from_euler(Vector3(-.03,-side*.15,side*.015))
static func _forearm_basis(side: float) -> Basis:
	return _upper_basis(side)*Basis.from_euler(Vector3(.12,side*.055,0))

static func shared_transform(weight: float) -> Transform3D:
	var pivot:=Vector3(0,.60,-.35)
	var rotation:=Basis(Vector3.RIGHT,deg_to_rad(-83.0)*weight)
	var lift:=Vector3(0,.45*weight,0)
	return Transform3D(rotation,pivot-rotation*pivot+lift)

static func pose(root: Node3D, form: float, time: float) -> void:
	if not root.has_meta("campaign_robot_parts"): return
	var parts: Dictionary=root.get_meta("campaign_robot_parts")
	var u:=clampf(form-1.0,0.0,1.0)
	var shell:=smoothstep(0.0,.64,u)
	var chest:=smoothstep(.10,.74,u)
	var limbs:=smoothstep(.16,.93,u)
	var ready:=smoothstep(.88,1.0,u)
	var tilt:=smoothstep(.16,1.0,u)
	var breath:=sin(time*1.65)*.012*ready
	for side in [-1.0,1.0]:
		var suffix: String="L" if side<0 else "R"
		var upper: Node3D=parts["upperArm"+suffix]
		upper.transform=_tf(Vector3(side*lerpf(.31,.95,limbs),lerpf(-.23,.66,limbs)+breath,lerpf(.02,1.07,limbs)),Vector3(lerpf(-.32,-.03,limbs),side*lerpf(2.75,-.15,limbs),side*.015*ready),lerpf(.20,1.0,limbs))
		upper.basis=upper.basis.scaled_local(Vector3(1,1,lerpf(1.0,1.06,limbs)))
		if side<0:upper.basis=upper.basis.scaled_local(Vector3(-1,1,1))
		var forearm: Node3D=parts["forearm"+suffix]
		forearm.transform=upper.transform*_tf(Vector3(0,0,-.89),Vector3(lerpf(-1.50,.12,limbs),side*lerpf(2.5,.055,limbs),0))
		forearm.basis=forearm.basis.scaled_local(Vector3(1,1,lerpf(1.0,.90,limbs)))
	_swan_shells(parts,shell,limbs,u)
	SwanR26.pose(root,parts,u,time)
	var local: Dictionary={}
	for name in parts: local[name]=parts[name].transform
	root.set_meta("robot_pose_local",local)
	var shared:=shared_transform(tilt)
	root.set_meta("robot_shared_transform",shared)
	root.set_meta("robot_shared_base",shared)
	for name in parts: parts[name].transform=shared*local[name]
	root.set_meta("robot_view_tilt_degrees",83.0*tilt)
	root.set_meta("robot_posture_version",14)
	root.set_meta("boss_form",clampf(form,0.0,2.0))
	root.set_meta("robot_deployed",smoothstep(0.0,1.0,u))
	root.set_meta("attack_windup",0.0)
	root.set_meta("attack_recoil",0.0)
	align_core_plane(root)

static func _swan_shells(parts: Dictionary, shell: float, limbs: float, u: float) -> void:
	if u<=0.0:return
	_move(parts,"Airframe",_tf(Vector3(0,-.13,.38),Vector3(.11,0,0),.73),shell)
	_move(parts,"noseShell",_tf(Vector3(0,-.15,.11),Vector3(-1.70,0,0),.73),shell)
	_move(parts,"tailShell",_tf(Vector3(0,-.21,.38),Vector3(1.25,0,0),.72),shell)
	_move(parts,"coreTurret",_tf(Vector3(0,-.05,-.15),Vector3(PI,0,0),.56),shell)
	for side in [-1.0,1.0]:
		var suffix: String="L" if side<0 else "R"
		var wing: Node3D=parts["wing"+suffix]
		# Rigid aircraft wings fold into the long rear skirt, keeping their identity.
		var last:=smoothstep(0.0,1.0,u)
		var scale_x: float=side*lerpf(lerpf(1.0,.92,last),.52,shell)
		var old_rotation:=Vector3(-.23*last,side*lerpf(deg_to_rad(-10.0),-.34,last),side*lerpf(deg_to_rad(-3.0),-.21,last))
		wing.position=wing.position.lerp(Vector3(side*.13,-.28,.37),shell)
		wing.rotation=old_rotation.lerp(Vector3(-.04,side*1.55,side*.03),shell)
		wing.scale=Vector3(scale_x,absf(scale_x),absf(scale_x))
		var forearm: Node3D=parts["forearm"+suffix]
		_move(parts,"missilePod"+suffix,_mounted(forearm,_tf(Vector3(side*.24,-.20,-.18),Vector3(0,side*.08,0),.42),_forearm_basis(side)),limbs)
		_move(parts,"orbitDrone"+suffix,_tf(Vector3(side*.40,-.22,-.56),Vector3(-.08,side*.04,0),.28),shell)
		var fin: Node3D=parts["attackFin"+suffix]
		fin.position=fin.position.lerp(Vector3(side*.66,.33,-.66),limbs)
		var old_fin_rotation:=Vector3(0,side*lerpf(-.95,-.24,limbs),side*lerpf(-.95,.08,limbs))
		fin.rotation=old_fin_rotation.lerp(Vector3(0,side*-.18,side*.05),limbs)
		fin.scale=Vector3(side,1,1)*lerpf(.025,.31,limbs)

static func attack(root: Node3D, windup: float, recoil: float, mode: int, time: float) -> void:
	if not is_instance_valid(root) or not root.has_meta("robot_pose_local"): return
	var parts: Dictionary=root.get_meta("campaign_robot_parts")
	var neutral: Dictionary=root.get_meta("robot_pose_local")
	var local: Dictionary=neutral.duplicate()
	var shared: Transform3D=root.get_meta("robot_shared_base",root.get_meta("robot_shared_transform"))
	root.set_meta("robot_shared_transform",shared)
	var phase:=smoothstep(1.65,2.0,float(root.get_meta("boss_form",0.0)))
	var w:=clampf(windup,0.0,1.0)*phase if is_finite(windup) else 0.0
	var r:=clampf(recoil,0.0,1.0)*phase if is_finite(recoil) else 0.0
	time=fmod(time,TAU*100.0) if is_finite(time) else 0.0
	local=SwanR26.attack(root,parts,neutral,w,r,mode,time)
	for name in parts:parts[name].transform=shared*local[name]
	root.set_meta("attack_windup",w)
	root.set_meta("attack_recoil",r)
	root.set_meta("attack_pose_mode",mode)
	align_core_plane(root)

static func core_local_anchor(_root: Node3D) -> Vector3:
	return SwanR26.CORE

static func align_core_plane(root: Node3D) -> void:
	if not root.has_meta("robot_core_plane_y") or not root.has_meta("campaign_robot_parts"):return
	var weight: float=smoothstep(1.0,2.0,float(root.get_meta("boss_form",0.0)))
	if weight<=0.0:return
	var parts: Dictionary=root.get_meta("campaign_robot_parts")
	var torso: Node3D=parts.get("robotTorso")
	if torso==null:return
	var basis: Basis=root.global_basis if root.is_inside_tree() else root.basis
	var actor_transform: Transform3D=root.global_transform if root.is_inside_tree() else root.transform
	var anchor: Vector3=actor_transform*(torso.transform*core_local_anchor(root))
	var correction: Vector3=basis.inverse()*Vector3(0,(float(root.get_meta("robot_core_plane_y"))-anchor.y)*weight,0)
	for part in parts.values():part.position+=correction
	var shared: Transform3D=root.get_meta("robot_shared_transform")
	shared.origin+=correction
	root.set_meta("robot_shared_transform",shared)
