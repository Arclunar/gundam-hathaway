class_name MeleeSystem
extends Node
## MEL-001 (12-22 user): beam-saber duels between Simulation suits. Only units given to `add()` use it; without it
## XiSimulationPlayer keeps its old three-stage combo. One node judges every pair:
##   dash -> hit, clash (bind with a parry bar) or miss, depending on what the target did.
## Big = Xi / Penelope / Arizeus, small = Gustav / Messer.
signal clashed(a, b)
signal struck(winner, loser)
signal missed(attacker)
signal refused(unit, text: String)
signal bind_ended(winner, loser, why: String) # winner / loser null on a break-off or a draw

const Moves := preload("res://scripts/melee/melee_moves.gd")
const Aim := preload("res://scripts/simulation/aim_controller.gd")
const DASH_RANGE := 800.0 # m to the locked target
const DASH_SPEED := 430.0 # m/s closing speed on top of the target's own velocity
const DASH_TOP := 1100.0 # m/s, whatever the target does: a flight board or a cruising Xi at full speed outruns a dash
const DASH_RAMP_S := 0.25
const DASH_MAX_S := 3.0
## The attacker commits this long before contact: from here it flies to where the target was heading, and can only
## correct by TRACK_ACC. A target that changes its velocity harder than that leaves the blade's reach -> miss.
const COMMIT_S := 0.85
const TRACK_ACC := 30.0 # m/s2
const REACH_SLACK := 6.0 # m beyond the striking distance that still counts
const SWING_S := 0.16 # windup -> impact
const GUARD_S := 0.55 # a parry only works this long after the key press
const GUARD_LATE_S := 0.45 # cannot guard again right after a parry that met nothing
const GUARD_NEAR_S := 0.95 # attacker closer than this (s): the key parries; further: it answers with its own dash
const FOLLOW_S := 0.45
const MISS_S := 0.8 # swung at nothing: open
const BREAK_S := 0.45
const BREAK_SPEED := 300.0
const OPEN_S := 0.3 # the one left behind by a break-off
const KNOCK_S := 0.95
const KNOCK_SPEED := 340.0
const SAFE_S := 0.6 # after a knock-back: no second hit at once
## Same class: parry bar, 0..1 = share of the one who attacked first.
const BAR_FIRST := 0.60
const BAR_DRIFT := 0.035 # per s, for the first attacker
const BAR_PUSH := 0.055 # per key press
const PUSH_GAP_S := 0.07
## 12-26 user, VR: both hands pushed forward = full thrust into the locked blades (Fighter.shove, vr_hands.gd). It beats
## the fastest key presses of any computer pilot (7.5 a second = 0.41), who cannot slip away from it either.
const SHOVE_BAR := 0.62 # per s
const SHOVE_SPEED := 110.0 # m/s, both suits along the push
const SHOVE_KNOCK := 0.6 # the beaten one is thrown this much further
const SHOVE_HOLDS := 0.8
const BIND_S := 5.0
const YIELD := 0.10 # of the smaller suit's height: how far the locked blades are pressed towards the loser
## Big attacks small: the parry itself may be smashed; if it holds, the small one is overrun within 1 s unless it
## lasts the whole second (chance grows with every press) or breaks off.
const SMALL_PARRY_ODDS := 0.70
const SMALL_LAST_ODDS := 0.15
const SMALL_LAST_PUSH := 0.03
const BIG_BIND_S := 1.0
const SMALL_BIND_S := 1.6 # small attacks big and is parried: it must break off within this time
## Damage as a share of the loser's hull.
const DMG_SAME := 0.20
const DMG_BIG_TO_SMALL := 0.45 # only felt by an invincible suit, the others are destroyed: fells()
const DMG_SMALL_TO_BIG := 0.10
const LOW_M := 90.0 # AI suits do not sink below this during an exchange

enum S { IDLE, DASH, FOLLOW, MISS, GUARD, BIND, BREAK, OPEN, KNOCK }
const FREE := [S.IDLE]

class Fighter:
	var unit
	var state := 0
	var t := 0.0
	var foe
	var cut := "diagonal"
	var phase := 0.0
	var track_pos := Vector3.ZERO
	var track_vel := Vector3.ZERO
	var committed := false
	var eta := INF
	var late := 0.0 # guard lock-out
	var safe := 0.0
	var serial := 0 # one per dash
	var bind: Bind
	var pose: MeleePose
	var shown: Dictionary = Moves.REST
	var push_cd := 0.0
	var back_held := 0.0
	var vel := Vector3.ZERO # own velocity while a state drives it
	var dyn # unit.dynamics, or a BodyDynamics for the older AI suits
	var body := false # older AI suit (FlightBody without Simulation dynamics), moved through steer_body()
	var ai := false # decisions come from melee_brain.gd, not from the unit's own command
	var leave := false # brain: break off now
	var shove := 0.0 # 0..1, see SHOVE_BAR
	var dodge := Vector3.ZERO # brain: burst sideways while an attacker closes in
	var held := false # this system switched the AI's own thinking off
	var posed := false

