extends Node
## 12-22 user: story mode of the coastal city - enemies are organised by the STORY, not by waves.
## The seed decides the garrison: squads of 6 Gustavs, each with its own name, leader and pilots (immersive_pilots.gd:
## every pilot has a file, hidden except in hints / the after-action report / the log, and a combat style from it):
##  - 守备中队 hold a district (one of them the objective); 巡逻中队 fly a route between districts
##    (not every story has both); the 快速反应中队 waits at the inland base; maybe a second one;
##    maybe the Penelope (Circe unit, on loan) further out.
## Acts: 潜入 (nobody knows you are here) -> 暴露 (a squad sees you - range, clouds, Minovsky, buildings, beam
## flashes, being hit - and reports: it spreads out to flank, half of each other defence squad stays, the patrol
## comes, the QRF launches; on a signal they attack together) -> 目标 (premise-specific: a building to destroy or
## a place to hold) -> 升级 (Penelope or second QRF) -> 撤离 (5 km out to sea) -> after-action report.
## Everything is spawned at the start (behind the briefing card): no mid-fight spawn hitch.
const Pilots := preload("res://scripts/immersive/immersive_pilots.gd")
var env # immersive_env.gd
var story # immersive_story.gd
var city # immersive_city.gd
var rng := RandomNumberGenerator.new()

const SQUAD := 6
const BASE := Vector3(-600.0, 650.0, -11800.0) # inland base, beyond the city
const PEN_STAGE := Vector3(9000.0, 900.0, -12500.0)
const DETECT_M := 2300.0
const FLANK_M := 1600.0
const FLANK_MAX_S := 14.0

var squads: Array = [] # {name, kind, slots, units, state, district, post, route, ri, t, lost, leader}
var pilots := {} # unit -> dossier
var unit_squad := {} # unit -> squad
var penelope_planned := false
var penelope_unit = null
var act := "infiltrate"
var objective := {} # {kind, text, building?, district, hold_left, count, need}
var kills: Array = [] # dossiers of the dead (in order)
var _assigned := false
var _used_names := {}
var _alive := {}
var _district := -2
var _visited := {}
var _tick := 0.0
var _collapsed_said := 0
var _qrf_left := -1.0
var _qrf2_left := -1.0
var _last_beam_tick := -1
var _destroyed_seen := 0
var _log_path := ""
var _ended := false

func _ready() -> void:
	rng.seed = story.seed_ + 501
	env.tb.story_driven = true
	_plan()
	var gustavs := 0
	for s in squads: gustavs += int(s.slots)
	var groups: Array = [{"suit": SuitProfile.Id.GUSTAV00, "count": gustavs}]
	if penelope_planned: groups.append({"suit": SuitProfile.Id.PENELOPE, "count": 1})
	env.tb._groups = groups
	env.tb.enemy_label = "%d 个中队 · 古斯塔夫 ×%d%s" % [squads.size(), gustavs, " · 佩涅罗佩" if penelope_planned else ""]
	_open_log()

# ================================================================ plan
func _plan() -> void:
	var D: Array = city.DISTRICTS
	var names := Pilots.SQUAD_NAME.duplicate()
	for i in names.size():
		var j := rng.randi_range(i, names.size() - 1)
		var t = names[i]; names[i] = names[j]; names[j] = t
	_make_objective()
	var od: int = int(objective.district)
	# opening garrison: not every story has every kind (user: sometimes only defence and patrol)
	var opening: Array = [["defend", "patrol"], ["defend"], ["patrol"], ["defend", "patrol"], ["defend", "defend"]][rng.randi() % 5]
	for k in opening.size():
		var kind: String = opening[k]
		var s := {"name": "「%s」中队" % names.pop_back(), "kind": kind, "slots": SQUAD, "units": [], "state": "hold", "t": 0.0, "lost": 0}
		if kind == "defend":
			var di: int = od if k == 0 or rng.randf() < 0.3 else rng.randi() % D.size()
			s.district = di
			s.post = Vector3(D[di].c.x, rng.randf_range(300.0, 520.0), D[di].c.y)
		else:
			var route: Array = []
			var order := range(D.size())
			for i in order.size():
				var j := rng.randi_range(i, order.size() - 1)
				var t = order[i]; order[i] = order[j]; order[j] = t
			for i in 3: route.append(Vector3(D[order[i]].c.x, rng.randf_range(450.0, 800.0), D[order[i]].c.y))
			s.route = route
			s.ri = 0
		squads.append(s)
	squads.append({"name": "「%s」快速反应中队" % names.pop_back(), "kind": "qrf", "slots": SQUAD, "units": [], "state": "reserve", "t": 0.0, "lost": 0, "post": BASE})
	if opening.size() == 1 and rng.randf() < 0.6:
		squads.append({"name": "「%s」快速反应中队" % names.pop_back(), "kind": "qrf2", "slots": SQUAD, "units": [], "state": "reserve", "t": 0.0, "lost": 0, "post": BASE + Vector3(1500, 0, -600)})
	penelope_planned = rng.randf() < 0.6

