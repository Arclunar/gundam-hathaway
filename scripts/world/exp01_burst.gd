extends Node3D
## One local clock drives the atlas, light, shock front and offset lobes.
const Budget = preload("res://scripts/world/transient_fx_budget.gd")
const Fire = preload("res://shaders/exp01_fire.gdshader")
const Wave = preload("res://shaders/exp01_wave.gdshader")
const Atlas = preload("res://assets/vfx/exp01/thermal.png")
const LIGHT_GROUP := &"exp01_lights"
const DETAIL_GROUP := &"exp01_detail"
static var flame_mesh: QuadMesh
static var wave_mesh: QuadMesh
var radius: float
const HIT_LIFE := 12.0
const BURST_LIFE := 24.0
const WRECK_LIFE := 32.0
var duration: float
var smoke_only := false
var reactor := false
var age := 0.0
var gain := 1.0
var ground := false
var detailed := false
var light: OmniLight3D
var wave: MeshInstance3D
var lobes: Array[MeshInstance3D] = []
var offsets: Array[Vector3] = []
var seed_angle: float
var fire_speed := 1.0

static func _mesh(shader: Shader, priority: int) -> QuadMesh:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = priority
	if shader == Fire:
		mat.set_shader_parameter("atlas", Atlas)
	var quad := QuadMesh.new()
	quad.material = mat
	return quad

func start(parent: Node, at: Vector3, kind: String, size: float, surface: bool, brightness := 1.0) -> void:
	reactor = kind == "reactor"
	radius = maxf(size, 0.1)
	ground = surface
	if kind in ["std","micro","funnel","hit"] and not ground:
		fire_speed = 1.28
	gain = brightness
	duration = WRECK_LIFE if reactor or kind == "wreck" else (HIT_LIFE if kind == "hit" else BURST_LIFE)
	top_level = true
	parent.add_child(self)
	if not Budget.track(self, duration + 0.1, true):
		return
	global_position = at
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	var distance := cam.global_position.distance_to(at) if cam else 0.0
	var quality := clampi(Settings.effects_quality,0,2)
	var near := distance < 50.0 * radius
	var priority := 1 if reactor or kind == "wreck" else 0
	detailed = near and get_tree().get_node_count_in_group(DETAIL_GROUP) < maxi(1,quality*3)+priority
	if not near:
		duration *= 0.75
	if flame_mesh == null:
		flame_mesh = _mesh(Fire, 0)
		wave_mesh = _mesh(Wave, -5)
	# Don't advance the global gameplay RNG.
	seed_angle = fmod(float(get_instance_id() % 10007)*2.39996, TAU)
	_add_lobe(Vector3.ZERO)
	if detailed:
		add_to_group(DETAIL_GROUP)
		var count := 3 if reactor or kind == "wreck" or ground else (2 if kind == "air" else 1)
		for i in count:
			var theta := seed_angle + i * TAU / count
			var offset := Vector3(cos(theta), sin(theta)*0.68, sin(theta*1.7)*0.53)
			if ground:
				offset = Vector3(float(i-1)*1.03, -0.24, cos(theta)*0.65)
			_add_lobe(offset * radius)
		if distance > radius*1.2:
			wave = _card(wave_mesh)
			wave.scale = Vector3.ONE * radius * 4.8
	if get_tree().get_node_count_in_group(LIGHT_GROUP) < 2+quality*2+priority:
		light = OmniLight3D.new()
		light.omni_range = minf(radius * 7.5, 600.0)
		light.omni_attenuation = 0.62
		light.position.y = radius * (0.65 if ground else 0.1)
		add_child(light)
		light.add_to_group(LIGHT_GROUP)
	_process(0.0)

func _card(mesh: QuadMesh) -> MeshInstance3D:
	var card := MeshInstance3D.new()
	card.mesh = mesh
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.extra_cull_margin = radius*2.0
	add_child(card)
	return card

