extends Node3D
## V2-10 Xi beam rifle: same-tick full-range hit test + ART-004 visuals (assets/vfx/xi_beam/).
## Shared by Simulation suits and their support platforms.
const SHADER := preload("res://assets/vfx/xi_beam/xi_beam.gdshader")
const MUZZLE_FLARE := preload("res://assets/vfx/xi_beam/muzzle_flare.png")
const MUZZLE_FLARE_NOSTAR := preload("res://assets/vfx/xi_beam/muzzle_flare_nostar.png") # spec §0: 1P, charge, 3P < 60 m
const IMPACT_FLASH := preload("res://assets/vfx/xi_beam/impact_flash.png")
const IMPACT_RING := preload("res://assets/vfx/xi_beam/impact_ring.png")
const RANGE := 3000.0 # m, spec §3.2 upper bound
const CHARGE_RANGE := 5000.0 # m, charged beam rifle upper bound
const HOLD := 0.11
const FADE := 0.45 # spec §8 v2b
const WIDTH := 4.4
const FLASH_ENERGY := 1.5 # spec §8: impact/muzzle flash energy 6 -> 9, relative to the texture's own level
const RING_COLOR := Color("#8CFFA6") # R7-F: Xi beam is green
const PINK_RING := Color("ff82e1")
const PINK_FLASH := Color(1.15,0.62,1.0)
const RING_ALPHA := 0.45
const MUZZLE_FLASH_M := 12.0
static var _material: ShaderMaterial

## Sphere sweep like Projectile (radius BEAM_HIT_RADIUS) along the muzzle axis, resolved this tick.
static func hitscan(shooter: Node3D, from: Vector3, dir: Vector3, range_m := RANGE) -> Dictionary:
	var space := shooter.get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	shape.radius = Projectile.BEAM_HIT_RADIUS
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.motion = dir * range_m
	query.exclude = [shooter.get_rid()]
	var fractions := space.cast_motion(query)
	if fractions[1] >= 1.0: return {"point": from + dir * range_m, "collider": null}
	var point := from + dir * range_m * fractions[1]
	query.transform.origin = point
	query.motion = Vector3.ZERO
	var victim: Object = null
	for hit in space.intersect_shape(query, 8):
		var c: Object = hit.get("collider")
		if c is Node3D and c.has_method("take_damage"):
			victim = c
			break
	return {"point": point, "collider": victim}

const MAX_SCREEN_FRAC := 0.08 # spec §10.1: overall cap for muzzle/impact sprites (fraction of screen height)
const NEAR_HIT_M := 150.0 # spec §10: impact closer than this -> smaller flash, no ring, tamer sparks

static func _cam_dist(n: Node3D) -> float:
	var cam := n.get_viewport().get_camera_3d() if n.is_inside_tree() else null
	return cam.global_position.distance_to(n.global_position) if cam != null else INF

## Sprite pixel_size for a `size_m` wide sprite, clamped to at most `frac` (and MAX_SCREEN_FRAC) of the screen height.
static func capped_pixel_size(s: Sprite3D, size_m: float, frac := MAX_SCREEN_FRAC) -> float:
	var cam := s.get_viewport().get_camera_3d() if s.is_inside_tree() else null
	if cam != null:
		var dist := maxf(cam.global_position.distance_to(s.global_position), 0.1)
		size_m = minf(size_m, minf(frac, MAX_SCREEN_FRAC) * 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5))
	return size_m / float(s.texture.get_width())

## spec §10/§10.1 muzzle flash: 1P <=3% at x0.5; 3P <=6%, <=4% and fading 60->20 m to 0.3 when the camera is close.
static func muzzle_style(s: Sprite3D, size_m: float) -> float:
	var d := _cam_dist(s)
	s.texture = MUZZLE_FLARE_NOSTAR if Settings.first_person or d < 60.0 else MUZZLE_FLARE
	if Settings.first_person:
		s.pixel_size = capped_pixel_size(s, size_m, 0.03)
		return 0.5
	s.pixel_size = capped_pixel_size(s, size_m, 0.04 if d < 60.0 else 0.06)
	return lerpf(0.3, 1.0, clampf((d - 20.0) / 40.0, 0.0, 1.0))

## 12-11 Penelope mega particle cannons: the same beam in pink.
static var _pink: ShaderMaterial
static func _pink_material() -> ShaderMaterial:
	if _pink == null:
		_pink = _shared_material().duplicate()
		_pink.set_shader_parameter("core_color", Color(1.0, 0.92, 0.98))
		_pink.set_shader_parameter("halo_color", Color(1.0, 0.30, 0.78))
		_pink.set_shader_parameter("bloom_color", Color(0.70, 0.10, 0.50))
	return _pink