## Premise -> objective (immersive_story PREMISE_CITY_MAFTY order).
func _make_objective() -> void:
	var premise: String = story.title.split("· ")[-1] if story.title.contains("· ") else ""
	var D: Array = city.DISTRICTS
	match premise:
		"聋哑":
			objective = {"kind": "destroy", "district": 4, "text": "摧毁电视塔山的联邦通讯中枢（电视塔）"}
			objective.building = _pick_building(func(b): return b.model == "television_tower")
		"救出":
			objective = {"kind": "hold", "district": 3, "hold_left": 40.0, "text": "到达旧城收容所上空，停留 40 秒掩护同志撤出"}
			objective.building = _pick_building(func(b): return b.district == 3 and b.height < 70.0)
		"佯动":
			objective = {"kind": "count", "district": 2, "count": 0, "need": 5, "text": "在中央商务区制造足够大的动静（摧毁 5 栋建筑）"}
		"清算":
			objective = {"kind": "destroy", "district": 1, "text": "摧毁海滨大道上的曼哈特（人狩）分部"}
			objective.building = _pick_building(func(b): return b.district == 1 and b.model == "hotel_building")
		"破坏":
			objective = {"kind": "destroy", "district": 0, "text": "摧毁港区仓库顶上的米诺夫斯基雷达"}
			objective.building = _pick_building(func(b): return b.district == 0 and b.model != "lifeguard_tower")
		_: # 突入 and the Federation premises
			objective = {"kind": "count", "district": 0, "count": 0, "need": 3, "text": "让港区的镇压部队无法出港（摧毁港区 3 栋设施）"}
	if objective.has("building") and objective.building == null: objective.erase("building")
	if objective.has("building"):
		var b = objective.building
		b.add_to_group(&"cockpit_objective")
		b.set_meta(&"contact_name", "目标")
		b.set_meta(&"marker_height", b.height + 20.0)
		if objective.kind == "hold": b.set_meta(&"contact_name", "收容所")

func _pick_building(pred: Callable):
	var pool: Array = city.buildings.filter(func(b): return b.alive and pred.call(b))
	return pool[rng.randi() % pool.size()] if not pool.is_empty() else null

# ================================================================ assignment (first tick after spawn)
func _assign() -> void:
	var units: Array = env.tb.replay_units().filter(func(u): return is_instance_valid(u) and u.alive)
	if units.is_empty(): return
	_assigned = true
	var gustavs: Array = units.filter(func(u): return not _is_pen(u))
	var i := 0
	for s in squads:
		for k in int(s.slots):
			if i >= gustavs.size(): break
			var u = gustavs[i]
			i += 1
			s.units.append(u)
			unit_squad[u] = s
			var d := Pilots.make(rng, k == 0, _used_names)
			pilots[u] = d
			if k == 0: s.leader = u
			apply_style(u, d.style)
			_connect(u)
			_station(u, s, k)
	for u in units.filter(func(u): return _is_pen(u)):
		penelope_unit = u
		pilots[u] = Pilots.make_penelope(rng, _used_names)
		_connect(u)
		_hold(u, PEN_STAGE, 0.0)
		_place(u, PEN_STAGE)
		_park(u, true)
	_log("== 驻军 ==")
	for s in squads:
		_log("\n%s（%s）" % [s.name, {"defend": "守备 · " + (city.DISTRICTS[s.district].name if s.has("district") else ""), "patrol": "巡逻", "qrf": "快速反应", "qrf2": "快速反应（第二）"}[s.kind]])
		for u in s.units: _log(Pilots.text(pilots[u], s.name))
	if penelope_unit != null: _log("\n喀耳刻部队（借调）\n" + Pilots.text(pilots[penelope_unit]))
	_log("\n== 经过 ==")

