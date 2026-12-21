"""Build a stylized, rigged, animated rock-dove pigeon in headless Blender 5.2 LTS.

Matches the smooth organic-sculpted + painted-PBR character style of modular_knight.blend:
- Facing -Y, +X is bird's left, +Z is up, feet rest on Z = 0.0
- Rigged with 13-bone Pigeon_Armature and clean per-part vertex weights
- 7 NLA-pushed animations: Idle, Walk, Peck, Takeoff, Fly, Glide, Perch
- Exports GLB to test/assets/models/characters/pigeon.glb
- Saves packed pigeon.blend and renders 4-tile verification sheet pigeon_preview.png
"""

import math
import os
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT_DIR = REPO_ROOT
TEX_DIR = os.path.join(GODOT_DIR, "assets", "textures")
OUT_GLB = os.path.join(GODOT_DIR, "assets", "models", "characters", "pigeon.glb")
OUT_BLEND = os.path.join(REPO_ROOT, "art", "blender", "pigeon.blend")
OUT_PREVIEW = os.path.join(REPO_ROOT, "art", "previews", "pigeon_preview.png")
TMP_RENDER = "/tmp/pigeon_angle_tmp.png"

BONE_SPECS = {
    "Root": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.05), None, False),
    "Body": ((0.0, 0.010, 0.125), (0.0, -0.060, 0.165), "Root", True),
    "Neck": ((0.0, -0.060, 0.165), (0.0, -0.085, 0.220), "Body", True),
    "Head": ((0.0, -0.085, 0.220), (0.0, -0.125, 0.250), "Neck", True),
    "Tail": ((0.0, 0.060, 0.115), (0.0, 0.195, 0.075), "Body", True),
    "WingUpper.L": ((0.048, -0.015, 0.155), (0.175, 0.005, 0.160), "Body", True),
    "WingOuter.L": ((0.175, 0.005, 0.160), (0.330, 0.032, 0.155), "WingUpper.L", True),
    "WingUpper.R": ((-0.048, -0.015, 0.155), (-0.175, 0.005, 0.160), "Body", True),
    "WingOuter.R": ((-0.175, 0.005, 0.160), (-0.330, 0.032, 0.155), "WingUpper.R", True),
    "Leg.L": ((0.028, 0.005, 0.095), (0.028, 0.012, 0.012), "Body", True),
    "Foot.L": ((0.028, 0.012, 0.012), (0.028, -0.032, 0.006), "Leg.L", True),
    "Leg.R": ((-0.028, 0.005, 0.095), (-0.028, 0.012, 0.012), "Body", True),
    "Foot.R": ((-0.028, 0.012, 0.012), (-0.028, -0.032, 0.006), "Leg.R", True),
}


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name, parent=None):
    if name in bpy.data.collections:
        return bpy.data.collections[name]
    col = bpy.data.collections.new(name)
    target = parent if parent is not None else bpy.context.scene.collection
    target.children.link(col)
    return col


def link_exclusively(obj, collection):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    collection.objects.link(obj)


def set_smooth(obj_or_mesh):
    mesh = obj_or_mesh.data if isinstance(obj_or_mesh, bpy.types.Object) else obj_or_mesh
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()
    if isinstance(obj_or_mesh, bpy.types.Object):
        prev = bpy.context.view_layer.objects.active
        bpy.ops.object.select_all(action="DESELECT")
        obj_or_mesh.select_set(True)
        bpy.context.view_layer.objects.active = obj_or_mesh
        try:
            bpy.ops.object.shade_smooth()
        except Exception:
            pass
        if prev is not None:
            bpy.context.view_layer.objects.active = prev


def add_spherical_uvs(mesh, center=(0.0, -0.02, 0.15), scale=1.6):
    """Generate continuous seam-minimized spherical UVs for organic metaball meshes."""
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    cx, cy, cz = center
    for face in bm.faces:
        for loop in face.loops:
            v = loop.vert.co
            dx, dy, dz = v.x - cx, v.y - cy, v.z - cz
            u = (math.atan2(dx, -dy) / (2.0 * math.pi) + 0.5) * scale
            v_uv = (dz * 3.8 + 0.5)
            loop[uv_layer].uv = (u, v_uv)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def rot_xyz(rx_deg, ry_deg, rz_deg):
    return Euler((math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)), "XYZ").to_matrix()


