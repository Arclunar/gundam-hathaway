# MOT-007 probe: saber combo blade sweep and shield guard vs the cruise silhouette.
# Saber: left-arm two-bone IK to SaberMotion wrist keys (pole like saber_motion.gd), blade = segment
# from hand_L along blade_direction (front 15 m, rear 9 m). Torso twist NOT applied (approximation).
# Shield: shield_hold left-arm local pose applied onto fly / cruise_idle, optionally slerped toward the
# base pose by a factor. Obstacles = every vertex not dominated by the left-arm chain.
# Run: blender -b --factory-startup --python probe_cruise_melee.py -- <out.json>
import bpy, json, math, sys
from mathutils import Vector, Matrix, kdtree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else None
PROJ = r"D:\Life_Program\Hathaway"
MOVIE = PROJ + r"\assets\models\xi_movie\authoring_hidden\xi_movie_rigged.glb"
HOLD = PROJ + r"\assets\animation\xi\xi_shield_hold.glb"
SCALE = 28.0 / 0.9814
FRONT, REAR = 15.0 / SCALE, 9.0 / SCALE
LEFT = {"UpperArm.L", "LowerArm.L", "Hand.L", "hand_L", "shield_L"}
STRIDE = 5

def G(x, y, z):  # Godot body space (+X right, +Y up, -Z fwd) -> Blender armature (right -X, up +Z, fwd -Y)
    return Vector((-x, z, y))

def n(*v): return G(*v).normalized()
STAGES = {
    "S1": dict(knots=[0, .22, .40, .56, .63, 1.14],
        wrist=[None, (n(-.78, .44, .18), .86), (n(-.18, -.08, -.97), .94), (n(.43, -.48, -.59), .88), (n(.43, -.48, -.59), .88), None],
        blade=[n(0, 0, -1), n(-.88, .48, .22), n(.12, -.10, -1), n(.84, -.50, -.25), n(.84, -.50, -.25), n(0, 0, -1)]),
    "S2": dict(knots=[0, .08, .24, .38, .45, .95],
        wrist=[(n(.43, -.48, -.59), .88), (n(.55, -.55, -.30), .84), (n(.10, .05, -.99), .95), (n(-.60, .55, -.55), .88), (n(-.60, .55, -.55), .88), None],
        blade=[n(.84, -.50, -.25), n(.80, -.55, .10), n(-.10, .08, -1), n(-.80, .55, -.20), n(-.80, .55, -.20), n(0, 0, -1)]),
    "S3": dict(knots=[0, .16, .30, .46, .62, 1.20],
        wrist=[(n(-.60, .55, -.55), .88), (n(-.20, -.10, .30), .55), (n(0, -.05, -1), .97), (n(0, -.05, -1), .97), (n(.35, -.70, -.40), .85), None],
        blade=[n(-.80, .55, -.20), n(0, 0, -1), n(0, -.03, -1), n(0, -.03, -1), n(.60, -.75, -.20), n(0, 0, -1)]),
}

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = 30

def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]
objs = imp(MOVIE)
arm = next(o for o in objs if o.type == 'ARMATURE')
meshes = [o for o in objs if o.type == 'MESH']
hold_objs = imp(HOLD)
hold_act = next(o for o in hold_objs if o.type == 'ARMATURE').animation_data.action
for o in hold_objs: bpy.data.objects.remove(o, do_unlink=True)

def set_pose(name):
    a = bpy.data.actions[name]
    arm.animation_data.action = a; arm.animation_data.action_slot = a.slots[0]
    sc.frame_set(0); arm.animation_data.action = None
    bpy.context.view_layer.update()

def pb(b): return arm.pose.bones[b]
def head(b): return (arm.matrix_world @ pb(b).matrix).to_translation()

def verts(keep):
    """keep(group)->bool; returns list of (world co, group)."""
    out = []; deps = bpy.context.evaluated_depsgraph_get()
    for o in meshes:
        ev = o.evaluated_get(deps); me = ev.to_mesh(); names = [g.name for g in o.vertex_groups]
        for i, v in enumerate(me.vertices):
            gs = o.data.vertices[i].groups
            if not gs: continue
            g = names[max(gs, key=lambda x: x.weight).group]
            if keep(g, i): out.append((ev.matrix_world @ v.co, g))
        ev.to_mesh_clear()
    return out

