extends Node
## 古斯塔夫过程动作层（用户 12-09："丰富古斯塔夫的动作，让其活动更加生动"）。纯视觉：只改骨骼姿态，
## 不碰飞行、瞄准、伤害。四层叠加在动画姿态之上：
##   1 机动扰动：悬停时完全不动（用户 12-09：取消悬停呼吸晃动）；按**加速度**加轻微的不规则抖动——匀速几乎不抖，猛加速/急刹抖得明显（用户：应该随着不同加速度有不同）；
##   2 头部跟踪：头/颈/胸按比例转向目标，有转幅上限和延迟；
##   3 受击晃动：被打中时躯干顺着冲击方向后仰、头一甩、手臂一甩，约 0.5 s 回稳；
##   4 机动惯性：加速/侧移/转向时手臂、裙甲、推进器滞后摆动再回位；
##   5 开火后坐（用户 12-09：步枪、火箭筒都要）：持枪臂上扬、躯干后仰再弹回；火箭筒比步枪重得多。
##   6 腕部榴弹（用户 12-10）：开舱时左前臂抬起对准目标、每发后坐、打完放下。
## 接法（GustavTestAI 里一行）：`preload("res://scripts/ai/gustav_motion_layer.gd").attach(self)`。
##
## 写入时机：与 FlightBody 的肩甲跟随一样挂在 `AnimationPlayer.mixer_applied` 上，并在 `_process`
## 兜底（待机不播动画时 mixer 不发信号）。每根骨记住"动画给的原值"：读到的值等于自己上次写的
## ⇒ 动画没覆盖 ⇒ 沿用记住的原值；否则以新读到的为原值。所以每帧都从动画原值出发，不会累积漂移。
## 写完再重跑 FlightBody 的肩甲/握枪同步，让肩盾跟着动过的骨走。

const BOB := 0.006            # 移动时机身上下扰动（模型单位；模型身高约 2 ⇒ 约 7 cm / 22 m 机体）
const JITTER_FULL_ACC := 150.0 # m/s²：到这个加速度扰动满幅；悬停/匀速 ≈ 0
const LOOK_MAX_YAW := 60.0
const LOOK_MAX_PITCH := 35.0
const INERTIA_DEG_PER_MPS2 := 0.12
const INERTIA_MAX_DEG := 14.0
const HIT_KICK_DEG := 11.0

var body: Node3D
var skel: Skeleton3D
var _t := 0.0
var _b := {}                  # name -> bone index
var _base_rot := {}           # idx -> Quaternion（动画原值）
var _base_pos := {}
var _wrote_rot := {}
var _wrote_pos := {}
var _prest := {}              # idx -> 父骨 rest 的旋转（骨架空间 → 父局部）
var _last_xf: Transform3D
var _has_last := false
var _vel := Vector3.ZERO
var _acc := Vector3.ZERO      # 骨架空间、低通
var _yaw_rate := 0.0
# 弹簧：inertia（x,z 两轴手臂、y 轴躯干扭转），look（yaw,pitch），hit（轴角向量）
var _in := Vector3.ZERO
var _in_v := Vector3.ZERO
var _look := Vector2.ZERO
var _look_v := Vector2.ZERO
var _hit := Vector3.ZERO
var _hit_v := Vector3.ZERO
var _fire_quiet := 0.0        # 开火后右臂减摆
var _move_k := 0.0            # 0 悬停/匀速 … 1 猛加速：扰动幅度
# 后坐弹簧：x = 右臂、y = 左臂、z = 躯干（弧度）
var _rc := Vector3.ZERO
var _rc_v := Vector3.ZERO
var _bazooka_shots := -1
## 腕部榴弹（用户 12-10：发射器就是左前臂原有装甲，不加模型，只做动作）：GUS-W1 开舱（`_hatch_open_left` > 0，0.15 s）
## 时左臂抬起、前臂对准目标；每发后坐；最后一发后停 GRENADE_HOLD_S 再放下。
const GRENADE_RAISE_S := 0.15
const GRENADE_LOWER_S := 0.4
const GRENADE_HOLD_S := 0.8
const GRENADE_AIM_MAX_DEG := 110.0
const RECOIL_GRENADE := 7.0
var _gren_w := 0.0
var _gren_hold := 0.0
var _gren_shots := -1
const RECOIL_RIFLE := Vector3(8.0, 0.0, 2.0)     # 度：右臂 / 左臂 / 躯干
const RECOIL_BAZOOKA := 16.0                     # 持筒臂
const RECOIL_BAZOOKA_TORSO := 6.0
## GUS-M1 × GUS-W1（架构师 12-09）：武器姿态（举枪/开舱/后坐）进行中，手臂链让给武器层。
## 武器层把机体上的 `gus_arm_pose_busy`（属性或 meta；bool 或 0..1）置真即可；这里平滑到 0 后**完全不写**手臂骨。
const ARM_BONES := ["UpperArm.L", "UpperArm.R", "LowerArm.L", "LowerArm.R"]
const ARM_SCALE := 0.6        # 平时手臂叠加也压小（架构师：手臂只做很小的叠加）
var _arm_w := 1.0
var cost_usec := 0            # 累计耗时（测试读：每台每帧开销）
var cost_calls := 0
var _stopped := false

