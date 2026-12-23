extends RefCounted
## RX-105 flight-form finishing pass. Only the Simulation movie rig binds this.
## All rotations below start from this frame's form_on samples.
const Panels = preload("res://scripts/flight/xi_flight_panels.gd")
const UNIT := 28.53067
const SalvoRig = preload("res://scripts/flight/xi_salvo_rig.gd")
var salvo_rig: SalvoRig
var rig: Skeleton3D
var front_plates: Array[Dictionary] = []
var trim: Array[MeshInstance3D] = []
const Shoulder = preload("res://scripts/flight/xi_shoulder_shell.gd")
var stock: Array[Dictionary] = []
var shoulders: Array[Dictionary] = []
var wing_pivots: Array[int] = []
var short_fins: Array[Dictionary] = []
var last_sweep := -1.0
const WING_DROP_M := 1.85
var last_opening := -1.0
var links: Array[Dictionary] = []
var last_weight := -1.0
var last_fin_weight := -1.0

func _init(player) -> void:
	rig = player._model_skel
	salvo_rig = SalvoRig.new(player)
	salvo_rig.leg_fold_changed.connect(_refresh_fins)
	_mount_shoulders(player)
	for side in [1,-1]:
		# Preserve the clip rotations. Only the vertical mounting offset changes.
		var front := [15,32,106] if side==1 else [33,47,110]
		var anchor := Vector3(2.5*side-0.555,23.53,0.61)/UNIT
		for part in front:
			var id := rig.find_bone("Movie_tripo_part_"+str(part))
			if id >= 0:
				front_plates.append({"id":id,"center":anchor,"roll":side*(-12.0)})
		_mount_trim(side)
	for m: MeshInstance3D in player.model_root.find_children("*","MeshInstance3D",true,false):
		if m.name in [&"tripo_part_3",&"tripo_part_27"] and not stock.is_empty():
			_bind_short_fin(m)
			continue
		if m.name in [&"tripo_part_2",&"tripo_part_4",&"tripo_part_35",&"tripo_part_82",&"tripo_part_46"]:
			_bind_leg(m)

# The left leg was merged at import. Give its heel, sole and stabilizer
# their own bind slots without rotating any of the neighbouring shin armour.
# Keep the authored rest skin for every slot and change only the joint delta.
func _bind_leg(m: MeshInstance3D) -> void:
	if not m.skin or not m.mesh: return
	var source := m.mesh
	if not _cuts.has(source): _cuts[source] = _cut_leg(m)
	var cut: Dictionary = _cuts[source]
	if cut.is_empty(): return
	var skin := cut.skin.duplicate() as Skin
	for knee in cut.knees: salvo_rig._knees.append(knee.merged({"skin":skin},true))
	links.append({"node":m,"original":m.skin,"mesh":source,"skin":skin,"joints":cut.joints})
	m.mesh = cut.mesh
	m.skin = skin

