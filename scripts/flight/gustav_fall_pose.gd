extends RefCounted
## Capture the last live pose once. Never feed the previous additive pose back
## into the animation, and never change the hull's trajectory.
var _joints: Array[Dictionary] = []
var _time := 0.0

func bind(sk: Skeleton3D) -> void:
	for name in ["Spine","Chest","Neck","Head","SkirtB","Backpack"]:
		_add(sk,name,0.0)
	for side in ["L","R"]:
		var sign_x := -1.0 if side == "L" else 1.0
		for part in ["Shoulder","UpperArm","LowerArm","Hand","Thigh","Shin","Foot","Skirt","SkirtF","Thruster"]:
			_add(sk,part+"."+side,sign_x)

func _add(sk: Skeleton3D, key: String, side: float) -> void:
	var i := sk.find_bone(key)
	if i < 0: return
	var parent := sk.get_bone_parent(i)
	var basis := sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var part := key.get_slice(".",0)
	var lag := 0.0
	var gain := 1.0
	var flex := 0.0
	match part:
		"Spine","Chest": gain = 0.29
		"Head","Neck": gain = 0.43
		"Shoulder","Backpack","Thruster": gain = 0.24
		"UpperArm": gain = 1.5
		"LowerArm":
			lag = 0.11
			flex = 14.0
		"Hand","Foot":
			lag = 0.18
			gain = 0.55
		"Shin":
			lag = 0.09
			flex = -19.0
		"Skirt","SkirtB","SkirtF": gain = 0.52
	_joints.append({"i":i,"base":sk.get_bone_pose_rotation(i),"parent":basis.get_rotation_quaternion(),
		"side":side,"gain":gain,"lag":lag,"flex":deg_to_rad(flex),"x":Vector3.ZERO,"v":Vector3.ZERO})

func advance(sk: Skeleton3D, velocity: Vector3, spin: Vector3, dt: float) -> void:
	_time += dt
	var flow := sk.global_basis.orthonormalized().inverse() * (-velocity).normalized()
	var drag := clampf(velocity.length()/115.0,0.22,1.0)
	var steps := clampi(ceili(dt*120.0),1,12)
	var h := minf(dt,0.1)/steps
	for j in _joints:
		var side: float = j.side
		var t := maxf(0.0,_time-j.lag)
		var release := smoothstep(0.0,0.32,t)
		var impulse := exp(-t*2.8)*sin(t*8.0)
		var bias := 1.0+0.18*side
		var goal := Vector3(-flow.z,0,flow.x)*drag*0.39
		goal += Vector3(0.11*side,0.08*side,0.19*side)*release
		goal = goal*release + (Vector3(0.28,0.0,0.22*side)-spin*0.14)*impulse
		goal = goal*float(j.gain)*bias
		if j.flex != 0.0:
			goal.x = j.flex*release*(1.0+flow.y*0.48+side*0.22)
		var w := (9.0-12.0*float(j.lag))*bias
		var x: Vector3 = j.x
		var v: Vector3 = j.v
		for k in steps:
			v += (w*w*(goal-x)-1.22*w*v)*h
			x += v*h
		j.x = x
		j.v = v
		var p: Quaternion = j.parent
		var offset := Quaternion.from_euler(x.limit_length(0.85))
		sk.set_bone_pose_rotation(j.i,(p.inverse()*offset*p*j.base).normalized())
