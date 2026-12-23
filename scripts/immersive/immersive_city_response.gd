extends Node3D
## 12-22 user: the city reacts to the fight. A coarse map of danger / power cuts (shader uniform city_state) keeps cars
## out of the fighting and darkens the streets round a collapse; the first contact sets off the air-raid sirens: the
## windows go dark block by block and the traffic drains out of the city (city_alarm); fire engines with blue lights
## drive to the buildings that came down.
const Plan := preload("res://scripts/immersive/immersive_city_plan.gd")
const NX := 44
const NZ := 34
const SITES_MAX := 6
const SITE_S := 170.0 # fire engines stay this long
const DRIVE_S := 24.0
const DRIVE_M := 340.0
const SIREN_S := 48.0
const SIREN_AT := [Vector3(400, 60, -4300), Vector3(-2700, 60, -3600), Vector3(2900, 60, -5600), Vector3(-2600, 60, -6600)]

var city # immersive_city.gd
var mats: Array = [] # ShaderMaterials that read city_state / city_alarm
var alarm := 0.0
var _alarm_on := false
var _bytes := PackedByteArray()
var _danger := {} # texel -> 0..1
var _tex: ImageTexture
var _dirty := false
var _step := 0.0
var _dark: Array = [] # buildings still to switch their lights off
var _due: Array = [] # {at (seconds left), b}
var _sites: Array = [] # {root, cars: [[node, from s, to s, lane]], axis, line, t, light, sound, flashes}
var _engine_mat: ShaderMaterial
var _wail: AudioStreamWAV
var _hilo: AudioStreamWAV

func setup(materials: Array) -> void:
	mats = materials
	_bytes.resize(NX * NZ * 2)
	_tex = ImageTexture.create_from_image(Image.create_from_data(NX, NZ, false, Image.FORMAT_RG8, _bytes))
	for m in mats: m.set_shader_parameter("city_state", _tex)
	_engine_mat = ShaderMaterial.new()
	_engine_mat.shader = preload("res://shaders/immersive_city_props.gdshader")
	_engine_mat.set_shader_parameter("livery", Color(0.42, 0.02, 0.015, 1.0))
	_wail = _tone(12.0, func(t: float) -> float: return lerpf(240.0, 470.0, smoothstep(0.0, 4.5, t) * (1.0 - smoothstep(7.0, 11.8, t))))
	_hilo = _tone(1.1, func(t: float) -> float: return 960.0 if t < 0.55 else 770.0)

