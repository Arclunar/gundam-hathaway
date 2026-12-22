extends SceneTree
## Bakes the street furniture of the coastal city (cars, trees, palms, lamps, signals, bus shelters ...) into
## assets/models/coastal_city/props/*.res, plus the leaf / frond textures. All generated here, no downloads.
## Vertex data for shaders/immersive_city_props.gdshader: COLOR = linear albedo, UV = (roughness, metallic),
## UV2 = (paint mask, light kind: 1 street lamp, 2 red / 3 green signal, 4 car or bus light, 5 shop panel).
## Run: godot --headless --path . --script res://tools/bake_city_props.gd
const OUT := "res://assets/models/coastal_city/props/"
var st: SurfaceTool
var rng := RandomNumberGenerator.new()

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	rng.seed = 5
	_save("car", _car()); _save("van", _van()); _save("bus", _bus())
	_save("lamp", _lamp()); _save("signal", _signal()); _save("shelter", _shelter()); _save("clutter", _clutter())
	_save("tree", _tree()); _save("palm", _palm()); _save("tree_far", _tree_far())
	ResourceSaver.save(_leaves(), OUT + "leaves.res", ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(_frond(), OUT + "frond.res", ResourceSaver.FLAG_COMPRESS)
	quit()

func _begin() -> void:
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

func _end(normals := true) -> ArrayMesh:
	st.index()
	if normals: st.generate_normals()
	return st.commit()

func _save(n: String, m: ArrayMesh) -> void:
	ResourceSaver.save(m, OUT + n + ".res", ResourceSaver.FLAG_COMPRESS)
	print("%s: %d tris %s" % [n, m.surface_get_array_index_len(0) / 3, m.get_aabb().size])

# look = [Color, roughness, metallic, paint, light]
const PAINT := [Color(0.5, 0.5, 0.5), 0.28, 0.45, 1.0, 0.0]
const GLASS := [Color(0.012, 0.016, 0.02), 0.06, 0.2, 0.0, 0.0]
const RUBBER := [Color(0.012, 0.012, 0.013), 0.85, 0.0, 0.0, 0.0]
const CHROME := [Color(0.45, 0.46, 0.48), 0.25, 0.9, 0.0, 0.0]
const TRIM := [Color(0.02, 0.02, 0.022), 0.6, 0.0, 0.0, 0.0]
const HEAD := [Color(1.0, 0.93, 0.8), 0.2, 0.0, 0.0, 4.0]
const TAIL := [Color(1.0, 0.03, 0.015), 0.2, 0.0, 0.0, 4.0]
const STEEL := [Color(0.09, 0.095, 0.10), 0.45, 0.6, 0.0, 0.0]
const PALE := [Color(0.42, 0.43, 0.44), 0.4, 0.5, 0.0, 0.0]

func _tri(a: Vector3, b: Vector3, c: Vector3, centre: Vector3, look: Array, group: int) -> void:
	if (a - c).cross(a - b).dot((a + b + c) / 3.0 - centre) < 0.0:
		var t := b; b = c; c = t
	for v in [a, b, c]:
		st.set_smooth_group(group)
		st.set_color(look[0])
		st.set_uv(Vector2(look[1], look[2]))
		st.set_uv2(Vector2(look[3], look[4]))
		st.add_vertex(v)
const FLAT := 0xffffffff

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, centre: Vector3, look: Array, group := FLAT) -> void:
	_tri(a, b, c, centre, look, group)
	_tri(a, c, d, centre, look, group)

