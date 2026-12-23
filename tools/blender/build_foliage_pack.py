"""Build the 10 missing botanical & foliage assets in headless Blender 5.2 LTS.
(Note: 645.BMP = tree_acacia_bipinnate and 648.BMP = tree_broadleaf_dense were already built.)

  1. foliage_daisy_clump           (731.BMP)
  2. foliage_mushroom_red_single   (732.BMP)
  3. foliage_mushroom_red_cluster  (733.BMP)
  4. foliage_mushroom_brown_cluster(734.BMP)
  5. foliage_lily_pads             (735.BMP)
  6. foliage_cattails              (736.BMP)
  7. tree_palm_tropical            (737.BMP)
  8. foliage_bush_round            (740.BMP)
  9. foliage_planter_bush          (652.BMP)
 10. foliage_planter_hedge         (653.BMP)

All assets encode:
- UVMap (TEXCOORD_0)
- WindMap (TEXCOORD_1): (flutter_weight, branch_flex) — Godot reads 1.0 - UV2.y after glTF flip
- Color (COLOR_0): baked AO RGB=(ao,ao,ao), A=1.0 strictly

Outputs:
- assets/models/environment/*.glb
- art/blender/foliage_pack.blend
- art/previews/foliage_pack_preview.png (labeled 5x2 Cycles sheet)
"""

