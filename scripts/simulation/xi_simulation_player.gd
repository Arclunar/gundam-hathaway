extends PlayerController
## Simulation-only coordinator/body bridge. Classic uses PlayerController itself.
const Dynamics = preload("res://scripts/simulation/flight_dynamics.gd")
const Adapter = preload("res://scripts/simulation/flight_input_adapter.gd")
const Combat = preload("res://scripts/simulation/weapon_controller.gd")
const Pose = preload("res://scripts/simulation/weapon_pose.gd")
const Aim = preload("res://scripts/simulation/aim_controller.gd")
const XiBeam = preload("res://scripts/simulation/xi_beam.gd")
const Targeting = preload("res://scripts/simulation/sim_targeting.gd")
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
var targeting = Targeting.new()
# V2-10: 70 ms muzzle charge, then a same-tick hit test from the muzzle snapshot of that tick.
const BEAM_CHARGE := 0.07
const CHARGE_MAX_M := 5.0 # spec §8 v2b charge glow diameter
const CHARGE_FORWARD := 0.0 # spec §10: centred on the muzzle (was 1.5 m in §8)
var charge_left := 0.0
var _charge_sprite: Sprite3D
var last_beam := {} # {tick, origin, point, collider, charge, mode} for tests/HUD
var last_hit_msec := -1 # HUD: Time.get_ticks_msec() of the last rifle beam that damaged a hostile (-1 never)
var last_hit_tick := -1 # same, physics tick id
# D8 semi-auto assist (C toggles, = automatic fire control). HUD reads these; the coarse reticle is drawn by the HUD.
var assist_snapped := false # this tick the aim point snapped onto the selected target
var assist_locked := false # semi-auto on and the lock is complete
var lock_tones := 0 # lock tones played (tests)
var _was_assist_locked := false
func semi_auto() -> bool:
	return input_adapter.automatic_fire_control
const CHARGE_DAMAGE_GAIN := 2.0 # D7: full charge = x3 damage
const CHARGE_WIDTH_GAIN := 1.5 # D7: full charge = x2.5 beam width
# V2-08 weapons
const SLASH_REACH := 110.0 # m, hull-scale reach in front
const SLASH_CONE := deg_to_rad(70.0)
## D4 / mot007 §A.3-A.4 combo stages: input window, switch point (hold_end), length, strike time, damage / reach factors.
const SLASH_STAGES := {
	1: {"window": [0.22, 0.70], "switch": 0.63, "length": 1.14, "impact": 0.40, "damage": 1.0, "reach": 1.0},
	2: {"window": [0.08, 0.52], "switch": 0.45, "length": 0.95, "impact": 0.24, "damage": 0.8, "reach": 1.2},
	3: {"window": [], "switch": INF, "length": 1.20, "impact": 0.30, "damage": 1.5, "reach": 1.2},
}
## D5 (Helldivers 2 feel): random cone around the barrel direction, applied after the muzzle snapshot.
## Tentative values, also listed in tools/xi_test_README.md.
const SPREAD_BASE_DEG := 0.2 # steady hover
const SPREAD_PER_RAD_S_DEG := 2.5 # + per rad/s of hull angular velocity
const SPREAD_HIT_KICK_DEG := 3.0 # jump when hit
const SPREAD_HIT_RECOVER_S := 1.2 # time constant of the hit recovery
const SPREAD_MAX_DEG := 8.0
var spread_hit_bloom := 0.0 # deg, decays
var spread_debug := false # F3 toggles the debug circle (default hidden)

func spread_deg() -> float:
	var w: float = dynamics.angular_velocity.length() if dynamics != null else 0.0
	return minf(SPREAD_BASE_DEG + SPREAD_PER_RAD_S_DEG * w + spread_hit_bloom, SPREAD_MAX_DEG)

## Uniform random direction inside the current spread cone around `dir`.
func spread_dir(dir: Vector3) -> Vector3:
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.97 else Vector3.RIGHT).normalized()
	var off := side.rotated(dir, randf() * TAU)
	return dir.rotated(off, deg_to_rad(spread_deg()) * sqrt(randf())).normalized()

