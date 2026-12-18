extends RefCounted
## V12 score-only rewards. The fixed pool also supplies the shared 3D batch.
## Arcs and score labels stay on the HUD. No access to the combat RNG.
## Call burst with a unique per-run event_id; accepted events cannot pay twice.
## Call graze after collision-owner eligibility checks. Bullets pay once;
## live laser edges pay every LASER_GRAZE_INTERVAL of eligible exposure.

const MAX_ENEMY_PICKUPS := 96
const MAX_GRAZE_PICKUPS := 360
const MAX_PICKUPS := MAX_ENEMY_PICKUPS+MAX_GRAZE_PICKUPS
const MAX_POPUPS := 8
const MAX_GRAZE_ARCS := 4
const GRAZE_CHIP_COUNT := 5
const GRAZE_CHIP_VALUE := 3
const LASER_GRAZE_INTERVAL := 0.06
const LASER_GRAZE_EPSILON := 0.00000001
const GRAZE_EFFECT_TIME := 0.42
const GRAZE_CAPTION_TIME := 0.52
const GRAZE_VISUAL_INTERVAL := 0.10
const GRAZE_CAPTION_INTERVAL := 0.72
const GRAZE_PICKUP_LIFETIME := 2.0
const GRAZE_BURST_TIME := 0.42
const GRAZE_BURST_RADIUS := 0.42
const GRAZE_BURST_SPEED := 9.4
const MAX_BURST_ARCS := 12
const MAX_EVENTS := 512
const BURST_TIME := 0.32
const AUTO_MAGNET_TIME := 1.5
const MAGNET_RADIUS := 3.0
const COLLECT_RADIUS := 0.30
const DEFAULT_SEED := 73419
const CHIP_VISUAL_SCALE := 1.30 # Rendering only; collection/magnet radii unchanged.
const GOLD := Color("ffc94f")
const GOLD_LIGHT := Color("ffe5a1")
const GOLD_DARK := Color("9e5b1c")
const INK := Color("17232d")
const GRAZE_CYAN := Color("60e9ff")
const REWARD_TABLE := {
	"fighter": {"count":2,"value":100},
	"heavy": {"count":4,"value":100},
	"ground": {"count":3,"value":100},
	"boss_phase_1": {"count":16,"value":150},
	"boss_phase_2": {"count":24,"value":200},
	"boss_final": {"count":32,"value":250},
}

var pickups: Array[Dictionary] = []
var popups: Array[Dictionary] = []
var graze_arcs: Array[Dictionary] = []
var burst_arcs: Array[Dictionary] = []
var collected_score := 0
var collected_count := 0
var spawned_score := 0
var spawned_count := 0
var graze_count := 0
var laser_graze_count := 0
var last_collect_value := 0
var score_pulse := 0.0
var graze_pulse := 0.0
var graze_caption_age := GRAZE_CAPTION_TIME
var graze_caption_pos := Vector2.ZERO
var graze_caption_value := 0
var graze_caption_laser := false
var peak_pickups := 0
var merged_pickups := 0
var visible_spawned_count := 0
var deferred_graze_ticks := 0
var peak_deferred_graze_ticks := 0
var minimum_merge_age := INF
var pool_allocations := 0
var rendered_chip_count := 0
var _pool: Array[Dictionary] = []
var _free_enemy_slots: Array[Dictionary] = []
var _free_graze_slots: Array[Dictionary] = []
var _queued_graze_ticks := 0
var _queued_graze_angle := 0.0
var _chip_mesh: ArrayMesh
var _chip_instances: MultiMesh
var _events: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _burst_sound_pending := false
var _graze_sound_pending := false
var _collect_sound_pending := 0
var _burst_cooldown := 0.0
var _graze_cooldown := 0.0
var _graze_pitch := 1.03
var _graze_visual_cooldown := 0.0
var _graze_caption_cooldown := 0.0
var _collect_chain := 0
var _chain_time := 0.0

func _init() -> void:
	_build_pool()
	_chip_instances = preload("res://mr/reward_gems.gd").batch(self, false)
	_chip_mesh = _chip_instances.mesh
	reset()

