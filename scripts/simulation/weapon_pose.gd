extends RefCounted
## The Simulation route owns manual base animation, final arm IK and gun grip.
const Snapshot = preload("res://scripts/simulation/muzzle_snapshot.gd")
const Geometry = preload("res://scripts/flight/gun_motion.gd")
static var _geometry := {} # model -> rifle axis and tip (12-23 perf: scanned every vertex again for each spawned suit)
var host
var sk: Skeleton3D
var upper := -1
var lower := -1
var hand := -1
var gun := -1
var tip_local := Vector3.ZERO
var axis_local := Vector3.FORWARD
var _xi_rifle_up := Vector3.ZERO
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
const HEAD_YAW_LIMIT := deg_to_rad(30.0) # user 12-07: head turns at most 30 deg left/right
const HEAD_PITCH_LIMIT := deg_to_rad(40.0)
const HEAD_MAX_YAW_RATE := deg_to_rad(150.0) # F2: free look crossing behind (+70 -> -70 deg) turns, never snaps
var head := -1
var head_look := Vector2.ZERO
## V2-05: head follow for third-person free look (yaw-left+, pitch-up+ radians), null = none.
var look_override = null
const LOOK_YAW_LIMIT := deg_to_rad(30.0) # user 12-07: was 70
const LOOK_UP_LIMIT := deg_to_rad(50.0)
const LOOK_DOWN_LIMIT := deg_to_rad(30.0)
var torso := Vector2.ZERO # applied yaw-left / pitch-up radians
# Procedural twists on bones without animation tracks persist; each is undone next frame if untouched.
var _twists := {} # bone -> [before, after]
var spine := -1
var shoulder_r := -1
## V2-08: while slashing the arm IK, torso aim and recoil yield to the slash clip.
var slashing := false
# MOT-004 recoil: one envelope x per-bone peaks (degrees), delays in seconds.
var recoil_t := 1.0
var recoil_peak := 0.0
var recoil_env := 0.0 # also read by the first-person camera (not bone-mounted)

var penelope := false
var _wrist_anchor := Vector3.ZERO
var _deployed_arm_parts: Array[int] = []
var aim_from_tip := false # fallback rig (no Weapon.R): direction = tip -> aim point
func bind(body) -> void:
	host = body
	_xi_rifle_up = Vector3.ZERO
	sk = body._model_skel
	if sk == null or body.model_anim == null or not body.model_anim.ready: return
	upper = sk.find_bone("UpperArm.R")
	lower = sk.find_bone("LowerArm.R")
	hand = sk.find_bone("Hand.R")
	gun = sk.find_bone("Weapon.R")
	chest = sk.find_bone("Chest") # optional: no torso layer if missing
	penelope = body.profile.id == SuitProfile.Id.PENELOPE and body.profile.form == 0
	_deployed_arm_parts.clear()
	_wrist_anchor = Vector3.ZERO
	if penelope and hand >= 0:
		# The imported Hand.R origin lies below the visible gauntlet. Rotate
		# around the actual knuckle/cuff contact, keeping the whole hand rigid.
		var cuff := body.model_root.find_child("tripo_part_98",true,false) as MeshInstance3D
		if cuff != null and cuff.mesh != null:
			var center := cuff.global_transform * cuff.mesh.get_aabb().get_center()
			_wrist_anchor = (sk.global_transform*sk.get_bone_global_rest(hand)).affine_inverse()*center
	if penelope and upper >= 0:
		# Flight stowage moves the shoulder, gauntlet, shield and fingers in
		# their own local tracks. The IK chain uses the deployed arm at every
		# morph. Keep the rigid panels in that same frame, including the elbow.
		for bone in sk.get_bone_count():
			if not sk.get_bone_name(bone).begins_with("Movie_"): continue
			var ancestor := sk.get_bone_parent(bone)
			while ancestor >= 0 and ancestor != upper:
				ancestor = sk.get_bone_parent(ancestor)
			if ancestor == upper:
				_deployed_arm_parts.append(bone)
	head = -1 if penelope else sk.find_bone("Head")
	spine = sk.find_bone("Spine")
	shoulder_r = sk.find_bone("Shoulder.R")
	var p: SuitProfile = body.profile
	var key := "%s|%d|%.4f|%.4f|%.4f|%.4f" % [p.model_path, p.id, p.target_height, p.model_yaw_deg, body.flight_pitch_deg, float(gun >= 0)]
	var known: bool = _geometry.has(key)
	var geometry: Dictionary = _geometry[key] if known else Geometry.weapon_geometry(body) if gun >= 0 else {}
	if geometry.is_empty() and hand >= 0: # 12-11 Penelope: no Weapon.R rig; the rifle is rigid parts under Hand.R
		geometry = _hand_rifle_geometry(body, hand)
		if not geometry.is_empty(): geometry.in_hand = true
	if not known: _geometry[key] = geometry
	if geometry.has("in_hand"):
		gun = hand
		aim_from_tip = true
	if mini(mini(upper,lower),mini(hand,gun)) < 0 or geometry.is_empty(): return
	var rest: Transform3D = body.global_transform.affine_inverse()*sk.global_transform*sk.get_bone_global_rest(gun)
	tip_local = rest.affine_inverse() * geometry.tip
	axis_local = (rest.basis.inverse()*geometry.axis).normalized()
	if body.profile.id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL] and gun != hand:
		_xi_rifle_up = (rest.basis.inverse()*geometry.upright).normalized()
	var player: AnimationPlayer = body.model_anim.player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# Instance-private: replace implicit signal ordering with the explicit stages below.
	for connection in player.get_signal_connection_list("mixer_applied"):
		player.disconnect("mixer_applied",connection.callable)
	available = true

