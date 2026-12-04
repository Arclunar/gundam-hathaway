extends PlayerController
## Simulation-only coordinator/body bridge. Classic uses PlayerController itself.
const Dynamics = preload("res://scripts/simulation/flight_dynamics.gd")
const Adapter = preload("res://scripts/simulation/flight_input_adapter.gd")
const Combat = preload("res://scripts/simulation/weapon_controller.gd")
const Pose = preload("res://scripts/simulation/weapon_pose.gd")
const Aim = preload("res://scripts/simulation/aim_controller.gd")
var dynamics = Dynamics.new()
var input_adapter = Adapter.new()
var command
var simulation_ready := false
## Test seam: smoke runs inject input and must not depend on OS window focus.
var require_window_focus := true
var _input_allowed := true
var combat = Combat.new()
var weapon_pose = Pose.new()
var aim = Aim.new()
var muzzle_snapshot
var desired_aim_point := Vector3.ZERO
var actual_aim_point := Vector3.ZERO

func initialize_simulation() -> void:
	dynamics.config.top_speed = profile.player_top_speed()
	dynamics.reset(global_position, global_basis)
	input_adapter.mouse_sensitivity = dynamics.config.mouse_sensitivity
	assist_on = false
	combat.capacity = profile.rifle_magazine
	combat.ammo = combat.capacity
	combat.interval = profile.rifle_interval
	combat.reload_seconds = profile.rifle_reload_time
	weapon_pose.bind(self)
	damaged.connect(_on_hit_feedback)
	ifield_hit.connect(_on_hit_feedback)
	# Old scalar speed is compatibility telemetry only in this route.
	_publish_telemetry()
	simulation_ready = true

func _input(event: InputEvent) -> void:
	# No parent input: the production handler would independently write aim state.
	if not simulation_ready or not controls_enabled or get_tree().paused: return
	if event is InputEventFromWindow and event.window_id != get_window().get_window_id(): return
	input_adapter.feed(event)

func clear_simulation_input() -> void:
	input_adapter.clear()
	combat.cancel_requests()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and require_window_focus:
		clear_simulation_input()

