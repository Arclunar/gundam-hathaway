extends Control
## Shared perspective cockpit and detachable center console.
## Dimensions in local metres are adjustable estimates, not measured film geometry.
## Exterior remains the gameplay camera's view; this world renders cabin solids only.
const ATLAS_SIZE := Vector2i(1280, 720)
const ATLAS_PIXEL_SCALE := 3
const REFRESH_HZ := 30.0
const EYE_POSITION := Vector3.ZERO
const Surface := preload("res://scripts/ui/xi_cinema_surface.gd")
var view: SubViewport
var surface_view: SubViewport
var surface: Control
var eye: Camera3D
var cabin: Node3D
var composite: TextureRect
var stick: Node3D
var throttle_lever: Node3D
var panels: Dictionary = {}
var _redraw_left := 0.0
var screen_updates := 0
var touch_console

static func supports(id: int) -> bool:
	return id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL] or (id == SuitProfile.Id.PENELOPE and "--penelope" in OS.get_cmdline_user_args()) or (id == SuitProfile.Id.GUSTAV00 and "--player-gustav" in OS.get_cmdline_user_args())

static func relative_eye(body_basis: Basis, world_eye: Basis) -> Basis:
	return (body_basis.inverse() * world_eye).orthonormalized()

static func atlas_layout() -> Dictionary:
	return {"center": Rect2(430, 180, 420, 400),
		"left": Rect2(40, 220, 300, 300), "right": Rect2(940, 220, 300, 300)}

func sync(hud: Control, enabled: bool, delta: float) -> void:
	enabled = enabled and is_instance_valid(hud.camera) and is_instance_valid(hud.player)
	visible = enabled
	if not enabled:
		if is_instance_valid(view): view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if is_instance_valid(surface_view): surface_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_redraw_left = 0.0
		return
	if not is_instance_valid(view): _build()
	if not is_instance_valid(touch_console):
		touch_console = preload("res://scripts/ui/xi_touch_console.gd").new()
		add_child(touch_console)
		touch_console.setup(self, hud)
	var resolution := Vector2i(hud.size).max(Vector2i.ONE)
	view.size = resolution
	composite.size = hud.size
	# Cabin stays at identity. Only the pilot's eye rotates inside it.
	eye.basis = relative_eye(hud.player.global_basis, hud.camera.global_basis)
	eye.fov = hud.camera.fov
	eye.keep_aspect = hud.camera.keep_aspect
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# G1: Simulation hides the in-cabin screens by default (F11 toggles); F9 dual screen always hides them.
	var adapter = hud.player.get("input_adapter")
	composite.visible = (adapter == null or adapter.cockpit_console_visible) and not touch_console.active
	if not composite.visible: view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Actual applied control/throttle, including flight assistance. Never write back.
	stick.rotation = Vector3(hud.player.control_input.x * 0.24, 0, -hud.player.control_input.z * 0.24)
	throttle_lever.rotation.x = lerpf(0.4, -0.4, clampf(hud.player.fm.throttle, 0, 1))
	# UPDATE_ONCE disables itself after rendering. Do not cancel a pending atlas
	# render on intervening process ticks (physics and rendering need not align).
	# PERF 12-10：仪表图集（3840x2160，约 1700 次绘制调用）只有舱内屏（composite）和 F9 触屏会显示；
	# 两者都不显示时不重画（实测战斗 24 → 45 fps）。再显示时下一帧立即重画。
	# F9 draws radar natively. Only its other pages sample the center atlas.
	if not composite.visible and (not touch_console.active or Settings.effective_dash_screen() == 0):
		_redraw_left = 0.0
		return
	# F9 consumes center only. Returning to the visible F11 cabin must redraw
	# all three regions immediately, even inside the regular 30 Hz interval.
	var sides_consumed := composite.visible
	if surface.draw_sides != sides_consumed:
		surface.draw_sides = sides_consumed
		_redraw_left = 0.0
	_redraw_left -= maxf(delta, 0.0)
	if _redraw_left > 0: return
	_redraw_left = 1.0 / REFRESH_HZ
	if hud.get("perf_off") != null and hud.perf_off.has("xi_atlas"): return # PERF 12-10 分拆开关
	for key in ["player", "lock", "camera", "cockpit_basis", "cockpit_readout"]:
		surface.set(key, hud.get(key))
	surface.queue_redraw()
	surface_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	screen_updates += 1

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	view = SubViewport.new()
	view.name = "XiCabinViewport"
	view.transparent_bg = true
	view.own_world_3d = true
	view.gui_disable_input = true
	view.msaa_3d = Viewport.MSAA_2X
	add_child(view)
	surface_view = SubViewport.new()
	surface_view.name = "XiInstrumentAtlas"
	surface_view.size = ATLAS_SIZE * ATLAS_PIXEL_SCALE
	surface_view.transparent_bg = true
	surface_view.disable_3d = true
	surface_view.gui_disable_input = true
	add_child(surface_view)
	surface = Surface.new()
	surface.size = Vector2(ATLAS_SIZE)
	surface.scale = Vector2.ONE * ATLAS_PIXEL_SCALE
	surface.modules = atlas_layout()
	surface_view.add_child(surface)
	eye = Camera3D.new()
	eye.name = "PilotEye"
	eye.projection = Camera3D.PROJECTION_PERSPECTIVE
	eye.position = EYE_POSITION
	eye.near = 0.025
	eye.far = 12.0
	eye.current = true
	view.add_child(eye)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.38, 0.40, 0.57)
	env.environment.ambient_light_energy = 0.7
	view.add_child(env)
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-35, -25, 0)
	key_light.light_color = Color(0.69, 0.70, 0.90)
	key_light.light_energy = 0.9
	view.add_child(key_light)
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, -0.25, -0.75)
	fill.light_color = Color(0.48, 0.40, 0.85)
	fill.light_energy = 0.5
	fill.omni_range = 2.8
	view.add_child(fill)
	cabin = Node3D.new()
	cabin.name = "BodyFixedCabin"
	view.add_child(cabin)
	_build_solids()
	composite = TextureRect.new()
	composite.name = "XiCabinComposite"
	composite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	composite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	composite.texture = view.get_texture()
	add_child(composite)

