extends RefCounted
## PERF (12-10 user, measure only): which work makes the Simulation testbed slow.
## One scripted fight (2 Gustav live AI, Xi fires F salvos / rifle / vulcan, all invincible) runs in phases.
## Each phase samples frame time (process / physics / render-side via FPS) and live counts, then an A/B pass
## turns one group's processing off for a few seconds and reports the physics/process time it saved.
## Output: work/perf/perf_probe_summary.txt (+ printed PERF lines).

const PHASE_S := 6.0

static func run(tb: Node) -> void:
	var player = tb.player
	player.invincible = true
	player.infinite_ammo = true
	for e in tb.enemy_nodes: e.invincible = true
	var lines: Array[String] = []
	var tree: SceneTree = tb.get_tree()
	await _settle(tree, 2.0)
	var hud_only := "--perf-hud-only" in OS.get_cmdline_user_args()
	if "--perf-cold" in OS.get_cmdline_user_args(): # 12-10: where do the first-use spikes come from (cold start)
		lines.append_array(await _physics_breakdown(tb, PHASE_S, false))
		lines.append_array(await _physics_breakdown(tb, PHASE_S, true))
		for l in lines: print("PERF ", l)
		tree.quit(0)
		return
	lines.append(_row("idle (no fire)", await _sample(tb, PHASE_S, false)))
	if hud_only: # 12-10 HUD 优化前后对比截图（悬停待机，同一时刻的驾驶舱画面）
		await RenderingServer.frame_post_draw
		tb.get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/perf/hud_perf/hud_perf_cockpit_idle_%s.png" % ("after" if "--perf-after" in OS.get_cmdline_user_args() else "before")))
	lines.append(_row("combat (salvos + rifle + vulcan)", await _sample(tb, PHASE_S, true)))
	lines.append(_row("combat again (warm: first-use costs gone)", await _sample(tb, PHASE_S, true)))
	if not hud_only: lines.append_array(await _physics_breakdown(tb, PHASE_S))
	# A/B: switch one group off during combat, compare against the combat row.
	var groups := {
		"enemy AI + flight (both Gustav)": func(on: bool) -> void:
			for e in tb.enemy_nodes:
				if is_instance_valid(e): e.set_physics_process(on),
		"player physics (Xi sim)": func(on: bool) -> void: player.set_physics_process(on),
		"missiles in flight": func(on: bool) -> void:
			for m in tree.get_nodes_in_group("missiles"): m.set_physics_process(on),
		"projectiles (beams / vulcan)": func(on: bool) -> void:
			for p in tb.projectiles.get_children():
				if p is Projectile: p.set_physics_process(on),
		"HUD / UI (_process)": func(on: bool) -> void: tb.hud.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED,
		"particles (GPUParticles3D)": func(on: bool) -> void:
			for p in tb.find_children("*", "GPUParticles3D", true, false): p.visible = on,
	}
	# 12-10 HUD 拆分（美术师）：hud.perf_off 里的键 = 跳过那一块（见 hud.gd / cockpit_3d.gd 等的 perf_off 检查）。
	for k in ["hud_draw", "cockpit3d", "panorama", "xi_cabin", "xi_atlas", "magnifier", "aim_markers", "readouts", "tapes", "notify", "radar", "ro_speed", "ro_altitude", "ro_health", "ro_weapons", "ro_wblock", "ro_contacts"]:
		groups["HUD part: " + k] = func(on: bool) -> void:
			if on: tb.hud.perf_off.erase(k)
			else: tb.hud.perf_off[k] = true
	if "--perf-hud-only" in OS.get_cmdline_user_args(): # 只跑 HUD 拆分（省时间）
		for name in groups.keys():
			if not (name.begins_with("HUD") or name.begins_with("HUD part")): groups.erase(name)
	for name in groups:
		groups[name].call(false)
		var s: Dictionary = await _sample(tb, PHASE_S * 0.6, true, groups[name])
		groups[name].call(true)
		lines.append(_row("combat WITHOUT " + name, s))
	var out := ProjectSettings.globalize_path("res://work/perf/perf_probe_summary.txt" if not "--perf-hud-only" in OS.get_cmdline_user_args() else "res://work/perf/hud_perf/hud_perf_probe_summary_%s.txt" % ("after" if "--perf-after" in OS.get_cmdline_user_args() else "before"))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	for l in lines: print("PERF ", l)
	print("PERF_RESULT done -> ", out)
	tree.quit(0)

