> 存档，2026-12-24 从根目录 `AGENTS.md` 原样复制，不再生效。现行规则见[协作规范](../../AGENTS.md)。

# 双 Agent 协作

## 古斯塔夫升级任务当前分工（2026-12-08 用户新授权）

- 用户新增授权 Codex「建模师」（`01a254f5-b4c1-7972-82e3-bc1a9d590fe5`）负责 GUS-ART-001 古斯塔夫模型/材质优化。只新增 `assets/models/gustav_upgrade/` 和 `work/gustav/art/`，原资产只读，不改游戏代码、不运行 Godot；架构师审核后由游戏程序员接入。与程序员启动器任务隔离并行。

- 本任务由 Codex「游戏架构师」（`01a23850-1f9b-73b2-b3e5-b9a880f94404`）负责规划、派发与审核；Codex「游戏程序员」（`01a25498-141a-7471-a297-750001efa9db`）负责实现、调试和交付。本任务优先于下方历史会话分工，不恢复旧子 agent。
- 任务基准：`docs/design/gustav_combat_upgrade_2026-12-08.md`；阶段与审核记录：`docs/issue/gustav_upgrade_execution.md`。程序员仅写实现和阶段交付证据；架构师维护任务状态与验收结论。
- 通过官方线程消息派发，交付证据保存到共享工作区；架构师可读取程序员会话和文件审核，不以消息发出代替接单或通过。保留各自会话和上下文，不重复 resume。
- 保留其他任务的未提交改动；使用 Godot 前核实 `work/godot.lock` 所有者，不擅自删除别人的锁。无需改动柯西既有设计，不提交或推送。

## 当前分工（2026-12-04 用户确认，优先于下方一切历史分工）

- 2026-12-06 用户规定：所有 agent 与用户沟通一律使用中文（交付说明、提问、总结）；代码、路径、标识符可保留原文。
- 2026-12-08 用户规定中间产物命名（截图、渲染、对比图、备份、临时脚本、日志等；已有文件不改名，从现在起执行）：
  - 文件名要能直接看出用途，格式为 `<任务ID>_<内容>_<视角或变体>_<状态>.<扩展名>`，例如 `r7p_cruise_tailwing_top_before.png`、`r7p_backup_xi_movie_rigged_before_fix.glb`、`r7p_render_cruise_q34.py`。
  - 禁止无意义缩写或单字母前缀（如 `_c_top`、`_t_fix`、`_tt_fix`），也不要用下划线开头表示“临时”。
  - 每个任务的产物放进 `work/<领域>/<任务ID>/` 子目录，不直接堆在 `work/<领域>/` 根下。
  - 用完即弃的临时文件放到该任务目录的 `tmp/` 下，交付后自行清理（只清理自己生成的）。

- Codex 会话（设计师、原工程师、牧羊人、伐木工）已全部退出，不再 queue 或等待其回执。
- 架构师（Claude Code 会话“架构师”）全程负责：需求、计划、任务派发、代码审核、验收与 `docs/TODO.md`。
- 程序员（Claude Code 会话“程序员”）是唯一实现者：写代码、运行 Godot 与测试、交付证据。通过 Claude 跨会话消息与架构师通信。
- 美术师（Claude Code 会话“美术师”）负责美术元素设计与制作（模型、贴图、材质、UI 视觉、特效），向架构师交付资产与规格；拥有 `assets/ui/simulation/`、`assets/vfx/xi_beam/`、`docs/references/cockpit/`；不运行 Godot，接入由程序员执行。
- 动作设计（Claude Code 会话“动作设计”）负责机体动作（骨骼、关键帧、IK 方案），以 GLB 交付；拥有 `assets/animation/xi/`、`docs/references/motion/`；不运行 Godot，接入由程序员执行。
- 2026-12-05 用户授权美术师直接写代码，与程序员并行：
  - 美术师（视觉层）：`scripts/ui/{xi_console_v2,cockpit_3d,xi_touch_console,cockpit_panorama,cockpit_readouts,third_person_hud,notify_stack,xi_attitude_tapes,hud}.gd`、`scripts/simulation/weapon_hud.gd`、`scripts/world/{fx,missile_ribbon}.gd`、`assets/vfx/**/*.gdshader`，可新增 `tests/test_ui_*.gd`。
  - 程序员（逻辑层）：其余 `scripts/**`、`tests/**`。视觉层只读逻辑层公开属性/getter；需要新数据时向程序员要。
  - `.tscn` 共用，改前通知对方。运行 Godot 前创建 `work/godot.lock`（写明谁+时间），结束删除；存在则等待。均不提交 git。
