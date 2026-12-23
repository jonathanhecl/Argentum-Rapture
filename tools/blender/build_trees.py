"""Build 10 distinct botanical tree species in headless Blender 5.2 LTS.

Matches the 11 uploaded reference designs (Ref #6 is a close-up of Ref #7):
  1. tree_broadleaf_dense  — dense conical-rounded dark teal-green broadleaf/oak
  2. tree_autumn_gold      — tall slender golden-ochre autumn birch/poplar
  3. tree_sapling_green    — graceful Y-forked young green ash/elm sapling
  4. tree_willow_autumn    — overarching russet autumn weeping willow curtains
  5. tree_pine_snowy       — frosted silver-white snow-laden boreal pine
  6. tree_acacia_bipinnate — spreading lacy bipinnate pale sage-green acacia
  7. tree_oak_ivy          — gnarled wide umbrella oak with trunk-climbing ivy
  8. tree_maple_green      — compact upright-oval 5-lobed palmate green maple
  9. tree_willow_green     — airy long-garland olive-green weeping willow
 10. tree_poplar_green     — tall airy rectangular-oval diamond-leaf poplar

Outputs:
- assets/models/environment/tree_*.glb (exported individually at origin, Y-up)
- art/blender/trees_pack.blend (all 10 species arranged in a 2x5 gallery, textures packed)
- art/previews/trees_pack_preview.png (labeled 2x5 Cycles contact sheet)
"""

import math
import os
import random
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX_DIR = os.path.join(REPO_ROOT, "assets", "textures", "trees")
OUT_GLB_DIR = os.path.join(REPO_ROOT, "assets", "models", "environment")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "trees_pack.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "trees_pack_preview.png")
TMP_TILE = "/tmp/tree_preview_tile.png"

ALPHA_CUTOFF = 0.45


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name, parent=None):
    if name in bpy.data.collections:
        return bpy.data.collections[name]
    col = bpy.data.collections.new(name)
    target = parent if parent is not None else bpy.context.scene.collection
    target.children.link(col)
    return col


