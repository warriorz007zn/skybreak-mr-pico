extends Node2D
## V20: exact supplied emblem, runtime transparency, whole-composite pulse.
const ART = preload("res://assets/ui/boss_warning_reference.png")
const SOURCE_RECT := Rect2(0,0,521,293)
const DISPLAY_RECT := Rect2(40,224,460,460.0*293.0/521.0)
const PERIOD_SECONDS := 2.0
const MIN_BRIGHTNESS := .72
const EFFECT := preload("res://assets/ui/boss_warning_local_blink.gdshader")
var elapsed_seconds := 0.0
var brightness := 1.0

func _ready() -> void:
	var effect := ShaderMaterial.new()
	effect.shader=EFFECT
	material=effect
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	visible=false
	z_index=40

func show_warning(elapsed: float) -> void:
	elapsed_seconds=maxf(0,elapsed)
	brightness=MIN_BRIGHTNESS+(1.0-MIN_BRIGHTNESS)*(.5+.5*cos(TAU*elapsed_seconds/PERIOD_SECONDS))
	material.set_shader_parameter("whole_opacity",brightness)
	visible=true
	queue_redraw()

func _draw() -> void:
	draw_texture_rect_region(ART,DISPLAY_RECT,SOURCE_RECT,Color.WHITE,false,true)
