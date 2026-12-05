# ART-003 美术规格：柯西全周天主屏 + 触控中控屏

美术师｜2026-12-04｜基准：第二部《喀耳刻的魔女》｜差距分析：`docs/references/cockpit/art003_gap.md`

## 0. 文件

| 路径 | 内容 |
|---|---|
| `_src/art003_gen.py` | 所有 SVG 的唯一几何来源（改图形先改这里）。运行：`python assets/ui/simulation/_src/art003_gen.py` |
| `_src/rasterize.sh` | SVG 转 PNG（ImageMagick/librsvg）：中控 1x=1920×1080，@2x 为两倍；全周天 1x/@2x 对应 3840×2160 主屏 |
| `_src/art003_mockup.blend` | Blender 5.3 效果图场景（`Panorama` 集合：球面半径 20 m；`Cabin` 集合已隐藏） |
| `palette.svg/.png` | 色板 |
| `console/console_static.*` | 触屏底图（静态，不含按键和实时数据） |
| `console/keys/hex_key_{normal,pressed,active,disabled,rejected,armed}.*` | 六边形功能键的六种状态（180×136 画布，中心为键心） |
| `console/keys/lamp_{normal,active,disabled}.*` | 侧列状态灯 |
| `console/keys/mute_key_{sound,pressed,muted,disabled}.*` | 报警静音键（Original） |
| `hud/alarm_muted_tag.*` | 主屏 ALARM MUTED 常驻标记（Original） |
| `panorama/attitude/heading_tape_example`、`pitch_ladder_example` | 航向条和俯仰条示例 |
| `console/list/contact_row_{normal,pressed,selected,locked,lost,rejected}` | 中控敌人列表行（Original） |
| `hud/notify/note_{hit,saber,slow}`、`note_stack_example`、`mockup_notify_1920x1080.png` | 右上角滑入通知（Original） |
| `console/mockup_console_1920x1080.png` | 触屏效果图（1:1） |
| `panorama/*.svg` | 全周天图形：`low_band`、`centre_tag`、`side_shield_{left,right}`、`side_scale`、`wall_shell_tile`、`horizon_hatch_{left,right}`、`radial_dashes` |
| `panorama/markers/target_{far,near,selected,locked}`、`ally_chain`、`target_selected_rosette_only`、`missile_{detected,tracked}` | 敌我目标与导弹标记 |
| `hud/aim/reticle_target_{normal,aligned}`、`reticle_muzzle_{normal,limit}`、`fof_edge`、`aim_separated_example`、`readability_night_bright.png` | ART-002 双准星（无文字） |
| `panorama/threat/threat_{aim,lock,missile,offscreen}` | 威胁提示（Original） |
| `hud/weapon/weapon_block_*` | 步枪模式、粒子弹匣、热量和蓄力读数（§2.11，Original） |
| `hud/aim/reticle_y_*`、`spread_circle*`、`magnifier_*`、`hud/lock/*`、`panorama/markers/target_hover` | 准星与锁定 v2（§2.8b） |
| `hud/drive_state_{cruise,boost,brake,idle}`、`hud/speed_trend`、`hud/drive_speed_group` | 驱动状态与速度趋势（Original，屏幕空间，按 4K 像素绘制；替换已废弃的挡位梯） |
| `panorama/mockup_panorama_preview_1920x1080.png` / `_bright_preview_` | 主屏效果图预览：黄昏版与亮背景版（可读性检查）。4K 原图在 `work/art/mockup_panorama*_3840x2160.png`，不提交 |

PNG 中的文字依赖系统字体 Bahnschrift（Windows 自带）。Godot 内的文字由代码绘制，用 `SystemFont`，字体名依次为 `["Bahnschrift","Segoe UI"]`。不要把字体打包进仓库：系统字体没有再分发许可。

## 1. 色板

全部取自第二部截图（像素聚类，或对亮于阈值的像素求平均）。动态模糊、压缩和调色都会影响取色，所以全部标为 Approximation。

| 名称 | 色值 | 用途 | 来源 |
|---|---|---|---|
| con_bg | `#161A34` | 触屏底色 | 中央平全周天 屏内主色 |
| con_bg_lit | `#243759` | 底色中心提亮、active 键填充 | 中央屏正面 |
| con_panel | `#25294D` | 键/灯常态填充 | 中央平全周天 |
| con_plate | `#3D426D` | 凸起导轨、内描边 | 中央平全周天 |
| con_plate_hi | `#4A5B8E` | 按下填充、松手闪光 | 中央屏正面 |
| con_line | `#DADBDE` | 亮线、按下/选中描边 | 亮像素均值（实测） |
| con_line_mid | `#A3A3A6` | 常态描边、文字、灰白三角键 | 中央平全周天 |
| con_line_dim | `#6E7396` | 次级细线 | 估计值 |
| con_key_dark | `#454873` | 禁用描边 | 中央平全周天 |
| dial_rose / dial_rose_dark | `#9C7C8C` / `#433D4E` | 圆表环带 | 估计值 / 中央屏正面 |
| amber / amber_hi | `#D6B055` / `#F6F3A0` | 圆表数字、状态灯数值、锁定角括号 | 中央屏正面 |
| red | `#D10D04` | 拒绝、确认、实体边框指示条 | 中央屏正面（实测） |
| pan_ink | `#C8CCDC`，不透明度 0.55（次级 0.35–0.45） | 全周天线条 | 估计值（全周天 天空中的线） |
| pan_shell | `#2A2E44`，不透明度 0.35–0.40 | 壳片、块面填充 | 估计值 |
| pan_red | `#C2453C` | 全周天红色强调（侧向箭头、中心标签、威胁） | 估计值 |
| casing | `#0B0E1A`，不透明度 0.40，线宽加 3 单位 | 全周天线条底下的暗色描边 | **Original** |

**不再使用**：在柯西电影模式下，`hud.gd:21–28` 的 `HUD`（荧光绿）/`HUD_DIM`/`IFIELD`，以及准星的绿色。

## 2. 全周天主屏

### 2.1 坐标与尺寸

- SVG 单位：**1 单位 = 0.02°**。SVG 点 (x, y) 对应 `cockpit_panorama.gd _glyph()` 的偏移 `Vector2(x/50, -y/50)`（度）。
- 3840×2160、竖直视场角 68°（`chase_camera.gd:13 base_fov`）时，屏幕中心 1° ≈ 27.9 px ≈ 屏高的 1.29%。PNG 1x 就是按这个比例出的，可以直接贴在面片上。
- 线宽：主线 4 单位（0.08°，4K 下约 2.2 px，约屏高 0.10%）；次线 2.5–3 单位。现有 `_line(width)` 的参数单位是度，所以 4 单位对应 `0.08`。

### 2.2 布局（方位角 az / 仰角 el，单位度，机体坐标）

