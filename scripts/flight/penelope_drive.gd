extends Node3D
# Keep the spatial voices on the rig. A plain Node between two Node3Ds
# breaks transform inheritance and leaves both sounds at the map origin.
## Flight-unit feedback, shared by the two movie rigs. No changes to source materials.
const DRIVE = preload("res://assets/audio/sfx/penelope_mf_drive.res")
const SURGE = preload("res://assets/audio/sfx/penelope_mf_surge.res")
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

func install(unit:FlightBody) -> void:
	body=unit
	name="PenelopeDrive"
	process_mode=Node.PROCESS_MODE_PAUSABLE
	unit.model_root.add_child(self)
	for mi:MeshInstance3D in unit.model_root.find_children("*","MeshInstance3D",true,false):
		if not str(mi.name).begins_with("tripo_part_") or int(str(mi.name).trim_prefix("tripo_part_")) not in INSETS: continue
		if not mi.mesh or mi.mesh.get_surface_count()==0 or mi.material_overlay: continue
		var original:=mi.mesh.surface_get_material(0) as BaseMaterial3D
		if not original or not original.albedo_texture: continue
		var mat:=ShaderMaterial.new()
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
	voice.unit_size=480
	# max_distance still culls a voice with attenuation disabled.
	voice.max_distance=0.0 if body.is_player else 3200.0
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
	var speed:=clampf(body.fm.speed/maxf(1.0,body.fm.max_reachable_speed()),0.0,1.0)
	var load_ratio:=maxf(speed,body.cruise_morph*0.68)
	if body.fm.boosting or body._qb_timer>0: load_ratio=1.0
	var demand:=0.08+0.92*load_ratio
	intensity=lerpf(intensity,demand,1.0-exp(-dt*(8.5 if demand>intensity else 2.6)))
	# A shared envelope keeps the paired vanes in sync, even during load changes.
	var period:=lerpf(2.65,1.45,intensity)
	phase=fmod(phase+dt/period,1.0)
	var breath:=smoothstep(0.0,0.34,phase)*(1.0-smoothstep(0.37,1.0,phase))
	var power:=lerpf(0.015+0.105*intensity,0.13+1.02*intensity,breath)
	for panel in panels: panel.set_shader_parameter("power",power)
	hold=maxf(0,hold-dt)
	var external_gain:=Settings.ext_engine_volume*0.65
	loop_voice.pitch_scale=0.88+0.19*intensity
	loop_voice.volume_db=linear_to_db(maxf(0.0001,intensity*(0.98 if body.is_player else external_gain*0.49)))
	pass_voice.volume_db=linear_to_db(maxf(0.0001,1.14 if body.is_player else external_gain*0.72))
	loop_voice.max_db=loop_voice.volume_db
	pass_voice.max_db=pass_voice.volume_db
	if load_ratio<0.45: latched=false
	if load_ratio>=0.65 and not latched:
		latched=true
		if hold<=0.0:
			pass_voice.play()
			hold=4.5
