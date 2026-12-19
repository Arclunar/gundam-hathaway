extends RefCounted
## Movie camera. Keep the boom relative to the recorded hull so speed
## changes cannot leave the subject behind. Only the framing has inertia.
var _heading := 0.0
var _bank := 0.0
var _pace := 0.0
var _lead := Vector3.ZERO
var _pitch := 0.0
var _clearance := 0.0
var _last := Vector3.ZERO
var _ray := PhysicsRayQueryParameters3D.new()
# 12-19 user: keep an enemy in frame with the player, but vary it, with an occasional close-up.
const RIVAL_RANGE := 3500.0
## 12-19 user: viewer's preferred angle from an RMB drag (yaw, pitch rad). Every later shot is composed around it;
## `_bias` eases toward it so a reset (R) glides back. set_bias(.., true) commits a finished drag without easing.
var bias := Vector2.ZERO
var _bias := Vector2.ZERO
## 12-19 user: after a drag the director continues *from* the dragged view - the look direction is rotated with the
## rig at first and drifts back to the shot's own subject over AIM_BACK_S, the angle itself stays.
const AIM_BACK_S := 3.0
var _aim := 0.0
var _rig := Basis.IDENTITY
## 12-19 user: a director with memory. Each shot runs its course, then the next one is chosen from where the camera
## is now (the nearest smooth move wins), what was shot lately (no repeats) and the fight (enemy near, time since
## the last close-up). Orbit / wide shots continue from the current angle. Viewer input (RMB angle, X close-up)
## changes what comes next. Transitions are 1.4 s blends; the shot that was on screen is the blend source.
enum Shot { ORBIT, WIDE, OTS, SIDE, CLOSE, CHASE }
const BLEND_S := 1.4
var _blend_s := BLEND_S
const SHOT_S := [6.0, 6.0, 9.0, 7.0, 3.8, 7.0]
var _shot: int = Shot.ORBIT
var _flip := 1.0 # side of the two-shots / close-up, picked when the shot starts
var _shot_left := 0.0
var _history: Array[int] = []
var _held_close := false
var _from := -1 # blend source shot, -1 = frozen snapshot in _from_rel
var _from_flip := 1.0
var _from_rel: Array = [Vector3.BACK, null, 45.0]
var _mix := 1.0
var _orbit_az := 0.4 # orbit / wide azimuth around the heading (0 = behind)
var _orbit_spin := 0.25
var _last_off := Vector3.BACK
var _last_lens := 45.0
var _rng := RandomNumberGenerator.new()
## 12-19 user: no automatic close-ups here. X enters one and holds it; X again eases out into the next shot.
const CLOSE_OUT_S := 2.5
var close_scale := 1.0 # duration factor of a close-up started by X (held anyway)
func toggle_close() -> void:
	if _shot == Shot.CLOSE and _mix > 0.5:
		_held_close = false
		_next_shot()
		_blend_s = CLOSE_OUT_S
	else:
		_start(Shot.CLOSE, _best_flip(Shot.CLOSE))
		_held_close = true

func set_bias(b: Vector2, instant := false) -> void:
	bias = Vector2(b.x, clampf(b.y, -1.2, 1.2))
	if instant:
		_bias = bias
		_aim = 1.0 # a drag just ended: start from the dragged view (look rotated too), then re-aim over AIM_BACK_S
var _rival: Node3D
var _rival_dir := Vector3.FORWARD
var _sep := 0.0
var _rw := 0.0 # rival weight: 0 = no enemy worth framing

var _height := 20.0
var _t := 0.0
var _rush := 0.0

