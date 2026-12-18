extends RefCounted
## Movie-clock camera. Keep the boom relative to the recorded hull so speed
## changes cannot leave the subject behind. Only the framing has inertia.
var _heading := 0.0
var _bank := 0.0
var _pace := 0.0
var _lead := Vector3.ZERO
var _pitch := 0.0
var _clearance := 0.0
var _last := Vector3.ZERO
var _ray := PhysicsRayQueryParameters3D.new()

func step(camera: Camera3D, player, tick: int, hz: int, cut := false) -> void:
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
	# Keep the lens above the sea and in front of world geometry.
	offset.y = maxf(offset.y, minf(0.0, 4.0 - center.y))
	_ray.from = center
	_ray.to = center + offset
	_ray.collision_mask = 1
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(_ray)
	var limit := offset.length()
	if not hit.is_empty():
		limit = maxf(0.5, center.distance_to(hit.position) - 2.0)
	_clearance = limit if cut else minf(limit, _clearance + height * dt * (1.6 + 1.8 * wide))
	var axis := offset.normalized()
	var eye := center + axis * _clearance
	var focus := center + _lead.slide(axis) * minf(height * (1.0 + 1.6 * wide), _clearance * 0.36)
	camera.global_transform = Transform3D(Basis.looking_at(focus - eye, Vector3.UP).rotated(-axis, _bank), eye)
	var lens := 42.0 + 6.0 * _pace + 4.0 * rush + 5.0 * wide
	camera.fov = lens if cut else lerpf(camera.fov, lens, follow)
