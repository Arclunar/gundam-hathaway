extends RefCounted
## One shared mesh, two bone-mounted copies. All lengths are world metres.
static var _mesh: ArrayMesh
var _jets: Array[MeshInstance3D] = []
var _previous := Vector3.ZERO
var _rear := Vector3.ZERO
var _power := 0.0
var _bend := Vector2.ZERO
var _clock := 0.0
var _submitted := false

static func _ribbon() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Longitudinal strip plus a small face-on flare for a rear chase view.
	for layer in 2:
		var steps := 24 if layer == 0 else 1
		var base := 0 if layer == 0 else 50
		for i in steps+1:
			for side in 2:
				st.set_uv(Vector2(side,float(i)/steps))
				st.add_vertex(Vector3(float(side)-0.5,layer,float(i)/steps))
			if i:
				for index in [-2,-1,0,0,-1,1]: st.add_index(base+i*2+index)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/gustav_jets.gdshader")
	st.set_material(mat)
	return st.commit()

func bind(sk: Skeleton3D) -> bool:
	if sk == null: return false
	for side in ["L","R"]:
		if sk.find_bone("thruster_"+side) < 0 or sk.find_bone("Thruster."+side) < 0: return false
	if _mesh == null: _mesh = _ribbon()
	for side in ["L","R"]:
		var socket := sk.find_bone("thruster_"+side)
		var pivot := sk.find_bone("Thruster."+side)
		var mount := BoneAttachment3D.new()
		mount.name = "GustavExhaust"+side
		mount.bone_name = sk.get_bone_name(pivot)
		sk.add_child(mount)
		var jet := MeshInstance3D.new()
		jet.mesh = _mesh
		jet.visible = false
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.extra_cull_margin = 24.0
		var port := sk.get_bone_global_rest(socket).origin
		jet.transform = sk.get_bone_global_rest(pivot).affine_inverse()*Transform3D(Basis.IDENTITY,port)
		mount.add_child(jet)
		_jets.append(jet)
	return true

func snapshot() -> Vector4:
	return Vector4(_power,_bend.x,_bend.y,_clock)

func step(velocity: Vector3, frame: Basis, enabled: bool, dt: float, full: float, reset := false) -> void:
	frame = frame.orthonormalized()
	if reset or _rear.is_zero_approx():
		_previous = velocity
		_rear = frame.z
		_power = 0.0
		_bend = Vector2.ZERO
		_clock = 0.0
	var inv_dt := 1.0/maxf(dt,0.0001)
	var accel := (velocity.length()-_previous.length())*inv_dt
	var turn := frame.inverse()*(_rear-frame.z)*inv_dt
	var target := smoothstep(0.5,maxf(full,10.0),accel) if enabled else 0.0
	_power = lerpf(_power,sqrt(target),1.0-exp(-dt*(17.0 if target > _power else 5.8)))
	_bend = _bend.lerp(Vector2(turn.x,turn.y).limit_length(2.5)*0.14,1.0-exp(-dt*7.0))
	_clock = fmod(_clock+dt,60.0)
	_previous = velocity
	_rear = frame.z
	if not enabled: _power = 0.0
	if not _submitted and _power <= 0.012: return
	# Physics may run several times before the next draw. Keep integrating
	# inertia and recording each step, upload only the final visible state.
	if Engine.is_in_physics_frame() and not _jets.is_empty() and is_instance_valid(_jets[0]) and _jets[0].is_inside_tree():
		var tree := _jets[0].get_tree()
		if not tree.process_frame.is_connected(_draw):
			tree.process_frame.connect(_draw, CONNECT_ONE_SHOT)
	else:
		_draw()

func restore(state: Vector4) -> void:
	_power = state.x
	_bend = Vector2(state.y,state.z)
	_clock = state.w
	_draw()

func _draw() -> void:
	if not _submitted and _power <= 0.012: return
	_submitted = _power > 0.012
	for i in _jets.size():
		var jet := _jets[i]
		if not is_instance_valid(jet): continue
		if jet.visible != _submitted: jet.visible = _submitted
		if jet.visible:
			jet.set_instance_shader_parameter("drive",Vector4(_power,_bend.x,_bend.y,_clock+i*0.37))
