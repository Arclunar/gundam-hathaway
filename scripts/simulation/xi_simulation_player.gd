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
static var _charge_material: StandardMaterial3D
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
## R11 (user): the Xi's beam rifle kills a Gustav in one hit. Gustav00 armed = (hull 150 + I-field 120) x
## DURABILITY_MULT 1.6 = 432, beam I-field efficiency 1.0 -> 2000 is a 4.6x margin. Simulation Xi only
## (FlightBody.RIFLE_DAMAGE_MULT / profile.rifle_damage untouched, Classic unchanged).
const SIM_RIFLE_DAMAGE := 2000.0
const SIM_MICRO_MISSILE_DAMAGE := 600.0 # F / Space+F knee & arm missiles (was profile.funnel_damage = 7.8)
const SIM_FUNNEL_MISSILE_DAMAGE := 1200.0 # G rear-skirt funnel missiles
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

## E2: the vulcan (the only aim_point() caller) fires at the Y reticle point (semi-auto snap / ADS ray /
## boresight), not the hull nose; spread is added by _spread() afterwards.
func aim_point(origin: Vector3, target: Node3D, lead: bool, projectile_speed: float, beam_model := false, assist := false) -> Vector3:
	if is_instance_valid(defense_target) and target==defense_target: return target.global_position
	if threat_mode and target != null and target == threat_lock: # 12-18: lead the round like a flak solution
		return Ballistics.intercept_point(origin, target.global_position, -target.global_basis.z * float(target.get("speed")), maxf(projectile_speed, 1.0))
	if not simulation_ready or desired_aim_point == Vector3.ZERO: return super.aim_point(origin, target, lead, projectile_speed, beam_model, assist)
	return desired_aim_point

## Vulcan path (FlightBody._fire_vulcan_round adds this to the unit direction): same cone as the rifle,
## offset taken in the plane perpendicular to the shot; the base jitter is flattened onto that plane too.
func _spread(amount: float, dir := Vector3.ZERO) -> Vector3:
	if dir == Vector3.ZERO: return super._spread(amount)
	var d := dir.normalized()
	return (spread_dir(d) - d) + super._spread(amount).slide(d)

var slash_left := 0.0 # >0 while any combo stage plays (locks rifle and shield)
var slash_stage := 0 # 0 idle, 1..3 current combo stage
## R5: stages 2/3 lunge at the locked target; a finished/broken combo starts a cooldown.
const LUNGE_MAX_M := 400.0 # only lunge when the locked target is this close (centre to centre)
const LUNGE_SPEED := 900.0 # m/s while lunging (~0.25 s to close the full range)
const LUNGE_STOP_M := 70.0 # stop short of the target, inside SLASH_REACH (110 m)
const SABER_COOLDOWN_S := 0.6
var saber_cooldown_left := 0.0
var lunge_target: Node3D = null # set while a lunge is moving the hull
signal saber_refused(cooldown_left: float)
var slash_time := 0.0 # seconds into the current stage
var melee = null # MEL-001: MeleeSystem (melee lab only); null = the three-stage combo below
var _slash_queued := false
var _slash_hit_done := true
var _shield_was_held := false
var missiles_launched := 0 # Simulation count (micro + funnel), for tests

# PERF-002: the next enemy is built one step per frame while the last one is still falling; a whole suit at once was a
# 170 ms stall. Until deploy() it is a hidden visual tree: no group, Game registration, physics shape or sound.
var standby := false
var _stage := 0
var _staged_model: Node3D

func _ready() -> void:
	if standby:
		process_mode = Node.PROCESS_MODE_DISABLED
		collision_layer = 0
		collision_mask = 0
	else:
		super()

## True when nothing is left to build.
func stage_step() -> bool:
	match _stage:
		0:
			_staged_model = _mount_visual()
			visible = false # only now: hidden parts are left out when the hull is measured
		1: _apply_owner_materials()
		2: # its own copy of the clips, one file per frame
			for path in profile.model_anim_files:
				if prepared_clips.has(path) or not ResourceLoader.exists(path): continue
				prepared_clips[path] = ModelAnimator._extra_anims(path).map(func(clip): return [clip[0], clip[1].duplicate()])
				return false
		3: _bind_visual(_staged_model)
		_: return true
	_stage += 1
	return false

func deploy() -> void:
	while not stage_step(): pass
	standby = false
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	_ready()

func map_has_atmosphere() -> bool:
	return Game.active_map == null or Game.active_map.time_of_day.preset != TimeOfDay.Preset.SPACE

func initialize_simulation() -> void:
	if jet_drive and is_instance_valid(_model_skel) and not is_instance_valid(_arizeus_cruise):
		_arizeus_cruise = ArizeusCruise.new()
		_arizeus_cruise.setup(self)
	dynamics.environment_mode = Dynamics.EnvironmentMode.LIFT if map_has_atmosphere() else Dynamics.EnvironmentMode.SPACE
	dynamics.config.top_speed = profile.player_top_speed()
	profile.vulcan_damage *= Tuning.f("xi.vulcan_damage_mult", 5.0) # 12-11 user: stronger vulcan
	dynamics.reset(global_position, global_basis)
	_transformed = true # 12-18: no shell-burst second life here (this route never runs _tick_transform, so hp 0 left the suit stuck mid-transform and unkillable)
	input_adapter.mouse_sensitivity = dynamics.config.mouse_sensitivity
	assist_on = false
	combat.capacity = profile.rifle_magazine
	combat.ammo = combat.capacity
	combat.interval = profile.rifle_interval
	combat.reload_seconds = profile.rifle_reload_time
	weapon_pose.bind(self)
	funnel_launch_sound = "xi_missile_launch"
	if profile.id == SuitProfile.Id.PENELOPE:
		launcher_rounds = PENELOPE_MISSILES / missile_ammo.size()
		funnel_rounds = PENELOPE_FUNNELS
	for k in missile_ammo: missile_ammo[k] = launcher_rounds
	skirt_funnels_left = funnel_rounds
	missiles_left = missile_ammo_total()
	funnel_count = missile_ammo_total() # Classic HUD rows read funnel_count
	# Penelope has no knee/arm fold. Preserve ripple timing and live anchors.
	salvo_pose = null if profile.id == SuitProfile.Id.PENELOPE else MissileSalvoModifier.setup(_model_skel)
	if salvo_pose != null:
		if _form_weld is XiMovieMotion and _form_weld._flight_form != null:
			salvo_pose.movie = _form_weld._flight_form.salvo_rig
		_model_skel.add_child(salvo_pose)
		salvo_first_shot_s = MissileSalvoModifier.FIRST_SHOT_S
	if salvo_pose != null or profile.id == SuitProfile.Id.PENELOPE:
		_cache_launcher_offsets()
	flak_pose = FlakAimModifier.setup(_model_skel) # 12-10: key 1 arm raise (after the salvo modifier)
	if flak_pose != null: _model_skel.add_child(flak_pose)
	if profile.id != SuitProfile.Id.PENELOPE: FX.xi_port_decals(_model_skel) # R7-E: launcher port decals (visual only)
	_install_lean_aliases()
	# D3: the Classic XI 'detect' beep (xi_detect every 1.5 s, not tied to any sensor state) is the ding-ding; off in Simulation.
	if _detect_timer != null: _detect_timer.stop()
	damaged.connect(_on_hit_feedback)
	ifield_hit.connect(_on_hit_feedback)
	# Old scalar speed is compatibility telemetry only in this route.
	_publish_telemetry()
	simulation_ready = true

# E6: third-person Y reticle as a depth-tested 3D billboard beyond the hull, so the hull hides it.
# Texture/material are placeholders (existing 2D PNG); the artist owns the final look. 1P stays 2D.
const Y_RETICLE_TEX := preload("res://assets/ui/simulation/hud/aim/reticle_y_3d_normal.png") # E6 final art (bold strokes, mipmapped); weapon_hud swaps the on-target state
const Y_RETICLE_SCREEN_FRAC := 0.036 # sprite height as a fraction of screen height (12-23 user: was 0.06)
var y_reticle_3d_enabled := true
var y_reticle_3d: Sprite3D
var _replay_observer := false
## 12-18 user: an enemy running the full player stack (flight, weapons, model) driven by auto_pilot.
## No keyboard / window focus / camera / cockpit / HUD; sounds are positional.
var ai_enemy := false
const ArizeusCruise = preload("res://scripts/flight/arizeus_sim_cruise.gd")
var _arizeus_cruise: ArizeusCruise
var jet_drive := false

func arizeus_thrust() -> bool:
	return fm.boosting or velocity.length() > 60.0 or (command != null and (command.translation.length_squared() > 0.0025 or absf(command.vertical) > 0.05))

func sync_arizeus_cruise(active: bool) -> void:
	if is_instance_valid(_arizeus_cruise):
		_arizeus_cruise.sync(self, active)
## 12-18 user: AI enemy aim skill. The snapped aim point trails the target by ai_reaction_lag and wobbles by
## ai_point_noise_deg (same Difficulty fields BanditAI uses). null = exact aim.
var difficulty: Difficulty = null
var _ai_aim_of: Node3D
var _ai_aim_pos := Vector3.ZERO
var _ai_aim_phase := 0.0

func _ai_aim(t: Node3D, delta: float) -> Vector3:
	if t != _ai_aim_of:
		_ai_aim_of = t
		_ai_aim_pos = t.global_position
	_ai_aim_pos = _ai_aim_pos.lerp(t.global_position, 1.0 - exp(-delta / maxf(difficulty.ai_reaction_lag, 0.02)))
	_ai_aim_phase += delta
	var to := _ai_aim_pos - global_position
	var side := to.cross(Vector3.UP).normalized()
	var up := side.cross(to).normalized()
	var amp := to.length() * tan(deg_to_rad(difficulty.ai_point_noise_deg))
	return _ai_aim_pos + (side * sin(_ai_aim_phase * 1.7) + up * sin(_ai_aim_phase * 1.1 + 1.3)) * amp

