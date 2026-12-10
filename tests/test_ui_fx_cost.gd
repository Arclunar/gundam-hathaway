extends SceneTree
## PERF 12-10（fx.gd）：逐块计时，找出 hit_burst / armor_hit / missile_explosion 每次调用十几到几十 ms 花在哪。
## 每项先跑 3 次预热，再跑 10 次取平均（ms）。Windowed. Run:
##   godot --path . --script res://tests/test_ui_fx_cost.gd -- --simulation --enemies --no-capture
var FX # 运行时再 load：--script 编译期还没有 autoload（Settings），preload 会让 fx.gd 编译失败

## 每帧只调一次（transient_fx_budget 每帧最多收几个爆炸，多了会直接丢弃，计时会偏低），返回 [首次, 之后平均]。
func _avg(f: Callable, n := 10) -> Array:
	var t0 := Time.get_ticks_usec()
	f.call()
	var first := (Time.get_ticks_usec() - t0) / 1000.0
	var sum := 0.0
	for i in n:
		await process_frame
		var t := Time.get_ticks_usec()
		f.call()
		sum += (Time.get_ticks_usec() - t) / 1000.0
	return [first, sum / n]

func _initialize() -> void:
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	FX = load("res://scripts/world/fx.gd")
	for i in 120: await process_frame
	var parent: Node3D = current_scene
	var at := Vector3(0, -20000, 0)
	var host := Node3D.new()
	parent.add_child(host)
	host.global_position = at
	var pm_cached: ParticleProcessMaterial = FX._mexpl_process(12.0)
	var quad = FX._mexpl_quad(FX._mexpl_mat("expl_puff", false, true))
	var cases := {
		"node3d_add": func(): var n := Node3D.new(); host.add_child(n),
		"omni_light_add": func(): var l := OmniLight3D.new(); l.omni_range = 300.0; host.add_child(l),
		"gpu_particles_cached_add": func():
			var p := GPUParticles3D.new(); p.amount = 4; p.one_shot = true; p.process_material = pm_cached; p.draw_pass_1 = quad
			host.add_child(p); p.emitting = true,
		"particle_material_new": func(): var m := ParticleProcessMaterial.new(); m.spread = 180.0; m.color_ramp = FX._ramp(Gradient.new()),
		"sphere_mesh_new": func(): var m := SphereMesh.new(); m.radial_segments = 5; m.rings = 2; m.get_faces(),
		"additive_mat_new": func(): FX._additive(Color(1, 0.8, 0.5), 3.0),
		"near_streaks": func(): FX._near_streaks(parent, at),
		"hit_spark": func(): FX.hit_spark(parent, at),
		"hit_burst": func(): FX.hit_burst(parent, at),
		"armor_hit": func(): FX.armor_hit(parent, at, Vector3.UP),
		"missile_explosion": func(): FX.missile_explosion(parent, at),
		"flak_burst": func(): FX.flak_burst(parent, at),
	}
	for k in cases:
		var r: Array = await _avg(cases[k])
		print("FXCOST %-26s first %7.3f ms  then %7.3f ms" % [k, r[0], r[1]])
		for c in host.get_children(): c.queue_free()
		for i in 5: await process_frame
	print("FXCOST DONE")
	quit(0)
