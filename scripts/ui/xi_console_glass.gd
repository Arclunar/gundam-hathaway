extends RefCounted
## Direct canvas geometry at native window resolution, mirrored about the
## centerline of the instrument. All coordinates use the touch design space.
const KEY_CUT := Vector3(0.79,0.66,0.33)

static func tapered_hexagon(center:Vector2, half:Vector2, cut:Vector3) -> PackedVector2Array:
	var top:=half.x*cut.x
	var bottom:=half.x*cut.y
	var y:=half.y*(2.0*cut.z-1.0)
	return PackedVector2Array([center+Vector2(-half.x,y),center+Vector2(-top,-half.y),
		center+Vector2(top,-half.y),center+Vector2(half.x,y),
		center+Vector2(bottom,half.y),center+Vector2(-bottom,half.y)])

static func trace(c:Control, points:Array, ink:String, width:=1.5) -> void:
	c.draw_polyline(PackedVector2Array(points),Color(ink),width,true)

static func plate(c:Control, points:Array, base:String, rim:String) -> void:
	c.draw_colored_polygon(PackedVector2Array(points),Color(base))
	trace(c,points+[points[0]],rim)

static func paint(c:Control) -> void:
	var glass:=Rect2(53,47,1814,986)
	c.draw_rect(glass,Color("050713"))
	for i in 120:
		var t:=float(i)/119
		c.draw_rect(Rect2(53,47+8.2*i,1814,9.2),Color("15193f").lerp(Color("030510"),smoothstep(0,0.79,t)))
	for side in [1.0,-1.0]:
		c.draw_set_transform(Vector2(0 if side>0 else 1920,0),0,Vector2(side,1))
		_half(c)
	c.draw_set_transform(Vector2.ZERO)
	# The three trapezoids sit against the lower facets of the recessed crown.
	trace(c,[Vector2(960,74),Vector2(960,128)],"686fab",7)
	for y in [271,286,301]:
		var w:float=22-(y-264)*0.36
		trace(c,[Vector2(960-w,y),Vector2(960,y+9),Vector2(960+w,y)],"565f94",2)
	for y in [214,813]:
		for i in [-1,0,1]:
			var center:=Vector2(960+78*i,y+(20 if i==0 else -12))
			var sy:float=1 if (i==0)==(y==214) else -1
			var outline:=[]
			for v:Vector2 in [Vector2(-42,20),Vector2(-25,-28),Vector2(25,-28),Vector2(42,20),Vector2(30,31),Vector2(-30,31)]:
				outline.append(center+Vector2(v.x,v.y*sy))
			plate(c,outline,"292f5d","080f2d")
			var inner:=[]
			for v:Vector2 in outline: inner.append(center+(v-center)*0.83)
			plate(c,inner,"41487a","727ab0")
			trace(c,[inner[0],inner[1],inner[2]],"959ecd",2.1)
			for j in 5:
				var at:=center+Vector2((j-2)*7,sy*14)
				c.draw_line(at,at+Vector2(0,-sy*(8 if j==2 else 4)),Color("a4add7"),1.6,true)
			trace(c,[center+Vector2(-12,-sy*5),center+Vector2(0,-sy*16),center+Vector2(12,-sy*5)],"a5b4e5",2)
	for i in 74:
		var x:=82+i*24
		c.draw_line(Vector2(x,915),Vector2(x+6,923),Color("42466e"),1.2,true)
	for i in 3:
		c.draw_line(Vector2(939+i*17,973),Vector2(949+i*17,983),Color("aa7681"),2,true)

