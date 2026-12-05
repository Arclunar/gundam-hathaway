# MOT-005 柯西武器动作审计（只读）

- 日期：2026-12-05 · 作者：动作设计 · 状态：待架构师审核
- 范围：Classic 路径下柯西的步枪、火神炮、光束军刀、浮游导弹、盾；对照 Sim 的分层瞄准与巡航形态。
- 方法：代码走读，以及离线 GLB 曲线采样。没有运行 Godot。

## 0. 先更正 MOT-001 和 MOT-002（重要，会影响 V2-16 接入）

**运行时，柯西的 `fly / fly_* / turn_* / dash_*` 不是直接播 GLB 里的原样剪辑。** 建体时按以下顺序处理（`flight_body.gd:1765-1770`）：

1. `AceMotion.install`（`ace_motion.gd:8-31`）
   - 以原剪辑为底，**删掉** `Root/Hips/Spine/Chest/Neck/Head/Thigh/Shin/Foot/Toe/UpperArm.L/LowerArm.L` 这些骨的轨道，改用 `AceMotion.pose()` 程序化重建。
   - 重建结果存为 `__ace_<名>`，并通过 `pose_overrides` 替换原剪辑。
   - 原剪辑里**只有翼、Binder、右臂等未接管的骨会保留**。
   - 另外，如果没有 `dash_u/dash_d`，就**复制 `dash_f` 生成**。
2. `SaberMotion.install`：`slash` 换成程序化版本。
3. `GunMotion.install`：`shoot` 换成程序化版本；`idle/fly_/dash_/turn_` 各生成一个 `__gun_ready_*` 持枪覆盖版。
4. `AceMotion.finish`：`slash` 再包一层“右手放低步枪”；`trans_fly_to_slash`、`trans_slash_to_fly` 按插值重建。
5. `AceMotion.install_cruise`：生成 `dash_cruise_*`。

由此需要更正的地方：

- MOT-001 中“XI 没有 `dash_u/d`”是**错的**：运行时有，由 `dash_f` 复制后按 `vertical` 重建（髋 +14°、膝 ±18°/12°，俯仰 ∓5°）。
- MOT-001 中“`fly_*` 躯干 0°”只对 GLB 原件成立。运行时 `fly_f` 有程序化躯干俯仰约 6°（Hips 60%、Spine 25%、Chest 15%），膝约 22°。**“三挡看不出差别、整机不前压”的结论不变**：程序化俯仰同样不随速度变化，截图也印证了这一点。
- **MOT-002 的冲突**：
  - `fly_u` / `fly_d` 以 `fly_` 开头，会被 AceMotion 重建。`direction("fly_u")` 解析出零向量，结果就是普通的 `fly` 姿态，**我做的腿型会被丢掉**。
  - `dash_u` / `dash_d` 的情况相同：AceMotion 保留它们作为源剪辑，但会重建躯干、腿和头。
  - `cruise_lean_*` 名字不匹配任何前缀，所以**不受影响**，会原样播放。
  - 三种接入方案，请架构师选一种：
    - (a) 程序员在 `AceMotion.install` 中跳过 `fly_u/fly_d/dash_u/dash_d`。改动一行，我的剪辑原样生效。**推荐这个**，造型对照过影片。
    - (b) 弃用这 4 段，改为在 `AceMotion.pose()` 里给 `fly_u/d` 加 vertical 分支（参照现有 `dash_u/d`）。
    - (c) 给我的剪辑改名，例如 `climb` / `descend`，再让 FSM 映射过去。
  - 选 (a) 时注意：GunMotion 仍会为这 4 段生成 `__gun_ready_*` 版本，这是预期行为，因为它只改右臂。

## 1. Classic 武器动作清单

