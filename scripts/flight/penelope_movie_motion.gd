extends FormWeld
## Authored rigid-panel curves share the frame-end form-weld interface.
var _owner: WeakRef
var _tail := -1
const TailSegments := preload("res://scripts/flight/penelope_segmented_tail.gd")
var _segments:TailSegments
var _leg_bones: Array[int] = []
var _leg_base := {}
var _leg_written := {}
var _leg_origin := {}
var _leg_position_written := {}
# The movie knee is on the rear-facing thigh fairing in flight. The source
# locomotion knee is lower and farther forward. Offset in rig space, in
# skeleton units, from the stock Shin pivot to the flight joint.
const KNEE_OFFSET := Vector3(0.0,0.0812,0.1975)
# Imported ankle bones lie well above the deployed feet. Pivot the entire
# boot (toe, instep and heel) about the visible cuff in shin rest space.
const ANKLE_OFFSET := Vector3(0.0,0.1554,0.3646)
var _leg_rest := {}
var _leg_global_rest := {}
var _forward_time := 0.0
const THRUST_CONFIRM_S := 0.12
var _leg_pitch := 0.0
var _leg_speed := 0.0
var _leg_accel := Vector3.ZERO
const LEG_FILTER_S := 0.16
const LEG_SWEEP_RATE := 6.0
const LEG_RETURN_RATE := 4.8
const LEG_MAX_RATE := 1.65 # fraction of the full 86 degree sweep per second
var _fixed_head: Array[int] = []
var _tail_rest := Quaternion.IDENTITY
var _previous_basis := Basis.IDENTITY
var _previous_velocity := Vector3.ZERO
var _sampled := false
var _previous_hull_pitch := 0.0
var tail_angles := Vector3.ZERO
var mega_cannon = null # PenelopeMegaCannon, set by the Simulation player
var _tail_speed := Vector3.ZERO
var _tail_target := Vector3.ZERO
var _morph := 0.0
var _recess_model := false
var _vertical_pitch := 0.0
var _vertical_pitch_speed := 0.0
var _clip: Animation
var _channels: Array[Dictionary] = []
var _rotation_tracks := PackedInt32Array()
var _position_tracks := PackedInt32Array()
var _scale_tracks := PackedInt32Array()
var _rotation_indices := PackedInt32Array()
var _position_indices := PackedInt32Array()
var _scale_bones := PackedInt32Array()
var _normal_scale: Array[Vector3] = []
var _cruise_scale: Array[Vector3] = []
const TEST_MODEL := "res://assets/models/penelope_movie/penelope_recess_test.scn"
static func supports(body) -> bool:
	return body.profile != null and body.profile.model_path in ["res://assets/models/penelope_movie/penelope_movie_rigged.scn", TEST_MODEL]
static func bind(body) -> FormWeld:
	var result = load("res://scripts/flight/penelope_movie_motion.gd").new()
	result._skel = body._model_skel
	if not body.model_root.has_node("PenelopeDrive") and not body.get("jet_drive"): # 12-19: Arizeus flies on jets
		preload("res://scripts/flight/penelope_drive.gd").new().install(body)
	result._owner = weakref(body)
	result._recess_model = body.profile.model_path == TEST_MODEL
	for joint in ["Neck","Head"]:
		var idx:int = result._skel.find_bone(joint)
		if idx >= 0: result._fixed_head.append(idx)
	for joint in ["Thigh.L","Thigh.R","Shin.L","Shin.R","Foot.L","Foot.R"]:
		var bone: int = result._skel.find_bone(joint)
		result._leg_bones.append(bone)
		if bone >= 0:
			result._leg_rest[bone] = result._skel.get_bone_rest(bone)
			result._leg_global_rest[bone] = result._skel.get_bone_global_rest(bone).basis.orthonormalized()
	result._tail = result._skel.find_bone("TailStab")
	if result._tail >= 0:
		result._tail_rest = result._skel.get_bone_rest(result._tail).basis.orthonormalized().get_rotation_quaternion()
	result._clip = body.model_anim.player.get_animation("form_on")
	var bones: Dictionary = {}
	for track in result._clip.get_track_count():
		var path: NodePath = result._clip.track_get_path(track)
		if path.get_subname_count() != 1: continue
		var name := str(path.get_subname(0))
		if not name.begins_with("Movie_"): continue
		var bone: int = result._skel.find_bone(name)
		if bone >= 0:
			result._channels.append({"track":track,"bone":bone,"type":result._clip.track_get_type(track)})
			bones[bone] = true
	for bone: int in bones:
		result._idx.append(bone)
		result._normal.append(result._skel.get_bone_rest(bone).basis.orthonormalized().get_rotation_quaternion())
		result._cruise.append(result._normal[-1])
		result._normal_pos.append(result._skel.get_bone_rest(bone).origin)
		result._cruise_pos.append(result._normal_pos[-1])
	for channel: Dictionary in result._channels:
		var index: int = result._idx.find(channel["bone"])
		if channel["type"] == Animation.TYPE_ROTATION_3D:
			result._rotation_indices.append(index)
			result._rotation_tracks.append(channel["track"])
			result._normal[index] = result._clip.rotation_track_interpolate(channel["track"],0.0).normalized()
			result._cruise[index] = result._clip.rotation_track_interpolate(channel["track"],result._clip.length).normalized()
		elif channel["type"] == Animation.TYPE_POSITION_3D:
			result._position_indices.append(index)
			result._position_tracks.append(channel["track"])
			result._normal_pos[index] = result._clip.position_track_interpolate(channel["track"],0.0)
			result._cruise_pos[index] = result._clip.position_track_interpolate(channel["track"],result._clip.length)
		elif channel["type"] == Animation.TYPE_SCALE_3D:
			result._scale_bones.append(channel["bone"])
			result._scale_tracks.append(channel["track"])
			result._normal_scale.append(result._clip.scale_track_interpolate(channel["track"],0.0))
			result._cruise_scale.append(result._clip.scale_track_interpolate(channel["track"],result._clip.length))
	result._bind_cuffs()
	result._bind_tail_seats()
	result._segments=TailSegments.new()
	result._segments.bind(body.model_root,result._skel,result._tail,result._clip)
	return result
