extends RefCounted
## Keep the Classic cockpit selection independent of test launcher flags.
static func film(player) -> bool:
	return is_instance_valid(player) and player.has_method("initialize_simulation") and (player.has_method("pedal_action") or player.profile.id in [
		SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL, SuitProfile.Id.PENELOPE, SuitProfile.Id.GUSTAV00])

static func cabin(player) -> bool:
	return is_instance_valid(player) and (player.profile.id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL] or film(player))