func _is_pen(u) -> bool:
	return u.profile != null and u.profile.id == SuitProfile.Id.PENELOPE

func _connect(u) -> void:
	if u.has_signal("damaged"): u.damaged.connect(func(_a, src, _k): _on_hit(u, src))

## Starting position / orders of one squad member.
func _station(u, s: Dictionary, k: int) -> void:
	var ring := Vector3(cos(k * TAU / SQUAD), 0.0, sin(k * TAU / SQUAD)) * 320.0 + Vector3.UP * (k % 3) * 40.0
	match s.kind:
		"defend":
			_hold(u, s.post + ring, 1900.0)
			_place(u, s.post + ring)
		"patrol":
			_hold(u, s.route[0] + ring * 0.6, 1500.0)
			_place(u, s.route[s.route.size() - 1] + ring * 0.6)
		_: # reserve at the base, 12 km out: parked (AI paused, costs nothing) until the story launches it
			_hold(u, s.post + ring, 0.0)
			_place(u, s.post + ring)
			_park(u, true)

## Per-pilot combat style (BanditAI knobs; the Penelope runs the player stack and keeps its own).
func apply_style(u, style: String) -> void:
	if not u is BanditAI: return
	match style:
		"leader":
			u.skill = minf(u.skill + 0.15, 1.0); u.AGGRESSION = 1.15
		"marksman":
			u.skill = minf(u.skill + 0.12, 1.0); u.AGGRESSION = 0.8; u.engage_range = 3600.0; u.break_range = 700.0; u.beam_cone_deg = 6.0
		"brawler":
			u.AGGRESSION = 1.7; u.engage_range = 2000.0; u.break_range = 90.0; u.saber_range = 800.0; u.gun_range = 1300.0
		"cautious":
			u.AGGRESSION = 0.75; u.break_range = 500.0
		"rookie":
			u.skill = maxf(u.skill - 0.3, 0.15); u.beam_cone_deg = 14.0
		"hunter":
			u.skill = minf(u.skill + 0.08, 1.0); u.AGGRESSION = 1.35
			if u.get("policy_seed") != null: u.policy_seed = u.policy_seed - u.policy_seed % 3 + 2 # comes in from above

## Parked units do not think or fly (12-22 perf: each AI costs ~0.3 ms of physics per tick).
func _park(u, on: bool) -> void:
	if is_instance_valid(u): u.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT

func _hold(u, at: Vector3, radius: float) -> void:
	if u is BanditAI:
		u.hold_point = at
		u.hold_radius = radius
	elif u.get("auto_pilot") != null:
		u.auto_pilot.hold_point = at
		u.auto_pilot.hold_radius = radius

func _place(u, at: Vector3) -> void:
	u.global_position = at
	var dyn = u.get("dynamics")
	if dyn != null: dyn.position = at

# ================================================================ detection / organised attack
func _on_hit(u, src) -> void:
	if not is_instance_valid(u): return
	var s = unit_squad.get(u)
	if s != null and s.state == "reserve":
		for o in s.units: _park(o, false)
		s.state = "inbound"
	if s != null and s.state in ["hold", "inbound"]: _detected(s, "被攻击")
	elif u == penelope_unit and act != "escalate": _launch_penelope()