def load_image(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_bark_material(mat_name, tex_prefix, normal_strength=0.95):
    mat = bpy.data.materials.new(name=mat_name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = load_image(f"{tex_prefix}_albedo.png", "sRGB")
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_rgh = nt.nodes.new("ShaderNodeTexImage")
    tex_rgh.image = load_image(f"{tex_prefix}_roughness.png", "Non-Color")
    nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = load_image(f"{tex_prefix}_normal.png", "Non-Color")
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = normal_strength
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.25
    mat.use_backface_culling = True
    return mat


def make_foliage_material(mat_name, tex_prefix, normal_strength=0.65, cutoff=ALPHA_CUTOFF):
    """Create alpha-masked double-sided foliage material recognized as glTF alphaMode=MASK.

    Blender 5.2 glTF exporter detects MASK via:
      Alpha -> LESS_THAN(cutoff) -> SUBTRACT(1.0, x) -> Principled BSDF.Alpha
    """
    mat = bpy.data.materials.new(name=mat_name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = load_image(f"{tex_prefix}_albedo.png", "sRGB")
    tex_alb.extension = "CLIP"
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    # Exact MASK pattern for Blender 5.2 glTF exporter
    lt_node = nt.nodes.new("ShaderNodeMath")
    lt_node.operation = "LESS_THAN"
    lt_node.inputs[1].default_value = cutoff
    nt.links.new(tex_alb.outputs["Alpha"], lt_node.inputs[0])

    sub_node = nt.nodes.new("ShaderNodeMath")
    sub_node.operation = "SUBTRACT"
    sub_node.inputs[0].default_value = 1.0
    nt.links.new(lt_node.outputs["Value"], sub_node.inputs[1])
    nt.links.new(sub_node.outputs["Value"], bsdf.inputs["Alpha"])

    tex_rgh = nt.nodes.new("ShaderNodeTexImage")
    tex_rgh.image = load_image(f"{tex_prefix}_roughness.png", "Non-Color")
    nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = load_image(f"{tex_prefix}_normal.png", "Non-Color")
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = normal_strength
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.28
    if "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = 0.0
    mat.use_backface_culling = False
    mat.alpha_threshold = cutoff
    return mat


# ---------------------------------------------------------------------------
# Procedural BMesh Geometry Primitives
# ---------------------------------------------------------------------------

def _basis_from_dir(forward):
    f = forward.normalized()
    up_ref = Vector((0.0, 0.0, 1.0)) if abs(f.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    right = f.cross(up_ref).normalized()
    up = right.cross(f).normalized()
    return right, f, up


# Per-tree anchor registry for exact parent->child WindMap (UV2) continuity
_BRANCH_ANCHORS = []


def _reset_branch_anchors():
    _BRANCH_ANCHORS.clear()


def _nearest_anchor_flex(pos, max_dist=1.8, fallback=0.12):
    if not _BRANCH_ANCHORS:
        return fallback
    best_d2 = max_dist * max_dist
    best_f = fallback
    for ap, af in _BRANCH_ANCHORS:
        d2 = (pos - ap).length_squared
        if d2 < best_d2:
            best_d2 = d2
            best_f = af
    return best_f


def _get_wind_uv_layer(bm):
    layer = bm.loops.layers.uv.get("WindMap")
    if layer is None:
        layer = bm.loops.layers.uv.new("WindMap")
    return layer


def _subdivide_branch(points, radii, extra=1):
    """Smoothly subdivide branch points/radii so vertex wind/interaction bending arcs cleanly."""
    if extra <= 0 or len(points) < 2:
        return points, radii
    out_p = [points[0]]
    out_r = [radii[0]]
    for i in range(len(points) - 1):
        p0, p1 = points[i], points[i + 1]
        r0, r1 = radii[i], radii[i + 1]
        for s in range(1, extra + 1):
            t = s / float(extra + 1)
            out_p.append(p0.lerp(p1, t))
            out_r.append(r0 + (r1 - r0) * t)
        out_p.append(p1)
        out_r.append(r1)
    return out_p, out_r


def add_branch_tube(bm, uv_layer, points, radii, mat_idx=0, sides=7, uv_v_scale=1.25, flare_base=False):
    """Extrude a smooth tapered organic tube along `points` with matching `radii`, writing WindMap (UV2)."""
    wind_uv = _get_wind_uv_layer(bm)
    n_pts_raw = len(points)
    if n_pts_raw < 2:
        return
    # Ensure secondary/small branches have enough vertical segments to bend smoothly under wind/impacts
    if n_pts_raw <= 3:
        points, radii = _subdivide_branch(points, radii, extra=1)
    n_pts = len(points)

    is_trunk = (radii[0] >= 0.085 and points[0].z <= 0.15)
    is_primary = (not is_trunk) and (radii[0] >= 0.048)

    if is_trunk:
        base_flex = 0.0
        max_h = max(points[-1].z, 1.0)
        flut_vals = [0.0] * n_pts
        flex_vals = [((max(0.0, p.z) / max_h) ** 1.7) * 0.26 for p in points]
    elif is_primary:
        base_flex = _nearest_anchor_flex(points[0], max_dist=1.2, fallback=0.14)
        flut_vals = [0.02 + 0.14 * (i / max(1, n_pts - 1)) for i in range(n_pts)]
        flex_vals = [min(0.64, base_flex + 0.36 * ((i / max(1, n_pts - 1)) ** 1.15)) for i in range(n_pts)]
    else:
        base_flex = _nearest_anchor_flex(points[0], max_dist=1.2, fallback=0.28)
        flut_vals = [0.06 + 0.32 * (i / max(1, n_pts - 1)) for i in range(n_pts)]
        flex_vals = [min(0.86, base_flex + 0.42 * ((i / max(1, n_pts - 1)) ** 1.05)) for i in range(n_pts)]

    for p, flx in zip(points, flex_vals):
        _BRANCH_ANCHORS.append((p.copy(), flx))

    rings = []
    arc_len = 0.0
    prev_right = None
    for i in range(n_pts):
        p = points[i]
        r = radii[i]
        if i == 0:
            tangent = (points[1] - points[0]).normalized()
        elif i == n_pts - 1:
            tangent = (points[-1] - points[-2]).normalized()
        else:
            tangent = (points[i + 1] - points[i - 1]).normalized()
        if i > 0:
            arc_len += (p - points[i - 1]).length

        if prev_right is None:
            right, _, up = _basis_from_dir(tangent)
        else:
            right = (prev_right - tangent * prev_right.dot(tangent))
            if right.length < 1e-5:
                right, _, up = _basis_from_dir(tangent)
            else:
                right.normalize()
                up = right.cross(tangent).normalized()
        prev_right = right

        ring = []
        for s in range(sides):
            ang = 2.0 * math.pi * s / sides
            fl = 1.0
            if flare_base and i == 0:
                fl = 1.18 + 0.16 * math.cos(ang * 4.0)
            offset = (right * math.cos(ang) + up * math.sin(ang)) * (r * fl)
            ring.append(bm.verts.new(p + offset))
        rings.append((ring, arc_len, flut_vals[i], flex_vals[i]))

    for i in range(n_pts - 1):
        r0, v0, wf0, fx0 = rings[i]
        r1, v1, wf1, fx1 = rings[i + 1]
        v_uv0 = v0 * uv_v_scale
        v_uv1 = v1 * uv_v_scale
        for s in range(sides):
            sn = (s + 1) % sides
            u0 = s / sides
            u1 = (s + 1) / sides
            try:
                f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
                f.material_index = mat_idx
                f.smooth = True
                loops = f.loops
                loops[0][uv_layer].uv = (u0, v_uv0)
                loops[1][uv_layer].uv = (u1, v_uv0)
                loops[2][uv_layer].uv = (u1, v_uv1)
                loops[3][uv_layer].uv = (u0, v_uv1)
                loops[0][wind_uv].uv = (wf0, fx0)
                loops[1][wind_uv].uv = (wf0, fx0)
                loops[2][wind_uv].uv = (wf1, fx1)
                loops[3][wind_uv].uv = (wf1, fx1)
            except ValueError:
                pass

    if radii[-1] > 0.008:
        try:
            tip_f = bm.faces.new(rings[-1][0])
            tip_f.material_index = mat_idx
            tip_f.smooth = True
            for lp in tip_f.loops:
                lp[wind_uv].uv = (flut_vals[-1], flex_vals[-1])
        except ValueError:
            pass


def add_foliage_card(
    bm, uv_layer, origin, forward, up_hint, width, length,
    mat_idx=1, camber=0.14, droop=0.06, roll=0.0, seg_u=2, seg_v=2,
):
    """Add a gently arched 3D foliage spray card anchored at stem base (UV V=0) -> tip (UV V=1)."""
    wind_uv = _get_wind_uv_layer(bm)
    base_flex = _nearest_anchor_flex(origin, max_dist=1.8, fallback=0.45)

    f = forward.normalized()
    u_ref = up_hint.normalized()
    if abs(f.dot(u_ref)) > 0.96:
        u_ref = Vector((1.0, 0.0, 0.0)) if abs(f.x) < 0.8 else Vector((0.0, 1.0, 0.0))
    right = f.cross(u_ref).normalized()
    up = right.cross(f).normalized()
    if abs(roll) > 1e-4:
        rot_m = Matrix.Rotation(roll, 3, f)
        right = rot_m @ right
        up = rot_m @ up

    grid = []
    for iv in range(seg_v + 1):
        v = iv / seg_v
        row = []
        for iu in range(seg_u + 1):
            u = iu / seg_u
            su = (u - 0.5) * 2.0
            z_arch = camber * (1.0 - su * su) * math.sin(v * math.pi) * width * 0.55
            z_droop = -droop * (v * v) * length
            pos = origin + right * (su * width * 0.5) + f * (v * length) + up * (z_arch + z_droop)
            # Stem base locked tightly to branch; tips & outer edges flutter naturally
            wf = min(1.0, 0.08 + 0.84 * (v ** 0.95) + 0.12 * abs(su) * v)
            fx = min(1.0, base_flex + 0.16 * v)
            row.append((bm.verts.new(pos), u, v, wf, fx))
        grid.append(row)

    for iv in range(seg_v):
        for iu in range(seg_u):
            v00, u00, tv00, wf00, fx00 = grid[iv][iu]
            v10, u10, tv10, wf10, fx10 = grid[iv][iu + 1]
            v11, u11, tv11, wf11, fx11 = grid[iv + 1][iu + 1]
            v01, u01, tv01, wf01, fx01 = grid[iv + 1][iu]
            face = bm.faces.new((v00, v10, v11, v01))
            face.material_index = mat_idx
            face.smooth = True
            face.loops[0][uv_layer].uv = (u00, tv00)
            face.loops[1][uv_layer].uv = (u10, tv10)
            face.loops[2][uv_layer].uv = (u11, tv11)
            face.loops[3][uv_layer].uv = (u01, tv01)
            face.loops[0][wind_uv].uv = (wf00, fx00)
            face.loops[1][wind_uv].uv = (wf10, fx10)
            face.loops[2][wind_uv].uv = (wf11, fx11)
            face.loops[3][wind_uv].uv = (wf01, fx01)


def add_crossed_spray_cluster(
    bm, uv_layer, origin, forward, width, length, mat_idx=1,
    rng=None, camber=0.18, droop=0.10, second_angle=1.12, add_third=False,
):
    """Add 2 (or 3) intersecting angled curved cards anchored at `origin` for rich 3D volume."""
    up_hint = Vector((0.0, 0.0, 1.0))
    r0 = rng.uniform(-0.35, 0.35) if rng else 0.0
    add_foliage_card(bm, uv_layer, origin, forward, up_hint, width, length, mat_idx, camber, droop, roll=r0)
    add_foliage_card(
        bm, uv_layer, origin, forward, up_hint,
        width * 0.92, length * 0.95, mat_idx, camber, droop, roll=r0 + second_angle,
    )
    if add_third:
        add_foliage_card(
            bm, uv_layer, origin, forward, up_hint,
            width * 0.85, length * 0.90, mat_idx, camber, droop, roll=r0 - second_angle * 0.72,
        )


def add_hanging_curtain_card(
    bm, uv_layer, anchor, outward_dir, width, drop_len, mat_idx=1,
    arch_out=0.28, sway_x=0.06, roll=0.0, seg_u=2, seg_v=5,
):
    """Vertical drooping curtain ribbon anchored at TOP (UV V=1.0), hanging down to V=0.0."""
    wind_uv = _get_wind_uv_layer(bm)
    base_flex = _nearest_anchor_flex(anchor, max_dist=1.6, fallback=0.45)

    out = Vector((outward_dir.x, outward_dir.y, 0.0))
    if out.length < 1e-4:
        out = Vector((1.0, 0.0, 0.0))
    out.normalize()
    tangent = Vector((-out.y, out.x, 0.0))
    if abs(roll) > 1e-4:
        rm = Matrix.Rotation(roll, 3, Vector((0.0, 0.0, 1.0)))
        out = rm @ out
        tangent = rm @ tangent

    grid = []
    for iv in range(seg_v + 1):
        t = iv / seg_v
        uv_v = 1.0 - t
        radial_shift = arch_out * (1.0 - (1.0 - t) ** 2.2)
        z_shift = -drop_len * t
        sway = math.sin(t * math.pi * 1.35) * sway_x
        row = []
        for iu in range(seg_u + 1):
            u = iu / seg_u
            su = (u - 0.5) * 2.0
            cup = 0.08 * width * (1.0 - su * su)
            pos = anchor + out * (radial_shift + cup) + tangent * (su * width * 0.5 + sway) + Vector((0.0, 0.0, z_shift))
            wf = min(1.0, 0.04 + 0.96 * (t ** 1.05))
            fx = min(1.0, base_flex + (1.0 - base_flex) * (t ** 0.92))
            row.append((bm.verts.new(pos), u, uv_v, wf, fx))
        grid.append(row)

    for iv in range(seg_v):
        for iu in range(seg_u):
            v00, u00, tv00, wf00, fx00 = grid[iv][iu]
            v10, u10, tv10, wf10, fx10 = grid[iv][iu + 1]
            v11, u11, tv11, wf11, fx11 = grid[iv + 1][iu + 1]
            v01, u01, tv01, wf01, fx01 = grid[iv + 1][iu]
            face = bm.faces.new((v00, v01, v11, v10))
            face.material_index = mat_idx
            face.smooth = True
            face.loops[0][uv_layer].uv = (u00, tv00)
            face.loops[1][uv_layer].uv = (u01, tv01)
            face.loops[2][uv_layer].uv = (u11, tv11)
            face.loops[3][uv_layer].uv = (u10, tv10)
            face.loops[0][wind_uv].uv = (wf00, fx00)
            face.loops[1][wind_uv].uv = (wf01, fx01)
            face.loops[2][wind_uv].uv = (wf11, fx11)
            face.loops[3][wind_uv].uv = (wf10, fx10)


def add_trunk_ivy_wrap(bm, uv_layer, trunk_pts, trunk_radii, mat_idx=2, z_min=0.05, z_max=2.55, strips=3):
    """Wrap curved leafy ivy strips spiraling tightly around the lower trunk."""
    wind_uv = _get_wind_uv_layer(bm)
    max_h = max(trunk_pts[-1].z, 1.0)
    for s_idx in range(strips):
        base_ang = s_idx * (2.0 * math.pi / strips) + 0.35
        rows = []
        steps = 8
        for k in range(steps + 1):
            t = k / steps
            z = z_min + (z_max - z_min) * t
            cx, cy, rr = trunk_pts[0].x, trunk_pts[0].y, trunk_radii[0]
            for i in range(len(trunk_pts) - 1):
                if trunk_pts[i].z <= z <= trunk_pts[i + 1].z:
                    lt = (z - trunk_pts[i].z) / max(1e-4, trunk_pts[i + 1].z - trunk_pts[i].z)
                    c = trunk_pts[i].lerp(trunk_pts[i + 1], lt)
                    cx, cy = c.x, c.y
                    rr = trunk_radii[i] * (1.0 - lt) + trunk_radii[i + 1] * lt
                    break
            ang = base_ang + t * 2.15
            rad = rr + 0.055 + 0.025 * math.sin(t * 7.0 + s_idx)
            center = Vector((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad, z))
            tang = Vector((-math.sin(ang), math.cos(ang), 0.0))
            width = 0.38 * (1.0 - 0.18 * t)
            t_flex = ((max(0.0, z) / max_h) ** 1.7) * 0.26
            row = []
            for iu in range(3):
                u = iu / 2.0
                su = (u - 0.5) * 2.0
                bulge = Vector((math.cos(ang), math.sin(ang), 0.0)) * (0.045 * (1.0 - su * su))
                pos = center + tang * (su * width * 0.5) + bulge
                wf = 0.04 + 0.22 * abs(su)
                row.append((bm.verts.new(pos), u, t, wf, t_flex))
            rows.append(row)

        for k in range(steps):
            for iu in range(2):
                v00, u00, tv00, wf00, fx00 = rows[k][iu]
                v10, u10, tv10, wf10, fx10 = rows[k][iu + 1]
                v11, u11, tv11, wf11, fx11 = rows[k + 1][iu + 1]
                v01, u01, tv01, wf01, fx01 = rows[k + 1][iu]
                f = bm.faces.new((v00, v10, v11, v01))
                f.material_index = mat_idx
                f.smooth = True
                f.loops[0][uv_layer].uv = (u00, tv00)
                f.loops[1][uv_layer].uv = (u10, tv10)
                f.loops[2][uv_layer].uv = (u11, tv11)
                f.loops[3][uv_layer].uv = (u01, tv01)
                f.loops[0][wind_uv].uv = (wf00, fx00)
                f.loops[1][wind_uv].uv = (wf10, fx10)
                f.loops[2][wind_uv].uv = (wf11, fx11)
                f.loops[3][wind_uv].uv = (wf01, fx01)


def sample_curve(p0, p1, p2, p3, n):
    pts = []
    for i in range(n):
        t = i / max(1, n - 1)
        mt = 1.0 - t
        pts.append(p0 * (mt**3) + p1 * (3 * mt * mt * t) + p2 * (3 * mt * t * t) + p3 * (t**3))
    return pts


def _bake_botanical_ao(bm):
    """Bake radial+upward crown AO into COLOR_0 (RGB=(ao,ao,ao), A=1.0 strictly!).

    Keeping A=1.0 preserves alphaMode=MASK cleanly in raw glTF viewers while giving
    both realistic self-shadowing and sky/snow exposure masks for Godot shaders.
    """
    col_layer = bm.loops.layers.color.get("Color")
    if col_layer is None:
        col_layer = bm.loops.layers.color.new("Color")

    fol_verts = set()
    for f in bm.faces:
        if f.material_index > 0:
            for v in f.verts:
                fol_verts.add(v)
    if not fol_verts:
        for f in bm.faces:
            for lp in f.loops:
                lp[col_layer] = (1.0, 1.0, 1.0, 1.0)
        return

    xs = [v.co.x for v in fol_verts]
    ys = [v.co.y for v in fol_verts]
    zs = [v.co.z for v in fol_verts]
    z_min_f, z_max_f = min(zs), max(zs)
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    cz = z_min_f + (z_max_f - z_min_f) * 0.48
    rx = max(0.8, (max(xs) - min(xs)) * 0.5)
    ry = max(0.8, (max(ys) - min(ys)) * 0.5)
    rz = max(0.8, (z_max_f - z_min_f) * 0.52)

    for f in bm.faces:
        is_fol = (f.material_index > 0)
        for lp in f.loops:
            p = lp.vert.co
            dx = (p.x - cx) / rx
            dy = (p.y - cy) / ry
            dz = (p.z - cz) / rz
            dn = math.sqrt(dx * dx + dy * dy + dz * dz)
            hz = max(0.0, min(1.0, (p.z - z_min_f) / max(0.5, z_max_f - z_min_f)))
            if is_fol:
                ao = 0.48 + 0.34 * min(1.1, dn) + 0.22 * hz
                ao = max(0.46, min(1.0, ao))
            else:
                # Bark: slightly shadowed under canopy interior, exposed at base & outer limbs
                in_canopy = max(0.0, min(1.0, (p.z - (z_min_f - 0.3)) / 0.9))
                outer = min(1.0, math.hypot(dx, dy))
                ao = 0.78 * (1.0 - in_canopy) + (0.52 + 0.32 * outer + 0.16 * hz) * in_canopy
                ao = max(0.48, min(0.95, ao))
            lp[col_layer] = (ao, ao, ao, 1.0)


def finalize_tree_object(name, bm, materials, collection):
    _bake_botanical_ao(bm)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    # Guarantee UVMap is active (TEXCOORD_0), WindMap is second (TEXCOORD_1), Color is active COLOR_0
    if len(mesh.uv_layers) >= 1:
        mesh.uv_layers[0].active = True
        mesh.uv_layers[0].active_render = True
    if mesh.color_attributes:
        col_attr = mesh.color_attributes.get("Color") or mesh.color_attributes[0]
        mesh.color_attributes.active_color = col_attr
        mesh.color_attributes.render_color_index = list(mesh.color_attributes).index(col_attr)

    for m in materials:
        mesh.materials.append(m)
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    tris = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    _reset_branch_anchors()
    return obj, tris


# ---------------------------------------------------------------------------
# 10 Species Builders
# ---------------------------------------------------------------------------

def build_broadleaf_dense(col, mats):
    """#1 Dense conical-rounded dark teal-green broadleaf/chestnut tree (5.8m tall, 4.8m wide)."""
    rng = random.Random(101)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.04, -0.02, 1.8)),
        Vector((-0.03, 0.03, 3.6)), Vector((0.0, 0.0, 5.25)), 9,
    )
    trunk_r = [0.16 * (1.0 - 0.80 * (i / 8.0)) for i in range(9)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # 7 ascending tiered whorls for full conical-rounded crown starting low (~0.95m)
    tiers = [
        (0.95, 7, 1.88, 0.34, 1.24),
        (1.65, 8, 2.08, 0.42, 1.28),
        (2.35, 8, 1.92, 0.50, 1.20),
        (3.05, 7, 1.64, 0.58, 1.12),
        (3.75, 6, 1.26, 0.68, 1.02),
        (4.40, 5, 0.88, 0.80, 0.92),
        (4.95, 4, 0.52, 0.95, 0.82),
    ]
    for z_base, n_b, b_len, elev, card_sz in tiers:
        t_idx = min(len(trunk_pts) - 1, max(1, int(z_base / 5.25 * 8)))
        origin = Vector((trunk_pts[t_idx].x, trunk_pts[t_idx].y, z_base))
        ang_off = rng.uniform(0, 6.28)
        for k in range(n_b):
            az = ang_off + k * (2.0 * math.pi / n_b) + rng.uniform(-0.22, 0.22)
            l_var = b_len * rng.uniform(0.84, 1.14)
            dir_v = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev)))
            mid = origin + dir_v * (l_var * 0.55) + Vector((0, 0, rng.uniform(-0.08, 0.14)))
            tip = origin + dir_v * l_var + Vector((0, 0, rng.uniform(-0.10, 0.16)))
            bpts = [origin, mid, tip]
            br = [0.055 * (1.0 - z_base / 7.5), 0.032 * (1.0 - z_base / 8.0), 0.015]
            add_branch_tube(bm, uv, bpts, br, mat_idx=0, sides=5)

            # Interior + tip lush foliage clusters
            add_crossed_spray_cluster(
                bm, uv, mid + Vector((0, 0, -0.05)), dir_v,
                card_sz * 0.95, card_sz * 1.02, mat_idx=1, rng=rng, camber=0.18, droop=0.06,
            )
            add_crossed_spray_cluster(
                bm, uv, tip - dir_v * 0.22, dir_v + Vector((0, 0, rng.uniform(-0.12, 0.18))),
                card_sz * 1.08, card_sz * 1.15, mat_idx=1, rng=rng, camber=0.20, droop=0.08,
            )

    # Crown apex tuft
    add_crossed_spray_cluster(
        bm, uv, Vector((0.0, 0.0, 5.05)), Vector((0.05, 0.0, 1.0)),
        0.95, 1.05, mat_idx=1, rng=rng, add_third=True,
    )
    return finalize_tree_object("tree_broadleaf_dense", bm, [mats["bark_dark_red"], mats["fol_broadleaf"]], col)


