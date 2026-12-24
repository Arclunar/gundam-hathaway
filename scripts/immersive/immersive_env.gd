extends Node3D
## 12-20 user: immersive battlefield (launch_immersive/immersive_combat.cmd -> --immersive). Same sortie menu and
## combat as the test entries; the environment takes part:
## - cloud cores break sight / locks (both ways), Minovsky density zones shorten detection range
## - thunderstorm cycle: rain, lightning that lights the sky and briefly reveals everyone, thunder by distance
## - sea: beams hitting the water raise steam (blocks sight a few s), rounds splash, wrecks burn on an oil slick
## - Pacific: Federation flotilla (AA, star shells, destructible), fishing boats, resupply point
## Built only with --immersive: the original test entries never create this node.
const SmokeScreen := preload("res://scripts/combat/smoke_screen.gd")
const Fleet := preload("res://scripts/immersive/immersive_fleet.gd")
const Overlay := preload("res://scripts/immersive/immersive_overlay.gd")
const FX := preload("res://scripts/world/fx.gd")
const Story := preload("res://scripts/immersive/immersive_story.gd")
const Weather := preload("res://scripts/immersive/immersive_weather.gd")
const City := preload("res://scripts/immersive/immersive_city.gd")
const Allies := preload("res://scripts/immersive/immersive_allies.gd")
const CityStory := preload("res://scripts/immersive/immersive_city_story.gd")
var story # immersive_story.gd: this run's story and the battlefield it decides

var tb # xi_testbed
var fleet: Node3D
var overlay: CanvasLayer
var rng := RandomNumberGenerator.new()

# ---- clouds: low + main cumulus cores (inner 60 % of each ellipsoid) in a coarse grid
const CLOUD_CELL := 6000.0
const CLOUD_CORE := 0.6
const CLOUD_ZONE_R := 34000.0 # only the banks over the battle area
var _cells := {} # Vector2i -> Array[[center, inv_half]]
var _cloud_floor := INF
var player_in_cloud := false

# ---- Minovsky density zones: detection range drops from CLEAR_M to DENSE_M at full density
const CLEAR_M := 9000.0
const DENSE_M := 700.0
var zones: Array[Dictionary] = [] # {c, r, density, drift}
var player_density := 0.0

# ---- reveal: lightning shows everyone; star shells show single units
var _reveal_all := 0.0
var _lit := {} # unit -> seconds left
var _lit_pos: Array[Vector3] = []

# ---- weather
const STORM_CYCLE_S := 360.0
var storm := 0.0
var _clock := 0.0
var city: Node3D # immersive_city.gd (--immersive-city story mode only)
var city_story: Node # immersive_city_story.gd
var allies: Node # immersive_allies.gd: Mafty's Messers, null for a Federation player
var weather: Node3D # immersive_weather.gd: rain, rain shafts, lightning, thunder, storm fog

# ---- sea events
var _beam_seen := {} # unit -> [last tick, next allowed time]
var _was_falling := {} # unit -> bool
const STEAM_BLOCK_R := 45.0

func _ready() -> void:
	name = "ImmersiveBattlefield"
	story = Story.new()
	story.env = self
	var args: PackedStringArray = tb.launch_args
	var i := args.find("--story-seed")
	var seed_value := int(args[i + 1]) if i >= 0 and i + 1 < args.size() else randi() % 1000000
	var city_mode: bool = "--immersive-city" in args and tb.launch_settings.map == MapDef.Id.PACIFIC
	story.generate(seed_value, tb._gustav_player() or tb.player.profile.id == SuitProfile.Id.PENELOPE, city_mode)
	rng.seed = seed_value
	_build_clouds()
	_build_zones()
	overlay = Overlay.new()
	overlay.task = task_card
	add_child(overlay)
	weather = Weather.new()
	weather.env = self
	add_child(weather)
	add_child(story)
	story.start()
	if city_mode: # 12-22 user: coastal city story mode replaces the flotilla
		city = City.new()
		city.env = self
		add_child(city)
		city_story = CityStory.new()
		city_story.env = self
		city_story.story = story
		city_story.city = city
		add_child(city_story)
	elif tb.launch_settings.map == MapDef.Id.PACIFIC:
		fleet = Fleet.new()
		fleet.env = self
		add_child(fleet)
	if not story.federation:
		allies = Allies.new()
		allies.env = self
		add_child(allies)
	if not replaying(): add_child(preload("res://scripts/melee/melee_front.gd").new(tb)) # MEL-003: beam-saber duels
	tb.projectiles.child_entered_tree.connect(_on_projectile)
	_cinematic_sky()
	SmokeScreen.extra_block = blocks
	tree_exiting.connect(func(): SmokeScreen.extra_block = Callable())

