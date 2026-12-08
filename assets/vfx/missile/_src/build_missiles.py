"""R4-1 missile models, detailed (Blender 5.x, background). Run:
  blender -b -P assets/vfx/missile/_src/build_missiles.py
Writes assets/models/missiles/{xi_funnel_missile,std_missile,xi_micro_missile}{,_lod1}.glb (env MISSILES=std,micro to skip some) and renders to work/art/r41_*.png.
Axes: Blender +Y = nose -> glTF (Y-up) -> Godot -Z = nose (Godot forward). Origin = body centre. Metres.
Size (user 2026-12-07: missiles leave from the elbow, they must be small; Xi = 28 m): geometry below is modelled
at 6.0 / 7.5 m and scaled on export to 2.0 m (funnel) / 1.6 m (standard). Comments below quote modelling sizes.
Detail: chamfered lathe profiles with panel grooves, surface panel lines / hatches / rivets / stencil marks as
decal quads, beveled fins with airfoil sections, seeker window, nozzle with inner wall + throat glow, attitude
jets. Materials carry procedural grime/wear and are baked (Cycles) into one atlas: base colour, roughness,
metallic, emission -> exported as a single PBR material.

xi_funnel_missile (6.0 m): twin-cone 'vajra' joined at a narrow waist (HGUC Xi vs Penelope effect set parts:
  same shape for both suits, waist painted red for Xi / blue for Penelope; G Generation F design, reused by the
  film). White/light grey body (film scheme), red waist. Approximation: no clear film close-up of the body.
std_missile (7.5 m): Federation-style guided missile (Original). The film Gustav Karl carries no missiles
  (beam rifle / bazooka / 2-tube grenade launcher); the game gives Gustav missiles, so this is a UC-style design:
  blunt seeker dome, ring-segmented body, canards, cropped-delta tail fins, Federation blue-grey.
"""
import bpy, bmesh, math, os
from mathutils import Vector, Matrix

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
OUT = os.path.join(ROOT, "assets", "models", "missiles")
REN = os.path.join(ROOT, "work", "art")
os.makedirs(OUT, exist_ok=True); os.makedirs(REN, exist_ok=True)
TEX = 1024
ONLY = os.environ.get("MISSILES", "funnel,std,micro").split(",")  # R7-G: rebuild only std,micro


_n = [0]
def reset():
    """CLI: factory reset. Interactive (MCP): a fresh scene per missile so the user's scene is left alone."""
    if bpy.app.background:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        return
    _n[0] += 1
    name = "R41_missile_%d" % _n[0]
    old = bpy.data.scenes.get(name)
    if old:
        for o in list(old.objects): bpy.data.objects.remove(o)
        bpy.data.scenes.remove(old)
    bpy.context.window.scene = bpy.data.scenes.new(name)


def bsdf(nt):  # by type: node names are localized when the UI language is not English
    return next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")


