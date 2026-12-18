extends RefCounted
# Rigid groups in the mounted export, matched offline to the independent rig.
# Local +X faces forward. Feet and toes keep their original deck transforms.
const PARTS := {
	"apron": [2, 7, 27, 29, 76, 81, 105, 133, 134, 165],
	"arm": [0, 6, 9, 14, 23, 31, 35, 36, 38, 54, 72, 74, 75, 77, 78, 79, 80, 82, 83, 85, 86, 87, 88, 107, 114, 115, 116, 118, 119, 122, 123, 136, 143, 157, 158, 160, 161, 162, 163, 164, 166, 173, 181, 182, 183, 191, 194, 196, 202, 207, 208, 209],
	"foot": [10, 12, 37, 41, 91, 95, 99, 100, 101, 103, 124, 129, 132, 137, 139, 140, 192, 197, 200, 203, 204, 205, 206],
	"head": [5, 8, 59, 84, 89, 111, 128, 153, 199, 201, 210, 211, 212, 213, 214],
	"hips": [24, 69, 73, 167, 171, 172, 174, 178],
	"shin": [17, 18, 19, 21, 30, 43, 50, 51, 52, 53, 55, 57, 120, 121, 127, 146, 149, 151, 155],
	"thigh": [20, 22, 28, 39, 102, 104, 148, 152, 187, 188, 193, 198],
	"torso": [1, 3, 4, 11, 13, 15, 16, 25, 26, 32, 33, 34, 40, 42, 44, 45, 46, 47, 48, 49, 56, 58, 60, 61, 62, 63, 64, 65, 66, 67, 68, 70, 71, 90, 92, 93, 94, 96, 97, 98, 106, 108, 109, 110, 112, 113, 117, 125, 126, 130, 131, 135, 138, 141, 142, 144, 145, 147, 150, 154, 156, 159, 168, 169, 170, 175, 176, 177, 179, 180, 184, 185, 186, 189, 190, 195],
}

static func pivot(at:Vector3,rot:Basis) -> Transform3D:
	return Transform3D(rot,at-rot*at)

static func apply(model:Node3D,riders:Array) -> void:
	var ids:=[]
	for unit in riders:
		if not is_instance_valid(unit): continue
		var slot:int=unit.pedal_slot
		var group:=model.get_node_or_null("ParentNode_004" if slot==1 else "ParentNode_005")
		if group==null or group.get_child_count()!=215: continue
		# A returning pilot can occupy the other seat. Always pose from bind,
		# never compound rotations on the previous pilot's pose.
		if group.has_meta(&"seat_bind"):
			var bind: Array = group.get_meta(&"seat_bind")
			for i in bind.size(): (group.get_child(i) as Node3D).transform = bind[i]
		else:
			var rest: Array[Transform3D] = []
			for child in group.get_children(): rest.append((child as Node3D).transform)
			group.set_meta(&"seat_bind",rest)
		var index:=8 if unit.is_player else str(unit.name).trim_prefix("Gustav").to_int()
		ids.append(index)
		if index%2==0:
			_kneel(group,index,index%4==0)
		else:
			_pose(group,index)
	model.set_meta("stance",ids)

static func _pose(group:Node,index:int) -> void:
	var depth:=float((index*5+2)%9)/8.0
	var bias:=float((index*7+1)%9-4)/4.0
	var ankle:=Vector3(0,-0.39,0)
	var knee:=Vector3(0,-0.14,0)
	var hip:=Vector3(0,0.035,0)
	var shin:=pivot(ankle,Basis(Vector3.BACK,deg_to_rad(-24-10*depth)))
	var thigh:=Transform3D(Basis.IDENTITY,shin*knee-knee)*pivot(knee,Basis(Vector3.BACK,deg_to_rad(46+15*depth)))
	var pelvis:=Transform3D(Basis.IDENTITY,thigh*hip-hip+Vector3(0,0,0.016*bias))
	var torso:=pelvis*pivot(Vector3(0,0.08,0),Basis(Vector3.UP,deg_to_rad(8*bias))*Basis(Vector3.BACK,deg_to_rad(-16-9*depth)))
	var poses:={
		"shin":shin,"thigh":thigh,"hips":pelvis,"torso":torso,
		"arm":torso*pivot(Vector3(0,0.20,0),Basis(Vector3.BACK,deg_to_rad(38+11*depth))),
		"head":torso*pivot(Vector3(0,0.35,0),Basis(Vector3.UP,deg_to_rad(13*bias))*Basis(Vector3.BACK,deg_to_rad(13+6*depth))),
		"apron":pelvis*pivot(Vector3(0.145,0.105,0),Basis(Vector3.BACK,deg_to_rad(21+7*depth)))
	}
	for part in poses:
		for i in PARTS[part]:
			var piece:=group.get_child(i) as Node3D
			piece.transform=poses[part]*piece.transform

