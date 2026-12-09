extends BanditAI
## GUS-001: opt-in Simulation testbed policy. Default BanditAI is untouched.
## No position/velocity correction: min_separation stays zero on this subclass.
var policy_seed := 8100
var policy_rng := RandomNumberGenerator.new()
var observed_velocity := Vector3.ZERO
var observed_target: FlightBody
var lock_evade_cooldown := 0.0
var escape_direction := Vector3.RIGHT
var avoidance_active := false
var avoidance_side := 1.0
var state_changes := 0
var rifle_shots := 0
var gun_shots := 0
var rejected_gun_frames := 0
var vulcan_check_range := 0.0
var vulcan_hit_radius := 0.0
# scripts/combat/projectile.gd::_ready adds randf()*0.2 to vulcan lifetime.
# Use its supremum, never a single randomized sample, for the safety envelope.
const UpgradeFX := preload("res://scripts/ai/gustav_upgrade_fx.gd")
const VULCAN_LIFETIME_JITTER_MAX := 0.2

func _aim_pos() -> Vector3:
	# World origin is a valid observed position, not an uninitialized sentinel.
	return _lag_pos if is_instance_valid(observed_target) else global_position

func _ready() -> void:
	min_separation = 0.0
	policy_rng.seed = policy_seed
	# Read the unchanged projectile defaults rather than duplicating its lifetime/radius.
	var sample := Projectile.new()
	vulcan_check_range = SuitProfile.vulcan_speed() * (sample.lifetime + VULCAN_LIFETIME_JITTER_MAX)
	vulcan_hit_radius = sample.hit_radius()
	sample.free()
	avoidance_side = -1.0 if policy_seed % 2 == 0 else 1.0
	super._ready()
	beam_fired.connect(func(): rifle_shots += 1)
	gun_fired.connect(func(): gun_shots += 1)

func _tick_aim_error(delta: float) -> void:
	lock_evade_cooldown = maxf(0.0, lock_evade_cooldown - delta)
	if not is_instance_valid(_target) or not _target.alive:
		observed_target = null
		observed_velocity = Vector3.ZERO
		_lag_pos = Vector3.ZERO
		_burst_hold = false
		return
	if observed_target != _target:
		observed_target = _target
		_lag_pos = _target.global_position
		observed_velocity = _target.fm.velocity
		_burst_hold = false
	var weight := 1.0 - exp(-delta / maxf(difficulty.ai_reaction_lag, 0.02))
	_lag_pos = _lag_pos.lerp(_target.global_position, weight)
	observed_velocity = observed_velocity.lerp(_target.fm.velocity, weight)
	_noise_phase += delta * (0.8 + 0.5 * skill)

func _is_locked_by_player() -> bool:
	var player := Game.live_player()
	if is_instance_valid(player) and player.has_method("fc_locked"):
		if player.fc_locked() and player.fc_target == self: return true
	return super._is_locked_by_player()

func set_state(next: State) -> void:
	if state == next: return
	state_changes += 1
	if next == State.EVADE:
		var lateral := (_aim_pos() - global_position).normalized().cross(Vector3.UP)
		if lateral.length_squared() < 0.01: lateral = right()
		escape_direction = (lateral.normalized() * policy_rng.randf_range(-1.0, 1.0) + Vector3.UP * 0.25).normalized()
		lock_evade_cooldown = evade_seconds() + 4.0
	super.set_state(next)

## Only missiles predicted to approach within 350 m in the next 3 s prolong EVADE.
## A distant missile does not pin the AI in defense indefinitely.
func imminent_missile() -> bool:
	for node in incoming_missiles():
		var missile := node as Missile
		if not is_instance_valid(missile): continue
		var offset := missile.global_position - global_position
		var relative := missile.global_basis.z * -missile.speed + missile.launch_vel * missile.inherit_factor(missile._age) - fm.velocity
		var t := clampf(-offset.dot(relative) / maxf(relative.length_squared(), 1.0), 0.0, 3.0)
		if offset.length() < 350.0 or (offset + relative * t).length() < 350.0: return true
	return false

