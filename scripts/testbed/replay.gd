extends Node
## 12-11 user: record a whole test run and play it back (not a video): free-fly camera or follow the player.
##
## How: the run is re-simulated. Recording stores the launch args, the RNG seed, every physics tick's player command
## (+ the input adapter's persistent toggles), testbed events (N / F7), and once a second a state snapshot of every unit.
## Playback relaunches with the same args and seed, feeds the recorded commands instead of live input, and snaps any
## unit that drifted back to its snapshot (Jolt / frame-order differences would otherwise accumulate).
## shortcut: a replay is a re-simulation; anything not driven by the player command, the seed or N / F7 (console
## touches, F6) can differ. Upgrade to full state streaming if that matters.
##
## Keys while replaying: V free camera <-> follow player · free camera: WASD / Q E / mouse (hold RMB), Shift fast ·
## P pause · [ ] speed 0.25x..4x · F10 quit.
const DIR := "res://work/replays/" # project folder (runs are always from the project, never exported)
const SNAP_EVERY := 10 # physics ticks (6 per second)
const DRIFT_M := 2.0

static var mode := "" # "" | "record" | "play"
static var data := {}
static var tick := 0
static var current: Node
static var injected := 0
static var injecting := false # true while the replay issues a recorded console action
static var drift_max := 0.0 # play: largest correction applied (m), printed at exit
static var drift_snaps := 0

var tb: Node
var free_cam: Camera3D
var _cam_mouse := Vector2.ZERO
var _speed := 1.0
var _label: Label

static func setup(testbed: Node) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--replay")
	if i >= 0 and args.size() > i + 1:
		var path := args[i + 1]
		if path == "latest": path = latest()
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			push_error("REPLAY: cannot open " + path)
			return
		data = f.get_var()
		mode = "play"
		print("REPLAY play %s (%d ticks)" % [path, data.commands.size()])
	elif "--record" in args:
		mode = "record"
		data = {"args": args, "seed": randi(), "commands": [], "adapter": [], "events": [], "snaps": {}}
		print("REPLAY recording")
	else:
		return
	seed(int(data.seed))
	tick = 0
	var n = load("res://scripts/testbed/replay.gd").new()
	n.tb = testbed
	n.name = "Replay"
	n.process_mode = Node.PROCESS_MODE_ALWAYS
	current = n
	testbed.add_child(n)

## Newest recording file (for `--replay latest`).
static func latest() -> String:
	var best := ""
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".rpl") and f > best: best = f
	return DIR + best

static func _vars(o: Object) -> Dictionary:
	var out := {}
	for p in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.type in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_STRING]:
			out[p.name] = o.get(p.name)
	return out

## Called by the Simulation player right after it samples input, once per physics tick.
static func filter_command(player: Node, cmd):
	if mode == "record":
		data.commands.append(_vars(cmd))
		var adapter := _vars(player.input_adapter)
		for k in ["mouse_delta", "aim_delta", "wheel_steps"]: adapter.erase(k)
		data.adapter.append(adapter)
		if tick % SNAP_EVERY == 0: data.snaps[tick] = _snapshot(player)
	elif mode == "play":
		if tick < data.commands.size():
			var rec: Dictionary = data.commands[tick]
			cmd.defend_held = false # absent in old recordings
			for k in rec: cmd.set(k, rec[k])
			for k in data.adapter[tick]: player.input_adapter.set(k, data.adapter[tick][k])
			if data.snaps.has(tick): _restore(player, data.snaps[tick])
		else:
			for k in _vars(cmd): if typeof(cmd.get(k)) == TYPE_BOOL: cmd.set(k, false)
			if is_instance_valid(current) and is_instance_valid(current._label): current._label.text = "回放结束 · F10 退出 · V 切换视角"
	if is_instance_valid(current): current._fire_events()
	tick += 1
	return cmd

static func event(name: String, payload = null) -> void:
	if mode == "record": data.events.append([tick, name, payload])

func _fire_events() -> void:
	if mode != "play": return
	for e in data.events:
		if int(e[0]) == tick:
			match str(e[1]):
				"respawn": tb._spawn_enemies()
				"reset": tb._reset()
				"wave": tb._spawn_wave_staggered()
				"console":
					injecting = true
					var r: Dictionary = preload("res://scripts/simulation/console_command.gd").execute(tb.hud, e[2][0], e[2][1])
					if r.get("ok", false): injected += 1
					injecting = false

