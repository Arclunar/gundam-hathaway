"""Explosion v2 (user 2026-12-09: "黑烟都是球状，精细化一点"): 4x4 atlas of billowy smoke puffs for particle
flipbook (random frame per particle). RGB = baked shading (lit top, darker bottom, fine detail; multiplied with the
particle colour ramp), A = cauliflower silhouette with soft, broken edges. Output assets/vfx/missile/expl_smoke_atlas.png.
Usage: python gen_expl_smoke_atlas.py [OUT_PNG]"""
import sys
import numpy as np
from PIL import Image

N, F = 256, 4
rng = np.random.default_rng(20261209)
yy, xx = np.mgrid[0:N, 0:N] / (N - 1) * 2 - 1  # [-1, 1], y down


def fbm(octaves=5, base=4):
    out = np.zeros((N, N)); amp = 1.0; tot = 0.0
    for o in range(octaves):
        r = base * 2 ** o
        g = rng.random((r + 1, r + 1))
        img = np.array(Image.fromarray((g * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC), float) / 255
        out += img * amp; tot += amp; amp *= 0.5
    return out / tot


def puff():
    from scipy.ndimage import map_coordinates
    d = np.zeros((N, N))                        # soft density: sum of gaussian lobes (no seams)
    for _ in range(rng.integers(9, 16)):
        a = rng.uniform(0, 2 * np.pi); r0 = rng.uniform(0.0, 0.5)
        cx, cy = r0 * np.cos(a), r0 * np.sin(a) * 0.85
        sg = rng.uniform(0.18, 0.32)
        d += rng.uniform(0.6, 1.0) * np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * sg ** 2))
    d /= d.max()
    wx, wy = fbm(4, 3) - 0.5, fbm(4, 3) - 0.5   # domain warp: wispy, torn edges
    coords = np.array([np.clip(np.arange(N)[:, None] + wy * 55, 0, N - 1) + 0 * xx,
                       np.clip(np.arange(N)[None, :] + wx * 55, 0, N - 1) + 0 * yy])
    dw = map_coordinates(d, coords, order=1)
    n = fbm(6, 4)
    dens = dw * (0.6 + 0.8 * n)
    alpha = np.clip((dens - 0.1) / 0.45, 0, 1) ** 1.2
    alpha *= np.clip((0.95 - np.hypot(xx, yy)) / 0.3, 0, 1)  # never reach the quad border
    gy, _ = np.gradient(dw)
    shade = np.clip(0.7 + gy * 35, 0.35, 1.0) * (0.7 + 0.45 * fbm(5, 10))  # lit top, fine detail
    return np.clip(shade, 0, 1), alpha


atlas = np.zeros((N * F, N * F, 4), np.uint8)
for i in range(F * F):
    s, a = puff()
    y0, x0 = (i // F) * N, (i % F) * N
    atlas[y0:y0 + N, x0:x0 + N, :3] = (s[..., None] * 255).astype(np.uint8)
    atlas[y0:y0 + N, x0:x0 + N, 3] = (a * 255).astype(np.uint8)
out = sys.argv[1] if len(sys.argv) > 1 else "assets/vfx/missile/expl_smoke_atlas.png"
Image.fromarray(atlas, "RGBA").save(out)
assert atlas[..., 3].max() > 200 and atlas[0, :, 3].max() == 0, "puffs present and clear of the border"
print("wrote", out)
