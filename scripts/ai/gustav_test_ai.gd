extends BanditAI
## GUS-001: opt-in Simulation testbed policy. Default BanditAI is untouched.
## No position/velocity correction: min_separation stays zero on this subclass.
var policy_seed := 8100
var policy_rng := RandomNumberGenerator.new()
var observed_velocity := Vector3.ZERO
var observed_target: FlightBody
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
const NuSpecW1 := preload("res://scripts/data/nu_spec.gd")

## 12-11 user: Xi vulcan hits put the Gustav in a hit state that throws its aim off (the motion layer already
## shakes the body on `damaged`). The aim point wanders by SUPPRESS_SPREAD x target distance while it lasts.
const SUPPRESS_S := 0.8
const SUPPRESS_SPREAD := 0.12
var suppressed_left := 0.0
var _suppress_offset := Vector3.ZERO

func _on_suppress_hit(_amount: float, _source: Node3D, damage_type: int) -> void:
	if damage_type == Damage.Type.VULCAN: suppressed_left = SUPPRESS_S

func _aim_pos() -> Vector3:
	# World origin is a valid observed position, not an uninitialized sentinel.
	if not is_instance_valid(observed_target): return global_position
	return _lag_pos + _suppress_offset * global_position.distance_to(_lag_pos) if suppressed_left > 0.0 else _lag_pos

const SuitLod := preload("res://scripts/immersive/immersive_suit_lod.gd")

# Standby units only build their visual tree. No group, Game registration,
# physics shape, audio, squad or AI exists until the wave activates them.
var standby := false
var _standby_model: Node3D
var _visual_step := 0

func _ready() -> void:
	if standby:
		_standby_model = _mount_visual()
		visible = false
		_visual_step = 1
		return
	activate_enemy()

func finish_visual_step() -> bool:
	if _visual_step == 1:
		_apply_owner_materials()
		_visual_step = 2
		return false
	if _visual_step == 2:
		_bind_visual(_standby_model)
		_standby_model = null
		SuitLod.warm(self)
		_visual_step = 0
	return true

func activate_enemy() -> void:
	while _visual_step != 0: finish_visual_step()
	standby = false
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
	damaged.connect(_on_suppress_hit)
	gun_fired.connect(func(): gun_shots += 1)
	preload("res://scripts/ai/gustav_motion_layer.gd").attach(self) # GUS-M1 视觉动作层（美术师）：移动扰动 / 看目标 / 受击 / 惯性 / 后坐
	SuitLod.attach(self)

# Share only during one synchronous decision. Other actors can change
# the scene before the next decision, even in the same physics tick.
var _in_decision := false
var _incoming_snapshot: Variant
var _local_snapshot: Variant

func incoming_missiles() -> Array[Node]:
	if not _in_decision: return super.incoming_missiles()
	if _incoming_snapshot == null: _incoming_snapshot = super.incoming_missiles()
	return _incoming_snapshot

## Set by SuitLod from the camera distance: think and steer every far_tick-th tick (with the time it is owed), glide in between.
var far_tick := 1
var thought_tick := 0 # last tick it did; its posture (suit_attitude.gd) keeps the same rhythm
var _owed := 0.0
func _physics_process(delta: float) -> void:
	_owed += delta
	if far_tick > 1 and alive and not saber_active() and (Engine.get_physics_frames() + policy_seed) % far_tick != 0:
		if is_carried(): _apply_carried(delta) # a rider stays on its seat
		else: global_position += fm.velocity * delta
		return
	var step := _owed
	_owed = 0.0
	thought_tick = Engine.get_physics_frames()
	super._physics_process(step)

## MEL-003: during a beam-saber exchange MeleeSystem sets this tick's velocity and attitude (_think is paused by `scripted`).
var melee = null
func _before_flight_move(delta: float) -> bool:
	return (melee != null and melee.steer_body(self, delta)) or super(delta)

func _think(delta: float) -> void:
	_in_decision = true
	super._think(delta)
	# The base AI cruises without calling _drive_weapons when the player
	# is out of sight. Local incoming events still belong to this actor.
	if _target == null and not scripted and not standby:
		_try_vulcan_intercept()
	_in_decision = false
	_incoming_snapshot = null
	_local_snapshot = null

func _tick_aim_error(delta: float) -> void:
	suppressed_left = maxf(0.0, suppressed_left - delta)
	if suppressed_left > 0.0: # new random wander each tick, eased so the aim shakes rather than teleports
		_suppress_offset = _suppress_offset.lerp(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * SUPPRESS_SPREAD, 0.25)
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

