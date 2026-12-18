extends Node3D
## R7-E3 (user 2026-12-08): hidden knee missile port frame. The port sits in the knee-joint end face, opening along
## the outer bisector of the knee angle (the knee tip). No visible decal (user: 不需要贴图); this node only gives the
## launch frame (origin = muzzle, +Y = launch direction, read by xi_simulation_player.knee_port) and `weight`.
## `weight` follows the launch fold of MissileSalvoModifier (read-only: salvo leg weight / Space+F leg fold), with the
## armour 'opening' over the first 60 % of the fold; without a modifier it falls back to the knee bend angle. The
## port frame comes from the posed skeleton through BoneAttachment3D (post-modifier pose).
const BEND_HIDE := deg_to_rad(45.0)  # fallback only: idle hover already bends ~31 deg, single fold ~38
const BEND_SHOW := deg_to_rad(60.0)
const OPEN_AT := 0.6 # fold weight at which the port is fully open
const OUT := 1.1 # m from the joint centre to the muzzle, along the bisector

var _thigh: BoneAttachment3D
var _shin: BoneAttachment3D
var _foot: BoneAttachment3D
var _fold: MissileSalvoModifier
var _side: String
var weight := 0.0 # 0 covered .. 1 open

static func bend_weight(thigh_dir: Vector3, shin_dir: Vector3) -> float:
	var bend := thigh_dir.angle_to(shin_dir)
	return smoothstep(BEND_HIDE, BEND_SHOW, bend)

func setup(skel: Skeleton3D, side: String) -> bool:
	for b in ["Thigh.", "Shin.", "Foot."]:
		if skel.find_bone(b + side) < 0: return false
	_side = side
	_thigh = _attach(skel, "Thigh." + side)
	_shin = _attach(skel, "Shin." + side)
	_foot = _attach(skel, "Foot." + side)
	for c in skel.get_children():
		if c is MissileSalvoModifier: _fold = c
	top_level = true
	return true

func _attach(skel: Skeleton3D, bone: String) -> BoneAttachment3D:
	var a := BoneAttachment3D.new()
	a.bone_name = bone
	a.name = "KneePortBone_" + bone.replace(".", "_")
	skel.add_child(a)
	return a

func _process(_dt: float) -> void:
	if _shin == null: return
	var j := _shin.global_position
	var d1 := j - _thigh.global_position  # hip -> knee
	var d2 := _foot.global_position - j   # knee -> ankle
	if d1.length_squared() < 1e-6 or d2.length_squared() < 1e-6: return
	d1 = d1.normalized(); d2 = d2.normalized()
	var y := (d1 - d2).normalized()            # outer bisector: the knee tip
	var muzzle := j + y * OUT
	if is_instance_valid(_fold) and _fold.movie != null:
		weight = smoothstep(0.0, OPEN_AT, _fold.movie.weight.y)
		muzzle = _shin.global_transform * _fold.movie.KNEE_PORTS[_side]
	elif is_instance_valid(_fold):
		var f: float = _fold.leg_w(_fold.t) if _fold.t >= 0.0 else 0.0
		if _fold.single_legs: f = maxf(f, _fold.single_w)
		weight = smoothstep(0.0, OPEN_AT, f)
	else:
		weight = bend_weight(d1, d2)
	var x := d1.cross(d2).normalized()         # hinge axis
	if x.length_squared() < 0.5: return         # straight leg: no bisector, keep the last frame
	global_transform = Transform3D(Basis(x, y, x.cross(y)), muzzle)
