extends Node3D

# Two alternating textures, one draw per frame. Cloud geometry/materials are
# shared. The private worlds have no actors, lights, fog, physics or HUD.
const RESOLVE := preload("res://shaders/cloud_resolve.gdshader")
var _views: Array[SubViewport] = []
var _cameras: Array[Camera3D] = []
var _surface := MeshInstance3D.new()
var _resolve := ShaderMaterial.new()
var _materials: Array[ShaderMaterial]
var _floor_y: float
var _size := Vector2i.ZERO
var _index := 0
var _last_camera := 0
var _last_frame := -2
var _active := false

func setup(source: Node3D, materials: Array[ShaderMaterial], floor_y: float) -> void:
	_floor_y = floor_y
	_materials = materials.duplicate()
	process_priority = 10000
	for i in 2:
		var view := SubViewport.new()
		view.name = "CloudBuffer%d" % i
		view.own_world_3d = true
		view.transparent_bg = true
		view.use_hdr_2d = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		view.gui_disable_input = true
		add_child(view)
		_views.append(view)
		var cam := Camera3D.new()
		cam.environment = Environment.new()
		cam.environment.background_mode = Environment.BG_COLOR
		cam.environment.background_color = Color.BLACK
		view.add_child(cam)
		_cameras.append(cam)
	add_layers(source)
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	_resolve.shader = RESOLVE
	_resolve.render_priority = -110
	quad.material = _resolve
	_surface.mesh = quad
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface.ignore_occlusion_culling = true
	_surface.extra_cull_margin = 16384.0
	_surface.visible = false
	add_child(_surface)

# Static cloud ellipsoids. Index their padded bounds once, including the
# Pacific launch bank that shares its material with the main cloud layer.
const CELL := 2048.0
const NEAR := 40.0
const CLEAR := 80.0
var _cells := {}
var _centres := PackedVector3Array()
var _inverse := PackedVector3Array()
var _minor := PackedFloat32Array()

func add_layers(source: Node3D) -> void:
	for view in _views:
		for layer in source.get_children():
			if not layer is MultiMeshInstance3D: continue
			var copy := MultiMeshInstance3D.new()
			copy.multimesh = layer.multimesh
			copy.custom_aabb = layer.custom_aabb
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			view.add_child(copy)
			copy.global_transform = layer.global_transform
	for layer in source.get_children():
		if not layer is MultiMeshInstance3D: continue
		var mm: MultiMesh = layer.multimesh
		for i in mm.instance_count:
			var xf: Transform3D = layer.global_transform * mm.get_instance_transform(i)
			var r := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length()) * 0.5
			var minor := minf(r.x, minf(r.y, r.z))
			if minor <= 0.0: continue
			var idx := _centres.size()
			_centres.append(xf.origin)
			_inverse.append(Vector3.ONE / r)
			_minor.append(minor)
			var pad := r * (1.0 + CLEAR / minor)
			var lo := Vector2i(floori((xf.origin.x-pad.x)/CELL), floori((xf.origin.z-pad.z)/CELL))
			var hi := Vector2i(floori((xf.origin.x+pad.x)/CELL), floori((xf.origin.z+pad.z)/CELL))
			for x in range(lo.x, hi.x+1):
				for z in range(lo.y, hi.y+1):
					var key := Vector2i(x,z)
					if not _cells.has(key): _cells[key] = []
					_cells[key].append(idx)

# Conservative lower bound on clearance, capped at the hysteresis radius.
func clearance(point: Vector3) -> float:
	if point.y <= _floor_y-CLEAR: return CLEAR
	var key := Vector2i(floori(point.x/CELL), floori(point.z/CELL))
	if not _cells.has(key): return CLEAR
	var distance := CLEAR
	for i: int in _cells[key]:
		var local := (point-_centres[i])*_inverse[i]
		var gap := (local.length()-1.0)*_minor[i]
		if gap <= 0.0: return 0.0
		distance = minf(distance,gap)
	return distance

func _switch(size: Vector2i) -> void:
	if size == _size: return
	_size = size
	_active = size != Vector2i.ZERO
	_surface.visible = _active
	_last_camera = 0
	for mat in _materials:
		if mat.shader != null and mat.shader.resource_path.ends_with("/cloud.gdshader"):
			mat.set_shader_parameter("split_size",Vector2(size))
	if not _active: return
	for view in _views: view.size = (size + Vector2i.ONE) / 2
	_resolve.set_shader_parameter("full_size",Vector2(size))

func _process(_dt: float) -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d()
	var size := Vector2i(vp.get_visible_rect().size)
	if cam == null or size.x < 3000 or vp.scaling_3d_scale != 1.0 or Settings.low_spec_mode() \
			or cam.projection != Camera3D.PROJECTION_PERSPECTIVE or not is_visible_in_tree():
		_switch(Vector2i.ZERO)
		return
	var pose := cam.get_camera_transform()
	var gap := clearance(pose.origin)
	if gap < (NEAR if _active else CLEAR):
		_switch(Vector2i.ZERO)
		return
	_switch(size)
	var frame := Engine.get_process_frames()
	var previous := _cameras[1-_index]
	var target := _cameras[_index]
	var blend := 0.0
	if frame == _last_frame+1 and _last_camera == cam.get_instance_id() and is_equal_approx(cam.fov,previous.fov) and cam.keep_aspect == previous.keep_aspect:
		var travel := pose.origin.distance_to(previous.global_position)
		# Reject history once translation could move the nearest cloud by a pixel.
		var pixel := maxf(gap,_floor_y-pose.origin.y)*2.0*tan(deg_to_rad(cam.fov)*0.5)/maxi(size.x,size.y)
		if travel < pixel and pose.basis.z.dot(previous.global_basis.z)>0.998:
			blend = 0.35*(1.0-smoothstep(0.0,pixel,travel))
			_resolve.set_shader_parameter("previous_rotation",previous.global_basis.transposed()*pose.basis)
	target.keep_aspect = cam.keep_aspect
	target.set_perspective(cam.fov,cam.near,cam.far)
	target.global_transform = pose
	_surface.global_position = pose.origin
	_views[_index].render_target_update_mode = SubViewport.UPDATE_ONCE
	_resolve.set_shader_parameter("clouds",_views[_index].get_texture())
	_resolve.set_shader_parameter("history",_views[1-_index].get_texture())
	_resolve.set_shader_parameter("weight",blend)
	_last_camera = cam.get_instance_id()
	_last_frame = frame
	_index = 1-_index
