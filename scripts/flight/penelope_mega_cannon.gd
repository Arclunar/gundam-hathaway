extends RefCounted
## 12-12 user: Penelope's twin mega particle cannons = the white / navy rods behind the shoulders
## (tripo_part_52 L, tripo_part_18 R). Stowed they keep the authored pose (pointing up and back); on fire each rod
## pitches over the top about its shoulder end until it points forward, then tracks the aim inside a small cone
## in front of the body. The beam leaves the rod tip along the rod. Owner: 美术师.
## apply() must run after the AnimationMixer (PenelopeMovieMotion.weld calls it), like the tail.
const BONES := ["Movie_tripo_part_52", "Movie_tripo_part_18"] # L, R (same order as the player's MEGA_BONES)
# Rod ends in skeleton rest space (measured from the meshes; the model faces -Z): base = shoulder pivot, tip = muzzle.
const BASE := [Vector3(-0.1893, 0.7428, -0.0713), Vector3(0.1917, 0.7542, -0.0695)]
const TIP := [Vector3(-0.1907, 0.8988, 0.0797), Vector3(0.1957, 0.9227, 0.0779)]
const YAW_LIMIT_DEG := 15.0   # "only small adjustments in front of the body"
const PITCH_LIMIT_DEG := 10.0
const DEPLOY_S := 0.3         # stowed -> forward
const STOW_S := 0.5
const HOLD_S := 1.0           # stays forward this long after the shot
## 12-12 user: the rods' modelled position is raised (always, stowed too) so that pointing forward they clear the
## "EFF" shoulder armour (tripo_part_14 / 15). Measured: forward +-15 deg yaw, -10..+10 deg pitch needs 0.085 (L) /
## 0.075 (R) skeleton units (~2.8 m in game); one value keeps the pair symmetric. 0 = original model position.
const LIFT := 0.0 # 12-12 user: reverted (lifted rods floated off the body); forward pose comes from cruise_idle

var sk: Skeleton3D
var idx := [-1, -1]
var deploy := 0.0             # 0 stowed .. 1 forward
var hold_left := 0.0
var limited := false          # aim clamped at the cone edge (HUD shows the limit reticle)
var aim_point := Vector3.ZERO # world point the cannons are actually aimed at (HUD)
var _dir_sk := [Vector3.FORWARD, Vector3.FORWARD]
var _tip_sk := [Vector3.ZERO, Vector3.ZERO]
# Lifted rod pivot from the last apply(). update() runs after apply() wrote the bone, so _base_now() would lift twice.
var _base_sk := [null, null]
var _anim := [null, null]    # last pose the animation wrote (local position, rotation)
var _written := [null, null] # last pose apply() wrote

static func create(skeleton: Skeleton3D):
	if skeleton == null: return null
	var c = load("res://scripts/flight/penelope_mega_cannon.gd").new()
	c.sk = skeleton
	for i in 2: c.idx[i] = skeleton.find_bone(BONES[i])
	if c.idx[0] < 0 or c.idx[1] < 0: return null
	return c

func ready_to_fire() -> bool:
	return deploy >= 1.0

func request_fire() -> void:
	hold_left = DEPLOY_S + HOLD_S

## Per frame: aim the cannons at `target` (world) and advance deploy / stow.
## `body`: the suit's basis; the aim cone is centred on its forward, not on the skeleton's
## (the flight pose pitches the skeleton ~18 deg, which clamped a dead-ahead target 8 deg high).
func update(target: Vector3, delta: float, body: Basis) -> void:
	if not is_instance_valid(sk): return
	hold_left = maxf(0.0, hold_left - delta)
	deploy = move_toward(deploy, 1.0 if hold_left > 0.0 else 0.0, delta / (DEPLOY_S if hold_left > 0.0 else STOW_S))
	var inv := sk.global_transform.affine_inverse()
	var t_sk: Vector3 = inv * target
	limited = false
	var center := Vector3.ZERO
	var body_n := body.orthonormalized()
	for i in 2:
		var base: Vector3 = _base_now(i) if _base_sk[i] == null else _base_sk[i]
		var d: Vector3 = body_n.transposed() * (target - sk.global_transform * base).normalized()
		var yaw := atan2(d.x, -d.z)
		var pitch := asin(clampf(d.y, -1.0, 1.0))
		var cy := clampf(yaw, -deg_to_rad(YAW_LIMIT_DEG), deg_to_rad(YAW_LIMIT_DEG))
		var cp := clampf(pitch, -deg_to_rad(PITCH_LIMIT_DEG), deg_to_rad(PITCH_LIMIT_DEG))
		limited = limited or not is_equal_approx(cy, yaw) or not is_equal_approx(cp, pitch)
		_dir_sk[i] = (inv.basis * (body_n * Vector3(sin(cy) * cos(cp), sin(cp), -cos(cy) * cos(cp)))).normalized()
		center += base * 0.5
	var mid_dir: Vector3 = (_dir_sk[0] + _dir_sk[1]).normalized()
	aim_point = sk.global_transform * (center + mid_dir * maxf(center.distance_to(t_sk), 0.5))

