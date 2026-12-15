extends RefCounted
## During the countdown, spread private resource copies and dormant visuals across frames.
const BUDGET_USEC := 2000
var _sources: Array[StandardMaterial3D] = []
var _files: Array = []
var _pending: Dictionary = {}
var _assembling: BanditAI
var _cursor := 0
var _lod: Resource
var _script: Script
var _profile: SuitProfile
var _units: Dictionary = {}
var _boards: Dictionary = {}
var _next_board := 0

func learn(unit: FlightBody) -> void:
	if not _sources.is_empty(): return
	for node in unit.model_root.find_children("*", "MeshInstance3D", true, false):
		if unit.rig.is_ancestor_of(node) or node.mesh == null: continue
		for surface in node.mesh.get_surface_count():
			var src = node.mesh.surface_get_material(surface)
			if src is StandardMaterial3D: _sources.append(src)
	_files = unit.profile.model_anim_files.duplicate()
	_script = unit.get_script()
	_profile = unit.profile
	# Keep the same LOD mesh resident after the last wreck is released.
	var path := "res://assets/models/distant_lod/" + unit.profile.model_path.md5_text() + ".res"
	if ResourceLoader.exists(path): _lod = load(path)

func prepare(host, count: int, policy: String) -> void:
	if _sources.is_empty(): return
	if is_instance_valid(_assembling):
		if _assembling.finish_visual_step(): _assembling = null
		return
	var index := _units.size()
	if index == count:
		if policy != "OFF" and _next_board < count:
			_stage_board(host, policy == "SOLO" or _next_board + 1 == count)
		return
	if _cursor == 0 and not _pending.is_empty():
		var ai: BanditAI = _script.new()
		ai.name = "Gustav%d_Standby" % index
		ai.profile = _profile
		ai.team = 1
		ai.standby = true
		ai.use_rig_nav_lights = not host.simulation_mode
		ai.process_mode = Node.PROCESS_MODE_DISABLED
		ai.collision_layer = 0
		ai.collision_mask = 0
		assign_to(ai)
		host.units.add_child(ai)
		_units[index] = ai
		_assembling = ai
		return
	var deadline := Time.get_ticks_usec() + BUDGET_USEC
	if _pending.is_empty(): _pending = {"paint": {}, "clips": {}}
	while true:
		if _cursor < _sources.size():
			var src := _sources[_cursor]
			if not _pending.paint.has(src): _pending.paint[src] = []
			_pending.paint[src].append(src.duplicate())
		else:
			var path := str(_files[_cursor - _sources.size()])
			var clips := []
			if ResourceLoader.exists(path):
				for pair in ModelAnimator._extra_anims(path):
					clips.append([pair[0], pair[1].duplicate()])
				if not clips.is_empty(): _pending.clips[path] = clips
		_cursor += 1
		if _cursor == _sources.size() + _files.size():
			_cursor = 0
			break
		if Time.get_ticks_usec() >= deadline: break

func assign_to(unit: FlightBody) -> void:
	if _pending.is_empty(): return
	unit.prepared_paint = _pending.paint
	unit.prepared_clips = _pending.clips
	# Even a partial kit is useful. Missing surfaces/clips use the normal path.
	_pending = {}
	_cursor = 0

func _stage_board(host, single: bool) -> void:
	var lead: FlightBody = _units[_next_board]
	var board := preload("res://scripts/testbed/gustav_support_pedal.gd").new()
	board.platform_paint = host._platform_paint
	board.kind = FlightPedal.Kind.GUSTAV_SINGLE if single else FlightPedal.Kind.KILCE
	lead.add_child(board)
	if single: board.add_rider(lead)
	else: _seat_pair(board, lead, _units[_next_board + 1])
	_boards[_next_board] = board
	_next_board += 1 if single else 2

# Build the paired mesh directly. Register the hull and crew only at launch.
func _seat_pair(board: FlightPedal, lead: FlightBody, wing: FlightBody) -> void:
	board.owner_rider = lead
	lead.pedal_slot = 0
	wing.pedal_slot = 1
	board.riders.assign([lead, wing])
	board.refresh_state_visual()

func take_unit(index: int) -> BanditAI:
	var ai: BanditAI = _units.get(index)
	_units.erase(index)
	if ai == _assembling: _assembling = null
	if _units.is_empty(): _next_board = 0
	return ai

func take_board(index: int) -> FlightPedal:
	var board: FlightPedal = _boards.get(index)
	_boards.erase(index)
	return board

func clear() -> void:
	for unit in _units.values():
		if is_instance_valid(unit): unit.queue_free()
	_assembling = null
	_units.clear()
	_boards.clear()
	_next_board = 0
	_pending.clear()
	_cursor = 0
