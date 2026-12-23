extends RefCounted
## 12-23 user ("更加呈现电影化细节"): rooftop equipment on the coastal-city buildings - lift/stair houses with a lit
## door, water tanks, AC units and chillers, aerial masts, and on some roofs a lit sign on legs. One mesh per building,
## a child of it: it falls with the building and goes dark with its lights (Building.set_light swaps mat / mat_off).
## Where: the roof maps of tools/bake_city_roofs.py (flat, one cell back from edges, holes and higher tiers); every
## footprint is checked against them, so nothing hangs over an edge or stands inside a wall.
## Own RNG per building (seeded from its place): the city's rng sequence, hence its layout, stays as it was.

const MAP := "res://assets/models/coastal_city/roofs.json"
# paint matches the building textures, which the city brightens x1.7 (immersive_city._detailed)
const CONCRETE := Color(0.72, 0.70, 0.66)
const METAL := Color(0.78, 0.80, 0.82)
const DARK := Color(0.10, 0.10, 0.11)
const TANKS := [Color(0.92, 0.90, 0.84), Color(0.66, 0.60, 0.52), Color(0.16, 0.32, 0.62), Color(0.84, 0.85, 0.88)]
enum Kind { PLAIN, SIGN, LAMP, BLINK }

var build_usec := 0 # load cost, printed with the building count
var maps := {} # model -> {lo, cell, cells, grid: {Vector2i: y}, top}
var mat := ShaderMaterial.new()
var mat_off := ShaderMaterial.new() # power cut, damage, collapse
var _box := _make_box()
var _cyl := _make_cyl(8)
var _quad := _make_quad()

func _init() -> void:
	mat.shader = preload("res://shaders/immersive_city_roof.gdshader")
	mat_off.shader = mat.shader
	mat_off.set_shader_parameter("lit", 0.0)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MAP))
	if not parsed is Dictionary: return
	for model in parsed:
		var m: Dictionary = parsed[model]
		if m.cells.size() < 16: continue # a ridge strip on a pitched roof is not a roof to put things on
		var grid := {}
		var top := -INF
		for c in m.cells:
			grid[Vector2i(int(c[0]), int(c[1]))] = float(c[2])
			top = maxf(top, float(c[2]))
		m.grid = grid
		m.top = top
		maps[model] = m

## Roof props of one building, or null. fit/base: the model -> building-local placement of immersive_city._add_building.
## sign_chance: how likely a lit rooftop sign is (by district).
func build(model: String, fit: Basis, base: Vector3, seed_: int, sign_chance: float) -> ArrayMesh:
	var m: Dictionary = maps.get(model, {})
	if m.is_empty(): return null
	var t0 := Time.get_ticks_usec()
	var mesh := _build(m, model, fit, base, seed_, sign_chance)
	build_usec += Time.get_ticks_usec() - t0
	return mesh