## Lets a FlightBody AI (Gustav, Messer) stand in for the Simulation suits: same names, backed by its flight model.
class BodyDynamics:
	var unit
	var position := Vector3.ZERO
	var linear_velocity: Vector3:
		get: return unit.fm.velocity
		set(v): unit.fm.velocity = v
	var attitude := Basis.IDENTITY
	var target_attitude := Basis.IDENTITY
	var cruise_heading := Basis.IDENTITY
	var angular_velocity := Vector3.ZERO
	var thrust_acceleration := Vector3.ZERO

class Bind:
	var a # attacked first
	var b
	var bar := BAR_FIRST
	var t := 0.0
	var limit := BIND_S
	var same := true
	var a_big := true
	var last_odds := 0.0 # small one lasting against a big attacker
	var fate := INF # when it is overrun
	var mid := Vector3.ZERO
	var vel := Vector3.ZERO
	var axis := Vector3.FORWARD # a -> b
	var spin := 0.0
	var cut := "diagonal"
	var lean := 0.0 # -1..1, > 0: a presses b back; follows the bar smoothly
	var slip := 0.0 # 0..1: the weaker one's stance gives way for a moment
	var contact := Vector3.ZERO
	var tick := -1
	var glare: Node3D # clash_glare.gd
	var drive := 0.0 # m/s along the axis from a shove

var fighters := {} # unit -> Fighter
var dashers: Array[Fighter] = [] # those in DASH now, so nobody has to look through all pairs
var fx_parent: Node3D
var rng := RandomNumberGenerator.new()
var hits := 0
var clashes := 0
var misses := 0
static var cost := {} # filled only while work/melee/MEL-001/mel001_profile.py has the timers in: part -> [usec, calls]
var bench_off: Array = [] # melee_bench.gd: parts left out to find what costs frame time

## `now` off: the saber and the pose are built on the first exchange (a wave of suits must not pay for them at once),
## except for the first suit of a model, whose fist has to be measured ahead of the fight.
func add(unit, now := true) -> void:
	var f := Fighter.new()
	f.unit = unit
	f.body = not "dynamics" in unit
	if f.body:
		f.dyn = BodyDynamics.new()
		f.dyn.unit = unit
	else: f.dyn = unit.dynamics
	fighters[unit] = f
	if now or not MeleePose.knows(unit): _dress(f)
	unit.melee = self
	unit.tree_exiting.connect(func():
		dashers.erase(f)
		fighters.erase(unit))

func _dress(f: Fighter) -> void:
	if f.posed: return
	f.posed = true
	f.pose = MeleePose.attach(f.unit)

## Shot down in the middle of an exchange: put the blade out and forget it.
func drop(f: Fighter) -> void:
	if f.state == S.IDLE: return
	dashers.erase(f)
	f.state = S.IDLE
	f.foe = null
	f.bind = null
	if f.held: f.unit.scripted = false
	f.held = false
	if f.pose != null: f.pose.light(false)

## Draws the blade, the clash light and its sparks once, far ahead, so the first real clash does not stutter.
func warm_up(parent: Node3D, at: Vector3) -> void:
	preload("res://scripts/melee/clash_glare.gd").spawn(parent, at, Color.WHITE, 1.0).feed(at, 1.0)
	preload("res://scripts/melee/cut_fire.gd").warm_up(parent, at)
	var blade: Node3D = preload("res://scripts/melee/beam_saber.gd").make(8.0, 0.0, Color.WHITE)
	parent.add_child(blade)
	blade.global_position = at
	get_tree().create_timer(0.2).timeout.connect(blade.queue_free)
	var trail: MeshInstance3D = preload("res://scripts/melee/melee_pose.gd").trail()
	parent.add_child(trail)
	trail.global_position = at
	trail.mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for p in [Vector3.ZERO, Vector3.RIGHT, Vector3.UP]:
		trail.mesh.surface_set_color(Color.WHITE)
		trail.mesh.surface_add_vertex(p)
	trail.mesh.surface_end()
	get_tree().create_timer(0.2).timeout.connect(trail.queue_free)

func fighter(unit) -> Fighter:
	return fighters.get(unit)

static func is_big(unit) -> bool:
	return unit.profile.id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL, SuitProfile.Id.PENELOPE, SuitProfile.Id.ARIZEUS]

## 12-24 user: a big suit's melee hit always destroys one of these (FlightBody.take_damage).
static func fells(attacker, victim) -> bool:
	return is_big(attacker) and victim.profile.id in [SuitProfile.Id.GUSTAV00, SuitProfile.Id.MESSER_M01, SuitProfile.Id.MESSER_CMD, SuitProfile.Id.MESSER_F01]

