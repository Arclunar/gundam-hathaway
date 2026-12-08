# R4 导弹参考（2026-12-07，美术师）

影片截图只留本地（`assets/arts/visual/`、`work/`，gitignored），不进仓库。

## 影片
- `assets/arts/visual/导弹来袭.jpg`（本地剧照，时间码未记录 —— Pending）：来袭导弹在画面里是**扁平白色锯齿圆角三角光团**，
  中心有深灰圆芯（约光团宽 22%），外圈暖白柔光；尾迹是 1–2 px 细灰线。1080p 下光团约 3.7 %H。
  弹体本身在影片里看不清 —— 弹体几何全部是 Approximation。
- 本地裁切：`work/art/_film_msl.png`。

## 网络资料（R4-1 复查，仅文字描述，未下载图片）
### 柯西浮游导弹（Funnel Missile）
- 外形：**两个圆锥相接、中间为细腰**（独鈷杵状）。出处：
  - ニコニコ大百科「Ξガンダム」：円錐を二つ繋ぎ合せた独鈷杵のような形状，为 G Generation F 参战时新绘的设计。https://dic.nicovideo.jp/a/%CE%9E%E3%82%AC%E3%83%B3%E3%83%80%E3%83%A0
  - HGUC「ΞガンダムVSペーネロペー ファンネル・ミサイル エフェクトセット」立体件（官方立体物，最可靠）：两机导弹**形状相同**，Ξ 用灰色、佩涅罗佩用深灰；**中间细腰部 Ξ 涂红、佩涅罗佩涂蓝**。https://gundamsblog.net/%E3%82%AC%E3%83%B3%E3%83%97%E3%83%A9/hguc-%CE%BE%E3%82%AC%E3%83%B3%E3%83%80%E3%83%A0vs%E3%83%9A%E3%83%BC%E3%83%8D%E3%83%AD%E3%83%9A%E3%83%BC-%E3%83%95%E3%82%A1%E3%83%B3%E3%83%8D%E3%83%AB%E3%83%BB%E3%83%9F%E3%82%B5%E3%82%A4%E3%83%AB
  - ピクシブ百科事典：漏斗状（三角錐），部分作品为两个漏斗相接。https://dic.pixiv.net/a/%E3%83%95%E3%82%A1%E3%83%B3%E3%83%8D%E3%83%AB%E3%83%9F%E3%82%B5%E3%82%A4%E3%83%AB
  - 小说版设定画中**不存在**浮游导弹（同 pixiv 条目）。
- 装填位置：**后裙甲（リアスカート）内侧 10 发**（Wikipedia 日文「閃光のハサウェイの登場兵器」、ニコニコ大百科）；剧场版另设定**盾牌前端背面武器舱**亦曾装载。https://ja.wikipedia.org/wiki/%E6%A9%9F%E5%8B%95%E6%88%A6%E5%A3%AB%E3%82%AC%E3%83%B3%E3%83%80%E3%83%A0_%E9%96%83%E5%85%89%E3%81%AE%E3%83%8F%E3%82%B5%E3%82%A6%E3%82%A7%E3%82%A4%E3%81%AE%E7%99%BB%E5%A0%B4%E5%85%B5%E5%99%A8
- 发射姿态：剧场版以前的游戏（含机战）是"射出后停顿一次再飞向目标"；**剧场版按普通导弹方式直接发射**（pixiv 条目）。游戏现有 `deploy_time 0.55 s` 的弹出段与剧场版不符 —— 是否取消交架构师决定。
- 其他：HGUC 套件每机 12 枚导弹件 + 透明发射特效件（https://www.gunjap.net/site/?p=395398 ，https://www.dalong.net/reviews/hg/h238s/h238s_p_e.htm ）。
- 英文旁证：https://gundam.fandom.com/wiki/RX-105_%CE%9E_Gundam_(HF) ，https://mechabay.com/rx-105-xi-gundam ，https://en.namu.wiki/w/%ED%81%AC%EC%8B%9C%20%EA%B1%B4%EB%8B%B4

### 普通导弹（古斯塔夫 / 联邦）
- 剧场版古斯塔夫·卡尔（FD-03-00）武装：光束步枪、火箭筒、光束军刀×2、头部火神炮、左前臂 2 连装榴弹发射器 —— **没有导弹**（https://en.namu.wiki/w/%EA%B5%AC%EC%8A%A4%ED%83%80%ED%94%84%20%EC%B9%BC ，https://mechabay.com/fd-03-00-gustav-karl-type-00 ）。小说版列有"missile launcher"但无图（http://www.gearsonline.net/series/gundam/hathaway/gustav/ ）。
- 游戏里古斯塔夫发射导弹是玩法设定，所以普通导弹为 **Original**：按 UC 联邦机械语言（八棱面弹体、棱面卵形头锥、环形尾翼、古斯塔夫蓝灰配色）设计，刻意不做成现代地球导弹（无 AIM 式十字尾翼）。

