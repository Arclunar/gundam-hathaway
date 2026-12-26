extends RefCounted
const Command = preload("res://scripts/simulation/control_command.gd")
## Central action -> physical keycodes. Single customization point for Simulation keys.
## shortcut: not yet wired to the global InputSetup/settings UI; connect when Simulation leaves the testbed.
var bindings := {
	"forward": [KEY_W], "back": [KEY_S], "left": [KEY_A], "right": [KEY_D],
	"up": [KEY_E], "down": [KEY_Q], "roll_modifier": [KEY_SPACE],
	"pitch_up": [KEY_UP], "pitch_down": [KEY_DOWN], "yaw_left": [KEY_LEFT], "yaw_right": [KEY_RIGHT],
	"boost": [KEY_SHIFT], "brake": [], "hold_ctrl": [KEY_CTRL], "flare": [KEY_X], "intercept": [KEY_4], "flak": [KEY_2], "threat_mode": [KEY_1], # 12-10 user: X = flares (Ctrl still brakes); 12-18 user: 1 = intercept aim mode, 2 = flak
	"cruise_toggle": [KEY_Z], "toggle_magnifier": [KEY_V], "rear_view": [KEY_J],
	"vulcan": [], "saber": [KEY_3], # 12-18: 2 is flak now; the vulcan is on the front side button
	"missile": [KEY_F], "funnel_missile": [KEY_G], "cycle_target": [KEY_TAB],
	"reload": [KEY_R], "toggle_fire_control": [KEY_C], "toggle_mouse_flight": [KEY_F4], "cycle_aim_mode": [KEY_F5], "toggle_spread_debug": [KEY_F3], "toggle_cockpit_body": [KEY_F2], "toggle_cockpit_console": [KEY_F11],
}
var held := {}
var pad # VR controllers (vr_hands.gd): add their part to every command; null without them
var mouse_delta := Vector2.ZERO
var cruise := false # Z toggles; D2: no other input leaves cruise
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
var side_held := false # front side button (XBUTTON2) held = vulcan (12-11 user; was forced independent aim)
var shield_held := false # back side button (XBUTTON1) held = shield up
var saber_edge := false
var wheel_steps := 0 # D7 rifle mode
var magnifier_enabled := false # V, independent of lock changes and temporary loss of focus
var cockpit_console_visible := false # G1 F11: in-cabin console screens in the single-screen cockpit (default hidden)
var cockpit_show_body := false # D9 F2: show the own hull in the cockpit view (default hidden)
var spread_debug := false # D5 debug circle, F3 (default hidden)
var cycle_target_edge := false
var missile_salvo_edge := false # F tap: full salvo
var funnel_edge := false # H tap
var flare_edge := false # X tap
var intercept_edge := false # 4 tap
var flak_edge := false # 2 tap (12-18 user, was 1)
var threat_mode_edge := false # 1 tap (12-18 user)
var missile_single_edge := false # Space + F tap: one missile
var _missile_hold := 0.0 # Space + F held: stream after MISSILE_STREAM_DELAY
const MISSILE_STREAM_DELAY := 0.25
## Single motion events larger than this are OS cursor warps (seen: -480,-222 px on window start).
## shortcut: size threshold; sturdier is dropping the first motion event after focus-in or capture. Switch if fast flicks get swallowed.
const MAX_MOTION_EVENT_PX := 250.0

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
	shield_held = false
	cycle_target_edge = false
	missile_salvo_edge = false
	missile_single_edge = false
	funnel_edge = false
	flare_edge = false
	intercept_edge = false
	flak_edge = false
	threat_mode_edge = false
	saber_edge = false
	wheel_steps = 0
	_missile_hold = 0.0
	aim_delta = Vector2.ZERO
	if pad != null: pad.clear()

func is_down(action: String) -> bool:
	for key in bindings.get(action, []):
		if held.get(key, false): return true
	return false

func _action_of(keycode: int) -> String:
	for action in bindings:
		if keycode in bindings[action]: return action
	return ""

