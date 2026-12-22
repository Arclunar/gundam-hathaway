extends Node3D
## 12-21 user: realistic storm for the immersive battlefield - rain, rain shafts, sea splashes (no rain sound: 12-22 user),
## lightning (stepped channel with branches, return strokes, intra-cloud sheet flashes), thunder by distance,
## clouds / sky / sea / cockpit lit by each flash, fog thickening with the storm.
## Cost: rain drawn by 2 particle systems (stopped when dry) with a velocity-stretch shader; one shared curtain
## material; lightning mesh + light pooled (one strike at a time).
const RAIN_SHADER := preload("res://shaders/immersive_rain.gdshader")
const CURTAIN_SHADER := preload("res://shaders/immersive_rain_curtain.gdshader")
const BOLT_SHADER := preload("res://shaders/immersive_lightning.gdshader")

var env # immersive_env.gd
var rng := RandomNumberGenerator.new()
var flash := 0.0 # 0..1+, what lightning is lighting right now (sky shader, rain, curtains, cockpit)

var _near: GPUParticles3D
var _far: GPUParticles3D
var _splash: GPUParticles3D
var _rain_mats: Array[ShaderMaterial] = []
var _splash_mat: ShaderMaterial
var _curtain_mat: ShaderMaterial
var _curtains: Array[MeshInstance3D] = []
var _wind := Vector3(5.0, 0.0, 2.0)
var _gust_t := 0.0
var _cam_prev := Vector3.ZERO
var _cam_vel := Vector3.ZERO

# lightning
var _sky: DirectionalLight3D
var _bolt: MeshInstance3D
var _bolt_mat: ShaderMaterial
var _bolt_light: OmniLight3D
var _strokes: Array = [] # [time, intensity] schedule of the running strike
var _stroke_t := 0.0
var _strike_gain := 0.0
var _next := 8.0
const THUNDER_NEAR := preload("res://assets/audio/sfx/thunder_near.wav") # recordings, see thunder_SOURCE.md
const THUNDER_ROLL := preload("res://assets/audio/sfx/thunder_roll.wav")
const THUNDER_FAR := preload("res://assets/audio/sfx/thunder_far.wav")
var _cloud_mats: Array = []
var _cloud_tints: Array = []
var _fog_base := -1.0

func _ready() -> void:
	name = "ImmersiveWeather"
	rng.seed = env.story.seed_ + 31
	_wind = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(4.0, 9.0)
	_near = _rain_system(2200, 0.9, Vector3(70, 45, 70), 0.026, 4.5, 0.42, 90.0)
	_far = _rain_system(2600, 1.6, Vector3(230, 90, 230), 0.05, 12.0, 0.22, 320.0)
	_build_splashes()
	_build_curtains()
	_build_lightning()
	_cloud_mats = env.tb.world.get("_cloud_mats") if env.tb.world.get("_cloud_mats") != null else []
	for m in _cloud_mats: _cloud_tints.append(m.get_shader_parameter("tint"))
	var we: Environment = env.tb.world.get("_env")
	if we != null: _fog_base = we.fog_density
	tree_exiting.connect(_restore)

func _restore() -> void:
	for i in _cloud_mats.size():
		if _cloud_tints[i] != null: _cloud_mats[i].set_shader_parameter("tint", _cloud_tints[i])
	var we: Environment = env.tb.world.get("_env")
	if we != null and _fog_base >= 0.0: we.fog_density = _fog_base

