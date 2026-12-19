extends RefCounted
## One clock for all actors, including intervals with no living pilot.
const Pose = preload("res://scripts/testbed/replay_pose.gd")
const Visuals = preload("res://scripts/testbed/replay_visuals.gd")
const Command = preload("res://scripts/simulation/control_command.gd")
const BLOCK := 12
const Trail := preload("res://scripts/world/wreck_trail.gd")
var _wrecks := {}
var _tracks := {}
var _effects := Visuals.new()
var _frames := []

# Keep one block in flight. Only immutable serialized bytes leave the main thread.
class Compression extends RefCounted:
	var bytes: PackedByteArray
	var result: PackedByteArray
	var task := -1

	func run() -> void:
		result = bytes.compress(FileAccess.COMPRESSION_ZSTD)

var _pending: Compression
var _loaded := -1
var _sounds := []
var _voices: Node3D
var _mount: Node3D
var _observer := false
var _shot_range := 3200.0
var _hum: AudioStreamPlayer3D

# play_self events have no coordinates. Only physical sounds belong on the hull.
func _on_hull(key: String) -> bool:
	return key in ["vulcan", "beam_rifle", "xi_beam_rifle", "beam_saber", "arizeus_transform"] \
		or key in SoundBank.MISSILE_LAUNCH_NAMES or key in SoundBank.MISSILE_THUNDER

func set_observer(enabled: bool) -> void:
	if enabled == _observer: return
	_observer = enabled
	# Only recorded cockpit cues use non-spatial players under _voices.
	if enabled and is_instance_valid(_voices):
		for cue in _voices.get_children():
			if cue is AudioStreamPlayer:
				cue.stop()
				cue.queue_free()
	if is_instance_valid(_mount):
		for voice in _mount.get_children():
			Audio.set_player_observer(voice, enabled, _shot_range)

func _attach(voice: AudioStreamPlayer3D) -> void:
	Audio.set_player_observer(voice, _observer, _shot_range)
	voice.max_db = voice.volume_db
	_mount.add_child(voice)

func _sync_hum(active: bool) -> void:
	if not active:
		if is_instance_valid(_hum) and _hum.playing: _hum.stop()
		return
	if not is_instance_valid(_hum):
		var stream := Audio.rifle_hum_stream()
		if stream == null: return
		_hum = AudioStreamPlayer3D.new()
		_hum.stream = stream
		_hum.bus = Audio._bus_for("xi_beam_rifle")
		_hum.volume_db = -6.0 + SoundBank.gain_db("xi_beam_rifle")
		_attach(_hum)
	if not _hum.playing: _hum.play()

func _drive(unit):
	if not is_instance_valid(unit.model_root) or unit.profile.id != SuitProfile.Id.PENELOPE: return null
	return unit.model_root.get_node_or_null("PenelopeDrive")

func remember_sound(key: String, at, volume: float, pitch: float, distance: float) -> void:
	_sounds.append([key,at,volume,pitch,distance])

func _sound(event: Array) -> void:
	var mounted := event[1] == null and _on_hull(event[0])
	if _observer and event[1] == null and not mounted: return
	var stream := Audio.get_stream_for(event[0])
	if stream == null: return
	var level: float = event[2] + SoundBank.launch_trim_db(event[0])
	var voice
	if mounted:
		voice = AudioStreamPlayer3D.new()
	elif event[1] == null:
		voice = AudioStreamPlayer.new()
	else:
		voice = AudioStreamPlayer3D.new()
		voice.max_distance = event[4]
		voice.unit_size = event[4] * 0.22
		voice.max_db = level
	voice.bus = Audio._bus_for(event[0])
	voice.stream = stream
	voice.volume_db = level
	voice.pitch_scale = event[3]
	if mounted:
		_attach(voice)
		Audio._claim_voice("missile_self" if event[0] in SoundBank.MISSILE_THUNDER else event[0], voice)
	else:
		_voices.add_child(voice)
		if event[1] != null: voice.global_position = event[1]
	Audio._release_when_done(voice, stream)
	voice.play()

func _track(slot: int, clip: Dictionary):
	if not _tracks.has(slot): _tracks[slot] = Pose.new()
	if not clip.rigs.has(slot): clip.rigs[slot] = {}
	return _tracks[slot]

