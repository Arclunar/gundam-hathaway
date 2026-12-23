extends Node3D
## 12-20 user: Pacific immersive battlefield - a Federation flotilla that fights and breaks up, fishing boats and a
## resupply point. Factions: Federation = Gustav / Penelope; Mafty = Xi / Messer. The flotilla is friendly to a
## Federation player and hostile to a Xi player (its AA shoots the other side either way).
## Every hit gives feedback by weapon: beam = molten scorch + sparks (+ chance of a secondary blast), vulcan = spark
## spray, missile = blast + lasting fire where it struck, saber = big spark sheet. Damage stages per ship: smoke
## -> spreading fires -> secondary explosions + list -> break-up, sinking on a burning slick.
## Cost: one MultiMesh for every AA tracer, AA targeting at 2 Hz, capped particles, no shadows on extra lights.
const Ship := preload("res://scripts/world/sortie_ship.gd")
const FX := preload("res://scripts/world/fx.gd")
const SmokeScreen := preload("res://scripts/combat/smoke_screen.gd")

var env # immersive_env.gd
var rounds: Array = [] # live missiles (env feeds them): a hull in the way stops them
static var _glow: Texture2D
static func glow_tex() -> Texture2D:
	if _glow == null:
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(1.0, 0.5)
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 1))
		grad.add_point(0.25, Color(1, 1, 1, 0.55))
		grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0))
		g.gradient = grad
		g.width = 64
		g.height = 64
		_glow = g
	return _glow
var team := 1
var ships: Array[Dictionary] = []
var boats: Array[Dictionary] = []
var shells: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _next_shell := 18.0

# ---- AA tracers: [pos, vel, life] drawn by one MultiMesh
const TRACER_MAX := 260
const TRACER_SPEED := 1100.0
const AA_RANGE := 2400.0
const AA_BURST_R := 14.0 # flak burst radius (a missile blast is 100 m)
var _tracers: Array = []
var _tracer_mm: MultiMesh

# ---- resupply
const SUPPLY_R := 320.0
const SUPPLY_HOLD_S := 3.0
const SUPPLY_COOLDOWN_S := 90.0
var supply_point := Vector3.ZERO
var supply_progress := 0.0
var supply_cooldown := 0.0

## A hittable piece of the environment (ship hull, gun mount, boat): the weapons' hitscan only needs take_damage.
class EnvTarget extends StaticBody3D:
	signal hurt(amount: float, source: Node3D, kind: int)
	var team := 1
	var hp := 100.0
	var max_hp := 100.0
	var alive := true
	var invincible := false
	var civilian := false
	func take_damage(amount: float, source: Node3D = null, kind: int = 0) -> void:
		if not alive: return
		hp -= amount
		hurt.emit(amount, source, kind)
		if hp <= 0.0: alive = false
	func is_hostile_to(other: Node) -> bool:
		return civilian or not (other is FlightBody) or other.team != team
	func is_alive() -> bool: return alive
	func destroy(source: Node3D = null, _why := "") -> void: take_damage(hp + 1.0, source, Damage.Type.RAM)

func _ready() -> void:
	name = "ImmersiveFleet"
	_rng.seed = env.story.seed_ + 7105
	var sp: Dictionary = env.story.p
	var federation_player: bool = env.tb._gustav_player() or env.tb.player.profile.id == SuitProfile.Id.PENELOPE
	team = env.tb.player.team if federation_player else 1
	var center := Vector3(cos(sp.fleet_angle), 0.0, sin(sp.fleet_angle)) * float(sp.fleet_dist)
	var heading: float = sp.fleet_heading
	# Line-abreast screen of escorts ahead of two capital ships.
	var layout := [[Vector3(0, 0, 0), "valiant", 1.15], [Vector3(-650, 0, 520), "seaweed", 1.0],
		[Vector3(700, 0, 420), "seaweed", 0.85], [Vector3(-1300, 0, -700), "valiant", 0.8],
		[Vector3(1350, 0, -600), "valiant", 0.8], [Vector3(80, 0, -1500), "seaweed", 0.75]]
	for k in mini(int(sp.ship_count), layout.size()):
		var entry: Array = layout[k]
		_add_ship(center + (entry[0] as Vector3).rotated(Vector3.UP, heading), entry[1], entry[2], heading)
	_center = center
	_heading = heading
	for i in int(sp.boat_count):
		var ang := _rng.randf() * TAU
		var dist := _rng.randf_range(3500.0, 12000.0)
		_add_boat(Vector3(cos(ang) * dist, 0.0, sin(ang) * dist), _rng.randf() * TAU)
	_build_tracers()
	_build_supply(federation_player)

