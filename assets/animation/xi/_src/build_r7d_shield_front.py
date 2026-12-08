# R7-D: shield raised square in front (user 2026-12-08), both forms.
#   normal: xi_shield_{up,hold,down}.glb  = MOT-006 originals (body untouched) with a new left-arm chain
#   cruise: xi_shield_{up,hold,down}_cruise.glb = cruise_idle body + its own left-arm solve (supersedes build_mot006_cruise.py)
# The cruise clip holds the torso ~30 deg more upright than the normal hold, so each form is solved on its own body:
# shield face = body forward (-Y), long axis across the chest (hand end up TILT), top edge EYE_DROP below the eye.
# No clear film shot of the Xi guarding -> geometric estimate. See docs/references/motion/mot006_shield_spec.md section 7.
# Run: blender -b --factory-startup --python build_r7d_shield_front.py
import bpy, json, math, os, struct
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils import kdtree

PROJ = r"D:\Life_Program\Hathaway"
ANIM = os.path.join(PROJ, r"assets\animation\xi")
ORIG = os.path.join(ANIM, "_src", "mot006_orig")   # MOT-006 originals (git b1f6541); outputs overwrite ANIM/xi_shield_*.glb
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
PREV = os.path.join(PROJ, r"docs\references\motion\r7d")
FPS = 30
CLIPS = ["shield_up", "shield_hold", "shield_down"]
LEFT = ["UpperArm.L", "LowerArm.L", "Hand.L", "hand_L", "shield_L"]
SHIELD_PARTS = {"tripo_part_9", "tripo_part_10", "tripo_part_37"}   # weighted to LowerArm.L (probe 2026-12-08)
TILT = float(os.environ.get("R7D_TILT", "15"))          # deg: hand (inner) end of the shield raised
FWD_GAP = float(os.environ.get("R7D_GAP", "0.1"))      # units ahead of the chest armour front
EYE_DROP = float(os.environ.get("R7D_DROP", "0.13"))     # units: shield top edge below the eye (head bone)
X_CENTER = float(os.environ.get("R7D_X", "0.08"))        # a little to the left of the centreline
HOLD_MICRO = [("UpperArm.L", 0.5), ("LowerArm.L", 0.3)]  # deg about local X, 2.0 s sine (as MOT-006)
F, U, LEFTV = Vector((0, -1, 0)), Vector((0, 0, 1)), Vector((1, 0, 0))   # armature: fwd -Y, up +Z, left +X

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = FPS
def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]
def upd(): bpy.context.view_layer.update()

movie = imp(MOVIE)
marm = next(o for o in movie if o.type == 'ARMATURE'); marm.name = "Xi_Rig_movie"
meshes = [o for o in movie if o.type == 'MESH']
P = marm.pose.bones
ca = bpy.data.actions["cruise_idle"]
marm.animation_data.action = ca; marm.animation_data.action_slot = ca.slots[0]; sc.frame_set(0); upd()
cruise = {pb.name: pb.matrix_basis.copy() for pb in P}
marm.animation_data.action = None   # or renders re-evaluate it over our poses

# --- MOT-006 normal-form originals: per-frame local pose of every bone; first import = export rig ---
src, rig = {}, None
for name in CLIPS:
    objs = imp(os.path.join(ORIG, "xi_%s.glb" % name))
    a = next(o for o in objs if o.type == 'ARMATURE'); act = a.animation_data.action
    a.animation_data.action_slot = act.slots[0]
    f0, f1 = int(round(act.frame_range[0])), int(round(act.frame_range[1])); frames = []
    for f in range(f0, f1 + 1):
        sc.frame_set(f); upd(); frames.append({pb.name: pb.matrix_basis.copy() for pb in a.pose.bones})
    src[name] = frames; a.animation_data.action = None
    if rig is None: rig = a; rig.name = "Xi_Rig_export"
    else:
        for o in objs: bpy.data.objects.remove(o, do_unlink=True)

def apply(pose):
    for pb in P:
        if pb.name in pose: pb.matrix_basis = pose[pb.name]
    upd()