## 资产与状态（R4-1）
| 资产 | 规格 | 状态 |
|---|---|---|
| `assets/models/missiles/xi_funnel_missile.glb` | 6.0 m，4356 tris；双锥细腰，红色握环+3 道肋环，导引头窗，倒角集环，面板缝/维护口/铆点/标识，4 个姿态喷口，4 片带翼型的低矮整流条，喷管内壁+喉部发光 | Approximation（形状依据 HGUC 立体件；白色涂装依据剧场版"白化"；比例、细节为推定） |
| `…/xi_funnel_missile_lod1.glb` | 588 tris | 同上 |
| `assets/models/missiles/std_missile.glb` | 7.5 m，2724 tris；八棱面弹体，棱面卵形头锥+圆形导引头窗，黄色弹头环，顶部传感器条，大型十字尾翼（R7-G 取代原环形尾翼），4 个姿态喷口，圆形喷管内壁+喉部发光 | Original |
| `…/std_missile_lod1.glb` | 598 tris | Original |
| 贴图 | 每款 1 套 1024² 烘焙图集（基色/粗糙度/金属度/自发光，含程序化污渍与磨损），已嵌入 GLB | — |
| `assets/vfx/missile/funnel_glow.png` | 白锯齿光团+深芯+暖晕 | Approximation（对照影片） |
| `assets/vfx/missile/std_flame.png` | 橙色尾焰光 | Original |
| 生成脚本 | `assets/vfx/missile/_src/build_missiles.py`（Blender MCP / CLI 均可跑）、`gen_sprites.py` | — |

## 尾焰（R7-A，2026-12-08，美术师）
影片读数（本地帧：`assets/arts/visual/全弹发射_前臂膝部.png`、`导弹来袭.jpg`；裁切 `work/art/_ref_msl4.png`、`_film_msl.png`；时间码未记录 —— Pending）：
| 类型 | 影片 | 形状 / 颜色 / 长度 / 亮度 | 游戏实现 | 状态 |
|---|---|---|---|---|
| micro（柯西前臂 / 膝部） | 全弹帧 | 离架瞬间：黄色四角星芒 + 白芯；飞行中：喷口一团亮黄焰心，向后拖一段**柔和的橙色焰**，长约 1–1.5 倍弹体，边缘发虚不规则；无激波环、无可见热扭曲 | 焰长 加速 0.9 m / 巡航 0.6 m，半宽约 0.07 m；颜色 焰心近白 → 黄 (1,.92,.45) → 橙 (1,.55,.08)；星芒 `xi_star` 保留作远距亮点 | Approximation（长度按帧估） |
| funnel（后裙甲浮游导弹 / 佩涅罗佩来袭弹） | 导弹来袭 | 迎面看：**扁平白色锯齿光团**，中心是弹体的深色圆影，外圈暖白柔光 —— 即白热尾焰从弹体后方溢出；侧面形态影片未见 | 焰长 1.7 / 1.1 m，半宽约 0.17 m，白 → 暖白；迎面由 `funnel_glow` 光团表现 | Approximation |
| std（古斯塔夫等） | 无（剧场版古斯塔夫无导弹） | — | 焰长 1.4 / 0.9 m，橙黄 → 橙红；`std_flame` 远距亮点 | Original |

共同做法（`assets/vfx/missile/{exhaust.gdshader, missile_exhaust.gd}`，由 `FX.missile_glow` 挂在尾焰光点下、随 `exhaust_anchor`）：
- 一片沿弹轴的轴向公告板，shader 画高斯横截面的外焰 + 喷口焰心 + 喷口亮球，加法混合；24 Hz 闪烁 + 沿焰身的波纹 + 末端锯齿；
- 推进阶段：弹出（`deploy_time` 内）不点火 → 点火 60 ms 放大到 1.6 倍 → 加速段（`accel_time`）全长 → 0.3 s 收到巡航长度、亮度 0.75；
- LOD：焰身 `visibility_range_end = 150 m`，150 m 外只剩原有的固定屏幕尺寸光点（xi_star / funnel_glow / std_flame）；
- 影片里没有激波环和热扭曲，所以不做。

## 十字尾翼（R7-G，2026-12-08，美术师；用户："普通导弹的尾翼应该比较大"）
影片依据：`assets/arts/visual/导弹发射膝部和后裙甲2.png`（本地 B 站截图，时间码未记录 —— Pending）。画面下方柯西刚射出的导弹：
迎面是清晰的「十」字，翼尖到翼尖约为弹径的 4 倍（≈ 弹长一半）；侧面看是细长后掠翼。裁切：`work/art/_r7g_film_a.png`、`_r7g_film_b.png`。
所有尺寸都是几何估计（Approximation）；std 没有影片依据，按同一比例设计（Original）。