## Vulcan path (FlightBody._fire_vulcan_round adds this to the unit direction): same cone as the rifle,
## offset taken in the plane perpendicular to the shot; the base jitter is flattened onto that plane too.
func _spread(amount: float, dir := Vector3.ZERO) -> Vector3:
	if dir == Vector3.ZERO: return super._spread(amount)
	var d := dir.normalized()
	return (spread_dir(d) - d) + super._spread(amount).slide(d)

var slash_left := 0.0 # >0 while any combo stage plays (locks rifle and shield)
var slash_stage := 0 # 0 idle, 1..3 current combo stage
var slash_time := 0.0 # seconds into the current stage
var _slash_queued := false
var _slash_hit_done := true
var _shield_was_held := false
var _funnel_override := -1
var missiles_launched := 0 # Simulation count, for tests/HUD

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
	funnel_launch_sound = "xi_missile_launch"
	_install_lean_aliases()
	# D3: the Classic XI 'detect' beep (xi_detect every 1.5 s, not tied to any sensor state) is the ding-ding; off in Simulation.
	if _detect_timer != null: _detect_timer.stop()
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
	command.speed_scale = lerpf(1.0, 1.5, cruise_morph) # cruise form raises the speed limit smoothly
	_tick_weapons(delta) # existing vulcan/funnel/shield cooldowns and timers (Classic weapon clocks)
	targeting.update(self, command.cycle_target)
	var rifle_allowed: bool = slash_left <= 0.0
	var trigger_pressed: bool = command.primary_pressed
	var trigger_held: bool = command.primary_held
	if not rifle_allowed:
		command.primary_pressed = false
		command.primary_held = false
	combat.prepare(command,delta)
	command.primary_pressed = trigger_pressed # other weapons read the real trigger
	command.primary_held = trigger_held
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
	assist_snapped = false
	assist_locked = command.automatic_fire_control and is_instance_valid(lock) and lock.is_locked()
	if assist_locked and not _was_assist_locked:
		lock_tones += 1
		Audio.play_self("ui_confirm", -6.0) # D8 lock tone
	_was_assist_locked = assist_locked
	if not command.fps_aim and command.automatic_fire_control and is_instance_valid(lock) and is_instance_valid(lock.target):
		aim_target = lock.target.global_position # D8 semi-auto: snap the aim point to the target
		assist_snapped = true
	desired_aim_point = aim_target
	weapon_pose.look_override = Vector2(-camera.orbit.x, -camera.orbit.y) if (is_instance_valid(camera) and camera.has_method("orbiting") and camera.orbiting()) else null
	muzzle_snapshot = weapon_pose.evaluate(command,combat.raise_amount,aim_target,delta)
	if muzzle_snapshot.valid:
		actual_aim_point = muzzle_snapshot.transform.origin+muzzle_snapshot.forward*10000.0
		var barrel_query := PhysicsRayQueryParameters3D.create(muzzle_snapshot.transform.origin,actual_aim_point)
		barrel_query.exclude = [get_rid()]
		var barrel_hit := get_world_3d().direct_space_state.intersect_ray(barrel_query)
		if not barrel_hit.is_empty(): actual_aim_point = barrel_hit.position
	spread_hit_bloom *= exp(-delta / SPREAD_HIT_RECOVER_S)
	_tick_beam(delta)
	_tick_secondary_weapons(delta)
	# Compatibility display fields are one-way mirrors, never authorization inputs.
	rifle_mag = combat.ammo
	rifle_cooldown = combat.cooldown
	rifle_reloading = combat.reload_left > 0.0
	reload_timer = combat.reload_left