| 元素 | 文件 | az | el | 宽×高（°） | 不透明度 | 状态 |
|---|---|---|---|---|---|---|
| 下沿按键带 | low_band | 0 | −14 | 52×15 | 线 0.55–0.75 | 字样 Verified，图形 Approximation |
| 中心竖线 + 刻度 + 标签 | centre_tag | 0 | 0（标签） | 8×28 | 0.45–0.7 | Approximation |
| 侧盾块 | side_shield_left/right | ∓30 | −9 | 9×7，各自向外倾 10° | 0.7 | Approximation |
| 地平线斜纹 | horizon_hatch_left/right | ∓24 | +6 | 18×1.6 | 0.65，外端渐隐 | Approximation |
| 侧刻度尺 | side_scale | ±42 | 0 | 2.4×62 | 0.55 | Approximation |
| 侧壁壳片 | wall_shell_tile | ±55（可平铺到 ±150） | +20 / −2 / −24 | 18×26 | 填充 0.38 | Approximation |
| 放射虚线 | radial_dashes | 0 | +2 | 68×68 | 0.2 | Approximation |

全周天图形随机体（舱体）固定，与现有 `sync(..., body_fixed)` 一致。只有放射虚线和地平线斜纹属于姿态参考，可以挂在 `horizon`（世界水平）网格上。

### 2.3 标记

| 标记 | 文件 | 尺寸 | 规则 | 状态 |
|---|---|---|---|---|
| 目标·远/常态 | target_far | 细倒三角，宽 3.2°，两侧在 1/3 高处各有一短横穿出边线（enemy.jpg）；线宽 3 单位，pan_ink 0.85 | 所有已感知敌方目标，视角尺寸 ≤ 4° | Approximation |
| 目标·近 | target_near | 两条宽半透明斜条组成大 V（`mk_vbar #A8A6D0`，填充 0.38），中间一个细 V，加 3 条横扫描线，标签下方是 2 排点阵（全周天2 的 MS） | 目标视角尺寸 > 4° 时切换（与 far 用 150 ms 交叉淡入淡出，不跳变） | Approximation |
| 目标·选中 | target_selected | 三角 + 偏置内三角 + 左右 H 形括号 + 外围三组交叉宽条（`mk_band #8FA4D8`，填充 0.30，三组相隔 120°，每组 3 条）（飞行物标志.jpg 的 SFS） | `lock.target == t` 且未锁定 | Approximation |
| 目标·锁定 | target_locked | 同“选中”，但 H 括号向内收拢 24 单位，内三角填充 0.22，宽条停止旋转 | `lock.locked` | Original（原作只看到一种选中样式） |
| 友机 | ally_chain | 5 个右指三角叠成一串，每个三角后角上下各有一短竖片，从后到前不透明度 0.35→0.9（友军.jpg）；整串方向对齐友机速度方向，长度不随距离变化 | 所有友方 | Approximation |

类型标签 `MS` / `SFS` / `UNKNOWN` 用暖橙米色 `mk_label #C8906C`，30 单位，字距 2，放在三角右下（原作标签是暖色，不是线条的冷灰）；取自真实 `display_name` 分类，没有分类就写 `UNKNOWN`。原作的远近目标三角大小相同，**不随距离缩放**。

选中动画：
- 选中瞬间：三组宽条从半径 ×1.6 处收拢到原位，同时不透明度 0→0.30，220 ms，ease-out cubic；H 括号从两侧滑入，180 ms，ease-out。
- 选中期间：宽条整体以 40°/s 匀速旋转（`phase` 参数），重现原作宽条交错移动的样子。
- 转为锁定：旋转在 150 ms 内 ease-out 减速到 0；H 括号收拢 24 单位，120 ms，ease-out；内三角填充 0→0.22，120 ms。
- 失锁：反向播放锁定动画，150 ms。
| 导弹 | missile_detected | **ART-005 第 3 项，取代旧的红爪形**：暖白细线三角，尖端朝飞行方向（文件中朝 +x，代码按导弹的屏幕速度方向旋转）；长 150 × 高 164 单位（约 3.0° × 3.3°），线宽 4；下边在离尖端 22% 处断开，断点处有一根朝前的短刻线。导弹本体的光点由 VFX 绘制，标记不画光点 | 所有已感知的来袭导弹 | **Approximation**（依据 docs/issue/img_v3_02183_*.png；颜色 MSL_INK `#FEE3D6` 取样） |
| 导弹被跟踪 | missile_tracked | 同上，线宽 5；外加红色虚线圆（半径 2.56°）、`MSL` 和距离（km，一位小数，pan_ink） | 最近的一枚，或拦截选中的那枚 | 三角为 Approximation；虚线圆和文字为 Original |

导弹标记说明（用户 2026-12-04 确认）：电影里**没有导弹 UI 标记**。“导弹来袭.jpg”里的白色发光圆斑带黑芯、拖细尾迹，那是导弹本身的样子，属于导弹模型和特效的参考（Approximation），不属于 UI。标记用红色爪形，是为了和飞行器的倒三角明显区分，导弹不会被误认成机体。
- 新发现一枚导弹：爪尖从半径 2.4° 收拢到 1.2°，200 ms，ease-out cubic；同时不透明度 0→0.9。
- 转为跟踪：爪尖从 1.2° 收拢到 0.96°，150 ms，ease-out；虚线圆以 30°/s 匀速旋转。
- 导弹消失：不透明度 0.9→0，120 ms，线性。

### 2.4 威胁提示（全部 Original）

| 提示 | 文件 | 位置 | 动画 |
|---|---|---|---|
| 被枪口指向 | threat_aim | 威胁源标记上方 1.5° | 出现：不透明度 0→1，120 ms，ease-out；之后保持常亮 |
| 被锁定 | threat_lock | 同上，替换 aim | 闪烁 4 Hz（亮 125 ms / 灭 125 ms，阶跃），持续到锁定解除 |
| 导弹来袭 | threat_missile | 导弹方向，距屏幕边缘 6% 屏高 | 叠层箭头从后往前逐层点亮，每层间隔 60 ms，循环周期 480 ms |
| 离屏 | threat_offscreen | 屏幕边缘，箭头指向威胁方向 | 常亮；威胁类型为锁定或导弹时，跟随对应的闪烁节奏 |

### 2.5 亮背景适配（Original）

每帧估算视野中心区域的平均亮度 L（0–1；可以用现有曝光或环境数据，没有就固定取 0.2）：
- casing 不透明度 = `lerp(0.25, 0.60, smoothstep(0.35, 0.75, L))`
- pan_ink 不透明度乘以 `lerp(1.0, 1.25, smoothstep(0.35, 0.75, L))`，上限 0.9

PNG 里已经烘焙了 0.40 的描边。如果用代码画线，就按上面的公式实时调整。

### 2.6 驱动状态与速度趋势（v2 重写，Original）

