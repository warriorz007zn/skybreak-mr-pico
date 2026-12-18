extends Node
const Choices = preload("res://audio_choices.gd")
var choices = Choices.new()
const DEFAULTS_PATH := "res://audio_cue_defaults.json"
const VOICE_LIMIT := 33
const TIMED_CUES := ["boss_laser_charge", "boss_laser_fire", "boss_transform_unlock", "boss_transform_servo", "boss_transform_lock"]
const EFFECT_VOICE_LIMIT := 27
const COLLECT_QUEUE_LIMIT := 16
const COLLECT_INTERVAL := 0.03
const COLLECT_MAX_AGE := 0.55
const BUS_NAME := &"SkyBreakSFX"
var defaults: Dictionary = {}
var sounds: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var shot_voice: AudioStreamPlayer
var boss_laser_voices: Dictionary = {}
var boss_laser_state: Dictionary = {}
var boss_laser_starts := 0
var muted := false
var initialized := false
var missing_sounds: Array[String] = []
var play_count := 0
var owns_bus := false
var cue_last_started: Dictionary = {}
var policy_dropped := 0
var coalesced_count := 0
# Fixed ring: no timers, per-pickup nodes or unbounded event allocation.
var collect_deadlines := PackedFloat64Array()
var collect_head := 0
var collect_pending := 0
var collect_requested := 0
var collect_started := 0
var collect_overflow := 0
var collect_expired := 0
var collect_peak_pending := 0
var collect_next := 0.0
var collect_max_latency := 0.0

func cue_defaults(sound_name: String) -> Dictionary:
	return defaults.get("cues",{}).get(sound_name,{})

func initialize(saved_muted: bool = false, session_only: bool = false) -> void:
	if initialized:
		set_muted(saved_muted)
		return
	initialized = true
	choices.initialize(Choices.PATH,session_only)
	collect_deadlines.resize(COLLECT_QUEUE_LIMIT)
	defaults=JSON.parse_string(FileAccess.get_file_as_string(DEFAULTS_PATH))
	set_muted(saved_muted)
	for sound_name in defaults.cues:
		var path: String = "res://"+str(defaults.cues[sound_name].sourcePath)
		var stream: AudioStreamWAV = load(path) as AudioStreamWAV if ResourceLoader.exists(path) else null
		if stream == null or stream.data.is_empty() or stream.get_length() <= 0.0:
			missing_sounds.append(sound_name)
			push_error("Audio asset unavailable: " + path)
			continue
		sounds[sound_name] = stream
	var bus_index := AudioServer.get_bus_index(BUS_NAME)
	if bus_index == -1:
		bus_index = AudioServer.bus_count
		AudioServer.add_bus(bus_index)
		AudioServer.set_bus_name(bus_index, BUS_NAME)
		AudioServer.set_bus_volume_db(bus_index, -1.0)
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		limiter.release = 0.07
		AudioServer.add_bus_effect(bus_index, limiter)
		owns_bus = true
	for i in range(EFFECT_VOICE_LIMIT):
		var voice := AudioStreamPlayer.new()
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.bus = BUS_NAME
		add_child(voice)
		voice.set_meta("pool", "explosion" if i<6 else ("critical" if i<9 else ("other" if i<11 else "pickup")))
		voices.append(voice)
	shot_voice = AudioStreamPlayer.new()
	shot_voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	shot_voice.bus = BUS_NAME
	add_child(shot_voice)
	for cue in TIMED_CUES:
		var voice := AudioStreamPlayer.new()
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.bus = BUS_NAME
		add_child(voice)
		boss_laser_voices[cue] = voice

func set_muted(value: bool) -> void:
	muted = value
	if muted:
		stop_all()

func stop_all(preserve_final: bool = false) -> void:
	stop_boss_lasers()
	collect_pending=0
	collect_head=0
	collect_next=0.0
	cue_last_started.clear()
	for voice in voices:
		if preserve_final and voice.playing and voice.get_meta("cue_name", "")=="boss_final_explosion": continue
		voice.stop()
	if shot_voice != null:
		shot_voice.stop()

# Read-only projection: no IDs or audio flags are ever written into combat beams.
# A maximum of one charge and one firing texture cover overlapping emitters.
static func boss_laser_windows(lasers: Array) -> Dictionary:
	var windows: Dictionary = {}
	for beam in lasers:
		var age := float(beam.get("age", 0.0))
		var warning := float(beam.get("warning", 0.0))
		var active := float(beam.get("active", 0.0))
		var cue := "boss_laser_charge" if age < warning else "boss_laser_fire"
		var elapsed := age if age < warning else age - warning
		var duration := warning if age < warning else active
		if elapsed < 0.0 or duration <= 0.0 or elapsed >= duration: continue
		if not windows.has(cue) or duration-elapsed > float(windows[cue].duration)-float(windows[cue].elapsed):
			windows[cue] = {"elapsed": elapsed, "duration": duration}
	return windows