var _center := Vector3.ZERO
var _heading := 0.0
## Story twist: a ship comes in from 6 km out and joins the formation.
func reinforce() -> void:
	var from := _center + Vector3(0, 0, -6000.0).rotated(Vector3.UP, _heading + _rng.randf_range(-0.6, 0.6))
	var spot := _center + Vector3(_rng.randf_range(-900, 900), 0, _rng.randf_range(600, 1400)).rotated(Vector3.UP, _heading)
	_add_ship(from, "valiant" if _rng.randf() < 0.5 else "seaweed", _rng.randf_range(0.8, 1.05), atan2(-(spot - from).x, -(spot - from).z)) # bow (-Z) toward the formation
	var s: Dictionary = ships[ships.size() - 1]
	s.goal = spot
	_notify("reinforce", "联邦舰队增援", "%s 正在驶入战区" % str((s.hull as Node).get_meta(&"contact_name", "")))

# ================================================================ ships
func _add_ship(at: Vector3, kind: String, scale_: float, heading: float) -> void:
	var root := Node3D.new()
	root.name = "FedShip%d" % ships.size()
	add_child(root)
	root.position = at
	root.rotation.y = heading + _rng.randf_range(-0.08, 0.08)
	root.scale = Vector3.ONE * scale_
	var ship := Ship.new()
	ship.kind = kind
	root.add_child(ship)
	ship.apply_night(true)
	var len_m := Ship.LENGTH
	var hull := EnvTarget.new()
	hull.team = team
	hull.max_hp = 2600.0 * scale_
	hull.hp = hull.max_hp
	hull.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(34.0, 30.0, len_m * 1.02)
	shape.shape = box
	shape.position = Vector3(0, 8.0, 0)
	hull.add_child(shape)
	root.add_child(hull)
	var s := {"root": root, "hull": hull, "box": box, "scale": scale_, "stage": 0, "fires": [], "guns": [],
		"sink": 0.0, "list": 0.0, "next_secondary": 0.0, "dead": false}
	hull.hurt.connect(_ship_hurt.bind(s))
	hull.add_to_group(&"cockpit_ship_contacts") # 12-21 user: own symbol on the panoramic screen (xi_aim_markers.ships)
	hull.set_meta(&"contact_name", "%s %02d" % ["联邦舰" if team != env.tb.player.team else "友舰", ships.size() + 1])
	for z in [-0.28, 0.3]:
		s.guns.append(_add_gun(root, Vector3(_rng.randf_range(-4, 4), 24.0, z * len_m), s))
	ships.append(s)

func _add_gun(root: Node3D, local: Vector3, ship: Dictionary) -> Dictionary:
	var mount := EnvTarget.new()
	mount.team = team
	mount.max_hp = 380.0
	mount.hp = mount.max_hp
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(9, 6, 9)
	shape.shape = box
	mount.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(7, 3.5, 7)
	mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.24, 0.26)
	mat.roughness = 0.7
	mesh.material_override = mat
	mount.add_child(mesh)
	for side in [-1.0, 1.0]:
		var barrel := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.35
		cm.bottom_radius = 0.45
		cm.height = 9.0
		barrel.mesh = cm
		barrel.material_override = mat
		barrel.rotation.x = deg_to_rad(-60.0)
		barrel.position = Vector3(side * 1.3, 3.0, -3.0)
		mount.add_child(barrel)
	root.add_child(mount)
	mount.position = local
	var g := {"mount": mount, "target": null, "cool": 0.0, "retarget": _rng.randf() * 0.5, "burst": 0.0}
	mount.hurt.connect(func(amount, source, kind): _hit_feedback(mount, _impact_point(mount, source), kind, amount))
	return g

