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
	print("WEAPON_UNIT_RESULT ",passed," PASS / ",failed," FAIL")
	quit(0 if failed == 0 else 1)
