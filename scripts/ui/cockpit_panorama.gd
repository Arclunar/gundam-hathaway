extends Control
## Transparent, perspective-projected panoramic display. The exterior stays visible.
var view: SubViewport
var eye: Camera3D
var body: MeshInstance3D
var horizon: MeshInstance3D
var compass_ends: MeshInstance3D
var compass_ticks: MeshInstance3D
const FRONT_GAP_DEG := 21.0
# At 68 degrees vertical FOV the gap ends sit 28 px below center in the 320 px reference.
const COMPASS_DROP := deg_to_rad(6.25)
var composite: TextureRect
var family := -1
## V2-11: Xi world latitude rails fade to 0.06 so the body-fixed pitch ladder reads first.
var xi_rails := false
var film_xi := false
var no_graduations := false
var _vertices := PackedVector3Array()
var _colors := PackedColorArray()
const MONITOR_EL := -23.1
const MONITOR_SCALE := 1.56
var monitor_label: Label3D
var _lamp_thresholds: Dictionary = {}
var _tape_faces: Array[Vector4] = []
const SWEEP_PERIOD := 3.0
var _sweep_time := 0.0
var _flow_phase := 0.0
var _rail_range := Vector2i.ZERO

func _process(delta: float) -> void:
	if visible and film_xi and not get_tree().paused:
		_flow_phase = fmod(_flow_phase + delta * TAU / 2.5, TAU)
		compass_ticks.set_instance_shader_parameter("flow_phase", _flow_phase)
		_sweep_time = fmod(_sweep_time + delta, SWEEP_PERIOD)
		body.set_instance_shader_parameter("sweep_deg", _sweep_time * 45.0 - 9.0)

const RADIUS := 10.0

static func sphere_dir(azimuth: float, elevation: float) -> Vector3:
	var a := deg_to_rad(azimuth)
	var e := deg_to_rad(elevation)
	return Vector3(sin(a)*cos(e),sin(e),-cos(a)*cos(e))

func sync(hud: Control, enabled: bool, cabin_roll := 0.0, body_fixed := false) -> void:
	enabled = enabled and is_instance_valid(hud.camera) and is_instance_valid(hud.player)
	visible = enabled
	if not enabled:
		if is_instance_valid(view): view.render_target_update_mode=SubViewport.UPDATE_DISABLED
		return
	if not is_instance_valid(view): _create_view()
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	# Canvas stretch is independent of the 3D world render scale. Rasterize
	# the sphere at the actual display pixel size, keeping its logical FOV.
	var resolution := Vector2i(hud.size)
	var cinema := preload("res://scripts/ui/cinema_route.gd").cabin(hud.player)
	if body_fixed and cinema:
		resolution=Vector2i((hud.size*hud.get_screen_transform().get_scale()).round())
	if view.size!=resolution and resolution.x>0 and resolution.y>0:
		view.size=resolution
		view.msaa_3d=Viewport.MSAA_2X if resolution.y>1500 else Viewport.MSAA_4X # 4K: twice the pixels already, 4x cost ~1 GB of video memory
	composite.size=hud.size
	eye.fov=hud.camera.fov
	eye.keep_aspect=hud.camera.keep_aspect
	eye.basis=hud.camera.global_transform.basis.orthonormalized()
	# Hull seams live in camera space, while horizon rails stay in world space.
	# Never stabilize the gameplay camera: the exterior must show the full maneuver.
	body.basis=eye.basis*Basis(Vector3.BACK,cabin_roll)
	if body_fixed: body.basis = hud.player.global_basis.orthonormalized()
	var next_family: int = preload("res://scripts/ui/cockpit_3d.gd").cockpit_family(hud.player.profile.id)
	var next_no_graduations: bool = hud.player.profile.id in [SuitProfile.Id.NU_GUNDAM,SuitProfile.Id.SAZABI]
	horizon.visible = next_family != 2 and not next_no_graduations
	var next_xi: bool = cinema
	var next_film:bool=next_xi and body_fixed and hud.player.has_method("initialize_simulation")
	if film_xi!=next_film or family!=next_family or no_graduations!=next_no_graduations or xi_rails!=next_xi:
		film_xi=next_film
		xi_rails=next_xi
		family=next_family
		no_graduations=next_no_graduations
		_build_body()
		_build_world_rails()
		compass_ends.visible=film_xi
		if monitor_label: monitor_label.visible=film_xi
		compass_ticks.set_instance_shader_parameter("gap_cos",cos(deg_to_rad(FRONT_GAP_DEG)))
	if film_xi:
		body.set_instance_shader_parameter("throttle",clampf(hud.player.fm.throttle,0,1))
		# The lowered ring belongs to the hull. Only its graduations track heading.
		compass_ends.transform = Transform3D(body.basis, -body.basis.y * RADIUS * tan(COMPASS_DROP))
		var nose := -body.basis.z
		nose.y = 0.0
		if nose.length_squared() > 0.00001:
			# Hold the previous heading at vertical flight, where yaw is undefined.
			compass_ticks.basis = Basis.looking_at(nose.normalized(),Vector3.UP).transposed()
			compass_ticks.set_instance_shader_parameter("gap_axis",nose.normalized())