func _sfx(name: String, vol_db := 0.0, pitch := 1.0) -> void:
	if ai_enemy: Audio.play_3d(name, global_position, vol_db, pitch)
	else: Audio.play_self(name, vol_db, pitch)

func set_replay_observer(enabled: bool) -> void:
	_replay_observer = enabled
	if enabled and is_instance_valid(y_reticle_3d): y_reticle_3d.hide()
	if is_instance_valid(cockpit_shield): _sync_cockpit_shield()

func _process(_delta: float) -> void:
	if not simulation_ready: return
	if jet_drive and command != null and preload("res://scripts/testbed/replay.gd").mode != "play":
		sync_arizeus_cruise(arizeus_thrust())
	var cam := get_viewport().get_camera_3d()
	var show: bool = not ai_enemy and not _replay_observer and y_reticle_3d_enabled and alive and not Settings.first_person and cam != null and desired_aim_point != Vector3.ZERO
	if y_reticle_3d == null:
		y_reticle_3d = Sprite3D.new()
		y_reticle_3d.name = "YReticle3D"
		y_reticle_3d.texture = Y_RETICLE_TEX
		y_reticle_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		y_reticle_3d.shaded = false
		y_reticle_3d.no_depth_test = false # the point: the hull occludes it
		y_reticle_3d.top_level = true
		add_child(y_reticle_3d)
	y_reticle_3d.visible = show
	if not show: return
	var eye := cam.global_position
	# Beyond the hull (2 suit heights past its centre), but never past the aim point itself.
	var dist := minf(eye.distance_to(global_position) + profile.target_height * 2.0, eye.distance_to(desired_aim_point))
	y_reticle_3d.global_position = eye + (desired_aim_point - eye).normalized() * dist
	y_reticle_3d.pixel_size = Y_RETICLE_SCREEN_FRAC * 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / float(Y_RETICLE_TEX.get_height())

func _input(event: InputEvent) -> void:
	# No parent input: the production handler would independently write aim state.
	if ai_enemy or not simulation_ready or not controls_enabled or get_tree().paused: return
	if event is InputEventFromWindow and event.window_id != get_window().get_window_id(): return
	# During playback V belongs to the free camera. Recorded HUD state comes from the adapter snapshot.
	if event is InputEventKey and event.physical_keycode == KEY_V and preload("res://scripts/testbed/replay.gd").mode == "play":
		return
	if auto_pilot != null and not (event is InputEventKey and event.physical_keycode in [KEY_V, KEY_J, KEY_F2, KEY_F3, KEY_F11]): return
	var was_enabled: bool = input_adapter.magnifier_enabled
	input_adapter.feed(event)
	if was_enabled != input_adapter.magnifier_enabled:
		notice.emit("放大镜已开启" if input_adapter.magnifier_enabled else "放大镜已关闭", 1.2)

func clear_simulation_input() -> void:
	input_adapter.clear()
	combat.cancel_requests()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and require_window_focus:
		clear_simulation_input()

func _physics_process(delta: float) -> void:
	if not alive and ai_enemy: _tick_dead(delta) # 12-18: the wreck falls / hides / frees like other units (an AI enemy dies here)
	if not simulation_ready or not alive: return
	var allowed := controls_enabled and (ai_enemy or get_window().has_focus() or not require_window_focus)
	if not allowed:
		input_adapter.clear()
		combat.cancel_requests()
	_input_allowed = allowed
	var intent
	if auto_pilot != null and allowed:
		intent = auto_pilot.sample(self, delta)
		if has_method("pedal_action"): # Gustav / Messer
			intent.pilot_deck = has_pedal()
			input_adapter.constrain(intent, delta)
	else:
		intent = input_adapter.sample(Engine.get_physics_frames(), delta, dynamics.config.max_angular_rate)
	command = intent
	var view_direction := -global_basis.z
	if is_instance_valid(camera):
		var view: Transform3D = camera.firing_view() if camera.has_method("firing_view") else camera.global_transform
		command.aim_ray_origin = view.origin
		command.aim_ray_direction = -global_basis.z
		if not command.head_look: view_direction = -view.basis.z
	else: # 12-18: no camera (AI enemy) - aim from the hull along the nose
		command.aim_ray_origin = global_position
		command.aim_ray_direction = -global_basis.z
	# Independent ADS view/aim: world-frame aim; body assist only writes turn_request.
	if command.fps_aim and not aim.active:
		aim.begin(view_direction)
		dynamics.target_attitude = dynamics.attitude # drop stale flight goal on entry
	elif not command.fps_aim and aim.active:
		aim.end()
		dynamics.target_attitude = dynamics.attitude # exit: flight reference restarts from the real body
	if aim.active:
		aim.mode = command.aim_mode
		command.turn_request += aim.update(command.aim_delta, global_basis, delta, command.force_independent)
		command.heading_follows_body = command.hand_aim # thrust reference stays put while the body turns to aim
		command.aim_ray_direction = aim.direction
	command.speed_scale = lerpf(1.0, CRUISE_SPEED_SCALE, cruise_morph) # cruise form raises the speed limit smoothly
	command.accel_scale = lerpf(1.0, CRUISE_ACCEL_SCALE, cruise_morph) # 12-10 user
	if has_pedal(): # 12-24 user: 2.5 times the speed on a flight board, reached in the same time
		command.speed_scale *= pedal_speed_mult
		command.accel_scale *= pedal_speed_mult
	command.turn_scale = lerpf(1.0, CRUISE_TURN_SCALE, cruise_morph) # 12-10 user
	command.brake_as_reverse = cruise_morph
	_tick_weapons(delta) # existing vulcan/funnel/shield cooldowns and timers (Classic weapon clocks)
	if infinite_ammo: flare_count = flare_mag_size()
	if command.flare_pressed: deploy_flares() # X
	if command.intercept_pressed or (command.intercept_held and _single_timer <= 0.0): _fire_intercept() # 4
	_flak_cd = maxf(_flak_cd - delta, 0.0)
	if infinite_ammo: flak_ammo = FLAK_ROUNDS
	if command.flak_pressed: fire_flak() # 1
	if flak_pose != null and flak_pose.advance(delta): _launch_flak()
	melee_guard.tick(self, delta) # R7-H: FlightBody ticks it in the _physics_process this one replaces (guard card froze at 2.0 s)
	_tick_threat_mode()
	# 12-24 perf: a sight line to every hostile; 20 looks a second, at once for the key or a lost target
	if command.cycle_target or not is_instance_valid(lock) or not is_instance_valid(lock.target) or (Engine.get_physics_frames() + get_instance_id()) % 3 == 0:
		targeting.update(self, command.cycle_target and not intercepting())
	if command.pilot_track > 0: targeting.select(self, command.pilot_track)
	# R3: Simulation skips PlayerController._think, so refresh the incoming-missile table here (intercept, HUD).
	_refresh_threats()
	_tick_threats(delta)
	var rifle_allowed: bool = slash_left <= 0.0 and not salvoing() # R6: no rifle during the salvo pose (ignored, not queued)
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
	if melee != null: melee.steer(self, delta) # a dash / bind / knock-back overrides this step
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
		if not ai_enemy: Audio.play_self("ui_confirm", -6.0) # D8 lock tone
	_was_assist_locked = assist_locked
	var snap := _weapon_target()
	if not command.fps_aim and command.automatic_fire_control and snap != null:
		aim_target = _ai_aim(snap, delta) if ai_enemy and difficulty != null and not snap is Missile else snap.global_position # D8 semi-auto: snap the aim point to the target (key 1 mode: the threat)
		assist_snapped = true
	desired_aim_point = aim_target
	_tick_fire_control_lock(delta)
	weapon_pose.look_override = Vector2(-camera.orbit.x, -camera.orbit.y) if (is_instance_valid(camera) and camera.has_method("orbiting") and camera.orbiting()) else null
	muzzle_snapshot = weapon_pose.evaluate(command,combat.raise_amount,aim_target,delta)
	if not weapon_pose.available and combat.raise_amount >= 0.999: # 12-11 Penelope: no Weapon.R rig -> fire from the profile's rifle muzzle
		var m: Vector3 = _muzzle_local[0] if not _muzzle_local.is_empty() else Vector3(profile.target_height * 0.2, profile.target_height * 0.1, -profile.target_height * 0.3)
		muzzle_snapshot.transform = Transform3D(global_basis, global_transform * m)
		muzzle_snapshot.forward = (aim_target - muzzle_snapshot.transform.origin).normalized()
		muzzle_snapshot.valid = muzzle_snapshot.forward.is_finite() and muzzle_snapshot.forward.is_normalized()
		muzzle_snapshot.raised = true
		muzzle_snapshot.source = "profile muzzle fallback (no rigid rifle rig)"
	if muzzle_snapshot.valid:
		actual_aim_point = muzzle_snapshot.transform.origin+muzzle_snapshot.forward*10000.0
		var barrel_query := PhysicsRayQueryParameters3D.create(muzzle_snapshot.transform.origin,actual_aim_point)
		barrel_query.exclude = [get_rid()]
		var barrel_hit := get_world_3d().direct_space_state.intersect_ray(barrel_query)
		if not barrel_hit.is_empty(): actual_aim_point = barrel_hit.position
	spread_hit_bloom *= exp(-delta / SPREAD_HIT_RECOVER_S)
	_tick_beam(delta)
	if command.defend_held and not command.vulcan_held: _tick_defense()
	_tick_secondary_weapons(delta)
	# Compatibility display fields are one-way mirrors, never authorization inputs.
	rifle_mag = combat.ammo
	rifle_cooldown = combat.cooldown
	rifle_reloading = combat.reload_left > 0.0
	reload_timer = combat.reload_left

