extends Node
## 12-22 user: story mode of the coastal city - enemies are organised by the STORY, not by waves.
## The seed decides the garrison: squads of 6 Gustavs, each with its own name, leader and pilots (immersive_pilots.gd:
## every pilot has a file, hidden except in hints / the after-action report / the log, and a combat style from it):
##  - 守备中队 hold a district (one of them the objective); 巡逻中队 fly a route between districts
##    (not every story has both); the 快速反应中队 waits at the inland base with one or two more;
##    A wiped squad is replaced from the base after a while.
## The Penelope (Circe unit, on loan) is never announced: at a random moment she drops out of the clouds behind you,
## breaks off half-way through the fight and comes back later for the end.
## VR (12-25 user): waves instead of a garrison - one squad of six at a time, the next one takes off once the last wreck
## is gone, and the Penelope comes along with some of them.
## Acts: 潜入 (nobody knows you are here) -> 暴露 (a squad sees you - range, clouds, Minovsky, buildings, beam
## flashes, being hit - and reports: it spreads out to flank, half of each other defence squad stays, the patrol
## comes, the QRF launches; on a signal they attack together) -> 撤离 (5 km out to sea) -> after-action report.
## Tasks: a run is a chain of about a dozen (immersive_city_tasks.gd): the premise, side tasks, three choices,
## resupply twice. Between them the chapters of immersive_city_novel.gd. Every task marks its place on the panoramic screen (xi_aim_markers.objectives).
const Pilots := preload("res://scripts/immersive/immersive_pilots.gd")
const Tasks := preload("res://scripts/immersive/immersive_city_tasks.gd")
const Novel := preload("res://scripts/immersive/immersive_city_novel.gd")
const Fleet := preload("res://scripts/immersive/immersive_fleet.gd")
var env # immersive_env.gd
var story # immersive_story.gd
var city # immersive_city.gd
var rng := RandomNumberGenerator.new()

const SQUAD := 6
const BASE := Vector3(-600.0, 650.0, -11800.0) # inland base, beyond the city
const WAKE_M := 5000.0 # a parked squad takes off when you come this close; the city's own tasks stay just outside
const PEN_STAGE := Vector3(9000.0, 900.0, -12500.0)
const PEN_STAGE_2 := Vector3(-9500.0, 900.0, -12500.0)
const PEN_SEEN_M := 8000.0 # she changes to the other waiting place before you can see her parked
const DETECT_M := 2300.0
const FLANK_M := 1600.0
const FLANK_MAX_S := 14.0
const HOLD_R := 600.0
const HOLD_ALT := 900.0
const TASK_GAP_S := 7.0
const PEN_FIRST_S := Vector2(75.0, 300.0) # earliest moment of the first ambush
const PEN_AGAIN_S := Vector2(110.0, 240.0) # after she broke off
const PEN_WAIT_S := 70.0 # then she waits for her chosen moment at most this long
const PEN_FIGHT_S := 110.0 # the first fight at most this long
const CHOICE_S := 180.0
const CHAPTER_GAP_S := 22.0
const SPARE_S := Vector2(90.0, 150.0) # between the take-offs of the reserve squads
const WAVE_GAP_S := Vector2(8.0, 14.0) # VR: the next wave takes off after this
const WAVE_FROM_M := 7000.0 # VR: a wave starts this far from you on the way from the base, not at the base itself
const WAVE_PEN := 0.4 # VR: chance that the Penelope comes with a wave
const REFILL_S := Vector2(25.0, 45.0) # a wiped squad's replacement takes off after this

## A place on the panoramic screen (group cockpit_objective).
class Mark extends Node3D:
	var alive := true
	var building = null

var squads: Array = [] # {name, kind, slots, units, state, district, post, route, ri, t, lost, leader}
var pilots := {} # unit -> dossier
var unit_squad := {} # unit -> squad
var penelope_unit = null
var pen := {} # {state: away/out/leaving, at, moment, n, t}
var novel # immersive_city_novel.gd
var _quiet := 0.0 # seconds without a caption
var act := "infiltrate"
var tasks: Array = [] # the chain, in order (immersive_city_tasks.gd)
var task_i := -1
var tasks_done := 0
var objective := {} # the running task, {} in the gap between two
var _marks: Array = [] # Mark
var _next_in := -1.0
var _names: Array = [] # squad names not used yet
var _garrison: Array = [] # squads as planned, for a restart
var _epoch := 0 # testbed wave_epoch of the assigned units
var _player_id := 0
var _refill := {} # {i, squad, t, k}: the replacement squad being prepared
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
var _spares := -1 # reserve squads still waiting for their turn
var _last_beam_tick := -1
var _destroyed_seen := 0
var _log_path := ""
var _ended := false
var waves := "--vr" in OS.get_cmdline_user_args() or "--vr-preview" in OS.get_cmdline_user_args()
var wave := 0
var _pen_with := false # she comes with the wave being prepared