| 弹种 | 弹长 / 弹径 | 翼尖到翼尖 | 单片翼展（离弹体） | 根弦 / 梢弦 | 前缘后掠（沿弹轴） | 根部厚度 | 面数 LOD0 / LOD1 |
|---|---|---|---|---|---|---|---|
| `xi_micro_missile` | 1.0 m / 0.12 m | **0.50 m** | 0.19 m | 0.17 / 0.06 m | 0.11 m | 16 mm | 904 / 200 |
| `std_missile` | 1.6 m / 0.20 m | **0.80 m** | 0.30 m | 0.28 / 0.10 m | 0.17 m | 21 mm | 2212 / 598 |

- 弹体总长不变；尾翼后缘在喷口之前，`exhaust_anchor` 位置不变（micro z = +0.5，std z = +0.8）。LOD1 用同一个模型减面生成，尺寸已同步。
- std 的十字尾翼放在八棱弹体的棱线上，静止时是正「十」字；原来的环形尾翼和支柱已移除。funnel 未改动。
- 生成：`MISSILES=std,micro blender -b -P assets/vfx/missile/_src/build_missiles.py`。验证：`tests/test_ui_r7g_missile_fins.gd`。对比图：`work/art/r7g_compare_sheet.png`。

## 爆炸（R7-K，2026-12-08，美术师）
影片依据：`assets/arts/visual/导弹/导弹爆炸.mp4`（本地参考，不入库；1920×1080、30 fps、54 帧 = 1.8 s，影片时间码 Pending）。
抽帧在 `work/art/r7k_ref/f000–f053.png`（帧号 = 片内第几帧，t = 帧号 / 30 s）。下面的尺寸是第一团爆炸在画面里的像素直径；
画面里没有可靠的比例尺，换算到米是估计（Approximation）。f033–f036 起有第二团爆炸叠入，之后的测量只取第一团。

| 阶段 | 帧 / 时刻 | 看到的东西 | 颜色 |
|---|---|---|---|
| 闪光 | f002（0.07 s） | 一个点状闪光，直径约 55 px | 白 |
| 白热球长大 | f004 → f007 → f012（0.13 → 0.23 → 0.40 s） | 白色实心球，直径 124 → 231 → 277 px；外面一圈暖色光晕，0.40 s 时 355 px，0.57 s 时最大约 400 px | 核心 #FEFEF8，光晕边 #F8D6AD → (247,204,162) |
| 保持 | 0.40–0.50 s | 大小基本不变 | 同上 |
| 花椰菜火球 | 约 0.5–1.1 s（f034 取样） | 白核缩到 88 px（1.0 s），外面裂成一团一团的橙红球块，缝里有黄白色裂纹 | p10 #642E1D / p50 #C06B41 / p90 #EEA572 |
| 冷却 | f053（1.77 s） | 球块变暗褐，亮纹几乎没了 | p10 #0E0706 / p50 #2D190E / p90 #6B4424 |
| 烟 | 整段（> 1.8 s，片尾仍在） | 暗褐烟，被火光照亮的一面偏暖 | 受光 p50 #39251C、p90 #CE9467；暗部 #0A0809–#1D1615 |

没有看到火星、碎片和冲击环。

实现：`FX.missile_explosion(parent, at, kind)`（`scripts/world/fx.gd`）。`FX.explosion` 没有改，其他爆炸（击破、光束命中等）外观不变。
- 白热球 + 光晕：一张加色贴图 `expl_glow.png`。0.23 s 长到 85 %，0.40 s 到满，保持到 0.50 s，再用 0.5 s 缩到 35 % 并淡出。
- 火球：一组粒子（2.2 s），第一层是团块 `expl_puff.png`（alpha 混合），第二层是裂纹 `expl_veins.png`（加色），两层共用同一批粒子。颜色随时间按上表从亮到 #C06B41、#6B4424、#2D190E 变暗；前 0.33 s 透明（被白热球盖住）。
- 闪光灯：暖白 OmniLight，0.1 s 到峰值，0.8 s 熄灭。
- 烟：沿用 `FX.smoke_burst`，持续 3 s。**和片子的差别**：smoke_burst 的烟是灰色，片子是暗褐色（Approximation，没改共用的烟）。
- 半径按弹种（Approximation）：micro 4 m / std 5 m / funnel 6 m，即白热球直径 8 / 10 / 12 m。
- 预算：每次 ≤ 8 个火球粒子（`effects_quality` = 0 时 5 个）+ 烟 12 / 30 个。离相机超过 150 m：3 个火球粒子，没有裂纹层和灯光，烟 6 个。
  同一帧内的爆炸数量仍由 `transient_fx_budget.gd` 限制（至少 6 个）。
- 贴图生成：`python assets/vfx/missile/_src/gen_explosion.py`（numpy + cv2）。验证：`tests/test_ui_r7k_sim.gd`。对比图：`work/art/r7k_compare.png`。