v2 已经取消挡位和滚轮。原来的挡位梯 `gear_ladder_*` 和速度对比带 `speed_compare` **已废弃并删除**。现在的飞行方式：WASDQE 合成方向加速，Shift 加大加速度，松开后靠空气阻力减速，X 刹车，Z 切换巡航形态（速度 ×1.5）。

屏幕空间绘制，按 4K 像素（PNG 1x = 4K 原尺寸）。与速度读数组成一组（§2.7 的 A 组）。文件：`hud/drive_state_{cruise,boost,brake,idle}`、`hud/speed_trend`、`hud/drive_speed_group`。

- **驱动状态**：3 个切角格竖排，从上到下是巡航、加速、刹车。只用图标，**不写文字**：
  - 巡航（Z）：俯视的展翼图形；开启时用 pan_ink。
  - 加速（Shift）：三层上指 V；按住时用 amber。
  - 刹车（X）：两根竖杠加反向箭头；按住时用 pan_red。
  - 格子 96×72 px，间距 86 px。熄灭时描边 2.5 px、不透明度 0.3；点亮时描边 4 px、填充 pan_shell 0.55。
  - 几个状态可以同时点亮（例如巡航时按着加速）。
- **速度趋势带**：竖向刻度 340 px。实心三角指针表示当前速度；amber 竖条从指针延伸到“当前加速度保持 2 秒后的速度”，加速时向上、减速时向下。没有目标速度这个概念。量程：0 到巡航形态的最高速度。
- **冲刺能量**：画在 A 组速度数值下方，是一条 2.5 px 的细线，长度按 0–100% 变化，颜色 amber。数据源和现有 HUD 的“冲刺”条相同。
- 动画：
  - 状态格点亮：描边 6→4 px，120 ms，ease-out；熄灭：100 ms，线性。
  - 巡航开启或关闭时，巡航格额外闪一次（亮 90 ms / 灭 90 ms），因为变形是大动作，需要明确确认。
  - 趋势条长度平滑跟随，时间常数 150 ms，避免抖动。

### 2.6b 报警静音标记 ALARM MUTED（Original）

- 文件：`hud/alarm_muted_tag.svg/.png`（4K 原尺寸 262×56 px，屏高 2.6%）。
- 位置：左上角，标记左上角坐标 x=2.5%W、y=4.5%H。这里避开中心视野和 A 组速度块，也不压顶部方位刻度。
- 样式：切角框 pan_ink 2.5 px，不透明度 0.6，填充 pan_shell 0.45；扬声器图标 pan_ink，加一道 **amber 斜杠**；文字 `ALARM MUTED` 24 px，pan_ink 0.85；整体带暗色描边。不用报警红：静音是一种状态，不是告警。
- 动画：
  - 静音开启：不透明度 0→1，150 ms，ease-out。
  - 关闭：1→0，150 ms，线性。
  - 静音期间每触发一次新的告警事件（锁定、导弹、临界），斜杠和边框改用 amber 闪两次：亮 100 ms、灭 100 ms，共 400 ms。提醒玩家“有告警，但被静音了”。
- 常驻显示，直到取消静音为止。

### 2.7 主屏读数精简（用户 2026-12-04 决定）

原作全周天上没有成块的中文读数。主屏只保留以下几组，全部改成细线、低饱和、英文短标签；字体 Bahnschrift，颜色 pan_ink，带 §2.5 的暗色描边。其他读数全部移到触控中控屏。

| 组 | 内容 | 位置（屏幕百分比，4K 像素） | 样式 | 数据源（不变） | 状态 |
|---|---|---|---|---|---|
| A 速度/驱动 | `SPD` 标签 + 速度数值（km/h，4 位）+ 驱动状态三格（巡航/加速/刹车）+ 速度趋势带 + 冲刺能量细线 | 数值右对齐于 x=8.5%W、y=50%H；状态格中心 x=11.0%W；趋势带 x=12.6%W | 数值 64 px（3.0%H）、字重 500、不透明度 0.85；`SPD` 22 px、0.55，放在数值上方；冲刺时数值下方加 2.5 px 细线，长度按冲刺能量 0–100% 变化，颜色 amber | `cockpit_readouts.gd:80 speed()` | Original |
| B 高度 | `ALT` + 高度（m）+ 升降率（`+0 m/s`，22 px） | 镜像：左对齐于 x=91.5%W、y=50%H | 同 A；升降率 0.55 | `cockpit_readouts.gd:102 altitude()` | Original |
| C 弹药 | 当前武器短名（`RFL`）+ `06/06` + 6 个细格 | x=91.5%W、y=57%H，左对齐 | 数值 40 px；格子 14×6 px，间距 4 px；剩余 ≤2 时数值变 amber，为 0 时变 pan_red 并显示 `RELOAD` | `cockpit_readouts.gd:136 weapon_rows()` 的当前武器 | Original |
| D 低 AP 警告 | `AP 28%` | x=50%W、y=78%H，居中 | 只在 AP < 30% 时出现；pan_red，40 px；出现时以 2 Hz 闪 3 次，之后常亮 | `cockpit_readouts.gd:118 health()` | Original |

移到触控中控屏：

| 原主屏读数 | 去处 | 说明 |
|---|---|---|
| AP / I-FIELD 数值 | 左列状态灯 AP、I-F（已有） | — |
| 武器列表（火神炮热量、导弹、拦截、干扰弹） | SUIT 页中间区域右侧的文字列，每行 `名称 数值`，16 px，con_line_mid | 干扰弹剩余数量同时显示在 FLARE 键的副标签上 |
| 航向数值 | TERRAIN 页顶部 | 主屏顶部的方位刻度保留 |
| 接触列表 / CONTACTS | RADAR 页右侧列表 | 最多 6 行 |
| 辅助驾驶状态（辅助 ON/OFF） | RADAR 页顶部状态行 | — |
| 机体型号文字（RX-105 Ξ GUNDAM） | SUIT 页标题 | — |

实现位置：`scripts/ui/cockpit_readouts.gd` 的 `speed/altitude/health/weapons/contacts/assist`，在柯西电影模式（`hud._xi_cinema_cockpit()`）下改为 A–D 四组；搬到中控的内容由 `xi_touch_console.gd` 和 `cockpit_surface` 的各页面读取同一数据源。双屏模式未开时（单屏），中控内容不在主屏重复显示，这一点按用户范围不做回退。

### 2.8 双准星与瞄准状态（ART-002，全部 Original，**不显示任何文字**）

用户要求：不要 DESIRED 这类文字，用不同的图形区分。电影里没有看到武器准星，所以两种准星都是 Original。它们沿用原作的细线和三角语言，并用**形状加颜色**区分。屏幕空间绘制，4K 像素（PNG 1x = 4K 原尺寸）。

