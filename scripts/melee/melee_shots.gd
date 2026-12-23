extends RefCounted
## --melee-shots (windowed, dev only): stills of each melee phase from the side, for checking poses.
const Smoke := preload("res://scripts/melee/melee_smoke.gd")
func run(lab) -> void:
	var s = Smoke.new()
	s.lab = lab
	s.a = lab.player
	s.b = lab.foe
	s.pa = Smoke.Puppet.new()
	s.pb = Smoke.Puppet.new()
	s.a.auto_pilot = s.pa
	s.b.auto_pilot = s.pb
	Settings.first_person = false
	lab.out_dir = "res://work/melee/MEL-001/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(lab.out_dir))
	var sys = lab.melee
	var S = sys.S
	var fa = sys.fighter(s.a)
	var fb = sys.fighter(s.b)
	var pair := "%s_vs_%s" % [lab._my_suit().to_lower(), lab.foe_suit.to_lower()]
	sys.rng.seed = 3
	s.a.invincible = true
	s.b.invincible = true
	await s.stage(420.0)
	s.pa.tap = true
	await s.until(func(): return fa.state == S.DASH and fa.eta < 0.6)
	await shoot(lab, pair + "_dash_carry", [s.a])
	await s.until(func(): return fa.state == S.DASH and fa.eta < 0.3)
	await shoot(lab, pair + "_dash_windup", [s.a])
	s.pb.tap = true
	await s.until(func(): return fa.state == S.BIND, 2.0)
	if fa.state == S.BIND:
		var cuts: Array = sys.Moves.CROSS.keys() if fa.bind.same else [fa.bind.cut]
		for cut in cuts:
			if fa.state != S.BIND: break
			fa.bind.cut = cut
			fa.bind.t = 0.3
			fa.bind.bar = 0.55
			for i in 16: await lab.get_tree().physics_frame
			await shoot(lab, pair + "_bind_" + cut, [s.a, s.b])
		for bar in ([0.05, 0.95] if fa.state == S.BIND and fa.bind.same else []): # the weaker one is pressed back
			for i in 40:
				fa.bind.bar = bar
				fa.bind.t = 0.3
				await lab.get_tree().physics_frame
			await shoot(lab, pair + "_bind_bar_%d" % int(bar * 100), [s.a, s.b])
			lab.get_tree().paused = true
			await lab._shot(pair + "_bind_bar_%d_game_view" % int(bar * 100))
			lab.get_tree().paused = false
	await s.stage(420.0)
	s.pa.tap = true
	await s.until(func(): return fb.state == S.KNOCK, 4.0)
	for i in 8: await lab.get_tree().physics_frame
	await shoot(lab, pair + "_hit_knock", [s.a, s.b])
	await s.stage(420.0) # the bind as the player sees it
	s.pa.tap = true
	await s.until(func(): return fa.state == S.DASH and fa.eta < 0.3)
	s.pb.tap = true
	await s.until(func(): return fa.state == S.BIND and fa.bind.t > 0.5, 2.0)
	lab.get_tree().paused = true
	await lab._shot(pair + "_bind_game_view")
	lab.get_tree().paused = false
	for from in ["ahead", "behind"]: # the warning as the player sees it
		await s.stage(780.0)
		if from == "behind": s.a.dynamics.reset(s.a.dynamics.position, Basis(Vector3.UP, PI))
		for i in 40: await lab.get_tree().physics_frame
		s.pb.tap = true
		await s.until(func(): return fb.state == S.DASH and fb.eta < 0.9)
		lab.get_tree().paused = true
		await lab._shot(pair + "_alarm_" + from)
		lab.get_tree().paused = false
	print("MELEE_SHOTS_DONE ", pair)
	lab.get_tree().quit()

func shoot(lab, tag: String, who: Array) -> void:
	var c := Vector3.ZERO
	for u in who: c += u.global_position / who.size()
	var side: Vector3 = who[0].global_basis.x
	var span := 34.0
	if who.size() > 1: span += who[0].global_position.distance_to(who[1].global_position)
	var sun := DirectionalLight3D.new() # night map: light the stills only
	sun.light_energy = 0.7
	lab.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, side - who[0].global_basis.z * 0.4 - Vector3.UP * 0.5)
	await lab._paused_side_shot(tag, c, (-side - who[0].global_basis.z * 0.25 + Vector3.UP * 0.2).normalized(), Vector3.UP, span)
	if who.size() > 1 or "windup" in tag: await lab._paused_side_shot(tag + "_front", c, (-side * 0.55 - who[0].global_basis.z + Vector3.UP * 0.35).normalized(), Vector3.UP, span)
	for u in who if "bind" in tag or "windup" in tag else []:
		var p = lab.melee.fighter(u).pose.palm
		await lab._paused_side_shot(tag + "_arm_" + str(u.name).to_lower(), p, (-u.global_basis.x - u.global_basis.z * 0.5 + Vector3.UP * 0.3).normalized(), Vector3.UP, 22.0)
	sun.queue_free()
