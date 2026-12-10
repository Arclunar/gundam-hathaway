extends SceneTree
## 古斯塔夫过程动作层（scripts/ai/gustav_motion_layer.gd，用户 12-09）：悬停静止 + 移动扰动 / 头部跟踪 / 受击晃动 / 机动惯性。
## 冻结一架古斯塔夫（飞行物理停，动作层照跑），手动摆目标位置、手动推它加速、发一次受击信号，
## 量骨骼变化并截图到 work/art/gus_motion/gus_motion_ingame_<case>.png，逐帧序列到 work/art/gus_motion/frames/。
## Windowed. Run:
##   godot --path . --script res://tests/test_ui_gustav_motion_sim.gd -- --simulation --enemies --no-capture
const OUT := "res://work/art/gus_motion/"
var passed := 0
var failed := 0
var frame_n := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_GUSMOTION ", "PASS " if ok else "FAIL ", message)

func _grab(tag := "") -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if tag != "": img.save_png(ProjectSettings.globalize_path(OUT + "gus_motion_ingame_%s.png" % tag))
	img.resize(img.get_width() / 2, img.get_height() / 2)
	img.save_png(ProjectSettings.globalize_path(OUT + "frames/gus_motion_frame_%04d.png" % frame_n))
	frame_n += 1