## 12-22 perf: the first explosion of a fight froze ~125 ms (GPU pipelines compile on first draw; the testbed's
## combat_warmup spawns its FX 20 km under the map, out of view, so it only pays the CPU side). Fire every combat /
## city effect once, 8 km ahead inside the view. PERF-007: called by the testbed under the loading screen (it used to run
## in the first second of play, a 69 ms frame), and the materials are kept: Godot drops a compiled shader with the last
## material using it, so the glass cost 22 ms again whenever none was left in the air.
var _warm_materials: Array = []
func warm_gpu() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or replaying(): return
	var at := cam.global_position - cam.global_basis.z * 8000.0
	var parent: Node = tb.projectiles
	FX.explosion(parent, at, 1.0)
	FX.missile_explosion(parent, at, "std", true, 20.0)
	FX.missile_explosion(parent, at, "std", false, 14.0)
	FX.beam_impact(parent, at)
	FX.hit_spark(parent, at, 0.5)
	FX.armor_hit(parent, at, Vector3.UP, 5.0)
	FX.flak_burst(parent, at)
	var root := _fx_root(at, 3.0)
	if root != null:
		root.add_child(_puffs(4, 1.0, 2.0, Vector3.UP, 1.0, 2.0, Color(0.5, 0.5, 0.5, 0.5)))
		root.add_child(_puffs(4, 1.0, 2.0, Vector3.UP, 1.0, 2.0, Color(1.0, 0.5, 0.2, 0.8), 0.0, 0.0, true))
	if city != null: city.warm(at)
	splash(at, 0.2)
	FX.launch_flash(parent, at)
	var glow := preload("res://scripts/simulation/xi_simulation_player.gd").charge_glow()
	_fx_root(at, 1.0).add_child(glow)
	for p: GPUParticles3D in find_children("*", "GPUParticles3D", true, false): _warm_materials.append_array([p.process_material, p.draw_pass_1, p.material_override])

func replaying() -> bool:
	return tb.Replay.mode == "play"

func units() -> Array:
	var all: Array = tb.replay_units().filter(func(u): return is_instance_valid(u) and (u.visible or u not in tb.allies)) # allies out at sea do not count
	if is_instance_valid(tb.player): all.append(tb.player)
	return all

# ================================================================ sight
## SmokeScreen.extra_block: true = no sight / lock between a and b.
func blocks(a: Vector3, b: Vector3) -> bool:
	if _reveal_all > 0.0: return false
	for p in _lit_pos:
		if p.distance_squared_to(a) < 900.0 or p.distance_squared_to(b) < 900.0: return false
	if a.distance_to(b) > minf(detect_range(a), detect_range(b)): return true
	return cloud_between(a, b) or (city != null and city.blocks(a, b))

func density_at(p: Vector3) -> float:
	var d := 0.0
	for z in zones:
		var r: float = z.r
		d = maxf(d, float(z.density) * (1.0 - smoothstep(r * 0.6, r, p.distance_to(z.c))))
	return d

func detect_range(p: Vector3) -> float:
	return lerpf(CLEAR_M, DENSE_M, density_at(p))

func cloud_between(a: Vector3, b: Vector3) -> bool:
	if maxf(a.y, b.y) < _cloud_floor: return false
	var lo := Vector2i(floori(minf(a.x, b.x) / CLOUD_CELL), floori(minf(a.z, b.z) / CLOUD_CELL))
	var hi := Vector2i(floori(maxf(a.x, b.x) / CLOUD_CELL), floori(maxf(a.z, b.z) / CLOUD_CELL))
	var seen := {}
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			for core in _cells.get(Vector2i(x, z), []):
				if seen.has(core): continue
				seen[core] = true
				var c: Vector3 = core[0]
				var inv: Vector3 = core[1]
				if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, (a - c) * inv, (b - c) * inv).length_squared() < 1.0: return true
	return false

func in_cloud(p: Vector3) -> bool:
	if p.y < _cloud_floor: return false
	for core in _cells.get(Vector2i(floori(p.x / CLOUD_CELL), floori(p.z / CLOUD_CELL)), []):
		if ((p - core[0]) * core[1]).length_squared() < 1.0: return true
	return false

## Searchlight / star shell: this unit can be seen through clouds and density for `seconds`.
func light_up(unit: Node3D, seconds: float) -> void:
	_lit[unit] = maxf(float(_lit.get(unit, 0.0)), seconds)

