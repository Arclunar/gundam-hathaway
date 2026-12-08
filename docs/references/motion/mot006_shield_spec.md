# MOT-006 柯西举盾三段剪辑 · 规格

- 日期：2026-12-05 · 作者：动作设计 · 状态：**交付**（3/3 + §6 巡航变体 3/3）
- **2026-12-08 R7-D：举盾姿态改为“盾在正前方”，两种形态 6 个文件已原名覆盖，见 §7。§1–§6 中关于举盾造型（肩上方横置）的描述已过时，文件结构、时长、接入方式仍然有效。**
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

## 7. R7-D 正前方举盾（2026-12-08，取代原件造型）

- 用户要求：举盾时盾的正面朝前，挡在驾驶舱和躯干前方，常规和巡航两种形态都改。
- 影片：没有找到柯西举盾格挡的清楚镜头，所以本节全部是**几何估计**。
- 构建脚本：`assets/animation/xi/_src/build_r7d_shield_front.py`，一次生成 6 个文件。
  - 原件备份在 `_src/mot006_orig/`（含 `.gdignore`，Godot 不会导入），脚本从备份读取，所以可以重复运行。
  - `build_mot006_cruise.py` 已作废：它会用常规形态的手臂覆盖巡航版本，**不要再运行**。

### 7.1 姿态

- 盾的网格（`tripo_part_9/10/37`）刚性挂在 `LowerArm.L` 上，长轴沿前臂。所以举盾的做法是让左前臂横在胸前，盾面朝前。
  - 盾的长轴从左往右横置，手端（右侧）抬高 15°。
  - 上臂向前内收，肘在胸前偏左。上臂绕自身轴的转角按"肘关节最接近纯铰链"搜索得到。
  - 握法（`Hand.L`、`hand_L`、`shield_L`）沿用原件 hold。
- **两种形态分别求解**：巡航剪辑的躯干比常规 hold 直立约 30°。如果直接沿用常规的手臂局部姿态，盾面会上仰 15°，盾顶只比眼低 0.04 单位，几乎封住前方视线。所以巡航版本在 `cruise_idle` 身体上单独求解。
- 实测（movie 网格，hold 首帧；1 单位 ≈ 28.5 m）：

| | 常规 | 巡航 |
|---|---|---|
| 盾面法线（机体系） | 正前 (0, −1, 0) | 正前 (0, −1, 0) |
| 盾顶低于眼位（`head` 骨） | 0.138 单位 ≈ **3.9 m** | 0.138 单位 ≈ **3.9 m** |
| 盾面在眼位前方 | 0.301 单位 ≈ 8.6 m | 0.324 单位 ≈ 9.2 m |
| 盾中心低于眼位 / 偏左 | ≈ 6.3 m / ≈ 2.4 m | ≈ 6.3 m / ≈ 2.5 m |
| 盾覆盖范围（宽 × 高） | ≈ 13.9 m × 5.3 m，横跨整个胸宽 | 同左 |
| 从眼位看，视线不被挡住的范围 | 水平线以下 24.6° 以上 | 水平线以下 23.1° 以上 |

- 驾驶舱视角建议：盾顶保持在眼位下方约 4 m，盾面在前方约 9 m。这样从眼位看，水平线以下约 24° 以上的视野完全不被遮挡，盾只挡画面下部（预览 `r7d/*_hold_eye.png`）。如果驾驶舱相机的垂直半视场超过 24°，画面下缘会看到盾的上沿，这是预期效果（表示正在举盾），不是穿模。
  - 如果想多露出一些视野，可以调大脚本的 `R7D_DROP`（盾顶到眼位的距离）。代价是盾往下移，胸口上缘会露出来。

### 7.2 剪辑

- 文件和动画名与 §1、§6 相同，原名覆盖：`xi_shield_{up,hold,down}.glb`、`xi_shield_{up,hold,down}_cruise.glb`。
  - 每个文件 51 骨、153 个通道，根节点 `Xi_Rig`（脚本断言）；帧数 9 / 61 / 9，30 fps。**接入代码不需要改。**
- 常规：除左臂链外，全身逐帧沿用原件。左臂链在 up 中从原件第 0 帧 ease-out 过渡到前举姿态，在 down 中 smoothstep 回到原件末帧。
- 巡航：全身固定为 `cruise_idle` 第 0 帧，左臂链从 `cruise_idle` 过渡到前举姿态再回来。
- hold 微动与原件相同：UpperArm.L ±0.5°、LowerArm.L ±0.3°，周期 2.0 s。
- 接缝（脚本断言 < 0.01°，实测全部 0.000°）：up 首帧等于起点姿态，up→hold、hold 循环、hold→down 都对齐，down 末帧等于终点姿态。

### 7.3 干涉

- 统计左臂链顶点与其余网格距离 < 0.004 单位（约 0.11 m）的点数：

| | 原件 hold | 前举 hold | up 中帧 | down 中帧 |
|---|---|---|---|---|
| 常规 | 214 | 844 | 414 | 61 |
| 巡航 | 245 | 1093 | 993 | 381 |

- 增加的点主要来自上臂横过胸前时贴近胸甲和颈部；巡航时左拳也贴近左胸甲。这是交叉护胸姿态必然出现的贴近。预览中没有看到盾或手臂穿过躯干。进游戏后请重点看左肩和胸口。
- 盾本身和机体没有接触：盾面在胸甲前方 0.1 单位（约 2.9 m）。

### 7.4 预览

- `docs/references/motion/r7d/contact_sheet.png`：上行常规、下行巡航。各列依次为原件正面、前举正面、前举 3/4、前举侧面、up 中帧 3/4、眼位视角。
- `mot006/` 和 `mot006_cruise/` 里的旧预览展示的是原件造型，仅作历史参照。

### 7.5 限制

- 没有影片依据，属于几何估计。
- 没有在 Godot 中实测。
- 预览不含 AceMotion 的程序化躯干和瞄准系统写入；运行时若有躯干扭转，盾会随躯干一起转动。
