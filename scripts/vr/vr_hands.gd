extends Node
## 12-25 user: flying with the two VR controllers (docs/design/vr_controller_mode_2026-12-25.md). Tilting the left hand is
## the stick, the lever is wherever the hand is when its grip is squeezed; pushed past the notch = afterburner, pulled
## back = brake. 12-26 user: thrust is on the thumbsticks: left = ahead / back / sideways, right = up / down.
## Blades locked: both grips squeezed and both hands pushed forward = full thrust into the enemy (_tick_duel()).
## The right hand points the gun while its grip is squeezed, like the right mouse button. Everything is Original, not the film.
## Keyboard and mouse stay live: this only adds to the command the input adapter builds (adapter.pad).
## Poses are read in the seat's frame (the XR origin), so turning the hull or the head does not move the levers.
const BOOST_M := 0.125 # travel from the zero: afterburner notch, stop
const END_M := 0.14
const BRAKE_M := 0.085
const BACK_M := 0.10
const NOTCH_M := 0.01 # a notch is left this much earlier than it is entered
const STICK_DEAD := 4.0 # degrees
const TWIST_DEAD := 7.0 # leaning the wrist always twists it a little
const STICK_FULL := 25.0
const WRIST_M := 0.07 # tilting turns the hand about the wrist, this far behind the palm: must not work the lever
const AIM_RESPONSE := 25.0 # 1/s, takes the tremor out of the pointing hand
const HOLD_S := 0.25 # shorter = tap
const LOST_S := 0.5 # a hand out of sight this long: its thumbstick still counts
const RECENTRE_S := 0.8 # right thumbstick held down
const SHOVE_M := [0.02, 0.10] # blades locked: slack, full thrust; both hands
const SHOVE_BACK_M := 0.10
const TOUCH_M := 0.012 # fingertip this close to the glass = pressed
const RUMBLE := [0.0, 0.4, 1.0]
const CONFIG := "user://vr.cfg"
const PALE := Color("9396cc")
const AMBER := Color("ffb060")
var rig # vr_rig.gd
var tb
var fake: Array = [] # tests: two dictionaries like _read() returns
var seen := false # a controller has been tracked: from now on this node takes part
var flying := false
var force := 0.0 # blades locked: 0..1, how hard both hands push
var boost := false
var brake := false
var turn := Vector3.ZERO # command.rotation
var grabbed := [false, false]
var strength := 2 # index into RUMBLE
var _pads: Array = [] # per hand [grip pose, aim pose] XRController3D
var _now: Array = [{}, {}]
var _btn := {} # "0grip" .. -> {down, edge, up, t}
var _blocked := {} # held while the mode changed: ignored until released
var _zero_z := 0.0
var _gun := Vector3.FORWARD # seat frame, smoothed
var _zero_at := [Vector3.ZERO, Vector3.ZERO]
var _zero_basis := Basis.IDENTITY
var _lost := [0.0, 0.0]
var _zone := 0
var _duel := false
var _duel_held := false
var _duel_back := false
var _duel_zero := [0.0, 0.0]
var _duel_step := 0
var _duel_side := 0
var _stick_was := [Vector2.ZERO, Vector2.ZERO]
var _recentred := false
var _buzz := 0.0
var _flick := [Vector2i.ZERO, Vector2i.ZERO] # thumbstick pushed fully this way
var _flicked := [Vector2i.ZERO, Vector2i.ZERO] # new this tick
var _bound = null
var _locked := false
var _pointer := 1 # hand that points in menus
var _at := Vector2.INF # menu cursor, HUD pixels
var _pressed_key := [-1, -1]
var _gfx: MeshInstance3D
var _cursor: Control
var _models: Array = [] # per hand {root, parts: name -> [MeshInstance3D, colour, rest position]}

