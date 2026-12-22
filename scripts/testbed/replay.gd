extends Node
## Authoritative movie timeline. Only the observer camera has live controls.
const DIR := "res://work/replays/"
const Movie = preload("res://scripts/testbed/replay_movie.gd")
const FORMAT := "hathaway-movie-1"
var _movie := Movie.new()

static var mode := "" # "" | "record" | "play"
static var data := {}
## 12-19 user: Esc menu during playback can open another recording. The scene reloads with that recording's own
## launch args (its .args file) - the testbed and setup() read these instead of the command line once set.
static var args_override := PackedStringArray()
static var current_path := ""

static func launch_args() -> PackedStringArray:
	return args_override if not args_override.is_empty() else OS.get_cmdline_user_args()

## Newest first, at most `limit`.
static func recent(limit := 40) -> Array:
	var files := Array(DirAccess.get_files_at(DIR)).filter(func(f): return f.ends_with(".rpl"))
	files.sort()
	files.reverse()
	return files.slice(0, limit).map(func(f): return DIR + f)

static func open_other(tree: SceneTree, path: String) -> void:
	var args := PackedStringArray()
	var side := FileAccess.open(path.get_basename() + ".args", FileAccess.READ)
	if side != null:
		for line in side.get_as_text().split("\n"):
			if line.strip_edges() != "" and line.strip_edges() != "--record": args.append(line.strip_edges())
		side.close()
	if "--simulation" not in args: args.append("--simulation")
	args.append_array(["--replay", path])
	args_override = args
	tree.paused = false
	tree.reload_current_scene()
static var tick := 0
static var current: Node
var tb: Node
var free_cam: Camera3D
var _cinematic := false
## 12-19 user: two movie cameras, M switches. Classic (default) = the movie-clock schedule; RMB is a temporary look
## that holds HOLD_S then eases back over 3 s. Memory = replay_camera.gd, which takes the dragged angle and X into
## account for every later shot.
var _directors := [preload("res://scripts/testbed/replay_camera_original.gd").new(), preload("res://scripts/testbed/replay_camera.gd").new(), _no_close_director()]
var _mode := 0
var _memory := false
var _director = _directors[0]
const HOLD_S := 2.0
var _hold_left := 0.0
var _blend_s := 2.5
var _cam_mouse := Vector2.ZERO
var _speed := 1.0
var _follow := false # 12-19 user: T = third-person camera that rides with the suit, still movable relative to it
var _follow_rel := Transform3D.IDENTITY
var _follow_yaw := 0.0
var _hint_hidden := false # 12-19 user: H hides the hint line, U hides the HUD
var _ui_hidden := false
var _cam_speed := 300.0 # 12-19 user: free-camera move speed, mouse wheel
var _movie_xf := Transform3D.IDENTITY # 12-19 user: movie shot before the hand orbit
var _grab_at := Vector2.ZERO
var _skip_motion := 0
var _blend_rel := Transform3D.IDENTITY # view at RMB release, relative to the player position
var _blend_t := 0.0 # 1 -> 0: cross-fade from that view to the director's recomposed shot
var _orbit := Vector2.ZERO # RMB drag on the movie camera (yaw, pitch rad), handed to the director on release
## 12-19 user: a drag released while still turning keeps turning and slows down smoothly before the handoff.
var _orbit_vel := Vector2.ZERO # rad/s, measured while dragging
var _orbit_prev := Vector2.ZERO
const COAST_DECAY := 2.5 # 1/s
var _label: Label
var _base_hz := 60
var _record_hz := 60
var _lap := 1
var _restart_requested := false

static func setup(testbed: Node) -> void:
	var args := launch_args()
	var i := args.find("--replay")
	if i >= 0 and args.size() > i + 1:
		var path := args[i + 1]
		if path == "latest": path = latest()
		current_path = path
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
	if mode != "play" and ("--record" in args or "--record" in testbed.launch_args) and testbed.simulation_mode: n.start_recording() # launch_args: the sortie menu's choice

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
		_direct(tick, false)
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