- 2026-12-05 用户要求各 agent 直接沟通以加速：数据接口、交接、godot.lock 排队、.tscn 通知、资产退回、截图请求等由相关 agent 用跨会话消息直接对接（收件人名：程序员/美术师/动作设计/架构师）；交付、范围或需求变化、分歧、跨归属改动须抄送架构师；设计取舍、需求解释、分工冲突由架构师拍板，等待期间不停工。
- 2026-12-05 用户决定改为串行（节省 token，取代上条“直接沟通/并行”）：同一时间只有架构师任命的一个 agent 工作，完成一个阶段交付给架构师后暂停；未被任命的 agent 不发消息、不做工作。agent 之间不直接沟通，需求经架构师在切换时转达。文件归属不变。
- 2026-12-08 用户放宽：额度充足时，在互不影响（文件归属不重叠、Godot 用 work/godot.lock 排队）的前提下，架构师可让多个 agent 并行；数据接口可由相关 agent 直接沟通并抄送架构师。
- 阶段顺序按 `docs/design/implementation_plan_2026-12-04.md` §5；原表中“执行者”一列全部由程序员承担。下方历史条目仅作背景。

## 历史施工安排（2026-12-04，已被上节取代）

- Simulation Control 按 `oocs/issue/simulation_control_v01_v02.md` 顺序实现：牧羊人负责 V0.1 模式路由、新驾驶与 Flight Lab；伐木工接续负责武器状态机、火控、动画/枪口整合和 Weapon Lab；设计师调度、审核与整合，最后联合 Interaction Lab。
- 每阶段仅一个实现者写入共享代码并使用 Godot，另一位只读准备；交接明确后再换人。保留当前独立开发分支及未提交成果，不为顺序施工额外复制整个工程。
- 只运行阶段相关的关键自动化测试和必要真实运行检查；有新失败或接口变化才补相应回归，避免反复全库测试。
- 每阶段给用户可运行入口、键位、手测步骤、预期结果和已知问题，随后继续下一阶段，不要求用户先完成手测或再次批准。

## 角色与通信

- 设计师：`01a23850-1f9b-73b2-b3e5-b9a880f94404`。负责需求、架构、任务分解、代码审核和验收。
- 原工程师：`01a2386c-1f9c-76c0-ae27-e542982ffc07`。用户已要求停止开发并移交现有改动。
- 当前开发者：用户指定的“伐木工”子 agent `/root/lumberjack`，模型 `gpt-6.1-sol`，推理强度 `high`。负责实现、调试、测试和交付，设计师负责审核。
- 用户另授权“牧羊人”子 agent `/root/shepherd`，模型 `gpt-6.1-sol`，推理强度 `medium`，并行负责单柯西＋单环境独立测试入口。初始归属为新增 `tools/xi_test*`、`scenes/xi_test*`、`scripts/testbed/` 及专用测试；驾驶舱 UI、cockpit_lab 与 test_runner 仍归伐木工。共享核心代码修改先协调；两个开发者通过 collaboration 协商并串行运行 Godot。
- 当前通过内置 collaboration 消息与伐木工协作；下面的官方 queue 方式用于原独立会话的交接。接管前确认原工程师已停止写入。
- 通知使用官方 `codex queue --thread <UUID> --message '<消息>'`。正在打开的会话由原持有者消费队列，不重复 resume。
- `already has an active writer` / `currently has an active writer` 表示另一客户端持有会话；不要杀进程、删锁、改 Codex 数据库或反复 resume。
- 空闲但已打开的会话可以接收队列。关闭的会话需先在普通权限终端启动 `codex app-server daemon start`，再使用 `codex queue ... --resume`；无 daemon 时只能入队，不能声称已唤醒。`--resume` 警告不一定导致非零退出码。
- 查看/切换会话使用 `codex agents`；恢复时使用准确 UUID。两个角色的模型可分别在各自会话中设置；queue 不覆盖接收者模型。

## 最小工作闭环

1. 设计师给出任务 ID、范围、文件归属和验收标准，更新 `docs/TODO.md` 后 queue 通知工程师。
2. 工程师 queue 回执；先核对任务当前状态、已有代码及未提交改动，再执行。相同任务 ID 的重复通知只补回执，不重复创建实现。
3. 工程师交付文件列表、真实测试结果、截图/日志路径和限制，queue 通知设计师审核。
4. 设计师检查代码和证据；未通过则使用原任务 ID 加修订编号退回，说明具体问题。通过后更新 TODO 验收状态。
5. 中断恢复先读取本文件、TODO 和原会话最新交付；对照磁盘实际状态继续，不以“消息入队”代替“收到/完成”。

## 当前任务与边界

- 用户已授权开始驾驶舱实现。以 `docs/高保真机甲驾驶与物理损伤模拟器.md` 的驾驶舱要求为准；`docs/cinema_cockpit_design.md` 提供参考证据与现状分析。
- 本轮不实现全机物理损伤系统。先复用现有飞行、外景、输入、动画、仪表数据与资产。
- 工程师拥有游戏代码、相关测试和验证工具的修改权；设计师维护设计、TODO、验收文档。需要交叉修改时先通知。
- Godot 导入、运行、自动测试由工程师串行执行；设计师需要复测时先协商，避免共享 `.godot` 缓存冲突。
- 不覆盖用户需求文档及既有未提交改动，不自行提交或推送。
- 影片画面是最终视觉依据。几何估计、暂定材质和没有核实的部位必须标注，不把功能原型宣称为高保真还原。
- 不伪造损伤、电力或传感器状态；尚无底层模型的读数标明不可用。
- Blender 已由用户通过 Steam 安装在 D 盘且已安装 MCP；使用前检查连接，不重复安装。