def mat(name, color, metal=0.2, rough=0.45, emit=None, strength=0.0, grime=0.25, scratch=0.0):
    """Principled material with procedural grime (darker patches + rougher) and optional light scratches."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = bsdf(nt)
    b.inputs["Metallic"].default_value = metal
    m["metal"] = metal
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nz = nt.nodes.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 3.5; nz.inputs["Detail"].default_value = 6
    nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.45; ramp.color_ramp.elements[1].position = 0.75
    nt.links.new(nz.outputs["Fac"], ramp.inputs["Fac"])
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    mix.inputs["A"].default_value = (*color, 1)
    mix.inputs["B"].default_value = (color[0] * 0.62, color[1] * 0.6, color[2] * 0.58, 1)
    mr = nt.nodes.new("ShaderNodeMath"); mr.operation = "MULTIPLY"; mr.inputs[1].default_value = grime
    nt.links.new(ramp.outputs["Color"], mr.inputs[0])
    nt.links.new(mr.outputs[0], mix.inputs["Factor"])
    col_out = mix.outputs["Result"]
    if scratch > 0:  # fine light streaks along the body (worn paint)
        vo = nt.nodes.new("ShaderNodeTexWave"); vo.wave_type = "BANDS"; vo.bands_direction = "Y"
        vo.inputs["Scale"].default_value = 9; vo.inputs["Distortion"].default_value = 18; vo.inputs["Detail"].default_value = 4
        nt.links.new(tc.outputs["Object"], vo.inputs["Vector"])
        sr = nt.nodes.new("ShaderNodeValToRGB")
        sr.color_ramp.elements[0].position = 0.92; sr.color_ramp.elements[1].position = 1.0
        nt.links.new(vo.outputs["Fac"], sr.inputs["Fac"])
        sm = nt.nodes.new("ShaderNodeMath"); sm.operation = "MULTIPLY"; sm.inputs[1].default_value = scratch
        nt.links.new(sr.outputs["Color"], sm.inputs[0])
        mx2 = nt.nodes.new("ShaderNodeMix"); mx2.data_type = "RGBA"
        nt.links.new(col_out, mx2.inputs["A"])
        mx2.inputs["B"].default_value = (min(1, color[0] * 1.25 + 0.1), min(1, color[1] * 1.25 + 0.1), min(1, color[2] * 1.25 + 0.1), 1)
        nt.links.new(sm.outputs[0], mx2.inputs["Factor"])
        col_out = mx2.outputs["Result"]
    nt.links.new(col_out, b.inputs["Base Color"])
    rr = nt.nodes.new("ShaderNodeMapRange")
    rr.inputs["To Min"].default_value = rough; rr.inputs["To Max"].default_value = min(1.0, rough + 0.22)
    nt.links.new(ramp.outputs["Color"], rr.inputs["Value"])
    nt.links.new(rr.outputs["Result"], b.inputs["Roughness"])
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    m["emit"] = list(emit) if emit else [0, 0, 0]
    m["strength"] = strength
    return m


def link(ob):
    bpy.context.collection.objects.link(ob)
    return ob


def lathe(name, profile, segs, bands, mats, sharp_deg=35):
    """profile [(y, r)] (any direction; r=0 closes to a point). bands[k] = material index of profile segment k."""
    bm = bmesh.new()
    rings = []
    for y, rad in profile:
        rings.append([bm.verts.new((rad * math.cos(2 * math.pi * i / segs), y, rad * math.sin(2 * math.pi * i / segs)))
                      for i in range(segs)] if rad > 1e-4 else bm.verts.new((0, y, 0)))
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            if isinstance(a, list) and isinstance(b, list): f = bm.faces.new((a[i], a[j], b[j], b[i]))
            elif isinstance(b, list): f = bm.faces.new((a, b[j], b[i]))
            else: f = bm.faces.new((a[i], a[j], b))
            f.material_index = bands[k]
            f.smooth = True
    me = bpy.data.meshes.new(name); bm.normal_update(); bm.to_mesh(me); bm.free()
    for m in mats: me.materials.append(m)
    ob = link(bpy.data.objects.new(name, me))
    _sharp(ob, sharp_deg)
    return ob


def _sharp(ob, deg):
    me = ob.data
    bm = bmesh.new(); bm.from_mesh(me)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.link_faces[0].normal.angle(e.link_faces[1].normal) > math.radians(deg):
            e.smooth = False
    bm.to_mesh(me); bm.free()


def orient(ob, direction, loc):
    q = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
    ob.rotation_mode = "QUATERNION"; ob.rotation_quaternion = q; ob.location = loc


def cyl(name, r, depth, direction, loc, m, verts=10, cap_r=None):
    """Small nozzle: outer tube + recessed dark inner disc. direction = outward axis."""
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=cap_r if cap_r else r * 0.85, depth=depth)
    ob = bpy.context.active_object; ob.name = name
    orient(ob, direction, loc)
    ob.data.materials.append(M[m] if isinstance(m, int) else m)
    bev(ob, 0.006)
    return ob


def bev(ob, w, seg=1):
    mo = ob.modifiers.new("bev", "BEVEL"); mo.width = w; mo.segments = seg; mo.limit_method = "ANGLE"
    mo.angle_limit = math.radians(40)


def fin(name, root_c, tip_c, span, sweep, thick, r_root, y_root_le, angle, m):
    """Cropped-delta fin with a hexagonal airfoil section (sharpened leading/trailing edges), radial at `angle`."""
    bm = bmesh.new()
    def sec(x, y_le, c, t):
        # chord runs -Y from the leading edge; thickness along Z
        pts = [(0, 0), (0.18 * c, t), (0.7 * c, t), (c, 0.15 * t), (c, -0.15 * t), (0.7 * c, -t), (0.18 * c, -t)]
        return [bm.verts.new((x, y_le - u, v)) for u, v in pts]
    s0 = sec(r_root - 0.02, y_root_le, root_c, thick)
    s1 = sec(r_root + span, y_root_le - sweep, tip_c, thick * 0.55)
    n = len(s0)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((s0[i], s0[j], s1[j], s1[i]))
    bm.faces.new(list(reversed(s0))); bm.faces.new(s1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    me.materials.append(M[m] if isinstance(m, int) else m)
    ob = link(bpy.data.objects.new(name, me))
    ob.rotation_euler = (0, -angle, 0)
    bev(ob, 0.008)
    return ob


class Decals:
    """Thin quads lifted 3 mm off a surface of revolution r(y): panel lines, hatch outlines, rivets, stencils."""
    def __init__(self, name, rfun, mats, facets=0):
        self.bm = bmesh.new(); self.r = rfun; self.name = name; self.mats = mats; self.facets = facets
    def _p(self, a, y, lift=0.004):
        r = self.r(y)
        if self.facets:  # flat faces of an n-gon body: stay on the face plane
            st = 2 * math.pi / self.facets
            c = round((a - st / 2) / st) * st + st / 2
            r = r * math.cos(st / 2) / math.cos(a - c)
        r += lift
        return Vector((r * math.cos(a), y, r * math.sin(a)))
    def quad(self, a0, a1, y0, y1, mi):
        v = [self.bm.verts.new(self._p(a, y)) for a, y in ((a0, y0), (a1, y0), (a1, y1), (a0, y1))]
        f = self.bm.faces.new(v if True else v); f.material_index = mi
    def line_long(self, a, y0, y1, w, mi):  # along the body
        da = w / max(self.r((y0 + y1) / 2), 0.05) / 2
        self.quad(a - da, a + da, y0, y1, mi)
    def hatch(self, a, y0, y1, half_a, w, mi, rivets=True):
        da = w / max(self.r((y0 + y1) / 2), 0.05) / 2
        self.quad(a - half_a, a + half_a, y1 - w / 2, y1 + w / 2, mi)
        self.quad(a - half_a, a + half_a, y0 - w / 2, y0 + w / 2, mi)
        self.quad(a - half_a - da, a - half_a + da, y0, y1, mi)
        self.quad(a + half_a - da, a + half_a + da, y0, y1, mi)
        if rivets:
            for t in (0.15, 0.5, 0.85):
                y = y0 + (y1 - y0) * t
                for s in (-1, 1):
                    self.dot(a + s * (half_a - 2.6 * da), y, 0.012, mi)
    def dot(self, a, y, s, mi):
        da = s / max(self.r(y), 0.05)
        self.quad(a - da, a + da, y - s, y + s, mi)
    def obj(self):
        for f in self.bm.faces: f.smooth = True
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        # outward normals: flip any face whose normal points at the axis
        for f in self.bm.faces:
            c = f.calc_center_median()
            if f.normal.dot(Vector((c.x, 0, c.z))) < 0: f.normal_flip()
        me = bpy.data.meshes.new(self.name); self.bm.to_mesh(me); self.bm.free()
        for m in self.mats: me.materials.append(m)
        return link(bpy.data.objects.new(self.name, me))


def prof_r(profile):
    """r(y) by linear interpolation on the outer (monotonic-y) part of a profile."""
    pts = sorted([(y, r) for y, r in profile], key=lambda p: p[0])
    def f(y):
        for (y0, r0), (y1, r1) in zip(pts, pts[1:]):
            if y0 <= y <= y1: return r0 + (r1 - r0) * (y - y0) / max(y1 - y0, 1e-6)
        return pts[0][1] if y < pts[0][0] else pts[-1][1]
    return f


def finish(parts, name, anchor_y, scale=1.0):
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.convert(target="MESH")  # applies bevels
    bpy.ops.object.join()
    ob = bpy.context.active_object; ob.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bake_atlas(ob)
    ob.scale = (scale, scale, scale)  # modelled at the old 6-7.5 m capsule size, shipped at real launcher size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    anchor_y *= scale
    prev = bpy.data.objects.get("exhaust_anchor")  # interactive runs keep earlier scenes: free the exact name
    if prev: prev.name = "exhaust_anchor_prev"
    an = bpy.data.objects.new("exhaust_anchor", None); an.location = (0, anchor_y, 0); link(an); an.parent = ob
    an.name = "exhaust_anchor"
    return ob


def bake_atlas(ob):
    """Bake the multi-material look into one PBR material (base colour / roughness / metallic / emission)."""
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"; scn.cycles.samples = 8; scn.cycles.device = "CPU"
    bpy.ops.object.select_all(action="DESELECT"); ob.select_set(True); bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")
    imgs = {k: bpy.data.images.new(ob.name + "_" + k, TEX, TEX, alpha=False) for k in ("base", "rough", "metal", "emit")}
    for k in ("rough", "metal"): imgs[k].colorspace_settings.name = "Non-Color"
    mats = [s.material for s in ob.material_slots]
    def target(img):
        for m in mats:
            n = m.node_tree.nodes.get("BAKE") or m.node_tree.nodes.new("ShaderNodeTexImage")
            n.name = "BAKE"; n.image = img; m.node_tree.nodes.active = n
    scn.render.bake.margin = 6
    target(imgs["base"]); scn.render.bake.use_pass_direct = False; scn.render.bake.use_pass_indirect = False
    scn.render.bake.use_pass_color = True
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
    target(imgs["rough"]); bpy.ops.object.bake(type="ROUGHNESS")
    target(imgs["emit"]); bpy.ops.object.bake(type="EMIT")
    for m in mats:  # metallic via emission trick
        b = bsdf(m.node_tree)
        v = m["metal"]
        b.inputs["Emission Color"].default_value = (v, v, v, 1); b.inputs["Emission Strength"].default_value = 1.0
    target(imgs["metal"]); bpy.ops.object.bake(type="EMIT")
    # one atlas material
    strength = max([m["strength"] for m in mats] + [1.0])
    fm = bpy.data.materials.new(ob.name + "_mat"); fm.use_nodes = True
    nt = fm.node_tree; b = bsdf(nt)
    def tex(img, sock):
        n = nt.nodes.new("ShaderNodeTexImage"); n.image = img; nt.links.new(n.outputs["Color"], sock); return n
    tex(imgs["base"], b.inputs["Base Color"])
    tex(imgs["rough"], b.inputs["Roughness"])
    tex(imgs["metal"], b.inputs["Metallic"])
    tex(imgs["emit"], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 1.0
    ob.data.materials.clear(); ob.data.materials.append(fm)
    for img in imgs.values(): img.pack()
    fm["glow_strength"] = strength


def export(ob, name, lod_tris=600):
    bpy.ops.object.select_all(action="DESELECT")
    for o in (ob, *ob.children): o.select_set(True)
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", export_yup=True,
                              use_selection=True, export_apply=True)
    print("EXPORTED", name, "tris", tris)
    # LOD1: decimated copy, same atlas
    lod = ob.copy(); lod.data = ob.data.copy(); lod.name = name + "_lod1"; link(lod)
    d = lod.modifiers.new("dec", "DECIMATE"); d.ratio = lod_tris / tris
    hi = ob.children[0]; hi.name = "exhaust_anchor_hi"
    an = hi.copy(); link(an); an.parent = lod; an.name = "exhaust_anchor"
    bpy.ops.object.select_all(action="DESELECT"); lod.select_set(True); an.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + "_lod1.glb"), export_format="GLB", export_yup=True,
                              use_selection=True, export_apply=True)
    dg = bpy.context.evaluated_depsgraph_get()
    print("EXPORTED", name + "_lod1", "tris", sum(len(p.vertices) - 2 for p in lod.evaluated_get(dg).data.polygons))
    bpy.data.objects.remove(lod); bpy.data.objects.remove(an); hi.name = "exhaust_anchor"
    return tris


def renders(ob, name, length):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.film_transparent = False
    w = bpy.data.worlds.new("w"); scn.world = w; w.use_nodes = True
    next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs["Color"].default_value = (0.05, 0.055, 0.08, 1)
    next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs["Strength"].default_value = 0.8
    for e, rot in ((3.2, (50, -20, 30)), (1.0, (-60, 30, 200)), (1.5, (80, 0, 180))):
        L = link(bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))); L.data.energy = e
        L.rotation_euler = tuple(math.radians(x) for x in rot)
    cam = link(bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))); scn.camera = cam
    def shot(tag, loc, ortho, rx, ry, euler=None, at=(0, 0, 0), lens=50):
        scn.render.resolution_x, scn.render.resolution_y = rx, ry
        cam.location = loc
        if euler:  # orthographic views: nose (+Y) points right on screen in side / top
            cam.rotation_mode = "XYZ"; cam.rotation_euler = tuple(math.radians(x) for x in euler)
            cam.data.type = "ORTHO"; cam.data.ortho_scale = ortho
        else:
            cam.rotation_mode = "QUATERNION"
            cam.rotation_quaternion = (Vector(at) - Vector(loc)).normalized().to_track_quat("-Z", "Y")
            cam.data.type = "PERSP"; cam.data.lens = lens
        scn.render.filepath = os.path.join(REN, "r41_%s_%s.png" % (name, tag))
        bpy.ops.render.render(write_still=True)
    L = length
    shot("side", (L * 2, 0, 0), L * 1.08, 1600, 560, (90, 0, 90))
    shot("top", (0, 0, L * 2), L * 1.08, 1600, 560, (0, 0, 90))
    shot("front", (0, L * 2, 0), L * 0.32, 560, 560, (90, 0, 180))
    shot("rear", (0, -L * 2, 0), L * 0.32, 560, 560, (90, 0, 0))
    shot("34", (L * 1.2, L * 0.9, L * 0.52), None, 1600, 900)
    shot("close_nose", (L * 0.32, L * 0.62, L * 0.12), None, 1200, 900, at=(0, L * 0.4, 0), lens=60)
    shot("close_tail", (L * 0.3, -L * 0.72, L * 0.14), None, 1200, 900, at=(0, -L * 0.4, 0), lens=60)


# ================================================================ Xi funnel missile (6.0 m)
if "funnel" in ONLY:
    reset()
    white = mat("fm_white", (0.82, 0.83, 0.85), 0.1, 0.38, grime=0.3, scratch=0.25)
    grey = mat("fm_grey", (0.45, 0.47, 0.52), 0.55, 0.32, grime=0.3)
    red = mat("fm_red", (0.6, 0.07, 0.06), 0.15, 0.4, grime=0.25)
    dark = mat("fm_dark", (0.07, 0.07, 0.08), 0.7, 0.45, grime=0.2)
    glass = mat("fm_seeker", (0.03, 0.05, 0.09), 0.0, 0.06, grime=0.0)
    line = mat("fm_line", (0.18, 0.19, 0.22), 0.3, 0.55, grime=0.0)
    glow = mat("fm_glow", (1, 0.97, 0.9), 0, 0.5, (1.0, 0.965, 0.9), 12.0, grime=0.0)
    yel = mat("fm_mark", (0.85, 0.62, 0.1), 0.1, 0.5, grime=0.1)
    M = [white, grey, red, dark, glass, line, glow, yel]
    W, G, R, D, S, Ln, E, Y = range(8)
    # nose -> tail; chamfers on every hard ring, grooves (r-0.012) as panel seams
    fp = [(3.0, 0.0), (2.97, 0.05), (2.88, 0.09),          # seeker window (S)
          (2.86, 0.105), (2.84, 0.11),                     # seeker bezel (D)
          (2.2, 0.36), (2.19, 0.348), (2.17, 0.348), (2.16, 0.37),  # groove
          (1.62, 0.55), (1.58, 0.565), (1.5, 0.565), (1.46, 0.55),  # max collar (chamfered) (G)
          (0.9, 0.3), (0.88, 0.288), (0.86, 0.288), (0.84, 0.29),   # groove
          (0.62, 0.22), (0.6, 0.235), (-0.6, 0.235), (-0.62, 0.22), # red waist with lip rings
          (-0.84, 0.29), (-0.86, 0.288), (-0.88, 0.288), (-0.9, 0.3),
          (-1.46, 0.55), (-1.5, 0.565), (-1.62, 0.565), (-1.66, 0.55),
          (-2.3, 0.4), (-2.31, 0.388), (-2.33, 0.388), (-2.34, 0.4),
          (-2.7, 0.32), (-2.74, 0.33), (-2.94, 0.3), (-3.0, 0.28),  # nozzle bell (D)
          (-2.96, 0.24), (-2.7, 0.16), (-2.55, 0.11),               # inner wall
          (-2.5, 0.0)]                                              # throat glow
    fb = [S, S, D, D, W, Ln, Ln, Ln, W, G, G, G, W, Ln, Ln, Ln, W, G, R, G, W, Ln, Ln, Ln, W, G, G, G, W, Ln, Ln, Ln, W,
          D, D, D, D, D, D, E]
    body = lathe("fm_body", fp, 32, fb, M)
    parts = [body]
    # waist grip ribs (raised rings)
    for y in (0.35, 0.0, -0.35):
        parts.append(lathe("rib", [(y + 0.05, 0.0), (y + 0.05, 0.25), (y + 0.035, 0.262), (y - 0.035, 0.262), (y - 0.05, 0.25), (y - 0.05, 0.0)],
                           32, [G, G, G, G, G], M))
    rf = prof_r(fp[4:34])
    dec = Decals("fm_decals", rf, M)
    for k in range(8):  # longitudinal seams on both cones
        a = math.pi / 8 + k * math.pi / 4
        dec.line_long(a, 1.65, 2.15, 0.014, Ln); dec.line_long(a, 0.92, 1.44, 0.014, Ln)
        dec.line_long(a, -1.44, -0.92, 0.014, Ln); dec.line_long(a, -2.28, -1.68, 0.014, Ln)
    for a in (0.0, math.pi):  # maintenance hatches on the warhead cone and the motor cone
        dec.hatch(a + 0.4, 1.0, 1.35, 0.22, 0.012, Ln, rivets=False)
        dec.hatch(a + 0.4, -1.4, -1.0, 0.22, 0.012, Ln, rivets=False)
        dec.quad(a - 0.05, a + 0.05, 1.86, 2.06, Y)   # safe/arm stencil block
    for k in range(16):  # rivet rows on both collars
        a = k * math.pi / 8
        dec.dot(a, 1.42, 0.011, D); dec.dot(a, -1.42, 0.011, D)
    parts.append(dec.obj())
    # 4 attitude-control jets on the rear collar + 4 low strakes on the motor cone
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        d = Vector((math.cos(a), 0, math.sin(a)))
        parts.append(cyl("rcs%d" % k, 0.05, 0.06, d, d * 0.565 + Vector((0, -1.56, 0)), D, 10, 0.06))
        parts.append(cyl("rcs_in%d" % k, 0.032, 0.02, d, d * 0.598 + Vector((0, -1.56, 0)), E, 8, 0.032))
        parts.append(fin("strake%d" % k, 0.5, 0.36, 0.11, 0.08, 0.018, 0.47, -1.75, a + math.pi / 4, G))
    ob = finish(parts, "xi_funnel_missile", -3.0, 2.0 / 6.0)  # 2.0 m: 10 in the rear skirt of a 28 m suit
    t = export(ob, "xi_funnel_missile")
    renders(ob, "xi_funnel_missile", 2.0)

if "std" in ONLY:
    # ================================================================ Federation standard missile (7.5 m)
    # UC style (Original): octagonal faceted body like Federation MS hardware, faceted ogive nose with a round seeker
    # window, large cross tail fins (R7-G), side sensor strip. Gustav Karl colours: dark blue-grey + light grey.
    reset()
    body_c = mat("sm_body", (0.27, 0.31, 0.38), 0.35, 0.42, grime=0.35, scratch=0.3)
    light = mat("sm_light", (0.68, 0.7, 0.72), 0.2, 0.42, grime=0.3, scratch=0.2)
    band = mat("sm_band", (0.82, 0.63, 0.12), 0.1, 0.45, grime=0.25)
    dark = mat("sm_dark", (0.07, 0.07, 0.075), 0.75, 0.42, grime=0.2)
    glass = mat("sm_seeker", (0.04, 0.07, 0.1), 0.0, 0.05, grime=0.0)
    line = mat("sm_line", (0.1, 0.11, 0.14), 0.3, 0.55, grime=0.0)
    flame = mat("sm_glow", (1, 0.6, 0.2), 0, 0.5, (1.0, 0.54, 0.16), 14.0, grime=0.0)
    white = mat("sm_white", (0.85, 0.85, 0.83), 0.1, 0.5, grime=0.1)
    M = [body_c, light, band, dark, glass, line, flame, white]
    B, Lt, Y, D, S, Ln, E, Wt = range(8)
    R0 = 0.46
    sp = [(3.75, 0.0), (3.73, 0.07), (3.66, 0.13),                       # seeker window (S)
          (3.64, 0.15), (3.6, 0.16),                                      # bezel (D)
          (3.2, 0.3), (2.7, 0.41), (2.4, R0 - 0.01),                      # faceted ogive nose (Lt)
          (2.38, R0 - 0.025), (2.34, R0 - 0.025), (2.32, R0),             # groove
          (2.15, R0), (1.95, R0),                                         # warhead band (Y)
          (0.62, R0), (0.6, R0 - 0.015), (0.56, R0 - 0.015), (0.54, R0),  # groove
          (-1.3, R0), (-1.32, R0 - 0.015), (-1.36, R0 - 0.015), (-1.38, R0),
          (-3.05, R0), (-3.12, R0 - 0.03), (-3.4, 0.36),                  # boat tail (B)
          (-3.44, 0.37), (-3.72, 0.38), (-3.75, 0.36),                    # nozzle bell (D)
          (-3.72, 0.31), (-3.5, 0.2), (-3.38, 0.13), (-3.34, 0.0)]        # inner wall + throat
    sb = [S, S, D, D, Lt, Lt, Lt, Ln, Ln, Ln, B, Y, B, Ln, Ln, Ln, B, Ln, Ln, Ln, B, B, B, D, D, D, D, D, D, E]
    body = lathe("sm_body", sp[:24] + [(-3.42, 0.0)], 8, sb[:23] + [D], M, sharp_deg=30)  # round nozzle is a separate lathe
    parts = [body]
    # nozzle bell and seeker are round: overlay rounder versions
    parts.append(lathe("sm_seek", sp[:5], 24, [S, S, D, D], M))
    parts.append(lathe("sm_noz", [(-3.36, 0.0), (-3.36, 0.37)] + sp[24:], 24, [D, D, D, D, D, D, D, D, E], M))
    rf = prof_r(sp[5:24])
    dec = Decals("sm_decals", rf, M, facets=8)
    st = math.pi / 4
    for k in range(8):
        c = st / 2 + k * st  # face centres
        dec.line_long(c, -3.0, -1.4, 0.012, Ln) if k % 2 == 0 else None
        if k % 2 == 1: dec.hatch(c, -0.9, -0.2, 0.14, 0.012, Ln, rivets=False)
        if k % 4 == 0: dec.hatch(c, 0.9, 1.6, 0.12, 0.012, Ln, rivets=False)
        for y in (2.3, 0.5, -1.4, -3.0):
            dec.dot(c - 0.22, y - 0.05, 0.01, D); dec.dot(c + 0.22, y - 0.05, 0.01, D)
    for c in (st / 2 + 2 * st, st / 2 + 6 * st):  # stencil: white block with navy bars, both sides
        dec.quad(c - 0.13, c + 0.13, 0.75, 1.0, Wt)
        dec.quad(c - 0.11, c + 0.11, 0.82, 0.845, Ln); dec.quad(c - 0.11, c + 0.11, 0.88, 0.905, Ln)
    parts.append(dec.obj())
    # side sensor strip (raised box, dark window) along the top face
    bpy.ops.mesh.primitive_cube_add(size=1)
    c = bpy.context.active_object; c.scale = (0.12, 1.1, 0.05); bpy.ops.object.transform_apply(scale=True)
    c.location = (0, 1.25, R0 * math.cos(st / 2) + 0.02); c.data.materials.append(light); bev(c, 0.015, 2); parts.append(c)
    bpy.ops.mesh.primitive_cube_add(size=1)
    c = bpy.context.active_object; c.scale = (0.07, 0.8, 0.02); bpy.ops.object.transform_apply(scale=True)
    c.location = (0, 1.25, R0 * math.cos(st / 2) + 0.047); c.data.materials.append(glass); bev(c, 0.006); parts.append(c)
    # R7-G (user: 'normal missiles have big tail fins'): cross fins, tip-to-tip 3.75 = half the body length (film frame
    # 导弹发射膝部和后裙甲2, Xi micro rounds read as a clear '+' head-on). Replaces the earlier ring-wing tail.
    for k in range(4):
        # on the octagon's vertices (angle 0 = vertex) so the rest pose reads as an upright '+'
        parts.append(fin("tfin%d" % k, 1.3, 0.45, 1.42, 0.8, 0.05, R0 - 0.01, -2.35, k * math.pi / 2, Lt))
        a2 = k * math.pi / 2
        d2 = Vector((math.cos(a2), 0, math.sin(a2)))
        parts.append(cyl("rcs%d" % k, 0.04, 0.05, d2, d2 * (R0 - 0.01) + Vector((0, 1.75, 0)), D, 8, 0.05))
        parts.append(cyl("rcs_in%d" % k, 0.026, 0.02, d2, d2 * (R0 + 0.016) + Vector((0, 1.75, 0)), E, 8, 0.026))
    ob = finish(parts, "std_missile", -3.75, 1.6 / 7.5)  # 1.6 m: forearm/elbow launcher round
    t = export(ob, "std_missile")
    renders(ob, "std_missile", 1.6)

if "micro" in ONLY:
    # ================================================================ Xi micro missile (forearm / knee launchers)
    # Film frame 全弹发射_前臂膝部 (local): thin dark stick ~1 m against the 28 m suit, yellow 4-point flare at the tail.
    # Xi carries 3-tube launchers in both forearms and knees, 7 rounds each (84). Modelled at 5.0 m, shipped at 1.0 m
    # (0.12 m dia). Approximation: the film shows only a silhouette; detail is plausible UC micro-missile.
    reset()
    grey = mat("mm_grey", (0.42, 0.44, 0.48), 0.5, 0.38, grime=0.3, scratch=0.2)
    white = mat("mm_white", (0.8, 0.81, 0.83), 0.15, 0.4, grime=0.25)
    dark = mat("mm_dark", (0.06, 0.06, 0.07), 0.7, 0.45, grime=0.2)
    glass = mat("mm_seeker", (0.03, 0.05, 0.09), 0.0, 0.06, grime=0.0)
    line = mat("mm_line", (0.15, 0.16, 0.19), 0.3, 0.55, grime=0.0)
    glow = mat("mm_glow", (1, 0.85, 0.4), 0, 0.5, (1.0, 0.8, 0.3), 14.0, grime=0.0)
    yel = mat("mm_band", (0.85, 0.62, 0.1), 0.1, 0.5, grime=0.1)
    M = [grey, white, dark, glass, line, glow, yel]
    G_, W_, D_, S_, L_, E_, Y_ = range(7)
    mp = [(2.5, 0.0), (2.42, 0.07), (2.3, 0.12),             # seeker (S)
          (2.28, 0.14), (1.6, 0.29), (1.5, 0.3),              # nose ogive (W)
          (1.48, 0.29), (1.45, 0.29), (1.43, 0.3),            # groove
          (1.2, 0.3), (1.05, 0.3),                            # band (Y)
          (-0.2, 0.3), (-0.22, 0.29), (-0.25, 0.29), (-0.27, 0.3),
          (-2.2, 0.3), (-2.3, 0.27), (-2.5, 0.24),            # boat tail / nozzle (D)
          (-2.47, 0.19), (-2.3, 0.12), (-2.25, 0.0)]          # inner wall + glow
    mb = [S_, S_, D_, W_, W_, L_, L_, L_, G_, Y_, G_, L_, L_, L_, G_, G_, D_, D_, D_, E_]
    parts = [lathe("mm_body", mp, 16, mb, M)]
    dec = Decals("mm_decals", prof_r(mp[3:17]), M)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        dec.line_long(a, -2.15, -0.3, 0.03, L_)
        dec.hatch(a + 0.6, 0.1, 0.8, 0.25, 0.025, L_, rivets=False)
        # R7-G: tip-to-tip 2.5 = half the length (film: clear '+' head-on, long swept narrow fins side-on)
        parts.append(fin("fin%d" % k, 0.85, 0.3, 0.96, 0.55, 0.04, 0.29, -1.55, k * math.pi / 2, G_))
    parts.append(dec.obj())
    ob = finish(parts, "xi_micro_missile", -2.5, 1.0 / 5.0)
    t = export(ob, "xi_micro_missile", lod_tris=200)
    renders(ob, "xi_micro_missile", 1.0)