## Which way the attacker's blade goes through somebody straight ahead (world, unit length): from the windup to the
## follow-through of its cut. A thrust goes in along `away`, every other cut across the hull.
static func stroke_of(attacker, away: Vector3) -> Vector3:
	var f = attacker.melee.fighter(attacker) if attacker.get("melee") != null else null
	var name: String = f.cut if f != null else "diagonal"
	var from: Dictionary = Moves.CUTS[name][0]
	var to: Dictionary = Moves.CUTS[name][2]
	var way: Vector3 = attacker.global_basis.orthonormalized() * (to.hand + to.blade - from.hand - from.blade)
	if name == "thrust": return away
	return (way - away * way.dot(away)).normalized()

static func girth(unit) -> float:
	for c in unit.get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D: return c.shape.radius
	return 5.0

## Hull centre -> where its blade meets the other one's.
static func front(unit) -> float:
	# Penelope carries her long nose and shoulder units ahead of the chest
	return maxf(unit.profile.target_height * (0.52 if unit.profile.id == SuitProfile.Id.PENELOPE else 0.42), girth(unit) + 2.5)

static func strike_distance(a, b) -> float:
	return front(a) + front(b)

## Shoulder height above the hull centre, for the contact point.
static func chest(unit) -> float:
	return unit.profile.target_height * 0.12

## The unit that is dashing at `unit`, nearest in time (null = none).
func threat_of(unit) -> Fighter:
	var best: Fighter = null
	for g: Fighter in dashers:
		if g.foe == unit and g.unit.alive and (best == null or g.eta < best.eta): best = g
	return best

func busy(unit) -> bool:
	var f := fighter(unit)
	return f != null and f.state != S.IDLE

func _enter(f: Fighter, state: int) -> void:
	if f.state == S.DASH: dashers.erase(f)
	if state == S.DASH: dashers.append(f)
	f.state = state
	f.t = 0.0
	f.leave = false
	f.shove = 0.0
	if f.body and state != S.IDLE and not f.unit.scripted:
		f.held = true
		f.unit.scripted = true # its own AI pauses until the exchange is over
		f.unit.control_input = Vector3.ZERO
	if state == S.IDLE:
		f.foe = null
		f.bind = null
		if f.held: f.unit.scripted = false
		f.held = false
		var d = f.dyn
		d.target_attitude = d.attitude
		d.angular_velocity = Vector3.ZERO
		if f.pose != null: f.pose.light(false)

func _light(f: Fighter) -> void:
	_dress(f)
	if f.pose != null: f.pose.light(true)
	if f.body: Audio.play_3d("beam_saber", f.unit.global_position, -3.0)
	else: f.unit._sfx("beam_saber", -3.0)

func _live(u) -> bool:
	return is_instance_valid(u) and u.alive and fighters.has(u)

# ------------------------------------------------------------------ key press (xi_simulation_player._tick_saber_combo)

## Weapon tick of `unit`, after it moved. The rifle and shield stay locked while slash_left > 0.
func weapon_tick(unit, delta: float) -> void:
	var f := fighter(unit)
	if f == null: return
	if unit.command.saber_pressed: press(unit)
	unit.slash_left = 0.1 if f.state != S.IDLE else 0.0
	if f.state != S.IDLE and unit.shield_up: unit.shield_timer = 0.0001

## `at`: whom a brain wants to attack; a player attacks the locked target.
func press(unit, at = null) -> void:
	var f := fighter(unit)
	if f == null or not unit.alive: return
	if f.state == S.BIND:
		if f.push_cd <= 0.0:
			f.push_cd = PUSH_GAP_S
			var b := f.bind
			if b.same: b.bar += BAR_PUSH * (1.0 if b.a == unit else -1.0)
			elif b.a_big and b.b == unit: b.last_odds += SMALL_LAST_PUSH
		return
	if f.state != S.IDLE: return
	var threat := threat_of(unit)
	if threat != null and threat.eta < GUARD_NEAR_S:
		if f.late > 0.0: return
		f.foe = threat.unit
		_enter(f, S.GUARD)
		_light(f)
		return
	var target = threat.unit if threat != null else (at if at != null else (unit.lock.target if is_instance_valid(unit.lock) else null))
	if not _live(target) or not target.is_hostile_to(unit):
		refused.emit(unit, "没有锁定近战目标")
		return
	if unit.global_position.distance_to(target.global_position) > DASH_RANGE:
		refused.emit(unit, "目标超出近战距离（%d m）" % int(DASH_RANGE))
		return
	f.foe = target
	f.serial += 1
	f.committed = false
	f.track_pos = target.global_position
	f.track_vel = fighter(target).dyn.linear_velocity
	f.vel = f.dyn.linear_velocity
	f.phase = 0.0
	f.cut = Moves.pick(unit.global_basis.inverse() * (target.global_position - unit.global_position), unit.global_basis.inverse() * (f.track_vel - f.vel), f.cut)
	f.eta = _eta(f)
	_enter(f, S.DASH)
	_light(f)