func muzzle_world(i: int) -> Vector3:
	return sk.global_transform * _tip_sk[i]

func dir_world(i: int) -> Vector3:
	return (sk.global_transform.basis * _dir_sk[i]).normalized()

func _base_now(i: int) -> Vector3:
	var b: int = idx[i]
	return _lifted(b) * (sk.get_bone_global_rest(b).affine_inverse() * BASE[i])

## The animated global pose of rod bone `b`, moved up by LIFT along its shoulder's up axis.
func _lifted(b: int) -> Transform3D:
	var g := sk.get_bone_global_pose(b)
	var parent := sk.get_bone_parent(b)
	var up := Vector3.UP
	if parent >= 0: up = (sk.get_bone_global_pose(parent).basis * sk.get_bone_global_rest(parent).basis.inverse() * Vector3.UP).normalized()
	return Transform3D(g.basis, g.origin + up * LIFT)

## After the mixer: rotate each rod about its shoulder end from the animated pose toward the aim direction.
# Longitudinal axes sampled from two cross sections of the Blender v2 shells.
const SHELL_AXES := [Vector3(-0.0027746, 0.0649427, 0.0621517), Vector3(0.0019108, 0.0669359, 0.0600285)]

func apply(cruise_weight := 0.0) -> void:
	if not is_instance_valid(sk): return
	var k := maxf(smoothstep(0.0, 1.0, deploy), smoothstep(0.55, 1.0, cruise_weight))
	for i in 2:
		var b: int = idx[i]
		# A clip that does not key this bone leaves last frame's (lifted, rotated) pose in place: start from the
		# last animated pose instead, otherwise LIFT would stack every frame.
		var pos := sk.get_bone_pose_position(b)
		var rot := sk.get_bone_pose_rotation(b)
		if _written[i] != null and pos.is_equal_approx(_written[i][0]) and rot.is_equal_approx(_written[i][1]):
			sk.set_bone_pose_position(b, _anim[i][0])
			sk.set_bone_pose_rotation(b, _anim[i][1])
		else:
			_anim[i] = [pos, rot]
		var g := _lifted(b)
		var rest_inv := sk.get_bone_global_rest(b).affine_inverse()
		var base: Vector3 = g * (rest_inv * BASE[i])
		var tip: Vector3 = g * (rest_inv * TIP[i])
		# shortest arc from "up and back" to "forward" passes over the top, as in the design
		var axis: Vector3 = g.basis * rest_inv.basis * SHELL_AXES[i] if cruise_weight > 0.0 else tip - base
		var q := Quaternion(axis.normalized(), _dir_sk[i])
		var r := Basis(Quaternion.IDENTITY.slerp(q, k))
		var g2 := Transform3D(r * g.basis, base + r * (g.origin - base))
		_tip_sk[i] = base + r * (tip - base)
		_base_sk[i] = base
		var parent := sk.get_bone_parent(b)
		var local := (sk.get_bone_global_pose(parent).affine_inverse() if parent >= 0 else Transform3D.IDENTITY) * g2
		sk.set_bone_pose_position(b, local.origin)
		sk.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
		_written[i] = [sk.get_bone_pose_position(b), sk.get_bone_pose_rotation(b)]
