# ART-003 差距分析：剧场版截图 vs 现有实现

美术师｜2026-12-04｜基准：第二部《喀耳刻的魔女》｜参考编号见 [README](README.md)
现状截图：`work/xi_testbed/flight_01_cockpit.png`、`work/xi_testbed/weapon_01_ads_dual_reticles.png`、`work/ckp001/captures_delivery/*`
新设计：`assets/ui/simulation/`（规格见 [spec.md](../../../assets/ui/simulation/spec.md)）

范围（用户 2026-12-04 澄清）：主屏只做全周天 UI；中控台只为主屏下方那块 1920×1080 触控屏设计，不做“中控缩进主屏”的单屏回退布局。

## 0. 首要差异：线条语言

| | 电影（S-M1/S-HUB/S-M3） | 现状 | 处理 |
|---|---|---|---|
| 线色 | 低饱和灰蓝/淡紫，中控屏内线条接近白（`#DADBDE`），全周天线条是半透明冷灰 | 仓库 `xi.jpg`/`cruise.jpg` 线稿是强蓝**霓虹辉光**；HUD 主色 `HUD=#94FFBD` 是**荧光绿**（`hud.gd:21`），准星“DESIRED”也是绿色 | 全部改用 spec §1 色板；柯西电影模式下不再使用 HUD 绿 |
| 辉光 | 没有，线条边缘干净 | 线稿资产自带大范围外发光 | 取消辉光；线稿资产需要重新出（见 §3 G-14） |
| 线宽 | 细，主次两级 | 大体一致 | 保持，spec 给出具体线宽 |
| 强调色 | 橙色数字、红色指示条/箭头、玫瑰色圆环 | 有玫瑰色圆环；推力段用荧光绿方块 | 绿方块改成色板里的冷灰 / 琥珀色 |

## 1. 全周天主屏

| ID | 截图元素 | 现有实现（只读） | 差距 | 新设计 | Status |
|---|---|---|---|---|---|
| G-01 | 下沿按键带：`MULTI-WALLED PANORAMIC MONITOR` 字样、两侧六边形箭头块、点阵、上 V 下 ^ 叠箭头 | `cockpit_panorama.gd:230 _equatorial_bus` 画的是一条环绕全周的双线总线，前方带琥珀色 `>` | 原作是**正前下方的一块独立图组**，不是环绕全周的总线；字样缺失；箭头是冷灰色，中间一层是红色 | `panorama/low_band.svg`，中心放在方位 0°、仰角 −14°，宽 52° | 字样 Verified，其余 Approximation |
| G-02 | 左右 45° 盾形块 + 外侧红色 `<`/`>` | 没有 | 缺少 | `panorama/side_shield_*.svg`，方位 ±30°、仰角 −9°，各自向外倾 10° | Approximation |
| G-03 | 中心竖线 + 顶部横刻度 + 玫瑰色小标签 + 小倒三角 | `hud.gd:1875 _draw_panorama_reticle` 画的是十字长线，屏幕固定 | 原作的竖线是机首基准，不是准星；标签文字看不清 | `panorama/centre_tag.svg`。标签只画色块，**不写字** | Approximation（文字 Pending） |
| G-04 | 两侧竖向长刻度尺 | `cockpit_panorama.gd:171` 在 ±32° 接缝处有刻度 | 位置相近；原作刻度更长、更密 | `panorama/side_scale.svg`，方位 ±42° | Approximation |
| G-05 | 侧壁不规则多边形壳片（暗色半透明） | `cockpit_panorama.gd:166` 画了窄条斜片 | 原作是**大块**不规则多边形，分布在方位 50° 以外 | `panorama/wall_shell_tile.svg`，可平铺 | Approximation |
| G-06 | 地平线两侧成排斜短线 `/////` | `hud.gd` 的俯仰导引是水平短线 | 缺少成排斜纹 | `panorama/horizon_hatch_*.svg`，仰角约 +6°（相对地平线），方位 ±24° | Approximation |
| G-07 | 放射状长虚线（飞行物标志2） | 没有 | 缺少 | `panorama/radial_dashes.svg`，透明度 0.2 | Approximation（密度凭估计） |
| G-08 | 目标标记：倒三角 + 内 V + `MS`/`SFS` 小字 | `cockpit_readouts.gd:245` 用方括号 `_bracket` + 距离 + 中文状态字 | 形状不同；原作没有方括号 | `panorama/markers/target_normal.svg` | Approximation |
| G-09 | 被选中目标：错位多层三角 + 斜线（飞行物标志） | 锁定进度圆环（`cockpit_readouts.gd:251`） | 形状不同 | `target_selected.svg`；**锁定**状态另加琥珀色角括号 `target_locked.svg` | selected：Approximation；locked：Original |
| G-10 | 来袭导弹：白色发光圆斑 + 黑芯 + 细尾迹（导弹来袭） | 现有导弹框是通用菱形/方框 | 用户确认：原作**没有导弹 UI 标记**，圆斑是导弹本身（只作特效参考） | 自行设计：红色三爪 `missile_detected.svg`；跟踪状态加虚线圆、`MSL` 和距离 `missile_tracked.svg` | **Original**（导弹外观本身是 Approximation 特效参考） |
| G-11 | 威胁提示（被瞄准 / 被锁定 / 导弹来袭 / 离屏） | `hud.gd:2024 _draw_threat_layer`、`hud.gd:2444 _draw_off_screen_arrow` | 截图里没有原作样式 | `panorama/threat/threat_{aim,lock,missile,offscreen}.svg`，用同一种线条语言加红色强调 | **Original** |
| G-12 | 亮背景下的可读性 | — | 原作基本都是暗场景；浅色线条在亮天空上会消失（见 bright 效果图） | 全周天图形全部带暗色描边（`#0B0E1A`，不透明度 0.40，比线宽多 3 单位） | **Original**（可读性措施） |
| G-13 | 速度/高度/武器文字块（屏幕四角，中文） | `cockpit_readouts.gd` 的 speed/altitude/weapons | 原作全周天上**看不到**这类文字块 | 用户决定：精简为速度/挡位、高度、弹药、低 AP 警告四组，改成细线英文；其余移到中控（spec §2.7） | Original |
| G-15 | 驱动状态（巡航/加速/刹车）与速度趋势（v2 取消挡位后替换原挡位梯） | — | 原作没有 | `hud/drive_state_*`、`speed_trend`（spec §2.6） | **Original** |
| G-14 | 机体状态线稿 | `assets/cockpit_states/xi.jpg` 霓虹蓝 | 风格不符；来源不明 | 不在本轮。建议用 `shaders`（状态贴图材质）把 ink 改为 `#DADBDE`、关掉外发光 | Pending |

