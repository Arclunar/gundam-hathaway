extends Node3D
## 12-22 user: coastal city for the immersive story mode (launch_immersive/immersive_city.cmd). Built on the Pacific
## map south of the spawn: land behind a curved shore, five districts on an irregular street plan
## (immersive_city_plan.gd), up to 900 buildings from the CC0 models in
## assets/models/coastal_city/ (see SOURCE.md). Every building can be destroyed: per-weapon hit feedback, staged
## fires, then a collapse (sinks into its own dust cloud, debris, rumble, the dust blocks sight) and a smoking
## ruin; tall ones damage their neighbours. The player can land and stand on the ground or on a roof - a roof
## gives way under the suit and it rides the collapse down.
## Cost: full model within NEAR_M, a 20-100 triangle stand-in (tools/bake_city_far.gd) beyond; one ground quad;
## street props in chunked MultiMeshes with a visibility range; fires / lights capped.
const FX := preload("res://scripts/world/fx.gd")
const SmokeScreen := preload("res://scripts/combat/smoke_screen.gd")
const Response := preload("res://scripts/immersive/immersive_city_response.gd")
const Plan := preload("res://scripts/immersive/immersive_city_plan.gd")
const Roofs := preload("res://scripts/immersive/immersive_city_roofs.gd")
const DIR := "res://assets/models/coastal_city/"
const CELL := 240.0 # street grid pitch (= ground shader `block`)
const SHORE_Z := -1500.0
const LAND := Rect2(-4800.0, -8400.0, 9600.0, 6900.0) # x, z, w, d  (z from -8400 to -1500)
const GROUND_Y := 5.0 # quay height; the ocean shader cuts the sea out under the land (land_rect)
const LAMP_STEP := 60.0 # street lamps (= ground shader `lamp_step`)
const MAX_BUILDINGS := 1250
const MAX_FIRES := 26
const VIS_END := 9500.0
const ROOF_M := 650.0 # rooftop equipment (immersive_city_roofs.gd): one draw per building, so a shorter reach
## 12-24 CITY-001 A1: wall albedo = texture x concrete detail (MUL, mean below) x WALL_GAIN. 1.7 washed the walls
## out to chalk under the moon; the far stand-ins (texture average only) get the same factor so the 900 m switch holds.
const WALL_GAIN := 1.0
const DETAIL_MEAN := Color(0.637, 0.502, 0.362) # linear mean of concrete_wall_003_diff_2k
const NEAR_M := 900.0 # full model (~20k triangles, the downloads have almost no LODs) inside, baked box stand-in beyond

## name -> [footprint width lo, hi] in metres (height follows the model's own proportions)
const MODELS := {
	"glass_skyscraper_tower": [55.0, 75.0], "modern_office_skyscraper": [60.0, 80.0], "glass_office_building": [70.0, 100.0],
	"mid_rise_office_building": [60.0, 90.0], "modern_apartment_building": [45.0, 70.0], "hong_kong_apartment_tower": [40.0, 60.0],
	"apartment_tower_block": [45.0, 65.0], "small_apartment_building": [35.0, 55.0], "stucco_apartment_building": [40.0, 60.0],
	"hotel_building": [60.0, 85.0], "luxury_beach_resort_hotel": [110.0, 150.0], "modern_shopping_mall": [130.0, 170.0],
	"hospital_building": [110.0, 140.0], "television_tower": [60.0, 60.0], "lifeguard_tower": [9.0, 11.0],
	"container_port_terminal": [180.0, 200.0]}
## Districts: name, centre, radius, model pool, density, story tag
const DISTRICTS := [
	{"name": "港区", "id": "port", "c": Vector2(3500, -2500), "r": 1300.0, "pool": ["container_port_terminal", "mid_rise_office_building", "glass_office_building"], "density": 0.35},
	{"name": "海滨大道", "id": "beach", "c": Vector2(-2900, -2100), "r": 1500.0, "pool": ["luxury_beach_resort_hotel", "hotel_building", "modern_apartment_building", "stucco_apartment_building"], "density": 0.55},
	{"name": "中央商务区", "id": "cbd", "c": Vector2(400, -4300), "r": 1500.0, "pool": ["glass_skyscraper_tower", "modern_office_skyscraper", "glass_skyscraper_tower", "modern_office_skyscraper", "glass_office_building", "mid_rise_office_building", "modern_shopping_mall", "hotel_building"], "density": 0.8},
	{"name": "旧城住宅区", "id": "residential", "c": Vector2(-2600, -6000), "r": 2000.0, "pool": ["hong_kong_apartment_tower", "apartment_tower_block", "small_apartment_building", "stucco_apartment_building", "modern_apartment_building"], "density": 0.6},
	{"name": "电视塔山", "id": "hill", "c": Vector2(3000, -6600), "r": 1300.0, "pool": ["hospital_building", "small_apartment_building", "modern_apartment_building"], "density": 0.4}]

var env # immersive_env.gd
var rng := RandomNumberGenerator.new()
var buildings: Array = [] # Building
var destroyed := 0
var blackout := 0.0
var _models := {} # name -> {mesh, xf (Transform3D of the mesh in its scene), aabb}
var _ruin: Dictionary
var _windows: ShaderMaterial
var _far_mat: ShaderMaterial
var plan := Plan.new()
var roofs: Roofs
var _ground_mat: ShaderMaterial
var _collapsing: Array = [] # Building
var response: Node3D # immersive_city_response.gd
var _fires := 0
var _debris_mesh: BoxMesh
var _concrete: StandardMaterial3D

# landing
var landed := false
var stand_on: Node3D
var _land_cd := 0.0
var _foot := 15.0

## A building: the weapons' hitscan / projectiles / missiles only need take_damage on the collider.
class Building extends StaticBody3D:
	signal hurt(amount: float, source: Node3D, kind: int)
	var team := -1
	var hp := 1000.0
	var max_hp := 1000.0
	var alive := true
	var invincible := false
	var civilian := true
	var height := 50.0
	var width := 50.0
	var depth := 50.0
	var district := -1
	var model := ""
	var mesh: MeshInstance3D
	var far: MeshInstance3D # distant stand-in
	var roof: MeshInstance3D # rooftop equipment, may be null
	var roof_on: Material
	var roof_off: Material
	var beacon: Node3D
	var shape: CollisionShape3D
	var fires := 0
	var stage := 0
	var collapse_t := -1.0
	var collapse_len := 6.0
	var tilt := Vector3.ZERO
	var crush_left := -1.0
	var home := 1.0 # lights with the mains on (immersive_city_response.gd)
	func take_damage(amount: float, source: Node3D = null, kind: int = 0) -> void:
		if not alive: return
		hp -= amount
		hurt.emit(amount, source, kind)
	func set_light(param: StringName, value: float) -> void:
		mesh.set_instance_shader_parameter(param, value)
		if far != null: far.set_instance_shader_parameter(param, value)
		if roof != null and param == &"lit": roof.material_override = roof_on if value >= 0.5 else roof_off
	func is_hostile_to(_other: Node) -> bool: return true
	func is_alive() -> bool: return alive
	func destroy(source: Node3D = null, _why := "") -> void: take_damage(hp + 1.0, source, Damage.Type.RAM)

