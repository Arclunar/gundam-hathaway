"""R7-K missile explosion sprites (numpy + cv2, no Blender). Run from the repo root:
    python assets/vfx/missile/_src/gen_explosion.py
Writes assets/vfx/missile/{expl_glow,expl_puff,expl_veins}.png (256x256 RGBA).
Look from the reference clip (local only, work/art/r7k_ref): a white-hot sphere with a warm halo, then a lumpy
'cauliflower' ball - salmon body (#C06B41), darker red edge - with turbulent yellow-white hot patches
(12-09: the old Voronoi crack veins read as a honeycomb; replaced)."""
import os
import cv2
import numpy as np

OUT = os.path.join(os.path.dirname(__file__), "..")
N = 256
rng = np.random.default_rng(7)
y, x = np.mgrid[0:N, 0:N].astype(np.float32)
u, v = (x - N / 2) / (N / 2), (y - N / 2) / (N / 2)
r = np.sqrt(u * u + v * v)


def fbm(octaves=5, base=4):
    out = np.zeros((N, N), np.float32)
    amp = 1.0
    for o in range(octaves):
        s = base * 2 ** o
        g = rng.random((s + 1, s + 1)).astype(np.float32)
        out += amp * cv2.resize(g, (N, N), interpolation=cv2.INTER_CUBIC)
        amp *= 0.5
    return (out - out.min()) / (out.max() - out.min())


def save(name, rgb, a):
    img = np.dstack([rgb[..., 2], rgb[..., 1], rgb[..., 0], a])  # RGBA -> BGRA for cv2
    cv2.imwrite(os.path.join(OUT, name), np.clip(img * 255, 0, 255).astype(np.uint8))


# 1. glow: white plateau core, warm halo (#F8D6AD) falling off to 0 at the edge.
core = np.clip(1.0 - (r / 0.55) ** 4, 0, 1)
halo = np.clip(1.0 - r, 0, 1) ** 2.2
warm = np.array([0.97, 0.84, 0.68], np.float32)
rgb = core[..., None] * 1.0 + (1 - core[..., None]) * warm
save("expl_glow.png", rgb, np.clip(core + halo, 0, 1))

def warp(img, amp=0.08, base=4):
    """domain warp: bend the image by two fbm fields (breaks round/cellular shapes into turbulent ones)"""
    dx, dy = (fbm(4, base) - 0.5) * 2 * amp * N, (fbm(4, base) - 0.5) * 2 * amp * N
    return cv2.remap(img, x + dx, y + dy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=0)


# 2. puff (用户 12-09：火球的蜂窝纹也要改): soft billowing fire lobes, warped so no dome edges; hot centre -> dark red rim.
lobes = np.zeros((N, N), np.float32)
for i in range(16):
    ang, rad = rng.random() * 2 * np.pi, 0.45 * np.sqrt(rng.random())
    cx, cy, sg = rad * np.cos(ang), rad * np.sin(ang), 0.2 + 0.1 * rng.random()
    lobes += np.exp(-((u - cx) ** 2 + (v - cy) ** 2) / (2 * sg * sg))
lobes = warp(np.clip(lobes / np.percentile(lobes, 97), 0, 1), 0.06, 4)
dens = lobes * (0.55 + 0.9 * fbm(5, 6))
alpha = np.clip((dens - 0.15) / 0.25, 0, 1) * np.clip((0.97 - r) / 0.15, 0, 1)
detail = warp(fbm(5, 8), 0.05, 6)
heat = np.clip(0.2 + dens * (0.2 + 1.1 * detail) - 0.35 * r, 0, 1) # 团块间有暗缝 = 立体感
body = np.array([0.75, 0.42, 0.255], np.float32)   # #C06B41
rim = np.array([0.30, 0.13, 0.08], np.float32)     # darker than #642E1D: soot at the edge
rgb = rim + (body - rim) * np.clip(heat * 1.3, 0, 1)[..., None]
save("expl_puff.png", np.clip(rgb * 1.25, 0, 1), alpha)

# 3. veins -> hot glow: turbulent yellow-white patches where the fire is densest (warped fbm, no Voronoi cells), additive.
hot = warp(fbm(5, 5), 0.1, 3)
m = np.clip((hot * (0.6 + 0.8 * dens) - 0.55) / 0.35, 0, 1) ** 1.3 * alpha * np.clip((0.8 - r) / 0.3, 0, 1)
m = cv2.GaussianBlur(m, (0, 0), 5) * 0.85 # 软边：硬边亮斑在火团变暗后像一片片飘叶
vein = np.array([1.0, 0.9, 0.6], np.float32)
save("expl_veins.png", np.ones((N, N, 1), np.float32) * vein, m)
print("ok")