## Camera offset from the player, look target relative to the player (null = lead-the-motion solo framing) and lens.
func _geom(shot: int, flip: float) -> Array:
	var height := _height
	match shot:
		Shot.ORBIT, Shot.WIDE:
			var wide := 1.0 if shot == Shot.WIDE else 0.0
			var az := _heading + _orbit_az
			var elev := lerpf(0.18 + 0.36 * cos(_t * 0.58 + 0.85) - 0.58 * _pitch, 0.45 - 0.25 * _pitch, wide)
			var r := lerpf(height * (2.65 + 0.55 * _pace + 0.24 * sin(_t * 0.76)), height * (9.5 + _pace), wide)
			return [Vector3(sin(az) * cos(elev), sin(elev), cos(az) * cos(elev)) * r, null, 42.0 + 6.0 * _pace + 4.0 * _rush + 5.0 * wide]
		Shot.CLOSE: # front three-quarter on the player
			var caz := _heading + PI + 0.8 * flip
			return [Vector3(sin(caz) * cos(0.12), sin(0.12), cos(caz) * cos(0.12)) * height * 1.55, Vector3.UP * height * 0.12, 30.0]
	var d := _rival_dir
	var side := d.cross(Vector3.UP).normalized() * flip
	if side.is_zero_approx(): side = Vector3.RIGHT
	if shot == Shot.CHASE: # 12-19 user: high behind the player toward the enemy, both in frame
		return [(-d + Vector3.UP * 0.55).normalized() * height * (6.0 + 1.5 * _pace), d * minf(_sep * 0.35, height * 8.0), 48.0]
	if shot == Shot.OTS:
		return [(-d + side * 0.55 + Vector3.UP * 0.3).normalized() * height * (3.4 + 1.2 * _pace), d * minf(_sep * 0.3, height * 5.0), 46.0 + 4.0 * _pace]
	var span := clampf(_sep * 0.8, height * 4.0, 1000.0)
	return [side * span + d * _sep * 0.45 + Vector3.UP * span * 0.22, d * _sep * 0.5, 52.0]

func _best_flip(shot: int) -> float:
	if shot in [Shot.ORBIT, Shot.WIDE, Shot.CHASE]: return 1.0
	return 1.0 if _last_off.angle_to(_geom(shot, 1.0)[0]) <= _last_off.angle_to(_geom(shot, -1.0)[0]) else -1.0

func _start(shot: int, flip: float) -> void:
	if _mix < 1.0: # mid-blend: freeze what is on screen as the new source
		_from = -1
		_from_rel = [_last_off, null, _last_lens]
	else:
		_from = _shot
		_from_flip = _flip
	if shot in [Shot.ORBIT, Shot.WIDE] and _shot not in [Shot.ORBIT, Shot.WIDE]:
		# continue from the current angle, keep turning the way the camera already sits relative to the tail
		_orbit_az = angle_difference(_heading, atan2(_last_off.x, _last_off.z))
		_orbit_spin = absf(_orbit_spin) * (-1.0 if _orbit_az > 0.0 else 1.0)
	_shot = shot
	_flip = flip
	_mix = 0.0
	_swing_sign.clear()
	_held_close = false
	_shot_left = SHOT_S[shot] * (close_scale if shot == Shot.CLOSE else 1.0) * _rng.randf_range(0.8, 1.25)
	_history.push_front(shot)
	if _history.size() > 3: _history.pop_back()

func _next_shot() -> void:
	var best: int = Shot.ORBIT
	var best_flip := 1.0
	var best_cost := INF
	var near := smoothstep(1300.0, 750.0, _sep)
	for shot in Shot.values():
		if shot in [Shot.OTS, Shot.SIDE, Shot.CHASE] and _rw < 0.5: continue
		if shot in [Shot.ORBIT, Shot.WIDE] and _rw >= 0.5: continue # 12-19 user: enemy around - no shots staring at the player
		if shot == Shot.SIDE and near < 0.3: continue
		if shot == Shot.CLOSE: continue # only by X
		var flip := _best_flip(shot)
		var orbiting: bool = shot in [Shot.ORBIT, Shot.WIDE] and _shot not in [Shot.ORBIT, Shot.WIDE]
		# continuity: the smallest camera move (orbit / wide pick up from the current angle, so they barely move)
		var cost: float = 0.15 if orbiting else _last_off.angle_to(_geom(shot, flip)[0]) / PI * 1.2
		if shot == _shot: cost += 2.0
		elif _history.size() > 1 and shot == _history[1]: cost += 0.7
		match shot:
			Shot.WIDE: cost += 0.3
			Shot.OTS: cost -= 0.6
			Shot.SIDE: cost -= 0.5 * near
		cost += _rng.randf() * 0.35
		if cost < best_cost:
			best_cost = cost
			best = shot
			best_flip = flip
	_start(best, best_flip)

