extends RefCounted
## Flight-form shoulder kit. Coordinates are model metres, +X outboard,
## +Z aft. Left and right share the same mesh, with mirrored socket frames.
const PORCELAIN := Color("abb6b0")
const EDGE := Color("89929e")
const ALLOY := Color("666874")
const JOINT := Color("434854")
const GAP := Color("1e222d")
const NAVY := Color("152b48")
const AMBER := Color("cb8252")
const HILT_Z := -2.60
const GAP_HALF := 0.94
const LIP := Color("c0c9cd")
static var meshes := {}
var st := SurfaceTool.new()
var slope := 0.0
var aft := false

static func part(kind: String) -> ArrayMesh:
	if not meshes.has(kind):
		var builder = load("res://scripts/flight/xi_shoulder_shell.gd").new()
		meshes[kind] = builder._build(kind)
	return meshes[kind]

func _build(kind: String) -> ArrayMesh:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"Fore": _fore()
		"Aft": _aft()
		"Rack": _rack()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.72
	mat.metallic_specular = 0.21
	st.set_material(mat)
	st.index()
	return st.commit()

# Clockwise exterior faces, flat normals along cut edges.
func _face(a: Vector3, b: Vector3, c: Vector3, outside: Vector3, paint: Color) -> void:
	var n := (c-a).cross(b-a)
	if n.length_squared() < 1e-12: return
	var flip := n.dot(outside) < 0
	st.set_normal((-n if flip else n).normalized())
	st.set_color(paint)
	st.add_vertex(a)
	st.add_vertex(c if flip else b)
	st.add_vertex(b if flip else c)

func _wall(a: Vector3,b: Vector3,c: Vector3,d: Vector3,normal: Vector3,paint: Color) -> void:
	_face(a,b,c,normal,paint)
	_face(a,c,d,normal,paint)

func _xyz(p: Vector2, h: float) -> Vector3:
	if aft:
		# Keep the seating edge fixed. Extend only the field beyond it.
		var span := clampf((p.y+0.72)/9.24,0.0,1.0)
		var edge := smoothstep(6.7,10.68,p.x)
		return Vector3(p.x+0.20*span+0.12*edge,h-0.60,p.y-0.94+0.93*span+0.61*edge)
	if slope > 0.0:
		var tip := clampf((-p.y-6.5)/4.0,0.0,1.0)
		var edge := smoothstep(7.20,10.35,p.x)
		return Vector3(p.x-0.16*tip-0.10*edge,h+slope*(p.y+3.45)+0.04*(p.x-4.0)+0.055*(p.y+3.45),p.y+0.28*tip+0.213*edge)
	return Vector3(p.x,h,p.y)

# Closed armour with a separate chamfer, side walls and underside.
func _plate(coords: Array, h: float, depth: float, paint: Color, inset := 0.0) -> void:
	var outline := PackedVector2Array()
	var center := Vector2.ZERO
	for i in range(0,coords.size(),2):
		var p := Vector2(coords[i],coords[i+1])
		center += p
		outline.append(p)
	center /= outline.size()
	var normal := Vector3(0,1,-slope).normalized()
	var indices := Geometry2D.triangulate_polygon(outline)
	var bevel := minf(depth*0.45,0.095) if inset > 0 else 0.0
	var sign_out := -1 if Geometry2D.is_polygon_clockwise(outline) else 1
	for i in outline.size():
		var a := outline[i-1]
		var b := outline[i]
		var out := Vector3(b.y-a.y,0,a.x-b.x).normalized()*sign_out
		var low_a := _xyz(a,h-bevel)
		var low_b := _xyz(b,h-bevel)
		_wall(low_a,low_b,_xyz(b,h-depth),_xyz(a,h-depth),out,paint.darkened(0.22))
		if inset > 0:
			var upper_a := _xyz(a.lerp(center,inset),h)
			var upper_b := _xyz(b.lerp(center,inset),h)
			var edge_a := upper_a.move_toward(low_a,0.037)
			var edge_b := upper_b.move_toward(low_b,0.037)
			_wall(low_a,low_b,edge_b,edge_a,normal+out,paint.darkened(0.12))
			_wall(edge_a,edge_b,upper_b,upper_a,normal+out,GAP)
	for i in range(0,indices.size(),3):
		var a := outline[indices[i]]
		var b := outline[indices[i+1]]
		var c := outline[indices[i+2]]
		_face(_xyz(a.lerp(center,inset),h),_xyz(b.lerp(center,inset),h),_xyz(c.lerp(center,inset),h),normal,paint)
		_face(_xyz(a,h-depth),_xyz(b,h-depth),_xyz(c,h-depth),-normal,paint.darkened(0.28))