func _add_lobe(offset: Vector3) -> void:
	var card := _card(flame_mesh)
	var mirror := -1.0 if (lobes.size()+int(seed_angle)) % 2 else 1.0
	card.set_instance_shader_parameter("style",Vector4(radius*0.18,mirror,float(ground),gain))
	lobes.append(card)
	offsets.append(offset)

func _process(delta: float) -> void:
	age += delta
	if age >= duration:
		queue_free()
		return
	if light:
		light.light_energy = gain * 32.0 * (0.35+0.65*smoothstep(0.0,0.055,age)) * pow(maxf(0.0,1.0-age),3)
		light.light_color = Color(1.0,0.85,0.56).lerp(Color(1.0,0.28,0.06),minf(age*1.8,1.0))
		if age >= 1.0:
			light.queue_free()
			light = null
	if wave:
		wave.set_instance_shader_parameter("age", minf(age/0.46,1.0))
		if age >= 0.46:
			wave.queue_free()
			wave = null
	# Keep a single existing atlas card. No particle systems, extra light or
	# refraction pass should remain resident during the long smoke phase.
	if age >= 1.65 and not smoke_only:
		smoke_only = true
		if is_in_group(DETAIL_GROUP): remove_from_group(DETAIL_GROUP)
		for child in get_children():
			if child is GPUParticles3D: child.queue_free()
	for i in lobes.size():
		var card := lobes[i]
		if not card:
			continue
		var t := age - i*0.055
		var life := duration if i == 0 else 1.4
		if reactor and i > 0: life = 12.0
		if t >= life:
			card.queue_free()
			lobes[i] = null
			continue
		card.visible = t >= 0.0
		if t < 0.0:
			continue
		var u := t/life
		var cooling := 1.0/fire_speed
		var frame := 3.0 + 10.0*minf(t*fire_speed,1.0) + 11.0*maxf(t-cooling,0.0)/(life-cooling)
		var opacity := 1.0-smoothstep(0.36,1.0,u)
		var drift := Vector3.ZERO
		if i == 0 or reactor:
			# Preserve ignition timing. Rise quickly at first, then drift and
			# disperse in a common breeze with a little local turbulence.
			var smoke := clampf((t-cooling)/(life-cooling),0.0,1.0)
			var rise := 1.0-exp(-smoke*3.2)
			var wind := Vector3(0.85+0.16*sin(seed_angle),0.0,0.27)
			drift = radius*(wind*smoke + Vector3.UP*rise*(0.94 if ground else 0.53))
			opacity = (1.0-0.24*rise)*(1.0-smoothstep(0.54,1.0,smoke))
			frame = minf(frame,24.0)
		var heat := 1.0-smoothstep(0.52,1.0,age*fire_speed)
		var angle := sin(seed_angle + i*2.4)*0.24*(1.0-u)
		card.set_instance_shader_parameter("phase",Vector4(frame,heat,opacity,angle))
		var growth := 0.22 + 0.78*(1.0-exp(-t*12.0))
		card.scale = Vector3.ONE * radius * growth * (3.25 if i==0 else 1.68) * (1.0+u*0.38)
		card.position = drift + offsets[i]*growth + Vector3.UP*radius*((0.78 if ground else 0.15)*growth+u*1.1)


		if reactor:
			# Reuse the same four cards. The cap rises while progressively
			# narrower layers trail behind it, then the column dissipates.
			var lift := 1.0-exp(-t*0.68)
			var height := 0.12 + lift*1.64
			var width := 3.25 + lift*0.85
			if i > 0:
				height *= (4-i)*0.24
				width = lerpf(1.75,1.14 if i==2 else 1.50,lift)
				opacity *= 1.0-smoothstep(5.0,11.8,t)
			card.position = Vector3.UP*radius*height + drift*0.40 + offsets[i]*(1.0-lift)*0.23
			card.scale = Vector3.ONE*radius*growth*width
			card.set_instance_shader_parameter("phase",Vector4(frame,heat,opacity,angle))
