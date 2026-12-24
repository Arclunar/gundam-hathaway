extends RefCounted
## 12-10 (user: "完成1"): the first Gustav shot froze one physics step ~184 ms and the first Xi salvo ~100 ms
## (perf_probe --perf-cold), because missile models, Gustav FX frames, FX textures and sounds load on first use.
## Load them once at testbed start and keep a reference so they stay cached.
static var _held: Array = []
static var _ran := false
const UFX := preload("res://scripts/ai/gustav_upgrade_fx.gd")

## 12-22 user "深度优化": reading the models one after another on the main thread was 16 s of a 37 s start. The other
## cores read them at the same time, already while the sortie menu is open; the later load() calls find them ready.
static var _fetching: PackedStringArray = []
static func prefetch(args: PackedStringArray) -> void:
	if DisplayServer.get_name() == "headless": return # the dummy renderer is not thread-safe: random crashes in headless checks
	const LowTex := preload("res://scripts/flight/low_texture_models.gd")
	var want := PackedStringArray(["res://assets/models/xi_pod/xi_pod.glb", "res://assets/models/sortie_ships/valiant.scn", "res://assets/models/sortie_ships/seaweed.scn",
		preload("res://scripts/testbed/gustav_model.gd").selected(), SuitProfile.by_id(SuitProfile.Id.GUSTAV00).model_path, SuitProfile.by_id(SuitProfile.Id.XI).model_path,
		"res://assets/models/pedal_states/kilce_both.glb", "res://assets/models/pedal_states/kilce_empty.glb"])
	if "--immersive-city" in args:
		for f in ResourceLoader.list_directory("res://assets/models/coastal_city/"):
			if f.get_extension() == "glb": want.append("res://assets/models/coastal_city/" + f)
		want.append("res://assets/models/penelope_movie/penelope_recess_test.scn")
	if "--immersive" in args and not "--player-gustav" in args and not "--penelope" in args:
		for id in preload("res://scripts/immersive/immersive_allies.gd").SUITS: want.append(SuitProfile.by_id(id).model_path)
	for path in want:
		path = LowTex.resolve_model(path)
		if path in _fetching or not ResourceLoader.exists(path) or ResourceLoader.has_cached(path): continue
		if ResourceLoader.load_threaded_request(path, "", true) == OK: _fetching.append(path)

static func collect() -> void:
	for path in _fetching: _held.append(ResourceLoader.load_threaded_get(path))
	_fetching.clear()

static func run() -> void:
	if _ran: return
	_ran = true
	var t := Time.get_ticks_msec()
	for dir in ["res://assets/models/missiles/", "res://assets/models/gustav_upgrade/fx/", "res://assets/models/gustav_weapons/", "res://assets/vfx/missile/", "res://assets/vfx/xi_beam/"]:
		for f in ResourceLoader.list_directory(dir):
			if f.get_extension() in ["glb", "tres", "png", "gdshader"]:
				var r := ResourceLoader.load(dir + f)
				if r != null: _held.append(r)
	for f in ResourceLoader.list_directory("res://assets/models/missiles/"):
		if f.get_extension() == "glb": Missile._model(f) # fills Missile's own cache
	for name in SoundBank.SFX: Audio._stream(name, false) # AudioDirector caches by name
	# 12-10 user "新一波敌人出现的时候会卡住几秒": once a wave's wrecks are freed nothing references the Gustav
	# model, so the next wave's first Gustav reloaded and re-parsed it (~1.7 s). Keep it cached.
	const LowTex := preload("res://scripts/flight/low_texture_models.gd")
	for path in [preload("res://scripts/testbed/gustav_model.gd").selected(), SuitProfile.by_id(SuitProfile.Id.GUSTAV00).model_path]:
		if path != "" and ResourceLoader.exists(path):
			var model = load(LowTex.resolve_model(path))
			if model != null: _held.append(model)
	# PERF-1212: dismount clears all riders before rebuilding the EMPTY visual.
	# GUSTAV_SINGLE and KILCE share this asset; keep it cached before gameplay
	# instead of loading/parsing it synchronously on the first combat dismount.
	var empty_pedal_path := FlightPedal.model_path_of(FlightPedal.Kind.GUSTAV_SINGLE, FlightPedal.Vis.EMPTY)
	if ResourceLoader.exists(empty_pedal_path):
		var empty_pedal := load(empty_pedal_path)
		if empty_pedal != null: _held.append(empty_pedal)
	print("COMBAT_WARMUP %d resources + %d sounds in %d ms" % [_held.size(), SoundBank.SFX.size(), Time.get_ticks_msec() - t])

## First-call costs of the combat FX (material/particle setup), paid once at start far below the map.
static func fx(parent: Node3D) -> void:
	var at := Vector3(0.0, -20000.0, 0.0)
	var host := Node3D.new()
	parent.add_child(host)
	host.global_position = at
	var calls := {
		"flight_beam": func():
			var beam := preload("res://scripts/simulation/xi_beam.gd").spawn(host, host, at, Vector3.FORWARD, at + Vector3.FORWARD * 10.0, true, 1.0, true)
			beam._style_flight_beam(),
		"wreck_fire": func(): FX.wreck_fire(host, 10.0),
		"rifle_charge": func(): host.add_child(preload("res://scripts/simulation/xi_simulation_player.gd").charge_glow()),
		"launch_flash": func(): FX.launch_flash(parent, at),
		"rifle_flash": func(): UFX.rifle_flash(parent, at),
		"vulcan_flash": func(): UFX.vulcan_flash(parent, at),
		"beam_impact": func(): UFX.beam_impact(parent, at),
		"attach_rifle_beam": func(): UFX.attach_rifle_beam(host, Vector3.FORWARD),
		"attach_vulcan_tracer": func(): UFX.attach_vulcan_tracer(host, Vector3.FORWARD),
		"attach_flare_fx": func(): UFX.attach_flare_fx(host),
		"missile_explosion": func(): FX.missile_explosion(parent, at),
		"hit_burst": func(): FX.hit_burst(parent, at),
		"armor_hit": func(): FX.armor_hit(parent, at, Vector3.UP),
		"flak_burst": func(): FX.flak_burst(parent, at),
		"missile_low": func(): Missile.spawn(parent, at, Vector3.FORWARD, null, null, 0.0, Missile.Trail.LOW).queue_free(),
		"missile_high": func(): Missile.spawn(parent, at, Vector3.FORWARD, null, null, 0.0, Missile.Trail.HIGH).queue_free(),
		"funnel_micro": func(): Missile.funnel(parent, at, Vector3.FORWARD, null, null, 0.0, Missile.Trail.HIGH, 0.3, 140.0, "micro").queue_free(),
	}
	var report := []
	for k in calls:
		var t := Time.get_ticks_usec()
		calls[k].call()
		report.append("%s %.1f" % [k, (Time.get_ticks_usec() - t) / 1000.0])
	host.queue_free()
	print("COMBAT_WARMUP fx first-call ms: ", ", ".join(report))
