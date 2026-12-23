extends "res://scripts/flight/gustav_jets.gd"
## Messer exhaust on the two ball nozzles of the backpack. The rig's thruster_L/R points only fit the M01 mesh, so the
## bell mouths were measured on each model (work/melee/MEL-002/mel002_nozzle_probe.py): [bone, mouth, out], rig rest axes.
const BELLS := {
	SuitProfile.Id.MESSER_F01: [["RearPack", Vector3(-0.234, 0.2646, -0.0926), Vector3(-0.99, -0.04, -0.13)], ["RearThruster.R", Vector3(-0.232, 0.2598, 0.0832), Vector3(-0.98, -0.08, 0.16)]],
	SuitProfile.Id.MESSER_CMD: [["RearThruster.L", Vector3(-0.181, 0.2652, -0.1142), Vector3(-0.97, -0.22, 0.0)], ["RearThruster.R", Vector3(-0.197, 0.262, 0.0202), Vector3(-0.97, -0.22, 0.0)]],
	SuitProfile.Id.MESSER_M01: [["RearThruster.L", Vector3(-0.082, 0.307, -0.1514), Vector3(-1, 0, 0)], ["RearThruster.R", Vector3(-0.123, 0.308, 0.0376), Vector3(-1, 0, 0)]],
}
const IDLE := 0.16
const CRUISE := 0.62
const FAST := 330.0 # m/s
static var _hull: BoxMesh
var push := 0.0 # least power, set by the melee system while the blades are locked

func bind_messer(sk: Skeleton3D, id: int) -> bool:
	if sk == null or not BELLS.has(id): return false
	if _hull == null:
		_hull = BoxMesh.new()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/messer_jets.gdshader")
		_hull.material = mat
	for bell: Array in BELLS[id]:
		var bone := sk.find_bone(bell[0])
		if bone < 0: return false
		var mount := BoneAttachment3D.new()
		mount.name = "MesserExhaust%d" % _jets.size()
		mount.bone_name = bell[0]
		sk.add_child(mount)
		var jet := MeshInstance3D.new()
		jet.mesh = _hull
		jet.visible = false
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.extra_cull_margin = 24.0
		mount.add_child(jet)
		var out: Vector3 = (bell[2] as Vector3).normalized()
		var side := Vector3.UP.cross(out).normalized()
		# metres inside the hull, whatever the rig is scaled by
		var metre := 1.0 / sk.global_basis.get_scale().x
		jet.transform = sk.get_bone_global_rest(bone).affine_inverse() * Transform3D(Basis(side, out.cross(side), out) * metre, bell[1])
		_jets.append(jet)
	return true

func step(velocity: Vector3, frame: Basis, enabled: bool, dt: float, full: float, reset := false) -> void:
	var was := _power
	super(velocity, frame, enabled, dt, full, reset)
	if not enabled: return
	# the base burns only while accelerating; these stay lit and grow with speed
	var burst := smoothstep(0.0, 1.0, _power)
	var goal := maxf(maxf(IDLE + (CRUISE - IDLE) * clampf(velocity.length() / FAST, 0.0, 1.0), push), burst)
	if velocity.length() > FAST: goal = 1.0
	_power = lerpf(was, goal, 1.0 - exp(-dt * (14.0 if goal > was else 4.5)))
	push = 0.0
