extends SceneTree
## Run this scene-tree test with a real audio driver to exercise the mixer as
## well as the transforms. No gameplay scene or changes to saved settings.
var failed := 0
var passed := 0
var stage := Node3D.new()
var listener := Camera3D.new()
var tap := AudioEffectCapture.new()
var settings
var rig
var drive

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("MF ", "PASS " if ok else "FAIL ", message)

func _level() -> float:
	await create_timer(0.16).timeout
	tap.clear_buffer()
	await create_timer(0.38).timeout
	var frames := tap.get_buffer(tap.get_frames_available())
	var sum := 0.0
	for v in frames: sum += v.length_squared()
	var db := linear_to_db(maxf(1e-8,sqrt(sum / (2.0 * maxi(1, frames.size())))))
	print("MF rms ", db, " frames ", frames.size())
	return db

func _spawn(pilot: bool):
	rig = load("res://scripts/flight/flight_body.gd").new()
	rig.is_player = pilot
	rig.cruise_morph = 1.0
	rig.model_root = Node3D.new()
	stage.add_child(rig.model_root)
	rig.model_root.position = Vector3(0, -17.8, 0)
	drive = load("res://scripts/flight/penelope_drive.gd").new()
	drive.install(rig)
	drive.hold = 30.0
	await process_frame
	for voice in [drive.loop_voice, drive.pass_voice]:
		check(voice.bus == "ENGINE" and voice.global_position.is_equal_approx(rig.model_root.global_position), "voice parent and bus, pilot=%s" % pilot)
		check(is_zero_approx(voice.max_distance) if pilot else voice.max_distance == 3200, "distance budget, pilot=%s" % pilot)
	check(drive.loop_voice.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "drive loops")
	check(drive.pass_voice.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "surge plays once")

func _drop():
	rig.model_root.free()
	rig.free()

func _run() -> void:
	settings = root.get_node("Settings")
	var original:float = settings.ext_engine_volume
	settings.ext_engine_volume = 0.0
	root.add_child(stage)
	root.add_child(listener)
	stage.global_position = Vector3(3000,1800,1500)
	listener.global_position = stage.global_position + Vector3(0,12,-5)
	listener.make_current()
	var bus := AudioServer.get_bus_index("ENGINE")
	var slot := AudioServer.get_bus_effect_count(bus)
	tap.buffer_length = 1.2
	AudioServer.add_bus_effect(bus,tap)
	var mix := AudioServer.get_driver_name() != "Dummy"
	print("MF driver ",AudioServer.get_driver_name())
	await _spawn(true)
	rig.model_root.hide()
	if mix: check(await _level() > -45.0, "audible in cockpit away from map origin")
	stage.position += Vector3(10000,0,-7000)
	stage.rotation.y = 0.8
	for voice in [drive.loop_voice,drive.pass_voice]:
		check(voice.global_position.is_equal_approx(rig.model_root.global_position), "source follows moving rig")
	if mix: check(await _level() > -45.0, "own drive is not cut off by a distant camera")
	rig.alive = false
	await process_frame
	await process_frame
	check(not drive.loop_voice.playing and not drive.pass_voice.playing, "no voices on inactive unit")
	_drop()
	listener.global_position = stage.global_position + Vector3(0,12,35)
	await _spawn(false)
	if mix: check(await _level() < -72.0, "external volume OFF")
	settings.ext_engine_volume = 1.0
	if mix: check(await _level() > -53.0, "nearby external drive audible at 100 percent")
	stage.global_position += Vector3(4000,0,0)
	if mix: check(await _level() < -72.0, "external cutoff follows the emitter")
	_drop()
	AudioServer.remove_bus_effect(bus,slot)
	settings.ext_engine_volume = original
	print("MF RESULT ",passed," passed ", failed, " failed")
	quit(1 if failed else 0)