def tree(pts):
    kd = kdtree.KDTree(len(pts))
    for i, (p, _) in enumerate(pts): kd.insert(p, i)
    kd.balance(); return kd

def smooth(t):
    t = min(max(t, 0.0), 1.0); return t * t * t * (t * (t * 6 - 15) + 10)

def sweep_stage(stage, kd, labels, sh, l1, l2, neutral, hand_off, gain=1.0):
    s = STAGES[stage]; total = l1 + l2
    worst = (9.0, "", 0.0); hit_frames = 0; frames = 0
    t = 0.0
    while t <= s["knots"][-1] + 1e-6:
        i = 0
        while i < len(s["knots"]) - 2 and t > s["knots"][i + 1]: i += 1
        bl = smooth((t - s["knots"][i]) / max(s["knots"][i + 1] - s["knots"][i], 1e-3))
        def W(k):
            w = s["wrist"][k]
            v = neutral if w is None else w[0] * (w[1] * total)
            return neutral.lerp(v, gain)  # gain < 1 shrinks the swing toward the neutral reach
        reach = W(i).lerp(W(i + 1), bl)
        d = min(max(reach.length, abs(l1 - l2) + 0.01), total * 0.985)
        wrist = sh + reach.normalized() * d
        blade = s["blade"][i].slerp(s["blade"][i + 1], bl)
        blade = blade.normalized()
        grip = wrist + hand_off
        frame_hit = False
        for k in range(1, 26):
            for sign, L in ((1, FRONT), (-1, REAR)):
                p = grip + blade * sign * (L * k / 25)
                co, j, dist = kd.find(p)
                if dist < worst[0]: worst = (dist, labels[j], round(t, 3))
                if dist < 0.01: frame_hit = True
        hit_frames += frame_hit; frames += 1
        t += 1 / 30
    return {"min_clear": round(worst[0], 4), "nearest": worst[1], "at_t": worst[2], "frames_through_body": hit_frames, "frames": frames}

result = {}
for pose in ("fly", "cruise_idle"):
    set_pose(pose)
    snapshot = {b.name: (b.rotation_quaternion.copy(), b.location.copy()) for b in arm.pose.bones}
    obst = verts(lambda g, i: g not in LEFT and i % STRIDE == 0)
    kd = tree(obst); labels = [g for _, g in obst]
    sh, el, wr = head("UpperArm.L"), head("LowerArm.L"), head("Hand.L")
    l1, l2 = (el - sh).length, (wr - el).length
    neutral = wr - sh
    hand_off = head("hand_L") - wr
    r = {}
    for gain in (1.0, 0.8, 0.65):
        for st in STAGES:
            r["%s@%.2f" % (st, gain)] = sweep_stage(st, kd, labels, sh, l1, l2, neutral, hand_off, gain)
    # shield: restore pose, then blend left arm toward shield_hold
    for factor in (1.0, 0.75, 0.5):
        for b in arm.pose.bones:
            b.rotation_mode = 'QUATERNION'; b.rotation_quaternion, b.location = snapshot[b.name]
        bpy.context.view_layer.update()
        base = {b: pb(b).rotation_quaternion.copy() for b in ("UpperArm.L", "LowerArm.L", "Hand.L")}
        arm.animation_data.action = hold_act; arm.animation_data.action_slot = hold_act.slots[0]
        sc.frame_set(0); bpy.context.view_layer.update()
        target = {b: pb(b).rotation_quaternion.copy() for b in base}
        arm.animation_data.action = None
        for b in arm.pose.bones:
            b.rotation_quaternion, b.location = snapshot[b.name]
        for b in base: pb(b).rotation_quaternion = base[b].slerp(target[b], factor)
        bpy.context.view_layer.update()
        shield = verts(lambda g, i: g == "LowerArm.L" and i % 3 == 0)
        worst = (9.0, ""); touching = 0
        for p, _ in shield:
            co, j, dist = kd.find(p)
            if dist < worst[0]: worst = (dist, labels[j])
            if dist < 0.004: touching += 1
        r["shield@%.2f" % factor] = {"min_clear": round(worst[0], 4), "nearest": worst[1], "touching_verts": touching, "of": len(shield)}
    result[pose] = r
if OUT: open(OUT, "w").write(json.dumps(result))
print("PROBE_DONE")
