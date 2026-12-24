extends Node
## MEL-003 (12-23 user: melee in the immersive mode, AI combat logic with it): when a suit flown by the computer dashes,
## parries, slips aside, pushes and breaks off. Same rules for enemies, allies and the player's K autopilot. It sees
## only what is in the air (a blade coming at it, distances, who is open), never anybody's lock.
const System := preload("res://scripts/melee/melee_system.gd")
# per Difficulty.Level: EASY, NORMAL, HARD, SUPER_HARD
const GUARD_ODDS := [0.35, 0.5, 0.65, 0.8]
const DODGE_ODDS := [0.1, 0.15, 0.2, 0.2]
const PUSH_RATE := [3.5, 5.0, 6.0, 7.5] # presses per second in a bind
const UNIT_REST_S := [15.0, 10.0, 8.0, 6.0] # between two attacks of one suit
const TARGET_REST_S := [11.0, 7.0, 5.5, 4.0] # between two attacks on one suit, whoever makes them
const MAX_DASHES := 3 # at the same time, everywhere
const NEAR_M := 70.0
const FAR_M := 780.0
const LOW_M := 90.0 # over the ground nobody starts a dash at or below this
const HURT := 0.25 # hull share below which a suit no longer seeks melee

class Mind:
	var next := 0.0 # clock of the next look for a target
	var was := 0
	var read := Vector2i.ZERO # attacker id, its dash serial: one decision per attack
	var answer := ""
	var react := 0.3
	var side := Vector3.ZERO
	var push := 0.0
	var go := INF # bind time at which it breaks off

var sys: System
var minds := {} # Fighter -> Mind
var _struck := {} # unit id -> clock from which it may be attacked again
var _clock := 0.0

func _ready() -> void:
	process_physics_priority = -10 # decide before the suits move

static func flown_by_ai(f) -> bool:
	return f.body or f.unit.auto_pilot != null

static func level(unit) -> int:
	return unit.difficulty.level if unit.get("difficulty") != null else Difficulty.Level.HARD

func _physics_process(delta: float) -> void:
	_clock += delta
	for unit in sys.fighters:
		var f = sys.fighters[unit]
		if not unit.alive:
			sys.drop(f)
			continue
		f.ai = flown_by_ai(f)
		if not f.ai:
			f.dodge = Vector3.ZERO
			continue
		var m: Mind = minds.get(f)
		if m == null:
			m = Mind.new()
			m.next = _clock + randf_range(2.0, UNIT_REST_S[level(unit)] * 0.7) # a fresh wave does not dash all at once
			minds[f] = m
			unit.tree_exiting.connect(func(): minds.erase(f))
		if f.state != m.was: _turned(f, m)
		match f.state:
			sys.S.IDLE:
				var threat = sys.threat_of(unit) if not sys.dashers.is_empty() else null
				if threat != null: _answer(f, m, threat)
				else:
					f.dodge = Vector3.ZERO
					if _clock >= m.next: _look(f, m)
			sys.S.BIND: _hold(f, m, delta)

func _turned(f, m: Mind) -> void:
	var back: bool = m.was == sys.S.BREAK and randf() < 0.35 # break off, then straight in again while the other is open
	if f.state == sys.S.IDLE: m.next = _clock + (randf_range(0.05, 0.4) if back else UNIT_REST_S[level(f.unit)] * randf_range(0.7, 1.4))
	elif f.state == sys.S.BIND: _plan_bind(f, m)
	m.was = f.state
	f.dodge = Vector3.ZERO

# ------------------------------------------------------------------ being attacked

