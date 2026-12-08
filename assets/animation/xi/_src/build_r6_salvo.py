# R6 r2: full missile salvo, folded pose (film refs, local only: 全弹发射_前臂膝部.png, 导弹发射膝部和后裙甲*.png).
# User 2026-12-08: knees bent hard so the knee slots face forward; elbows bent and turned out so the elbow-end slots face forward.
# Output = bone-subset OVERRIDE clip (arms, legs, Chest) at full weight incl. per-shot recoil; the enter/hold/exit
# envelope is applied at runtime (see docs/references/motion/r6_missile_salvo.md), so one clip serves both forms.
# Run: blender -b --factory-startup --python build_r6_salvo.py
import bpy, json, math, os, struct
from mathutils import Matrix, Quaternion, Vector
from mathutils import kdtree

PROJ = r"D:\Life_Program\Hathaway"
ANIM = os.path.join(PROJ, r"assets\animation\xi")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
PREV = os.path.join(PROJ, r"docs\references\motion\r6")
OUT = os.path.join(ANIM, "xi_msl_salvo.glb")
FPS = 120                      # dense enough for 37.5 ms ripple + 40 ms recoil
LENGTH = 1.25
SHOT0, GAP = 0.24, 0.0375
ORDER = ["knee_L", "knee_R", "arm_L", "arm_R"]   # x3 rounds = 12 shots
RECOIL_DEG = 1.5
BONES = ["Chest", "UpperArm.L", "UpperArm.R", "LowerArm.L", "LowerArm.R", "Thigh.L", "Thigh.R", "Shin.L", "Shin.R"]
F, U = Vector((0, -1, 0)), Vector((0, 0, 1))      # armature: forward -Y, up +Z, left +X

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = FPS

def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]

movie = imp(MOVIE)
marm = next(o for o in movie if o.type == 'ARMATURE'); marm.name = "Xi_Rig_movie"
meshes = [o for o in movie if o.type == 'MESH']
def P(n): return marm.pose.bones[n]
def upd(): bpy.context.view_layer.update()

def set_action_pose(name):
    a = bpy.data.actions[name]
    marm.animation_data.action = a; marm.animation_data.action_slot = a.slots[0]
    sc.frame_set(0); upd(); pose = {pb.name: pb.matrix_basis.copy() for pb in marm.pose.bones}
    marm.animation_data.action = None
    for pb in marm.pose.bones: pb.matrix_basis = pose[pb.name]
    upd(); return pose

def rot_about_head(n, q):
    m = P(n).matrix; h = m.to_translation()
    P(n).matrix = Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ m; upd()

def aim(n, child, d):
    cur = (P(child).head - P(n).head).normalized()
    rot_about_head(n, cur.rotation_difference(d.normalized()))

UA = tuple(float(v) for v in os.environ.get("R6_UA", "0.45,0.75,0.48").split(","))
ARM_FLEX = float(os.environ.get("R6_FLEX", "125"))               # elbow bend: forearm folds back so the elbow end (launcher face) points forward
THIGH_RAISE, THIGH_OUT, KNEE_FLEX = float(os.environ.get("R6_THIGH", "60")), 0.12, float(os.environ.get("R6_KNEE", "108"))   # film (导弹发射膝部和后裙甲*.png): deep knee bend, knees close

def local_axis_world(n, i):
    return (P(n).matrix.to_3x3() @ Vector([1 if k == i else 0 for k in range(3)])).normalized()

def hinge_flex(n, child, deg):
    """Bend n about its own local X (hinge); sign from ELBOW_SIGN so the forearm folds to its front side."""
    rot_about_head(n, Quaternion(local_axis_world(n, 0), math.radians(ELBOW_SIGN[n] * deg)))

