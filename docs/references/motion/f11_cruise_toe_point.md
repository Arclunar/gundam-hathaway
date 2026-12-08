# F11 柯西巡航脚尖绷直 · 规格

- 日期：2026-12-07 · 作者：动作设计 · 状态：**交付**
- 角度为**几何估计**，不是从影片逐帧测量得到的。

## 1. 参考帧

参考目录：`assets/arts/visual/巡航模式绷紧脚尖/`（已 gitignore，不提交）。

| 帧 | 内容 | 用途 |
|---|---|---|
| IMG_5351 | 影片巡航段（竖屏录屏，机体水平向左飞） | **主参考**：脚背几乎与小腿成一直线，向后收成尖端 |
| IMG_5349 | 影片巡航段，另一个角度 | 辅助参考，与 5351 一致 |
| IMG_5345 / 5346 / 5348 | HGUC 模型照片，常态站姿 | 只用来看脚部结构，**不用于**估计角度 |

估计结果：巡航时，脚的长轴（脚踝 → 脚趾）与小腿轴的夹角约 **15°**。

## 2. 方案：末端骨骼覆盖姿态，不改现有 GLB

- 文件：`assets/animation/xi/xi_cruise_toe_point.glb`。
  - 根节点为 `Xi_Rig`；动画名 `cruise_toe_point`；2 个键（静态姿态）。
  - 只有 `Foot.L`、`Foot.R`、`Toe.L`、`Toe.R` 4 根骨骼的通道。
- 构建脚本：`assets/animation/xi/_src/build_f11_toe_point.py`。
- 采用覆盖而不是叠加的原因：Foot 和 Toe 是腿链的末端，局部旋转本身就是“脚相对小腿”的角度。所以无论当前播放哪段巡航动作、小腿怎么摆，覆盖这 4 根骨骼的局部旋转都能得到同样的绷脚效果，不需要逐个重做现有动作。

| 骨骼 | 局部旋转 Godot `Quaternion(x,y,z,w)`（直接读自 GLB，也就是 Godot 的 bone pose rotation） | 相对 `cruise_idle` |
|---|---|---|
| Foot.L | (−0.13052, −0.10653, −0.00155, 0.98570) | 跖屈 35.6° |
| Foot.R | (−0.13052, 0.10653, 0.00155, 0.98570) | 跖屈 35.6° |
| Toe.L | (−0.16000, −0.07160, −0.01216, 0.98444) | 再屈 10°（估计值） |
| Toe.R | (−0.16000, 0.07160, 0.01216, 0.98444) | 再屈 10°（估计值） |

- 实测（movie 骨架，`cruise_idle` 姿态）：脚与小腿的夹角从 50.6° 变为 15.0°，左右对称。
- GLB 中的 translation 和 scale 是 rest 值，接入时**只使用 rotation**。

## 3. 接入建议（程序员）

- 方式：新建一个 `SkeletonModifier3D`，放在 AnimationPlayer 之后，写法参照 `CruiseFormModifier`。每帧对这 4 根骨骼执行：
  `pose_rot = current_pose_rot.slerp(target_q, w)`，其中 `w = smoothstep(cruise_morph)`。
- 过渡时间：直接跟随 `cruise_morph`。进入和退出巡航都约 0.45 s，与 `form_on` 的 0.433 s 对齐，不需要额外计时。退出时 `w` 回到 0，常态动作的脚完全不受影响。
- 覆盖范围：巡航中播放的所有动作都会生效，包括 cruise_idle、form_on/off、dash_cruise_*、burst_cruise、cruise_lean_*、slash*_cruise、shield*_cruise 和射击，不需要重新导出这些动作。
- 验收：巡航稳定后读取 `Foot.L` 的 pose rotation，与上表值的夹角应 < 1°；常态（morph = 0）下应与当前动作一致。

## 4. 干涉

- 脚和小腿网格的接触顶点数（共 15005 个脚部顶点）：
  - 距离 < 0.004：从 2594 变为 2929；
  - 距离 < 0.002：从 1546 变为 1101。
- 结论：没有新增穿插。原姿态本身就有贴合面，这是模型的设计。

## 5. 预览

- `docs/references/motion/f11/contact_sheet.png`：小腿特写（侧面、正面）和全身后 3/4 视角，每组都有 before / after 对照。
- 与影片并排的对比图放在 `work/motion_ref/f11_compare.png`。因为含影片画面，只放本地、不提交。

## 6. 限制

- 角度是从录屏画面目测估计的。录屏是二手画面（竖屏、带压缩），而且没有正侧面镜头。Toe 的 10° 是额外估计值。标为**几何估计**。
- 没有在 Godot 中实测。