| 武器 | 运行时动作（实际播放） | 原 GLB | 触发 | 时长 / 关键参数 | 动哪些骨 |
|---|---|---|---|---|---|
| 光束步枪 | `shoot`，由 `GunMotion.build` 程序化生成；持枪基线为 `__gun_ready_*` | xi_shoot 0.4 s（被替换） | `fire_beam` 中 `play_model_action("shoot", true)`（`flight_body.gd:4468`） | 0.48 s，recoil 0.075，reach 0.88，lateral 0.16（`gun_motion.gd:76`） | 右臂 |
| 火神炮 | **无动作** | — | `fire_gun`（`:4179`） | `vulcan_interval`，过热后卡壳 | 不动骨。枪口取头部骨 `vulcan_port/stbd`（`_vulcan_muzzle_local`），方向取 `aim_point`，与头的朝向无关 |
| 光束军刀 | `slash`：SaberMotion 程序化生成，再由 `AceMotion.finish` 让右手放低步枪 | xi_slash 1.5 s（被替换） | `start_saber` 进入 `CHARGE` 时（`:4998`）。在吸附范围内会朝目标冲刺并锁定机头 | 1.14 s，windup 0.22，amplitude 1.08，torso 1.20；刀向有 6 个关键点（`saber_motion.gd:90`） | **左臂**持刀，躯干大幅扭转（原件参考：UpperArm.L 99.6°、Chest 13.7°、Hips 10.5°） |
| 军刀进出 | `trans_fly_to_slash` 0.30 s / `trans_slash_to_fly` 0.34 s（插值重建） | 有（被替换） | Classic 中切到军刀槽、切出军刀槽（`player_controller.gd:3126-3146`） | smootherstep 插值 | 全身 |
| 连段 | **不存在** | — | — | `interrupt_melee` 预留了 `slash_` 前缀，但没有任何 `slash_*` 剪辑 | — |
| 浮游导弹 | **无动作** | — | `fire_funnel`（`:4717`）；`_on_funnel_launch()` 是空钩子，玩家侧用它做镜头抖动 | `funnel_interval`，一次齐射按 `_funnel_plan` 分配 | 不动骨。发射点取 `rig_anchor("funnel_L/R")`，柯西的 `suit_rig` 是固定挂点，不跟骨骼 |
| 盾 | `shield`（原 GLB，没有被替换） | xi_shield 1.867 s | `raise_shield`（`:5617`）；melee_guard 格挡成功时重播（`melee_guard.gd:140/148`） | 采样：0.27 s 抬到 UpperArm.L 35.4°，保持到约 1.6 s，再放下。**`shield_up` 持续 5.0 s**（`SHIELD_DURATION`） | 左臂 |
| 全弹 | `burst` / `burst_cruise` | 原件 1.333 s | `fire_full_salvo` | — | 全身 |

## 2. 触发与互斥（Classic 现状）

**玩法层**（各 `fire_*` 的早退条件）：

| | 步枪 | 火神炮 | 军刀 | 导弹 | 盾 |
|---|---|---|---|---|---|
| `weapons_locked`（雷击、致盲） | 禁 | 禁 | — | 禁 | 禁 |
| `in_transform` | 禁 | 禁 | 禁 | 禁 | 允许 |
| `is_staggered`（硬直） | 禁 | 禁 | 禁 | 禁 | 允许 |
| 举盾中 | **允许** | 允许 | 允许 | 允许 | — |
| 挥刀中 | **允许** | 允许 | 冷却 | 允许 | 允许 |

结论：**举盾时可以开火，挥刀时也可以开火**，玩法层完全不互斥。

**动作层**：FSM 只有一个 `ACTION` 槽，**后发出的请求会打断前一个**（`model_anim_fsm.gd:545`）。所以在 Classic 中，挥刀途中开枪会把 `slash` 动作切成 `shoot`，挥刀途中举盾也会被切断。这是现有的视觉问题。被军刀命中时，`interrupt_melee` 会取消挥刀。

## 3. 对照 Sim 的分层瞄准与巡航形态

Sim 的分层：`weapon_pose.evaluate()` 先 `player.advance(dt)` 播剪辑，然后依次叠加 Chest 扭转（6/s）、Head 看向（20/s，仅右键时）、右臂 IK（14/s，每帧都执行），最后是 MOT-004 的后坐力。

