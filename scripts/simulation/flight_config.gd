extends Resource
## Provisional gameplay tuning, not measured Xi mass/thrust.
## V2: direction keys apply thrust along their composite direction; one budget for all axes (m/s^2).
## HUD over-G is shown in display units (real / SuitProfile.SPEED_REAL_MULT), so boosted peak must stay
## under OVER_G_THRESHOLD*9.81*SPEED_REAL_MULT (tested).
## Original baseline before 2026-12-08 speed adjustment (kept for reference/revert):
##   thrust_acceleration = 150.0, brake_acceleration = 200.0, jerk = 600.0,
##   linear_drag = 262.5 / 1500.0 (0.175/s) -> normal 857 m/s (HUD 1286 KM/H),
##   Shift 1500 m/s (HUD 2250 KM/H), cruise+Shift 2250 m/s (HUD 3375 KM/H).
## Current tuning (2026-12-08, 3x of the 200 KM/H tuning; enemies unchanged):
##   normal terminal ~400.0 m/s (HUD ~600 KM/H),
##   Shift ~700.0 m/s (HUD ~1050 KM/H), cruise normal ~600 m/s (HUD ~900 KM/H),
##   cruise+Shift ~1050 m/s (HUD ~1575 KM/H).
@export var thrust_acceleration := 70.0
@export var top_speed := 700.0 # m/s; the player bridge overwrites it from SuitProfile
@export var jerk := 360.0 # m/s^3, limit on thrust-acceleration change
@export var attitude_gain := 4.0 # 1/s, attitude error -> desired body rate
@export var max_attitude_error := 1.2 # rad, bounds how far the mouse target can run ahead of the body
@export var boost_multiplier := 1.75
@export var brake_acceleration := 135.0 # m/s², active opposite-velocity thrust
## Air drag (1/s, linear): under thrust, terminal speed = thrust/drag; when coasting (no directional
## thrust), drag is scaled by coast_drag_scale (~18 s time constant) for smoother inertia gliding.
@export var linear_drag := 262.5 / 1500.0
@export var coast_drag_scale := 0.32
## Simulation units, independent of HUD speed scaling.
@export var gravity := 9.81
@export var hover_blend_speed := 15.0
@export var turn_drag := 0.045 # additional drag /s at high speed and high lateral load
@export var angular_acceleration := 3.6 # rad/s² (12-19 user: 3.0 -> 3.6, a bit snappier)
@export var max_angular_rate := 1.4 # rad/s, input target rather than hard velocity cap
@export var angular_damping := 4.0 # 1/s; rate servo response
@export var mouse_sensitivity := 0.004 # radians per pixel
@export var max_substep := 1.0 / 120.0 # seconds
@export var heading_restore := 0.3 # s, Cruise Heading blends back to the body after aiming ends