func _build_pool() -> void:
	# Exactly 456 reusable records, created once. No chip nodes, physics,
	# resources, timers or dictionaries are allocated by graze/burst/tick.
	for i in range(MAX_PICKUPS):
		_pool.append({
			"pos":Vector2.ZERO,"previous":Vector2.ZERO,"origin":Vector2.ZERO,
			"velocity":Vector2.ZERO,"age":0.0,"magnet":false,"magnet_age":0.0,
			"phase":0.0,"spin":0.0,"value":0,"units":0,
			"graze":i>=MAX_ENEMY_PICKUPS,
		})
	pool_allocations=_pool.size()

func _fill_slot(chip: Dictionary, pos: Vector2, angle: float, speed: float, value: int, is_graze: bool) -> void:
	var start: Vector2=pos+Vector2.from_angle(angle)*GRAZE_BURST_RADIUS if is_graze else pos
	chip.pos=start; chip.previous=start; chip.origin=pos
	chip.velocity=Vector2.from_angle(angle)*speed
	chip.age=0.0; chip.magnet=false; chip.magnet_age=0.0
	chip.phase=angle; chip.spin=0.0; chip.value=value; chip.units=1
	pickups.append(chip)
	visible_spawned_count+=1
	peak_pickups=maxi(peak_pickups,pickups.size())

func _release_slot(index: int) -> void:
	var chip: Dictionary=pickups[index]
	pickups.remove_at(index)
	if bool(chip.graze): _free_graze_slots.append(chip)
	else: _free_enemy_slots.append(chip)

func reset(seed_value: int = DEFAULT_SEED) -> void:
	pickups.clear()
	_free_enemy_slots.clear()
	_free_graze_slots.clear()
	for chip in _pool:
		if bool(chip.graze): _free_graze_slots.append(chip)
		else: _free_enemy_slots.append(chip)
	popups.clear()
	graze_arcs.clear()
	burst_arcs.clear()
	_events.clear()
	collected_score=0
	collected_count=0
	spawned_score=0
	spawned_count=0
	graze_count=0
	laser_graze_count=0
	last_collect_value=0
	score_pulse=0.0
	graze_pulse=0.0
	graze_caption_age=GRAZE_CAPTION_TIME
	graze_caption_pos=Vector2.ZERO
	graze_caption_value=0
	graze_caption_laser=false
	peak_pickups=0
	merged_pickups=0
	visible_spawned_count=0
	deferred_graze_ticks=0
	peak_deferred_graze_ticks=0
	minimum_merge_age=INF
	rendered_chip_count=0
	_queued_graze_ticks=0
	_queued_graze_angle=0.0
	_chip_instances.visible_instance_count=0
	_burst_sound_pending=false
	_graze_sound_pending=false
	_collect_sound_pending=0
	_burst_cooldown=0.0
	_graze_cooldown=0.0
	_graze_pitch=1.03
	_graze_visual_cooldown=0.0
	_graze_caption_cooldown=0.0
	_collect_chain=0
	_chain_time=0.0
	_rng.seed=seed_value

func burst(pos: Vector2, count: int, value: int, event_id: String) -> bool:
	# A finite event ledger retains the once-only seal for the whole run. A
	# malformed/unbounded caller is rejected rather than evicting old seals.
	if event_id.is_empty() or _events.has(event_id) or _events.size()>=MAX_EVENTS:
		return false
	if count<=0 or count>MAX_ENEMY_PICKUPS or value<=0 or not pos.is_finite():
		return false
	_events[event_id]=true
	spawned_count+=count
	spawned_score+=count*value
	var phase: float=_rng.randf_range(-PI,PI)
	for i in range(count):
		if _free_enemy_slots.is_empty():
			# Saturation coalesces value into a real uncollected chip, never awards
			# points early and never loses a reward. Normal authored bursts fit.
			var merge: Dictionary={}
			for candidate in pickups:
				if not bool(candidate.graze):
					merge=candidate
					break
			merge.value+=value
			merge.units+=1
			merged_pickups+=1
			continue
		var angle: float=phase+(float(i)/float(count))*TAU
		var speed: float=_rng.randf_range(4.0,6.2)
		var chip: Dictionary=_free_enemy_slots.pop_back()
		_fill_slot(chip,pos,angle,speed,value,false)
		chip.spin=_rng.randf_range(-1.2,1.2)
	peak_pickups=maxi(peak_pickups,pickups.size())
	if burst_arcs.size()>=MAX_BURST_ARCS: burst_arcs.pop_front()
	burst_arcs.append({"pos":pos,"age":0.0,"phase":phase,"large":count>=16})
	_burst_sound_pending=true
	return true