## 12-11 user: STREAM rifle mode, a continuous beam. 12-18 user: fixed damage per second for every enemy
## (was max_hp / 0.5 s); 500/s still burns an armed Gustav (240 hull, no I-field) in about 0.5 s.
var STREAM_DPS: float = Tuning.f("xi.stream_dps", 500.0)
const STREAM_TRACK_RAD_S := 1.5 # max sweep rate of the stream beam toward its target (~86 deg/s)
var _stream_dir := Vector3.ZERO
var _stream_target: Node3D
var _stream_had_target := false
var _stream_beam: Node3D # one continuous beam (XiBeam.sustain), freed by its own fade once firing stops
## 12-11 user: one continuous beam sound. The shot's attack plays once, then its steady middle (0.42-0.72 s of
## 光束发射.wav) ping-pong loops until the beam stops. shortcut: no dedicated hum asset; swap the stream when art supplies one.
var _stream_hum: Node # AudioStreamPlayer; AudioStreamPlayer3D on an AI enemy (12-18)
var _stream_hum_left := 0.0 # beam must be refreshed within this time or the hum stops

func _stream_hum_on() -> void:
	_stream_hum_left = 0.08
	if _stream_hum == null:
		var s := Audio.rifle_hum_stream()
		if s == null: return
		_stream_hum = AudioStreamPlayer3D.new() if ai_enemy else AudioStreamPlayer.new()
		if ai_enemy: _stream_hum.max_distance = 4500.0
		_stream_hum.stream = s
		_stream_hum.volume_db = -6.0 + SoundBank.gain_db("xi_beam_rifle")
		_stream_hum.bus = Audio._bus_for("xi_beam_rifle")
		add_child(_stream_hum)
	if not _stream_hum.playing: _stream_hum.play()

func _tick_stream_hum(delta: float) -> void:
	if _stream_hum == null or not _stream_hum.playing: return
	_stream_hum_left -= delta
	if _stream_hum_left <= 0.0: _stream_hum.stop()

func _tick_stream(delta: float) -> void:
	if not (is_instance_valid(projectile_container) and combat.authorize(muzzle_snapshot, command.tick_id)): return
	var origin: Vector3 = muzzle_snapshot.transform.origin
	# 12-11 user: the beam keeps correcting onto the target while it fires (turn-rate limited sweep), instead of
	# staying where it started. Goal = fire-control target, else the lock target, else the aim point.
	# 12-11 user: the beam sticks to the target it started on; once that target dies it holds its direction (no
	# snap to the next lock) until the trigger is released and pressed again.
	var fresh: bool = not is_instance_valid(_stream_beam) or _stream_beam.age >= XiBeam.HOLD or _stream_dir == Vector3.ZERO
	if fresh:
		_stream_dir = muzzle_snapshot.forward
		_stream_target = fc_target if fc_locked() else _weapon_target()
		_stream_had_target = _stream_target != null
	var goal := Vector3.ZERO
	if _target_live(_stream_target) and not _smoke_between(_stream_target): goal = _stream_target.global_position
	elif not _stream_had_target and desired_aim_point != Vector3.ZERO: goal = desired_aim_point
	var want: Vector3 = (goal - origin).normalized() if goal != Vector3.ZERO else _stream_dir
	var ang := _stream_dir.angle_to(want)
	if ang > 0.0001: _stream_dir = _stream_dir.slerp(want, minf(1.0, STREAM_TRACK_RAD_S * delta / ang)).normalized()
	var dir: Vector3 = _stream_dir
	var result := XiBeam.hitscan(self, origin, dir, XiBeam.RANGE)
	var downed: Missile = _beam_missile(origin, result["point"]) if threat_mode else null
	if downed != null: # 12-18: key 1 mode
		downed.shot_down()
		result = {"point": downed.global_position, "collider": null}
	var victim = result["collider"]
	if victim != null and victim != self and (not victim.has_method("is_hostile_to") or victim.is_hostile_to(self)):
		if victim.has_method("take_damage"): victim.take_damage(STREAM_DPS * delta * damage_mult, self, Damage.Type.BEAM)
		last_hit_msec = Time.get_ticks_msec()
		last_hit_tick = command.tick_id
	else: victim = null
	if is_instance_valid(_stream_beam) and _stream_beam.age < XiBeam.HOLD: _stream_beam.sustain(origin, dir, result["point"])
	else: _stream_beam = XiBeam.spawn(projectile_container, self, origin, dir, result["point"], false, 0.8, profile.id == SuitProfile.Id.PENELOPE)
	if victim != null: _stream_beam.contact(result["point"])
	_stream_hum_on()
	last_beam = {"tick": command.tick_id, "origin": origin, "point": result["point"], "collider": victim, "charge": 0.0, "mode": combat.mode, "kill": false}
	combat.stream_tick(delta)

## The rifle's charge glow; the loading warm-up makes one too (its material took ~17 ms at the first shot).
static func charge_glow() -> Sprite3D:
	var glow := Sprite3D.new()
	glow.texture = XiBeam.MUZZLE_FLARE_NOSTAR
	glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	glow.shaded = false
	glow.no_depth_test = true # only lives for the 70 ms charge; keeps it in front of the own forearm
	glow.render_priority = 1
	if _charge_material == null:
		var add := StandardMaterial3D.new() # additive + unclamped modulate (vertex colour carries it)
		add.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		add.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		add.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add.no_depth_test = true
		add.render_priority = 1
		add.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		add.vertex_color_use_as_albedo = true
		add.albedo_texture = XiBeam.MUZZLE_FLARE_NOSTAR
		_charge_material = add
	glow.material_override = _charge_material
	return glow

func _tick_beam(delta: float) -> void:
	_tick_stream_hum(delta)
	if combat.mode == Combat.Mode.STREAM and charge_left <= 0.0:
		_tick_stream(delta)
		return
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
		_charge_sprite = charge_glow()
		projectile_container.add_child(_charge_sprite)
		_charge_sprite.global_position = muzzle_snapshot.transform.origin + muzzle_snapshot.forward * CHARGE_FORWARD
		_charge_sprite.pixel_size = CHARGE_MAX_M * 0.3 / float(XiBeam.MUZZLE_FLARE_NOSTAR.get_width())

## R13 (user): automatic fire control needs time to aim. While C is on with a target, lock_progress climbs
## 0 -> 1 in LOCK_TIME_S if the target is inside the LOCK_ARC_DEG arc and unobstructed (otherwise it falls back);
## target manoeuvre (its acceleration incl. turning, and the line-of-sight rate) slows it by (1 - maneuver), and a
## jink above JINK_ACCEL pushes it back. At 1 the lock tone repeats and the next rifle shot is a guaranteed kill.
## Manual (RMB, fps_aim) and an incomplete lock keep the normal hitscan rules. HUD reads lock_progress / maneuver.
## Paused 12-08 (user: converge first). false = old fire control (snap + hitscan), lock_progress stays 0.
var fire_control_lock := false
const LOCK_TIME_S := 1.5
const LOCK_DECAY_PER_S := 2.0 # progress lost per second out of arc / occluded
const LOCK_ARC_DEG := 70.0 # = the rifle's reach (weapon_pose)
const MANEUVER_ACCEL_FULL := 120.0 # m/s^2 target acceleration that counts as full manoeuvre
const MANEUVER_LOS_FULL_DEG := 25.0 # deg/s line-of-sight rate that counts as full manoeuvre
const MANEUVER_SMOOTH_S := 0.25
const JINK_ACCEL := 200.0 # m/s^2: above this the lock slides back
const JINK_DECAY_PER_S := 0.5
const LOCK_TONE := "xi_detect" # placeholder until the user supplies a lock alarm file
const LOCK_TONE_INTERVAL_S := 0.4
const KILL_FX_KIND := "std" # FX.missile_explosion size at the kill-shot hit point
var lock_progress := 0.0
var maneuver := 0.0
var fc_target: FlightBody
var fc_lock_tones := 0 # tests
var _fc_prev_vel := Vector3.ZERO
var _fc_prev_los := Vector3.ZERO
var _lock_tone_left := 0.0

func fc_locked() -> bool:
	return lock_progress >= 1.0 and is_instance_valid(fc_target) and fc_target.alive and not _smoke_between(fc_target)

func _tick_fire_control_lock(delta: float) -> void:
	var t: FlightBody = null
	if fire_control_lock and not intercepting() and command.automatic_fire_control and not command.fps_aim and is_instance_valid(lock) and lock.target is FlightBody and lock.target.alive:
		t = lock.target
	if t != fc_target:
		fc_target = t
		lock_progress = 0.0
		maneuver = 0.0
		if t != null:
			_fc_prev_vel = t.velocity
			_fc_prev_los = (t.global_position - global_position).normalized()
	if t == null or delta <= 0.0:
		_lock_tone_left = 0.0
		return
	var los := (t.global_position - global_position).normalized()
	var acc := (t.velocity - _fc_prev_vel).length() / delta
	var los_rate := rad_to_deg(_fc_prev_los.angle_to(los)) / delta
	_fc_prev_vel = t.velocity
	_fc_prev_los = los
	var m_now := clampf(maxf(acc / MANEUVER_ACCEL_FULL, los_rate / MANEUVER_LOS_FULL_DEG), 0.0, 1.0)
	maneuver = lerpf(maneuver, m_now, 1.0 - exp(-delta / MANEUVER_SMOOTH_S))
	if forward().angle_to(los) > deg_to_rad(LOCK_ARC_DEG) or not _fc_clear(t):
		lock_progress -= LOCK_DECAY_PER_S * delta
	elif acc > JINK_ACCEL:
		lock_progress -= JINK_DECAY_PER_S * delta
	else:
		lock_progress += delta / LOCK_TIME_S * (1.0 - maneuver)
	lock_progress = clampf(lock_progress, 0.0, 1.0)
	if fc_locked():
		_lock_tone_left -= delta
		if _lock_tone_left <= 0.0:
			if not ai_enemy: Audio.play_self(LOCK_TONE, -2.0)
			fc_lock_tones += 1
			_lock_tone_left = LOCK_TONE_INTERVAL_S
	else:
		_lock_tone_left = 0.0