func _ready() -> void:
	name = "VrHands"
	process_priority = 1001 # after the rig
	process_physics_priority = -1000 # before the suit reads its command
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK: strength = clampi(int(cfg.get_value("vr", "rumble", 2)), 0, 2)
	for side in 2:
		var pair := []
		for pose: StringName in [&"grip", &"aim"]:
			if rig.preview: break
			var c := XRController3D.new()
			c.tracker = [&"left_hand", &"right_hand"][side]
			c.pose = pose
			rig.origin.add_child(c)
			pair.append(c)
		_pads.append(pair)
	for side in 2: _models.append(_build_controller(side))
	_gfx = MeshInstance3D.new()
	_gfx.mesh = ImmediateMesh.new()
	_gfx.material_override = rig.console._paint(Color.WHITE)
	_gfx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gfx.custom_aabb = AABB(Vector3.ONE * -60.0, Vector3.ONE * 120.0)
	rig.origin.add_child(_gfx)
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	_cursor = Control.new()
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.hide()
	layer.add_child(_cursor)
	_cursor.draw.connect(func():
		_cursor.draw_arc(Vector2.ZERO, 11.0, 0.0, TAU, 32, Color.WHITE, 2.5, true)
		_cursor.draw_circle(Vector2.ZERO, 3.0, Color.WHITE))

# ================================================================ reading
func _read(side: int) -> Dictionary:
	if not fake.is_empty(): return fake[side]
	if _pads[side].is_empty(): return {"ok": false}
	var g: XRController3D = _pads[side][0]
	if not g.get_has_tracking_data(): return {"ok": false}
	return {"ok": true, "pose": g.transform, "aim": _pads[side][1].transform, "stick": g.get_vector2("primary"),
		"grip": g.get_float("grip"), "trigger": g.get_float("trigger"), "click": g.is_button_pressed("primary_click"),
		"a": g.is_button_pressed("ax_button"), "b": g.is_button_pressed("by_button"), "menu": g.is_button_pressed("menu_button")}

func _poll(delta: float) -> void:
	for side in 2:
		_now[side] = _read(side)
		var n: Dictionary = _now[side]
		if n.ok and not seen:
			seen = true
			var tracker := XRServer.get_tracker([&"left_hand", &"right_hand"][side]) as XRPositionalTracker
			print("VR controllers: ", tracker.profile if tracker != null else "made up")
		for key: String in ["grip", "trigger", "click", "a", "b", "menu"]:
			var id := str(side) + key
			var b: Dictionary = _btn.get_or_add(id, {"down": false, "edge": false, "up": false, "t": 0.0})
			var raw = n.get(key, false)
			var down: bool = raw if raw is bool else float(raw) > (0.35 if b.down else 0.55)
			if _blocked.has(id):
				if not down: _blocked.erase(id)
				down = false
			b.edge = down and not b.down
			b.up = b.down and not down
			if b.edge: b.t = 0.0
			elif down: b.t += delta
			b.down = down
		var s: Vector2 = n.get("stick", Vector2.ZERO)
		var way: Vector2i = _flick[side]
		if s.length() < 0.4: way = Vector2i.ZERO
		elif s.length() > 0.7 and way == Vector2i.ZERO:
			way = Vector2i(int(signf(s.x)), 0) if absf(s.x) > absf(s.y) else Vector2i(0, int(signf(s.y)))
		_flicked[side] = way if way != _flick[side] else Vector2i.ZERO
		_flick[side] = way

func _b(side: int, key: String) -> Dictionary: return _btn[str(side) + key]
func _tap(side: int, key: String) -> bool: return _b(side, key).up and _b(side, key).t < HOLD_S
func _hold(side: int, key: String) -> bool: return _b(side, key).down and _b(side, key).t >= HOLD_S

# ================================================================ modes
func _physics_process(delta: float) -> void:
	_poll(delta)
	if not seen: return
	var fight: bool = rig.fighting
	if fight and not is_same(_bound, tb.player): _bind(tb.player)
	if fight != flying:
		_drop()
		flying = fight
		return
	if flying: _fly(delta)
	else: _menu()

func _bind(p) -> void:
	_bound = p
	_drop()
	if p.get("input_adapter") == null: return
	p.input_adapter.pad = self
	p.require_window_focus = false # the controllers do not need the desktop window in front
	p.beam_fired.connect(func(): _pulse(1, 0.8, 0.09))
	p.gun_fired.connect(func(): _pulse(1, 0.25, 0.03))
	p.damaged.connect(func(amount, _source, _kind): for side in 2: _pulse(side, clampf(float(amount) / 800.0, 0.25, 1.0), 0.15))

func _notification(what: int) -> void:
	# Keys held while the window loses focus never report their release; the levers are not affected.
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and seen and is_instance_valid(_bound) and _bound.get("input_adapter") != null:
		_bound.input_adapter.pad = null
		_bound.input_adapter.clear()
		_bound.input_adapter.pad = self

