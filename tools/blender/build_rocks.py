"""Build 12 geologically sculpted RPG rocks in headless Blender 5.2 LTS.

Matches all silhouettes and mineral palettes from the user's rock reference sheet:
  1. rock_boulder_sandstone — giant broad faceted pale-ochre sandstone boulder
  2. rock_boulder_amethyst  — giant angular lavender-violet crystal/amethyst boulder
  3. rock_boulder_granite   — giant twin-lobed weathered mauve-tan granite w/ deep cleft
  4. rock_medium_brown      — medium domed bronze-brown boulder
  5. rock_slab_moss         — tall slender vertical mossy standing slab / monolith
  6. rock_ridge_dark_moss   — low elongated jagged dark mossy horizontal outcrop
  7. rock_slate_violet      — flattened stratified violet-purple shale/slate outcrop
  8. rock_slate_ochre       — flattened stratified golden-ochre sandstone slab
  9. rock_cobble_slate      — compact faceted dark blue-grey basalt/slate stone
 10. rock_cobble_iron       — knobby faceted reddish-copper iron-ore stone
 11. rock_cobble_moss       — compact rounded-faceted woodland mossy stone
 12. rock_chunk_crystal     — sharp crystalline violet amethyst ore chunk

Outputs:
- assets/models/environment/rock_*.glb (exported individually at origin, Y-up, COLOR_0 AO)
- art/blender/rocks_pack.blend (3x4 gallery with textures packed)
- art/previews/rocks_pack_preview.png (labeled 3x4 Cycles contact sheet)
"""

import math
import os
import random
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX_DIR = os.path.join(REPO_ROOT, "assets", "textures", "rocks")
OUT_GLB_DIR = os.path.join(REPO_ROOT, "assets", "models", "environment")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "rocks_pack.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "rocks_pack_preview.png")
TMP_TILE = "/tmp/rock_preview_tile.png"


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name):
    if name in bpy.data.collections:
        return bpy.data.collections[name]
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def load_image(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_rock_material(mat_name, tex_prefix, normal_strength=1.05, specular=0.45):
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
        bsdf.inputs["Specular IOR Level"].default_value = specular
    mat.use_backface_culling = True
    return mat


# ---------------------------------------------------------------------------
# Geological Procedural Sculpting Helpers
# ---------------------------------------------------------------------------

def _hash3(x, y, z, seed):
    return math.sin(x * 12.9898 + y * 78.233 + z * 37.719 + seed * 17.31) * 43758.5453


def _trig_ridged(p, freq, seed):
    """Smooth deterministic ridged 3D turbulence without extra dependencies."""
    x, y, z = p.x * freq, p.y * freq, p.z * freq
    a = math.sin(x * 1.13 + seed * 0.7) * math.cos(y * 1.37 - seed * 0.5) * math.sin(z * 0.91 + 1.2)
    b = math.cos(x * 2.17 - z * 1.71 + seed * 1.3) * math.sin(y * 1.89 + x * 0.83)
    c = math.sin(z * 2.93 + y * 1.53 - seed * 2.1) * 0.5
    v = (a * 0.50 + b * 0.35 + c * 0.15)
    return 1.0 - abs(v) * 1.65


def _build_fracture_planes(rng, count, dist_range, upper_bias=0.0):
    planes = []
    for _ in range(count):
        n = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1) + upper_bias)).normalized()
        d = rng.uniform(dist_range[0], dist_range[1])
        planes.append((n, d))
    return planes


def _soft_clip(val, limit, k=0.08):
    """Smooth minimum so fracture-plane bevels look naturally chipped instead of razor-flat."""
    h = max(k - abs(val - limit), 0.0) / k
    return min(val, limit) - h * h * k * 0.25


def _box_project_uvs(bm, uv_layer, scale=0.65):
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for lp in f.loops:
            co = lp.vert.co
            if az >= ax and az >= ay:
                lp[uv_layer].uv = (co.x * scale, co.y * scale)
            elif ax >= ay:
                lp[uv_layer].uv = (co.y * scale, co.z * scale)
            else:
                lp[uv_layer].uv = (co.x * scale, co.z * scale)


