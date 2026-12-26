extends Node
## CKP-002: one native auxiliary viewport, sharing the authoritative atlas.
var cabin
var hud
var window: Window
var vr_host: SubViewport # VR (vr_rig.gd): the console window is embedded here and shown on a panel in the cabin
var display: TextureRect
var page_buttons: Array[Button] = []  # kept for tools/cockpit_lab.gd
var active := false
var _focused := false
var _saved_controls := false
var _focus_player
var brightness := 1.0
var _main_geometry: Dictionary = {}
var _layout_revision := 0

func _fit_main() -> void:
	if vr_host != null: return
	var root := get_tree().root
	# Native fullscreen and maximized windows already have OS-managed bounds.
	if root.mode != Window.MODE_WINDOWED: return
	if _main_geometry.is_empty():
		_main_geometry = {"size":root.size,"position":root.position,"borderless":root.borderless}
	var primary := DisplayServer.get_primary_screen()
	root.borderless = true
	root.position = DisplayServer.screen_get_position(primary)
	root.size = DisplayServer.screen_get_size(primary)

func _restore_window() -> void:
	if _main_geometry.is_empty(): return
	var root := get_tree().root
	if root.mode == Window.MODE_WINDOWED:
		root.borderless = _main_geometry.borderless
		root.position = _main_geometry.position
		root.size = _main_geometry.size
	_main_geometry.clear()

func _settle_single_screen(revision: int) -> void:
	# Ignore late DPI/size events from a hidden secondary window.
	for i in 3: await get_tree().process_frame
	if revision != _layout_revision or active or not is_inside_tree(): return
	_fit_main()
var _layout := ""
var _layout_timer := 0.0
var _closeups_suspended := false
var _saved_mouse_mode := Input.MOUSE_MODE_VISIBLE

static func lower_screen() -> int:
	var best := DisplayServer.get_primary_screen()
	for i in DisplayServer.get_screen_count():
		if DisplayServer.screen_get_position(i).y > DisplayServer.screen_get_position(best).y: best = i
	return best

func setup(owner_cabin, source) -> void:
	cabin = owner_cabin
	hud = source
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.gui_embed_subwindows = false

func _input(event: InputEvent) -> void:
	if not preload("res://scripts/ui/cinema_route.gd").cabin(hud.player): return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F9:
		set_enabled(not active)
		get_viewport().set_input_as_handled()

func set_enabled(enabled: bool) -> void:
	_layout_revision += 1
	active = enabled
	_layout = _screen_layout()
	if enabled:
		_fit_main()
		if not is_instance_valid(window): _build()
		view.set_process(true)
		view.queue_redraw()
		window.show()
		_place_after_dpi_change()
	else:
		if is_instance_valid(window): window.hide()
		if is_instance_valid(view): view.set_process(false)
		if is_instance_valid(view) and is_instance_valid(view.optic): view.optic.close()
		_release_focus()
		if Settings.automated and "--manual-display" not in OS.get_cmdline_user_args():
			_restore_window()
		elif not _main_geometry.is_empty():
			# F9 closes the console only. Keep the primary at its native resolution.
			_fit_main()
			_settle_single_screen(_layout_revision)

func _place_after_dpi_change() -> void:
	if vr_host != null: return
	var revision := _layout_revision
	# Windows sends WM_DPICHANGED after the native window moves between mixed
	# DPI monitors. Apply Godot's physical screen bounds after that event settles.
	for i in 3: await get_tree().process_frame
	if not active or revision != _layout_revision: return
	_fit_main()
	var screen := lower_screen()
	window.current_screen=screen
	window.size = DisplayServer.screen_get_size(screen)
	window.position = DisplayServer.screen_get_position(screen)
	for i in 3: await get_tree().process_frame
	if not active: return
	var root:=get_tree().root
	print("TOUCH_BOUNDS ",_screen_layout()," primary=",DisplayServer.get_primary_screen())
	print("TOUCH_WINDOW main ",root.position," ",root.size," screen=",root.current_screen," aux ",window.position," ",window.size," screen=",window.current_screen," canvas=",window.get_texture().get_size())

