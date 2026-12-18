extends RefCounted
## ART-003 §2.11 (D7 data): beam-rifle block — mode tabs, particle magazine, AUTO heat bar + overheat hatch,
## CHARGE two-notch bar. Geometry = art003_gen.py weapon_block(), in 4K px, drawn at scale f with top-left `o`.
const W := 760.0
const H := 240.0
const INK := Color("#C8CCDC")
const DIM := Color("#6E7396")
const PINK := Color("#7DF29A")  # R7-F: beam accent follows the Xi beam (green); name kept for the call sites
const AMBER := Color("#D6B055")
const RED := Color("#C2453C")
const PLATE := Color("#10131F")
const OFF := Color("#2A2E44")

## PERF 12-11: the block costs ~400 draw calls a frame, so it is rendered into a transparent SubViewport and only
## redrawn when its visible state changes; the HUD shows the texture with premultiplied blending (same pixels).
## The sprite is a child of the HUD, so it sits on top of HUD items drawn after weapons() (none overlap it today).
const PAD := 8.0
static func draw_cached(h: Control, font: Font, o: Vector2, f: float, combat) -> void:
	var vp: SubViewport = h.get_node_or_null("WBlockCache")
	var spr: Sprite2D = h.get_node_or_null("WBlockSprite")
	if vp == null:
		vp = SubViewport.new()
		vp.name = "WBlockCache"
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var canvas := Node2D.new()
		canvas.draw.connect(_draw_args.bind(canvas))
		vp.add_child(canvas)
		h.add_child(vp)
		spr = Sprite2D.new()
		spr.name = "WBlockSprite"
		spr.centered = false
		spr.texture = vp.get_texture()
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA # the viewport stores premultiplied colour
		spr.material = m
		h.add_child(spr)
	var base := o.floor() - Vector2(PAD, PAD)
	var inner := o - base # keep the sub-pixel offset so text lands on the same pixels as a direct draw
	vp.size = Vector2i(ceili(W * f + PAD * 2.0 + 1.0), ceili(H * f + PAD * 2.0 + 1.0))
	var now := Time.get_ticks_msec() / 1000.0
	var reloading: bool = combat.state == combat.State.RELOADING
	var prog: float = 1.0 - combat.reload_left / maxf(combat.reload_seconds, 0.001) if reloading else 0.0
	var c: float = clampf(combat.charge, 0.0, 1.0)
	var sig := [font, inner, f, combat.mode, combat.MODE_NAMES.size(), combat.capacity, combat.ammo, reloading, int(prog * combat.capacity),
		roundi(combat.heat * 20.0), combat.overheated, combat.overheated and fmod(now, 0.2) < 0.1,
		roundi((W - 126) * c * f), roundi(sin(now * TAU * 2.0) * 4.0) if c >= 1.0 else 0, vp.size]
	if vp.get_meta("sig", []) != sig:
		vp.set_meta("sig", sig)
		vp.set_meta("args", [font, inner, f, combat])
		vp.get_child(0).queue_redraw()
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	spr.position = base
	spr.visible = true

static func _draw_args(canvas: Node2D) -> void:
	var a: Array = canvas.get_parent().get_meta("args", [])
	if a.size() == 4 and is_instance_valid(a[3]): draw(canvas, a[0], a[1], a[2], a[3])