## Blend two camera offsets around the player in azimuth / elevation / distance. Vector3.slerp of near-opposite
## offsets picks a different way round from frame to frame (the camera jumps); here the azimuth gap is tracked
## continuously per key from the blend's first frame (unwrapped), so the way round can never flip.
var _swing_sign := {}
func _swing(a: Vector3, b: Vector3, w: float, key: int) -> Vector3:
	var la := a.length()
	var lb := b.length()
	if la < 0.0001 or lb < 0.0001: return a.lerp(b, w)
	var diff := angle_difference(atan2(a.x, a.z), atan2(b.x, b.z))
	if _swing_sign.has(key):
		var prev: float = _swing_sign[key]
		diff = prev + angle_difference(prev, diff)
	_swing_sign[key] = diff
	var az := atan2(a.x, a.z) + diff * w
	var el := lerpf(asin(clampf(a.y / la, -1.0, 1.0)), asin(clampf(b.y / lb, -1.0, 1.0)), w)
	return Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * lerpf(la, lb, w)

func _pick_rival(center: Vector3, rivals: Array) -> Node3D:
	var best: Node3D = null
	var best_d := RIVAL_RANGE
	for r in rivals:
		if not is_instance_valid(r) or not r.alive or not r.visible: continue
		var d := center.distance_to(r.global_position)
		if d < best_d: best_d = d; best = r
	# Hold the current rival unless another is clearly closer, so the shot doesn't jump between enemies.
	if is_instance_valid(_rival) and _rival.alive and _rival.visible and best != null:
		if center.distance_to(_rival.global_position) < minf(RIVAL_RANGE, best_d * 1.5): return _rival
	return best

