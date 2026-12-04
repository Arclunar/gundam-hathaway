# MOT-002 clip builder. Run: blender -b --factory-startup --python build_mot002.py
# Each clip = existing base clip(s) (fly_*/dash_*) + armature-space rotation offsets.
# Axes (Blender, imported glTF): forward -Y, up +Z, left +X.
# +angle about X: trunk leans forward / thigh swings back / knee flexes / toes point down.
import bpy, json, math, os
from mathutils import Matrix

PROJ = r"D:\Life_Program\Hathaway"
SRC = os.path.join(PROJ, r"assets\models\xi\anim")
OUT = os.path.join(PROJ, r"assets\animation\xi")
PREV = os.path.join(PROJ, r"docs\references\motion\mot002")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
FPS = 30
X = (1.0, 0.0, 0.0)

def legs(th, sh, ft):
    return [(s, X, a) for b, a in (("Thigh", th), ("Shin", sh), ("Foot", ft)) for s in (b + ".L", b + ".R")]
def pair(b, a): return [(b + ".L", X, a), (b + ".R", X, a)]

# name: bases (averaged), loop seconds, offsets [(bone, axis, deg)] parent-first, breath(deg) on thighs
CLIPS = {
    "cruise_lean_mid": (["fly_f"], 2.0,
        legs(12, 10, 15) + [("Head", X, -6)] + pair("UpperArm", 8) + pair("Wing", 6) + pair("BinderBack", 8), 1.5),
    "cruise_lean_high": (["fly_f"], 2.0,
        legs(25, 6, 25) + [("Head", X, -12)] + pair("UpperArm", 15) + pair("LowerArm", 6) + pair("Wing", 12) + pair("BinderBack", 15), 1.0),
    "fly_u": (["fly_f"], 2.0,
        [("Spine", X, -3)] + legs(5, -4, 20) + [("Head", X, -8)], 1.5),
    "fly_d": (["fly_f"], 2.0,
        [("Spine", X, 4), ("Chest", X, 4)] + legs(-25, 40, -10) + [("Head", X, 6)] + pair("UpperArm", -8), 1.5),
    "dash_u": (["dash_f"], 0.4,
        [("Spine", X, -4.5)] + legs(7.5, -6, 30) + [("Head", X, -12)], 0.0),
    "dash_d": (["dash_f"], 0.4,
        [("Spine", X, 6), ("Chest", X, 6)] + legs(-37.5, 60, -15) + [("Head", X, 9)] + pair("UpperArm", -12), 0.0),
}

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.fps = FPS
report = {}

def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.data.objects if o not in before]

new = import_glb(os.path.join(SRC, "xi_fly_f.glb"))
arm = next(o for o in new if o.type == 'ARMATURE')
arm.name = "Xi_Rig"
base_actions = {"fly_f": arm.animation_data.action}
for n in ("dash_f",):
    objs = import_glb(os.path.join(SRC, "xi_%s.glb" % n))
    a = next(o for o in objs if o.type == 'ARMATURE')
    base_actions[n] = a.animation_data.action
    a.animation_data.action = None
    for o in objs: bpy.data.objects.remove(o, do_unlink=True)
for a in base_actions.values(): a.use_fake_user = True

bones = arm.data.bones
order = [b.name for b in bones]  # Blender keeps parents before children
desc = {b.name: [c.name for c in b.children_recursive] for b in bones}

def sample(action, u):
    # u in [0,1] over the source clip's own key range, so loops stay seamless
    arm.animation_data.action = action
    arm.animation_data.action_slot = action.slots[0]  # Blender 5: imported actions carry a slot for their original rig
    a, b = action.frame_range
    fr = a + u * (b - a)
    sc.frame_set(int(math.floor(fr)), subframe=fr % 1.0)
    bpy.context.view_layer.update()
    return {pb.name: pb.matrix.copy() for pb in arm.pose.bones}

def blend(ms):
    out = {}
    for n in ms[0]:
        loc = sum((m[n].to_translation() for m in ms), ms[0][n].to_translation() * 0) / len(ms)
        q = ms[0][n].to_quaternion()
        for m in ms[1:]: q = q.slerp(m[n].to_quaternion(), 1.0 / len(ms))
        out[n] = Matrix.Translation(loc) @ q.to_matrix().to_4x4()
    return out

def apply_offsets(M, offs, breath, t, length):
    w = math.sin(2 * math.pi * t / length)
    for bone, axis, deg in offs:
        if bone not in M: continue
        if breath and bone.startswith("Thigh"): deg += breath * w
        if breath and bone == "Head": deg += 0.6 * breath * w
        p = M[bone].to_translation()
        R = Matrix.Translation(p) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-p)
        for n in [bone] + desc[bone]: M[n] = R @ M[n]
    return M

