extends "res://scripts/simulation/xi_simulation_player.gd"
## Separate player capability route. Reuses only the common coordinator pipeline,
## camera/reticle interfaces; never calls Xi initialization, weapons or visual layers.
const GustavAdapter=preload("res://scripts/simulation/gustav_input_adapter.gd")
var thrust_seconds:=4.0 # provisional first-slice gameplay budget
var turn_rate:=1.0
var turn_acceleration:=2.2
var can_slash:=false
var platform_enabled:=true
var deck_trigger:=false
var deck_edge:=false
var deck_launch:=false
var deck_cd:=0.0
var deck_reload:=0.0
var deck_stock:=4
var carrying:=false
var prop: Node3D
var empty_model: Resource
var thrust_left:=thrust_seconds
var last_pedal_message:=""
var model_note:=""
var attitude: Node # suit_attitude.gd
var castoff_boards: Array[FlightPedal]=[]

static func player_profile() -> SuitProfile:
	var p:=SuitProfile.gustav00_armed() # fresh instance; enemy/target profiles untouched
	p.target_height=22.0 # nominal height; head-top asset metrology remains pending
	p.has_missiles=false
	p.cannon_enabled=false
	p.ifield_hp=0.0
	p.model_path=preload("res://scripts/testbed/gustav_model.gd").selected()
	return p

func initialize_simulation() -> void:
	input_adapter=GustavAdapter.new()
	input_adapter.body=self
	for action in ["cruise_toggle","missile","funnel_missile","flak","intercept"]+([] if can_slash else ["saber"]):
		input_adapter.bindings[action]=[]
	dynamics.config.top_speed=profile.player_top_speed()
	dynamics.config.max_angular_rate=turn_rate
	dynamics.config.angular_acceleration=turn_acceleration
	dynamics.environment_mode = Dynamics.EnvironmentMode.BALLISTIC if map_has_atmosphere() else Dynamics.EnvironmentMode.SPACE
	dynamics.reset(global_position,global_basis)
	input_adapter.mouse_sensitivity=dynamics.config.mouse_sensitivity
	combat.capacity=profile.rifle_magazine
	combat.ammo=combat.capacity
	combat.interval=profile.rifle_interval
	combat.reload_seconds=profile.rifle_reload_time
	combat.mode=Combat.Mode.AUTO
	weapon_pose=preload("res://scripts/simulation/gustav_player_pose.gd").new()
	weapon_pose.bind(self)
	if not weapon_pose.available and profile.id==SuitProfile.Id.GUSTAV00:
		# Fail to the original bound model rather than claim unverified geometry works.
		profile.model_path=SuitProfile.gustav00_armed().model_path
		_rebuild_visual()
		weapon_pose=preload("res://scripts/simulation/gustav_player_pose.gd").new()
		weapon_pose.bind(self)
		model_note="升级模型持枪绑定未通过，使用原绑定模型"
		push_warning(model_note)
	attitude=preload("res://scripts/flight/suit_attitude.gd").attach(self,true) # stepped below, before the arm is solved
	attitude.gain=0.75
	attitude.top_speed=dynamics.config.top_speed*0.28 # what 4 s of thrust really reaches
	fire_control_lock=false
	infinite_ammo=false
	funnel_count=0
	if _detect_timer!=null: _detect_timer.stop()
	damaged.connect(_on_hit_feedback)
	_publish_telemetry()
	simulation_ready=true

func player_pedal_kind() -> int:
	return FlightPedal.Kind.GUSTAV_SINGLE

func start_player_pedal() -> void:
	if platform_enabled and map_has_atmosphere():
		empty_model=load(FlightPedal.model_path_of(player_pedal_kind(),FlightPedal.Vis.EMPTY))
		configure_pedal(player_pedal_kind(),true)
		# A controllable starting flight, not a hidden mission or enemy tuning.
		dynamics.linear_velocity=forward()*120.0
		_publish_telemetry()

func pedal_action() -> void:
	if not alive: return
	clear_simulation_input()
	deck_trigger=false
	deck_edge=false
	deck_launch=false
	if not platform_enabled:
		last_pedal_message="本局玩家踏板已关闭"
	elif not map_has_atmosphere():
		last_pedal_message="轨道环境：惯性漂移，不配大气飞行平台"
	elif has_pedal():
		release_pedal()
		last_pedal_message="已离板，保留速度；N呼叫"
	elif pedal_inbound():
		last_pedal_message="踏板已在途中，请减速接回"
	else:
		mount_pedal()
		last_pedal_message="踏板接近中，N不重复生成"
	notice.emit(last_pedal_message,2.0)

