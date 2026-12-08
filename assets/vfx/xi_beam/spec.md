# ART-004 柯西光束步枪特效规格

美术师｜2026-12-05｜基准：第二部《喀耳刻的魔女》｜用户反馈：`docs/issue/make_xi_better.md`（“现在就是个圆柱”“光束飞得没有机体快”“点射时枪口先发光再发射”）

## 0. 文件

| 文件 | 内容 |
|---|---|
| `xi_beam.gdshader` | 光束本体 shader 草案。**没有在 Godot 中验证过**，由美术师编写，没有运行引擎 |
| `beam_profile_ramp.png` | 光束横截面渐变（256×4）：x=0 是中心，x=255 是边缘。白粉色芯 + 三档硬边品红外晕。shader 里也内置了同样的算法，这张图用于调色参考或替换 |
| `muzzle_flare.png` | 枪口蓄力和闪光精灵（256²，四芒星 + 径向渐变）。只用于第三人称、枪口与镜头 ≥ 60 m |
| `muzzle_flare_nostar.png` | 同一张贴图去掉四芒星（按半径取角向中位数，径向亮度不变）。用于第一人称、蓄力光，以及第三人称枪口与镜头 < 60 m |
| `impact_flash.png`、`impact_ring.png` | 命中闪光和冲击环精灵（256²） |
| `mockup_xi_beam_phases.png` | 效果图：蓄力 / 强光 / 余辉三个阶段（Blender 渲染，第三人称、距离约 900 m） |
| `_src/beam_mockup.py` | Blender 效果图脚本（场景 `ART004_Beam` 在 `assets/ui/simulation/_src/art003_mockup.blend` 中） |

## 1. 参考与状态

| 阶段 | 依据 | 状态 |
|---|---|---|
| 光束颜色 | 飞行物标志.jpg 右侧的粉色光束：芯 `#FEB8FE`（取 L>200 像素的均值），外晕 `#DC8EE6`，边缘饱和品红；硬边、没有拖尾，一整条贯通 | Approximation。**这一帧里的光束是否就是柯西的步枪，无法从截图确认**；《闪光的哈萨维》里联邦军光束都是这种粉色系 |
| 光束粗细和形态 | 同上：近乎等宽的长柱，芯和外晕之间是分阶的硬边（赛璐璐风格） | Approximation |
| 枪口蓄力和闪光 | 截图里没有 | **Original**（用户要求“枪口先发光再发射”） |
| “瞬时到达 + 余辉” | 用户要求“光速”；电影里光束是整条同时出现的 | Approximation（形态）/ Original（时序数值） |
| 命中 | 飞行物标志.jpg 右下：白黄色大闪光 `#FDFDEA`，外缘偏橙 | Approximation |

## 2. 时序总览（每一发）

```
 t=0          70ms        180ms                     560ms
 |--- 蓄力 ---|-- 强光 ---|-------- 余辉 ----------|
 扣扳机        光束出现     芯消失、外晕变宽并淡出      结束
               柯西逻辑弹改为近乎瞬时（V2-10），命中特效与光束出现在同一帧
```

- **蓄力 70 ms**：逻辑弹同步推迟 70 ms，在蓄力结束那一刻取枪口快照再发射（架构师 2026-12-05 决定）。
- 连射时，第 2 发起每发都要蓄力 70 ms；射速上限不变。

## 3. 各阶段参数

颜色用 hex 表示，HDR 强度是 shader 或材质的能量倍数（unshaded + 加法混合）。

### 3.1 蓄力（0–70 ms）· Original
- 枪口精灵 `muzzle_flare.png`，始终朝向镜头，中心对准真实枪口（`_muzzle_local`）。
- 尺寸：直径 0.6 m → 2.6 m，按 ease-in quad 变大。
- 颜色：`#FFE8FF`，能量 2 → 4；四芒星以 180°/s 旋转。
- 结束瞬间（70 ms）进入闪光：直径 9 m，能量 6，然后在 80 ms 内按 ease-out cubic 缩到 0。
- 加一盏 OmniLight：颜色 `#F04CD8`，能量 0 → 3，范围 25 m，跟随枪口；在强光阶段结束时熄灭。

