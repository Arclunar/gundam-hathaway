extends RefCounted
## V2-12 (ART-003 §2.3 / §2.8b, ART-005): Xi Simulation target markers, semi-auto lock frame + tag,
## missile triangles, Y reticle, muzzle reticle and spread circle. All PNG 1x are 4K-native px,
## drawn at size.y / 2160. Labels are drawn live on the *_blank textures (never faked: UNKNOWN until identified).
const DIR := "res://assets/ui/simulation/"
## name -> [file, anchor x, anchor y, viewBox width] (anchor in viewBox units = the SVG translate()).
const ART := {
	"far": ["panorama/markers/target_far_blank.png", 120, 90, 260],
	"hover": ["panorama/markers/target_hover_blank.png", 140, 100, 300],
	"selected": ["panorama/markers/target_selected_blank.png", 310, 290, 620],
	"locked": ["panorama/markers/target_locked_blank.png", 310, 290, 620],
	"msl": ["panorama/markers/missile_detected.png", 110, 170, 380], # 12-10：锚点 = 后边中点（电影里导弹光点在三角形后边上，尖端朝飞行方向）
	"msl_tracked": ["panorama/markers/missile_tracked_blank.png", 110, 170, 380],
	"frame_search": ["hud/lock/lock_frame_search.png", 470, 500, 940],
	"frame_locked": ["hud/lock/lock_frame_locked.png", 470, 500, 940],
	"tag": ["hud/lock/lock_tag_blank.png", 150, 110, 480],
	"y": ["hud/aim/reticle_y_normal.png", 500, 470, 1000],
	"y_on": ["hud/aim/reticle_y_on_target.png", 500, 470, 1000],
	"y3d": ["hud/aim/reticle_y_3d_normal.png", 500, 470, 1000],
	"y3d_on": ["hud/aim/reticle_y_3d_on_target.png", 500, 470, 1000],
	"muzzle": ["hud/aim/reticle_muzzle_normal.png", 55, 34, 110],
	"muzzle_limit": ["hud/aim/reticle_muzzle_limit.png", 55, 34, 110],
	"spread": ["hud/aim/spread_circle.png", 150, 150, 300],
	"spread_hit": ["hud/aim/spread_circle_hit.png", 150, 150, 300],
}
const LABEL := Color("#C8906C")
const INK := Color("#C8CCDC")
const Y_SCALE := 0.3          # §2.8b; 12-23 user: smaller (was 0.5)
const MARKER_HALF_4K := 45.0  # target_far triangle half width (80 units at 55.8%), hover hit box
const SPREAD_TEX_R := 120.0
static var _cache := {}
static var zoom := 1.0 # VR draws the marks on a wider picture: keeps their size to the eye (vr_marks.gd)
static var _locked_ms := -100000
static var _was_locked := false

static func tex(name: String) -> Texture2D:
	if not _cache.has(name): _cache[name] = load(DIR + ART[name][0])
	return _cache[name]

## Draw art `name` with its anchor at `at`; k = extra scale on top of the 4K -> screen factor.
static func put(ci: CanvasItem, name: String, at: Vector2, f: float, k := 1.0, rot := 0.0, alpha := 1.0, tint := Color.WHITE) -> void:
	var t := tex(name)
	if t == null: return
	var a: Array = ART[name]
	var anchor := Vector2(a[1], a[2]) * (t.get_width() / float(a[3]))
	ci.draw_set_transform(at, rot, Vector2.ONE * f * k)
	ci.draw_texture(t, -anchor, Color(tint, alpha))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)

## Where the thing is drawn in this frame: with physics interpolation (VR) up to a tick behind its position.
static func drawn(n: Node3D) -> Vector3:
	return n.get_global_transform_interpolated().origin

static func dist_text(m: float) -> String:
	return "%.1f km" % (m / 1000.0) if m >= 1000.0 else "%d m" % roundi(m)