func _decide_desired_direction() -> Vector3:
	var dist := global_position.distance_to(_aim_pos())
	var danger := imminent_missile()
	var lock_pressure := _is_locked_by_player() and lock_evade_cooldown <= 0.0
	if danger and state != State.EVADE:
		set_state(State.EVADE)
	match state:
		State.SEEK:
			if dist < engage_dist(): set_state(State.ATTACK)
			elif lock_pressure: set_state(State.EVADE)
		State.ATTACK:
			if lock_pressure and _state_time > AGGRESSION / maxf(skill, 0.2): set_state(State.EVADE)
			elif dist > engage_dist() * 1.35: set_state(State.SEEK)
		State.EVADE:
			if _state_time >= evade_seconds() and not danger:
				set_state(State.ATTACK if dist < engage_dist() else State.SEEK)
		State.EXTEND:
			if _state_time > extend_seconds(): set_state(State.SEEK)
	return escape_direction if state == State.EVADE else _intercept_dir_beam()

func _intercept_dir(projectile_speed: float) -> Vector3:
	return global_position.direction_to(Ballistics.intercept_point(global_position, _aim_pos(), observed_velocity, projectile_speed))

func _intercept_dir_beam() -> Vector3:
	return global_position.direction_to(_lead_point(global_position, _aim_pos(), observed_velocity, 0.0, true))

func rifle_aim_point(origin: Vector3, target: Node3D, lead: bool) -> Vector3:
	if target != observed_target or not is_instance_valid(observed_target): return origin + forward() * beam_range
	return _lead_point(origin, _aim_pos(), observed_velocity, 0.0, true) if lead else _aim_pos()

## The vulcan's FlightBody emission calls aim_point(... lead=false).
## Keep its boresight model, but range comes from the same observation, not live truth.
func aim_point(origin: Vector3, target: Node3D, lead: bool, projectile_speed: float, beam_model := false, _assist := false) -> Vector3:
	if target != observed_target or not is_instance_valid(observed_target): return origin + forward() * gun_range
	if lead: return _lead_point(origin, _aim_pos(), observed_velocity, projectile_speed, beam_model)
	return origin + aim_forward() * origin.distance_to(_aim_pos())

