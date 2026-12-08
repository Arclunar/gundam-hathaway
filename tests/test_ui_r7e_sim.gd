extends SceneTree
## R7-E: three-tube port decals on knees / elbows follow the bones. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7e_sim.gd -- --simulation --enemies [--calibrate]
## --calibrate prints the bone-local transforms for FX.PORT_DECALS from the salvo pose at full weight.
const OUT := "res://work/art/"
# launcher: [bone, fwd m, up m, out m, launch dir (fwd, up, out)] — r6_missile_salvo.md §2.2
const PORTS := {
	"msl_knee_L": ["Shin.L", 0.79, 1.32, -0.11, Vector3(0.98, -0.17, 0.0)],
	"msl_knee_R": ["Shin.R", 1.67, 1.44, 1.42, Vector3(0.98, -0.17, 0.0)],
	"msl_arm_L": ["LowerArm.L", 1.03, -0.65, 0.92, Vector3(0.79, -0.54, 0.29)],
	"msl_arm_R": ["LowerArm.R", 0.06, -2.02, 0.62, Vector3(0.79, -0.54, 0.29)], # unused: mirrored from msl_arm_L (see _port_world)
}
var FX
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7E ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _under_skeleton(n: Node) -> bool:
	while n != null:
		if n is Skeleton3D: return true
		n = n.get_parent()
	return false

func _shot(name: String, at: Vector3, from: Vector3, up: Vector3, fov := 30.0) -> void:
	var layers := current_scene.find_children("*", "CanvasLayer", true, false)
	for l in layers: l.visible = false
	# close-ups: hide launch flashes / smoke / embers / missiles (anything not under the suit's skeleton)
	var fx: Array = []
	if name != "r7e_salvo_front.png" and name.begins_with("r7e_salvo_"):
		for n in current_scene.find_children("*", "MeshInstance3D", true, false):
			if n.get_script() != null and str(n.get_script().resource_path).contains("ribbon"): fx.append(n)
		fx.append_array(get_nodes_in_group("missiles"))
		for t in ["GPUParticles3D", "Sprite3D", "OmniLight3D"]:
			for n in current_scene.find_children("*", t, true, false):
				if not _under_skeleton(n): fx.append(n)
		fx = fx.filter(func(n): return (n as Node3D).visible)
		for n in fx: (n as Node3D).visible = false
	var prev := root.get_viewport().get_camera_3d()
	var cam := Camera3D.new(); cam.fov = fov
	current_scene.add_child(cam)
	cam.global_position = from; cam.look_at(at, up); cam.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))
	if prev: prev.make_current()
	cam.queue_free()
	for l in layers: l.visible = true
	for n in fx:
		if is_instance_valid(n): (n as Node3D).visible = true

## Desired world transform of a port decal (unit scale, -Y into the armour). The bone origin comes from the
## decal's BoneAttachment3D: it sees the pose after MissileSalvoModifier, get_bone_global_pose() outside the
## modifier pass does not.
func _port_world(player, launcher: String, skel: Skeleton3D) -> Transform3D:
	if launcher == "msl_arm_R": # R7-I: fixed transform measured on the skinned mesh (not from §2.2 / mirroring)
		var w: Transform3D = (skel.get_node("PortDecal_msl_arm_R") as Node3D).global_transform * (FX.PORT_DECALS["msl_arm_R"][1] as Transform3D)
		return Transform3D(w.basis.orthonormalized(), w.origin)
	var p: Array = PORTS[launcher]
	var gb: Basis = player.global_basis.orthonormalized()
	var left_x := signf(player.rig_anchor("Thigh.L").x)
	var out_x := left_x if launcher.ends_with("_L") else -left_x
	var fwd := -gb.z; var up := gb.y; var out := gb.x * out_x
	var pos: Vector3 = (skel.get_node("PortDecal_" + launcher) as Node3D).global_position + fwd * p[1] + up * p[2] + out * p[3]
	var d: Vector3 = p[4]
	var y := (fwd * d.x + up * d.y + out * d.z).normalized()
	var x := (out - y * out.dot(y)).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), pos)