ROLL = {}
def build_pose():
    """Folded salvo pose on top of the rig's REST torso (local results are torso-relative)."""
    for pb in marm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
    upd()
    for s, out in (("L", Vector((1, 0, 0))), ("R", Vector((-1, 0, 0)))):
        # upper arm forward-out-down so the elbow sits ahead of the chest, wide
        ua = (F * UA[0] + out * UA[1] - U * UA[2]).normalized()
        aim("UpperArm." + s, "LowerArm." + s, ua)
        hinge_flex("LowerArm." + s, "Hand." + s, ARM_FLEX)
        # roll the upper arm about its own axis ("elbow turned out to the front"): pick the roll whose forearm
        # points most back-up, i.e. the elbow end faces forward
        want = (-F * 0.75 + U * 0.6 + out * 0.1).normalized(); best = None
        for k in range(72):
            rot_about_head("UpperArm." + s, Quaternion(ua, math.radians(5)))
            d = (P("Hand." + s).head - P("LowerArm." + s).head).normalized().dot(want)
            if best is None or d > best[0]: best = (d, k)
        rot_about_head("UpperArm." + s, Quaternion(ua, math.radians(5 * (best[1] + 1)))); ROLL[s] = 5 * (best[1] + 1)
        # thigh raised forward, knees close; shin folded back hard so the kneecap (launcher) faces forward
        th = (F * math.sin(math.radians(THIGH_RAISE)) - U * math.cos(math.radians(THIGH_RAISE))) + out * THIGH_OUT
        aim("Thigh." + s, "Shin." + s, th)
        sh = Quaternion(Vector((1, 0, 0)), math.radians(KNEE_FLEX)) @ th.normalized()   # +X swings forward-down -> back-down
        aim("Shin." + s, "Foot." + s, sh)
    rot_about_head("Chest", Quaternion(Vector((1, 0, 0)), math.radians(-8)))   # top moves +Y = backward
    return {n: P(n).matrix_basis.copy() for n in BONES}

# at rest, find which way about local X bends the elbow forward (hand moves -Y); assert X really is the hinge
for pb in marm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
upd(); ELBOW_SIGN = {}
for s_ in "LR":
    n, c = "LowerArm." + s_, "Hand." + s_; h0 = P(c).head.copy()
    rot_about_head(n, Quaternion(local_axis_world(n, 0), math.radians(10))); d = P(c).head - h0
    P(n).matrix_basis = Matrix.Identity(4); upd()
    assert abs(d.y) > 2 * abs(d.x), ("local X is not the elbow hinge", s_, tuple(d))
    ELBOW_SIGN[n] = 1 if d.y < 0 else -1

target = build_pose()
assert (P("Foot.L").head - P("Shin.L").head).y > 0, "shin must tuck back"
assert (P("Neck").head - P("Chest").head).y > 0, "chest must lean back"
DIRS = {}
for s_, ox in (("L", 1), ("R", -1)):
    for n, c in (("UpperArm", "LowerArm"), ("LowerArm", "Hand"), ("Thigh", "Shin"), ("Shin", "Foot")):
        d = (P(c + "." + s_).head - P(n + "." + s_).head).normalized()
        DIRS[n + "." + s_] = {"fwd": round(-d.y, 2), "out": round(d.x * ox, 2), "up": round(d.z, 2)}
    DIRS["elbow_deg." + s_] = round(math.degrees((P("LowerArm." + s_).head - P("UpperArm." + s_).head).angle(P("Hand." + s_).head - P("LowerArm." + s_).head)), 1)
# knee tip = outer bisector of the knee angle; knee end face = calibrated port decal normal (fx.gd PORT_DECALS, Shin-local)
B2G = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))
_b = open(MOVIE, "rb").read(); _n = struct.unpack_from("<I", _b, 12)[0]; _g = json.loads(_b[20:20 + _n])
_par = {c: i for i, nd in enumerate(_g["nodes"]) for c in nd.get("children", [])}
def _nrot(nd): q = nd.get("rotation", [0, 0, 0, 1]); return Quaternion((q[3], q[0], q[1], q[2])).to_matrix()
def _grot(name):
    i = next(k for k, nd in enumerate(_g["nodes"]) if nd["name"] == name); R = _nrot(_g["nodes"][i])
    while i in _par: i = _par[i]; R = _nrot(_g["nodes"][i]) @ R
    return R
KNEE_DECAL_Y = {"L": Vector((0.0140651287511, -0.01208933629096, -0.02974091470242)), "R": Vector((-0.01406514830887, -0.01208933256567, -0.02974090538919))}
KNEE = {}
for s_ in "LR":
    A_, J_, C_ = (P(n + "." + s_).head for n in ("Thigh", "Shin", "Foot"))
    bis = ((J_ - A_).normalized() + (J_ - C_).normalized()).normalized()
    Kc = (B2G @ marm.data.bones["Shin." + s_].matrix_local.to_3x3()).inverted() @ _grot("Shin." + s_)
    dn = (B2G.transposed() @ B2G @ P("Shin." + s_).matrix.to_3x3() @ Kc @ KNEE_DECAL_Y[s_]).normalized()
    KNEE[s_] = {"tip_bisector(fwd,up)": [round(-bis.y, 3), round(bis.z, 3)], "end_face_normal(fwd,up)": [round(-dn.y, 3), round(dn.z, 3)],
                "knee_ahead_of_foot": round(C_.y - J_.y, 3), "foot_minus_hips_z": round(C_.z - P("Hips").head.z, 3), "foot_behind_hips": round(C_.y - P("Hips").head.y, 3)}