### 3.2 光束本体·强光（70–180 ms，时长 110 ms）
- 网格：**1 个 QuadMesh 面片**，在 shader 里绕光束轴向镜头对齐，取代 16 段的 CylinderMesh。它从任何角度看都是带硬边的“光柱”，不会再像实心圆柱。
- 起点：真实枪口。强光阶段**每帧都跟随枪口当前位置**（只跟位置，方向保持开火瞬间的值），所以机体高速飞行时光束不会落到机体后方。
- 终点：沿开火方向做一次**只用于表现的射线检测**（`PhysicsRayQueryParameters3D`，和逻辑弹道的掩码相同），长度取命中点距离或 `traj_range_m`，上限 3000 m。光束在**第 1 帧就贯通全长**，表示“近乎光速”。
- 外晕直径 `width_m` = 4.4 m（现在的 `BEAM_VIS_RADIUS` 是 1.6 m，即直径 3.2 m；略加粗以接近电影）；芯直径为外晕的 25%，约 1.1 m。
- 颜色：芯 `#FFE8FF`，能量 8；外晕 `#F04CD8`，能量 3，分三档硬边（亮度 1.0 / 0.62 / 0.30）。
- 前端在 6 m 内收尖；根部 1.5 m 渐入。
- `size_mul` 和 `set_beam_visual_width()` 继续生效：乘到 `width_m` 上。

### 3.3 余辉（180–560 ms，时长 380 ms）
- 光束从这一刻起**固定在世界中**（不再跟随枪口），留下电离残痕。
- 芯宽：25% → 0，按 (1−k)² 收缩（k 为余辉进度 0–1），芯先消失。
- 外晕宽：×1.0 → ×1.6，ease-out cubic。
- 整体亮度：1 → 0，ease-out cubic。
- 只在余辉阶段加 ±15% 的闪烁（沿光束滚动的正弦，速度 40），不使用贴图。
- 效果图的第 3 格是余辉中段（约 260 ms）。

### 3.4 命中（在逻辑弹丸真正命中时触发）
- 闪光精灵 `impact_flash.png`：直径 8 m → 110 m，160 ms，ease-out；能量 6 → 0。颜色由贴图提供（中心 `#FDFDEA` → 边缘 `#FFB060`）。
- 冲击环 `impact_ring.png`：直径 20 m → 200 m，300 ms，ease-out；不透明度 0.7 → 0。
- 保留现有的 OmniLight，颜色改为 `#FFD8F0`，能量 6，0.20 s 内熄灭（`fx.gd:299–306`）。
- 保留现有溅射粒子，数量从 48 降到 24，颜色渐变不变；I 力场偏转时沿用现有逻辑，不另做。
- 距离补偿：闪光和冲击环的尺寸 × `clamp(dist/400, 0.6, 2.5)`，保证远处命中也能看到。

## 4. 只作用于柯西

`Projectile` 由所有机体共用。新外观按射手判断：`shooter_unit.profile.id in [SuitProfile.Id.XI, SuitProfile.Id.XI_FINAL]`（与 `xi_cinema_cockpit.gd:23 supports()` 同一判断）。判断为真时走新路径；其他机体继续用现有的 `_beam_mesh` 和 `fx.beam_impact()`，不做任何改动。

## 5. 性能

- 每发光束：1 个面片（光束）+ 1 个精灵（枪口）+ 1 盏短命光源；命中时再加 2 个精灵 + 1 盏光源 + 24 个粒子。
- 用一份共享的 `ShaderMaterial`；每发的变量（`age / length_m / width_m / hold / fade`）用 **instance uniform** 传入，不复制材质。这与 `projectile.gd` 现有“材质缓存、不逐发 duplicate”的约定一致。
- 枪口光源最多同时 2 盏；超出时只放精灵、不放光源。命中光源受现有 `transient_fx_budget` 约束。
- 余辉结束（560 ms）后立即释放面片。光束面片和逻辑弹丸的生命周期**互相独立**。

## 6. 代码接入点（程序员实施，美术师没有改代码）