## The tracked hostile whose marker box contains the screen point (the reticle), else null.
static func hovered(camera: Camera3D, player, at: Vector2, f: float):
	if player.get("targeting") == null: return null
	for key in player.targeting.tracks:
		var u = player.targeting.tracks[key].unit.get_ref()
		if u == null or not u.alive or camera.is_position_behind(drawn(u)): continue
		var d := (camera.unproject_position(drawn(u)) - at).abs()
		if maxf(d.x, d.y) <= MARKER_HALF_4K * f: return u
	return null

static func desired_px(camera: Camera3D, player) -> Vector2:
	if camera.is_position_behind(player.desired_aim_point): return Vector2.INF
	return camera.unproject_position(player.desired_aim_point)

# Per HUD, in logical canvas pixels. Keep a slot relative to the moving
# marker instead of smoothing in screen coordinates through another label.
class LabelLayout:
	var boxes: Array[Rect2] = []
	var avoid: Array[Rect2] = []
	var _slots := {}
	var _previous := {}

	func begin() -> void:
		boxes.clear()
		avoid.clear()
		_previous = _slots
		_slots = {}

	func _clear(rect: Rect2, clearance := 0.0) -> bool:
		var padded := rect.grow(clearance)
		for used in boxes:
			if padded.intersects(used): return false
		for used in avoid:
			if rect.intersects(used): return false
		return true

	func reserve(key: int, anchor: Vector2, preferred: Vector2, extent: Vector2, screen: Vector2) -> Rect2:
		var size := extent.ceil() + Vector2(8,6)
		var limit := screen - size - Vector2(3,3)
		if limit.x < 3.0 or limit.y < 3.0: return Rect2()
		var base := (preferred - Vector2(4,3)).clamp(Vector2(3,3),limit)
		var left := clampf(2.0*anchor.x - preferred.x - size.x, 3.0, limit.x)
		var prior: int = _previous.get(key,0)
		# Release a displaced slot once the home row has extra clearance
		# between labels. Never pin a callout more than two rows away.
		if prior >= 10 or (prior != 0 and _clear(Rect2(base,size),size.y*0.45)):
			prior = 0
		var stride := size.y + 2.0
		for attempt in range(-1, 4*(boxes.size()+avoid.size()+1)):
			var slot := prior if attempt == -1 else attempt
			if attempt >= 0 and slot == prior: continue
			var row := floori((slot+2)/4.0) * (-1 if slot%4>=2 else 1)
			var pos := Vector2(base.x if slot%2==0 else left,base.y+row*stride)
			if pos.y < 3.0 or pos.y > limit.y: continue
			var rect := Rect2(pos,size)
			if _clear(rect):
				boxes.append(rect)
				_slots[key] = slot
				return rect
		# A very dense group near an edge may exhaust both adjacent columns.
		for y in range(3,int(limit.y)+1,int(stride)):
			for x in range(3,int(limit.x)+1,int(size.x)+2):
				var rect := Rect2(Vector2(x,y),size)
				if _clear(rect):
					boxes.append(rect)
					return rect
		return Rect2()

