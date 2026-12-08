extends Node
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("GUS001_R2 ", "PASS " if ok else "FAIL ", message)

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	seed(8100)
	var fixture: Node3D = load("res://scenes/xi_testbed.tscn").instantiate()
	get_tree().root.add_child(fixture)
	get_tree().current_scene = fixture
	await frames(15)
	fixture.focus_free = true
	fixture.player.set_physics_process(false)
	for enemy in fixture.enemy_nodes: enemy.set_physics_process(false)
	for projectile in fixture.projectiles.get_children(): projectile.free()
	var ai: BanditAI = fixture.enemy_nodes[0]
	fixture.enemy_nodes[1].global_position = Vector3(-5000,3000,0)
	ai.global_transform = Transform3D(Basis.IDENTITY,Vector3(3000,3000,1000))
	fixture.player.global_position = ai.global_position + ai.forward()*700.0 + ai.right()*70.0
	ai._target = fixture.player
	ai._tick_aim_error(1.0)
	var sample := Projectile.new()
	var old_range := SuitProfile.vulcan_speed()*sample.lifetime
	var max_range := SuitProfile.vulcan_speed()*(sample.lifetime+0.2)
	var error := sqrt(3.0)*0.006
	var old_end_radius := sample.hit_radius() + old_range*error/(1.0-error)
	var half_box := 2.0
	# Near face beyond the OLD end sphere; far face within actual max flight.
	var distance := (old_range+old_end_radius+half_box+max_range-half_box)*0.5
	check(distance-half_box > old_range+old_end_radius and distance+half_box < max_range,
		"blocker is beyond old end sphere but inside real max reach: old %.2fm + radius %.2fm, box %.2f..%.2fm, max %.2fm" % [old_range,old_end_radius,distance-half_box,distance+half_box,max_range])
	check(is_equal_approx(ai.vulcan_check_range,max_range), "policy covers default lifetime plus full 0.2s randomized upper bound")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = FlightBody.WORLD_LAYER
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE*(half_box*2.0)
	collision.shape = box
	blocker.add_child(collision)
	fixture.add_child(blocker)
	# Freeze model pose too: subsequent checks use this actual next muzzle.
	var origin: Vector3 = ai.global_transform * ai._vulcan_muzzle_local((ai._gun_cycle+1)%2)
	blocker.global_position = origin + ai.aim_forward()*distance
	await frames(2)
	ai.vulcan_check_range = old_range
	ai.gun_cooldown = 0.0
	check(ai.gun_window(), "counterfactual old lifetime envelope misses the far blocker")
	check(ai.fire_gun(true,fixture.player), "counterfactual old range actually permits fire_gun")
	var rounds: Array = fixture.projectiles.get_children().filter(func(p): return p is Projectile and p.damage_type==Damage.Type.VULCAN and p.shooter==ai)
	check(rounds.size()==1 and rounds[0].speed==SuitProfile.vulcan_speed() and rounds[0].lifetime>=sample.lifetime and rounds[0].lifetime<=sample.lifetime+0.2, "old-range accepted round uses unchanged actual speed and randomized lifetime")
	for projectile in fixture.projectiles.get_children(): projectile.free()
	ai.vulcan_check_range = max_range
	ai.gun_cooldown = 0.0
	var cycle: int = ai._gun_cycle
	var heat: float = ai.vulcan_heat
	check(not ai.gun_window(), "upper-bound envelope detects the same far blocker")
	check(not ai.fire_gun(true,fixture.player) and fixture.projectiles.get_child_count()==0 and ai._gun_cycle==cycle and ai.gun_cooldown==0.0 and ai.vulcan_heat==heat, "real r2 fire_gun rejects with no projectile, cooldown, heat or cycle committed")
	sample.free()
	print("GUS001_R2_RESULT %d PASS / %d FAIL" % [passed,failed])
	get_tree().quit(0 if failed==0 else 1)
