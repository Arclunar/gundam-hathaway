extends Node3D

const OUT := "res://work/vfx/EXP01/"
const KINDS := ["air","ground","std","wreck"]
const SIZES := [26.0,26.0,50.0,80.0]
var camera := Camera3D.new()
var label := Label.new()
var effects: Node3D
var choice := 0
var legacy := false
var zoom := 1.0
var gain := 1.0
var auto := false
var elapsed := 0.0

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("243045")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9ebae2")
	env.ambient_light_energy = 0.38
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_bloom = 0.16
	env.glow_intensity = 0.78
	camera.environment = env
	camera.fov = 46
	add_child(camera)
	_box(Vector3(0,-1,0),Vector3(1600,2,1600),Color("575460"))
	for i in range(-10,11):
		_box(Vector3(i*16,0,0),Vector3(0.18,0.05,800),Color("8d929c"))
		_box(Vector3(0,0,i*16),Vector3(800,0.05,0.18),Color("8d929c"))
	for side in [-1,1]:
		for i in 8:
			var pos := Vector3(side*48,0,80-i*36)
			_box(pos+Vector3.UP*11,Vector3(5,22,6),Color("596577"))
			_box(pos+Vector3.UP*19,Vector3(5.3,1.3,6.3),Color("e59a38"))
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(label)
	label.position = Vector2(26,20)
	label.add_theme_font_size_override("font_size",21)
	label.add_theme_constant_override("outline_size",6)
	if "--verify" in OS.get_cmdline_user_args():
		label.hide()
		_verify()
	else:
		auto = true
		_play()

func _box(pos: Vector3, size: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.61
	box.material = mat
	node.mesh = box
	node.position = pos
	add_child(node)

func _play(stress := false) -> void:
	if effects:
		effects.free()
	effects = Node3D.new()
	add_child(effects)
	elapsed = 0.0
	var r: float = SIZES[choice]
	camera.position = Vector3(0,1.4,5.5*zoom)*r
	camera.look_at(Vector3.UP*r*(0.94 if choice==1 else 1.4))
	for i in (32 if stress else 1):
		var pos := Vector3.UP * r * (0.0 if choice==1 else 1.28)
		if stress:
			pos += Vector3(i%8-3.5,0,-floori(i/8.0))*r*0.9
		if legacy:
			if choice < 2:
				FX.legacy_explosion(effects,pos,r/12.0)
			else:
				FX.legacy_missile_explosion(effects,pos,KINDS[choice])
		else:
			FX.cinematic_burst(effects,pos,KINDS[choice],r,choice==1,"Explosion",gain)
	label.text = "%s    /    %s    /    %.0f m    /    %.1f ×    /    %s\n1–4  空中 · 地面 · 导弹 · 毁伤     B  新旧切换     空格  重播     T  压测     L  循环     滚轮  远近     ↑↓  亮度" % [KINDS[choice], "V2" if legacy else "EXP01", r, gain, "循环" if auto else "单次"]

func _process(delta: float) -> void:
	elapsed += delta
	if auto and (elapsed > 4.0 if legacy else effects.get_child_count()==0):
		_play()

func _unhandled_input(event: InputEvent) -> void:
	if "--verify" in OS.get_cmdline_user_args():
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom + (-0.12 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 0.12),0.32,3.0)
			_play()
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1,KEY_2,KEY_3,KEY_4: choice = event.keycode - KEY_1
			KEY_B: legacy = not legacy
			KEY_L: auto = not auto
			KEY_UP: gain = minf(3.0,gain+0.2)
			KEY_DOWN: gain = maxf(0.2,gain-0.2)
			KEY_SPACE,KEY_T: pass
			KEY_ESCAPE: get_tree().quit(); return
			_: return
		_play(event.keycode == KEY_T)

func _capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(OUT+"EXP01_"+tag+".png")
	if err != OK:
		get_tree().quit(1)

func _verify() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for i in 10:
		await get_tree().process_frame
	print("EXP01 resolution=",get_viewport().size," quality=",Settings.effects_quality)
	for k in [0,1,2,3]:
		choice = k
		_play()
		await get_tree().create_timer(0.22).timeout
		await _capture(KINDS[k]+"_peak_new")
		await get_tree().create_timer(0.32).timeout
		await _capture(KINDS[k]+"_roll_new")
		if k==1:
			await get_tree().create_timer(1.0).timeout
			await _capture("ground_smoke_new")
	legacy = true
	_play()
	await get_tree().create_timer(0.22).timeout
	await _capture("wreck_peak_old")
	legacy = false
	_play(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var admitted := effects.get_child_count()
	var lights := get_tree().get_node_count_in_group(&"exp01_lights")
	var detail := get_tree().get_node_count_in_group(&"exp01_detail")
	print("EXP01 detailed=",detail)
	var start := Time.get_ticks_usec()
	for i in 60:
		await get_tree().process_frame
	print("EXP01 32 requests, live=",admitted," lights=",lights," mean frame ms=", (Time.get_ticks_usec()-start)/60000.0)
	while elapsed < preload("res://scripts/world/exp01_burst.gd").WRECK_LIFE + 0.5:
		await get_tree().process_frame
	print("EXP01 remaining=",effects.get_child_count())
	get_tree().quit(0 if detail>0 and detail<=7 and admitted==[6,12,20][clampi(Settings.effects_quality,0,2)] and lights>0 and lights<=7 and effects.get_child_count()==0 else 1)