static func _half(c:Control) -> void:
	# Stepped top rail, notched shoulder, nested collar and lower chin.
	var rail:=[Vector2(230,93),Vector2(261,124),Vector2(720,124),Vector2(824,167),Vector2(903,167),Vector2(928,195),Vector2(960,195)]
	trace(c,rail,"07091b",24)
	trace(c,rail,"353d6e",17)
	trace(c,rail,"111636",10)
	trace(c,rail,"8994c7",2)
	var flange:=[]
	for v:Vector2 in rail: flange.append(v+Vector2(0,14))
	trace(c,flange,"485382",3)
	for i in 3:
		var x:=840+i*32
		trace(c,[Vector2(x,96),Vector2(x+15,111),Vector2(x+30,96)],"777ea9",2)
	for i in 10:
		var p:=Vector2(957-i*5,169)
		c.draw_line(p,p-Vector2(0,10 if i%4==0 else 5),Color("7782ac"),1.3,true)
	# Thin reflective facets along the side rails, behind all live keys.
	plate(c,[Vector2(56,52),Vector2(135,52),Vector2(136,442),Vector2(240,468),Vector2(211,537),Vector2(56,616)],"48539439","666faf44")
	for i in 36:
		var y:=112+i*8
		if y>270 and y<353: continue
		trace(c,[Vector2(218,y),Vector2(237,y-11)],"535d8b",1.1)
	for i in 9:
		var p:=Vector2(237+6*i,340+11*i)
		c.draw_line(p,p+Vector2(17,-7),Color("6e7dab"),1.3,true)
	for i in 7:
		var p:=Vector2(838-i*9,346+53*i)
		trace(c,[p,p+Vector2(6,-6),p+Vector2(12,0)],"546291",1.25)
	# Fine vertical traces in the unused margins of the two data bays.
	for i in 4:
		var x:=439+i*7
		trace(c,[Vector2(x,410),Vector2(x,507),Vector2(x+99,683),Vector2(x+99,720)],"424d7a80",1.0)
	for i in 24:
		var p:=Vector2(742+8*i,756)
		c.draw_line(p,p-Vector2(0,9 if i%6==0 else 3),Color("49517b"),1.2,true)
	for i in 4:
		trace(c,[Vector2(752+19*i,93),Vector2(777+19*i,118)],"515886",2)
	for i in 34:
		var p:=Vector2(287+i*12,109)
		c.draw_line(p,p-Vector2(0,12 if i%5==0 else 5),Color("596496"),1.1,true)
	for i in 6:
		var p:=Vector2(151,130+i*79)
		var rim:=tapered_hexagon(p,Vector2(65,31),KEY_CUT)
		plate(c,Array(rim),"1c2245","424972")
		var inner:=tapered_hexagon(p,Vector2(59,26),KEY_CUT)
		for k in [0,3]:
			trace(c,[inner[(k+5)%6],inner[k],inner[k+1]],"626891",1.3)
	var collar:=[Vector2(273,407),Vector2(307,450),Vector2(452,450),Vector2(632,716),Vector2(581,797),Vector2(615,871),Vector2(960,871)]
	trace(c,collar,"070819",32)
	trace(c,collar,"30355d",23)
	trace(c,collar,"505a8b",15)
	trace(c,collar,"1b2041",11)
	trace(c,collar,"747da7",1.4)
	trace(c,[Vector2(58,636),Vector2(227,550),Vector2(247,405),Vector2(206,315),Vector2(281,201),Vector2(318,201)],"414973",6)
	trace(c,[Vector2(58,624),Vector2(218,544),Vector2(236,402),Vector2(195,313),Vector2(275,191)],"6775a3",1.5)
	trace(c,[Vector2(224,515),Vector2(161,611),Vector2(104,611)],"576089",2)
	trace(c,[Vector2(560,766),Vector2(650,766),Vector2(717,843),Vector2(904,843)],"59638a",3)
	trace(c,[Vector2(576,753),Vector2(660,753),Vector2(725,832),Vector2(849,832)],"282d56",4)
	for i in 12:
		var p:=Vector2(713+i*15,868)
		c.draw_line(p,p+Vector2(0,8 if i%4==0 else 4),Color("8585ae"),1.3,true)
	for i in 9:
		var p:=Vector2(335+i*17,829)
		c.draw_line(p,p+Vector2(12 if i%2==0 else -12,16),Color("57618d"),1.4,true)
	# The recessed dial sits in a folded metal socket. The body of the
	# socket mirrors across the cockpit, not about its own vertical axis.
	_dial_socket(c)

# The two large lower castings have a short, level crown and long flared
# sides. Coordinates are the left half of the glass, mirrored by _half.
# A second, stepped sill overlaps the dial. It isn't part of the card cut.
static func dial_outline() -> Array:
	return [Vector2(306,443),Vector2(456,443),Vector2(656,731),
		Vector2(555,814),Vector2(367,814),Vector2(316,776),
		Vector2(223,776),Vector2(121,703)]

