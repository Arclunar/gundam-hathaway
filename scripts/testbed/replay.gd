extends Node
## Authoritative movie timeline. Only the observer camera has live controls.
const DIR := "res://work/replays/"
const Movie = preload("res://scripts/testbed/replay_movie.gd")
const FORMAT := "hathaway-movie-1"
var _movie := Movie.new()

static var mode := "" # "" | "record" | "play"
static var data := {}
static var tick := 0
static var current: Node
var tb: Node
var free_cam: Camera3D
var _cinematic := false
var _director := preload("res://scripts/testbed/replay_camera.gd").new()
var _cam_mouse := Vector2.ZERO
var _speed := 1.0
var _label: Label
var _base_hz := 60
var _record_hz := 60
var _lap := 1
var _restart_requested := false

static func setup(testbed: Node) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--replay")
	if i >= 0 and args.size() > i + 1:
		var path := args[i + 1]
		if path == "latest": path = latest()
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			push_error("REPLAY: cannot open " + path)
			testbed.get_tree().quit(2)
			return
		var clip = f.get_var()
		f.close()
		if not clip is Dictionary or clip.get("format") != FORMAT or clip.get("frame_count",0) <= 0 or clip.get("blocks",[]).size() != ceili(float(clip.frame_count)/Movie.BLOCK):
			push_error("REPLAY: invalid movie " + path)
			testbed.get_tree().quit(2)
			return
		data = clip
		mode = "play"
		print("REPLAY movie %s (%d ticks)" % [path, data.frame_count])
	else:
		mode = ""
		data = {}
	tick = 0
	var n = load("res://scripts/testbed/replay.gd").new()
	n.tb = testbed
	n._base_hz = Engine.physics_ticks_per_second
	n._record_hz = int(data.get("hz", n._base_hz))
	n.process_physics_priority = 1000
	n.name = "Replay"
	n.process_mode = Node.PROCESS_MODE_ALWAYS
	current = n
	testbed.add_child(n)
	if mode != "play" and "--record" in args and testbed.simulation_mode: n.start_recording()

func start_recording() -> void:
	if mode != "": return
	var args: PackedStringArray = tb.launch_args.duplicate()
	if "--simulation" not in args: args.append("--simulation")
	_movie = Movie.new()
	data = {"format":FORMAT,"args":args,"hz":_base_hz,"frame_count":0,"blocks":[],"rigs":{},"board_states":{}}
	tick = 0
	Audio.movie_sound.connect(_capture_sound)
	mode = "record"
	_label.text = "● REC   O 停止录制"
	_label.show()
	print("REPLAY recording")

func _capture_sound(key: String, at, volume: float, pitch: float, distance: float) -> void:
	if mode == "record" and not get_tree().paused:
		_movie.remember_sound(key,at,volume,pitch,distance)

func toggle_recording() -> void:
	if mode == "play": return
	if mode == "record":
		save()
	elif tb.simulation_mode:
		start_recording()
	else:
		tb.hud.notify.push("rec_mode", tb.hud.notify.Kind.INFO, "录制", "请先按 F6 切换到模拟操控", 2.5)


## Newest recording file (for `--replay latest`).
static func latest() -> String:
	var best := ""
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".rpl") and f > best: best = f
	return DIR + best

func request_restart() -> void:
	if mode != "play": return
	_restart_requested = true
	get_tree().paused = false

func begin_movie() -> void:
	_movie.freeze(tb)
	_movie.prepare_boards(data)
	get_tree().physics_frame.connect(_before_tick)

func _before_tick() -> void:
	if mode != "play" or get_tree().paused: return
	var begin := Time.get_ticks_usec()
	if _restart_requested or tick >= data.frame_count:
		_restart_requested = false
		tick = 0
		_lap += 1
		_movie.rewind()
		_update_label()
	if not _movie.show_frame(tb,data,tick):
		push_error("REPLAY: invalid movie block at tick %d" % tick)
		get_tree().quit(2)
		return
	if _cinematic:
		_director.step(free_cam, tb.player, tick, _record_hz)
	var elapsed := Time.get_ticks_usec() - begin
	if elapsed > 33333:
		print("REPLAY slow tick=%d time=%.3f lap=%d apply_ms=%.1f" % [tick,float(tick)/_record_hz,_lap,elapsed*0.001])
	tick += 1

func _physics_process(_delta: float) -> void:
	if mode != "record" or get_tree().paused or tb.resetting: return
	if not is_instance_valid(tb.player) or not tb.player.is_inside_tree() or tb.player.is_queued_for_deletion(): return
	_movie.capture(tb,data)
	tick = data.frame_count

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 125
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(20, 160)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	layer.add_child(_label)
	if mode != "play":
		_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_label.offset_left = -280
		_label.offset_top = 8
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.hide()
		return
	_apply_speed()
	free_cam = Camera3D.new()
	free_cam.far = 60000.0
	free_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(free_cam)
	_update_label()

func _apply_speed() -> void:
	# Keep one recorded frame per original physics interval at every speed.
	Engine.physics_ticks_per_second = maxi(1, roundi(_record_hz * _speed))
	Engine.time_scale = _speed