| # | 位置 | 改动 |
|---|---|---|
| 1 | `scripts/flight/flight_body.gd:4437 fire_beam()` | 柯西：扳机按下后先播放 70 ms 蓄力（3.1），再调用 `Projectile.beam()`。要不要推迟逻辑弹，由程序员决定（见 §2） |
| 2 | `scripts/combat/projectile.gd:260 beam()` / `spawn()` | 按 §4 判断射手；柯西不再实例化 `_beam_mesh`，改为创建一个独立的表现节点 `XiBeamVisual`（QuadMesh + `xi_beam.gdshader`），把枪口节点和开火方向传给它 |
| 3 | 新文件（建议放在 `scripts/combat/xi_beam_visual.gd`，归程序员） | 负责：表现用射线检测求终点；强光阶段每帧把位置同步到枪口；推进 `age`；560 ms 后 `queue_free()`；不参与任何判定 |
| 4 | `scripts/combat/projectile.gd:281 set_beam_visual_width()` | 柯西：改为设置 `XiBeamVisual` 的 `width_m` 倍率 |
| 5 | `scripts/world/fx.gd:291 beam_impact()` | 增加一个柯西变体（或参数），按 3.4 换贴图和光色、粒子减半；其他机体保持原样 |
| 6 | `scripts/combat/projectile.gd:54 BEAM_COLOR` | 不改（其他机体还在用）；柯西的颜色写在 shader 的 uniform 里 |

## 7. 已知限制和待定

- shader 没有在 Godot 中验证过：`POSITION` 的写法、`instance uniform` 的数量上限（每个材质 16 个）、加法混合下与雾和后处理的叠加，都要程序员首次接入时确认。
- 效果图用 Blender 的 Standard 视图变换渲染；游戏里有 ACES 和 bloom，亮度和饱和度会有差别。接入后请截发射帧、飞行中、命中三张图，我再对照调色。
- 柯西步枪的逻辑弹在 V2-10 改为近乎瞬时（同一 tick 内全射程射线判定，或用极高速度，由程序员实现），所以命中闪光与光束同帧出现，不再有两段飞行的时间差。表现用的射线检测可以直接复用逻辑射线的结果。

## 8. 第一轮实机复核（v2b，2026-12-05）— 光束本体参数已被 §9 v3 取代，闪光/冲击环仍有效

对照材料：`work/xi_testbed/v2b_beam_{charge,fire,hit,afterglow,side}.png` 和飞行物标志.jpg 的光束；对比图在 `work/art/game_beam_grid.png`、`g_side_zoom.png`。

| 问题（实机） | 电影 | 原因判断 |
|---|---|---|
| 700 m 侧视时，芯断成一串白点，外晕很细 | 粗而连续的粉白光柱 | 芯 1.1 m 在远处不到 2 px，出现亚像素锯齿；外晕没有最小像素宽度 |
| 外晕偏暗紫（约 `#A040A8`） | 亮粉 `#F0A8F0`～`#FEB8FE` | ACES 色调映射压暗、压饱和了 `#F04CD8` 和能量 3 |
| 蓄力截图里看不到枪口光 | — | 精灵太小，并且被自己的前臂和枪身挡住 |
| 命中只有一圈细橙环 | 白黄色大闪光 | 闪光精灵没有停在峰值就开始衰减；冲击环过于清晰 |
| 余辉截图里看不到 | — | ease-out cubic 衰减太快，ACES 下暗部被压掉 |

**改动参数（程序员同步；shader 草案中已用 `v2b` 注释标出）**

| 参数 | 原值 | 新值 | 位置 |
|---|---|---|---|
| `halo_color` | `#F04CD8` | `#FF7AE6` | shader uniform |
| `core_energy` | 8 | 12 | shader uniform |
| `halo_energy` | 3 | 5 | shader uniform |
| 外晕三档亮度 | 1.0 / 0.62 / 0.30 | 1.0 / 0.7 / 0.4 | fragment `mix(0.4, 1.0, halo)` |
| `min_core_px`（新增） | — | 3 px | 芯在屏幕上的最小宽度 |
| `min_halo_px`（新增） | — | 9 px | 外晕在屏幕上的最小宽度 |
| `fade`（余辉时长） | 0.38 s | 0.45 s | instance uniform |
| 余辉亮度曲线 | 1 − ease-out cubic | (1 − k)^1.5 | vertex `v_fade` |
| 蓄力精灵最大直径 | 2.6 m | 5.0 m | §3.1 |
| 蓄力精灵能量 | 2 → 4 | 3 → 8 | §3.1 |
| 蓄力精灵位置 | 枪口 | 沿枪管向前偏 1.5 m；`render_priority` +1；`no_depth_test` **只在蓄力 70 ms 内**打开，避免被自己的手臂遮住 | §3.1 |
| 发射闪光 | 9 m，能量 6 | 12 m，能量 9 | §3.1 |
| 命中闪光 | 8 → 110 m，160 ms 衰减 | 8 → 110 m 用 40 ms 长到峰值，**在峰值保持 40 ms**，再用 160 ms ease-out 衰减；能量 6 → 9 | §3.4 |
| 冲击环 | 不透明度 0.7，橙 `#FFBE78` | 不透明度 0.45，颜色改为 `#FFE0F0`（偏粉白）；贴图边缘更软（换成 `impact_ring.png` v2b，模糊加大） | §3.4 |

