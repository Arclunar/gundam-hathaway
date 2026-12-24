extends RefCounted
## --melee-smoke: rule checks on two real suits, commands injected through the pilot slot. Run once per suit pair.
class Puppet:
	extends RefCounted
	var state := "测试"
	var cmd := preload("res://scripts/simulation/control_command.gd").new()
	var tap := false
	var move := Vector3.ZERO
	var boost := false
	func sample(_p, _dt, _sim := true):
		var c = preload("res://scripts/simulation/control_command.gd").new()
		c.tick_id = Engine.get_physics_frames()
		c.saber_pressed = tap
		tap = false
		c.translation = move
		c.boost = boost
		c.brake = move == Vector3.ZERO
		return c
var lab
var a
var b
var pa: Puppet
var pb: Puppet
var bad := 0

func check(ok: bool, text: String) -> void:
	if not ok: bad += 1
	print("  MELEE %s %s" % ["PASS" if ok else "FAIL", text])

func stage(dist := 500.0) -> void:
	for u in [a, b]:
		lab.melee._enter(lab.melee.fighter(u), 0)
		lab.melee.fighter(u).safe = 0.0
		lab.melee.fighter(u).late = 0.0
		u._stagger_timer = 0.0
		u.max_hp = 1000.0
		u.hp = 1000.0
	a.dynamics.reset(Vector3(3000, 1800, 1500), Basis.IDENTITY)
	b.dynamics.reset(Vector3(3000, 1800, 1500 - dist), Basis(Vector3.UP, PI))
	a.global_position = a.dynamics.position
	b.global_position = b.dynamics.position
	for p in [pa, pb]:
		p.move = Vector3.ZERO
		p.boost = false
		p.tap = false
	a.lock.select_target(b)
	b.lock.select_target(a)
	await lab.get_tree().physics_frame

func until(done: Callable, limit := 6.0) -> bool:
	for i in int(limit * 60.0):
		if done.call(): return true
		await lab.get_tree().physics_frame
	return false

