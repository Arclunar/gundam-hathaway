extends RefCounted
const Command = preload("res://scripts/simulation/control_command.gd")
const GEAR_MIN := -1 # R
const GEAR_MAX := 3
const CTRL_TAP_SECONDS := 0.3
## Central action -> physical keycodes. Single customization point for Simulation keys.
## shortcut: not yet wired to the global InputSetup/settings UI; connect when Simulation leaves the testbed.
var bindings := {
	"forward": [KEY_W], "back": [KEY_S], "left": [KEY_A], "right": [KEY_D],
	"up": [KEY_E], "down": [KEY_Q], "roll_modifier": [KEY_SPACE],
	"pitch_up": [KEY_UP], "pitch_down": [KEY_DOWN], "yaw_left": [KEY_LEFT], "yaw_right": [KEY_RIGHT],
	"boost": [KEY_SHIFT], "brake": [KEY_X], "hold_ctrl": [KEY_CTRL],
	"gear_up": [KEY_BRACKETRIGHT], "gear_down": [KEY_BRACKETLEFT],
	"reload": [KEY_R], "toggle_fire_control": [KEY_C], "toggle_mouse_flight": [KEY_F4], "cycle_aim_mode": [KEY_F5],
}
var held := {}
var mouse_delta := Vector2.ZERO
var gear := 0 # H
var mouse_flight := true
var mouse_sensitivity := 0.004
var primary := false
var primary_edge := false
var primary_release := false
var reload_edge := false
var head_look := false
var fps_aim := false
var automatic_fire_control := true
var aim_delta := Vector2.ZERO
var aim_mode := 0 # AimController.Mode. shortcut: session-only (F5); persist in the settings page at S6
var side_held := false # RMB + side button = forced independent aim (side buttons unused elsewhere)
var _ctrl_time := 0.0

func clear() -> void:
	held.clear()
	mouse_delta = Vector2.ZERO
	primary = false
	primary_edge = false
	primary_release = false
	reload_edge = false
	head_look = false
	fps_aim = false
	side_held = false
	aim_delta = Vector2.ZERO
	_ctrl_time = 0.0

func is_down(action: String) -> bool:
	for key in bindings.get(action, []):
		if held.get(key, false): return true
	return false

func _action_of(keycode: int) -> String:
	for action in bindings:
		if keycode in bindings[action]: return action
	return ""

func _shift_gear(step: int) -> void:
	gear = clampi(gear + step, GEAR_MIN, GEAR_MAX)

func feed(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.echo: return
		var action := _action_of(event.physical_keycode)
		var was_ctrl := is_down("hold_ctrl")
		held[event.physical_keycode] = event.pressed
		if was_ctrl and not is_down("hold_ctrl"):
			if _ctrl_time < CTRL_TAP_SECONDS: gear = 0 # tap = H; hold = emergency brake only
			_ctrl_time = 0.0
		if event.pressed:
			match action:
				"gear_up": _shift_gear(1)
				"gear_down": _shift_gear(-1)
				"toggle_mouse_flight":
					mouse_flight = not mouse_flight
					mouse_delta = Vector2.ZERO
				"cycle_aim_mode": aim_mode = (aim_mode + 1) % 3
				"reload": reload_edge = true
				"toggle_fire_control": automatic_fire_control = not automatic_fire_control
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_MIDDLE:
				head_look = event.pressed
				mouse_delta = Vector2.ZERO
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed: _shift_gear(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: _shift_gear(-1)
			MOUSE_BUTTON_LEFT:
				primary_edge = primary_edge or (event.pressed and not primary)
				primary_release = primary_release or (not event.pressed and primary)
				primary = event.pressed
			MOUSE_BUTTON_RIGHT:
				fps_aim = event.pressed
				mouse_delta = Vector2.ZERO # no leftover flight motion across the ADS boundary
				aim_delta = Vector2.ZERO
			MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2:
				side_held = event.pressed
	elif event is InputEventMouseMotion and mouse_flight and not head_look:
		if fps_aim:
			aim_delta += Vector2(-event.relative.x, -event.relative.y) * mouse_sensitivity
		else: mouse_delta += event.relative

func axis(positive: String, negative: String) -> float:
	return float(is_down(positive)) - float(is_down(negative))

## Priority: disabled/menu (caller clears) > head look > ADS > driving.
func sample(tick_id: int, delta: float, _maximum_rate: float):
	var command = Command.new()
	command.tick_id = tick_id
	var rolling := is_down("roll_modifier")
	var strafe := 0.0 if rolling else axis("right", "left") # A/D roll while J is held
	command.translation = Vector3(strafe, 0.0, axis("back", "forward")).limit_length(1.0)
	command.vertical = axis("up", "down")
	command.rotation = Vector3(axis("pitch_down", "pitch_up"), axis("yaw_left", "yaw_right"), axis("left", "right") if rolling else 0.0)
	if mouse_flight and not head_look:
		command.turn_request = Vector2(-mouse_delta.x, -mouse_delta.y) * mouse_sensitivity
	if is_down("hold_ctrl"): _ctrl_time += delta
	command.gear = gear
	command.boost = is_down("boost")
	command.brake = is_down("brake") or (is_down("hold_ctrl") and _ctrl_time >= CTRL_TAP_SECONDS)
	command.primary_pressed = primary_edge
	command.primary_held = primary
	command.primary_released = primary_release
	command.reload_requested = reload_edge
	command.head_look = head_look
	command.fps_aim = fps_aim
	command.automatic_fire_control = automatic_fire_control
	command.aim_delta = aim_delta
	command.force_independent = fps_aim and side_held
	command.aim_mode = aim_mode
	aim_delta = Vector2.ZERO
	mouse_delta = Vector2.ZERO
	primary_edge = false
	primary_release = false
	reload_edge = false
	return command