def _bake_cavity_ao(bm, max_h):
    """Bake discrete Laplacian curvature concavity + ground-contact AO into COLOR_0 (A=1.0)."""
    col_layer = bm.loops.layers.color.get("Color")
    if col_layer is None:
        col_layer = bm.loops.layers.color.new("Color")

    vert_ao = {}
    for v in bm.verts:
        neighbors = [e.other_vert(v).co for e in v.link_edges]
        if neighbors:
            avg = sum(neighbors, Vector((0.0, 0.0, 0.0))) / len(neighbors)
            # Positive dot => convex ridge (bright); negative => concave cleft/crevice (dark)
            curv = (v.co - avg).dot(v.normal)
        else:
            curv = 0.0
        ao_curv = 0.78 + max(-0.34, min(0.22, curv * 3.2))
        ground_ao = 0.62 + 0.38 * max(0.0, min(1.0, (v.co.z + 0.06) / max(0.25, max_h * 0.35)))
        up_ao = 0.86 + 0.14 * max(0.0, v.normal.z)
        val = max(0.42, min(1.0, ao_curv * ground_ao * up_ao))
        vert_ao[v] = val

    for f in bm.faces:
        for lp in f.loops:
            val = vert_ao[lp.vert]
            lp[col_layer] = (val, val, val, 1.0)


def build_rock(col, spec, mat):
    name = spec["name"]
    seed = spec["seed"]
    rng = random.Random(seed)
    sx, sy, sz = spec["scale"]
    subdiv = spec.get("subdiv", 3)
    n_planes = spec.get("planes", 14)
    plane_range = spec.get("plane_range", (0.58, 0.86))
    sharp = spec.get("sharp", 0.09)
    ridge_amp = spec.get("ridge_amp", 0.14)
    ridge_freq = spec.get("ridge_freq", 1.8)
    strata_amp = spec.get("strata_amp", 0.0)
    strata_freq = spec.get("strata_freq", 9.0)
    cleft = spec.get("cleft", False)
    monolith = spec.get("monolith", False)
    uv_scale = spec.get("uv_scale", 0.62)

    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)

    planes = _build_fracture_planes(rng, n_planes, plane_range, upper_bias=spec.get("upper_bias", 0.0))

    # Slight asymmetric tilt/warp matrix for organic non-primitive silhouette
    skew_x = rng.uniform(-0.14, 0.14)
    skew_y = rng.uniform(-0.14, 0.14)

    for v in bm.verts:
        p = v.co.copy()
        if monolith:
            # Taper slightly toward top like a standing weathered slab
            tz = max(0.0, (p.z + 1.0) * 0.5)
            taper = 1.0 - 0.28 * (tz ** 1.3)
            p.x *= taper
            p.y *= taper * 0.92

        # Carve chiseled geological fracture planes
        for pn, pd in planes:
            proj = p.dot(pn)
            if proj > pd - sharp:
                clipped = _soft_clip(proj, pd, k=sharp)
                p -= pn * (proj - clipped)

        # Optional deep diagonal central cleft (Ref #3 giant twin-lobed granite boulder!)
        if cleft:
            cleft_dist = abs(p.x * 0.86 - p.z * 0.44 + 0.06 + math.sin(p.y * 2.5) * 0.07)
            if p.y < 0.45 and cleft_dist < 0.34:
                depth = ((1.0 - cleft_dist / 0.34) ** 1.6) * 0.46 * max(0.0, 1.0 - (p.z - 0.35) * 0.85)
                p.y += depth * 0.78
                p.z -= depth * 0.22

        # Ridged rock detail displacement
        r1 = _trig_ridged(p, ridge_freq, seed)
        r2 = _trig_ridged(p, ridge_freq * 2.15, seed + 17)
        p += p.normalized() * ((r1 * 0.65 + r2 * 0.35) * ridge_amp)

        # Sedimentary horizontal strata ledges for shale/slate outcrops
        if strata_amp > 0.0:
            step = math.sin(p.z * strata_freq + r1 * 1.8) * strata_amp
            p.x += (p.x / max(0.2, math.hypot(p.x, p.y))) * step
            p.y += (p.y / max(0.2, math.hypot(p.x, p.y))) * step

        # Asymmetric skew + final world dimensions
        p.x += p.z * skew_x
        p.y += p.z * skew_y
        v.co = Vector((p.x * sx, p.y * sy, p.z * sz))

    # Seat base firmly at Z = -0.07m so rocks nest cleanly into terrain slopes
    min_z = min(v.co.z for v in bm.verts)
    max_z = max(v.co.z for v in bm.verts)
    height = max_z - min_z
    z_shift = -min_z - 0.07
    for v in bm.verts:
        v.co.z += z_shift
        if v.co.z < 0.05:
            # Flatten very bottom underside subtly for clean grounding
            v.co.z = max(-0.07, v.co.z * 0.45 - 0.02)

    bm.normal_update()
    uv_layer = bm.loops.layers.uv.verify()
    _box_project_uvs(bm, uv_layer, scale=uv_scale)
    _bake_cavity_ao(bm, max(height, 0.5))

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    mesh.materials.append(mat)
    # Crisp crystal facets get flat/weighted feel; weathered boulders use smooth normals w/ normal map
    use_smooth = not spec.get("flat_facets", False)
    mesh.polygons.foreach_set("use_smooth", [use_smooth] * len(mesh.polygons))
    if mesh.color_attributes:
        ca = mesh.color_attributes.get("Color") or mesh.color_attributes[0]
        mesh.color_attributes.active_color = ca
        mesh.color_attributes.render_color_index = list(mesh.color_attributes).index(ca)
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    col.objects.link(obj)
    tris = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    return obj, tris


