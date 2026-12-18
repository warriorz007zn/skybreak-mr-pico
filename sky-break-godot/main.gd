extends Node3D

# The MR build and its desktop preview share the same single-stage rules.
const MR_STAGE_ONE := true
# Per-session display and input presets. No campaign data is read or written.
var mr_depth := 1
var mr_quality := 1
var mr_control_mode := 0
var mr_sensitivity := 1

func apply_mr_quality() -> void:
	preload("res://visual_atmosphere.gd").apply_stage(self)
	selective_combat_fx.high_detail = mr_quality == 1

var simulation_accumulator := 0.0
const PerformanceOverlay = preload("res://mr/perf_overlay.gd")
var performance_overlay = PerformanceOverlay.new()
var performance_overlay_enabled := false
var cpu_skill_profile := "advanced"
const BossResourceCache = preload("res://boss_resource_cache.gd")
const CpuDemo = preload("res://cpu_demo.gd")
var cpu_demo = CpuDemo.new()

const Models = preload("res://models.gd")
const Hud = preload("res://hud.gd")
const Scenery = preload("res://scenery.gd")
const SelectiveCombatFX = preload("res://selective_combat_fx.gd")
const SceneryTargets = preload("res://scenery_targets.gd")
const Rewards = preload("res://rewards.gd")
const Showcase = preload("res://showcase.gd")
const VictoryFlyby = preload("res://victory_flyby.gd")
const CampaignInfo = preload("res://campaign_info.gd")
const RobotCore = preload("res://robot_core.gd")
const CoreAward = preload("res://core_award.gd")
var robot_core_state: Dictionary = {}
var robot_core_kill := false
const CampaignEncounters = preload("res://campaign_encounters.gd")
const BossPatterns = preload("res://boss_patterns_v18.gd")
const BossGeometry = preload("res://boss_geometry.gd")
const CampaignProjectiles = preload("res://campaign_projectiles.gd")
const LaserGeometry = preload("res://laser_geometry.gd")
const AudioRuntime = preload("res://audio_runtime.gd")
const RestartConfirmation = preload("res://restart_confirmation.gd")
const StageMetrics = preload("res://stage_metrics.gd")
const DynamicRank = preload("res://dynamic_rank.gd")
var dynamic_difficulty_enabled: bool = true # Next run only; live mode is serialized in Rank.
var dynamic_rank_state: Dictionary = DynamicRank.fresh()
const CombatVisuals = preload("res://combat_visuals.gd")
const PlayerFlight = preload("res://player_flight.gd")
const PlayerCopilot = preload("res://player_copilot.gd")
var player_copilot = PlayerCopilot.new()
var copilot_enabled := false
var run_copilot_used := false
const AircraftAttitude = preload("res://aircraft_attitude.gd")
const GroundSupport = preload("res://ground_support.gd")
const GroundWeapons = preload("res://ground_weapons.gd")
const GameplayView = preload("res://gameplay_view.gd")
var gameplay_view = GameplayView.new()
const GrazeFocus = preload("res://graze_focus.gd")
const ChargeOutline = preload("res://charge_outline.gd")
const FocusBurst = preload("res://focus_burst.gd")
const PlayerFirepower = preload("res://player_firepower.gd")
const PowerRecovery = preload("res://power_recovery.gd")
const LAUNCH_DURATION := 1.9
const PLAYER_ENTRY_DURATION := .425
const DEPARTURE_DURATION := 1.25
const HALF_WIDTH := 5.25
const PLAYER_MIN_Z := -7.6
const PLAYER_MAX_Z := 10.4
const STAGE_LENGTH := 80.0
const PLAYER_HIT_RADIUS := 0.085
const BOSS_HEALTH := 2400.0
const MAX_POWER := 5
const FIRE_INTERVAL := .15
const SIMULATION_STEP := 1.0 / 60.0
const MAX_FRAME_CATCHUP := .20

const PLAYER_VISUAL_SCALE := 1.35
const ENEMY_VISUAL_SCALE := 1.45

enum State { MENU, PLAYING, PAUSED, LOST, STAGE_CLEAR, LAUNCHING, BOSS_DEFEAT, DEPARTING }
var launch_t := 0.0
var launch_sound_started := false
var launch_exit_frame := -1
const LAUNCH_SOUND_AT := .785
var victory_flyby
var departure_completion_pending := false
var departure_pending_effect_step := 0.0
var departure_t := 0.0
var departure_origin := Vector2.ZERO
var departure_rotation := Quaternion.IDENTITY
var flight = PlayerFlight.new()
var graze_focus = GrazeFocus.new()
var charge_outline = ChargeOutline.new()
var focus_protected_step := false
# Body contact is independent from attack immunity and never spends charge.
const PLAYER_CONTACT_COOLDOWN := .65
var player_contact_cooldown := 0.0
var focus_burst = FocusBurst.new()
var player_real_step := -1.0
var profile_simulation_us := 0
var profile_pilot_us := 0
var profile_view_us := 0
var profile_steps := 0
var profile_bullet_us := 0
var profile_shots_us := 0
var profile_hud_us := 0
var rejected_enemy_spawns := 0
var rejected_bullets := 0
var rejected_enemy_volleys := 0
var rejected_boss_volleys := 0
var paused_from_state := State.PLAYING
var application_focused := true
var boss_defeat_t := 0.0
var boss_defeat_duration := 3.6
var boss_death_origin := Transform3D.IDENTITY
var boss_death_site := 0
var boss_death_rewarded := false
var boss_death_windup := 0.0
var boss_death_recoil := 0.0
var stage_finished := false
var boss_attack_recoil := 0.0
var boss_attack_display_windup := 0.0
var boss_attack_display_recoil := 0.0
var stage_metrics = StageMetrics.new()
var stage_index := 0
var stage_length := STAGE_LENGTH
var boss_health := BOSS_HEALTH
var boss_hit_extents := Vector2(2.75,1.12) # Legacy metadata; actual damage uses compound mesh projection.
var boss_shot_contact: Dictionary = {}
var campaign_time := 0.0
var campaign_reward_score := 0
var campaign_reward_count := 0
var stage_results: Array[Dictionary] = []
var appearance_counts: Dictionary = {}
var seen_kinds: Dictionary = {}
var announced_kinds: Dictionary = {}
var unit_cards: Array[Dictionary] = []
var state: int = State.MENU
var settings_open := false
const MenuUI = preload("res://mr/stage_menu.gd")
var menu_ui = MenuUI.new()
const ResultUI = preload("res://result_ui.gd")
const TimeControls = preload("res://time_controls.gd")
var time_controls = TimeControls.new()
const VisualControls = preload("res://visual_controls.gd")
var visual_controls = VisualControls.new()
const UnitOutlines=preload("res://unit_outlines.gd")
var unit_outlines=UnitOutlines.new()
var manual_world_scale := 1.0
var run_time_assist_used := false
var result_ui = ResultUI.new()
var menu_page := "title"
var clock := 0.0
var stage_time := 0.0
var showcase
var rewards = Rewards.new()
var reward_serial := 0
var score := 0
var lives := 3
var infinite_lives := false
var run_infinite_lives := false
# Independent testing aid: unlike recovery immunity, this never blocks charging
# or an armed attack-triggered focus. Only the final death path is suppressed.
var player_invulnerable := false
var run_invulnerable := false
var run_invulnerable_used := false
var power := 1
var kills := 0
var grazes := 0
var shots_fired := 0 # Historical volley statistic; never reinterpret as projectiles.
var enemy_shots_total := 0
var shot_totals_enabled := false
var deaths := 0
var muted := false
var restart_controller = RestartConfirmation.new()
var restart_confirmation := false
var restart_choice := 0
var restart_opened_at := 0.0
var invulnerable := 0.0
var respawn := 0.0
var player_pos := Vector2(0, 6.6)
var player_motion_from := Vector2(0,6.6)
var player_motion_ready := false
var player_target := Vector2(0, 6.6)
var player_vel := Vector2.ZERO
var player_entry_remaining := 0.0
var pointer := -1
var mouse_held := false
const MouseFlightControls = preload("res://mouse_flight_controls.gd")
var mouse_controls = MouseFlightControls.new()
var last_pointer := Vector2.ZERO
var held_keys: Dictionary = {}
var enemies: Array[Dictionary] = []
var scenery_targets: Array[Dictionary] = []
var scenery_schedule: Array[Dictionary] = []
var scenery_cursor := 0
var scenery_history: Array[Dictionary] = []
var max_scenery_count := 0
var bullets: Array[Dictionary] = []
var lasers: Array[Dictionary] = []
var max_laser_count := 0
var shots: Array[Dictionary] = []
var drops: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var telegraphs: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var debris: Array[Dictionary] = []
var chunks: Array[Node3D] = []
var selective_combat_fx: Node3D
var fire_timer := 0.0
var wave_timer := 1.0
var encounter_events: Array[Dictionary] = []
var encounter_cursor := 0
var stage_label := "拂晓编队"
var encounter_label := "曙光航线"
var enemy_history: Array[Dictionary] = []
var boss_resting := false
var boss_volley := 0
var boss_pattern_previous := -1
var boss_aim_target := Vector2.ZERO
var boss_warned := false
var boss_warning_started := -1.0
var boss_gap_x := 0.0
var wave_index := 0
var ground_timer := 7.0
var warning_timer := 0.0
var boss_spawned := false
var boss_dead := false
var boss_time := 0.0
var boss_cycle := 0.0
var boss_shot_timer := 0.0
var boss_phase := 0
var boss_form := 0.0
var boss_form_start := 0.0
var boss_transform := 0.0
var boss_transform_total := 2.8
var boss_pattern_index := 0
# One carrier survives all three forms. These phases and velocities never reset
# at a phase break; only _spawn_boss starts a new flight.
var boss_motion_phase := 0.0
var boss_motion_heading_phase := 0.0
var boss_motion_frequency := .42
var boss_motion_amplitude := 1.7
var boss_motion_velocity := Vector2.ZERO
var boss_motion_pending_phase := 0
var max_enemy_count := 0
var boss_hp := BOSS_HEALTH
var boss: Node3D
var boss_pos := Vector2(0, -11.5)
var finish_timer := 0.0
var toast := ""
var toast_timer := 0.0
var flash := 0.0
var shake := 0.0
var hit_sound_cooldown := 0.0
var camera: Camera3D
var canonical_camera: Camera3D
var player: Node3D
var hud: Node2D
var aircraft_layer: Node3D
var rng := RandomNumberGenerator.new()
var cosmetic_rng := RandomNumberGenerator.new()
var sounds: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var shot_voice: AudioStreamPlayer
var audio_runtime
var max_bullet_count := 0
var warning_played := false
var sky_light: DirectionalLight3D
const Scrap := preload("res://mr/scrap.gd")
var coast_assets := preload("res://mr/coast_assets.gd").new()

func _ready() -> void:
	rng.seed = 63029
	cosmetic_rng.seed = 963029
	CombatVisuals.hit_overlay_enabled = false
	_build_world()
	get_viewport().size_changed.connect(_update_render_scale)
	_update_render_scale()
	showcase=Showcase.new()
	add_child(showcase)
	showcase.show_menu()
	coast_assets.request()
	player.visible=false
	mouse_controls.initialize()
	visual_controls.initialize()
	_load_audio()
	victory_flyby=VictoryFlyby.new()
	add_child(victory_flyby)
	performance_overlay.initialize(null)
	if not FileAccess.file_exists(PerformanceOverlay.SETTINGS_PATH):
		performance_overlay.set_enabled(true,false)
	performance_overlay_enabled=performance_overlay.is_enabled()
	hud.queue_redraw()