# ================================================================ rain
func _rain_system(amount: int, life: float, box: Vector3, width: float, max_len: float, opacity: float, fade: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.top_level = true
	p.emitting = false
	p.fixed_fps = 30 # particle sim at 30 Hz: drops move linearly, nobody can tell
	p.interpolate = true
	p.visibility_aabb = AABB(-box * 2.0 - Vector3(0, 300, 0), box * 4.0 + Vector3(0, 600, 0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.gravity = Vector3.ZERO
	pm.spread = 2.0
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var m := ShaderMaterial.new()
	m.shader = RAIN_SHADER
	m.set_shader_parameter("width", width)
	m.set_shader_parameter("max_len", max_len)
	m.set_shader_parameter("opacity", opacity)
	m.set_shader_parameter("far_fade", fade)
	quad.material = m
	p.draw_pass_1 = quad
	_rain_mats.append(m)
	add_child(p)
	return p

func _build_splashes() -> void:
	_splash = GPUParticles3D.new()
	_splash.amount = 500
	_splash.lifetime = 0.35
	_splash.local_coords = false
	_splash.top_level = true
	_splash.emitting = false
	_splash.fixed_fps = 30
	_splash.visibility_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 30, 400))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(160, 0.2, 160)
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.0
	pm.gravity = Vector3(0, -18, 0)
	pm.scale_min = 0.25
	pm.scale_max = 0.6
	var g := Gradient.new()
	g.set_color(0, Color(0.8, 0.85, 0.9, 0.5))
	g.set_color(1, Color(0.8, 0.85, 0.9, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	_splash.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.6, 0.6)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = preload("res://scripts/immersive/immersive_fleet.gd").glow_tex()
	quad.material = m
	_splash.draw_pass_1 = quad
	add_child(_splash)

## Rain shafts under storm cells, 4-14 km out around the battle area.
func _build_curtains() -> void:
	_curtain_mat = ShaderMaterial.new()
	_curtain_mat.shader = CURTAIN_SHADER
	for i in 9:
		var mesh := CylinderMesh.new()
		var r := rng.randf_range(900.0, 2400.0)
		mesh.top_radius = r
		mesh.bottom_radius = r * rng.randf_range(1.05, 1.35) # spreads out toward the sea
		mesh.height = 1.0
		mesh.radial_segments = 20
		mesh.rings = 1
		mesh.cap_top = false
		mesh.cap_bottom = false
		var inst := MeshInstance3D.new()
		inst.mesh = mesh
		inst.material_override = _curtain_mat
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(4000.0, 14000.0)
		var base_h := rng.randf_range(1500.0, 2100.0) # cloud base
		inst.position = Vector3(cos(ang) * dist, base_h * 0.5, sin(ang) * dist)
		inst.scale = Vector3(1.0, base_h, 1.0)
		inst.rotation.y = rng.randf() * TAU
		inst.visible = false
		add_child(inst)
		_curtains.append(inst)

# ================================================================ lightning
func _build_lightning() -> void:
	_sky = DirectionalLight3D.new()
	_sky.name = "LightningSky"
	_sky.light_color = Color(0.72, 0.8, 1.0)
	_sky.light_energy = 0.0
	_sky.shadow_enabled = false
	_sky.rotation = Vector3(deg_to_rad(-65.0), 0.4, 0.0)
	add_child(_sky)
	_bolt = MeshInstance3D.new()
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt_mat = ShaderMaterial.new()
	_bolt_mat.shader = BOLT_SHADER
	_bolt.material_override = _bolt_mat
	_bolt.visible = false
	add_child(_bolt)
	_bolt_light = OmniLight3D.new()
	_bolt_light.light_color = Color(0.72, 0.8, 1.0)
	_bolt_light.shadow_enabled = false
	_bolt_light.light_energy = 0.0
	add_child(_bolt_light)

## One strike: cloud-to-sea (with a visible channel) or an intra-cloud sheet flash.
func _strike(cam: Camera3D) -> void:
	var cp := cam.global_position
	var ang := rng.randf() * TAU
	var dist := rng.randf_range(900.0, 11000.0)
	var top := Vector3(cp.x + cos(ang) * dist, rng.randf_range(1900.0, 2800.0), cp.z + sin(ang) * dist)
	var ground := rng.randf() < 0.5
	if ground:
		var bottom := Vector3(top.x + rng.randf_range(-700, 700), 0.0, top.z + rng.randf_range(-700, 700))
		_bolt.mesh = _channel_mesh(top, bottom, cp)
		_bolt_light.global_position = top.lerp(bottom, 0.35)
		_bolt_light.omni_range = 5000.0
	else:
		_bolt.mesh = null
		_bolt_light.global_position = top + Vector3.UP * 200.0
		_bolt_light.omni_range = 3800.0
	_bolt.visible = ground
	# return stroke, then 1-3 subsequent strokes in the same channel, each dimmer; total ~0.3-0.8 s
	_strokes.clear()
	var t := 0.0
	var k := 1.0
	for i in rng.randi_range(2, 4):
		_strokes.append([t, k])
		t += rng.randf_range(0.05, 0.16)
		k *= rng.randf_range(0.55, 0.85)
	_stroke_t = 0.0
	var near := 1.0 - clampf(dist / 11000.0, 0.0, 1.0)
	var on_screen := cam.is_position_in_frustum(top.lerp(_bolt_light.global_position, 0.5))
	_strike_gain = (0.35 + 0.65 * near) * (1.0 if ground else 0.6) * (1.0 if on_screen else 0.6)
	if dist < 7000.0 and ground: env._reveal_all = 0.45 # the whole sky lights up: every silhouette shows
	_thunder_after(dist, near)

func _thunder_after(dist: float, near: float) -> void:
	get_tree().create_timer(minf(dist / 340.0, 10.0), false).timeout.connect(func():
		var p := AudioStreamPlayer.new()
		p.stream = THUNDER_NEAR if dist < 3500.0 else (THUNDER_ROLL if dist < 7000.0 or rng.randf() < 0.5 else THUNDER_FAR)
		p.bus = Settings.BUS_SFX
		# Natural speed: distance picks the recording and makes it quieter.
		p.pitch_scale = rng.randf_range(0.96, 1.04)
		p.volume_db = lerpf(-24.0, -5.0, near)
		add_child(p)
		p.play()
		p.finished.connect(p.queue_free))

## Stepped leader path by midpoint displacement, tapered, with branches. Camera-facing ribbons, core + glow.
func _channel_mesh(a: Vector3, b: Vector3, eye: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var main := _displace([a, b], 6, (a - b).length() * 0.16)
	_ribbons(st, main, 9.0, 1.0, eye)
	for i in rng.randi_range(3, 7):
		var at := rng.randi_range(4, main.size() - 12)
		var start: Vector3 = main[at]
		var reach := (a - b).length() * rng.randf_range(0.12, 0.35)
		var dir := (Vector3(rng.randf_range(-1, 1), rng.randf_range(-1.4, -0.3), rng.randf_range(-1, 1))).normalized()
		var branch := _displace([start, start + dir * reach], 4, reach * 0.22)
		_ribbons(st, branch, 4.5, 0.55, eye)
		if rng.randf() < 0.4: # a twig off the branch
			var s2: Vector3 = branch[branch.size() / 2]
			_ribbons(st, _displace([s2, s2 + (dir + Vector3(rng.randf_range(-1, 1), -0.5, rng.randf_range(-1, 1))).normalized() * reach * 0.4], 3, reach * 0.1), 2.5, 0.35, eye)
	return st.commit()

func _displace(pts: Array, levels: int, amp: float) -> Array:
	for l in levels:
		var out := [pts[0]]
		for i in pts.size() - 1:
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var mid := (p0 + p1) * 0.5 + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.35, 0.35), rng.randf_range(-1, 1)) * amp
			out.append(mid)
			out.append(p1)
		pts = out
		amp *= 0.52
	return pts

func _ribbons(st: SurfaceTool, pts: Array, width: float, weight: float, eye: Vector3) -> void:
	for layer in [0.0, 1.0]: # 0 = glow (wide), 1 = core
		var w := width * (7.0 if layer < 0.5 else 1.0)
		for i in pts.size() - 1:
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var taper0 := lerpf(1.0, 0.35, float(i) / pts.size())
			var taper1 := lerpf(1.0, 0.35, float(i + 1) / pts.size())
			var side := (p1 - p0).cross(eye - p0).normalized()
			var c := Color(layer, weight, 0, 1)
			var s0 := side * w * taper0
			var s1 := side * w * taper1
			for v in [[p0 - s0, 0.0], [p0 + s0, 1.0], [p1 + s1, 1.0], [p0 - s0, 0.0], [p1 + s1, 1.0], [p1 - s1, 0.0]]:
				st.set_color(c)
				st.set_uv(Vector2(v[1], 0.0))
				st.add_vertex(v[0])

# ================================================================ tick
func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var cp := cam.global_position
	if delta > 0.0: _cam_vel = _cam_vel.lerp((cp - _cam_prev) / delta, minf(1.0, delta * 10.0)) if _cam_prev != Vector3.ZERO else Vector3.ZERO
	if _cam_vel.length() > 3000.0: _cam_vel = Vector3.ZERO # teleport / reset
	_cam_prev = cp
	var storm: float = env.storm
	# wind gusts
	_gust_t += delta
	var gust := 1.0 + 0.5 * sin(_gust_t * 0.7) * sin(_gust_t * 0.23 + 1.0)
	var wind := _wind * (0.4 + 1.2 * storm) * gust
	var drop := wind + Vector3.DOWN * 11.0
	# rain amount: none above the cloud base, none in calm
	var below := 1.0 - smoothstep(2000.0, 2800.0, cp.y)
	var rain := smoothstep(0.4, 0.85, storm) * below
	for p in [_near, _far]:
		p.emitting = rain > 0.01
		p.amount_ratio = rain
		var pm: ParticleProcessMaterial = p.process_material
		pm.direction = drop.normalized()
		pm.initial_velocity_min = drop.length()
		pm.initial_velocity_max = drop.length() * 1.1
		# emit ahead of the camera: drops are where it is going to be
		p.global_position = cp + _cam_vel * p.lifetime * 0.5 + Vector3.UP * 15.0
	for m in _rain_mats:
		m.set_shader_parameter("drop_vel", drop)
		m.set_shader_parameter("cam_vel", _cam_vel)
		m.set_shader_parameter("flash", flash)
	_splash.emitting = rain > 0.05 and cp.y < 180.0
	_splash.amount_ratio = rain
	_splash.global_position = Vector3(cp.x, 0.05, cp.z) + Vector3(_cam_vel.x, 0, _cam_vel.z) * 0.3
	var curtain := smoothstep(0.35, 0.8, storm)
	for c in _curtains: c.visible = curtain > 0.01
	_curtain_mat.set_shader_parameter("strength", curtain)
	_curtain_mat.set_shader_parameter("flash", flash)
	_curtain_mat.set_shader_parameter("clock", _gust_t)
	_curtain_mat.set_shader_parameter("wind", Vector2(wind.x, wind.z) * 0.02)
	# fog thickens with the storm
	var we: Environment = env.tb.world.get("_env")
	if we != null and _fog_base >= 0.0: we.fog_density = _fog_base * (1.0 + 1.8 * smoothstep(0.3, 1.0, storm))
	_tick_lightning(cam, storm, delta)

func _tick_lightning(cam: Camera3D, storm: float, delta: float) -> void:
	_next -= delta
	if _next <= 0.0:
		_next = lerpf(40.0, 3.0, smoothstep(0.3, 1.0, storm)) * rng.randf_range(0.5, 1.5)
		if storm > 0.3 and cam.global_position.y < 9000.0: _strike(cam)
	var level := 0.0
	if not _strokes.is_empty():
		_stroke_t += delta
		for s in _strokes: # each stroke: 50 ms at full, 120 ms decay
			var dt: float = _stroke_t - float(s[0])
			if dt >= 0.0: level = maxf(level, float(s[1]) * (1.0 if dt < 0.05 else exp(-(dt - 0.05) * 18.0)))
		var last: Array = _strokes[_strokes.size() - 1]
		if _stroke_t > float(last[0]) + 0.5:
			_strokes.clear()
			_bolt.visible = false
	flash = level * _strike_gain
	_bolt_mat.set_shader_parameter("intensity", level)
	_bolt_light.light_energy = level * 9.0
	_sky.light_energy = flash * 1.8
	if flash > 0.02: env.overlay.flash(flash * 0.75)
	for i in _cloud_mats.size(): # the cloud deck lights up from inside
		var base = _cloud_tints[i]
		if base is Color: _cloud_mats[i].set_shader_parameter("tint", Color(base.r * (1.0 + flash * 5.0), base.g * (1.0 + flash * 5.5), base.b * (1.0 + flash * 6.0), base.a))