static func attach(unit: Node3D) -> Node:
	var layer: Node = load("res://scripts/ai/gustav_motion_layer.gd").new()
	layer.name = "GustavMotionLayer"
	layer.body = unit
	unit.add_child(layer)
	return layer

func _ready() -> void:
	process_priority = 1000
	_setup.call_deferred()

func _setup() -> void:
	if body == null: return
	var skels := body.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty(): return
	skel = skels[0]
	for n in ["Hips", "Spine", "Chest", "Neck", "Head", "UpperArm.L", "UpperArm.R", "LowerArm.L", "LowerArm.R",
			"Skirt.L", "Skirt.R", "SkirtB", "SkirtF.L", "SkirtF.R", "Thruster.L", "Thruster.R", "Backpack"]:
		var i := skel.find_bone(n)
		if i < 0: continue
		_b[n] = i
		var p := skel.get_bone_parent(i)
		_prest[i] = skel.get_bone_global_rest(p).basis.orthonormalized().get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	var anim = body.get("model_anim")
	if anim != null and anim.get("player") != null:
		anim.player.mixer_applied.connect(_apply)
	if body.has_signal("damaged"): body.damaged.connect(_on_damaged)
	if body.has_signal("beam_fired"): body.beam_fired.connect(func():
		_fire_quiet = 0.8
		_kick(Vector3(deg_to_rad(RECOIL_RIFLE.x), 0.0, deg_to_rad(RECOIL_RIFLE.z))))
	if body.has_signal("gun_fired"): body.gun_fired.connect(func(): _fire_quiet = 0.5)
	if body.has_signal("destroyed"): body.destroyed.connect(func(_k): stop())

## 击毁 / 坠落：还原动画原值后停掉，残骸不再"呼吸"。
func stop() -> void:
	if _stopped: return
	_stopped = true
	set_process(false)
	var anim = body.get("model_anim") if is_instance_valid(body) else null
	if anim != null and anim.get("player") != null and anim.player.mixer_applied.is_connected(_apply):
		anim.player.mixer_applied.disconnect(_apply)
	if skel != null and is_instance_valid(skel):
		for i in _base_rot: skel.set_bone_pose_rotation(i, _base_rot[i])
		for i in _base_pos: skel.set_bone_pose_position(i, _base_pos[i])

func _kick(k: Vector3) -> void:
	_rc_v += k * 22.0 # 速度冲量：峰值 ≈ k（f 3 Hz 弹簧）

## 火箭筒没有开火信号：看 GUS-W1 的 `bazooka_shots` 计数；持筒手 = 火箭筒挂的那根骨。
func _poll_bazooka() -> void:
	var n = body.get("bazooka_shots")
	if n == null: return
	if _bazooka_shots >= 0 and int(n) > _bazooka_shots:
		var left := false
		var bn = body.get("bazooka_node")
		if bn != null and is_instance_valid(bn) and bn.get_parent() is BoneAttachment3D:
			left = (bn.get_parent() as BoneAttachment3D).bone_name.ends_with("L")
		var a := deg_to_rad(RECOIL_BAZOOKA)
		_kick(Vector3(0.0 if left else a, a if left else 0.0, deg_to_rad(RECOIL_BAZOOKA_TORSO)))
	_bazooka_shots = int(n)