func _build() -> void:
	window = Window.new()
	window.title = hud.player.profile.display_name + " / Touch console — F9 single screen"
	# Desktop bounds may be virtualized at the primary monitor's DPI.
	# Keep the console in its own 1080p viewport and let Window map input.
	window.content_scale_size = Vector2i(1920,1080)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.size = window.content_scale_size
	window.min_size = Vector2i(960,540)
	window.unresizable = false
	window.borderless = true
	window.handle_input_locally = true
	# S0 PoC: with --touch-nofocus the touch window never takes OS focus, so the main window keeps keys.
	window.unfocusable = vr_host != null or "--touch-nofocus" in OS.get_cmdline_user_args()
	window.disable_3d = true
	if vr_host != null:
		vr_host.add_child(window)
		window.position = Vector2i.ZERO
	else:
		add_child(window)
		var screen := lower_screen()
		window.current_screen = screen
		window.position = DisplayServer.screen_get_position(screen)
		window.size = DisplayServer.screen_get_size(screen)
	window.close_requested.connect(func(): set_enabled(false))
	window.focus_entered.connect(_on_touch_focus_in)
	window.focus_exited.connect(_on_touch_focus_out)
	window.gui_disable_input = false
	# Separate canvas from the parent gameplay HUD's CanvasLayer. Native Window
	# controls must be registered in their own canvas for GUI hit testing.
	# V2-15: console v2 art (ART-003 version A) in a fixed 1920x1080 design space, scaled to the screen.
	# Buttons and labels share the same viewport coordinates.
	var content := CanvasLayer.new()
	window.add_child(content)
	var bg := ColorRect.new()
	bg.color = Color("080a1b")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_child(bg)
	view = preload("res://scripts/ui/xi_console_v2.gd").new()
	view.set_base_font(hud.get("_font"))
	content.add_child(view)
	display = TextureRect.new()
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := AtlasTexture.new()
	tex.atlas = cabin.surface_view.get_texture()
	var region: Rect2 = cabin.atlas_layout()["center"]
	tex.region = Rect2(region.position*cabin.ATLAS_PIXEL_SCALE, region.size*cabin.ATLAS_PIXEL_SCALE)
	tex.filter_clip = true
	display.texture = tex
	view.add_child(display)
	view.move_child(display, 0)
	# Bottom row (spec §4, keys 1-12)
	for mode in 3:
		var k: Dictionary = view.add_key(mode, ["RADAR","SUIT","TERRAIN"][mode], "PAGE", func(): Settings.set_dash_screen_mode(mode))
		page_buttons.append(k.b)
	k_bright = view.add_key(3, "BRIGHT", "100%", func():
		brightness = 0.65 if brightness > 0.9 else 1.0
		view.modulate = Color(brightness,brightness,brightness))
	k_text = view.add_key(4, "TEXT", "S", func(): view.text_scale = 1.25 if view.text_scale < 1.1 else 1.0)
	view.add_key(5, "VIEW", "CENTER", func(): hud.camera.set_head_look_active(false); hud.camera.head_look = Vector2.ZERO)
	k_reload = view.add_key(6, "RELOAD", "RFL", func(): _key_command(k_reload, "reload"))
	k_weapon = view.add_key(7, "WEAPON", "", func(): _key_command(k_weapon, "switch_weapon"))
	k_target = view.add_key(8, "TARGET", "CYCLE", func(): _key_command(k_target, "cycle_target"))
	k_flare = view.add_key(9, "FLARE", "", func(): _key_command(k_flare, "flare"))
	k_form = view.add_key(10, "FORM", "", func(): _key_command(k_form, "toggle_form"))
	k_repair = view.add_key(11, "REPAIR", "N/A", func(): pass)
	k_repair.disabled = true
	_actions = [k_reload.b, k_weapon.b]
	# Right column: R4 ALARM (spec §4 R4), R6 EXIT (two-tap confirm)
	view.alarm = view.add_side_key(3, "ALARM", func():
		preload("res://scripts/simulation/console_command.gd").execute(hud, "toggle_alarm_voice"))
	# F4: exterior engine volume (other suits' engines), R5; each tap steps up and wraps to OFF.
	k_engvol = view.add_side_key(4, "ENG VOL", func():
		var steps := [0.0, 0.2, 0.35, 0.5, 0.75, 1.0]
		var i := 0
		for j in steps.size():  # nearest step to the saved value
			if absf(steps[j] - Settings.ext_engine_volume) < absf(steps[i] - Settings.ext_engine_volume): i = j
		Settings.set_ext_engine_volume(steps[(i + 1) % steps.size()]))
	view.keys.append(k_engvol)
	view.exit_key = view.add_side_key(5, "EXIT", func():
		if Time.get_ticks_msec() - int(view.exit_key.armed_ms) < 3000: set_enabled(false)
		else: view.exit_key.armed_ms = Time.get_ticks_msec())
	# 用户 12-10：全弹发射多选目标。SALVO SEL 切多选模式（行点按 = 选上/取消，按点选顺序编号 S1、S2…），
	# 关闭多选或点 SALVO CLR 均会清空多选并立即刷新列表显示。
	k_salvo_sel = view.add_side_key(1, "SALVO SEL", func():
		_salvo_mode = not _salvo_mode
		k_salvo_sel.active = _salvo_mode
		if not _salvo_mode:
			_command_param("clear_salvo_picks", null)
			_refresh_tracks()
			view.queue_redraw()
		view.show_notice("SALVO SELECT: %s" % ("ON — TAP CONTACTS" if _salvo_mode else "OFF — CLEARED")))
	view.keys.append(k_salvo_sel)
	k_salvo_clr = view.add_side_key(2, "SALVO CLR", func():
		var res := _command_param("clear_salvo_picks", null)
		if not res.ok: view.reject(k_salvo_clr, String(res.get("reason", "")))
		else:
			_salvo_mode = false
			k_salvo_sel.active = false
			_refresh_tracks()
			view.queue_redraw()
			view.show_notice("SALVO PICKS CLEARED"))
	view.keys.append(k_salvo_clr)
	view.add_rows(func(r):
		var action := "toggle_salvo_pick" if _salvo_mode else "select_track"
		var result := _command_param(action, int(r.track.id))
		if not result.ok: view.show_notice("%s: REFUSED — %s" % ["SALVO" if _salvo_mode else "TARGET", String(result.get("reason","")).to_upper()])
		else:
			_refresh_tracks()
			view.queue_redraw())
	view.more_contacts.pressed.connect(_refresh_tracks)