func _strip(a: Vector2, b: Vector2, width: float, h: float, depth: float, color: Color) -> void:
	var n := (b-a).normalized().orthogonal()*width*0.5
	_plate([a.x+n.x,a.y+n.y,b.x+n.x,b.y+n.y,b.x-n.x,b.y-n.y,a.x-n.x,a.y-n.y],h,depth,color)

func _fore() -> void:
	slope = 0.306
	# Wide fork at the shoulder, narrow projecting nose towards the chest.
	_plate([2.14,-3.61, 6.74,-3.54, 10.35,-3.54, 10.46,-3.65, 4.25,-6.89, 3.40,-10.52, 3.12,-10.46, 2.11,-6.41],7.09,0.31,PORCELAIN,0.035)
	_plate([3.12,-10.35, 2.07,-6.38, 2.08,-3.64, 4.0,-3.54, 3.79,-6.69, 3.31,-10.51],7.16,0.35,PORCELAIN,0.045)
	_strip(Vector2(3.72,-6.58),Vector2(10.26,-3.58),0.043,7.116,0.06,ALLOY)
	_strip(Vector2(3.72,-6.58),Vector2(3.25,-10.26),0.035,7.18,0.06,ALLOY)
	_plate([3.04,-10.12,3.28,-10.23,3.34,-9.77,3.07,-9.65],7.20,0.07,JOINT)
	_plate([8.31,-3.64,8.91,-3.66,8.99,-3.99,8.38,-4.00],7.128,0.06,JOINT)
	_plate([8.38,-3.67,8.87,-3.69,8.94,-3.95,8.43,-3.96],7.15,0.05,ALLOY)
	# Layered intake behind the angular cap.
	_plate([2.13,-6.39,2.04,-3.54,5.99,-3.54,7.03,-4.10,6.49,-4.91,4.31,-5.94],7.34,0.66,EDGE,0.045)
	_plate([2.2,-6.21,2.09,-3.54,5.74,-3.54,6.52,-4.46,5.95,-5.17,4.33,-5.81],7.64,0.48,GAP,0.04)
	for j in 5:
		var p := Vector2(5.39+0.21*j,-3.60-0.23*j)
		_strip(p-Vector2(0.93,0.36),p,0.17,7.97,0.44,ALLOY)
	_plate([2.03,-6.28,2.04,-3.78,4.92,-3.64,5.63,-4.62,4.07,-5.87,2.64,-6.39],8.12,0.62,EDGE,0.06)
	_plate([2.02,-6.25,2.04,-3.77,4.88,-3.65,5.56,-4.58,4.04,-5.88,2.63,-6.38],8.23,0.18,PORCELAIN,0.055)
	_strip(Vector2(2.13,-3.81),Vector2(4.87,-3.70),0.045,8.20,0.10,JOINT)
	_strip(Vector2(4.87,-3.70),Vector2(5.50,-4.58),0.052,8.20,0.11,JOINT)
	_strip(Vector2(5.50,-4.58),Vector2(4.03,-5.82),0.043,8.24,0.08,JOINT)
	_strip(Vector2(4.03,-5.82),Vector2(2.65,-6.32),0.041,8.24,0.08,JOINT)
	_plate([2.24,-5.68,2.31,-3.4,5.52,-3.6,5.29,-5.45],6.73,0.70,JOINT,0.12)

