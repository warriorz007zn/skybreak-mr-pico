extends RefCounted
## A real, local reactive controller. No LLM, route playback or gameplay outcome writes.
## This adapter exposes only on-screen observations and sends an analog input.
const Pilot = preload("res://cpu_pilot.gd")
const Profiles = preload("res://cpu_profiles.gd")
const SEED := 63029
const EXIT_RECT := Rect2(382,912,144,38)
const PAUSE_RECT := Rect2(220,912,150,38)
const PAUSE_INFINITE_RECT := Rect2(65,678,410,60)
const VIEW := Rect2(0,109,540,752)
var active := false
var finished := false
var reason := ""
var pilot = Pilot.new()
var profile_id := "advanced"
var profile_config: Dictionary = Profiles.config("advanced")
var profile_version := Profiles.version_for("advanced")
var elapsed := 0.0
var accumulator := 0.0
var menu_wait := 0.0
var command_count := 0
var next_id := 0
var observed: Dictionary = {}
var settings: Dictionary = {}
var stage_records: Array[Dictionary] = []
var motor_peak := 0.0
var last_position := Vector2.ZERO
var status := ""
var assists_used := false

func profile_metadata() -> Dictionary:
	return Profiles.metadata(profile_id)

func _set_profile(id: String) -> void:
	profile_id=Profiles.normalize_id(id)
	profile_config=Profiles.config(profile_id)
	profile_version=str(Profiles.metadata(profile_id).version)
	pilot.configure(profile_id)

func _can_start(g) -> bool:
	return not active and g.state==g.State.MENU and not g.restart_confirmation and not g.settings_open

func _remember_menu(g) -> void:
	settings={}
	for key in ["dynamic_rank_state", "run_copilot_used", "manual_world_scale", "run_time_assist_used", "infinite_lives", "player_invulnerable", "muted", "run_infinite_lives", "run_invulnerable", "run_invulnerable_used", "score", "lives", "power", "kills", "grazes", "deaths", "shots_fired", "enemy_shots_total", "campaign_time", "campaign_reward_score", "campaign_reward_count", "stage_results", "appearance_counts", "robot_core_state", "robot_core_kill"]:
		var value=g.get(key)
		settings[key]=value.duplicate(true) if value is Array or value is Dictionary else value

func stage_started(g) -> void:
	if not active:return
	observed.clear()
	pilot.reset(pilot._seed)
	stage_records.clear()
	assists_used=assists_used or g.run_infinite_lives or g.run_invulnerable_used or g.run_time_assist_used
func start(g) -> void:
	if not _can_start(g):return
	_remember_menu(g)
	_set_profile(Profiles.normalize_id(g.get("cpu_skill_profile")))
	active=true;finished=false;reason="";elapsed=0;accumulator=0;menu_wait=0;command_count=0;next_id=0
	observed.clear();stage_records.clear();motor_peak=0
	g._reset_run(false)
	assists_used=g.run_infinite_lives or g.run_invulnerable_used or g.run_time_assist_used
	g.rng.seed=SEED
	pilot.reset(SEED)
	g._begin_stage()
	last_position=g.player_pos
	status="CPU 演示 · "+Profiles.LABELS[profile_id]+" · 破晓海岸"

func stop(g) -> void:
	if not active:return
	if g.restart_confirmation:g.restart_controller.cancel(g)
	g.restart_controller.reset_tracking()
	g._clear_dynamic();g._clear_input()
	for key in settings:g.set(key,settings[key])
	g.shot_totals_enabled=false;g.stage_finished=false
	g.state=g.State.MENU;g.settings_open=false;g.player.visible=false
	if g.get("menu_page")!=null:g.menu_page="title"
	g._rebuild_stage_scenery()
	if g.showcase!=null:g.showcase.show_menu()
	if g.audio_runtime!=null:g.audio_runtime.set_muted(g.muted)
	active=false;finished=false;g._update_render_activity()

func finish(g, why: String) -> void:
	if finished:return
	finished=true;reason=why;status=why
	g._clear_input()
	if g.state not in [g.State.STAGE_CLEAR,g.State.LOST]:
		g.paused_from_state=g.state;g.state=g.State.PAUSED

func resume_after_choice(g, fresh: bool=false) -> void:
	if fresh:_set_profile(g.cpu_skill_profile)
	finished=false;reason="";menu_wait=0;accumulator=0
	observed.clear();pilot.reset(SEED)
	if fresh:
		stage_records.clear();elapsed=0;command_count=0;next_id=0
		motor_peak=0
		assists_used=g.run_infinite_lives or g.run_invulnerable_used or g.run_time_assist_used

func tick_shell(g, dt: float) -> void:
	if not active:return
	assists_used=assists_used or g.run_infinite_lives or g.run_invulnerable_used or g.run_time_assist_used
	if finished or g.state==g.State.PAUSED or g.restart_confirmation:return
	if g.state==g.State.LOST:
		finish(g,"演示结束 · 阵亡 %d 次"%g.deaths);return