## 12-12 user: the testbed drops Gustavs in on a flight pedal; they jump off once the target is in fighting range.
## (BanditAI only dismounts in SQUAD matches.)
const PEDAL_DISMOUNT_DIST := 2500.0
func _maybe_dismount_for_combat() -> void:
	if not has_pedal() or is_carried() or not is_instance_valid(_target): return
	# 12-23 user: ride the board's guns in, jump off close (each pair at its own range); a shot-up board is left early
	var off := PEDAL_DISMOUNT_DIST if pedal.hp < pedal.max_hp * 0.5 else 1100.0 + (policy_seed % 5) * 160.0
	if global_position.distance_to(_target.global_position) <= off: release_pedal()

## 12-23: a loaded board turns flat, nose first with a slight bank, instead of standing on its edge (roll-and-pull).
const BOARD_BANK := 0.45
func _steer(desired_dir: Vector3, delta: float) -> void:
	if pedal == null or not has_pedal():
		super._steer(desired_dir, delta)
		return
	var b := global_basis
	var local := b.inverse() * desired_dir.normalized()
	var left := -atan2(local.x, -local.z)
	var bank := clampf(left * 0.8, -BOARD_BANK, BOARD_BANK) - atan2(b.x.y, b.y.y)
	control_input = Vector3(
		clampf(atan2(local.y, Vector2(local.x, local.z).length()) / PITCH_REF, -1.0, 1.0),
		clampf(left / PITCH_REF, -1.0, 1.0),
		clampf(wrapf(bank, -PI, PI) / ROLL_REF, -1.0, 1.0))

func set_state(next: State) -> void:
	if state == next: return
	state_changes += 1
	if next == State.EVADE:
		var lateral := (_aim_pos() - global_position).normalized().cross(Vector3.UP)
		if lateral.length_squared() < 0.01: lateral = right()
		escape_direction = (lateral.normalized() * policy_rng.randf_range(-1.0, 1.0) + Vector3.UP * 0.25).normalized()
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

# Stagger formation spread over three ticks. Keep steering and evasion at 60 Hz.
var _spread_tick := -1
var _spread_target := 0
var _lane_width := 0.0

func _formation_width(dist: float) -> float:
	var tick := Engine.get_physics_frames()
	var id := observed_target.get_instance_id() if is_instance_valid(observed_target) else 0
	if tick >= _spread_tick or id != _spread_target:
		var radius := engage_dist()
		_lane_width = smoothstep(radius, radius * 1.7, dist)
		_spread_target = id
		_spread_tick = tick + 3 - posmod(tick + policy_seed, 3)
	return _lane_width

func _decide_desired_direction() -> Vector3:
	var dist := global_position.distance_to(_aim_pos())
	# Cruise and EVADE both write the actor facing. Give the existing
	# defense animation a chance to play before EVADE takes over.
	var defending := dist > PEDAL_DISMOUNT_DIST and not vulcan_overheated and not weapons_locked() and not _local_incoming().is_empty()
	var danger := not defending and imminent_missile()
	if defending and state == State.EVADE: set_state(State.SEEK)
	if danger and state != State.EVADE:
		set_state(State.EVADE)
	match state:
		State.SEEK:
			if dist < engage_dist(): set_state(State.ATTACK)
		State.ATTACK:
			if dist > engage_dist() * 1.35: set_state(State.SEEK)
			# 12-12: inside its turn circle with the nose way off -> it just orbits (250-790 m, no shot).
			# Extend away, then come back nose-on.
			elif dist < OVERSHOOT_DIST_M and _state_time > 2.0 and Ballistics.angle_off_boresight(forward(), _aim_pos() - global_position) > OVERSHOOT_DEG: set_state(State.EXTEND)
		State.EVADE:
			if _state_time >= evade_seconds() and not danger:
				set_state(State.ATTACK if dist < engage_dist() else State.SEEK)
		State.EXTEND:
			if _state_time > extend_seconds() or dist > EXTEND_OUT_M: set_state(State.SEEK)
	# Give each pilot a stable lane and a different cadence. The formation,
	# board and terrain controllers still own the final flight input.
	if state == State.EVADE: return escape_direction
	var course := _intercept_dir_beam()
	if state != State.EXTEND and (has_pedal() or is_carried() or avoidance_active): return course
	var lane := -1.0 if policy_seed % 2 else 1.0
	var tier := float(policy_seed % 3)-1.0
	var lateral := course.cross(Vector3.UP).normalized()
	var settle := smoothstep(0.0,0.65,_state_time)
	if state == State.EXTEND:
		var arc := sin(PI*clampf(_state_time/maxf(extend_seconds(),0.1),0.0,1.0))
		var away := (global_position-_aim_pos()).normalized()
		return (away+lateral*lane*arc*0.46+Vector3.UP*(0.12+0.10*tier)).normalized()
	var offset := lateral*lane+Vector3.UP*tier*0.58
	if state == State.SEEK:
		var spread := _formation_width(dist)
		return (course+offset*spread*settle*0.26).normalized()
	if state == State.ATTACK and suppressed_left <= 0.0:
		var cycle := 3.8+0.29*(policy_seed%5)
		var beat := fmod(_state_time+float(policy_seed%7)*0.41,cycle)/cycle
		var drift := smoothstep(0.42,0.66,beat)*(1.0-smoothstep(0.66,0.98,beat))
		var room := smoothstep(OVERSHOOT_DIST_M,1.65*OVERSHOOT_DIST_M,dist)
		return (course+offset*drift*settle*room*0.14).normalized()
	return course