## A looping horn: f(t) = pitch in Hz.
static func _tone(seconds: float, f: Callable) -> AudioStreamWAV:
	var rate := 11025
	var n := int(seconds * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		phase += TAU * float(f.call(float(i) / rate)) / rate
		var edge := minf(minf(i, n - i) / 200.0, 1.0)
		data.encode_s16(i * 2, int((sin(phase) * 0.6 + sin(phase * 2.0) * 0.25 + sin(phase * 3.0) * 0.12) * edge * 15000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w

func _speaker(stream: AudioStream, at: Vector3, db: float, reach: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.bus = Audio._bus_for("boom_m")
	a.volume_db = db
	a.max_db = db
	a.unit_size = reach * 0.15
	a.max_distance = reach
	a.position = at
	return a

# ================================================================ danger map
func danger(at: Vector3, amount: float, radius: float, power_cut := false) -> void:
	var c := (Vector2(at.x, at.z) - Plan.ORIGIN) / Plan.CELL
	var r := radius / Plan.CELL
	for j in range(maxi(floori(c.y - r), 0), mini(ceili(c.y + r), NZ)):
		for i in range(maxi(floori(c.x - r), 0), mini(ceili(c.x + r), NX)):
			var k := clampf(1.3 - Vector2(i + 0.5, j + 0.5).distance_to(c) / maxf(r, 0.5), 0.0, 1.0) * amount
			if k <= 0.02: continue
			var key := j * NX + i
			_danger[key] = minf(maxf(_danger.get(key, 0.0), k) + 0.15 * k, 1.0)
			if power_cut and k > 0.75: _bytes[key * 2 + 1] = 255
	_dirty = true

func _tick_map(dt: float) -> void:
	for key in _danger.keys(): # calm again after about two minutes
		_danger[key] -= dt / 120.0
		_bytes[key * 2] = int(clampf(_danger[key], 0.0, 1.0) * 255.0)
		if _danger[key] <= 0.0: _danger.erase(key)
		_dirty = true
	if not _dirty: return
	_dirty = false
	_tex.update(Image.create_from_data(NX, NZ, false, Image.FORMAT_RG8, _bytes))

# ================================================================ events
## First contact: sirens, lights out, everybody leaves.
func raise_alarm() -> void:
	if _alarm_on: return
	_alarm_on = true
	_dark = city.buildings.filter(func(b): return b.alive and b.home > 0.0 and city.rng.randf() < 0.7)
	for i in _dark.size(): # any order
		var j: int = city.rng.randi_range(i, _dark.size() - 1)
		var t = _dark[i]; _dark[i] = _dark[j]; _dark[j] = t
	for at in SIREN_AT:
		var a := _speaker(_wail, at, -4.0, 5200.0)
		add_child(a)
		a.play(city.rng.randf() * 1.5)
		var tw := a.create_tween()
		tw.tween_interval(SIREN_S)
		tw.tween_property(a, "volume_db", -50.0, 5.0)
		tw.tween_callback(a.queue_free)

func on_collapse(b) -> void:
	danger(b.global_position, 1.0, 520.0 + b.height * 2.0, b.height > 40.0)
	for o in city.buildings: # the block loses its mains
		if o.alive and o.home > 0.0 and b.height > 40.0 and o.position.distance_to(b.position) < 230.0:
			o.home = 0.0
			o.set_light("lit", 0.0)
	if b.height > 18.0 and _due.size() + _sites.size() < SITES_MAX: _due.append({"at": city.rng.randf_range(12.0, 30.0), "b": b})

# ================================================================ fire engines
func _street_at(p: Vector2) -> Dictionary: # nearest grid street with room to drive: {axis, line, s}
	var q := (Plan.warp(p) - Plan.ORIGIN) / Plan.CELL
	var i := clampi(floori(q.x), 0, NX - 1)
	var j := clampi(floori(q.y), 0, NZ - 1)
	var li := clampi(roundi(q.x), 0, NX - 1)
	var lj := clampi(roundi(q.y), 0, NZ - 1)
	var ways: Array = []
	if city.plan.width_x[city.plan.at(li, j)] > 15.0: ways.append({"axis": 0, "line": li, "s": q.y * Plan.CELL, "d": absf(q.x - li)})
	if city.plan.width_z[city.plan.at(i, lj)] > 15.0: ways.append({"axis": 1, "line": lj, "s": q.x * Plan.CELL, "d": absf(q.y - lj)})
	ways.sort_custom(func(a, b): return a.d < b.d)
	return ways[0] if not ways.is_empty() else {}

func _on_street(way: Dictionary, s: float, off: float) -> Vector3:
	var across: float = way.line * Plan.CELL + off
	var p := Plan.unwarp(Plan.ORIGIN + (Vector2(across, s) if way.axis == 0 else Vector2(s, across)))
	return Vector3(p.x, city.GROUND_Y, p.y)

func _dispatch(b) -> void:
	var way := _street_at(Vector2(b.global_position.x, b.global_position.z))
	if way.is_empty(): return
	var root := Node3D.new()
	add_child(root)
	var site := {"root": root, "way": way, "cars": [], "t": 0.0, "flashes": []}
	var sign_ := 1.0 if city.rng.randf() < 0.5 else -1.0
	for k in 3:
		var car := MeshInstance3D.new()
		car.mesh = city._prop("van")
		car.material_override = _engine_mat
		car.scale = Vector3(1.15, 1.35, 1.5)
		car.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		car.visibility_range_end = 1400.0
		root.add_child(car)
		for side in 2:
			var f := MeshInstance3D.new()
			f.mesh = _flash_mesh(side == 0)
			f.position = Vector3(-0.6 + 1.2 * side, 2.4, 1.2)
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			f.visibility_range_end = 5000.0
			car.add_child(f)
			site.flashes.append(f)
		site.cars.append([car, way.s - sign_ * (DRIVE_M + k * 26.0), way.s - sign_ * (k * 13.0 - 10.0), sign_ * (3.0 + (k % 2) * 3.2) * (1.0 if way.axis == 1 else -1.0)])
	var light := OmniLight3D.new()
	light.omni_range = 46.0
	light.shadow_enabled = false
	light.position.y = 3.6
	light.distance_fade_enabled = true
	light.distance_fade_begin = 500.0
	light.distance_fade_length = 150.0
	site.cars[0][0].add_child(light)
	site.light = light
	var horn := _speaker(_hilo, Vector3.UP * 2.0, -8.0, 1500.0)
	site.cars[0][0].add_child(horn)
	horn.play()
	site.horn = horn
	_sites.append(site)

static var _flash_meshes := {}
static func _flash_mesh(blue: bool) -> QuadMesh:
	if not _flash_meshes.has(blue):
		var q := QuadMesh.new()
		q.size = Vector2(1.7, 1.7)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = preload("res://scripts/immersive/immersive_fleet.gd").glow_tex()
		m.albedo_color = Color(0.12, 0.3, 1.1) if blue else Color(1.1, 0.06, 0.04)
		m.disable_fog = true
		q.material = m
		_flash_meshes[blue] = q
	return _flash_meshes[blue]

func _tick_site(site: Dictionary, delta: float) -> bool:
	var before: float = site.t
	site.t += delta
	if site.t > SITE_S: return false
	if before < DRIVE_S + 1.0:
		var k: float = minf(site.t / DRIVE_S, 1.0)
		k = k * (1.6 - 0.6 * k * k * k) # steady, then braking
		for c in site.cars:
			var s: float = lerpf(c[1], c[2], minf(k, 1.0))
			var ahead := signf(c[2] - c[1]) * 3.0
			var at := _on_street(site.way, s, c[3])
			var car: Node3D = c[0]
			car.look_at_from_position(at, _on_street(site.way, s + ahead, c[3]), Vector3.UP, true)
			car.scale = Vector3(1.15, 1.35, 1.5)
	elif is_instance_valid(site.horn): site.horn.queue_free()
	var beat := fmod(site.t * 2.6, 1.0)
	for i in site.flashes.size(): site.flashes[i].visible = (beat < 0.5) == (i % 2 == 0)
	site.light.light_color = Color(0.3, 0.5, 1.0) if beat < 0.5 else Color(1.0, 0.15, 0.1)
	site.light.light_energy = 3.0 * absf(sin(beat * TAU))
	return true

# ================================================================ tick
func _physics_process(delta: float) -> void:
	if _tex == null or city.env.replaying(): return
	if _alarm_on and alarm < 1.0:
		alarm = minf(alarm + delta / 75.0, 1.0)
		for m in mats: m.set_shader_parameter("city_alarm", alarm)
	for d in _due.duplicate():
		d.at -= delta
		if d.at > 0.0: continue
		_due.erase(d)
		_dispatch(d.b)
	for site in _sites.duplicate():
		if _tick_site(site, delta): continue
		site.root.queue_free()
		_sites.erase(site)
	_step += delta
	if _step < 0.5: return
	for u in city.env.units(): # a mobile suit low over the streets
		if is_instance_valid(u) and u.alive and u.global_position.y < 420.0 and u.process_mode != Node.PROCESS_MODE_DISABLED and city.on_land(u.global_position):
			danger(u.global_position, 0.5 if _alarm_on else 0.2, 380.0)
	_tick_map(_step)
	_step = 0.0
	for k in mini(5, _dark.size()): # windows go out over a minute or so
		var b = _dark.pop_back()
		if not b.alive or b.home <= 0.0: continue
		b.home = 0.18
		if city.blackout < 0.5 and b.stage < 2: b.set_light("lit", b.home)
