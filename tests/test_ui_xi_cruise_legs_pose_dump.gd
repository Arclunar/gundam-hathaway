extends SceneTree
## xi_cruise_legs：导出柯西巡航悬停时的实际骨骼姿态（含 install_cruise / 收腿外移层 / 脚尖修正），
## 供 Blender 复现渲染（work/art/xi_cruise_legs/xi_cruise_legs_render_ingame_pose.py）。
## 每根骨存 G = global_pose * global_rest⁻¹（骨架空间里相对 rest 的变换），另打印脚背 / 脚趾与小腿的夹角。
## Windowed. Run:
##   godot --path . --script res://tests/test_ui_xi_cruise_legs_pose_dump.gd -- --simulation --enemies --no-capture
const OUT := "res://work/art/xi_cruise_legs/xi_cruise_legs_ingame_pose_hover.json"

func _initialize() -> void:
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	for i in 90: await process_frame
	var player = current_scene.hud.player
	player.input_adapter.automatic_fire_control = false
	player.input_adapter.cruise = true
	for i in 600:
		if player.cruise_morph >= 0.999: break
		await process_frame
	for i in 90: await process_frame
	var sk: Skeleton3D = player._model_skel
	var dump := {}
	for i in sk.get_bone_count():
		var g: Transform3D = sk.get_bone_global_pose(i) * sk.get_bone_global_rest(i).affine_inverse()
		dump[sk.get_bone_name(i)] = [g.basis.x.x, g.basis.x.y, g.basis.x.z, g.basis.y.x, g.basis.y.y, g.basis.y.z,
			g.basis.z.x, g.basis.z.y, g.basis.z.z, g.origin.x, g.origin.y, g.origin.z]
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(dump))
	f.close()
	var P := func(n: String) -> Vector3: return sk.get_bone_global_pose(sk.find_bone(n)).origin
	for s in ["L", "R"]:
		var thigh: Vector3 = (P.call("Shin." + s) - P.call("Thigh." + s)).normalized()
		var shin: Vector3 = (P.call("Foot." + s) - P.call("Shin." + s)).normalized()
		var foot: Vector3 = (P.call("Toe." + s) - P.call("Foot." + s)).normalized()
		var toe: Vector3 = sk.get_bone_global_pose(sk.find_bone("Toe." + s)).basis.y.normalized()
		print("XI_LEGPOSE %s knee(thigh vs shin)=%.1f foot vs shin=%.1f toe axis vs shin=%.1f hip x=%.3f" % [s,
			rad_to_deg(thigh.angle_to(shin)), rad_to_deg(shin.angle_to(foot)), rad_to_deg(shin.angle_to(toe)), P.call("Thigh." + s).x])
	print("XI_LEGPOSE DONE bones=%d" % dump.size())
	quit(0)
