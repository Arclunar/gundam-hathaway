extends SceneTree
const Aim = preload("res://scripts/simulation/aim_controller.gd")
const Dynamics = preload("res://scripts/simulation/flight_dynamics.gd")
const Command = preload("res://scripts/simulation/control_command.gd")
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("AIM_UNIT ", "PASS " if ok else "FAIL ", message)

func at_degrees(aim, h: float, v := 0.0) -> void:
	aim.begin(Aim.direction_of(deg_to_rad(h), deg_to_rad(v)))

func _initialize() -> void:
	var body := Basis.IDENTITY
	var aim = Aim.new()
	at_degrees(aim, 10.0, 5.0)
	var turn: Vector2 = aim.update(Vector2.ZERO, body, 0.016, false)
	check(turn == Vector2.ZERO and aim.zone == Aim.Zone.INDEPENDENT, "small angle: body stays, zone independent")
	at_degrees(aim, 40.0)
	turn = aim.update(Vector2.ZERO, body, 0.016, false)
	check(aim.zone == Aim.Zone.FOLLOW and turn.x > 0.0 and turn.y == 0.0, "medium angle: progressive follow, yaw-left request")
	var medium := turn.x
	at_degrees(aim, 55.0)
	check(aim.update(Vector2.ZERO, body, 0.016, false).x > medium, "bigger error turns faster")
	at_degrees(aim, 90.0)
	var large: float = aim.update(Vector2.ZERO, body, 0.016, false).x
	check(aim.zone == Aim.Zone.LARGE and large > medium, "large angle: LARGE zone, faster assist")
	at_degrees(aim, -90.0)
	check(aim.update(Vector2.ZERO, body, 0.016, false).x < 0.0, "aim to the right turns the body right")
	at_degrees(aim, 0.0, 40.0)
	var pitch_turn: Vector2 = aim.update(Vector2.ZERO, body, 0.016, false)
	check(pitch_turn.y > 0.0 and pitch_turn.x == 0.0, "vertical error uses the pitch axis independently")
	at_degrees(aim, 90.0)
	aim.mode = Aim.Mode.INDEPENDENT
	check(aim.update(Vector2.ZERO, body, 0.016, false).length() == 0.0, "Independent mode never turns the body")
	aim.mode = Aim.Mode.HYBRID
	check(aim.update(Vector2.ZERO, body, 0.016, true).length() == 0.0 and aim.forced_independent, "RMB+side button forces independent")
	aim.mode = Aim.Mode.FULL_FOLLOW
	at_degrees(aim, 8.0)
	check(aim.update(Vector2.ZERO, body, 0.016, false).x > 0.0, "Full Follow assists even for small angles")
	aim.mode = Aim.Mode.HYBRID
	# hysteresis
	at_degrees(aim, 30.0)
	aim.update(Vector2.ZERO, body, 0.016, false)
	check(aim.zone == Aim.Zone.FOLLOW, "enter follow above 25 degrees")
	at_degrees(aim, 22.0)
	aim.zone = Aim.Zone.FOLLOW
	aim.update(Vector2.ZERO, body, 0.016, false)
	check(aim.zone == Aim.Zone.FOLLOW, "stays following inside the hysteresis band")
	at_degrees(aim, 18.0)
	aim.update(Vector2.ZERO, body, 0.016, false)
	check(aim.zone == Aim.Zone.INDEPENDENT, "leaves follow below 20 degrees")
	# +-180 continuity
	for sign in [1.0, -1.0]:
		at_degrees(aim, 179.0 * sign)
		var behind: Vector2 = aim.update(Vector2.ZERO, body, 0.016, false)
		check(is_finite(behind.x) and signf(behind.x) == sign and aim.zone == Aim.Zone.LARGE, "aim behind (%d) picks a consistent turn direction" % int(sign))
	aim.update(Vector2(deg_to_rad(5.0), 0.0), body, 0.016, false) # cross the +-180 seam
	check(absf(aim.yaw) <= PI + 0.0001 and aim.direction.is_finite(), "yaw wraps across the seam")
	# camera basis never degenerates, including straight up/down/back
	for v in [Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3(0.001, 1, 0)]:
		var basis: Basis = Aim.safe_basis(v, Vector3.UP, Vector3.BACK)
		check(absf(basis.determinant() - 1.0) < 0.001 and (-basis.z).dot(v.normalized()) > 0.999, "camera basis valid for aim " + str(v))
	# closed loop: aim 100 degrees left at speed; crosshair fixed, velocity unchanged, body catches up
	var dynamics = Dynamics.new()
	dynamics.reset(Vector3.ZERO)
	dynamics.linear_velocity = Vector3(0, 0, -0.6 * dynamics.config.top_speed)
	var command = Command.new()
	var loop = Aim.new()
	loop.begin(Vector3.FORWARD)
	loop.update(Vector2(deg_to_rad(100.0), 0.0), dynamics.attitude, 0.0, false)
	var wanted: Vector3 = loop.direction
	var velocity_before: Vector3 = dynamics.linear_velocity
	var worst_crosshair := 0.0
	var peak_rate := 0.0
	for i in 600:
		command.turn_request = loop.update(Vector2.ZERO, dynamics.attitude, 0.01, false)
		command.heading_follows_body = false
		dynamics.advance(command, 0.01)
		worst_crosshair = maxf(worst_crosshair, loop.direction.angle_to(wanted))
		peak_rate = maxf(peak_rate, dynamics.angular_velocity.length())
	check(worst_crosshair < 0.0001, "body assist never moves the crosshair")
	check(absf(loop.h_error) < deg_to_rad(21.0), "body turns until the aim is back inside the comfort range")
	check(dynamics.linear_velocity.angle_to(velocity_before) < 0.01 and dynamics.linear_velocity.length() > 0.2 * dynamics.config.top_speed, "assist does not rotate the velocity vector")
	check(peak_rate <= dynamics.config.max_angular_rate + 0.01, "assist stays inside the angular-rate limit")
	# releasing aim: cruise heading blends back, no snap
	command.turn_request = Vector2.ZERO
	command.heading_follows_body = true
	var before: Basis = dynamics.cruise_heading
	dynamics.advance(command, 0.01)
	check(before.get_rotation_quaternion().angle_to(dynamics.cruise_heading.get_rotation_quaternion()) < 0.5 * before.get_rotation_quaternion().angle_to(dynamics.attitude.get_rotation_quaternion()), "cruise heading restores smoothly after aiming")
	# adapter: ADS routing, side button, mode cycling
	var adapter = load("res://scripts/simulation/flight_input_adapter.gd").new()
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_XBUTTON2
	adapter.feed(click)
	check(adapter.sample(1, 0.016, 1.4).vulcan_held, "12-11: front side button held fires the vulcan")
	click.button_index = MOUSE_BUTTON_RIGHT
	adapter.feed(click)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(10, -10)
	motion.screen_relative = motion.relative
	adapter.feed(motion)
	var ads = adapter.sample(2, 0.016, 1.4)
	check(not ads.force_independent and ads.turn_request == Vector2.ZERO and ads.aim_delta.x < 0.0 and ads.aim_delta.y > 0.0, "RMB: mouse feeds aim, not the flight target; side button no longer forces independent")
	var cycle := InputEventKey.new()
	cycle.physical_keycode = KEY_F5
	cycle.pressed = true
	adapter.feed(cycle)
	check(adapter.sample(3, 0.016, 1.4).aim_mode == 1, "F5 cycles aim mode")
	# F10: mouse right/up move the aim right/up ON SCREEN for any hull roll (ADS camera rolls with the hull).
	# Adapter convention: mouse right -> aim_delta.x < 0, mouse up -> aim_delta.y > 0.
	for roll in [0.0, 90.0, 180.0]:
		var rolled := Basis(Vector3.FORWARD, deg_to_rad(roll))
		var f10 = Aim.new()
		f10.mode = Aim.Mode.INDEPENDENT
		f10.begin(-rolled.z)
		var cam: Basis = Aim.safe_basis(f10.direction, rolled.y, rolled.z)
		f10.update(Vector2(-0.1, 0.0), rolled, 0.016, false)
		var right_ok: bool = f10.direction.dot(cam.x) > 0.09 and absf(f10.direction.dot(cam.y)) < 0.001
		f10.begin(-rolled.z)
		f10.update(Vector2(0.0, 0.1), rolled, 0.016, false)
		var up_ok: bool = f10.direction.dot(cam.y) > 0.09 and absf(f10.direction.dot(cam.x)) < 0.001
		check(right_ok and up_ok, "F10 roll %d: mouse right -> screen right, mouse up -> screen up" % int(roll))
	# F10: elevation limit is relative to the body up (inverted hull can aim toward its own top).
	var inv := Basis(Vector3.FORWARD, PI)
	var lim = Aim.new()
	lim.mode = Aim.Mode.INDEPENDENT
	lim.begin(-inv.z)
	for i in 30: lim.update(Vector2(0.0, 0.1), inv, 0.016, false)
	var elev := asin(clampf(lim.direction.dot(inv.y), -1.0, 1.0))
	check(absf(elev - Aim.MAX_PITCH) < 0.001 and lim.direction.y < -0.99, "F10: inverted hull pitches up to 85 deg toward its own top (world down)")
	# Upright: same as before (yaw about world up, pitch adds directly).
	var up_aim = Aim.new()
	up_aim.mode = Aim.Mode.INDEPENDENT
	up_aim.begin(Aim.direction_of(0.3, 0.2))
	up_aim.update(Vector2(0.25, -0.1), Basis.IDENTITY, 0.016, false)
	check(up_aim.direction.distance_to(Aim.direction_of(0.55, 0.1)) < 0.0001, "F10: upright hull unchanged (yaw/pitch add like before)")
	print("AIM_UNIT_RESULT ", passed, " PASS / ", failed, " FAIL")
	quit(0 if failed == 0 else 1)
