extends RefCounted
## R10 (measure only, no tuning): why the beam rifle misses under automatic fire control.
## Gustav A orbits the Xi at a fixed range (crossing target) with a vertical weave; Gustav B keeps its live AI
## (shoots at the invincible Xi -> realistic hit bloom). A scripted "pilot" turns the hull toward A through the
## same mouse_delta path as a real mouse. Fire control (C) locks A; LMB held in AUTO / BURST.
## Per shot: hit, range, and the error split into a) arm lag  b) recoil/IK  c) spread, plus the first collider.
## Output: work/r10/shots.csv + summary.txt.

const RANGES := [300.0, 1000.0, 2000.0]
const SPEEDS := [60.0, 200.0] # m/s tangential (slow manoeuvre / fast crossing)
const SHOTS := 36
const WEAVE_M := 30.0
const WEAVE_S := 4.0

static func run(tb: Node) -> void:
	var player = tb.player
	var a = tb.enemy_nodes[0]
	a.set_physics_process(false)
	a.invincible = true
	player.invincible = true
	player.infinite_ammo = true
	player.input_adapter.automatic_fire_control = true
	var radius := _target_radius(a)
	var rows: Array = []
	var cur := {} # mutated in place: the lambda below captures the reference, not later reassignments
	var on_fire := func():
		if cur.is_empty(): return
		rows.append(_shot_row(player, cur["target"], cur, radius))
	player.beam_fired.connect(on_fire)
	for spd in SPEEDS:
		for rng in RANGES:
			for mode_name in ["AUTO", "BURST"]:
				cur.clear()
				var theta := 0.0
				var t := 0.0
				var centre: Vector3 = player.global_position
				player.combat.mode = player.combat.Mode[mode_name]
				player.combat.heat = 0.0
				var start := rows.size()
				var frames := 0
				var pressed := false
				while rows.size() - start < SHOTS and frames < 60 * 40:
					var dt := 1.0 / Engine.physics_ticks_per_second
					t += dt
					theta += spd / rng * dt
					centre = player.global_position
					var fwd0: Vector3 = -player.global_basis.z
					fwd0.y = 0.0
					var base := atan2(fwd0.x, fwd0.z) if frames == 0 else 0.0
					if frames == 0: theta = base
					a.global_position = centre + Vector3(sin(theta) * rng, WEAVE_M * sin(TAU * t / WEAVE_S), cos(theta) * rng)
					a.velocity = Vector3(cos(theta), 0, -sin(theta)) * spd
					if tb.lock.target != a: tb.lock.target = a
					_pilot(player, a)
					player.lock_progress = 0.0 # R13 kill shot off: measure the hitscan path (snap + spread + lag + recoil)
					if frames > 90 and not pressed and player.assist_locked:
						cur.merge({"range": rng, "speed": spd, "mode": mode_name, "target": a}, true)
						await tb._mouse_button(MOUSE_BUTTON_LEFT, true)
						pressed = true
					elif pressed and mode_name == "BURST" and frames % 30 == 0: # BURST = one 3-round burst per click
						await tb._mouse_button(MOUSE_BUTTON_LEFT, false)
						await tb._mouse_button(MOUSE_BUTTON_LEFT, true)
					else:
						await tb.get_tree().physics_frame
					frames += 1
				print("R10 combo %s %d m %d m/s: frames %d pressed %s locked %s lock_target %s shots %d raise %.2f rej %s primary %s" % [mode_name, rng, spd, frames, pressed, player.assist_locked, tb.lock.target, rows.size() - start, player.combat.raise_amount, player.combat.last_rejection, player.input_adapter.primary])
				await tb._mouse_button(MOUSE_BUTTON_LEFT, false)
				cur.clear()
				await tb._frames(30)
	# Live: Gustav B under its own AI (testbed speed factor), whatever range it flies; AUTO.
	var b = tb.enemy_nodes[1]
	b.invincible = true
	player.combat.mode = player.combat.Mode.AUTO
	player.combat.heat = 0.0
	var start := rows.size()
	var frames := 0
	var pressed := false
	while rows.size() - start < SHOTS * 2 and frames < 60 * 60:
		if tb.lock.target != b: tb.lock.target = b
		_pilot(player, b)
		player.lock_progress = 0.0
		if frames > 90 and not pressed and player.assist_locked:
			cur.merge({"range": -1.0, "speed": -1.0, "mode": "LIVE_AI", "target": b}, true)
			await tb._mouse_button(MOUSE_BUTTON_LEFT, true)
			pressed = true
		else:
			await tb.get_tree().physics_frame
		frames += 1
	print("R10 live AI: frames %d shots %d" % [frames, rows.size() - start])
	await tb._mouse_button(MOUSE_BUTTON_LEFT, false)
	cur.clear()
	player.beam_fired.disconnect(on_fire)
	_write(rows, radius)