func _create_view() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	view=SubViewport.new()
	view.transparent_bg=true
	view.gui_disable_input=true
	view.own_world_3d=true
	view.msaa_3d=Viewport.MSAA_4X
	add_child(view)
	eye=Camera3D.new()
	eye.near=0.1
	eye.far=25
	view.add_child(eye)
	eye.current=true
	var environment := WorldEnvironment.new()
	environment.environment=Environment.new()
	environment.environment.background_mode=Environment.BG_CLEAR_COLOR
	view.add_child(environment)
	var shader := Shader.new()
	shader.code="""shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
instance uniform float sweep_deg = -9.0;
instance uniform float flow_phase = 0.0;
instance uniform float throttle = 0.0;
instance uniform float gap_cos = 2.0;
instance uniform vec3 gap_axis = vec3(0.0,0.0,-1.0);
varying vec3 local_point;
void vertex() { local_point=VERTEX; }
void fragment() {
	// Clip the equator, its fine grid and the tall ticks together.
	if (abs(local_point.y)<0.04*length(local_point) &&
			dot(local_point.xz,gap_axis.xz)>gap_cos*length(local_point.xz)) discard;
	ALBEDO=COLOR.rgb;
	ALPHA=COLOR.a;
	// UV.y is constant across a plate, so split facets light independently.
	if (UV.x < -0.5) {
		// Signed angle from the nose keeps both currents independent of heading.
		float az = atan(gap_axis.x*local_point.z - gap_axis.z*local_point.x,
						dot(gap_axis.xz,local_point.xz));
		float wave = 0.5 + 0.5*cos(8.0*az - sign(local_point.y)*flow_phase);
		float core = pow(wave, 8.0);
		ALBEDO = mix(COLOR.rgb, vec3(1.0,0.72,0.86), core);
		ALPHA = 0.53 + 0.21*wave + 0.26*core;
	} else if (UV.x > 1.5) {
		// Fold the full orbit at the crown and floor. Both intersections
		// with the lowered compass launch a wave, even across the rear seam.
		float angle = mod(UV.y + 90.0, 360.0);
		float elevation = 90.0 - abs(angle - 180.0);
		float d = abs(elevation + (UV.x - 2.0)) - sweep_deg;
		float fade = 1.0 - smoothstep(100.0, 125.0, sweep_deg);
		float wave = (1.0 - smoothstep(0.5, 9.0, abs(d))) * fade;
		float wake = smoothstep(6.0, 12.0, -d) * (1.0 - smoothstep(14.0, 31.0, -d));
		ALBEDO = mix(COLOR.rgb, vec3(0.265, 0.240, 0.397), wave) * (1.0 - 0.30 * wake * fade);
		ALPHA = mix(COLOR.a, 0.77, wave);
	} else if (UV.x>0.0 && UV.x<=throttle) {
		ALBEDO=vec3(0.70,0.81,1.0);
		ALPHA=0.90;
	}
}
"""
	var material := ShaderMaterial.new()
	material.shader=shader
	body=MeshInstance3D.new()
	body.name="PanoramicDisplay"
	body.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override=material
	view.add_child(body)
	horizon=MeshInstance3D.new()
	horizon.name="WorldAttitudeRails"
	horizon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	horizon.material_override=material
	view.add_child(horizon)
	compass_ends=MeshInstance3D.new()
	compass_ends.name="CompassEnds"
	compass_ends.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	compass_ends.material_override=material
	compass_ends.visible=false
	view.add_child(compass_ends)
	for side:float in [-1.0,1.0]:
		_compass_terminal(side)
	compass_ends.mesh=_finish_mesh()
	compass_ticks=MeshInstance3D.new()
	compass_ticks.name="CompassGraduations"
	compass_ticks.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	compass_ticks.material_override=material
	compass_ends.add_child(compass_ticks)
	_build_world_rails()
	composite=TextureRect.new()
	composite.mouse_filter=Control.MOUSE_FILTER_IGNORE
	composite.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	composite.texture=view.get_texture()
	add_child(composite)

func _triangle(a: Vector3,b: Vector3,c: Vector3,color: Color) -> void:
	_vertices.append(a*RADIUS)
	_vertices.append(b*RADIUS)
	_vertices.append(c*RADIUS)
	for i in 3: _colors.append(color)

func _line(points: PackedVector3Array,width: float,color: Color) -> void:
	for i in points.size()-1:
		var a := points[i]
		var b := points[i+1]
		var tangent := b-a
		if tangent.length_squared()<0.00000001: continue
		var offset := tangent.cross(a+b).normalized()*deg_to_rad(width)*0.5
		_triangle((a-offset).normalized(),(a+offset).normalized(),(b+offset).normalized(),color)
		_triangle((a-offset).normalized(),(b+offset).normalized(),(b-offset).normalized(),color)

func _finish_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=_vertices
	arrays[Mesh.ARRAY_COLOR]=_colors
	# Each throttle lamp is a two-triangle quad. Only its threshold is static.
	if not _lamp_thresholds.is_empty() or not _tape_faces.is_empty() or _rail_range.y > 0:
		var uv:=PackedVector2Array()
		uv.resize(_vertices.size())
		for k in range(_rail_range.x, _rail_range.y): uv[k]=Vector2.LEFT
		_rail_range=Vector2i.ZERO
		for start:int in _lamp_thresholds:
			for k in 6: uv[start+k]=Vector2(_lamp_thresholds[start],0)
		for face in _tape_faces:
			for k in range(int(face.x), int(face.y)): uv[k]=Vector2(2.0+face.w,face.z)
		_tape_faces.clear()
		arrays[Mesh.ARRAY_TEX_UV]=uv
		_lamp_thresholds.clear()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_vertices=PackedVector3Array()
	_colors=PackedColorArray()
	return mesh

func _latitude(el: float, width: float, color: Color) -> void:
	var points := PackedVector3Array()
	for a in 181: points.append(sphere_dir(a*2,el))
	_line(points,width,color)

func _meridian(az: float, width: float, color: Color) -> void:
	var points := PackedVector3Array()
	for n in 85: points.append(sphere_dir(az,-84+n*2))
	_line(points,width,color)

func _glyph(az: float,el: float,offsets: Array) -> PackedVector3Array:
	var normal := sphere_dir(az,el)
	var right := normal.cross(Vector3.UP)
	if right.length_squared()<0.0001: right=Vector3.RIGHT
	right=right.normalized()
	var up := right.cross(normal).normalized()
	var points := PackedVector3Array()
	for p: Vector2 in offsets:
		points.append((normal+right*tan(deg_to_rad(p.x))+up*tan(deg_to_rad(p.y))).normalized())
	return points

func _symbol(az: float,el: float,offsets: Array,width: float,color: Color) -> void:
	_line(_glyph(az,el,offsets),width,color)

func _patch(az: float,el: float,offsets: Array,color: Color) -> void:
	var points := _glyph(az,el,offsets)
	for i in range(1,points.size()-1): _triangle(points[0],points[i],points[i+1],color)

func _circle(az: float,el: float,radius: float,width: float,color: Color) -> void:
	var points: Array=[]
	for n in 97:
		var a := float(n)*TAU/96
		points.append(Vector2(cos(a),sin(a))*radius)
	_symbol(az,el,points,width,color)

