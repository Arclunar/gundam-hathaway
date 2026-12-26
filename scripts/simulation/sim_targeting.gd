extends RefCounted
## V2-07: auto-lock the nearest visible hostile, Tab cycles, lost lock -> next visible.
## Drives the existing LockOnSystem (select_target); its own cone auto-engage is turned off.
## Minimal Track Store: stable IDs, range, identification; unidentified tracks never expose a type.
const IDENTIFY_RANGE := 2500.0 # m; identification is sticky once reached
const TRACK_TIMEOUT := 5.0 # s without sight before a track is dropped
var tracks := {} # instance_id -> {id, unit: WeakRef, distance, identified, kind, last_seen}
var _next_id := 1
var visible: Array = [] # this tick, nearest first
var all_round := false # VR: the pilot looks any way, so sight is not limited to the picture ahead of the nose
## 12-10 user: console multi-select for the F salvo, track ids in pick order (kept after launch; SALVO CLR clears).
var salvo_picks: Array[int] = []

func visible_hostiles(player) -> Array:
	var camera: Camera3D = player.camera
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var result := []
	for unit in Game.live_hostiles_of(player):
		if not all_round and camera != null and not camera.is_position_in_frustum(unit.global_position): continue
		var query := PhysicsRayQueryParameters3D.create(player.global_position, unit.global_position)
		# Only the other members of this mounted assembly share its silhouette.
		var excluded:Array[RID]=[player.get_rid(),unit.get_rid()]
		var board=unit.board if unit.has_meta("sfs") else unit.get("escort_board")
		if is_instance_valid(board) and not board.free_flight:
			if board.hull!=unit: excluded.append(board.hull.get_rid())
			for rider in board.riders:
				if is_instance_valid(rider) and rider!=unit: excluded.append(rider.get_rid())
		query.exclude=excluded
		if not space.intersect_ray(query).is_empty(): continue # occluded
		if preload("res://scripts/combat/smoke_screen.gd").blocks_units(player, unit): continue # 12-19: intercept smoke
		result.append(unit)
	result.sort_custom(func(a, b): return a.global_position.distance_squared_to(player.global_position) < b.global_position.distance_squared_to(player.global_position))
	return result

func update(player, cycle: bool) -> void:
	var lock = player.lock
	visible = visible_hostiles(player)
	var now := Time.get_ticks_msec() / 1000.0
	for unit in visible:
		var key: int = unit.get_instance_id()
		if not tracks.has(key):
			tracks[key] = {"id": _next_id, "unit": weakref(unit), "identified": false, "kind": "UNKNOWN"}
			_next_id += 1
		var track: Dictionary = tracks[key]
		track["distance"] = unit.global_position.distance_to(player.global_position)
		track["last_seen"] = now
		# Bearing relative to the hull nose, degrees, right positive (console list arrow).
		var to: Vector3 = player.global_basis.inverse() * (unit.global_position - player.global_position)
		track["bearing"] = rad_to_deg(atan2(to.x, -to.z))
		if (unit.has_meta("sfs") or track["distance"] <= IDENTIFY_RANGE) and not track["identified"]:
			track["identified"] = true
			track["kind"] = unit.display_name
			track["category"] = "SFS" if unit.has_meta("sfs") else "MS"
	for key in tracks.keys():
		var unit = tracks[key]["unit"].get_ref()
		if unit == null or not unit.alive or now - tracks[key]["last_seen"] > TRACK_TIMEOUT: tracks.erase(key)
	salvo_picks = salvo_picks.filter(func(id): return _unit_of(id) != null) # dead / lost picks drop out
	if lock == null or not is_instance_valid(lock): return
	lock.auto_engage_limit = 0 # this module decides; no competing cone auto-engage
	var current = lock.target if is_instance_valid(lock.target) and lock.target.alive else null
	if cycle and not visible.is_empty():
		var index := visible.find(current)
		lock.select_target(visible[(index + 1) % visible.size()])
	elif current == null and not visible.is_empty():
		lock.select_target(visible[0])

## UI view: only observed fields; type stays UNKNOWN until identified.
func list() -> Array:
	var rows := []
	for key in tracks:
		var t: Dictionary = tracks[key]
		rows.append({"category":t.get("category","MS"),"id": t["id"], "distance": t.get("distance", 0.0), "bearing": t.get("bearing", 0.0), "kind": t["kind"], "name": "%s-%d" % [t["kind"], t["id"]], "identified": t["identified"]})
	rows.sort_custom(func(a, b): return a["id"] < b["id"])
	return rows

## Console "cycle_target": same rule as Tab; true only if the lock actually moved to another track.
func cycle(player) -> bool:
	var before = player.lock.target if player.lock != null else null
	update(player, true)
	return player.lock != null and player.lock.target != before and player.lock.target != null

func _unit_of(id: int) -> Node3D:
	for key in tracks:
		if tracks[key]["id"] == id:
			var unit = tracks[key]["unit"].get_ref()
			return unit if unit != null and unit.alive else null
	return null

## Console "toggle_salvo_pick": add / remove a live track; false if the track is gone.
func toggle_pick(id: int) -> bool:
	if id in salvo_picks:
		salvo_picks.erase(id)
		return true
	if _unit_of(id) == null: return false
	salvo_picks.append(id)
	return true

## Live picked units in pick order (empty = no multi-select).
func pick_units() -> Array:
	var out := []
	for id in salvo_picks:
		var u := _unit_of(id)
		if u != null: out.append(u)
	return out

func select(player, id: int) -> bool:
	for key in tracks:
		if tracks[key]["id"] == id:
			var unit = tracks[key]["unit"].get_ref()
			return unit != null and player.lock != null and (player.lock.target == unit or player.lock.select_target(unit))
	return false
