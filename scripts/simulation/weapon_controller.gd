extends RefCounted
enum State { LOW, RAISING, HELD, FIRING, LOWERING, RELOADING }
var state := State.LOW
var raise_amount := 0.0
var ammo := 6
var capacity := 6
var cooldown := 0.0
var reload_left := 0.0
var interval := 0.22
var reload_seconds := 2.0
var hold_left := 0.0
var wants_fire := false
var shots: Array[Dictionary] = []
var last_rejection := ""
var request_left := 0.0
var reload_pending := false
# D7: wheel-selected rifle modes sharing one energy magazine (ammo/capacity).
enum Mode { BURST, AUTO, CHARGE, STREAM }
const MODE_NAMES := ["BURST", "RAPID", "AUTO", "STREAM"]
## 12-18 user: the old AUTO (hold = repeat) is gone from the wheel and the charge mode is now called AUTO.
## Mode.AUTO stays as an internal mode (Gustav's rifle, smoke tests); the player only reaches these:
const WHEEL_MODES := [Mode.BURST, Mode.CHARGE, Mode.STREAM]
const STREAM_HEAT_TIME := 4.0 # 12-11 user: continuous beam; s of firing until overheat -> forced reload
const BURST_ROUNDS := 3
const BURST_GAP := 0.09 # s between rounds inside a burst
const HEAT_PER_SHOT := 0.2 # AUTO: 5 back-to-back shots overheat
const HEAT_COOL := 0.5 # /s while the trigger is not held in AUTO
const CHARGE_TIME := 1.5 # s to full charge
const CHARGE_EXTRA_COST := 2 # full charge costs 1 + 2 energy
var mode := Mode.CHARGE # shown as "AUTO" (12-18 user); Mode.AUTO = the pre-D7 repeat behaviour, internal only
var heat := 0.0 # 0..1, AUTO only
var overheated := false # forced reload running because heat hit 1
var charge := 0.0 # 0..1, CHARGE only; frozen at authorize, reset on commit
var burst_left := 0
var _charge_release := false

func request_reload() -> bool:
	if ammo >= capacity or reload_left > 0.0: return false
	reload_pending = true
	return true

func cancel_requests() -> void:
	request_left = 0.0
	wants_fire = false

func prepare(command, dt: float) -> void:
	cooldown = maxf(0.0,cooldown-dt)
	request_left = maxf(0.0,request_left-dt)
	if command.rifle_mode_step != 0:
		var at := WHEEL_MODES.find(mode) if mode != Mode.AUTO else WHEEL_MODES.find(Mode.CHARGE)
		mode = WHEEL_MODES[clampi(at + command.rifle_mode_step, 0, WHEEL_MODES.size() - 1)] # 12-10 user: no wrap
		charge = 0.0
		burst_left = 0
		_charge_release = false
	if command.primary_pressed: request_left = 0.8
	if mode not in [Mode.AUTO, Mode.STREAM] or not command.primary_held:
		if not overheated: heat = maxf(0.0, heat - HEAT_COOL * dt)
	if (command.reload_requested or reload_pending) and ammo < capacity and reload_left <= 0.0:
		reload_left = reload_seconds
		reload_pending = false
		cancel_requests()
		burst_left = 0
		charge = 0.0
		_charge_release = false
	if reload_left > 0.0:
		reload_left = maxf(0.0,reload_left-dt)
		if reload_left == 0.0:
			ammo = capacity
			heat = 0.0
			overheated = false
		state = State.RELOADING
		raise_amount = move_toward(raise_amount,0.0,dt/0.3)
		wants_fire = false
		return
	match mode:
		Mode.AUTO: wants_fire = command.primary_held or request_left > 0.0
		Mode.BURST: wants_fire = burst_left > 0 or request_left > 0.0
		Mode.CHARGE:
			if command.primary_held and raise_amount >= 1.0: charge = minf(charge + dt / CHARGE_TIME, 1.0)
			if command.primary_released: _charge_release = true
			wants_fire = _charge_release
		Mode.STREAM: wants_fire = command.primary_held
	var aiming: bool = command.fps_aim or wants_fire or (mode == Mode.CHARGE and command.primary_held)
	if aiming: hold_left = 0.7
	else: hold_left = maxf(0.0,hold_left-dt)
	var up := aiming or hold_left > 0.0
	raise_amount = move_toward(raise_amount,1.0 if up else 0.0,dt/0.35)
	state = State.RAISING if up and raise_amount < 1.0 else (State.HELD if up else (State.LOWERING if raise_amount > 0.0 else State.LOW))

func authorize(snapshot, tick: int) -> bool:
	last_rejection = ""
	if not wants_fire: return false
	if reload_left > 0.0: last_rejection = "reloading"
	elif raise_amount < 1.0: last_rejection = "raising"
	elif cooldown > 0.0: last_rejection = "cooldown"
	elif ammo <= 0: last_rejection = "empty"
	elif not snapshot.authorizes(tick): last_rejection = "muzzle invalid, unreachable, or stale"
	return last_rejection.is_empty()

## STREAM: the beam is on this tick; heat builds, full heat forces a reload.
func stream_tick(dt: float) -> void:
	state = State.FIRING
	heat += dt / STREAM_HEAT_TIME
	if heat >= 0.999:
		heat = 1.0
		overheated = true
		reload_pending = true
		if ammo >= capacity: ammo = capacity - 1 # request path needs a non-full magazine to start the reload

## Energy this shot takes from the shared magazine (charge shots cost more, capped by what is left).
func shot_cost() -> int:
	return mini(1 + roundi(charge * CHARGE_EXTRA_COST), maxi(ammo, 1)) if mode == Mode.CHARGE else 1

func committed(snapshot) -> void:
	request_left = 0.0
	ammo -= shot_cost()
	cooldown = interval
	match mode:
		Mode.BURST:
			burst_left = BURST_ROUNDS - 1 if burst_left == 0 else burst_left - 1
			if burst_left > 0: cooldown = BURST_GAP
		Mode.AUTO:
			heat += HEAT_PER_SHOT
			if heat >= 0.999:
				heat = 1.0
				overheated = true
				reload_pending = true # forced reload
		Mode.CHARGE:
			charge = 0.0
			_charge_release = false
	state = State.FIRING
	shots.append({"tick":snapshot.tick_id,"origin":snapshot.transform.origin,"forward":snapshot.forward,"source":snapshot.source})
	if shots.size() > 128: shots.pop_front()
