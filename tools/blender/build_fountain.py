"""Build the 3D Flame Fountain in headless Blender 5.2 LTS, export to Godot glTF (.glb),
pack into flame_fountain.blend, and render a 4-angle verification preview sheet.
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
OUT_GLB = os.path.join(GODOT_DIR, "assets", "models", "environment", "flame_fountain.glb")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "flame_fountain.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "flame_fountain_preview.png")
TMP_RENDER = "/tmp/fountain_angle_tmp.png"

RADIAL_SEGS = 96

# Must match CRACK_ANGLES in generate_fountain_textures.py for exact fissure alignment.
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


def fbm_3d(pt, octaves=4, lacunarity=2.05, gain=0.5):
    """Deterministic 3D fBM using Blender's built-in Perlin noise in roughly [-1, 1]."""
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
    """Deterministic 3D ridged multifractal noise in [0, 1]."""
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
    emission_file=None,
    normal_strength=1.0,
    emission_strength=0.0,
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

    if emission_file is not None:
        tex_emi = nt.nodes.new("ShaderNodeTexImage")
        tex_emi.image = load_image(emission_file, "sRGB")
        tex_emi.location = (-420, -520)
        if "Emission Color" in bsdf.inputs:
            nt.links.new(tex_emi.outputs["Color"], bsdf.inputs["Emission Color"])
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength

    return mat


def create_flame_core_material():
    mat = bpy.data.materials.new(name="Mat_Fountain_Flame_Core")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    bsdf.inputs["Base Color"].default_value = (1.0, 0.94, 0.42, 1.0)
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.2
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.88, 0.25, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 3.2

    return mat


def create_flame_outer_material():
    mat = bpy.data.materials.new(name="Mat_Fountain_Flame_Outer")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "TEX_COORD"):
            nt.nodes.remove(n)

    tex_rgba = nt.nodes.new("ShaderNodeTexImage")
    tex_rgba.image = load_image("fountain_flame_outer_rgba.png", "sRGB")
    tex_rgba.extension = "EXTEND"
    tex_rgba.location = (-420, 140)
    nt.links.new(tex_rgba.outputs["Color"], bsdf.inputs["Base Color"])
    if "Alpha" in bsdf.inputs:
        nt.links.new(tex_rgba.outputs["Alpha"], bsdf.inputs["Alpha"])
    if "Emission Color" in bsdf.inputs:
        nt.links.new(tex_rgba.outputs["Color"], bsdf.inputs["Emission Color"])
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 2.6

    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.2

    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    elif hasattr(mat, "blend_method"):
        mat.blend_method = "BLEND"

    return mat


def link_ring_quads(bm, uv_layer, rings, ring_vs, radial_segs):
    """Connect consecutive vertex rings with quads and periodic UVs u in [0, 1]."""
    num_rings = len(rings)
    for j in range(num_rings - 1):
        r0 = rings[j]
        r1 = rings[j + 1]
        v0 = ring_vs[j]
        v1 = ring_vs[j + 1]
        for i in range(radial_segs):
            i_next = (i + 1) % radial_segs
            u0 = i / radial_segs
            u1 = (i + 1) / radial_segs
            verts = (r0[i], r0[i_next], r1[i_next], r1[i])
            face = bm.faces.new(verts)
            uvs = ((u0, v0), (u1, v0), (u1, v1), (u0, v1))
            for loop, uv in zip(face.loops, uvs):
                loop[uv_layer].uv = uv


def build_basin(parent, mat):
    # Thick weathered sandstone ring: outer r=1.64, inner lip r=1.24 (0.36m rim width)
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

            # Sharp radial stone fissures matching CRACK_ANGLES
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

            v_bm = bm.verts.new((r * ct, r * st, z))
            ring.append(v_bm)
        rings.append(ring)
        ring_vs.append(v_coord)

    rings.append(rings[0])
    ring_vs.append(1.0)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Fountain_Basin_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Fountain_Basin", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_water(parent, mat):
    # Narrower crisp water channel matching reference proportions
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
            v_bm = bm.verts.new((r * ct, r * st, z_base + dz))
            ring.append(v_bm)
        rings.append(ring)
        ring_vs.append(t)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Fountain_Water_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Fountain_Water", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def sample_piecewise_profile(anchors, num_samples):
    """Interpolate (z, r, v, rock_amp, strata_amp) smoothly via cumulative arc-length."""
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


