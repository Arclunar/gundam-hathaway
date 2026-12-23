extends "res://scripts/simulation/gustav_simulation_player.gd"
## 12-22 user: Messer (M01 / commander / F01) for the Simulation testbed: the Gustav's controls and flight platform,
## a notch better in every number, plus the beam saber (key 3, the Xi's three-stage combo).
const SUITS := {"M01": SuitProfile.Id.MESSER_M01, "CMD": SuitProfile.Id.MESSER_CMD, "F01": SuitProfile.Id.MESSER_F01}

## The suit named after --player-messer, -1 without it.
static func suit_in(args: PackedStringArray) -> int:
	var i := args.find("--player-messer")
	if i < 0: return -1
	return SUITS.get(args[i + 1].to_upper() if i + 1 < args.size() else "", SuitProfile.Id.MESSER_F01)

static func messer_profile(id: int) -> SuitProfile:
	var p := SuitProfile.by_id(id)
	p.hull_hp = 215.0 if id == SuitProfile.Id.MESSER_CMD else 190.0 # Gustav 150
	p.ifield_hp = 0.0
	p.rifle_ammo_infinite = false
	p.cannon_enabled = false
	return p

func _init() -> void:
	can_slash = true
	thrust_seconds = 5.5
	turn_rate = 1.2
	turn_acceleration = 2.8

func player_pedal_kind() -> int:
	return FlightPedal.Kind.MESSER_CMD if profile.id == SuitProfile.Id.MESSER_CMD else FlightPedal.Kind.MAFTY

func show_prop(_enabled: bool) -> void:
	pass # no bazooka