import math
import os
import random
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX_DIR = os.path.join(REPO_ROOT, "assets", "textures", "foliage")
OUT_GLB_DIR = os.path.join(REPO_ROOT, "assets", "models", "environment")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "foliage_pack.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "foliage_pack_preview.png")
TMP_TILE = "/tmp/foliage_preview_tile.png"
ALPHA_CUTOFF = 0.45


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name):
    if name in bpy.data.collections:
        return bpy.data.collections[name]
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def load_image(filename, colorspace):
    img = bpy.data.images.load(os.path.join(TEX_DIR, filename), check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_pbr_mat(name, tex_prefix, normal_strength=0.95, specular=0.35):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    ta = nt.nodes.new("ShaderNodeTexImage")
    ta.image = load_image(f"{tex_prefix}_albedo.png", "sRGB")
    nt.links.new(ta.outputs["Color"], bsdf.inputs["Base Color"])
    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = load_image(f"{tex_prefix}_roughness.png", "Non-Color")
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = load_image(f"{tex_prefix}_normal.png", "Non-Color")
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = normal_strength
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    mat.use_backface_culling = True
    return mat


def make_solid_mat(name, rgb, roughness=0.62, specular=0.32, double_sided=False):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    mat.use_backface_culling = not double_sided
    return mat


def make_foliage_cutout_mat(name, tex_prefix, normal_strength=0.68, cutoff=ALPHA_CUTOFF):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    ta = nt.nodes.new("ShaderNodeTexImage")
    ta.image = load_image(f"{tex_prefix}_albedo.png", "sRGB")
    ta.extension = "CLIP"
    nt.links.new(ta.outputs["Color"], bsdf.inputs["Base Color"])

    lt = nt.nodes.new("ShaderNodeMath")
    lt.operation = "LESS_THAN"
    lt.inputs[1].default_value = cutoff
    nt.links.new(ta.outputs["Alpha"], lt.inputs[0])
    sub = nt.nodes.new("ShaderNodeMath")
    sub.operation = "SUBTRACT"
    sub.inputs[0].default_value = 1.0
    nt.links.new(lt.outputs["Value"], sub.inputs[1])
    nt.links.new(sub.outputs["Value"], bsdf.inputs["Alpha"])

    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = load_image(f"{tex_prefix}_roughness.png", "Non-Color")
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = load_image(f"{tex_prefix}_normal.png", "Non-Color")
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = normal_strength
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.28
    mat.use_backface_culling = False
    mat.alpha_threshold = cutoff
    return mat


# ---------------------------------------------------------------------------
# Mesh Helpers
# ---------------------------------------------------------------------------

def get_layers(bm):
    uv0 = bm.loops.layers.uv.verify()
    uv1 = bm.loops.layers.uv.get("WindMap") or bm.loops.layers.uv.new("WindMap")
    col = bm.loops.layers.color.get("Color") or bm.loops.layers.color.new("Color")
    return uv0, uv1, col


def set_face_ao_and_wind(f, uv1, col, w_fl, w_fx, ao=0.92):
    for lp in f.loops:
        lp[uv1].uv = (w_fl, w_fx)
        lp[col] = (ao, ao, ao, 1.0)


def _basis(forward):
    f = forward.normalized()
    ref = Vector((0, 0, 1)) if abs(f.z) < 0.92 else Vector((1, 0, 0))
    r = f.cross(ref).normalized()
    u = r.cross(f).normalized()
    return r, f, u


def add_tube(bm, pts, radii, mat_idx=0, sides=7, flex_vals=None, flut_vals=None, uv_v_scale=1.0, ao_fn=None):
    uv0, uv1, col = get_layers(bm)
    n = len(pts)
    if flex_vals is None:
        flex_vals = [0.0] * n
    if flut_vals is None:
        flut_vals = [0.0] * n
    rings = []
    arc = 0.0
    prev_r = None
    for i in range(n):
        t = pts[1] - pts[0] if i == 0 else (pts[-1] - pts[-2] if i == n - 1 else pts[i + 1] - pts[i - 1])
        t = t.normalized()
        if i > 0:
            arc += (pts[i] - pts[i - 1]).length
        if prev_r is None:
            r, _, u = _basis(t)
        else:
            r = prev_r - t * prev_r.dot(t)
            r = r.normalized() if r.length > 1e-5 else _basis(t)[0]
            u = r.cross(t).normalized()
        prev_r = r
        ring = [bm.verts.new(pts[i] + (r * math.cos(2 * math.pi * s / sides) + u * math.sin(2 * math.pi * s / sides)) * radii[i]) for s in range(sides)]
        rings.append((ring, arc, flut_vals[i], flex_vals[i]))
    for i in range(n - 1):
        r0, v0, wf0, fx0 = rings[i]
        r1, v1, wf1, fx1 = rings[i + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.material_index = mat_idx
            f.smooth = True
            f.loops[0][uv0].uv = (s / sides, v0 * uv_v_scale)
            f.loops[1][uv0].uv = ((s + 1) / sides, v0 * uv_v_scale)
            f.loops[2][uv0].uv = ((s + 1) / sides, v1 * uv_v_scale)
            f.loops[3][uv0].uv = (s / sides, v1 * uv_v_scale)
            f.loops[0][uv1].uv = (wf0, fx0)
            f.loops[1][uv1].uv = (wf0, fx0)
            f.loops[2][uv1].uv = (wf1, fx1)
            f.loops[3][uv1].uv = (wf1, fx1)
            ao = ao_fn(i / max(1, n - 1)) if ao_fn else (0.72 + 0.28 * (i / max(1, n - 1)))
            for lp in f.loops:
                lp[col] = (ao, ao, ao, 1.0)
    if radii[-1] > 0.004:
        try:
            tf = bm.faces.new(rings[-1][0])
            tf.material_index = mat_idx
            tf.smooth = True
            set_face_ao_and_wind(tf, uv1, col, flut_vals[-1], flex_vals[-1], 0.92)
        except ValueError:
            pass


def add_curved_card(bm, origin, forward, up_hint, width, length, mat_idx=0, camber=0.14, droop=0.12, roll=0.0, seg_u=2, seg_v=3, flex_base=0.15, flex_tip=0.95, flut_base=0.08, flut_tip=1.0, ao_base=0.62, ao_tip=0.98):
    uv0, uv1, col = get_layers(bm)
    f = forward.normalized()
    u_ref = up_hint.normalized()
    if abs(f.dot(u_ref)) > 0.96:
        u_ref = Vector((1, 0, 0)) if abs(f.x) < 0.8 else Vector((0, 1, 0))
    right = f.cross(u_ref).normalized()
    up = right.cross(f).normalized()
    if abs(roll) > 1e-4:
        rm = Matrix.Rotation(roll, 3, f)
        right, up = rm @ right, rm @ up
    grid = []
    for iv in range(seg_v + 1):
        v = iv / seg_v
        row = []
        for iu in range(seg_u + 1):
            u = iu / seg_u
            su = (u - 0.5) * 2.0
            za = camber * (1.0 - su * su) * math.sin(v * math.pi) * width * 0.45
            zd = -droop * (v * v) * length
            pos = origin + right * (su * width * 0.5) + f * (v * length) + up * (za + zd)
            wf = min(1.0, flut_base + (flut_tip - flut_base) * v)
            fx = min(1.0, flex_base + (flex_tip - flex_base) * v)
            ao = min(1.0, ao_base + (ao_tip - ao_base) * v)
            row.append((bm.verts.new(pos), u, v, wf, fx, ao))
        grid.append(row)
    for iv in range(seg_v):
        for iu in range(seg_u):
            a, b, c, d = grid[iv][iu], grid[iv][iu + 1], grid[iv + 1][iu + 1], grid[iv + 1][iu]
            fc = bm.faces.new((a[0], b[0], c[0], d[0]))
            fc.material_index = mat_idx
            fc.smooth = True
            for lp, node in zip(fc.loops, (a, b, c, d)):
                lp[uv0].uv = (node[1], node[2])
                lp[uv1].uv = (node[3], node[4])
                lp[col] = (node[5], node[5], node[5], 1.0)


def finalize(name, bm, materials, col):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    if len(mesh.uv_layers) >= 1:
        mesh.uv_layers[0].active = True
        mesh.uv_layers[0].active_render = True
    if mesh.color_attributes:
        ca = mesh.color_attributes.get("Color") or mesh.color_attributes[0]
        mesh.color_attributes.active_color = ca
        mesh.color_attributes.render_color_index = list(mesh.color_attributes).index(ca)
    for m in materials:
        mesh.materials.append(m)
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    col.objects.link(obj)
    tris = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    return obj, tris


def _add_single_mushroom(bm, pos, height, cap_r, tilt_euler, mat_cap, mat_stem, sides=12):
    uv0, uv1, col = get_layers(bm)
    rm = Euler(tilt_euler, "XYZ").to_matrix()
    # Curved stipe
    stem_pts = [
        pos + rm @ Vector((0, 0, -0.02)),
        pos + rm @ Vector((0.01 * cap_r, 0, height * 0.35)),
        pos + rm @ Vector((-0.01 * cap_r, 0.01 * cap_r, height * 0.72)),
        pos + rm @ Vector((0, 0, height * 0.92)),
    ]
    stem_r = [cap_r * 0.34, cap_r * 0.25, cap_r * 0.21, cap_r * 0.22]
    add_tube(bm, stem_pts, stem_r, mat_idx=mat_stem, sides=8, flex_vals=[0.0, 0.04, 0.08, 0.12], flut_vals=[0.0] * 4, ao_fn=lambda t: 0.62 + 0.26 * t)

    # Mushroom cap lathe profile (dome top + underside gill skirt)
    center = pos + rm @ Vector((0, 0, height * 0.86))
    profile = [
        (0.00, cap_r * 0.62, 1.00),
        (cap_r * 0.38, cap_r * 0.56, 0.96),
        (cap_r * 0.72, cap_r * 0.40, 0.90),
        (cap_r * 0.94, cap_r * 0.18, 0.82),
        (cap_r * 1.00, cap_r * 0.02, 0.74),
        (cap_r * 0.92, -cap_r * 0.05, 0.54),
        (cap_r * 0.24, -cap_r * 0.02, 0.48),
    ]
    rings = []
    for rad, pz, ao_v in profile:
        if rad < 0.001:
            rings.append(([bm.verts.new(center + rm @ Vector((0, 0, pz)))], ao_v, rad))
        else:
            ring = [bm.verts.new(center + rm @ Vector((math.cos(2 * math.pi * s / sides) * rad, math.sin(2 * math.pi * s / sides) * rad, pz))) for s in range(sides)]
            rings.append((ring, ao_v, rad))
    for i in range(len(rings) - 1):
        r0, ao0, rad0 = rings[i]
        r1, ao1, rad1 = rings[i + 1]
        is_gill = (i >= 4)
        midx = mat_stem if is_gill else mat_cap
        for s in range(sides):
            sn = (s + 1) % sides
            if len(r0) == 1:
                fc = bm.faces.new((r0[0], r1[s], r1[sn]))
                uvs = [(0.5, 0.5), (0.5 + math.cos(2 * math.pi * s / sides) * 0.22, 0.5 + math.sin(2 * math.pi * s / sides) * 0.22), (0.5 + math.cos(2 * math.pi * sn / sides) * 0.22, 0.5 + math.sin(2 * math.pi * sn / sides) * 0.22)]
                aos = [ao0, ao1, ao1]
            else:
                fc = bm.faces.new((r0[s], r1[s], r1[sn], r0[sn]))
                a0, a1 = 2 * math.pi * s / sides, 2 * math.pi * sn / sides
                u_sc0 = min(0.49, 0.49 * (rad0 / max(cap_r, 0.01)))
                u_sc1 = min(0.49, 0.49 * (rad1 / max(cap_r, 0.01)))
                uvs = [(0.5 + math.cos(a0) * u_sc0, 0.5 + math.sin(a0) * u_sc0), (0.5 + math.cos(a0) * u_sc1, 0.5 + math.sin(a0) * u_sc1), (0.5 + math.cos(a1) * u_sc1, 0.5 + math.sin(a1) * u_sc1), (0.5 + math.cos(a1) * u_sc0, 0.5 + math.sin(a1) * u_sc0)]
                aos = [ao0, ao1, ao1, ao0]
            fc.material_index = midx
            fc.smooth = True
            for lp, uv, av in zip(fc.loops, uvs, aos):
                lp[uv0].uv = uv
                lp[uv1].uv = (0.0, 0.14)
                lp[col] = (av, av, av, 1.0)


# ---------------------------------------------------------------------------
# 10 Builders
# ---------------------------------------------------------------------------

def build_daisy_clump(col, mats):
    rng = random.Random(601)
    bm = bmesh.new()
    uv0, uv1, col_l = get_layers(bm)
    specs = [
        ((0.00, 0.00), 0.42, 0.085, (0.08, -0.05)),
        ((-0.14, 0.08), 0.34, 0.072, (-0.18, 0.12)),
        ((0.15, 0.06), 0.37, 0.075, (0.20, 0.10)),
        ((-0.09, -0.14), 0.29, 0.065, (-0.12, -0.22)),
        ((0.11, -0.12), 0.32, 0.070, (0.14, -0.16)),
        ((0.02, 0.17), 0.27, 0.062, (0.04, 0.22)),
        ((-0.19, -0.04), 0.25, 0.058, (-0.24, -0.05)),
    ]
    for (bx, by), h, pr, (lx, ly) in specs:
        pts = [Vector((bx, by, -0.03)), Vector((bx + lx * 0.25, by + ly * 0.25, h * 0.35)), Vector((bx + lx * 0.6, by + ly * 0.6, h * 0.72)), Vector((bx + lx, by + ly, h))]
        add_tube(bm, pts, [0.011, 0.009, 0.007, 0.006], mat_idx=0, sides=5, flex_vals=[0.0, 0.24, 0.56, 0.88], flut_vals=[0.0, 0.12, 0.32, 0.52])
        # Two small stem leaves
        for l_side, l_idx in ((-1, 1), (1, 2)):
            az = rng.uniform(0, 6.28)
            dv = Vector((math.cos(az) * 0.85 * l_side, math.sin(az) * 0.85, 0.38)).normalized()
            add_curved_card(bm, pts[l_idx], dv, Vector((0, 0, 1)), 0.042, 0.11, mat_idx=0, camber=0.12, droop=0.16, seg_u=1, seg_v=2, flex_base=0.25 + l_idx * 0.16, flex_tip=0.72, flut_base=0.12, flut_tip=0.68)
        # Flower head tilted gently outward
        head = pts[-1]
        up_n = Vector((lx * 0.6, ly * 0.6, 1.0)).normalized()
        rm = Vector((0, 0, 1)).rotation_difference(up_n).to_matrix()
        # Golden disk center (small domed cap)
        dc = bm.verts.new(head + rm @ Vector((0, 0, pr * 0.24)))
        ring = [bm.verts.new(head + rm @ Vector((math.cos(2 * math.pi * k / 10) * pr * 0.34, math.sin(2 * math.pi * k / 10) * pr * 0.34, 0.004))) for k in range(10)]
        for k in range(10):
            fc = bm.faces.new((dc, ring[k], ring[(k + 1) % 10]))
            fc.material_index = 2
            fc.smooth = True
            set_face_ao_and_wind(fc, uv1, col_l, 0.55, 0.88, 0.98)
        # 12 crisp white petals
        for p in range(12):
            ang = 2 * math.pi * p / 12 + rng.uniform(-0.08, 0.08)
            dir_l = rm @ Vector((math.cos(ang), math.sin(ang), 0.08)).normalized()
            add_curved_card(bm, head + rm @ Vector((math.cos(ang) * pr * 0.26, math.sin(ang) * pr * 0.26, 0.0)), dir_l, up_n, pr * 0.32, pr * 0.82, mat_idx=1, camber=0.06, droop=0.14, seg_u=1, seg_v=2, flex_base=0.86, flex_tip=1.0, flut_base=0.55, flut_tip=1.0, ao_base=0.90, ao_tip=1.0)
    return finalize("foliage_daisy_clump", bm, [mats["stem_green"], mats["petal_white"], mats["daisy_center"]], col)


def build_mushroom_red_single(col, mats):
    bm = bmesh.new()
    _add_single_mushroom(bm, Vector((0, 0, 0)), 0.32, 0.17, (0.04, -0.05, 0.2), mat_cap=0, mat_stem=1, sides=14)
    return finalize("foliage_mushroom_red_single", bm, [mats["mush_red_spot"], mats["mush_cream"]], col)


def build_mushroom_red_cluster(col, mats):
    bm = bmesh.new()
    items = [
        (Vector((0.00, 0.00, 0)), 0.34, 0.15, (0.05, -0.06, 0.1)),
        (Vector((-0.20, 0.08, 0)), 0.25, 0.12, (-0.12, 0.10, 1.2)),
        (Vector((0.20, 0.06, 0)), 0.29, 0.13, (0.14, 0.08, 2.3)),
        (Vector((-0.10, -0.17, 0)), 0.19, 0.09, (-0.08, -0.16, 0.7)),
        (Vector((0.12, -0.15, 0)), 0.22, 0.10, (0.10, -0.12, 1.8)),
        (Vector((0.02, 0.20, 0)), 0.17, 0.08, (0.02, 0.15, 2.9)),
    ]
    for pos, h, r, tilt in items:
        _add_single_mushroom(bm, pos, h, r, tilt, mat_cap=0, mat_stem=1, sides=12)
    return finalize("foliage_mushroom_red_cluster", bm, [mats["mush_amanita"], mats["mush_cream"]], col)


def build_mushroom_brown_cluster(col, mats):
    bm = bmesh.new()
    items = [
        (Vector((-0.06, 0.04, 0)), 0.31, 0.14, (-0.06, 0.08, 0.4)),
        (Vector((0.17, 0.06, 0)), 0.26, 0.13, (0.12, -0.06, 1.5)),
        (Vector((-0.22, -0.08, 0)), 0.21, 0.10, (-0.14, -0.08, 2.2)),
        (Vector((0.08, -0.16, 0)), 0.23, 0.10, (0.08, -0.14, 0.9)),
        (Vector((-0.08, -0.18, 0)), 0.16, 0.08, (-0.10, -0.12, 2.8)),
        (Vector((0.06, 0.19, 0)), 0.19, 0.09, (0.04, 0.16, 1.1)),
    ]
    for pos, h, r, tilt in items:
        _add_single_mushroom(bm, pos, h, r, tilt, mat_cap=0, mat_stem=1, sides=12)
    return finalize("foliage_mushroom_brown_cluster", bm, [mats["mush_brown"], mats["mush_brown_stem"]], col)


def build_lily_pads(col, mats):
    bm = bmesh.new()
    uv0, uv1, col_l = get_layers(bm)
    pads = [
        (Vector((-0.30, 0.24, 0.02)), 0.32, 0.4),
        (Vector((0.30, 0.20, 0.02)), 0.22, 2.2),
        (Vector((-0.26, -0.26, 0.02)), 0.20, 4.1),
        (Vector((0.24, -0.24, 0.02)), 0.28, 5.4),
    ]
    for center, rad, rot_z in pads:
        vc = bm.verts.new(center + Vector((0, 0, 0.004)))
        segs = 14
        gap = 0.48
        ring = []
        for s in range(segs + 1):
            ang = rot_z + gap * 0.5 + (2 * math.pi - gap) * (s / segs)
            wav = math.sin(ang * 3.0) * 0.006
            ring.append(bm.verts.new(center + Vector((math.cos(ang) * rad, math.sin(ang) * rad, 0.018 + wav))))
        for s in range(segs):
            fc = bm.faces.new((vc, ring[s], ring[s + 1]))
            fc.material_index = 0
            fc.smooth = True
            a0 = gap * 0.5 + (2 * math.pi - gap) * (s / segs)
            a1 = gap * 0.5 + (2 * math.pi - gap) * ((s + 1) / segs)
            fc.loops[0][uv0].uv = (0.5, 0.5)
            fc.loops[1][uv0].uv = (0.5 + math.cos(a0) * 0.48, 0.5 + math.sin(a0) * 0.48)
            fc.loops[2][uv0].uv = (0.5 + math.cos(a1) * 0.48, 0.5 + math.sin(a1) * 0.48)
            for lp in fc.loops:
                lp[uv1].uv = (0.05, 0.20)
                lp[col_l] = (0.94, 0.94, 0.94, 1.0)
    return finalize("foliage_lily_pads", bm, [mats["lily_pad"]], col)


def build_cattails(col, mats):
    rng = random.Random(606)
    bm = bmesh.new()
    stalks = [
        ((0.00, 0.00), 1.48, (0.06, -0.05)),
        ((-0.14, 0.06), 1.32, (-0.14, 0.09)),
        ((0.15, 0.05), 1.38, (0.16, 0.08)),
        ((-0.07, -0.11), 1.18, (-0.09, -0.12)),
        ((0.09, -0.10), 1.24, (0.11, -0.11)),
    ]
    for (bx, by), h, (lx, ly) in stalks:
        pts = [Vector((bx, by, -0.04)), Vector((bx + lx * 0.18, by + ly * 0.18, h * 0.32)), Vector((bx + lx * 0.48, by + ly * 0.48, h * 0.64)), Vector((bx + lx * 0.85, by + ly * 0.85, h * 0.90)), Vector((bx + lx, by + ly, h))]
        add_tube(bm, pts, [0.015, 0.013, 0.011, 0.009, 0.005], mat_idx=0, sides=6, flex_vals=[0.0, 0.18, 0.48, 0.78, 0.98], flut_vals=[0.0, 0.08, 0.22, 0.42, 0.65])
        # Velvety brown cattail spike near top
        p_bot = pts[3].lerp(pts[2], 0.38)
        p_top = pts[3].lerp(pts[4], 0.28)
        add_tube(bm, [p_bot, p_bot.lerp(p_top, 0.5), p_top], [0.028, 0.032, 0.026], mat_idx=1, sides=8, flex_vals=[0.62, 0.74, 0.86], flut_vals=[0.25, 0.36, 0.48])
    # 10 gracefully arching dark-green sedge blades
    for k in range(10):
        az = k * (2 * math.pi / 10) + rng.uniform(-0.22, 0.22)
        bx, by = math.cos(az) * rng.uniform(0.04, 0.16), math.sin(az) * rng.uniform(0.04, 0.16)
        dv = Vector((math.cos(az) * 0.42, math.sin(az) * 0.42, 0.92)).normalized()
        add_curved_card(bm, Vector((bx, by, -0.04)), dv, Vector((0, 0, 1)), 0.075, rng.uniform(0.75, 1.18), mat_idx=0, camber=0.14, droop=0.28, roll=rng.uniform(-0.3, 0.3), seg_u=1, seg_v=4, flex_base=0.0, flex_tip=0.98, flut_base=0.02, flut_tip=0.95, ao_base=0.52, ao_tip=0.96)
    return finalize("foliage_cattails", bm, [mats["reed_green"], mats["cattail_velvet"]], col)


def build_palm_tropical(col, mats):
    rng = random.Random(607)
    bm = bmesh.new()
    # Graceful curved tall ringed palm trunk
    trunk_pts = []
    trunk_r = []
    for i in range(11):
        t = i / 10.0
        px = math.sin(t * 1.4) * 0.42
        py = -math.sin(t * 0.9) * 0.16
        pz = -0.08 + t * 5.45
        trunk_pts.append(Vector((px, py, pz)))
        trunk_r.append(0.24 * (1.0 - 0.50 * t) + (0.04 if i == 0 else 0.0))
    flex_t = [(i / 10.0) ** 1.7 * 0.28 for i in range(11)]
    add_tube(bm, trunk_pts, trunk_r, mat_idx=0, sides=9, flex_vals=flex_t, flut_vals=[0.0] * 11, uv_v_scale=0.65, ao_fn=lambda t: 0.72 + 0.24 * t)

    crown = trunk_pts[-1] + Vector((0, 0, -0.10))
    # 4 coconuts tucked beneath crown
    for k in range(4):
        az = k * (math.pi * 0.5) + 0.35
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.115, matrix=Matrix.Translation(crown + Vector((math.cos(az) * 0.20, math.sin(az) * 0.20, -0.18))))
    uv0, uv1, col_l = get_layers(bm)
    for f in bm.faces:
        if f.material_index == 0 and f.calc_center_median().z > 5.0 and abs(f.calc_center_median().x - crown.x) < 0.45:
            # Assign coconut material to newly created icosphere faces (all verts far from trunk tip ring? check z < crown.z - 0.04 and rad > 0.13)
            if f.calc_center_median().z < crown.z - 0.06:
                f.material_index = 2
                set_face_ao_and_wind(f, uv1, col_l, 0.04, 0.28, 0.72)

    # 9 lush arching pinnate tropical fronds
    for k in range(9):
        az = k * (2 * math.pi / 9) + rng.uniform(-0.14, 0.14)
        elev = 0.22 if k % 2 == 0 else 0.48
        dv = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev))).normalized()
        add_curved_card(bm, crown + dv * 0.08, dv, Vector((0, 0, 1)), 1.48, 2.75, mat_idx=1, camber=0.28, droop=0.38, roll=rng.uniform(-0.12, 0.12), seg_u=2, seg_v=5, flex_base=0.28, flex_tip=1.0, flut_base=0.06, flut_tip=1.0, ao_base=0.64, ao_tip=1.0)
    return finalize("tree_palm_tropical", bm, [mats["palm_bark"], mats["fol_palm"], mats["coconut"]], col)