func _intercept_dir(projectile_speed: float) -> Vector3:
	return global_position.direction_to(Ballistics.intercept_point(global_position, _aim_pos(), observed_velocity, projectile_speed))

func _intercept_dir_beam() -> Vector3:
	return global_position.direction_to(_aim_pos())

func rifle_aim_point(origin: Vector3, target: Node3D, _lead: bool) -> Vector3:
	if target != observed_target or not is_instance_valid(observed_target): return origin + forward() * beam_range
	return _aim_pos()

## The vulcan's FlightBody emission calls aim_point(... lead=false).
## Keep its boresight model, but range comes from the same observation, not live truth.
func aim_point(origin: Vector3, target: Node3D, lead: bool, projectile_speed: float, beam_model := false, _assist := false) -> Vector3:
	if target != observed_target or not is_instance_valid(observed_target): return origin + forward() * gun_range
	if lead: return _lead_point(origin, _aim_pos(), observed_velocity, projectile_speed, beam_model)
	return origin + aim_forward() * origin.distance_to(_aim_pos())

func shot_clear(origin: Vector3, aim: Vector3) -> bool:
	if not is_instance_valid(observed_target) or not observed_target.alive: return false
	return _path_clear(origin, aim, observed_target)

var _sight_query: PhysicsRayQueryParameters3D

func _path_clear(origin: Vector3, aim: Vector3, allowed: Node3D = null) -> bool:
	if _sight_query == null:
		_sight_query = PhysicsRayQueryParameters3D.create(origin, aim, WORLD_LAYER | UNIT_LAYER, [get_rid()])
	_sight_query.from = origin
	_sight_query.to = aim
	var hit := get_world_3d().direct_space_state.intersect_ray(_sight_query)
	return hit.is_empty() or hit.collider == allowed

func gun_window() -> bool:
	if not is_instance_valid(observed_target) or not observed_target.alive: return false
	if weapons_locked() or in_transform() or is_staggered() or saber_active(): return false
	var origin := global_transform * _vulcan_muzzle_local((_gun_cycle + 1) % 2)
	var offset := _aim_pos() - origin
	if offset.length() >= gun_range or Ballistics.angle_off_boresight(aim_forward(), offset) >= gun_cone_deg + 3.0 * skill: return false
	# Same muzzle index and centerline as FlightBody._fire_vulcan_round; no target snap.
	var center := (aim_point(origin, observed_target, false, SuitProfile.vulcan_speed()) - origin).normalized()
	return vulcan_path_clear(origin, center)

# Scratch objects live on the actor. Each sweep still queries current world state.
var _sweep_shape := SphereShape3D.new()
var _sweep_query := PhysicsShapeQueryParameters3D.new()

func vulcan_path_clear(origin: Vector3, center: Vector3) -> bool:
	# FlightBody adds a world-space cube spread of +/-0.006, then normalizes.
	# |e| <= sqrt(3)*0.006; transverse/forward <= |e|/(1-|e|).
	# Eight swept spheres enclose the entire possible spread cone plus hit radius,
	# through the unchanged projectile lifetime, including blockers beyond the target.
	var error := sqrt(3.0) * 0.006
	var slope := error / (1.0 - error)
	var shape := _sweep_shape
	var query := _sweep_query
	if query.shape == null:
		query.shape = shape
		query.collision_mask = WORLD_LAYER | UNIT_LAYER
	query.exclude = [get_rid(), observed_target.get_rid()]
	var space := get_world_3d().direct_space_state
	var length := vulcan_check_range / 8.0
	query.motion = center * length
	for step in 8:
		shape.radius = vulcan_hit_radius + float(step + 1) * length * slope
		query.transform = Transform3D(Basis.IDENTITY, origin + center * float(step) * length)
		# cast_motion alone ignores starting overlaps; check both explicitly.
		if not space.intersect_shape(query, 1).is_empty(): return false
		if space.cast_motion(query)[0] < 1.0: return false
	return true