func _ready() -> void:
	rng.seed = story.seed_ + 501
	env.tb.story_driven = true
	_new_novel()
	_plan()
	var gustavs := 0
	for s in squads: gustavs += int(s.slots)
	_garrison = squads.duplicate(true)
	var groups: Array = [{"suit": SuitProfile.Id.GUSTAV00, "count": gustavs}]
	groups.append({"suit": SuitProfile.Id.PENELOPE, "count": 1})
	env.tb._groups = groups
	env.tb.enemy_label = "%d 个中队 · 古斯塔夫 ×%d" % [squads.size(), gustavs]
	_open_log()
	_start_task()

func _new_novel() -> void:
	novel = Novel.new()
	novel.setup(story.seed_, story)

# ================================================================ plan
func _plan() -> void:
	var D: Array = city.DISTRICTS
	var names := Pilots.SQUAD_NAME.duplicate()
	for i in names.size():
		var j := rng.randi_range(i, names.size() - 1)
		var t = names[i]; names[i] = names[j]; names[j] = t
	_names = names
	var premise: String = story.title.split("· ")[-1] if story.title.contains("· ") else ""
	tasks = Tasks.chain(rng, premise, novel.threads)
	var od: int = int(tasks[0].district)
	# opening garrison: not every story has every kind (user: sometimes only defence and patrol)
	var opening: Array = [["defend", "patrol"], ["defend"], ["patrol"], ["defend", "patrol"], ["defend", "defend"]][rng.randi() % 5]
	if waves: opening = []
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
	if opening.size() == 1: # 12-24 user: at most three squads, 18 Gustavs
		squads.append({"name": "「%s」快速反应中队" % names.pop_back(), "kind": "qrf2", "slots": SQUAD, "units": [], "state": "reserve", "t": 0.0, "lost": 0, "post": BASE + Vector3(1500, 0, -600)})

func _pick_buildings(t: Dictionary, n: int) -> Array:
	var pool: Array = city.buildings.filter(func(b): return b.alive and (int(t.district) < 0 or b.district == int(t.district)) \
		and (not t.has("models") or b.model in t.models) and b.height < float(t.get("max_h", 1.0e9)) and b.model != "lifeguard_tower")
	var out: Array = []
	while out.size() < n and not pool.is_empty(): out.append(pool.pop_at(rng.randi() % pool.size()))
	return out

func _mark(label: String, at: Vector3, building = null) -> Mark:
	var m := Mark.new()
	m.building = building
	add_child(m)
	m.global_position = at
	m.set_meta(&"contact_name", label)
	m.set_meta(&"marker_height", 0.0)
	m.add_to_group(&"cockpit_objective")
	_marks.append(m)
	return m

func _clear_marks() -> void:
	for m in _marks: m.queue_free()
	_marks.clear()

# ================================================================ assignment (first tick after spawn)
func _assign() -> void:
	var units: Array = env.tb.replay_units().filter(func(u): return is_instance_valid(u) and u.alive and u not in env.tb.allies)
	if units.is_empty(): return
	_assigned = true
	_epoch = env.tb.wave_epoch
	_player_id = env.tb.player.get_instance_id()
	var gustavs: Array = units.filter(func(u): return not _is_pen(u))
	var i := 0
	for s in squads:
		for k in int(s.slots):
			if i >= gustavs.size(): break
			var u = gustavs[i]
			i += 1
			_enlist(u, s, k)
	for u in units.filter(func(u): return _is_pen(u)): _enlist_penelope(u)
	if waves:
		_qrf_left = 6.0
		_pen_with = rng.randf() < WAVE_PEN
	_log("== 驻军 ==")
	for s in squads:
		_log("\n%s（%s）" % [s.name, {"defend": "守备 · " + (city.DISTRICTS[s.district].name if s.has("district") else ""), "patrol": "巡逻", "qrf": "快速反应", "qrf2": "快速反应（第二）"}[s.kind]])
		for u in s.units: _log(Pilots.text(pilots[u], s.name))
	if penelope_unit != null: _log("\n喀耳刻部队（借调）\n" + Pilots.text(pilots[penelope_unit]))
	_log("\n== 经过 ==")

