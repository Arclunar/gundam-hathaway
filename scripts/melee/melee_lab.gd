extends "res://scripts/testbed/xi_testbed.gd"
## MEL-001 melee test ground: one opponent, saber rules of MeleeSystem. Reuses the testbed's world, camera and HUD;
## the testbed itself and the immersive mode never load this file.
const System := preload("res://scripts/melee/melee_system.gd")
const Pilot := preload("res://scripts/melee/melee_pilot.gd")
const MeleeHud := preload("res://scripts/melee/melee_hud.gd")
const GustavPlayer := preload("res://scripts/simulation/gustav_simulation_player.gd")
const SimPlayer := preload("res://scripts/simulation/xi_simulation_player.gd")
const SUITS := ["XI", "PENELOPE", "GUSTAV", "MESSER"]
const START_M := 600.0
static var foe_suit := ""
static var style := Pilot.Style.DUEL
static var guns := false
static var _models := {} # path -> scene, kept so a respawn does not read the model from disk again
var melee
var melee_hud
var melee_view
var foe

func _ready() -> void:
	melee = System.new()
	melee.name = "MeleeSystem"
	add_child(melee)
	if foe_suit == "":
		var i := OS.get_cmdline_user_args().find("--melee-foe")
		foe_suit = OS.get_cmdline_user_args()[i + 1].to_upper() if i >= 0 and i + 1 < OS.get_cmdline_user_args().size() else "PENELOPE"
		if foe_suit not in SUITS: foe_suit = "PENELOPE"
	melee.struck.connect(_on_struck)
	melee.missed.connect(func(u): _tell("挥空！" if u == player else "敌机挥空！反击机会", melee_hud.WARN if u == player else melee_hud.OURS))
	melee.clashed.connect(func(_a, _b): _tell("格挡！", Color.WHITE, 0.7))
	melee.bind_ended.connect(func(_w, l, why: String): if l == null: _tell(why, Color.WHITE))
	melee.refused.connect(func(u, text): if u == player: _tell(text, melee_hud.WARN))
	await super()
	if "--melee-moon" in OS.get_cmdline_user_args(): # the night of this map with a brighter moon: dark suits stay readable on film
		var sky: TimeOfDay = Game.active_time_of_day
		sky.sun_energy *= 3.0
		sky.sun_color = sky.sun_color.lerp(Color.WHITE, 0.6)
		sky.ambient_sky_contribution = 0.2
		sky.ambient_color = Color(0.62, 0.68, 0.82)
		sky.ambient_energy = 0.6
		world.apply_time_of_day(sky)
		for clouds in [world._cloud_root, world._cloud_pass]: # flat discs behind every shot; the stars and moon read better
			if clouds != null: clouds.visible = false
	melee.warm_up(projectiles, player.global_position + player.forward() * 900.0)
	print("MELEE_LAB_READY player=%s foe=%s" % [player.profile.display_name, foe.profile.display_name if is_instance_valid(foe) else "-"])
	for test in ["smoke", "shots", "duel", "bench"]:
		if "--melee-" + test in OS.get_cmdline_user_args(): await load("res://scripts/melee/melee_%s.gd" % test).new().run(self)

func _tell(text: String, tint: Color, secs := 1.4) -> void:
	if is_instance_valid(melee_hud): melee_hud.say(text, tint, secs)

func _on_struck(a, b) -> void:
	_tell("命中 %s" % b.profile.display_name if a == player else "被击中！", melee_hud.OURS if a == player else melee_hud.FOE)

func alarm_threat_active() -> bool:
	return super() or (is_instance_valid(player) and player.alive and melee.threat_of(player) != null)

func _enemy_total() -> int:
	return 1

func _spawn_player() -> void:
	_groups = [] # no waves here
	launch_settings.player_pedal = false
	enemy_label = foe_suit
	if melee_hud == null:
		melee_hud = MeleeHud.new()
		melee_hud.lab = self
		var layer := CanvasLayer.new()
		layer.layer = 115
		add_child(layer)
		layer.add_child(melee_hud)
		melee_view = preload("res://scripts/melee/melee_view.gd").new()
		melee_view.lab = self
		add_child(melee_view)
	super()
	_equip(player)
	if player.auto_pilot != null: _tune(player)

func _equip(u) -> void:
	melee.fx_parent = projectiles
	if u.has_method("pedal_action"):
		u.can_slash = true
		u.thrust_seconds = 1.0e6 # duels in mid-air, no platform
		u.thrust_left = 1.0e6
		u.input_adapter.bindings["saber"] = [KEY_3]
	u.max_hp = 1000.0
	u.hp = 1000.0
	u.invincible = false
	melee.add(u)