# ------------------------------------------------------------------ motion (xi_simulation_player._physics_process)

func _eta(f: Fighter) -> float:
	return maxf(f.unit.global_position.distance_to(f.track_pos) - strike_distance(f.unit, f.foe), 0.0) / DASH_SPEED

## Takes over the flight model for one tick when a melee state drives the suit. `global_position` is still last tick's.
func steer(unit, delta: float) -> void:
	var f := fighter(unit)
	if f == null: return
	f.t += delta
	f.late = maxf(f.late - delta, 0.0)
	f.safe = maxf(f.safe - delta, 0.0)
	f.push_cd = maxf(f.push_cd - delta, 0.0)
	if not unit.alive: return
	if f.state == S.IDLE:
		if f.dodge != Vector3.ZERO: f.dyn.linear_velocity += f.dodge * (400.0 if f.body else 200.0) * delta
		if f.pose == null or (f.pose.weight <= 0.0 and f.pose.rest()):
			f.shown = Moves.REST
			return
	else:
		unit.ram_guard_left = maxf(unit.ram_guard_left, 0.3) # hulls this close touch; that is not a ramming attack
		if not f.body: _hush(f)
	# FOLLOW goes on when the hit destroyed the foe: cut short, the attacker kept its dash speed and flew into the wreck
	if f.state not in [S.IDLE, S.FOLLOW, S.KNOCK, S.MISS, S.BREAK, S.OPEN] and not _live(f.foe): _enter(f, S.IDLE)
	match f.state:
		S.DASH: _dash(f, delta)
		S.FOLLOW:
			f.vel *= exp(-1.5 * delta) # stays where it struck; the loser flies off
			_drive(f, delta)
			if f.t >= FOLLOW_S: _enter(f, S.IDLE)
		S.MISS:
			f.vel *= exp(-1.2 * delta)
			_drive(f, delta)
			if f.t >= MISS_S: _enter(f, S.IDLE)
		S.GUARD:
			_face(f, f.foe.global_position, 9.0, delta)
			if f.t >= GUARD_S:
				f.late = GUARD_LATE_S
				_enter(f, S.IDLE)
		S.BIND: _bind(f, delta)
		S.BREAK:
			f.vel *= exp(-0.8 * delta)
			_drive(f, delta)
			if _live(f.foe): _face(f, f.foe.global_position, 6.0, delta)
			if f.t >= BREAK_S: _enter(f, S.IDLE)
		S.OPEN:
			f.vel *= exp(-1.0 * delta)
			_drive(f, delta)
			if f.t >= OPEN_S: _enter(f, S.IDLE)
		S.KNOCK:
			f.vel *= exp(-1.6 * delta)
			_drive(f, delta)
			if f.t >= KNOCK_S: _enter(f, S.IDLE)
	_animate(f, delta)

## The suit's own weapons stay quiet during an exchange and the arms leave the stowed flight form.
func _hush(f: Fighter) -> void:
	var cmd = f.unit.command
	cmd.cruise = false
	if f.ai:
		for key in ["missile_salvo", "missile_single", "missile_stream", "funnel_pressed", "funnel_held", "flak_pressed", "shield_held", "vulcan_held"]: cmd.set(key, false)

## steer() for an AI FlightBody, from its _before_flight_move(): writes the velocity and attitude of this tick.
func steer_body(unit, delta: float) -> bool:
	var f := fighter(unit)
	if f == null: return false
	var d: BodyDynamics = f.dyn
	d.position = unit.global_position + unit.fm.velocity * delta
	d.attitude = unit.global_basis.orthonormalized()
	steer(unit, delta)
	if f.state == S.IDLE: return f.dodge != Vector3.ZERO
	unit.fm.velocity = (d.position - unit.global_position) / delta
	unit.fm.speed = minf(unit.fm.velocity.length(), unit.fm.max_speed)
	unit.fm.boosting = f.state in [S.DASH, S.BIND, S.BREAK]
	unit.global_basis = d.attitude
	return true

## `vel` turned aside where it would run into a building or the ground within `secs`.
func _clear_way(unit, vel: Vector3, secs: float) -> Vector3:
	var from: Vector3 = unit.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + vel * secs + vel.normalized() * 20.0, FlightBody.WORLD_LAYER, [unit.get_rid()])
	var hit: Dictionary = unit.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty(): return vel
	return vel.slide(hit.normal) * 0.7 + hit.normal * 40.0 + Vector3.UP * 30.0

func _drive(f: Fighter, delta: float) -> void:
	var d = f.dyn
	if f.body and f.unit.global_position.y < LOW_M and f.vel.y < 0.0 and FlightBody.map_has_ground(): f.vel.y = 0.0
	d.position = f.unit.global_position + f.vel * delta
	d.linear_velocity = f.vel
	d.thrust_acceleration = Vector3.ZERO

