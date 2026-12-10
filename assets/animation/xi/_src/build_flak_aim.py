# FLAK-ARM (user 2026-12-10): key 1 air-burst flak fired from the shield's lower end, left arm raised forward.
# Film ref (local only): work/xi/flak_arm/flak_arm_reference_user_film_frame.webp - left arm level forward, shield along
# the forearm, its lower end pointing down-range. Output = bone-subset OVERRIDE clip (UpperArm.L, LowerArm.L) at full
# weight incl. the recoil; raise / hold / lower envelope is applied at runtime like MissileSalvoModifier, so one clip
# serves both forms. Spec: docs/references/motion/flak_aim.md.
# Run: blender -b --factory-startup --python build_flak_aim.py
import bpy, json, math, os, struct
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils import kdtree

PROJ = r"D:\Life_Program\Hathaway"
ANIM = os.path.join(PROJ, r"assets\animation\xi")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
PREV = os.path.join(PROJ, r"docs\references\motion\flak_aim")
OUT = os.path.join(ANIM, "xi_flak_aim.glb")
FPS, LENGTH = 120, 0.80
RAISE_END, SHOT_T, HOLD_END = 0.15, 0.15, 0.40        # raise 0->0.15 ease-out, fire at 0.15, lower 0.40->0.80
RECOIL_DEG, RECOIL_IN, RECOIL_OUT = 3.0, 0.015, 0.12   # shoulder kick (upper arm swings the shield tip up/back)
BONES = ["UpperArm.L", "LowerArm.L"]
SHIELD_PARTS = {"tripo_part_9", "tripo_part_10", "tripo_part_37"}   # rigid on LowerArm.L (R7-D probe)
F, U, LEFTV = Vector((0, -1, 0)), Vector((0, 0, 1)), Vector((1, 0, 0))   # armature: fwd -Y, up +Z, left +X
UA_DIR = (F * 0.93 + LEFTV * 0.30 + U * 0.10).normalized()              # upper arm forward, a little out / up
FACE = (LEFTV * 0.8 + U * 0.6).normalized()                              # shield face turned out-and-up (film)

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = FPS
def imp(p):
    b = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p); return [o for o in bpy.data.objects if o not in b]
def upd(): bpy.context.view_layer.update()
movie = imp(MOVIE)
marm = next(o for o in movie if o.type == 'ARMATURE'); marm.name = "Xi_Rig_movie"
meshes = [o for o in movie if o.type == 'MESH' and o.parent == marm]   # skip the stray Icosphere
for o in movie:
    if o.type == 'MESH' and o not in meshes: o.hide_render = True
P = marm.pose.bones
def base_pose(name):
    a = bpy.data.actions[name]; marm.animation_data.action = a; marm.animation_data.action_slot = a.slots[0]
    sc.frame_set(0); upd(); pose = {pb.name: pb.matrix_basis.copy() for pb in P}; marm.animation_data.action = None; return pose
BASES = {"normal": base_pose("fly"), "cruise": base_pose("cruise_idle")}
def apply(pose):
    for pb in P:
        if pb.name in pose: pb.matrix_basis = pose[pb.name]
    upd()

def shield_pts():
    deps = bpy.context.evaluated_depsgraph_get(); out = []
    for o in meshes:
        if o.name not in SHIELD_PARTS: continue
        ev = o.evaluated_get(deps); me = ev.to_mesh()
        out += [ev.matrix_world @ v.co for v in me.vertices]; ev.to_mesh_clear()
    return out