static func draw(ci: CanvasItem, font: Font, o: Vector2, f: float, combat) -> void:
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * f
	var poly := func(pts: Array, col: Color, w: float, fill := Color(0, 0, 0, 0)) -> void:
		var a := PackedVector2Array()
		for q in pts: a.append(P.call(q.x, q.y))
		if fill.a > 0.0: ci.draw_colored_polygon(a, fill)
		if w > 0.0:
			a.append(a[0])
			ci.draw_polyline(a, col, maxf(1.0, w * f), true)
	var txt := func(x: float, y: float, s: String, px: float, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
		var fs := maxi(10, roundi(px * f))
		var at: Vector2 = P.call(x, y)
		if align == HORIZONTAL_ALIGNMENT_RIGHT: at.x -= font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		elif align == HORIZONTAL_ALIGNMENT_CENTER: at.x -= font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5
		ci.draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(PLATE, 0.8))
		ci.draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	var now := Time.get_ticks_msec() / 1000.0
	poly.call([Vector2(0, 0), Vector2(W - 20, 0), Vector2(W, 20), Vector2(W, H), Vector2(20, H), Vector2(0, H - 20)], Color(INK, 0.5), 2, Color(PLATE, 0.7))
	txt.call(24, 40, "BEAM RIFLE", 22, Color(INK, 0.8))
	var mode: int = combat.mode
	var modes: Array = combat.WHEEL_MODES # 12-18 user: BURST / AUTO (the charge mode) / STREAM (programmer)
	var n: int = modes.size()
	var sx := 172.0 if n <= 3 else 140.0 # 12-11 user: 4 modes were too cramped -> row starts earlier, uses the panel width
	var x0 := 230.0 if n <= 3 else 186.0 # clear of the "BEAM RIFLE" title (artist 12-11: BURST overlapped it)
	for i in n:
		var x := x0 + i * sx
		var on: bool = modes[i] == mode
		poly.call([Vector2(x + 14, 14), Vector2(x + sx - 22, 14), Vector2(x + sx - 8, 36), Vector2(x + sx - 22, 58), Vector2(x + 14, 58), Vector2(x, 36)],
			Color(INK, 0.95) if on else Color(DIM, 0.6), 3 if on else 2, Color("#2A2E44", 0.85) if on else Color(PLATE, 0.85))
		if on: ci.draw_line(P.call(x + 22, 52), P.call(x + sx - 30, 52), Color(PINK, 0.9), maxf(1.0, 4 * f))
		txt.call(x + (sx - 8) * 0.5, 44, combat.MODE_NAMES[modes[i]], 20 if n > 3 else 22, Color(INK, 1.0 if on else 0.55), HORIZONTAL_ALIGNMENT_CENTER)
	# magazine: one slanted capsule per energy unit; while reloading fill left to right, the filling cell is half
	var cap: int = combat.capacity
	var reloading: bool = combat.state == combat.State.RELOADING
	var prog: float = 1.0 - combat.reload_left / maxf(combat.reload_seconds, 0.001) if reloading else 0.0
	txt.call(24, 112, "MAG", 20, Color(INK, 0.7))
	var step := minf(42.0, 440.0 / maxf(cap, 1))
	for k in cap:
		var x := 96.0 + k * step
		var st := ("full" if k < int(prog * cap) else ("refill" if k == int(prog * cap) else "empty")) if reloading else ("full" if k < combat.ammo else "empty")
		var q := step / 42.0  # cells narrow with the spacing so large magazines stay separated
		var cell := [Vector2(x + 10 * q, 76), Vector2(x + 34 * q, 76), Vector2(x + 24 * q, 126), Vector2(x, 126)]
		if st == "full":
			poly.call(cell, Color(PINK, 0.95), 2, Color(PINK, 0.55))
			if q > 0.6: ci.draw_circle(P.call(x + 17 * q, 101), maxf(1.0, 4 * f), Color("#F0FFF4"))
		else:
			poly.call(cell, Color(INK, 0.6 if st == "refill" else 0.4), 2)
			if st == "refill": poly.call([Vector2(x + 5 * q, 101), Vector2(x + 29 * q, 101), Vector2(x + 24 * q, 126), Vector2(x, 126)], PINK, 0, Color(PINK, 0.4))
	if reloading: txt.call(W - 24, 116, "RELOAD", 28, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	else: txt.call(W - 24, 116, "%d/%d" % [combat.ammo, cap], 40, RED if combat.ammo == 0 else AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	var y := 168.0
	if mode == combat.Mode.CHARGE:
		txt.call(24, y + 20, "CHG", 20, Color(INK, 0.7))
		poly.call([Vector2(96, y), Vector2(W - 24, y), Vector2(W - 24, y + 26), Vector2(96, y + 26)], Color(INK, 0.6), 2)
		var c: float = clampf(combat.charge, 0.0, 1.0)
		var col := Color(1, 1, 1, 0.925 + 0.075 * sin(now * TAU * 2.0)) if c >= 1.0 else Color(PINK, 0.85)  # full: 2 Hz breathing
		if c > 0.0: ci.draw_rect(Rect2(P.call(99, y + 3), Vector2((W - 126) * c, 20) * f), col)
		for t in [1.0 / 3.0, 2.0 / 3.0]:  # 1/3 = minimum release, 2/3 = boosted
			var x: float = 96.0 + (W - 120.0) * t
			ci.draw_line(P.call(x, y - 8), P.call(x, y + 34), Color(INK, 0.8), maxf(1.0, 2.5 * f))
	else:
		txt.call(24, y + 20, "HEAT", 20, Color(INK, 0.7 if mode in [combat.Mode.AUTO, combat.Mode.STREAM] else 0.35))
		var over: bool = combat.overheated
		var blink: bool = over and fmod(now, 0.2) < 0.1
		for k in 20:
			var lit: bool = k < roundi(combat.heat * 20.0)
			var fill := Color(RED if k >= 15 else AMBER, 0.95) if lit else Color(OFF, 0.6)
			if over: fill = Color(RED, 0.55 if blink else 0.95)
			ci.draw_rect(Rect2(P.call(110 + k * 30, y), Vector2(22, 26) * f), fill)
		if over:
			for k in range(0, 600, 26): ci.draw_line(P.call(110 + k, y + 26), P.call(130 + k, y), Color(PLATE, 0.8), maxf(1.0, 4 * f))
			txt.call(W / 2 + 40, y + 62, "OVERHEAT — VENTING", 22, RED, HORIZONTAL_ALIGNMENT_CENTER)
