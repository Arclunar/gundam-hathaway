extends RefCounted
## No gameplay scene or script is loaded from a file. IDs pair consecutive
## samples only; absence of an ID retires its visual immediately.
const Contact = preload("res://scripts/world/beam_contact.gd")
const Burst = preload("res://scripts/world/exp01_burst.gd")
const Beam = preload("res://scripts/simulation/xi_beam.gd")
var streaming_rifle := false
var _live := {}
var _fading := {}
# Instances do not retain their PackedScene. Hold it for the entire viewing
# session, including periods with no visible boards and F7/loop rewinds.
var _board_scenes := {}

func board_scene(kind: int, state: int) -> PackedScene:
	var path := FlightPedal.model_path_of(kind,state)
	if path.is_empty(): return null
	if not _board_scenes.has(path):
		_board_scenes[path] = load(path) as PackedScene
	return _board_scenes[path]

const Gustav = preload("res://scripts/ai/gustav_test_ai.gd")

func capture(container: Node, boards: Array, player, board_states: Dictionary) -> Dictionary:
	var out := {}
	for b in boards:
		if not is_instance_valid(b) or not is_instance_valid(b._model) or not b._model.is_inside_tree(): continue
		var own: bool = b == player.pedal_owner()
		if not own and not b._model.is_visible_in_tree(): continue
		board_states[Vector2i(b.kind,b._built_vis)] = true
		var riders := []
		for u in b.riders:
			if is_instance_valid(u): riders.append([u.pedal_slot, 8 if u.is_player else str(u.name).trim_prefix("Gustav").to_int()])
		var id: int = b._model.get_instance_id()
		var pose: Transform3D = b._model.global_transform
		# A dismounted KILCE can reuse its loaded deck in the live scene.
		# Replay instantiates the empty export, with its own ID and unit scale.
		if b.kind == FlightPedal.Kind.KILCE and b._built_vis == FlightPedal.Vis.EMPTY and is_equal_approx(b._model.scale.x, FlightPedal.loaded_scale_of(b.kind)):
			id = b.get_instance_id()
			pose.basis = pose.basis.scaled(Vector3.ONE * FlightPedal.empty_scale_of(b.kind) / FlightPedal.loaded_scale_of(b.kind))
		out[id] = ["board",pose,b.kind,b._built_vis,own,riders]
	_collect(container,out)
	return out

func _collect(parent: Node, out: Dictionary) -> void:
	for n in parent.get_children():
		if n.is_queued_for_deletion(): continue
		if not n is Node3D:
			if n.get_child_count(): _collect(n,out)
			continue
		if not n.is_visible_in_tree(): continue
		var id := n.get_instance_id()
		var xf: Transform3D = n.global_transform
		if n is MissileRibbon:
			out[id] = ["trail",xf,n._pts,n._tip,n._fade]
		elif n is Missile:
			out[id] = ["missile",xf,n.kind]
			var glow := n.find_child("MissileGlow",true,false) as Sprite3D
			if glow and glow.visible and glow.texture:
				out[glow.get_instance_id()] = ["sprite",glow.global_transform,glow.texture.resource_path,glow.pixel_size,glow.modulate,glow.billboard,glow.fixed_size]
		elif n.scene_file_path == Gustav.BAZOOKA_GLB:
			out[id] = ["gear",xf]
		elif n is Beam:
			var hit: bool = not n._impact.is_empty()
			out[id] = ["beam",xf,n.length_m,n.width_m,n.fade_s,n.age,n._pink_flash,
				n._beam.material_override == Beam._flight_pink,n._streaming, n._impact[0].global_position if hit else null,n._impact_age,n.visual_width_scale]
		elif n is Contact:
			out[id] = ["arcs",xf,n.age,n.pink]
		elif n is Burst:
			for card in n.lobes:
				if is_instance_valid(card) and card.visible:
					out[card.get_instance_id()] = ["fire",card.global_transform,card.get_instance_shader_parameter("style"),card.get_instance_shader_parameter("phase")]
					if not n.wake_sample.is_empty(): out[card.get_instance_id()].append_array(n.wake_sample)
			if is_instance_valid(n.wave):
				out[n.wave.get_instance_id()] = ["wave",n.wave.global_transform,n.wave.get_instance_shader_parameter("age")]
			if is_instance_valid(n.light): _light(n.light,out)
		elif n is OmniLight3D:
			_light(n,out)
		elif n is MeshInstance3D and n.mesh is PrimitiveMesh:
			var shape = n.mesh
			var mat = n.get_active_material(0)
			var color: Color = mat.albedo_color if mat is StandardMaterial3D else Color.WHITE
			var energy: float = mat.emission_energy_multiplier if mat is StandardMaterial3D and mat.emission_enabled else 1.0
			if shape is CylinderMesh: out[id] = ["tube",xf,color,energy,shape.top_radius,shape.bottom_radius,shape.height]
			elif shape is BoxMesh: out[id] = ["box",xf,color,energy,shape.size]
			elif shape is SphereMesh: out[id] = ["ball",xf,color,energy,shape.radius,shape.height]
		elif n is Sprite3D and n.texture != null and not n.texture.resource_path.is_empty():
			out[id] = ["sprite",xf,n.texture.resource_path,n.pixel_size,n.modulate,n.billboard,n.fixed_size]
		if not (n is Missile or n is Beam or n is Burst) and n.get_child_count(): _collect(n,out)

func _light(n: OmniLight3D,out: Dictionary) -> void:
	out[n.get_instance_id()] = ["light",n.global_transform,n.light_color,n.light_energy,n.omni_range,n.omni_attenuation]

func clear() -> void:
	for n in _live.values():
		if is_instance_valid(n): n.free()
	_live.clear()
	_fading.clear()

