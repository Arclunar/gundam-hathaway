# SUPERSEDED by build_r7d_shield_front.py (R7-D, 2026-12-08): it now builds the *_cruise shield clips with their own
# left-arm solve. Do NOT re-run this script - it would overwrite them with the normal-form arm on the cruise body.
# MOT-006 cruise variants: shield_{up,hold,down}_cruise.
# Body = movie rig's embedded cruise_idle (the clip that actually plays at runtime: the main instance
# wins over same-named extras). Left-arm chain = per-frame local pose of the delivered MOT-006 clips.
# Rests of the stripped 51-bone rig and the movie rig are identical (checked in MOT-002), so local
# pose (matrix_basis) values transfer 1:1.
# Run: blender -b --factory-startup --python build_mot006_cruise.py
import bpy, json, math, os, struct
from mathutils import Matrix, Quaternion

PROJ = r"D:\Life_Program\Hathaway"
ANIM = os.path.join(PROJ, r"assets\animation\xi")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
PREV = os.path.join(PROJ, r"docs\references\motion\mot006_cruise")
LEFT = ["UpperArm.L", "LowerArm.L", "Hand.L", "hand_L", "shield_L"]
CLIPS = ["shield_up", "shield_hold", "shield_down"]

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = 30

def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]

def play(armature, action, frame):
    armature.animation_data.action = action
    armature.animation_data.action_slot = action.slots[0]
    sc.frame_set(frame); bpy.context.view_layer.update()

# 1) cruise body pose from the movie rig
movie_objs = imp(MOVIE)
marm = next(o for o in movie_objs if o.type == 'ARMATURE')
cruise_act = bpy.data.actions["cruise_idle"]
play(marm, cruise_act, 0)
cruise = {pb.name: pb.matrix_basis.copy() for pb in marm.pose.bones}

# 2) per-frame left chain from the delivered clips; the first import doubles as the export rig
src = {}
target = None
for name in CLIPS:
    objs = imp(os.path.join(ANIM, "xi_%s.glb" % name))
    a = next(o for o in objs if o.type == 'ARMATURE')
    act = a.animation_data.action
    f0, f1 = int(round(act.frame_range[0])), int(round(act.frame_range[1]))
    frames = []
    for f in range(f0, f1 + 1):
        play(a, act, f)
        frames.append({b: a.pose.bones[b].matrix_basis.copy() for b in LEFT})
    src[name] = frames
    a.animation_data.action = None
    # The source up/down clips start/end on the NORMAL-form fly left arm (~53 deg from cruise_idle).
    # Fade a correction so up frame 0 / down last frame equal the cruise_idle left arm; the up end and
    # the down start (hold seams) stay untouched.
    if name != "shield_hold":
        n = len(frames) - 1
        anchor = frames[0] if name == "shield_up" else frames[-1]
        for f, fr in enumerate(frames):
            t = f / n if name == "shield_up" else 1 - f / n
            k = 1 - t * t * (3 - 2 * t)  # 1 at the cruise end, 0 at the hold end
            for b in LEFT:
                corr_q = anchor[b].to_quaternion().rotation_difference(cruise[b].to_quaternion())
                q = fr[b].to_quaternion() @ Quaternion().slerp(corr_q, k)
                loc = fr[b].to_translation() + (cruise[b].to_translation() - anchor[b].to_translation()) * k
                fr[b] = Matrix.LocRotScale(loc, q, fr[b].to_scale())
    if target is None:
        target = a; target.name = "Xi_Rig_export"
    else:
        for o in objs: bpy.data.objects.remove(o, do_unlink=True)

# 3) build cruise variants on the stripped rig
built = {}
for name in CLIPS:
    act = bpy.data.actions.new(name + "_cruise"); act.use_fake_user = True
    target.animation_data.action = act
    slot = act.slots.new('OBJECT', target.name); target.animation_data.action_slot = slot
    for f, left in enumerate(src[name]):
        for pb in target.pose.bones:
            m = left[pb.name] if pb.name in left else cruise[pb.name]
            pb.rotation_mode = 'QUATERNION'
            pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), m.to_quaternion(), m.to_scale()
            for path in ("location", "rotation_quaternion", "scale"):
                pb.keyframe_insert(path, frame=f, group=pb.name)
    act.frame_range = (0, len(src[name]) - 1)
    built[name] = act

def rename_glb(path, name):
    b = open(path, "rb").read(); n = struct.unpack_from("<I", b, 12)[0]
    g = json.loads(b[20:20 + n]); g["animations"][0]["name"] = name
    js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    rest = b[20 + n:]
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)

marm.name = "Xi_Rig_movie"; target.name = "Xi_Rig"  # movie rig first, or the target gets "Xi_Rig.001"
assert target.name == "Xi_Rig", target.name
report = {}
for name, act in built.items():
    target.animation_data.action = act; target.animation_data.action_slot = act.slots[0]
    sc.frame_start, sc.frame_end = 0, int(act.frame_range[1])
    bpy.ops.object.select_all(action='DESELECT'); target.select_set(True)
    bpy.context.view_layer.objects.active = target
    path = os.path.join(ANIM, "xi_%s_cruise.glb" % name)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
        export_animation_mode='ACTIVE_ACTIONS', export_force_sampling=True, export_frame_range=False,
        export_materials='NONE', export_yup=True)
    rename_glb(path, name + "_cruise")
    report[name + "_cruise"] = {"frames": int(act.frame_range[1]), "seconds": act.frame_range[1] / 30}

# 4) previews on the movie rig: panels frozen at cruise, body from the new clips
play(marm, cruise_act, 0); marm.animation_data.action = None
sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x, sc.render.resolution_y = 640, 720
sc.world = bpy.data.worlds.new("w")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.3
for o in bpy.data.objects:
    if o.type == 'MESH' and o.find_armature() == target: o.hide_render = True
os.makedirs(PREV, exist_ok=True)
views = {"front34": ((-1.6, -1.9, 0.75), (math.radians(80), 0, math.radians(-40))),
         "side": ((2.5, 0.0, 0.45), (math.radians(90), 0, math.radians(90)))}
shots = [("cruise_idle", None, 0), ("shield_up_cruise_end", "shield_up", 8),
         ("shield_hold_cruise", "shield_hold", 15), ("shield_down_cruise_mid", "shield_down", 4)]
for label, clip, frame in shots:
    if clip:
        marm.animation_data.action = built[clip]; marm.animation_data.action_slot = built[clip].slots[0]
    else:
        marm.animation_data.action = cruise_act; marm.animation_data.action_slot = cruise_act.slots[0]
    sc.frame_set(frame)
    for v, (loc, rot) in views.items():
        cam.location, cam.rotation_euler = loc, rot
        sc.render.filepath = os.path.join(PREV, "%s_%s.png" % (label, v))
        bpy.ops.render.render(write_still=True)
print("MOT006C" + json.dumps(report))