func burst_kind(pos: Vector2, kind: String, event_id: String) -> bool:
	if not REWARD_TABLE.has(kind): return false
	var spec: Dictionary=REWARD_TABLE[kind]
	return burst(pos,int(spec.count),int(spec.value),event_id)

static func advance_laser_graze(beam: Dictionary, eligible_dt: float, eligible: bool) -> int:
	# Exactly one scalar per live beam; never one event ID/object per reward.
	# The caller intersects its frame with the beam's active interval and does
	# not invoke this during pause. Ineligible contact clears partial exposure,
	# so warning time, protection and repeated re-entry cannot create rewards.
	if not eligible:
		beam.graze_elapsed=0.0
		return 0
	if not is_finite(eligible_dt) or eligible_dt<=0.0: return 0
	var elapsed: float=float(beam.get("graze_elapsed",0.0))
	if not is_finite(elapsed) or elapsed<0.0: elapsed=0.0
	elapsed+=eligible_dt
	var ticks: int=int(floor((elapsed+LASER_GRAZE_EPSILON)/LASER_GRAZE_INTERVAL))
	beam.graze_elapsed=maxf(0.0,elapsed-float(ticks)*LASER_GRAZE_INTERVAL)
	return ticks

func graze(pos: Vector2, hazard_pos: Vector2 = Vector2.INF, laser: bool = false) -> void:
	# Every accepted graze travels as five real +3 chips; only collection pays.
	# Five distinct births are independent of the ring/caption/audio cooldowns.
	# Grazes intentionally do not enter the finite enemy-event ledger.
	if not pos.is_finite(): return
	graze_count+=1
	if laser: laser_graze_count+=1
	graze_pulse=1.0
	var direction: Vector2=hazard_pos-pos if hazard_pos.is_finite() else Vector2.RIGHT
	if direction.length_squared()<0.0001: direction=Vector2.RIGHT
	_spawn_graze_chips(pos,direction.angle())
	if _graze_visual_cooldown<=0.0:
		if graze_arcs.size()>=MAX_GRAZE_ARCS: graze_arcs.pop_front()
		graze_arcs.append({"pos":pos,"hazard":pos+direction.normalized(),"age":0.0})
		_graze_visual_cooldown=GRAZE_VISUAL_INTERVAL
	if _graze_caption_cooldown<=0.0:
		graze_caption_age=0.0
		graze_caption_pos=pos
		graze_caption_value=GRAZE_CHIP_COUNT*GRAZE_CHIP_VALUE
		graze_caption_laser=laser
		_graze_caption_cooldown=GRAZE_CAPTION_INTERVAL
	elif graze_caption_age<GRAZE_CAPTION_TIME:
		# Coalesce the amount without extending the caption's lifetime or
		# creating a persistent combo counter during a dense bullet pass.
		graze_caption_value+=GRAZE_CHIP_COUNT*GRAZE_CHIP_VALUE
		graze_caption_laser=graze_caption_laser or laser
	_graze_sound_pending=true
	_graze_pitch=1.10 if laser else 1.03

func _spawn_graze_chips(pos: Vector2, hazard_angle: float) -> void:
	spawned_count+=GRAZE_CHIP_COUNT
	spawned_score+=GRAZE_CHIP_COUNT*GRAZE_CHIP_VALUE
	_queued_graze_ticks+=1
	_queued_graze_angle=hazard_angle
	_drain_graze_queue(pos)
	if _queued_graze_ticks>0:
		deferred_graze_ticks+=1
		peak_deferred_graze_ticks=maxi(peak_deferred_graze_ticks,_queued_graze_ticks)