ROCK_SPECS = [
    {"name": "rock_boulder_sandstone", "mat": "sandstone", "seed": 301, "scale": (1.38, 1.20, 1.06), "subdiv": 4, "planes": 16, "plane_range": (0.62, 0.88), "sharp": 0.08, "ridge_amp": 0.16, "uv_scale": 0.48},
    {"name": "rock_boulder_amethyst", "mat": "amethyst", "seed": 302, "scale": (1.24, 1.14, 1.26), "subdiv": 4, "planes": 20, "plane_range": (0.58, 0.85), "sharp": 0.035, "ridge_amp": 0.16, "uv_scale": 0.56},
    {"name": "rock_boulder_granite", "mat": "granite_mauve", "seed": 303, "scale": (1.44, 1.24, 1.18), "subdiv": 4, "planes": 16, "plane_range": (0.64, 0.90), "sharp": 0.08, "ridge_amp": 0.16, "cleft": True, "uv_scale": 0.46},
    {"name": "rock_medium_brown", "mat": "earth_brown", "seed": 304, "scale": (0.94, 0.88, 0.74), "subdiv": 3, "planes": 14, "plane_range": (0.62, 0.88), "sharp": 0.08, "ridge_amp": 0.16, "uv_scale": 0.68},
    {"name": "rock_slab_moss", "mat": "moss_olive", "seed": 305, "scale": (0.60, 0.44, 1.20), "subdiv": 3, "planes": 14, "plane_range": (0.58, 0.84), "sharp": 0.06, "ridge_amp": 0.17, "monolith": True, "uv_scale": 0.72},
    {"name": "rock_ridge_dark_moss", "mat": "moss_dark", "seed": 306, "scale": (1.26, 0.64, 0.58), "subdiv": 3, "planes": 16, "plane_range": (0.60, 0.86), "sharp": 0.06, "ridge_amp": 0.19, "uv_scale": 0.66},
    {"name": "rock_slate_violet", "mat": "amethyst", "seed": 307, "scale": (1.06, 0.70, 0.48), "subdiv": 3, "planes": 14, "plane_range": (0.62, 0.88), "sharp": 0.04, "ridge_amp": 0.11, "strata_amp": 0.045, "strata_freq": 7.5, "uv_scale": 0.72},
    {"name": "rock_slate_ochre", "mat": "sandstone", "seed": 308, "scale": (1.00, 0.66, 0.46), "subdiv": 3, "planes": 14, "plane_range": (0.62, 0.88), "sharp": 0.045, "ridge_amp": 0.11, "strata_amp": 0.050, "strata_freq": 7.8, "uv_scale": 0.72},
    {"name": "rock_cobble_slate", "mat": "slate_dark", "seed": 309, "scale": (0.54, 0.48, 0.42), "subdiv": 3, "planes": 14, "plane_range": (0.62, 0.86), "sharp": 0.05, "ridge_amp": 0.15, "uv_scale": 0.98},
    {"name": "rock_cobble_iron", "mat": "iron_rust", "seed": 310, "scale": (0.50, 0.48, 0.46), "subdiv": 3, "planes": 15, "plane_range": (0.60, 0.86), "sharp": 0.05, "ridge_amp": 0.17, "uv_scale": 1.02},
    {"name": "rock_cobble_moss", "mat": "moss_olive", "seed": 311, "scale": (0.54, 0.50, 0.44), "subdiv": 3, "planes": 13, "plane_range": (0.66, 0.90), "sharp": 0.08, "ridge_amp": 0.15, "uv_scale": 0.98},
    {"name": "rock_chunk_crystal", "mat": "amethyst", "seed": 312, "scale": (0.48, 0.46, 0.50), "subdiv": 3, "planes": 18, "plane_range": (0.54, 0.82), "sharp": 0.025, "ridge_amp": 0.14, "flat_facets": True, "uv_scale": 1.05},
]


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


