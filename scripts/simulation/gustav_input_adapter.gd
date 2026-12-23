extends "res://scripts/simulation/flight_input_adapter.gd"
var body

func sample(tick_id: int, delta: float, maximum_rate: float):
	var cmd=super.sample(tick_id,delta,maximum_rate)
	constrain(cmd, delta)
	return cmd

func constrain(cmd, delta: float) -> void:
	cmd.cruise=false
	cmd.flak_pressed=false
	cmd.intercept_pressed=false
	cmd.intercept_held=false
	cmd.missile_salvo=false
	if not cmd.pilot_deck: cmd.missile_single=false
	cmd.missile_stream=false
	cmd.funnel_pressed=false
	cmd.funnel_held=false
	if not (is_instance_valid(body) and body.can_slash and not body.has_pedal()): cmd.saber_pressed=false
	cmd.rifle_mode_step=0
	if is_instance_valid(body) and body.has_pedal():
		if cmd.pilot_deck: return
		body.deck_trigger=cmd.primary_held or cmd.primary_pressed
		body.deck_launch=body.deck_edge
		body.deck_edge=false
		cmd.force_independent=true # aim/view may move without steering the platform
		cmd.primary_pressed=false # mounted rig's gun pose is not yet calibrated
		cmd.primary_held=false
		cmd.vulcan_held=false
	elif is_instance_valid(body) and body.map_has_atmosphere() and body.thrust_left<=0.0:
		cmd.translation=Vector3.ZERO
		cmd.vertical=0.0
		cmd.boost=false
	elif is_instance_valid(body) and body.map_has_atmosphere() and not cmd.brake and (cmd.translation!=Vector3.ZERO or cmd.vertical!=0):
		body.thrust_left=maxf(0.0,body.thrust_left-delta)
