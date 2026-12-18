extends RefCounted
## RX-105 movie mesh only. Keep the original skin outside the launch and never
## edit a packed scene resource. All coordinates below are in rig units.
signal leg_fold_changed
const UNIT := 28.53067
const ARM_PARTS := [
	&"tripo_part_5", &"tripo_part_63", &"tripo_part_83", &"tripo_part_87",
	&"tripo_part_9", &"tripo_part_10", &"tripo_part_37",
	&"tripo_part_33_arm_preserved", &"tripo_part_40", &"tripo_part_24", &"tripo_part_65",
	&"tripo_part_59", &"tripo_part_34", &"tripo_part_60", &"tripo_part_68",
]
const UPPER_PARTS := [&"tripo_part_43", &"tripo_part_22"]
# Upper segments are calibrated in the aircraft frame. Lower segments stay
# relative to their parent, so the clip's individual recoil pulses propagate.
const AIM := {
	# Lift the elbows 4 degrees while retaining the shoulder spread.
	"UpperArm.L": Quaternion(-0.741339, 0.522690, -0.417409, 0.054606),
	"UpperArm.R": Quaternion(-0.741339, -0.522690, 0.417409, 0.054606),
	"Thigh.L": Quaternion(-0.19408, -0.42117, 0.82222, 0.32999),
	"Thigh.R": Quaternion(-0.19408, 0.42117, -0.82222, 0.32999),
}
const BEND := {
	# Compensate for the lift and yaw each launcher tip 12 degrees inboard.
	"LowerArm.L": Quaternion(-0.883577, -0.236402, 0.011290, 0.404078),
	"LowerArm.R": Quaternion(-0.883577, 0.236402, -0.011290, 0.404078),
	"Shin.L": Quaternion(0.78458, 0.18596, 0.44995, 0.38393),
	"Shin.R": Quaternion(0.78458, -0.18596, -0.44995, 0.38393),
}
# Visible outer ends of the folded gauntlets, in LowerArm space.
const ELBOW_PORTS := {
	"msl_arm_L": Vector3(0.03995, -0.13564, 0.09118),
	"msl_arm_R": Vector3(-0.04154, -0.14211, 0.10022),
}
const ELBOW_NORMAL := Vector3(-0.16654, -0.98418, 0.06052)
# Centre of the opening just above each lowered white cover, in shin space.
const KNEE_PORTS := {
	"L": Vector3(0.04672, -0.01893, -0.07302),
	"R": Vector3(-0.08382, -0.01055, -0.06368),
}

var body: Node3D
var skeleton: Skeleton3D
var _arms: Array[Dictionary] = []
var _knees: Array[Dictionary] = []
var _originals: Array[Dictionary] = []
var weight := Vector2.ZERO

func _init(player) -> void:
	body = player
	skeleton = player._model_skel
	# Each group uses the imported skeleton's common bind table. A private
	# copy isolates the two upper arm fairings from the mixed forearm surfaces.
	var lower: Skin
	var upper: Skin
	for m: MeshInstance3D in player.model_root.find_children("*", "MeshInstance3D", true, false):
		if not m.skin: continue
		if m.name in ARM_PARTS:
			if not lower: lower = m.skin.duplicate()
			_share(m, lower)
		elif m.name in UPPER_PARTS:
			if not upper: upper = m.skin.duplicate()
			_share(m, upper)
	if not lower or not upper: return
	for side in ["L", "R"]:
		var left: bool = side == "L"
		var sign_x := 1.0 if left else -1.0
		# Both shield stays, the hand and the gauntlet share one elbow frame.
		# The right arm was sculpted with the grip higher and further out.
		var elbow := Vector3(6.0, 19.15, 0.95) if left else Vector3(-7.25, 19.35, 1.42)
		var mount := Basis(Quaternion(0.94666, 0.04780*sign_x, 0.31681*sign_x, 0.03433).normalized())
		var forearm := Transform3D(mount, -(mount * (elbow / UNIT)))
		var parent := skeleton.find_bone("LowerArm." + side)
		var upper_id := skeleton.find_bone("UpperArm." + side)
		var first := _arms.size()
		for prefix in ["UpperArm.", "LowerArm.", "Hand.", "Weapon."]:
			if left and prefix == "Weapon.": continue
			_add_arm(lower, prefix+side, parent, forearm, elbow / UNIT)
		for i in range(first, _arms.size()):
			_arms[i].upper = upper_id
			_arms[i].shell = _arms[first].rest
			_arms[i].held = Transform3D(Basis(BEND["LowerArm."+side].normalized()),
				skeleton.get_bone_pose_position(parent)) * forearm
		var center := Vector3(2.62, 18.25, 1.70) if left else Vector3(-3.98, 18.25, 1.7)
		var facing := Basis(Quaternion(0.35046*sign_x, 0.0, -0.93658, 0.0).normalized())
		var bracket := Transform3D(facing, Vector3(0.0, 2.78, 0.0) / UNIT - facing * (center / UNIT))
		_add_arm(upper, "UpperArm."+side, skeleton.find_bone("UpperArm."+side), bracket, center / UNIT)

func _share(mesh: MeshInstance3D, skin: Skin) -> void:
	_originals.append({"node": mesh, "original": mesh.skin, "skin": skin})
	mesh.skin = skin

