extends SkeletonModifier3D
## TX-ff104. All centres and hinge axes are in the native V2 bind frame
## (Y up, -Z forward). The mixer supplies the live combat pose each frame.
const Nozzles = preload("res://scripts/flight/rear_nozzle_plume.gd")
var body
var bones := {}
var rests := {}
var panels := {}
var extras: Array[Dictionary] = []
var last_state := -1

# Some imported parts share a joint even though they sit on opposite sides of
# a hinge. Give each group its own child joint, keeping the inverse bind intact.
# At zero morph the identity child exactly follows its original combat bone.
const PANELS := {
	1:"Rear.L", 42:"Rear.R",
	6:"Keel", 7:"Beak", 84:"Beak", 102:"Beak", 98:"Beak", 94:"Beak",
	45:"Cowl.L", 17:"Cowl.R", 63:"Rack.L", 66:"Rack.R", 37:"Rack.L", 39:"Rack.L", 59:"Rack.R",
	43:"Fin", 81:"Fin", 3:"Backpack", 53:"Tail", 70:"SideArmor.L", 32:"SideArmor.R",
	21:"Skirt.L", 35:"Skirt.R", 41:"Keel", 69:"Keel", 33:"Keel", 57:"Keel",
	80:"LowerArm.L", 100:"Hand.R", 99:"Hand.R"
}

func _split_panels(sk: Skeleton3D) -> void:
	var groups := {}
	for node in body.model_root.find_children("tripo_part_*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var part := str(mesh.name).trim_prefix("tripo_part_").to_int()
		if not PANELS.has(part) or mesh.skin == null or mesh.mesh == null: continue
		# Each V2 mesh has one rigid weight. Read its actual skin index rather
		# than assuming the order of joints survived the scene importer.
		var arrays := mesh.mesh.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_BONES].is_empty(): continue
		var slot: int = arrays[Mesh.ARRAY_BONES][0]
		var skin := mesh.skin
		if slot >= skin.get_bind_count(): continue
		var original := skin.get_bind_name(slot)
		var parent := sk.find_bone(original) if original != &"" else skin.get_bind_bone(slot)
		if parent < 0: continue
		var key := "Flight_%s_%d" % [PANELS[part],parent]
		if not groups.has(key):
			sk.add_bone(key)
			var joint := sk.find_bone(key)
			sk.set_bone_parent(joint,parent)
			sk.set_bone_rest(joint,Transform3D.IDENTITY)
			sk.reset_bone_pose(joint)
			groups[key] = joint
			panels[joint] = PANELS[part]
		var private_skin := skin.duplicate() as Skin
		private_skin.set_bind_bone(slot,groups[key])
		if original != &"": private_skin.set_bind_name(slot,key)
		mesh.skin = private_skin

func setup(unit) -> void:
	body = unit
	var sk: Skeleton3D = body._model_skel
	_split_panels(sk)
	for i in sk.get_bone_count():
		bones[str(sk.get_bone_name(i))] = i
		rests[i] = sk.get_bone_global_rest(i)
	sk.add_child(self)
	for index in body._plume_fx.size():
		var nozzle: Dictionary = body._plume_fx[index]
		if not nozzle.has("nozzle_node"): continue
		nozzle["post_pose"] = true
		# The right waist outlet sits on the same moving fairing as part 32.
		if index == 7:
			nozzle.nozzle_bone = bones["SideArmor.R"]
			nozzle.nozzle_point = rests[nozzle.nozzle_bone].affine_inverse() * Nozzles.ARIZEUS_NORMAL[index][1]
	# The six feather roots and two waist engines remain on the same parts.
	# Four more outlets per side open as the folded leg and arm pods seat.
	var tint: Color = body.profile.engine_plume_color
	var mat := FX.plume_material(tint)
	tint.a = 1.0
	for side in [-1,1]:
		var suffix := ".L" if side < 0 else ".R"
		for spec in [["Shin",.175,-.324,-.139],["Shin",.261,-.291,-.067],
				["Shin",.338,-.276,-.178],["LowerArm",.265,-.062,-.221]]:
			var at := Vector3(side * spec[1],spec[2],spec[3])
			var bone: int = bones[spec[0]+suffix]
			var item := {"nozzle_node":sk,"nozzle_bone":bone,"nozzle_point":rests[bone].affine_inverse()*at,
				"nozzle_axis":rests[bone].basis.inverse()*Vector3.DOWN,"nozzle_size":0.72,
				"glow":FX.nozzle_glow(body,Vector3.ZERO,mat,0.65),
				"boost":FX.afterburner(body,Vector3.ZERO,Vector3.BACK,0.88,tint,16)}
			extras.append(item)
	sync(unit,false)

