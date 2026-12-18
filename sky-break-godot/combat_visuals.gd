extends RefCounted
## Shared Compatibility/WebGL-safe hit overlays. Actor caches are built once at
## spawn; hits/ticks allocate no materials, meshes, node lists or per-hit timers.
## Surface materials/overrides and the authored model geometry are never edited.

const NEAR_BREAK_RATIO := .28
const PALE_COLOR := Color(.91,.97,1.0,1.0)
const BREAK_COLOR := Color(.27,.025,.045,1.0)
const PALE_ALPHA := .23
const BREAK_ALPHA := .31
const PALE_SECONDS := .16
const BREAK_SECONDS := .24
const ALPHA_STEPS := 12

class ActorState extends RefCounted:
	var id: int
	var actor: WeakRef
	var boss := false
	var meshes: Array[MeshInstance3D] = []
	var originals: Array[Material] = []
	var exit_callback: Callable
	var remaining := 0.0
	var elapsed := 0.0
	var duration := PALE_SECONDS
	var palette := 0
	var applied_palette := -1
	var level := 0
	var active := false

static var hit_overlay_enabled := true
static var _actors: Dictionary = {}
static var _ordered: Array[ActorState] = []
static var _pale: Array[StandardMaterial3D] = []
static var _dark_red: Array[StandardMaterial3D] = []

static func _prepare_materials() -> void:
	if not _pale.is_empty(): return
	for palette in range(2):
		for level in range(ALPHA_STEPS+1):
			var material := StandardMaterial3D.new()
			material.resource_name = "HitPale_%02d"%level if palette==0 else "HitPhaseBreak_%02d"%level
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
			material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			material.cull_mode = BaseMaterial3D.CULL_BACK
			material.disable_receive_shadows = true
			material.render_priority = 1
			var tint := PALE_COLOR if palette==0 else BREAK_COLOR
			tint.a = (PALE_ALPHA if palette==0 else BREAK_ALPHA)*float(level)/ALPHA_STEPS
			material.albedo_color = tint
			if palette==0: _pale.append(material)
			else: _dark_red.append(material)

static func register_actor(actor: Node3D, is_boss := false) -> void:
	if not hit_overlay_enabled: return
	if not is_instance_valid(actor): return
	var id := actor.get_instance_id()
	if _actors.has(id):
		var existing: ActorState = _actors[id]
		existing.boss = is_boss
		return
	_prepare_materials()
	var state := ActorState.new()
	state.id = id
	state.actor = weakref(actor)
	state.boss = is_boss
	_collect(actor,state)
	state.exit_callback = _on_actor_exiting.bind(id)
	actor.tree_exiting.connect(state.exit_callback,CONNECT_ONE_SHOT)
	_actors[id] = state
	_ordered.append(state)

static func _collect(node: Node, state: ActorState) -> void:
	if node is MeshInstance3D and node.mesh!=null:
		state.meshes.append(node)
		state.originals.append(node.material_overlay)
	for child in node.get_children(): _collect(child,state)

## Pass the remaining fraction of the CURRENT phase after damage is applied.
## Normal boss hits use the same restrained pale flash as ordinary enemies;
## only the last 28% of each phase uses the muted dark-red warning palette.
static func on_hit(actor: Node3D, phase_ratio := 1.0) -> void:
	if not is_instance_valid(actor): return
	var state: ActorState = _actors.get(actor.get_instance_id())
	if state==null: return # Register once at spawn, never allocate on the hit path.
	var near_break := state.boss and is_finite(phase_ratio) and phase_ratio<=NEAR_BREAK_RATIO
	var palette := 1 if near_break else 0
	# A palette change is a new cue. Repeated same-palette impacts preserve the
	# pulse phase, including multiple projectiles accepted in the same frame.
	if not state.active or state.palette!=palette: state.elapsed = 0.0
	state.duration = BREAK_SECONDS if near_break else PALE_SECONDS
	state.remaining = state.duration
	state.palette = palette
	state.active = true
	_apply_level(state,_pulse_level(state))

