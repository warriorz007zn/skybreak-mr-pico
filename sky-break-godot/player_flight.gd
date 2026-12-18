extends RefCounted
## Visual-only gesture response. Movement/collision remain owned by main.gd.
const WINDOW_US := 120000
const MIN_SAMPLE_US := 32000
const MAX_IDLE_US := 220000
const ROLL_SPEED := 1450.0
const ROLL_DISTANCE := 82.0
const BOOST_SPEED := 1100.0
const BOOST_DISTANCE := 68.0
const ROLL_DURATION := .52
const ROLL_COOLDOWN := 1.10
var boost_time := 0.0
var roll_time := 0.0
var roll_sign := 1.0
var cooldown := 0.0
var rolls_started := 0
var boosts_started := 0
var _start_pos := Vector2.ZERO
var _start_us := -1
var _last_us := -1
var _actor: Node3D
const Plume := preload("res://mr/jet_plume.gd")
var _flame: Plume
var _base_bank := 0.0
var _base_pitch := 0.0
var _base_yaw := 0.0

func bind(actor: Node3D) -> void:
	if actor==_actor and is_instance_valid(_flame): return
	_actor=actor
	_flame = Plume.new("FlightAfterburner", 1.16)
	actor.add_child(_flame)

func begin_gesture(pos: Vector2, at_us: int = -1) -> void:
	_start_pos=pos;_start_us=Time.get_ticks_usec() if at_us<0 else at_us;_last_us=_start_us

func end_gesture() -> void:
	_start_us=-1;_last_us=-1

func sample(pos: Vector2, at_us: int = -1) -> void:
	var now: int=Time.get_ticks_usec() if at_us<0 else at_us
	if _start_us<0 or now<=_last_us or now-_last_us>MAX_IDLE_US:
		begin_gesture(pos,now);return
	_last_us=now
	var elapsed: int=now-_start_us
	if elapsed<MIN_SAMPLE_US: return
	var delta: Vector2=pos-_start_pos
	var speed: Vector2=delta/(float(elapsed)/1000000.0)
	if cooldown<=0 and roll_time<=0 and absf(delta.x)>=ROLL_DISTANCE and absf(speed.x)>=ROLL_SPEED and absf(delta.x)>absf(delta.y)*1.55:
		roll_time=ROLL_DURATION;cooldown=ROLL_COOLDOWN;roll_sign=-signf(delta.x);rolls_started+=1
		begin_gesture(pos,now)
	elif delta.y<=-BOOST_DISTANCE and speed.y<=-BOOST_SPEED and absf(delta.y)>absf(delta.x)*1.20:
		if boost_time<=.15: boosts_started+=1
		boost_time=.65;begin_gesture(pos,now)
	elif elapsed>=WINDOW_US:
		begin_gesture(pos,now)

func reset() -> void:
	end_gesture();boost_time=0;roll_time=0;cooldown=0
	rolls_started=0;boosts_started=0
	_base_bank=0;_base_pitch=0;_base_yaw=0
	if is_instance_valid(_flame): _flame.visible=false

func tick(dt: float, actor: Node3D, velocity: Vector2, clock: float, forced_thrust: float = 0.0) -> void:
	bind(actor)
	cooldown=maxf(0,cooldown-dt);boost_time=maxf(0,boost_time-dt)
	_base_bank=lerpf(_base_bank,clampf(-velocity.x*.072,-.48,.48),minf(dt*16,1))
	_base_pitch=lerpf(_base_pitch,clampf(velocity.y*.02,-.16,.16),minf(dt*12,1))
	_base_yaw=lerpf(_base_yaw,clampf(-velocity.x*.018,-.12,.12),minf(dt*10,1))
	var roll:=0.0
	if roll_time>0:
		roll_time=maxf(0,roll_time-dt)
		var u: float=1.0-roll_time/ROLL_DURATION
		roll=roll_sign*TAU*smoothstep(0,1,u)
	actor.rotation=Vector3(_base_pitch,_base_yaw,_base_bank+roll)
	var thrust: float=maxf(forced_thrust,smoothstep(0,.18,boost_time))
	_flame.visible = true
	_flame.ignite(clock, thrust)