# Rotate around a bearing, then translate the bearing along its guide rail.
static func _hinge(p: Vector3, degrees: float, travel: Vector3, t: float) -> Transform3D:
	var r := Basis(Vector3.RIGHT,deg_to_rad(degrees)*t)
	return Transform3D(r,p - r*p + travel*t)

static func _pose(t: float) -> Dictionary:
	var tuck := smoothstep(0.0,0.52,t)
	var nose := smoothstep(0.06,0.69,t)
	var fold := smoothstep(0.14,0.88,t)
	var sweep := smoothstep(0.24,0.96,t)
	var seat := smoothstep(0.72,1.0,t)
	var lift := sin(PI*sweep)
	var hull := _hinge(Vector3(0,.04,-.09),5,Vector3(0,-.067,-.05),fold)
	var back := hull * _hinge(Vector3(0,.17,.07),-17,Vector3(0,.015,.045),sweep)
	var tail := _hinge(Vector3(0,.113,.063),-50,Vector3(0,-.071,.04),fold)
	var poses := {"Hips":_hinge(Vector3(0,-.03,0),-72,Vector3(0,.096,.019),fold),
		"Spine":hull,"Chest":hull,"Neck":hull,"Backpack":back,"Tail":tail,
		"Head":hull * _hinge(Vector3(0,.17,-.11),22,Vector3(0,-.075,.012),tuck),
		"Beak":_hinge(Vector3(0,.226,-.143),-8,Vector3(0,-.132,-.078),nose),
		"Keel":_hinge(Vector3(0,.121,-.169),5,Vector3(0,-.033,-.068),nose),
		"Fin":_hinge(Vector3(0,.206,.03),14,Vector3(0,-.092,.057),sweep)}
	for sign_x in [-1,1]:
		var side := ".L" if sign_x < 0 else ".R"
		# Slide the carrier aft before the tips pass shoulder height.
		var slide := smoothstep(.10,.83,t)
		var rack := _hinge(Vector3(.155*sign_x,.16,-.042),-7,Vector3(.048*sign_x,.018,.315),slide)
		var root := Vector3(.155*sign_x,.16,-.042)
		poses["Rack"+side] = rack
		poses["Wing"+side] = rack * _hinge(root,-87,Vector3(0,.051*lift-.019*seat,0),sweep)
		# Opposed leaves swing up about the shoulder axle after arm clearance.
		var front := smoothstep(.14,.72,t)
		var rear := smoothstep(.22,.80,t)
		var axle := Vector3(.168*sign_x,.245,-.168)
		var travel := Vector3(.042*sign_x,-.16,.014)
		var shoulder := _hinge(axle,74,travel,front)
		poses["Rear"+side] = _hinge(axle,-73,travel,rear)
		poses["Cowl"+side] = _hinge(Vector3(.22*sign_x,.203,-.185),-57,Vector3(-.017*sign_x,-.108,.022),tuck)
		# Shoulder rail retracts first. Fold the wrist only once the elbow
		# has cleared the leading edge of the armoured side pod.
		var arm := _hinge(Vector3(.205*sign_x,.136,-.174),-80,Vector3(.018*sign_x,-.098,.097),tuck)
		var fore := arm * _hinge(Vector3(.24*sign_x,.033,-.202),-18,Vector3(0,-.036,.018),fold)
		poses["Shoulder"+side] = shoulder
		poses["UpperArm"+side] = arm
		poses["LowerArm"+side] = fore
		poses["Hand"+side] = fore * _hinge(Vector3(.21*sign_x,-.068,-.213),-34,Vector3(-.026*sign_x,-.033,.004),seat)
		poses["SideArmor"+side] = _hinge(Vector3(.085*sign_x,.09,.18),-73,Vector3(.033*sign_x,-.049,.068),fold)
		poses["Skirt"+side] = _hinge(Vector3(.08*sign_x,.018,-.13),-76,Vector3(0,.013,.031),tuck)
		var thigh := _hinge(Vector3(.13*sign_x,-.091,-.12),-79,Vector3(-.017*sign_x,.149,.129),fold)
		var knee := Vector3(.202*sign_x,-.19,-.162)
		var shin := thigh * _hinge(knee,-16,Vector3(0,-.032,.012),smoothstep(.06,.76,t))
		poses["Thigh"+side] = thigh
		poses["Shin"+side] = shin
		poses["Foot"+side] = shin * _hinge(Vector3(.22*sign_x,-.322,-.184),-76,Vector3.ZERO,tuck)
	return poses