def build_autumn_gold(col, mats):
    """#2 Tall slender golden-ochre autumn birch/poplar (7.2m tall, 3.8m wide)."""
    rng = random.Random(102)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((-0.05, 0.02, 2.2)),
        Vector((-0.12, -0.04, 4.8)), Vector((-0.06, 0.02, 6.75)), 10,
    )
    trunk_r = [0.165 * (1.0 - 0.80 * (i / 9.0)) for i in range(10)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # Tall irregular columnar airy crown starting around 2.05m
    tiers = [
        (2.10, 5, 1.35, 0.36, 1.12),
        (2.85, 6, 1.55, 0.42, 1.24),
        (3.55, 6, 1.62, 0.48, 1.28),
        (4.25, 6, 1.52, 0.52, 1.22),
        (4.95, 6, 1.40, 0.58, 1.18),
        (5.65, 5, 1.18, 0.66, 1.12),
        (6.25, 5, 0.88, 0.78, 1.02),
    ]
    for z_base, n_b, b_len, elev, card_sz in tiers:
        t = z_base / 6.75
        idx = min(len(trunk_pts) - 1, int(t * 9))
        origin = trunk_pts[idx].lerp(trunk_pts[min(idx + 1, 9)], 0.5)
        origin.z = z_base
        ang_off = rng.uniform(0, 6.28)
        for k in range(n_b):
            az = ang_off + k * (2.0 * math.pi / n_b) + rng.uniform(-0.34, 0.34)
            l_var = b_len * rng.uniform(0.75, 1.22)
            ev = elev + rng.uniform(-0.14, 0.16)
            dv = Vector((math.cos(az) * math.cos(ev), math.sin(az) * math.cos(ev), math.sin(ev)))
            mid = origin + dv * (l_var * 0.52)
            tip = origin + dv * l_var + Vector((0, 0, rng.uniform(-0.12, 0.18)))
            add_branch_tube(bm, uv, [origin, mid, tip], [0.048, 0.026, 0.012], mat_idx=0, sides=5)

            add_crossed_spray_cluster(
                bm, uv, mid, dv + Vector((0, 0, 0.15)),
                card_sz * 0.90, card_sz * 0.96, mat_idx=1, rng=rng, camber=0.16, droop=0.10,
            )
            add_crossed_spray_cluster(
                bm, uv, tip - dv * 0.25, dv + Vector((0, 0, rng.uniform(-0.15, 0.22))),
                card_sz * 1.05, card_sz * 1.12, mat_idx=1, rng=rng, camber=0.18, droop=0.14,
            )

    add_crossed_spray_cluster(
        bm, uv, Vector((-0.06, 0.02, 6.35)), Vector((-0.05, 0.05, 1.0)),
        1.15, 1.18, mat_idx=1, rng=rng, add_third=True,
    )
    return finalize_tree_object("tree_autumn_gold", bm, [mats["bark_warm_brown"], mats["fol_autumn_gold"]], col)


def build_sapling_green(col, mats):
    """#3 Graceful Y-forked young green ash/elm sapling (5.2m tall, 3.4m wide)."""
    rng = random.Random(103)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    # Main slender trunk with subtle bend
    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.03, 0.0, 1.1)),
        Vector((0.08, -0.03, 2.7)), Vector((0.18, 0.02, 4.75)), 9,
    )
    trunk_r = [0.095 * (1.0 - 0.84 * (i / 8.0)) for i in range(9)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=7, flare_base=True)

    # Signature mid-low Y-fork secondary leader starting ~1.35m
    fork_origin = Vector((0.05, 0.0, 1.38))
    fork_pts = sample_curve(
        fork_origin, Vector((-0.25, 0.12, 2.1)),
        Vector((-0.55, 0.18, 3.0)), Vector((-0.92, 0.25, 3.85)), 6,
    )
    add_branch_tube(bm, uv, fork_pts, [0.048, 0.038, 0.028, 0.020, 0.014, 0.008], mat_idx=0, sides=5)

    # Ascending graceful flat-tiered side branches along main leader and fork
    branch_specs = [
        (Vector((0.04, 0.0, 1.55)), -2.6, 1.55, 0.24, 1.38),
        (Vector((0.05, 0.0, 1.72)), 0.3, 1.48, 0.28, 1.36),
        (Vector((0.05, 0.0, 1.92)), 1.6, 1.42, 0.32, 1.32),
        (Vector((0.06, -0.01, 2.15)), -1.1, 1.52, 0.36, 1.42),
        (Vector((0.07, -0.02, 2.42)), 2.2, 1.52, 0.42, 1.42),
        (Vector((0.09, -0.02, 2.80)), -0.3, 1.45, 0.46, 1.36),
        (Vector((0.10, -0.01, 3.05)), -2.2, 1.32, 0.50, 1.30),
        (Vector((0.11, -0.01, 3.30)), 1.4, 1.25, 0.52, 1.24),
        (Vector((0.13, 0.0, 3.68)), 0.1, 1.08, 0.58, 1.18),
        (Vector((0.15, 0.01, 4.05)), -1.9, 0.88, 0.66, 1.10),
        (Vector((0.16, 0.01, 4.35)), 0.9, 0.68, 0.72, 1.02),
        (Vector((-0.38, 0.14, 2.48)), -2.9, 1.12, 0.32, 1.28),
        (Vector((-0.62, 0.20, 3.08)), 2.4, 1.05, 0.42, 1.22),
        (Vector((-0.82, 0.23, 3.55)), -2.2, 0.82, 0.52, 1.10),
        (Vector((0.08, 0.0, 2.65)), 0.85, 1.18, 0.38, 1.20),
        (Vector((0.12, 0.0, 3.50)), -1.45, 0.96, 0.56, 1.12),
        (Vector((-0.52, 0.16, 2.82)), -1.9, 0.85, 0.34, 1.08),
    ]
    for origin, az, blen, elev, csz in branch_specs:
        dv = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev)))
        mid = origin + dv * (blen * 0.52)
        tip = origin + dv * blen + Vector((0, 0, -0.06))
        add_branch_tube(bm, uv, [origin, mid, tip], [0.026, 0.015, 0.008], mat_idx=0, sides=5)
        add_crossed_spray_cluster(
            bm, uv, mid - dv * 0.15, dv + Vector((0, 0, -0.14)),
            csz * 0.98, csz * 1.04, mat_idx=1, rng=rng, camber=0.16, droop=0.08, second_angle=0.88,
        )
        add_crossed_spray_cluster(
            bm, uv, tip - dv * 0.36, dv + Vector((0, 0, -0.10)),
            csz * 1.08, csz * 1.14, mat_idx=1, rng=rng, camber=0.18, droop=0.10, second_angle=0.92,
        )

    # Graceful tapering spire tip
    add_crossed_spray_cluster(
        bm, uv, Vector((0.17, 0.02, 4.35)), Vector((0.08, 0.0, 1.0)),
        0.96, 1.22, mat_idx=1, rng=rng, camber=0.16, droop=0.04, add_third=True,
    )
    return finalize_tree_object("tree_sapling_green", bm, [mats["bark_warm_brown"], mats["fol_sapling"]], col)