func _ready() -> void:
	name = "CoastalCity"
	process_physics_priority = 10 # after the player moved: the landing snap corrects this frame
	rng.seed = env.story.seed_ + 77
	_load_models()
	roofs = Roofs.new()
	_concrete = StandardMaterial3D.new()
	_concrete.albedo_color = Color(0.32, 0.31, 0.29)
	_concrete.roughness = 0.95
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3.ONE
	_debris_mesh.material = _concrete
	_windows = ShaderMaterial.new()
	_windows.shader = preload("res://shaders/immersive_city_windows.gdshader")
	_windows.set_shader_parameter("ground_y", GROUND_Y)
	_far_mat = ShaderMaterial.new()
	_far_mat.shader = preload("res://shaders/immersive_city_far.gdshader")
	_far_mat.set_shader_parameter("ground_y", GROUND_Y)
	_far_mat.set_shader_parameter("wall_gain", DETAIL_MEAN * WALL_GAIN)
	_build_ground()
	_build_hills()
	_build_buildings()
	_build_port()
	var t0 := Time.get_ticks_msec()
	_build_street_props()
	print("[city] street props %d ms" % (Time.get_ticks_msec() - t0))
	_build_glow()
	_build_haze()
	response = Response.new()
	response.city = self
	add_child(response)
	response.setup(_power_mats + [_ground_mat] + _traffic.map(func(t): return t.material_override))
	var p: Node3D = env.tb.player
	if is_instance_valid(p):
		var b: AABB = p.get("model_bounds")
		_foot = -b.position.y if b.position.y < 0.0 else b.size.y * 0.5
	print("[city] %d buildings, %d districts, roofs %d ms" % [buildings.size(), DISTRICTS.size(), roofs.build_usec / 1000])

func _load_models() -> void:
	for n in MODELS.keys() + ["ruined_skyscraper"]:
		var scene = load(DIR + n + ".glb")
		if not scene is PackedScene: continue
		var root: Node3D = scene.instantiate()
		var mi := _first_mesh(root)
		if mi != null:
			var xf := _rel(root, mi)
			_models[n] = {"mat": _detailed(mi.mesh.surface_get_material(0)), "mesh": mi.mesh, "xf": xf, "aabb": xf * mi.mesh.get_aabb(), "far": load(DIR + "far/" + n + ".res")}
		root.free()
	if _models.has("ruined_skyscraper"): _ruin = _models["ruined_skyscraper"]

## The downloaded textures are ~10 cm per texel at building size: a tiling concrete detail in world space keeps
## the walls sharp when the camera is close.
func _detailed(base: Material) -> Material:
	if not base is BaseMaterial3D: return base
	var m: BaseMaterial3D = base.duplicate()
	m.detail_enabled = true
	m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	m.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	m.detail_albedo = preload("res://assets/materials/adelaide_pbr/concrete_wall_003_diff_2k.png")
	m.detail_normal = preload("res://assets/materials/adelaide_pbr/concrete_wall_003_nor_gl_2k.png")
	m.uv2_triplanar = true
	m.uv2_world_triplanar = true
	m.uv2_scale = Vector3.ONE * 0.22
	m.albedo_color = Color.WHITE * WALL_GAIN
	return m

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null: return n
	for c in n.get_children():
		var m := _first_mesh(c)
		if m != null: return m
	return null

