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
| `console/mockup_console_1920x1080.png` | 触屏效果图（1:1） |
| `panorama/*.svg` | 全周天图形：`low_band`、`centre_tag`、`side_shield_{left,right}`、`side_scale`、`wall_shell_tile`、`horizon_hatch_{left,right}`、`radial_dashes` |
| `panorama/markers/target_{normal,selected,locked}`、`missile_{detected,tracked}` | 目标与导弹标记 |
| `panorama/threat/threat_{aim,lock,missile,offscreen}` | 威胁提示（Original） |
| `hud/gear_ladder_{3,2,1,H,R}`、`hud/speed_compare`、`hud/gear_speed_group` | 挡位指示与速度对比（Original，屏幕空间，按 4K 像素绘制） |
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
| 目标常态 | target_normal | 倒三角宽 3.2°，**不随距离缩放**（原作远近目标的三角一样大） | 类型标签写在右下：`MS` / `SFS` / `UNKNOWN`（取自真实 `display_name` 分类；没有分类就写 `UNKNOWN`） | Approximation |
| 目标被选中 | target_selected | 同上 + 两个错位三角（偏移 ±0.3°）+ 斜线 | `lock.target == t` 且未锁定 | Approximation |
| 目标已锁定 | target_locked | 再加琥珀色角括号 | `lock.locked` | Original |
| 导弹 | missile_detected | 三个朝内的红色爪形，按 120° 分布，爪尖所在圆半径 1.2°，线宽 4 单位 | 所有已感知的来袭导弹 | **Original** |
| 导弹被跟踪 | missile_tracked | 爪形收拢到半径 0.96°，外加红色虚线圆（半径 2.0°）、`MSL` 和距离（km，一位小数，pan_ink） | 最近的一枚，或拦截选中的那枚 | **Original** |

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

### 2.6 挡位指示与速度对比（Original，第三人称与第一人称共用）

屏幕空间元素，按 3840×2160 像素绘制（PNG 1x = 4K 原尺寸）。它和左侧速度读数组成一组（见 §2.7 的 A 组）。

- **挡位梯**（`hud/gear_ladder_*`）：5 个切角格竖排，从上到下依次是 `3 2 1 H R`，对应 `scripts/simulation/flight_input_adapter.gd` 中 `gear` 的 3…−1（0 = H）。
  - 每格 112×60 px（屏高的 2.8%），间距 74 px，整列高 356 px（16.5%）。
  - 常态格：描边 pan_ink，2.5 px，不透明度 0.35；字母 34 px，不透明度 0.45。
  - 当前挡：描边 4 px、填充 pan_shell 0.55、字母 42 px 粗体，左侧加一个 `>` 指针。颜色：1/2/3 挡用 pan_ink，**H 挡用 amber `#D6B055`，R 挡用 pan_red `#C2453C`**。
  - 右侧有一条 2.5 px 竖线，把挡位梯和速度对比带分开。
- **速度对比带**（`hud/speed_compare`）：竖向刻度 340 px，11 格。
  - 实际速度：实心三角指针，pan_ink 0.95。
  - 目标速度（当前挡的指令速度）：amber 空心方括号 + `TGT`。
  - 两者之间画 amber 0.35 的 6 px 竖条，表示差距。
  - 量程是 0 到当前挡的最高速度；R 挡量程是 0 到倒车最高速度，方括号改用 pan_red。
  - 只有在 |目标 − 实际| > 量程的 3% 时才显示方括号和差距条，用 200 ms 淡入或淡出；速度追上后只剩实际速度指针。
- **换挡动画**：
  - `>` 指针和高亮框从旧挡位滑到新挡位：140 ms，ease-out cubic。
  - 新格描边 6→4 px，不透明度 1.0→0.95：180 ms，ease-out。
  - 旧格淡回常态：100 ms，线性。
  - 换到 R 挡时，R 格额外闪一次：0–90 ms 亮、90–180 ms 灭、180 ms 后保持常亮。
  - 速度量程变化时，指针和方括号用 200 ms ease-out 平滑移到新位置，不要跳变。
- 换挡快于动画时长（连按）：直接从当前插值位置开始新的动画，不排队。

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
| A 速度/挡位 | `SPD` 标签 + 速度数值（km/h，4 位）+ 挡位梯 + 速度对比带 | 数值右对齐于 x=8.5%W、y=50%H；挡位梯中心 x=11.0%W；对比带 x=12.6%W | 数值 64 px（3.0%H）、字重 500、不透明度 0.85；`SPD` 22 px、0.55，放在数值上方；冲刺时数值下方加 2.5 px 细线，长度按冲刺能量 0–100% 变化，颜色 amber | `cockpit_readouts.gd:80 speed()` | Original |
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
