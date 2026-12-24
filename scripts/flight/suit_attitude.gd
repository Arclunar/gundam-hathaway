extends Node
## 12-22 user: Gustavs looked wooden - they turned, slid and braked without changing posture. Whole-body tilt from
## what the suit is really doing: leans into speed, banks and leads with the shoulder in a turn, rolls into a slide,
## rears up when it brakes, sometimes rolls away when it starts to evade. Visual only: written on `model_pivot`, never
## read by flight or aiming. One transform per tick, so it also runs on far suits.
## `limbs()` = the matching arm / leg / torso offsets, applied by gustav_motion_layer.gd (AI) and gustav_player_pose.gd.
const PITCH_SPEED := 24.0 # deg at top speed
const PITCH_ACC := 20.0 # deg at ACC_FULL
const ROLL_SIDE := 24.0
const ROLL_ACC := 30.0
const YAW_LEAD := 9.0
const PITCH_MAX := Vector2(-40.0, 26.0) # forward, back
const ROLL_MAX := 42.0
const TURN_FULL := 0.45 # rad/s
const AIM_K := 0.4 # share kept while shooting, so the rifle stays on the target
const BANK_KEEP := 0.6 # rad of the flight model's own roll that stays visible: it flies like a jet and ends up on its back
const PITCH_KEEP := 0.5
const ROLL_S := 0.95
const ROLL_COOL_S := 9.0
var body
var gain := 1.0
var level := 0.0 # rad, visual roll that keeps the head up
var rise := 0.0 # rad, the same for a steep climb or dive; let go while shooting
var loose := 1.0 # 0 while standing on a flight pedal
var top_speed := 0.0 # 0 = the flight model's
var tilt := Vector3.ZERO # deg
var _tilt_v := Vector3.ZERO
var fwd := 0.0 # 0..1
var brake := 0.0 # 0..1
var side := 0.0 # -1..1, right +
var turn := 0.0 # -1..1, left +
var climb := 0.0 # -1..1
var lead := 1.0 # which leg leads, eased between -1 and 1
var _lead_to := 1.0
var _vel := Vector3.ZERO
var _acc := Vector3.ZERO
var _basis := Basis.IDENTITY
var _yaw := 0.0
var _steady := 1.0
var _has := false
var _roll_t := 0.0
var _roll_dir := 1.0
var _roll_cool := 0.0
var _evading := false

static func attach(unit: Node3D, by_hand := false) -> Node:
	var a: Node = new()
	a.name = "SuitAttitude"
	a.body = unit
	a.process_physics_priority = 55 # after the body, before the motion layer
	unit.add_child(a)
	a.set_physics_process(not by_hand)
	return a

var _owed := 0.0
func _physics_process(delta: float) -> void:
	_owed += delta
	if "thought_tick" in body and body.far_tick > 1 and body.thought_tick != Engine.get_physics_frames(): return
	step(_owed)
	_owed = 0.0

func step(delta: float) -> void:
	var pivot: Node3D = body.model_pivot
	if delta <= 0.0 or pivot == null or not is_instance_valid(pivot): return
	if not body.alive or body.get("rider_hidden") == true:
		_has = false
		return
	delta = minf(delta, 0.08)
	var b: Basis = body.global_basis.orthonormalized()
	var v: Vector3 = body.fm.velocity
	if not _has:
		_vel = v
		_basis = b
		_acc = Vector3.ZERO
		_has = true
	var vmax: float = maxf(top_speed if top_speed > 0.0 else body.fm.max_speed, 40.0)
	var full := vmax * 0.55 # m/s2 that counts as hard
	_acc = _acc.lerp(((v - _vel) / delta).limit_length(full * 2.0), 1.0 - exp(-delta * 6.0))
	_vel = v
	var spun := (b * _basis.inverse()).get_rotation_quaternion()
	if spun.w < 0.0: spun = -spun
	_basis = b
	_yaw = lerpf(_yaw, spun.y * 2.0 / delta, 1.0 - exp(-delta * 7.0))
	var lv := b.inverse() * v / vmax
	var la := b.inverse() * _acc / full
	var ease := 1.0 - exp(-delta * 5.0)
	fwd = lerpf(fwd, clampf(-lv.z, 0.0, 1.0), ease)
	brake = lerpf(brake, clampf(la.z * 1.3 + maxf(lv.z, 0.0), 0.0, 1.0), ease)
	side = lerpf(side, clampf(lv.x * 1.2 + la.x * 0.5, -1.0, 1.0), ease)
	turn = lerpf(turn, clampf(_yaw / TURN_FULL, -1.0, 1.0), ease)
	climb = lerpf(climb, clampf(v.y / vmax * 1.6, -1.0, 1.0), ease)
	var way := side - turn
	if absf(way) > 0.3: _lead_to = signf(way) # the outer leg swaps to the front: a scissor kick on every reversal
	lead = move_toward(lead, _lead_to, delta * 3.2)
	var shooting: bool = body._gun_recoil_clock < 0.7
	_steady = move_toward(_steady, AIM_K if shooting else 1.0, delta * (4.0 if shooting else 1.2))
	loose = move_toward(loose, 0.0 if body.has_pedal() else 1.0, delta * 2.0)
	var k := gain * _steady * loose
	var want := Vector3(
		clampf(-PITCH_SPEED * fwd + PITCH_ACC * clampf(la.z, -1.0, 1.3), PITCH_MAX.x, PITCH_MAX.y) * k,
		YAW_LEAD * turn * k,
		clampf(-ROLL_SIDE * clampf(lv.x, -1.0, 1.0) - ROLL_ACC * clampf(la.x, -1.2, 1.2) + ROLL_ACC * 0.5 * turn, -ROLL_MAX, ROLL_MAX) * k)
	var w := TAU * 0.95 # a little loose: the body swings past and settles
	_tilt_v += (w * w * (want - tilt) - 2.0 * 0.62 * w * _tilt_v) * delta
	tilt += _tilt_v * delta
	_step_roll(delta)
	var turned := tilt
	turned.z += _roll_dir * 360.0 * smoothstep(0.0, 1.0, _roll_t / ROLL_S) if _roll_t > 0.0 else 0.0
	level = lerp_angle(level, _upright(b) * loose, 1.0 - exp(-delta * 3.0))
	turned *= PI / 180.0
	var nose := asin(clampf(-b.z.y, -1.0, 1.0))
	var free := (_steady - AIM_K) / (1.0 - AIM_K) * loose
	rise = lerpf(rise, (clampf(nose, -PITCH_KEEP, PITCH_KEEP) - nose) * 0.6 * free, 1.0 - exp(-delta * 3.0))
	pivot.basis = Basis(Vector3.BACK, level) * Basis(Vector3.RIGHT, rise) * Basis.from_euler(Vector3(deg_to_rad(body._hover_pose), 0.0, 0.0) + turned)

