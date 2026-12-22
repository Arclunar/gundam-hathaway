extends SceneTree
## Bakes the distant stand-ins of the coastal-city buildings: each ~20k-triangle model becomes a stack of boxes
## (its silhouette in 14 slices, vertex colour = average texture colour per slice), ~100 triangles.
## Run after adding a model: godot --headless --path . --script res://tools/bake_city_far.gd
const DIR := "res://assets/models/coastal_city/"
const SLICES := 14

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "far"))
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".glb"): _bake(f)
	quit()

func _bake(f: String) -> void:
	var root: Node3D = load(DIR + f).instantiate()
	var mi: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var xf := Transform3D.IDENTITY
	var cur: Node = mi
	while cur != root:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = xf * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var img: Image = (mi.mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture.get_image()
	if img.is_compressed(): img.decompress()
	var box := xf * mi.mesh.get_aabb()
	var y0 := box.position.y
	var dy := box.size.y / SLICES
	var lo: Array[Vector2] = []
	var hi: Array[Vector2] = []
	var col: Array[Vector3] = []
	var weight: Array[float] = []
	for s in SLICES:
		lo.append(Vector2.INF); hi.append(-Vector2.INF); col.append(Vector3.ZERO); weight.append(0.0)
	for t in range(0, idx.size(), 3):
		var v: Array[Vector3] = [verts[idx[t]], verts[idx[t + 1]], verts[idx[t + 2]]]
		var uv := (uvs[idx[t]] + uvs[idx[t + 1]] + uvs[idx[t + 2]]) / 3.0
		var c := img.get_pixel(clampi(int(fposmod(uv.x, 1.0) * img.get_width()), 0, img.get_width() - 1), clampi(int(fposmod(uv.y, 1.0) * img.get_height()), 0, img.get_height() - 1)).srgb_to_linear()
		var area := (v[1] - v[0]).cross(v[2] - v[0]).length()
		var a := clampi(int((minf(v[0].y, minf(v[1].y, v[2].y)) - y0) / dy), 0, SLICES - 1)
		var b := clampi(int((maxf(v[0].y, maxf(v[1].y, v[2].y)) - y0) / dy), 0, SLICES - 1)
		for s in range(a, b + 1):
			col[s] += Vector3(c.r, c.g, c.b) * area
			weight[s] += area
			for e in 3: # the part of each edge inside this slice (long walls have no vertices half way up)
				var p := v[e]
				var q := v[(e + 1) % 3]
				var y_lo := y0 + s * dy
				var y_hi := y_lo + dy
				if maxf(p.y, q.y) < y_lo or minf(p.y, q.y) > y_hi: continue
				for y in [clampf(p.y, y_lo, y_hi), clampf(q.y, y_lo, y_hi)]:
					var k: float = 0.0 if absf(q.y - p.y) < 1e-6 else (y - p.y) / (q.y - p.y)
					var r := p.lerp(q, k)
					lo[s] = lo[s].min(Vector2(r.x, r.z))
					hi[s] = hi[s].max(Vector2(r.x, r.z))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tol := maxf(box.size.x, box.size.z) * 0.03
	var s := 0
	while s < SLICES:
		if weight[s] <= 0.0 or not lo[s].is_finite():
			s += 1
			continue
		var e := s
		while e + 1 < SLICES and lo[e + 1].is_finite() and (lo[e + 1] - lo[s]).abs().length() < tol and (hi[e + 1] - hi[s]).abs().length() < tol: e += 1
		var sum := Vector3.ZERO
		var w := 0.0
		for k in range(s, e + 1): sum += col[k]; w += weight[k]
		sum /= maxf(w, 1e-6)
		_box(st, Vector3(lo[s].x, y0 + s * dy, lo[s].y), Vector3(hi[s].x, y0 + (e + 1) * dy, hi[s].y), Color(sum.x, sum.y, sum.z))
		s = e + 1
	st.index()
	var mesh := st.commit()
	ResourceSaver.save(mesh, DIR + "far/" + f.get_basename() + ".res")
	print("FAR %s %d tris" % [f, mesh.surface_get_array_index_len(0) / 3])
	root.free()

func _box(st: SurfaceTool, a: Vector3, b: Vector3, c: Color) -> void:
	for f in [[Vector3.RIGHT, Vector3(b.x, a.y, b.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(b.x, b.y, b.z)],
			[Vector3.LEFT, Vector3(a.x, a.y, a.z), Vector3(a.x, a.y, b.z), Vector3(a.x, b.y, b.z), Vector3(a.x, b.y, a.z)],
			[Vector3.BACK, Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)],
			[Vector3.FORWARD, Vector3(b.x, a.y, a.z), Vector3(a.x, a.y, a.z), Vector3(a.x, b.y, a.z), Vector3(b.x, b.y, a.z)],
			[Vector3.UP, Vector3(a.x, b.y, b.z), Vector3(b.x, b.y, b.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z)]]:
		for i in [1, 3, 2, 1, 4, 3]: # clockwise = front face in Godot
			st.set_normal(f[0])
			st.set_color(c)
			st.add_vertex(f[i])
