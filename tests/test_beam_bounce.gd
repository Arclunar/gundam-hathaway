extends SceneTree
## Render geometry tests. Freeze all emitters so no physics or damage runs.
const Bounce=preload("res://scripts/world/beam_bounce.gd")
var passed:=0
var failed:=0
var field
var stage:=Node3D.new()

func check(ok:bool,message:String):
	if ok: passed+=1
	else: failed+=1
	print("BOUNCE ", "PASS " if ok else "FAIL ",message)

func _initialize() -> void: call_deferred("_run")

func _count() -> int:
	field._process(0.0)
	var n:=0
	for l in field._lights:
		if l.visible: n+=1
	return n

func _run():
	root.add_child(stage)
	stage.process_mode=Node.PROCESS_MODE_DISABLED
	var unit:=Node3D.new()
	stage.add_child(unit)
	unit.add_to_group("beam_receivers")
	var beam=load("res://scripts/simulation/xi_beam.gd")
	var shooter:=Node3D.new()
	stage.add_child(shooter)
	var ray=beam.spawn(stage,shooter,Vector3(0,0,500),Vector3.FORWARD,Vector3(0,0,-500),false,1,true)
	ray.age=.067
	await process_frame
	await process_frame
	field=root.get_node("BeamBounce")
	check(_count()==1 and field._lights[0].light_color.r>field._lights[0].light_color.g,"pink at the middle of a long segment")
	unit.position=Vector3(0,0,-600)
	check(_count()==0,"no spill beyond a finite endpoint")
	unit.position=Vector3(72,0,-50)
	check(_count()==0,"no distant spill")
	unit.position=Vector3(4,0,0)
	ray.age=.23
	check(_count()==0,"flash expires before beam afterimage")
	ray.sustain(Vector3(0,0,10),Vector3.FORWARD,Vector3(0,0,-10))
	check(_count()==1 and ray.bounce_strength()>.8,"sustained ray stays lit")
	ray.sustain(Vector3(130,0,10),Vector3.FORWARD,Vector3(130,0,-10))
	check(_count()==0,"stream follows new position")
	ray.free()
	check(_count()==0 and not field.is_processing(),"idle field sleeps after deletion")
	var projectile=load("res://scripts/combat/projectile.gd")
	var tracer=projectile.beam(stage,Vector3.ZERO,Vector3.FORWARD,shooter)
	await process_frame
	check(_count()==0,"zero-length tracer is hidden")
	tracer.travelled=30.0
	tracer._sync_tracer()
	check(_count()==1,"moving tracer uses its visible length")
	tracer.free()
	var slug=projectile.vulcan(stage,Vector3.ZERO,Vector3.FORWARD,shooter)
	slug.travelled=30.0
	slug._sync_tracer()
	await process_frame
	check(_count()==0,"ordinary tracers excluded")
	slug.free()
	for source in ["beam_cannon","funnel_beam","thunderbolt_beam"]:
		var cannon=load("res://scripts/combat/"+source+".gd").new()
		cannon.shooter=shooter
		stage.add_child(cannon)
		cannon._core.visible=true
		cannon._core.scale.y=400.0
		cannon._core.position.y=190.0
		await process_frame
		check(_count()==1,source+" uses scaled local Y")
		cannon.hide()
		check(_count()==0,source+" hidden parent")
		cannon.free()
	var fx=load("res://scripts/world/fx.gd")
	var saber=fx.beam_blade_pair(15.0,10.0,Color.GREEN)
	stage.add_child(saber)
	await process_frame
	check(_count()==1 and field._lights[0].light_color.g>field._lights[0].light_color.r,"double blade registered before tree entry")
	saber.free()
	var salvo:=MultiMeshInstance3D.new()
	salvo.multimesh=MultiMesh.new()
	salvo.multimesh.transform_format=MultiMesh.TRANSFORM_3D
	salvo.multimesh.mesh=CylinderMesh.new()
	salvo.multimesh.instance_count=2
	salvo.multimesh.set_instance_transform(0,Transform3D(Basis.IDENTITY,Vector3(0,0,150)))
	salvo.multimesh.set_instance_transform(1,Transform3D.IDENTITY)
	stage.add_child(salvo)
	Bounce.register(salvo,Color.WHITE)
	await process_frame
	check(_count()==1,"cinematic MultiMesh reads each instance")
	salvo.multimesh.visible_instance_count=1
	var returned:=salvo.multimesh.get_instance_transform(0).origin
	if DisplayServer.get_name()=="headless" and returned.distance_to(Vector3(0,0,150))>.01:
		print("BOUNCE SKIP dummy backend returned ",returned," for MultiMesh position (0,0,150), use Vulkan for visibility")
	else:
		check(_count()==0,"hidden salvo instances excluded")
	salvo.free()
	var line=beam.spawn(stage,shooter,Vector3(0,0,500),Vector3.FORWARD,Vector3(0,0,-3500),false)
	for i in 24:
		var target:=Node3D.new()
		stage.add_child(target)
		target.add_to_group("beam_receivers")
		target.position=Vector3(0,0,-110.0*(i+1))
	await process_frame
	check(_count()==Bounce.MAX_LIGHTS and field.get_child_count()==Bounce.MAX_LIGHTS,"bounded simultaneous lights")
	line.free()
	stage.free()
	check(_count()==0 and field._sources.is_empty() and not field.is_processing(),"no live lights or stale references")
	print("BOUNCE RESULT ",passed," passed ",failed," failed")
	quit(int(failed!=0))
