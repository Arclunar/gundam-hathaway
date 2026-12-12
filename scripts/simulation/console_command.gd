extends RefCounted
## Unified console command entry (S3 start). Touch/console UI submits actions here and shows the
## returned result; it never writes weapon or HUD fields itself. Routes by the player's real API,
## so Classic and Simulation each keep their own state owner.
static func execute(hud, action: String, param = null) -> Dictionary:
	if hud == null or not is_instance_valid(hud.player):
		return {"ok": false, "action": action, "reason": "no player"}
	# 12-11 replay: console actions are recorded on their tick; while a replay plays, only the replay may issue them.
	var Replay := preload("res://scripts/testbed/replay.gd")
	if Replay.mode == "play" and not Replay.injecting: return {"ok": false, "action": action, "reason": "replay playing"}
	Replay.event("console", [action, param])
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
		"select_track":
			if not hud.player.get("targeting"): return {"ok": false, "action": action, "reason": "no track store in this mode"}
			var picked: bool = hud.player.targeting.select(hud.player, int(param))
			return {"ok": picked, "action": action, "track": int(param), "reason": "" if picked else "track gone or not lockable"}
		"toggle_salvo_pick":
			if not hud.player.get("targeting"): return {"ok": false, "action": action, "reason": "no track store in this mode"}
			var ok: bool = hud.player.targeting.toggle_pick(int(param))
			return {"ok": ok, "action": action, "track": int(param), "picks": hud.player.targeting.salvo_picks.duplicate(), "reason": "" if ok else "track gone or not lockable"}
		"clear_salvo_picks":
			if not hud.player.get("targeting"): return {"ok": false, "action": action, "reason": "no track store in this mode"}
			hud.player.targeting.salvo_picks.clear()
			return {"ok": true, "action": action}
		"cycle_target":
			if not hud.player.get("targeting"): return {"ok": false, "action": action, "reason": "no track store in this mode"}
			var cycled: bool = hud.player.targeting.cycle(hud.player)
			return {"ok": cycled, "action": action, "reason": "" if cycled else "no other target"}
		"flare":
			var fired: bool = hud.player.deploy_flares()
			return {"ok": fired, "action": action, "reason": "" if fired else ("NONE LEFT" if hud.player.flare_count <= 0 else "COOLDOWN")}
		"toggle_form":
			# Simulation: the form key is the cruise toggle (same as Z); Classic keeps FlightBody.toggle_form().
			if hud.player.get("input_adapter") != null:
				hud.player.input_adapter.cruise = not hud.player.input_adapter.cruise
				return {"ok": true, "action": action, "cruise": hud.player.input_adapter.cruise}
			if hud.player.form_cooldown > 0.0: return {"ok": false, "action": action, "reason": "COOLDOWN %.1fs" % hud.player.form_cooldown}
			var changed: bool = hud.player.toggle_form()
			return {"ok": changed, "action": action, "reason": "" if changed else "NO MECHANISM"}
	return {"ok": false, "action": action, "reason": "unknown command"}
