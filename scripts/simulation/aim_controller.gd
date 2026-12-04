extends RefCounted
## Hybrid aim: the aim direction lives in the WORLD frame, so body turns never move the crosshair.
## Body assist only writes command.turn_request (the single attitude controller owns the body).
enum Mode { HYBRID, INDEPENDENT, FULL_FOLLOW }
enum Zone { INDEPENDENT, FOLLOW, LARGE }
const DEAD_H := deg_to_rad(25.0)
const DEAD_V := deg_to_rad(20.0)
const FOLLOW_H := deg_to_rad(60.0)
const FOLLOW_V := deg_to_rad(50.0)
const HYSTERESIS := deg_to_rad(5.0)
const MAX_YAW_RATE := deg_to_rad(90.0)
const MAX_PITCH_RATE := deg_to_rad(60.0)
const LARGE_BOOST := 1.5
const MIN_WEIGHT := 0.15 # finish the turn instead of asymptotically stalling at the threshold
const MAX_PITCH := deg_to_rad(85.0)
var mode := Mode.HYBRID
var zone := Zone.INDEPENDENT
var active := false
var yaw := 0.0 # world yaw about +Y, left positive
var pitch := 0.0
var direction := Vector3.FORWARD
var h_error := 0.0 # body frame, aim left of nose positive
var v_error := 0.0 # aim above nose positive
var forced_independent := false
var assisting := false # body is actually being asked to turn

static func direction_of(yaw_angle: float, pitch_angle: float) -> Vector3:
	return (Basis(Vector3.UP, yaw_angle) * Basis(Vector3.RIGHT, pitch_angle) * Vector3.FORWARD).normalized()

## Camera basis that never degenerates: prefers `up_hint`, falls back when nearly collinear.
static func safe_basis(forward: Vector3, up_hint: Vector3, fallback: Vector3) -> Basis:
	var f := forward.normalized()
	var up := up_hint
	if absf(f.dot(up)) > 0.97: up = fallback
	if absf(f.dot(up)) > 0.97: up = Vector3.RIGHT
	return Basis.looking_at(f, up)

func begin(view_direction: Vector3) -> void:
	var d := view_direction.normalized()
	pitch = asin(clampf(d.y, -1.0, 1.0))
	yaw = atan2(-d.x, -d.z)
	direction = direction_of(yaw, pitch)
	zone = Zone.INDEPENDENT
	active = true

func end() -> void:
	active = false
	assisting = false
	zone = Zone.INDEPENDENT

func _smooth(edge0: float, edge1: float, x: float) -> float:
	return smoothstep(edge0, edge1, x)

## Returns the body turn request (yaw-left, pitch-up radians) for this tick.
func update(aim_delta: Vector2, body: Basis, delta: float, force_independent: bool) -> Vector2:
	forced_independent = force_independent
	yaw = wrapf(yaw + aim_delta.x, -PI, PI)
	pitch = clampf(pitch + aim_delta.y, -MAX_PITCH, MAX_PITCH)
	direction = direction_of(yaw, pitch)
	var local := body.inverse() * direction
	h_error = atan2(-local.x, -local.z)
	v_error = asin(clampf(local.y, -1.0, 1.0))
	var dead_h := 0.0 if mode == Mode.FULL_FOLLOW else DEAD_H
	var dead_v := 0.0 if mode == Mode.FULL_FOLLOW else DEAD_V
	var ah := absf(h_error)
	var av := absf(v_error)
	# Explicit hysteresis state machine: separate enter and exit thresholds per zone.
	match zone:
		Zone.INDEPENDENT:
			if ah > FOLLOW_H: zone = Zone.LARGE
			elif ah > dead_h or av > dead_v: zone = Zone.FOLLOW
		Zone.FOLLOW:
			if ah > FOLLOW_H: zone = Zone.LARGE
			elif mode != Mode.FULL_FOLLOW and ah < dead_h - HYSTERESIS + 0.01 and av < dead_v - HYSTERESIS + 0.01: zone = Zone.INDEPENDENT
		Zone.LARGE:
			if ah < FOLLOW_H - HYSTERESIS: zone = Zone.FOLLOW
	assisting = false
	if mode == Mode.INDEPENDENT or force_independent or zone == Zone.INDEPENDENT: return Vector2.ZERO
	var comfort_h := maxf(dead_h - HYSTERESIS, 0.0)
	var comfort_v := maxf(dead_v - HYSTERESIS, 0.0)
	var yaw_weight := 1.0 if zone == Zone.LARGE else _weight(ah - comfort_h, FOLLOW_H - comfort_h)
	var pitch_weight := _weight(av - comfort_v, FOLLOW_V - comfort_v)
	var boost := LARGE_BOOST if zone == Zone.LARGE else 1.0
	var yaw_step := signf(h_error) * minf(yaw_weight * MAX_YAW_RATE * boost * delta, maxf(ah - comfort_h, 0.0))
	var pitch_step := signf(v_error) * minf(pitch_weight * MAX_PITCH_RATE * delta, maxf(av - comfort_v, 0.0))
	assisting = absf(yaw_step) + absf(pitch_step) > 0.0
	return Vector2(yaw_step, pitch_step)

func _weight(excess: float, range_angle: float) -> float:
	if excess <= 0.0: return 0.0
	return maxf(_smooth(0.0, maxf(range_angle, 0.0001), excess), MIN_WEIGHT)

func label() -> String:
	return "%s | %s%s" % [Mode.keys()[mode], Zone.keys()[zone], " | FORCED INDEPENDENT" if forced_independent else ""]