func is_lit(unit: Node3D) -> bool:
	return _lit.has(unit)

func _build_clouds() -> void:
	var bands: Array = tb.world.cloud_bands
	for band in mini(2, bands.size()):
		for xf: Transform3D in bands[band]:
			if Vector2(xf.origin.x, xf.origin.z).length() > CLOUD_ZONE_R: continue
			var half := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.x.length()) * 0.5 * CLOUD_CORE
			var core := [xf.origin, Vector3(1.0 / half.x, 1.0 / half.y, 1.0 / half.z)]
			_cloud_floor = minf(_cloud_floor, xf.origin.y - half.y)
			for x in range(floori((xf.origin.x - half.x) / CLOUD_CELL), floori((xf.origin.x + half.x) / CLOUD_CELL) + 1):
				for z in range(floori((xf.origin.z - half.z) / CLOUD_CELL), floori((xf.origin.z + half.z) / CLOUD_CELL) + 1):
					var key := Vector2i(x, z)
					if not _cells.has(key): _cells[key] = []
					_cells[key].append(core)

func _build_zones() -> void:
	var n: int = story.p.zone_count
	for i in n:
		var ang := TAU * i / n + rng.randf_range(-0.4, 0.4)
		var dist := rng.randf_range(2500.0, 7000.0)
		zones.append({"c": Vector3(cos(ang) * dist, rng.randf_range(600.0, 1800.0), sin(ang) * dist),
			"r": rng.randf_range(2600.0, 3800.0), "density": rng.randf_range(story.p.density_lo, story.p.density_hi),
			"drift": Vector3(rng.randf_range(-6.0, 6.0), 0.0, rng.randf_range(-6.0, 6.0))})

# ================================================================ weather
## Night sky of the story: a larger moon and more stars; the storm veils them and lightning lights the cloud deck.
var _sky_mat: ShaderMaterial
var _sky_weather := Vector2(-1.0, -1.0) # last storm veil / flash given to the sky
func _cinematic_sky() -> void:
	_sky_mat = tb.world.get("_sky_mat")
	if _sky_mat == null or tb.world.time_of_day == null or tb.world.time_of_day.preset != TimeOfDay.Preset.NIGHT:
		_sky_mat = null
		return
	_sky_mat.set_shader_parameter("star_coverage", 0.5)
	_sky_mat.set_shader_parameter("star_amount", 1.4)
	_sky_mat.set_shader_parameter("disc_size", story.p.moon_size)
	_sky_mat.set_shader_parameter("disc_halo", 0.7)

## Story twist: hold the weather at `value` (0 calm .. 1 storm) for `seconds`, easing in and out.
var _ovr := 0.0
var _ovr_w := 0.0
var _ovr_left := 0.0
func storm_override(value: float, seconds: float) -> void:
	_ovr = value
	_ovr_left = seconds

## Story twist: another fight over the horizon - flashes and booms 12-16 km away for a few seconds.
func distant_battle() -> void:
	var p: Node3D = tb.player
	if not is_instance_valid(p): return
	var ang := rng.randf() * TAU
	var base := p.global_position * Vector3(1, 0, 1) + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(12000.0, 16000.0)
	for k in 7:
		get_tree().create_timer(k * rng.randf_range(0.6, 1.4), false).timeout.connect(func():
			var at := base + Vector3(rng.randf_range(-900, 900), rng.randf_range(50, 900), rng.randf_range(-900, 900))
			FX.explosion(tb.projectiles, at, rng.randf_range(4.0, 7.0))
			var glow := OmniLight3D.new()
			glow.omni_range = 6000.0
			glow.light_energy = 3.0
			glow.light_color = Color(1.0, 0.6, 0.3)
			glow.shadow_enabled = false
			add_child(glow)
			glow.global_position = at
			var t := glow.create_tween()
			t.tween_property(glow, "light_energy", 0.0, 1.2)
			t.tween_callback(glow.queue_free)
			get_tree().create_timer(minf(p.global_position.distance_to(at) / 340.0, 8.0), false).timeout.connect(func(): Audio.play_explosion(at)))

# ================================================================ tick
## [title, body] of the running mission for the briefing card; [] when it is over.
func task_card() -> Array:
	var now := task_text()
	if now == "": return []
	return [story.title, "%s\n\n当前任务：%s\n\n剧情 #%d" % [city_story.recap(), now, story.seed_]] if city_story != null else [story.title, story.briefing + "\n\n剧情 #%d" % story.seed_]

func task_text() -> String:
	return city_story.task_text() if city_story != null else "击退来袭的敌机"

