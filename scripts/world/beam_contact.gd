extends MeshInstance3D
## Shared curved strips. The movie stores the transform and clock, never the mesh.
const LIFE := 0.50
const STEPS := 28
static var strips: ArrayMesh
var age := 0.0
var pink := false

static func spawn(parent: Node, at: Vector3, axis: Vector3, rose: bool) -> void:
	var fx = preload("res://scripts/world/beam_contact.gd").new()
	parent.add_child(fx)
	var turn := fmod(float(fx.get_instance_id() % 8191)*2.39996,TAU)
	fx.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,axis.normalized())) * Basis(Vector3.UP,turn),at)
	fx.show_at(0.0,rose)

func _init() -> void:
	if strips == null:
		strips = _build()
	mesh = strips
	extra_cull_margin = 2.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Forward reach, transverse reach, bow and twist. Two short hooks peel sideways.
	var shapes := [Vector4(40,9,4,-3),Vector4(33,16,8,5),Vector4(22,13,14,-6),
		Vector4(36,7,-2,4),Vector4(28,19,5,-5),Vector4(11,14,12,3),Vector4(41,5,2,-5)]
	for i in shapes.size():
		var shape: Vector4 = shapes[i]
		var radial := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/shapes.size())
		var twist := radial.cross(Vector3.UP)*shape.w
		# Open the fan across the sight line, especially the two hooks.
		shape.y *= 1.65
		shape.z *= 1.55
		var tip := Vector3.UP*shape.x + radial*shape.y
		var a := Vector3.UP*shape.x*0.16 + radial*shape.z
		var b := tip*0.72 + radial*shape.z + twist
		for j in STEPS+1:
			var t := float(j)/STEPS
			var p := Vector3.ZERO.bezier_interpolate(a,b,tip,t)
			var tangent := Vector3.ZERO.bezier_derivative(a,b,tip,t).normalized()
			for edge in 2:
				st.set_normal(tangent)
				st.set_uv(Vector2(edge,t))
				st.add_vertex(p)
			if j > 0:
				var k := 2*(i*(STEPS+1)+j)
				for offset in [-2,-1,0,0,-1,1]:
					st.add_index(k+offset)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/beam_contact.gdshader")
	mat.render_priority = 2
	st.set_material(mat)
	return st.commit()

func show_at(seconds: float, rose: bool) -> void:
	age = seconds
	pink = rose
	set_instance_shader_parameter("pulse", Vector2(age/LIFE,float(pink)))

func _process(delta: float) -> void:
	if age+delta >= LIFE:
		queue_free()
	else:
		show_at(age+delta,pink)
