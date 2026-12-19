extends RefCounted
## Classic movie camera (12-19, before the viewer-driven director): a 32 s movie-clock schedule of two-shots,
## orbit and close-up. Kept as an option (M in playback); RMB in this mode is a temporary look, see replay.gd.
var _heading := 0.0
var _near := 0.0
var _close_flip := 1.0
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
## 12-19 user: X enters / leaves the close-up by hand, and the choice reshapes later shots: leaving one shortens
## the scheduled close-ups (down to none), entering one lengthens them. A held close-up stays until X again.
var close_force := 0 # 1 = held by the viewer, -1 = skip the current scheduled one, 0 = schedule
var close_scale := 1.0 # length of the scheduled close-up window (1 = the original 15.6-20.4 s of the cycle)
var _close_w := 0.0
## 12-19 user: "no close-up" variant - the schedule never cuts in; X holds a close-up, X again eases out slowly.
var manual_close := false
const MANUAL_OUT_S := 2.5
func toggle_close() -> void:
	if manual_close:
		close_force = 0 if close_force == 1 else 1
		return
	if _close_w > 0.5:
		close_force = -1
		close_scale = maxf(0.0, close_scale - 0.35)
	else:
		close_force = 1
		close_scale = minf(2.5, close_scale + 0.35)

func set_bias(b: Vector2, instant := false) -> void:
	bias = Vector2(b.x, clampf(b.y, -1.2, 1.2))
	if instant:
		_bias = bias
		_aim = 1.0 # a drag just ended: start from the dragged view (look rotated too), then re-aim over AIM_BACK_S
var _rival: Node3D
var _rival_dir := Vector3.FORWARD
var _sep := 0.0
var _rw := 0.0 # rival weight: 0 = no enemy worth framing

