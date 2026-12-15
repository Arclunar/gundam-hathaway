class_name Flare
extends Node3D
## 干扰弹。进 "flares" 组供 Missile._maybe_break_lock() 扫描。
## 本身不参与物理：初速由发射者给，之后自由落体 + 阻力。

var velocity := Vector3.ZERO
var lifetime := 4.0
var _light: OmniLight3D
var _burn: Sprite3D


static func deploy_burst(container: Node, from: Vector3, base_velocity: Vector3, count := 6) -> Array[Flare]:
	var burst: Array[Flare] = []
	for i in count:
		var f := Flare.new()
		var spread := Vector3(randf_range(-1, 1), randf_range(-0.4, 1), randf_range(-1, 1)).normalized()
		f.velocity = base_velocity + spread * randf_range(35.0, 70.0)
		container.add_child(f)
		f.global_position = from + spread * 3.0
		burst.append(f)
	return burst


func _ready() -> void:
	add_to_group("flares")
	_burn = Sprite3D.new()
	_burn.texture = preload("res://assets/vfx/missile/expl_glow.png")
	_burn.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_burn.shaded = false
	_burn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_burn.pixel_size = 7.0 / _burn.texture.get_width()
	_burn.modulate = Color(2.8,1.65,0.58,1)
	add_child(_burn)

	_light = Settings.effect_light()
	_light.light_color = Color(1.0, 0.85, 0.5)
	_light.light_energy = 12.0
	_light.omni_range = 90.0
	add_child(_light)


func _physics_process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return
	velocity += Vector3.DOWN * 14.0 * delta
	velocity *= 1.0 - minf(1.8 * delta, 1.0)
	global_position += velocity * delta
	var glow := smoothstep(0.0,1.15,lifetime)
	_burn.modulate = Color(2.8,0.65+glow,0.18+0.4*glow,glow)
	if _light != null:
		_light.light_energy = 12.0 * randf_range(0.6, 1.0) * glow