static func _shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material

var host: Node3D # D1: the whole beam rides the shooter's translation; direction stays as fired
var host_offset := Vector3.ZERO
var length_m := RANGE
var visual_width_scale := Projectile.RIFLE_VISUAL_WIDTH
var width_m := WIDTH # D7: charge shots are wider
var fade_s := FADE
var age := 0.0
var _beam: MeshInstance3D
var _pink_flash:=false
var _streaming:=false
var _flash: Sprite3D
var _impact: Array[Sprite3D] = []
var _impact_age := -1.0

static func spawn(container: Node, shooter: Node3D, from: Vector3, dir: Vector3, end: Vector3, hit: bool, width_mult := 1.0, pink := false, rifle := true) -> Node3D:
	var fx: Node3D = preload("res://scripts/simulation/xi_beam.gd").new()
	fx.host = shooter
	fx.width_m = WIDTH * width_mult
	if not rifle: fx.visual_width_scale = 1.0
	fx.fade_s = FADE * (1.0 + 0.5 * (width_mult - 1.0)) # E11: charge afterglow lasts longer (x1.75 at full)
	fx.length_m = maxf(from.distance_to(end), 1.0)
	fx.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # placed every frame in _process
	container.add_child(fx)
	fx.global_position = from
	# Node Y axis = beam direction (shader convention).
	var up := dir.normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.97 else Vector3.RIGHT).normalized()
	fx.global_basis = Basis(side, up, side.cross(up)).orthonormalized()
	fx.host_offset = from - shooter.global_position
	fx._pink_flash = pink
	if shooter is FlightBody: shooter.suit_flash(from, PINK_RING if pink else RING_COLOR, clampf(sqrt(width_mult), 0.7, 1.45))
	fx._build(end, hit)
	container.get_tree().call_group(&"beam_smoke",&"push_beam_smoke",from,end,pink)
	if hit: fx.contact(end)
	if pink:
		fx._beam.material_override = _pink_material()
		if shooter is FlightBody and shooter.profile != null and shooter.profile.id == SuitProfile.Id.PENELOPE: # a flight board has no profile
			fx._style_flight_beam()
	preload("res://scripts/world/beam_bounce.gd").register(fx,PINK_RING if pink else RING_COLOR,clampf(sqrt(width_mult),0.7,1.45))
	return fx

## 12-11 STREAM mode: one beam kept alive and re-aimed every tick; once calls stop it fades like a shot.
var _arc_wait := 0.0
var _smoke_wait := 0.0

func contact(at: Vector3) -> void:
	if _arc_wait > 0.0: return
	preload("res://scripts/world/beam_contact.gd").spawn(get_parent(),at,global_basis.y,_pink_flash)
	_arc_wait = 0.15

func sustain(from: Vector3, dir: Vector3, end: Vector3) -> void:
	if _smoke_wait <= 0.0:
		get_tree().call_group(&"beam_smoke",&"push_beam_smoke",from,end,_pink_flash)
		_smoke_wait = 0.033
	_streaming=true
	age = 0.0
	length_m = maxf(from.distance_to(end), 1.0)
	global_position = from
	var up := dir.normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.97 else Vector3.RIGHT).normalized()
	global_basis = Basis(side, up, side.cross(up)).orthonormalized()
	if is_instance_valid(host):
		host_offset = from - host.global_position
		if host is FlightBody: host.suit_flash(from, PINK_RING if _pink_flash else RING_COLOR)
	if is_instance_valid(_beam):
		_beam.set_instance_shader_parameter("length_m", length_m)
		_beam.set_instance_shader_parameter("age", 0.0)
		_beam.set_instance_shader_parameter("flash_gain",0.0)
		_beam.extra_cull_margin = length_m

# Rise with the muzzle pulse. The beam afterimage lasts longer than
# the reflected flash. A refreshed stream remains continuously lit.
func bounce_strength() -> float:
	var rise:=0.85 if _streaming else lerpf(0.36,1.0,smoothstep(0.0,0.058,age))
	return rise*(1.0-smoothstep(0.095,0.182,age))

static var _flight_pink: ShaderMaterial
func _style_flight_beam() -> void:
	if _flight_pink == null:
		_flight_pink = _pink_material().duplicate()
		_flight_pink.set_shader_parameter("core_frac",0.34)
		_flight_pink.set_shader_parameter("core_energy",3.2)
		_flight_pink.set_shader_parameter("halo_color",Color("ff25c1"))
		_flight_pink.set_shader_parameter("glow_tight",9.5)
	_beam.material_override = _flight_pink

static var _shared_quad: QuadMesh