func _update_label() -> void:
	if _label == null: return
	_label.visible = not tb.replay_free
	_label.text = "循环回放 第 %d 轮 · %s · %.2fx%s · F1 驾驶舱/机外 · C 电影跟拍 · V 自由相机 · P 暂停 · [ ] 速度 · F10 退出" % [_lap, "自由飞行视角" if tb.replay_free else "跟随玩家", _speed, " · 已暂停" if get_tree().paused else ""]

func _exit_tree() -> void:
	if mode == "record":
		save()
		if mode == "record": _movie.finish_block(data)
	if current == self:
		current = null
		mode = ""
		data = {}
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = _base_hz

func save() -> void:
	if mode != "record": return
	if data.frame_count == 0:
		_finish_segment("没有录到模拟帧，未保存")
		return
	var base := DIR + "replay_" + Time.get_datetime_string_from_system().replace(":", "-")
	var stem := base
	var index := 0
	while FileAccess.file_exists(stem + ".rpl") or FileAccess.file_exists(stem + ".args"):
		index += 1
		stem = base + "_%04d" % index
	var path := stem + ".rpl"
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR)) != OK or not _write_segment(stem):
		push_error("REPLAY save failed: " + path)
		_label.text = "保存失败 · 仍在录制 · O 重试"
		return
	print("REPLAY saved %d frames -> %s" % [data.frame_count, ProjectSettings.globalize_path(path)])
	_finish_segment("已保存 " + path.get_file())

func _write_segment(stem: String) -> bool:
	var side := FileAccess.open(stem + ".args", FileAccess.WRITE)
	if side == null: return false
	side.store_string("\n".join(data.args))
	var ok := side.get_error() == OK
	side.close()
	if not ok: return false
	var f := FileAccess.open_compressed(stem + ".rpl", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null: return false
	# A failed save must not leave a short block in the middle of a resumed movie.
	_movie.finish_block(data)
	var full_blocks: int = data.blocks.size()
	_movie.flush(data)
	f.store_var(data)
	ok = f.get_error() == OK
	f.close()
	if not ok and data.blocks.size() > full_blocks: _movie.recover_tail(data)
	return ok

func _finish_segment(message: String) -> void:
	Audio.movie_sound.disconnect(_capture_sound)
	mode = ""
	_movie = Movie.new()
	data = {}
	tick = 0
	_label.hide()
	if is_instance_valid(tb.hud) and tb.hud.is_inside_tree() and is_instance_valid(tb.hud.notify):
		tb.hud.notify.push("recording", tb.hud.notify.Kind.INFO, "录制结束", message, 3.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and mode == "record": save()

func _switch_camera(movie := false) -> void:
	if not is_instance_valid(tb.player) or not is_instance_valid(tb.chase): return
	_cam_mouse = Vector2.ZERO
	if tb.replay_free and movie == _cinematic:
		_cinematic = false
		tb.chase.make_current()
		tb.set_replay_free(false)
		_movie.set_observer(false)
		return
	_cinematic = movie
	if not tb.replay_free:
		_start_exterior()
	if movie:
		_director.step(free_cam, tb.player, maxi(0, tick - 1), _record_hz, true)
	# V from a tracking shot releases the camera at the current composition.

func _start_exterior() -> void:
	var player: Node3D = tb.player
	var height: float = tb.player.profile.target_height
	free_cam.global_transform = tb.chase.global_transform
	free_cam.far = tb.chase.far
	free_cam.fov = tb.chase.base_fov
	# Never start the observer inside the cockpit or the F1 transition.
	if tb.chase.first_person or free_cam.global_position.distance_to(player.global_position) < height * 1.35:
		var frame := player.global_basis.orthonormalized()
		free_cam.global_position = player.global_position + frame * Vector3(0.75, 0.5, 2.35) * height
		free_cam.look_at(player.global_position, frame.y)
	free_cam.make_current()
	tb.set_replay_free(true)
	_movie.set_observer(true)

func _input(event: InputEvent) -> void:
	if mode != "play" or tb.pause_menu_open() or tb.scoreboard_open: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_C:
				_switch_camera(true)
			KEY_V:
				_switch_camera()
			KEY_P: get_tree().paused = not get_tree().paused
			KEY_BRACKETLEFT: _speed = maxf(0.25, _speed * 0.5)
			KEY_BRACKETRIGHT: _speed = minf(4.0, _speed * 2.0)
			_: return
		_apply_speed()
		_update_label()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and not _cinematic and free_cam.current and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_cam_mouse += event.relative

func _process(delta: float) -> void:
	if mode != "play" or _cinematic or free_cam == null or not free_cam.current or tb.pause_menu_open() or tb.scoreboard_open: return
	var real := delta / maxf(Engine.time_scale, 0.01) # camera moves in real time, even when paused
	free_cam.rotate_y(-_cam_mouse.x * 0.004)
	free_cam.rotate_object_local(Vector3.RIGHT, -_cam_mouse.y * 0.004)
	_cam_mouse = Vector2.ZERO
	var v := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := 1500.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 300.0
	free_cam.global_position += free_cam.global_basis * v * speed * real