| 元素 | 文件 | 形状与尺寸 | 颜色与线宽 | 显示条件 |
|---|---|---|---|---|
| 目标准星（期望瞄准方向） | reticle_target_normal | 四段断开的圆环，半径 36 px（屏高 1.67%），每段在 45° 方向断开；顶部一个小倒三角（16 px）；左右各一短横（16 px，从环外 8 px 处起）；中心 2.5 px 圆点。中心留空，不遮挡目标 | pan_ink，2.5 px，不透明度 0.85；带暗色描边 0.60 / 宽度 +4 | 始终位于屏幕中心（混合瞄准模式下） |
| 目标准星·已对准 | reticle_target_aligned | 同上 | 线宽 3.5 px，不透明度 1.0 | 枪口与目标准星的夹角 < 0.5° |
| 枪口准星（真实枪口方向） | reticle_muzzle_normal | 分段横条（左右各 24 px，中间留 20 px 空隙）+ 上方实心倒三角（18 px）+ 下方短竖线 | amber `#D6B055`，3 px，不透明度 0.95 | 始终显示；位置取真实枪口方向的投影，不做平滑（如实反映机械滞后） |
| 枪口准星·限位 | reticle_muzzle_limit | 同上，两侧各加一根 28 px 竖向挡条 | pan_red `#C2453C`，挡条 4 px | 武器已到机械射界极限（原来的 AIM LIMIT） |
| 分离连线（原来的 ALIGNING） | aim_separated_example 中的连线 | 虚线（12/9 px），从目标环外 8 px 连到枪口准星外 40 px；连线中点有 3 个指向目标准星的小 V | 虚线 pan_ink 2.5 px，0.5；小 V 为 amber，从后往前不透明度 0.45 / 0.70 / 0.95 | 两准星夹角 > 1.5° |
| 射界边缘 | fof_edge | 以目标准星为中心、半径 = 射界极限投影的圆弧，只画靠近枪口一侧的 ±25° 弧段，向外加短斜纹 | pan_red 3 px，0.8；斜纹 2.5 px，0.6 | 枪口偏角超过射界的 80% |

动画：
- 连线出现或消失：不透明度 0↔1，120 ms，ease-out。
- 小 V 逐个点亮：每个 90 ms，一轮 270 ms 后循环，阶跃；表示机体正在追赶瞄准方向。
- 进入“已对准”：目标环线宽 2.5→3.5 px、不透明度 0.85→1.0，200 ms，ease-out；只播放一次，之后保持。
- 到达限位：枪口准星由 amber 变 pan_red，并闪两次（亮 100 / 灭 100 ms），之后常亮；射界弧用 150 ms 淡入。
- 离开限位：用 150 ms 淡回 amber，射界弧淡出。

可读性检查：`hud/aim/readability_night_bright.png`（Blender 渲染，左为夜海，右为亮沙地）。夜海下清楚。亮沙地背景下，琥珀色和沙色接近，偏弱。所以：
- 瞄准元素的暗描边比全周天图形更重（0.60 / +4 px）；
- §2.5 的亮度自适应对瞄准元素同样生效，上限改为描边 0.75；
- 背景亮度 L > 0.6 时，枪口准星改用深一档的 `#B8902E`。

代码位置：`scripts/ui/hud.gd:1875 _draw_panorama_reticle()`（目标准星）；枪口准星和连线由 S2 的混合瞄准 HUD 绘制（程序员现有的 DESIRED 文字标签要删除）；目标标记见 `scripts/ui/cockpit_readouts.gd:245`。

### 2.8b 准星与锁定 v2（ART-005 第 2 项，2026-12-05）

依据剧照：`准星样式和对象三角形标志`、`准星放在敌人上标识符高亮反馈`、`半自动瞄准还没锁定`、`半自动瞄准锁定后`、`放大对象特效`。测量换算：剧照视频区宽 2087 px，×1.84 = 4K；1080p jpg ×2 = 4K。对照图在 `work/art/cmp_rl.png`、`cmp_mag.png`（含影片帧，不入库）。**本节取代 §2.8 的目标准星 reticle_target_\*（旧文件保留，不再使用）；枪口准星、分离连线和射界边缘仍按 §2.8。**

| 元素 | 文件 | 几何（4K px，PNG 1x = 原尺寸） | 颜色 | 状态 |
|---|---|---|---|---|
| Y 形准星 | hud/aim/reticle_y_normal | 三臂分别在 30° / 150° / 270°；每臂是两根平行条（条宽 16，中心距 22），从半径 110 起，长 360；臂之间在 90° / 210° / 330° 各有一根短刻线（r 84→120，3 px）；中心 3 px 点 | pan_ink，0.6；内侧细白芯 0.35 | Approximation |
| Y 形准星·压在目标上 | reticle_y_on_target | 同上 | 不透明度 0.85 | Approximation |
| 目标三角·被准星压住 | panorama/markers/target_hover | 与 target_far 同几何；边线改为 4.5，左右横条加粗到 7，并伸出边外；三根指向机体的粉色短刻线 | AIM_PINK `#F0B4CC` | Approximation（颜色从剧照取样后提亮） |
| 半自动·搜索框 | hud/lock/lock_frame_search | 外框四角 L 形（框 860×920，臂长 300，4 px），每个角外侧再加一根短竖轨；内框四角（490×520，臂长 90） | pan_ink 0.6 / 0.7 | Approximation |
| 半自动·已锁定 | lock_frame_locked | 外框四角变为红色实心 L 块（横臂 300×70，竖臂 220×56），外侧贴一根淡色 L 轨（6 px）；下面两块内各有一根浅色短横；内框不变 | 填充 LOCK_RED `#8E2634` 0.72，描边 LOCK_RIM `#D0505E` | Approximation |
| 锁定目标标签 | lock_tag_unknown | 三层嵌套菱形（半径 92 / 70 / 50），中心横线两端带 < >，右上一个小红方块，右侧文字 | LOCK_TAG `#D89AA8`；文字为 mk_label | 几何 Approximation；"UNKNOWN" 在剧照中可辨认，为 Verified。识别出机型后换成真实名称，未识别时显示 UNKNOWN |
| 扩散圈（调试） | hud/aim/spread_circle(_hit) | 虚线圆（10/14），四个 45° 方向各有一根短刻线；交付文件按半径 120 绘制，实际半径由代码给出 | pan_ink 0.4；被击中的那一帧为 amber 0.75 | Original，默认隐藏 |
| 放大窗 | hud/aim/magnifier_frame + magnifier_mask | 倒三角窗口（外接圆半径 860）；外框每条边由两段断开的粗条组成（16 px，外扩 70）；内部是一个小三角，只画三个角的 V 形；目标周围六根径向短线；两侧各一根外伸线；右上角写 MANUAL | 框色 `#C8CCF0`；MANUAL 用 AIM_PINK；窗内淡蓝 0.12 | **草稿**：比例和线宽还没和剧照对齐，暂不接入 |

