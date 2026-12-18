extends RefCounted
## Continuous, nearest-contact friendly beam. Power is always read live; no saved
## power can overwrite a pickup. All beam clocks use accepted REAL seconds.
const DAMAGE_MULTIPLIER := 3.0
const NORMAL_DPS = preload("res://player_firepower.gd").DPS
const SAMPLE_SECONDS := 1.0/60.0
const MAX_TICK_SECONDS := .20
const MAX_SAMPLES := 12
const HALF_WIDTH := .22
const FAR_Z := -13.0
const SOUND_INTERVAL := .16
const SPARK_COUNT := 10
const EPSILON := .00000001
const BossGeometry = preload("res://boss_geometry.gd")
const BeamVisual = preload("res://focus_beam_visual.gd")

var visual = BeamVisual.new()
var active := false
var age := 0.0
var damage_seconds := 0.0
var damage_ticks := 0
var emitted_damage := 0.0
var delivered_damage := 0.0
var last_tick_damage := 0.0
var last_tick_seconds := 0.0
var peak_samples := 0
var sound_events := 0
var sound_timer := 0.0
var prepared_seconds := -1.0
var origin := Vector2.ZERO
var endpoint := Vector2.ZERO
var impact_polygon := PackedVector2Array()
# One persistent contact record, overwritten in place; no retained actor refs.
var boss_trace: Dictionary = {}
var contact: Dictionary = {"kind":"", "index":-1, "node_id":0, "pos":Vector2.ZERO, "height":1.25, "damaged":false}
# Historical instrumentation remains truthful: this weapon emits no volleys.
var timer := 0.0
var volleys := 0
var rejected_volleys := 0

func _init() -> void:
	impact_polygon.resize(20)

func _combat_eligible(game) -> bool:
	return game.state==game.State.PLAYING and game.respawn<=0.0 and not game.boss_dead and game.boss_transform<=0.0 and not game.restart_confirmation

func eligible(game) -> bool:
	return _combat_eligible(game) and game.graze_focus.active_age>=0.0

func prepare_step(game, real_dt: float) -> void:
	# Main calls before focus.advance: capture the exact final partial slice even
	# when that advance changes active_age to -1. Cancellation discards the slice.
	prepared_seconds=0.0
	if eligible(game) and is_finite(real_dt) and real_dt>0.0:
		prepared_seconds=minf(minf(real_dt,MAX_TICK_SECONDS),maxf(0.0,game.graze_focus.TOTAL_SECONDS-game.graze_focus.active_age))

func reset() -> void:
	visual.clear()
	active=false;age=0.0;damage_seconds=0.0;damage_ticks=0;emitted_damage=0.0;delivered_damage=0.0
	last_tick_damage=0.0;last_tick_seconds=0.0;peak_samples=0;sound_events=0;sound_timer=0.0
	timer=0.0;volleys=0;rejected_volleys=0;prepared_seconds=-1.0
	_clear_contact()

func _clear_contact() -> void:
	contact.robot_core=false;contact.kind="";contact.index=-1;contact.node_id=0;contact.pos=Vector2.ZERO;contact.height=1.25;contact.damaged=false
	origin=Vector2.ZERO;endpoint=Vector2.ZERO

func cancel(game) -> void:
	visual.clear()
	if active: game.fire_timer=game.FIRE_INTERVAL
	active=false;age=0.0;timer=0.0;sound_timer=0.0;prepared_seconds=-1.0
	_clear_contact()

func tick(game, real_dt: float) -> bool:
	var seconds: float=prepared_seconds
	prepared_seconds=-1.0
	last_tick_damage=0.0;last_tick_seconds=0.0
	if seconds<0.0:
		# Direct simulation/debug callers may tick without the main-loop bridge.
		seconds=minf(real_dt,MAX_TICK_SECONDS) if eligible(game) and is_finite(real_dt) else 0.0
		seconds=minf(seconds,maxf(0.0,game.graze_focus.TOTAL_SECONDS-age))
	if not _combat_eligible(game) or seconds<=EPSILON:
		cancel(game)
		return false
	if not active:
		active=true;age=0.0;sound_timer=0.0
	game.fire_timer=game.FIRE_INTERVAL
	var left: float=seconds
	var samples:=0
	while left>EPSILON and samples<MAX_SAMPLES:
		var step: float=minf(left,SAMPLE_SECONDS)
		_trace(game)
		var amount: float=NORMAL_DPS[_power(game)-1]*DAMAGE_MULTIPLIER*step
		var hit_damage:=0.0
		if not str(contact.kind).is_empty():
			hit_damage=game._damage_focus_beam(contact,amount)
			# The damage helper can cancel this beam on a terminal state. Never
			# restore its old contact, emit sound, or access a destroyed enemy.
			if active: contact.damaged=hit_damage>0.0
		emitted_damage+=amount;delivered_damage+=hit_damage
		last_tick_damage+=hit_damage;last_tick_seconds+=step;damage_seconds+=step;damage_ticks+=1
		left-=step;samples+=1
		if not active or not _combat_eligible(game): break
	peak_samples=maxi(peak_samples,samples)
	if active:
		age+=last_tick_seconds
		sound_timer-=last_tick_seconds
		if sound_timer<=0.0:
			sound_timer=SOUND_INTERVAL
			if not game.muted and game.sounds.has("shot3"):
				game.audio_runtime.play_shot("shot3",-21.0,1.18 if contact.damaged else .94)
				sound_events+=1
		# Natural expiry removes the beam/contact in this same simulation step.
		if game.graze_focus.active_age<0.0 or age>=game.graze_focus.TOTAL_SECONDS-EPSILON: cancel(game)
	return true

