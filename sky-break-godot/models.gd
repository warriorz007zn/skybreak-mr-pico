extends RefCounted
## Sculpted, material-batched military miniatures with physical boss transformations.
## Usage: add_child(preload("res://models.gd").create("f16"))
## Aircraft face -Z, dorsal side +Y. All geometry is cached and shared safely.

const RobotFrames = preload("res://campaign_robots.gd")
const HoverModels = preload("res://hover_models.gd")
static var _imported_scene_cache: Dictionary = {}
static var _imported_boss_meshes: Dictionary = {}

static func create(kind: String) -> Node3D:
	var key := kind.to_lower().replace("-", "").replace("_", "").replace(" ", "")
	if key in ["ah1z","ka52"]: return HoverModels.create(key)
	match key:
		"player", "fighter", "f16": key = "f16"
		"enemy", "interceptor", "scout", "mig", "mig29": key = "mig29"
		"attacker", "gunship", "bomber", "su25": key = "su25"
		"mirage", "mirage2000": key = "mirage2000"
		"f14": key = "f14"
		"a10": key = "a10"
		"boss", "tu160": key = "tu160"
		"tank", "t72": key = "t72"
		"sam", "launcher", "s300": key = "s300"
		_: key = "mig29"
	if key == "tu160":
		return _create_boss()
	return _imported_model(key)

static func _imported_model(kind: String) -> Node3D:
	var path := "res://assets/models/"+kind+".glb"
	if not ResourceLoader.exists(path): return null
	if not _imported_scene_cache.has(kind):
		_imported_scene_cache[kind]=load(path)
	var scene: PackedScene=_imported_scene_cache[kind]
	var root: Node3D=scene.instantiate()
	root.name=kind.to_upper()
	root.set_meta("model_kind",kind)
	root.set_meta("asset_pipeline","Blender / glTF 2.0")
	return root

static func _collect_boss_imports(node: Node) -> void:
	if node is MeshInstance3D and String(node.name) not in ["torso","head","pelvis","upper_arm","forearm","thigh","shin"]:
		_imported_boss_meshes[str(node.name)]=node.mesh
	for child in node.get_children(): _collect_boss_imports(child)

static func _load_boss_imports() -> void:
	if not _imported_boss_meshes.is_empty(): return
	var path := "res://assets/models/boss_parts.glb"
	if not ResourceLoader.exists(path): return
	var scene: PackedScene=load(path)
	var root:=scene.instantiate()
	_collect_boss_imports(root)
	root.free()

static func _boss_part(name: String, part: String) -> MeshInstance3D:
	_load_boss_imports()
	assert(_imported_boss_meshes.has(part))
	var imported := MeshInstance3D.new()
	imported.name=name
	imported.mesh=_imported_boss_meshes[part]
	imported.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	imported.set_meta("asset_pipeline","Blender / glTF 2.0")
	return imported

static func _create_boss() -> Node3D:
	var root := Node3D.new()
	root.name = "TU160"
	root.set_meta("model_kind", "tu160")
	root.add_child(_boss_part("Airframe", "body"))
	root.add_child(_boss_part("noseShell", "nose"))
	root.add_child(_boss_part("tailShell", "tail"))
	for suffix in ["L", "R"]:
		root.add_child(_boss_part("wing"+suffix, "wing"))
		root.add_child(_boss_part("missilePod"+suffix, "pod"))
		root.add_child(_boss_part("attackFin"+suffix, "fin"))
		root.add_child(_boss_part("orbitDrone"+suffix, "drone"))
	root.add_child(_boss_part("coreTurret", "turret"))
	RobotFrames.attach(root,"tu160")
	set_boss_form(root, 0.0, 0.0)
	return root

static func animate_actor(root: Node3D, time: float) -> void:
	var kind: String=str(root.get_meta("model_kind",""))
	if kind in ["ah1z","ka52"]: HoverModels.animate(root,time)