def group_pts(pred, step=4):
    deps = bpy.context.evaluated_depsgraph_get(); out = []
    for o in meshes:
        names = [g.name for g in o.vertex_groups]
        ev = o.evaluated_get(deps); me = ev.to_mesh()
        for i, v in enumerate(me.vertices):
            if i % step: continue
            gs = o.data.vertices[i].groups
            g = names[max(gs, key=lambda x: x.weight).group] if gs else None
            if pred(o.name, g): out.append(ev.matrix_world @ v.co)
        ev.to_mesh_clear()
    return out
def shield_pts(): return group_pts(lambda on, g: on in SHIELD_PARTS)

def shield_frame(pts):
    A = np.array([tuple(p) for p in pts]); c = A.mean(0); w, V = np.linalg.eigh(np.cov((A - c).T))
    c = Vector(c); n = Vector(V[:, 0]); l = Vector(V[:, 2])
    ax = P["LowerArm.L"].matrix.to_3x3() @ Vector((0, 1, 0))       # bone Y = elbow -> wrist
    if l.dot(ax) < 0: l = -l
    e = P["LowerArm.L"].head; foot = e + ax * (c - e).dot(ax)
    if n.dot(c - foot) < 0: n = -n                                  # outer face points away from the forearm
    return c, n.normalized(), l.normalized()

# --- shield in LowerArm.L local space (rigid), taken on the original hold pose ---
apply(src["shield_hold"][0])
c, n, l = shield_frame(shield_pts())
MLi = P["LowerArm.L"].matrix.inverted()
c_loc, n_loc, l_loc = MLi @ c, (MLi.to_3x3() @ n).normalized(), (MLi.to_3x3() @ l).normalized()
report = {"normal_before": {"normal": [round(x, 2) for x in n], "centre": [round(x, 3) for x in c]}}

def frame_from(nv, lv):          # rotation whose columns are (l, n, l x n)
    lv = (lv - nv * lv.dot(nv)).normalized(); return Matrix((lv, nv, lv.cross(nv))).transposed()

def solve_front(base):
    """Left-arm local poses on `base` that put the shield face forward, across the chest, top edge below the eye."""
    apply(base)
    chest = group_pts(lambda on, g: g in ("Chest", "ChestArmor.L", "ChestArmor.R"), 2)
    eye = P["head"].head.copy()
    chest_front = min(p.y for p in chest if abs(p.x) < 0.12 and eye.z - 0.3 < p.z < eye.z - 0.05)
    N = F.copy(); L = (-LEFTV * math.cos(math.radians(TILT)) + U * math.sin(math.radians(TILT))).normalized()
    R_lower = frame_from(N, L) @ frame_from(n_loc, l_loc).inverted()     # LowerArm world 3x3
    k = R_lower @ c_loc                                                   # elbow -> shield centre (world)
    Ct = Vector((X_CENTER, chest_front - FWD_GAP, eye.z - EYE_DROP - 0.09))   # 0.09 = half the shield band height
    S = P["UpperArm.L"].head.copy(); Lua = (P["LowerArm.L"].head - S).length
    u = (Ct - k - S).normalized(); E = S + u * Lua                        # nearest reachable elbow
    best = None   # upper arm: aim at E, then roll so the elbow is as close to a pure local-X hinge as possible
    for deg in range(0, 360, 5):
        P["UpperArm.L"].matrix_basis = base["UpperArm.L"]; upd()
        cur = (P["LowerArm.L"].head - S).normalized()
        q = Quaternion(u, math.radians(deg)) @ cur.rotation_difference(u)
        m = P["UpperArm.L"].matrix; P["UpperArm.L"].matrix = Matrix.Translation(S) @ q.to_matrix().to_4x4() @ Matrix.Translation(-S) @ m; upd()
        P["LowerArm.L"].matrix = Matrix.Translation(P["LowerArm.L"].head) @ R_lower.to_4x4(); upd()
        ax, ang = P["LowerArm.L"].matrix_basis.to_quaternion().to_axis_angle(); off = 1 - abs(ax.x) if ang > 1e-4 else 0
        if best is None or off < best[0]: best = (off, deg, {b: P[b].matrix_basis.copy() for b in ("UpperArm.L", "LowerArm.L")})
    out = dict(base); out.update(best[2])
    for b in ("Hand.L", "hand_L", "shield_L"): out[b] = src["shield_hold"][0][b]   # same grip in both forms
    return out, {"target_centre": [round(x, 3) for x in Ct], "elbow": [round(x, 3) for x in E], "roll_deg": best[1],
                 "elbow_off_hinge": round(best[0], 3), "reach_miss_units": round((S + k + u * Lua - Ct).length, 3)}