**尺寸（Pending，等用户确认）**：剧照这一镜是放大的插入镜头。三角在这一镜约 12.5°，而 enemy.jpg 中的 target_far 只有 3.2°。按原尺寸画，Y 准星横跨约 900 px，会遮挡太多画面。暂定 Y 准星绘制为 PNG 1x 的 **0.5 倍**（臂端直径约 450 px@4K）；锁定框跟随目标标记的屏幕尺寸，取标记尺寸的 4 倍，并限制在 400–920 px 之间。

**状态切换与动画**：
- 准星压住目标（目标标记的屏幕包围盒包含准星中心）：target_far 换成 target_hover，Y 准星换成 on_target，80 ms 交叉淡入淡出。
- 半自动搜索：有选定目标但未锁定时，显示 search 框和 tag；框中心跟随目标，不平滑。
- 锁定：search 换成 locked。外框从 1.25 倍缩到 1.0 倍，180 ms，ease-out；红块描边在同一时间段内从白闪回 LOCK_RIM。之后保持静止，不循环。
- 解锁或目标丢失：locked 回到 search，120 ms 淡出；目标消失后整框 200 ms 淡出。
- 扩散圈：半径 r = 基础散布 + k·角速度，被击中时 +30% 并在 150 ms 内回落；由调试开关控制，默认关闭。

**代码对接**（程序员）：锁定状态来自 `lock.is_locked()` 和当前选定目标（`lock_on_system.gd`）。tag 文字只用真实的识别结果，未识别时显示 UNKNOWN，不编造机型。

### 2.9 右上角滑入通知（v2，Original）

用户要求（`docs/issue/make_xi_better.md`，参考图 `docs/issue/image-2.png`）：“被近战命中”“光束军刀受限 3.0s”“减速 90% 4.0s”这类状态提示，不再显示在屏幕中央，改成从右上角右侧滑入的通知，类似 macOS 通知。屏幕空间绘制，按 4K 像素；文件在 `hud/notify/`。

**卡片**（`note_hit / note_saber / note_slow`，示例：`note_stack_example`；效果图：`mockup_notify_1920x1080.png`，背景是游戏现状截图）

| 部分 | 规格 |
|---|---|
| 尺寸 | 780×128 px（宽为屏宽的 20.3%，高为屏高的 5.9%）；左上和右下各切 16 px 斜角，沿用全周天的切角语言 |
| 底板 | 填充 `#10131F`，不透明度 0.78；描边 pan_ink 2 px，不透明度 0.55 |
| 左侧色条 | 宽 7 px，表示严重程度：受伤或危险用 pan_red `#C2453C`，受限或减益用 amber `#D6B055`，一般信息用 pan_ink |
| 图标 | 中心 (62, 64)，约 60 px，颜色同色条：被命中是带裂口的三角加冲击短线；军刀受限是刀身加红色挡条；减速是三层下指 V；其他是方框 |
| 标题 | x=118，基线 y=56；34 px 粗体；颜色 `#E6E8F0`。中文字体用 `Microsoft YaHei UI`（系统字体），英文和数字用 Bahnschrift |
| 详情 | 基线 y=96；24 px；pan_ink，不透明度 0.75。数值放在这里（`剩余 3.0 s`、`AP −42 · 来自左后方`），标题只写状态名 |
| 倒计时线 | y=114，从 x=118 到右端减 30 px；底线 pan_ink 0.18，进度线用色条颜色，从右向左缩短。没有时长的通知不画这条线 |

**位置与堆叠**
- 第一张卡片的右边距屏幕右缘 96 px（2.5%W），顶边在 y=11%H，避开顶部航向条和 CONTACTS。
- 新通知插在最上方，旧的依次下移，卡片间距 14 px。最多同时显示 4 张，第 5 张进来时最旧的一张提前滑出。
- 同一种状态再次触发（比如减速被刷新）时，不新建卡片：原卡片更新数值和倒计时，边框亮度 0.55→1.0→0.55 闪一次（120 ms）。

**动画**
| 动作 | 参数 |
|---|---|
| 滑入 | x 从 +(780+96) px（完全在屏幕外）滑到 0，300 ms，ease-out quint；不透明度 0→1 在前 120 ms 完成 |
| 停留 | 有时长的状态：直到状态结束；一次性事件（如被近战命中）：2.5 s |
| 滑出 | x 从 0 到 +(780+96) px，220 ms，ease-in cubic；最后 120 ms 不透明度 1→0 |
| 其余卡片补位 | 上移一个卡片高度加间距，200 ms，ease-out cubic；滑出开始后延迟 60 ms 再补位 |
| 鼠标或触摸 | 不可交互，不拦截输入 |

**哪些提示改走通知（代码位置）**
| 现有提示 | 位置 | 新形式 |
|---|---|---|
| 被近战命中 | `scripts/combat/melee_guard.gd:86` 的结果文字 | `hit`，一次性事件，2.5 s |
| 光束军刀受限 x.xs | `scripts/ui/melee_guard_overlay.gd:12`（现在画在屏幕中央） | `saber`，跟随 `guard.impact_left` 倒计时 |
| 减速 N% x.xs | 同一组近战状态（参考图） | `slow`，跟随剩余时间倒计时 |
| 一般提示 `_notices` | `scripts/ui/hud.gd:4525 _draw_notices()` | 默认用 info 色条；可以按文字归类映射到上面三种 |
| **不改**：中央语音告警 | `scripts/ui/hud.gd:4510 _draw_warnings()` | 保留在中央。它同时是语音字幕，代码注释要求与语音一致、不能被挪走或缩写；如需调整由架构师决定 |

### 2.10 航向条与俯仰条（v2）

用户反馈（`docs/issue/make_xi_better.md`，参考图 `docs/issue/image.png`）：全周天上的横条和竖条现在是固定的，没有起作用。要求横条显示航向：随机体航向转动，相对世界不动，像指南针；竖条显示俯仰。文件：`panorama/attitude/heading_tape_example.*`（航向 047°）、`pitch_ladder_example.*`（俯仰 +6°），单位与全周天相同（1 单位 = 0.02°，50 单位 = 1°）。

**参照电影**（全周天.jpg 顶部、飞行物标志2.jpg）：一条细刻度尺，约 20 格，每 5 格一根长刻度；正中一根竖线贯穿，竖线下方一个 `^` 指针；尺的两端各有几根间隔更大的孤立刻度。正前方左右各一列等距横短线。**影片中看不到任何数字。**

