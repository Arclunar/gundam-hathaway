extends RefCounted
## One physics-tick intent. Body axes: +X right, +Y up, -Z forward.
var tick_id := 0
var translation := Vector3.ZERO # body-local: x right, z back; y unused
## World-vertical intent (+1 up), independent of body attitude.
var vertical := 0.0
## Accumulated mouse request this tick (x yaw-left rad, y pitch-up rad); consumed by the attitude controller.
var turn_request := Vector2.ZERO
## Body angular axes: +X pitch up, +Y yaw left, +Z roll left.
var rotation := Vector3.ZERO
var gear := 0 # -1 R, 0 H, 1..3
var boost := false
var brake := false
var primary_pressed := false
var primary_held := false
var primary_released := false
var reload_requested := false
var aim_ray_origin := Vector3.ZERO
var aim_ray_direction := Vector3.FORWARD
var head_look := false
var fps_aim := false
var automatic_fire_control := true
## Accumulated ADS mouse request this tick (x yaw-left rad, y pitch-up rad), world-frame aim.
var aim_delta := Vector2.ZERO
var force_independent := false # RMB + side button
var aim_mode := 0 # AimController.Mode
## False freezes Cruise Heading (thrust reference) while the body turns, e.g. for aim assist.
var heading_follows_body := true