static func _label(h, key:int, anchor:Vector2, offset:Vector2, text:String, fs:int, color:Color, second:="") -> void:
	var font:Font=h._font
	var extent:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs)
	var line:=ceilf(maxf(extent.y,fs*1.2))
	if not second.is_empty():
		extent.x=maxf(extent.x,font.get_string_size(second,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x)
		extent.y+=line
	var ascent:=Vector2(0,font.get_ascent(fs))
	var box:Rect2=h.marker_layout.reserve(key,anchor,anchor+offset-ascent,extent,h.size)
	if not box.has_area(): return
	var pos:=box.position+Vector2(4,3)+ascent
	if (pos-anchor-offset).length_squared()>fs*fs:
		var edge:=anchor.clamp(box.position,box.end)
		var dir:=anchor.direction_to(edge)
		if edge.distance_to(anchor)>fs:
			h.draw_line(anchor+dir*fs,edge,Color(color,0.42),1.0,true)
	h._text(pos,text,fs,color)
	if not second.is_empty(): h._text(pos+Vector2(0,line),second,fs,Color(INK,0.85))

## hud._draw_target() for the Simulation player: every track gets a marker; the lock target adds frame + tag.
static func targets(h) -> void:
	var p = h.player
	var f: float = h.size.y / 2160.0 * zoom
	var lock = h.lock
	var tgt = lock.target if lock != null and is_instance_valid(lock.target) and lock.target.alive else null
	var locked: bool = tgt != null and lock.locked
	# D8: the semi-auto frame only exists in semi-auto (C); snapped = search, assist_locked = locked.
	var semi: bool = p.has_method("semi_auto") and p.semi_auto()
	var assist_locked: bool = semi and p.assist_locked
	if assist_locked and not _was_locked: _locked_ms = Time.get_ticks_msec()
	_was_locked = assist_locked
	var reticle := desired_px(h.camera, p)
	var hover = hovered(h.camera, p, reticle, f) if reticle.is_finite() else null
	var fs := maxi(12, roundi(17.0 * f * 2.0))
	var layout: LabelLayout = h.marker_layout
	if not h.uses_third_person_hud() and h._compact_cockpit():
		for panel: Rect2 in h._cockpit_readouts.readout_layout(h).values():
			layout.avoid.append(panel.grow(3.0))
	if reticle.is_finite():
		var safe := Vector2.ONE * (60.0 * f)
		layout.avoid.append(Rect2(reticle-safe, safe*2.0))
	# Project once and reserve all triangle centres before laying out names.
	var projected := []
	var half := Vector2.ONE * MARKER_HALF_4K * f
	var screen: Rect2 = Rect2(Vector2.ZERO, h.size)
	if p.get("targeting") != null:
		for key in p.targeting.tracks:
			var tr: Dictionary = p.targeting.tracks[key]
			var u = tr.unit.get_ref()
			if u == null or not u.alive or not h._visible(drawn(u)): continue
			var at: Vector2 = h._project(drawn(u))
			if not screen.has_point(at): continue
			layout.avoid.append(Rect2(at-half, half*2.0))
			if u == tgt: continue
			put(h, "hover" if u == hover else "far", at, f)
			projected.append([tr,at])
		if p.targeting.all_round: _unseen(h, p, tgt, layout, half, f, fs)
	_primary(h,p,tgt,locked,semi,assist_locked,f,fs)
	for item in projected:
		var tr: Dictionary = item[0]
		var tid := int(tr.get("id", 0))
		var label: String = ("MS-%02d" if tr.identified else "UNKNOWN-%02d") % tid
		_label(h, tid, item[1], Vector2(58, 50) * f, "%s  %s" % [label, dist_text(tr.get("distance", 0.0))], fs, Color(LABEL, 0.9))
	ships(h, p, f, fs)
	allies(h, p, f, fs)
	objectives(h, p, f, fs)

## 12-26 user, VR: no enemy without a marker. Those the sensors do not hold (cloud, building, particles, smoke) are
## faint and without a number; weapons and the lock know nothing of them.
static func _unseen(h, p, tgt, layout: LabelLayout, half: Vector2, f: float, fs: int) -> void:
	for u in Game.live_hostiles_of(p):
		if u == tgt or p.targeting.tracks.has(u.get_instance_id()) or not u.can_process() or not h._visible(drawn(u)): continue
		var at: Vector2 = h._project(drawn(u))
		if not Rect2(Vector2.ZERO, h.size).has_point(at): continue
		layout.avoid.append(Rect2(at - half, half * 2.0))
		put(h, "far", at, f, 1.0, 0.0, 0.5)
		_label(h, 8000 + u.get_instance_id() % 100000, at, Vector2(58, 50) * f, "NO SIGNAL  " + dist_text(p.global_position.distance_to(u.global_position)), fs, Color(LABEL, 0.5))

## 12-21 user: surface ships on the panoramic screen - a hull-and-mast symbol (not the MS triangle), amber hostile /
## blue friendly / grey civilian, with hull integrity. Ships join the group "cockpit_ship_contacts" (immersive
## battlefield); sight follows the same rules as MS tracks (clouds, Minovsky density, smoke).
const SHIP_GROUP := &"cockpit_ship_contacts"
const SHIP_RANGE_M := 20000.0
const CIVIL_RANGE_M := 4000.0
## 12-22 immersive city story: mission objective (a building) - gold diamond + name + distance, always shown.
## None of them in view: a gold arrow points to the nearest one (it can be behind you). Meta "always_cue" (the two
## places of a choice): an arrow whenever that one is out of view.
const OBJECTIVE_GROUP := &"cockpit_objective"
static func objectives(h, p, f: float, fs: int) -> void:
	if not is_instance_valid(p): return
	var screen := Rect2(Vector2.ZERO, h.size)
	var seen := false
	var nearest = null
	var nearest_m := INF
	for c in h.get_tree().get_nodes_in_group(OBJECTIVE_GROUP):
		if not is_instance_valid(c) or not c.alive: continue
		var top: Vector3 = c.global_position + Vector3.UP * float(c.get_meta(&"marker_height", 30.0))
		var at: Vector2 = h._project(top)
		if not h._visible(top) or not screen.has_point(at):
			var m: float = p.global_position.distance_to(top)
			if c.has_meta(&"always_cue"): _objective_cue(h, c, m, f, fs)
			elif m < nearest_m:
				nearest_m = m
				nearest = c
			continue
		seen = true
		var col := Color(1.0, 0.85, 0.35, 0.95)
		var r := 14.0 * f * 2.0
		var dia := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0), at + Vector2(0, -r)])
		h.draw_polyline(dia, Color(0, 0, 0, 0.5), 4.0 * f * 2.0, true)
		h.draw_polyline(dia, col, 1.8 * f * 2.0, true)
		var text := "%s  %s" % [str(c.get_meta(&"contact_name", "目标")), dist_text(p.global_position.distance_to(top))]
		_label(h, 6000 + c.get_instance_id() % 100000, at, Vector2(r + 20.0 * f, 0.0), text, fs, col)
	if not seen and nearest != null: _objective_cue(h, nearest, nearest_m, f, fs)