func _build_body() -> void:
	if family == 3:
		_build_gp03_body()
		return
	if family == 2:
		_build_neue_cabin()
		return
	var ink := Color(0.63,0.67,0.75,0.54) if family==0 else Color(0.64,0.61,0.80,0.54)
	var faint := Color(ink,0.16)
	# Thin seams indicate display sectors, never opaque window pillars.
	for quadrant in 4:
		for side: float in [-1.0,1.0]:
			var az := quadrant*90+side*32
			if not film_xi:
				_meridian(az,0.075,faint)
				_meridian(az+side*0.65,0.075,faint)
			# The reference has an inset band of clipped slats next to each seam.
			for n in (0 if film_xi else 54):
				var el := -79+n*3.0
				var slat := [Vector2(side*0.9,-0.8),Vector2(side*2.8,-0.65),Vector2(side*3.1,-0.35),Vector2(side*2.9,0.55),Vector2(side*1.0,0.8),Vector2(side*0.75,0.45)]
				_patch(az,el,slat,Color(0.20,0.23,0.32,0.11))
				_symbol(az,el,[slat[0],slat[1],slat[2]],0.045,Color(ink,0.10))
			for n in (0 if film_xi else 61):
				var el := -75+n*2.5
				var length := 1.1 if n%4==0 else 0.5
				_line(PackedVector3Array([sphere_dir(az,el),sphere_dir(az+side*length,el)]),0.11,ink)
	# Double bus with U-shaped expansion joints and a muted inner conductor.
	_equatorial_bus(ink,faint)
	for quadrant in 4:
		var az := float(quadrant)*90
		# Repeated angular display glyphs also exist behind the pilot.
		for side: float in [-1.0,1.0]:
			for n in 2:
				var x := side*(7.0+n*4.0)
				var shape := [Vector2(x-side*1.3,0.8),Vector2(x-side*0.6,1),Vector2(x+side*1.2,0.25),Vector2(x+side*1.2,-0.25),Vector2(x-side*0.6,-1),Vector2(x-side*1.3,-0.8),Vector2(x-side*1.3,0.8)]
				_patch(az,26,shape.slice(0,6),Color(ink,0.10))
				_symbol(az,26,shape,0.13,ink)
				var inset: Array=[]
				for point: Vector2 in shape: inset.append(Vector2(x,0)+(point-Vector2(x,0))*0.72)
				_symbol(az,26,inset,0.08,faint)
				for k in 2:
					_symbol(az,26,[Vector2(x-side*(0.65-k*0.3),-0.25),Vector2(x+side*(0.10+k*0.2),0),Vector2(x-side*(0.65-k*0.3),0.25)],0.07,Color(ink,0.34))
		_symbol(az,26,[Vector2(-1,0.8),Vector2(0,-0.5),Vector2(1,0.8)],0.15,ink)
		_symbol(az,26,[Vector2(-3,-1.5),Vector2(3,-1.5)],0.08,faint)
		for side: float in [-1.0,1.0]:
			for row in 2:
				for col in 3:
					var x := side*(15.5+col*0.8)
					var y := -2+row*0.8
					_patch(az,26,[Vector2(x,y),Vector2(x+0.35,y),Vector2(x+0.35,y+0.35),Vector2(x,y+0.35)],Color(ink,0.2))
	# Clipped, tapered petals match the side-view monitor instead of rectangular wedges.
	for az: float in [90,180,270]:
		for n in 84:
			var a := float(n)*TAU/84
			var p := Vector2(cos(a),sin(a))*22.0
			_patch(az,0,[p+Vector2(-0.13,0),p+Vector2(0,0.13),p+Vector2(0.13,0),p+Vector2(0,-0.13)],Color(ink,0.48))
		for n in 20:
			var a := float(n)*TAU/20
			var points := [Vector2.from_angle(a-0.085)*15.2,Vector2.from_angle(a+0.085)*15.2,Vector2.from_angle(a+0.115)*14.5,Vector2.from_angle(a+0.055)*11.0,Vector2.from_angle(a)*10.2,Vector2.from_angle(a-0.055)*11.0,Vector2.from_angle(a-0.115)*14.5]
			_patch(az,0,points,Color(ink,0.19))
			points.append(points[0])
			_symbol(az,0,points,0.055,Color(ink,0.22))
			var notch := [Vector2.from_angle(a-0.012)*14.1,Vector2.from_angle(a+0.012)*14.1,Vector2.from_angle(a+0.01)*13.3,Vector2.from_angle(a-0.01)*13.3]
			_patch(az,0,notch,Color(0.025,0.035,0.06,0.32))
		_circle(az,0,2.7,0.07,Color(ink,0.26))
		_circle(az,0,3.3,0.045,Color(ink,0.12))
		for side: float in [-1.0,1.0]:
			_symbol(az,0,[Vector2(side*0.6,0),Vector2(side*2.1,0)],0.075,Color(ink,0.42))
			_symbol(az,0,[Vector2(0,side*0.6),Vector2(0,side*2.1)],0.075,Color(ink,0.42))
		# Short radial fiducials in the open center preserve the reference's sparse layout.
		for n in 6:
			var a := n*TAU/6+0.2
			_symbol(az,0,[Vector2.from_angle(a)*7.6,Vector2.from_angle(a)*8.7],0.06,Color(ink,0.23))
	# Crown and lower hemisphere have the same calibration language: no polar blind spots.
	for el: float in [-90,90]:
		_circle(0,el,12,0.08,faint)
		for a in 12:
			var p := Vector2.from_angle(a*TAU/12)*12
			_symbol(0,el,[p*0.9,p],0.12,ink)
	if film_xi: _film_scales()
	body.mesh=_finish_mesh()

func _equatorial_bus(ink: Color, faint: Color) -> void:
	if not xi_rails: _bus_lines(ink, -10.0, 6.0)
	_bus_markers(ink, faint, 0.0 if xi_rails else -10.0)  # F5: Xi keeps only the nose markers in the body, on the level line

