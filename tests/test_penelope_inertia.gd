extends SceneTree
var failed := 0
func _initialize(): call_deferred("_run")
func check(ok:bool,msg:String):
	print("PASS " if ok else "FAIL ",msg)
	if not ok: failed+=1

func _run():
	var motion=load("res://scripts/flight/penelope_movie_motion.gd")
	for hz:int in [30,60,120]:
		var m=motion.new()
		m._leg_bones.append(0)
		var dt:=1.0/hz
		var jitter:=0.0
		var speed:=0.0
		var previous:=0.0
		for i in hz*2:
			var sign_f:=1.0 if int(i*10.0/hz)%2==0 else -1.0
			m.step_legs(Vector3.FORWARD*200*sign_f,dt,true)
			if i>=hz: jitter=maxf(jitter,absf(m._leg_pitch))
		check(jitter<0.04,"%d Hz alternating acceleration peak %.4f"%[hz,jitter])
		previous=m._leg_pitch
		for i in hz*2:
			m.step_legs(Vector3.FORWARD*200,dt,true)
			speed=maxf(speed,absf(m._leg_pitch-previous)*hz)
			previous=m._leg_pitch
		check(m._leg_pitch>0.98 and speed<1.66,"sustained sweep %.4f peak %.4f/s"%[m._leg_pitch,speed])
		var backtrack:=0.0
		for i in hz*2:
			m.step_legs(Vector3.ZERO,dt,true)
			backtrack=maxf(backtrack,m._leg_pitch-previous)
			previous=m._leg_pitch
			if i==hz/3: check(m._leg_pitch>0.5,"inertia after release %.4f"%m._leg_pitch)
		check(backtrack<.001 and absf(m._leg_pitch)<.005,"smooth return %.4f"%m._leg_pitch)
	var stage:=Node3D.new()
	root.add_child(stage)
	var camera:=Camera3D.new()
	stage.add_child(camera)
	camera.make_current()
	var script=load("res://scripts/simulation/xi_beam.gd")
	for pink in [true,false,true]:
		var x:= -170.0 if pink else 170.0
		var origin:=Vector3(x,0,-600)
		var ray=script.spawn(stage,stage,origin,Vector3.FORWARD,Vector3(x,0,-900),true,1.0,pink)
		ray.set_process(false)
		ray._process(.095)
		var ring=ray._impact[1]
		var flash=ray._impact[0]
		check(ring.visible and (ring.modulate.r>ring.modulate.g)==pink,"distant ring "+str(ring.modulate))
		check((flash.modulate.r>flash.modulate.g)==pink,"impact flash "+str(flash.modulate))
		if stage.get_child_count()>3: ray.free()
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://work/penelope/FOLD1214/FOLD1214_distant_rings.png")
	quit(1 if failed else 0)