## The testbed respawned everybody: N = fresh garrison, the running task starts over; F7 / retry after a defeat
## (new player) = the whole chain from the start. The city keeps its damage.
func _restart() -> void:
	squads = _garrison.duplicate(true)
	unit_squad.clear()
	pilots.clear()
	_alive.clear()
	_refill = {}
	penelope_unit = null
	pen = {}
	_qrf_left = -1.0
	wave = 0
	_spares = -1
	_assigned = false
	var again: bool = env.tb.player.get_instance_id() != _player_id
	if again:
		_ended = false
		act = "infiltrate"
		task_i = -1
		tasks_done = 0
		kills.clear()
		_tick = 0.0
		_new_novel()
		_last_beam_tick = -1
	elif act in ["exfil", "end"]: return
	elif not objective.is_empty(): task_i -= 1
	objective = {}
	_clear_marks()
	_next_in = 1.0
	_log("\n== %s ==" % ("重新出击" if again else "驻军重置"))

func _enlist_penelope(u) -> void:
	penelope_unit = u
	pilots[u] = Pilots.make_penelope(rng, _used_names)
	story.cast.rival = pilots[u].name
	pen = {"state": "away", "at": INF if waves else _tick + rng.randf_range(PEN_FIRST_S.x, PEN_FIRST_S.y), "moment": rng.randi() % 4, "n": 0, "t": 0.0}
	_connect(u)
	_hold(u, PEN_STAGE, 0.0)
	_place(u, PEN_STAGE)
	_park(u, true)

func _enlist(u, s: Dictionary, k: int) -> void:
	s.units.append(u)
	unit_squad[u] = s
	var d := Pilots.make(rng, k == 0, _used_names)
	pilots[u] = d
	if k == 0: s.leader = u
	apply_style(u, d.style)
	_connect(u)
	_station(u, s, k)

func _is_pen(u) -> bool:
	return u.profile != null and u.profile.id == SuitProfile.Id.PENELOPE

func _connect(u) -> void:
	if u.has_signal("damaged"): u.damaged.connect(func(_a, src, _k): _on_hit(u, src))
	if u.has_pedal() and not u.is_carried():
		var id: int = u.get_instance_id() # the board can outlive its leader
		u.pedal_owner().damaged.connect(func(_a): _on_hit(instance_from_id(id), env.tb.player))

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
			if waves and k == 0:
				var at: Vector3 = env.tb.player.global_position
				s.post = at + ((BASE - at) * Vector3(1, 0, 1)).limit_length(WAVE_FROM_M)
				s.post.y = maxf(at.y, BASE.y) + 200.0
			_hold(u, s.post + ring, 0.0)
			_place(u, s.post + ring)
			if s.state == "reserve": _park(u, true)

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
## Parked Gustavs can still be hit, which wakes the squad (_on_hit). Not the Penelope: her entrance is the story's.
func _park(u, on: bool) -> void:
	if not is_instance_valid(u): return
	if u is BanditAI: u.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
	u.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT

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
	u.reset_physics_interpolation() # VR: no streak across the sky

# ================================================================ detection / organised attack
func _on_hit(u, src) -> void:
	if not is_instance_valid(u): return
	var s = unit_squad.get(u)
	if s != null and s.state == "reserve":
		for o in s.units: _park(o, false)
		s.state = "inbound"
	if s != null and s.state in ["hold", "inbound"]: _detected(s, "被攻击")
	elif s != null and s.state == "recalled": _flank(s)
	elif u == penelope_unit and pen.state == "away": _pen_engage()

func _tick_detection() -> void:
	var p: Node3D = env.tb.player
	if not is_instance_valid(p) or not p.alive: return
	var beam_flash := false
	var lb = p.get("last_beam")
	if lb is Dictionary and lb.has("tick") and int(lb.tick) != _last_beam_tick:
		_last_beam_tick = int(lb.tick)
		beam_flash = true
	for s in squads:
		if s.state == "reserve" and _player_near(_center(s), WAKE_M):
			if act == "infiltrate": twist("alert")
			_launch(s)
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

func _player_near(at: Vector3, r: float) -> bool:
	var p: Node3D = env.tb.player
	return is_instance_valid(p) and p.global_position.distance_to(at) < r

func _detected(s: Dictionary, how: String) -> void:
	if s.state not in ["hold", "reserve", "inbound"]: return
	var first := act == "infiltrate"
	_flank(s)
	if first:
		act = "alert"
		city.response.raise_alarm()
		env.overlay.caption("防空警报响了。窗户一片一片地暗下去，最后几辆车正往城外开。")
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

