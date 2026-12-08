# F11: cruise toe point. Leaf-bone override pose (Foot.L/R, Toe.L/R local rotations) so the foot continues
# the shin line in cruise, as in the film cruise shots. Geometric estimate, see docs/references/motion/f11_cruise_toe_point.md.
# Run: blender -b --factory-startup --python build_f11_toe_point.py
import bpy, json, math, os, struct
from mathutils import Matrix, Quaternion

PROJ = r"D:\Life_Program\Hathaway"
ANIM = os.path.join(PROJ, r"assets\animation\xi")
MOVIE = os.path.join(PROJ, r"assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb")
PREV = os.path.join(PROJ, r"docs\references\motion\f11")
OUT = os.path.join(ANIM, "xi_cruise_toe_point.glb")
TARGET_FOOT_DEG = 15.0   # foot axis vs shin axis after pointing (film estimate)
TOE_EXTRA_DEG = 10.0     # toe curls a little further along the same hinge
BONES = ["Foot.L", "Foot.R", "Toe.L", "Toe.R"]

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = 30

def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]

movie = imp(MOVIE)
marm = next(o for o in movie if o.type == 'ARMATURE'); marm.name = "Xi_Rig_movie"
cruise = bpy.data.actions["cruise_idle"]
marm.animation_data.action = cruise; marm.animation_data.action_slot = cruise.slots[0]
sc.frame_set(0); bpy.context.view_layer.update()
base = {pb.name: pb.matrix_basis.copy() for pb in marm.pose.bones}
marm.animation_data.action = None
for pb in marm.pose.bones: pb.matrix_basis = base[pb.name]
bpy.context.view_layer.update()

def P(n): return marm.pose.bones[n]
def head(n): return P(n).head.copy()   # armature space

def rotate_about_head(n, q):
    m = P(n).matrix; h = m.to_translation()
    P(n).matrix = Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ m
    bpy.context.view_layer.update()

report = {}
for s in ("L", "R"):
    shin = (head("Foot." + s) - head("Shin." + s)).normalized()
    foot = (head("Toe." + s) - head("Foot." + s)).normalized()
    before = math.degrees(shin.angle(foot))
    axis = foot.cross(shin).normalized()          # hinge: turning foot toward the shin continuation
    delta = before - TARGET_FOOT_DEG
    rotate_about_head("Foot." + s, Quaternion(axis, math.radians(delta)))
    rotate_about_head("Toe." + s, Quaternion(axis, math.radians(TOE_EXTRA_DEG)))
    foot2 = (head("Toe." + s) - head("Foot." + s)).normalized()
    toe_dir = P("Toe." + s).y_axis.normalized() if False else (P("Toe." + s).tail - P("Toe." + s).head).normalized()
    report[s] = {"foot_vs_shin_before": round(before, 1), "foot_vs_shin_after": round(math.degrees(shin.angle(foot2)), 1),
                 "plantar_flex_deg": round(delta, 1), "toe_extra_deg": TOE_EXTRA_DEG,
                 "toe_vs_shin_after": round(math.degrees(shin.angle(toe_dir)), 1)}
pointed = {n: P(n).matrix_basis.copy() for n in BONES}
for n in BONES:
    q = pointed[n].to_quaternion(); report[n] = {"q_wxyz": [round(v, 5) for v in q],
        "delta_from_cruise_idle_deg": round(math.degrees(base[n].to_quaternion().rotation_difference(q).angle), 1)}

# --- export on the stripped rig (import a delivered clip just for its armature) ---
objs = imp(os.path.join(ANIM, "xi_shield_up.glb"))
rig = next(o for o in objs if o.type == 'ARMATURE')
rig.animation_data.action = None
rig.name = "Xi_Rig"; assert rig.name == "Xi_Rig", rig.name
act = bpy.data.actions.new("cruise_toe_point"); act.use_fake_user = True
rig.animation_data.action = act; rig.animation_data.action_slot = act.slots.new('OBJECT', rig.name)
for f in (0, 1):
    for n in BONES:
        pb = rig.pose.bones[n]; pb.rotation_mode = 'QUATERNION'
        m = pointed[n]
        pb.location, pb.rotation_quaternion, pb.scale = m.to_translation(), m.to_quaternion(), m.to_scale()
        for path in ("location", "rotation_quaternion", "scale"): pb.keyframe_insert(path, frame=f, group=n)
act.frame_range = (0, 1); sc.frame_start, sc.frame_end = 0, 1
bpy.ops.object.select_all(action='DESELECT'); rig.select_set(True); bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_animation_mode='ACTIVE_ACTIONS',
    export_force_sampling=True, export_frame_range=False, export_materials='NONE', export_yup=True)

# keep only the 4 leaf-bone channels, rename the animation
b = open(OUT, "rb").read(); n = struct.unpack_from("<I", b, 12)[0]; g = json.loads(b[20:20 + n])
a = g["animations"][0]; a["name"] = "cruise_toe_point"
keep = [c for c in a["channels"] if g["nodes"][c["target"]["node"]]["name"] in BONES]
used = sorted({c["sampler"] for c in keep}); remap = {o: i for i, o in enumerate(used)}
a["samplers"] = [a["samplers"][i] for i in used]
for c in keep: c["sampler"] = remap[c["sampler"]]
a["channels"] = keep
js = json.dumps(g, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4); rest = b[20 + n:]
open(OUT, "wb").write(struct.pack("<4sII", b"glTF", 2, 20 + len(js) + len(rest)) + struct.pack("<I4s", len(js), b"JSON") + js + rest)
report["channels"] = sorted({g["nodes"][c["target"]["node"]]["name"] + "." + c["target"]["path"] for c in keep})
report["root"] = [g["nodes"][i]["name"] for i in g["scenes"][0]["nodes"]]

# --- previews on the movie rig: cruise_idle vs pointed, side + rear34 ---
for o in objs:
    if o.type == 'MESH': o.hide_render = True
sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x, sc.render.resolution_y = 640, 720
sc.world = bpy.data.worlds.new("w")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.3
os.makedirs(PREV, exist_ok=True)
views = {"side": ((2.5, 0.0, 0.45), (math.radians(90), 0, math.radians(90))),
         "rear34": ((1.6, 1.9, 0.75), (math.radians(80), 0, math.radians(140)))}
for label, pose in (("cruise_idle", base), ("toe_point", {**base, **pointed})):
    for pb in marm.pose.bones: pb.matrix_basis = pose[pb.name]
    bpy.context.view_layer.update()
    for v, (loc, rot) in views.items():
        cam.location, cam.rotation_euler = loc, rot
        sc.render.filepath = os.path.join(PREV, "%s_%s.png" % (label, v)); bpy.ops.render.render(write_still=True)
print("F11" + json.dumps(report))
