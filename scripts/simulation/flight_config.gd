extends Resource
## Provisional gameplay tuning, not measured Xi mass/thrust.
## V2: direction keys apply thrust along their composite direction; one budget for all axes (m/s^2).
## HUD over-G is shown in display units (real / SuitProfile.SPEED_REAL_MULT), so boosted peak must stay
## under OVER_G_THRESHOLD*9.81*SPEED_REAL_MULT (tested).
@export var thrust_acceleration := 150.0
@export var top_speed := 1500.0 # m/s; the player bridge overwrites it from SuitProfile
@export var jerk := 600.0 # m/s^3, limit on thrust-acceleration change
@export var attitude_gain := 4.0 # 1/s, attitude error -> desired body rate
@export var max_attitude_error := 1.2 # rad, bounds how far the mouse target can run ahead of the body
@export var boost_multiplier := 1.75
@export var brake_acceleration := 200.0 # m/s², active opposite-velocity thrust
## Air drag (1/s, linear): no keys = natural slowdown (time constant ~5.8 s). Terminal speed =
## thrust/drag, so boosted terminal = top_speed; cruise form divides drag by lerp(1, 1.5, morph).
@export var linear_drag := 262.5 / 1500.0
@export var angular_acceleration := 3.0 # rad/s²
@export var max_angular_rate := 1.4 # rad/s, input target rather than hard velocity cap
@export var angular_damping := 4.0 # 1/s; rate servo response
@export var mouse_sensitivity := 0.004 # radians per pixel
@export var max_substep := 1.0 / 120.0 # seconds
@export var heading_restore := 0.3 # s, Cruise Heading blends back to the body after aiming ends