func on_pedal_broken(board: FlightPedal, by_break:=true) -> void:
	var inherited_velocity: Vector3=dynamics.linear_velocity
	if is_instance_valid(board):
		board.remove_rider(self)
		castoff_boards.append(board)
	weapon_pose.tuck=0.8
	pedal=null
	carried_by=null
	_stagger_timer=FlightPedal.STAGGER_TIME if by_break else 0.0
	_apply_profile_to_flight()
	dynamics.linear_velocity=inherited_velocity
	velocity=inherited_velocity
	_publish_telemetry()

func _complete_pedal_mount(board: FlightPedal) -> void:
	clear_simulation_input()
	super._complete_pedal_mount(board)
	thrust_left=thrust_seconds
	last_pedal_message="已接回踏板"

func _physics_process(delta: float) -> void:
	if not alive:
		if _crash_left>0.0: _tick_crash(delta)
		else: _tick_hide(delta)
		return
	if not simulation_ready: return
	input_adapter.cruise=false
	input_adapter.wheel_steps=0
	combat.mode=Combat.Mode.AUTO
	if has_pedal(): thrust_left=thrust_seconds
	if map_has_atmosphere():
		dynamics.environment_mode = Dynamics.EnvironmentMode.LIFT if has_pedal() else Dynamics.EnvironmentMode.BALLISTIC
	else:
		dynamics.environment_mode = Dynamics.EnvironmentMode.SPACE
	super._physics_process(delta)
	if map_has_atmosphere() and get_slide_collision_count()>0:
		for i in get_slide_collision_count():
			if get_slide_collision(i).get_normal().y>0.5:
				thrust_left=thrust_seconds
	_check_sea()

## 12-24: off the board only land stops the fall, and the sea has no collision. No map has land below CRASH_SEA_Y;
## what lies under it is sea bed. A board called at the prompt still catches the suit.
const RECALL_S:=4.5 # to read the prompt, press N and wait for the board (about 2 s, at most 5)
const PULL_OUT_M:=150.0
var _sea_warned:=false
func _check_sea() -> void:
	if has_pedal():
		_sea_warned=false
		return
	if not alive or not map_has_atmosphere() or not map_has_ground(): return
	var at:=global_position
	if at.y<=CRASH_SEA_Y:
		destroy(null,"坠海")
		return
	var fall: float=-dynamics.linear_velocity.y
	if _sea_warned or not platform_enabled or pedal_inbound() or fall<=0.0 or at.y>fall*RECALL_S+PULL_OUT_M: return
	var down:=PhysicsRayQueryParameters3D.create(at,Vector3(at.x,CRASH_SEA_Y,at.z),WORLD_LAYER)
	if not get_world_3d().direct_space_state.intersect_ray(down).is_empty(): return # land below
	_sea_warned=true
	last_pedal_message="即将坠海，按 N 呼叫踏板"
	notice.emit(last_pedal_message,3.0)

func _update_visuals(delta: float) -> void:
	# Existing per-suit base animation and shoulder constraint; no Xi decals,
	# cruise morph, nav-light suppression or duplicated forearm shield.
	boost_intensity=move_toward(boost_intensity,1.0 if fm.boosting else 0.0,delta*3.0)
	_tick_effects(delta)
	attitude.step(delta)

## The combo never enters the Classic saber CHARGE state, so the base would put the blade away on the next tick.
func _tick_saber_visual(delta: float) -> void:
	if slash_stage > 0:
		if _blade != null: _sync_blade_anchor()
		return
	super._tick_saber_visual(delta)

func _tick_beam(_delta: float) -> void:
	if carrying or slash_left>0.0 or has_pedal() or not weapon_pose.available or not is_instance_valid(projectile_container): return
	if not combat.authorize(muzzle_snapshot,command.tick_id): return
	var origin: Vector3=muzzle_snapshot.transform.origin
	var direction: Vector3=muzzle_snapshot.forward
	const Pulse=preload("res://scripts/simulation/xi_beam_bolt.gd")
	var result:=Pulse.flash(projectile_container,self,origin,direction,profile.rifle_damage*damage_mult*RIFLE_DAMAGE_MULT,(spread_deg()+Pulse.EXTRA_SPREAD_DEG)*0.95)
	last_beam={"tick":command.tick_id,"origin":origin,"point":result.point,"collider":result.collider,"charge":0.0,"mode":combat.mode,"kill":false}
	if result.collider!=null:
		last_hit_msec=Time.get_ticks_msec()
		last_hit_tick=command.tick_id
	combat.committed(muzzle_snapshot)
	weapon_pose.fire_recoil()
	beam_fired.emit()
	_sfx("xi_beam_rifle",-5.0,randf_range(0.84,0.90)) # Xi sound, lower and heavier for Gustav