static func _dial_socket(c:Control) -> void:
	var at:=Vector2(398,665)
	var wall:=dial_outline()
	var shadow:=[]
	for v:Vector2 in wall: shadow.append(v+Vector2(0,13))
	plate(c,shadow,"090b19","050610")
	plate(c,wall,"202440","0a0d23")
	var inset:=[Vector2(316,458),Vector2(447,458),Vector2(633,725),
		Vector2(547,798),Vector2(372,798),Vector2(321,761),
		Vector2(228,761),Vector2(142,699)]
	plate(c,inset,"303458","4c5381")
	plate(c,[Vector2(331,488),Vector2(435,488),Vector2(601,728),
		Vector2(528,782),Vector2(376,782),Vector2(325,742),
		Vector2(234,742),Vector2(176,694)],"0e1127","151831")
	var crown:=[Vector2(150,693),Vector2(316,458),Vector2(447,458),Vector2(632,724)]
	trace(c,crown,"191c3d",13.0)
	trace(c,crown,"636697",6.0)
	trace(c,[Vector2(167,694),Vector2(324,475),Vector2(440,475),Vector2(612,725)],"444974",3.5)
	trace(c,[Vector2(287,432),Vector2(306,443),Vector2(456,443),Vector2(656,731)],"8284bd",2.6)
	# Dark horizontal throat, angled retaining tabs, separate from the ring.
	trace(c,[Vector2(277,546),Vector2(328,492),Vector2(433,492),Vector2(464,534)],"080a1d",7)
	trace(c,[Vector2(277,546),Vector2(328,492),Vector2(433,492),Vector2(464,534)],"343859",2)
	for i in 13:
		var start:=Vector2(334+7*i,510)
		trace(c,[start,start+Vector2(0,7 if i%4==0 else 4)],"555780",1.4)
	for i in 3:
		var pos:=Vector2(235+16*i,405)
		trace(c,[pos,pos+Vector2(28,36),pos+Vector2(3,79)],"33385b",7 if i==1 else 4)
	# Broad stepped purple annuli, with a dark separation between rings.
	c.draw_circle(at,130,Color("070818"),true,-1.0,true)
	for ring in [[124,"26243e"],[118,"343051"],[107,"3e3453"],[98,"251f38"],
			[94,"423251"],[88,"221b33"],[83,"714b62"],[77,"422f47"],[70,"161427"]]:
		c.draw_circle(at,ring[0],Color(ring[1]),true,-1.0,true)
	for radius in [115,103,91,80,73]:
		c.draw_arc(at,radius,0,TAU,176,Color("0e102791"),1.7,true)
	for i in 12:
		var a:=TAU*i/12.0+0.06
		var d:=Vector2.from_angle(a)
		c.draw_arc(at,110,a,a+0.46,24,Color("58507699"),1.75,true)
		c.draw_arc(at,85,a,a+0.42,24,Color("92657d"),2.6,true)
		c.draw_line(at+d*88,at+d*117,Color("101129ba"),1.45,true)
		c.draw_line(at+d*83,at+d*91,Color("17152b"),3.8,true)
	# The sloping outside corner ends in a flat shelf and one step down
	# to the center console. The recessed lower arc stays visible above it.
	var lower:=[Vector2(137,691),Vector2(234,751),Vector2(324,751),
		Vector2(374,788),Vector2(545,788),Vector2(635,713),
		wall[2],wall[3],wall[4],wall[5],wall[6],wall[7]]
	plate(c,lower,"232743","161832")
	trace(c,lower.slice(0,6),"484f7b",4.0)
	trace(c,[Vector2(125,702),Vector2(225,774),Vector2(317,774),
		Vector2(368,812),Vector2(554,812),Vector2(654,731)],"363c61",2.7)
	for i in 4:
		var x:=243+i*16
		plate(c,[Vector2(x,759),Vector2(x+8,759),Vector2(x+12,767),Vector2(x+4,767)],"12162c","292e4a")
	for x in [389,495]:
		c.draw_rect(Rect2(x,805,13,9),Color("0a0c20"))
	trace(c,[Vector2(532,770),Vector2(548,748),Vector2(564,770),Vector2(532,770)],"40476b",2.0)
	# The three keys follow the inner quadrant of the ring.
	for j in 3:
		var a:=-1.09+j*0.688
		var p:=at+Vector2.from_angle(a)*98
		var shape:=[]
		for v:Vector2 in [Vector2(-30,-6),Vector2(11,-33),Vector2(25,-26),
				Vector2(25,26),Vector2(11,33),Vector2(-30,6)]:
			shape.append(p+v.rotated(a))
		plate(c,shape,"17192f","090b1d")
		var cap:=[]
		for v:Vector2 in shape: cap.append(v.lerp(p,0.15))
		plate(c,cap,"3b4068","94637c" if j==2 else "616491")
		trace(c,cap.slice(0,3),"676da0",2.3)
		for k in [-1,1]:
			var q:=p+Vector2(4,k*11).rotated(a)
			c.draw_line(q,q+Vector2(8,0).rotated(a),Color("222543"),3,true)
		trace(c,[p+Vector2(3,-5).rotated(a),p+Vector2(-6,0).rotated(a),p+Vector2(3,5).rotated(a)],"929cc4",1.6)