func _physics_process(delta: float) -> void:
	if not simulation_ready or not alive: return
	var allowed := controls_enabled and (get_window().has_focus() or not require_window_focus)
	if not allowed:
		input_adapter.clear()
		combat.cancel_requests()
	_input_allowed = allowed
	command = input_adapter.sample(Engine.get_physics_frames(), delta, dynamics.config.max_angular_rate)
	if is_instance_valid(camera):
		command.aim_ray_origin = camera.global_position
		command.aim_ray_direction = -global_basis.z
	# Independent ADS view/aim: world-frame aim; body assist only writes turn_request.
	if command.fps_aim and not aim.active:
		aim.begin(-camera.global_basis.z if is_instance_valid(camera) else -global_basis.z)
		dynamics.target_attitude = dynamics.attitude # drop stale flight goal on entry
	elif not command.fps_aim and aim.active:
		aim.end()
		dynamics.target_attitude = dynamics.attitude # exit: flight reference restarts from the real body
	if aim.active:
		aim.mode = command.aim_mode
		command.turn_request += aim.update(command.aim_delta, global_basis, delta, command.force_independent)
		command.heading_follows_body = false # thrust reference stays put while the body turns to aim
		command.aim_ray_direction = aim.direction
	combat.prepare(command,delta)
	# Only this dynamics object integrates velocity and orientation. No old
	# _think/_apply_flight, assist, rescue, saber dash or target-speed writer runs.
	dynamics.advance(command, delta)
	global_basis = dynamics.attitude
	# CharacterBody performs the only movement commit. Average step velocity
	# realizes the integrated displacement; collision recovery belongs here.
	var displacement: Vector3 = dynamics.position - global_position
	velocity = displacement / maxf(delta, 0.000001)
	move_and_slide()
	dynamics.position = global_position
	if get_slide_collision_count() > 0:
		# Remove only motion into actual contact planes; preserve tangent momentum.
		for i in get_slide_collision_count():
			var normal := get_slide_collision(i).get_normal()
			if dynamics.linear_velocity.dot(normal) < 0.0:
				dynamics.linear_velocity = dynamics.linear_velocity.slide(normal)
	velocity = dynamics.linear_velocity
	_publish_telemetry()
	_update_visuals(delta)
	var aim_target: Vector3 = command.aim_ray_origin+command.aim_ray_direction*10000.0
	if command.fps_aim:
		var query := PhysicsRayQueryParameters3D.create(command.aim_ray_origin,aim_target)
		query.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty(): aim_target = hit.position
	elif command.automatic_fire_control and is_instance_valid(lock) and is_instance_valid(lock.target):
		aim_target = lock.target.global_position
	desired_aim_point = aim_target
	muzzle_snapshot = weapon_pose.evaluate(command,combat.raise_amount,aim_target,delta)
	if muzzle_snapshot.valid:
		actual_aim_point = muzzle_snapshot.transform.origin+muzzle_snapshot.forward*10000.0
		var barrel_query := PhysicsRayQueryParameters3D.create(muzzle_snapshot.transform.origin,actual_aim_point)
		barrel_query.exclude = [get_rid()]
		var barrel_hit := get_world_3d().direct_space_state.intersect_ray(barrel_query)
		if not barrel_hit.is_empty(): actual_aim_point = barrel_hit.position
	if is_instance_valid(projectile_container) and combat.authorize(muzzle_snapshot,command.tick_id):
		var pellet := Projectile.beam(projectile_container,muzzle_snapshot.transform.origin,muzzle_snapshot.forward,self,profile.rifle_damage*damage_mult*RIFLE_DAMAGE_MULT,profile.beam_color(),muzzle_snapshot.transform.origin.distance_to(aim_target),profile.rifle_scale,profile.rifle_steady_speed)
		pellet.set_beam_visual_width(0.2)
		combat.committed(muzzle_snapshot)
		weapon_pose.recoil = 1.0 # consumed on the NEXT pose evaluation
		Game.shots_fired += 1
		Game.beam_shots += 1
		_muzzle_flash(muzzle_snapshot.transform.origin)
		Audio.play_self("beam_rifle",-4.0)
		beam_fired.emit()
	# Compatibility display fields are one-way mirrors, never authorization inputs.
	rifle_mag = combat.ammo
	rifle_cooldown = combat.cooldown
	rifle_reloading = combat.reload_left > 0.0
	reload_timer = combat.reload_left

func reload_rifle() -> bool:
	return simulation_ready and alive and not get_tree().paused and combat.request_reload()

func switch_weapon() -> bool:
	return false # Rifle-only V0.2; do not mutate Classic weapon slots.

func _muzzle_flash(origin: Vector3) -> void:
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.3
	sphere.height = 0.6
	flash.mesh = sphere
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = profile.beam_color()
	flash.material_override = material
	projectile_container.add_child(flash)
	flash.global_position = origin
	get_tree().create_timer(0.05,false).timeout.connect(flash.queue_free)

func _publish_telemetry() -> void:
	fm.velocity = dynamics.linear_velocity
	fm.speed = dynamics.linear_velocity.length()
	fm.throttle = clampf(float(input_adapter.gear) / float(input_adapter.GEAR_MAX), 0.0, 1.0)
	var motion := motion_direction()
	fm.boosting = command != null and command.boost and motion != Vector3.ZERO
	fm.hovering = fm.speed < 0.1
	fm.super_boost = false
	fm.stalled = false
	fm.sink_speed = -dynamics.linear_velocity.y
	# HUD speeds are display units (real / SPEED_REAL_MULT); load must use the same domain.
	fm.g_load = dynamics.acceleration_world.length() / SuitProfile.SPEED_REAL_MULT / 9.81
	# Report facts to the existing anim FSM (fly_*/dash_*/turn_*); it keeps its own priorities.
	control_input = dynamics.angular_velocity / dynamics.config.max_angular_rate
	var vertical := motion != Vector3.ZERO and absf(motion.y) > Vector2(motion.x, motion.z).length() * 1.2
	translate_dir = Vector3.ZERO if vertical else motion # no fly_up/down clips; vertical shows as dash_u/d only when boosting
	_dash_anim_dir = ("u" if motion.y > 0.0 else "d") if (fm.boosting and vertical) else (_dash_dir8(motion) if fm.boosting else "")