static func _objective_cue(h, c, dist: float, f: float, fs: int) -> void:
	var to: Vector3 = c.global_position + Vector3.UP * float(c.get_meta(&"marker_height", 30.0))
	var local: Vector3 = h.camera.global_basis.inverse() * h.camera.global_position.direction_to(to)
	var dir := Vector2(local.x, -local.y)
	dir = dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var tip: Vector2 = h.size * 0.5 + dir * h.size.y * 0.31 * zoom # inside the red lock-target cue
	var side := dir.orthogonal()
	var s := 2.0 * f
	var tri := PackedVector2Array([tip, tip - dir * 34.0 * s + side * 17.0 * s, tip - dir * 24.0 * s, tip - dir * 34.0 * s - side * 17.0 * s])
	var col := Color(1.0, 0.85, 0.35, 0.95)
	h.draw_colored_polygon(tri, col)
	tri.append(tri[0])
	h.draw_polyline(tri, Color(0, 0, 0, 0.6), 1.5 * s, true)
	_label(h, 6000 + c.get_instance_id() % 100000, tip - dir * 17.0 * s, Vector2(26.0 * s, 0.0), "%s  %s" % [str(c.get_meta(&"contact_name", "目标")), dist_text(dist)], fs, col)

## 12-22: friendly suits (the story's Messers) - the friendly ships' blue, a chevron, hull and distance.
static func allies(h, p, f: float, fs: int) -> void:
	if not p is FlightBody: return
	for u in Game.live_allies_of(p):
		if not is_instance_valid(u) or not u.visible or not h._visible(drawn(u)): continue
		var at: Vector2 = h._project(drawn(u)) - Vector2(0.0, 40.0 * f)
		if not Rect2(Vector2.ZERO, h.size).has_point(at): continue
		var col := Color(0.5, 0.82, 1.0, 0.95)
		var r := 13.0 * f * 2.0
		var v := PackedVector2Array([at + Vector2(-r, -r * 0.7), at, at + Vector2(r, -r * 0.7)])
		h.draw_polyline(v, Color(0, 0, 0, 0.5), 5.0 * f * 2.0, true)
		h.draw_polyline(v, col, 2.4 * f * 2.0, true)
		_label(h, 7000 + u.get_instance_id() % 100000, at, Vector2(r + 14.0 * f, -r), "%s  %d%%  %s" % [u.display_name, roundi(u.hp_ratio() * 100.0), dist_text(p.global_position.distance_to(u.global_position))], fs, col)