调完后请程序员按同样的机位重拍 5 张，我再做一轮对照。


## 9. 光束本体 v3（2026-12-05，用户反馈“2D 平面感重、边缘硬”）

参考：剧照 `射击敌人准星和光束.png` 中的绿色光束（Verified 观感：白热核心 → 饱和色带 → 柔和暗尾，没有硬边）。**以 `xi_beam.gdshader` 现状为准，§8 表里光束本体相关的数值（halo 颜色、core/halo 能量、cel 分档）已作废，不要改回。**

| 参数 | v2b | v3 |
|---|---|---|
| 横截面 | 3 档 cel 光晕 + 0.92–1.0 硬截断 | 核心高斯 `exp(-d²/core²·1.5)`，光晕高斯 `exp(-d²·8)` + 0.35·`exp(-3.5d)` 外层泛光 |
| quad 宽度 | 光晕直径 | ×`glow_spread` 2.4（给衰减留空间） |
| core_frac | 0.25 | 0.45 |
| core_energy / halo_energy | 12 / 5 | 5 / 2（之前会被削顶成一块实心白条） |
| halo_color | `#FF7AE6` | `#FF4DD9`（饱和度更高，色带才能显出来） |

状态：Approximation。目前只在离线预览中对照过（`work/art/cmp_beam_try.png`，不入库），等实机重拍（近距离和 700 m 各一张）后再做复核。

### 9.1 实机复核 v3 → v3.1（2026-12-05，截图 work/xi_testbed/v2b_beam_side_zoom.png，150 m）

实测横截面（1440p，x=1500 处）：白芯约 12 px，饱和粉带只有约 8 px，约 25 px 内就降到黑。影片绿色光束的色带比芯宽，外层还有很长的淡泛光尾，所以层次显得弱。修改：

| 参数 | v3 | v3.1 |
|---|---|---|
| glow_spread | 2.4 | 3.5 |
| glow_tight | 8 | 12（色带绝对宽度约 ×1.3） |
| bloom 项 | 0.35·exp(-3.5d) | 0.5·exp(-2.5d) |
| halo_energy | 2.0 | 2.6 |

core 的绝对宽度和能量不变。

**蓄力光和闪光精灵：** 用 modulate 按比例代替能量可以接受，前提是精灵材质为 unshaded + blend_add，且 modulate 允许超过 1（HDR，会进入 ACES）。蓄力光不明显，主要原因是尺寸，不是亮度：请在 70 ms 内让 scale 从 0.3 线性增大到 1.0，同时 modulate 从 ×1 增大到 ×3；最后 15 ms 再叠一次 ×1.3 的闪烁。如果精灵不是 additive，请先改成 additive。

### 9.2 v3.1 实机复核 → v3.2（2026-12-05，work/xi_testbed/v2b_beam_side_zoom.png 重拍）

层次已经出来了：150 m 实测白芯约 16 px，饱和色带每侧约 20 px，用户反馈的平面感基本解决。剩下两个问题：
- 外缘仍有截断：亮度在 8 px 内从 174 掉到 37。原因是外层泛光到 quad 边界时仍然很亮，被 smoothstep 切掉。v3.2 去掉这个 smoothstep，改为让泛光乘以 (1-d)²，在边界处正好降到 0。
- 颜色是均匀的品红。剧照 `放大对象特效` 中，光束从白芯到粉色，最外缘偏蓝紫。v3.2 新增 `bloom_color` `#9E80FF`，只作用于外层泛光。
以 shader 现状为准，程序员直接重跑即可。

## 10. 近距离开火与命中的屏幕尺寸（2026-12-05，复核 work/xi_testbed/v2_notify_stack.png）

