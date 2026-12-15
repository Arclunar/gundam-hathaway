extends SubViewport
## F9 acquisition camera. It observes the existing sensor feed without changing
## selection, visibility layers, world geometry or the main camera.
const REFRESH := 1.0 / 18.0
const HOLD := 2.6
const WINDOW_HOLD := 5.0
# The first viewport owns the queue. Extra cameras are lazy, permanent slots.
# Never sort or compact them: a slot number is also its on-screen location.
var multi_window := false
var _extra: Array[SubViewport] = []

func feeds() -> Array:
	return [self] + _extra

func pause_feeds() -> void:
	for feed in feeds(): feed.render_target_update_mode = SubViewport.UPDATE_DISABLED

func shows(id:int) -> bool:
	for feed in feeds():
		if feed.track_id == id: return true
	return false

var lens := Camera3D.new()
var track_id := -1
var held := false
var _subject: WeakRef
var caption := ""
var distance := 0.0
var bracket := 0.15
var age := 0.0
var duration := HOLD
var _owner_id := 0
var _current := 0
var _shown := {}
var _waiting: Array[int] = []
var _refresh := 0.0

func _init() -> void:
	name = "ContactOptic"
	size = Vector2i(768, 432)
	gui_disable_input = true
	positional_shadow_atlas_size = 0
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(lens)

func _ready() -> void:
	var source := find_world_3d().environment
	if source:
		var env := source.duplicate() as Environment
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.ssr_enabled = false
		env.sdfgi_enabled = false
		env.volumetric_fog_enabled = false
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("a7b7da")
		env.ambient_light_energy = maxf(env.ambient_light_energy, 0.72)
		lens.environment = env

func close() -> void:
	_waiting.clear()
	for feed in feeds(): feed._stop()

func _stop() -> void:
	_current = 0
	held = false
	_subject = null
	track_id = -1
	caption = ""
	distance = 0.0
	bracket = 0.15
	age = 0.0
	_refresh = 0.0
	render_target_update_mode = SubViewport.UPDATE_DISABLED

func update_feed(player: Node3D, store, dt: float, skip_existing := false) -> void:
	if player.get_instance_id() != _owner_id:
		close()
		_shown.clear()
		_owner_id = player.get_instance_id()
	# A stale track may be kept in the list for five seconds. It must never
	# drive the live camera. Reordering the list does not trigger a discovery.
	for key in _shown.keys():
		if not store.tracks.has(key) or store.tracks[key].id != _shown[key]:
			_shown.erase(key)
	var seen := {}
	for unit in store.visible:
		if not is_instance_valid(unit) or not unit.alive or not unit.is_inside_tree(): continue
		var key: int = unit.get_instance_id()
		if not store.tracks.has(key): continue
		seen[key] = unit
		if skip_existing: _shown[key] = store.tracks[key].id
		if not _shown.has(key) and not _waiting.has(key):
			_waiting.append(key)
	for i in range(_waiting.size()-1, -1, -1):
		if not seen.has(_waiting[i]): _waiting.remove_at(i)
	var slots := feeds()
	for feed in slots:
		feed.age += dt
		if not feed._current: continue
		var subject = feed._subject.get_ref()
		if not is_instance_valid(subject) or not subject.alive or not subject.is_inside_tree() or not _shown.has(feed._current) or feed.age >= feed.duration:
			feed._stop()
			continue
		# During a roll or brief occlusion, hold the last observed frame.
		# Never move a camera to an unseen unit, or restart the expiry timer.
		if not seen.has(feed._current):
			if not multi_window:
				feed._stop()
				continue
			feed.held = true
			feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
		elif feed.held:
			feed.held = false
			feed._refresh = 0.0
	for i in (3 if multi_window else 1):
		if _waiting.is_empty(): break
		if i == slots.size():
			var extra:SubViewport = get_script().new()
			extra.world_3d = world_3d
			add_child(extra)
			_extra.append(extra)
			slots.append(extra)
		var feed = slots[i]
		if feed._current: continue
		feed._current = _waiting.pop_front()
		feed._subject = weakref(seen[feed._current])
		feed.track_id = store.tracks[feed._current].id
		_shown[feed._current] = feed.track_id
		feed.duration = WINDOW_HOLD if multi_window else HOLD
		feed.age = 0.0
		feed._refresh = 0.0
	for i in slots.size():
		var feed = slots[i]
		if not feed._current or feed.held: continue
		feed._refresh -= dt
		if feed._refresh > 0.0: continue
		# Stagger subsequent draws. Each new sighting gets its own first frame.
		feed._refresh = REFRESH * (1.0 + i/3.0) if feed.age == 0.0 else REFRESH
		feed._capture(player,store,seen)

func _capture(player:Node3D,store,seen:Dictionary) -> void:
	var t: Dictionary = store.tracks[_current]
	caption = str(t.kind) if t.identified else "UNKNOWN"
	distance = t.distance
	var unit: Node3D = seen[_current]
	var eye := player.global_position
	var focus := unit.global_position
	var separation := eye.distance_to(focus)
	if separation < 1.0:
		_stop()
		return
	# Preserve apparent size: the same lens sees a small speck far away and
	# may crop a close pass. Never pull the camera back to fit a whole suit.
	var up := Vector3.UP
	if absf(eye.direction_to(focus).dot(up)) > 0.998: up = Vector3.FORWARD
	lens.look_at_from_position(eye, focus, up)
	var approach := 1.0-smoothstep(600.0,2400.0,separation)
	var angle := lerpf(8.5,6.0-approach,smoothstep(0.0,0.32,age))
	lens.set_perspective(angle,minf(24.0,separation*0.25),maxf(60000.0,separation+1000.0))
	bracket = lerpf(0.135,0.34,1.0-smoothstep(250.0,1400.0,separation))
	render_target_update_mode = SubViewport.UPDATE_ONCE
