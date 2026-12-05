# ART-004 Blender mockup (run inside Blender 5.3 via MCP: exec(open(path).read())).
# Builds the ART004_Beam scene phases: charge / flash / afterglow; renders to work/art/.
import bpy, math
from mathutils import Vector

D = r"D:\Life_Program\Hathaway\assets\vfx\xi_beam"
OUT = r"D:\Life_Program\Hathaway\work\art"
sc = bpy.data.scenes["ART004_Beam"]
CAM = Vector((0, 0, 0))
MUZ = Vector((9, 46, -5))       # rifle muzzle ~47 m from a third-person camera
HIT = Vector((-240, 900, 150))  # impact on the target (~900 m)


def _emit_mix(n, color_out, alpha_out, strength):
    e = n.nodes.new('ShaderNodeEmission'); e.inputs['Strength'].default_value = strength
    tr = n.nodes.new('ShaderNodeBsdfTransparent'); mx = n.nodes.new('ShaderNodeMixShader')
    o = n.nodes.new('ShaderNodeOutputMaterial')
    n.links.new(color_out, e.inputs['Color']); n.links.new(alpha_out, mx.inputs['Fac'])
    n.links.new(tr.outputs[0], mx.inputs[1]); n.links.new(e.outputs[0], mx.inputs[2]); n.links.new(mx.outputs[0], o.inputs[0])


def beam_mat(name, strength, cut, alpha):
    """Cross-section from beam_profile_ramp.png, mirrored around the centre. cut=1 drops the core."""
    m = bpy.data.materials.new(name); m.use_nodes = True; n = m.node_tree; n.nodes.clear()
    tc = n.nodes.new('ShaderNodeTexCoord'); sp = n.nodes.new('ShaderNodeSeparateXYZ')
    a = n.nodes.new('ShaderNodeMath'); a.operation = 'MULTIPLY_ADD'; a.inputs[1].default_value = 2; a.inputs[2].default_value = -1
    ab = n.nodes.new('ShaderNodeMath'); ab.operation = 'ABSOLUTE'
    c2 = n.nodes.new('ShaderNodeMath'); c2.operation = 'MULTIPLY_ADD'; c2.inputs[1].default_value = 1 - 0.75 * cut; c2.inputs[2].default_value = 0.25 * cut
    cmb = n.nodes.new('ShaderNodeCombineXYZ'); cmb.inputs['Y'].default_value = 0.5
    t = n.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(D + r"\beam_profile_ramp.png", check_existing=True); t.extension = 'EXTEND'
    am = n.nodes.new('ShaderNodeMath'); am.operation = 'MULTIPLY'; am.inputs[1].default_value = alpha
    L = n.links.new
    L(tc.outputs['UV'], sp.inputs[0]); L(sp.outputs['X'], a.inputs[0]); L(a.outputs[0], ab.inputs[0]); L(ab.outputs[0], c2.inputs[0])
    L(c2.outputs[0], cmb.inputs['X']); L(cmb.outputs[0], t.inputs['Vector']); L(t.outputs['Alpha'], am.inputs[0])
    _emit_mix(n, t.outputs['Color'], am.outputs[0], strength)
    m.surface_render_method = 'BLENDED'
    return m


def _quad(name, verts, mat):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new()
    for i, (u, v) in enumerate([(0, 0), (1, 0), (1, 1), (0, 1)]): uv.data[i].uv = (u, v)
    me.materials.append(mat); ob = bpy.data.objects.new(name, me); sc.collection.objects.link(ob); return ob


def ribbon(name, a, b, width, mat):
    """Same construction as xi_beam.gdshader: quad billboarded around the beam axis."""
    axis = (b - a).normalized(); mid = (a + b) / 2
    side = axis.cross(mid - CAM).normalized() * width / 2
    return _quad(name, [a - side, a + side, b + side, b - side], mat)


def sprite(name, at, size, png, strength, alpha=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True; n = m.node_tree; n.nodes.clear()
    t = n.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(D + "\\" + png, check_existing=True)
    am = n.nodes.new('ShaderNodeMath'); am.operation = 'MULTIPLY'; am.inputs[1].default_value = alpha
    n.links.new(t.outputs['Alpha'], am.inputs[0])
    _emit_mix(n, t.outputs['Color'], am.outputs[0], strength)
    m.surface_render_method = 'BLENDED'
    f = (CAM - at).normalized(); r = Vector((0, 0, 1)).cross(f).normalized(); u = f.cross(r); h = size / 2
    return _quad(name, [at - r * h - u * h, at + r * h - u * h, at + r * h + u * h, at - r * h + u * h], m)


def phase(p):
    for o in list(sc.collection.objects):
        if o.type == 'MESH': bpy.data.objects.remove(o, do_unlink=True)
    if p == "charge":      # t = 40 ms of the 70 ms charge
        sprite("Muzzle", MUZ, 2.6, "muzzle_flare.png", 4.0)
    elif p == "flash":     # t = 60 ms after release (inside the 110 ms hold)
        sprite("Muzzle", MUZ, 9.0, "muzzle_flare.png", 6.0)
        ribbon("Beam", MUZ, HIT, 4.4, beam_mat("B_flash", 5.0, 0.0, 1.0))
        sprite("Flash", HIT, 110, "impact_flash.png", 6.0)
        sprite("Ring", HIT, 70, "impact_ring.png", 3.0, 0.7)
    elif p == "afterglow": # t = 260 ms (mid afterglow): core gone, halo 1.4x, alpha 0.45
        ribbon("Beam", MUZ, HIT, 4.4 * 1.4, beam_mat("B_after", 0.8, 1.0, 0.35))
        sprite("Ring", HIT, 200, "impact_ring.png", 2.0, 0.35)
        sprite("Flash", HIT, 60, "impact_flash.png", 2.5, 0.5)


def render_all():
    outs = {}
    for p in ("charge", "flash", "afterglow"):
        phase(p)
        sc.render.filepath = OUT + rf"\beam_{p}.png"
        bpy.ops.render.render(write_still=True, scene=sc.name)
        outs[p] = sc.render.filepath
    return outs