## Called by the input adapter whenever the flight input is reset (pause, AI takeover, defeat).
func clear() -> void:
	if flying: _drop()

func _drop() -> void:
	force = 0.0
	_duel = false
	boost = false
	brake = false
	turn = Vector3.ZERO
	grabbed = [false, false]
	_zone = 0
	for id: String in _btn:
		if _btn[id].down: _blocked[id] = true
		_btn[id].merge({"down": false, "edge": false, "up": false}, true)

## The view was recentred: the zero points are no longer where the hands are.
func let_go() -> void:
	boost = false
	brake = false
	turn = Vector3.ZERO
	for side in 2: if grabbed[side]: _blocked[str(side) + "grip"] = true
	grabbed = [false, false]

# ================================================================ flying
static func curve(degrees: float, dead: float) -> float:
	var x := clampf((absf(degrees) - dead) / (STICK_FULL - dead), 0.0, 1.0)
	return signf(degrees) * x * x

func _fly(delta: float) -> void:
	for side in 2:
		if _now[side].ok:
			if _lost[side] > 0.0 and grabbed[side]: _grab(side) # back in sight: the lever is where the hand is now
			_lost[side] = 0.0
			_stick_was[side] = _now[side].stick
			if _b(side, "grip").edge: _grab(side)
		else:
			_lost[side] += delta
			if _lost[side] > LOST_S: _stick_was[side] = Vector2.ZERO
		if not _b(side, "grip").down: grabbed[side] = false
	_tick_duel(delta)
	if grabbed[0] and _now[0].ok and not _duel:
		_tick_lever(delta)
		turn = _stick()
	else:
		boost = false
		brake = false
		_zone = 0
		turn = Vector3.ZERO
	if grabbed[1] and _now[1].ok:
		_gun = _gun.slerp(-_now[1].aim.basis.z.normalized(), 1.0 - exp(-AIM_RESPONSE * delta)).normalized()
	var click := _b(1, "click") # both PICO keys belong to the headset
	if click.edge: _recentred = false
	if click.down and click.t >= RECENTRE_S and not _recentred:
		_recentred = true
		_pulse(1, 0.6, 0.08)
		rig.recentre()
	if click.up and not _recentred: _key(KEY_V) # the lens on the locked target
	var locked: bool = is_instance_valid(tb.lock) and tb.lock.is_locked()
	if locked and not _locked:
		_pulse(1, 0.35, 0.04)
		_pulse(1, 0.35, 0.04, 0.12)
	_locked = locked
	_touch_console()
	if _b(0, "menu").edge: _key(KEY_ESCAPE)

func _grab(side: int) -> void:
	grabbed[side] = true
	_zero_at[side] = _now[side].pose.origin
	if side == 1: _gun = -_now[1].aim.basis.z.normalized()
	else:
		_zero_basis = _now[0].pose.basis.orthonormalized()
		_zero_z = _wrist().z
	_pulse(side, 0.2, 0.03)

## OpenXR grip pose: +Y points from the palm back to the wrist.
func _wrist() -> Vector3: return _now[0].pose * Vector3(0.0, WRIST_M, 0.0)

func _tick_lever(delta: float) -> void:
	var z: float = _wrist().z
	_zero_z = clampf(_zero_z, z - BACK_M, z + END_M) # past the end the lever comes along
	var d := _zero_z - z
	boost = d > BOOST_M - (NOTCH_M if boost else 0.0)
	brake = d < -(BRAKE_M - (NOTCH_M if brake else 0.0))
	var zone := 2 if boost else (-2 if brake else 0)
	_buzz -= delta
	if zone != _zone:
		match zone:
			2: _pulse(0, 1.0, 0.10)
			-2:
				_pulse(0, 0.6, 0.05)
				_pulse(0, 0.6, 0.05, 0.12)
			0: _pulse(0, 0.3, 0.03)
		_zone = zone
		_buzz = 0.15
	elif boost and _buzz <= 0.0:
		_pulse(0, 0.25, 0.1, 0.0, 40.0)
		_buzz = 0.1

