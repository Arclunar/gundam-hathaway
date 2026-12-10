# 古斯塔夫火箭筒 + 左前臂腕部榴弹舱：交付规格

美术师｜2026-12-09｜用户需求：古斯塔夫新增火箭筒（原配），以及左手"二连装导弹"（即现有腕部榴弹）。
参考：用户给的 HG 古斯塔夫套件图——火箭筒扛肩；左前臂舱盖打开后露出两枚红色弹头。
状态：形状和比例按套件图估计（Approximation），细节由美术师补全（Original），没有逐镜头比对电影。

## 文件

| 文件 | 内容 |
|---|---|
| `gustav_bazooka.glb` | 火箭筒。子节点：`muzzle`（炮口，开火点）、`grip`（握把，在原点） |
| `gustav_grenade_pod.glb` | 腕部榴弹舱。子节点：`pod_hatch_pivot` → `pod_hatch`（舱盖）；`pod_warhead_1/2`（两枚红头榴弹）；`pod_launch_1/2`（两个发射点） |
| `_src/gustav_weapons_authoring.blend` | Blender 源文件，内含导入的古斯塔夫，用来对位（目录里有 `.gdignore`，Godot 不导入） |

## 坐标和朝向（glb 局部坐标，单位与 `gustav_upgrade.glb` 的模型单位相同）

- 火箭筒：射向是 **-Z**；`muzzle` 在 (0, 0.045, -0.525)。筒尾（后喷点）在 (0, 0.045, +0.425)，没有单独节点，按此坐标计算。
- 榴弹舱：射向是 **-Y**（静止姿态下沿前臂朝手腕方向；抬臂瞄准时就是朝前）。
  - `pod_launch_1` 在 (-0.0155, -0.05, 0)，`pod_launch_2` 在 (+0.0155, -0.05, 0)。
  - 舱盖开合：把 `pod_hatch_pivot.rotation.x` 从 0 转到 **-90°**。舱盖向上翻，贴到前盖上，露出两枚红色弹头。建议用 0.15 s。
  - 第 n 发射出后，隐藏 `pod_warhead_n`。

## 挂接（程序员）

在模型的 `Skeleton3D` 下为对应骨骼建一个 `BoneAttachment3D`，把武器实例放进去，武器的 transform 按下式计算：

```
offset = skeleton.get_bone_global_rest(bone_idx).affine_inverse() * Transform3D(Basis(), REST_ORIGIN)
```

REST_ORIGIN 是武器在模型静止姿态下的模型空间位置，朝向与模型一致：

| 挂法 | 骨骼 | REST_ORIGIN |
|---|---|---|
| 火箭筒在右手（只带火箭筒） | `hand_R` | (0.269, 0.02, -0.025) |
| 火箭筒在左手（两样都带） | `hand_L` | (-0.230, 0.035, 0.045) |
| 榴弹舱（每种配装都有） | `LowerArm.L` | (-0.222, 0.142, -0.009) |

- **只带火箭筒**的配装要隐藏步枪：步枪是单独一块网格 `MeshInstance3D "tripo_part_237"`，蒙皮在右手上。
- 以上挂法已在游戏里用 `tests/test_ui_gus_weapons_sim.gd` 验证（7/0），截图在 `work/art/gus_weapons/gus_weapons_ingame_*.png`。
- 现有 `fly` 姿势下，火箭筒随手斜扛在胸前。抬筒瞄准要靠动作设计的新动作，美术不在模型里预设姿势。

## 特效接口（`scripts/world/fx.gd`）

| 时机 | 调用 |
|---|---|
| 火箭筒开火 | `FX.bazooka_fire(parent, muzzle_world, rear_world, dir, hull_radius * 0.6)`：炮口火光和照明、炮口一小团烟、筒尾后喷烟 |
| 榴弹发射 | `FX.launch_flash(parent, pod_launch_n_world, 0.6)`（复用现有的发射口闪光加一团烟） |
| 丢弃左手火箭筒 | `FX.dropped_weapon(parent, bazooka_node, unit_velocity + 甩出速度)`：把真实的武器节点从手上摘下，保持当前世界姿态；之后翻滚下坠，4 s 后释放 |

- 弹体：火箭弹和榴弹都直线飞行、无制导。建议复用 `nu_bazooka` / `Missile` 的弹体和尾烟，目标传 null，这样就不会追踪。命中后走现有的导弹爆炸。
- 弹体和尾烟的视觉没有新做；如果用户要求再单独优化。

## 动作（动作设计）

需要新做：扛火箭筒瞄准和后坐、两样都带时的双持姿势、左手甩掉武器、左臂抬起（舱口朝前）→ 开舱 → 发射。
