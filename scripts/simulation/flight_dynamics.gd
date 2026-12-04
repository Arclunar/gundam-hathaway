extends RefCounted
const Config = preload("res://scripts/simulation/flight_config.gd")
var config = Config.new()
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

func _integrate(command, dt: float) -> void:
	var target_rate: Vector3 = command.rotation.limit_length(1.0) * config.max_angular_rate
	if command.rotation.length_squared() > 0.0000001:
		target_attitude = attitude # explicit rate input owns the body; mouse goal restarts from here
	else:
		var error := _error_vector(attitude, target_attitude)
		var distance := error.length()
		if distance > 0.0001:
			var rate := minf(minf(distance * config.attitude_gain, sqrt(1.6 * config.angular_acceleration * distance)), config.max_angular_rate)
			target_rate = error / distance * rate
	var angular_accel: Vector3 = ((target_rate - angular_velocity) * config.angular_damping).limit_length(config.angular_acceleration)
	var midpoint_rate := angular_velocity + angular_accel * (dt * 0.5)
	angular_velocity += angular_accel * dt
	var angle := midpoint_rate.length() * dt
	var middle_attitude := attitude
	if angle > 0.00000001:
		var axis := midpoint_rate.normalized()
		middle_attitude = attitude * Basis(axis, angle * 0.5)
		attitude = (attitude * Basis(axis, angle)).orthonormalized()
	var index := clampi(command.gear + 1, 0, config.gear_acceleration.size() - 1)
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
	# Gear is a persistent forward target; keys are temporary offsets. Target is intent only:
	# velocity still changes through the shared thrust budget and jerk limit, so turns keep world momentum.
	var lateral := Vector3(command.translation.x, 0.0, command.translation.z).limit_length(1.0)
	var target_local: Vector3 = Vector3(0.0, 0.0, -config.cruise_ratio[index]) * config.top_speed + lateral * (config.lateral_ratio * config.top_speed)
	var target_world: Vector3 = cruise_heading * target_local + Vector3.UP * (clampf(command.vertical, -1.0, 1.0) * config.vertical_ratio * config.top_speed) # boost raises thrust only
	var budget: float = config.gear_acceleration[index] * boost
	if command.brake:
		# Brake = target velocity zero with a larger budget; same budget/jerk path as thrust.
		target_world = Vector3.ZERO
		budget = maxf(budget, config.brake_acceleration)
	var wanted: Vector3 = ((target_world - linear_velocity) / config.velocity_response).limit_length(budget)
	# One budget for all axes (limit_length on the sum); jerk bounds how fast thrust changes.
	thrust_acceleration = thrust_acceleration.move_toward(wanted, config.jerk * dt)
	acceleration_world = thrust_acceleration
	acceleration_world -= linear_velocity * config.linear_drag
	position += linear_velocity * dt + acceleration_world * (0.5 * dt * dt)
	linear_velocity += acceleration_world * dt
