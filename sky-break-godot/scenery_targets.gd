extends RefCounted
## Data and cached geometry only; main owns scrolling, collision, rewards and stats.
## All coordinates use the existing Vector2(x, world_z) combat plane.

const Harbor := preload("res://mr/harbor_targets.gd")
const THEMES := ["coast"]
const GROUP_TIMES := [[30.0,51.0,75.0]]
const VISUAL_SCALE := 1.35
const ROW_DELAY := 0.54
const START_Z := -11.2
const BANK_COLUMNS := [1.70, 3.18]
const BARREL_HP := 7.2
const WAREHOUSE_HP := 12.0
const BARREL_RADIUS := 0.43
const WAREHOUSE_RADIUS := 0.52
const BARREL_REWARDS := 6
const WAREHOUSE_REWARDS := 10
const REWARD_VALUE := 100
static var _harbor: Dictionary = Harbor.baked()

static func _targets(stage: int) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if stage < 0 or stage >= THEMES.size(): return events
	for cluster in range(3):
		var side := -1.0 if (cluster + stage) % 2 == 0 else 1.0
		var group := "S%d-SC%02d" % [stage + 1, cluster + 1]
		for row in range(3):
			for column in range(2):
				var warehouse := row == 2
				var kind: String = THEMES[stage] + ("_warehouse" if warehouse else "_barrel")
				var id := group + "-T%02d" % (row * 2 + column + 1)
				events.append({
					"id": id, "metric_id": id, "group": group,
					"at": float(GROUP_TIMES[stage][cluster]) + float(row) * ROW_DELAY,
					"kind": kind, "pos": Vector2(side * BANK_COLUMNS[column], START_Z),
					"hp": WAREHOUSE_HP if warehouse else BARREL_HP,
					"radius": (WAREHOUSE_RADIUS if warehouse else BARREL_RADIUS) * VISUAL_SCALE,
					"reward_count": WAREHOUSE_REWARDS if warehouse else BARREL_REWARDS,
					"reward_value": REWARD_VALUE,
					"stage": stage, "side": side, "row": row, "column": column,
					"ground": true, "roof_height": (0.635 if warehouse else 0.463) * VISUAL_SCALE,
					"model_size": Vector3(1.00, 1.085 if warehouse else 0.913, 0.98) * VISUAL_SCALE,
				})
	return events

const GROUP_SIDES := [[-1.0,1.0,1.0]]
static func build() -> Array[Dictionary]:
	var stage := 0
	var events:=_targets(stage)
	for i in range(events.size()):
		var cluster:int=i/6
		var event:Dictionary=events[i]
		var side:float=GROUP_SIDES[stage][cluster]
		event.at=float(GROUP_TIMES[stage][cluster])+float(event.row)*ROW_DELAY
		if cluster==2:
			# Final payoff is one intentional left-to-right sweep, not alternating
			# every target: the second bank arrives after the first collection.
			var member:int=i%6
			side=-1.0 if member<3 else 1.0
			event.at=float(GROUP_TIMES[stage][cluster])+float(member%3)*ROW_DELAY+(4.0 if member>=3 else 0.0)
		event.side=side
		event.pos=Vector2(side*BANK_COLUMNS[int(event.column)],START_Z)
	return events

static func create(kind: String) -> Node3D:
	assert(_harbor.has(kind))
	var model := Node3D.new()
	model.name = kind.to_pascal_case()
	model.scale = Vector3.ONE * VISUAL_SCALE
	model.set_meta("destructible_scenery", true)
	model.set_meta("scenery_kind", kind)
	model.set_meta("supported_land_unit", true)
	var mesh: ArrayMesh = _harbor[kind]
	model.set_meta("model_bounds", mesh.get_aabb())
	model.set_meta("roof_height", mesh.get_aabb().end.y)
	# CombatVisuals.register_actor recursively finds this mesh. Its shared base
	# material is immutable; per-instance hit overlays remain fully independent.
	var instance := MeshInstance3D.new()
	instance.name = "DestructibleSceneryMesh"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(instance)
	return model