## Roll about the nose that brings the back of the head within BANK_KEEP of straight up (0 when flying straight up or down).
func _upright(b: Basis) -> float:
	var up := b.inverse() * Vector3.UP
	var flat := Vector2(up.x, up.y).length()
	var roll := atan2(-up.x, up.y) # + = this much to turn about z to be level
	return (roll - clampf(roll, -BANK_KEEP, BANK_KEEP)) * smoothstep(0.15, 0.5, flat)

## A dodge roll about the long axis when a pilot breaks off to evade (not every time).
func _step_roll(delta: float) -> void:
	_roll_cool -= delta
	if _roll_t > 0.0:
		_roll_t += delta
		if _roll_t >= ROLL_S: _roll_t = 0.0
	if not body is BanditAI: return
	var evading: bool = body.state == BanditAI.State.EVADE
	if evading and not _evading and _roll_cool <= 0.0 and not body.has_pedal() and randf() < 0.45:
		_roll_dir = -signf(side - turn) if absf(side - turn) > 0.05 else (1.0 if randf() < 0.5 else -1.0)
		_roll_t = 0.001
		_roll_cool = ROLL_COOL_S
	_evading = evading

## Offsets in the suit's own axes (x right, y up, z back), radians, by bone name. `gun_k` = share for the rifle arm.
func limbs(gun_k: float) -> Dictionary:
	if loose <= 0.0: return {}
	var X := Vector3.RIGHT
	var Y := Vector3.UP
	var Z := Vector3.BACK
	var out := {
		"Hips": Quaternion(Y, deg_to_rad(-6.0) * turn) * Quaternion(X, deg_to_rad(7.0 * brake)),
		"Spine": Quaternion(Y, deg_to_rad(7.0) * turn) * Quaternion(X, deg_to_rad(4.0 * fwd - 6.0 * brake)),
		"Chest": Quaternion(Y, deg_to_rad(9.0) * turn) * Quaternion(Z, deg_to_rad(5.0) * side) * Quaternion(X, deg_to_rad(5.0 * fwd - 7.0 * brake)),
	}
	var drop := maxf(-climb, 0.0)
	var up := maxf(climb, 0.0)
	var busy := clampf(fwd * 0.55 + absf(turn) * 0.6 + absf(side) * 0.6, 0.0, 1.0)
	var rest := maxf(1.0 - busy - brake, 0.0) # hanging in the air: one knee up, the other leg long, held still
	for s in ["L", "R"]:
		var sx := -1.0 if s == "L" else 1.0
		var first := lead * sx # 1: this leg leads (knee up), -1: it trails (stretched back)
		var front := first * maxf(busy, 0.6 * brake)
		var idle := first * rest
		var outer := maxf(sx * (turn - side), 0.0)
		var inner := maxf(-sx * (turn - side), 0.0)
		# 12-23: the flight clip kicks both legs back and spreads them; bring them under the body and together
		# (work/melee/MEL-002/mel002_flight_poses.py draws these numbers)
		out["Thigh." + s] = Quaternion(X, deg_to_rad(14.0 * fwd + 24.0 * front + 30.0 * brake + 16.0 * drop - 6.0 * up + 26.0 * maxf(idle, 0.0) - 6.0 * maxf(-idle, 0.0))) \
			* Quaternion(Z, deg_to_rad(sx * (-8.0 - 2.0 * fwd + 2.0 * brake + 4.0 * outer) - 6.0 * side))
		out["Shin." + s] = Quaternion(X, deg_to_rad(-(10.0 * fwd + 26.0 * maxf(front, 0.0) + 4.0 * maxf(-front, 0.0) + (15.0 + 7.0 * lead * sx) * brake + 24.0 * drop + 42.0 * maxf(idle, 0.0) + 8.0 * maxf(-idle, 0.0))))
		out["Foot." + s] = Quaternion(X, deg_to_rad(-18.0 * fwd - 10.0 * up + 14.0 * brake - 16.0 * rest))
		var k := gun_k if s == "R" else 1.0
		out["UpperArm." + s] = Quaternion(X, deg_to_rad(-15.0 * fwd + 20.0 * brake + 10.0 * inner - 8.0 * drop) * k) \
			* Quaternion(Z, deg_to_rad(sx * (6.0 * fwd + 20.0 * outer + 13.0 * brake + 9.0 * drop - 4.0 * inner)) * k)
		out["LowerArm." + s] = Quaternion(X, deg_to_rad(8.0 * fwd + 20.0 * inner + 12.0 * brake) * k)
	if loose < 1.0:
		for n in out: out[n] = Quaternion.IDENTITY.slerp(out[n], loose)
	return out