func capture(tb, clip: Dictionary) -> void:
	var p = tb.player
	var actors := []
	var boards: Array = tb.support_boards.duplicate()
	var plume_cuts := {}
	for plume in tb.get_tree().get_nodes_in_group(&"wreck_plumes"):
		if not plume.cut.is_empty():
			var source = plume._source.get_ref()
			if source != null: plume_cuts[source] = plume.cut.duplicate()
	var foes: Array = tb.replay_units()
	for slot in range(1 + foes.size()):
		var u = p if slot == 0 else foes[slot-1]
		if not is_instance_valid(u) or not u.is_inside_tree() or u.is_queued_for_deletion():
			actors.append(null)
			continue
		var track = _track(slot, clip)
		var sample: Dictionary = track.capture(u, clip.rigs[slot], slot == 0)
		var drive = _drive(u)
		if drive and u.alive: sample.mf_drive = drive.movie_state()
		sample.xf = u.global_transform
		sample.alive = u.alive
		if plume_cuts.has(u): sample.plume_cut = plume_cuts[u]
		if not u.alive: sample.crash_radius = maxf(0.1, u.hull_radius()) if u.crashing() else 0.0
		sample.hp = u.hp
		sample.field = u.ifield_hp
		sample.shield = u.shield_up
		if is_instance_valid(u._blade): sample.blade = u._blade.global_transform
		if "bazooka_node" in u:
			sample.rifle = u.has_rifle()
			if is_instance_valid(u.bazooka_node) and u.bazooka_node.is_visible_in_tree():
				sample.gear = [u.bazooka_node.get_instance_id(),u.bazooka_node.global_transform]
			if is_instance_valid(u.pod_node): sample.pod = u.pod_node.transform
		sample.visible = u.visible
		sample.rider = u.rider_hidden
		sample.model = is_instance_valid(u.model_root) and u.model_root.visible
		sample.velocity = u.fm.velocity
		if u._gustav_jets != null: sample.jets = u._gustav_jets.snapshot()
		sample.boost = u.fm.boosting
		if u.get("jet_drive"): sample.arizeus_thrust = u.arizeus_thrust()
		sample.throttle = u.fm.throttle
		actors.append(sample)
		var board = u.pedal_owner()
		if is_instance_valid(board) and not boards.has(board): boards.append(board)
	if "castoff_boards" in p:
		for b in p.castoff_boards:
			if is_instance_valid(b) and not boards.has(b): boards.append(b)
	var stats := [tb.wave_number,tb.waves_cleared,tb.total_kills,tb.enemy_shots,tb.player_hits,tb._session_elapsed]
	var hud := [p.combat.ammo,p.combat.state,p.combat.reload_left,p.missiles_left,p.flak_ammo,
		p.input_adapter.cockpit_show_body,p.boost_intensity,p.command != null and p.command.cruise,
		p.aim.direction,p.aim.active,p.command != null and p.command.fps_aim]
	var fx := _effects.capture(tb.projectiles,boards,p,clip.board_states)
	for actor in actors:
		if actor != null and actor.has("gear"):
			fx[actor.gear[0]] = ["gear",actor.gear[1]]
			actor.erase("gear")
	_frames.append({"audio":_sounds,"hum":is_instance_valid(p._stream_hum) and p._stream_hum.playing,"cockpit":tb.chase.global_transform if tb.chase.first_person else null,
		"fov":tb.chase.fov,"prop":tb.gustav_prop,"actors":actors,"stats":stats,"hud":hud,"fx":fx})
	_sounds = []
	clip.frame_count += 1
	if _frames.size() == BLOCK: _queue_block(clip)

func _queue_block(clip: Dictionary) -> void:
	finish_block(clip)
	_pending = Compression.new()
	_pending.bytes = var_to_bytes(_frames)
	_frames.clear()
	_pending.task = WorkerThreadPool.add_task(_pending.run, false, "Movie block")

func finish_block(clip: Dictionary) -> void:
	if _pending == null: return
	WorkerThreadPool.wait_for_task_completion(_pending.task)
	clip.blocks.append([_pending.bytes.size(), _pending.result])
	_pending = null

func flush(clip: Dictionary) -> void:
	if not _frames.is_empty(): _queue_block(clip)
	finish_block(clip)

func recover_tail(clip: Dictionary) -> void:
	var entry: Array = clip.blocks.pop_back()
	_frames = bytes_to_var(entry[1].decompress(entry[0], FileAccess.COMPRESSION_ZSTD))

func _decode(entry: Array) -> Array:
	var bytes: PackedByteArray = entry[1]
	var decoded = bytes_to_var(bytes.decompress(entry[0],FileAccess.COMPRESSION_ZSTD))
	return decoded if decoded is Array else []