| 元素 | 参照（固定于机体） | 刻度（随世界） | 样式 | 状态 |
|---|---|---|---|---|
| 航向条 | 中心在 az 0°、el +14°；可见窗口 ±12° | 第 k 度刻度画在 az = (k − 当前航向) 处，绕 0/360 循环。每 1° 一根短刻度（高 18 单位 = 0.36°），每 5° 一根长刻度（34 单位） | pan_ink 2.5 单位，不透明度 0.75；两端最后 3° 线性淡出 | 刻度尺、竖线、`^`：Approximation |
| 航向数字 | 同上 | 每 10° 一个三位数 `040`，正北、东、南、西写成 `N E S W`；放在刻度上方 52 单位 | 26 单位，Bahnschrift 500，不透明度 0.6 | **Original**（影片中没有数字；为实际可用而加，字号压到最小） |
| 机头指示 | 竖线从 el +17° 到 +13.2°，`^` 在刻度下方 | — | 竖线 2.5 单位 0.7，`^` 3 单位 0.9 | Approximation |
| 俯仰条 | 两列，分别在 az −8° 和 +8°；可见窗口 ±20° | 俯仰角 P 的刻度画在 el = P − 当前俯仰处。每 2° 一根横短线（56 单位），每 10° 加长到 90 单位并标数字；0° 地平线画成从内侧 20 单位到外侧 150 单位的长线，3.5 单位 | pan_ink 2.5 单位 0.7；**负俯仰用断开的短线**（42% 处断开，长度 18%），一眼可以分辨地平线上下；两端最后 4° 淡出 | 两列横短线：Approximation；断线规则和数字：Original |
| 俯仰指针 | 每列内侧各一个固定的 `<` / `>`，在 el 0（机头高度） | — | 3 单位 0.9 | Original |

- **横滚**：航向条和俯仰条都固定在机体上，随机体一起横滚，不做反向稳定。全周天屏本来就随舱体转动，原作截图中的刻度尺也随画面一起倾斜。
- 数据源：航向用 `atan2(forward.x, -forward.z)`，俯仰用 `asin(forward.y)`。与 `hud.gd:_fpv_pitch_guide_point()` 用同一种机体前向定义，机头垂直时用机体右轴保持航向连续（同一处的现有写法）。
- 更新：每帧更新（姿态是高频信息），不要走 30 Hz 的仪表刷新。
- 代码位置：现在固定不动的横条和竖条来自 `scripts/ui/hud.gd:1864 _draw_fpv_pitch_guides()` / `:1915 _draw_fpv_compass_marks()`（hud.gd 正在被程序员修改，行号可能漂移，以函数名为准），以及 `scripts/ui/cockpit_panorama.gd:261 _build_world_rails()`。在柯西模式下，前两者改按上表绘制。`_build_world_rails` 的世界纬线可以保留作为背景姿态线，但透明度要降到 0.06，不要与俯仰条争夺注意力。

### 2.11 光束步枪模式、粒子弹匣与热量（ART-005 第 4 项，2026-12-05，Original）

主屏右下角的武器读数，取代现在的“光束步枪 29/3”文字行。**已接入（D7，2026-12-05）**：`scripts/ui/xi_weapon_block.gd` 用代码绘制，放在 `cockpit_readouts.weapons()` 读数行下方，缩放为 0.7×（舱内右屏盖在 HUD 上，太宽会被遮住）。页签文字取 `combat.MODE_NAMES`（BURST / AUTO / CHARGE；中英文仍待用户确认），热量只在 AUTO 模式下累积。还没做的：发射闪白、装填逐格闪、模式切换淡入。屏幕空间绘制，单位为 4K 像素，块大小 760×240。文件为 `hud/weapon/weapon_block_{short,short_empty,reload,cont_heat,cont_overheat,charge_mid,charge_full,na}`，是各状态的示意图；实际绘制建议由代码按下面的几何画出，而不是贴 8 张图。电影里没有这块读数的画面，所以全部为 Original，沿用全周天的细线、六角页签和描边语言。

| 区域 | 几何 | 颜色 | 数据来源 |
|---|---|---|---|
| 模式页签 ×3 | SHORT / CONT / CHARGE，六角页签 164×44，间距 172；当前模式描边加亮，底部有一条粉色细条 | 当前模式用 pan_ink；其他用 con_line_dim 0.6；底条用 BEAM_PINK `#FF9AE8` | **游戏中尚无模式**：需要程序员在 weapon_controller 中加入 mode。在没有之前，只点亮 SHORT |
| 粒子弹匣 | 斜胶囊格 34×50，间距 42，格数 = capacity；满格为粉色填充加中心亮点，空格只画轮廓；装填时从左到右逐格填充，正在填充的格显示半格 | BEAM_PINK 0.55 / 点 `#FFF0FC` | `ammo`、`capacity`、`reload_left / reload_seconds`（已有） |
| 弹数 | 右侧大号数字 `ammo/cap`；装填时显示 RELOAD；为 0 时变红 | amber，为 0 时 pan_red | 已有 |
| 热量条（CONT 模式） | 20 个方格 22×26，间距 30；按热量比例点亮，最后 25% 用红色；非 CONT 模式时标签变暗，但仍显示余热 | amber / pan_red | **游戏中尚无热量**。在没有之前显示 N/A（灰格），不编造数值 |
| 过热 | 整条变红，叠加斜纹，下方显示 `OVERHEAT — VENTING`；在冷却到 30% 之前禁止开火 | pan_red | 需要新增 overheat 状态 |
| 蓄力条（CHARGE 模式，替换热量条） | 长条，在 1/3（最低可释放）和 2/3（增强）处各有一个刻度，满格表示最大输出；蓄满时条变白 | BEAM_PINK，满格为白色 | 需要新增 charge 0..1；与光束 shader 的蓄力阶段使用同一个值 |

动画：
- 切换模式：页签描边在 120 ms 内淡入；热量条和蓄力条在 150 ms 内交叉淡入淡出。
- 发射：消耗的那格闪白 80 ms 后变空。
- 装填：每格填满时闪一次。
- 过热：进入时整条闪两次（亮 100 / 灭 100 ms）。
- 蓄满：白条以 2 Hz 呼吸，不透明度在 0.85 和 1.0 之间变化。

**光束外观随模式变化**（xi_beam shader 的实例参数，由程序员接入）：
- SHORT：现状（v3.4）。
- CONT：width_m ×0.6，core_energy ×0.8，hold 一直保持到松开射击键；热量越高，halo_color 越往 `#FF6A9A`（偏红）插值。
- CHARGE：width_m 和 core_energy 按 charge 线性插值，从 ×1.0 增到 ×1.8；蓄力光精灵用 nostar，尺寸上限仍按 §10。

## 3. 触控状态（每个可按元素都要实现）