func _tick_secondary_weapons(_delta: float) -> void:
	if has_pedal():
		deck_cd=maxf(0,deck_cd-_delta)
		deck_reload=maxf(0,deck_reload-_delta)
		if (command.primary_held if command.pilot_deck else deck_trigger) and deck_cd<=0:
			Projectile.beam(projectile_container,global_position+forward()*32-global_basis.y*10,forward(),self)
			deck_cd=0.4
		if (command.missile_single if command.pilot_deck else deck_launch) and deck_reload<=0 and deck_stock>0:
			Missile.spawn(projectile_container,global_position+forward()*32-global_basis.y*10,forward(),lock.target,self)
			deck_stock-=1
			deck_reload=1.5
		return
	if can_slash:
		_tick_saber_combo(_delta)
		if slash_left>0.0: return
	if command.shield_held: raise_shield()
	elif shield_up: shield_timer=0.0001
	if not has_pedal() and command.vulcan_held: fire_gun(true,null)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode==KEY_N: return # fixture owns the one action dispatch
	if event is InputEventKey and event.physical_keycode==KEY_F and has_pedal():
		if auto_pilot == null and event.pressed and not event.echo and not get_tree().paused and controls_enabled: deck_edge=true
		return
	super._input(event)

func _exit_tree() -> void:
	# World-level inbound/cast-off boards must not survive F7 with a dead owner.
	if is_instance_valid(_inbound_pedal): _inbound_pedal.queue_free()
	for board in castoff_boards:
		if is_instance_valid(board): board.queue_free()

func player_status() -> String:
	if has_pedal():
		return profile.display_name+" | 飞行平台在板 · N 离板 · F1 视角 · F7 重置 · F10 退出\n平台沿航向发射 | 左键 光束 %.1fs | F 导弹 ×%d %.1fs | Tab 切目标 | 按住2 自动拦截" % [deck_cd,deck_stock,deck_reload]
	var state: String="在板（持枪姿态待接入，武器受限）" if has_pedal() else ("接近中" if pedal_inbound() else "离板")
	return profile.display_name+" 驾驶切片 | F1 视角 · F7 重置 · F8 截图 · F10 退出\nWASD 平移 · E上/Q下 · Shift推力 · Ctrl制动 · 鼠标转向 · 中键自由观察\n%s · N 离板/呼叫/接回 · 右键瞄准 · 左键步枪 · R换弹 · 按住2 自动拦截 · 前侧键机炮 · 后侧键盾（姿态待验）\n%s | 速度 %.1f m/s | 垂直 %.1f m/s | 短推 %.1fs（暂定）\n%s %s" % ["3 光束军刀（三段连斩）" if can_slash else "B 切换装备展示",state,dynamics.linear_velocity.length(),dynamics.linear_velocity.y,thrust_left,"火箭筒展示（离板可见，不发射）" if carrying else last_pedal_message,model_note]

func show_prop(enabled: bool) -> void:
	if enabled and not is_instance_valid(prop):
		const Assets=preload("res://scripts/ai/gustav_test_ai.gd")
		var idx:=_model_skel.find_bone("hand_R")
		if idx<0: return
		var anchor:=BoneAttachment3D.new()
		anchor.bone_name="hand_R"
		_model_skel.add_child(anchor)
		prop=load(Assets.BAZOOKA_GLB).instantiate()
		anchor.add_child(prop)
		prop.transform=_model_skel.get_bone_global_rest(idx).affine_inverse()*Transform3D(Basis.IDENTITY,Assets.BAZOOKA_REST_R)
	carrying=enabled
	combat.cancel_requests()
	if is_instance_valid(prop): prop.visible=enabled
	for part in model_root.find_children("tripo_part_237","MeshInstance3D",true,false): part.visible=not enabled

# The generic fixed wing-tip markers float beyond this player's animated arms.
func _build_nav_lights() -> void:
	pass
