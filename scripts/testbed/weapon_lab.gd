extends "res://scripts/testbed/xi_testbed.gd"
var board: StaticBody3D
func _ready() -> void:
	await super._ready()
	if not simulation_mode: return
	board = StaticBody3D.new()
	add_child(board)
	board.global_position = player.global_position+Vector3(0,12,-220)
	var face := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(40,40,1)
	face.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75,0.25,0.07)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	face.material_override = mat
	board.add_child(face)
	var shape := CollisionShape3D.new()
	var collision := BoxShape3D.new()
	collision.size = box.size
	shape.shape = collision
	board.add_child(shape)
	var label := Label3D.new()
	label.text = "FIXED TEST TARGET / NOT AI"
	label.position = Vector3(0,24,1)
	label.font_size = 100
	label.pixel_size = 0.04
	label.no_depth_test = false
	board.add_child(label)
	get_window().grab_focus()
	if "--weapon-smoke" in OS.get_cmdline_user_args(): await _weapon_smoke()

func _mouse(button: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = down
	# Keep the cursor where it is: a button at (0,0) makes Godot synthesize a huge motion event.
	e.position = get_viewport().get_mouse_position()
	e.global_position = e.position
	Input.parse_input_event(e)
	await _frames(1)

## Third-person ADS framing: hull must stay off the crosshair line in every aim direction.
func _ads_framing() -> void:
	Settings.first_person = false
	player.input_adapter.aim_mode = 1 # Independent: keep the body still so each shot isolates the camera
	var height: float = player.profile.target_height
	for case in [["forward", 0.0], ["right60", 60.0], ["back", 180.0]]:
		await _mouse(MOUSE_BUTTON_RIGHT,true)
		var move := InputEventMouseMotion.new()
		move.relative = Vector2(deg_to_rad(case[1]) / player.input_adapter.mouse_sensitivity, 0.0)
		move.screen_relative = move.relative
		Input.parse_input_event(move)
		await _frames(45)
		var origin: Vector3 = chase.global_position
		var ray: Vector3 = -chase.global_basis.z
		var to_body: Vector3 = player.global_position - origin
		var along := to_body.dot(ray)
		var miss := (to_body - ray * along).length()
		print("ADS_FRAMING ", case[0], " miss=", miss, " along=", along, " height=", height)
		_check(miss > 0.3 * height, "ADS %s: crosshair line clears the hull" % case[0])
		await _shot("weapon_ads_%s" % case[0])
		await _mouse(MOUSE_BUTTON_RIGHT,false)
		await _frames(30)
	player.input_adapter.aim_mode = 0

## Third-person ADS enter/exit: no single-frame camera jump and no body pose jump.
func _ads_continuity() -> void:
	Settings.first_person = false
	await _frames(40)
	for press in [true, false]:
		var cams: Array[Vector3] = [chase.global_position]
		var dirs: Array[Vector3] = [-chase.global_basis.z]
		var bodies: Array[Basis] = [player.global_basis]
		await _mouse(MOUSE_BUTTON_RIGHT,press)
		for i in 30:
			await _frames(1)
			cams.append(chase.global_position)
			dirs.append(-chase.global_basis.z)
			bodies.append(player.global_basis)
		var total := cams[0].distance_to(cams[-1])
		var max_step := 0.0
		var max_turn := 0.0
		var max_body := 0.0
		for i in range(1, cams.size()):
			max_step = maxf(max_step, cams[i].distance_to(cams[i-1]))
			max_turn = maxf(max_turn, dirs[i].angle_to(dirs[i-1]))
			max_body = maxf(max_body, bodies[i].get_rotation_quaternion().angle_to(bodies[i-1].get_rotation_quaternion()))
		var name := "enter" if press else "exit"
		print("ADS_CONTINUITY ",name," total=",total," max_step=",max_step," max_turn_deg=",rad_to_deg(max_turn)," max_body_deg=",rad_to_deg(max_body))
		_check(total < 0.5 or max_step <= 0.4*total,"ADS %s camera position moves smoothly (no single-frame jump)" % name)
		_check(max_turn < deg_to_rad(12.0),"ADS %s camera direction has no snap" % name)
		_check(max_body < deg_to_rad(1.0),"ADS %s leaves the body pose untouched" % name)
		await _frames(20)

func _weapon_smoke() -> void:
	await _frames(8)
	_check(player.weapon_pose.available,"visible rifle mesh and arm rig calibrated")
	var mag: int = player.combat.ammo
	await _mouse(MOUSE_BUTTON_LEFT,true)
	_check(player.combat.ammo == mag,"raising gate blocks immediate shot")
	await _mouse(MOUSE_BUTTON_LEFT,false)
	await _frames(32)
	_check(player.combat.ammo == mag-1 and player.combat.shots.size() == 1,"released tap fires exactly once after raising")
	_check(player.muzzle_snapshot.valid,"current final-pose muzzle is valid")
	await _mouse(MOUSE_BUTTON_RIGHT,true)
	var body_before: Basis = player.global_basis
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(90,-20)
	move.screen_relative = move.relative
	Input.parse_input_event(move)
	await _frames(10)
	_check(player.command.fps_aim and player.global_basis.is_equal_approx(body_before),"RMB mouse aims independently without turning body")
	_check(player.weapon_pose.chest >= 0 and player.weapon_pose.torso.length() > 0.02,"torso layer twists toward the aim (chest bone found)")
	await _shot("weapon_01_ads_dual_reticles")
	await _mouse(MOUSE_BUTTON_RIGHT,false)
	player.input_adapter.aim_delta = Vector2.ZERO
	await _frames(30)
	await _mouse(MOUSE_BUTTON_LEFT,true)
	await _frames(60) # rifle interval is 0.78 s
	await _mouse(MOUSE_BUTTON_LEFT,false)
	_check(player.combat.shots.size() >= 3,"held trigger repeats without lowering")
	_check(player.reload_rifle(),"semantic reload accepted")
	player.controls_enabled = false
	await _frames(ceili(player.combat.reload_seconds*60)+5)
	_check(player.combat.ammo == player.combat.capacity,"reload survives disabled main input like auxiliary focus")
	player.controls_enabled = true
	await _shot("weapon_02_exterior")
	await _ads_continuity()
	await _ads_framing()
	var output := FileAccess.open(out_dir.path_join("weapon_shots.json"),FileAccess.WRITE)
	output.store_string(JSON.stringify(player.combat.shots,"\t"))
	print("WEAPON_LAB_RESULT ",checks," PASS / ",failures," FAIL")
	get_tree().quit(0 if failures == 0 else 1)
