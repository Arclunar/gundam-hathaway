extends "res://scripts/simulation/weapon_pose.gd"
# Same reversible bone pass as the arm IK. No second animator or body displacement.
var lean:=Vector3.ZERO
var tuck:=0.0
var carry:=0.0

func evaluate(intent, raised: float, target: Vector3, dt: float):
	var goal:=Vector3(-intent.translation.z,intent.translation.x,1.0 if intent.brake else 0.0)
	if host.has_pedal(): goal=Vector3.ZERO
	lean=lean.lerp(goal,1.0-exp(-7.0*dt))
	tuck=maxf(0.0,tuck-dt)
	carry=move_toward(carry,(0.95 if intent.fps_aim else 0.68)-0.28*maxf(lean.x,0.0) if host.carrying else 0.0,dt*3.5)
	slashing=host.carrying or host.slash_left>0.0
	var snapshot=super.evaluate(intent,raised,target,dt)
	if host.carrying and available:
		var grip_index:=sk.find_bone("hand_R")
		var base:=_world(upper).origin
		var elbow:=_world(lower).origin
		var palm:=_world(grip_index).origin
		var frame:Basis=host.global_basis*Basis(Vector3.RIGHT,deg_to_rad(-15.0+carry*18.0))
		var l1:=base.distance_to(elbow)
		var l2:=elbow.distance_to(palm)
		# Pivot above the shoulder. Raising the hand also tilts the carried prop.
		var offset:Vector3=host.global_basis*Vector3(0.55,2.30,0.0)-frame.z*5.0
		var dir:=offset.normalized()
		var reach:=clampf(offset.length(),absf(l1-l2)+0.01,(l1+l2)*0.96)
		var along:float=(l1*l1+reach*reach-l2*l2)/(2*reach)
		var pole:Vector3=(host.global_basis.x*0.38-host.global_basis.y).slide(dir).normalized()
		var bend:=dir*along+pole*sqrt(maxf(0,l1*l1-along*along))
		_twist(upper,Quaternion((elbow-base).normalized(),bend.normalized()))
		elbow=_world(lower).origin
		palm=_world(grip_index).origin
		_twist(lower,Quaternion((palm-elbow).normalized(),(base+dir*reach-elbow).normalized()))
		var grip:=sk.get_bone_global_pose(grip_index)
		var basis:Basis=sk.global_basis.orthonormalized().inverse()*frame
		host.prop.transform=grip.affine_inverse()*Transform3D(basis,grip.origin)
	return snapshot

func _undo_twists() -> void:
	super._undo_twists()
	var x: Vector3=host.global_basis.x
	var z: Vector3=host.global_basis.z
	var fold:=sin(PI*pow(tuck/0.8,2.0))
	# 12-22: posture from the actual flight (suit_attitude.gd); the rifle arm is solved after this and keeps its aim.
	var frame: Quaternion=host.global_basis.get_rotation_quaternion()
	var limbs: Dictionary=host.attitude.limbs(1.0)
	for bone in limbs: _twist(sk.find_bone(bone),frame*limbs[bone]*frame.inverse())
	_twist(sk.find_bone("Hips"),Quaternion(x,deg_to_rad(-9*lean.x+6*lean.z))*Quaternion(z,deg_to_rad(-9*lean.y)))
	for side in ["L","R"]:
		var sign_side:=1 if side=="R" else -1
		_twist(sk.find_bone("Thigh."+side),Quaternion(x,deg_to_rad(33*fold+26*lean.z-6*lean.x))*Quaternion(z,deg_to_rad(sign_side*13*fold+8*lean.y)))
		_twist(sk.find_bone("Shin."+side),Quaternion(x,deg_to_rad(-52*fold-12*lean.x-9*lean.z)))