func _box(at: Vector3, size: Vector3, look: Array, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	for ax in 3:
		for s in [-1.0, 1.0]:
			var n := Vector3.ZERO; n[ax] = s
			var u := Vector3.ZERO; u[(ax + 1) % 3] = 1.0
			var v := Vector3.ZERO; v[(ax + 2) % 3] = 1.0
			_quad(at + basis * ((n - u - v) * h), at + basis * ((n + u - v) * h), at + basis * ((n + u + v) * h), at + basis * ((n - u + v) * h), at, look)

func _tube(points: Array, radii: Array, sides: int, look: Array, group := 1) -> void:
	for i in points.size() - 1:
		var d: Vector3 = (points[i + 1] - points[i]).normalized()
		var u := d.cross(Vector3.RIGHT if absf(d.x) < 0.8 else Vector3.UP).normalized()
		var v := d.cross(u)
		var mid: Vector3 = (points[i] + points[i + 1]) * 0.5
		for k in sides:
			var e0 := u * cos(TAU * k / sides) + v * sin(TAU * k / sides)
			var e1 := u * cos(TAU * (k + 1) / sides) + v * sin(TAU * (k + 1) / sides)
			_quad(points[i] + e0 * radii[i], points[i] + e1 * radii[i], points[i + 1] + e1 * radii[i + 1], points[i + 1] + e0 * radii[i + 1], mid, look, group)

func _wheel(x: float, z: float, r: float) -> void:
	var s := signf(x)
	var c := Vector3(x, r, z)
	for k in 12:
		var a := Vector3(0, cos(TAU * k / 12), sin(TAU * k / 12))
		var b := Vector3(0, cos(TAU * (k + 1) / 12), sin(TAU * (k + 1) / 12))
		var o := Vector3(s * 0.02, 0, 0)
		_quad(c + a * r - o * 9.0, c + b * r - o * 9.0, c + b * r + o, c + a * r + o, c, RUBBER, 2)
		_quad(c + a * r + o, c + b * r + o, c + b * r * 0.66 + o * 1.5, c + a * r * 0.66 + o * 1.5, c, RUBBER)
		_tri(c + a * r * 0.66 + o * 1.2, c + b * r * 0.66 + o * 1.2, c + o * 1.6, c, CHROME if k % 2 == 0 else TRIM, FLAT)
		var arch := Vector3(s * (absf(x) - 0.03), r + 0.03, z) # dark arch disc behind the tyre
		_tri(arch + a * r * 1.18, arch + b * r * 1.18, arch, c - o * 20.0, TRIM, FLAT)

## Skin over cross-sections along z. Each section: [z, [[half width, y] from bottom to top]]; looks per segment.
func _loft(sections: Array, look_of: Callable, group: int, cap := true) -> void:
	for i in sections.size() - 1:
		var a: Array = sections[i][1]
		var b: Array = sections[i + 1][1]
		var za: float = sections[i][0]
		var zb: float = sections[i + 1][0]
		var centre := Vector3(0, (a[0][1] + a[-1][1] + b[0][1] + b[-1][1]) * 0.25, (za + zb) * 0.5)
		for k in a.size() - 1:
			for s in [-1.0, 1.0]:
				_quad(Vector3(s * a[k][0], a[k][1], za), Vector3(s * a[k + 1][0], a[k + 1][1], za), Vector3(s * b[k + 1][0], b[k + 1][1], zb), Vector3(s * b[k][0], b[k][1], zb), centre, look_of.call(i, k), group)
		var t := a.size() - 1
		_quad(Vector3(-a[t][0], a[t][1], za), Vector3(a[t][0], a[t][1], za), Vector3(b[t][0], b[t][1], zb), Vector3(-b[t][0], b[t][1], zb), centre, look_of.call(i, t), group)
	if not cap: return
	for e in [0, sections.size() - 1]:
		var s: Array = sections[e][1]
		var z: float = sections[e][0]
		var inside := Vector3(0, s[0][1], z + (1.0 if e == 0 else -1.0))
		for k in s.size() - 1:
			_quad(Vector3(-s[k][0], s[k][1], z), Vector3(s[k][0], s[k][1], z), Vector3(s[k + 1][0], s[k + 1][1], z), Vector3(-s[k + 1][0], s[k + 1][1], z), inside, look_of.call(-1, k), group)

func _lights(w: float, zf: float, zr: float, y: float) -> void:
	for s in [-1.0, 1.0]:
		_box(Vector3(s * w, y, zf), Vector3(0.34, 0.12, 0.10), HEAD)
		_box(Vector3(s * w, y + 0.12, zr), Vector3(0.36, 0.11, 0.08), TAIL)
	_box(Vector3(0, y - 0.04, zf - 0.01), Vector3(w * 1.2, 0.14, 0.08), TRIM)
	_box(Vector3(0, y - 0.12, zr + 0.005), Vector3(0.5, 0.12, 0.06), PALE)

func _car() -> ArrayMesh: # sedan, 4.6 m, front = +z
	_begin()
	var body := []
	for s in [[-2.30, 0.66, 0.42, 0.80], [-2.18, 0.82, 0.30, 0.95], [-1.55, 0.89, 0.24, 1.00], [-0.4, 0.91, 0.22, 0.98], [0.75, 0.91, 0.22, 0.96], [1.45, 0.88, 0.24, 0.86], [2.05, 0.82, 0.28, 0.76], [2.30, 0.66, 0.36, 0.64]]:
		var w: float = s[1]; var lo: float = s[2]; var hi: float = s[3]
		body.append([s[0], [[w * 0.92, lo], [w, lerpf(lo, hi, 0.35)], [w * 0.985, lerpf(lo, hi, 0.72)], [w * 0.90, hi], [w * 0.55, hi + 0.025]]])
	_loft(body, func(_i, k): return TRIM if k == 0 else PAINT, 1)
	var cabin := []
	for s in [[-1.78, 0.78, 0.97, 0.76, 0.99], [-1.02, 0.80, 0.98, 0.60, 1.38], [-0.25, 0.80, 0.97, 0.61, 1.45], [-0.13, 0.80, 0.97, 0.61, 1.45], [0.42, 0.80, 0.96, 0.60, 1.42], [1.28, 0.78, 0.89, 0.72, 0.91]]:
		cabin.append([s[0], [[s[1], s[2] - 0.02], [lerpf(s[1], s[3], 0.93), lerpf(s[2], s[4], 0.90)], [s[3] * 0.86, s[4]]]])
	_loft(cabin, func(i, k):
		if i == 0 or i == 4: return GLASS if k == 2 else (PAINT if k == 1 else GLASS) # rear window / windscreen
		return (TRIM if i == 2 else GLASS) if k == 0 else PAINT, 3, false)
	for x in [-0.87, 0.87]:
		for z in [-1.38, 1.38]: _wheel(x, z, 0.33)
		_box(Vector3(x * 1.13, 0.98, 0.62), Vector3(0.18, 0.12, 0.10), PAINT)
	_lights(0.60, 2.19, -2.24, 0.57)
	return _end()

func _van() -> ArrayMesh: # delivery van / jeepney size, 5.4 m
	_begin()
	var body := []
	for s in [[-2.7, 0.90, 0.40, 2.05, 0.80], [-2.55, 0.97, 0.32, 2.18, 0.86], [0.55, 0.97, 0.32, 2.18, 0.86], [1.25, 0.97, 0.32, 1.98, 0.80], [1.95, 0.95, 0.32, 1.22, 0.84], [2.55, 0.90, 0.36, 1.02, 0.80], [2.70, 0.78, 0.42, 0.88, 0.70]]:
		var belt := minf(1.18, s[3] - 0.03)
		body.append([s[0], [[s[1] * 0.95, s[2]], [s[1], s[2] + 0.22], [s[1], belt], [lerpf(s[1], s[4], 0.5), lerpf(belt, s[3], 0.88)], [s[4] * 0.92, s[3]]]])
	_loft(body, func(i, k):
		if k == 0: return TRIM
		if i == 3 and k >= 2: return GLASS
		if i == 2 and k == 2: return GLASS
		return PAINT, FLAT)
	for x in [-0.93, 0.93]:
		for z in [-1.65, 1.75]: _wheel(x, z, 0.37)
		_box(Vector3(x * 1.16, 1.32, 1.35), Vector3(0.16, 0.26, 0.10), TRIM)
	_lights(0.66, 2.64, -2.68, 0.80)
	return _end()

func _bus() -> ArrayMesh: # 10.8 m city bus, lit inside
	_begin()
	var body := []
	for s in [[-5.4, 1.16, 0.45, 2.95], [-5.25, 1.24, 0.36, 3.05], [5.2, 1.24, 0.36, 3.05], [5.4, 1.14, 0.45, 2.92]]:
		body.append([s[0], [[s[1], s[2]], [s[1], 1.25], [s[1] * 0.99, 2.45], [s[1] * 0.93, s[3]]]])
	var inside := [Color(0.95, 0.82, 0.6) * 0.045, 0.15, 0.0, 0.0, 4.0]
	_loft(body, func(i, k): return inside if k == 1 and i == 1 else (GLASS if k == 1 else PAINT), FLAT)
	for s in [-1.0, 1.0]:
		for k in 8: _box(Vector3(s * 1.235, 1.85, -4.5 + k * 1.28), Vector3(0.05, 1.2, 0.10), TRIM)
	_box(Vector3(0, 2.75, 5.36), Vector3(1.5, 0.24, 0.06), [Color(1.0, 0.5, 0.1), 0.3, 0.0, 0.0, 4.0]) # destination board
	_box(Vector3(0, 3.12, -1.5), Vector3(1.6, 0.22, 2.4), PALE)
	for x in [-1.14, 1.14]:
		for z in [-3.3, 3.4]: _wheel(x, z, 0.48)
	_lights(0.86, 5.34, -5.36, 0.78)
	return _end()

func _lamp() -> ArrayMesh: # arm toward +x
	_begin()
	_tube([Vector3.ZERO, Vector3(0, 0.9, 0), Vector3(0, 0.95, 0)], [0.17, 0.15, 0.09], 8, STEEL)
	_tube([Vector3(0, 0.95, 0), Vector3(0, 7.6, 0), Vector3(0.25, 8.5, 0), Vector3(1.0, 9.0, 0), Vector3(2.6, 9.15, 0)], [0.09, 0.065, 0.06, 0.05, 0.045], 7, STEEL)
	_box(Vector3(3.05, 9.13, 0), Vector3(1.0, 0.10, 0.34), STEEL)
	_box(Vector3(3.05, 9.065, 0), Vector3(0.8, 0.04, 0.26), [Color(1.0, 0.60, 0.27), 0.3, 0.0, 0.0, 1.0])
	_box(Vector3(0.09, 0.55, 0), Vector3(0.05, 0.4, 0.14), PALE)
	return _end()

func _signal() -> ArrayMesh: # mast arm over the road along +x, faces +z and -z
	_begin()
	_tube([Vector3.ZERO, Vector3(0, 6.2, 0)], [0.14, 0.10], 8, STEEL)
	_tube([Vector3(0, 5.9, 0), Vector3(6.5, 6.3, 0)], [0.08, 0.05], 6, STEEL)
	for x in [3.6, 6.3, 0.35]:
		var y := 6.0 if x > 1.0 else 3.2
		_box(Vector3(x, y, 0), Vector3(0.40, 1.15, 0.30), TRIM)
		for s in [-1.0, 1.0]:
			_box(Vector3(x, y + 0.34, s * 0.17), Vector3(0.24, 0.24, 0.04), [Color(1.0, 0.04, 0.02), 0.3, 0.0, 0.0, 2.0])
			_box(Vector3(x, y - 0.34, s * 0.17), Vector3(0.24, 0.24, 0.04), [Color(0.05, 1.0, 0.45), 0.3, 0.0, 0.0, 3.0])
			_box(Vector3(x, y + 0.50, s * 0.24), Vector3(0.30, 0.03, 0.18), TRIM)
	_box(Vector3(2.0, 6.45, 0), Vector3(1.9, 0.5, 0.05), [Color(0.01, 0.10, 0.055), 0.4, 0.0, 0.0, 0.0])
	return _end()

func _shelter() -> ArrayMesh: # opens toward +x (the road)
	_begin()
	for z in [-2.0, 2.0]:
		_box(Vector3(-0.7, 1.25, z), Vector3(0.09, 2.5, 0.09), PALE)
		_box(Vector3(0.7, 1.25, z), Vector3(0.09, 2.5, 0.09), PALE)
	_box(Vector3(0, 2.56, 0), Vector3(1.9, 0.12, 4.6), PALE)
	_box(Vector3(0.2, 2.49, 0), Vector3(0.12, 0.03, 3.8), [Color(0.9, 0.95, 1.0), 0.3, 0.0, 0.0, 5.0])
	_box(Vector3(-0.74, 1.3, 0), Vector3(0.03, 1.9, 3.9), GLASS)
	_box(Vector3(-0.35, 0.48, 0), Vector3(0.42, 0.06, 2.8), [Color(0.20, 0.12, 0.06), 0.6, 0.0, 0.0, 0.0])
	for z in [-1.1, 1.1]: _box(Vector3(-0.35, 0.23, z), Vector3(0.34, 0.46, 0.06), STEEL)
	_box(Vector3(0, 1.25, 2.12), Vector3(1.3, 2.0, 0.16), STEEL)
	for s in [-1.0, 1.0]: # advert panel: three colour fields
		_box(Vector3(0, 1.70, 2.12 + s * 0.09), Vector3(1.14, 0.85, 0.02), [Color(0.35, 0.65, 1.0), 0.2, 0.0, 0.0, 5.0])
		_box(Vector3(0, 0.90, 2.12 + s * 0.09), Vector3(1.14, 0.62, 0.02), [Color(1.0, 0.55, 0.30), 0.2, 0.0, 0.0, 5.0])
		_box(Vector3(0.2, 1.35, 2.12 + s * 0.105), Vector3(0.5, 0.9, 0.02), [Color(1.0, 0.95, 0.85), 0.2, 0.0, 0.0, 5.0])
	return _end()

func _clutter() -> ArrayMesh: # bench, bin, bollards, hydrant, utility cabinet: one 12 m stretch of pavement
	_begin()
	for i in 4: _box(Vector3(0, 0.46, -0.0) + Vector3(-0.18 + i * 0.12, 0, -3.0), Vector3(0.09, 0.05, 1.9), [Color(0.17, 0.09, 0.045), 0.6, 0.0, 0.0, 0.0])
	for i in 3: _box(Vector3(-0.28 - i * 0.03, 0.62 + i * 0.13, -3.0), Vector3(0.04, 0.10, 1.9), [Color(0.17, 0.09, 0.045), 0.6, 0.0, 0.0, 0.0])
	for z in [-3.7, -2.3]:
		_box(Vector3(0, 0.22, z), Vector3(0.44, 0.44, 0.06), TRIM)
		_box(Vector3(-0.3, 0.62, z), Vector3(0.05, 0.5, 0.06), TRIM)
	_tube([Vector3(0, 0, -1.2), Vector3(0, 0.85, -1.2), Vector3(0, 0.95, -1.2)], [0.24, 0.27, 0.12], 10, [Color(0.03, 0.07, 0.05), 0.5, 0.3, 0.0, 0.0])
	for i in 4: _tube([Vector3(1.2, 0, 0.6 + i * 1.6), Vector3(1.2, 0.8, 0.6 + i * 1.6), Vector3(1.2, 0.88, 0.6 + i * 1.6)], [0.09, 0.085, 0.03], 8, PALE if i % 2 == 0 else STEEL)
	_tube([Vector3(0.9, 0, -4.8), Vector3(0.9, 0.55, -4.8), Vector3(0.9, 0.72, -4.8)], [0.13, 0.13, 0.05], 8, [Color(0.42, 0.03, 0.02), 0.45, 0.0, 0.0, 0.0])
	_box(Vector3(-0.6, 0.62, 3.2), Vector3(0.5, 1.24, 1.1), [Color(0.10, 0.13, 0.12), 0.55, 0.3, 0.0, 0.0])
	return _end()

# foliage: COLOR.rgb = tint, COLOR.a = 1 leaf card / 0 bark; UV = card texture; NORMAL points out of the crown
func _card(at: Vector3, u: Vector3, v: Vector3, out: Vector3, tint: Color) -> void:
	var p := [at - u - v, at + u - v, at + u + v, at - u + v]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint); st.set_uv(uv[k]); st.set_normal(out); st.add_vertex(p[k])