static func ships(h, p, f: float, fs: int) -> void:
	var contacts: Array = h.get_tree().get_nodes_in_group(SHIP_GROUP)
	if contacts.is_empty() or not is_instance_valid(p): return
	var screen := Rect2(Vector2.ZERO, h.size)
	var smoke := preload("res://scripts/combat/smoke_screen.gd")
	for c in contacts:
		if not is_instance_valid(c) or not c.alive: continue
		var civil: bool = c.civilian
		var top: Vector3 = c.global_position + Vector3.UP * (6.0 if civil else 30.0)
		var dist: float = p.global_position.distance_to(top)
		if dist > (CIVIL_RANGE_M if civil else SHIP_RANGE_M) or not h._visible(top): continue
		if smoke.blocks(p.global_position, top): continue
		var at: Vector2 = h._project(top)
		if not screen.has_point(at): continue
		var col := Color(0.72, 0.74, 0.76, 0.75) if civil else (Color(1.0, 0.66, 0.32, 0.95) if c.is_hostile_to(p) else Color(0.5, 0.82, 1.0, 0.95))
		var w := (22.0 if civil else 46.0) * f * 2.0
		var hh := w * 0.32
		var hull := PackedVector2Array([at + Vector2(-w, 0), at + Vector2(w, 0), at + Vector2(w * 0.72, hh), at + Vector2(-w * 0.72, hh), at + Vector2(-w, 0)])
		h.draw_polyline(hull, Color(0, 0, 0, 0.45 * col.a), 4.0 * f * 2.0, true)
		h.draw_polyline(hull, col, 1.6 * f * 2.0, true)
		if not civil:
			h.draw_line(at, at + Vector2(0, -hh * 1.6), col, 1.6 * f * 2.0, true) # mast
			h.draw_line(at + Vector2(-w * 0.3, -hh * 0.9), at + Vector2(w * 0.3, -hh * 0.9), col, 1.2 * f * 2.0, true)
		var name: String = str(c.get_meta(&"contact_name", "SHIP"))
		var text := name if civil else "%s  %d%%" % [name, roundi(100.0 * c.hp / maxf(c.max_hp, 1.0))]
		_label(h, 5000 + c.get_instance_id() % 100000, at, Vector2(w / f * 0.5 + 20.0, 36.0) * f, "%s  %s" % [text, dist_text(dist)], fs, col)

static func _primary(h,p,tgt,locked:bool,semi:bool,assist_locked:bool,f:float,fs:int) -> void:
	if tgt == null: return
	var at:Vector2 = h._project(drawn(tgt)) if h._visible(drawn(tgt)) else Vector2.INF
	if not Rect2(Vector2.ZERO,h.size).has_point(at):
		_direction_cue(h,drawn(tgt),locked)
		return
	put(h, "locked" if locked else "selected", at, f)
	var name := "UNKNOWN"
	if p.get("targeting") != null:
		for key in p.targeting.tracks:
			var tr: Dictionary = p.targeting.tracks[key]
			if tr.unit.get_ref() == tgt:
				var tid := int(tr.get("id", 0))
				name = ("MS-%02d %s" % [tid, str(tgt.display_name)]) if tr.identified else ("UNKNOWN-%02d" % tid)
				break
	var dist_str := dist_text(h.lock.range_to_target())
	if not semi:
		_label(h, -1, at, Vector2(55, 70) * f, "%s  %s" % [name, dist_str], fs, Color(LABEL, 0.95))
		return
	# Lock frame: 4x the marker (~89 px@4K) clamped to 400-920 px -> 400 px; locks in from 1.25x over 180 ms.
	var k := 400.0 / 920.0
	if assist_locked:
		var t := clampf((Time.get_ticks_msec() - _locked_ms) / 180.0, 0.0, 1.0)
		k *= lerpf(1.25, 1.0, 1.0 - pow(1.0 - t, 3.0))
	put(h, "frame_locked" if assist_locked else "frame_search", at, f, k)
	var tag_at := at + Vector2(430.0 * k + 80.0, -460.0 * k + 60.0) * f  # diamond just outside the top-right corner
	put(h, "tag", tag_at, f, 0.6)
	_label(h, -1, tag_at, Vector2(150, 10)*f*0.6, name, fs, Color(LABEL, 0.95), dist_str)

