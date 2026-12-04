# v1 测试版说明（2026-12-05）

入口（工程根目录）：`xi_test_flight.cmd`（Simulation 单机），`xi_test_combat.cmd`（+2 台会攻击的古斯塔夫，柯西无敌）。`xi_test.cmd` 为 Classic 对照。

Simulation 键位：
| 操作 | 键 |
|---|---|
| 挡位 R / H / 1 / 2 / 3（持久目标速度，默认 H） | 滚轮 或 `[` `]` |
| 临时前后 / 横移 | W/S · A/D |
| 世界竖直升 / 降 | E / Q |
| 滚转 | 按住 Space + A/D |
| 机头 | 鼠标（累积目标姿态，松手后转完）；方向键为角速度 |
| 增推 / 制动 | Shift · X，或 Ctrl 长按；Ctrl 点按 = 回 H 挡 |
| 混合瞄准 / 强制独立 / 切模式 | 按住右键 · 右键+鼠标侧键 · F5（Hybrid/Independent/Full Follow） |
| 射击 / 换弹 / 火控 AUTO↔FORWARD | 左键 · R · C |
| 自由环视 / 释放鼠标飞控 | 中键 · F4 |
| 视角 / 重置 / 截图 / 双屏 / 退出 / 暂停 | F1 · F7 · F8 · F9 · F10 · Esc |
| 重刷敌机（仅 combat） | F |
| 报警静音（整条 ALARM 总线） | 中控触屏（F9）静音键；测试台默认静音，左上角显示 ALARM MUTED |

已知问题：
- 主屏 UI 仍是旧 HUD 的过渡版：DESIRED/BARREL 标签可能重叠、右上 CONTACTS 截断、Sim 下武器栏残留无键文案；v2 整体重做。
- 竖直升降无专用动作（过渡用整机俯仰），前压为程序化俯仰，等动作剪辑。
- 测试台用隔离设置，静音开关每次启动重置为“静音”；持久化在正式设置中生效。
- 速度数值、ADS 机位/FOV、敌机难度均为暂定手感值。

---

# XI 独立夜海测试入口

双击 `xi_test.cmd`，直接进入一台柯西与现有太平洋夜海。入口场景为 `res://scenes/xi_testbed.tscn`；不实例化完整 Main、主菜单、剧情或对手机体。复用生产版飞行、模型、动画、武器、镜头和 HUD，依赖本工程与现有 Godot 导入资源，尚未导出独立 EXE。

默认 Godot：`C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe`。可用环境变量 `GODOT_EXE` 指定其他安装位置。为避免缓存冲突，不要在另一个 Godot 测试或导入运行时启动本入口。

- F1：驾驶舱 / 第三人称；F9：复用驾驶舱双屏开关。
- F7：快速重置玩家、弹药、姿态与弹丸，保留海面及驾驶舱窗口。
- F8：截图，保存在工程 `work/xi_testbed/`。
- F10：彻底关闭测试（任何时候都有效，含暂停中；也可 Alt+F4）。
- Esc：暂停 / 恢复。阵亡后用 F7 重置。
- W/S：俯仰；A/D：滚转；Q/E：偏航；Shift：加速；Ctrl：悬停。
- 左键：光束步枪；右键：军刀；R：换弹；Z：变形；鼠标滚轮或 `[` / `]`：油门。
- M：驾驶舱仪表切页；按住鼠标中键：独立转头。

枪口检查步骤：每轮先 F7；依次检查悬停时开枪、前进中开枪、Q/E 转向开枪、连续举枪开火，并在 F1 两种视角重复。用 F8 记录画面；需要逐帧定位时另行录屏。悬停与飞行使用原控制器，不强行冻结骨架或替换射击实现。

自动验证（仅在协调好的 Godot 空闲时段执行）：

```powershell
& 'C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64_console.exe' --path 'D:\Life_Program\Hathaway' res://scenes/xi_testbed.tscn -- --smoke
```

此入口用于功能迭代，驾驶舱几何仍为暂定版本；没有新增部件损伤或电力模拟，也没有虚构读数。无对手时导弹锁定与近战命中不能在本入口验收。真实触屏与双屏布局沿用驾驶舱实现，需硬件验证。

## Simulation Flight Lab V0.1

双击 `xi_test_flight.cmd` 直接进入新驾驶模式；原 `xi_test.cmd` 默认 Classic。游戏内 **F6** 切换两种模式并重置机体，**F7** 重置当前模式。切换使用不同玩家实例，Classic 保持原控制器路径。

Simulation 默认键位：