## Double bus with U-shaped expansion joints and ticks, centred on elevation `el`; `gap` = half-width of the front gap
## (0 = full ring). The cinema compass clips its moving graduations in the shader.
func _bus_lines(ink: Color, el: float, gap: float) -> void:
	var lower := PackedVector3Array()
	var conductor := PackedVector3Array()
	var upper := PackedVector3Array([sphere_dir(gap,el+0.6)])
	var steps := int((360.0-2.0*gap)/2.0)+1
	for n in steps:
		lower.append(sphere_dir(gap+n*2,el-0.6))
		conductor.append(sphere_dir(gap+n*2,el))
	for az in range(10,351 if gap>0 else 361,10):
		upper.append(sphere_dir(az-0.18,el+0.6))
		upper.append(sphere_dir(az-0.18,el+1.05))
		upper.append(sphere_dir(az+0.18,el+1.05))
		upper.append(sphere_dir(az+0.18,el+0.6))
	upper.append(sphere_dir(360-gap,el+0.6))
	var rail:=Color(0.86,0.42,0.60,0.73) if film_xi else Color(ink,0.50)
	var rail_start:=_vertices.size()
	_line(lower,0.12,rail)
	_line(upper,0.12,rail)
	if film_xi: _rail_range=Vector2i(rail_start,_vertices.size())
	_line(conductor,0.06,Color(0.65,0.38,0.47,0.18))
	for n in 144:
		var az := n*2.5
		if gap>0 and (az<gap or az>360-gap): continue
		_line(PackedVector3Array([sphere_dir(az,el+1.0),sphere_dir(az,el+(2.0 if n%4==0 else 1.5))]),0.09,Color(ink,0.45))
		_line(PackedVector3Array([sphere_dir(az,el-0.9),sphere_dir(az,el-(1.5 if n%4==0 else 1.2))]),0.075,Color(ink,0.30))

## Paired clipped end blocks and inward amber chevrons at the front bus gap (body-fixed nose reference).
func _bus_markers(ink: Color, faint: Color, el: float) -> void:
	for side: float in [-1.0,1.0]:
		var center := side*7.5
		var outline := [Vector2(-1.1,-0.7),Vector2(0.4,-1.1),Vector2(1.1,-0.5),Vector2(1.1,0.5),Vector2(0.4,1.1),Vector2(-1.1,0.7),Vector2(-1.1,-0.7)]
		for i in outline.size(): outline[i].x*=side
		_patch(center,el,outline.slice(0,6),Color(ink,0.14))
		_symbol(center,el,outline,0.10,ink)
		_symbol(center,el,[Vector2(-side*0.3,-0.3),Vector2(side*0.3,0),Vector2(-side*0.3,0.3)],0.07,faint)
		_symbol(side*5.3,el,[Vector2(side*0.45,-0.65),Vector2(-side*0.15,0),Vector2(side*0.45,0.65)],0.14,Color(0.86,0.76,0.43,0.58))

func _build_world_rails() -> void:
	if no_graduations:
		horizon.mesh=null
		return
	if family == 3:
		for el: float in [-30,0,30]:
			_latitude(el,0.065,Color(0.28,0.61,1.0,0.16 if el == 0 else 0.055))
		horizon.mesh = _finish_mesh()
		return
	# Attitude rails stay level in world space while the spherical display follows the suit.
	for el: float in [-60,-30,0,30,60]:
		if film_xi and el == 0: continue
		_attitude_band(el)
	for n in 8: _meridian(n*45,0.06,Color(0.7,0.74,0.84,0.06 if xi_rails else 0.075))
	if film_xi:
		horizon.mesh=_finish_mesh()
		_attitude_band(0)
	if xi_rails: _bus_lines(Color(0.63,0.67,0.75,0.54) if family==0 else Color(0.64,0.61,0.80,0.54),0.0,0.0)
	if film_xi: compass_ticks.mesh=_finish_mesh()
	else: horizon.mesh=_finish_mesh()

func _attitude_band(el: float) -> void:
	_latitude(el,0.13 if el==0 else 0.065,Color(0.74,0.77,0.84,0.06 if xi_rails else (0.48 if el==0 else 0.11)))
	for n in 72:
		var a := n*5.0
		_line(PackedVector3Array([sphere_dir(a,el),sphere_dir(a,el+(1.0 if n%6==0 else 0.4))]),0.09,Color(0.74,0.77,0.84,0.06 if xi_rails else 0.26))

func _build_gp03_body() -> void:
	# Physical-looking display rails sit outside the forward aiming corridor.
	var shell := Color(0.55,0.57,0.61,0.94)
	var shadow := Color(0.035,0.044,0.06,0.98)
	var cyan := Color(0.28,0.61,1.0,0.48)
	for el: float in [-35,34]:
		_latitude(el,1.25,shadow)
		_latitude(el,0.82,shell)
		_latitude(el+0.35,0.07,Color(0.83,0.84,0.86,0.8))
		if not no_graduations:
			for az in range(0,360,15):
				_symbol(az,el,[Vector2(0,-0.48),Vector2(0,0.48)],0.12,shadow)
	if no_graduations:
		body.mesh=_finish_mesh()
		return
	# Cyan calibration ladders are short, sparse, and never cross the reticle.
	for az: float in [-25,25,90,180,270]:
		_symbol(az,0,[Vector2(0,-14),Vector2(0,14)],0.075,Color(cyan,0.20))
		for n in range(-7,8):
			_symbol(az,n*2,[Vector2(0,0),Vector2(1.8 if n%5==0 else 0.8,0)],0.09,cyan)
		for el: float in [-22,22]:
			_symbol(az,el,[Vector2(-2,0),Vector2(2,0)],0.10,cyan)
	body.mesh = _finish_mesh()


# Four planar displays in a forward-tapering cabin; only Neue Ziel uses this mesh.
static func neue_faces() -> Dictionary:
	var fl := Vector3(-4.2,-1.5,-8.5)
	var fr := Vector3(4.2,-1.5,-8.5)
	var tl := Vector3(-5.8,2.3,-8.5)
	var tr := Vector3(5.8,2.3,-8.5)
	var bl := Vector3(-8,-5,2)
	var br := Vector3(8,-5,2)
	var ul := Vector3(-8,7,2)
	var ur := Vector3(8,7,2)
	return {"front":[fl,fr,tr,tl],"left":[bl,fl,tl,ul],
		"right":[fr,br,ur,tr],"top":[tl,tr,ur,ul],
		"floor":[bl,br,fr,fl],"rear":[br,bl,ul,ur]}