## 用户 12-10：不制导的直线弹（古斯塔夫火箭弹 / 腕部榴弹，target = null）也画三角框——
## 条件：敌方打的、正在接近、按当前直线航迹会从柯西 UNGUIDED_MISS_HULLS 个机体半径内穿过。打偏的不画。
const UNGUIDED_MISS_HULLS := 4.0
const ENGAGED_ALPHA := 0.45
const ENGAGED_COLOR := Color(0.55, 0.95, 0.65, 0.95)
static func _unguided_threat(player: Node3D, m: Node3D) -> bool:
	var sh = m.get("shooter")
	if sh == null or not is_instance_valid(sh) or not (sh.has_method("is_hostile_to") and sh.is_hostile_to(player)): return false
	var dir: Vector3 = -m.global_basis.z
	var rel: Vector3 = player.global_position - m.global_position
	var along := rel.dot(dir)
	if along <= 0.0: return false # 已经飞过去了
	var r: float = player.hull_radius() if player.has_method("hull_radius") else 10.0
	return (rel - dir * along).length() <= r * UNGUIDED_MISS_HULLS

## F6: Simulation never refreshes PlayerController's threat cache, so read the live missiles aimed at us directly;
## "tti" here is range / closing speed (range if not closing), only used to pick the tracked one.
static func incoming(h) -> void:
	var list := []
	var own := []
	for m in h.get_tree().get_nodes_in_group("missiles"):
		if not (m is Node3D) or not is_instance_valid(m): continue
		if m.get("target") == h.player:
			var d: float = m.global_position.distance_to(h.player.global_position)
			var closing: float = float(m.get("speed")) if m.get("speed") != null else 0.0
			list.append({"missile": m, "tti": d / closing if closing > 1.0 else d})
		elif m.get("shooter") == h.player:
			own.append(m)
		elif m.get("target") == null and _unguided_threat(h.player, m):
			var d: float = m.global_position.distance_to(h.player.global_position)
			list.append({"missile": m, "tti": d / maxf(float(m.get("speed")), 1.0)})
	if not list.is_empty(): missiles(h, list, null)
	var f: float = h.size.y / 2160.0 * zoom
	for m in own:
		if not h._visible(drawn(m)): continue
		var mp: Vector2 = h._project(drawn(m))
		var ahead: Vector3 = drawn(m) - m.global_basis.z * 20.0
		var rot := 0.0
		if h._visible(ahead): rot = (h._project(ahead) - mp).angle()
		_missile_frame(h,mp,f,rot,false,1.0)

