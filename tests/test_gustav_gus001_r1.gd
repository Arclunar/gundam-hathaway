extends Node
var fixture: Node3D
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("GUS001_R1 ", "PASS " if ok else "FAIL ", message)

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _ready() -> void:
	call_deferred("run")

func rounds(ai: BanditAI) -> Array:
	return fixture.projectiles.get_children().filter(func(p): return p is Projectile and p.shooter == ai and p.damage_type == Damage.Type.VULCAN)

func run() -> void:
	seed(8100)
	fixture = load("res://scenes/xi_testbed.tscn").instantiate()
	get_tree().root.add_child(fixture)
	get_tree().current_scene = fixture
	await frames(15)
	fixture.focus_free = true
	fixture.player.set_physics_process(false)
	for ai in fixture.enemy_nodes: ai.set_physics_process(false)
	for p in fixture.projectiles.get_children(): p.free()
	var ai: BanditAI = fixture.enemy_nodes[0]
	fixture.enemy_nodes[1].global_position = Vector3(-5000,3000,0)
	ai.global_transform = Transform3D(Basis.IDENTITY, Vector3(3000,3000,1000))
	ai._target = fixture.player
	var origin: Vector3 = ai.global_transform * ai._vulcan_muzzle_local((ai._gun_cycle + 1) % 2)
	fixture.player.global_position = origin + ai.forward()*700.0 + ai.right()*70.0
	ai._tick_aim_error(1.0)
	ai._lag_pos = fixture.player.global_position
	await frames(2)
	check(ai.gun_window(), "off-axis target inside cone is eligible without target snap")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = FlightBody.WORLD_LAYER
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4,4,4)
	collision.shape = shape
	blocker.add_child(collision)
	fixture.add_child(blocker)
	blocker.global_position = origin + ai.forward()*350.0
	await frames(2)
	check(ai.shot_clear(origin, ai._aim_pos()), "only actual boresight blocked: target LOS remains clear (old bug geometry)")
	check(not ai.gun_window(), "boresight world blocker rejects next gun round")
	var cycle: int = ai._gun_cycle
	var heat: float = ai.vulcan_heat
	ai.gun_cooldown = 0.0
	check(not ai.fire_gun(true, fixture.player) and rounds(ai).is_empty() and ai._gun_cycle == cycle and ai.gun_cooldown == 0.0 and ai.vulcan_heat == heat, "actual blocked fire_gun emits nothing and consumes no firing state")
	blocker.collision_layer = FlightBody.UNIT_LAYER
	await frames(2)
	check(not ai.fire_gun(true, fixture.player) and rounds(ai).is_empty(), "unit-only boresight blocker also prevents actual emission")
	blocker.collision_layer = FlightBody.WORLD_LAYER
	blocker.global_position = origin.lerp(ai._aim_pos(), 0.5)
	await frames(2)
	check(not ai.shot_clear(origin, ai._aim_pos()), "only target LOS blocked: old detection would reject")
	check(ai.gun_window(), "target-LOS-only blocker does not block actual boresight")
	# Read the animated muzzle immediately before the synchronous emission.
	var emission_origin: Vector3 = ai.global_transform * ai._vulcan_muzzle_local((ai._gun_cycle+1)%2)
	check(ai.fire_gun(true, fixture.player), "actual fire_gun accepts the clear boresight")
	var emitted := rounds(ai)
	check(emitted.size() == 1, "one accepted trigger creates exactly one vulcan projectile")
	if emitted.size() == 1:
		var p: Projectile = emitted[0]
		var angle := Ballistics.angle_off_boresight(ai.aim_forward(), p.direction)
		check(p.global_position.distance_to(emission_origin) < 0.01 and ai._gun_cycle == cycle + 1, "emission uses the checked next alternating muzzle (error %.4fm)" % p.global_position.distance_to(emission_origin))
		check(angle < 1.0 and Ballistics.angle_off_boresight(p.direction, ai._aim_pos()-origin) > 3.0, "real projectile retains boresight + original spread, not target attraction")
		var start := p.global_position
		await frames(ceili(400.0 / SuitProfile.vulcan_speed() * 60.0) + 2)
		check(is_instance_valid(p) and (p.global_position-start).dot(ai.forward()) > 400.0, "actual projectile passes the 350 m target-LOS-only obstacle")
	# The original cube spread plus the 1.5 m collision radius must be covered.
	for p in fixture.projectiles.get_children(): p.free()
	origin = ai.global_transform * ai._vulcan_muzzle_local((ai._gun_cycle+1)%2)
	blocker.global_position = origin + ai.forward()*600.0 + ai.right()*6.0
	await frames(2)
	check(ai.shot_clear(origin, origin+ai.forward()*ai.vulcan_check_range), "spread-edge obstacle misses zero-radius center ray")
	ai.gun_cooldown = 0.0
	check(not ai.fire_gun(true, fixture.player), "conservative spread/size envelope rejects edge obstacle")
	blocker.global_position = origin + ai.forward()*20.0
	await frames(2)
	check(not ai.gun_window(), "starting overlap in first swept sphere is blocked")
	blocker.queue_free()
	await frames(2)
	# Short real flight: actual testbed pair, 10 s, no old 90 s baseline resampling.
	fixture.player.global_position = Vector3(3000,1800,1500)
	fixture.player.fm.velocity = Vector3.ZERO
	fixture.player.require_window_focus = false
	fixture._spawn_enemies()
	var last: Array[Vector3] = []
	for enemy in fixture.enemy_nodes: last.append(enemy.global_position)
	var anomalous := 0
	var start_shots: int = fixture.enemy_shots
	var trace := FileAccess.open("res://work/gustav/r1/short_trace.jsonl", FileAccess.WRITE)
	for tick in 600:
		await frames(1)
		for i in 2:
			var enemy = fixture.enemy_nodes[i]
			var step: float = enemy.global_position.distance_to(last[i])
			if step > enemy.fm.velocity.length()/60.0+2.0: anomalous += 1
			last[i] = enemy.global_position
			if tick % 6 == 0: trace.store_line(JSON.stringify({"t":tick/60.0,"unit":i,"state":enemy.state_name(),"position":str(enemy.global_position),"step":step,"gun_shots":enemy.gun_shots,"rifle_shots":enemy.rifle_shots}))
	trace.close()
	check(fixture.enemy_nodes.all(func(e): return is_instance_valid(e) and e.alive), "10 s real testbed flight: both Gustavs alive")
	check(anomalous == 0, "10 s real testbed flight: no anomalous displacement")
	check(fixture.enemy_shots > start_shots, "10 s real testbed flight: enemies still fire")
	if DisplayServer.get_name() != "headless":
		fixture.chase.set_process(false)
		fixture.chase.set_physics_process(false)
		var enemy = fixture.enemy_nodes[0]
		var camera := fixture.get_viewport().get_camera_3d()
		camera.global_position = enemy.global_position + enemy.right()*85.0 + enemy.up()*35.0 + enemy.forward()*90.0
		camera.look_at(enemy.global_position,Vector3.UP)
		await RenderingServer.frame_post_draw
		fixture.get_viewport().get_texture().get_image().save_png("res://work/gustav/r1/short_run.png")
	print("GUS001_R1_RESULT %d PASS / %d FAIL" % [passed,failed])
	get_tree().quit(0 if failed == 0 else 1)
