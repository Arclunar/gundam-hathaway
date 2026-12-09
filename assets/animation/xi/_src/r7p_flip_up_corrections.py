"""R7-P pass 2 (user 2026-12-08: "前后肩甲直接往上翻"). The rear binder (parts L 0/20/50/105, R 6/16/18/49/69/75) and the
front armor (L 15/32/106, R 33/47/110) hang down in the fly pose. In cruise each one simply flips up: it rotates about
its top end (hinge), in its own vertical plane, the lower end swinging out and up until the long axis is horizontal
(no twist, no extra translation). Left side computed from its fly pose; right side = rigid ICP of its own flip result
onto the mirror of the left result (about the body midline), so both sides match exactly.
Output: rigid world corrections (Blender coordinates) from the CURRENT cruise pose to the target, per assembly.
Usage: python r7p_flip_up_corrections.py FLY_POINTS CRUISE_POINTS OUT_JSON [MIDLINE_X]  (dumps: r7p_dump_part_points.py)"""
import json, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot
from r7p_compute_corrections import kabsch, icp

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
GROUPS = {"rear": (P([0, 20, 50, 105]), P([6, 16, 18, 49, 69, 75])), "front": (P([15, 32, 106]), P([33, 47, 110]))}


def flip_up(p):
    c = p.mean(0); _, _, vt = np.linalg.svd(p - c, full_matrices=False)
    a = vt[0] if vt[0][2] < 0 else -vt[0]                 # long axis, pointing at the hanging (lower) end
    hinge = c + a * ((p - c) @ a).min()                   # top end
    out = -np.array([a[0], a[1], 0.0]); out /= np.linalg.norm(out)   # lower end swings out and up to horizontal
    R = Rot.align_vectors([out], [a])[0].as_matrix()
    return (p - hinge) @ R.T + hinge, float(np.degrees(np.arccos(np.clip(a @ out, -1, 1))))


def main(fly_json, cruise_json, out_json, mid=-0.0196):
    F = {k: np.array(v) for k, v in json.load(open(fly_json)).items()}
    C = {k: np.array(v) for k, v in json.load(open(cruise_json)).items()}
    grab = lambda D, names: np.concatenate([D[n] for n in names])
    corr = {}
    for g, (left, right) in GROUPS.items():
        tl, ang_l = flip_up(grab(F, left))
        tr, ang_r = flip_up(grab(F, right))
        mirror = tl.copy(); mirror[:, 0] = 2 * mid - mirror[:, 0]
        Ri, ti, err = icp(tr, mirror)                        # right flip result -> mirrored left
        tr = tr @ Ri.T + ti
        for side, names, target, ang in (("L", left, tl, ang_l), ("R", right, tr, ang_r)):
            R, t = kabsch(grab(C, names), target)               # same vertex order in both dumps
            res = np.linalg.norm(grab(C, names) @ R.T + t - target, axis=1).max()
            corr["%s_%s" % (g, side)] = {"R": R.tolist(), "t": t.tolist(), "flip_deg": ang, "fit_max_err_m": float(res),
                                         "icp_median_m": err if side == "R" else 0.0}
    json.dump(corr, open(out_json, "w"), indent=1)
    for k, v in corr.items(): print(k, "flip %.1f deg" % v["flip_deg"], "fit err %.4f m" % v["fit_max_err_m"], "icp %.4f" % v["icp_median_m"])


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3], *(float(a) for a in sys.argv[4:]))