func _tune(u) -> void:
	u.auto_pilot = Pilot.new()
	if u != player: u.auto_pilot.style = style
	u.auto_pilot.guns = guns

func _set_pilot(enabled: bool) -> void:
	super(enabled)
	if enabled and player.auto_pilot != null: _tune(player)

func _new_sim(i: int):
	var e
	match foe_suit:
		"GUSTAV":
			e = GustavPlayer.new()
			e.profile = GustavPlayer.player_profile()
		"MESSER":
			e = MesserPlayer.new()
			e.profile = MesserPlayer.messer_profile(SuitProfile.Id.MESSER_F01)
		"XI":
			e = SimPlayer.new()
			e.profile = SuitProfile.xi()
		_:
			e = SimPlayer.new()
			e.profile = SuitProfile.penelope()
			e.profile.model_path = preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL
	var path: String = preload("res://scripts/flight/low_texture_models.gd").resolve_model(e.profile.model_path)
	if not _models.has(path) and ResourceLoader.exists(path): _models[path] = load(path)
	e.name = "MeleeFoe%d" % i
	e.team = 1
	e.is_player = false
	e.ai_enemy = true
	e.display_name = e.profile.display_name
	e.projectile_container = projectiles
	e.use_rig_nav_lights = false
	e.require_window_focus = false
	e.difficulty = _difficulty()
	e.wreck_show = true
	return e

func _spawn_enemy(i: int) -> void:
	var e = _enter_sim(i)
	e.global_position = player.global_position + player.forward() * START_M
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
	_equip(e)
	_tune(e)
	e.destroyed.connect(_count_kill)
	sim_enemies.append(e)
	enemy_locks.append(lk)
	foe = e

func _next_suit(now: String) -> String:
	return SUITS[(SUITS.find(now) + 1) % SUITS.size()]

func _my_suit() -> String:
	if _messer_player(): return "MESSER"
	if _gustav_player(): return "GUSTAV"
	return "PENELOPE" if "--penelope" in launch_args else "XI"

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and not resetting and not get_tree().paused:
		match event.physical_keycode:
			KEY_5:
				style = ((style + 1) % Pilot.STYLE_NAMES.size()) as Pilot.Style
				if is_instance_valid(foe) and foe.auto_pilot != null: foe.auto_pilot.style = style
				_tell("陪练：" + Pilot.STYLE_NAMES[style], Color.WHITE)
				return
			KEY_6:
				foe_suit = _next_suit(foe_suit)
				enemy_label = foe_suit
				_spawn_enemies()
				_tell("敌机：" + foe.profile.display_name, Color.WHITE)
				return
			KEY_7:
				var next := _next_suit(_my_suit())
				var args: Array = Array(launch_args)
				for flag in ["--penelope", "--player-gustav", "--player-messer", "F01"]: args.erase(flag)
				args.append_array({"XI": [], "PENELOPE": ["--penelope"], "GUSTAV": ["--player-gustav"], "MESSER": ["--player-messer", "F01"]}[next])
				launch_args = PackedStringArray(args)
				_reset()
				return
			KEY_8:
				guns = not guns
				if is_instance_valid(foe) and foe.auto_pilot != null: foe.auto_pilot.guns = guns
				_tell("敌机射击：" + ("开" if guns else "关"), Color.WHITE)
				return
			KEY_N, KEY_F6: # no platform and no Classic controls here
				if event.physical_keycode == KEY_N: _spawn_enemies()
				get_viewport().set_input_as_handled()
				return
	super(event)

func _update_banner(_caption: String, _telemetry: String, status: String) -> void:
	if Engine.get_write_movie_path() != "": # films show the fight, not the key list
		super("%s  对  %s" % [player.profile.display_name, foe.profile.display_name if is_instance_valid(foe) else foe_suit], "", "")
		return
	super("近战测试场 | 我方 %s  敌方 %s（%s，射击%s）\n\n3 近战：锁定 %d m 内冲刺 / 敌机突入时格挡 / 僵持时连按压制 · 按住 S 脱离 · 冲刺末段急变速可让敌机挥空\n\n5 陪练风格 · 6 换敌机 · 7 换我方机体 · 8 敌机射击 · N 重生敌机 · K AI 接管 · F7 重置 · F1 视角 · F10 退出" % [_my_suit(), foe_suit, Pilot.STYLE_NAMES[style], "开" if guns else "关", int(System.DASH_RANGE)], "", "命中 %d · 格挡 %d · 挥空 %d · 击毁 %d" % [melee.hits, melee.clashes, melee.misses, total_kills])