def _populate_bush_cards(bm, center, rx, ry, rz, count, mat_idx, seed, card_w=0.68, card_l=0.68, base_flex=0.14):
    rng = random.Random(seed)
    for k in range(count):
        az = rng.uniform(0, 2 * math.pi)
        el = rng.uniform(-0.08, 1.15)
        dv = Vector((math.cos(az) * math.cos(el), math.sin(az) * math.cos(el), math.sin(el))).normalized()
        anc = center + Vector((dv.x * rx * rng.uniform(0.05, 0.35), dv.y * ry * rng.uniform(0.05, 0.35), dv.z * rz * rng.uniform(0.05, 0.35)))
        add_curved_card(bm, anc, dv, Vector((0, 0, 1)), card_w * rng.uniform(0.84, 1.18), card_l * rng.uniform(0.86, 1.18), mat_idx=mat_idx, camber=0.22, droop=0.14, roll=rng.uniform(-1.1, 1.1), seg_u=2, seg_v=2, flex_base=base_flex, flex_tip=0.92, flut_base=0.10, flut_tip=1.0, ao_base=0.52, ao_tip=0.98)


def _add_brick_box(bm, hx, hy, height, mat_idx=0):
    uv0, uv1, col_l = get_layers(bm)
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0, height * 0.5 - 0.04)) @ Matrix.Diagonal((hx * 2.0, hy * 2.0, height + 0.04, 1.0)))
    verts = res["verts"]
    bmesh.ops.bevel(bm, geom=list({e for v in verts for e in v.link_edges}), offset=0.025, segments=1, affect="EDGES", clamp_overlap=True)
    for f in bm.faces:
        if any(v in verts for v in f.verts) or f.calc_center_median().z < height + 0.05:
            f.material_index = mat_idx
            f.smooth = False
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for lp in f.loops:
                p = lp.vert.co
                lp[uv0].uv = (p.x * 0.9, p.y * 0.9) if (az >= ax and az >= ay) else ((p.y * 0.9, p.z * 0.9) if ax >= ay else (p.x * 0.9, p.z * 0.9))
                lp[uv1].uv = (0.0, 0.0) # Brick planter strictly rigid
                ao = 0.72 if p.z < 0.08 else 0.92
                lp[col_l] = (ao, ao, ao, 1.0)


