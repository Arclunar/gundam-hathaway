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

func launch(host, leader:FlightBody, single:bool) -> void:
	fixture=host
	faction=leader.team
	if get_parent() == null: leader.add_child(self)
	setup(leader,Kind.GUSTAV_SINGLE if single else Kind.KILCE)
	leader.pedal=self
	speed_mult=sim_speed_mult()
	leader._apply_top_speed()
	crew.append(leader)
	leader.escort_board=self
	hull=Hull.new()
	hull.board=self
	hull.name="Kessaria"
	hull.display_name="凯萨利亚"
	hull.team=faction
	hull.set_meta("sfs",true)
	hull.collision_layer=FlightBody.UNIT_LAYER
	hull.collision_mask=0
	add_child(hull)
	var shape:=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=Vector3(24,5,26)
	hull.add_child(shape)
	hull.damage_mult=leader.damage_mult
	lod=preload("res://scripts/immersive/immersive_board_lod.gd").new()
	lod.board=self
	add_child(lod)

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
	if is_instance_valid(lod): lod.show_real()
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
	if is_instance_valid(lod): lod.show_real()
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

# ================================================================ weapons
## 12-23 user: the board fights - a nose beam cannon and the launch tubes along the deck. With a crew it shoots what
## the pilot fights (the passenger is the gunner: quicker with two aboard); on its own it picks its target.
const NOSE := Vector3(-0.2, -4.6, -26.5) # cannon muzzle, board space
const TUBES := [Vector3(-14.1, 3.3, -3.2), Vector3(14.6, 3.1, -4.1), Vector3(-13.0, 1.4, -3.9), Vector3(13.6, 1.7, -2.9)]
const BEAM_RANGE := 3000.0
const BEAM_CONE := deg_to_rad(30.0) # the cannon hangs on a swivel under the nose
const BEAM_S := 3.2
const BEAM_SPREAD_DEG := 0.7
const SALVO_RANGE := Vector2(700.0, 3600.0)
const SALVO_CONE := deg_to_rad(40.0)
const SALVO_S := 15.0
const SALVO_GAP_S := 0.16
const SALVOS := 4
static var _salvo_gate := -100000 # one board at a time: no wall of missiles, and the smoke stays cheap
var beams := 0
var salvos_left := SALVOS
var foe: FlightBody
var lod: Node3D # immersive_board_lod.gd
var _beam_cd := randf_range(1.0, 3.0)
var _salvo_cd := randf_range(1.0, 4.0)
var _rack := 0 # rounds still to leave in this salvo
var _rack_cd := 0.0
var _scan := 0.0
var _aim := Vector3.ZERO

func _pilot_of() -> FlightBody:
	for unit in _living_crew:
		if is_instance_valid(unit) and unit.alive: return unit
	return null

## What the crew fights; a pilot told to hold a post ignores everything outside it, and so does the board.
func _pick_foe() -> FlightBody:
	var pilot := _pilot_of()
	if pilot != null:
		var t = pilot.get("_target")
		if not is_instance_valid(t) or not t.alive: return null
		if pilot.hold_point.is_finite() and t.global_position.distance_to(pilot.hold_point) > pilot.hold_radius: return null
		return t
	var best: FlightBody
	var best_d := 6000.0
	for unit in Game.live_hostiles_of(hull):
		var d: float = unit.global_position.distance_to(global_position)
		if unit is FlightBody and d < best_d:
			best_d = d
			best = unit
	return best

func _sees(from: Vector3) -> bool:
	if preload("res://scripts/combat/smoke_screen.gd").blocks(from, foe.global_position): return false
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, foe.global_position, FlightBody.WORLD_LAYER)).is_empty()