func _rel(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D: xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

# ================================================================ build
func _build_ground() -> void:
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = preload("res://shaders/immersive_city_ground.gdshader")
	plan.build(rng, DISTRICTS)
	_ground_mat.set_shader_parameter("plan", plan.plan_tex)
	_ground_mat.set_shader_parameter("plan_origin", Plan.ORIGIN)
	_ground_mat.set_shader_parameter("shore_tex", plan.shore_tex)
	var pbr := {"asphalt_d": "asphalt_floor_diff", "asphalt_n": "asphalt_floor_nor_gl", "pave_d": "concrete_floor_01_diff", "pave_n": "concrete_floor_01_nor_gl", "grass_d": "leafy_grass_diff"}
	for k in pbr: _ground_mat.set_shader_parameter(k, load("res://assets/materials/adelaide_pbr/%s_2k.png" % pbr[k]))
	var tod = env.tb.world.time_of_day
	_ground_mat.set_shader_parameter("night", 1.0 if tod != null and tod.preset == TimeOfDay.Preset.NIGHT else 0.0)
	var plane := PlaneMesh.new()
	plane.size = LAND.size + Vector2(0, CAPE) # the shader cuts it at the shore
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = _ground_mat
	mi.position = Vector3(LAND.get_center().x, GROUND_Y, LAND.get_center().y + CAPE * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_build_shore()
	# no sea inside the land: the swell (several metres) used to wash over the streets
	var ocean_mat = env.tb.world.get("_ocean_mat")
	if ocean_mat is ShaderMaterial:
		ocean_mat.set_shader_parameter("shore_tex", plan.shore_tex)
		ocean_mat.set_shader_parameter("land_rect", Vector4(LAND.position.x - 1100.0, LAND.position.y - 9000.0, LAND.end.x + 1100.0, SHORE_Z + CAPE))
	var body := StaticBody3D.new()
	body.name = "CityGround"
	add_child(body)
	var inner := LAND.size.y - BAY
	_ground_box(body, Rect2(LAND.position, Vector2(LAND.size.x, inner)))
	var step := 120.0
	for i in int(LAND.size.x / step): # the curved strip in columns
		var x := LAND.position.x + i * step
		_ground_box(body, Rect2(x, SHORE_Z - BAY, step, Plan.shore(x + step * 0.5) - SHORE_Z + BAY))

const CAPE := 420.0 # how far the shore reaches out / cuts in from SHORE_Z at most
const BAY := 540.0
func _ground_box(body: StaticBody3D, r: Rect2) -> void:
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(r.size.x, 40.0, r.size.y)
	col.shape = bs
	col.position = Vector3(r.get_center().x, GROUND_Y - 20.0, r.get_center().y)
	body.add_child(col)

## The edge of the land: sand sloping into the water along the beach, a stone sea wall elsewhere.
func _build_shore() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := int(LAND.size.x / 30.0)
	for i in n + 1:
		var x := LAND.position.x + i * 30.0
		var z := Plan.shore(x)
		var sandy := 1.0 - smoothstep(-900.0, -500.0, x)
		var c := Color(0.17, 0.165, 0.155).lerp(Color(0.15, 0.13, 0.10), sandy)
		st.set_color(c)
		st.add_vertex(Vector3(x, GROUND_Y, z))
		st.set_color(c * 0.6)
		st.add_vertex(Vector3(x, -9.0, z + lerpf(3.0, 95.0, sandy)))
	for i in n:
		var a := i * 2
		for k in [a, a + 2, a + 1, a + 2, a + 3, a + 1]: st.add_index(k)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.8
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## The coast beyond the city: hills inland and headlands on both sides (one mesh, solid), a few village lights.
func _hill_y(x: float, z: float, noise: FastNoiseLite) -> float:
	var dx := maxf(absf(x) - LAND.end.x, 0.0)
	var dz := maxf(LAND.position.y - z, 0.0)
	if dx <= 0.0 and dz <= 0.0:
		return GROUND_Y - (0.4 if absf(x) >= LAND.end.x or z <= LAND.position.y else 12.0) # under the streets
	var dist := Vector2(dx, dz).length()
	var n := noise.get_noise_2d(x, z) * 0.5 + 0.5
	var ridge := 1.0 - absf(noise.get_noise_2d(x * 1.7 + 900.0, z * 1.7))
	var y := GROUND_Y - 0.4 + 9.0 * smoothstep(0.0, 1100.0, dist) + (n * 0.55 + ridge * ridge * 0.45) * 400.0 * smoothstep(500.0, 4500.0, dist)
	var coast := SHORE_Z - (noise.get_noise_2d(x * 1.3, 5000.0) * 0.5 + 0.5) * 1600.0 * smoothstep(1300.0, 3000.0, dx)
	var land := smoothstep(-120.0, 420.0, coast - z) * (1.0 - smoothstep(10800.0, 12700.0, absf(x))) * (1.0 - smoothstep(15000.0, 16600.0, -z))
	return lerpf(-25.0, y, land)

func _build_hills() -> void:
	for n in env.tb.world.find_children("SeaStack310*", "", true, false): n.queue_free() # the sea map's rocks here now stand on the hills
	var noise := FastNoiseLite.new()
	noise.seed = 1105
	noise.frequency = 0.00042
	noise.fractal_octaves = 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 108
	var nz := 66
	var lights: Array[Vector3] = []
	for j in nz + 1:
		for i in nx + 1:
			var x := -12960.0 + i * CELL
			var z := -16800.0 + j * CELL
			var y := _hill_y(x, z, noise)
			var rock := smoothstep(140.0, 330.0, y)
			st.set_color(Color(0.03, 0.045, 0.025).lerp(Color(0.09, 0.085, 0.08), rock) if y > 14.0 else Color(0.03, 0.045, 0.025).lerp(Color(0.12, 0.11, 0.08), smoothstep(4.0, -2.0, y)))
			st.add_vertex(Vector3(x, y, z))
			if y > 12.0 and y < 170.0 and rng.randf() < 0.22: # villages keep to the low slopes
				for k in rng.randi_range(2, 7):
					var v := Vector3(x + rng.randf_range(-90, 90), 0.0, z + rng.randf_range(-90, 90))
					v.y = _hill_y(v.x, v.z, noise) + 5.0
					lights.append(v)
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			for k in [a, a + 1, a + nx + 1, a + 1, a + nx + 2, a + nx + 1]: st.add_index(k)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "CityHills"
	var col := CollisionShape3D.new()
	col.shape = mi.mesh.create_trimesh_shape()
	body.add_child(col)
	add_child(body)
	var lamp := QuadMesh.new()
	lamp.size = Vector2(5, 5)
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	lm.albedo_color = Color(1.5, 0.95, 0.5)
	lamp.material = lm
	var xfs: Array[Transform3D] = []
	for v in lights: xfs.append(Transform3D(Basis.IDENTITY, v))
	_multi(lamp, xfs, 0.0)

func _multi(mesh: Mesh, xfs: Array[Transform3D], range_end: float, range_begin := 0.0, mat: Material = null) -> void:
	if xfs.is_empty(): return
	var centre := Vector3.ZERO # visibility range is measured from the node: put it in the middle of its instances
	for t in xfs: centre += t.origin / xfs.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size(): mm.set_instance_transform(i, Transform3D(xfs[i].basis, xfs[i].origin - centre))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = centre
	mmi.visibility_range_end = range_end
	mmi.visibility_range_begin = range_begin
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _prop(n: String) -> Mesh: return load(DIR + "props/" + n + ".res")

func _props_mat(shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	_power_mats.append(m)
	return m

## Street furniture along every road in chunks that only draw near the camera (meshes: tools/bake_city_props.gd),
## parked cars, and the moving traffic (one MultiMesh per body, placed by the shader).
const CHUNK := 320.0
var _power_mats: Array[ShaderMaterial] = []
var _traffic: Array[MultiMeshInstance3D] = []
func _build_street_props() -> void:
	var hard := _props_mat(preload("res://shaders/immersive_city_props.gdshader"))
	var leafy := _props_mat(preload("res://shaders/immersive_city_foliage.gdshader"))
	leafy.set_shader_parameter("leaves", load(DIR + "props/leaves.res"))
	var frondy := _props_mat(preload("res://shaders/immersive_city_foliage.gdshader"))
	frondy.set_shader_parameter("leaves", load(DIR + "props/frond.res"))
	var lamps := {}
	var trees := {}
	var palms := {}
	var signals := {}
	var shelters := {}
	var clutter := {}
	var parked := {}
	var put := func(pool: Dictionary, p: Vector2, yaw: float, size: float) -> void:
		if pool != parked and plan.kerb(p) < 0.25: return # nothing grows on a crossing
		var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
		if not pool.has(key): pool[key] = [] as Array[Transform3D]
		pool[key].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), Vector3(p.x, GROUND_Y, p.y)))
	for j in Plan.NZ:
		for i in Plan.NX:
			for axis in 2: # 0 = the street on the cell's left edge, 1 = on its near edge
				var w: float = plan.width_x[plan.at(i, j)] if axis == 0 else plan.width_z[plan.at(i, j)]
				if w < 15.0: continue
				var q0 := Plan.ORIGIN + Vector2(i, j) * CELL
				var yaw := Plan.yaw_at(q0 + Vector2.ONE * CELL * 0.5) + (0.0 if axis == 0 else -PI * 0.5) # +x across the street
				for k in range(1, int(CELL / (LAMP_STEP * 0.5))):
					var s := k * LAMP_STEP * 0.5
					if s < 26.0 or s > CELL - 26.0: continue # crossing
					for side in [-1.0, 1.0]:
						var is_lamp := k % 2 == 1
						if not is_lamp and rng.randf() < 0.4: continue
						var off: float = side * (w * 0.5 + (0.5 if is_lamp else 6.0))
						var p := Plan.unwarp(q0 + (Vector2(off, s) if axis == 0 else Vector2(s, off)))
						if not on_land(Vector3(p.x, 0, p.y)) or not Plan.has_room(p, 2.0) or (p.x > 2300.0 and p.y > (-1950.0 if w > 39.0 else -3600.0)): continue
						if is_lamp: put.call(lamps, p, yaw + (PI if side > 0.0 else 0.0), 1.0)
						else: put.call(palms if p.y > -3000.0 else trees, p, rng.randf() * TAU, rng.randf_range(0.8, 1.35))
				# nearer the ground: parked cars in the strip beside the lanes, shelters, benches, signals
				for side in [-1.0, 1.0]:
					var face: float = yaw + (PI if side > 0.0 else 0.0) # +x toward the road
					var s := rng.randf_range(24.0, 34.0)
					var lined: float = [0.0, 0.0, 0.04, 0.1, 0.22, 0.4][rng.randi() % 6] * (0.3 if w > 39.0 else 1.0) # some streets are lined with cars, many are empty
					while s < CELL - 24.0:
						if rng.randf() < lined: _curb(put, parked, q0, axis, side * (w * 0.5 - 1.15), s, yaw + (0.0 if side > 0.0 else PI), w)
						s += rng.randf_range(6.0, 7.5)
					if w > 20.0 and rng.randf() < 0.35: _curb(put, shelters, q0, axis, side * (w * 0.5 + 2.9), rng.randf_range(60.0, 180.0), face, w)
					for k in 3: if rng.randf() < 0.6: _curb(put, clutter, q0, axis, side * (w * 0.5 + 3.6), 45.0 + k * 60.0 + rng.randf_range(-6, 6), face, w)
					var ww: float = plan.width_z[plan.at(i, j)] if axis == 0 else plan.width_x[plan.at(i, j)]
					if w > 20.0 and ww > 15.0: _curb(put, signals, q0, axis, side * (w * 0.5 + 0.7), side * (ww * 0.5 + 1.2), face, w)
			var what: int = plan.kind[plan.at(i, j)]
			if what not in [Plan.Kind.FIELD, Plan.Kind.WOODS]: # parks are wooded, plazas and the yards between the houses have some green
				for k in (46 if what == Plan.Kind.PARK else (22 if what == Plan.Kind.PLAZA else 14)):
					var p := Plan.unwarp(Plan.ORIGIN + (Vector2(i, j) + Vector2(rng.randf_range(0.15, 0.85), rng.randf_range(0.15, 0.85))) * CELL)
					if Plan.has_room(p, 3.0) and on_land(Vector3(p.x, 0, p.y)) and not (p.x > 2300.0 and p.y > -3600.0) and not _built(p, 4.0): put.call(trees, p, rng.randf() * TAU, rng.randf_range(0.9, 1.7))
	var dir := (Plan.BLVD_B - Plan.BLVD_A).normalized()
	var across := Vector2(-dir.y, dir.x)
	for k in int(Plan.BLVD_A.distance_to(Plan.BLVD_B) / 20.0): # boulevard: lamps, and a double row of trees
		var p := Plan.BLVD_A + dir * k * 20.0
		for side in [-1.0, 1.0]:
			if k % 3 == 1 and Plan.river_dist(p) > 40.0: put.call(lamps, p + across * side * Plan.BLVD_W * 0.5, atan2(-across.y, across.x) + (PI if side > 0.0 else 0.0), 1.0)
			elif Plan.river_dist(p) > Plan.RIVER_W + 16.0: put.call(palms, p + across * side * (Plan.BLVD_W * 0.5 + 6.0), rng.randf() * TAU, rng.randf_range(1.1, 1.5))
	for k in int((Plan.COAST_END - LAND.position.x) / 20.0): # coast road
		var x := LAND.position.x + 10.0 + k * 20.0
		var z := Plan.shore(x) - Plan.COAST_ROAD
		if Plan.river_dist(Vector2(x, z)) < Plan.RIVER_W + 10.0: continue
		if k % 3 == 1: put.call(lamps, Vector2(x, z + Plan.COAST_W * 0.5), PI * 0.5, 1.0)
		elif rng.randf() < 0.7: put.call(palms, Vector2(x, z + Plan.COAST_W * 0.5 + 6.0), rng.randf() * TAU, rng.randf_range(0.8, 1.3))
	var halo := _props_mat(preload("res://shaders/immersive_city_halo.gdshader"))
	var card := QuadMesh.new()
	for key in lamps:
		_multi(_prop("lamp"), lamps[key], 900.0, 0.0, hard)
		_multi(card, lamps[key], 1500.0, 0.0, halo)
	for key in trees:
		_multi(_prop("tree"), trees[key], 420.0, 0.0, leafy)
		_multi(_prop("tree_far"), trees[key], 1500.0, 420.0, leafy)
	for key in palms:
		_multi(_prop("palm"), palms[key], 650.0, 0.0, frondy)
		_multi(_prop("tree_far"), palms[key], 1500.0, 650.0, leafy)
	for key in signals: _multi(_prop("signal"), signals[key], 420.0, 0.0, hard)
	for key in shelters: _multi(_prop("shelter"), shelters[key], 420.0, 0.0, hard)
	for key in clutter: _multi(_prop("clutter"), clutter[key], 300.0, 0.0, hard)
	for key in parked: _multi(_prop("car"), parked[key], 420.0, 0.0, hard)
	_build_traffic()
	_build_woods(leafy)

