extends Node3D
## XI-only playable fixture. Reuses production simulation, world, camera and HUD.
## No Main, menu, campaign, opponent, or alternate suit is instantiated.
var world: WorldBuilder
var player: PlayerController
var chase: ChaseCamera
var lock: LockOnSystem
var hud: FlightHUD
var projectiles: Node3D
var units: Node3D
var banner: Label
var resetting := false
var checks := 0
var failures := 0
var out_dir := "res://work/xi_testbed"
var smoke := false
var focus_free := false # automated runs inject input; do not depend on OS focus
var records: Array[Dictionary] = []
var simulation_mode := false
# ENEMY-001: optional armed Gustav00 pair (BanditAI from main.gd) vs an invincible Xi.
var enemies_enabled := false
var enemy_nodes: Array[BanditAI] = []
var enemy_locks: Array[LockOnSystem] = []
var enemy_shots := 0
var player_hits := 0
var hit_reactions := 0
@export var alarm_range := 3000.0 # m, V2-01 auto alarm distance
const ENEMY_MIN_SEPARATION := 80.0 # m, Gustavs dogfight outside this (cockpit view stays clear)
const TESTBED_MAGAZINE := 30 # V2-02 testbed-only; SuitProfile data untouched
var weapon_overlay: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.begin_isolated()
	Settings.first_person = true
	var args := OS.get_cmdline_user_args()
	smoke = "--smoke" in args
	focus_free = smoke or "--weapon-smoke" in args or "--enemy-smoke" in args or "--anim-smoke" in args or "--combat2-smoke" in args
	simulation_mode = "--simulation" in args
	enemies_enabled = "--enemies" in args
	var output_index := args.find("--output")
	if output_index >= 0 and args.size() > output_index + 1:
		out_dir = args[output_index + 1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	DisplayServer.window_set_title("XI / Night sea testbed")
	Game.reset()
	Game.active_suit = SuitProfile.Id.XI
	Game.active_map = MapDef.pacific()
	Game.active_time_of_day = Game.active_map.time_of_day
	Game.active_difficulty = Difficulty.make(Difficulty.Level.EASY)
	world = WorldBuilder.new()
	world.name = "PacificNight"
	world.initial_map = MapDef.Id.PACIFIC
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	units = Node3D.new()
	units.name = "Units"
	units.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(units)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	projectiles.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(projectiles)
	chase = preload("res://scripts/simulation/simulation_camera.gd").new()
	chase.first_person = Settings.first_person
	chase.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(chase)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = FlightHUD.new()
	layer.add_child(hud)
	# V2-01: alarms stay quiet until a threat is near (auto gate); the console mute key forces silence.
	Settings.alarm_auto_gate = true
	Settings.set_alarm_muted(false)
	var help_layer := CanvasLayer.new()
	help_layer.layer = 110
	add_child(help_layer)
	banner = Label.new()
	banner.position = Vector2(16, 10)
	banner.add_theme_font_size_override("font_size", 15)
	banner.add_theme_color_override("font_shadow_color", Color.BLACK)
	banner.add_theme_constant_override("shadow_offset_x", 2)
	banner.add_theme_constant_override("shadow_offset_y", 2)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help_layer.add_child(banner)
	weapon_overlay = preload("res://scripts/simulation/weapon_hud.gd").new()
	help_layer.add_child(weapon_overlay)
	_spawn_player()
	await _frames(10)
	if not is_instance_valid(player) or not is_instance_valid(hud.player) or chase.target != player or (simulation_mode and not player.simulation_ready):
		banner.text = "STARTUP FAILED / player, camera or HUD initialization failed. See Godot log."
		push_error("XI_TESTBED_STARTUP_FAILED")
		if smoke: get_tree().quit(1)
		return
	print("XI_TESTBED_READY: one XI, Pacific night; mode=", "Simulation V0.2" if simulation_mode else "Classic")
	if "--enemy-smoke" in args: await _enemy_smoke()
	if "--anim-smoke" in args: await _anim_smoke()
	if "--combat2-smoke" in args: await _combat2_smoke()
	if smoke:
		if simulation_mode: await _flight_smoke_run()
		else: await _smoke_run()

func _spawn_player() -> void:
	player = preload("res://scripts/simulation/xi_simulation_player.gd").new() if simulation_mode else PlayerController.new()
	player.name = "XiPlayer"
	player.profile = SuitProfile.xi()
	player.team = 0
	player.is_player = true
	player.display_name = player.profile.display_name
	player.projectile_container = projectiles
	units.add_child(player)
	player.global_position = Vector3(3000, 1800, 1500)
	if simulation_mode:
		player.require_window_focus = not focus_free
		player.initialize_simulation()
		player.combat.capacity = TESTBED_MAGAZINE
		player.combat.ammo = TESTBED_MAGAZINE
	player.assist_on = false
	player.controls_enabled = true
	Game.mark_player(player)
	lock = LockOnSystem.new()
	lock.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(lock)
	lock.setup(player)
	Game.register_lock(player, lock)
	chase.set_target(player)
	player.setup_refs(lock, chase)
	FlightHUD.classic_key_hints = not simulation_mode
	hud.setup(player, chase, lock)
	weapon_overlay.host = player
	weapon_overlay.camera = chase
	Game.set_phase(Game.Phase.FIGHT)
	if enemies_enabled:
		player.invincible = true # hits still give feedback (flash, damaged signal) but never reduce hp
		player.damaged.connect(func(_a, _s, _t): player_hits += 1)
		player.ifield_hit.connect(func(_a, _s, _t): player_hits += 1) # I-field absorbs first
		player.damaged.connect(func(_a, _s, _t): hit_reactions = maxi(hit_reactions, int(player.melee_hit_reaction.peak.length() > 0.5)))
		player.ifield_hit.connect(func(_a, _s, _t): hit_reactions = maxi(hit_reactions, int(player.melee_hit_reaction.peak.length() > 0.5)))
		_spawn_enemies()

## Mirrors main._attach_ai without Main: same BanditAI, armed Gustav00 profile, own LockOnSystem.
## shortcut: no flight pedal and no formation logic; both enemies simply hunt the Xi.
func _spawn_enemies() -> void:
	_clear_enemies()
	var suit := SuitProfile.by_id(SuitProfile.Id.GUSTAV00)
	for i in 2:
		var ai := BanditAI.new()
		ai.name = "Gustav%d" % i
		ai.team = 1
		ai.profile = suit
		ai.difficulty = Difficulty.make(Difficulty.Level.NORMAL)
		ai.display_name = suit.display_name
		ai.min_separation = ENEMY_MIN_SEPARATION
		ai.projectile_container = projectiles
		units.add_child(ai)
		var side := -1.0 if i == 0 else 1.0
		var pos: Vector3 = player.global_position + Vector3(side * 350.0, 40.0 * i, -2200.0)
		ai.global_position = pos
		ai.look_at(player.global_position, Vector3.UP)
		ai.fm.speed = SuitProfile.spawn_speed()
		ai.fm.throttle = 0.78
		ai.fm.align_velocity(ai.forward())
		var lk := LockOnSystem.new()
		lk.name = "Gustav%dLockOn" % i
		lk.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(lk)
		lk.setup(ai)
		Game.register_lock(ai, lk)
		ai.lock = lk
		lk.lock_acquired.connect(func(_t): Audio.play_self("alarm_lock", -2.0))
		ai.gun_fired.connect(func(): enemy_shots += 1)
		ai.beam_fired.connect(func(): enemy_shots += 1)
		enemy_nodes.append(ai)
		enemy_locks.append(lk)

## Real threat: a living hostile inside alarm_range, a lock on the Xi, or an incoming missile.
func alarm_threat_active() -> bool:
	if not is_instance_valid(player) or not player.alive: return false
	if not player.incoming_missiles().is_empty(): return true
	for unit in Game.units:
		if is_instance_valid(unit) and unit != player and unit.alive and unit.team != player.team and unit.global_position.distance_to(player.global_position) < alarm_range: return true
	for lk in enemy_locks:
		if is_instance_valid(lk) and lk.target == player: return true
	return false

func _clear_enemies() -> void:
	for ai in enemy_nodes:
		if is_instance_valid(ai):
			Game.forget_locks_of(ai)
			ai.free()
	for lk in enemy_locks:
		if is_instance_valid(lk): lk.free()
	enemy_nodes.clear()
	enemy_locks.clear()

func _process(_delta: float) -> void:
	if not is_instance_valid(player): return
	Settings.set_alarm_threat(alarm_threat_active())
	if not get_tree().paused:
		if Input.is_action_just_pressed("toggle_fpv"): Settings.toggle_first_person()
		if Settings.first_person and Input.is_action_just_pressed("cycle_dash_screen"): Settings.cycle_dash_screen()
	chase.first_person = Settings.first_person
	chase.roll_blend = Settings.cam_roll_blend()
	chase.shake_scale = Settings.cam_shake_scale()
	chase.motion_scale = Settings.cam_motion_scale()
	chase.boost_amount = player.boost_intensity
	player.set_model_visible((not Settings.first_person or (simulation_mode and player.input_adapter.cockpit_show_body)) and player.alive) # D9
	chase.set_look_back(Input.is_action_pressed("look_back"))
	banner.text = "XI / PACIFIC NIGHT | F1 cockpit / exterior | F7 reset | F8 screenshot | F9 dual screen | F10 QUIT\nW/S pitch · A/D roll · Q/E yaw · Shift boost · Ctrl hover · LMB rifle · R reload · Z transform\nEsc pause / resume | M instrument page | hold MMB head look | local damage unavailable"
	if simulation_mode:
		var adapter = player.input_adapter
		var can_capture: bool = adapter.mouse_flight and player.controls_enabled and not get_tree().paused and get_window().has_focus() and not focus_free
		# Automated runs never capture: capturing warps the OS cursor and the jump arrives as a real
		# mouse-motion event that steers the hull (this was the V2-B-r1 window-only failure).
		if not can_capture and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif can_capture and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		banner.text = "SIMULATION V0.2 | F6 Classic | F7 reset | F1 view | F8 capture | F9 dual | F10 QUIT
W/S/A/D/Q/E thrust (air drag when released) · Space+A/D roll · mouse = target attitude · Z cruise form %s
Shift stronger thrust · Ctrl/X brake · F4 mouse flight %s · MMB head look
LMB rifle · hold 2 vulcan (with LMB) · 3 saber (press again for combo) · F missiles (Space+F single/stream)
Tab target · back side button shield · RMB aim (+front side = independent) · F5 aim %s · R reload | %.1f m/s / %.2f rad/s" % ["ON" if adapter.cruise else "OFF", "ON" if adapter.mouse_flight else "OFF", ["Hybrid","Independent","Full Follow"][adapter.aim_mode], player.dynamics.linear_velocity.length(), player.dynamics.angular_velocity.length()]
	else:
		banner.text = "CLASSIC | F6 Simulation | " + banner.text
	if enemies_enabled:
		var alive_count := 0
		for ai in enemy_nodes:
			if is_instance_valid(ai) and ai.alive: alive_count += 1
		banner.text += "\nENEMIES Gustav x2 | alive %d | N respawn | enemy shots %d | hits on Xi %d (Xi invincible)" % [alive_count, enemy_shots, player_hits]
	if get_tree().paused: banner.text +="\nPAUSED — Esc resumes / F7 resets / F10 quits"
	elif not player.alive: banner.text += "\nPLAYER DESTROYED — F7 resets"

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	match event.physical_keycode:
		KEY_F6:
			if not resetting:
				if simulation_mode: player.clear_simulation_input()
				simulation_mode = not simulation_mode
				_reset()
			get_viewport().set_input_as_handled()
		KEY_F7:
			if not resetting: _reset()
			get_viewport().set_input_as_handled()
		KEY_N: # respawn enemies (F is the missile key)
			if enemies_enabled and not resetting and not get_tree().paused: _spawn_enemies()
		KEY_F10:
			get_tree().quit()
		KEY_F8:
			_shot("manual_%d" % Time.get_ticks_msec())
		KEY_ESCAPE:
			get_tree().paused = not get_tree().paused
			chase.set_head_look_active(false)
			if simulation_mode: player.clear_simulation_input()
			get_viewport().set_input_as_handled()

func _reset() -> void:
	resetting = true
	get_tree().paused = false
	chase.set_head_look_active(false)
	if player.has_method("clear_simulation_input"): player.clear_simulation_input()
	# Recreate only the player/lock and transients. Preserve ocean and dual window.
	hud.setup(null, chase, null)
	chase.set_target(null)
	_clear_enemies()
	Game.forget_locks_of(player)
	player.free()
	lock.free()
	for node in projectiles.get_children(): node.free()
	Game.reset()
	Game.active_suit = SuitProfile.Id.XI
	Game.active_map = MapDef.pacific()
	Game.active_time_of_day = Game.active_map.time_of_day
	Game.active_difficulty = Difficulty.make(Difficulty.Level.EASY)
	_spawn_player()
	await _frames(2)
	resetting = false
	print("XI_TESTBED_RESET")

## ANIM-001: Simulation reports motion facts; the existing FSM must pick the matching clip family.
func _anim_smoke() -> void:
	Settings.first_person = false
	# [name, initial forward speed m/s, held keys, expected clip prefix]
	var cases := [
		["hover", 0.0, [], "idle"],
		["slow_forward", 300.0, [], "fly_f"],
		["fast_forward", 1000.0, [], "fly_lean_mid" if player.anim_has("fly_lean_mid") else "fly_f"], # V2-16: r ~0.5 of top speed
		["backward", -300.0, [], "fly_b"],
		["strafe_right", 0.0, [KEY_D], "fly_r"],
		["climb_E", 0.0, [KEY_E], "fly_u" if player.anim_has("fly_u") else "idle"],
		["boost_forward", 0.0, [KEY_W, KEY_SHIFT], "dash_"],
	]
	var lean := {}
	for case in cases:
		player.dynamics.reset(player.global_position, player.global_basis)
		player.dynamics.linear_velocity = -player.global_basis.z * case[1]
		player.input_adapter.clear()
		for key in case[2]: await _key(key, true)
		await _frames(90)
		var action: String = player.model_fsm.current_action()
		# Sign-free: how far the model's up axis tips toward the body's forward (top forward = forward lean).
		lean[case[0]] = player.model_pivot.global_basis.y.normalized().dot(-player.global_basis.z)
		print("ANIM_SMOKE ", case[0], " lean=", lean[case[0]], " action=", action, " speed=", player.dynamics.linear_velocity.length())
		var expected: String = case[3]
		var ok := action.begins_with(expected) if expected != "idle" else not (action.begins_with("fly_") or action.begins_with("dash_"))
		_check(ok, "anim %s selects %s (got %s)" % [case[0], expected, action])
		await _shot("anim_%s" % case[0])
		for key in case[2]: await _key(key, false)
	_check(lean["fast_forward"] > lean["slow_forward"] + 0.02 and lean["slow_forward"] > lean["hover"] + 0.02, "forward lean grows with speed: %.3f < %.3f < %.3f" % [lean["hover"], lean["slow_forward"], lean["fast_forward"]])
	_check(lean["backward"] < lean["hover"] - 0.02, "moving backward leans back")
	_check(player.weapon_pose.head >= 0, "head bone available for look layers")
	# V2-B-r1: first-person ADS with no mouse motion must not start body assist.
	Settings.first_person = true
	player.dynamics.reset(player.global_position, Basis.IDENTITY)
	player.input_adapter.clear()
	await _frames(60)
	await _mouse_button(MOUSE_BUTTON_RIGHT, true)
	await _frames(60)
	print("R1 h=", rad_to_deg(player.aim.h_error), " v=", rad_to_deg(player.aim.v_error), " zone=", player.aim.zone, " w=", player.dynamics.angular_velocity.length(), " cam_fwd=", -chase.global_basis.z, " body_fwd=", -player.global_basis.z)
	_check(player.aim.zone == 0 and player.dynamics.angular_velocity.length() < 0.01, "first-person ADS without mouse keeps the body still (zone INDEPENDENT)")
	await _mouse_button(MOUSE_BUTTON_RIGHT, false)
	Settings.first_person = false
	await _frames(30)
	# V2-04: inverted hull, no input: body and camera stay inverted (no auto-righting / view flip).
	player.dynamics.reset(player.global_position, Basis(Vector3.FORWARD, PI))
	player.input_adapter.clear()
	await _frames(180)
	_check(player.global_basis.y.dot(Vector3.DOWN) > 0.99, "inverted body stays inverted with no input")
	_check(chase.global_basis.y.dot(player.global_basis.y) > 0.8, "camera keeps the body's up (no flip back to world up)")
	await _shot("v2_inverted")
	player.dynamics.reset(player.global_position, Basis.IDENTITY)
	await _frames(60)
	# V2-05: third-person MMB orbit; head follows within limits.
	var mmb := InputEventMouseButton.new()
	mmb.button_index = MOUSE_BUTTON_MIDDLE
	mmb.pressed = true
	Input.parse_input_event(mmb)
	await _frames(2)
	var swing := InputEventMouseMotion.new()
	swing.relative = Vector2(deg_to_rad(120.0) / chase.ORBIT_SENSITIVITY, 0.0)
	swing.screen_relative = swing.relative
	Input.parse_input_event(swing)
	await _frames(60)
	var head_yaw: float = player.weapon_pose.head_look.x
	print("V2_ORBIT orbit=", chase.orbit, " head_look=", player.weapon_pose.head_look)
	_check(absf(chase.orbit.x - deg_to_rad(120.0)) < 0.05, "MMB orbits the camera freely around the hull (120 deg, screen_relative)")
	_check(head_yaw < 0.0 and absf(head_yaw) <= deg_to_rad(70.0) + 0.01 and absf(head_yaw) > deg_to_rad(60.0), "head follows right but stops at 70 deg")
	await _shot("v2_mmb_orbit")
	mmb.pressed = false
	Input.parse_input_event(mmb)
	await _frames(60)
	# V2-06: Z toggles cruise form; morph runs, speed limit rises, RMB drops out.
	await _key(KEY_Z, true)
	await _key(KEY_Z, false)
	await _frames(60)
	_check(player.cruise_morph > 0.99 and player.in_cruise_form(), "Z enters cruise form (morph %.2f)" % player.cruise_morph)
	_check(absf(player.command.speed_scale - 1.5) < 0.01, "cruise raises the speed limit to 1.5x")
	await _shot("v2_cruise_on")
	await _mouse_button(MOUSE_BUTTON_RIGHT, true)
	await _frames(60)
	_check(player.cruise_morph > 0.99, "D2: RMB aiming keeps cruise form")
	await _mouse_button(MOUSE_BUTTON_RIGHT, false)
	# D2 / mot006 §6: held shield in cruise plays the *_cruise clips and never leaves cruise.
	var seen := {}
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, true)
	for i in 150:
		var act: String = player.model_fsm.current_action()
		if act.begins_with("shield_") and not seen.has(act):
			seen[act] = true
			await _shot("d2_" + act)
		await _frames(1)
	# D2-c state 2: live, with runtime pose layers (AceMotion/GunMotion/weapon_pose) active, mid shield_hold_cruise.
	if player.model_fsm.current_action() == "shield_hold_cruise":
		_check_arm_keys("hold (live, runtime layers)", D2C_KEYS["hold"])
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, false)
	for i in 60:
		var act: String = player.model_fsm.current_action()
		if act.begins_with("shield_") and not seen.has(act):
			seen[act] = true
			await _shot("d2_" + act)
		await _frames(1)
	var unbound := []
	var root: Node = player.model_anim.player.get_node(player.model_anim.player.root_node)
	for clip in ["shield_up_cruise", "shield_hold_cruise", "shield_down_cruise"]:
		var a: Animation = player.model_anim.player.get_animation(clip)
		for t in a.get_track_count():
			var p: NodePath = a.track_get_path(t)
			if root.get_node_or_null(NodePath(str(p).get_slice(":", 0))) == null and not unbound.has(clip): unbound.append(clip)
	_check(unbound.is_empty(), "cruise shield clip tracks bind to the model rig (unbound: %s)" % [unbound])
	_check(seen.has("shield_up_cruise") and seen.has("shield_hold_cruise") and seen.has("shield_down_cruise") and player.cruise_morph > 0.99, "cruise shield plays up/hold/down_cruise and stays in cruise (%s)" % [seen.keys()])
	await _frames(30)
	_check(player.cruise_morph > 0.99 and not player.model_fsm.current_action().begins_with("shield"), "after shield_down_cruise the suit is back in cruise (%s)" % player.model_fsm.current_action())
	# D2-b: frozen poses for the motion designer (HUD off, front fill light, cameras A = front-left 3/4, B = left).
	# D2-c: idle first (explicit cruise idle), every clip played without blend; bone angles vs the GLB keys.
	var cruise_idle: String = player.model_anim.idle_cruise_action
	for shot in [["idle", cruise_idle, 0.0], ["up", "shield_up_cruise", 0.267], ["hold", "shield_hold_cruise", 1.0], ["down", "shield_down_cruise", 0.133]]:
		await _pose_shots(shot[1], shot[2], "d2b_%s_" + shot[0], ["A", "B"], D2C_KEYS.get(shot[0], {}))
	await _key(KEY_Z, true)
	await _key(KEY_Z, false)
	await _frames(90)
	_check(player.cruise_morph < 0.01, "Z leaves cruise form")
	await _pose_shots("shield_hold", 1.0, "d2b_%s_hold_normal", ["A"])
	await _shot("v2_cruise_off")
	await _key(KEY_SHIFT, true)
	await _key(KEY_W, true)
	await _frames(60)
	_check(player.cruise_morph < 0.01, "Shift no longer triggers cruise")
	await _key(KEY_W, false)
	await _key(KEY_SHIFT, false)
	_check(player._detect_timer == null or player._detect_timer.is_stopped(), "D3: no periodic xi_detect beep in Simulation")
	# D6: inverted hull + E -> "up" in the body frame (matches thrust).
	var dyn = player.dynamics
	dyn.attitude = Basis(Vector3.FORWARD, PI)
	dyn.target_attitude = dyn.attitude
	dyn.cruise_heading = dyn.attitude
	await _key(KEY_E, true)
	await _frames(30)
	var inv_dir: String = player._vertical_dir()
	await _key(KEY_E, false)
	_check(inv_dir == "u", "D6: inverted + E classifies as up (got '%s')" % inv_dir)
	dyn.attitude = Basis.IDENTITY
	dyn.target_attitude = Basis.IDENTITY
	dyn.cruise_heading = Basis.IDENTITY
	await _frames(30)
	# V2-16: MOT-002 vertical clips play as authored; the other locomotion clips are still rebuilt by AceMotion.
	var rebuilt: Dictionary = {}
	for clips in preload("res://scripts/flight/ace_motion.gd")._cache.values(): rebuilt.merge(clips)
	_check(rebuilt.has("fly_f") and rebuilt.has("dash_f") and not rebuilt.has("fly_u") and not rebuilt.has("dash_d"), "AceMotion rebuilds fly_f/dash_f but skips authored fly_u/dash_d")
	# V2-09: keyed notification cards.
	var stack = preload("res://scripts/ui/notify_stack.gd").new()
	stack.push("lock", 0, "锁定", "", 2.0)
	stack.push("lock", 0, "锁定", "", 1.5)
	_check(stack.cards.size() == 1, "same notification key updates its card instead of stacking")
	for i in 6: stack.push("k%d" % i, 0, "n%d" % i)
	_check(stack.cards.filter(func(c): return c.out_age < 0.0).size() == 4, "at most 4 live notification cards")
	for i in 60: stack.tick(0.1)
	_check(stack.cards.is_empty(), "notification cards expire")
	# V2-11: heading / pitch of the body forward.
	var tapes = preload("res://scripts/ui/xi_attitude_tapes.gd")
	var a0: Vector2 = tapes.attitude(Basis.IDENTITY)
	var a1: Vector2 = tapes.attitude(Basis(Vector3.UP, -PI / 2.0))
	var a2: Vector2 = tapes.attitude(Basis(Vector3.RIGHT, deg_to_rad(30.0)))
	var a3: Vector2 = tapes.attitude(Basis(Vector3.RIGHT, PI / 2.0))
	_check(a0.is_equal_approx(Vector2.ZERO) and absf(a1.x - 90.0) < 0.01 and absf(a2.y - 30.0) < 0.01 and absf(a3.y - 90.0) < 0.01 and a3.x == a3.x, "attitude: north 0, east 90, pitch +30, vertical nose finite (%s %s %s %s)" % [a0, a1, a2, a3])
	print("ANIM_SMOKE_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

## V2-B: lock/Tab/track store, weapons and mutual exclusion, missiles, same-tick beam, Xi-only audio.
func _combat2_smoke() -> void:
	Settings.first_person = false
	var a: BanditAI = enemy_nodes[0]
	var b: BanditAI = enemy_nodes[1]
	await _frames(60) # live spawn: both Gustavs tracked with real range and distinct names
	var spawn_rows: Array = player.targeting.list()
	print("C2 spawn tracks=", spawn_rows)
	_check(spawn_rows.size() == 2 and spawn_rows.all(func(r): return r.distance > 100.0) and spawn_rows[0].name != spawn_rows[1].name, "spawn tracks: 2 rows, range > 100 m, distinct names")
	for e in [a, b]:
		e.destroyed.connect(func(k): print("C2 destroyed ", e.name, " by ", k, " hp=", e.hp))
		e.set_physics_process(false) # deterministic placement; AI frozen
		e.invincible = true
	var fwd: Vector3 = -player.global_basis.z
	a.global_position = player.global_position + fwd * 900.0 + Vector3.UP * 40.0
	b.global_position = player.global_position + fwd * 2900.0 + player.global_basis.x * 300.0
	player.targeting.tracks.clear() # forget spawn-time identification
	await _frames(20)
	var rows: Array = player.targeting.list()
	print("C2 tracks=", rows, " lock=", player.lock.target)
	_check(player.lock.target == a, "auto-lock picks the nearest visible hostile")
	var far_row := rows.filter(func(r): return r.distance > 2500.0)
	_check(not far_row.is_empty() and far_row[0].kind == "UNKNOWN", "unidentified track hides its type")
	await _key(KEY_TAB, true)
	await _key(KEY_TAB, false)
	await _frames(3)
	_check(player.lock.target == b, "Tab cycles to the next visible hostile")
	var ida: int = rows.filter(func(r): return r.distance < 2500.0)[0].id
	var pick: Dictionary = preload("res://scripts/simulation/console_command.gd").execute(hud, "select_track", ida)
	_check(pick.ok and player.lock.target == a, "console track list selects the lock")
	_check(not preload("res://scripts/simulation/console_command.gd").execute(hud, "select_track", 999).ok, "unknown track is rejected with a reason")
	# Beam: 70 ms charge, then hit in the same tick as the beam appears.
	player.dynamics.reset(player.global_position, Basis.looking_at(a.global_position - player.global_position, Vector3.UP))
	await _frames(30)
	var shots_before: int = player.combat.shots.size()
	var hp_before: float = a.hp
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	for i in 120: # raise gate first, then the 70 ms charge
		if player.charge_left > 0.0: break
		await _frames(1)
	await _shot("v2b_beam_charge")
	for i in 30:
		if not player.last_beam.is_empty(): break
		await _frames(1)
	await _shot("v2b_beam_hit")
	if not player.last_beam.is_empty():
		# Side view ~90 deg to the beam for the art review.
		var mid: Vector3 = (player.last_beam.origin + player.last_beam.point) * 0.5
		var beam_dir: Vector3 = (player.last_beam.point - player.last_beam.origin).normalized()
		# Separate camera: the sim camera re-places itself every frame. Close-up first, the beam lives 0.56 s.
		var beam_fx: Node = null
		for n in player.projectile_container.get_children():
			if n.get_script() == preload("res://scripts/simulation/xi_beam.gd") and n.host == player: beam_fx = n
		player.process_mode = Node.PROCESS_MODE_DISABLED # no new shots during the art captures
		var other_beams := []
		for n in player.projectile_container.get_children():
			if n.get_script() == preload("res://scripts/simulation/xi_beam.gd") and n != beam_fx:
				n.visible = false # a held trigger may have fired again; keep the art captures to one beam
				other_beams.append(n)
		if beam_fx != null: # freeze at full strength for the art captures
			beam_fx.set_process(false)
			beam_fx.age = 0.05
			beam_fx._beam.set_instance_shader_parameter("age", 0.05)
		var side_cam := Camera3D.new()
		side_cam.far = 5000.0
		add_child(side_cam)
		side_cam.global_position = mid + beam_dir.cross(Vector3.UP).normalized() * 150.0
		side_cam.look_at(mid, Vector3.UP)
		side_cam.make_current()
		await _shot("v2b_beam_side_zoom")
		side_cam.global_position = mid + beam_dir.cross(Vector3.UP).normalized() * 700.0
		side_cam.look_at(mid, Vector3.UP)
		await _shot("v2b_beam_side")
		side_cam.queue_free()
		chase.make_current()
		if is_instance_valid(beam_fx): beam_fx.set_process(true)
		for n in other_beams: if is_instance_valid(n): n.visible = true
		player.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(12)
	await _shot("v2b_beam_afterglow")
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _frames(10)
	print("C2 beam=", player.last_beam, " shots=", player.combat.shots.size() - shots_before)
	_check(player.combat.shots.size() > shots_before and not player.last_beam.is_empty(), "rifle fired through the charge")
	_check(player.last_beam.get("collider") in [a, null] and player.last_beam.tick == player.combat.shots[-1].tick, "beam hit resolved in the firing tick (D5 spread may miss at 900 m: %s)" % [player.last_beam.get("collider")])
	_check(player.charge_left == 0.0, "charge cleared after release")
	# D1-r1: firing-moment captures, 3rd person (v2b_beam_hit above) and 1st person.
	Settings.first_person = true
	await _frames(30)
	var tick_before: int = player.last_beam.get("tick", -1)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	for i in 120:
		if player.last_beam.get("tick", -1) != tick_before: break
		await _frames(1)
	await _shot("v2_fire_1p")
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	Settings.first_person = false
	await _frames(30)
	# D1: hold and afterglow ride the shooter's translation; direction stays as fired.
	var mover := Node3D.new()
	add_child(mover)
	var fx: Node3D = preload("res://scripts/simulation/xi_beam.gd").spawn(self, mover, Vector3(0, 2, -3), Vector3.FORWARD, Vector3(0, 2, -503), false)
	var fired_axis: Vector3 = fx.global_basis.y
	mover.global_position = Vector3(400, 0, 0)
	await _frames(2)
	var hold_ok: bool = fx.global_position.is_equal_approx(Vector3(400, 2, -3))
	for i in 120: # into the afterglow
		if not is_instance_valid(fx) or fx.age > fx.HOLD + 0.05: break
		await _frames(1)
	mover.global_position = Vector3(900, 50, 0)
	await _frames(2)
	_check(is_instance_valid(fx) and fx.age > fx.HOLD and hold_ok and fx.global_position.is_equal_approx(Vector3(900, 52, -3)) and fx.global_basis.y.is_equal_approx(fired_axis), "beam hold + afterglow follow the shooter frame, direction fixed")
	mover.queue_free()
	# Vulcan
	var guns := [0]
	player.gun_fired.connect(func(): guns[0] += 1)
	# D4: hold 2 = vulcan, together with LMB = rifle.
	var rifle_before: int = player.combat.shots.size()
	await _key(KEY_2, true)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _frames(40)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _key(KEY_2, false)
	_check(guns[0] > 0 and player.combat.shots.size() > rifle_before, "D4: holding 2 fires the vulcan while LMB fires the rifle (guns %d, rifle %d)" % [guns[0], player.combat.shots.size() - rifle_before])
	var guns_after: int = guns[0]
	await _frames(20)
	_check(guns[0] == guns_after, "vulcan stops when 2 is released")
	# Missiles: F = 4, Space+F tap = 1, Space+F hold = stream
	await _frames(90)
	var m0: int = player.missiles_launched
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(5)
	_check(player.missiles_launched - m0 == 4, "F tap launches 4 (%d)" % (player.missiles_launched - m0))
	await _frames(90)
	m0 = player.missiles_launched
	await _key(KEY_SPACE, true)
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(5)
	_check(player.missiles_launched - m0 == 1, "Space+F tap launches 1 (%d)" % (player.missiles_launched - m0))
	await _frames(90)
	m0 = player.missiles_launched
	await _key(KEY_F, true)
	await _frames(180)
	await _key(KEY_F, false)
	await _key(KEY_SPACE, false)
	_check(player.missiles_launched - m0 >= 2, "Space+F held streams one at a time (%d)" % (player.missiles_launched - m0))
	# Saber: locks rifle and shield; hits a target in reach.
	a.global_position = player.global_position + (-player.global_basis.z) * 60.0
	var saber_hits := [0]
	a.damaged.connect(func(_x, _src, kind): if kind == Damage.Type.SABER: saber_hits[0] += 1)
	a.ifield_hit.connect(func(_x, _src, kind): if kind == Damage.Type.SABER: saber_hits[0] += 1) # I-field absorbs first
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _frames(5)
	_check(player.slash_stage == 1 and player.slash_left > 0.0 and player.weapon_pose.slashing, "D4: pressing 3 starts a slash; pose layers yield")
	var shots_mid: int = player.combat.shots.size()
	var shield_before: bool = player.shield_up
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, true)
	await _frames(30)
	_check(not player.shield_up and not shield_before, "shield is locked while slashing")
	_check(player.combat.shots.size() == shots_mid, "rifle is locked while slashing")
	await _frames(60)
	print("C2 saber_hits=", saber_hits[0], " ifield=", a.has_ifield())
	_check(saber_hits[0] == 1, "slash strike hits the target in reach exactly once")
	# Shield held after the slash; firing allowed while shielded.
	await _frames(20)
	_check(player.shield_up, "back side button raises the shield after the slash")
	await _shot("v2b_shield")
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, false)
	await _frames(10)
	_check(not player.shield_up, "releasing the button lowers the shield")
	# Cruise rules
	await _key(KEY_Z, true)
	await _key(KEY_Z, false)
	await _frames(40)
	await _key(KEY_2, true)
	await _frames(10)
	await _key(KEY_2, false)
	_check(player.input_adapter.cruise, "vulcan fire keeps cruise")
	# D4 combo in cruise: 3 inside each window chains slash_cruise -> slash_2_cruise -> slash_3_cruise; no target -> in place.
	a.global_position = player.global_position + (-player.global_basis.z) * 2000.0
	var stages := []
	for press in 3:
		await _key(KEY_3, true)
		await _key(KEY_3, false)
		for i in 90:
			var clip: String = player.model_fsm.current_action()
			if clip.begins_with("slash") and not stages.has(clip): stages.append(clip)
			if player.slash_stage == press + 1 and player.slash_time >= (0.30 if press == 0 else 0.15): break
			await _frames(1)
		if press == 1: await _shot("d4_combo_s2_cruise")
	for i in 120:
		var clip: String = player.model_fsm.current_action()
		if clip.begins_with("slash") and not stages.has(clip): stages.append(clip)
		if player.slash_stage == 0: break
		await _frames(1)
	_check(stages == ["slash_cruise", "slash_2_cruise", "slash_3_cruise"], "D4: 3-press combo plays the three cruise stages in order (%s)" % [stages])
	_check(player.input_adapter.cruise and player.cruise_morph > 0.99, "D4: the combo keeps cruise form")
	_check(player.slash_stage == 0 and player.slash_left == 0.0, "combo ends after stage 3")
	_check(player.anim_has("slash_2") and player.anim_has("slash_3") and player.anim_has("slash_cruise"), "normal and cruise combo clips are built")
	# A press outside the window does not chain (stage 1 only).
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	await _frames(3)
	await _key(KEY_3, true) # before the 0.22 s window opens: ignored
	await _key(KEY_3, false)
	var max_stage := 0
	for i in 120:
		max_stage = maxi(max_stage, player.slash_stage)
		if player.slash_stage == 0: break
		await _frames(1)
	_check(max_stage == 1, "a press before the window opens does not chain (max stage %d)" % max_stage)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(player.input_adapter.cruise, "D2: rifle fire keeps cruise")
	await _key(KEY_Z, true)
	await _key(KEY_Z, false)
	# Xi-only assets
	_check(player.funnel_launch_sound == "xi_missile_launch" and b.funnel_launch_sound == "funnel_fire", "missile sound swap is Xi-only")
	_check(ResourceLoader.exists(SoundBank.sfx_path("xi_beam_rifle")) and ResourceLoader.exists(SoundBank.sfx_path("xi_missile_launch")), "new rifle/missile sounds resolve through SoundBank")
	_check(SoundBank.bus_for("xi_beam_rifle") == "RIFLE" and SoundBank.bus_for("xi_missile_launch") == "FUNNEL", "new sounds use the existing buses")
	_check(not b.has_method("_release_beam"), "beam/charge path exists only on the Simulation Xi")
	# D5: spread cone grows with angular rate and on hit, recovers; samples stay inside the cone; debug circle hidden by default.
	_check(not player.input_adapter.spread_debug, "D5: spread debug circle hidden by default")
	var calm: float = player.spread_deg()
	var spread_axis := Vector3.FORWARD
	var spread_worst := 0.0
	var mean := 0.0
	for i in 400:
		var ang := rad_to_deg(spread_axis.angle_to(player.spread_dir(spread_axis)))
		spread_worst = maxf(spread_worst, ang)
		mean += ang / 400.0
	_check(spread_worst <= calm + 0.01 and mean > calm * 0.3, "D5: rifle spread samples stay inside the %.2f deg cone (max %.2f, mean %.2f)" % [calm, spread_worst, mean])
	var saved_w: Vector3 = player.dynamics.angular_velocity
	player.dynamics.angular_velocity = Vector3(0, 1.0, 0)
	var turning: float = player.spread_deg()
	player.dynamics.angular_velocity = saved_w
	_check(turning > calm + 2.0, "D5: spread grows with angular rate (%.2f -> %.2f deg at 1 rad/s)" % [calm, turning])
	player._on_hit_feedback(10.0, a, Damage.Type.BEAM)
	var kicked: float = player.spread_deg()
	await _frames(90)
	var recovered: float = player.spread_deg()
	_check(kicked >= calm + 2.9 and recovered < kicked - 1.0, "D5: hit kicks the spread then it recovers (%.2f -> %.2f after 1.5 s)" % [kicked, recovered])
	await _key(KEY_F3, true)
	await _key(KEY_F3, false)
	player._on_hit_feedback(10.0, a, Damage.Type.BEAM)
	await _frames(2)
	await _shot("d5_spread_debug")
	_check(player.input_adapter.spread_debug, "D5: F3 shows the spread debug circle")
	await _key(KEY_F3, true)
	await _key(KEY_F3, false)
	# Console interface for the touch console (artist): cycle_target / flare / toggle_form + list bearing.
	var CC := preload("res://scripts/simulation/console_command.gd")
	var lock_before = player.lock.target
	var r_cycle: Dictionary = CC.execute(hud, "cycle_target")
	_check(r_cycle["ok"] == (player.lock.target != lock_before), "console cycle_target reports whether the lock moved (%s)" % [r_cycle])
	var flares_before: int = player.flare_count
	var r_flare: Dictionary = CC.execute(hud, "flare")
	_check((r_flare["ok"] and player.flare_count < flares_before) or (not r_flare["ok"] and r_flare["reason"] != ""), "console flare deploys or gives a reason (%s, %d -> %d)" % [r_flare, flares_before, player.flare_count])
	var cruise_before: bool = player.input_adapter.cruise
	var r_form: Dictionary = CC.execute(hud, "toggle_form")
	_check(r_form["ok"] and player.input_adapter.cruise != cruise_before, "console toggle_form toggles cruise in Simulation")
	CC.execute(hud, "toggle_form")
	var track_rows: Array = player.targeting.list()
	_check(not track_rows.is_empty() and track_rows[0].has("bearing"), "track list rows carry a bearing (%s)" % [track_rows[0] if not track_rows.is_empty() else "none"])
	await _d7_d8_d9(a)
	# V2-09 capture: hit / saber-restricted / slow cards stacked.
	hud.notify.push("hit", hud.notify.Kind.HIT, "被近战命中")
	hud.notify.push("saber", hud.notify.Kind.SABER, "光束军刀受限", "剩余 3.0 s", 3.0)
	hud.notify.push("slow", hud.notify.Kind.SLOW, "减速 90%", "剩余 2.0 s", 2.0)
	await _frames(30)
	await _shot("v2_notify_stack")
	print("C2_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _enemy_smoke() -> void:
	_check(enemy_nodes.size() == 2 and enemy_nodes.all(func(a): return is_instance_valid(a) and a.alive), "two armed Gustav00 spawned")
	_check(enemy_nodes[0].profile.rifle_count > 0 or enemy_nodes[0].profile.vulcan_ammo > 0, "enemy profile is the armed variant")
	var start_distance: float = enemy_nodes[0].global_position.distance_to(player.global_position)
	var near := start_distance
	var bus_idx := AudioServer.get_bus_index(Settings.BUS_ALARM)
	var stray: Array[String] = []
	var alarm_plays := 0
	var lock_seen := false
	var gate_ok := true
	var threat_seen := false
	var closest := INF # per-frame closest approach, for the min-separation check
	for second in 45:
		for f in 60:
			await _frames(1)
			for ai in enemy_nodes:
				if is_instance_valid(ai): closest = minf(closest, ai.global_position.distance_to(player.global_position))
		for lk in enemy_locks:
			if is_instance_valid(lk) and lk.target == player: lock_seen = true
		var threat := alarm_threat_active()
		threat_seen = threat_seen or threat
		if AudioServer.is_bus_mute(bus_idx) == threat: gate_ok = false
		for node in Audio.find_children("*", "AudioStreamPlayer", true, false):
			var sp := node as AudioStreamPlayer
			if not sp.playing or sp.stream == null: continue
			var path := sp.stream.resource_path.get_file()
			if path.begins_with("alarm_") or path.begins_with("voice_"):
				alarm_plays += 1
				if sp.bus != Settings.BUS_ALARM: stray.append("%s on %s" % [path, sp.bus])
		for ai in enemy_nodes:
			if is_instance_valid(ai): near = minf(near, ai.global_position.distance_to(player.global_position))
	print("ENEMY_SMOKE shots=", enemy_shots, " hits=", player_hits, " start_distance=", start_distance, " distance=", near)
	print("ENEMY_SMOKE alarm_plays=", alarm_plays, " lock_seen=", lock_seen, " stray=", stray)
	_check(threat_seen and gate_ok, "auto gate: ALARM bus sounds exactly while a threat is near/locking")
	_check(stray.is_empty(), "every alarm/warning voice player is on the ALARM bus")
	var command = preload("res://scripts/simulation/console_command.gd")
	var r1: Dictionary = command.execute(hud, "toggle_alarm_voice")
	Settings.set_alarm_threat(true)
	_check(r1.ok and r1.muted and AudioServer.is_bus_mute(bus_idx), "manual mute wins even with a threat present")
	Settings.alarm_muted = false
	Settings.load_config()
	_check(Settings.alarm_muted, "manual mute persists through save/load")
	Settings._apply_alarm_mute()
	var r2: Dictionary = command.execute(hud, "toggle_alarm_voice")
	_check(r2.ok and not r2.muted and not AudioServer.is_bus_mute(bus_idx), "releasing manual mute returns to the auto gate (threat -> sound)")
	Settings.set_alarm_threat(false)
	_check(AudioServer.is_bus_mute(bus_idx), "no threat -> quiet again")
	_check(player.alive and player.hp > 0.0, "Xi survives (invincible)")
	_check(enemy_shots > 0, "enemies fired at least once")
	_check(near < start_distance, "enemies approached the Xi")
	_check(closest >= ENEMY_MIN_SEPARATION - 0.5, "Gustavs keep >= %.0f m from the Xi (closest %.1f m)" % [ENEMY_MIN_SEPARATION, closest])
	_check(hit_reactions > 0, "non-saber hits trigger the hit reaction (G7)")
	_check(player_hits > 0, "enemy fire connected with the Xi (hull or I-field feedback)")
	print("ENEMY_SMOKE_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _frames(count: int) -> void:
	for i in count: await get_tree().physics_frame

func _check(condition: bool, text: String) -> void:
	if condition: checks += 1
	else: failures += 1
	print("XI_TESTBED ", "PASS " if condition else "FAIL ", text)

## D2-b: play `clip` (empty = current idle), seek to `t`, freeze the hull and shoot from the named cameras.
## D2-c: GLB local rotation keys (xyzw) of the cruise shield clips, from the motion designer.
const D2C_KEYS := {
	"up": {"UpperArm.L": Quaternion(-0.2007,-0.6855,0.0597,0.6974), "LowerArm.L": Quaternion(-0.0806,0.3533,-0.1002,0.9266), "Hand.L": Quaternion(-0.0140,-0.0734,0.0649,0.9951)},
	"hold": {"UpperArm.L": Quaternion(-0.2007,-0.6855,0.0597,0.6974), "LowerArm.L": Quaternion(-0.0806,0.3533,-0.1002,0.9266), "Hand.L": Quaternion(-0.0140,-0.0734,0.0649,0.9951)},
	"down": {"UpperArm.L": Quaternion(-0.3213,-0.6371,0.1749,0.6785), "LowerArm.L": Quaternion(-0.0194,0.1466,-0.0028,0.9890), "Hand.L": Quaternion(-0.0140,-0.0734,0.0649,0.9951)},
}

func _check_arm_keys(label: String, keys: Dictionary) -> void:
	var skel: Skeleton3D = player._model_skel
	var report := []
	var worst := 0.0
	for bone in keys:
		var q: Quaternion = skel.get_bone_pose_rotation(skel.find_bone(bone)).normalized()
		var deg := rad_to_deg(q.angle_to((keys[bone] as Quaternion).normalized()))
		worst = maxf(worst, deg)
		report.append("%s %.1f deg" % [bone, deg])
	print("D2C ", label, " ", report)
	_check(worst < 2.0, "D2-c %s: left arm matches the GLB keys within 2 deg (%s)" % [label, ", ".join(report)])

func _pose_shots(clip: String, t: float, name_fmt: String, cams: Array, keys := {}) -> void:
	var ap: AnimationPlayer = player.model_anim.player
	if clip != "":
		ap.play(clip, 0.0) # raw clip, no cross-fade: the capture shows only this clip
		ap.seek(t, true)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	if not keys.is_empty(): _check_arm_keys("%s@%.3f (AnimationPlayer only)" % [clip, t], keys)
	var layers := find_children("*", "CanvasLayer", false, false)
	for l in layers: l.visible = false
	var skel: Skeleton3D = player._model_skel
	var chest: Vector3 = (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("Chest"))).origin
	var fwd: Vector3 = -player.global_basis.z
	var left: Vector3 = -player.global_basis.x
	var dist: float = player.profile.target_height * 1.5
	var cam := Camera3D.new()
	var light := OmniLight3D.new()
	light.omni_range = dist * 3.0
	light.light_energy = 2.0
	add_child(cam)
	add_child(light)
	for c in cams:
		var dir: Vector3 = (fwd + left).normalized() if c == "A" else left
		cam.global_position = chest + dir * dist
		cam.look_at(chest, player.global_basis.y)
		light.global_position = chest + fwd * dist
		cam.make_current()
		await _shot(name_fmt % c)
	cam.queue_free()
	light.queue_free()
	chase.make_current()
	for l in layers: l.visible = true
	player.process_mode = Node.PROCESS_MODE_INHERIT

func _shot(tag: String) -> void:
	await _render_frames(3)
	_record(tag)
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join(tag + ".png")
	var result := get_viewport().get_texture().get_image().save_png(path)
	print("XI_TESTBED_SCREENSHOT ", path, " result=", result)

func _record(tag: String) -> void:
	# Diagnostic coordinates are observations, not proof of visible barrel alignment.
	var muzzle: Vector3 = player.global_transform * player._rifle_muzzle_local(0)
	records.append({"tag": tag, "position": str(player.global_position),
		"basis": str(player.global_basis), "velocity": str(player.velocity),
		"first_person": Settings.first_person, "rifle_mag": player.rifle_mag,
		"rifle_origin_world": str(muzzle), "aim_origin_world": str(player._rifle_origin()),
		"muzzle_live_bone_world": str(player.to_global(player._live_weapon_anchor("muzzle_L"))),
		"units": Game.units.size(), "form": player.profile.form,
		"note": "Gun port coordinates only; visible geometry and shot frame need visual comparison."})
	var file := FileAccess.open(out_dir.path_join("observations.json"), FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(records, "\t"))

func _press(action: String, count: int) -> void:
	await get_tree().process_frame
	Input.action_press(action)
	await _render_frames(1)
	await _frames(count)
	Input.action_release(action)
	await _frames(2)

func _render_frames(count: int) -> void:
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		return
	for i in count:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

func _smoke_run() -> void:
	_check(Game.units.size() == 1 and player.profile.id == SuitProfile.Id.XI, "exactly one XI registered")
	_check(find_children("*", "MainMenu", true, false).is_empty(), "no menu instantiated")
	_check(world.ocean != null and Game.active_map.id == MapDef.Id.PACIFIC, "real Pacific ocean")
	var start := player.global_position
	var throttle_before := player.fm.throttle
	await _press("throttle_up", 25)
	_check(player.fm.throttle > throttle_before, "production throttle input")
	await _press("roll_left", 8)
	_check(not player.basis.is_equal_approx(Basis.IDENTITY), "production roll input")
	var magazine := player.rifle_mag
	await _press("fire_primary", 3)
	_check(player.rifle_mag < magazine, "production rifle consumes ammunition")
	_check(player.global_position.distance_to(start) > 10, "live simulation moves player")
	await _shot("01_cockpit_live")
	Settings.first_person = false
	# Physics can catch up several times within a rendered frame. Let the root
	# controller apply view settings and the production chase transition settle.
	await get_tree().create_timer(0.8).timeout
	await _render_frames(3)
	_check(player.model_root.visible, "third person shows actual XI model")
	await _shot("02_exterior_live")
	await _reset()
	_check(Game.units.size() == 1 and player.alive and player.rifle_mag == player.profile.rifle_magazine, "reset recreates one healthy loaded XI")
	print("XI_TESTBED_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

## D7 wheel modes + charge shot, D8 semi-auto snap/lock tone, D9 cockpit body toggle.
func _d7_d8_d9(a: BanditAI) -> void:
	player.dynamics.reset(player.global_position, Basis.looking_at(a.global_position - player.global_position, Vector3.UP))
	player.targeting.select(player, player.targeting.list().filter(func(r): return r.distance < 2500.0)[0].id)
	# D8
	await _frames(120)
	_check(player.semi_auto() and player.assist_snapped and player.lock_tones >= 1, "D8: semi-auto snaps to the target and played the lock tone on lock (snap %s lock %s tones %d)" % [player.assist_snapped, player.assist_locked, player.lock_tones])
	await _key(KEY_C, true)
	await _key(KEY_C, false)
	await _frames(2)
	_check(not player.semi_auto() and not player.assist_snapped and not player.assist_locked, "D8: C turns semi-auto off (no snap, no lock state)")
	await _key(KEY_C, true)
	await _key(KEY_C, false)
	# D7
	player.combat.ammo = player.combat.capacity
	await _mouse_button(MOUSE_BUTTON_WHEEL_DOWN, true)
	await _mouse_button(MOUSE_BUTTON_WHEEL_DOWN, false)
	await _frames(2)
	_check(player.combat.mode == player.combat.Mode.CHARGE, "D7: wheel down AUTO -> CHARGE (%s)" % player.combat.MODE_NAMES[player.combat.mode])
	var tick0: int = player.last_beam.get("tick", -1)
	var ammo0: int = player.combat.ammo
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _frames(130)
	var charged: float = player.combat.charge
	_check(player.last_beam.get("tick", -1) == tick0 and charged > 0.9, "D7: holding charges without firing (%.2f)" % charged)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	var beam_fx: Node = null
	for i in 30:
		if player.last_beam.get("tick", -1) != tick0: break
		await _frames(1)
	for n in player.projectile_container.get_children():
		if n.get_script() == preload("res://scripts/simulation/xi_beam.gd") and n.host == player: beam_fx = n
	await _shot("d7_charge_beam")
	_check(player.last_beam.get("charge", 0.0) > 0.9 and beam_fx != null and beam_fx.width_m > beam_fx.WIDTH * 2.0 and ammo0 - player.combat.ammo == 3, "D7: release fires a wide charge shot costing 3 energy (charge %.2f, width %s, cost %d)" % [player.last_beam.get("charge", 0.0), beam_fx.width_m if beam_fx else -1, ammo0 - player.combat.ammo])
	_check(player.last_beam.collider == null or player.last_hit_tick == player.last_beam.tick, "HUD hit stamp: last_hit_tick matches a hitting beam (%s, %d)" % [player.last_beam.collider, player.last_hit_tick])
	await _mouse_button(MOUSE_BUTTON_WHEEL_UP, true)
	await _mouse_button(MOUSE_BUTTON_WHEEL_UP, false)
	await _frames(2)
	_check(player.combat.mode == player.combat.Mode.AUTO, "D7: wheel up back to AUTO")
	# D9
	Settings.first_person = true
	await _frames(10)
	_check(not player.model_visible(), "D9: own hull hidden in the cockpit by default")
	await _key(KEY_F2, true)
	await _key(KEY_F2, false)
	await _frames(10)
	_check(player.model_visible() and is_equal_approx(chase.near, chase.COCKPIT_BODY_NEAR), "D9: F2 shows the hull with the head-clip near plane (near %.1f)" % chase.near)
	await _shot("d9_cockpit_body")
	await _key(KEY_F2, true)
	await _key(KEY_F2, false)
	await _frames(5)
	_check(not player.model_visible() and is_equal_approx(chase.near, chase.DEFAULT_NEAR), "D9: F2 again hides it and restores near")
	Settings.first_person = false
	await _frames(5)

func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = get_viewport().get_mouse_position() # avoid a synthesized cursor jump
	event.global_position = event.position
	Input.parse_input_event(event)
	await get_tree().process_frame

func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await get_tree().process_frame

func _flight_smoke_run() -> void:
	_check(Game.units.size() == 1 and player.has_method("initialize_simulation"), "Simulation selected, single XI")
	await _key(KEY_F4, true)
	await _key(KEY_F4, false)
	var start: Vector3 = player.global_position
	await _key(KEY_W, true)
	await _frames(60)
	await _key(KEY_W, false)
	var coast: Vector3 = player.dynamics.linear_velocity
	_check(coast.z < -5.0 and player.global_position.distance_to(start) > 1.0, "event input produces continuous forward thrust")
	await _frames(30)
	var released: float = player.dynamics.linear_velocity.length()
	_check(released > 0.5, "released input keeps momentum (no instant stop; thrust unwinds through jerk limit)")
	await _key(KEY_X, true)
	await _frames(45)
	await _key(KEY_X, false)
	_check(player.dynamics.linear_velocity.length() < coast.length() * 0.6, "active thrust braking decelerates")
	await _key(KEY_SPACE, true)
	await _key(KEY_A, true)
	await _frames(25)
	await _key(KEY_A, false)
	await _key(KEY_SPACE, false)
	_check(player.dynamics.angular_velocity.z > 0.1 and not player.global_basis.is_equal_approx(Basis.IDENTITY), "roll integrates angular velocity and attitude")
	await _key(KEY_F4, true)
	await _key(KEY_F4, false)
	var before_mouse: Basis = player.global_basis
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(100, -40)
	motion.screen_relative = motion.relative
	Input.parse_input_event(motion)
	await _frames(8)
	_check(not player.global_basis.is_equal_approx(before_mouse) and player.dynamics.angular_velocity.x > 0.001 and player.dynamics.angular_velocity.y < -0.001, "mouse event reaches Simulation angular integration")
	await _shot("flight_01_cockpit")
	Settings.first_person = false
	await get_tree().create_timer(0.8).timeout
	await _shot("flight_02_exterior")
	await _reset()
	_check(player.dynamics.linear_velocity.is_zero_approx() and player.dynamics.angular_velocity.is_zero_approx(), "reset clears momentum and pending input")
	await _key(KEY_F6, true)
	await _key(KEY_F6, false)
	await _frames(8)
	_check(not simulation_mode and not player.has_method("initialize_simulation") and player.fm.speed > 0.0, "F6 restores production Classic player route")
	print("FLIGHT_LAB_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	Settings.end_isolated()
