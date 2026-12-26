extends Node3D
## 12-24 user: a suit cut down by a saber, after the film (assets/arts/visual, 古斯塔夫被切坠毁): a fan of sparks where the blade
## went through, a moment of nothing, then the hull glows red from inside, the cut opens in white-hot gaps that spit bright
## matter faster and faster until the suit blows up. No flames, no smoke.
const HEAT := preload("res://assets/vfx/cut/cut_heat.gdshader")
const SPURT := preload("res://assets/vfx/cut/cut_spurt.gdshader")
const LIGHT_UP_S := 0.10 # from where the blade went in to where it came out
const FAN := 90 # sparks behind the blade
const FAN_S := 0.45
const OPEN_S := 0.55 # the hull starts to glow
const BLOW_S := 2.0 # FlightBody.FELLED_S
const BURSTS := 4
const DROPS := 6 # per burst
const SPARKS := 6 # per burst
var _unit: Node3D
var _line := Vector3.RIGHT # the stroke in the hull's frame, unit length
var _side := Vector3.BACK # towards the attacker, hull frame
var _h := 20.0 # suit height, m
var _t := 0.0
var _heat: ShaderMaterial
var _hull: Array[Node] = []
var _spark: MultiMesh
var _spurt: MultiMesh
var _aura: MultiMesh
var _lamp: OmniLight3D
static var _spurt_quad: QuadMesh # outlives the node, or its shader is compiled again for the next one

static func start(parent: Node, unit: Node3D, stroke: Vector3, away: Vector3, height: float) -> void:
	var c := new()
	c.name = "CutFire"
	c.top_level = true
	c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var frame := unit.global_basis.orthonormalized().inverse()
	c._unit = unit
	c._line = frame * stroke
	c._side = frame * -away
	c._h = height
	c._heat = ShaderMaterial.new()
	c._heat.shader = HEAT
	c._heat.set_shader_parameter("height", height)
	if is_instance_valid(unit.model_root): c._hull = unit.model_root.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.is_visible_in_tree())
	for m: MeshInstance3D in c._hull: m.material_overlay = c._heat
	c._aura = c._batch(FX._mexpl_quad(FX._mexpl_mat("../xi_beam/muzzle_flare_nostar", true, true)), 1)
	c._spark = c._batch(FX._mexpl_quad(FX._mexpl_mat("expl_glow", true, true)), FAN + BURSTS * SPARKS)
	c._spurt = c._batch(_spurt_mesh(), BURSTS * (1 + DROPS))
	c._lamp = Settings.effect_light()
	c._lamp.omni_range = height * 2.5
	c._lamp.shadow_enabled = false
	c.add_child(c._lamp)
	parent.add_child(c)
	c._process(0.0)

static func _spurt_mesh() -> QuadMesh:
	if _spurt_quad == null:
		_spurt_quad = QuadMesh.new()
		_spurt_quad.material = ShaderMaterial.new()
		_spurt_quad.material.shader = SPURT
	return _spurt_quad

## Draws both shaders once, so that the first kill does not stutter.
static func warm_up(parent: Node3D, at: Vector3) -> void:
	var heat := ShaderMaterial.new()
	heat.shader = HEAT
	for i in 2:
		var m := MeshInstance3D.new()
		m.mesh = BoxMesh.new() if i == 0 else _spurt_mesh()
		if i == 0: m.material_overlay = heat
		parent.add_child(m)
		m.global_position = at
		parent.get_tree().create_timer(0.2).timeout.connect(m.queue_free)

func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	m.use_custom_data = true
	m.mesh = mesh
	m.instance_count = count
	node.multimesh = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -90.0, Vector3.ONE * 180.0)
	add_child(node)
	return m

## A quad whose long side lies along `dir` as the camera sees it.
func _put(m: MultiMesh, i: int, at: Vector3, dir: Vector3, length: float, width: float, tint: Color, eye: Basis, age := 0.0, seed_ := 0.0, round_ := 0.0) -> void:
	var v := dir * eye
	var w := maxf(width, 0.001)
	m.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, maxf(length * Vector2(v.x, v.y).length(), w), 1.0)), at))
	m.set_instance_color(i, tint)
	m.set_instance_custom_data(i, Color(atan2(v.x, v.y), age, seed_, round_))

static func _rnd(x: float) -> float: return fposmod(sin(x * 12.9898) * 43758.5453, 1.0)

func _exit_tree() -> void:
	for m in _hull: if is_instance_valid(m): m.material_overlay = null