# Three audio-only slices of the existing transition. No gameplay state writes.
static func boss_transform_window(remaining: float, total: float = 2.8) -> Dictionary:
	if remaining <= 0.0 or total <= 0.0 or remaining > total: return {}
	var elapsed := total - remaining
	var bounds := [0.0, total * (.32 / 2.8), total * (2.35 / 2.8), total]
	var cues := ["boss_transform_unlock", "boss_transform_servo", "boss_transform_lock"]
	for i in range(3):
		if elapsed < bounds[i+1]: return {cues[i]: {"elapsed": elapsed - bounds[i], "duration": bounds[i+1] - bounds[i]}}
	return {}

func stop_boss_lasers() -> void:
	for voice in boss_laser_voices.values(): voice.stop()
	boss_laser_state.clear()

func sync_boss_lasers(lasers: Array, enabled: bool, _time_scale: float = 1.0, transform_remaining: float = 0.0, transform_total: float = 2.8) -> void:
	var windows := boss_laser_windows(lasers) if enabled and not muted else {}
	if enabled and not muted: windows.merge(boss_transform_window(transform_remaining, transform_total))
	for cue in TIMED_CUES:
		if not boss_laser_voices.has(cue): continue
		var voice: AudioStreamPlayer = boss_laser_voices[cue]
		if not windows.has(cue) or not sounds.has(cue) or not bool(cue_defaults(cue).get("enabled", true)):
			voice.stop()
			boss_laser_state.erase(cue)
			continue
		var window: Dictionary = windows[cue]
		var elapsed := float(window.elapsed)
		var remaining := float(window.duration)-elapsed
		var previous: Dictionary = boss_laser_state.get(cue, {})
		var loops: bool = not cue.begins_with("boss_transform_") or cue == "boss_transform_servo"
		if (not voice.playing and (loops or previous.is_empty())) or elapsed + .000001 < float(previous.get("elapsed", -1.0)):
			# Duplicate only the resource metadata; original PCM and import stay intact.
			var stream: AudioStreamWAV = sounds[cue].duplicate()
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if loops else AudioStreamWAV.LOOP_DISABLED
			stream.loop_begin = 0
			stream.loop_end = stream.data.size() / (4 if stream.stereo else 2)
			voice.stream = stream
			voice.pitch_scale = 1.0
			if loops or elapsed < stream.get_length(): voice.play(fmod(elapsed, stream.get_length()))
			boss_laser_starts += 1
			play_count += 1
		# Fades are inside the authoritative window, never a delayed stop timer.
		var envelope := minf(1.0, minf(elapsed / .008, remaining / .020))
		var gain := float(cue_defaults(cue).get("gainDb", -15.0))
		voice.volume_db = gain + linear_to_db(maxf(.00001, envelope))
		boss_laser_state[cue] = window

func _cue_clock_seconds() -> float:
	return Time.get_ticks_msec() / 1000.0

func _process(delta: float) -> void:
	_tick_score_collect()
	var now:=_cue_clock_seconds()
	for voice in voices:
		if voice.playing and now>float(voice.get_meta("boost_until",-1.0)):
			voice.volume_db=move_toward(voice.volume_db,float(voice.get_meta("base_db",voice.volume_db)),delta*45.0)

func queue_score_collect(count: int) -> bool:
	if count<=0 or muted or not initialized or not sounds.has("score_collect"):return false
	if not bool(cue_defaults("score_collect").get("enabled",true)):return false
	var now:=_cue_clock_seconds()
	_expire_score_collect(now)
	collect_requested+=count
	var accepted:=mini(count,COLLECT_QUEUE_LIMIT-collect_pending)
	for i in range(accepted):
		collect_deadlines[(collect_head+collect_pending+i)%COLLECT_QUEUE_LIMIT]=now+COLLECT_MAX_AGE
	collect_pending+=accepted
	collect_overflow+=count-accepted
	collect_peak_pending=maxi(collect_peak_pending,collect_pending)
	_tick_score_collect()
	return accepted>0

func _expire_score_collect(now: float) -> void:
	while collect_pending>0 and now>collect_deadlines[collect_head]+.000001:
		collect_head=(collect_head+1)%COLLECT_QUEUE_LIMIT
		collect_pending-=1
		collect_expired+=1

func _tick_score_collect() -> void:
	if collect_pending<=0:return
	if muted or not bool(cue_defaults("score_collect").get("enabled",true)):
		collect_pending=0
		return
	var now:=_cue_clock_seconds()
	_expire_score_collect(now)
	if collect_pending<=0 or now<collect_next-.000001:return
	# At most one onset per frame. Never catch up with a simultaneous blast.
	collect_next=now+COLLECT_INTERVAL
	if not play_sfx("score_collect",-14.0,1.0):return
	collect_max_latency=maxf(collect_max_latency,now-(collect_deadlines[collect_head]-COLLECT_MAX_AGE))
	collect_head=(collect_head+1)%COLLECT_QUEUE_LIMIT
	collect_pending-=1
	collect_started+=1