func _fc_clear(t: Node3D) -> bool:
	if _smoke_between(t): return false
	var q := PhysicsRayQueryParameters3D.create(global_position, t.global_position)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.get("collider") == t

## Charge done: this tick's muzzle snapshot, full-range hit test, damage and visuals in the same tick.
func _release_beam() -> void:
	if not muzzle_snapshot.valid: return
	var origin: Vector3 = muzzle_snapshot.transform.origin
	var dir: Vector3 = spread_dir(muzzle_snapshot.forward) # D5: after the snapshot; the snapshot itself stays exact
	var kill := fc_locked() # R13: completed lock = guaranteed kill, no spread / lag / recoil
	var charged: float = combat.charge if combat.mode == Combat.Mode.CHARGE else 0.0 # D7
	var beam_range_m: float = lerpf(XiBeam.RANGE, XiBeam.CHARGE_RANGE, charged)
	var result := {}
	if kill:
		var to_t: Vector3 = fc_target.global_position - origin
		dir = to_t.normalized()
		result = {"point": origin + dir * maxf(to_t.length() - fc_target.hull_radius(), 0.0), "collider": fc_target}
	else:
		if threat_mode and command.automatic_fire_control and _target_live(threat_lock):
			var to_m: Vector3 = threat_lock.global_position - origin
			if to_m.length() < beam_range_m and dir.angle_to(to_m) < deg_to_rad(THREAT_BEAM_ASSIST_DEG): dir = to_m.normalized()
		result = XiBeam.hitscan(self, origin, dir, beam_range_m)
	var downed: Missile = _beam_missile(origin, result["point"]) if threat_mode else null
	if downed != null: # 12-18: key 1 mode, the beam shoots the round down
		downed.shot_down()
		result = {"point": downed.global_position, "collider": null}
		last_hit_msec = Time.get_ticks_msec()
	var victim = result["collider"]
	if victim != null and victim != self and (not victim.has_method("is_hostile_to") or victim.is_hostile_to(self)):
		victim.take_damage(SIM_RIFLE_DAMAGE*damage_mult*(1.0 + CHARGE_DAMAGE_GAIN*charged), self, Damage.Type.BEAM)
		if kill and victim.alive and not victim.invincible: victim.destroy(self, "fire-control kill") # a raised shield blocks beams
		if kill: FX.hit_burst(projectile_container, result["point"], 1.0) # the wreck show (destroy) does the big one
		last_hit_msec = Time.get_ticks_msec()
		last_hit_tick = command.tick_id
	else: victim = null
	XiBeam.spawn(projectile_container, self, origin, dir, result["point"], victim != null or downed != null, 1.0 + CHARGE_WIDTH_GAIN*charged, profile.id == SuitProfile.Id.PENELOPE)
	last_beam = {"tick": command.tick_id, "origin": origin, "point": result["point"], "collider": victim, "charge": charged, "mode": combat.mode, "kill": kill}
	combat.committed(muzzle_snapshot)
	if infinite_ammo and combat.ammo <= 0: combat.ammo = combat.capacity # R9: refill the instant it runs dry (heat / charge / R stay)
	weapon_pose.fire_recoil()
	Game.shots_fired += 1
	Game.beam_shots += 1
	_sfx("xi_beam_rifle", -4.0)
	beam_fired.emit()

## V2-08 / D4: rifle = LMB, vulcan = hold 2 (with LMB too), saber = 3 (combo), missiles (F), shield (back side button).
func _tick_secondary_weapons(delta: float) -> void:
	var target: Node3D = _weapon_target()
	# Vulcan: no arm motion; may fire in cruise and together with the rifle.
	if command.vulcan_held and slash_left <= 0.0 and not salvoing():
		fire_gun(true, target)
	_tick_saber_combo(delta)
	weapon_pose.slashing = slash_left > 0.0
	_tick_missiles(delta, target)
	# 12-11 user: Penelope test - the back side button fires the twin shoulder mega particle cannons instead of the shield.
	if profile.id == SuitProfile.Id.PENELOPE:
		mega_cd_left = maxf(0.0, mega_cd_left - delta)
		if command.shield_held and not _shield_was_held: _fire_mega_cannons(target)
		_tick_mega_cannons(delta)
		_shield_was_held = command.shield_held
	# Shield: held = up; firing still allowed; locked while slashing.
	elif command.shield_held and slash_left <= 0.0:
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

var MEGA_DAMAGE: float = Tuning.f("penelope.mega_damage", 2000.0) # per barrel per shot
var MEGA_WIDTH: float = Tuning.f("penelope.mega_width_mult", 2.5) # x the Xi rifle beam width
var MEGA_COOLDOWN: float = Tuning.f("penelope.mega_cooldown_s", 6.0)
var mega_cd_left := 0.0

## 12-11 user: press = both shoulder cannons fire at once, drawn like the Xi rifle shot (charge flash + beam) but
## thicker and pink; then MEGA_COOLDOWN. Muzzles sit above the upper-arm bones.
## shortcut: the movie model has no named cannon bones; the offset is estimated, move it if the beams start off the barrels.
var _mega_charge_left := 0.0
var _mega_sprites := []

func _fire_mega_cannons(_target: Node3D) -> void:
	if mega_cd_left > 0.0 or _mega_charge_left > 0.0 or slash_left > 0.0 or not is_instance_valid(projectile_container): return
	mega_cd_left = MEGA_COOLDOWN
	_mega_charge_left = BEAM_CHARGE # the Xi shot's 70 ms muzzle build-up, then the beam
	if _mega_gun() != null: _mega_gun().request_fire() # 12-12: the rods swing forward first; charge starts once deployed
	for k in 2:
		var spr := Sprite3D.new()
		spr.texture = XiBeam.MUZZLE_FLARE_NOSTAR
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.shaded = false
		spr.modulate = Color(1.0, 0.45, 0.85)
		projectile_container.add_child(spr)
		_mega_sprites.append(spr)

func _mega_muzzle(bone: String) -> Vector3:
	var at: Vector3 = rig_anchor(bone)
	if at == Vector3.ZERO: at = Vector3((-0.25 if bone.ends_with("L") else 0.25) * profile.target_height, profile.target_height * 0.3, 0.0)
	return global_transform * (at + Vector3.UP * profile.target_height * 0.12)

const MEGA_BONES := ["UpperArm.L", "UpperArm.R"]
## 12-12 美术师: shoulder rods (penelope_mega_cannon.gd) aim inside a small forward cone; beams leave the rod tips.
var mega_cannon = null
func _mega_gun():
	if mega_cannon == null and _model_skel != null and _form_weld != null and "mega_cannon" in _form_weld:
		mega_cannon = preload("res://scripts/flight/penelope_mega_cannon.gd").create(_model_skel)
		_form_weld.mega_cannon = mega_cannon
	return mega_cannon

func _tick_mega_cannons(delta: float) -> void:
	var gun = _mega_gun()
	if gun != null: gun.update(desired_aim_point if desired_aim_point != Vector3.ZERO else global_position - global_basis.z * 2000.0, delta, global_basis)
	# The mixer ran before this frame's aim input. Re-evaluate the displayed
	# shoulder pose using the current direction, including while not firing.
	if gun != null and cruise_morph > 0.55 and profile.model_path == preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL:
		gun.apply(cruise_morph)
	if _mega_charge_left <= 0.0: return
	for spr in _mega_sprites: if is_instance_valid(spr): spr.visible = gun == null or gun.ready_to_fire()
	if gun != null and not gun.ready_to_fire(): return
	_mega_charge_left -= delta
	var k_glow := 1.0 - maxf(_mega_charge_left, 0.0) / BEAM_CHARGE
	for k in _mega_sprites.size():
		if is_instance_valid(_mega_sprites[k]):
			_mega_sprites[k].global_position = gun.muzzle_world(k) if gun != null else _mega_muzzle(MEGA_BONES[k])
			_mega_sprites[k].pixel_size = XiBeam.capped_pixel_size(_mega_sprites[k], CHARGE_MAX_M * 1.6 * lerpf(0.3, 1.0, k_glow), 0.05)
	if _mega_charge_left > 0.0: return
	for spr in _mega_sprites: if is_instance_valid(spr): spr.queue_free()
	_mega_sprites.clear()
	for k in MEGA_BONES.size():
		var origin: Vector3 = gun.muzzle_world(k) if gun != null else _mega_muzzle(MEGA_BONES[k])
		var dir: Vector3 = gun.dir_world(k) if gun != null else -global_basis.z # 12-12 user: beam follows the cannon
		var result := XiBeam.hitscan(self, origin, dir, XiBeam.CHARGE_RANGE)
		var victim = result["collider"]
		var hit: bool = victim != null and victim != self and victim.has_method("take_damage") and (not victim.has_method("is_hostile_to") or victim.is_hostile_to(self))
		if hit:
			victim.take_damage(MEGA_DAMAGE * damage_mult, self, Damage.Type.BEAM)
			last_hit_msec = Time.get_ticks_msec()
		XiBeam.spawn(projectile_container, self, origin, dir, result["point"], hit, MEGA_WIDTH, true, false)
	_sfx("xi_beam_rifle", 0.0, 0.8)

## D2 / mot006 §6: in cruise form the shield plays the *_cruise clips so the wings stay deployed.
func _shield_clip(base: String) -> String:
	return base + "_cruise" if in_cruise_form() and anim_has(base + "_cruise") else base