func _tick_detection() -> void:
	var p: Node3D = env.tb.player
	if not is_instance_valid(p) or not p.alive: return
	var beam_flash := false
	var lb = p.get("last_beam")
	if lb is Dictionary and lb.has("tick") and int(lb.tick) != _last_beam_tick:
		_last_beam_tick = int(lb.tick)
		beam_flash = true
	for s in squads:
		if s.state != "hold": continue
		for u in s.units:
			if not is_instance_valid(u) or not u.alive: continue
			var d: float = u.global_position.distance_to(p.global_position)
			var seen: bool = d < DETECT_M * (1.25 if s.kind == "patrol" else 1.0) and not env.blocks(u.global_position, p.global_position)
			if seen or (beam_flash and d < 4500.0):
				_detected(s, "光束的闪光暴露了位置" if not seen else "目视接触")
				break
	if city.destroyed > _destroyed_seen: # buildings going down near a squad give you away
		_destroyed_seen = city.destroyed
		for s in squads:
			if s.state == "hold" and _center(s).distance_to(p.global_position) < 3500.0: _detected(s, "爆炸声")

func _detected(s: Dictionary, how: String) -> void:
	if s.state not in ["hold", "reserve", "inbound"]: return
	var first := act == "infiltrate"
	_flank(s)
	if first:
		act = "alert"
		var leader = s.get("leader")
		var d: Dictionary = pilots.get(leader, {})
		_notify("暴露", "%s发现了你（%s）。联邦全城进入战斗状态。" % [s.name, how], 6.0)
		_say(["「%s」中队的队长%s在通讯里报出了你的坐标。" % [s.name.trim_prefix("「").split("」")[0], d.get("callsign", "")],
			"被发现了。%s的六架古斯塔夫同时转了过来。" % s.name, "雷达告警。对方没有急着开火——他们在散开。"])
		_log("[%s] 暴露：%s，%s" % [_time(), s.name, how])
		for o in squads:
			if o == s: continue
			match o.kind:
				"patrol": if o.state == "hold": get_tree().create_timer(rng.randf_range(2.0, 6.0), false).timeout.connect(func(): _flank(o))
				"defend": if o.state == "hold": _split_defence(o)
		_qrf_left = rng.randf_range(25.0, 40.0)

## Half a defence squad stays on its post, half joins the fight.
func _split_defence(s: Dictionary) -> void:
	var go: Array = []
	for k in s.units.size():
		if k % 2 == 1 and is_instance_valid(s.units[k]) and s.units[k].alive: go.append(s.units[k])
	_flank(s, go) # the stayers keep their hold orders

## Organised attack: members spread to points around the Xi (marksmen stand off, hunters go high), then on the
## signal (2/3 in place or FLANK_MAX_S) everybody turns in at once.
func _flank(s: Dictionary, members: Array = []) -> void:
	var p: Node3D = env.tb.player
	if not is_instance_valid(p): return
	if members.is_empty(): members = s.units
	var c := _center(s)
	var base_ang := atan2(c.z - p.global_position.z, c.x - p.global_position.x)
	var spread := [0.0, -0.9, 0.9, -1.8, 1.8, PI]
	var k := 0
	for u in members:
		if not is_instance_valid(u) or not u.alive: continue
		var style: String = pilots.get(u, {}).get("style", "")
		var a: float = base_ang + spread[k % spread.size()]
		var r := FLANK_M * (1.8 if style == "marksman" else 1.0)
		var alt := p.global_position.y + (650.0 if style == "hunter" else rng.randf_range(-150.0, 250.0))
		var pt := p.global_position + Vector3(cos(a), 0.0, sin(a)) * r
		pt.y = maxf(alt, 250.0)
		u.set_meta(&"flank_pt", pt)
		_hold(u, pt, 0.0)
		k += 1
	s.state = "flank"
	s.t = 0.0
	s.flankers = members

