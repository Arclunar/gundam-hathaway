extends Node3D
## XI-only playable fixture. Reuses production simulation, world, camera and HUD.
## No Main, main menu, campaign, opponent, or alternate suit is instantiated.
var world: WorldBuilder
var player: PlayerController
var chase: ChaseCamera
var lock: LockOnSystem
var hud: FlightHUD
var projectiles: Node3D
var units: Node3D
var banner: Label
var _manual_help := false
var replay_free := false
var build_id := "" # E10: git short hash (+"*" when the tree has local changes), shown on the banner

## E10: which build is running. git may be missing (exported build) -> "unknown".
static func git_build_id() -> String:
	var out := []
	if OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "--short", "HEAD"], out) != 0 or out.is_empty():
		var stamp := FileAccess.get_file_as_string("res://build_id.txt").strip_edges().get_slice("
", 0) # play copy has no .git; sync script writes this
		return stamp if stamp != "" else "unknown"
	var id := String(out[0]).strip_edges()
	var dirty := []
	OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "status", "--porcelain", "--untracked-files=no"], dirty)
	return id + ("*" if not dirty.is_empty() and not String(dirty[0]).strip_edges().is_empty() else "")
var gustav_prop:=false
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
## 12-18 user: enemies that run the full player stack (XiSimulationPlayer + auto_pilot), e.g. enemy Penelope.
var sim_enemies: Array[Node3D] = []
var enemy_shots := 0
var player_hits := 0
var hit_reactions := 0
var launch_settings: Dictionary = {}
var launch_args := PackedStringArray()
var _from_sortie := false
## 12-19 user: "重选敌人" on the defeat page reloads into the sortie menu (also for launcher starts) and keeps
## the launcher-only options (difficulty, test mode) the sortie menu doesn't offer.
static var _resortie := false
var _defeat_page
var enemy_label := "古斯塔夫00"
@export var alarm_range := 3000.0 # m, V2-01 auto alarm distance
const ALARM_APPROACH_HOLD_S := 0.5 # s, enemy must keep closing inside alarm_range
const ALARM_CLOSING_MIN := 15.0 # m/s, minimum closing speed to count as approaching
const ALARM_ATTACK_HOLD_S := 2.5 # s, alarm window after an enemy fires
const ALARM_TONE_COOLDOWN_S := 2.5
var _approach_timers := {}
var _approach_notified := {}
var _enemy_approaching_active := false
var _enemy_attack_alarm_left := 0.0
var _alarm_tone_cd := 0.0
const WAVE_RESPAWN_DELAY_S := 10.0 # 12-11 user: next wave 10 s after the last enemy dies
var wave_number := 1
var story_driven := false # 12-22 immersive city: the story spawns / releases enemies, no wave respawn
var waves_cleared := 0
var total_kills := 0
var allies: Array[Node3D] = [] # 12-22 story: Messers on the player's side (immersive_allies.gd gives the orders)
var ally_kills := 0
var total_damage_dealt := 0.0
var _session_elapsed := 0.0
var _wave_respawn_left := -1.0
var scoreboard_open := false
var immersive_env: Node # immersive_env.gd, launch_immersive only
const PausePage := preload("res://scripts/testbed/flight_pause_menu.gd")
var _pause_menu: PausePage
var _cel_post: MeshInstance3D
var _pilot_status: Label
var _fps_label: Label
var _fps_start_us := 0
var _fps_frames := 0
var _previous_lights := Settings.EffectLighting.FULL
var _previous_closeups := true
var _scoreboard_root: Control
var _scoreboard_body: Label
const ENEMY_MIN_SEPARATION := 80.0 # m, Gustavs dogfight outside this (cockpit view stays clear)
## R11 (user): Simulation-testbed Gustavs fly slower so the rifle can be aimed: top speed, accel / brake and
## turn rates x this. Classic untouched.
const GUSTAV_SPEED_FACTOR := 0.6
## Original enemy speed baseline before 2026-12-08 200 KM/H pacing:
##   Gustav00 = 0.6x (GUSTAV_SPEED_FACTOR), other Simulation enemies = 1.0x.
const SIM_ENEMY_SPEED_SCALE := 0.16 # matches player ~200 KM/H pacing (133/857 ~= 0.156)
const ALLY_SPEED := SIM_ENEMY_SPEED_SCALE * 1.15
const SIM_GUSTAV_SPEED_SCALE := 0.13 # Gustav slightly slower than Messer / ace suits
const TESTBED_MAGAZINE := 30 # V2-02 testbed-only; SuitProfile data untouched
var weapon_overlay: Control

const Replay := preload("res://scripts/testbed/replay.gd")
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.begin_isolated()
	if (not Settings.automated or "--manual-display" in OS.get_cmdline_user_args()) and not Settings.fullscreen and "--resolution" not in OS.get_cmdline_args():
		Settings.resolution_index = Settings.RESOLUTIONS.size()-1
		Settings.apply_display()
	# 测试与回放共用高画质预设，仅在隔离配置中生效。
	Settings.set_quality_preset(2)
	_previous_lights = Settings.effect_lighting
	_previous_closeups = Settings.contact_closeups
	Settings.effect_lighting = Settings.EffectLighting.OFF
	Settings.contact_closeups = false
	Settings.first_person = true
	if "--vr" in OS.get_cmdline_user_args() or "--vr-preview" in OS.get_cmdline_user_args(): load("res://scripts/vr/vr_rig.gd").start(self)
	var args := Replay.launch_args()
	preload("res://scripts/testbed/combat_warmup.gd").prefetch(args)
	_from_sortie = "--sortie" in args or _resortie
	_resortie = false
	if _from_sortie:
		set_process(false)
		set_process_input(false)
		var menu := preload("res://scripts/testbed/sortie_menu.gd").new()
		var immersive := "--immersive" in Replay.launch_args()
		var city := "--immersive-city" in Replay.launch_args()
		menu.immersive = immersive
		menu.immersive_city = city
		add_child(menu)
		args = await menu.depart
		if immersive: args.append("--immersive") # 12-20: launch_immersive keeps its environment across re-sorties
		if city: # 12-22: the city stands on the Pacific map; flags may not repeat
			args.append("--immersive-city")
			for kv in [["--map", "PACIFIC"]]:
				var at := args.find(kv[0])
				if at >= 0 and at + 1 < args.size(): args[at + 1] = kv[1]
				else: args.append_array(PackedStringArray(kv))
		menu.queue_free()
		set_process(true)
		set_process_input(true)
	launch_args = args
	smoke = "--smoke" in args
	focus_free = Settings.automated # R-NC: single source (Settings.is_automated_args)
	simulation_mode = "--simulation" in args
	if launch_settings.is_empty(): launch_settings = preload("res://scripts/testbed/combat_launch_config.gd").parse(args)
	if not launch_settings.ok:
		push_error(launch_settings.error)
		get_tree().quit(2)
		return
	_groups = preload("res://scripts/testbed/combat_launch_config.gd").groups(launch_settings)
	enemy_label = " + ".join(_groups.map(func(g): return "%s ×%d" % [SuitProfile.by_id(g.suit).display_name, g.count])) if not _groups.is_empty() else "无"
	build_id = git_build_id()
	enemies_enabled = "--enemies" in args
	var output_index := args.find("--output")
	if output_index >= 0 and args.size() > output_index + 1:
		out_dir = args[output_index + 1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var pilot_title := SuitProfile.by_id(_player_suit()).model_name if _grunt_player() else ("ARIZEUS" if _arizeus_player() else "XI")
	DisplayServer.window_set_title(pilot_title + " / " + MapDef.by_id(launch_settings.map).name_cn)
	var loading := await _show_loading() if DisplayServer.get_name() != "headless" else null
	Game.reset()
	Replay.setup(self) # 12-11 --record / --replay <file>: movie recorder / viewer
	if Replay.mode == "play":
		Settings.first_person = false
		_manual_help = true
	if enemies_enabled: Game.match_mode = Game.MatchMode.ENDLESS
	if Replay.mode != "play" and enemies_enabled and "--perf-no-warmup" not in args: preload("res://scripts/testbed/combat_warmup.gd").run() # 12-10 first-shot hitch
	Game.active_suit = _player_suit()
	Game.active_map = MapDef.by_id(launch_settings.map)
	Game.active_time_of_day = Game.active_map.time_of_day
	Game.active_difficulty = Difficulty.make(Difficulty.Level.EASY)
	world = WorldBuilder.new()
	world.name = Game.active_map.code
	world.initial_map = launch_settings.map
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	units = Node3D.new()
	units.name = "Units"
	units.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(units)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	if simulation_mode: projectiles.set_meta(&"simulation_flare_roll", true)
	projectiles.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(projectiles)
	if Replay.mode != "play" and enemies_enabled and "--perf-no-warmup" not in args: preload("res://scripts/testbed/combat_warmup.gd").fx.call_deferred(projectiles) # after _ready: parent busy adding children before that
	chase = preload("res://scripts/simulation/simulation_camera.gd").new()
	chase.first_person = Settings.first_person
	chase.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(chase)
	Settings.changed.connect(_sync_cel_post)
	_sync_cel_post()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = FlightHUD.new()
	hud.set_meta("hide_endless_panel", true) # 12-10 user: ENDLESS here only spawns enemies; no wave/tier panel
	layer.add_child(hud)
	# V2-01: alarms stay quiet until a threat is near (auto gate); the console mute key forces silence.
	Settings.alarm_auto_gate = true
	Settings.set_alarm_muted(false)
	var help_layer := CanvasLayer.new()
	help_layer.layer = 110
	add_child(help_layer)
	banner = _new_banner_line()
	banner.position = Vector2(16, 10)
	help_layer.add_child(banner)
	weapon_overlay = preload("res://scripts/simulation/weapon_hud.gd").new()
	help_layer.add_child(weapon_overlay)
	if Replay.mode == "play":
		banner.hide()
		weapon_overlay.show_status_text = false
	var score_layer := CanvasLayer.new()
	score_layer.layer = 120
	add_child(score_layer)
	_build_scoreboard(score_layer)
	_fps_label = Label.new()
	_fps_label.name = "FrameRate"
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.add_theme_font_size_override("font_size", 15)
	_fps_label.add_theme_color_override("font_color", Color("c9eeff"))
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 3)
	score_layer.add_child(_fps_label)
	_fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_fps_label.offset_left = -142
	_fps_label.offset_right = -20
	_fps_label.offset_top = 3
	_fps_label.offset_bottom = 24
	_fps_label.text = "— FPS"
	_pilot_status = Label.new()
	_pilot_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pilot_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pilot_status.add_theme_color_override("font_color", Color("90e2ff"))
	_pilot_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_pilot_status.add_theme_constant_override("outline_size", 5)
	_pilot_status.add_theme_font_size_override("font_size", 19)
	score_layer.add_child(_pilot_status)
	_pilot_status.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pilot_status.offset_left = -200
	_pilot_status.offset_right = 200
	_pilot_status.offset_top = 44
	_pilot_status.hide()
	_pause_menu = PausePage.new()
	_pause_menu.pilot_requested.connect(_set_pilot)
	score_layer.add_child(_pause_menu)
	_pause_menu.resume_requested.connect(_set_pause_menu.bind(false))
	if _from_sortie:
		_pause_menu.enable_sortie_return(_return_to_sortie)
	if Replay.mode == "play":
		_pause_menu.enable_replay_picker(Replay.recent(), Replay.current_path, func(path: String): Replay.open_other(get_tree(), path))
	_defeat_page = preload("res://scripts/testbed/defeat_page.gd").new()
	score_layer.add_child(_defeat_page)
	_defeat_page.retry_requested.connect(func(): if not resetting: _reset())
	_defeat_page.reselect_requested.connect(_reselect_enemies)
	_spawn_player()
	if Replay.mode == "play": Replay.current.begin_movie()
	await _frames(10)
	# PERF-006: a suit model's fist is measured at its first enlisting, ~100 ms each: here, not two seconds into the fight
	var melee_front = immersive_env.get_node_or_null("MeleeFront") if is_instance_valid(immersive_env) else null
	if melee_front != null: melee_front._enlist(1000)
	# PERF-007: the same for the first missile (it asks every enemy for its hull radius) and the first drawn combat effects
	for u in Game.units:
		if is_instance_valid(u) and u.has_method("hull_radius"): u.hull_radius()
	if is_instance_valid(immersive_env):
		immersive_env.warm_gpu()
		for i in 3: await get_tree().process_frame # drawn once behind the loading screen
	if loading != null: loading.queue_free()
	if not is_instance_valid(player) or not is_instance_valid(hud.player) or chase.target != player or (simulation_mode and not player.simulation_ready):
		banner.text = "启动失败：玩家、相机或 HUD 初始化失败，请查看 Godot 日志。"
		push_error("XI_TESTBED_STARTUP_FAILED")
		if smoke: get_tree().quit(1)
		return
	preload("res://scripts/testbed/combat_warmup.gd").collect()
	print("XI_TESTBED_READY: player=", player.profile.display_name, "; map=", Game.active_map.code, "; mode=", "Simulation V0.2" if simulation_mode else "Classic")
	if "--launch-verify" in args:
		const LAUNCH_VERIFY_PATH := "res://tests/combat_launch_verify.gd"
		if ResourceLoader.exists(LAUNCH_VERIFY_PATH):
			var verifier = load(LAUNCH_VERIFY_PATH)
			if verifier != null:
				await verifier.run(self)
				return
		push_error("XI_TESTBED_LAUNCH_VERIFY_MISSING: %s" % LAUNCH_VERIFY_PATH)
		get_tree().quit(1)
		return
	if "--enemy-smoke" in args: await _enemy_smoke()
	if "--gus-weapons-smoke" in args: await _gus_weapons_smoke()
	if "--beam-shape" in args: # E4/E11, windowed
		var probe = preload("res://scripts/testbed/beam_shape_probe.gd").new()
		add_child(probe)
		var bad: int = await probe.run()
		print("BEAM_SHAPE_RESULT ", probe.checks, " PASS / ", bad, " FAIL")
		get_tree().quit(0 if bad == 0 else 1)
		return
	if "--audio-probe" in args: # loud fly-by diagnosis (windowed: needs a real mixer)
		var ap = preload("res://scripts/testbed/xi_audio_probe.gd").new()
		add_child(ap)
		var res: Dictionary = await ap.run(self)
		get_tree().quit(0 if res["fails"] == 0 else 1)
		return
	if "--demo" in args: # F12, recorded by xi_demo_record.cmd
		var demo = preload("res://scripts/testbed/xi_demo.gd").new()
		add_child(demo)
		await demo.run(self)
		get_tree().quit(0)
		return
	if "--anim-smoke" in args: await _anim_smoke()
	if "--combat2-smoke" in args: await _combat2_smoke()
	if "--penelope-smoke" in args: await preload("res://scripts/testbed/penelope_smoke.gd").run(self) # 12-11
	if "--cruise-shot" in args: # R7-P: cruise form front / back / side / top captures (Z = input_adapter.cruise)
		Settings.first_person = false
		player.input_adapter.cruise = true
		for i in 240:
			if player.cruise_morph >= 0.999: break
			await get_tree().process_frame
		await _frames(30)
		var h: float = player.profile.target_height * 2.2
		var c: Vector3 = player.global_position
		var f: Vector3 = -player.global_basis.z
		var u: Vector3 = player.global_basis.y
		print("CRUISE_SHOT morph=%.2f" % player.cruise_morph)
		await _paused_side_shot("r7p_cruise_ingame_front_after", c, f, u, h)
		await _paused_side_shot("r7p_cruise_ingame_back_after", c, -f, u, h)
		await _paused_side_shot("r7p_cruise_ingame_side_after", c, player.global_basis.x, u, h)
		await _paused_side_shot("r7p_cruise_ingame_top_after", c, u, f, h)
		get_tree().quit(0)
	if "--manual-display" in args: # R-NC: does the picture fill a window sized by the user's display settings?
		for i in 90: await get_tree().process_frame
		print("MANUAL_DISPLAY os_window=%s window.size=%s viewport=%s visible_rect=%s" % [DisplayServer.window_get_size(), get_window().size, get_viewport().size, get_viewport().get_visible_rect().size])
	if "--cruise-aim-probe" in args: # 12-11 cruise RMB aim wobble
		await preload("res://scripts/testbed/perf_probe.gd").cruise_aim_probe(self)
	if "--spawn-probe" in args: # 12-10 wave spawn hitch
		await preload("res://scripts/testbed/perf_probe.gd").spawn_probe(self)
	if "--perf-probe" in args: # 12-10 performance A/B (windowed)
		await preload("res://scripts/testbed/perf_probe.gd").run(self)
	if "--r10-probe" in args: # R10 rifle hit-rate measurement (windowed)
		await preload("res://scripts/testbed/r10_probe.gd").run(self)
		get_tree().quit(0)
	if smoke:
		if simulation_mode: await _flight_smoke_run()
		else: await _smoke_run()