# Source mesh -> its cut version. Reading the arrays back and uploading them again took ~80 ms for every suit built,
# in the middle of a fight; the result only depends on the model.
static var _cuts := {}
func _cut_leg(m: MeshInstance3D) -> Dictionary:
	var left := m.name == &"tripo_part_2"
	var side := 1 if left else -1
	var has_cap := left or m.name == &"tripo_part_4"
	var surfaces := [3,14,4] if left else ([] if has_cap else [0])
	if left and m.mesh.get_surface_count() < 17: return {}
	var skin := m.skin.duplicate() as Skin
	var split := ArrayMesh.new() if has_cap else null
	var joints: Array[Dictionary] = []
	var knees: Array[Dictionary] = []
	for surface in m.mesh.get_surface_count():
		var data := m.mesh.surface_get_arrays(surface)
		if surface == 0 and has_cap and m.mesh.surface_get_name(surface) == "Material_tripo_part_4":
			var first := salvo_rig._knees.size()
			salvo_rig.bind_knee(data, skin, left)
			knees = salvo_rig._knees.slice(first) # kept with the cut; _bind_leg adds them with each suit's own skin
			salvo_rig._knees.resize(first)
		if surface in surfaces:
			var fin := surface == 4 or m.name == &"tripo_part_46"
			var bone := ("Thigh." if fin else "Shin.") + ("L" if left else "R")
			var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
			if ids.is_empty(): return {}
			var slot := ids[0]
			if skin.get_bind_name(slot) != StringName(bone) and skin.get_bind_bone(slot) != rig.find_bone(bone): return {}
			var rest := skin.get_bind_pose(slot)
			if left:
				var original := slot
				slot = skin.get_bind_count()
				if skin.get_bind_name(original) != &"":
					skin.add_named_bind(skin.get_bind_name(original),rest)
				else:
					skin.add_bind(skin.get_bind_bone(original),rest)
				for j in ids.size():
					if ids[j] == original: ids[j] = slot
				data[Mesh.ARRAY_BONES] = ids
			# Map the lateral hinge axes into each mirrored joint's local space.
			var frame := _thigh(side) if fin else _shin(side)
			var pivot := Vector3(0.925-side*5.96,-8.82,-1.71) if fin else Vector3(0.925-side*4.30,-12.31,-0.18)
			if left: pivot += Vector3(0,0.16,0.08)
			joints.append({"index":slot,"rest":rest,"axis":(frame.basis.inverse()*Vector3.RIGHT).normalized(),
				"pivot":frame.affine_inverse()*pivot,"angle":deg_to_rad(150.0 if fin else -56.0),"fin":fin})
		if split:
			split.add_surface_from_arrays(m.mesh.surface_get_primitive_type(surface),data)
			split.surface_set_material(surface,m.mesh.surface_get_material(surface))
			split.surface_set_name(surface,m.mesh.surface_get_name(surface))
	return {"mesh":split if split else m.mesh,"skin":skin,"joints":joints,"knees":knees}

func _thigh(side: int) -> Transform3D:
	return Transform3D(Basis(Vector3(-22.968,10.957*side,-12.9*side),Vector3(-7.116*side,-25.981,-9.4),Vector3(-15.357*side,-4.35,23.648)),Vector3(0.365-1.284*side,-2.726,-2.136))

func _shin(side: int) -> Transform3D:
	return Transform3D(Basis(Vector3(-27.06,1.297*side,-8.949*side),Vector3(-1.901*side,-28.421,1.627),Vector3(-8.84*side,2.14,27.042)),Vector3(0.365-2.438*side,-6.941,-3.661))

func _refresh_fins() -> void:
	if last_weight >= 0.0: _fold_legs(last_weight)

func _fold_legs(weight: float) -> void:
	# The lateral blades pivot on the thighs. Retract them while the shin
	# tucks behind the knee, without unfolding the heel or sole.
	var fin_weight := weight * (1.0 - salvo_rig.weight.y)
	if is_equal_approx(weight,last_weight) and is_equal_approx(fin_weight,last_fin_weight): return
	last_weight = weight
	last_fin_weight = fin_weight
	for link in links:
		for joint in link.joints:
			var w := fin_weight if joint.fin else weight
			if is_zero_approx(w):
				link.skin.set_bind_pose(joint.index,joint.rest)
				continue
			var basis := Basis(joint.axis,w*joint.angle)
			var offset: Vector3 = joint.pivot - basis*joint.pivot
			link.skin.set_bind_pose(joint.index,Transform3D(basis,offset)*joint.rest)

# The import has asymmetric bone axes. These are metres in the measured action
# frame, converted once to each bone's local space, never a world-space lock.
func _mount_trim(side:int) -> void:
	var hip:=_thigh(side)
	var outer:=Basis(Vector3(0,0,1),Vector3(0.09*side,1,0),Vector3(-side,0,0))
	var shin:=Transform3D(outer,Vector3(0.925-side*6.39,-7.41,-3.14))
	_attach("Thigh.L" if side == 1 else "Thigh.R",Panels.leg(),hip.affine_inverse()*shin)

func _attach(joint:String,mesh:ArrayMesh,offset:Transform3D) -> void:
	var socket:=BoneAttachment3D.new()
	socket.bone_name=joint
	rig.add_child(socket)
	var part:=MeshInstance3D.new()
	part.mesh=mesh
	part.visible=false
	part.transform=offset
	socket.add_child(part)
	trim.append(part)

