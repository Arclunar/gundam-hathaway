extends SceneTree
## xi_cruise_legs（用户 12-10）：巡航形态下不同加速度时双腿摆幅。进巡航、悬停取基准，再依次跑
## 前进 / 加力前进 / 刹车 / 横移 / 上升 / 偏航 / 俯仰，逐帧记录加速度（g）和腿部相对悬停基准的偏差：
## 每侧腿向（Thigh 头 → Toe 头）夹角、脚尖位移 / 腿长、各腿骨局部旋转差。结果打印 + 存
## work/art/xi_cruise_legs/xi_cruise_legs_ingame_swing_report.json（testbed 每帧抢回驾驶舱相机，截图拍不到机体，只出数字）。Windowed. Run:
##   godot --path . --script res://tests/test_ui_xi_cruise_legs_sim.gd -- --simulation --enemies --no-capture
const OUT := "res://work/art/xi_cruise_legs/"
const LEG := ["Thigh", "Shin", "Foot", "Toe"]

func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var bed = current_scene
	var player = bed.hud.player
	for e in bed.enemy_nodes: e.global_position += Vector3(0, 0, 20000) # keep enemies out of the way
	var ia = player.input_adapter
	ia.automatic_fire_control = false
	ia.mouse_flight = false
	ia.cruise = true
	for i in 600:
		if player.cruise_morph >= 0.999: break
		await process_frame
	await _frames(60)
	bed.hud.visible = false
	var skel: Skeleton3D = player._model_skel
	var idx := {}
	for s in ["L", "R"]:
		for b in LEG: idx[b + "." + s] = skel.find_bone(b + "." + s)
	var hips := skel.find_bone("Hips")
	var leg_len := (skel.get_bone_global_pose(idx["Toe.L"]).origin - skel.get_bone_global_pose(idx["Thigh.L"]).origin).length()
	# 腿形用 Hips 局部系描述，排除整机姿态 / 倾斜的影响
	var snap := func() -> Dictionary:
		var hb: Transform3D = skel.get_bone_global_pose(hips).affine_inverse()
		var d := {}
		for s in ["L", "R"]:
			var th: Vector3 = hb * skel.get_bone_global_pose(idx["Thigh." + s]).origin
			var toe: Vector3 = hb * skel.get_bone_global_pose(idx["Toe." + s]).origin
			d[s] = {"dir": (toe - th).normalized(), "toe": toe}
		for k in idx: d[k] = skel.get_bone_pose_rotation(idx[k])
		return d
	var ref: Dictionary = snap.call()
	for s in ["L", "R"]: # 悬停腿形：Hips 局部系里腿向的外张（X）和前后（Z）角
		var d: Vector3 = ref[s]["dir"]
		print("XI_CRUISE_LEGS hover leg %s dir=%s out=%.1f deg fwd=%.1f deg" % [s, d, rad_to_deg(asin(absf(d.x))), rad_to_deg(asin(d.z))])
	var scen := [["hover", []], ["forward", [KEY_W]], ["boost_forward", [KEY_W, KEY_SHIFT]], ["brake", [KEY_CTRL]],
		["strafe_left", [KEY_A]], ["strafe_right", [KEY_D]], ["climb", [KEY_E]], ["yaw_right", [KEY_RIGHT]], ["pitch_up", [KEY_UP]],
		["boost_strafe_right", [KEY_D, KEY_SHIFT]]]
	var report := {"leg_len_model": leg_len}
	for sc in scen:
		ia.held.clear()
		for k in sc[1]: ia.held[k] = true
		var r := {"g_max": 0.0, "g_mean": 0.0, "leg_dir_deg_max": 0.0, "toe_shift_rel_max": 0.0, "bone_deg_max": {}, "lr_dir_diff_deg_max": 0.0, "clips": {}}
		var n := 0
		for f in 75: # ~2.5 s at 30 fps
			await process_frame
			var g: float = player.fm.g_load
			r["g_max"] = maxf(r["g_max"], g)
			r["g_mean"] += g
			n += 1
			var cur: Dictionary = snap.call()
			for s in ["L", "R"]:
				r["leg_dir_deg_max"] = maxf(r["leg_dir_deg_max"], rad_to_deg(cur[s]["dir"].angle_to(ref[s]["dir"])))
				r["toe_shift_rel_max"] = maxf(r["toe_shift_rel_max"], (cur[s]["toe"] - ref[s]["toe"]).length() / leg_len)
			# 左右是否对称：右腿方向镜像 X 后与左腿比
			var mr: Vector3 = cur["R"]["dir"] * Vector3(-1, 1, 1)
			r["lr_dir_diff_deg_max"] = maxf(r["lr_dir_diff_deg_max"], rad_to_deg(cur["L"]["dir"].angle_to(mr)))
			for k in idx:
				var dd := rad_to_deg(cur[k].angle_to(ref[k]))
				r["bone_deg_max"][k] = snappedf(maxf(r["bone_deg_max"].get(k, 0.0), dd), 0.1)
			var clip: String = player.model_fsm.current_action() if player.model_fsm != null else ""
			r["clips"][clip] = r["clips"].get(clip, 0) + 1
		r["g_mean"] = r["g_mean"] / maxf(n, 1)
		for k in ["g_max", "g_mean", "leg_dir_deg_max", "toe_shift_rel_max", "lr_dir_diff_deg_max"]: r[k] = snappedf(r[k], 0.01)
		report[sc[0]] = r
		print("XI_CRUISE_LEGS %-18s g_max=%5.2f g_mean=%5.2f leg_dir=%5.1f deg toe_shift=%4.2f leg  L/R diff=%4.1f deg clips=%s" % [sc[0], r["g_max"], r["g_mean"], r["leg_dir_deg_max"], r["toe_shift_rel_max"], r["lr_dir_diff_deg_max"], r["clips"]])
		ia.held.clear()
		await _frames(45) # settle between runs
	var f := FileAccess.open(OUT + "xi_cruise_legs_ingame_swing_report.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("XI_CRUISE_LEGS cruise_morph=%.2f DONE" % player.cruise_morph)
	quit(0)