func _build(m: Dictionary, model: String, fit: Basis, base: Vector3, seed_: int, sign_chance: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var s := Vector3(fit.x.x, fit.y.y, fit.z.z)
	var cw := Vector2(float(m.cell[0]) * s.x, float(m.cell[1]) * s.z) # cell size in metres
	var tol := 0.008 * s.y # the bake's same-tier tolerance (0.4 % of the model height), in metres
	var cells: Array = m.cells
	var g := {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "uv": PackedVector2Array(), "k": PackedVector2Array()}
	var taken: Array[Rect2] = []
	var to_local := func(c: Array) -> Vector3: # cell centre, building space
		return Vector3((float(m.lo[0]) + (float(c[0]) + 0.5) * float(m.cell[0])) * s.x + base.x, float(c[2]) * s.y + base.y, (float(m.lo[1]) + (float(c[1]) + 0.5) * float(m.cell[1])) * s.z + base.z)
	# Is the rect (building space, xz) all roof at height y, and free?
	var fits := func(r: Rect2, y: float) -> bool:
		for t in taken: if t.grow(0.7).intersects(r): return false
		var nu := ceili(r.size.x / cw.x) + 1 # sample at least every cell
		var nv := ceili(r.size.y / cw.y) + 1
		for u in nu + 1:
			for v in nv + 1:
				var p := r.position + r.size * Vector2(float(u) / nu, float(v) / nv)
				var key := Vector2i(floori(((p.x - base.x) / s.x - float(m.lo[0])) / float(m.cell[0])), floori(((p.y - base.z) / s.z - float(m.lo[1])) / float(m.cell[1])))
				if not m.grid.has(key) or absf(float(m.grid[key]) * s.y + base.y - y) > tol: return false
		return true
	# Somewhere for a footprint `size` (x, z): a random cell (the top tier if `top_only`), jittered inside it.
	var spot := func(size: Vector2, top_only: bool) -> Vector3:
		for t in 24:
			var c: Array = cells[rng.randi() % cells.size()]
			if top_only and float(c[2]) < float(m.top) - 0.001: continue
			var at: Vector3 = to_local.call(c) + Vector3(rng.randf_range(-0.5, 0.5) * cw.x, 0.0, rng.randf_range(-0.5, 0.5) * cw.y)
			var r := Rect2(Vector2(at.x, at.z) - size * 0.5, size)
			if fits.call(r, at.y):
				taken.append(r)
				return at
		return Vector3.INF
	var area := cells.size() * cw.x * cw.y
	var homes := model.contains("apartment") or model == "hotel_building"
	# lift / stair houses: a concrete hut with a door and a lamp over it
	for k in (2 if area > 900.0 else 1):
		var size := Vector3(rng.randf_range(3.6, 5.5), rng.randf_range(2.8, 3.6), rng.randf_range(3.2, 4.4))
		var quarter := rng.randi() % 4
		var turn := quarter * PI * 0.5
		var foot := Vector2(size.x, size.z) if quarter % 2 == 0 else Vector2(size.z, size.x)
		var at: Vector3 = spot.call(foot, true)
		if at == Vector3.INF: break
		var b := Basis(Vector3.UP, turn)
		_add(g, _box, Transform3D(b * Basis.from_scale(size), at), CONCRETE.lerp(METAL, rng.randf() * 0.3), Kind.PLAIN)
		_add(g, _box, Transform3D(b * Basis.from_scale(Vector3(size.x + 0.3, 0.18, size.z + 0.3)), at + Vector3.UP * size.y), CONCRETE * 0.8, Kind.PLAIN) # roof slab lip
		var front := b * Vector3(0, 0, size.z * 0.5)
		_add(g, _box, Transform3D(b * Basis.from_scale(Vector3(1.1, 2.1, 0.08)), at + front), DARK, Kind.PLAIN)
		_add(g, _box, Transform3D(b * Basis.from_scale(Vector3(0.45, 0.16, 0.2)), at + front + Vector3.UP * 2.35), Color(1, 1, 1), Kind.LAMP, rng.randf())
	# water tanks (more on homes): a drum on a low steel stand
	for k in (rng.randi_range(1, 4) if homes else rng.randi_range(0, 2)):
		var r := rng.randf_range(1.1, 1.9)
		var h := rng.randf_range(2.2, 3.4)
		var at: Vector3 = spot.call(Vector2(r, r) * 2.2, false)
		if at == Vector3.INF: break
		var tint: Color = TANKS[rng.randi() % TANKS.size()]
		_add(g, _box, Transform3D(Basis.from_scale(Vector3(r * 1.8, 0.6, r * 1.8)), at), METAL * 0.6, Kind.PLAIN)
		_add(g, _cyl, Transform3D(Basis.from_scale(Vector3(r, h, r)), at + Vector3.UP * 0.6), tint, Kind.PLAIN)
	# AC units in rows (homes), chillers with a dark fan deck (offices)
	for k in rng.randi_range(2, 6):
		var big := not homes and rng.randf() < 0.5
		var unit := Vector3(3.6, 2.0, 2.4) if big else Vector3(1.4, 1.1, 1.0)
		var n := rng.randi_range(1, 3) if big else rng.randi_range(2, 6)
		var along_x := rng.randf() < 0.5
		var span := Vector2((unit.x + 0.5) * n, unit.z) if along_x else Vector2(unit.x, (unit.z + 0.5) * n)
		var at: Vector3 = spot.call(span, false)
		if at == Vector3.INF: continue
		var tint := METAL.lerp(Color(0.62, 0.62, 0.6), rng.randf())
		for i in n:
			var o := (i - (n - 1) * 0.5) * (unit.x + 0.5 if along_x else unit.z + 0.5)
			var p := at + (Vector3(o, 0, 0) if along_x else Vector3(0, 0, o))
			_add(g, _box, Transform3D(Basis.from_scale(unit), p), tint, Kind.PLAIN)
			if big: _add(g, _box, Transform3D(Basis.from_scale(Vector3(unit.x * 0.8, 0.08, unit.z * 0.7)), p + Vector3.UP * unit.y), DARK, Kind.PLAIN) # fan deck
	# aerial masts: a thin lattice pole with cross arms; tall ones carry a blinking red light
	for k in rng.randi_range(0, 2):
		var h := rng.randf_range(5.0, 14.0)
		var at: Vector3 = spot.call(Vector2(1.2, 1.2), true)
		if at == Vector3.INF: break
		_add(g, _box, Transform3D(Basis.from_scale(Vector3(0.22, h, 0.22)), at), METAL * 0.7, Kind.PLAIN)
		for a in 2: _add(g, _box, Transform3D(Basis(Vector3.UP, rng.randf() * PI) * Basis.from_scale(Vector3(rng.randf_range(1.2, 2.4), 0.08, 0.08)), at + Vector3.UP * h * (0.6 + 0.3 * a)), METAL * 0.7, Kind.PLAIN)
		if h > 9.0: _add(g, _box, Transform3D(Basis.from_scale(Vector3(0.35, 0.35, 0.35)), at + Vector3.UP * h), Color(1, 1, 1), Kind.BLINK, rng.randf())
	# a lit sign on legs at a roof edge, facing out over the street
	if rng.randf() < sign_chance: _sign(g, rng, m, s, base, cw, to_local, fits, taken)
	if g.v.is_empty(): return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = g.v
	arrays[Mesh.ARRAY_NORMAL] = g.n
	arrays[Mesh.ARRAY_COLOR] = g.c
	arrays[Mesh.ARRAY_TEX_UV] = g.uv
	arrays[Mesh.ARRAY_TEX_UV2] = g.k
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _sign(g: Dictionary, rng: RandomNumberGenerator, m: Dictionary, s: Vector3, base: Vector3, cw: Vector2, to_local: Callable, fits: Callable, taken: Array[Rect2]) -> void:
	var tier: Array = m.cells.filter(func(c): return float(c[2]) >= float(m.top) - 0.001)
	if tier.is_empty(): return
	var side := rng.randi() % 4 # +x, -x, +z, -z
	var axis := side / 2 # 0: faces along x, 1: along z
	var out := 1.0 if side % 2 == 0 else -1.0
	# the row of top-tier cells furthest out on that side
	var edge := -INF
	for c in tier: edge = maxf(edge, out * float(c[axis]))
	var row := tier.filter(func(c): return out * float(c[axis]) == edge)
	var a := INF
	var b := -INF
	for c in row:
		a = minf(a, float(c[1 - axis]))
		b = maxf(b, float(c[1 - axis]))
	var centre: Vector3 = to_local.call([row[0][0] if axis == 0 else (a + b) * 0.5, (a + b) * 0.5 if axis == 0 else row[0][1], row[0][2]])
	var span := (b - a + 1.0) * (cw.y if axis == 0 else cw.x)
	var w := clampf(span * 0.85, 9.0, 28.0)
	if w > span + 0.01: return
	var hgt := w * rng.randf_range(0.26, 0.4)
	var legs := rng.randf_range(3.5, 6.0) # the panel clears the parapet: seen from the street
	var foot := Vector2(0.8, w) if axis == 0 else Vector2(w, 0.8)
	var r := Rect2(Vector2(centre.x, centre.z) - foot * 0.5, foot)
	if not fits.call(r, centre.y): return
	taken.append(r)
	var turn := (PI * 0.5 if out > 0.0 else -PI * 0.5) if axis == 0 else (0.0 if out > 0.0 else PI) # local +z -> outward
	var bs := Basis(Vector3.UP, turn)
	for x in [-0.42, 0.0, 0.42]: _add(g, _box, Transform3D(bs * Basis.from_scale(Vector3(0.25, legs + hgt, 0.25)), centre + bs * Vector3(x * w, 0, -0.2)), METAL * 0.5, Kind.PLAIN)
	_add(g, _box, Transform3D(bs * Basis.from_scale(Vector3(w, hgt, 0.3)), centre + Vector3.UP * legs), DARK, Kind.PLAIN)
	_add(g, _quad, Transform3D(bs * Basis.from_scale(Vector3(w - 0.3, hgt - 0.3, 1.0)), centre + Vector3.UP * (legs + 0.15) + bs * Vector3(0, 0, 0.16)), Color((w - 0.3) / 32.0, (hgt - 0.3) / 32.0, 0.0), Kind.SIGN, rng.randf(), Vector2(w - 0.3, hgt - 0.3)) # COLOR.rg = size for the neon frame

## Append one prefab. Size it with basis * Basis.from_scale (local axes); Basis.scaled() scales along world axes.
## COLOR = paint, UV2 = (kind, random), UV scaled by `metres` (a sign's glyph grid is in metres).
func _add(g: Dictionary, src: Array, xf: Transform3D, col: Color, kind: int, rnd := 0.0, metres := Vector2.ONE) -> void:
	var v: PackedVector3Array = src[0]
	g.v.append_array(xf * v)
	g.n.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (src[1] as PackedVector3Array))
	if metres == Vector2.ONE: g.uv.append_array(src[2])
	else: for t in (src[2] as PackedVector2Array): g.uv.append(t * metres)
	var c := PackedColorArray()
	c.resize(v.size())
	c.fill(col)
	g.c.append_array(c)
	var k := PackedVector2Array()
	k.resize(v.size())
	k.fill(Vector2(kind, rnd))
	g.k.append_array(k)

