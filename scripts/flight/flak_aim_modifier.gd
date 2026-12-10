class_name FlakAimModifier
extends SkeletonModifier3D
## 12-10 user (Xi key 1): left-arm flak aim (docs/references/motion/flak_aim.md, xi_flak_aim.glb).
## Same pattern as MissileSalvoModifier: pose = current.slerp(clip(t), w(t)); raise 0-0.15 s ease-out,
## fire at FIRE_T, hold to 0.40 s, lower 0.40-0.80 s smoothstep. Then UpperArm.L is turned (<= AIM_MAX_DEG)
## so the shield-bottom muzzle points at `aim_world`.
const GLB := "res://assets/animation/xi/xi_flak_aim.glb"
const CLIP := "flak_aim"
const LENGTH := 0.80
const FIRE_T := 0.15
const HOLD_END := 0.40
const AIM_MAX_DEG := 35.0
const EXIT_LOCAL := Vector3(0.08875, 0.24295, 0.09005) # LowerArm.L bone-local, shield bottom centre
const DIR_LOCAL := Vector3(-0.1039, 0.9940, -0.0339)

var t := -1.0
var aim_world := Vector3.ZERO
var _anim: Animation
var _tracks: Array = [] # [track, bone_idx]
var _upper := -1
var _lower := -1
var lower_pose := Transform3D() # skeleton-space LowerArm.L as left by this modifier

static func setup(skel: Skeleton3D) -> FlakAimModifier:
	if skel == null or not ResourceLoader.exists(GLB): return null
	var tmp := (load(GLB) as PackedScene).instantiate()
	var ap := ModelAnimator.find_player(tmp)
	var a: Animation = ap.get_animation(CLIP) if ap != null and ap.has_animation(CLIP) else null
	tmp.free()
	var m := FlakAimModifier.new()
	m.name = "FlakAimModifier"
	m._upper = skel.find_bone("UpperArm.L")
	m._lower = skel.find_bone("LowerArm.L")
	if a != null:
		m._anim = a
		for tr in a.get_track_count():
			if a.track_get_type(tr) != Animation.TYPE_ROTATION_3D: continue
			var p: NodePath = a.track_get_path(tr)
			var bi := skel.find_bone(str(p.get_subname(0)) if p.get_subname_count() > 0 else "")
			if bi >= 0: m._tracks.append([tr, bi])
	if m._tracks.is_empty() or m._upper < 0 or m._lower < 0:
		push_warning("FlakAimModifier: %s unusable, skipped" % GLB)
		m.free()
		return null
	return m

func play(at: Vector3) -> void:
	aim_world = at
	t = 0.0

func active() -> bool:
	return t >= 0.0

## Advances; true on the frame the clip crosses FIRE_T (launch now).
func advance(dt: float) -> bool:
	if t < 0.0: return false
	var before := t
	t += dt
	if t >= LENGTH: t = -1.0
	return before < FIRE_T and (t >= FIRE_T or t < 0.0)

static func weight(time: float) -> float:
	if time < 0.0 or time >= LENGTH: return 0.0
	if time < FIRE_T: return 1.0 - pow(1.0 - time / FIRE_T, 3.0)
	if time <= HOLD_END: return 1.0
	return 1.0 - smoothstep(HOLD_END, LENGTH, time)

## World-space muzzle and launch direction from the pose written last pass.
func muzzle_world() -> Vector3:
	return get_skeleton().global_transform * (lower_pose.origin + lower_pose.basis * EXIT_LOCAL)

func dir_world() -> Vector3:
	return (get_skeleton().global_basis * (lower_pose.basis * DIR_LOCAL)).normalized()

func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or t < 0.0: return
	var w := weight(t)
	for tr in _tracks:
		skel.set_bone_pose_rotation(tr[1], skel.get_bone_pose_rotation(tr[1]).slerp(_anim.rotation_track_interpolate(tr[0], t), w))
	# Aim: turn the whole arm about the shoulder so the muzzle axis points at aim_world (clamped).
	var lp := skel.get_bone_global_pose(_lower)
	var cur := (lp.basis * DIR_LOCAL).normalized()
	var want := (skel.global_transform.affine_inverse() * aim_world - (lp.origin + lp.basis * EXIT_LOCAL)).normalized()
	var axis := cur.cross(want)
	if axis.length_squared() > 1e-8 and w > 0.0:
		var ang := minf(cur.angle_to(want), deg_to_rad(AIM_MAX_DEG)) * w
		var ug := skel.get_bone_global_pose(_upper)
		var parent := skel.get_bone_parent(_upper)
		var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
		skel.set_bone_pose_rotation(_upper, (pb.inverse() * (Basis(axis.normalized(), ang) * ug.basis)).orthonormalized().get_rotation_quaternion())
	lower_pose = skel.get_bone_global_pose(_lower)