# ---- damage feedback
## Where the shot landed: the shooter's own last beam if it hit this piece, else the point of the box facing it.
func _impact_point(piece: Node3D, source: Node3D) -> Vector3:
	if is_instance_valid(source):
		var lb = source.get("last_beam")
		if lb is Dictionary and lb.get("collider") == piece and lb.has("point"): return lb.point
		for c in piece.get_children():
			if c is CollisionShape3D and c.shape is BoxShape3D:
				var half: Vector3 = (c.shape as BoxShape3D).size * 0.5
				var local: Vector3 = c.to_local(source.global_position)
				return c.to_global(local.clamp(-half, half))
		return piece.global_position
	return piece.global_position + Vector3.UP * 10.0

func _hit_feedback(piece: Node3D, at: Vector3, kind: int, amount: float) -> void:
	var parent: Node = env.tb.projectiles
	match kind:
		Damage.Type.VULCAN:
			FX.hit_spark(parent, at, 0.5)
		Damage.Type.SABER:
			FX.hit_spark(parent, at, 1.4)
			FX.armor_hit(parent, at, Vector3.UP, 7.0)
			_scorch(piece, at, 9.0, 10.0)
		Damage.Type.FUNNEL, Damage.Type.RAM:
			FX.missile_explosion(parent, at, "std", true, 22.0)
			Audio.play_explosion(at)
			_attach_fire(piece, at, 0.9)
		_: # BEAM / BEAM_CANNON: the hull glows where it was cut, molten sparks fly
			FX.beam_impact(parent, at)
			FX.hit_spark(parent, at, 0.9)
			_scorch(piece, at, 5.0 + amount * 0.02, 14.0)
			if amount > 60.0 and _rng.randf() < 0.18:
				get_tree().create_timer(_rng.randf_range(0.2, 0.7), false).timeout.connect(func():
					FX.explosion(parent, at + Vector3.UP * 3.0, 0.9)
					Audio.play_explosion(at)
					_attach_fire(piece, at, 0.6))

## A glowing, cooling melt mark on the hull.
func _scorch(piece: Node3D, at: Vector3, size: float, life: float) -> void:
	var s := Sprite3D.new()
	s.texture = glow_tex()
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.pixel_size = size / 64.0
	s.modulate = Color(1.6, 0.75, 0.3)
	s.shaded = false
	s.no_depth_test = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	piece.add_child(s)
	s.global_position = at
	var t := s.create_tween()
	t.tween_property(s, "modulate", Color(0.5, 0.12, 0.04, 0.8), life * 0.4)
	t.tween_property(s, "modulate", Color(0.05, 0.04, 0.04, 0.0), life * 0.6)
	t.tween_callback(s.queue_free)

## A fire that stays on the ship where a missile or a secondary blast struck.
func _attach_fire(piece: Node3D, at: Vector3, size: float) -> void:
	var ship := _ship_of(piece)
	if ship.is_empty() or ship.fires.size() >= 7: return
	var root: Node3D = ship.root
	var fire := Node3D.new()
	root.add_child(fire)
	fire.global_position = at
	var flames: GPUParticles3D = env._puffs(int(36 * size), 1.1, 6.0 * size, Vector3(0, 10.0, 0), 4.0 * size, 9.0 * size, Color(1.0, 0.5, 0.15, 0.9), 0.0, 0.0, true)
	flames.one_shot = false
	fire.add_child(flames)
	var smoke: GPUParticles3D = env._puffs(int(22 * size), 9.0, 5.0 * size, Vector3(0, 16.0, 0), 10.0 * size, 40.0 * size, Color(0.07, 0.065, 0.06, 0.7), 0.0)
	smoke.one_shot = false
	fire.add_child(smoke)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.2)
	light.omni_range = 90.0 * size
	light.light_energy = 2.5
	fire.add_child(light)
	ship.fires.append({"node": fire, "light": light})

func _ship_of(piece: Node) -> Dictionary:
	for s in ships:
		if piece == s.hull or piece.get_parent() == s.root or piece == s.root: return s
	return {}

