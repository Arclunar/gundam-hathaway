extends Node
## 12-22 user: Messers fight in the story on the Xi's side (Mafty). A three-suit team waits out at sea, comes in once
## the fight has started, stays around the player, pulls out when badly hurt and returns repaired.
## The testbed spawns the units (xi_testbed._spawn_ally, fixed replay slots); this node only gives orders and talks.
const SUITS := [SuitProfile.Id.MESSER_CMD, SuitProfile.Id.MESSER_F01, SuitProfile.Id.MESSER_M01]
const PILOTS := ["高曼·诺比尔", "艾梅拉达·祖宾", "雷蒙德·凯恩"]
const FOLLOW_R := 2600.0 # they take on whoever is this near the player
const LEAVE_HP := 0.3
const REPAIR_S := 75.0
var env
var units: Array = [] # {u, name, state: wait/in/leaving/repair/dead, t}
var called := false
var _in := 0.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	name = "ImmersiveAllies"
	_rng.seed = env.story.seed_ + 911

func _sea() -> Vector3:
	var p: Vector3 = env.tb.player.global_position
	if env.city != null: return Vector3(p.x + 2500.0, 600.0, maxf(p.z, env.city.SHORE_Z) + 7500.0)
	return Vector3(p.x, 900.0, p.z) + Vector3(cos(_rng.randf() * TAU), 0.0, sin(_rng.randf() * TAU)).normalized() * 7000.0

func _adopt() -> void:
	units.clear()
	called = false
	_clock = 0.0
	_in = _rng.randf_range(12.0, 20.0) if env.city != null else _rng.randf_range(45.0, 90.0)
	for i in env.tb.allies.size():
		var u = env.tb.allies[i]
		u.display_name = "%s（%s）" % [u.profile.display_name, PILOTS[i].split("·")[0]]
		units.append({"u": u, "name": PILOTS[i], "state": "wait", "t": 0.0})
		_away(u, true)

## Out of the fight: hidden, not simulated and not in anybody's target list.
func _away(u, on: bool) -> void:
	u.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	u.visible = not on
	if on:
		Game.units.erase(u)
		Game._unit_count = -1
	elif not Game.units.has(u):
		Game.units.append(u)
		Game._unit_count = -1

func _enter(e: Dictionary, k: int) -> void:
	var p = env.tb.player
	# 3.5 km out, from the sea (city) or from behind the player (open water)
	var back := Vector3.BACK if env.city != null else Vector3(-p.forward().x, 0.0, -p.forward().z).normalized()
	var from: Vector3 = p.global_position + back * 3500.0 + Vector3(k * 220.0, 0.0, k * 120.0)
	from.y = maxf(p.global_position.y + 200.0, 600.0) + k * 60.0
	e.u.global_position = from
	e.u.look_at(p.global_position, Vector3.UP)
	e.u.fm.speed = e.u.fm.max_speed
	e.u.fm.align_velocity(e.u.forward())
	e.state = "in"
	_away(e.u, false)

func _physics_process(delta: float) -> void:
	if env.replaying() or env.tb.resetting: return
	var p = env.tb.player
	if not is_instance_valid(p) or env.tb.allies.is_empty(): return
	if units.is_empty() or not is_same(units[0].u, env.tb.allies[0]): _adopt()
	if not called:
		var started: bool = env.city_story == null or env.city_story.act not in ["infiltrate", "end"]
		if started: _in -= delta
		if started and _in <= 0.0 and p.alive: _arrive()
		return
	_clock += delta
	if fmod(_clock, 0.5) >= delta: return
	for k in units.size(): _order(units[k], k, p)

func _arrive() -> void:
	called = true
	for k in units.size(): _enter(units[k], k)
	_notify("友军", "梅萨小队 ×%d 从海上突入，正在与你会合。" % units.size(), 6.0)
	env.overlay.chapter(["海面上升起三道推进器的光。不是联邦的颜色。", "「这里是高曼。柯西，别一个人把好戏全演完。」", "三架梅萨贴着浪尖冲了进来，在你身边散开。"])
	_log("梅萨小队突入：" + "、".join(PILOTS))

func _order(e: Dictionary, k: int, p) -> void:
	if e.state == "dead": return
	var u = e.u
	if not is_instance_valid(u) or not u.alive:
		e.state = "dead"
		env.overlay.chapter(["%s的梅萨拖着火落了下去。" % e.name, ["通讯里只剩下杂音。没有人先开口。", "频道里少了一个声音。从今以后一直都会少。", "最后一句话是：「别回头。」"][k % 3]])
		_notify("友军被击坠", e.name, 5.0)
		_log("友军被击坠：" + e.name)
		return
	match e.state:
		"in":
			# around the player, each on its own side; they fight whoever comes within FOLLOW_R of that point
			var side := Vector3(cos(k * TAU / 3.0 + _clock * 0.03), 0.0, sin(k * TAU / 3.0 + _clock * 0.03)) * 420.0
			u.hold_point = p.global_position + side + Vector3.UP * (60.0 + 50.0 * k)
			u.hold_radius = FOLLOW_R
			# the AI's own pick can stick to a suit that is still parked on the other side of the map
			u.target_override = _target_for(u)
			if u.target_override == null: u.hold_radius = 0.0
			# the Xi is faster: whoever falls behind gets the speed to catch up
			var mult: float = env.tb.ALLY_SPEED * clampf(u.global_position.distance_to(u.hold_point) / 1200.0, 1.0, 3.5)
			if absf(u.enemy_speed_mult - mult) > 0.02: u.set_enemy_speed_mult(mult)
			if u.hp_ratio() < LEAVE_HP:
				e.state = "leaving"
				e.t = _clock
				u.hold_point = _sea()
				u.hold_radius = 0.0
				u.target_override = null
				_notify("友军脱离", "%s 机体受损，撤往海上补给。" % e.name, 4.0)
				_log("友军撤离补给：" + e.name)
		"leaving":
			if _clock - float(e.t) > 45.0 or u.global_position.distance_to(u.hold_point) < 1500.0:
				e.state = "repair"
				e.t = _clock
				_away(u, true)
		"repair":
			if _clock - float(e.t) > REPAIR_S:
				u.hp = u.max_hp
				_enter(e, k)
				_notify("友军", "%s 完成补给，重新加入战斗。" % e.name, 4.0)

## Nearest enemy around the player that no other Messer has taken, else the nearest.
func _target_for(u) -> FlightBody:
	var best: FlightBody = null
	var best_d := INF
	for foe in Game.live_hostiles_of(u):
		if not foe is FlightBody or not foe.can_process() or foe.global_position.distance_to(u.hold_point) > FOLLOW_R: continue
		var d: float = foe.global_position.distance_to(u.global_position)
		if units.any(func(e): return is_instance_valid(e.u) and e.u != u and e.u.target_override == foe): d += FOLLOW_R
		if d < best_d:
			best_d = d
			best = foe
	return best

func _notify(title: String, detail: String, dur: float) -> void:
	if is_instance_valid(env.tb.hud): env.tb.hud.notify.push_mission("ally_" + title, title, detail, dur)

func _log(line: String) -> void:
	if env.city_story != null: env.city_story._log("[%s] %s" % [env.city_story._time(), line])

## A line for the after-action report.
func report() -> String:
	if not called: return ""
	var lost: Array = units.filter(func(e): return e.state == "dead").map(func(e): return e.name)
	return "友军：梅萨 ×%d，击坠 %d 架%s\n" % [units.size(), env.tb.ally_kills, "，未归还：" + "、".join(lost) if not lost.is_empty() else "，全员返航"]