func _add_arm(skin: Skin, bone: String, parent: int, target: Transform3D, pivot: Vector3) -> void:
	var index := skeleton.find_bone(bone)
	if index < 0 or parent < 0: return
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == StringName(bone) or (skin.get_bind_name(i) == &"" and skin.get_bind_bone(i) == index):
			_arms.append({"skin":skin, "slot":i, "source":index, "parent":parent,
				"rest":skin.get_bind_pose(i), "target":target, "pivot":pivot})
			return

# Material 4 contains the thigh, kneecap and shin in a single indexed surface.
# Split only the vertices shared across the narrow hinge. Every original face,
# UV, normal, weight and material stays intact. Run once at load, never in combat.
func bind_knee(data: Array, skin: Skin, left: bool) -> void:
	var v: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var triangles: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	if ids.size() != 4*v.size() or triangles.is_empty(): return
	var side := "L" if left else "R"
	var thigh := skeleton.find_bone("Thigh."+side)
	var shin := skeleton.find_bone("Shin."+side)
	if thigh < 0 or shin < 0: return
	var cover := PackedByteArray()
	var count_before_split := v.size()
	cover.resize(count_before_split)
	for i in v.size():
		var p := v[i]
		# The back edge slopes up from the knee axle to the thigh spar.
		if p.y > 0.312 and p.z > maxf(0.069, 0.095 + (p.y - 0.488)*0.33): cover[i] = 1
	var border := {}
	for i in range(0, triangles.size(), 3):
		var count := cover[triangles[i]] + cover[triangles[i+1]] + cover[triangles[i+2]]
		if count == 0 or count == 3: continue
		# Leave the connecting strips on the fixed side of the hinge.
		for j in range(i, i+3):
			var index := triangles[j]
			if cover[index] == 0: continue
			if not border.has(index): border[index] = v.size() + border.size()
			triangles[j] = border[index]
	data[Mesh.ARRAY_INDEX] = triangles
	for channel in Mesh.ARRAY_INDEX:
		if data[channel] == null: continue
		var values = data[channel]
		var stride := int(values.size() / count_before_split)
		for index: int in border:
			for j in stride: values.append(values[index*stride+j])
		data[channel] = values
	ids = data[Mesh.ARRAY_BONES]
	var sign_x := 1.0 if left else -1.0
	var hinge := Transform3D(Basis(Quaternion(0.058, 0.01102*sign_x, 0.01553*sign_x, 0.99813).normalized()),
		Vector3(0.01890*sign_x, 0.10941, 0.0008))
	var rest_shin := skin.get_bind_pose(ids[1])
	var target := hinge * rest_shin
	var start := skin.get_bind_count()
	for j in 2:
		var source := ids[j]
		var rest := skin.get_bind_pose(source)
		var bone := thigh if j == 0 else shin
		skin.add_named_bind(skeleton.get_bone_name(bone), rest)
		_knees.append({"skin":skin, "slot":start+j, "source":bone, "parent":shin,
			"rest":rest, "target":target, "pivot":rest_shin.affine_inverse().origin})
	for i in count_before_split:
		if not cover[i]: continue
		ids[i*4] = start
		ids[i*4+1] = start+1
	data[Mesh.ARRAY_BONES] = ids

# The imported shell uses both arm bones and the shield uses only the lower
# one. Read their pre-salvo offsets before the modifier bends the elbow.
func prepare(arms: float) -> void:
	if arms <= 0.0 or arms >= 1.0: return
	for m in _arms:
		if not m.has("upper"): continue
		var start: Transform3D = skeleton.get_bone_global_pose(m.upper).affine_inverse() * skeleton.get_bone_global_pose(m.source) * m.rest
		var common := _around(m.shell, m.held, arms, m.pivot)
		var offset: Transform3D = m.shell.affine_inverse() * start
		m.transition = common * _around(offset, Transform3D.IDENTITY, smoothstep(0.0, 0.35, arms), m.pivot)

func _around(a: Transform3D, b: Transform3D, w: float, pivot: Vector3) -> Transform3D:
	var result := a.interpolate_with(b, w)
	result.origin = (a*pivot).lerp(b*pivot, w) - result.basis*pivot
	return result

func apply(arms: float, legs: float) -> void:
	if arms > 0.0 or weight.x > 0.0: _move(_arms, arms)
	if legs > 0.0 or weight.y > 0.0: _move(_knees, legs)
	var moved := not is_equal_approx(legs, weight.y)
	weight = Vector2(arms, legs)
	if moved: leg_fold_changed.emit()

func _move(mounts: Array[Dictionary], w: float) -> void:
	for m in mounts:
		var skin: Skin = m.skin
		var pose: Transform3D = m.rest
		if w > 0.0 and w < 1.0 and m.has("upper"):
			pose = skeleton.get_bone_global_pose(m.source).affine_inverse() * skeleton.get_bone_global_pose(m.upper) * m.transition
		elif w > 0.0:
			var target: Transform3D = m.target
			if m.source != m.parent:
				target = skeleton.get_bone_global_pose(m.source).affine_inverse() * skeleton.get_bone_global_pose(m.parent) * target
			pose = _around(m.rest, target, w, m.pivot) if w < 1.0 else target
		if not skin.get_bind_pose(m.slot).is_equal_approx(pose): skin.set_bind_pose(m.slot, pose)

func detach() -> void:
	for entry in _originals:
		if is_instance_valid(entry.node) and entry.node.skin == entry.skin:
			entry.node.skin = entry.original
	_originals.clear()
	_arms.clear()
	_knees.clear()
