extends Node

# Consume the preceding physics step together. Reports contain values only.
var members:Array=[]
var pairs:Array=[]
var clock:=0.0
var next_update:=0.0
var reports:Array=[]
var memory:Dictionary={}
var handoffs:=0
var reserved:Array[Vector3]=[]

func _physics_process(delta:float) -> void:
	clock+=delta
	if clock<next_update: return
	next_update=clock+BanditAI.TARGET_SCAN_INTERVAL
	members=members.filter(func(u): return is_instance_valid(u) and u.alive and not u.is_queued_for_deletion())
	var spare:=members.duplicate()
	for pair in pairs.duplicate():
		pair.units=pair.units.filter(func(u): return is_instance_valid(u) and u in members)
		if pair.units.size()<2:
			pairs.erase(pair)
		else:
			for u in pair.units: spare.erase(u)
	if members.size()<2:
		reports.clear()
		memory.clear()
		for u in members:
			u.navigating=false
			u.role="solo"
		return
	while spare.size()>=2:
		pairs.append({"units":[spare.pop_front(),spare.pop_front()],"lead":-1})
	while not reports.is_empty() and reports.front().ready<=clock:
		memory=reports.pop_front()
	if not memory.is_empty() and clock-memory.time>4.0: memory.clear()
	reserved.clear()
	for u in members:
		u.navigating=false
		u.role="transit" if u.busy() else "search"
		if u.available() and is_instance_valid(u.observed_target) and u._target==u.observed_target and u.flash_blind_left<=0:
			reports.append({"time":clock,"ready":clock+u.difficulty.ai_reaction_lag,"source":u.flight_index,"pos":u._lag_pos,"velocity":u.observed_velocity})
	for i in pairs.size():
		var pair:Dictionary=pairs[i]
		var lead=null
		for u in pair.units:
			if u.busy() or not is_instance_valid(u.observed_target): continue
			if lead==null:
				lead=u
				continue
			var facing:float=u.forward().dot(u.global_position.direction_to(u._lag_pos))
			var current:float=lead.forward().dot(lead.global_position.direction_to(lead._lag_pos))
			if (current<0 and facing>=0) or ((current<0)==(facing<0) and u.flight_index==pair.lead):
				lead=u
		if lead!=null:
			if pair.lead>=0 and pair.lead!=lead.flight_index: handoffs+=1
			pair.lead=lead.flight_index
			lead.role="contact"
		for u in pair.units:
			if u==lead or u.busy(): continue
			if lead!=null: u.role="support"
			_route(u,i,pair.units[0]==u)
	for u in spare:
		if not u.busy():
			u.role="reserve"
			_route(u,pairs.size(),true)

func _route(u,index:int,left:bool) -> void:
	var origin:Vector3=u.global_position
	var axis:Vector3=u.forward()
	var focus:Vector3=origin+axis*1000
	if is_instance_valid(u.observed_target):
		focus=u._lag_pos
	elif not memory.is_empty():
		focus=memory.pos+memory.velocity*minf(clock-memory.time,1.0)
	var side:Vector3=origin.direction_to(focus).cross(Vector3.UP).normalized()
	var best:=-INF
	for sign_side in [-1,1]:
		var offset:Vector3=side*sign_side*(-1 if left else 1)*(450+index*240)
		var goal:=focus+offset+Vector3.UP*(100+index*120)
		var path:=origin.direction_to(goal)
		if axis.dot(path)<-0.5: continue
		var ray:=PhysicsRayQueryParameters3D.create(origin,goal,FlightBody.WORLD_LAYER)
		if not u.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			goal=origin+offset+Vector3.UP*150
			if axis.dot(origin.direction_to(goal)) < -0.5: continue
			ray.to=goal
			if not u.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): continue
		if reserved.any(func(p): return p.distance_to(goal)<200): continue
		if members.any(func(v): return v!=u and Geometry3D.get_closest_point_to_segment(v.global_position,origin,goal).distance_to(v.global_position)<55): continue
		var score:=axis.dot(origin.direction_to(goal))+(0.2 if sign_side==-1 else 0.0)
		if score>best:
			best=score
			u.navigating=true
			u.waypoint=goal
	if u.navigating: reserved.append(u.waypoint)