## D4 / mot007 §A.3: 3 inside a stage's window chains the next stage whether or not it hit (r2).
## Presses before the switch point are buffered; after it they switch at once; one press per window.
func _tick_saber_combo(delta: float) -> void:
	if melee != null:
		melee.weapon_tick(self, delta)
		return
	saber_cooldown_left = maxf(saber_cooldown_left - delta, 0.0)
	if slash_stage == 0:
		if command.saber_pressed and not shield_up:
			if saber_cooldown_left > 0.0: saber_refused.emit(saber_cooldown_left)
			else: _start_slash_stage(1)
		return
	if is_staggered() or not alive:
		_end_slash() # R7: stagger cuts the combo and the blade (shield/salvo are already locked out while slashing)
		return
	slash_time += delta
	_tick_lunge(delta)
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
		_end_slash()
		return
	slash_left = st["length"] - slash_time

func _end_slash() -> void:
	slash_stage = 0
	slash_left = 0.0
	lunge_target = null
	saber_cooldown_left = SABER_COOLDOWN_S
	_hide_blade()

func _start_slash_stage(stage: int) -> void:
	slash_stage = stage
	slash_time = 0.0
	slash_left = SLASH_STAGES[stage]["length"]
	_slash_queued = false
	_slash_hit_done = false
	lunge_target = null
	if stage >= 2:
		var t: Node3D = lock.target if is_instance_valid(lock) and is_instance_valid(lock.target) else null
		if t != null and global_position.distance_to(t.global_position) <= LUNGE_MAX_M and not _smoke_between(t): lunge_target = t
	play_model_action(SaberMotion.clip_name(model_anim, stage, in_cruise_form()))
	# R7: Simulation never enters FlightBody's saber CHARGE state, so light the blade here (kept across stages).
	if _blade == null or not is_instance_valid(_blade): _show_blade()
	_sfx("beam_saber", -3.0)

## Moves the hull toward lunge_target until LUNGE_STOP_M; the CharacterBody commit in _physics_process collides it.
func _tick_lunge(delta: float) -> void:
	if lunge_target == null or not is_instance_valid(lunge_target) or slash_time > SLASH_STAGES[slash_stage]["impact"]:
		lunge_target = null
		return
	var to: Vector3 = lunge_target.global_position - dynamics.position
	var step := minf(LUNGE_SPEED * delta, to.length() - LUNGE_STOP_M)
	if step <= 0.0:
		lunge_target = null
		return
	dynamics.position += to.normalized() * step

func _slash_strike(damage_mult := 1.0, reach_mult := 1.0) -> void:
	var forward := -global_basis.z
	for unit in Game.live_hostiles_of(self):
		var to: Vector3 = unit.global_position - global_position
		if to.length() <= SLASH_REACH * reach_mult and forward.angle_to(to) <= SLASH_CONE:
			unit.take_damage(profile.saber_damage * damage_mult, self, Damage.Type.SABER)

## R6 / F14: Xi's own launchers, knee armour front + forearm end, 3 tubes each, 21 rounds per launcher (3 x 7 loads, 84 total).
## No dedicated bones: muzzle = the port decal (FX.PORT_DECALS, bone-local on Shin.* / LowerArm.*) pushed
## MUZZLE_OUT_M out along its normal; launch direction = that normal (R7-I: one source for decal and muzzle);
## the 3 tubes sit TUBE_SPACING x target_height apart across the body.
## F = full salvo: 4 launchers x 3 tubes = 12, rippled 37.5 ms; 1.2 s before the next salvo; saber / shield /
## stagger cut the rest of the ripple. Space+F = single (tap 1, hold streams), knees alternating L/R, an empty
## knee falls back to its forearm. H = rear-skirt funnel missiles (funnel_L/R anchors), 10 rounds, one per side
## per press, held = a pair every 0.12 s. All leave at 40 m/s and ignite/guide after 0.08 s (no pop-out pause).
const FUNNEL_DEPLOY_S := 0.08
const MICRO_EJECT_SPEED := 40.0
const TUBE_SPACING := 0.012
const LAUNCHER_BONE := {"msl_knee_L": "Shin.L", "msl_knee_R": "Shin.R", "msl_arm_L": "LowerArm.L", "msl_arm_R": "LowerArm.R"}
const MUZZLE_OUT_M := 0.3
## Design launch directions [fwd, up, out] in the body frame (motion spec; R7-I elbows). Only a fallback when a
## launcher has no port decal, and the reference the tests compare the decal normals against.
const LAUNCHER_DIR := {"knee": [0.98, -0.17, 0.0], "arm": [0.95, -0.29, 0.10]}
const LAUNCHER_ROUNDS := 3 # 12-19 user: Xi spec, 3 per elbow / knee launcher, 12 total (was 21 = 3 tubes x 7 loads, 84)
const SALVO_ORDER := ["msl_knee_L", "msl_knee_R", "msl_arm_L", "msl_arm_R"]
const SALVO_TUBES_PER_LAUNCHER := 1 # 4 launchers x 1 = 4 rounds per F salvo
const SALVO_MAX_CHARGES := 2 # allow 2 consecutive full salvos before cooldown
const SALVO_RIPPLE_S := 0.05
const SALVO_JITTER_S := 0.2 # 12-20 user: rounds of a salvo leave at random gaps (+0..0.2 s), not in lockstep
const SALVO_COOLDOWN_S := 1.2
const SINGLE_INTERVAL_S := 0.2
const FUNNEL_ROUNDS := 10
const FUNNEL_INTERVAL_S := 0.12
## Motion: xi_msl_salvo pose modifier; the first launch waits for its launch time (0.24 s), then the 37.5 ms ripple.
var salvo_pose: MissileSalvoModifier
var salvo_first_shot_s := 0.0
## HUD (read-only): rounds left per launcher, rear-skirt funnel rounds, salvo cooldown.
var missile_ammo := {"msl_knee_L": LAUNCHER_ROUNDS, "msl_knee_R": LAUNCHER_ROUNDS, "msl_arm_L": LAUNCHER_ROUNDS, "msl_arm_R": LAUNCHER_ROUNDS}
var skirt_funnels_left := FUNNEL_ROUNDS
## 12-19 user: loads follow the suit's spec. Xi: rear-skirt funnel missiles 10 (official), forearm / knee
## launchers 4 x 3 = 12 (official: elbows and knees 3 each). Penelope (official): missiles 32 (8 per launcher
## slot here), funnel missiles 34.
var launcher_rounds := LAUNCHER_ROUNDS
var funnel_rounds := FUNNEL_ROUNDS
const PENELOPE_MISSILES := 32
const PENELOPE_FUNNELS := 34
## R9 (user): testbed infinite ammo - missiles, funnels, flares, rifle magazine never run out; cooldowns stay.
var infinite_ammo := false
var missiles_left := LAUNCHER_ROUNDS * 4 # sum of missile_ammo (HUD F row)
var salvo_cooldown_left := 0.0
var salvo_charges := SALVO_MAX_CHARGES
var salvo_queue: Array = [] # pending [launcher, tube]
var last_launch_slot := "" # e.g. "msl_knee_L#1" / "funnel_R", for tests/demo
signal missile_refused(cooldown_left: float) # F during a salvo or its cooldown
signal missile_no_target # F / Space+F without a locked enemy
var _salvo_clock := 0.0
var _single_side := 0
var _single_timer := 0.0
var _single_pending := "" # launcher waiting for the single-shot fold
var _funnel_timer := 0.0

## 12-18 user (normal test mode): a cleared wave brings ammo and hull back to full.
func rearm() -> void:
	for k in missile_ammo: missile_ammo[k] = launcher_rounds
	skirt_funnels_left = funnel_rounds
	flak_ammo = FLAK_ROUNDS
	flare_count = flare_mag_size()
	combat.ammo = combat.capacity
	salvo_charges = SALVO_MAX_CHARGES
	missiles_left = missile_ammo_total()
	funnel_count = missiles_left
	hp = max_hp

func missile_ammo_total() -> int:
	var n := 0
	for k in missile_ammo: n += missile_ammo[k]
	return n

## Salvo pose (or, without the clip, the ripple) is running: rifle and vulcan hold fire.
func salvoing() -> bool:
	return salvo_pose.active() if salvo_pose != null else (profile.id != SuitProfile.Id.PENELOPE and not salvo_queue.is_empty())

