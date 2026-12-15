extends PlayerController
## Classic testbed keeps its original flight integrator.
func _think(delta: float) -> void:
	if auto_pilot == null or not controls_enabled or not alive:
		super._think(delta)
		return
	_refresh_threats()
	_tick_threats(delta)
	var cmd = auto_pilot.sample(self, delta, false)
	translate_mode = false
	fm.super_boost = false
	fm.hovering = cmd.brake
	fm.boosting = cmd.boost
	fm.throttle = clampf(0.5 - cmd.translation.z * 0.5, 0.0, 1.0)
	control_input = cmd.rotation
	aim_dir = Vector3.ZERO
	var enemy = auto_pilot.target
	if cmd.flare_pressed: deploy_flares()
	if cmd.shield_held: raise_shield()
	if rifle_count <= 0: reload_rifle()
	if not is_instance_valid(enemy) or not enemy.alive: return
	if cmd.primary_held: fire_beam(true, enemy, true)
	if cmd.vulcan_held: fire_gun(true, enemy)
	if cmd.missile_salvo: fire_funnel(enemy)