def build_willow_autumn(col, mats):
    """#4 Thick russet autumn weeping willow with dense orange hanging curtains (6.2m tall, 5.2m wide)."""
    rng = random.Random(104)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((-0.05, 0.03, 1.2)),
        Vector((-0.02, -0.02, 2.35)), Vector((0.0, 0.0, 3.25)), 8,
    )
    trunk_r = [0.27 * (1.0 - 0.56 * (i / 7.0)) for i in range(8)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=9, flare_base=True)

    # One characteristic lower crooked stub branch
    low_pts = sample_curve(
        Vector((-0.10, -0.06, 1.95)), Vector((-0.42, -0.22, 2.15)),
        Vector((-0.65, -0.32, 1.75)), Vector((-0.72, -0.36, 1.10)), 5,
    )
    add_branch_tube(bm, uv, low_pts, [0.075, 0.056, 0.038, 0.024, 0.012], mat_idx=0, sides=5)

    # 10 overarching primary limbs creating a smooth rounded dome (no flat top-hat!)
    n_limbs = 10
    for k in range(n_limbs):
        az = k * (2.0 * math.pi / n_limbs) + rng.uniform(-0.14, 0.14)
        out = Vector((math.cos(az), math.sin(az), 0.0))
        z_start = rng.uniform(2.55, 3.15)
        start = Vector((0.0, 0.0, z_start)) + out * 0.08
        dome_peak = 2.05 + rng.uniform(-0.22, 0.25)
        p1 = start + out * 0.65 + Vector((0, 0, dome_peak * 0.85))
        p2 = start + out * 1.55 + Vector((0, 0, dome_peak))
        p3 = start + out * 2.28 + Vector((0, 0, 0.65 + rng.uniform(-0.25, 0.20)))
        lpts = sample_curve(start, p1, p2, p3, 7)
        lr = [0.11 * (1.0 - 0.84 * (i / 6.0)) for i in range(7)]
        add_branch_tube(bm, uv, lpts, lr, mat_idx=0, sides=6)

        # Follow the curved arch of the limb so top silhouette curves smoothly from apex to skirt
        for anchor_idx, w, drop_target, arch_o in (
            (1, 1.15, rng.uniform(3.2, 4.0), 0.30),
            (2, 1.28, rng.uniform(3.6, 4.5), 0.36),
            (3, 1.32, rng.uniform(3.8, 4.7), 0.36),
            (4, 1.34, rng.uniform(3.9, 4.8), 0.32),
            (5, 1.18, rng.uniform(3.4, 4.2), 0.24),
            (6, 0.96, rng.uniform(2.6, 3.4), 0.16),
        ):
            anc = lpts[anchor_idx]
            max_drop = max(1.2, anc.z - rng.uniform(0.18, 0.68))
            dlen = min(drop_target, max_drop)
            add_hanging_curtain_card(
                bm, uv, anc + Vector((0, 0, 0.30)), out, w, dlen, mat_idx=1,
                arch_out=arch_o, sway_x=rng.uniform(-0.08, 0.08), roll=rng.uniform(-0.22, 0.22),
            )
            add_hanging_curtain_card(
                bm, uv, anc + Vector((0, 0, 0.20)), out, w * 0.84, dlen * 0.92, mat_idx=1,
                arch_out=arch_o * 0.78, sway_x=rng.uniform(-0.08, 0.08), roll=0.95 + rng.uniform(-0.2, 0.2),
            )

    # Smooth rounded dome cap layered at varied heights (no abrupt cylinder ring)
    for k in range(8):
        az = k * (math.pi / 4.0) + rng.uniform(-0.2, 0.2)
        out = Vector((math.cos(az), math.sin(az), 0.0))
        rad = rng.uniform(0.18, 0.85)
        z_top = 5.42 - rad * 0.55 + rng.uniform(-0.18, 0.18)
        anc = out * rad + Vector((0, 0, z_top))
        add_hanging_curtain_card(
            bm, uv, anc, out, 1.25, rng.uniform(2.6, 3.4), mat_idx=1,
            arch_out=0.45, sway_x=rng.uniform(-0.06, 0.06), roll=rng.uniform(-0.3, 0.3),
        )

    return finalize_tree_object("tree_willow_autumn", bm, [mats["bark_russet"], mats["fol_willow_autumn"]], col)