# The mounted mesh uses X forward, Y up, Z right. Work in the sloping deck frame.
const RIGHT_LEG := [10,37,91,99,101,124,132,137,192,203,204,17,18,19,43,51,52,120,146,151,28,39,102,148,188,193]

static func _joint(from:Vector3,to:Vector3,degrees:float) -> Transform3D:
	var rot:=Basis(Vector3.BACK,deg_to_rad(degrees))
	return Transform3D(rot,to-rot*from)

static func _kneel(group:Node3D,index:int,right:bool) -> void:
	var base:=group.position
	var center:=clampf(base.x,-0.202,0.203)
	var deck:=Transform3D(Basis(Vector3.BACK,deg_to_rad(-10.9)),Vector3(0,(0.010+0.192*base.z-base.y)/0.739125,(center-base.x)/0.739125))
	var hip:=Vector3(0,0.035,0)
	var knee:=Vector3(0,-0.14,0)
	var ankle:=Vector3(0,-0.39,0)
	var low:=Vector3(0.115,0.098 if right else 0.121,0)
	var thigh:=_joint(knee,low,27.0+index*0.6)
	var pelvis:=thigh*hip
	var shin:=_joint(knee,low,-108)
	var folded:={"thigh":thigh,"shin":shin,"foot":_joint(ankle,shin*ankle,-116)}
	# Solve the forward leg with its original segment lengths and a planted sole.
	var front:=Vector3(0.091,0.114 if right else 0.110,0)
	var reach:=front-pelvis
	var length:=reach.length()
	var along:=(length*length+0.175*0.175-0.25*0.25)/(2*length)
	var bent:=pelvis+reach.normalized()*along+Vector3.BACK.cross(reach.normalized())*sqrt(maxf(0,0.175*0.175-along*along))
	var raised:={
		"thigh":_joint(hip,pelvis,rad_to_deg(Vector3.DOWN.signed_angle_to(bent-pelvis,Vector3.BACK))),
		"shin":_joint(ankle,front,rad_to_deg(Vector3.UP.signed_angle_to(bent-front,Vector3.BACK))),
		"foot":_joint(ankle,front,0)}
	var bias:=(-1.0 if right else 1.0)
	var waist:=_joint(hip,pelvis,4)
	var upper:=waist*pivot(Vector3(0,0.08,0),Basis(Vector3.UP,deg_to_rad(8*bias))*Basis(Vector3.BACK,deg_to_rad(-9-index*0.7)))
	var body:={
		"hips":waist,"torso":upper,
		"arm":upper*pivot(Vector3(0,0.2,0),Basis(Vector3.BACK,deg_to_rad(67))),
		"head":upper*pivot(Vector3(0,0.35,0),Basis(Vector3.UP,deg_to_rad(9*bias))*Basis(Vector3.BACK,deg_to_rad(13))),
		"apron":waist*pivot(Vector3(0.13,0.11,0),Basis(Vector3.BACK,deg_to_rad(48)))}
	for part in PARTS:
		for i in PARTS[part]:
			var piece:=group.get_child(i) as Node3D
			var pose:Transform3D
			if body.has(part):
				pose=body[part]
			else:
				var is_right:=RIGHT_LEG.has(i)
				pose=folded[part] if is_right==right else raised[part]
				pose.origin.z+=-0.106 if is_right else (0.131 if right and base.x < -0.2 else 0.098)
			piece.transform=deck*pose*piece.transform
