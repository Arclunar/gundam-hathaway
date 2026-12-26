extends Node3D
## 12-25 user: in VR only the triple screen of film 2 and the all-round picture; no seat, arms or stick.
## Traced on film frames registered to one front view (work/vr/VR-001/vr001_film_rectify*.py): all coordinates below are
## pixels of that view, about twice the film's own resolution. Proportions follow it; the absolute size is an estimate
## from the pilot's hands and helmet. Lettering the film does not resolve is drawn as the strokes one can see.
## Live values only where the film shows changing ones. The key strip can be touched with a VR controller (vr_hands.gd);
## what the keys do is Original and written over them only while a hand is near, so the picture stays the film's.
const GLASS := Vector2(0.60, 0.498) # metres
const SIDE_GLASS := Vector2(0.262, 0.200)
const SIDE_AT := Vector3(0.473, -0.110, 0.047) # from the centre glass, in its plane
const SIDE_YAW := 22.0 # outer edges towards the pilot
const CENTRE_PX := Rect2(0, 0, 1490, 1236)
const SIDE_PX := Rect2(0, 45, 1375, 860)
const MID := 745.0 # axis of symmetry of the centre drawing
const REFRESH := 1.0 / 20.0
const RANGE_M := 6500.0 # same as the desk console's radar
const LINE := Color("5e62ac") # bright lines of the frames
const PALE := Color("9396cc")
const DIM := Color("30336a")
const KEY := Color("6568b4")
const BODY := Color("24275a") # raised plates
const DARK := Color("04050d")
const AMBER := Color("c08468")
const KEYS := [[100, "flak", "防空弹"], [219, "threat", "拦截模式"], [340, "magnifier", "放大镜"], [459, "pilot", "AI 接管"], [576, "recentre", "视角回正"],
	[914, "card", "任务卡"], [1031, "rumble", "震动"], [1150, "pause", "暂停"], [1271, "flare", "干扰弹"], [1390, "reload", "换弹"]] # x on the strip, action, label
const KEY_Y := 1176.0
const KEY_REACH := 52.0 # px, 2 cm
var touch_near := false
var touch_key := -1
var _font: SystemFont
var source # xi_console_v2.gd: the desk console's live values
var player
var _live: Array[Control] = []
var _views: Array[SubViewport] = []
var _paints: Array[ShaderMaterial] = []
var _left := 0.0

func _ready() -> void:
	_screen(self, GLASS, CENTRE_PX, _centre_plate, _centre_live, false, 0.026)
	var red := _box(self, Vector3(0, -GLASS.y * 0.5 - 0.007, 0.008), Vector3(0.152, 0.008, 0.006), Color("ff1408"))
	red.name = "RedBar"
	_box(self, Vector3(0, GLASS.y * 0.5 + 0.026, 0.0), Vector3(0.23, 0.012, 0.022), Color("1b1e1d"))
	for side: float in [-1.0, 1.0]:
		var unit := Node3D.new()
		unit.position = SIDE_AT * Vector3(side, 1, 1)
		unit.rotation_degrees.y = -side * SIDE_YAW
		add_child(unit)
		_screen(unit, SIDE_GLASS, SIDE_PX, _side_plate, _side_live.bind(side), side > 0.0, 0.020)
		# The film's hinge bar under each side screen: ties it to the centre one.
		_box(unit, Vector3(-side * 0.09, -SIDE_GLASS.y * 0.5 - 0.031, -0.025), Vector3(0.17, 0.020, 0.028), Color("2a2f2d"))

func _screen(parent: Node3D, glass: Vector2, px: Rect2, plate: Callable, live: Callable, mirrored: bool, border: float) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(px.size)
	view.disable_3d = true
	view.gui_disable_input = true
	view.msaa_2d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(view)
	_views.append(view)
	for painter: Callable in [plate, live]:
		var c := Control.new()
		c.size = px.size
		c.position = -px.position
		if mirrored:
			c.scale.x = -1.0
			c.position.x = px.size.x + px.position.x
		view.add_child(c)
		c.draw.connect(func(): painter.call(c))
		if painter == live: _live.append(c)
	var quad := QuadMesh.new()
	quad.size = glass
	var ink := _paint(Color.WHITE)
	ink.set_shader_parameter("picture", view.get_texture())
	_mesh(parent, quad, ink)
	_mesh(parent, _frame(glass, border), _paint(Color.WHITE))