def load_image(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def create_textured_pbr_material(
    name,
    tex_prefix,
    normal_strength=0.9,
    metallic=0.0,
    specular=0.42,
):
    mat = bpy.data.materials.new(name=name)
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

    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    return mat


def create_solid_pbr_material(name, base_color, roughness=0.4, metallic=0.0, specular=0.5):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    return mat


def create_materials():
    return {
        "body": create_textured_pbr_material("Mat_Pigeon_Body", "pigeon_body", normal_strength=0.75, specular=0.36),
        "neck": create_textured_pbr_material(
            "Mat_Pigeon_Neck", "pigeon_neck", normal_strength=0.85, metallic=0.18, specular=0.68
        ),
        "wing": create_textured_pbr_material("Mat_Pigeon_Wing", "pigeon_wing", normal_strength=0.95, specular=0.38),
        "tail": create_textured_pbr_material("Mat_Pigeon_Tail", "pigeon_tail", normal_strength=0.90, specular=0.36),
        "feet": create_textured_pbr_material("Mat_Pigeon_Feet", "pigeon_feet", normal_strength=0.95, specular=0.45),
        "beak": create_solid_pbr_material("Mat_Pigeon_Beak", (0.14, 0.14, 0.16), roughness=0.36, specular=0.52),
        "cere": create_solid_pbr_material("Mat_Pigeon_Cere", (0.86, 0.78, 0.76), roughness=0.48, specular=0.38),
        "eye_iris": create_solid_pbr_material("Mat_Pigeon_Eye_Iris", (0.92, 0.48, 0.06), roughness=0.14, specular=0.85),
        "eye_pupil": create_solid_pbr_material("Mat_Pigeon_Eye_Pupil", (0.015, 0.015, 0.018), roughness=0.05, specular=0.95),
    }


def add_ellipsoid_to_meta(mb, co, size, rot_deg=(0.0, 0.0, 0.0), stiffness=2.0):
    el = mb.elements.new(type="ELLIPSOID")
    el.co = Vector(co)
    el.size_x, el.size_y, el.size_z = size
    el.stiffness = stiffness
    el.rotation = Euler([math.radians(a) for a in rot_deg], "XYZ").to_quaternion()
    return el


def add_box_uvs(mesh, scale=4.0):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def create_armature(col):
    arm_data = bpy.data.armatures.new("Pigeon_Armature_Data")
    arm_data.display_type = "OCTAHEDRAL"
    arm_obj = bpy.data.objects.new("Pigeon_Armature", arm_data)
    link_exclusively(arm_obj, col)

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    edit_bones = arm_data.edit_bones
    for name, (head, tail, parent_name, use_deform) in BONE_SPECS.items():
        bone = edit_bones.new(name)
        bone.head = Vector(head)
        bone.tail = Vector(tail)
        bone.use_deform = use_deform
        if parent_name is not None:
            bone.parent = edit_bones[parent_name]
            bone.use_connect = (Vector(head) - edit_bones[parent_name].tail).length < 1e-4

    bpy.ops.object.mode_set(mode="OBJECT")
    arm_obj.show_in_front = True
    return arm_obj


def build_pigeon_body(col, mats):
    """Build plump sculpted pigeon body/neck/head via metaballs + voxel remesh + smooth."""
    mb = bpy.data.metaballs.new("Pigeon_Body_Meta")
    mb.resolution = 0.0024
    mb.render_resolution = 0.0024
    mb.threshold = 0.6

    # Plump breast & chest protruding forward (-Y), tapering to rump (+Y)
    add_ellipsoid_to_meta(mb, (0.0, -0.042, 0.138), (0.056, 0.058, 0.054), (16.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, 0.002, 0.130), (0.060, 0.070, 0.054), (-8.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, 0.050, 0.116), (0.042, 0.052, 0.036), (-18.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, 0.078, 0.106), (0.028, 0.034, 0.022), (-16.0, 0.0, 0.0))

    # Graceful S-curved pigeon neck
    add_ellipsoid_to_meta(mb, (0.0, -0.068, 0.172), (0.040, 0.042, 0.042), (18.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, -0.082, 0.205), (0.034, 0.035, 0.038), (12.0, 0.0, 0.0))

    # Rounded head with subtle brow and cheek fullness
    add_ellipsoid_to_meta(mb, (0.0, -0.095, 0.242), (0.031, 0.036, 0.032), (8.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, -0.114, 0.240), (0.022, 0.022, 0.020), (10.0, 0.0, 0.0))

    # Subtle upper thigh blend pockets so legs join cleanly
    for s in (1.0, -1.0):
        add_ellipsoid_to_meta(mb, (s * 0.028, 0.005, 0.086), (0.022, 0.024, 0.024))

    meta_obj = bpy.data.objects.new("Pigeon_Body_MetaObj", mb)
    link_exclusively(meta_obj, col)

    bpy.context.view_layer.objects.active = meta_obj
    meta_obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    body_obj = bpy.context.view_layer.objects.active
    body_obj.name = "Pigeon_Body"
    body_obj.data.name = "Pigeon_Body_Mesh"

    remesh = body_obj.modifiers.new(name="Remesh", type="REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.0022
    remesh.use_smooth_shade = True

    smooth = body_obj.modifiers.new(name="Smooth", type="SMOOTH")
    smooth.factor = 0.55
    smooth.iterations = 6

    for mod_name in ("Remesh", "Smooth"):
        bpy.ops.object.modifier_apply(modifier=mod_name)

    mesh = body_obj.data
    mesh.materials.append(mats["body"])
    mesh.materials.append(mats["neck"])

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for face in bm.faces:
        c = face.calc_center_median()
        # Smooth angled iridescent collar band around the neck
        z_ring = c.z + 0.15 * c.y
        if 0.162 <= z_ring <= 0.204:
            face.material_index = 1
        else:
            face.material_index = 0
    bm.to_mesh(mesh)
    bm.free()

    add_spherical_uvs(mesh)
    set_smooth(body_obj)
    return body_obj


def build_beak_and_cere(col, mats):
    """Build tapered dark slate beak + pale fleshy cere at base."""
    bm = bmesh.new()

    # Stylized sturdy rock-dove beak along -Y
    beak_rings = [
        # (y, z_center, rx, rz_top, rz_bot)
        (-0.120, 0.238, 0.0135, 0.0105, 0.0080),
        (-0.134, 0.237, 0.0108, 0.0086, 0.0064),
        (-0.148, 0.235, 0.0074, 0.0062, 0.0044),
        (-0.159, 0.231, 0.0040, 0.0038, 0.0026),
        (-0.166, 0.227, 0.0014, 0.0014, 0.0011),
    ]
    segs = 14
    rings = []
    for y, zc, rx, rzt, rzb in beak_rings:
        ring = []
        for i in range(segs):
            ang = 2.0 * math.pi * (i / segs)
            ca, sa = math.cos(ang), math.sin(ang)
            rz = rzt if sa >= 0.0 else rzb
            ring.append(bm.verts.new((ca * rx, y, zc + sa * rz)))
        rings.append(ring)

    for r in range(len(rings) - 1):
        for i in range(segs):
            ni = (i + 1) % segs
            bm.faces.new((rings[r][i], rings[r][ni], rings[r + 1][ni], rings[r + 1][i]))
    bm.faces.new(reversed(rings[0]))
    tip = bm.verts.new((0.0, -0.168, 0.225))
    for i in range(segs):
        ni = (i + 1) % segs
        bm.faces.new((rings[-1][i], rings[-1][ni], tip))

    # Fleshy pale cere pillow on upper beak base
    cere_res = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    for v in cere_res["verts"]:
        v.co.x *= 0.0135
        v.co.y *= 0.0105
        v.co.z *= 0.0078
        v.co += Vector((0.0, -0.130, 0.246))

    cere_verts = set(cere_res["verts"])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.material_index = 1 if all(v in cere_verts for v in f.verts) else 0

    mesh = bpy.data.meshes.new("Pigeon_Beak_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["beak"])
    mesh.materials.append(mats["cere"])
    add_box_uvs(mesh, scale=8.0)

    obj = bpy.data.objects.new("Pigeon_Beak", mesh)
    link_exclusively(obj, col)
    set_smooth(obj)
    return obj


def build_eyes(col, mats):
    """Build bright amber-orange iris + glossy dark pupil eyes protruding slightly on sides of head."""
    bm = bmesh.new()
    pupil_verts = set()

    for s in (1.0, -1.0):
        # Outer amber iris sitting cleanly on the outer cheek/brow surface
        res_i = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=12, radius=0.0096)
        for v in res_i["verts"]:
            v.co.x *= 0.60
            v.co += Vector((s * 0.0295, -0.106, 0.249))

        # Slightly proud glossy black pupil centered on outer side of iris
        res_p = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=0.0062)
        for v in res_p["verts"]:
            v.co.x *= 0.55
            v.co += Vector((s * 0.0325, -0.1065, 0.249))
            pupil_verts.add(v)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.material_index = 1 if all(v in pupil_verts for v in f.verts) else 0

    mesh = bpy.data.meshes.new("Pigeon_Eyes_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["eye_iris"])
    mesh.materials.append(mats["eye_pupil"])

    obj = bpy.data.objects.new("Pigeon_Eyes", mesh)
    link_exclusively(obj, col)
    set_smooth(obj)
    return obj


def build_tail(col, mats):
    """Build layered fan of 7 sculpted tail feathers with clean lengthwise UVs."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    n_feathers = 7
    root_origin = Vector((0.0, 0.068, 0.112))
    length = 0.148
    pitch_down = math.radians(-16.0)

    for fi in range(n_feathers):
        frac = (fi / (n_feathers - 1)) - 0.5  # -0.5 .. +0.5
        yaw = frac * math.radians(32.0)
        z_layer = (1.0 - abs(frac) * 2.0) * 0.0035  # center feathers sit slightly higher

        fwd = Vector((math.sin(yaw), math.cos(yaw) * math.cos(pitch_down), math.sin(pitch_down))).normalized()
        right = Vector((math.cos(yaw), -math.sin(yaw), 0.0)).normalized()
        up = right.cross(fwd).normalized()

        # Feather profile along length (s=0..1)
        steps_s = 6
        w_root = 0.011
        w_tip = 0.016
        thick = 0.0024

        rings = []
        for si in range(steps_s + 1):
            t = si / steps_s
            center = root_origin + fwd * (t * length) + Vector((0.0, 0.0, z_layer))
            half_w = w_root + (w_tip - w_root) * (t ** 0.75)
            if t > 0.85:
                half_w *= 1.0 - ((t - 0.85) / 0.15) * 0.35  # rounded feather tip
            ht = thick * (1.0 - 0.55 * t)

            v_l = bm.verts.new(center - right * half_w)
            v_t = bm.verts.new(center + up * ht)
            v_r = bm.verts.new(center + right * half_w)
            v_b = bm.verts.new(center - up * ht)
            rings.append((t, [v_l, v_t, v_r, v_b]))

        for si in range(steps_s):
            t0, r0 = rings[si]
            t1, r1 = rings[si + 1]
            u_base = (fi + 0.1) / n_feathers
            u_span = 0.8 / n_feathers
            for k in range(4):
                nk = (k + 1) % 4
                f = bm.faces.new((r0[k], r0[nk], r1[nk], r1[k]))
                f.material_index = 0
                u0 = u_base + (k / 4.0) * u_span
                u1 = u_base + ((k + 1) / 4.0) * u_span
                f.loops[0][uv_layer].uv = (u0, t0)
                f.loops[1][uv_layer].uv = (u1, t0)
                f.loops[2][uv_layer].uv = (u1, t1)
                f.loops[3][uv_layer].uv = (u0, t1)

        # Cap root & tip
        bm.faces.new(reversed(rings[0][1]))
        bm.faces.new(rings[-1][1])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("Pigeon_Tail_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["tail"])
    set_smooth(mesh)

    obj = bpy.data.objects.new("Pigeon_Tail", mesh)
    link_exclusively(obj, col)
    return obj


def build_wing(col, mats, side):
    """Build cambered feathered airfoil wing in horizontal spread rest pose along +/-X."""
    s = 1.0 if side == "L" else -1.0
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    span_steps = 16
    chord_steps = 8

    x_start = 0.036
    x_end = 0.332

    top_grid = []
    bot_grid = []

    for iu in range(span_steps + 1):
        u = iu / span_steps
        x_abs = x_start + (x_end - x_start) * u
        x = s * x_abs

        # Leading edge sweeps back gently, stronger taper near wingtip
        y_lead = -0.042 + 0.046 * (u ** 1.65)
        # Sleek secondary chord inner, tapering primary tip outer + subtle primary notch scallops
        chord = 0.108 * (1.0 - 0.58 * (u ** 1.45))
        if u > 0.55:
            notch = 0.006 * abs(math.sin((u - 0.55) * 14.0 * math.pi))
            chord -= notch * (1.0 - (u - 0.55) * 0.8)
        y_trail = y_lead + max(0.022, chord)

        # Gentle spanwise dihedral arch & slight droop at tip
        z_mid = 0.155 + 0.010 * math.sin(u * math.pi) - 0.005 * (u ** 2)
        thickness = 0.015 * (1.0 - 0.72 * u)

        row_top = []
        row_bot = []
        for iv in range(chord_steps + 1):
            v = iv / chord_steps  # 0 = trailing edge, 1 = leading edge
            y = y_trail + (y_lead - y_trail) * v
            # Airfoil camber profile: rounded leading edge, thin trailing edge
            camber = 0.008 * math.sin(v * math.pi) * (1.0 - 0.5 * u)
            half_t = thickness * math.sqrt(max(0.0, 1.0 - v)) * (0.28 + 0.72 * math.sin(v * math.pi))
            if iv == 0 or iv == chord_steps:
                # Shared sharp leading/trailing edge verts for clean seam
                vert = bm.verts.new((x, y, z_mid + camber))
                row_top.append((vert, u, v))
                row_bot.append((vert, u, v))
            else:
                vt = bm.verts.new((x, y, z_mid + camber + half_t))
                vb = bm.verts.new((x, y, z_mid + camber - half_t * 0.55))
                row_top.append((vt, u, v))
                row_bot.append((vb, u, v))
        top_grid.append(row_top)
        bot_grid.append(row_bot)

    for iu in range(span_steps):
        for iv in range(chord_steps):
            # Top surface
            v00, u00, w00 = top_grid[iu][iv]
            v10, u10, w10 = top_grid[iu + 1][iv]
            v11, u11, w11 = top_grid[iu + 1][iv + 1]
            v01, u01, w01 = top_grid[iu][iv + 1]
            verts_t = (v00, v10, v11, v01) if s > 0 else (v00, v01, v11, v10)
            uvs_t = [(u00, w00), (u10, w10), (u11, w11), (u01, w01)] if s > 0 else [(u00, w00), (u01, w01), (u11, w11), (u10, w10)]
            if len(set(verts_t)) >= 3:
                ft = bm.faces.new(verts_t)
                for lp, uv in zip(ft.loops, uvs_t):
                    lp[uv_layer].uv = uv

            # Bottom surface (reversed winding)
            b00, bu00, bw00 = bot_grid[iu][iv]
            b10, bu10, bw10 = bot_grid[iu + 1][iv]
            b11, bu11, bw11 = bot_grid[iu + 1][iv + 1]
            b01, bu01, bw01 = bot_grid[iu][iv + 1]
            verts_b = (b00, b01, b11, b10) if s > 0 else (b00, b10, b11, b01)
            uvs_b = [(bu00, bw00), (bu01, bw01), (bu11, bw11), (bu10, bw10)] if s > 0 else [(bu00, bw00), (bu10, bw10), (bu11, bw11), (bu01, bw01)]
            if len(set(verts_b)) >= 3:
                fb = bm.faces.new(verts_b)
                for lp, uv in zip(fb.loops, uvs_b):
                    lp[uv_layer].uv = uv

    # Cap root (iu=0) and wingtip (iu=span_steps)
    for iu_cap, flip in ((0, True), (span_steps, False)):
        for iv in range(chord_steps):
            t0 = top_grid[iu_cap][iv][0]
            t1 = top_grid[iu_cap][iv + 1][0]
            b1 = bot_grid[iu_cap][iv + 1][0]
            b0 = bot_grid[iu_cap][iv][0]
            quad = [t0, t1, b1, b0]
            # Deduplicate degenerate shared edge vertices
            uniq = []
            for v in quad:
                if v not in uniq:
                    uniq.append(v)
            if len(uniq) >= 3:
                bm.faces.new(uniq if (flip ^ (s < 0)) else list(reversed(uniq)))

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(f"Pigeon_Wing_{side}_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["wing"])
    set_smooth(mesh)

    obj = bpy.data.objects.new(f"Pigeon_Wing_{side}", mesh)
    link_exclusively(obj, col)
    return obj


def _add_tapered_tube(bm, points_radii, segs=10, mat_index=0):
    rings = []
    for idx, (pt, rad) in enumerate(points_radii):
        p = Vector(pt)
        if idx < len(points_radii) - 1:
            tangent = (Vector(points_radii[idx + 1][0]) - p).normalized()
        else:
            tangent = (p - Vector(points_radii[idx - 1][0])).normalized()
        ref = Vector((1.0, 0.0, 0.0)) if abs(tangent.x) < 0.85 else Vector((0.0, 1.0, 0.0))
        u_ax = tangent.cross(ref).normalized()
        v_ax = tangent.cross(u_ax).normalized()
        ring = []
        for i in range(segs):
            ang = 2.0 * math.pi * (i / segs)
            ring.append(bm.verts.new(p + (u_ax * math.cos(ang) + v_ax * math.sin(ang)) * rad))
        rings.append(ring)

    for r in range(len(rings) - 1):
        for i in range(segs):
            ni = (i + 1) % segs
            f = bm.faces.new((rings[r][i], rings[r][ni], rings[r + 1][ni], rings[r + 1][i]))
            f.material_index = mat_index
    f0 = bm.faces.new(reversed(rings[0]))
    f0.material_index = mat_index
    f1 = bm.faces.new(rings[-1])
    f1.material_index = mat_index


def build_leg(col, mats, side):
    """Build feathered upper thigh + coral-pink tarsus & 4 toes resting flat at Z = 0."""
    s = 1.0 if side == "L" else -1.0
    x = s * 0.028
    bm = bmesh.new()

    # Feathered drumstick (Mat_Pigeon_Body = 0)
    _add_tapered_tube(
        bm,
        [
            ((x, 0.005, 0.098), 0.022),
            ((x, 0.009, 0.078), 0.017),
            ((x, 0.012, 0.062), 0.010),
        ],
        segs=12,
        mat_index=0,
    )

    # Coral-pink tarsus & ankle (Mat_Pigeon_Feet = 1)
    _add_tapered_tube(
        bm,
        [
            ((x, 0.012, 0.066), 0.0068),
            ((x, 0.014, 0.038), 0.0052),
            ((x, 0.011, 0.011), 0.0056),
            ((x, 0.004, 0.005), 0.0050),
        ],
        segs=10,
        mat_index=1,
    )

    # 3 forward toes (-Y) and 1 rear toe (+Y), bottom resting at Z = 0.0
    toes = [
        (0.0, 0.036, 0.0040),
        (s * 0.014, 0.028, 0.0036),
        (-s * 0.012, 0.027, 0.0036),
        (0.0, -0.020, 0.0035),  # rear hallux
    ]
    ankle = Vector((x, 0.006, 0.005))
    for dx, dy, r_base in toes:
        # Note: dy > 0 means forward (-Y) in Blender coords
        dir_xy = Vector((dx, -dy, 0.0))
        mid = ankle + dir_xy * 0.55
        tip = ankle + dir_xy
        _add_tapered_tube(
            bm,
            [
                ((ankle.x, ankle.y, r_base + 0.001), r_base),
                ((mid.x, mid.y, r_base * 0.85), r_base * 0.80),
                ((tip.x, tip.y, r_base * 0.45), r_base * 0.42),
            ],
            segs=8,
            mat_index=1,
        )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(f"Pigeon_Leg_{side}_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["body"])
    mesh.materials.append(mats["feet"])
    set_smooth(mesh)
    add_box_uvs(mesh, scale=10.0)

    obj = bpy.data.objects.new(f"Pigeon_Leg_{side}", mesh)
    link_exclusively(obj, col)
    return obj


def _point_to_seg_dist(pt, a, b):
    ab = b - a
    len_sq = ab.length_squared
    if len_sq < 1e-10:
        return (pt - a).length
    t = max(0.0, min(1.0, (pt - a).dot(ab) / len_sq))
    return (pt - (a + ab * t)).length


def _assign_weights(obj, arm_obj, bone_names, sigma=0.045, custom_fn=None):
    segs = {
        b.name: (Vector(b.head_local), Vector(b.tail_local))
        for b in arm_obj.data.bones
        if b.use_deform and b.name in bone_names
    }
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)

    for v in obj.data.vertices:
        p = v.co
        if custom_fn is not None:
            weights = custom_fn(p, segs)
        else:
            raw = {b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / sigma) ** 2)) for b in segs}
            tot = sum(raw.values())
            if tot < 1e-8:
                best = min(segs, key=lambda b: _point_to_seg_dist(p, segs[b][0], segs[b][1]))
                weights = {best: 1.0}
            else:
                weights = {b: w / tot for b, w in raw.items() if (w / tot) > 0.01}
                renorm = sum(weights.values())
                weights = {b: w / renorm for b, w in weights.items()}

        for bname, w in weights.items():
            if w > 0.005:
                obj.vertex_groups[bname].add([v.index], w, "REPLACE")

    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj
    mod.use_vertex_groups = True


def weight_all_parts(arm_obj, parts):
    body_obj, beak_obj, eyes_obj, tail_obj, wing_l, wing_r, leg_l, leg_r = parts

    _assign_weights(body_obj, arm_obj, {"Body", "Neck", "Head", "Tail"}, sigma=0.038)
    _assign_weights(beak_obj, arm_obj, {"Head"}, custom_fn=lambda p, s: {"Head": 1.0})
    _assign_weights(eyes_obj, arm_obj, {"Head"}, custom_fn=lambda p, s: {"Head": 1.0})

    def _tail_weights(p, segs):
        t = max(0.0, min(1.0, (p.y - 0.068) / 0.035))
        return {"Tail": 0.45 + 0.55 * t, "Body": 0.55 * (1.0 - t)} if t < 1.0 else {"Tail": 1.0}

    _assign_weights(tail_obj, arm_obj, {"Body", "Tail"}, custom_fn=_tail_weights)

    for wing_obj, side in ((wing_l, "L"), (wing_r, "R")):
        wu = f"WingUpper.{side}"
        wo = f"WingOuter.{side}"

        def _wing_weights(p, segs, wu=wu, wo=wo):
            ax = abs(p.x)
            # Soft shoulder root anchor to Body near X=0.036..0.055 so wing never separates
            body_w = max(0.0, min(0.65, (0.055 - ax) / 0.024 * 0.65))
            rem = 1.0 - body_w
            # Smooth elbow transition around X=0.175
            u_out = max(0.0, min(1.0, (ax - 0.145) / 0.060))
            u_out = u_out * u_out * (3.0 - 2.0 * u_out)
            return {"Body": body_w, wu: rem * (1.0 - u_out), wo: rem * u_out}

        _assign_weights(wing_obj, arm_obj, {"Body", wu, wo}, custom_fn=_wing_weights)

    for leg_obj, side in ((leg_l, "L"), (leg_r, "R")):
        lg = f"Leg.{side}"
        ft = f"Foot.{side}"

        def _leg_weights(p, segs, lg=lg, ft=ft):
            if p.z >= 0.088:
                t_b = max(0.0, min(1.0, (p.z - 0.088) / 0.014))
                return {"Body": 0.5 * t_b, lg: 1.0 - 0.5 * t_b}
            if p.z <= 0.014:
                t_f = max(0.0, min(1.0, (0.014 - p.z) / 0.008))
                return {ft: 0.4 + 0.6 * t_f, lg: 0.6 * (1.0 - t_f)}
            return {lg: 1.0}

        _assign_weights(leg_obj, arm_obj, {"Body", lg, ft}, custom_fn=_leg_weights)

    for obj in parts:
        unweighted = sum(1 for v in obj.data.vertices if sum(g.weight for g in v.groups) < 0.9)
        if unweighted > 0:
            raise RuntimeError(f"Unweighted vertices on {obj.name}: {unweighted}")


def build_pose_tools(arm_obj):
    bones = arm_obj.data.bones
    ordered = []
    visited = set()

    def _visit(b):
        if b.name in visited:
            return
        if b.parent is not None:
            _visit(b.parent)
        visited.add(b.name)
        ordered.append(b.name)

    for b in bones:
        _visit(b)

    r_rest = {b.name: b.matrix_local.to_3x3() for b in bones}
    parents = {b.name: (b.parent.name if b.parent else None) for b in bones}
    return ordered, r_rest, parents


def apply_and_key_pose(
    arm_obj,
    ordered,
    r_rest,
    parents,
    frame,
    world_deltas,
    body_offset=Vector((0.0, 0.0, 0.0)),
    bone_scales=None,
    bone_offsets=None,
):
    ident = Matrix.Identity(3)
    for bname in ordered:
        pbone = arm_obj.pose.bones[bname]
        pbone.rotation_mode = "QUATERNION"
        d_world = world_deltas.get(bname, ident)
        pname = parents[bname]
        d_parent = world_deltas.get(pname, ident) if pname else ident
        r_basis = r_rest[bname].transposed() @ d_parent.transposed() @ d_world @ r_rest[bname]
        pbone.rotation_quaternion = r_basis.to_quaternion()
        pbone.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        sc = (bone_scales or {}).get(bname, Vector((1.0, 1.0, 1.0)))
        pbone.scale = sc
        pbone.keyframe_insert(data_path="scale", frame=frame)

        if bname == "Body":
            pbone.location = r_rest["Body"].transposed() @ body_offset
            pbone.keyframe_insert(data_path="location", frame=frame)
        elif bone_offsets and bname in bone_offsets:
            pbone.location = r_rest[bname].transposed() @ bone_offsets[bname]
            pbone.keyframe_insert(data_path="location", frame=frame)
        else:
            pbone.location = Vector((0.0, 0.0, 0.0))
            pbone.keyframe_insert(data_path="location", frame=frame)


def _wing_frame_matrix(span_vec, dorsal_hint, side="L"):
    """Build right-handed rotation matrix mapping rest wing axes to (span, chord, dorsal).

    For side="L", rest wing extends along +X. For side="R", rest wing extends along -X.
    """
    s_dir = Vector(span_vec).normalized()
    x_ax = s_dir if side == "L" else -s_dir
    z_hint = Vector(dorsal_hint).normalized()
    y_ax = z_hint.cross(x_ax).normalized()
    z_ax = x_ax.cross(y_ax).normalized()
    return Matrix((x_ax, y_ax, z_ax)).transposed()


def folded_wings_deltas(pitch_body_x=0.0):
    """Fold both wings sleekly down and back along the pigeon's flanks over the rump."""
    p_rad = math.radians(pitch_body_x)
    r_pitch = Matrix.Rotation(p_rad, 3, "X")

    wu_l = r_pitch @ _wing_frame_matrix((0.06, 0.94, -0.34), (0.88, -0.05, 0.46), side="L")
    wo_l = r_pitch @ _wing_frame_matrix((-0.16, 0.97, -0.18), (0.86, 0.18, 0.48), side="L")

    wu_r = r_pitch @ _wing_frame_matrix((-0.06, 0.94, -0.34), (-0.88, -0.05, 0.46), side="R")
    wo_r = r_pitch @ _wing_frame_matrix((0.16, 0.97, -0.18), (-0.86, 0.18, 0.48), side="R")
    return {
        "WingUpper.L": wu_l,
        "WingOuter.L": wo_l,
        "WingUpper.R": wu_r,
        "WingOuter.R": wo_r,
    }


def folded_wings_scales(r_rest):
    """Slightly tuck folded wing chord & span so feathers nestle naturally against the flanks."""
    scales = {}
    for bname in ("WingUpper.L", "WingOuter.L", "WingUpper.R", "WingOuter.R"):
        v_chord = r_rest[bname].transposed() @ Vector((0.0, 1.0, 0.0))
        v_span = r_rest[bname].transposed() @ Vector((1.0, 0.0, 0.0))
        span_shrink = 0.24 if "Upper" in bname else 0.18
        chord_shrink = 0.30
        scales[bname] = Vector((
            1.0 - chord_shrink * abs(v_chord.x) - span_shrink * abs(v_span.x),
            1.0 - chord_shrink * abs(v_chord.y) - span_shrink * abs(v_span.y),
            1.0 - chord_shrink * abs(v_chord.z) - span_shrink * abs(v_span.z),
        ))
    return scales


def folded_wings_offsets():
    """Place folded wing shoulders cleanly against the outer torso flanks."""
    return {
        "WingUpper.L": Vector((0.012, 0.006, -0.010)),
        "WingUpper.R": Vector((-0.012, 0.006, -0.010)),
    }


def create_animations(arm_obj):
    """Create 7 pigeon animations and push each to an NLA track for glTF export."""
    bpy.context.scene.render.fps = 30
    ordered, r_rest, parents = build_pose_tools(arm_obj)
    fold_scales = folded_wings_scales(r_rest)
    fold_offsets = folded_wings_offsets()

    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()
    for tr in list(arm_obj.animation_data.nla_tracks):
        arm_obj.animation_data.nla_tracks.remove(tr)

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")

    def start_action(name):
        act = bpy.data.actions.new(name=name)
        arm_obj.animation_data.action = act
        return act

    def push_nla(act):
        track = arm_obj.animation_data.nla_tracks.new()
        track.name = act.name
        start_f = int(round(act.frame_range[0]))
        strip = track.strips.new(act.name, start_f, act)
        strip.action_slot = act.slots[0]
        arm_obj.animation_data.action = None

    # 1. Idle (frames 1..61, 2.0s alert breathing & curious head glances)
    act_idle = start_action("Idle")
    idle_keys = [
        (1, 0.0, 0.0, 0.0),
        (16, 0.6, 18.0, 3.0),
        (31, 1.0, 12.0, -2.0),
        (46, 0.4, -22.0, 4.0),
        (61, 0.0, 0.0, 0.0),
    ]
    for f, breath, head_yaw, head_pitch in idle_keys:
        deltas = folded_wings_deltas()
        deltas.update({
            "Body": rot_xyz(1.5 * breath, 0.0, 0.0),
            "Neck": rot_xyz(-2.0 * breath + head_pitch * 0.4, 0.0, head_yaw * 0.45),
            "Head": rot_xyz(-1.5 * breath + head_pitch, 0.0, head_yaw),
            "Tail": rot_xyz(-2.0 * breath, 0.0, 0.0),
        })
        apply_and_key_pose(
            arm_obj, ordered, r_rest, parents, f, deltas,
            Vector((0.0, 0.0, 0.003 * breath)),
            bone_scales=fold_scales, bone_offsets=fold_offsets,
        )
    push_nla(act_idle)

    # 2. Walk (frames 1..25, 0.8s stride with signature pigeon head-bob)
    act_walk = start_action("Walk")
    for idx in range(9):
        f = 1 + idx * 3
        phase = 2.0 * math.pi * (idx / 8.0)
        stride = math.sin(phase)
        bob = math.sin(phase * 2.0)  # pigeon bobs head twice per full left+right stride
        waddle = math.sin(phase) * 4.5
        l_swing = stride * 28.0
        r_swing = -stride * 28.0
        l_lift = max(0.0, math.cos(phase)) * 22.0
        r_lift = max(0.0, -math.cos(phase)) * 22.0

        deltas = folded_wings_deltas()
        deltas.update({
            "Body": rot_xyz(2.0 * bob, waddle, stride * 3.0),
            "Neck": rot_xyz(-14.0 * bob, 0.0, 0.0),
            "Head": rot_xyz(10.0 * bob, 0.0, 0.0),
            "Tail": rot_xyz(-4.0 * bob, 0.0, -stride * 4.0),
            "Leg.L": rot_xyz(l_swing, 0.0, 0.0),
            "Foot.L": rot_xyz(-l_swing * 0.5 + l_lift, 0.0, 0.0),
            "Leg.R": rot_xyz(r_swing, 0.0, 0.0),
            "Foot.R": rot_xyz(-r_swing * 0.5 + r_lift, 0.0, 0.0),
        })
        apply_and_key_pose(
            arm_obj,
            ordered,
            r_rest,
            parents,
            f,
            deltas,
            Vector((0.0, -0.012 * bob, 0.004 * abs(math.cos(phase)))),
            bone_scales=fold_scales,
            bone_offsets=fold_offsets,
        )
    push_nla(act_walk)

    # 3. Peck (frames 1..31, 1.0s ground foraging peck double-tap)
    act_peck = start_action("Peck")
    peck_keys = [
        # (frame, body_x, neck_x, head_x, tail_x, head_yaw, dz)
        (1, 4.0, 4.0, -4.0, -2.0, 0.0, 0.0),
        (7, 36.0, 52.0, 32.0, -24.0, 4.0, -0.022),
        (10, 40.0, 62.0, 38.0, -28.0, 4.0, -0.026),
        (14, 24.0, 26.0, 14.0, -14.0, -6.0, -0.010),
        (18, 38.0, 58.0, 36.0, -26.0, -8.0, -0.024),
        (24, 10.0, 8.0, -4.0, -6.0, 6.0, -0.002),
        (31, 4.0, 4.0, -4.0, -2.0, 0.0, 0.0),
    ]
    for f, bx, nx, hx, tx, hy, dz in peck_keys:
        deltas = folded_wings_deltas(pitch_body_x=bx)
        deltas.update({
            "Body": rot_xyz(bx, 0.0, 0.0),
            "Neck": rot_xyz(nx, 0.0, hy * 0.4),
            "Head": rot_xyz(hx, 0.0, hy),
            "Tail": rot_xyz(tx, 0.0, 0.0),
        })
        apply_and_key_pose(
            arm_obj, ordered, r_rest, parents, f, deltas,
            Vector((0.0, -0.008 * (bx / 40.0), dz)),
            bone_scales=fold_scales, bone_offsets=fold_offsets,
        )
    push_nla(act_peck)

    # 4. Takeoff (frames 1..15, 0.47s crouch -> explosive wing throw & spring)
    act_takeoff = start_action("Takeoff")
    takeoff_keys = [
        # (frame, body_x, neck_x, head_x, tail_x, wing_up_y, wing_out_y, wing_z, leg_x, dz)
        (1, 14.0, 12.0, -10.0, -10.0, -15.0, -20.0, 72.0, -18.0, -0.018),
        (5, -24.0, -14.0, 12.0, 14.0, -52.0, -42.0, 8.0, 26.0, 0.012),
        (10, -34.0, -18.0, 14.0, 22.0, 38.0, 55.0, -10.0, 52.0, 0.030),
        (15, -28.0, -16.0, 12.0, 16.0, -28.0, -18.0, 4.0, 62.0, 0.022),
    ]
    for f, bx, nx, hx, tx, wuy, woy, wz, lx, dz in takeoff_keys:
        if f == 1:
            deltas = folded_wings_deltas()
            sc = fold_scales
            offs = fold_offsets
        else:
            deltas = {
                "WingUpper.L": rot_xyz(12.0, -wuy, -wz),
                "WingOuter.L": rot_xyz(10.0, -woy, -wz * 0.7),
                "WingUpper.R": rot_xyz(12.0, wuy, wz),
                "WingOuter.R": rot_xyz(10.0, woy, wz * 0.7),
            }
            sc = None
            offs = None
        deltas.update({
            "Body": rot_xyz(bx, 0.0, 0.0),
            "Neck": rot_xyz(nx, 0.0, 0.0),
            "Head": rot_xyz(hx, 0.0, 0.0),
            "Tail": rot_xyz(tx, 0.0, 0.0),
            "Leg.L": rot_xyz(lx, 0.0, 0.0),
            "Foot.L": rot_xyz(lx * 0.5, 0.0, 0.0),
            "Leg.R": rot_xyz(lx, 0.0, 0.0),
            "Foot.R": rot_xyz(lx * 0.5, 0.0, 0.0),
        })
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, Vector((0.0, 0.0, dz)), bone_scales=sc, bone_offsets=offs)
    push_nla(act_takeoff)

    # 5. Fly (frames 1..11, 0.33s energetic full-stroke pigeon flapping cycle)
    act_fly = start_action("Fly")
    fly_keys = [
        # (frame, body_x, wing_up_y, wing_out_y, wing_sweep_z, pitch_wing_x, heave_z)
        (1, -24.0, -48.0, -34.0, -4.0, 14.0, -0.012),   # high upstroke peak
        (3, -18.0, -8.0, 12.0, 4.0, -18.0, -0.004),     # rapid downstroke start
        (6, -12.0, 44.0, 56.0, 12.0, -24.0, 0.016),     # powerful downstroke bottom
        (8, -18.0, 10.0, -32.0, -16.0, 22.0, 0.006),    # folded elbow recovery up
        (11, -24.0, -48.0, -34.0, -4.0, 14.0, -0.012),  # back to high upstroke
    ]
    for f, bx, wuy, woy, wz, wx, hz in fly_keys:
        deltas = {
            "Body": rot_xyz(bx, 0.0, 0.0),
            "Neck": rot_xyz(-16.0, 0.0, 0.0),
            "Head": rot_xyz(14.0, 0.0, 0.0),
            "Tail": rot_xyz(-6.0, 0.0, 0.0),
            "WingUpper.L": rot_xyz(wx, -wuy, wz),
            "WingOuter.L": rot_xyz(wx * 0.8, -woy, wz * 0.7),
            "WingUpper.R": rot_xyz(wx, wuy, -wz),
            "WingOuter.R": rot_xyz(wx * 0.8, woy, -wz * 0.7),
            "Leg.L": rot_xyz(68.0, 0.0, 0.0),
            "Foot.L": rot_xyz(35.0, 0.0, 0.0),
            "Leg.R": rot_xyz(68.0, 0.0, 0.0),
            "Foot.R": rot_xyz(35.0, 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, Vector((0.0, 0.0, hz)))
    push_nla(act_fly)

    # 6. Glide (frames 1..25, 0.8s V-dihedral soar with gentle wingtip trim)
    act_glide = start_action("Glide")
    for idx in range(5):
        f = 1 + idx * 6
        trim = math.sin(2.0 * math.pi * (idx / 4.0)) * 4.5
        deltas = {
            "Body": rot_xyz(-16.0, 0.0, 0.0),
            "Neck": rot_xyz(-14.0, 0.0, 0.0),
            "Head": rot_xyz(12.0, 0.0, 0.0),
            "Tail": rot_xyz(4.0, 0.0, 0.0),
            "WingUpper.L": rot_xyz(4.0, 14.0 + trim * 0.5, 6.0),
            "WingOuter.L": rot_xyz(2.0, 18.0 + trim, 10.0),
            "WingUpper.R": rot_xyz(4.0, -14.0 - trim * 0.5, -6.0),
            "WingOuter.R": rot_xyz(2.0, -18.0 - trim, -10.0),
            "Leg.L": rot_xyz(66.0, 0.0, 0.0),
            "Foot.L": rot_xyz(32.0, 0.0, 0.0),
            "Leg.R": rot_xyz(66.0, 0.0, 0.0),
            "Foot.R": rot_xyz(32.0, 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, Vector((0.0, 0.0, 0.003 * math.sin(2.0 * math.pi * (idx / 4.0)))))
    push_nla(act_glide)

    # 7. Perch (frames 1..61, 2.0s settled branch perch looking calmly around)
    act_perch = start_action("Perch")
    perch_keys = [
        (1, 0.0, 0.0, 12.0),
        (16, 0.6, 26.0, 18.0),
        (31, 1.0, 10.0, 14.0),
        (46, 0.4, -28.0, 18.0),
        (61, 0.0, 0.0, 12.0),
    ]
    for f, breath, head_yaw, head_down in perch_keys:
        deltas = folded_wings_deltas(pitch_body_x=6.0)
        deltas.update({
            "Body": rot_xyz(8.0 + 1.2 * breath, 0.0, 0.0),
            "Neck": rot_xyz(6.0, 0.0, head_yaw * 0.45),
            "Head": rot_xyz(head_down, 0.0, head_yaw),
            "Tail": rot_xyz(-12.0, 0.0, 0.0),
            "Leg.L": rot_xyz(-22.0, 0.0, 0.0),
            "Foot.L": rot_xyz(42.0, 0.0, 0.0),
            "Leg.R": rot_xyz(-22.0, 0.0, 0.0),
            "Foot.R": rot_xyz(42.0, 0.0, 0.0),
        })
        apply_and_key_pose(
            arm_obj, ordered, r_rest, parents, f, deltas,
            Vector((0.0, 0.0, -0.012 + 0.002 * breath)),
            bone_scales=fold_scales, bone_offsets=fold_offsets,
        )
    push_nla(act_perch)

    bpy.ops.object.mode_set(mode="OBJECT")


def export_pigeon_glb(arm_obj, parts):
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj

    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
        export_skins=True,
        export_morph=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_nla_strips=True,
        export_anim_slide_to_zero=True,
        export_force_sampling=True,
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
        scene.cycles.samples = 28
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
    bg.inputs["Color"].default_value = (0.16, 0.19, 0.24, 1.0)
    bg.inputs["Strength"].default_value = 0.65

    rig_col = get_or_create_collection("Preview_Rig")

    key_data = bpy.data.lights.new("KeySun", type="SUN")
    key_data.energy = 2.8
    key_data.color = (1.0, 0.95, 0.88)
    key_obj = bpy.data.objects.new("KeySun", key_data)
    rig_col.objects.link(key_obj)
    key_obj.location = Vector((-1.5, -2.2, 2.5))
    key_obj.rotation_euler = (Vector((0.0, 0.0, 0.14)) - key_obj.location).to_track_quat("-Z", "Y").to_euler()

    fill_data = bpy.data.lights.new("FillSun", type="SUN")
    fill_data.energy = 1.05
    fill_data.color = (0.75, 0.85, 1.0)
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    rig_col.objects.link(fill_obj)
    fill_obj.location = Vector((2.0, 1.6, 1.4))
    fill_obj.rotation_euler = (Vector((0.0, 0.0, 0.14)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 45.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    rig_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def _set_nla_pose(arm_obj, anim_name, frame):
    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = (tr.name != anim_name)
    bpy.context.scene.frame_set(frame)
    bpy.context.view_layer.update()


def render_preview_sheet(arm_obj):
    scene, cam_obj = setup_preview_rig()

    # (anim_name, frame, az_deg, el_deg, dist, target_xyz)
    views = [
        ("Idle", 16, -42.0, 18.0, 0.54, Vector((0.0, -0.01, 0.14))),
        ("Idle", 1, 88.0, 8.0, 0.52, Vector((0.0, 0.01, 0.14))),
        ("Fly", 6, -40.0, 26.0, 0.78, Vector((0.0, 0.0, 0.15))),
        ("Fly", 3, 28.0, 62.0, 0.76, Vector((0.0, 0.02, 0.15))),
    ]

    tiles = []
    for idx, (anim_name, frame, az_deg, el_deg, dist, target) in enumerate(views):
        _set_nla_pose(arm_obj, anim_name, frame)
        az = math.radians(az_deg)
        el = math.radians(el_deg)
        eye = Vector((
            target.x + dist * math.cos(el) * math.sin(az),
            target.y - dist * math.cos(el) * math.cos(az),
            target.z + dist * math.sin(el),
        ))
        cam_obj.location = eye
        cam_obj.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = TMP_RENDER
        bpy.ops.render.render(write_still=True)
        tiles.append(Image.open(TMP_RENDER).convert("RGB"))
        print(f"Rendered preview tile {idx + 1}/4 ({anim_name}@{frame})")

    sheet = Image.new("RGB", (1024, 1024))
    sheet.paste(tiles[0], (0, 0))
    sheet.paste(tiles[1], (512, 0))
    sheet.paste(tiles[2], (0, 512))
    sheet.paste(tiles[3], (512, 512))
    os.makedirs(os.path.dirname(OUT_PREVIEW), exist_ok=True)
    sheet.save(OUT_PREVIEW)
    if os.path.exists(TMP_RENDER):
        os.remove(TMP_RENDER)

    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = False
    print("Saved 4-angle preview sheet:", OUT_PREVIEW)


def main():
    clear_scene()
    col_rig = get_or_create_collection("00_Rig")
    col_mesh = get_or_create_collection("01_Pigeon")
    mats = create_materials()

    arm_obj = create_armature(col_rig)
    body_obj = build_pigeon_body(col_mesh, mats)
    beak_obj = build_beak_and_cere(col_mesh, mats)
    eyes_obj = build_eyes(col_mesh, mats)
    tail_obj = build_tail(col_mesh, mats)
    wing_l = build_wing(col_mesh, mats, "L")
    wing_r = build_wing(col_mesh, mats, "R")
    leg_l = build_leg(col_mesh, mats, "L")
    leg_r = build_leg(col_mesh, mats, "R")

    parts = [body_obj, beak_obj, eyes_obj, tail_obj, wing_l, wing_r, leg_l, leg_r]
    weight_all_parts(arm_obj, parts)
    create_animations(arm_obj)

    export_pigeon_glb(arm_obj, parts)

    bpy.ops.file.pack_all()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("Saved packed blend:", OUT_BLEND, f"({os.path.getsize(OUT_BLEND)} bytes)")

    render_preview_sheet(arm_obj)


if __name__ == "__main__":
    main()