func _material(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.86
	if unshaded: mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("398bb5")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("b6d8fa")
	environment.ambient_light_energy = .24
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var reflection_sky:=Sky.new()
	reflection_sky.radiance_size=Sky.RADIANCE_SIZE_256
	var reflection_material:=ShaderMaterial.new()
	reflection_material.shader=preload("res://mr/dawn_reflection.gdshader")
	reflection_sky.process_mode=Sky.PROCESS_MODE_QUALITY
	reflection_sky.sky_material=reflection_material
	environment.sky=reflection_sky
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
	preload("res://visual_atmosphere.gd").configure(environment)
	env.environment = environment
	add_child(env)
	sky_light = DirectionalLight3D.new()
	sky_light.rotation_degrees = Vector3(-43, -32, 0)
	sky_light.light_color = Color("f5f8ff")
	sky_light.light_energy = .96
	sky_light.shadow_enabled = true
	sky_light.directional_shadow_max_distance = 38
	add_child(sky_light)
	preload("res://visual_atmosphere.gd").apply_stage(self)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 11.8
	camera.position = Vector3(0, 23, 15)
	camera.look_at_from_position(camera.position, Vector3.ZERO)
	camera.near = 0.1
	camera.far = 90
	add_child(camera)
	camera.current = true
	gameplay_view.classic_base=camera.transform;gameplay_view.classic_ready=true
	gameplay_view.apply(camera)
	graze_focus.bind(camera)
	canonical_camera=Camera3D.new()
	add_child(canonical_camera)
	canonical_camera.current=false
	chunks = Scenery.build(self)
	# Reuse the stage's actual wave and cloud maps in the filtered cubemap.
	var water: ShaderMaterial = chunks[0].get_meta(&"dawn_ocean")
	reflection_material.set_shader_parameter(&"marine", water.get_shader_parameter(&"wind"))
	reflection_material.set_shader_parameter(&"cloud_field", water.get_shader_parameter(&"cloud"))
	selective_combat_fx=SelectiveCombatFX.new()
	add_child(selective_combat_fx)
	selective_combat_fx.enabled=visual_controls.enabled("impacts")
	Scenery.Ambient.set_impacts(chunks, selective_combat_fx.enabled)
	selective_combat_fx.high_detail = mr_quality == 1
	aircraft_layer = Node3D.new()
	add_child(aircraft_layer)
	player = Models.create("f16")
	aircraft_layer.add_child(player)
	player.position = Vector3(0,1.25,6.6)
	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	hud.game = self
	var signals := preload("res://mr/flight_signals.gd").new()
	signals.name = "FlightSignals"
	add_child(signals)
	hud.projectile_renderer = signals.threats
	ui.add_child(hud)

func _load_audio(session_only: bool = false) -> void:
	audio_runtime=AudioRuntime.new()
	add_child(audio_runtime)
	audio_runtime.initialize(muted,session_only)
	sounds=audio_runtime.sounds
	voices=audio_runtime.voices
	shot_voice=audio_runtime.shot_voice

func sfx(name: String, volume: float = -8.0, pitch: float = 1.0) -> void:
	try_sfx(name,volume,pitch)

func try_sfx(name: String, volume: float = -8.0, pitch: float = 1.0) -> bool:
	if muted or audio_runtime==null:return false
	return audio_runtime.play_sfx(name,volume,pitch)

func queue_score_collect(count: int) -> void:
	if not muted and audio_runtime!=null: audio_runtime.queue_score_collect(count)

func max_power() -> int:
	return PlayerFirepower.MAX_POWER

func stage_info() -> Dictionary:
	return CampaignInfo.stage(stage_index)

func _update_render_scale() -> void:
	# The MR stereo stage owns each physical eye resolution. Flat desktop uses the original budget.
	var pixels: Vector2i = get_viewport().size if get_viewport() is SubViewport else DisplayServer.window_get_size()
	var scale_3d := 1.0
	if not get_viewport() is SubViewport:
		scale_3d = minf(1.0,minf(540.0/maxf(1,pixels.x),960.0/maxf(1,pixels.y)))
	get_viewport().scaling_3d_mode=Viewport.SCALING_3D_MODE_BILINEAR
	get_viewport().scaling_3d_scale=scale_3d

func request_launch() -> void:
	if restart_confirmation or settings_open or state!=State.MENU:return
	if state!=State.MENU or showcase==null: return
	_clear_input()
	launch_t=0.0
	launch_sound_started=false
	launch_exit_frame=-1
	state=State.LAUNCHING
	showcase.begin_launch(camera, PLAYER_VISUAL_SCALE)

func _tick_launch(dt: float) -> void:
	if state!=State.LAUNCHING or dt<=0.0: return
	launch_t+=dt
	showcase.tick_launch(launch_t*2.0,LAUNCH_DURATION*2.0)
	if not launch_sound_started and launch_t>=LAUNCH_SOUND_AT:
		launch_sound_started=true
		sfx("launch",-8.0,1.0)
	if launch_t>=LAUNCH_DURATION and showcase.launch_has_exited_top():
		# A slow frame can contain many simulation steps. Never switch worlds in
		# the same displayed frame that first moved the entire craft offscreen.
		if launch_exit_frame<0:
			launch_exit_frame=Engine.get_process_frames()
			return
		if Engine.get_process_frames()<=launch_exit_frame:return
		# This exact aircraft has already flown above the visible frame. Reparent
		# it once, then let it enter the battle from below the screen.
		var hero: Node3D=showcase.detach_launch_model()
		if is_instance_valid(hero):
			if is_instance_valid(player): player.free()
			player=hero
			aircraft_layer.add_child(player)
		start_game()
		player_pos=Vector2(0,10.1)
		player_target=Vector2(0,6.6)
		player.position=Vector3(0,1.25,10.1)
		player_entry_remaining=PLAYER_ENTRY_DURATION
		invulnerable=2.6

func start_game() -> void:
	_reset_run(copilot_enabled if state in [State.MENU,State.LAUNCHING] else run_copilot_used)
	if cpu_demo.active:cpu_demo.resume_after_choice(self,true)
	_begin_stage()

func _reset_run(copilot_choice: Variant = null) -> void:
	DynamicRank.reset(self)
	RobotCore.reset(self)
	manual_world_scale=1.0;run_time_assist_used=false
	time_controls.reset()
	result_ui.close(self) # Clear only result-page navigation and display framing.
	player_copilot.reset_run()
	run_copilot_used=(copilot_enabled if copilot_choice==null else bool(copilot_choice)) and not cpu_demo.active
	run_infinite_lives=infinite_lives
	run_invulnerable=player_invulnerable
	run_invulnerable_used=run_invulnerable
	settings_open=false
	restart_confirmation=false
	stage_index=0
	score=0
	lives=3
	power=1
	kills=0
	grazes=0
	deaths=0
	shots_fired=0
	enemy_shots_total=0
	shot_totals_enabled=true
	campaign_time=0
	campaign_reward_score=0
	campaign_reward_count=0
	stage_results.clear()
	appearance_counts.clear()

func _begin_stage() -> void:
	performance_overlay.reset_run()
	RobotCore.reset(self)
	player_copilot.reset_stage()
	simulation_accumulator=0.0
	power=clampi(power,1,max_power())
	if audio_runtime!=null: audio_runtime.stop_all()
	for key in [BossPatterns.STATE_KEY,BossGeometry.PENDING_KEY]:
		if has_meta(key):remove_meta(key)
	graze_focus.reset(camera)
	focus_protected_step=false
	charge_outline.bind(player)
	charge_outline.set_armed(false)
	focus_burst.reset()
	flight.reset()
	flight.bind(player)
	departure_t=0
	rejected_enemy_spawns=0;rejected_bullets=0;rejected_enemy_volleys=0;rejected_boss_volleys=0
	player_motion_from=Vector2(0,6.6)
	player_motion_ready=false
	restart_confirmation=false
	_clear_dynamic()
	rewards.reset()
	reward_serial=0
	seen_kinds.clear()
	announced_kinds.clear()
	unit_cards.clear()
	stage_length=CampaignEncounters.Waves.LENGTH
	boss_health=BossPatterns.health_profile().total
	boss_hit_extents=Vector2(2.75,1.12)
	stage_metrics.reset_stage(stage_index,[])
	stage_finished=false
	boss_defeat_t=0.0
	boss_death_rewarded=false
	boss_attack_recoil=0.0
	boss_attack_display_windup=0.0
	boss_attack_display_recoil=0.0
	if showcase!=null: showcase.hide()
	coast_assets.finish()
	BossResourceCache.prepare(str(stage_info().boss))
	state=State.PLAYING
	stage_time=0
	_rebuild_stage_scenery()
	player_pos = Vector2(0,6.6)
	player_target = player_pos
	player_vel = Vector2.ZERO
	player_entry_remaining=0.0
	player.visible = true
	player.scale = Vector3.ONE*PLAYER_VISUAL_SCALE
	player.rotation = Vector3.ZERO
	player.position = Vector3(player_pos.x,1.25,player_pos.y)
	player.reset_physics_interpolation()
	invulnerable = 2.2
	respawn = 0
	player_contact_cooldown=0.0
	wave_index = 0
	wave_timer = 1.6
	encounter_events = CampaignEncounters.build()
	scenery_schedule.clear()
	scenery_schedule=SceneryTargets.build()
	scenery_cursor=0
	scenery_history.clear()
	max_scenery_count=0
	stage_metrics.reset_stage(stage_index,encounter_events,scenery_schedule)
	encounter_cursor = 0
	enemy_history.clear()
	stage_label = stage_info().name
	encounter_label = "曙光航线"
	boss_resting = false
	boss_volley = 0
	boss_pattern_previous = -1
	ground_timer = 6
	fire_timer = .18
	boss_spawned = false
	boss_dead = false
	warning_played = false
	warning_timer = 0
	boss_time = 0
	boss_cycle = 0
	boss_shot_timer = 0
	boss_phase = 0
	boss_form = 0
	boss_form_start = 0
	boss_transform = 0
	boss_pattern_index = 0
	max_enemy_count = 0
	boss_hp = boss_health
	finish_timer = 0
	max_bullet_count = 0
	max_laser_count = 0
	toast = "%02d / %s"%[stage_index+1,stage_info().name]
	toast_timer = 3
	flash = 0
	shake = 0
	_clear_input()
	cpu_demo.stage_started(self)

func retry_stage() -> void:
	result_ui.close(self) # Clear only result-page navigation and display framing.
	if cpu_demo.active:cpu_demo.resume_after_choice(self)
	var assisted := run_time_assist_used
	var unlimited := run_infinite_lives
	var protected_run := run_invulnerable
	var used := run_invulnerable_used
	_reset_run(run_copilot_used)
	run_time_assist_used=assisted
	run_infinite_lives=unlimited
	run_invulnerable=protected_run
	run_invulnerable_used=used
	_begin_stage()
	toast="重新集结 / 本关重试"

func _update_render_activity() -> void:
	gameplay_view.update_backdrop(self)
	RobotCore.sync_visual_feedback(self)
	var opaque: bool=state in [State.MENU,State.STAGE_CLEAR]
	# During the opaque part of take-off, only the hangar can be seen.
	# Restore the stage before the existing dissolve exposes the runway.
	if state == State.LAUNCHING and launch_t < LAUNCH_DURATION - .65:
		opaque = true
	if state==State.PAUSED and paused_from_state in [State.MENU,State.STAGE_CLEAR]:opaque=true
	if victory_flyby!=null and victory_flyby.active and state==State.DEPARTING and not restart_confirmation:opaque=true
	var viewport:=get_viewport()
	if viewport.disable_3d!=opaque:viewport.disable_3d=opaque

func _can_choose_copilot() -> bool:
	return not cpu_demo.active and not restart_confirmation and state==State.MENU

func _set_copilot_enabled(enabled: bool) -> void:
	if not _can_choose_copilot():return
	copilot_enabled=enabled
	hud.queue_redraw()

func _set_player_invulnerable(enabled: bool, apply_to_run: bool = false) -> void:
	# Setting a mode does not restart, respawn, heal, clear bullets or alter charge.
	player_invulnerable=enabled
	if apply_to_run:
		run_invulnerable=enabled
		run_invulnerable_used=run_invulnerable_used or enabled
	hud.queue_redraw()

func _rebuild_stage_scenery() -> void:
	for child in get_children():
		if child is WorldEnvironment:child.environment.background_color=Color("398bb5")
	for chunk in chunks:
		if is_instance_valid(chunk): chunk.free()
	chunks=Scenery.build(self)
	Scenery.Ambient.set_impacts(chunks, visual_controls.enabled("impacts"))
	if state==State.MENU:
		for child in get_children():
			if child is WorldEnvironment:child.environment.background_color=Color("398bb5")
	preload("res://visual_atmosphere.gd").apply_stage(self)
	_scroll_ground(0)
	visual_controls.apply(self)

func _finish_stage() -> void:
	if stage_finished: return
	stage_finished=true
	rewards.force_collect(self)
	var result: Dictionary=stage_metrics.finish()
	score+=stage_metrics.claim_perfect_bonus()
	result.merge({"stage":stage_index,"seconds":stage_time,"score":score,"kills":kills,"lives":lives,"power":power,"reward_score":rewards.collected_score,"enemy_history":enemy_history.duplicate(true)},true)
	result.robot_core_kill=robot_core_kill
	result.robot_core_summary=RobotCore.summary(self)
	if cpu_demo.active:cpu_demo.stage_finished(self,result)
	stage_results.append(result)
	state=State.STAGE_CLEAR
	if cpu_demo.active:cpu_demo.finish(self,"演示完成 · 破晓海岸")
	player.visible=false
	_clear_input()
	sfx("victory",-4)
	if showcase!=null:
		showcase.show_victory({"stage_results":stage_results.duplicate(true),"score":score,"kills":kills,"grazes":grazes,"lives":lives},9)

func _clear_dynamic() -> void:
	gameplay_view.cancel_transition(self)
	_cancel_victory_flyby()
	_cancel_focus()
	CombatVisuals.reset()
	if is_instance_valid(selective_combat_fx):selective_combat_fx.clear()
	for e in enemies:
		if is_instance_valid(e.node): e.node.queue_free()
	for target in scenery_targets:
		if is_instance_valid(target.node): target.node.queue_free()
	scenery_targets.clear()
	for d in debris:
		if is_instance_valid(d.node): d.node.queue_free()
	if is_instance_valid(boss): boss.queue_free()
	boss = null
	enemies.clear()
	bullets.clear()
	lasers.clear()
	if audio_runtime!=null: audio_runtime.stop_boss_lasers()
	shots.clear()
	drops.clear()
	particles.clear()
	telegraphs.clear()
	rings.clear()
	debris.clear()

func _process(delta: float) -> void:
	gameplay_view.restore_render_context(self)
	visual_controls.sync(self)
	performance_overlay.tick(self)
	profile_hud_us=0
	profile_pilot_us=0
	profile_view_us=0
	profile_steps=0
	# View changes and visual comparisons are presentation-only holds. Discard
	# their wall time before CPU, accumulator, cooldown or combat ticks.
	if gameplay_view.transitioning or visual_controls.open:
		if audio_runtime!=null: audio_runtime.stop_boss_lasers()
		gameplay_view.update_presentation(self,clampf(delta,0.0,MAX_FRAME_CATCHUP))
		_update_render_activity()
		hud.queue_redraw()
		return
	result_ui.synchronize(self) # UI page cleanup only; no simulation advancement.
	# This wall-clock presentation suspends one pending departure step. Neither
	# CPU shell nor simulation clocks advance while the aircraft passes.
	if _tick_victory_flyby(delta):return
	if cpu_demo.active:
		cpu_demo.tick_shell(self,clampf(delta,0.0,MAX_FRAME_CATCHUP))
	var profile_begin: int=Time.get_ticks_usec()
	profile_bullet_us=0;profile_shots_us=0
	var dt := clampf(delta,0.0,MAX_FRAME_CATCHUP)
	# Every combat step is exactly 60 Hz. Remainders are retained, never run as
	# fractional collision steps. Stalls retain the existing bounded grace.
	var fixed_simulation: bool=state in [State.PLAYING,State.BOSS_DEFEAT,State.DEPARTING,State.LAUNCHING] and not restart_confirmation
	var fixed_ticks := 0
	if fixed_simulation:
		simulation_accumulator+=dt
		fixed_ticks=int(floor((simulation_accumulator+.0000001)/SIMULATION_STEP))
		dt=fixed_ticks*SIMULATION_STEP
		simulation_accumulator=maxf(0.0,simulation_accumulator-dt)
	elif state==State.PAUSED or restart_confirmation:
		simulation_accumulator=0.0
	_update_render_activity()
	if restart_confirmation:
		if audio_runtime!=null: audio_runtime.stop_boss_lasers()
		clock += dt
		hud.queue_redraw()
		return
	var remaining := dt
	var effects_dt := 0.0
	while fixed_ticks>0 if fixed_simulation else remaining>.000001:
		var step := SIMULATION_STEP if fixed_simulation else minf(remaining,SIMULATION_STEP)
		fixed_ticks-=1
		profile_steps+=1
		camera.h_offset=0.0;camera.v_offset=0.0
		clock += step
		var effect_step: float=step*manual_world_scale if fixed_simulation else step
		if state == State.PLAYING:
			focus_protected_step=graze_focus.active_age>=0.0
			focus_burst.prepare_step(self,step*manual_world_scale)
			var world_scale: float=minf(manual_world_scale,graze_focus.advance(step*manual_world_scale,camera,Vector3(player_pos.x,1.25,player_pos.y)))
			player_real_step=step
			_tick_game(step*world_scale)
			if audio_runtime!=null: audio_runtime.sync_boss_lasers(lasers,state==State.PLAYING,world_scale,boss_transform,boss_transform_total)
			# Movement may cross the zoom taper during this substep. Recenter from
			# the current hero without advancing focus/cooldown a second time.
			graze_focus.refresh_view(camera,Vector3(player_pos.x,1.25,player_pos.y))
			player_real_step=-1.0
			focus_protected_step=false
			charge_outline.set_armed(graze_focus.is_full() and respawn<=0)
			charge_outline.tick(step)
			_tick_unit_cards(step)
			effect_step=step*world_scale
		elif state==State.LAUNCHING:
			_tick_launch(step*manual_world_scale)
		elif state==State.BOSS_DEFEAT:
			charge_outline.tick(step) # Visual fade continues after the final hit.
			_tick_boss_defeat(step*manual_world_scale,step)
		elif state==State.DEPARTING:
			charge_outline.tick(step)
			_tick_departure(step*manual_world_scale)
		elif state in [State.MENU,State.STAGE_CLEAR] and not restart_confirmation:
			if showcase!=null and not settings_open: showcase.tick(step)
		if departure_completion_pending:
			departure_pending_effect_step=effect_step
			break
		if state!=State.PAUSED:_tick_effects(effect_step)
		effects_dt+=effect_step
		remaining -= step
	if state != State.PAUSED:
		toast_timer = maxf(0,toast_timer-dt)
		flash = maxf(0,flash-dt*1.8)
		shake = maxf(0,shake-dt*1.3)
	# Keep the board still in the headset, including boss impacts.
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	profile_simulation_us=Time.get_ticks_usec()-profile_begin
	var view_begin := Time.get_ticks_usec()
	gameplay_view.update_presentation(self,dt) # Render-only far-field materials; no simulation data.
	profile_view_us=Time.get_ticks_usec()-view_begin
	hud.queue_redraw()

func _tick_game(dt: float) -> void:
	if dt<=0.0:
		_move_player(maxf(player_real_step,0.0))
		_tick_frozen_contacts()
		return
	DynamicRank.tick(self,dt)
	stage_time += dt
	campaign_time += dt
	invulnerable = maxf(0, invulnerable-dt)
	player_contact_cooldown = maxf(0.0,player_contact_cooldown-dt)
	respawn = maxf(0,respawn-dt)
	hit_sound_cooldown = maxf(0,hit_sound_cooldown-dt)
	_scroll_ground(dt)
	_move_player(player_real_step if player_real_step>0.0 else dt)
	if not boss_dead and not focus_burst.tick(self,player_real_step*manual_world_scale if player_real_step>0.0 else dt):
		fire_timer -= dt
		if fire_timer <= 0 and respawn <= 0:
			_fire_player()
			fire_timer += FIRE_INTERVAL
	stage_label = CampaignEncounters.chapter(stage_time)
	if stage_time < stage_length:
		while encounter_cursor<encounter_events.size() and float(encounter_events[encounter_cursor].at)<=stage_time:
			_spawn_authored(encounter_events[encounter_cursor])
			encounter_cursor += 1
		while scenery_cursor<scenery_schedule.size() and float(scenery_schedule[scenery_cursor].at)<=stage_time:
			_spawn_scenery_target(scenery_schedule[scenery_cursor])
			scenery_cursor+=1
		if stage_time>=stage_length-2.0:
			# Deliberate quiet runway before the boss warning, not leftover attrition.
			bullets.clear()
			lasers.clear()
			if audio_runtime!=null: audio_runtime.stop_boss_lasers()
			encounter_label = "重新集结"
	elif not warning_played:
		_clear_scenery_targets("escaped")
		warning_played = true
		warning_timer = 4.1
		sfx("boss_alert",-5)
		bullets.clear()
		lasers.clear()
		if audio_runtime!=null: audio_runtime.stop_boss_lasers()
		toast_timer = 0
	if warning_timer > 0:
		warning_timer -= dt
		if warning_timer <= 0 and not boss_spawned: _spawn_boss()
	if boss_spawned and not boss_dead:
		RobotCore.tick(self,dt,player_real_step if player_real_step>0.0 else dt)
		_tick_boss(dt)
		_apply_robot_attack_pose(dt)
	_tick_enemies(dt)
	_tick_scenery_targets(dt)
	var profile_tick: int=Time.get_ticks_usec()
	_tick_shots(dt)
	profile_shots_us+=Time.get_ticks_usec()-profile_tick
	profile_tick=Time.get_ticks_usec()
	_tick_bullets(dt)
	profile_bullet_us+=Time.get_ticks_usec()-profile_tick
	_tick_lasers(dt)
	_tick_drops(dt)
	CombatVisuals.tick(dt)
	rewards.tick(self,dt)
	max_bullet_count = maxi(max_bullet_count, bullets.size())
	max_enemy_count = maxi(max_enemy_count, enemies.size())

func _scroll_ground(_dt: float) -> void:
	Scenery.tick(chunks,stage_time)

func _move_player(dt: float) -> void:
	player_motion_from=player_pos
	player_motion_ready=true
	if player_entry_remaining>0.0:
		player_entry_remaining=maxf(0.0,player_entry_remaining-dt)
		var u: float=smoothstep(0.0,1.0,1.0-player_entry_remaining/PLAYER_ENTRY_DURATION)
		player_pos=Vector2(0,lerpf(10.1,6.6,u))
		player_target=Vector2(0,6.6)
		player.position=Vector3(player_pos.x,1.25,player_pos.y)
		player.rotation=Vector3.ZERO
		player.visible=true
		return
	var input_dir := Vector2.ZERO
	if held_keys.get(KEY_LEFT,false) or held_keys.get(KEY_A,false): input_dir.x -= 1
	if held_keys.get(KEY_RIGHT,false) or held_keys.get(KEY_D,false): input_dir.x += 1
	if held_keys.get(KEY_UP,false) or held_keys.get(KEY_W,false): input_dir.y -= 1
	if held_keys.get(KEY_DOWN,false) or held_keys.get(KEY_S,false): input_dir.y += 1
	if cpu_demo.active:
		var pilot_begin := Time.get_ticks_usec()
		input_dir=cpu_demo.direction(self,dt)
		profile_pilot_us+=Time.get_ticks_usec()-pilot_begin
		player_target=player_pos+input_dir*8.1*dt
	elif input_dir.length_squared() > 0:
		player_target = player_pos + input_dir.normalized() * (3.8 if held_keys.get(KEY_SHIFT,false) else 8.1) * dt
	var direct: bool=cpu_demo.active or input_dir.length_squared()>0
	var correction:=Vector2.ZERO
	if run_copilot_used and not cpu_demo.active:
		correction=player_copilot.correction(self,dt,player_target,direct)
	var follow: float=1.0 if direct else 1.0-exp(-dt*42)
	player_target+=correction/follow
	player_target.x = clampf(player_target.x,-HALF_WIDTH,HALF_WIDTH)
	player_target.y = clampf(player_target.y,PLAYER_MIN_Z,PLAYER_MAX_Z)
	var old := player_pos
	# Near-immediate relative follow, 35 ms smoothing with no release drift.
	if direct:
		player_pos = player_target
	else:
		player_pos = player_pos.lerp(player_target,1.0-exp(-dt*42))
	if correction!=Vector2.ZERO:
		player_target-=correction/follow-correction
	player_vel = (player_pos-old)/maxf(dt,.001)
	if cpu_demo.active:cpu_demo.motor_peak=maxf(cpu_demo.motor_peak,player_vel.length())
	player.position = Vector3(player_pos.x,1.25+sin(clock*5.0)*.025,player_pos.y)
	flight.tick(dt,player,player_vel,clock,.78 if focus_burst.eligible(self) else 0.0)
	player.visible = respawn <= 0 # The protective HUD arc indicates invulnerability.

func _fire_player() -> void:
	var level: int=clampi(power,1,max_power())
	var gain: float=PlayerFirepower.gain(level)
	var damage: float=(1.65 if level>=4 else 1.2)*gain
	for offset in [-.15,.15]:
		shots.append({"pos":player_pos+Vector2(offset,-.52),"vel":Vector2(0,-23),"damage":damage,"width":.075 if level>=4 else .055,"type":3 if level>=4 else 0,"visual_width":(2.35 if level==5 else (1.7 if level>=4 else 1.0))})
	if level>=2:
		for side in [-1,1]:
			shots.append({"pos":player_pos+Vector2(side*.40,-.03),"vel":Vector2(-side*.10,-22),"damage":.45*gain,"width":.07,"type":1,"visual_width":(1.65 if level==5 else 1.0)})
	if level>=3:
		var pairs: int=1 if level<4 else (2 if level==4 else 3)
		for side in [-1,1]:
			for lane in range(pairs):
				var spread: float=.19
				var fan: float=2.8+.7*lane
				shots.append({"pos":player_pos+Vector2(side*(.64+spread*lane),.2+.12*lane),"vel":Vector2(side*fan,-18),"damage":.45*gain/pairs,"width":.11,"type":2,"visual_width":(1.55 if level==5 else (1.16 if level>=4 else 1.0))})
	if level>=5:
		for side in [-1,1]:
			shots.append({"pos":player_pos+Vector2(side*(.80),0),"vel":Vector2(side*(.8),-21),"damage":.45*gain,"width":.08,"type":4,"visual_width":2.35})
	shots_fired += 1
	var sound_key := "shot"+str(mini(3,level))
	if not muted and sounds.has(sound_key):
		cosmetic_rng.randf_range(.96,1.04) # Cosmetic stream only; pitch is fixed.
		audio_runtime.play_shot(sound_key,-20 if level<3 else -18,.50)

# V31 authored, finite passive facilities. They use the exact ground-scroll
# distance, normal hit/explosion/audio/reward systems, and never enter the
# ordinary-enemy spawn cap or attack scheduler.
func _spawn_scenery_target(spec: Dictionary) -> void:
	if scenery_targets.size()>=18: return # All authored groups are <=6 residents.
	var node: Node3D=SceneryTargets.create(str(spec.kind))
	aircraft_layer.add_child(node)
	var pos: Vector2=spec.pos
	node.position=Vector3(pos.x,.04,pos.y)
	CombatVisuals.register_actor(node)
	var target: Dictionary=spec.duplicate(true)
	target.node=node
	target.pos=pos
	target.spawn=pos
	target.born=stage_time
	target.max_hp=float(spec.hp)
	target.age=0.0
	scenery_targets.append(target)
	max_scenery_count=maxi(max_scenery_count,scenery_targets.size())

func _record_scenery_target(target: Dictionary, outcome: String) -> void:
	scenery_history.append({"id":target.id,"metric_id":target.get("metric_id",""),"kind":target.kind,"group":target.group,"born":target.born,"age":target.age,"hp":target.max_hp,"outcome":outcome,"reward_count":target.reward_count,"reward_value":target.reward_value})

func _clear_scenery_targets(outcome: String) -> void:
	for target in scenery_targets:
		_record_scenery_target(target,outcome)
		CombatVisuals.clear_actor(target.node)
		if is_instance_valid(target.node): target.node.queue_free()
	scenery_targets.clear()

func _tick_scenery_targets(dt: float) -> void:
	for i in range(scenery_targets.size()-1,-1,-1):
		var target: Dictionary=scenery_targets[i]
		target.age+=dt
		target.pos.y=target.spawn.y+_ground_distance(stage_time)-_ground_distance(float(target.born))
		target.node.position=Vector3(target.pos.x,.04,target.pos.y)
		if target.pos.y>12.8:
			_record_scenery_target(target,"escaped")
			CombatVisuals.clear_actor(target.node)
			target.node.queue_free()
			scenery_targets.remove_at(i)

func _damage_scenery_target(index: int, amount: float, impact: bool = true) -> float:
	if index<0 or index>=scenery_targets.size() or amount<=0.0 or not is_finite(amount): return 0.0
	var target: Dictionary=scenery_targets[index]
	if float(target.hp)<=0.0 or not is_instance_valid(target.node): return 0.0
	var before: float=float(target.hp)
	target.hp=maxf(0.0,before-amount)
	CombatVisuals.on_hit(target.node)
	if impact: _impact(target.pos,float(target.get("roof_height",.55))+.04,false)
	var applied: float=before-float(target.hp)
	if target.hp<=0.0: _destroy_scenery_target(index)
	return applied

func _destroy_scenery_target(index: int) -> void:
	if index<0 or index>=scenery_targets.size(): return
	var target: Dictionary=scenery_targets[index]
	# Metrics is also the once-only reward seal, even if a stale caller presents
	# the same authored target twice. Escape/cleanup never grants either.
	var accepted: bool=stage_metrics.record_destroy(str(target.get("metric_id","")))
	_record_scenery_target(target,"destroyed" if accepted else "duplicate")
	if accepted:
		kills+=1
		rewards.burst(target.pos,int(target.reward_count),int(target.reward_value),"scenery_"+str(target.metric_id))
		_explode(target.pos,.85 if float(target.max_hp)<10.0 else 1.05,false)
		cosmetic_rng.randf_range(.88,1.2) # Cosmetic stream only.
		sfx("explosion" if float(target.max_hp)<10.0 else "explosion_medium",-12,1.0)
		shake=maxf(shake,.13)
	CombatVisuals.clear_actor(target.node)
	target.node.queue_free()
	scenery_targets.remove_at(index)

func _spawn_authored(spec: Dictionary) -> void:
	_spawn_enemy(str(spec.kind),spec.pos,float(spec.hp),1.9,0,bool(spec.drop),spec)

func _spawn_enemy(kind: String, pos: Vector2, hp: float, speed: float, movement: int, drop: bool = false, authored: Dictionary = {}) -> void:
	if enemies.size()>=CampaignEncounters.MAX_ENEMIES:
		rejected_enemy_spawns+=1
		return
	var node := Models.create(kind)
	aircraft_layer.add_child(node)
	var ground := CampaignInfo.ground(kind)
	GroundWeapons.attach(node,kind)
	CombatVisuals.register_actor(node,false)
	GroundSupport.attach(node,kind)
	node.rotation.y = PI
	node.scale=Vector3.ONE*ENEMY_VISUAL_SCALE
	node.position = Vector3(pos.x,.02 if ground else 1.25,pos.y)
	var route := str(authored.get("route","ground" if ground else "straight"))
	var fire_times: Array = authored.get("fire_times",[2.6])
	enemies.append({"node":node,"metric_id":authored.get("metric_id",""),"kind":kind,"pos":pos,"spawn":pos,"previous":pos,"origin_x":pos.x,"hp":hp,"max_hp":hp,"speed":speed,"movement":movement,"route":route,"side":authored.get("side",signf(pos.x)),"lifetime":authored.get("lifetime",11.8 if ground else 7.2),"age":0.0,"fire":0.0,"fire_times":fire_times.duplicate(),"fire_warnings":authored.get("fire_warnings",[]).duplicate(),"shot_cursor":0,"drop":drop,"ground":ground,"radius":.56 if CampaignInfo.fighter(kind) else .66,"hit":0.0,"pattern":authored.get("pattern",0),"role":authored.get("role","aim"),"gap_x":authored.get("gap_x",0.0),"warning":authored.get("warning",.72),"encounter":authored.get("encounter",""),"fired":0,"warned":false,"warning_started_age":-1.0,"seed":0.0,"born":stage_time,"attack_skipped":0,"locked_aim":Vector2.DOWN,"shot_log":[],"skip_reasons":[],"identify":not seen_kinds.has(kind),"formation":authored.get("formation",{}).duplicate(true)})
	AircraftAttitude.initialize(enemies[-1],CampaignEncounters.velocity_at(enemies[-1],0.0))
	CampaignEncounters.SilentAir.initialize(enemies[-1])
	seen_kinds[kind]=true
	appearance_counts[kind]=int(appearance_counts.get(kind,0))+1
	wave_index += 1
	encounter_label = str(authored.get("encounter","补给编队" if drop else ("地面阵线" if ground else "航线 %02d"%wave_index)))

func _tick_unit_cards(dt: float) -> void:
	# A contact plate belongs to one visible aircraft/vehicle, never a reusable
	# kind label. It follows that body and retires after death/exit without
	# switching to another formation member or retaining a Node reference.
	for index in range(unit_cards.size()-1,-1,-1):
		var card: Dictionary=unit_cards[index]
		var target: Dictionary={}
		for enemy in enemies:
			if is_instance_valid(enemy.node) and enemy.node.get_instance_id()==int(card.get("node_id",-1)):
				target=enemy
				break
		if not target.is_empty() and absf(target.pos.x)<5.8 and target.pos.y<11.3:
			card.pos=target.pos
		else:
			card.dead_time=float(card.get("dead_time",0.0))+dt
			if index>0 or card.dead_time>=.16:
				unit_cards.remove_at(index)
				continue
		if index==0:
			card.age+=dt
			if card.age>=card.duration: unit_cards.remove_at(index)

func _enemy_firing_distance(e: Dictionary) -> float:
	return (float(e.get("r18_distance_at_warning",3.2)) if bool(e.get("warned",false)) else DynamicRank.firing_distance(self))

func _can_enemy_fire(e: Dictionary) -> bool:
	if e.ground and not GroundWeapons.can_fire(self,e): return false
	return absf(e.pos.x)<5.25 and e.pos.y>-8.8 and e.pos.y<1.0 and e.pos.distance_to(player_pos)>=_enemy_firing_distance(e) and warning_timer<=0 and not boss_dead and respawn<=0 and stage_time<stage_length-2.0

func _record_enemy(e: Dictionary, outcome: String) -> void:
	enemy_history.append({"kind":e.kind,"born":e.born,"age":e.age,"lifetime":e.lifetime,"fired":e.fired,"scheduled":e.fire_times.size(),"skipped":e.attack_skipped,"outcome":outcome,"route":e.route,"hp":e.max_hp,"supported":bool(e.node.get_meta("supported_land_unit",false)),"shot_log":e.shot_log,"skip_reasons":e.skip_reasons})

func _tick_enemies(dt: float) -> void:
	for i in range(enemies.size()-1,-1,-1):
		var e: Dictionary = enemies[i]
		e.age += dt
		e.hit = maxf(0,e.hit-dt)
		if str(e.get("ram_state",""))=="entry":
			CampaignEncounters.SilentAir.update(self,e,CampaignEncounters.position_at(e,e.age),CampaignEncounters.position_at(e,e.age+CampaignEncounters.SilentAir.CUE_SECONDS))
		if e.age>=float(e.lifetime):
			_record_enemy(e,"exit")
			e.node.queue_free()
			enemies.remove_at(i)
			continue
		e.previous=e.pos
		e.pos=CampaignEncounters.position_at(e,e.age)
		if e.kind in ["t72","s300"]:
			e.pos.y=e.spawn.y+_ground_distance(stage_time)-_ground_distance(e.born)
		if not announced_kinds.has(e.kind) and screen_pos(e.pos).y>=145.0 and absf(e.pos.x)<5.25:
			announced_kinds[e.kind]=true
			unit_cards.append({"kind":e.kind,"age":0.0,"duration":2.15,"node_id":e.node.get_instance_id(),"pos":e.pos,"height":.02 if e.ground else 1.25,"dead_time":0.0,"below":screen_pos(e.pos,.02 if e.ground else 1.25).y<240.0})
		var velocity: Vector2=(e.pos-e.previous)/maxf(dt,.001)
		Models.animate_actor(e.node,e.age)
		e.node.position=Vector3(e.pos.x,.02 if e.ground else 1.25,e.pos.y)
		AircraftAttitude.tick_campaign(e,velocity,dt)
		if e.ground: GroundWeapons.update(self,e,dt)
		if int(e.shot_cursor)<e.fire_times.size():
			var next_shot: float=float(e.fire_times[int(e.shot_cursor)])
			var cue: float=float(e.get("warning",.72))
			if int(e.shot_cursor)<e.fire_warnings.size(): cue=float(e.fire_warnings[int(e.shot_cursor)])
			if e.age>=next_shot-cue and not e.warned and _can_enemy_fire(e):
				e.warned=true
				e.r18_rank_at_warning=DynamicRank.value(self)
				e.r18_distance_at_warning=DynamicRank.firing_distance(self)
				e.warning_started_age=e.age
				e.locked_target=player_pos
				var cue_spec: Dictionary=CampaignEncounters.NormalPatterns.Compositions.definition(int(e.pattern))
				var cue_target: Vector2=CampaignEncounters.NormalPatterns.Compositions.target_for(self,e,cue_spec)
				e.locked_aim=(cue_target-e.pos).normalized()
				telegraphs.append({"pos":e.pos,"angle":(cue_target-e.pos).angle(),"life":cue,"max":cue,"type":"ring" if e.role in ["gap","sector"] else "fan","width":.65,"gap_x":e.gap_x,"gap_width":2.7})
				if e.ground: GroundWeapons.bind_warning(self,e,telegraphs[-1])
			if e.age>=next_shot:
				if _can_enemy_fire(e) and e.warned and e.age-float(e.warning_started_age)>=cue-.08:
					# A moving emitter must aim from its actual firing position at
					# the warned world-space target, not reuse an obsolete vector.
					if str(e.role) not in ["sector","gap","broadside"]: e.locked_target=player_pos
					e.locked_aim=enemy_aim(e,GroundWeapons.origin(self,e) if e.ground else Vector2(e.pos))
					var before_bullets: int=bullets.size()
					_enemy_fire(e)
					var emitted: bool=bullets.size()>before_bullets
					e.shot_log.append({"age":e.age,"pos":e.get("muzzle_pos",e.pos) if e.ground else e.pos,"player":player_pos,"target":e.get("locked_target",player_pos),"direction":e.locked_aim,"emitted":emitted,"cue_seconds":cue})
					if emitted: e.fired+=1
					else:
						e.attack_skipped+=1
						e.skip_reasons.append({"age":e.age,"budget":true})
				else:
					e.attack_skipped+=1
					e.skip_reasons.append({"age":e.age,"near":e.pos.distance_to(player_pos)<_enemy_firing_distance(e),"behind":e.pos.y>=player_pos.y-2.5,"off_region":e.pos.y<=-8.8 or e.pos.y>=1.0,"recovery":respawn>0,"warning":warning_timer>0,"incomplete_warning":not e.warned or e.age-float(e.warning_started_age)<cue-.08})
				e.shot_cursor+=1
				e.warned=false
		if e.pos.distance_to(player_pos)<.36 and not e.ground: _hit_player_contact("air",str(e.kind))

func enemy_aim(e: Dictionary, origin: Vector2) -> Vector2:
	var target: Vector2=e.get("locked_target",player_pos)
	return (target-origin).normalized()

func _rank_speed_for_enemy(e: Dictionary) -> float:
	# Complete warning owns its speed snapshot; pickups cannot retune it mid-cue.
	return DynamicRank.speed_multiplier(float(e.get("r18_rank_at_warning",DynamicRank.value(self))))

func _enemy_fire(e: Dictionary) -> void:
	if e.ground: GroundWeapons.fire(self,e)
	else: CampaignEncounters.enemy_fire(self,e)

func _projectile_limit() -> int:
	return 640 if boss_spawned else CampaignEncounters.MAX_STAGE_BULLETS

func _bullet(pos: Vector2, velocity: Vector2, radius: float, type: int, curve: float=0.0) -> void:
	# Allocation helper. Formal emitters must pass the registry adapter validator.
	if type < 0 or type > 3:
		push_error("Uncatalogued legacy projectile type rejected: " + str(type))
		return
	if bullets.size() >= _projectile_limit():
		rejected_bullets+=1
		return
	# Speeds are in world units per second.
	bullets.append({"pos":pos,"vel":velocity,"radius":radius,"type":type,"age":0.0,"grazed":false,"curve":curve})
	if shot_totals_enabled: enemy_shots_total+=1

func _record_laser_emission(beam: Dictionary) -> void:
	if bool(beam.get("shot_counted",false)): return
	beam.shot_counted=true
	if shot_totals_enabled: enemy_shots_total+=1

func _damage_focus_beam(contact: Dictionary, amount: float) -> float:
	# FocusBurst owns dedicated contact FX. Do not call ordinary _impact here.
	if state!=State.PLAYING or respawn>0.0 or boss_dead or boss_transform>0.0 or restart_confirmation:
		return 0.0
	if amount<=0.0 or not is_finite(amount): return 0.0
	if str(contact.kind)=="scenery":
		var index: int=int(contact.index)
		if index<0 or index>=scenery_targets.size(): return 0.0
		if not is_instance_valid(scenery_targets[index].node) or scenery_targets[index].node.get_instance_id()!=int(contact.node_id): return 0.0
		return _damage_scenery_target(index,amount,false)
	if str(contact.kind)=="enemy":
		var index: int=int(contact.index)
		if index<0 or index>=enemies.size(): return 0.0
		var enemy: Dictionary=enemies[index]
		if not is_instance_valid(enemy.node) or enemy.node.get_instance_id()!=int(contact.node_id): return 0.0
		var before: float=maxf(0.0,float(enemy.hp))
		enemy.hp=float(enemy.hp)-maxf(0.0,amount)
		enemy.hit=.06
		CombatVisuals.on_hit(enemy.node)
		var applied: float=minf(before,amount)
		if enemy.hp<=0.0: _destroy_enemy(index)
		return applied
	if str(contact.kind)=="boss":
		if not boss_spawned or boss_time<=2.0 or not is_instance_valid(boss) or boss.get_instance_id()!=int(contact.node_id): return 0.0
		var floor_hp: float=boss_health*.68 if boss_phase==0 else (boss_health*.34 if boss_phase==1 else 0.0)
		if boss_hp<=floor_hp:
			_cancel_focus(true)
			return 0.0
		var applied: float=RobotCore.damage(self,amount,bool(contact.get("robot_core",false)),"focus_beam")
		CombatVisuals.on_hit(boss,CombatVisuals.phase_health_ratio(boss_hp,boss_health,boss_phase))
		if boss_hp<=0.0:
			_destroy_boss()
		elif boss_hp<=floor_hp+.000001:
			# No extra beam slices can leak through a pending phase transition.
			_cancel_focus(true)
		return applied
	return 0.0

func _boss_collision_scale() -> float:
	return 1.0

func _boss_hit_trace(from: Vector2, to: Vector2, radius: float, result: Dictionary) -> void:
	result.robot_core=false
	var scale: float=_boss_collision_scale()
	if not is_instance_valid(boss):result.hit=false;return
	var pivot: Vector2=BossGeometry.project_world(self,boss.global_position)
	BossGeometry.trace_into(self,pivot+(from-pivot)/scale,pivot+(to-pivot)/scale,radius/scale,result)
	if bool(result.get("hit",false)):result.pos=pivot+(Vector2(result.pos)-pivot)*scale
	var core_contact: Dictionary=RobotCore.trace(self,from,to,radius)
	# The opened chest aperture is a dedicated channel through this robot's
	# projected body silhouette; its pelvis must not mask the now-upright core.
	# Core.trace already enforces the live open circle. External nearest targets
	# remain authoritative in the caller; closed/circle-miss body hits are unchanged.
	var approaches_chest_front: bool=to.y<from.y-.000001
	if not core_contact.is_empty() and (approaches_chest_front or not bool(result.get("hit",false)) or float(core_contact.t)<=float(result.t)):
		result.merge(core_contact,true)

func boss_target_polygons() -> Array[PackedVector2Array]:
	var polygons: Array[PackedVector2Array]=[]
	if not is_instance_valid(boss):return polygons
	var cache: Dictionary=BossGeometry.refresh(self)
	var scale: float=_boss_collision_scale()
	var pivot: Vector2=BossGeometry.project_world(self,boss.global_position)
	for part in cache.get("parts",[]):
		if not part.visible:continue
		for piece in part.pieces:
			var polygon:=PackedVector2Array()
			for point in piece.polygon:polygon.append(pivot+(point-pivot)*scale)
			polygons.append(polygon)
	return polygons

func _tick_shots(dt: float) -> void:
	# Refresh after the current pose, including each bounded simulation substep.
	if boss_spawned and not boss_dead and is_instance_valid(boss):BossGeometry.prepare(self)
	for i in range(shots.size()-1,-1,-1):
		var s: Dictionary = shots[i]
		if s.type==2:
			var target := Vector2(s.pos.x,-20)
			var nearest := 1000.0
			if boss_spawned and not boss_dead: target = boss_pos
			else:
				for e in enemies:
					if e.pos.y < s.pos.y and e.pos.distance_squared_to(s.pos)<nearest:
						nearest = e.pos.distance_squared_to(s.pos)
						target = e.pos
			var desired: Vector2 = (target-s.pos).normalized()*19
			s.vel = s.vel.lerp(desired,minf(dt*3.6,1))
		var previous: Vector2 = s.pos
		var shot_dt: float=(player_real_step if player_real_step>0.0 else dt) if s.get("burst",false) else dt
		s.pos += s.vel*shot_dt
		var hit := false
		for j in range(enemies.size()-1,-1,-1):
			var e: Dictionary = enemies[j]
			var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(e.pos,previous,s.pos)
			if nearest.distance_squared_to(e.pos) < float(e.radius)*float(e.radius):
				e.hp=float(e.hp)-maxf(0.0,float(s.damage))
				e.hit = .06
				CombatVisuals.on_hit(e.node)
				_impact(s.pos,1.0,not bool(e.ground))
				hit = true
				if e.hp <= 0: _destroy_enemy(j)
				break
		if not hit and boss_spawned and not boss_dead and boss_time>2:
			_boss_hit_trace(previous,s.pos,float(s.get("width",.055))*.5,boss_shot_contact)
			if bool(boss_shot_contact.get("hit",false)):
				var rejected_core: bool=bool(boss_shot_contact.get("robot_core",false)) and RobotCore.is_open(self)
				if boss_transform<=0:
					var applied: float=RobotCore.damage(self,float(s.damage),bool(boss_shot_contact.get("robot_core",false)),"projectile",{"pos":boss_shot_contact.get("pos",s.pos),"vel":s.vel,"type":s.type,"visual_width":s.get("visual_width",1.0),"power_tier":s.get("power_tier",0)})
					if applied>0.0:CombatVisuals.on_hit(boss,CombatVisuals.phase_health_ratio(boss_hp,boss_health,boss_phase))
				# A rejected round shows its ricochet, never a success-like fireball.
				if not rejected_core:_impact(s.pos,1.0,_boss_fx_airborne())
				hit = true
				if boss_hp<=0:
					_destroy_boss()
					return
		if not hit:
			# Keep aerial combat priority. Facilities are passive ground targets;
			# they do not stop enemy bullets or collide with the player's aircraft.
			for j in range(scenery_targets.size()-1,-1,-1):
				var target: Dictionary=scenery_targets[j]
				var near: Vector2=Geometry2D.get_closest_point_to_segment(target.pos,previous,s.pos)
				if near.distance_squared_to(target.pos)<float(target.radius)*float(target.radius):
					_damage_scenery_target(j,float(s.damage))
					hit=true
					break
		if hit or s.pos.y < float(s.get("far_z",-13.0)) or absf(s.pos.x)>8:
			shots.remove_at(i)

func _impact(pos: Vector2, height: float=1.0,airborne: bool=true) -> void:
	if is_instance_valid(selective_combat_fx):selective_combat_fx.impact(pos,height,airborne)
	if mr_quality == 1 and particles.size()<128:
		particles.append({"pos":pos,"vel":Vector2(cosmetic_rng.randf_range(-1.5,1.5),cosmetic_rng.randf_range(-2,2)),"life":.16,"max":.16,"size":cosmetic_rng.randf_range(.025,.06),"color":Color("dffff2"),"height":height})
	if hit_sound_cooldown<=0:
		sfx("hit",-19,cosmetic_rng.randf_range(.85,1.18))
		hit_sound_cooldown=.065

static func explosion_cue(kind: String) -> String:
	# Immutable authored classes, never the damaged enemy's current HP.
	if CampaignInfo.ground(kind): return "enemy_explosion_ground"
	if CampaignInfo.heavy(kind): return "enemy_explosion_air"
	if CampaignInfo.fighter(kind): return "enemy_explosion_small"
	return "explosion" # Unknown/other uses retain the original sound.

func _boss_explosion_audio() -> void:
	sfx("boss_explosion_high",-10.0,1.5)
	sfx("big_explosion",-7.0,.5)

func _destroy_enemy(index: int) -> void:
	var e: Dictionary = enemies[index]
	_record_enemy(e,"destroyed")
	stage_metrics.record_destroy(str(e.get("metric_id","")))
	score += 150 if e.ground else (100 if CampaignInfo.fighter(e.kind) else 220)
	kills += 1
	var reward_kind: String="ground" if e.ground else ("heavy" if CampaignInfo.heavy(e.kind) else ("fighter" if e.drop else ""))
	if not reward_kind.is_empty():
		reward_serial+=1
		rewards.burst_kind(e.pos,reward_kind,"enemy_%d"%reward_serial)
	_explode(e.pos,.9 if CampaignInfo.fighter(e.kind) else 1.2,not bool(e.ground))
	if e.drop: _drop_power(e.pos)
	e.node.queue_free()
	enemies.remove_at(index)
	cosmetic_rng.randf_range(.88,1.2) # Cosmetic stream only.
	sfx(explosion_cue(str(e.kind)),-12,1.0)
	shake = maxf(shake,.13)

func _tick_bullets(dt: float) -> void:
	for i in range(bullets.size()-1,-1,-1):
		var b: Dictionary = bullets[i]
		var previous: Vector2=b.pos
		var moving: bool=b.has("campaign_motion") and str(b.campaign_motion.motion)!="straight"
		if moving: CampaignProjectiles.Motion.prepare(b,b.campaign_motion,dt)
		var lifetime: float = float(b.get("campaign_lifetime",b.get("lifetime",10.0 if boss_spawned else 8.0)))
		b.age += dt
		if b.age>lifetime or b.pos.y>12 or b.pos.y < -14 or absf(b.pos.x)>8:
			bullets.remove_at(i)
			continue
		var curve: float=float(b.get("curve",0.0))
		if absf(curve)>.000001:b.vel=b.vel.rotated(curve*dt)
		b.pos += b.vel*dt
		if moving: CampaignProjectiles.Motion.finish(b)
		# Segment distance prevents a low-frame-rate bullet from tunnelling through
		# either the tiny collision circle or its single-award graze annulus.
		var closest:=Geometry2D.get_closest_point_to_segment(player_pos,previous,b.pos)
		var distance_squared: float=closest.distance_squared_to(player_pos)
		var hit_radius: float=PLAYER_HIT_RADIUS+float(b.radius)
		if distance_squared < hit_radius*hit_radius and b.age > .12:
			var old_deaths := deaths
			_hit_player_attack()
			if deaths != old_deaths or respawn>0.0: return
		elif distance_squared < .1849 and not b.grazed and b.age>.12 and invulnerable<=0 and respawn<=0 and state==State.PLAYING:
			b.grazed = true
			_award_graze(closest)
		if b.age>lifetime or b.pos.y>12 or b.pos.y < -14 or absf(b.pos.x)>8:
			bullets.remove_at(i)

func _award_graze(hazard_pos: Vector2, laser: bool = false) -> void:
	grazes+=1
	rewards.graze(player_pos,hazard_pos,laser)
	var eligible: bool=state==State.PLAYING and invulnerable<=0.0 and respawn<=0.0 and not boss_dead and boss_transform<=0.0 and warning_timer<=0.0 and not restart_confirmation
	if graze_focus.register_graze(eligible and not _focus_protected()):
		charge_outline.flash_full()
	charge_outline.set_armed(graze_focus.is_full() and respawn<=0)

func _focus_protected() -> bool:
	return graze_focus.active_age>=0.0 or focus_protected_step

func _hit_player_attack() -> void:
	if invulnerable>0 or respawn>0 or state!=State.PLAYING or boss_dead or _focus_protected(): return
	if graze_focus.trigger_on_attack():
		# Arm protection before any later collision callback in the same step.
		charge_outline.set_armed(false)
		sfx("slow",0.0,1.5)
		return
	_hit_player()

func _cancel_focus(smooth_camera: bool = false) -> void:
	graze_focus.cancel(camera,false,smooth_camera)
	focus_burst.cancel(self)

func _boss_fx_airborne() -> bool:
	return true

func _boss_fx_world(pos: Vector2) -> Vector3:
	return Vector3(pos.x,boss.global_position.y if is_instance_valid(boss) else 1.65,pos.y)

func _on_boss_phase_break(old_phase: int, new_phase: int) -> void:
	RobotCore.reset(self)
	_cancel_focus(true)
	CombatVisuals.clear_hit(boss)
	# The cleared form ruptures now, before any mechanical conversion.
	_explode(boss_pos,.85,_boss_fx_airborne())
	if is_instance_valid(selective_combat_fx):selective_combat_fx.boss_rupture(_boss_fx_world(boss_pos),false,false,_boss_fx_airborne())
	_boss_explosion_audio()
	# Begin the audio-only mechanical projection at the same authoritative onset.
	if audio_runtime!=null: audio_runtime.sync_boss_lasers(lasers,state==State.PLAYING,1.0,boss_transform,boss_transform_total)
	# Reward the just-cleared form exactly once. Supplies retain V5 recovery rules.
	rewards.burst_kind(boss_pos,"boss_phase_%d"%new_phase,"stage%d_boss_phase_%d"%[stage_index,old_phase])
	for i in range(maxi(1,3-power)):
		_drop_power(player_pos+Vector2((i-.5)*.8,-1.5-i*.2),true)

func _hit_player_contact(source: String = "air", kind: String = "") -> void:
	# V58: physical overlap costs at most one power level per global cooldown.
	# Reuse the ordinary tiny contact sparks/hit cue, never the death assets.
	# Existing protection also protects power, but this handler MUST NOT arm
	# invulnerable/focus protection: a bullet or laser later this step still hits.
	if run_invulnerable or invulnerable>0 or respawn>0 or state!=State.PLAYING or boss_dead or _focus_protected() or player_contact_cooldown>0.0: return
	player_contact_cooldown=PLAYER_CONTACT_COOLDOWN
	var lost_power: int=mini(1,maxi(0,power-1))
	power=maxi(1,power-lost_power)
	_impact(player_pos,1.25)

func _hit_player() -> void:
	# Attack-only death/recovery primitive. Body overlap never calls this path.
	# Attack hits have already had the chance to trigger charged bullet-time.
	if run_invulnerable or invulnerable>0 or respawn>0 or state!=State.PLAYING or boss_dead or _focus_protected(): return
	player_copilot.cancel()
	_cancel_focus()
	graze_focus.energy=0
	charge_outline.set_armed(false)
	var lost_power := power
	if not run_infinite_lives: lives -= 1
	deaths += 1
	DynamicRank.died(self)
	power = 1
	_explode(player_pos,1.7)
	flash = .45
	shake = .8
	sfx("death",-4)
	invulnerable = 4.0
	respawn = .75
	player.visible = false
	# Cleared visuals invalidate their pending fire; never shoot without a full cue.
	boss_warned=false
	boss_warning_started=-1.0
	boss_pattern_previous=-1
	boss_shot_timer=maxf(boss_shot_timer,.80)
	for enemy in enemies:
		enemy.warned=false
		enemy.warning_started_age=-1.0
	# A full clear makes the three-life recovery a genuine second chance.
	bullets.clear()
	lasers.clear()
	if audio_runtime!=null: audio_runtime.stop_boss_lasers()
	telegraphs.clear()
	if lives<=0:
		state = State.LOST
		_clear_input()
	else:
		toast = "装甲击穿  /  火力重置"
		toast_timer = 2.2
		PowerRecovery.after_death(self,lost_power)

func _drop_power(pos: Vector2, salvage: bool = false) -> void:
	PowerRecovery.spawn(self,pos,salvage)

func _tick_drops(dt: float) -> void:
	PowerRecovery.tick(self,dt)

func _spawn_boss(offer_recovery: bool = true) -> void:
	RobotCore.reset(self)
	lasers.clear()
	if audio_runtime!=null: audio_runtime.stop_boss_lasers()
	boss_spawned = true
	for e in enemies:
		if is_instance_valid(e.node): e.node.queue_free()
	enemies.clear()
	boss = Models.create(str(stage_info().boss))
	boss.set_meta("robot_core_plane_y",1.25)
	CombatVisuals.register_actor(boss,true)
	appearance_counts[str(stage_info().boss)]=int(appearance_counts.get(str(stage_info().boss),0))+1
	aircraft_layer.add_child(boss)
	boss.rotation.y = PI
	boss_pos = Vector2(0,-12)
	boss.position = Vector3(0,1.65,-12)
	boss_hp = boss_health
	boss_time = 0
	boss_phase = 0
	boss_motion_phase = 0
	boss_motion_heading_phase = 0
	boss_motion_frequency = .42
	boss_motion_amplitude = 1.7
	boss_motion_velocity = Vector2.ZERO
	boss_motion_pending_phase = 0
	boss_shot_timer = .85
	boss_volley=0
	boss_warned=false
	boss_warning_started=-1.0
	boss_pattern_previous=-1
	boss_resting=false
	boss_cycle = 0
	boss_form = 0
	boss_form_start = 0
	boss_transform = 0
	boss_pattern_index = 0
	Models.set_boss_form(boss,0,boss_time)
	toast = "%s / %s"%[stage_info().boss_code,stage_info().forms[0]]
	toast_timer = 3
	if offer_recovery:PowerRecovery.boss_entry(self)

func _robot_core_owns_attack() -> bool:
	return RobotCore.owns_attack(self)

func _tick_boss(dt: float) -> void:
	if state==State.PAUSED or dt<=0 or not is_finite(dt): return
	boss_time += dt
	var new_phase := 0 if boss_hp>boss_health*.68+.01 else (1 if boss_hp>boss_health*.34+.01 else 2)
	# A large damage/debug jump still performs 0->1, then 1->2, never 0->2.
	# The pending threshold is monotonic and cannot restart an active conversion.
	boss_motion_pending_phase=maxi(boss_motion_pending_phase,new_phase)
	if boss_motion_pending_phase>boss_phase and boss_transform<=0:
		_boss_motion_accept_phase(boss_phase+1)
	if boss_transform>0:
		boss_transform=maxf(0,boss_transform-dt)
		var t := 1.0-boss_transform/boss_transform_total
		var eased := t*t*(3.0-2.0*t)
		boss_form=lerpf(boss_form_start,float(boss_phase),eased)
		_boss_motion_step(dt)
		Models.set_boss_form(boss,boss_form,boss_time)
		if boss_transform<=0:
			shake=.30
			boss_shot_timer=.65
			# Keep the whole queued conversion invulnerable and hazard-free,
			# including the one frame at the intermediate locked-airframe pose.
			if boss_motion_pending_phase>boss_phase:
				_boss_motion_accept_phase(boss_phase+1)
		return
	boss_form=float(boss_phase)
	_boss_motion_step(dt)
	Models.set_boss_form(boss,boss_form,boss_time)
	if absf(player_pos.x-boss_pos.x)<2.2 and absf(player_pos.y-boss_pos.y)<1.25: _hit_player_contact("boss",str(stage_info().boss))
	if boss_time<4.4: return
	if not RobotCore.owns_attack(self):BossPatterns.tick_attack(self,dt)

func _boss_motion_accept_phase(next_phase: int) -> void:
	var old_phase := boss_phase
	boss_form_start=boss_form
	boss_phase=next_phase
	boss_transform=boss_transform_total
	boss_cycle=0
	boss_volley=0
	boss_warned=false
	boss_warning_started=-1.0
	boss_pattern_previous=-1
	boss_shot_timer=.85
	bullets.clear()
	lasers.clear()
	if audio_runtime!=null: audio_runtime.stop_boss_lasers()
	telegraphs.clear()
	shake=.30
	rings.append({"pos":boss_pos,"age":0.0,"max":1.0,"scale":3.4,"color":Color("82e6ff")})
	sfx("warning",-11,1.5)
	toast = "裂翼展开  /  FIRE CONTROL ONLINE" if next_phase==1 else "机甲解放  /  MECHA AWAKEN"
	toast_timer=3.0
	if has_method("_on_boss_phase_break"):
		call("_on_boss_phase_break",old_phase,next_phase)

func _boss_motion_step(dt: float) -> void:
	# Blend the oscillator's parameters, not sin(time * a new frequency).
	# Integration preserves phase, the spring preserves carrier momentum, and
	# the local mechanical pose never writes this shared world-space anchor.
	var blend := 1.0-exp(-dt*6.0)
	var next_amplitude := lerpf(1.7,1.9,clampf(boss_form,0,1))
	next_amplitude=lerpf(next_amplitude,1.1,clampf(boss_form-1.0,0,1))
	var previous_frequency := boss_motion_frequency
	boss_motion_frequency=lerpf(boss_motion_frequency,.42+boss_form*.09,blend)
	boss_motion_amplitude=lerpf(boss_motion_amplitude,next_amplitude,blend)
	var frequency := (previous_frequency+boss_motion_frequency)*.5
	var flight_dt := maxf(0,boss_time-3.0)-maxf(0,boss_time-dt-3.0)
	boss_motion_phase+=frequency*flight_dt
	boss_motion_heading_phase+=frequency*dt
	var x_goal := sin(boss_motion_phase)*boss_motion_amplitude
	var horizontal := _boss_motion_spring(boss_pos.x,boss_motion_velocity.x,x_goal,.22,dt)
	boss_pos.x=horizontal.x
	boss_motion_velocity.x=horizontal.y
	# All forms retain the first-form stand-off and depth envelope; the
	# existing velocity integration carries transformations without a snap.
	var z_goal := -2.9+sin(boss_time*.66)*.25
	var z_speed := clampf((z_goal-boss_pos.y)*6.0,-2.15,2.15)
	boss_motion_velocity.y=lerpf(boss_motion_velocity.y,z_speed,blend)
	boss_pos.y+=boss_motion_velocity.y*dt
	boss.position=Vector3(boss_pos.x,1.65+sin(boss_time*.9)*.12,boss_pos.y)
	var attitude := Vector3(sin(boss_time*.7)*.035,PI+cos(boss_motion_heading_phase)*.07,-cos(boss_motion_heading_phase)*(.035+boss_form*.025))
	boss.quaternion=boss.quaternion.slerp(Quaternion.from_euler(attitude),1.0-exp(-dt*8.0))

func _boss_motion_spring(position: float, velocity: float, target: float, smooth_time: float, dt: float) -> Vector2:
	# Exact critically damped spring step for a fixed target over this frame.
	# Unlike resetting position from a phase-specific sine, both stored values
	# carry through threshold changes and pause/resume unchanged.
	var omega := 2.0/smooth_time
	var offset := position-target
	var impulse := (velocity+omega*offset)*dt
	var decay := exp(-omega*dt)
	return Vector2(target+(offset+impulse)*decay,(velocity-omega*impulse)*decay)

func _spawn_laser(x: float, z_from: float, width: float = .44, warning: float = 1.05, active: float = .70) -> void:
	var weapon: Dictionary=CampaignProjectiles.Registry.weapon("SB-W001")
	if weapon.is_empty(): return
	if lasers.size()>=int(weapon.limits.count[1]) or boss_dead or state!=State.PLAYING: return
	x=clampf(x,float(weapon.limits.x[0]),float(weapon.limits.x[1]))
	width=clampf(width,float(weapon.limits.width[0]),float(weapon.limits.width[1]))
	warning=clampf(warning,float(weapon.limits.warning[0]),float(weapon.limits.warning[1]))
	active=clampf(active,float(weapon.limits.active[0]),float(weapon.limits.active[1]))
	for beam in lasers:
		if absf(float(beam.x)-x)<.00001: return
	lasers.append({"weapon_id":"SB-W001","x":x,"z_from":z_from,"z_to":LaserGeometry.bottom_z(self,float(weapon.defaults.z_to)),"age":0.0,"warning":maxf(1.05,warning),"active":active,"width":width,"phase":boss_phase,"grazed":false})
	max_laser_count=maxi(max_laser_count,lasers.size())
	# R19: charge audio observes authoritative warning intervals.

func _laser_segment_window(start: Vector2, finish: Vector2, minimum: Vector2, maximum: Vector2) -> Vector2:
	# Parametric intersection with the physical, finite beam footprint.
	var low: float=0.0
	var high: float=1.0
	var delta: Vector2=finish-start
	for axis in range(2):
		if absf(delta[axis])<.0000001:
			if start[axis]<minimum[axis] or start[axis]>maximum[axis]: return Vector2(1,0)
		else:
			var a: float=(minimum[axis]-start[axis])/delta[axis]
			var b: float=(maximum[axis]-start[axis])/delta[axis]
			low=maxf(low,minf(a,b))
			high=minf(high,maxf(a,b))
			if low>high: return Vector2(1,0)
	return Vector2(low,high)

func _tick_lasers(dt: float) -> void:
	var motion_start: Vector2=player_motion_from if player_motion_ready else player_pos
	player_motion_ready=false
	if state!=State.PLAYING or dt<=0.0 or not is_finite(dt): return
	for i in range(lasers.size()-1,-1,-1):
		var beam: Dictionary=lasers[i]
		var previous_age: float=beam.age
		beam.age+=dt
		var warning: float=beam.warning
		var end: float=warning+float(beam.active)
		if previous_age<warning and beam.age>=warning:
			_record_laser_emission(beam)
			# R19: live audio observes this same authoritative interval.
		var live_from: float=clampf((warning-previous_age)/dt,0.0,1.0)
		var live_to: float=clampf((end-previous_age)/dt,0.0,1.0)
		var vulnerable: bool=invulnerable<=0 and respawn<=0 and lives>0 and not boss_dead and not _focus_protected()
		var half: float=float(beam.width)*.5
		var center: float=float(beam.x)
		var z_min: float=float(beam.z_from)-PLAYER_HIT_RADIUS
		var z_max: float=float(beam.z_to)+PLAYER_HIT_RADIUS
		if live_to>live_from and vulnerable:
			var lethal: float=half+PLAYER_HIT_RADIUS-.000001
			var hit: Vector2=_laser_segment_window(motion_start,player_pos,Vector2(center-lethal,z_min),Vector2(center+lethal,z_max))
			if minf(hit.y,live_to)-maxf(hit.x,live_from)>.0000001:
				# Only an actual death can erase unvisited simultaneous activations.
				# The bounded hit-path scan adds no normal per-frame pass and excludes
				# warnings scheduled after this lethal swept-contact instant.
				var pending_emissions:=0
				if shot_totals_enabled and not run_invulnerable and not graze_focus.is_full():
					var elapsed_to_hit: float=maxf(hit.x,live_from)*dt
					for pending_index in range(i):
						var pending: Dictionary=lasers[pending_index]
						if not bool(pending.get("shot_counted",false)) and float(pending.age)<float(pending.warning) and float(pending.age)+elapsed_to_hit+.0000001>=float(pending.warning):
							pending_emissions+=1
				var old_deaths:=deaths
				_hit_player_attack()
				if old_deaths!=deaths: enemy_shots_total+=pending_emissions
				if old_deaths!=deaths or respawn>0.0: return
				if _focus_protected(): vulnerable=false
		var exposure: float=0.0
		if live_to>live_from and vulnerable:
			var inner: float=half+PLAYER_HIT_RADIUS
			var outer: float=half+.34-.000001
			for side in [-1,1]:
				var x0: float=center+side*inner
				var x1: float=center+side*outer
				var edge: Vector2=_laser_segment_window(motion_start,player_pos,Vector2(minf(x0,x1),z_min),Vector2(maxf(x0,x1),z_max))
				exposure+=maxf(0.0,minf(edge.y,live_to)-maxf(edge.x,live_from))*dt
		var ticks: int=Rewards.advance_laser_graze(beam,exposure,exposure>0.0 and vulnerable)
		for tick in range(ticks): _award_graze(Vector2(center,player_pos.y),true)
		if beam.age>=end+.18: lasers.remove_at(i)

func _apply_robot_attack_pose(dt: float) -> void:
	boss_attack_recoil=maxf(0.0,boss_attack_recoil-dt*4.0)
	if not is_instance_valid(boss) or boss_dead: return
	if boss_transform>0:
		boss_attack_display_windup=0.0
		boss_attack_display_recoil=0.0
		return
	var warning: float=.42 if boss_pattern_index==0 else .60
	var windup: float=clampf(1.0-boss_shot_timer/warning,0,1) if boss_warned and not boss_resting else 0.0
	# Keep the weapon aimed through discharge. Its recovery starts after recoil,
	# not as an instantaneous reset of the accumulated aiming gesture.
	if boss_attack_recoil>.02: windup=maxf(windup,1.0)
	boss_attack_display_windup=move_toward(boss_attack_display_windup,windup,dt*3.6)
	boss_attack_display_recoil=move_toward(boss_attack_display_recoil,boss_attack_recoil,dt*(10.0 if boss_attack_recoil>boss_attack_display_recoil else 5.0))
	Models.set_attack_pose(boss,boss_attack_display_windup,boss_attack_display_recoil,boss_pattern_index,boss_time)
	BossGeometry.sync_spawned_muzzles(self)

func _destroy_boss() -> void:
	_cancel_focus()
	if boss_dead: return
	CombatVisuals.clear_hit(boss)
	boss_dead=true
	RobotCore.close(self)
	boss_hp=0
	stage_metrics.record_boss_destroy()
	kills+=1
	state=State.BOSS_DEFEAT
	boss_defeat_t=0.0
	boss_defeat_duration=3.6
	boss_death_site=0
	boss_death_rewarded=false
	boss_death_origin=boss.transform if is_instance_valid(boss) else Transform3D.IDENTITY
	boss_death_windup=boss_attack_display_windup
	boss_death_recoil=boss_attack_display_recoil
	bullets.clear()
	lasers.clear()
	if audio_runtime!=null: audio_runtime.stop_boss_lasers()
	telegraphs.clear()
	shots.clear()
	# Keep the current drag/key gesture alive through the reward flight window.
	flash=.12
	shake=.30
	toast=CoreAward.death_title(robot_core_kill)
	CoreAward.death_rings(self)
	if robot_core_kill:
		if is_instance_valid(selective_combat_fx): selective_combat_fx.begin_core_defeat(boss)
		sfx("core_break",-9,1.0)
	toast_timer=0
	finish_timer=0
	sfx("hit",-7.0,.58)

func _tick_boss_defeat(dt: float, movement_dt: float = -1.0) -> void:
	if state!=State.BOSS_DEFEAT:return
	if dt<=0.0:
		if movement_dt>0.0:_move_player(movement_dt)
		return
	boss_defeat_t+=dt
	invulnerable=maxf(0.0,invulnerable-dt)
	respawn=maxf(0.0,respawn-dt)
	_move_player(movement_dt if movement_dt>=0.0 else dt)
	_tick_drops(dt)
	finish_timer=boss_defeat_t
	var grand_at: float=2.10
	var sites: Array[Vector2]=[Vector2(-1.3,-.5),Vector2(1.15,.15),Vector2(-.65,1.1),Vector2(.6,-1.0),Vector2(-1.5,.65),Vector2(1.45,-.4),Vector2(0,.2),Vector2(.75,1.2),Vector2(-.8,-.9),Vector2(0,-.2)]
	var spacing: float=(grand_at-.40)/sites.size()
	while boss_death_site<sites.size() and boss_defeat_t>=.14+boss_death_site*spacing:
		_explode(boss_pos+sites[boss_death_site],.48+boss_death_site*.045)
		if is_instance_valid(selective_combat_fx):
			var site: Vector2=boss_pos+sites[boss_death_site]
			selective_combat_fx.boss_rupture(_boss_fx_world(site),robot_core_kill,false,_boss_fx_airborne())
		sfx("explosion_medium",-12.0,1.0)
		shake=maxf(shake,.18+boss_death_site*.024)
		boss_death_site+=1
	if is_instance_valid(boss):
		# One surviving rig remains at the original carrier, visibly failing.
		Models.set_boss_form(boss,boss_form,boss_time)
		Models.set_attack_pose(boss,boss_death_windup*(1.0-smoothstep(.25,1.6,boss_defeat_t)),boss_death_recoil*(1.0-smoothstep(0.0,.50,boss_defeat_t)),boss_pattern_index,boss_time)
		boss.transform=boss_death_origin
		boss.position+=Vector3(sin(boss_defeat_t*49)*.025,-boss_defeat_t*.035,0)
		boss.rotate_object_local(Vector3.FORWARD,sin(boss_defeat_t*7)*.012+boss_defeat_t*.017)
		CoreAward.death_pose(self)
	if boss_defeat_t>=grand_at and not boss_death_rewarded:
		boss_death_rewarded=true
		rewards.burst_kind(boss_pos,"boss_final","stage%d_boss_final"%stage_index)
		score+=10000+lives*1500
		for offset in [Vector2(-1.2,0),Vector2(1.2,.2),Vector2(0,-.6)]: _explode(boss_pos+offset,2.0)
		rings.append({"pos":boss_pos,"age":0.0,"max":1.2,"scale":8.0,"color":Color("e7faff")})
		CoreAward.death_rings(self,true)
		if is_instance_valid(selective_combat_fx):selective_combat_fx.boss_rupture(_boss_fx_world(boss_pos),robot_core_kill,true,_boss_fx_airborne())
		flash=.82
		shake=1.35
		sfx("boss_final_explosion",-9,1.0)
		if is_instance_valid(boss): boss.queue_free()
		boss=null
		for chip in rewards.pickups: chip.magnet=true
	rewards.tick(self,dt)
	if boss_defeat_t>=boss_defeat_duration: _begin_departure()

func _ground_distance(time: float) -> float:
	var travel: float=maxf(0,time)
	var settle_at:float=stage_length-2.0
	if travel>settle_at: travel=settle_at+4.0*(1.0-exp(-(travel-settle_at)/4.0))
	return travel*2.75

func _begin_departure() -> void:
	if state!=State.BOSS_DEFEAT: return
	state=State.DEPARTING;departure_t=0.0
	departure_origin=player_pos;departure_rotation=player.quaternion
	_clear_input();flight.reset();shots.clear();shake=0.0
	player.visible=true

func _tick_departure(dt: float) -> void:
	if state!=State.DEPARTING or dt<=0 or departure_completion_pending: return
	departure_t+=dt
	var u: float=clampf(departure_t/DEPARTURE_DURATION,0,1)
	player_pos=departure_origin+Vector2(0,-32.0*pow(u,2.15))
	# Presentation-only departure pose reaches just beyond this view's top edge
	# near the final fixed step. Authoritative position/ticks stay unchanged.
	var exit_ray: Vector3=GameplayView.plane_point(camera,Vector2(screen_pos(departure_origin).x,-80.0))
	var exit_z: float=exit_ray.z if exit_ray.is_finite() else -32.0
	player.position=Vector3(departure_origin.x,1.25,lerpf(departure_origin.y,exit_z,pow(u,2.5)))
	flight.tick(dt,player,Vector2.ZERO,clock,smoothstep(0,.18,departure_t))
	player.quaternion=departure_rotation.slerp(Quaternion.IDENTITY,smoothstep(0,.22,departure_t))
	rewards.tick(self,dt)
	if departure_t>=DEPARTURE_DURATION:
		departure_completion_pending=true
		var flyby_stats: Dictionary=stage_metrics.snapshot()
		flyby_stats.robot_core_kill=robot_core_kill
		victory_flyby.begin(audio_runtime,flyby_stats)

func _cancel_victory_flyby() -> void:
	departure_completion_pending=false
	departure_pending_effect_step=0.0
	if victory_flyby!=null:victory_flyby.cancel()

func _tick_victory_flyby(delta: float) -> bool:
	if victory_flyby==null or not victory_flyby.active:return false
	if state not in [State.DEPARTING,State.PAUSED] or (state==State.PAUSED and paused_from_state!=State.DEPARTING):
		_cancel_victory_flyby()
		return false
	var suspended: bool=state==State.PAUSED or restart_confirmation
	victory_flyby.set_suspended(suspended)
	if not suspended and victory_flyby.advance(delta):
		var commit_pending: bool=departure_completion_pending
		var final_effect_step: float=departure_pending_effect_step
		_cancel_victory_flyby()
		if commit_pending and state==State.DEPARTING and not stage_finished:
			_finish_stage()
			if final_effect_step>0.0:_tick_effects(final_effect_step)
	_update_render_activity()
	hud.queue_redraw()
	return true

func _explode(pos: Vector2, scale: float,airborne: bool=true) -> void:
	# Only cosmetic explosion rings are removed; danger/core/UI rings remain.
	if is_instance_valid(selective_combat_fx):
		selective_combat_fx.explode(pos,scale,airborne)
		if not airborne and selective_combat_fx.enabled:
			Scenery.Ambient.aftermath(chunks, pos, scale, stage_time)
	var budget := 128 if mr_quality == 1 else 64
	for j in range(mini(budget-particles.size(), int((12 if mr_quality == 1 else 6)*scale))):
		var life := cosmetic_rng.randf_range(.3,.85)
		var angle: float = cosmetic_rng.randf()*TAU
		var velocity := Vector2(cos(angle),sin(angle))*cosmetic_rng.randf_range(.4,3.8)*scale
		particles.append({"pos":pos,"vel":velocity,"life":life,"max":life,"size":cosmetic_rng.randf_range(.05,.16)*scale,"color":Color("ffbf64") if j%3 else Color("fff4cc"),"height":cosmetic_rng.randf_range(.1,1.2)})
	# Physical polygon debris travels through the actual 3D world.
	var debris_budget := 16 if mr_quality == 1 else 8
	for j in range(mini(debris_budget-debris.size(),mini(4,int(3*scale)))):
		var d := MeshInstance3D.new()
		d.set_meta("airspace_ground_fx",not airborne)
		Scrap.shape(d, debris.size(), scale)
		d.position=Vector3(pos.x,1,pos.y)
		aircraft_layer.add_child(d)
		debris.append({"node":d,"vel":Vector3(cosmetic_rng.randf_range(-2,2),cosmetic_rng.randf_range(1,3),cosmetic_rng.randf_range(-2,2))*scale,"life":1.1})

func _tick_effects(dt: float) -> void:
	RobotCore.sync_visual_feedback(self)
	if is_instance_valid(selective_combat_fx):selective_combat_fx.tick(dt)
	for i in range(telegraphs.size()-1,-1,-1):
		telegraphs[i].life -= dt
		if telegraphs[i].life<=0: telegraphs.remove_at(i)
	for i in range(particles.size()-1,-1,-1):
		var p: Dictionary = particles[i]
		p.life -= dt
		p.pos += p.vel*dt
		p.vel *= 1.0-dt*1.6
		if p.life<=0: particles.remove_at(i)
	for i in range(rings.size()-1,-1,-1):
		rings[i].age += dt
		if rings[i].age > rings[i].max: rings.remove_at(i)
	for i in range(debris.size()-1,-1,-1):
		var d: Dictionary = debris[i]
		d.life -= dt
		d.vel.y -= dt*5
		d.node.position += d.vel*dt
		d.node.rotation += Vector3(3.1,2.2,1)*dt
		Scrap.cool(d.node,d.life,dt)
		if d.life<=0:
			d.node.queue_free()
			debris.remove_at(i)

func gameplay_camera() -> Camera3D:
	if gameplay_view.mode==GameplayView.CLASSIC and not gameplay_view.transitioning:return camera
	GameplayView.sync_canonical(self,canonical_camera)
	return canonical_camera

func simulation_screen_pos(pos: Vector2,height: float=1.25) -> Vector2:
	return gameplay_camera().unproject_position(Vector3(pos.x,height,pos.y))

func screen_pos(pos: Vector2, height: float = 1.25) -> Vector2:
	return camera.unproject_position(Vector3(pos.x,height,pos.y))

func toggle_gameplay_view() -> void:
	if state not in [State.MENU,State.PAUSED,State.PLAYING,State.BOSS_DEFEAT,State.LAUNCHING,State.DEPARTING] or victory_flyby.active:return
	gameplay_view.start_transition(self,gameplay_view.next_mode())
	gameplay_view.update_backdrop(self)
	_clear_input() # No queued steering can move the ship at the end of a view hold.
	mouse_controls.reset()
	hud.queue_redraw()

func _input(event: InputEvent) -> void:
	if visual_controls.handle_input(self,event):get_viewport().set_input_as_handled();return
	# Focus is an input boundary, not a CPU simulation boundary.
	if (event is InputEventKey or event is InputEventMouseMotion or event is InputEventMouseButton) and not application_focused:return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_V and state in [State.MENU,State.PAUSED,State.PLAYING,State.BOSS_DEFEAT] and not restart_confirmation:
		toggle_gameplay_view();get_viewport().set_input_as_handled();return
	if time_controls.handle_input(self,event):get_viewport().set_input_as_handled();return
	if gameplay_view.transitioning:
		# A new view request or an explicit pause remains available; movement,
		# launch/restart and combat input cannot queue during the obscured view.
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE,KEY_SPACE]:
			toggle_pause()
		var transition_pause_press: bool=(event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT)
		if transition_pause_press and state in [State.PLAYING,State.BOSS_DEFEAT,State.DEPARTING] and MenuUI.FLIGHT_PAUSE.has_point(event.position):
			toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if menu_ui.suppress_duplicate_pointer(event):get_viewport().set_input_as_handled();return
	if restart_controller.handle_input(self,event): return
	if menu_ui.handle_input(self,event):return
	if result_ui.handle_input(self,event):return
	var pause_press: bool=(event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT)
	if pause_press and state in [State.PLAYING,State.BOSS_DEFEAT,State.DEPARTING] and MenuUI.FLIGHT_PAUSE.has_point(event.position):
		toggle_pause();get_viewport().set_input_as_handled();return
	if cpu_demo.handle_input(self,event):return
	if state in [State.LAUNCHING,State.DEPARTING]:
		if state==State.DEPARTING and ((event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT)):
			if Rect2(470,20,52,54).has_point(event.position): toggle_pause()
			return
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode in [KEY_ESCAPE,KEY_SPACE]: toggle_pause()
			elif event.keycode==KEY_M: _toggle_mute()
		return
	if state in [State.MENU,State.STAGE_CLEAR] and showcase!=null:
		if event is InputEventScreenTouch:
			if event.canceled:
				showcase.handle_pointer(event.position,false,event.index)
				return
			if event.pressed and _press_ui(event.position): return
			if showcase.handle_pointer(event.position,event.pressed,event.index): return
		elif event is InputEventScreenDrag:
			if showcase.handle_drag(event.position,event.index): return
		elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed and _press_ui(event.position): return
			if showcase.handle_pointer(event.position,event.pressed,-1): return
		elif event is InputEventMouseMotion:
			if (event.button_mask&MOUSE_BUTTON_MASK_LEFT)==0:
				showcase.handle_pointer(event.position,false,-1)
				return
			if showcase.handle_drag(event.position,-1): return
	if event is InputEventKey:
		if event.echo: return
		held_keys[event.keycode] = event.pressed
		if event.pressed:
			if event.keycode==KEY_ESCAPE or event.keycode==KEY_SPACE:
				if state==State.LOST:retry_stage()
				elif state==State.MENU:request_launch()
				else: toggle_pause()
			if event.keycode==KEY_T and state==State.PAUSED:
				restart_controller.request(self,"title");return
			if event.keycode==KEY_R:
				if state==State.LOST: retry_stage()
				elif state in [State.PLAYING,State.PAUSED]: _request_restart("checkpoint")
				else: _request_restart()
			if event.keycode==KEY_M: _toggle_mute()
	elif event is InputEventScreenTouch:
		if event.canceled:
			if pointer==event.index: _clear_input()
			return
		if event.pressed:
			if _press_ui(event.position): return
			if state in [State.PLAYING,State.BOSS_DEFEAT] and pointer==-1:
				pointer = event.index
				last_pointer = event.position
				flight.begin_gesture(event.position)
		elif pointer==event.index:
			pointer = -1
			flight.end_gesture()
			player_target = player_pos
	elif event is InputEventScreenDrag:
		if event.index==pointer and state in [State.PLAYING,State.BOSS_DEFEAT]: _drag(event.position)
	elif mouse_controls.handle_input(self,event):
		return
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _press_ui(event.position): return
			mouse_held = state in [State.PLAYING,State.BOSS_DEFEAT]
			last_pointer = event.position
			if mouse_held: flight.begin_gesture(event.position)
		else:
			mouse_held = false
			flight.end_gesture()
			player_target = player_pos
	elif event is InputEventMouseMotion and mouse_held and state in [State.PLAYING,State.BOSS_DEFEAT]:
		_drag(event.position)