def shield_frame():
    pts = shield_pts(); A = np.array([tuple(p) for p in pts]); c = A.mean(0); w, V = np.linalg.eigh(np.cov((A - c).T))
    c, n, l = Vector(c), Vector(V[:, 0]), Vector(V[:, 2])
    ax = P["LowerArm.L"].matrix.to_3x3() @ Vector((0, 1, 0))        # elbow -> wrist
    if l.dot(ax) < 0: l = -l                                         # +l = the shield's lower end (wrist side)
    e = P["LowerArm.L"].head; foot = e + ax * (c - e).dot(ax)
    if n.dot(c - foot) < 0: n = -n                                   # outer face
    tip = sorted(pts, key=lambda p: -(p - c).dot(l)); tip = tip[:max(20, len(tip) // 100)]
    return c, n.normalized(), l.normalized(), sum(tip, Vector()) / len(tip)

def rot_about_head(n, q):
    m = P[n].matrix; h = m.to_translation(); P[n].matrix = Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ m; upd()
def frame_from(nv, lv):
    lv = (lv - nv * lv.dot(nv)).normalized(); return Matrix((lv, nv, lv.cross(nv))).transposed()

# --- solve on the normal base: upper arm aimed, then the forearm turned so the shield's lower end points straight ahead ---
apply(BASES["normal"])
c, n, l, tip = shield_frame()
MLi = P["LowerArm.L"].matrix.inverted(); n_loc, l_loc = (MLi.to_3x3() @ n).normalized(), (MLi.to_3x3() @ l).normalized()
cur = (P["LowerArm.L"].head - P["UpperArm.L"].head).normalized()
rot_about_head("UpperArm.L", cur.rotation_difference(UA_DIR))
FACE_P = (FACE - F * FACE.dot(F)).normalized()
P["LowerArm.L"].matrix = Matrix.Translation(P["LowerArm.L"].head) @ (frame_from(FACE_P, F) @ frame_from(n_loc, l_loc).inverted()).to_4x4(); upd()
target = {b: P[b].matrix_basis.copy() for b in BONES}

# --- recoil: rotate UpperArm about its head so the shield tip moves up/back; sign calibrated, then asserted ---
def kick(dt):
    if dt < 0: return 0.0
    return dt / RECOIL_IN if dt < RECOIL_IN else max(0.0, 1 - (dt - RECOIL_IN) / RECOIL_OUT)
def tip_after(deg):
    m = target["UpperArm.L"]; P["UpperArm.L"].matrix_basis = Matrix.LocRotScale(m.to_translation(), m.to_quaternion() @ Quaternion((1, 0, 0), math.radians(deg)), m.to_scale()); upd()
    t_ = shield_frame()[3]; P["UpperArm.L"].matrix_basis = m; upd(); return t_
t0 = tip_after(0); SIGN = 1 if (tip_after(5) - t0).z > 0 else -1
assert (tip_after(SIGN * RECOIL_DEG) - t0).z > 0, "recoil must lift the shield tip"
def recoil_q(t): return Quaternion((1, 0, 0), math.radians(SIGN * RECOIL_DEG * kick(t - SHOT_T)))

# --- measure per form: fire axis, muzzle in LowerArm.L bone-local (Godot), contacts ---
B2G = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0))); G2B = B2G.transposed()
_b = open(MOVIE, "rb").read(); _n = struct.unpack_from("<I", _b, 12)[0]; _g = json.loads(_b[20:20 + _n])
_par = {cc: i for i, nd in enumerate(_g["nodes"]) for cc in nd.get("children", [])}
def _nrot(nd): q = nd.get("rotation", [0, 0, 0, 1]); return Quaternion((q[3], q[0], q[1], q[2])).to_matrix()
def _grot(name):
    i = next(k for k, nd in enumerate(_g["nodes"]) if nd["name"] == name); R = _nrot(_g["nodes"][i])
    while i in _par: i = _par[i]; R = _nrot(_g["nodes"][i]) @ R
    return R
K = (B2G @ marm.data.bones["LowerArm.L"].matrix_local.to_3x3()).inverted() @ _grot("LowerArm.L")
def godot_bone():   # posed LowerArm.L Godot bone frame, expressed in Blender armature coords
    return G2B @ B2G @ P["LowerArm.L"].matrix.to_3x3() @ K, P["LowerArm.L"].head.copy()