func _ship_hurt(amount: float, source: Node3D, kind: int, s: Dictionary) -> void:
	var hull: EnvTarget = s.hull
	_hit_feedback(hull, _impact_point(hull, source), kind, amount)
	var frac := hull.hp / hull.max_hp
	var stage := 0 if frac > 0.7 else (1 if frac > 0.4 else (2 if frac > 0.15 else (3 if frac > 0.0 else 4)))
	while s.stage < stage:
		s.stage += 1
		_ship_stage(s, source)

func _ship_stage(s: Dictionary, source: Node3D) -> void:
	var root: Node3D = s.root
	var len_m := Ship.LENGTH * float(s.scale)
	var deck := func(z: float) -> Vector3: return root.to_global(Vector3(_rng.randf_range(-8, 8), 22.0, z * Ship.LENGTH))
	match s.stage:
		1: # smoke from a hit compartment
			_attach_fire(s.hull, deck.call(_rng.randf_range(-0.3, 0.3)), 0.7)
		2: # fires spread, one gun mount knocked out
			for i in 2: _attach_fire(s.hull, deck.call(_rng.randf_range(-0.4, 0.4)), 1.0)
			if not s.guns.is_empty(): (s.guns[0].mount as EnvTarget).alive = false
			_notify("ship_burn", "联邦舰船起火", "舰体多处起火，防空火力下降")
		3: # magazine cook-offs, starts to list
			s.next_secondary = 0.5
			s.list = deg_to_rad(_rng.randf_range(4.0, 7.0)) * (1.0 if _rng.randf() < 0.5 else -1.0)
		4: # breaks up and sinks
			s.dead = true
			for i in 4:
				get_tree().create_timer(i * 0.45, false).timeout.connect(func():
					var at: Vector3 = deck.call(_rng.randf_range(-0.45, 0.45))
					FX.explosion(env.tb.projectiles, at, 3.2 + i)
					Audio.play_explosion(at))
			for g in s.guns: (g.mount as EnvTarget).alive = false
			env.oil_fire(Vector3(root.global_position.x, 0.0, root.global_position.z), len_m * 0.45, 70.0)
			_notify("ship_sunk", "联邦舰船被击沉", "%s 击毁一艘联邦舰" % (source.display_name if source is FlightBody else "未知"))

func _notify(key: String, title: String, detail: String) -> void:
	var hud = env.tb.hud
	if hud != null and hud.get("notify") != null: hud.notify.push_mission(key, title, detail, 3.0)

## A round that ended near the flotilla (env: every missile leaving the tree).
func blast(at: Vector3, radius: float, damage: float, source) -> void:
	for s in ships:
		var hull: EnvTarget = s.hull
		if not hull.alive: continue
		var local := hull.to_local(at)
		var half: Vector3 = (s.box as BoxShape3D).size * 0.5 + Vector3.ONE * radius
		if absf(local.x) < half.x and absf(local.y - 8.0) < half.y and absf(local.z) < half.z:
			hull.take_damage(damage, source if source is Node3D else null, Damage.Type.FUNNEL)
	for b in boats:
		if b.target.alive and b.target.global_position.distance_to(at) < radius + 10.0:
			b.target.take_damage(damage, source if source is Node3D else null, Damage.Type.FUNNEL)

