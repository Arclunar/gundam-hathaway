extends Node3D
## A fixed-tick plume. Both live and movie frames supply the falling hull pose.
## Only the hot core follows the hull. Emitted smoke stays in world space.
const LIFE := 3.8
const LIMIT := 192
var _smoke: MultiMesh
var _fire: MultiMesh
var _embers: MultiMesh
const SPARKS := 80
const HOT_POINTS := 16
var _path := PackedVector4Array()
var _clock := 0.0
var _radius := 5.0
var _source: WeakRef
const Wake = preload("res://scripts/world/smoke_wake.gd")
var cut: Array = []
var _bounds := AABB()
var _drift_dirty := false
var _drift := PackedVector3Array()
var _pending := false
var _burning := false
var _pose := Transform3D.IDENTITY
var _tip := Vector3.ZERO

func push_beam_smoke(a: Vector3, b: Vector3, _pink: bool) -> void:
	if _path.is_empty() or a.is_equal_approx(b): return
	var start_local := a-global_position
	var end_local := b-global_position
	_sync_drift()
	if _bounds.grow(2.0*_radius).intersects_segment(start_local,end_local) == null: return
	Wake.touch(cut,start_local,end_local,_clock,1.9*_radius,_radius*0.17,_pink)

func restore_cuts(sample: Array) -> void:
	# The first movie format used a single world-space segment.
	if not sample.is_empty() and sample[0] is Vector3:
		var recovery := 8.0+4.0*fposmod(float(sample[2])*0.381966+_radius*0.17,1.0)
		cut = [[sample[0]-global_position, sample[1]-global_position, sample[2], sample[3], recovery, 0.0, 1.9*_radius, 1.0]]
	else:
		cut = sample.duplicate()

func _batch(quad: QuadMesh, capacity: int) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return batch

func start(parent: Node, radius: float, source: Node3D = null) -> void:
	name = "FallingWreckTrail"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	parent.add_child(self)
	_radius = clampf(radius, 4.5, 13.0)
	_drift.resize(LIMIT)
	_smoke = _batch(FX._smoke_puff_quad(), LIMIT)
	_fire = _batch(FX._mexpl_quad(FX._mexpl_mat("expl_veins", true, true)), 12)
	_embers = _batch(FX._mexpl_quad(FX._mexpl_mat("expl_glow", true, true)), SPARKS + HOT_POINTS)
	set_physics_process(source != null)
	if source != null:
		_source = weakref(source)
		add_to_group(&"beam_smoke")
		add_to_group(&"wreck_plumes")
		process_physics_priority = 50
		advance(source.global_transform, true, 0.0)

func _physics_process(delta: float) -> void:
	var unit = _source.get_ref()
	var burning: bool = is_instance_valid(unit) and unit.is_inside_tree() and unit.crashing()
	if not advance(unit.global_transform if burning else Transform3D.IDENTITY, burning, delta):
		queue_free()

func advance(pose: Transform3D, burning: bool, delta: float) -> bool:
	_clock += delta
	if burning:
		var r := _radius
		var hot := pose * (Vector3(0.52, 0.46, 0.58) * r)
		if _path.is_empty():
			global_position = hot
		var tip := hot - global_position
		var last := _path[-1] if not _path.is_empty() else Vector4.ZERO
		if _path.is_empty() or _clock - last.w >= 0.045 or tip.distance_squared_to(Vector3(last.x,last.y,last.z)) > r*r*0.55:
			_path.append(Vector4(tip.x,tip.y,tip.z,_clock))
		_tip = tip
	_pose = pose
	_burning = burning
	while not _path.is_empty() and (_path.size() > LIMIT or _clock - _path[0].w >= LIFE):
		_path.remove_at(0)
	Wake.expire(cut,_clock)
	_drift_dirty = true
	_pending = true
	if _source == null or not Engine.is_in_physics_frame() or not is_inside_tree():
		_submit()
	return burning or not _path.is_empty()

func _process(_delta: float) -> void:
	if _pending: _submit()

# Intermediate physics samples need drift only if a beam queries this
# trail. Both contact tests and drawing read the same current positions.
func _sync_drift() -> void:
	if not _drift_dirty: return
	_drift_dirty = false
	for i in _path.size():
		var point := _path[i]
		var age := _clock - point.w
		var seed := point.w * 137.5
		var at := Vector3(point.x,point.y,point.z)
		at += Vector3(sin(seed + age), 2.5 + age, cos(seed - age)) * age * 1.6
		_drift[i] = at
		_bounds = AABB(at,Vector3.ZERO) if i == 0 else _bounds.expand(at)

