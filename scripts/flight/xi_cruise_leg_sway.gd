extends Node
## xi_cruise_legs（用户 12-10）：柯西**巡航形态**下双腿随加速度轻微扰动。普通形态不写任何骨。
## "巡航模式下两腿位置不会有太大变化，扰动也是轻微的"：悬停 / 匀速不动；加速度越大抖得越明显，
## 再加一点惯性滞后（腿顺着加速度反方向拖一下），合计封顶约 3–4°。
## 权重 = smoothstep(cruise_morph)，变形过程中渐入渐出。
## 写入时机同古斯塔夫动作层：`mixer_applied` + `_process` 兜底；记住动画原值，每帧从原值出发，不累积。
## Foot/Toe：同 CruiseToeModifier 的 GLB 目标（脚背、脚趾与小腿成一直线），这里也按巡航权重写（修正器在游戏里读不到结果）。
## 接法（FlightBody._setup_cruise_form 一行）：`XiCruiseLegSway.attach(self)`。

const FULL_G := 6.0             # 到这个过载扰动满幅（巡航加力实测 4–6 g）
const JITTER_THIGH_DEG := 0.0   # 已取消运动扰动，保留静态巡航腿形（收腿/髋间距/绷脚背）
const JITTER_SHIN_DEG := 0.0
const LAG_DEG_PER_G := 0.0
const LAG_MAX_DEG := 0.0
const BONES := ["Thigh.L", "Thigh.R", "Shin.L", "Shin.R"]
## 收腿（用户 12-10："两腿岔太开，往中间收一点"）：游戏内巡航悬停实测每条腿外张 14.2°（Hips 局部系，
## Thigh 头 → Toe 头方向 (±0.2454, -0.8551, 0.4568)），收到 ADDUCT_TO_DEG。Thigh 的父骨是 Hips，
## 所以在 Hips 局部系转腿 = 左乘到 Thigh 局部旋转上。
## shortcut: 方向是对当前巡航姿态的实测常数；巡航基准腿形（cruise_idle / install_cruise）改了要重测。
const HOVER_LEG_DIR_L := Vector3(0.2454, -0.8551, 0.4568)
const HOVER_OUT_DEG := 14.2
const ADDUCT_TO_DEG := 5.0
## 腿根外移（用户 12-10："两腿间距太小了很奇怪，让两腿根往外挪一点"）：Thigh 根部沿左右方向各外移
## HIP_SPREAD（模型单位；髋关节原本在 ±0.075），整条腿平移，收腿角度不变。
## 12-10 用户在 Blender 巡航姿态里手动把两腿往里挪定稿：左腿（+X 侧）-0.0415、右腿 +0.0485（在原 ±0.015 外移基础上），
## 所以这里是骨架空间 X 向的绝对偏移，左右不等（模型网格本身偏离骨架中线），髋关节 x：L 0.0485 / R -0.0415。
const HIP_SPREAD := {"L": -0.030, "R": 0.030}
## [骨架空间转轴, 角度°, 导出时小腿相对 rest 的旋转 G]
## 左右腿已由右腿严格镜像生成，故左右脚修正轴与角度完全镜像对称（均为 15.0°）。
var FOOT_MESH_FIX := {
	"L": [Vector3(-0.53689, -0.153, -0.82966), 15.0,
		Basis(Vector3(0.98714, -0.14603, 0.0651), Vector3(0.14603, 0.98927, 0.00479), Vector3(-0.0651, 0.00478, 0.99787))],
	"R": [Vector3(-0.53689, 0.153, 0.82966), 15.0,
		Basis(Vector3(0.98714, 0.14603, -0.0651), Vector3(-0.14603, 0.98927, 0.00479), Vector3(0.0651, 0.00478, 0.99787))],
}