# +X points toward the tip. Mirror both gaps and ticks about the local axis.
static func _missile_frame(h:CanvasItem, at:Vector2, f:float, angle:float, tracked:bool, alpha:float) -> void:
	var scale := maxf(f,0.32)
	var tip := Vector2(92,0)
	var col := Color(1.0,0.93,0.84,alpha*(0.94 if tracked else 0.76))
	var width := maxf(1.12/scale,3.6 if tracked else 2.8)
	h.draw_set_transform(at,angle,Vector2.ONE*scale)
	if zoom == 1.0: # 12-26 user: hollow in the headset; blended in linear light this faint fill reads as a solid grey
		h.draw_colored_polygon([Vector2(0,-53),tip,Vector2(0,53)],Color(0.91,0.84,0.79,0.095*alpha))
	for pass_id in 2:
		var ink := Color(0.16,0.12,0.16,0.34*alpha) if pass_id==0 else col
		var stroke := width+2.0 if pass_id==0 else width
		h.draw_line(Vector2(0,-53),Vector2(0,53),ink,stroke,true)
		for sign_y in [-1,1]:
			var rear := Vector2(0,53*sign_y)
			var gap := rear.lerp(tip,0.34)
			h.draw_line(rear,rear.lerp(tip,0.25),ink,stroke,true)
			h.draw_line(rear.lerp(tip,0.43),tip,ink,stroke,true)
			h.draw_line(gap+Vector2(0,3*sign_y),gap+Vector2(0,20*sign_y),ink,stroke,true)
	h.draw_set_transform_matrix(Transform2D.IDENTITY)

## hud._draw_threat_layer() for the Simulation player: warm-white triangle along the missile's screen heading.
static func missiles(h, threat_list: Array, sel) -> void:
	var f: float = h.size.y / 2160.0 * zoom
	var tracked = sel
	var best := INF
	if tracked == null:
		for th in threat_list:
			var m = th.get("missile")
			if m != null and is_instance_valid(m) and float(th.get("tti", INF)) < best:
				best = float(th.get("tti", INF))
				tracked = m
	var engaged: Array = Interceptor.engaged_targets(h.player) # 用户 12-10：已被我方拦截弹咬住的来袭弹
	# 12-18 user: key 1 intercept mode - the aim object is an incoming round; Tab order numbers on the others
	var icpt: bool = h.player.get("threat_mode") == true
	var order: Array = h.player.threat_candidates() if icpt else []
	if icpt:
		tracked = h.player.threat_lock if is_instance_valid(h.player.threat_lock) else null
		if tracked != _icpt_last:
			_icpt_last = tracked
			_icpt_ms = Time.get_ticks_msec()
		if tracked != null and not (h._visible(drawn(tracked)) and Rect2(Vector2.ZERO, h.size).has_point(h._project(drawn(tracked)))):
			_direction_cue(h, drawn(tracked), true)
	for th in threat_list:
		var m = th.get("missile")
		if m == null or not is_instance_valid(m) or not h._visible(drawn(m)): continue
		var mp: Vector2 = h._project(drawn(m))
		var ahead: Vector3 = drawn(m) - m.global_basis.z * 20.0
		var rot := 0.0
		if h._visible(ahead): rot = (h._project(ahead) - mp).angle()
		var is_tracked: bool = m == tracked
		var is_engaged: bool = engaged.has(m)
		# 已有拦截弹咬着：三角框调暗 + 绿色 ICPT 标签，读作"这枚有人管了"
		_missile_frame(h,mp,f,rot,is_tracked,ENGAGED_ALPHA if is_engaged else 1.0)
		if not Rect2(Vector2.ZERO,h.size).has_point(mp): continue
		if is_engaged:
			_label(h, m.get_instance_id(), mp, Vector2(-60, 70) * f, "ICPT", maxi(12, roundi(30.0 * f)), ENGAGED_COLOR)
		if icpt and is_tracked:
			_intercept_lock(h, mp, f)
			var d: float = h.player.global_position.distance_to(m.global_position)
			_label(h, -m.get_instance_id(), mp, Vector2(150, -120) * f, "ICPT LOCK  " + dist_text(d), maxi(12, roundi(34.0 * f)), ICPT_COLOR)
		elif icpt and order.has(m):
			_label(h, -m.get_instance_id(), mp, Vector2(70, -55) * f, str(order.find(m) + 1), maxi(12, roundi(30.0 * f)), Color(ICPT_COLOR, 0.75))
		elif is_tracked:
			var d: float = h.player.global_position.distance_to(m.global_position)
			_label(h, -m.get_instance_id(), mp, Vector2(80, -60) * f, "MSL  " + dist_text(d), maxi(12, roundi(34.0 * f)), Color(INK, 0.9))