func feed(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.echo: return
		var action := _action_of(event.physical_keycode)
		held[event.physical_keycode] = event.pressed
		if event.pressed:
			match action:
				"cruise_toggle": cruise = not cruise
				"saber": saber_edge = true
				"toggle_magnifier": magnifier_enabled = not magnifier_enabled
				"toggle_spread_debug": spread_debug = not spread_debug
				"toggle_cockpit_body": cockpit_show_body = not cockpit_show_body
				"toggle_cockpit_console": cockpit_console_visible = not cockpit_console_visible
				"cycle_target": cycle_target_edge = true
				"funnel_missile": funnel_edge = true
				"flare": flare_edge = true
				"intercept": intercept_edge = true
				"flak": flak_edge = true
				"threat_mode": threat_mode_edge = true
				"missile":
					if is_down("roll_modifier"): missile_single_edge = true
					else: missile_salvo_edge = true
					_missile_hold = 0.0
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
				aim_delta = Vector2.ZERO
			MOUSE_BUTTON_LEFT:
				primary_edge = primary_edge or (event.pressed and not primary)
				primary_release = primary_release or (not event.pressed and primary)
				primary = event.pressed
			MOUSE_BUTTON_RIGHT:
				fps_aim = event.pressed
				mouse_delta = Vector2.ZERO # no leftover flight motion across the ADS boundary
				aim_delta = Vector2.ZERO
			MOUSE_BUTTON_XBUTTON2:
				side_held = event.pressed
			MOUSE_BUTTON_XBUTTON1:
				shield_held = event.pressed
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: wheel_steps += 1
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed: wheel_steps -= 1
	elif event is InputEventMouseMotion and not fps_aim and event.screen_relative.length() > MAX_MOTION_EVENT_PX:
		pass # cursor warp (window open / capture / focus), not a hand movement: would yank the hull ~110 deg
	elif event is InputEventMouseMotion and mouse_flight and not head_look:
		if fps_aim:
			aim_delta += Vector2(-event.screen_relative.x, -event.screen_relative.y) * mouse_sensitivity
		else: mouse_delta += event.screen_relative

func axis(positive: String, negative: String) -> float:
	return float(is_down(positive)) - float(is_down(negative))

## Free look consumes only mouse motion. Buttons and flight axes stay live.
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
	command.cruise = cruise
	command.vulcan_held = side_held
	command.defend_held = is_down("vulcan")
	command.saber_pressed = saber_edge
	command.rifle_mode_step = wheel_steps
	wheel_steps = 0
	saber_edge = false
	command.cycle_target = cycle_target_edge
	command.missile_salvo = missile_salvo_edge
	command.missile_single = missile_single_edge
	if is_down("missile") and is_down("roll_modifier"): _missile_hold += delta
	else: _missile_hold = 0.0
	command.missile_stream = _missile_hold >= MISSILE_STREAM_DELAY
	command.funnel_pressed = funnel_edge
	command.flare_pressed = flare_edge
	flare_edge = false
	command.intercept_pressed = intercept_edge
	command.intercept_held = is_down("intercept")
	intercept_edge = false
	command.flak_pressed = flak_edge
	flak_edge = false
	command.threat_mode_pressed = threat_mode_edge
	threat_mode_edge = false
	command.funnel_held = is_down("funnel_missile")
	funnel_edge = false
	command.shield_held = shield_held
	cycle_target_edge = false
	missile_salvo_edge = false
	missile_single_edge = false
	command.boost = is_down("boost")
	command.brake = is_down("brake") or is_down("hold_ctrl")
	command.primary_pressed = primary_edge
	command.primary_held = primary
	command.primary_released = primary_release
	command.reload_requested = reload_edge
	command.head_look = head_look
	command.fps_aim = fps_aim
	command.automatic_fire_control = automatic_fire_control
	command.aim_delta = aim_delta
	command.aim_mode = aim_mode
	aim_delta = Vector2.ZERO
	mouse_delta = Vector2.ZERO
	primary_edge = false
	primary_release = false
	reload_edge = false
	if pad != null: pad.fill(command, self)
	return command
