"""Missile sprites (R4). funnel_glow: film 導弾来袭.jpg look (Verified appearance): flat white flame blob,
rounded-triangle with jagged spikes, dark grey core disc, warm halo. std_flame: Original orange exhaust for
ordinary missiles (no film reference), so the two kinds read differently. Run: python gen_sprites.py"""
import numpy as np, os
from PIL import Image
OUT = os.path.join(os.path.dirname(__file__), "..")
N = 256
y, x = np.mgrid[0:N, 0:N].astype(np.float32)
c = (N - 1) / 2.0
dx, dy = (x - c) / c, (y - c) / c
r = np.hypot(dx, dy)
a = np.arctan2(dy, dx)
rng = np.random.default_rng(7)

def funnel_glow():
    # blob radius: rounded triangle (3-lobe) + jagged flame spikes, stronger on the upper side as in the still
    base = 0.36 + 0.05 * np.cos(3 * (a + np.pi / 2))
    spikes = np.zeros_like(a)
    for k in range(14):
        ang = rng.uniform(-np.pi, np.pi)
        w = rng.uniform(0.09, 0.2)
        h = rng.uniform(0.03, 0.09) * (1.7 if np.sin(ang) < -0.3 else 1.0)  # image y down: sin<0 = top
        d = np.angle(np.exp(1j * (a - ang)))
        spikes = np.maximum(spikes, h * np.clip(1 - np.abs(d) / w, 0, 1) ** 1.5)
    edge = base + spikes
    blob = np.clip((edge - r) / 0.015, 0, 1)
    halo = np.exp(-(r / 0.36) ** 2) * 0.7 + np.exp(-(r / 0.62) ** 2) * 0.2
    core = np.clip((0.085 - r) / 0.012, 0, 1)
    white = np.array([1.0, 1.0, 0.955]); warm = np.array([1.0, 0.97, 0.88]); dark = np.array([0.23, 0.23, 0.21])
    rgb = warm[None, None] * (1 - blob[..., None]) + white[None, None] * blob[..., None]
    rgb = rgb * (1 - core[..., None]) + dark[None, None] * core[..., None]
    alpha = np.clip(np.maximum(blob, halo * 0.7), 0, 1)
    alpha = np.maximum(alpha, core)
    alpha *= np.clip((1.0 - r) / 0.08, 0, 1)
    return np.dstack([rgb, alpha])

def std_flame():
    # round exhaust glow: white-yellow centre -> orange -> red-orange rim, soft
    inner = np.exp(-(r / 0.16) ** 2); mid = np.exp(-(r / 0.3) ** 2); outer = np.exp(-(r / 0.48) ** 2)
    wob = 1 + 0.08 * np.sin(7 * a) * np.clip(r / 0.5, 0, 1)
    rgb = (np.array([1.0, 0.95, 0.75]) * inner[..., None] + np.array([1.0, 0.55, 0.15]) * (mid - inner).clip(0)[..., None]
           + np.array([0.9, 0.25, 0.05]) * (outer - mid).clip(0)[..., None])
    rgb = rgb / np.maximum(rgb.max(axis=2, keepdims=True), 1e-4) * np.clip(outer * wob, 0, 1)[..., None] ** 0.25
    alpha = np.clip(outer * wob * 1.1, 0, 1) * np.clip((1.0 - r) / 0.1, 0, 1)
    return np.dstack([rgb.clip(0, 1), alpha])

def xi_star():
    """Xi forearm/knee micro-missile flare (film frame 全弹发射_前臂膝部, local): hot white-yellow core, 4-point
    yellow cross flare (rotated ~20 deg like the film), soft yellow-orange halo. Approximation."""
    rot = a - np.radians(20)
    spike = np.maximum(np.exp(-(np.abs(np.sin(rot)) * r) ** 2 / 0.0009), np.exp(-(np.abs(np.cos(rot)) * r) ** 2 / 0.0009))
    spike *= np.clip(1 - r / 0.95, 0, 1) ** 1.6
    core = np.exp(-(r / 0.12) ** 2)
    halo = np.exp(-(r / 0.42) ** 2) * 0.7
    al = np.clip(core + spike * 0.95 + halo, 0, 1)
    hot = np.clip(core * 1.4 + spike * 0.5, 0, 1)  # white in the middle, yellow outward, orange rim
    rr = np.ones_like(r)
    gg = 0.62 + 0.38 * hot
    bb = 0.08 + 0.85 * hot ** 2
    return np.dstack([rr, gg, bb, al]).astype(np.float32)


for name, img in (("funnel_glow", funnel_glow()), ("std_flame", std_flame()), ("xi_star", xi_star())):
    Image.fromarray((img * 255).astype(np.uint8), "RGBA").save(os.path.join(OUT, name + ".png"))
    print("wrote", name)
