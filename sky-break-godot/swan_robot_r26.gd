extends RefCounted
## R26 reversible rigid rig. Original GLB axes/attributes remain intact.
## All deltas rotate about measured mechanical pivots in source space.
const SCALE := 5.5
# Measured cyan chest strip: surface Z=.10037 at Y=.693; 0.00463 front clearance.
const CORE := Vector3(.0046, .693, .105)
const PIVOTS := {
	"robotHead": Vector3(0.0046,0.814,0.012),
	"robotTorso": Vector3(0.0046,0.637,0.012),
	"robotPelvis": Vector3(0.0046,0.61,0.012),
	"upperArmL": Vector3(-0.106,0.77,-0.014),
	"upperArmR": Vector3(0.118,0.77,0.005),
	"forearmL": Vector3(-0.139,0.674,-0.043),
	"forearmR": Vector3(0.149,0.674,-0.013),
	"thighL": Vector3(-0.047,0.589,0.012),
	"thighR": Vector3(0.055,0.589,0.025),
	"shinL": Vector3(-0.097,0.375,-0.012),
	"shinR": Vector3(0.104,0.375,0.016),
	"robotBackpack": Vector3(0.006,0.74,-0.061),
	"backFinL": Vector3(-0.095,0.747,-0.077),
	"backFinR": Vector3(0.108,0.747,-0.058),
}
const PARENTS := {
	"robotHead": "robotTorso",
	"robotTorso": "",
	"robotPelvis": "robotTorso",
	"upperArmL": "robotTorso",
	"upperArmR": "robotTorso",
	"forearmL": "upperArmL",
	"forearmR": "upperArmR",
	"thighL": "robotPelvis",
	"thighR": "robotPelvis",
	"shinL": "thighL",
	"shinR": "thighR",
	"robotBackpack": "robotTorso",
	"backFinL": "robotBackpack",
	"backFinR": "robotBackpack",
}
# Parent-first order; no mirrored left mesh and no negative determinant.
const ORDER := ["robotTorso","robotHead","robotPelvis","robotBackpack","backFinL","backFinR","upperArmL","upperArmR","forearmL","forearmR","thighL","thighR","shinL","shinR"]

static func around(name: String, angles: Vector3) -> Transform3D:
	var b := Basis.from_euler(angles)
	var p: Vector3 = PIVOTS[name]
	return Transform3D(b,p-b*p)

static func source_to_part(u: float, time: float) -> Transform3D:
	var deploy := smoothstep(.10,.93,u)
	var size := lerpf(.045,1.0,deploy)*SCALE
	# Proper rotation: +Z source front -> +Y part front, +Y -> +Z, X -> -X.
	var b := Basis(Vector3(-1,0,0),Vector3(0,0,1),Vector3(0,1,0))*size
	var pivot := Vector3(.0046,.637,.012)
	var target := Vector3(0,lerpf(-.22,.52,deploy),lerpf(.04,.10,deploy))
	target.y += sin(time*1.65)*.012*smoothstep(.88,1.0,u)
	return Transform3D(b,target-b*pivot)

static func deltas(u: float, time: float, w:=0.0, r:=0.0, mode:=0) -> Dictionary:
	var out: Dictionary={}
	var unfolded := smoothstep(.16,.93,u)
	var ready := smoothstep(.88,1.0,u)
	for name in ORDER:
		var angles := Vector3.ZERO
		if name=="robotTorso": angles=Vector3(.07*w-.10*r, .026*sin(time*.9)*w,0)
		elif name=="robotHead": angles.y=sin(time*.62)*.025*ready
		elif name.begins_with("upperArm"):
			var left: bool=name.ends_with("L")
			var raise_arm: float=.55 if mode==0 else (.78 if mode==1 else (.86 if not left else .20))
			angles.x=lerpf(-.45,0.0,unfolded)-raise_arm*w+.17*r
			angles.z=(-1.0 if left else 1.0)*.08*(1.0-unfolded)
		elif name.begins_with("forearm"):
			var elbow: float=.49 if mode==0 else (.35 if mode==1 else (.54 if name.ends_with("R") else .12))
			angles.x=lerpf(-.55,0.0,unfolded)-elbow*w+.28*r
		elif name.begins_with("thigh"): angles.x=.20*(1.0-unfolded)
		elif name.begins_with("shin"): angles.x=.35*(1.0-unfolded)
		var parent: String=PARENTS[name]
		var parent_delta: Transform3D=out[parent] if not parent.is_empty() else Transform3D.IDENTITY
		out[name]=parent_delta*around(name,angles)
	return out

static func pose(root: Node3D, parts: Dictionary, u: float, time: float) -> void:
	var base:=source_to_part(u,time)
	var delta:=deltas(u,time)
	for name in ORDER: parts[name].transform=base*delta[name]
	root.set_meta("r26_swan_source_base",base)
	root.set_meta("r26_swan_neutral_delta",delta)
	root.set_meta("r26_swan_u",u)
	# Legacy aircraft shell still folds continuously behind the new body.
	# Hide no units or phases; telescope original hardpoints into the backpack.
	var stow:=smoothstep(.15,.93,u)
	for name in parts:
		if ORDER.has(name):continue
		var p: Node3D=parts[name]
		var target:=Transform3D(Basis.from_scale(Vector3.ONE*.035),Vector3(0,.02,.2))
		p.transform=p.transform.interpolate_with(target,stow)

static func attack(root: Node3D, parts: Dictionary, neutral: Dictionary, w: float, r: float, mode: int, time: float) -> Dictionary:
	var local:=neutral.duplicate()
	var base: Transform3D=root.get_meta("r26_swan_source_base")
	var u: float=root.get_meta("r26_swan_u",1.0)
	var delta:=deltas(u,time,w,r,mode)
	for name in ORDER:local[name]=base*delta[name]
	return local
