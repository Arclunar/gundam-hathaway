extends RefCounted
## One dense core per visible blast. Its owner removes it on expiry or scene exit.
const LIFE_S := 30.0
const BLOCK_OPACITY := 0.35
static var _clouds: Dictionary = {} # instance id -> centre xyz, squared radius

static func update(id: int, at: Vector3, radius: float) -> void:
	_clouds[id] = Vector4(at.x, at.y, at.z, radius * radius)

static func remove(id: int) -> void:
	_clouds.erase(id)

static func brief(effect: Node3D, radius: float, seconds: float) -> void:
	if not effect.is_inside_tree(): return
	var id := effect.get_instance_id()
	update(id, effect.global_position, radius)
	effect.tree_exiting.connect(remove.bind(id), CONNECT_ONE_SHOT)
	effect.get_tree().create_timer(seconds, false).timeout.connect(remove.bind(id), CONNECT_ONE_SHOT)

static func blocks(a: Vector3, b: Vector3) -> bool:
	for id in _clouds:
		var core: Vector4 = _clouds[id]
		var p := Vector3(core.x, core.y, core.z)
		if Geometry3D.get_closest_point_to_segment(p, a, b).distance_squared_to(p) < core.w: return true
	return false
