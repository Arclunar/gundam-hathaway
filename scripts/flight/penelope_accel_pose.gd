extends RefCounted
## 12-11 user: Penelope (Simulation) poses follow the real acceleration - lean into thrust, rear up when braking,
## bank into side thrust - and the TailStab whips behind with a little overshoot. Driven only by measured
## velocity / heading change, so in steady flight or hover everything settles: no idle breathing.
## Owner: 美术师 (visual layer). Applied by xi_simulation_player._update_visuals for Penelope only.
const A_REF := 135.0          # m/s^2: brake_acceleration ~ "full" acceleration
const BODY := Vector3(11.0, 3.0, 13.0)   # deg at full accel: pitch (fwd/brake), yaw lag, bank
const TAIL := Vector3(0.30, 0.42, 0.12)  # rad limits: lift/drop, side swing, twist
const BODY_W := 7.5           # rad/s, zeta 0.55 -> one small overshoot when thrust starts/stops
const BODY_Z := 0.55
const TAIL_W := 5.0           # slower and looser than the body -> it trails and whips
const TAIL_Z := 0.32

var body_deg := Vector3.ZERO
var _body_v := Vector3.ZERO
var tail := Vector3.ZERO
var _tail_v := Vector3.ZERO
var _acc := Vector3.ZERO      # low-passed local acceleration, normalised by A_REF
var local_acceleration: Vector3:
	get: return _acc*A_REF
var _prev_vel := Vector3.ZERO
var _prev_basis := Basis.IDENTITY
var _yaw_rate := 0.0
var _primed := false

## Returns the body offset in degrees (add to model_pivot.rotation_degrees); `tail` holds the tail target in radians.
func step(velocity: Vector3, basis: Basis, delta: float, alive := true) -> Vector3:
	var dt := clampf(delta, 0.0001, 0.05)
	basis = basis.orthonormalized()
	var acc := Vector3.ZERO
	var yaw := 0.0
	if _primed:
		acc = (basis.inverse() * (velocity - _prev_vel) / dt) / A_REF
		var turn := (_prev_basis.inverse() * basis).get_rotation_quaternion()
		yaw = (turn.get_axis() * turn.get_angle() / dt).y
	_primed = true
	_prev_vel = velocity
	_prev_basis = basis
	var k := 1.0 - exp(-dt / 0.08) # frame-to-frame velocity noise -> 80 ms smoothing
	_acc = _acc.lerp(acc.limit_length(1.6), k)
	_yaw_rate = lerpf(_yaw_rate, clampf(yaw, -3.0, 3.0), k)
	if not alive:
		_acc = Vector3.ZERO
		_yaw_rate = 0.0
	# local: -z forward, +x right, +y up. Forward thrust (acc.z < 0) -> nose down; braking -> nose up.
	var fwd := clampf(-_acc.z, -1.2, 1.2)
	var body_t := Vector3(
		-fwd * BODY.x * (1.0 if fwd > 0.0 else 1.15) + clampf(_acc.y, -1.0, 1.0) * 4.0,
		clampf(_acc.x, -1.0, 1.0) * BODY.y,
		-clampf(_acc.x, -1.0, 1.0) * BODY.z + _yaw_rate * 6.0)
	# Tail trails the motion: lifts on thrust, drops on braking / climbing, swings opposite to side thrust and turns.
	var tail_t := Vector3(
		clampf(-fwd * 0.22 + _acc.y * 0.18, -TAIL.x, TAIL.x),
		clampf(-_acc.x * 0.30 + _yaw_rate * 0.20, -TAIL.y, TAIL.y),
		clampf(-_acc.x * 0.08, -TAIL.z, TAIL.z))
	var remaining := dt
	while remaining > 0.0:
		var h := minf(remaining, 1.0 / 120.0)
		_body_v += ((body_t - body_deg) * BODY_W * BODY_W - _body_v * 2.0 * BODY_Z * BODY_W) * h
		body_deg += _body_v * h
		_tail_v += ((tail_t - tail) * TAIL_W * TAIL_W - _tail_v * 2.0 * TAIL_Z * TAIL_W) * h
		tail += _tail_v * h
		remaining -= h
	return body_deg
