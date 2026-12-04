extends RefCounted
## The Simulation route owns manual base animation, final arm IK and gun grip.
const Snapshot = preload("res://scripts/simulation/muzzle_snapshot.gd")
const Geometry = preload("res://scripts/flight/gun_motion.gd")
var host
var sk: Skeleton3D
var upper := -1
var lower := -1
var hand := -1
var gun := -1
var tip_local := Vector3.ZERO
var axis_local := Vector3.FORWARD
var available := false
var recoil := 0.0
const ARM_RESPONSE := 14.0 # 1/s, arm/gun layer: slower than crosshair and head
var _arm_direction := Vector3.ZERO
# Torso layer between arm/gun and whole body: Chest twist toward the aim, own limits and response.
const TORSO_RESPONSE := 6.0 # 1/s, slower than arm (14), faster than the body controller
const TORSO_YAW_SHARE := 0.4
const TORSO_PITCH_SHARE := 0.25
const TORSO_YAW_LIMIT := deg_to_rad(25.0)
const TORSO_PITCH_LIMIT := deg_to_rad(12.0)
var chest := -1
# Head look layer (G6): fastest layer, only while RMB aiming; remainder after the torso twist.
const HEAD_RESPONSE := 20.0
const HEAD_YAW_LIMIT := deg_to_rad(60.0)
const HEAD_PITCH_LIMIT := deg_to_rad(40.0)
var head := -1
var head_look := Vector2.ZERO
var _head_before := Quaternion.IDENTITY
var _head_after := Quaternion.IDENTITY
var _head_dirty := false
var torso := Vector2.ZERO # applied yaw-left / pitch-up radians
var _chest_before := Quaternion.IDENTITY
var _chest_after := Quaternion.IDENTITY
var _chest_dirty := false

func bind(body) -> void:
	host = body
	sk = body._model_skel
	if sk == null or body.model_anim == null or not body.model_anim.ready: return
	upper = sk.find_bone("UpperArm.R")
	lower = sk.find_bone("LowerArm.R")
	hand = sk.find_bone("Hand.R")
	gun = sk.find_bone("Weapon.R")
	chest = sk.find_bone("Chest") # optional: no torso layer if missing
	head = sk.find_bone("Head") # optional
	if mini(mini(upper,lower),mini(hand,gun)) < 0: return
	var geometry: Dictionary = Geometry.weapon_geometry(body)
	if geometry.is_empty(): return
	var rest: Transform3D = body.global_transform.affine_inverse()*sk.global_transform*sk.get_bone_global_rest(gun)
	tip_local = rest.affine_inverse() * geometry.tip
	axis_local = (rest.basis.inverse()*geometry.axis).normalized()
	var player: AnimationPlayer = body.model_anim.player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# Instance-private: replace implicit signal ordering with the explicit stages below.
	for connection in player.get_signal_connection_list("mixer_applied"):
		player.disconnect("mixer_applied",connection.callable)
	available = true

func _world(bone: int) -> Transform3D:
	return sk.global_transform*sk.get_bone_global_pose(bone)

func _rotate(bone: int, delta: Quaternion) -> void:
	var global_pose := _world(bone)
	var wanted := Basis(delta)*global_pose.basis
	var parent := sk.get_bone_parent(bone)
	var parent_basis := _world(parent).basis if parent >= 0 else sk.global_basis
	sk.set_bone_pose_rotation(bone,(parent_basis.inverse()*wanted).orthonormalized().get_rotation_quaternion())
	sk.force_update_all_bone_transforms()