# ================================================================ boats
func _add_boat(at: Vector3, yaw: float) -> void:
	var t := EnvTarget.new()
	t.civilian = true
	t.max_hp = 60.0
	t.hp = 60.0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5, 5, 14)
	shape.shape = box
	t.add_child(shape)
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.16, 0.18, 0.2)
	for part in [[Vector3(4, 2, 13), Vector3(0, 0.6, 0)], [Vector3(3, 2.4, 3.5), Vector3(0, 2.6, 2.5)]]:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		m.mesh = bm
		m.material_override = hull_mat
		m.position = part[1]
		t.add_child(m)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.78, 0.45)
	lamp.omni_range = 45.0
	lamp.light_energy = 2.0
	lamp.position = Vector3(0, 5.5, -2.0)
	t.add_child(lamp)
	var glow := Sprite3D.new() # visible as a warm point from kilometres away
	glow.texture = glow_tex()
	glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	glow.pixel_size = 10.0 / 64.0
	glow.modulate = Color(2.2, 1.5, 0.7)
	glow.shaded = false
	glow.fixed_size = false
	glow.position = lamp.position
	t.add_child(glow)
	add_child(t)
	t.position = at
	t.rotation.y = yaw
	t.add_to_group(&"cockpit_ship_contacts")
	t.set_meta(&"contact_name", "民船")
	var b := {"target": t, "phase": _rng.randf() * TAU, "lamp": lamp, "glow": glow, "sunk": false}
	t.hurt.connect(func(amount, source, kind):
		_hit_feedback(t, _impact_point(t, source), kind, amount)
		if not t.alive and not b.sunk:
			b.sunk = true
			lamp.visible = false
			glow.visible = false
			env.oil_fire(t.global_position * Vector3(1, 0, 1), 10.0, 30.0)
			if source == env.tb.player: _notify("civilian", "误伤民船", "一艘渔船被击沉 —— 这片海上还有平民"))
	boats.append(b)

# ================================================================ resupply
func _build_supply(federation_player: bool) -> void:
	if federation_player:
		supply_point = (ships[0].root as Node3D).global_position
		return
	# Mafty side: a surfaced submarine behind the player's start (primitive stand-in model).
	supply_point = Vector3(5600.0, 0.0, 4600.0)
	add_submarine(self, supply_point)

static func add_submarine(parent: Node, at: Vector3) -> void:
	var sub := Node3D.new()
	sub.name = "MaftySubmarine"
	parent.add_child(sub)
	sub.position = at
	sub.rotation.y = deg_to_rad(-30.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.1, 0.11)
	mat.roughness = 0.45
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 7.0
	cap.height = 110.0
	body.mesh = cap
	body.material_override = mat
	body.rotation.x = PI * 0.5
	body.position.y = -2.5
	sub.add_child(body)
	var sail := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(4.5, 9.0, 16.0)
	sail.mesh = bm
	sail.material_override = mat
	sail.position = Vector3(0, 7.0, -14.0)
	sub.add_child(sail)
	var beacon := OmniLight3D.new()
	beacon.light_color = Color(0.4, 1.0, 0.55)
	beacon.omni_range = 120.0
	beacon.position = Vector3(0, 13.0, -14.0)
	sub.add_child(beacon)
	var t := beacon.create_tween().set_loops()
	t.tween_property(beacon, "light_energy", 3.0, 0.15)
	t.tween_property(beacon, "light_energy", 0.0, 0.85)

func _tick_supply(delta: float) -> void:
	var p: Node3D = env.tb.player
	supply_cooldown = maxf(supply_cooldown - delta, 0.0)
	if not is_instance_valid(p) or not p.alive or supply_cooldown > 0.0 or env.replaying():
		supply_progress = 0.0
		return
	var flat := Vector2(p.global_position.x - supply_point.x, p.global_position.z - supply_point.z).length()
	if flat < SUPPLY_R and p.global_position.y < 260.0 and p.velocity.length() < 160.0:
		supply_progress += delta
		if supply_progress >= SUPPLY_HOLD_S:
			supply_progress = 0.0
			supply_cooldown = SUPPLY_COOLDOWN_S
			if p.has_method("rearm"): p.rearm()
			else: p.hp = p.max_hp
			_notify("resupply", "补给完成", "弹药、浮游导弹与机体已补满；%d 秒后可再次补给" % int(SUPPLY_COOLDOWN_S))
	else: supply_progress = 0.0

# ================================================================ AA, star shells
func _build_tracers() -> void:
	_tracer_mm = MultiMesh.new()
	_tracer_mm.transform_format = MultiMesh.TRANSFORM_3D
	_tracer_mm.instance_count = TRACER_MAX
	_tracer_mm.visible_instance_count = 0
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.7, 22.0)
	_tracer_mm.mesh = bm
	var inst := MultiMeshInstance3D.new()
	inst.name = "AATracers"
	inst.multimesh = _tracer_mm
	inst.material_override = FX._additive(Color(1.0, 0.62, 0.25), 4.0)
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.custom_aabb = AABB(Vector3(-60000, -1000, -60000), Vector3(120000, 12000, 120000))
	add_child(inst)

