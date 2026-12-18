extends RefCounted
## Passive reward firepoints become readable, one-pass body approaches.
## No new bullets, damage, homing, invulnerability or reward identity.
const CUE_SECONDS := .60
const MAX_FORWARD_SPEED := 3.4
const MAX_LATERAL_SPEED := 4.8
const MIN_ALIGNED_SECONDS := 1.60
const MIN_FORWARD_GAP := 3.2
const EXIT_SPEED := 6.0
const EXIT_ACCELERATION := 8.0
const EXIT_Z := 13.2

static func eligible(e: Dictionary) -> bool:
	var path: Dictionary=e.get("formation",{})
	return bool(path.get("v32",false)) \
		and not bool(e.get("ground",false)) and str(path.get("shape",""))=="firepoint" \
		and str(e.get("kind","")) in ["su25","ah1z","ka52"] \
		and int(e.get("pattern",0))<0 and e.get("fire_times",[]).is_empty()

static func initialize(e: Dictionary) -> void:
	if eligible(e):e.ram_state="entry"

static func update(g,e: Dictionary,entry: Vector2,launch: Vector2) -> void:
	if str(e.get("ram_state",""))!="entry":return
	# Entry stays authored. Wait until the entire cue can be seen in the upper
	# playfield. Never initiate a new body attack during respawn/Boss warning.
	if g.respawn>0.0 or g.warning_timer>0.0 or g.boss_spawned or g.boss_dead:return
	if entry.y< -7.8 or absf(entry.x)>4.6:return
	var target: Vector2=g.player_pos
	# A player already beside/above the insertion is not chased from behind.
	if target.y-launch.y<MIN_FORWARD_GAP:return
	var align_time: float=maxf(1.0,1.5*absf(target.x-launch.x)/MAX_LATERAL_SPEED)
	var arrival: float=maxf(align_time+MIN_ALIGNED_SECONDS,(target.y-launch.y)/MAX_FORWARD_SPEED)
	var launch_age: float=float(e.age)+CUE_SECONDS
	var forward_speed: float=(target.y-launch.y)/arrival
	var end_age: float=launch_age+arrival+exit_seconds(target.y,forward_speed)
	# Cross the warned point before the quiet runway, then visibly fly out.
	# No actor survives into the Boss warning and no new attack is truncated.
	if float(e.born)+launch_age+arrival>float(g.stage_length)-2.0:return
	if float(e.born)+end_age>float(g.stage_length):return
	e.ram_state="committed"
	e.ram_cue_age=float(e.age)
	e.ram_launch_age=launch_age
	e.ram_origin=launch
	e.ram_target=target # One immutable snapshot, including during the visible cue.
	e.ram_align_time=align_time
	e.ram_forward_speed=forward_speed
	e.ram_arrival_age=launch_age+arrival
	e.lifetime=end_age

static func exit_seconds(z: float,speed: float) -> float:
	var distance: float=maxf(0.0,EXIT_Z-z)
	var acceleration_time: float=(EXIT_SPEED-speed)/EXIT_ACCELERATION
	var acceleration_distance: float=(speed+EXIT_SPEED)*.5*acceleration_time
	if distance<=acceleration_distance:
		return (sqrt(speed*speed+2.0*EXIT_ACCELERATION*distance)-speed)/EXIT_ACCELERATION
	return acceleration_time+(distance-acceleration_distance)/EXIT_SPEED

static func active(e: Dictionary,age: float) -> bool:
	return str(e.get("ram_state",""))=="committed" and age>=float(e.ram_launch_age)

static func position_at(e: Dictionary,age: float) -> Vector2:
	var t: float=maxf(0.0,age-float(e.ram_launch_age))
	var u: float=clampf(t/float(e.ram_align_time),0.0,1.0)
	u=u*u*(3.0-2.0*u)
	var origin: Vector2=e.ram_origin
	var target: Vector2=e.ram_target
	# Align early, giving stationary P1 fire a real forward shooting window.
	# Continue straight past the locked point; no U-turn, circling or re-aim.
	var speed: float=e.ram_forward_speed
	var y: float=origin.y+speed*t
	if age>float(e.ram_arrival_age):
		var exit_t: float=age-float(e.ram_arrival_age)
		var accelerating: float=minf(exit_t,(EXIT_SPEED-speed)/EXIT_ACCELERATION)
		y=target.y+speed*accelerating+.5*EXIT_ACCELERATION*accelerating*accelerating+EXIT_SPEED*(exit_t-accelerating)
	return Vector2(lerpf(origin.x,target.x,u),y)

static func draw(canvas: Node2D,g) -> void:
	for e in g.enemies:
		if str(e.get("ram_state",""))!="committed":continue
		var p: Vector2=g.screen_pos(e.pos,1.25)
		if p.y<120.0 or p.y>835.0 or p.x<0.0 or p.x>540.0:continue
		var prelaunch: bool=float(e.age)<float(e.ram_launch_age)
		var next: Vector2=e.ram_target if prelaunch else position_at(e,float(e.age)+.15)
		var direction: Vector2=(g.screen_pos(next,1.25)-p).normalized()
		var across: Vector2=direction.orthogonal()
		var color:=Color("efc57d")
		# Short, actor-owned double chevrons, not the long bullet fan/ray cue.
		for offset in [22.0,30.0]:
			var tip: Vector2=p+direction*offset
			var points:=PackedVector2Array([tip-direction*5.0-across*5.0,tip,tip-direction*5.0+across*5.0])
			canvas.draw_polyline(points,Color("071823"),4.5,true)
			canvas.draw_polyline(points,color,1.8,true)
		if prelaunch:canvas.txt("冲撞",p+Vector2(16,5),12,color)
