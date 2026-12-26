extends Node
## 12-25 user: VR version of the immersive mode (Pico 4 Ultra through PICO Connect / SteamVR), launched with --vr and
## Godot's own --xr-mode on; without --vr nothing here is loaded. Keyboard and mouse fly as before,
## the two controllers too (vr_hands.gd).
## The headset has its own viewport. The root viewport keeps the 2D game (menu, HUD, captions, pause page) on a
## transparent background and no longer draws 3D; its picture is hung in front of the pilot (vr_hud.gdshader).
## 12-25 user: only the all-round picture and the film's triple screen (vr_console.gd), no seat or other cabin parts.
## The pilot's place is fixed to the hull and the head moves freely in it. Home = recentre.
## --vr-preview: the same picture through an ordinary camera, no headset (checks and screenshots).
const Cinema := preload("res://scripts/ui/cinema_route.gd")
const RENDER_SCALE := 0.8 # of the size SteamVR asks for (3172 x 3172 per eye: 13 ms of a 13.9 ms frame on a 5060 Ti); --vr-scale 1.0
const Console := preload("res://scripts/vr/vr_console.gd")
const Hands := preload("res://scripts/vr/vr_hands.gd")
const Marks := preload("res://scripts/vr/vr_marks.gd")
const NEAR := 0.05
const INSIDE := 1 << 24 # render layer of all screens and hands in the cabin: only the eye sees it, not the lens on the target
const SCREEN_M := 3.5 # radius of the panoramic screen
const CONSOLE_AT := Vector3(0.0, -0.56, -0.74) # from the eye: in front, low (12-25 user: lower, it hid the view)
const CONSOLE_TILT := -38.0 # degrees, facing up to the eye
const GRADUATION_ALPHA := 0.35
## Readout blocks of the HUD: direction from the eye (degrees right, up) and room around the block's own rect (px: left, top, right, bottom);
## with the rifle's mode strip under the weapons.
const SIDE_BLOCKS := {"speed": [Vector2(-30, -1), [16, 14, 44, 14]], "health": [Vector2(-30, -15), [16, 24, 16, 10]],
	"alt": [Vector2(30, -1), [44, 14, 16, 14]], "weapons": [Vector2(32, -15.5), [62, 10, 16, 60]], "contacts": [Vector2(33, 29), [18, 0, 12, 0]]}
const CARDS := Rect2(1264, 91, 336, 410) # the message cards in the HUD's 1600 x 900, room for six
const CARDS_AT := Vector2(33, 18.5)
const CARDS_DEG := 0.06
const BLOCK_M := 1.8 # distance
const BLOCK_DEG := 0.07 # per HUD pixel: small text about 1 degree high
const MENU_HALF_TAN := 0.42 # menus and the pause page: smaller than the HUD, readable without turning the head
var tb
var view: SubViewport
var origin: Node3D
var eye: Camera3D
var preview := false
var console: Console
var hands: Hands
var fighting := false # in the cockpit with the controls live; otherwise a menu, a page or the loading screen
var _half_tan := Vector2.ONE
var console_host: SubViewport
var _panel: MeshInstance3D
var _panel_mat: ShaderMaterial
var marks: Control # enemy markers all round
var _marks_mat: ShaderMaterial
var _marks_panel: MeshInstance3D
var _cards_view: SubViewport
var _cards: Control
var _cards_panel: MeshInstance3D
var _blocks: Dictionary = {} # name -> MeshInstance3D
var _sphere: Node3D # world-oriented: the film graduations
var _dark: Environment
var _poses: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D.IDENTITY] # hull before / now, aim before / now
var _posed := false
var _glows := {} # texture -> material
var _armed = null # suit already put in intercept mode
var _settle := 0
var _log_s := 0.0
var _log_n := 0

## The rig, or null (with the reason in the log) when no headset session could be opened: the flat game goes on.
static func start(testbed: Node) -> Node:
	var args := OS.get_cmdline_user_args()
	var flat := "--vr-preview" in args
	var xr: XRInterface = null if flat else XRServer.find_interface("OpenXR")
	if not flat and (xr == null or not (xr.is_initialized() or xr.initialize())):
		push_error("VR: OpenXR did not start. Is PICO Connect streaming and SteamVR running?")
		OS.alert("没有连上头显，改用普通画面。\n请先在头显里打开 PICO Connect 并进入 SteamVR，再重新启动。", "VR")
		return null
	var rig = load("res://scripts/vr/vr_rig.gd").new()
	rig.tb = testbed
	rig.preview = flat
	testbed.add_child(rig)
	return rig