| 状态 | 触发 | 外观（对应精灵） | 时长与曲线 |
|---|---|---|---|
| normal | 默认 | 填充 con_panel，描边 con_line_mid 1.6 px，内框 con_plate | — |
| pressed | 手指按下且仍在命中区内 | 描边**加粗到 3.2 px**、变成 con_line；填充 con_plate_hi；文字 `#F7F7F8` | 进入 0 ms（立即）；手指移出命中区立即回到 normal，**不执行命令** |
| commit 闪光 | 在命中区内松手，命令被执行 | 从 pressed 外观淡回目标状态（normal 或 active） | 160 ms，ease-out cubic |
| active | 当前页、或已开启的开关 | 填充 con_bg_lit，描边 con_line 2.2 px，底边亮条 68×3 px，两侧 `‹ ›` 小箭头 | 进入/退出 120 ms，ease-out |
| disabled | 当前条件下不可用 | 填充 con_bg，描边 con_key_dark 1.2 px，键内三道斜纹，文字 `#6A6D8A` | 无过渡。点按时播放 rejected，不执行命令 |
| rejected | 命令被拒绝（函数返回 false，或键处于 disabled） | 描边变红 `#D10D04` 2.6 px，内框 `#6B1A20` | 闪两次：0–80 ms 亮、80–160 灭、160–240 亮，240–400 ms 线性淡回原状态。同时在 `(960, 862)` 用红字显示原因，保持 1.5 s 后用 300 ms 淡出 |
| muted（仅 ALARM 键） | 静音已开启 | amber 描边 2.4 px、暗琥珀填充 `#2A2618`，扬声器加斜杠，主文字 `MUTED` | 切换时走 commit 闪光（160 ms），随后用 120 ms ease-out 淡入 muted 外观；取消静音按同样方式回到常态 |
| armed（二次确认） | 危险操作第一次点按 | 暗红填充 `#2A1A2C`，红描边，四角红括号，主文字换成 `CONFIRM`，原名称改为副文字 | 角括号 2 Hz 闪烁（亮 250 / 灭 250 ms，阶跃）。3.0 s 内再点一次就执行（走 pressed→commit）；超时或点了别处，用 150 ms 淡回 normal |

- 命中区：六边形功能键 **140×104 px**（矩形或六边形多边形判定都可以）；EXIT 也是 140×104；状态灯不可按。
- 防抖：沿用现有的 180 ms（`xi_touch_console.gd:157–159`）。
- 不用涟漪或缩放动画，只改变线条亮度、描边粗细，以及短促的闪光。

## 4. 按键 → 功能映射（只绑定已有的真实功能）

键位坐标见 `art003_gen.py`：`BOTTOM_X[i]`，`y = 1000`；侧列 `SIDE_X = (66, 1854)`，`SIDE_Y[i] = 230 + 112*i`。

| # | 位置 | 标签 / 副标签 | 调用 | active 条件 | disabled 条件 | rejected 时机 | 确认 | 状态 |
|---|---|---|---|---|---|---|---|---|
| 1–3 | 底排 0–2 | RADAR / SUIT / TERRAIN · `PAGE` | `Settings.set_dash_screen_mode(0/1/2)`（现 `xi_touch_console.gd:130`） | `Settings.effective_dash_screen()==i` | — | — | 否 | 已接入 |
| 4 | 底排 3 | BRIGHT · `100%`/`65%` | 现有亮度切换（`:135`），改为调整整个触屏 `modulate` | 亮度 < 1 时 active | — | — | 否 | 已接入 |
| 5 | 底排 4 | TEXT · `S`/`L` | 现有字号切换（`:136`），改为缩放灯值与键副标签（1.0 / 1.25） | L 时 active | — | — | 否 | 已接入 |
| 6 | 底排 5 | VIEW · `CENTER` | `hud.camera.set_head_look_active(false); hud.camera.head_look = Vector2.ZERO`（`:134`） | 瞬时键，不会 active | — | — | 否 | 已接入 |
| 7 | 底排 6 | RELOAD · `RFL` | `hud.player.reload_rifle()`（`_command`，`:168`） | — | `Game.phase != FIGHT`、暂停、或弹匣已满（`:222`） | 返回 false | 否 | 已接入 |
| 8 | 底排 7 | WEAPON | `hud.player.switch_weapon()`（`:169`） | — | Simulation V0.2 只有步枪（`:223–225`） | 返回 false | 否 | 已接入（当前禁用） |
| 9 | 底排 8 | TARGET · `CYCLE` | `hud.lock.cycle_target()`（与 `player_controller.gd:1692` 同一路径） | — | `hud.lock == null` 或没有可选目标 | 目标没有变化 | 否 | **新绑定** |
| 10 | 底排 9 | FLARE · 剩余数量 | `hud.player.deploy_flares()` | — | 非 FIGHT / 暂停 | 返回 false → 原因“NONE LEFT” | 否（时间紧迫） | **新绑定**；需先把 `player_controller.gd:1676–1690` 的烟雾特效提成公开方法，否则触屏放干扰弹会没有烟雾 |
| 11 | 底排 10 | FORM · 当前形态 | `hud.player.toggle_form()` | — | 非 FIGHT / 暂停 | 返回 false → 原因“COOLDOWN x.xs”或“NO MECHANISM”（同 `:1662–1666`） | 否 | **新绑定**；提示和镜头震动同样需要提成公开方法 |
| 12 | 底排 11 | REPAIR · `N/A` | `_try_repair()` 是私有方法 | — | 一直禁用 | 点按显示“N/A” | 是（接入后会消耗修复包） | **未接入** |
| L1–L6 | 左列 | AP / I-F / RFL / MSL / LOCK / LIVE | 只读：`p.hp`、`p.ifield_hp`、`p.rifle_mag/profile.rifle_magazine`、`p.funnel_count`、`hud.lock.locked`、`get_tree().paused` | LOCK 已锁定时 active；暂停时 LIVE 显示 `PAUSED` | — | — | — | 已接入（数据源同 `:219`） |
| R1–R3 | 右列 | PWR / SNS / DMG · `N/A` | 无底层模型 | — | 一直禁用 | — | — | **未接入**（不伪造） |
| R4 | 右列第 4 格（原空位；键心 x=1820, y=566，命中区 140×104） | ALARM · `SOUND` / `MUTED` | 切换：`AudioServer.set_bus_mute(AudioServer.get_bus_index(Settings.BUS_ALARM), muted)`。只静音 ALARM 总线（锁定、导弹、临界警报和座舱告警语音），视觉告警照常显示 | muted 时显示 `mute_key_muted`，**不是** active 样式 | 无（任何阶段都可按） | — | **否** | **Original**，新功能。存入 `Settings`，跨战斗、跨重启保持（与现有 alarm_volume 同一套持久化机制；架构师 2026-12-04 决定） |
| R6 | 右列底 | EXIT | `set_enabled(false)`（`:142`） | — | — | — | **是** | 已接入 |
| — | 顶部三个梯形 | 页面指示 | 只读：当前页 | 当前页填灰白 | — | — | — | — |
| — | 圆表旁三角键、底部三个小梯形 | 装饰 | 不可按，不画成按键样式 | — | — | — | — | — |

圆表：左边是推力，`player.fm.throttle`，指针角度沿用 `dash_dial_angle()`，数字三位 `%03d`；右边是滚转，`attitude_readout(...)["horizon_roll_deg"]`，数字 `%+.1f`。数字用琥珀色 30 px，中心向下 50 px。

