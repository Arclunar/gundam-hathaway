extends RefCounted
## TEST-LAUNCH-001 in-scene verification hook invoked via --launch-verify.
const GustavAI := preload("res://scripts/ai/gustav_test_ai.gd")

static func run(host) -> void:
	var passed := 0
	var failed := 0
	var check := func(ok: bool, msg: String) -> void:
		if ok: passed += 1
		else: failed += 1
		print("LAUNCH_VERIFY ", "PASS " if ok else "FAIL ", msg)

	var cfg: Dictionary = host.launch_settings
	var expected_count: int = int(cfg.count)
	var expected_suit: int = int(cfg.suit)
	var expected_map: int = int(cfg.map)

	check.call(host.simulation_mode, "simulation_mode active")
	check.call(host.enemies_enabled, "enemies_enabled active")
	check.call(Game.active_map != null and Game.active_map.id == expected_map, "active map matches %s" % MapDef.by_id(expected_map).code)
	check.call(host.world != null and host.world.map != null and host.world.map.id == expected_map, "world map matches %s" % MapDef.by_id(expected_map).code)
	check.call(host.enemy_nodes.size() == expected_count, "enemy count == %d (got %d)" % [expected_count, host.enemy_nodes.size()])

	var min_enemy_sep := INF
	var min_player_sep := INF
	var expected_gustav := (expected_suit == SuitProfile.Id.GUSTAV00)
	for i in host.enemy_nodes.size():
		var ai = host.enemy_nodes[i]
		check.call(is_instance_valid(ai) and ai.alive, "enemy %d valid and alive" % i)
		check.call(ai.profile != null and ai.profile.id == expected_suit, "enemy %d suit matches %s" % [i, SuitProfile.by_id(expected_suit).display_name])
		var is_gus_ai := ai is GustavAI
		check.call(is_gus_ai == expected_gustav, "enemy %d GustavTestAI=%s (expected %s)" % [i, str(is_gus_ai), str(expected_gustav)])
		var base_suit := SuitProfile.by_id(expected_suit)
		if expected_gustav:
			check.call(absf(ai.profile.turn_scale - base_suit.turn_scale * host.GUSTAV_SPEED_FACTOR) < 0.01, "Gustav %d turn_scale slowed x0.6" % i)
			check.call(absf(ai.enemy_speed_mult - host.SIM_GUSTAV_SPEED_SCALE) < 0.001, "Gustav %d enemy_speed_mult == %.2f (got %.3f)" % [i, host.SIM_GUSTAV_SPEED_SCALE, ai.enemy_speed_mult])
		else:
			check.call(absf(ai.profile.turn_scale - base_suit.turn_scale) < 0.001, "non-Gustav %d turn_scale untouched" % i)
			check.call(absf(ai.enemy_speed_mult - host.SIM_ENEMY_SPEED_SCALE) < 0.001, "non-Gustav %d enemy_speed_mult == %.2f (got %.3f)" % [i, host.SIM_ENEMY_SPEED_SCALE, ai.enemy_speed_mult])
		var dp: float = ai.global_position.distance_to(host.player.global_position)
		min_player_sep = minf(min_player_sep, dp)
		for j in range(i + 1, host.enemy_nodes.size()):
			var dj: float = ai.global_position.distance_to(host.enemy_nodes[j].global_position)
			min_enemy_sep = minf(min_enemy_sep, dj)

	if expected_count > 0:
		check.call(min_player_sep > 500.0, "enemies spawn clear of player (min=%.1fm)" % min_player_sep)
	if expected_count > 1:
		check.call(min_enemy_sep > 25.0, "enemies do not overlap each other (min=%.1fm)" % min_enemy_sep)

	# Verify N respawn preserves selection
	var old_ids := []
	for ai in host.enemy_nodes: old_ids.append(ai.get_instance_id())
	host._spawn_enemies()
	await host._frames(3)
	check.call(host.enemy_nodes.size() == expected_count, "N respawn keeps count=%d" % expected_count)
	if expected_count > 0:
		check.call(host.enemy_nodes[0].profile.id == expected_suit, "N respawn keeps suit")
		check.call(host.enemy_nodes[0].get_instance_id() not in old_ids, "N respawn creates fresh enemies")

	# Verify F7 reset preserves map, suit, count
	await host._reset()
	await host._frames(5)
	check.call(Game.active_map != null and Game.active_map.id == expected_map, "F7 reset keeps map")
	check.call(host.enemy_nodes.size() == expected_count, "F7 reset keeps count=%d" % expected_count)
	if expected_count > 0:
		check.call(host.enemy_nodes[0].profile.id == expected_suit, "F7 reset keeps suit")
		check.call((host.enemy_nodes[0] is GustavAI) == expected_gustav, "F7 reset keeps AI policy")

	print("LAUNCH_VERIFY_RESULT ", passed, " PASS / ", failed, " FAIL")
	host.get_tree().quit(0 if failed == 0 else 1)
