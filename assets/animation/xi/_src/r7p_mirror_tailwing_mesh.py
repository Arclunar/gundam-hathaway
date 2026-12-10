"""R7-P (user 2026-12-08: "将右翼直接生成和左翼对称的模块"). Replaces the right tail wing meshes with a mirror copy of
the left tail wing meshes, so both wings are geometrically identical (mirror about the body midline).
* New right meshes = left wing parts (tripo_part 8/25/27/44/102), skinned 100% to Movie_BackWingRightRigidPivot.
  Bind positions are chosen so that in the cruise_idle pose of SRC the new right wing is the exact mirror (x -> 2*mid - x)
  of the left wing; in other poses it follows the right pivot rigidly, like the old right parts did.
* Old right wing meshes (tripo_part_3/23/39, RightSmallWingSeparated) are detached from their nodes (nodes, bones and
  animation tracks stay). Materials/UVs reused from the left parts; triangle winding flipped for the mirror.
Appends data to the BIN chunk; existing accessors are untouched.
Same for the rear binder (2026-12-09, set "rearbinder": parts 0/20/50/105 -> replaces 6/16/18/49/69/75).
Usage: python r7p_mirror_tailwing_mesh.py SRC_GLB OUT_GLB [tailwing|rearbinder] [MIDLINE_X]"""
import json, struct, sys
import numpy as np
from scipy.spatial.transform import Rotation as Rot

T = lambda ids: ["tripo_part_%d" % i for i in ids]
# set -> (left mesh nodes, right mesh nodes replaced, right joint the mirror copy is skinned to, new mesh name)
SETS = {"tailwing": (T([8, 25, 27, 44, 102]), T([3, 23, 39]) + ["RightSmallWingSeparated"],
                     "Movie_BackWingRightRigidPivot", "TailWingRightMirrored"),
        "rearbinder": (T([0, 20, 50, 105]), T([6, 16, 18, 49, 69, 75]), "Movie_tripo_part_6", "RearBinderRightMirrored")}
CT = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def main(src, out, which="tailwing", mid=-0.0196):
    LEFT, RIGHT_OLD, right_joint, mesh_name = SETS[which]
    raw = open(src, "rb").read(); jl = struct.unpack_from("<I", raw, 12)[0]
    j = json.loads(raw[20:20 + jl]); bo = 20 + jl + 8
    bin_ = bytearray(raw[bo:bo + j["buffers"][0]["byteLength"]])
    nodes = j["nodes"]; idx = {n.get("name"): i for i, n in enumerate(nodes)}
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    skin = j["skins"][0]; joints = skin["joints"]

    def acc(ai):
        a = j["accessors"][ai]; v = j["bufferViews"][a["bufferView"]]
        return np.frombuffer(bin_, CT[a["componentType"]], a["count"] * NC[a["type"]],
                             v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(a["count"], NC[a["type"]]).copy()

    anim = next(a for a in j["animations"] if a["name"] == "cruise_idle")
    tr = {(c["target"]["node"], c["target"]["path"]): anim["samplers"][c["sampler"]]["output"] for c in anim["channels"]}

    def local(i):
        n = nodes[i]
        t = np.array(acc(tr[(i, "translation")])[-1] if (i, "translation") in tr else n.get("translation", [0, 0, 0]), float)
        r = np.array(acc(tr[(i, "rotation")])[-1] if (i, "rotation") in tr else n.get("rotation", [0, 0, 0, 1]), float)
        s = np.array(acc(tr[(i, "scale")])[-1] if (i, "scale") in tr else n.get("scale", [1, 1, 1]), float)
        m = np.eye(4); m[:3, :3] = Rot.from_quat(r).as_matrix() * s; m[:3, 3] = t
        return m

    def glob(i):
        w = local(i); p = parent.get(i)
        while p is not None: w = local(p) @ w; p = parent.get(p)
        return w

    ibm = acc(skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)  # column-major -> row-major
    jr_node = idx[right_joint]; jr = joints.index(jr_node)
    Mx = np.diag([-1.0, 1, 1, 1]); Mx[0, 3] = 2 * mid
    to_right_bind = np.linalg.inv(glob(jr_node) @ ibm[jr]) @ Mx

    def add_view(arr, target=None):
        while len(bin_) % 4: bin_.append(0)
        off = len(bin_); data = np.ascontiguousarray(arr).tobytes(); bin_.extend(data)
        v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if target: v["target"] = target
        j["bufferViews"].append(v); return len(j["bufferViews"]) - 1

    def add_acc(arr, ctype, typ, target, minmax=False):
        a = {"bufferView": add_view(arr, target), "componentType": ctype, "count": int(arr.shape[0]), "type": typ}
        if minmax: a["min"] = arr.min(0).tolist(); a["max"] = arr.max(0).tolist()
        j["accessors"].append(a); return len(j["accessors"]) - 1

    prims = []
    for name in LEFT:
        for p in j["meshes"][nodes[idx[name]]["mesh"]]["primitives"]:
            A = p["attributes"]; Jt = acc(A["JOINTS_0"]); Wt = acc(A["WEIGHTS_0"])
            assert np.all(Wt[:, 0] > 0.999) and len(np.unique(Jt[:, 0])) == 1, name   # rigid: one joint per part
            jl_ = int(Jt[0, 0]); T = to_right_bind @ glob(joints[jl_]) @ ibm[jl_]
            pos = acc(A["POSITION"]).astype(float); pos = pos @ T[:3, :3].T + T[:3, 3]
            nrm = acc(A["NORMAL"]).astype(float) @ np.linalg.inv(T[:3, :3]); nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
            tri = acc(p["indices"]).reshape(-1, 3)[:, [0, 2, 1]].astype(np.uint32).reshape(-1, 1)
            n = len(pos)
            prims.append({"attributes": {
                "POSITION": add_acc(pos.astype(np.float32), 5126, "VEC3", 34962, True),
                "NORMAL": add_acc(nrm.astype(np.float32), 5126, "VEC3", 34962),
                "TEXCOORD_0": A["TEXCOORD_0"],
                "JOINTS_0": add_acc(np.tile(np.array([jr, 0, 0, 0], np.uint16), (n, 1)), 5123, "VEC4", 34962),
                "WEIGHTS_0": add_acc(np.tile(np.array([1, 0, 0, 0], np.float32), (n, 1)), 5126, "VEC4", 34962)},
                "indices": add_acc(tri, 5125, "SCALAR", 34963), "material": p["material"]})
    j["meshes"].append({"name": mesh_name, "primitives": prims})
    for name in RIGHT_OLD:
        nodes[idx[name]].pop("mesh", None); nodes[idx[name]].pop("skin", None)
    nodes[idx[RIGHT_OLD[0]]]["mesh"] = len(j["meshes"]) - 1; nodes[idx[RIGHT_OLD[0]]]["skin"] = 0
    while len(bin_) % 4: bin_.append(0)
    j["buffers"][0]["byteLength"] = len(bin_)
    js = json.dumps(j, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    with open(out, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(bin_)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack("<II", len(bin_), 0x004E4942)); f.write(bin_)
    print("mirrored", len(prims), "primitives onto joint", jr, "; detached", RIGHT_OLD)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], *sys.argv[3:4], *(float(a) for a in sys.argv[4:]))