func apply(morph:float, recorded_bones := false) -> void:
	var weight:=smoothstep(0.28,1.0,morph)
	_fold_legs(smoothstep(0.0,1.0,morph))
	for part in trim:
		part.visible=weight>0.001
		if part.visible:
			part.transparency=1.0-weight
	if weight<=0 or recorded_bones:
		_shoulder_pose(morph if recorded_bones else 0.0, recorded_bones)
		return
	for plate in front_plates:
		var pose:=rig.get_bone_global_pose(plate.id)
		var turn:=Basis(Vector3.BACK,deg_to_rad(weight*plate.roll))
		pose.origin=plate.center+turn*(pose.origin-plate.center)
		pose.basis=turn*pose.basis
		rig.set_bone_global_pose(plate.id,pose)
	_shoulder_pose(morph)

func detach() -> void:
	salvo_rig.detach()
	for panel in shoulders:
		if is_instance_valid(panel.mesh): panel.mesh.queue_free()
	for entry in stock:
		if is_instance_valid(entry.mesh):
			entry.mesh.visible = entry.shown
			entry.mesh.transparency = entry.fade
	for link in links + short_fins:
		if is_instance_valid(link.node) and link.node.skin == link.skin:
			link.node.mesh = link.mesh
			link.node.skin = link.original
	for part in trim:
		if is_instance_valid(part) and part.get_parent() != null:
			part.get_parent().queue_free()

# Full-cruise joint frames sampled from the movie rig in the same neutral
# coordinate system as the shoulder pattern. The actual animation drives them.
const SHOULDER_FRAMES := {
	15: Transform3D(Basis(Vector3(1.753,28.209,-7.398),Vector3(-1.755,7.500,28.182),Vector3(29.110,-1.247,2.145)),Vector3(-4.684,7.318,-5.770)),
	33: Transform3D(Basis(Vector3(-1.734,28.205,-7.419),Vector3(1.783,7.521,28.175),Vector3(29.109,1.219,-2.168)),Vector3(6.470,6.698,-8.568)),
	0: Transform3D(Basis(Vector3(-7.158,-28.324,0.234),Vector3(-1.698,0.189,-29.165),Vector3(28.274,-7.159,-1.693)),Vector3(-3.749,8.846,0.799)),
	6: Transform3D(Basis(Vector3(4.249,-26.993,-10.338),Vector3(1.057,10.588,-27.209),Vector3(28.885,3.584,2.516)),Vector3(6.202,8.946,1.802)),
	50: Transform3D(Basis(Vector3(0,0,-29.215),Vector3(0,29.215,0),Vector3(29.215,0,0)),Vector3(-3.884,10.669,-2.423)),
	49: Transform3D(Basis(Vector3(0,0,-29.215),Vector3(0,29.215,0),Vector3(29.215,0,0)),Vector3(5.891,10.594,-2.438))
}

func _mount_shoulders(player) -> void:
	var originals := [0,6,15,33,20,32,47,105,106,110,49,50,29]
	for id in SHOULDER_FRAMES:
		if rig.find_bone("Movie_tripo_part_"+str(id)) < 0: return
	for m: MeshInstance3D in player.model_root.find_children("*","MeshInstance3D",true,false):
		if m.name.begins_with("tripo_part_") and str(m.name).trim_prefix("tripo_part_").is_valid_int() and str(m.name).trim_prefix("tripo_part_").to_int() in originals:
			stock.append({"mesh":m, "shown":m.visible, "fade":m.transparency})
	if stock.size() != originals.size():
		stock.clear()
		return
	for side in ["Left","Right"]:
		var pivot := rig.find_bone("Movie_BackWing"+side+"RigidPivot")
		if pivot >= 0: wing_pivots.append(pivot)
	for id in SHOULDER_FRAMES:
		var left: bool = id in [15,0,50]
		var kind := "Fore" if id in [15,33] else ("Aft" if id in [0,6] else "Rack")
		var target := Transform3D(Basis.from_scale(Vector3(-1 if left else 1,1,1)),Vector3(0.925,0,0))
		var frame: Transform3D = SHOULDER_FRAMES[id]
		var shell := MeshInstance3D.new()
		shell.name = "XiShoulder"+kind+("L" if left else "R")
		shell.mesh = Shoulder.part(kind)
		shell.visible = false
		rig.add_child(shell)
		shoulders.append({"mesh":shell,"bone":rig.find_bone("Movie_tripo_part_"+str(id)),"offset":frame.affine_inverse()*target})

