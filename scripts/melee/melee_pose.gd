class_name MeleePose
extends SkeletonModifier3D
## MEL-001: torso + left arm + legs of a fighting suit, solved after its animation. In a bind the hand is placed so the
## blade really passes through the shared contact point, whatever the size of the two suits. Visual only.
const Moves := preload("res://scripts/melee/melee_moves.gd")
var body
var weight := 0.0
var pose: Dictionary = Moves.REST
var contact := Vector3.ZERO # world
var contact_w := 0.0
var strain := 0.0 # 0..1: being overpowered in a bind
var slip := 0.0 # 0..1: the stance gives way for a moment
var _stand := {} # small suits: leg bone -> [rest basis, rest direction to the next joint], body frame
var line := Vector3.UP # blade line in a bind, body frame
var _bones := {}
var _grip_rest := Transform3D() # hand_L seen from Hand.L
## The movie rigs' elbow and wrist bones lie 2-4 m off the visible joints, so turning a bone throws the fist off the
## arm. Everything below turns about the joints of the mesh instead (bone-local points, measured at bind).
var _elbow_up := Vector3.ZERO # seen from UpperArm.L
var _elbow_low := Vector3.ZERO # seen from LowerArm.L
var _wrist_low := Vector3.ZERO
var _wrist_hand := Vector3.ZERO # seen from Hand.L
var _grip := Vector3.ZERO # fist centre, seen from Hand.L
var _fist_axis := Vector3.FORWARD # way a held saber points, seen from Hand.L
var blade_dir := Vector3.FORWARD # world, final
var palm := Vector3.ZERO # world, final
## Own blade: FlightBody hides `_blade` every tick on Gustav / Messer unless its Classic "slash" clip plays.
var blade: Node3D # null while it is out
var _saber: Node3D # built once per suit
static var _fists := {} # model path -> fist centre; measuring reads every mesh back
var swinging := false # draw the after-image of the cut
var _trail: MeshInstance3D
static var _trail_mat: StandardMaterial3D
var _clock := 0.0 # game time, so recordings and slow motion keep the length
var _marks: Array = [] # [seconds, palm seen from the suit, blade direction]
const TRAIL_S := 0.09
const TRAIL_STEPS := 5

static func knows(unit) -> bool:
	return _fists.has(unit.profile.model_path)

## Nothing to draw any more: costs nothing until the blade is lit again. False while the after-image still fades.
func rest() -> bool:
	if not _marks.is_empty() or blade != null: return false
	active = false
	set_process(false)
	return true

static func attach(unit) -> MeleePose:
	var sk: Skeleton3D = unit._model_skel
	if sk == null: return null
	var m := MeleePose.new()
	for n in ["Hips", "Spine", "Chest", "UpperArm.L", "LowerArm.L", "Hand.L", "hand_L", "UpperArm.R", "LowerArm.R", "Thigh.L", "Thigh.R", "Shin.L", "Shin.R", "Foot.L", "Foot.R", "Neck", "hand_R"]:
		m._bones[n] = sk.find_bone(n)
	if mini(mini(m._bones["UpperArm.L"], m._bones["LowerArm.L"]), mini(m._bones["Hand.L"], m._bones["hand_L"])) < 0:
		push_warning("MeleePose: no left arm on %s" % unit.name)
		m.free()
		return null
	m.name = "MeleePose"
	m.body = unit
	var root: Transform3D = unit.model_pivot.global_transform.affine_inverse() * sk.global_transform # without the flight tilt: a suit may be dressed in mid-turn
	var rest_up := root * sk.get_bone_global_rest(m._bones["UpperArm.L"])
	var rest_low := root * sk.get_bone_global_rest(m._bones["LowerArm.L"])
	var rest_hand := root * sk.get_bone_global_rest(m._bones["Hand.L"])
	m._grip_rest = rest_hand.affine_inverse() * (root * sk.get_bone_global_rest(m._bones["hand_L"]))
	var key: String = unit.profile.model_path
	if not _fists.has(key): _fists[key] = _fist_centre(unit, sk, root, m._bones["LowerArm.L"], [m._bones["Hand.L"], m._bones["hand_L"]], rest_hand.origin)
	var fist: Vector3 = _fists[key]
	var arm := fist - rest_up.origin
	var t := (rest_low.origin - rest_up.origin).dot(arm) / maxf(arm.length_squared(), 0.01)
	var elbow := rest_low.origin if t > 0.1 and t < 0.7 else rest_up.origin + arm * 0.5
	var wrist := fist + (elbow - fist).limit_length(unit.profile.target_height * 0.035)
	m._elbow_up = rest_up.affine_inverse() * elbow
	m._elbow_low = rest_low.affine_inverse() * elbow
	m._wrist_low = rest_low.affine_inverse() * wrist
	m._wrist_hand = rest_hand.affine_inverse() * wrist
	m._grip = rest_hand.affine_inverse() * fist
	m._fist_axis = (rest_hand.basis.inverse() * Vector3.FORWARD).normalized()
	for side in ["L", "R"]:
		for pair in [["Thigh.", "Shin."], ["Shin.", "Foot."], ["Foot.", ""]]:
			var bone: int = m._bones[pair[0] + side]
			if bone < 0: continue
			var at := root * sk.get_bone_global_rest(bone)
			var next: int = m._bones[pair[1] + side] if pair[1] != "" else -1
			m._stand[pair[0] + side] = [at.basis.orthonormalized(), ((root * sk.get_bone_global_rest(next)).origin - at.origin).normalized() if next >= 0 else Vector3.DOWN]
	sk.add_child(m)
	m._build()
	return m

