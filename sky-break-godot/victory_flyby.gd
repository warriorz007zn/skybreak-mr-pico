extends CanvasLayer
## Isolated, presentation-only pass. The owner advances this with real frame
## delta while the final departure simulation step is suspended. No timers,
## physics, gameplay RNG, score, saves or independent process loop live here.
const Models = preload("res://models.gd")
const Atmosphere = preload("res://visual_atmosphere.gd")
const Flourish = preload("res://victory_flourish.gd")
const Campaign = preload("res://stage_grade.gd")
const DURATION := 1.62
const FLIGHT_DURATION := 1.42
const FLOURISH_AT := FLIGHT_DURATION+.03
const FLOURISH_DURATION := .76
const PASS_TIME := 1.34
const SOUND_AT := PASS_TIME-.47
const SOUND_NAME := "victory_flyby"
const RENDER_STEP := 1.0/60.0
var active := false
var completed := false
var elapsed := 0.0
var sound_fired := false
var sound_events := 0
var starts := 0
var completions := 0
var render_requests := 0
var viewport: SubViewport
var world: Node3D
var camera: Camera3D
var hero: Node3D
var frame: TextureRect
var fade: ColorRect
var flourish: Node2D
var achievement := "none"
var core_achievement := false
var reduced_motion := false
var _audio: Node
var _built := false
var _suspended := false
var _render_accumulator := 0.0
var _air := preload("res://mr/flyby_air.gd").new()
var _stream: AudioStreamWAV

func _ready() -> void:
	layer=2
	visible=false
	set_process(false)

func begin(audio_runtime: Node, stage_result: Dictionary = {}, reduce_motion: bool=false) -> void:
	if active:return
	_build()
	reduced_motion=reduce_motion
	achievement=Campaign.grade(stage_result)
	core_achievement=bool(stage_result.get("robot_core_kill",false))
	_audio=audio_runtime
	_register_audio()
	active=true;completed=false;elapsed=0.0;sound_fired=false;_suspended=false
	_render_accumulator=0.0;starts+=1
	visible=true
	_pose(0.0)
	_request_render()

func cancel() -> void:
	active=false;_suspended=false;visible=false
	if viewport!=null:viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED

func set_suspended(value: bool) -> void:
	if _suspended==value:return
	_suspended=value
	visible=active and not value
	if viewport!=null:
		viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		if not value and active:_request_render()

func advance(delta: float) -> bool:
	if not active or completed or _suspended:return false
	# Invalid presentation deltas must not poison geometry or completion state.
	var step:float=clampf(delta,0.0,.20) if is_finite(delta) else 0.0
	elapsed=minf(total_duration(),elapsed+step)
	if not sound_fired and elapsed>=SOUND_AT:
		sound_fired=true;sound_events+=1
		if is_instance_valid(_audio):_audio.play_sfx(SOUND_NAME,-6.0,1.0)
	_pose(elapsed)
	_render_accumulator+=step
	if _render_accumulator>=RENDER_STEP:
		_render_accumulator=fmod(_render_accumulator,RENDER_STEP)
		_request_render()
	if elapsed>=total_duration():
		completed=true;completions+=1
		return true
	return false

func total_duration() -> float:
	return DURATION if achievement=="none" and not core_achievement else FLOURISH_AT+FLOURISH_DURATION

func _request_render() -> void:
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	render_requests+=1

func _build() -> void:
	if _built:return
	_built=true
	viewport=SubViewport.new()
	viewport.name="VictoryFlybyViewport"
	viewport.size=Vector2i(540,960)
	viewport.own_world_3d=true
	viewport.handle_input_locally=false
	viewport.msaa_3d=Viewport.MSAA_4X
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(viewport)
	world=Node3D.new();world.name="VictoryFlybyWorld";viewport.add_child(world)
	var environment:=WorldEnvironment.new()
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	_air.dawn(world, env)
	Atmosphere.configure(env,true)
	environment.environment=env;world.add_child(environment)
	var key:=DirectionalLight3D.new()
	key.rotation_degrees=Vector3(-38,-32,0);key.light_color=Color("fff0d1");key.light_energy=1.25
	key.light_specular=.43
	key.shadow_enabled=true;key.directional_shadow_max_distance=65.0
	world.add_child(key)
	var rim:=DirectionalLight3D.new()
	rim.rotation_degrees=Vector3(-14,142,0);rim.light_color=Color("7bbcff");rim.light_energy=.82
	rim.light_specular=.34
	world.add_child(rim)
	camera=Camera3D.new();camera.name="FlybyCamera";camera.fov=49.0
	camera.near=.05;camera.far=120.0
	world.add_child(camera);camera.position=Vector3.ZERO
	camera.current=true
	hero=Models.create("f16");hero.name="VictoryF16";hero.scale=Vector3.ONE*2.4
	world.add_child(hero)
	_air.attach(hero)
	frame=TextureRect.new();frame.name="FlybyImage";frame.position=Vector2.ZERO;frame.size=Vector2(540,960)
	frame.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
	frame.texture=viewport.get_texture();add_child(frame)
	fade=ColorRect.new();fade.name="FlybyFade";fade.position=Vector2.ZERO;fade.size=Vector2(540,960)
	fade.mouse_filter=Control.MOUSE_FILTER_IGNORE;fade.color=Color("071421");add_child(fade)
	flourish=Flourish.new();flourish.name="VictoryAchievement";add_child(flourish)

