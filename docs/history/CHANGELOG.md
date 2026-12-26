# 交付记录

新的写在最上面。当前任务见[看板](../TODO.md)。`work/` 下的日志只在本机，不进 git。

## 2026-12-24

- [x] CITY-001 城市画面（美术工），架构师审核通过，12-26 提交并推送 `realwar`。A1 楼体不再发白；A4 陆地低空光雾，亮灯偏暖、停电冷蓝，海面不盖，发光取 0.08。4K 战斗开/关各两轮：平均 7.54、9.34 / 7.52、8.58 ms，超 33 ms 都是 0 帧；固定镜头测光雾，贴地约多 0.26 ms 显卡时间，300 m 高处噪声太大测不准。对比图和日志 `work/immersive/CITY-001/`。
- [x] UI-PERF-002 第三人称武器面板（美术师），架构师审核通过，12-26 提交并推送 `realwar`。原因是字体排版缓存默认只有 64 行，不是按键查询；`hud.gd` 加一行把缓存提到 1024。4K 交替对比三轮，第三人称界面每帧省 1.62、-0.10、0.42 ms，第一人称基本没变；推测画面文字多时才有收益。整帧没有证明变快。第一人称对比有 1929 个静止像素不同，只确认一处是雨滴，其余没逐个看。日志 `work/perf/UI-PERF-002/`。
- [x] CAP-002 城市剧情古斯塔夫上限 24 → 18（用户要求，架构师2号），12-26 提交并推送 `realwar`。最多三个中队，`immersive_city_story.gd`。无画面检查 4 个种子都是 3 队 18 台，后备队起飞正常，0 报错；没有实机测帧率。日志 `work/enemy/CAP-002/`。
- [x] LEG-001 柯西巡航时夹腿（用户要求，程序员），提交 `20c4b0e`，架构师审核通过。原因：切换动作时把已经收过腿的姿势当起点，又收了一次；现在先还原再切换。程序员自报：巡航各动作膝间最小 -1.47 → 4.88 米，启动 0 错误，六对近战自检 0 失败。对比图和日志 `work/xi/LEG-001/`。
- [x] MEL-006 刀口从着火改成影片式火光（用户要求，美术师）：切过时一扇火花，约半秒后机体从里烧红、裂开白热亮缝、喷熔滴，2 秒爆炸；被大型机砍毁的不再冒黑烟。架构师审核通过，用户 12-24 同意提交，并推送到稳定分支 `stable`。改了 `cut_fire.gd`、`flight_body.gd`、`melee_system.gd`，新增 `assets/vfx/cut/`。美术师自报：日志无报错（日志未保留），脚本每帧约 0.11–0.14 ms，渲染 CPU 约多 0.15–0.22 ms，只在击毁后 2 秒内。提交前架构师补跑：六对近战自检 0 失败，城市开局无报错，日志 `work/release/STABLE-1224/`。没测：整局帧时间对比、首次击毁是否卡。回放仍是旧效果。`work/melee/MEL-006/`。
- [x] MEL-003 近战接入沉浸模式 + AI 近战决策。玩家在踏板上可被砍下，按 N 约 2 秒叫回。4K 垂直同步、24 台上限各两轮：平均关 18.6/19.0、开 18.7/19.0 ms；超 33 ms 的帧关约 1.7%、开约 2.8%。关近战那轮有一次 575 ms 卡顿，原因未知。日志 `work/melee/MEL-003/`。
- [x] PERF-007 首次出现的卡顿提前到读取画面（用户 12-24 要求，程序员）。架构师审核通过，已提交 `4386c2c`。1600x900 改前改后各一轮：玻璃 22.0 → 0.2 ms，发射闪光 8.5 → 0.2 ms，城市开局 3 秒最慢帧 69 → 10 ms；首枪、首枚导弹只确认已提前备好，未单独重测。`work/perf/PERF-007/`。
- [x] PERF-006 开局 4 帧 100–134 ms 尖峰：拳头位置改在读取画面里量（`xi_testbed.gd`），读取多约 0.4 秒。
- [x] MEL-005 大型机（柯西、佩涅罗佩、阿利宙斯）近战砍中古斯塔夫、梅萨必摧毁（用户 12-24 要求，程序员）。审核通过；六对自检全过。旧战役同样生效。`work/melee/MEL-005/`。
  - [x] 12-24 用户追加：击毁后缓慢下坠、切口持续着火、2 秒后爆炸（`cut_fire.gd`）；击毁后收刀动作做完，不再冲进残骸挡住镜头。提交 `4386c2c`，架构师事后补审通过：读了代码、六对自检日志，抽看录像 24 帧。录像 `mel005_saber_kill_slow_fall_burning_cut_demo.mp4`。
