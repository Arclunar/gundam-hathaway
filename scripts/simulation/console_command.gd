extends RefCounted
## Unified console command entry (S3 start). Touch/console UI submits actions here and shows the
## returned result; it never writes weapon or HUD fields itself. Routes by the player's real API,
## so Classic and Simulation each keep their own state owner.
static func execute(hud, action: String) -> Dictionary:
	if hud == null or not is_instance_valid(hud.player):
		return {"ok": false, "action": action, "reason": "no player"}
	match action:
		"toggle_alarm_voice":
			# Whole ALARM bus; subtitles and visual warnings keep running. Persisted in Settings.
			Settings.set_alarm_muted(not Settings.alarm_muted)
			return {"ok": true, "action": action, "muted": Settings.alarm_muted}
		"reload":
			var accepted: bool = hud.player.reload_rifle()
			return {"ok": accepted, "action": action, "reason": "" if accepted else "full, reloading, or unavailable"}
		"switch_weapon":
			var switched: bool = hud.player.switch_weapon()
			return {"ok": switched, "action": action, "reason": "" if switched else "no other weapon in this mode"}
	return {"ok": false, "action": action, "reason": "unknown command"}
