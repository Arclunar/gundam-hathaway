extends RefCounted
## Runtime overrides only: imported geometry, UVs, normal maps and animations stay intact.
## Other suits keep their existing material path until they receive individual calibration.
const PRESETS = preload("res://assets/materials/cinematic_suits/presets.gd")
const GRAIN_PATH := "res://assets/materials/cinematic_suits/matte_grain.png"
static var _grain: Texture2D
static var _textures: Dictionary = {}

static func supports(suit_id: int) -> bool:
	return suit_id in [SuitProfile.Id.XI_FINAL, SuitProfile.Id.GUSTAV00]

static func realistic(suit_id: int) -> bool:
	return supports(suit_id) and not Settings.cel_shading

static func apply(mat: StandardMaterial3D, suit_id: int, embedded := false) -> void:
	if mat == null or mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	if suit_id==SuitProfile.Id.GUSTAV00 and mat.resource_name=="Gustav_panel_trim":
		mat.vertex_color_use_as_albedo=true
		return
	if not realistic(suit_id):
		FX.toonify(mat)
		if suit_id==SuitProfile.Id.GUSTAV00: _matte(mat,embedded)
		return
	var key := "xi_final" if suit_id == SuitProfile.Id.XI_FINAL else "gustav"
	var table: Dictionary = PRESETS.DATA.get(key, {})
	# Embedded platform exports have different part numbering; never apply a rider's part table.
	var preset: Dictionary = {} if embedded else table.get(mat.resource_name, {})
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	mat.rim_enabled = false
	mat.metallic_specular = 0.45
	mat.roughness = float(preset.get("roughness", 0.64))
	mat.metallic = float(preset.get("metallic", 0.06))
	if preset.has("orm"):
		var path: String = preset.orm
		if not _textures.has(path):
			_textures[path] = load(path)
		mat.roughness_texture = _textures[path]
		mat.metallic_texture = _textures[path]
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	elif mat.roughness_texture == null:
		if _grain == null:
			_grain = load(GRAIN_PATH)
		mat.roughness_texture = _grain
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	# Keep authored normal maps; reduce the oversharp grain on Xi's existing scanned surface.
	if mat.normal_enabled and mat.normal_texture != null:
		mat.normal_scale *= 0.6
	mat.clearcoat = float(preset.get("clearcoat", 0.05))
	mat.clearcoat_enabled = mat.clearcoat > 0.0 and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
	mat.clearcoat_roughness = 0.55
	mat.set_meta("cinematic_suit_material", key)
	mat.set_meta("cinematic_surface_role", preset.get("role", "paint"))

	if suit_id==SuitProfile.Id.GUSTAV00: _matte(mat,embedded)

const PAINT=preload("res://scripts/flight/gustav_palette.gd").PAINT
static func _matte(mat: StandardMaterial3D,embedded: bool) -> void:
	if mat.emission_enabled or mat.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED or mat.metallic>0.55: return
	var key:=("board/" if embedded else "unit/")+mat.resource_name
	if not PAINT.has(key): return
	var rgb:Array=PAINT[key]
	var tone:float=rgb[2]
	# Independent rig shoulder armor only. Embedded part IDs differ.
	if not embedded and mat.resource_name.get_slice("_",3).to_int() in [4,13,15,58,61,62,66,67,71,94,96,97,141,142,150,159,168]:
		tone=minf(tone,0.24)
	mat.clearcoat_enabled=false
	mat.rim_enabled=false
	mat.metallic_specular=0.13
	mat.roughness_texture=null
	mat.roughness=0.92
	mat.metallic=0.07
	# Warm per-channel correction keeps the original albedo, including decals.
	var value:=clampf(tone*0.68,0.14,0.42)
	var b:=minf(0.82,value/float(rgb[2]))
	var g:=clampf(value*0.81/maxf(rgb[1],0.05),b,1.42)
	var r:=clampf(value*0.62/maxf(rgb[0],0.05),g,2.25)
	mat.albedo_color*=Color(r,g,b,1.0)