### 4b. 敌人列表（v2，RADAR 页，Original）

用户要求：中控显示已识别敌人的列表，点一下列表项就切换锁定目标；要有选中和锁定两种状态。文件：`console/list/contact_row_{normal,pressed,selected,locked,lost,rejected}.*`；效果见 `mockup_console_1920x1080.png` 的中间区域。

**布局**：RADAR 页把 `CENTER_AREA`（x690 y300 w540 h520）分成左右两半。左半边放雷达，中心 (840, 560)，半径 200。右半边放列表：左上角 (990, 322)，每行 236×72 px，行距 80 px，最多 6 行。超过 6 行时，列表底部中间显示一个 `v`，可以上下拖动滚动；按距离从近到远排序。整行都是命中区（72 px 高，在 15.6 英寸屏上约 13 mm）。

**行内容**（从左到右）：迷你目标标志（与全周天 `target_far` 同一形状，宽 28 px）→ 类型标签 `MS/SFS/UNKNOWN`（14 px，`mk_label`）→ 名称（17 px 粗体，最多 10 个字符，超出截断）→ 右上角距离（18 px，amber，一位小数）+ `km` → 右下角相对方位箭头（指向目标相对机头的方位，0° 朝上）。

| 状态 | 触发 | 外观 | 动画 |
|---|---|---|---|
| normal | 已识别、可选 | 填充 con_panel，描边 con_line_mid 1.4 px | — |
| pressed | 手指按在行上 | 描边 3.2 px con_line，填充 con_plate_hi | 0 ms；移出该行即取消 |
| selected | `lock.target == fb`，尚未锁定 | 填充 con_bg_lit，描边 con_line 2.2 px，标志两侧加迷你 H 括号（取自全周天 `target_selected`） | 进入 120 ms，ease-out |
| locked | `lock.target == fb` 且 `lock.is_locked()` | 暗琥珀填充 `#2A2618`，描边 amber 2.4 px，四角琥珀括号，标志填成 amber 0.35（与全周天 `target_locked` 的琥珀角括号对应） | 从 selected 变为 locked：角括号从外侧 12 px 收拢到位，150 ms，ease-out cubic |
| lost | 目标失去传感器接触，但还在 2 s 保留期内 | 虚线描边 8/6，文字暗灰，距离显示 `--`；**不可选** | 2 s 后行淡出 200 ms，下方各行上移补位 200 ms，ease-out |
| rejected | `select_target()` 返回 false，或点了 lost 行 | 红色描边闪两次（与 §3 的 rejected 相同）；在 (960, 862) 用红字显示 `lock.block_reason()` 的内容 | 同 §3 |

**交互**
- 点 normal 行：调用 `hud.lock.select_target(fb)`（`scripts/combat/lock_on_system.gd:687`，已有，返回 bool）。成功后该行进入 selected；锁定由火控自动完成，完成后变成 locked。不另做“锁定”按钮。
- 点已 selected 或 locked 的行：不做任何操作（防止误触丢失锁定）；边框闪一次（120 ms），表示已收到点击。
- 键盘 Tab 和底排 TARGET 键切换目标时，列表高亮同步变化。
- 数据源：`hud.player.contacts()`（现有接触列表）过滤出敌方，距离用 `global_position.distance_to`，名称用 `display_name`，类型分类与全周天标签相同。刷新与中控页面一致，用 30 Hz；状态变化立即重绘。
- 代码位置：`scripts/ui/xi_touch_console.gd`。按 §5 重排后，在 RADAR 页挂一个列表控件；`_process()` 里更新行数据。全周天旧的 CONTACTS 文字列表随 §2.7 一起删除。

## 5. 代码改动点（程序员实施）

| 改动 | 位置 | 做法 |
|---|---|---|
| 触屏整屏重排 | `scripts/ui/xi_touch_console.gd` `_build()` 第 92–142 行 | 去掉 `HBox/ScrollContainer/VBox`；全屏 `TextureRect` 显示 `console_static.png`；中间区域 `CENTER_AREA` 放现有页面（`AtlasTexture`，第 110–116 行沿用）；按 §4 坐标创建自定义按键控件 |
| 按键样式与状态 | 同文件 `_button()` 第 144–163 行 | 用 `TextureButton` 加六张状态贴图，或自绘控件。实现 §3 状态机（pressed / commit / active / disabled / rejected / armed） |
| 新命令 | 同文件 `_command()` 第 165–169 行 | 增加 `target` / `flare` / `form`，返回 bool 用来驱动 rejected |
| 实时数据 | 同文件 `_process()` 第 218–226 行 | `status.text` 改为写入各状态灯；按 §4 设置 disabled 和 active |
| 中控贴图内配色 | `scripts/ui/cockpit_surface.gd:55–56` `INK`/`FAINT` | 柯西：`INK = #A3A3A6`、`FAINT = #6E7396`；推力条的绿色改成 `amber` |
| 全周天线色 | `scripts/ui/cockpit_panorama.gd:157` | 柯西 ink 改为 `Color("#C8CCDC", 0.55)`；`:259` 的琥珀色箭头改为 `pan_red` |
| 下沿带取代总线 | 同文件 `_equatorial_bus()` 第 230–259 行 | 柯西：改画 `low_band`（照 SVG 点位用 `_symbol`/`_patch` 重画），或贴 PNG 面片 |
| 新增全周天图组 | 同文件 `_build_body()` 第 150–228 行 | 按 §2.2 加入侧盾块、侧刻度尺、侧壁壳片、中心标签；原有的 ±32° 接缝斜片可以删掉 |
| 姿态斜纹 | 同文件 `_build_world_rails()` 第 261–277 行 | 加入地平线斜纹和放射虚线 |
| 目标标记 | `scripts/ui/cockpit_readouts.gd:245`（`_bracket`） | 柯西改画倒三角标记（§2.3）；中文状态字移到中控屏，或只保留距离 |
| 威胁提示 | `scripts/ui/hud.gd:2024 _draw_threat_layer`、`:2444 _draw_off_screen_arrow` | 柯西改用 §2.4 图形（hud.gd 正由程序员修改，合并时注意） |
| 准星颜色 | `scripts/ui/hud.gd:1875 _draw_panorama_reticle` | 柯西不再用 HUD 绿；双准星样式见后续 ART-002 |

## 6. 已知限制

- 色值来自压缩后的流媒体截图，和原片调色之间可能有偏差。
- 全周天元素的角度位置是按竖直视场角 68° 从截图反推的；电影镜头的视场角未知，位置都是 Approximation。
- 原作小字看不清，全部没有复刻：中心标签只画色块，侧盾块上没有字。
- 主屏效果图里的天空和地面是 Blender 里的渐变，不是游戏场景；只用来检查线条风格和可读性。
