extends Node
## xi_cruise_legs（用户 12-10）：柯西**巡航形态**下双腿随加速度轻微扰动。普通形态不写任何骨。
## "巡航模式下两腿位置不会有太大变化，扰动也是轻微的"：悬停 / 匀速不动；加速度越大抖得越明显，
## 再加一点惯性滞后（腿顺着加速度反方向拖一下），合计封顶约 3–4°。
## 权重 = smoothstep(cruise_morph)，变形过程中渐入渐出。
## 写入时机同古斯塔夫动作层：`mixer_applied` + `_process` 兜底；记住动画原值，每帧从原值出发，不累积。
## Foot/Toe 归 CruiseToeModifier（脚背、脚趾与小腿成一直线），这里只动 Thigh / Shin（含收腿）。
## 接法（FlightBody._setup_cruise_form 一行）：`XiCruiseLegSway.attach(self)`。

const FULL_G := 6.0             # 到这个过载扰动满幅（巡航加力实测 4–6 g）
const JITTER_THIGH_DEG := 1.5
const JITTER_SHIN_DEG := 1.0
const LAG_DEG_PER_G := 0.5      # 惯性滞后
const LAG_MAX_DEG := 2.5
const BONES := ["Thigh.L", "Thigh.R", "Shin.L", "Shin.R"]
## 收腿（用户 12-10："两腿岔太开，往中间收一点"）：游戏内巡航悬停实测每条腿外张 14.2°（Hips 局部系，
## Thigh 头 → Toe 头方向 (±0.2454, -0.8551, 0.4568)），收到 ADDUCT_TO_DEG。Thigh 的父骨是 Hips，
## 所以在 Hips 局部系转腿 = 左乘到 Thigh 局部旋转上。
## shortcut: 方向是对当前巡航姿态的实测常数；巡航基准腿形（cruise_idle / install_cruise）改了要重测。
const HOVER_LEG_DIR_L := Vector3(0.2454, -0.8551, 0.4568)
const HOVER_OUT_DEG := 14.2
const ADDUCT_TO_DEG := 5.0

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
	for side in ["L", "R"]: # 绕 (腿向 × X) 转：正角朝 +X，L 腿（+X 侧）取负角向中线收
		var d := HOVER_LEG_DIR_L * (Vector3(1, 1, 1) if side == "L" else Vector3(-1, 1, 1))
		_adduct["Thigh." + side] = Quaternion(d.cross(Vector3.RIGHT).normalized(), -signf(d.x) * deg_to_rad(HOVER_OUT_DEG - ADDUCT_TO_DEG))
	var anim = body.get("model_anim")
	if anim != null and anim.get("player") != null:
		anim.player.mixer_applied.connect(_apply)

func _process(delta: float) -> void:
	if skel == null or not is_instance_valid(skel) or delta <= 0.0: return
	_w = smoothstep(0.0, 1.0, clampf(float(body.get("cruise_morph")), 0.0, 1.0))
	if _w < 0.0001:
		_k = 0.0; _lag = Vector3.ZERO; _lag_v = Vector3.ZERO
		return
	_t += delta
	var dyn = body.get("dynamics")
	var acc_w: Vector3 = dyn.acceleration_world if dyn != null else Vector3.ZERO
	var g := acc_w.length() / SuitProfile.SPEED_REAL_MULT / 9.81
	var want := clampf(g / FULL_G, 0.0, 1.0)
	_k = lerpf(_k, want, clampf(delta / (0.1 if want > _k else 0.5), 0.0, 1.0)) # 起得快、收得慢
	# 惯性：腿顺着加速度反方向拖（骨架空间：前 = -Z，右 = +X）
	var a := skel.global_basis.orthonormalized().inverse() * acc_w / SuitProfile.SPEED_REAL_MULT / 9.81
	var lim := deg_to_rad(LAG_MAX_DEG)
	var k := deg_to_rad(LAG_DEG_PER_G)
	var tgt := Vector3(clampf(a.z * k, -lim, lim), 0.0, clampf(a.x * k, -lim, lim))
	var w := TAU * 1.4
	_lag_v += (w * w * (tgt - _lag) - 2.0 * 0.4 * w * _lag_v) * delta
	_lag += _lag_v * delta
	_apply()

func _apply() -> void:
	if skel == null or not is_instance_valid(skel) or _w < 0.0001: return
	# 几组不成倍数的频率 = 不规则轻抖；左右腿相位不同
	var j1 := (sin(TAU * _t * 0.93) * 0.6 + sin(TAU * _t * 2.17 + 1.3) * 0.4) * _k
	var j2 := (sin(TAU * _t * 1.21 + 0.5) * 0.6 + sin(TAU * _t * 2.71 + 2.2) * 0.4) * _k
	var X := Vector3.RIGHT
	var Z := Vector3.BACK
	var th := deg_to_rad(JITTER_THIGH_DEG)
	var sh := deg_to_rad(JITTER_SHIN_DEG)
	var rot := {
		"Thigh.L": Quaternion(X, (th * j1 + _lag.x) * _w) * Quaternion(Z, _lag.z * _w),
		"Thigh.R": Quaternion(X, (th * j2 + _lag.x) * _w) * Quaternion(Z, _lag.z * _w),
		"Shin.L": Quaternion(X, (sh * j2 + _lag.x * 0.5) * _w),
		"Shin.R": Quaternion(X, (sh * j1 + _lag.x * 0.5) * _w),
	}
	for n in rot:
		if not _b.has(n): continue
		var i: int = _b[n]
		var cur := skel.get_bone_pose_rotation(i)
		if not (_wrote_rot.has(i) and cur.is_equal_approx(_wrote_rot[i])): _base_rot[i] = cur
		var p: Quaternion = _prest[i]
		var q: Quaternion = (p.inverse() * (rot[n] as Quaternion) * p * (_base_rot[i] as Quaternion)).normalized()
		if _adduct.has(n): q = (Quaternion.IDENTITY.slerp(_adduct[n], _w) * q).normalized()
		skel.set_bone_pose_rotation(i, q)
		_wrote_rot[i] = q
