"""R7-P (user 2026-12-08): the two tail wings must be exactly symmetric - parallel (top view), level (side view: no
height difference, long axis horizontal), same fore/aft position, gap kept (inner edge 0.10 m from the midline).
Left wing: minimal rotation about its front end so its long axis points straight back and horizontal, then shifted so
its inner edge sits at the gap. Right wing: same pre-alignment, then rigid ICP onto the mirror of the left wing, so the
visible shapes match (the two sides are split into different tripo parts).
Output: world corrections (Blender coords) from the ORIGINAL cruise pose, for r7p_apply_corrections.py.
Usage: python r7p_tailwing_mirror_corrections.py ORIGINAL_POINTS OUT_JSON [MIDLINE_X] [GAP_HALF_M]"""
import json, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot
from r7p_compute_corrections import kabsch, icp

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
WINGS = {"wing_L": P([8, 25, 27, 44, 102]), "wing_R": P([3, 23, 39]) + ["Movie_RightSmallWingSeparated"]}


def straighten(p):
    c = p.mean(0); _, _, vt = np.linalg.svd(p - c, full_matrices=False)
    a = vt[0] if vt[0][1] > 0 else -vt[0]
    h = c + a * ((p - c) @ a).min()
    R = Rot.align_vectors([[0, 1, 0]], [a])[0].as_matrix()
    return (p - h) @ R.T + h, h


def axis(p):
    c = p.mean(0); _, _, vt = np.linalg.svd(p - c, full_matrices=False)
    a = vt[0] if vt[0][1] > 0 else -vt[0]
    return np.degrees(np.arctan2(a[0], a[1])), np.degrees(np.arcsin(a[2]))


def main(points_json, out_json, mid=-0.0196, gap=0.10):
    D = {k: np.array(v) for k, v in json.load(open(points_json)).items()}
    src = {g: np.concatenate([D[n] for n in names]) for g, names in WINGS.items()}
    tl, hl = straighten(src["wing_L"])
    rear = tl[:, 1] > np.quantile(tl[:, 1], 0.5)
    tl[:, 0] += (mid + gap) - tl[rear, 0].min()
    mirror = tl.copy(); mirror[:, 0] = 2 * mid - mirror[:, 0]
    tr, hr = straighten(src["wing_R"])
    tr[:, 0] += mirror[:, 0].mean() - tr[:, 0].mean()
    Ri, ti, err = icp(tr, mirror, iters=100)
    tr = tr @ Ri.T + ti
    out = {}
    for g, target, h in (("wing_L", tl, hl), ("wing_R", tr, hr)):
        R, t = kabsch(src[g], target)
        out[g] = {"R": R.tolist(), "t": t.tolist(), "pivot": h.tolist(),
                  "fit_max_err_m": float(np.linalg.norm(src[g] @ R.T + t - target, axis=1).max())}
        print(g, "yaw/pitch before %.1f/%.1f after %.2f/%.2f" % (*axis(src[g]), *axis(target)))
    print("right vs mirrored left ICP median %.4f m" % err)
    json.dump(out, open(out_json, "w"), indent=1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], *(float(a) for a in sys.argv[3:]))