func run(testbed) -> void:
	lab = testbed
	a = lab.player
	b = lab.foe
	pa = Puppet.new()
	pb = Puppet.new()
	a.auto_pilot = pa
	b.auto_pilot = pb
	var sys = lab.melee
	var S = sys.S
	var fa = sys.fighter(a)
	var fb = sys.fighter(b)
	var a_big: bool = sys.is_big(a)
	var b_big: bool = sys.is_big(b)
	print("MELEE_SMOKE %s vs %s" % [a.profile.display_name, b.profile.display_name])
	if a_big != b_big: (b if a_big else a).invincible = true # a hit would destroy it: tried last, in 9
	sys.rng.seed = 7
	sys.refused.connect(func(u, text): print("    refused %s: %s" % [u.name, text]))
	sys.missed.connect(func(u):
		var m = sys.fighter(u)
		print("    missed %s: t %.2f gap %.1f need %.1f foe %s safe %.2f track off %.1f" % [u.name, m.t, u.global_position.distance_to(m.foe.global_position), sys.strike_distance(u, m.foe) + sys.REACH_SLACK, S.keys()[sys.fighter(m.foe).state], sys.fighter(m.foe).safe, m.track_pos.distance_to(m.foe.global_position)]))
	# 1 nobody answers
	await stage()
	pa.tap = true
	check(await until(func(): return fb.state == S.KNOCK), "unanswered dash hits")
	var share: float = sys.DMG_SAME if a_big == b_big else (sys.DMG_BIG_TO_SMALL if a_big else sys.DMG_SMALL_TO_BIG)
	if not b.invincible: check(absf(b.hp - 1000.0 * (1.0 - share)) < 1.0, "damage %.0f of 1000 (hp %.1f)" % [1000.0 * share, b.hp])
	var d0: float = a.global_position.distance_to(b.global_position)
	await until(func(): return fb.state == S.IDLE)
	check(a.global_position.distance_to(b.global_position) > d0 + 100.0, "loser knocked back %.0f m" % (a.global_position.distance_to(b.global_position) - d0))
	# 2 timed guard
	await stage()
	pa.tap = true
	await until(func(): return fa.state == S.DASH and fa.eta < 0.3)
	pb.tap = true
	if a_big and not b_big:
		var held: bool = await until(func(): return fb.state in [S.BIND, S.KNOCK])
		check(held, "big on small: parry judged (%s)" % ("held" if fb.state == S.BIND else "smashed"))
	else:
		check(await until(func(): return fa.state == S.BIND and fb.state == S.BIND, 2.0), "timed guard -> bind")
	if fa.state == S.BIND:
		var gaps: Array[float] = []
		for i in 30:
			await lab.get_tree().process_frame
			for f in [fa, fb]: if f.pose != null and f.pose.contact_w > 0.99:
				var rel: Vector3 = f.bind.contact - f.pose.palm
				gaps.append((rel - f.pose.blade_dir * rel.dot(f.pose.blade_dir)).length() + maxf(rel.length() - f.unit.profile.saber_blade_front - 1.5, 0.0) + (0.0 if rel.dot(f.pose.blade_dir) > 0.0 else 10.0))
		check(not gaps.is_empty() and gaps.max() < 1.0, "both blades meet at the contact point (worst %.2f m, %d samples)" % [gaps.max() if not gaps.is_empty() else -1.0, gaps.size()])
		if a_big == b_big:
			var ha: float = a.hp
			for i in 240:
				if fa.state != S.BIND: break
				if i % 5 == 0: pb.tap = true
				await lab.get_tree().physics_frame
			check(fa.state == S.KNOCK and a.hp < ha, "defender out-presses the first attacker")
		elif a_big:
			var t0: float = fa.bind.t
			check(await until(func(): return fb.state != S.BIND, 1.2) and t0 < 1.0, "small one is overrun or lasts within 1 s (%s)" % S.keys()[fb.state])
		else:
			check(await until(func(): return fa.state == S.KNOCK, 2.5), "small attacker that stays in the bind loses")
	# 3 first attacker's edge with nobody pressing
	if a_big == b_big:
		await stage()
		pa.tap = true
		await until(func(): return fa.state == S.DASH and fa.eta < 0.3)
		pb.tap = true
		check(await until(func(): return fb.state == S.KNOCK, 8.0), "nobody presses: first attacker wins the bar")
	# 4 break off, then a second dash that is not answered
	var bound := false
	for attempt in 12: # big on small may smash the parry
		await stage()
		pa.tap = true
		await until(func(): return fa.state == S.DASH and fa.eta < 0.3)
		pb.tap = true
		await until(func(): return fa.state in [S.BIND, S.FOLLOW], 2.0)
		if fa.state == S.BIND:
			bound = true
			break
	var quick = fa if not a_big or a_big == b_big else fb
	var qp: Puppet = pa if quick == fa else pb
	var other = fb if quick == fa else fa
	qp.move = Vector3(0, 0, 1)
	check(bound and await until(func(): return quick.state == S.BREAK, 1.0), "hold back breaks off")
	qp.move = Vector3.ZERO
	await until(func(): return quick.state == S.IDLE, 2.0)
	var hp0: float = other.unit.hp
	qp.tap = true
	check(await until(func(): return other.state == S.KNOCK, 4.0) and other.unit.hp < hp0, "second dash after the break-off hits an unready foe")
	# 5 guard too early
	await stage()
	pa.tap = true
	await until(func(): return fa.state == S.DASH and fa.eta < 0.9)
	pb.tap = true
	check(await until(func(): return fb.state == S.KNOCK, 3.0), "guard pressed too early fails")
	# 6 velocity change in the last part of the dash
	var dodged := 0
	for side in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)]:
		await stage(650.0)
		pa.tap = true
		await until(func(): return fa.state == S.DASH and fa.eta < 0.95)
		pb.move = side
		pb.boost = true
		await until(func(): return fa.state in [S.MISS, S.FOLLOW], 3.0)
		print("    dodge %s -> %s, %.0f m" % [side, S.keys()[fa.state], a.global_position.distance_to(b.global_position)])
		dodged += int(fa.state == S.MISS)
	check(dodged >= 2, "hard sidestep makes the attacker miss (%d/3)" % dodged)
	# 6b a target running away at flight-board speed is not caught
	await stage(500.0)
	pa.tap = true
	var fastest := [0.0]
	var out := await until(func():
		b.dynamics.linear_velocity = Vector3(0, 0, -1000)
		fastest[0] = maxf(fastest[0], a.dynamics.linear_velocity.length())
		return fa.state in [S.MISS, S.FOLLOW], 5.0)
	check(out and fa.state == S.MISS and fastest[0] <= lab.melee.DASH_TOP + 1.0, "a target at 1000 m/s outruns the dash (%s, attacker up to %.0f m/s)" % [S.keys()[fa.state], fastest[0]])
	# 7 steady flight does not dodge
	await stage(650.0)
	b.dynamics.linear_velocity = Vector3(120, 0, 0)
	pb.move = Vector3(0.0, 0, 0)
	pa.tap = true
	await until(func(): return fa.state in [S.MISS, S.FOLLOW], 4.0)
	print("    coasting target -> %s" % S.keys()[fa.state])
	# the player is warned of an incoming dash, and the panel that says so has a size to draw on
	await stage(650.0)
	pb.tap = true
	await until(func(): return fb.state == S.DASH, 1.0)
	await lab.get_tree().process_frame
	await lab.get_tree().process_frame
	check(lab.alarm_threat_active() and lab.hud.notify.cards.any(func(c): return c.key == "melee_alarm") and lab.melee_hud.size.x > 100.0, "enemy dash raises the melee alarm (panel %s)" % lab.melee_hud.size)
	# a guard raised while manoeuvring still parries
	await stage(650.0)
	pa.tap = true
	await until(func(): return fa.state == S.DASH and fa.eta < 0.8)
	pb.move = Vector3(1, 0, 0)
	pb.boost = true
	await until(func(): return fa.eta < 0.35)
	pb.tap = true
	await until(func(): return fa.state != S.DASH, 3.0)
	check(fa.state == S.BIND or (a_big and not b_big and fb.state == S.KNOCK), "guard while manoeuvring parries (%s)" % S.keys()[fa.state])
	# 8 both dash
	await stage(700.0)
	pa.tap = true
	pb.tap = true
	await until(func(): return fa.state != S.DASH and fa.state != S.IDLE, 3.0)
	check(fa.state == S.BIND or (a_big != b_big and S.KNOCK in [fa.state, fb.state]), "head-on dashes clash (%s / %s)" % [S.keys()[fa.state], S.keys()[fb.state]])
	# 9 a big suit's hit destroys a small one, full hull and shield up
	if a_big and not b_big:
		await stage()
		b.invincible = false
		b.shield_up = true
		pa.tap = true
		check(await until(func(): return not is_instance_valid(b) or not b.alive), "a big suit's hit destroys the small one")
	print("MELEE_SMOKE_RESULT %s (%d failed)" % ["OK" if bad == 0 else "FAIL", bad])
	lab.get_tree().quit(1 if bad else 0)