static func set_boss_form(root: Node3D, stage: float, time: float) -> void:
	## Continuous 0..2; fully deterministic, reversible, no accumulated transforms.
	## All 23 meshes remain resident and visible: compact hardware is stowed
	## beneath the airframe, then slides/hinges out. No visibility threshold,
	## root replacement, transparent crossfade or zero-scale teleport is used.
	## 0: swept White Swan; 1: expanded missile airframe; 2: humanoid war machine.
	## Airplanes face -Z. Robot part-space crown is +Z and feet -Z; a shared
	## pelvis-centered tilt raises the crown and faces the chest toward the player.
	if not is_instance_valid(root) or not root.has_node("wingL"):
		return
	stage = clampf(stage,0.0,2.0) if is_finite(stage) else 0.0
	time = fmod(time,TAU*100.0) if is_finite(time) else 0.0
	var first := smoothstep(0.0,1.0,clampf(stage,0.0,1.0))
	var unfold := clampf(stage-1.0,0.0,1.0)
	var last := smoothstep(0.0,1.0,unfold)
	var shell := smoothstep(.0,.62,unfold)
	var chest := smoothstep(.12,.72,unfold)
	var limbs := smoothstep(.18,.92,unfold)
	var head := smoothstep(.48,.90,unfold)
	var awake := smoothstep(.86,1.0,unfold)
	var breathe := sin(time*1.65)*.018*awake
	var body: Node3D = root.get_node("Airframe")
	body.transform = Transform3D(Basis.from_euler(Vector3(.12*shell,0,0)),Vector3(0,-.18*shell,.20*shell))
	var nose: Node3D = root.get_node("noseShell")
	nose.transform = Transform3D(Basis.from_euler(Vector3(-2.26*shell,0,0)),Vector3(0,-.08*shell,lerpf(-.88,-.39,shell)))
	var tail: Node3D = root.get_node("tailShell")
	tail.transform = Transform3D(Basis.from_euler(Vector3(1.45*shell,0,0)),Vector3(0,-.20*shell,lerpf(.76,.90,shell)))
	var torso: Node3D = root.get_node("robotTorso")
	torso.position = Vector3(0,lerpf(-.23,.80,chest)+breathe,lerpf(.08,.38,chest))
	torso.rotation = Vector3(lerpf(-.25,0.0,chest),0,0)
	torso.scale = Vector3.ONE*lerpf(.30,1.0,chest)
	torso.visible = true
	var robot_head: Node3D = root.get_node("robotHead")
	robot_head.position = Vector3(0,lerpf(-.20,1.10,head)+breathe,lerpf(.30,1.48,head))
	robot_head.rotation = Vector3(lerpf(-1.25,-.04,head),sin(time*.62)*.045*awake,0)
	robot_head.scale = Vector3.ONE*lerpf(.22,1.0,head)
	robot_head.visible = true
	var pelvis: Node3D = root.get_node("robotPelvis")
	pelvis.position = Vector3(0,lerpf(-.19,.63,limbs),lerpf(.16,-.53,limbs))
	pelvis.rotation = Vector3.ZERO
	pelvis.scale = Vector3.ONE*lerpf(.26,1.0,limbs)
	pelvis.visible = true
	for side in [-1.0, 1.0]:
		var suffix := "L" if side < 0.0 else "R"
		var wing: Node3D = root.get_node("wing"+suffix)
		wing.position = Vector3(side*lerpf(.52,.99,last),lerpf(.055,.47,last)+breathe*.5,lerpf(-.38,.59,last))
		wing.scale = Vector3(side,1,1)*lerpf(1.0,.92,last)
		wing.rotation = Vector3(-.23*last,side*lerpf(deg_to_rad(-34.0+24.0*first),-.34,last),side*lerpf(deg_to_rad(-3.0*first),-.21,last))
		var upper: Node3D = root.get_node("upperArm"+suffix)
		upper.position = Vector3(side*lerpf(.37,1.12,limbs),lerpf(-.19,.82,limbs)+breathe,lerpf(.05,.92,limbs))
		var shoulder_rotation := Vector3(lerpf(-.35,-.035,limbs),side*lerpf(2.85,-.36,limbs),side*.045*awake)
		upper.rotation = shoulder_rotation
		upper.scale = Vector3.ONE*lerpf(.27,1.0,limbs)
		upper.visible = true
		var forearm: Node3D = root.get_node("forearm"+suffix)
		# A real shoulder/elbow chain: endpoint attachment is calculated from the
		# upper-arm basis, so neither forearm can detach while rotating/unfolding.
		var elbow_rotation := Vector3(lerpf(-1.6,.27,limbs),side*lerpf(2.6,.19,limbs),0)
		var elbow := Transform3D(Basis.from_euler(elbow_rotation),Vector3(0,0,-.89))
		forearm.transform = upper.transform*elbow
		forearm.visible = upper.visible
		var thigh: Node3D = root.get_node("thigh"+suffix)
		thigh.position = Vector3(side*lerpf(.22,.57,limbs),lerpf(-.20,.57,limbs),lerpf(.34,-.75,limbs))
		thigh.rotation = Vector3(lerpf(1.80,-.055,limbs),-side*.15*limbs,0)
		thigh.scale = Vector3.ONE*lerpf(.24,1.0,limbs)
		thigh.visible = true
		var shin: Node3D = root.get_node("shin"+suffix)
		var knee := Transform3D(Basis.from_euler(Vector3(lerpf(-2.72,.14,limbs),-side*.025*limbs,0)),Vector3(0,0,-.87))
		shin.transform = thigh.transform*knee
		shin.visible = thigh.visible
		var pod: Node3D = root.get_node("missilePod"+suffix)
		var stowed_rotation := Vector3(-first*.24,side*.04,side*(-.40+.45*first))
		var old_pod := Transform3D(Basis.from_euler(stowed_rotation).scaled(Vector3.ONE*lerpf(.54,1.0,first)),Vector3(side*lerpf(.48,1.30,first),lerpf(-.16,.065,first),lerpf(.11,-.39,first)))
		var armed_pod := forearm.transform*Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*.83),Vector3(side*.32,-.03,-.29))
		# A moving target can cross the quaternion shortest-arc boundary. Blending
		# the two whole transforms made these pods flip by ~180 degrees in one
		# frame. Compose the authored, continuous shoulder/elbow rotations instead.
		# At lock-in this equals the real forearm mount exactly, in either direction.
		var pod_rotation := Quaternion.from_euler(shoulder_rotation*limbs)*Quaternion.from_euler(elbow_rotation*limbs)*Quaternion.from_euler(stowed_rotation*(1.0-limbs))
		var pod_scale := lerpf(lerpf(.54,1.0,first),upper.scale.x*.83,limbs)
		pod.transform = Transform3D(Basis(pod_rotation).scaled(Vector3.ONE*pod_scale),old_pod.origin.lerp(armed_pod.origin,limbs))
		var fin: Node3D = root.get_node("attackFin"+suffix)
		fin.position = Vector3(side*lerpf(.28,.58,limbs),.15+.48*limbs,lerpf(.59,-.52,limbs))
		fin.scale = Vector3(side,1,1)*lerpf(.025,.45,limbs)
		fin.rotation = Vector3(0,side*lerpf(-.95,-.24,limbs),side*lerpf(-.95,.08,limbs))
		fin.visible = true
		var drone: Node3D = root.get_node("orbitDrone"+suffix)
		drone.position = Vector3(side*lerpf(.50,2.73,last),lerpf(.06,.36,last),lerpf(.62,1.56,last))
		drone.rotation = Vector3(-.08*last,side*-.12*last,side*-.15*last)
		drone.scale = Vector3.ONE*lerpf(.03,.64,last)
		drone.visible = true
	var turret: Node3D = root.get_node("coreTurret")
	turret.position = Vector3(0,lerpf(-.13,1.31,chest)+breathe,lerpf(-.16,.39,chest))
	turret.scale = Vector3.ONE*lerpf(.16,1.0,chest)
	turret.rotation = Vector3.ZERO
	turret.visible = true
	RobotFrames.pose(root,stage,time)

static func set_attack_pose(root: Node3D, windup: float, recoil: float, mode: int, time: float) -> void:
	RobotFrames.attack(root,windup,recoil,mode,time)