## Half a defence squad stays on its post, half joins the fight - by pairs: two suits share a flight board.
func _split_defence(s: Dictionary) -> void:
	var go: Array = []
	for k in s.units.size():
		if (k / 2) % 2 == 1 and is_instance_valid(s.units[k]) and s.units[k].alive: go.append(s.units[k])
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
		if u.is_carried() and is_instance_valid(u.carried_by) and u.carried_by.has_meta(&"flank_pt"): # goes where its board goes
			u.set_meta(&"flank_pt", u.carried_by.get_meta(&"flank_pt"))
			_hold(u, u.get_meta(&"flank_pt"), 0.0)
			continue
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
			"recalled":
				s.t += delta
				if (s.t > 90.0 or _center(s).distance_to(BASE) < 2500.0) and not _player_near(_center(s), WAKE_M): # in your sight they keep circling
					s.state = "reserve"
					s.sent_home = true
					if waves: _qrf_left = WAVE_GAP_S.y
					for u in s.units: if is_instance_valid(u) and u.alive: _park(u, true)
			"inbound":
				var p: Node3D = env.tb.player
				if is_instance_valid(p) and _center(s).distance_to(p.global_position) < 3500.0:
					if waves and act == "infiltrate": _detected(s, "目视接触")
					else: _flank(s)
				elif is_instance_valid(p):
					for u in s.units: if is_instance_valid(u) and u.alive: _hold(u, p.global_position + Vector3.UP * 300.0, 0.0)
	if _qrf_left > 0.0:
		_qrf_left -= delta
		if _qrf_left <= 0.0: _launch_qrf("qrf")
	_tick_spare(delta)

## Once the first reserve squad is out, however it was called, the ones still waiting follow one at a time.
## A squad that was sent home stays there.
func _tick_spare(delta: float) -> void:
	if not squads.any(func(s): return s.kind == "qrf" and (s.state != "reserve" or s.has("sent_home"))): return
	var waiting := squads.filter(func(s): return s.kind == "qrf2" and s.state == "reserve" and not s.has("sent_home"))
	if waiting.size() != _spares: # the first is out, or one of these has just left: count from here
		_spares = waiting.size()
		_qrf2_left = rng.randf_range(SPARE_S.x, SPARE_S.y)
	if waiting.is_empty(): return
	_qrf2_left -= delta
	if _qrf2_left <= 0.0: _launch(waiting[0])

func _launch_qrf(kind: String) -> void:
	for s in squads:
		if s.kind == kind and s.state == "reserve": _launch(s)

func _launch(s: Dictionary) -> void:
	s.state = "inbound"
	for u in s.units: _park(u, false)
	_announce(s)

func _announce(s: Dictionary) -> void:
	if waves:
		wave += 1
		_notify("第 %d 波" % wave, "%s正在接近，古斯塔夫 ×%d。" % [s.name, _left(s)], 5.0)
		_log("[%s] 第 %d 波：%s%s" % [_time(), wave, s.name, "，佩涅罗佩随行" if _pen_with else ""])
		if _pen_with and pen.get("state", "") == "away": pen.merge({"at": _tick + rng.randf_range(20.0, 45.0), "moment": 0}, true)
		_pen_with = false
		return
	_notify("增援", "%s从内陆基地起飞，正在接近。" % s.name, 5.0)
	_say(["内陆基地方向，六个推进器的光点升了起来。", "快速反应部队起飞了。留给你的时间不多。", "又一个中队。联邦在这座城里放了比情报说的更多的兵力。"])
	_log("[%s] %s 起飞" % [_time(), s.name])

func _fighting(s: Dictionary) -> bool:
	return s.state not in ["reserve", "recalled"] and s.units.any(func(u): return is_instance_valid(u) and u.alive)

## A squad whose wrecks are all gone is replaced in the same slots: at most three squads in the air, so the frame
## cost stays that of the opening garrison however long the story runs.
func _tick_refill(delta: float) -> void:
	if _refill.is_empty():
		if act in ["exfil", "end"]: return
		for i in squads.size():
			var units: Array = squads[i].units
			if units.size() == SQUAD and not units.any(func(u): return is_instance_valid(u)):
				if _names.is_empty(): _names = Pilots.SQUAD_NAME.map(func(n): return n + "二队")
				var gap := WAVE_GAP_S if waves else REFILL_S
				if waves: _pen_with = rng.randf() < WAVE_PEN
				_refill = {"i": i, "t": rng.randf_range(gap.x, gap.y), "k": 0, "squad": {"name": "「%s」中队" % _names.pop_back(),
					"kind": "qrf", "slots": SQUAD, "units": [], "state": "inbound", "t": 0.0, "lost": 0, "post": BASE}}
				return
		return
	var k: int = _refill.k
	if k == 0:
		if act in ["exfil", "end"]:
			_refill = {}
			return
		env.tb.story_prepare(SQUAD)
		if _pen_with and not is_instance_valid(penelope_unit): env.tb.story_prepare_sims()
		_refill.t -= delta
		if _refill.t > 0.0: return
		squads[_refill.i] = _refill.squad
	var base: int = int(_refill.i) * SQUAD
	env.tb.story_respawn(base, k)
	for n in 2: _enlist(env.tb.enemy_nodes[base + k + n], _refill.squad, k + n)
	_refill.k = k + 2
	if k + 2 < SQUAD: return
	var s: Dictionary = _refill.squad
	_refill = {}
	if _pen_with and not is_instance_valid(penelope_unit): _enlist_penelope(env.tb.story_respawn_sim(squads.size() * SQUAD))
	_announce(s)
	for u in s.units: _log(Pilots.text(pilots[u], s.name))

