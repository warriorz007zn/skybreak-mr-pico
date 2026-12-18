extends Node3D
## Limit short-lived cosmetic draws in both eyes. All danger cues stay intact.
var high_detail := false
const LIFE := .46
const CORE_LIFE := .30
const Air := preload("res://mr/ambient.gd")
const BURST := preload("res://mr/ambient_burst.gdshader")
const HIT_COOLDOWN := .09
const LASER_FRINGE_PX := 26.0
var enabled := true:
	set(value):
		enabled=value
		visible=value
		if not value and ricochets!=null:ricochets.clear()
		if not value and is_instance_valid(core_defeat):core_defeat.clear()
var ricochets=preload("res://core_ricochet.gd").new()
var bursts: Array[Dictionary] = []
var cooldown := 0.0
var serial := 0
var _airspace_transform := Transform3D.IDENTITY
var core_defeat: Node3D
var boss_accents: Node3D
var _spark_mesh: SphereMesh
var _spark_material: StandardMaterial3D
var _flame_material: ShaderMaterial
var _burst_mesh: SphereMesh

func _ready() -> void:
	name="SelectedCombatAccents"
	_spark_mesh=SphereMesh.new()
	_spark_mesh.radius=.035;_spark_mesh.height=.20
	_spark_mesh.radial_segments=4;_spark_mesh.rings=2
	_spark_material=StandardMaterial3D.new()
	_spark_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_spark_material.albedo_color = Color("ffe192")
	var trail := GradientTexture2D.new()
	trail.width = 2
	trail.height = 12
	trail.fill_to = Vector2.DOWN
	trail.gradient = Gradient.new()
	trail.gradient.colors = PackedColorArray([Color("fff3c1"), Color("eb6c1800")])
	_spark_material.albedo_texture = trail
	# Twelve sides and eight latitude bands fully cover the shader's
	# visible radius, even between vertices at the equator.
	_burst_mesh = SphereMesh.new()
	_burst_mesh.radius = 1.0
	_burst_mesh.height = 2.0
	_burst_mesh.radial_segments = 12
	_burst_mesh.rings = 7
	_flame_material = ShaderMaterial.new()
	_flame_material.shader = BURST
	_flame_material.set_shader_parameter(&"density_field", Air.density_field())

func impact(pos: Vector2,height: float=1.0,airborne: bool=true) -> void:
	if not enabled:return
	if cooldown>0.0:return
	cooldown=HIT_COOLDOWN
	_add_burst(pos, height, .35, 5 if high_detail else 3, airborne, .63)

func explode(pos: Vector2,size: float,airborne: bool=true) -> void:
	if not enabled:return
	_add_burst(pos,1.0,clampf(size,.4,2.4),8 if high_detail else 4,airborne)

func _add_burst(pos: Vector2, height: float, size: float, count: int, airborne: bool, amplitude := 1.0) -> void:
	if _spark_mesh==null:_ready()
	while bursts.size() >= (6 if high_detail else 3):
		var oldest: Dictionary=bursts.pop_front()
		remove_child(oldest.node);oldest.node.queue_free()
	var root:=Node3D.new();root.name="ImpactSparks";root.set_meta("airspace_ground_fx",not airborne)
	root.position=Vector3(pos.x,height,pos.y);add_child(root)
	var presentation:=Node3D.new();presentation.name="BurstPresentation";root.add_child(presentation)
	var ball:=MeshInstance3D.new();ball.name="ImpactFireball"
	ball.mesh = _burst_mesh
	ball.material_override = _flame_material.duplicate()
	ball.material_override.set_shader_parameter(&"phase", fposmod(serial * 0.61803399, 1.0))
	ball.material_override.set_shader_parameter(&"amplitude", amplitude)
	ball.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.scale=Vector3.ONE*size*.9
	presentation.add_child(ball)
	var sparks: Array[MeshInstance3D]=[]
	serial+=1
	var spark_surface := _spark_material.duplicate() as StandardMaterial3D
	for j in range(count):
		var spark:=MeshInstance3D.new();spark.mesh=_spark_mesh
		spark.material_override=spark_surface
		spark.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		presentation.add_child(spark);sparks.append(spark)
	bursts.append({"node":root,"presentation":presentation,"sparks":sparks,"ball":ball,"age":0.0,"size":size})
	_map_burst(bursts.back())

