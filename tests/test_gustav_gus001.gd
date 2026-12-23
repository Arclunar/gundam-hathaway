extends Node
const Gustav = preload("res://scripts/ai/gustav_test_ai.gd")
var passed := 0
var failed := 0
var fixture: Node3D

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("GUS001 ", "PASS " if ok else "FAIL ", message)

func _ready() -> void:
	call_deferred("run")

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func run() -> void:
	seed(8100)
	fixture = load("res://scenes/xi_testbed.tscn").instantiate()
	get_tree().root.add_child(fixture)
	await frames(15)
	get_tree().current_scene = fixture
	fixture.focus_free = true
	var ai: BanditAI = fixture.enemy_nodes[0]
	check(ai is Gustav and fixture.enemy_nodes[1] is Gustav, "Simulation pair opts in")
	check(ai.min_separation == 0.0, "no hard position correction")
	check(ai.fm.speed <= ai.fm.max_speed, "spawn speed fits reduced maximum")
	# Pause only enemy autonomous physics; exercise actual production decision/emission methods.
	for enemy in fixture.enemy_nodes: enemy.set_physics_process(false)
	ai._target = fixture.player
	ai._tick_aim_error(0.016)
	fixture.player.set_physics_process(false)
	fixture.player.global_position = ai.global_position + ai.forward() * 700.0
	ai._lag_pos = fixture.player.global_position
	fixture.lock.target = ai
	fixture.lock.force_lock()
	fixture.player.fc_target = ai
	fixture.player.lock_progress = 1.0
	check(not ai.has_method("_is_locked_by_player"), "visual lock is silent: the AI has no lock sensor")
	ai.set_state(BanditAI.State.ATTACK)
	var longest := 0.0
	var run_length := 0.0
	var attacks := 0
	for i in 1200:
		ai._state_time += 1.0 / 60.0
		ai._tick_aim_error(1.0 / 60.0)
		ai._decide_desired_direction()
		if ai.state == BanditAI.State.EVADE: run_length += 1.0 / 60.0
		else:
			longest = maxf(longest, run_length)
			run_length = 0.0
			if ai.state == BanditAI.State.ATTACK: attacks += 1
	longest = maxf(longest, run_length)
	check(longest > 1.0 and longest <= ai.evade_seconds() + 0.04 and attacks > 300, "20 s continuous lock: bounded EVADE %.2fs, attack frames %d" % [longest, attacks])
	ai.set_state(BanditAI.State.EVADE)
	var direction: Vector3 = ai.escape_direction
	ai._state_time = 0.9
	check(ai._decide_desired_direction() == direction, "one evade retains its world-space direction")
	var other = fixture.enemy_nodes[1]
	other._target = fixture.player
	other._tick_aim_error(0.016)
	other.set_state(BanditAI.State.EVADE)
	check(other.escape_direction.distance_to(direction) > 0.01, "seeded pair has independent evade directions")
	var missile := Missile.new()
	missile.target = ai
	fixture.add_child(missile)
	missile.set_physics_process(false)
	missile.global_position = ai.global_position + Vector3(0,0,200)
	missile.look_at(ai.global_position, Vector3.UP)
	missile.speed = 300.0
	await frames(2)
	ai._state_time = ai.evade_seconds() + 0.1
	ai._decide_desired_direction()
	check(ai.imminent_missile() and ai.state == BanditAI.State.EVADE, "near incoming missile extends defense despite lock cooldown")
	missile.global_position = ai.global_position + Vector3(0,0,20000)
	check(not ai.imminent_missile(), "distant missile does not pin defense")
	ai._decide_desired_direction()
	check(ai.state != BanditAI.State.EVADE, "returns to engagement when immediate missile danger ends")
	missile.queue_free()
	await frames(2)
	# Mutate target AFTER the observation. Both steering and final rifle aim must stay put.
	var origin: Vector3 = ai.global_position
	var aim: Vector3 = ai.rifle_aim_point(origin, fixture.player, true)
	var steering: Vector3 = ai._intercept_dir_beam()
	fixture.player.global_position += Vector3(800, 300, 0)
	fixture.player.fm.velocity = Vector3(1200, 0, 0)
	check(ai.rifle_aim_point(origin, fixture.player, true) == aim and ai._intercept_dir_beam() == steering, "final rifle + steering use one observation, no live truth leak")
	check(steering.is_equal_approx(origin.direction_to(aim)), "steering and rifle share lead model")
	ai._lag_pos = Vector3.ZERO
	check(ai._aim_pos() == Vector3.ZERO, "world-origin observation never falls back to live target")
	fixture.player.global_position = ai.global_position + ai.forward() * 700.0
	ai._lag_pos = fixture.player.global_position
	ai.observed_velocity = Vector3.ZERO
	await frames(2)
	check(ai.gun_window(), "clear forward gun window")
	ai.lock.target = fixture.player
	ai.lock.force_lock()
	ai.saber_range = 2000.0
	ai._drive_weapons(0.016)
	check(not ai.saber_active(), "legacy automatic saber dash cannot bypass predictive avoidance")
	ai._burst_hold = true
	ai._burst_timer = 0.7
	ai.gun_cooldown = 0.0
	var rounds: int = ai.gun_shots
	ai._lag_pos = ai.global_position - ai.forward() * 700.0
	ai._drive_weapons(0.016)
	check(not ai._burst_hold and ai.gun_shots == rounds, "active burst stops immediately when target exits cone")
	ai._lag_pos = ai.global_position + ai.forward() * (ai.gun_range + 100.0)
	check(not ai.gun_window(), "out of range blocks gun")
	ai._lag_pos = fixture.player.global_position
	var blocker := StaticBody3D.new()
	blocker.collision_layer = FlightBody.WORLD_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100,100,100)
	shape.shape = box
	blocker.add_child(shape)
	fixture.add_child(blocker)
	blocker.global_position = ai.global_position.lerp(fixture.player.global_position, 0.5)
	await frames(3)
	check(not ai.gun_window(), "world obstruction blocks gun")
	blocker.collision_layer = FlightBody.UNIT_LAYER
	await frames(3)
	check(not ai.gun_window(), "unit/ally obstruction blocks gun")
	blocker.queue_free()
	await frames(2)
	# Predictive avoidance changes input only, even at <80 m.
	ai._lag_pos = ai.global_position + ai.forward() * 1000.0
	ai.observed_velocity = -ai.forward() * 200.0
	ai.fm.velocity = ai.forward() * 300.0
	var position_before: Vector3 = ai.global_position
	var velocity_before: Vector3 = ai.fm.velocity
	ai._blend_safety(ai.forward())
	check(ai.avoidance_active, "high closure triggers early avoidance at 1 km")
	ai._drive_throttle(1000.0)
	check(not ai.fm.boosting and ai.fm.throttle < 0.45, "avoidance reduces throttle through flight inputs")
	ai._lag_pos = ai.global_position + ai.forward() * 40.0
	ai._blend_safety(ai.forward())
	check(ai.global_position == position_before and ai.fm.velocity == velocity_before, "40 m pass never rewrites position or velocity")
	fixture.player.global_position = ai.global_position + ai.forward() * 40.0
	ai.set_scripted(true)
	ai.fm.speed = 0.0
	ai.fm.velocity = Vector3.ZERO
	ai._physics_process(1.0 / 60.0)
	check(ai.global_position.distance_to(position_before) < 5.0 and ai.global_position.distance_to(fixture.player.global_position) < 70.0, "full physics at 40 m has no hidden 80 m position floor")
	ai.set_scripted(false)
	# Target invalidation/reacquisition resets observation and burst.
	ai._target = null
	ai._tick_aim_error(0.016)
	check(ai.observed_target == null and not ai._burst_hold, "lost target clears observation and burst")
	fixture._spawn_enemies()
	await frames(3)
	check(fixture.enemy_nodes.size() == 2 and fixture.enemy_nodes[0] is Gustav, "N respawn creates fresh policy pair")
	await fixture._reset()
	await frames(3)
	check(fixture.enemy_nodes.size() == 2 and fixture.enemy_nodes[0] is Gustav and fixture.enemy_nodes[0].lock_evade_cooldown < 0.1, "F7 reset clears old policy state")
	fixture.simulation_mode = false
	fixture._spawn_enemies()
	await frames(3)
	check(not fixture.enemy_nodes[0] is Gustav and fixture.enemy_nodes[0].min_separation == fixture.ENEMY_MIN_SEPARATION, "Classic keeps default policy and separation")
	print("GUS001_RESULT %d PASS / %d FAIL" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)