## 12-26 user: no repeated key while the blades are locked, the pilot pushes with both arms. The hands feel the blades
## grind, harder and higher the more the enemy gives way; pushed back, the shoves come left and right in turn.
func _tick_duel(delta: float) -> void:
	var suit = tb.player
	var melee = suit.get("melee")
	var f = melee.fighter(suit) if is_instance_valid(melee) else null
	var on: bool = f != null and f.state == melee.S.BIND and suit.get("auto_pilot") == null
	if on != _duel:
		_duel = on
		_duel_held = false
		_duel_back = false
		_duel_step = 0
		_buzz = 0.0
		force = 0.0
		if on: for side in 2: _pulse(side, 1.0, 0.12)
		else:
			for side in 2:
				if grabbed[side] and _now[side].ok: _grab(side) # the arms are stretched: this is the lever's new middle
				if f == null: continue
				if f.state == melee.S.FOLLOW: # through
					_pulse(side, 1.0, 0.4)
					_pulse(side, 0.5, 0.2, 0.45)
				elif f.state == melee.S.KNOCK: for i in 3: _pulse(side, 0.9, 0.07, 0.13 * i)
	if not on: return
	var held: bool = grabbed[0] and grabbed[1] and _now[0].ok and _now[1].ok
	if held and not _duel_held: for side in 2: _duel_zero[side] = _now[side].pose.origin.z
	_duel_held = held
	var want := 0.0
	_duel_back = false
	if held:
		var a: float = _duel_zero[0] - _now[0].pose.origin.z
		var b: float = _duel_zero[1] - _now[1].pose.origin.z
		want = clampf((minf(a, b) - SHOVE_M[0]) / (SHOVE_M[1] - SHOVE_M[0]), 0.0, 1.0)
		_duel_back = maxf(a, b) < -SHOVE_BACK_M
	if want >= 1.0 and force < 1.0 and force + delta / 0.15 >= 1.0: # at the stop: the engines open up
		for side in 2: _pulse(side, 1.0, 0.15)
		Audio.play_self("saber_clash_2", 2.0, 0.72)
	force = move_toward(force, want, delta / 0.15)
	f.shove = force
	var share: float = melee.share_of(f.bind, suit)
	var step := int(share >= 0.75) + int(share >= 0.9)
	if step > _duel_step: # the enemy gives way
		for side in 2: _pulse(side, 1.0, 0.1)
		Audio.play_self("saber_clash_%d" % (step + 1), 0.0, 0.9 + 0.2 * step)
	_duel_step = step
	_buzz -= delta
	if _buzz > 0.0: return
	if force <= 0.05 and share < 0.4:
		_buzz = 0.14
		_duel_side = 1 - _duel_side
		_pulse(_duel_side, 0.8, 0.08)
	else:
		_buzz = 0.05
		for side in 2: _pulse(side, clampf(0.15 + 0.45 * force + 0.35 * force * share + randf_range(-0.08, 0.08), 0.05, 1.0), 0.06, 0.0, 40.0 + 120.0 * share)

func _stick() -> Vector3:
	var q: Quaternion = (_now[0].pose.basis.orthonormalized() * _zero_basis.inverse()).get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var v := q.get_axis() * rad_to_deg(q.get_angle()) if q.get_angle() > 0.0001 else Vector3.ZERO
	# seat axes: back = nose up, twist left = turn left, lean left = roll left (12-25 user: like an aircraft's stick)
	return Vector3(curve(v.x, STICK_DEAD), curve(v.y, TWIST_DEAD), curve(v.z, STICK_DEAD))

