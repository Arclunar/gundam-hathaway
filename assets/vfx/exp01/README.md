# EXP01 爆炸序列与复现说明

## 素材来源

实际打包使用 [Unity Labs 免费 VFX 序列](https://unity.com/cn/blog/engine-platform/free-vfx-image-sequences-flipbooks) 的 [Explosion02HD 原包](https://unity3d.com/files/labs/downloads/vfx/assets01/Explosion02HD/Explosion02HD-flipbooks.zip)。作者以 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) 发布，允许商用、修改和再分发。游戏只需派生的 thermal.png 及 Godot 导入配置。原包 SHA-256 为 `e50413b9b7adaf2b85ee81c25fcf8e6ee9365e9912f2fa6b35875e25d5ddf3e6`。

下载对照了同系列 00、01、02，选用 02HD 的高动态范围帧。[JangaFX 免费 VDB](https://jangafx.com/software/embergen/download/free-vdb-animations) 同样标明 CC0。Aerial Explosion 为 6.6 GB、120 帧，本次没有下载或打包 VDB。剧场版截图仅供视觉参考。

项目根目录执行 `python tools/exp01_pack.py Explosion02HD-flipbooks.zip`，需要 Python、NumPy 和 Pillow。工具只接受上述哈希，按此 EXR 的未压缩扫描行布局读取。2048 × 2048 图集按 5 × 5 排布，红通道为对数亮度，绿通道表示低温烟气明暗，蓝通道保留高温核心，透明度来自原帧。使用线性数据采样，勿按 sRGB 贴图导入。

## 试玩

双击根目录 `explosion_lab.cmd`。两侧标柱高 22 米，网格边长 16 米。1 空爆、2 地面、3 导弹、4 整机毁伤。B 同机位切换旧版，空格重播，L 切换循环，关闭循环可观察完整消散。滚轮调距离，上下键调火焰及照明亮度，T 同帧发起 32 次请求，Esc 退出。实验室调参仅作用于本次预览。

## 接口与边界

- 脚本可调用 `FX.cinematic_burst(parent, position, kind, radius, surface, label, gain)`。位置与视觉半径使用世界坐标米。surface 为真时提高发光中心并横向布置次级火团。朝向按世界上方计算，斜坡和墙面没有按法线单独定向。
- 原有 explosion、hit_burst、missile_explosion 入口复用新系统。导弹触地及坠毁把接触状态传给特效。旧版保留给对比。未改伤害、导引、音频或剧情专用镜头。
- exp01_burst.gd 驱动时间，exp01_fire.gdshader 在相邻帧间插值，多个朝向相机的面片沿三维偏移展开，借助深度纹理柔化接触。exp01_wave.gdshader 读取不透明场景生成短时折射。透明物体不会出现在折射源中。近距离穿过中心仍可能看出面片。
- 短促命中烟气 4.5 秒、常规 9 秒、残骸 14 秒，远景最多 4 秒。超过 50 倍半径使用单层。沿用 transient_fx_budget.gd 限流，低中高三档每帧最多接纳 6、12、20 个爆炸。完整细节并发分别为 1、3、6，灯光为 2、4、6，整机毁伤额外可用一个名额。完整细节启用 GPU 碎片、次级火团和冲击折射。
- 新烟气由爆炸节点持有。原 R7K、V2 回归已更新，在火光结束后分别检查灯光释放、烟气存活和最终回收。旧版粒子双通道断言改为图集、折射、碎片和远景层数检查。

## 验证命令

从项目根目录运行，替换 godot 为本机 Godot 4.7.1 可执行文件。输出写入 work/vfx/EXP01/。

```text
explosion_lab.cmd -- --verify
godot --path . --script res://tests/exp01_combat.gd -- --simulation --enemies --no-capture
godot --path . --script res://tests/test_ui_r7k_sim.gd -- --simulation --no-capture
godot --path . --script res://tests/test_ui_explosion_v2_sim.gd -- --simulation --no-capture
```

实战探针从侧面观察测试台中真实敌机的 destroy 流程，记录爆燃、翻滚、转烟。压测记录的是独立场景整帧墙钟时间，包含帧率限制，不能直接推断实战 GPU 开销。
