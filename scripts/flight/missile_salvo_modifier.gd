class_name MissileSalvoModifier
extends SkeletonModifier3D
## R6 / F14: Xi full-salvo pose (docs/references/motion/r6_missile_salvo.md), same pattern as CruiseToeModifier.
## pose = current.slerp(clip(t), w(t)); arms and legs+Chest have their own envelopes; rotation only.
## Sits after the weapon_pose arm IK (modifiers run after direct pose writes), so it owns the right arm for 1.25 s.
## Also carries the Space+F single-shot Thigh kick (1.5 deg back, 10 ms in, 40 ms out).

const GLB := "res://assets/animation/xi/xi_msl_salvo.glb"
const CLIP := "msl_salvo"
const LENGTH := 1.25
const FIRST_SHOT_S := 0.24
const HOLD_END := 0.90
const ARM_BONES := ["UpperArm.L", "UpperArm.R", "LowerArm.L", "LowerArm.R"]
const LEG_BONES := ["Thigh.L", "Thigh.R", "Shin.L", "Shin.R"]
## R7-C single shot (Space+F): only one group folds (legs = knee slots, arms = elbow fallback), no Chest.
const SINGLE_POSE_T := 0.6 # clip hold-segment time used as the folded pose
const SINGLE_OPEN_S := 0.12
const SINGLE_CLOSE_S := 0.3
const SINGLE_HOLD_S := 0.25 # > the 0.2 s stream interval, so a held stream stays folded
const KICK_DEG := 1.5
const KICK_IN := 0.01
const KICK_OUT := 0.04

var t := -1.0 # clip time; < 0 = idle
var _anim: Animation
var _tracks: Array = [] # [track, bone_idx, is_arm]
## Rotation written last pass, keyed by bone name; for tests.
var last_written := {}
var last_t := -1.0 # clip time of that pass
var _kicks: Array = [] # [thigh bone_idx, age_s, back_dir in skeleton space]
## Skeleton-space global poses of `watch` bones as left by this modifier (get_bone_global_pose outside the
## modification pass returns the un-modified pose, ~3.6 m off on Shin.L mid-salvo). bone_idx -> Transform3D.
var watch: Array = []
var posed := {}
var single_w := 0.0 # 0..1 linear fold progress of the single-shot group
var single_legs := true
var _single_hold := 0.0

static func setup(skel: Skeleton3D) -> MissileSalvoModifier:
	if skel == null or not ResourceLoader.exists(GLB):
		return null
	var tmp := (load(GLB) as PackedScene).instantiate()
	var ap := ModelAnimator.find_player(tmp)
	var a: Animation = ap.get_animation(CLIP) if ap != null and ap.has_animation(CLIP) else null
	tmp.free()
	var m := MissileSalvoModifier.new()
	m.name = "MissileSalvoModifier"
	if a != null:
		m._anim = a
		for tr in a.get_track_count():
			if a.track_get_type(tr) != Animation.TYPE_ROTATION_3D: continue
			var p: NodePath = a.track_get_path(tr)
			var bone := str(p.get_subname(0)) if p.get_subname_count() > 0 else ""
			var bi := skel.find_bone(bone)
			if bi >= 0: m._tracks.append([tr, bi, bone in ARM_BONES])
	if m._tracks.is_empty():
		push_warning("MissileSalvoModifier: %s 没有可用的旋转轨，跳过" % GLB)
		m.free()
		return null
	return m

func play() -> void:
	t = 0.0

## Melee / shield / stagger: skip to the retract segment (smooth, never a pop).
func interrupt() -> void:
	if t >= 0.0 and t < HOLD_END: t = HOLD_END

func active() -> bool:
	return t >= 0.0

## Space+F: fold (or keep folded) the legs or the arms; fire once single_ready().
func single(legs: bool) -> void:
	if legs != single_legs and single_w > 0.0: single_w = 0.0 # switching group: restart that group's fold
	single_legs = legs
	_single_hold = SINGLE_HOLD_S

func single_ready() -> bool:
	return single_w >= 1.0

func advance(dt: float) -> void:
	if t >= 0.0:
		t += dt
		if t >= LENGTH: t = -1.0
	if _single_hold > 0.0:
		_single_hold -= dt
		single_w = minf(single_w + dt / SINGLE_OPEN_S, 1.0)
	else:
		single_w = maxf(single_w - dt / SINGLE_CLOSE_S, 0.0)
	for k in _kicks: k[1] += dt
	_kicks = _kicks.filter(func(k): return k[1] < KICK_IN + KICK_OUT)