for s_ in "LR":   # elbow end must lead: elbow ahead of hand and of shoulder
    assert P("LowerArm." + s_).head.y < P("Hand." + s_).head.y and P("LowerArm." + s_).head.y < P("UpperArm." + s_).head.y, s_

# --- recoil: launcher bone kicks back 1.5 deg, 10 ms attack, back to 0 at 40 ms ---
def kick(dt):
    if dt < 0: return 0.0
    return dt / 0.01 if dt < 0.01 else max(0.0, 1 - (dt - 0.01) / 0.03)
SIGN = {}
shots = [(SHOT0 + k * GAP, ORDER[k % 4], k // 4) for k in range(12)]
def recoil_q(bone, t):
    kind = {"Thigh.L": "knee_L", "Thigh.R": "knee_R", "UpperArm.L": "arm_L", "UpperArm.R": "arm_R"}.get(bone)
    if not kind: return Quaternion()
    a = max(kick(t - ts) for ts, kd, _ in shots if kd == kind)
    # local X axis = hinge-ish; sign so the launcher end moves back (+Y)
    return Quaternion(Vector((1, 0, 0)), math.radians(SIGN.get(bone, 1) * RECOIL_DEG * a))

# calibrate recoil sign per bone so the launcher end moves backward (+Y), then assert it
def end_y(bone, end, q):
    m = target[bone]; P(bone).matrix_basis = Matrix.LocRotScale(m.to_translation(), m.to_quaternion() @ q, m.to_scale()); upd()
    y = P(end).head.y; P(bone).matrix_basis = m; upd(); return y
for bone, end in (("UpperArm.L", "LowerArm.L"), ("UpperArm.R", "LowerArm.R"), ("Thigh.L", "Shin.L"), ("Thigh.R", "Shin.R")):
    SIGN[bone] = 1 if end_y(bone, end, Quaternion(Vector((1, 0, 0)), math.radians(5))) > end_y(bone, end, Quaternion()) else -1
for bone, end in (("UpperArm.L", "LowerArm.L"), ("UpperArm.R", "LowerArm.R"), ("Thigh.L", "Shin.L"), ("Thigh.R", "Shin.R")):
    t_peak = next(ts for ts, kd, _ in shots if kd == {"UpperArm.L": "arm_L", "UpperArm.R": "arm_R", "Thigh.L": "knee_L", "Thigh.R": "knee_R"}[bone]) + 0.01
    y0 = P(end).head.y
    P(bone).matrix_basis = Matrix.LocRotScale(target[bone].to_translation(), target[bone].to_quaternion() @ recoil_q(bone, t_peak), target[bone].to_scale()); upd()
    y1 = P(end).head.y; P(bone).matrix_basis = target[bone]; upd()
    assert y1 > y0, (bone, y0, y1)

# --- export on the stripped rig ---
objs = imp(os.path.join(ANIM, "xi_shield_up.glb"))
rig = next(o for o in objs if o.type == 'ARMATURE'); rig.animation_data.action = None
rig.name = "Xi_Rig"; assert rig.name == "Xi_Rig", rig.name
act = bpy.data.actions.new("msl_salvo"); act.use_fake_user = True
rig.animation_data.action = act; rig.animation_data.action_slot = act.slots.new('OBJECT', rig.name)
nf = int(round(LENGTH * FPS))
for f in range(nf + 1):
    t = f / FPS
    for n in BONES:
        pb = rig.pose.bones[n]; pb.rotation_mode = 'QUATERNION'; m = target[n]
        pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), m.to_quaternion() @ recoil_q(n, t), m.to_scale()
        for path in ("location", "rotation_quaternion", "scale"): pb.keyframe_insert(path, frame=f, group=n)
act.frame_range = (0, nf); sc.frame_start, sc.frame_end = 0, nf
bpy.ops.object.select_all(action='DESELECT'); rig.select_set(True); bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_animation_mode='ACTIVE_ACTIONS',
    export_force_sampling=True, export_frame_range=False, export_materials='NONE', export_yup=True)
