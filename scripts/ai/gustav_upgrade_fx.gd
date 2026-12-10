extends RefCounted
## GUS-ART-001: Gustav upgrade shooting & flare SpriteFrames FX helper.
## Only invoked by GustavTestAI in the Simulation testbed; base BanditAI / FlightBody untouched.
const FX_DIR := "res://assets/models/gustav_upgrade/fx/"
static var _frames_cache := {}

static func _frames(name: String) -> SpriteFrames:
	if not _frames_cache.has(name):
		var path := FX_DIR + name + ".tres"
		_frames_cache[name] = load(path) if ResourceLoader.exists(path) else null
	return _frames_cache[name]

static func _make_sprite(name: String, pixel_size: float, billboard := true) -> AnimatedSprite3D:
	var sf := _frames(name)
	if sf == null: return null
	var sp := AnimatedSprite3D.new()
	sp.sprite_frames = sf
	sp.pixel_size = pixel_size
	sp.shaded = false
	sp.double_sided = true
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED if billboard else BaseMaterial3D.BILLBOARD_DISABLED
	sp.render_priority = 2
	return sp

static func _spawn_oneshot(parent: Node, name: String, at: Vector3, pixel_size: float, life: float) -> void:
	if parent == null or not is_instance_valid(parent): return
	var sp := _make_sprite(name, pixel_size, true)
	if sp == null: return
	sp.top_level = true
	parent.add_child(sp)
	sp.global_position = at
	sp.play("default")
	var tw := sp.create_tween()
	tw.tween_interval(life)
	tw.tween_callback(sp.queue_free)

## Attach a dual-crossed axial SpriteFrames plane along a projectile's flight axis (+X = forward).
static func _attach_axial(host: Node3D, name: String, dir: Vector3, length_m: float, width_m: float, life: float) -> void:
	if host == null or not is_instance_valid(host): return
	var sf := _frames(name)
	if sf == null: return
	var d := dir.normalized()
	if d.length_squared() < 0.001: return
	var ref_up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := d.cross(ref_up).normalized()
	var up_v := side.cross(d).normalized()
	var holder := Node3D.new()
	holder.name = "GustavFx_" + name
	host.add_child(holder)
	# +X aligns with projectile direction d (artist spec: horizontal axis = trajectory axis).
	holder.global_basis = Basis(d, up_v, side).orthonormalized()
	var px_x := length_m / 160.0
	var px_y := width_m / 160.0
	for angle in [0.0, PI * 0.5]:
		var sp := _make_sprite(name, 1.0, false)
		if sp == null: continue
		sp.scale = Vector3(px_x, px_y, 1.0)
		sp.rotation.x = angle
		holder.add_child(sp)
		sp.play("default")
	if life > 0.0:
		var tw := holder.create_tween()
		tw.tween_interval(life)
		tw.tween_callback(holder.queue_free)

static func rifle_flash(parent: Node, at: Vector3) -> void:
	_spawn_oneshot(parent, "rifle_flash", at, 5.5 / 160.0, 0.16)

static func vulcan_flash(parent: Node, at: Vector3) -> void:
	_spawn_oneshot(parent, "vulcan_flash", at, 3.2 / 160.0, 0.14)

static func beam_impact(parent: Node, at: Vector3) -> void:
	_spawn_oneshot(parent, "beam_impact", at, 7.5 / 160.0, 0.24)

static func attach_rifle_beam(proj: Node3D, dir: Vector3) -> void:
	_attach_axial(proj, "rifle_beam", dir, 26.0, preload("res://scripts/data/sim_tuning.gd").f("gustav.beam_width_m", 9.0), 0.0) # 12-09 user: 9 m (was 4.5); 12-10 tunable

static func attach_vulcan_tracer(proj: Node3D, dir: Vector3) -> void:
	_attach_axial(proj, "vulcan_tracer", dir, 14.0, 2.2, 0.0)

static func attach_flare_fx(flare: Node3D, burn_s := 2.2, ember_s := 0.8) -> void:
	if flare == null or not is_instance_valid(flare): return
	var sp := _make_sprite("flare_burn", 4.5 / 160.0, true)
	if sp == null: return
	flare.add_child(sp)
	sp.play("default")
	var ember_sf := _frames("flare_ember")
	if ember_sf != null:
		var tw := sp.create_tween()
		tw.tween_interval(burn_s)
		tw.tween_callback(func():
			if is_instance_valid(sp):
				sp.sprite_frames = ember_sf
				sp.play("default")
		)
		tw.tween_interval(ember_s)
		tw.tween_callback(func():
			if is_instance_valid(sp): sp.queue_free()
		)