func _drag(pos: Vector2) -> void:
	if player_entry_remaining>0.0: last_pointer=pos; return
	flight.sample(pos)
	var delta := pos-last_pointer
	last_pointer = pos
	# Relative control: grab anywhere, including below the plane; no teleport on touch.
	# Keep the exact classic relative sensitivity in every view. Rendering and
	# interpolation must never change the same mouse/touch delta into different
	# authoritative movement (this is relative control, not cursor tracking).
	player_target += Vector2(delta.x,delta.y*1.1)*(11.8/540.0)*1.22
	player_target.x = clampf(player_target.x,-HALF_WIDTH,HALF_WIDTH)
	player_target.y = clampf(player_target.y,PLAYER_MIN_Z,PLAYER_MAX_Z)

func _press_ui(pos: Vector2) -> bool:
	if restart_confirmation:return true
	if menu_ui.active(self):return menu_ui.press(self,pos)
	if result_ui.owns_surface(self):return result_ui.press(self,pos)
	if Rect2(470,20,52,54).has_point(pos) and state in [State.PLAYING,State.BOSS_DEFEAT,State.DEPARTING]:
		toggle_pause()
		return true
	return false

func _request_restart(intent: String = "checkpoint") -> void:
	if state==State.MENU: request_launch(); return
	_cancel_focus()
	restart_controller.request(self,intent)