b = open(OUT, "rb").read(); n = struct.unpack_from("<I", b, 12)[0]; g = json.loads(b[20:20 + n])
a = g["animations"][0]; a["name"] = "msl_salvo"
keep = [c for c in a["channels"] if g["nodes"][c["target"]["node"]]["name"] in BONES]
used = sorted({c["sampler"] for c in keep}); remap = {o: i for i, o in enumerate(used)}
a["samplers"] = [a["samplers"][i] for i in used]
for c in keep: c["sampler"] = remap[c["sampler"]]
a["channels"] = keep
js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4); rest = b[20 + n:]
open(OUT, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)
report = {"knee": KNEE, "dirs": DIRS, "roll": ROLL, "root": [g["nodes"][i]["name"] for i in g["scenes"][0]["nodes"]],
          "bones": sorted({g["nodes"][c["target"]["node"]]["name"] for c in keep}), "frames": nf + 1, "fps": FPS,
          "shots": [(round(ts, 4), kd, tube) for ts, kd, tube in shots]}

# --- previews + interference on the movie rig: normal (fly) and cruise (cruise_idle) bases ---
for o in objs:
    if o.type == 'MESH': o.hide_render = True
POSED = {"UpperArm.L", "UpperArm.R", "LowerArm.L", "LowerArm.R", "Hand.L", "Hand.R", "hand_L", "hand_R", "shield_L",
         "Weapon.R", "Thigh.L", "Thigh.R", "Shin.L", "Shin.R", "Foot.L", "Foot.R", "Toe.L", "Toe.R"}