func prepare_boards(clip: Dictionary) -> void:
	var start := Time.get_ticks_usec()
	var states: Dictionary = clip.get("board_states",{})
	# Earlier movie files lack the index. Scan one block at a time, without
	# retaining the decoded timeline or changing the recording on disk.
	if not clip.has("board_states"):
		for entry in clip.blocks:
			for frame in _decode(entry):
				for id in frame.fx:
					var sample: Array = frame.fx[id]
					if sample[0] == "board": states[Vector2i(sample[2],sample[3])] = true
	for state in states:
		_effects.board_scene(state.x,state.y)
	print("REPLAY prepared %d board states in %.1f ms" % [states.size(),(Time.get_ticks_usec()-start)*0.001])

func rewind() -> void:
	_effects.clear()
	_wrecks.clear()
	for n in _voices.get_children():
		if n != _mount: n.free()
	for voice in _mount.get_children(): voice.free()
	_hum = null

func _show_wreck(slot: int, unit, sample, dt: float) -> void:
	var radius := 0.0
	if sample != null and not sample.alive:
		if sample.has("crash_radius"):
			radius = sample.crash_radius
		# Earlier clips have no crash marker. A falling hull moves after death,
		# whereas a stationary airburst also briefly leaves the model visible.
		elif sample.visible and sample.model and (sample.xf.origin.distance_squared_to(unit.global_position) > 0.0001 or not sample.xf.basis.is_equal_approx(unit.global_basis)):
			radius = maxf(0.1, unit.hull_radius())
	var trail: Trail = _wrecks.get(slot)
	if radius > 0.0 and trail == null:
		trail = Trail.new()
		trail.start(_voices, radius)
		_wrecks[slot] = trail
		dt = 0.0
	if trail != null and sample != null:
		trail.restore_cuts(sample.get("plume_cut",[]))
	if trail != null and not trail.advance(sample.xf if radius > 0.0 else Transform3D.IDENTITY, radius > 0.0, dt):
		_wrecks.erase(slot)
		trail.free()

func freeze(tb) -> void:
	# No flight, AI, animation clocks, collisions or active ordnance in the viewer.
	_shot_range = Audio.PENELOPE_SHOT_RANGE if tb.player.profile.id == SuitProfile.Id.PENELOPE else 3200.0
	_voices = Node3D.new()
	_voices.process_mode = Node.PROCESS_MODE_PAUSABLE
	tb.add_child(_voices)
	_mount = Node3D.new()
	_mount.name = "PlayerAudio"
	_voices.add_child(_mount)
	tb.units.process_mode = Node.PROCESS_MODE_DISABLED
	tb.projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	tb.lock.process_mode = Node.PROCESS_MODE_DISABLED
	for lk in tb.enemy_locks: lk.process_mode = Node.PROCESS_MODE_DISABLED
	for n in tb.units.find_children("*", "", true, false):
		if n.process_mode != Node.PROCESS_MODE_INHERIT: n.process_mode = Node.PROCESS_MODE_DISABLED
		if n is SkeletonModifier3D: n.active = false
	tb.player.command = Command.new()