## P-controller pilot: feeds the yaw/pitch error into mouse_delta like a hand keeping the target centred.
static func _pilot(player, a) -> void:
	var local: Vector3 = player.global_basis.inverse() * (a.global_position - player.global_position)
	var yaw := atan2(-local.x, -local.z)
	var pitch := atan2(local.y, Vector2(local.x, local.z).length())
	var s: float = maxf(player.input_adapter.mouse_sensitivity, 0.00001)
	player.input_adapter.mouse_delta += Vector2(-yaw, -pitch) * 0.25 / s

static func _target_radius(a) -> float:
	for c in a.find_children("*", "CollisionShape3D", true, false):
		var sh: Shape3D = c.shape
		var k: float = c.global_basis.get_scale().x
		if sh is CapsuleShape3D: return sh.radius * k
		if sh is SphereShape3D: return sh.radius * k
		if sh is BoxShape3D: return sh.size.length() * 0.5 * k
	return 11.0

static func _shot_row(player, a, cur: Dictionary, radius: float) -> Dictionary:
	var lb: Dictionary = player.last_beam
	var origin: Vector3 = lb["origin"]
	var dir: Vector3 = (lb["point"] - origin).normalized()
	var snap = player.muzzle_snapshot
	var fwd: Vector3 = snap.forward
	var arm: Vector3 = player.weapon_pose._arm_direction
	var to_t: Vector3 = (a.global_position - origin).normalized()
	var dist := origin.distance_to(a.global_position)
	var hit_d := origin.distance_to(lb["point"])
	# first thing the sphere cast stopped on (e)
	var first := "none"
	if hit_d < preload("res://scripts/simulation/xi_beam.gd").RANGE - 1.0:
		var q := PhysicsShapeQueryParameters3D.new()
		var sp := SphereShape3D.new()
		sp.radius = Projectile.BEAM_HIT_RADIUS
		q.shape = sp
		q.transform = Transform3D(Basis.IDENTITY, lb["point"])
		q.exclude = [player.get_rid()]
		var names: Array = []
		for h in player.get_world_3d().direct_space_state.intersect_shape(q, 8):
			var c: Object = h.get("collider")
			names.append("target" if c == a else (str(c.name) if c is Node else str(c)))
		first = "|".join(names) if not names.is_empty() else "?"
	return {
		"speed": cur["speed"], "range": cur["range"], "mode": cur["mode"], "dist": dist,
		"hit": lb["collider"] == a,
		"lag_a": rad_to_deg(arm.angle_to(to_t)),
		"recoil_b": rad_to_deg(fwd.angle_to(arm)),
		"spread_c": rad_to_deg(dir.angle_to(fwd)),
		"total": rad_to_deg(dir.angle_to(to_t)),
		"tol": rad_to_deg(atan((radius + Projectile.BEAM_HIT_RADIUS) / maxf(dist, 1.0))),
		"recoil_env": player.weapon_pose.recoil, "aim_limit": snap.aim_limit,
		"spread_deg": player.spread_deg(), "ang_vel": player.dynamics.angular_velocity.length(),
		"tgt_speed": a.velocity.length() if "velocity" in a else -1.0,
		"bloom": player.spread_hit_bloom, "stop_m": hit_d, "first": first,
	}

static func _write(rows: Array, radius: float) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://work/r10"))
	var keys := ["speed", "range", "mode", "dist", "hit", "lag_a", "recoil_b", "spread_c", "total", "tol", "recoil_env", "aim_limit", "spread_deg", "ang_vel", "tgt_speed", "bloom", "stop_m", "first"]
	var f := FileAccess.open("res://work/r10/shots.csv", FileAccess.WRITE)
	f.store_line(",".join(keys))
	for r in rows:
		var vals: Array = []
		for k in keys: vals.append(str(r[k]))
		f.store_line(",".join(vals))
	f.close()
	print("R10_PROBE rows=%d target_radius=%.1f beam_radius=%.1f -> work/r10/shots.csv" % [rows.size(), radius, Projectile.BEAM_HIT_RADIUS])