func _make_graze_room() -> bool:
	# Only two already-visible mature chips may coalesce. Never promote an
	# enemy chip or fold a new burst into old value before it has scattered.
	while _free_graze_slots.size()<GRAZE_CHIP_COUNT:
		var receiver: Dictionary={}
		var donor_index := -1
		for i in range(pickups.size()):
			var chip: Dictionary=pickups[i]
			if not bool(chip.graze) or float(chip.age)<GRAZE_BURST_TIME: continue
			if receiver.is_empty(): receiver=chip
			else:
				donor_index=i
				break
		if donor_index<0: return false
		var donor: Dictionary=pickups[donor_index]
		receiver.value+=int(donor.value)
		receiver.units+=int(donor.units)
		minimum_merge_age=minf(minimum_merge_age,minf(float(receiver.age),float(donor.age)))
		merged_pickups+=1
		_release_slot(donor_index)
	return true

func _drain_graze_queue(pos: Vector2) -> void:
	# A scalar backlog handles arbitrary simultaneous synthetic input without
	# allocating an unbounded queue. It retains event multiplicity, not a
	# silently merged pickup: EACH waiting tick must later spawn five chips.
	# Authored gameplay does not exhaust this eight-beam-sized reserve.
	while _queued_graze_ticks>0 and _make_graze_room():
		var sequence: int=visible_spawned_count/GRAZE_CHIP_COUNT
		var phase: float=_queued_graze_angle+PI+float(sequence%13)*.37
		for i in range(GRAZE_CHIP_COUNT):
			var angle: float=phase+float(i)*TAU/float(GRAZE_CHIP_COUNT)
			var speed: float=GRAZE_BURST_SPEED+float(i%3)*.65
			_fill_slot(_free_graze_slots.pop_back(),pos,angle,speed,GRAZE_CHIP_VALUE,true)
		_queued_graze_ticks-=1

func tick(game, dt: float) -> void:
	if not is_finite(dt) or dt<=0: return
	# Main calls at its clamped frame step; substeps also keep the helper safe
	# for tests or unusual long frames without tunnelling through collection.
	var remaining: float=minf(dt,1.0)
	while remaining>0.000001:
		var step: float=minf(remaining,0.05)
		_tick_step(game,step)
		remaining-=step

func _tick_step(game, dt: float) -> void:
	score_pulse=maxf(0.0,score_pulse-dt*3.8)
	graze_pulse=maxf(0.0,graze_pulse-dt*5.2)
	_burst_cooldown=maxf(0.0,_burst_cooldown-dt)
	_graze_cooldown=maxf(0.0,_graze_cooldown-dt)
	_graze_visual_cooldown=maxf(0.0,_graze_visual_cooldown-dt)
	_graze_caption_cooldown=maxf(0.0,_graze_caption_cooldown-dt)
	_chain_time=maxf(0.0,_chain_time-dt)
	if _chain_time<=0: _collect_chain=0
	_tick_visuals(dt)
	var total_value := 0
	var total_units := 0
	var target: Vector2=game.player_pos
	var can_collect: bool=float(game.respawn)<=0.0
	for i in range(pickups.size()-1,-1,-1):
		var chip: Dictionary=pickups[i]
		chip.previous=chip.pos
		chip.age+=dt
		if bool(chip.get("graze",false)) and float(chip.age)>=GRAZE_PICKUP_LIFETIME and can_collect:
			# A bounded graze flight cannot be stranded by unusual player
			# motion. Respawn holds its value invisibly until recovery.
			total_value+=int(chip.value)
			total_units+=int(chip.units)
			_release_slot(i)
			continue
		var burst_time: float=GRAZE_BURST_TIME if bool(chip.graze) else BURST_TIME
		if float(chip.age)<burst_time:
			# Graze chips open a full radial flower for 0.42 s. They are never
			# collectable during scatter, even if a moving hero crosses them.
			chip.velocity=Vector2(chip.velocity).rotated(dt*(.8 if chip.graze else 2.25))
			chip.pos+=Vector2(chip.velocity)*dt
			chip.velocity=Vector2(chip.velocity)*exp(-dt*(2.8 if chip.graze else 3.4))
		else:
			var distance: float=Vector2(chip.pos).distance_to(target)
			if bool(chip.graze) or distance<=MAGNET_RADIUS or float(chip.age)>=AUTO_MAGNET_TIME:
				chip.magnet=true
			if bool(chip.magnet):
				chip.magnet_age+=dt
				var speed: float=minf(23.0,7.0+float(chip.magnet_age)*15.0)
				if can_collect and distance<=maxf(COLLECT_RADIUS,speed*dt):
					total_value+=int(chip.value)
					total_units+=int(chip.units)
					_release_slot(i)
					continue
				# A short tangential entrance arcs into the player. It decays
				# rapidly, then homes directly even while the player is moving.
				var to_player: Vector2=(target-Vector2(chip.pos)).normalized()
				var tangent:=Vector2(-to_player.y,to_player.x)
				var curl: float=sin(float(chip.phase))*0.6*exp(-float(chip.magnet_age)*6.0)
				chip.pos+=(to_player+tangent*curl).normalized()*minf(speed*dt,distance)
			else:
				chip.pos+=Vector2(sin(float(chip.phase)+float(chip.age)*3.0)*0.15,0.5)*dt
	if total_units>0: _award(game,total_value,total_units)
	if _queued_graze_ticks>0: _drain_graze_queue(target)
	_flush_sounds(game)

