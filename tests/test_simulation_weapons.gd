extends SceneTree
const Weapon = preload("res://scripts/simulation/weapon_controller.gd")
const Snapshot = preload("res://scripts/simulation/muzzle_snapshot.gd")
const Command = preload("res://scripts/simulation/control_command.gd")
var passed := 0
var failed := 0
func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("WEAPON_UNIT ","PASS " if ok else "FAIL ",message)
func _initialize() -> void:
	var w = Weapon.new()
	w.mode = Weapon.Mode.AUTO # 12-18: tap / hold gate checks use the internal repeat mode
	var c = Command.new()
	var s = Snapshot.new()
	s.valid = true
	s.tick_id = 7
	s.raised = true
	c.primary_pressed = true
	w.prepare(c,1.0/60)
	check(not w.authorize(s,7),"tap cannot fire before raising")
	c.primary_pressed = false
	for i in 25: w.prepare(c,1.0/60)
	check(w.authorize(s,7),"released tap remains buffered until raised")
	s.alignment_error = 1.0
	s.aim_limit = true
	check(w.authorize(s,7),"alignment and aim limit do not replace raising gate")
	check(not w.authorize(s,8),"stale muzzle snapshot rejected")
	w.committed(s)
	check(w.ammo == 5 and w.shots.size() == 1,"success consumes one round and records one shot")
	for i in 60: w.prepare(c,1.0/60)
	check(not w.authorize(s,7),"released tap never repeats")
	c.primary_held = true
	for i in 30: w.prepare(c,1.0/60)
	check(w.authorize(s,7),"held trigger maintains raised readiness")
	w.cancel_requests()
	check(not w.authorize(s,7),"control loss cancels pending fire")
	c.primary_held = false
	c.reload_requested = true
	w.prepare(c,1.0/60)
	check(w.reload_left > 0 and not w.authorize(s,7),"reload blocks firing")
	c.reload_requested = false
	for i in 180: w.prepare(c,1.0/60)
	check(w.ammo == w.capacity,"combat owns reload completion")
	_d7(s)
	print("WEAPON_UNIT_RESULT ",passed," PASS / ",failed," FAIL")
	quit(0 if failed == 0 else 1)

## Fire `w` as long as it authorizes, stepping 1/60 s; returns shots fired within `frames`.
func _run(w, c, s, frames: int) -> int:
	var n := 0
	for i in frames:
		w.prepare(c, 1.0/60)
		c.primary_pressed = false
		c.primary_released = false
		c.rifle_mode_step = 0
		if w.authorize(s, 7):
			w.committed(s)
			n += 1
	return n

func _d7(s) -> void:
	var c = Command.new()
	var w = Weapon.new()
	w.capacity = 30
	w.ammo = 30
	w.interval = 0.3
	check(w.mode == Weapon.Mode.CHARGE and Weapon.MODE_NAMES[w.mode] == "AUTO", "D7 default mode = the charge mode, shown as AUTO (12-18)")
	c.rifle_mode_step = -1
	w.prepare(c, 1.0/60)
	c.rifle_mode_step = 0
	check(w.mode == Weapon.Mode.BURST, "D7 wheel up -> BURST")
	c.primary_pressed = true
	var n := _run(w, c, s, 60)
	check(n == 3 and w.ammo == 27, "D7 BURST: one press = 3 rounds from the shared magazine (%d, ammo %d)" % [n, w.ammo])
	check(_run(w, c, s, 60) == 0, "D7 BURST: no repeat without a new press")
	w.mode = Weapon.Mode.AUTO # 12-18: internal repeat mode (Gustav), no longer on the wheel
	c.primary_held = true
	n = _run(w, c, s, 150)
	check(w.mode == Weapon.Mode.AUTO and n == 5 and w.overheated and w.reload_left > 0.0, "D7 AUTO: held fire overheats after 5 shots and forces a reload (%d)" % n)
	c.primary_held = false
	_run(w, c, s, 200)
	check(not w.overheated and w.heat == 0.0 and w.ammo == 30, "D7 AUTO: reload clears heat")
	c.primary_held = true
	_run(w, c, s, 40)
	c.primary_held = false
	var h: float = w.heat
	_run(w, c, s, 60)
	check(h > 0.0 and w.heat < h, "D7 AUTO: heat cools when the trigger is released")
	w.mode = Weapon.Mode.BURST
	c.rifle_mode_step = 1
	w.prepare(c, 1.0/60)
	c.rifle_mode_step = 0
	check(w.mode == Weapon.Mode.CHARGE, "D7 wheel down BURST -> AUTO (charge), the old repeat AUTO is skipped")
	c.primary_held = true
	n = _run(w, c, s, 120)
	check(n == 0 and w.charge >= 0.99, "D7 CHARGE: holding charges without firing (charge %.2f)" % w.charge)
	var ammo0: int = w.ammo
	c.primary_held = false
	c.primary_released = true
	n = _run(w, c, s, 5)
	check(n == 1 and ammo0 - w.ammo == 3 and w.charge == 0.0, "D7 CHARGE: release fires once, full charge costs 3 energy")
	c.rifle_mode_step = 5
	w.prepare(c, 1.0/60)
	c.rifle_mode_step = 0
	check(w.mode == Weapon.Mode.STREAM, "D7 wheel down past the end stops at STREAM (12-10: no wrap)")
	c.rifle_mode_step = -5
	w.prepare(c, 1.0/60)
	c.rifle_mode_step = 0
	check(w.mode == Weapon.Mode.BURST, "D7 wheel up past the end stops at BURST (12-10: no wrap)")