const LEAN_MAX_DEG := 36.0 # from the 18 deg back-tilted base pose to 18 deg forward at gear 3
const LEAN_RESPONSE := 3.0
var _lean := 0.0

func anim_has(clip: String) -> bool:
	return model_anim != null and model_anim.ready and model_anim.has(clip)

## "u"/"d" when moving mainly vertically without boost; reported as fly dir (clip may not exist yet).
func _vertical_dir() -> String:
	var motion := motion_direction()
	if fm.boosting or motion == Vector3.ZERO or absf(motion.y) <= Vector2(motion.x, motion.z).length() * 1.2: return ""
	return "u" if motion.y > 0.0 else "d"

func _fly_dir8() -> String:
	var vertical := _vertical_dir()
	return vertical if vertical != "" else super._fly_dir8()

func _on_hit_feedback(amount: float, source: Node3D, _type: int) -> void:
	# Scale with hit size relative to the hull pool; saber hits are already triggered by FlightBody.
	if _type != Damage.Type.SABER: melee_hit_reaction.trigger(self, source, clampf(amount / maxf(max_hp * 0.04, 1.0), 0.25, 1.0))

const ANIM_THRUST_MIN := 5.0 # m/s^2
const ANIM_SPEED_MIN := 5.0 # m/s
## World direction the body is actually moving/being pushed: active thrust first, otherwise velocity.
func motion_direction() -> Vector3:
	if dynamics.thrust_acceleration.length() > ANIM_THRUST_MIN: return dynamics.thrust_acceleration.normalized()
	if dynamics.linear_velocity.length() > ANIM_SPEED_MIN: return dynamics.linear_velocity.normalized()
	return Vector3.ZERO

func _update_visuals(delta: float) -> void:
	# Reuse existing animation assets without InputPose's direct Input reads or
	# the old effect pipeline's weapon/repair state. These never write physics.
	boost_intensity = move_toward(boost_intensity, 1.0 if fm.boosting else 0.0, delta * 3.0)
	_tick_model_anim(delta)
	if is_instance_valid(model_pivot):
		var intent: Vector3 = command.translation
		# G1: whole-body lean follows the selected gear (target speed ratio), smoothed; boost leans further.
		# Replace with the cruise_lean clip blend once MOT-002 lands.
		var gear_ratio: float = dynamics.config.cruise_ratio[clampi(input_adapter.gear + 1, 0, dynamics.config.cruise_ratio.size() - 1)]
		var forward_ratio := maxf(gear_ratio, 0.0)
		# Transitional vertical pitch until fly_u/fly_d clips exist: climb -8, descend +10.
		var vertical_pitch := 0.0
		var dir := _vertical_dir()
		if dir == "u" and not anim_has("fly_u"): vertical_pitch = -8.0
		elif dir == "d" and not anim_has("fly_d"): vertical_pitch = 10.0
		_lean = lerpf(_lean, -LEAN_MAX_DEG * sqrt(forward_ratio) + (6.0 if gear_ratio < 0.0 else 0.0) - (6.0 if fm.boosting else 0.0) + vertical_pitch, 1.0 - exp(-LEAN_RESPONSE * delta))
		model_pivot.rotation_degrees = Vector3(flight_pitch_deg + _lean + intent.z * 5.0, 0.0, -intent.x * 6.0)
	# G7: reuse the saber hit reaction for any hit on the Simulation Xi.
	if is_instance_valid(spin_pivot): spin_pivot.rotation_degrees = melee_hit_reaction.step(delta)
	_sync_xi_plumes()
	_update_engine_audio(delta)
