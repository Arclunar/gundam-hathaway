extends SceneTree
const Dynamics = preload("res://scripts/simulation/flight_dynamics.gd")
const Command = preload("res://scripts/simulation/control_command.gd")
const Adapter = preload("res://scripts/simulation/flight_input_adapter.gd")
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("FLIGHT_UNIT ", "PASS " if ok else "FAIL ", message)

func key(adapter, code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	adapter.feed(event)

func run_at(hz: int):
	var state = Dynamics.new()
	state.reset(Vector3.ZERO)
	var command = Command.new()
	command.translation = Vector3(0.4, 0.0, -0.8)
	command.vertical = 0.2
	command.rotation = Vector3(0.2, -0.3, 0.1)
	for i in hz * 3: state.advance(command, 1.0 / hz)
	return state

func check_environment() -> void:
	var flight := Dynamics.new()
	var input := Command.new()
	flight.advance(input, 2.0)
	check(flight.linear_velocity.is_zero_approx(), "lift compensates gravity in hover")
	var speeds := PackedFloat32Array()
	for axis in [Vector3.UP, Vector3.FORWARD, Vector3.DOWN]:
		flight.reset(Vector3.ZERO)
		input.translation = Vector3(axis.x, 0.0, axis.z)
		input.vertical = axis.y
		flight.advance(input, 50.0)
		speeds.append(flight.linear_velocity.length())
	check(speeds[0] < speeds[1] and speeds[1] < speeds[2], "climb slower than level, dive above level terminal speed")
	input.vertical = 0.0
	flight.reset(Vector3.ZERO)
	flight.linear_velocity = Vector3.DOWN * 40.0
	flight.advance(input, 1.0)
	check(flight.linear_velocity.length() < 40.0, "unpowered descent recovers toward hover")
	flight.reset(Vector3.ZERO)
	flight.environment_mode = Dynamics.EnvironmentMode.BALLISTIC
	flight.advance(input, 0.01)
	check(absf(flight.linear_velocity.y + 0.0981) < 0.001, "dismounted gravity applied once")
	flight.reset(Vector3.ZERO)
	flight.environment_mode = Dynamics.EnvironmentMode.SPACE
	var drift := Vector3(200.0, -80.0, -150.0)
	flight.linear_velocity = drift
	flight.advance(input, 4.0)
	check(flight.linear_velocity.is_equal_approx(drift), "no gravity or drag in space")
	input.brake = true
	flight.advance(input, 0.5)
	check(flight.linear_velocity.length() < drift.length(), "active space braking still works")
	var turning := Dynamics.new()
	var baseline := Dynamics.new()
	baseline.config.turn_drag = 0.0
	input.brake = false
	input.translation = Vector3.RIGHT
	input.boost = true
	for model in [turning, baseline]:
		model.linear_velocity = Vector3.FORWARD * 450.0
		model.advance(input, 1.0)
	check(turning.linear_velocity.length() < baseline.linear_velocity.length(), "high lateral load costs speed")

func _initialize() -> void:
	check_environment()
	var state = Dynamics.new()
	var top: float = state.config.top_speed
	var command = Command.new()
	state.reset(Vector3.ZERO)
	var thrust: float = state.config.thrust_acceleration
	var drag: float = state.config.linear_drag
	# --- V2: direction keys accelerate, air drag slows, Shift accelerates harder
	command.translation = Vector3.FORWARD
	state.advance(command, 1.0)
	check(state.linear_velocity.z < -0.8 * thrust * 0.9 and absf(state.linear_velocity.x) < 0.01, "W accelerates forward")
	state.advance(command, 60.0)
	check(absf(state.linear_velocity.length() - thrust / drag) < 2.0, "W alone settles at drag terminal speed thrust/drag")
	command.translation = Vector3.ZERO
	var before: float = state.linear_velocity.length()
	state.advance(command, 0.5)
	var after_half: float = state.linear_velocity.length()
	check(after_half < before and after_half > 0.8 * before, "release: air drag slows naturally, no instant stop")
	for axis in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		state.reset(Vector3.ZERO)
		command.translation = axis
		state.advance(command, 1.0)
		check(state.linear_velocity.normalized().distance_to(axis) < 0.01, "thrust direction " + str(axis))
	command.translation = Vector3.ZERO
	for v in [1.0, -1.0]:
		state.reset(Vector3.ZERO)
		state.attitude = Basis(Vector3.FORWARD, 2.5)
		state.target_attitude = state.attitude # D6: rolled past 90 deg, Q/E follow the body up axis
		state.cruise_heading = state.attitude
		command.vertical = v
		state.advance(command, 1.0)
		check(state.linear_velocity.normalized().distance_to(state.attitude.y * v) < 0.01, "D6 body vertical " + str(v))
	command.vertical = 0.0
	# --- budget / over-G / jerk
	var hud_limit: float = load("res://scripts/ui/hud.gd").OVER_G_THRESHOLD * 9.81 * load("res://scripts/data/suit_profile.gd").SPEED_REAL_MULT
	check(maxf(thrust * state.config.boost_multiplier, state.config.brake_acceleration) < hud_limit, "max boosted thrust and brake stay under HUD over-G (display units)")
	var shared = Dynamics.new()
	command.boost = true
	command.translation = Vector3(1, 0, -1)
	command.vertical = 1.0
	var peak_seen := 0.0
	var peak_jerk := 0.0
	var last := Vector3.ZERO
	for i in 600:
		shared.advance(command, 0.01)
		peak_seen = maxf(peak_seen, shared.thrust_acceleration.length())
		peak_jerk = maxf(peak_jerk, (shared.thrust_acceleration - last).length() / 0.01)
		last = shared.thrust_acceleration
	check(peak_seen <= thrust * state.config.boost_multiplier + 0.01, "all six directions together share one thrust budget")
	check(peak_jerk <= state.config.jerk * 1.01, "thrust change respects jerk limit")
	check(absf(shared.linear_velocity.length() - top) < top * 0.2 or shared.linear_velocity.length() < top * 1.01, "boosted terminal speed stays near the top speed")
	command.translation = Vector3.ZERO
	command.vertical = 0.0
	var braked = Dynamics.new()
	var worst := 0.0
	for boost_on in [false, true]:
		braked.reset(Vector3.ZERO)
		braked.linear_velocity = Vector3(0, 0, -top)
		command.boost = boost_on
		command.brake = true
		for i in 1200:
			braked.advance(command, 0.01)
			worst = maxf(worst, braked.acceleration_world.length())
	check(worst < hud_limit, "brake (+boost) stays under over-G threshold")
	check(braked.linear_velocity.length() < 0.5 and braked.linear_velocity.z <= 0.0, "brake stops without reversing")
	command.brake = false
	var plain = Dynamics.new()
	var boosted = Dynamics.new()
	command.translation = Vector3.FORWARD
	command.boost = false
	plain.advance(command, 2.0)
	command.boost = true
	boosted.advance(command, 2.0)
	command.boost = false
	check(boosted.linear_velocity.length() > plain.linear_velocity.length() * 1.5, "Shift gives clearly stronger acceleration")
	var cruising = Dynamics.new()
	command.speed_scale = 1.5
	cruising.advance(command, 80.0)
	command.speed_scale = 1.0
	plain.advance(command, 80.0)
	check(absf(cruising.linear_velocity.length() / plain.linear_velocity.length() - 1.5) < 0.02, "cruise speed scale 1.5 raises terminal speed by 1.5x")
	# 12-10 user: cruise accel_scale 2 -> about twice the early speed, same terminal speed.
	var acc1 = Dynamics.new()
	var acc2 = Dynamics.new()
	acc1.advance(command, 1.0)
	command.accel_scale = 2.0
	acc2.advance(command, 1.0)
	var early_ratio: float = acc2.linear_velocity.length() / acc1.linear_velocity.length()
	acc2.advance(command, 80.0)
	command.accel_scale = 1.0
	acc1.advance(command, 80.0)
	check(early_ratio > 1.8 and absf(acc2.linear_velocity.length() / acc1.linear_velocity.length() - 1.0) < 0.02, "accel_scale 2 doubles acceleration, same terminal speed (early x%.2f)" % early_ratio)
	command.translation = Vector3.ZERO
	# --- turning keeps momentum
	state.reset(Vector3.ZERO)
	state.attitude = Basis(Vector3.UP, PI * 0.5)
	state.linear_velocity = Vector3(0, 0, -0.6 * top)
	command.translation = Vector3.FORWARD
	state.advance(command, 0.1)
	check(state.linear_velocity.z < -0.5 * top and state.linear_velocity.x < 0.0, "turning keeps world momentum then bends toward new heading")
	command.translation = Vector3.ZERO
	var frozen = Dynamics.new()
	command.heading_follows_body = false
	command.translation = Vector3.FORWARD
	frozen.attitude = Basis(Vector3.UP, PI * 0.5)
	frozen.advance(command, 5.0)
	check(frozen.linear_velocity.z < -100.0 and absf(frozen.linear_velocity.x) < 1.0, "frozen cruise heading ignores body attitude")
	command.heading_follows_body = true
	command.translation = Vector3.ZERO
	# --- V2-04: inverted body does not right itself
	var inverted = Dynamics.new()
	inverted.reset(Vector3.ZERO, Basis(Vector3.FORWARD, PI))
	var idle = Command.new()
	for i in 600: inverted.advance(idle, 0.01)
	check(inverted.attitude.y.dot(Vector3.DOWN) > 0.999, "inverted body stays inverted with no input")
	inverted.advance(load("res://scripts/simulation/control_command.gd").new(), 0.01)
	var yaw_cmd = Command.new()
	yaw_cmd.turn_request = Vector2(0.4, 0.0)
	inverted.advance(yaw_cmd, 0.01)
	yaw_cmd.turn_request = Vector2.ZERO
	for i in 600: inverted.advance(yaw_cmd, 0.01)
	check(inverted.attitude.y.dot(Vector3.DOWN) > 0.99, "mouse turns while inverted do not roll the body upright")
	# --- attitude: rate input and mouse target controller
	command.rotation = Vector3(0, 1, 0)
	state.reset(Vector3.ZERO)
	state.advance(command, 1.0)
	check(state.angular_velocity.y > 1.0 and absf(state.attitude.determinant() - 1.0) < 0.001, "torque drives orthonormal attitude")
	check(state.linear_velocity.is_zero_approx(), "rotation does not invent translation")
	var w1: float = state.angular_velocity.y
	state.reset(Vector3.ZERO)
	command.turn_scale = 1.5
	state.advance(command, 3.0)
	command.turn_scale = 1.0
	check(absf(state.angular_velocity.y / maxf(w1, 0.001) - 1.5) < 0.05, "turn_scale 1.5 raises the body rate 1.5x (%.2f vs %.2f rad/s)" % [state.angular_velocity.y, w1])
	state.reset(Vector3.ZERO)
	command.rotation = Vector3.ZERO
	state.reset(Vector3.ZERO)
	var mouse = Command.new()
	mouse.turn_request = Vector2(0.5, 0.0) # yaw left 0.5 rad, accumulated in one tick
	state.advance(mouse, 0.016)
	mouse.turn_request = Vector2.ZERO
	for i in 600: state.advance(mouse, 0.01)
	var yaw_error: float = state._error_vector(state.attitude, state.target_attitude).length()
	check(yaw_error < 0.005 and state.angular_velocity.length() < 0.01, "mouse target is completed after input stops, then rates settle")
	check(state._error_vector(state.attitude, Basis(Vector3.UP, 0.5)).length() < 0.01, "attitude reaches accumulated mouse target")
	state.reset(Vector3.ZERO)
	mouse.turn_request = Vector2(3.0, 0.0)
	state.advance(mouse, 0.016)
	check(state._error_vector(state.attitude, state.target_attitude).length() <= state.config.max_attitude_error + 0.001, "mouse target cannot wind up beyond the error bound")
	mouse.turn_request = Vector2.ZERO
	var keys = Command.new()
	keys.rotation = Vector3(0, 0, 1)
	state.advance(keys, 0.5)
	check(state._error_vector(state.attitude, state.target_attitude).length() < 0.02, "explicit rate input takes over from the mouse target")
	var base = run_at(120)
	for hz in [30, 60]:
		var other = run_at(hz)
		check(other.position.distance_to(base.position) < 0.5 and other.linear_velocity.distance_to(base.linear_velocity) < 0.5, "bounded 30/60/120 Hz drift at " + str(hz))
	# --- adapter
	var adapter = Adapter.new()
	key(adapter, KEY_W, true)
	check(adapter.sample(1, 0.016, 1.4).translation == Vector3.FORWARD, "adapter maps physical input to command")
	adapter.clear()
	check(adapter.sample(2, 0.016, 1.4).translation.is_zero_approx(), "input release clears held intent")
	key(adapter, KEY_E, true)
	check(adapter.sample(3, 0.016, 1.4).vertical == 1.0, "E is world-up intent")
	key(adapter, KEY_E, false)
	key(adapter, KEY_Q, true)
	check(adapter.sample(3, 0.016, 1.4).vertical == -1.0, "Q is world-down intent")
	adapter.clear()
	key(adapter, KEY_SPACE, true)
	key(adapter, KEY_A, true)
	var roll_command = adapter.sample(4, 0.016, 1.4)
	check(roll_command.rotation.z > 0.0 and roll_command.translation.x == 0.0, "Space+A rolls left and suppresses strafe")
	adapter.clear()
	key(adapter, KEY_D, true)
	var strafe_only = adapter.sample(4, 0.016, 1.4)
	check(strafe_only.translation.x > 0.0 and strafe_only.rotation.z == 0.0, "D alone strafes without rolling")
	adapter.clear()
	key(adapter, KEY_CTRL, true)
	check(adapter.sample(5, 0.1, 1.4).brake, "Ctrl hold brakes")
	key(adapter, KEY_CTRL, false)
	key(adapter, KEY_Z, true)
	key(adapter, KEY_Z, false)
	check(adapter.sample(6, 0.1, 1.4).cruise, "Z toggles cruise on")
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	rmb.pressed = true
	adapter.feed(rmb)
	check(adapter.sample(7, 0.1, 1.4).cruise, "D2: RMB aiming keeps cruise")
	adapter.clear()
	adapter.bindings["up"] = [KEY_U]
	key(adapter, KEY_U, true)
	check(adapter.sample(20, 0.016, 1.4).vertical == 1.0, "rebinding an action takes effect")
	adapter.clear()
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(10, -10)
	motion.screen_relative = motion.relative
	adapter.feed(motion)
	var mouse_command = adapter.sample(21, 0.1, 1.4)
	check(mouse_command.turn_request.y > 0.0 and mouse_command.turn_request.x < 0.0 and mouse_command.rotation.is_zero_approx(), "mouse motion becomes pitch-up/yaw-right target request, not a rate")
	check(adapter.sample(22, 0.1, 1.4).turn_request == Vector2.ZERO, "mouse displacement consumed once")
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_MIDDLE
	button.pressed = true
	adapter.feed(button)
	adapter.feed(motion)
	check(adapter.sample(23, 0.1, 1.4).turn_request == Vector2.ZERO, "head look does not steer hull")
	adapter.clear()
	button.button_index = MOUSE_BUTTON_RIGHT
	adapter.feed(motion)
	adapter.feed(button)
	check(adapter.sample(24, 0.1, 1.4).turn_request == Vector2.ZERO, "entering ADS drops pending flight motion")
	adapter.clear()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	adapter.feed(button)
	button.pressed = false
	adapter.feed(button)
	var edges = adapter.sample(25, 0.1, 1.4)
	check(edges.primary_pressed and edges.primary_released and not edges.primary_held, "fast press/release retains both command edges")
	adapter.clear()
	var warp := InputEventMouseMotion.new()
	warp.relative = Vector2(-480, -222)
	warp.screen_relative = warp.relative
	adapter.feed(warp)
	check(adapter.sample(40, 0.016, 1.4).turn_request == Vector2.ZERO, "cursor-warp sized motion event does not steer the hull")
	print("FLIGHT_UNIT_RESULT ", passed, " PASS / ", failed, " FAIL")
	quit(0 if failed == 0 else 1)