func _physics_process(delta: float) -> void:
	_clock += delta
	var cycle: float = story.p.storm_cycle # calm -> storm -> calm; length and starting point are the story's
	var natural := 0.15 + 0.85 * (0.5 - 0.5 * cos((_clock / cycle + float(story.p.storm_phase)) * TAU))
	_ovr_left = maxf(_ovr_left - delta, 0.0)
	_ovr_w = move_toward(_ovr_w, 1.0 if _ovr_left > 0.0 else 0.0, delta / 12.0) # weather turns over ~12 s
	storm = lerpf(natural, _ovr, _ovr_w)
	_reveal_all = maxf(_reveal_all - delta, 0.0)
	for u in _lit.keys():
		_lit[u] = float(_lit[u]) - delta
		if not is_instance_valid(u) or float(_lit[u]) <= 0.0: _lit.erase(u)
	_lit_pos.clear()
	for u in _lit: _lit_pos.append(u.global_position)
	for z in zones: z.c += z.drift * delta
	var p: Node3D = tb.player
	if is_instance_valid(p):
		player_in_cloud = in_cloud(p.global_position)
		player_density = density_at(p.global_position)
	_sea_events()
	if _sky_mat != null: # only on a real change: every write re-renders the reflection cube map
		var weather_now := Vector2(snappedf(smoothstep(0.3, 0.95, storm) * 0.8, 0.01), snappedf(weather.flash, 0.01))
		if weather_now != _sky_weather:
			_sky_weather = weather_now
			_sky_mat.set_shader_parameter("storm_veil", weather_now.x)
			_sky_mat.set_shader_parameter("sky_flash", weather_now.y)
	overlay.status(self)

# ================================================================ sea
func _sea_events() -> void:
	var now := _clock
	for u in units():
		if not is_instance_valid(u): continue
		var lb = u.get("last_beam")
		if lb is Dictionary and lb.has("tick"):
			var seen: Array = _beam_seen.get(u, [-1, 0.0])
			if lb.tick != seen[0] and now >= float(seen[1]):
				var o: Vector3 = lb.origin
				var pt: Vector3 = lb.point
				var hit = lb.get("collider") # may be destroyed since the shot
				if city != null and is_instance_valid(hit) and hit.name == "CityGround":
					FX.beam_impact(tb.projectiles, pt)
					city._dust(pt, 16, 8.0, 12.0)
					seen = [lb.tick, now + 0.3]
				elif lb.get("collider") == null and pt.y < 3.0 and o.y > pt.y:
					steam(o.lerp(pt, clampf(o.y / maxf(o.y - pt.y, 0.001), 0.0, 1.0)) * Vector3(1, 0, 1))
					seen = [lb.tick, now + 0.3]
				else: seen = [lb.tick, seen[1]]
				_beam_seen[u] = seen
		if u.has_method("crashing"):
			var falling: bool = u.crashing()
			if _was_falling.get(u, false) and not falling and u.global_position.y < 60.0:
				var at: Vector3 = u.global_position * Vector3(1, 0, 1)
				if city != null and city.on_land(at): # crashed into the streets
					at.y = city.GROUND_Y
					FX.explosion(tb.projectiles, at + Vector3.UP * 4.0, 2.0)
					Audio.play_explosion(at)
					city._dust(at, 40, 18.0, 26.0)
					city._debris(at, 30, 16.0, Vector3(8, 2, 8))
					oil_fire(at + Vector3.UP * 1.0, 16.0, 60.0)
				else:
					splash(at, 2.2)
					oil_fire(at, 22.0, 45.0)
			_was_falling[u] = falling

func _on_projectile(n: Node) -> void:
	if n is Missile:
		n.tree_exiting.connect(_round_gone.bind(n), CONNECT_ONE_SHOT)
		if fleet != null: fleet.rounds.append(n)

## A missile left the tree. Read it now, act next frame: during tree_exiting the projectiles node is busy and
## add_child of the blast FX fails ("Parent node is busy setting up children").
func _round_gone(m: Node3D) -> void:
	if not is_instance_valid(m) or not is_inside_tree(): return
	_round_blast.call_deferred(m.global_position, m.get("shooter"), m.has_meta(&"ship_hit"))

func _round_blast(at: Vector3, shooter, ship_hit: bool) -> void:
	if not is_inside_tree(): return
	var src = shooter if is_instance_valid(shooter) else null
	if city != null:
		city.blast(at, 30.0, 700.0, src)
		if city.on_land(at) and at.y < 30.0:
			city._dust(at, 20, 10.0, 14.0)
			city._debris(at, 18, 14.0, Vector3(4, 1, 4))
			return
	if at.y < 30.0: splash(at * Vector3(1, 0, 1), 1.0)
	if fleet != null and not ship_hit: fleet.blast(at, 35.0, 160.0, src)