var view
var _actions: Array[Button] = []  # [RELOAD, WEAPON]; tools/cockpit_lab.gd presses _actions[1]
var k_bright: Dictionary
var k_text: Dictionary
var k_reload: Dictionary
var k_weapon: Dictionary
var k_target: Dictionary
var k_engvol: Dictionary
var k_flare: Dictionary
var k_form: Dictionary
var k_repair: Dictionary
var k_salvo_sel: Dictionary
var k_salvo_clr: Dictionary
var _salvo_mode := false
var _track_timer := 0.0
var _last_page := -1
var _last_player := 0

## Fit the 1920x1080 design space into the window, keep aspect, centred.
var _fitted_size := Vector2i.ZERO
func _fit_view() -> void:
	var canvas_size := window.content_scale_size
	if _fitted_size == canvas_size: return
	_fitted_size = canvas_size
	var ws := Vector2(canvas_size)
	var k := minf(ws.x / 1920.0, ws.y / 1080.0)
	view.scale = Vector2(k, k)
	view.fit_glass()
	view.position = (ws - Vector2(1920, 1080) * k) * 0.5

func _key_command(k: Dictionary, action: String) -> void:
	var result := _command(action)
	if not result.ok: view.reject(k, String(result.get("reason", "")))

## V2-07/§4b: identified-contact rows from the Track Store, nearest first (max 6).
func _refresh_tracks() -> void:
	if not is_instance_valid(hud.player) or hud.player.get("targeting") == null: return
	var tracks: Array = hud.player.targeting.list()
	var target = hud.lock.target if is_instance_valid(hud.lock) else null
	var target_id := -1
	for t in hud.player.targeting.tracks.values():
		var u = t.unit.get_ref() if t.has("unit") else null
		if u != null and u == target: target_id = t.id
	var locked: bool = is_instance_valid(hud.lock) and hud.lock.is_locked()
	var picks = hud.player.targeting.get("salvo_picks") # 按点选顺序的 track id；逻辑层没有时为 null
	if picks == null: picks = []
	view.blips = []
	for t in tracks:
		if t.has("bearing"):
			view.blips.append({"bearing": t.bearing, "dist": t.distance,
				"state": ("locked" if locked else "selected") if t.id == target_id else "normal"})
	view.contact_pages=maxi(1,ceili(float(tracks.size())/view.rows.size()))
	view.contact_page=mini(view.contact_page,view.contact_pages-1) if view.film else 0
	view.more_contacts.visible=view.page==0 and view.film and view.contact_pages>1
	for i in view.rows.size():
		var r: Dictionary = view.rows[i]
		var index:int=view.contact_page*view.rows.size()+i
		if index >= tracks.size():
			r.track = {}
			r.b.visible = false
			continue
		var t: Dictionary = tracks[index]
		var st := "normal"
		if t.id == target_id: st = "locked" if locked else "selected"
		r.track = {"id": t.id, "type": t.get("category","MS") if t.identified else "UNKNOWN", "name": t.get("name", t.kind) if t.identified else "T%02d" % t.id,
			"dist": "%.1f" % (t.distance / 1000.0) if t.distance >= 1000.0 else "%d" % roundi(t.distance),
			"unit": "km" if t.distance >= 1000.0 else "m", "state": st}
		if t.has("bearing"): r.track["bearing"] = t.bearing
		if picks.has(t.id): r.track["salvo_n"] = picks.find(t.id) + 1
		r.b.visible = view.page == 0