func _answer(f, m: Mind, threat) -> void:
	var unit = f.unit
	var key := Vector2i(threat.unit.get_instance_id(), threat.serial)
	if key != m.read:
		m.read = key
		var lvl := level(unit)
		var roll := randf()
		m.answer = "guard" if roll < GUARD_ODDS[lvl] else ("dodge" if roll < GUARD_ODDS[lvl] + DODGE_ODDS[lvl] else "")
		m.react = randf_range(0.12, 0.42)
		var from: Vector3 = (unit.global_position - threat.unit.global_position).normalized()
		m.side = (from.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0) + Vector3.UP * 0.35).normalized()
		if not _open(unit, unit.global_position + m.side * 150.0): m.side = Vector3(-m.side.x, m.side.y, -m.side.z)
	if m.answer != "" and threat.eta < 1.2 and (unit.has_pedal() or unit.is_carried()): unit.release_pedal() # cannot fence from the board
	if m.answer == "guard" and threat.eta < m.react: sys.press(unit)
	f.dodge = m.side if m.answer == "dodge" and threat.eta < 1.0 else Vector3.ZERO

# ------------------------------------------------------------------ attacking

func _look(f, m: Mind) -> void:
	m.next = _clock + randf_range(0.25, 0.4)
	if sys.dashers.size() >= MAX_DASHES: return
	var unit = f.unit
	if not unit.can_process() or unit.is_staggered() or unit.has_pedal() or unit.is_carried() or unit.hp_ratio() < HURT: return
	if f.body and unit.scripted: return
	var foe = unit._target if f.body else unit.auto_pilot.target
	if not is_instance_valid(foe) or not foe.alive or not foe.can_process() or not foe.is_hostile_to(unit): return
	var g = sys.fighter(foe)
	if g == null or g.safe > 0.0: return # a foe on a board is fair game: it jumps off to parry, or is struck off
	var lvl := level(unit)
	var open: bool = g.state in [sys.S.MISS, sys.S.OPEN] # has just swung at nothing or was left standing
	if g.state != sys.S.IDLE and not open: return
	if _clock < float(_struck.get(foe.get_instance_id(), 0.0)) and not (open and lvl >= Difficulty.Level.HARD): return
	if sys.threat_of(foe) != null: return
	var to: Vector3 = foe.global_position - unit.global_position
	var dist := to.length()
	if dist < NEAR_M or dist > FAR_M or unit.forward().dot(to / dist) < 0.5: return
	if (g.dyn.linear_velocity + to / dist * sys.DASH_SPEED).length() > sys.DASH_TOP: return # it would get away
	if FlightBody.map_has_ground() and minf(unit.global_position.y, foe.global_position.y) < LOW_M: return
	# a small suit is overpowered as soon as the big one parries: it goes in less often, unless there is an opening
	var odds := 0.9 if open else (0.5 if sys.is_big(foe) and not sys.is_big(unit) else 0.65)
	if randf() > odds:
		m.next = _clock + randf_range(0.6, 1.5)
		return
	if not _open(unit, foe.global_position, foe): return
	sys.press(unit, foe)
	if f.state == sys.S.DASH: _struck[foe.get_instance_id()] = _clock + TARGET_REST_S[lvl]

func _open(unit, to: Vector3, foe = null) -> bool:
	var q := PhysicsRayQueryParameters3D.create(unit.global_position, to, FlightBody.WORLD_LAYER, [unit.get_rid()] if foe == null else [unit.get_rid(), foe.get_rid()])
	return unit.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# ------------------------------------------------------------------ blades locked

func _plan_bind(f, m: Mind) -> void:
	m.go = INF
	m.push = randf_range(0.05, 0.3)
	if not f.bind.same and not sys.is_big(f.unit): m.go = randf_range(0.35, [2.2, 1.8, 1.5, 1.3][level(f.unit)]) # sometimes too late

func _hold(f, m: Mind, delta: float) -> void:
	var b = f.bind
	m.push -= delta
	if m.push <= 0.0:
		sys.press(f.unit)
		m.push = randf_range(0.6, 1.4) / PUSH_RATE[level(f.unit)]
	if b.same and m.go == INF and (b.bar if b.a == f.unit else 1.0 - b.bar) < 0.2:
		m.go = b.t + (randf_range(0.1, 0.4) if randf() < 0.5 else 99.0) # losing: gets out, or misjudges it
	if b.t > m.go: f.leave = true
