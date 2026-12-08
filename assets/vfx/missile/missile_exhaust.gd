extends Node3D
## Missile exhaust plume (R7-A): outer flame + hot core, length/brightness by thrust phase, flicker, 150 m LOD.
## Built by FX.missile_glow under the glow sprite (which missile.gd reparents onto `exhaust_anchor`).
## Phases from the missile's public state: before `deploy_time` = ejected, unlit; ignition pop 60 ms;
## boost until `deploy_time + accel_time`; then 0.3 s settle to the shorter cruise flame.

const SHADER := preload("res://assets/vfx/missile/exhaust.gdshader")
const LOD_END := 150.0

var missile: Node
var radius := 0.07
var boost_len := 1.4
var cruise_len := 0.9
var near_col := Color(1.0, 0.92, 0.45)
var far_col := Color(1.0, 0.55, 0.08)
var core_col := Color(1.0, 1.0, 0.95)
var _plume: MeshInstance3D
var _seed := randf()

func setup(p_missile: Node, r: float, boost: float, cruise: float, near: Color, far: Color, core: Color) -> void:
	missile = p_missile
	radius = r; boost_len = boost; cruise_len = cruise
	near_col = near; far_col = far; core_col = core

func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("color_core", core_col)
	mat.set_shader_parameter("color_near", near_col)
	mat.set_shader_parameter("color_far", far_col)
	_plume = MeshInstance3D.new()
	_plume.mesh = QuadMesh.new()  # vertices are rebuilt in the shader from UV
	_plume.material_override = mat
	_plume.custom_aabb = AABB(Vector3(-1, -1, -0.2), Vector3(2, 2, 1.4))  # in node-scaled space
	_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plume.visibility_range_end = LOD_END
	_plume.set_instance_shader_parameter("seed", _seed)
	add_child(_plume)
	_update()

## Plume length (m) and brightness for a missile `age` s old.
static func phase(age: float, deploy: float, accel: float, boost: float, cruise: float) -> Vector2:
	if age < deploy: return Vector2.ZERO
	var lit := age - deploy
	if lit < 0.06: return Vector2(boost * lerpf(0.3, 1.6, lit / 0.06), 1.6)  # ignition pop
	if lit < 0.16: return Vector2(boost * lerpf(1.6, 1.0, (lit - 0.06) / 0.1), lerpf(1.6, 1.0, (lit - 0.06) / 0.1))
	if lit < accel: return Vector2(boost, 1.0)
	var k := clampf((lit - accel) / 0.3, 0.0, 1.0)
	return Vector2(lerpf(boost, cruise, k), lerpf(1.0, 0.75, k))

func _process(_delta: float) -> void:
	_update()

func _update() -> void:
	var age := 99.0
	var deploy := 0.0
	var accel := 0.0
	if missile != null and is_instance_valid(missile):
		age = float(missile.get("_age")) if "_age" in missile else 99.0
		deploy = float(missile.get("deploy_time")) if "deploy_time" in missile else 0.0
		accel = float(missile.get("accel_time")) if "accel_time" in missile else 0.0
	var ph := phase(age, deploy, accel, boost_len, cruise_len)
	var jitter := 1.0 + 0.07 * sin(Time.get_ticks_msec() * 0.047 + _seed * 40.0)
	_plume.visible = ph.x > 0.0
	_plume.scale = Vector3(radius * 2.0, radius * 2.0, maxf(ph.x * jitter, 0.001))
	_plume.set_instance_shader_parameter("strength", ph.y)