func _deg(a: Quaternion, b: Quaternion) -> float:
	return rad_to_deg(a.angle_to(b))

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "frames"))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	for i in 90: await process_frame
	var bed = current_scene
	bed.hud.visible = false
	var player = bed.player
	var ai = bed.enemy_nodes[0]
	bed.enemy_nodes[1].global_position = Vector3(-5000, 3000, 0)
	ai.set_physics_process(false)
	player.set_physics_process(false)
	ai.global_transform = Transform3D(Basis.IDENTITY, Vector3(3000, 3000, 1000))
	player.global_position = ai.global_position + ai.forward() * 600.0
	ai._target = player
	var layer = ai.get_node_or_null("GustavMotionLayer") # GustavTestAI 自己挂（GUS-M1 接入）
	if layer == null: layer = load("res://scripts/ai/gustav_motion_layer.gd").attach(ai)
	for i in 3: await process_frame
	check(layer.skel != null, "layer found the skeleton")
	var skel: Skeleton3D = layer.skel
	var hips := skel.find_bone("Hips")
	var head := skel.find_bone("Head")
	var chest := skel.find_bone("Chest")
	var arm := skel.find_bone("UpperArm.L")
	var hull: float = ai.hull_radius()
	var cam := Camera3D.new()
	cam.far = 20000.0
	bed.add_child(cam)
	cam.current = true
	cam.fov = 40.0
	var follow := func() -> void:
		var c: Vector3 = ai.global_position
		cam.global_position = c + ai.right() * hull * 6.5 + ai.forward() * hull * 3.0 + Vector3.UP * hull * 0.8
		cam.look_at(c, Vector3.UP)
	# 1 悬停待机：浮沉 + 呼吸（半个周期两端比）
	var ys: Array[float] = []
	for f in 110: # ~3.6 s
		follow.call()
		ys.append(skel.get_bone_global_pose(hips).origin.y)
		await _grab("idle_a" if f == 25 else ("idle_b" if f == 75 else ""))
	check(ys.max() - ys.min() < 0.0005, "hover is still: hips range %.5f model units" % (ys.max() - ys.min()))
	# 2 头部跟踪：目标从正前方移到左侧 60°
	var head_front := skel.get_bone_global_pose(head).basis.get_rotation_quaternion()
	player.global_position = ai.global_position + (ai.forward() * 0.5 - ai.right() * 0.866) * 600.0
	for f in 60:
		follow.call()
		await _grab("look_left" if f == 59 else "")
	var head_left := skel.get_bone_global_pose(head).basis.get_rotation_quaternion()
	check(_deg(head_front, head_left) > 20.0, "head turned %.1f deg toward the target" % _deg(head_front, head_left))
	player.global_position = ai.global_position + ai.forward() * 600.0
	for f in 40:
		follow.call()
		await _grab()
	# 3 受击：从正前方打中
	var chest_before := skel.get_bone_global_pose(chest).basis.get_rotation_quaternion()
	ai.damaged.emit(5.0, player, 0)
	var peak := 0.0
	for f in 40:
		follow.call()
		peak = maxf(peak, _deg(chest_before, skel.get_bone_global_pose(chest).basis.get_rotation_quaternion()))
		await _grab("hit" if f == 5 else "")
	check(peak > 5.0, "chest kicked back %.1f deg on hit" % peak)
	check(_deg(chest_before, skel.get_bone_global_pose(chest).basis.get_rotation_quaternion()) < 4.0, "chest settles after the hit")
	# 4 惯性：向前猛加速 1 s 再急停
	var arm_rest := skel.get_bone_global_pose(arm).basis.get_rotation_quaternion()
	var hy: Array[float] = []
	var v := 0.0
	var arm_peak := 0.0
	for f in 70:
		var dt := 1.0 / 30.0
		v = v + (120.0 * dt if f < 30 else -200.0 * dt)
		v = maxf(v, 0.0)
		ai.global_position += ai.forward() * v * dt
		hy.append((ai.global_transform.affine_inverse() * skel.global_transform * skel.get_bone_global_pose(hips).origin).y)
		follow.call()
		arm_peak = maxf(arm_peak, _deg(arm_rest, skel.get_bone_global_pose(arm).basis.get_rotation_quaternion()))
		await _grab("dash" if f == 20 else ("brake" if f == 40 else ""))
	check(arm_peak > 4.0, "arm swings %.1f deg from acceleration" % arm_peak)
	check(hy.max() - hy.min() > 0.05, "moving adds a light disturbance (hips range %.3f m)" % (hy.max() - hy.min()))
	# 5 急转：1 s 内偏航 90°
	var chest_pre := skel.get_bone_global_pose(chest).basis.get_rotation_quaternion()
	var twist := 0.0
	for f in 45:
		if f < 30: ai.global_rotate(Vector3.UP, deg_to_rad(3.0))
		follow.call()
		twist = maxf(twist, _deg(chest_pre, skel.get_bone_global_pose(chest).basis.get_rotation_quaternion()))
		await _grab("turn" if f == 20 else "")
	check(twist > 3.0, "torso lags %.1f deg in a sharp turn" % twist)
	# 5b 后坐：步枪（beam_fired）与火箭筒（bazooka_shots 计数）
	for f in 30: await process_frame
	var fore_r := skel.find_bone("LowerArm.R")
	var fr0 := skel.get_bone_global_pose(fore_r).basis.get_rotation_quaternion()
	ai.beam_fired.emit()
	var rk := 0.0
	for f in 12:
		follow.call()
		rk = maxf(rk, _deg(fr0, skel.get_bone_global_pose(fore_r).basis.get_rotation_quaternion()))
		await _grab("recoil_rifle" if f == 2 else "")
	check(rk > 4.0, "rifle recoil kicks the right forearm %.1f deg" % rk)
	for f in 30: await process_frame
	fr0 = skel.get_bone_global_pose(fore_r).basis.get_rotation_quaternion()
	ai.set("bazooka_shots", int(ai.get("bazooka_shots")) + 1)
	var bk := 0.0
	for f in 12:
		follow.call()
		bk = maxf(bk, _deg(fr0, skel.get_bone_global_pose(fore_r).basis.get_rotation_quaternion()))
		await _grab("recoil_bazooka" if f == 2 else "")
	check(bk > rk * 1.5, "bazooka recoil %.1f deg is heavier than the rifle's %.1f" % [bk, rk])
	# 6 武器层占用手臂：手臂骨一个字节都不写
	ai.set("gus_arm_pose_busy", true) # GustavTestAI 上的属性（GUS-W1）
	for f in 20: await process_frame
	var wrote_before = layer._wrote_rot.get(arm)
	for f in 20: await process_frame
	check(layer._arm_w < 0.01 and layer._wrote_rot.get(arm) == wrote_before, "arm bones left to the weapon layer while busy (arm_w %.2f)" % layer._arm_w)
	ai.set("gus_arm_pose_busy", false)
	# 性能
	var per_call: float = float(layer.cost_usec) / maxf(1.0, float(layer.cost_calls))
	print("UI_GUSMOTION cost %.1f us per apply (%d applies)" % [per_call, layer.cost_calls])
	check(per_call < 300.0, "cost per apply %.1f us < 300 us" % per_call)
	# 7 击毁：停掉并还原
	layer.stop()
	var head_q := skel.get_bone_pose_rotation(head)
	for f in 30: await process_frame
	check(skel.get_bone_pose_rotation(head).is_equal_approx(head_q) and not layer.is_processing(), "layer stopped: no more motion after destruction")
	print("UI_GUSMOTION frames=%d" % frame_n)
	print("UI_GUSMOTION RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