## Rigid-part models (Penelope): the rifle = the longest part meshes skinned to bones below Hand.R (fingers are short).
func _hand_rifle_geometry(body, hand_bone: int) -> Dictionary:
	var points: Array[Vector3] = []
	for mi: MeshInstance3D in body.model_root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.skin == null: continue
		var extent := mi.mesh.get_aabb().size
		if maxf(extent.x, maxf(extent.y, extent.z)) < body.profile.model_native_height * 0.12: continue
		var xf: Transform3D = body.global_transform.affine_inverse() * mi.global_transform
		for surface in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			if vertices.is_empty() or bones.is_empty(): continue
			var stride: int = bones.size() / vertices.size()
			var slot := 0
			for k in stride: if weights[k] > weights[slot]: slot = k
			var b: int = mi.skin.get_bind_bone(bones[slot])
			if b < 0: b = sk.find_bone(str(mi.skin.get_bind_name(bones[slot])))
			var under := false
			while b >= 0 and not under:
				under = b == hand_bone
				b = sk.get_bone_parent(b)
			if not under: continue
			for v in vertices: points.append(xf * v)
	var g := Geometry.pca_tip(points)
	if not g.is_empty(): print("WEAPON_POSE hand rifle: %d points, axis %s, tip %s" % [points.size(), g.axis, g.tip])
	return g

func _world(bone: int) -> Transform3D:
	return sk.global_transform*sk.get_bone_global_pose(bone)

func _rotate(bone: int, delta: Quaternion) -> void:
	var global_pose := _world(bone)
	var wanted := Basis(delta)*global_pose.basis
	var parent := sk.get_bone_parent(bone)
	var parent_basis := _world(parent).basis if parent >= 0 else sk.global_basis
	if penelope and bone == hand:
		var compensation := parent_basis.inverse()*(global_pose.basis*_wrist_anchor-wanted*_wrist_anchor)
		sk.set_bone_pose_position(hand,sk.get_bone_pose_position(hand)+compensation)
	sk.set_bone_pose_rotation(bone,(parent_basis.inverse()*wanted).orthonormalized().get_rotation_quaternion())
	if not penelope: sk.force_update_all_bone_transforms()