## Is there a building within `margin` of p?
var _lots := {} # 120 m cell -> [Building]
func _built(p: Vector2, margin: float) -> bool:
	if _lots.is_empty():
		for b in buildings:
			var c := Vector2i((Vector2(b.position.x, b.position.z) / 120.0).floor())
			for dx in range(-1, 2): for dz in range(-1, 2): _lots.get_or_add(c + Vector2i(dx, dz), []).append(b)
	for b in _lots.get(Vector2i((p / 120.0).floor()), []):
		var l: Vector3 = b.transform.affine_inverse() * Vector3(p.x, b.position.y, p.y)
		if absf(l.x) < b.width * 0.5 + margin and absf(l.z) < b.depth * 0.5 + margin: return true
	return false

func _curb(put: Callable, pool: Dictionary, q0: Vector2, axis: int, off: float, s: float, yaw: float, w: float) -> void:
	var p := Plan.unwarp(q0 + (Vector2(off, s) if axis == 0 else Vector2(s, off)))
	if on_land(Vector3(p.x, 0, p.y)) and Plan.has_room(p, 1.0) and not (p.x > 2300.0 and p.y > (-1950.0 if w > 39.0 else -3600.0)): put.call(pool, p, yaw, 1.0)

## Forests: real trees near the camera, a bumpy canopy beyond.
func _build_woods(leafy: Material) -> void:
	var chunks := {}
	var heads := {}
	for w in Plan.WOODS:
		var c: Vector2 = w[0]
		var r: Vector2 = w[1] * 1.1
		for i in int(r.x * 2.0 / 15.0):
			for j in int(r.y * 2.0 / 15.0):
				var p := c - r + Vector2(i + rng.randf(), j + rng.randf()) * 15.0
				if not Plan.in_woods(p) or not Plan.has_room(p, 3.0) or plan.kerb(p) < 5.0: continue
				var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
				if not chunks.has(key):
					chunks[key] = [] as Array[Transform3D]
					heads[key] = {}
				var size := rng.randf_range(1.2, 2.3)
				chunks[key].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.9, 1.2), size)), Vector3(p.x, GROUND_Y, p.y)))
				heads[key][Vector2i(floori((p.x - key.x * CHUNK) / 20.0), floori((p.y - key.y * CHUNK) / 20.0))] = size * 8.0
	var green := StandardMaterial3D.new()
	green.vertex_color_use_as_albedo = true
	green.roughness = 1.0
	var n := int(CHUNK / 20.0)
	for key in chunks:
		_multi(_prop("tree"), chunks[key], 300.0, 0.0, leafy)
		_multi(_prop("tree_far"), chunks[key], 1300.0, 300.0, leafy)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for j in n + 1:
			for i in n + 1:
				var top := 0.0
				for o in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]: top = maxf(top, heads[key].get(Vector2i(i, j) + o, 0.0))
				st.set_color(Color(0.035, 0.07, 0.028).lerp(Color(0.08, 0.125, 0.045), rng.randf()))
				st.add_vertex(Vector3((i - n * 0.5) * 20.0, top * rng.randf_range(0.7, 1.05) if top > 0.0 else -3.0, (j - n * 0.5) * 20.0))
		for j in n:
			for i in n:
				var a := j * (n + 1) + i
				for k in [a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1]: st.add_index(k)
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = green
		mi.position = Vector3((key.x + 0.5) * CHUNK, GROUND_Y, (key.y + 0.5) * CHUNK)
		mi.visibility_range_begin = 1300.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

func _build_traffic() -> void:
	var slots: Array[Color] = [] # axis, street offset, lane + 8 * (dir > 0), car slot
	for axis in 4:
		for line in (4 if axis < 2 else 1):
			for lane in 3:
				for dir in 2:
					for k in range(-6, 6): slots.append(Color(axis, line, lane + 8 * dir, k))
	for i in 3:
		if i == 2: slots = slots.filter(func(c): return int(c.b) & 7 == 0) # buses keep to the inner lane
		var m := _props_mat(preload("res://shaders/immersive_city_props.gdshader"))
		m.set_shader_parameter("traffic", true)
		m.set_shader_parameter("body", i)
		m.set_shader_parameter("plan", plan.plan_tex)
		m.set_shader_parameter("shore_tex", plan.shore_tex)
		m.set_shader_parameter("plan_origin", Plan.ORIGIN)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _prop(["car", "van", "bus"][i])
		mm.instance_count = slots.size()
		for k in slots.size():
			mm.set_instance_transform(k, Transform3D.IDENTITY)
			mm.set_instance_custom_data(k, slots[k])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = m
		mmi.custom_aabb = AABB(Vector3(LAND.position.x, 0, LAND.position.y), Vector3(LAND.size.x, 20, LAND.size.y + CAPE))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_traffic.append(mmi)