func _tick_missiles(delta: float, target: Node3D) -> void:
	if salvo_pose != null: salvo_pose.advance(delta)
	if salvo_charges < SALVO_MAX_CHARGES and salvo_queue.is_empty():
		salvo_cooldown_left = maxf(salvo_cooldown_left - delta, 0.0)
		if salvo_cooldown_left <= 0.0:
			salvo_charges += 1
			if salvo_charges < SALVO_MAX_CHARGES:
				salvo_cooldown_left = SALVO_COOLDOWN_S
	_single_timer = maxf(_single_timer - delta, 0.0)
	_funnel_timer = maxf(_funnel_timer - delta, 0.0)
	var ready_ := alive and not weapons_locked() and not is_staggered() and projectile_container != null and not in_transform()
	var busy := slash_left > 0.0 or shield_up # arms / legs committed elsewhere
	var picks: Array = targeting.pick_units() # 12-10: console multi-select, round-robin over the salvo
	for i in range(picks.size() - 1, -1, -1):
		if _smoke_between(picks[i]): picks.remove_at(i)
	if command.missile_salvo:
		if target == null and picks.is_empty():
			missile_no_target.emit()
		elif salvo_charges <= 0:
			missile_refused.emit(salvo_cooldown_left if salvo_cooldown_left > 0.0 else SALVO_COOLDOWN_S)
		elif ready_ and not busy:
			_start_salvo()
	if not salvo_queue.is_empty():
		if not ready_ or busy:
			salvo_queue.clear()
			if salvo_charges < SALVO_MAX_CHARGES and salvo_cooldown_left <= 0.0:
				salvo_cooldown_left = SALVO_COOLDOWN_S
			if salvo_pose != null: salvo_pose.interrupt()
		else:
			_salvo_clock += delta
			while not salvo_queue.is_empty() and _salvo_clock >= 0.0:
				var shot: Array = salvo_queue.pop_front()
				var aim_at: Node3D = target
				if not _salvo_threat_picks.is_empty(): # 12-18: key 1 mode, one round per threat
					aim_at = _salvo_threat_picks[_salvo_pick_i % _salvo_threat_picks.size()]
					_salvo_pick_i += 1
					if not _target_live(aim_at) or _smoke_between(aim_at): aim_at = target
				elif not picks.is_empty():
					aim_at = picks[_salvo_pick_i % picks.size()]
					_salvo_pick_i += 1
				var launched := _launch_one(shot[0], shot[1], aim_at)
				if _target_live(aim_at) and aim_at is Missile: launched.arm_intercept(aim_at)
				_salvo_clock -= SALVO_RIPPLE_S + randf() * SALVO_JITTER_S
			if salvo_queue.is_empty() and salvo_charges < SALVO_MAX_CHARGES and salvo_cooldown_left <= 0.0:
				salvo_cooldown_left = SALVO_COOLDOWN_S
	elif not ready_ or busy:
		_single_pending = ""
	else:
		# R7-C: Space+F folds the legs (knee slot) or arms (elbow fallback) first, fires at full fold (0.12 s);
		# a held stream keeps that group folded between rounds.
		if target == null:
			_single_pending = ""
			if command.missile_single:
				missile_no_target.emit()
		else:
			if _single_pending == "" and (command.missile_single or (command.missile_stream and _single_timer <= 0.0)):
				_single_pending = _pick_single()
			var keep: String = _single_pending if _single_pending != "" else (_pick_single() if command.missile_stream else "")
			if keep != "" and salvo_pose != null: salvo_pose.single(keep.begins_with("msl_knee_"))
			if _single_pending != "" and (salvo_pose == null or salvo_pose.single_ready()):
				var single := _launch_single(_single_pending, target)
				if single != null and target is Missile: single.arm_intercept(target) # 12-18: key 1 mode, intercepting
				_single_pending = ""
	if ready_ and (command.funnel_pressed or (command.funnel_held and _funnel_timer <= 0.0)) and skirt_funnels_left > 0:
		_funnel_timer = FUNNEL_INTERVAL_S
		var spread: Array = _threat_spread(2) if intercepting() else [target, target]
		for k in 2:
			if skirt_funnels_left > 0 and k < spread.size():
				var fm_ := _launch_one(["funnel_L", "funnel_R"][k], 0, spread[k], "funnel")
				if spread[k] is Missile: fm_.arm_intercept(spread[k]) # 12-18: 1:1 over the threats
	missiles_left = missile_ammo_total()
	funnel_count = missiles_left

var _salvo_pick_i := 0
var _salvo_threat_picks: Array = [] # 12-18: key 1 mode targets of the running salvo, 1:1
func _start_salvo() -> void:
	var was_empty := salvo_queue.is_empty()
	var added := 0
	var cap := 1 << 20
	if was_empty: _salvo_threat_picks = []
	if intercepting():
		_salvo_threat_picks = _threat_spread(SALVO_TUBES_PER_LAUNCHER * SALVO_ORDER.size()) if was_empty else _salvo_threat_picks
		cap = _salvo_threat_picks.size() - (salvo_queue.size() if not was_empty else 0)
	for t in SALVO_TUBES_PER_LAUNCHER:
		for l in SALVO_ORDER:
			if t < missile_ammo[l] and added < cap:
				salvo_queue.append([l, t])
				added += 1
	if added == 0: return
	salvo_charges = maxi(salvo_charges - 1, 0)
	if was_empty:
		_salvo_pick_i = 0
		_salvo_clock = -salvo_first_shot_s
		if salvo_pose != null: salvo_pose.play()
	Game.funnels_fired += 1

## Next single-shot launcher: knees alternate L/R, an empty knee falls back to its forearm; "" = all empty.
func _pick_single() -> String:
	for i in 2:
		var side: String = ["L", "R"][(_single_side + i) % 2]
		for l in ["msl_knee_" + side, "msl_arm_" + side]:
			if missile_ammo[l] > 0: return l
	return ""

func _launch_single(l: String, target: Node3D) -> Missile:
	if missile_ammo[l] <= 0: return null
	var side := l.right(1)
	_single_side = 0 if side == "R" else 1 # next round starts from the other side
	_single_timer = SINGLE_INTERVAL_S
	var m := _launch_one(l, (launcher_rounds - missile_ammo[l]) % 3, target)
	if salvo_pose != null and l.begins_with("msl_knee_"): salvo_pose.kick("Thigh." + side, global_basis.z)
	return m

## One round out of `slot` (a launcher, or funnel_L/R for kind "funnel"); no lock -> straight ahead.
func _launch_one(slot: String, tube: int, target: Node3D, body_kind := "micro") -> Missile:
	var local := launcher_anchor(slot, tube) if body_kind == "micro" else skirt_anchor(slot)
	var side := signf(local.x) if local.x != 0.0 else 1.0
	var lr := -1.0 if slot.ends_with("_L") else 1.0
	var ud := 1.0 if slot.begins_with("msl_arm_") else (-0.85 if slot.begins_with("msl_knee_") else (0.7 if (missiles_launched % 2 == 0) else -0.7))
	# Outward fan eject: knee L/R fan down-out, arm L/R fan up-out, rear skirt fans back-down-out.
	var dir: Vector3
	if body_kind == "funnel":
		dir = (-forward() * 0.55 + up() * (ud * 0.45) + right() * (lr * 0.75)).normalized()
	else:
		dir = (launcher_dir(slot) + right() * (lr * randf_range(0.55, 0.85)) + up() * (ud * randf_range(0.35, 0.65))).normalized()
	var origin := global_transform * local
	var aim_node := target
	if aim_node == null:
		aim_node = Marker3D.new()
		projectile_container.add_child(aim_node)
		aim_node.global_position = global_position - global_basis.z * 3000.0
		get_tree().create_timer(12.0, false).timeout.connect(aim_node.queue_free)
	var base_dmg := SIM_FUNNEL_MISSILE_DAMAGE if body_kind == "funnel" else SIM_MICRO_MISSILE_DAMAGE
	var deploy_s := randf_range(0.20, 0.36)
	var eject_spd := randf_range(125.0, 165.0)
	var m := Missile.funnel(projectile_container, origin, dir, aim_node, self, base_dmg * damage_mult,
		Missile.Trail.HIGH, deploy_s, eject_spd, body_kind)
	m.precise_guidance = true
	m.max_speed = 700.0 * randf_range(0.93, 1.07)
	var floating := body_kind == "funnel"
	m.turn_rate = (FUNNEL_RATE if floating else MISSILE_TURN_RATE) * randf_range(0.92, 1.08)
	m.turn_accel = FUNNEL_ACCEL if floating else MISSILE_TURN_ACCEL
	m.turn_decay = 0.005
	m.fuse_radius = 32.0
	m.lifetime = 22.0
	m.accel_time = 0.8
	m.accel = maxf(m.max_speed - m.speed, 1.0) / m.accel_time
	m.arc_offset = right() * (lr * randf_range(190.0, 320.0)) + up() * (ud * randf_range(110.0, 220.0))
	if not floating: # 12-19 user: ordinary missiles per spec - eject, point at the lead point, fly fast and nearly straight
		m.make_straight()
		m.accel = maxf(m.max_speed - m.speed, 1.0) / m.accel_time
	if infinite_ammo: pass
	elif body_kind == "funnel": skirt_funnels_left -= 1
	else: missile_ammo[slot] -= 1
	last_launch_slot = slot if body_kind == "funnel" else "%s#%d" % [slot, tube]
	missiles_launched += 1
	Game.missiles_fired += 1
	FX.launch_flash(projectile_container, origin) # R6-A: ~1 m puff + 60 ms flash + small light (no 10 m smoke ball)
	_sfx(funnel_launch_sound, -3.0) # R7-H: per round; AudioDirector's thunder gap thins a salvo to ~4 claps
	_on_funnel_launch()
	return m

## 12-10 user (4 key): one interceptor at the most urgent incoming round no interceptor has engaged yet
## (guided rounds aimed at us + unguided rounds whose line passes near us). Single-shot ammo / interval.
var defense_target: Missile
func _tick_defense() -> void:
	if slash_left>0 or salvoing() or gun_cooldown>0 or vulcan_overheated: return
	defense_target=_next_threat(true) as Missile
	if not is_instance_valid(defense_target): return
	set_meta("sim_defense_id",defense_target.get_instance_id())
	fire_gun(true,defense_target)
	remove_meta("sim_defense_id")
	defense_target=null

func _next_threat(defense_only:=false) -> Node3D:
	return Interceptor.pick_available(Interceptor.rank_threats(self, _incoming(defense_only), true), Interceptor.engaged_targets(self))

func _incoming(defense_only:=false) -> Array:
	var incoming: Array = []
	for m in get_tree().get_nodes_in_group("missiles"):
		if not is_instance_valid(m) or m.is_queued_for_deletion() or m.get("shooter") == self: continue
		if defense_only:
			if not m is Missile or not is_instance_valid(m.shooter) or not m.shooter is FlightBody or not is_hostile_to(m.shooter): continue
			if m.speed<=0 or (-m.global_basis.z*m.speed+m.launch_vel*m.inherit_factor(m._age)-velocity).dot(global_position-m.global_position)<=0: continue
		if (m.get("target") == self and _threatens(m)) or (m.get("target") == null and XiAimMarkersLib._unguided_threat(self, m)):
			if not _smoke_between(m): incoming.append(m)
	return incoming