func _ready() -> void:
	name = "VrRig"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000 # after the game placed its camera and drew its cockpit
	process_physics_priority = 1000
	Settings.first_person = true
	Settings.reduce_motion = true # no camera shake, constant field of view
	var root := get_tree().root
	root.disable_3d = true
	root.transparent_bg = true
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED) # the headset paces the frames
	Engine.max_fps = 0
	# Suits and shots move on 60 Hz ticks, the eye between them: at speed the own shield and beams jumped by metres.
	# The engine draws them between the ticks too; everything else (city, effects placed every frame) stays out of it.
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Every viewport switches it on again for what is inside, the headset picture included: placed per frame, it shook.
	for v in root.find_children("*", "SubViewport", true, false): _unsmoothed(v)
	get_tree().node_added.connect(_unsmoothed)
	get_tree().physics_interpolation = true
	view = SubViewport.new()
	view.name = "Headset"
	view.size = Vector2i(1600, 1600)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_2X
	view.positional_shadow_atlas_size = root.positional_shadow_atlas_size
	view.gui_disable_input = true
	add_child(view)
	origin = Node3D.new() if preview else XROrigin3D.new()
	view.add_child(origin)
	eye = Camera3D.new() if preview else XRCamera3D.new()
	if preview: eye.fov = 95.0
	eye.near = NEAR
	eye.cull_mask |= INSIDE
	origin.add_child(eye)
	eye.current = true
	if not preview:
		view.use_xr = true
		view.vrs_mode = Viewport.VRS_XR # full detail only where the lens is sharp
		var xr := XRServer.find_interface("OpenXR")
		xr.connect("pose_recentered", recentre)
		var args := OS.get_cmdline_user_args()
		var i := args.find("--vr-scale")
		xr.set("render_target_size_multiplier", clampf(float(args[i + 1]), 0.4, 1.5) if i >= 0 and i + 1 < args.size() else RENDER_SCALE)
	_dark = Environment.new()
	_dark.background_mode = Environment.BG_COLOR
	_dark.background_color = Color("05060f")
	_build_panel()
	_build_cabin()
	hands = Hands.new()
	hands.rig = self
	hands.tb = tb
	add_child(hands)
	if not preview: XRServer.find_interface("OpenXR").connect("session_visible", hands.clear) # headset taken off / system menu

func _unsmoothed(node: Node) -> void:
	if node is SubViewport: node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	elif node is Sprite3D and node.fixed_size and node.material_override == null: node.material_override = _glow(node.texture)
	elif node is VisualInstance3D and view != null and view.is_ancestor_of(node): node.layers = INSIDE

func _glow(picture: Texture2D) -> ShaderMaterial:
	if not _glows.has(picture):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/missile_glow_eyes.gdshader")
		mat.set_shader_parameter("picture", picture)
		_glows[picture] = mat
	return _glows[picture]

func _build_panel() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_panel_mat = ShaderMaterial.new()
	_panel_mat.shader = preload("res://shaders/vr_hud.gdshader")
	_panel_mat.set_shader_parameter("picture", get_tree().root.get_texture())
	_panel_mat.set_shader_parameter("depth_ratio", NEAR / 2.5)
	_panel_mat.render_priority = 127 # over clouds, smoke and beams
	_panel = MeshInstance3D.new()
	_panel.mesh = quad
	_panel.material_override = _panel_mat
	_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_panel.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0) # the shader puts it elsewhere
	view.add_child(_panel)
	# Children of the headset's viewport are drawn before it: marks and head pose belong to the same frame.
	var marks_view := _side_view(Marks.PICTURE)
	marks = Marks.new()
	marks_view.add_child(marks)
	_marks_mat = _panel_mat.duplicate()
	_marks_mat.set_shader_parameter("picture", marks_view.get_texture())
	_marks_mat.set_shader_parameter("half_tan", Marks.half_tan())
	_marks_mat.render_priority = 126
	_marks_panel = _panel.duplicate()
	_marks_panel.material_override = _marks_mat
	view.add_child(_marks_panel)
	_cards_view = _side_view(Vector2i(CARDS.size * 1.5))
	_cards = Control.new()
	_cards.size = Vector2(1600, 900) # a moved and scaled Control of no size is not drawn
	_cards.scale = Vector2.ONE * 1.5
	_cards.position = -CARDS.position * 1.5
	_cards.draw.connect(func(): if _flying(): tb.hud.notify.draw(_cards, Vector2(1600, 900), tb.hud._font))
	_cards_view.add_child(_cards)
	_cards_panel = MeshInstance3D.new()
	_cards_panel.mesh = QuadMesh.new()
	(_cards_panel.mesh as QuadMesh).size = CARDS.size * 1.2 * BLOCK_M * deg_to_rad(CARDS_DEG)
	var mat: ShaderMaterial = _panel_mat.duplicate()
	mat.set_shader_parameter("picture", _cards_view.get_texture())
	mat.set_shader_parameter("placed", true)
	_cards_panel.material_override = mat
	_cards_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(_cards_panel)