func show_frame(tb, clip: Dictionary, index: int) -> bool:
	var block := floori(float(index) / BLOCK)
	if block >= clip.blocks.size(): return false
	if _loaded != block:
		_frames = _decode(clip.blocks[block])
		_loaded = block
	if index % BLOCK >= _frames.size(): return false
	var frame: Dictionary = _frames[index % BLOCK]
	var p = tb.player
	var dt := 1.0 / maxi(1, clip.get("hz", 60))
	var foes: Array = tb.replay_units()
	for slot in range(1 + foes.size()):
		var u = p if slot == 0 else foes[slot-1]
		if not is_instance_valid(u): continue
		var drive = _drive(u)
		_show_wreck(slot, u, frame.actors[slot] if slot < frame.actors.size() else null, dt)
		var falling: bool = slot < frame.actors.size() and frame.actors[slot] != null and frame.actors[slot].get("crash_radius", 0.0) > 0.0
		u.set_meta(&"replay_crashing", falling) # drives the testbed's wave countdown like the live crash
		if slot >= frame.actors.size() or frame.actors[slot] == null:
			if u._gustav_jets != null: u._gustav_jets.restore(Vector4.ZERO)
			if drive and (index == 0 or drive._movie_active): drive.movie_stop()
			u.alive = false
			u.visible = false
			continue
		var s: Dictionary = frame.actors[slot]
		u.global_transform = s.xf
		u.alive = s.alive
		u.visible = s.visible
		u.hp = s.hp
		u.ifield_hp = s.field
		u.shield_up = s.shield
		if s.has("rifle") and "pod_node" in u:
			if not u.has_meta(&"movie_rifles"):
				u.set_meta(&"movie_rifles",u.find_children("tripo_part_237","MeshInstance3D",true,false))
			for part in u.get_meta(&"movie_rifles"): part.visible = s.rifle
			if is_instance_valid(u.pod_node):
				u.pod_node.visible = s.has("pod")
				if s.has("pod"): u.pod_node.transform = s.pod
		u.fm.velocity = s.velocity
		u.fm.speed = s.velocity.length()
		u.fm.throttle = s.throttle
		u.fm.boosting = s.boost
		if u.rider_hidden != s.rider: u.set_rider_hidden(s.rider)
		if slot > 0 and is_instance_valid(u.model_root): u.model_root.visible = s.model
		_track(slot, clip).restore(u,clip.rigs[slot],s)
		if u.get("jet_drive"):
			u.sync_arizeus_cruise(s.get("arizeus_thrust", s.boost or s.velocity.length() > 60.0))
			u._sync_xi_plumes()
		if u._gustav_jets != null:
			if s.has("jets"):
				u._gustav_jets.restore(s.jets)
			else:
				u._gustav_jets.step(s.velocity,u.global_basis,s.alive and not s.rider,dt,u.fm.ab_accel,index == 0)
		if drive:
			drive.set_observer(tb.replay_free)
			if s.alive: drive.movie_frame(s,dt,index == 0)
			elif index == 0 or drive._movie_active: drive.movie_stop()
		if s.has("blade"):
			if not is_instance_valid(u._blade): u._show_blade()
			if is_instance_valid(u._blade): u._blade.global_transform = s.blade
		elif is_instance_valid(u._blade): u._hide_blade()
		for mesh in u._morph_nodes:
			if is_instance_valid(mesh):
				for shape in mesh.get_blend_shape_count():
					if mesh.get_blend_shape_value(shape) != s.morph: mesh.set_blend_shape_value(shape,s.morph)
		if slot == 0:
			p.dynamics.position = p.global_position
			p.dynamics.attitude = p.global_basis.orthonormalized()
			p.dynamics.linear_velocity = s.v
			p.dynamics.angular_velocity = s.spin
			p.dynamics.thrust_acceleration = s.thrust
			p.dynamics.acceleration_world = s.accel
			p.velocity = s.v
		if index == 0: u.reset_physics_interpolation()
	var h: Array = frame.hud
	p.combat.ammo = h[0]
	p.combat.state = h[1]
	p.combat.reload_left = h[2]
	p.missiles_left = h[3]
	p.flak_ammo = h[4]
	p.input_adapter.cockpit_show_body = h[5]
	p.boost_intensity = h[6]
	p.command.cruise = h[7]
	p.aim.direction = h[8]
	p.aim.active = h[9]
	p.command.fps_aim = h[10]
	p._publish_telemetry()
	p.fm.boosting = frame.actors[0].boost
	p._sync_xi_plumes()
	p._sync_cockpit_shield()
	if tb.gustav_prop != frame.prop and p.has_method("show_prop"):
		tb.gustav_prop = frame.prop
		p.show_prop(frame.prop)
	_mount.global_position = p.global_position
	if index == 0: _mount.reset_physics_interpolation()
	set_observer(tb.replay_free)
	for event in frame.audio: _sound(event)
	var stats: Array = frame.stats
	tb.wave_number = stats[0]
	tb.waves_cleared = stats[1]
	tb.total_kills = stats[2]
	tb.enemy_shots = stats[3]
	tb.player_hits = stats[4]
	tb._session_elapsed = stats[5]
	tb._sync_player_visibility()
	_effects.present(tb.projectiles,frame.fx,tb.replay_free or not Settings.first_person or h[5],1.0 / maxi(1,clip.get("hz",60)))
	# Older recordings only carry the sustained beam visual.
	_sync_hum(p.alive and frame.get("hum", _effects.streaming_rifle))
	if index == 0: tb.chase.set_target(p)
	tb.chase.externally_stepped = frame.cockpit != null and tb.chase.first_person
	if tb.chase.externally_stepped:
		tb.chase.global_transform = frame.cockpit
		tb.chase.fov = frame.fov
	return true
