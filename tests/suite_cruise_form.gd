class_name SuiteCruiseForm
extends RefCounted
## 巡航形态层的**门**（棒 12 测试官 · 2026-09-26）。
##
## ## 为什么要有这一套
##
## 用户一句话点穿了架构缺口：「**正常按 shift 或者切换进辅助驾驶模式的时候
## 就是巡航姿态**」—— 也就是说，巡航形态是玩家**飞行的常态**，不是开火那一瞬间。
##
## 上游 GUIDE §6.7 的约定是「**morph 管形态、骨骼管过程**」：巡航形态本该由
## `cruise_on` morph 负责，待机动作 `fly` 只管呼吸微摆。工程侧
## `_tick_cruise_morph()` 也是照这个写的 —— 但它找的是 **blend shape**。
##
## 新交付的三件 glb **blend shape = 0**（形态改由骨骼承载），那条链路于是
## 静默空转，产出一串**全都不报错**的后果：
##
##   * 按住 Shift 机体**一个像素都不动**（形态不显示）；
##   * `cruise_morph` 恒 0 ⇒ `ModelAnimFSM.set_form(cruise_morph >= 0.5)` 恒 false
##     ⇒ **连巡航版全弹发射都选不上**，一路播常态版；
##   * `fly` 里那 8 根形态骨的微摆 key 还会把形态**主动压回常态**
##     （上游 PIPELINE §7.8 预警过这件事）。
##
## 这一套把那三条变成断言，并钉住新装的骨骼形态层。形态层有**两档**
##（N42·十三 —— **曲线层** `FormCurveModifier` 优先、**两点层** `CruiseFormModifier` 回退）：
##
##   ① **构建**：什么时候该有形态层、什么时候必须为 null（老资产零影响）；
##   ② **曲线层逻辑**：端点自检（首帧=常态、末帧=巡航）、缺骨回退、对不上就整层弃用；
##   ③ **老资产零影响**。
## 12-10 用户：删除依赖旧柯西模型（archive/hidden_models/…，已不在磁盘）的交接 / 行为 / 回退 / 帧末焊四段。

## 形态骨门槛。柯西实测的天然分界：第 8 名 75.01°，第 9 名 0.046°。
const MIN_DEG := 0.5

static func run(t: T, host: Node) -> void:
	t.suite("CruiseForm / 构建与门槛")
	await _build(t, host)
	t.suite("CruiseForm / 曲线层逻辑（合成骨架）")
	await _build_curve(t, host)
	t.suite("CruiseForm / 老资产零影响")
	await _zero(t, host)


# ============================================================ ① 构建与门槛

## 用**合成骨架**测纯逻辑：什么时候建得起来、门槛怎么筛、边界怎么退。
##
## 不依赖真资产，所以它坏了就一定是逻辑坏了，不会是"资产换了"。
static func _build(t: T, host: Node) -> void:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	host.add_child(skel)
	skel.add_bone("Big")       # idx 0
	skel.add_bone("Tiny")      # idx 1
	skel.add_bone("NoKey")     # idx 2
	await host.get_tree().process_frame

	var q30 := Quaternion(Vector3.RIGHT, deg_to_rad(30.0))
	var q02 := Quaternion(Vector3.RIGHT, deg_to_rad(0.2))
	var normal := {"Big": Quaternion.IDENTITY, "Tiny": Quaternion.IDENTITY, "NoKey": Quaternion.IDENTITY}
	var cruise := {"Big": q30, "Tiny": q02, "NoKey": Quaternion.IDENTITY}

	var m := CruiseFormModifier.setup(skel, normal, cruise)
	t.ok(m != null, "有形态差（30°）就能建起形态层")
	if m == null:
		skel.free()
		return
	t.eq(m.form_bone_count(), 1,
		"★ 门槛生效：只收差 > %.1f° 的骨（30° 收、0.2° 滤、0° 滤）" % MIN_DEG)
	var picked := m.form_bones(skel)
	t.eq(picked[0] if picked.size() > 0 else "?", "Big", "收进来的正是那根 30° 的骨")
	t.not_ok(picked.has("Tiny"), "0.2° 的骨被滤掉（噪声不进门）")
	t.not_ok(picked.has("NoKey"), "0° 的骨被滤掉（rest 不算形态）")

	# ---- 边界：这四条任何一条崩了，老资产/半成品资产就会在运行期炸 ----
	t.ok(CruiseFormModifier.setup(null, normal, cruise) == null, "无骨架 ⇒ null（不崩）")
	t.ok(CruiseFormModifier.setup(skel, normal, {}) == null, "空巡航基准 ⇒ null")
	t.ok(CruiseFormModifier.setup(skel, {}, cruise) == null, "空常态基准 ⇒ null（算不出差）")
	t.ok(CruiseFormModifier.setup(skel, {"Nope": Quaternion.IDENTITY},
		{"Nope": q30}) == null, "骨名在骨架上找不到 ⇒ null（不崩）")
	var flat := {"Big": q30, "Tiny": q30, "NoKey": q30}
	t.ok(CruiseFormModifier.setup(skel, flat, flat) == null,
		"两份基准完全相同 ⇒ null（没有形态差，不需要形态层）")

	# ---- 只给"部分骨"也能建：缺的那根按"没有形态差"处理 ----
	var partial := CruiseFormModifier.setup(skel, {"Big": Quaternion.IDENTITY}, cruise)
	t.ok(partial != null and partial.form_bone_count() == 1,
		"常态基准只给一根骨时仍能建（缺的骨不参与）")

	skel.free()


