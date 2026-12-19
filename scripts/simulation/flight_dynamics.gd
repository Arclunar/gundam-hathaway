extends RefCounted
const Config = preload("res://scripts/simulation/flight_config.gd")
var config = Config.new()
enum EnvironmentMode { LIFT, BALLISTIC, SPACE }
var environment_mode := EnvironmentMode.LIFT
var position := Vector3.ZERO
var attitude := Basis.IDENTITY
var linear_velocity := Vector3.ZERO
var angular_velocity := Vector3.ZERO # body rad/s
var acceleration_world := Vector3.ZERO
var thrust_acceleration := Vector3.ZERO # jerk-limited state; drag/brake are added on top
var target_attitude := Basis.IDENTITY # accumulated mouse target; the only attitude goal
var _heading_was_frozen := false
var _restore_left := 0.0
var cruise_heading := Basis.IDENTITY # thrust reference; independent of body attitude when frozen
var integrated_time := 0.0

func reset(origin: Vector3, frame := Basis.IDENTITY) -> void:
	position = origin
	attitude = frame.orthonormalized()
	cruise_heading = attitude
	target_attitude = attitude
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	acceleration_world = Vector3.ZERO
	thrust_acceleration = Vector3.ZERO
	integrated_time = 0.0

func advance(command, delta: float) -> void:
	if command.turn_request != Vector2.ZERO:
		target_attitude = (target_attitude * Basis(Vector3.UP, command.turn_request.x) * Basis(Vector3.RIGHT, command.turn_request.y)).orthonormalized()
		var lead := _error_vector(attitude, target_attitude)
		if lead.length() > config.max_attitude_error:
			target_attitude = (attitude * Basis(lead.normalized(), config.max_attitude_error)).orthonormalized()
	# Substep the complete interval, never discard slow-frame elapsed time.
	var remaining := maxf(delta, 0.0)
	while remaining > 0.0000001:
		var step := minf(remaining, config.max_substep)
		_integrate(command, step)
		remaining -= step
	integrated_time += maxf(delta, 0.0)

## Body-frame rotation vector taking `from` to `to` (shortest path).
func _error_vector(from: Basis, to: Basis) -> Vector3:
	var q := (from.inverse() * to).orthonormalized().get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var angle := 2.0 * acos(clampf(q.w, -1.0, 1.0))
	var axis := Vector3(q.x, q.y, q.z)
	return axis.normalized() * angle if axis.length_squared() > 0.0000000001 else Vector3.ZERO

