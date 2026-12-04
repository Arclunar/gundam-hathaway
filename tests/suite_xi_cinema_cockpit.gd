extends RefCounted
const Cabin := preload("res://scripts/ui/xi_cinema_cockpit.gd")

static func run(t: T, host: Node) -> void:
	t.suite("XiCinema / body-fixed perspective and isolated integration")
	for id in SuitProfile.Id.values():
		t.eq(Cabin.supports(id), id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL], "only Xi variants: %d" % id)
	var old_phase: int = Game.phase
	var old_fpv: bool = Settings.first_person
	Game.phase = Game.Phase.FIGHT
	Settings.first_person = true
	var world := Node3D.new()
	host.add_child(world)
	var placeholder_was := FlightBody.use_placeholder
	FlightBody.use_placeholder = true
	var p := PlayerController.new()
	p.profile = SuitProfile.xi()
	world.add_child(p)
	FlightBody.use_placeholder = placeholder_was
	p.set_process(false)
	p.set_physics_process(false)
	var camera := ChaseCamera.new()
	world.add_child(camera)
	camera.set_physics_process(false)
	camera.target = p
	camera.first_person = true
	p.camera = camera
	var lock := LockOnSystem.new()
	lock.unit = p
	world.add_child(lock)
	var layer := CanvasLayer.new()
	world.add_child(layer)
	var hud := FlightHUD.new()
	hud.player = p
	hud.camera = camera
	hud.lock = lock
	layer.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud.size = Vector2(1600, 900)
	hud.set_process(false)
	var legacy = hud._cockpit_3d
	legacy.set_process(false)
	legacy._process(0.1)
	var cabin = legacy.xi_cinema
	t.ok(legacy.visible and cabin.visible, "Xi cabin selected by actual HUD dispatcher")
	t.ok(not legacy.texture_rect.visible and not legacy.panorama.no_graduations, "legacy solid layer bypassed")
	t.eq(legacy.view.render_target_update_mode, SubViewport.UPDATE_DISABLED, "legacy 3D world idle")
	t.eq(legacy.surface_view.render_target_update_mode, SubViewport.UPDATE_DISABLED, "legacy atlas idle")
	t.eq(cabin.eye.projection, Camera3D.PROJECTION_PERSPECTIVE, "real perspective projection")
	t.ok(cabin.view.own_world_3d, "exterior is not duplicated into cabin world")
	t.eq(cabin.panels.size(), 3, "three independently mounted screens")
	t.ok(cabin.eye.near < 0.04, "near plane supports close cabin geometry")
	var transforms: Dictionary = {}
	for key in cabin.panels: transforms[key] = cabin.panels[key].transform
	for viewport_size in [Vector2(1600,900), Vector2(1600,1000), Vector2(1280,720)]:
		hud.size = viewport_size
		for fov in [58.0, 84.0, 100.0]:
			camera.fov = fov
			for aspect in [Camera3D.KEEP_HEIGHT, Camera3D.KEEP_WIDTH]:
				camera.keep_aspect = aspect
				for yaw in [0.0, -90.0, 90.0, 180.0]:
					p.basis = Basis.from_euler(Vector3(0.3, 0.5, 0.8))
					camera.basis = p.basis * Basis(Vector3.UP, deg_to_rad(yaw))
					legacy._process(1.0/60)
					t.eq(cabin.view.size, Vector2i(viewport_size), "resize matches gameplay view")
					t.near(cabin.eye.fov, camera.fov, 0.001, "FOV synchronizes")
					t.eq(cabin.eye.keep_aspect, aspect, "aspect policy synchronizes")
					t.ok(cabin.eye.basis.is_equal_approx(Cabin.relative_eye(p.global_basis,camera.global_basis)), "head relative to body")
					t.ok(cabin.cabin.transform.is_equal_approx(Transform3D.IDENTITY), "head cannot rotate cabin")
					t.ok(legacy.panorama.body.basis.is_equal_approx(p.global_basis), "panorama seams stay in body space")
					for key in transforms:
						t.ok(cabin.panels[key].transform.is_equal_approx(transforms[key]), "panel fixed: "+key)
	# Looking away moves the actual perspective-projected instrument out of view.
	p.basis = Basis.IDENTITY
	camera.basis = Basis.IDENTITY
	legacy._process(0.1)
	var front: Vector3 = cabin.panels.center.position
	t.ok(not cabin.eye.is_position_behind(front), "panel ahead in neutral view")
	var point: Vector2 = cabin.eye.unproject_position(front)
	t.ok(Rect2(Vector2.ZERO, hud.size).has_point(point), "panel inside neutral frustum")
	camera.basis = Basis(Vector3.UP, PI)
	legacy._process(0.1)
	t.ok(cabin.eye.is_position_behind(front), "panel naturally behind rearward eye")
	t.suite("XiCinema / read-only telemetry, input and render lifecycle")
	p.fm.throttle = 0.84
	p.control_input = Vector3(0.4, -0.2, 0.6)
	p.global_position.y = 842
	var applied_input: Vector3 = p.control_input
	legacy._process(0.1)
	t.ok(cabin.surface.player == p and cabin.surface.lock == lock, "reuse authoritative player/lock data")
	t.near(cabin.surface.player.fm.throttle, 0.84, 0.001, "real throttle reaches screen")
	t.near(cabin.surface.player.global_position.y, 842, 0.001, "real altitude reaches screen")
	t.near(cabin.stick.rotation.x, 0.096, 0.001, "stick shows applied pitch")
	t.near(cabin.stick.rotation.z, -0.144, 0.001, "stick shows applied roll")
	t.eq(p.control_input, applied_input, "cabin never writes controls")
	var updates: int = cabin.screen_updates
	legacy._process(0.1)
	legacy._process(0.001)
	t.eq(cabin.surface_view.render_target_update_mode, SubViewport.UPDATE_ONCE, "intervening tick cannot cancel a pending atlas render")
	updates = cabin.screen_updates
	for i in 120: legacy._process(1.0/120)
	t.ok(cabin.screen_updates-updates in range(24,32), "atlas update capped around 30Hz while eye updates each frame")
	var cursor := p.aim_cursor
	var direction := p.aim_forward()
	camera.set_head_look_active(true)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(130,-60)
	motion.position = Vector2(123, 234)
	camera._input(motion)
	p._input(motion)
	p._read_aim_input()
	t.eq(p.aim_cursor, cursor, "head mouse motion does not move aim cursor")
	t.ok(p.aim_forward().is_equal_approx(direction), "head look does not retarget weapon")
	t.eq(p.control_input, applied_input, "head look does not steer")
	camera._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	t.ok(not camera.head_look_active, "focus loss releases head capture")
	camera._step_head_look(2.0)
	t.ok(camera.head_look.is_zero_approx(), "released head returns to neutral")
	var viewport_id: int = cabin.view.get_instance_id()
	for id in [SuitProfile.Id.PENELOPE, SuitProfile.Id.XI_FINAL, SuitProfile.Id.GP03D, SuitProfile.Id.XI]:
		p.profile = SuitProfile.by_id(id)
		legacy._process(0.1)
		t.eq(cabin.visible, Cabin.supports(id), "variant switch chooses exact path")
		t.eq(cabin.view.get_instance_id(), viewport_id, "no viewport accumulation on switch")
		if not Cabin.supports(id):
			t.eq(cabin.view.render_target_update_mode, SubViewport.UPDATE_DISABLED, "hidden cabin idle")
	Settings.first_person = false
	legacy._process(0.1)
	t.ok(not cabin.visible and not legacy.visible, "third person has no new cabin")
	Settings.first_person = true
	for phase in [Game.Phase.WIN, Game.Phase.LOSE, Game.Phase.MENU]:
		Game.phase = phase
		legacy._process(0.1)
		t.ok(not cabin.visible, "no cabin on menu/settlement")
		t.eq(cabin.surface_view.render_target_update_mode, SubViewport.UPDATE_DISABLED, "hidden screen atlas idle")
	Game.phase = old_phase
	Settings.first_person = old_fpv
	world.queue_free()
	await host.get_tree().process_frame
