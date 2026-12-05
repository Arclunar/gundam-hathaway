# MOT-003 柯西巡航形态审计（只读）

- 日期：2026-12-05 · 作者：动作设计 · 状态：待架构师审核
- 需求来源：`docs/issue/make_xi_better.md:12`，原文是「按住z切换柯西巡航模式，后面的折叠机翼展开，速度为普通状态的1.5倍，原仓库应该有该动作，就是加速时柯西的动作」。
- 方法：代码走读，以及复用 MOT-001 的 GLB 解析结果。没有运行 Godot。

## 0. 结论

1. **用户说得对**：原仓库里有这个动作，而且触发条件正好是“加速”。`flight_body.gd:3733` 写的是 `want = 1.0 if (fm.boosting and not fm.hovering) else 0.0`，即在移动中按 Shift 加速，机体就会展开成巡航形态。
2. **这套机制可以整套复用来做“按 Z 切换”**，剪辑、形态焊接、FSM 状态都不用新做。要改的只有 `want` 的来源：从 `fm.boosting` 改成 Z 键。
3. **Simulation 里目前这套机制根本没在运行**：`XiSimulationPlayer` 重写了 `_physics_process`，没有调用父类，所以 `_tick_effects → _tick_cruise_morph` 不会执行，`cruise_morph` 一直是 0。这是从代码推断的，需要实机确认。

## 1. 原机制（XI）

### 1.1 进度 `cruise_morph`（0→1）

- 位置：`flight_body.gd:3727 _tick_cruise_morph()`，由 `_tick_effects()`（`:3934`）调用，每个物理帧执行一次。
- 目标：`want = boosting && !hovering`。佩涅洛佩有一个开关先例，`penelope_cruise_enabled`（`:3734-3735`）。
- 速度：`move_toward`，满程用时 `profile.cruise_morph_seconds = 0.45 s`（线性）。
- 例外：左右转身窗口 `_dash_spin_t > 0` 期间强制收回（`DASH_SPIN_STOW_SECONDS`）。Simulation 没有转身动作，这条不受影响。
- 判据：`in_cruise_form() = cruise_morph >= 0.5`（`:2232`，唯一真源）。

### 1.2 两个表现载体（同时生效，分工不同）

| 载体 | 写哪些骨 | 怎么驱动 | 文件 |
|---|---|---|---|
| ① 形态焊接 `XiMovieMotion.weld(morph)` | 18 根 `Movie_*` 刚体面板骨（后部折叠翼、面板） | 每帧在帧末按 `cruise_morph` 对 `form_on` 剪辑取样（时间 = morph × 0.433 s）。**连续跟随进度** | `xi_movie_motion.gd`，调用点在 `flight_body.gd:2097 _weld_form_bones()` |
| ② 动作状态机 `ModelAnimFSM` | 51 根兼容骨（身体、四肢、Wing/Binder/RearHang） | `_tick_model_anim` 中 `set_form(in_cruise_form())`。进入时播一次 `form_on`（0.433 s，交叉淡入 `BLEND_FORM = 0.18 s`），然后循环 `cruise_idle`；退出时播一次 `form_off`（0.433 s），然后回到 `fly` | `model_anim_fsm.gd:470/859`，`suit_profile.gd:1491-1493` |

剪辑实测（MOT-001）：XI 主模型里的 `form_on/form_off/cruise_on` 各 0.433 s、29 键，面板骨最大转 135°，都是真动作；`cruise_idle` 是静态的巡航待机。嫁接件中的同名剪辑被主模型的同名剪辑覆盖，不生效。

### 1.3 巡航形态下其他动作族的行为

- `fly_*`、`turn_*`：**被抑制**（`flight_body.gd:2212-2221`，N56）。原因：它们是常态基准姿态，会把巡航位的手臂拉回持枪位（UpperArm.R 偏移 +89.5°）。
- `dash_*`：改播 `dash_cruise_<方向>`。这一族由 `AceMotion.install_cruise()`（`ace_motion.gd:159`）在建体时以 `cruise_idle` 为基线**程序化生成**，0.52 s，只动躯干和腿，保留翼与肩的巡航造型。前提是 `cruise_ready()`，即 `dash_cruise_f` 存在。
- 全弹发射：改播 `burst_cruise`。
- 收枪：`set_can_stow(in_cruise and stow_idle >= STOW_DELAY)`。巡航形态下空闲一段时间后，会把枪收起。

## 2. “按 Z 切换”能否直接复用：能

