"""Build the 3D sculpted Majora-style Sun in headless Blender and export to Godot glTF (.glb)."""

import math
import os
import bmesh
import bpy
from mathutils import Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT_DIR = REPO_ROOT
TEX_DIR = os.path.join(GODOT_DIR, "assets", "textures")
OUT_GLB = os.path.join(GODOT_DIR, "assets", "models", "environment", "majora_sun.glb")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "majora_sun.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "majora_sun_preview.png")


def smoothstep(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load_image(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def sample_height_bilinear(pixels_flat, width, height, u, v):
    """Sample single-channel height from Blender image pixels (bottom-left origin, RGBA float)."""
    u_c = max(0.0, min(1.0, u))
    v_c = max(0.0, min(1.0, v))
    fx = u_c * (width - 1)
    fy = v_c * (height - 1)
    x0 = int(math.floor(fx))
    y0 = int(math.floor(fy))
    x1 = min(width - 1, x0 + 1)
    y1 = min(height - 1, y0 + 1)
    tx = fx - x0
    ty = fy - y0

    h00 = pixels_flat[(y0 * width + x0) * 4]
    h10 = pixels_flat[(y0 * width + x1) * 4]
    h01 = pixels_flat[(y1 * width + x0) * 4]
    h11 = pixels_flat[(y1 * width + x1) * 4]

    top = h00 * (1.0 - tx) + h10 * tx
    bot = h01 * (1.0 - tx) + h11 * tx
    return top * (1.0 - ty) + bot * ty


def create_core_material():
    mat = bpy.data.materials.new(name="Mat_MajoraSun_Core")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "TEX_COORD"):
            nt.nodes.remove(n)

    img_alb = load_image("majora_sun_face_albedo.png", "sRGB")
    img_nrm = load_image("majora_sun_face_normal.png", "Non-Color")
    img_emi = load_image("majora_sun_face_emission.png", "sRGB")

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = img_alb
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = img_nrm
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = 1.25
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    tex_emi = nt.nodes.new("ShaderNodeTexImage")
    tex_emi.image = img_emi
    if "Emission Color" in bsdf.inputs:
        nt.links.new(tex_emi.outputs["Color"], bsdf.inputs["Emission Color"])
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 0.45

    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.55

    return mat


def create_rays_material():
    mat = bpy.data.materials.new(name="Mat_MajoraSun_Rays")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    bsdf.inputs["Base Color"].default_value = (1.0, 0.62, 0.12, 1.0)
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.35
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.52, 0.08, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 1.25

    return mat


def azimuthal_uv(normal):
    """Map unit sphere normal (face toward -Y, +Z up, +X right) to seamless [0,1]^2 UV."""
    nx, ny, nz = normal.x, normal.y, normal.z
    angle = math.acos(max(-1.0, min(1.0, -ny)))
    half_pi = math.pi * 0.5

    if angle <= half_pi:
        r = 0.47 * (angle / half_pi)
    else:
        r = 0.47 - 0.04 * ((angle - half_pi) / half_pi)

    p_len = math.sqrt(nx * nx + nz * nz)
    if p_len < 1e-6:
        return 0.5, 0.5

    u = 0.5 + r * (nx / p_len)
    v = 0.5 + r * (nz / p_len)
    return u, v


def build_sun_core(mat_core):
    """Create subdivision-5 icosphere with azimuthal UVs and sculpted facial relief."""
    img_height = load_image("majora_sun_face_height.png", "Non-Color")
    w, h_px = img_height.size[0], img_height.size[1]
    pixels = list(img_height.pixels)

    mesh = bpy.data.meshes.new("Sun_Core_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=5, radius=1.0)
    uv_layer = bm.loops.layers.uv.verify()

    # Assign per-loop UVs first, then radially displace vertices by heightmap.
    vert_uvs = {}
    for v in bm.verts:
        n = v.co.normalized()
        vert_uvs[v] = azimuthal_uv(n)

    for face in bm.faces:
        face.smooth = True
        for loop in face.loops:
            loop[uv_layer].uv = vert_uvs[loop.vert]

    for v in bm.verts:
        n = v.co.normalized()
        u, v_coord = vert_uvs[v]
        # Blender image pixels are bottom-left origin, matching UV (u, v).
        h_val = sample_height_bilinear(pixels, w, h_px, u, v_coord)
        front_weight = 0.25 + 0.75 * smoothstep(0.0, 0.4, -n.y)
        disp = (h_val - 0.5) * 0.18 * front_weight
        v.co = n * (1.0 + disp)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("Sun_Core", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat_core)
    return obj


def build_ray_ring(
    name,
    count,
    r_inner,
    r_outer,
    y_offset,
    angle_offset,
    base_half_width,
    base_depth,
    wave_amp,
    mat_rays,
):
    """Build a ring of 3D sculpted curved diamond-section solar flame blades in Blender X-Z."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    segments = 6
    for i in range(count):
        theta = angle_offset + (2.0 * math.pi * i) / count
        radial = Vector((math.cos(theta), 0.0, math.sin(theta)))
        tangent = Vector((-math.sin(theta), 0.0, math.cos(theta)))
        forward_y = Vector((0.0, 1.0, 0.0))

        # Alternating wave polarity gives organic dancing solar flames.
        wave_sign = 1.0 if (i % 2 == 0) else -1.0
        rings = []

        for s in range(segments):
            t = s / float(segments)
            r = r_inner + (r_outer - r_inner) * t
            taper = math.pow(1.0 - t, 0.85)
            hw = base_half_width * taper
            hd = base_depth * taper
            swirl = wave_sign * wave_amp * math.sin(t * math.pi * 1.35) * (0.25 + 0.75 * t)

            center = radial * r + tangent * swirl + Vector((0.0, y_offset, 0.0))
            v_front = bm.verts.new(center - forward_y * hd)
            v_right = bm.verts.new(center + tangent * hw)
            v_back = bm.verts.new(center + forward_y * hd)
            v_left = bm.verts.new(center - tangent * hw)
            rings.append((t, [v_front, v_right, v_back, v_left]))

        tip_swirl = wave_sign * wave_amp * math.sin(math.pi * 1.35)
        tip_pos = radial * r_outer + tangent * tip_swirl + Vector((0.0, y_offset, 0.0))
        v_tip = bm.verts.new(tip_pos)

        # Connect quad strips along segments.
        for s in range(len(rings) - 1):
            t0, r0 = rings[s]
            t1, r1 = rings[s + 1]
            for k in range(4):
                kn = (k + 1) % 4
                face = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
                face.smooth = True
                uvs = [(k * 0.25, t0), ((k + 1) * 0.25, t0), ((k + 1) * 0.25, t1), (k * 0.25, t1)]
                for loop, uv in zip(face.loops, uvs):
                    loop[uv_layer].uv = uv

        # Cap root face at r_inner.
        _, root_ring = rings[0]
        root_face = bm.faces.new((root_ring[3], root_ring[2], root_ring[1], root_ring[0]))
        root_face.smooth = True
        for loop in root_face.loops:
            loop[uv_layer].uv = (0.5, 0.0)

        # Converge final ring to sharp flame tip.
        t_last, last_ring = rings[-1]
        for k in range(4):
            kn = (k + 1) % 4
            tri = bm.faces.new((last_ring[k], last_ring[kn], v_tip))
            tri.smooth = True
            uvs = [(k * 0.25, t_last), ((k + 1) * 0.25, t_last), ((k + 0.5) * 0.25, 1.0)]
            for loop, uv in zip(tri.loops, uvs):
                loop[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat_rays)
    return obj


def setup_preview_render():
    scene = bpy.context.scene
    for engine in ("CYCLES", "BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue

    if scene.render.engine == "CYCLES":
        scene.cycles.device = "CPU"
        scene.cycles.samples = 16

    scene.render.resolution_x = 512
    scene.render.resolution_y = 512
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    os.makedirs(os.path.dirname(OUT_PREVIEW), exist_ok=True)
    scene.render.filepath = OUT_PREVIEW

    world = bpy.data.worlds.new("PreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.04, 0.06, 0.12, 1.0)
    bg.inputs["Strength"].default_value = 0.4

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = Vector((0.0, -4.2, 0.0))
    direction = Vector((0.0, 0.0, 0.0)) - cam_obj.location
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    light_data = bpy.data.lights.new("WarmKeyLight", type="SUN")
    light_data.energy = 3.2
    light_data.color = (1.0, 0.88, 0.68)
    light_obj = bpy.data.objects.new("WarmKeyLight", light_data)
    scene.collection.objects.link(light_obj)
    light_obj.location = Vector((2.5, -4.0, 3.0))
    light_dir = Vector((0.0, 0.0, 0.0)) - light_obj.location
    light_obj.rotation_euler = light_dir.to_track_quat("-Z", "Y").to_euler()

    bpy.ops.render.render(write_still=True)


def main():
    clear_scene()
    mat_core = create_core_material()
    mat_rays = create_rays_material()

    core = build_sun_core(mat_core)
    rays_inner = build_ray_ring(
        name="Sun_Rays_Inner",
        count=12,
        r_inner=0.90,
        r_outer=1.48,
        y_offset=0.08,
        angle_offset=0.0,
        base_half_width=0.145,
        base_depth=0.065,
        wave_amp=0.095,
        mat_rays=mat_rays,
    )
    rays_outer = build_ray_ring(
        name="Sun_Rays_Outer",
        count=12,
        r_inner=0.92,
        r_outer=1.32,
        y_offset=0.18,
        angle_offset=math.pi / 12.0,
        base_half_width=0.105,
        base_depth=0.050,
        wave_amp=-0.065,
        mat_rays=mat_rays,
    )

    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (core, rays_inner, rays_outer):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = core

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
    )
    print("Exported glTF:", OUT_GLB)

    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("Saved blend:", OUT_BLEND)

    setup_preview_render()
    print("Rendered preview:", OUT_PREVIEW)


if __name__ == "__main__":
    main()
