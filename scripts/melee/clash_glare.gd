extends Node3D
## MEL-001: the light where two beam sabers press on each other. Fed every tick by the bind; fades out by itself when
## the feeding stops. `burst` = the moment the blades hit.
const FLARE := preload("res://assets/vfx/xi_beam/muzzle_flare_nostar.png")
const FADE_S := 0.16
# metres for a 28 m suit
const CORE_M := 7.0
const HALO_M := 30.0
const RANGE_M := 75.0
const LIGHT := 9.0
var _core: Sprite3D
var _halo: Sprite3D
var _lamp: OmniLight3D
var _sparks: GPUParticles3D
var _level := 0.0
var _want := 0.0
var _burst := 1.0
var _fed := 0.0
var _t := randf() * 10.0
var _press: AudioStreamPlayer3D # only in a bind (sound())
var _strain := 0.0
static var _kept := {} # materials outlive the node, or their shaders are compiled again for the next bind

static func spawn(parent: Node, at: Vector3, tint: Color, size: float) -> Node3D:
	var g := new()
	g.name = "ClashGlare"
	parent.add_child(g)
	g.global_position = at
	g._halo = g._sprite(HALO_M * size, tint.lerp(Color.WHITE, 0.35))
	g._core = g._sprite(CORE_M * size, Color.WHITE)
	g._lamp = OmniLight3D.new()
	g._lamp.light_color = tint.lerp(Color.WHITE, 0.6)
	g._lamp.omni_range = RANGE_M
	g._lamp.omni_attenuation = 0.8
	g._lamp.light_specular = 0.6
	g._lamp.shadow_enabled = false
	g._lamp.visible = Settings.dynamic_effect_lights
	g.add_child(g._lamp)
	g._sparks = _spark_jet(size)
	g.add_child(g._sparks)
	return g

## One emitter for the whole bind; a new FX.hit_spark node every 0.09 s cost frame time.
static func _spark_jet(size: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 60
	p.lifetime = 0.35
	p.local_coords = true # the bind flies at up to 150 m/s
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	if _kept.has(size):
		p.process_material = _kept[size][0]
		p.draw_pass_1 = _kept[size][1]
		return p
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 105.0
	pm.initial_velocity_min = 14.0 * size
	pm.initial_velocity_max = 55.0 * size
	pm.gravity = Vector3(0, -30, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	p.process_material = pm
	var m := QuadMesh.new()
	m.size = Vector2(0.08, 1.5) * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(3.0, 2.3, 1.2)
	m.material = mat
	p.draw_pass_1 = m
	_kept[size] = [pm, m]
	return p

func _sprite(width: float, tint: Color) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = FLARE
	s.pixel_size = width / FLARE.get_width()
	s.set_meta("tint", tint)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = FLARE
	s.material_override = mat
	_kept["sprite"] = mat
	add_child(s)
	return s

## `toward`: which way the pressure goes; the sparks spray onto the weaker one.
func feed(at: Vector3, strength: float, toward := Vector3.ZERO) -> void:
	global_position = at
	_sparks.quaternion = Quaternion(Vector3.UP, (Vector3.UP * 0.6 + toward * 2.0).normalized())
	_want = strength
	_strain = minf(toward.length(), 1.0)
	_fed = 0.05
	if not _sparks.emitting: _sparks.emitting = true # a long frame may have starved it

## The two blades grind on each other for as long as the light is fed.
func sound() -> void:
	_press = Audio.make_loop_3d("saber_bind", 4500.0)
	if _press.stream == null: return
	add_child(_press)
	_press.play(randf() * _press.stream.get_length())

func burst() -> void:
	_burst = 1.0

func _process(delta: float) -> void:
	_t += delta
	_fed -= delta
	if _fed <= 0.0: _want = 0.0
	if _fed <= 0.0 and _sparks.emitting: _sparks.emitting = false
	_level = move_toward(_level, _want, delta / (0.03 if _want > _level else FADE_S))
	_burst *= exp(-delta * 9.0)
	if _fed <= 0.0 and _level <= 0.0 and _burst < 0.05: # not while fed: rebuilding it at every exchange cost 30-50 ms
		queue_free()
		return
	# uneven crackle, never a steady lamp
	var crackle := 0.8 + 0.2 * sin(_t * 71.0) * sin(_t * 43.0) + randf_range(-0.12, 0.12)
	var glow := _level * crackle + _burst * 1.4
	if _press != null: # sounds as uneven as it looks, and strained when one side gives way
		_press.volume_db = linear_to_db(maxf(_level * crackle, 0.001)) + 2.0
		_press.max_db = _press.volume_db
		_press.pitch_scale = lerpf(_press.pitch_scale, 0.94 + 0.2 * _strain, 1.0 - exp(-6.0 * delta))
	var cam := get_viewport().get_camera_3d()
	var clear := smoothstep(14.0, 50.0, cam.global_position.distance_to(global_position)) if cam != null else 1.0 # never washes out the view
	for s: Sprite3D in [_core, _halo]:
		var c: Color = s.get_meta("tint") * (clear * glow * (1.8 if s == _core else 0.45))
		c.a = 1.0
		(s.material_override as StandardMaterial3D).albedo_color = c
		s.scale = Vector3.ONE * (0.75 + 0.25 * crackle + 0.7 * _burst)
	_lamp.light_energy = LIGHT * glow