static func envelope(t: float) -> float:
	if t < 0.0 or t > 0.45: return 0.0
	if t < 0.04: return 1.0 - pow(1.0 - t / 0.04, 2.0)
	var tau := t - 0.04
	var omega := 16.0
	var zeta := 0.65
	var omega_d := omega * sqrt(1.0 - zeta * zeta)
	return exp(-zeta * omega * tau) * (cos(omega_d * tau) + zeta * omega / omega_d * sin(omega_d * tau))

func fire_recoil() -> void:
	recoil_peak = minf(1.3, envelope(recoil_t) * recoil_peak + 1.0) if recoil_t < 0.45 else 1.0
	recoil_t = 0.0

func _env(delay := 0.0) -> float:
	return envelope(recoil_t - delay) * recoil_peak

# Measured at 30 fps in the two side-on pulses. Retraction leads barrel
# lift, with a smaller, later movement of the flight shell. No camera kick
# is added here. Components are elbow draw, hand pitch, hull recoil.
func pulse_motion(advance:=0.0) -> Vector3:
	if not penelope or slashing or recoil_peak<=0.0: return Vector3.ZERO
	var t:=recoil_t+advance
	if t<0.0 or t>=0.39: return Vector3.ZERO
	var elbow:=smoothstep(0.012,0.068,t)*(1.0-smoothstep(0.074,0.24,t))
	var wrist:=smoothstep(0.023,0.122,t)*(1.0-smoothstep(0.133,0.30,t))
	wrist-=0.055*smoothstep(0.23,0.30,t)*(1.0-smoothstep(0.30,0.39,t))
	var hull:=smoothstep(0.037,0.10,t)*(1.0-smoothstep(0.112,0.34,t))
	return Vector3(elbow,wrist,hull)*minf(1.10,recoil_peak)

func _twist(bone: int, delta: Quaternion) -> void:
	if bone < 0: return
	if not penelope: sk.force_update_all_bone_transforms()
	var before := sk.get_bone_pose_rotation(bone)
	if _twists.has(bone): before = _twists[bone][0] # stacked twists keep the original base
	_rotate(bone, delta)
	_twists[bone] = [before, sk.get_bone_pose_rotation(bone)]

func _undo_twists() -> void:
	for bone in _twists:
		if sk.get_bone_pose_rotation(bone).is_equal_approx(_twists[bone][1]):
			sk.set_bone_pose_rotation(bone, _twists[bone][0])
	_twists.clear()

