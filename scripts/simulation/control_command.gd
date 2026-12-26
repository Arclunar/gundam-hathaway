extends RefCounted
## One physics-tick intent. Body axes: +X right, +Y up, -Z forward.
var tick_id := 0
var pilot_track := 0 # observed track ID, also recorded for replays
var pilot_deck := false
var translation := Vector3.ZERO # body-local: x right, z back; y unused
## World-vertical intent (+1 up), independent of body attitude.
var vertical := 0.0
## Accumulated mouse request this tick (x yaw-left rad, y pitch-up rad); consumed by the attitude controller.
var turn_request := Vector2.ZERO
## Body angular axes: +X pitch up, +Y yaw left, +Z roll left.
var rotation := Vector3.ZERO
## Speed-limit scale (cruise form: lerp(1, 1.5, morph)); applied by dividing air drag.
var speed_scale := 1.0
var accel_scale := 1.0 # 12-10 user: cruise x2 thrust acceleration (same top speed)
var turn_scale := 1.0 # 12-10 user: cruise x1.5 body rate
var cruise := false # Z toggle request
var boost := false
var brake := false
var brake_as_reverse := 0.0 # 12-11 user: cruise Ctrl brake = full reverse key (0 normal .. 1 cruise)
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
var hand_aim := false # VR: the right hand points the gun, the left one keeps steering the hull
var force_independent := false # RMB + side button
var aim_mode := 0 # AimController.Mode
## False freezes Cruise Heading (thrust reference) while the body turns, e.g. for aim assist.
var heading_follows_body := true
# D4: LMB (primary_*) is always the beam rifle; no weapon switching.
var vulcan_held := false # manual side button; legacy recordings
var defend_held := false # unbound since 12-18 (key 2 = flak; intercept aim mode replaces it)
var saber_pressed := false # key 3 edge; presses inside the combo window chain the next stage
var cycle_target := false # Tab edge
var missile_salvo := false # F tap edge (R6: 12-missile full salvo)
var missile_single := false # Space+F tap edge (1 missile)
var missile_stream := false # Space+F held: one at a time
var flare_pressed := false # X edge (12-10 user)
var intercept_pressed := false # 4 edge (12-10 user)
var intercept_held := false
var flak_pressed := false # 2 edge (12-18 user; was 1)
var threat_mode_pressed := false # 1 edge (12-18 user): toggle intercept aim mode
var funnel_pressed := false # H edge (R6: rear-skirt funnel missiles, one per side)
var funnel_held := false # H held: pairs every 0.12 s
var shield_held := false
var rifle_mode_step := 0 # D7: mouse wheel steps this tick (+1 down / -1 up)