func _mesh(parent: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = material
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item

func _paint(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/vr_screen.gdshader")
	m.set_shader_parameter("ink", col)
	_paints.append(m)
	return m

func _box(parent: Node3D, at: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var item := _mesh(parent, mesh, _paint(col))
	item.position = at
	return item

## Chamfered case around a glass: inner lip, raised rim, outer step, side wall, back.
func _frame(glass: Vector2, border: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prior := PackedVector3Array()
	# [out from the glass edge, chamfer, z, colour of the band that ends here]
	for s: Array in [[-0.001, 0.006, 0.001, ""], [0.003, 0.007, 0.006, "14171a"], [border * 0.55, 0.011, 0.011, "4a504b"],
			[border * 0.62, 0.012, 0.007, "1c201f"], [border, 0.016, 0.004, "3a403c"], [border, 0.016, -0.030, "262b29"], [-glass.y * 0.5, 0.0, -0.034, "1a1d1c"]]:
		var h: Vector2 = glass * 0.5 + Vector2.ONE * float(s[0])
		var k: float = s[1]
		var z: float = s[2]
		var ring := PackedVector3Array([Vector3(-h.x + k, h.y, z), Vector3(h.x - k, h.y, z), Vector3(h.x, h.y - k, z), Vector3(h.x, -h.y + k, z),
			Vector3(h.x - k, -h.y, z), Vector3(-h.x + k, -h.y, z), Vector3(-h.x, -h.y + k, z), Vector3(-h.x, h.y - k, z)])
		if not prior.is_empty():
			for i in 8:
				var j := (i + 1) % 8
				var col := Color(s[3]) * float([1.2, 1.1, 0.95, 0.8, 0.7, 0.8, 0.95, 1.1][i])
				col.a = 1.0
				for v: Vector3 in [prior[i], prior[j], ring[j], prior[i], ring[j], ring[i]]:
					st.set_color(col)
					st.add_vertex(v)
		prior = ring
	return st.commit()

func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0 or not is_visible_in_tree(): return
	_left = REFRESH
	var env := get_world_3d().environment
	if env != null: # the grading follows the time of day
		for m in _paints:
			m.set_shader_parameter("exposure", env.tonemap_exposure)
			m.set_shader_parameter("white", env.tonemap_white)
			m.set_shader_parameter("brightness", env.adjustment_brightness if env.adjustment_enabled else 1.0)
			m.set_shader_parameter("contrast", env.adjustment_contrast if env.adjustment_enabled else 1.0)
			m.set_shader_parameter("saturation", env.adjustment_saturation if env.adjustment_enabled else 1.0)
	for c in _live: c.queue_redraw()
	for v in _views: v.render_target_update_mode = SubViewport.UPDATE_ONCE

# ---- drawing helpers
static func _pts(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, flat.size(), 2): out.append(Vector2(flat[i], flat[i + 1]))
	return out

static func _path(c: Control, flat: Array, col: Color, width := 2.0, closed := false) -> void:
	var p := _pts(flat)
	if closed: p.append(p[0])
	c.draw_polyline(p, col, width, true)

static func _area(c: Control, flat: Array, col: Color, rim := Color.TRANSPARENT, width := 2.0) -> void:
	c.draw_colored_polygon(_pts(flat), col)
	if rim.a > 0.0: _path(c, flat, rim, width, true)

## Many separate strokes of one colour: x1, y1, x2, y2, ...
static func _strokes(c: Control, flat: Array, col: Color, width := 4.0) -> void:
	for i in range(0, flat.size(), 4): c.draw_line(Vector2(flat[i], flat[i + 1]), Vector2(flat[i + 2], flat[i + 3]), col, width, true)

## A raised key: dark seat, face, lighter upper edge, pin holes.
static func _key(c: Control, flat: Array, holes := []) -> void:
	_path(c, flat, DARK, 9.0, true)
	_area(c, flat, KEY, Color("7477c0"), 3.0)
	for i in range(0, holes.size(), 2): c.draw_circle(Vector2(holes[i], holes[i + 1]), 5.0, Color("4d5092"), true, -1.0, true)

# ---- centre screen; the right half is written, the left one is its mirror image
func _centre_plate(c: Control) -> void:
	var y := [0, 200, 480, 700, 1110, 1140, 1236]
	var shade := ["161d5e", "1a2160", "131a3c", "070b16", "05060e", "14163c", "15173e"]
	for i in 6:
		var a := Color(shade[i])
		var b := Color(shade[i + 1])
		c.draw_polygon(_pts([0, y[i], 1490, y[i], 1490, y[i + 1], 0, y[i + 1]]), PackedColorArray([a, a, b, b]))
	for side in 2:
		c.draw_set_transform(Vector2(side * MID * 2.0, 0), 0.0, Vector2(1 - side * 2, 1))
		_centre_half(c)
	c.draw_set_transform(Vector2.ZERO)
	c.draw_line(Vector2(MID, 45), Vector2(MID, 92), PALE, 6.0, true)
	_path(c, [738, 134, 752, 134, 754, 143, 745, 151, 736, 143], LINE, 3.0, true)
	_strokes(c, [718, 171, 724, 171, 731, 171, 741, 171, 751, 171, 772, 171], DIM, 4.0)
	_key(c, [727, 222, 763, 222, 785, 278, 775, 300, 715, 300, 705, 278], [722, 279, 768, 279])
	c.draw_line(Vector2(MID, 228), Vector2(MID, 264), Color("c3c5ec"), 4.0, true)
	_area(c, [706, 344, 784, 344, 776, 359, 714, 359], Color("383b78"))
	_path(c, [724, 371, 766, 371, 745, 402], DIM, 4.0, true)
	_key(c, [728, 930, 762, 930, 785, 985, 776, 1010, 714, 1010, 705, 985], [733, 992, 757, 992])
	_strokes(c, [745, 916, 745, 940, 745, 1070, 745, 1090, 745, 1137, 745, 1150, 745, 1201, 745, 1214], PALE, 4.0)
	_strokes(c, [712, 866, 778, 866, 745, 862, 745, 876], DIM, 3.0)
	# the maker's mark between the brackets: visible strokes only
	var rose := Color("8a5a78")
	_path(c, [706, 1181, 706, 1167, 717, 1181, 717, 1167], rose, 3.0)
	_path(c, [735, 1168, 723, 1168, 723, 1181, 735, 1181, 735, 1174, 729, 1174], rose, 3.0)
	_path(c, [750, 1167, 750, 1181, 740, 1181], rose, 3.0)
	_path(c, [756, 1168, 768, 1168, 768, 1181, 756, 1181, 756, 1174, 762, 1174], rose, 3.0)
	_path(c, [774, 1181, 774, 1167, 785, 1181, 785, 1167], rose, 3.0)
	_strokes(c, [709, 1160, 721, 1160, 712, 1188, 782, 1188, 727, 1194, 764, 1194], rose, 2.5)
	for i in 5: c.draw_rect(Rect2(615 - i * 6, 1232 - i * 7, 260 + i * 12, 40), Color(0.75, 0.03, 0.08, 0.10)) # the red bar's glow on the glass

func _centre_half(c: Control) -> void:
	# wide band of the well, going down behind the dial housing
	_area(c, [745, 200, 850, 200, 940, 106, 1268, 106, 1372, 210, 1300, 372, 1238, 510, 1130, 540, 1030, 760, 975, 900, 905, 915, 745, 700], Color("2b2e6430"))
	_path(c, [846, 206, 938, 112, 1266, 112, 1362, 206], Color("272e74"), 18.0)
	_path(c, [1358, 206, 1290, 366, 1236, 500], Color("2a2d62"), 30.0)
	_area(c, [1372, 214, 1398, 205, 1418, 240, 1424, 365, 1424, 425, 1392, 468, 1345, 446, 1312, 500, 1290, 500, 1303, 462, 1262, 480, 1310, 372], Color("0a0f28"))
	_area(c, [745, 592, 868, 592, 868, 690, 875, 770, 878, 880, 906, 915, 890, 1012, 745, 1012], DARK) # dark block in the middle
	# outer strip with its four keys
	_area(c, [1490, 0, 1436, 0, 1436, 18, 1420, 20, 1419, 46, 1456, 72, 1460, 96, 1415, 125, 1415, 140, 1458, 163, 1460, 190, 1417, 214, 1415, 236, 1448, 250, 1448, 270,
		1417, 286, 1417, 311, 1447, 326, 1447, 346, 1425, 364, 1425, 425, 1396, 468, 1370, 520, 1322, 560, 1350, 606, 1490, 536], Color("262a66"))
	_path(c, [1490, 474, 1368, 536, 1334, 552], Color("4d5092"), 14.0)
	for k: Array in [[1396, 72, 1420, 62, 1453, 75, 1455, 98, 1422, 110, 1397, 98], [1396, 162, 1420, 152, 1453, 164, 1455, 190, 1422, 202, 1397, 190],
			[1405, 253, 1425, 246, 1443, 255, 1443, 270, 1424, 279, 1405, 270], [1404, 327, 1423, 320, 1443, 330, 1443, 344, 1424, 353, 1404, 344]]: _key(c, k)
	_strokes(c, [1394, 104, 1412, 113, 1394, 194, 1413, 204, 1402, 276, 1414, 283, 1402, 350, 1413, 357], PALE, 6.0)
	# top rail: two bright lines on a plate
	_area(c, [745, 194, 782, 194, 818, 158, 850, 158, 922, 84, 1254, 84, 1284, 53, 1298, 66, 1264, 101, 936, 101, 846, 192, 800, 204, 788, 216, 745, 216], Color("2a2d62"))
	_path(c, [745, 197, 781, 197, 820, 161, 851, 161, 924, 87, 1255, 87, 1286, 56], LINE, 7.0)
	_path(c, [846, 190, 862, 175, 934, 97, 1262, 97, 1295, 66], LINE, 6.0)
	_path(c, [745, 211, 789, 211, 806, 194, 846, 190], Color("4d5092"), 5.0)
	_strokes(c, [820, 175, 850, 175, 815, 184, 846, 184], Color("4d5092"), 5.0)
	_strokes(c, [982, 88, 1004, 88, 1213, 88, 1236, 88, 1003, 97, 1018, 97], Color("2f3270"), 7.0)
	_path(c, [1376, 212, 1305, 370], LINE, 5.0)
	_path(c, [1365, 210, 1296, 366], Color("4d5092"), 5.0)
	_path(c, [1352, 172, 1394, 209, 1370, 260], LINE, 8.0)
	# <  > mark in the well
	_path(c, [1187, 176, 1160, 207, 1187, 237], LINE, 5.0)
	_path(c, [1192, 184, 1172, 206], Color("4d5092"), 5.0)
	_path(c, [1190, 230, 1178, 216], Color("4d5092"), 5.0)
	_path(c, [1285, 176, 1313, 207, 1287, 237], LINE, 5.0)
	_path(c, [1280, 184, 1300, 206], Color("4d5092"), 5.0)
	_strokes(c, [1198, 205, 1282, 205, 1204, 214, 1264, 214], DIM, 4.0)
	# scales and small marks
	_strokes(c, [758, 62, 778, 83, 785, 83, 803, 62, 808, 62, 828, 83, 833, 83, 850, 66, 843, 83, 865, 65, 862, 83, 880, 66, 855, 107, 904, 58], Color("45487e"), 4.0)
	_strokes(c, [745, 105, 776, 105, 783, 105, 828, 105], Color("4d5092"), 4.0)
	_strokes(c, [980, 62, 980, 75, 1050, 62, 1050, 78, 1172, 62, 1172, 75, 1070, 70, 1160, 70], DIM, 5.0)
	_strokes(c, [1330, 31, 1350, 31, 1353, 60, 1380, 42, 1312, 130, 1325, 116, 1373, 128, 1388, 116, 1377, 134, 1388, 148, 1328, 420, 1362, 408], Color("4d5092"), 5.0)
	_strokes(c, [905, 270, 918, 295, 941, 270, 929, 295, 955, 270, 968, 295, 998, 270, 985, 295, 1012, 270, 1025, 295], DIM, 4.0)
	_path(c, [1030, 330, 1053, 330, 1053, 305], DIM, 5.0)
	_path(c, [1248, 310, 1273, 310, 1273, 338, 1236, 338], DIM, 4.0)
	_strokes(c, [1230, 250, 1256, 250, 1256, 262, 1300, 262, 1134, 330, 1152, 330, 936, 350, 954, 338, 934, 388, 944, 378, 1205, 407, 1240, 407, 1074, 461, 1096, 461, 1131, 464, 1150, 464,
		1152, 480, 1206, 480, 1008, 494, 1024, 498, 1050, 525, 1064, 525, 990, 545, 1000, 545, 984, 586, 996, 590, 1028, 680, 1052, 680, 936, 893, 954, 893], DIM, 5.0)
	_area(c, [780, 365, 797, 367, 768, 431, 752, 431], Color("383b78"))
	_strokes(c, [752, 432, 752, 592], Color("24264a"), 2.0)
	_strokes(c, [810, 611, 866, 611, 810, 834, 860, 834, 810, 846, 860, 846, 846, 780, 850, 770, 850, 770, 854, 780, 821, 784, 821, 797, 800, 784, 800, 797, 777, 784, 777, 797], Color("2c2e52"), 3.0)
	_strokes(c, [745, 973, 1236, 973], Color("24264a"), 2.0)
	_strokes(c, [1400, 421, 1418, 421, 1400, 564, 1417, 564, 1382, 632, 1401, 632, 1382, 676, 1400, 676, 1274, 944, 1274, 966, 1363, 944, 1363, 966, 1373, 1024, 1384, 1034], LINE, 5.0)
	_key(c, [797, 203, 858, 203, 860, 215, 838, 269, 812, 269, 795, 220])
	# chevrons over the dial
	_path(c, [1300, 465, 1285, 500], Color("45487e"), 12.0)
	_path(c, [1343, 449, 1318, 498, 1338, 546], Color("45487e"), 12.0)
	_path(c, [1372, 458, 1356, 498, 1366, 520], DIM, 7.0)
	_dial_housing(c)
	# basin
	_area(c, [745, 1020, 972, 1020, 1022, 905, 1062, 905, 1006, 1045, 1006, 1068, 860, 1070, 852, 1060, 745, 1060], BODY)
	_path(c, [745, 1036, 978, 1036, 1032, 912], Color("5b5ea4"), 6.0)
	_path(c, [745, 1051, 808, 1051, 822, 1041], Color("4d5092"), 4.0)
	_path(c, [1052, 915, 1000, 1036, 1003, 1066, 1021, 1093], Color("45487e"), 9.0)
	_strokes(c, [860, 1083, 986, 1083], DIM, 3.0)
	_path(c, [928, 918, 888, 1001, 812, 1001], LINE, 7.0)
	_path(c, [917, 918, 880, 990, 824, 990], LINE, 6.0)
	_key(c, [822, 922, 843, 920, 872, 958, 863, 968, 815, 966, 810, 950])
	_path(c, [926, 963, 938, 963, 942, 971, 932, 981, 922, 971], LINE, 3.0, true)
	_strokes(c, [950, 965, 953, 975, 959, 975, 963, 964, 968, 975, 968, 964], Color("4d5092"), 3.0)
	_strokes(c, [1026, 1012, 1040, 1040, 1068, 1010, 1053, 1040, 1082, 1010, 1095, 1040, 1130, 1000, 1112, 1040, 1145, 1000, 1165, 1040,
		1222, 998, 1187, 1032, 1242, 998, 1205, 1032, 1262, 993, 1222, 1032], Color("45487e"), 4.0)
	for i in 5: c.draw_line(Vector2(765 + i * 18, 1074), Vector2(765 + i * 18, 1086), Color("4d5092"), 5.0, true)
	# key strip
	for i in 5:
		var h := Vector2([914, 1031, 1150, 1271, 1390][i], 1176)
		_strip_key(c, h)
		if i == 4: break
		for up: float in [-1.0, 1.0]:
			var t := h + Vector2(59, up * 19)
			_area(c, [t.x - 18, t.y + up * 14, t.x + 18, t.y + up * 14, t.x + 17, t.y - up * 2, t.x + 7, t.y - up * 14, t.x - 7, t.y - up * 14, t.x - 17, t.y - up * 2], Color("202350"))
	_path(c, [834, 1171, 858, 1171, 858, 1180, 834, 1180], PALE, 4.0, true)
	_strokes(c, [835, 1146, 839, 1153, 861, 1146, 855, 1153, 840, 1196, 834, 1207, 855, 1196, 861, 1207], LINE, 4.0)
	_path(c, [799, 1158, 810, 1176, 799, 1194], PALE, 5.0)
	_strokes(c, [806, 1143, 821, 1167, 821, 1186, 806, 1210], LINE, 5.0)
	_strokes(c, [1448, 1146, 1462, 1161, 1464, 1184, 1454, 1211], Color("45487e"), 6.0)

func _strip_key(c: Control, h: Vector2) -> void:
	var x := h.x
	var y := h.y
	_area(c, [x - 43, y, x - 22, y - 37, x + 22, y - 37, x + 43, y, x + 22, y + 37, x - 22, y + 37], Color("181b42"))
	c.draw_colored_polygon(_pts([x - 41, y - 8, x + 41, y - 8, x + 41, y + 9, x - 41, y + 9]), Color("3a3d88"))
	for up: float in [-1.0, 1.0]:
		_path(c, [x - 42, y + up * 8, x - 22, y + up * 37, x + 22, y + up * 37, x + 42, y + up * 8], LINE, 4.0)
		_path(c, [x - 25, y + up * 44, x + 25, y + up * 44], DIM, 3.0)
	_path(c, [x + 22, y - 14, x + 14, y - 25, x, y - 25], PALE, 3.0)
	_path(c, [x - 9, y - 14, x - 16, y - 25], PALE, 3.0)
	_path(c, [x + 14, y + 28, x + 8, y + 17], PALE, 3.0)
	_path(c, [x - 24, y + 16, x - 16, y + 28, x - 4, y + 28], PALE, 3.0)
	_strokes(c, [x - 24, y - 3, x - 20, y + 4, x - 20, y + 4, x - 16, y - 3, x - 12, y + 4, x - 8, y - 3, x - 2, y - 2, x + 24, y - 2, x - 2, y + 3, x + 18, y + 3], LINE, 2.5)

func _dial_housing(c: Control) -> void:
	_area(c, [986, 858, 1148, 490, 1290, 490, 1300, 520, 1338, 600, 1430, 812, 1452, 850, 1368, 939, 1264, 940, 1240, 969, 1092, 971, 1092, 940, 1046, 935, 1030, 905, 992, 880], BODY, DARK, 4.0)
	_area(c, [1128, 632, 1186, 545, 1298, 545, 1318, 580, 1418, 806, 1362, 872, 1288, 872, 1232, 922, 1090, 922, 1070, 860, 1050, 790], Color("1b1f44"))
	_area(c, [1116, 628, 1172, 522, 1298, 522, 1300, 552, 1204, 552, 1172, 626], Color("373a78"))
	_path(c, [1174, 622, 1204, 556, 1298, 556], Color("0b0c1e"), 5.0)
	_strokes(c, [1278, 548, 1298, 548], PALE, 5.0)
	c.draw_circle(Vector2(1208, 538), 5.0, DARK, true, -1.0, true)
	var hub := Vector2(1205, 780)
	c.draw_circle(hub, 167, Color("332c4a"), true, -1.0, true)
	for ring: Array in [[158, "0a0a18"], [153, "473f6c"], [139, "473d6a"], [130, "544a7c"], [118, "4c4076"], [103, "120d1e"], [98, "75597a"], [92, "4a3450"], [89, "8a6478"], [83, "4a3450"],
			[80, "7d5c70"], [74, "2c2036"], [70, "12131f"], [66, "1c1f34"]]: c.draw_circle(hub, ring[0], Color(ring[1]), true, -1.0, true)
	c.draw_arc(hub, 135, -0.6, 1.2, 40, Color("453d68"), 2.0, true)
	# right wall and stepped sill in front of the rings
	_path(c, [1292, 524, 1328, 600, 1420, 814], Color("2f326a"), 24.0)
	_path(c, [1300, 522, 1338, 600, 1430, 812], Color("45487e"), 3.0)
	_area(c, [1452, 850, 1368, 939, 1264, 940, 1240, 969, 1092, 971, 1092, 940, 1046, 935, 1046, 920, 1232, 920, 1284, 869, 1362, 869, 1424, 806, 1440, 810], Color("22264e"))
	_path(c, [1432, 815, 1362, 878, 1289, 878, 1236, 930, 1046, 930], Color("45487e"), 14.0)
	_area(c, [1055, 942, 1090, 942, 1090, 968, 1046, 966], DARK)
	c.draw_circle(Vector2(1130, 960), 8.0, Color("171939"), true, -1.0, true)
	_strokes(c, [1178, 952, 1236, 952], Color("383b78"), 5.0)
	# left wall: two bright lines
	_path(c, [994, 856, 1155, 496, 1290, 496], Color("2a2d62"), 12.0)
	_path(c, [1003, 846, 1162, 504, 1290, 504], LINE, 6.0)
	_path(c, [1012, 852, 1169, 516, 1290, 516], Color("5f62aa"), 5.0)
	_area(c, [1060, 762, 1078, 778, 1056, 800, 1062, 880, 1090, 900, 1088, 918, 1046, 918, 1030, 880, 1012, 852], Color("34376a"))
	_key(c, [1122, 682, 1134, 667, 1196, 667, 1211, 682, 1186, 732, 1166, 735], [1180, 684, 1166, 708])
	_key(c, [1088, 703, 1108, 703, 1151, 745, 1146, 766, 1080, 768, 1063, 756], [1107, 727, 1097, 750])
	_key(c, [1068, 800, 1082, 788, 1143, 788, 1152, 800, 1130, 848, 1112, 853], [1122, 806, 1110, 830])
	_key(c, [1025, 835, 1036, 833, 1061, 862, 1048, 878, 1000, 878, 992, 862])
	_strokes(c, [1014, 860, 1040, 866, 1030, 842, 1036, 850], Color("c3c5ec"), 4.0)
	_strokes(c, [1112, 771, 1112, 784, 1120, 771, 1120, 784, 1128, 771, 1128, 784, 1136, 771, 1136, 784], AMBER, 3.0)
	_path(c, [1206, 586, 1212, 573, 1227, 573], LINE, 5.0)
	_strokes(c, [1271, 592, 1291, 592, 1252, 607, 1268, 607], LINE, 6.0)

## Key under a point given in the console's frame, -1 beside them.
func key_at(p: Vector3) -> int:
	var px := Vector2((p.x / GLASS.x + 0.5) * CENTRE_PX.size.x, (0.5 - p.y / GLASS.y) * CENTRE_PX.size.y)
	for i in KEYS.size():
		if px.distance_to(Vector2(KEYS[i][0], KEY_Y)) < KEY_REACH: return i
	return -1

func _key_labels(c: Control) -> void:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	for i in KEYS.size():
		var x := float(KEYS[i][0])
		var on := i == touch_key
		var wide := _font.get_string_size(KEYS[i][2], HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		c.draw_rect(Rect2(x - wide * 0.5 - 6, 1098, wide + 12, 36), Color("5b5ea4") if on else Color("0d0f30"))
		c.draw_string(_font, Vector2(x - wide * 0.5, 1125), KEYS[i][2], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
		if on: _path(c, [x - 43, KEY_Y, x - 22, KEY_Y - 37, x + 22, KEY_Y - 37, x + 43, KEY_Y, x + 22, KEY_Y + 37, x - 22, KEY_Y + 37], Color.WHITE, 6.0, true)

func _centre_live(c: Control) -> void:
	if touch_near: _key_labels(c)
	if not is_instance_valid(source) or not is_instance_valid(player): return
	# height well (the film's DEPTH box), right side only
	_area(c, [885, 218, 955, 142, 1256, 142, 1323, 205, 1228, 423, 988, 423], Color("0d0f30b0"), Color("3f427c"), 3.0)
	_path(c, [885, 218, 955, 142, 1070, 142], PALE, 9.0)
	_letters(c, Vector2(958, 193))
	source._segment_display(c, Vector2(1118, 262), "%.1f" % (player.global_position.y * FlightHUD.ALT_DISPLAY_SCALE))
	_path(c, [1238, 298, 1238, 280, 1248, 288, 1258, 280, 1258, 298], PALE, 3.0)
	_strokes(c, [988, 337, 1220, 337, 988, 357, 1218, 357, 988, 367, 1150, 367], Color("4a5390"), 5.0)
	_strokes(c, [1200, 168, 1240, 168, 1200, 182, 1240, 182, 1200, 195, 1240, 195, 1200, 208, 1240, 208], LINE, 4.0)
	_path(c, [1184, 172, 1166, 189, 1184, 206], DIM, 5.0)
	_dial(c, Vector2(1205, 780), 0.5 + source.roll_deg / 360.0, "%d" % absi(roundi(source.roll_deg)))
	_dial(c, Vector2(285, 780), source.thrust01, "%d" % roundi(source.thrust01 * 100.0))
	_radar(c)
	# discovery close-up: the film's large picture window
	if not is_instance_valid(source.optic): return
	for feed in source.optic.feeds():
		if feed.track_id <= 0: continue
		var window := [228, 205, 1262, 205, 1415, 357, 1130, 973, 360, 973, 75, 357]
		var rim := _pts(window)
		var uv := PackedVector2Array()
		for p in rim: uv.append(Vector2(0.5 + (p.x - MID) / 1365.0, (p.y - 205.0) / 768.0)) # 16:9 feed at full height
		c.draw_colored_polygon(rim, Color("080a1c"))
		c.draw_colored_polygon(rim, Color.WHITE, uv, feed.get_texture())
		_path(c, window, DARK, 14.0, true)
		_path(c, window, LINE, 7.0, true)
		_strokes(c, [330, 245, 366, 245, 1124, 245, 1160, 245, 420, 930, 456, 930, 1034, 930, 1070, 930, 745, 225, 745, 262, 745, 916, 745, 953], Color.WHITE, 7.0)
		for x: float in [-1.0, 1.0]:
			_path(c, [MID + x * 455, 288, MID + x * 485, 288, MID + x * 485, 318], PALE, 4.0)
			_path(c, [MID + x * 325, 885, MID + x * 355, 885, MID + x * 355, 855], PALE, 4.0)
		break

## "ALT" in the squared letters of the film's DEPTH.
func _letters(c: Control, at: Vector2) -> void:
	c.draw_set_transform(at)
	_path(c, [0, 17, 6, 0, 20, 0, 20, 17], LINE, 3.5)
	_path(c, [3, 10, 20, 10], LINE, 3.5)
	_path(c, [27, 0, 27, 17, 47, 17], LINE, 3.5)
	_path(c, [51, 0, 73, 0], LINE, 3.5)
	_path(c, [62, 0, 62, 17], LINE, 3.5)
	c.draw_set_transform(Vector2.ZERO)

func _dial(c: Control, at: Vector2, ratio: float, reading: String) -> void:
	var d := Vector2.from_angle(lerpf(-1.3, 0.55, clampf(ratio, 0.0, 1.0)))
	if at.x < MID: d.x = -d.x
	c.draw_circle(at + d * 158.0, 8.0, Color("c3c5ec"), true, -1.0, true)
	source._paint_text(c, at + Vector2(4, 14), reading, 36, AMBER)

## The film's hexagonal window over the left dial: radar (nose up), or the desk console's SUIT / TERRAIN page.
func _radar(c: Control) -> void:
	var window := [88, 476, 218, 353, 618, 353, 741, 476, 570, 853, 273, 853]
	_area(c, window, Color("080a1ed0"), LINE, 3.0)
	_path(c, [103, 477, 224, 364, 612, 364, 727, 477, 563, 843, 280, 843], DIM, 3.0, true)
	_path(c, [88, 476, 218, 355, 358, 355], PALE, 7.0)
	_strokes(c, [228, 384, 228, 612, 240, 384, 240, 560, 260, 384, 260, 742, 266, 384, 266, 742], Color("33507a80"), 3.0)
	var at := Vector2(415, 595)
	if source.page != 0:
		for item in source.get_children():
			if item is TextureRect and item.texture is AtlasTexture: c.draw_texture_rect(item.texture, Rect2(at - Vector2(215, 205), Vector2(430, 410)), false)
		return
	for r in [60, 120, 180]: c.draw_arc(at, r, 0.0, TAU, 72, DIM, 2.0, true)
	for i in 36: c.draw_line(at + Vector2.from_angle(i * TAU / 36) * 180, at + Vector2.from_angle(i * TAU / 36) * (187 if i % 3 else 196), LINE, 2.0, true)
	_strokes(c, [at.x, at.y - 180, at.x, at.y + 180, at.x - 180, at.y, at.x + 180, at.y], DIM, 1.5)
	_path(c, [at.x, at.y - 14, at.x + 12, at.y + 12, at.x - 12, at.y + 12], Color.WHITE, 3.0, true)
	for blip: Dictionary in source.blips:
		var q := at + Vector2.from_angle(deg_to_rad(float(blip.bearing) - 90.0)) * lerpf(26.0, 180.0, clampf(float(blip.dist) / RANGE_M, 0.0, 1.0))
		var col := Color("edb18e") if blip.state == "locked" else (Color.WHITE if blip.state == "selected" else PALE)
		var mark := [q.x - 14, q.y - 10, q.x + 14, q.y - 10, q.x, q.y + 14]
		if blip.state != "normal": _area(c, mark, Color(col, 0.45))
		_path(c, mark, col, 3.0, true)

# ---- side screens: the left one is written, the right one is its mirror image; upper and lower half mirror at y = 480
const HUB := Vector2(848, 480)
const SQUASH := 0.94 # the rings are circles on the glass, this view is that much flatter
const APERTURE := [0, 245, 268, 245, 292, 212, 292, 182, 790, 182, 842, 215, 975, 338, 1035, 370, 1095, 383, 1250, 383, 1250, 577, 1095, 577, 1035, 590, 975, 622, 842, 745, 790, 778, 292, 778, 292, 748, 268, 715, 0, 715]

static func _ring_pts(r: float, from := 0.0, to := TAU, steps := 120) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in steps + 1: out.append(HUB + Vector2.from_angle(lerpf(from, to, float(i) / steps)) * Vector2(r, r * SQUASH))
	return out

func _side_plate(c: Control) -> void:
	c.draw_polygon(_pts([0, 0, 1440, 0, 1440, 960, 0, 960]), PackedColorArray([Color("131743"), Color("131743"), Color("050716"), Color("050716")]))
	var hole := _pts(APERTURE)
	c.draw_colored_polygon(hole, Color("1d1d34"))
	c.draw_polygon(_pts([0, 245, 60, 245, 60, 715, 0, 715]), PackedColorArray([Color("32385e"), Color("32385e"), Color("32385e"), Color("32385e")]))
	c.draw_polygon(_pts([60, 245, 245, 245, 235, 715, 60, 715]), PackedColorArray([Color("32385e"), Color("1d1d34"), Color("1d1d34"), Color("32385e")]))
	for ring: Array in [[540, "56446a"], [491, "1c142e"], [485, "5f5180"], [461, "1c142e"], [454, "665888"], [316, "1c142e"], [310, "655578"], [286, "1c142e"], [281, "2b2848"]]:
		for part in Geometry2D.intersect_polygons(_ring_pts(ring[0]).slice(0, 120), hole): c.draw_colored_polygon(part, Color(ring[1]))
	# lit part of the inner band
	var band := _ring_pts(281, deg_to_rad(95), deg_to_rad(209), 60)
	var inner := _ring_pts(197, deg_to_rad(95), deg_to_rad(209), 60)
	inner.reverse()
	band.append_array(inner)
	c.draw_colored_polygon(band, Color("50477a"))
	# neck on the right
	c.draw_colored_polygon(_pts([1000, 362, 1095, 386, 1128, 386, 1136, 480, 1128, 574, 1095, 574, 1000, 598]), Color("241f3c"))
	c.draw_colored_polygon(_pts([1166, 386, 1240, 386, 1240, 574, 1166, 574]), Color("564d78"))
	c.draw_polyline(_pts([1200, 386, 1204, 480, 1200, 574]), Color("625888"), 14.0, true)
	c.draw_rect(Rect2(1240, 383, 9, 194), Color("0d0c1e"))
	c.draw_colored_polygon(_pts([306, 437, 332, 437, 332, 522, 306, 522]), Color("1d1d34"))
	_strokes(c, [332, 480, 352, 480], Color("1c142e"), 5.0)
	_strokes(c, [0, 480, 330, 480], Color("6a3550a0"), 3.0)
	_strokes(c, [405, 228, 445, 254, 405, 732, 445, 706, 376, 394, 384, 402, 560, 664, 580, 654, 628, 622, 650, 608], Color("1c142e"), 5.0)
	for i in 29: # scale inside the second ring
		var d := Vector2.from_angle(PI + (i - 6) * 0.034) * Vector2(1, SQUASH)
		c.draw_line(HUB + d * 440, HUB + d * (430 if i % 5 else 420), Color("6f6494"), 3.0, true)
	c.draw_colored_polygon(_ring_pts(194).slice(0, 120), Color("231f39"))
	c.draw_colored_polygon(_ring_pts(164).slice(0, 120), Color("23233f"))
	for q: Array in [[106, 252], [-42, 21], [38, 59]]: c.draw_polyline(_ring_pts(161, deg_to_rad(q[0]), deg_to_rad(q[1]), 40), Color("a89a8c"), 7.0, true)
	_strokes(c, [832, 420, 778, 500, 858, 420, 915, 500, 793, 520, 902, 520], Color("7d80b0"), 8.0)
	_strokes(c, [800, 537, 880, 537, 848, 438, 848, 458, 812, 498, 827, 490, 865, 490, 880, 498], Color("55587f"), 5.0)
	_strokes(c, [175, 70, 215, 105, 237, 105, 280, 70, 300, 70, 345, 110, 360, 108, 400, 70, 385, 105, 432, 70], Color("3a3d6a"), 5.0)
	_strokes(c, [177, 892, 225, 856, 240, 856, 285, 895, 300, 893, 345, 857, 360, 857, 405, 895, 420, 893, 465, 857, 485, 857, 530, 893, 545, 893, 590, 857], Color("3a3d6a"), 5.0)
	for half in 2:
		c.draw_set_transform(Vector2(0, half * 960), 0.0, Vector2(1, 1 - half * 2))
		_side_half(c)
	c.draw_set_transform(Vector2.ZERO)
	c.draw_rect(Rect2(1306, 462, 12, 34), Color("0a0b1c"))

func _side_half(c: Control) -> void:
	var ink := Color("0d0e26")
	var body := Color("4f5290")
	_area(c, [157, 140, 178, 131, 835, 131, 850, 145, 1190, 357, 1300, 357, 1300, 480, 1250, 480, 1250, 383, 1095, 383, 1080, 372, 1035, 370, 975, 338, 958, 300, 842, 215, 790, 182,
		390, 182, 388, 152, 355, 152, 352, 182, 292, 182, 292, 212, 270, 212, 268, 245, 0, 245, 0, 188, 92, 188, 98, 200, 130, 200, 130, 188, 157, 188], body, ink, 6.0)
	_path(c, [404, 164, 780, 164], Color("474a86"), 18.0)
	_path(c, [880, 190, 960, 244, 1090, 326], Color("585b96"), 16.0)
	_strokes(c, [820, 183, 860, 183, 1020, 290, 1026, 298], Color("3a3d74"), 5.0)
	_strokes(c, [310, 167, 350, 167, 310, 176, 350, 176], Color("8083bc"), 4.0)
	_strokes(c, [0, 208, 290, 208, 0, 222, 268, 222, 0, 234, 268, 234], ink, 5.0)
	_strokes(c, [225, 131, 225, 245, 247, 131, 247, 245, 268, 131, 268, 212], ink, 5.0)
	_path(c, [122, 97, 170, 140], PALE, 7.0)
	_path(c, [137, 84, 188, 128, 678, 128], PALE, 8.0)
	_path(c, [708, 126, 812, 126, 872, 80], PALE, 8.0)
	_path(c, [768, 136, 824, 136, 885, 92], Color("8f92cc"), 7.0)
	c.draw_rect(Rect2(678, 118, 30, 27), ink)
	c.draw_rect(Rect2(678, 165, 30, 20), ink)
	_strokes(c, [640, 98, 742, 98, 1010, 205, 1150, 290], Color("2c2f60"), 5.0)
	_path(c, [325, 230, 325, 206, 352, 206], Color("8083bc"), 6.0)
	_strokes(c, [1070, 400, 1045, 422, 1045, 438, 1070, 460], Color("8083bc"), 5.0)
	_strokes(c, [1205, 310, 1205, 336, 1263, 310, 1263, 336, 1340, 414, 1366, 414, 1346, 478, 1360, 478], Color("3a3d6a"), 6.0)
	# corner plate
	_area(c, [990, 88, 1250, 88, 1296, 66, 1336, 72, 1302, 106, 1302, 258, 1290, 268, 1188, 268, 1158, 240, 990, 148], Color("3e4070"), ink, 5.0)
	_path(c, [972, 70, 994, 92, 994, 142, 972, 162], LINE, 6.0)
	_path(c, [1290, 262, 1318, 287], LINE, 7.0)
	_path(c, [998, 92, 1252, 92, 1298, 70, 1330, 74], Color("666ab4"), 6.0)
	_path(c, [1000, 148, 1162, 238, 1190, 262, 1294, 262], Color("666ab4"), 5.0)
	_area(c, [1022, 110, 1278, 110, 1278, 245, 1176, 245, 1022, 140], Color("1b1d42"), ink, 4.0)
	_area(c, [1078, 124, 1264, 124, 1264, 236, 1200, 236], Color("1b1e42"), Color("3a3d74"), 3.0)
	_strokes(c, [1120, 152, 1230, 152, 1150, 167, 1230, 167, 1198, 193, 1226, 193], Color("7376b4"), 5.0)
	_strokes(c, [1312, 132, 1330, 132, 1312, 243, 1328, 243], Color("3a3d6a"), 6.0)
	c.draw_rect(Rect2(1284, 142, 16, 16), ink)
	# end bracket
	_path(c, [1343, 324, 1306, 364, 1306, 480], PALE, 8.0)
	_path(c, [1361, 340, 1318, 380, 1318, 480], PALE, 8.0)
	c.draw_rect(Rect2(1276, 410, 8, 42), Color("232650"))
	# three-sided key
	_area(c, [800, 246, 852, 226, 880, 232, 966, 292, 962, 340, 850, 394, 822, 392, 800, 372], Color("3a3d74"), ink, 5.0)
	_area(c, [856, 238, 872, 238, 957, 298, 957, 322, 846, 386, 828, 386, 808, 370, 822, 258], Color("666ab0"), Color("8f92cc"), 3.0)
	_area(c, [862, 252, 942, 302, 942, 316, 848, 370, 834, 362, 842, 262], Color("7f82c4"))
	_path(c, [860, 288, 904, 311, 854, 338], Color("3f427c"), 6.0, true)

## Pointers on the three rings. Which value moves which one is Original: the film does not tell.
func _side_live(c: Control, side: float) -> void:
	if not is_instance_valid(source) or not is_instance_valid(player): return
	var b: Basis = player.global_basis
	var values: Array
	if side < 0.0: values = [source.thrust01, player.airspeed_kmh() / 3000.0, player.global_position.y / 3000.0] # throttle, speed, height
	else: values = [0.5 + source.roll_deg / 360.0, 0.5 + asin(clampf(-b.z.y, -1.0, 1.0)) / PI, fposmod(atan2(b.z.x, b.z.z) / TAU, 1.0)] # roll, climb angle, heading
	for i in 3:
		var a := PI + lerpf(-1.0, 1.0, clampf(values[i], 0.0, 1.0)) * float([0.52, 0.95, PI][i])
		var at := HUB + Vector2.from_angle(a) * Vector2(1, SQUASH) * float([458, 290, 161][i])
		var k: float = [1.0, 0.8, 0.5][i]
		var t := PackedVector2Array([at + Vector2(-38, -38) * k, at + Vector2(48, -8) * k, at + Vector2(-8, 48) * k])
		c.draw_colored_polygon(t, Color("625888"))
		t.append(t[0])
		c.draw_polyline(t, Color("1c142e"), 11.0 * k, true)
		c.draw_polyline(t, Color("b4b6dc"), 6.0 * k, true)