## Runs after every replay key, so it also re-applies after camera switches (set_replay_free resets the HUD).
## U (UI hidden) also hides the cursor, so a clean screen recording has nothing on top.
func _idle_mouse() -> Input.MouseMode:
	return Input.MOUSE_MODE_HIDDEN if _ui_hidden else Input.MOUSE_MODE_VISIBLE

func _apply_ui() -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT): Input.mouse_mode = _idle_mouse()
	var show: bool = not tb.replay_free and not _ui_hidden
	tb.hud.visible = show
	tb.hud.get_parent().visible = show
	tb.weapon_overlay.get_parent().visible = show
	if is_instance_valid(tb._fps_label): tb._fps_label.visible = not _ui_hidden

func _apply_speed() -> void:
	# Keep one recorded frame per original physics interval at every speed.
	Engine.physics_ticks_per_second = maxi(1, roundi(_record_hz * _speed))
	Engine.time_scale = _speed

func _update_label() -> void:
	if _label == null: return
	_label.visible = not tb.replay_free and not _hint_hidden
	_label.text = "循环回放 第 %d 轮 · %s · %.2fx%s · F1 驾驶舱/机外 · C 电影跟拍 · M 记忆导演 · G 无特写镜头 · V 自由相机 · T 跟随相机 · H 隐藏提示 · U 隐藏界面和鼠标 · 电影镜头右键拖动定角度 R 复位 · X 特写进/出 · P 暂停 · [ ] 速度 · 滚轮 镜头移速 %.0f · 空格+A/D 滚转 · F10 退出" % [_lap, "自由飞行视角" if tb.replay_free else "跟随玩家", _speed, " · 已暂停" if get_tree().paused else "", _cam_speed]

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

## 12-19 user: a recording that crosses waves is cut into one file per wave. Called just before the next wave spawns,
## so each new segment starts with its wave's enemies entering (playback spawns the launch wave in their slots).
func split_segment(next_wave: int) -> void:
	if mode != "record": return
	save("_wave%02d" % (next_wave - 1))
	if mode != "": return # save failed: keep recording into the same file
	start_recording()
	if is_instance_valid(tb.hud) and is_instance_valid(tb.hud.notify):
		tb.hud.notify.push("recording", tb.hud.notify.Kind.INFO, "录制分段", "第 %d 波已保存，继续录制第 %d 波" % [next_wave - 1, next_wave], 3.0)

func save(suffix := "") -> void:
	if mode != "record": return
	if suffix == "" and is_instance_valid(tb) and "wave_number" in tb: suffix = "_wave%02d" % tb.wave_number
	if data.frame_count == 0:
		_finish_segment("没有录到模拟帧，未保存")
		return
	var base := DIR + "replay_" + Time.get_datetime_string_from_system().replace(":", "-") + suffix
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
	if _follow: # leave the follow camera for the free / movie camera in place
		_follow = false
		_cinematic = movie
		if movie: _direct(maxi(0, tick - 1), true)
		return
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
		_direct(maxi(0, tick - 1), true)
	# V from a tracking shot releases the camera at the current composition.

func _toggle_follow() -> void:
	if not is_instance_valid(tb.player) or not is_instance_valid(tb.chase): return
	_cam_mouse = Vector2.ZERO
	if _follow:
		_follow = false
		_cinematic = false
		tb.chase.make_current()
		tb.set_replay_free(false)
		_movie.set_observer(false)
		return
	_cinematic = false
	if not tb.replay_free: _start_exterior()
	_follow = true
	_follow_yaw = _suit_yaw()
	_follow_rel = _follow_frame().affine_inverse() * free_cam.global_transform

func _suit_yaw() -> float:
	var nose: Vector3 = -tb.player.global_basis.z
	return atan2(-nose.x, -nose.z) if absf(nose.y) < 0.98 else _follow_yaw

