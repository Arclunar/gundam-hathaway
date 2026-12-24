# GUS-SFS-001 古斯塔夫与 Kessaria 协同试玩

## 快速进入

双击 [柯西 Custom](../../launch_test/xi_test_combat_custom.cmd)，敌机数量、机型、地图和踏板均按回车。默认在太平洋遇到 2 台古斯塔夫 00，编为一组。也可从[佩涅罗佩 Custom](../../launch_test/penelope_test_combat_custom.cmd) 或[古斯塔夫 Custom](../../launch_test/gustav_test_combat_custom.cmd)进入。古斯塔夫玩家入口仍默认对战梅萨，要看敌方共板，手动选 2 台、GUSTAV00 和太平洋。

选择 GUSTAV00 时，地图之后先选「古斯塔夫小队协作」（两台及以上），再选「古斯塔夫敌机踏板」（一台及以上）。两项独立。协作默认开启，选择 2 / OFF 可保留相同的踏板设置对比单机决策。数量只统计机体。

| 选择 | 含义 | 2 台 | 3 台 | 4 台 |
| --- | --- | --- | --- | --- |
| 1 / PAIR（默认） | 按生成顺序两台一组，余下一台独乘 | 1 架 | 2 架 | 2 架 |
| 2 / SOLO | 每台各配一架 | 2 架 | 3 架 | 4 架 |
| 3 / OFF | 关闭敌机踏板 | 0 架 | 0 架 | 0 架 |

古斯塔夫玩家在大气环境可另外选择自己的踏板，默认开启。玩家不占敌方搭乘位。参阅[古斯塔夫操作](gustav_player_001.md)。

在工程根目录打开 PowerShell，可直接对照三组配置。加上 `-DryRun` 只检查传参。

```powershell
.\xi_test_combat_custom.cmd -NonInteractive
.\xi_test_combat_custom.cmd -NonInteractive -GustavTeam OFF
.\xi_test_combat_custom.cmd -NonInteractive -EnemyCount 3 -EnemyPedal SOLO
.\gustav_test_combat_custom.cmd -NonInteractive -EnemyCount 2 -EnemyType GUSTAV00 -Map PACIFIC -EnemyPedal PAIR -PlayerPedal OFF
```

## 试玩观察点

2026-12-13 更新了在板姿态。选择 4 台古斯塔夫和 PAIR，每架踏板一台单膝跪、一台半蹲。第一组右膝支撑，第二组左膝支撑。玩家单席用右膝支撑，切到第三人称查看。姿态跟随机体编号，重新搭乘时保持一致。姿态只在搭载模型建立时应用，没有增加随飞行连续变化的平衡动画。

[同板对比](../../work/gustav/GUS-SFS-KNEEL/GUS-SFS-KNEEL_after_1_back.png) · [移除遮挡后的关节视图](../../work/gustav/GUS-SFS-KNEEL/GUS-SFS-KNEEL_after_0_detail.png)。Vulkan 重建和受控接回检查通过，玩家腿部接触按同形甲板估算。四机启动仍记录到四条空材质错误，未定位根因。

1. 从远处观察两台机体有无分占左右位。拉近后观察离板过程，留意空板是否继续独立参与战斗。
2. 拉开距离并保留平台与搭乘者，观察平台返航、会合、重新搭乘及载机机动。检查是否连续弹出、重复生成或在远处突然吸附。
3. 对比三机共板与每机一板，检查余机独乘。再选关闭，确认不出现敌方平台。
4. F7 重开后检查初始数量及旧平台残留。切到非古斯塔夫敌机，确认菜单跳过敌方踏板。

本项只覆盖测试台的踏板协作。[小队 AI 计划](../design/gustav_team_ai_plan.md)中的通报、分工和搜索另行验收。

## 2026-12-13 验证记录

在太平洋测试场景开启时间加速，用单独的观察相机查看[双机搭乘](../../work/gustav/GUS-SFS-001/GUS-SFS-001_pair_final.png)与[离板后的平台](../../work/gustav/GUS-SFS-001/GUS-SFS-001_free_final.png)。截图有测试补光。

- [太平洋日志](../../work/gustav/GUS-SFS-001/GUS-SFS-001_natural.log)记录到两台自然离板，平台独立行动约 4 秒后返航。同一平台连续两轮接回双机，第二轮先接另一台。会合超时允许单机继续。受击用回调注入验证。
- 快速清场时出现过材质错误。改为帧末回收后，[正常速度死亡和重置复测](../../work/gustav/GUS-SFS-001/GUS-SFS-001_death.log)未复现。未重跑完整加速场景、全部地图或长期波次。证据在本机工作目录。