func _bark(points: Array, radii: Array, sides: int) -> void:
	for i in points.size() - 1:
		for k in sides:
			var ring := func(j: int, m: int) -> Array:
				var e := Vector3(cos(TAU * m / sides), 0, sin(TAU * m / sides))
				return [points[j] + e * radii[j], e]
			var q := [ring.call(i, k), ring.call(i, k + 1), ring.call(i + 1, k + 1), ring.call(i + 1, k)]
			for m in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(0.055, 0.042, 0.03, 0.0)); st.set_uv(Vector2.ZERO); st.set_normal(q[m][1]); st.add_vertex(q[m][0])

func _tree() -> ArrayMesh:
	_begin()
	_bark([Vector3.ZERO, Vector3(0.05, 1.2, 0), Vector3(0.0, 3.2, 0.08), Vector3(0.1, 5.4, 0)], [0.26, 0.18, 0.15, 0.08], 7)
	var blobs := [[Vector3(0.1, 6.4, 0.0), 1.9], [Vector3(1.5, 5.4, 0.5), 1.4], [Vector3(-1.4, 5.6, 0.7), 1.45], [Vector3(-0.3, 5.2, -1.5), 1.4], [Vector3(0.6, 7.4, -0.4), 1.2]]
	for b in blobs:
		_bark([Vector3(0, 3.0, 0), (Vector3(0, 3.0, 0) + b[0]) * 0.5 + Vector3(0, 0.1, 0), b[0]], [0.10, 0.07, 0.02], 4)
		for k in 16:
			var y := 1.0 - 2.0 * (k + 0.5) / 16.0
			var a := k * 2.39996 + rng.randf() * 0.4
			var n := Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y))
			var at: Vector3 = b[0] + n * float(b[1]) * rng.randf_range(0.55, 0.85)
			var u := n.cross(Vector3(rng.randf_range(-1, 1), 1.0, rng.randf_range(-1, 1))).normalized()
			var v := (n + u.cross(n) * rng.randf_range(0.6, 1.6)).normalized()
			var size := float(b[1]) * rng.randf_range(0.48, 0.66)
			var shade := lerpf(0.55, 1.15, clampf((at.y - 4.0) / 4.0, 0.0, 1.0)) * rng.randf_range(0.8, 1.2)
			_card(at, u * size, v * size, (at - Vector3(0, 5.4, 0)).normalized(), Color(shade, shade, shade * 0.9, 1.0))
	return _end(false)