def build_pine_snowy(col, mats):
    """#5 Frosted silver-white snow-laden boreal pine (6.5m tall, 4.2m wide)."""
    rng = random.Random(105)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.02, -0.02, 2.0)),
        Vector((-0.02, 0.02, 4.3)), Vector((0.0, 0.0, 6.20)), 10,
    )
    trunk_r = [0.155 * (1.0 - 0.88 * (i / 9.0)) for i in range(10)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # 9 tiered whorls of horizontal / slightly drooping snow-laden boughs
    tiers = [
        (1.05, 6, 1.55, -0.08, 1.18),
        (1.65, 7, 1.88, -0.06, 1.28),
        (2.30, 7, 1.98, -0.02, 1.32),
        (2.95, 7, 1.86, 0.02, 1.28),
        (3.60, 6, 1.62, 0.08, 1.22),
        (4.25, 6, 1.36, 0.14, 1.15),
        (4.85, 5, 1.06, 0.22, 1.02),
        (5.40, 5, 0.76, 0.32, 0.90),
        (5.85, 4, 0.48, 0.48, 0.76),
    ]
    for z_base, n_b, blen, elev, csz in tiers:
        ang_off = rng.uniform(0, 6.28)
        for k in range(n_b):
            az = ang_off + k * (2.0 * math.pi / n_b) + rng.uniform(-0.22, 0.22)
            l_var = blen * rng.uniform(0.84, 1.16)
            out = Vector((math.cos(az), math.sin(az), 0.0))
            start = Vector((0.0, 0.0, z_base))
            mid = start + out * (l_var * 0.54) + Vector((0, 0, l_var * elev * 0.45 - 0.10))
            tip = start + out * l_var + Vector((0, 0, l_var * elev - 0.14))
            add_branch_tube(bm, uv, [start, mid, tip], [0.052 * (1.0 - z_base / 8.5), 0.028, 0.012], mat_idx=0, sides=5)

            f_dir = (tip - start).normalized()
            # Layered flat-ish snowy bough spray + angled cross-card for vertical thickness
            add_foliage_card(
                bm, uv, start + out * 0.18, f_dir, Vector((0, 0, 1)),
                csz * 1.12, l_var * 0.96, mat_idx=1, camber=0.14, droop=0.14,
                roll=rng.uniform(-0.18, 0.18),
            )
            add_foliage_card(
                bm, uv, mid - out * 0.15, f_dir + Vector((0, 0, 0.16)), Vector((0, 0, 1)),
                csz * 0.92, csz * 0.96, mat_idx=1, camber=0.16, droop=0.10,
                roll=0.58 + rng.uniform(-0.2, 0.2),
            )
            add_foliage_card(
                bm, uv, mid - out * 0.15, f_dir + Vector((0, 0, -0.06)), Vector((0, 0, 1)),
                csz * 0.84, csz * 0.92, mat_idx=1, camber=0.16, droop=0.10,
                roll=-0.58 + rng.uniform(-0.2, 0.2),
            )

    add_crossed_spray_cluster(
        bm, uv, Vector((0.0, 0.0, 5.92)), Vector((0.0, 0.0, 1.0)),
        0.72, 0.88, mat_idx=1, rng=rng, camber=0.16, droop=0.06, add_third=True,
    )
    return finalize_tree_object("tree_pine_snowy", bm, [mats["bark_winter_grey"], mats["fol_pine_snowy"]], col)


def build_acacia_bipinnate(col, mats):
    """#6 & #7 Slender curved olive trunk with wide lacy bipinnate pale sage-green fronds (5.6m tall, 5.4m wide)."""
    rng = random.Random(106)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    # Signature gentle S-curve slender trunk
    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((-0.08, 0.04, 1.1)),
        Vector((0.16, -0.02, 2.2)), Vector((0.08, 0.02, 3.6)), 8,
    )
    trunk_r = [0.115 * (1.0 - 0.62 * (i / 7.0)) for i in range(8)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=7, flare_base=True)

    # Graceful arching umbrella limbs mimicking Ref #7 with airy lacy bipinnate crown
    limbs = [
        (trunk_pts[3], Vector((-1.95, 0.35, 2.85)), Vector((-2.75, 0.45, 2.95)), 0.045, 4),
        (trunk_pts[3], Vector((1.70, -0.35, 2.95)), Vector((2.75, -0.45, 3.15)), 0.045, 4),
        (trunk_pts[4], Vector((-1.25, -1.45, 3.45)), Vector((-2.05, -1.95, 3.65)), 0.040, 4),
        (trunk_pts[4], Vector((1.15, 1.35, 3.55)), Vector((1.95, 1.85, 3.75)), 0.040, 4),
        (trunk_pts[5], Vector((-1.35, 0.95, 4.30)), Vector((-1.95, 1.25, 4.55)), 0.036, 3),
        (trunk_pts[5], Vector((1.35, -0.75, 4.20)), Vector((1.95, -0.95, 4.45)), 0.036, 3),
        (trunk_pts[6], Vector((0.35, -0.25, 4.85)), Vector((-0.65, 0.20, 5.25)), 0.032, 3),
        (trunk_pts[7], Vector((-0.55, -0.45, 5.05)), Vector((0.65, 0.45, 5.20)), 0.028, 3),
    ]
    for origin, p_mid, p_tip, r0, n_sub in limbs:
        lpts = sample_curve(origin, origin.lerp(p_mid, 0.65) + Vector((0, 0, 0.18)), p_mid, p_tip, 6)
        lr = [r0 * (1.0 - 0.78 * (i / 5.0)) for i in range(6)]
        add_branch_tube(bm, uv, lpts, lr, mat_idx=0, sides=5)

        # Wide overlapping feathery bipinnate frond fans along limbs
        for idx in (1, 3, 5):
            anc = lpts[idx]
            dv = (lpts[min(idx + 1, 5)] - lpts[max(idx - 1, 0)]).normalized()
            add_crossed_spray_cluster(
                bm, uv, anc - dv * 0.25, dv + Vector((0, 0, 0.08)),
                1.85, 1.78, mat_idx=1, rng=rng, camber=0.14, droop=0.18, second_angle=0.82, add_third=True,
            )

        # Delicate spreading side twigs
        for s in range(n_sub):
            anc = lpts[1 + min(s, 4)]
            base_dv = (p_tip - origin).normalized()
            rot = Matrix.Rotation(rng.uniform(-1.15, 1.15), 3, Vector((0, 0, 1)))
            sdv = (rot @ base_dv + Vector((0, 0, rng.uniform(-0.08, 0.30)))).normalized()
            stip = anc + sdv * rng.uniform(0.75, 1.25)
            add_branch_tube(bm, uv, [anc, anc.lerp(stip, 0.5), stip], [0.018, 0.012, 0.007], mat_idx=0, sides=4)
            add_crossed_spray_cluster(
                bm, uv, anc + sdv * 0.08, sdv,
                1.65, 1.62, mat_idx=1, rng=rng, camber=0.14, droop=0.16, second_angle=0.95,
            )

    return finalize_tree_object("tree_acacia_bipinnate", bm, [mats["bark_olive_willow"], mats["fol_acacia"]], col)