func _tick_weapons(dt: float) -> void:
	if hull == null or not hull.alive or not is_instance_valid(fixture) or not is_instance_valid(fixture.projectiles): return
	_beam_cd -= dt
	_salvo_cd -= dt
	_rack_cd -= dt
	_scan -= dt
	if _scan <= 0.0:
		_scan = 0.25
		var next := _pick_foe()
		if next != foe: _aim = next.global_position if next != null else Vector3.ZERO
		foe = next
	if not is_instance_valid(foe) or not foe.alive:
		_rack = 0
		return
	_aim = _aim.lerp(foe.global_position, 1.0 - exp(-dt / maxf(fixture._difficulty().ai_reaction_lag, 0.05)))
	if _rack > 0:
		if _rack_cd <= 0.0: _launch_round()
		return
	if _beam_cd > 0.0 and (_salvo_cd > 0.0 or salvos_left <= 0): return
	var nose := -global_basis.z
	var to := _aim - global_position
	var dist := to.length()
	var off := nose.angle_to(to)
	if _beam_cd <= 0.0 and dist < BEAM_RANGE and off < BEAM_CONE:
		_beam_cd = 0.3 # blocked: look again soon
		var muzzle := global_transform * NOSE
		if _sees(muzzle):
			_beam_cd = BEAM_S * (1.0 if riders.size() > 1 else 1.35) * randf_range(0.85, 1.25)
			_fire_beam(muzzle)
			return
	if _salvo_cd <= 0.0 and salvos_left > 0 and dist > SALVO_RANGE.x and dist < SALVO_RANGE.y and off < SALVO_CONE and Engine.get_physics_frames() - _salvo_gate > 50:
		_salvo_cd = 0.4
		if _sees(global_position + Vector3.UP * 6.0):
			_salvo_gate = Engine.get_physics_frames()
			_salvo_cd = SALVO_S * randf_range(0.85, 1.3)
			salvos_left -= 1
			_rack = TUBES.size()

## The cannon hits like two of the crew's rifle shots, a round like half a bazooka rocket.
const GUN_RIFLE := 6.0 # SuitProfile.gustav00().rifle_damage
func _fire_beam(muzzle: Vector3) -> void:
	const Pulse := preload("res://scripts/simulation/xi_beam_bolt.gd")
	Pulse.flash(fixture.projectiles, hull, muzzle, muzzle.direction_to(_aim), GUN_RIFLE * hull.damage_mult * FlightBody.RIFLE_DAMAGE_MULT * 2.0, BEAM_SPREAD_DEG)
	Audio.play_3d("xi_beam_rifle", muzzle, -1.0, randf_range(0.84, 0.90), 9000.0)
	beams += 1
	shots += 1
	fixture.enemy_shots += 1
	fixture._on_enemy_attack(hull)

func _launch_round() -> void:
	var tube: Vector3 = TUBES[_rack % TUBES.size()]
	_rack -= 1
	_rack_cd = SALVO_GAP_S
	var from := global_transform * tube
	var m := Missile._configure(from, (-global_basis.z + global_basis.y * 0.12).normalized(), foe, hull, 70.0 * 0.5)
	m.blast_radius_override = FX.ROCKET_EXPL_R
	m.no_reacquire = true
	m.trail_level = Missile.Trail.LOW
	m.make_straight()
	m.deploy_time = 0.35 # out of the tube along the deck, then it points at the lead and goes
	Missile._attach(fixture.projectiles, m, from)
	FX.launch_flash(fixture.projectiles, from, 0.6)
	Audio.play_3d("xi_missile_launch", from, -4.0, 1.0, 7000.0)
	shots += 1
	if _rack == 3: fixture._on_enemy_attack(hull)

# ================================================================ flight on its own
## Attack runs: in past the target on its own side, firing, then out and round again. It comes back for its crew
## only when they are out of the fight - picking them up under fire just had them hop on and off.
const RUN_SPEED := 185.0
const TURN_RATE := 0.95
const BREAK_IN_M := 520.0
const BREAK_OUT_M := 1900.0
const FLOOR_M := 230.0
const PICKUP_CLEAR_M := 2800.0
const STAY_S := 9.0
const LEAVE_S := 50.0 # story: a board without crew fights on this long, then flies off
var _side := 1.0 if randf() < 0.5 else -1.0
var _tier := randf_range(60.0, 320.0)
var _breaking := false
var _climb := 0.0
var _probe := 0.0
var _alone := 0.0
var _bank := 0.0

