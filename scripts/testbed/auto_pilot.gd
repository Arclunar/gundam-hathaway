extends RefCounted
## Generates ordinary player commands. No transforms, ammo or damage writes.
const Command = preload("res://scripts/simulation/control_command.gd")
var state := "搜索"
var target: FlightBody
var _scan := 0.0
var _time := 0.0
var _side := 1.0
var _dodge := 0.0
var _flare := 0.0
var _secondary := 0.0
const MISSILE_RANGE := 3000.0 # 12-20 user: ordinary missiles (slight guidance) only inside 3 km
const FUNNEL_RESERVE := 12 # 12-19 user: Penelope keeps these funnels for attacking, not intercepting
var _cooling := false
var _travel := false
var _clear := false
var _avoid := Vector3.ZERO
var _burst_wait := 0.0
var _icpt_idle := 0.0
var _flak_wait := 0.0
var _run_out := false
## 12-22 immersive city story: hold / patrol point (see BanditAI.hold_point). INF = off.
var hold_point := Vector3.INF
var hold_radius := 0.0

func _choose(p: PlayerController, sim: bool) -> void:
	var best := -INF
	var pick: FlightBody
	var here := p.global_position
	for candidate in Game.live_hostiles_of(p):
		var unit := candidate as FlightBody
		if not is_instance_valid(unit) or not unit.alive or unit.is_unlockable(): continue
		if hold_point.is_finite() and unit.global_position.distance_to(hold_point) > hold_radius: continue
		var offset: Vector3 = unit.global_position - here
		var score := 1.5 / (1.0 + offset.length() / 850.0)
		score += 0.55 * p.forward().dot(offset.normalized())
		if is_instance_valid(target) and unit == target: score += 0.55
		if unit == p.lock.target: score += 0.22
		if sim and p.targeting.visible.has(unit): score += 0.8
		if unit.hp_ratio() < 0.28: score += 0.32
		if score > best:
			best = score
			pick = unit
	target = pick
	_clear = false
	_avoid = Vector3.ZERO
	var space := p.get_world_3d().direct_space_state
	if is_instance_valid(target):
		if sim:
			_clear = p.targeting.visible.has(target)
		else:
			var sight := PhysicsRayQueryParameters3D.create(here, target.global_position)
			sight.exclude = [p.get_rid(), target.get_rid()]
			_clear = space.intersect_ray(sight).is_empty()
	var v := p.velocity
	if v.length_squared() > 400.0:
		var ahead := PhysicsRayQueryParameters3D.create(here, here + v * (0.65 + v.length() / 200.0), 1)
		ahead.exclude = [p.get_rid()]
		var hit := space.intersect_ray(ahead)
		if not hit.is_empty(): _avoid = hit.normal