func _tick_flanks(delta: float) -> void:
	for s in squads:
		match s.state:
			"flank":
				s.t += delta
				var ready := 0
				var n := 0
				for u in s.flankers:
					if not is_instance_valid(u) or not u.alive: continue
					n += 1
					if u.global_position.distance_to(u.get_meta(&"flank_pt", u.global_position)) < 450.0: ready += 1
				if n == 0 or ready * 3 >= n * 2 or s.t > FLANK_MAX_S:
					for u in s.flankers:
						if not is_instance_valid(u): continue
						var style: String = pilots.get(u, {}).get("style", "")
						# marksmen keep their stand-off point and shoot from there; the rest close in
						if style == "marksman": _hold(u, u.get_meta(&"flank_pt", u.global_position), 4000.0)
						else: _hold(u, Vector3.INF, 0.0)
					s.state = "engage" if s.flankers.size() >= s.units.size() else "split_engaged"
					if n > 0: _say(["%s同时从%d个方向压了上来。" % [s.name, n], "他们在等一个信号——然后一起转了过来。", "包围圈收紧了。"])
					_log("[%s] %s 合围进攻（%d 架）" % [_time(), s.name, n])
			"inbound":
				var p: Node3D = env.tb.player
				if is_instance_valid(p) and _center(s).distance_to(p.global_position) < 3500.0: _flank(s)
				elif is_instance_valid(p):
					for u in s.units: if is_instance_valid(u) and u.alive: _hold(u, p.global_position + Vector3.UP * 300.0, 0.0)
	if _qrf_left > 0.0:
		_qrf_left -= delta
		if _qrf_left <= 0.0: _launch_qrf("qrf")
	if _qrf2_left > 0.0:
		_qrf2_left -= delta
		if _qrf2_left <= 0.0: _launch_qrf("qrf2")

func _launch_qrf(kind: String) -> void:
	for s in squads:
		if s.kind == kind and s.state == "reserve":
			s.state = "inbound"
			for u in s.units: _park(u, false)
			_notify("增援", "%s从内陆基地起飞，正在接近。" % s.name, 5.0)
			_say(["内陆基地方向，六个推进器的光点升了起来。", "快速反应部队起飞了。留给你的时间不多。", "又一个中队。联邦在这座城里放了比情报说的更多的兵力。"])
			_log("[%s] %s 起飞" % [_time(), s.name])

func _launch_penelope() -> void:
	if penelope_unit == null or not is_instance_valid(penelope_unit) or not penelope_unit.alive: return
	_park(penelope_unit, false)
	_hold(penelope_unit, Vector3.INF, 0.0)
	_notify("佩涅罗佩", "喀耳刻部队的佩涅罗佩正在高速接近！", 6.0)
	_say(["海平线上出现了一个比古斯塔夫大得多的光点。它的速度不对——是佩涅罗佩。", "联邦终于把那台机体派出来了。", "高频推进音从云层里传来。那是米诺夫斯基飞行机的声音。"])
	_log("[%s] 佩涅罗佩出击：%s" % [_time(), pilots[penelope_unit].name])

func _center(s: Dictionary) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for u in s.units:
		if is_instance_valid(u) and u.alive:
			c += u.global_position
			n += 1
	return c / n if n > 0 else s.get("post", BASE)

func _tick_patrols() -> void:
	for s in squads:
		if s.kind != "patrol" or s.state != "hold": continue
		var lead = s.get("leader")
		if not is_instance_valid(lead) or not lead.alive: lead = s.units.filter(func(u): return is_instance_valid(u) and u.alive).front() if s.units.any(func(u): return is_instance_valid(u) and u.alive) else null
		if lead == null: continue
		var to: Vector3 = s.route[s.ri]
		if Vector2(lead.global_position.x - to.x, lead.global_position.z - to.z).length() < 600.0:
			s.ri = (int(s.ri) + 1) % s.route.size()
			to = s.route[s.ri]
		for k in s.units.size(): # loose formation on the leader's next waypoint
			var u = s.units[k]
			if is_instance_valid(u) and u.alive: _hold(u, to + Vector3(cos(k * 1.1), 0, sin(k * 1.1)) * 180.0 * k, 1500.0)

# ================================================================ objective / acts
## What the player has to do right now, with progress; "" once the story is over.
func task_text() -> String:
	if _ended or objective.is_empty(): return ""
	var p: Node3D = env.tb.player
	if not is_instance_valid(p): return ""
	if act == "exfil":
		return "向海上撤离（离岸 5 km）\n还有 %.1f km" % (maxf(city.SHORE_Z + 5000.0 - p.global_position.z, 0.0) / 1000.0)
	var out: String = objective.text
	match objective.kind:
		"count": out += "\n进度 %d / %d" % [objective.count, objective.need]
		"hold": out += "\n还需停留 %d 秒" % ceili(maxf(objective.hold_left, 0.0))
	if objective.has("building") and is_instance_valid(objective.building):
		out += "\n距离目标 %.1f km" % (p.global_position.distance_to(objective.building.global_position) / 1000.0)
	return out

