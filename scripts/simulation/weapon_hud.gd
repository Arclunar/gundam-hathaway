extends Control
var host
var camera: Camera3D
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
func _process(_dt: float) -> void:
	queue_redraw()
func _mark(point: Vector3, color: Color, label: String, circle: bool) -> void:
	if camera.is_position_behind(point): return
	var p := camera.unproject_position(point)
	var edge := p.clamp(Vector2(20,150),get_viewport_rect().size-Vector2(180,35))
	if p.distance_to(edge)>1: label += " / OFFSCREEN"
	p = edge
	if circle: draw_arc(p,11,0,TAU,32,color,2,true)
	else:
		draw_line(p-Vector2(15,0),p+Vector2(15,0),color,2)
		draw_line(p-Vector2(0,15),p+Vector2(0,15),color,2)
	draw_string(ThemeDB.fallback_font,p+Vector2(16,-12),label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,color)
func _draw() -> void:
	if not is_instance_valid(host) or not host.has_method("initialize_simulation") or not is_instance_valid(camera): return
	if host.command == null: return
	_mark(host.desired_aim_point,Color.CYAN,"DESIRED",false)
	var snap = host.muzzle_snapshot
	if snap != null and snap.valid:
		_mark(host.actual_aim_point,Color.GREEN,"BARREL"+(" / AIM LIMIT" if snap.aim_limit else ""),true)
	var text := "RIFLE %d/%d | %s | RAISE %d%% | %s" % [host.combat.ammo,host.combat.capacity,host.combat.State.keys()[host.combat.state],roundi(host.combat.raise_amount*100),"MANUAL" if host.command.fps_aim else ("AUTO" if host.command.automatic_fire_control else "FORWARD")]
	if host.aim.active: text += " | AIM " + host.aim.label() + (" | BODY ASSIST" if host.aim.assisting else "")
	draw_string(ThemeDB.fallback_font,Vector2(20,270),text,HORIZONTAL_ALIGNMENT_LEFT,-1,18,Color.WHITE)
