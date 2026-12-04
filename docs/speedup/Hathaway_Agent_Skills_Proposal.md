# 闪光的哈萨维｜游戏开发 Agent Skills 建设方案

版本：v0.1 · 2026-12-04  
适用项目：[mrxizao/gundam-hathaway](https://github.com/mrxizao/gundam-hathaway)  
目标执行器：Codex（兼顾其他支持 Agent Skills 的编程 Agent）

## 1. 建设目标

以剧场版驾驶体验为目标，建立能够理解项目设计、修改 Godot 游戏、运行测试、观察截图并迭代修复的开发体系。公开原版仓库标明 Godot 4.7.1；实际开发分支、Godot 可执行文件及 Blender 版本仍需在本机核实，不因此升级引擎或迁移语言。

三层分工：通用 Skills 提供引擎与美术知识；项目 Skills 保存可重复的工作流程及设计约束；MCP 和测试脚本提供执行与观测能力。Skills 不是运行时游戏插件，MCP 也不等于游戏 AI。

当前优先完成单机驾驶、射击交互、动画及 HUD；然后迭代美术、局部损伤、虚拟 NPC 与 Qwen 游戏导演。驾驶舱主屏和单个 1080p 触控中控屏需单独验证 Windows 输入焦点。

## 2. 推荐第三方 Skills

| 优先级 | 仓库（点击进入） | 适用工作 | 采用策略 |
|---|---|---|---|
| P0 | [EL4CTEO/godot-skills](https://github.com/EL4CTEO/godot-skills) | 引擎开发、脚本、场景、物理、渲染、调试 | 主力；先选核心技能 |
| P0 | [EL4CTEO/blender-skills](https://github.com/EL4CTEO/blender-skills) | 机体硬表面、骨骼、材质、动画、导出 | 美术任务使用 |
| P1 | [jammyfu/open-game-skills](https://github.com/jammyfu/open-game-skills) | 操作手感、镜头、游戏战斗反馈、可运行示例 | 补充游戏体验 |
| P1 | [edemaistre/godot-expert-skills](https://github.com/edemaistre/godot-expert-skills) | 高级 Godot 工作流 | 按渲染/动画/UI 等具体需求选择；核查平台兼容 |
| P2 | [gamedev-skills/awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) | 跨引擎及跨学科知识 | 备用；避免与主力技能同名或重叠 |
| P2 | [hbilal9/godot-ai-skills](https://github.com/hbilal9/godot-ai-skills) | UI、QA、可选生成式美术资产 | 有明确资产任务时引入；检查 API 成本和许可 |

### 2.1 Godot 推荐技能

以下名称来自 EL4CTEO/godot-skills 公共 README，按本项目任务重新分组。

| 工作 | 推荐 Skill | 优先级 |
|---|---|---|
| API、GDScript、结构 | `godot-core`, `godot-gdscript`, `godot-architecture` | P0 |
| 鼠标/触控、机体运动 | `godot-input`, `godot-physics`, `godot-3d-gameplay` | P0 |
| 枪口/机体动画、手感 | `godot-animation`, `godot-game-feel` | P0 |
| 电影质感、光束表现 | `godot-3d-rendering`, `godot-shaders-vfx` | P0 |
| 全周天 HUD、触控 | `godot-ui` | P0 |
| 验证与性能 | `godot-testing-debug`, `godot-performance` | P0 |
| 虚拟 NPC、服务通信 | `godot-navigation-ai`, `godot-networking` | P1 |
| 3D 音效、报警 | `godot-audio` | P1 |
| 打包、扩展 | `godot-export-ci`, `godot-editor-tooling` | P2 |
| 未来 VR | `godot-xr` | P2 |

`godot-navigation-ai` 只是引擎通用参考，不是三维空战游戏的完整实现；`godot-physics` 不等于现成局部损伤系统。

### 2.2 Blender 推荐技能

| 工作 | 推荐 Skill |
|---|---|
| 基础工作流 | `blender-core`, `blender-scene-setup` |
| 机甲拓扑与部件拆分 | `blender-hardsurface-modeling`, `blender-retopology-uv` |
| 表面质感 | `blender-pbr-materials`, `blender-texturing`, `blender-texture-baking` |
| 动作 | `blender-character-rigging`, `blender-animation` |
| 动画电影风格 | `blender-stylized-npr`, `blender-lighting-lookdev` |
| 游戏导入与优化 | `blender-game-optimization`, `blender-export-pipelines`, `blender-asset-qa` |

上游 Godot 技能库声明基于 4.7.2 并要求 4.7+、Python 3.9+；Blender 技能库当前声明需要 Blender 5.2 LTS 或更新版本。不要仅为使用 Skills 就升级稳定工程，先核实兼容性；不兼容时只采用经验证的说明或另选版本。

## 3. 安装与治理

先审查第三方仓库的 LICENSE、SKILL.md、安装器、依赖和脚本；固定经审查的 commit/tag。建议从项目级安装少量技能开始。下列为上游 README 公布的 Codex 插件方式，不代表本机已经验证通过：

```bash
codex plugin marketplace add EL4CTEO/godot-skills
codex plugin add godot-agent-skills@godot-agent-skills
codex plugin marketplace add EL4CTEO/blender-skills
codex plugin add blender-agent-skills@blender-agent-skills
```

如果只需部分技能，可让 Codex 的 `$skill-installer` 从审查后的仓库选择目录，或把对应完整 Skill 文件夹（包含引用与脚本依赖）放到 `.agents/skills/`。使用前先看安装器帮助，不自动执行未经审查的脚本。不要同时使用插件和手动复制同一个 Skill；同名 Skill 不会自动合并。

安装后检查：Codex 中可发现技能；分别进行引擎 API 查询、无修改脚本检查、Blender 小样导出测试；不因测试安装而改动正式资源；记录版本、安装范围、来源、测试结果与卸载方法。模型密钥不得写入仓库或技能文件。

## 4. Godot MCP 与验证闭环

推荐：[OREBRON/godot-mcp](https://github.com/OREBRON/godot-mcp)。公开 README 描述支持 Godot 4、Windows/Linux/macOS，可检查脚本、启动游戏、读取日志、模拟输入、逐帧运行、截图和编辑场景。它使用独立二进制与游戏/编辑器桥接，具体能力依版本与配置而定。

不要把 MCP 与 Skill 混为一谈。先下载并审查固定版本，依据上游说明配置 Codex MCP；限制在本地项目，检查桥接权限，不公开端口，不默认授权任意脚本执行。首次使用只验证启动、截图和日志，随后开放场景编辑。没有 MCP 时保留 headless 检查、图形模式测试和人工截图的替代路径。

```mermaid
flowchart TD
 A[设计文档与任务] --> B[项目 Skill + 通用 Skill]
 B --> C[最小代码与资产改动]
 C --> D[Godot 脚本检查与游戏运行]
 D --> E[模拟输入、日志、截图和性能]
 E --> F{验收通过?}
 F -- 否 --> C
 F -- 是 --> G[记录证据与更新规范]
```

## 5. 项目专属 Skills 如何形成

不要将所有开发文档复制成一份巨型 Skill。AGENTS.md 保存全局硬约束；docs 保存详细设计与原作参考；SKILL.md 保存任务触发条件和可执行步骤；测试用例保存验收。项目 Skill 可以引用实际文档路径，但不能引用不存在的文件。

形成步骤：

1. 盘点现有需求、游戏源码、设计文档与参考图；注明来源。优先查阅 `simulation_control_combat_prompt.md`（如已存在于当前工作区）以及驾驶舱、美术和战斗 AI 方案。
2. 将每项要求标成「已确认」「建议」「待验证」，把稳定规则提炼为简短流程，不把提议的数值写成强制参数。
3. 按任务职责划分七个 Skill；描述中明确触发与边界。通过 `references/` 引用长文档，需要时才读取；可复现工具放入 `scripts/`。
4. 用 `$skill-creator` 或手动创建技能；在一个真实任务上检验触发是否正确，并比较启用技能前后的测试结果。
5. 回归测试通过后纳入版本控制；每次设计变化更新权威文档、Skill 和测试，不重复维护多份参数。

建议目录（示意，不要求重构现有项目）：

```text
gundam-hathaway/
  AGENTS.md
  .agents/skills/
    hathaway-director/SKILL.md
    hathaway-flight/SKILL.md
    hathaway-combat/SKILL.md
    hathaway-cockpit/SKILL.md
    hathaway-art/SKILL.md
    hathaway-ai/SKILL.md
    hathaway-playtest/SKILL.md
  docs/                  # 复用真实设计文档
  tests/                 # 复用现有测试体系
  project.godot
```

### 5.1 七个 Skill 的分工

| Skill | 输入 | 输出 / 责任 |
|---|---|---|
| director | 需求、源码、设计文档 | 架构、接口、任务拆分、评审 |
| flight | 输入映射、机体和镜头状态 | 飞行与瞄准切换、体验验证 |
| combat | 游戏武器、动画、碰撞区域 | 抬枪/发射表现、辅助平衡、抽象部件损伤 |
| cockpit | UI 参考、游戏事件和显示状态 | 全周天 HUD、触控、提示与降级 |
| art | 模型、材质、动画、参考图 | 可导入资产、Shader、截图与性能比较 |
| ai | 游戏 NPC、关卡状态、模型服务 | NPC 状态机、异步虚拟游戏导演、降级 |
| playtest | 改动、测试场景、运行环境 | 测试结果、截图、日志、性能证据 |

### 5.2 已确认的项目方向与待验证事项

| 已确认的设计方向 | 待验证或待定 |
|---|---|
| 默认鼠标调整飞行朝向；右键按住瞄准；直接左键有抬枪延迟 | 瞄准时机体跟随策略、灵敏度、延迟数值 |
| 自动辅助不应使手动失去优势 | 游戏平衡参数及试玩验证方式 |
| 主屏全周天驾驶舱 + 单个 1080p 触控中控屏 | 双窗口输入焦点、画面缩放、实际触控行为 |
| 剧场版视觉语言、改善光束和机体动作 | 原资产拓扑、骨骼、渲染效果和预算 |
| 机体部位差异化游戏受损反馈 | 可用网格、区域划分粒度与性能 |
| Qwen 作为游戏内敌方导演的方向 | 模型部署、延迟、结构化接口、资源上限 |

## 6. 多 Agent 协作与迭代计划

| 角色 | 加载 Skill | 当前任务 |
|---|---|---|
| 架构/主 Agent | director | 审查代码，冻结接口，协调开发 |
| 操控工程师 | flight + Godot input/physics | 驾驶与瞄准最小切片 |
| 战斗工程师 | combat + Godot animation/game-feel | 游戏射击表现和部件状态 |
| UI 工程师 | cockpit + Godot UI | HUD 与副屏最小可用版 |
| 美术工程师 | art + Blender/Godot VFX | 光束、机体发光与动作 |
| 游戏 AI 工程师 | ai | 规则 NPC 与异步游戏导演 |
| 测试/Reviewer | playtest | 独立复现、截图、回归报告 |

实施顺序：阶段 A（工具与基线）→ B（驾驶/射击单机切片）→ C（HUD、触控与美术）→ D（部件表现、规则 NPC 与 Qwen）→ E（综合回归）。角色是任务分工而非必须同时启动七个 Agent。先保持单一主分支和清晰文件所有权；需要时再采用独立 worktree。目标帧率可先以 60 FPS（每帧约 16.7 ms）作为建议测试基线，而非承诺；记录目标硬件和真实帧时间，模型调用必须异步。

## 7. 可直接发送给 Codex 的执行 Prompt

> 你负责为当前 Hathaway Godot 项目建立 Agent Skills 开发基础设施。先读取本方案、项目 AGENTS.md、project.godot、真实源码和已有设计文档，检查 Git 状态，禁止覆盖用户未提交的改动。核实实际 Godot、Blender 和 Codex 版本。
>
> 第一阶段只搭建开发基础设施，不大规模修改游戏玩法：审查并选择本方案 P0 通用 Skills，记录来源、固定版本、依赖、许可与安装范围；优先项目级安装，避免同名冲突。需要网络、额外依赖、执行安装脚本或修改用户级配置时，遵循当前权限并明确说明。
>
> 使用 `$skill-creator`（如果可用）或标准 Skill 目录格式，在 `.agents/skills/` 创建/更新七个 `hathaway-*` Skills。参考随文附录或提供的 ZIP 初版，但必须依据真实代码和文档修正触发条件、文件引用、接口及测试方式。不要把未确认设计写成最终规范，不要捏造文件路径。尽量保持 Skill 简洁，长设计资料由 references 或 docs 按需读取。
>
> 对 Godot MCP 先审查上游、固定版本，在可用权限下配置并验证脚本检查、游戏启动、截图与日志。若暂不可用，建立等价的最小测试替代方案，继续完成其余任务。
>
> 运行至少一次只读代码分析和最小游戏测试；分别验证 Skills 是否可被发现、是否能在对应任务触发。输出：实际目录树、安装及版本清单、七个技能职责与引用文档、测试命令和真实结果、已确认与待验证清单、风险与下一步建议。未经授权不提交、不推送、不启动付费服务。完成后停止，不擅自开始完整玩法重构。

## 8. 来源与验证范围

- 原版项目：[gundam-hathaway](https://github.com/mrxizao/gundam-hathaway)。
- 通用 Skills 和 MCP：见第 2、4 节的上游仓库链接。
- Codex 官方：[Build skills](https://developers.openai.com/codex/skills)，包含 `SKILL.md`、`.agents/skills/`、`$skill-creator` 与 `$skill-installer` 的说明。
- 2026-12-04 核对了公开仓库说明与官方目录规范。上游的自测声明不是本地验证结果；没有执行第三方脚本，没有测试本机引擎、MCP 或用户开发分支。
- 本方案采用 Markdown 便于 Agent 读取；七个项目 Skill 为初版建议，不是已实现游戏功能。设计依据来自此前讨论，未逐份核查用户本地设计文件。实际路径、接口、参数与平台兼容性需由 Codex 补全。所有游戏战斗与 AI 内容限定于虚构游戏环境。

## 附录 A：七个项目 Skill 初版

以下内容与配套 ZIP 中的 `SKILL.md` 一致，可直接作为项目级技能的起点。ZIP 只有 Markdown 指令，不含安装脚本或可执行文件。解压到项目根目录前先检查是否已有同名目录，不覆盖已有工作。

### hathaway-director

```markdown
---
name: hathaway-director
description: "Coordinate Hathaway Godot game development, resolve cross-module interfaces, scope tasks and review changes. Use for architecture, planning and integration; not for isolated asset or shader edits."
---

# hathaway-director

1. 先读取 AGENTS.md、project.godot、现有场景与相关设计文档；区分已确认需求、建议、待验证假设。不得自行切换引擎、语言或重写架构。
2. 明确本次任务的模块边界、依赖、验收标准、最小可运行切片；若发现规范冲突，列出冲突并采用可逆方案。
3. 按工作分配给 flight、combat、cockpit、art、ai、playtest；仅在实际支持多 Agent 的环境中委派，否则按模块顺序执行。避免多个 Agent 同时编辑同一场景或资源。
4. 接口先行：记录输入、输出、状态所有权、事件与更新时序；真实路径和类型以仓库为准。接口变更同步更新测试与文档。
5. 汇总改动、验证证据、未验证项目和后续建议。未经授权不提交、不推送、不安装第三方依赖。

验收：任务边界清晰，至少有一个可运行验收场景；设计决策可追溯；无未说明的接口变更。
```

### hathaway-flight

```markdown
---
name: hathaway-flight
description: "Implement and evaluate fictional mobile-suit flight, mouse look, camera and input mode transitions in the Hathaway game. Use for flight feel, aiming-mode handoff and control tuning; not for real aircraft control."
---

# hathaway-flight

1. 读取现有输入映射、机体运动控制、镜头与动画状态。先记录原有驾驶行为与可复现测试。
2. 保留默认鼠标控制飞行朝向；右键按住进入瞄准模式，鼠标用于游戏内准星及枪口表现。右键松开平滑回归驾驶模式；避免镜头突跳、机体角度瞬移和输入残留。
3. 瞄准时机体保持朝向、跟随朝向或有限角度混合跟随属于待验证方案；通过可配置策略与对照试玩验证，不先写死参数。机体、视线、武器朝向分离为独立游戏状态，只有明确的控制器拥有各自状态写权限。
4. 保持固定物理更新与渲染解耦；速度、阻尼、转向响应、输入灵敏度通过项目已有配置或资源暴露。避免直接把每帧鼠标位移当作世界角度。
5. 与 combat 共享瞄准模式和动画事件，与 cockpit 共享显示状态，不让 HUD 反向修改物理状态。

验收：持续驾驶、进入/退出瞄准、快速切换、低帧率与失焦恢复均可测试；记录输入到可见响应的延迟及试玩结果。
```

### hathaway-combat

```markdown
---
name: hathaway-combat
description: "Implement fictional in-game weapon feel, animation-driven firing, aim assistance balance and abstract component damage. Use for Godot game combat and visual feedback only; not real-world weapons or targeting."
---

# hathaway-combat

1. 审查现有武器、动画、命中事件、游戏生命值和资源配置，优先复用原有机制。
2. 按用户确认的交互：右键进入持枪瞄准，准星与枪口动画联动；未瞄准直接左键时先播放抬枪表现，只有游戏内 Ready 状态才允许发射事件。允许配置取消、冷却和异常复位；防止一次输入重复发射。
3. 自动火控仅作为虚构游戏的辅助瞄准体验，以可配置的有限辅助强度、可见反馈和可重复试玩来平衡手动操作优势；不要把辅助做成必中。参数属于待试玩验证，不宣称真实系统精度。
4. 局部损伤使用游戏碰撞区域、部件 ID、抽象耐久和功能状态映射；视觉破损与功能退化通过事件同步。近战先保证游戏动画、碰撞区域、受击反馈一致，再逐步增加表现复杂度。
5. 输出事件供 HUD、声音和动画订阅；不得让 VFX 反向决定命中结果。优先使用游戏引擎自带测试场景与虚拟对象。

验收：直接左键与预瞄准发射的动画时序可对比；同一攻击事件不重复结算；部件损伤反馈可复现；手动与辅助模式有独立试玩记录。
```

### hathaway-cockpit

```markdown
---
name: hathaway-cockpit
description: "Design and implement the cinematic panoramic cockpit, HUD and secondary touchscreen UI for Hathaway. Use for cockpit displays, alert presentation, window layout and touch interaction."
---

# hathaway-cockpit

1. 读取剧场版参考图及现有 UI；以用户确认的风格为准，复刻视觉语言而不要求复制受版权保护的素材。记录参考来源、缺失资源与自主绘制内容。
2. 主屏承载第一人称全周天视野和 HUD；副屏为单个 1080p 触控中控屏，不复刻原作左右辅助实体屏。主屏驾驶与副屏触控的 Windows 焦点行为必须实测，不能保证天然互不干扰。
3. 游戏内新出现机体、已识别机体、威胁与导弹提示由统一事件模型驱动。支持可配置的提示优先级、去抖、冷却、状态过期和选择性放大；保持可读性，不遮挡驾驶主体视野。
4. UI 消费只读的游戏状态快照；中控触控只发送明确的 UI 命令，不能直接写机体状态。失焦时恢复输入状态，避免卡键；断开副屏时允许单屏降级。
5. 输出主屏/副屏截图、布局说明与可复现的事件模拟场景；分辨率、缩放与窗口模式需实测。

验收：1080p 中控可触控；主屏交互、切屏、失焦、断屏回退均有记录；告警不重复刷屏；提供与参考图的对比截图。
```

### hathaway-art

```markdown
---
name: hathaway-art
description: "Create and review Godot/Blender game art for Hathaway, including hard-surface mecha assets, rigging, animation, stylized shaders, fictional beam effects and lighting."
---

# hathaway-art

1. 确认现有模型来源、许可、网格拓扑、骨骼、材质和导入设置；不覆盖原始 Tripo 资产，保留可回退版本。
2. 优先拆分需要独立运动或发光的部件；有骨骼或刚性部件绑定需求时先做最小动作样例，再扩展全机体。命名、轴向、单位、骨骼和导入格式以项目约定为准。
3. 光束与虚构米诺夫斯基飞行效果优先采用独立 Shader、材质发光、粒子和后处理组合；表现与游戏状态分离。区分模型缺陷与可用 Shader 解决的问题。
4. 使用同场景、同镜头、同曝光做改前/改后截图；夜景、远近尺度、运动中的效果均需检查。优先可配置与低开销方案，再按 profiler 数据提高质量。
5. 记录纹理尺寸、材质数量、网格复杂度、LOD 与帧耗时；验收不以“像电影”主观表述替代截图和测量。

验收：无明显穿模、错误法线、缺失贴图或动画断裂；可重新导出并导入 Godot；对比截图与性能数据齐全。
```

### hathaway-ai

```markdown
---
name: hathaway-ai
description: "Design fictional NPC behavior and asynchronous Qwen game-director integration for Hathaway. Use for game state machines, encounter pacing, game-only VLM integration and failure fallback."
---

# hathaway-ai

1. 读取现有 NPC 控制器、游戏关卡、状态机与事件接口；先建立可重复的规则型游戏 NPC，再接入 Qwen。
2. NPC 层使用确定性的游戏状态机或行为树，负责虚拟机体在游戏世界中的行为与动画；Qwen 仅作为异步游戏导演，输入经过筛选的虚拟场景摘要或截图，输出白名单内的游戏关卡指令（如调整挑战等级、刷新虚拟波次、切换剧情阶段）。不得接入真实设备、现实目标或现实武器控制。
3. 使用严格结构化输出校验、请求 ID、超时、过期结果丢弃、限流和关卡资源上限。禁止模型生成并直接执行任意脚本、网络命令或引擎对象路径。
4. 不阻塞物理/渲染主线程；Qwen 不可用、输出无效或超时时回到规则型导演。只保留对游戏有用的最少数据；API 密钥使用环境变量或已有安全配置。
5. 在虚拟测试关卡记录请求耗时、有效输出率、过期率、降级次数和帧时间，使用 mock 服务做回归测试。

验收：无 VLM 时游戏完整可玩；异常输出不会改变未授权游戏状态；相同种子的规则模式可复现；模型故障不导致卡帧。
```

### hathaway-playtest

```markdown
---
name: hathaway-playtest
description: "Run repeatable Godot game tests, simulated input, screenshot reviews and performance checks for Hathaway. Use after changes and for regression or visual evaluation."
---

# hathaway-playtest

1. 记录 Git 状态、引擎版本、测试场景、随机种子、分辨率及硬件；不删除用户现有改动。
2. 先用项目实际 Godot 可执行文件做脚本/资源加载检查和适用的 headless 测试。需要画面或输入的测试使用图形模式，若 MCP 可用则通过已批准的接口启动游戏、模拟输入、截图与读取日志；否则使用项目测试脚本和人工步骤，不声称已验证未运行的场景。
3. 最小回归：起飞与转向、瞄准切换、抬枪反馈、局部损伤表现、HUD 告警、触控失焦、NPC 与模型服务断开降级。
4. 记录基线与改后数据、帧时间分布、错误日志和截图路径；视觉测试固定镜头与曝光，保留失败样本。性能阈值由目标硬件基线与用户确认决定。
5. 汇报 PASS/FAIL/NOT RUN；未通过则定位根因、最小修复、复测。禁止为让测试通过而删除验收条件或伪造数据。

验收：每项结果都有命令、日志、截图或人工记录；无未经说明的跳过；测试过程可重复。
```
