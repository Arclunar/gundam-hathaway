extends RefCounted
## --melee-war (windowed, dev only): immersive fight with the K autopilot on. Counts exchanges and frame times, those with a
## melee going on apart from the rest. --melee-war-off runs the same fight without any melee, for the comparison.
const SECONDS := 100.0 # --melee-secs N changes it

func run(front) -> void:
	var tb = front.tb
	var tree: SceneTree = tb.get_tree()
	for i in 3000:
		await tree.process_frame
		if is_instance_valid(tb.player) and tb.hud != null and not tb.resetting and tb.player.controls_enabled: break
	Settings.first_person = false
	if DisplayServer.get_name() != "headless": await preload("res://scripts/melee/melee_bench.gd").maximise(tb)
	seed(7)
	tb._set_pilot(true)
	var sys = front.melee
	var book: Array[String] = [] # printed at the end: every print costs the frame about 5 ms on Windows
	var log_ := func(text: String): book.append("MELEE_WAR %6.1f s  %s" % [front.brain._clock, text])
	var who := func(u): return "%s%s" % [u.name, "(player)" if u == tb.player else ""]
	sys.struck.connect(func(a, b): 
		var had: float = b.hp
		await tree.physics_frame # the signal comes before the damage
		if is_instance_valid(b): log_.call("hit %s -> %s hull %d -> %d of %d%s" % [who.call(a) if is_instance_valid(a) else "?", who.call(b), had, b.hp, b.max_hp, "" if b.alive else ", shot down"]))
	sys.clashed.connect(func(a, b): log_.call("parry %s / %s" % [who.call(a), who.call(b)]))
	sys.missed.connect(func(a): log_.call("miss %s" % who.call(a)))
	sys.bind_ended.connect(func(_a, _b, why): log_.call("bind over: %s" % why))
	var view: RID = tb.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await tree.create_timer(6.0).timeout
	print("MELEE_FILM from frame ", Engine.get_process_frames())
	var rows := {} # name -> [frame ms, gpu ms, physics ms]
	var most := 0
	var t := 0.0
	var args := OS.get_cmdline_user_args()
	var secs := float(args[args.find("--melee-secs") + 1]) if "--melee-secs" in args else SECONDS
	var last := Time.get_ticks_usec()
	var note := 0.0
	var foes := [] # awake enemy suits, awake boards, suits within 3 km of the player, every 10 s
	var states := {} # Fighter -> state last frame
	while t < secs:
		await tree.process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		t += tb.get_process_delta_time()
		var fighting := 0
		for f in sys.fighters.values():
			fighting += int(f.state != sys.S.IDLE)
			var before: int = states.get(f, 0)
			if f.state == before: continue
			states[f] = f.state
			if f.state == sys.S.DASH: log_.call("dash %s -> %s from %d m%s" % [who.call(f.unit), who.call(f.foe), f.unit.global_position.distance_to(f.foe.global_position), ", on a board" if f.foe.has_pedal() or f.foe.is_carried() else ""])
			elif f.state == sys.S.GUARD: log_.call("guard %s" % who.call(f.unit))
			elif before == sys.S.DASH and f.state == sys.S.IDLE: log_.call("dash of %s cut short, alive %s" % [who.call(f.unit), f.unit.alive])
		most = maxi(most, fighting)
		var mine = sys.fighter(tb.player) if is_instance_valid(tb.player) else null
		var kind := "player in melee" if mine != null and mine.state != sys.S.IDLE else ("others in melee" if fighting > 0 else "no melee")
		if not rows.has(kind): rows[kind] = [[], [], []]
		rows[kind][0].append(ms)
		rows[kind][1].append(RenderingServer.viewport_get_measured_render_time_gpu(view))
		rows[kind][2].append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		if ms > 33.0 and Engine.get_write_movie_path() == "": log_.call("HITCH %.1f ms, %s" % [ms, kind])
		if t >= note and is_instance_valid(tb.player): # where everybody is, to see why nobody closes in
			note += 10.0
			var near: Array = sys.fighters.keys().filter(func(u): return u != tb.player and u.alive)
			var far := func(u) -> int: return int(u.global_position.distance_to(tb.player.global_position))
			near.sort_custom(func(x, y): return far.call(x) < far.call(y))
			var pilot = tb.player.auto_pilot
			# from the game's own list: with --melee-war-off nobody is enlisted
			var awake: Array = Game.live_hostiles_of(tb.player).filter(func(u): return u.can_process())
			var boards := awake.filter(func(u): return u.has_meta("sfs")).size() # a flight board counts as a hostile unit too
			foes.append([awake.size() - boards, boards, awake.filter(func(u): return far.call(u) < 3000 and not u.has_meta("sfs")).size()])
			log_.call("player %s, height %d m, hull %.0f%%, target %s" % [pilot.state if pilot != null else "-", int(tb.player.global_position.y), tb.player.hp_ratio() * 100.0, pilot.target.name if pilot != null and is_instance_valid(pilot.target) else "none"])
			for u in near.slice(0, 7):
				var foe = u.get("_target") if u is BanditAI else (u.auto_pilot.target if u.auto_pilot != null else null)
				book.append("MELEE_WAR_NEAR  %s %d m, %s%s%s%s, target %s, height %d" % [u.name, far.call(u), "enemy" if u.is_hostile_to(tb.player) else "ally", ", board" if u.has_pedal() or u.is_carried() else "", ", scripted" if u.get("scripted") else "", ", asleep" if not u.can_process() else "", foe.name if is_instance_valid(foe) else "none", int(u.global_position.y)])
		if is_instance_valid(tb.player) and not tb.player.alive: break
	print("\n".join(PackedStringArray(book)))
	print("MELEE_WAR done %.0f s: hits %d parries %d misses %d, up to %d suits at once, %d enlisted, kills %d (allies %d)" % [t, sys.hits, sys.clashes, sys.misses, most, sys.fighters.size(), tb.total_kills, tb.ally_kills])
	var sum := func(i): return foes.reduce(func(x, y): return x + y[i], 0.0) / maxf(foes.size(), 1.0)
	print("MELEE_WAR_FOES awake on average: suits %.1f, boards %.1f, suits within 3 km %.1f, over time %s" % [sum.call(0), sum.call(1), sum.call(2), foes])
	for kind in rows:
		var mean := func(a): return a.reduce(func(x, y): return x + y, 0.0) / a.size()
		var sorted: Array = rows[kind][0].duplicate()
		sorted.sort()
		print("MELEE_WAR_PERF %-16s frames %5d  frame %.2f ms  95%% %.1f  99%% %.1f  max %.1f  gpu %.2f  physics %.2f" % [kind, sorted.size(), mean.call(rows[kind][0]), sorted[int(sorted.size() * 0.95)], sorted[int(sorted.size() * 0.99)], sorted[-1], mean.call(rows[kind][1]), mean.call(rows[kind][2])])
	tree.quit()