func weld(morph: float, _ancestors_ok := true) -> void:
	if not _skel_alive(): return
	_morph = clampf(morph,0.0,1.0)
	# After the mixer, always reapply authored channels. Only the two exact
	# endpoints can reuse the samples from bind(). Unkeyed axes stay untouched.
	if _morph == 0.0 or _morph == 1.0:
		var rotations := _cruise if _morph == 1.0 else _normal
		var positions := _cruise_pos if _morph == 1.0 else _normal_pos
		var scales := _cruise_scale if _morph == 1.0 else _normal_scale
		for i in _rotation_indices: _skel.set_bone_pose_rotation(_idx[i],rotations[i])
		for i in _position_indices: _skel.set_bone_pose_position(_idx[i],positions[i])
		for i in _scale_bones.size(): _skel.set_bone_pose_scale(_scale_bones[i],scales[i])
	else:
		var time := _morph*_clip.length
		for i in _rotation_tracks.size():
			_skel.set_bone_pose_rotation(_idx[_rotation_indices[i]], _clip.rotation_track_interpolate(_rotation_tracks[i],time).normalized())
		for i in _position_tracks.size():
			_skel.set_bone_pose_position(_idx[_position_indices[i]], _clip.position_track_interpolate(_position_tracks[i],time))
		for i in _scale_tracks.size():
			_skel.set_bone_pose_scale(_scale_bones[i], _clip.scale_track_interpolate(_scale_tracks[i],time))

	for joint in _fixed_head: _skel.reset_bone_pose(joint)
	_seat_tail_panels()
	_apply_tail()
	_apply_legs()
	if mega_cannon != null: mega_cannon.apply(_morph if _recess_model else 0.0) # 12-12 美术师: shoulder cannons aim after the mixer, like the tail

## Sample actual movement, rather than input: works for players, AI and cruise.
func step_motion(delta: float) -> void:
	var body = _owner.get_ref() if _owner != null else null
	if body == null or not _skel_alive() or _tail < 0: return
	var dt := clampf(delta, 0.0001, 0.05)
	var basis: Basis = body.global_basis.orthonormalized()
	var velocity: Vector3 = body.velocity
	var angular := Vector3.ZERO
	var acceleration := Vector3.ZERO
	var hull_pitch: float = body.model_pivot.rotation.x if body.model_pivot != null else 0.0
	var hull_rate := 0.0
	if _sampled:
		var change := (_previous_basis.inverse()*basis).get_rotation_quaternion()
		angular = change.get_axis()*change.get_angle()/dt
		acceleration = basis.inverse()*(velocity-_previous_velocity)/dt
		hull_rate = wrapf(hull_pitch-_previous_hull_pitch,-PI,PI)/dt
	_previous_hull_pitch = hull_pitch
	_previous_basis = basis
	_previous_velocity = velocity
	_sampled = true
	step_legs(acceleration,dt,body.alive)
	_tail_target = motion_target(body, angular, acceleration, basis.inverse()*velocity, hull_rate, _morph)
	if not body.alive: _tail_target = Vector3.ZERO
	var remaining := dt
	while remaining > 0.0:
		var h := minf(remaining, 1.0/120.0)
		_tail_speed += ((_tail_target-tail_angles)*90.0-_tail_speed*15.0)*h
		tail_angles += _tail_speed*h
		remaining -= h
	# Write after the mechanical form curves; repeated welds cannot accumulate.
	_seat_tail_panels()
	_apply_tail()

