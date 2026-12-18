extends Node3D
## Non-combat debris. The original board retains all rider and score handling.
var motion := Vector3.ZERO
var spin := Vector3.ZERO
var remaining := 0.0
var fire: Node3D
var shell: Node3D

func start(parent:Node, pose:Transform3D, exterior:Node3D, drift:Vector3, parts:Array = []) -> void:
	name = "PedalWreck"
	parent.add_child(self)
	global_transform = pose
	if parts.is_empty():
		shell = exterior
		shell.reparent(self)
	else:
		shell = Node3D.new()
		add_child(shell)
		shell.global_transform = exterior.global_transform
		for path in parts:
			exterior.get_node(NodePath(path)).reparent(shell, false)
	shell.visible = true
	motion = drift * 0.6
	var chance := preload("res://scripts/data/sim_tuning.gd").f("wreck.fall_chance", FlightBody.CRASH_FALL_CHANCE)
	if randf() < chance:
		remaining = FlightBody.CRASH_MAX_S
		spin = Vector3(randf_range(-1,1),0.3,randf_range(-1,1)).normalized()
		FX.hit_burst(parent,global_position,1.0)
		fire = FX.wreck_fire(self,10.0)
	else:
		remaining = FX.wreck_airburst(parent,self,10.0)

func _physics_process(dt:float) -> void:
	remaining -= dt
	if fire:
		motion.y -= FlightBody.CRASH_GRAVITY * dt
		var goal := global_position + motion * dt
		var query := PhysicsRayQueryParameters3D.create(global_position,goal,FlightBody.WORLD_LAYER)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		global_position = hit.get("position",goal)
		global_basis = global_basis.rotated(spin,1.45*dt).orthonormalized()
		var surface := not hit.is_empty() or global_position.y <= FlightBody.CRASH_SEA_Y
		if remaining > 0 and not surface: return
		FX.missile_explosion(get_parent(),global_position,"wreck",surface)
		FX.stop_emitting(fire)
	else:
		global_position += motion * dt
		if remaining > 0: return
	set_physics_process(false)
	shell.visible = false
	Audio.play_3d("boom_l",global_position,2.0,0.95,26000.0)
	create_tween().tween_interval(6.1 if fire else 0.2).finished.connect(queue_free)