# Camera-space cubic arc: enter above the frame, sweep inward from the left,
# accelerate toward the viewer and clear the camera on its lower-right side.
# Both location and nose direction use this same curve; no Euler pivot occurs.
const PATH_A := Vector3(-5.0,26.0,-52.0)
const PATH_B := Vector3(-10.0,4.0,-38.0)
const PATH_C := Vector3(-2.0,1.0,-16.0)
const PATH_D := Vector3(2.3,-2.0,4.0)
static func path_parameter(t: float) -> float:
	return pow(clampf(t/FLIGHT_DURATION,0.0,1.0),1.35)

static func flight_position(t: float) -> Vector3:
	var u:=path_parameter(t)
	return PATH_A.bezier_interpolate(PATH_B,PATH_C,PATH_D,u)

static func flight_velocity(t: float) -> Vector3:
	var u:=path_parameter(t)
	# The positive scalar is also the physical speed; epsilon only defines the
	# initial tangent at rest, never jumps the first rendered orientation.
	var derivative:=1.35/FLIGHT_DURATION*pow(maxf(t/FLIGHT_DURATION,.000001),.35)
	return PATH_A.bezier_derivative(PATH_B,PATH_C,PATH_D,u)*derivative

func _pose(t: float) -> void:
	hero.position=flight_position(t)
	var direction:=flight_velocity(t).normalized()
	var flight_basis:=Basis.looking_at(direction,Vector3.UP)
	var bank:float=lerpf(-.26,.10,smoothstep(.1,FLIGHT_DURATION,t))
	hero.quaternion=flight_basis.get_rotation_quaternion()*Quaternion(Vector3.FORWARD,bank)
	hero.visible=t<FLIGHT_DURATION
	camera.fov=49.0+3.0*smoothstep(1.00,1.32,t)
	camera.h_offset=(0.0 if reduced_motion else .010)*sin(t*57.0)*exp(-pow((t-PASS_TIME)/.085,2.0))
	camera.v_offset=(0.0 if reduced_motion else .007)*cos(t*43.0)*exp(-pow((t-PASS_TIME)/.085,2.0))
	_air.pose(t)
	# One continuous dissolve. The achievement owns one soft color impulse,
	# never repeated full-screen flashes; ordinary clears have no flourish.
	fade.color=Color(.018,.045,.075,smoothstep(total_duration()-.16,total_duration(),t))
	flourish.grade=achievement
	flourish.core_kill=core_achievement
	flourish.set_reveal_time(t-FLOURISH_AT,reduced_motion)

func _register_audio() -> void:
	if not is_instance_valid(_audio) or _audio.sounds.has(SOUND_NAME):return
	if _stream==null:_stream=make_whoosh()
	_audio.sounds[SOUND_NAME]=_stream

static func make_whoosh() -> AudioStreamWAV:
	# Deterministic PCM uses a private generator, never gameplay/cosmetic RNG.
	# Pitch drops across closest approach, with a short broadband rush and tail.
	var stream:=AudioStreamWAV.new();stream.format=AudioStreamWAV.FORMAT_16_BITS;stream.mix_rate=24000
	var count:=int(.97*stream.mix_rate);var pcm:=PackedByteArray();pcm.resize(count*2)
	var random:=RandomNumberGenerator.new();random.seed=61061
	var phase:=0.0;var filtered:=0.0
	for i in range(count):
		var t:=float(i)/stream.mix_rate
		var envelope:=smoothstep(0.0,.13,t)*exp(-pow((t-.47)/.25,2.0))*(1.0-smoothstep(.78,.97,t))
		var pitch:=lerpf(710.0,118.0,smoothstep(.09,.78,t))
		phase+=TAU*pitch/stream.mix_rate
		var noise:=random.randf_range(-1,1)
		filtered=lerpf(filtered,noise,.30)
		var sample: float=(filtered*.73+sin(phase)*.105+sin(phase*.499)*.12)*envelope
		pcm.encode_s16(i*2,roundi(clampf(sample,-.94,.94)*32767.0))
	stream.data=pcm
	return stream
