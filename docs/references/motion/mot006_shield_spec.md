# MOT-006 柯西举盾三段剪辑 · 规格

- 日期：2026-12-05 · 作者：动作设计 · 状态：**交付**（3/3 + §6 巡航变体 3/3）
- 依据：MOT-005 W1（架构师已批准）。来源是原件 `assets/models/xi/anim/xi_shield.glb`（1.867 s），**只截取、不改造型**，因此属于既有姿态的**复用**，不是影片复刻。

## 1. 文件

| 文件 | 动画名 | 时长 | 键（30 fps） | 循环 | 来源 |
|---|---|---|---|---|---|
| `assets/animation/xi/xi_shield_up.glb` | shield_up | 0.267 s | 9 | 否 | 原件第 0–8 键（抬盾） |
| `assets/animation/xi/xi_shield_hold.glb` | shield_hold | 2.0 s | 61 | **是** | 原件第 8 键的峰值姿态，加微动 |
| `assets/animation/xi/xi_shield_down.glb` | shield_down | 0.267 s | 9 | 否 | 原件第 47–55 键（放盾） |

- 结构与 MOT-002 相同：根节点 `Xi_Rig`，51 个 skin joint，没有网格，每个文件一段动画。
- 构建脚本：`assets/animation/xi/_src/build_mot006.py`。
- 实测（离线采样）：
  - UpperArm.L 峰值 35.4°，与原件一致。
  - 接缝：`shield_up` 末帧 → `shield_hold` 首帧 0.046°；`shield_hold` 循环首尾 0.046°；`shield_hold` → `shield_down` 首帧 0.044°；`shield_down` 末帧 = 原件末帧（0.043°）。这些差值都在浮点噪声范围内。
  - 原件平台段（第 8–47 键）全身漂移 <0.05°，所以 hold 取单一姿态不会丢掉信息。
- hold 微动：UpperArm.L ±0.5°、LowerArm.L ±0.3°，正弦波，周期 2.0 s。作用是让盾看起来是“举着”，而不是冻结。

## 2. 名字冲突检查（架构师要求）

`shield_up / shield_hold / shield_down` **不会**被运行时安装器重建：

- `AceMotion.install` 只重建 `fly`、`fly_*`、`turn_*`、`dash_*`（`ace_motion.gd:21`）；
- `GunMotion.install` 只为 idle、`fly_*`、`dash_*`、`turn_*` 生成持枪覆盖（`gun_motion.gd:144`）；
- `SaberMotion.install` 和 `AceMotion.finish` 只处理 `slash`、`trans_*`。

⇒ **不需要**加进 W0 的跳过名单。名字也和现有剪辑不重复，`_graft_extras` 可以正常嫁接。

## 3. 接入建议（程序员）

登记：在 `SuitProfile.xi()` 的 `model_anim_files` 中追加这 3 个路径。

| 事件 | 播放 | 过渡 |
|---|---|---|
| 后侧键按下，并且 `raise_shield()` 成功 | `shield_up` 一次 → 接着 `shield_hold` 循环 | `shield_up` 用 `BLEND_BURST_IN` 淡入；接 hold 时淡入 0（两者首尾逐帧对齐） |
| 保持期间（`shield_up == true`） | `shield_hold` 循环 | — |
| 松开后侧键，或 `shield_timer` 到 0，或盾被收回 | `shield_down` 一次 → 回到 idle 或 fly_* | 淡入 0；播完按 FSM 现有方式回到待机（约 0.12–0.18 s） |
| melee_guard 格挡成功（原来会重播 `shield`） | 保持 `shield_hold`，不要重播 | — |

- FSM 的 `ACTION` 状态是一次性的，播完就回待机。`shield_hold` 需要一种“保持态”：可以仿照 `cruise_idle` 的保持方式，也可以在 `shield_up` 期间每帧重新请求。具体选哪种由程序员按 FSM 结构决定。
- 与分层瞄准的关系：只动左臂，所以和右臂 IK、Chest 扭转、MOT-004 后坐力都不冲突。按 MOT-005 第 5 项的决定，举盾期间允许开枪。
- 巡航形态：~~按 MOT-005 第 4 项举盾前先自动退出巡航~~ **已被 MOT-007 r2 取代**：所有武器都不退出巡航，巡航中改播 §6 的 `*_cruise` 变体。
- 原来的 `shield` 剪辑（1.867 s）保留，供 Classic 或 AI 继续使用，不必删除。

## 4. 预览

`docs/references/motion/mot006/`：`rest`、`shield_up_end`、`shield_hold`、`shield_down_mid` 四个时刻，每个时刻都有 `front34` 和 `side` 两个视角，汇总在 `contact_sheet.png`。