func _power(game) -> int:
	var cap: int=game.max_power() if game.has_method("max_power") else NORMAL_DPS.size()
	return clampi(game.power,1,cap)

func _trace(game) -> void:
	var reach_z: float=FAR_Z
	origin=game.player_pos+Vector2(0,-.62)
	endpoint=Vector2(origin.x,reach_z)
	contact.robot_core=false;contact.kind="";contact.index=-1;contact.node_id=0;contact.height=1.25;contact.damaged=false
	var nearest: float=maxf(0.0,origin.y-reach_z)
	for i in range(game.enemies.size()):
		var enemy: Dictionary=game.enemies[i]
		if float(enemy.hp)<=0.0 or not is_instance_valid(enemy.node): continue
		var delta_x: float=absf(float(enemy.pos.x)-origin.x)
		var radius: float=float(enemy.radius)+HALF_WIDTH
		if delta_x>=radius: continue
		var half_chord: float=sqrt(maxf(0.0,radius*radius-delta_x*delta_x))
		var near_z: float=float(enemy.pos.y)+half_chord
		var far_z: float=float(enemy.pos.y)-half_chord
		if far_z>origin.y or near_z<reach_z: continue
		var distance: float=maxf(0.0,origin.y-near_z)
		if distance<nearest:
			nearest=distance;contact.kind="enemy";contact.index=i;contact.node_id=enemy.node.get_instance_id()
			contact.height=.45 if bool(enemy.get("ground",false)) else 1.25
	# Passive facilities share nearest-contact beam occlusion. Runtime labs
	# without a scenery collection keep their original tracing behavior.
	var facilities = game.get("scenery_targets")
	if facilities is Array:
		for i in range(facilities.size()):
			var target: Dictionary=facilities[i]
			if float(target.hp)<=0.0 or not is_instance_valid(target.node): continue
			var delta_x: float=absf(float(target.pos.x)-origin.x)
			var radius: float=float(target.radius)+HALF_WIDTH
			if delta_x>=radius: continue
			var half_chord: float=sqrt(maxf(0.0,radius*radius-delta_x*delta_x))
			var near_z: float=float(target.pos.y)+half_chord
			var far_z: float=float(target.pos.y)-half_chord
			if far_z>origin.y or near_z<reach_z: continue
			var distance: float=maxf(0.0,origin.y-near_z)
			if distance<nearest:
				nearest=distance;contact.kind="scenery";contact.index=i;contact.node_id=target.node.get_instance_id();contact.height=float(target.get("roof_height",.51))+.04
	if game.boss_spawned and not game.boss_dead and game.boss_time>2.0 and is_instance_valid(game.boss):
		BossGeometry.refresh(game)
		game._boss_hit_trace(origin,Vector2(origin.x,reach_z),HALF_WIDTH,boss_trace)
		if bool(boss_trace.get("hit",false)):
			var distance: float=maxf(0.0,origin.y-float(boss_trace.pos.y))
			if distance<nearest:
				nearest=distance;contact.kind="boss";contact.index=-1;contact.node_id=game.boss.get_instance_id();contact.height=1.25;contact.robot_core=bool(boss_trace.get("robot_core",false))
	endpoint=origin+Vector2(0,-nearest)
	contact.pos=endpoint

func draw(canvas, game) -> void:
	visual.draw(canvas,game,self)

func diagnostics() -> Dictionary:
	return {"active":active,"age":age,"damage_seconds":damage_seconds,"damage_ticks":damage_ticks,"emitted_damage":emitted_damage,"delivered_damage":delivered_damage,"last_tick_damage":last_tick_damage,"last_tick_seconds":last_tick_seconds,"peak_samples":peak_samples,"sound_events":sound_events,"contact_kind":contact.kind,"origin":origin,"endpoint":endpoint}
