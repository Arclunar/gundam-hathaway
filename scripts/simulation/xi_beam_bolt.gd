extends RefCounted
## Gustav testbed. One instantaneous pink Xi effect, one collision result.
const Beam := preload("res://scripts/simulation/xi_beam.gd")
const EXTRA_SPREAD_DEG := 0.65

static func flash(container: Node, shooter: Node3D, origin: Vector3, axis: Vector3, amount: float, spread: float) -> Dictionary:
	var tangent:=axis.cross(Vector3.UP if absf(axis.y)<0.97 else Vector3.RIGHT).normalized()
	var dir:=axis.rotated(tangent.rotated(axis,randf()*TAU),deg_to_rad(spread)*sqrt(randf())).normalized()
	var result:=Beam.hitscan(shooter,origin,dir,Beam.RANGE)
	var victim=result.collider
	if victim!=null and victim!=shooter and (not victim.has_method("is_hostile_to") or victim.is_hostile_to(shooter)):
		victim.take_damage(amount,shooter,Damage.Type.BEAM)
	else:
		result.collider=null
	Beam.spawn(container,shooter,origin,dir,result.point,result.collider!=null,1.0,true)
	return result