## 2. 触控中控屏（1920×1080）

| ID | 截图元素 | 现有实现（`xi_touch_console.gd`） | 差距 | 新设计 | Status |
|---|---|---|---|---|---|
| C-01 | 中央屏整体：深蓝紫底、上方宽 V 形翼框、下方漏斗形边框 | 左侧是中央屏贴图的缩小版，右侧是网页式竖排按钮（`_build`，第 102–142 行） | 布局是网页式；按钮是普通 `StyleBoxFlat` 方块 | 整屏重排：`console/console_static.svg` 作底图 | 布局 Approximation，16:9 适配为 Original |
| C-02 | 左右两个八边形托架里的玫瑰色同心圆表 | 只有中央屏贴图里的小圆表 | 触屏上没有 | 两个圆表直径 300 px，左推力右滚转，接真实数据 | Approximation |
| C-03 | 圆表旁的白色三角按键（每侧 4 个） | 无 | — | 静态装饰，**不可按**：没有对应的真实功能，不做假按钮 | Approximation |
| C-04 | 底部一排长六边形按键 | 中央屏贴图里有 14 个装饰格（`cockpit_surface.gd:513 _status_strip`） | 触屏上的按键不在这里 | **12 个功能键全部放到这排六边形上**（spec §4） | 外形 Approximation，功能 Original |
| C-05 | 屏幕两侧竖排小六边形 | 中央屏贴图有 5 个装饰（`cockpit_surface.gd:533`） | — | 左列：AP/I-F/RFL/MSL/LOCK/LIVE 状态灯；右列：PWR/SNS/DMG 显示 N/A，最下方是 EXIT（需二次确认） | 外形 Approximation，内容 Original |
| C-06 | 顶部中间三个梯形小键 | `cockpit_surface.gd:398` 在雷达页画 3 个装饰 | — | 当前页指示器（非按键），被选中的那个填成灰白色 | Approximation |
| C-07 | 底部中间三个梯形小键 | `cockpit_surface.gd:404` | — | 静态装饰 | Approximation |
| C-08 | 中间区域的页面内容（雷达/机体/地形） | 现有页面绘制 `cockpit_surface._draw` | 保留 | 放在 `CENTER_AREA`（x690 y300 w540 h520），四角括号框住 | 沿用现有 |
| C-09 | 按下、选中、禁用、拒绝、确认等反馈 | 只有 normal/pressed 两种颜色，没有禁用或拒绝的样式 | 缺少 | 六种状态精灵 + 时长与曲线（spec §3） | **Original** |
| C-10 | 中央屏下缘红色指示条 | 无 | 这是实体边框上的灯，不在触屏画面里 | 本轮不做（主屏不画中控台）；色值 `#D10D04` 已记入色板 | Approximation |

## 3. 需要架构师决定的事项

1. ~~G-13~~ 已决定：精简并换风格，见 spec §2.7。
2. ~~舱内实体三联屏~~ 已决定：双屏模式隐藏，单屏保持现状（程序员 UI-1）。
3. **FLARE / FORM 的副作用**（程序员在 S3 统一命令入口处理）：烟雾特效、提示文字、镜头震动现在写在 `player_controller.gd` 的输入处理里（1657–1690 行）。触屏直接调 `deploy_flares()` / `toggle_form()` 会漏掉这些效果，建议程序员先把它们提成公开方法。
4. **REPAIR**：`_try_repair()` 是私有方法，触屏暂时标“未接入”。