## 12-19 user: shot down -> stop (save) the recording like a wave cut, then offer retry / pick other enemies.
func _on_player_destroyed(_killer, who) -> void:
	if Replay.mode == "play": return
	await get_tree().create_timer(2.5, false).timeout # let the wreck fall on camera (and on the recording)
	if resetting or who != player or not is_instance_valid(player) or player.alive: return
	if Replay.mode == "record" and is_instance_valid(Replay.current): Replay.current.save()
	if is_instance_valid(_defeat_page): _defeat_page.open()

func _reselect_enemies() -> void:
	_resortie = true # the sortie menu keeps its choices (static), difficulty / mode included
	_return_to_sortie()

func _return_to_sortie() -> void:
	_resortie = true
	if resetting: return
	if Replay.mode == "record":
		Replay.current.save()
		if Replay.mode == "record": return
	resetting = true
	get_tree().paused = false
	get_tree().reload_current_scene()

func _gustav_player() -> bool:
	return simulation_mode and "--player-gustav" in launch_args

const MesserPlayer := preload("res://scripts/simulation/messer_simulation_player.gd")
func _messer_player() -> bool:
	return simulation_mode and "--player-messer" in launch_args

## Gustav or Messer: ballistic without its flight platform, takes damage, finite ammo.
func _grunt_player() -> bool:
	return _gustav_player() or _messer_player()

func _player_suit() -> int:
	return MesserPlayer.suit_in(launch_args) if _messer_player() else (SuitProfile.Id.GUSTAV00 if _gustav_player() else SuitProfile.Id.XI)

func _arizeus_player() -> bool:
	return simulation_mode and "--player-arizeus" in launch_args

# Both teams use Penelope's combat and pose logic on the Arizeus jet-powered rig.
func _arizeus_profile(unit, own: SuitProfile) -> SuitProfile:
	var suit := SuitProfile.penelope()
	for f in ["display_name", "model_name", "model_path", "model_native_height", "target_height", "engine_plumes", "engine_plume_color", "engine_plume_radius", "accent"]:
		suit.set(f, own.get(f))
	suit.engine_plume_dirs = []
	suit.model_form_curve = ""
	unit.prepared_clips = {"retarget:penelope": preload("res://scripts/flight/model_anim.gd").retarget_clips(
		preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL, suit.model_anim_files, own.model_path)}
	# Mechanical channels are sampled from cruise_morph after the combat mixer.
	# Do not layer the donor's full-body transformation onto the Arizeus hinges.
	suit.model_anim_form_on = ""
	suit.model_anim_form_off = ""
	suit.model_anim_idle_cruise = ""
	suit.model_anim_files = ["retarget:penelope"]
	unit.jet_drive = true
	return suit

## Building the map and suits blocks the main thread for tens of seconds; without this the window is the bare blue clear colour.
func _show_loading() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 125
	var back := ColorRect.new()
	back.color = Color("080a1b")
	layer.add_child(back)
	var text := Label.new()
	text.text = "载入中 …  %s" % MapDef.by_id(launch_settings.map).name_cn
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.add_theme_font_size_override("font_size", 28)
	text.add_theme_color_override("font_color", Color("b8caff"))
	layer.add_child(text)
	add_child(layer)
	for c: Control in [back, text]: c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)
	set_process_input(false)
	for i in 3: await get_tree().process_frame # drawn frames; several physics ticks can fall inside one
	set_process(true)
	set_process_input(true)
	return layer

func _spawn_player() -> void:
	player = MesserPlayer.new() if _messer_player() else preload("res://scripts/simulation/gustav_simulation_player.gd").new() if _gustav_player() else (preload("res://scripts/simulation/xi_simulation_player.gd").new() if simulation_mode else preload("res://scripts/testbed/classic_test_player.gd").new())
	player.name = "GustavPlayer" if _gustav_player() else "XiPlayer"
	if _messer_player():
		player.profile = MesserPlayer.messer_profile(_player_suit())
	elif _gustav_player():
		player.profile = preload("res://scripts/simulation/gustav_simulation_player.gd").player_profile()
	elif _arizeus_player():
		player.profile = _arizeus_profile(player, SuitProfile.arizeus())
	elif "--penelope" in launch_args:
		player.profile = SuitProfile.penelope()
		if simulation_mode:
			player.profile.model_path = preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL
	else:
		player.profile = SuitProfile.xi()
	player.team = 0
	player.is_player = true
	player.display_name = player.profile.display_name
	player.projectile_container = projectiles
	# Simulation models do not share the placeholder wing and backpack anchors.
	player.use_rig_nav_lights = not simulation_mode
	units.add_child(player)
	player.destroyed.connect(_on_player_destroyed.bind(player))
	player.global_position = Vector3(3000, 1800, 1500)
	if launch_settings.map != MapDef.Id.PACIFIC:
		player.global_position = world.spawn_point(-95.0, world.match_spawn_radius(), world.match_player_alt())
		player.look_at(Vector3(0, player.global_position.y, 0), Vector3.UP)
	if simulation_mode:
		player.require_window_focus = not focus_free
		player.initialize_simulation()
		if not _grunt_player() and not launch_settings.get("normal_mode", false): # normal mode (12-18): profile magazine, finite ammo
			player.combat.capacity = TESTBED_MAGAZINE
			player.combat.ammo = TESTBED_MAGAZINE
			player.infinite_ammo = "--finite-ammo" not in OS.get_cmdline_user_args() # original routes unchanged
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
	if simulation_mode and "--immersive" in launch_args and not is_instance_valid(immersive_env): # F7 keeps the battlefield; 12-20 user: immersive battlefield, launch_immersive/ only
		immersive_env = preload("res://scripts/immersive/immersive_env.gd").new()
		immersive_env.tb = self
		add_child(immersive_env)
	if Replay.mode == "play":
		player.set_process_input(false)
		player.set_replay_observer(replay_free)
	FlightHUD.classic_key_hints = not simulation_mode
	hud.setup(player, chase, lock)
	weapon_overlay.host = player
	weapon_overlay.camera = chase
	Game.set_phase(Game.Phase.FIGHT)
	if _grunt_player():
		player.platform_enabled=launch_settings.get("player_pedal",true)
		if Replay.mode != "play": player.start_player_pedal()
		player.show_prop(gustav_prop)
	if enemies_enabled:
		player.invincible = not _grunt_player() and not launch_settings.get("normal_mode", false) # hits still give feedback (flash, damaged signal) but never reduce hp
		if player.profile.id == SuitProfile.Id.XI: # 12-18 user: Xi hull 10000 (player and enemy)
			player.max_hp = XI_TEST_HP
			player.hp = XI_TEST_HP
		player.damaged.connect(func(_a, _s, _t): player_hits += 1; _on_player_hit_fx(_s, _t))
		player.ifield_hit.connect(func(_a, _s, _t): player_hits += 1; _on_player_hit_fx(_s, _t)) # I-field absorbs first
		player.damaged.connect(func(_a, _s, _t): hit_reactions = maxi(hit_reactions, int(player.melee_hit_reaction.peak.length() > 0.5)))
		player.ifield_hit.connect(func(_a, _s, _t): hit_reactions = maxi(hit_reactions, int(player.melee_hit_reaction.peak.length() > 0.5)))
		_spawn_enemies()

## Mirrors main._attach_ai without Main: same BanditAI, armed Gustav00 profile, own LockOnSystem.
## shortcut: no flight pedal and no formation logic; both enemies simply hunt the Xi.
func _spawn_enemies() -> void:
	_wave_assets.clear()
	_clear_enemies()
	for i in _enemy_total():
		_spawn_enemy(i)
	if is_instance_valid(immersive_env) and immersive_env.allies != null:
		for i in immersive_env.allies.SUITS.size(): _spawn_ally(i, immersive_env.allies.SUITS[i])

func _spawn_ally(i: int, suit_id: int) -> void:
	var ai: BanditAI = preload("res://scripts/ai/gustav_test_ai.gd").new()
	ai.policy_seed = 8300 + i
	ai.name = "Ally%d" % i
	ai.team = player.team
	ai.profile = MesserPlayer.messer_profile(suit_id)
	ai.difficulty = Difficulty.make(Difficulty.Level.HARD)
	ai.display_name = ai.profile.display_name
	ai.min_separation = 0.0
	ai.projectile_container = projectiles
	ai.use_rig_nav_lights = false
	units.add_child(ai)
	ai.set_enemy_speed_mult(ALLY_SPEED)
	ai.wreck_show = true
	ai.global_position = player.global_position + Vector3(400.0 * (i + 1), 200.0, 0.0)
	var lk := LockOnSystem.new()
	lk.name = "%sLockOn" % ai.name
	lk.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(lk)
	lk.setup(ai)
	Game.register_lock(ai, lk)
	ai.lock = lk
	allies.append(ai)
	enemy_locks.append(lk)

func _count_kill(killer) -> void:
	total_kills += 1
	if is_instance_valid(killer) and killer in allies: ally_kills += 1

## Keep the one-unit-per-frame cadence on average, including two-seat platforms. A reset cancels the old wave.
var wave_epoch:=0
var support_boards:Array[FlightPedal]=[]
# Instantiated riders do not keep their PackedScene alive. Retain only the
# variants used by this testbed, across passenger deaths and wave resets.
var _board_scenes: Dictionary = {}
var _wave_model: PackedScene
var _platform_paint := {false: {}, true: {}}
var _wave_assets := preload("res://scripts/testbed/gustav_wave_assets.gd").new()

func _retain_board_scene(kind: int, state: int) -> void:
	var path := FlightPedal.model_path_of(kind, state)
	if _board_scenes.has(path) or "--perf-no-warmup" in OS.get_cmdline_user_args(): return
	var scene := ResourceLoader.load(path) as PackedScene
	if scene != null: _board_scenes[path] = scene


# Large wrecks can still be falling when the timer expires. Detach them
# immediately, then release their meshes separately from new unit registration.
var _retired_wrecks: Array[Node] = []
var _retired_meshes: Array[Node] = []

# Only touch detached, terminal actors, never a falling or replay-visible model.
# A single Gustav has hundreds of mesh leaves. Bound both count and CPU time.
func _release_wreck_slice() -> void:
	var wreck := _retired_wrecks.back() as Node
	if not is_instance_valid(wreck):
		_retired_meshes.clear()
		_retired_wrecks.pop_back()
		return
	var deadline := Time.get_ticks_usec() + 700
	if _retired_meshes.is_empty():
		_retired_meshes = wreck.find_children("*","MeshInstance3D",true,false)
	for i in 32:
		if _retired_meshes.is_empty(): break
		var leaf = _retired_meshes.pop_back()
		if is_instance_valid(leaf) and leaf.get_child_count() == 0:
			leaf.free()
		if Time.get_ticks_usec() >= deadline: break
	if _retired_meshes.is_empty():
		_retired_wrecks.pop_back()
		wreck.free()

var _changing_wave := false

func _spawn_wave_staggered() -> void:
	_changing_wave = true
	_clear_enemies()
	_changing_wave = false
	var epoch:=wave_epoch
	for i in _enemy_total():
		_spawn_enemy(i)
		# A fully prepared two-seat platform must enter with both crew members.
		var board = enemy_nodes[i].pedal_owner() if i < enemy_nodes.size() else null # sim enemies (12-18) have no pedal
		var paired: bool = is_instance_valid(board) and board.riders.size() == 2
		if paired and i % 2 == 0: continue
		for step in (2 if paired else 1):
			if Replay.mode != "":
				await get_tree().physics_frame
				while get_tree().paused and epoch == wave_epoch: await get_tree().physics_frame
			else:
				await get_tree().process_frame
			if epoch!=wave_epoch or resetting or not enemies_enabled: return

var _wave_dir := Vector3.FORWARD # direction of the current wave (picked by its first enemy)
var _wave_drop := Vector2(5500.0, 1500.0) # upgraded Gustav waves: horizontal distance, height above the Xi
var gustav_team

## 12-18 user: two enemy types, each with its own count (combat_launch_config.groups; Gustav group first).
var _groups: Array = []
func _enemy_total() -> int:
	var n := 0
	for g in _groups: n += g.count
	return n
func _group_at(i: int) -> Dictionary:
	for g in _groups:
		if i < g.count: return g
		i -= g.count
	return _groups.back()
func _difficulty() -> Difficulty:
	return Difficulty.make(int(launch_settings.get("difficulty", Difficulty.Level.NORMAL)))

## 12-22 immersive city story: a wiped squad's slots get fresh Gustavs mid-story. Call story_prepare every tick for
## a while first (spreads the model work over frames), then story_respawn once per crew pair.
var _slot_base := 0
func story_prepare(count: int) -> void:
	_wave_assets.prepare(self, count, _pedal_policy())

## "OFF" when Gustavs enter without boards (automated runs, replays). Staging and spawning must agree: a staged board
## that is never launched errors every tick.
func _pedal_policy() -> String:
	var args := OS.get_cmdline_user_args()
	if Replay.mode == "play" or (focus_free and "--sfs-check" not in args) or " ".join(args).contains("-smoke"): return "OFF"
	return launch_settings.get("enemy_pedal", "PAIR")

func story_respawn(base: int, k: int) -> void:
	_slot_base = base
	for i in 2: _spawn_enemy(base + k + i)
	_slot_base = 0

## The same for a player-stack enemy (Penelope) whose wreck is gone; sims are prepared one step per tick.
func story_prepare_sims() -> void:
	_prepare_sims()

func story_respawn_sim(i: int):
	sim_enemies = sim_enemies.filter(func(e): return is_instance_valid(e)) # same slot, so recordings keep their order
	_spawn_sim_enemy(i)
	return sim_enemies.back()

