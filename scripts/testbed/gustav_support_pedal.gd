extends FlightPedal
# Simulation fixture only. Each flight keeps a single identity and one HP pool.
# LockOnSystem expects FlightBody. The board remains the sole motion and HP owner.
class Hull extends FlightBody:
	var board:FlightPedal
	var previous:Vector3
	func _enter_tree() -> void:
		Game.register(self) # reparenting on departure/recovery unregisters the body
	func _ready() -> void:
		previous=global_position
		max_hp=board.max_hp
		hp=board.hp
		board.damaged.connect(func(_amount): hp=board.hp)
	func _physics_process(dt:float) -> void:
		if not alive: return
		velocity=(global_position-previous)/maxf(0.00001,dt)
		previous=global_position
		fm.velocity=velocity
		fm.speed=velocity.length()
	func retire() -> void:
		if not alive: return
		alive=false
		collision_layer=0
		Game.forget_locks_of(self)
	func destroy(killer:Node3D,_reason:="") -> void:
		if not alive: return
		if killer==Game.player: Game.pedals_destroyed+=1
		board.break_off(true)
	func take_damage(amount:float,source:Node3D,_type:=Damage.Type.RAM) -> void:
		if alive and board.alive and is_hostile_to(source) and board.take_damage(amount):
			destroy(source)

var faction:int
var crew:Array[FlightBody]=[]
var _living_crew: Array[FlightBody] = []
var free_flight:=false
var elapsed:=0.0
var grace:=2.0
var meeting:=0.0
var pickups:=0
var shots:=0
var hull:Hull
var fixture
var seat:=Vector3.ZERO
var course:=Vector3.ZERO
var next_shot:=0.0

func launch(host, leader:FlightBody, single:bool) -> void:
	fixture=host
	faction=leader.team
	if get_parent() == null: leader.add_child(self)
	setup(leader,Kind.GUSTAV_SINGLE if single else Kind.KILCE)
	leader.pedal=self
	leader.apply_pedal_flight_bonus()
	crew.append(leader)
	leader.escort_board=self
	hull=Hull.new()
	hull.board=self
	hull.name="Kessaria"
	hull.display_name="KESSARIA"
	hull.team=faction
	hull.set_meta("sfs",true)
	hull.collision_layer=FlightBody.UNIT_LAYER
	hull.collision_mask=0
	add_child(hull)
	var shape:=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=Vector3(24,5,26)
	hull.add_child(shape)
	gun_fired.connect(func(): shots+=1; fixture.enemy_shots+=1)

func passenger(unit:FlightBody) -> void:
	add_rider(unit)
	if not has_rider(unit): return
	if not crew.has(unit): crew.append(unit)
	unit.escort_board=self
	unit.set_carried_by(owner_rider,unit.pedal_slot)
	unit._apply_carried(0.0)

func wreck_velocity() -> Vector3:
	return hull.fm.velocity if free_flight else super.wreck_velocity()

# Both KILCE crew exports already contain the empty deck under these four
# roots. Keep its mesh instances, material overrides and nozzle bindings when
# launching the crew together. Other layouts still use the full rebuild.
const DECK_ROOTS := [&"ParentNode", &"ParentNode_001", &"ParentNode_002", &"ParentNode_003"]

# The paired export contains the exact deck and front seat of the single
# export. Keep both groups resident across dismounts, including wave staging.
func _visual_asset_state(vis: int) -> int:
	return Vis.BOTH if kind == Kind.KILCE and vis == Vis.SLOT0_ONLY else vis

var _cached_model_id := 0
var _seat_origins: Array[Transform3D] = []
var _seat_owners := [0, 0]
var _seat_groups: Array[Node3D] = []