## Physics breakdown during combat: each node's _physics_process is taken over and called from
## SceneTree.physics_frame with a timer (same per-tick work, only the call order among nodes changes).
## Plus micro-timings of the suspected Gustav/Xi queries, and physics ticks per rendered frame.
static func _physics_breakdown(tb: Node, seconds: float, fire := true) -> Array[String]:
	var spikes: Array[String] = []
	var t_start := Time.get_ticks_msec()
	var tree: SceneTree = tb.get_tree()
	var player = tb.player
	var acc := {} # bucket -> [usec, calls]
	var owned := [] # [node, bucket, instance_id]; untyped (enemy_nodes is a typed array)
	var seen := {} # instance_id -> true
	var enemies := [] # untyped copy: `in` on the typed enemy_nodes errors for non-CharacterBody3D
	for e in tb.enemy_nodes: enemies.append(e)
	var bucket_of := func(n: Node) -> String:
		if n == player: return "Xi player _physics_process"
		if n in enemies: return "Gustav _physics_process (per both)"
		if n is Projectile: return "projectiles (all)"
		if n is Missile: return "missiles (all)"
		if n.is_in_group("flak_shells"): return "flak shells (all)"
		return ""
	var take := func() -> void:
		var cands: Array = [player] + enemies + tb.projectiles.get_children() + tree.get_nodes_in_group("missiles")
		for n in cands:
			if not is_instance_valid(n) or seen.has(n.get_instance_id()) or not n.is_physics_processing(): continue
			var b: String = bucket_of.call(n)
			if b == "": continue
			n.set_physics_process(false)
			seen[n.get_instance_id()] = true
			owned.append([n, b, n.get_instance_id()])
	var tick := func() -> void:
		take.call()
		var dt := tb.get_physics_process_delta_time()
		for e in owned.duplicate():
			var n = instance_from_id(e[2])
			if n == null or n.is_queued_for_deletion() or not n.is_inside_tree():
				owned.erase(e)
				continue
			var t := Time.get_ticks_usec()
			n._physics_process(dt)
			var a: Array = acc.get(e[1], [0, 0])
			var took := Time.get_ticks_usec() - t
			if took > 4000 and spikes.size() < 40: spikes.append("  spike t=%.2fs %s %.1f ms" % [(Time.get_ticks_msec() - t_start) / 1000.0, e[1], took / 1000.0])
			a[0] += took
			a[1] += 1
			acc[e[1]] = a
	tree.physics_frame.connect(tick)
	var ph0 := Engine.get_physics_frames()
	var s: Dictionary = await _sample(tb, seconds, fire)
	var ticks := Engine.get_physics_frames() - ph0
	tree.physics_frame.disconnect(tick)
	for e in owned:
		var n = instance_from_id(e[2])
		if n != null: n.set_physics_process(true)
	var out: Array[String] = [_row(("combat" if fire else "idle") + ", physics timed per node", s)]
	out.append_array(spikes)
	out.append("  physics ticks %d over %.1f s = %.2f ticks per rendered frame" % [ticks, seconds, float(ticks) / maxf(s["fps"] * seconds, 1.0)])
	for b in acc:
		out.append("  %-40s %7.3f ms per physics tick (%d calls, %.1f us/call)" % [b, acc[b][0] / 1000.0 / maxf(ticks, 1), acc[b][1], float(acc[b][0]) / maxf(acc[b][1], 1)])
	# Micro-timings on live units (read-only queries; repeated N times, mean per call).
	var g = null
	for e in tb.enemy_nodes:
		if is_instance_valid(e) and e.alive and is_instance_valid(e.observed_target): g = e
	if g != null:
		var o: Vector3 = g.global_transform * g._vulcan_muzzle_local(0)
		var c: Vector3 = (g._aim_pos() - o).normalized()
		out.append(_micro("Gustav vulcan_path_clear (8 sweeps)", func(): g.vulcan_path_clear(o, c)))
		out.append(_micro("Gustav gun_window", func(): g.gun_window()))
		out.append(_micro("Gustav shot_clear (1 ray)", func(): g.shot_clear(o, g._aim_pos())))
		out.append(_micro("Gustav suppression scan (delta 0)", func(): g._tick_suppression_reaction(0.0)))
		out.append(_micro("Gustav incoming_missiles", func(): g.incoming_missiles()))
	out.append(_micro("Xi targeting.update", func(): player.targeting.update(player, false)))
	out.append(_micro("Xi _refresh_threats", func(): player._refresh_threats()))
	out.append(_micro("Xi _publish_telemetry", func(): player._publish_telemetry()))
	return out

static func _micro(label: String, f: Callable, n := 200) -> String:
	var t := Time.get_ticks_usec()
	for i in n: f.call()
	return "  micro %-38s %7.1f us/call" % [label, float(Time.get_ticks_usec() - t) / n]

static func _settle(tree: SceneTree, s: float) -> void:
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end: await tree.process_frame

