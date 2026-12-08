"""R7-P (user 2026-12-08): Xi cruise form - the rear shoulder binders and the tail wings must lie parallel to the body's
horizontal plane, pointing straight back, left/right symmetric (film: side view, both layers straight back; top view:
the tail wings parallel, not an inverted V).

Patches only animation output data of the rig GLB (same JSON and sizes, like the 2026-12-08 17:26 edit), for the four
form clips (cruise_idle, form_on, form_off, cruise_on). Each rigid assembly is rotated about its centroid so its
measured frame (PCA of its skinned mesh in cruise_idle, from work/art/_r7p_groups.py) becomes:
long axis = straight back (+Y Blender / -Z glTF), plate normal = up. The correction is expressed in the assembly's parent
frame and faded in with the form progress (0 at the fly pose, 1 at the cruise pose), so the normal form is unchanged.
Symmetry follows from the common target. Assemblies (rigid, measured): tail wings = everything under
Movie_BackWing{Left,Right}RigidPivot (rotate the pivot); front binder L{0,20,50,105} / R{6,16,18,49,69,75};
back binder L{15,32,106} / R{33,47,110} (tripo parts under Shoulder.L/R).

Usage: python fix_r7p_cruise_mirror.py SRC_GLB OUT_GLB GROUPS_JSON
Then regenerate the SCN: godot --headless --path . --script res://tools/model_binding/xi_movie/import_rig.gd"""
import json, struct, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot, Slerp

P = lambda ids: ["Movie_tripo_part_%d" % i for i in ids]
ASSEMBLIES = {  # group (in GROUPS_JSON) -> nodes that carry the rotation
    "wing_L": ["Movie_BackWingLeftRigidPivot"], "wing_R": ["Movie_BackWingRightRigidPivot"],
    "front_L": P([0, 20, 50, 105]), "front_R": P([6, 16, 18, 49, 69, 75]),
    "back_L": P([15, 32, 106]), "back_R": P([33, 47, 110]),
}
ANIMS = ["cruise_idle", "form_on", "form_off", "cruise_on"]
K = np.array([[1.0, 0, 0], [0, 0, -1], [0, 1, 0]])  # glTF -> Blender coordinates


def load(p):
    b = bytearray(open(p, "rb").read()); jl = struct.unpack_from("<I", b, 12)[0]
    return json.loads(b[20:20 + jl]), b, 20 + jl + 8


def frame(axis, normal):
    a = np.array(axis, float); a /= np.linalg.norm(a)
    n = np.array(normal, float); n -= a * (a @ n); n /= np.linalg.norm(n)
    return np.column_stack([a, n, np.cross(a, n)])


def main(src, out, groups_json):
    j, b, bo = load(src)
    G = json.load(open(groups_json))["cruise_idle"]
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

    def trs(i, tr, k):
        n = nodes[i]
        t = np.array(n.get("translation", [0, 0, 0]), float); r = np.array(n.get("rotation", [0, 0, 0, 1]), float)
        s = np.array(n.get("scale", [1, 1, 1]), float)
        if (i, "translation") in tr: v = view(tr[(i, "translation")])[0]; t = v[min(k, len(v) - 1)].astype(float)
        if (i, "rotation") in tr: v = view(tr[(i, "rotation")])[0]; r = v[min(k, len(v) - 1)].astype(float)
        if (i, "scale") in tr: v = view(tr[(i, "scale")])[0]; s = v[min(k, len(v) - 1)].astype(float)
        m = np.eye(4); m[:3, :3] = Rot.from_quat(r).as_matrix() * s; m[:3, 3] = t
        return m

    def world(i, tr, k):
        w = trs(i, tr, k); p = parent.get(i)
        while p is not None: w = trs(p, tr, k) @ w; p = parent.get(p)
        return w

    cruise, fly = tracks("cruise_idle"), tracks("fly")
    # Position: each L/R pair moves to the mean of the two, mirrored about the body midline (mean of the fly-pose pairs).
    Gf = json.load(open(groups_json))["fly"]
    mid = np.mean([(Gf[k + "_L"]["c"][0] + Gf[k + "_R"]["c"][0]) / 2 for k in ("wing", "front", "back")])
    shift = {}
    for k in ("wing", "front", "back"):
        cl, cr = np.array(G[k + "_L"]["c"]), np.array(G[k + "_R"]["c"])
        half = ((cl[0] - mid) - (cr[0] - mid)) / 2
        goal_l = np.array([mid + half, (cl[1] + cr[1]) / 2, (cl[2] + cr[2]) / 2])
        goal_r = goal_l * [1, 1, 1]; goal_r[0] = mid - half
        shift[k + "_L"], shift[k + "_R"] = goal_l - cl, goal_r - cr
    target = frame([0, 1, 0], [0, 0, 1])  # Blender: straight back, face up
    report = {}
    for g, members in ASSEMBLIES.items():
        F = frame(G[g]["axis"], G[g]["normal"])
        Cb = target @ F.T
        cg = K.T @ np.array(G[g]["c"]); Cg = K.T @ Cb @ K
        rep = idx[members[0]]
        PW = world(parent[rep], cruise, 0)  # parent world at cruise (members share one parent)
        Rp = PW[:3, :3] / np.linalg.norm(PW[:3, :3], axis=0)
        Cp = Rp.T @ Cg @ Rp                                    # rotation in the parent frame
        cp = (np.linalg.inv(PW) @ np.append(cg, 1.0))[:3]       # pivot point in the parent frame
        dp = Rp.T @ (K.T @ shift[g]) / np.linalg.norm(PW[:3, 0])  # translation in the parent frame
        rv = Rot.from_matrix(Cp).as_rotvec()
        report[g] = (round(float(np.degrees(np.linalg.norm(rv))), 2), np.round(shift[g], 3).tolist())
        q_cr = Rot.from_quat(view(cruise[(rep, "rotation")])[0][0])
        q_fl = Rot.from_quat(view(fly[(rep, "rotation")])[0][0])
        span = (q_fl.inv() * q_cr).magnitude()
        for name in ANIMS:
            tr = tracks(name)
            qv = view(tr[(rep, "rotation")])[0]
            prog = [1.0 if span < 1e-6 else float(np.clip(1.0 - (Rot.from_quat(q) * q_cr.inv()).magnitude() / span, 0, 1)) for q in qv]
            for m in members:
                i = idx[m]
                rvv, roff = view(tr[(i, "rotation")]); tvv, toff = view(tr[(i, "translation")])
                for k in range(len(rvv)):
                    p = prog[min(k, len(prog) - 1)]
                    R = Rot.from_rotvec(rv * p).as_matrix()
                    C = np.eye(4); C[:3, :3] = R; C[:3, 3] = cp - R @ cp + dp * p
                    L = np.eye(4); L[:3, :3] = Rot.from_quat(rvv[k]).as_matrix(); L[:3, 3] = tvv[k]
                    Ln = C @ L
                    q = Rot.from_matrix(Ln[:3, :3]).as_quat()
                    if np.dot(q, rvv[k]) < 0: q = -q
                    struct.pack_into("<4f", b, roff + k * 16, *q.astype(np.float32))
                    struct.pack_into("<3f", b, toff + k * 12, *Ln[:3, 3].astype(np.float32))
    open(out, "wb").write(b)
    print("correction (deg, shift m Blender) per assembly:", report, "midline x=%.4f" % mid)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
