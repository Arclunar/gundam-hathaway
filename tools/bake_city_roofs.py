"""Roof map of every coastal-city model -> assets/models/coastal_city/roofs.json (read by immersive_city_roofs.gd).

For each model, a GRID x GRID grid over its footprint. A cell is a usable roof when the top-most surface at its
centre is flat (a near-horizontal triangle) - nothing slanted or higher above it - and so are its 8 neighbours at the
same height (a one-cell setback from parapets, walls of a higher tier and holes). Model space (single-node GLBs, no
node transform: mesh space = model space). Stored: lo = [x, z] of the grid corner, cell = [w, d], cells = [i, k, y].
Run after adding a model: python tools/bake_city_roofs.py   (numpy only, CPU)
"""
import json, struct, sys
from pathlib import Path
import numpy as np

DIR = Path(__file__).resolve().parent.parent / "assets/models/coastal_city"
GRID = 24
SKIP = {"ruined_skyscraper", "lifeguard_tower", "container_port_terminal", "television_tower"}


def load_glb(path):
    data = path.read_bytes()
    jlen = struct.unpack("<I", data[12:16])[0]
    j = json.loads(data[20:20 + jlen])
    bin_ = data[20 + jlen + 8:]
    node = j["nodes"][j["scenes"][0]["nodes"][0]]
    assert "mesh" in node and not any(k in node for k in ("matrix", "translation", "rotation", "scale", "children")), path
    prim = j["meshes"][node["mesh"]]["primitives"][0]

    def acc(i, dtype, width):
        a = j["accessors"][i]
        bv = j["bufferViews"][a["bufferView"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        n = a["count"] * width
        return np.frombuffer(bin_, dtype=dtype, count=n, offset=off).reshape(-1, width) if width > 1 else np.frombuffer(bin_, dtype=dtype, count=n, offset=off)

    pos = acc(prim["attributes"]["POSITION"], np.float32, 3).astype(np.float64)
    ia = j["accessors"][prim["indices"]]
    idx = acc(prim["indices"], {5121: np.uint8, 5123: np.uint16, 5125: np.uint32}[ia["componentType"]], 1).astype(np.int64)
    return pos, idx.reshape(-1, 3)


def roof_cells(pos, tri):
    lo, hi = pos.min(0), pos.max(0)
    xs = lo[0] + (np.arange(GRID) + 0.5) * (hi[0] - lo[0]) / GRID
    zs = lo[2] + (np.arange(GRID) + 0.5) * (hi[2] - lo[2]) / GRID
    cx, cz = np.meshgrid(xs, zs, indexing="ij")
    top = np.full(cx.shape, -np.inf)   # highest surface of any kind over the cell centre
    flat = np.full(cx.shape, -np.inf)  # highest flat surface
    a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    n = np.cross(b - a, c - a)
    ln = np.linalg.norm(n, axis=1)
    keep = ln > 1e-12
    is_flat = np.abs(n[:, 1]) > 0.985 * ln
    for t in np.nonzero(keep)[0]:
        p0, p1, p2 = a[t], b[t], c[t]
        d = (p1[2] - p2[2]) * (p0[0] - p2[0]) + (p2[0] - p1[0]) * (p0[2] - p2[2])
        if abs(d) < 1e-14: continue  # wall seen edge-on from above
        x0, x1 = min(p0[0], p1[0], p2[0]), max(p0[0], p1[0], p2[0])
        z0, z1 = min(p0[2], p1[2], p2[2]), max(p0[2], p1[2], p2[2])
        i = np.nonzero((xs >= x0) & (xs <= x1))[0]
        k = np.nonzero((zs >= z0) & (zs <= z1))[0]
        if i.size == 0 or k.size == 0: continue
        X, Z = np.meshgrid(xs[i], zs[k], indexing="ij")
        w0 = ((p1[2] - p2[2]) * (X - p2[0]) + (p2[0] - p1[0]) * (Z - p2[2])) / d
        w1 = ((p2[2] - p0[2]) * (X - p2[0]) + (p0[0] - p2[0]) * (Z - p2[2])) / d
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        y = w0 * p0[1] + w1 * p1[1] + w2 * p2[1]
        y = np.where(inside, y, -np.inf)
        sub = np.ix_(i, k)
        top[sub] = np.maximum(top[sub], y)
        if is_flat[t]: flat[sub] = np.maximum(flat[sub], y)
    eps = 0.004 * (hi[1] - lo[1])
    ok = np.isfinite(flat) & (flat >= top - eps) & (flat > lo[1] + 0.25 * (hi[1] - lo[1]))  # not the ground plaza
    y = np.where(ok, flat, np.nan)
    pad = np.pad(y, 1, constant_values=np.nan)
    inner = ok.copy()
    for du in (-1, 0, 1):
        for dv in (-1, 0, 1):
            nb = pad[1 + du:1 + du + GRID, 1 + dv:1 + dv + GRID]
            inner &= np.abs(nb - y) <= eps  # nan compares False
    cells = [[int(u), int(v), round(float(flat[u, v]), 5)] for u, v in zip(*np.nonzero(inner))]
    return cells, [(hi[0] - lo[0]) / GRID, (hi[2] - lo[2]) / GRID], lo, hi


def main():
    out = {}
    for f in sorted(DIR.glob("*.glb")):
        if f.stem in SKIP: continue
        pos, tri = load_glb(f)
        cells, size, lo, hi = roof_cells(pos, tri)
        if cells: out[f.stem] = {"lo": [round(lo[0], 5), round(lo[2], 5)], "cell": [round(s, 5) for s in size], "cells": cells}
        print(f"{f.stem}: {len(cells)}/{GRID * GRID} roof cells, height {lo[1]:.3f}..{hi[1]:.3f}", file=sys.stderr)
    (DIR / "roofs.json").write_text(json.dumps(out, separators=(",", ":")))


if __name__ == "__main__":
    main()
