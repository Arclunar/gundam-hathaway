# R7-B: Xi knee / forearm missile launcher pods with an opening door. Run in Blender (MCP exec or -b -P).
# Works in the Xi rig's MESH (bind-pose) space, model units (1 = 28 m), Blender Z-up; glTF export turns it into
# Godot model space. Each GLB: root "Launcher_<slot>" (origin = muzzle-face centre, local +Y = fire direction,
# local +Z = away from the armour), children Housing, Door (origin on the hinge, open = rotate local X),
# Muzzle_1..3 Empties (Godot -Z = fire direction). Placement points were measured from the exported Xi mesh
# (work/art/_xi_rig_export.glb) - see docs/references/missile_launch_spec.md section 5.1.
import bpy, bmesh, math, mathutils
from mathutils import Vector, Matrix

U = 1.0 / 28.0                 # metres -> model units
OUT = r"D:\Life_Program\Hathaway\assets\models\xi\launchers"
TUBE_R, TUBE_GAP, TUBE_DEPTH = 0.12, 0.32, 0.35   # metres (micro missile is 0.12 m across)

def mat(name, col, metal=0.0, rough=0.5, emit=None, strength=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    return m

M_ARMOR = mat("L_armor", (0.80, 0.81, 0.83), 0.1, 0.45)
M_FRAME = mat("L_frame", (0.32, 0.33, 0.36), 0.6, 0.4)
M_BORE = mat("L_bore", (0.03, 0.03, 0.035), 0.3, 0.7)
M_GLOW = mat("L_glow", (0.2, 0.08, 0.02), 0.0, 0.6, (1.0, 0.45, 0.12), 2.0)
M_MARK = mat("L_mark", (0.85, 0.65, 0.1), 0.0, 0.5)

def box(name, size, loc, m, bevel=0.03):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts: v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(loc)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); o.data.materials.append(m)
    if bevel:
        md = o.modifiers.new("bev", 'BEVEL'); md.width = bevel; md.segments = 2; md.limit_method = 'ANGLE'
    return o

def tube(name, x, m_wall):
    # wall ring + dark bore + glow ring at the back, axis along local Y, mouth at y=0
    parts = []
    for nm, r, depth, y0, m in [("wall", TUBE_R + 0.035, 0.12, -0.04, m_wall), ("bore", TUBE_R, TUBE_DEPTH, -TUBE_DEPTH / 2 - 0.03, M_BORE),
                                ("glow", TUBE_R * 0.7, 0.02, -TUBE_DEPTH + 0.02, M_GLOW)]:
        bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=r, depth=depth, location=(x, y0, -0.02), rotation=(math.radians(90), 0, 0),
                                            end_fill_type='NOTHING' if nm == "wall" else 'NGON')  # open rim, dark bore cap inside
        o = bpy.context.active_object; o.name = f"{name}_{nm}"; o.data.materials.append(m); parts.append(o)
        if nm == "wall":
            sm = o.modifiers.new("thick", 'SOLIDIFY'); sm.thickness = 0.03; sm.offset = 1.0
    return parts

def join(objs, name):
    for o in objs:
        for md in list(o.modifiers): 
            bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier=md.name)
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join()
    o = bpy.context.active_object; o.name = name; o.data.name = name
    return o