func _tick_visuals(dt: float) -> void:
	graze_caption_age=minf(GRAZE_CAPTION_TIME,graze_caption_age+dt)
	for i in range(popups.size()-1,-1,-1):
		popups[i].age+=dt
		if float(popups[i].age)>=0.68: popups.remove_at(i)
	for i in range(graze_arcs.size()-1,-1,-1):
		graze_arcs[i].age+=dt
		if float(graze_arcs[i].age)>=GRAZE_EFFECT_TIME: graze_arcs.remove_at(i)
	for i in range(burst_arcs.size()-1,-1,-1):
		burst_arcs[i].age+=dt
		if float(burst_arcs[i].age)>=BURST_TIME: burst_arcs.remove_at(i)

func award_bonus(game, value: int) -> void:
	# A non-chip bonus shares feedback while preserving pickup conservation.
	spawned_score+=value
	_award(game,value,0)
	_flush_sounds(game) # Full-power pickup uses the same score-collect event now.

func _award(game, value: int, units: int) -> void:
	game.score+=value
	collected_score+=value
	collected_count+=units
	last_collect_value=value
	score_pulse=1.0
	# Preserve collected multiplicity, including merged chips. A non-chip
	# full-power conversion produces one onset. Runtime bounds audio only.
	if not bool(game.get("muted")):_collect_sound_pending+=maxi(1,units)
	_chain_time=0.35
	_collect_chain=mini(_collect_chain+1,5)
	if not popups.is_empty() and float(popups[-1].age)<0.14:
		popups[-1].value+=value
	else:
		if popups.size()>=MAX_POPUPS: popups.pop_front()
		popups.append({"pos":Vector2(game.player_pos),"value":value,"age":0.0})

func _flush_sounds(game) -> void:
	if bool(game.get("muted")):_collect_sound_pending=0
	if _burst_sound_pending and _burst_cooldown<=0:
		game.sfx("score_burst",-16.0,1.0)
		_burst_cooldown=0.12
		_burst_sound_pending=false
	if _collect_sound_pending>0:
		if game.has_method("queue_score_collect"):
			game.queue_score_collect(_collect_sound_pending)
		else:
			# Compatibility for reward-only callers with no runtime queue.
			game.sfx("score_collect",-14.0,1.0)
		_collect_sound_pending=0
	if _graze_sound_pending and _graze_cooldown<=0:
		game.sfx("graze",-17.5,_graze_pitch)
		_graze_cooldown=0.075
		_graze_sound_pending=false

func force_collect(game) -> int:
	# Invoke immediately before committing the win/result score. Repeated calls
	# are harmless, including when the last normal tick collected everything.
	var value := pending_score()
	var units := pending_count()
	for i in range(pickups.size()-1,-1,-1): _release_slot(i)
	_queued_graze_ticks=0
	if units>0: _award(game,value,units)
	_flush_sounds(game)
	return value

func active_count() -> int:
	return pickups.size()