func _cache_seats() -> bool:
	if _cached_model_id == _model.get_instance_id(): return true
	for path in DECK_ROOTS:
		if not _model.has_node(NodePath(path)): return false
	var front := _model.get_node_or_null("ParentNode_005") as Node3D
	var rear := _model.get_node_or_null("ParentNode_004") as Node3D
	if front == null or rear == null or front.get_child_count()!=215 or rear.get_child_count()!=215: return false
	_seat_groups.assign([front,rear])
	_seat_origins.assign([front.transform,rear.transform])
	_cached_model_id = _model.get_instance_id()
	_seat_owners = [0,0]
	for unit in riders:
		if is_instance_valid(unit): _seat_owners[unit.pedal_slot] = unit.get_instance_id()
	return true

func _show_seats(vis: int) -> void:
	var stance := []
	for slot in 2:
		var group := _seat_groups[slot]
		var occupant: FlightBody = null
		for unit in riders:
			if is_instance_valid(unit) and unit.pedal_slot == slot: occupant = unit
		if occupant == null:
			group.visible = false
			if is_inside_tree() and not group.top_level: group.top_level = true
			continue
		if group.top_level:
			group.top_level = false
			group.transform = _seat_origins[slot]
		if _seat_owners[slot] != occupant.get_instance_id():
			preload("res://scripts/testbed/gustav_mounted_pose.gd").apply(_model,[occupant])
			_seat_owners[slot] = occupant.get_instance_id()
		stance.append(str(occupant.name).trim_prefix("Gustav").to_int())
		group.visible = true
	_model.set_meta("stance",stance)
	for part in _model.get_children():
		if part is MeshInstance3D: part.visible = vis != Vis.EMPTY
	_built_vis = vis
	_sync_rider_model_visibility()
	if is_instance_valid(owner_rider): _align_to_rider(owner_rider)

func refresh_state_visual() -> void:
	var vis := vis_state()
	if kind != Kind.KILCE or vis == Vis.SLOT1_ONLY:
		super.refresh_state_visual()
		return
	if not _visual_ready or not is_instance_valid(_model) or not _cache_seats():
		super.refresh_state_visual()
		if not is_instance_valid(_model) or not _cache_seats(): return
	_show_seats(vis)

# Only the four deck subtrees survive a mounted Kessaria breakup.
# Leave the hidden duplicate crew on the retiring board.
func _wreck_parts() -> Array:
	if kind != Kind.KILCE or _built_vis != Vis.EMPTY: return []
	if not (_model.has_node("ParentNode_004") or _model.has_node("ParentNode_005")): return []
	for path in DECK_ROOTS:
		if not _model.has_node(NodePath(path)): return []
	return DECK_ROOTS

func break_off(by_break:=true) -> Array:
	if not alive: return []
	if by_break:
		meeting=0
		if hull: hull.retire()
		return super.break_off(true)
	if free_flight or grace>0: return []
	meeting=0
	var who:=riders.duplicate()
	var start:=global_transform
	seat=position
	course=owner_rider.fm.velocity
	reparent(fixture.units)
	riders.clear()
	free_flight=true
	elapsed=0.0
	next_shot=0.75
	refresh_state_visual()
	global_transform=start
	sync_cockpit_visibility(false)
	for unit in who:
		if not is_instance_valid(unit): continue
		unit.set_rider_hidden(false)
		unit.pedal=null
		unit.carried_by=null
		unit.pedal_slot=0
		unit._apply_profile_to_flight()
		unit.set_enemy_speed_mult(unit.enemy_speed_mult)
		unit.fm.velocity=course
		unit.fm.speed=course.length()
	return who

func can_fire_gun() -> bool:
	if free_flight: return alive and gun_cooldown<=0 and is_instance_valid(owner_rider) and owner_rider.alive
	return super.can_fire_gun()