## Single shot: kick `thigh` so the knee end moves toward `back_world` (body +Z in world space).
func kick(thigh: String, back_world: Vector3) -> void:
	var skel := get_skeleton()
	var bi := skel.find_bone(thigh) if skel != null else -1
	if bi >= 0: _kicks.append([bi, 0.0, (skel.global_basis.inverse() * back_world).normalized()])

static func ease_in_w(time: float, start: float, rise: float) -> float:
	if time < 0.0 or time >= LENGTH: return 0.0
	if time < start: return 0.0
	if time < start + rise: return 1.0 - pow(1.0 - (time - start) / rise, 3.0)
	if time <= HOLD_END: return 1.0
	return 1.0 - smoothstep(HOLD_END, LENGTH, time)

static func arm_w(time: float) -> float:
	return ease_in_w(time, 0.0, 0.19)

static func leg_w(time: float) -> float:
	return ease_in_w(time, 0.03, 0.19)

## Skeleton-space basis of `bone` with the clip at `time` at full weight and every other bone at rest.
func posed_global_basis(bone: int, time: float) -> Basis:
	var skel := get_skeleton()
	var chain: Array = []
	var b := bone
	while b >= 0:
		chain.push_front(b)
		b = skel.get_bone_parent(b)
	var g := Basis.IDENTITY
	for bi in chain:
		var q: Quaternion = skel.get_bone_rest(bi).basis.get_rotation_quaternion()
		for tr in _tracks:
			if tr[1] == bi: q = _anim.rotation_track_interpolate(tr[0], time)
		g = g * Basis(q)
	return g

func clip_rotation(bone: String, time: float) -> Quaternion:
	var skel := get_skeleton()
	for tr in _tracks:
		if skel.get_bone_name(tr[1]) == bone: return _anim.rotation_track_interpolate(tr[0], time)
	return Quaternion.IDENTITY

func _process_modification() -> void:
	var skel := get_skeleton()
	last_written.clear()
	last_t = t
	if skel == null: return
	if t >= 0.0:
		var wa := arm_w(t)
		var wl := leg_w(t)
		for tr in _tracks:
			var w: float = wa if tr[2] else wl
			if w <= 0.0: continue
			var q := skel.get_bone_pose_rotation(tr[1]).slerp(_anim.rotation_track_interpolate(tr[0], t), w)
			skel.set_bone_pose_rotation(tr[1], q)
			last_written[skel.get_bone_name(tr[1])] = q
	elif single_w > 0.0:
		var w := 1.0 - pow(1.0 - single_w, 3.0) if _single_hold > 0.0 else smoothstep(0.0, 1.0, single_w)
		var group: Array = LEG_BONES if single_legs else ARM_BONES
		for tr in _tracks:
			var bn := skel.get_bone_name(tr[1])
			if bn not in group: continue
			var q := skel.get_bone_pose_rotation(tr[1]).slerp(_anim.rotation_track_interpolate(tr[0], SINGLE_POSE_T), w)
			skel.set_bone_pose_rotation(tr[1], q)
			last_written[bn] = q
	for k in _kicks:
		var age: float = k[1]
		var e := age / KICK_IN if age < KICK_IN else 1.0 - smoothstep(0.0, KICK_OUT, age - KICK_IN)
		_kick_bone(skel, k[0], k[2], deg_to_rad(KICK_DEG) * e)
	for bi in watch: posed[bi] = skel.get_bone_global_pose(bi)

## Rotate `bone` in skeleton space so its child end swings toward `back` by `angle`.
func _kick_bone(skel: Skeleton3D, bone: int, back: Vector3, angle: float) -> void:
	var g := skel.get_bone_global_pose(bone)
	var limb := g.basis.y.normalized() # Godot/Blender bones point along +Y
	var axis := limb.cross(back)
	if axis.length_squared() < 1e-6 or angle <= 0.0: return
	var wanted := Basis(axis.normalized(), angle) * g.basis
	var parent := skel.get_bone_parent(bone)
	var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	var q := (pb.inverse() * wanted).orthonormalized().get_rotation_quaternion()
	skel.set_bone_pose_rotation(bone, q)
	last_written[skel.get_bone_name(bone)] = q