func _pen_engage() -> void:
	_park(penelope_unit, false)
	_hold(penelope_unit, Vector3.INF, 0.0)
	pen.state = "out"
	pen.n += 1
	pen.t = 0.0

## Her moment: 0 any, 1 while you hold still for a task, 2 in the pause after a task, 3 when the sky looks empty.
func _pen_moment() -> bool:
	match int(pen.moment):
		1: return objective.has("there")
		2: return objective.is_empty()
		3: return not squads.any(_fighting)
	return true

func _tick_penelope(delta: float) -> void:
	if pen.is_empty() or not is_instance_valid(penelope_unit) or not penelope_unit.alive or act == "end": return
	pen.t += delta
	match pen.state:
		"away":
			if _player_near(penelope_unit.global_position, PEN_SEEN_M):
				_place(penelope_unit, PEN_STAGE_2 if _player_near(PEN_STAGE, PEN_SEEN_M) else PEN_STAGE)
			if _tick >= float(pen.at) and (_pen_moment() or _tick > float(pen.at) + PEN_WAIT_S): _ambush()
		"out":
			if int(pen.n) == 1 and act != "exfil" and (penelope_unit.hp_ratio() < 0.5 or float(pen.t) > PEN_FIGHT_S):
				pen.state = "leaving"
				pen.t = 0.0
				var away: Vector3 = (penelope_unit.global_position - env.tb.player.global_position) * Vector3(1, 0, 1)
				_hold(penelope_unit, penelope_unit.global_position + (away.normalized() if away.length() > 1.0 else Vector3.FORWARD) * 15000.0 + Vector3.UP * 1500.0, 0.0)
				env.overlay.chapter(novel.chapter("《雨中的王牌》", novel.ACE.leave))
				_log("[%s] 佩涅罗佩脱离" % _time())
		"leaving":
			var gone: float = penelope_unit.global_position.distance_to(env.tb.player.global_position)
			if (float(pen.t) > 35.0 and gone > 4500.0) or gone > 7000.0: # never taken away before the player's eyes
				_hold(penelope_unit, PEN_STAGE, 0.0)
				_place(penelope_unit, PEN_STAGE)
				_park(penelope_unit, true)
				penelope_unit.hp = maxf(penelope_unit.hp, penelope_unit.max_hp * 0.7)
				pen.state = "away"
				pen.at = _tick + rng.randf_range(PEN_AGAIN_S.x, PEN_AGAIN_S.y)
				pen.moment = rng.randi() % 4

## Out of the clouds behind the player, already at speed.
func _ambush() -> void:
	var p = env.tb.player
	if not is_instance_valid(p) or not p.alive: return
	if act == "infiltrate": twist("alert")
	var back := Vector3(-p.forward().x, 0.0, -p.forward().z)
	back = (back.normalized() if back.length() > 0.1 else Vector3.BACK).rotated(Vector3.UP, rng.randf_range(-0.5, 0.5))
	_pen_engage()
	_place(penelope_unit, p.global_position + back * 2400.0 + Vector3.UP * 1000.0)
	var dir: Vector3 = penelope_unit.global_position.direction_to(p.global_position)
	var b := Basis.looking_at(dir, Vector3.UP)
	penelope_unit.global_basis = b
	penelope_unit.dynamics.attitude = b
	penelope_unit.dynamics.target_attitude = b
	penelope_unit.dynamics.linear_velocity = dir * 420.0
	penelope_unit.velocity = dir * 420.0
	env.overlay.flash(0.6)
	Audio.play_3d("boom_l", penelope_unit.global_position, 4.0, 0.8, 26000.0)
	_notify("后方高速接近", "识别：佩涅罗佩", 4.0)
	var lines: Array = novel.ACE.back if int(pen.n) > 1 else novel.ACE.arrive[rng.randi() % novel.ACE.arrive.size()]
	env.overlay.chapter(novel.chapter("《雨中的王牌》", lines))
	_log("[%s] 佩涅罗佩突袭（第 %d 次）：%s" % [_time(), pen.n, pilots[penelope_unit].name])