# SkeletonModifier3D runs after the combat mixer and Godot restores the source
# pose afterwards. Seek and rapid Z reversals therefore never accumulate angles.
var sampled := -1.0
var targets := {}
var activation := 0.0

func _process_modification() -> void:
	if not is_instance_valid(body): return
	var sk := get_skeleton()
	var t: float = clampf(body.cruise_morph,0.0,1.0)
	if sampled != t:
		sampled = t
		activation = smoothstep(0.0,0.32,t)
		var poses := _pose(t)
		targets.clear()
		for joint in poses:
			if bones.has(joint):
				var i: int = bones[joint]
				targets[i] = poses[joint] * rests[i]
		for i in panels:
			targets[i] = poses[panels[i]] * rests[i]
		# Counter-rotate the exhaust gimbals as the wing and waist racks turn.
		# The mounts follow the armour while the thrust axis stays aft.
		for nozzle in body._plume_fx:
			if not nozzle.get("post_pose",false): continue
			var b: int = nozzle.nozzle_bone
			nozzle.nozzle_axis = rests[b].basis.slerp(targets[b].basis,activation).inverse() * Vector3.BACK
	if t > 0.0:
		# Parents precede children. Match absolute bearing positions without
		# applying the parent's rotation a second time to a folded panel.
		var aim: float = smoothstep(0.1,0.9,body.combat.raise_amount)
		for i in targets:
			var amount := activation
			var joint := str(sk.get_bone_name(i))
			if joint in ["UpperArm.R","LowerArm.R","Hand.R"]:
				amount *= 1.0 - aim
			elif joint in ["UpperArm.L","LowerArm.L","Hand.L"] and body.shield_up:
				amount = 0.0
			if amount <= 0.0: continue
			var target: Transform3D = targets[i]
			if amount < 1.0:
				target = sk.get_bone_global_pose(i).interpolate_with(target,amount)
			sk.set_bone_global_pose(i,target)
	# Read the final poses here, before Godot restores the pre-modifier pose.
	for item in body._plume_fx:
		if item.has("nozzle_node"): Nozzles.sync(body,item)
	if t > 0.45:
		for item in extras: Nozzles.sync(body,item)

func sync(unit, thrust: bool) -> void:
	var t: float = unit.cruise_morph
	var powered: bool = unit.alive and not unit.rider_hidden and unit.model_root.is_visible_in_tree()
	var state := int(powered) + 2*int(thrust)
	if state == last_state and t == _last_jet_morph: return
	last_state = state
	_last_jet_morph = t
	var open := smoothstep(0.46,0.94,t)
	for item in unit._plume_fx:
		for key in ["glow","fx","boost"]:
			var node := item.get(key) as Node3D
			if not is_instance_valid(node): continue
			node.visible = powered
			if node is GPUParticles3D: node.emitting = powered and thrust
	for item in extras:
		var glow := item.glow as MeshInstance3D
		var jet := item.boost as GPUParticles3D
		glow.visible = powered and open > 0.0
		glow.transparency = 1.0 - open
		jet.visible = glow.visible
		jet.amount_ratio = open
		jet.emitting = glow.visible and thrust

var _last_jet_morph := -1.0