func _face(f: Fighter, at: Vector3, rate: float, delta: float) -> void:
	var to: Vector3 = at - f.unit.global_position
	if to.length_squared() < 1.0: return
	var d = f.dyn
	var up: Vector3 = Vector3.UP if absf(to.normalized().y) < 0.9 else d.attitude.y
	d.attitude = d.attitude.orthonormalized().slerp(Aim.safe_basis(to.normalized(), up, d.attitude.z), 1.0 - exp(-rate * delta)).orthonormalized()
	d.target_attitude = d.attitude
	d.cruise_heading = d.attitude
	d.angular_velocity = Vector3.ZERO

func _dash(f: Fighter, delta: float) -> void:
	var u = f.unit
	var foe = f.foe
	var head_on: bool = _live(foe) and fighter(foe).state == S.DASH and fighter(foe).foe == u
	f.eta = _eta(f)
	# a raised guard is met, not slipped past: otherwise a parry made while manoeuvring turns into a miss
	var guarded: bool = _live(foe) and fighter(foe).state == S.GUARD and fighter(foe).foe == u
	if f.eta > COMMIT_S or head_on or guarded:
		f.track_pos = foe.global_position
		f.track_vel = fighter(foe).dyn.linear_velocity
	else:
		f.committed = true
		f.track_vel = f.track_vel.move_toward(fighter(foe).dyn.linear_velocity, TRACK_ACC * delta)
		f.track_pos += f.track_vel * delta
	var to: Vector3 = f.track_pos - u.global_position
	var reach := strike_distance(u, foe)
	var left := to.length() - reach
	var speed := DASH_SPEED * smoothstep(0.0, DASH_RAMP_S, f.t)
	var want := (Vector3.ZERO if head_on else f.track_vel) + to.normalized() * speed
	f.vel = f.vel.lerp(want.limit_length(DASH_TOP), smoothstep(0.0, DASH_RAMP_S, f.t))
	_drive(f, delta)
	_face(f, f.track_pos, 10.0, delta)
	f.phase = clampf(1.0 - (f.eta * (0.5 if head_on else 1.0)) / SWING_S, 0.0, 1.0)
	if left > speed * delta:
		if f.t > DASH_MAX_S: _miss(f)
		return
	f.phase = 1.0
	# judge from where this step ends, not from where it began (up to 7 m further back)
	f.dyn.position = f.track_pos - to.normalized() * reach
	var gap: float = f.dyn.position.distance_to(foe.global_position)
	if gap <= reach + REACH_SLACK + (DASH_SPEED * 2.0 * delta if head_on or guarded else 0.0): _contact(f, head_on)
	else: _miss(f)

func _miss(f: Fighter) -> void:
	misses += 1
	_enter(f, S.MISS)
	missed.emit(f.unit)

## The blade arrives: did the target answer?
func _contact(f: Fighter, head_on: bool) -> void:
	var g := fighter(f.foe)
	if g.safe > 0.0 or g.state == S.KNOCK:
		_miss(f)
		return
	if not (head_on or (g.state == S.GUARD and g.foe == f.unit)):
		_hit(f, g)
		return
	var first := f
	var second := g
	if head_on and g.t > f.t: # the other one pressed first
		first = g
		second = f
	if is_big(first.unit) and not is_big(second.unit) and rng.randf() > SMALL_PARRY_ODDS:
		_flash(first, second)
		_hit(first, second)
		return
	_start_bind(first, second)

func _hit(f: Fighter, g: Fighter) -> void:
	hits += 1
	if g.unit.has_pedal() or g.unit.is_carried(): g.unit.release_pedal() # struck off the board
	if g.state == S.BIND: # a third suit strikes into a bind: the other one is left standing
		var other := fighter(g.foe)
		if other != null and other != f and other.bind == g.bind:
			_enter(other, S.OPEN)
			other.vel = g.bind.vel
	var share := DMG_SAME
	if is_big(f.unit) != is_big(g.unit): share = DMG_BIG_TO_SMALL if is_big(f.unit) else DMG_SMALL_TO_BIG
	var away: Vector3 = (g.unit.global_position - f.unit.global_position).normalized()
	var base: Vector3 = f.track_vel if f.state == S.DASH else f.vel
	if f.phase < 1.0: f.phase = 1.0
	_enter(f, S.FOLLOW)
	f.foe = g.unit
	f.vel = base
	g.vel = base + away * KNOCK_SPEED * (0.7 if is_big(g.unit) and not is_big(f.unit) else 1.0) + Vector3.UP * 30.0
	g.vel = _clear_way(g.unit, g.vel, 0.6)
	_enter(g, S.KNOCK)
	g.safe = KNOCK_S + SAFE_S
	if g.pose != null: g.pose.light(false)
	g.unit._stagger_timer = maxf(g.unit._stagger_timer, KNOCK_S)
	var at: Vector3 = g.unit.global_position - away * girth(g.unit) + g.unit.global_basis.y * chest(g.unit)
	if is_instance_valid(fx_parent):
		# rides on the loser; a world-fixed fireball flew through the camera
		preload("res://scripts/melee/clash_glare.gd").spawn(g.unit, at, FX.saber_tint_of(f.unit.profile.saber_beam_color), f.unit.profile.target_height / 28.0).feed(at, 1.0)
	Audio.play_3d("saber_impact", at, 0.0)
	_shake(f.unit, 0.5)
	_shake(g.unit, 1.0)
	struck.emit(f.unit, g.unit)
	g.unit.take_damage(g.unit.max_hp * share, f.unit, Damage.Type.SABER)
	# The Classic saber's penalties (4 s slow-down, 3 s without saber) are not in these rules: they would stop the
	# knock-back of an AI suit and tell the player that the saber is locked while it is not.
	g.unit.melee_guard.slow_left = 0.0
	g.unit.melee_guard.impact_left = 0.0