## A forged order / the deal: the strongest squad in the air flies home.
func _recall() -> void:
	var best = null
	for s in squads: if _fighting(s) and (best == null or _left(s) > _left(best)): best = s
	if best == null: return
	best.state = "recalled"
	best.t = 0.0
	for u in best.units: if is_instance_valid(u): _hold(u, BASE, 0.0)
	_notify("敌军调动", "%s脱离战斗，正在返航" % best.name, 5.0)
	_log("[%s] %s 返航" % [_time(), best.name])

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
## For the L card: the opening briefing, later the last chapters.
func recap() -> String:
	var t: String = novel.recap(task_i <= 3)
	return story.briefing if t == "" else t

## What the player has to do right now, with progress; "" once the story is over.
func task_text() -> String:
	if _ended: return ""
	var p: Node3D = env.tb.player
	if not is_instance_valid(p): return ""
	if act == "exfil":
		return "向海上撤离（离岸 5 km）\n还有 %.1f km" % (maxf(city.SHORE_Z + 5000.0 - p.global_position.z, 0.0) / 1000.0)
	if objective.is_empty(): return "等待下一道指令（已完成 %d 项）" % tasks_done
	var out: String = "%d / %d  %s" % [task_i + 1, tasks.size() + 1, objective.text]
	match objective.kind:
		"destroy", "count", "route": if int(objective.need) > 1: out += "\n进度 %d / %d" % [objective.count, objective.need]
		"hold", "supply", "land": out += "\n还需停留 %d 秒" % ceili(maxf(objective.hold_left, 0.0))
		"squad": out += "\n剩余 %d 架" % _left(objective.squad)
		"choice": out += "\n飞到其中一处即为选择，剩余 %d 秒" % ceili(maxf(objective.left, 0.0))
	var near := INF
	for m in _marks: if m.alive: near = minf(near, p.global_position.distance_to(m.global_position))
	if near < INF: out += "\n距离目标 %.1f km" % (near / 1000.0)
	return out

func _left(s: Dictionary) -> int:
	return s.units.filter(func(u): return is_instance_valid(u) and u.alive).size()

func _down_in(di: int) -> int:
	return city.buildings.filter(func(b): return not b.alive and b.district == di).size()

func _centre_of(di: int, y: float) -> Vector3:
	return Vector3(city.DISTRICTS[di].c.x, y, city.DISTRICTS[di].c.y)

## Next task of the chain; one that is no longer possible (nothing left to destroy) is skipped.
func _start_task() -> void:
	while true:
		task_i += 1
		if task_i >= tasks.size():
			_begin_exfil()
			return
		objective = tasks[task_i].duplicate()
		if _set_up(objective): break
	if task_i > 0:
		_notify("抉择" if objective.kind == "choice" else "新任务", objective.text.split("\n")[0], 9.0)
		if objective.kind == "choice": env.overlay.chapter(novel.catch_up(task_i) + objective.say)
		elif objective.has("say"): _say(objective.say)
		if act != "infiltrate" and not squads.any(_fighting): # never an empty sky for long
			for s in squads:
				if s.state == "reserve":
					_launch(s)
					break
	_log("[%s] 任务 %d：%s" % [_time(), task_i + 1, objective.text])

func _set_up(o: Dictionary) -> bool:
	match o.kind:
		"destroy":
			var picked := _pick_buildings(o, int(o.get("need", 1)))
			if picked.is_empty(): return false
			for b in picked: _mark(o.mark, b.global_position + Vector3.UP * (b.height + 20.0), b)
			o.need = picked.size()
			o.count = 0
		"count":
			o.count = 0
			if _pick_buildings({"district": o.district}, int(o.need)).size() < int(o.need): return false
			o.base = _down_in(int(o.district))
			_mark(o.mark, _centre_of(int(o.district), 260.0))
		"hold":
			var picked := _pick_buildings(o, 1) if o.has("max_h") or o.has("models") else []
			_mark(o.mark, picked[0].global_position + Vector3.UP * (picked[0].height + 60.0) if not picked.is_empty() else _centre_of(int(o.district), 260.0))
		"route":
			o.count = 0
			o.need = o.stops.size()
			_mark(o.mark, _centre_of(int(o.stops[0]), 400.0))
		"land":
			var x := rng.randf_range(-3900.0, -1700.0)
			_mark(o.mark, Vector3(x, city.GROUND_Y + 40.0, city.Plan.shore(x) - 90.0))
		"supply":
			var at := Vector3(rng.randf_range(-2500.0, 3500.0), 0.0, 1800.0)
			Fleet.add_submarine(self, at)
			_mark(o.mark, at + Vector3.UP * 60.0)
		"squad":
			var best = null
			for s in squads: if _left(s) > 0 and (best == null or _left(s) > _left(best)): best = s
			if best == null: return false
			if act == "infiltrate": twist("alert")
			if best.state == "reserve": _launch(best)
			elif best.state == "recalled": _flank(best)
			o.squad = best
			o.text = "歼灭%s" % best.name
			_mark(best.name, _center(best))
		"choice":
			novel.set_choice(o, city.DISTRICTS)
			o.left = CHOICE_S
			o.near = 0.0
			for op in o.options: _mark(op.mark, _centre_of(op.district, 350.0)).set_meta(&"always_cue", true)
	return true