func _shoulder_pose(morph: float, recorded_bones := false) -> void:
	# form_on writes both pivot positions again before every weld.
	var drop := WING_DROP_M*smoothstep(0.44,0.82,morph)/UNIT
	if not recorded_bones and drop > 0.0:
		for pivot in wing_pivots:
			var parent := rig.get_bone_parent(pivot)
			var local_down := rig.get_bone_global_pose(parent).basis.inverse()*Vector3.DOWN
			rig.set_bone_pose_position(pivot,rig.get_bone_pose_position(pivot)+local_down*drop)
	_sweep_fins(smoothstep(0.60,0.99,morph))
	var opening := smoothstep(0.70,0.92,morph)
	if not is_equal_approx(opening,last_opening):
		last_opening = opening
		for entry in stock:
			entry.mesh.visible = entry.shown and opening < 1.0
			entry.mesh.transparency = lerpf(entry.fade,1.0,opening)
		for panel in shoulders:
			panel.mesh.visible = opening > 0.0
			panel.mesh.transparency = 1.0-opening
	if opening > 0:
		for panel in shoulders:
			panel.mesh.transform = rig.get_bone_global_pose(panel.bone)*panel.offset

# The small gold-tipped stabilizer is a separate skinned part on the left
# but surface 2 on the right wing. Isolate that surface, never turn the spar.
func _bind_short_fin(m: MeshInstance3D) -> void:
	if not m.mesh or not m.skin: return
	var source := m.mesh
	if not _cuts.has(source): _cuts[source] = _cut_short_fin(m)
	var cut: Dictionary = _cuts[source]
	if cut.is_empty(): return
	var skin := cut.skin.duplicate() as Skin
	short_fins.append(cut.fin.merged({"node":m,"original":m.skin,"mesh":source,"skin":skin}))
	m.mesh = cut.mesh
	m.skin = skin

func _cut_short_fin(m: MeshInstance3D) -> Dictionary:
	var left := m.name == &"tripo_part_27"
	var surface := 0 if left else 2
	if m.mesh.get_surface_count() <= surface: return {}
	var skin := m.skin.duplicate() as Skin
	var data := m.mesh.surface_get_arrays(surface)
	var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
	if ids.is_empty(): return {}
	var slot := ids[0]
	var bone := "Movie_tripo_part_27" if left else "Movie_BackWingRightRigidPivot"
	if skin.get_bind_name(slot) != StringName(bone) and skin.get_bind_bone(slot) != rig.find_bone(bone): return {}
	var rest := skin.get_bind_pose(slot)
	var original := m.mesh
	var split := original
	if not left:
		var previous := slot
		slot = skin.get_bind_count()
		if skin.get_bind_name(previous) != &"":
			skin.add_named_bind(skin.get_bind_name(previous),rest)
		else:
			skin.add_bind(skin.get_bind_bone(previous),rest)
		for j in ids.size():
			if ids[j] == previous: ids[j] = slot
		data[Mesh.ARRAY_BONES] = ids
		split = ArrayMesh.new()
		for j in original.get_surface_count():
			split.add_surface_from_arrays(original.surface_get_primitive_type(j),data if j == surface else original.surface_get_arrays(j))
			split.surface_set_material(j,original.surface_get_material(j))
			split.surface_set_name(j,original.surface_get_name(j))
	var frame := Transform3D(Basis(Vector3(29.083,1.774,2.140),Vector3(2.494,-6.709,-28.325),Vector3(-1.228,28.379,-6.830)),Vector3(-6.409,8.368,3.974)) if left else Transform3D(Basis(Vector3(-29.096,1.529,2.151),Vector3(-2.416,-5.839,-28.524),Vector3(-1.063,-28.585,5.942)),Vector3(6.347,6.448,3.599))
	var side := -1.0 if left else 1.0
	return {"mesh":split,"skin":skin,"fin":{"index":slot,"rest":rest,
		"axis":(frame.basis.inverse()*Vector3.UP).normalized()*side,
		"center":frame.affine_inverse()*Vector3(0.925+side*4.0,8.44,3.1),
		"slide":frame.basis.inverse()*Vector3(side*2.18,0,-1.05)}}

func _sweep_fins(weight: float) -> void:
	if is_equal_approx(weight,last_sweep): return
	last_sweep = weight
	for fin in short_fins:
		var rotation := Basis(fin.axis,deg_to_rad(44.0*weight))
		var origin: Vector3 = fin.center-rotation*fin.center+fin.slide*weight
		fin.skin.set_bind_pose(fin.index,Transform3D(rotation,origin)*fin.rest if weight > 0 else fin.rest)
