extends "res://scripts/ui/cockpit_surface.gd"
## Reuse existing radar, form artwork, thrust/roll and display pages.
## The extra strip is real game telemetry. Local damage/power/sensors are unmodelled.
var draw_count := 0
var last_drawn_state: Dictionary = {}

func _draw() -> void:
	if not draw_sides and preload("res://scripts/ui/cinema_route.gd").film(player):
		var rect:Rect2=modules["center"]
		var page:=Settings.effective_dash_screen()
		_state_overlay.hide()
		_state_image.visible=page==Settings.DASH_SCREEN_SILHOUETTE
		if _state_image.visible:
			_draw_supplied_state(rect,true)
		elif page==Settings.DASH_SCREEN_CONTOUR:
			_draw_screen_contour(rect.get_center(),minf(rect.size.x,rect.size.y)*0.52)
	else:
		super._draw()
	if not is_instance_valid(player): return
	draw_count += 1
	last_drawn_state = {"mode": Settings.effective_dash_screen(), "rifle_mag": player.rifle_mag,
		"throttle": player.fm.throttle, "altitude": player.global_position.y}

func _screen_edge_details(rect: Rect2) -> void:
	super._screen_edge_details(rect)
	draw_rect(Rect2(rect.position+Vector2(12, 7), Vector2(rect.size.x-24, 39)), Color(0.035, 0.032, 0.105))
	var at := rect.position + Vector2(14, 24)
	_text(at, "SPD %04d   ALT %05d" % [int(player.airspeed_kmh()*SPEED_DISPLAY_SCALE), int(player.global_position.y*ALT_DISPLAY_SCALE)], 16, NEUTRAL)
	_text(Vector2(at.x, rect.position.y+42), "AP %d/%d  I-F %d  RFL %d/%d" % [int(player.hp), int(player.max_hp), int(player.ifield_hp), player.combat.ammo if player.get("combat") != null else player.rifle_mag, player.combat.capacity if player.get("combat") != null else player.profile.rifle_magazine], 13, NEUTRAL)

func _draw_state_annotations() -> void:
	# Keep the supplied Xi line art, but do not imply per-part health sensing.
	if modules.is_empty(): return
	var r: Rect2 = modules["center"]
	_state_overlay.draw_string(_font, r.position+Vector2(14, 52), "LOCAL DAMAGE: N/A", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