func _cancel_restart() -> void:
	restart_controller.cancel(self)

func _confirm_restart() -> void:
	restart_controller.confirm(self)

func _clear_input(preserve_menu_gesture: bool=false) -> void:
	if not preserve_menu_gesture:result_ui.suspend()
	player_copilot.cancel()
	if not preserve_menu_gesture:menu_ui.clear_pointer()
	flight.end_gesture()
	if showcase!=null: showcase.cancel_pointer()
	pointer = -1
	mouse_held = false
	mouse_controls.reset()
	held_keys.clear()
	player_target = player_pos

func toggle_pause() -> void:
	if state in [State.PLAYING,State.LAUNCHING,State.BOSS_DEFEAT,State.DEPARTING]:
		paused_from_state=state
		state=State.PAUSED
	elif state==State.PAUSED:
		settings_open=false
		state=paused_from_state
	if state==State.PAUSED:
		_cancel_focus()
		if audio_runtime!=null: audio_runtime.stop_all()
	_clear_input()

func _toggle_mute() -> void:
	muted = not muted
	if audio_runtime!=null: audio_runtime.set_muted(muted)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		mouse_controls.reset();mouse_held=false;flight.end_gesture();player_target=player_pos
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		application_focused=true
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		application_focused=false
		performance_overlay.finish("focus")
		_auto_pause()

