# MOT-007 probe: can the right arm aim the rifle while the Xi holds the cruise pose?
# Emulates weapon_pose.gd IK (reach 0.82, reach dir = g*0.85 + right*0.16 - up*0.18, pole = right)
# on a yaw/pitch grid, for the normal ('fly') and cruise ('cruise_idle') poses of the movie rig.
# Reports rifle clearance to the rest of the body and whether the line of fire is blocked.
# Run: blender -b --factory-startup --python probe_cruise_aim.py -- <out.json> [render_dir]
import bpy, json, math, sys, collections
from mathutils import Vector, Matrix, Quaternion, kdtree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else None
RENDER = argv[1] if len(argv) > 1 and argv[1] != "-" else None
MOVIE = r"D:\Life_Program\Hathaway\assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb"
ARM_CHAIN = {"UpperArm.R", "LowerArm.R", "Hand.R", "hand_R", "Weapon.R", "muzzle_L", "muzzle_R"}
RIFLE = {"Weapon.R"}
STRIDE = 7  # obstacle vertex subsampling

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = 30
bpy.ops.import_scene.gltf(filepath=MOVIE)
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
F, R, U = Vector((0, -1, 0)), Vector((-1, 0, 0)), Vector((0, 0, 1))  # body forward/right/up (armature space)
dg = bpy.context.evaluated_depsgraph_get()

def set_pose(action_name):
    a = bpy.data.actions[action_name]
    arm.animation_data.action = a
    arm.animation_data.action_slot = a.slots[0]
    sc.frame_set(0)
    arm.animation_data.action = None  # freeze evaluated values so manual pose edits stick
    bpy.context.view_layer.update()

def pb(n): return arm.pose.bones[n]
def head(n): return (arm.matrix_world @ pb(n).matrix).to_translation()

def rotate_bone(n, q):
    """Rotate bone n about its head by world-space quaternion q."""
    m = pb(n).matrix
    h = m.to_translation()
    pb(n).matrix = Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ m
    bpy.context.view_layer.update()

def aim(g):
    sh, el, wr = head("UpperArm.R"), head("LowerArm.R"), head("Hand.R")
    l1, l2 = (el - sh).length, (wr - el).length
    reach = (g * 0.85 + R * 0.16 - U * 0.18).normalized()
    d = min(max((l1 + l2) * 0.82, abs(l1 - l2) + 0.001), (l1 + l2) * 0.97)
    pole = (R - reach * R.dot(reach)).normalized()
    along = (l1 * l1 + d * d - l2 * l2) / (2 * d)
    elbow = sh + reach * along + pole * math.sqrt(max(0.0, l1 * l1 - along * along))
    goal = sh + reach * d
    rotate_bone("UpperArm.R", (el - sh).normalized().rotation_difference((elbow - sh).normalized()))
    el, wr = head("LowerArm.R"), head("Hand.R")
    rotate_bone("LowerArm.R", (wr - el).normalized().rotation_difference((goal - el).normalized()))
    barrel = (head("muzzle_R") - head("Weapon.R")).normalized()
    rotate_bone("Hand.R", barrel.rotation_difference(g))

def snapshot():
    """World verts split into rifle / obstacle (by dominant vertex group)."""
    rifle, obst, labels = [], [], []
    deps = bpy.context.evaluated_depsgraph_get()
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh()
        src = o.data; names = [g.name for g in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = src.vertices[i].groups
            if not gs: continue
            g = names[max(gs, key=lambda x: x.weight).group]
            if g in RIFLE: rifle.append(ev.matrix_world @ v.co)
            elif g not in ARM_CHAIN and i % STRIDE == 0:
                obst.append(ev.matrix_world @ v.co); labels.append(g)
        ev.to_mesh_clear()
    kd = kdtree.KDTree(len(obst))
    for i, p in enumerate(obst): kd.insert(p, i)
    kd.balance()
    return rifle, kd, labels

def measure(g):
    rifle, kd, labels = snapshot()
    hand = head("Hand.R")
    best = (9.0, "")
    hits = collections.Counter()
    for p in rifle[::3]:
        co, i, d = kd.find(p)
        if d < 0.004: hits[labels[i]] += 1  # interpenetration / contact
        if (p - hand).dot(g) > 0.03 and d < best[0]: best = (d, labels[i])  # barrel only: stock touching the shoulder is by design
    muzzle = head("muzzle_R"); blocked = ""
    for k in range(1, 60):  # 0.6 native units ahead (~17 m)
        co, i, d = kd.find(muzzle + g * (0.01 * k))
        if d < 0.012: blocked = labels[i]; break
    return round(best[0], 4), best[1], blocked, dict(hits.most_common(3))

def gdir(yaw, pitch):  # yaw + = to the right (outboard), pitch + = up
    y, p = math.radians(yaw), math.radians(pitch)
    return (F * math.cos(y) + R * math.sin(y)) * math.cos(p) + U * math.sin(p)

result = {}
for pose in ("fly", "cruise_idle"):
    rows = []
    for pitch in (-30, -15, 0, 15, 30, 45):
        for yaw in (-45, -30, -15, 0, 15, 30, 45, 60):
            set_pose(pose)
            g = gdir(yaw, pitch).normalized()
            aim(g)
            d, who, blk, hits = measure(g)
            rows.append({"yaw": yaw, "pitch": pitch, "clear": d, "nearest": who, "blocked_by": blk, "contacts": hits})
    result[pose] = rows
    if RENDER:
        set_pose(pose); aim(gdir(0, 0).normalized())
        sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x, sc.render.resolution_y = 640, 720
        if sc.world is None: sc.world = bpy.data.worlds.new("w")
        cam = bpy.data.objects.get("cam") or bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        if cam.name not in sc.collection.objects: sc.collection.objects.link(cam)
        sc.camera = cam; cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.3
        for v, (loc, rot) in {"front34": ((-1.6, -1.9, 0.75), (math.radians(80), 0, math.radians(-40))),
                              "top": ((0, 0, 3), (0, 0, 0))}.items():
            cam.location, cam.rotation_euler = loc, rot
            sc.render.filepath = "%s\\aim_%s_%s.png" % (RENDER, pose, v)
            bpy.ops.render.render(write_still=True)
if OUT: open(OUT, "w").write(json.dumps(result))
print("PROBE_DONE")