## Adds the hands to what keyboard and mouse ask for in this tick.
func fill(command, adapter) -> void:
	if not flying or not seen: return
	var move: Vector2 = _axis(_stick_was[0])
	if _duel:
		if _duel_back or move.y < -0.6: command.translation.z = 1.0 # breaks off (melee_system.gd)
		elif force > 0.0:
			command.translation = Vector3.FORWARD
			command.boost = true
		return
	command.translation = (command.translation + Vector3(move.x, 0.0, -1.0 if boost else -move.y)).limit_length(1.0)
	var lift: Vector2 = _stick_was[1]
	if absf(lift.y) > absf(lift.x): command.vertical = clampf(command.vertical + _axis(Vector2(0.0, lift.y)).y, -1.0, 1.0) # sideways is for the flicks
	command.rotation += turn
	command.boost = command.boost or boost
	command.brake = command.brake or brake
	if _b(0, "click").edge: adapter.cruise = not adapter.cruise
	command.shield_held = command.shield_held or _b(0, "trigger").down
	command.missile_salvo = command.missile_salvo or _tap(0, "a")
	command.missile_stream = command.missile_stream or _hold(0, "a")
	command.funnel_pressed = command.funnel_pressed or _tap(0, "b")
	command.funnel_held = command.funnel_held or _hold(0, "b")
	var fire := _b(1, "trigger")
	command.primary_pressed = command.primary_pressed or fire.edge
	command.primary_held = command.primary_held or fire.down
	command.primary_released = command.primary_released or fire.up
	command.vulcan_held = command.vulcan_held or _b(1, "a").down
	command.saber_pressed = command.saber_pressed or _b(1, "b").edge
	var way: Vector2i = _flicked[1]
	if way.x < 0: command.rifle_mode_step += 1
	command.cycle_target = command.cycle_target or way.x > 0
	if grabbed[1]:
		var suit = tb.player
		command.fps_aim = true
		command.hand_aim = true
		command.force_independent = true # the hull is the left hand's
		command.aim_delta = Vector2.ZERO
		if suit.aim.active: suit.aim.direction = (suit.global_basis.orthonormalized() * _gun).normalized()

static func _axis(v: Vector2) -> Vector2:
	return v.normalized() * clampf((v.length() - 0.15) / 0.8, 0.0, 1.0) if v.length() > 0.15 else Vector2.ZERO

# ================================================================ console keys
func _touch_console() -> void:
	var console = rig.console
	console.touch_near = false
	console.touch_key = -1
	for side in 2:
		if grabbed[side] or not _now[side].ok:
			_pressed_key[side] = -1
			continue
		var p: Vector3 = rig.console_local() * (_now[side].aim.origin as Vector3)
		var key: int = console.key_at(p)
		if absf(p.x) < 0.35 and absf(p.y) < 0.32 and p.z > -0.06 and p.z < 0.15: console.touch_near = true
		if key >= 0 and p.z > -0.04 and p.z < 0.06: console.touch_key = key
		if key < 0 or p.z > TOUCH_M * 2.0 or p.z < -0.05: _pressed_key[side] = -1
		elif p.z < TOUCH_M and _pressed_key[side] < 0:
			_pressed_key[side] = key
			_pulse(side, 0.6, 0.05)
			_use(console.KEYS[key][1])

func _use(action: String) -> void:
	match action:
		"flak": _key(KEY_2)
		"threat": _key(KEY_1)
		"magnifier": _key(KEY_V)
		"pilot": _key(KEY_K)
		"recentre": rig.recentre()
		"card": _key(KEY_L)
		"flare": _key(KEY_X)
		"reload": _key(KEY_R)
		"pause": _key(KEY_ESCAPE)
		"rumble":
			strength = (strength + 1) % RUMBLE.size()
			tb.player.notice.emit("手柄震动 · " + ["关", "弱", "强"][strength], 1.5)
			var cfg := ConfigFile.new()
			cfg.load(CONFIG)
			cfg.set_value("vr", "rumble", strength)
			cfg.save(CONFIG)
			for side in 2: _pulse(side, 0.8, 0.1)

# ================================================================ menus
func _menu() -> void:
	for side in 2: if _b(side, "trigger").edge: _pointer = side
	if not _now[_pointer].ok and _now[1 - _pointer].ok: _pointer = 1 - _pointer
	var at: Vector2 = rig.menu_point(-_now[_pointer].aim.basis.z) if _now[_pointer].ok else Vector2.INF
	var fire := _b(_pointer, "trigger")
	if at.is_finite():
		if at != _at:
			var move := InputEventMouseMotion.new()
			move.position = at
			move.global_position = at
			move.relative = at - _at if _at.is_finite() else Vector2.ZERO
			move.button_mask = MOUSE_BUTTON_MASK_LEFT if fire.down else 0
			get_tree().root.push_input(move, true)
		if fire.edge or fire.up:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = fire.edge
			click.button_mask = MOUSE_BUTTON_MASK_LEFT if fire.edge else 0
			click.position = at
			click.global_position = at
			get_tree().root.push_input(click, true)
			if fire.edge: _pulse(_pointer, 0.4, 0.03)
	_at = at
	if _b(1, "b").edge or _b(0, "menu").edge: _key(KEY_ESCAPE)
	for side in 2:
		match _flicked[side]:
			Vector2i.UP: _key(KEY_DOWN) # thumbstick +y is up, Vector2i.UP is (0, -1)
			Vector2i.DOWN: _key(KEY_UP)
			Vector2i.LEFT: _key(KEY_LEFT)
			Vector2i.RIGHT: _key(KEY_RIGHT)