def build_bush_round(col, mats):
    bm = bmesh.new()
    # Grounded symmetrical outer skirt ring so shrub sits evenly on soil from all 360 degrees
    for k in range(10):
        az = k * (2 * math.pi / 10)
        dv = Vector((math.cos(az) * 0.92, math.sin(az) * 0.92, 0.34)).normalized()
        add_curved_card(bm, Vector((math.cos(az) * 0.14, math.sin(az) * 0.14, 0.04)), dv, Vector((0, 0, 1)), 0.72, 0.68, mat_idx=0, camber=0.22, droop=0.14, roll=0.18 * (1 if k % 2 == 0 else -1), seg_u=2, seg_v=2, flex_base=0.04, flex_tip=0.86, flut_base=0.08, flut_tip=0.95, ao_base=0.48, ao_tip=0.94)
    _populate_bush_cards(bm, Vector((0, 0, 0.18)), 0.42, 0.42, 0.42, 26, mat_idx=0, seed=608, card_w=0.72, card_l=0.72, base_flex=0.08)
    return finalize("foliage_bush_round", bm, [mats["fol_bush_round"]], col)


def build_planter_bush(col, mats):
    bm = bmesh.new()
    _add_brick_box(bm, 0.56, 0.56, 0.36, mat_idx=0)
    _populate_bush_cards(bm, Vector((0, 0, 0.42)), 0.40, 0.40, 0.58, 36, mat_idx=1, seed=609, card_w=0.68, card_l=0.74, base_flex=0.14)
    return finalize("foliage_planter_bush", bm, [mats["brick_planter"], mats["fol_hedge_dark"]], col)