static func _curve_target_at(fc: FormCurveModifier, bone_idx: int, morph: float) -> Quaternion:
	var keep := fc.morph
	fc.morph = morph
	var q := fc.curve_target_of(bone_idx)
	fc.morph = keep
	return q


# ============================================================ ②' 曲线层逻辑（合成骨架）

## 曲线层的**纯逻辑**门（合成骨架，不依赖真资产）。
##
## 装真资产测的是"柯西这条曲线对不对"；这里测的是"曲线层这套**规则**对不对" ——
## 换资产、换曲线源时，坏掉的一定是这里。
static func _build_curve(t: T, host: Node) -> void:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	host.add_child(skel)
	skel.add_bone("Big")
	await host.get_tree().process_frame

	var q0 := Quaternion.IDENTITY
	var q30 := Quaternion(Vector3.RIGHT, deg_to_rad(30.0))
	var normal := {"Big": q0}
	var cruise := {"Big": q30}

	# ---- 端点吻合 ⇒ 建得起来 ----
	var good := {"t0": 0.0, "t1": 1.0, "bones": {"Big": {
		"t": PackedFloat32Array([0.0, 0.5, 1.0]),
		"q": [q0, Quaternion(Vector3.RIGHT, deg_to_rad(5.0)), q30],
	}}}
	var m := FormCurveModifier.setup(skel, normal, cruise, good)
	t.ok(m != null, "★ 端点吻合的曲线 ⇒ 曲线层建得起来")
	if m != null:
		t.eq(m.form_bone_count(), 1, "曲线层形态骨 1 根")
		t.eq(m.fell_back.size(), 0, "有独立曲线的骨不记入 `fell_back`")
		# ★★ 端点一律用**四元数恒等**判，⛔ 不用角度容差：
		#   `Quaternion.angle_to()` 内部是 `acos(2d²−1)`，而 `d = dot(q,q)` 在 float32 下是
		#   `1 − 1.2e-7` ⇒ `acos(1 − 2.4e-7)` = **0.0396°**。
		#   **同一个四元数自比也有 0.0396° 的噪声底**（实测逐位吻合）⇒ 任何 < 0.04° 的角度
		#   容差都是**不可达判据**（会 flaky）。恒等比较没有这个问题。
		t.ok(m.curve_target_of(0).is_equal_approx(q0), "曲线层 morph=0 的目标**就是**常态基准")
		t.ok(_curve_target_at(m, 0, 1.0).is_equal_approx(q30), "曲线层 morph=1 的目标**就是**巡航基准")
		t.lt(m.endpoint_max_deg, 0.1, "端点自检读数 ≈ 0（0.1° 已远高于 float32 噪声底 0.04°）")
		t.eq(m.key_count, 3, "`key_count` 如实反映该骨关键帧数")

	# ---- ★★ 端点对不上 ⇒ **整层放弃**（拦住"半升级"）----
	# 曲线与常态/巡航基准不同源时，硬塞进去的后果是"形态错位且不报错"。
	# 宁可整层不用（回退两点线性），也不要用一段对不上的姿态。
	var bad := {"t0": 0.0, "t1": 1.0, "bones": {"Big": {
		"t": PackedFloat32Array([0.0, 1.0]),
		"q": [q0, Quaternion(Vector3.RIGHT, deg_to_rad(7.0))],
	}}}
	t.ok(FormCurveModifier.setup(skel, normal, cruise, bad) == null,
		"★★ 曲线**末帧**对不上巡航基准（7° vs 30°）⇒ 整层放弃，上层回退两点层")
	var bad2 := {"t0": 0.0, "t1": 1.0, "bones": {"Big": {
		"t": PackedFloat32Array([0.0, 1.0]),
		"q": [Quaternion(Vector3.RIGHT, deg_to_rad(25.0)), q30],
	}}}
	t.ok(FormCurveModifier.setup(skel, normal, cruise, bad2) == null,
		"★★ 曲线**首帧**对不上常态基准（25° vs 0°）⇒ 同样整层放弃")

	# ---- 曲线里没有这根骨 ⇒ 退回两点线性，并**如实记录** ----
	var m2 := FormCurveModifier.setup(skel, normal, cruise, {"t0": 0.0, "t1": 1.0, "bones": {}})
	t.ok(m2 != null, "曲线里没有该骨 ⇒ 仍建得起来（退回两点，形态不缺块）")
	if m2 != null:
		t.eq(m2.fell_back.size(), 1, "并如实记入 `fell_back`（不是静默退回）")
		t.ok(m2.fell_back.has("Big"), "`fell_back` 里就是那根骨")
		# ★ 用**四元数恒等**判「真的到巡航姿态」——比角度容差更严，且不受 float32 噪声底影响
		#   （`angle_to` 自比就有 0.0396° 噪声，见 ②' 那组里的注释）。
		t.ok(_curve_target_at(m2, 0, 1.0).is_equal_approx(q30),
			"退回两点的骨在 morph=1 **恰好**到巡航姿态（与两点层同结果）")
		t.ok(_curve_target_at(m2, 0, 0.0).is_equal_approx(q0),
			"退回两点的骨在 morph=0 **恰好**是常态")

	# ---- 空曲线字典 ⇒ 全部走两点回退（**不是** null：有形态差就该有形态层）----
	t.ok(FormCurveModifier.setup(skel, normal, cruise, {}) != null,
		"空曲线字典 ⇒ 全部退回两点（不是 null）")

	# ---- 边界：任何一条崩了，老资产/半成品资产就会在运行期炸 ----
	t.ok(FormCurveModifier.setup(null, normal, cruise, good) == null, "无骨架 ⇒ null（不崩）")
	t.ok(FormCurveModifier.setup(skel, normal, {}, good) == null, "空巡航基准 ⇒ null")
	t.ok(FormCurveModifier.setup(skel, {}, cruise, good) == null, "空常态基准 ⇒ null（算不出差）")
	var flat := {"Big": q30}
	t.ok(FormCurveModifier.setup(skel, flat, flat, good) == null,
		"两份基准完全相同 ⇒ null（没有形态差，不需要形态层）")

	# ---- 门槛必须与两点层**同判据**（两档挑出的骨必须一致）----
	t.ok(FormCurveModifier.setup(skel, normal, {"Big": Quaternion(Vector3.RIGHT, deg_to_rad(0.2))},
		good) == null,
		"★ 与两点层同判据：差 < %.1f° 的骨不进形态层" % MIN_DEG)

	skel.free()


