"""Build the 4-tier weathered grey stone Water Fountain in headless Blender 5.2 LTS,
export to Godot glTF (.glb), pack into water_fountain.blend, and render a 4-angle preview sheet.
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
OUT_GLB = os.path.join(GODOT_DIR, "assets", "models", "environment", "water_fountain.glb")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "water_fountain.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "water_fountain_preview.png")
TMP_RENDER = "/tmp/water_fountain_angle_tmp.png"

RADIAL_SEGS = 96

# Must match CRACK_ANGLES in generate_water_fountain_textures.py.
CRACK_ANGLES = (
    0.18,
    0.72,
    1.26,
    1.88,
    2.41,
    2.96,
    3.52,
    4.11,
    4.68,
    5.22,
    5.78,
)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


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


def ridged_3d(pt, octaves=3, lacunarity=2.1, gain=0.5):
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
    metallic=0.0,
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

    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular_ior_level

    return mat


def link_ring_quads(bm, uv_layer, rings, ring_vs, radial_segs):
    """Connect consecutive vertex rings with quads and periodic UVs u in [0, 1]."""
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


def build_stone(parent, mat):
    # Continuous 4-tier profile + central spout pedestal:
    # (r, z, v, groove_weight, bump_weight, lock_z_zero)
    profile = [
        # --- Tier 1: Wide outer basin (v in 0.0 -> 1.0) ---
        (1.850, 0.000, 0.000, 0.00, 0.15, True),
        (1.845, 0.140, 0.100, 0.35, 0.70, False),
        (1.835, 0.290, 0.210, 0.80, 0.90, False),
        (1.820, 0.415, 0.300, 1.00, 1.00, False),
        (1.785, 0.440, 0.380, 1.00, 1.00, False),
        (1.735, 0.445, 0.480, 1.00, 1.00, False),
        (1.685, 0.435, 0.580, 1.00, 1.00, False),
        (1.660, 0.412, 0.670, 0.85, 0.90, False),
        (1.652, 0.330, 0.750, 0.35, 0.65, False),
        (1.648, 0.250, 0.815, 0.10, 0.45, False),
        (1.645, 0.140, 0.880, 0.00, 0.30, False),
        (1.260, 0.140, 0.940, 0.00, 0.20, False),

        # --- Tier 2: Lower central bowl (v in 1.0 -> 2.0) ---
        (0.900, 0.140, 1.000, 0.00, 0.25, False),
        (0.895, 0.320, 1.110, 0.35, 0.75, False),
        (0.905, 0.540, 1.220, 0.65, 0.85, False),
        (0.940, 0.680, 1.300, 0.90, 0.95, False),
        (0.940, 0.735, 1.370, 1.00, 1.00, False),
        (0.895, 0.750, 1.480, 1.00, 1.00, False),
        (0.835, 0.742, 1.590, 1.00, 0.95, False),
        (0.810, 0.715, 1.680, 0.80, 0.85, False),
        (0.802, 0.610, 1.780, 0.25, 0.55, False),
        (0.798, 0.500, 1.880, 0.00, 0.30, False),

        # --- Tier 3: Middle bowl (v in 2.0 -> 3.0) ---
        (0.620, 0.500, 2.000, 0.00, 0.25, False),
        (0.616, 0.680, 2.120, 0.35, 0.70, False),
        (0.625, 0.880, 2.230, 0.70, 0.85, False),
        (0.650, 1.005, 2.310, 0.95, 0.95, False),
        (0.650, 1.055, 2.380, 1.00, 1.00, False),
        (0.605, 1.070, 2.490, 1.00, 0.95, False),
        (0.555, 1.060, 2.600, 0.95, 0.90, False),
        (0.540, 1.032, 2.690, 0.75, 0.80, False),
        (0.532, 0.940, 2.800, 0.20, 0.50, False),
        (0.528, 0.840, 2.900, 0.00, 0.25, False),

        # --- Tier 4: Upper bowl (v in 3.0 -> 4.0) ---
        (0.370, 0.840, 3.000, 0.00, 0.25, False),
        (0.368, 1.010, 3.120, 0.35, 0.65, False),
        (0.378, 1.185, 3.230, 0.70, 0.80, False),
        (0.400, 1.290, 3.310, 0.90, 0.85, False),
        (0.400, 1.330, 3.380, 1.00, 0.90, False),
        (0.360, 1.342, 3.490, 0.95, 0.85, False),
        (0.320, 1.332, 3.600, 0.85, 0.80, False),
        (0.308, 1.305, 3.690, 0.65, 0.70, False),
        (0.302, 1.230, 3.800, 0.15, 0.45, False),
        (0.298, 1.160, 3.900, 0.00, 0.20, False),

        # --- Central Spout Pedestal (v in 4.0 -> 5.0) ---
        (0.160, 1.160, 4.000, 0.00, 0.20, False),
        (0.132, 1.270, 4.140, 0.15, 0.35, False),
        (0.088, 1.380, 4.280, 0.20, 0.40, False),
        (0.085, 1.470, 4.400, 0.20, 0.40, False),
        (0.125, 1.560, 4.520, 0.35, 0.45, False),
        (0.152, 1.625, 4.620, 0.45, 0.50, False),
        (0.132, 1.660, 4.720, 0.35, 0.45, False),
        (0.085, 1.655, 4.820, 0.15, 0.30, False),
        (0.068, 1.580, 4.920, 0.00, 0.10, False),
    ]

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for r_base, z_base, v_coord, gw, bw, lock_z in profile:
        ring = []
        for i in range(RADIAL_SEGS):
            theta = (2.0 * math.pi * i) / RADIAL_SEGS
            ct, st = math.cos(theta), math.sin(theta)
            p_sample = Vector((r_base * ct, r_base * st, z_base))

            n_macro = fbm_3d(p_sample * 1.5 + Vector((2.3, 6.1, 1.4)), octaves=3)
            n_ridge = ridged_3d(p_sample * 3.0 + Vector((4.8, 1.2, 5.7)), octaves=3) - 0.5
            n_fine = fbm_3d(p_sample * 6.5 + Vector((8.2, 3.9, 0.7)), octaves=3)

            radial_bump = bw * (0.011 * n_macro + 0.008 * n_ridge + 0.005 * n_fine)
            vert_bump = 0.0 if lock_z else bw * (0.009 * n_macro + 0.006 * n_ridge + 0.004 * n_fine)

            # Radial crack indentations aligned with texture CRACK_ANGLES
            crack_indent = 0.0
            if gw > 0.0:
                wobble = 0.020 * fbm_3d(p_sample * 3.2 + Vector((0.0, 0.0, 2.7)), octaves=3)
                slant = ((v_coord % 1.0) - 0.5) * 0.035
                for idx, ang in enumerate(CRACK_ANGLES):
                    d = abs(angular_dist(theta, ang) + slant * math.sin(idx * 2.1) + wobble * (0.65 + 0.35 * math.sin(idx * 1.7)))
                    width = 0.012 + 0.004 * math.sin(idx * 2.9)
                    c = math.exp(-((d / width) ** 2))
                    if c > crack_indent:
                        crack_indent = c

            r = max(0.03, r_base + radial_bump - gw * 0.011 * crack_indent)
            z = 0.0 if lock_z else max(0.005, z_base + vert_bump - gw * 0.014 * crack_indent)
            ring.append(bm.verts.new((r * ct, r * st, z)))
        rings.append(ring)
        ring_vs.append(v_coord)

    link_ring_quads(bm, uv_layer, rings, ring_vs, RADIAL_SEGS)

    # Cap spout socket center (top) and bottom underside base cleanly
    v_top_center = bm.verts.new((0.0, 0.0, 1.580))
    top_ring = rings[-1]
    for i in range(RADIAL_SEGS):
        i_next = (i + 1) % RADIAL_SEGS
        u0 = i / RADIAL_SEGS
        u1 = (i + 1) / RADIAL_SEGS
        f = bm.faces.new((top_ring[i], top_ring[i_next], v_top_center))
        for loop, uv in zip(f.loops, ((u0, 4.92), (u1, 4.92), ((u0 + u1) * 0.5, 5.0))):
            loop[uv_layer].uv = uv

    v_bot_center = bm.verts.new((0.0, 0.0, 0.000))
    bot_ring = rings[0]
    for i in range(RADIAL_SEGS):
        i_next = (i + 1) % RADIAL_SEGS
        u0 = i / RADIAL_SEGS
        u1 = (i + 1) / RADIAL_SEGS
        f = bm.faces.new((bot_ring[i_next], bot_ring[i], v_bot_center))
        for loop, uv in zip(f.loops, ((u1, 0.0), (u0, 0.0), ((u0 + u1) * 0.5, 0.0))):
            loop[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("WaterFountain_Stone_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("WaterFountain_Stone", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def add_water_annulus(bm, uv_layer, z_base, r_in, r_out, radial_segs=96, radial_rings=12):
    rings = []
    ring_vs = []
    for j in range(radial_rings):
        t = j / (radial_rings - 1)
        r = r_in + (r_out - r_in) * t
        edge_fade = math.sin(t * math.pi)
        ring = []
        for i in range(radial_segs):
            theta = (2.0 * math.pi * i) / radial_segs
            ct, st = math.cos(theta), math.sin(theta)
            p_sample = Vector((r * ct * 2.8, r * st * 2.8, z_base * 3.0))
            rip = fbm_3d(p_sample, octaves=3)
            concentric = math.sin(t * math.pi * 5.0 + rip * 2.0)
            dz = edge_fade * (0.004 * concentric + 0.004 * rip)
            ring.append(bm.verts.new((r * ct, r * st, z_base + dz)))
        rings.append(ring)
        ring_vs.append(t)

    link_ring_quads(bm, uv_layer, rings, ring_vs, radial_segs)


def build_water(parent, mat):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    # All 4 recessed water pools combined cleanly into one mesh
    pools = [
        (0.280, 0.840, 1.690, 14),  # Tier 1 wide moat
        (0.630, 0.560, 0.840, 10),  # Tier 2 pool
        (0.960, 0.320, 0.560, 8),   # Tier 3 pool
        (1.260, 0.120, 0.330, 8),   # Tier 4 top pool
    ]
    for z_b, r_i, r_o, n_rings in pools:
        add_water_annulus(bm, uv_layer, z_b, r_i, r_o, radial_segs=RADIAL_SEGS, radial_rings=n_rings)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("WaterFountain_Water_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("WaterFountain_Water", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def build_nozzle(parent, mat):
    # Aged brass spout collar seated inside top stone crown (r_in=0.030, r_out=0.055, Z in [1.58, 1.69])
    profile = [
        (0.030, 1.580, 0.00),
        (0.055, 1.580, 0.15),
        (0.055, 1.665, 0.45),
        (0.048, 1.690, 0.60),
        (0.034, 1.690, 0.72),
        (0.030, 1.665, 0.82),
        (0.030, 1.580, 1.00),
    ]

    segs = 36
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    ring_vs = []
    for r, z, v_coord in profile[:-1]:
        ring = []
        for i in range(segs):
            theta = (2.0 * math.pi * i) / segs
            ring.append(bm.verts.new((r * math.cos(theta), r * math.sin(theta), z)))
        rings.append(ring)
        ring_vs.append(v_coord)
    rings.append(rings[0])
    ring_vs.append(1.0)

    link_ring_quads(bm, uv_layer, rings, ring_vs, segs)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("WaterFountain_Nozzle_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)

    obj = bpy.data.objects.new("WaterFountain_Nozzle", mesh)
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
    bg.inputs["Color"].default_value = (0.14, 0.17, 0.16, 1.0)
    bg.inputs["Strength"].default_value = 0.55

    rig_col = bpy.data.collections.new("Preview_Rig")
    scene.collection.children.link(rig_col)

    key_data = bpy.data.lights.new("KeySun", type="SUN")
    key_data.energy = 2.8
    key_data.color = (1.0, 0.96, 0.90)
    key_obj = bpy.data.objects.new("KeySun", key_data)
    rig_col.objects.link(key_obj)
    key_obj.location = Vector((-3.5, -4.2, 5.5))
    key_obj.rotation_euler = (Vector((0.0, 0.0, 0.5)) - key_obj.location).to_track_quat("-Z", "Y").to_euler()

    fill_data = bpy.data.lights.new("FillSun", type="SUN")
    fill_data.energy = 0.95
    fill_data.color = (0.76, 0.86, 1.0)
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    rig_col.objects.link(fill_obj)
    fill_obj.location = Vector((4.2, 3.0, 3.5))
    fill_obj.rotation_euler = (Vector((0.0, 0.0, 0.5)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 38.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    rig_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def render_preview_sheet():
    scene, cam_obj = setup_preview_rig()

    views = [
        (-36.0, 46.0, 5.40, 0.72),   # Top-Left: elevated hero view matching reference
        (48.0, 22.0, 5.45, 0.78),    # Top-Right: RPG 3/4 view
        (0.0, 8.0, 5.50, 0.78),      # Bottom-Left: side elevation
        (0.0, 82.0, 5.80, 0.40),     # Bottom-Right: top-down concentric check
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

    root = bpy.data.objects.new("Water_Fountain", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.35
    bpy.context.scene.collection.objects.link(root)

    mat_stone = create_pbr_material(
        "Mat_WaterFountain_Stone",
        "water_fountain_stone_albedo.png",
        "water_fountain_stone_normal.png",
        "water_fountain_stone_roughness.png",
        normal_strength=1.35,
        metallic=0.0,
        specular_ior_level=0.28,
    )
    mat_water = create_pbr_material(
        "Mat_WaterFountain_Water",
        "water_fountain_water_albedo.png",
        "water_fountain_water_normal.png",
        "water_fountain_water_roughness.png",
        normal_strength=1.20,
        metallic=0.0,
        specular_ior_level=0.72,
    )
    mat_nozzle = create_pbr_material(
        "Mat_WaterFountain_Nozzle",
        "water_fountain_nozzle_albedo.png",
        "water_fountain_nozzle_normal.png",
        "water_fountain_nozzle_roughness.png",
        normal_strength=0.85,
        metallic=0.78,
        specular_ior_level=0.55,
    )

    stone = build_stone(root, mat_stone)
    water = build_water(root, mat_water)
    nozzle = build_nozzle(root, mat_nozzle)

    children = [stone, water, nozzle]
    print("Built Water_Fountain hierarchy:")
    print_mesh_stats(children)

    export_glb([root] + children)

    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("Saved packed blend:", OUT_BLEND, f"({os.path.getsize(OUT_BLEND)} bytes)")

    render_preview_sheet()


if __name__ == "__main__":
    main()
