extends Node3D
## 12-10 user (Xi key 1): shield-launched airburst shell. Flies straight to a fixed burst point (the lead
## point on `intercept_target`), bursts at the timer or when within half the radius of the target, and
## shoots down every hostile missile within `radius`. In group "flak_shells" so Interceptor.engaged_targets
## counts its target as taken (key 4 / key 1 never double up).
var shooter: Node3D
var intercept_target: Node3D
var speed := 1050.0
var radius := 60.0
var area_damage := 0.0
var _spent := false
var fuse_s := 1.0
var _dir := Vector3.FORWARD
var _age := 0.0

func launch(from: Vector3, burst_at: Vector3) -> void:
	global_position = from
	_dir = from.direction_to(burst_at)
	fuse_s = from.distance_to(burst_at) / speed
	add_to_group("flak_shells")
	var glow := MeshInstance3D.new() # shortcut: placeholder shell (emissive bead); artist may replace
	var s := SphereMesh.new()
	s.radius = 1.2
	s.height = 2.4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.4)
	s.material = mat
	glow.mesh = s
	add_child(glow)

func _physics_process(delta: float) -> void:
	_age += delta
	global_position += _dir * speed * minf(delta, maxf(0.0, fuse_s - _age + delta))
	var near := is_instance_valid(intercept_target) and global_position.distance_to(intercept_target.global_position) < radius * 0.5
	if _age >= fuse_s or near: burst()

func burst() -> void:
	if _spent: return
	_spent = true
	FX.flak_burst(get_parent(), global_position, radius)
	if area_damage > 0.0 and is_instance_valid(shooter):
		# Snapshot the roster because destruction can unregister a unit immediately.
		for unit in Game.units.duplicate():
			if not is_instance_valid(unit) or unit == shooter or unit.is_queued_for_deletion(): continue
			if not unit.alive or not unit.is_hostile_to(shooter): continue
			var hull: float = unit.hull_radius() if unit.has_method("hull_radius") else 0.0
			var gap := maxf(global_position.distance_to(unit.global_position) - hull, 0.0)
			if gap <= radius:
				unit.take_damage(area_damage * lerpf(1.0, 0.35, gap / maxf(radius, 0.01)), shooter, Damage.Type.FUNNEL)
	for m in get_tree().get_nodes_in_group("missiles"):
		if not is_instance_valid(m) or m.is_queued_for_deletion() or not m.has_method("shot_down"): continue
		var sh = m.get("shooter")
		if sh == shooter or (sh != null and is_instance_valid(sh) and sh.has_method("is_hostile_to") and not sh.is_hostile_to(shooter)): continue
		if m.global_position.distance_to(global_position) <= radius: m.shot_down()
	queue_free()
