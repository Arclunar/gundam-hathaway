extends Node3D
## 12-23 perf: a manned flight board is ~690 separate meshes plus ten nozzles of four emitters. Beyond RANGE_M it
## draws three merged ones instead (deck, front seat, rear seat; built once per model) and two of the nozzles.
## The real model is detached while far, so it is not moved either (see immersive_suit_lod.gd).
const SuitLod := preload("res://scripts/immersive/immersive_suit_lod.gd")
const RANGE_M := 300.0 # 12-23: was 700; the merged pieces keep their pictures now
static var _cache := {} # kind + piece -> Mesh
var board: Node3D
var far := false
var _model: Node3D
var _rest := Transform3D.IDENTITY
var _bodies: Array[MeshInstance3D] = []

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not board.alive or not is_instance_valid(board._model): return
	if not far and board._model.is_visible_in_tree() and _bodies.is_empty(): _build() # while loading, not at the first swap
	var want: bool = cam.global_position.distance_to(board.global_position) > RANGE_M * (0.95 if far else 1.0) \
		and not Settings.low_end_60 and SuitLod.focus != board.hull.get_instance_id()
	if far and _model.visible: _model.visible = false # something refreshed it
	if want == far: return
	if want: _show_far()
	else: show_real()

## Seats are only split off where the board can show and hide them.
func _pieces() -> Array:
	var seats: Array = board._seat_groups if board._cached_model_id == board._model.get_instance_id() else []
	return [null] + seats

func _build() -> void:
	var seats := _pieces()
	for i in seats.size():
		var key := "%d %d %d" % [board.kind, i, seats.size()]
		if not _cache.has(key): _cache[key] = _merge(board._model, seats[i], board._seat_origins[i - 1] if i > 0 else Transform3D.IDENTITY, seats)
		var m := MeshInstance3D.new()
		m.mesh = _cache[key]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_bodies.append(m)

func _show_far() -> void:
	if not board._model.visible: return
	var seats := _pieces()
	if _bodies.size() != seats.size():
		for m in _bodies: m.queue_free()
		_bodies.clear()
		_build()
	far = true
	_model = board._model
	_rest = _model.transform
	transform = board.global_transform.affine_inverse() * _model.global_transform
	for i in _bodies.size(): _bodies[i].visible = i == 0 or seats[i].visible
	_model.visible = false
	_model.top_level = true
	_jets(false)

func show_real() -> void:
	if not far: return
	far = false
	for m in _bodies: m.visible = false
	if is_instance_valid(_model):
		_model.top_level = false
		_model.transform = _rest
		_model.visible = not board._cockpit_hidden
	_jets(true)

## The propulsion script owns emitting and the glows; this only hides emitters.
func _jets(all: bool) -> void:
	var p := board.get_node_or_null("PedalPropulsion")
	if p == null: return
	for i in p.jets.size():
		p.jets[i].smoke.visible = all
		p.jets[i].flame.visible = all or i % 5 == 4 # the middle nozzle of each engine
		p.jets[i].dash.visible = all or i % 5 == 4

## An empty seat is parked off the model, so a seat is measured from its own frame and put back at `home`.
static func _merge(model: Node3D, seat: Node3D, home: Transform3D, seats: Array) -> Mesh:
	var g := SuitLod.Geometry.new()
	var count := 0
	var inv := home * seat.global_transform.affine_inverse() if seat != null else model.global_transform.affine_inverse()
	for m: MeshInstance3D in (seat if seat != null else model).find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or (seat == null and seats.any(func(s): return s != null and s.is_ancestor_of(m))): continue
		if m.visibility_range_end > 0.0 and m.visibility_range_end < RANGE_M: continue # the real board has dropped it by then
		count += 1
		for s in m.mesh.get_surface_count(): g.add(m, s, inv * m.global_transform)
	print("[board lod] %d parts -> 1, %d tris" % [count, g.idx.size() / 3])
	return g.mesh()