## Middle of the hand's own parts at bind, body frame; shields and gauntlet plates on the same bones are too big to count.
static func _fist_centre(unit, sk: Skeleton3D, root: Transform3D, forearm: int, hands: Array, fallback: Vector3) -> Vector3:
	var sum := Vector3.ZERO
	var total := 0.0
	for mi: MeshInstance3D in unit.model_root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.skin == null or mi.mesh.get_surface_count() == 0: continue
		var arrays := mi.mesh.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_BONES].is_empty(): continue
		var slot := 0
		for k in arrays[Mesh.ARRAY_BONES].size() / arrays[Mesh.ARRAY_VERTEX].size():
			if arrays[Mesh.ARRAY_WEIGHTS][k] > arrays[Mesh.ARRAY_WEIGHTS][slot]: slot = k
		var bind: int = arrays[Mesh.ARRAY_BONES][slot]
		var bone := mi.skin.get_bind_bone(bind)
		if bone < 0: bone = sk.find_bone(str(mi.skin.get_bind_name(bind)))
		var up := bone
		while up >= 0 and up not in hands and up != forearm: up = sk.get_bone_parent(up)
		if up not in hands: continue
		var box: AABB = (root * sk.get_bone_global_rest(bone) * mi.skin.get_bind_pose(bind)) * mi.mesh.get_aabb()
		if box.get_longest_axis_size() > unit.profile.target_height * 0.1: continue
		var amount := box.get_volume()
		sum += box.get_center() * amount
		total += amount
	return sum / total if total > 0.0 else fallback

func light(on: bool) -> void:
	if on:
		active = true
		set_process(true)
	if on and blade == null:
		blade = _saber
		blade.ignite(true)
		blade.global_position = palm if weight > 0.0 else body.global_position
	elif not on and blade != null:
		blade.ignite(false)
		blade = null

func _build() -> void:
	var p: SuitProfile = body.profile
	var rear: float = p.saber_blade_rear if p.saber_double else 0.0
	_saber = preload("res://scripts/melee/beam_saber.gd").make(p.saber_blade_front, rear, FX.saber_tint_of(p.saber_beam_color))
	_saber.top_level = true
	_saber.ignite(false)
	body.add_child(_saber)
	_trail = trail()
	body.add_child(_trail)

static func trail() -> MeshInstance3D:
	if _trail_mat == null:
		_trail_mat = StandardMaterial3D.new()
		_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_trail_mat.vertex_color_use_as_albedo = true
	var t := MeshInstance3D.new()
	t.mesh = ImmediateMesh.new()
	t.top_level = true
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.material_override = _trail_mat
	return t

func _process(delta: float) -> void:
	_clock += delta
	while not _marks.is_empty() and _clock - _marks[0][0] > TRAIL_S: _marks.pop_front()
	if not swinging or _marks.is_empty(): _draw_trail() # else after the pose of this frame, or it hangs one frame behind the blade

