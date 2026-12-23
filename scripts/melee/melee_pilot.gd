extends "res://scripts/testbed/auto_pilot.gd"
## MEL-001: the ordinary pilot plus saber decisions. Only presses the same keys as a player.
enum Style { DUEL, ATTACK, DEFEND, DUMMY }
const STYLE_NAMES := ["对决", "只攻", "只守", "木桩"]
var style := Style.DUEL
var guns := false
var guard_odds := 0.6
var dodge_odds := 0.2
var push_rate := 6.0 # presses per second in a bind
var _next := 2.5
var _read := Vector2i.ZERO # unit id, dash serial already judged
var _answer := "" # guard / dodge / ""
var _react := 0.3
var _push := 0.0
var _leave := -1.0
var _was := 0

func sample(p: PlayerController, dt: float, sim := true):
	var cmd = super.sample(p, dt, sim)
	var sys = p.melee
	if sys == null: return cmd
	if not guns or style == Style.DUMMY:
		for key in ["primary_held", "primary_pressed", "primary_released", "vulcan_held", "missile_salvo", "missile_single", "missile_stream", "funnel_pressed", "funnel_held", "flak_pressed", "shield_held"]: cmd.set(key, false)
	cmd.cruise = false # the arms are stowed in flight form
	var f = sys.fighter(p)
	_next -= dt
	if f.state != _was:
		if _was == sys.S.BREAK: _next = randf_range(0.05, 0.4) # break off, then straight back in
		elif _was == sys.S.KNOCK or _was == sys.S.FOLLOW: _next = randf_range(0.8, 2.2)
		_was = f.state
		_leave = -1.0
	if style == Style.DUMMY:
		cmd.translation = Vector3.ZERO
		cmd.vertical = 0.0
		cmd.boost = false
		cmd.brake = p.velocity.length() > 5.0
		return cmd
	if f.state == sys.S.BIND:
		state = "僵持"
		_push -= dt
		if _push <= 0.0:
			cmd.saber_pressed = true
			_push = randf_range(0.6, 1.4) / push_rate
		var b = f.bind
		var losing: bool = b.same and (b.bar if b.a == p else 1.0 - b.bar) < 0.2
		if _leave < 0.0: _leave = randf_range(0.35, 2.2) if not b.same and not sys.is_big(p) else INF
		if losing and _leave == INF: _leave = b.t + (randf_range(0.1, 0.4) if randf() < 0.5 else 99.0)
		cmd.translation = Vector3(0, 0, 1) if b.t > _leave else Vector3.ZERO
		return cmd
	var threat = sys.threat_of(p)
	if threat != null:
		var key := Vector2i(threat.unit.get_instance_id(), threat.serial)
		if key != _read:
			_read = key
			var roll := randf()
			_answer = "guard" if roll < guard_odds else ("dodge" if roll < guard_odds + dodge_odds else "")
			if style == Style.ATTACK: _answer = ""
			_react = randf_range(0.12, 0.42)
			_side = 1.0 if randf() < 0.5 else -1.0
		if _answer == "guard" and f.state == sys.S.IDLE and threat.eta < _react:
			state = "招架"
			cmd.saber_pressed = true
		elif _answer == "dodge" and threat.eta < 1.0:
			state = "闪避"
			cmd.translation = Vector3(_side, 0, 0)
			cmd.vertical = 0.6
			cmd.boost = true
		return cmd
	if style == Style.DEFEND or f.state != sys.S.IDLE or _next > 0.0: return cmd
	var foe = p.lock.target if is_instance_valid(p.lock) else null
	if is_instance_valid(foe) and foe.alive and p.global_position.distance_to(foe.global_position) < sys.DASH_RANGE * 0.9:
		cmd.saber_pressed = true
		_next = randf_range(2.0, 4.5)
	return cmd