## 12-19 user: key 1 mode only takes rounds that are a real threat. A homing round aimed at us always is; a
## straight (non-tracking, proximity-fused) round only if its line, relative to our motion, passes within its
## fuse + our hull (+ THREAT_MARGIN_M for our own manoeuvre) before it burns out. During the eject it has no
## final heading yet, so it counts.
const THREAT_MARGIN_M := 30.0
func _threatens(m) -> bool:
	if not (m is Missile) or not m.proximity_any or not m._pointed: return true
	var vr: Vector3 = -m.global_basis.z * maxf(m.speed, m.max_speed * 0.5) - velocity
	var rel: Vector3 = m.global_position - global_position
	var t := clampf(-rel.dot(vr) / maxf(vr.length_squared(), 0.001), 0.0, maxf(m.lifetime, 0.0))
	return (rel + vr * t).length() <= m.fuse_radius + hull_radius() + THREAT_MARGIN_M

## 12-18 user: key 1 = intercept aim mode. Aiming works as on a suit, but the aim object is an incoming
## missile / rocket / grenade; Tab cycles it. Rifle, vulcan and missiles engage it; launches of several rounds
## (F salvo, G funnels) go 1:1 to different threats, the current one first. 12-18 user: called "intercept priority
## mode"; key 1 always enters (even with nothing incoming) and only key 1 leaves; with no threat everything works as
## normal (suit lock, Tab, fire control); the first incoming round is picked up automatically.
var threat_mode := false
var threat_lock: Node3D
signal threat_mode_changed(on: bool)
signal threat_mode_refused # unused since 12-18 (key 1 always enters); kept for the HUD hookup
const THREAT_BEAM_ASSIST_DEG := 2.0 # rifle shot this close to the threat snaps onto it (like the suit snap)

## Incoming rounds, most urgent first (HUD / Tab order).
func threat_candidates() -> Array:
	var out := []
	for e in Interceptor.rank_threats(self, _incoming(), true):
		var m = e.get("missile")
		if _target_live(m): out.append(m)
	return out

func _smoke_between(other: Node3D) -> bool:
	return preload("res://scripts/combat/smoke_screen.gd").blocks_units(self, other)

func _target_live(n) -> bool:
	if not is_instance_valid(n) or n.is_queued_for_deletion(): return false
	return n is Missile or bool(n.get("alive"))

## 12-18 user: "intercept priority" - in key 1 mode with a live threat the weapons go for it; with none,
## everything (aim snap, Tab, fire control, salvos) behaves exactly as without the mode.
func intercepting() -> bool:
	return threat_mode and _target_live(threat_lock)

## The object weapons aim at: the intercept target in key 1 mode, else the locked suit.
func _weapon_target() -> Node3D:
	if intercepting(): return threat_lock
	if not is_instance_valid(lock) or not _target_live(lock.target): return null
	return null if _smoke_between(lock.target) else lock.target

func _set_threat_mode(on: bool) -> void:
	if not on: threat_lock = null
	if on == threat_mode: return
	threat_mode = on
	threat_mode_changed.emit(on)
	if not ai_enemy: Audio.play_self("ui_confirm", -6.0)

func _tick_threat_mode() -> void:
	if not command.threat_mode_pressed and not threat_mode: return
	var c := threat_candidates()
	if command.threat_mode_pressed:
		if threat_mode: _set_threat_mode(false)
		else:
			threat_lock = c[0] if not c.is_empty() else null
			_set_threat_mode(true)
		return
	if not c.has(threat_lock): threat_lock = c[0] if not c.is_empty() else null
	elif command.cycle_target and c.size() > 1: threat_lock = c[(c.find(threat_lock) + 1) % c.size()]

## `n` different threats for a multi-round launch: the current one, then unengaged ones by urgency, then the rest.
func _threat_spread(n: int) -> Array:
	var engaged := Interceptor.engaged_targets(self)
	var out := [threat_lock] if _target_live(threat_lock) else []
	for pass_engaged in [false, true]:
		for m in threat_candidates():
			if m != threat_lock and engaged.has(m) == pass_engaged: out.append(m)
	return out.slice(0, n)

## Hostile round the beam segment passes through (nearest the muzzle), for the rifle in key 1 mode.
func _beam_missile(from: Vector3, to: Vector3) -> Missile:
	var reach := Projectile.BEAM_HIT_RADIUS + Projectile.MISSILE_HIT_RADIUS
	var best: Missile = null
	var best_d := INF
	for n in preload("res://scripts/combat/missile_spatial_index.gd").query(get_tree(), from, to, reach):
		var m := n as Missile
		if m == null or not _target_live(m) or m.shooter == self: continue
		if is_instance_valid(m.shooter) and m.shooter.has_method("is_hostile_to") and not is_hostile_to(m.shooter): continue
		var a: Vector3 = m._prev_pos if m._prev_pos != Vector3.ZERO else m.global_position
		if Ballistics.segment_distance(from, to, a, m.global_position) > reach: continue
		var d := from.distance_squared_to(m.global_position)
		if d < best_d:
			best_d = d
			best = m
	return best

func _fire_intercept() -> bool:
	var l := _pick_single()
	if l == "" or projectile_container == null: return false
	var threat := _next_threat()
	if threat == null: return false
	_single_timer = SINGLE_INTERVAL_S
	var m := _launch_one(l, (launcher_rounds - missile_ammo[l]) % 3, threat)
	m.arm_intercept(threat)
	return true
const XiAimMarkersLib := preload("res://scripts/ui/xi_aim_markers.gd")

## 12-10 user (key 1): airburst shell from the left-arm shield at the next unengaged threat (same pick as key 4).
const Tuning := preload("res://scripts/data/sim_tuning.gd")
var FLAK_ROUNDS: int = Tuning.i("xi.flak_rounds", 6)
var FLAK_COOLDOWN_S: float = Tuning.f("xi.flak_cooldown_s", 1.5)
var FLAK_RADIUS: float = Tuning.f("xi.flak_radius_m", 60.0)
var FLAK_SPEED: float = Tuning.f("xi.flak_speed_mps", 1050.0)
var CRUISE_SPEED_SCALE: float = Tuning.f("xi.cruise_speed_scale", 1.5)
var pedal_speed_mult: float = FlightPedal.sim_speed_mult()
var CRUISE_ACCEL_SCALE: float = Tuning.f("xi.cruise_accel_scale", 2.0)
var CRUISE_TURN_SCALE: float = Tuning.f("xi.cruise_turn_scale", 1.5)
var MISSILE_TURN_RATE: float = Tuning.f("xi.missile_turn_rate_rad_s", 3.0)
var MISSILE_TURN_ACCEL: float = Tuning.f("xi.missile_turn_accel_rad_s2", 6.0)
var FUNNEL_RATE: float = Tuning.f("xi.funnel_turn_rate_rad_s", 8.5)
var FUNNEL_ACCEL: float = Tuning.f("xi.funnel_turn_accel_rad_s2", 0.0)
var flak_ammo := FLAK_ROUNDS
var _flak_cd := 0.0
var flak_pose: FlakAimModifier
var _flak_threat: Node3D
var _flak_area_target: FlightBody
var FLAK_DAMAGE: float = Tuning.f("xi.flak_damage", 300.0)
## While the arm is still rising the reserved threat counts as engaged (Interceptor.engaged_targets reads
## intercept_target of "flak_shells" members), so key 4 / key 1 never double up on it.
var intercept_target: Node3D:
	get: return _flak_threat
## Key 1: reserve the threat and raise the arm; the shell leaves at FlakAimModifier.FIRE_T (shield has priority).
func fire_flak() -> bool:
	if flak_ammo <= 0 or _flak_cd > 0.0 or projectile_container == null or shield_up: return false
	if flak_pose != null and flak_pose.active(): return false
	var threat := _next_threat()
	# Keep interception reservations separate from the selected enemy.
	_flak_area_target = null
	if threat == null:
		if profile.id not in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL]: return false
		var selected: FlightBody = lock.target if is_instance_valid(lock) else null
		if not is_instance_valid(selected) or not selected.alive or not is_hostile_to(selected): return false
		if _smoke_between(selected): return false
		_flak_area_target = selected
	flak_ammo -= 1
	_flak_cd = FLAK_COOLDOWN_S
	_flak_threat = threat
	if threat != null: add_to_group("flak_shells")
	if flak_pose != null: flak_pose.play((threat if threat != null else _flak_area_target).global_position)
	else: _launch_flak()
	return true

func _launch_flak() -> void:
	var threat := _flak_threat
	_flak_threat = null
	var area := _flak_area_target
	_flak_area_target = null
	if is_in_group("flak_shells"): remove_from_group("flak_shells")
	if not is_instance_valid(projectile_container): return
	if not is_instance_valid(threat) and (not is_instance_valid(area) or not area.alive): return
	var origin: Vector3 = flak_pose.muzzle_world() if flak_pose != null else global_position - global_basis.z * 4.0
	var at: Vector3
	if is_instance_valid(area):
		at = area.global_position
	else:
		var tv: Vector3 = (-threat.global_basis.z) * float(threat.get("speed"))
		at = Ballistics.intercept_point(origin, threat.global_position, tv, FLAK_SPEED)
	var shell := preload("res://scripts/combat/flak_shell.gd").new()
	shell.shooter = self
	shell.intercept_target = threat
	shell.speed = FLAK_SPEED
	shell.radius = FLAK_RADIUS
	if profile.id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL]: shell.area_damage = FLAK_DAMAGE
	projectile_container.add_child(shell)
	shell.launch(origin, at)
	FX.launch_flash(projectile_container, origin, 0.4)

## Rear-skirt funnel launch point. The Xi model has no skirt mount (funnel_L/R resolves to the placeholder
## rig's shoulder rack), so: Hips origin + back / down / side offsets x target_height (geometric estimate).
const SKIRT_BACK := 0.10
const SKIRT_DOWN := 0.06
const SKIRT_SIDE := 0.07
func skirt_anchor(slot: String) -> Vector3:
	var h: float = profile.target_height
	var left_x := signf(rig_anchor("Thigh.L").x)
	var side := left_x if slot == "funnel_L" else -left_x
	return rig_anchor("Hips") + Vector3(side * SKIRT_SIDE * h, -SKIRT_DOWN * h, SKIRT_BACK * h)

