extends RefCounted
## V2-09 (ART-003 §2.9): top-right notification cards, screen space. 12-22 user: the console's tapered
## hexagon with its right side turned upside down (close to a parallelogram), see-through, unfolding from the centre; permanent readouts (sticky) stay on top.
## Cards are keyed: the same state re-triggering updates the existing card instead of stacking.
const Glass := preload("res://scripts/ui/xi_console_glass.gd")
const CUT := Vector3(0.94, 0.80, 0.30) # tapered_hexagon: top / bottom width, height of the widest line
const W := 670.0 / 2160.0 # sizes are specified for a 2160 px tall screen; scaled by height
const H := 142.0 / 2160.0
const GAP := 14.0 / 2160.0
const RIGHT := 96.0 / 2160.0
const TOP := 0.11
const MAX_CARDS := 4
const SLIDE_IN := 0.30
const SLIDE_OUT := 0.22
const ONE_SHOT := 2.5
const PAN_INK := Color("#C8CCDC")
const AMBER := Color("#D6B055")
const RED := Color("#C2453C")
enum Kind { INFO, HIT, SABER, SLOW }
enum Lit { NONE, ALARM, DUEL } # red and pulsing / blue with a two-sided bar
const LIT_SIZE := 1.3
const OURS := Color("#7FE3FF")
const FOE := Color("#FF6A5C")

class Card:
	var key := ""
	var kind := 0
	var title := ""
	var detail := ""
	var life := ONE_SHOT # total seconds shown (<=0: follows `remaining` callable)
	var duration := 0.0 # for the countdown line; 0 = none
	var remaining := 0.0
	var age := 0.0
	var out_age := -1.0
	var slot_y := 0.0 # animated stack position (0 = top)
	var goal_y := 0.0
	var flash := 0.0
	var gauge := -1.0 # 0..1 = a segmented bar under the text
	var mission := false # story / task notice: goes to the console screen while that one is open
	var lit := Lit.NONE # larger, filled with colour and above everything else
	var sticky := false # 12-18: stays until release(); never evicted by MAX_CARDS

var cards: Array = []
var missions_elsewhere := false # dual screen: the console shows the mission cards (xi_touch_console), this stack skips them

func push(key: String, kind: int, title: String, detail := "", duration := 0.0) -> void:
	for c in cards:
		if c.key == key and c.out_age < 0.0:
			c.title = title
			c.detail = detail
			if duration > c.remaining + 0.05 or duration <= 0.0: c.flash = 0.12 # refreshed, not a countdown tick
			c.duration = maxf(c.duration, duration)
			c.remaining = duration
			c.life = maxf(c.age, SLIDE_IN) - SLIDE_IN + (duration if duration > 0.0 else ONE_SHOT)
			return
	var card := Card.new()
	card.key = key
	card.kind = kind
	card.title = title
	card.detail = detail
	card.duration = duration
	card.remaining = duration
	card.life = duration if duration > 0.0 else ONE_SHOT
	cards.push_front(card)
	var live := cards.filter(func(c): return c.out_age < 0.0 and c.key != "minovsky" and not _hidden(c)) # the permanent readout takes no slot
	if live.size() > MAX_CARDS:
		var old := live.filter(func(c): return not c.sticky and c != card) # among held cards only, a new alarm used to push itself out
		if not old.is_empty(): old[-1].out_age = 0.0 # oldest non-sticky leaves early

func push_mission(key: String, title: String, detail := "", duration := 0.0) -> void:
	push(key, Kind.INFO, title, detail, duration)
	for c in cards: if c.key == key: c.mission = true

func _hidden(c) -> bool: return c.mission and missions_elsewhere

## What the console's message panel shows: the newest mission notice, else the newest passing notice.
func for_console() -> Card:
	for c in cards: if c.mission: return c
	for c in cards: if not c.sticky: return c
	return null

## 12-18: a persistent card (mode indicator). Call every frame or on change; text updates without a flash.
func hold(key: String, kind: int, title: String, detail := "", gauge := -1.0) -> void:
	for c in cards:
		if c.key == key and c.out_age < 0.0 and c.sticky:
			c.title = title
			c.detail = detail
			c.gauge = gauge
			c.kind = kind
			return
	push(key, kind, title, detail)
	cards[0].sticky = true
	cards[0].gauge = gauge
	cards[0].life = INF

## 12-23 user: attack warning and parry bar, lit up in the corner. Call every frame, end it with release().
func light(key: String, lit: int, title: String, detail: String, gauge: float) -> void:
	hold(key, Kind.HIT, title, detail, gauge)
	for c in cards: if c.key == key: c.lit = lit

func release(key: String) -> void:
	for c in cards:
		if c.key == key and c.sticky and c.out_age < 0.0: c.out_age = 0.0

