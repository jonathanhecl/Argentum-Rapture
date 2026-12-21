"""Build the 4-waterfall Cascade Fountain in headless Blender 5.2 LTS,
export to Godot glTF (.glb), pack into cascade_fountain.blend, and render a 4-angle preview sheet.
"""

import math
import os
import bmesh
import bpy
from mathutils import Vector, noise
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT_DIR = REPO_ROOT
TEX_DIR = os.path.join(GODOT_DIR, "assets", "textures")
OUT_GLB = os.path.join(GODOT_DIR, "assets", "models", "environment", "cascade_fountain.glb")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "cascade_fountain.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "cascade_fountain_preview.png")
TMP_RENDER = "/tmp/cascade_fountain_angle_tmp.png"

RADIAL_SEGS = 96
STREAM_ANGLES = (0.0, math.pi * 0.5, math.pi, math.pi * 1.5)

# Matches CRACK_ANGLES in generate_fountain_textures.py for the shared sandstone basin.
CRACK_ANGLES = (
    0.22,
    0.78,
    1.31,
    1.95,
    2.48,
    3.04,
    3.58,
    4.19,
    4.72,
    5.28,
    5.84,
)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def smoothstep(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def fbm_3d(pt, octaves=4, lacunarity=2.05, gain=0.5):
    val = 0.0
    amp = 1.0
    norm = 0.0
    p = Vector(pt)
    for _ in range(octaves):
        val += amp * noise.noise(p)
        norm += amp
        amp *= gain
        p *= lacunarity
    return val / norm if norm > 0.0 else 0.0


def ridged_3d(pt, octaves=4, lacunarity=2.1, gain=0.5):
    val = 0.0
    amp = 1.0
    norm = 0.0
    p = Vector(pt)
    for _ in range(octaves):
        r = 1.0 - abs(noise.noise(p))
        val += amp * (r * r)
        norm += amp
        amp *= gain
        p *= lacunarity
    return val / norm if norm > 0.0 else 0.0


def angular_dist(a, b):
    d = abs(a - b) % (2.0 * math.pi)
    return min(d, 2.0 * math.pi - d)


def set_smooth(mesh):
    for poly in mesh.polygons:
        poly.use_smooth = True


def load_image(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def create_pbr_material(
    name,
    albedo_file,
    normal_file,
    roughness_file,
    normal_strength=1.0,
    specular_ior_level=0.35,
):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "TEX_COORD"):
            nt.nodes.remove(n)

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = load_image(albedo_file, "sRGB")
    tex_alb.location = (-420, 260)
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_rgh = nt.nodes.new("ShaderNodeTexImage")
    tex_rgh.image = load_image(roughness_file, "Non-Color")
    tex_rgh.location = (-420, 0)
    nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = load_image(normal_file, "Non-Color")
    tex_nrm.location = (-480, -260)
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.location = (-200, -260)
    nrm_map.inputs["Strength"].default_value = normal_strength
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular_ior_level

    return mat


def create_stream_material():
    mat = bpy.data.materials.new(name="Mat_Cascade_Streams")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "TEX_COORD"):
            nt.nodes.remove(n)

    tex_rgba = nt.nodes.new("ShaderNodeTexImage")
    tex_rgba.image = load_image("cascade_stream_rgba.png", "sRGB")
    tex_rgba.extension = "EXTEND"
    tex_rgba.location = (-420, 220)
    nt.links.new(tex_rgba.outputs["Color"], bsdf.inputs["Base Color"])
    if "Alpha" in bsdf.inputs:
        nt.links.new(tex_rgba.outputs["Alpha"], bsdf.inputs["Alpha"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = load_image("cascade_stream_normal.png", "Non-Color")
    tex_nrm.extension = "EXTEND"
    tex_nrm.location = (-480, -140)
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.location = (-200, -140)
    nrm_map.inputs["Strength"].default_value = 1.05
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.10
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.78

    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    elif hasattr(mat, "blend_method"):
        mat.blend_method = "BLEND"

    return mat


def link_ring_quads(bm, uv_layer, rings, ring_vs, radial_segs):
    for j in range(len(rings) - 1):
        r0 = rings[j]
        r1 = rings[j + 1]
        v0 = ring_vs[j]
        v1 = ring_vs[j + 1]
        for i in range(radial_segs):
            i_next = (i + 1) % radial_segs
            u0 = i / radial_segs
            u1 = (i + 1) / radial_segs
            face = bm.faces.new((r0[i], r0[i_next], r1[i_next], r1[i]))
            for loop, uv in zip(face.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uv_layer].uv = uv


def build_basin(parent, mat):
    profile = [
        (1.640, 0.000, 0.000, 0.00, 0.20, True),
        (1.635, 0.110, 0.075, 0.35, 0.70, False),
        (1.622, 0.230, 0.165, 0.75, 0.90, False),
        (1.608, 0.350, 0.255, 0.95, 1.00, False),
        (1.592, 0.402, 0.300, 1.00, 1.00, False),
        (1.555, 0.426, 0.355, 1.00, 1.00, False),
        (1.490, 0.438, 0.435, 1.00, 1.00, False),
        (1.415, 0.440, 0.515, 1.00, 1.00, False),
        (1.335, 0.434, 0.595, 1.00, 1.00, False),
        (1.275, 0.418, 0.665, 1.00, 0.95, False),
        (1.242, 0.398, 0.720, 0.85, 0.85, False),
        (1.230, 0.345, 0.755, 0.45, 0.70, False),
        (1.224, 0.300, 0.780, 0.20, 0.55, False),
        (1.216, 0.210, 0.830, 0.05, 0.40, False),
        (1.210, 0.120, 0.875, 0.00, 0.25, False),
        (1.060, 0.120, 0.900, 0.00, 0.20, False),
        (0.920, 0.120, 0.920, 0.00, 0.15, False),
        (0.920, 0.000, 0.960, 0.00, 0.00, True),
        (1.640, 0.000, 1.000, 0.00, 0.20, True),
    ]

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for r_base, z_base, v_coord, gw, bw, lock_z in profile[:-1]:
        ring = []
        for i in range(RADIAL_SEGS):
            theta = (2.0 * math.pi * i) / RADIAL_SEGS
            ct, st = math.cos(theta), math.sin(theta)
            p_sample = Vector((r_base * ct, r_base * st, z_base))

            n_macro = fbm_3d(p_sample * 1.6 + Vector((3.1, 1.7, 0.5)), octaves=3)
            n_fine = fbm_3d(p_sample * 6.4 + Vector((7.4, 2.9, 1.2)), octaves=3)
            radial_bump = bw * (0.015 * n_macro + 0.007 * n_fine)
            vert_bump = 0.0 if lock_z else bw * (0.012 * n_macro + 0.006 * n_fine)

            crack_indent = 0.0
            if gw > 0.0:
                wobble = 0.022 * fbm_3d(p_sample * 3.4 + Vector((0.0, 0.0, 4.2)), octaves=3)
                for idx, ang in enumerate(CRACK_ANGLES):
                    d = abs(angular_dist(theta, ang) + wobble * (0.65 + 0.35 * math.sin(idx * 1.9)))
                    width = 0.013 + 0.004 * math.sin(idx * 2.7)
                    c = math.exp(-((d / width) ** 2))
                    if c > crack_indent:
                        crack_indent = c

            r = r_base + radial_bump - gw * 0.013 * crack_indent
            z = 0.0 if lock_z else max(0.005, z_base + vert_bump - gw * 0.016 * crack_indent)
            ring.append(bm.verts.new((r * ct, r * st, z)))
        rings.append(ring)
        ring_vs.append(v_coord)

    rings.append(rings[0])
    ring_vs.append(1.0)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Cascade_Basin_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Cascade_Basin", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


MOUND_ANCHORS = [
    (0.120, 1.070, 0.000, 0.45, 0.25),
    (0.300, 1.015, 0.140, 0.85, 0.65),
    (0.520, 0.930, 0.270, 1.00, 0.85),
    (0.780, 0.780, 0.410, 1.00, 0.85),
    (1.060, 0.590, 0.550, 0.95, 0.75),
    (1.340, 0.400, 0.675, 0.80, 0.60),
    (1.560, 0.255, 0.765, 0.45, 0.30),
    (1.675, 0.215, 0.810, 0.26, 0.10),
    (1.745, 0.305, 0.850, 0.28, 0.05),
    (1.815, 0.352, 0.890, 0.28, 0.00),
    (1.845, 0.320, 0.915, 0.22, 0.00),
    (1.805, 0.265, 0.940, 0.12, 0.00),
    (1.725, 0.155, 0.975, 0.05, 0.00),
    (1.715, 0.025, 0.995, 0.00, 0.00),
]


def sample_piecewise_profile(anchors, num_samples):
    cum_len = [0.0]
    for k in range(1, len(anchors)):
        dz = anchors[k][0] - anchors[k - 1][0]
        dr = anchors[k][1] - anchors[k - 1][1]
        cum_len.append(cum_len[-1] + math.hypot(dz, dr))
    total = cum_len[-1]

    out = []
    for s_idx in range(num_samples):
        target = (s_idx / (num_samples - 1)) * total
        seg = 0
        while seg < len(cum_len) - 2 and cum_len[seg + 1] < target:
            seg += 1
        seg_len = max(1e-6, cum_len[seg + 1] - cum_len[seg])
        u = max(0.0, min(1.0, (target - cum_len[seg]) / seg_len))
        u_s = u * u * (3.0 - 2.0 * u)
        a0, a1 = anchors[seg], anchors[seg + 1]
        out.append(tuple(a0[m] * (1.0 - u) + a1[m] * u if m == 2 else a0[m] * (1.0 - u_s) + a1[m] * u_s for m in range(5)))
    return out


def eval_mound_point(z_base, r_base, v_coord, rock_amp, strata_amp, theta):
    """Shared deterministic displaced rock contour used by both Cascade_Mound and Cascade_Streams."""
    ct, st = math.cos(theta), math.sin(theta)
    p_sample = Vector((r_base * ct, r_base * st, z_base))

    n_asym = fbm_3d(p_sample * 1.05 + Vector((1.3, 4.7, 2.1)), octaves=3)
    n_crag = fbm_3d(p_sample * 2.85 + Vector((5.8, 0.4, 8.2)), octaves=4)
    n_ridge = ridged_3d(p_sample * 2.20 + Vector((9.1, 3.2, 1.6)), octaves=3) - 0.5
    n_fine = fbm_3d(p_sample * 6.80 + Vector((2.2, 9.1, 3.7)), octaves=3)

    strata_warp = 0.16 * n_asym + 0.08 * n_crag
    strata_phase = (z_base + strata_warp) * 2.0 * math.pi * 3.8
    strata_mod = 0.55 + 0.45 * n_asym
    strata_shelf = strata_mod * (0.024 * math.sin(strata_phase) + 0.010 * math.sin(2.0 * strata_phase + 0.7))

    dr = (
        rock_amp * (0.048 * n_asym + 0.086 * n_crag + 0.072 * n_ridge + 0.028 * n_fine)
        + strata_amp * strata_shelf
    )
    dz = rock_amp * (0.024 * n_crag + 0.018 * n_ridge + 0.010 * n_fine)

    # Smooth overflow notches at the 4 cardinal points on the top rim lip
    notch_dip = 0.0
    if 0.86 <= v_coord <= 0.95:
        lip_w = smoothstep(0.86, 0.90, v_coord) * (1.0 - smoothstep(0.92, 0.95, v_coord))
        for ang in STREAM_ANGLES:
            d = angular_dist(theta, ang)
            notch_dip = max(notch_dip, math.exp(-((d / 0.24) ** 2)))
        dz -= 0.028 * lip_w * notch_dip

    r = max(0.02, r_base + dr)
    z = max(0.12, z_base + dz)
    return r, z


def build_mound(parent, mat):
    samples = sample_piecewise_profile(MOUND_ANCHORS, 72)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for z_base, r_base, v_coord, rock_amp, strata_amp in samples:
        ring = []
        for i in range(RADIAL_SEGS):
            theta = (2.0 * math.pi * i) / RADIAL_SEGS
            r, z = eval_mound_point(z_base, r_base, v_coord, rock_amp, strata_amp, theta)
            ring.append(bm.verts.new((r * math.cos(theta), r * math.sin(theta), z)))
        rings.append(ring)
        ring_vs.append(v_coord)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)

    v_top_center = bm.verts.new((0.0, 0.0, 1.715))
    top_ring = rings[-1]
    for i in range(RADIAL_SEGS):
        i_next = (i + 1) % RADIAL_SEGS
        u0 = i / RADIAL_SEGS
        u1 = (i + 1) / RADIAL_SEGS
        f = bm.faces.new((top_ring[i], top_ring[i_next], v_top_center))
        for loop, uv in zip(f.loops, ((u0, 0.995), (u1, 0.995), ((u0 + u1) * 0.5, 1.0))):
            loop[uv_layer].uv = uv

    v_bot_center = bm.verts.new((0.0, 0.0, 0.120))
    bot_ring = rings[0]
    for i in range(RADIAL_SEGS):
        i_next = (i + 1) % RADIAL_SEGS
        u0 = i / RADIAL_SEGS
        u1 = (i + 1) / RADIAL_SEGS
        f = bm.faces.new((bot_ring[i_next], bot_ring[i], v_bot_center))
        for loop, uv in zip(f.loops, ((u1, 0.0), (u0, 0.0), ((u0 + u1) * 0.5, 0.0))):
            loop[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Cascade_Mound_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Cascade_Mound", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_water_moat(parent, mat):
    r_in = 0.95
    r_out = 1.26
    z_base = 0.30
    water_rings = 16

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for j in range(water_rings):
        t = j / (water_rings - 1)
        r = r_in + (r_out - r_in) * t
        edge_fade = math.sin(t * math.pi)
        ring = []
        for i in range(RADIAL_SEGS):
            theta = (2.0 * math.pi * i) / RADIAL_SEGS
            ct, st = math.cos(theta), math.sin(theta)
            p_sample = Vector((r * ct * 2.6, r * st * 2.6, 1.5))
            rip = fbm_3d(p_sample, octaves=3)
            concentric = math.sin(t * math.pi * 5.0 + rip * 2.4)
            dz = edge_fade * (0.007 * concentric + 0.008 * rip)
            ring.append(bm.verts.new((r * ct, r * st, z_base + dz)))
        rings.append(ring)
        ring_vs.append(t)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Cascade_Water_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Cascade_Water", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_top_pool(parent, mat):
    segs = 48
    rings_cnt = 10
    r_max = 0.285

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    v_center = bm.verts.new((0.0, 0.0, 1.825))
    rings = []
    ring_vs = []
    for j in range(1, rings_cnt + 1):
        t = j / rings_cnt
        r = r_max * t
        # Brimming convex center at Z=1.825 tapering to Z=1.805 at stone rim
        z = 1.805 + 0.020 * (1.0 - t * t)
        ring = []
        for i in range(segs):
            theta = (2.0 * math.pi * i) / segs
            ring.append(bm.verts.new((r * math.cos(theta), r * math.sin(theta), z)))
        rings.append(ring)
        ring_vs.append(t)

    # Center fan
    first_ring = rings[0]
    for i in range(segs):
        i_next = (i + 1) % segs
        u0 = i / segs
        u1 = (i + 1) / segs
        f = bm.faces.new((v_center, first_ring[i], first_ring[i_next]))
        for loop, uv in zip(f.loops, (((u0 + u1) * 0.5, 0.0), (u0, ring_vs[0]), (u1, ring_vs[0]))):
            loop[uv_layer].uv = uv

    link_ring_quads(bm, uv_layer, rings, ring_vs, segs)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Cascade_TopPool_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Cascade_TopPool", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_streams(parent, mat):
    # Sample mound profile downward from throat (anchor 7: Z=1.675) to moat waterline (anchor 1: Z=0.300)
    down_anchors = list(reversed(MOUND_ANCHORS[1:8]))
    down_samples = sample_piecewise_profile(down_anchors, 28)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    cols = 17  # 16 quads across stream width

    for theta_center in STREAM_ANGLES:
        rows_verts = []
        rows_v_uv = []

        # Row segments: 6 arc steps over the top lip + 28 steps hugging the mound down to the moat
        arc_steps = [
            (0.235, 1.805, 0.00, 0.20, False),
            (0.275, 1.812, 0.02, 0.21, False),
            (0.320, 1.810, 0.04, 0.22, False),
            (0.355, 1.800, 0.06, 0.23, False),
            (0.365, 1.765, 0.08, 0.24, False),
            (0.315, 1.715, 0.11, 0.24, False),
        ]

        # Build top spill arc
        for r_arc, z_arc, v_uv, width_m, _ in arc_steps:
            row = []
            for c_idx in range(cols):
                u_val = c_idx / (cols - 1)
                ang = theta_center + ((u_val - 0.5) * width_m) / max(0.18, r_arc)
                # Slight crown in middle of stream sheet
                crown = 0.008 * math.sin(u_val * math.pi)
                r = r_arc + crown
                row.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z_arc)))
            rows_verts.append(row)
            rows_v_uv.append(v_uv)

        # Build downward cascade tracking displaced rock contour + safe clearance
        n_down = len(down_samples)
        for s_idx, (z_b, r_b, v_c, rock_a, strata_a) in enumerate(down_samples):
            frac = s_idx / (n_down - 1)
            v_uv = 0.13 + frac * 0.87
            width_m = 0.24 + 0.30 * (frac ** 0.85)  # 0.24m widening to 0.54m at moat splash
            clearance = 0.052 + 0.018 * math.sin(frac * math.pi)
            row = []
            for c_idx in range(cols):
                u_val = c_idx / (cols - 1)
                # Approximate angular span using base radius
                ang = theta_center + ((u_val - 0.5) * width_m) / max(0.22, r_b)
                r_rock, z_rock = eval_mound_point(z_b, r_b, v_c, rock_a, strata_a, ang)
                # Add gentle center crest so waterfall looks voluminous rather than paper-flat
                crest = 0.012 * math.sin(u_val * math.pi)
                r = r_rock + clearance + crest
                z = max(0.285, z_rock + 0.012)
                if s_idx == n_down - 1:
                    z = 0.285  # Tuck cleanly into lower moat water
                    r = max(r, 1.09)
                row.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
            rows_verts.append(row)
            rows_v_uv.append(v_uv)

        # Link quad sheet with u in [0, 1], v = 0.0 (top) -> 1.0 (bottom)
        for j in range(len(rows_verts) - 1):
            r0 = rows_verts[j]
            r1 = rows_verts[j + 1]
            v0 = rows_v_uv[j]
            v1 = rows_v_uv[j + 1]
            for c_idx in range(cols - 1):
                u0 = c_idx / (cols - 1)
                u1 = (c_idx + 1) / (cols - 1)
                face = bm.faces.new((r0[c_idx], r0[c_idx + 1], r1[c_idx + 1], r1[c_idx]))
                for loop, uv in zip(face.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                    loop[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Cascade_Streams_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Cascade_Streams", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def print_mesh_stats(objs):
    for obj in objs:
        mesh = obj.data
        zs = [v.co.z for v in mesh.vertices]
        xs = [v.co.x for v in mesh.vertices]
        ys = [v.co.y for v in mesh.vertices]
        print(
            f"  {obj.name}: verts={len(mesh.vertices)}, faces={len(mesh.polygons)}, "
            f"X=[{min(xs):.3f}, {max(xs):.3f}], Y=[{min(ys):.3f}, {max(ys):.3f}], Z=[{min(zs):.3f}, {max(zs):.3f}]"
        )


def export_glb(objs):
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
        export_skins=False,
        export_morph=False,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    print("Exported glTF:", OUT_GLB, f"({os.path.getsize(OUT_GLB)} bytes)")


def setup_preview_rig():
    scene = bpy.context.scene
    for engine in ("CYCLES", "BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue

    if scene.render.engine == "CYCLES":
        scene.cycles.device = "CPU"
        scene.cycles.samples = 24
        try:
            scene.cycles.use_denoising = True
        except Exception:
            pass

    scene.render.resolution_x = 512
    scene.render.resolution_y = 512
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("PreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.14, 0.16, 0.20, 1.0)
    bg.inputs["Strength"].default_value = 0.52

    rig_col = bpy.data.collections.new("Preview_Rig")
    scene.collection.children.link(rig_col)

    key_data = bpy.data.lights.new("KeySun", type="SUN")
    key_data.energy = 2.8
    key_data.color = (1.0, 0.94, 0.86)
    key_obj = bpy.data.objects.new("KeySun", key_data)
    rig_col.objects.link(key_obj)
    key_obj.location = Vector((-3.5, -4.2, 5.2))
    key_obj.rotation_euler = (Vector((0.0, 0.0, 0.6)) - key_obj.location).to_track_quat("-Z", "Y").to_euler()

    fill_data = bpy.data.lights.new("FillSun", type="SUN")
    fill_data.energy = 0.95
    fill_data.color = (0.72, 0.84, 1.0)
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    rig_col.objects.link(fill_obj)
    fill_obj.location = Vector((4.2, 3.0, 3.2))
    fill_obj.rotation_euler = (Vector((0.0, 0.0, 0.6)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 38.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    rig_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def render_preview_sheet():
    scene, cam_obj = setup_preview_rig()

    views = [
        (-40.0, 44.0, 4.90, 0.80),   # Top-Left: elevated 3/4 view showing 3 streams cleanly
        (45.0, 22.0, 5.05, 0.86),    # Top-Right: RPG eye-level 3/4
        (0.0, 10.0, 5.15, 0.86),     # Bottom-Left: front elevation
        (0.0, 82.0, 5.20, 0.45),     # Bottom-Right: top-down cross check of 4 waterfalls
    ]

    tiles = []
    for idx, (az_deg, el_deg, dist, tz) in enumerate(views):
        az = math.radians(az_deg)
        el = math.radians(el_deg)
        target = Vector((0.0, 0.0, tz))
        eye = Vector((
            dist * math.cos(el) * math.sin(az),
            -dist * math.cos(el) * math.cos(az),
            tz + dist * math.sin(el),
        ))
        cam_obj.location = eye
        cam_obj.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = TMP_RENDER
        bpy.ops.render.render(write_still=True)
        tiles.append(Image.open(TMP_RENDER).convert("RGB"))
        print(f"Rendered view {idx + 1}/4")

    sheet = Image.new("RGB", (1024, 1024))
    sheet.paste(tiles[0], (0, 0))
    sheet.paste(tiles[1], (512, 0))
    sheet.paste(tiles[2], (0, 512))
    sheet.paste(tiles[3], (512, 512))
    os.makedirs(os.path.dirname(OUT_PREVIEW), exist_ok=True)
    sheet.save(OUT_PREVIEW)
    if os.path.exists(TMP_RENDER):
        os.remove(TMP_RENDER)
    print("Saved 4-angle preview sheet:", OUT_PREVIEW)


def main():
    clear_scene()

    root = bpy.data.objects.new("Cascade_Fountain", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.35
    bpy.context.scene.collection.objects.link(root)

    mat_basin = create_pbr_material(
        "Mat_Cascade_Basin",
        "fountain_basin_albedo.png",
        "fountain_basin_normal.png",
        "fountain_basin_roughness.png",
        normal_strength=1.25,
        specular_ior_level=0.22,
    )
    mat_mound = create_pbr_material(
        "Mat_Cascade_Mound",
        "cascade_mound_albedo.png",
        "cascade_mound_normal.png",
        "cascade_mound_roughness.png",
        normal_strength=1.45,
        specular_ior_level=0.24,
    )
    mat_water = create_pbr_material(
        "Mat_Cascade_Water",
        "cascade_water_albedo.png",
        "cascade_water_normal.png",
        "cascade_water_roughness.png",
        normal_strength=1.25,
        specular_ior_level=0.72,
    )
    mat_streams = create_stream_material()

    basin = build_basin(root, mat_basin)
    mound = build_mound(root, mat_mound)
    water = build_water_moat(root, mat_water)
    top_pool = build_top_pool(root, mat_water)
    streams = build_streams(root, mat_streams)

    children = [basin, mound, water, top_pool, streams]
    print("Built Cascade_Fountain hierarchy:")
    print_mesh_stats(children)

    export_glb([root] + children)

    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("Saved packed blend:", OUT_BLEND, f"({os.path.getsize(OUT_BLEND)} bytes)")

    render_preview_sheet()


if __name__ == "__main__":
    main()