func _wants_crew() -> bool:
	if elapsed < STAY_S or _living_crew.is_empty(): return false
	for unit in _living_crew:
		var t = unit.get("_target")
		if is_instance_valid(t) and t.alive and t.global_position.distance_to(unit.global_position) < PICKUP_CLEAR_M: return false
	return true

func _fly(dt: float) -> void:
	var goal := -global_basis.z
	if elapsed < 1.2: goal = (-global_basis.z + Vector3.UP * 0.35 + global_basis.x * _side * 0.4) # clear of the crew first
	elif _alone > LEAVE_S and fixture.get("story_driven"):
		goal = Vector3(global_position.x - fixture.player.global_position.x, 900.0, global_position.z - fixture.player.global_position.z) if is_instance_valid(fixture.player) else goal
	elif is_instance_valid(foe):
		var to := foe.global_position - global_position
		var flat := Vector3(to.x, 0.0, to.z)
		if _breaking and flat.length() > BREAK_OUT_M: _breaking = false
		elif not _breaking and flat.length() < BREAK_IN_M:
			_breaking = true
			_side = -_side
		var beside := flat.normalized().cross(Vector3.UP) * _side
		if _breaking: goal = -flat.normalized() * 0.8 + beside * 0.8 + Vector3.UP * clampf((foe.global_position.y + _tier - global_position.y) / 500.0, -0.4, 0.6)
		else: goal = to + beside * 130.0 + Vector3.UP * _tier * clampf(flat.length() / 1500.0, 0.0, 1.0)
	elif _pilot_of() != null:
		goal = _pilot_of().global_position + Vector3.UP * 120.0 + _pilot_of().global_basis.x * _side * 160.0 - global_position
	goal = goal.normalized()
	_probe -= dt
	if _probe <= 0.0:
		_probe = 0.25
		var ahead := PhysicsRayQueryParameters3D.create(global_position, global_position + course * 3.0, FlightBody.WORLD_LAYER)
		var below := global_position.y < FLOOR_M + course.y * -2.0
		_climb = 1.0 if below or not get_world_3d().direct_space_state.intersect_ray(ahead).is_empty() else 0.0
	if _climb > 0.0: goal = (Vector3(goal.x, 0.0, goal.z).normalized() * 0.5 + Vector3.UP).normalized()
	var speed := move_toward(course.length(), RUN_SPEED * speed_mult, 70.0 * speed_mult * dt)
	var dir := course.normalized() if course.length() > 5.0 else -global_basis.z
	var before := dir
	var angle := dir.angle_to(goal)
	if angle > 0.001: dir = dir.slerp(goal, minf(1.0, TURN_RATE * dt / angle)).normalized() if angle < 3.1 else dir.rotated(Vector3.UP, TURN_RATE * dt)
	course = dir * speed
	global_position += course * dt
	var turn := before.cross(dir).y / maxf(dt, 0.0001)
	_bank = lerpf(_bank, clampf(turn * 0.9, -0.8, 0.8), 1.0 - exp(-3.0 * dt))
	var level := Basis.looking_at(dir, Vector3.UP) if absf(dir.y) < 0.98 else global_basis
	global_basis = level * Basis(Vector3.BACK, _bank)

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
			_tick_weapons(dt)
			return
	if not is_instance_valid(owner_rider) or not owner_rider.alive: owner_rider=survivors[0]
	elapsed+=dt
	_alone=_alone+dt if survivors.is_empty() else 0.0
	if not _wants_crew():
		_tick_weapons(dt)
		_fly(dt)
		if _alone>LEAVE_S+45.0 and fixture.get("story_driven"):
			hull.retire()
			alive=false
			queue_free()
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
	pilot._apply_top_speed()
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