func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		if is_inside_tree(): get_tree().root.push_input(e, true)

# ================================================================ feedback
func _pulse(side: int, amount: float, seconds: float, wait := 0.0, hertz := 0.0) -> void:
	if RUMBLE[strength] <= 0.0 or not seen or _pads[side].is_empty(): return
	_pads[side][0].trigger_haptic_pulse("haptic", hertz, amount * RUMBLE[strength], seconds, wait)

## The controllers themselves, thin scales over the left hand, only while its grip is squeezed; a point near the console; the pointing ray in menus.
func _process(_delta: float) -> void:
	var m: ImmediateMesh = _gfx.mesh
	m.clear_surfaces()
	_cursor.visible = seen and not flying and _at.is_finite()
	_gfx.visible = seen
	for side in 2: _show_controller(side)
	if not seen: return
	if _cursor.visible: _cursor.position = _at
	var bars: Array = [] # from, to, width, colour
	if not flying:
		if _now[_pointer].ok:
			var aim: Transform3D = _now[_pointer].aim
			bars.append([aim.origin, aim * Vector3(0, 0, -50.0), 0.003, PALE])
	else:
		if _duel: # how far each hand still has to go
			for side in 2:
				if not _duel_held or not _now[side].ok: continue
				var h: Vector3 = _now[side].pose.origin + Vector3(0, 0.07, 0)
				var from := Vector3(h.x, h.y, _duel_zero[side])
				var to := from - Vector3(0, 0, SHOVE_M[1])
				bars.append([from, to, 0.002, PALE])
				bars.append([from, from.lerp(to, force), 0.010, AMBER if force >= 1.0 else Color.WHITE])
				bars.append([to - Vector3(0.03, 0, 0), to + Vector3(0.03, 0, 0), 0.004, AMBER])
		elif grabbed[0] and _now[0].ok:
			var o := Vector3(_zero_at[0].x, _zero_at[0].y + 0.07, _zero_z)
			bars.append([o + Vector3(0, 0, BACK_M), o - Vector3(0, 0, END_M), 0.0012, PALE])
			for d: float in [-BRAKE_M, 0.0, BOOST_M]:
				var w := 0.022 if d == 0.0 else 0.014
				bars.append([o + Vector3(-w, 0, -d), o + Vector3(w, 0, -d), 0.0015, PALE if d <= 0.0 else AMBER])
			var at := o + Vector3(0, 0, _wrist().z - _zero_z)
			bars.append([at + Vector3(-0.03, 0, 0), at + Vector3(0.03, 0, 0), 0.004, AMBER if boost or brake else Color.WHITE])
		if grabbed[1] and _now[1].ok and not _duel:
			var from: Vector3 = _now[1].aim.origin
			bars.append([from, from + _gun * 50.0, 0.002, PALE])
		if grabbed[0] and _now[0].ok and not _duel:
			var o: Vector3 = _zero_at[0] + Vector3(0.10, 0.07, 0)
			for i in 24: bars.append([o + _round(i, 0.045), o + _round(i + 1, 0.045), 0.0012, PALE])
			var tip := o + Vector3(-turn.z, 0.0, turn.x).limit_length(1.0) * 0.045
			bars.append([o, tip, 0.0015, PALE])
			bars.append([tip - Vector3(0.004, 0, 0), tip + Vector3(0.004, 0, 0), 0.008, Color.WHITE])
			var twist := Vector3(0, 0, -0.045).rotated(Vector3.UP, turn.y * 0.8)
			bars.append([o + twist, o + twist * 1.3, 0.003, Color.WHITE])
		if rig.console.touch_near:
			for side in 2:
				if not grabbed[side] and _now[side].ok:
					var t: Vector3 = _now[side].aim.origin
					bars.append([t - Vector3(0.004, 0, 0), t + Vector3(0.004, 0, 0), 0.008, Color.WHITE])
	if bars.is_empty(): return
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for b: Array in bars:
		var side: Vector3 = (b[1] - b[0]).cross((b[0] as Vector3) - rig.eye.position).normalized() * float(b[2]) * 0.5
		m.surface_set_color(b[3])
		for v: Vector3 in [b[0] - side, b[0] + side, b[1] + side, b[0] - side, b[1] + side, b[1] - side]:
			m.surface_set_color(b[3])
			m.surface_add_vertex(v)
	m.surface_end()