func tick(dt: float) -> void:
	ricochets.tick(dt)
	if is_instance_valid(core_defeat):core_defeat.tick(dt)
	if is_instance_valid(boss_accents):boss_accents.tick(dt)
	cooldown=maxf(0.0,cooldown-maxf(dt,0.0))
	for i in range(bursts.size()-1,-1,-1):
		var burst: Dictionary=bursts[i]
		burst.age+=maxf(dt,0.0)
		var age: float=burst.age
		if age>LIFE:
			remove_child(burst.node);burst.node.queue_free();bursts.remove_at(i)
			continue
		burst.presentation.transform=Transform3D.IDENTITY
		var ball: MeshInstance3D=burst.ball
		ball.visible = age < CORE_LIFE
		if ball.visible:
			ball.scale = Vector3.ONE * burst.size * (.9 + age * 1.8)
			ball.material_override.set_shader_parameter(&"age", age / CORE_LIFE)
		var remaining := 1.0 - age / LIFE
		for j in range(burst.sparks.size()):
			var spark: MeshInstance3D = burst.sparks[j]
			var angle := j * 2.399963
			var speed: float = (2.0 + fmod(j * 1.77, 5.0)) * burst.size
			var launch := Vector3(cos(angle), .25 + fmod(j * .37, .7), sin(angle)) * speed
			# Keep the trajectory. Align each ember with its instantaneous velocity.
			var motion := launch - Vector3.UP * (6.0 * age)
			var along := Basis(Quaternion(Vector3.UP, motion.normalized()))
			var stretch := minf(.34 + speed * .16, 1.24)
			var size := Vector3(.34, stretch, .34) * maxf(remaining, .001)
			spark.transform = Transform3D(along.scaled_local(size), (launch - Vector3.UP * (3.0 * age)) * age)
		var glow := Color("ed5811").lerp(Color("ffe192"), remaining)
		glow.a = remaining * (.40 + .60 * smoothstep(.0, .075, age))
		burst.sparks[0].material_override.albedo_color = glow

		_map_burst(burst)

func set_airspace_transform(value: Transform3D) -> void:
	_airspace_transform=value
	if is_instance_valid(core_defeat):core_defeat.set_airspace_transform(value)
	for burst in bursts:_map_burst(burst)
	if is_instance_valid(boss_accents):boss_accents.set_airspace_transform(value)

func _map_burst(burst: Dictionary) -> void:
	var carrier: Node3D=burst.node
	var basis_world: Transform3D=carrier.global_transform
	burst.presentation.transform=Transform3D.IDENTITY if bool(carrier.get_meta("airspace_ground_fx",false)) else basis_world.affine_inverse()*_airspace_transform*basis_world

func clear() -> void:
	ricochets.clear()
	if is_instance_valid(core_defeat):core_defeat.clear()
	if is_instance_valid(boss_accents):boss_accents.clear()
	for burst in bursts:
		if is_instance_valid(burst.node):
			remove_child(burst.node);burst.node.queue_free()
	bursts.clear();cooldown=0.0;serial=0