def build_oak_ivy(col, mats):
    """#8 Classic broad rounded oak with visible curving tan boughs + climbing trunk ivy (6.5m tall, 6.2m wide)."""
    rng = random.Random(107)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.06, -0.04, 0.75)),
        Vector((-0.05, 0.04, 1.55)), Vector((0.02, 0.01, 2.35)), 8,
    )
    trunk_r = [0.22 * (1.0 - 0.34 * (i / 7.0)) for i in range(8)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # Signature climbing green ivy wrapped lushly around lower trunk (clearly visible!)
    add_trunk_ivy_wrap(bm, uv, trunk_pts, trunk_r, mat_idx=2, z_min=0.04, z_max=2.15, strips=4)

    # Broad rounded crown built from two tiers of curving gnarled boughs + tall upper dome
    # Lower wide spreading ring + upper ascending ring = majestic spherical oak silhouette
    bough_configs = []
    for k in range(6):
        bough_configs.append((k * (2.0 * math.pi / 6.0) + rng.uniform(-0.18, 0.18), 1.95, 2.05, 0.08, 4))
    for k in range(5):
        bough_configs.append((k * (2.0 * math.pi / 5.0) + 0.32 + rng.uniform(-0.18, 0.18), 1.35, 3.05, 0.10, 6))

    for az, reach, lift, r_base, start_idx in bough_configs:
        out = Vector((math.cos(az), math.sin(az), 0.0))
        side = Vector((-out.y, out.x, 0.0))
        start = trunk_pts[min(start_idx, len(trunk_pts) - 1)]
        p1 = start + out * (reach * 0.42) + side * rng.uniform(-0.28, 0.28) + Vector((0, 0, lift * 0.38))
        p2 = start + out * (reach * 0.85) + side * rng.uniform(-0.35, 0.35) + Vector((0, 0, lift * 0.78))
        p3 = start + out * reach + side * rng.uniform(-0.32, 0.32) + Vector((0, 0, lift))
        bpts = sample_curve(start, p1, p2, p3, 6)
        br = [r_base * (1.0 - 0.80 * (i / 5.0)) for i in range(6)]
        add_branch_tube(bm, uv, bpts, br, mat_idx=0, sides=6)

        for idx, csz, p_bias in ((3, 1.38, 0.32), (4, 1.52, 0.18), (5, 1.56, 0.12)):
            anc = bpts[idx]
            dv = (bpts[min(idx + 1, 5)] - bpts[max(idx - 1, 0)]).normalized()
            add_crossed_spray_cluster(
                bm, uv, anc - dv * 0.20, dv + Vector((0, 0, p_bias)),
                csz, csz * 1.05, mat_idx=1, rng=rng, camber=0.22, droop=0.06,
            )

    # Full lush central upper oak dome (fills Z = 4.2m -> 6.4m smoothly like Ref #8)
    for ring_z, ring_r, n_c, csz, up_z in (
        (3.45, 1.55, 6, 1.52, 0.45),
        (4.45, 1.15, 6, 1.58, 0.65),
        (5.25, 0.62, 4, 1.48, 0.85),
    ):
        for k in range(n_c):
            az = k * (2.0 * math.pi / n_c) + rng.uniform(-0.22, 0.22)
            anc = Vector((math.cos(az) * ring_r, math.sin(az) * ring_r, ring_z))
            dv = Vector((math.cos(az) * 0.65, math.sin(az) * 0.65, up_z)).normalized()
            add_crossed_spray_cluster(
                bm, uv, anc, dv, csz, csz * 1.04, mat_idx=1, rng=rng, camber=0.22, droop=0.06, add_third=True,
            )

    return finalize_tree_object(
        "tree_oak_ivy", bm,
        [mats["bark_warm_brown"], mats["fol_oak_ivy"], mats["fol_ivy_vine"]],
        col,
    )


def build_maple_green(col, mats):
    """#9 Upright-oval compact green maple with sharp 5-lobed palmate leaves (5.5m tall, 3.4m wide)."""
    rng = random.Random(108)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.01, 0.0, 1.6)),
        Vector((-0.02, 0.01, 3.4)), Vector((0.0, 0.0, 4.95)), 9,
    )
    trunk_r = [0.105 * (1.0 - 0.80 * (i / 8.0)) for i in range(9)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=7, flare_base=True)

    tiers = [
        (1.48, 5, 1.05, 0.45, 1.18),
        (2.08, 6, 1.28, 0.50, 1.28),
        (2.72, 6, 1.32, 0.52, 1.30),
        (3.38, 6, 1.20, 0.58, 1.24),
        (4.02, 5, 0.96, 0.68, 1.15),
        (4.58, 4, 0.64, 0.82, 1.02),
    ]
    for z_base, n_b, blen, elev, csz in tiers:
        ang_off = rng.uniform(0, 6.28)
        for k in range(n_b):
            az = ang_off + k * (2.0 * math.pi / n_b) + rng.uniform(-0.24, 0.24)
            l_var = blen * rng.uniform(0.84, 1.14)
            dv = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev)))
            origin = Vector((0.0, 0.0, z_base))
            mid = origin + dv * (l_var * 0.55)
            tip = origin + dv * l_var
            add_branch_tube(bm, uv, [origin, mid, tip], [0.036, 0.020, 0.010], mat_idx=0, sides=5)

            add_crossed_spray_cluster(
                bm, uv, mid - dv * 0.1, dv,
                csz * 0.95, csz * 1.02, mat_idx=1, rng=rng, camber=0.18, droop=0.08,
            )
            add_crossed_spray_cluster(
                bm, uv, tip - dv * 0.26, dv + Vector((0, 0, rng.uniform(-0.08, 0.16))),
                csz * 1.05, csz * 1.10, mat_idx=1, rng=rng, camber=0.20, droop=0.10,
            )

    add_crossed_spray_cluster(
        bm, uv, Vector((0.0, 0.0, 4.72)), Vector((0.0, 0.0, 1.0)),
        1.05, 1.12, mat_idx=1, rng=rng, add_third=True,
    )
    return finalize_tree_object("tree_maple_green", bm, [mats["bark_winter_grey"], mats["fol_maple"]], col)