func _tick_beam(delta: float) -> void:
	if charge_left > 0.0:
		charge_left -= delta
		if is_instance_valid(_charge_sprite) and muzzle_snapshot.valid:
			_charge_sprite.global_position = muzzle_snapshot.transform.origin + muzzle_snapshot.forward * CHARGE_FORWARD
			var k := 1.0 - charge_left / BEAM_CHARGE
			# spec §9.1: scale 0.3 -> 1.0, modulate x1 -> x3, extra x1.3 flicker in the last 15 ms.
			_charge_sprite.pixel_size = XiBeam.capped_pixel_size(_charge_sprite, CHARGE_MAX_M * lerpf(0.3, 1.0, k), 0.04) # spec §10
			var e := lerpf(1.0, 3.0, k) * (1.3 if charge_left < 0.015 else 1.0)
			_charge_sprite.modulate = Color(e, e, e)
		if charge_left <= 0.0:
			charge_left = 0.0
			if is_instance_valid(_charge_sprite): _charge_sprite.queue_free()
			_release_beam()
		return
	if is_instance_valid(projectile_container) and combat.authorize(muzzle_snapshot,command.tick_id):
		charge_left = BEAM_CHARGE
		_charge_sprite = Sprite3D.new()
		_charge_sprite.texture = XiBeam.MUZZLE_FLARE_NOSTAR
		_charge_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_charge_sprite.shaded = false
		_charge_sprite.no_depth_test = true # only lives for the 70 ms charge; keeps it in front of the own forearm
		_charge_sprite.render_priority = 1
		var add := StandardMaterial3D.new() # additive + unclamped modulate (vertex colour carries it)
		add.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		add.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		add.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add.no_depth_test = true
		add.render_priority = 1
		add.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		add.vertex_color_use_as_albedo = true
		add.albedo_texture = XiBeam.MUZZLE_FLARE_NOSTAR
		_charge_sprite.material_override = add
		projectile_container.add_child(_charge_sprite)
		_charge_sprite.global_position = muzzle_snapshot.transform.origin + muzzle_snapshot.forward * CHARGE_FORWARD
		_charge_sprite.pixel_size = CHARGE_MAX_M * 0.3 / float(XiBeam.MUZZLE_FLARE_NOSTAR.get_width())

## Charge done: this tick's muzzle snapshot, full-range hit test, damage and visuals in the same tick.
func _release_beam() -> void:
	if not muzzle_snapshot.valid: return
	var origin: Vector3 = muzzle_snapshot.transform.origin
	var dir: Vector3 = spread_dir(muzzle_snapshot.forward) # D5: after the snapshot; the snapshot itself stays exact
	var result := XiBeam.hitscan(self, origin, dir)
	var victim = result["collider"]
	var charged: float = combat.charge if combat.mode == Combat.Mode.CHARGE else 0.0 # D7
	if victim != null and victim != self and (not victim.has_method("is_hostile_to") or victim.is_hostile_to(self)):
		victim.take_damage(profile.rifle_damage*damage_mult*RIFLE_DAMAGE_MULT*(1.0 + CHARGE_DAMAGE_GAIN*charged), self, Damage.Type.BEAM)
		last_hit_msec = Time.get_ticks_msec()
		last_hit_tick = command.tick_id
	else: victim = null
	XiBeam.spawn(projectile_container, self, origin, dir, result["point"], victim != null, 1.0 + CHARGE_WIDTH_GAIN*charged)
	last_beam = {"tick": command.tick_id, "origin": origin, "point": result["point"], "collider": victim, "charge": charged, "mode": combat.mode}
	combat.committed(muzzle_snapshot)
	weapon_pose.fire_recoil()
	Game.shots_fired += 1
	Game.beam_shots += 1
	Audio.play_self("xi_beam_rifle", -4.0)
	beam_fired.emit()

## V2-08 / D4: rifle = LMB, vulcan = hold 2 (with LMB too), saber = 3 (combo), missiles (F), shield (back side button).
func _tick_secondary_weapons(delta: float) -> void:
	var target: Node3D = lock.target if is_instance_valid(lock) and is_instance_valid(lock.target) else null
	# Vulcan: no arm motion; may fire in cruise and together with the rifle.
	if command.vulcan_held and slash_left <= 0.0:
		fire_gun(true, target)
	_tick_saber_combo(delta)
	weapon_pose.slashing = slash_left > 0.0
	# Missiles: F = 4, Space+F tap = 1, Space+F held = one at a time; no lock -> straight ahead.
	if command.missile_salvo: _launch_missiles(4, target)
	elif command.missile_single or command.missile_stream: _launch_missiles(1, target)
	# Shield: held = up; firing still allowed; locked while slashing.
	if command.shield_held and slash_left <= 0.0:
		if not _shield_was_held:
			if raise_shield(): play_model_action(_shield_clip("shield_up"))
		if shield_up:
			shield_timer = SHIELD_DURATION
			# The running segment finishes; the next one follows the current form (mot006 §6).
			if model_fsm != null and model_fsm.current_action().trim_suffix("_cruise") not in ["shield_up", "shield_hold"]:
				play_model_action(_shield_clip("shield_hold"))
		_shield_was_held = true
	elif _shield_was_held:
		_shield_was_held = false
		if shield_up:
			shield_timer = 0.0001 # existing _tick_shield lowers it and starts the cooldown
			play_model_action(_shield_clip("shield_down"))