## Heading-only frame: the camera turns with the suit but not with its rolls and pitch.
func _follow_frame() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _follow_yaw), tb.player.global_position)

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
			KEY_C: _movie_key(0)
			KEY_G: _movie_key(2)
			KEY_V:
				_switch_camera()
			KEY_T:
				_toggle_follow()
			KEY_H: _hint_hidden = not _hint_hidden
			KEY_R: if _mode != 0: _director.set_bias(Vector2.ZERO) # movie camera back to its own angles (eases)
			KEY_X: if _cinematic and _mode != 0: _director.toggle_close()
			KEY_M: _movie_key(1)
			KEY_U: _ui_hidden = not _ui_hidden
			KEY_P: get_tree().paused = not get_tree().paused
			KEY_BRACKETLEFT: _speed = maxf(0.25, _speed * 0.5)
			KEY_BRACKETRIGHT: _speed = minf(4.0, _speed * 2.0)
			_: return
		_apply_speed()
		_update_label()
		_apply_ui()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and free_cam.current and not (_cinematic and _mode == 0): # C = original, no hand orbit
		# 12-19 user: no cursor on screen while dragging the camera (screen recording); captured mode still reports motion
		if event.pressed:
			_grab_at = get_viewport().get_mouse_position()
			_skip_motion = 2 # capturing warps the cursor; that warp arrives as one big motion event
			if _blend_t > 0.0: _movie_xf = free_cam.global_transform; _blend_t = 0.0 # grab the view as shown
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			Input.mouse_mode = _idle_mouse()
			Input.warp_mouse(_grab_at) # cursor back where the drag started
	elif event is InputEventMouseButton and event.pressed and not _cinematic and free_cam.current and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_cam_speed = clampf(_cam_speed * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), 20.0, 6000.0)
		_update_label()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _skip_motion > 0:
		_skip_motion -= 1
	elif event is InputEventMouseMotion and _cinematic and _mode != 0 and free_cam.current and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_orbit.x -= event.relative.x * 0.005
		_orbit.y = clampf(_orbit.y - event.relative.y * 0.005, -1.2 - _director.bias.y, 1.2 - _director.bias.y)
	elif event is InputEventMouseMotion and not _cinematic and free_cam.current and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_cam_mouse += event.relative

func _direct(at_tick: int, cut: bool) -> void:
	_director.step(free_cam, tb.player, at_tick, _record_hz, cut, tb.replay_units())
	_movie_xf = free_cam.global_transform

## Movie camera + temporary hand orbit around the player (RMB held), easing back once released.
func _orbit_movie(_real: float) -> void:
	var dragging := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if dragging and _real > 0.0:
		_orbit_vel = _orbit_vel.lerp((_orbit - _orbit_prev) / _real, 1.0 - exp(-_real * 12.0))
	elif _orbit != Vector2.ZERO and _orbit_vel.length() > 0.05: # released mid-turn: coast
		_orbit += _orbit_vel * _real
		_orbit.y = clampf(_orbit.y, -1.2 - _director.bias.y, 1.2 - _director.bias.y)
		_orbit_vel *= exp(-_real * COAST_DECAY)
	_orbit_prev = _orbit
	if not dragging and _orbit != Vector2.ZERO and _orbit_vel.length() <= 0.05:
		# 12-19 user: keep the dragged angle - hand it to the director, which composes every later shot around it.
		# The physics tick has already reset free_cam to the director's unrotated shot: rebuild the dragged view.
		var held := _orbited(_movie_xf, _orbit)
		if _memory: _director.set_bias(_director.bias + _orbit, true)
		_hold_left = 0.0 if _memory else HOLD_S # classic: a temporary look - hold it, then ease back
		_blend_s = 2.5 if _memory else 3.0
		_movie_xf = held # paused: hold the view until the director steps again
		_blend_rel = Transform3D(held.basis, held.origin - tb.player.global_position)
		_blend_t = 1.0
		_orbit = Vector2.ZERO
		_orbit_prev = Vector2.ZERO
		_orbit_vel = Vector2.ZERO
	var pivot: Vector3 = tb.player.global_position
	if _orbit.length_squared() < 1e-8:
		free_cam.global_transform = _movie_xf
		if _blend_t > 0.0: # the director's framing differs a little from the dragged one: fade, don't jump
			if _hold_left > 0.0: _hold_left -= _real
			else: _blend_t = maxf(0.0, _blend_t - _real / _blend_s) # slow ease into the movie shot
			var shot := Transform3D(_movie_xf.basis, _movie_xf.origin - pivot)
			var mixed := shot.interpolate_with(_blend_rel, smoothstep(0.0, 1.0, _blend_t))
			free_cam.global_transform = Transform3D(mixed.basis, pivot + mixed.origin)
		return
	free_cam.global_transform = _orbited(_movie_xf, _orbit)