var body: Node3D
var skel: Skeleton3D
var _b := {}
var _prest := {}
var _base_rot := {}
var _wrote_rot := {}
var _t := 0.0
var _k := 0.0                   # 平滑后的扰动强度 0..1
var _lag := Vector3.ZERO        # 骨架空间滞后角（x 绕右轴、z 绕前后轴）
var _lag_v := Vector3.ZERO
var _w := 0.0
var _adduct := {}               # Thigh.* -> Hips 局部系里的收腿旋转
var _spread := {}               # Thigh.* 骨 idx -> Hips 局部系里的外移向量
var _base_pos := {}
var _toe_target := {}           # Foot/Toe 骨 idx -> xi_cruise_toe_point.glb 的局部旋转（绷直）
var _wrote_pos := {}
var _cruise_rot := {}
var _cruise_pos := {}

static func attach(unit: Node3D) -> Node:
	var old := unit.get_node_or_null("XiCruiseLegSway")
	if old != null: return old
	var n: Node = load("res://scripts/flight/xi_cruise_leg_sway.gd").new()
	n.name = "XiCruiseLegSway"
	n.body = unit
	unit.add_child(n)
	return n

func _ready() -> void:
	process_priority = 1000
	_setup.call_deferred()

func _setup() -> void:
	skel = body.get("_model_skel")
	if skel == null: return
	for n in BONES:
		var i := skel.find_bone(n)
		if i < 0: continue
		_b[n] = i
		var p := skel.get_bone_parent(i)
		_prest[i] = skel.get_bone_global_rest(p).basis.orthonormalized().get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	for side in ["L", "R"]: # 外移方向：骨架空间 ±X（L 在 +X 侧）换到 Hips 局部系
		var i := skel.find_bone("Thigh." + side)
		if i < 0: continue
		var p := skel.get_bone_parent(i)
		var hr := skel.get_bone_global_rest(p).basis.orthonormalized() if p >= 0 else Basis()
		_spread[i] = hr.inverse() * Vector3(HIP_SPREAD[side], 0, 0)
	for side in ["L", "R"]: # 绕 (腿向 × X) 转：正角朝 +X，L 腿（+X 侧）取负角向中线收
		var d := HOVER_LEG_DIR_L * (Vector3(1, 1, 1) if side == "L" else Vector3(-1, 1, 1))
		_adduct["Thigh." + side] = Quaternion(d.cross(Vector3.RIGHT).normalized(), -signf(d.x) * deg_to_rad(HOVER_OUT_DEG - ADDUCT_TO_DEG))
		if body.profile.id == SuitProfile.Id.XI and body.profile.model_path == "res://assets/models/xi_movie/xi_movie_rigged.scn" and body.has_method("initialize_simulation"):
			# Flex from the knee without changing hip spacing or toe alignment.
			var shin: int = skel.find_bone("Shin." + side)
			if _prest.has(shin):
				var parent_rest: Quaternion = _prest[shin]
				_adduct["Shin." + side] = parent_rest.inverse() * Quaternion(Vector3.RIGHT,deg_to_rad(12.0)) * parent_rest
	# 脚背 / 脚趾绷直：实测游戏里 CruiseToeModifier 的结果读不到（12-10 导出：脚背仍 50.6°），
	# 这里在 mixer_applied 里直接按巡航权重写同一份 GLB 目标，与修正器写的是同一个值。
	var toe_mod = CruiseToeModifier.setup(skel)
	if toe_mod != null:
		for k in toe_mod._idx.size(): _toe_target[toe_mod._idx[k]] = toe_mod._target[k]
		toe_mod.free()
	# 脚部网格本身朝外歪（用户 12-10："左腿的脚明显向外长了，没有和腿在一条直线上"）：按 Blender 里量的
	# 脚+脚趾网格主轴对齐小腿，左 25.4°、右 15.0°（原模型左右脚网格不对称）。轴是骨架空间（Godot），
	# 量的时候小腿的全局姿态 = 导出的 G（xi_cruise_legs_ingame_pose_hover.json）× rest，借它换到小腿局部系。
	for side in ["L", "R"]:
		var fi := skel.find_bone("Foot." + side)
		var si := skel.find_bone("Shin." + side)
		if fi < 0 or si < 0 or not _toe_target.has(fi): continue
		var fx: Array = FOOT_MESH_FIX[side]
		var ps := ((fx[2] as Basis) * skel.get_bone_global_rest(si).basis).orthonormalized().get_rotation_quaternion()
		var r_local := ps.inverse() * Quaternion((fx[0] as Vector3).normalized(), deg_to_rad(fx[1])) * ps
		_toe_target[fi] = (r_local * (_toe_target[fi] as Quaternion)).normalized()
	var anim = body.get("model_anim")
	if anim != null and anim.get("player") != null:
		# Use the same unmodified reference as AceMotion.install_cruise.
		# Dash clips key every bone, whereas the hold may omit hip positions.
		# Never add the inward offset to a previous dash blend.
		if body.has_method("initialize_simulation") and anim.has_cruise_hold():
			var hold: Animation = anim.player.get_animation(ModelAnimator.CRUISE_HOLD_CLIP)
			var reference := preload("res://scripts/flight/gun_motion.gd")._sample(skel, hold, 0.0)
			for i in _b.values():
				_cruise_rot[i] = reference["r"][i]
			for i in _spread:
				_cruise_pos[i] = reference["p"][i]
		anim.player.mixer_applied.connect(_apply)
		anim.before_snapshot = _unwrite