## The dome of light a city throws on a rainy sky; fades out when the camera is inside it.
var _glow: Array[MeshInstance3D] = []
func _build_glow() -> void:
	for g in [[Vector3(200, 120, -8000), Vector2(15000, 3000), 0.13], [Vector3(-2600, 80, -8300), Vector2(8000, 1500), 0.08]]: # behind the skyline
		var q := QuadMesh.new()
		q.size = g[1]
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		m.albedo_texture = preload("res://scripts/immersive/immersive_fleet.gd").glow_tex()
		m.albedo_color = Color(1.0, 0.55, 0.28) * float(g[2])
		m.disable_fog = true
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = 1200.0
		m.distance_fade_max_distance = 4500.0
		q.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.position = g[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_glow.append(mi)

## 12-24 CITY-001 A4: low haze lit by the streets (shaders/immersive_city_haze.gdshader), city-local - the global fog
## (world_builder.gd) is left alone. One box over the land; blackout / power cuts dim it through `power`.
func _build_haze() -> void:
	var lo := Vector3(LAND.position.x, GROUND_Y - 2.0, LAND.position.y)
	var hi := Vector3(LAND.end.x, 600.0, LAND.end.y) # up to the mean shoreline: the sea stays clear
	var box := BoxMesh.new()
	box.size = hi - lo
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/immersive_city_haze.gdshader")
	m.set_shader_parameter("box_lo", lo)
	m.set_shader_parameter("box_hi", hi)
	m.render_priority = -10 # before the other transparent things (rain, smoke, beams) so they stay on top
	_power_mats.append(m)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = m
	mi.position = (lo + hi) * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## Red aviation light on a tall roof.
static var _beacon_mesh: QuadMesh
func _beacon(parent: Node3D, at: Vector3) -> MeshInstance3D:
	if _beacon_mesh == null:
		_beacon_mesh = QuadMesh.new()
		_beacon_mesh.size = Vector2(9, 9)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = preload("res://scripts/immersive/immersive_fleet.gd").glow_tex()
		m.albedo_color = Color(1.3, 0.07, 0.04)
		m.disable_fog = true
		_beacon_mesh.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = _beacon_mesh
	mi.position = at
	mi.visibility_range_end = VIS_END
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func district_at(p: Vector3) -> int:
	if not on_land(p): return -1
	var best := -1
	var best_d := 1.0
	for i in DISTRICTS.size():
		var d: Dictionary = DISTRICTS[i]
		var k: float = Vector2(p.x, p.z).distance_to(d.c) / float(d.r)
		if k < best_d:
			best_d = k
			best = i
	return best

func on_land(p: Vector3) -> bool:
	return p.x > LAND.position.x and p.x < LAND.end.x and p.z > LAND.position.y and p.z < Plan.shore(p.x)

func _build_buildings() -> void:
	var cells: Array[Vector2i] = []
	for j in Plan.NZ:
		for i in Plan.NX: cells.append(Vector2i(i, j))
	for i in cells.size(): # shuffle with our rng so the cap does not cut one side of the city
		var j := rng.randi_range(i, cells.size() - 1)
		var t := cells[i]; cells[i] = cells[j]; cells[j] = t
	var cbd: Dictionary = DISTRICTS[2] # downtown first: the cap thins the outskirts, not the skyline
	var near := func(c: Vector2i): return Plan.unwarp(Plan.ORIGIN + (Vector2(c) + Vector2(0.5, 0.5)) * CELL).distance_to(cbd.c) < float(cbd.r)
	cells = cells.filter(near) + cells.filter(func(c): return not near.call(c))
	# the TV tower: one landmark on the hill
	var hill: Dictionary = DISTRICTS[4]
	_add_building("television_tower", Vector3(hill.c.x, GROUND_Y, hill.c.y), 0.0, 4, 1.0)
	for c in cells:
		if buildings.size() >= MAX_BUILDINGS: break
		var q := Plan.ORIGIN + (Vector2(c) + Vector2(0.5, 0.5)) * CELL
		var p := Plan.unwarp(q)
		var what: int = plan.kind[plan.at(c.x, c.y)]
		var di := district_at(Vector3(p.x, 0, p.y))
		if what in [Plan.Kind.PARK, Plan.Kind.PLAZA, Plan.Kind.WOODS] or p.distance_to(hill.c) < 260.0: continue
		var density := 0.06 # farms outside, thinning suburbs between the districts
		if what != Plan.Kind.FIELD: density = 0.75 if di < 0 else minf(float(DISTRICTS[di].density) * 1.25, 0.95)
		if rng.randf() > density: continue
		var core := 1.0 - p.distance_to(cbd.c) / float(cbd.r) if di == 2 else 0.0 # 1 = the middle of downtown
		if di == 2 and core < 0.35 and rng.randf() > 0.75: continue
		var pool: Array = ["glass_skyscraper_tower", "modern_office_skyscraper"] if core > 0.45 and rng.randf() < 0.85 else DISTRICTS[di].pool if di >= 0 else ["small_apartment_building", "stucco_apartment_building", "modern_apartment_building"]
		var model: String = pool[rng.randi() % pool.size()]
		if not _models.has(model): continue
		var yaw := Plan.yaw_at(q)
		# CBD skyline: taller towers toward the centre
		var grow := lerpf(0.75, 1.75, smoothstep(0.0, 0.8, core)) if di == 2 else 1.0
		if float(MODELS[model][1]) > 100.0: # a mall, hotel or hospital takes the block
			var r := float(MODELS[model][1]) * 0.55
			if Plan.has_room(p, r): _add_building(model, Vector3(p.x, GROUND_Y, p.y), yaw + (rng.randi() % 4) * PI * 0.5, di, grow, CELL - 56.0)
			continue
		var small: Array = pool.filter(func(m): return float(MODELS[m][1]) <= 100.0)
		for k in 4: # otherwise up to four, one per quarter, set back differently
			if buildings.size() >= MAX_BUILDINGS or rng.randf() < (0.06 if di == 2 else 0.3): continue
			if what == Plan.Kind.FIELD and k > 0: break
			var off := Vector2(-49.0 if k % 2 == 0 else 49.0, -49.0 if k < 2 else 49.0) + Vector2(rng.randf_range(-7, 7), rng.randf_range(-7, 7))
			var at := Plan.unwarp(q + off)
			if not Plan.has_room(at, 38.0) or absf(at.x) > LAND.end.x - 50.0 or at.y < LAND.position.y + 50.0: continue
			_add_building(small[rng.randi() % small.size()], Vector3(at.x, GROUND_Y, at.y), yaw + (rng.randi() % 4) * PI * 0.5, di, grow, 76.0)
	# lifeguard towers along the beach
	for k in 9:
		var bx := rng.randf_range(-4600.0, -1000.0)
		_add_building("lifeguard_tower", Vector3(bx, GROUND_Y, Plan.shore(bx) - rng.randf_range(40.0, 110.0)), PI, 1, 1.0)

func _add_building(model: String, at: Vector3, yaw: float, di: int, grow := 1.0, lot := 1.0e9) -> Building:
	if not _models.has(model): return null
	var m: Dictionary = _models[model]
	var aabb: AABB = m.aabb
	var range_: Array = MODELS[model]
	var width := rng.randf_range(range_[0], range_[1])
	var s := width / maxf(aabb.size.x, aabb.size.z)
	s = minf(s, lot / maxf(aabb.size.x, aabb.size.z))
	var b := Building.new()
	b.model = model
	b.district = di
	b.width = aabb.size.x * s
	b.depth = aabb.size.z * s
	var tall := rng.randf_range(0.8, 1.3) if model != "television_tower" else 1.0 # no two of a model the same height
	if model.contains("skyscraper"): tall = minf(tall * grow, rng.randf_range(0.62, 1.0) * lerpf(180.0, 350.0, inverse_lerp(0.75, 1.75, grow)) / (aabb.size.y * s)) # height only: the lot stays the lot
	b.height = aabb.size.y * s * tall
	b.max_hp = 1500.0 + b.height * maxf(b.width, b.depth) * 0.6
	if model == "lifeguard_tower": b.max_hp = 120.0
	b.hp = b.max_hp
	b.position = at
	b.rotation.y = yaw
	var mi := MeshInstance3D.new()
	mi.mesh = m.mesh
	# scale the model so its footprint is centred on the lot and its base sits on the ground
	var base := Vector3(-aabb.get_center().x, -aabb.position.y, -aabb.get_center().z) * s
	base.y *= tall
	var fit := Basis.from_scale(Vector3(s, s * tall, s))
	mi.transform = Transform3D(fit, base) * m.xf
	var near := NEAR_M * 3.0 if model in ["container_port_terminal", "television_tower"] else NEAR_M # few, and no simple silhouette
	mi.visibility_range_end = near
	mi.visibility_range_end_margin = 50.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_overlay = _windows
	mi.material_override = m.mat
	b.add_child(mi)
	b.mesh = mi
	if m.far != null:
		var fm := MeshInstance3D.new()
		fm.mesh = m.far
		fm.material_override = _far_mat
		fm.transform = Transform3D(fit, base)
		fm.visibility_range_begin = near
		fm.visibility_range_begin_margin = 50.0
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(fm)
		b.far = fm
	else: mi.visibility_range_end = VIS_END
	var sign_chance: float = [0.25, 0.6, 0.5, 0.45, 0.25][di] if di >= 0 else 0.3 # port, beach, cbd, residential, hill
	var roof_mesh := roofs.build(model, fit, base, hash(at), sign_chance)
	if roof_mesh != null:
		var rm := MeshInstance3D.new()
		rm.mesh = roof_mesh
		rm.material_override = roofs.mat
		rm.visibility_range_end = minf(ROOF_M, mi.visibility_range_end)
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(rm)
		b.roof = rm
		b.roof_on = roofs.mat
		b.roof_off = roofs.mat_off
	b.set_light(&"seed", rng.randf() * 100.0)
	b.set_light(&"yaw", yaw)
	b.home = 0.0 if model in ["lifeguard_tower", "container_port_terminal"] else 1.0
	b.set_light(&"lit", b.home)
	if b.height > 170.0: b.beacon = _beacon(b, Vector3(0, b.height + 3.0, 0))
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(b.width, b.height, b.depth)
	col.shape = box
	col.position = Vector3(0, b.height * 0.5, 0)
	b.add_child(col)
	b.shape = col
	b.hurt.connect(_on_hurt.bind(b))
	add_child(b)
	buildings.append(b)
	return b

## Port: gantry cranes on the quay and container stacks (two MultiMeshes), plus a pier.
func _build_port() -> void:
	var port: Dictionary = DISTRICTS[0]
	var quay_z := SHORE_Z - 30.0
	var crane_mat := StandardMaterial3D.new()
	crane_mat.albedo_color = Color(0.55, 0.22, 0.1)
	crane_mat.roughness = 0.7
	for i in 5:
		var cx: float = port.c.x - 900.0 + i * 420.0
		var crane := Node3D.new()
		crane.position = Vector3(cx, GROUND_Y, quay_z)
		add_child(crane)
		for leg in [Vector3(-14, 30, -12), Vector3(14, 30, -12), Vector3(-14, 30, 12), Vector3(14, 30, 12)]:
			_box(crane, Vector3(2.5, 60, 2.5), leg, crane_mat)
		_box(crane, Vector3(32, 5, 28), Vector3(0, 60, 0), crane_mat)
		_box(crane, Vector3(4, 4, 140), Vector3(0, 66, 30), crane_mat) # boom over the water
		_beacon(crane, Vector3(0, 72, 98))
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.7, 0.4)
		lamp.omni_range = 120.0
		lamp.light_energy = 1.2
		lamp.position = Vector3(0, 70, 0)
		crane.add_child(lamp)
	# container stacks
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3(12.2, 2.6, 2.45)
	var cm := StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.roughness = 0.8
	box.material = cm
	mm.mesh = box
	mm.instance_count = 1400
	var colors := [Color(0.5, 0.12, 0.08), Color(0.1, 0.25, 0.45), Color(0.15, 0.35, 0.2), Color(0.55, 0.45, 0.15), Color(0.35, 0.35, 0.36)]
	var n := 0
	for row in 14:
		for col in 20:
			var stacks := rng.randi_range(0, 5)
			for k in stacks:
				if n >= mm.instance_count: break
				var at := Vector3(port.c.x - 1000.0 + col * 15.0 + float(row / 7) * 700.0, GROUND_Y + 1.3 + k * 2.6, quay_z - 120.0 - (row % 7) * 30.0)
				mm.set_instance_transform(n, Transform3D(Basis.IDENTITY, at))
				mm.set_instance_color(n, colors[rng.randi() % colors.size()])
				n += 1
	mm.visible_instance_count = n
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

