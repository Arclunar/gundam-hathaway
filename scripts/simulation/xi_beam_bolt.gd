extends Node
## 12-11 user: Gustav beam rifle = the Xi beam look (pink, thinner) on a travelling bolt. Follows a Projectile: each
## frame the beam spans the last BOLT_LEN_M of its path (or back to the muzzle); when the projectile is gone the beam
## stops being refreshed and fades out like an Xi shot.
const XiBeam := preload("res://scripts/simulation/xi_beam.gd")
var proj: Node3D
var shooter: Node3D
var start := Vector3.ZERO
var dir := Vector3.FORWARD
var width := 0.5
var length_m := 260.0
var _beam: Node3D

static func follow(container: Node, p: Node3D, shooter_unit: Node3D, from: Vector3, width_mult: float, length: float) -> void:
	var b = load("res://scripts/simulation/xi_beam_bolt.gd").new()
	b.proj = p
	b.shooter = shooter_unit
	b.start = from
	b.dir = -p.global_basis.z
	b.width = width_mult
	b.length_m = length
	container.add_child(b)
	var tracer = p.get("_tracer")
	if tracer != null and is_instance_valid(tracer): tracer.visible = false
	for c in p.get_children(): if c.name.begins_with("rifle_beam") or c is GPUParticles3D: c.visible = false

func _process(_delta: float) -> void:
	if not is_instance_valid(proj):
		queue_free() # the beam node fades by itself
		return
	var tracer = proj.get("_tracer")
	if tracer != null and is_instance_valid(tracer): tracer.visible = false # Projectile._sync_tracer re-shows it
	var head := proj.global_position
	var tail := head - dir * minf(length_m, head.distance_to(start))
	if head.distance_to(tail) < 1.0: return
	if is_instance_valid(_beam) and _beam.age < XiBeam.HOLD: _beam.sustain(tail, dir, head)
	elif is_instance_valid(shooter): _beam = XiBeam.spawn(get_parent(), shooter, tail, dir, head, false, width, true)