- [x] SEA-001 古斯塔夫/梅萨玩家离板后穿过海面无限下坠（美术师发现，日志 `work/melee/MEL-003/mel003_war_player_gustav3.log`）。架构师决定：碰到海面按坠毁处理，走现有坠毁流程；不自动呼叫踏板，低空离板时提示按 N。文件：`gustav_simulation_player.gd`。程序员已接单，插在 PERF-005 对比测试之后。
  - [x] 12-24 架构师审核通过：古斯塔夫、梅萨无画面检查全过，提示后按 N 约 2–2.4 秒接回，不按则坠毁一次并能重置。日志 `work/flight/SEA-001/`。真实画面未看。
- [x] CAP-001 上限 24 台，代码已写完并审过；架构师定：再补后备队定时起飞（首支后备队起飞后每 90–150 秒一队）。无画面检查通过（4 个种子都是 4 队 24 台），12-24 架构师审核通过。4K 最不利情况（4 队同时起飞、敌机无敌，110 秒）：24 台平均 15.2 / 11.8 ms，p99 47.3 / 36.4，超 33 ms 357 / 220 帧；18 台平均 12.1，p99 30.0，43 帧。敌机聚到 2.5 km 内时会掉到 23–40 帧。日志 `work/enemy/CAP-001/`。
- [x] PERF-005 继续优化帧率（用户直接要求），12-24 架构师审核通过；提交后继续：近距离混战卡顿、多队起飞后头 10 秒约 134 ms 尖峰。
  - 4K 近距离混战：平均 19.8 → 19.1/19.7 ms，基本没变；p99 48.6 → 34.6/36.9 ms，超 33 ms 157 → 40/71 帧。另一次“优化前”平均 52 ms 含异常低帧段，原因未查明，不作对比。
- [x] 踏板最高速 2.5 倍、光束剑互击声（用户直接要求），已完成，待用户听与试玩。

## 2026-12-23

- [x] STORY-001（含 r1，架构师审核通过）：内陆基地待命的敌机，玩家到 5 km 内会起飞，更远处被打中也会醒；佩涅罗佩登场时机不变。`immersive_city_story.gd`，日志 `work/enemy/STORY-001/`。仅无画面测试，真实画面待美术师实战重测时覆盖。
- [x] REFILL-001：补敌机时踏板每帧报错。只在自动化运行里出现（预造带踏板、入场不带），玩家正常游戏按代码不会碰到。`xi_testbed.gd` 新增 `_pedal_policy()` 统一判断。架构师审核通过；带踏板 4K 城市 105 秒 0 报错，平均 9.07 ms，最慢 34.0 ms。日志 `work/enemy/REFILL-001/`。注意：自动化测帧率要加 `--sfs-check` 才带踏板。
- [x] PERF-004：4K 日志里 97–189 ms 尖峰来自测试中切换三渲二，不是战斗；纯战斗 65 秒最大 31.4 ms、超 33 ms 0 帧。`xi_flight_form.gd` 缓存切割后的网格，建一台柯西 81 → 3 ms（自报），新旧对比 20469 项 0 差异。架构师审核通过。日志 `work/perf/PERF-004/`。
- [x] PERF-003（二号程序员自报，架构师未审）：4K 平均帧，24 台 24.7 → 8.3 ms，36 台 37.9 → 23.9 ms。AI 按距离降频，近战中的不降；降频后的手感未实飞。`work/perf/PERF-003/`。
- [x] 锁定不再被敌人察觉（二号程序员，架构师未审）：`bandit_ai.gd`、`gustav_test_ai.gd`。
- [x] SKY-002 夜空换成柔和银河（二号程序员，待用户确认观感）：`work/sky/SKY-002/`。
- [x] 城市楼顶细节（美术工，待用户确认观感）：650 m 内显示，顶点约 50 万；开关对比看不出开销。`work/immersive/city_roofs/`。

