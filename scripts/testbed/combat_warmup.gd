extends RefCounted
## 12-10 (user: "完成1"): the first Gustav shot froze one physics step ~184 ms and the first Xi salvo ~100 ms
## (perf_probe --perf-cold), because missile models, Gustav FX frames, FX textures and sounds load on first use.
## Load them once at testbed start and keep a reference so they stay cached.
static var _held: Array = []
const UFX := preload("res://scripts/ai/gustav_upgrade_fx.gd")

static func run() -> void:
	if not _held.is_empty(): return
	var t := Time.get_ticks_msec()
	for dir in ["res://assets/models/missiles/", "res://assets/models/gustav_upgrade/fx/", "res://assets/models/gustav_weapons/", "res://assets/vfx/missile/", "res://assets/vfx/xi_beam/"]:
		for f in ResourceLoader.list_directory(dir):
			if f.get_extension() in ["glb", "tres", "png", "gdshader"]:
				var r := ResourceLoader.load(dir + f)
				if r != null: _held.append(r)
	for f in ResourceLoader.list_directory("res://assets/models/missiles/"):
		if f.get_extension() == "glb": Missile._model(f) # fills Missile's own cache
	for name in SoundBank.SFX: Audio._stream(name, false) # AudioDirector caches by name
	print("COMBAT_WARMUP %d resources + %d sounds in %d ms" % [_held.size(), SoundBank.SFX.size(), Time.get_ticks_msec() - t])

## First-call costs of the combat FX (material/particle setup), paid once at start far below the map.
static func fx(parent: Node3D) -> void:
	var at := Vector3(0.0, -20000.0, 0.0)
	var host := Node3D.new()
	parent.add_child(host)
	host.global_position = at
	var calls := {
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
		var t2 := Time.get_ticks_usec()
		calls[k].call() # second call = the steady per-use cost
		report.append("%s %.1f/%.1f" % [k, (t2 - t) / 1000.0, (Time.get_ticks_usec() - t2) / 1000.0])
	host.queue_free()
	print("COMBAT_WARMUP fx ms first/second: ", ", ".join(report))
