extends SceneTree
## 古斯塔夫火箭筒 + 左前臂腕部榴弹舱（用户 12-09）：按交付规格把 assets/models/gustav_weapons/*.glb 挂到古斯塔夫骨骼上，
## 验证挂点并截图到 work/art/gus_weapons/gus_weapons_ingame_<case>.png。
## 挂接规格（程序员照抄）：offset = skeleton.get_bone_global_rest(bone).affine_inverse() * Transform3D(Basis(), REST_ORIGIN)
## （REST_ORIGIN = 武器在模型静止姿态下的模型空间位置，朝向与模型一致）；BoneAttachment3D(bone) 下放武器，transform = offset。
## Windowed. Run:
##   godot --path . --script res://tests/test_ui_gus_weapons_sim.gd -- --simulation --enemies --no-capture
const BAZOOKA := "res://assets/models/gustav_weapons/gustav_bazooka.glb"
const POD := "res://assets/models/gustav_weapons/gustav_grenade_pod.glb"
const BAZOOKA_R := Vector3(0.269, 0.02, -0.025)   # 右手（hand_R）
const BAZOOKA_L := Vector3(-0.230, 0.035, 0.045)  # 左手（hand_L）：右手位置按左手握点平移
const POD_REST := Vector3(-0.222, 0.142, -0.009)  # 左前臂（LowerArm.L）
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_GUSWPN ", "PASS " if ok else "FAIL ", message)

func _bone(skel: Skeleton3D, names: Array) -> String:
	for n in names:
		if skel.find_bone(n) >= 0: return n
	return ""

func _attach(skel: Skeleton3D, bone: String, path: String, rest: Vector3) -> Node3D:
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	var w: Node3D = load(path).instantiate()
	ba.add_child(w)
	w.transform = skel.get_bone_global_rest(skel.find_bone(bone)).affine_inverse() * Transform3D(Basis(), rest)
	return w

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/gus_weapons/gus_weapons_ingame_%s.png" % tag))

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://work/art/gus_weapons"))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	for i in 90: await process_frame
	var bed = current_scene
	bed.hud.visible = false
	var ai = bed.enemy_nodes[0]
	bed.enemy_nodes[1].global_position = Vector3(-5000, 3000, 0)
	ai.global_transform = Transform3D(Basis.IDENTITY, Vector3(3000, 3000, 1000))
	ai.set_physics_process(false)
	bed.player.set_physics_process(false)
	var skels: Array = ai.find_children("*", "Skeleton3D", true, false)
	check(skels.size() > 0, "Gustav has a skeleton")
	if skels.is_empty():
		quit(1)
		return
	var skel: Skeleton3D = skels[0]
	var hand_r := _bone(skel, ["hand_R"])
	var hand_l := _bone(skel, ["hand_L"])
	var fore_l := _bone(skel, ["LowerArm.L", "LowerArm_L"])
	check(hand_r != "" and hand_l != "" and fore_l != "", "bones found: %s %s %s" % [hand_r, hand_l, fore_l])
	var rifle: Array = ai.find_children("tripo_part_237", "MeshInstance3D", true, false)
	check(rifle.size() == 1, "rifle mesh tripo_part_237 found")
	var hull: float = ai.hull_radius()
	var cam := Camera3D.new()
	cam.far = 20000.0
	bed.add_child(cam)
	cam.current = true
	var c: Vector3 = ai.global_position
	var fwd: Vector3 = ai.forward()
	var rt: Vector3 = ai.right()
	var views := {"front": c + fwd * hull * 8.0 + rt * hull * 3.0 + Vector3.UP * hull * 1.2,
		"left": c - rt * hull * 8.0 + fwd * hull * 3.5 + Vector3.UP * hull * 1.5}
	# 1 只带火箭筒：右手火箭筒（步枪藏起），左前臂榴弹舱
	rifle[0].visible = false
	var baz := _attach(skel, hand_r, BAZOOKA, BAZOOKA_R)
	var pod := _attach(skel, fore_l, POD, POD_REST)
	for k in views:
		cam.global_position = views[k]
		cam.look_at(c, Vector3.UP)
		cam.fov = 40.0
		await process_frame
		await _shot("bazooka_only_" + k)
	# 2 舱盖打开 + 火箭筒开火 + 榴弹发射焰
	var hatch: Node3D = pod.find_child("pod_hatch_pivot", true, false)
	check(hatch != null, "pod_hatch_pivot present")
	hatch.rotation.x = deg_to_rad(-90.0)
	var fx = load("res://scripts/world/fx.gd")
	var mz: Node3D = baz.find_child("muzzle", true, false)
	var gp: Node3D = baz.find_child("grip", true, false)
	check(mz != null and gp != null, "bazooka muzzle/grip nodes present")
	var dir: Vector3 = -baz.global_basis.z.normalized() # glb 前向 = -Z
	var rear: Vector3 = gp.global_position - dir * mz.global_position.distance_to(gp.global_position) * 0.75
	var l1: Node3D = pod.find_child("pod_launch_1", true, false)
	# 榴弹舱特写（舱盖已开）：从机体前下方看左前臂
	var pod_at: Vector3 = l1.global_position
	cam.global_position = pod_at + fwd * hull * 2.2 - rt * hull * 1.0 - Vector3.UP * hull * 0.4
	cam.look_at(pod_at, Vector3.UP)
	await process_frame
	await _shot("pod_open_close")
	# 开火特写：侧面看炮口与筒尾
	var side: Vector3 = dir.cross(Vector3.UP).normalized()
	var mid: Vector3 = (mz.global_position + rear) * 0.5
	cam.global_position = mid + side * hull * 9.0 + Vector3.UP * hull * 1.5
	cam.look_at(mid, Vector3.UP)
	fx.bazooka_fire(bed, mz.global_position, rear, dir, hull * 0.6)
	fx.launch_flash(bed, pod_at, 0.6)
	print("UI_GUSWPN fps=%.0f" % Engine.get_frames_per_second())
	await _shot("fire_side")
	await create_timer(0.4).timeout
	await _shot("fire_side_040")
	await create_timer(0.8).timeout
	await _shot("fire_side_120")
	# 3 都带：右手步枪 + 左手火箭筒；丢弃左手火箭筒
	baz.get_parent().queue_free()
	rifle[0].visible = true
	hatch.rotation.x = 0.0
	var baz_l := _attach(skel, hand_l, BAZOOKA, BAZOOKA_L)
	await process_frame
	await _shot("both_front")
	cam.global_position = views["left"]
	cam.look_at(c, Vector3.UP)
	await process_frame
	await _shot("both_left")
	fx.dropped_weapon(bed, baz_l, -rt * 8.0 + Vector3.UP * 3.0)
	check(baz_l.get_parent() == bed, "dropped weapon reparented to the world")
	await create_timer(0.8).timeout
	await _shot("both_dropped_080")
	await create_timer(3.6).timeout
	check(not is_instance_valid(baz_l), "dropped weapon freed")
	print("UI_GUSWPN RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