static func _snapshot(player: Node) -> Dictionary:
	var out := {}
	for u in Game.units:
		if not is_instance_valid(u): continue
		var s := {"xf": u.global_transform, "hp": u.hp, "alive": u.alive}
		if u.get("dynamics") != null: s["v"] = u.dynamics.linear_velocity
		elif u.get("fm") != null: s["v"] = u.fm.velocity
		out[str(u.get_path())] = s
	return out

static func _restore(player: Node, snap: Dictionary) -> void:
	for u in Game.units:
		if not is_instance_valid(u): continue
		var s = snap.get(str(u.get_path()))
		if s == null or not u.alive: continue
		if not s.alive:
			u.destroy(null, "replay")
			continue
		u.hp = s.hp
		var d: float = u.global_position.distance_to(s.xf.origin)
		drift_max = maxf(drift_max, d)
		if d > DRIFT_M: drift_snaps += 1
		if d > DRIFT_M:
			u.global_transform = s.xf
			if u.get("dynamics") != null:
				u.dynamics.reset(s.xf.origin, s.xf.basis)
				u.dynamics.linear_velocity = s.v
			elif u.get("fm") != null: u.fm.velocity = s.v

func _ready() -> void:
	if mode != "play": return
	var layer := CanvasLayer.new()
	layer.layer = 125
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(20, 160)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	layer.add_child(_label)
	free_cam = Camera3D.new()
	free_cam.far = 60000.0
	add_child(free_cam)
	_update_label()

func _update_label() -> void:
	if _label == null: return
	_label.text = "回放中 · %s · %.2fx%s · V 切换视角 · P 暂停 · [ ] 速度 · F10 退出" % ["自由飞行视角" if free_cam.current else "跟随玩家", _speed, " · 已暂停" if get_tree().paused else ""]

func _exit_tree() -> void:
	if mode == "record": save()
	if mode == "play": print("REPLAY done at tick %d / %d · max drift %.1f m · %d corrections · console actions replayed ok %d" % [tick, data.commands.size(), drift_max, drift_snaps, injected])
	if current == self: current = null
	Engine.time_scale = 1.0

func save() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var path := DIR + "replay_%s.rpl" % Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var(data)
	f.close()
	var side := FileAccess.open(path.get_basename() + ".args", FileAccess.WRITE) # launcher relaunches with these
	side.store_string("\n".join(PackedStringArray(data.args).duplicate()))
	side.close()
	print("REPLAY saved %s (%d ticks, %d events) -> %s" % [path, data.commands.size(), data.events.size(), ProjectSettings.globalize_path(path)])
	mode = ""

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and mode == "record": save()

func _input(event: InputEvent) -> void:
	if mode != "play": return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V:
				if free_cam.current:
					free_cam.current = false
					var cam = tb.player.camera if is_instance_valid(tb.player) and tb.player.get("camera") != null else tb.chase
					if is_instance_valid(cam): cam.make_current()
				else:
					var cur := get_viewport().get_camera_3d()
					if cur != null: free_cam.global_transform = cur.global_transform
					free_cam.make_current()
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_P: get_tree().paused = not get_tree().paused
			KEY_BRACKETLEFT: _speed = maxf(0.25, _speed * 0.5)
			KEY_BRACKETRIGHT: _speed = minf(4.0, _speed * 2.0)
			_: return
		Engine.time_scale = _speed
		_update_label()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and free_cam.current and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_cam_mouse += event.relative

func _process(delta: float) -> void:
	if mode != "play" or free_cam == null or not free_cam.current: return
	var real := delta / maxf(Engine.time_scale, 0.01) # camera moves in real time, independent of replay speed / pause
	if get_tree().paused: real = get_process_delta_time()
	free_cam.rotate_y(-_cam_mouse.x * 0.004)
	free_cam.rotate_object_local(Vector3.RIGHT, -_cam_mouse.y * 0.004)
	_cam_mouse = Vector2.ZERO
	var v := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := 1500.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 300.0
	free_cam.global_position += free_cam.global_basis * v * speed * real
