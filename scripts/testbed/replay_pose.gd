extends RefCounted
## Local bone transforms are relative to their parents. Keep a full reference
## frame and store only differences from it so any sample can stand alone.
var _bound_id := 0
var _indices := PackedInt32Array()

func capture(p, clip: Dictionary, is_player: bool) -> Dictionary:
	var sample := {"morph":p.cruise_morph}
	if is_player:
		var d = p.dynamics
		sample.merge({"v":d.linear_velocity,"spin":d.angular_velocity,
			"thrust":d.thrust_acceleration,"accel":d.acceleration_world,"raised":p.combat.raise_amount})
		# Godot restores the original bones after the modifier pass. Retain
		# the actual launcher rotations and fold, including single-shot kick.
		var salvo := p.get("salvo_pose") as MissileSalvoModifier
		if salvo != null and salvo.movie != null and not salvo.last_written.is_empty():
			sample.salvo_fold = salvo.movie.weight
			sample.salvo_bones = salvo.last_written.duplicate()
	for key in [&"spin_pivot", &"model_pivot", &"model_root"]:
		var pivot: Node3D = p.get(key)
		if is_instance_valid(pivot): sample[key] = pivot.transform
	var tail = _tail(p)
	if tail != null and tail._last.is_finite(): sample.tail = tail._last
	var sk: Skeleton3D = p._model_skel
	if not is_instance_valid(sk): return sample
	if not clip.has("bone_names"):
		var names := PackedStringArray()
		var reference: Array[Transform3D] = []
		for i in sk.get_bone_count():
			names.append(sk.get_bone_name(i))
			reference.append(sk.get_bone_pose(i))
		clip.bone_names = names
		clip.reference_pose = reference
	var base: Array = clip.reference_pose
	var changed := PackedInt32Array()
	var values: Array[Transform3D] = []
	for i in mini(base.size(), sk.get_bone_count()):
		var xf := sk.get_bone_pose(i)
		if xf != base[i]:
			changed.append(i)
			values.append(xf)
	sample.changed = changed
	sample.values_xf = values
	return sample

func restore(p, clip: Dictionary, sample: Dictionary) -> void:
	p.cruise_morph = sample.morph
	if sample.has("raised"): p.combat.raise_amount = sample.raised
	for key in [&"spin_pivot", &"model_pivot", &"model_root"]:
		var pivot: Node3D = p.get(key)
		if sample.has(key) and is_instance_valid(pivot) and pivot.transform != sample[key]:
			pivot.transform = sample[key]
	var tail = _tail(p)
	if tail != null and sample.has("tail"):
		var original: Vector2 = tail.pitch
		tail.pitch = sample.tail
		tail.apply(1.0)
		tail.pitch = original
	var sk: Skeleton3D = p._model_skel
	if not is_instance_valid(sk) or not sample.has("changed"): return
	if _bound_id != sk.get_instance_id():
		_bound_id = sk.get_instance_id()
		_indices.clear()
		for bone in clip.bone_names: _indices.append(sk.find_bone(bone))
	var changed: PackedInt32Array = sample.changed
	var base: Array = clip.reference_pose
	var values: Array = sample.values_xf
	var j := 0
	for i in _indices.size():
		var xf: Transform3D = base[i]
		if j < changed.size() and changed[j] == i:
			xf = values[j]
			j += 1
		var bone := _indices[i]
		if bone >= 0 and sk.get_bone_pose(bone) != xf: sk.set_bone_pose(bone, xf)
	if sample.has("raised"):
		var salvo := p.get("salvo_pose") as MissileSalvoModifier
		if salvo != null and salvo.movie != null:
			# Playback freezes the modifiers. Rebuild the same transition
			# from the recorded base pose, then apply the recorded joints.
			var fold: Vector2 = sample.get("salvo_fold", Vector2.ZERO)
			salvo.movie.prepare(fold.x)
			if sample.has("salvo_bones"):
				for name in sample.salvo_bones:
					var index := sk.find_bone(name)
					if index >= 0: sk.set_bone_pose_rotation(index, sample.salvo_bones[name])
			salvo.movie.apply(fold.x, fold.y)
			if p._form_weld != null and p._form_weld._flight_form != null:
				p._form_weld._flight_form.apply(sample.morph, true)
	sk.force_update_all_bone_transforms()

func _tail(p):
	var weld = p._form_weld
	return weld._segments if weld != null and "_segments" in weld else null