func _process(delta: float) -> void:
	if skel == null or not is_instance_valid(skel) or delta <= 0.0: return
	_w = smoothstep(0.0, 1.0, clampf(float(body.get("cruise_morph")), 0.0, 1.0))
	if _w < 0.0001:
		_k = 0.0; _lag = Vector3.ZERO; _lag_v = Vector3.ZERO
		_unwrite()
		return
	_k = 0.0
	_lag = Vector3.ZERO
	_lag_v = Vector3.ZERO
	_apply()

## 还原动画原值：退出巡航时用（动画不一定带 Thigh 位移轨）；切动作拍姿势快照前也要用，否则收腿会叠加两次（夹腿）。
func _unwrite() -> void:
	if skel == null or not is_instance_valid(skel): return
	for i in _wrote_rot:
		if skel.get_bone_pose_rotation(i).is_equal_approx(_wrote_rot[i]):
			skel.set_bone_pose_rotation(i, _base_rot[i])
	_wrote_rot.clear()
	for i in _wrote_pos:
		if skel.get_bone_pose_position(i).is_equal_approx(_wrote_pos[i]): skel.set_bone_pose_position(i, _base_pos[i])
	_wrote_pos.clear()

func _apply() -> void:
	if skel == null or not is_instance_valid(skel) or _w < 0.0001: return
	var action: String = body.model_anim.current if not _cruise_rot.is_empty() else ""
	var cruise_motion := action == str(ModelAnimator.CRUISE_HOLD_CLIP) or action.begins_with("dash_cruise_")
	for n in _adduct:
		if not _b.has(n): continue
		var i: int = _b[n]
		var cur := skel.get_bone_pose_rotation(i)
		if not (_wrote_rot.has(i) and cur.is_equal_approx(_wrote_rot[i])): _base_rot[i] = cur
		var base: Quaternion = _base_rot[i]
		if cruise_motion: base = base.slerp(_cruise_rot[i], _w)
		var q: Quaternion = (Quaternion.IDENTITY.slerp(_adduct[n], _w) * base).normalized()
		skel.set_bone_pose_rotation(i, q)
		_wrote_rot[i] = q
	for i in _toe_target:
		var cur_t := skel.get_bone_pose_rotation(i)
		if not (_wrote_rot.has(i) and cur_t.is_equal_approx(_wrote_rot[i])): _base_rot[i] = cur_t
		var qt: Quaternion = (_base_rot[i] as Quaternion).slerp(_toe_target[i], _w)
		skel.set_bone_pose_rotation(i, qt)
		_wrote_rot[i] = qt
	for i in _spread:
		var cur_p := skel.get_bone_pose_position(i)
		if not (_wrote_pos.has(i) and cur_p.is_equal_approx(_wrote_pos[i])): _base_pos[i] = cur_p
		var origin: Vector3 = _base_pos[i]
		if cruise_motion: origin = origin.lerp(_cruise_pos[i], _w)
		var np: Vector3 = origin + (_spread[i] as Vector3) * _w
		skel.set_bone_pose_position(i, np)
		_wrote_pos[i] = np
