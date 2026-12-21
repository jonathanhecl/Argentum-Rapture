"""Build, animate, export, and preview-render the remastered 3D Argentum Online
'Rahma Nañarak O'al' (Apocalipsis) 6-stage spell VFX in Blender 5.2 LTS.

Outputs:
- art/blender/apocalipsis_vfx.blend
- assets/models/effects/apocalipsis_vfx.glb
- art/previews/apocalipsis_vfx_preview.png
- art/previews/apocalipsis_skull_angles.png
"""

import math
import os
import tempfile
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from PIL import Image, ImageDraw

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BLEND_OUT = os.path.join(REPO_ROOT, "art", "blender", "apocalipsis_vfx.blend")
GLB_OUT = os.path.join(REPO_ROOT, "assets", "models", "effects", "apocalipsis_vfx.glb")
PREVIEW_SHEET_OUT = os.path.join(REPO_ROOT, "art", "previews", "apocalipsis_vfx_preview.png")
ANGLES_SHEET_OUT = os.path.join(REPO_ROOT, "art", "previews", "apocalipsis_skull_angles.png")
SCRATCH_RENDERS = os.path.join(tempfile.gettempdir(), "apocalipsis_vfx_renders")

FPS = 30
FRAME_START = 1
FRAME_END = 48
HIDE_SCALE = (0.0001, 0.0001, 0.0001)
FULL_SCALE = (1.0, 1.0, 1.0)


def clear_scene():
    scene = bpy.context.scene
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for col in list(scene.collection.children):
        scene.collection.children.unlink(col)
    for col in list(bpy.data.collections):
        if col.users == 0:
            bpy.data.collections.remove(col)
    for group in (
        bpy.data.meshes,
        bpy.data.materials,
        bpy.data.cameras,
        bpy.data.lights,
        bpy.data.actions,
        bpy.data.images,
    ):
        for item in list(group):
            if item.users == 0:
                group.remove(item)


def make_collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def link_obj(obj, col):
    col.objects.link(obj)
    return obj


def set_smooth(mesh):
    for poly in mesh.polygons:
        poly.use_smooth = True


def assign_vertex_colors(mesh, color_fn):
    """Bake RGBA float color attribute 'Col' onto mesh points and mark active."""
    if "Col" in mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes["Col"])
    attr = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
    for idx, v in enumerate(mesh.vertices):
        r, g, b = color_fn(v.co, v.normal)
        attr.data[idx].color = (
            max(0.0, min(1.0, float(r))),
            max(0.0, min(1.0, float(g))),
            max(0.0, min(1.0, float(b))),
            1.0,
        )
    mesh.color_attributes.active_color = attr
    mesh.color_attributes.render_color_index = 0


def create_fire_material():
    mat = bpy.data.materials.new("Mat_Apocalipsis_Fire")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (700, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (380, 0)
    bsdf.inputs["Roughness"].default_value = 0.85
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 1.45

    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.location = (-520, 120)
    vc.layer_name = "Col"

    sep = nt.nodes.new("ShaderNodeSeparateColor")
    sep.location = (-320, 120)
    nt.links.new(vc.outputs["Color"], sep.inputs["Color"])

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-720, -140)

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.location = (-520, -140)
    noise.inputs["Scale"].default_value = 4.5
    noise.inputs["Detail"].default_value = 5.0
    noise.inputs["Roughness"].default_value = 0.65
    nt.links.new(tex_coord.outputs["Object"], noise.inputs["Vector"])

    # Noise centered around 0: (Fac - 0.5) * 0.24
    sub = nt.nodes.new("ShaderNodeMath")
    sub.location = (-320, -140)
    sub.operation = "SUBTRACT"
    sub.inputs[1].default_value = 0.5
    nt.links.new(noise.outputs["Fac"], sub.inputs[0])

    mul_mask = nt.nodes.new("ShaderNodeMath")
    mul_mask.location = (-140, -140)
    mul_mask.operation = "MULTIPLY"
    nt.links.new(sep.outputs["Green"], mul_mask.inputs[0])
    nt.links.new(sub.outputs["Value"], mul_mask.inputs[1])

    mul_amp = nt.nodes.new("ShaderNodeMath")
    mul_amp.location = (20, -140)
    mul_amp.operation = "MULTIPLY"
    mul_amp.inputs[1].default_value = 0.22
    nt.links.new(mul_mask.outputs["Value"], mul_amp.inputs[0])

    add_heat = nt.nodes.new("ShaderNodeMath")
    add_heat.location = (40, 80)
    add_heat.operation = "ADD"
    add_heat.use_clamp = True
    nt.links.new(sep.outputs["Red"], add_heat.inputs[0])
    nt.links.new(mul_amp.outputs["Value"], add_heat.inputs[1])

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.location = (180, 120)
    elts = ramp.color_ramp.elements
    elts[0].position = 0.00
    elts[0].color = (0.05, 0.004, 0.001, 1.0)  # Charred dark crimson
    elts[1].position = 0.26
    elts[1].color = (0.58, 0.045, 0.003, 1.0)  # Deep fire crimson
    e2 = ramp.color_ramp.elements.new(0.54)
    e2.color = (0.96, 0.24, 0.006, 1.0)         # Vivid red-orange
    e3 = ramp.color_ramp.elements.new(0.78)
    e3.color = (1.0, 0.62, 0.03, 1.0)           # Rich orange-gold
    e4 = ramp.color_ramp.elements.new(0.96)
    e4.color = (1.0, 0.90, 0.26, 1.0)           # Bright incandescent gold-yellow
    nt.links.new(add_heat.outputs["Value"], ramp.inputs["Fac"])

    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    if "Emission Color" in bsdf.inputs:
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def create_void_material():
    mat = bpy.data.materials.new("Mat_Apocalipsis_Void")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.02, 0.002, 0.001, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.98
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.08, 0.006, 0.002, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 0.12
    return mat


def key_transform(obj, frame, loc=None, rot=None, scale=None):
    if loc is not None:
        obj.location = loc
        obj.keyframe_insert(data_path="location", frame=frame)
    if rot is not None:
        obj.rotation_euler = rot
        obj.keyframe_insert(data_path="rotation_euler", frame=frame)
    if scale is not None:
        obj.scale = scale
        obj.keyframe_insert(data_path="scale", frame=frame)