POSED = {"UpperArm.L", "LowerArm.L", "Hand.L", "hand_L", "shield_L"}
def contacts():
    deps = bpy.context.evaluated_depsgraph_get(); mv, ob = [], []
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh(); names = [g.name for g in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = o.data.vertices[i].groups
            if not gs or i % 3: continue
            (mv if names[max(gs, key=lambda x: x.weight).group] in POSED else ob).append(ev.matrix_world @ v.co)
        ev.to_mesh_clear()
    kd = kdtree.KDTree(len(ob))
    for i, p in enumerate(ob): kd.insert(p, i)
    kd.balance(); return sum(kd.find(p)[2] < 0.004 for p in mv)
def fu(v): return {"fwd": round(-v.y, 3), "up": round(v.z, 3), "left": round(v.x, 3)}
report = {"recoil_sign": SIGN}
for form, base in BASES.items():
    apply(base); report[form + "_contacts_base"] = contacts()
    apply({**base, **target}); c, n, l, tip = shield_frame(); R, O = godot_bone()
    report[form] = {"fire_axis": fu(l), "shield_face": fu(n), "muzzle_rel_shoulder_units": fu(tip - P["UpperArm.L"].head),
        "elbow_deg": round(math.degrees((P["LowerArm.L"].head - P["UpperArm.L"].head).angle(P["Hand.L"].head - P["LowerArm.L"].head)), 1),
        "muzzle_bone_local": [round(x, 5) for x in R.inverted() @ (tip - O)], "fire_bone_local": [round(x, 4) for x in (R.inverted() @ l).normalized()],
        "contacts": contacts()}
    assert l.dot(F) > 0.97, (form, "shield lower end must point forward", tuple(l))

# --- export on the stripped rig ---
objs = imp(os.path.join(ANIM, "xi_shield_up.glb"))
rig = next(o for o in objs if o.type == 'ARMATURE'); rig.animation_data.action = None
for o in objs:
    if o.type == 'MESH': o.hide_render = True
rig.name = "Xi_Rig"; assert rig.name == "Xi_Rig", rig.name
act = bpy.data.actions.new("flak_aim"); act.use_fake_user = True
rig.animation_data.action = act; rig.animation_data.action_slot = act.slots.new('OBJECT', rig.name)
nf = int(round(LENGTH * FPS))
for f in range(nf + 1):
    for b in BONES:
        pb = rig.pose.bones[b]; pb.rotation_mode = 'QUATERNION'; m = target[b]
        q = m.to_quaternion() @ (recoil_q(f / FPS) if b == "UpperArm.L" else Quaternion())
        pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), q, m.to_scale()
        for path in ("location", "rotation_quaternion", "scale"): pb.keyframe_insert(path, frame=f, group=b)
act.frame_range = (0, nf); sc.frame_start, sc.frame_end = 0, nf
bpy.ops.object.select_all(action='DESELECT'); rig.select_set(True); bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_animation_mode='ACTIVE_ACTIONS',
    export_force_sampling=True, export_frame_range=False, export_materials='NONE', export_yup=True)
b = open(OUT, "rb").read(); n_ = struct.unpack_from("<I", b, 12)[0]; g = json.loads(b[20:20 + n_])
a = g["animations"][0]; a["name"] = "flak_aim"
keep = [ch for ch in a["channels"] if g["nodes"][ch["target"]["node"]]["name"] in BONES]
used = sorted({ch["sampler"] for ch in keep}); remap = {o: i for i, o in enumerate(used)}
a["samplers"] = [a["samplers"][i] for i in used]
for ch in keep: ch["sampler"] = remap[ch["sampler"]]
a["channels"] = keep
js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4); rest = b[20 + n_:]
open(OUT, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)
report["root"] = [g["nodes"][i]["name"] for i in g["scenes"][0]["nodes"]]; assert report["root"] == ["Xi_Rig"]
report["channels"] = sorted({g["nodes"][ch["target"]["node"]]["name"] for ch in keep}); report["keys"] = nf + 1

# --- previews: base vs hold, both forms; muzzle marked ---
sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = sc.render.resolution_y = 640
sc.world = bpy.data.worlds.new("w"); sc.display.shading.color_type = 'OBJECT'
for o in meshes: o.color = (0.75, 0.75, 0.75, 1)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.1
os.makedirs(PREV, exist_ok=True)
for form, base in BASES.items():
    for label, pose in (("base", base), ("hold", {**base, **target})):
        apply(pose); mk = []
        if label == "hold":
            tip = shield_frame()[3]; bpy.ops.mesh.primitive_uv_sphere_add(radius=0.012, location=tip); mk.append(bpy.context.active_object); mk[-1].color = (1, 0, 1, 1)
        C = P["Chest"].head.copy()
        for v, d in (("front", Vector((0, -1, 0.1))), ("left_side", Vector((1, 0, 0.1))), ("q34", Vector((1, -0.9, 0.35)))):
            cam.location = C + d.normalized() * 3; cam.rotation_euler = (C - cam.location).to_track_quat('-Z', 'Y').to_euler()
            sc.render.filepath = os.path.join(PREV, "flak_aim_%s_%s_%s.png" % (form, label, v)); bpy.ops.render.render(write_still=True)
        for o in mk: bpy.data.objects.remove(o)
print("FLAK" + json.dumps(report))