func _auto_pause() -> void:
	menu_ui.suspend()
	if cpu_demo.active:
		if restart_confirmation:restart_controller.suspend(self)
		else:restart_controller.reset_tracking()
		_clear_input()
		return
	_cancel_focus()
	if restart_confirmation:
		restart_controller.suspend(self)
		if audio_runtime!=null: audio_runtime.stop_all()
		return
	restart_controller.reset_tracking()
	_clear_input()
	if audio_runtime!=null: audio_runtime.stop_all()
	if state in [State.PLAYING,State.LAUNCHING,State.BOSS_DEFEAT,State.DEPARTING]:
		paused_from_state=state
		state=State.PAUSED

func return_to_title() -> void:
	result_ui.close(self) # Clear only result-page navigation and display framing.
	if cpu_demo.active:
		cpu_demo.stop(self)
		return
	simulation_accumulator=0.0
	settings_open=false;restart_confirmation=false;menu_page="title"
	restart_controller.reset_tracking()
	_clear_dynamic();_clear_input()
	if audio_runtime!=null:audio_runtime.stop_all()
	shot_totals_enabled=false;stage_finished=false
	state=State.MENU;player.visible=false
	for child in get_children():
		if child is WorldEnvironment:child.environment.background_color=Color("398bb5")
	if showcase!=null:showcase.show_menu()
	_update_render_activity();hud.queue_redraw()