def pod(slot, w, h, d):
    """Pod in its local frame (metres): muzzle face at y=0, housing behind (-Y), door over the face, hinge on top edge."""
    col = bpy.context.scene.collection
    made = []
    housing = [box("H_body", (w, d - 0.10, h), (0, -(d + 0.10) / 2, 0), M_ARMOR, 0.05),
               box("H_lip", (w, 0.10, 0.08), (0, -0.05, h / 2 - 0.04), M_ARMOR, 0.02),   # brow over the face
               box("H_face", (w - 0.08, 0.06, h - 0.16), (0, -0.11, -0.02), M_FRAME, 0.01),
               box("H_mark", (w * 0.6, 0.012, 0.05), (0, -d * 0.55, h / 2 + 0.006), M_MARK, 0)]
    for o in housing: col.objects.link(o)
    for i in range(3):
        housing += tube(f"T{i}", (i - 1) * TUBE_GAP, M_FRAME)
    H = join(housing, "Housing")
    # Door: slightly curved armour plate covering the face; origin on the hinge (top front edge).
    t = 0.07
    door = box("Door", (w + 0.04, t, h + 0.04), (0, t / 2 + 0.03, -(h + 0.04) / 2), M_ARMOR, 0.025)
    col.objects.link(door)
    seam = box("DoorLine", (w * 0.8, 0.01, 0.03), (0, t + 0.035, -(h + 0.04) * 0.3), M_FRAME, 0); col.objects.link(seam)
    D = join([door, seam], "Door")
    D.location = (0, 0, h / 2 + 0.02)        # hinge line: top edge of the face, local X axis
    muzzles = []
    for i in range(3):
        e = bpy.data.objects.new(f"Muzzle_{i + 1}", None); e.empty_display_size = 0.1
        e.location = ((i - 1) * TUBE_GAP, 0.02, -0.02); col.objects.link(e); muzzles.append(e)
    root = bpy.data.objects.new("Launcher_" + slot, None); col.objects.link(root)
    for o in [H, D] + muzzles: o.parent = root
    return root, H, D, muzzles

def place(root, origin, fire, out):
    y = fire.normalized(); z = (out - y * out.dot(y)).normalized(); x = y.cross(z)
    R = Matrix((x, y, z)).transposed().to_4x4()
    root.matrix_world = Matrix.Translation(origin) @ R @ Matrix.Scale(U, 4)

K35 = Vector((0, -math.cos(math.radians(35)), -math.sin(math.radians(35))))
# Measured on work/art/_xi_rig_export.glb (bind pose): kneecap front surface y at z 0.425 = -0.1338 (L) / -0.1488 (R);
# forearm outer surface 0.0619 (L) / 0.0501 (R) out from the axis, 0.42 m up the forearm from the wrist.
# Knee pod face sits 0.22 m ahead of the kneecap; arm pods sit with their centre 0.28 m off the forearm surface.
SLOTS = {
    # slot: (muzzle-face centre (model units), fire dir, out dir, size w,h,d metres)
    "knee_L": (Vector((0.121, -0.1338 - 0.008, 0.425)), K35, Vector((0, -0.6, 0.8)), (1.3, 1.0, 0.8)),
    "knee_R": (Vector((-0.160, -0.1488 - 0.008, 0.425)), K35, Vector((0, -0.6, 0.8)), (1.3, 1.0, 0.8)),
    "arm_L":  (Vector((0.2354, -0.0426, 0.5459)) + Vector((0.0215, -0.8678, 0.4965)) * 0.072, Vector((-0.092, -0.496, -0.863)), Vector((0, -1, 0.3)), (1.1, 0.9, 1.0)),
    "arm_R":  (Vector((-0.2518, -0.1686, 0.493)) + Vector((0.054, -0.5343, 0.8436)) * 0.060, Vector((0.189, -0.824, -0.534)), Vector((0, -0.3, 1.0)), (1.1, 0.9, 1.0)),
}
OPEN_DEG = 105.0    # door rotation about its local X to open: the visor flips forward and up, clear of the fire line

def build(export=True, open_preview=False):
    res = {}
    for slot, (o, f, out, (w, h, d)) in SLOTS.items():
        root, H, D, mz = pod(slot, w, h, d)
        place(root, o, f, out)
        if open_preview: D.rotation_euler.x = math.radians(OPEN_DEG)
        res[slot] = root
        if export:
            bpy.ops.object.select_all(action='DESELECT')
            for ob in [root, H, D] + mz: ob.select_set(True)
            D.rotation_euler.x = 0.0
            bpy.ops.export_scene.gltf(filepath=OUT + "/xi_launcher_" + slot + ".glb", use_selection=True, use_active_scene=True, export_format='GLB',
                                      export_apply=True, export_yup=True)
            if open_preview: D.rotation_euler.x = math.radians(OPEN_DEG)
        for ob in [H, D] + mz: ob.name = ob.name + "_" + slot   # free the plain names for the next slot
    return res
