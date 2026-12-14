extends RefCounted
## Flight-form leg fairings, in metres.
const BLUE := Color("132746")
const SEAM := Color("0b162a")
const AMBER := Color("dc9245")
static func _finish(s:SurfaceTool) -> ArrayMesh:
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	mat.roughness=0.73
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	s.set_material(mat)
	return s.commit()

# Raised trim and recessed machinery expressed in the socket's local section plane.
static func _panel(s:SurfaceTool,outline:Array,z:float,depth:float,color:Color) -> void:
	var xy:=PackedVector2Array()
	for i in range(0,outline.size(),2): xy.append(Vector2(outline[i],outline[i+1]))
	var indices:=Geometry2D.triangulate_polygon(xy)
	s.set_normal(Vector3.BACK)
	s.set_color(color)
	for i in range(indices.size()-1,-1,-1):
		var pt:=xy[indices[i]]
		s.add_vertex(Vector3(pt.x,pt.y,z))
	s.set_color(color.darkened(0.35))
	for i in xy.size():
		var a:=Vector3(xy[i].x,xy[i].y,z)
		var b:=Vector3(xy[i-1].x,xy[i-1].y,z)
		var d:=Vector3.FORWARD*depth
		s.set_normal((b-a).cross(d).normalized())
		for v in [a,b+d,b,a,a+d,b+d]: s.add_vertex(v)

static var leg_mesh:ArrayMesh
static func leg() -> ArrayMesh:
	if leg_mesh: return leg_mesh
	var s:=SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	_panel(s,[-1.78,0.32,-0.74,-1.93,0.11,-2.24,1.78,-0.34,1.64,0.66,0.64,2.12,-0.66,1.97],0.0,0.63,BLUE)
	_panel(s,[-1.58,0.32,-0.64,-1.69,0.05,-1.97,1.57,-0.27,1.42,0.55,0.49,1.88,-0.54,1.75],0.045,0.05,Color("162e50"))
	_panel(s,[-0.85,0.7,-0.55,-0.3,0.53,-0.49,0.85,0.56,0.41,1.3,-0.43,1.32],0.085,0.05,SEAM)
	_panel(s,[-0.76,0.7,-0.5,-0.21,0.45,-0.39,0.76,0.54,0.37,1.21,-0.38,1.23],0.11,0.03,BLUE)
	_panel(s,[-0.7,-0.55,-0.29,-1.45,0.04,-1.61,0.86,-0.73],0.11,0.09,SEAM)
	for j in 3:
		var y:float=-0.77-j*0.21
		var w:float=0.51-j*0.13
		_panel(s,[-w,y,w,y-0.10,w-0.12,y-0.24,-w+0.08,y-0.13],0.16,0.05,AMBER)
	leg_mesh=_finish(s)
	return leg_mesh