# ================================================================ damage
func _impact_point(b: Building, source: Node3D) -> Vector3:
	if is_instance_valid(source):
		var lb = source.get("last_beam")
		if lb is Dictionary and lb.get("collider") == b and lb.has("point"): return lb.point
		var half := Vector3(b.width, b.height, b.depth) * 0.5
		var local: Vector3 = b.shape.to_local(source.global_position)
		return b.shape.to_global(local.clamp(-half, half))
	return b.global_position + Vector3.UP * b.height * rng.randf_range(0.3, 0.9)

func _on_hurt(amount: float, source: Node3D, kind: int, b: Building) -> void:
	if b.collapse_t >= 0.0: return
	var at := _impact_point(b, source)
	_hit_feedback(b, at, kind, amount)
	response.danger(at, 0.6, 420.0)
	var frac := b.hp / b.max_hp
	var stage := 0 if frac > 0.7 else (1 if frac > 0.4 else (2 if frac > 0.0 else 3))
	if stage > b.stage:
		b.stage = stage
		if stage >= 1: _attach_fire(b, at, 0.8)
		if stage >= 2:
			_attach_fire(b, b.global_position + Vector3(rng.randf_range(-0.4, 0.4) * b.width, b.height * rng.randf_range(0.3, 0.8), b.depth * 0.5), 1.1)
			b.set_light("burn", 1.0)
			b.set_light("lit", minf(0.3, b.home))
	if b.hp <= 0.0: collapse(b, source)

func _hit_feedback(b: Building, at: Vector3, kind: int, amount: float) -> void:
	var parent: Node = env.tb.projectiles
	match kind:
		Damage.Type.VULCAN:
			FX.hit_spark(parent, at, 0.5)
			_dust(at, 6, 3.0, 4.0)
		Damage.Type.SABER:
			FX.hit_spark(parent, at, 1.4)
			FX.armor_hit(parent, at, Vector3.UP, 7.0)
			_scorch(b, at, 12.0, 12.0)
			_glass(at, 40)
		Damage.Type.FUNNEL, Damage.Type.RAM:
			FX.missile_explosion(parent, at, "std", true, 26.0)
			Audio.play_explosion(at)
			_debris(at, 40, 18.0, Vector3(b.width, b.height * 0.15, b.depth) * 0.3)
			_dust(at, 30, 14.0, 22.0)
			_glass(at, 80)
			_attach_fire(b, at, 0.8)
		_: # beams: a glowing hole, molten spray, glass rain, concrete dust
			FX.beam_impact(parent, at)
			FX.hit_spark(parent, at, 0.9)
			_scorch(b, at, 7.0 + amount * 0.004, 16.0)
			_glass(at, 50)
			_dust(at, 14, 6.0, 10.0)
			if amount > 500.0 and rng.randf() < 0.3: # something inside goes up
				get_tree().create_timer(rng.randf_range(0.2, 0.8), false).timeout.connect(func():
					if not is_instance_valid(b): return
					FX.explosion(parent, at, 1.2)
					Audio.play_explosion(at)
					_debris(at, 24, 14.0, Vector3.ONE * 6.0)
					_attach_fire(b, at, 0.7))

func _scorch(b: Node3D, at: Vector3, size: float, life: float) -> void:
	var s := Sprite3D.new()
	s.texture = preload("res://scripts/immersive/immersive_fleet.gd").glow_tex()
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.pixel_size = minf(size, 40.0) / 64.0
	s.modulate = Color(1.6, 0.75, 0.3)
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	b.add_child(s)
	s.global_position = at
	var t := s.create_tween()
	t.tween_property(s, "modulate", Color(0.5, 0.12, 0.04, 0.8), life * 0.4)
	t.tween_property(s, "modulate", Color(0.05, 0.04, 0.04, 0.0), life * 0.6)
	t.tween_callback(s.queue_free)

## A fire that keeps burning on the building (flames, smoke column, flickering light). Capped city-wide.
func _attach_fire(b: Building, at: Vector3, size: float) -> void:
	if b.fires >= 3 or _fires >= MAX_FIRES: return
	b.fires += 1
	_fires += 1
	var fire := Node3D.new()
	b.add_child(fire)
	fire.global_position = at
	var flames: GPUParticles3D = env._puffs(int(40 * size), 1.1, 7.0 * size, Vector3(0, 10.0, 0), 5.0 * size, 11.0 * size, Color(1.0, 0.5, 0.15, 0.9), 0.0, 0.0, true)
	flames.one_shot = false
	fire.add_child(flames)
	var smoke: GPUParticles3D = env._puffs(int(26 * size), 12.0, 6.0 * size, Vector3(0, 18.0, 0), 14.0 * size, 55.0 * size, Color(0.07, 0.065, 0.06, 0.7), 0.0)
	smoke.one_shot = false
	fire.add_child(smoke)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.2)
	light.omni_range = 110.0 * size
	light.light_energy = 2.5
	light.shadow_enabled = false
	fire.add_child(light)
	var t := light.create_tween().set_loops()
	t.tween_property(light, "light_energy", 1.6, 0.17)
	t.tween_property(light, "light_energy", 2.8, 0.13)
	fire.tree_exiting.connect(func(): _fires -= 1)