func _neue_quad(points: Array, color: Color) -> void:
	_triangle(points[0]/RADIUS,points[1]/RADIUS,points[2]/RADIUS,color)
	_triangle(points[0]/RADIUS,points[2]/RADIUS,points[3]/RADIUS,color)


func _neue_beam(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var offset := (b-a).cross((a+b)*0.5).normalized()*width*0.5
	_neue_quad([a-offset,b-offset,b+offset,a+offset],color)


func _neue_display_frame(points: Array) -> void:
	var center := Vector3.ZERO
	for p: Vector3 in points: center += p*0.25
	var inner: Array = []
	for p: Vector3 in points: inner.append(center+(p-center)*0.94)
	# Flat trapezoidal aperture, with straight raised rails around the whole panel.
	for i in 4:
		var j := (i+1)%4
		_neue_quad([points[i],points[j],inner[j],inner[i]],Color(0.13,0.15,0.115,1))
		_neue_beam(inner[i],inner[j],0.055,Color(0.38,0.39,0.28,1))
		_neue_beam(points[i],points[j],0.16,Color(0.035,0.045,0.03,1))
		# Segmented beam sleeves and fasteners track the straight window frame.
		for n in 4:
			var q: Vector3 = points[i].lerp(points[j],0.12+n*0.25)
			var tangent: Vector3 = (points[j]-points[i]).normalized()
			_neue_beam(q-tangent*0.12,q+tangent*0.12,0.23,Color(0.27,0.29,0.21,1))
			_neue_disc(q*0.996,0.042,Color(0.055,0.065,0.04,1))


func _build_neue_cabin() -> void:
	var faces := neue_faces()
	# Exactly four large monitor apertures: forward, left, right and overhead.
	for key in ["front","left","right","top"]:
		_neue_display_frame(faces[key])
	_neue_quad(faces["floor"],Color(0.075,0.09,0.07,1))
	_neue_quad(faces["rear"],Color(0.11,0.13,0.10,1))
	# The overhead equipment bridge is narrow, leaving most of the top display open.
	var roof: Array = faces["top"]
	var l: Vector3 = roof[0].lerp(roof[3],0.24)
	var r: Vector3 = roof[1].lerp(roof[2],0.24)
	_neue_beam(l,r,0.58,Color(0.19,0.21,0.15,1))
	for n in 5:
		var p0 := l.lerp(r,0.40)+Vector3(0,0,0.045*n-0.09)
		var p1 := l.lerp(r,0.60)+Vector3(0,0,0.045*n-0.09)
		_neue_beam(p0,p1,0.018,Color(0.04,0.05,0.035,1))
	# Roof bridge: bevelled central service panel, circular control and side insets.
	var center := (l+r)*0.5
	var along := (r-l).normalized()
	var up := along.cross(center).normalized()
	_neue_quad([center-along*1.5-up*0.28,center+along*1.5-up*0.28,center+along*1.25+up*0.32,center-along*1.25+up*0.32],Color(0.27,0.29,0.21,1))
	_neue_disc(center*0.99,0.19,Color(0.07,0.08,0.055,1))
	_neue_disc(center*0.985,0.115,Color(0.40,0.41,0.29,1))
	for side: float in [-1.0,1.0]:
		var c := center+along*side*2.1
		_neue_beam(c-along*0.34,c+along*0.34,0.24,Color(0.07,0.085,0.055,1))
		for n in 3:
			var q := c+along*(-0.22+n*0.22)
			_neue_beam(q-up*0.07,q+up*0.07,0.025,Color(0.44,0.45,0.32,1))
	# Rear bulkhead seams and service vent remain opaque when looking back.
	for y: float in [-2,0,2,4]:
		_neue_beam(Vector3(-7.5,y,1.98),Vector3(7.5,y,1.98),0.055,Color(0.23,0.25,0.18,1))
	_neue_disc(Vector3(-5,3.6,1.96),0.65,Color(0.055,0.065,0.045,1))
	for n in 6:
		_neue_beam(Vector3(-5.45,3.2+n*0.15,1.94),Vector3(-4.55,3.2+n*0.15,1.94),0.035,Color(0.38,0.40,0.28,1))
	# Small front reticle remains on the front plane, without panoramic rings.
	_neue_beam(Vector3(-0.35,0,-8.49),Vector3(0.35,0,-8.49),0.008,Color(0.7,0.77,0.59,0.6))
	_neue_beam(Vector3(0,-0.25,-8.49),Vector3(0,0.25,-8.49),0.008,Color(0.7,0.77,0.59,0.6))
	body.mesh = _finish_mesh()


func _neue_disc(center: Vector3, radius: float, color: Color) -> void:
	var normal := center.normalized()
	var right := normal.cross(Vector3.UP).normalized()
	if right.length_squared()<0.01: right = Vector3.RIGHT
	var up := right.cross(normal).normalized()
	for n in 16:
		var a := TAU*n/16.0
		var b := TAU*(n+1)/16.0
		_triangle(center/RADIUS,(center+(right*cos(a)+up*sin(a))*radius)/RADIUS,(center+(right*cos(b)+up*sin(b))*radius)/RADIUS,color)



# Hull-fixed etching. The independent world compass and aiming cues retain their transforms.
func _film_scales() -> void:
	var ink:=Color(0.73,0.78,0.98,0.63)
	var dim:=Color(0.61,0.68,0.95,0.41)
	# One closed tape on each side, fixed to the hull through free look.
	for side:float in [-1.0,1.0]:
		_film_tape(side)
	for sector in 4:
		var az:=sector*90.0
		for side:float in [-1.0,1.0]: _film_comb(az+side*32.0,side)
		if sector==0:
			_monitor_cluster()
			continue
		for side:float in [-1.0,1.0]:
			_film_arrow(az+side*9.0,-14.1,side,1.72,ink)
			_film_arrow(az+side*5.25,-14.1,side,1.35,ink)
			for y:float in [-15.9,-12.3]: _film_arrow(az+side*3.8,y,-side,0.67,dim)
			for i in 8:
				var x:=side*(11.3+0.56*(i%4))
				var y:float=-15.5-floori(i/4.0)*0.62
				_patch(az,0.0,[Vector2(x,y),Vector2(x+0.29,y),Vector2(x+0.29,y+0.33),Vector2(x,y+0.33)],ink)
		for row in 3:
			var h:float=-12.4-row*1.9
			var dy:=0.72 if row==0 else -0.72
			_symbol(az,h,[Vector2(-1.1,dy),Vector2.ZERO,Vector2(1.1,dy)],0.14,ink)
		for scale:float in [1.0,0.72,0.43]:
			_symbol(az,-19,[Vector2(-2, -1)*scale,Vector2(0,1.3)*scale,Vector2(2,-1)*scale,Vector2(-2,-1)*scale],0.096,ink)

func _film_arrow(az:float,el:float,side:float,r:float,ink:Color) -> void:
	for ratio:float in [1.0,0.67]:
		var w:=side*r*ratio
		var h:=r*ratio*0.65
		var outline:=[Vector2(-w,-h*0.68),Vector2(-w*0.7,-h),Vector2(w*0.93,-h*0.22),Vector2(w,0),Vector2(w*0.93,h*0.22),Vector2(-w*0.7,h),Vector2(-w,h*0.68),Vector2(-w,-h*0.68)]
		_symbol(az,el,outline,0.106 if ratio==1.0 else 0.069,ink)
		if ratio==1.0: _patch(az,el,outline.slice(0,7),Color(ink,0.078))
	if r>1.0:
		# Inset registration marks stay attached to the spherical symbol.
		for i in 4:
			var x:=side*r*(-0.42+0.18*i)
			var y:=r*(0.159-0.029*i)
			_symbol(az,el,[Vector2(x,-y),Vector2(x,y)],0.064,Color(ink,0.44))

# Front reference at 3x the 569 x 320 crop. The right tape mirrors the left.
# Each row is an independent clipped plate, including the two halves of a split.
const TAPE_PLATES := [
	[20,39,35,15,106,0,128,1,131,10,28,54],
	[31,59,135,15,136,25,126,35,66,79,35,76],
	[86,86,154,36,184,39,199,76,182,99,95,112],
	[77,147,94,126,179,116,187,140,117,189,89,184],
	[134,194,204,149,231,155,243,190,226,211,140,219],
	[121,247,138,230,221,225,227,248,157,291,131,286],
	[172,294,239,255,266,259,277,296,260,315,179,318],
	[156,347,174,326,253,326,255,336,160,360],
	[162,364,256,341,257,352,193,387,164,380],
	[202,389,271,354,295,360,302,396,286,414,207,414],
	[182,437,200,420,278,422,282,446,213,479,189,470],
	[224,482,291,450,318,458,323,494,306,509,228,504],
	[204,525,223,509,298,516,299,525,206,540],
	[207,545,300,530,300,541,234,569,209,560],
	[241,571,310,543,333,552,337,584,318,599,244,595],
	[217,615,238,598,309,606,313,627,243,656,220,645],
	[253,655,321,633,345,643,346,657,254,666],
	[255,670,347,662,348,677,328,691,256,681],
	[227,696,248,683,320,694,321,717,248,741,228,733],
	[258,742,330,723,352,735,353,768,333,781,260,765],
	[230,783,251,769,324,783,324,795,230,795],
	[230,800,325,800,324,812,252,828,230,816],
	[259,829,333,812,354,825,354,858,332,872,259,854],
	[227,868,249,854,323,872,323,899,249,914,227,901],
	[255,917,331,902,352,917,351,949,331,963,255,941],
	[224,965,247,949,320,968,320,991,245,1010,223,997],
	# Forked outriggers and the small inboard tab.
	[41,473,149,423,174,430,176,445,160,448,159,456,42,481],
	[43,486,161,461,165,468,180,465,184,479,167,495,46,496],
	[85,869,201,845,221,857,221,873,203,873,201,880,85,878],
	[85,883,201,885,203,892,221,893,220,906,198,919,85,892],
	[353,640,370,630,440,640,441,665,372,687,355,683,355,669,365,666,364,650,354,651],
]
const TAPE_SLOTS := [
	[268,375,278,371,279,374,269,378],[273,395,283,391,284,394,274,398],
	[126,450,144,445,145,449,127,454],[131,478,151,472,152,476,132,482],
	[236,489,251,485,252,491,237,495],[369,645,380,644,380,648,370,649],
	[371,668,382,666,382,670,372,672],[270,837,284,839,284,845,270,844],
	[173,865,193,866,193,870,173,869],[173,893,192,894,192,898,173,897],
	[320,920,330,922,329,926,319,924],[320,939,330,941,329,945,319,943],
]
const TAPE_FOCAL := 480.0 / tan(PI * 34.0 / 180.0)

func _tape_ray(side:float,x:float,y:float) -> Vector3:
	return Vector3(side*(853.5-x),480.0-y,-TAPE_FOCAL).normalized()

func _tape_plate(side:float,xy:Array,ink:Color,sweep:=false,orbit:=false) -> void:
	var points:=PackedVector2Array()
	var rays:=PackedVector3Array()
	var center:=Vector3.ZERO
	for i in range(0,xy.size(),2):
		points.append(Vector2(xy[i],xy[i+1]))
		var ray:=_orbit_ray(side,xy[i],xy[i+1]) if orbit else _tape_ray(side,xy[i],xy[i+1])
		rays.append(ray)
		center+=ray
	var indices:=Geometry2D.triangulate_polygon(points)
	var start:=_vertices.size()
	for j in range(0,indices.size(),3):
		_triangle(rays[indices[j]],rays[indices[j+1]],rays[indices[j+2]],ink)
	if sweep:
		# Start the sweep at the lowered ring on both curved tapes, including outboard tabs.
		var elevation := atan2(center.y,-center.z)
		var drop := asin(clampf(sin(COMPASS_DROP)*center.length()/Vector2(center.y,center.z).length(),0.0,1.0))
		_tape_faces.append(Vector4(start,_vertices.size(),rad_to_deg(elevation),rad_to_deg(drop)))

# Unroll the unseen arc about the cabin X axis. Match both ends of the
# measured front rail without projecting pixels through the back of the eye.
const TAPE_TOP := 34.4
const TAPE_BOTTOM := 323.4
const TAPE_ROWS := 90

func _orbit_ray(side:float,offset:float,phase:float) -> Vector3:
	var t:=clampf((phase-TAPE_TOP)/(TAPE_BOTTOM-TAPE_TOP),0.0,1.0)
	var latitude:=deg_to_rad(33.25+3.9*cos(PI*t)+offset)
	var angle:=deg_to_rad(phase)
	return Vector3(side*sin(latitude),cos(latitude)*sin(angle),-cos(latitude)*cos(angle))

func _tape_extension(side:float,plate:Color,ink:Color) -> void:
	var step:=(TAPE_BOTTOM-TAPE_TOP)/TAPE_ROWS
	# Alternate the bevel and the lateral stagger. Split plates share a
	# diagonal gap, just like the clipped polygons on the front glass.
	var solid:=[0,0.26,0.22,0.06,1,0.27,1,0.74,0.78,0.94,0,0.73]
	var lower:=[0,0.26,0.22,0.06,1,0.27,1,0.35,0,0.59]
	var upper:=[0,0.68,1,0.44,1,0.74,0.78,0.94,0,0.73]
	for row in TAPE_ROWS:
		var phase:=TAPE_TOP+row*step
		var inner:=1.00 if row%2==0 else 2.24
		var width:=4.42+0.58*row/TAPE_ROWS
		for shape:Array in ([lower,upper] if row%7 in [2,5] else [solid]):
			var xy:=[]
			for k in range(0,shape.size(),2):
				var u:float=shape[k] if row%2==0 else 1.0-shape[k]
				xy.append(inner+width*u)
				xy.append(phase+step*shape[k+1])
			_tape_plate(side,xy,plate,true,true)
	# Exclude the two endpoints already drawn by the front rail and lower window.
	for n in range(1,TAPE_ROWS*4):
		var phase:=TAPE_TOP+n*step/4.0
		var major:=n%10==0
		var half:=0.96 if major else 0.57
		_line([_orbit_ray(side,-half,phase),_orbit_ray(side,half,phase)],0.19 if major else 0.125,ink if major else Color(ink,0.43))

func _film_tape(side:float) -> void:
	var plate:=Color(0.124,0.110,0.196,0.66)
	var ink:=Color(0.73,0.78,0.98,0.63)
	_tape_extension(side,plate,ink)
	for xy in TAPE_PLATES: _tape_plate(side,xy,plate,true)
	for xy in TAPE_SLOTS: _tape_plate(side,xy,Color(0.0005,0.0004,0.002,0.92))
	for pt in [Vector2(6,45),Vector2(16,83),Vector2(139,350),Vector2(147,384),Vector2(188,530),Vector2(193,561),Vector2(214,782),Vector2(214,815)]:
		var dy:float=maxf(0.0,0.004*(815-pt.y))
		_line([_tape_ray(side,pt.x-7,pt.y+dy),_tape_ray(side,pt.x+7,pt.y-dy)],0.24,Color(ink,0.37))
	# Arc-length samples of the scale. Tick ends are normal to the curve.
	var rail:=[Vector2(202,-3),Vector2(246,109),Vector2(279,234),Vector2(310,345),Vector2(345,463),Vector2(363,580),Vector2(373,695),Vector2(378,798),Vector2(376,931),Vector2(371,971)]
	for i in range(rail.size()-1):
		var a:Vector2=rail[i]
		var b:Vector2=rail[i+1]
		var normal:=(b-a).orthogonal().normalized()
		var count:=roundi(a.distance_to(b)/11.5)
		for k in count:
			var at:=a.lerp(b,float(k)/count)
			if absf(at.y-370)<37 or absf(at.y-657)<32 or absf(at.y-935)<36: continue
			var span:=21.0 if k==0 else 12.0
			var l:=at-normal*span
			var r:=at+normal*span
			_line([_tape_ray(side,l.x,l.y),_tape_ray(side,r.x,r.y)],0.19 if k==0 else 0.125,ink if k==0 else Color(ink,0.43))
	_tape_window(side,[303,356,315,344,393,338,401,374,330,403,311,399,308,385,317,382,314,369,304,370])
	_tape_window(side,[356,919,376,905,454,920,452,955,374,965,356,954,356,942,367,941,367,928,356,928])

func _tape_window(side:float,xy:Array) -> void:
	_tape_plate(side,xy,Color(0.082,0.086,0.32,0.74))
	var path:=PackedVector3Array()
	for i in range(0,xy.size(),2): path.append(_tape_ray(side,xy[i],xy[i+1]))
	path.append(path[0])
	_line(path,0.45,Color(0.55,0.53,1.0,0.36))
	_line(path,0.22,Color(0.95,0.91,1.0,0.94))
	for i in 10:
		var ray:=path[0].lerp(path[5],0.46).lerp(path[2].lerp(path[3],0.46),0.36+i*0.033)
		_line([ray,ray+Vector3.UP*0.005],0.074,Color(0.86,0.84,1.0,0.65))

func _film_comb(rail:float,side:float) -> void:
	# Oblique comb visible on the crown in the supplied moving shot.
	for i in 18:
		var t:=float(i)/17.0
		var a:=rail-side*(8+t*18)
		var y:=16.0-2.8*sin(t*PI)
		_symbol(a,y,[Vector2.ZERO,Vector2(side*0.88,0.55+0.7*absf(t-0.5))],0.07,Color(0.61,0.65,0.89,0.31))
	var a:=rail-side*12.7
	_symbol(a,9.6,[Vector2(0,1.14),Vector2(1.05*side,0),Vector2(0,-1.14)],0.135,Color(0.97,0.59,0.46,0.51))


# Trace one half in the reference plate's 740-wide coordinate system.
func _monitor_offset(side:float,x:float,y:float) -> Vector2:
	return Vector2(side*(370-x)*0.033,(85-y)*0.030)*MONITOR_SCALE

# Zero stroke means a solid face. Triangulate concave cutouts before projection.
func _plate(side:float, xy:Array, stroke:float, color:Color) -> void:
	var points:=[]
	for i in range(0,xy.size(),2):
		points.append(_monitor_offset(side,xy[i],xy[i+1]))
	if stroke>0:
		_symbol(0,MONITOR_EL,points,stroke*MONITOR_SCALE,color)
		return
	var indices:=Geometry2D.triangulate_polygon(PackedVector2Array(points))
	var projected:=_glyph(0,MONITOR_EL,points)
	for i in range(0,indices.size(),3):
		_triangle(projected[indices[i]],projected[indices[i+1]],projected[indices[i+2]],color)

func _monitor_cluster() -> void:
	var edge:=Color(0.66,0.76,1,0.65)
	var silver:=Color(0.86,0.91,1,0.82)
	var shade:=Color(0.24,0.32,0.59,0.38)
	var glass:=Color(0.13,0.18,0.36,0.33)
	var outer:=[102,80,165,55,179,61,179,110,166,116,102,98]
	var inner:=[203,59,213,54,239,62,239,68,249,71,253,67,278,74,278,92,253,100,249,96,239,100,239,106,215,115,203,110,203,92,209,89,209,81,203,78]
	for side:float in [-1.0,1.0]:
		for path:Array in [outer,inner]:
			_plate(side,path,0,glass)
			var contour:=path+[path[0],path[1]]
			_plate(side,contour,0.205,Color(0.05,0.08,0.18,0.46))
			_plate(side,contour,0.054,edge)
		_plate(side,[147,64,165,57,177,62,177,109,166,114,146,108,153,104,166,108,172,105,172,66,165,63,154,68],0,edge)
		_plate(side,[156,63,165,60,174,64,174,78],0.065,silver)
		_plate(side,[110,89,144,77,134,85,124,89,145,97],0.077,edge)
		_plate(side,[105,89,135,78],0.039,silver)
		_plate(side,[144,88,158,88],0.049,edge)
		_plate(side,[209,65,215,61,233,67,233,73,248,78,255,74,272,79,272,88,253,94,247,90,232,95,232,102,216,108,209,105,209,97,216,93,216,77,209,74],0,shade)
		_plate(side,[202,77,202,59,213,54,225,58],0.072,silver)
		for j in 4:
			var y:=79+j*3
			_plate(side,[256,y,269-j*2,y],0.038,edge)
		for sign_y:float in [-1.0,1.0]:
			var y0:=84+sign_y*44
			_plate(side,[265,y0-8,285,y0-15,291,y0-12,291,y0-5],0.069,edge)
			_plate(side,[265,y0+8,285,y0+15,291,y0+12,291,y0+5],0.069,edge)
			_plate(side,[262,y0-6,253,y0-3,253,y0+3,262,y0+6],0.067,silver)
			_plate(side,[265,y0,285,y0],0.043,edge)
			var h:=87+sign_y*18
			_plate(side,[129,h,138,h-sign_y*3,146,h+sign_y,138,h+sign_y*4],0,edge)
			_plate(side,[140,h+sign_y*5,148,h+sign_y*2,152,h+sign_y*4,145,h+sign_y*7],0,shade)
		for i in 7:
			var x:=64-(i%4)*20
			var y:=116 if i<4 else 138
			_lamp_thresholds[_vertices.size()]=(i+0.5)/7.0
			_patch(0,MONITOR_EL,[_monitor_offset(side,x,y),_monitor_offset(side,x+11,y),
				_monitor_offset(side,x+11,y+12),_monitor_offset(side,x,y+12)],Color(0.53,0.62,0.89,0.49))
		for x in [99,193]: _plate(side,[x,139,x,150],0.078,edge)
	_plate(-1,[340,162,370,135,400,162,390,162,370,143,350,162],0,Color(1,0.62,0.51,0.72))
	_plate(-1,[325,222,362,173,378,173,415,222,325,222],0.053,edge)
	_plate(-1,[337,216,365,179,375,179,403,216,394,216,372,186,368,186,346,216],0,edge)
	_plate(-1,[353,214,370,195,387,214],0,shade)
	_plate(-1,[363,210,370,202,377,210],0.065,silver)
	if not monitor_label:
		monitor_label=Label3D.new()
		monitor_label.text="MULTI-WALLED\nPANORAMIC MONITOR"
		monitor_label.font_size=40
		monitor_label.pixel_size=0.00153*MONITOR_SCALE
		monitor_label.line_spacing=-6
		monitor_label.outline_size=4
		monitor_label.outline_modulate=Color(0.01,0.025,0.08,0.74)
		monitor_label.modulate=Color(0.74,0.83,1,0.82)
		monitor_label.no_depth_test=true
		monitor_label.render_priority=3
		var normal:=sphere_dir(0,MONITOR_EL)
		monitor_label.basis=Basis(Vector3.RIGHT,Vector3.RIGHT.cross(normal),-normal).scaled_local(Vector3(1.22,0.92,1))
		monitor_label.position=normal*(RADIUS-0.02)
		body.add_child(monitor_label)


# The thick heels meet the cut ends of the compass. Both tips point into the gap.
func _compass_terminal(side:float) -> void:
	var az:=side*(FRONT_GAP_DEG-1.38)
	var edge:=Color(0.69,0.76,0.99,0.68)
	var shine:=Color(0.87,0.9,1,0.81)
	var outline:=[Vector2(side*1.32,1.36),Vector2(side*0.92,1.82),Vector2(-side*1.14,0.48),
		Vector2(-side*1.14,-0.24),Vector2(side*0.86,-1.82),Vector2(side*1.32,-1.42)]
	_patch(az,0,outline,Color(0.11,0.16,0.32,0.68))
	outline.append(outline[0])
	_symbol(az,0,outline,0.17,Color(edge,0.35))
	_symbol(az,0,outline,0.057,shine)
	var inset:=[]
	for v:Vector2 in outline: inset.append(v*0.81)
	_symbol(az,0,inset,0.063,edge)
	for sy:float in [-1.0,1.0]:
		_symbol(az,0,[Vector2(side*1.75,sy*1.58),Vector2(side*1.15,sy*2.08)],0.14,edge)
		_symbol(az,0,[Vector2(side*1.02,sy*0.8),Vector2(side*0.85,sy*1.21),Vector2(side*0.43,sy*0.95)],0.135,shine)
		_symbol(az,0,[Vector2(-side*0.21,sy*0.38),Vector2(-side*0.64,0)],0.113,edge)
		_symbol(az,0,[Vector2(-side*1.59,sy*0.98),Vector2(-side*2.37,0)],0.17,Color(0.99,0.65,0.56,0.72))
	for j in 7:
		var h:=0.57-0.19*j
		_symbol(az,0,[Vector2(side*0.33,h),Vector2(side*(0.59 if j%3==0 else 0.48),h)],0.074,shine)