- “rest”列是 movie 骨架的静态姿态，只用于参照，**不是**剪辑的起始帧：剪辑的起止帧沿用原 shield 的飞行姿态。
- 预览没有包含 AceMotion 的程序化躯干。

## 5. 限制

- 没有在 Godot 中实测，由程序员接入时验证。
- 举盾的造型直接沿用原件，没有对照影片调整。影片战斗段里没有找到柯西举盾的清楚镜头，标为**待定**。

## 6. 巡航变体（增补，2026-12-05）

依据：MOT-007 r2 §B.4（所有武器都不退出巡航），架构师已批准。

| 文件 | 动画名 | 时长 | 键 | 循环 |
|---|---|---|---|---|
| `assets/animation/xi/xi_shield_up_cruise.glb` | shield_up_cruise | 0.267 s | 9 | 否 |
| `assets/animation/xi/xi_shield_hold_cruise.glb` | shield_hold_cruise | 2.0 s | 61 | **是** |
| `assets/animation/xi/xi_shield_down_cruise.glb` | shield_down_cruise | 0.267 s | 9 | 否 |

- 构造（脚本 `assets/animation/xi/_src/build_mot006_cruise.py`）：
  - 左臂链（`UpperArm.L`、`LowerArm.L`、`Hand.L`、`hand_L`、`shield_L`）逐帧取自 §1 的三段剪辑。
  - 其余 46 根骨骼固定为 movie 骨架内嵌的 `cruise_idle` 第 0 帧。选它是因为运行时实际播放的就是这一段：主实例的剪辑优先于同名的 extras。
  - 文件结构与 §1 相同。
- 起止修正：原 up 的首帧和 down 的末帧，左臂停在常规形态的飞行姿态，与 `cruise_idle` 的左臂相差 52.9°。处理方法是加一个按 smoothstep 衰减的偏移：up 第 0 帧和 down 末帧等于 `cruise_idle`，up 末帧和 down 首帧保持原样，因此与 hold 的接缝不变。
- 实测（离线采样）：
  - 非左臂骨骼与 `cruise_idle` 的差值为 0.000°/0.000 m。
  - hold 的左臂与原件的差值为 0.000°。up/down 只在巡航一端偏离原件，偏离量从 52.9° 衰减到 0。
  - 接缝全部 0.000°：`cruise_idle`→up、up→hold、hold 循环、hold→down、down→`cruise_idle`。
- 干涉：引用 MOT-007 探针的结果。巡航姿态下盾的触碰顶点为 178，常规形态为 713，所以不需要降低幅度。这次没有为 up/down 的修正弧线单独跑探针。
- D2-a 重导出（2026-12-05）：首版的根节点误为 `Xi_Rig.001`（Godot 中显示为 `Xi_Rig_001`），导致轨道绑定失败。原因是脚本重命名的顺序不对，现已修正，并加了断言。已读取 GLB 的 JSON 核对：三段的场景根节点都是 `Xi_Rig`，channel 的目标节点都是 51 个，并且与 `xi_shield_up.glb` 的节点名集合完全相同。
- 名字冲突：`*_cruise` 不在 AceMotion、GunMotion、SaberMotion 的重建名单内，所以不需要加入 W0 跳过名单。
- 接入（程序员）：
  - 登记方式与 §3 相同。
  - 当 `in_cruise_form()` 为 true 时，把 `shield_up`、`shield_hold`、`shield_down` 换成对应的 `*_cruise`。其余过渡与 §3 相同。
  - down 播完后回到 `cruise_idle`。
  - 如果举盾期间切换形态：本版不做跨形态混合，建议让当前段播完，再按新形态选择下一段。这一点是待定项，交给 FSM 决定。
- 预览：`docs/references/motion/mot006_cruise/`，汇总在 `contact_sheet.png`。共 4 列（cruise_idle、up 末帧、hold、down 中帧），每列都有 front34 和 side 两个视角。
- 游戏内验证（D2-c，2026-12-05）：通过。骨骼角度与 GLB 键值逐项相符：只播动画时 ≤0.2°；运行时修改器全部开启时 ≤0.4°，说明没有任何东西覆盖左臂。重拍截图（`work/xi_testbed/d2b_*`）中，idle、up、hold、down 的盾位变化与离线预览一致，翼全程保持巡航展开，未见明显穿模。盾的朝向沿用原件，在肩上方横置，正面遮挡有限，常规形态也是如此。是否改成正面格挡另立任务、两种形态一起改，并和影片对照一起定，标为**待定**。
- 限制：预览不含 AceMotion 的程序化躯干；举盾造型仍然沿用原件，与影片的对照标为**待定**。
