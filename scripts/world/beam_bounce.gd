extends Node3D
## One bounded set of unshadowed lights for the visible beam segments of
## this viewport. Never put lights in the projectile or collision trees.
const POOL_NAME := &"BeamBounce"
const MAX_LIGHTS := 12
const REACH := 48.0
const MERGE_DISTANCE := 15.0
var _sources:Dictionary = {}
var _lights:Array[OmniLight3D] = []
var _receivers:Array[Vector3] = []
var _best:Dictionary = {}
var _eye:=Vector3.ZERO

static func register(node:Node3D, tint:Color, gain:=1.0) -> void:
	# Blades can be built before the model is added to its view.
	var attach:=_attach.bind(weakref(node),tint,gain)
	if node.is_inside_tree(): attach.call_deferred()
	else: node.tree_entered.connect(attach,CONNECT_DEFERRED|CONNECT_ONE_SHOT)

static func _attach(ref:WeakRef, tint:Color, gain:float) -> void:
	var source:Node3D=ref.get_ref()
	if not is_instance_valid(source) or not source.is_inside_tree() or source.is_queued_for_deletion(): return
	var vp:=source.get_viewport()
	var pool:=vp.get_node_or_null(NodePath(String(POOL_NAME)))
	if pool==null:
		pool=new()
		pool.name=POOL_NAME
		pool.add_to_group(&"dynamic_effect_lights")
		pool.visible=Settings.dynamic_effect_lights
		pool.process_priority=100
		pool.process_mode=Node.PROCESS_MODE_PAUSABLE
		vp.add_child(pool)
	# Desaturate toward the hot white core. Preserve the color of each ray.
	var bounced:=Color(tint,1.0).lerp(Color.WHITE,0.48)
	pool._sources[source.get_instance_id()]=[ref,bounced,gain]
	pool.set_process(true)

func _process(_delta:float) -> void:
	if not visible:
		# Keep registrations for persistent beams without projecting the segments.
		for id in _sources.keys():
			var source: Node3D = _sources[id][0].get_ref()
			if not is_instance_valid(source) or not source.is_inside_tree(): _sources.erase(id)
		if _sources.is_empty(): set_process(false)
		return
	_receivers.clear()
	_best.clear()
	var world:=get_world_3d()
	var camera:=get_viewport().get_camera_3d()
	_eye=camera.global_position if camera else Vector3.ZERO
	var game:=get_node_or_null("/root/Game")
	if game:
		for unit in game.units: _receiver(unit,world)
	# Non-combat displays, including cinematic actors.
	for node in get_tree().get_nodes_in_group(&"beam_receivers"):
		_receiver(node,world)
	for id in _sources.keys():
		var item:Array=_sources[id]
		var src:Node3D=item[0].get_ref()
		if not is_instance_valid(src) or not src.is_inside_tree() or src.is_queued_for_deletion() or src.get_viewport()!=get_viewport():
			_sources.erase(id)
			continue
		if _receivers.is_empty() or not src.is_visible_in_tree(): continue
		if src is MeshInstance3D and src.mesh is CylinderMesh:
			_cylinder(src.global_transform,src.mesh.height,item[1],item[2])
		elif src is MultiMeshInstance3D and src.multimesh and src.multimesh.mesh is CylinderMesh:
			var multi:MultiMesh=src.multimesh
			var count:=multi.visible_instance_count
			for i in (count if count>=0 else multi.instance_count):
				_cylinder(src.global_transform*multi.get_instance_transform(i),multi.mesh.height,item[1],item[2])
		elif src.has_method(&"bounce_strength"):
			var level:float=item[2]*src.bounce_strength()
			if level>0.001: _segment(src.global_position,src.global_basis.y*src.length_m,item[1],level)
	_display()
	if _sources.is_empty(): set_process(false)

func _receiver(unit:Node3D,world:World3D) -> void:
	if is_instance_valid(unit) and unit.is_inside_tree() and unit.get_world_3d()==world and unit.is_visible_in_tree():
		_receivers.append(unit.global_position)

func _cylinder(pose:Transform3D,height:float,tint:Color,gain:float) -> void:
	var axis:=pose.basis.y*height
	_segment(pose.origin-axis*0.5,axis,tint,gain)

func _segment(start:Vector3,axis:Vector3,tint:Color,gain:float) -> void:
	var length:=axis.length()
	if length<0.01: return
	var dir:=axis/length
	for i in _receivers.size():
		var center:=_receivers[i]
		var along:=clampf((center-start).dot(dir),0.0,length)
		var d2:=center.distance_squared_to(start+dir*along)
		if d2>=REACH*REACH: continue
		# Don't bury the light inside the hull on a direct pass. It must
		# still lie on the *finite* segment, even for a close impact.
		var offset:=sqrt(maxf(0.0,13.0*13.0-d2))
		if offset>0.0:
			along=clampf(along-offset if along>=offset or along>length*0.5 else along+offset,0.0,length)
		var at:=start+dir*along
		var energy:=gain*(1.0-smoothstep(REACH*0.62,REACH,sqrt(d2)))
		var score:=energy/(1.0+d2/450.0)
		if energy<0.005 or (_best.has(i) and _best[i][0]>=score): continue
		_best[i]=[score,at,tint,energy,score/(1.0+_eye.distance_squared_to(center)/40000.0)]

func _display() -> void:
	var choices:=_best.values()
	if choices.size()>1: choices.sort_custom(func(a,b):return a[4]>b[4])
	var used:=0
	for data in choices:
		var at:Vector3=data[1]
		var duplicate_light:=false
		for i in used:
			if _lights[i].global_position.distance_squared_to(at)<MERGE_DISTANCE*MERGE_DISTANCE:
				duplicate_light=true
				break
		if duplicate_light: continue
		if used==_lights.size():
			var light:=OmniLight3D.new()
			light.omni_range=REACH
			light.omni_attenuation=0.62
			light.light_specular=0.20
			light.shadow_enabled=false
			light.light_bake_mode=Light3D.BAKE_DISABLED
			add_child(light)
			_lights.append(light)
		var spot:=_lights[used]
		spot.global_position=at
		spot.light_color=data[2]
		spot.light_energy=12.0*data[3]
		spot.visible=true
		used+=1
		if used==MAX_LIGHTS: break
	for i in range(used,_lights.size()): _lights[i].visible=false