func _hostiles() -> Array:
	var out := []
	for u in env.units():
		if is_instance_valid(u) and u.alive and u.team != team: out.append(u)
	return out

func _physics_process(delta: float) -> void:
	_clock += delta
	var foes := _hostiles()
	for s in ships: _tick_ship(s, foes, delta)
	_tick_rounds()
	_tick_tracers(delta)
	_tick_shells(foes, delta)
	_tick_supply(delta)
	for b in boats:
		if b.sunk:
			b.target.position.y = move_toward(b.target.position.y, -8.0, delta * 0.8)
		else:
			b.target.position.y = sin(_clock * 0.9 + b.phase) * 0.5
			b.target.rotation.z = sin(_clock * 0.7 + b.phase) * 0.05

func _tick_ship(s: Dictionary, foes: Array, delta: float) -> void:
	var root: Node3D = s.root
	if s.has("goal") and not s.dead: # reinforcement under way, ~18 m/s
		var to: Vector3 = (s.goal - root.position) * Vector3(1, 0, 1)
		if to.length() > 30.0: root.position += to.normalized() * minf(18.0 * delta, to.length())
		else: s.erase("goal")
	root.position.y = sin(_clock * 0.35 + root.position.x) * 0.6 - s.sink
	root.rotation.z = move_toward(root.rotation.z, s.list, delta * 0.02) + sin(_clock * 0.3 + root.position.z) * 0.004
	if s.dead:
		s.sink = minf(s.sink + delta * 0.45, 60.0)
		root.rotation.x = move_toward(root.rotation.x, deg_to_rad(9.0), delta * 0.004)
		if s.sink >= 60.0: root.visible = false
		return
	if s.stage >= 3:
		s.next_secondary -= delta
		if s.next_secondary <= 0.0:
			s.next_secondary = _rng.randf_range(2.0, 5.0)
			var at := root.to_global(Vector3(_rng.randf_range(-10, 10), 24.0, _rng.randf_range(-0.4, 0.4) * Ship.LENGTH))
			FX.explosion(env.tb.projectiles, at, 1.6)
			Audio.play_explosion(at)
	for f in s.fires: (f.light as OmniLight3D).light_energy = _rng.randf_range(1.8, 3.2)
	for g in s.guns: _tick_gun(g, foes, delta, s.stage)

func _tick_gun(g: Dictionary, foes: Array, delta: float, stage: int) -> void:
	var mount: EnvTarget = g.mount
	if not mount.alive: return
	g.retarget -= delta
	if g.retarget <= 0.0:
		g.retarget = 0.5
		g.target = null
		var best := AA_RANGE
		for u in foes:
			var d: float = mount.global_position.distance_to(u.global_position)
			if d < best and not SmokeScreen.blocks(mount.global_position + Vector3.UP * 4.0, u.global_position):
				best = d
				g.target = u
	var t = g.target
	if t == null or not is_instance_valid(t) or not t.alive: return
	g.cool -= delta
	if g.cool > 0.0: return
	g.cool = 0.07 if stage < 2 else 0.14
	var from := mount.global_position + Vector3.UP * 4.0
	var dist: float = from.distance_to(t.global_position)
	var lead: Vector3 = t.global_position + t.velocity * (dist / TRACER_SPEED)
	var spread: float = 0.012 + 0.025 * (t.velocity.length() / 500.0)
	var dir: Vector3 = (lead - from).normalized()
	dir = (dir + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * spread).normalized()
	if _tracers.size() < TRACER_MAX: _tracers.append([from, dir * TRACER_SPEED, minf(dist / TRACER_SPEED + 0.6, 2.6)])
	if env.replaying(): return
	var p_hit: float = clampf(0.28 * (1.0 - dist / AA_RANGE) * (1.0 - t.velocity.length() / 700.0), 0.0, 0.25)
	if _rng.randf() < p_hit:
		t.take_damage(14.0, mount, Damage.Type.VULCAN)
	if _rng.randf() < 0.05: # flak bursts bracketing the target
		FX.missile_explosion(env.tb.projectiles, t.global_position + Vector3(_rng.randf_range(-60, 60), _rng.randf_range(-40, 40), _rng.randf_range(-60, 60)), "std", false, AA_BURST_R) # 12-21 user: the missile blast, much smaller

