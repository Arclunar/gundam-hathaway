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
var weapon_overlay: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.begin_isolated()
	Settings.first_person = true
	var args := OS.get_cmdline_user_args()
	smoke = "--smoke" in args
	focus_free = smoke or "--weapon-smoke" in args or "--enemy-smoke" in args or "--anim-smoke" in args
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
	# User default for the testbed is muted; the console mute key flips it (isolated settings reset per run).
	Settings.set_alarm_muted(true)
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
	if not get_tree().paused:
		if Input.is_action_just_pressed("toggle_fpv"): Settings.toggle_first_person()
		if Settings.first_person and Input.is_action_just_pressed("cycle_dash_screen"): Settings.cycle_dash_screen()
	chase.first_person = Settings.first_person
	chase.roll_blend = Settings.cam_roll_blend()
	chase.shake_scale = Settings.cam_shake_scale()
	chase.motion_scale = Settings.cam_motion_scale()
	chase.boost_amount = player.boost_intensity
	player.set_model_visible(not Settings.first_person and player.alive)
	chase.set_look_back(Input.is_action_pressed("look_back"))
	banner.text = "XI / PACIFIC NIGHT | F1 cockpit / exterior | F7 reset | F8 screenshot | F9 dual screen | F10 QUIT\nW/S pitch · A/D roll · Q/E yaw · Shift boost · Ctrl hover · LMB rifle · R reload · Z transform\nEsc pause / resume | M instrument page | hold MMB head look | local damage unavailable"
	if simulation_mode:
		var adapter = player.input_adapter
		var can_capture: bool = adapter.mouse_flight and player.controls_enabled and not get_tree().paused and (get_window().has_focus() or focus_free)
		if not can_capture and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif can_capture and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		banner.text = "SIMULATION V0.2 | F6 Classic | F7 reset | F1 view | F8 capture | F9 dual | F10 QUIT
Gear %s (wheel or [ ] : R H 1 2 3) · W/S fwd/back · A/D strafe · Q/E world down/up · Space+A/D roll · mouse = target attitude
Shift thrust · Ctrl tap=H hold=brake · X brake · F4 mouse flight %s · MMB head look
LMB rifle · RMB hybrid aim (+side button = forced independent) · F5 aim mode %s · C auto/forward · R reload | %.1f m/s / %.2f rad/s" % [["R","H","1","2","3"][adapter.gear + 1], "ON" if adapter.mouse_flight else "OFF", ["Hybrid","Independent","Full Follow"][adapter.aim_mode], player.dynamics.linear_velocity.length(), player.dynamics.angular_velocity.length()]
	else:
		banner.text = "CLASSIC | F6 Simulation | " + banner.text
	if get_tree().paused: banner.text += "\nPAUSED — Esc resumes / F7 resets / F10 quits"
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
		KEY_F:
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
	var cases := [
		["hover_H", 0, [], "idle"],
		["cruise_2", 2, [], "fly_f"],
		["reverse_R", -1, [], "fly_b"],
		["cruise_3", 3, [], "fly_f"],
		["strafe_right", 0, [KEY_D], "fly_r"],
		["climb_E", 0, [KEY_E], "fly_u" if player.anim_has("fly_u") else "idle"],
		["boost_forward", 0, [KEY_W, KEY_SHIFT], "dash_"],
	]
	var lean := {}
	for case in cases:
		player.dynamics.reset(player.global_position, player.global_basis)
		player.input_adapter.clear()
		player.input_adapter.gear = case[1]
		for key in case[2]: await _key(key, true)
		await _frames(150)
		var action: String = player.model_fsm.current_action()
		# Sign-free: how far the model's up axis tips toward the body's forward (top forward = forward lean).
		lean[case[0]] = player.model_pivot.global_basis.y.normalized().dot(-player.global_basis.z)
		print("ANIM_SMOKE ", case[0], " pivot_pitch=", lean[case[0]], " action=", action, " state=", player.model_fsm.state_name(), " speed=", player.dynamics.linear_velocity.length())
		var expected: String = case[3]
		var ok := action.begins_with(expected) if expected != "idle" else not (action.begins_with("fly_") or action.begins_with("dash_"))
		_check(ok, "anim %s selects %s (got %s)" % [case[0], expected, action])
		await _shot("anim_%s" % case[0])
		if case[0] in ["hover_H", "cruise_3"]:
			player.set_physics_process(false) # freeze motion; the lean pose stays as set
			chase.set_physics_process(false)
			chase.global_position = player.global_position + player.global_basis.x * 75.0
			chase.look_at(player.global_position, Vector3.UP)
			await _shot("anim_side_%s" % case[0])
			chase.set_physics_process(true)
			player.set_physics_process(true)
		for key in case[2]: await _key(key, false)
	_check(lean["cruise_3"] > lean["cruise_2"] + 0.02 and lean["cruise_2"] > lean["hover_H"] + 0.02, "forward lean grows with gear (up·forward): H %.3f < 2 %.3f < 3 %.3f" % [lean["hover_H"], lean["cruise_2"], lean["cruise_3"]])
	_check(lean["cruise_3"] > 0.2, "gear 3 is actually tipped forward, not just less back: %.3f" % lean["cruise_3"])
	_check(lean["reverse_R"] < lean["hover_H"] - 0.02, "R leans back: %.3f < H %.3f" % [lean["reverse_R"], lean["hover_H"]])
	_check(lean["boost_forward"] > lean["hover_H"] + 0.02, "boost forward leans forward: %.3f" % lean["boost_forward"])
	_check(player.weapon_pose.head >= 0, "head bone available for the aim look layer")
	print("ANIM_SMOKE_RESULT ", checks, " PASS / ", failures, " FAIL")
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
	for second in 45:
		await _frames(60)
		for lk in enemy_locks:
			if is_instance_valid(lk) and lk.target == player: lock_seen = true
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
	_check(bus_idx >= 0 and AudioServer.is_bus_mute(bus_idx), "testbed ALARM bus is muted")
	_check(stray.is_empty(), "every alarm/warning voice player is on the ALARM bus")
	var command = preload("res://scripts/simulation/console_command.gd")
	var r1: Dictionary = command.execute(hud, "toggle_alarm_voice")
	_check(r1.ok and not r1.muted and not AudioServer.is_bus_mute(bus_idx), "mute key unmutes the ALARM bus")
	var r2: Dictionary = command.execute(hud, "toggle_alarm_voice")
	_check(r2.ok and r2.muted and AudioServer.is_bus_mute(bus_idx), "mute key mutes it again")
	Settings.alarm_muted = false
	Settings.load_config()
	_check(Settings.alarm_muted, "muted state persists through save/load")
	_check(player.alive and player.hp > 0.0, "Xi survives (invincible)")
	_check(enemy_shots > 0, "enemies fired at least once")
	_check(near < start_distance, "enemies approached the Xi")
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