func _aft() -> void:
	aft = true
	# Level rear delta with a long recessed diagonal channel.
	_plate([2.00,-0.72,7.03,-0.72,10.56,0.31,10.68,0.56,3.10,8.52,2.72,8.36,2.46,6.02,1.84,4.68],8.63,0.37,PORCELAIN,0.023)
	_plate([6.5,-0.16,10.45,0.36,10.53,0.62,3.14,8.43,2.68,8.31,2.71,6.55],8.76,0.18,PORCELAIN,0.015)
	_strip(Vector2(10.44,0.55),Vector2(3.05,8.37),0.05,8.79,0.075,EDGE)
	_plate([2.10,0.05,7.72,0.34,8.02,0.85,2.85,6.36,2.37,5.72],8.83,0.30,JOINT,0.03)
	_plate([2.30,0.15,7.48,0.51,7.80,0.83,2.86,6.14,2.49,5.64],8.86,0.09,GAP)
	var a := Vector2(7.17,0.84)
	var b := Vector2(2.67,5.54)
	for j in 26:
		var p := a.lerp(b,j/25.0)
		_strip(p-Vector2(0.58,0.27),p+Vector2(0.14,0.25),0.105,8.945,0.13,ALLOY)
	_strip(a.lerp(b,0.26),a.lerp(b,0.75),0.49,9.00,0.13,JOINT)
	_strip(a.lerp(b,0.29),a.lerp(b,0.72),0.29,9.03,0.10,ALLOY)
	_strip(a.lerp(b,0.32),a.lerp(b,0.69),0.14,9.06,0.09,GAP)
	_plate([1.91,0.11,6.93,0.24,2.19,5.74,1.57,5.68],9.09,0.56,EDGE,0.04)
	_plate([1.85,0.02,6.85,0.19,2.15,5.65,1.54,5.58],9.19,0.14,PORCELAIN,0.04)
	_plate([1.76,0.14,5.83,0.37,2.13,4.78,1.71,4.48],9.23,0.09,JOINT)
	_plate([1.76,0.26,5.51,0.49,2.16,4.42,1.76,4.17],9.31,0.13,ALLOY,0.05)
	_plate([1.68,-0.72,3.11,-0.72,3.11,-0.50,4.25,-0.50,4.33,-0.72,4.98,-0.72,4.85,0.71,4.14,1.12,3.57,2.62,1.77,2.91],9.43,0.44,PORCELAIN,0.09)
	_strip(Vector2(1.80,0.06),Vector2(3.28,0.06),0.054,9.47,0.12,ALLOY)
	_strip(Vector2(3.29,0.06),Vector2(3.88,0.74),0.050,9.47,0.10,ALLOY)
	_plate([1.72,2.44,3.51,2.23,3.49,2.71,1.73,3.25],9.54,0.17,JOINT)
	_plate([1.77,3.32,3.28,2.96,2.15,4.26,1.76,4.11],9.58,0.28,PORCELAIN,0.07)
	_plate([9.28,0.53,9.84,0.64,9.61,0.91,9.13,0.79],8.80,0.07,JOINT)
	_strip(Vector2(2.15,5.55),Vector2(6.68,0.25),0.053,9.18,0.09,JOINT)
	_strip(Vector2(7.84,0.86),Vector2(8.31,0.44),0.055,8.82,0.09,ALLOY)
	_strip(Vector2(8.31,0.44),Vector2(6.88,-0.25),0.054,8.81,0.18,ALLOY)
	_strip(Vector2(1.82,4.06),Vector2(3.03,3.56),0.055,9.59,0.10,JOINT)
	_strip(Vector2(1.82,4.06),Vector2(1.70,3.34),0.045,9.59,0.10,JOINT)
	for i in 3:
		_strip(Vector2(2.15,-0.79+i*0.10),Vector2(4.52,-0.79+i*0.10),0.09,9.24-i*0.20,0.13,ALLOY)
	# Split access hatch above the inner hinge, with recessed latch.
	_plate([1.70,1.31,3.41,1.25,3.65,1.63,3.31,2.25,1.78,2.43],9.51,0.12,JOINT,0.03)
	_plate([1.76,1.38,3.35,1.33,3.55,1.61,3.25,2.18,1.84,2.34],9.55,0.08,EDGE,0.04)
	_strip(Vector2(2.21,1.44),Vector2(2.87,1.39),0.105,9.57,0.05,JOINT)
	_strip(Vector2(6.74,0.40),Vector2(6.18,0.93),0.052,9.22,0.20,GAP)
	# Underside inset, radial ribs and a small bearing.
	_plate([2.41,0.01,9.61,0.73,3.02,7.71],8.16,0.12,JOINT)
	_plate([2.63,0.28,9.15,0.91,3.12,7.16],8.06,0.11,ALLOY)
	var hub := Vector2(4.65,2.46)
	for j in 24:
		var d := Vector2.from_angle(TAU*j/24)
		_strip(hub+d*0.57,hub+d*1.72,0.06,7.98,0.10,JOINT)
	_plate([3.9,2.0,4.2,1.69,5.08,1.69,5.44,2.12,5.44,2.85,5.01,3.24,4.31,3.24,3.9,2.91],8.03,0.28,JOINT)
	_plate([4.10,2.21,4.39,1.97,4.94,1.97,5.17,2.23,5.17,2.74,4.94,2.97,4.33,2.97,4.10,2.67],7.78,0.12,ALLOY)
	_plate([2.24,-0.75,6.17,-0.53,5.48,1.73,2.34,1.41],8.32,0.61,JOINT,0.11)