func _tick_objective(delta: float) -> void:
	if act in ["exfil", "end"] or objective.is_empty(): return
	var done := false
	match objective.kind:
		"destroy":
			done = objective.has("building") and not objective.building.alive
		"count":
			var n := 0
			for b in city.buildings: if not b.alive and b.district == objective.district: n += 1
			if n > int(objective.count):
				objective.count = n
				if n < int(objective.need): _notify("目标", "%d / %d" % [n, objective.need], 2.0)
			done = n >= int(objective.need)
		"hold":
			var p: Node3D = env.tb.player
			if is_instance_valid(p) and objective.has("building") and Vector2(p.global_position.x - objective.building.global_position.x, p.global_position.z - objective.building.global_position.z).length() < 500.0 and p.global_position.y < 700.0:
				objective.hold_left = float(objective.hold_left) - delta * (2.0 if city.landed else 1.0)
				if fmod(float(objective.hold_left), 10.0) < delta * 2.0 and float(objective.hold_left) > 1.0: _notify("掩护", "还需要 %d 秒" % ceili(objective.hold_left), 2.0)
				if _once("hold_start"): _say(["收容所的门开了。人影从里面跑出来，往港口的方向去。", "下面有人在挥手。是我们的人。"])
			done = float(objective.hold_left) <= 0.0
	if done:
		if act == "infiltrate": twist("alert") # nobody stays quiet after that
		act = "exfil"
		_notify("目标完成", "%s —— 完成。向海上撤离（离岸 5 km）。" % objective.text, 8.0)
		_say(["做到了。现在，活着离开这座城市。", "目标完成。剩下的只有撤离。", "通讯里传来一句很轻的「谢谢」。然后就只剩下杂音。"])
		_log("[%s] 目标完成：%s" % [_time(), objective.text])
		if objective.has("building"): objective.building.remove_from_group(&"cockpit_objective")
		get_tree().create_timer(rng.randf_range(6.0, 14.0), false).timeout.connect(func():
			if penelope_planned: _launch_penelope()
			else: _qrf2_left = 0.01)

func _tick_exfil() -> void:
	var p: Node3D = env.tb.player
	if _ended or not is_instance_valid(p): return
	if not p.alive:
		_end(false)
		return
	if act == "exfil" and p.global_position.z > city.SHORE_Z + 5000.0: _end(true)

func _end(success: bool) -> void:
	_ended = true
	act = "end"
	var gus := kills.filter(func(d): return d.suit == "古斯塔夫").size()
	var pen := kills.size() - gus
	var body := "%s\n击坠：古斯塔夫 %d 架%s    城市建筑损毁：%d 栋\n" % ["撤离成功。%s在身后燃烧。" % story.cast.place if success else "柯西没能回来。", gus, "，佩涅罗佩 1 架" if pen > 0 else "", city.destroyed]
	for d in kills.slice(0, 6):
		body += "\n%s %s（%d，%s）—— %s" % [d.rank, d.name, d.age, d.origin, Pilots.epitaph(d)]
	if kills.size() > 6: body += "\n……还有 %d 个名字。" % (kills.size() - 6)
	env.overlay.briefing("「%s」 · 战后报告" % story.cast.op, body + "\n\n完整档案：%s" % ProjectSettings.globalize_path(_log_path))
	_log("\n== 结束：%s ==\n%s" % ["撤离成功" if success else "被击坠", body])

# ================================================================ narration
func _say(lines: Array) -> void:
	var t: String = lines[rng.randi() % lines.size()]
	env.overlay.caption(story._fill(t.replace("{city}", str(story.cast.place))))

func _once(id: String) -> bool:
	return story._once("city_" + id)

func _notify(title: String, detail: String, dur: float) -> void:
	if is_instance_valid(env.tb.hud): env.tb.hud.notify.push_mission("city_" + title, title, detail, dur)