func evaluate(command, raised: float, target: Vector3, dt: float):
	var result = Snapshot.new()
	result.tick_id = command.tick_id
	if not available: return result
	host.model_anim.player.advance(dt)
	host._weld_form_bones()
	host._sync_shoulder_armor()
	# Chest has no animation track (residual pose persists): undo last frame's twist before re-applying.
	if _chest_dirty and chest >= 0 and sk.get_bone_pose_rotation(chest).is_equal_approx(_chest_after):
		sk.set_bone_pose_rotation(chest,_chest_before)
	_chest_dirty = false
	if _head_dirty and head >= 0 and sk.get_bone_pose_rotation(head).is_equal_approx(_head_after):
		sk.set_bone_pose_rotation(head,_head_before)
	_head_dirty = false
	if chest >= 0:
		var local: Vector3 = host.global_basis.inverse()*(target-host.global_position)
		var wanted := Vector2.ZERO
		if local.length_squared() > 0.0001:
			wanted = Vector2(clampf(atan2(-local.x,-local.z)*TORSO_YAW_SHARE,-TORSO_YAW_LIMIT,TORSO_YAW_LIMIT),clampf(asin(clampf(local.normalized().y,-1.0,1.0))*TORSO_PITCH_SHARE,-TORSO_PITCH_LIMIT,TORSO_PITCH_LIMIT))*raised
		torso = torso.lerp(wanted,1.0-exp(-TORSO_RESPONSE*dt))
		if torso.length() > 0.0005:
			sk.force_update_all_bone_transforms()
			_chest_before = sk.get_bone_pose_rotation(chest)
			_rotate(chest,Quaternion(host.global_basis.y,torso.x)*Quaternion(host.global_basis.x,torso.y))
			_chest_after = sk.get_bone_pose_rotation(chest)
			_chest_dirty = true
	if head >= 0:
		var to_target: Vector3 = host.global_basis.inverse()*(target-host.global_position)
		var want_head := Vector2.ZERO
		if command.fps_aim and to_target.length_squared() > 0.0001:
			want_head = Vector2(clampf(atan2(-to_target.x,-to_target.z)-torso.x,-HEAD_YAW_LIMIT,HEAD_YAW_LIMIT),clampf(asin(clampf(to_target.normalized().y,-1.0,1.0))-torso.y,-HEAD_PITCH_LIMIT,HEAD_PITCH_LIMIT))
		head_look = head_look.lerp(want_head,1.0-exp(-HEAD_RESPONSE*dt))
		if head_look.length() > 0.0005:
			sk.force_update_all_bone_transforms()
			_head_before = sk.get_bone_pose_rotation(head)
			_rotate(head,Quaternion(host.global_basis.y,head_look.x)*Quaternion(host.global_basis.x,head_look.y))
			_head_after = sk.get_bone_pose_rotation(head)
			_head_dirty = true
	sk.force_update_all_bone_transforms()
	var shoulder := _world(upper).origin
	var elbow := _world(lower).origin
	var wrist := _world(hand).origin
	var l1 := shoulder.distance_to(elbow)
	var l2 := elbow.distance_to(wrist)
	if minf(l1,l2) < 0.001: return result
	var body_forward: Vector3 = -host.global_basis.z
	var raw := (target-shoulder).normalized()
	_arm_direction = raw if (_arm_direction == Vector3.ZERO or _arm_direction.dot(raw) < -0.999) else _arm_direction.slerp(raw,1.0-exp(-ARM_RESPONSE*dt)).normalized()
	var desired := _arm_direction
	var angle := body_forward.angle_to(desired)
	var reachable := angle <= deg_to_rad(70.0)
	if not reachable: desired = body_forward.slerp(desired,deg_to_rad(70.0)/maxf(angle,0.001)).normalized()
	var low: Vector3 = (body_forward*0.25-host.global_basis.y*0.95).normalized()
	var gun_direction := low.slerp(desired,raised).normalized()
	var reach_direction: Vector3 = (gun_direction*0.85+host.global_basis.x*0.16-host.global_basis.y*0.18).normalized()
	var distance := clampf((l1+l2)*0.82-recoil*0.06,absf(l1-l2)+0.001,(l1+l2)*0.97)
	var pole: Vector3 = host.global_basis.x
	pole = (pole-reach_direction*pole.dot(reach_direction)).normalized()
	var along := (l1*l1+distance*distance-l2*l2)/(2.0*distance)
	var wanted_elbow := shoulder+reach_direction*along+pole*sqrt(maxf(0.0,l1*l1-along*along))
	var goal := shoulder+reach_direction*distance
	_rotate(upper,Quaternion((elbow-shoulder).normalized(),(wanted_elbow-shoulder).normalized()))
	elbow = _world(lower).origin
	wrist = _world(hand).origin
	_rotate(lower,Quaternion((wrist-elbow).normalized(),(goal-elbow).normalized()))
	host._sync_gun_grip()
	sk.force_update_all_bone_transforms()
	var barrel := (_world(gun).basis*axis_local).normalized()
	_rotate(hand,Quaternion(barrel,gun_direction))
	host._sync_gun_grip()
	sk.force_update_all_bone_transforms()
	result.transform = _world(gun)
	result.transform.origin = result.transform * tip_local
	result.forward = (_world(gun).basis*axis_local).normalized()
	result.alignment_error = result.forward.angle_to(raw)
	result.valid = result.transform.origin.is_finite()
	result.raised = raised >= 0.999
	result.aim_limit = not reachable
	result.source = "visible rigid rifle mesh PCA endpoint / Weapon.R / final IK"
	recoil = move_toward(recoil,0.0,dt*8.0)
	return result