func _command_param(action: String, param) -> Dictionary:
	var result: Dictionary = preload("res://scripts/simulation/console_command.gd").execute(hud, action, param)
	return result

func _command(action: String) -> Dictionary:
	if not is_instance_valid(hud.player) or Game.phase != Game.Phase.FIGHT or get_tree().paused:
		return {"ok": false, "action": action, "reason": "not in flight"}
	# Unified entry; never inject global mouse/fire input or write state here.
	var result: Dictionary = preload("res://scripts/simulation/console_command.gd").execute(hud, action)
	return result

func _on_touch_focus_in() -> void:
	print("S0_FOCUS touch IN t=",Time.get_ticks_msec())
	_take_focus()

func _on_touch_focus_out() -> void:
	print("S0_FOCUS touch OUT t=",Time.get_ticks_msec())
	_release_focus()

func _take_focus() -> void:
	if _focused or not is_instance_valid(hud.player): return
	_focused = true
	_focus_player = hud.player
	_saved_controls = hud.player.controls_enabled
	hud.player.controls_enabled = false
	for action in ["fire_primary","fire_secondary","boost","roll_left","roll_right","throttle_up","throttle_down"]:
		Input.action_release(action)
	hud.camera.set_head_look_active(false)
	_saved_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _release_focus() -> void:
	if _focused and is_instance_valid(_focus_player) and Game.phase == Game.Phase.FIGHT:
		_focus_player.controls_enabled = _saved_controls
		Input.mouse_mode = _saved_mouse_mode
	_focused = false
	for action in ["fire_primary","fire_secondary","boost"]: Input.action_release(action)

func _screen_layout() -> String:
	var bounds: Array = []
	for i in DisplayServer.get_screen_count(): bounds.append([DisplayServer.screen_get_position(i),DisplayServer.screen_get_size(i)])
	return str(bounds)

