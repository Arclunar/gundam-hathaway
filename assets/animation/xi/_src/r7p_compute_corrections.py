"""R7-P pass 2 (user 2026-12-08: front armor angle wrong; rear binder not symmetric from behind - the right one sticks up).
Computes rigid world corrections (Blender coordinates, cruise_idle pose) per assembly from a point dump
(work/art/r7p/scripts/r7p_dump_part_points.py):
  * left side to absolute targets (PCA of the assembly's points):
      rear binder  (parts 0/20/50/105)   long axis straight back (+Y), horizontal, face up
      front armor  (parts 15/32/106)     long axis straight out to the side (+X), horizontal, face up
      tail wing    (pivot children)      long axis straight back, horizontal, face up
  * right side: rigid ICP of each right assembly onto the mirror (about the body midline) of the corrected left side,
    so the visible shapes match, not only the averaged axes (the two sides are split into different tripo parts).
Usage: python r7p_compute_corrections.py POINTS_JSON OUT_JSON [MIDLINE_X]"""
import json, sys
import numpy as np
from scipy.spatial import cKDTree

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
LEFT = {"rear_L": (P([0, 20, 50, 105]), [0, 1, 0]), "front_L": (P([15, 32, 106]), [1, 0, 0]),
        "wing_L": (P([8, 25, 27, 44, 102]), [0, 1, 0])}
RIGHT = {"rear_R": P([6, 16, 18, 49, 69, 75]), "front_R": P([33, 47, 110]),
         "wing_R": P([3, 23, 39]) + ["Movie_RightSmallWingSeparated"]}


def pca_frame(p, along):
    c = p.mean(0); _, _, vt = np.linalg.svd(p - c, full_matrices=False)
    a = vt[0] if vt[0] @ along > 0 else -vt[0]
    n = vt[2] if vt[2][2] > 0 else -vt[2]
    n = n - a * (a @ n); n /= np.linalg.norm(n)
    return c, np.column_stack([a, n, np.cross(a, n)])


def kabsch(src, dst):
    cs, cd = src.mean(0), dst.mean(0)
    U, _, Vt = np.linalg.svd((src - cs).T @ (dst - cd))
    D = np.diag([1, 1, np.sign(np.linalg.det(Vt.T @ U.T))])
    R = Vt.T @ D @ U.T
    return R, cd - R @ cs


def icp(src, dst, iters=60, keep=0.8):
    tree = cKDTree(dst); R, t = np.eye(3), np.zeros(3); cur = src.copy()
    for _ in range(iters):
        d, i = tree.query(cur)
        m = d <= np.quantile(d, keep)
        dR, dt = kabsch(cur[m], dst[i[m]])
        cur = cur @ dR.T + dt; R, t = dR @ R, dR @ t + dt
    d, _ = tree.query(cur)
    return R, t, float(np.median(d))


def main(points_json, out_json, mid=-0.0196):
    pts = {k: np.array(v) for k, v in json.load(open(points_json)).items()}
    grab = lambda names: np.concatenate([pts[n] for n in names if n in pts])
    corr, left_fixed = {}, []
    for g, (names, along) in LEFT.items():
        p = grab(names); c, F = pca_frame(p, np.array(along, float))
        T = np.column_stack([along, [0, 0, 1], np.cross(along, [0, 0, 1])]).astype(float)
        R = T @ F.T; t = c - R @ c
        corr[g] = {"R": R.tolist(), "t": t.tolist(), "deg": float(np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1))))}
        left_fixed.append(p @ R.T + t)
    target = np.concatenate(left_fixed); target[:, 0] = 2 * mid - target[:, 0]
    for g, names in RIGHT.items():
        R, t, err = icp(grab(names), target)
        corr[g] = {"R": R.tolist(), "t": t.tolist(), "deg": float(np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1)))),
                   "icp_median_m": err}
    json.dump(corr, open(out_json, "w"), indent=1)
    for g, v in corr.items(): print(g, "rot %.2f deg" % v["deg"], "shift", np.round(v["t"], 3), "icp %.4f" % v.get("icp_median_m", 0))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], *(float(a) for a in sys.argv[3:]))