| 武器 | 能否复用 | 冲突与接入注意 |
|---|---|---|
| 步枪 | 已接入 | 不播 `shoot`，由 IK 和后坐力负责，这样是对的 |
| 火神炮 | **直接复用**，没有动作要接 | 枪口在头部骨上，Head 看向层会转动头部，枪口位置随之移动，但方向取瞄准点，所以没问题。按 MOT-004 不加后坐力。巡航形态中建议**允许**开火，因为它不需要手臂（等决定） |
| 浮游导弹 | **直接复用**，没有动作要接 | Space、F 的组合逻辑属于玩法层（程序员负责）。挂点固定，不受巡航形态影响。巡航中建议**允许**发射（等决定）。`_on_funnel_launch` 可以接 Sim 的镜头抖动 |
| 军刀 | 剪辑可复用，**分层必须让出** | ① 右臂 IK 每帧执行，会覆盖 slash 里“右手放低步枪”的姿态，挥刀期间要把 raised 强制为 0，或者跳过 IK；② Chest 扭转会叠加在 slash 自带的 Hips/Chest 大幅扭转上，造成双重扭转，挥刀期间要把躯干扭转目标设为 0（`_chest_dirty` 的撤销逻辑在有动画轨道时不会生效，不能依赖它）；③ Head 看向层：挥刀期间可以看向军刀目标；④ MOT-004 后坐力：开枪会叠加到挥刀的躯干上，建议挥刀期间禁止步枪开火，或者至少不加后坐力；⑤ Classic 的冲刺吸附（`_step_saber` 锁定机头、改写速度）走的是旧飞行模型，Sim 的 `flight_dynamics` 需要另外移植或简化（玩法问题，程序员和架构师决定）；⑥ 巡航中挥刀：按 C4 的同样规则，先退出巡航（`form_off`），再挥刀 |
| 盾 | 剪辑可复用，**有缺口** | 只动左臂，与右臂 IK、Chest 扭转都不冲突（扭转会带着盾一起转，可以接受）。**问题**：剪辑在约 1.6 s 放下手臂，但 `shield_up` 持续 5 s；Sim 用后侧键举盾很可能是“按住”语义，需要一个保持姿态（见 W1）。在 Sim 中开枪不会请求 `shoot`，所以不会打断盾的动作，但挥刀会。巡航中：先退出巡航 |
| 全弹 | 不在 V2-08 范围内 | — |

## 4. 缺口与候选新剪辑（**等批准再做**）

| # | 缺口 | 建议 | 成本 |
|---|---|---|---|
| W0 | MOT-002 的 4 段被 AceMotion 覆盖（§0） | 方案 (a)，由程序员改一行；不需要新剪辑 | 无 |
| W1 | 举盾不能保持 | **新剪辑 3 段**：`shield_up` 0.27 s、`shield_hold`（循环，取原 shield 峰值姿态加 ±0.5° 微动）、`shield_down` 0.27 s。都从 xi_shield 原件截取或延长，用 MOT-002 的同一条管线 | 低 |
| W2 | 军刀没有连段 | 需要先确认连段是不是需求（issue 原文写的是“光束军刀挥砍”，没提连段）。如果要做，建议**程序化**：在 SaberMotion 的刀向关键点表中加入 `slash_2`（反手横斩）、`slash_3`（突刺）变体，不做 GLB；FSM 已经预留了 `slash_` 前缀 | 中（程序员）或低（我提供刀向和关节规格） |
| W3 | 动作层互斥（挥刀被开枪或举盾打断） | Sim 中挥刀期间锁定步枪和盾，挥刀动作播完再放开；或者把步枪改为完全不经过 FSM（Sim 已经是这样）。只剩盾会打断挥刀 | 无（规则） |
| W4 | 导弹发射时机体没有反应 | 影片中没有看清背部舱门动作，标为**待定**。可选：Chest 后仰 0.5°、0.2 s 的程序化反应，复用 MOT-004 的包络 | 低，可不做 |
| W5 | 火神炮开火时头部没有反应 | 不做。火神炮是小口径，头部抖动会干扰第一人称视角 | — |

## 5. 需要架构师决定

1. W0 选 (a)、(b)、(c) 中的哪一种（推荐 a）。
2. W1 盾的 3 段新剪辑：是否批准。
3. W2 是否需要军刀连段。
4. 巡航形态中，火神炮和导弹是否允许不退出巡航直接发射（推荐允许）；军刀和盾是否和步枪一样先退出巡航。
5. Sim 中挥刀期间是否锁定步枪和盾。