## Map the legacy free-text notices onto card kinds.
func push_text(text: String, seconds: float) -> void:
	var kind := Kind.INFO
	if "命中" in text: kind = Kind.HIT
	elif "军刀" in text: kind = Kind.SABER
	elif "减速" in text: kind = Kind.SLOW
	push("text:" + text, kind, text, "", 0.0 if seconds <= ONE_SHOT else seconds)

## PERF: a drawn stack costs ~1.7 ms (smooth outlines, text); every frame only while a card moves, else 15 Hz.
var _redraw_in := 0.0
func wants_redraw(delta: float) -> bool:
	_redraw_in -= delta
	if _redraw_in > 0.0 and not cards.any(func(c): return c.age < SLIDE_IN + 0.05 or c.out_age >= 0.0 or c.flash > 0.0 or absf(c.slot_y - c.goal_y) > 0.01): return false
	_redraw_in = 1.0 / 15.0
	return true

func tick(delta: float) -> void:
	var y := 0.0
	var order := cards.filter(func(c): return c.lit != Lit.NONE)
	order += cards.filter(func(c): return c.sticky and c.key == "minovsky") # the particle readout owns the corner
	order += cards.filter(func(c): return c.sticky and c.key != "minovsky" and c.lit == Lit.NONE)
	order += cards.filter(func(c): return not c.sticky)
	for c in order.filter(_hidden) + order.filter(func(c): return not _hidden(c)):
		c.age += delta
		c.flash = maxf(c.flash - delta, 0.0)
		if c.duration > 0.0: c.remaining = maxf(c.remaining - delta, 0.0)
		if c.out_age < 0.0 and c.age >= c.life + SLIDE_IN: c.out_age = 0.0
		if c.out_age >= 0.0: c.out_age += delta
		c.goal_y = y
		c.slot_y = lerpf(c.slot_y, y, 1.0 - exp(-delta / 0.2 * 3.0))
		if c.out_age < 0.0 and not _hidden(c): y += LIT_SIZE if c.lit != Lit.NONE else 1.0
	cards = cards.filter(func(c): return c.out_age < SLIDE_OUT)

static func _color(kind: int) -> Color:
	match kind:
		Kind.HIT: return RED
		Kind.SABER, Kind.SLOW: return AMBER
	return PAN_INK

## One console facet: double rim and violet glints on the upper shoulders (same recipe as xi_console_v2._facet).
static func facet(canvas: CanvasItem, center: Vector2, half: Vector2, cut: Vector3, alpha: float, px: float, flash := 0.0, slanted := false, fill := 0.86, body := Color(0.03, 0.04, 0.10)) -> void:
	var rim := Glass.tapered_hexagon(center, half, cut)
	var inset := Glass.tapered_hexagon(center, half - Vector2(7, 6) * px, cut)
	if slanted: # points 2, 3, 4 are the right side, top to bottom
		for p in [rim, inset]:
			var top: Vector2 = p[2]
			p[2] = Vector2(p[4].x, top.y)
			p[4] = Vector2(top.x, 2.0 * center.y - top.y)
			p[3].y = 2.0 * center.y - p[3].y
	canvas.draw_colored_polygon(rim, Color(body, fill * alpha))
	rim.append(rim[0])
	inset.append(inset[0])
	canvas.draw_polyline(rim, Color(0.43, 0.46, 0.68, 0.85 * alpha).lerp(Color(0.86, 0.90, 1.0, alpha), flash), maxf(1.0, 1.9 * px), true)
	canvas.draw_polyline(inset, Color(0.27, 0.30, 0.5, 0.95 * alpha), maxf(1.0, 1.4 * px), true)
	for i in [0, 3]:
		var b := inset[1 if i == 0 else (4 if slanted else 2)]
		var glint := PackedVector2Array([inset[i].lerp(b, 0.16), b, b + Vector2((1 if i == 0 else -1) * half.x * 0.16, 0)])
		canvas.draw_polyline(glint, Color(0.36, 0.32, 0.62, 0.38 * alpha), 8.0 * px, true)
		canvas.draw_polyline(glint, Color(0.54, 0.52, 0.85, 0.74 * alpha), 2.6 * px, true)

