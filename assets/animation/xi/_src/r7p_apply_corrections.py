"""R7-P pass 2 (user 2026-12-08: "前后肩甲直接往上翻"). Applies rigid world corrections (Blender coordinates, from the
installed cruise_idle pose to the target, JSON from r7p_flip_up_corrections.py) to the shoulder armor groups of the rig
GLB. Patches only animation output accessors in place (same JSON and sizes). The correction is expressed in each group's
parent frame (Shoulder.L/R) and faded in with the form progress (0 at the fly pose, 1 at the cruise pose) for
cruise_idle, form_on, form_off, cruise_on. Only the groups present in the JSON are changed; an optional "pivot"
(Blender world point) replaces the points centroid as the fade pivot.
Usage: python r7p_apply_corrections.py SRC_GLB OUT_GLB CORRECTIONS_JSON POINTS_JSON"""
import json, struct, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot
from fix_r7p_cruise_mirror import load, K, ANIMS

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
GROUPS = {"rear_L": P([0, 20, 50, 105]), "rear_R": P([6, 16, 18, 49, 69, 75]),
          "front_L": P([15, 32, 106]), "front_R": P([33, 47, 110]),
          "wing_L": ["Movie_BackWingLeftRigidPivot"], "wing_R": ["Movie_BackWingRightRigidPivot"]}


def main(src, out, corr_json, points_json):
    j, b, bo = load(src)
    corr = json.load(open(corr_json)); pts = json.load(open(points_json))
    nodes = j["nodes"]; idx = {n.get("name"): i for i, n in enumerate(nodes)}
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}

    def view(ai):
        a = j["accessors"][ai]; v = j["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
        off = bo + v.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(b, np.float32, a["count"] * n, off).reshape(a["count"], n), off

    def tracks(name):
        anim = next(a for a in j["animations"] if a["name"] == name)
        return {(c["target"]["node"], c["target"]["path"]): anim["samplers"][c["sampler"]]["output"] for c in anim["channels"]}

    def trs(i, tr):
        n = nodes[i]; k = -1  # last key (cruise_idle is static)
        t = np.array(n.get("translation", [0, 0, 0]), float); r = np.array(n.get("rotation", [0, 0, 0, 1]), float)
        s = np.array(n.get("scale", [1, 1, 1]), float)
        if (i, "translation") in tr: t = view(tr[(i, "translation")])[0][k].astype(float)
        if (i, "rotation") in tr: r = view(tr[(i, "rotation")])[0][k].astype(float)
        if (i, "scale") in tr: s = view(tr[(i, "scale")])[0][k].astype(float)
        m = np.eye(4); m[:3, :3] = Rot.from_quat(r).as_matrix() * s; m[:3, 3] = t
        return m

    def world(i, tr):
        w = trs(i, tr); p = parent.get(i)
        while p is not None: w = trs(p, tr) @ w; p = parent.get(p)
        return w

    cruise, fly = tracks("cruise_idle"), tracks("fly")
    for g, members in ((g, m) for g, m in GROUPS.items() if g in corr):
        assert len({parent[idx[m]] for m in members}) == 1, g
        Rb, tb = np.array(corr[g]["R"]), np.array(corr[g]["t"])
        Cw = np.eye(4); Cw[:3, :3] = K.T @ Rb @ K; Cw[:3, 3] = K.T @ tb           # world correction, glTF
        PW = world(parent[idx[members[0]]], cruise)
        M = np.linalg.inv(PW) @ Cw @ PW                                            # same correction in the parent frame
        Cp = M[:3, :3]; assert np.allclose(Cp @ Cp.T, np.eye(3), atol=1e-4), g     # parent scale is uniform
        cb = np.array(corr[g]["pivot"]) if "pivot" in corr[g] else np.concatenate([pts[n] for n in members]).mean(0)
        cp = (np.linalg.inv(PW) @ np.append(K.T @ cb, 1.0))[:3]                    # fade pivot: group centroid
        shift = M[:3, 3] - (cp - Cp @ cp)
        rv = Rot.from_matrix(Cp).as_rotvec()
        rep = idx[members[0]]
        q_cr = Rot.from_quat(view(cruise[(rep, "rotation")])[0][-1]); q_fl = Rot.from_quat(view(fly[(rep, "rotation")])[0][0])
        span = (q_fl.inv() * q_cr).magnitude()
        for name in ANIMS:
            tr = tracks(name)
            prog = [float(np.clip(1.0 - (Rot.from_quat(q) * q_cr.inv()).magnitude() / span, 0, 1))
                    for q in view(tr[(rep, "rotation")])[0]]
            for m in members:
                i = idx[m]
                rvv, roff = view(tr[(i, "rotation")]); tvv, toff = view(tr[(i, "translation")])
                for k in range(len(rvv)):
                    p = prog[min(k, len(prog) - 1)]
                    R = Rot.from_rotvec(rv * p).as_matrix()
                    C = np.eye(4); C[:3, :3] = R; C[:3, 3] = cp - R @ cp + shift * p
                    L = np.eye(4); L[:3, :3] = Rot.from_quat(rvv[k]).as_matrix(); L[:3, 3] = tvv[k]
                    Ln = C @ L
                    q = Rot.from_matrix(Ln[:3, :3]).as_quat()
                    if np.dot(q, rvv[k]) < 0: q = -q
                    struct.pack_into("<4f", b, roff + k * 16, *q.astype(np.float32))
                    struct.pack_into("<3f", b, toff + k * 12, *Ln[:3, 3].astype(np.float32))
        print(g, "rot %.1f deg in parent frame, shift %s" % (np.degrees(np.linalg.norm(rv)), np.round(shift, 3)))
    open(out, "wb").write(b)


if __name__ == "__main__":
    main(*sys.argv[1:5])