**问题来源**（读代码确认）：
- 粉色大光环：本目录的 `impact_ring.png`，直径 20 → 200 m，在 100 m 处几乎盖满屏幕。
- 白色放射长线：不是光束精灵，而是 `scripts/world/fx.gd` 中 `beam_impact()` 和 `hit_spark()` 的拉丝火花粒子（`particle_flag_align_y`，最多 48 颗，速度 42 m/s）。近距离时这些粒子从镜头旁飞过，被拉成穿屏长线。

**电影依据**：剧照 `放大对象特效` 和 `射击敌人准星和光束` 都是近距离的光束画面：只有一根宽而柔和的白粉光柱，外面带辉光，**没有星芒射线，也没有扩散的大光环**。手头没有近距离枪口特写的剧照，所以枪口效果为 Approximation，以后找到对应帧再核实。

**屏幕尺寸上限**（屏高的比例；程序员已加的 12% 总上限保留，下面是更细的值）：

| 元素 | 正常 | 近距离（与镜头 < 60 m） |
|---|---|---|
| 枪口闪光 muzzle_flare | ≤ 6% | ≤ 4%，并在 60 → 20 m 之间线性淡出到 0.3 |
| 枪口四芒星 | 只在第一人称和远景出现，射线长度 ≤ 闪光直径的 1.5 倍 | **关闭**（电影近景没有） |
| 蓄力光 | ≤ 4%，中心对准枪口 | 同左 |
| 命中闪光 impact_flash | ≤ 12% | 命中点与镜头 < 150 m 时 ≤ 8% |
| 冲击环 impact_ring | ≤ 10% | 命中点与镜头 < 150 m 时**不显示**（近处看起来就是一块盖住画面的粉色圈） |
| 拉丝火花（fx.gd） | 保持现状 | 命中点与镜头 < 150 m 时，粒子数 ×0.3，速度 ×0.5，单根拉丝在屏幕上的长度 ≤ 屏高的 5%；不要穿过镜头 |

蓄力光复核（v2b_beam_charge.png）：现在能看见了，但它是一个围住整台机体的大粉圈（约屏高 40%），中心在机体中部，不在枪口。请改为以枪口为中心，按上表 ≤ 4%。

### 10.1 第一人称与弹道尾迹（2026-12-05，复核 work/xi_testbed/v2_fire_1p.png、v2b_beam_hit.png）

**① 第一人称光束近段（粉色楔形）**
- 原因：v3.1 把 quad 宽度改为 ×3.5 后，离镜头几米处的光束投影宽度约为屏高的 25%，形成楔形。
- shader v3.3 新增 `max_width_frac = 0.10`：任何位置绘制宽度不超过屏高 10%（白芯会相应收窄，但不会消失）。重跑即可，不需要改代码。
- 淡入距离（代码通过 `root_fade_m` 按视角设置）：第一人称 **0 → 25 m**，从 0 线性增到满亮度，替换程序员的默认值 0–15 m；第三人称 **0 → 4 m**。
- 颜色：剧照 `放大对象特效` 的近段光束是白粉色，而且很亮，所以近段只需要限宽和淡入，不额外减饱和。

**② 枪口光球**
- 12% 太大。第一人称截图里它是一个约 11% 屏高的实心白球，像太阳，还挡住了准星。
- 新上限：第三人称 ≤ 6%（同 §10）；第一人称 ≤ **3%**，modulate ×0.5，不显示四芒星。电影的驾驶舱视角看不到枪口，所以第一人称只需要一点余光。总上限也从 12% 下调到 8%。
- 第三人称命中截图（v2b_beam_hit）：枪口旁边的粉色竖条是枪口近段光束，已被 max_width_frac 覆盖，没有其他问题。

**③ 曳光、导弹尾迹（来源由程序员确认，以下是美术规格）**
- **导弹**（电影依据 `导弹来袭.jpg`，Verified 观感）：弹体是发光白球，约屏高 3.7%（1080p 下约 40 px）。中心有一个暗点，外圈是一圈锯齿状火焰冠，颜色 `#FFFFF0` → 边缘暖白。尾迹是**极细的淡灰色曲线**（1080p 下 1–2 px，不透明度约 0.4，颜色 `#C8C8D0`），可以很长，但**不是宽楔形**，也没有烟团。
- 所以 notify_stack 里满屏的灰色楔形如果是导弹尾迹，应改为细线：屏幕宽度上限 2 px@1080，从近到远线性衰减，离镜头 30 m 内不绘制。
- **火神炮曳光**：手头没有电影依据（Pending）。暂定（Original）为短亮线，长度 ≤ 屏高 4%，宽 ≤ 2 px@1080，颜色 `#FFE6A0`，离镜头 20 m 内不绘制。
- **敌弹**：同为 Pending；暂按火神炮的规格，颜色改为偏绿 `#C8FF9A`，与我方区分（Original）。