func _build(end: Vector3, hit: bool) -> void:
	_beam = MeshInstance3D.new()
	if _shared_quad == null:
		_shared_quad = QuadMesh.new()
		_shared_quad.size = Vector2(1, 1)
		_shared_quad.center_offset = Vector3(0, 0.5, 0)
		_shared_quad.subdivide_depth = 63
	_beam.mesh = _shared_quad
	_beam.material_override = _shared_material()
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.extra_cull_margin = length_m # vertex shader moves geometry far from the quad bounds
	add_child(_beam)
	_beam.set_instance_shader_parameter("length_m", length_m)
	_beam.set_instance_shader_parameter("width_m", width_m)
	_beam.set_instance_shader_parameter("visual_width_scale", visual_width_scale)
	_beam.set_instance_shader_parameter("hold", HOLD)
	_beam.set_instance_shader_parameter("fade", fade_s)
	_beam.set_instance_shader_parameter("age", 0.0)
	_beam.set_instance_shader_parameter("flash_gain",0.0 if Settings.first_person else 1.0)
	_flash = Sprite3D.new()
	_flash.texture = MUZZLE_FLARE
	_flash.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_flash.shaded = false
	_flash.modulate = Color(FLASH_ENERGY, FLASH_ENERGY, FLASH_ENERGY)
	if _pink_flash: _flash.modulate *= PINK_FLASH
	_flash.pixel_size = MUZZLE_FLASH_M / float(MUZZLE_FLARE.get_width())
	add_child(_flash)
	if hit:
		_impact_age = 0.0
		for tex in [IMPACT_FLASH, IMPACT_RING]:
			var s := Sprite3D.new()
			s.texture = tex
			if _pink_flash: s.modulate = PINK_RING if tex == IMPACT_RING else PINK_FLASH
			s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			s.shaded = false
			s.no_depth_test = false
			s.top_level = true
			add_child(s)
			s.global_position = end
			_impact.append(s)

func _process(delta: float) -> void:
	_arc_wait -= delta
	_smoke_wait -= delta
	age += delta
	# D1: hold and afterglow both stay in the shooter's moving frame (translation only).
	if is_instance_valid(host): global_position = host.get_global_transform_interpolated().origin + host_offset # VR draws between ticks; elsewhere the plain position
	if is_instance_valid(_beam): _beam.set_instance_shader_parameter("age", age)
	(_beam.material_override as ShaderMaterial).set_shader_parameter("root_fade_m", 8.0 if Settings.first_person else 4.0) # spec §10.6: 1P 25 -> 8 m (near end read too dark vs film)
	if is_instance_valid(_flash):
		var level := muzzle_style(_flash, MUZZLE_FLASH_M) * FLASH_ENERGY
		_flash.modulate = Color(level, level, level, 1.0 - clampf(age / HOLD, 0.0, 1.0))
		if _pink_flash: _flash.modulate *= PINK_FLASH
	if _impact_age >= 0.0:
		_impact_age += delta
		var cam := get_viewport().get_camera_3d()
		var distance_gain := clampf(cam.global_position.distance_to(_impact[0].global_position) / 400.0, 0.6, 2.5) if cam != null else 1.0
		# spec §8: flash grows in 40 ms, holds the peak 40 ms, then 160 ms ease-out decay.
		var grow := 1.0 - pow(1.0 - clampf(_impact_age / 0.04, 0.0, 1.0), 3.0)
		var decay := clampf((_impact_age - 0.08) / 0.16, 0.0, 1.0)
		var k_ring := clampf(_impact_age / 0.30, 0.0, 1.0)
		var ease_ring := 1.0 - pow(1.0 - k_ring, 3.0)
		var near := _cam_dist(_impact[0]) < NEAR_HIT_M
		# spec §10.2: in 1P the flash sits on the reticle -> <=5% at x0.6 (the HUD canvas draws above it).
		_impact[0].pixel_size = capped_pixel_size(_impact[0], lerpf(8.0, 110.0, grow) * distance_gain, 0.05 if Settings.first_person else (0.08 if near else 0.12))
		_impact[1].visible = not near
		var flash_level := FLASH_ENERGY * (0.6 if Settings.first_person else 1.0)
		_impact[0].modulate = Color(flash_level, flash_level, flash_level, pow(1.0 - decay, 2.0))
		if _pink_flash: _impact[0].modulate *= PINK_FLASH
		_impact[1].pixel_size = capped_pixel_size(_impact[1], lerpf(20.0, 200.0, ease_ring) * distance_gain, 0.10)
		_impact[1].modulate = Color(PINK_RING if _pink_flash else RING_COLOR, RING_ALPHA * (1.0 - k_ring))
	if age > HOLD + fade_s: queue_free()