## Beam into the sea: a boiling steam column, thick enough to hide behind for a few seconds.
func steam(at: Vector3) -> void:
	var root := _fx_root(at, 7.0)
	if root == null: return
	root.add_child(_puffs(160, 6.5, 22.0, Vector3(0, 9.0, 0), 14.0, 36.0, Color(0.82, 0.85, 0.9, 0.55), 0.85))
	var core := Node3D.new()
	root.add_child(core)
	core.position = Vector3.UP * 40.0
	SmokeScreen.brief(core, STEAM_BLOCK_R, 5.0)

func splash(at: Vector3, scale_ := 1.0) -> void:
	var root := _fx_root(at, 3.5)
	if root == null: return
	root.add_child(_puffs(int(90 * scale_), 2.4, 6.0 * scale_, Vector3(0, 55.0 * scale_, 0), 4.0 * scale_, 12.0 * scale_, Color(0.85, 0.9, 0.95, 0.8), 1.0, -32.0))

## Burning oil slick where a wreck went in: flames, smoke and a flickering light on the water.
func oil_fire(at: Vector3, radius: float, life: float) -> void:
	var root := _fx_root(at, life + 4.0)
	if root == null: return
	var flames := _puffs(70, 1.3, radius, Vector3(0, 9.0, 0), 5.0, 12.0, Color(1.0, 0.5, 0.16, 0.9), 0.0, 0.0, true)
	flames.one_shot = false
	root.add_child(flames)
	var smoke := _puffs(40, 7.0, radius * 0.6, Vector3(0, 14.0, 0), 10.0, 34.0, Color(0.08, 0.075, 0.07, 0.65), 0.0)
	smoke.one_shot = false
	root.add_child(smoke)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.22)
	light.omni_range = radius * 9.0
	light.position = Vector3.UP * 6.0
	root.add_child(light)
	var t := root.create_tween().set_loops(int(life / 0.24))
	t.tween_callback(func(): light.light_energy = rng.randf_range(2.2, 3.6))
	t.tween_interval(0.24)
	get_tree().create_timer(life, false).timeout.connect(func():
		if is_instance_valid(flames): flames.emitting = false
		if is_instance_valid(smoke): smoke.emitting = false
		if is_instance_valid(light): light.create_tween().tween_property(light, "light_energy", 0.0, 3.0))

func _fx_root(at: Vector3, life: float) -> Node3D:
	if not is_inside_tree(): return null
	var root := Node3D.new()
	root.top_level = true
	add_child(root)
	root.global_position = at
	get_tree().create_timer(life, false).timeout.connect(root.queue_free)
	return root

func _puffs(amount: int, life: float, radius: float, vel: Vector3, size_lo: float, size_hi: float, color: Color,
		explosive := 0.7, gravity := 0.0, additive := false) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = explosive
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = radius
	pm.direction = vel.normalized() if vel != Vector3.ZERO else Vector3.UP
	pm.spread = 18.0
	pm.initial_velocity_min = vel.length() * 0.6
	pm.initial_velocity_max = vel.length() * 1.2
	pm.gravity = Vector3(0, gravity, 0)
	pm.damping_min = 1.0
	pm.damping_max = 3.0
	pm.scale_min = size_lo
	pm.scale_max = size_hi
	pm.scale_curve = FX._curve([Vector2(0.0, 0.5), Vector2(0.3, 1.0), Vector2(1.0, 1.6)])
	var g := Gradient.new()
	g.set_color(0, Color(color, 0.0))
	g.add_point(0.08, color)
	g.set_color(g.get_point_count() - 1, Color(color, 0.0))
	pm.color_ramp = FX._ramp(g)
	FX._puff_variety(pm)
	p.process_material = pm
	if additive:
		var q := QuadMesh.new()
		q.size = Vector2(1.6, 1.6)
		var m := FX._additive(Color(1.0, 0.55, 0.2), 3.0)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		q.material = m
		p.draw_pass_1 = q
	else:
		p.draw_pass_1 = FX._smoke_puff_quad()
	p.visibility_aabb = AABB(Vector3(-1, -0.2, -1) * radius * 4.0 + Vector3(0, -40, 0), Vector3(2, 3, 2) * radius * 4.0 + Vector3(0, vel.length() * life + 80.0, 0))
	p.emitting = true
	return p

