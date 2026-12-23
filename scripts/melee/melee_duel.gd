extends RefCounted
## --melee-duel (windowed, dev only): both suits on AI for 40 s in the normal game camera. Frame, CPU and GPU times are
## kept apart by what the player's saber is doing, so the melee cost shows against the same fight without it.
## Also what the demo video records.
const SECONDS := 40.0
func run(lab) -> void:
	Settings.first_person = false
	await preload("res://scripts/melee/melee_bench.gd").maximise(lab)
	print("MELEE_PERF window %s, rendered %s" % [DisplayServer.window_get_size(), view_size(lab)])
	lab._set_pilot(true)
	var tree: SceneTree = lab.get_tree()
	var view: RID = lab.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await tree.create_timer(2.0).timeout
	var S = lab.melee.S
	var rows := {} # phase -> [frame ms, gpu ms]
	var t := 0.0
	var slow := 15.5 if DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED else 22.0 # past one refresh
	var steps := Engine.get_physics_frames()
	var nodes := tree.get_node_count()
	var last := Time.get_ticks_usec()
	var filming := "--write-movie" in OS.get_cmdline_args() or Engine.get_write_movie_path() != ""
	var down := 0.0 # filming: stay on the wreck for a moment
	print("MELEE_FILM from frame ", Engine.get_process_frames())
	while t < SECONDS:
		await tree.process_frame
		var now := Time.get_ticks_usec()
		var phase: String = S.keys()[lab.melee.fighter(lab.player).state]
		if not rows.has(phase): rows[phase] = [PackedFloat32Array(), PackedFloat32Array()]
		rows[phase][0].append((now - last) / 1000.0)
		rows[phase][1].append(RenderingServer.viewport_get_measured_render_time_gpu(view))
		if now - last > 1000.0 * slow: print("MELEE_HITCH %.1f ms (gpu %.1f, process %.1f, physics %.1f, steps %d, new nodes %d) at %.2f s, %s / foe %s" % [(now - last) / 1000.0, rows[phase][1][-1], Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Engine.get_physics_frames() - steps, tree.get_node_count() - nodes, t, phase, S.keys()[lab.melee.fighter(lab.foe).state] if lab.melee.fighter(lab.foe) != null else "-"])
		steps = Engine.get_physics_frames()
		nodes = tree.get_node_count()
		last = now
		t += lab.get_process_delta_time()
		var over: bool = not is_instance_valid(lab.foe) or not lab.foe.alive or not lab.player.alive
		down = down + lab.get_process_delta_time() if over else 0.0
		if not over or (filming and down < (3.0 if lab.player.alive else 0.5)): continue
		if not lab.player.alive: break
		lab._spawn_enemies()
	print("MELEE_DUEL %s vs %s: %.0f s, hits %d parries %d misses %d kills %d" % [lab._my_suit(), lab.foe_suit, t, lab.melee.hits, lab.melee.clashes, lab.melee.misses, lab.total_kills])
	for phase in rows:
		var ms: Array = Array(rows[phase][0])
		var gpu: Array = Array(rows[phase][1])
		var add := func(a, b): return a + b
		var mean: float = ms.reduce(add, 0.0) / ms.size()
		var gpu_mean: float = gpu.reduce(add, 0.0) / gpu.size()
		ms.sort()
		print("MELEE_PERF %-7s frames %5d  frame %.2f ms  gpu %.2f ms  99%% %.1f  max %.1f  over 33 ms %d" % [phase, ms.size(), mean, gpu_mean, ms[int(ms.size() * 0.99)], ms[-1], ms.filter(func(m): return m > 33.0).size()])
	tree.quit()

static func view_size(lab) -> Vector2i: # what the GPU really holds; get_texture().get_size() reports a scaled number
	return lab.get_viewport().get_texture().get_image().get_size()
