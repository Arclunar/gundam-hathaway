extends RefCounted
## 12-11 user "佩涅罗培需要完整测试": Penelope in the Simulation testbed, driven through the real input adapter.
## Run: xi_testbed.tscn -- --simulation --enemies --penelope --penelope-smoke
static var _pass := 0
static var _fail := 0

static func _check(ok: bool, what: String) -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("PEN_SMOKE ", "PASS " if ok else "FAIL ", what)

static func _frames(tree: SceneTree, n: int) -> void:
	for i in n: await tree.physics_frame

static func run(tb: Node) -> void:
	var tree: SceneTree = tb.get_tree()
	var p = tb.player
	var ia = p.input_adapter
	await _frames(tree, 90)
	_check(p.profile.id == SuitProfile.Id.PENELOPE, "player is Penelope")
	_check(p.model_root != null and p.model_anim != null and p.model_anim.ready, "Penelope model + animator ready")
	_check(preload("res://scripts/ui/xi_cinema_cockpit.gd").supports(p.profile.id), "F9 cinema cockpit / touch console supported")
	_check(p.weapon_pose.available, "rifle IK bound to the right-hand rifle (hand_R / muzzle_R)")
	print("PEN_SMOKE info: model_anim ready ", p.model_anim != null and p.model_anim.ready, " weapon_pose.available ", p.weapon_pose.available)
	# Freeze one enemy straight ahead so beams can hit it.
	var e = tb.enemy_nodes[0] if not tb.enemy_nodes.is_empty() else null
	_check(e != null, "enemies spawned (%d)" % tb.enemy_nodes.size())
	if e == null: return _done(tree)
	for x in tb.enemy_nodes:
		x.set_physics_process(false)
		x.invincible = false
	e.global_position = p.global_position - p.global_basis.z * 900.0
	await _frames(tree, 2)
	for x in tb.enemy_nodes: x.invincible = true # missiles must not use up the targets
	await _frames(tree, 60)
	# Missiles (F tap).
	var m0: int = p.missiles_launched
	ia.missile_salvo_edge = true
	await _frames(tree, 120)
	_check(p.missiles_launched > m0, "F salvo launches missiles (%d)" % (p.missiles_launched - m0))
	# Rifle (AUTO): hold LMB.
	p.combat.mode = p.combat.Mode.AUTO
	var beams0: int = Game.beam_shots
	ia.primary = true; ia.primary_edge = true
	await _frames(tree, 120)
	ia.primary = false; ia.primary_release = true
	var fwd: Vector3 = p.muzzle_snapshot.forward
	var to_e: Vector3 = (e.global_position - p.muzzle_snapshot.transform.origin).normalized()
	print("PEN_SMOKE info: muzzle ", p.global_transform.affine_inverse() * p.muzzle_snapshot.transform.origin, " beam vs enemy angle %.1f deg" % rad_to_deg(fwd.angle_to(to_e)))
	_check(rad_to_deg(fwd.angle_to(to_e)) < 10.0, "rifle beam points at the target ahead, not sideways")
	_check(Game.beam_shots > beams0, "rifle fires (%d beams, snapshot source: %s, rejection: %s)" % [Game.beam_shots - beams0, p.muzzle_snapshot.source, p.combat.last_rejection])
	await _frames(tree, 30)
	# Stream mode.
	p.combat.mode = p.combat.Mode.STREAM
	p.combat.reload_left = 0.0; p.combat.ammo = p.combat.capacity; p.combat.heat = 0.0; p.combat.overheated = false
	ia.primary = true
	await _frames(tree, 60)
	_check(is_instance_valid(p._stream_beam), "STREAM mode draws its continuous beam")
	ia.primary = false; ia.primary_release = true
	p.combat.mode = p.combat.Mode.AUTO
	await _frames(tree, 30)
	# Vulcan on the front side button.
	p.vulcan_heat = 0.0
	ia.side_held = true
	await _frames(tree, 30)
	var heat: float = p.vulcan_heat
	ia.side_held = false
	_check(heat > 0.0, "front side button fires the vulcan (heat %.2f)" % heat)
	# Mega particle cannons on the back side button (second enemy: the first one may be gone by now).
	if tb.enemy_nodes.size() > 1 and is_instance_valid(tb.enemy_nodes[1]): e = tb.enemy_nodes[1]
	for other in tb.enemy_nodes: # 12-18: the rifle test parked enemy 0 on this same spot (invincible) and ate the beam
		if other != e and is_instance_valid(other): other.global_position = p.global_position + p.global_basis.x * 3000.0
	e.global_position = p.global_position - p.global_basis.z * 900.0
	await _frames(tree, 30)
	e.invincible = false # only the mega cannon test target takes damage
	var hp0: float = e.hp + e.ifield_hp
	ia.shield_held = true
	await _frames(tree, 2)
	ia.shield_held = false
	await _frames(tree, 20)
	_check(p.mega_cd_left > 0.0 and p._mega_charge_left <= 0.0, "back side button fires the mega cannons at once, then cools down (%.1f s)" % p.mega_cd_left)
	var cd0: float = p.mega_cd_left
	ia.shield_held = true
	await _frames(tree, 2)
	ia.shield_held = false
	_check(p.mega_cd_left < cd0, "no second shot during cooldown")
	_check(not p.shield_up, "back side button does not raise the shield on Penelope")
	await _frames(tree, 100)
	print("PEN_SMOKE info: enemy hp %.0f -> %.0f (alive %s)" % [hp0, (e.hp + e.ifield_hp) if is_instance_valid(e) else 0.0, is_instance_valid(e) and e.alive])
	_check(not is_instance_valid(e) or not e.alive or e.hp + e.ifield_hp < hp0, "mega beams damage the enemy in front")
	if is_instance_valid(e): _check(hp0 > 0.0, "mega target was alive before the shot")
	# Saber (3).
	ia.saber_edge = true
	await _frames(tree, 6)
	_check(p.slash_left > 0.0, "saber combo starts")
	await _frames(tree, 120)
	# Cruise form (Z).
	ia.cruise = true
	await _frames(tree, 120)
	_check(p.cruise_morph > 0.9, "Z cruise form (morph %.2f)" % p.cruise_morph)
	_check(p.weapon_pose.head < 0 and p.salvo_pose == null, "no Xi head tracking or salvo pose")
	var drive = p.model_root.get_node_or_null("PenelopeDrive")
	_check(drive != null and drive.panels.size() == 10, "paired flight-unit emissive panels (%d)" % (drive.panels.size() if drive != null else -1))
	var rig: Skeleton3D = p._model_skel
	var rifle := rig.find_bone("Movie_tripo_part_11")
	_check(rifle >= 0 and rig.get_bone_pose(rifle).is_equal_approx(rig.get_bone_rest(rifle)), "cruise keeps the rigid rifle attached to the hand")
	ia.cruise = false
	await _frames(tree, 120)
	_check(p.cruise_morph < 0.1, "Z back to MS form (morph %.2f)" % p.cruise_morph)
	_done(tree)

static func _done(tree: SceneTree) -> void:
	print("PEN_SMOKE_RESULT %d PASS / %d FAIL" % [_pass, _fail])
	tree.quit(0 if _fail == 0 else 1)
