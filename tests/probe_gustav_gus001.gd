extends Node
## Fixed-seed G0 comparison: three 30 s conditions, actual flight and weapons.
## --gustav-baseline selects the original BanditAI via the testbed's opt-in switch.
var fixture: Node3D
var traces: FileAccess
var summaries: Array = []
var damage_feedback: Dictionary = {}

func on_hit(_amount: float, _source: Node3D, kind: int) -> void:
	damage_feedback[str(kind)] = damage_feedback.get(str(kind), 0) + 1

func _ready() -> void:
	call_deferred("run")

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func run() -> void:
	var baseline := "--gustav-baseline" in OS.get_cmdline_user_args()
	var label := "baseline" if baseline else "candidate"
	seed(8100)
	fixture = load("res://scenes/xi_testbed.tscn").instantiate()
	get_tree().root.add_child(fixture)
	get_tree().current_scene = fixture
	await frames(15)
	fixture.focus_free = true
	fixture.player.require_window_focus = false
	fixture.player.set_physics_process(false)
	fixture.player.damaged.connect(on_hit)
	fixture.player.ifield_hit.connect(on_hit)
	traces = FileAccess.open("res://work/gustav/%s_trace.jsonl" % label, FileAccess.WRITE)
	for condition in ["stationary", "locked", "lateral"]:
		damage_feedback.clear()
		seed(8100)
		fixture.player.global_position = Vector3(3000, 1800, 1500)
		fixture.player.fm.velocity = Vector3.ZERO
		fixture.player.fc_target = null
		fixture.player.lock_progress = 0.0
		fixture.lock.target = null
		fixture.lock.set_physics_process(false)
		# Each condition starts without the previous condition's live projectiles.
		for projectile in fixture.projectiles.get_children(): projectile.free()
		fixture._spawn_enemies()
		var last: Array[Vector3] = []
		var run_length := [0.0,0.0]
		var max_evade := [0.0,0.0]
		var occupied := [{},{ }]
		var changes := [0,0]
		var previous := [-1,-1]
		var shots := [0,0]
		var min_distance := INF
		var max_step := 0.0
		var anomalous := 0
		var avoidance_frames := 0
		var frame_ms := 0.0
		var hits_start: int = fixture.player_hits
		damage_feedback.clear()
		for i in 2:
			var ai = fixture.enemy_nodes[i]
			last.append(ai.global_position)
			ai.beam_fired.connect(func(): shots[i] += 1)
			ai.gun_fired.connect(func(): shots[i] += 1)
		if condition == "locked":
			fixture.lock.target = fixture.enemy_nodes[0]
			fixture.lock.force_lock()
			fixture.player.fc_target = fixture.enemy_nodes[0]
			fixture.player.lock_progress = 1.0
		for tick in 1800:
			if condition == "lateral":
				fixture.player.global_position.x = 3000.0 + sin(tick / 60.0 * 0.4) * 1200.0
				fixture.player.fm.velocity = Vector3(cos(tick / 60.0 * 0.4) * 480.0,0,0)
			await frames(1)
			frame_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			for i in 2:
				var ai = fixture.enemy_nodes[i]
				var distance: float = ai.global_position.distance_to(fixture.player.global_position)
				var step: float = ai.global_position.distance_to(last[i])
				min_distance = minf(min_distance,distance)
				max_step = maxf(max_step,step)
				if step > ai.fm.velocity.length() / 60.0 + 2.0: anomalous += 1
				last[i] = ai.global_position
				var state: String = ai.state_name()
				occupied[i][state] = occupied[i].get(state,0) + 1
				if previous[i] != ai.state: changes[i] += 1
				previous[i] = ai.state
				if state == "EVADE": run_length[i] += 1.0 / 60.0
				else: run_length[i] = 0.0
				max_evade[i] = maxf(max_evade[i],run_length[i])
				if ai.get("avoidance_active") == true: avoidance_frames += 1
				if tick % 6 == 0:
					var offset: Vector3 = fixture.player.global_position-ai.global_position
					var closing: float = offset.normalized().dot(ai.fm.velocity-fixture.player.fm.velocity)
					traces.store_line(JSON.stringify({"condition":condition,"t":tick/60.0,"unit":i,"state":state,"position":vec(ai.global_position),"velocity":vec(ai.fm.velocity),"distance":distance,"closing":closing,"shots":shots[i],"step":step}))
			if condition == "locked" and tick == 900 and DisplayServer.get_name() != "headless":
				var camera := fixture.get_viewport().get_camera_3d()
				fixture.chase.set_process(false)
				fixture.chase.set_physics_process(false)
				var ai = fixture.enemy_nodes[0]
				camera.global_position = ai.global_position + ai.right() * 85.0 + ai.up()*35.0 + ai.forward()*90.0
				camera.look_at(ai.global_position,Vector3.UP)
				await RenderingServer.frame_post_draw
				fixture.get_viewport().get_texture().get_image().save_png("res://work/gustav/%s_locked.png" % label)
				fixture.chase.set_process(true)
				fixture.chase.set_physics_process(true)
		var guns := [fixture.enemy_nodes[0]._gun_cycle,fixture.enemy_nodes[1]._gun_cycle]
		var rifles := [shots[0]-guns[0],shots[1]-guns[1]]
		var summary := {"condition":condition,"min_distance":min_distance,"max_step":max_step,"anomalous_steps":anomalous,"max_evade":max_evade,"state_frames":occupied,"changes":changes,"shots":shots,"gun_shots":guns,"rifle_shots":rifles,"hits":fixture.player_hits-hits_start,"avoidance_frames":avoidance_frames,"physics_frame_ms_mean":frame_ms/1800.0}
		summary["damage_feedback_by_type"] = damage_feedback.duplicate()
		summaries.append(summary)
		print("GUS001_PROBE ",label," ",JSON.stringify(summary))
	traces.close()
	var output := FileAccess.open("res://work/gustav/%s_summary.json" % label,FileAccess.WRITE)
	output.store_string(JSON.stringify(summaries,"\t"))
	output.close()
	get_tree().quit()