func fire_gun(trigger: bool, target: Node3D = null) -> bool:
	# Also protect direct callers before base cooldown/heat/ammo or emission is committed.
	if trigger and not gun_window(): return false
	return _fire_checked(trigger, target)

func _fire_checked(trigger: bool, target: Node3D) -> bool:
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

func _emit_rifle_shot(origin: Vector3, dir: Vector3, _span: float) -> Projectile:
	const Pulse=preload("res://scripts/simulation/xi_beam_bolt.gd")
	Pulse.flash(projectile_container,self,origin,dir,profile.rifle_damage*damage_mult*RIFLE_DAMAGE_MULT,RIFLE_BASE_SPREAD_DEG + Pulse.EXTRA_SPREAD_DEG)
	return null

func deploy_flares() -> bool:
	var before_count := projectile_container.get_child_count() if projectile_container != null else 0
	var deployed := super.deploy_flares()
	if deployed and projectile_container != null:
		for idx in range(before_count, projectile_container.get_child_count()):
			var fl := projectile_container.get_child(idx) as Node3D
			if fl != null and fl.is_in_group("flares"):
				UpgradeFX.attach_flare_fx(fl)
	return deployed

const Tuning := preload("res://scripts/data/sim_tuning.gd")

## 12-12: BanditAI's 700 m emergency pull-up (CRITICAL_ALTITUDE) made a Gustav chasing a low-flying Xi stop fighting
## (pull-up every frame, no fire, can't climb at 0.13x speed). The test Gustav's floor is much lower.
var LOW_FLOOR_M: float = Tuning.f("gustav.pull_up_altitude_m", 150.0)
func _needs_pull_up() -> bool:
	return global_position.y < LOW_FLOOR_M or _predicted_altitude() < LOW_FLOOR_M

## Same reason for the soft guard: at 1600 m it kept the nose up and the Gustav could not point down at a low Xi.
var SAFE_ALT_M: float = Tuning.f("gustav.safe_altitude_m", 350.0)
func _safe_altitude() -> float:
	return SAFE_ALT_M
const MISSILE_SHIELD_RANGE := 1500.0
const VULCAN_INTERCEPT_RANGE := 1200.0
const VULCAN_INTERCEPT_CONE_DEG := 35.0
const SUPPRESS_PATH_LOOKAHEAD_S := 1.4
var SUPPRESS_BEAM_RADIUS: float = Tuning.f("gustav.suppress_beam_radius_m", 150.0)
var SUPPRESS_PROJ_RADIUS: float = Tuning.f("gustav.suppress_shot_radius_m", 120.0)
var SUPPRESS_BRAKE_DURATION: float = Tuning.f("gustav.suppress_beam_brake_s", 1.2)
var SUPPRESS_SHOT_BRAKE_S: float = Tuning.f("gustav.suppress_shot_brake_s", 0.9)
var suppress_brake_left := 0.0
var _last_seen_beam_tick := -1