# ---- the controllers: plain shapes of our own in the grip pose's frame (-Z = top of the handle, +Y = towards the wrist)
const FACE_TILT := 20.0 # the button face leans towards the pilot

func _build_controller(side: int) -> Dictionary:
	var root := Node3D.new()
	root.hide()
	rig.origin.add_child(root)
	var out := {"root": root, "parts": {}}
	var inner := 1.0 if side == 0 else -1.0 # towards the other hand
	var stand := Basis(Vector3.RIGHT, deg_to_rad(-90.0)) # Y axis of a cylinder -> -Z
	var face := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-90.0 + FACE_TILT)), Vector3(0, -0.012, -0.045))
	var body := Color("5a5d66")
	var key := Color("8f93a0")
	_part(out, "handle", _cylinder(0.013, 0.016, 0.10), Transform3D(stand, Vector3(0, 0, 0.022)), body)
	_part(out, "head", _cylinder(0.024, 0.021, 0.016), face, body)
	_part(out, "click", _cylinder(0.008, 0.006, 0.012), face * Transform3D(Basis.IDENTITY, Vector3(-inner * 0.010, 0.013, -0.005)), key)
	_part(out, "a", _cylinder(0.0045, 0.0045, 0.005), face * Transform3D(Basis.IDENTITY, Vector3(inner * 0.010, 0.009, 0.004)), key)
	_part(out, "b", _cylinder(0.0045, 0.0045, 0.005), face * Transform3D(Basis.IDENTITY, Vector3(inner * 0.012, 0.009, -0.008)), key)
	_part(out, "pico", _cylinder(0.003, 0.003, 0.004), face * Transform3D(Basis.IDENTITY, Vector3(-inner * 0.004, 0.009, 0.014)), key)
	var trigger := BoxMesh.new()
	trigger.size = Vector3(0.014, 0.012, 0.024)
	_part(out, "trigger", trigger, Transform3D(Basis.IDENTITY, Vector3(0, -0.030, -0.030)), key)
	var squeeze := BoxMesh.new()
	squeeze.size = Vector3(0.006, 0.014, 0.030)
	_part(out, "grip", squeeze, Transform3D(Basis.IDENTITY, Vector3(-inner * 0.014, -0.004, 0.012)), key)
	return out

static func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = 20
	m.rings = 1
	return m

func _part(out: Dictionary, id: String, shape: PrimitiveMesh, at: Transform3D, colour: Color) -> void:
	var arrays := shape.get_mesh_arrays()
	var shades := PackedColorArray() # the screens' material is unlit: light from above the pilot painted on
	for n: Vector3 in arrays[Mesh.ARRAY_NORMAL]: shades.append(Color.WHITE * (0.62 + 0.38 * (at.basis * n).dot(Vector3(0.2, 0.5, -0.84))))
	arrays[Mesh.ARRAY_COLOR] = shades
	arrays[Mesh.ARRAY_TEX_UV] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var item: MeshInstance3D = rig.console._mesh(out.root, mesh, rig.console._paint(colour))
	item.transform = at
	out.parts[id] = [item, colour, at]

func _show_controller(side: int) -> void:
	var n: Dictionary = _now[side]
	var root: Node3D = _models[side].root
	root.visible = seen and n.ok
	if not root.visible: return
	root.transform = n.pose
	for id: String in _models[side].parts:
		var part: Array = _models[side].parts[id]
		if not n.has(id): continue
		var on: bool = n[id] if n[id] is bool else float(n[id]) > 0.55
		part[0].material_override.set_shader_parameter("ink", AMBER if on else part[1])
		if id == "click": # the thumbstick leans with the thumb
			part[0].transform = part[2] * Transform3D(Basis.from_euler(Vector3(-n.stick.y, 0, -n.stick.x) * 0.4), Vector3.ZERO)

static func _round(i: int, r: float) -> Vector3: return Vector3(sin(i * TAU / 24.0), 0.0, cos(i * TAU / 24.0)) * r