# Simulation provides filtered local acceleration; Classic samples it here.
func step_legs(acceleration:Vector3, delta:float, alive:bool) -> void:
	if _leg_bones.is_empty(): return
	if _segments: _segments.step(delta,tail_angles.x if alive else 0.0)
	# Filter signed force before mapping it to a pose. Alternating thrust
	# and braking should cancel instead of ratcheting the legs backwards.
	var force := acceleration.limit_length(215.0) if alive else Vector3.ZERO
	var dt := clampf(delta,0.0,0.05)
	while dt > 0.0:
		var h := minf(dt,1.0/120.0)
		_leg_accel = _leg_accel.lerp(force,1.0-exp(-h/LEG_FILTER_S))
		# Ignore brief thrust taps before committing to the rearward stroke.
		# Release through the same spring, never reset the displayed angle.
		if force.z < -20.0:
			_forward_time = minf(THRUST_CONFIRM_S, _forward_time+h)
		elif force.z > -10.0:
			_forward_time = 0.0
		var goal := smoothstep(20.0,175.0,-_leg_accel.z) if _forward_time >= THRUST_CONFIRM_S else 0.0
		goal -= 0.03*smoothstep(25.0,165.0,_leg_accel.z)
		goal += 0.035*clampf(-_leg_accel.y/200.0,-1.0,1.0)
		goal = clampf(goal,-0.1,1.0)
		# Critically damped with a slower settling stroke. Carry velocity
		# across direction changes and cap the angular speed of the shin.
		var rate := LEG_SWEEP_RATE if goal > _leg_pitch else LEG_RETURN_RATE
		_leg_speed += ((goal-_leg_pitch)*rate*rate-2.0*rate*_leg_speed)*h
		_leg_speed = clampf(_leg_speed,-LEG_MAX_RATE,LEG_MAX_RATE)
		_leg_pitch += _leg_speed*h
		dt -= h

# The outer knee shell was split across Thigh and Shin in the source rig.
# These panels are thigh children, but share their cut edges with the shin.
# Keep the authored form tracks and copy only the added cruise knee rotation.
const CUFF_PANELS := [[38, 92], [65, 73, 91, 160]]
var _cuffs: Array[PackedInt32Array] = []

func _bind_cuffs() -> void:
	for side in 2:
		var panels := PackedInt32Array()
		for part in CUFF_PANELS[side]:
			var bone := _skel.find_bone("Movie_tripo_part_%d" % part)
			if bone < 0 or _skel.get_bone_parent(bone) != _leg_bones[side]: continue
			# Both channels must be restored by weld() before each correction.
			var index := _idx.find(bone)
			if _position_indices.has(index) and _rotation_indices.has(index):
				panels.append(bone)
		_cuffs.append(panels)

func _rotate_cuff(side: int, pivot: Vector3, delta_basis: Basis) -> void:
	var rotation := delta_basis.get_rotation_quaternion()
	for panel in _cuffs[side]:
		var point := _skel.get_bone_pose_position(panel)
		_skel.set_bone_pose_position(panel, pivot + delta_basis * (point - pivot))
		_skel.set_bone_pose_rotation(panel, (rotation * _skel.get_bone_pose_rotation(panel)).normalized())


