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
	command.gear = 2
	for i in hz * 3: state.advance(command, 1.0 / hz)
	return state

func _initialize() -> void:
	var state = Dynamics.new()
	var top: float = state.config.top_speed
	var command = Command.new()
	state.reset(Vector3.ZERO)
	# --- gears: persistent target speed, H stops, R reverses
	command.gear = 2
	state.advance(command, 30.0)
	check(absf(state.linear_velocity.z + 0.6 * top) < 1.0 and absf(state.linear_velocity.x) < 0.01, "gear 2 holds persistent 60% cruise with no key input")
	command.gear = 0
	state.advance(command, 0.2)
	check(state.linear_velocity.length() > 0.3 * top, "dropping to H decelerates gradually (inertia)")
	state.advance(command, 20.0)
	check(state.linear_velocity.length() < 0.5, "H settles to rest")
	command.gear = -1
	state.advance(command, 30.0)
	check(absf(state.linear_velocity.z - 0.2 * top) < 1.0, "R holds 20% reverse")
	command.gear = 3
	state.advance(command, 0.5)
	check(state.linear_velocity.z > 0.0, "high-speed gear change brakes before reversing direction")
	# --- brake
	state.reset(Vector3.ZERO)
	state.linear_velocity = Vector3(0, 0, -0.6 * top)
	command.gear = 2
	command.brake = true
	state.advance(command, 12.0)
	check(state.linear_velocity.length() < 0.5 and state.linear_velocity.z <= 0.0, "braking stops without reversing")
	command.brake = false
	# --- turning keeps momentum
	state.reset(Vector3.ZERO)
	state.attitude = Basis(Vector3.UP, PI * 0.5)
	state.cruise_heading = Basis.IDENTITY
	state.linear_velocity = Vector3(0, 0, -0.6 * top)
	state.advance(command, 0.1)
	check(state.linear_velocity.z < -0.5 * top and state.linear_velocity.x < 0.0, "turning keeps world momentum then bends toward new heading")
	# --- directional targets: lateral 40%, world vertical 30%
	for axis in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		state.reset(Vector3.ZERO)
		command.gear = 0
		command.translation = axis
		state.advance(command, 20.0)
		check(state.linear_velocity.distance_to(axis * 0.4 * top) < 1.0, "lateral thrust " + str(axis))
	command.translation = Vector3.ZERO
	for v in [1.0, -1.0]:
		state.reset(Vector3.ZERO)
		state.attitude = Basis(Vector3.RIGHT, 1.0) # pitched body must not tilt Q/E
		state.cruise_heading = state.attitude
		command.vertical = v
		state.advance(command, 20.0)
		check(state.linear_velocity.distance_to(Vector3(0, v * 0.3 * top, 0)) < 1.0, "world vertical " + str(v))
	command.vertical = 0.0
	# --- budget / over-G / jerk
	var hud_limit: float = load("res://scripts/ui/hud.gd").OVER_G_THRESHOLD * 9.81 * load("res://scripts/data/suit_profile.gd").SPEED_REAL_MULT
	var peak: float = 0.0
	for g in state.config.gear_acceleration.size(): peak = maxf(peak, state.config.gear_acceleration[g] * state.config.boost_multiplier)
	check(maxf(peak, state.config.brake_acceleration) < hud_limit, "max boosted thrust and brake stay under HUD over-G (display units)")
	var shared = Dynamics.new()
	command.gear = 3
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
	check(peak_seen <= state.config.gear_acceleration[4] * state.config.boost_multiplier + 0.01, "all axes together never exceed one thrust budget")
	check(peak_jerk <= state.config.jerk * 1.01, "thrust change respects jerk limit")
	command.translation = Vector3.ZERO
	command.vertical = 0.0
	var braked = Dynamics.new()
	var worst := 0.0
	for gear in range(-1, 4):
		for boost_on in [false, true]:
			braked.reset(Vector3.ZERO)
			braked.linear_velocity = Vector3(0, 0, -top)
			command.gear = gear
			command.boost = boost_on
			command.brake = true
			for i in 300:
				braked.advance(command, 0.01)
				worst = maxf(worst, braked.acceleration_world.length())
	command.brake = false
	command.boost = false
	check(worst < hud_limit, "any gear + boost + brake stays under over-G threshold")
	var plain = Dynamics.new()
	var boosted = Dynamics.new()
	var t_plain := -1.0
	var t_boost := -1.0
	command.gear = 2
	for i in 3000:
		command.boost = false
		plain.advance(command, 0.01)
		command.boost = true
		boosted.advance(command, 0.01)
		if t_plain < 0.0 and plain.linear_velocity.length() > 0.59 * top: t_plain = i
		if t_boost < 0.0 and boosted.linear_velocity.length() > 0.59 * top: t_boost = i
	command.boost = false
	check(absf(boosted.linear_velocity.length() - plain.linear_velocity.length()) < 1.0, "boost keeps same steady speed")
	check(t_boost >= 0.0 and t_boost < t_plain, "boost reaches steady speed sooner")
	var frozen = Dynamics.new()
	command.heading_follows_body = false
	frozen.attitude = Basis(Vector3.UP, PI * 0.5)
	frozen.advance(command, 30.0)
	check(frozen.linear_velocity.z < -0.59 * top and absf(frozen.linear_velocity.x) < 1.0, "frozen cruise heading ignores body attitude")
	command.heading_follows_body = true
	# --- attitude: rate input and mouse target controller
	command.gear = 0
	command.rotation = Vector3(0, 1, 0)
	state.reset(Vector3.ZERO)
	state.advance(command, 1.0)
	check(state.angular_velocity.y > 1.0 and absf(state.attitude.determinant() - 1.0) < 0.001, "torque drives orthonormal attitude")
	check(state.linear_velocity.is_zero_approx(), "rotation does not invent translation")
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
	for i in 6: adapter._shift_gear(1)
	check(adapter.gear == 3, "gear clamps at 3")
	for i in 6: adapter._shift_gear(-1)
	check(adapter.gear == -1, "gear clamps at R")
	adapter.gear = 3
	key(adapter, KEY_CTRL, true)
	adapter.sample(5, 0.1, 1.4)
	key(adapter, KEY_CTRL, false)
	check(adapter.gear == 0, "Ctrl tap selects H")
	adapter.gear = 3
	key(adapter, KEY_CTRL, true)
	var held_command = null
	for i in 5: held_command = adapter.sample(6 + i, 0.1, 1.4)
	key(adapter, KEY_CTRL, false)
	check(held_command.brake and adapter.gear == 3, "Ctrl hold brakes without changing gear")
	adapter.bindings["up"] = [KEY_U]
	key(adapter, KEY_U, true)
	check(adapter.sample(20, 0.016, 1.4).vertical == 1.0, "rebinding an action takes effect")
	adapter.clear()
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(10, -10)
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
	print("FLIGHT_UNIT_RESULT ", passed, " PASS / ", failed, " FAIL")
	quit(0 if failed == 0 else 1)