static func laser_fringe_layers(a: Vector2,b: Vector2,c: Vector2,d: Vector2,color: Color,firing: float) -> Array[Dictionary]:
	# Vertex-interpolated soft radiance, not a stack of flat outlines.
	# The opaque ribbon and dark hazard boundary are drawn AFTER this halo.
	var result: Array[Dictionary]=[]
	var near_side: Vector2=(b-a).normalized()
	var far_side: Vector2=(c-d).normalized()
	if near_side.length_squared()<.5 or far_side.length_squared()<.5:return result
	var extent: float=clampf(minf(a.distance_to(b),d.distance_to(c))*.72+8.0,12.0,LASER_FRINGE_PX)
	var breath: float=.96+.04*sin(firing*15.0)
	var stops: Array[float]=[0.0,.25,.55,.80,1.0]
	var alpha: Array[float]=[.72,.40,.16,.035,0.0]
	for i in range(4):
		var inner: float=stops[i]*extent
		var outer: float=stops[i+1]*extent
		var inner_color:=Color(color.lerp(Color.WHITE,(1.0-stops[i])*.20),alpha[i]*breath)
		var outer_color:=Color(color.lerp(Color.WHITE,(1.0-stops[i+1])*.20),alpha[i+1]*breath)
		var colors:=PackedColorArray([inner_color,outer_color,outer_color,inner_color])
		result.append({"points":PackedVector2Array([a-near_side*inner,a-near_side*outer,d-far_side*outer,d-far_side*inner]),"colors":colors,"color":inner_color,"extent":extent})
		result.append({"points":PackedVector2Array([b+near_side*inner,b+near_side*outer,c+far_side*outer,c+far_side*inner]),"colors":colors,"color":inner_color,"extent":extent})
	return result

static func draw_laser_fringe(canvas: CanvasItem,a: Vector2,b: Vector2,c: Vector2,d: Vector2,color: Color,firing: float) -> void:
	for layer in laser_fringe_layers(a,b,c,d,color,firing):
		canvas.draw_polygon(layer.points,layer.colors)

# A local, additive CanvasItem is necessary: alpha-blended colour alone is a
# translucent stripe, not luminous bloom. It is drawn behind the original HUD
# hazard ribbon, so its collision edge and warning/active distinction stay exact.
class LaserGlowLayer extends Node2D:
	var zones: Array[Dictionary] = []
	func _init() -> void:
		name="EnemyLaserLocalGlow"
		show_behind_parent=true
		var additive:=CanvasItemMaterial.new()
		additive.blend_mode=CanvasItemMaterial.BLEND_MODE_ADD
		material=additive
	func clear_zones() -> void:
		zones.clear()
		visible=false
		queue_redraw()
	func set_zones(value: Array[Dictionary]) -> void:
		zones=value
		visible=not zones.is_empty()
		queue_redraw()
	func _draw() -> void:
		for zone in zones:draw_polygon(zone.points,zone.colors)

# Explicit world-space anchors supplied by accepted combat contacts/phase events.
func core_contact(world: Vector3,effective: bool,cosmetic_contact: Dictionary={}) -> void:
	if not enabled:return
	_ensure_boss_accents()
	if not effective and not cosmetic_contact.is_empty():ricochets.add(cosmetic_contact)
	boss_accents.contact(world,effective)

func boss_rupture(world: Vector3,core_kill: bool=false,final: bool=false,airborne: bool=true) -> void:
	if not enabled:return
	_ensure_boss_accents()
	boss_accents.rupture(world,core_kill,final,airborne)

func _ensure_boss_accents() -> void:
	if not is_instance_valid(boss_accents):
		boss_accents=preload("res://boss_combat_accents.gd").new();add_child(boss_accents)
		boss_accents.set_airspace_transform(_airspace_transform)

func set_core_open_anchor(world: Vector3,active: bool) -> void:
	if not active and not is_instance_valid(boss_accents):return
	_ensure_boss_accents()
	boss_accents.set_open_anchor(world,active)

# Invoked exclusively by the authoritative final robot_core_kill branch.
func begin_core_defeat(boss: Node3D, reduced_flash: bool=false) -> void:
	if not enabled:return
	if not is_instance_valid(core_defeat):
		core_defeat=preload("res://core_defeat_fx.gd").new();add_child(core_defeat)
		core_defeat.set_airspace_transform(_airspace_transform)
	core_defeat.begin(boss,reduced_flash)