func evaluate(command, raised: float, target: Vector3, dt: float):
	var result = Snapshot.new()
	result.tick_id = command.tick_id
	if not available: return result
	# A held Penelope pose has no clip clock to advance. Its form, head,
	# arm and recoil layers still need their normal fixed-step evaluation.
	var mixer: AnimationPlayer = host.model_anim.player
	if not penelope or mixer.is_playing():
		mixer.advance(dt)
	host._weld_form_bones()
	host._sync_shoulder_armor()
	_undo_twists()
	recoil_t += dt
	recoil_env = 0.0 if slashing else _env()
	var bx: Vector3 = host.global_basis.x
	var by: Vector3 = host.global_basis.y
	if chest >= 0 and not penelope:
		var local: Vector3 = host.global_basis.inverse()*(target-host.global_position)
		var wanted := Vector2.ZERO
		if local.length_squared() > 0.0001 and not slashing:
			wanted = Vector2(clampf(atan2(-local.x,-local.z)*TORSO_YAW_SHARE,-TORSO_YAW_LIMIT,TORSO_YAW_LIMIT),clampf(asin(clampf(local.normalized().y,-1.0,1.0))*TORSO_PITCH_SHARE,-TORSO_PITCH_LIMIT,TORSO_PITCH_LIMIT))*raised
		torso = torso.lerp(wanted,1.0-exp(-TORSO_RESPONSE*dt))
		# MOT-004: right shoulder back (yaw -1.5) and lean back (pitch +1.0), 0.02 s behind the hand.
		var kick := Vector2(-1.5, 1.0) * deg_to_rad(1.0) * (0.0 if slashing else _env(0.02))
		var total := torso + kick
		if total.length() > 0.0005: _twist(chest,Quaternion(by,total.x)*Quaternion(bx,total.y))
	if not slashing and not penelope:
		_twist(spine, Quaternion(bx, deg_to_rad(0.6) * _env(0.03)))
		_twist(shoulder_r, Quaternion(bx, deg_to_rad(1.5) * _env()))
	if head >= 0:
		var to_target: Vector3 = host.global_basis.inverse()*(target-host.global_position)
		var want_head := Vector2.ZERO
		if look_override != null:
			want_head = Vector2(clampf(look_override.x,-LOOK_YAW_LIMIT,LOOK_YAW_LIMIT),clampf(look_override.y,-LOOK_DOWN_LIMIT,LOOK_UP_LIMIT))
		elif command.fps_aim and to_target.length_squared() > 0.0001:
			want_head = Vector2(clampf(atan2(-to_target.x,-to_target.z)-torso.x,-HEAD_YAW_LIMIT,HEAD_YAW_LIMIT),clampf(asin(clampf(to_target.normalized().y,-1.0,1.0))-torso.y,-HEAD_PITCH_LIMIT,HEAD_PITCH_LIMIT))
		var next_head := head_look.lerp(want_head,1.0-exp(-HEAD_RESPONSE*dt))
		next_head.x = move_toward(head_look.x, next_head.x, HEAD_MAX_YAW_RATE*dt)
		head_look = next_head
		if head_look.length() > 0.0005: _twist(head,Quaternion(by,head_look.x)*Quaternion(bx,head_look.y))
	if slashing: return result # right-arm IK and gun grip yield to the slash clip
	if not penelope: sk.force_update_all_bone_transforms()
	if penelope:
		# Keep the articulated flight shell out of the Xi torso and recoil layers.
		for bone in [upper,lower,hand]: sk.reset_bone_pose(bone)
		for bone in _deployed_arm_parts: sk.reset_bone_pose(bone)
		# _world resolves each dirty ancestor on demand during the arm solve.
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
	var response:=pulse_motion()
	var reach_direction: Vector3 = (gun_direction*0.85+host.global_basis.x*0.16-host.global_basis.y*0.18).normalized()
	if penelope:
		# The sculpted grip is well above Hand.R. Lower the wrist and fold the
		# elbow down instead of swinging it sideways through the flight unit.
		var blend:=smoothstep(0.0,1.0,raised)
		var rest_axis:=(_world(hand).basis*axis_local).normalized()
		gun_direction=rest_axis.slerp(desired,blend).normalized()
		var rest_reach:=(wrist-shoulder).normalized()
		# Lead with the forearm, settle into extension, then absorb the pulse at the elbow.
		var tuck:=0.09*sin(PI*blend)-0.065*response.y
		var high_reach:=(desired*0.94+bx*0.125-by*(0.49+tuck)).normalized()
		reach_direction=rest_reach.slerp(high_reach,blend).normalized()
	recoil = recoil_env
	# MOT-004: upper arm back/up 2.5 deg before the IK solve (pulls the shoulder target back).
	if recoil > 0.0001 and not penelope:
		_rotate(upper, Quaternion(bx, deg_to_rad(2.5) * recoil))
		shoulder = _world(upper).origin
		elbow = _world(lower).origin
		wrist = _world(hand).origin
	var distance := clampf((l1+l2)*0.82-recoil*0.06,absf(l1-l2)+0.001,(l1+l2)*0.97)
	var pole: Vector3 = host.global_basis.x
	if penelope:
		var blend:=smoothstep(0.0,1.0,raised)
		distance=lerpf(shoulder.distance_to(wrist),(l1+l2)*0.92,blend)-1.05*response.x*blend
		distance=clampf(distance,absf(l1-l2)+0.001,(l1+l2)*0.98)
		var rest_pole:=((elbow-shoulder)-(wrist-shoulder).normalized()*((elbow-shoulder).dot((wrist-shoulder).normalized()))).normalized()
		pole=rest_pole.slerp((bx*0.44-by).normalized(),blend)
	pole = (pole-reach_direction*pole.dot(reach_direction)).normalized()
	var along := (l1*l1+distance*distance-l2*l2)/(2.0*distance)
	var wanted_elbow := shoulder+reach_direction*along+pole*sqrt(maxf(0.0,l1*l1-along*along))
	var goal := shoulder+reach_direction*distance
	var rest_hand:=_world(hand).basis.orthonormalized()
	_rotate(upper,Quaternion((elbow-shoulder).normalized(),(wanted_elbow-shoulder).normalized()))
	elbow = _world(lower).origin
	wrist = _world(hand).origin
	_rotate(lower,Quaternion((wrist-elbow).normalized(),(goal-elbow).normalized()))
	host._sync_gun_grip()
	if not penelope: sk.force_update_all_bone_transforms()
	var barrel := (_world(gun).basis*axis_local).normalized()
	if penelope:
		# Preserve the authored hand roll. Use the same final axis for the visible
		# rifle and the simulation, including the small rise during recovery.
		var neutral:=(rest_hand*axis_local).normalized()
		var orientation:=Basis(Quaternion(neutral,gun_direction))*rest_hand
		_rotate(hand,(orientation*_world(hand).basis.orthonormalized().inverse()).get_rotation_quaternion())
		if raised>=0.999 and reachable and raw.angle_to(desired)<0.04:
			var tip:=_world(hand)*tip_local
			if tip.distance_to(target)>10.0:
				_rotate(hand,Quaternion(gun_direction,(target-tip).normalized()))
	else:
		var aim := Quaternion(barrel,gun_direction)
		if raised > 0.0 and not _xi_rifle_up.is_zero_approx():
			# Roll the whole grip about the aimed barrel, in the suit's frame.
			var rifle_up := (aim * (_world(gun).basis * _xi_rifle_up)).slide(gun_direction).normalized()
			var body_up := by.slide(gun_direction).normalized()
			if rifle_up.dot(body_up) < 0.0: rifle_up = -rifle_up
			var roll := rifle_up.signed_angle_to(body_up, gun_direction)
			var correction := clampf(roll * 0.8, -deg_to_rad(25.0), deg_to_rad(25.0))
			aim = Quaternion(gun_direction, correction * smoothstep(0.0, 1.0, raised)) * aim
		_rotate(hand,aim)
	if penelope:
		if absf(response.y)>0.0001: _rotate(hand,Quaternion(bx,deg_to_rad(5.5)*response.y))
	elif recoil>0.0001: _rotate(hand,Quaternion(bx,deg_to_rad(4.0)*recoil))
	host._sync_gun_grip()
	sk.force_update_all_bone_transforms()
	result.transform = _world(gun)
	result.transform.origin = result.transform * tip_local
	result.forward = (_world(gun).basis*axis_local).normalized()
	# Penelope uses the solved rigid mesh axis, including wrist recoil.
	if aim_from_tip and not penelope and (target - result.transform.origin).length_squared() > 1.0: result.forward = (target - result.transform.origin).normalized()
	result.alignment_error = result.forward.angle_to(raw)
	result.valid = result.transform.origin.is_finite()
	result.raised = raised >= 0.999
	result.aim_limit = not reachable
	result.source = "visible rigid rifle mesh PCA endpoint / Weapon.R / final IK"
	return result