## Third camera (12-19 user): the classic schedule without close-ups; X holds one, X again eases back slowly.
static func _no_close_director():
	var d = preload("res://scripts/testbed/replay_camera_classic.gd").new()
	d.manual_close = true
	return d

## C / M / G: classic / memory / no-close-up movie camera. The key of the running one goes back to the follow view;
## another one's key switches cameras with an ease from the current view.
func _movie_key(mode: int) -> void:
	if _cinematic and free_cam.current and tb.replay_free:
		if mode == _mode:
			_switch_camera(true) # same key: leave the movie camera
			return
		_set_director(mode)
		_blend_rel = Transform3D(free_cam.global_basis, free_cam.global_position - tb.player.global_position)
		_blend_t = 1.0
		_hold_left = 0.0
		_blend_s = 2.0
		_orbit = Vector2.ZERO
		_orbit_vel = Vector2.ZERO
		_direct(maxi(0, tick - 1), true)
		return
	_set_director(mode)
	_switch_camera(true)

func _set_director(mode: int) -> void:
	_mode = mode
	_memory = mode == 1
	_director = _directors[mode]

func _orbited(shot: Transform3D, by: Vector2) -> Transform3D:
	var pivot: Vector3 = tb.player.global_position
	var turn := Basis(Vector3.UP, by.x) * Basis(shot.basis.x.normalized(), by.y)
	return Transform3D(turn * shot.basis, pivot + turn * (shot.origin - pivot))

func _process(delta: float) -> void:
	if mode == "record" and _label.visible: # Esc pause holds the recording; resuming continues the same file
		_label.text = "‖ 录制已暂停 · 继续游戏后接着录" if get_tree().paused else "● REC   O 停止录制"
	if mode == "play" and _cinematic and free_cam != null and free_cam.current and is_instance_valid(tb.player):
		_orbit_movie(delta / maxf(Engine.time_scale, 0.01))
		return
	if mode != "play" or _cinematic or free_cam == null or not free_cam.current or tb.pause_menu_open() or tb.scoreboard_open: return
	var real := delta / maxf(Engine.time_scale, 0.01) # camera moves in real time, even when paused
	if _follow and is_instance_valid(tb.player):
		_follow_yaw = lerp_angle(_follow_yaw, _suit_yaw(), 1.0 - exp(-real * 4.0))
		free_cam.global_transform = _follow_frame() * _follow_rel
	free_cam.rotate_object_local(Vector3.UP, -_cam_mouse.x * 0.004) # local yaw: stays right after a roll
	free_cam.rotate_object_local(Vector3.RIGHT, -_cam_mouse.y * 0.004)
	_cam_mouse = Vector2.ZERO
	var side := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var rolling := Input.is_physical_key_pressed(KEY_SPACE) # 12-19 user: Space + A/D rolls the camera
	if rolling: free_cam.rotate_object_local(Vector3.FORWARD, side * 1.2 * real)
	var v := Vector3(0.0 if rolling else side,
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := _cam_speed * (5.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	free_cam.global_position += free_cam.global_basis * v * speed * real
	if _follow and is_instance_valid(tb.player): _follow_rel = _follow_frame().affine_inverse() * free_cam.global_transform