func _apply_legs() -> void:
	var weight := smoothstep(0.60,1.0,_morph)
	for i in _leg_bones.size():
		var bone := _leg_bones[i]
		if bone < 0: continue
		var current := _skel.get_bone_pose_rotation(bone)
		if not _leg_written.has(bone) or not current.is_equal_approx(_leg_written[bone]):
			_leg_base[bone] = current
		var base:Quaternion = _leg_base[bone]
		if i >= 2:
			var pos := _skel.get_bone_pose_position(bone)
			if not _leg_position_written.has(bone) or not pos.is_equal_approx(_leg_position_written[bone]):
				_leg_origin[bone] = pos
		if weight <= 0.0:
			if _leg_written.has(bone): _skel.set_bone_pose_rotation(bone,base)
			if _leg_position_written.has(bone):
				_skel.set_bone_pose_position(bone,_leg_origin[bone])
				_leg_position_written.erase(bone)
			_leg_written.erase(bone)
			continue
		# The authored cruise mesh already has its shins folded aft in
		# bind space. Drive absolute orientations so the locomotion clip
		# cannot keep folding them as speed builds. Keep the ankle welded.
		var bind_pose:Transform3D = _leg_rest[bone]
		var rest := bind_pose.basis.orthonormalized()
		var global_rest:Basis = _leg_global_rest[bone]
		var target := rest
		if i < 4:
			var swing := clampf(_leg_pitch,-0.1,1.0)
			# The movie thigh is already swept aft at rest. Tuck the shin
			# independently toward the nose, folding less under acceleration.
			var pitch := lerpf(-4.5,6.0,swing) if i<2 else lerpf(100.0,14.0,swing)
			var side := -1.0 if i%2==0 else 1.0
			var turn := Basis(Vector3.BACK,deg_to_rad(5.0*side))*Basis(Vector3.UP,deg_to_rad(10.0*side))
			var goal := turn*Basis(Vector3.RIGHT,deg_to_rad(pitch))*global_rest
			var parent := _skel.get_bone_parent(bone)
			target = _skel.get_bone_global_pose(parent).basis.orthonormalized().inverse()*goal
		else:
			var axis:=global_rest.inverse()*Vector3.RIGHT
			var extension:=deg_to_rad(lerpf(-26.0,0.0,clampf(_leg_pitch,0.0,1.0)))
			target=target*Basis(axis,extension)
		var pose := base.slerp(target.get_rotation_quaternion(),weight).normalized()
		if i>=2:
			# Rotate around the visible hinge without stretching either shell.
			# Compensate the actual interpolated angle, including transitions.
			var offset := global_rest.inverse()*(KNEE_OFFSET if i<4 else ANKLE_OFFSET)
			# A locomotion clip can also key translation. Anchor the hinge to
			# the rig in cruise, blending back to the live clip during unfolding.
			var origin:Vector3 = _leg_origin[bone].lerp(bind_pose.origin,weight)
			var initial := rest.slerp(Basis(base), 1.0 - weight)
			var pivot := origin + initial * offset
			var corrected := pivot - Basis(pose) * offset
			if i < 4:
				_rotate_cuff(i - 2, pivot, Basis(pose) * initial.inverse())
			_skel.set_bone_pose_position(bone,corrected)
			_leg_position_written[bone]=corrected
		_skel.set_bone_pose_rotation(bone,pose)
		_leg_written[bone]=pose

# Measured longitudinal offsets (metres) of the separate tail shells in
# form_on. Keep their tracks, but seat them at one root before tail pitch.
const TAIL_AFT_M := {0:4.577, 7:4.769, 37:4.258, 43:2.089, 81:2.259,
	99:4.813, 113:2.257, 125:2.173, 150:4.905}
var _tail_seats: Dictionary = {}

func _bind_tail_seats() -> void:
	if _tail < 0: return
	var to_local := _skel.get_bone_global_rest(_tail).basis.inverse()
	for part in TAIL_AFT_M:
		var bone := _skel.find_bone("Movie_tripo_part_%d" % part)
		if bone < 0 or _skel.get_bone_parent(bone) != _tail: continue
		if not _position_indices.has(_idx.find(bone)): continue
		_tail_seats[bone] = to_local * Vector3(0.0, -0.28, 1.18 - float(TAIL_AFT_M[part])) / 32.53

func _seat_tail_panels() -> void:
	# weld() has just restored the original keyed positions, including endpoints.
	var weight := smoothstep(0.0, 1.0, _morph)
	if weight == 0.0: return
	for bone: int in _tail_seats:
		var offset: Vector3 = _tail_seats[bone]
		_skel.set_bone_pose_position(bone, _skel.get_bone_pose_position(bone) + offset * weight)