func _submit() -> void:
	_sync_drift()
	_pending = false
	if _burning:
		var r := _radius
		var tip := _tip
		var pose := _pose
		# A dominant tear on one shoulder, with a smaller hot patch on the torso.
		for i in 12:
			var phase := fposmod(_clock * 3.6 + i * 0.38197, 1.0)
			var angle := i * 2.4 + _clock * 4.0
			var at := tip if i < 10 else tip - pose.basis.x * r * 0.67
			at += Vector3(cos(angle)*0.26,phase*0.95,sin(angle)*0.32) * r
			var size_m := r * (2.1 - 0.85 * phase) * (1.0 if i < 10 else 0.50)
			_fire.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size_m), at))
			_fire.set_instance_custom_data(i, Color(angle,phase,0,0))
			_fire.set_instance_color(i, Color(2.4, 0.95 - phase*0.72, 0.09, 1.0 - phase*phase))
	_fire.visible_instance_count = 12 if _burning else 0
	_smoke.visible_instance_count = _path.size()
	var strengths := PackedFloat32Array()
	for path: Array in cut: strengths.append(Wake.opening(path,_clock))
	for i in _path.size():
		var point := _path[i]
		var age := _clock - point.w
		var t := age / LIFE
		var seed := point.w * 137.5
		var at := _drift[i]
		var seed_sin := sin(seed)
		var width := _radius * (1.13 + 1.7 * t + 0.18 * seed_sin)
		for j in cut.size():
			var path: Array = cut[j]
			var force := strengths[j]
			if force <= 0.0 or point.w > path[3]: continue
			var radial := at-Geometry3D.get_closest_point_to_segment(at,path[0],path[1])
			var reach: float = path[6]
			if radial.length_squared() < reach*reach:
				var axis: Vector3 = path[0].direction_to(path[1])
				var outward := radial+axis.cross(Vector3(cos(seed),seed_sin,0.3))*0.25
				outward /= maxf(outward.length(),reach*0.06)
				at += outward.rotated(axis,force*0.43)*reach*force*(1.0-smoothstep(0.0,reach,radial.length()))
		_smoke.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * width), at))
		_smoke.set_instance_custom_data(i, Color(0.5 * seed_sin + age * 0.18,t,fposmod(seed,1.0),0))
		var heat := exp(-age * 4.8)
		var alpha := (0.38 + 0.45 * smoothstep(0.0,0.18,age)) * (1.0 - smoothstep(0.22,1.0,t))
		_smoke.set_instance_color(i, Color(0.18 + 0.62*heat,0.145 + 0.18*heat,0.12,alpha))
	_draw_embers()

# Use the original birth position, never the current hull position. Sampling
# by simulation time keeps the same pattern at different movie playback rates.
func _draw_embers() -> void:
	var sparks := 0
	var cores := 0
	for i in range(_path.size() - 1, -1, -1):
		var point := _path[i]
		var age := _clock - point.w
		if age >= 0.56 or cores >= HOT_POINTS: break
		var origin := Vector3(point.x, point.y, point.z)
		var seed := point.w * 193.7
		if age < 0.08 or sin(seed) > 0.5:
			var heat := exp(-age * 5.5)
			var width := _radius * (1.3 + 0.5 * sin(seed)) * (0.5 + heat)
			_embers.set_instance_transform(cores, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * width), origin))
			_embers.set_instance_color(cores, Color(2.2, 0.18 + heat * 0.61, 0.04, heat * 0.82))
			cores += 1
	# Allocate a fixed number of sparks even when many wrecks fall together.
	for i in range(_path.size() - 1, -1, -1):
		var point := _path[i]
		var age := _clock - point.w
		if age >= 1.15 or sparks >= SPARKS: break
		var seed := point.w * 193.7
		for j in 3:
			if sparks >= SPARKS: break
			var angle := seed + j * 2.4
			var life := 0.74 + 0.4 * sin(angle * 1.67)
			if age >= life: continue
			var t := age / life
			var at := Vector3(point.x, point.y, point.z)
			var drift := Vector3(cos(angle), sin(angle * 2.3) + 0.3, sin(angle))
			at += drift * _radius * (0.3 + 3.4 * age) + Vector3.DOWN * (6.0 * age * age)
			var width := _radius * (0.28 + 0.09 * cos(seed)) * (1.0 - 0.55 * t)
			var slot := cores + sparks
			_embers.set_instance_transform(slot, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * width), at))
			_embers.set_instance_color(slot, Color(2.6, 0.58 - 0.50*t, 0.035, 1.0 - t*t))
			sparks += 1
	_embers.visible_instance_count = cores + sparks