func present(container: Node, samples: Dictionary, exterior: bool, dt := 1.0/60.0) -> void:
	streaming_rifle = false
	for id in _live.keys():
		if samples.has(id): _fading.erase(id)
		if not is_instance_valid(_live[id]):
			_fading.erase(id)
			_live.erase(id)
		elif not samples.has(id):
			# Older movies may end an opaque smoke card abruptly at the FX limit.
			var card = _live[id]
			if card.has_meta(&"movie_smoke"):
				var phase: Vector4 = card.get_meta(&"movie_smoke")
				var elapsed := float(_fading.get(id,0.0))+dt
				if phase.z > 0.001 and elapsed < Burst.RETIRE_FADE:
					_fading[id] = elapsed
					phase.z *= 1.0-smoothstep(0.0,Burst.RETIRE_FADE,elapsed)
					card.set_instance_shader_parameter("phase",phase)
					continue
				_fading.erase(id)
			_live[id].free()
			_live.erase(id)
	for id in samples:
		var s: Array = samples[id]
		if not _live.has(id):
			var created := _create(s)
			if created == null: continue
			created.process_mode = Node.PROCESS_MODE_DISABLED
			container.add_child(created)
			if s[0] == "beam":
				var beam = created
				beam._build(Vector3.ZERO,s[9] != null)
				if s[6]: beam._beam.material_override = Beam._pink_material()
				if s[7]: beam._style_flight_beam()
			_live[id] = created
		var n = _live[id]
		n.global_transform = s[1]
		match s[0]:
			"trail":
				n._pts = s[2]
				n._tip = s[3]
				n._fade = s[4]
				n.rebuild()
			"board": n.visible = not s[4] or exterior
			"beam":
				if s[8] and s[5] < 0.08: streaming_rifle = true
				n.length_m = s[2]
				n.age = s[5]
				n._impact_age = s[10]
				n._beam.extra_cull_margin = s[2]
				n._beam.set_instance_shader_parameter("length_m",s[2])
				n._beam.set_instance_shader_parameter("flash_gain",0.0 if s[8] else 1.0)
				if s[9] != null:
					for item in n._impact: item.global_position = s[9]
				n._process(0.0)
			"arcs": n.show_at(s[2],s[3])
			"fire":
				n.set_meta(&"movie_smoke",s[3])
				n.extra_cull_margin = s[2].x * 2.0 / 0.18
				var previous: int = n.get_meta(&"movie_wake_fields",0)
				if s.size()>4 or previous>0:
					Burst.apply_wakes(n,s,4,previous)
					if previous!=s.size()-4: n.set_meta(&"movie_wake_fields",s.size()-4)
				n.set_instance_shader_parameter("style",s[2])
				n.set_instance_shader_parameter("phase",s[3])
			"wave": n.set_instance_shader_parameter("age",s[2])
			"light":
				n.light_color = s[2]
				n.light_energy = s[3]
				n.omni_range = s[4]
				n.omni_attenuation = s[5]
			"sprite":
				n.pixel_size = s[3]
				n.modulate = s[4]
			"tube","box","ball": n.material_override.albedo_color = s[2]

func _create(s: Array) -> Node3D:
	match s[0]:
		"arcs": return Contact.new()
		"trail": return MissileRibbon.new()
		"gear": return load(Gustav.BAZOOKA_GLB).instantiate() as Node3D
		"board":
			var scene := board_scene(s[2],s[3])
			if not scene: return null
			var board := scene.instantiate() as Node3D
			for rider in s[5]:
				var group := board.get_node_or_null("ParentNode_004" if rider[0] == 1 else "ParentNode_005")
				if group == null or group.get_child_count() != 215: continue
				const Mounted = preload("res://scripts/testbed/gustav_mounted_pose.gd")
				if rider[1] % 2 == 0: Mounted._kneel(group,rider[1],rider[1] % 4 == 0)
				else: Mounted._pose(group,rider[1])
			return board
		"missile":
			var scene := Missile._model(str(Missile.KIND_MODEL.get(s[2],"std_missile")) + ".glb")
			if not scene: return null
			var body := Node3D.new()
			body.add_child(scene.instantiate())
			return body
		"beam":
			var beam := Beam.new()
			beam.length_m = s[2]
			beam.width_m = s[3]
			beam.visual_width_scale = s[11] if s.size() > 11 else Projectile.RIFLE_VISUAL_WIDTH
			beam.fade_s = s[4]
			beam._pink_flash = s[6]
			return beam
		"light": return Settings.effect_light()
		"sprite":
			var path: String = s[2]
			if not path.begins_with("res://assets/") or not path.ends_with(".png") or ".." in path: return null
			var sprite := Sprite3D.new()
			sprite.texture = load(path) as Texture2D
			if path == "res://assets/vfx/missile/std_flame.png": FX.style_standard_exhaust(sprite)
			sprite.billboard = s[5]
			sprite.fixed_size = s[6]
			sprite.shaded = false
			return sprite
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	match s[0]:
		"fire","wave":
			mi.mesh = Burst._mesh(Burst.Fire,0) if s[0] == "fire" else Burst._mesh(Burst.Wave,-5)
			return mi
		"tube":
			var tube := CylinderMesh.new()
			tube.top_radius = s[4]
			tube.bottom_radius = s[5]
			tube.height = s[6]
			mi.mesh = tube
		"box":
			var box := BoxMesh.new()
			box.size = s[4]
			mi.mesh = box
		"ball":
			var ball := SphereMesh.new()
			ball.radius = s[4]
			ball.height = s[5]
			mi.mesh = ball
		_:
			mi.free()
			return null
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = s[2]
	mat.emission_energy_multiplier = s[3]
	mi.material_override = mat
	return mi