func _tick_objective(delta: float) -> void:
	if act in ["exfil", "end"]: return
	if objective.is_empty():
		_next_in -= delta
		if _next_in <= 0.0: _start_task()
		return
	var p: Node3D = env.tb.player
	if not is_instance_valid(p) or not p.alive: return
	var done := false
	match objective.kind:
		"destroy":
			var n := 0
			for m in _marks:
				if is_instance_valid(m.building) and m.building.alive: continue
				m.alive = false
				n += 1
			_progress(n)
			done = n >= _marks.size()
		"count":
			var n := _down_in(int(objective.district)) - int(objective.base)
			_progress(n)
			done = n >= int(objective.need)
		"route":
			if _flat_to(p, _marks[0]) < HOLD_R and p.global_position.y < 1300.0:
				_progress(int(objective.count) + 1)
				done = int(objective.count) >= int(objective.need)
				if not done: _marks[0].global_position = _centre_of(int(objective.stops[objective.count]), 400.0)
		"hold", "supply", "land":
			var there: bool = _flat_to(p, _marks[0]) < HOLD_R and p.global_position.y < HOLD_ALT and (objective.kind != "land" or city.landed)
			if there:
				objective.hold_left = float(objective.hold_left) - delta * (2.0 if objective.kind == "hold" and city.landed else 1.0)
				if not objective.has("there"):
					objective.there = true
					if objective.has("arrive"): _say(objective.arrive)
			var hint: String = "停留 %d 秒" % ceili(objective.hold_left) if there else ("在此降落" if objective.kind == "land" else "进入 600 m 内停留")
			_marks[0].set_meta(&"contact_name", "%s · %s" % [objective.mark, hint])
			done = float(objective.hold_left) <= 0.0
		"squad":
			if _left(objective.squad) > 0: _marks[0].global_position = _center(objective.squad) + Vector3.UP * 60.0
			else: done = true
		"choice":
			if not env.overlay.reading(): objective.left = float(objective.left) - delta # the clock runs once it is read
			var at := -1
			for k in 2: if _flat_to(p, _marks[k]) < HOLD_R and p.global_position.y < 1300.0: at = k
			objective.near = float(objective.near) + delta if at >= 0 else 0.0
			if float(objective.near) > 2.5: _decide(objective.options[at].id)
			elif float(objective.left) <= 0.0: _decide("")
			return
	if done: _finish_task()

func _decide(answer: String) -> void:
	var id: String = objective.id
	env.overlay.chapter(novel.choose(id, answer))
	_log("[%s] 抉择 %s：%s" % [_time(), id, answer if answer != "" else "未选择"])
	_finish_task()
	match id + ":" + answer:
		"trust:real", "evidence:deal": _recall()
		"trust:fake":
			if pen.get("state", "") == "away" and is_instance_valid(penelope_unit) and penelope_unit.alive: _ambush()
			_launch_qrf("qrf")
		"evidence:public":
			for s in squads: if s.state == "reserve": _launch(s)

func _flat_to(p: Node3D, m: Node3D) -> float:
	return Vector2(p.global_position.x - m.global_position.x, p.global_position.z - m.global_position.z).length()

func _progress(n: int) -> void:
	if n <= int(objective.count): return
	objective.count = n
	if n < int(objective.need): _notify("目标", "%d / %d" % [n, objective.need], 2.0)

func _finish_task() -> void:
	var o := objective
	objective = {}
	_next_in = TASK_GAP_S
	tasks_done += 1
	_clear_marks()
	if o.kind == "supply":
		var p = env.tb.player
		if p.has_method("rearm"): p.rearm()
		else: p.hp = p.max_hp
	if o.kind != "choice": _notify("任务完成", o.text + ("（弹药与机体已补满）" if o.kind == "supply" else ""), 6.0)
	if o.has("end"): _say(o.end)
	_log("[%s] 任务完成：%s" % [_time(), o.text.split("\n")[0]])
	if act == "infiltrate" and o.kind in ["destroy", "count"]: twist("alert") # nobody stays quiet after that