def setup_preview_scene():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.max_bounces = 6
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.resolution_x = 512
    scene.render.resolution_y = 512
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("RockPreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.05, 0.06, 0.08, 1.0)
    bg.inputs["Strength"].default_value = 0.65

    rig = get_or_create_collection("Preview_Rig")
    key_d = bpy.data.lights.new("KeySun", type="SUN")
    key_d.energy = 2.9
    key_d.color = (1.0, 0.95, 0.86)
    key_o = bpy.data.objects.new("KeySun", key_d)
    rig.objects.link(key_o)
    key_o.rotation_euler = Euler((math.radians(46.0), math.radians(12.0), math.radians(-38.0)), "XYZ")

    fill_d = bpy.data.lights.new("FillSun", type="SUN")
    fill_d.energy = 0.85
    fill_d.color = (0.70, 0.82, 1.0)
    fill_o = bpy.data.objects.new("FillSun", fill_d)
    rig.objects.link(fill_o)
    fill_o.rotation_euler = Euler((math.radians(66.0), math.radians(-12.0), math.radians(145.0)), "XYZ")

    cam_d = bpy.data.cameras.new("PreviewCam")
    cam_d.lens = 50.0
    cam_o = bpy.data.objects.new("PreviewCam", cam_d)
    rig.objects.link(cam_o)
    scene.camera = cam_o
    return scene, cam_o, cam_d


def compute_bounds(obj):
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def render_preview_sheet(entries):
    scene, cam_o, cam_d = setup_preview_scene()
    cols, rows = 4, 3
    tw, th = 512, 512
    sheet = Image.new("RGB", (cols * tw, rows * th), (12, 15, 20))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 18)
        font_sm = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14)
    except Exception:
        font = ImageFont.load_default()
        font_sm = font

    all_objs = [e[0] for e in entries]
    for o in all_objs:
        o.hide_render = True

    vfov = 2.0 * math.atan(cam_d.sensor_height / (2.0 * cam_d.lens))
    for i, (obj, tris) in enumerate(entries):
        obj.hide_render = False
        mn, mx = compute_bounds(obj)
        sz = mx - mn
        center = (mn + mx) * 0.5
        radius = max(sz.x, sz.y, sz.z) * 0.55
        dist = radius / math.tan(vfov * 0.5) * 1.48

        az = math.radians(-24.0)
        el = math.radians(18.0)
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
        ox, oy = (i % cols) * tw, (i // cols) * th
        sheet.paste(tile, (ox, oy))
        draw.rectangle([ox + 8, oy + 8, ox + tw - 8, oy + 58], fill=(10, 14, 19))
        draw.text((ox + 16, oy + 12), f"{i + 1}. {obj.name}", fill=(242, 246, 250), font=font)
        draw.text(
            (ox + 16, oy + 36),
            f"{sz.x:.1f}x{sz.y:.1f}x{sz.z:.1f}m  |  {tris} tris",
            fill=(185, 200, 165), font=font_sm,
        )
        obj.hide_render = True
        print(f"  [preview] {i + 1}/12 {obj.name}: {sz.x:.2f}x{sz.y:.2f}x{sz.z:.2f}m, {tris} tris")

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
        "sandstone": make_rock_material("Mat_Env_Rock_Sandstone", "rock_sandstone", normal_strength=1.10, specular=0.35),
        "amethyst": make_rock_material("Mat_Env_Rock_Amethyst", "rock_amethyst", normal_strength=1.15, specular=0.68),
        "granite_mauve": make_rock_material("Mat_Env_Rock_GraniteMauve", "rock_granite_mauve", normal_strength=1.12, specular=0.38),
        "earth_brown": make_rock_material("Mat_Env_Rock_EarthBrown", "rock_earth_brown", normal_strength=1.15, specular=0.42),
        "moss_olive": make_rock_material("Mat_Env_Rock_MossOlive", "rock_moss_olive", normal_strength=1.08, specular=0.32),
        "moss_dark": make_rock_material("Mat_Env_Rock_MossDark", "rock_moss_dark", normal_strength=1.15, specular=0.46),
        "slate_dark": make_rock_material("Mat_Env_Rock_SlateDark", "rock_slate_dark", normal_strength=1.10, specular=0.48),
        "iron_rust": make_rock_material("Mat_Env_Rock_IronRust", "rock_iron_rust", normal_strength=1.15, specular=0.44),
    }

    print("Building and exporting 12 geological rocks...")
    entries = []
    for idx, spec in enumerate(ROCK_SPECS):
        col = get_or_create_collection(f"{idx + 1:02d}_{spec['name']}")
        obj, tris = build_rock(col, spec, mats[spec["mat"]])
        obj.location = Vector((0.0, 0.0, 0.0))
        bpy.context.view_layer.update()
        export_glb(obj)
        entries.append((obj, tris))

    # Arrange neat 4x3 gallery inside rocks_pack.blend
    for i, (obj, _tris) in enumerate(entries):
        obj.location = Vector(((i % 4 - 1.5) * 3.8, (1.0 - (i // 4)) * 3.8, 0.0))
    bpy.context.view_layer.update()

    render_preview_sheet(entries)

    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print(f"Saved packed blend: {OUT_BLEND} ({os.path.getsize(OUT_BLEND) / (1024 * 1024):.2f} MB)")


if __name__ == "__main__":
    main()