## R7-E3 / R9: knee launchers = the artist's hidden knee port node (FX.xi_port_decals -> KneePort_L/R, knee-angle
## outer bisector on the posed bones). It only updates while open, so a closed port falls back to the bone.
func knee_port(launcher: String) -> Node3D:
	if _model_skel == null or not launcher.begins_with("msl_knee_"): return null
	var kp := _model_skel.get_node_or_null("KneePort_" + launcher.right(1)) as Node3D
	return kp if kp != null and float(kp.get("weight")) > 0.01 else null

## Body-local launcher position (tube 1 = centre).
func launcher_anchor(launcher: String, tube := 1) -> Vector3:
	var h: float = profile.target_height
	var spread := Vector3((tube - 1) * TUBE_SPACING * h, 0, 0)
	var kp := knee_port(launcher)
	if kp != null: return global_transform.affine_inverse() * kp.global_position + spread
	var bi := _bone_index(LAUNCHER_BONE[launcher])
	if _model_skel == null or bi < 0 or not _launcher_local.has(launcher):
		return rig_anchor(LAUNCHER_BONE[launcher]) + spread
	var pose: Transform3D = salvo_pose.posed.get(bi, _model_skel.get_bone_global_pose(bi)) if salvo_pose != null else _model_skel.get_bone_global_pose(bi)
	var off: Vector3 = _launcher_local[launcher]
	var world := _model_skel.global_transform * (pose.origin + pose.basis * off)
	return global_transform.affine_inverse() * world + spread

## Body-frame vector from a [fwd, up, out] triple; out points to the launcher's own side.
func _side_vec(launcher: String, v: Array) -> Vector3:
	var left_x := signf(rig_anchor("Thigh.L").x)
	if left_x == 0.0: left_x = -1.0
	var out_x: float = left_x if launcher.ends_with("_L") else -left_x
	return Vector3(v[2] * out_x, v[1], -v[0])

## World launch direction: the port decal's normal on the posed bone; fallback = design table rotated with the model.
func launcher_dir(launcher: String) -> Vector3:
	var kp := knee_port(launcher)
	if kp != null: return kp.global_basis.y.normalized()
	var bi := _bone_index(LAUNCHER_BONE[launcher])
	if _model_skel != null and bi >= 0 and _launcher_normal.has(launcher):
		var pose: Transform3D = salvo_pose.posed.get(bi, _model_skel.get_bone_global_pose(bi)) if salvo_pose != null else _model_skel.get_bone_global_pose(bi)
		var n: Vector3 = _launcher_normal[launcher]
		return (_model_skel.global_basis * (pose.basis * n)).normalized()
	return design_dir(launcher)

## Body-frame design direction (LAUNCHER_DIR) rotated with the model (cruise lean pitches model_pivot).
func design_dir(launcher: String) -> Vector3:
	var v := _side_vec(launcher, LAUNCHER_DIR["knee" if launcher.begins_with("msl_knee_") else "arm"])
	var b: Basis = model_pivot.global_basis.orthonormalized() if is_instance_valid(model_pivot) else global_basis
	return (b * v).normalized()

## Bone-local muzzle / normal per launcher, from FX.PORT_DECALS (skeleton units), so the muzzle sticks to the
## knee armour / elbow port in any pose (salvo, Space+F fold, lean) and follows the decal if the artist moves it.
var _launcher_local := {}
var _launcher_normal := {}
func _cache_launcher_offsets() -> void:
	if _model_skel == null or not is_instance_valid(model_pivot): return
	var skel_scale: float = (model_pivot.global_basis.inverse() * _model_skel.global_basis).get_scale().x
	for l in LAUNCHER_BONE:
		var bi := _bone_index(LAUNCHER_BONE[l])
		var dec: Array = FX.PORT_DECALS.get(l, [])
		if bi < 0 or dec.is_empty() or dec[0] != LAUNCHER_BONE[l]: continue
		var t: Transform3D = dec[1]
		var n := t.basis.y.normalized() # Decal projects along -Y: +Y is the port's outward normal
		if salvo_pose != null:
			salvo_pose.watch.append(bi)
			if salvo_pose.movie != null and l in salvo_pose.movie.ELBOW_PORTS:
				t.origin = salvo_pose.movie.ELBOW_PORTS[l]
				n = salvo_pose.movie.ELBOW_NORMAL
				if l.ends_with("_R"): n.x = -n.x
		_launcher_normal[l] = n
		_launcher_local[l] = t.origin + n * (MUZZLE_OUT_M / maxf(skel_scale, 0.0001))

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

## R7-H: in the cockpit the hull stays hidden (cockpit_show_body), but while the shield is up / lowering the
## shield + left forearm show. The movie mesh has no separate shield object: these two parts are skinned 100 %
## to LowerArm.L (shield and forearm plate), so they are duplicated as skinned instances on the same skeleton,
## parented outside the hidden model_root.
const COCKPIT_SHIELD_PARTS := ["tripo_part_9", "tripo_part_10"]
var cockpit_shield: Node3D
var _cockpit_shield_src := {} # duplicate -> source part (transform follows the lean every frame)

func _sync_cockpit_shield() -> void:
	var want: bool = not ai_enemy and not _replay_observer and alive and Settings.first_person and not input_adapter.cockpit_show_body \
		and (shield_up or (model_fsm != null and model_fsm.current_action().begins_with("shield")))
	if want and cockpit_shield == null and model_root != null and _model_skel != null:
		cockpit_shield = Node3D.new()
		cockpit_shield.name = "CockpitShield"
		add_child(cockpit_shield)
		for src in model_root.find_children("*", "MeshInstance3D", true, false):
			if src.name not in COCKPIT_SHIELD_PARTS: continue
			var mi := MeshInstance3D.new()
			mi.name = src.name
			mi.mesh = src.mesh
			mi.skin = src.skin
			mi.material_override = src.material_override
			for i in src.get_surface_override_material_count(): mi.set_surface_override_material(i, src.get_surface_override_material(i))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cockpit_shield.add_child(mi)
			mi.global_transform = src.global_transform
			mi.skeleton = mi.get_path_to(_model_skel)
			_cockpit_shield_src[mi] = src
	if cockpit_shield != null:
		cockpit_shield.visible = want
		if want:
			for mi in _cockpit_shield_src: mi.global_transform = _cockpit_shield_src[mi].global_transform

var _penelope_pose := preload("res://scripts/flight/penelope_accel_pose.gd").new()
func _update_visuals(delta: float) -> void:
	# The shield copy is display-only. Resolve it once from the final pose.
	if not get_tree().process_frame.is_connected(_sync_cockpit_shield):
		get_tree().process_frame.connect(_sync_cockpit_shield, CONNECT_ONE_SHOT)
	# Reuse existing animation assets without InputPose's direct Input reads or
	# the old effect pipeline's weapon/repair state. These never write physics.
	boost_intensity = move_toward(boost_intensity, 1.0 if fm.boosting else 0.0, delta * 3.0)
	# V2-06: Z toggles the original cruise form (form_on/off, cruise_idle, panel weld).
	cruise_override = 1.0 if (command != null and command.cruise) else 0.0
	_tick_cruise_morph(delta)
	_tick_model_anim(delta)
	if _blade != null: _sync_blade_anchor() # R7: _tick_saber_visual (Classic) never runs here; hand_L mixer hook also syncs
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
		var tilt := Vector3(flight_pitch_deg + _lean + intent.z * 5.0, 0.0, -intent.x * 6.0)
		if profile.id == SuitProfile.Id.XI:
			# 12-18 user: no back tilt in the normal form. Net pitch 18 + (-36 sqrt r) - 18 (1 - sqrt r) = -18 sqrt r:
			# upright at hover, the same 18 deg forward at top speed.
			tilt.x -= flight_pitch_deg * (1.0 - sqrt(forward_ratio))
		if profile.id == SuitProfile.Id.XI and profile.model_path == "res://assets/models/xi_movie/xi_movie_rigged.scn":
			# Minovsky flight keeps the torso upright in the flight frame, including boost.
			tilt.x *= 1.0 - smoothstep(0.0, 1.0, cruise_morph)
		if profile.id == SuitProfile.Id.PENELOPE: # 12-11 美术师: acceleration pose + tail whip (penelope_accel_pose.gd)
			# The test rig is authored level in cruise. Fade out the generic MS tilt.
			if jet_drive or profile.model_path == preload("res://scripts/flight/penelope_movie_motion.gd").TEST_MODEL:
				tilt.x *= 1.0 - smoothstep(0.0, 1.0, cruise_morph)
			tilt += _penelope_pose.step(velocity, global_basis, delta, alive)
			# Pose evaluation advances the same clock later in this tick.
			var kick:=weapon_pose.pulse_motion(delta).z if alive else 0.0
			if model_pivot.position.z != 0.44*kick: model_pivot.position.z=0.44*kick
			tilt.x+=1.45*kick
			if _form_weld != null and "tail_angles" in _form_weld:
				_form_weld.tail_angles = _penelope_pose.tail - Vector3.RIGHT*(0.085*kick)
				_form_weld.step_legs(_penelope_pose.local_acceleration,delta,alive)
		if not model_pivot.rotation_degrees.is_equal_approx(tilt): model_pivot.rotation_degrees = tilt
	# G7: reuse the saber hit reaction for any hit on the Simulation Xi.
	if is_instance_valid(spin_pivot):
		var reaction: Vector3 = melee_hit_reaction.step(delta)
		if not spin_pivot.rotation_degrees.is_equal_approx(reaction): spin_pivot.rotation_degrees = reaction
	_sync_xi_plumes()
	_update_engine_audio(delta)