POSED = set(LEFT)
def contacts():
    deps = bpy.context.evaluated_depsgraph_get(); mv, ob, og = [], [], []
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh(); names = [g.name for g in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = o.data.vertices[i].groups
            if not gs or i % 3: continue
            g = names[max(gs, key=lambda x: x.weight).group]
            if g in POSED: mv.append((ev.matrix_world @ v.co, g))
            else: ob.append(ev.matrix_world @ v.co); og.append(g)
        ev.to_mesh_clear()
    kd = kdtree.KDTree(len(ob))
    for i, p in enumerate(ob): kd.insert(p, i)
    kd.balance(); hits = {}
    for p, g in mv:
        _, j, d = kd.find(p)
        if d < 0.004: key = g + ">" + og[j]; hits[key] = hits.get(key, 0) + 1
    return sum(hits.values()), dict(sorted(hits.items(), key=lambda x: -x[1])[:5])

def ease_out(u): return 1 - (1 - u) ** 3
def smooth(u): return u * u * (3 - 2 * u)
def lerp_left(body, a, b, t):
    out = dict(body)
    for k in LEFT:
        out[k] = Matrix.LocRotScale(a[k].to_translation().lerp(b[k].to_translation(), t), a[k].to_quaternion().slerp(b[k].to_quaternion(), t), a[k].to_scale())
    return out
def qd(a, b): return round(math.degrees(a.to_quaternion().rotation_difference(b.to_quaternion()).angle), 3)

FORMS = {   # suffix: (body frames per clip, up start pose, down end pose)
    "": ({k: src[k] for k in CLIPS}, src["shield_up"][0], src["shield_down"][-1]),
    "_cruise": ({k: [cruise] * len(src[k]) for k in CLIPS}, cruise, cruise),
}
built = {}
for sfx, (body, start, end) in FORMS.items():
    form = "cruise" if sfx else "normal"
    front, info = solve_front(body["shield_hold"][0]); report[form + "_solve"] = info
    apply(front); c2, n2, l2 = shield_frame(sp := shield_pts()); eye = P["head"].head
    report[form + "_shield"] = {"normal": [round(x, 2) for x in n2], "long": [round(x, 2) for x in l2], "centre": [round(x, 3) for x in c2],
        "top_below_eye": round(eye.z - max(p.z for p in sp), 3), "bottom_z": round(min(p.z for p in sp), 3),
        "x_span": [round(min(p.x for p in sp), 3), round(max(p.x for p in sp), 3)], "ahead_of_eye": round(eye.y - min(p.y for p in sp), 3),
        "eye": [round(x, 3) for x in eye]}
    s_ = report[form + "_shield"]; s_["clear_above_deg"] = round(-math.degrees(math.atan2(s_["top_below_eye"], s_["ahead_of_eye"])), 1)
    assert n2.dot(F) > 0.95, (form, "shield must face forward", tuple(n2))
    assert s_["top_below_eye"] > 0.08, (form, "shield top must stay clear below the eye line", s_)
    nu, nh, nd = (len(body[k]) - 1 for k in CLIPS)
    up = [lerp_left(body["shield_up"][f], start, front, ease_out(f / nu)) for f in range(nu + 1)]
    hold = []
    for f in range(nh + 1):
        w = math.sin(2 * math.pi * f / nh); fr = lerp_left(body["shield_hold"][f], front, front, 0)
        for b, deg in HOLD_MICRO:
            m = fr[b]; fr[b] = Matrix.LocRotScale(m.to_translation(), m.to_quaternion() @ Quaternion(Vector((1, 0, 0)), math.radians(deg * w)), m.to_scale())
        hold.append(fr)
    down = [lerp_left(body["shield_down"][f], front, end, smooth(f / nd)) for f in range(nd + 1)]
    seams = {"up0==start": max(qd(up[0][b], start[b]) for b in start), "up_end->hold0": max(qd(up[-1][b], hold[0][b]) for b in LEFT),
             "hold_loop": max(qd(hold[-1][b], hold[0][b]) for b in hold[0]), "hold->down0": max(qd(hold[-1][b], down[0][b]) for b in LEFT),
             "down_end==end": max(qd(down[-1][b], end[b]) for b in end)}
    report[form + "_seams"] = seams; assert max(seams.values()) < 0.01, (form, seams)
    apply(body["shield_hold"][0] if not sfx else lerp_left(cruise, src["shield_hold"][0], src["shield_hold"][0], 0))
    report[form + "_contacts_old_hold"] = contacts()
    apply(hold[0]); report[form + "_contacts_front"] = contacts()
    apply(up[nu // 2]); report[form + "_contacts_up_mid"] = contacts()
    apply(down[nd // 2]); report[form + "_contacts_down_mid"] = contacts()
    for clip, frames in zip(CLIPS, (up, hold, down)): built[clip + sfx] = frames

# --- export on the stripped rig ---
def rename_glb(path, name):
    b = open(path, "rb").read(); n_ = struct.unpack_from("<I", b, 12)[0]
    g = json.loads(b[20:20 + n_]); g["animations"][0]["name"] = name
    js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4); rest = b[20 + n_:]
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)
    return [g["nodes"][i]["name"] for i in g["scenes"][0]["nodes"]], len(g["animations"][0]["channels"])
rig.name = "Xi_Rig"; assert rig.name == "Xi_Rig", rig.name
for name, frames in built.items():
    act = bpy.data.actions.new(name); act.use_fake_user = True
    rig.animation_data.action = act; rig.animation_data.action_slot = act.slots.new('OBJECT', rig.name)
    for f, pose in enumerate(frames):
        for pb in rig.pose.bones:
            m = pose[pb.name]; pb.rotation_mode = 'QUATERNION'
            pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), m.to_quaternion(), m.to_scale()
            for path in ("location", "rotation_quaternion", "scale"): pb.keyframe_insert(path, frame=f, group=pb.name)
    act.frame_range = (0, len(frames) - 1); sc.frame_start, sc.frame_end = 0, len(frames) - 1
    bpy.ops.object.select_all(action='DESELECT'); rig.select_set(True); bpy.context.view_layer.objects.active = rig
    path = os.path.join(ANIM, "xi_%s.glb" % name)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_animation_mode='ACTIVE_ACTIONS',
        export_force_sampling=True, export_frame_range=False, export_materials='NONE', export_yup=True)
    root, nch = rename_glb(path, name); assert root == ["Xi_Rig"] and nch == 153, (name, root, nch)
    report[name] = {"frames": len(frames), "channels": nch}
    rig.animation_data.action = None

# --- previews (movie rig): before / front hold / up mid per form; plus an eye-level view of the hold ---
sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x, sc.render.resolution_y = 640, 640
sc.world = bpy.data.worlds.new("w")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
os.makedirs(PREV, exist_ok=True)
for sfx in FORMS:
    form = "cruise" if sfx else "normal"
    before = src["shield_hold"][0] if not sfx else lerp_left(cruise, src["shield_hold"][0], src["shield_hold"][0], 0)
    for label, pose in (("before", before), ("hold", built["shield_hold" + sfx][0]), ("up_mid", built["shield_up" + sfx][4])):
        apply(pose); C = P["Chest"].head.copy(); cam.data.type = 'ORTHO'; cam.data.ortho_scale = 0.9
        for v, d in (("front", Vector((0, -1, 0.05))), ("q34", Vector((0.9, -1, 0.3))), ("side", Vector((1, 0, 0.05)))):
            cam.location = C + d.normalized() * 3.0; cam.rotation_euler = (C - cam.location).to_track_quat('-Z', 'Y').to_euler()
            sc.render.filepath = os.path.join(PREV, "%s_%s_%s.png" % (form, label, v)); bpy.ops.render.render(write_still=True)
    apply(built["shield_hold" + sfx][0])
    cam.data.type = 'PERSP'; cam.data.lens = 14; cam.data.clip_start = 0.07   # start past the head shell
    cam.location = P["head"].head + Vector((0, -0.03, 0)); cam.rotation_euler = F.to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = os.path.join(PREV, "%s_hold_eye.png" % form); bpy.ops.render.render(write_still=True)
print("R7D" + json.dumps(report))