func _draw_trail() -> void:
	var mesh := _trail.mesh as ImmediateMesh
	if mesh.get_surface_count() > 0: mesh.clear_surfaces()
	if _marks.size() < 2: return
	var here: Vector3 = body.global_position # marks ride along with the suit
	var tint := FX.saber_tint_of(body.profile.saber_beam_color)
	var length: float = body.profile.saber_blade_front
	# soft on both edges: nothing at the grip, brightest near the tip, nothing again just past it
	for band in [[2.0, length * 0.8, 0.0, 1.0], [length * 0.8, length + 1.0, 1.0, 0.0]]:
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in _marks.size() - 1:
			for k in TRAIL_STEPS + int(i == _marks.size() - 2): # an arc between two frames, not a flat slab
				var t := float(k) / TRAIL_STEPS
				var a := 0.32 * pow(clampf(1.0 - (_clock - lerpf(_marks[i][0], _marks[i + 1][0], t)) / TRAIL_S, 0.0, 1.0), 2.0)
				var palm_at: Vector3 = here + (_marks[i][1] as Vector3).lerp(_marks[i + 1][1], t)
				var dir: Vector3 = (_marks[i][2] as Vector3).slerp(_marks[i + 1][2], t)
				mesh.surface_set_color(Color(tint, a * band[2]))
				mesh.surface_add_vertex(palm_at + dir * band[0])
				mesh.surface_set_color(Color(tint, a * band[3]))
				mesh.surface_add_vertex(palm_at + dir * band[1])
		mesh.surface_end()

func _world(sk: Skeleton3D, bone: int) -> Transform3D:
	return sk.global_transform * sk.get_bone_global_pose(bone)

func _turn(sk: Skeleton3D, bone: int, by: Quaternion) -> void:
	if bone < 0: return
	var parent := sk.get_bone_parent(bone)
	var pb := _world(sk, parent).basis if parent >= 0 else sk.global_basis
	sk.set_bone_pose_rotation(bone, (pb.inverse() * (Basis(by) * _world(sk, bone).basis)).orthonormalized().get_rotation_quaternion())

## Turns a bone by `by` (world) and puts its own point `pivot` on `at` (world).
func _swing(sk: Skeleton3D, bone: int, by: Quaternion, pivot: Vector3, at: Vector3) -> void:
	var parent := sk.get_bone_parent(bone)
	var pw := _world(sk, parent) if parent >= 0 else sk.global_transform
	var turned := Basis(by) * _world(sk, bone).basis
	var local := pw.affine_inverse() * Transform3D(turned, at - turned * pivot)
	sk.set_bone_pose_position(bone, local.origin)
	sk.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())

## Leg and rifle-arm bones, absolute: the flight clip's splayed legs must not show through. `rot` = world.
func _set_world(sk: Skeleton3D, bone: int, rot: Basis, w: float) -> void:
	if bone < 0: return
	var pb := _world(sk, sk.get_bone_parent(bone)).basis.orthonormalized()
	sk.set_bone_pose_rotation(bone, sk.get_bone_pose_rotation(bone).slerp((pb.inverse() * rot).get_rotation_quaternion(), w))

func _whole_body(sk: Skeleton3D, frame: Basis, w: float) -> void:
	for side in ["L", "R"]:
		var leg: Array = pose["leg" + side]
		var by := Basis.IDENTITY
		for i in 2:
			var n: String = ["Thigh.", "Shin."][i] + side
			if not _stand.has(n): continue
			by = Basis(Quaternion(_stand[n][1], (leg[i] as Vector3).normalized()))
			_set_world(sk, _bones[n], frame * by * _stand[n][0], w)
		if _stand.has("Foot." + side):
			_set_world(sk, _bones["Foot." + side], frame * Basis(Vector3.RIGHT, deg_to_rad(leg[2])) * by * _stand["Foot." + side][0], w)
	for pair in [["UpperArm.R", "LowerArm.R"], ["LowerArm.R", "hand_R"]]:
		var bone: int = _bones[pair[0]]
		if bone < 0 or _bones[pair[1]] < 0: continue
		var now := (_world(sk, _bones[pair[1]]).origin - _world(sk, bone).origin).normalized()
		var want := (frame * (pose["off"][0 if pair[0] == "UpperArm.R" else 1] as Vector3)).normalized()
		_turn(sk, bone, Quaternion.IDENTITY.slerp(Quaternion(now, want), w))
	var head: Vector2 = pose["head"] * w
	_turn(sk, _bones["Neck"], Quaternion(frame.y, deg_to_rad(head.x)) * Quaternion(frame.x, deg_to_rad(head.y)))