func _process(delta: float) -> void:
	if not is_instance_valid(_unit) or not _unit.is_inside_tree() or not _unit.crashing():
		queue_free()
		return
	_t += delta
	var pose := _unit.get_global_transform_interpolated() # where the hull is drawn (VR smooths it between ticks)
	global_position = pose.origin
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_basis.orthonormalized() if cam != null else Basis.IDENTITY
	var frame := pose.basis.orthonormalized()
	var line := frame * _line
	var side := frame * _side
	var across := line.cross(side).normalized()
	var half := _h * lerpf(0.2, 0.36, absf(_line.y)) # a suit is taller than it is wide
	var mid := side * _h * 0.12
	var heat := 0.72 * smoothstep(OPEN_S, OPEN_S + 0.75, _t) + 0.28 * smoothstep(BLOW_S - 0.4, BLOW_S, _t)
	_heat.set_shader_parameter("to_cut", Projection(Transform3D(Basis(line, across, side), global_position).affine_inverse()))
	_heat.set_shader_parameter("half_len", half)
	_heat.set_shader_parameter("heat", heat)
	_heat.set_shader_parameter("seam", minf(_t / 0.04, 1.0) * exp(-_t * 5.0))
	_heat.set_shader_parameter("time", _t)
	# the fan behind the blade: dense long streaks first, then flying dashes
	var flash := exp(-_t * 11.0)
	for i in (FAN if _t - delta <= LIGHT_UP_S + FAN_S else 0):
		var k := _rnd(i + 0.5)
		var age := _t - LIGHT_UP_S * k
		var life := FAN_S * (0.35 + 0.65 * _rnd(i + 40.0))
		var cool := clampf(1.0 - age / life, 0.0, 1.0) if age >= 0.0 else 0.0
		var dir := (side * (0.25 + 0.6 * _rnd(i + 80.0)) + across * lerpf(-1.2, 1.2, _rnd(i + 120.0)) + line * lerpf(-0.5, 0.8, k)).normalized()
		var gone := _h * (0.5 + 0.8 * _rnd(i + 160.0)) * (1.0 - exp(-age * 5.0))
		_put(_spark, i, mid + line * lerpf(-half, half, k) + dir * gone, dir, _h * (0.04 + 0.4 * exp(-age * 12.0)), _h * 0.011 * cool,
			Color(4.0, 0.6 + 2.2 * cool, 0.7 * cool * cool), eye)
	var n := FAN
	var s := 0
	for b in (BURSTS if _t > OPEN_S or delta == 0.0 else 0):
		var period := 0.5 + 0.25 * _rnd(b + 3.0)
		var clock := _t - OPEN_S - 0.2 + period * _rnd(b + 11.0)
		var seed_ := b * 7.31 + floorf(clock / period) * 3.77
		var age := fposmod(clock, period)
		var a := age / period
		var power := (0.6 + 0.4 * _rnd(seed_)) * (0.6 + 0.5 * heat) if _t - age > OPEN_S + 0.15 else 0.0
		var from := mid + line * half * lerpf(-0.4, 0.45, _rnd(seed_ + 1.0)) # the ends of the straight line can miss the hull
		var way := (side * 0.6 + Vector3.UP * 0.35 + across * lerpf(-1.0, 1.0, _rnd(seed_ + 2.0)) + line * lerpf(-0.5, 0.5, _rnd(seed_ + 3.0))).normalized()
		var wide := _h * 0.22 * power * minf(age / 0.05, 1.0)
		_put(_spurt, s, from + way * _h * 0.2 * (1.0 - exp(-age * 4.0)), way, wide * (1.9 - 0.7 * a), wide * (0.8 + 0.5 * a), Color.WHITE, eye, a, _rnd(seed_ + 4.0))
		s += 1
		for i in DROPS:
			var q := seed_ + i * 1.7
			var dir := (way + Vector3(_rnd(q + 5.0) - 0.5, _rnd(q + 6.0) - 0.5, _rnd(q + 7.0) - 0.5) * 1.6).normalized()
			var speed := _h * (0.7 + 1.0 * _rnd(q + 8.0))
			_put(_spurt, s, from + dir * speed * age + Vector3.DOWN * 9.0 * age * age, dir, _h * 0.08 * power, _h * 0.06 * power, Color.WHITE, eye, 0.3 + 0.7 * a, _rnd(q + 9.0), 1.0)
			s += 1
		for i in SPARKS:
			var q := seed_ + i * 2.13
			var cool := maxf(1.0 - age / (0.4 * (0.5 + 0.5 * _rnd(q + 12.0))), 0.0) if power > 0.0 else 0.0
			var dir := (way * 0.6 + side * 0.3 + Vector3(_rnd(q + 13.0) - 0.5, _rnd(q + 14.0) - 0.5, _rnd(q + 15.0) - 0.5) * 1.8).normalized()
			_put(_spark, n, from + dir * _h * (1.0 + _rnd(q + 16.0)) * (1.0 - exp(-age * 3.0)) * 0.6, dir, _h * 0.09 * cool, _h * 0.012 * cool, Color(4.0, 0.6 + 2.0 * cool, 0.6 * cool), eye)
			n += 1
	var glow := heat * (0.85 + 0.15 * sin(_t * 41.0) * sin(_t * 27.0))
	_put(_aura, 0, Vector3.ZERO, eye.y, _h * 2.2, _h * 2.2, Color(1.0, 0.42, 0.07) * (0.7 * glow + 0.5 * flash), eye) # behind the hull: its outline stays
	_lamp.position = mid + side * _h * 0.25
	_lamp.light_color = Color(1.0, 0.75, 0.35).lerp(Color(1.0, 0.3, 0.1), smoothstep(0.2, OPEN_S, _t))
	_lamp.light_energy = 6.0 * flash + 1.2 * glow
