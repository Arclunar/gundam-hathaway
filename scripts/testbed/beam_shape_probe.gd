extends Node
## E4/E11 beam body shape on screen, rendered in an isolated black SubViewport (1920x1080).
## E4: brightness centreline of a frozen beam vs the straight projected axis (perspective keeps 3D lines straight).
## E11: visible width (lum > VIS) of a normal vs full-charge beam at 150 m / 500 m side views and in 1P.
const XiBeam = preload("res://scripts/simulation/xi_beam.gd")
const MAX_DEV_PX := 3.0
const VIS := 0.08
const OUT := "res://work/beam_shape/"
var checks := 0
var failures := 0
var vp: SubViewport
var cam: Camera3D
var shooter: Node3D

func _check(ok: bool, message: String) -> void:
	if ok: checks += 1
	else: failures += 1
	print("BEAM_SHAPE ", "PASS " if ok else "FAIL ", message)

func run() -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	vp = SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	shooter = Node3D.new()
	vp.add_child(shooter)
	cam = Camera3D.new()
	cam.far = 10000.0
	cam.fov = 70.0
	vp.add_child(cam)
	cam.current = true
	# --- E4: 3P-like (rifle low-left of the eye, beam runs to the centre) and 1P.
	for view in ["3p", "1p"]:
		_view(view == "1p")
		var fx := _beam(1.0, view == "1p")
		var img := await _grab("e4_%s" % view)
		var a := cam.unproject_position(Vector3(0, 0, -40.0))
		var b := cam.unproject_position(Vector3(0, 0, -2500.0))
		var dev := _deviation(img, a, b)
		print("E4 ", view, " axis_px ", a, " -> ", b, " max_dev_px=", dev)
		_check(dev <= MAX_DEV_PX, "E4 %s: beam centreline stays on the projected axis (max %.1f px)" % [view, dev])
		fx.free()
	# --- E4b: miss (full 3 km) and hit (600 m, impact flash) captures in both views; the tip must fade, not cut.
	for view in ["3p", "1p"]:
		for hit in [false, true]:
			_view(view == "1p")
			Settings.first_person = view == "1p"
			var end := 600.0 if hit else XiBeam.RANGE
			var fx: Node3D = XiBeam.spawn(vp, shooter, Vector3.ZERO, Vector3.FORWARD, Vector3.FORWARD * end, hit, 1.0)
			fx._process(0.05) # real per-frame path once (impact sprites, root fade), then frozen
			fx.set_process(false)
			var img := await _grab("e4b_%s_%s" % [view, "hit" if hit else "miss"])
			if hit:
				# brightness just before the end vs 40 m before it, sampled on the axis (impact sprite hidden)
				fx._impact[0].visible = false
				fx._impact[1].visible = false
				img = await _grab("e4b_%s_hit_nosprite" % view)
				var near_end := img.get_pixelv(Vector2i(cam.unproject_position(Vector3(0, 0, -end + 2.0)))).get_luminance()
				var before := img.get_pixelv(Vector2i(cam.unproject_position(Vector3(0, 0, -end + 60.0)))).get_luminance()
				print("E4b ", view, " hit tip lum ", near_end, " vs 60 m before ", before)
				_check(near_end < before * 0.5, "E4b %s: hit beam fades into its end, no hard cut (%.2f vs %.2f)" % [view, near_end, before])
			fx.free()
	Settings.first_person = false
	# --- E11
	for d in [150.0, 500.0]:
		var w := []
		for mult in [1.0, 2.5]:
			cam.global_position = Vector3(d, 0, -800)
			cam.look_at(Vector3(0, 0, -800), Vector3.UP)
			var fx := _beam(mult, false)
			var img := await _grab("e11_side%d_x%.1f" % [d, mult])
			w.append(_col_width(img, img.get_width() / 2))
			fx.free()
		print("E11 side ", d, " m: normal ", w[0], " px, charge ", w[1], " px")
		_check(w[0] > 0 and w[1] >= 2 * w[0], "E11 side %d m: full charge >= 2x visible width (%d -> %d px)" % [d, w[0], w[1]])
	var w1 := []
	for mult in [1.0, 2.5]:
		_view(true)
		var fx := _beam(mult, true)
		var img := await _grab("e11_1p_x%.1f" % mult)
		w1.append(_col_width(img, int(cam.unproject_position(Vector3(0, 0, -150.0)).x)))
		fx.free()
	print("E11 1P @150 m: normal ", w1[0], " px, charge ", w1[1], " px")
	_check(w1[0] > 0 and w1[1] >= 2 * w1[0], "E11 1P @150 m: full charge >= 2x visible width (%d -> %d px)" % [w1[0], w1[1]])
	vp.queue_free()
	return failures

func _view(first_person: bool) -> void:
	cam.global_position = Vector3(2.0, 1.2, 3.0) if first_person else Vector3(9.0, 5.0, 22.0)
	cam.look_at(Vector3(0, 0, -2000), Vector3.UP)

func _beam(width_mult: float, first_person: bool) -> Node3D:
	var fx: Node3D = XiBeam.spawn(vp, shooter, Vector3.ZERO, Vector3.FORWARD, Vector3.FORWARD * 3000.0, false, width_mult)
	fx.set_process(false) # frozen at full strength
	fx._flash.visible = false
	fx._beam.set_instance_shader_parameter("age", 0.05)
	XiBeam._shared_material().set_shader_parameter("root_fade_m", 8.0 if first_person else 4.0)
	return fx

func _grab(name: String) -> Image:
	for i in 3: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(OUT + name + ".png")
	return img

## Visible run (lum > VIS) down column x (beams in these views run mostly horizontally).
func _col_width(img: Image, x: int) -> int:
	x = clampi(x, 0, img.get_width() - 1)
	var n := 0
	for y in img.get_height():
		if img.get_pixel(x, y).get_luminance() > VIS: n += 1
	return n

## Max offset (px) of the brightness centroid from the projected axis, measured across the beam
## (perpendicular to the screen-space axis) at points 30 m .. 1500 m along it.
func _deviation(img: Image, a: Vector2, b: Vector2) -> float:
	var dir := (b - a).normalized()
	var n := Vector2(-dir.y, dir.x)
	var worst := 0.0
	for dist in [30.0, 45.0, 70.0, 100.0, 150.0, 220.0, 330.0, 500.0, 750.0, 1100.0, 1500.0]:
		var p := cam.unproject_position(Vector3(0, 0, -dist))
		var sw := 0.0
		var sk := 0.0
		for k in range(-150, 151):
			var q := p + n * k
			if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height(): continue
			var l := maxf(img.get_pixelv(Vector2i(q)).get_luminance() - VIS, 0.0)
			sw += l
			sk += l * k
		if sw > 1.0: worst = maxf(worst, absf(sk / sw))
	return worst