## Suit-sized flash and sparks; the shared clash / slash rings are 50 m wide and hide both suits at this range.
func _spark(at: Vector3, power: float, tint: Color) -> void:
	FX.hit_spark(fx_parent, at, power)
	var s := Sprite3D.new()
	s.texture = preload("res://scripts/simulation/xi_beam.gd").MUZZLE_FLARE_NOSTAR
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.shaded = false
	s.modulate = Color(tint.r * 2.0, tint.g * 2.0, tint.b * 2.0)
	s.pixel_size = 26.0 * power / s.texture.get_width()
	fx_parent.add_child(s)
	s.global_position = at
	var tw := s.create_tween().set_parallel()
	tw.tween_property(s, "scale", Vector3.ONE * 1.5, 0.18)
	tw.tween_property(s, "modulate:a", 0.0, 0.18)
	tw.chain().tween_callback(s.queue_free)

func _shake(unit, amount: float) -> void:
	if is_instance_valid(unit.get("camera")) and unit.camera.has_method("add_shake"): unit.camera.add_shake(amount)

## `spark` off inside a bind: both suits fly on together and clash_glare.gd moves with the blades.
func _flash(f: Fighter, g: Fighter, spark := true) -> void:
	var at: Vector3 = (f.unit.global_position + g.unit.global_position) * 0.5 + Vector3.UP * chest(g.unit)
	if spark and is_instance_valid(fx_parent): _spark(at, 0.6, Color(0.85, 0.97, 1.0))
	Audio.play_saber_clash(at)
	_shake(f.unit, 0.6)
	_shake(g.unit, 0.6)

# ------------------------------------------------------------------ bind

func _start_bind(first: Fighter, second: Fighter) -> void:
	clashes += 1
	var b := Bind.new()
	b.a = first.unit
	b.b = second.unit
	b.a_big = is_big(b.a)
	b.same = b.a_big == is_big(b.b)
	if not b.same:
		b.limit = BIG_BIND_S if b.a_big else SMALL_BIND_S
		b.last_odds = SMALL_LAST_ODDS
		b.fate = rng.randf_range(0.45, BIG_BIND_S) if b.a_big else SMALL_BIND_S
	b.axis = (b.b.global_position - b.a.global_position).normalized()
	b.mid = b.a.global_position + b.axis * (front(b.a) + (b.a.global_position.distance_to(b.b.global_position) - strike_distance(b.a, b.b)) * 0.5)
	b.contact = b.mid + Vector3.UP * (chest(b.a) + chest(b.b)) * 0.5
	b.vel = second.dyn.linear_velocity.limit_length(250.0) * 0.6 + b.axis * 40.0
	b.cut = first.cut
	b.spin = rng.randf_range(0.18, 0.32) * (1.0 if rng.randf() < 0.5 else -1.0)
	for f: Fighter in [first, second]:
		f.foe = b.b if f == first else b.a
		_enter(f, S.BIND)
		f.bind = b
		f.back_held = 0.0
		_light(f)
	_flash(first, second, false)
	clashed.emit(b.a, b.b)

func _bind(f: Fighter, delta: float) -> void:
	var b := f.bind
	var u = f.unit
	f.back_held = f.back_held + delta if not f.ai and u.command.translation.z > 0.5 else 0.0
	if ((f.leave and fighter(f.foe).shove < SHOVE_HOLDS) or f.back_held > 0.1) and b.t > 0.15:
		_break_off(f)
		return
	var now := Engine.get_physics_frames()
	if b.tick != now: # once per tick, by whichever of the two comes first
		b.tick = now
		_advance_bind(b, delta)
		if f.state != S.BIND: return
	var sign_ := -1.0 if u == b.a else 1.0
	var spot: Vector3 = b.mid + b.axis * sign_ * front(u) + Vector3.DOWN * u.profile.target_height * 0.05 * (f.pose.strain + 0.6 * f.pose.slip if f.pose != null else 0.0)
	var d = f.dyn
	d.position = u.global_position.lerp(spot, 1.0 - exp(-22.0 * delta)) + b.vel * delta * exp(-22.0 * delta)
	d.linear_velocity = b.vel + b.axis * b.drive
	d.thrust_acceleration = b.axis * -sign_ * 100.0 * f.shove
	f.vel = b.vel
	_face(f, u.global_position + b.axis * -sign_ * 100.0, 16.0, delta)