const DISTRICT_LINES := {
	"port": ["港区。集装箱堆成的峡谷里，起重机的灯还亮着。", "货轮在码头边沉睡。联邦的物资就在这里上岸，被押送的人也从这里上船。", "海风里有柴油和铁锈的味道。"],
	"beach": ["海滨大道。度假酒店的霓虹还在闪，住在里面的是有地球居住权的人。", "沙滩上空无一人，只有救生塔孤零零地站着。", "这里本该是有钱人看海的地方。曼哈特的车就停在酒店后门。"],
	"cbd": ["中央商务区。玻璃幕墙把你的影子映成了十几个。", "高楼之间的峡谷，是伏击最好的地方——对双方都是。", "联邦的行政和金融，全在这几栋楼里。签发居住许可的也是这里。"],
	"residential": ["旧城住宅区。窗户后面有人。很多人。很多没有居住许可的人。", "晾衣绳还挂在阳台上。这里的人没地方可逃。", "低矮的楼房挤在一起。在这里开火，每一发都有代价。"],
	"hill": ["电视塔山。塔顶的红灯一明一灭，像是在数秒。", "医院就在山脚下，灯全亮着。", "从这里能看到整座城市——也能被整座城市看到。"]}

func _tick_location() -> void:
	var p: Node3D = env.tb.player
	if not is_instance_valid(p): return
	var di: int = city.district_at(p.global_position)
	if di != _district and di >= 0 and not _visited.has(di):
		_visited[di] = true
		var d: Dictionary = city.DISTRICTS[di]
		var lines: Array = DISTRICT_LINES[d.id]
		var extra := ""
		for s in squads:
			if s.kind == "defend" and s.state == "hold" and int(s.district) == di: extra = "  %s在这里上空盘旋。" % s.name
		if objective.get("district", -1) == di and act in ["infiltrate", "alert"]: extra += "  目标就在这片街区。"
		if city.blackout > 0.5: extra += "  停电了，整片街区一片漆黑。"
		env.overlay.caption(lines[rng.randi() % lines.size()] + extra)
		_notify(d.name, "进入%s上空" % d.name, 3.0)
	_district = di

func _tick_kills() -> void:
	var player: Node3D = env.tb.player
	for u in pilots.keys():
		if not is_instance_valid(u) or u == player: continue
		var was: bool = _alive.get(u, true)
		if was and not u.alive:
			var d: Dictionary = pilots[u]
			kills.append(d)
			var s = unit_squad.get(u)
			var di: int = city.district_at(u.global_position)
			var where: String = city.DISTRICTS[di].name if di >= 0 else ""
			_log("[%s] 击坠：%s %s（%s）%s" % [_time(), d.rank, d.name, s.name if s != null else "喀耳刻部队", (" 坠落于" + where) if where != "" else " 坠海"])
			if u == penelope_unit:
				_say(["佩涅罗佩拖着黑烟坠了下去。%s" % ("砸进了%s。" % where if where != "" else "落进了海里。"), "那台巨大的机体失去了推力。今晚最难缠的对手倒下了。", "佩涅罗佩……击坠。驾驶舱里一阵沉默。"])
			elif s != null:
				s.lost += 1
				if u == s.get("leader"):
					_say(["%s的队长倒下了。剩下的人乱了阵脚。" % s.name, "领头的那架坠了。他们的队形一下子散开了。"])
					for o in s.units: if is_instance_valid(o) and o.alive and o is BanditAI: o.AGGRESSION *= 0.8 # morale
				elif s.lost >= s.units.size():
					_say(["%s全灭。" % s.name, "%s的最后一架也落下去了。这个中队不存在了。" % s.name])
				elif rng.randf() < 0.45:
					var ta := "她" if d.get("female", false) else "他"
					var hint := [
						"它落下去的时候，%s大概也烧掉了。" % d.item_short,
						"又一个。他们也有名字。只是今晚没有人会念出来。",
						"那架机体的动作很生涩。驾驶员也许很年轻。" if d.first else "那是个老练的对手。可老练也没能救%s。" % ta,
						"残骸落在%s的街道上，火光一下子窜了起来。" % where if where != "" else "古斯塔夫栽进了海里，只剩一圈白沫。",
						"%s的僚机在%s坠落的地方盘旋了一圈，才重新转向你。" % [ta, ta]]
					_say([hint[rng.randi() % hint.size()]])
		_alive[u] = u.alive

