extends "res://scripts/testbed/gustav_escort.gd"

var flight_index:int
var _scan_phased := false
var candidate:FlightBody
var visible_time:=0.0
var role:="waiting"
var waypoint:=Vector3.ZERO
var navigating:=false
var _sight_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO,Vector3.ZERO,WORLD_LAYER)

func available() -> bool:
	return not scripted and not is_carried() and not has_pedal() and not (is_instance_valid(escort_board) and escort_board.meeting>0)

func busy() -> bool:
	return not available() or flash_blind_left>0 or (is_instance_valid(_target) and state in [State.EVADE,State.EXTEND])

func _refresh_target(delta:float) -> void:
	_target_scan_left-=delta
	if _target_scan_left<=0 or not is_instance_valid(candidate) or not candidate.alive:
		var next:=_pick_target()
		if candidate!=next: visible_time=0
		candidate=next
		# First acquisition is immediate. Spread only periodic rechecks across
		# the following scan interval. LOS and reaction clocks remain per step.
		_target_scan_left = TARGET_SCAN_INTERVAL
		if not _scan_phased and is_instance_valid(next):
			_target_scan_left *= float(1 + (flight_index % 8)) / 8.0
			_scan_phased = true
	_target=null
	if not is_instance_valid(candidate) or not candidate.alive or candidate.is_queued_for_deletion() or candidate.team==team:
		visible_time=0
		return
	_sight_ray.from = global_position
	_sight_ray.to = candidate.global_position
	if not get_world_3d().direct_space_state.intersect_ray(_sight_ray).is_empty():
		visible_time=0
		return
	visible_time+=delta
	if visible_time>=difficulty.ai_reaction_lag: _target=candidate

func _think(delta:float) -> void:
	if flash_blind_left>0 or is_carried():
		visible_time=0
		_target=null
		observed_target=null
		_burst_hold=false
	super._think(delta)

func _blend_formation(desired:Vector3) -> Vector3:
	if not navigating or busy() or _needs_pull_up(): return super._blend_formation(desired)
	var route:=global_position.direction_to(waypoint)
	if route.is_zero_approx(): return desired
	return route if not is_instance_valid(_target) else desired.slerp(route,0.6).normalized()