## Tick only with accepted gameplay simulation time. Pausing does not age pulses.
static func tick(dt: float) -> void:
	if dt<=0.0 or not is_finite(dt): return
	for index in range(_ordered.size()-1,-1,-1):
		var state := _ordered[index]
		if not is_instance_valid(state.actor.get_ref()):
			_remove(state,false)
			continue
		if not state.active: continue
		state.remaining = maxf(0.0,state.remaining-dt)
		state.elapsed = fmod(state.elapsed+dt,12.0)
		if state.remaining<=0.0: _restore(state)
		else: _apply_level(state,_pulse_level(state))

static func _pulse_level(state: ActorState) -> int:
	# Refresh lifetime on sustained fire without resetting pulse phase. Repeated
	# impacts stay gently animated instead of converging to an opaque white slab.
	# Bosses need a discernible trough even while P5 keeps refreshing the timer.
	# Alpha remains bounded at 0.23 pale / 0.31 red; no brightness accumulation.
	var wave := .675+.325*cos(state.elapsed*TAU/.24) if state.boss else .78+.22*cos(state.elapsed*TAU/.19)
	var fade := clampf(state.remaining/state.duration,0.0,1.0)
	return clampi(roundi(ALPHA_STEPS*wave*fade),1,ALPHA_STEPS)

static func _apply_level(state: ActorState, level: int) -> void:
	if level==state.level and state.palette==state.applied_palette: return
	state.level = level
	state.applied_palette = state.palette
	var overlay: Material = _pale[level] if state.palette==0 else _dark_red[level]
	for mesh in state.meshes:
		if is_instance_valid(mesh): mesh.material_overlay = overlay

static func _restore(state: ActorState) -> void:
	if state.active:
		for index in range(state.meshes.size()):
			var mesh := state.meshes[index]
			if is_instance_valid(mesh): mesh.material_overlay = state.originals[index]
	state.active = false
	state.level = 0
	state.applied_palette = -1
	state.remaining = 0.0
	state.elapsed = 0.0

static func clear_hit(actor: Node3D) -> void:
	if not is_instance_valid(actor): return
	var state: ActorState = _actors.get(actor.get_instance_id())
	if state!=null: _restore(state)

static func clear_actor(actor: Node3D) -> void:
	if not is_instance_valid(actor): return
	var state: ActorState = _actors.get(actor.get_instance_id())
	if state!=null: _remove(state,true)

static func _on_actor_exiting(id: int) -> void:
	var state: ActorState = _actors.get(id)
	if state!=null: _remove(state,false)

static func _remove(state: ActorState, disconnect: bool) -> void:
	_restore(state)
	var actor: Node3D = state.actor.get_ref() as Node3D
	if disconnect and is_instance_valid(actor) and actor.tree_exiting.is_connected(state.exit_callback):
		actor.tree_exiting.disconnect(state.exit_callback)
	_actors.erase(state.id)
	_ordered.erase(state)
	state.meshes.clear()
	state.originals.clear()

static func reset() -> void:
	while not _ordered.is_empty(): _remove(_ordered.back(),true)

static func phase_health_ratio(hp: float, max_hp: float, phase: int) -> float:
	if not is_finite(hp) or not is_finite(max_hp) or max_hp<=0.0: return 1.0
	var floor_ratio := .68 if phase<=0 else (.34 if phase==1 else 0.0)
	var span := .32 if phase<=0 else .34
	return clampf((hp/max_hp-floor_ratio)/span,0.0,1.0)

## Read-only diagnostics for deterministic allocation/lifecycle checks.
static func diagnostics() -> Dictionary:
	var active := 0
	var meshes := 0
	for state in _ordered:
		if state.active: active+=1
		meshes+=state.meshes.size()
	return {"actors":_actors.size(),"active":active,"cached_meshes":meshes,"shared_materials":_pale.size()+_dark_red.size()}
