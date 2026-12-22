extends Node
## 12-22 perf: a Gustav is ~215 separately skinned meshes; a dozen of them in view cost more than the whole city
## (8 of 13.6 ms). Beyond RANGE_M each one draws a single skinned mesh instead - its own parts merged once at load,
## shared by every suit of that model, posed by the same skeleton. Up close, and once shot down, the real parts show.
## The far parts are switched off, not just range-culled: culled ones still moved and re-fitted their skinned bounds
## every frame (19 suits 3-12 km away: ~10 ms). Far suits also pose at FAR_POSE_S and drop the hand overlay.
const FAR_POSE_S := 0.066
const RANGE_M := 700.0
const TINY_M := 1500.0 # ~20 px tall at 4K: pose at a third of that rate
static var focus := 0 # instance id of the suit in the magnifier: keeps its real parts at any range
static var _tex_tint := {}
static var _cache := {} # model path -> {mesh, skin}
var unit: Node3D
var lod: MeshInstance3D
var parts: Array[GeometryInstance3D] = []
var shown: Array[bool] = []
var rest: Array[Transform3D] = []
var placeholder: Node3D
var player: AnimationPlayer
var _anim_mode := AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
var _anim_wait := 0.0
var far := false

static func attach(u: Node3D) -> void:
	var n := new()
	n.unit = u
	u.add_child(n)
	n._setup()

## Merge ahead of time (standby suits build during loading, not mid-fight).
static func warm(u: Node3D) -> void:
	var skinned := _skinned(u)
	if skinned.size() >= 40 and not _cache.has(u.profile.model_path): _cache[u.profile.model_path] = _merge(skinned)

static func _skinned(u: Node3D) -> Array[MeshInstance3D]:
	var skel: Skeleton3D
	var skinned: Array[MeshInstance3D] = []
	if u.model_root == null: return skinned
	for m: MeshInstance3D in u.model_root.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin == null or not m.visible: continue
		var s := m.get_node_or_null(m.skeleton) as Skeleton3D
		if skel == null: skel = s
		if s == skel and s != null: skinned.append(m)
	return skinned

func _setup() -> void:
	var skinned := _skinned(unit)
	if skinned.size() < 40: return # already a merged model
	warm(unit)
	var key: String = unit.profile.model_path
	var skel := skinned[0].get_node(skinned[0].skeleton)
	if unit.rig != null: placeholder = unit.rig.get_node_or_null("Placeholder")
	if unit.model_anim != null: player = unit.model_anim.player
	lod = MeshInstance3D.new()
	lod.name = "ImmersiveFarBody"
	lod.mesh = _cache[key].mesh
	lod.skin = _cache[key].skin
	lod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lod.visible = false
	lod.transform = skinned[0].transform
	skinned[0].get_parent().add_child(lod)
	lod.skeleton = lod.get_path_to(skel)
	parts.assign(skinned)

func _process(_delta: float) -> void:
	if lod == null or not is_instance_valid(lod): return
	if not unit.alive or (unit.has_method("crashing") and unit.crashing()): # wrecks lose parts: back to the real model
		if "far_tick" in unit: unit.far_tick = false
		_swap(false)
		lod.queue_free()
		lod = null
		set_process(false)
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var d := cam.global_position.distance_to(unit.global_position)
	if far and is_instance_valid(player):
		_anim_wait += _delta
		if _anim_wait >= FAR_POSE_S * (3.0 if d > TINY_M else 1.0):
			player.advance(_anim_wait)
			_anim_wait = 0.0
	if "far_tick" in unit: unit.far_tick = d > TINY_M and focus != unit.get_instance_id()
	# low_end_60 has its own merged far model (distant_model_lod.gd)
	var want := d > RANGE_M * (0.95 if far else 1.0) and focus != unit.get_instance_id() and not Settings.low_end_60
	if want != far: _swap(want)

func _swap(to_far: bool) -> void:
	if to_far == far: return
	far = to_far
	lod.visible = far
	if far:
		shown.clear()
		rest.clear()
	_detach(placeholder, far, Transform3D.IDENTITY)
	if is_instance_valid(player):
		if far: _anim_mode = player.callback_mode_process
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if far else _anim_mode
		_anim_wait = randf() * FAR_POSE_S if far else 0.0
	var motion := unit.get_node_or_null("GustavMotionLayer")
	if motion != null: motion.set_far(far)
	for i in parts.size():
		var m := parts[i] as MeshInstance3D
		if far:
			shown.append(is_instance_valid(m) and m.visible)
			rest.append(m.transform if is_instance_valid(m) else Transform3D.IDENTITY)
		if not is_instance_valid(m): continue
		m.visible = not far and shown[i]
		_detach(m, far, rest[i])
		RenderingServer.instance_attach_skeleton(m.get_instance(), RID() if far else m.get_skin_reference().get_skeleton())

## A hidden node that is top-level no longer gets every move of the suit pushed to it.
static func _detach(n: Node3D, off: bool, local: Transform3D) -> void:
	if not is_instance_valid(n) or (off and n.visible): return
	n.top_level = off
	if not off: n.transform = local

static func _merge(src: Array[MeshInstance3D]) -> Dictionary:
	var skin := Skin.new()
	var offsets := {}
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()
	var root := src[0].transform.affine_inverse()
	for m in src:
		if not offsets.has(m.skin):
			offsets[m.skin] = skin.get_bind_count()
			for b in m.skin.get_bind_count():
				skin.add_bind(m.skin.get_bind_bone(b), m.skin.get_bind_pose(b))
				if m.skin.get_bind_name(b) != &"": skin.set_bind_name(skin.get_bind_count() - 1, m.skin.get_bind_name(b))
		var bone_at: int = offsets[m.skin]
		var xf := root * m.transform
		for s in m.mesh.get_surface_count():
			var a := m.mesh.surface_get_arrays(s)
			var at := v.size()
			var verts: PackedVector3Array = xf * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var per: int = (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() / verts.size()
			v.append_array(verts)
			var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			for k in normals: n.append((xf.basis * k).normalized())
			var tint := _tint(m.get_active_material(s))
			for i in verts.size():
				c.append(tint)
				for k in 4:
					bones.append(int(a[Mesh.ARRAY_BONES][i * per + k]) + bone_at)
					weights.append(a[Mesh.ARRAY_WEIGHTS][i * per + k])
			if a[Mesh.ARRAY_INDEX] == null: for i in verts.size(): idx.append(at + i)
			else: for i in a[Mesh.ARRAY_INDEX]: idx.append(at + i)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.6
	mesh.surface_set_material(0, mat)
	print("[suit lod] %d parts -> 1, %d tris, %d binds" % [src.size(), idx.size() / 3, skin.get_bind_count()])
	return {"mesh": mesh, "skin": skin}

## Average colour of a part's material (a texture is read through its smallest mip).
static func _tint(mat: Material) -> Color:
	if not mat is BaseMaterial3D: return Color(0.2, 0.22, 0.21)
	var col: Color = mat.albedo_color
	if mat.albedo_texture == null: return col.srgb_to_linear()
	if not _tex_tint.has(mat.albedo_texture):
		var img: Image = mat.albedo_texture.get_image()
		if img != null and img.is_compressed(): img.decompress()
		if img != null: img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
		_tex_tint[mat.albedo_texture] = img.get_pixel(0, 0) if img != null else Color(0.5, 0.5, 0.5)
	return (col * _tex_tint[mat.albedo_texture]).srgb_to_linear()