func _side_view(pixels: Vector2i) -> SubViewport:
	var v := SubViewport.new()
	v.size = pixels
	v.transparent_bg = true
	v.disable_3d = true
	v.gui_disable_input = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(v)
	return v

static func _facing(to: Vector2) -> Transform3D:
	var turn := Basis(Vector3.UP, deg_to_rad(-to.x)) * Basis(Vector3.RIGHT, deg_to_rad(to.y))
	return Transform3D(turn, turn * Vector3(0, 0, -BLOCK_M))

## Speed, height, armour, weapons and contacts on panels facing the pilot; the main picture leaves them out.
func _place_blocks(seat: Transform3D, on: bool) -> void:
	var cuts: Array[Vector4] = []
	var rects: Dictionary = tb.hud._cockpit_readouts.readout_layout(tb.hud) if on else {}
	var full: Vector2 = tb.hud.size if on else Vector2.ONE
	for key: String in SIDE_BLOCKS:
		if not _blocks.has(key):
			var quad := MeshInstance3D.new()
			quad.mesh = QuadMesh.new()
			var mat: ShaderMaterial = _panel_mat.duplicate()
			mat.set_shader_parameter("placed", true)
			quad.material_override = mat
			quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			view.add_child(quad)
			_blocks[key] = quad
		var block: MeshInstance3D = _blocks[key]
		block.visible = rects.has(key)
		if not block.visible:
			cuts.append(Vector4.ZERO)
			continue
		var room: Array = SIDE_BLOCKS[key][1]
		var area := (rects[key] as Rect2).grow_individual(room[0], room[1], room[2], room[3]).intersection(Rect2(Vector2.ZERO, full))
		var part := Vector4(area.position.x / full.x, area.position.y / full.y, area.size.x / full.x, area.size.y / full.y)
		cuts.append(part)
		block.material_override.set_shader_parameter("part", part)
		(block.mesh as QuadMesh).size = area.size * (1080.0 / full.y) * BLOCK_M * deg_to_rad(BLOCK_DEG)
		block.global_transform = seat * _facing(SIDE_BLOCKS[key][0])
	_panel_mat.set_shader_parameter("cuts", cuts)

func _build_cabin() -> void:
	_sphere = Node3D.new()
	view.add_child(_sphere)
	console = Console.new()
	console.hide()
	view.add_child(console)
	console_host = SubViewport.new() # the desk console runs in here unseen: it gathers the values the film screens show
	console_host.size = Vector2i(1920, 1080)
	console_host.gui_embed_subwindows = true
	console_host.disable_3d = true
	console_host.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(console_host)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_HOME: recentre()

## The present head position becomes the pilot's eye; the horizon is kept.
func recentre() -> void:
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, false)
	hands.let_go()

func _console_pose() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(CONSOLE_TILT)), CONSOLE_AT)

## Seat frame -> the console's own (glass centre, z towards the pilot).
func console_local() -> Transform3D:
	return _console_pose().affine_inverse()

## Where a direction in the seat's frame meets the menu picture, in its pixels; INF beside it. The picture hangs at
## infinity, so the place of the hand does not matter.
func menu_point(to: Vector3) -> Vector2:
	if to.z > -0.05: return Vector2.INF
	var at := Vector2(to.x, -to.y) / -to.z / _half_tan * 0.5 + Vector2(0.5, 0.5)
	return at * get_tree().root.get_visible_rect().size if Rect2(0, 0, 1, 1).has_point(at) else Vector2.INF

func _flying() -> bool:
	return is_instance_valid(tb.chase) and is_instance_valid(tb.player) and is_instance_valid(tb.hud)

## The hull moves on 60 Hz physics ticks, the headset draws at 72-120: keep two poses and draw between them.
func _physics_process(_delta: float) -> void:
	for moving: Node in [tb.units, tb.projectiles]:
		if is_instance_valid(moving): moving.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	if not _flying() or get_tree().paused: return
	var hull: Transform3D = tb.player.global_transform
	var seat := Transform3D(hull.basis.orthonormalized(), hull * tb.chase._fpv_eye_local())
	var aim := Transform3D(tb.chase.global_basis.orthonormalized(), seat.origin)
	var jump := not _posed or seat.origin.distance_to(_poses[1].origin) > 200.0 # first frame, reset
	_poses = [seat if jump else _poses[1], seat, aim if jump else _poses[3], aim]
	_posed = true