func _material(color: Color, metallic := 0.12) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.78
	material.metallic = metallic
	return material

func _box(parent: Node3D, title: String, at: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	item.material_override = material
	item.position = at
	parent.add_child(item)
	return item

func _beam(parent: Node3D, title: String, a: Vector3, b: Vector3, width: float, material: Material) -> void:
	var item := _box(parent, title, (a+b)*0.5, Vector3(width, width, a.distance_to(b)), material)
	item.look_at_from_position((a+b)*0.5, b, Vector3.RIGHT if absf((b-a).normalized().y)>0.99 else Vector3.UP)

func _build_solids() -> void:
	var shell := _material(Color(0.085, 0.10, 0.115))
	var edge := _material(Color(0.19, 0.21, 0.24), 0.3)
	var upholstery := _material(Color(0.13, 0.14, 0.18), 0)
	var recess := _material(Color(0.025, 0.03, 0.045), 0)
	_box(cabin, "Floor", Vector3(0, -1.24, -0.22), Vector3(1.75, 0.14, 2.55), shell)
	_box(cabin, "RearBulkhead", Vector3(0, -0.30, 0.84), Vector3(1.8, 2.05, 0.12), shell)
	_box(cabin, "SeatBackFrame", Vector3(0, -0.48, 0.34), Vector3(0.63, 1.23, 0.14), edge)
	_box(cabin, "SeatBackCushion", Vector3(0, -0.48, 0.23), Vector3(0.49, 0.92, 0.12), upholstery)
	_box(cabin, "SeatHeadrest", Vector3(0, 0.10, 0.30), Vector3(0.37, 0.28, 0.18), upholstery)
	_box(cabin, "SeatPan", Vector3(0, -0.86, -0.05), Vector3(0.57, 0.15, 0.64), upholstery)
	for side: float in [-1, 1]:
		_box(cabin, "SeatRail", Vector3(side*0.29, -1.05, 0.10), Vector3(0.065, 0.26, 1.0), edge)
		_box(cabin, "Armrest", Vector3(side*0.37, -0.57, -0.03), Vector3(0.16, 0.12, 0.64), upholstery)
		_box(cabin, "SideConsole", Vector3(side*0.63, -0.85, -0.43), Vector3(0.34, 0.48, 1.43), shell)
		_box(cabin, "SideConsoleInset", Vector3(side*0.63, -0.59, -0.51), Vector3(0.28, 0.04, 0.72), recess)
		# Side and overhead supports live outside the forward sight corridor.
		_beam(cabin, "RearUpright", Vector3(side*0.79, -1.13, 0.64), Vector3(side*0.79, 0.65, 0.64), 0.09, edge)
		_beam(cabin, "OverheadRail", Vector3(side*0.79, 0.65, 0.64), Vector3(side*1.07, 0.80, -1.12), 0.065, edge)
		_beam(cabin, "ForwardConsoleBrace", Vector3(side*0.74, -1.17, -0.90), Vector3(side*0.92, -0.34, -1.39), 0.08, edge)
		# Underfoot pedals are geometric fittings, not a new flight input path.
		var pedal := _box(cabin, "Pedal", Vector3(side*0.20, -1.10, -0.73), Vector3(0.18, 0.055, 0.30), edge)
		pedal.rotation.x = 0.3
		for n in 4:
			_box(cabin, "ConsoleKey", Vector3(side*(0.57 + (n%2)*0.11), -0.558, -0.75+(n/2)*0.11), Vector3(0.055, 0.016, 0.065), edge)
	_beam(cabin, "OverheadCrossmember", Vector3(-0.79, 0.65, 0.64), Vector3(0.79, 0.65, 0.64), 0.085, edge)
	_beam(cabin, "InstrumentCrossmember", Vector3(-0.88, -0.80, -1.15), Vector3(0.88, -0.80, -1.15), 0.07, edge)
	_panel("center", Vector3(0, -0.43, -1.18), Vector2(0.62, 0.49), 0, shell, edge, recess)
	_panel("left", Vector3(-0.58, -0.43, -1.02), Vector2(0.35, 0.35), 22, shell, edge, recess)
	_panel("right", Vector3(0.58, -0.43, -1.02), Vector2(0.35, 0.35), -22, shell, edge, recess)
	stick = Node3D.new()
	stick.name = "AppliedControlStick"
	stick.position = Vector3(0.39, -0.57, -0.33)
	cabin.add_child(stick)
	_box(stick, "StickShaft", Vector3(0, 0.08, 0), Vector3(0.028, 0.19, 0.035), edge)
	_box(stick, "StickGrip", Vector3(0, 0.20, -0.015), Vector3(0.06, 0.13, 0.075), recess)
	_box(stick, "Trigger", Vector3(0, 0.23, -0.057), Vector3(0.035, 0.025, 0.018), edge)
	throttle_lever = Node3D.new()
	throttle_lever.name = "AppliedThrottleLever"
	throttle_lever.position = Vector3(-0.39, -0.57, -0.33)
	cabin.add_child(throttle_lever)
	_box(throttle_lever, "ThrottleStem", Vector3(0, 0.07, 0), Vector3(0.03, 0.14, 0.035), edge)
	_box(throttle_lever, "ThrottleGrip", Vector3(0, 0.15, 0), Vector3(0.11, 0.07, 0.08), recess)

func _panel(key: String, at: Vector3, dimensions: Vector2, yaw: float, shell: Material, edge: Material, recess: Material) -> void:
	var panel := Node3D.new()
	panel.name = "Panel_" + key
	panel.position = at
	panel.rotation_degrees.y = yaw
	cabin.add_child(panel)
	panels[key] = panel
	_box(panel, "Housing", Vector3(0, 0, -0.04), Vector3(dimensions.x+0.045, dimensions.y+0.045, 0.11), shell)
	_box(panel, "GlassRecess", Vector3(0, 0, 0.017), Vector3(dimensions.x+0.012, dimensions.y+0.012, 0.018), recess)
	for side: float in [-1, 1]:
		_box(panel, "VerticalBezel", Vector3(side*(dimensions.x*0.5+0.013), 0, 0.025), Vector3(0.019, dimensions.y+0.035, 0.025), edge)
		_box(panel, "HorizontalBezel", Vector3(0, side*(dimensions.y*0.5+0.013), 0.025), Vector3(dimensions.x+0.035, 0.019, 0.025), edge)
		_box(panel, "Mount", Vector3(side*dimensions.x*0.3, -dimensions.y*0.5-0.06, -0.04), Vector3(0.035, 0.14, 0.075), edge)
	var screen := MeshInstance3D.new()
	screen.name = "LiveDisplay"
	var quad := QuadMesh.new()
	quad.size = dimensions
	screen.mesh = quad
	screen.position.z = 0.029
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/cockpit_display.gdshader")
	material.set_shader_parameter("display_tex", surface_view.get_texture())
	var rect: Rect2 = atlas_layout()[key]
	material.set_shader_parameter("region", Vector4(rect.position.x/ATLAS_SIZE.x, rect.position.y/ATLAS_SIZE.y, rect.size.x/ATLAS_SIZE.x, rect.size.y/ATLAS_SIZE.y))
	screen.material_override = material
	panel.add_child(screen)