func _physics_process(dt:float) -> void:
	if not alive or is_queued_for_deletion(): return
	grace=maxf(0,grace-dt)
	var survivors := _living_crew
	survivors.clear()
	for member in crew:
		if is_instance_valid(member) and member.alive: survivors.append(member)
	# With nobody left to recover, stay in the encounter as an autonomous SFS.
	if survivors.is_empty():
		if not free_flight:
			grace=0
			break_off(false)
		owner_rider=hull
	if not free_flight:
		if not is_instance_valid(owner_rider) or not owner_rider.alive:
			grace=0
			break_off(false)
		else:
			meeting=maxf(0.0,meeting-dt)
			for index in range(riders.size() - 1, -1, -1):
				var unit = riders[index]
				if is_instance_valid(unit) and not unit.alive:
					unit.carried_by=null
					unit.pedal_slot=0
					remove_rider(unit)
			return
	if not is_instance_valid(owner_rider) or not owner_rider.alive: owner_rider=survivors[0]
	elapsed+=dt
	if elapsed<4.0 or survivors.is_empty():
		var away:=global_basis.x*95.0+Vector3.UP*42.0
		if survivors.is_empty() and is_instance_valid(fixture.player):
			var delta_to:Vector3=fixture.player.global_position-global_position
			var radial:=delta_to.normalized()
			away=radial*clampf(delta_to.length()-700.0,-100.0,160.0)+radial.cross(Vector3.UP)*75.0
		course=course.lerp(away,1.0-exp(-2.0*dt))
		global_position+=course*dt
		var target=fixture.player
		if elapsed>=next_shot and is_instance_valid(target) and target.alive and target.team!=faction:
			if (not is_instance_valid(fixture.get("gustav_team")) or get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position,target.global_position,FlightBody.WORLD_LAYER)).is_empty()) and fire_gun(fixture.projectiles,target): next_shot=elapsed+0.7
		return
	# Approach the moving seat, never move the pilot to the board.
	var pilot:FlightBody=survivors[pickups%survivors.size()]
	owner_rider=pilot
	var goal:Vector3=pilot.global_transform*seat
	global_basis=global_basis.slerp(pilot.global_basis,1.0-exp(-6.0*dt)).orthonormalized()
	var gap:=global_position.distance_to(goal)
	global_position=global_position.move_toward(goal,(FlightPedal.CALL_SPEED+pilot.fm.velocity.length())*dt)
	if global_position.distance_to(goal)>0.5 or global_basis.get_rotation_quaternion().angle_to(pilot.global_basis.get_rotation_quaternion())>0.08: return
	free_flight=false
	pickups+=1
	reparent(pilot)
	basis=Basis.IDENTITY
	pilot._complete_pedal_mount(self)
	_align_to_rider(pilot)
	grace=6.0
	if survivors.size()>1:
		meeting=12.0
		grace=13.0

func rendezvous(unit:FlightBody,dt:float) -> bool:
	if not alive or free_flight or meeting<=0 or not is_instance_valid(owner_rider) or not owner_rider.alive: return false
	unit.combat_buffs.restore_motion(unit)
	if unit==owner_rider:
		unit.fm.velocity=unit.fm.velocity.move_toward(unit.forward()*28,dt*unit.fm.accel)
		unit.velocity=unit.fm.velocity
		unit.move_and_slide()
	else:
		var goal:=slot_world_position(1)
		var offset:=goal-unit.global_position
		var cap:=maxf(unit.fm.ab_speed,unit.fm.max_speed)
		var desired:Vector3=owner_rider.fm.velocity+offset.normalized()*minf(offset.length()*3,sqrt(1.4*unit.fm.accel*offset.length()))
		unit.velocity=unit.fm.velocity.move_toward(desired.limit_length(cap),dt*unit.fm.accel)
		unit.move_and_slide()
		unit.fm.velocity=unit.velocity
		var error:=unit.global_basis.get_rotation_quaternion().angle_to(owner_rider.global_basis.get_rotation_quaternion())
		unit.global_basis=unit.global_basis.slerp(owner_rider.global_basis,minf(1,dt*minf(unit.fm.pitch_rate,unit.fm.yaw_rate)/maxf(error,0.001))).orthonormalized()
		if unit.fm.velocity.distance_to(owner_rider.fm.velocity)<9 and unit.global_position.distance_to(goal)<2.5 and unit.global_basis.get_rotation_quaternion().angle_to(owner_rider.global_basis.get_rotation_quaternion())<0.1:
			passenger(unit)
			meeting=0
			grace=6
	unit.fm.speed=unit.fm.velocity.length()
	return true