def to_basis(M):
    out = {}
    for b in bones:
        if b.parent:
            rel = b.parent.matrix_local.inverted() @ b.matrix_local
            out[b.name] = rel.inverted() @ M[b.parent.name].inverted() @ M[b.name]
        else:
            out[b.name] = b.matrix_local.inverted() @ M[b.name]
    return out

built = {}
for name, (bases, length, offs, breath) in CLIPS.items():
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    nframes = int(round(length * FPS))
    arm.animation_data.action = None
    for f in range(nframes + 1):
        t = f / FPS
        M = blend([sample(base_actions[b], f / nframes) for b in bases])
        M = apply_offsets(M, offs, breath, t, length)
        basis = to_basis(M)
        arm.animation_data.action = act
        if arm.animation_data.action_slot is None: arm.animation_data.action_slot = act.slots.new('OBJECT', arm.name) if not act.slots else act.slots[0]
        for pb in arm.pose.bones:
            m = basis[pb.name]
            pb.rotation_mode = 'QUATERNION'
            pb.location = m.to_translation()
            pb.rotation_quaternion = m.to_quaternion()
            pb.scale = m.to_scale()
            for path in ("location", "rotation_quaternion", "scale"):
                pb.keyframe_insert(path, frame=f, group=pb.name)
    act.frame_range = (0, nframes)
    built[name] = act

# ---- export: armature + skin carrier only, one animation per file ----
os.makedirs(OUT, exist_ok=True)
for name, act in built.items():
    arm.animation_data.action = act
    arm.animation_data.action_slot = act.slots[0]
    sc.frame_start, sc.frame_end = 0, int(act.frame_range[1])
    bpy.ops.object.select_all(action='DESELECT')
    arm.select_set(True)
    for o in bpy.data.objects:
        if o.type == 'MESH' and o.find_armature() == arm: o.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "xi_%s.glb" % name), export_format='GLB',
        use_selection=True, export_animation_mode='ACTIVE_ACTIONS', export_force_sampling=True,
        export_frame_range=False, export_materials='NONE', export_yup=True)
    report[name] = {"frames": int(act.frame_range[1]), "seconds": act.frame_range[1] / FPS}

# ---- previews on the movie rig ----
objs = import_glb(MOVIE)
marm = next(o for o in objs if o.type == 'ARMATURE')
mismatch = []
for b in bones:
    mb = marm.data.bones.get(b.name)
    if mb is None: mismatch.append((b.name, "missing")); continue
    d = (mb.matrix_local.inverted() @ b.matrix_local)
    if d.to_translation().length > 1e-3 or d.to_quaternion().angle > math.radians(0.1):
        mismatch.append((b.name, round(d.to_translation().length, 4), round(math.degrees(d.to_quaternion().angle), 2)))
report["rest_mismatch_vs_movie"] = mismatch
fly = bpy.data.actions.get("fly")
if fly and marm.animation_data:
    marm.animation_data.action = fly
    if marm.animation_data.action_slot is None: marm.animation_data.action_slot = fly.slots[0]
    sc.frame_set(0)
    bpy.context.view_layer.update()
arm.hide_render = True
for o in bpy.data.objects:
    if o.type == 'MESH' and o.find_armature() == arm: o.hide_render = True

sc.render.engine = 'BLENDER_WORKBENCH'
sc.display.shading.light = 'STUDIO'
sc.display.shading.color_type = 'MATERIAL'
sc.render.resolution_x, sc.render.resolution_y = 640, 720
sc.render.film_transparent = False
world = bpy.data.worlds.new("w"); sc.world = world
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.25
os.makedirs(PREV, exist_ok=True)
views = {"side": ((2.5, 0.0, 0.45), (math.radians(90), 0, math.radians(90))),
         "rear34": ((1.6, 1.9, 0.75), (math.radians(80), 0, math.radians(140)))}
for name in ["fly_f"] + list(built):
    act = base_actions["fly_f"] if name == "fly_f" else built[name]
    marm.animation_data.action = act
    marm.animation_data.action_slot = act.slots[0]  # Blender 5: slot was created for the export rig
    sc.frame_set(int(act.frame_range[1] // 4))
    for v, (loc, rot) in views.items():
        cam.location, cam.rotation_euler = loc, rot
        sc.render.filepath = os.path.join(PREV, "%s_%s.png" % (name, v))
        bpy.ops.render.render(write_still=True)
import struct
def rename_glb(path, name):
    b = open(path, "rb").read()
    n = struct.unpack_from("<I", b, 12)[0]
    g = json.loads(b[20:20 + n]); g["animations"][0]["name"] = name
    js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    rest = b[20 + n:]
    out = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest
    open(path, "wb").write(out)
for name in built: rename_glb(os.path.join(OUT, "xi_%s.glb" % name), name)
print("MOT002" + json.dumps(report))
