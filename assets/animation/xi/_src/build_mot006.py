# MOT-006 shield clips cut from xi_shield.glb. Run: blender -b --factory-startup --python build_mot006.py
# Source keys (30 fps, Blender frames 1..56): rise 1..9, plateau 9..48 (body drift <0.05 deg), lower 48..56.
import bpy, json, math, os, struct
from mathutils import Matrix

PROJ = r"D:\Life_Program\Hathaway"
SRC = os.path.join(PROJ, r"assets\models\xi\anim\xi_shield.glb")
OUT = os.path.join(PROJ, r"assets\animation\xi")
PREV = os.path.join(PROJ, r"docs\references\motion\mot006")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
FPS = 30
X = (1.0, 0.0, 0.0)
# name: (source frames sampled per output frame, loop, micro-offsets)
CLIPS = {
    "shield_up": ([1 + i for i in range(9)], False),
    "shield_hold": ([9] * 61, True),
    "shield_down": ([48 + i for i in range(9)], False),
}
HOLD_MICRO = [("UpperArm.L", X, 0.5), ("LowerArm.L", X, 0.3)]  # deg, 2.0 s sine; keeps the guard alive

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.fps = FPS

def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.data.objects if o not in before]

arm = next(o for o in import_glb(SRC) if o.type == 'ARMATURE')
arm.name = "Xi_Rig"
src = arm.animation_data.action
src.use_fake_user = True
bones = arm.data.bones
desc = {b.name: [c.name for c in b.children_recursive] for b in bones}

def sample(frame):
    arm.animation_data.action = src
    arm.animation_data.action_slot = src.slots[0]
    sc.frame_set(frame)
    bpy.context.view_layer.update()
    return {pb.name: pb.matrix.copy() for pb in arm.pose.bones}

def to_basis(M):
    out = {}
    for b in bones:
        rel = (b.parent.matrix_local.inverted() @ b.matrix_local) if b.parent else b.matrix_local
        out[b.name] = rel.inverted() @ (M[b.parent.name].inverted() if b.parent else Matrix()) @ M[b.name]
    return out

built = {}
for name, (frames, loop) in CLIPS.items():
    act = bpy.data.actions.new(name); act.use_fake_user = True
    n = len(frames) - 1
    for f, sf in enumerate(frames):
        M = sample(sf)
        if loop:
            w = math.sin(2 * math.pi * f / n)
            for bone, axis, deg in HOLD_MICRO:
                p = M[bone].to_translation()
                R = Matrix.Translation(p) @ Matrix.Rotation(math.radians(deg * w), 4, axis) @ Matrix.Translation(-p)
                for k in [bone] + desc[bone]: M[k] = R @ M[k]
        basis = to_basis(M)
        arm.animation_data.action = act
        if not act.slots: act.slots.new('OBJECT', arm.name)
        arm.animation_data.action_slot = act.slots[0]
        for pb in arm.pose.bones:
            m = basis[pb.name]
            pb.rotation_mode = 'QUATERNION'
            pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), m.to_quaternion(), m.to_scale()
            for path in ("location", "rotation_quaternion", "scale"):
                pb.keyframe_insert(path, frame=f, group=pb.name)
    act.frame_range = (0, n)
    built[name] = act

def rename_glb(path, name):
    b = open(path, "rb").read()
    n = struct.unpack_from("<I", b, 12)[0]
    g = json.loads(b[20:20 + n]); g["animations"][0]["name"] = name
    js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    rest = b[20 + n:]
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)

report = {}
for name, act in built.items():
    arm.animation_data.action = act
    arm.animation_data.action_slot = act.slots[0]
    sc.frame_start, sc.frame_end = 0, int(act.frame_range[1])
    bpy.ops.object.select_all(action='DESELECT'); arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    path = os.path.join(OUT, "xi_%s.glb" % name)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
        export_animation_mode='ACTIVE_ACTIONS', export_force_sampling=True, export_frame_range=False,
        export_materials='NONE', export_yup=True)
    rename_glb(path, name)
    report[name] = {"frames": int(act.frame_range[1]), "seconds": act.frame_range[1] / FPS}

# previews on the movie rig (frame: up=end, hold=start, down=start)
marm = next(o for o in import_glb(MOVIE) if o.type == 'ARMATURE')
fly = bpy.data.actions.get("fly")
if fly:
    marm.animation_data.action = fly
    if marm.animation_data.action_slot is None: marm.animation_data.action_slot = fly.slots[0]
    sc.frame_set(0)
sc.render.engine = 'BLENDER_WORKBENCH'
sc.render.resolution_x, sc.render.resolution_y = 640, 720
sc.world = bpy.data.worlds.new("w")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.25
os.makedirs(PREV, exist_ok=True)
views = {"front34": ((-1.6, -1.9, 0.75), (math.radians(80), 0, math.radians(-40))),
         "side": ((2.5, 0.0, 0.45), (math.radians(90), 0, math.radians(90)))}
shots = [("rest", None, 0), ("shield_up_end", "shield_up", 8), ("shield_hold", "shield_hold", 15), ("shield_down_mid", "shield_down", 4)]
for label, clip, frame in shots:
    if clip:
        marm.animation_data.action = built[clip]
        marm.animation_data.action_slot = built[clip].slots[0]
    sc.frame_set(frame)
    for v, (loc, rot) in views.items():
        cam.location, cam.rotation_euler = loc, rot
        sc.render.filepath = os.path.join(PREV, "%s_%s.png" % (label, v))
        bpy.ops.render.render(write_still=True)
print("MOT006" + json.dumps(report))
