extends "res://scripts/ai/gustav_test_ai.gd"
var escort_board

# A mounted pair shares the SFS target marker. Once detached, the board
# becomes an independent actor and no longer forwards its incoming events.
func _collect_local_incoming() -> Array[Node]:
	if not is_instance_valid(escort_board) or escort_board.free_flight or not escort_board.has_rider(self):
		return super._collect_local_incoming()
	var result: Array[Node] = []
	for node in Game.group_snapshot(get_tree(), "missiles"):
		var m := node as Missile
		if not is_instance_valid(m) or not is_instance_valid(m.target): continue
		if m.target == self or m.target == escort_board.hull or (m.target is FlightBody and escort_board.riders.has(m.target)):
			result.append(m)
	return result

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