func _process(delta: float) -> void:
	if not preview and _settle < 60: # poses are not valid in the first frames
		if XRServer.get_hmd_transform() != Transform3D.IDENTITY: _settle += 1
		if _settle == 60: recentre()
	Settings.first_person = true # F1 has no use here
	var flying := _flying() and _posed
	var f := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	var seat := _poses[0].interpolate_with(_poses[1], f)
	var aim := _poses[2].interpolate_with(_poses[3], f)
	origin.global_transform = seat
	console.global_transform = seat * _console_pose()
	eye.environment = null if flying else _dark
	var size := get_tree().root.get_visible_rect().size
	var tall := MENU_HALF_TAN
	fighting = flying and not get_tree().paused and tb.player.alive
	_place_blocks(seat, fighting)
	_cards_panel.visible = fighting
	_cards_panel.global_transform = seat * _facing(CARDS_AT)
	_marks_panel.visible = fighting
	marks.visible = fighting
	if fighting:
		marks.aim(seat.origin, eye.global_basis.orthonormalized())
		_marks_panel.global_transform = Transform3D(marks.camera.global_basis, eye.global_position)
	console.visible = fighting # it would cover the lower half of the pause page
	if fighting:
		tall = tan(deg_to_rad(tb.chase.fov * 0.5))
		_panel.global_transform = aim
	else:
		_panel.global_transform = seat
	_half_tan = Vector2(tall * size.x / maxf(size.y, 1.0), tall)
	_panel_mat.set_shader_parameter("half_tan", _half_tan)
	if flying:
		eye.far = tb.chase.far
		_adopt(seat)
	if "--vr-log" in OS.get_cmdline_user_args(): _log(delta)

## The film graduations already exist as 3D parts in a side viewport of the flat HUD: move them into the real space.
func _adopt(seat: Transform3D) -> void:
	var overlay = tb.immersive_env.overlay if is_instance_valid(tb.immersive_env) else null
	if is_instance_valid(overlay): overlay._rect.hide() # full-screen rain and lightning: redraws the flat picture, opaque
	marks.hud = tb.hud
	tb.hud.perf_off["aim_markers"] = true # drawn by vr_marks.gd
	if tb.player.get("targeting") != null: tb.player.targeting.all_round = true
	var manual = tb.player if tb.player.get("auto_pilot") == null else null # the AI pilot switches the mode by itself
	if not is_same(_armed, manual):
		_armed = manual
		if manual != null and manual.has_method("_set_threat_mode"): manual._set_threat_mode(true) # 12-26 user: on from the start
	tb.hud.perf_off["notify"] = true # drawn on _cards
	if not tb.hud._notify_layer.draw.is_connected(_cards.queue_redraw): tb.hud._notify_layer.draw.connect(_cards.queue_redraw)
	tb.weapon_overlay.show_status_text = false # the corner line of the flat HUD lands in mid view; the weapon panel says the same
	var cockpit = tb.hud._cockpit_3d
	if not is_instance_valid(cockpit): return
	var pano = cockpit.panorama
	if is_instance_valid(pano) and is_instance_valid(pano.view):
		if pano.body.get_parent() != _sphere:
			for part: MeshInstance3D in [pano.body, pano.horizon, pano.compass_ends]: part.reparent(_sphere, false)
			var ink: ShaderMaterial = pano.body.material_override
			ink.render_priority = 126
			# Blended in linear light here, not in the flat picture's sRGB: the same alpha reads far brighter than the film.
			ink.shader.code = ink.shader.code.insert(ink.shader.code.rfind("}"), "	ALPHA *= %.2f;\n" % GRADUATION_ALPHA)
			pano.composite.hide()
		pano.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_sphere.visible = pano.visible
		_sphere.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * SCREEN_M / pano.RADIUS), seat.origin)
		pano.body.basis = seat.basis
		if pano.film_xi: pano.compass_ends.transform = Transform3D(seat.basis, -seat.basis.y * pano.RADIUS * tan(pano.COMPASS_DROP))
	var cinema = cockpit.xi_cinema
	if not is_instance_valid(cinema): return
	var desk = cinema.touch_console
	if not is_instance_valid(desk): return
	if not desk.active and Cinema.cabin(tb.player):
		desk.vr_host = console_host
		get_tree().root.gui_embed_subwindows = true # drop-down lists open in the picture; the desk console had switched it off
		desk.set_enabled(true)
		desk.view.hide() # its values only
	console.source = desk.view
	console.player = tb.player

func _log(delta: float) -> void:
	if _log_n == 0: RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	_log_s += delta
	_log_n += 1
	if _log_s < 5.0: return
	print("VR fps %.1f, gpu %.1f ms, physics %.1f ms, process %.1f ms, eye %s, tracked %s, flying %s" % [_log_n / _log_s,
		RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid()), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, view.size, _settle >= 60, _flying()])
	_log_s = 0.0
	_log_n = 1
