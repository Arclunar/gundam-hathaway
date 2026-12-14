extends RefCounted
## Two overlapping rigid shells span both visible hinges. Give the shells
## the same three-section weighting in the deployed stabilizer's frame.
## Mesh buffers are shared. Each suit owns only two small three-bind skins.
const KNUCKLES := [Vector3(-0.011,0.037,0.347),Vector3(-0.011,0.005,0.550)]
const WIDTH := 0.018
static var _meshes:Dictionary={}
var _panels:Array[Dictionary]=[]
var pitch:=Vector2.ZERO
var _speed:=Vector2.ZERO
var _last:=Vector2.INF

func bind(root:Node3D,sk:Skeleton3D,tail:int,clip:Animation) -> void:
	if tail<0: return
	for part in ["tripo_part_0","tripo_part_37"]:
		var piece:=root.find_child(part,true,false) as MeshInstance3D
		var bone:=sk.find_bone("Movie_"+part)
		if piece==null or not piece.skin or not piece.mesh or bone<0 or sk.get_bone_parent(bone)!=tail: continue
		var deployed:=sk.get_bone_rest(bone)
		var scale:=deployed.basis.get_scale()
		for track in clip.get_track_count():
			var path:=clip.track_get_path(track)
			if path.get_subname_count()!=1 or path.get_subname(0)!=sk.get_bone_name(bone): continue
			match clip.track_get_type(track):
				Animation.TYPE_ROTATION_3D: deployed.basis=Basis(clip.rotation_track_interpolate(track,clip.length))
				Animation.TYPE_SCALE_3D: scale=clip.scale_track_interpolate(track,clip.length)
				Animation.TYPE_POSITION_3D: deployed.origin=clip.position_track_interpolate(track,clip.length)
		deployed.basis=deployed.basis.orthonormalized().scaled_local(scale)
		var frame:=Transform3D(sk.get_bone_global_rest(tail).basis,Vector3.ZERO)*deployed
		var slot:=-1
		for i in piece.skin.get_bind_count():
			if piece.skin.get_bind_bone(i)==bone:
				slot=i
				break
		if slot<0: continue
		var base:=piece.skin.get_bind_pose(slot)
		var key:=piece.mesh.resource_path
		if key.is_empty(): key=str(piece.mesh.get_instance_id())
		if not _meshes.has(key):
			var weighted:=_weights(piece.mesh,frame*base,slot)
			if not weighted: continue
			_meshes[key]=weighted
		var skin:=Skin.new()
		# Three transforms on the original plate joint keep all 215 authored
		# bones, form tracks and sockets intact. Matrix 0 never moves.
		for i in 3: skin.add_bind(bone,base)
		piece.mesh=_meshes[key]
		piece.skin=skin
		_panels.append({"skin":skin,"inverse":frame.affine_inverse(),"rest":frame*base})

func _weights(source:Mesh,frame:Transform3D,slot:int) -> ArrayMesh:
	if source.get_surface_count()!=1: return null
	var a:=source.surface_get_arrays(0)
	var vertices:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
	var bones:PackedInt32Array=a[Mesh.ARRAY_BONES]
	var weights:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
	if vertices.is_empty() or bones.size()!=vertices.size()*4 or bones[0]!=slot: return null
	for n in vertices.size():
		var i:=n*4
		var z:float=(frame*vertices[n]).z
		var mid:=smoothstep(KNUCKLES[0].z-WIDTH,KNUCKLES[0].z+WIDTH,z)
		var end:=smoothstep(KNUCKLES[1].z-WIDTH,KNUCKLES[1].z+WIDTH,z)
		bones[i]=0
		bones[i+1]=1
		bones[i+2]=2
		bones[i+3]=0
		weights[i]=1.0-mid
		weights[i+1]=mid-end
		weights[i+2]=end
		weights[i+3]=0.0
	a[Mesh.ARRAY_BONES]=bones
	a[Mesh.ARRAY_WEIGHTS]=weights
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	mesh.surface_set_material(0,source.surface_get_material(0))
	return mesh

func step(dt:float,drive:float) -> void:
	# A lighter tip follows the middle; neither can yaw the entire tail.
	var remaining:=clampf(dt,0.0,0.05)
	while remaining>0.0:
		var h:=minf(remaining,1.0/120.0)
		var middle:=clampf(drive*0.60,-0.14,0.14)
		var tip:=clampf(0.96*pitch.x+0.026*_speed.x,-0.19,0.19)
		_speed.x+=((middle-pitch.x)*195.0-_speed.x*17.0)*h
		_speed.y+=((tip-pitch.y)*117.0-_speed.y*12.5)*h
		pitch+=_speed*h
		pitch=pitch.clamp(Vector2(-0.16,-0.21),Vector2(0.16,0.21))
		remaining-=h

func apply(deploy:float) -> void:
	var a:=pitch*deploy
	if a.is_equal_approx(_last): return
	_last=a
	var mid:=_hinge(KNUCKLES[0],a.x)
	var tip:=mid*_hinge(KNUCKLES[1],a.y)
	for panel in _panels:
		var skin:Skin=panel.skin
		skin.set_bind_pose(1,panel.inverse*mid*panel.rest)
		skin.set_bind_pose(2,panel.inverse*tip*panel.rest)

static func _hinge(pivot:Vector3,radians:float) -> Transform3D:
	var rot:=Basis(Vector3.RIGHT,radians)
	return Transform3D(rot,pivot-rot*pivot)