# ============================================================ ③ 老资产零影响

## 老资产（无骨架）上形态层必须是 null —— **没有形态层**这件事本身是设计边界，
## 不是降级。18 个老机体每一个都走这里，所以判据是"静默、安全"。
static func _zero(t: T, host: Node) -> void:
	# ★ 2026-09-28（N49）：样本从「古斯塔夫」换成「**阿利宙斯 · 巡航形态**」。
	#   古斯塔夫**已接线（27 段）**，而且它的新主模型 `gustav_fly.glb`
	#   **自带骨架**（46 骨）⇒ 拿它当"无骨架老资产"会**测错对象**
	#   （下面第一条 `_model_skel == null` 会直接变成红的）。
	#   ★ 五台机体现已**全部接线**，唯一还走老路径的就是阿利宙斯巡航形态。
	#   判据**逐字未变**（仍然是"形态层/曲线层必须为 null"），只换样本 ＋ 加一道前置。
	var oldp := SuitProfile.arizeus(SuitProfile.ArizeusForm.CRUISE)
	t.eq(oldp.model_anim_files.size(), 0,
		"样本确实是老资产（前置：⛔ 它哪天接线了，就得换样本）")
	var body := FlightBody.new()
	body.profile = oldp
	body.use_placeholder = false
	host.add_child(body)
	body.set_physics_process(false)
	await host.get_tree().physics_frame
	await host.get_tree().physics_frame
	body.set_physics_process(false)

	t.ok(body._model_skel == null, "老资产没有骨架（前置）")
	t.ok(body._cruise_form == null, "★ 老资产 ⇒ 形态层为 null（零影响，不是降级）")
	t.ok(body._form_curve == null, "★ 老资产 ⇒ 曲线层也为 null（两档都不进）")
	t.ok(body.model_fsm != null, "老资产的 model_fsm 仍是哑机（契约：永不 null）")
	# 形态层的存在与否不许影响 `cruise_morph` 的推进语义
	body.cruise_morph = 0.0
	body.profile.cruise_morph = true
	body.fm.boosting = true
	body.fm.hovering = false
	for i in 40:
		body._tick_cruise_morph(1.0 / 60.0)
	t.gt(body.cruise_morph, 0.99,
		"老资产（有 blend shape 的走法）cruise_morph 照样推进到 1（没被形态层改动破坏）")

	body.free()