| 操作 | 键位 |
|---|---|
| 前/后推进 | W / S |
| 左/右推进 | A / D |
| 上/下推进 | Space / Ctrl |
| 俯仰、偏航 | 鼠标移动；方向键可替代 |
| 左/右滚转 | Q / E |
| 推进档位 0–4 | 滚轮或 `[` / `]`，默认 1 档 |
| 增推 / 主动制动 | Shift / X |
| 释放/捕获鼠标飞控 | F4 |
| 独立转头 | 驾驶舱内按住鼠标中键 |
| 一三人称、暂停、双屏 | F1 / Esc / F9 |

手测顺序：按 W 两秒后松手，观察保持漂移；按 X 制动。分别尝试 A/D、Space/Ctrl；移动鼠标和按 Q/E 检查机体姿态。按住中键转头，应只改变观察方向；F4 释放鼠标。再按 F6 对照 Classic。暂停、窗口失焦和切换模式会清理输入，恢复后需重新按下推进键。

**V0.1 Simulation 未开放武器、FPS 瞄准、IK 或变形。**右键预留给下一阶段 FPS 瞄准，不沿用 Classic 军刀。旧 HUD 的武器提示尚未调整，请以上方模式说明为准；顶部显示新动力学真实 m/s 与 rad/s，旧仪表仍使用原工程显示缩放。

参数集中在 `scripts/simulation/flight_config.gd`，均为可调游戏初值：

| 参数 | 默认值与用途 |
|---|---|
| 各档六向加速度 | 0、12、24、42、65 m/s²；只有按方向推进才施力 |
| Shift 增推 | 推进加速度 ×1.75 |
| X 制动 | 80 m/s² 反向推力，接近停止时限幅，避免反向振荡 |
| 被动线阻尼 | 0 /s，松手保留惯性；无自动巡航/速度上限 |
| 角加速度上限 | 3 rad/s² |
| 指令最大角速率 | 1.4 rad/s |
| 角速率响应 | 4 /s，松手主动稳定角速率，不回正身体姿态 |
| 鼠标灵敏度 | 0.004 rad/像素，指令经角速率和角加速度约束 |
| 最大积分子步 | 1/120 秒，低帧率仍积分完整时间 |

此版本采用净重力补偿假设与各向同强度推进；不声称真实质量、推进器布局或气动模型。海面仍是复用的视觉环境，本阶段未新增撞海损伤或水下模型。实体碰撞只去掉指向接触面的速度分量，未实现弹性/结构损伤。

物理状态仅 `FlightDynamics` 积分；玩家桥只提交一次运动并回收接触结果。`fm` 单向镜像供旧 HUD/相机读取，旧辅助驾驶、救援、冲刺和射击路径均不在 Simulation 物理帧内调用。

动力学关键测试：

```powershell
& 'C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64_console.exe' --path 'D:\Life_Program\Hathaway' --headless --script res://tests/test_simulation_flight.gd
```

Flight Lab smoke 在场景后传 `-- --simulation --smoke`，日志/截图存于 `work/xi_testbed/flight_*`。该测试注入输入事件验证运行链，不能替代用户手测触感或真实触屏。

## S0 焦点 PoC（双屏）

`xi_test_flight.cmd` 进场后按 F9 开触控副窗。日志看 `S0_FOCUS touch IN/OUT`。
- 默认：点副屏→副窗抢 OS 焦点→主窗键盘失效、`controls_enabled=false`，驾驶输入被清空（挡位巡航保持）。
- 对照：`xi_test_flight.cmd --touch-nofocus`，副窗 `unfocusable`，点副屏不应出现 `S0_FOCUS touch IN`，主窗应继续收 W/Shift/RMB。
步骤：按 `]` 到 2 挡，按住 W 与 Shift，鼠标点副屏按钮，观察日志与机体是否继续受控；再测 RMB 按住时点副屏、Alt+Tab。真实手指与鼠标分开记录；未经现场实测不得标通过。

## S1b 驾驶物理（当前语义，覆盖上文旧参数表）

- 挡位 0–4 = 持久前向目标速度：机体最大速度（SuitProfile.player_top_speed()）× [0, 0.03, 0.07, 0.14, 0.22]；0 挡 = 停住。WASD/空格/Ctrl 为目标上的临时偏移（最大速度×0.02）。
- 速度逼近目标受**同一份总推力预算**（各挡 30/24/36/48/56 m/s²，Shift ×1.75 只放大推力，不抬目标）和 **jerk 150 m/s³** 限制。
- Cruise Heading：推力参考方向，默认跟随机体姿态；`command.heading_follows_body=false` 时冻结（为 S2 瞄准转身准备）。
- 最大加速度 98 m/s² ≈ 10 G，低于 HUD over-G 阈值 12 G（有测试守着）。
参数在 `scripts/simulation/flight_config.gd`，均为暂定手感值。

滚转：按住 Space + A/D（CTRL-R1，原 J+A/D）。第三人称速度读数下方显示挡位 R H 1 2 3 与目标/实际前向速度（显示单位）。