func _tick_suppression_reaction(delta: float) -> void:
	suppress_brake_left = maxf(suppress_brake_left - delta, 0.0)
	var vel := fm.velocity
	if vel.length_squared() < 25.0: return
	var path_start := global_position + vel.normalized() * 35.0
	var path_end := global_position + vel * SUPPRESS_PATH_LOOKAHEAD_S
	var player := Game.live_player()
	if is_instance_valid(player):
		var lb = player.get("last_beam")
		if lb is Dictionary and not lb.is_empty():
			var tick := int(lb.get("tick", -1))
			if tick != _last_seen_beam_tick and tick >= 0:
				_last_seen_beam_tick = tick
				var b_from: Vector3 = lb.get("origin", Vector3.ZERO)
				var b_to: Vector3 = lb.get("point", Vector3.ZERO)
				if b_from != b_to and Ballistics.segment_distance(b_from, b_to, path_start, path_end) <= SUPPRESS_BEAM_RADIUS:
					suppress_brake_left = SUPPRESS_BRAKE_DURATION
		if projectile_container != null:
			# Only live rounds, excluding smoke, debris and other effects.
			for child in Game.group_snapshot(get_tree(), "rounds_%d" % player.get_instance_id()):
				if child is Projectile and child.get_parent() == projectile_container and child.shooter == player:
					var p_pos: Vector3 = child.global_position
					var p_vel: Vector3 = (-child.global_basis.z) * child.speed
					var p_end := p_pos + p_vel * 0.6
					if not Ballistics.swept_bounds_overlap(p_pos, p_end, path_start, path_end, SUPPRESS_PROJ_RADIUS): continue
					if Ballistics.segment_distance(p_pos, p_end, path_start, path_end) <= SUPPRESS_PROJ_RADIUS:
						suppress_brake_left = maxf(suppress_brake_left, SUPPRESS_SHOT_BRAKE_S)
						break
	if suppress_brake_left > 0.0:
		fm.speed = move_toward(fm.speed, fm.min_speed * 0.35, fm.brake * 2.2 * delta)

func _local_incoming() -> Array[Node]:
	if not _in_decision: return _collect_local_incoming()
	if _local_snapshot == null: _local_snapshot = _collect_local_incoming()
	return _local_snapshot

func _collect_local_incoming() -> Array[Node]:
	return incoming_missiles()

func _pick_intercept_missile() -> Node3D:
	var best: Node3D = null
	var best_d := VULCAN_INTERCEPT_RANGE
	var fwd := forward()
	for m in _local_incoming():
		if not is_instance_valid(m) or m.is_queued_for_deletion(): continue
		var offset: Vector3 = m.global_position - global_position
		var d := offset.length()
		if d > best_d or d < 15.0: continue
		if Ballistics.angle_off_boresight(fwd, offset) > VULCAN_INTERCEPT_CONE_DEG: continue
		best_d = d
		best = m
	return best

func _try_vulcan_intercept() -> bool:
	if weapons_locked() or in_transform() or is_staggered() or saber_active(): return false
	if gun_cooldown > 0.0 or vulcan_overheated or projectile_container == null or profile == null or not profile.has_vulcan(): return false
	var threat := _pick_intercept_missile()
	if threat == null: return false
	var next_idx := (_gun_cycle + 1) % 2
	var origin := global_transform * _vulcan_muzzle_local(next_idx)
	var m_speed := float(threat.get("speed")) if threat.get("speed") != null else 0.0
	var m_vel := (-threat.global_basis.z) * m_speed
	var lead := Ballistics.intercept_point(origin, threat.global_position, m_vel, SuitProfile.vulcan_speed())
	if not _path_clear(origin, lead): return false
	_gun_cycle += 1
	gun_cooldown = profile.vulcan_interval
	var dir := (lead - origin).normalized()
	dir = (dir + _spread(0.004, dir)).normalized()
	var proj := Projectile.vulcan(projectile_container, origin, dir, self,
		profile.vulcan_damage * damage_mult, Color(1.0, 0.62, 0.62, 0.95))
	UpgradeFX.vulcan_flash(projectile_container, origin)
	if proj != null:
		UpgradeFX.attach_vulcan_tracer(proj, dir)
	Audio.play_3d("vulcan", origin, -12.0, randf_range(0.94, 1.08), 6000.0)
	vulcan_heat = minf(vulcan_heat + VULCAN_HEAT_PER_SHOT, 1.0)
	if vulcan_heat >= 1.0 and not vulcan_overheated:
		vulcan_overheated = true
		vulcan_jam_left = VULCAN_JAM_MIN
	gun_fired.emit()
	return true