func shot_clear(origin: Vector3, aim: Vector3) -> bool:
	if not is_instance_valid(observed_target) or not observed_target.alive: return false
	var query := PhysicsRayQueryParameters3D.create(origin, aim, WORLD_LAYER | UNIT_LAYER, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == observed_target

func gun_window() -> bool:
	if not is_instance_valid(observed_target) or not observed_target.alive: return false
	if weapons_locked() or in_transform() or is_staggered() or saber_active(): return false
	var origin := global_transform * _vulcan_muzzle_local((_gun_cycle + 1) % 2)
	var offset := _aim_pos() - origin
	if offset.length() >= gun_range or Ballistics.angle_off_boresight(aim_forward(), offset) >= gun_cone_deg + 3.0 * skill: return false
	# Same muzzle index and centerline as FlightBody._fire_vulcan_round; no target snap.
	var center := (aim_point(origin, observed_target, false, SuitProfile.vulcan_speed()) - origin).normalized()
	return vulcan_path_clear(origin, center)

func vulcan_path_clear(origin: Vector3, center: Vector3) -> bool:
	# FlightBody adds a world-space cube spread of +/-0.006, then normalizes.
	# |e| <= sqrt(3)*0.006; transverse/forward <= |e|/(1-|e|).
	# Eight swept spheres enclose the entire possible spread cone plus hit radius,
	# through the unchanged projectile lifetime, including blockers beyond the target.
	var error := sqrt(3.0) * 0.006
	var slope := error / (1.0 - error)
	var shape := SphereShape3D.new()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = WORLD_LAYER | UNIT_LAYER
	query.exclude = [get_rid(), observed_target.get_rid()]
	var space := get_world_3d().direct_space_state
	var length := vulcan_check_range / 8.0
	for step in 8:
		shape.radius = vulcan_hit_radius + float(step + 1) * length * slope
		query.transform = Transform3D(Basis.IDENTITY, origin + center * float(step) * length)
		query.motion = center * length
		# cast_motion alone ignores starting overlaps; check both explicitly.
		if not space.intersect_shape(query, 1).is_empty(): return false
		if space.cast_motion(query)[0] < 1.0: return false
	return true

func fire_gun(trigger: bool, target: Node3D = null) -> bool:
	# Also protect direct callers before base cooldown/heat/ammo or emission is committed.
	if trigger and not gun_window(): return false
	var before_count := projectile_container.get_child_count() if projectile_container != null else 0
	var fired := super.fire_gun(trigger, target)
	if fired and projectile_container != null:
		var muzzle := global_transform * _vulcan_muzzle_local(_gun_cycle % 2)
		UpgradeFX.vulcan_flash(projectile_container, muzzle)
		if projectile_container.get_child_count() > before_count:
			var proj := projectile_container.get_child(projectile_container.get_child_count() - 1) as Node3D
			if proj != null:
				UpgradeFX.attach_vulcan_tracer(proj, -proj.global_basis.z)
	return fired

func fire_beam(trigger: bool, target: Node3D = null, lead := false) -> bool:
	var before_count := projectile_container.get_child_count() if projectile_container != null else 0
	var fired := super.fire_beam(trigger, target, lead)
	if fired and projectile_container != null:
		var muzzle := global_transform * _rifle_muzzle_local(0)
		UpgradeFX.rifle_flash(projectile_container, muzzle)
		if projectile_container.get_child_count() > before_count:
			var proj := projectile_container.get_child(projectile_container.get_child_count() - 1) as Node3D
			if proj != null:
				UpgradeFX.attach_rifle_beam(proj, -proj.global_basis.z)
	return fired

func deploy_flares() -> bool:
	var before_count := projectile_container.get_child_count() if projectile_container != null else 0
	var deployed := super.deploy_flares()
	if deployed and projectile_container != null:
		for idx in range(before_count, projectile_container.get_child_count()):
			var fl := projectile_container.get_child(idx) as Node3D
			if fl != null and fl.is_in_group("flares"):
				UpgradeFX.attach_flare_fx(fl)
	return deployed

func _drive_weapons(delta: float) -> void:
	var dist := global_position.distance_to(_aim_pos())
	_drive_throttle(dist)
	_drive_shield(dist)
	# Testing: flares disabled for GustavTestAI so missile blasts can be verified cleanly.
	# Legacy try_saber immediately takes over velocity and ignores avoidance.
	# Do not start that dash in this policy; safe melee integration is GUS-003.
	if rifle_mag <= 0 and not rifle_reloading and rifle_count > 0: reload_rifle()
	elif dist < beam_range and Ballistics.angle_off_boresight(forward(), _aim_pos() - global_position) < beam_cone_deg + 4.0 * skill:
		var origin := global_transform * _rifle_muzzle_local(0)
		if shot_clear(origin, rifle_aim_point(origin, observed_target, true)): fire_beam(true, observed_target, true)
	if not gun_window():
		if _burst_hold: rejected_gun_frames += 1
		_burst_hold = false
		return
	if _burst_hold:
		if _burst_timer <= 0.0:
			_burst_hold = false
			_burst_timer = lerpf(1.1, 0.35, skill)
		else: fire_gun(true, observed_target)
	elif _burst_timer <= 0.0:
		_burst_hold = true
		_burst_timer = lerpf(0.55, 0.95, skill)

## Predict closest approach using the observed target. Turn time includes current
## control authority and velocity-follow lag; avoidance only writes flight inputs.
func _blend_safety(desired: Vector3) -> Vector3:
	avoidance_active = false
	if is_instance_valid(observed_target):
		var offset := _aim_pos() - global_position
		var relative := observed_velocity - fm.velocity
		var rate := maxf(fm.pitch_rate * fm.turn_gain * fm.control_authority(), 0.1)
		var horizon := clampf(PI * 0.5 / rate + 2.0 / fm.velocity_follow, 1.0, 4.0)
		var t := clampf(-offset.dot(relative) / maxf(relative.length_squared(), 1.0), 0.0, horizon)
		var closest := (offset + relative * t).length()
		var closing := -offset.normalized().dot(relative)
		avoidance_active = offset.length() < 450.0 or (closing > 0.0 and closest < 450.0 and t < horizon)
		if avoidance_active:
			var side := offset.normalized().cross(Vector3.UP)
			if side.length_squared() < 0.01: side = right()
			desired = (side.normalized() * avoidance_side - offset.normalized() * 0.45 + Vector3.UP * 0.15).normalized()
	return super._blend_safety(desired)

func _drive_throttle(dist: float) -> void:
	super._drive_throttle(dist)
	if avoidance_active:
		fm.boosting = false
		fm.throttle = 0.15
