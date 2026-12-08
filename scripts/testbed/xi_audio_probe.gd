extends Node
## Audio diagnosis (`xi_testbed.tscn -- --simulation --enemies --audio-probe`, windowed: headless has no mixer).
## Phase A: enemies fight naturally for A_SECONDS. Phase B: Gustav0 is flown by script from 2.2 km straight
## past the Xi (40 m miss distance) at FLYBY_SPEED, AI off, so its engine loop / shots are the only change.
## Logs every new audio player (play_self / play_3d / play_voice / loops), samples bus peaks every 0.1 s,
## prints AUDIO_PROBE_* lines (JSON) for the report.

const A_SECONDS := 20.0
const FLYBY_SPEED := 450.0
var tb
var events := {} # stream name -> {count, max_vol_db, min_dist, buses}
var peaks := {} # bus -> max peak dB
var rows: Array = [] # [t, nearest_enemy_m, master_peak_db, loudest_source]
var t := 0.0
var phase := "A"

func run(testbed) -> Dictionary:
	tb = testbed
	print("AUDIO_PROBE_SETTINGS ext_engine_volume=", Settings.ext_engine_volume, " effects_quality=", Settings.effects_quality)
	get_tree().node_added.connect(_on_node_added)
	for p in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false): _on_node_added(p)
	var sample_left := 0.0
	var frames_a := int(A_SECONDS * Engine.physics_ticks_per_second)
	for i in frames_a:
		await get_tree().physics_frame
		sample_left = _tick(sample_left)
	phase = "B"
	var e: Node3D = tb.enemy_nodes[0]
	var p: Node3D = tb.player
	e.set_physics_process(false)
	var start: Vector3 = p.global_position - p.global_basis.z * 2200.0 + p.global_basis.x * 40.0
	var dir: Vector3 = p.global_basis.z
	var dt := 1.0 / Engine.physics_ticks_per_second
	var n := int(2700.0 / FLYBY_SPEED / dt)
	for i in n:
		e.global_position = start + dir * FLYBY_SPEED * dt * i
		e.look_at(e.global_position + dir, Vector3.UP)
		if e.get("fm") != null:
			e.fm.speed = FLYBY_SPEED
			e.fm.align_velocity(dir)
		if e.has_method("_update_engine_audio"): e._update_engine_audio(dt)
		await get_tree().physics_frame
		sample_left = _tick(sample_left)
	e.set_physics_process(true)
	var out := {"events": events, "bus_peak_max_db": peaks, "loud_rows": rows.filter(func(r): return r[2] > -12.0).slice(0, 80)}
	print("AUDIO_PROBE_EVENTS ", JSON.stringify(events))
	print("AUDIO_PROBE_PEAKS ", JSON.stringify(peaks))
	print("AUDIO_PROBE_ROWS ", JSON.stringify(out["loud_rows"]))
	var flyby := rows.filter(func(r): return r[4] == "B")
	print("AUDIO_PROBE_FLYBY ", JSON.stringify(flyby))
	# F15 acceptance: no clipping near the enemies, enemy engine silent at ext_engine_volume = 0, vulcan voices capped.
	var fails := 0
	var master_max: float = peaks.get("Master", -200.0)
	fails += _check(master_max < -3.0, "Master peak %.1f dBFS < -3 over the whole run (min enemy distance %d m)" % [master_max, rows.reduce(func(m, r): return mini(m, r[1]), 99999)])
	fails += _check(engine_max_db <= -50.0, "enemy engine level cap %.1f dB <= -50 (ext_engine_volume %.2f)" % [engine_max_db, Settings.ext_engine_volume])
	fails += _check(vulcan_max_live <= SoundBank.max_voices("vulcan"), "vulcan copies ringing at once <= %d (%d)" % [SoundBank.max_voices("vulcan"), vulcan_max_live])
	print("AUDIO_PROBE_RESULT ", 3 - fails, " PASS / ", fails, " FAIL")
	out["fails"] = fails
	return out

var engine_max_db := -200.0
var vulcan_max_live := 0

func _check(ok: bool, text: String) -> int:
	print("[PASS] " if ok else "[FAIL] ", text)
	return 0 if ok else 1

