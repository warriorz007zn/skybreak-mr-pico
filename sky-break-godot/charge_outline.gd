extends RefCounted
## Cached whole-airframe charge flash followed by the original pale outline.
## Mesh overlays change only at effect edges; ticking updates one shared uniform.
## No per-frame scene traversal, mesh duplication, lights or postprocess pass.
const OUTLINE = preload("res://charge_outline.gdshader")
const FULL_FLASH = preload("res://charge_full_flash.gdshader")
const FLASH_HOLD_SECONDS := 0.16
const FLASH_FADE_SECONDS := 0.40
const FLASH_SECONDS := FLASH_HOLD_SECONDS + FLASH_FADE_SECONDS
var actor: Node3D
var meshes: Array[MeshInstance3D] = []
var originals: Array[Material] = []
var material: ShaderMaterial
var flash_material: ShaderMaterial
var armed := false
var flash_remaining := 0.0
var _flashed_for_charge := false

func bind(value: Node3D) -> void:
	# Rebinding the same player is also a reset boundary, never a new flash.
	set_armed(false)
	if value==actor: return
	actor=value;meshes.clear();originals.clear()
	if material==null:
		material=ShaderMaterial.new();material.shader=OUTLINE
		flash_material=ShaderMaterial.new();flash_material.shader=FULL_FLASH
		flash_material.next_pass=material
		flash_material.set_shader_parameter("flash_alpha",0.0)
	if is_instance_valid(actor): _collect(actor)

func _collect(node: Node) -> void:
	if node.name=="FlightAfterburner": return
	if node is MeshInstance3D:
		meshes.append(node);originals.append(node.material_overlay)
	for child in node.get_children(): _collect(child)

func set_armed(value: bool) -> void:
	if not value:
		# Cancellation must run even if a caller already cleared armed. Death,
		# discharge and stage/reset paths cannot leave the temporary fill behind.
		var had_overlay: bool=armed or flash_remaining>0.0
		armed=false;flash_remaining=0.0;_flashed_for_charge=false
		if had_overlay:
			if flash_material!=null: flash_material.set_shader_parameter("flash_alpha",0.0)
			_apply_overlay(null,true)
		return
	if value==armed: return
	armed=value
	_apply_overlay(material)

func flash_full() -> void:
	# Only the accepted eighth-graze edge calls this. A restored armed state
	# uses set_armed(true), which deliberately never generates a flash.
	if _flashed_for_charge or not is_instance_valid(actor) or meshes.is_empty(): return
	_flashed_for_charge=true;armed=true;flash_remaining=FLASH_SECONDS
	flash_material.set_shader_parameter("flash_alpha",1.0)
	_apply_overlay(flash_material)

func tick(real_dt: float) -> void:
	if flash_remaining<=0.0 or not is_finite(real_dt) or real_dt<=0.0: return
	flash_remaining=maxf(0.0,flash_remaining-real_dt)
	if flash_remaining<=0.000001:
		flash_remaining=0.0
		flash_material.set_shader_parameter("flash_alpha",0.0)
		_apply_overlay(material if armed else null,not armed)
		return
	# Smoothstep has zero slope at both ends: a readable hold, then a soft
	# return to the existing outline without a visible cutoff or pulse.
	var fade: float=clampf(flash_remaining/FLASH_FADE_SECONDS,0.0,1.0)
	flash_material.set_shader_parameter("flash_alpha",fade*fade*(3.0-2.0*fade))

func _apply_overlay(overlay: Material, restore_originals: bool = false) -> void:
	for i in range(meshes.size()):
		if is_instance_valid(meshes[i]): meshes[i].material_overlay=originals[i] if restore_originals else overlay