## Unit box standing on its base (x, z in -0.5..0.5, y in 0..1), no bottom face.
static func _make_box() -> Array:
	var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array()
	for f in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP], [Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]:
		var nn: Vector3 = f[0]
		var u: Vector3 = f[1]
		var w: Vector3 = f[2]
		var c := nn * 0.5 + Vector3(0, 0.5, 0)
		var q := [c - u * 0.5 - w * 0.5, c + u * 0.5 - w * 0.5, c + u * 0.5 + w * 0.5, c - u * 0.5 + w * 0.5]
		for i in [0, 2, 1, 0, 3, 2] if u.cross(w).dot(nn) > 0.0 else [0, 1, 2, 0, 2, 3]:
			v.append(q[i]); n.append(nn); uv.append(Vector2(float(i == 1 or i == 2), float(i >= 2)))
	return [v, n, uv]

## Unit cylinder (radius 1, y 0..1) with a lid.
static func _make_cyl(sides: int) -> Array:
	var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array()
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := Vector3(sin(a0), 0, cos(a0))
		var p1 := Vector3(sin(a1), 0, cos(a1))
		for p in [p0, p1 + Vector3.UP, p1, p0, p0 + Vector3.UP, p1 + Vector3.UP]:
			v.append(p); n.append(Vector3(p.x, 0, p.z).normalized()); uv.append(Vector2.ZERO)
		for p in [Vector3.UP, p1 + Vector3.UP, p0 + Vector3.UP]: # clockwise seen from above (Godot front faces)
			v.append(p); n.append(Vector3.UP); uv.append(Vector2.ZERO)
	return [v, n, uv]

## Unit quad in the xy plane facing +z, x -0.5..0.5, y 0..1; UV 0..1 left->right, bottom->top.
static func _make_quad() -> Array:
	var q := [Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 1, 0), Vector3(-0.5, 1, 0)]
	var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array()
	for i in [0, 2, 1, 0, 3, 2]: # clockwise seen from +z
		v.append(q[i]); n.append(Vector3.BACK); uv.append(Vector2(q[i].x + 0.5, q[i].y))
	return [v, n, uv]