func _palm() -> ArrayMesh:
	_begin()
	var trunk := []
	var radii := []
	for i in 9:
		var t := i / 8.0
		trunk.append(Vector3(0.9 * t * t, 9.5 * t, 0.2 * sin(t * 3.0)))
		radii.append(lerpf(0.26, 0.13, t) + (0.03 if i % 2 == 0 else 0.0))
	_bark(trunk, radii, 7)
	var top: Vector3 = trunk[-1]
	for k in 15:
		var a := k * 2.39996
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x)
		var rise := lerpf(1.1, -0.15, k / 14.0)
		var prev := top
		var length := rng.randf_range(3.3, 4.1)
		for s in 5: # frond bends down along its length; two strips folded in a V
			var t := (s + 1) / 5.0
			var at := top + dir * length * t * (1.0 - 0.15 * t) + Vector3(0, length * (rise * t - 1.05 * t * t), 0)
			for w in [-1.0, 1.0]:
				var out: Vector3 = side * w * 0.62 + Vector3(0, -0.28, 0)
				var q := [prev, prev + out, at + out, at]
				var uv := [Vector2(0.5, 1.0 - s / 5.0), Vector2(0.5 + w * 0.5, 1.0 - s / 5.0), Vector2(0.5 + w * 0.5, 1.0 - t), Vector2(0.5, 1.0 - t)]
				var n: Vector3 = (Vector3.UP + dir * 0.6 * t + side * w * 0.4).normalized()
				for m in [0, 1, 2, 0, 2, 3]:
					var shade := lerpf(0.7, 1.15, t)
					st.set_color(Color(shade, shade, shade * 0.85, 1.0)); st.set_uv(uv[m]); st.set_normal(n); st.add_vertex(q[m])
			prev = at
	return _end(false)

