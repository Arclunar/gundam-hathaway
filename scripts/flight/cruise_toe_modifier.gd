class_name CruiseToeModifier
extends SkeletonModifier3D
## F11: point Xi's feet/toes in cruise (docs/references/motion/f11_cruise_toe_point.md).
## Rotation-only override of Foot.L/R + Toe.L/R toward the GLB pose, weight = smoothstep(cruise_morph).

const GLB := "res://assets/animation/xi/xi_cruise_toe_point.glb"
const BONES := ["Foot.L", "Foot.R", "Toe.L", "Toe.R"]

var morph := 0.0
var _idx := PackedInt32Array()
var _target: Array[Quaternion] = []
## Rotation actually written last modification pass (what renders), keyed by bone name; for tests.
var last_written := {}

static func setup(skel: Skeleton3D) -> CruiseToeModifier:
	if skel == null or not ResourceLoader.exists(GLB):
		return null
	var tmp := (load(GLB) as PackedScene).instantiate()
	var ap := ModelAnimator.find_player(tmp)
	var a: Animation = ap.get_animation("cruise_toe_point") if ap != null and ap.has_animation("cruise_toe_point") else null
	var m := CruiseToeModifier.new()
	m.name = "CruiseToeModifier"
	if a != null:
		for tr in a.get_track_count():
			if a.track_get_type(tr) != Animation.TYPE_ROTATION_3D:
				continue
			var p: NodePath = a.track_get_path(tr)
			var bone := str(p.get_subname(0)) if p.get_subname_count() > 0 else ""
			var bi := skel.find_bone(bone)
			if bone in BONES and bi >= 0:
				m._idx.append(bi)
				m._target.append(a.rotation_track_interpolate(tr, 0.0))
	tmp.free()
	if m._idx.is_empty():
		push_warning("CruiseToeModifier: %s 没有可用的脚部旋转轨，跳过" % GLB)
		m.free()
		return null
	return m

func target_of(bone: String) -> Quaternion:
	var skel := get_skeleton()
	var i := _idx.find(skel.find_bone(bone)) if skel != null else -1
	return _target[i] if i >= 0 else Quaternion.IDENTITY

func _process_modification() -> void:
	var skel := get_skeleton()
	var w := smoothstep(0.0, 1.0, clampf(morph, 0.0, 1.0))
	if skel == null or w < 0.0001: # cruise_morph can settle at a float-noise residue above 0
		last_written.clear()
		return
	for i in _idx.size():
		var q := skel.get_bone_pose_rotation(_idx[i]).slerp(_target[i], w)
		skel.set_bone_pose_rotation(_idx[i], q)
		last_written[skel.get_bone_name(_idx[i])] = q
