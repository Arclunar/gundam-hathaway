extends Node3D
# Keep the spatial voices on the rig. A plain Node between two Node3Ds
# breaks transform inheritance and leaves both sounds at the map origin.
## Flight-unit feedback, shared by the two movie rigs. No changes to source materials.
const DRIVE = preload("res://assets/audio/sfx/penelope_mf_drive.res")
const SURGE = preload("res://assets/audio/sfx/penelope_mf_surge.res")
const COCKPIT_GAIN_DB := -6.0
## 12-19 user: another Penelope's drive was inaudible at combat range - louder, and it carries further.
const EXTERNAL_GAIN_DB := 10.0
const EXTERNAL_UNIT_SIZE := 1400.0
# Shoulder insets, wingtip vanes and lower flight surfaces on the two imported rigs.
const INSETS := [16,42,31,36,148,153,
	89,95,149,151,5,10,87,96,140,163,144,172,28,9,32,39,40,58,72,135,155,
	2,76,79,158]
const GOLD := preload("res://shaders/penelope_drive.gdshader")
var body:FlightBody
var panels:Array[ShaderMaterial]=[]
var loop_voice:AudioStreamPlayer3D
var pass_voice:AudioStreamPlayer3D
var intensity:=0.0
var hold:=0.0
var latched:=false
var phase:=0.0
var _surge_id := 0
var _movie_active := false
var _observer := false

func set_observer(enabled: bool) -> void:
	if not body.is_player or enabled == _observer: return
	_observer = enabled
	for voice in [loop_voice,pass_voice]:
		Audio.set_player_observer(voice, enabled, Audio.PENELOPE_DRIVE_RANGE)

func movie_state() -> Vector3:
	return Vector3(intensity,phase,_surge_id)

func movie_stop() -> void:
	loop_voice.stop()
	pass_voice.stop()
	for panel in panels: panel.set_shader_parameter("power",0.0)
	_movie_active = false

func movie_frame(sample: Dictionary, dt: float, restart: bool) -> void:
	# Only the voices run independently. The movie clock owns the envelope.
	if restart or not _movie_active:
		set_process(false)
		process_mode = Node.PROCESS_MODE_PAUSABLE
		movie_stop()
		intensity = 0.0
		phase = 0.0
		latched = false
		hold = 0.0
		_surge_id = 0
		_movie_active = true
		loop_voice.play()
	if not sample.has("mf_drive"):
		# Earlier clips still contain speed, boost and cruise morph.
		_step(dt)
		return
	var state: Vector3 = sample.mf_drive
	intensity = state.x
	phase = state.y
	_apply_feedback()
	if not restart and int(state.z) != _surge_id: pass_voice.play()
	_surge_id = int(state.z)

func install(unit:FlightBody) -> void:
	body=unit
	name="PenelopeDrive"
	process_mode=Node.PROCESS_MODE_PAUSABLE
	unit.model_root.add_child(self)
	# Inset geometry shares one intensity per suit. Reuse the overlay for
	# each paint texture, without sharing state across actors or replays.
	var overlays := {}
	for mi:MeshInstance3D in unit.model_root.find_children("*","MeshInstance3D",true,false):
		if not str(mi.name).begins_with("tripo_part_") or int(str(mi.name).trim_prefix("tripo_part_")) not in INSETS: continue
		if not mi.mesh or mi.mesh.get_surface_count()==0 or mi.material_overlay: continue
		var original:=mi.mesh.surface_get_material(0) as BaseMaterial3D
		if not original or not original.albedo_texture: continue
		if overlays.has(original.albedo_texture):
			mi.material_overlay = overlays[original.albedo_texture]
			continue
		var mat:=ShaderMaterial.new()
		overlays[original.albedo_texture] = mat
		mat.shader=GOLD
		mat.set_shader_parameter("paint",original.albedo_texture)
		mi.material_overlay=mat
		panels.append(mat)
	loop_voice=_voice(DRIVE)
	pass_voice=_voice(SURGE)
	loop_voice.play()

func _voice(stream:AudioStream) -> AudioStreamPlayer3D:
	var voice:=AudioStreamPlayer3D.new()
	voice.stream=stream
	voice.bus=Settings.BUS_ENGINE
	voice.unit_size=480 if body.is_player else EXTERNAL_UNIT_SIZE
	# max_distance still culls a voice with attenuation disabled.
	voice.max_distance=0.0 if body.is_player else Audio.PENELOPE_DRIVE_RANGE
	if body.is_player: voice.panning_strength=0.0
	voice.attenuation_model=AudioStreamPlayer3D.ATTENUATION_DISABLED if body.is_player else AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	voice.volume_db=-70.0
	add_child(voice)
	return voice

func _process(dt:float) -> void:
	if not body.alive:
		loop_voice.stop()
		pass_voice.stop()
		for panel in panels: panel.set_shader_parameter("power",0.0)
		set_process(false)
		return
	_step(dt)

func _step(dt: float) -> void:
	var speed:=clampf(body.fm.speed/maxf(1.0,body.fm.max_reachable_speed()),0.0,1.0)
	var load_ratio:=maxf(speed,body.cruise_morph*0.68)
	if body.fm.boosting or body._qb_timer>0: load_ratio=1.0
	var demand:=0.08+0.92*load_ratio
	intensity=lerpf(intensity,demand,1.0-exp(-dt*(8.5 if demand>intensity else 2.6)))
	# A shared envelope keeps the paired vanes in sync, even during load changes.
	var period:=lerpf(2.65,1.45,intensity)
	phase=fmod(phase+dt/period,1.0)
	_apply_feedback()
	hold=maxf(0,hold-dt)
	if load_ratio<0.45: latched=false
	if load_ratio>=0.65 and not latched:
		latched=true
		if hold<=0.0:
			pass_voice.play()
			_surge_id += 1
			hold=4.5

func _apply_feedback() -> void:
	var breath:=smoothstep(0.0,0.34,phase)*(1.0-smoothstep(0.37,1.0,phase))
	var power:=lerpf(0.015+0.105*intensity,0.13+1.02*intensity,breath)
	for panel in panels: panel.set_shader_parameter("power",power)
	var external_gain:=Settings.penelope_drive_volume*0.65 # 12-19 user: own menu setting (ext_engine_volume defaults to silent)
	var cabin_db := COCKPIT_GAIN_DB if body.is_player and Settings.first_person and not _observer else (0.0 if body.is_player else EXTERNAL_GAIN_DB)
	loop_voice.pitch_scale=0.88+0.19*intensity
	loop_voice.volume_db=linear_to_db(maxf(0.0001,intensity*(0.98 if body.is_player else external_gain*0.49))) + cabin_db
	pass_voice.volume_db=linear_to_db(maxf(0.0001,1.14 if body.is_player else external_gain*0.72)) + cabin_db
	loop_voice.max_db=loop_voice.volume_db
	pass_voice.max_db=pass_voice.volume_db