def build_willow_green(col, mats):
    """#10 Airy olive-green weeping willow with long trailing leaf garlands (5.8m tall, 4.0m wide)."""
    rng = random.Random(109)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((0.03, -0.02, 1.15)),
        Vector((0.04, 0.02, 2.25)), Vector((0.02, 0.0, 2.85)), 7,
    )
    trunk_r = [0.165 * (1.0 - 0.42 * (i / 6.0)) for i in range(7)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # Airy long vertical trailing garlands following the curved limb arch (smooth top dome!)
    n_limbs = 8
    for k in range(n_limbs):
        az = k * (2.0 * math.pi / n_limbs) + rng.uniform(-0.18, 0.18)
        out = Vector((math.cos(az), math.sin(az), 0.0))
        start = trunk_pts[-1] + Vector((0, 0, rng.uniform(-0.35, 0.05)))
        peak = 2.45 + rng.uniform(-0.22, 0.22)
        p1 = start + out * 0.42 + Vector((0, 0, peak * 0.65))
        p2 = start + out * 1.15 + Vector((0, 0, peak))
        p3 = start + out * 1.82 + Vector((0, 0, 1.15 + rng.uniform(-0.25, 0.20)))
        lpts = sample_curve(start, p1, p2, p3, 7)
        lr = [0.068 * (1.0 - 0.85 * (i / 6.0)) for i in range(7)]
        add_branch_tube(bm, uv, lpts, lr, mat_idx=0, sides=5)

        for anchor_idx, w, drop_target in (
            (2, 0.90, rng.uniform(3.3, 4.3)),
            (4, 0.96, rng.uniform(3.6, 4.6)),
            (5, 0.92, rng.uniform(3.4, 4.4)),
            (6, 0.78, rng.uniform(2.6, 3.6)),
        ):
            anc = lpts[anchor_idx]
            max_drop = max(1.4, anc.z - rng.uniform(0.06, 0.42))
            dlen = min(drop_target, max_drop)
            add_hanging_curtain_card(
                bm, uv, anc + Vector((0, 0, 0.26)), out, w, dlen, mat_idx=1,
                arch_out=0.24, sway_x=rng.uniform(-0.10, 0.10), roll=rng.uniform(-0.25, 0.25),
            )
            add_hanging_curtain_card(
                bm, uv, anc + Vector((0, 0, 0.18)), out, w * 0.74, dlen * 0.86, mat_idx=1,
                arch_out=0.18, sway_x=rng.uniform(-0.08, 0.08), roll=1.05 + rng.uniform(-0.2, 0.2),
            )

    # Rounded natural crown crest (no straight flat top cut)
    for k in range(5):
        az = k * (2.0 * math.pi / 5.0) + rng.uniform(-0.2, 0.2)
        out = Vector((math.cos(az), math.sin(az), 0.0))
        rad = rng.uniform(0.15, 0.55)
        anc = out * rad + Vector((0, 0, 5.18 - rad * 0.55 + rng.uniform(-0.16, 0.16)))
        add_hanging_curtain_card(
            bm, uv, anc, out, 0.92, rng.uniform(2.5, 3.2), mat_idx=1,
            arch_out=0.38, sway_x=rng.uniform(-0.06, 0.06), roll=rng.uniform(-0.2, 0.2),
        )
    return finalize_tree_object("tree_willow_green", bm, [mats["bark_olive_willow"], mats["fol_willow_green"]], col)


def build_poplar_green(col, mats):
    """#11 Tall airy woodland poplar/aspen with deep-green diamond/heart leaves (7.4m tall, 4.2m wide)."""
    rng = random.Random(110)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    trunk_pts = sample_curve(
        Vector((0.0, 0.0, -0.08)), Vector((-0.03, 0.01, 2.3)),
        Vector((0.06, -0.02, 4.9)), Vector((0.08, 0.02, 7.05)), 10,
    )
    trunk_r = [0.145 * (1.0 - 0.84 * (i / 9.0)) for i in range(10)]
    add_branch_tube(bm, uv, trunk_pts, trunk_r, mat_idx=0, sides=8, flare_base=True)

    # Tall airy rectangular-oval crown with fine nearly-horizontal twigs
    tiers = [
        (2.15, 5, 1.36, 0.14, 1.20),
        (2.80, 6, 1.50, 0.18, 1.24),
        (3.48, 6, 1.55, 0.20, 1.28),
        (4.15, 6, 1.52, 0.24, 1.24),
        (4.85, 6, 1.44, 0.28, 1.22),
        (5.55, 5, 1.30, 0.34, 1.16),
        (6.20, 5, 1.08, 0.42, 1.08),
        (6.75, 4, 0.74, 0.56, 0.94),
    ]
    for z_base, n_b, blen, elev, csz in tiers:
        idx = min(len(trunk_pts) - 1, int(z_base / 7.05 * 9))
        origin = Vector((trunk_pts[idx].x, trunk_pts[idx].y, z_base))
        ang_off = rng.uniform(0, 6.28)
        for k in range(n_b):
            az = ang_off + k * (2.0 * math.pi / n_b) + rng.uniform(-0.28, 0.28)
            l_var = blen * rng.uniform(0.80, 1.16)
            dv = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev)))
            mid = origin + dv * (l_var * 0.55)
            tip = origin + dv * l_var + Vector((0, 0, rng.uniform(-0.08, 0.12)))
            add_branch_tube(bm, uv, [origin, mid, tip], [0.036, 0.019, 0.008], mat_idx=0, sides=5)

            add_crossed_spray_cluster(
                bm, uv, mid - dv * 0.10, dv,
                csz * 0.94, csz * 1.00, mat_idx=1, rng=rng, camber=0.14, droop=0.06,
            )
            add_crossed_spray_cluster(
                bm, uv, tip - dv * 0.28, dv + Vector((0, 0, rng.uniform(-0.10, 0.16))),
                csz * 1.04, csz * 1.08, mat_idx=1, rng=rng, camber=0.16, droop=0.08,
            )

    add_crossed_spray_cluster(
        bm, uv, Vector((0.08, 0.02, 6.80)), Vector((0.04, 0.0, 1.0)),
        1.05, 1.12, mat_idx=1, rng=rng, add_third=True,
    )
    return finalize_tree_object("tree_poplar_green", bm, [mats["bark_warm_brown"], mats["fol_poplar"]], col)


# ---------------------------------------------------------------------------
# Export, Packaging & Cycles Contact Sheet Rendering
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
    sz_kb = os.path.getsize(out_path) / 1024.0
    print(f"  [glb] {obj.name}.glb ({sz_kb:.1f} KB)")
    return out_path