func _spawn_enemy(i: int) -> void:
		var group := _group_at(i)
		var suit := SuitProfile.by_id(group.suit)
		if simulation_mode and suit.id in SIM_ENEMIES: # 12-18 user: AI Xi / Penelope (12-19: + Arizeus) run the player stack
			_spawn_sim_enemy(i)
			return
		var slowed := simulation_mode and suit.id == SuitProfile.Id.GUSTAV00
		if slowed: suit.turn_scale *= GUSTAV_SPEED_FACTOR # R11: Gustav only
		if slowed: suit.ifield_hp = 0.0 # 12-11 user: Gustav I-field off
		if slowed and "--gustav-baseline" in OS.get_cmdline_user_args(): suit.rifle_steady_speed = preload("res://scripts/data/sim_tuning.gd").f("gustav.beam_speed_m_s", 1500.0) # legacy projectile only
		# GUS-001 / GUS-ART-001: only this Simulation fixture opts in; --gustav-baseline
		# retains the original policy, model, and spawn speed for measured comparison.
		var upgraded := slowed and "--gustav-baseline" not in OS.get_cmdline_user_args()
		var upgraded_model := preload("res://scripts/testbed/gustav_model.gd").selected()
		if upgraded and ResourceLoader.exists(upgraded_model):
			suit.model_path = upgraded_model
		# Custom enemy types are not covered by Gustav warmup. Keep the scene
		# alive across the gap after the last instance has been destroyed.
		if i == 0 and not upgraded and not suit.model_path.is_empty():
			var model_path := preload("res://scripts/flight/low_texture_models.gd").resolve_model(suit.model_path)
			if ResourceLoader.exists(model_path): _wave_model = load(model_path) as PackedScene
		var use_board: bool = upgraded and _pedal_policy() != "OFF"
		var cooperative:bool=Replay.mode != "play" and upgraded and int(group.count)>=2 and launch_settings.get("gustav_team",false) and (not focus_free or "--gustav-team" in OS.get_cmdline_user_args() or "--sfs-check" in OS.get_cmdline_user_args())
		if cooperative and not is_instance_valid(gustav_team):
			gustav_team=preload("res://scripts/testbed/gustav_team.gd").new()
			gustav_team.process_physics_priority=-1
			units.add_child(gustav_team)
		var ai: BanditAI = _wave_assets.take_unit(i - _slot_base) if upgraded else null
		var messer := simulation_mode and suit.id in MesserPlayer.SUITS.values()
		if messer: suit = MesserPlayer.messer_profile(suit.id) # same numbers as the drivable one
		if ai == null: ai = preload("res://scripts/testbed/gustav_team_member.gd").new() if cooperative else preload("res://scripts/testbed/gustav_escort.gd").new() if use_board else (preload("res://scripts/ai/gustav_test_ai.gd").new() if upgraded or messer else BanditAI.new())
		if upgraded or messer: ai.policy_seed = 8100 + i
		ai.name = ("Gustav%d" if suit.id == SuitProfile.Id.GUSTAV00 else "Enemy%d") % i
		ai.team = 1
		ai.profile = suit
		ai.difficulty = _difficulty()
		if ai.is_inside_tree(): ai._apply_difficulty() # staged wave units already ran _ready
		ai.display_name = suit.display_name
		ai.min_separation = ENEMY_MIN_SEPARATION if suit.id == SuitProfile.Id.GUSTAV00 and not upgraded else 0.0
		ai.projectile_container = projectiles
		ai.use_rig_nav_lights = not simulation_mode
		if cooperative:
			ai.set("flight_index",i)
			gustav_team.members.append(ai)
		if ai.is_inside_tree():
			ai.activate_enemy()
			ai.process_mode = Node.PROCESS_MODE_INHERIT
			ai.visible = true
		else:
			if upgraded: _wave_assets.assign_to(ai)
			units.add_child(ai)
		if upgraded and i == 0: _wave_assets.learn(ai)
		var enemy_speed_mult := 1.0
		if simulation_mode:
			if slowed and not upgraded:
				enemy_speed_mult = GUSTAV_SPEED_FACTOR # --gustav-baseline keeps original R11 factor
			elif suit.id == SuitProfile.Id.GUSTAV00:
				enemy_speed_mult = preload("res://scripts/data/sim_tuning.gd").f("gustav.speed_scale", SIM_GUSTAV_SPEED_SCALE)
			else:
				enemy_speed_mult = SIM_ENEMY_SPEED_SCALE
			ai.set_enemy_speed_mult(enemy_speed_mult) # top speed (+ accel / brake, rederived)
			ai.wreck_show = true # 12-09: airburst or burning fall (FX.wreck_*)
			if ai.has_method("setup_loadout") and not messer: ai.setup_loadout(0 if Replay.mode == "play" else _gus_loadout()) # GUS-W1
		var lateral := (float(i) - float(_enemy_total() - 1) * 0.5) * 700.0
		var spawn_dist := 2200.0 if focus_free else 5500.0
		var pos: Vector3 = player.global_position + player.right()*lateral + Vector3.UP*(40.0*i) + player.forward()*spawn_dist
		# 12-11 user: each wave appears as one group from a random direction, not in front of the Xi's view
		# (the formation keeps its spacing; smokes keep the fixed layout)
		if (not focus_free or use_board) and not " ".join(OS.get_cmdline_user_args()).contains("-smoke"):
			if i == 0: _wave_dir = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) + Vector3.UP * randf_range(-0.05, 0.05)
			var side := _wave_dir.cross(Vector3.UP).normalized()
			pos = player.global_position + _wave_dir * spawn_dist + side * lateral + Vector3.UP * (40.0 * i)
			# 12-12 user: Gustavs ride a flight pedal in from high above, random distance / height per wave.
			# Spawning at the Xi's height put them under BanditAI.CRITICAL_ALTITUDE (700 m) when the Xi flew low:
			# endless emergency pull-up at throttle 0.35, sinking, never firing.
			if upgraded:
				if i == 0: _wave_drop = Vector2(randf_range(3500.0, 6000.0), randf_range(1200.0, 2200.0))
				var flat := Vector3(_wave_dir.x, 0.0, _wave_dir.z).normalized()
				pos = player.global_position + flat * _wave_drop.x + side * lateral
				pos.y = maxf(player.global_position.y + _wave_drop.y, 2400.0) + 40.0 * i
		if launch_settings.map == MapDef.Id.COLONY_RUINS:
			var base_foe: Vector3 = world.spawn_point_foe(player.global_position, 85.0, world.match_spawn_radius())
			var col_offset := float(i) - float(_enemy_total() - 1) * 0.5
			var row_depth := float(i % 2) * 260.0
			pos = base_foe + Vector3(clampf(col_offset * 32.0, -110.0, 110.0), (float(i % 3) - 1.0) * 35.0, -row_depth)
		elif launch_settings.map != MapDef.Id.PACIFIC:
			pos = world.spawn_point_foe(player.global_position, rad_to_deg(atan2(pos.z,pos.x)), Vector2(pos.x,pos.z).length())
		ai.global_position = pos
		ai.look_at(player.global_position, Vector3.UP)
		ai.fm.speed = SuitProfile.spawn_speed()
		if simulation_mode and enemy_speed_mult < 1.0:
			ai.fm.speed = minf(ai.fm.speed * enemy_speed_mult, ai.fm.max_speed)
		ai.fm.throttle = 0.78
		ai.fm.align_velocity(ai.forward())
		if use_board:
			var policy := _pedal_policy()
			if policy=="PAIR" and i%2==1:
				var shared=enemy_nodes[i-1].pedal_owner()
				if is_instance_valid(shared) and shared.has_method("passenger"):
					_retain_board_scene(shared.kind, FlightPedal.Vis.BOTH)
					shared.passenger(ai)
			elif policy!="OFF":
				var board = _wave_assets.take_board(i - _slot_base)
				if board == null: board = preload("res://scripts/testbed/gustav_support_pedal.gd").new()
				var single:bool=policy=="SOLO" or i+1==int(group.count) # Gustav group spawns first, so i is its group index
				_retain_board_scene(FlightPedal.Kind.GUSTAV_SINGLE if single else FlightPedal.Kind.KILCE, FlightPedal.Vis.SLOT0_ONLY if single else FlightPedal.Vis.BOTH)
				board.platform_paint = _platform_paint
				board.launch(self,ai,single)
				support_boards.append(board)
		var lk := LockOnSystem.new()
		lk.name = "%sLockOn" % ai.name
		lk.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(lk)
		lk.setup(ai)
		Game.register_lock(ai, lk)
		ai.lock = lk
		ai.gun_fired.connect(func(): enemy_shots += 1; _on_enemy_attack(ai))
		ai.beam_fired.connect(func(): enemy_shots += 1; _on_enemy_attack(ai))
		ai.damaged.connect(func(amount, source, _dmg_type): _on_enemy_damaged(ai, amount, source, false))
		ai.ifield_hit.connect(func(absorbed, source, _dmg_type): _on_enemy_damaged(ai, absorbed, source, true))
		ai.destroyed.connect(_count_kill)
		if i < enemy_nodes.size(): enemy_nodes[i] = ai # story_respawn: same slot, so recordings keep their order
		else: enemy_nodes.append(ai)
		enemy_locks.append(lk)

## 12-19: replay slots after the player - Gustav-type enemies, then the player-stack enemies (Penelope / Xi / Arizeus).
## Waves spawn Gustav first, so the order matches between recording and playback.
func replay_units() -> Array:
	var out: Array = []
	out.append_array(enemy_nodes)
	out.append_array(sim_enemies)
	if not allies.is_empty():
		while out.size() < _enemy_total(): out.append(null) # a wave comes in one by one: allies keep their slots
		out.append_array(allies)
	return out

## Dead but still falling. In replay playback the hull is not simulated - the movie sets the meta from the recording.
func _falling(u) -> bool:
	return is_instance_valid(u) and not u.alive and ((u.has_method("crashing") and u.crashing()) or u.get_meta(&"replay_crashing", false))

func _sim_enemies_alive() -> int:
	return sim_enemies.filter(func(e): return is_instance_valid(e) and e.alive).size()

## 12-18 user: enemy Penelope / Xi = the player's suit (flight, weapons, model) driven by the same auto_pilot as
## the K takeover, on team 1. Same wave placement as the other enemies.
const ENEMY_PENELOPE_HP := 10000.0
const XI_TEST_HP := 10000.0
const SIM_ENEMIES := [SuitProfile.Id.PENELOPE, SuitProfile.Id.XI, SuitProfile.Id.ARIZEUS]
var _sim_models := {} # path -> scene: nobody else keeps the model once the last one is gone (0.7 s from disk again)
var _standby_sims := {} # slot -> suit under construction for the next wave

## One step of one suit per tick, during the countdown to the next wave.
func _prepare_sims() -> void:
	for i in _enemy_total():
		if not _standby_sims.has(i):
			var e = _new_sim(i)
			if e == null: continue
			e.standby = true
			_standby_sims[i] = e
			units.add_child(e)
			return
		if not _standby_sims[i].stage_step(): return

func _drop_standby_sims() -> void:
	for e in _standby_sims.values():
		if is_instance_valid(e): e.free()
	_standby_sims.clear()

## The suit for this slot, in the tree and running: the one prepared ahead, or a new one built on the spot.
func _enter_sim(i: int):
	var e = _standby_sims.get(i)
	_standby_sims.erase(i)
	if e == null:
		e = _new_sim(i)
		units.add_child(e)
	else: e.deploy()
	return e

## A configured suit outside the tree; null when this slot is not flown by the player stack.
func _new_sim(i: int):
	var suit := SuitProfile.by_id(_group_at(i).suit)
	if not simulation_mode or suit.id not in SIM_ENEMIES: return null
	var e = preload("res://scripts/simulation/xi_simulation_player.gd").new()
	e.name = ("EnemyPenelope%d" if suit.id == SuitProfile.Id.PENELOPE else ("EnemyArizeus%d" if suit.id == SuitProfile.Id.ARIZEUS else "EnemyXi%d")) % i
	var arizeus := suit.id == SuitProfile.Id.ARIZEUS
	if arizeus:
		suit = _arizeus_profile(e, suit)
	e.profile = suit
	if suit.id == SuitProfile.Id.PENELOPE and not arizeus: e.profile.model_path = preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL
	e.team = 1
	e.is_player = false
	e.ai_enemy = true
	e.display_name = suit.display_name
	e.projectile_container = projectiles
	e.use_rig_nav_lights = false
	e.require_window_focus = false
	e.difficulty = _difficulty() # aim lag / wobble
	e.wreck_show = true # same airburst / burning fall as the other Simulation enemies
	if suit.id == SuitProfile.Id.PENELOPE: # 12-18 user: never explodes, always falls smoking to the ground / sea
		e.wreck_show = false
		e.crash_fall = true
		e.crash_quiet = true
	var path: String = preload("res://scripts/flight/low_texture_models.gd").resolve_model(e.profile.model_path)
	if not _sim_models.has(path) and ResourceLoader.exists(path): _sim_models[path] = load(path)
	return e

func _spawn_sim_enemy(i: int) -> void:
	var e = _enter_sim(i)
	var suit: SuitProfile = e.profile
	if suit.id in [SuitProfile.Id.PENELOPE, SuitProfile.Id.XI]: # 12-18 user: 10000 hull
		e.max_hp = ENEMY_PENELOPE_HP if suit.id == SuitProfile.Id.PENELOPE else XI_TEST_HP
		e.hp = e.max_hp
	var lateral := (float(i) - float(_enemy_total() - 1) * 0.5) * 700.0
	var spawn_dist := 2200.0 if focus_free else 5500.0
	var pos: Vector3 = player.global_position + player.right() * lateral + Vector3.UP * (40.0 * i) + player.forward() * spawn_dist
	if not focus_free and not " ".join(OS.get_cmdline_user_args()).contains("-smoke"):
		if i == 0: _wave_dir = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) + Vector3.UP * randf_range(-0.05, 0.05)
		pos = player.global_position + _wave_dir * spawn_dist + _wave_dir.cross(Vector3.UP).normalized() * lateral + Vector3.UP * (40.0 * i)
	if launch_settings.map != MapDef.Id.PACIFIC:
		pos = world.spawn_point_foe(player.global_position, rad_to_deg(atan2(pos.z, pos.x)), Vector2(pos.x, pos.z).length())
	e.global_position = pos
	e.look_at(player.global_position, Vector3.UP)
	e.initialize_simulation()
	e.controls_enabled = true
	var lk := LockOnSystem.new()
	lk.name = "%sLockOn" % e.name
	lk.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(lk)
	lk.setup(e)
	Game.register_lock(e, lk)
	e.setup_refs(lk, null)
	e.auto_pilot = preload("res://scripts/testbed/auto_pilot.gd").new()
	e.gun_fired.connect(func(): enemy_shots += 1; _on_enemy_attack(e))
	e.beam_fired.connect(func(): enemy_shots += 1; _on_enemy_attack(e))
	e.damaged.connect(func(amount, source, _dmg_type): _on_enemy_damaged(e, amount, source, false))
	e.ifield_hit.connect(func(absorbed, source, _dmg_type): _on_enemy_damaged(e, absorbed, source, true))
	e.destroyed.connect(_count_kill)
	sim_enemies.append(e)
	enemy_locks.append(lk)