func _poll_grenade(delta: float) -> void:
	var opening = body.get("_hatch_open_left")
	var n = body.get("grenade_shots")
	if opening != null and float(opening) > 0.0: _gren_hold = GRENADE_HOLD_S
	if n != null:
		if _gren_shots >= 0 and int(n) > _gren_shots:
			_gren_hold = GRENADE_HOLD_S
			_kick(Vector3(0.0, deg_to_rad(RECOIL_GRENADE), deg_to_rad(RECOIL_GRENADE * 0.3)))
		_gren_shots = int(n)
	_gren_hold = maxf(0.0, _gren_hold - delta)
	var up := _gren_hold > 0.0
	_gren_w = move_toward(_gren_w, 1.0 if up else 0.0, delta / (GRENADE_RAISE_S if up else GRENADE_LOWER_S))

## 左臂整条转到"前臂（肘→手）指向目标"，按 _gren_w 混合；写在其它叠加之后，用当前父骨姿态换到局部。
func _apply_grenade_aim() -> void:
	if _gren_w < 0.001 or _arm_w < 0.01 or not _b.has("UpperArm.L"): return
	var tg = body.get("_target")
	if tg == null or not is_instance_valid(tg): return
	var ua: int = _b["UpperArm.L"]
	var la := skel.find_bone("LowerArm.L")
	var hd := skel.find_bone("hand_L")
	if la < 0 or hd < 0: return
	var fore := skel.get_bone_global_pose(hd).origin - skel.get_bone_global_pose(la).origin
	var want := _to_skel((tg as Node3D).global_position - skel.global_position)
	if fore.length() < 1e-5 or want.length() < 1e-5: return
	var ang := fore.angle_to(want)
	var axis := fore.cross(want)
	if axis.length() < 1e-6: return
	ang = minf(ang, deg_to_rad(GRENADE_AIM_MAX_DEG)) * smoothstep(0.0, 1.0, _gren_w)
	var par := skel.get_bone_parent(ua)
	var P := skel.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion() if par >= 0 else Quaternion.IDENTITY
	var q := (P.inverse() * Quaternion(axis.normalized(), ang) * P * skel.get_bone_pose_rotation(ua)).normalized()
	skel.set_bone_pose_rotation(ua, q)
	_wrote_rot[ua] = q

func _on_damaged(_amount: float, source: Node3D, _type: int) -> void:
	if skel == null or source == null or not is_instance_valid(source): return
	var h := (body.global_position - source.global_position) # 冲击方向（从来源指向本机）
	h = _to_skel(h)
	h.y = 0.0
	if h.length() < 0.001: return
	h = h.normalized()
	var axis := Vector3.UP.cross(h).normalized() # 绕它转正角 ⇒ 胸口顺着 h 倒
	_hit_v += axis * deg_to_rad(HIT_KICK_DEG) * 28.0

func _to_skel(v_world: Vector3) -> Vector3:
	return skel.global_basis.orthonormalized().inverse() * v_world

func _spring3(x: Vector3, v: Vector3, target: Vector3, f: float, z: float, dt: float) -> Array:
	var w := TAU * f
	v += (w * w * (target - x) - 2.0 * z * w * v) * dt
	x += v * dt
	return [x, v]

