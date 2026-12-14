extends RefCounted
## Inverted panoramic target monitor. Reuses the existing camera and viewport.
static func rect(view: Vector2) -> Rect2:
	var scale := minf(1.0,minf(view.x/1600.0,view.y/900.0))
	var height := 208.0*scale
	var width := height/0.8660254
	return Rect2(Vector2(42,maxf(92,view.y*0.11)),Vector2(width,height))

static func vertices(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,r.position+Vector2(r.size.x,0),r.position+Vector2(r.size.x*0.5,r.size.y)])

static func corners(h, points: PackedVector2Array, col: Color) -> void:
	for i in 3:
		var a := points[i]
		var b := points[(i+1)%3]
		h.draw_line(a,a.lerp(b,0.27),col,UILayout.LINE_STRUCT,true)
		h.draw_line(a.lerp(b,0.73),b,col,UILayout.LINE_STRUCT,true)

static func draw(h, texture: Texture2D) -> void:
	var r := rect(h.size)
	var intro: float = preload("res://scripts/ui/magnifier_intro.gd").progress(h._mag_intro_age)
	var reveal := smoothstep(0.0,0.32,intro)
	var growth := 0.88+0.12*(1.0-pow(1.0-intro,3.0))
	r = Rect2(r.get_center()-r.size*growth*0.5,r.size*growth)
	var points := vertices(r)
	# Center crop the wide source, preserving its aspect ratio inside this tall monitor.
	var source_aspect := float(texture.get_width())/maxf(texture.get_height(),1)
	var u_span := (r.size.x/r.size.y)/source_aspect
	var uv := PackedVector2Array([Vector2(0.5-u_span*0.5,0),Vector2(0.5+u_span*0.5,0),Vector2(0.5,1)])
	h.draw_polygon(points,PackedColorArray([Color(1,1,1,reveal)]),uv,texture)
	var center := (points[0]+points[1]+points[2])/3.0
	var inset := PackedVector2Array()
	for point: Vector2 in points: inset.append(center+(point-center)*0.94)
	var col := Color(0.68,0.67,0.83,0.78*reveal)
	col = col.lerp(Color(0.80,0.86,1.0,reveal),sin(intro*PI)*0.30)
	corners(h,points,col)
	corners(h,inset,Color(col,0.40))
	# Broken inner triangle echoes the animation without covering the target.
	var inner := PackedVector2Array()
	for point: Vector2 in points: inner.append(center+(point-center)*0.53)
	corners(h,inner,Color(col,0.34))
	preload("res://scripts/ui/magnifier_intro.gd").overlay(h,r,intro,true)
	var distance: float = h.player.global_position.distance_to(h.lock.target.global_position)/1000.0
	h._text_right(Vector2(r.end.x,r.position.y-9),"ZOOM  %.1f km" % distance,11,col)

# A fixed glass aperture. Only the secondary camera follows the selected unit.
# Center of projection is the centroid, a third of the way down the glass.
static func lock_rect(view:Vector2) -> Rect2:
	var height := minf(view.y*0.425,view.x*0.57)
	var span := Vector2(height/0.8660254,height)
	return Rect2(Vector2((view.x-span.x)*0.5,view.y*0.045),span)

static func capture(h) -> void:
	var vp:SubViewport = h._mag_vp
	var lens:Camera3D = h._mag_cam
	var main:Camera3D = h.camera
	var focus:Vector3 = h.lock.target.global_position
	var eye := main.global_position
	var d := eye.distance_to(focus)
	var edge := clampi(ceili(lock_rect(h.size).size.y*4.0/3.0),320, [512,1024,1536][Settings.magnifier_quality])
	if vp.size != Vector2i(edge,edge): vp.size = Vector2i(edge,edge)
	vp.msaa_3d = h.get_viewport().msaa_3d
	lens.cull_mask = main.cull_mask
	lens.environment = h._portrait_env if h._portrait_env != null else main.environment
	var up := main.global_basis.y
	if absf(eye.direction_to(focus).dot(up))>0.997: up = main.global_basis.x
	if d>0.1: lens.look_at_from_position(eye,focus,up)
	else: lens.global_transform = main.global_transform
	var fov := lerpf(14.0,2.6,smoothstep(400.0,3200.0,d))
	lens.set_perspective(fov,minf(18.0,maxf(0.1,d*0.15)),maxf(main.far,d+1500.0))
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE

static func draw_lock(h) -> void:
	var r := lock_rect(h.size)
	var pts := vertices(r)
	var c := (pts[0]+pts[1]+pts[2])/3.0
	var unit := r.size.y/600.0
	var a := smoothstep(0.0,0.16,h._mag_intro_age)
	var uv := PackedVector2Array()
	for point in pts: uv.append(Vector2(0.5,0.5)+(point-c)/(r.size.y*4.0/3.0))
	h.draw_polygon(pts,PackedColorArray([Color(1,1,1,a)]),uv,h._mag_vp.get_texture())
	h.draw_colored_polygon(pts,Color(0.62,0.72,0.96,0.12*a))
	var ice := Color(0.77,0.81,1.0,0.88*a)
	var shade := Color(0.12,0.15,0.27,0.72*a)
	var inner := PackedVector2Array()
	for i in 3:
		var p := pts[i]
		var q := pts[(i+1)%3]
		h.draw_line(p,q,shade,10*unit,true)
		h.draw_line(p,q,Color(ice,0.36*a),1.6*unit,true)
		inner.append(c+(p-c)*0.49)
		var dir := c.direction_to(p)
		for span in [Vector2(32,56),Vector2(114,154)]:
			h.draw_line(c-dir*span.x*unit,c-dir*span.y*unit,Color(ice,0.78*a),5*unit,true)
		for k in range(-3,4):
			var mid := p.lerp(q,0.5+0.035*k)
			var out := (q-p).orthogonal().normalized()
			h.draw_line(mid+out*15*unit,mid+out*(37 if k%3==0 else 26)*unit,Color(ice,0.62*a),2.3*unit,true)
	for i in 3:
		for path in [pts,inner]:
			var tip:Vector2 = path[i]
			var prev:Vector2 = path[(i+2)%3]
			var next:Vector2 = path[(i+1)%3]
			var outer:bool = path==pts
			var span := 0.15 if outer else 0.34
			var apex := c+(tip-c)*(1.09 if outer else 1.0)
			var arm := PackedVector2Array([apex+(prev-tip)*span,apex,apex+(next-tip)*span])
			h.draw_polyline(arm,shade,13*unit,true)
			h.draw_polyline(arm,ice,8*unit,true)
			h.draw_polyline(arm,Color(0.38,0.43,0.65,0.64*a),1.6*unit,true)
	var auto_mode:bool = h.player.has_method("semi_auto") and h.player.semi_auto()
	var fs := maxi(11,roundi(16*unit))
	h._text_right(r.position+Vector2(r.size.x*0.84,32*unit),"AUTO" if auto_mode else "MANUAL",fs,Color(1.0,0.66,0.75,a))
	h._text(r.position+Vector2(r.size.x*0.16,32*unit),"%.2f km"%(h.lock.range_to_target()/1000.0),fs,ice)
