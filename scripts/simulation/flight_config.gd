extends Resource
## Provisional gameplay tuning, not measured Xi mass/thrust.
## Gear index = gear + 1 for gears R,H,1,2,3 (-1..3). Thrust budget per gear in game units (m/s^2).
## HUD over-G is shown in display units (real / SuitProfile.SPEED_REAL_MULT), so boosted peak must stay
## under OVER_G_THRESHOLD*9.81*SPEED_REAL_MULT (tested).
@export var gear_acceleration := PackedFloat32Array([150.0, 150.0, 150.0, 150.0, 150.0])
## Persistent forward target as a fraction of the suit's top speed (SuitProfile.player_top_speed()); H = hold/stop.
@export var cruise_ratio := PackedFloat32Array([-0.2, 0.0, 0.25, 0.6, 1.0])
@export var lateral_ratio := 0.4 # A/D and W/S temporary target offset
@export var vertical_ratio := 0.3 # Q/E world vertical target
@export var top_speed := 1500.0 # m/s; the player bridge overwrites it from SuitProfile
@export var jerk := 600.0 # m/s^3, limit on thrust-acceleration change
@export var velocity_response := 0.5 # s, time constant toward target velocity
@export var attitude_gain := 4.0 # 1/s, attitude error -> desired body rate
@export var max_attitude_error := 1.2 # rad, bounds how far the mouse target can run ahead of the body
@export var boost_multiplier := 1.75
@export var brake_acceleration := 200.0 # m/s², active opposite-velocity thrust
@export var linear_drag := 0.0 # 1/s; zero preserves coasting momentum
@export var angular_acceleration := 3.0 # rad/s²
@export var max_angular_rate := 1.4 # rad/s, input target rather than hard velocity cap
@export var angular_damping := 4.0 # 1/s; rate servo response
@export var mouse_sensitivity := 0.004 # radians per pixel
@export var max_substep := 1.0 / 120.0 # seconds
@export var heading_restore := 0.3 # s, Cruise Heading blends back to the body after aiming ends