func _process(delta: float) -> void:
	if skel == null or not is_instance_valid(skel) or delta <= 0.0: return
	if body.get("alive") == false:
		stop()
		return
	_t += delta
	var busy = body.get("gus_arm_pose_busy")
	if busy == null and body.has_meta("gus_arm_pose_busy"): busy = body.get_meta("gus_arm_pose_busy") # 属性或 meta 都行
	var busy_w := 0.0 if busy == null else (float(busy) if busy is float else (1.0 if busy else 0.0))
	_arm_w = move_toward(_arm_w, 1.0 - busy_w, delta / 0.15)
	_fire_quiet = maxf(0.0, _fire_quiet - delta)
	var xf: Transform3D = body.global_transform
	if _has_last:
		var v := (xf.origin - _last_xf.origin) / delta
		var a := (v - _vel) / delta
		_vel = v
		_acc = _acc.lerp(_to_skel(a), clampf(delta / 0.15, 0.0, 1.0)) # 低通：瞬时噪声不抖
		var want_k := clampf(_acc.length() / JITTER_FULL_ACC, 0.0, 1.0)
		_move_k = lerpf(_move_k, want_k, clampf(delta / (0.08 if want_k > _move_k else 0.5), 0.0, 1.0)) # 起抖快、收得慢
		var dq := (xf.basis.orthonormalized().get_rotation_quaternion() * _last_xf.basis.orthonormalized().get_rotation_quaternion().inverse())
		var yr := dq.get_euler().y / delta
		_yaw_rate = lerpf(_yaw_rate, clampf(yr, -3.0, 3.0), clampf(delta / 0.2, 0.0, 1.0))
	_last_xf = xf
	_has_last = true
	# 4 惯性：手臂/裙甲滞后于加速度；躯干扭转滞后于转向
	var lim := deg_to_rad(INERTIA_MAX_DEG)
	var k := deg_to_rad(INERTIA_DEG_PER_MPS2)
	var fwd_acc := -_acc.z
	var tgt := Vector3(clampf(-fwd_acc * k, -lim, lim), clampf(-_yaw_rate * 0.25, -0.3, 0.3), clampf(-_acc.x * k, -lim, lim))
	var r := _spring3(_in, _in_v, tgt, 1.6, 0.35, delta) # 欠阻尼：回位时多晃一下
	_in = r[0]; _in_v = r[1]
	# 2 头部跟踪 / 扫视
	var want := Vector2.ZERO # 没有目标就看正前方，不扫视
	var tg = body.get("_target")
	if tg != null and is_instance_valid(tg):
		var d := _to_skel((tg as Node3D).global_position - skel.global_position)
		if d.length() > 0.01:
			d = d.normalized()
			want = Vector2(clampf(atan2(-d.x, -d.z), -deg_to_rad(LOOK_MAX_YAW), deg_to_rad(LOOK_MAX_YAW)),
				clampf(atan2(d.y, Vector2(d.x, d.z).length()), -deg_to_rad(LOOK_MAX_PITCH), deg_to_rad(LOOK_MAX_PITCH)))
	var rl := _spring3(Vector3(_look.x, _look.y, 0), Vector3(_look_v.x, _look_v.y, 0), Vector3(want.x, want.y, 0), 1.1, 0.8, delta)
	_look = Vector2(rl[0].x, rl[0].y); _look_v = Vector2(rl[1].x, rl[1].y)
	# 5 后坐：快弹簧回零
	_poll_bazooka()
	_poll_grenade(delta)
	var rr := _spring3(_rc, _rc_v, Vector3.ZERO, 3.0, 0.5, delta)
	_rc = rr[0]; _rc_v = rr[1]
	# 3 受击：弹簧回零
	var rh := _spring3(_hit, _hit_v, Vector3.ZERO, 2.2, 0.45, delta)
	_hit = rh[0]; _hit_v = rh[1]
	_apply()