func _process(delta: float) -> void:
	if not active or not is_instance_valid(window): return
	_layout_timer -= delta
	if _layout_timer <= 0:
		_layout_timer = 1.0
		var current := _screen_layout()
		if current != _layout:
			_layout = current
			_place_after_dpi_change()
	if not preload("res://scripts/ui/cinema_route.gd").cabin(hud.player):
		set_enabled(false)
		return
	if _focused and hud.player != _focus_player:
		_release_focus()
		_take_focus()
	_fit_view()
	var p = hud.player
	var live := not get_tree().paused
	var in_fight: bool = Game.phase == Game.Phase.FIGHT and live
	# Simulation keeps the rifle magazine in player.combat (weapon_controller); Classic in rifle_mag.
	var combat = p.get("combat")
	var mag: int = combat.ammo if combat != null else p.rifle_mag
	var cap: int = combat.capacity if combat != null else p.profile.rifle_magazine
	var full: bool = mag >= cap
	k_reload.disabled = not in_fight or full
	k_weapon.disabled = not in_fight or p.has_method("initialize_simulation")  # Simulation V0.2: rifle only
	k_target.disabled = not in_fight or not is_instance_valid(hud.lock)
	k_flare.disabled = not in_fight
	k_form.disabled = not in_fight or p.has_method("pedal_action")
	k_bright.active = brightness < 1.0
	k_bright.sub = "%d%%" % roundi(brightness * 100.0)
	k_text.active = view.text_scale > 1.0
	k_text.sub = "L" if view.text_scale > 1.0 else "S"
	view.film = preload("res://scripts/ui/cinema_route.gd").film(p)
	view.page = Settings.effective_dash_screen()
	for i in 3: view.keys[i].active = view.page == i
	_track_timer -= delta
	if _track_timer <= 0.0 or _last_page != view.page or _last_player != p.get_instance_id():
		_track_timer = 0.25
		_last_page = view.page
		_last_player = p.get_instance_id()
		_refresh_tracks()
	var store = p.get("targeting")
	if not view.film or not p.alive or store == null or Game.phase != Game.Phase.FIGHT:
		if is_instance_valid(view.optic): view.optic.close()
	elif not Settings.contact_closeups:
		if not _closeups_suspended and is_instance_valid(view.optic):
			view.optic.close()
			_refresh_tracks()
			view.queue_redraw()
		_closeups_suspended = true
	elif live:
		if not is_instance_valid(view.optic) and not store.visible.is_empty():
			view.optic = preload("res://scripts/ui/xi_contact_optic.gd").new()
			view.optic.multi_window = true
			view.optic.world_3d = p.get_world_3d()
			add_child(view.optic)
		if is_instance_valid(view.optic):
			var previous: int = view.optic.track_id
			view.optic.update_feed(p, store, delta, _closeups_suspended)
			_closeups_suspended = false
			if previous != view.optic.track_id: _refresh_tracks()
		else:
			_closeups_suspended = false
	elif is_instance_valid(view.optic):
		view.optic.pause_feeds()
	# Live page: full centre area for SUIT/TERRAIN; on RADAR the left part, contact list on the right.
	var area: Rect2 = Rect2(711,357,498,436) if view.film else view.CENTER_AREA
	display.show_behind_parent = view.film # Above the glass, below discovery windows.
	display.visible = view.page != 0   # RADAR is drawn natively by the view (mockup A)
	display.position = area.position
	display.size = area.size
	var locked: bool = is_instance_valid(hud.lock) and hud.lock.is_locked()
	view.lamps_left = [["AP", str(roundi(p.hp)), "normal"], ["I-F", str(roundi(p.ifield_hp)), "normal"],
		["RFL", "%d/%d" % [mag, cap], "normal"], ["MSL", str(p.funnel_count), "normal"],
		["LOCK", "ON" if locked else "--", "active" if locked else "normal"], ["PAUSED" if not live else "LIVE", "", "normal"]]
	if p.has_method("pedal_action"):
		var mounted:bool = p.has_pedal()
		if mounted:
			view.lamps_left[2] = ["BEAM", "%.1fs" % p.deck_cd if p.deck_cd > 0 else "RDY", "normal"]
			k_reload.disabled = true
		view.lamps_left[1] = ["SFS", "ON" if mounted else "OFF", "active" if mounted else "normal"]
		view.lamps_left[3] = ["MSL", str(p.deck_stock), "normal"] if mounted else ["BST", "%.1fs" % p.thrust_left, "normal"]
	# no model behind PWR/SNS/DMG: never faked. Slot 4 = ALARM key, slot 6 = EXIT key (drawn separately).
	view.lamps_right = [["PWR", "N/A", "disabled"], ["SNS", "N/A", "disabled"], ["DMG", "N/A", "disabled"]]  # slot 4 = ALARM, 5 = ENG VOL, 6 = EXIT
	k_engvol.sub = "OFF" if Settings.ext_engine_volume <= 0.0 else "%d%%" % roundi(Settings.ext_engine_volume * 100.0)
	k_engvol.active = Settings.ext_engine_volume > 0.0
	var fm = p.get("fm")
	view.thrust01 = fm.throttle if fm != null else 0.0
	view.roll_deg = hud.attitude_readout(p.global_transform.basis)["horizon_roll_deg"]
	var vel = p.get("velocity")
	var spd: float = fm.speed if fm != null else (vel.length() if vel is Vector3 else 0.0)
	view.alarm_muted = Settings.alarm_muted
	var flares = p.get("flare_count")
	k_flare.sub = str(flares) if flares != null else ""
	view.spd_alt = "SPD %04d   ALT %05d" % [roundi(spd * 3.6), roundi(p.global_position.y)]

	if view.film:
		view.film_altitude=p.global_position.y*FlightHUD.ALT_DISPLAY_SCALE
		_sync_transmission()
		view.spd_alt = "SPD %04d   ALT %05d" % [int(p.airspeed_kmh()*FlightHUD.SPEED_DISPLAY_SCALE),int(p.global_position.y*FlightHUD.ALT_DISPLAY_SCALE)]

func _exit_tree() -> void:
	_layout_revision += 1
	_restore_window()
	_release_focus()

# The auxiliary display observes the same message queue. It never advances it.
func _sync_transmission() -> void:
	view.signal_level=0.0
	var card=hud.notify.for_console() if hud.notify!=null else null
	if hud.comms!=null and (card==null or not card.mission): # a mission notice outranks radio chatter
		var radio:Array=hud.comms.live_of(FlightHUD.CommsData.STYLE_RADIO)
		if not radio.is_empty():
			var e:Dictionary=radio.back()
			var line:Dictionary=e.line
			view.channel=FlightHUD.MS.plain(str(line.get("speaker","")))
			view.transmission=FlightHUD.MS.plain(FlightHUD.CommsDirectorScript.shown_text(e.t,line))
			view.signal_level=FlightHUD.CommsDirectorScript.alpha_of(e.t,line)
			return
	if card==null: return
	view.channel=card.title
	view.transmission=card.detail
	view.signal_level=clampf(card.age/0.2,0,1) if card.out_age<0 else clampf(1-card.out_age/0.22,0,1)
