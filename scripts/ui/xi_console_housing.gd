extends RefCounted
## Orthographic F9 instrument in the 1920 x 1080 console canvas. The 3D
## housing is static. Render once, leave telemetry and touch in the live canvas.
static func build(owner_view: Control) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = "XiCenterInstrument"
	viewport.size = Vector2i((owner_view.size*owner_view.scale).round())
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	owner_view.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1080
	camera.position.z = 600
	camera.far = 1000
	viewport.add_child(camera)
	var stack := SurfaceTool.new()
	stack.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prior := PackedVector3Array()
	# Case, shoulder bevel, inset lip, glass gasket and inner shadow.
	for section in [[654,537,36,-42,"070a11"],[652,533,34,-11,"14171e"],
			[639,521,29,3,"34353c"],[616,499,23,3,"242630"],
			[609,494,18,-3,"090a13"],[604,490,16,-7,"131222"]]:
		var x:float=section[0]+300
		var y:float=section[1]
		var k:float=section[2]
		var z:float=section[3]
		var ring:=PackedVector3Array([Vector3(-x+k,y,z),Vector3(x-k,y,z),Vector3(x,y-k,z),
			Vector3(x,-y+k,z),Vector3(x-k,-y,z),Vector3(-x+k,-y,z),Vector3(-x,-y+k,z),Vector3(-x,y-k,z)])
		if not prior.is_empty():
			for i in 8:
				var j:=(i+1)%8
				var col:=Color.html(section[4]).srgb_to_linear()
				col*=float([1.28,1.12,0.78,0.58,0.52,0.72,0.94,1.16][i])
				col.a=1
				for v in [prior[i],prior[j],ring[j],prior[i],ring[j],ring[i]]:
					stack.set_color(col)
					stack.add_vertex(v)
		prior=ring
	var housing:=MeshInstance3D.new()
	housing.name="CastFrame"
	housing.mesh=stack.commit()
	var alloy:=StandardMaterial3D.new()
	alloy.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	alloy.vertex_color_use_as_albedo=true
	alloy.cull_mode=BaseMaterial3D.CULL_DISABLED
	housing.material_override=alloy
	viewport.add_child(housing)
	return viewport
