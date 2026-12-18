extends RefCounted
# Last anchor actually applied to the rendered camera, including mid-tick pose.
# Presentation state only: canonical gameplay projection must mirror this exact instant.
var projection_focus := Vector3.ZERO
## Local simulation clock: the engine, pointer sampling and player steering keep
## real time. Only accepted combat/world time slows, never a global time_scale.
const REQUIRED_GRAZES := 8
const COMBO_WINDOW := .95 # Legacy diagnostics only; charge no longer expires.
const EASE_IN := .14
const HOLD_SECONDS := 1.15
const EASE_OUT := .28
const TOTAL_SECONDS := EASE_IN+HOLD_SECONDS+EASE_OUT
const COOLDOWN_SECONDS := 6.0
const MIN_WORLD_SCALE := .25
const ZOOM_FRACTION := .23
const EDGE_ZOOM_FRACTION := .16

var energy := 0
var real_clock := 0.0
var active_age := -1.0
var cooldown := 0.0
var strength := 0.0
var activations := 0
var recent: Array[float] = []
var camera_base := Transform3D.IDENTITY
var camera_size := 11.8
var bound := false
# Derived presentation-only release; mechanics stop immediately on cancellation.
var camera_release_age := -1.0
var camera_release_strength := 0.0

func bind(camera: Camera3D) -> void:
	if not is_instance_valid(camera): return
	camera_base=camera.transform
	camera_size=camera.size
	bound=true

func reset(camera: Camera3D, reset_statistics := true) -> void:
	real_clock=0.0
	cooldown=0.0
	if reset_statistics: activations=0
	cancel(camera,true)

func cancel(camera: Camera3D, clear_energy: bool = false, smooth_camera: bool = false) -> void:
	var before: float=visual_strength()
	if smooth_camera and before>0.0:
		if strength>0.0 or camera_release_age<0.0:
			camera_release_age=0.0;camera_release_strength=before
	else:
		camera_release_age=-1.0;camera_release_strength=0.0
	if clear_energy: energy=0
	active_age=-1.0
	strength=0.0
	recent.clear()
	if not smooth_camera and bound and is_instance_valid(camera):
		camera.transform=camera_base
		camera.size=camera_size

func visual_strength() -> float:
	var released: float=camera_release_strength*(1.0-smoothstep(0.0,EASE_OUT,camera_release_age)) if camera_release_age>=0.0 else 0.0
	return maxf(strength,released)

func advance(real_dt: float, camera: Camera3D, focus: Vector3) -> float:
	if camera_release_age>=0.0:
		camera_release_age+=maxf(0.0,real_dt)
		if camera_release_age>=EASE_OUT:camera_release_age=-1.0;camera_release_strength=0.0
	real_clock+=real_dt
	cooldown=maxf(0.0,cooldown-real_dt)
	while not recent.is_empty() and real_clock-recent[0]>COMBO_WINDOW: recent.pop_front()
	if active_age>=0.0:
		active_age+=real_dt
		if active_age>=TOTAL_SECONDS:
			active_age=-1.0
			strength=0.0
		elif active_age<EASE_IN: strength=smoothstep(0.0,EASE_IN,active_age)
		elif active_age<EASE_IN+HOLD_SECONDS: strength=1.0
		else: strength=1.0-smoothstep(EASE_IN+HOLD_SECONDS,TOTAL_SECONDS,active_age)
	_apply_camera(camera,focus)
	return lerpf(1.0,MIN_WORLD_SCALE,strength)

func is_full() -> bool:
	return energy>=REQUIRED_GRAZES and active_age<0.0

func register_graze(eligible: bool) -> bool:
	# One accepted graze = one unit. No time window, passive decay or automatic
	# activation. Full-state grazes still score in Rewards but add no energy.
	if not eligible or active_age>=0.0 or energy>=REQUIRED_GRAZES: return false
	energy=mini(REQUIRED_GRAZES,energy+1)
	return is_full()

func trigger_on_attack() -> bool:
	if not is_full(): return false
	energy=0
	active_age=0.0
	strength=0.0
	cooldown=0.0
	activations+=1
	return true

func refresh_view(camera: Camera3D, focus: Vector3) -> void:
	_apply_camera(camera,focus)

func _apply_camera(camera: Camera3D, focus: Vector3) -> void:
	projection_focus=focus
	if not bound or not is_instance_valid(camera): return
	var lateral: float=1.0-smoothstep(2.6,4.35,absf(focus.x))
	var lower: float=1.0-smoothstep(6.0,9.6,focus.z)
	var upper: float=1.0-smoothstep(4.0,7.2,-focus.z)
	# A visibly larger close-up: 1.30x centrally and at least 1.19x at the rim.
	# Cropped incoming hazards receive bounded edge markers in focus_threats.gd.
	# The exact hero anchor and real-time relative input gain stay unchanged.
	var center_weight: float=minf(lateral,minf(lower,upper))
	var amount: float=lerpf(EDGE_ZOOM_FRACTION,ZOOM_FRACTION,center_weight)*visual_strength()
	var relative: Vector3=focus-camera_base.origin
	# Zoom about the actual hero's projected position. Its screen point and the
	# pointer's relative movement gain do not jump when the view begins to zoom.
	var screen_plane: Vector3=camera_base.basis.x*relative.dot(camera_base.basis.x)+camera_base.basis.y*relative.dot(camera_base.basis.y)
	var next: Transform3D=camera_base
	if camera.projection!=Camera3D.PROJECTION_ORTHOGONAL:
		# Dolly on the hero ray preserves its exact screen anchor; gameplay clock,
		# focus energy and collision are unchanged. No affine projection shortcut.
		next.origin+=(focus-camera_base.origin)*amount
	else:
		next.origin+=screen_plane*amount
	camera.transform=next
	camera.size=camera_size if camera.projection==Camera3D.PROJECTION_FRUSTUM else camera_size*(1.0-amount)

func diagnostics() -> Dictionary:
	return {"energy":energy,"capacity":REQUIRED_GRAZES,"armed":is_full(),"activations":activations,"strength":strength,"active_age":active_age,"cooldown":cooldown,"window_count":recent.size(),"real_seconds":real_clock}