func _drive_weapons(delta: float) -> void:
	_tick_suppression_reaction(delta)
	var dist := global_position.distance_to(_aim_pos())
	_drive_throttle(dist)
	_drive_shield(dist)
	for m in incoming_missiles():
		if is_instance_valid(m) and global_position.distance_to(m.global_position) < MISSILE_SHIELD_RANGE:
			raise_shield()
			break
	_drive_flares(delta)
	# Prioritize head vulcan point-defense against incoming missiles inside the frontal cone.
	if _try_vulcan_intercept():
		return
	_drive_heavy(delta) # GUS-W1
	# Legacy try_saber immediately takes over velocity and ignores avoidance.
	# Do not start that dash in this policy; safe melee integration is GUS-003.
	if rifle_mag <= 0 and not rifle_reloading and rifle_count > 0: reload_rifle()
	elif rifle_cooldown <= 0.0 and not rifle_reloading and has_rifle() and dist < beam_range and Ballistics.angle_off_boresight(forward(), _aim_pos() - global_position) < beam_cone_deg + 4.0 * skill:
		var origin := global_transform * _rifle_muzzle_local(0)
		if shot_clear(origin, rifle_aim_point(origin, observed_target, true)): fire_beam(true, observed_target, true)
	# While waiting for the next burst no result of the sweep can be used.
	if not _burst_hold and _burst_timer > 0.0: return
	if not gun_window():
		if _burst_hold: rejected_gun_frames += 1
		_burst_hold = false
		return
	if _burst_hold:
		if _burst_timer <= 0.0:
			_burst_hold = false
			_burst_timer = lerpf(1.1, 0.35, skill)
		else: _fire_checked(true, observed_target) # gun_window() just passed in this same call.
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
		avoidance_active = offset.length() < AVOID_RADIUS_M or (closing > 0.0 and closest < AVOID_RADIUS_M and t < horizon)
		if avoidance_active:
			var side := offset.normalized().cross(Vector3.UP)
			if side.length_squared() < 0.01: side = right()
			desired = (side.normalized() * avoidance_side - offset.normalized() * 0.45 + Vector3.UP * 0.15).normalized()
	return super._blend_safety(desired)

func _drive_throttle(dist: float) -> void:
	super._drive_throttle(dist)
	if suppress_brake_left > 0.0:
		fm.boosting = false
		fm.throttle = 0.0
	elif avoidance_active:
		fm.boosting = false
		fm.throttle = 0.15
	elif state == State.ATTACK and dist < CIRCLE_BRAKE_DIST_M and Ballistics.angle_off_boresight(forward(), _aim_pos() - global_position) > CIRCLE_BRAKE_DEG:
		# 12-12: close and nose far off the target -> slow down so the turn tightens (it used to orbit at ~1 km, 54 s no shot)
		fm.boosting = false
		fm.throttle = 0.2

## 12-12: was 450 m; a rifle-only Gustav orbiting a slow / static Xi at 450-630 m kept triggering avoidance
## (steer sideways and away), so its nose never reached the firing cone.
var AVOID_RADIUS_M: float = Tuning.f("gustav.avoid_radius_m", 250.0)
const CIRCLE_BRAKE_DIST_M := 1600.0
const CIRCLE_BRAKE_DEG := 30.0
const OVERSHOOT_DIST_M := 900.0
const OVERSHOOT_DEG := 60.0
const EXTEND_OUT_M := 1500.0

## GUS-W1 (user 12-09, Simulation testbed only): random loadout - rifle only / bazooka only / both.
## Bazooka: 5 straight unguided rounds. Wrist grenade pod (left forearm): GRENADE_ROUNDS straight rounds;
## The held prop follows the palm. GustavMotionLayer owns the complete arm response.
enum Loadout { NONE = -1, RIFLE, BAZOOKA, BOTH }
const LOADOUT_NAMES := ["rifle", "bazooka", "both"]
const BAZOOKA_GLB := "res://assets/models/gustav_weapons/gustav_bazooka.glb"
const POD_GLB := "res://assets/models/gustav_weapons/gustav_grenade_pod.glb"
const BAZOOKA_REST_R := Vector3(0.269, 0.02, -0.025)
const BAZOOKA_REST_L := Vector3(-0.230, 0.035, 0.045)
const POD_REST := Vector3(-0.222, 0.142, -0.009)
const BAZOOKA_REAR_LOCAL := Vector3(0, 0.045, 0.425)
var BAZOOKA_ROUNDS: int = Tuning.i("gustav.bazooka_rounds", 5)
var GRENADE_ROUNDS: int = Tuning.i("gustav.grenade_rounds", 2)
var BAZOOKA_INTERVAL: float = Tuning.f("gustav.bazooka_interval_s", 1.2)
var GRENADE_INTERVAL: float = Tuning.f("gustav.grenade_interval_s", 0.6)
var BAZOOKA_RANGE := Vector2(Tuning.f("gustav.bazooka_min_range_m", 600.0), Tuning.f("gustav.bazooka_max_range_m", 2000.0))
var BAZOOKA_CONE_DEG: float = Tuning.f("gustav.bazooka_fire_cone_deg", 6.0)
var RIFLE_BASE_SPREAD_DEG: float = Tuning.f("gustav.rifle_base_spread_deg", 0.14)
var BAZOOKA_TURN_RATE: float = Tuning.f("gustav.bazooka_turn_rate_rad_s", 0.75) # Missile.TURN_FLOOR 0.55 still applies
var BAZOOKA_TURN_ACCEL: float = Tuning.f("gustav.bazooka_turn_accel_rad_s2", 1.2)
var BAZOOKA_SEEKER_CONE_DEG: float = Tuning.f("gustav.bazooka_seeker_cone_deg", 30.0)
var BAZOOKA_LIFETIME_S: float = Tuning.f("gustav.bazooka_lifetime_s", 20.0)
var WRIST_GRENADE_LIFETIME_S: float = Tuning.f("gustav.grenade_lifetime_s", 20.0)
var GRENADE_RANGE: float = Tuning.f("gustav.grenade_range_m", 1000.0)
var GRENADE_CONE_DEG: float = Tuning.f("gustav.grenade_fire_cone_deg", 12.0)
const HATCH_OPEN_S := 0.15
var loadout: int = Loadout.NONE
var bazooka_ammo := 0
var grenade_ammo := 0
var bazooka_dropped := false
var bazooka_shots := 0
var bazooka_hits := 0
var grenade_shots := 0
var grenade_hits := 0
var bazooka_node: Node3D
var pod_node: Node3D
var _heavy_cd := 0.0
var _hatch_open_left := -1.0
## GUS-M1 contract: true while a weapon pose owns the arm bones (motion layer fades out). W1 writes no arm bones, so it stays false until GUS-W2.
var gus_arm_pose_busy := false