func _on_player_hit_fx(source: Node3D, damage_type: int) -> void:
	if damage_type != Damage.Type.BEAM or not is_instance_valid(source) or not is_instance_valid(player) or projectiles == null: return
	if is_instance_of(source,preload("res://scripts/ai/gustav_test_ai.gd")):
		var dir: Vector3 = (source.global_position - player.global_position).normalized()
		var at: Vector3 = player.global_position + dir * (player.hull_radius() if player.has_method("hull_radius") else 6.0)
		var normal := dir
		# 12-09 user: armor-surface burst at the real hull hit point (ray source -> player), approximation as fallback.
		var q := PhysicsRayQueryParameters3D.create(source.global_position, player.global_position)
		if source is CollisionObject3D: q.exclude = [(source as CollisionObject3D).get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.get("collider") == player:
			at = hit["position"]
			normal = hit["normal"]
		FX.armor_hit(projectiles, at, normal)

func _on_enemy_damaged(victim: FlightBody, amount: float, source: Node3D, ifield: bool) -> void:
	if source != player or not is_instance_valid(hud) or not is_instance_valid(victim): return
	var dmg := roundi(amount)
	if dmg <= 0: return
	total_damage_dealt += amount
	if ifield:
		hud.notify.push("hit_enemy", hud.notify.Kind.INFO, "HIT (I-FIELD) — %s" % victim.display_name, "I-Field 吸收 %d 伤害" % dmg, 1.6)
	elif not victim.alive:
		hud.notify.push("hit_enemy", hud.notify.Kind.INFO, "TARGET DESTROYED — %s" % victim.display_name, "最终伤害 %d，目标击毁" % dmg, 2.2)
	else:
		hud.notify.push("hit_enemy", hud.notify.Kind.INFO, "HIT — %s" % victim.display_name, "造成 %d 伤害（剩余 AP %d%%）" % [dmg, roundi(victim.hp_ratio() * 100.0)], 1.8)

func _on_enemy_attack(attacker: Node3D) -> void:
	if not is_instance_valid(player) or not player.alive: return
	_enemy_attack_alarm_left = ALARM_ATTACK_HOLD_S
	if _alarm_tone_cd <= 0.0:
		_alarm_tone_cd = ALARM_TONE_COOLDOWN_S
		Settings.set_alarm_threat(true)
		Audio.play_voice("voice_over_g")
		if is_instance_valid(hud):
			var who: String = attacker.display_name if is_instance_valid(attacker) and attacker.get("display_name") != null else "敌机"
			hud.notify.push("enemy_attack", hud.notify.Kind.HIT, "WARNING: UNDER ATTACK", "%s 正在攻击" % who, ALARM_ATTACK_HOLD_S)

func _tick_alarm_sensors(delta: float) -> void:
	_enemy_attack_alarm_left = maxf(_enemy_attack_alarm_left - delta, 0.0)
	_alarm_tone_cd = maxf(_alarm_tone_cd - delta, 0.0)
	_enemy_approaching_active = false
	if not is_instance_valid(player) or not player.alive:
		_approach_timers.clear()
		_approach_notified.clear()
		return
	var p_pos: Vector3 = player.global_position
	var p_vel: Vector3 = player.dynamics.linear_velocity if simulation_mode and player.get("dynamics") != null else player.fm.velocity
	var seen := {}
	var new_approacher: Node3D = null
	var new_approacher_dist := INF
	for unit in Game.units:
		if not is_instance_valid(unit) or unit == player or not unit.alive or unit.team == player.team: continue
		var id := unit.get_instance_id()
		seen[id] = true
		var to_player: Vector3 = p_pos - unit.global_position
		var dist := to_player.length()
		var u_vel: Vector3 = unit.fm.velocity if unit.get("fm") != null else Vector3.ZERO
		var closing: float = (u_vel - p_vel).dot(to_player / maxf(dist, 0.001))
		if dist < alarm_range and closing > ALARM_CLOSING_MIN:
			var t: float = float(_approach_timers.get(id, 0.0)) + delta
			_approach_timers[id] = t
			if t >= ALARM_APPROACH_HOLD_S:
				_enemy_approaching_active = true
				if not _approach_notified.has(id):
					_approach_notified[id] = true
					if dist < new_approacher_dist:
						new_approacher_dist = dist
						new_approacher = unit
		else:
			_approach_timers[id] = 0.0
	for id in _approach_timers.keys():
		if not seen.has(id): _approach_timers.erase(id)
	for id in _approach_notified.keys():
		if not seen.has(id): _approach_notified.erase(id)
	if is_instance_valid(new_approacher):
		Settings.set_alarm_threat(true)
		Audio.play_self("alarm_lock", -3.0)
		if is_instance_valid(hud):
			var d_str: String = "%.1f km" % (new_approacher_dist / 1000.0) if new_approacher_dist >= 1000.0 else "%d m" % roundi(new_approacher_dist)
			hud.notify.push("enemy_approach", hud.notify.Kind.HIT, "WARNING: ENEMY APPROACHING", "%s 正在接近（%s）" % [new_approacher.display_name, d_str], 2.0)

## Real threat: enemy persistently approaching inside alarm_range, enemy attacking, or an incoming missile.
func alarm_threat_active() -> bool:
	if not is_instance_valid(player) or not player.alive: return false
	if not player.incoming_missiles().is_empty(): return true
	if _enemy_attack_alarm_left > 0.0: return true
	if _enemy_approaching_active: return true
	return false

## GUS-W1: --gus-loadout=rifle|bazooka|both forces a loadout, otherwise random per Gustav.
var forced_gus_loadout := -1
func _gus_loadout() -> int:
	if forced_gus_loadout >= 0: return forced_gus_loadout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--gus-loadout="): return maxi(0, ["rifle", "bazooka", "both"].find(a.get_slice("=", 1)))
	return randi() % 3

func _clear_enemies() -> void:
	if is_instance_valid(gustav_team): gustav_team.free()
	gustav_team=null
	wave_epoch+=1
	for board in support_boards:
		if is_instance_valid(board):
			board.set_process(false)
			board.set_physics_process(false)
			board.hull.retire()
			board.visible=false
			if board.get_parent()!=units: board.reparent(units)
			board.queue_free()
	support_boards.clear()
	if projectiles != null: # N / F7: enemy rounds go with their shooters
		for p in projectiles.get_children():
			var owner_unit = p.get("shooter")
			if is_instance_valid(owner_unit) and ((owner_unit is BanditAI and owner_unit in enemy_nodes) or owner_unit in sim_enemies): p.free()
	for e in sim_enemies:
		if is_instance_valid(e):
			Game.forget_locks_of(e)
			if _changing_wave and not e.alive: continue # still falling: it frees itself after the impact
			e.free()
	sim_enemies.clear()
	if not _changing_wave:
		_drop_standby_sims()
		for u in allies:
			if is_instance_valid(u):
				Game.forget_locks_of(u)
				u.free()
		allies.clear()
	for ai in enemy_nodes:
		if is_instance_valid(ai):
			Game.forget_locks_of(ai)
			if _changing_wave and not ai.alive and ai.get_parent() == units:
				units.remove_child(ai)
				_retired_wrecks.push_front(ai)
			else:
				ai.free()
	var kept: Array = []
	for lk in enemy_locks:
		if not is_instance_valid(lk): continue
		if allies.any(func(u): return is_instance_valid(u) and u.lock == lk): kept.append(lk)
		else: lk.free()
	enemy_nodes.clear()
	enemy_locks.assign(kept)
	var wfx := projectiles.get_node_or_null("WreckFx") if projectiles != null else null
	if wfx != null and not _changing_wave: wfx.free() # wreck show: no fire / smoke / pending airburst survives N or F7

# Wall-clock sampling includes rendering stalls that simulation delta can hide.
# Keep this in the existing game log, without drawing another HUD layer.
var _frame_last_us := 0
var _frame_total_us := 0
var _frame_count := 0
var _frame_peak_us := 0
var _frame_over_33 := 0

func _sample_frame_time() -> void:
	if get_tree().paused or resetting or scoreboard_open or not get_window().has_focus():
		_frame_last_us = 0
		return
	var now := Time.get_ticks_usec()
	var elapsed := now - _frame_last_us
	var first := _frame_last_us == 0
	_frame_last_us = now
	if first: return
	_frame_total_us += elapsed
	_frame_count += 1
	_frame_peak_us = maxi(_frame_peak_us,elapsed)
	if elapsed > 33333: _frame_over_33 += 1
	if _frame_total_us < 5000000: return
	print("SIM_PERF fps=%.1f peak_ms=%.1f over33=%d frames=%d wave=%d screen=%s replay=%s" % [
		_frame_count*1000000.0/_frame_total_us, _frame_peak_us*0.001, _frame_over_33,
		_frame_count, wave_number, get_window().size, Replay.mode])
	_frame_total_us = 0
	_frame_count = 0
	_frame_peak_us = 0
	_frame_over_33 = 0

# Wall-clock render rate, independent of simulation slow motion and replay speed.
func _update_fps() -> void:
	if not is_instance_valid(_fps_label): return
	var now := Time.get_ticks_usec()
	if _fps_start_us == 0:
		_fps_start_us = now
		return
	_fps_frames += 1
	var elapsed := now - _fps_start_us
	if elapsed < 500000: return
	_fps_label.text = "%.1f FPS" % (_fps_frames * 1000000.0 / elapsed)
	_fps_start_us = now
	_fps_frames = 0

func _process(delta: float) -> void:
	_update_fps()
	if simulation_mode and not focus_free: _sample_frame_time()
	if is_instance_valid(_pilot_status):
		_pilot_status.visible = is_instance_valid(player) and player.alive and player.auto_pilot != null and not get_tree().paused
		if _pilot_status.visible: _pilot_status.text = "AI 接管  ·  %s     [K] 手动" % player.auto_pilot.state
	if pause_menu_open(): return
	if not _retired_wrecks.is_empty() and (not enemies_enabled or enemy_nodes.size() + sim_enemies.size() >= _enemy_total()):
		_release_wreck_slice()
	if not is_instance_valid(player): return
	if Replay.mode != "play" and not get_tree().paused:
		_session_elapsed += delta
		_tick_alarm_sensors(delta)
		_tick_wave_respawn(delta)
	Settings.set_alarm_threat(alarm_threat_active())
	if not get_tree().paused:
		if not replay_free and Input.is_action_just_pressed("toggle_fpv"): Settings.toggle_first_person()
		if not replay_free and Settings.first_person and Input.is_action_just_pressed("cycle_dash_screen"): Settings.cycle_dash_screen()
	chase.first_person = Settings.first_person
	chase.roll_blend = Settings.cam_roll_blend()
	chase.shake_scale = Settings.cam_shake_scale()
	chase.motion_scale = Settings.cam_motion_scale()
	chase.boost_amount = player.boost_intensity
	_sync_player_visibility()
	var rear_view := Input.is_action_pressed("look_back")
	if simulation_mode:
		# Simulation reserves V for the lens. Keep gamepad and remapped rear-view inputs.
		var sim_input = player.input_adapter
		if sim_input.is_down("toggle_magnifier") or Input.is_physical_key_pressed(KEY_V):
			rear_view = false
		rear_view = rear_view or sim_input.is_down("rear_view")
	chase.set_look_back(rear_view)
	if simulation_mode:
		var adapter = player.input_adapter
		var can_capture: bool = Replay.mode != "play" and adapter.mouse_flight and player.controls_enabled and not get_tree().paused and get_window().has_focus() and Settings.can_capture_mouse()
		# Automated runs never capture: capturing warps the OS cursor and the jump arrives as a real
		# mouse-motion event that steers the hull (this was the V2-B-r1 window-only failure).
		if not can_capture and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE and Replay.mode != "play": # playback: replay.gd owns the cursor
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif can_capture and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var in_xi_cabin:bool=simulation_mode and preload("res://scripts/ui/cinema_route.gd").film(player) and chase.first_person
	if not _manual_help:
		banner.visible = not in_xi_cabin or get_tree().paused or scoreboard_open or not player.alive or Game.phase != Game.Phase.FIGHT
	if not banner.visible: return
	var telemetry := ""
	var status := ""
	var caption := "经典 | F6 切到模拟 | XI / 太平洋夜间 | F1 驾驶舱/外视角 | F7 重置 | F8 截图 | F9 双屏 | F10 退出\nW/S 俯仰 · A/D 滚转 · Q/E 偏航 · Shift 加速 · Ctrl 悬停 · 左键 步枪 · R 换弹 · Z 变形\nEsc 暂停菜单 | M 仪表页 | 按住中键 转头 | 局部损伤：不可用"
	if simulation_mode:
		var adapter = player.input_adapter
		caption = ("模拟操控 V0.2 | F6 切到经典 | F7 重置 | F1 视角 | F8 截图 | F9 双屏 | F12/End 结束计分 | F10 退出\n\n" +
			"W/S/A/D/Q/E 推进（%s）· Space+A/D 滚转 · 鼠标 = 目标姿态 · Z 巡航形态 %s\n\n" +
			"Shift 加大推力 · Ctrl 制动 · X 干扰弹 · 1 霰弹 · 4 拦截弹 · F4 鼠标飞行 %s · 按住中键 转头 · F2 舱内显示机身 · F3 散布圈 · F11 舱内中控\n\n" +
			"左键 步枪（滚轮切模式：%s）· 1 拦截优先模式（Tab 切换来袭弹）· 2 防空弹· 3 光束军刀（再按连击）· F 导弹（Space+F 单发/连发）") % ["俯冲增速，爬升减速" if player.map_has_atmosphere() else "太空惯性滑行", "开" if adapter.cruise else "关", "开" if adapter.mouse_flight else "关", player.combat.MODE_NAMES[player.combat.mode]]
		telemetry = "Tab 切目标 · 后侧键 举盾 · 右键 瞄准 · 前侧键 按住火神炮· F5 瞄准 %s · C 火控锁定 %s · R 换弹 | %.1f m/s / %.2f rad/s" % [["混合","独立","完全跟随"][adapter.aim_mode], "开" if adapter.automatic_fire_control else "关", player.dynamics.linear_velocity.length(), player.dynamics.angular_velocity.length()]
	if enemies_enabled:
		var alive_count := _sim_enemies_alive()
		for ai in enemy_nodes:
			if is_instance_valid(ai) and ai.alive: alive_count += 1
		status += "\n敌机 %s | 存活 %d | 已击毁 %d | N 重生 | 敌方射击 %d | 命中 Xi %d（%s）" % [enemy_label, alive_count, total_kills, enemy_shots, player_hits, "Xi 无敌" if player.invincible else "Xi %d/%d" % [roundi(player.hp), roundi(player.max_hp)]]
	if _grunt_player():
		telemetry = ""
		caption = player.player_status()
		status = "\n敌机 %s | 击毁 %d | 命中玩家 %d" % [enemy_label,total_kills,player_hits]
	if simulation_mode:
		caption += " · V 放大镜 · 按住 J 回头看"
		if _xi_salvo_pose() != null:
			caption += " · Y 保持齐射姿势"
	if is_instance_valid(immersive_env): caption += " · L 任务摘要"
	status += "\n环境：" + MapDef.by_id(launch_settings.map).name_cn
	if get_tree().paused: status +="\n已暂停 — Esc 继续 / F7 重置 / F10 退出"
	elif not player.alive: status += "\n机体被击毁 — F7 重置"
	caption = "版本 %s | 引号键 提示开关 | O 录制/停止 | " % build_id + caption
	_update_banner(caption, telemetry, status.trim_prefix("\n"))


# Shape the fixed key bindings, changing numbers and match status separately.
# Let the original font and line spacing determine both child positions.
var _banner_speed: Label
var _banner_status: Label

func _new_banner_line() -> Label:
	var line := Label.new()
	line.add_theme_font_size_override("font_size", 15)
	line.add_theme_color_override("font_shadow_color", Color.BLACK)
	line.add_theme_constant_override("shadow_offset_x", 2)
	line.add_theme_constant_override("shadow_offset_y", 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line

func _update_banner(caption: String, telemetry: String, status: String) -> void:
	if _banner_speed == null:
		_banner_speed = _new_banner_line()
		_banner_status = _new_banner_line()
		banner.add_child(_banner_speed)
		banner.add_child(_banner_status)
	if banner.text != caption or _banner_speed.text != telemetry:
		if banner.text != caption: banner.text = caption
		if _banner_speed.text != telemetry: _banner_speed.text = telemetry
		var gap := banner.get_theme_constant("line_spacing")
		var y := banner.get_minimum_size().y + gap
		if not telemetry.is_empty():
			_banner_speed.position.y = y + banner.get_line_height() + gap
			y = _banner_speed.position.y + _banner_speed.get_minimum_size().y + gap
		_banner_status.position.y = y
	if _banner_status.text != status: _banner_status.text = status


func _sync_player_visibility() -> void:
	var exterior := replay_free or not Settings.first_person
	player.set_model_visible(player.alive and (exterior or (simulation_mode and player.input_adapter.cockpit_show_body)))

func _sync_cel_post() -> void:
	if not Settings.cel_shading:
		if is_instance_valid(_cel_post): _cel_post.hide()
		return
	# Both cameras share the 3D world. Keep one post pass on the active camera.
	var camera := get_viewport().get_camera_3d()
	if camera == null: camera = chase
	if not is_instance_valid(_cel_post):
		var plane := QuadMesh.new()
		plane.size = Vector2(2, 2)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/cel_post.gdshader")
		mat.render_priority = -128 # under every beam, flame and cloud: see the shader
		_cel_post = MeshInstance3D.new()
		_cel_post.name = "CelPost"
		_cel_post.mesh = plane
		_cel_post.material_override = mat
		_cel_post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cel_post.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_cel_post.extra_cull_margin = 10000.0
		_cel_post.position = Vector3.FORWARD
		camera.add_child(_cel_post)
	elif _cel_post.get_parent() != camera:
		_cel_post.reparent(camera, false)
	_cel_post.show()

func set_replay_free(enabled: bool) -> void:
	replay_free = enabled
	_sync_cel_post()
	# Keep the chase rig stepping for a seamless return. Remove the two gameplay
	# layers only; Esc and the scoreboard retain their independent layer.
	chase.set_head_look_active(false)
	chase.set_process_input(not enabled)
	hud.visible = not enabled
	hud.get_parent().visible = not enabled
	weapon_overlay.get_parent().visible = not enabled
	if is_instance_valid(player):
		player.set_replay_observer(enabled)
		_sync_player_visibility()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _pilot_available() -> bool:
	return not resetting and not scoreboard_open and Replay.mode != "play" and is_instance_valid(player) and player.alive and player.controls_enabled

func _set_pilot(enabled: bool) -> void:
	if not _pilot_available() or enabled == (player.auto_pilot != null): return
	if simulation_mode:
		player.clear_simulation_input()
		if not enabled and player.command != null:
			player.input_adapter.cruise = player.command.cruise
		player.dynamics.target_attitude = player.dynamics.attitude
		if _grunt_player():
			player.deck_edge = false
			player.deck_launch = false
			player.deck_trigger = false
			if enabled and gustav_prop:
				gustav_prop = false
				player.show_prop(false)
	chase.set_head_look_active(false)
	player.auto_pilot = preload("res://scripts/testbed/auto_pilot.gd").new() if enabled else null
	player.notice.emit("AI 已接管 · K 恢复手动" if enabled else "已恢复手动驾驶", 1.8)

func pause_menu_open() -> bool:
	return is_instance_valid(_pause_menu) and _pause_menu.visible

func _set_pause_menu(open: bool) -> void:
	if resetting or not is_instance_valid(_pause_menu): return
	get_tree().paused = open
	chase.set_head_look_active(false)
	if simulation_mode and is_instance_valid(player): player.clear_simulation_input()
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if is_instance_valid(immersive_env): _pause_menu.set_mission(immersive_env.story.title, immersive_env.task_text() if immersive_env.task_text() != "" else "任务已结束", immersive_env.story.briefing)
		_pause_menu.open(is_instance_valid(player) and player.auto_pilot != null, _pilot_available())
	else:
		_pause_menu.hide()

func _xi_salvo_pose() -> MissileSalvoModifier:
	if not simulation_mode or Replay.mode == "play" or not is_instance_valid(player): return null
	if player.profile.id not in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL]: return null
	return player.get("salvo_pose") as MissileSalvoModifier

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	if pause_menu_open() and event.physical_keycode not in [KEY_ESCAPE, KEY_F7, KEY_F10, KEY_F12, KEY_END]:
		return
	match event.physical_keycode:
		KEY_L: # immersive: mission card on / off
			if is_instance_valid(immersive_env) and not get_tree().paused: immersive_env.overlay.toggle_card()
		KEY_Y:
			var pose := _xi_salvo_pose()
			if pose == null or resetting or get_tree().paused or not player.alive: return
			pose.hold_pose = not pose.hold_pose
			player.notice.emit("齐射姿势保持中 · Y 收回" if pose.hold_pose else "已解除齐射姿势保持", 1.8)
			get_viewport().set_input_as_handled()
		KEY_K:
			if _pilot_available() and not get_tree().paused:
				_set_pilot(player.auto_pilot == null)
				get_viewport().set_input_as_handled()
		KEY_O:
			if Replay.mode != "play" and is_instance_valid(Replay.current):
				Replay.current.toggle_recording()
				get_viewport().set_input_as_handled()
		KEY_APOSTROPHE, KEY_QUOTEDBL:
			if not is_instance_valid(player): return
			_manual_help = true
			banner.visible = not banner.visible
			weapon_overlay.show_status_text = banner.visible
			weapon_overlay.queue_redraw()
			get_viewport().set_input_as_handled()
		KEY_B:
			if Replay.mode == "play": return
			if _gustav_player() and not resetting and not get_tree().paused and player.auto_pilot == null:
				gustav_prop=not gustav_prop
				player.show_prop(gustav_prop)
				get_viewport().set_input_as_handled()
		KEY_F6:
			if _arizeus_player():
				player.notice.emit("阿利宙斯测试仅支持模拟驾驶", 2.0)
				get_viewport().set_input_as_handled()
				return
			if _grunt_player():
				player.notice.emit("量产机入口使用模拟驾驶；经典对照请使用原入口",2.0)
				get_viewport().set_input_as_handled()
				return
			if Replay.mode != "":
				# 12-11: F6 swaps in the Classic controller, which reads the keyboard directly and is not recorded.
				if is_instance_valid(hud): hud.notify.push("replay_f6", hud.notify.Kind.INFO, "录制/回放中", "录制或回放期间不能用 F6 切换到经典模式", 2.5)
				get_viewport().set_input_as_handled()
				return
			if not resetting:
				if simulation_mode: player.clear_simulation_input()
				simulation_mode = not simulation_mode
				_reset()
			get_viewport().set_input_as_handled()
		KEY_F7:
			if Replay.mode == "play":
				Replay.current.request_restart()
				get_viewport().set_input_as_handled()
				return
			if not resetting: _reset()
			get_viewport().set_input_as_handled()
		KEY_N: # Gustav owns N for its platform; original routes keep enemy respawn.
			if _grunt_player():
				if Replay.mode != "play" and not resetting and not get_tree().paused:
					player.pedal_action()
				get_viewport().set_input_as_handled()
				return
			if Replay.mode != "play" and enemies_enabled and not resetting and not get_tree().paused:
				_spawn_enemies()
		KEY_F12, KEY_END:
			if not resetting:
				_toggle_scoreboard(not scoreboard_open)
			get_viewport().set_input_as_handled()
		KEY_F10:
			get_tree().quit()
		KEY_F8:
			_shot("manual_%d" % Time.get_ticks_msec())
		KEY_ESCAPE:
			if scoreboard_open:
				_toggle_scoreboard(false)
			else:
				_set_pause_menu(not pause_menu_open())
			get_viewport().set_input_as_handled()

func _reset() -> void:
	resetting = true
	if is_instance_valid(_defeat_page): _defeat_page.hide()
	_wave_assets.clear()
	_wave_assets = preload("res://scripts/testbed/gustav_wave_assets.gd").new()
	_toggle_scoreboard(false)
	wave_number = 1
	waves_cleared = 0
	total_kills = 0
	ally_kills = 0
	total_damage_dealt = 0.0
	_session_elapsed = 0.0
	_wave_respawn_left = -1.0
	enemy_shots = 0
	player_hits = 0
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
	if enemies_enabled: Game.match_mode = Game.MatchMode.ENDLESS
	Game.active_suit = _player_suit()
	Game.active_map = MapDef.by_id(launch_settings.map)
	Game.active_time_of_day = Game.active_map.time_of_day
	Game.active_difficulty = Difficulty.make(Difficulty.Level.EASY)
	_spawn_player()
	await _frames(2)
	resetting = false
	print("XI_TESTBED_RESET")

func _tick_wave_respawn(delta: float) -> void:
	if story_driven or not enemies_enabled or _enemy_total() <= 0 or focus_free or scoreboard_open or resetting:
		return
	var alive_count := _sim_enemies_alive()
	for ai in enemy_nodes:
		if is_instance_valid(ai) and ai.alive: alive_count += 1
	for u in replay_units(): # 12-19 user: the countdown waits until every falling wreck has blown up / hit the sea
		if _falling(u): alive_count += 1
	for board in support_boards:
		if is_instance_valid(board) and board.alive and not board.is_queued_for_deletion(): alive_count += 1
	if alive_count > 0:
		_wave_respawn_left = -1.0
		return
	if _wave_respawn_left < 0.0:
		waves_cleared += 1
		if launch_settings.get("normal_mode", false) and is_instance_valid(player) and player.alive and player.has_method("rearm"):
			player.rearm() # 12-18 user: normal mode, ammo and hull back to full when a wave is cleared
		_wave_respawn_left = WAVE_RESPAWN_DELAY_S
		if is_instance_valid(hud):
			hud.notify.push("wave_clear", hud.notify.Kind.INFO, "WAVE %d CLEARED" % wave_number, "本批敌人已全部消灭，新的敌人即将接近…", WAVE_RESPAWN_DELAY_S)
		return
	_wave_assets.prepare(self, int(_groups[0].count) if not _groups.is_empty() and _groups[0].suit == SuitProfile.Id.GUSTAV00 else 0, _pedal_policy())
	_prepare_sims()
	_wave_respawn_left -= delta
	if _wave_respawn_left <= 0.0:
		_wave_respawn_left = -1.0
		wave_number += 1
		if Replay.mode == "record" and is_instance_valid(Replay.current): Replay.current.split_segment(wave_number)
		_spawn_wave_staggered()
		Audio.play_self("ui_confirm", -4.0)
		if is_instance_valid(hud):
			hud.notify.push("wave_new", hud.notify.Kind.HIT, "NEW ENEMIES DETECTED", "新的敌人出现了！（第 %d 波 · %s）" % [wave_number, enemy_label], 3.0)

func _build_scoreboard(layer: CanvasLayer) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.07, 0.78)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.visible = false
	bg.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(bg)
	_scoreboard_root = bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.14, 0.96)
	sb.border_color = Color(0.45, 0.62, 0.92, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "战斗测试结算 / SCOREBOARD"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0))
	vbox.add_child(title)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_scoreboard_body = Label.new()
	_scoreboard_body.add_theme_font_size_override("font_size", 18)
	_scoreboard_body.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	vbox.add_child(_scoreboard_body)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(btn_row)

	var btn_resume := Button.new()
	btn_resume.text = "继续战斗 (Esc / F12)"
	btn_resume.custom_minimum_size = Vector2(165, 40)
	btn_resume.pressed.connect(func(): _toggle_scoreboard(false))
	btn_row.add_child(btn_resume)

	var btn_restart := Button.new()
	btn_restart.text = "从头回放 (F7)" if Replay.mode == "play" else "再来一局 (F7)"
	btn_restart.custom_minimum_size = Vector2(140, 40)
	btn_restart.pressed.connect(func():
		if resetting: return
		if Replay.mode == "play": Replay.current.request_restart()
		else:

			_reset())
	btn_row.add_child(btn_restart)

	var btn_quit := Button.new()
	btn_quit.text = "退出游戏 (F10)"
	btn_quit.custom_minimum_size = Vector2(140, 40)
	btn_quit.pressed.connect(func(): get_tree().quit())
	btn_row.add_child(btn_quit)