func _begin_exfil() -> void:
	objective = {}
	act = "exfil"
	_mark("撤离点", Vector3(env.tb.player.global_position.x, 300.0, city.SHORE_Z + 5100.0))
	_notify("撤离", "全部任务完成。向海上撤离（离岸 5 km）。", 8.0)
	_say(["做到了。现在，活着离开这座城市。", "目标完成。剩下的只有撤离。", "通讯里传来一句很轻的「谢谢」。然后就只剩下杂音。"])
	_log("[%s] 全部任务完成，开始撤离" % _time())
	if pen.get("state", "") == "away": pen.merge({"at": _tick + rng.randf_range(5.0, 20.0), "moment": 0}, true) # she does not let you go
	_launch_qrf("qrf")
	_launch_qrf("qrf2")

func _tick_exfil() -> void:
	var p: Node3D = env.tb.player
	if _ended or not is_instance_valid(p): return
	if not p.alive:
		_end(false)
		return
	if act != "exfil": return
	_marks[0].global_position.x = p.global_position.x
	if p.global_position.z > city.SHORE_Z + 5000.0: _end(true)

func _end(success: bool) -> void:
	_ended = true
	act = "end"
	objective = {}
	_clear_marks()
	var gus := kills.filter(func(d): return d.suit == "古斯塔夫").size()
	var pens := kills.size() - gus
	var body := "%s\n完成任务：%d 项    击坠：古斯塔夫 %d 架%s    城市建筑损毁：%d 栋\n" % ["撤离成功。%s在身后燃烧。" % story.cast.place if success else "柯西没能回来。", tasks_done, gus, "，佩涅罗佩 %d 架" % pens if pens > 0 else "", city.destroyed]
	var pen_dead: bool = pen.get("state", "") != "" and not (is_instance_valid(penelope_unit) and penelope_unit.alive)
	if env.allies != null: body += env.allies.report()
	body += "\n" + "\n".join(novel.ending(pen_dead, int(pen.get("n", 0)) > 0)) + "\n"
	for d in kills.slice(0, 3):
		body += "\n%s %s（%d，%s）—— %s" % [d.rank, d.name, d.age, d.origin, Pilots.epitaph(d)]
	if kills.size() > 3: body += "\n……还有 %d 个名字。" % (kills.size() - 3)
	env.overlay.briefing("「%s」 · 战后报告" % story.cast.op, body + "\n\n完整档案：%s" % ProjectSettings.globalize_path(_log_path))
	_log("\n== 结束：%s ==\n%s" % ["撤离成功" if success else "被击坠", body])
	_log("\n== 今夜的书 ==\n" + "\n\n".join(novel.read.map(func(c): return c[0] + "\n" + c[1])))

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
				env.overlay.chapter(novel.chapter("《雨中的王牌》", ["佩涅罗佩拖着黑烟坠了下去。%s" % ("砸进了%s。" % where if where != "" else "落进了海里。"), novel.ACE.dead]))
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
	f.store_line("%s\n%s\n\n任务：\n%s\n" % [story.title, story.briefing, "\n".join(tasks.map(func(t): return "- " + t.text))])

func _log(line: String) -> void:
	var f := FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if f == null: return
	f.seek_end()
	f.store_line(line)

func _time() -> String:
	return "%02d:%02d" % [int(_tick) / 60, int(_tick) % 60]

func _physics_process(delta: float) -> void:
	if env == null or env.replaying() or env.tb.resetting: return
	_tick += delta
	if _assigned and env.tb.wave_epoch != _epoch and is_instance_valid(env.tb.player): _restart()
	if not _assigned:
		_assign()
		if _assigned:
			get_tree().create_timer(12.0, false).timeout.connect(func(): _notify("任务", objective.get("text", ""), 8.0))
		return
	_tick_flanks(delta)
	_tick_objective(delta)
	_tick_refill(delta)
	_tick_wrecks()
	_tick_penelope(delta)
	_quiet = 0.0 if env.overlay.reading() else _quiet + delta
	if _quiet > CHAPTER_GAP_S and act not in ["exfil", "end"] and objective.get("kind", "") != "choice":
		var lines: Array = novel.next(task_i)
		if not lines.is_empty(): env.overlay.chapter(lines)
	if fmod(_tick, 0.5) < delta:
		_tick_detection()
		_tick_patrols()
		_tick_location()
		_tick_kills()
		_tick_city_damage()
		_tick_exfil()