func step(camera: Camera3D, player, tick: int, hz: int, cut := false, rivals: Array = []) -> void:
	var dt := 1.0 / maxi(1, hz)
	var t := tick * dt
	var center: Vector3 = player.global_position
	var height: float = maxf(5.0, player.profile.target_height)
	var velocity: Vector3 = player.velocity
	var speed := velocity.length()
	var travel := velocity.normalized()
	var nose: Vector3 = -player.global_basis.z.normalized()
	# Hold the horizon through rolls and vertical climbs. Crossfade the
	# heading source independently of vertical speed.
	var horizontal := Vector2(velocity.x, velocity.z).length()
	var nose_yaw := atan2(-nose.x, -nose.z) if absf(nose.y) < 0.98 else _heading
	var yaw := lerp_angle(nose_yaw, atan2(-velocity.x, -velocity.z), smoothstep(15.0, 85.0, horizontal))
	cut = cut or tick == 0 or center.distance_squared_to(_last) > height * height * 16.0
	_last = center
	var follow := 1.0 if cut else 1.0 - exp(-dt * 3.4)
	var turn := 0.0 if cut else angle_difference(_heading, yaw)
	_heading = yaw if cut else _heading + clampf(turn * follow, -1.45 * dt, 1.45 * dt)
	_bank = lerpf(_bank, clampf(turn * 0.24, -0.16, 0.16), follow)
	_pace = lerpf(_pace, smoothstep(30.0, 360.0, speed), follow)
	_pitch = lerpf(_pitch, travel.y * _pace, follow)
	var rush := smoothstep(0.0, 0.32, float(player.boost_intensity))
	_lead = _lead.lerp(travel * _pace * 0.54 + nose * 0.12, follow)

	_rival = _pick_rival(center, rivals)
	var rival_follow := 1.0 if cut else 1.0 - exp(-dt * 1.8)
	if _rival != null:
		var to: Vector3 = _rival.global_position - center
		_rival_dir = to.normalized() if cut or _rw < 0.01 else _rival_dir.slerp(to.normalized(), rival_follow).normalized()
		_sep = to.length() if cut else lerpf(_sep, to.length(), rival_follow)
	_rw = lerpf(_rw, 1.0 if _rival != null else 0.0, 1.0 if cut else 1.0 - exp(-dt * 1.2))

	_height = height
	_t = t
	_rush = rush
	if cut: # tick 0 / lap restart / teleport: same opening every time
		_rng.seed = 7
		_shot = Shot.ORBIT
		_history.clear()
		_held_close = false
		_mix = 1.0
		_orbit_az = 0.6
		_orbit_spin = 0.25
		_shot_left = 0.0 if _rw > 0.5 else SHOT_S[Shot.ORBIT] # enemy around: open on a two-shot
	_orbit_az += _orbit_spin * dt
	if absf(_orbit_az) > 1.9: _orbit_spin = -signf(_orbit_az) * absf(_orbit_spin) # sweep back toward the tail
	_shot_left -= dt
	var found := _shot in [Shot.ORBIT, Shot.WIDE] and _rw > 0.6 and not cut # an enemy turned up: leave the solo shot
	var lost := _shot in [Shot.OTS, Shot.SIDE, Shot.CHASE] and (_rw < 0.3 or (_shot == Shot.SIDE and _sep > 1500.0))
	if lost or found or (_shot_left <= 0.0 and not _held_close):
		_next_shot()
		if lost or found: _blend_s = 3.0 # enemy gone: ease out of the two-shot slowly
	_mix = 1.0 if cut else minf(1.0, _mix + dt / _blend_s)
	if _mix >= 1.0: _blend_s = BLEND_S
	var w := smoothstep(0.0, 1.0, _mix)
	var cur := _geom(_shot, _flip)
	var src: Array = _geom(_from, _from_flip) if _from >= 0 else _from_rel
	if w >= 1.0: _swing_sign.clear()
	var offset: Vector3 = cur[0] if w >= 1.0 else _swing(src[0], cur[0], w, 0)
	_last_off = offset
	var wide := (1.0 if _shot in [Shot.WIDE, Shot.SIDE] else 0.0) * w + (1.0 if _from in [Shot.WIDE, Shot.SIDE] else 0.0) * (1.0 - w)
	var lens: float = lerpf(src[2], cur[2], w)
	_last_lens = lens
	# Look targets: null = solo framing, resolved once the final axis is known.
	var focus_cur = cur[1]
	var focus_src = src[1] if w < 1.0 else null
	_bias = bias if cut else _bias.lerp(bias, 1.0 - exp(-dt * 2.0))
	_rig = Basis.IDENTITY
	_aim = 0.0 if cut else move_toward(_aim, 0.0, dt / AIM_BACK_S)
	if not _bias.is_zero_approx():
		_rig = Basis(Vector3.UP, _bias.x)
		var turned := _rig * offset
		var tilt := Vector3.UP.cross(turned).normalized()
		if not tilt.is_zero_approx():
			# Pitch, but never over the top (past vertical the look basis flips and the shot loses everything).
			var elev := asin(clampf(turned.normalized().y, -1.0, 1.0))
			_rig = Basis(tilt, clampf(elev + _bias.y, -0.35, 1.3) - elev) * _rig
		offset = _rig * offset
	# Keep the lens above the sea and in front of world geometry.
	offset.y = maxf(offset.y, minf(0.0, 4.0 - center.y))
	_ray.from = center
	_ray.to = center + offset
	_ray.collision_mask = 1
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(_ray)
	var limit := offset.length()
	if not hit.is_empty():
		limit = maxf(0.5, center.distance_to(hit.position) - 2.0)
	# Pull in at once, ease out (proportionally, so the long side shot opens in a few seconds).
	_clearance = limit if cut or limit < _clearance else lerpf(_clearance, limit, maxf(1.0 - exp(-dt * 2.2), height * dt * (1.6 + 1.8 * wide) / maxf(1.0, limit - _clearance)))
	var axis := offset.normalized()
	var eye := center + axis * _clearance
	var solo: Vector3 = _lead.slide(axis) * minf(height * (1.0 + 1.6 * wide), _clearance * 0.36)
	var f_cur: Vector3 = solo if focus_cur == null else focus_cur
	var f_src: Vector3 = (solo if focus_src == null else focus_src) if w < 1.0 else f_cur
	var focus := center + f_src.lerp(f_cur, w)
	if _aim > 0.0: # turn the look with the rig, fading out: the handoff matches the dragged view
		focus = center + Basis(Quaternion.IDENTITY.slerp(_rig.get_rotation_quaternion(), smoothstep(0.0, 1.0, _aim))) * (focus - center)
	# 12-19 user: with a dragged angle, never a shot with neither the player nor the enemy - if both are out of
	# frame, turn toward the one nearest the view (an enemy-only shot is fine).
	if not _bias.is_zero_approx():
		var look := focus - eye
		var room := deg_to_rad(camera.fov) * 0.5 * 0.8
		var best := center - eye
		var miss := look.angle_to(best)
		if _rival != null and _rw > 0.5 and look.angle_to(_rival.global_position - eye) < miss:
			best = _rival.global_position - eye
			miss = look.angle_to(best)
		if miss > room and not look.cross(best).is_zero_approx():
			focus = eye + look.rotated(look.cross(best).normalized(), miss - room)
	camera.global_transform = Transform3D(Basis.looking_at(focus - eye, Vector3.UP).rotated(-axis, _bank), eye)
	camera.fov = lens if cut else lerpf(camera.fov, lens, follow)
