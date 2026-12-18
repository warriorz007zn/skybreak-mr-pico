extends Node
## One world for both eyes. Run after the flight simulation and before the
## two cameras. The standalone Godot scene uses the very same geometry.
var threats := preload("res://mr/threat_shapes.gd").new()
var pulses := preload("res://mr/pulse_trails.gd").new()
var gems := preload("res://mr/reward_gems.gd").new()


func _ready() -> void:
	process_priority = 90


func _process(_delta: float) -> void:
	var game = get_parent()
	if get_viewport().disable_3d or game.victory_flyby.active:
		threats.clear()
		pulses.clear()
		gems.clear()
		game.rewards.rendered_chip_count = 0
		return
	threats.update(game)
	pulses.update(game)
	gems.update(game)
	game.rewards.rendered_chip_count = gems.rendered_chip_count