func setup_loadout(kind: int) -> void:
	loadout = kind
	var skels := find_children("*", "Skeleton3D", true, false)
	if skels.is_empty(): return
	var skel: Skeleton3D = skels[0]
	bazooka_ammo = BAZOOKA_ROUNDS if kind != Loadout.RIFLE else 0
	grenade_ammo = GRENADE_ROUNDS
	pod_node = _attach_weapon(skel, "LowerArm.L", POD_GLB, POD_REST)
	if kind == Loadout.BAZOOKA:
		bazooka_node = _attach_weapon(skel, "Hand.R", BAZOOKA_GLB, BAZOOKA_REST_R)
		for m in find_children("tripo_part_237", "MeshInstance3D", true, false): m.visible = false
	elif kind == Loadout.BOTH:
		bazooka_node = _attach_weapon(skel, "Hand.L", BAZOOKA_GLB, BAZOOKA_REST_L)

func _attach_weapon(skel: Skeleton3D, bone: String, path: String, rest: Vector3) -> Node3D:
	var idx := skel.find_bone(bone)
	if idx < 0 or not ResourceLoader.exists(path): return null
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	var w: Node3D = load(path).instantiate()
	ba.add_child(w)
	w.transform = skel.get_bone_global_rest(idx).affine_inverse() * Transform3D(Basis(), rest)
	return w

func has_rifle() -> bool:
	return loadout != Loadout.BAZOOKA

func grenade_ready() -> bool:
	return pod_node != null and grenade_ammo > 0 and (loadout != Loadout.BOTH or bazooka_dropped)

# Xi's beam sound, pitched down so Gustav reads heavier and is told apart by ear.
func _play_rifle_sound() -> void:
	var pitch := randf_range(0.84, 0.90)
	if is_player: Audio.play_self("xi_beam_rifle", -5.0, pitch)
	else: Audio.play_3d("xi_beam_rifle", global_position, -3.0, pitch, _shot_audio_range())

func fire_beam(trigger: bool, target: Node3D = null, lead := false) -> bool:
	if trigger and not has_rifle(): return false
	return super.fire_beam(trigger, target, lead)

func drop_bazooka() -> bool:
	if loadout != Loadout.BOTH or bazooka_dropped or not is_instance_valid(bazooka_node): return false
	bazooka_dropped = true
	FX.dropped_weapon(_wreck_fx_parent(), bazooka_node, fm.velocity - right() * 8.0 + Vector3.UP * 3.0)
	bazooka_node = null
	return true

