extends Node3D
## 12-24 user: a suit cut down by a saber burns along the cut until it blows up: a molten line across the hull, flames
## running along it and sparks thrown out where the blade left. Same materials as the falling wreck's own fire.
const CORES := 14
const FLAMES := 18
const SPARKS := 48
const LIGHT_UP_S := 0.12 # from where the blade went in to where it came out
var _unit: Node3D
var _line := Vector3.RIGHT # the stroke in the hull's frame, unit length
var _side := Vector3.BACK # towards the attacker, hull frame
var _h := 20.0 # suit height, m
var _t := 0.0
var _glow: MultiMesh
var _fire: MultiMesh
var _lamp: OmniLight3D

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
	c._glow = c._batch("expl_glow", CORES + SPARKS)
	c._fire = c._batch("expl_veins", FLAMES)
	c._lamp = Settings.effect_light()
	c._lamp.light_color = Color(1.0, 0.55, 0.2)
	c._lamp.omni_range = height * 2.5
	c._lamp.shadow_enabled = false
	c.add_child(c._lamp)
	parent.add_child(c)
	c._process(0.0)

func _batch(tex: String, count: int) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	m.use_custom_data = true
	m.mesh = FX._mexpl_quad(FX._mexpl_mat(tex, true, true))
	m.instance_count = count
	node.multimesh = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -90.0, Vector3.ONE * 180.0)
	add_child(node)
	return m

func _put(m: MultiMesh, i: int, at: Vector3, size: float, tint: Color, angle := 0.0, phase := 0.0) -> void:
	m.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * maxf(size, 0.001)), at))
	m.set_instance_color(i, tint)
	m.set_instance_custom_data(i, Color(angle, phase, 0, 0))

func _process(delta: float) -> void:
	if not is_instance_valid(_unit) or not _unit.is_inside_tree() or not _unit.crashing():
		queue_free()
		return
	_t += delta
	global_position = _unit.global_position
	var frame := _unit.global_basis.orthonormalized()
	var line := frame * _line
	var side := frame * _side
	var across := line.cross(side).normalized()
	var half := _h * lerpf(0.2, 0.36, absf(_line.y)) # a suit is taller than it is wide
	var mid := side * _h * 0.17 # on the armour, not inside it
	var lit := clampf(_t / LIGHT_UP_S, 0.0, 1.0)
	var crackle := 0.85 + 0.15 * sin(_t * 47.0) * sin(_t * 29.0)
	for i in CORES:
		var k := i / float(CORES - 1)
		var on := 1.0 if k <= lit else 0.0
		var heat := on * crackle * (0.85 + 0.3 * sin(i * 2.4 + _t * 19.0))
		_put(_glow, i, mid + line * lerpf(-half, half, k), _h * 0.15 * (0.6 + 0.4 * sin(PI * k)), Color(3.2 * heat, 1.5 * heat, 0.42 * heat, on))
	for i in FLAMES: # they run along the cut and stream off its far end
		var phase := fposmod(_t * 1.9 + i * 0.38197, 1.0)
		var k := fposmod(i * 0.61803, 1.0)
		var angle := i * 2.4 + _t * 3.0
		var at := mid + line * (lerpf(-half, half, k) + phase * _h * 0.38) + across * sin(angle) * _h * 0.05 + Vector3.UP * phase * _h * 0.1
		_put(_fire, i, at, _h * 0.3 * (0.55 + 0.75 * phase) if k <= lit else 0.0, Color(2.6, 1.15 - 0.8 * phase, 0.12, 1.0 - phase * phase), angle, phase)
	for i in SPARKS:
		var life := 0.45 + 0.35 * fposmod(i * 0.7549, 1.0)
		var age := fposmod(_t + i * 0.137, life)
		var born := _t - age
		var seed_ := i * 12.9898 + floorf((_t + i * 0.137) / life) * 78.233
		var dir := (line + across * sin(seed_) * 0.42 + side * (0.25 + 0.35 * cos(seed_ * 1.7))).normalized()
		var at := mid + line * half * (0.4 + 0.6 * absf(sin(seed_ * 0.7))) + dir * _h * (2.2 + sin(seed_ * 2.3)) * age + Vector3.DOWN * 12.0 * age * age
		var cool := 1.0 - age / life
		_put(_glow, CORES + i, at, _h * 0.026 * (0.5 + cool) if born >= LIGHT_UP_S * 0.5 else 0.0, Color(3.4 * cool, 1.9 * cool * cool, 0.35 * cool, 1.0))
	_lamp.position = mid + side * _h * 0.1
	_lamp.light_energy = 5.0 * lit * crackle