## Averages over `seconds`; `fire` drives the Xi weapons; `reapply_off` keeps newly spawned nodes off.
static func _sample(tb: Node, seconds: float, fire: bool, reapply_off: Callable = Callable()) -> Dictionary:
	var tree: SceneTree = tb.get_tree()
	var player = tb.player
	var frames := 0
	var proc := 0.0
	var phys := 0.0
	var worst_ms := 0.0
	var peak := {"nodes": 0, "missiles": 0, "particles": 0, "lights": 0, "audio": 0, "draw": 0}
	var t0 := Time.get_ticks_usec()
	var last := t0
	var next_salvo := 0.0
	while Time.get_ticks_usec() - t0 < int(seconds * 1e6):
		var el := (Time.get_ticks_usec() - t0) / 1e6
		if fire:
			player.input_adapter.primary = true
			player.input_adapter.side_held = true # vulcan (12-18: key 2 = flak)
			if el >= next_salvo:
				player.input_adapter.missile_salvo_edge = true
				next_salvo += 1.5
		if reapply_off.is_valid(): reapply_off.call(false)
		await tree.process_frame
		var now := Time.get_ticks_usec()
		worst_ms = maxf(worst_ms, (now - last) / 1000.0)
		last = now
		frames += 1
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		if frames % 10 == 0:
			peak["nodes"] = maxi(peak["nodes"], int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
			peak["missiles"] = maxi(peak["missiles"], tree.get_nodes_in_group("missiles").size())
			peak["particles"] = maxi(peak["particles"], tb.find_children("*", "GPUParticles3D", true, false).size())
			peak["lights"] = maxi(peak["lights"], tb.find_children("*", "Light3D", true, false).size())
			peak["audio"] = maxi(peak["audio"], tb.find_children("*", "AudioStreamPlayer3D", true, false).size())
			peak["draw"] = maxi(peak["draw"], int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	player.input_adapter.primary = false
	player.input_adapter.side_held = false
	var wall := (Time.get_ticks_usec() - t0) / 1e6
	return {"fps": frames / wall, "frame_ms": wall * 1000.0 / frames, "worst_ms": worst_ms,
		"process_ms": proc / frames * 1000.0, "physics_ms": phys / frames * 1000.0, "peak": peak}

static func _row(label: String, s: Dictionary) -> String:
	var p: Dictionary = s["peak"]
	return "%-48s fps %5.1f | frame %5.1f ms (worst %5.1f) | process %5.2f ms | physics %5.2f ms | nodes %d missiles %d particles %d lights %d audio3d %d draw %d" % [
		label, s["fps"], s["frame_ms"], s["worst_ms"], s["process_ms"], s["physics_ms"],
		p["nodes"], p["missiles"], p["particles"], p["lights"], p["audio"], p["draw"]]

## 12-10 user: "新一波敌人出现的时候会卡住几秒". Times the wave spawn (clear + spawn) several times, and the model load alone.
static func spawn_probe(tb: Node) -> void:
	var tree: SceneTree = tb.get_tree()
	await _settle(tree, 1.0)
	var model := "res://assets/models/gustav_upgrade/gustav_upgrade.glb"
	for i in 3:
		await tree.process_frame
		var t := Time.get_ticks_usec()
		tb._spawn_wave_staggered() # the game's wave path: one Gustav per frame
		var spawn_ms := (Time.get_ticks_usec() - t) / 1000.0
		var worst := 0.0
		var last := t
		for f in 30: # frames during and right after the spawn (incl. first render of the new models)
			await tree.process_frame
			var now := Time.get_ticks_usec()
			worst = maxf(worst, (now - last) / 1000.0)
			last = now
		print("SPAWN_PROBE wave %d: first spawn call %.1f ms, worst frame %.1f ms, enemies %d" % [i, spawn_ms, worst, tb.enemy_nodes.size()])
	var t2 := Time.get_ticks_usec()
	var r := ResourceLoader.load(model)
	print("SPAWN_PROBE model load alone %.1f ms (cached before: kept by the probe now)" % ((Time.get_ticks_usec() - t2) / 1000.0))
	r = null
	tree.quit(0)

## 12-11 user: "巡航模式下右键瞄准时机体会晃动". Cruise + RMB aim, steady mouse; logs body/model motion per tick.
static func cruise_aim_probe(tb: Node) -> void:
	var tree: SceneTree = tb.get_tree()
	var p = tb.player
	var ia = p.input_adapter
	await _settle(tree, 0.5)
	ia.cruise = "--probe-ms" not in OS.get_cmdline_user_args()
	for k in ia.bindings["forward"]: ia.held[k] = true
	for i in 240: await tree.physics_frame
	ia.fps_aim = true
	var phase := ["aim_still", "aim_turn"]
	for ph in phase:
		for i in 120:
			if ph == "aim_turn": ia.aim_delta = Vector2(1.5, 0.0)
			await tree.physics_frame
			if i % 4 == 0:
				var e: Vector3 = p.global_basis.get_euler() * 57.2958
				print("CAP %s %03d yaw %.2f pitch %.2f roll %.2f | w %.3f | pivot %s | lean %.2f | act %s | zone %s herr %.2f | v %.0f morph %.2f" % [ph, i, e.y, e.x, e.z, p.dynamics.angular_velocity.length(), str(p.model_pivot.rotation_degrees.snapped(Vector3.ONE * 0.1)), p._lean, p.model_fsm.current_action() if p.model_fsm != null else "-", p.aim.zone, rad_to_deg(p.aim.h_error), p.dynamics.linear_velocity.length(), p.cruise_morph])
	tree.quit(0)