## D2 / mot006 §6: in cruise form the shield plays the *_cruise clips so the wings stay deployed.
func _shield_clip(base: String) -> String:
	return base + "_cruise" if in_cruise_form() and anim_has(base + "_cruise") else base

## D4 / mot007 §A.3: 3 inside a stage's window chains the next stage whether or not it hit (r2).
## Presses before the switch point are buffered; after it they switch at once; one press per window.
func _tick_saber_combo(delta: float) -> void:
	if slash_stage == 0:
		if command.saber_pressed and not shield_up: _start_slash_stage(1)
		return
	slash_time += delta
	var st: Dictionary = SLASH_STAGES[slash_stage]
	var window: Array = st["window"]
	if command.saber_pressed and not window.is_empty() and slash_time >= window[0] and slash_time <= window[1]:
		_slash_queued = true
	if not _slash_hit_done and slash_time >= st["impact"]:
		_slash_hit_done = true
		_slash_strike(st["damage"], st["reach"])
	if _slash_queued and slash_time >= st["switch"]:
		_start_slash_stage(slash_stage + 1)
		return
	if slash_time >= st["length"]:
		slash_stage = 0
		slash_left = 0.0
		return
	slash_left = st["length"] - slash_time

func _start_slash_stage(stage: int) -> void:
	slash_stage = stage
	slash_time = 0.0
	slash_left = SLASH_STAGES[stage]["length"]
	_slash_queued = false
	_slash_hit_done = false
	play_model_action(SaberMotion.clip_name(model_anim, stage, in_cruise_form()))
	Audio.play_self("beam_saber", -3.0)

# shortcut: no S2/S3 lunge toward the target yet (mot007 §A.4); without one every stage swings in place.
func _slash_strike(damage_mult := 1.0, reach_mult := 1.0) -> void:
	var forward := -global_basis.z
	for unit in Game.live_hostiles_of(self):
		var to: Vector3 = unit.global_position - global_position
		if to.length() <= SLASH_REACH * reach_mult and forward.angle_to(to) <= SLASH_CONE:
			unit.take_damage(profile.saber_damage * damage_mult, self, Damage.Type.SABER)

func funnel_per_shot() -> int:
	return _funnel_override if _funnel_override > 0 else super.funnel_per_shot()

func _launch_missiles(count: int, target: Node3D) -> void:
	var aim_node := target
	if aim_node == null:
		# No lock: a short-lived marker straight ahead so the existing missile path flies forward.
		aim_node = Marker3D.new()
		projectile_container.add_child(aim_node)
		aim_node.global_position = global_position - global_basis.z * 3000.0
		get_tree().create_timer(12.0, false).timeout.connect(aim_node.queue_free)
	_funnel_override = count
	var before := funnel_count
	if fire_funnel(aim_node): missiles_launched += before - funnel_count
	_funnel_override = -1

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
	fm.throttle = clampf(fm.speed / dynamics.config.top_speed, 0.0, 1.0)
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
	var up := _body_up(motion)
	var vertical := motion != Vector3.ZERO and absf(up) > sqrt(maxf(1.0 - up * up, 0.0)) * 1.2
	translate_dir = Vector3.ZERO if vertical else motion # no fly_up/down clips; vertical shows as dash_u/d only when boosting
	_dash_anim_dir = ("u" if up > 0.0 else "d") if (fm.boosting and vertical) else (_dash_dir8(motion) if fm.boosting else "")

const LEAN_MAX_DEG := 36.0 # from the 18 deg back-tilted base pose to 18 deg forward at gear 3
const LEAN_RESPONSE := 3.0
var _lean := 0.0

func anim_has(clip: String) -> bool:
	return model_anim != null and model_anim.ready and model_anim.has(clip)

