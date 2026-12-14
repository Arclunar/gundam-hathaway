extends SceneTree
const View=preload("res://scripts/ui/xi_console_v2.gd")
const Glass=preload("res://scripts/ui/xi_console_glass.gd")
const Optic=preload("res://scripts/ui/xi_contact_optic.gd")
class Contact extends Node3D:
	var alive:=true

var failures:=0
var passed:=0
func check(ok:bool,label:String):
	if not ok: failures+=1
	else: passed+=1
	print("OPTIC ","PASS " if ok else "FAIL ",label)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var origin:=Vector2(132,187)
	for spec in [[View.LOWER_HALF,View.CARD_CUT],[View.UPPER_HALF,View.WELL_CUT],[View.POPUP_HALF,View.ALERT_CUT],[Vector2(65,31),Glass.KEY_CUT],[Vector2(117,29),View.STRIP_CUT]]:
		var half:Vector2=spec[0]
		var poly:=Glass.tapered_hexagon(origin,half,spec[1])
		var mirror:=true
		for pair in [[0,3],[1,2],[5,4]]:
			var a:=poly[pair[0]]-origin
			var b:=poly[pair[1]]-origin
			mirror=mirror and a.is_equal_approx(Vector2(-b.x,b.y))
		check(mirror and poly[2].x>poly[4].x and poly[0].y<origin.y,"horizontal mirror and shorter base "+str(half))
	var reserved: Array[Rect2]=[Rect2(1120,390,236,448),Rect2(1174,774,128,64),Rect2(788,778,344,80)]
	for i in View.OPTIC_CENTERS.size():
		var r:=Rect2(View.OPTIC_CENTERS[i]-View.OPTIC_HALF[i],View.OPTIC_HALF[i]*2)
		check(r.size==(Vector2(712,384) if i==0 else Vector2(528,288)),"window doubled on both axes "+str(i))
		check(Rect2(220,48,1480,875).encloses(r) and reserved.all(func(other):return not r.intersects(other)),"fixed slot clears controls and other windows "+str(i))
		reserved.append(r)
	var shape:=Glass.dial_outline()
	check(shape[0].y==shape[1].y and shape[7].x<shape[0].x and shape[2].x>shape[1].x,"level crown flares to the lower facets")
	check(shape[6].y==shape[5].y and shape[5].y<shape[4].y and shape[4].y==shape[3].y,"flat sill steps down toward the console")
	check(Geometry2D.triangulate_polygon(PackedVector2Array(shape)).size()==18,"socket outline is simple")
	var p:=Node3D.new()
	var a:=Contact.new()
	var b:=Contact.new()
	var view:=Optic.new()
	for n in [p,a,b,view]: root.add_child(n)
	a.position=Vector3(0,0,-4200)
	b.position=Vector3(0,900,0)
	var store={"visible":[a,b],"tracks":{}}
	var ak:=a.get_instance_id()
	var bk:=b.get_instance_id()
	store.tracks[ak]={"kind":"private","identified":false,"id":11,"distance":4200.0}
	store.tracks[bk]={"kind":"SFS","identified":true,"id":12,"distance":900.0}
	view.update_feed(p,store,0.01)
	check(view.track_id==11 and view.caption=="UNKNOWN","unknown contact does not disclose its name")
	store.visible.reverse()
	view.update_feed(p,store,0.42)
	var fov:=view.lens.fov
	check(view.track_id==11 and is_equal_approx(fov,6.0),"order changes do not interrupt a far view")
	a.position=Vector3(0,0,-180)
	view.update_feed(p,store,0.20)
	check(view.lens.fov<fov and view.lens.fov>=5.0 and view.lens.position==p.position,"gentle approach from pilot position")
	store.visible=[b]
	view.update_feed(p,store,0.01)
	check(view.track_id==12 and view.caption=="SFS" and view.lens.global_basis.is_finite(),"loss hands over to visible vertical contact")
	view.update_feed(p,store,3.0)
	check(view.track_id==-1 and view.caption.is_empty() and view.distance==0.0 and view.render_target_update_mode==SubViewport.UPDATE_DISABLED,"timeout stops the viewport and clears the caption")
	store.visible=[a,b]
	view.update_feed(p,store,1.0)
	check(view.track_id==-1,"stale track returning briefly is not a new sighting")
	store.tracks[ak].id=22
	view.update_feed(p,store,0.1)
	check(view.track_id==22,"same instance, new track ID is a new sighting")
	a.alive=false
	view.update_feed(p,store,0.01)
	check(view.track_id==-1 and view.render_target_update_mode==SubViewport.UPDATE_DISABLED,"dead contact drops immediately")
	view.close()
	var pool:=Optic.new()
	pool.multi_window=true
	root.add_child(pool)
	var c:=Contact.new()
	var d:=Contact.new()
	root.add_child(c)
	root.add_child(d)
	c.position=Vector3(20,10,-400)
	d.position=Vector3(30,10,-600)
	a.alive=true
	store.visible=[a]
	pool.update_feed(p,store,0.1)
	store.visible=[b,a]
	pool.update_feed(p,store,1.0)
	var second=pool.feeds()[1]
	for item in [c,d]:
		store.tracks[item.get_instance_id()]={"kind":"MS","identified":true,"id":13 if item==c else 14,"distance":item.position.length()}
	store.visible=[c,b,d,a]
	pool.update_feed(p,store,0.1)
	check(pool.feeds().size()==3 and pool.track_id==22 and second.track_id==12 and pool.feeds()[2].track_id==13,"three stable windows, overflow waits")
	store.visible=[d,c,a]
	var saved_eye=second.lens.global_transform
	b.position=Vector3(30,800,-50)
	pool.update_feed(p,store,0.4)
	check(second.held and second.track_id==12 and second.lens.global_transform==saved_eye and second.render_target_update_mode==SubViewport.UPDATE_DISABLED,"occlusion freezes only the missing slot")
	store.visible=[d,c,b,a]
	pool.update_feed(p,store,3.4)
	check(not second.held and second.track_id==12 and second.lens.global_transform!=saved_eye,"reacquisition keeps slot and original timer")
	check(pool.track_id==22 and pool.feeds()[1]==second and second.track_id==12,"arrival and sorting cannot shorten a five-second hold")
	pool.update_feed(p,store,0.2)
	check(pool.track_id==14 and second.track_id==12 and pool.feeds()[2].track_id==13,"only expired slot is reused")
	pool.update_feed(p,store,1.0)
	check(pool.track_id==14 and second.track_id==-1 and pool.feeds()[2].track_id==-1,"independent expiration")
	pool.close()
	check(pool.feeds().all(func(slot):return slot.track_id==-1 and slot.render_target_update_mode==SubViewport.UPDATE_DISABLED),"closing stops every camera")
	for n in [p,a,b,c,d,view,pool]:n.free()
	print("OPTIC RESULTS ",passed," passed ",failures," failed")
	quit(int(failures!=0))
