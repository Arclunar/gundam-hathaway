extends RefCounted
## --melee-board-test (dev only, with --player-gustav): the autopilot flies until somebody dashes at the player on its
## board, then lets go of everything, like a player who does not react. Struck off the first time it calls the board
## back (N), the second time it does not and falls into the sea. Its hull is kept full, so only the sea can end it.
const LIMIT_S := 400.0

func run(front) -> void:
	var tb = front.tb
	var tree: SceneTree = tb.get_tree()
	for i in 3000:
		await tree.process_frame
		if is_instance_valid(tb.player) and tb.hud != null and not tb.resetting and tb.player.controls_enabled: break
	Settings.first_person = false
	seed(7)
	tb._set_pilot(true)
	var me = tb.player
	var sys = front.melee
	var log_ := func(text: String): print("MELEE_BOARD %6.1f s  %s" % [front.brain._clock, text])
	var ends := [0]
	var at_sea := [false]
	me.destroyed.connect(func(_k):
		ends[0] += 1
		at_sea[0] = me.global_position.y <= me.CRASH_SEA_Y
		log_.call("destroyed, height %d m" % int(me.global_position.y)))
	me.notice.connect(func(text, _s): log_.call("notice: %s" % text))
	print("MELEE_FILM from frame ", Engine.get_process_frames())
	var struck := 0
	var recalled := false
	var called := 0.0 # clock of the N press, 0 = none pending
	var mounted := false # last tick
	var hit := [false]
	sys.struck.connect(func(_a, b): if b == me: hit[0] = true)
	var note := 0.0
	while front.brain._clock < LIMIT_S:
		await tree.physics_frame
		if not is_instance_valid(me) or not me.alive: break
		me.max_hp = 1.0e6 # several hits in one tick must not end it either
		me.hp = me.max_hp
		if me.has_pedal(): me.pedal_owner().hp = me.pedal_owner().max_hp
		var clock: float = front.brain._clock
		if hit[0]:
			hit[0] = false
			if mounted:
				struck += 1
				log_.call("struck off the board (%d), still on it: %s, height %d m, %d m/s" % [struck, me.has_pedal(), int(me.global_position.y), int(me.dynamics.linear_velocity.length())])
				called = clock + 1.0 if struck == 1 else 0.0
				if struck == 2: _over_the_sea(me)
			else: log_.call("struck while off the board")
		if called > 0.0 and clock > called:
			called = 0.0
			recalled = true
			me.pedal_action()
		if recalled and me.has_pedal():
			recalled = false
			log_.call("back on the board after the call, height %d m" % int(me.global_position.y))
			tb._set_pilot(true)
		mounted = me.has_pedal()
		var threat = sys.threat_of(me)
		if threat != null and mounted and me.auto_pilot != null:
			tb._set_pilot(false)
			log_.call("dash at the player from %d m, hands off, %d m/s" % [int(threat.unit.global_position.distance_to(me.global_position)), int(me.dynamics.linear_velocity.length())])
		elif threat == null and mounted and me.auto_pilot == null and not recalled:
			log_.call("not hit, still on the board")
			tb._set_pilot(true)
		if struck >= 2 and clock > note:
			note = clock + 1.0
			log_.call("falling: height %d m, %d m/s down, hands off: %s" % [int(me.global_position.y), int(-me.dynamics.linear_velocity.y), me.auto_pilot == null])
	await tree.create_timer(6.0).timeout # a second crash would show here
	print("MELEE_BOARD_RESULT struck off %d times, destroyed %d time(s): %s" % [struck, ends[0], "OK" if struck == 2 and ends[0] == 1 and at_sea[0] else "FAILED"])
	tree.quit()

## The fight is mostly over the city: go on falling from the same height, but above open water.
func _over_the_sea(me) -> void:
	var space: PhysicsDirectSpaceState3D = me.get_world_3d().direct_space_state
	for km in range(0, 30):
		for way in 8:
			var at: Vector3 = me.global_position + Vector3.FORWARD.rotated(Vector3.UP, way * TAU / 8.0) * km * 1000.0
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at, Vector3(at.x, me.CRASH_SEA_Y, at.z), FlightBody.WORLD_LAYER)).is_empty(): continue
			me.dynamics.position = at
			me.dynamics.linear_velocity = Vector3.ZERO # or it glides back over land
			me.global_position = at
			print("MELEE_BOARD moved %d km to open water" % km)
			return