func _stream_name(p: Node) -> String:
	var s = p.get("stream")
	return s.resource_path.get_file() if s != null and s.resource_path != "" else (str(s) if s != null else "?")

func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
		_log_player.call_deferred(n)

func _log_player(n: Node) -> void:
	if not is_instance_valid(n): return
	var key := _stream_name(n)
	var d := _dist(n)
	var ev: Dictionary = events.get(key, {"count": 0, "max_vol_db": -200.0, "min_dist": INF, "bus": n.bus, "3d": n is AudioStreamPlayer3D, "phase": []})
	ev["count"] += 1
	ev["max_vol_db"] = maxf(ev["max_vol_db"], n.volume_db)
	if d >= 0.0: ev["min_dist"] = minf(ev["min_dist"], d)
	if n is AudioStreamPlayer3D:
		ev["unit_size"] = n.unit_size
		ev["max_db"] = n.max_db
		ev["att"] = n.attenuation_model
		ev["doppler"] = n.doppler_tracking
	if phase not in ev["phase"]: ev["phase"].append(phase)
	var st = n.get("stream")
	if st != null:
		ev["len_s"] = snappedf(st.get_length(), 0.01)
		ev["loop"] = st.get("loop")
	events[key] = ev

func _dist(n: Node) -> float:
	if not (n is AudioStreamPlayer3D) or not n.is_inside_tree(): return -1.0
	var cam := get_viewport().get_camera_3d()
	return cam.global_position.distance_to(n.global_position) if cam != null else -1.0

## Rough effective level of a 3D player at the listener: volume_db + inverse-distance gain, capped at max_db.
func _eff_db(n: AudioStreamPlayer3D) -> float:
	var d := maxf(_dist(n), 0.01)
	var att := 20.0 * log(n.unit_size / d) / log(10.0) if n.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE else 0.0
	if d > n.max_distance and n.max_distance > 0.0: return -200.0
	return n.volume_db + minf(att, n.max_db)

func _tick(left: float) -> float:
	t += 1.0 / Engine.physics_ticks_per_second
	left -= 1.0 / Engine.physics_ticks_per_second
	if left > 0.0: return left
	for b in AudioServer.bus_count:
		var name := AudioServer.get_bus_name(b)
		var pk := maxf(AudioServer.get_bus_peak_volume_left_db(b, 0), AudioServer.get_bus_peak_volume_right_db(b, 0))
		peaks[name] = maxf(peaks.get(name, -200.0), pk)
	var loud := ""
	var loud_db := -200.0
	for p in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		if not p.playing: continue
		var e := _eff_db(p)
		if e > loud_db:
			loud_db = e
			loud = "%s@%dm(vol %.1f,eff %.1f,%s)" % [_stream_name(p), roundi(_dist(p)), p.volume_db, e, p.bus]
	for p in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		if p.playing and p.volume_db > loud_db - 6.0 and p.bus != "BGM":
			loud += " | 2D %s(vol %.1f,%s)" % [_stream_name(p), p.volume_db, p.bus]
	var near := INF
	for e in tb.enemy_nodes:
		if is_instance_valid(e) and e.alive: near = minf(near, e.global_position.distance_to(tb.player.global_position))
	var master := maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0))
	var buses := {}
	for b in AudioServer.bus_count:
		var pk := maxf(AudioServer.get_bus_peak_volume_left_db(b, 0), AudioServer.get_bus_peak_volume_right_db(b, 0))
		if pk > -40.0: buses[AudioServer.get_bus_name(b)] = snappedf(pk, 0.1)
	var vul := 0
	for p in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		if p.playing and _stream_name(p) == "vulcan.mp3": vul += 1
	rows.append([snappedf(t, 0.1), roundi(near), snappedf(master, 0.1), loud, phase, buses, vul])
	vulcan_max_live = maxi(vulcan_max_live, vul)
	for e in tb.enemy_nodes:
		var eng = e.get("_engine") if is_instance_valid(e) else null
		if eng != null and eng.playing: engine_max_db = maxf(engine_max_db, minf(eng.volume_db, eng.max_db))
	return 0.1