## Intercept lock: amber diamond brackets around the missile triangle (the suit lock is a square frame), snapping in
## from 1.35x over 180 ms when the lock changes. 4K px: half-diagonal 150.
const ICPT_COLOR := Color("#F0B44C")
static var _icpt_last = null
static var _icpt_ms := 0
static func _intercept_lock(h: CanvasItem, at: Vector2, f: float) -> void:
	var t := clampf((Time.get_ticks_msec() - _icpt_ms) / 180.0, 0.0, 1.0)
	var r := 150.0 * maxf(f, 0.32) * lerpf(1.35, 1.0, t * t * (3.0 - 2.0 * t))
	var pts := [Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)]
	var w := maxf(2.0, 5.0 * f)
	for pass_id in 2:
		var col := Color(0.12, 0.08, 0.04, 0.45) if pass_id == 0 else ICPT_COLOR
		for i in 4:
			var c: Vector2 = at + pts[i]
			for j in [i - 1, i + 1]:
				var n: Vector2 = at + pts[(j + 4) % 4]
				h.draw_line(c, c.lerp(n, 0.32), col, w + (2.0 if pass_id == 0 else 0.0), true)


# One wing of each stepped chevron, traced in 1080p coordinates from
# 20261213-155752.jpg. The narrow central gap remains open at all bearings.
const CUE_WINGS := [
	[Vector2(0,3),Vector2(-118,64),Vector2(-118,57),Vector2(-82,38),Vector2(-82,30),Vector2(-33,3)],
	[Vector2(-40,2),Vector2(-137,54),Vector2(-137,47),Vector2(-104,29),Vector2(-104,22),Vector2(-71,2)],
	[Vector2(-78,2),Vector2(-170,51),Vector2(-170,44),Vector2(-135,25),Vector2(-135,18),Vector2(-103,2)]
]

static func _direction_cue(h:Control, world:Vector3, locked:bool) -> void:
	var local:Vector3=h.camera.global_basis.inverse()*h.camera.global_position.direction_to(world)
	var direction:=Vector2(local.x,-local.y)
	# At the exact antipode there is no preferred turn direction.
	if direction.length_squared()<0.000001: direction=Vector2.UP
	direction=direction.normalized()
	var span:=minf(h.size.x,h.size.y)*zoom
	# Keep the tail clear of the compass terminals and the lower inscription.
	# Change only the radial distance so the indicated turn remains exact.
	var radius:=0.415+0.042*pow(absf(direction.x),6.0)
	if h.first_person_view():
		radius=lerpf(radius,0.245,smoothstep(0.76,0.96,direction.y))
	var tip:=h.size*0.5+direction*span*radius
	var scale_factor:=span/1080.0*0.81
	var pulse:=0.5+0.5*cos(Time.get_ticks_msec()*TAU/1260.0)
	h.draw_set_transform(tip,direction.angle(),Vector2.ONE*scale_factor)
	for i in 3:
		var alpha:float=(0.92-0.205*i)*(0.88+0.12*pulse)
		var color:=Color(1.0,0.46 if locked else 0.39,0.39 if locked else 0.34,alpha)
		for side:float in [-1.0,1.0]:
			var face:=PackedVector2Array()
			for v:Vector2 in CUE_WINGS[i]: face.append(Vector2(v.x,side*v.y))
			var rim:=face.duplicate()
			rim.append(face[0])
			h.draw_polyline(rim,Color(1,0.12,0.08,0.045*alpha),9,true)
			h.draw_polyline(rim,Color(0.15,0.015,0.03,0.72*alpha),2.7,true)
			h.draw_colored_polygon(face,color)
			h.draw_line(face[0],face[1],Color(1,0.73,0.61,0.58*alpha),1.22,true)
	h.draw_set_transform_matrix(Transform2D.IDENTITY)
