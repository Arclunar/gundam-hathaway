# MOT-002 柯西新增动作剪辑 · 规格

- 日期：2026-12-05 · 作者：动作设计 · 状态：**交付**（6/6 段）
- 依据：`mot001_audit.md` §4 G1、§4.1。v2 已取消挡位（`docs/issue/make_xi_better.md`），所以前压改为**按实际速度**驱动。
- 影片姿态参照：1:26:58、1:27:16、1:28:41、1:31:46、1:31:49。所有角度均为**近似**（来自目测），不是复刻。

## 1. 文件

| 文件 | 动画名 | 时长 | 帧（30 fps） | 循环 | 基底 |
|---|---|---|---|---|---|
| `assets/animation/xi/xi_cruise_lean_mid.glb` | cruise_lean_mid | 2.0 s | 61 键 | 是 | fly_f |
| `assets/animation/xi/xi_cruise_lean_high.glb` | cruise_lean_high | 2.0 s | 61 键 | 是 | fly_f |
| `assets/animation/xi/xi_fly_u.glb` | fly_u | 2.0 s | 61 键 | 是 | fly_f |
| `assets/animation/xi/xi_fly_d.glb` | fly_d | 2.0 s | 61 键 | 是 | fly_f |
| `assets/animation/xi/xi_dash_u.glb` | dash_u | 0.4 s | 13 键 | 是 | dash_f |
| `assets/animation/xi/xi_dash_d.glb` | dash_d | 0.4 s | 13 键 | 是 | dash_f |

- 结构与 `assets/models/xi/anim/` 中现有的剥壳件一致：根节点 `Xi_Rig`，skin 有 51 个 joint，没有网格，每个文件一段动画。轨道是全身 51 骨的 T/R/S。
- Godot 导入后应得到轨道 `Xi_Rig/Skeleton3D:<骨名>`。**这一点尚未在 Godot 中实测**，请程序员接入时确认。
- 骨架：51 骨 rest 与 `xi_movie_rigged.glb` **逐骨一致**（构建脚本自检，平移 <1 mm、旋转 <0.1°，失配 0 根）。
- 循环接缝：首帧与末帧最大差 0.04–0.06°，与原 fly_f/dash_f 相同（0.046°）。
- 每段剪辑都是“基底剪辑的全部运动 + 骨架空间的固定偏移”。从基底切到新剪辑时只会看到偏移量的变化，不会跳。
- 构建脚本：`assets/animation/xi/_src/build_mot002.py`，可以重跑，参数都在 `CLIPS` 表里。

## 2. 实测偏移（相对基底同帧的最大旋转）

| 剪辑 | 主要偏移 |
|---|---|
| cruise_lean_mid | Thigh 13.5°（后摆）、Shin 10.9°、Foot 15°（绷脚）、UpperArm 8°（后收）、BinderBack 8°、Wing 7°、Head −6°（抬头） |
| cruise_lean_high | Thigh 26°、Foot 25°、BinderBack 15°、UpperArm 15°、Wing 13°、Head −12°、Shin 7°、LowerArm 6° |
| fly_u | Foot 20°（下指）、Head 9°（仰）、Thigh 6.5°、Shin −4°（伸直）、Spine −3° |
| fly_d | Shin 41°（收膝）、Thigh 26.5°（前抬）、Foot 10°、UpperArm 8°（前护）、Spine 4°、Chest 4°、Head 7°（俯） |
| dash_u | fly_u 幅度 ×1.5：Foot 30°、Head 12.5°、Thigh 11.7° |
| dash_d | fly_d 幅度 ×1.5：Shin 64°、Thigh 38°、UpperArm 12° |

fly_* 与 cruise_lean_* 在 Thigh 上叠加了 ±1.5°（high 为 ±1.0°）、周期 2 s 的呼吸起伏，Head 为它的 0.6 倍。dash_* 不加呼吸。

**这些剪辑不含整机俯仰。** 前压角由程序员在 `model_pivot` 或 Hips 上按速度做程序化旋转；剪辑只负责四肢造型。

## 3. 接入建议（程序员）

登记：把 6 个路径追加到 `SuitProfile.xi()` 的 `model_anim_files`。动画名与现有剪辑不重名，不会被 `_graft_extras` 的同名规则吞掉。

| 条件 | 剪辑与权重 | 过渡 |
|---|---|---|
| 前进，速度比 `r = v / v_max(当前形态)` | `fly_f` 为底；`cruise_lean_mid` 权重 `smoothstep(0.25, 0.55, r)`；`cruise_lean_high` 权重 `smoothstep(0.60, 0.90, r)`，两者叠在 mid 上 | 权重每帧以 4/s 趋近，约 0.25 s 跟上 |
| 程序化整机前压（与剪辑配套） | 俯仰角 ≈ `lerp(0°, 45°, r)`；Shift 加速时上限 60° | 响应 3/s |
| 上升或下降为主（\|v_y\| > 1.2 × 水平速度，与现有判据相同） | `fly_u` / `fly_d` | 交叉淡入 0.20 s |
| 同上并按住 Shift | `dash_u` / `dash_d` | 0.12 s |
| 斜向（前进 + 升降） | 先按主轴单选，混合留到下一版 | — |

如果 FSM 只支持单段播放：用 `r < 0.4 → fly_f`、`0.4–0.75 → cruise_lean_mid`、`> 0.75 → cruise_lean_high`，交叉淡入 0.25 s，阈值留 0.05 的滞回防止抖动。

## 4. 预览

`docs/references/motion/mot002/`：每段剪辑有 `<剪辑>_side.png`、`<剪辑>_rear34.png` 两张，`fly_f_*` 作对照，总览在 `contact_sheet.png`。

- 预览用 Blender Workbench 正交相机，在 movie 骨架上取 1/4 时长处的帧渲染。
- 预览**不含**程序化前压，只能比较四肢造型。
- 侧视相机角度未按机体正侧校准，看起来有倾斜，只适合不同剪辑之间相对比较。

## 5. 已知限制

- 没有在 Godot 里实机测试（按分工，由程序员接入时验证）。
- 斜向混合、刹车剪辑（G5）、悬停待机剪辑（G4）不在本批次。
- 巡航形态下是否也播这些剪辑，见巡航审计（MOT-003）；本批次都以常态 fly_f / dash_f 为基底。