func stage_finished(g, result: Dictionary) -> void:
	if not active:return
	var row: Dictionary=result.duplicate(true)
	row.deaths=g.deaths;row.real_seconds=elapsed
	row.scenery_history=g.scenery_history.duplicate(true)
	stage_records.append(row)

func _visible(g, pos: Vector2, margin: float=0.0, height: float=1.25) -> bool:
	return VIEW.grow(margin).has_point(g.simulation_screen_pos(pos,height) if g.has_method("simulation_screen_pos") else g.screen_pos(pos,height))

func _id(record: Dictionary) -> int:
	# Observation identity only. This metadata is never read by gameplay.
	if not record.has("cpu_observer_id"):
		next_id+=1;record.cpu_observer_id=next_id
	return int(record.cpu_observer_id)

func observation(g, dt: float) -> Dictionary:
	var out: Dictionary={"player":{"pos":g.player_pos,"radius":g.PLAYER_HIT_RADIUS,"power":g.power,"max_power":g.max_power(),"charge":g.graze_focus.energy,"focus_active":g._focus_protected()},"bounds":Rect2(-g.HALF_WIDTH,g.PLAYER_MIN_Z,g.HALF_WIDTH*2,g.PLAYER_MAX_Z-g.PLAYER_MIN_Z),"enemies":[],"scenery":[],"drops":[],"bullets":[],"lasers":[],"boss":{"visible":false}}
	# Self-clock information is public: current slowdown and our own burst age.
	# _tick_game advances campaign_time before _move_player; visible projectile
	# positions still belong to the start of this step. Never read intrinsic
	# projectile velocity, acceleration, future spawns, or hidden attack timers.
	var world_scale:float=minf(g.manual_world_scale,lerpf(1.0,g.graze_focus.MIN_WORLD_SCALE,g.graze_focus.strength))
	out.motion_time=g.campaign_time-dt*world_scale
	# These are the player's own visible respawn/blink/assist states, not enemy
	# timing or privileged contact information. A charged touch cannot trigger
	# while the player is already protected by the ordinary respawn blink.
	var respawn_state:Variant=g.get("respawn")
	var blink_state:Variant=g.get("invulnerable")
	out.player.attack_contact_ready=(respawn_state==null or float(respawn_state)<=0.0) and (blink_state==null or float(blink_state)<=0.0) and g.get("run_invulnerable")!=true
	out.player.focus_age=g.graze_focus.active_age
	out.player.manual_world_scale=g.manual_world_scale
	var current: Dictionary={}
	for group in ["enemies","scenery_targets","drops","bullets"]:
		var dest: String="scenery" if group=="scenery_targets" else group
		for e in g.get(group):
			var height: float=.04 if group=="scenery_targets" or bool(e.get("ground",false)) else 1.25
			if not _visible(g,e.pos,16.0 if group in ["enemies","scenery_targets"] else 0.0,height):continue
			var id: int=_id(e)
			var old: Dictionary=observed.get(id,{})
			var velocity: Vector2=(e.pos-Vector2(old.pos))/maxf(.001,elapsed-float(old.time)) if not old.is_empty() else Vector2.ZERO
			var motion_dt:float=float(out.motion_time)-float(old.get("motion_time",out.motion_time))
			current[id]={"pos":e.pos,"time":elapsed,"motion_time":out.motion_time}
			# Velocity is measured from consecutive visible positions in real time.
			var row: Dictionary={"id":id,"pos":e.pos,"velocity":velocity,"radius":float(e.get("radius",.36)),"kind":str(e.get("kind","power" if group=="drops" else "bullet"))}
			if group=="bullets":
				# Normalize the same consecutive visible samples, including easing
				# intervals. A frozen world supplies no new velocity evidence.
				row.motion_sample_valid=not old.is_empty() and motion_dt>0.000001
				row.motion_velocity=(e.pos-Vector2(old.pos))/motion_dt if row.motion_sample_valid else Vector2.ZERO
			if group=="enemies":row.ground=bool(e.get("ground",false))
			out[dest].append(row)
	observed=current
	for beam in g.lasers:
		var origin:=Vector2(float(beam.x),float(beam.z_from))
		var finish:=Vector2(float(beam.x),float(beam.z_to))
		# A screen-crossing warning line is visible even when its endpoints aren't.
		if absf(origin.x)>g.HALF_WIDTH+.5:continue
		out.lasers.append({"id":_id(beam),"origin":origin,"direction":(finish-origin).normalized(),"length":origin.distance_to(finish),"width":float(beam.width),"warning":float(beam.age)<float(beam.warning),"active":float(beam.age)>=float(beam.warning) and float(beam.age)<float(beam.warning)+float(beam.active)})
		# The HUD draws this fill as a visible turbine arc at the emitter.
		# Quantize it and omit it when the emitter itself is offscreen.
		if _visible(g,origin) and float(beam.age)<float(beam.warning):
			out.lasers[-1].charge=snappedf(clampf(float(beam.age)/maxf(.001,float(beam.warning)),0.0,1.0),.05)
	if g.boss_spawned and not g.boss_dead and _visible(g,g.boss_pos,45):
		out.boss={"visible":true,"pos":g.boss_pos,"radius":1.4}
		# Only the rendered open aperture is public. Its appearance/disappearance
		# travels with this image through the pilot's ordinary reaction queue.
		var core: Dictionary=g.RobotCore.visible_target(g)
		if not core.is_empty():out.boss.core={"pos":core.pos,"radius":float(core.radius)}
	return out

