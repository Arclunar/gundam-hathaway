extends SceneTree
## penelope_accel_pose: thrust -> nose down + tail lifts; brake -> nose up; side thrust -> bank + tail swings away;
## steady flight -> settles to zero (no idle breathing).
func _init() -> void:
	var P = load("res://scripts/flight/penelope_accel_pose.gd")
	var p = P.new()
	var v := Vector3.ZERO
	var dt := 1.0 / 60.0
	var peak := 0.0
	for i in 60: # 1 s full forward thrust
		v += Vector3(0, 0, -135) * dt
		var b: Vector3 = p.step(v, Basis.IDENTITY, dt)
		peak = minf(peak, b.x)
	assert(p.body_deg.x < -8.0 and p.tail.x < -0.15, "thrust: nose down, tail up %s %s" % [p.body_deg, p.tail])
	assert(peak < p.body_deg.x - 0.2, "overshoot on thrust onset")
	for i in 240: p.step(v, Basis.IDENTITY, dt) # 4 s cruise
	assert(p.body_deg.length() < 0.05 and p.tail.length() < 0.002, "steady flight settles %s %s" % [p.body_deg, p.tail])
	for i in 30:
		v += Vector3(0, 0, 135) * dt
		p.step(v, Basis.IDENTITY, dt)
	assert(p.body_deg.x > 5.0, "brake: nose up %s" % p.body_deg)
	p = P.new(); v = Vector3.ZERO
	for i in 60:
		v += Vector3(135, 0, 0) * dt
		p.step(v, Basis.IDENTITY, dt)
	assert(p.body_deg.z < -8.0 and p.tail.y < -0.15, "right thrust: bank right, tail swings left %s %s" % [p.body_deg, p.tail])
	print("test_ui_penelope_accel_pose OK")
	quit()