var _coasting := false
func _integrate(command, dt: float) -> void:
	var max_rate: float = config.max_angular_rate * command.turn_scale
	var ang_acc: float = config.angular_acceleration * command.turn_scale # reach the higher rate as quickly
	var target_rate: Vector3 = command.rotation.limit_length(1.0) * max_rate
	if command.turn_request != Vector2.ZERO: _coasting = false # the mouse owns the goal again
	if command.rotation.length_squared() > 0.0000001:
		target_attitude = attitude # explicit rate input owns the body; mouse goal restarts from here
		_coasting = true
	elif _coasting:
		# 12-19 user: after a key roll / turn the body just brakes to a stop where it ends up. Holding the
		# release attitude made it overshoot and then pull back.
		target_attitude = attitude
		target_rate = Vector3.ZERO
		if angular_velocity.length() < 0.02: _coasting = false
	else:
		var error := _error_vector(attitude, target_attitude)
		var distance := error.length()
		if distance > 0.0001:
			var rate := minf(minf(distance * config.attitude_gain, sqrt(1.6 * ang_acc * distance)), max_rate)
			target_rate = error / distance * rate
	var angular_accel: Vector3 = ((target_rate - angular_velocity) * config.angular_damping).limit_length(ang_acc)
	var midpoint_rate := angular_velocity + angular_accel * (dt * 0.5)
	angular_velocity += angular_accel * dt
	var angle := midpoint_rate.length() * dt
	var middle_attitude := attitude
	if angle > 0.00000001:
		var axis := midpoint_rate.normalized()
		middle_attitude = attitude * Basis(axis, angle * 0.5)
		attitude = (attitude * Basis(axis, angle)).orthonormalized()
	var boost: float = config.boost_multiplier if command.boost else 1.0
	if not command.heading_follows_body:
		_heading_was_frozen = true
	elif _heading_was_frozen:
		_heading_was_frozen = false
		_restore_left = config.heading_restore
	if command.heading_follows_body:
		if _restore_left > 0.0:
			# Blend back over heading_restore instead of snapping when aiming ends.
			cruise_heading = cruise_heading.slerp(middle_attitude, clampf(dt / (_restore_left), 0.0, 1.0)).orthonormalized()
			_restore_left = maxf(_restore_left - dt, 0.0)
		else:
			cruise_heading = middle_attitude
	# V2: keys push along their composite direction (W fwd, S back, A/D side in the thrust frame,
	# D6: Q/E along the thrust frame's up axis); one shared budget; drag slows the body when nothing is pressed.
	var local := Vector3(command.translation.x, clampf(command.vertical, -1.0, 1.0), command.translation.z)
	var has_thrust: bool = local.length_squared() > 0.0001 and not bool(command.brake)
	# accel_scale: thrust and drag scale together under thrust -> twice the acceleration, same terminal speed.
	var air_drag: float = 0.0 if environment_mode == EnvironmentMode.SPACE else config.linear_drag / maxf(command.speed_scale, 0.01)
	var eff_drag: float = air_drag * (command.accel_scale if has_thrust else config.coast_drag_scale)
	var push: Vector3 = cruise_heading * local
	var wanted: Vector3 = push.limit_length(1.0) * (config.thrust_acceleration * boost * command.accel_scale)
	if command.brake and linear_velocity.length_squared() > 0.0001:
		# Brake replaces thrust inside the same budget/jerk path; bounded so it never reverses.
		# Drag already decelerates; brake only adds what keeps the total inside the brake budget.
		var drag_now: float = linear_velocity.length() * eff_drag
		var brake: float = maxf(maxf(config.thrust_acceleration * boost, config.brake_acceleration) - drag_now, 0.0)
		# 12-11 user: in cruise, Ctrl decelerates exactly like holding the key opposite the motion (thrust + thrust-mode drag).
		var reverse_total: float = config.thrust_acceleration * boost * command.accel_scale + linear_velocity.length() * air_drag * command.accel_scale
		brake = lerpf(brake, maxf(reverse_total - drag_now, 0.0), clampf(command.brake_as_reverse, 0.0, 1.0))
		wanted = -linear_velocity.normalized() * minf(brake, linear_velocity.length() / 0.25) # fades over the last 0.25 s
	thrust_acceleration = thrust_acceleration.move_toward(wanted, config.jerk * command.accel_scale * dt)
	acceleration_world = thrust_acceleration - linear_velocity * eff_drag
	if environment_mode != EnvironmentMode.SPACE:
		_apply_atmosphere(has_thrust, eff_drag, command.brake)
	position += linear_velocity * dt + acceleration_world * (0.5 * dt * dt)
	linear_velocity += acceleration_world * dt

func _apply_atmosphere(powered: bool, drag: float, braking: bool) -> void:
	var speed := linear_velocity.length()
	if environment_mode == EnvironmentMode.BALLISTIC:
		# Dismounted Gustav has no lift compensation, including at rest.
		acceleration_world.y -= config.gravity
	if speed < 0.001: return
	var path := linear_velocity / speed
	if environment_mode == EnvironmentMode.LIFT and not braking:
		# Lift cancels gravity normal to the flight path. The component along
		# the path changes kinetic energy without pulling level flight down.
		var gravity: float = config.gravity * smoothstep(0.0, config.hover_blend_speed, speed)
		if not powered:
			# Restore altitude support on coast. A dive must still decay to hover
			# instead of settling at a nonzero vertical terminal speed.
			gravity = minf(gravity, 0.65 * drag * speed)
		acceleration_world -= path * (gravity * path.y)
	# Only thrust bending the velocity vector costs speed. A roll, looking
	# around while coasting, or straight-line braking has no induced drag.
	if speed > 120.0 and not braking:
		var lateral := thrust_acceleration.slide(path).length()
		var load_factor := smoothstep(30.0, 140.0, lateral)
		acceleration_world -= linear_velocity * (config.turn_drag * smoothstep(120.0, 400.0, speed) * load_factor)