## Straight unguided round (Missile body, target null) from `origin` toward the observed lead point.
## `seek` = weak-seeker bazooka round (user 12-10): tracks `observed_target` until it leaves the seeker cone.
func _straight_round(origin: Vector3, speed: float, damage: float, seek := false) -> Missile:
	var aim := Ballistics.intercept_point(origin, _aim_pos(), observed_velocity, speed)
	var r := Missile._configure(origin, origin.direction_to(aim), observed_target if seek else null, self, damage)
	r.blast_radius_override = FX.ROCKET_EXPL_R
	r.no_reacquire = not seek
	r.lifetime = BAZOOKA_LIFETIME_S if seek else WRIST_GRENADE_LIFETIME_S
	r.trail_level = Missile.Trail.HIGH
	r.speed = speed
	r.max_speed = speed
	if seek: # 12-19 user: rockets = the ordinary missile (fast, straight, small correction; speed / range in sim_tuning)
		r.make_straight()
		r.speed = r.max_speed
		r.expire_blast = true
	r.launch_vel = Vector3.ZERO
	Missile._attach(projectile_container, r, origin)
	return r

var BAZOOKA_SPEED_MPS: float = Tuning.f("gustav.bazooka_speed_mps", 300.0)
var WRIST_GRENADE_SPEED_MPS: float = Tuning.f("gustav.grenade_speed_mps", 200.0)

func gus_fire_bazooka() -> bool:
	if bazooka_ammo <= 0 or not is_instance_valid(bazooka_node) or _heavy_cd > 0.0 or projectile_container == null: return false
	var muzzle_n := bazooka_node.find_child("muzzle", true, false) as Node3D
	var muzzle: Vector3 = muzzle_n.global_position if muzzle_n != null else bazooka_node.global_position
	var r := _straight_round(muzzle, BAZOOKA_SPEED_MPS, NuSpecW1.BAZOOKA_DAMAGE, true)
	r.detonated.connect(func(v): if v is FlightBody: bazooka_hits += 1)
	FX.bazooka_fire(projectile_container, muzzle, bazooka_node.global_transform * BAZOOKA_REAR_LOCAL, -r.global_basis.z, hull_radius() * 0.6)
	bazooka_ammo -= 1
	bazooka_shots += 1
	_heavy_cd = BAZOOKA_INTERVAL
	return true

func fire_wrist_grenade() -> bool:
	if not grenade_ready() or _heavy_cd > 0.0 or projectile_container == null: return false
	var hatch := pod_node.find_child("pod_hatch_pivot", true, false) as Node3D
	if _hatch_open_left < 0.0: # open first, fire once open
		_hatch_open_left = HATCH_OPEN_S
		if hatch != null: hatch.create_tween().tween_property(hatch, "rotation:x", deg_to_rad(-90.0), HATCH_OPEN_S)
		return false
	if _hatch_open_left > 0.0: return false
	var n := GRENADE_ROUNDS - grenade_ammo + 1
	var port := pod_node.find_child("pod_launch_%d" % n, true, false) as Node3D
	var origin: Vector3 = port.global_position if port != null else pod_node.global_position
	var r := _straight_round(origin, WRIST_GRENADE_SPEED_MPS, profile.grenade_damage)
	r.detonated.connect(func(v): if v is FlightBody: grenade_hits += 1)
	FX.launch_flash(projectile_container, origin, 0.6)
	var wh := pod_node.find_child("pod_warhead_%d" % n, true, false) as Node3D
	if wh != null: wh.visible = false
	grenade_ammo -= 1
	grenade_shots += 1
	_heavy_cd = GRENADE_INTERVAL
	return true

func _in_window(dist_max: float, cone: float, dist_min := 0.0) -> bool:
	if not is_instance_valid(observed_target) or not observed_target.alive: return false
	if weapons_locked() or in_transform() or is_staggered() or saber_active(): return false
	var off := _aim_pos() - global_position
	return off.length() >= dist_min and off.length() <= dist_max and Ballistics.angle_off_boresight(forward(), off) < cone

func _drive_heavy(delta: float) -> void:
	_heavy_cd = maxf(_heavy_cd - delta, 0.0)
	if _hatch_open_left > 0.0: _hatch_open_left = maxf(_hatch_open_left - delta, 0.0)
	if loadout == Loadout.NONE: return
	var close := _in_window(GRENADE_RANGE, GRENADE_CONE_DEG)
	if loadout == Loadout.BOTH and not bazooka_dropped and (bazooka_ammo <= 0 or close): drop_bazooka()
	if _heavy_cd > 0.0: return
	if close and grenade_ready():
		fire_wrist_grenade()
	elif bazooka_ammo > 0 and _in_window(BAZOOKA_RANGE.y, BAZOOKA_CONE_DEG, BAZOOKA_RANGE.x):
		var origin: Vector3 = bazooka_node.global_position if is_instance_valid(bazooka_node) else global_position
		if shot_clear(origin, _aim_pos()): gus_fire_bazooka()