static func _win(p: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a, b, p) * (1.0 - smoothstep(c, d, p))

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
		# a newly found rival (none framed before) takes its direction at once instead of swinging from a stale one
		_rival_dir = to.normalized() if cut or _rw < 0.01 else _rival_dir.slerp(to.normalized(), rival_follow).normalized()
		_sep = to.length() if cut else lerpf(_sep, to.length(), rival_follow)
	# Linear ramps eased below: an enemy shot down fades the two-shot out over ~3 s instead of whipping to the solo orbit.
	var rw_goal := 1.0 if _rival != null else 0.0
	_rw = rw_goal if cut else move_toward(_rw, rw_goal, dt * (0.6 if rw_goal > _rw else 0.33))
	var rws := smoothstep(0.0, 1.0, _rw)

	# Ease past the tail between broadside passes. At speed, drop back
	# towards the wake and open the lens slightly to give room to manoeuvre.
	# Alternate a wide establishing pass and a shorter pullback. Use the
	# movie clock so a restart or change of playback speed keeps the same shot.
	var phase := fmod(t, 26.0)
	var far_pass := smoothstep(2.2, 6.2, phase) * (1.0 - smoothstep(8.6, 12.1, phase))
	var side_pass := smoothstep(15.0, 18.2, phase) * (1.0 - smoothstep(20.0, 23.1, phase))
	var wide := far_pass + side_pass
	var sweep := sin(t * 0.39 + 0.58)
	var azimuth := _heading + sweep * lerpf(1.88, 1.18, _pace)
	var elevation := 0.18 + 0.36 * cos(t * 0.58 + 0.85) - 0.58 * _pitch
	elevation = lerpf(elevation, 0.45 - 0.25 * _pitch, far_pass)
	var boom := Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation))
	var radius := height * (2.65 + 0.55 * _pace + 0.24 * sin(t * 0.76))
	radius = lerpf(radius, height * (9.5 + _pace), far_pass)
	radius = lerpf(radius, height * (6.0 + _pace), side_pass)
	var offset := boom * radius
	var focus_shift := _lead
	var solo_focus := true

	# 32 s cycle on the movie clock: over-the-shoulder two-shot -> solo orbit -> close-up -> side two-shot.
	# The side alternates each cycle; two-shots fade out when no enemy is near.
	var cyc := fmod(t, 32.0)
	# Side changes at cyc 14 (solo orbit, nothing uses it then) - not at the cycle wrap mid over-the-shoulder shot.
	var flip := 1.0 if int((t + 18.0) / 32.0) % 2 == 0 else -1.0
	if _close_w <= 0.0: _close_flip = flip # a held close-up keeps its side
	# Rate-limited: two hulls closing / opening at 600 m/s otherwise whip the side shot into the shoulder in 0.5 s.
	_near = smoothstep(1300.0, 750.0, _sep) if cut else move_toward(_near, smoothstep(1300.0, 750.0, _sep), dt * 0.4)
	var near := _near
	var ots := (_win(cyc, -1.0, 0.0, 8.0, 10.5) + _win(cyc, 29.5, 32.0, 40.0, 41.0)) * rws
	var side2 := _win(cyc, 20.5, 22.5, 28.0, 29.5) * rws
	ots += side2 * (1.0 - near) # too far apart for a side shot: stay over the shoulder
	side2 *= near
	# 12-19 user: G has no scheduled close-up - fill the solo orbit gap with a high chase two-shot from behind the
	# player toward the enemy (flip-independent, so the side change at cyc 14 stays hidden).
	var chase := _win(cyc, 8.5, 11.0, 19.5, 22.0) * rws if manual_close else 0.0
	var half := 1.4 * close_scale # scale 1 = exactly the original window
	var scheduled := _win(cyc, 17.0 - half, 18.0 - half, 18.0 + half, 19.0 + half) if close_scale > 0.05 and not manual_close else 0.0
	if close_force == -1 and scheduled <= 0.0: close_force = 0 # the skipped window is over
	var want := 1.0 if close_force == 1 else (0.0 if close_force == -1 else scheduled)
	if cut: _close_w = want
	elif manual_close and want < _close_w: _close_w = move_toward(_close_w, want, dt / MANUAL_OUT_S) # slow way back
	else: _close_w = move_toward(_close_w, want, dt * 2.0) # faster than the schedule's ramps: untouched = original curve
	var close := smoothstep(0.0, 1.0, _close_w) if manual_close else _close_w
	var lens := 42.0 + 6.0 * _pace + 4.0 * rush + 5.0 * wide
	for k in 4: # a finished blend forgets its way round
		if [ots, side2, close, chase][k] <= 0.001: _swing_sign.erase(k)
	if ots + side2 + chase > 0.001:
		var d := _rival_dir
		var side := d.cross(Vector3.UP).normalized() * flip
		if side.is_zero_approx(): side = Vector3.RIGHT
		var r := height * (3.4 + 1.2 * _pace)
		var ots_off := (-d + side * 0.55 + Vector3.UP * 0.3).normalized() * r
		var ots_focus := d * minf(_sep * 0.3, height * 5.0)
		var span := clampf(_sep * 0.8, height * 4.0, 1000.0)
		var side_off := side * span + d * _sep * 0.45 + Vector3.UP * span * 0.22
		var side_focus := d * _sep * 0.5
		offset = _swing(offset, ots_off, ots, 0)
		offset = _swing(offset, side_off, side2, 1)
		var cr := height * (6.0 + 1.5 * _pace)
		offset = _swing(offset, (-d + Vector3.UP * 0.55).normalized() * cr, chase, 3)
		# same lead framing as the solo shot (uses the live clearance) so entering a two-shot doesn't jump
		var lead_world := _lead.slide(offset.normalized()) * minf(height * (1.0 + 1.6 * wide), (_clearance if _clearance > 0.0 else radius) * 0.36)
		focus_shift = lead_world.lerp(ots_focus, ots).lerp(side_focus, side2).lerp(d * minf(_sep * 0.35, height * 8.0), chase)
		solo_focus = false
		lens = lerpf(lens, 46.0 + 4.0 * _pace, ots)
		lens = lerpf(lens, 52.0, side2)
		lens = lerpf(lens, 48.0, chase)
	if close > 0.001: # brief front three-quarter close-up on the player
		var caz := _heading + PI + 0.8 * _close_flip
		var close_off := Vector3(sin(caz) * cos(0.12), sin(0.12), cos(caz) * cos(0.12)) * height * 1.55
		offset = _swing(offset, close_off, close, 2)
		if solo_focus:
			focus_shift = _lead.slide(offset.normalized()) * minf(height * (1.0 + 1.6 * wide), (_clearance if _clearance > 0.0 else radius) * 0.36)
			solo_focus = false
		focus_shift = focus_shift.lerp(Vector3.UP * height * 0.12, close)
		lens = lerpf(lens, 30.0, close)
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
	var focus := center + (_lead.slide(axis) * minf(height * (1.0 + 1.6 * wide), _clearance * 0.36) if solo_focus else focus_shift)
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