## Concrete dust burst (grey, slow, lingering).
func _dust(at: Vector3, amount: int, radius: float, size: float) -> void:
	var root: Node3D = env._fx_root(at, 10.0)
	if root == null: return
	root.add_child(env._puffs(amount, 7.0, radius, Vector3(0, 3.0, 0), size * 0.6, size * 1.6, Color(0.42, 0.4, 0.37, 0.55), 0.9, -1.0))

## Window glass: bright flakes that tumble down and catch the light.
func _glass(at: Vector3, amount: int) -> void:
	var root: Node3D = env._fx_root(at, 6.0)
	if root == null: return
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 5.0
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 4.0
	pm.direction = Vector3.UP
	pm.spread = 120.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.25
	pm.scale_max = 0.8
	pm.angular_velocity_min = -400.0
	pm.angular_velocity_max = 400.0
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.7, 0.5)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.7, 0.8, 0.9, 0.7)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.9
	m.roughness = 0.05
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.draw_pass_1 = q
	p.visibility_aabb = AABB(Vector3(-40, -200, -40), Vector3(80, 240, 80))
	p.emitting = true
	root.add_child(p)

## Concrete chunks thrown out, falling under gravity.
func _debris(at: Vector3, amount: int, speed: float, box: Vector3, life := 6.0, size := 1.0) -> void:
	var root: Node3D = env._fx_root(at, life + 1.0)
	if root == null: return
	var p := GPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.85
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = Vector3.UP
	pm.spread = 75.0
	pm.initial_velocity_min = speed * 0.4
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6 * size
	pm.scale_max = 3.2 * size
	pm.angular_velocity_min = -200.0
	pm.angular_velocity_max = 200.0
	p.process_material = pm
	p.draw_pass_1 = _debris_mesh
	p.visibility_aabb = AABB(Vector3(-300, -400, -300), Vector3(600, 700, 600))
	p.emitting = true
	root.add_child(p)

## GPU warm-up (immersive_env.warm_gpu): one of each city effect, far ahead in view.
func warm(at: Vector3) -> void:
	_dust(at, 4, 2.0, 3.0)
	_glass(at, 4)
	_debris(at, 4, 2.0, Vector3.ONE, 1.0)
	_dust_ring(at, 10.0, 10.0)

## Missile / funnel blast near buildings (env._round_gone) - the round hit a wall or the street.
func blast(at: Vector3, radius: float, damage: float, source) -> void:
	for b in buildings:
		if not b.alive or b.collapse_t >= 0.0 or absf(b.position.x - at.x) > 160.0 or absf(b.position.z - at.z) > 160.0: continue
		var local: Vector3 = b.to_local(at)
		if absf(local.x) < b.width * 0.5 + radius and absf(local.z) < b.depth * 0.5 + radius and local.y > -radius and local.y < b.height + radius:
			b.take_damage(damage, source if source is Node3D else null, Damage.Type.FUNNEL)

## Start a collapse: the building drops into its own dust, throws debris, rumbles; tall ones hurt neighbours.
func collapse(b: Building, source: Node3D = null, delay := 0.0) -> void:
	if b.collapse_t >= 0.0 or not b.alive: return
	b.alive = false
	b.collapse_t = -delay
	if b.beacon != null: b.beacon.queue_free()
	b.beacon = null
	b.collapse_len = clampf(sqrt(b.height) * 0.75, 2.5, 11.0)
	b.tilt = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * deg_to_rad(rng.randf_range(3.0, 9.0))
	b.set_light("lit", 0.0)
	b.set_light("burn", 1.0)
	_collapsing.append(b)
	destroyed += 1
	response.on_collapse(b)
	var at := b.global_position
	var h := b.height
	var foot := maxf(b.width, b.depth)
	get_tree().create_timer(delay, false).timeout.connect(func():
		if not is_inside_tree(): return
		var parent: Node = env.tb.projectiles
		# structural failure: blasts up the facade, the base kicked out first
		for k in 3:
			FX.explosion(parent, at + Vector3(rng.randf_range(-0.3, 0.3) * foot, h * (0.15 + 0.3 * k), rng.randf_range(-0.3, 0.3) * foot), 1.2 + h * 0.006)
		_rumble(at, h)
		_shake(at, h)
		# rolling dust: a ring that pours out along the streets, and a column hugging the falling building
		_dust_ring(at, foot, h)
		var col: Node3D = env._fx_root(at, 40.0)
		if col != null:
			col.add_child(env._puffs(int(clampf(h * 0.8, 30, 220)), 16.0, foot * 0.45, Vector3(0, 6.0, 0), foot * 0.25, foot * 0.7, Color(0.38, 0.36, 0.33, 0.7), 0.35, 0.0))
			var core := Node3D.new()
			col.add_child(core)
			core.position = Vector3.UP * h * 0.3
			SmokeScreen.brief(core, foot * 0.8 + h * 0.3, 22.0) # dust blinds locks / sight
		_debris(at + Vector3.UP * h * 0.6, int(clampf(h * 0.6, 30, 160)), 22.0, Vector3(foot * 0.4, h * 0.3, foot * 0.4), 7.0, 1.0 + h / 150.0)
		_glass(at + Vector3.UP * h * 0.5, 120)
		# neighbours: a tall falling building takes the next blocks with it
		if h > 70.0:
			var reach := h * 0.35 + foot * 0.5
			for o in buildings:
				if o == b or not o.alive or o.collapse_t >= 0.0: continue
				var d: float = Vector2(o.global_position.x - at.x, o.global_position.z - at.z).length()
				if d < reach + maxf(o.width, o.depth) * 0.5:
					var hit: float = o.max_hp * lerpf(0.4, 0.1, d / (reach + 1.0))
					get_tree().create_timer(rng.randf_range(1.0, 2.5), false).timeout.connect(func():
						if is_instance_valid(o): o.take_damage(hit, source if is_instance_valid(source) else null, Damage.Type.RAM)))

func _dust_ring(at: Vector3, foot: float, h: float) -> void:
	var root: Node3D = env._fx_root(at, 30.0)
	if root == null: return
	var p := GPUParticles3D.new()
	p.amount = int(clampf(h, 40, 200))
	p.lifetime = 14.0
	p.one_shot = true
	p.explosiveness = 0.6
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = foot * 0.6
	pm.emission_ring_inner_radius = foot * 0.3
	pm.emission_ring_height = 4.0
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.0
	pm.radial_velocity_min = 12.0 + h * 0.08
	pm.radial_velocity_max = 25.0 + h * 0.15
	pm.damping_min = 1.5
	pm.damping_max = 3.0
	pm.scale_min = foot * 0.2
	pm.scale_max = foot * 0.5
	pm.scale_curve = FX._curve([Vector2(0.0, 0.4), Vector2(0.4, 1.0), Vector2(1.0, 1.8)])
	var g := Gradient.new()
	var c := Color(0.4, 0.38, 0.35, 0.75)
	g.set_color(0, Color(c, 0.0))
	g.add_point(0.06, c)
	g.set_color(g.get_point_count() - 1, Color(c, 0.0))
	pm.color_ramp = FX._ramp(g)
	FX._puff_variety(pm)
	p.process_material = pm
	p.draw_pass_1 = FX._smoke_puff_quad()
	p.visibility_aabb = AABB(Vector3(-1, -0.1, -1) * (foot * 4.0 + h), Vector3(2, 1, 2) * (foot * 4.0 + h) + Vector3(0, 100, 0))
	p.emitting = true
	root.add_child(p)

