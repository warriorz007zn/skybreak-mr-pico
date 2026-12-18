extends RefCounted
const PATH := "user://skybreak_audio_choices.cfg"
const GROUPS := ["hero_shoot", "boss_alert"]
var values: Dictionary = {"hero_shoot": 1, "boss_alert": 1}
var persistence_status := ""
var session_only := false
var path := PATH
func initialize(settings_path: String = PATH, temporary: bool = false) -> void:
 path=settings_path
 session_only=temporary
 values={"hero_shoot":1,"boss_alert":1}
 var saved: Dictionary={}
 if not session_only:
  var cfg:=ConfigFile.new()
  var result:=cfg.load(path)
  if result==OK:
   for group in GROUPS:saved[group]=cfg.get_value("audio_choices",group,1)
  elif result!=ERR_FILE_NOT_FOUND:persistence_status="无法读取音效选择，已使用方案 1"
 for group in GROUPS:
  if valid_index(saved.get(group)):values[group]=int(saved[group])
static func valid_index(value: Variant) -> bool:
 return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and int(value)>=1 and int(value)<=3
func set_choice(group: String, index: Variant, persist: bool = true) -> bool:
 if group not in GROUPS or not valid_index(index):return false
 values[group]=int(index)
 if persist and not session_only:
  var saved:=false
  var cfg:=ConfigFile.new()
  for key in GROUPS:cfg.set_value("audio_choices",key,values[key])
  saved=cfg.save(path)==OK
  persistence_status="" if saved else "音效选择仅本次有效"
 return true
func resolve(cue: String) -> String:
 if cue in ["shot1","shot2","shot3"]:return "hero_shoot"+str(values.hero_shoot)
 if cue=="boss_alert" and int(values.boss_alert)>1:return "boss_alert"+str(values.boss_alert)
 return cue
func label(group: String) -> String:
 return str(values.get(group,1))+" / 3"