func sample(p: PlayerController, dt: float, sim := true):
	var cmd := Command.new()
	cmd.tick_id = Engine.get_physics_frames()
	if not is_instance_valid(p.lock): return cmd
	_time += dt
	_scan -= dt
	_secondary -= dt
	_flare -= dt
	_dodge -= dt
	_burst_wait -= dt
	_flak_wait -= dt
	if _scan <= 0.0:
		_scan = 0.15
		_choose(p, sim)
	var gustav: bool = p.has_method("pedal_action") # Gustav / Messer: no cruise form, missiles or funnels
	var mounted := gustav and p.has_pedal()
	var contacts := p.threats()
	var urgency := INF
	if not contacts.is_empty():
		urgency = float(contacts[0].get("tti", INF))
		cmd.defend_held = true
		if urgency < 1.6 and _dodge <= 0.0:
			_side *= -1.0
			_dodge = 1.2
			if _flare <= 0.0:
				cmd.flare_pressed = true
				_flare = 2.5
	var here := p.global_position
	var v := p.velocity
	var wanted := Vector3.ZERO
	var face := p.forward()
	var danger := _dodge > 0.0
	var ground := FlightBody.map_has_ground()
	var low := ground and here.y < 125.0 + pow(maxf(-v.y, 0.0), 2.0) / 150.0
	if sim:
		if p.combat.heat >= 0.78: _cooling = true
		if p.combat.heat < 0.28: _cooling = false
		cmd.reload_requested = p.combat.ammo == 0 or (not _clear and p.combat.ammo < p.combat.capacity / 3.0)
	if is_instance_valid(target) and target.alive and not target.is_queued_for_deletion():
		var offset := target.global_position - here
		var distance := offset.length()
		face = offset.normalized()
		var lateral := face.cross(Vector3.UP).normalized()
		var visible: bool = p.targeting.visible.has(target) if sim else _clear
		if visible and target != p.lock.target:
			if sim:
				cmd.pilot_track = p.targeting.tracks.get(target.get_instance_id(), {}).get("id", 0)
			else:
				p.lock.select_target(target)
		var recovering: bool = sim and (p.combat.reload_left > 0.0 or _cooling)
		var spacing := 950.0 if recovering else (600.0 if gustav else 470.0)
		var close := distance < spacing * 0.65
		var far := distance > spacing * 1.65
		state = "拉开距离" if close or recovering else ("追击" if far else "侧移")
		wanted = face * clampf((distance - spacing) * 0.65, -200.0, 340.0)
		wanted += target.velocity.limit_length(150.0) * 0.55
		wanted += lateral * _side * (45.0 if far else 115.0)
		wanted.y += 40.0 * sin(_time * 1.4)
		if danger:
			wanted += lateral * _side * 220.0 + Vector3.UP * 75.0
			state = "规避"
		if distance > 960.0: _travel = true
		elif distance < 650.0: _travel = false
		cmd.cruise = not gustav and (_travel or danger)
		cmd.boost = danger or far or close
		if sim and p.profile.id == SuitProfile.Id.PENELOPE: # 12-19 user: Penelope never loiters - high-speed passes
			if distance < 450.0: _run_out = true # past the target: extend
			elif distance > 1700.0 and _run_out: # far enough: turn back in from the other side
				_run_out = false
				_side *= -1.0
			var run_dir: Vector3
			if _run_out:
				run_dir = ((v.normalized() if v.length() > 50.0 else -face) - face * 0.3).normalized()
				face = run_dir # no shooting on the way out
			else:
				run_dir = (target.global_position + lateral * _side * 350.0 + Vector3.UP * 60.0 * _side - here).normalized()
			wanted = run_dir * 600.0 + (lateral * _side * 220.0 if danger else Vector3.ZERO)
			state = "规避" if danger else ("高速脱离" if _run_out else "高速突击")
			cmd.cruise = true
			cmd.boost = true
		var gun_aligned := p.forward().dot(offset.normalized()) # rifle / vulcan: at the target, not where we steer (run-out faces away)
		if visible and p.lock.target == target and not low and _avoid.is_zero_approx():
			var good := gun_aligned > (0.998 if mounted else 0.96)
			cmd.primary_held = good and (mounted or not recovering)
			if sim and not mounted:
				if p.combat.mode == p.combat.Mode.BURST and cmd.primary_held and _burst_wait <= 0.0:
					cmd.primary_pressed = true
					_burst_wait = 0.72
				if p.combat.mode == p.combat.Mode.CHARGE and p.combat.charge > 0.72 and good:
					cmd.primary_held = false
					cmd.primary_released = true
			var pen := sim and p.profile.id == SuitProfile.Id.PENELOPE
			if pen and _secondary <= 0.0 and p.lock.is_locked() and not _run_out: # missiles launch omnidirectionally - no nose check
				# 12-20 user: no fixed order - pick per launch. Close / flying straight: the fast salvo leaves no time to
				# dodge; far / crossing hard: homing funnels. Randomised so the mix stays unpredictable.
				var can_funnel: bool = p.skirt_funnels_left > 0
				var can_salvo: bool = p.salvo_charges > 0 and distance < MISSILE_RANGE
				if can_funnel or can_salvo:
					var crossing: float = target.velocity.slide(face).length() / maxf(target.velocity.length(), 1.0)
					var salvo_odds := clampf(1.2 - distance / 2500.0 - 0.4 * crossing, 0.1, 0.9)
					cmd.missile_salvo = can_salvo and (not can_funnel or randf() < salvo_odds)
					cmd.funnel_pressed = not cmd.missile_salvo
					_secondary = randf_range(2.5, 4.5)
			elif _secondary <= 0.0 and p.lock.is_locked():
				var ahead := gun_aligned > 0.90 # 12-20 user: Xi / Gustav ordinary missiles fire forward - nose on the target
				if mounted: cmd.missile_single = ahead and distance < MISSILE_RANGE
				elif not gustav:
					var charged: bool = not sim or p.salvo_charges > 0
					cmd.missile_salvo = charged and ahead and distance < MISSILE_RANGE
					cmd.funnel_pressed = not charged
				if cmd.missile_single or cmd.missile_salvo or cmd.funnel_pressed: _secondary = 3.5
			if p.profile.id == SuitProfile.Id.PENELOPE:
				cmd.shield_held = sim and good and recovering and p.mega_cd_left <= 0.0
			else:
				cmd.shield_held = danger and not mounted
			cmd.vulcan_held = not mounted and gun_aligned > 0.98 and distance < 240.0 and not danger
	elif hold_point.is_finite():
		state = "警戒"
		var to := hold_point - here
		var flat := Vector3(to.x, 0.0, to.z)
		if flat.length() < 650.0: to = flat.cross(Vector3.UP).normalized() * 600.0 - flat * 0.5 + Vector3.UP * to.y
		wanted = to.normalized() * (600.0 if to.length() > 3000.0 else 160.0)
		cmd.cruise = to.length() > 3000.0 and not gustav # a long way: she breaks off at full speed
		cmd.boost = to.length() > 3000.0
		face = wanted.normalized()
	else:
		state = "搜索"
		# 12-22 user: no enemy left -> hold the heading level and coast to a stop (it used to spin in place)
		face = Vector3(p.forward().x, 0.0, p.forward().z).normalized() if absf(p.forward().y) < 0.99 else Vector3.FORWARD
		cmd.brake = v.length() > 30.0
	if sim and not gustav and p.has_method("intercepting"): _missile_defense(p, cmd, contacts, urgency, dt)
	if low or not _avoid.is_zero_approx():
		state = "避障"
		cmd.brake = false
		cmd.boost = true
		wanted = _avoid * 280.0 + Vector3.UP * 200.0
		if low: wanted.y = maxf(200.0, wanted.y)
		face = wanted.normalized()
	var local := p.global_basis.inverse() * face
	var up := p.global_basis.inverse() * Vector3.UP
	var pitch := atan2(local.y, Vector2(local.x, local.z).length())
	var yaw := atan2(-local.x, -local.z)
	cmd.rotation = Vector3(pitch * 2.0, yaw * 2.0, -up.x * 0.6).limit_length(1.0)
	var thrust := p.global_basis.inverse() * ((wanted - v) / 85.0 + wanted / 450.0).limit_length(1.0)
	cmd.translation = Vector3(thrust.x, 0.0, thrust.z)
	cmd.vertical = thrust.y
	return cmd