func draw(canvas: CanvasItem, size: Vector2, hud_font: Font = null) -> void:
	var s := size.y
	# A per-frame SystemFont rendered as solid blocks in game; reuse the HUD's working font.
	var font: Font = hud_font if hud_font != null else ThemeDB.fallback_font
	var texts := [] # PERF 12-10：卡片文字攒到所有卡片底图画完再画（卡片上下排列互不重叠），少切字形纹理
	for c in cards:
		if _hidden(c): continue
		var z: float = LIT_SIZE if c.lit != Lit.NONE else 1.0
		var w := W * s * z
		var h := H * s * z
		var px := s / 2160.0 * z
		var open := 1.0
		var alpha := 1.0
		if c.out_age >= 0.0:
			var k: float = clampf(c.out_age / SLIDE_OUT, 0.0, 1.0)
			open = 1.0 - k * k
			alpha = clampf((SLIDE_OUT - c.out_age) / 0.12, 0.0, 1.0)
		else:
			open = 1.0 - pow(1.0 - clampf(c.age / SLIDE_IN, 0.0, 1.0), 4.0)
			alpha = clampf(c.age / 0.12, 0.0, 1.0)
		var center := Vector2(size.x - RIGHT * s - w * 0.5, TOP * size.y + c.slot_y * (H + GAP) * s + h * 0.5)
		var half := Vector2(w * 0.5 * lerpf(0.25, 1.0, open), h * 0.5)
		if c.lit == Lit.DUEL: facet(canvas, center, half, CUT, alpha, px * 1.4, 1.0, true, 0.88, Color(0.04, 0.17, 0.34).lerp(Color(0.70, 0.09, 0.06), (1.0 - smoothstep(0.15, 0.42, c.gauge)) * (0.75 + 0.25 * sin(c.age * 14.0)) if c.gauge >= 0.0 else 0.0)) # reddens while losing
		elif c.lit == Lit.ALARM:
			var pulse := 0.5 + 0.5 * sin(c.age * 14.0)
			facet(canvas, center, half, CUT, alpha, px * 1.4, 1.0, true, 0.62 + 0.33 * pulse, Color(0.62, 0.07, 0.05).lerp(Color(0.95, 0.20, 0.12), pulse))
		else: facet(canvas, center, half, CUT, alpha, px * 1.4, 1.0 if c.flash > 0.0 else 0.0, true, 0.45)
		var ink := Color(Color.WHITE if c.lit != Lit.NONE else _color(c.kind), alpha)
		for side in [-1.0, 1.0]: # status lamps on the shoulders carry the kind: red hit, amber limit, grey info
			var at := center + Vector2(side * half.x * 0.91, side * h * (0.5 - CUT.z))
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-5, 0) * px, at + Vector2(0, -13) * px, at + Vector2(5, 0) * px, at + Vector2(0, 13) * px]), ink)
		if open < 0.6: continue # text once it has unfolded
		var detail: String = c.detail if c.detail != "" else ("剩余 %.1f s" % c.remaining if c.duration > 0.0 else "")
		var bar: bool = c.duration > 0.0 or c.gauge >= 0.0
		var rows := center.y + (0.0 if detail != "" else 12.0 * px) - (7.0 * px if bar else 0.0)
		texts.append([Vector2(center.x, rows - 10.0 * px), c.title, 33.0 * px, Color("#E6E8F0", alpha), w * 0.82])
		if detail != "": texts.append([Vector2(center.x, rows + 28.0 * px), detail, 24.0 * px, Color(Color.WHITE, alpha) if c.lit != Lit.NONE else Color("#B8CAFF", 0.85 * alpha), w * 0.82])
		var by := center.y + 48.0 * px
		if c.gauge >= 0.0 and c.lit == Lit.DUEL: # ours pushes from the left, theirs from the right
			var box := Rect2(center.x - w * 0.36, by - 8.0 * px, w * 0.72, 15.0 * px)
			canvas.draw_rect(box, Color(FOE, alpha))
			canvas.draw_rect(Rect2(box.position, Vector2(box.size.x * c.gauge, box.size.y)), Color(OURS, alpha))
			canvas.draw_rect(Rect2(box.position + Vector2(box.size.x * c.gauge - 2.5 * px, -5.0 * px), Vector2(5.0 * px, box.size.y + 10.0 * px)), Color(Color.WHITE, alpha))
		elif c.gauge >= 0.0:
			var n := 16
			var step := w * 0.62 / n
			for i in n:
				var cell := Rect2(center.x + (i - n * 0.5) * step, by - 5.0 * px, step * 0.72, 9.0 * px)
				canvas.draw_rect(cell, Color(ink if float(i) + 0.5 < c.gauge * n else Color("#30355D"), alpha))
		elif c.duration > 0.0:
			var reach := w * 0.31
			canvas.draw_line(Vector2(center.x - reach, by), Vector2(center.x + reach, by), Color(PAN_INK, 0.18 * alpha), 1.0)
			var left: float = reach * clampf(c.remaining / c.duration, 0.0, 1.0) # drains toward the centre line
			canvas.draw_line(Vector2(center.x - left, by), Vector2(center.x + left, by), ink, 2.0)
	for t in texts:
		var fs := int(t[2])
		while fs > 9 and font.get_string_size(t[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > t[4]: fs -= 1
		canvas.draw_string(font, t[0] - Vector2(t[4] * 0.5, 0), t[1], HORIZONTAL_ALIGNMENT_CENTER, t[4], fs, t[3])