func direction(g, dt: float) -> Vector2:
	if not active or finished:return Vector2.ZERO
	elapsed+=dt
	var result: Vector2
	result=pilot.command(observation(g,dt),dt)
	if not result.is_finite() or result.length()>1.00001:finish(g,"校验中止：输入越界");return Vector2.ZERO
	command_count+=1
	return result.limit_length(1.0)

func footer_controls_visible(g) -> bool:
	# Performance text gets its own bottom row. Live CPU uses the large top
	# pause button and large pause-menu exit rather than tiny footer controls.
	return g.get("performance_overlay_enabled")!=true or g.state in [g.State.STAGE_CLEAR,g.State.LOST]

func exit_rect(g) -> Rect2:
	return EXIT_RECT if footer_controls_visible(g) else Rect2()

func pause_rect(g) -> Rect2:
	return PAUSE_RECT if footer_controls_visible(g) else Rect2()

func request_exit(g) -> void:
	# The same context-preserving title confirmation is used by every menu.
	g.menu_ui.request_title(g)

func handle_input(g, event: InputEvent) -> bool:
	if not active:return false
	# The normal confirmation dialog owns press/release and cancellation.
	if g.restart_confirmation:return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_ESCAPE:
			if not finished:g.toggle_pause()
			return true
		if event.keycode==KEY_Q:request_exit(g);return true
		if event.keycode==KEY_M:g._toggle_mute();return true
		if event.keycode in [KEY_SPACE,KEY_P] and not finished:
			g.toggle_pause();return true
	var pointer_press: bool=(event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT)
	if pointer_press and exit_rect(g).has_point(event.position):request_exit(g);return true
	# End screens keep their ordinary retry/restart and gallery controls. CPU
	# never chooses these automatically. No human steering enters live flight.
	if g.state in [g.State.LOST,g.State.STAGE_CLEAR] and finished:return false
	if (event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT):
		if exit_rect(g).has_point(event.position):request_exit(g)
		elif pause_rect(g).has_point(event.position) and not finished:g.toggle_pause()
		elif g.state==g.State.PAUSED:
			if PAUSE_INFINITE_RECT.has_point(event.position):
				g.run_infinite_lives=not g.run_infinite_lives
				g.infinite_lives=g.run_infinite_lives
				assists_used=assists_used or g.run_infinite_lives
				g.hud.queue_redraw()
			else:g._press_ui(event.position)
		elif g.MenuUI.FLIGHT_PAUSE.has_point(event.position):g.toggle_pause()
	return true

func can_pause(g) -> bool:
	return not finished and g.state in [g.State.PLAYING,g.State.PAUSED,g.State.LAUNCHING,g.State.BOSS_DEFEAT,g.State.DEPARTING]

func time_assist_label(g) -> String:
	# Presentation only: history remains sticky when the current rate returns to 100%.
	return "用过时间辅助 · 当前 %d%%"%roundi(g.manual_world_scale*100.0) if g.run_time_assist_used else ""

func draw(hud, g) -> void:
	if not active:return
	var time_label: String=time_assist_label(g)
	hud.draw_rect(Rect2(12,890,516,70),Color("071624"))
	if not time_label.is_empty():
		hud.draw_rect(Rect2(86,860,442,30),Color("071624"))
		hud.txt(time_label,Vector2(98,881),16,hud.AMBER)
	var assist: String="无敌开启" if g.run_invulnerable else ("用过无敌" if g.run_invulnerable_used else "无敌关闭")
	assist+=(" · 无限生命" if g.run_infinite_lives else " · 有限生命")
	hud.txt("CPU 演示 · "+assist+" · 阵亡 %d"%g.deaths,Vector2(23,907),18,hud.CYAN)
	var compact: bool=not footer_controls_visible(g)
	var footer_y: float=930 if compact else 937
	var exit_button: Rect2=exit_rect(g)
	var pause_button: Rect2=pause_rect(g)
	hud.txt("CPU 水平 · "+Profiles.LABELS[profile_id],Vector2(23,footer_y),16,hud.DIM)
	if not footer_controls_visible(g):
		hud.txt("右上角暂停",Vector2(350,footer_y+2),16,hud.DIM)
		return
	hud.panel(exit_button);hud.txt("退出演示",exit_button.position+Vector2(22,25),16)
	if can_pause(g):
		hud.panel(pause_button);hud.txt("继续" if g.state==g.State.PAUSED else "暂停",pause_button.position+Vector2(42,25),16)
	elif not reason.is_empty():
		hud.txt("演示结束",Vector2(225,footer_y),14,hud.AMBER)
	else:hud.txt("自动继续",Vector2(225,footer_y),14,hud.AMBER)
