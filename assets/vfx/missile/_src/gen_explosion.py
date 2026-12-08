"""R7-K missile explosion sprites (numpy + cv2, no Blender). Run from the repo root:
    python assets/vfx/missile/_src/gen_explosion.py
Writes assets/vfx/missile/{expl_glow,expl_puff,expl_veins}.png (256x256 RGBA).
Look from the reference clip (local only, work/art/r7k_ref): a white-hot sphere with a warm halo, then a lumpy
'cauliflower' ball - salmon body (#C06B41), darker red edge (#642E1D) - crossed by yellow-white crack veins."""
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

# 2. puff: cauliflower = union of shaded bubbles (each dome lit at its centre), lit centre -> darker red edge.
height = np.zeros((N, N), np.float32)
for i in range(14):
    ang, rad = rng.random() * 2 * np.pi, 0.42 * np.sqrt(rng.random())
    cx, cy, br = rad * np.cos(ang), rad * np.sin(ang), 0.26 + 0.14 * rng.random()
    q = np.sqrt((u - cx) ** 2 + (v - cy) ** 2) / br
    height = np.maximum(height, np.sqrt(np.clip(1 - q * q, 0, 1)))
height *= 0.85 + 0.3 * fbm(4, 8)
alpha = np.clip(height / 0.18, 0, 1) * np.clip((0.98 - r) / 0.1, 0, 1)
d = np.clip(r / 0.85, 0, 1)
shade = np.clip(0.35 + 0.75 * height - 0.35 * d, 0, 1)
body = np.array([0.75, 0.42, 0.255], np.float32)   # #C06B41
rim = np.array([0.39, 0.18, 0.11], np.float32)     # #642E1D
rgb = rim + (body - rim) * shade[..., None]
save("expl_puff.png", np.clip(rgb * 1.25, 0, 1), alpha)

# 3. veins: hot patches in the crevices between bubbles (low height) + fine cracks, yellow-white, additive.
pts = rng.random((140, 2)).astype(np.float32) * N
dd = np.sort(np.stack([np.hypot(x - px, y - py) for px, py in pts]), axis=0)
crack = np.clip(1.0 - (dd[1] - dd[0]) / 4.0, 0, 1) ** 1.5
crev = np.clip((0.55 - height) / 0.35, 0, 1) * (alpha > 0.5)
blot = np.clip((fbm(5, 6) - 0.5) / 0.15, 0, 1)
m = np.clip(crack * (0.4 + 0.6 * blot) + crev * blot * 0.8, 0, 1) * np.clip((0.8 - r) / 0.2, 0, 1)
vein = np.array([1.0, 0.93, 0.62], np.float32)
save("expl_veins.png", np.ones((N, N, 1), np.float32) * vein, m)
print("ok")