func _process_modification() -> void:
	if weight <= 0.001 or not is_instance_valid(body) or not body.alive: return
	var sk := get_skeleton()
	var frame: Basis = body.global_basis.orthonormalized()
	var x := frame.x
	var y := frame.y
	var z := frame.z
	var w := weight
	var twist := deg_to_rad(pose["twist"]) * w
	var pitch := deg_to_rad(pose["pitch"]) * w
	var roll := deg_to_rad(pose["roll"]) * w
	var whole := pose.has("off")
	if whole: # the pose owns the whole stance: take the flight tilt (suit_attitude.gd) back out first
		var tilt := Quaternion(frame * body.model_pivot.global_basis.orthonormalized().inverse())
		_turn(sk, _bones["Hips"], Quaternion(x, deg_to_rad(pose["lean"]) * w) * Quaternion.IDENTITY.slerp(tilt, w))
	_turn(sk, _bones["Hips"], Quaternion(y, twist * 0.25) * Quaternion(x, pitch * 0.35))
	_turn(sk, _bones["Spine"], Quaternion(y, twist * 0.3) * Quaternion(x, pitch * 0.35) * Quaternion(z, roll * 0.5))
	_turn(sk, _bones["Chest"], Quaternion(y, twist * 0.45) * Quaternion(x, pitch * 0.3) * Quaternion(z, roll * 0.5))
	if whole:
		_whole_body(sk, frame, w)
		_turn(sk, _bones["UpperArm.R"], Quaternion(z, deg_to_rad(30.0 * strain) * w))
	else:
		# One knee up, one leg stretched back; the rifle arm swings back as the counterweight.
		var legs: float = pose["legs"] * w
		_turn(sk, _bones["Thigh.L"], Quaternion(x, deg_to_rad(-16.0 * legs)))
		_turn(sk, _bones["Thigh.R"], Quaternion(x, deg_to_rad(24.0 * legs)))
		_turn(sk, _bones["Shin.L"], Quaternion(x, deg_to_rad(-14.0 * absf(legs))))
		_turn(sk, _bones["Shin.R"], Quaternion(x, deg_to_rad(-30.0 * maxf(legs, 0.0))))
		_turn(sk, _bones["UpperArm.R"], Quaternion(x, deg_to_rad(-20.0) * w) * Quaternion(z, deg_to_rad(12.0 + 30.0 * strain) * w))
	if strain > 0.0: # overpowered: knees buckle under the pressure, the free arm goes out for balance
		var give := (strain + 0.5 * slip) * w
		_turn(sk, _bones["Thigh.L"], Quaternion(x, deg_to_rad(24.0 * give)))
		_turn(sk, _bones["Shin.L"], Quaternion(x, deg_to_rad(-46.0 * give)))
		_turn(sk, _bones["Thigh.R"], Quaternion(x, deg_to_rad(10.0 * give)))
		_turn(sk, _bones["Shin.R"], Quaternion(x, deg_to_rad(-28.0 * give)))
		_turn(sk, _bones["LowerArm.R"], Quaternion(x, deg_to_rad(30.0 * strain * w)))
	var up: int = _bones["UpperArm.L"]
	var low: int = _bones["LowerArm.L"]
	var wrist: int = _bones["Hand.L"]
	var before: Array = []
	for bone: int in [up, low, wrist]: before.append([sk.get_bone_pose_position(bone), sk.get_bone_pose_rotation(bone)])
	var shoulder := _world(sk, up).origin
	var elbow := _world(sk, up) * _elbow_up
	_swing(sk, low, Quaternion.IDENTITY, _elbow_low, elbow)
	var hand := _world(sk, low) * _wrist_low
	var l1 := shoulder.distance_to(elbow)
	var l2 := elbow.distance_to(hand)
	var arm := l1 + l2
	var reach: Vector3 = (pose["hand"] as Vector3) * arm # body frame
	if contact_w > 0.0:
		var far: Vector3 = frame.inverse() * (contact - shoulder) - line.normalized() * body.profile.saber_blade_front * 0.62
		# Too far for the arm: keep the offset to the side, or both blades end up in one line instead of an X.
		var aside := Vector2(far.x, far.y).limit_length(arm * 0.82)
		var ahead := minf(maxf(-far.z, arm * 0.2), sqrt(maxf(0.0, pow(arm * 0.97, 2.0) - aside.length_squared())))
		reach = reach.lerp(Vector3(aside.x, aside.y, -ahead), contact_w)
	reach = frame * reach
	var dist := clampf(reach.length(), absf(l1 - l2) + 0.05 * arm, arm * 0.985)
	var dir := reach.normalized()
	var goal := shoulder + dir * dist
	var pole := (frame * Vector3(-0.55, -0.55, 0.6)).slide(dir)
	pole = pole.normalized() if pole.length_squared() > 0.01 else (-x).slide(dir).normalized()
	var along := (l1 * l1 + dist * dist - l2 * l2) / (2.0 * dist)
	var bend := shoulder + dir * along + pole * sqrt(maxf(0.0, l1 * l1 - along * along))
	_turn(sk, up, Quaternion((elbow - shoulder).normalized(), (bend - shoulder).normalized()))
	elbow = _world(sk, up) * _elbow_up
	hand = _world(sk, low) * _wrist_low
	var low_pivot := _world(sk, low) * _elbow_low
	_swing(sk, low, Quaternion((hand - low_pivot).normalized(), (goal - elbow).normalized()), _elbow_low, elbow)
	if whole: # about the forearm itself: the shield goes round, the wrist stays
		_swing(sk, low, Quaternion((_world(sk, low) * _wrist_low - elbow).normalized(), deg_to_rad(pose["shield"])), _elbow_low, elbow)
	blade_dir = (frame * (pose["blade"] as Vector3)).normalized()
	for pass_ in 2: # the fist centre moves a little as the wrist turns
		_swing(sk, wrist, Quaternion.IDENTITY, _wrist_hand, _world(sk, low) * _wrist_low)
		if contact_w > 0.0:
			var through := contact - _world(sk, wrist) * _grip
			if through.length_squared() > 1.0: blade_dir = blade_dir.slerp(through.normalized(), contact_w).normalized()
		var held := (_world(sk, wrist).basis * _fist_axis).normalized()
		_swing(sk, wrist, Quaternion(held, blade_dir), _wrist_hand, _world(sk, low) * _wrist_low)
	if w < 1.0:
		for i in 3:
			var bone: int = [up, low, wrist][i]
			sk.set_bone_pose_position(bone, (before[i][0] as Vector3).lerp(sk.get_bone_pose_position(bone), w))
			sk.set_bone_pose_rotation(bone, (before[i][1] as Quaternion).slerp(sk.get_bone_pose_rotation(bone), w))
	palm = _world(sk, wrist) * _grip
	if contact_w > 0.0:
		var line_now := contact - palm
		if line_now.length_squared() > 1.0: blade_dir = blade_dir.slerp(line_now.normalized(), contact_w).normalized()
	# The fist hangs on hand_L, a sibling of Hand.L: carry it along with the wrist.
	var grip_bone: int = _bones["hand_L"]
	var parent := sk.get_bone_parent(grip_bone)
	if parent != wrist:
		var local := (_world(sk, parent).affine_inverse() if parent >= 0 else sk.global_transform.affine_inverse()) * (_world(sk, wrist) * _grip_rest)
		sk.set_bone_pose_position(grip_bone, local.origin)
		sk.set_bone_pose_rotation(grip_bone, local.basis.orthonormalized().get_rotation_quaternion())
	if blade != null: blade.global_transform = Transform3D(Basis.looking_at(blade_dir, z if absf(blade_dir.dot(y)) > 0.95 else y), palm)
	if swinging:
		_marks.append([_clock, palm - body.global_position, blade_dir])
		_draw_trail()