## "u"/"d" when moving mainly vertically without boost; reported as fly dir (clip may not exist yet).
func _vertical_dir() -> String:
	var motion := motion_direction()
	var up := _body_up(motion)
	if fm.boosting or motion == Vector3.ZERO or absf(up) <= sqrt(maxf(1.0 - up * up, 0.0)) * 1.2: return ""
	return "u" if up > 0.0 else "d"

## D6: up/down is judged on the thrust frame's up axis, so E while inverted still reads as "up".
func _body_up(motion: Vector3) -> float:
	return motion.dot(dynamics.cruise_heading.y.normalized())

func _fly_dir8() -> String:
	var vertical := _vertical_dir()
	if vertical != "": return vertical
	var dir := super._fly_dir8()
	return _lean_dir() if dir == "f" else dir

## V2-16 (MOT-002 §3 single-clip fallback): forward flight picks fly_f / lean_mid / lean_high by
## r = forward speed / current top speed, with 0.05 hysteresis.
var _lean_band := 0
func _lean_dir() -> String:
	var r: float = dynamics.linear_velocity.dot(-global_basis.z) / maxf(dynamics.config.top_speed * command.speed_scale if command != null else dynamics.config.top_speed, 1.0)
	var up := [0.40, 0.75]
	if _lean_band < 2 and r > up[_lean_band] + 0.025: _lean_band += 1
	elif _lean_band > 0 and r < up[_lean_band - 1] - 0.025: _lean_band -= 1
	if _lean_band == 1 and anim_has("fly_lean_mid"): return "lean_mid"
	if _lean_band == 2 and anim_has("fly_lean_high"): return "lean_high"
	return "f"

func _install_lean_aliases() -> void:
	if model_anim == null or not model_anim.ready: return
	var library: AnimationLibrary = model_anim.player.get_animation_library(ModelAnimator.DEFAULT_LIBRARY)
	for pair in [["cruise_lean_mid", "fly_lean_mid"], ["cruise_lean_high", "fly_lean_high"]]:
		if model_anim.has(pair[0]) and not library.has_animation(pair[1]):
			library.add_animation(pair[1], model_anim.player.get_animation(pair[0]))
			model_anim.actions[pair[1]] = true

func _on_hit_feedback(amount: float, source: Node3D, _type: int) -> void:
	spread_hit_bloom = maxf(spread_hit_bloom, SPREAD_HIT_KICK_DEG) # D5: being hit throws the aim off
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
	# V2-06: Z toggles the original cruise form (form_on/off, cruise_idle, panel weld).
	cruise_override = 1.0 if (command != null and command.cruise) else 0.0
	_tick_cruise_morph(delta)
	_tick_model_anim(delta)
	if is_instance_valid(model_pivot):
		var intent: Vector3 = command.translation
		# G1 (V2): whole-body lean follows actual forward speed / top speed, smoothed; boost leans further.
		var speed_ratio := clampf(dynamics.linear_velocity.dot(-global_basis.z) / dynamics.config.top_speed, -1.0, 1.0)
		var forward_ratio := maxf(speed_ratio, 0.0)
		# Transitional vertical pitch until fly_u/fly_d clips exist: climb -8, descend +10.
		var vertical_pitch := 0.0
		var dir := _vertical_dir()
		if dir == "u" and not anim_has("fly_u"): vertical_pitch = -8.0
		elif dir == "d" and not anim_has("fly_d"): vertical_pitch = 10.0
		_lean = lerpf(_lean, -LEAN_MAX_DEG * sqrt(forward_ratio) + 6.0 * clampf(-speed_ratio / 0.2, 0.0, 1.0) - (6.0 if fm.boosting else 0.0) + vertical_pitch, 1.0 - exp(-LEAN_RESPONSE * delta))
		model_pivot.rotation_degrees = Vector3(flight_pitch_deg + _lean + intent.z * 5.0, 0.0, -intent.x * 6.0)
	# G7: reuse the saber hit reaction for any hit on the Simulation Xi.
	if is_instance_valid(spin_pivot): spin_pivot.rotation_degrees = melee_hit_reaction.step(delta)
	_sync_xi_plumes()
	_update_engine_audio(delta)