### 10.2 D1-r2 复核（2026-12-05，work/xi_testbed/ 10:36 截图）

**星芒贴图**：新增 `muzzle_flare_nostar.png`，用法见 §0 文件表。第一人称、蓄力光、近距离一律用 nostar 版。

| 截图 | 结论 |
|---|---|
| v2_fire_1p | 近段楔形已消失，变成细粉线，通过。**新问题**：准星上那个约 8% 屏高的白色实心圆盘，是 900 m 处的命中闪光，挡住了准星。第一人称下 impact_flash ≤ **5%** 屏高，modulate ×0.6；准星（HUD）必须始终画在它上面。枪口处的小四芒星改用 nostar。 |
| v2b_beam_side_zoom | 横截面平滑：白芯 → 粉带 → 柔和暗尾，边缘不再截断（v3.2 生效）。芯与可见宽度之比约 35%（影片约 40%），通过。总宽约 350 px@1440，超过 10% 上限；如果这张是放大约 2.5 倍的数码裁切，那么实际约 140 px，符合上限。**请程序员确认 side_zoom 是否为裁切放大**；如果不是，说明 max_width_frac 没有生效，需要查原因。 |
| v2_notify_stack | 灰色楔形已经没有了。剩下的满屏白色细长线（导弹粒子柱）按 §10.1 处理：≤ 2 px@1080，镜头 30 m 内不绘制，并随距离衰减。在这些线收掉之前，这张图不算通过。 |

### 10.3 D1-r3 复核（2026-12-05，10:56 截图）

| 截图 | 结论 |
|---|---|
| v2_notify_stack | **通过**。导弹尾迹变成淡细线，随距离衰减，不再满屏。剩下的几条远处淡弧可以接受。 |
| v2_fire_1p | **通过**。命中闪光约 6% 屏高（包含后处理辉光），准星清楚地画在上面；枪口不再有四芒星。 |

**side_zoom 宽度超限（17.7%H，上限 10%）的推测**：shader 的上限不受分辨率影响（`m_per_px × VIEWPORT_SIZE.y = 2·dist / P11`，视口尺寸会抵消），所以拉伸设置不应该造成超限。更可能的原因是**环境 Glow 后处理**：`map_def.gd:770` 设置了 glow_bloom 0.025、glow_hdr_threshold 1.35，而光束白芯能量 5、色带 2.6，都远高于阈值，Glow 会把光晕扩散到 quad 以外。
建议的对照实验：同一机位只关闭 `environment.glow_enabled` 拍一张。
- 如果宽度回到约 10%：说明光束本身没有问题。把 core_energy 降到 3.5，或者接受 Glow 带来的额外辉光（它其实更接近影片的泛光）。
- 如果宽度仍然超限：再查 shader。
max_width_frac 改为 0.05 的实验也有用：如果可见宽度不减半，同样说明超出的部分来自后处理。

### 10.4 光束宽度上限修正 v3.4（2026-12-05）

诊断截图（work/xi_testbed/diag_*.png）：原样 22.2%H，frac 设为 0.05 时 11.4%H，关闭 Glow 无变化（这个场景本来就没开）。结论是上限在起作用，但实际宽度约为理论值的 2.2 倍。
**原因**：旧公式 `m_per_px = 2·dist / (P11·H)` 中的 dist 是到镜头的直线距离，而正确的量是视深 z。fov 75°、16:9 时画面边缘偏离光轴约 55°，dist/z ≈ 1.8–2.2，所以“每像素多少米”被高估，上限也随之放宽。§10.3 推测的 Glow 原因被排除。
**修正**（按架构师建议）：把 `p_axis` 和 `p_axis + side·1 m` 都投影到 NDC，用两点之间的屏幕距离算出每米占屏高的比例 `h_per_m`。width 上限为 `max_width_frac / h_per_m`；min_halo_px / min_core_px 也改用这个比例换算。不再依赖 P11 和距离的假设。
验证目标：同一机位原样 ≈ 10%H，frac 0.05 时 ≈ 5%H。