func _apply_tail() -> void:
	if _tail < 0 or not _skel_alive(): return
	var parent := _skel.get_bone_parent(_tail)
	var parent_q := Quaternion.IDENTITY
	if parent >= 0:
		parent_q = _skel.get_bone_global_pose(parent).basis.orthonormalized().get_rotation_quaternion()
	# Root follows pitch only. Two distal joints lag separately.
	var cruise := smoothstep(0.55,1.0,_morph)
	if _segments: _segments.apply(cruise)
	var limit := lerpf(0.07,0.15,cruise)
	var deflection := Quaternion(Vector3.RIGHT,clampf(tail_angles.x*lerpf(0.28,0.62,cruise),-limit,limit))
	_skel.set_bone_pose_rotation(_tail, (parent_q.inverse()*deflection*parent_q*_tail_rest).normalized())

## Critically damped hull pitch keeps angular velocity continuous at boost end.
func step_vertical_pose(delta: float) -> float:
	var body = _owner.get_ref() if _owner != null else null
	if body == null: return 0.0
	var target := 0.0
	if body.alive and body._qb_timer > 0.0:
		var cruise := smoothstep(0.55,0.95,body.cruise_morph)
		var vertical: float = (body.global_basis.inverse()*body._qb_dir.normalized()).y
		if absf(vertical) >= 0.5:
			var elapsed: float = body.QB_TIME-body._qb_timer
			target = vertical*55.0*smoothstep(0.0,0.16,elapsed)*cruise
	var remaining := clampf(delta,0.0,0.05)
	while remaining > 0.0:
		var h := minf(remaining,1.0/120.0)
		_vertical_pitch_speed += ((target-_vertical_pitch)*100.0-_vertical_pitch_speed*20.0)*h
		_vertical_pitch_speed = clampf(_vertical_pitch_speed,-220.0,220.0)
		_vertical_pitch += _vertical_pitch_speed*h
		remaining -= h
	if absf(_vertical_pitch)<0.01 and absf(_vertical_pitch_speed)<0.05 and is_zero_approx(target):
		_vertical_pitch=0.0
		_vertical_pitch_speed=0.0
	return _vertical_pitch

## Distinct motion envelopes share one bounded mechanical tail joint.
static func motion_target(body, angular: Vector3, acceleration: Vector3, local_velocity: Vector3, hull_rate: float, morph: float) -> Vector3:
	var gain := lerpf(1.0, 0.86, morph)
	var side := clampf(local_velocity.x/maxf(local_velocity.length(),200.0),-1.0,1.0)
	var target := Vector3(
		clampf(-angular.x*0.17+acceleration.z*0.000065,-0.28,0.28)*gain,
		clampf(-angular.y*0.22-acceleration.x*0.000065,-0.34,0.34)*gain-side*0.08,
		clampf(-angular.z*0.12,-0.12,0.12)*gain-side*0.04)
	target.x -= clampf(acceleration.y*0.00010,-0.32,0.32)*lerpf(1.0,0.90,morph)
	# Follow the visible nose-up/dive gesture as well as physical turning.
	target.x -= clampf(hull_rate*0.025,-0.16,0.16)
	if body._qb_timer > 0.0:
		var local_dash: Vector3 = body.global_basis.inverse()*body._qb_dir.normalized()
		var elapsed: float = body.QB_TIME-body._qb_timer
		var vertical_weight := absf(local_dash.y)
		var rise := lerpf(0.06,0.14,vertical_weight)
		var fall := lerpf(0.10,0.18,vertical_weight)
		var envelope := smoothstep(0.0,rise,elapsed)*smoothstep(0.0,fall,body._qb_timer)
		target += Vector3(local_dash.z*0.14*gain-local_dash.y*0.48*lerpf(1.0,0.90,morph),-local_dash.x*0.35*gain,-local_dash.x*0.10*gain)*envelope
	# Small gun response; a heavy cut gets its own windup / slash / follow-through.
	target.x -= 0.045*clampf(1.0-body._gun_recoil_clock/0.18,0.0,1.0)
	if is_instance_valid(body.active_cannon): target.x -= 0.07
	if body.saber_active() or body._saber_visual_tail > 0.0:
		var style: Dictionary = body.SaberMotion.style(body.profile)
		var phase: Dictionary = body.SaberMotion._phase(body._saber_visual_clock,style)
		var keys := [Vector3.ZERO,Vector3(-0.07,0.16,-0.04),Vector3(0.11,-0.24,0.07),Vector3(0.04,-0.10,0.025),Vector3(0.02,-0.04,0.01),Vector3.ZERO]
		target += keys[phase.a].lerp(keys[phase.b],phase.blend)*gain
	# A shared elliptical limit stops diagonal motions from stacking excessively.
	var usage := Vector3(target.x/0.56,target.y/0.42,target.z/0.16).length()
	if usage > 1.0: target /= usage
	return target