def build_mound(parent, mat):
    # Broad volcanic rock base rising steeply to chunky rough-hewn brazier dish
    anchors = [
        (0.120, 1.070, 0.000, 0.45, 0.25),  # Submerged base
        (0.300, 1.015, 0.140, 0.85, 0.65),  # Waterline
        (0.520, 0.930, 0.270, 1.00, 0.85),  # Broad chunky lower tier
        (0.780, 0.780, 0.410, 1.00, 0.85),  # Mid-lower craggy shoulder
        (1.060, 0.590, 0.550, 0.95, 0.75),  # Mid rocky slope
        (1.340, 0.400, 0.675, 0.80, 0.60),  # Upper tapering slope
        (1.560, 0.255, 0.765, 0.45, 0.30),  # Narrow rocky neck
        (1.675, 0.215, 0.810, 0.26, 0.10),  # Tight throat below brazier lip
        (1.745, 0.305, 0.850, 0.28, 0.05),  # Chunky underside flare of brazier dish
        (1.815, 0.352, 0.890, 0.28, 0.00),  # Thick outer lip of flared brazier dish
        (1.845, 0.320, 0.915, 0.22, 0.00),  # Rough top rim of brazier dish
        (1.805, 0.265, 0.940, 0.12, 0.00),  # Inner rim lip
        (1.725, 0.155, 0.975, 0.05, 0.00),  # Inner bowl slope
        (1.715, 0.025, 0.995, 0.00, 0.00),  # Inner bowl floor edge
    ]

    samples = sample_piecewise_profile(anchors, 72)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for z_base, r_base, v_coord, rock_amp, strata_amp in samples:
        ring = []
        for i in range(RADIAL_SEGS):
            theta = (2.0 * math.pi * i) / RADIAL_SEGS
            ct, st = math.cos(theta), math.sin(theta)
            p_sample = Vector((r_base * ct, r_base * st, z_base))

            # Strong multi-scale craggy rock chunks & vertical/diagonal ridges (breaks up ring look)
            n_asym = fbm_3d(p_sample * 1.05 + Vector((1.3, 4.7, 2.1)), octaves=3)
            n_crag = fbm_3d(p_sample * 2.85 + Vector((5.8, 0.4, 8.2)), octaves=4)
            n_ridge = ridged_3d(p_sample * 2.20 + Vector((9.1, 3.2, 1.6)), octaves=3) - 0.5
            n_fine = fbm_3d(p_sample * 6.80 + Vector((2.2, 9.1, 3.7)), octaves=3)

            # Subtle irregular horizontal strata modulated by 3D noise so ledges break organically
            strata_warp = 0.16 * n_asym + 0.08 * n_crag
            strata_phase = (z_base + strata_warp) * 2.0 * math.pi * 3.8
            strata_mod = 0.55 + 0.45 * n_asym
            strata_shelf = strata_mod * (0.024 * math.sin(strata_phase) + 0.010 * math.sin(2.0 * strata_phase + 0.7))

            dr = (
                rock_amp * (0.048 * n_asym + 0.086 * n_crag + 0.072 * n_ridge + 0.028 * n_fine)
                + strata_amp * strata_shelf
            )
            dz = rock_amp * (0.024 * n_crag + 0.018 * n_ridge + 0.010 * n_fine)

            r = max(0.02, r_base + dr)
            z = max(0.12, z_base + dz)
            v_bm = bm.verts.new((r * ct, r * st, z))
            ring.append(v_bm)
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

    mesh = bpy.data.meshes.new("Fountain_Mound_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Fountain_Mound", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_embers(parent, mat):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=16, radius=1.0)
    uv_layer = bm.loops.layers.uv.verify()

    max_r = 0.215
    for v in bm.verts:
        p = v.co
        x = p.x * max_r
        y = p.y * max_r
        z_norm = p.z
        bump = fbm_3d(Vector((x * 15.0, y * 15.0, z_norm * 4.0)), octaves=3)
        if z_norm >= 0.0:
            z = 1.720 + z_norm * 0.052 + 0.015 * bump * (1.0 - 0.3 * (x * x + y * y) / (max_r * max_r))
        else:
            z = 1.720 + z_norm * 0.016
        v.co = Vector((x, y, z))

    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            u = 0.5 + (co.x / (2.0 * max_r))
            v_uv = 0.5 + (co.y / (2.0 * max_r))
            loop[uv_layer].uv = (max(0.0, min(1.0, u)), max(0.0, min(1.0, v_uv)))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Fountain_Embers_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Fountain_Embers", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def add_flame_shell(
    bm,
    uv_layer,
    mat_index,
    z_min,
    z_max,
    max_radius,
    peak_t,
    sway_amp,
    flute_amp,
    radial_segs=36,
    height_segs=30,
):
    rings = []
    ring_vs = []

    v_bot = bm.verts.new((0.0, 0.0, z_min))
    for j in range(1, height_segs):
        t = j / height_segs
        z = z_min + (z_max - z_min) * t
        if t < peak_t:
            profile_r = math.sin((t / peak_t) * (math.pi * 0.5)) ** 0.72
        else:
            profile_r = math.cos(((t - peak_t) / (1.0 - peak_t)) * (math.pi * 0.5)) ** 1.05
        r_base = max_radius * profile_r

        bend_x = sway_amp * math.sin(t * math.pi * 1.5) * t
        bend_y = sway_amp * 0.45 * math.cos(t * math.pi * 1.2) * t

        ring = []
        for i in range(radial_segs):
            theta = (2.0 * math.pi * i) / radial_segs
            flute = (
                1.0
                + flute_amp * math.sin(6.0 * theta + t * 4.2)
                + (flute_amp * 0.60) * math.cos(3.0 * theta - t * 2.6)
            )
            r = r_base * flute
            x = r * math.cos(theta) + bend_x
            y = r * math.sin(theta) + bend_y
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
        ring_vs.append(t)

    tip_bend_x = sway_amp * math.sin(math.pi * 1.5)
    tip_bend_y = sway_amp * 0.45 * math.cos(math.pi * 1.2)
    v_tip = bm.verts.new((tip_bend_x, tip_bend_y, z_max))

    first_ring = rings[0]
    for i in range(radial_segs):
        i_next = (i + 1) % radial_segs
        u0 = i / radial_segs
        u1 = (i + 1) / radial_segs
        f = bm.faces.new((v_bot, first_ring[i_next], first_ring[i]))
        f.material_index = mat_index
        for loop, uv in zip(f.loops, (((u0 + u1) * 0.5, 0.0), (u1, ring_vs[0]), (u0, ring_vs[0]))):
            loop[uv_layer].uv = uv

    for j in range(len(rings) - 1):
        r0 = rings[j]
        r1 = rings[j + 1]
        v0 = ring_vs[j]
        v1 = ring_vs[j + 1]
        for i in range(radial_segs):
            i_next = (i + 1) % radial_segs
            u0 = i / radial_segs
            u1 = (i + 1) / radial_segs
            f = bm.faces.new((r0[i], r0[i_next], r1[i_next], r1[i]))
            f.material_index = mat_index
            for loop, uv in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uv_layer].uv = uv

    last_ring = rings[-1]
    v_last = ring_vs[-1]
    for i in range(radial_segs):
        i_next = (i + 1) % radial_segs
        u0 = i / radial_segs
        u1 = (i + 1) / radial_segs
        f = bm.faces.new((last_ring[i], last_ring[i_next], v_tip))
        f.material_index = mat_index
        for loop, uv in zip(f.loops, ((u0, v_last), (u1, v_last), ((u0 + u1) * 0.5, 1.0))):
            loop[uv_layer].uv = uv


