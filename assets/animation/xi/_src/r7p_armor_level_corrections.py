"""R7-P (docs/issue/make_xi_better.md "柯西巡航模式建模调整"): in cruise, the rear binder (后肩甲) and the front armor
(前肩甲) must lie parallel to the body's horizontal plane (rear: no upward tilt; front: no upturned ends), left/right
symmetric. Left side: minimal rotation that makes the plate normal (smallest PCA axis) vertical, about the plate's
attach point (its point closest to the parent shoulder joint). Right side: rigid ICP onto the mirror of the corrected
left side. Output: world corrections (Blender coords) for r7p_apply_corrections.py, from the given cruise pose.
Usage: python r7p_armor_level_corrections.py GLB CRUISE_POINTS OUT_JSON [MIDLINE_X]"""
import json, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot
from r7p_compute_corrections import kabsch, icp
from fix_r7p_cruise_mirror import load, K

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
GROUPS = {"rear": (P([0, 20, 50, 105]), P([6, 16, 18, 49, 69, 75])), "front": (P([15, 32, 106]), P([33, 47, 110]))}


def parent_origin(glb, child):
    """Blender-space world origin of the child's parent node in the last cruise_idle key."""
    j, b, bo = load(glb); nodes = j["nodes"]; idx = {n.get("name"): i for i, n in enumerate(nodes)}
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    anim = next(a for a in j["animations"] if a["name"] == "cruise_idle")
    tr = {(c["target"]["node"], c["target"]["path"]): anim["samplers"][c["sampler"]]["output"] for c in anim["channels"]}

    def last(ai, n):
        a = j["accessors"][ai]; v = j["bufferViews"][a["bufferView"]]
        return np.frombuffer(b, np.float32, a["count"] * n, bo + v.get("byteOffset", 0) + a.get("byteOffset", 0))[-n:]

    def local(i):
        n = nodes[i]
        t = last(tr[(i, "translation")], 3) if (i, "translation") in tr else n.get("translation", [0, 0, 0])
        r = last(tr[(i, "rotation")], 4) if (i, "rotation") in tr else n.get("rotation", [0, 0, 0, 1])
        s = last(tr[(i, "scale")], 3) if (i, "scale") in tr else n.get("scale", [1, 1, 1])
        m = np.eye(4); m[:3, :3] = Rot.from_quat(r).as_matrix() * np.array(s, float); m[:3, 3] = t
        return m

    i = parent[idx[child]]; w = local(i); p = parent.get(i)
    while p is not None: w = local(p) @ w; p = parent.get(p)
    return K @ w[:3, 3]


def level(p, hinge):
    c = p.mean(0); _, _, vt = np.linalg.svd(p - c, full_matrices=False)
    n = vt[2] if vt[2][2] > 0 else -vt[2]
    R = Rot.align_vectors([[0, 0, 1]], [n])[0].as_matrix()
    return (p - hinge) @ R.T + hinge, float(np.degrees(np.arccos(n[2])))


def main(glb, points_json, out_json, mid=-0.0196):
    D = {k: np.array(v) for k, v in json.load(open(points_json)).items()}
    grab = lambda names: np.concatenate([D[n] for n in names])
    out = {}
    for g, (left, right) in GROUPS.items():
        pl, pr = grab(left), grab(right)
        po = parent_origin(glb, left[0])
        hinge = pl[np.argmin(np.linalg.norm(pl - po, axis=1))]
        tl, tilt = level(pl, hinge)
        mirror = tl.copy(); mirror[:, 0] = 2 * mid - mirror[:, 0]
        mr = pl.copy(); mr[:, 0] = 2 * mid - mr[:, 0]
        Ri, ti, _ = icp(pr, mr, iters=100)                 # right onto mirror(left), before leveling
        R0, t0 = kabsch(mr, mirror)                          # leveling, mirrored
        Rr, tr_ = R0 @ Ri, R0 @ ti + t0
        _, _, err = icp(pr @ Rr.T + tr_, mirror, iters=1)
        hr = hinge.copy(); hr[0] = 2 * mid - hr[0]
        for side, names, target, h in (("L", left, tl, hinge), ("R", right, pr @ Rr.T + tr_, hr)):
            R, t = kabsch(grab(names), target)
            out["%s_%s" % (g, side)] = {"R": R.tolist(), "t": t.tolist(), "pivot": h.tolist(),
                                       "rot_deg": float(np.degrees(np.linalg.norm(Rot.from_matrix(R).as_rotvec())))}
        print(g, "left tilt %.1f deg -> 0; right->mirror median %.4f m; rot L %.1f R %.1f deg" %
              (tilt, err, out[g + "_L"]["rot_deg"], out[g + "_R"]["rot_deg"]))
    json.dump(out, open(out_json, "w"), indent=1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3], *(float(a) for a in sys.argv[4:]))