func _apply() -> void:
	if _stopped or skel == null or not is_instance_valid(skel): return
	var t0 := Time.get_ticks_usec()
	# 移动扰动：几组不成倍数的频率叠加 = 不规则的轻抖（不是呼吸那种规则起伏），悬停时乘 0
	var breath := (sin(TAU * _t * 0.83) * 0.6 + sin(TAU * _t * 1.91 + 1.1) * 0.4) * _move_k
	var breath2 := (sin(TAU * _t * 1.07 + 0.4) * 0.6 + sin(TAU * _t * 2.33 + 2.0) * 0.4) * _move_k
	var flutter := (sin(TAU * _t * 1.7) * 0.6 + sin(TAU * _t * 2.9 + 0.7) * 0.4) * _move_k
	var hit_ang := _hit.length()
	var hit_axis := _hit / hit_ang if hit_ang > 1e-5 else Vector3.RIGHT
	var X := Vector3.RIGHT
	var Y := Vector3.UP
	var Z := Vector3.BACK
	var arm_k_l := ARM_SCALE * _arm_w
	var arm_k_r := ARM_SCALE * _arm_w * (0.35 if _fire_quiet > 0.0 else 1.0)
	# 骨架空间里的附加旋转（左乘到骨的全局朝向上）
	var rot := {
		"Hips": Quaternion(X, deg_to_rad(0.8) * breath2) * Quaternion(Z, _in.z * 0.25),
		"Spine": Quaternion(hit_axis, hit_ang * 0.4) * Quaternion(Y, _in.y * 0.3),
		"Chest": Quaternion(X, deg_to_rad(1.6) * breath + _rc.z) * Quaternion(Y, _look.x * 0.2 + _in.y * 0.4) * Quaternion(hit_axis, hit_ang * 0.6),
		"Neck": Quaternion(Y, _look.x * 0.3) * Quaternion(X, _look.y * 0.4),
		"Head": Quaternion(Y, _look.x * 0.5) * Quaternion(X, _look.y * 0.6) * Quaternion(hit_axis, hit_ang * 0.5),
		"UpperArm.L": Quaternion(X, (deg_to_rad(2.5) * breath2 + _in.x) * arm_k_l + _rc.y * 0.4 * _arm_w) * Quaternion(Z, _in.z * arm_k_l) * Quaternion(hit_axis, hit_ang * 0.6 * arm_k_l),
		"UpperArm.R": Quaternion(X, (deg_to_rad(2.5) * breath + _in.x) * arm_k_r + _rc.x * 0.4 * _arm_w) * Quaternion(Z, _in.z * arm_k_r) * Quaternion(hit_axis, hit_ang * 0.6 * arm_k_r),
		"LowerArm.L": Quaternion(X, (deg_to_rad(2.0) * breath + _in.x * 0.6) * arm_k_l + _rc.y * _arm_w),
		"LowerArm.R": Quaternion(X, (deg_to_rad(2.0) * breath2 + _in.x * 0.6) * arm_k_r + _rc.x * _arm_w),
		"Skirt.L": Quaternion(X, _in.x * 1.2 + deg_to_rad(1.5) * flutter) * Quaternion(Z, _in.z * 1.2),
		"Skirt.R": Quaternion(X, _in.x * 1.2 - deg_to_rad(1.5) * flutter) * Quaternion(Z, _in.z * 1.2),
		"SkirtB": Quaternion(X, _in.x * 1.4 + deg_to_rad(2.0) * flutter),
		"SkirtF.L": Quaternion(X, _in.x * 1.4 + deg_to_rad(2.0) * flutter),
		"SkirtF.R": Quaternion(X, _in.x * 1.4 - deg_to_rad(2.0) * flutter),
		"Thruster.L": Quaternion(X, -_in.x * 0.8 + deg_to_rad(2.5) * breath2),
		"Thruster.R": Quaternion(X, -_in.x * 0.8 + deg_to_rad(2.5) * breath),
		"Backpack": Quaternion(X, deg_to_rad(0.8) * breath),
	}
	for n in rot:
		if not _b.has(n): continue
		if _arm_w < 0.01 and n in ARM_BONES: continue # 让给武器层：一个字节都不写
		var i: int = _b[n]
		var cur := skel.get_bone_pose_rotation(i)
		if not (_wrote_rot.has(i) and cur.is_equal_approx(_wrote_rot[i])): _base_rot[i] = cur
		var p: Quaternion = _prest[i]
		var q: Quaternion = (p.inverse() * (rot[n] as Quaternion) * p * (_base_rot[i] as Quaternion)).normalized()
		skel.set_bone_pose_rotation(i, q)
		_wrote_rot[i] = q
	_apply_grenade_aim()
	# 1 浮沉：Hips 上下（骨架空间 Y → 父局部）
	if _b.has("Hips"):
		var i: int = _b["Hips"]
		var cur_p := skel.get_bone_pose_position(i)
		if not (_wrote_pos.has(i) and cur_p.is_equal_approx(_wrote_pos[i])): _base_pos[i] = cur_p
		var off := (_prest[i] as Quaternion).inverse() * Vector3(0, BOB * breath, 0)
		var np: Vector3 = _base_pos[i] + off
		skel.set_bone_pose_position(i, np)
		_wrote_pos[i] = np
	# 肩盾 / 握枪跟随在我们之前跑过，重跑一次让它们跟上改动后的骨
	if body.has_method("_sync_shoulder_armor"): body._sync_shoulder_armor()
	if body.has_method("_sync_gun_grip"): body._sync_gun_grip()
	cost_usec += Time.get_ticks_usec() - t0
	cost_calls += 1
