extends RefCounted
## The hero is already resident in the title. Start loading the other
## stage-one PackedScenes during the menu, before any enemy can appear.
## A strong reference keeps Godot's cache alive for the original factories.

const MODELS := ["mig29", "su25", "mirage2000", "f14", "a10", "ah1z", "ka52",
	"t72", "s300", "boss_parts", "white_swan_robot_r26"]
var _pending := PackedStringArray()
var _scenes: Array[PackedScene] = []


func request() -> void:
	for kind in MODELS:
		var path := "res://assets/models/%s.glb" % kind
		if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
			_pending.append(path)
		else:
			push_warning("Unable to schedule %s. It will load at first use." % path)


func finish() -> void:
	# If launch is immediate, finish pending work during stage setup.
	# Each request must have exactly one get, including exit from the menu.
	for path in _pending:
		var scene := ResourceLoader.load_threaded_get(path) as PackedScene
		if scene != null:
			_scenes.append(scene)
		else:
			push_error("Could not prepare stage resource %s" % path)
	_pending.clear()