func _tick_rounds() -> void:
	for i in range(rounds.size() - 1, -1, -1):
		var m = rounds[i]
		if not is_instance_valid(m) or not m.is_inside_tree():
			rounds.remove_at(i)
			continue
		if m.global_position.y > 60.0: continue
		for s in ships:
			var hull: EnvTarget = s.hull
			if not hull.alive: continue
			var local: Vector3 = hull.to_local(m.global_position)
			var half: Vector3 = (s.box as BoxShape3D).size * 0.5
			if absf(local.x) < half.x and absf(local.y - 8.0) < half.y and absf(local.z) < half.z:
				m.set_meta(&"ship_hit", true)
				hull.take_damage(220.0, m.shooter if is_instance_valid(m.shooter) else null, Damage.Type.FUNNEL)
				m._detonate(true, null, false, true)
				rounds.remove_at(i)
				break

func _tick_tracers(delta: float) -> void:
	var n := 0
	for i in range(_tracers.size() - 1, -1, -1):
		var tr: Array = _tracers[i]
		tr[0] += tr[1] * delta
		tr[2] -= delta
		if tr[2] <= 0.0: _tracers.remove_at(i)
	for tr in _tracers:
		var vel: Vector3 = tr[1]
		_tracer_mm.set_instance_transform(n, Transform3D(Basis.looking_at(vel, Vector3.UP if absf(vel.normalized().y) < 0.98 else Vector3.RIGHT), tr[0]))
		n += 1
	_tracer_mm.visible_instance_count = n

func _tick_shells(foes: Array, delta: float) -> void:
	_next_shell -= delta
	if _next_shell <= 0.0 and not ships.is_empty():
		_next_shell = _rng.randf_range(20.0, 34.0) * float(env.story.p.shell_scale)
		var near: Node3D = null
		for u in foes:
			if u.global_position.distance_to((ships[0].root as Node3D).global_position) < 6000.0: near = u; break
		if near != null: _fire_shell(near.global_position + Vector3(_rng.randf_range(-250, 250), _rng.randf_range(250, 450), _rng.randf_range(-250, 250)))
	for i in range(shells.size() - 1, -1, -1):
		var sh: Dictionary = shells[i]
		sh.life -= delta
		var node: Node3D = sh.node
		node.global_position += Vector3.DOWN * 5.0 * delta
		(sh.light as OmniLight3D).light_energy = (3.6 + _rng.randf_range(-0.4, 0.4)) * clampf(sh.life / 4.0, 0.0, 1.0)
		for u in foes:
			if u.global_position.distance_to(node.global_position) < 1500.0: env.light_up(u, 0.5)
		if sh.life <= 0.0:
			node.queue_free()
			shells.remove_at(i)

## Star shell: a parachute flare hanging over the fight, lighting it (and the units in it) for half a minute.
func _fire_shell(at: Vector3) -> void:
	var node := Node3D.new()
	add_child(node)
	node.global_position = at
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.93, 0.78)
	light.omni_range = 1700.0
	light.omni_attenuation = 0.8
	light.shadow_enabled = false
	node.add_child(light)
	var flare := Sprite3D.new()
	flare.texture = glow_tex()
	flare.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	flare.pixel_size = 18.0 / 64.0
	flare.modulate = Color(4.0, 3.6, 3.0)
	flare.shaded = false
	node.add_child(flare)
	var smoke: GPUParticles3D = env._puffs(18, 6.0, 2.0, Vector3(0, 2.0, 0), 6.0, 16.0, Color(0.5, 0.5, 0.52, 0.35), 0.0)
	smoke.one_shot = false
	node.add_child(smoke)
	shells.append({"node": node, "light": light, "life": 30.0})
