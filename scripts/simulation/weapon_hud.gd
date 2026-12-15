extends Control
const AIM = preload("res://scripts/ui/xi_aim_markers.gd")
var host
var camera: Camera3D
var show_status_text := true
var y_hidden := false  # last frame's E12 decision, for tests
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
func _process(_dt: float) -> void:
	queue_redraw()
func _draw() -> void:
	if not is_instance_valid(host) or not host.has_method("initialize_simulation") or not is_instance_valid(camera): return
	if host.command == null: return
	# V2-12 (ART-003 §2.8 / §2.8b): Y reticle on the desired aim, muzzle reticle on the real barrel point; no text.
	var f := get_viewport_rect().size.y / 2160.0
	var desired := AIM.desired_px(camera, host)
	# E12: the Y hides only when semi-auto (C) has completed its lock; 12-08: RMB (manual aim, snap off) shows it again.
	var hide_y: bool = host.semi_auto() and host.assist_locked and not host.command.fps_aim
	y_hidden = hide_y
	# D8 semi-auto snapped onto the target, or hovering a marker -> the heavier on-target Y
	var heavy: bool = desired.is_finite() and ((host.semi_auto() and host.assist_snapped) or AIM.hovered(camera, host, desired, f) != null)
	# E6: third person uses the depth-tested 3D Y (hull occludes it); same states, final bold texture.
	var y3d: bool = not Settings.first_person and host.y_reticle_3d_enabled
	if is_instance_valid(host.y_reticle_3d):
		host.y_reticle_3d.texture = AIM.tex("y3d_on" if heavy else "y3d")
		host.y_reticle_3d.visible = host.y_reticle_3d.visible and not hide_y
	if desired.is_finite() and not hide_y and not y3d:
		AIM.put(self, "y_on" if heavy else "y", desired, f, AIM.Y_SCALE)
	var snap = host.muzzle_snapshot
	if snap != null and snap.valid and not camera.is_position_behind(host.actual_aim_point):
		var c := camera.unproject_position(host.actual_aim_point)
		c = c.clamp(Vector2(40, 40), get_viewport_rect().size - Vector2(40, 40))  # off-screen: pinned to the edge
		AIM.put(self, "muzzle_limit" if snap.aim_limit else "muzzle", c, f)
		if host.input_adapter.spread_debug:
			# D5 debug (F3): spread cone around the barrel point, radius from the vertical FOV.
			var r: float = tan(deg_to_rad(host.spread_deg())) / tan(deg_to_rad(camera.fov) * 0.5) * get_viewport_rect().size.y * 0.5
			# hit: amber ring +30%, easing back over 150 ms (last_hit_msec)
			var since: int = Time.get_ticks_msec() - host.last_hit_msec
			var hit: bool = host.last_hit_msec >= 0 and since < 150
			if hit: r *= 1.0 + 0.3 * (1.0 - since / 150.0)
			AIM.put(self, "spread_hit" if hit else "spread", c, f, maxf(r, 2.0) / (AIM.SPREAD_TEX_R * f))
	# 12-12 user: Penelope also shows where her shoulder mega cannons point (same reticle, pink; limit art at the cone edge)
	var mega = host.get("mega_cannon")
	if mega != null and not camera.is_position_behind(mega.aim_point):
		var mc := camera.unproject_position(mega.aim_point).clamp(Vector2(40, 40), get_viewport_rect().size - Vector2(40, 40))
		AIM.put(self, "muzzle_limit" if mega.limited else "muzzle", mc, f, 1.25, 0.0, 1.0, Color(1.0, 0.45, 0.85))
	if not show_status_text: return
	var text := "RIFLE %d/%d | %s | RAISE %d%% | %s" % [host.combat.ammo,host.combat.capacity,host.combat.State.keys()[host.combat.state],roundi(host.combat.raise_amount*100),"MANUAL" if host.command.fps_aim else ("AUTO" if host.command.automatic_fire_control else "FORWARD")]
	if Settings.first_person and host.profile.id == SuitProfile.Id.GUSTAV00 and host.has_pedal():
		text = "SFS | BEAM %s | MSL %d%s" % ["%.1fs" % host.deck_cd if host.deck_cd > 0 else "READY", host.deck_stock, " · %.1fs" % host.deck_reload if host.deck_reload > 0 else ""]
	elif host.aim.active: text += " | AIM " + host.aim.label() + (" | BODY ASSIST" if host.aim.assisting else "")
	draw_string(ThemeDB.fallback_font,Vector2(20,300),text,HORIZONTAL_ALIGNMENT_LEFT,-1,18,Color.WHITE)
