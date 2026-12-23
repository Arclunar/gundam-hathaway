extends "res://scripts/melee/melee_smoke.gd"
## --melee-bench (windowed, dev only): same two suits, same spot, same camera, first apart and then held in a bind, so
## the cost of a parry is not mixed with where the fight happens to be. Prints which exchange part was slow.
func run(l) -> void:
	lab = l
	a = lab.player
	b = lab.foe
	pa = Puppet.new()
	pb = Puppet.new()
	a.auto_pilot = pa
	b.auto_pilot = pb
	Settings.first_person = false
	var sys = lab.melee
	var fa = sys.fighter(a)
	a.invincible = true
	b.invincible = true
	await maximise(lab)
	var v: Viewport = lab.get_viewport()
	print("MELEE_PERF view %s scale %.2f msaa %d, window %s mode %d vsync %d cap %d" % [Vector2i(v.get_texture().get_size()), v.scaling_3d_scale, v.msaa_3d, DisplayServer.window_get_size(), DisplayServer.window_get_mode(), DisplayServer.window_get_vsync_mode(), Engine.max_fps])
	await stage(60.0)
	await row("apart 60 m")
	for part in ["all", "no glare", "no lamp", "no sparks", "no blades", "no bounce", "no side view", "no cards"]:
		await stage(500.0)
		pa.tap = true
		pb.tap = true
		if not await until(func(): return fa.state == sys.S.BIND): print("MELEE_PERF no bind: %s / %s" % [sys.S.keys()[fa.state], sys.S.keys()[sys.fighter(b).state]])
		sys.bench_off = ["glare"] if part == "no glare" else []
		var pool = lab.get_viewport().get_node_or_null("BeamBounce")
		if pool != null: pool.visible = part != "no bounce"
		lab.melee_view.set_physics_process(part != "no side view")
		lab.hud._notify_layer.visible = part != "no cards"
		await row("bind, " + part, func():
			if fa.state != sys.S.BIND: return
			fa.bind.bar = 0.5
			fa.bind.limit = fa.bind.t + 5.0
			if is_instance_valid(fa.bind.glare):
				fa.bind.glare._lamp.visible = part != "no lamp"
				fa.bind.glare._sparks.visible = part != "no sparks"
			for f in [fa, sys.fighter(b)]: if f.pose.blade != null: f.pose.blade.visible = part != "no blades")
	sys.bench_off = []
	for i in 2:
		var t0 := Time.get_ticks_usec()
		lab._spawn_enemies()
		var t1 := Time.get_ticks_usec()
		await lab.get_tree().process_frame
		await lab.get_tree().process_frame
		print("MELEE_PERF respawn %d: %.0f ms + %.0f ms after" % [i, (t1 - t0) / 1000.0, (Time.get_ticks_usec() - t1) / 1000.0])
	lab.get_tree().quit()

## --melee-max: the window the user plays in (3840x2019 here); automated runs otherwise get 1600x900.
static func maximise(l) -> void:
	if "--melee-max" not in OS.get_cmdline_user_args(): return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	await l.get_tree().create_timer(1.0).timeout

func row(label: String, hold := Callable()) -> void:
	var ms: Array = []
	var gpu := 0.0
	var draws := 0
	var view: RID = lab.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	lab.melee.cost.clear()
	var last := Time.get_ticks_usec()
	var from := last
	while last - from < 3_200_000:
		await lab.get_tree().process_frame
		if hold.is_valid(): hold.call()
		var now := Time.get_ticks_usec()
		if now - from > 700_000:
			ms.append((now - last) / 1000.0)
			draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(view)
		else: lab.melee.cost.clear()
		last = now
	var sum := 0.0
	for m in ms: sum += m
	ms.sort()
	print("MELEE_PERF %-15s frame %.2f ms  gpu %.2f  draws %d  median %.2f  99%% %.1f  max %.1f  over 33 ms %d" % [label, sum / ms.size(), gpu / ms.size(), draws / ms.size(), ms[ms.size() / 2], ms[int(ms.size() * 0.99)], ms[-1], ms.filter(func(m): return m > 33.0).size()])
	for part in lab.melee.cost: print("MELEE_COST   %-16s %.3f ms per frame, %.3f ms per call" % [part, lab.melee.cost[part][0] / 1000.0 / ms.size(), lab.melee.cost[part][0] / 1000.0 / lab.melee.cost[part][1]])