def contacts(detail=False):
    deps = bpy.context.evaluated_depsgraph_get(); mv, ob, og = [], [], []
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh(); names = [gg.name for gg in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = o.data.vertices[i].groups
            if not gs or i % 3: continue
            gname = names[max(gs, key=lambda x: x.weight).group]
            if gname in POSED: mv.append((ev.matrix_world @ v.co, gname))
            else: ob.append(ev.matrix_world @ v.co); og.append(gname)
        ev.to_mesh_clear()
    kd = kdtree.KDTree(len(ob))
    for i, p in enumerate(ob): kd.insert(p, i)
    kd.balance(); hits = {}
    for p, gname in mv:
        _, j, d = kd.find(p)
        if d < 0.004: k = gname + ">" + og[j]; hits[k] = hits.get(k, 0) + 1
    if detail: return dict(sorted(hits.items(), key=lambda x: -x[1])[:12])
    return sum(hits.values())
sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x, sc.render.resolution_y = 720, 720
sc.world = bpy.data.worlds.new("w")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 0.95
os.makedirs(PREV, exist_ok=True)
for pb in marm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
upd(); C = marm.matrix_world @ P("Hips").head   # frame on the hips
def look(dirv, dist=3.0):
    loc = C + dirv.normalized() * dist
    return loc, (C - loc).to_track_quat('-Z', 'Y').to_euler()
views = {"front_low": look(Vector((0, -1, -0.12))), "front_high": look(Vector((0, -1, 0.35))),
         **({"top_dbg": look(Vector((0.0, -0.3, 1))), "rsh_dbg": look(Vector((-1, -0.6, 0.5))), "knee_dbg": look(Vector((0, -1, 0.35)))} if os.environ.get("R6_DBG") else {}), "q34": look(Vector((0.8, -1, 0.3))), "side": look(Vector((1, 0, 0.05)))}
H_UNITS = 0.9814                      # SuitProfile XI model_native_height (= 28 m target_height)
def launch_points():
    """Muzzle face = mean of the 1% skinned verts furthest out along the joint bisector (knee / elbow), relative to
    the Shin / LowerArm origin, in the body frame (fwd = -Y, up = +Z, out = toward that side)."""
    deps = bpy.context.evaluated_depsgraph_get(); pts = {}
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh(); names = [gg.name for gg in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = o.data.vertices[i].groups
            if gs: pts.setdefault(names[max(gs, key=lambda x: x.weight).group], []).append(ev.matrix_world @ v.co)
        ev.to_mesh_clear()
    W = marm.matrix_world; out = {}
    for s_, ox in (("L", 1), ("R", -1)):
        for slot, a, j, c, grp in (("knee", "Thigh", "Shin", "Foot", ("Shin",)), ("elbow", "UpperArm", "LowerArm", "Hand", ("LowerArm",))):
            A, J, C = (W @ P(n + "." + s_).head for n in (a, j, c))
            bis = ((J - A).normalized() + (J - C).normalized()).normalized()
            if slot == "elbow":   # LowerArm weights also carry the shield / hand: stay close to the elbow
                cand = [p for p in pts.get("LowerArm." + s_, []) if (p - J).length < 0.08]
            else:                 # the leg mesh sits outboard of the bones (tripo bind): centre on the mesh, not the bone
                near = [p for g_ in ("Thigh", "Shin") for p in pts.get(g_ + "." + s_, []) if (p - J).length < 0.15]
                xc = sum(p.x for p in near) / len(near)
                cand = [p for p in near if abs(p.x - xc) < 0.015]
            cand.sort(key=lambda p: -(p - J).dot(bis)); top = cand[:max(5, len(cand) // 100)]
            m = sum(top, Vector()) / len(top); d = m - J
            f = lambda v: {"fwd": round(-v.y, 4), "up": round(v.z, 4), "out": round(v.x * ox, 4)}
            out[slot + "_" + s_] = {"bone": j + "." + s_, "offset_units": f(d), "offset_h": {k: round(x / H_UNITS, 4) for k, x in f(d).items()},
                                    "offset_m": {k: round(x / H_UNITS * 28, 2) for k, x in f(d).items()}, "fire_dir": {k: round(x, 2) for k, x in f(bis).items()}, "n": len(top)}
    return out

STICKS = []
def sticks():
    for o in STICKS: bpy.data.objects.remove(o)
    STICKS.clear()
    if not os.environ.get("R6_DBG"): return
    cols = {"UpperArm": (1, 0.2, 0.2, 1), "LowerArm": (1, 0.8, 0.1, 1), "Thigh": (0.2, 0.5, 1, 1), "Shin": (0.1, 1, 0.4, 1)}
    for n, c in (("UpperArm", "LowerArm"), ("LowerArm", "Hand"), ("Thigh", "Shin"), ("Shin", "Foot")):
        for s_ in "LR":
            a, b = marm.matrix_world @ P(n + "." + s_).head, marm.matrix_world @ P(c + "." + s_).head
            bpy.ops.mesh.primitive_cylinder_add(radius=0.012, depth=(b - a).length, location=(a + b) / 2)
            o = bpy.context.active_object; o.rotation_euler = (b - a).to_track_quat('Z', 'Y').to_euler(); o.color = cols[n]
            if s_ == "L": o.scale = (1.6, 1.6, 1)
            STICKS.append(o)
if os.environ.get("R6_DBG"):
    sc.display.shading.color_type = 'OBJECT'; sc.display.shading.show_xray = os.environ.get('R6_DBG') == 'x'; sc.display.shading.xray_alpha = 0.35
    for o in meshes: o.color = (0.7, 0.7, 0.7, 1)
for form, act_name in (("normal", "fly"), ("cruise", "cruise_idle")):
    base = set_action_pose(act_name)
    report["contacts_%s_base" % form] = contacts()
    for n in BONES: P(n).matrix_basis = target[n]
    upd(); report["launch_%s" % form] = LP = launch_points()
    if os.environ.get("R6_DBG") and form == "normal":
        for k, v in LP.items():
            J = marm.matrix_world @ P(v["bone"]).head; o_ = v["offset_units"]; ox = 1 if k.endswith("L") else -1
            m = J + Vector((o_["out"] * ox, -o_["fwd"], o_["up"]))
            for loc, col, r in ((m, (1, 0, 1, 1), 0.02), (J, (0, 1, 1, 1), 0.012)):
                bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc); bpy.context.active_object.color = col
    report["contacts_%s_salvo" % form] = contacts(); report["detail_%s" % form] = contacts(True)
    for pb in marm.pose.bones: pb.matrix_basis = base[pb.name]
    upd(); report["detail_%s_base" % form] = contacts(True)
    for label, pose in (("base", base), ("salvo", None)):
        if pose:
            for pb in marm.pose.bones: pb.matrix_basis = pose[pb.name]
        else:
            for pb in marm.pose.bones: pb.matrix_basis = base[pb.name]
            for n in BONES: P(n).matrix_basis = target[n]
        upd(); sticks()
        for v, (loc, rot) in views.items():
            cam.location, cam.rotation_euler = loc, rot
            sc.render.filepath = os.path.join(PREV, "%s_%s_%s.png" % (form, label, v)); bpy.ops.render.render(write_still=True)
print("R6" + json.dumps(report))