func _initialize() -> void:
	FX = load("res://scripts/world/fx.gd")
	var calibrate := "--calibrate" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var player = current_scene.hud.player
	root.get_node("Settings").first_person = false
	player.input_adapter.automatic_fire_control = false
	var skel: Skeleton3D = player._model_skel
	var decals: Array = FX.xi_port_decals(skel)
	for e in root.get_node("Game").live_hostiles_of(player): e.global_position += Vector3(0, 3000, 8000) # no enemy fire in the shots
	await _frames(30)
	var h: float = player.profile.target_height
	var c: Vector3 = player.global_position
	var gb: Basis = player.global_basis
	await _shot("r7e_rest_front.png", c, c - gb.z * h * 1.3 + gb.y * h * 0.1, gb.y)
	var kr: Vector3 = (_port_world(player, "msl_knee_L", skel).origin + _port_world(player, "msl_knee_R", skel).origin) * 0.5
	await _shot("r7e_rest_knees.png", kr, kr - gb.z * h * 0.45 + gb.y * h * 0.05, gb.y)
	player._start_salvo()
	await create_timer(0.62).timeout # full weight (0.22 - 0.90 s)
	paused = true
	await _frames(2)
	if "--bones" in OS.get_cmdline_user_args():
		var g: Basis = player.global_basis.orthonormalized()
		for b in ["LowerArm.L", "LowerArm.R"]:
			var bb: Basis = g.inverse() * (skel.get_node("PortDecal_msl_arm_" + b.right(1)) as Node3D).global_basis.orthonormalized()
			var o: Vector3 = player.global_transform.affine_inverse() * (skel.get_node("PortDecal_msl_arm_" + b.right(1)) as Node3D).global_position
			print("BONE %s x=%s y=%s z=%s origin=%s" % [b, bb.x.snapped(Vector3.ONE*0.01), bb.y.snapped(Vector3.ONE*0.01), bb.z.snapped(Vector3.ONE*0.01), o.snapped(Vector3.ONE*0.01)])
		for l in ["msl_arm_L", "msl_arm_R"]:
			var d: Decal = skel.get_node("PortDecal_" + l).get_child(0)
			print("DECAL %s at %s y=%s" % [l, (player.global_transform.affine_inverse() * d.global_position).snapped(Vector3.ONE*0.01), (g.inverse() * d.global_basis.orthonormalized().y).snapped(Vector3.ONE*0.01)])
		quit(0)
		return
	if "--search" in OS.get_cmdline_user_args(): # R7-E: try offsets around the body-plane mirror of the left elbow
		var g: Transform3D = player.global_transform.orthonormalized()
		var base := g.affine_inverse() * _port_world(player, "msl_arm_R", skel) # bone-space mirror of the left elbow
		var d: Decal = skel.get_node("PortDecal_msl_arm_R").get_child(0)
		var sx := signf(base.origin.x)
		var aim := g * base.origin
		for fo in [-0.7, -0.35, 0.0, 0.35, 0.7]:
			for ou in [-0.7, -0.35, 0.0, 0.35, 0.7]:
				var t := base
				t.origin += Vector3(sx * ou, 0, -fo)
				d.global_transform = g * t
				await _shot("r7e_search_f%+.2f_o%+.2f.png" % [fo, ou], aim, aim - gb.z * 9.0 + gb.y * 2.0, gb.y, 30.0)
		print("SEARCH done")
		quit(0)
		return
	if calibrate:
		for l in PORTS:
			var bw: Transform3D = (skel.get_node("PortDecal_" + l) as Node3D).global_transform
			var local: Transform3D = bw.affine_inverse() * _port_world(player, l, skel)
			var b := local.basis
			print("PORT_DECAL \"%s\": [\"%s\", Transform3D(Basis(Vector3(%s, %s, %s), Vector3(%s, %s, %s), Vector3(%s, %s, %s)), Vector3(%s, %s, %s))]," % [l, PORTS[l][0], b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, local.origin.x, local.origin.y, local.origin.z])
		quit(0)
		return
	check(decals.size() == 4, "4 port decals attached (%d)" % decals.size())
	for l in PORTS:
		var d: Decal = skel.get_node("PortDecal_" + l).get_child(0)
		var want := _port_world(player, l, skel)
		check(d.global_position.distance_to(want.origin) < 0.05, "%s decal on its launch point in the salvo pose (%.3f m)" % [l, d.global_position.distance_to(want.origin)])
	gb = player.global_basis
	c = player.global_position
	await _shot("r7e_salvo_front.png", c, c - gb.z * h * 1.3 + gb.y * h * 0.1, gb.y)
	await _shot("r7e_salvo_front_clean.png", c, c - gb.z * h * 1.3 + gb.y * h * 0.1, gb.y)
	await _shot("r7e_salvo_side_L.png", c, c + gb.x * h * 1.3 * signf(player.rig_anchor("Thigh.L").x) - gb.z * h * 0.4, gb.y)
	await _shot("r7e_salvo_side_R.png", c, c - gb.x * h * 1.3 * signf(player.rig_anchor("Thigh.L").x) - gb.z * h * 0.4, gb.y)
	for l in PORTS: # head-on along each launch direction, 4 m out
		var t := _port_world(player, l, skel)
		await _shot("r7e_salvo_%s.png" % l, t.origin, t.origin + t.basis.y * 4.0, gb.y, 40.0)
		if l.begins_with("msl_arm_"):
			await _shot("r7e_salvo_%s_far.png" % l, t.origin, t.origin + t.basis.y * 9.0, gb.y, 30.0)
			await _shot("r7e_salvo_%s_front.png" % l, t.origin, t.origin - gb.z * 9.0, gb.y, 30.0)
	print("UI_R7E RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