## Collapse sound: the user's own explosion recordings at their natural speed, the floors going one after another.
## (It used to be the 24 kHz thunder slowed to half speed - muddy.) Late by the speed of sound.
func _rumble(at: Vector3, h: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var late := minf((cam.global_position.distance_to(at) if cam != null else 0.0) / 340.0, 8.0)
	var steps := [["boom_cookoff", 0.0, 0.0]]
	if h > 60.0: steps.append(["boom_l", 1.6, -5.0])
	if h > 140.0: steps.append(["boom_l", 4.2, -8.0])
	for s in steps:
		get_tree().create_timer(late + float(s[1]), false).timeout.connect(func(): Audio.play_3d(s[0], at, s[2], rng.randf_range(0.97, 1.03), 9000.0))

func _shake(at: Vector3, h: float) -> void:
	var p: Node3D = env.tb.player
	if not is_instance_valid(p): return
	var cam = p.get("camera")
	if cam == null or not cam.has_method("add_shake"): return
	var d := p.global_position.distance_to(at)
	var k := clampf(1.0 - d / (600.0 + h * 4.0), 0.0, 1.0)
	if k > 0.0: cam.add_shake(0.6 * k)

func _tick_collapses(delta: float) -> void:
	for i in range(_collapsing.size() - 1, -1, -1):
		var b: Building = _collapsing[i]
		if not is_instance_valid(b):
			_collapsing.remove_at(i)
			continue
		b.collapse_t += delta
		if b.collapse_t < 0.0: continue
		var t := clampf(b.collapse_t / b.collapse_len, 0.0, 1.0)
		var fall := t * t # accelerating, like the floors pancaking
		b.position.y = GROUND_Y - b.height * 0.82 * fall
		b.rotation = Vector3(b.tilt.x * fall, b.rotation.y, b.tilt.z * fall)
		if t >= 1.0:
			_collapsing.remove_at(i)
			_leave_ruin(b)

func _leave_ruin(b: Building) -> void:
	b.mesh.visible = false
	if b.far != null: b.far.visible = false
	if b.roof != null: b.roof.visible = false
	b.position.y = GROUND_Y
	b.rotation = Vector3(0, b.rotation.y, 0)
	var rh := minf(b.height * 0.22, maxf(b.width, b.depth) * 0.9)
	(b.shape.shape as BoxShape3D).size = Vector3(b.width, rh, b.depth)
	b.shape.position = Vector3(0, rh * 0.5, 0)
	if not _ruin.is_empty() and b.height > 25.0:
		var r := MeshInstance3D.new()
		r.mesh = _ruin.mesh
		var a: AABB = _ruin.aabb
		var sx := b.width / a.size.x
		var sz := b.depth / a.size.z
		var sy := rh / a.size.y
		r.transform = Transform3D(Basis.from_scale(Vector3(sx, sy, sz)), Vector3(-a.get_center().x * sx, -a.position.y * sy, -a.get_center().z * sz)) * _ruin.xf
		r.visibility_range_end = VIS_END
		r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(r)
	# smouldering for a while
	var smoke: GPUParticles3D = env._puffs(30, 14.0, maxf(b.width, b.depth) * 0.3, Vector3(0, 10.0, 0), 12.0, 45.0, Color(0.1, 0.095, 0.09, 0.6), 0.0)
	smoke.one_shot = false
	b.add_child(smoke)
	smoke.position = Vector3.UP * rh
	get_tree().create_timer(90.0, false).timeout.connect(func(): if is_instance_valid(smoke): smoke.emitting = false)

# ================================================================ sight
## Buildings block lines of sight (locks, visibility) - one physics ray, only when the line runs low.
func blocks(a: Vector3, b: Vector3) -> bool:
	if minf(a.y, b.y) > 420.0: return false
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.collider is Building and (hit.position.distance_to(b) > 30.0)

# ================================================================ landing
## Low and slow over the ground or a roof: the suit sets down and stands. Any thrust / climb input lifts it off.
## Standing on a roof: the building creaks for ~1.5 s, then gives way and the suit rides it down.
func _tick_landing(delta: float) -> void:
	_land_cd = maxf(_land_cd - delta, 0.0)
	var p = env.tb.player
	if not is_instance_valid(p) or not p.alive or env.replaying() or p.get("dynamics") == null: return
	var cmd = p.get("command")
	var pos: Vector3 = p.global_position
	var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * (_foot + 40.0), 1)
	q.exclude = [p.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not landed:
		if hit.is_empty() or _land_cd > 0.0 or cmd == null or Plan.lake_dist(Vector2(pos.x, pos.z)) < 0.0: return # not on the water
		var gap: float = pos.y - _foot - hit.position.y
		var v: Vector3 = p.dynamics.linear_velocity
		if gap < 7.0 and v.length() < 45.0 and v.y < 3.0 and float(cmd.vertical) <= 0.05 and hit.normal.y > 0.7:
			landed = true
			stand_on = hit.collider
			_touchdown(hit.position, v.length())
			if stand_on is Building and (stand_on as Building).alive: (stand_on as Building).crush_left = 1.6
		return
	# standing
	var lift: bool = cmd != null and (float(cmd.vertical) > 0.2 or Vector2(cmd.translation.x, cmd.translation.z).length() > 0.3 or bool(cmd.boost))
	if lift:
		landed = false
		_land_cd = 1.2
		p.dynamics.linear_velocity.y = maxf(p.dynamics.linear_velocity.y, 10.0)
		_dust(pos - Vector3.UP * _foot, 16, 10.0, 12.0)
		return
	if hit.is_empty():
		# the roof dropped away faster than the ray: follow the falling building, else just hover
		if is_instance_valid(stand_on) and stand_on is Building and (stand_on as Building).collapse_t >= 0.0: return
		landed = false
		return
	stand_on = hit.collider
	pos.y = hit.position.y + _foot
	p.global_position = pos
	p.dynamics.position = pos
	p.dynamics.linear_velocity = Vector3.ZERO
	p.velocity = Vector3.ZERO
	# stand upright: keep the heading, level pitch and roll
	var fwd: Vector3 = -p.dynamics.attitude.z
	fwd.y = 0.0
	if fwd.length() > 0.01:
		var upright := Basis.looking_at(fwd.normalized(), Vector3.UP)
		p.dynamics.attitude = p.dynamics.attitude.slerp(upright, minf(1.0, delta * 4.0)).orthonormalized()
		p.dynamics.target_attitude = p.dynamics.attitude
		p.global_basis = p.dynamics.attitude
	if stand_on is Building:
		var b: Building = stand_on
		if b.alive and b.crush_left > 0.0:
			b.crush_left -= delta
			if rng.randf() < delta * 3.0: _dust(hit.position, 6, b.width * 0.3, 8.0) # cracking roof
			if b.crush_left <= 0.0:
				env.overlay.caption("脚下的楼板发出呻吟——整栋楼开始下沉。")
				collapse(b, p)

func _touchdown(at: Vector3, speed: float) -> void:
	var k := clampf(speed / 30.0, 0.3, 1.0)
	_dust(at, int(30 * k) + 10, 14.0, 14.0 * k + 6.0)
	Audio.play_3d("boom_m", at, -14.0)
	_shake(at, 10.0)

# ================================================================ story hooks
func set_blackout(on: bool) -> void:
	blackout = 1.0 if on else 0.0
	_ground_mat.set_shader_parameter("blackout", blackout)
	for m in _power_mats: m.set_shader_parameter("power", 0.0 if on else 1.0)
	for g in _glow: g.visible = not on
	for b in buildings:
		if b.alive and b.stage < 2: b.set_light("lit", 0.0 if on else b.home)

## A random building somewhere goes up on its own (gas main, fuel depot).
func random_blast(near: Vector3, radius: float) -> Building:
	var pool: Array = buildings.filter(func(b): return b.alive and b.global_position.distance_to(near) < radius and b.height > 20.0)
	if pool.is_empty(): return null
	var b: Building = pool[rng.randi() % pool.size()]
	b.take_damage(b.max_hp * 0.75, null, Damage.Type.FUNNEL)
	return b

func _physics_process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var low := cam != null and cam.global_position.y < 260.0 and on_land(cam.global_position + Vector3(0, 0, -240)) # car bodies only show within 240 m
	for t in _traffic: t.visible = low
	_tick_collapses(delta)
	_tick_landing(delta)