## 0..1, how far `unit` has won this bind; without a parry bar it follows the clock.
static func share_of(b: Bind, unit) -> float:
	if b.same: return clampf(b.bar if b.a == unit else 1.0 - b.bar, 0.0, 1.0)
	return 0.5 + 0.5 * clampf(b.t / b.limit, 0.0, 1.0) * (1.0 if is_big(unit) else -1.0)

## How hard-pressed a suit looks at this disadvantage (0..1): nothing near the balance, everything well before defeat.
static func strain_of(weak: float) -> float:
	return smoothstep(0.1, 0.8, weak)

func _advance_bind(b: Bind, delta: float) -> void:
	b.t += delta
	b.vel *= exp(-0.5 * delta)
	# the one ahead drives the other back; both turn slowly round each other
	var shove := fighter(b.a).shove - fighter(b.b).shove # > 0: a pushes
	b.drive = shove * SHOVE_SPEED
	var against := b.vel.dot(b.axis) * signf(shove)
	if against < 0.0: b.vel -= b.axis * signf(shove) * against * (1.0 - exp(-8.0 * absf(shove) * delta)) # first stops what comes at it
	var push := clampf(((b.bar - 0.5) * 2.0 if b.same else (1.0 if b.a_big else -0.6)) + shove * 0.8, -1.0, 1.0)
	b.lean = lerpf(b.lean, push, 1.0 - exp(-(6.0 if b.same else 2.5) * delta))
	if int(b.t * 4.0) != int((b.t - delta) * 4.0): # not into a tower while the two push each other along
		var going := b.vel + b.axis * (b.lean * 34.0 + b.drive)
		var way := _clear_way(b.a, going, 1.2)
		if way != going: b.vel = way
	b.mid += (b.vel + b.axis * (b.lean * 34.0 + b.drive)) * delta
	b.axis = b.axis.rotated(Vector3.UP, b.spin * delta).normalized()
	b.axis.y = lerpf(b.axis.y, 0.0, 1.0 - exp(-1.5 * delta))
	b.axis = b.axis.normalized()
	var lift := (chest(b.a) + chest(b.b)) * 0.5
	var weak := absf(b.lean) if b.lean * push > 0.0 or b.same else 0.0
	var was := b.slip
	b.slip = strain_of(weak) * pow(maxf(sin(b.t * 5.3) * sin(b.t * 3.1 + 1.0), 0.0), 2.0)
	if was < 0.3 and b.slip >= 0.3:
		Audio.play_saber_clash(b.contact, -8.0, 1.25, 8000.0)
		_shake(b.b if b.lean > 0.0 else b.a, 0.35)
	b.contact = b.mid + Vector3.UP * lift + b.axis * (b.lean * YIELD + signf(b.lean) * b.slip * 0.05) * minf(b.a.profile.target_height, b.b.profile.target_height) + Vector3(sin(b.t * 41.0), sin(b.t * 53.0), sin(b.t * 47.0)) * 0.12
	if is_instance_valid(fx_parent) and "glare" not in bench_off:
		if not is_instance_valid(b.glare):
			b.glare = preload("res://scripts/melee/clash_glare.gd").spawn(fx_parent, b.contact, FX.saber_tint_of(b.a.profile.saber_beam_color).lerp(FX.saber_tint_of(b.b.profile.saber_beam_color), 0.5), minf(b.a.profile.target_height, b.b.profile.target_height) / 28.0)
			b.glare.sound()
		b.glare.feed(b.contact, 1.0 + 0.9 * absf(shove), b.axis * clampf(b.lean + shove, -1.0, 1.0))
	if b.same:
		b.bar += (BAR_DRIFT + SHOVE_BAR * shove) * delta
		if b.bar >= 1.0 or b.bar <= 0.0 or b.t >= b.limit:
			_finish(b, b.bar >= 0.5, "招架条")
	elif b.a_big:
		if shove > 0.0: # overruns it sooner, and surely
			b.t += shove * delta
			b.last_odds = 0.0
		else: b.last_odds -= shove * 0.3 * delta # the small one holds out
		if b.t >= b.fate:
			if rng.randf() < b.last_odds: _draw(b)
			else: _finish(b, true, "大型机压制")
	else:
		b.t += maxf(-shove, 0.0) * delta
		if b.t >= b.limit: _finish(b, false, "未及时脱离")

func _finish(b: Bind, a_wins: bool, why: String) -> void:
	var win := fighter(b.a if a_wins else b.b)
	var lose := fighter(b.b if a_wins else b.a)
	win.cut = b.cut
	win.phase = 0.4
	win.vel = b.vel
	var far := (b.axis if a_wins else -b.axis) * KNOCK_SPEED * SHOVE_KNOCK * win.shove
	_hit(win, lose)
	lose.vel += far
	bind_ended.emit(win.unit, lose.unit, why)