func _set_performance_overlay_enabled(value: bool) -> void:
	performance_overlay.set_enabled(value)
	performance_overlay_enabled=performance_overlay.is_enabled()
	hud.queue_redraw()

func set_manual_world_scale(value: float) -> void:
	if not value in TimeControls.RATES:return
	manual_world_scale=value
	if value<1.0:
		run_time_assist_used=true
	hud.queue_redraw()

func _tick_frozen_contacts() -> void:
	# Only the player motor advances at zero world rate. Hazards retain their
	# ages and positions; swept contact remains lethal, with no graze farming.
	var start: Vector2=player_motion_from if player_motion_ready else player_pos
	player_motion_ready=false
	for b in bullets:
		if float(b.age)<=.12:continue
		var closest: Vector2=Geometry2D.get_closest_point_to_segment(b.pos,start,player_pos)
		if closest.distance_to(b.pos)<PLAYER_HIT_RADIUS+float(b.radius):
			_hit_player_attack()
			if respawn>0.0 or state!=State.PLAYING:return
	for beam in lasers:
		if float(beam.age)<float(beam.warning) or float(beam.age)>=float(beam.warning)+float(beam.active):continue
		var half: float=float(beam.width)*.5+PLAYER_HIT_RADIUS-.000001
		var hit: Vector2=_laser_segment_window(start,player_pos,Vector2(float(beam.x)-half,float(beam.z_from)-PLAYER_HIT_RADIUS),Vector2(float(beam.x)+half,float(beam.z_to)+PLAYER_HIT_RADIUS))
		if hit.y-hit.x>.0000001:
			_hit_player_attack()
			if respawn>0.0 or state!=State.PLAYING:return
	for e in enemies:
		if not bool(e.ground) and e.pos.distance_to(player_pos)<.36:_hit_player_contact("air",str(e.kind))
	if boss_spawned and not boss_dead and is_instance_valid(boss):
		if absf(player_pos.x-boss_pos.x)<2.2 and absf(player_pos.y-boss_pos.y)<1.25:_hit_player_contact("boss",str(stage_info().boss))

func _exit_tree() -> void:
	coast_assets.finish()
	performance_overlay.finish("exit")
	unit_outlines.clear()
	gameplay_view.release_presentation()
