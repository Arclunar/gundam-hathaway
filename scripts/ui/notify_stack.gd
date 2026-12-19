extends RefCounted
## V2-09 (ART-003 §2.9): top-right slide-in notification cards (macOS-like), screen space.
## Cards are keyed: the same state re-triggering updates the existing card instead of stacking.
const W := 780.0 / 2160.0 # sizes are specified for a 2160 px tall screen; scaled by height
const H := 128.0 / 2160.0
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
	var flash := 0.0
	var sticky := false # 12-18: stays until release(); never evicted by MAX_CARDS

var cards: Array = []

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
	var live := cards.filter(func(c): return c.out_age < 0.0)
	if live.size() > MAX_CARDS:
		var old := live.filter(func(c): return not c.sticky)
		if not old.is_empty(): old[-1].out_age = 0.0 # oldest non-sticky leaves early

## 12-18: a persistent card (mode indicator). Call every frame or on change; text updates without a flash.
func hold(key: String, kind: int, title: String, detail := "") -> void:
	for c in cards:
		if c.key == key and c.out_age < 0.0 and c.sticky:
			c.title = title
			c.detail = detail
			return
	push(key, kind, title, detail)
	cards[0].sticky = true
	cards[0].life = INF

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

func tick(delta: float) -> void:
	var y := 0.0
	for c in cards:
		c.age += delta
		c.flash = maxf(c.flash - delta, 0.0)
		if c.duration > 0.0: c.remaining = maxf(c.remaining - delta, 0.0)
		if c.out_age < 0.0 and c.age >= c.life + SLIDE_IN: c.out_age = 0.0
		if c.out_age >= 0.0: c.out_age += delta
		var want := y
		c.slot_y = lerpf(c.slot_y, want, 1.0 - exp(-delta / 0.2 * 3.0))
		if c.out_age < 0.0: y += 1.0
	cards = cards.filter(func(c): return c.out_age < SLIDE_OUT)

static func _color(kind: int) -> Color:
	match kind:
		Kind.HIT: return RED
		Kind.SABER, Kind.SLOW: return AMBER
	return PAN_INK

func draw(canvas: CanvasItem, size: Vector2) -> void:
	var s := size.y
	var w := W * s
	var h := H * s
	# A per-frame SystemFont rendered as solid blocks in game; reuse the HUD's working font.
	var title_font: Font = canvas.get("_font") if canvas.get("_font") != null else ThemeDB.fallback_font
	var body_font := title_font
	var texts := [] # PERF 12-10：卡片文字攒到所有卡片底图画完再画（卡片上下排列互不重叠），少切字形纹理
	for c in cards:
		var slide := 0.0
		var alpha := 1.0
		if c.out_age >= 0.0:
			var k: float = clampf(c.out_age / SLIDE_OUT, 0.0, 1.0)
			slide = k * k * k # ease-in cubic
			alpha = clampf((SLIDE_OUT - c.out_age) / 0.12, 0.0, 1.0)
		else:
			var k2: float = clampf(c.age / SLIDE_IN, 0.0, 1.0)
			slide = pow(1.0 - k2, 5.0) # ease-out quint
			alpha = clampf(c.age / 0.12, 0.0, 1.0)
		var x: float = size.x - RIGHT * s - w + slide * (w + RIGHT * s)
		var y: float = TOP * size.y + c.slot_y * (h + GAP * s)
		var cut := 16.0 / 2160.0 * s
		var poly := PackedVector2Array([Vector2(x + cut, y), Vector2(x + w, y), Vector2(x + w, y + h - cut), Vector2(x + w - cut, y + h), Vector2(x, y + h), Vector2(x, y + cut)])
		canvas.draw_colored_polygon(poly, Color("#10131F", 0.78 * alpha))
		var edge := 0.55 + (0.45 if c.flash > 0.0 else 0.0)
		var outline := poly.duplicate()
		outline.append(poly[0])
		canvas.draw_polyline(outline, Color(PAN_INK, edge * alpha), maxf(1.0, 2.0 / 2160.0 * s), true)
		var bar := _color(c.kind)
		canvas.draw_rect(Rect2(x, y + cut, 7.0 / 2160.0 * s, h - cut * 2.0), Color(bar, alpha))
		var icon := Vector2(x + 62.0 / 2160.0 * s, y + h * 0.5)
		var r := 22.0 / 2160.0 * s
		match c.kind:
			Kind.HIT: canvas.draw_polyline(PackedVector2Array([icon + Vector2(0, -r), icon + Vector2(r, r), icon + Vector2(-r, r), icon + Vector2(0, -r)]), Color(bar, alpha), 2.0, true)
			Kind.SABER:
				canvas.draw_line(icon + Vector2(-r, r), icon + Vector2(r, -r), Color(bar, alpha), 2.5, true)
				canvas.draw_line(icon + Vector2(-r * 0.5, -r * 0.2), icon + Vector2(r * 0.2, r * 0.5), Color(RED, alpha), 3.0, true)
			Kind.SLOW:
				for i in 3: canvas.draw_polyline(PackedVector2Array([icon + Vector2(-r, -r + i * r * 0.7), icon + Vector2(0, -r * 0.4 + i * r * 0.7), icon + Vector2(r, -r + i * r * 0.7)]), Color(bar, alpha), 2.0, true)
			_: canvas.draw_rect(Rect2(icon - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), Color(bar, alpha), false, 2.0)
		var tx := x + 118.0 / 2160.0 * s
		texts.append([title_font, Vector2(tx, y + 56.0 / 2160.0 * s), c.title, int(34.0 / 2160.0 * s), Color("#E6E8F0", alpha)])
		var detail: String = c.detail if c.detail != "" else ("剩余 %.1f s" % c.remaining if c.duration > 0.0 else "")
		if detail != "": texts.append([body_font, Vector2(tx, y + 96.0 / 2160.0 * s), detail, int(24.0 / 2160.0 * s), Color(PAN_INK, 0.75 * alpha)])
		if c.duration > 0.0:
			var ly := y + 114.0 / 2160.0 * s
			var x1 := x + w - 30.0 / 2160.0 * s
			canvas.draw_line(Vector2(tx, ly), Vector2(x1, ly), Color(PAN_INK, 0.18 * alpha), 1.0)
			canvas.draw_line(Vector2(tx, ly), Vector2(tx + (x1 - tx) * clampf(c.remaining / c.duration, 0.0, 1.0), ly), Color(bar, alpha), 2.0)
	for t in texts: canvas.draw_string(t[0], t[1], t[2], HORIZONTAL_ALIGNMENT_LEFT, w - 150.0 / 2160.0 * s, t[3], t[4])
