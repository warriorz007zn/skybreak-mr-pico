extends RefCounted
## One ocean and one flight path. Only the eye observing that world changes.
## At the closest part of the pass, ease both cameras to the centre before
## the nose can intersect the near plane. The original fade and awards then
## play once, without stereo offsets or a duplicate animation/audio clock.
const Optics := preload("res://mr/showcase_pair.gd")
const HALF_ANGLE := .0025
const FOCUS := Vector3(0., 0., -10.)
const IDLE := Vector2i(2, 2)

var active := false
var second: SubViewport
var left_lens: Camera3D
var right_lens: Camera3D
var _cover: CanvasLayer


func _attach(shot, right: SubViewport) -> void:
	second = SubViewport.new()
	second.name = "FlybyRight"
	second.handle_input_locally = false
	second.world_3d = shot.viewport.find_world_3d()
	second.render_target_update_mode = SubViewport.UPDATE_DISABLED
	right.add_child(second)
	left_lens = Camera3D.new()
	right_lens = Camera3D.new()
	shot.viewport.add_child(left_lens)
	second.add_child(right_lens)
	right_lens.make_current()
	_cover = CanvasLayer.new()
	_cover.layer = shot.layer
	right.add_child(_cover)
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.size = shot.frame.size
	image.texture = second.get_texture()
	_cover.add_child(image)


func sync(shot, right: SubViewport, strength: float) -> void:
	var showing: bool = shot.active and shot.visible
	if not showing and shot.viewport == null:
		return
	var view: SubViewport = shot.viewport
	if showing and (view.size != right.size or view.msaa_3d != right.msaa_3d):
		view.size = right.size
		view.msaa_3d = right.msaa_3d
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var depth: float = -shot.hero.position.z if showing else 0.
	var angle := HALF_ANGLE * strength * smoothstep(3.8, 11., depth)
	if angle <= 0.:
		if active:
			active = false
			_cover.visible = false
			second.render_target_update_mode = SubViewport.UPDATE_DISABLED
			second.size = IDLE
			shot.camera.make_current()
			if showing:
				view.render_target_update_mode = SubViewport.UPDATE_ONCE
		if not shot.active and view.size != IDLE:
			view.size = IDLE
		return
	if second == null:
		_attach(shot, right)
	if not active or second.size != view.size:
		active = true
		_cover.visible = true
		left_lens.make_current()
		second.size = view.size
		second.msaa_3d = view.msaa_3d
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	second.render_target_update_mode = view.render_target_update_mode
	if view.render_target_update_mode != SubViewport.UPDATE_DISABLED:
		Optics.place(left_lens, shot.camera, FOCUS, -angle)
		Optics.place(right_lens, shot.camera, FOCUS, angle)