## 12-18 user: AI Xi / Penelope defend like the player: key 1 intercept priority mode while rounds are incoming
## (rifle / missiles / vulcan go for the round), key 2 flak against several or close rounds, missiles at rounds.
## Runs after the attack logic and overrides its fire commands while intercepting.
func _missile_defense(p: PlayerController, cmd, contacts: Array, urgency: float, dt: float) -> void:
	contacts = p.threat_candidates() # 12-19 user: only rounds that will actually reach us
	if not contacts.is_empty():
		_icpt_idle = 0.0
		if not p.threat_mode: cmd.threat_mode_pressed = true
	elif p.threat_mode:
		_icpt_idle += dt
		if _icpt_idle > 1.0: # stay a moment for the next round of a ripple
			cmd.threat_mode_pressed = true
			_icpt_idle = 0.0
	if not p.intercepting(): return
	var m: Node3D = p.threat_lock
	var to_m: Vector3 = m.global_position - p.global_position
	if _flak_wait <= 0.0 and p.flak_ammo > 0 and (contacts.size() >= 2 or urgency < 2.5):
		cmd.flak_pressed = true
		_flak_wait = 1.5
	cmd.missile_salvo = false # 12-19: ordinary missiles fly nearly straight - funnel missiles do the intercepting
	cmd.missile_single = false
	cmd.funnel_pressed = false
	if _secondary <= 0.0 and to_m.length() > 250.0 and p.skirt_funnels_left > (FUNNEL_RESERVE if p.profile.id == SuitProfile.Id.PENELOPE else 0):
		cmd.funnel_pressed = true # 2 rounds, 1:1 over the threats
		_secondary = 1.5
	# Rifle: quick uncharged shots while the round is inside the arm's reach (70 deg), else hold fire.
	var in_arc := p.forward().angle_to(to_m) < deg_to_rad(60.0)
	cmd.primary_held = in_arc and (p.combat.mode != p.combat.Mode.CHARGE or p.combat.charge < 0.08)
	cmd.primary_released = in_arc and p.combat.mode == p.combat.Mode.CHARGE and not cmd.primary_held
	cmd.primary_pressed = cmd.primary_held and p.combat.mode == p.combat.Mode.BURST