def build_flame(parent, mat_core, mat_outer):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    # Slender vertical flame matching reference proportions
    add_flame_shell(
        bm,
        uv_layer,
        mat_index=0,
        z_min=1.75,
        z_max=2.34,
        max_radius=0.068,
        peak_t=0.35,
        sway_amp=0.015,
        flute_amp=0.06,
    )

    add_flame_shell(
        bm,
        uv_layer,
        mat_index=1,
        z_min=1.74,
        z_max=2.55,
        max_radius=0.125,
        peak_t=0.28,
        sway_amp=0.022,
        flute_amp=0.18,
    )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("Fountain_Flame_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("Fountain_Flame", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat_core)
    obj.data.materials.append(mat_outer)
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
    bg.inputs["Strength"].default_value = 0.45

    rig_col = bpy.data.collections.new("Preview_Rig")
    scene.collection.children.link(rig_col)

    key_data = bpy.data.lights.new("KeySun", type="SUN")
    key_data.energy = 2.7
    key_data.color = (1.0, 0.93, 0.82)
    key_obj = bpy.data.objects.new("KeySun", key_data)
    rig_col.objects.link(key_obj)
    key_obj.location = Vector((-3.5, -4.2, 5.2))
    key_obj.rotation_euler = (Vector((0.0, 0.0, 0.6)) - key_obj.location).to_track_quat("-Z", "Y").to_euler()

    fill_data = bpy.data.lights.new("FillSun", type="SUN")
    fill_data.energy = 0.85
    fill_data.color = (0.72, 0.82, 1.0)
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    rig_col.objects.link(fill_obj)
    fill_obj.location = Vector((4.2, 3.0, 3.2))
    fill_obj.rotation_euler = (Vector((0.0, 0.0, 0.6)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    flame_light_data = bpy.data.lights.new("FlamePointLight", type="POINT")
    flame_light_data.energy = 55.0
    flame_light_data.color = (1.0, 0.64, 0.18)
    flame_light_data.shadow_soft_size = 0.14
    flame_light_obj = bpy.data.objects.new("FlamePointLight", flame_light_data)
    rig_col.objects.link(flame_light_obj)
    flame_light_obj.location = Vector((0.0, 0.0, 2.04))

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 38.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    rig_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def render_preview_sheet():
    scene, cam_obj = setup_preview_rig()

    views = [
        (-38.0, 44.0, 4.85, 0.86),
        (48.0, 20.0, 5.05, 0.96),
        (0.0, 8.0, 5.15, 0.96),
        (0.0, 82.0, 5.20, 0.50),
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

    root = bpy.data.objects.new("Flame_Fountain", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.35
    bpy.context.scene.collection.objects.link(root)

    mat_basin = create_pbr_material(
        "Mat_Fountain_Basin",
        "fountain_basin_albedo.png",
        "fountain_basin_normal.png",
        "fountain_basin_roughness.png",
        normal_strength=1.25,
        specular_ior_level=0.22,
    )
    mat_water = create_pbr_material(
        "Mat_Fountain_Water",
        "fountain_water_albedo.png",
        "fountain_water_normal.png",
        "fountain_water_roughness.png",
        normal_strength=1.25,
        specular_ior_level=0.72,
    )
    mat_mound = create_pbr_material(
        "Mat_Fountain_Mound",
        "fountain_mound_albedo.png",
        "fountain_mound_normal.png",
        "fountain_mound_roughness.png",
        normal_strength=1.45,
        specular_ior_level=0.22,
    )
    mat_embers = create_pbr_material(
        "Mat_Fountain_Embers",
        "fountain_embers_albedo.png",
        "fountain_embers_normal.png",
        "fountain_embers_roughness.png",
        emission_file="fountain_embers_emission.png",
        normal_strength=1.0,
        emission_strength=2.8,
        specular_ior_level=0.20,
    )
    mat_flame_core = create_flame_core_material()
    mat_flame_outer = create_flame_outer_material()

    basin = build_basin(root, mat_basin)
    water = build_water(root, mat_water)
    mound = build_mound(root, mat_mound)
    embers = build_embers(root, mat_embers)
    flame = build_flame(root, mat_flame_core, mat_flame_outer)

    children = [basin, water, mound, embers, flame]
    print("Built Flame_Fountain hierarchy:")
    print_mesh_stats(children)

    export_glb([root] + children)

    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("Saved packed blend:", OUT_BLEND, f"({os.path.getsize(OUT_BLEND)} bytes)")

    render_preview_sheet()


if __name__ == "__main__":
    main()