### 10.5 v3.5 charge width cap (2026-12-05)
Freeze frame `work/xi_testbed/d7_charge_full_beam_3p.png` (150 m, across the view): with the v3.4 cap a full-charge shot (width ×2.5) read the same as a normal shot, because both hit `max_width_frac`. New uniforms: `base_width_m` 4.4 (= xi_beam.gd WIDTH) and `charge_cap_mult` 1.6. The cap becomes `max_width_frac × clamp(width_m / base_width_m, 1, 1.6)`, so a full charge may reach 16% H. Normal shots are unchanged. Status: Original.

### 10.6 E4 / E11 review (美术师, 2026-12-07)
Compared: `work/beam_shape/e4b_1p_hit.png` and `e11_side150_x1.0/x2.5.png` against the film still 射击敌人准星和光束 (comparison `work/art/cmp_e4_row1.png`, `cmp_e11_row.png`).
- E4 shape: passes. No kink along the beam, and the tail now fades out softly instead of cutting off hard.
- E11 charge: passes. At 150 m the full-charge shot is visibly about 2.5× the normal width: white core, pink band and blue-violet edge all scale up together, with no hard strip edge.
- Gap to the film (not changed): in the film the first-person beam is brightest and widest at the end nearest the viewer (about 12% H at the screen edge). In-game the first-person near end is dimmed by `root_fade_m` = 25 m (set by xi_beam.gd), so the beam appears to start mid-screen and has less presence. Suggestion for the programmer: lower first-person root_fade_m to about 8 m, then compare again. Shader parameters unchanged in this round.

## R7-F 绿色光束（2026-12-08，用户："柯西高达的光束是绿色的"）
取代上文所有粉色 / 品红 / 蓝紫色值（v3.2 的 `bloom_color #9E80FF` 依据的「放大对象特效」剧照不是柯西开火画面）。

影片依据：`assets/arts/visual/射击敌人准星和光束.png`（本地剧照，B 站转载截图；**时间码未记录 —— Pending**，需在本地影片里补查）。
光束横截面取样（x = 1500 列，从中心向外）：`#FEFEFE`（焰心，削顶白）→ `#BDFBE6` → `#7EFCAF` → `#59F689` → `#4FF27B` → `#32DB5D`（饱和绿外晕）→ `#149F38` → `#0F6931`（深绿泛光边缘）。

| 部位 | 旧值 | R7-F | 位置 |
|---|---|---|---|
| core_color | `#FFE8FF` | `#E8FFED`（白偏薄荷，影片焰心削顶后的边缘色） | xi_beam.gdshader |
| halo_color | `#FF4DD9` | `#38F266`（取 #4FF27B–#32DB5D，略提饱和，避免被白芯吞掉） | 同上 |
| bloom_color | `#9E80FF` | `#149E45`（#149F38 → #0F6931） | 同上 |
| 蓄力光束 | 同一 shader | 同上（不另设色） | — |
| 枪口闪光 `muzzle_flare(_nostar).png`、命中环 `impact_ring.png` | 粉 / 淡紫边 | 色相旋转到绿（ImageMagick `-modulate 100,160,8` 再 `100,130,78`） | assets/vfx/xi_beam/ |
| 命中闪光 `impact_flash.png` | 奶白 | 淡绿（`-modulate 100,220,139`） | 同上 |
| 命中环 RING_COLOR | `#FFE0F0` | **`#8CFFA6`**（交程序员改 xi_beam.gd:14） | scripts/simulation/xi_beam.gd |
| 武器块 MAG / 模式条 | `#FF9AE8` | `#7DF29A` | scripts/ui/xi_weapon_block.gd |
| 军刀刀身 | 外刃 = 主色、芯 = 主色→白 0.72，两层加法叠加后削顶成白 | 柯西：芯只向白混 0.15，两层颜色 ×0.55（unshaded 材质只吃颜色不吃 emission energy）—— `FX.beam_blade_pair(front, rear, tint, FX.SABER_XI_CORE_WHITE, FX.SABER_XI_ENERGY)`；其他机体用默认参数，外观不变 | scripts/world/fx.gd（调用点 flight_body.gd:5557 归程序员） |

证据：`work/art/r7f_compare_sheet.png`（影片 / 1P 光束 / 1P 蓄力 / 3P 光束 / 军刀 旧 vs 柯西）；测试 `tests/test_ui_r7f_sim.gd`。