# Profile sections along a horizontal axis through the stowed hilt.
func _sleeve(x0: float, x1: float, r0: float, r1: float, color: Color) -> void:
	var p := Vector3(x0,8.48,HILT_Z)
	var q := Vector3(x1,8.48,HILT_Z)
	for i in 12:
		var u := Vector3(0,cos(TAU*i/12),sin(TAU*i/12))
		var v := Vector3(0,cos(TAU*(i+1)/12),sin(TAU*(i+1)/12))
		_wall(p+u*r0,p+v*r0,q+v*r1,q+u*r1,u+v,color)
		_face(p,p+u*r0,p+v*r0,Vector3.LEFT,color)
		_face(q,q+u*r1,q+v*r1,Vector3.RIGHT,color)

func _rack() -> void:
	# The shoulder itself bridges two level seats around the centre of the rack.
	var fore := HILT_Z-GAP_HALF
	var rear := HILT_Z+GAP_HALF
	_plate([3.51,fore,9.47,fore,10.04,-2.98,10.27,rear,4.13,rear,3.49,-2.04],7.68,0.85,NAVY,0.08)
	_plate([6.13,-3.17,9.43,-3.20,10.10,-2.90,10.30,-1.62,6.35,-1.73],7.79,0.38,NAVY,0.055)
	_strip(Vector2(6.44,-3.14),Vector2(9.82,-3.04),0.08,7.81,0.16,GAP)
	_plate([6.42,-3.64,9.69,-3.64,10.03,-2.67,9.83,-2.24,6.74,-2.38],7.57,0.99,GAP,0.06)
	for i in 5:
		var x := 7.48+i*0.43
		_plate([x,-3.69,x+0.355,-3.69,x+0.32,-3.43,x,-3.43],7.62,0.30 if i in [1,3] else 0.44,AMBER,0.12)
	# Sloping outer cheek wraps the inset. The leading edge tapers to a lip.
	var foot := Vector3(9.60,6.48,-3.71)
	var top := Vector3(9.60,7.75,-3.71)
	var end := Vector3(10.49,6.41,-3.37)
	var crest := Vector3(10.25,7.62,-3.23)
	_wall(foot,top,crest,end,Vector3.FORWARD,NAVY)
	_wall(end,crest,Vector3(10.22,7.60,rear),Vector3(10.48,6.49,rear),Vector3.RIGHT,NAVY.darkened(0.12))
	_wall(top,Vector3(9.51,7.65,rear),Vector3(10.22,7.60,rear),crest,Vector3.UP,NAVY)
	_wall(foot,end,Vector3(10.48,6.49,rear),Vector3(9.59,6.48,rear),Vector3.DOWN,GAP)
	_strip(Vector2(9.50,-3.57),Vector2(10.11,-3.26),0.053,7.76,0.13,GAP)
	_strip(Vector2(7.32,-3.01),Vector2(9.21,-3.04),0.06,7.80,0.09,GAP)
	_plate([7.97,-3.21,9.36,-3.22,9.79,-2.76,9.62,-2.48,8.45,-2.62],7.84,0.17,NAVY,0.09)
	_strip(Vector2(7.23,-3.62),Vector2(9.77,-3.62),0.27,7.78,0.20,NAVY)
	_strip(Vector2(7.25,-3.46),Vector2(9.99,-3.23),0.055,7.80,0.09,EDGE)
	# Oblique white shield over the forward hinge. Leave the ribbed joint exposed.
	_plate([4.04,-4.00,6.87,-3.99,7.82,-3.67,7.93,-3.26,6.89,-3.04,4.17,-3.15],8.14,0.62,JOINT,0.07)
	_plate([4.28,-4.09,6.84,-4.07,7.66,-3.71,7.39,-3.37,6.21,-3.19,4.51,-3.28],8.29,0.32,EDGE,0.08)
	_plate([4.49,-4.00,6.78,-3.99,7.65,-3.74,7.26,-3.44,6.12,-3.26,4.63,-3.29],8.48,0.23,PORCELAIN,0.06)
	_strip(Vector2(6.81,-3.97),Vector2(7.13,-3.50),0.056,8.50,0.11,ALLOY)
	_plate([4.62,rear,6.68,rear,7.37,-0.91,6.92,0.39,4.64,0.17],8.11,0.73,NAVY,0.08)
	# Bracket between fore and aft panels, with stepped retaining jaws.
	_plate([2.69,-4.06,5.24,-3.81,5.45,-0.16,4.63,0.61,2.61,0.17],7.90,1.16,JOINT,0.09)
	_plate([3.35,-3.41,5.19,-3.37,5.22,-0.28,3.32,-0.58],8.29,0.59,ALLOY,0.13)
	for i in 4:
		_strip(Vector2(3.29,-1.84+i*0.31),Vector2(5.34,-1.84+i*0.31),0.19,8.53,0.32,JOINT)
	_plate([3.18,-3.49,3.98,-3.58,4.31,-3.24,4.23,-2.10,3.18,-2.03,2.95,-2.37],8.98,1.18,ALLOY,0.16)
	_plate([3.23,-3.32,3.99,-3.34,4.10,-2.28,3.15,-2.25],9.03,0.15,JOINT)
	_plate([3.35,-3.23,3.91,-3.23,3.99,-2.43,3.29,-2.43],9.08,0.10,ALLOY,0.12)
	_plate([2.10,-3.65,3.03,-3.60,3.09,-2.15,2.42,-1.77,2.10,-1.89],8.04,0.73,EDGE,0.13)
	for i in 4:
		_strip(Vector2(3.04,-3.56+i*0.53),Vector2(4.88,-3.45+i*0.53),0.25,6.83,0.19,ALLOY)
	_plate([5.54,-2.73,6.76,-2.72,7.96,-2.67,7.51,-2.47,6.79,-2.42,5.60,-2.47],8.84,0.20,PORCELAIN,0.07)
	# Keyed clamp flanges.
	for j in 3:
		_strip(Vector2(3.22,-3.48+j*0.13),Vector2(3.97,-3.54+j*0.13),0.048,9.00,0.12,GAP)
	_sleeve(4.00,4.52,0.54,0.54,JOINT)
	_sleeve(4.52,4.78,0.48,0.42,EDGE)
	_sleeve(4.78,4.94,0.36,0.36,GAP)
	_sleeve(4.94,5.25,0.47,0.47,PORCELAIN)
	_sleeve(5.25,5.42,0.47,0.34,EDGE)
	_sleeve(5.42,5.49,0.33,0.33,JOINT)
	_sleeve(5.49,8.14,0.34,0.30,PORCELAIN)
	_strip(Vector2(5.57,-2.60),Vector2(8.1,-2.60),0.095,8.82,0.065,LIP)
	_strip(Vector2(5.54,-2.33),Vector2(8.05,-2.37),0.065,8.67,0.15,EDGE)
	_strip(Vector2(5.54,-2.88),Vector2(8.05,-2.83),0.065,8.67,0.15,EDGE)
	_sleeve(8.14,8.24,0.31,0.31,JOINT)
	_sleeve(8.24,8.49,0.38,0.38,LIP)
	_sleeve(8.49,8.60,0.38,0.31,EDGE)
	_sleeve(8.60,9.23,0.31,0.29,PORCELAIN)
	_sleeve(9.23,9.32,0.29,0.24,EDGE)
	# Small opposed flat lugs on each white end collar.
	for x in [4.94,8.27]:
		_plate([x-0.12,-2.94,x+0.22,-3.08,x+0.43,-2.86,x+0.43,-2.32,x+0.15,-2.17,x-0.12,-2.31],8.84,0.59,PORCELAIN,0.10)
		_strip(Vector2(x+0.39,-2.88),Vector2(x+0.38,-2.35),0.047,8.85,0.07,JOINT)
	_plate([8.64,-2.91,9.31,-2.93,9.60,-2.78,9.50,-2.65,8.64,-2.64],8.70,0.35,PORCELAIN,0.1)
	_plate([8.64,-2.54,9.49,-2.53,9.60,-2.39,9.32,-2.27,8.64,-2.32],8.70,0.35,PORCELAIN,0.1)
	_sleeve(9.32,9.35,0.19,0.19,GAP)
