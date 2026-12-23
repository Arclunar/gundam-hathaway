extends Node3D
## MEL-001: beam saber blade made of light only (beam_saber.gdshader). Points along local -Z; `rear` > 0 adds a second
## blade along +Z. Ignites by shooting out of the grip.
const SHADER := preload("res://assets/vfx/saber/beam_saber.gdshader")
const REACH := 1.7
const IGNITE_S := 0.14
static var _metal: StandardMaterial3D # kept, or its shader is compiled again for every blade
var _parts: Array = [] # [material, full length]
var _t := 0.0
var _shown := 1.0
var boost := 1.0 # brighter while pressed against another blade

class Lamp:
	extends Node3D
	var length_m := 15.0
	func bounce_strength() -> float:
		return 1.0

static func make(front: float, rear: float, tint: Color) -> Node3D:
	var root := new()
	root.name = "BeamSaber"
	root._half(front, tint, 0.0)
	if rear > 0.0: root._half(rear, tint, PI)
	var hilt := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.2
	rod.bottom_radius = 0.24
	rod.height = 2.7
	rod.radial_segments = 12
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.albedo_color = Color(0.32, 0.34, 0.38)
		_metal.metallic = 0.6
		_metal.roughness = 0.45
	rod.material = _metal
	hilt.mesh = rod
	hilt.rotation.x = -PI / 2.0
	root.add_child(hilt)
	return root

## Shoots out of the grip / goes out. Building a blade costs about 10 ms, so a suit keeps its own.
func ignite(on: bool) -> void:
	visible = on
	set_process(on)
	_t = 0.0
	boost = 1.0

func _half(length: float, tint: Color, yaw: float) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(REACH * 2.0, REACH * 2.0, length + REACH * 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("reach", REACH)
	mat.set_shader_parameter("len", 1.2)
	mat.set_shader_parameter("seed", randf() * 50.0)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pivot := Node3D.new()
	pivot.rotation.y = yaw
	add_child(pivot)
	pivot.add_child(mi)
	# the shader works in blade space, so the box itself stays at the origin and its vertices are moved
	var st := SurfaceTool.new()
	st.append_from(box, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0, -length * 0.5)))
	mi.mesh = st.commit()
	_parts.append([mat, length])
	var lamp := Lamp.new() # lights up the suits (beam_bounce.gd reads local +Y as the beam)
	lamp.length_m = length
	lamp.rotation.x = -PI / 2.0
	pivot.add_child(lamp)
	preload("res://scripts/world/beam_bounce.gd").register(lamp, tint, 0.46)

func _process(delta: float) -> void:
	if _t >= IGNITE_S and is_equal_approx(boost, _shown): return
	_t += delta
	_shown = boost
	var k := 1.0 - pow(1.0 - clampf(_t / IGNITE_S, 0.0, 1.0), 2.0)
	for p in _parts:
		p[0].set_shader_parameter("len", lerpf(1.2, p[1], k))
		p[0].set_shader_parameter("power", boost + 1.2 * (1.0 - k))
