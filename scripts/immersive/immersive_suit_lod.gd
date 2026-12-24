extends Node
## 12-22 perf: a Gustav is ~215 separately skinned meshes; a dozen of them in view cost more than the whole city
## (8 of 13.6 ms). Beyond RANGE_M each one draws a single skinned mesh instead - its own parts merged once at load,
## shared by every suit of that model, posed by the same skeleton. Up close, and once shot down, the real parts show.
## The far parts are switched off, not just range-culled: culled ones still moved and re-fitted their skinned bounds
## every frame (19 suits 3-12 km away: ~10 ms). Far suits also pose at FAR_POSE_S and drop the hand overlay.
## 12-23: the merged body now keeps every part's picture (a texture layer each, merged_suit.gdshader), so it takes over
## from MERGE_M already, at the full pose rate; beyond RANGE_M the pose slows down as before.
const FAR_POSE_S := 0.066
const RANGE_M := 700.0
const MERGE_M := 160.0
const LAYER_PX := 128 # a part covers at most ~60 px at MERGE_M in 4K
const TINY_M := 1500.0 # ~20 px tall at 4K: pose at a third of that rate
# 12-23 perf (36 suits: AI + flight 5.2 ms a tick): think and steer every 2nd tick beyond this, every 3rd beyond the next.
const HALF_TICK_M := 500.0
const THIRD_TICK_M := 2500.0
const TICKS_MAX := 4 # 12-24: beyond HALF_TICK_M at most once per drawn frame, or a slow frame's extra ticks make the next one slower still
static var focus := 0 # instance id of the suit in the magnifier: keeps its real parts at any range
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
var _drawn_tick := 0
var far := false # merged body shown
var slow := false # reduced pose rate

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
		if "far_tick" in unit: unit.far_tick = 1
		_swap(false)
		if slow: _set_slow(false)
		lod.queue_free()
		lod = null
		set_process(false)
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var d := cam.global_position.distance_to(unit.global_position)
	var ticks := Engine.get_physics_frames() - _drawn_tick
	_drawn_tick = Engine.get_physics_frames()
	var riding: bool = unit.rider_hidden # on a flight board: the board draws the crew
	if slow and not riding and is_instance_valid(player):
		_anim_wait += _delta
		if _anim_wait >= FAR_POSE_S * (3.0 if d > TINY_M else 1.0):
			player.advance(_anim_wait)
			_anim_wait = 0.0
	var fencing: bool = "melee" in unit and unit.melee != null and unit.melee.busy(unit) # MEL-003: every tick, and in reach of the eye every pose, or the blade trails behind
	if "far_tick" in unit: unit.far_tick = 1 if fencing or focus == unit.get_instance_id() or d < HALF_TICK_M else clampi(ticks, 2 if d < THIRD_TICK_M else 3, TICKS_MAX)
	# low_end_60 has its own merged far model (distant_model_lod.gd)
	var whole := focus != unit.get_instance_id() and not Settings.low_end_60
	var want := riding or whole and d > MERGE_M * (0.95 if far else 1.0)
	if want != far: _swap(want)
	var rest_pose := riding or whole and d > (TINY_M if fencing else RANGE_M) * (0.95 if slow else 1.0)
	if rest_pose != slow: _set_slow(rest_pose)

func _set_slow(on: bool) -> void:
	slow = on
	if is_instance_valid(player):
		if on: _anim_mode = player.callback_mode_process
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if on else _anim_mode
		_anim_wait = randf() * FAR_POSE_S if on else 0.0
	var motion := unit.get_node_or_null("GustavMotionLayer")
	if motion != null: motion.set_far(on)

func _swap(to_far: bool) -> void:
	if to_far == far: return
	far = to_far
	lod.visible = far
	if far:
		shown.clear()
		rest.clear()
	_detach(placeholder, far, Transform3D.IDENTITY)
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
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var g := Geometry.new()
	var root := src[0].transform.affine_inverse()
	for m in src:
		if not offsets.has(m.skin):
			offsets[m.skin] = skin.get_bind_count()
			for b in m.skin.get_bind_count():
				skin.add_bind(m.skin.get_bind_bone(b), m.skin.get_bind_pose(b))
				if m.skin.get_bind_name(b) != &"": skin.set_bind_name(skin.get_bind_count() - 1, m.skin.get_bind_name(b))
		var bone_at: int = offsets[m.skin]
		for s in m.mesh.get_surface_count():
			var a := g.add(m, s, root * m.transform)
			var b: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var count: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var per := b.size() / count
			if per == 4:
				if bone_at > 0: for i in b.size(): b[i] += bone_at
				bones.append_array(b)
				weights.append_array(w)
			else:
				for i in count: for k in 4:
					bones.append(b[i * per + k] + bone_at)
					weights.append(w[i * per + k])
	print("[suit lod] %d parts -> 1, %d tris, %d binds" % [src.size(), g.idx.size() / 3, skin.get_bind_count()])
	return {"mesh": g.mesh(bones, weights), "skin": skin}