func pending_score() -> int:
	var value: int=_queued_graze_ticks*GRAZE_CHIP_COUNT*GRAZE_CHIP_VALUE
	for chip in pickups: value+=int(chip.value)
	return value

func pending_count() -> int:
	var units: int=_queued_graze_ticks*GRAZE_CHIP_COUNT
	for chip in pickups: units+=int(chip.units)
	return units

func draw(hud, game) -> void:
	# The shared scene draws the diamonds behind threats. Keep only the
	# transient collection cues, arcs and score feedback in this pass.
	for arc in burst_arcs:
		var t: float=float(arc.age)/BURST_TIME
		var center: Vector2=game.screen_pos(arc.pos,1.25)
		var radius: float=(11.0+29.0*t)*(1.3 if arc.large else 1.0)
		for spoke in range(6):
			var axis:=Vector2.from_angle(float(arc.phase)+spoke*TAU/6.0+t*0.7)
			hud.draw_line(center+axis*radius*0.72,center+axis*radius,Color(GOLD,(1.0-t)*0.5),1.25,true)
	for arc in graze_arcs:
		var t: float=float(arc.age)/GRAZE_EFFECT_TIME
		var p: Vector2=game.screen_pos(arc.pos,1.25)
		var hazard: Vector2=game.screen_pos(arc.hazard,1.25)
		var angle: float=(hazard-p).angle()
		var radius: float=18.0+t*23.0
		var alpha: float=minf(1.0,(1.0-t)*1.55)
		# A hollow broken ring leaves the hitbox and nearby bullets exposed.
		# Warm filled circles remain hostile; cyan segmented outlines are graze.
		for quarter in range(4):
			var start: float=angle+quarter*PI*.5+0.10
			var end: float=start+1.18
			hud.draw_arc(p,radius,start,end,10,Color(INK,alpha*.72),4.2,true)
			hud.draw_arc(p,radius,start,end,10,Color(GRAZE_CYAN,alpha*.90),2.0,true)
		hud.draw_arc(p,13.0+t*10.0,angle-.64,angle+.64,12,Color("d8fbff",alpha),2.8,true)
		for spark in range(4):
			var axis:=Vector2.from_angle(angle+(float(spark)-1.5)*.42)
			var inner: Vector2=p+axis*(radius+3.0)
			var outer: Vector2=p+axis*(radius+10.0+t*7.0)
			hud.draw_line(inner,outer,Color(INK,alpha*.65),3.6,true)
			hud.draw_line(inner,outer,Color(GRAZE_CYAN,alpha),1.7,true)
	if graze_caption_age<GRAZE_CAPTION_TIME:
		var t: float=graze_caption_age/GRAZE_CAPTION_TIME
		var alpha: float=minf(1.0,(1.0-t)*3.0)
		var label: String=("LASER GRAZE +%d" if graze_caption_laser else "GRAZE +%d")%graze_caption_value
		# Match the HUD's 15px vector alphabet width. Center the caption
		# above the open ring so a supply beside the player cannot mask +15.
		var label_width: float=hud.display_width(label,15.0,1.0)
		var p: Vector2=game.screen_pos(graze_caption_pos,1.25)+Vector2(-label_width*.5,-59-t*11)
		p.x=clampf(p.x,15.0,maxf(15.0,525.0-label_width)); p.y=clampf(p.y,135.0,865.0)
		for offset in [Vector2(-1,0),Vector2(1,0),Vector2(0,-1),Vector2(0,1)]:
			hud.display(label,p+offset,15.0,Color(INK,alpha),1.0)
		hud.display(label,p,15.0,Color(GRAZE_CYAN,alpha),1.0)
	for popup in popups:
		var t: float=float(popup.age)/0.68
		var p: Vector2=game.screen_pos(popup.pos,1.25)+Vector2(15.0,-22.0-t*20.0)
		p.x=clampf(p.x,24.0,442.0)
		p.y=clampf(p.y,127.0,895.0)
		var alpha: float=minf(1.0,(1.0-t)*2.2)
		hud.display("+%d"%int(popup.value),p+Vector2(1,1),10.0,Color(INK,alpha),1.0)
		hud.display("+%d"%int(popup.value),p,10.0,Color(GOLD_LIGHT,alpha),1.0)