## Falling wrecks break the buildings they land on.
func _tick_wrecks() -> void:
	for u in env.tb.replay_units():
		if not env.tb._falling(u): continue
		var at: Vector3 = u.global_position
		if not city.on_land(at) or at.y > 420.0 or u.has_meta(&"city_hit"): continue
		for b in city.buildings:
			if not b.alive or b.collapse_t >= 0.0: continue
			var local: Vector3 = b.to_local(at)
			if absf(local.x) < b.width * 0.5 + 10.0 and absf(local.z) < b.depth * 0.5 + 10.0 and local.y < b.height + 10.0:
				u.set_meta(&"city_hit", true)
				b.take_damage(b.max_hp * 0.8, null, Damage.Type.FUNNEL)
				if _once("wreck_building"): _say(["坠落的残骸撞穿了一栋楼。", "残骸砸进楼里，整面墙塌了下来。"])
				break

func _tick_city_damage() -> void:
	var n: int = city.destroyed
	for k in [[1, ["第一栋楼倒下了。烟尘吞没了整条街。", "楼塌了。灰色的烟浪沿着街道翻滚过来。"]],
			[5, ["五栋楼没了。{city}今晚会记住这个数字。", "城市在燃烧。这真的是我们想要的吗？"]],
			[15, ["街区一个接一个地熄灭。从高空看，城市像是被挖掉了几块。", "明天的新闻会说，马夫提烧了{city}。"]],
			[30, ["{city}的天际线变了样。", "整座城市都在冒烟。雨也浇不灭。"]]]:
		if n >= int(k[0]) and _collapsed_said < int(k[0]):
			_collapsed_said = int(k[0])
			_say(k[1])
			_log("[%s] 城市建筑损毁达到 %d 栋" % [_time(), k[0]])

## Story twists that only make sense in the city (called from immersive_story._twist).
func twist(id: String) -> bool:
	match id:
		"blackout":
			city.set_blackout(true)
			_say(["整座城市突然熄了灯。只剩下火光和闪电。", "停电了。是联邦切断了电力，还是我们的人干的？"])
			get_tree().create_timer(rng.randf_range(90.0, 150.0), false).timeout.connect(func():
				if is_instance_valid(city):
					city.set_blackout(false)
					_say(["灯一片一片地亮了回来。"]))
		"gas_blast":
			var p: Node3D = env.tb.player
			if is_instance_valid(p) and city.random_blast(p.global_position, 2500.0) != null:
				_say(["不远处的一栋楼突然炸开了。是燃气管道——还是有人埋了东西？", "一声巨响，街角的大楼喷出火来。没有人开过火。"])
		"penelope_early":
			if penelope_planned and act != "infiltrate": _launch_penelope()
			else: _say(["通讯截获：联邦在调动喀耳刻部队的那台机体。它今晚会不会来，没人知道。"])
		"alert":
			for s in squads:
				if s.state == "hold":
					_detected(s, "全城警报")
					break
		_:
			return false
	_log("[%s] 转折：%s" % [_time(), id])
	return true

# ================================================================ log
func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://immersive_logs")
	_log_path = "user://immersive_logs/city_story_%d.txt" % story.seed_
	var f := FileAccess.open(_log_path, FileAccess.WRITE)
	if f == null: return
	f.store_line("%s\n%s\n\n目标：%s\n" % [story.title, story.briefing, objective.get("text", "")])

func _log(line: String) -> void:
	var f := FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if f == null: return
	f.seek_end()
	f.store_line(line)

func _time() -> String:
	return "%02d:%02d" % [int(_tick) / 60, int(_tick) % 60]

func _physics_process(delta: float) -> void:
	if env == null or env.replaying(): return
	_tick += delta
	if not _assigned:
		_assign()
		if _assigned:
			get_tree().create_timer(12.0, false).timeout.connect(func(): _notify("任务", objective.get("text", ""), 8.0))
		return
	_tick_flanks(delta)
	_tick_objective(delta)
	_tick_wrecks()
	if fmod(_tick, 0.5) < delta:
		_tick_detection()
		_tick_patrols()
		_tick_location()
		_tick_kills()
		_tick_city_damage()
		_tick_exfil()