func _coalesce(sound_name: String, group: String, volume_db: float) -> bool:
	var target: AudioStreamPlayer=null
	for voice in voices:
		if not voice.playing or voice.get_meta("pool","")!=group: continue
		if voice.get_meta("cue_name","")!=sound_name: continue
		if target==null or (voice.get_meta("cue_name","")==sound_name and target.get_meta("cue_name","")!=sound_name) or (voice.get_meta("cue_name","")==target.get_meta("cue_name","") and float(voice.get_meta("cue_started",0.0))>float(target.get_meta("cue_started",0.0))): target=voice
	if target==null:return false
	target.volume_db=minf(0.0,maxf(float(target.get_meta("base_db",-12.0)),volume_db)+3.0)
	target.set_meta("boost_until",_cue_clock_seconds()+.04)
	coalesced_count+=1
	play_count+=1
	return true

func play_sfx(sound_name: String, volume_db: float=-8.0, pitch: float=1.0) -> bool:
	sound_name=choices.resolve(sound_name)
	if muted or not sounds.has(sound_name):return false
	var cfg:=cue_defaults(sound_name)
	if not bool(cfg.get("enabled",true)):return false
	if cfg.get("gainDb")!=null:volume_db=float(cfg.gainDb)
	else:volume_db+=float({"hit":3.0,"graze":2.0}.get(sound_name,0.0))
	if cfg.get("pitch")!=null:pitch=float(cfg.pitch)
	var group: String=str(cfg.get("group","other"))
	var priority: int=int(cfg.get("priority",1))
	var now:=_cue_clock_seconds()
	if cue_last_started.has(sound_name) and now-float(cue_last_started[sound_name])<float(cfg.get("minInterval",0.0))-.000001:
		if group in ["explosion","critical"] and _coalesce(sound_name,group,volume_db):return true
		policy_dropped+=1
		return false
	var voice: AudioStreamPlayer=null
	for candidate in voices:
		if candidate.get_meta("pool","")==group and not candidate.playing:
			voice=candidate
			break
	if voice==null and group in ["explosion","critical"]:
		if _coalesce(sound_name,group,volume_db):return true
	# The terminal blast may evict a lower-priority critical onset, never vice versa.
	if voice==null and sound_name=="boss_final_explosion":
		for candidate in voices:
			if candidate.get_meta("pool", "")=="critical" and int(candidate.get_meta("cue_priority", 1))<priority:
				if voice==null or int(candidate.get_meta("cue_priority", 1))<int(voice.get_meta("cue_priority", 1)):
					voice=candidate
		if voice!=null: voice.stop()
	if voice==null and group=="other":
		for candidate in voices:
			if candidate.get_meta("pool","")==group and int(candidate.get_meta("cue_priority",1))<priority:
				voice=candidate
				break
	if voice==null:
		policy_dropped+=1
		return false
	voice.set_meta("cue_priority",priority)
	voice.set_meta("cue_name",sound_name)
	voice.set_meta("cue_started",now)
	voice.stream=sounds[sound_name]
	voice.volume_db=clampf(volume_db,-60.0,0.0)
	voice.set_meta("base_db",voice.volume_db)
	voice.set_meta("boost_until",-1.0)
	voice.pitch_scale=clampf(pitch,.25,4.0)
	voice.play()
	cue_last_started[sound_name]=now
	play_count+=1
	return true

func play_shot(sound_name: String,volume_db: float=-18.0,pitch: float=1.0) -> bool:
	sound_name=choices.resolve(sound_name)
	if muted or not sounds.has(sound_name):return false
	var cfg:=cue_defaults(sound_name)
	if not bool(cfg.get("enabled",true)):return false
	if cfg.get("gainDb")!=null:volume_db=float(cfg.gainDb)
	if cfg.get("pitch")!=null:pitch=float(cfg.pitch)
	shot_voice.stream=sounds[sound_name]
	shot_voice.volume_db=clampf(volume_db,-60.0,0.0)
	shot_voice.pitch_scale=clampf(pitch,.25,4.0)
	shot_voice.play()
	play_count+=1
	return true

func get_status() -> Dictionary:
	return {"audio_choices": choices.values.duplicate(), "audio_choices_status": choices.persistence_status, "initialized": initialized, "muted": muted, "loaded": sounds.size(), "missing": missing_sounds.duplicate(), "play_count": play_count, "policy_dropped":policy_dropped,"coalesced":coalesced_count, "collect_pending":collect_pending,"collect_requested":collect_requested,"collect_started":collect_started,"collect_overflow":collect_overflow,"collect_expired":collect_expired,"collect_peak_pending":collect_peak_pending,"collect_max_latency":collect_max_latency,"boss_laser_starts":boss_laser_starts,"boss_laser_active":boss_laser_state.size(),"voice_limit":VOICE_LIMIT,"backend": "godot_stream"}

func _exit_tree() -> void:
	stop_all()
	if owns_bus:
		var index := AudioServer.get_bus_index(BUS_NAME)
		if index >= 0: AudioServer.remove_bus(index)