| 项 | 复用情况 | 需要的改动（程序员） |
|---|---|---|
| 展开/收起动作 | `form_on` / `form_off` / `cruise_idle` 原样复用 | 无 |
| 后部折叠翼展开 | 形态焊接原样复用 | 无 |
| 进度推进 | `_tick_cruise_morph` 原样复用 | ① 在 Sim 中每帧调用它（或者调用 `_tick_effects` 里与形态相关的那部分）；② `want` 改为读 Z 的状态，可仿照 `penelope_cruise_enabled` 的分支，加一个 XI 用的标志 |
| 巡航中冲刺 | `dash_cruise_*` 复用 | 确认 Sim 建体时 `AceMotion.install_cruise` 已执行（走 `flight_body.gd:1768`） |
| 速度 ×1.5 | 新增 | 建议按 `lerp(1.0, 1.5, cruise_morph)` 平滑放大 `top_speed`，避免在 0.5 阈值处速度突跳 |

**需要先确认的语义**：原文是“**按住** z 切换”。这句可以理解为按住期间保持巡航（松开就收起），也可以理解为按一下切换（开关）。这两种做法的实现量相同，都只是 `want` 的来源不同。请架构师向用户确认；没确认的话，我建议做开关，因为巡航是长时间保持的状态，一直按住手会累。

## 3. 进入和退出的过渡（现有，可直接用）

| 阶段 | 时间线 |
|---|---|
| 进入 | t=0 按下 Z → morph 线性上升，面板同步展开。t≈0.225 s 时 morph 到 0.5，FSM 播 `form_on`（交叉淡入 0.18 s，0.433 s）→ `cruise_idle` 循环。t=0.45 s 时面板展开完成 |
| 退出 | 再按 Z 或松开 → morph 线性下降，面板同步收起。降到 0.5 时 FSM 播 `form_off`（0.433 s）→ `fly`。全程约 0.45–0.66 s |
| 退出时正在冲刺或射击 | 由 FSM 现有的优先级处理：ACTION、BURST 状态锁定，结束后再完成形态切换 |

说明：面板走 morph，约 0.45 s 完成；身体走 FSM 剪辑，要晚 0.225 s 开始，持续 0.433 s。所以身体比面板晚大约 0.2 s 到位。这是原有行为，用户之前接受过。

## 4. 缺口（按影响排序）

| # | 缺口 | 影响 | 建议形式 |
|---|---|---|---|
| C1 | Sim 不推进 `cruise_morph`，形态永远是常态 | 高，功能完全不可用 | 程序员：接上 `_tick_cruise_morph` 并改 `want` |
| C2 | v2 的 Shift 是“加速”，不再表示巡航。如果保留原触发条件，按 Shift 也会展开翼，和 Z 冲突 | 高 | 程序员：XI 在 Sim 中只认 Z；Shift 只加大加速度 |
| C3 | 巡航形态下 MOT-002 的 `cruise_lean_*`、`fly_u/d` 不能播：它们以常态为基准，会把手臂拉出巡航位，和 N56 的问题一样 | 中 | 巡航形态中只用程序化整机前压，再加 `dash_cruise_*`。巡航中的升降和前压剪辑**先不做**，等用户看过测试版再定 |
| C4 | 巡航中右键瞄准：`weapon_pose` 的右臂 IK 会把手臂从巡航位拉出，可能和收枪逻辑打架 | 中 | 需要设计决定：巡航中是禁止瞄准、自动退出巡航，还是允许 IK 覆盖。影片里没有看清柯西在巡航形态下射击的镜头，标为**待定** |
| C5 | 速度 ×1.5 是新增需求，原形态切换不改变速度 | 中 | 程序员：按 morph 插值，见 §2 |
| C6 | 巡航中横移和后退没有专门的剪辑（`fly_*` 被抑制），只能看到 `cruise_idle` 加机体平移 | 低 | 先用程序化滚转和俯仰；如果用户反馈“横移僵硬”，再做 `cruise_strafe_l/r` |

## 5. 影片佐证

- 1:26:53：柯西在飞行中，后部翼和 binder 展开，机臂收拢。与 `cruise_idle` 的造型方向一致（**近似**，未逐件核对）。
- 截图只放在本地的 `work/motion_ref/key_a.jpg`。

## 6. 限制

- 结论 0.3（Sim 中形态不推进）是从代码推断的，没有在实机验证。建议程序员在 Sim 中按 Shift 前进时打印 `cruise_morph`，确认一直为 0。
- 原机制在 `flight_body` 里有很多门控（N55 接管窗口、祖先骨控制权等），本审计只追踪了与触发、过渡、动作族相关的路径。接入时请沿用现有入口，不要另写一套。