def setup_preview_scene():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.max_bounces = 8
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 2
    # Critical: stacked alpha foliage cards turn black unless transparent_max_bounces is high!
    scene.cycles.transparent_max_bounces = 32
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass

    scene.render.resolution_x = 512
    scene.render.resolution_y = 640
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("TreePreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.06, 0.07, 0.09, 1.0)
    bg.inputs["Strength"].default_value = 0.72

    rig_col = get_or_create_collection("Preview_Rig")

    key_d = bpy.data.lights.new("KeySun", type="SUN")
    key_d.energy = 3.6
    key_d.color = (1.0, 0.96, 0.88)
    key_d.angle = math.radians(2.5)
    key_o = bpy.data.objects.new("KeySun", key_d)
    rig_col.objects.link(key_o)
    key_o.rotation_euler = Euler((math.radians(52.0), math.radians(12.0), math.radians(-38.0)), "XYZ")

    fill_d = bpy.data.lights.new("FillSun", type="SUN")
    fill_d.energy = 1.45
    fill_d.color = (0.76, 0.86, 1.0)
    fill_d.angle = math.radians(8.0)
    fill_o = bpy.data.objects.new("FillSun", fill_d)
    rig_col.objects.link(fill_o)
    fill_o.rotation_euler = Euler((math.radians(64.0), math.radians(-10.0), math.radians(142.0)), "XYZ")

    cam_d = bpy.data.cameras.new("PreviewCam")
    cam_d.lens = 50.0
    cam_d.sensor_fit = "VERTICAL"
    cam_d.sensor_height = 24.0
    cam_o = bpy.data.objects.new("PreviewCam", cam_d)
    rig_col.objects.link(cam_o)
    scene.camera = cam_o
    return scene, cam_o, cam_d


def compute_bounds(obj):
    pts = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    mn = Vector((min(xs), min(ys), min(zs)))
    mx = Vector((max(xs), max(ys), max(zs)))
    return mn, mx


def render_contact_sheet(tree_entries):
    scene, cam_o, cam_d = setup_preview_scene()
    tile_w, tile_h = 512, 640
    cols, rows = 5, 2
    sheet = Image.new("RGB", (cols * tile_w, rows * tile_h), (14, 17, 22))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 18)
        font_sm = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14)
    except Exception:
        font = ImageFont.load_default()
        font_sm = font

    all_objs = [e[0] for e in tree_entries]
    for o in all_objs:
        o.hide_render = True

    vfov = 2.0 * math.atan(cam_d.sensor_height / (2.0 * cam_d.lens))
    hfov = 2.0 * math.atan(math.tan(vfov * 0.5) * (tile_w / tile_h))

    for i, (obj, tris, orig_pos) in enumerate(tree_entries):
        obj.hide_render = False
        mn, mx = compute_bounds(obj)
        size = mx - mn
        center = (mn + mx) * 0.5
        center.z = max(0.2, center.z)
        h_fit = size.z * 0.56 / math.tan(vfov * 0.5)
        w_fit = max(size.x, size.y) * 0.58 / math.tan(hfov * 0.5)
        dist = max(h_fit, w_fit) * 1.18

        az = math.radians(-26.0)
        el = math.radians(9.0)
        eye = Vector((
            center.x + dist * math.cos(el) * math.sin(az),
            center.y - dist * math.cos(el) * math.cos(az),
            center.z + dist * math.sin(el),
        ))
        cam_o.location = eye
        cam_o.rotation_euler = (center - eye).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = TMP_TILE
        bpy.ops.render.render(write_still=True)

        tile = Image.open(TMP_TILE).convert("RGB")
        ox = (i % cols) * tile_w
        oy = (i // cols) * tile_h
        sheet.paste(tile, (ox, oy))
        draw.rectangle([ox + 8, oy + 8, ox + tile_w - 8, oy + 58], fill=(12, 16, 22))
        draw.text((ox + 16, oy + 12), f"{i+1}. {obj.name}", fill=(242, 246, 250), font=font)
        draw.text(
            (ox + 16, oy + 36),
            f"{size.z:.1f}m H x {max(size.x, size.y):.1f}m W  |  {tris} tris",
            fill=(165, 200, 180), font=font_sm,
        )
        obj.hide_render = True
        print(f"  [preview] {i+1}/10 {obj.name}: {size.z:.2f}m x {max(size.x, size.y):.2f}m, {tris} tris")

    for o in all_objs:
        o.hide_render = False
    if os.path.exists(TMP_TILE):
        os.remove(TMP_TILE)

    os.makedirs(os.path.dirname(OUT_PREVIEW), exist_ok=True)
    sheet.save(OUT_PREVIEW)
    print(f"Saved preview contact sheet: {OUT_PREVIEW}")


def main():
    clear_scene()
    mats = {
        "bark_dark_red": make_bark_material("Mat_Env_Bark_DarkRed", "bark_dark_red"),
        "bark_warm_brown": make_bark_material("Mat_Env_Bark_WarmBrown", "bark_warm_brown"),
        "bark_russet": make_bark_material("Mat_Env_Bark_Russet", "bark_russet"),
        "bark_winter_grey": make_bark_material("Mat_Env_Bark_WinterGrey", "bark_winter_grey"),
        "bark_olive_willow": make_bark_material("Mat_Env_Bark_OliveWillow", "bark_olive_willow"),
        "fol_broadleaf": make_foliage_material("Mat_Env_Foliage_BroadleafDense", "foliage_broadleaf_dense"),
        "fol_autumn_gold": make_foliage_material("Mat_Env_Foliage_AutumnGold", "foliage_autumn_gold"),
        "fol_sapling": make_foliage_material("Mat_Env_Foliage_SaplingGreen", "foliage_sapling_green"),
        "fol_willow_autumn": make_foliage_material("Mat_Env_Foliage_WillowAutumn", "foliage_willow_autumn"),
        "fol_pine_snowy": make_foliage_material("Mat_Env_Foliage_PineSnowy", "foliage_pine_snowy"),
        "fol_acacia": make_foliage_material("Mat_Env_Foliage_AcaciaBipinnate", "foliage_acacia_bipinnate"),
        "fol_oak_ivy": make_foliage_material("Mat_Env_Foliage_OakIvy", "foliage_oak_ivy"),
        "fol_ivy_vine": make_foliage_material("Mat_Env_Foliage_IvyVine", "foliage_ivy_vine"),
        "fol_maple": make_foliage_material("Mat_Env_Foliage_MapleGreen", "foliage_maple_green"),
        "fol_willow_green": make_foliage_material("Mat_Env_Foliage_WillowGreen", "foliage_willow_green"),
        "fol_poplar": make_foliage_material("Mat_Env_Foliage_PoplarGreen", "foliage_poplar_green"),
    }

    builders = [
        ("01_BroadleafDense", build_broadleaf_dense),
        ("02_AutumnGold", build_autumn_gold),
        ("03_SaplingGreen", build_sapling_green),
        ("04_WillowAutumn", build_willow_autumn),
        ("05_PineSnowy", build_pine_snowy),
        ("06_AcaciaBipinnate", build_acacia_bipinnate),
        ("07_OakIvy", build_oak_ivy),
        ("08_MapleGreen", build_maple_green),
        ("09_WillowGreen", build_willow_green),
        ("10_PoplarGreen", build_poplar_green),
    ]

    print("Building and exporting 10 tree species...")
    entries = []
    for col_name, fn in builders:
        col = get_or_create_collection(col_name)
        obj, tris = fn(col, mats)
        obj.location = Vector((0.0, 0.0, 0.0))
        bpy.context.view_layer.update()
        export_glb(obj)
        entries.append((obj, tris, Vector((0.0, 0.0, 0.0))))

    # Arrange 2x5 gallery neatly in trees_pack.blend for interactive editing
    spacing_x, spacing_y = 7.5, 8.0
    for i, (obj, _tris, _pos) in enumerate(entries):
        gx = (i % 5 - 2.0) * spacing_x
        gy = (0.5 - (i // 5)) * spacing_y
        obj.location = Vector((gx, gy, 0.0))
    bpy.context.view_layer.update()

    # Render preview contact sheet
    render_contact_sheet(entries)

    # Pack textures & save consolidated source .blend
    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print(f"Saved packed blend: {OUT_BLEND} ({os.path.getsize(OUT_BLEND) / (1024*1024):.2f} MB)")


if __name__ == "__main__":
    main()