## Collects parts into one surface: paint in the vertex colour (alpha = roughness), picture layer in UV2.x.
class Geometry:
	static var _toon: Shader
	static var _layers := {} # part texture -> its small picture
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var pictures: Array[Image] = []
	var layer_of := {}
	var look: BaseMaterial3D # lighting model of the suit, taken from its first painted part

	static func _paint(k: Color) -> Color:
		return Color(sqrt(k.r / 8.0), sqrt(k.g / 8.0), sqrt(k.b / 8.0), k.a)

	func add(m: MeshInstance3D, s: int, xf: Transform3D) -> Array:
		var a := m.mesh.surface_get_arrays(s)
		var mat := m.get_active_material(s)
		var at := v.size()
		v.append_array(xf * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array))
		var turn := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
		for k in turn * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array): n.append(k.normalized())
		var count := v.size() - at
		var tint := Color(0.2, 0.22, 0.21, 0.64)
		var picture: Texture2D = null
		if mat is BaseMaterial3D:
			tint = mat.albedo_color.srgb_to_linear()
			tint.a = clampf(mat.roughness, 0.0, 1.0)
			picture = mat.albedo_texture
			if look == null and mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED: look = mat
		var colors := PackedColorArray()
		if mat is BaseMaterial3D and mat.vertex_color_use_as_albedo and a[Mesh.ARRAY_COLOR] != null:
			for k in a[Mesh.ARRAY_COLOR]: colors.append(_paint(Color(k.r * tint.r, k.g * tint.g, k.b * tint.b, tint.a)))
		else:
			colors.resize(count)
			colors.fill(_paint(tint))
		c.append_array(colors)
		if not layer_of.has(picture):
			layer_of[picture] = pictures.size()
			pictures.append(_picture(picture))
		var layer := PackedVector2Array()
		layer.resize(count)
		layer.fill(Vector2(layer_of[picture], 0.0))
		uv2.append_array(layer)
		if a[Mesh.ARRAY_TEX_UV] != null: uv.append_array(a[Mesh.ARRAY_TEX_UV])
		else: uv.resize(v.size())
		if a[Mesh.ARRAY_INDEX] == null: for i in count: idx.append(at + i)
		else: for i in a[Mesh.ARRAY_INDEX]: idx.append(at + i)
		return a

	func mesh(bones := PackedInt32Array(), weights := PackedFloat32Array()) -> Mesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_INDEX] = idx
		if not bones.is_empty():
			arr[Mesh.ARRAY_BONES] = bones
			arr[Mesh.ARRAY_WEIGHTS] = weights
		var parts := Texture2DArray.new()
		parts.create_from_images(pictures)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://assets/materials/merged_suit.gdshader")
		mat.set_shader_parameter("parts", parts)
		if look != null:
			mat.set_shader_parameter("metallic", look.metallic)
			mat.set_shader_parameter("specular", look.metallic_specular)
			if look.rim_enabled: mat.set_shader_parameter("rim", Vector2(look.rim, look.rim_tint))
			if look.diffuse_mode == BaseMaterial3D.DIFFUSE_TOON:
				if _toon == null:
					_toon = Shader.new()
					_toon.code = mat.shader.code.replace("diffuse_burley, specular_schlick_ggx", "diffuse_toon, specular_toon")
				mat.shader = _toon
		var out := ImporterMesh.new() # for the engine's own detail levels
		out.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mat)
		out.generate_lods(60.0, 25.0, [])
		return out.get_mesh()

	static func _picture(tex: Texture2D) -> Image:
		if _layers.has(tex): return _layers[tex]
		var img: Image = tex.get_image() if tex != null else null
		if img == null:
			img = Image.create(LAYER_PX, LAYER_PX, false, Image.FORMAT_RGB8)
			img.fill(Color.WHITE if tex == null else Color(0.5, 0.5, 0.5))
		if img.is_compressed(): img.decompress()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGB8)
		img.resize(LAYER_PX, LAYER_PX, Image.INTERPOLATE_LANCZOS)
		img.generate_mipmaps()
		img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB)
		_layers[tex] = img
		return img
