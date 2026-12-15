extends OmniLight3D
## One private receiver bit per model. Layer 1 is the world, 20 the magnifier.
static var _occupied := 0
var body: FlightBody
var _meshes: Array[MeshInstance3D] = []
var _remaining := 0.0
var _gain := 0.0
var _drive := 0.0
const FADE := 0.18

func _init() -> void:
	hide()
	# Never sweep a pink pulse through the hull when switching from rear boost.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	tree_exited.connect(_release_receivers)

func _enter_tree() -> void:
	light_cull_mask = 0
	for index in range(1, 19):
		var bit := 1 << index
		if _occupied & bit: continue
		_occupied |= bit
		light_cull_mask = bit
		break
	# Never share a bit if the scene exceeds the available private layers.
	sync_mode()
	if not light_cull_mask: return
	for mesh: MeshInstance3D in get_parent().find_children("*", "MeshInstance3D", true, false):
		mesh.layers |= light_cull_mask
		_meshes.append(mesh)
	shadow_enabled = false
	light_bake_mode = Light3D.BAKE_DISABLED
	light_specular = 0.2
	omni_attenuation = 0.62

func sync_mode() -> void:
	hide()
	light_energy = 0.0
	_remaining = 0.0
	_drive = 0.0
	set_process(light_cull_mask != 0 and Settings.effect_lighting == Settings.EffectLighting.SELF_ONLY)

func _release_receivers() -> void:
	# Wait until the renderer has detached this light before changing mesh layers.
	for mesh in _meshes:
		if is_instance_valid(mesh): mesh.layers &= ~light_cull_mask
	_meshes.clear()
	_occupied &= ~light_cull_mask

func flash(at: Vector3, tint: Color, gain: float) -> void:
	if not is_processing() or not is_inside_tree(): return
	if _remaining > 0.0 and gain < _gain * (_remaining / FADE): return
	var height := body.profile.target_height
	var pivot := body.model_pivot
	var local := pivot.to_local(at)
	if local.length_squared() > height * height * 2.89: return
	# In the rotating model frame, -Z points forward. Keep the entire unshadowed
	# flash sphere in front of the torso plane, even during recoil and turns.
	if local.z >= 0.0: return
	local.z = minf(local.z, -height * 0.22)
	omni_range = minf(-local.z, height * 0.90)
	position = local - body.model_root.position
	light_specular = 0.0
	light_color = Color(tint, 1.0).lerp(Color.WHITE, 0.45)
	_remaining = FADE
	_gain = gain

func _process(delta: float) -> void:
	if not body.alive or not body.model_root.is_visible_in_tree():
		hide()
		_remaining = 0.0
		_drive = 0.0
		return
	var boosting := body.fm.boosting and body.own_propulsion_enabled()
	_drive = move_toward(_drive, 1.0 if boosting else 0.0, delta * 6.0)
	if _remaining > 0.0:
		light_energy = 11.0 * _gain * smoothstep(0.0, FADE, _remaining)
		_remaining = maxf(0.0, _remaining - delta)
	elif _drive > 0.0:
		var depth := body.profile.target_height * 0.48
		position = Vector3.BACK * depth - body.model_root.position
		omni_range = depth
		light_specular = 0.15
		light_color = body.profile.accent.lerp(Color.WHITE, 0.35)
		light_energy = 3.0 * _drive
	else:
		hide()
		return
	show()