def clamp01(x):
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def smoothstep(edge0, edge1, x):
    t = clamp01((x - edge0) / max(1e-6, edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


# ---------------------------------------------------------------------------
# STAGE 1: Twin Ground Converging Sparks (F1 - F8)
# ---------------------------------------------------------------------------
def build_spark_mesh(name, sign_x, mat):
    """Flame comet dart oriented along +X/-X pointing inward toward origin."""
    bm = bmesh.new()
    rings = 16
    segs = 12
    length = 0.42
    grid = []
    for i in range(rings + 1):
        t = i / float(rings)  # 0 = nose pointing inward, 1 = tail trailing outward
        # Taper profile: rounded nose -> bulge at t=0.22 -> jagged tail
        if t < 0.22:
            r = 0.085 * math.sin((t / 0.22) * math.pi * 0.5)
        else:
            r = 0.085 * ((1.0 - (t - 0.22) / 0.78) ** 1.35)
        x = sign_x * (t * length - 0.08)
        row = []
        for j in range(segs):
            ang = 2.0 * math.pi * j / segs
            wobble = 1.0 + 0.28 * math.sin(ang * 3.0 + t * 8.0) * t
            ry = r * wobble * math.cos(ang)
            rz = r * wobble * 0.78 * math.sin(ang) + 0.03 * math.sin(t * math.pi)
            row.append(bm.verts.new((x, ry, rz)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for i in range(rings):
        for j in range(segs):
            jn = (j + 1) % segs
            bm.faces.new((grid[i][j], grid[i][jn], grid[i + 1][jn], grid[i + 1][j]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(mat)

    def col_fn(co, _n):
        t = clamp01((abs(co.x) + 0.02) / length)
        heat = 1.0 - 0.65 * t
        edge = 0.25 + 0.75 * t
        return (heat, edge, 0.15 if sign_x < 0 else 0.65)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new(name, mesh)
    return obj


def build_stage1(col, fire_mat):
    for name, sign_x in (("Spark_L", -1.0), ("Spark_R", 1.0)):
        obj = build_spark_mesh(name, sign_x, fire_mat)
        link_obj(obj, col)
        key_transform(obj, 1, loc=(sign_x * 1.25, 0.0, 0.09), scale=(0.85, 0.85, 0.85))
        key_transform(obj, 4, loc=(sign_x * 0.65, 0.0, 0.09), scale=(1.15, 1.05, 1.05))
        key_transform(obj, 7, loc=(sign_x * 0.10, 0.0, 0.09), scale=(1.25, 1.15, 1.15))
        key_transform(obj, 8, loc=(0.0, 0.0, 0.09), scale=HIDE_SCALE)
        key_transform(obj, FRAME_END, loc=(0.0, 0.0, 0.09), scale=HIDE_SCALE)


# ---------------------------------------------------------------------------
# STAGE 2: Center Ignition Core (F7 - F14)
# ---------------------------------------------------------------------------
def build_stage2(col, fire_mat):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=0.34)
    for v in bm.verts:
        co = v.co.copy()
        if co.z < 0.0:
            co.z *= 0.22
        ang = math.atan2(co.y, co.x)
        elev = math.atan2(co.z, math.hypot(co.x, co.y) + 1e-5)
        spikes = 1.0 + 0.42 * max(0.0, math.sin(ang * 7.0 + elev * 3.0)) + 0.35 * max(0.0, math.sin(elev * 5.0))
        co.x *= spikes * 1.15
        co.y *= spikes * 1.15
        co.z *= (1.0 + 0.55 * spikes) * 0.85
        v.co = co
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("IgnitionCoreMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        r = co.length
        heat = clamp01(1.08 - r * 0.85)
        edge = clamp01((r - 0.18) / 0.45)
        return (heat, edge, 0.3)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Ignition_Core", mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.0, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 6, loc=(0.0, 0.0, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 7, loc=(0.0, 0.0, 0.05), rot=(0.0, 0.0, 0.2), scale=(0.45, 0.45, 0.45))
    key_transform(obj, 10, loc=(0.0, 0.0, 0.08), rot=(0.0, 0.0, 0.9), scale=(1.25, 1.25, 1.15))
    key_transform(obj, 12, loc=(0.0, 0.0, 0.14), rot=(0.0, 0.0, 1.5), scale=(1.05, 1.05, 1.35))
    key_transform(obj, 14, loc=(0.0, 0.0, 0.22), rot=(0.0, 0.0, 2.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 0.22), rot=(0.0, 0.0, 2.0), scale=HIDE_SCALE)


# ---------------------------------------------------------------------------
# STAGE 3: Rising Flame Column + Concentric Ground Shockwaves (F11 - F36)
# ---------------------------------------------------------------------------
def build_flame_column(col, fire_mat):
    bm = bmesh.new()
    z_steps = 28
    u_steps = 28
    height = 2.05
    grid = []
    for iz in range(z_steps + 1):
        t = iz / float(z_steps)
        z = t * height
        # Column profile: narrow base -> waist -> bulbous head -> rounded tip
        if t < 0.05:
            base_r = 0.24 * math.sin((t / 0.05) * math.pi * 0.5)
        elif t < 0.52:
            base_r = 0.24 + 0.10 * math.sin((t - 0.05) / 0.47 * math.pi)
        elif t < 0.92:
            base_r = 0.28 + 0.30 * math.sin((t - 0.52) / 0.40 * math.pi)
        else:
            base_r = 0.28 * max(0.02, math.cos(((t - 0.92) / 0.08) * math.pi * 0.5))

        row = []
        for iu in range(u_steps):
            ang = 2.0 * math.pi * iu / u_steps
            ribs = 1.0 + 0.24 * math.sin(ang * 5.0 + t * 9.0) + 0.14 * math.cos(ang * 8.0 - t * 12.0)
            r = base_r * ribs
            row.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iz in range(z_steps):
        for iu in range(u_steps):
            iun = (iu + 1) % u_steps
            bm.faces.new((grid[iz][iu], grid[iz][iun], grid[iz + 1][iun], grid[iz + 1][iu]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("FlameColumnMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        t = clamp01(co.z / height)
        r = math.hypot(co.x, co.y)
        heat = clamp01(0.96 - 0.22 * t - 0.45 * max(0.0, r - 0.22))
        edge = clamp01(0.25 + 0.75 * (r / 0.55))
        return (heat, edge, 0.45)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Flame_Column", mesh)
    link_obj(obj, col)

    # Shape key: MushroomSwell
    sk_basis = obj.shape_key_add(name="Basis", from_mix=False)
    sk_swell = obj.shape_key_add(name="MushroomSwell", from_mix=False)
    for i, v in enumerate(mesh.vertices):
        co = v.co.copy()
        t = clamp01(co.z / height)
        swell = smoothstep(0.42, 0.90, t)
        ang = math.atan2(co.y, co.x)
        flare = 1.0 + swell * (0.65 + 0.22 * math.sin(ang * 6.0 + t * 5.0))
        co.x *= flare
        co.y *= flare
        co.z += swell * 0.22
        sk_swell.data[i].co = co

    key_transform(obj, 1, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 10, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 11, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 0.1), scale=(0.45, 0.45, 0.35))
    key_transform(obj, 15, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 0.55), scale=(0.82, 0.82, 0.68))
    key_transform(obj, 20, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 1.10), scale=(1.05, 1.05, 1.02))
    key_transform(obj, 22, loc=(0.0, 0.0, 0.08), rot=(0.0, 0.0, 1.35), scale=(1.12, 1.12, 0.92))
    key_transform(obj, 24, loc=(0.0, 0.0, 0.30), rot=(0.0, 0.0, 1.65), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 0.30), rot=(0.0, 0.0, 1.65), scale=HIDE_SCALE)

    sk_swell.value = 0.0
    sk_swell.keyframe_insert("value", frame=11)
    sk_swell.value = 0.85
    sk_swell.keyframe_insert("value", frame=19)
    sk_swell.value = 1.0
    sk_swell.keyframe_insert("value", frame=23)


def build_shockwave_ring(name, inner_r, outer_r, rim_h, wave_freq, col, fire_mat, with_curl_sk=False):
    bm = bmesh.new()
    u_steps = 84
    v_steps = 10
    grid = []
    for iv in range(v_steps + 1):
        vt = iv / float(v_steps)  # 0 inner -> 1 outer
        row = []
        for iu in range(u_steps):
            ang = 2.0 * math.pi * iu / u_steps
            scallop = (
                1.0
                + 0.060 * math.sin(ang * wave_freq)
                + 0.045 * math.cos(ang * (wave_freq + 4.0) + 1.3)
                + 0.030 * math.sin(ang * 17.0 - 0.6)
            )
            r = (inner_r + (outer_r - inner_r) * vt) * scallop
            # Low ground-hugging fiery splash ripple
            z = 0.015 + rim_h * math.sin(vt * math.pi) * (0.72 + 0.28 * math.sin(ang * wave_freq + 0.5))
            if vt > 0.72:
                z += rim_h * 0.32 * ((vt - 0.72) / 0.28) * (0.5 + 0.5 * math.cos(ang * (wave_freq + 4.0) + 1.3))
            row.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iv in range(v_steps):
        for iu in range(u_steps):
            iun = (iu + 1) % u_steps
            bm.faces.new((grid[iv][iu], grid[iv][iun], grid[iv + 1][iun], grid[iv + 1][iu]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        r = math.hypot(co.x, co.y)
        vt = clamp01((r - inner_r) / max(0.05, outer_r - inner_r))
        heat = clamp01(0.94 - 0.52 * vt + 0.16 * smoothstep(0.03, 0.16, co.z))
        edge = clamp01(vt * 0.85 + 0.15)
        return (heat, edge, 0.6 if with_curl_sk else 0.25)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new(name, mesh)
    link_obj(obj, col)

    sk_curl = None
    if with_curl_sk:
        obj.shape_key_add(name="Basis", from_mix=False)
        sk_curl = obj.shape_key_add(name="CurlUp", from_mix=False)
        for i, v in enumerate(mesh.vertices):
            co = v.co.copy()
            r = math.hypot(co.x, co.y)
            ang = math.atan2(co.y, co.x)
            vt = clamp01((r - inner_r) / max(0.05, outer_r - inner_r))
            curl = smoothstep(0.45, 1.0, vt)
            co.z += curl * (0.09 + 0.05 * math.sin(ang * wave_freq))
            co.x *= 1.0 + curl * 0.06
            co.y *= 1.0 + curl * 0.06
            sk_curl.data[i].co = co

    return obj, sk_curl


def build_stage3(col, fire_mat):
    build_flame_column(col, fire_mat)

    ring_in, _ = build_shockwave_ring("Shockwave_Ring_Inner", 0.24, 0.44, 0.04, 7.0, col, fire_mat, False)
    key_transform(ring_in, 1, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(ring_in, 13, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(ring_in, 14, loc=(0.0, 0.0, 0.01), rot=(0.0, 0.0, 0.1), scale=(0.55, 0.55, 0.8))
    key_transform(ring_in, 20, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 0.5), scale=(1.12, 1.12, 1.05))
    key_transform(ring_in, 25, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 0.9), scale=(1.35, 1.35, 0.65))
    key_transform(ring_in, 27, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 1.1), scale=HIDE_SCALE)
    key_transform(ring_in, FRAME_END, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, 1.1), scale=HIDE_SCALE)

    ring_out, sk_curl = build_shockwave_ring("Shockwave_Ring_Outer", 0.50, 1.05, 0.075, 7.0, col, fire_mat, True)
    key_transform(ring_out, 1, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(ring_out, 14, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(ring_out, 15, loc=(0.0, 0.0, 0.01), rot=(0.0, 0.0, -0.1), scale=(0.45, 0.45, 0.7))
    key_transform(ring_out, 22, loc=(0.0, 0.0, 0.015), rot=(0.0, 0.0, -0.45), scale=(1.10, 1.10, 1.05))
    key_transform(ring_out, 28, loc=(0.0, 0.0, 0.015), rot=(0.0, 0.0, -0.80), scale=(1.32, 1.32, 1.05))
    key_transform(ring_out, 32, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, -1.05), scale=(1.42, 1.42, 0.65))
    key_transform(ring_out, 36, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, -1.25), scale=HIDE_SCALE)
    key_transform(ring_out, FRAME_END, loc=(0.0, 0.0, 0.02), rot=(0.0, 0.0, -1.25), scale=HIDE_SCALE)

    if sk_curl is not None:
        sk_curl.value = 0.0
        sk_curl.keyframe_insert("value", frame=15)
        sk_curl.value = 0.7
        sk_curl.keyframe_insert("value", frame=23)
        sk_curl.value = 1.0
        sk_curl.keyframe_insert("value", frame=30)


# ---------------------------------------------------------------------------
# STAGE 4: Apocalipsis Fiery Skull Climax (F21 - F32)
# ---------------------------------------------------------------------------
def skull_cavity_sdfs(nx, ny, nz):
    """Signed distance helpers on front face (-Y) for eyes, nostrils, and open maw.
    Negative values = inside the opening."""
    if ny > -0.12:
        return 1.0, 1.0, 1.0

    ax = abs(nx)

    # 1. Giant furious slanted eyes (◣ ◢): crisp triangular/almond wedge
    ex = (ax - 0.33) / 0.175
    ez_center = 0.055 + 0.30 * (ax - 0.18)
    ez = (nz - ez_center) / 0.115
    if ez > 0.0:
        ez *= 1.38  # sharp angry upper brow edge
    d_eye = math.hypot(ex, ez) - 1.0

    # 2. Twin vertical teardrop nostrils with protected central nasal septum (|nx| < 0.032)
    if ax < 0.032:
        d_nostril = 1.0
    else:
        nx_off = (ax - 0.095) / 0.036
        nz_off = (nz + 0.155) / 0.088
        d_nostril = math.hypot(nx_off, nz_off) - 1.0

    # 3. Wide grinning open mouth cavity between upper maxilla and chin
    mx = nx / 0.36
    mz = (nz + 0.43) / 0.165
    d_mouth = math.hypot(mx, mz) - 1.0

    return d_eye, d_nostril, d_mouth


def evaluate_skull_point(theta, phi):
    """Parametric sculpted fiery demonic skull centered at (0,0,0), facing -Y (phi=0)."""
    st = math.sin(theta)
    ct = math.cos(theta)
    sp = math.sin(phi)
    cp = math.cos(phi)

    nx = st * sp
    ny = -st * cp
    nz = ct

    # Classic skull proportions: wide billowing cranium dome, flared cheekbones, narrow jaw
    sx = 0.68
    sy = 0.46
    sz = 0.64

    if nz > 0.0:
        sx *= 1.0 + 0.10 * smoothstep(0.05, 0.50, nz) - 0.12 * smoothstep(0.65, 1.0, nz)
    else:
        sx *= 1.0 - 0.46 * smoothstep(-0.05, -0.95, nz)

    x = nx * sx
    y = ny * sy
    z = nz * sz

    front_mask = smoothstep(-0.05, 0.38, -ny)

    # 1. Billowing rounded fire-cloud cranium puffs flowing upward and slightly back
    pole_fade = smoothstep(0.0, 0.35, st)
    forehead_clean = 1.0 - 0.65 * smoothstep(0.25, 0.85, -ny) * smoothstep(0.55, -0.10, nz)
    crown_mask = smoothstep(0.15, 0.72, nz) * pole_fade * forehead_clean
    lobes = (
        0.075 * math.sin(phi * 5.0 + nz * 3.0)
        + 0.050 * math.cos(phi * 8.0 - nz * 4.0)
    )
    x += nx * crown_mask * lobes * 0.85
    y += (ny * lobes + 0.04) * crown_mask * 0.85
    z += nz * crown_mask * lobes * 1.15

    # Side cranium flame wisps
    side_puff = smoothstep(0.52, 0.90, abs(nx)) * smoothstep(0.05, 0.50, nz) * pole_fade
    x += (0.09 if nx >= 0 else -0.09) * side_puff

    # 2. Fierce overhanging V-shaped brow ridges right above the eyes
    brow_z = 0.16 + 0.22 * abs(nx)
    brow_band = math.exp(-((nz - brow_z) / 0.075) ** 2) * smoothstep(0.12, 0.60, -ny)
    brow_w = smoothstep(0.76, 0.0, abs(nx))
    y -= brow_band * brow_w * 0.15
    z += brow_band * brow_w * 0.02

    # 3. Flaring zygomatic cheekbones
    cheek_band = math.exp(-((nz + 0.14) / 0.10) ** 2) * math.exp(-((abs(nx) - 0.56) / 0.17) ** 2)
    x += (0.16 if nx >= 0 else -0.16) * cheek_band * smoothstep(-0.20, 0.45, -ny)
    y -= 0.11 * cheek_band * smoothstep(0.05, 0.55, -ny)

    # 4. Prominent nasal bridge between the eyes
    bridge = math.exp(-(nx / 0.052) ** 2) * math.exp(-((nz - 0.01) / 0.15) ** 2) * front_mask
    y -= bridge * 0.11

    # 5. Cheek flank molten flame drips
    drip_mask = smoothstep(0.42, 0.78, abs(nx)) * smoothstep(-0.18, -0.58, nz) * pole_fade
    z -= drip_mask * (0.12 + 0.08 * max(0.0, math.sin(phi * 9.0)))

    d_eye, d_nostril, d_mouth = skull_cavity_sdfs(nx, ny, nz)
    rim_dark = 0.0
    if min(d_eye, d_nostril, d_mouth) < 0.25:
        rim_dark = smoothstep(0.25, -0.05, min(d_eye, d_nostril, d_mouth)) * 0.48

    side_shade = 0.22 * smoothstep(0.35, 0.90, abs(nx))
    cheek_under = 0.16 * smoothstep(-0.08, -0.45, nz) * (1.0 - brow_band)
    heat = clamp01(0.76 + 0.16 * front_mask - 0.28 * crown_mask - side_shade - cheek_under - rim_dark + 0.18 * brow_band + 0.14 * cheek_band)
    edge = clamp01(crown_mask * 0.85 + cheek_band * 0.75 + side_puff * 0.80 + 0.12)
    return Vector((x, y, z)), heat, edge, (d_eye, d_nostril, d_mouth)


def _add_fang_cone(bm, tip_pos, base_pos, rx, ry, heat_list):
    """Add a sharp 4-sided/6-sided fiery 3D fang into bmesh."""
    segs = 6
    axis = (tip_pos - base_pos)
    h = axis.length
    if h < 1e-4:
        return
    z_dir = axis.normalized()
    up = Vector((0.0, -1.0, 0.0))
    if abs(z_dir.dot(up)) > 0.95:
        up = Vector((1.0, 0.0, 0.0))
    x_dir = z_dir.cross(up).normalized()
    y_dir = z_dir.cross(x_dir).normalized()

    base_verts = []
    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        co = base_pos + x_dir * (rx * math.cos(a)) + y_dir * (ry * math.sin(a))
        v = bm.verts.new(co)
        base_verts.append(v)
        heat_list.append((v, 0.92, 0.25))
    tip_v = bm.verts.new(tip_pos)
    heat_list.append((tip_v, 1.0, 0.50))

    for i in range(segs):
        inext = (i + 1) % segs
        bm.faces.new((base_verts[i], base_verts[inext], tip_v))
    bm.faces.new(base_verts[::-1])


def build_skull_cranium(col, fire_mat):
    bm = bmesh.new()
    theta_steps = 80
    phi_steps = 104

    verts_grid = []
    sdfs_grid = []
    heat_data = []

    top_v = bm.verts.new((0.0, 0.0, 0.58))
    heat_data.append((top_v, 0.62, 0.85))

    for it in range(1, theta_steps):
        theta = math.pi * it / float(theta_steps)
        row_v = []
        row_s = []
        for ip in range(phi_steps):
            phi = 2.0 * math.pi * ip / float(phi_steps)
            co, h, e, sdfs = evaluate_skull_point(theta, phi)
            v = bm.verts.new(co)
            row_v.append(v)
            row_s.append(sdfs)
            heat_data.append((v, h, e))
        verts_grid.append(row_v)
        sdfs_grid.append(row_s)

    bot_v = bm.verts.new((0.0, 0.04, -0.56))
    heat_data.append((bot_v, 0.35, 0.45))

    bm.verts.ensure_lookup_table()
    # Top cap
    for ip in range(phi_steps):
        ipn = (ip + 1) % phi_steps
        bm.faces.new((top_v, verts_grid[0][ip], verts_grid[0][ipn]))

    # Body quads — omit faces inside eye sockets, nostrils, and mouth opening!
    for it in range(len(verts_grid) - 1):
        for ip in range(phi_steps):
            ipn = (ip + 1) % phi_steps
            # Average SDF of quad corners
            s0 = sdfs_grid[it][ip]
            s1 = sdfs_grid[it + 1][ip]
            s2 = sdfs_grid[it + 1][ipn]
            s3 = sdfs_grid[it][ipn]
            eye_avg = 0.25 * (s0[0] + s1[0] + s2[0] + s3[0])
            nos_avg = 0.25 * (s0[1] + s1[1] + s2[1] + s3[1])
            mou_avg = 0.25 * (s0[2] + s1[2] + s2[2] + s3[2])
            if eye_avg < 0.0 or nos_avg < 0.0 or mou_avg < 0.0:
                continue
            bm.faces.new((
                verts_grid[it][ip],
                verts_grid[it + 1][ip],
                verts_grid[it + 1][ipn],
                verts_grid[it][ipn],
            ))

    # Bottom cap (exclude mouth opening if bottom reaches front)
    last_row = verts_grid[-1]
    for ip in range(phi_steps):
        ipn = (ip + 1) % phi_steps
        bm.faces.new((last_row[ip], bot_v, last_row[ipn]))

    # Remove disconnected loose verts created by skipped faces
    for v in list(bm.verts):
        if len(v.link_faces) == 0:
            bm.verts.remove(v)

    # Smooth boundary loop vertices (2 Laplacian passes) so eye/nostril/mouth contours are crisp curves
    boundary_edges = [e for e in bm.edges if len(e.link_faces) == 1]
    if boundary_edges:
        b_adj = {}
        for e in boundary_edges:
            v0, v1 = e.verts[0], e.verts[1]
            b_adj.setdefault(v0, []).append(v1)
            b_adj.setdefault(v1, []).append(v0)
        for _ in range(2):
            new_pos = {}
            for bv, nbrs in b_adj.items():
                if len(nbrs) == 2:
                    new_pos[bv] = 0.5 * bv.co + 0.25 * (nbrs[0].co + nbrs[1].co)
            for bv, pos in new_pos.items():
                bv.co = pos

        res_ext = bmesh.ops.extrude_edge_only(bm, edges=boundary_edges)
        ext_verts = [ele for ele in res_ext["geom"] if isinstance(ele, bmesh.types.BMVert)]
        for ev in ext_verts:
            ev.co.y += 0.15
            heat_data.append((ev, 0.18, 0.05))

    # Add 6 bold downward upper fangs + 6 upward lower fangs across the open maw!
    fang_xs = (-0.21, -0.13, -0.045, 0.045, 0.13, 0.21)
    for fx in fang_xs:
        f_len = 0.105 if abs(fx) < 0.16 else 0.085
        # Upper fang pointing down
        _add_fang_cone(
            bm,
            tip_pos=Vector((fx, -0.35, -0.255 - f_len)),
            base_pos=Vector((fx, -0.34, -0.205)),
            rx=0.028,
            ry=0.026,
            heat_list=heat_data,
        )
        # Lower fang pointing up (offset slightly inward)
        _add_fang_cone(
            bm,
            tip_pos=Vector((fx * 0.94, -0.33, -0.345 + f_len * 0.85)),
            base_pos=Vector((fx * 0.94, -0.33, -0.395)),
            rx=0.025,
            ry=0.024,
            heat_list=heat_data,
        )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    v_he = {}
    bm.verts.index_update()
    for v, h, e in heat_data:
        if v.is_valid:
            v_he[v.index] = (h, e)

    mesh = bpy.data.meshes.new("SkullCraniumMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    if "Col" in mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes["Col"])
    attr = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
    for idx in range(len(mesh.vertices)):
        h, e = v_he.get(idx, (0.7, 0.5))
        attr.data[idx].color = (h, e, 0.5, 1.0)
    mesh.color_attributes.active_color = attr
    mesh.color_attributes.render_color_index = 0

    obj = bpy.data.objects.new("Skull_Cranium", mesh)
    link_obj(obj, col)

    # Shape key: FlameFlicker (roaring crown & temple surge)
    obj.shape_key_add(name="Basis", from_mix=False)
    sk_flicker = obj.shape_key_add(name="FlameFlicker", from_mix=False)
    for i, v in enumerate(mesh.vertices):
        co = v.co.copy()
        h, e = v_he.get(i, (0.7, 0.5))
        ang = math.atan2(co.y, co.x)
        flare = e * 0.14
        co.x *= 1.0 + flare * (0.6 + 0.4 * math.sin(ang * 5.0))
        co.z += e * (0.11 + 0.08 * math.cos(co.x * 6.0))
        co.y += e * 0.06 * math.sin(co.z * 5.0)
        sk_flicker.data[i].co = co

    key_transform(obj, 1, loc=(0.0, 0.0, 1.92), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 20, loc=(0.0, 0.0, 1.92), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 21, loc=(0.0, 0.0, 1.76), rot=(0.08, 0.0, 0.0), scale=(0.65, 0.65, 0.65))
    key_transform(obj, 24, loc=(0.0, 0.0, 1.94), rot=(-0.03, 0.0, 0.0), scale=(1.06, 1.06, 1.08))
    key_transform(obj, 27, loc=(0.0, 0.0, 1.98), rot=(0.02, 0.0, 0.0), scale=(1.12, 1.12, 1.12))
    key_transform(obj, 30, loc=(0.0, 0.0, 2.04), rot=(-0.02, 0.0, 0.0), scale=(0.98, 0.98, 0.92))
    key_transform(obj, 32, loc=(0.0, 0.0, 2.16), rot=(-0.05, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 2.16), rot=(-0.05, 0.0, 0.0), scale=HIDE_SCALE)

    sk_flicker.value = 0.0
    sk_flicker.keyframe_insert("value", frame=21)
    sk_flicker.value = 0.95
    sk_flicker.keyframe_insert("value", frame=25)
    sk_flicker.value = 0.25
    sk_flicker.keyframe_insert("value", frame=27)
    sk_flicker.value = 1.0
    sk_flicker.keyframe_insert("value", frame=29)
    sk_flicker.value = 0.0
    sk_flicker.keyframe_insert("value", frame=32)


def build_skull_void_core(col, void_mat):
    """Dark charred inner skull volume directly behind the open eye, nostril, and mouth cutouts."""
    bm = bmesh.new()
    res = bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=20, radius=1.0)
    for v in res["verts"]:
        v.co = Vector((v.co.x * 0.44, v.co.y * 0.32 + 0.02, v.co.z * 0.46 - 0.06))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("SkullVoidCoreMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(void_mat)

    obj = bpy.data.objects.new("Skull_VoidCore", mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.0, 1.92), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 20, loc=(0.0, 0.0, 1.92), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 21, loc=(0.0, 0.0, 1.76), rot=(0.08, 0.0, 0.0), scale=(0.65, 0.65, 0.65))
    key_transform(obj, 24, loc=(0.0, 0.0, 1.94), rot=(-0.03, 0.0, 0.0), scale=(1.06, 1.06, 1.08))
    key_transform(obj, 27, loc=(0.0, 0.0, 1.98), rot=(0.02, 0.0, 0.0), scale=(1.12, 1.12, 1.12))
    key_transform(obj, 30, loc=(0.0, 0.0, 2.04), rot=(-0.02, 0.0, 0.0), scale=(0.98, 0.98, 0.92))
    key_transform(obj, 32, loc=(0.0, 0.0, 2.16), rot=(-0.05, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 2.16), rot=(-0.05, 0.0, 0.0), scale=HIDE_SCALE)


def build_skull_lower_jaw(col, fire_mat):
    """Sculpted fiery U-shaped lower jaw with upward fangs and dripping molten chin."""
    bm = bmesh.new()
    u_steps = 36
    v_steps = 12
    grid = []
    for iu in range(u_steps + 1):
        # Narrower horseshoe jaw beneath maxilla
        t = (iu / float(u_steps)) * math.pi - math.pi * 0.5
        cx = 0.24 * math.sin(t)
        cy = -0.34 * math.cos(t) + 0.01
        front_w = math.cos(t)
        row = []
        for iv in range(v_steps):
            ang = 2.0 * math.pi * iv / v_steps
            rx = 0.050 + 0.025 * front_w
            rz = 0.070 + 0.032 * front_w
            lx = rx * math.cos(ang) * math.cos(t)
            ly = rx * math.cos(ang) * math.sin(t)
            lz = rz * math.sin(ang)

            # Upward fangs along top rim facing front
            tooth = 0.0
            if math.sin(ang) > 0.30 and front_w > 0.40:
                for tc in (-0.18, -0.105, -0.035, 0.035, 0.105, 0.18):
                    tooth = max(tooth, math.exp(-((cx - tc) / 0.022) ** 2 * 2.6))
            lz += tooth * 0.125
            if math.sin(ang) < -0.35:
                drip = 0.08 * front_w * (0.6 + 0.4 * math.sin(t * 9.0))
                lz -= drip
            row.append(bm.verts.new((cx + lx, cy + ly, lz)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iu in range(u_steps):
        for iv in range(v_steps):
            ivn = (iv + 1) % v_steps
            bm.faces.new((grid[iu][iv], grid[iu + 1][iv], grid[iu + 1][ivn], grid[iu][ivn]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("SkullLowerJawMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        heat = clamp01(0.76 + 0.24 * smoothstep(-0.08, 0.12, co.z) - 0.25 * smoothstep(-0.02, -0.18, co.z))
        edge = clamp01(0.35 + 0.65 * smoothstep(0.0, -0.18, co.z))
        return (heat, edge, 0.72)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Skull_LowerJaw", mesh)
    link_obj(obj, col)

    # Jaw sits cleanly beneath upper fangs (~1.42-1.46) and snarls open
    key_transform(obj, 1, loc=(0.0, -0.02, 1.44), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 20, loc=(0.0, -0.02, 1.44), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 21, loc=(0.0, -0.02, 1.36), rot=(0.05, 0.0, 0.0), scale=(0.65, 0.65, 0.65))
    key_transform(obj, 24, loc=(0.0, -0.03, 1.43), rot=(0.22, 0.0, 0.0), scale=(1.06, 1.06, 1.06))
    key_transform(obj, 27, loc=(0.0, -0.02, 1.42), rot=(0.32, 0.0, 0.0), scale=(1.12, 1.12, 1.12))
    key_transform(obj, 30, loc=(0.0, -0.02, 1.50), rot=(0.10, 0.0, 0.0), scale=(0.95, 0.95, 0.90))
    key_transform(obj, 32, loc=(0.0, -0.02, 1.66), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, -0.02, 1.66), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)


def build_skull_neck(col, fire_mat):
    """Twisted molten fire spine connecting jaw (~1.35) down to ground center (~0.06)."""
    bm = bmesh.new()
    z_steps = 22
    u_steps = 20
    h = 1.42
    grid = []
    for iz in range(z_steps + 1):
        t = iz / float(z_steps)
        z = t * h
        # Wide root flare at ground -> narrow twisted waist -> widens under jaw
        base_r = 0.28 * (1.0 - t) ** 2 + 0.14 * math.sin(t * math.pi) + 0.20 * (t ** 2)
        cx = 0.04 * math.sin(t * math.pi * 2.5)
        cy = 0.05 * math.cos(t * math.pi * 2.0)
        row = []
        for iu in range(u_steps):
            ang = 2.0 * math.pi * iu / u_steps
            ribs = 1.0 + 0.25 * math.sin(ang * 4.0 + t * 10.0)
            r = base_r * ribs
            row.append(bm.verts.new((cx + r * math.cos(ang), cy + r * math.sin(ang), z)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iz in range(z_steps):
        for iu in range(u_steps):
            iun = (iu + 1) % u_steps
            bm.faces.new((grid[iz][iu], grid[iz][iun], grid[iz + 1][iun], grid[iz + 1][iu]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("SkullNeckMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        t = clamp01(co.z / h)
        r = math.hypot(co.x, co.y)
        heat = clamp01(0.86 - 0.18 * abs(t - 0.5) - 0.45 * max(0.0, r - 0.14))
        edge = clamp01(0.25 + 0.75 * (r / 0.30))
        return (heat, edge, 0.2)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Skull_Neck", mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 20, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 21, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.0), scale=(0.8, 0.8, 0.85))
    key_transform(obj, 25, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.25), scale=(1.05, 1.05, 1.04))
    key_transform(obj, 29, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.50), scale=(0.95, 0.95, 1.02))
    key_transform(obj, 32, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.70), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.02, 0.04), rot=(0.0, 0.0, 0.70), scale=HIDE_SCALE)


def build_skull_arc(name, sign_x, col, fire_mat):
    """Sweeping turbulent 3D flame tendril curling outward and whipping up from skull temples."""
    bm = bmesh.new()
    segs = 32
    rings = 12
    grid = []
    for i in range(segs + 1):
        t = i / float(segs)
        # Thicker organic ribbon sweeping outward from upper cheekbones/temples then curling up
        cx = sign_x * (0.56 + 0.62 * math.sin(t * math.pi * 0.72) + 0.08 * math.sin(t * 9.0))
        cy = -0.02 + 0.16 * math.sin(t * math.pi) + 0.05 * math.cos(t * 7.0)
        cz = 1.94 + 0.78 * (t ** 1.08) + 0.05 * math.sin(t * 8.0)
        rad = (0.085 * ((1.0 - t) ** 0.70) + 0.014) * (1.0 + 0.18 * math.sin(t * 12.0))
        row = []
        for j in range(rings):
            a = 2.0 * math.pi * j / rings
            r_mod = rad * (1.0 + 0.26 * math.sin(a * 3.0 + t * 9.0))
            row.append(bm.verts.new((cx + r_mod * math.cos(a) * 0.70, cy + r_mod * math.cos(a) * 0.85, cz + r_mod * math.sin(a))))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for i in range(segs):
        for j in range(rings):
            jn = (j + 1) % rings
            bm.faces.new((grid[i][j], grid[i][jn], grid[i + 1][jn], grid[i + 1][j]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        dist = clamp01((abs(co.x) - 0.42) / 0.78)
        heat = clamp01(0.88 - 0.55 * dist)
        edge = clamp01(0.45 + 0.55 * dist)
        return (heat, edge, 0.85 if sign_x > 0 else 0.35)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new(name, mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 22, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 24, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(0.80, 0.80, 0.80))
    key_transform(obj, 27, loc=(0.0, 0.0, 0.05), rot=(0.0, sign_x * -0.06, 0.0), scale=(1.12, 1.12, 1.12))
    key_transform(obj, 30, loc=(0.0, 0.0, 0.12), rot=(0.0, sign_x * -0.12, 0.0), scale=(1.18, 1.18, 1.05))
    key_transform(obj, 32, loc=(0.0, 0.0, 0.20), rot=(0.0, sign_x * -0.18, 0.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 0.20), rot=(0.0, sign_x * -0.18, 0.0), scale=HIDE_SCALE)


def build_stage4(col, fire_mat, void_mat):
    build_skull_cranium(col, fire_mat)
    build_skull_void_core(col, void_mat)
    build_skull_lower_jaw(col, fire_mat)
    build_skull_neck(col, fire_mat)
    build_skull_arc("Skull_Arc_L", -1.0, col, fire_mat)
    build_skull_arc("Skull_Arc_R", 1.0, col, fire_mat)


# ---------------------------------------------------------------------------
# STAGE 5: Hollowing Fire Arch, Ground Vortex & Falling Fire Pillars (F30 - F43)
# ---------------------------------------------------------------------------
def build_collapse_arch(col, fire_mat):
    """Curved inverted-bowl overhead canopy that hollows upward into a glowing horseshoe arch."""
    bm = bmesh.new()
    u_steps = 48
    v_steps = 18
    grid = []
    # Parametric inverted dome-arch: center high (+0.38), outer rim curving downward (-0.32 drop)
    for iv in range(v_steps + 1):
        vt = iv / float(v_steps)
        ang_cross = vt * 2.0 * math.pi
        row = []
        for iu in range(u_steps):
            phi = 2.0 * math.pi * iu / u_steps
            arch_r = 0.66 + 0.30 * math.cos(ang_cross) + 0.09 * math.sin(phi * 6.0)
            center_fill = max(0.0, math.cos(ang_cross + math.pi))
            r = max(0.05, arch_r * (1.0 - 0.90 * center_fill))
            # Outer rim drops downward so canopy reads as a real curved arch, not a flat disk!
            dome_curve = -0.34 * smoothstep(0.45, 1.05, r)
            arch_z = 0.20 * math.sin(ang_cross) + 0.16 * (1.0 - math.cos(ang_cross))
            z = arch_z + 0.38 * center_fill + dome_curve + 0.05 * math.sin(phi * 8.0)
            row.append(bm.verts.new((r * math.cos(phi), r * math.sin(phi), z)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iv in range(v_steps):
        for iu in range(u_steps):
            iun = (iu + 1) % u_steps
            bm.faces.new((grid[iv][iu], grid[iv][iun], grid[iv + 1][iun], grid[iv + 1][iu]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("CollapseArchMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        r = math.hypot(co.x, co.y)
        heat = clamp01(0.95 - 0.38 * smoothstep(0.45, 1.05, r) + 0.15 * smoothstep(0.0, 0.45, co.z))
        edge = clamp01(0.30 + 0.70 * smoothstep(0.35, 1.0, r))
        return (heat, edge, 0.55)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Collapse_Arch", mesh)
    link_obj(obj, col)

    # Shape key: HollowOut -> hollows underside upward while preserving downward-curving outer arch
    obj.shape_key_add(name="Basis", from_mix=False)
    sk_hollow = obj.shape_key_add(name="HollowOut", from_mix=False)
    for i, v in enumerate(mesh.vertices):
        co = v.co.copy()
        r = math.hypot(co.x, co.y)
        phi = math.atan2(co.y, co.x)
        inner_push = smoothstep(0.68, 0.06, r)
        new_r = r + inner_push * 0.56
        scale_xy = new_r / max(0.05, r)
        co.x *= scale_xy
        co.y *= scale_xy
        # Crown stays high, outer rim drapes down -0.35m for iconic curved arch silhouette
        rim_drop = -0.36 * smoothstep(0.65, 1.08, new_r)
        co.z = co.z * 0.62 + 0.36 + rim_drop + 0.04 * math.sin(phi * 7.0)
        sk_hollow.data[i].co = co

    key_transform(obj, 1, loc=(0.0, 0.0, 2.10), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 29, loc=(0.0, 0.0, 2.10), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 30, loc=(0.0, 0.0, 2.10), rot=(0.0, 0.0, 0.0), scale=(0.95, 0.95, 0.95))
    key_transform(obj, 34, loc=(0.0, 0.0, 2.24), rot=(0.0, 0.0, 0.25), scale=(1.10, 1.10, 0.90))
    key_transform(obj, 39, loc=(0.0, 0.0, 2.42), rot=(0.0, 0.0, 0.55), scale=(1.16, 1.16, 0.82))
    key_transform(obj, 42, loc=(0.0, 0.0, 2.55), rot=(0.0, 0.0, 0.80), scale=(1.20, 1.20, 0.70))
    key_transform(obj, 43, loc=(0.0, 0.0, 2.65), rot=(0.0, 0.0, 0.90), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 2.65), rot=(0.0, 0.0, 0.90), scale=HIDE_SCALE)

    sk_hollow.value = 0.0
    sk_hollow.keyframe_insert("value", frame=30)
    sk_hollow.value = 0.65
    sk_hollow.keyframe_insert("value", frame=35)
    sk_hollow.value = 1.0
    sk_hollow.keyframe_insert("value", frame=41)


def build_fire_streak(name, height, radius, phase_val, fire_mat):
    bm = bmesh.new()
    z_steps = 16
    u_steps = 10
    grid = []
    for iz in range(z_steps + 1):
        t = iz / float(z_steps)
        z = (t - 0.5) * height
        r = radius * math.sin(max(0.04, t) * math.pi * 0.92 + 0.12)
        row = []
        for iu in range(u_steps):
            ang = 2.0 * math.pi * iu / u_steps
            wob = 1.0 + 0.15 * math.sin(ang * 3.0 + t * 7.0)
            row.append(bm.verts.new((r * wob * math.cos(ang), r * wob * math.sin(ang), z)))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for iz in range(z_steps):
        for iu in range(u_steps):
            iun = (iu + 1) % u_steps
            bm.faces.new((grid[iz][iu], grid[iz][iun], grid[iz + 1][iun], grid[iz + 1][iu]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        t = clamp01((co.z / height) + 0.5)
        heat = clamp01(0.88 - 0.48 * abs(t - 0.55))
        edge = clamp01(0.35 + 0.65 * abs(t - 0.5) * 2.0)
        return (heat, edge, phase_val)

    assign_vertex_colors(mesh, col_fn)
    return bpy.data.objects.new(name, mesh)


def build_ground_vortex(col, fire_mat):
    """Swirling flame crescent/whip dancing near ground center during F31-F42."""
    bm = bmesh.new()
    segs = 28
    rings = 10
    grid = []
    for i in range(segs + 1):
        t = i / float(segs)
        ang = t * math.pi * 1.55
        r = 0.12 + 0.34 * t
        cx = r * math.cos(ang)
        cy = r * math.sin(ang)
        cz = 0.08 + 0.38 * (t ** 1.15)
        rad = 0.075 * math.sin(t * math.pi * 0.9 + 0.15)
        row = []
        for j in range(rings):
            a = 2.0 * math.pi * j / rings
            row.append(bm.verts.new((cx + rad * math.cos(a), cy + rad * math.sin(a), cz + rad * 0.7 * math.sin(a))))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for i in range(segs):
        for j in range(rings):
            jn = (j + 1) % rings
            bm.faces.new((grid[i][j], grid[i][jn], grid[i + 1][jn], grid[i + 1][j]))
    bm.faces.new(grid[0][::-1])
    bm.faces.new(grid[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("GroundVortexMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    def col_fn(co, _n):
        t = clamp01(co.z / 0.48)
        return (clamp01(0.95 - 0.35 * t), clamp01(0.3 + 0.7 * t), 0.4)

    assign_vertex_colors(mesh, col_fn)
    obj = bpy.data.objects.new("Ground_Vortex", mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.0, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 30, loc=(0.0, 0.0, 0.04), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 31, loc=(0.0, 0.0, 0.04), rot=(0.0, 0.0, 0.2), scale=(0.8, 0.8, 0.8))
    key_transform(obj, 36, loc=(0.0, 0.0, 0.06), rot=(0.0, 0.0, 3.2), scale=(1.15, 1.15, 1.10))
    key_transform(obj, 40, loc=(0.0, 0.0, 0.08), rot=(0.0, 0.0, 6.0), scale=(0.90, 0.90, 0.85))
    key_transform(obj, 43, loc=(0.0, 0.0, 0.10), rot=(0.0, 0.0, 8.0), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 0.10), rot=(0.0, 0.0, 8.0), scale=HIDE_SCALE)


def build_stage5(col, fire_mat):
    build_collapse_arch(col, fire_mat)
    build_ground_vortex(col, fire_mat)

    # 8 tall vertical molten fire streaks around perimeter
    streak_specs = [
        (-0.98, -0.22, 0.95, 1.95, 0.048, 30, 41),
        (0.96, -0.25, 1.02, 2.05, 0.050, 30, 42),
        (-0.68, -0.58, 0.88, 2.25, 0.044, 31, 42),
        (0.72, -0.52, 0.92, 2.35, 0.046, 31, 43),
        (-0.42, 0.72, 0.86, 1.85, 0.042, 30, 40),
        (0.45, 0.75, 0.90, 1.90, 0.042, 31, 41),
        (-0.88, 0.45, 1.05, 2.15, 0.046, 31, 42),
        (0.84, 0.48, 1.00, 2.10, 0.046, 30, 41),
    ]
    for idx, (sx, sy, rad_scale, h, r, f_on, f_off) in enumerate(streak_specs, start=1):
        name = f"Streak_{idx:02d}"
        obj = build_fire_streak(name, h, r, (idx / 8.0), fire_mat)
        link_obj(obj, col)
        x = sx * rad_scale
        y = sy * rad_scale
        z_start = 1.55
        z_end = 0.72
        key_transform(obj, 1, loc=(x, y, z_start), scale=HIDE_SCALE)
        key_transform(obj, f_on - 1, loc=(x, y, z_start), scale=HIDE_SCALE)
        key_transform(obj, f_on, loc=(x, y, z_start), scale=(0.85, 0.85, 0.45))
        f_mid = f_on + (f_off - f_on) // 2
        key_transform(obj, f_mid, loc=(x, y, (z_start + z_end) * 0.5), scale=(1.15, 1.15, 1.10))
        key_transform(obj, f_off - 2, loc=(x, y, z_end + 0.12), scale=(0.90, 0.90, 0.95))
        key_transform(obj, f_off, loc=(x, y, z_end), scale=HIDE_SCALE)
        key_transform(obj, FRAME_END, loc=(x, y, z_end), scale=HIDE_SCALE)


# ---------------------------------------------------------------------------
# STAGE 6: Final Dissipation & Embers (F41 - F48)
# ---------------------------------------------------------------------------
def build_dissipation_crown(col, fire_mat):
    bm = bmesh.new()
    segs = 36
    rings = 8
    grid = []
    for i in range(segs):
        phi = 2.0 * math.pi * i / segs
        r = 0.88 + 0.14 * math.sin(phi * 5.0)
        cx = r * math.cos(phi)
        cy = r * math.sin(phi)
        cz = 0.08 * math.cos(phi * 4.0)
        rad = 0.055 * (0.65 + 0.35 * math.sin(phi * 7.0))
        row = []
        for j in range(rings):
            a = 2.0 * math.pi * j / rings
            row.append(bm.verts.new((cx + rad * math.cos(a), cy + rad * math.cos(a) * 0.5, cz + rad * math.sin(a))))
        grid.append(row)

    bm.verts.ensure_lookup_table()
    for i in range(segs):
        inext = (i + 1) % segs
        for j in range(rings):
            jn = (j + 1) % rings
            bm.faces.new((grid[i][j], grid[inext][j], grid[inext][jn], grid[i][jn]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("DissipationCrownMesh")
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh)
    mesh.materials.append(fire_mat)

    assign_vertex_colors(mesh, lambda co, _n: (0.62, 0.95, 0.7))
    obj = bpy.data.objects.new("Dissipation_Crown", mesh)
    link_obj(obj, col)

    key_transform(obj, 1, loc=(0.0, 0.0, 2.68), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 40, loc=(0.0, 0.0, 2.68), rot=(0.0, 0.0, 0.0), scale=HIDE_SCALE)
    key_transform(obj, 41, loc=(0.0, 0.0, 2.70), rot=(0.0, 0.0, 0.1), scale=(1.05, 1.05, 0.95))
    key_transform(obj, 44, loc=(0.0, 0.0, 2.84), rot=(0.0, 0.0, 0.4), scale=(1.12, 1.12, 0.55))
    key_transform(obj, 46, loc=(0.0, 0.0, 2.95), rot=(0.0, 0.0, 0.6), scale=HIDE_SCALE)
    key_transform(obj, FRAME_END, loc=(0.0, 0.0, 2.95), rot=(0.0, 0.0, 0.6), scale=HIDE_SCALE)


def build_stage6(col, fire_mat):
    build_dissipation_crown(col, fire_mat)

    for idx in range(1, 11):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.055)
        for v in bm.verts:
            v.co.z *= 1.65
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new(f"Ember_{idx:02d}Mesh")
        bm.to_mesh(mesh)
        bm.free()
        set_smooth(mesh)
        mesh.materials.append(fire_mat)
        assign_vertex_colors(mesh, lambda _co, _n, p=idx/10.0: (0.85, 0.90, p))

        obj = bpy.data.objects.new(f"Ember_{idx:02d}", mesh)
        link_obj(obj, col)
        ang = (idx / 10.0) * math.tau + 0.3
        r0 = 0.35 + 0.45 * ((idx * 3) % 5) / 4.0
        z0 = 0.65 + 1.45 * ((idx * 7) % 5) / 4.0
        x0, y0 = r0 * math.cos(ang), r0 * math.sin(ang)
        x1, y1 = (r0 + 0.45) * math.cos(ang + 0.3), (r0 + 0.45) * math.sin(ang + 0.3)
        z1 = z0 + 0.85

        key_transform(obj, 1, loc=(x0, y0, z0), scale=HIDE_SCALE)
        key_transform(obj, 39, loc=(x0, y0, z0), scale=HIDE_SCALE)
        key_transform(obj, 41, loc=(x0, y0, z0 + 0.15), rot=(0.3 * idx, 0.2, ang), scale=(1.0, 1.0, 1.0))
        key_transform(obj, 45, loc=((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5), rot=(0.8 * idx, 0.6, ang + 0.5), scale=(0.65, 0.65, 0.65))
        key_transform(obj, 48, loc=(x1, y1, z1), rot=(1.4 * idx, 1.0, ang + 1.0), scale=HIDE_SCALE)


# ---------------------------------------------------------------------------
# STUDIO + RENDERING + EXPORT
# ---------------------------------------------------------------------------
def build_studio(col):
    # Subtle dark backdrop plane behind VFX (positive +Y) for Cycles contrast
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=6.0)
    mesh = bpy.data.meshes.new("StudioBackdropMesh")
    bm.to_mesh(mesh)
    bm.free()
    mat = bpy.data.materials.new("Mat_Studio_Dark")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.012, 0.012, 0.018, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.95
    mesh.materials.append(mat)

    bg = bpy.data.objects.new("Studio_Backdrop", mesh)
    bg.location = (0.0, 2.8, 1.5)
    bg.rotation_euler = (math.pi * 0.5, 0.0, 0.0)
    link_obj(bg, col)

    # Dark floor disk
    bm_f = bmesh.new()
    bmesh.ops.create_circle(bm_f, cap_ends=True, radius=3.5, segments=32)
    f_mesh = bpy.data.meshes.new("StudioFloorMesh")
    bm_f.to_mesh(f_mesh)
    bm_f.free()
    f_mesh.materials.append(mat)
    fl = bpy.data.objects.new("Studio_Floor", f_mesh)
    fl.location = (0.0, 0.0, 0.0)
    link_obj(fl, col)

    # Key/fill light to read 3D normal curvature cleanly in renders
    light_data = bpy.data.lights.new("Studio_KeyLight", type="AREA")
    light_data.energy = 28.0
    light_data.size = 3.0
    light_obj = bpy.data.objects.new("Studio_KeyLight", light_data)
    light_obj.location = (-2.6, -3.4, 3.6)
    light_obj.rotation_euler = (math.radians(52), 0.0, math.radians(-35))
    link_obj(light_obj, col)

    cam_data = bpy.data.cameras.new("Studio_Camera")
    cam_data.lens = 38.0
    cam_obj = bpy.data.objects.new("Studio_Camera", cam_data)
    cam_obj.location = (0.0, -4.6, 1.75)
    direction = Vector((0.0, 0.0, 1.38)) - cam_obj.location
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    link_obj(cam_obj, col)
    bpy.context.scene.camera = cam_obj
    return cam_obj


def configure_scene_and_world():
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = FRAME_START
    scene.frame_end = FRAME_END
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12
    scene.cycles.use_denoising = False
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.get("World") or bpy.data.worlds.new("World")
    scene.world = world
    world.use_nodes = True
    bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs[0].default_value = (0.01, 0.01, 0.015, 1.0)
        bg.inputs[1].default_value = 1.0


def export_vfx_glb(vfx_collections):
    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for col in vfx_collections:
        for obj in col.objects:
            obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_animations=True,
        export_animation_mode="ACTIVE_ACTIONS",
        export_nla_strips=False,
        export_nla_strips_merged_animation_name="Apocalipsis",
        export_bake_animation=True,
        export_optimize_animation_size=False,
        export_anim_slide_to_zero=True,
        export_morph=True,
        export_morph_animation=True,
    )
    print(f"Exported GLB -> {GLB_OUT} ({os.path.getsize(GLB_OUT)} bytes)")


def render_previews(cam_obj):
    os.makedirs(SCRATCH_RENDERS, exist_ok=True)
    scene = bpy.context.scene
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100

    frames = [2, 6, 9, 13, 17, 20, 23, 26, 29, 33, 37, 42]
    tiles = []
    for f in frames:
        scene.frame_set(f)
        out_p = os.path.join(SCRATCH_RENDERS, f"f_{f:02d}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        tiles.append((f, Image.open(out_p).convert("RGBA")))

    # Stitch 4x3 contact sheet
    cw, ch = 256, 256
    pad_y = 24
    sheet = Image.new("RGBA", (4 * (cw + 8) + 8, 3 * (ch + pad_y) + 8), (16, 16, 22, 255))
    draw = ImageDraw.Draw(sheet)
    for idx, (f, im) in enumerate(tiles):
        r, c = divmod(idx, 4)
        x = 8 + c * (cw + 8)
        y = 8 + r * (ch + pad_y)
        sheet.paste(im, (x, y), im)
        draw.text((x + 6, y + ch + 4), f"Frame {f:02d} ({(f-1)/FPS:.2f}s)", fill=(255, 220, 120, 255))
    os.makedirs(os.path.dirname(PREVIEW_SHEET_OUT), exist_ok=True)
    sheet.save(PREVIEW_SHEET_OUT)
    print(f"Saved preview sheet -> {PREVIEW_SHEET_OUT}")

    # Render Frame 26 from 3 angles (Front, 3/4 Right, Profile Side)
    scene.frame_set(26)
    scene.render.resolution_x = 384
    scene.render.resolution_y = 384
    angle_specs = [
        ("Front", Vector((0.0, -4.4, 1.78))),
        ("3/4 Right", Vector((3.0, -3.2, 2.05))),
        ("Profile Side", Vector((4.3, 0.0, 1.85))),
    ]
    angle_tiles = []
    orig_loc = cam_obj.location.copy()
    orig_rot = cam_obj.rotation_euler.copy()
    target = Vector((0.0, 0.0, 1.48))
    for label, pos in angle_specs:
        cam_obj.location = pos
        cam_obj.rotation_euler = (target - pos).to_track_quat("-Z", "Y").to_euler()
        out_p = os.path.join(SCRATCH_RENDERS, f"angle_{label.replace('/', '_').replace(' ', '_')}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        angle_tiles.append((label, Image.open(out_p).convert("RGBA")))
    cam_obj.location = orig_loc
    cam_obj.rotation_euler = orig_rot

    ang_sheet = Image.new("RGBA", (3 * (384 + 10) + 10, 384 + 34), (16, 16, 22, 255))
    ang_draw = ImageDraw.Draw(ang_sheet)
    for idx, (label, im) in enumerate(angle_tiles):
        x = 10 + idx * (384 + 10)
        ang_sheet.paste(im, (x, 10), im)
        ang_draw.text((x + 8, 398), f"Frame 26 — {label}", fill=(255, 220, 120, 255))
    os.makedirs(os.path.dirname(ANGLES_SHEET_OUT), exist_ok=True)
    ang_sheet.save(ANGLES_SHEET_OUT)
    print(f"Saved skull angles sheet -> {ANGLES_SHEET_OUT}")


def main():
    clear_scene()
    configure_scene_and_world()

    fire_mat = create_fire_material()
    void_mat = create_void_material()

    c1 = make_collection("01_Stage1_Sparks")
    c2 = make_collection("02_Stage2_Ignition")
    c3 = make_collection("03_Stage3_Column_Shockwave")
    c4 = make_collection("04_Stage4_Apocalipsis_Skull")
    c5 = make_collection("05_Stage5_Arch_Streaks")
    c6 = make_collection("06_Stage6_Dissipation")
    c7 = make_collection("07_Studio")

    build_stage1(c1, fire_mat)
    build_stage2(c2, fire_mat)
    build_stage3(c3, fire_mat)
    build_stage4(c4, fire_mat, void_mat)
    build_stage5(c5, fire_mat)
    build_stage6(c6, fire_mat)
    cam_obj = build_studio(c7)

    bpy.context.scene.frame_set(26)
    os.makedirs(os.path.dirname(BLEND_OUT), exist_ok=True)
    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"Saved blend -> {BLEND_OUT}")

    export_vfx_glb([c1, c2, c3, c4, c5, c6])
    render_previews(cam_obj)


if __name__ == "__main__":
    main()
