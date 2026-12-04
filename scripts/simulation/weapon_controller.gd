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
	if command.primary_pressed: request_left = 0.8
	if (command.reload_requested or reload_pending) and ammo < capacity and reload_left <= 0.0:
		reload_left = reload_seconds
		reload_pending = false
		cancel_requests()
	if reload_left > 0.0:
		reload_left = maxf(0.0,reload_left-dt)
		if reload_left == 0.0: ammo = capacity
		state = State.RELOADING
		raise_amount = move_toward(raise_amount,0.0,dt/0.3)
		wants_fire = false
		return
	wants_fire = (command.primary_held or request_left > 0.0) and not command.head_look
	var aiming: bool = command.fps_aim or wants_fire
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

func committed(snapshot) -> void:
	request_left = 0.0
	ammo -= 1
	cooldown = interval
	state = State.FIRING
	shots.append({"tick":snapshot.tick_id,"origin":snapshot.transform.origin,"forward":snapshot.forward,"source":snapshot.source})
	if shots.size() > 128: shots.pop_front()
