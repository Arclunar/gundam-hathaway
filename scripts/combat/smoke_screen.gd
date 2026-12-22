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

## 12-20 user: immersive battlefield (clouds / Minovsky density) adds its own sight blockers here; unset = unchanged.
static var extra_block := Callable()

static func blocks(a: Vector3, b: Vector3) -> bool:
	for id in _clouds:
		var core: Vector4 = _clouds[id]
		var p := Vector3(core.x, core.y, core.z)
		if Geometry3D.get_closest_point_to_segment(p, a, b).distance_squared_to(p) < core.w: return true
	return extra_block.is_valid() and extra_block.call(a, b)

## Same answer for a pair of units, reused for PAIR_TICKS (either direction): seekers, target tracking and lock
## checks asked the clouds / city about the same pair several times per tick. Without the immersive blockers it is cheap.
const PAIR_TICKS := 4
static var _pairs := {} # pair -> tick it was asked * 2 + blocked

static func blocks_units(a: Node3D, b: Node3D) -> bool:
	if not extra_block.is_valid(): return blocks(a.global_position, b.global_position)
	var ia := a.get_instance_id()
	var ib := b.get_instance_id()
	var key := Vector4i(mini(ia, ib) >> 32, mini(ia, ib), maxi(ia, ib) >> 32, maxi(ia, ib))
	var tick := Engine.get_physics_frames()
	var known: int = _pairs.get(key, -1000)
	var age := tick - (known >> 1)
	if age >= 0 and age < PAIR_TICKS: return known & 1 == 1
	if _pairs.size() > 1024: _pairs.clear()
	var hit := blocks(a.global_position, b.global_position)
	_pairs[key] = tick * 2 + int(hit)
	return hit