def build_planter_hedge(col, mats):
    bm = bmesh.new()
    _add_brick_box(bm, 1.02, 0.46, 0.36, mat_idx=0)
    for ox in (-0.56, 0.0, 0.56):
        _populate_bush_cards(bm, Vector((ox, 0, 0.38)), 0.34, 0.28, 0.26, 16, mat_idx=1, seed=610 + int(ox * 10), card_w=0.58, card_l=0.52, base_flex=0.12)
    return finalize("foliage_planter_hedge", bm, [mats["brick_planter"], mats["fol_hedge_dark"]], col)


# ---------------------------------------------------------------------------
# Export & Preview
# ---------------------------------------------------------------------------

def export_glb(obj):
    os.makedirs(OUT_GLB_DIR, exist_ok=True)
    out_path = os.path.join(OUT_GLB_DIR, f"{obj.name}.glb")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
        export_cameras=False,
        export_lights=False,
    )
    print(f"  [glb] {obj.name}.glb ({os.path.getsize(out_path) / 1024.0:.1f} KB)")


def render_preview(entries):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.transparent_max_bounces = 32
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.resolution_x = 512
    scene.render.resolution_y = 512
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("FolPreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.06, 0.08, 0.10, 1.0)
    bg.inputs["Strength"].default_value = 0.72

    rig = get_or_create_collection("Preview_Rig")
    kd = bpy.data.lights.new("KeySun", type="SUN")
    kd.energy = 3.2
    kd.color = (1.0, 0.96, 0.88)
    ko = bpy.data.objects.new("KeySun", kd)
    rig.objects.link(ko)
    ko.rotation_euler = Euler((math.radians(48), math.radians(12), math.radians(-35)), "XYZ")

    fd = bpy.data.lights.new("FillSun", type="SUN")
    fd.energy = 1.25
    fd.color = (0.76, 0.86, 1.0)
    fo = bpy.data.objects.new("FillSun", fd)
    rig.objects.link(fo)
    fo.rotation_euler = Euler((math.radians(64), math.radians(-10), math.radians(145)), "XYZ")

    cd = bpy.data.cameras.new("PreviewCam")
    cd.lens = 50.0
    co = bpy.data.objects.new("PreviewCam", cd)
    rig.objects.link(co)
    scene.camera = co

    for o, _ in entries:
        o.hide_render = True

    cols, rows = 5, 2
    sheet = Image.new("RGB", (cols * 512, rows * 512), (14, 18, 22))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
        font_sm = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14)
    except Exception:
        font = font_sm = ImageFont.load_default()

    vfov = 2.0 * math.atan(cd.sensor_height / (2.0 * cd.lens))
    for i, (obj, tris) in enumerate(entries):
        obj.hide_render = False
        pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
        mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        sz = mx - mn
        center = (mn + mx) * 0.5
        radius = max(sz.x, sz.y, sz.z) * 0.56
        dist = max(0.35, radius / math.tan(vfov * 0.5) * 1.48)
        el = math.radians(42.0 if "lily" in obj.name else 18.0)
        az = math.radians(-24.0)
        eye = Vector((center.x + dist * math.cos(el) * math.sin(az), center.y - dist * math.cos(el) * math.cos(az), center.z + dist * math.sin(el)))
        co.location = eye
        co.rotation_euler = (center - eye).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = TMP_TILE
        bpy.ops.render.render(write_still=True)

        tile = Image.open(TMP_TILE).convert("RGB")
        ox, oy = (i % cols) * 512, (i // cols) * 512
        sheet.paste(tile, (ox, oy))
        draw.rectangle([ox + 6, oy + 6, ox + 506, oy + 54], fill=(10, 14, 18))
        draw.text((ox + 14, oy + 10), f"{i + 1}. {obj.name}", fill=(242, 246, 250), font=font)
        draw.text((ox + 14, oy + 32), f"{sz.x:.2f}x{sz.y:.2f}x{sz.z:.2f}m  |  {tris} tris", fill=(170, 205, 175), font=font_sm)
        obj.hide_render = True
        print(f"  [preview] {i + 1}/10 {obj.name}: {tris} tris")

    for o, _ in entries:
        o.hide_render = False
    if os.path.exists(TMP_TILE):
        os.remove(TMP_TILE)
    os.makedirs(os.path.dirname(OUT_PREVIEW), exist_ok=True)
    sheet.save(OUT_PREVIEW)
    print(f"Saved preview: {OUT_PREVIEW}")


def main():
    clear_scene()
    mats = {
        "palm_bark": make_pbr_mat("Mat_Env_Bark_Palm", "palm_bark", normal_strength=1.05, specular=0.28),
        "brick_planter": make_pbr_mat("Mat_Env_Brick_Planter", "brick_planter", normal_strength=1.10, specular=0.30),
        "mush_red_spot": make_pbr_mat("Mat_Env_Mushroom_RedSpot", "mushroom_red_spotted", normal_strength=0.65, specular=0.40),
        "mush_amanita": make_pbr_mat("Mat_Env_Mushroom_Amanita", "mushroom_red_amanita", normal_strength=0.70, specular=0.45),
        "mush_brown": make_pbr_mat("Mat_Env_Mushroom_Brown", "mushroom_brown", normal_strength=0.75, specular=0.32),
        "mush_cream": make_solid_mat("Mat_Env_Mushroom_Cream", (0.86, 0.82, 0.74), roughness=0.72),
        "mush_brown_stem": make_solid_mat("Mat_Env_Mushroom_BrownStem", (0.34, 0.29, 0.22), roughness=0.78),
        "lily_pad": make_pbr_mat("Mat_Env_Foliage_LilyPad", "lily_pad", normal_strength=0.72, specular=0.48),
        "cattail_velvet": make_pbr_mat("Mat_Env_Foliage_CattailVelvet", "cattail_velvet", normal_strength=0.85, specular=0.18),
        "reed_green": make_solid_mat("Mat_Env_Foliage_Reed", (0.19, 0.34, 0.14), roughness=0.58, double_sided=True),
        "stem_green": make_solid_mat("Mat_Env_Foliage_Stem", (0.18, 0.40, 0.12), roughness=0.56, double_sided=True),
        "petal_white": make_solid_mat("Mat_Env_Foliage_DaisyPetal", (0.94, 0.94, 0.92), roughness=0.48, double_sided=True),
        "daisy_center": make_solid_mat("Mat_Env_Foliage_DaisyCenter", (0.92, 0.74, 0.10), roughness=0.64),
        "coconut": make_solid_mat("Mat_Env_Wood_Coconut", (0.28, 0.17, 0.08), roughness=0.78),
        "fol_palm": make_foliage_cutout_mat("Mat_Env_Foliage_PalmFrond", "foliage_palm_frond"),
        "fol_bush_round": make_foliage_cutout_mat("Mat_Env_Foliage_BushRound", "foliage_bush_round"),
        "fol_hedge_dark": make_foliage_cutout_mat("Mat_Env_Foliage_HedgeDark", "foliage_hedge_dark"),
    }

    builders = [
        ("01_DaisyClump", build_daisy_clump),
        ("02_MushroomRedSingle", build_mushroom_red_single),
        ("03_MushroomRedCluster", build_mushroom_red_cluster),
        ("04_MushroomBrownCluster", build_mushroom_brown_cluster),
        ("05_LilyPads", build_lily_pads),
        ("06_Cattails", build_cattails),
        ("07_PalmTropical", build_palm_tropical),
        ("08_BushRound", build_bush_round),
        ("09_PlanterBush", build_planter_bush),
        ("10_PlanterHedge", build_planter_hedge),
    ]

    entries = []
    for cname, fn in builders:
        col = get_or_create_collection(cname)
        obj, tris = fn(col, mats)
        obj.location = Vector((0, 0, 0))
        bpy.context.view_layer.update()
        export_glb(obj)
        entries.append((obj, tris))

    for i, (obj, _t) in enumerate(entries):
        obj.location = Vector(((i % 5 - 2.0) * 4.5, (0.5 - (i // 5)) * 5.0, 0.0))
    bpy.context.view_layer.update()

    render_preview(entries)
    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print(f"Saved packed blend: {OUT_BLEND} ({os.path.getsize(OUT_BLEND) / (1024 * 1024):.2f} MB)")


if __name__ == "__main__":
    main()