## 提交里程碑（2026-12-05 起，git 原始说明）

| 日期 | 提交 | 内容 |
|---|---|---|
| 2026-12-24 | `4386c2c` | Saber kills burn along the cut, sink and blow up after 2 s; first-use hitches moved to loading |
| 2026-12-24 | `4bed3e7` | Big suits' melee hits destroy Gustavs and Messers, no stutter at the start of a fight |
| 2026-12-24 | `23b1847` | Immersive melee polish, 24-enemy cap, sea crash, faster flight boards, frame-time work |
| 2026-12-23 | `e4eadae` | Melee combat, playable Messer, living city story, new night sky, performance pass |
| 2026-12-22 | `2279fa6` | Immersive story mode: Pacific battlefield and coastal city, launcher folders, performance pass |
| 2026-12-19 | `a72f33d` | Replay: three movie cameras on C/M/G with RMB orbit inertia |
| 2026-12-19 | `f890373` | realwar: AI Penelope/Xi/Arizeus enemies, two enemy types + difficulty + normal mode, replay director and recording |
| 2026-12-18 | `ed075db` | Move game sounds out of the ignored assets/arts into assets/audio/sfx |
| 2026-12-18 | `7b41fd5` | realwar: intercept aim mode (key 1), flak on key 2, rifle modes BURST/AUTO(charge)/STREAM, Gustav rocket relock |
| 2026-12-16 | `05ea98a` | Replay: spatialize player sounds with the moving suit and restore sustained beam audio |
| 2026-12-16 | `f5e77bc` | Simulation: capture cinematic replays and integrate flight, dual-screen HUD and effect optimizations |
| 2026-12-14 | `5f37f2f` | Simulation: stage Gustav waves during countdown and stagger crew activation and wreck disposal |
| 2026-12-14 | `dc90be8` | Simulation: save Gustav formations, support pedals, cockpit and flight runtime before wave staging |
| 2026-12-12 | `31fb27c` | v9: replay tool, Penelope accel pose + test launcher, Xi beam bolt, HUD perf (atlas skip, cached font/weapon block), tuning updates |
| 2026-12-10 | `ad3a83d` | v8.1: combat warm-up FX deferred past _ready (parent was busy, FX nodes failed to add); hit_spark mesh/material cached (artist); fx cost test |
| 2026-12-10 | `e7f140a` | v8: tuning table, perf probe + combat warm-up, Xi flak/intercept/flares, smooth missile turns |
| 2026-12-10 | `2f77494` | v7: explosion/wreck FX (black smoke, airburst/fall), armor hit FX, Gustav bazooka + wrist grenades + motion layer, Xi cruise legs, salvo 2 charges |
| 2026-12-09 | `960191f` | v6: cruise form rebuild (mirrored tail wings and rear armor, level front armor), Gustav upgrade model/FX, misc fixes |
| 2026-12-08 | `d88522c` | v5: revert R7-P cruise form to v3 model (user: earlier look was better) |
| 2026-12-08 | `fab5783` | v4: convergence (cruise form fix, missile explosion, test windows don't grab mouse) |
| 2026-12-08 | `5bcfb7a` | v3: make_xi_better round 3 (missiles, saber, audio, shield, green beam) |
| 2026-12-05 | `390f6a3` | TODO: record v2 commit |
| 2026-12-05 | `b1f6541` | v2: make_xi_better (beam, cruise actions, inputs, spread, console v2, markers, rifle modes) |
| 2026-12-05 | `9be85d1` | v1: Simulation control test build (single XI testbed) |
