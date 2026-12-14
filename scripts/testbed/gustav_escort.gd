extends "res://scripts/ai/gustav_test_ai.gd"
var escort_board
func _apply_flight(delta:float) -> void:
	if is_instance_valid(escort_board) and escort_board.rendezvous(self,delta): return
	super._apply_flight(delta)

func _exit_tree() -> void:
	# Ordinary deaths are handled in physics. Never reparent a child during tree teardown.
	if not is_instance_valid(escort_board) or escort_board.is_queued_for_deletion() or not is_inside_tree(): return
	if is_carried() and escort_board.is_inside_tree():
		escort_board.remove_rider(self)
	elif pedal==escort_board:
		for wing in escort_board.riders:
			if is_instance_valid(wing) and wing!=self:
				wing.carried_by=null
				wing.pedal_slot=0
				wing.set_rider_hidden(false)