func _toggle_scoreboard(open: bool) -> void:
	if pause_menu_open(): _pause_menu.hide()
	scoreboard_open = open
	if _scoreboard_root == null: return
	_scoreboard_root.visible = open
	if open:
		get_tree().paused = true
		chase.set_head_look_active(false)
		if simulation_mode and is_instance_valid(player): player.clear_simulation_input()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var mins := int(_session_elapsed) / 60
		var secs := int(_session_elapsed) % 60
		var msl_fired: int = player.missiles_launched if (is_instance_valid(player) and player.get("missiles_launched") != null) else Game.missiles_fired
		var map_name := MapDef.by_id(launch_settings.map).name_cn
		_scoreboard_body.text = (
			"作战环境：%s\n" +
			"敌机配置：%s · %s\n" +
			"战斗用时：%02d:%02d\n" +
			"当前波次：第 %d 波（已全灭 %d 波）\n" +
			"击毁敌机：%d 台\n" +
			"累计伤害：%d\n" +
			"武器发射：光束 %d 发  /  导弹 %d 发\n" +
			"敌方射击：%d 次  /  受击 %d 次"
		) % [map_name, enemy_label, _difficulty().name_cn, mins, secs, wave_number, waves_cleared, total_kills, roundi(total_damage_dealt), Game.beam_shots, msl_fired, enemy_shots, player_hits]
	else:
		get_tree().paused = false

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
	chase.set_head_look_active(true) # the chase-camera head-look path that used to capture unconditionally
	var nc_mode := Input.mouse_mode
	chase.set_head_look_active(false)
	_check(Settings.automated and nc_mode == Input.MOUSE_MODE_VISIBLE and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "R-NC: automated run - MMB orbit + head look leave the mouse VISIBLE (mode %d / %d)" % [nc_mode, Input.mouse_mode])
	var manual_args := PackedStringArray(["--simulation", "--enemies"])
	_check(not Settings.is_automated_args(manual_args, manual_args) and Settings.is_automated_args(PackedStringArray(["--no-capture"]), PackedStringArray()) and Settings.is_automated_args(PackedStringArray(["--gustav-probe"]), PackedStringArray()) and Settings.is_automated_args(PackedStringArray(), PackedStringArray(["--script", "res://tests/x.gd"])), "R-NC: manual launcher args capture; --no-capture / *-probe / --script runs do not")
	_check(head_yaw < 0.0 and absf(head_yaw) <= deg_to_rad(30.0) + 0.01 and absf(head_yaw) > deg_to_rad(25.0), "head follows right but stops at 30 deg")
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
	# F11: cruise toe point — the modifier's written Foot.L rotation matches the GLB pose (<1 deg). Table = 12-10 straight-toe GLB (user: toes point down), measured in Godot bone-local space.
	var toe = player._cruise_toe
	_check(toe != null, "F11: CruiseToeModifier attached")
	if toe != null:
		await _render_frames(2)
		var tq: Quaternion = toe.target_of("Foot.L")
		var got: Quaternion = toe.last_written.get("Foot.L", Quaternion.IDENTITY)
		var qdeg := func(a: Quaternion, b: Quaternion) -> float: return rad_to_deg(2.0 * acos(clampf(absf(a.dot(b)), 0.0, 1.0)))
		_check(qdeg.call(got, tq) < 1.0 and qdeg.call(tq, Quaternion(0.0, -0.10745, 0.0, 0.994211)) < 0.5, "F11: cruise Foot.L pose within 1 deg of the GLB pose (%.2f deg, table %.3f deg, glb %s)" % [qdeg.call(got, tq), qdeg.call(tq, Quaternion(0.0, -0.10745, 0.0, 0.994211)), tq])
		await _pose_shots("", 0.0, "f11_cruise_toe_%s", ["B"])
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
		_check_arm_keys("hold (live, runtime layers)", _d2c_keys("hold", 1.0))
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
		await _pose_shots(shot[1], shot[2], "d2b_%s_" + shot[0], ["A", "B"], _d2c_keys(shot[0], shot[2]) if shot[0] != "idle" else {})
	await _key(KEY_Z, true)
	await _key(KEY_Z, false)
	await _frames(90)
	_check(player.cruise_morph < 0.01, "Z leaves cruise form")
	if toe != null:
		await _render_frames(2)
		_check(toe.morph < 0.01 and toe.last_written.is_empty(), "F11: leaving cruise releases the feet (no override; morph %.4f, %d written)" % [toe.morph, toe.last_written.size()])
	await _pose_shots("shield_hold", 1.0, "d2b_%s_hold_normal", ["A"])
	await _shot("v2_cruise_off")
	await _key(KEY_SHIFT, true)
	await _key(KEY_W, true)
	await _frames(60)
	_check(player.cruise_morph < 0.01, "Shift no longer triggers cruise")
	await _key(KEY_W, false)
	await _key(KEY_SHIFT, false)
	_check(player._detect_timer == null or player._detect_timer.is_stopped(), "D3: no periodic xi_detect beep in Simulation")
	# F2: 3P free look swinging the view across 180 deg behind: head yaw turns at <= HEAD_MAX_YAW_RATE.
	Settings.first_person = false
	await _mouse_button(MOUSE_BUTTON_MIDDLE, true)
	chase.orbit = Vector2(deg_to_rad(178.0), 0.0)
	await _frames(90)
	var yaw0: float = player.weapon_pose.head_look.x
	chase.orbit = Vector2(deg_to_rad(-178.0), 0.0)
	var max_step := 0.0
	var prev: float = yaw0
	for i in 90:
		await _frames(1)
		max_step = maxf(max_step, absf(player.weapon_pose.head_look.x - prev))
		prev = player.weapon_pose.head_look.x
	await _mouse_button(MOUSE_BUTTON_MIDDLE, false)
	var limit_step: float = player.weapon_pose.HEAD_MAX_YAW_RATE / 60.0 * 1.05
	_check(absf(yaw0 - prev) > deg_to_rad(50.0) and max_step <= limit_step, "F2: head crosses %.0f -> %.0f deg at <= %.1f deg/frame (max %.1f)" % [rad_to_deg(yaw0), rad_to_deg(prev), rad_to_deg(limit_step), rad_to_deg(max_step)])
	# E6: 3P Y reticle is a depth-tested billboard on the camera->aim ray, beyond the hull; hidden in 1P.
	await _frames(5)
	var yr: Sprite3D = player.y_reticle_3d
	var eye: Vector3 = chase.global_position
	var on_ray: float = (yr.global_position - eye).normalized().dot((player.desired_aim_point - eye).normalized()) if yr else 0.0
	_check(yr != null and yr.visible and not yr.no_depth_test and on_ray > 0.9999 and eye.distance_to(yr.global_position) > eye.distance_to(player.global_position), "E6: 3P Y reticle billboard on the aim ray, behind the hull, depth-tested")
	await _shot("e6_y_reticle_3d")
	# F1: cockpit camera up follows the hull at 90 / 180 deg roll.
	Settings.first_person = true
	for roll in [90.0, 180.0]:
		player.dynamics.attitude = Basis(Vector3.FORWARD, deg_to_rad(roll))
		player.dynamics.target_attitude = player.dynamics.attitude
		player.dynamics.cruise_heading = player.dynamics.attitude
		await _frames(30)
		var up_dot: float = chase.global_basis.y.dot(player.global_basis.y)
		_check(up_dot > 0.98, "F1: cockpit camera up = hull up at %d deg roll (dot %.3f)" % [roll, up_dot])
		if roll == 180.0: await _shot("f1_cockpit_inverted")
	_check(not player.y_reticle_3d.visible, "E6: 3D Y reticle hidden in the cockpit view")
	player.dynamics.attitude = Basis.IDENTITY
	player.dynamics.target_attitude = Basis.IDENTITY
	player.dynamics.cruise_heading = Basis.IDENTITY
	# G1: in-cabin console screens hidden by default, F11 toggles, F9 dual screen always hides.
	await _frames(10)
	var composite: Control = get_tree().root.find_child("XiCabinComposite", true, false)
	_check(composite != null and not composite.visible, "G1: cockpit console screens hidden by default")
	await _key(KEY_F11, true)
	await _key(KEY_F11, false)
	await _frames(3)
	_check(composite != null and composite.visible, "G1: F11 shows the cockpit console screens")
	var cabin = composite.get_parent() if composite else null
	if cabin: cabin.touch_console.active = true # what F9 dual screen sets
	await _frames(3)
	_check(composite != null and not composite.visible, "G1: dual screen keeps them hidden even when F11 is on")
	if cabin: cabin.touch_console.active = false
	await _frames(3)
	await _shot("g1_cockpit_console_on")
	await _key(KEY_F11, true)
	await _key(KEY_F11, false)
	await _frames(3)
	_check(composite != null and not composite.visible, "G1: F11 again hides them")
	await _shot("g1_cockpit_console_off")
	# R7-H: cockpit hull stays hidden, but the shield (+ left forearm) shows while it is up / lowering.
	var parts_ok := true
	for src in player.model_root.find_children("*", "MeshInstance3D", true, false):
		if src.name not in player.COCKPIT_SHIELD_PARTS: continue
		var arr: Array = src.mesh.surface_get_arrays(0)
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var per: int = bones.size() / n
		var la := 0
		for v in range(0, n, 7): # sampled
			var best := 0
			for k in per:
				if wts[v * per + k] > wts[v * per + best]: best = k
			if player._model_skel.get_bone_name(src.skin.get_bind_bone(bones[v * per + best])) == "LowerArm.L" or src.skin.get_bind_name(bones[v * per + best]) == &"LowerArm.L": la += 1
		parts_ok = parts_ok and la >= int(ceil(n / 7.0)) * 0.95
	_check(parts_ok, "R7-H: the cockpit shield parts are skinned to LowerArm.L (shield + forearm plate)")
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, true)
	await _frames(40)
	var cs: Node3D = player.cockpit_shield
	_check(player.shield_up and cs != null and cs.is_visible_in_tree() and cs.get_child_count() == 2 and not player.model_visible(), "R7-H: cockpit + shield up -> only the shield parts show, hull stays hidden")
	await _shot("r7h_cockpit_shield")
	await _mouse_button(MOUSE_BUTTON_XBUTTON1, false)
	for i in 90:
		if not player.model_fsm.current_action().begins_with("shield"): break
		await _frames(1)
	await _frames(2)
	_check(cs != null and not cs.visible, "R7-H: shield lowered -> the cockpit shield parts hide again")
	# R7-H: the guard prompt counts down in Simulation (melee_guard.tick was never called; card froze at 2.0 s).
	player.melee_guard.elapsed = 0.0
	await _frames(30)
	_check(player.melee_guard.elapsed > 0.4, "R7-H: guard prompt timer advances in Simulation (%.2f s after 0.5 s)" % player.melee_guard.elapsed)
	Settings.first_person = false
	await _frames(20)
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
	player.infinite_ammo = false # ammo-count checks below; R9 check at the end turns it back on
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
	# D4: manual vulcan now uses XBUTTON2.
	var rifle_before: int = player.combat.shots.size()
	var mode_before = player.combat.mode
	player.combat.mode = player.combat.Mode.AUTO # 12-18: hold-to-fire check uses the internal repeat mode
	await _mouse_button(MOUSE_BUTTON_XBUTTON2, true)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _frames(40)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _mouse_button(MOUSE_BUTTON_XBUTTON2, false)
	player.combat.mode = mode_before
	_check(guns[0] > 0 and player.combat.shots.size() > rifle_before, "D4: holding front side button fires the vulcan while LMB fires the rifle (guns %d, rifle %d)" % [guns[0], player.combat.shots.size() - rifle_before])
	var guns_after: int = guns[0]
	await _frames(20)
	_check(guns[0] == guns_after, "vulcan stops when side button is released")
	# R6/F14 missiles: F = 12-round full salvo (4 launchers x 3 tubes, 37.5 ms ripple, 1.2 s cooldown),
	# Space+F tap = 1 / hold = stream (knees alternate, empty knee -> forearm), H = rear-skirt funnel pair.
	await _frames(90)
	var tps := Engine.physics_ticks_per_second
	var refused_m := [0]
	player.missile_refused.connect(func(_left): refused_m[0] += 1)
	_check(player.missile_ammo_total() == 84 and player.funnel_count == 84, "R6: 84 missiles (4 launchers x 3 tubes x 7), funnel_count mirrors it (%d)" % player.missile_ammo_total())
	var m0: int = player.missiles_launched
	var beams := [0]
	player.beam_fired.connect(func(): beams[0] += 1)
	var b0: int = beams[0]
	var snd0: int = Audio.missile_plays["missile_self"]
	Audio.missile_history.clear()
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _mouse_button(MOUSE_BUTTON_LEFT, true) # trigger held through the salvo: ignored, not queued
	# Clip time at the first launch (key helpers wait render frames, so wall-clock frame counts drift when windowed).
	var first_t := -1.0
	for i in int(0.5 * tps):
		if player.missiles_launched > m0:
			first_t = player.salvo_pose.t if player.salvo_pose != null else -1.0
			break
		await _frames(1)
	_check(first_t >= 0.24 - 1.0 / tps and first_t < 0.24 + 2.0 / tps, "R6: first round waits for the clip's launch time 0.24 s (first out at clip t %.3f s)" % first_t)
	await _frames(int(0.25 * tps))
	var sp: MissileSalvoModifier = player.salvo_pose
	var arm_err := -1.0
	if sp != null and sp.last_written.has("UpperArm.R") and sp.last_t >= 0.25 and sp.last_t <= 0.9:
		var q: Quaternion = sp.last_written["UpperArm.R"]
		arm_err = rad_to_deg(2.0 * acos(clampf(absf(q.dot(sp.clip_rotation("UpperArm.R", sp.last_t))), 0.0, 1.0)))
	_check(sp != null and arm_err >= 0.0 and arm_err < 0.1, "R6: mid-salvo right arm = clip pose, IK overridden (%.3f deg at t %.2f)" % [arm_err, sp.last_t if sp else -1.0])
	# R7-C: muzzles = bone origin + measured offset. Ground truth = BoneAttachment3D (follows the modifier's
	# output; get_bone_global_pose outside the modification pass would read the un-modified pose).
	var h: float = player.profile.target_height
	var atts := {}
	for bn in ["Shin.L", "Shin.R", "LowerArm.L", "LowerArm.R", "Hand.L"]:
		var att := BoneAttachment3D.new()
		att.bone_name = bn
		player._model_skel.add_child(att)
		atts[bn] = att
	await _frames(2)
	var to_model: Basis = player.model_pivot.global_basis.orthonormalized().inverse()
	var err := {}
	var fwd_ok := true
	var worst := 0.0
	for l in player._launcher_local: # elbows; knees = KneePort (R9 check below)
		var att: BoneAttachment3D = atts[player.LAUNCHER_BONE[l]]
		var want: Vector3 = att.global_transform * (player._launcher_local[l] as Vector3)
		var got: Vector3 = player.global_transform * player.launcher_anchor(l)
		worst = maxf(worst, got.distance_to(want))
		err[l] = snappedf(got.distance_to(want), 0.01)
		var d: Vector3 = to_model * (got - att.global_position)
		if l.begins_with("msl_knee_"): fwd_ok = fwd_ok and d.z < 0.0
	_check(worst < 0.3 and fwd_ok, "R7-C: mid-salvo muzzles = BoneAttachment pose + port decal offset, in front of their bones (err m %s)" % [err])
	var kz: float = (to_model * (player.global_transform * player.launcher_anchor("msl_knee_R"))).z
	var az: float = (to_model * (player.global_transform * player.launcher_anchor("msl_arm_R"))).z
	_check(kz < az, "R7-C: knees are the most forward launchers in the salvo pose (knee R %.1f, elbow R %.1f, model z)" % [kz, az])
	var al_: Vector3 = player.global_transform * player.launcher_anchor("msl_arm_L")
	_check(al_.distance_to(atts["LowerArm.L"].global_position) < al_.distance_to(atts["Hand.L"].global_position), "R7-C: arm muzzle sits at the elbow (LowerArm), not the wrist")
	# R7-I: launch direction = the port decal normal (+Y) on the posed bone; report the gap to the design table.
	var dir_err := 0.0
	var vs_design := {}
	for l in player._launcher_normal:
		var att: BoneAttachment3D = atts[player.LAUNCHER_BONE[l]]
		var want_d: Vector3 = (att.global_basis * (player._launcher_normal[l] as Vector3)).normalized()
		var got_d: Vector3 = player.launcher_dir(l)
		dir_err = maxf(dir_err, rad_to_deg(got_d.angle_to(want_d)))
		vs_design[l] = snappedf(rad_to_deg(got_d.angle_to(player.design_dir(l))), 0.1)
	_check(player._launcher_normal.size() == 2 and dir_err < 1.0, "R7-I: launch dir = posed port-decal normal (max %.2f deg); vs design dir deg %s" % [dir_err, vs_design])
	for att in atts.values(): att.queue_free()
	_knee_port_ok("full salvo")
	# F13: Xi micro missiles use the GLB (+LOD1), no capsule, glow on exhaust_anchor, short deploy.
	var mine := get_tree().get_nodes_in_group("missiles").filter(func(m): return m.shooter == player)
	var mm: Node3D = mine[-1] if not mine.is_empty() else null
	_check(mm != null and mm.get_node_or_null("Body") != null and mm.get_node_or_null("BodyLod1") != null and mm.find_children("*", "MeshInstance3D", false, false).is_empty(), "F13: Xi missile = GLB body + LOD1, no capsule")
	_check(mm != null and mm.kind == "micro" and str(mm.get_node("Body").scene_file_path).ends_with("xi_micro_missile.glb"), "R6: F missiles are kind micro -> xi_micro_missile.glb")
	var anchor: Node3D = mm.find_child("exhaust_anchor", true, false) if mm != null else null
	var glow: Node3D = anchor.get_node_or_null("MissileGlow") if anchor != null else null
	_check(glow != null and glow.position == Vector3.ZERO and absf(anchor.position.z - 0.5) < 0.05, "F13: glow sits on exhaust_anchor (z %.2f), no double offset" % (anchor.position.z if anchor else -1.0))
	_check(mm != null and mm.deploy_time <= 0.36, "R5: Simulation missile deploy <= 0.36 s (user 12-09) (%.2f)" % (mm.deploy_time if mm else -1.0))
	await _paused_side_shot("r6_salvo_mid", player.global_position, -player.global_basis.z, player.global_basis.y, player.profile.target_height * 1.8)
	await _frames(int(0.3 * tps))
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(beams[0] == b0, "R6: LMB during the salvo fires no beam (%d)" % (beams[0] - b0))
	_check(player.missiles_launched - m0 == player.SALVO_ORDER.size() * player.SALVO_TUBES_PER_LAUNCHER, "R6: F launches a full salvo (%d)" % (player.missiles_launched - m0))
	var claps: int = Audio.missile_plays["missile_self"] - snd0
	var hist: Array = Audio.missile_history
	var no_repeat := true
	for i in range(1, hist.size()): no_repeat = no_repeat and hist[i] != hist[i - 1]
	_check(claps >= 2 and claps <= player.SALVO_ORDER.size() * player.SALVO_TUBES_PER_LAUNCHER, "R7-H: a salvo makes >= 2 thunder claps, at most one per round (MIN_GAP %.2f s): %d" % [SoundBank.MISSILE_MIN_GAP_S, claps])
	_check(no_repeat and hist.size() >= 2, "R7-H: thunder variants rotate, never the same twice in a row (%s)" % [hist])
	var cuts_ok := true
	for n in SoundBank.MISSILE_THUNDER: cuts_ok = cuts_ok and ResourceLoader.exists(SoundBank.sfx_path(n))
	_check(cuts_ok and SoundBank.SFX_LOCAL.is_empty() and "funnel_fire" in SoundBank.MISSILE_LAUNCH_NAMES, "R7-H: 4 thunder cuts exist; funnel_fire / xi_missile_launch both route to them, no local override")
	var per_ok := true
	for l in player.missile_ammo: per_ok = per_ok and player.missile_ammo[l] == player.LAUNCHER_ROUNDS - player.SALVO_TUBES_PER_LAUNCHER
	_check(per_ok, "R6: each launcher spent SALVO_TUBES_PER_LAUNCHER (%s)" % [player.missile_ammo])
	# User 12-09: SALVO_MAX_CHARGES = 2 - a 2nd F is a 2nd salvo; the cooldown refuses only the 3rd.
	var per_salvo: int = player.SALVO_ORDER.size() * player.SALVO_TUBES_PER_LAUNCHER
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(2) # 12-18: let the press reach the queue before waiting for it to drain
	for i in int(2.0 * tps):
		if player.salvo_queue.is_empty(): break
		await get_tree().physics_frame
	_check(refused_m[0] == 0 and player.missiles_launched - m0 == 2 * per_salvo, "R6: a 2nd F fires a 2nd salvo (SALVO_MAX_CHARGES %d, %d rounds)" % [player.SALVO_MAX_CHARGES, player.missiles_launched - m0])
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(2)
	_check(refused_m[0] == 1 and player.missiles_launched - m0 == 2 * per_salvo and player.salvo_cooldown_left > 0.0, "R6: a 3rd F inside the cooldown is refused (%.2f s left)" % player.salvo_cooldown_left)
	_check(_has_notice("MISSILE"), "R6: the salvo refusal shows a REFUSED card")
	for i in int(2.0 * tps): # the 2nd salvo restarted the pose
		if sp == null or not sp.active(): break
		await get_tree().physics_frame
	await _frames(2)
	_check(sp != null and not sp.active() and sp.last_written.is_empty(), "R6: salvo pose weight back to 0 within 2 s of the last salvo")
	await _frames(3)
	b0 = beams[0]
	player.combat.mode = player.combat.Mode.AUTO # 12-18: hold-to-repeat check uses the internal repeat mode
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _frames(int(0.8 * tps))
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(beams[0] > b0, "R6: rifle fires again after the salvo (mode %d, ammo %d, reload %.2f)" % [player.combat.mode, player.combat.ammo, player.combat.reload_left])
	if is_instance_valid(mm):
		# Side-on, 5 m: the nose (-Z) should point along the flight path (white glow at the tail).
		await _paused_side_shot("f13_missile_closeup", mm.global_position, mm.global_basis.x, mm.global_basis.y, 5.0, 40.0)
	await _frames(int(1.3 * tps))
	# Space+F: tap = 1 from a knee, next tap = the other knee.
	m0 = player.missiles_launched
	await _key(KEY_SPACE, true)
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(2)
	var folding: bool = sp != null and player.missiles_launched == m0 and sp.single_w > 0.0 and sp.single_legs 		and sp.last_written.has("Shin.L") and not sp.last_written.has("UpperArm.R") and not sp.last_written.has("Chest")
	_check(folding, "R7-C: Space+F first folds the legs only (no arms / Chest), round waits for the fold (w %.2f, out %d)" % [sp.single_w if sp else -1.0, player.missiles_launched - m0])
	await _frames(int(0.2 * tps))
	_knee_port_ok("Space+F single")
	var first_slot: String = player.last_launch_slot
	await _frames(int(0.3 * tps))
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(int(0.2 * tps))
	_check(player.missiles_launched - m0 == 2 and first_slot.begins_with("msl_knee_") and player.last_launch_slot.begins_with("msl_knee_") and first_slot.left(10) != player.last_launch_slot.left(10), "R6: Space+F tap = 1, knees alternate (%s, %s)" % [first_slot, player.last_launch_slot])
	await _frames(int(0.3 * tps))
	m0 = player.missiles_launched
	player.missile_ammo["msl_knee_L"] = 1 # test setup: knees nearly empty so the stream reaches the forearm fallback
	player.missile_ammo["msl_knee_R"] = 1
	await _key(KEY_F, true)
	await _frames(int(1.5 * tps))
	var arms_group: bool = sp != null and not sp.single_legs and sp.single_w > 0.0
	await _key(KEY_F, false)
	await _key(KEY_SPACE, false)
	_check(arms_group, "R7-C: forearm fallback folds the arm group instead of the legs")
	_check(player.missiles_launched - m0 >= 4 and player.missile_ammo["msl_knee_L"] == 0 and player.missile_ammo["msl_knee_R"] == 0 and player.last_launch_slot.begins_with("msl_arm_"), "R6: Space+F held streams; empty knees fall back to the forearms (%d, %s)" % [player.missiles_launched - m0, [player.missile_ammo]])
	# Interrupt: 3 (saber) during the ripple cuts the rest of the salvo.
	await _frames(int(1.3 * tps))
	m0 = player.missiles_launched
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	await _frames(int(0.33 * tps))
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	await _frames(int(0.6 * tps))
	var cut: int = player.missiles_launched - m0
	_check(cut > 0 and cut < 12 and player.salvo_queue.is_empty(), "R6: saber interrupts the remaining ripple (%d of %d fired)" % [cut, mini(12, player.missile_ammo_total() + cut)])
	await _frames(int(1.0 * tps))
	# H: rear-skirt funnel missiles, one per side per press, hold = pairs every 0.12 s, 10 rounds.
	m0 = player.missiles_launched
	var h_snd0: int = Audio.missile_plays["missile_self"]
	await _key(KEY_G, true)
	await _key(KEY_G, false)
	await _frames(3)
	_check(player._nav_lights.is_empty() and enemy_nodes.all(func(unit): return unit._nav_lights.is_empty()), "Simulation: no placeholder navigation spheres on player or enemies")
	_check(SoundBank.max_voices("boom_s") == 4 and SoundBank.max_voices("boom_m") == 4, "R7-H: explosion voices capped at 4")
	_check(Audio.missile_plays["missile_self"] - h_snd0 == 1, "R7-H: an H pair (same frame) makes one thunder clap (%d)" % (Audio.missile_plays["missile_self"] - h_snd0))
	mine = get_tree().get_nodes_in_group("missiles").filter(func(m): return m.shooter == player and m.kind == "funnel")
	_check(player.missiles_launched - m0 == 2 and player.skirt_funnels_left == 8 and mine.size() == 2, "R6: H tap = one funnel missile per side (%d, %d left)" % [player.missiles_launched - m0, player.skirt_funnels_left])
	var fm: Node3D = mine[0] if not mine.is_empty() else null
	_check(fm != null and str(fm.get_node("Body").scene_file_path).ends_with("xi_funnel_missile.glb") and fm.deploy_time <= 0.36, "R6: H missile = kind funnel -> xi_funnel_missile.glb, deploy %.2f" % (fm.deploy_time if fm else -1.0))
	var fl: Vector3 = player.skirt_anchor("funnel_L")
	var hips: Vector3 = player.rig_anchor("Hips")
	_check(player.anchor_from_model("Hips") and fl.z > hips.z and fl.y < hips.y and signf(fl.x) == signf(player.rig_anchor("Thigh.L").x), "R6: H launch point = rear skirt, behind/below the hips on the left (%s, hips %s)" % [fl, hips])
	await _key(KEY_G, true)
	await _frames(int(1.0 * tps))
	await _key(KEY_G, false)
	_check(player.skirt_funnels_left == 0 and player.missiles_launched - m0 == 10, "R6: H held empties the 10 funnel rounds (%d)" % (player.missiles_launched - m0))
	# Classic path untouched: default Missile.funnel keeps the 0.55 s pop-out and derives kind from the shooter.
	var classic := Missile.funnel(projectiles, a.global_position + Vector3(0, 500, 0), Vector3.UP, null, a)
	_check(classic.deploy_time == 0.55 and classic.speed == 90.0 and classic.kind == "std", "R6: Classic Missile.funnel unchanged (deploy %.2f, kind %s)" % [classic.deploy_time, classic.kind])
	classic.queue_free()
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
	_check(_blade_shown(), "R7: the saber blade is lit and visible in tree during stage 1 (%s)" % _blade_desc())
	await _shot("r7_saber_s1")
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
	await _mouse_button(MOUSE_BUTTON_XBUTTON2, true)
	await _frames(10)
	await _mouse_button(MOUSE_BUTTON_XBUTTON2, false)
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
		if press == 1:
			_check(_blade_shown(), "R7: cruise combo stage 2 shows the blade (%s)" % _blade_desc())
			await _shot("d4_combo_s2_cruise")
	for i in 120:
		var clip: String = player.model_fsm.current_action()
		if clip.begins_with("slash") and not stages.has(clip): stages.append(clip)
		if player.slash_stage == 0: break
		await _frames(1)
	_check(stages == ["slash_cruise", "slash_2_cruise", "slash_3_cruise"], "D4: 3-press combo plays the three cruise stages in order (%s)" % [stages])
	_check(player.input_adapter.cruise and player.cruise_morph > 0.99, "D4: the combo keeps cruise form")
	_check(player.slash_stage == 0 and player.slash_left == 0.0, "combo ends after stage 3")
	_check(player._blade == null, "R7: the blade is put away when the combo ends")
	_check(player.anim_has("slash_2") and player.anim_has("slash_3") and player.anim_has("slash_cruise"), "normal and cruise combo clips are built")
	# R5: after the combo a 0.6 s cooldown refuses 3 (signal -> REFUSED card), then a new combo is allowed.
	var refused := [0]
	player.saber_refused.connect(func(_left): refused[0] += 1)
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	await _frames(2)
	_check(player.slash_stage == 0 and refused[0] == 1 and player.saber_cooldown_left > 0.0, "R5: 3 during the post-combo cooldown is refused (%.2f s left)" % player.saber_cooldown_left)
	_check(hud.notify.has_method("push") and _has_notice("SABER"), "R5: the refusal shows a REFUSED card")
	await _frames(40)
	_check(player.saber_cooldown_left == 0.0, "R5: cooldown clears after 0.6 s")
	# R5: stage 2 lunges at a locked target within 400 m and stops inside slash reach.
	a.global_position = player.global_position + (-player.global_basis.z) * 300.0
	await _frames(5)
	var locked_a: bool = player.lock.target == a
	var d0: float = player.global_position.distance_to(a.global_position)
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	for i in 60:
		if player.slash_stage == 1 and player.slash_time >= 0.30: break
		await _frames(1)
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	var lunged := false
	for i in 60:
		lunged = lunged or player.lunge_target == a
		if player.slash_stage == 2 and player.slash_time >= 0.3: break
		await _frames(1)
	var d1: float = player.global_position.distance_to(a.global_position)
	_check(locked_a and lunged and d1 < d0 - 100.0 and d1 >= player.LUNGE_STOP_M - 5.0 and d1 <= player.SLASH_REACH, "R5: stage 2 lunges at the locked target (%.0f -> %.0f m)" % [d0, d1])
	a.global_position = player.global_position + (-player.global_basis.z) * 2000.0
	for i in 150:
		if player.slash_stage == 0: break
		await _frames(1)
	await _frames(40)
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
	await _frames(40) # R5 cooldown
	# R7: a stagger mid-slash ends the combo and hides the blade.
	await _key(KEY_3, true)
	await _key(KEY_3, false)
	await _frames(5)
	var lit: bool = _blade_shown()
	player._stagger_timer = 0.3
	await _frames(2)
	_check(lit and player.slash_stage == 0 and player._blade == null, "R7: stagger mid-slash ends the combo and hides the blade")
	await _frames(40)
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
	# R3: a Gustav missile at the Xi shows up in threats() (Simulation skips _think).
	var m_from: Vector3 = player.global_position - player.global_basis.z * 900.0 + Vector3.UP * 60.0
	preload("res://scripts/combat/missile.gd").spawn(player.projectile_container, m_from, (player.global_position - m_from).normalized(), player, b)
	await _frames(5)
	_check(not player.threats().is_empty(), "R3: incoming Gustav missile appears in threats() (%d)" % player.threats().size())
	var gm := get_tree().get_nodes_in_group("missiles").filter(func(m): return m.shooter == b)
	_check(not gm.is_empty() and str(gm[-1].get_node("Body").scene_file_path).ends_with("std_missile.glb"), "F13: Gustav missile uses std_missile.glb")
	# V2-09 capture: hit / saber-restricted / slow cards stacked.
	hud.notify.push("hit", hud.notify.Kind.HIT, "被近战命中")
	hud.notify.push("saber", hud.notify.Kind.SABER, "光束军刀受限", "剩余 3.0 s", 3.0)
	hud.notify.push("slow", hud.notify.Kind.SLOW, "减速 90%", "剩余 2.0 s", 2.0)
	await _frames(30)
	await _shot("v2_notify_stack")
	await _r9_infinite_ammo()
	await _r11_one_shot()
	# R13 paused 12-08 (user: converge first): _r13_fire_control() runs once fire_control_lock / crash_fall are on.
	print("C2_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

## R9 / R7-E3: knee muzzle and launch direction come only from the artist's KneePort_L/R node.
func _knee_port_ok(tag: String) -> void:
	var errs := {}
	var ok := true
	for side in ["L", "R"]:
		var l: String = "msl_knee_" + side
		var kp: Node3D = player._model_skel.get_node_or_null("KneePort_" + side)
		if kp == null or player.knee_port(l) == null:
			ok = false
			errs[l] = "port closed/missing"
			continue
		var p_err: float = (player.global_transform * player.launcher_anchor(l)).distance_to(kp.global_position)
		var a_err: float = rad_to_deg(player.launcher_dir(l).angle_to(kp.global_basis.y))
		ok = ok and p_err < 0.01 and a_err < 1.0
		errs[l] = [snappedf(p_err, 0.001), snappedf(a_err, 0.01), "vs design %.1f deg" % rad_to_deg(player.launcher_dir(l).angle_to(player.design_dir(l)))]
	_check(ok, "R9: %s - knee muzzle = KneePort position, dir = KneePort +Y (m, deg) %s" % [tag, errs])

## R13: fire-control lock takes LOCK_TIME_S on a still target, a manoeuvring one locks slower / not at all,
## a completed lock = one-shot kill, the wreck falls and explodes, a wreck cannot be locked.
func _r13_fire_control() -> void:
	var e: BanditAI = enemy_nodes[0]
	var tps := Engine.physics_ticks_per_second
	player.input_adapter.automatic_fire_control = true
	var ahead: Vector3 = player.global_position - player.global_basis.z * 600.0
	e.global_position = ahead
	e.velocity = Vector3.ZERO
	player.lock.target = e
	await get_tree().physics_frame
	var t_lock := -1.0
	for i in int(3.0 * tps):
		if player.fc_locked():
			t_lock = float(i) / tps
			break
		e.velocity = Vector3.ZERO
		await get_tree().physics_frame
	_check(t_lock > 0.0 and t_lock <= player.LOCK_TIME_S + 0.15, "R13: still target locks in LOCK_TIME_S (%.2f s, maneuver %.2f)" % [t_lock, player.maneuver])
	var tones0: int = player.fc_lock_tones
	await _frames(int(0.5 * tps))
	_check(player.fc_lock_tones - tones0 >= 1, "R13: lock tone repeats while locked (%d in 0.5 s, '%s')" % [player.fc_lock_tones - tones0, player.LOCK_TONE])
	# Manoeuvring: re-acquire while the target weaves hard (circle 600 m around the lock point, 250 m/s).
	player.lock_progress = 0.0 # test setup: re-acquire from zero
	var th := 0.0
	var dt := 1.0 / tps
	var prog_max := 0.0
	var m_sum := 0.0
	for i in int(3.0 * tps):
		th += 250.0 / 150.0 * dt
		var v := Vector3(cos(th), sin(th * 1.7), -sin(th)) * 250.0
		e.velocity = v
		e.global_position = ahead + Vector3(sin(th), 0.3 * sin(th * 1.7), cos(th)) * 150.0
		await get_tree().physics_frame
		prog_max = maxf(prog_max, player.lock_progress)
		m_sum += player.maneuver
	_check(prog_max < 0.8, "R13: hard-manoeuvring target does not lock in 3 s (max progress %.2f, mean maneuver %.2f)" % [prog_max, m_sum / (3.0 * tps)])
	# Kill shot on a still, locked target.
	e.global_position = ahead
	e.velocity = Vector3.ZERO
	for i in int(2.5 * tps):
		if player.fc_locked(): break
		e.velocity = Vector3.ZERO
		await get_tree().physics_frame
	e.invincible = false
	e.set_physics_process(true) # wreck needs its physics tick to fall (AI stays off: it is dead)
	player.combat.mode = player.combat.Mode.AUTO
	player.combat.heat = 0.0
	player.spread_hit_bloom = 3.0 # a kill shot ignores spread
	var b0 := Game.beam_shots
	var at_shot := [Vector3.ZERO]
	var grab := func(): at_shot[0] = e.global_position
	player.beam_fired.connect(grab)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	for i in 30:
		if Game.beam_shots > b0: break
		await _frames(1)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	var lb: Dictionary = player.last_beam
	player.beam_fired.disconnect(grab)
	var on_hull: float = (lb.get("point", Vector3.ZERO) as Vector3).distance_to(at_shot[0]) - e.hull_radius()
	_check(lb.get("kill", false) and lb.get("collider") == e and not e.alive and e.crashing() and absf(on_hull) < 1.0, "R13: locked shot = one-shot kill on the hull (kill %s, alive %s, crashing %s, hull gap %.2f m)" % [lb.get("kill"), e.alive, e.crashing(), on_hull])
	_check(player.lock.target != e and player.fc_target == null and not player.lock.add_lock(e), "R13: a disabled wreck cannot be (re)locked")
	var y0: float = e.global_position.y
	await _frames(int(0.5 * tps))
	_check(is_instance_valid(e) and e.global_position.y < y0 - 1.0 and e.model_root.visible, "R13: wreck falls, still visible (dy %.1f m)" % (e.global_position.y - y0 if is_instance_valid(e) else 0.0))
	var boomed := false
	for i in int((FlightBody.CRASH_MAX_S + 0.5) * tps):
		if not is_instance_valid(e) or not e.crashing():
			boomed = true
			break
		await get_tree().physics_frame
	_check(boomed and (not is_instance_valid(e) or not e.model_root.visible), "R13: wreck explodes at the sea or after CRASH_MAX_S (%.0f s)" % FlightBody.CRASH_MAX_S)

## R11: one rifle hit destroys a full-health (hull + I-field) Gustav.
func _r11_one_shot() -> void:
	var e: BanditAI = enemy_nodes[1]
	e.invincible = false
	e.global_position = player.global_position - player.global_basis.z * 300.0
	await _frames(2)
	player.lock.target = e
	player.combat.mode = player.combat.Mode.AUTO
	player.combat.heat = 0.0
	player.spread_hit_bloom = 0.0
	var full: bool = e.hp >= e.max_hp - 0.01 # 12-11: Gustav I-field is off in Simulation
	var hits := [0]
	var on_beam := func(): if player.last_beam.get("collider") == e: hits[0] += 1
	player.beam_fired.connect(on_beam)
	await _frames(30)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	for i in 180:
		if not e.alive or hits[0] > 0: break
		await _frames(1)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _frames(5)
	player.beam_fired.disconnect(on_beam)
	_check(full and hits[0] == 1 and not e.alive, "R11: one rifle hit destroys a full-health Gustav (full %s, hits %d, alive %s, hp %.0f)" % [full, hits[0], e.alive, e.hp])

## R9: infinite ammo on -> 10 back-to-back F salvos (cooldown respected) leave every count unchanged.
func _r9_infinite_ammo() -> void:
	player.infinite_ammo = true
	player.missile_ammo = {"msl_knee_L": 21, "msl_knee_R": 21, "msl_arm_L": 21, "msl_arm_R": 21}
	player.skirt_funnels_left = player.FUNNEL_ROUNDS
	var before := [player.missile_ammo.duplicate(), player.skirt_funnels_left, player.flare_count, player.combat.ammo]
	var m0: int = player.missiles_launched
	var salvos := 0
	for i in 10:
		for f in 400: # wait out the clip + 1.2 s cooldown (game rhythm, not ammo)
			if not player.salvoing() and player.salvo_queue.is_empty() and player.salvo_cooldown_left <= 0.0: break
			await _frames(1)
		await _key(KEY_F, true)
		await _key(KEY_F, false)
		await _frames(2) # 12-18: let the press land before the next wait check (two presses in one tick merge)
		salvos += 1
	for f in 400:
		if not player.salvoing() and player.salvo_queue.is_empty(): break
		await _frames(1)
	await _key(KEY_G, true)
	await _frames(30)
	await _key(KEY_G, false)
	player.deploy_flares()
	await _frames(2)
	var after := [player.missile_ammo, player.skirt_funnels_left, player.flare_count, player.combat.ammo]
	_check(salvos == 10 and player.missiles_launched - m0 >= 10 * player.SALVO_ORDER.size() * player.SALVO_TUBES_PER_LAUNCHER and after[0] == before[0] and after[1] == before[1] and after[2] == player.flare_mag_size(), "R9: infinite ammo - 10 F salvos + H + flares leave counts unchanged (%d rounds; %s -> %s)" % [player.missiles_launched - m0, before, after])
	player.combat.mode = player.combat.Mode.AUTO
	player.combat.heat = 0.0
	player.combat.ammo = 1
	var shots := [0]
	player.beam_fired.connect(func(): shots[0] += 1)
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _frames(30)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _frames(5)
	_check(shots[0] > 0 and player.combat.ammo > 1, "R9: rifle magazine refills the instant it runs dry (%d shots, %d/%d)" % [shots[0], player.combat.ammo, player.combat.capacity])

## 12-18 user: key 1 = intercept aim mode (aim object = incoming rounds, Tab cycles, multi-round launches 1:1).
func _threat_mode_smoke(g0: BanditAI) -> void:
	for m in get_tree().get_nodes_in_group("missiles"): m.queue_free()
	await _frames(2)
	if player.threat_mode: player._set_threat_mode(false)
	await _key(KEY_1, true)
	await _frames(2)
	await _key(KEY_1, false)
	_check(player.threat_mode and player.threat_lock == null and player._weapon_target() == (player.lock.target if is_instance_valid(player.lock.target) and player.lock.target.alive else null), "12-18: key 1 enters intercept priority mode with nothing incoming; weapons keep the suit lock")
	var inc: Array = []
	for k in 3:
		inc.append(Missile.spawn(projectiles, player.global_position + player.forward() * (2500.0 + 150.0 * k) + player.right() * (120.0 * (k - 1)), -player.forward(), player, g0, 0.0))
	await _frames(2)
	var suit_lock = player.lock.target
	_check(player.threat_mode and inc.has(player.threat_lock), "12-18: an incoming round is picked up automatically in intercept mode (mode %s)" % player.threat_mode)
	var first = player.threat_lock
	await _key(KEY_TAB, true)
	await _frames(2)
	await _key(KEY_TAB, false)
	_check(player.threat_lock != first and inc.has(player.threat_lock) and player.lock.target == suit_lock, "12-18: Tab cycles the intercept target, the suit lock stays")
	_check(player._weapon_target() == player.threat_lock, "12-18: weapons aim at the intercept target")
	var cur = player.threat_lock
	_check(player._beam_missile(player.global_position, cur.global_position + (cur.global_position - player.global_position).normalized() * 50.0) == cur, "12-18: a rifle beam through the intercept target finds it (shot_down path)")
	player.skirt_funnels_left = maxi(player.skirt_funnels_left, 2)
	await _key(KEY_G, true)
	await _frames(2)
	await _key(KEY_G, false)
	await _frames(2)
	var eng := Interceptor.engaged_targets(player)
	var on_inc := eng.filter(func(m): return inc.has(m))
	_check(on_inc.size() >= 2 and eng.has(cur), "12-18: G pair goes 1:1 to two different rounds, the current one included (engaged %d)" % on_inc.size())
	for m in get_tree().get_nodes_in_group("missiles"): m.queue_free()
	await _frames(3)
	_check(player.threat_mode and player.threat_lock == null, "12-18: mode stays on (no target) when nothing is left to intercept")
	await _key(KEY_1, true)
	await _frames(2)
	await _key(KEY_1, false)
	_check(not player.threat_mode, "12-18: key 1 again leaves intercept mode")

func _enemy_smoke() -> void:
	player.infinite_ammo = false # rifle / flare consumption checks
	var fl0: int = get_tree().get_nodes_in_group("flares").size()
	await _key(KEY_X, true)
	await _frames(2)
	await _key(KEY_X, false)
	_check(get_tree().get_nodes_in_group("flares").size() > fl0, "12-10: X releases the Xi's flares")
	# 12-10: key 4 interceptor and key 1 flak each take the next unengaged incoming round.
	var g0: BanditAI = enemy_nodes[0]
	var inc_a := Missile.spawn(projectiles, player.global_position + player.forward() * 1500.0, -player.forward(), player, g0, 0.0)
	var inc_b := Missile.spawn(projectiles, player.global_position + player.forward() * 1600.0 + player.right() * 100.0, -player.forward(), player, g0, 0.0)
	await _frames(1)
	await _key(KEY_4, true)
	await _frames(2)
	await _key(KEY_4, false)
	await _key(KEY_2, true) # 12-18 user: flak moved from 1 to 2
	await _frames(2)
	await _key(KEY_2, false)
	var eng := Interceptor.engaged_targets(player)
	_check(eng.size() == 2 and eng[0] != eng[1] and get_tree().get_nodes_in_group("flak_shells").size() == 1 and (player.flak_pose == null or player.flak_pose.active()), "12-10: key 4 + key 1 (arm rising) engage two different incoming rounds - live Gustav rounds may outrank the test pair (engaged %d, a %s b %s, shells %d, flak ammo %d)" % [eng.size(), eng.has(inc_a), eng.has(inc_b), get_tree().get_nodes_in_group("flak_shells").size(), player.flak_ammo])
	var gone := false
	for i in 120:
		await get_tree().physics_frame
		if not is_instance_valid(inc_a) or not is_instance_valid(inc_b) or inc_a.is_queued_for_deletion() or inc_b.is_queued_for_deletion():
			gone = true
			break
	_check(player.flak_pose != null, "12-10: key 1 raises the left arm (FlakAimModifier loaded from xi_flak_aim.glb)")
	_check(gone, "12-10: an interceptor / flak burst destroys an incoming round")
	await _threat_mode_smoke(g0)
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
	if simulation_mode and "--gustav-baseline" not in OS.get_cmdline_user_args():
		# Physical passes may cross 80 m. The new contract is predictive input,
		# not a teleport floor; detailed displacement checks live in test_gustav_gus001.
		_check(enemy_nodes.all(func(a): return a.min_separation == 0.0), "GUS-001: hard position correction disabled; measured closest %.1f m" % closest)
	else:
		_check(closest >= ENEMY_MIN_SEPARATION - 0.5, "Gustavs keep >= %.0f m from the Xi (closest %.1f m)" % [ENEMY_MIN_SEPARATION, closest])
	_check(hit_reactions > 0, "non-saber hits trigger the hit reaction (G7)")
	_check(player_hits > 0, "enemy fire connected with the Xi (hull or I-field feedback)")
	# F4: other suits' engine (fly-by whoosh) follows Settings.ext_engine_volume (default 0 = off); own engine untouched.
	var ai0: BanditAI = enemy_nodes[0]
	var saved_ext: float = Settings.ext_engine_volume
	Settings.ext_engine_volume = 1.0
	await _frames(3)
	var loud: float = ai0._engine.volume_db
	var own_loud: float = player._engine.volume_db
	Settings.ext_engine_volume = 0.35
	await _frames(3)
	var quiet: float = ai0._engine.volume_db
	_check(absf((loud - quiet) - 9.1) < 1.5 and absf(player._engine.volume_db - own_loud) < 1.5, "F4: fly-by engine volume field lowers other suits only (%.1f -> %.1f dB, own %.1f -> %.1f)" % [loud, quiet, own_loud, player._engine.volume_db])
	Settings.ext_engine_volume = 0.0
	await _frames(3)
	_check(minf(ai0._engine.volume_db, ai0._engine.max_db) <= -50.0, "F15: ext_engine_volume 0 -> enemy engine capped at %.1f dB (<= -50, any distance)" % minf(ai0._engine.volume_db, ai0._engine.max_db))
	Settings.ext_engine_volume = saved_ext
	# F15: a close enemy vulcan burst stacked 17 copies of a 3.24 s sample at +3 dB; now <= 3 copies at the authored level.
	for i in 8:
		Audio.reset_throttle()
		Audio.play_3d("vulcan", player.global_position + Vector3(0, 0, -30), -10.0)
	await _frames(1)
	var vul3d := get_tree().current_scene.find_children("*", "AudioStreamPlayer3D", false, false).filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion() and p.stream != null and p.stream.resource_path == SoundBank.sfx_path("vulcan"))
	_check(Audio.live_voices("vulcan") <= 2 and vul3d.size() <= 2, "F15: vulcan voices capped at 2 (user 12-09) (%d live)" % vul3d.size())
	_check(not vul3d.is_empty() and vul3d.all(func(p): return p.max_db <= p.volume_db + 0.001), "F15: play_3d caps the level at its authored volume (max_db = volume_db)")
	var lim := false
	for i in AudioServer.get_bus_effect_count(0): lim = lim or AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter
	_check(lim, "F15: Master has a hard limiter")
	print("ENEMY_SMOKE_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

## GUS-W1: three loadouts attach correctly (shots), the both-loadout refuses the grenade until the bazooka is
## dropped, a live 30 s fight fires and logs bazooka / grenade rounds and hits, N leaves no dropped weapon or round.
func _gus_weapons_smoke() -> void:
	var tn := preload("res://scripts/data/sim_tuning.gd")
	_check(tn.f("gustav.bazooka_rounds", -1.0) == 5.0 and tn.f("xi.cruise_accel_scale", -1.0) == 2.0 and tn.f("no.such.key", 7.0) == 7.0, "12-10: tuning/sim_tuning.csv loads (bazooka_rounds %.0f, cruise_accel %.1f)" % [tn.f("gustav.bazooka_rounds", -1.0), tn.f("xi.cruise_accel_scale", -1.0)])
	for k in 3:
		forced_gus_loadout = k
		_spawn_enemies()
		await _frames(3)
		var g = enemy_nodes[0]
		var rifle_vis: bool = g.find_children("tripo_part_237", "MeshInstance3D", true, false).any(func(m): return m.visible)
		_check(g.loadout == k and g.pod_node != null and (g.bazooka_node != null) == (k != 0) and rifle_vis == (k != 1), "GUS-W1: loadout %s attaches pod%s, rifle %s" % [g.LOADOUT_NAMES[k], "" if k == 0 else " + bazooka", "shown" if rifle_vis else "hidden"])
		g.set_physics_process(false)
		var c: Vector3 = g.global_position
		await _paused_side_shot("gus_w1_loadout_%s_front_after" % g.LOADOUT_NAMES[k], c, g.forward() * 1.0 + g.right() * 0.4 + Vector3.UP * 0.15, Vector3.UP, g.hull_radius() * 7.0, 40.0)
		g.set_physics_process(true)
	var g = enemy_nodes[0]
	_check(not g.grenade_ready() and not g.fire_wrist_grenade(), "GUS-W1: both loadout - no wrist grenade before the bazooka is dropped")
	# 12-10 weak seeker: tracks the Xi, loses it for good outside the cone; straight rounds never acquire.
	var gg = enemy_nodes[0]
	gg.observed_target = player
	var front: Vector3 = player.global_position + player.forward() * 2000.0
	var sr: Missile = gg._straight_round(front, 936.0, 0.0, true)
	var gr: Missile = gg._straight_round(front, 624.0, 0.0)
	sr.look_at(player.global_position, Vector3.UP)
	gr.look_at(player.global_position, Vector3.UP)
	await _frames(2)
	var tracked: bool = sr.target == player and gr.target == null
	sr.look_at(sr.global_position * 2.0 - player.global_position, Vector3.UP) # nose away: 180 deg off
	await _frames(2)
	var lost: bool = sr.target == null
	sr.look_at(player.global_position, Vector3.UP)
	await _frames(2)
	_check(tracked and lost and sr.target == null and gr.target == null and sr.expire_blast, "GUS-W1: bazooka seeker tracks, loses lock outside %.0f deg and never reacquires; grenade never acquires" % gg.BAZOOKA_SEEKER_CONE_DEG)
	sr.queue_free()
	gr.queue_free()
	gg.observed_target = null
	for e in enemy_nodes: # bring them into range ahead of the Xi
		e.global_position = player.global_position + player.forward() * 1800.0 + e.right() * 200.0
		e.look_at(player.global_position, Vector3.UP)
	var tps := Engine.physics_ticks_per_second
	var dropped_seen := false
	for i in int(30.0 * tps):
		await get_tree().physics_frame
		dropped_seen = dropped_seen or enemy_nodes.any(func(e): return is_instance_valid(e) and e.bazooka_dropped)
	var bs := 0; var bh := 0; var gs := 0; var gh := 0; var ammo_ok := true
	for e in enemy_nodes:
		if not is_instance_valid(e): continue
		bs += e.bazooka_shots; bh += e.bazooka_hits; gs += e.grenade_shots; gh += e.grenade_hits
		ammo_ok = ammo_ok and e.bazooka_shots <= e.BAZOOKA_ROUNDS and e.grenade_shots <= e.GRENADE_ROUNDS and (e.grenade_shots == 0 or e.bazooka_dropped)
	print("GUS_W1_COUNTS bazooka fired %d hit %d | grenade fired %d hit %d" % [bs, bh, gs, gh])
	_check(bs > 0 and gs > 0 and dropped_seen, "GUS-W1: AI really fires the bazooka (%d) and, after dropping it, the wrist grenade (%d)" % [bs, gs])
	_check(ammo_ok, "GUS-W1: bazooka <= 5 rounds, grenade <= %d, grenade only after the drop" % g.GRENADE_ROUNDS)
	forced_gus_loadout = -1
	_spawn_enemies()
	await _frames(2)
	var left := projectiles.get_children().filter(func(p): return p.name == "WreckFx" or (p.get("shooter") != null and not is_instance_valid(p.get("shooter"))))
	_check(left.is_empty(), "GUS-W1: N clears dropped weapons and enemy rounds (%d left)" % left.size())
	print("GUS_W1_RESULT ", checks, " PASS / ", failures, " FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _frames(count: int) -> void:
	for i in count: await get_tree().physics_frame

## Pause the world, hide the HUD and shoot from `side` at `dist` (testbed process mode keeps rendering).
func _paused_side_shot(tag: String, center: Vector3, side: Vector3, up: Vector3, dist: float, fov := 50.0) -> void:
	get_tree().paused = true
	var layers := find_children("*", "CanvasLayer", false, false)
	for l in layers: l.visible = false
	var cam := Camera3D.new()
	cam.fov = fov
	add_child(cam)
	cam.global_position = center + side.normalized() * dist
	cam.look_at(center, up)
	cam.make_current()
	await _shot(tag)
	chase.make_current()
	cam.queue_free()
	for l in layers: l.visible = true
	get_tree().paused = false

func _has_notice(word: String) -> bool:
	return hud.notify.cards.any(func(c): return word in c.title)

## R7: visible-in-tree (not just "exists"), has a mesh, and sits at the Xi's hand (within one body height).
func _blade_shown() -> bool:
	var b: Node3D = player._blade
	if b == null or not is_instance_valid(b) or not b.is_visible_in_tree(): return false
	var meshes := b.find_children("*", "GeometryInstance3D", true, false)
	return not meshes.is_empty() and meshes[0].is_visible_in_tree() 		and b.global_position.distance_to(player.global_position) < player.profile.target_height

func _blade_desc() -> String:
	var b: Node3D = player._blade
	if b == null or not is_instance_valid(b): return "no blade"
	return "visible_in_tree=%s dist=%.1f m" % [b.is_visible_in_tree(), b.global_position.distance_to(player.global_position)]

func _check(condition: bool, text: String) -> void:
	if condition: checks += 1
	else: failures += 1
	print("XI_TESTBED ", "PASS " if condition else "FAIL ", text)

## D2-b: play `clip` (empty = current idle), seek to `t`, freeze the hull and shoot from the named cameras.
## D2-c: left-arm local rotation keys of shield_<name>_cruise at `t`, read from the imported GLB clip
## (R7-D replaced the clips; a hard-coded table went stale).
func _d2c_keys(name: String, t: float) -> Dictionary:
	var a: Animation = player.model_anim.player.get_animation("shield_%s_cruise" % name)
	var out := {}
	for tr in a.get_track_count():
		if a.track_get_type(tr) != Animation.TYPE_ROTATION_3D: continue
		var p: NodePath = a.track_get_path(tr)
		var bone := str(p.get_subname(0)) if p.get_subname_count() > 0 else ""
		if bone in ["UpperArm.L", "LowerArm.L", "Hand.L"]: out[bone] = a.rotation_track_interpolate(tr, t)
	return out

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
	# E2: hull turned 30 deg off the target; the vulcan aims at the Y reticle point (snapped to the target).
	player.dynamics.reset(player.global_position, Basis.looking_at(a.global_position - player.global_position, Vector3.UP) * Basis(Vector3.UP, deg_to_rad(30.0)))
	await _frames(5)
	var gun_origin: Vector3 = player.global_position
	var gun_dir: Vector3 = (player.aim_point(gun_origin, a, false, 1000.0) - gun_origin).normalized()
	var off_deg := rad_to_deg(gun_dir.angle_to((a.global_position - gun_origin).normalized()))
	var nose_deg := rad_to_deg((-player.global_basis.z).angle_to((a.global_position - gun_origin).normalized()))
	_check(player.assist_snapped and off_deg < 1.0 and nose_deg > 20.0, "E2: vulcan aims at the reticle/target (%.1f deg off) not the nose (%.1f deg off)" % [off_deg, nose_deg])
	player.dynamics.reset(player.global_position, Basis.looking_at(a.global_position - player.global_position, Vector3.UP))
	# D7
	player.combat.ammo = player.combat.capacity
	player.combat.mode = player.combat.Mode.BURST # 12-18: wheel = BURST / AUTO(charge) / STREAM
	await _mouse_button(MOUSE_BUTTON_WHEEL_DOWN, true)
	await _mouse_button(MOUSE_BUTTON_WHEEL_DOWN, false)
	await _frames(2)
	_check(player.combat.mode == player.combat.Mode.CHARGE, "D7: wheel down BURST -> AUTO/charge (%s)" % player.combat.MODE_NAMES[player.combat.mode])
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
	_check(beam_fx != null and is_equal_approx(float(beam_fx._beam.get_instance_shader_parameter("width_m")), beam_fx.WIDTH * 2.5), "E11: live charge shot passes width x2.5 to the shader instance (%s)" % [beam_fx._beam.get_instance_shader_parameter("width_m") if beam_fx else null])
	_check(player.last_beam.get("charge", 0.0) > 0.9 and beam_fx != null and beam_fx.width_m > beam_fx.WIDTH * 2.0 and ammo0 - player.combat.ammo == 3, "D7: release fires a wide charge shot costing 3 energy (charge %.2f, width %s, cost %d)" % [player.last_beam.get("charge", 0.0), beam_fx.width_m if beam_fx else -1, ammo0 - player.combat.ammo])
	_check(player.last_beam.collider == null or player.last_hit_tick == player.last_beam.tick, "HUD hit stamp: last_hit_tick matches a hitting beam (%s, %d)" % [player.last_beam.collider, player.last_hit_tick])
	await _mouse_button(MOUSE_BUTTON_WHEEL_UP, true)
	await _mouse_button(MOUSE_BUTTON_WHEEL_UP, false)
	await _frames(2)
	_check(player.combat.mode == player.combat.Mode.BURST, "D7: wheel up back to BURST")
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
	await _key(KEY_CTRL, true) # X is flares since 12-10
	await _frames(45)
	await _key(KEY_CTRL, false)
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
	for wreck in _retired_wrecks:
		if is_instance_valid(wreck): wreck.free()
	_retired_wrecks.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	Settings.effect_lighting = _previous_lights
	Settings.contact_closeups = _previous_closeups
	Settings.end_isolated()