## The small suit lasted: both are thrown apart, nobody is hurt.
func _draw(b: Bind) -> void:
	for u in [b.a, b.b]:
		var f := fighter(u)
		_enter(f, S.BREAK)
		f.foe = b.b if u == b.a else b.a
		f.vel = b.vel + b.axis * (-1.0 if u == b.a else 1.0) * BREAK_SPEED * 0.7
	_flash(fighter(b.a), fighter(b.b))
	bind_ended.emit(null, null, "小型机撑住，双方弹开")

func _break_off(f: Fighter) -> void:
	var b := f.bind
	var g := fighter(f.foe)
	var away: Vector3 = (f.unit.global_position - f.foe.global_position).normalized()
	var foe = f.foe
	_enter(f, S.BREAK)
	f.foe = foe
	f.vel = _clear_way(f.unit, b.vel + away * BREAK_SPEED, BREAK_S)
	if g != null:
		_enter(g, S.OPEN)
		g.foe = f.unit
		g.vel = b.vel
	bind_ended.emit(null, null, "%s 脱离" % f.unit.profile.display_name)

# ------------------------------------------------------------------ pose

func _animate(f: Fighter, delta: float) -> void:
	var p := f.pose
	if p == null: return
	var small := not is_big(f.unit)
	var set_: Variant = Moves.Small if small else Moves
	if f.shown.has("off") != small: f.shown = set_.REST
	var want: Dictionary = set_.REST
	var on := 1.0
	var rate := 14.0
	var lock := 0.0
	var strain := 0.0
	var slip := 0.0
	var glow := 1.0
	match f.state:
		S.IDLE: on = 0.0
		S.DASH:
			want = set_.CARRY if f.eta > 0.42 else Moves.cut(f.cut, f.phase, small)
			if f.phase > 0.0: rate = 45.0
		S.FOLLOW, S.MISS:
			f.phase = minf(f.phase + delta / 0.15, 2.0)
			want = Moves.cut(f.cut, f.phase, small)
			rate = 45.0
			if f.t > (FOLLOW_S if f.state == S.FOLLOW else MISS_S) - 0.2: on = 0.0
		S.GUARD:
			want = set_.GUARD
			rate = 24.0
		S.BIND:
			var b := f.bind
			lock = 1.0
			p.line = Moves.CROSS[b.cut]
			p.contact = b.contact
			var base: Dictionary = Moves.cut(b.cut, 0.8, small)
			var mine := b.lean * (1.0 if f.unit == b.a else -1.0)
			strain = strain_of(-mine)
			slip = b.slip if mine < 0.0 else 0.0
			var shiver := 0.5 + 2.2 * strain
			# the stronger leans in; the other hardly leans back, its shoulder, knees and grip give way (melee_pose.gd)
			base["pitch"] = -3.0 - 9.0 * maxf(mine, 0.0) + 4.0 * strain + shiver * 0.5 * sin(b.t * 19.0)
			base["twist"] += (13.0 + 8.0 * slip / maxf(strain, 0.01)) * strain - 6.0 * maxf(mine, 0.0) + shiver * sin(b.t * 31.0)
			base["roll"] += 9.0 * strain + shiver * 0.6 * sin(b.t * 27.0)
			if small: # planted in the lunge of the hit, not half-way out of the windup
				for key in ["legL", "legR"]: base[key] = Moves.Small.CUTS[b.cut][1][key]
				base["lean"] = -9.0 - 9.0 * maxf(mine, 0.0) + 7.0 * strain
			if f.unit._gustav_jets != null and "push" in f.unit._gustav_jets: f.unit._gustav_jets.push = 1.0 # engines hold the push
			glow = 1.9 + 0.4 * maxf(mine, 0.0) - strain * (0.75 + 0.35 * sin(b.t * 47.0) * sin(b.t * 29.0))
			want = base
			rate = 40.0
		S.BREAK: want = set_.GUARD
		S.OPEN: want = Moves.cut(f.cut, 1.6, small)
		S.KNOCK:
			want = set_.FLAIL
			rate = 20.0
			if f.t > KNOCK_S - 0.3: on = 0.0
	p.swinging = (f.state == S.DASH and f.phase > 0.0) or (f.state in [S.FOLLOW, S.MISS] and f.phase < 2.0)
	f.shown = Moves.mix(f.shown, want, 1.0 - exp(-rate * delta))
	p.pose = f.shown
	p.contact_w = lock if f.state == S.BIND else move_toward(p.contact_w, 0.0, delta * 9.0)
	if p.blade != null: p.blade.boost = glow
	p.strain = move_toward(p.strain, strain, delta * 4.0)
	p.slip = slip
	p.weight = move_toward(p.weight, on, delta * (10.0 if on > 0.0 else 5.0))
