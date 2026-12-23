extends Control
## MEL-001: parry bar and attack alarm as lit cards in the top-right stack, moment-to-guard cue and short results. Reads MeleeSystem only.
const OURS := Color("#7FE3FF")
const FOE := Color("#FF6A5C")
const WARN := Color("#F0B44C")
var lab
var _text := ""
var _tint := OURS
var _left := 0.0
var _font: Font
var _beep := 0.0
const ALARM := "melee_alarm"
const PARRY := "melee_parry"

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font

func say(text: String, tint := OURS, secs := 1.4) -> void:
	_text = text
	_tint = tint
	_left = secs

func _process(delta: float) -> void:
	_left = maxf(_left - delta, 0.0)
	_tick_alarm(delta)
	_tick_bind()
	queue_redraw()

func _advice(me, threat) -> String:
	var sys = me.melee
	if sys.fighter(me).state == sys.S.DASH: return "双方对冲！"
	if me.has_pedal(): return "踏板上无法格挡 · 按 N 离板"
	return "按 3 格挡！" if threat.eta < sys.GUARD_S * 0.85 else "敌机近战突入 · 急变速可闪开"

## An enemy is dashing in with its saber: tone that quickens until contact.
func _tick_alarm(delta: float) -> void:
	var me = lab.player if is_instance_valid(lab) else null
	var threat = me.melee.threat_of(me) if is_instance_valid(me) and me.alive and me.melee != null else null
	var notes = lab.hud.notify if is_instance_valid(lab) and is_instance_valid(lab.hud) else null
	if threat == null:
		_beep = 0.0
		if notes != null: notes.release(ALARM)
		return
	if notes != null: notes.light(ALARM, notes.Lit.ALARM, "近战警报  %d m" % int(me.global_position.distance_to(threat.unit.global_position)), _advice(me, threat), clampf(threat.eta / 1.6, 0.0, 1.0))
	_beep -= delta
	if _beep > 0.0: return
	_beep = clampf(threat.eta * 0.3, 0.14, 0.45)
	Settings.set_alarm_threat(true)
	Audio.play_self("alarm_critical", -3.0, 1.35)

## Parry bar card: left = ours.
func _tick_bind() -> void:
	var me = lab.player if is_instance_valid(lab) else null
	if not is_instance_valid(lab) or not is_instance_valid(lab.hud): return
	var notes = lab.hud.notify
	var f = me.melee.fighter(me) if is_instance_valid(me) and me.alive and me.melee != null else null
	if f == null or f.state != me.melee.S.BIND:
		notes.release(PARRY)
		return
	var b = f.bind
	var left := maxf(b.limit - b.t, 0.0)
	var title := "招架僵持  %.1f s" % left
	var what := "连按 3 压制 · 按住 S 脱离"
	var share := -1.0
	if b.same:
		share = clampf(b.bar if b.a == me else 1.0 - b.bar, 0.0, 1.0)
		if share < 0.3: what = "被压制！连按 3 顶回去，或按住 S 脱离"
	elif me.melee.is_big(me):
		title = "压制小型机  %.1f s" % left
		what = "对方撑不住就会被击退"
	elif b.a_big:
		title = "大型机压制中！"
		what = "连按 3 硬撑，或按住 S 脱离"
	else:
		title = "被大型机格挡  %.1f s" % left
		what = "按住 S 脱离，否则必输"
	notes.light(PARRY, notes.Lit.DUEL, title, what, share)

## Arrow towards an attacker outside the view.
func _draw_way(threat, k: float) -> void:
	var o := size
	var w := 90.0 * k
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	# outside the view an arrow points the way to turn; the locked target already has the HUD's own
	if is_instance_valid(lab.player.lock) and lab.player.lock.target == threat.unit: return
	var seen: Vector3 = cam.global_transform.affine_inverse() * threat.unit.global_position
	var at := cam.unproject_position(threat.unit.global_position)
	if seen.z < 0.0 and Rect2(Vector2.ONE * w, o - Vector2.ONE * w * 2.0).has_point(at):
		return
	var dir := Vector2(seen.x, -seen.y)
	dir = dir.normalized() if dir.length_squared() > 1.0 else Vector2.DOWN
	var tip := o * 0.5 + dir * o.y * 0.36
	var side := dir.orthogonal() * 26.0 * k
	for i in 2:
		var p := tip - dir * 24.0 * k * i
		draw_polyline(PackedVector2Array([p - dir * 22.0 * k + side, p, p - dir * 22.0 * k - side]), FOE, 7.0 * k, true)

func _line(y: float, text: String, px: int, tint: Color) -> void:
	px = maxi(px, 1)
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2((size.x - w) * 0.5, y)
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color(0, 0, 0, 0.75 * tint.a))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)

func _draw() -> void:
	var me = lab.player if is_instance_valid(lab) else null
	if not is_instance_valid(me) or me.melee == null or not me.alive: return
	var sys = me.melee
	var f = sys.fighter(me)
	if f == null: return
	var k := size.y / 1080.0
	var y := size.y * 0.265
	if f.state != sys.S.BIND:
		var threat = sys.threat_of(me)
		if threat != null:
			_draw_way(threat, k)
			if threat.eta < sys.GUARD_S * 0.85 and f.state == sys.S.IDLE and not me.has_pedal(): # only the moment to react stays in the middle
				var c := Vector2(size.x * 0.5, y)
				draw_arc(c, 26.0 * k, 0, TAU, 40, Color.WHITE, 2.0 * k, true)
				draw_arc(c, 26.0 * k + threat.eta * 64.0 * k, 0, TAU, 56, OURS, 4.0 * k, true)
				_line(y + 88.0 * k, "按 3 格挡！", int(26 * k), OURS)
	if _left > 0.0: _line(y + 150.0 * k, _text, int(28 * k), Color(_tint, minf(_left * 3.0, 1.0)))