func _tree_far() -> ArrayMesh: # three crossed cards
	_begin()
	for k in 3:
		var a := PI * k / 3.0
		_card(Vector3(0, 5.6, 0), Vector3(cos(a), 0, sin(a)) * 2.9, Vector3(0, 2.8, 0), Vector3(-sin(a), 0.7, cos(a)).normalized(), Color(0.85, 0.85, 0.78, 1.0))
		_card(Vector3(0, 1.6, 0), Vector3(cos(a), 0, sin(a)) * 0.16, Vector3(0, 1.8, 0), Vector3(-sin(a), 0, cos(a)), Color(0.05, 0.04, 0.03, 0.0))
	return _end(false)

func _texture(img: Image) -> ImageTexture:
	img.fix_alpha_edges()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _leaf(img: Image, at: Vector2, ang: float, l: float, w: float, c: Color) -> void:
	var d := Vector2(cos(ang), sin(ang))
	for y in range(maxi(int(at.y - l), 0), mini(int(at.y + l) + 1, img.get_height())):
		for x in range(maxi(int(at.x - l), 0), mini(int(at.x + l) + 1, img.get_width())):
			var p := Vector2(x, y) - at
			var u := p.dot(d) / l
			var v := absf(p.dot(Vector2(-d.y, d.x))) / w
			if absf(u) < 1.0 and v < (1.0 - u * u) * (1.0 - 0.35 * u):
				var k := 0.82 + 0.3 * v - (0.25 if v < 0.10 else 0.0)
				img.set_pixel(x, y, Color(c.r * k, c.g * k, c.b * k, 1.0))

func _leaves() -> ImageTexture:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for i in 150:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 104.0
		var g := lerpf(0.55, 1.0, i / 150.0)
		_leaf(img, Vector2(128, 128) + Vector2(cos(a), sin(a)) * r, a + rng.randf_range(-0.9, 0.9), rng.randf_range(14, 23), rng.randf_range(5, 8), Color(rng.randf_range(0.20, 0.34) * g, rng.randf_range(0.36, 0.46) * g, 0.13 * g))
	return _texture(img)

func _frond() -> ImageTexture:
	var img := Image.create(128, 512, false, Image.FORMAT_RGBA8)
	for i in 44:
		var t := i / 43.0
		var l := 60.0 * sin(PI * lerpf(0.16, 0.93, t))
		for s in [-1.0, 1.0]:
			var ang := atan2(-0.75, s)
			_leaf(img, Vector2(64.0, 500.0 - 470.0 * t) + Vector2(cos(ang), sin(ang)) * l * 0.5, ang, l * 0.58, 4.6, Color(0.24, 0.40, 0.12) * rng.randf_range(0.8, 1.1))
	for y in 508: for x in range(62, 67): img.set_pixel(x, y + 2, Color(0.36, 0.38, 0.16))
	return _texture(img)
