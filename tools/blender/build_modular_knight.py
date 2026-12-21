"""Build a game-ready modular knight character in Blender.

Creates:
- 00_Rig: Character_Armature (shared humanoid skeleton at world origin)
- 01_Base_Character: Base_Body (muscular bare-chested male) + Base_Leather_Briefs
- 02_Modular_Armor: Armor_Chestplate, Armor_Gauntlets, Armor_Greaves, Armor_Boots
  (deformable meshes bound to Character_Armature with weights transferred from Base_Body)
- 03_Modular_Attachments: Helmet_Knight, Weapon_Sword, Weapon_Shield
  (rigid equipment bone-parented to Head, Hand.R, Forearm.L sockets)
- 04_Modular_Rack_Preview: Linked-mesh showcase copies arranged beside the base character
- 05_Studio: 3-point lighting and framing camera

Saves:
- art/blender/modular_knight.blend
"""

import math
import os
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector, kdtree


REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUTPUT_DIR = os.path.join(REPO_ROOT, "art", "blender")
BLEND_PATH = os.path.join(OUTPUT_DIR, "modular_knight.blend")

# Bone layout in world space (character faces -Y, +X is character left, +Z is up)
BONE_SPECS = {
    "Root": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.22), None, False),
    "Pelvis": ((0.0, 0.0, 0.93), (0.0, 0.0, 1.05), "Root", True),
    "Spine_01": ((0.0, 0.0, 1.05), (0.0, 0.01, 1.21), "Pelvis", True),
    "Spine_02": ((0.0, 0.01, 1.21), (0.0, 0.015, 1.36), "Spine_01", True),
    "Chest": ((0.0, 0.015, 1.36), (0.0, 0.0, 1.54), "Spine_02", True),
    "Neck": ((0.0, 0.0, 1.54), (0.0, 0.0, 1.63), "Chest", True),
    "Head": ((0.0, 0.0, 1.63), (0.0, 0.0, 1.84), "Neck", True),
    "UpperArm.L": ((0.22, 0.015, 1.45), (0.43, 0.035, 1.24), "Chest", True),
    "Forearm.L": ((0.43, 0.035, 1.24), (0.60, 0.005, 1.04), "UpperArm.L", True),
    "Hand.L": ((0.60, 0.005, 1.04), (0.69, -0.015, 0.94), "Forearm.L", True),
    "UpperArm.R": ((-0.22, 0.015, 1.45), (-0.43, 0.035, 1.24), "Chest", True),
    "Forearm.R": ((-0.43, 0.035, 1.24), (-0.60, 0.005, 1.04), "UpperArm.R", True),
    "Hand.R": ((-0.60, 0.005, 1.04), (-0.69, -0.015, 0.94), "Forearm.R", True),
    "Thigh.L": ((0.138, 0.0, 0.93), (0.148, -0.01, 0.50), "Pelvis", True),
    "Shin.L": ((0.148, -0.01, 0.50), (0.152, 0.02, 0.085), "Thigh.L", True),
    "Foot.L": ((0.152, 0.02, 0.085), (0.152, -0.11, 0.025), "Shin.L", True),
    "Thigh.R": ((-0.138, 0.0, 0.93), (-0.148, -0.01, 0.50), "Pelvis", True),
    "Shin.R": ((-0.148, -0.01, 0.50), (-0.152, 0.02, 0.085), "Thigh.R", True),
    "Foot.R": ((-0.152, 0.02, 0.085), (-0.152, -0.11, 0.025), "Shin.R", True),
}


def diag_scale_matrix(sx, sy, sz):
    """Return a 4x4 non-uniform scale matrix along X, Y, Z."""
    return Matrix.Diagonal((sx, sy, sz, 1.0))


def clear_scene():
    """Safely remove existing objects and unused datablocks without resetting addons."""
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
    for block_group in (
        bpy.data.meshes,
        bpy.data.materials,
        bpy.data.armatures,
        bpy.data.metaballs,
        bpy.data.cameras,
        bpy.data.lights,
    ):
        for item in list(block_group):
            if item.users == 0:
                block_group.remove(item)


def get_or_create_collection(name, parent=None):
    """Create or retrieve a collection and link it under parent or scene root."""
    if name in bpy.data.collections:
        return bpy.data.collections[name]
    col = bpy.data.collections.new(name)
    target = parent if parent is not None else bpy.context.scene.collection
    target.children.link(col)
    return col


def link_exclusively(obj, collection):
    """Link object exclusively to the target collection."""
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    collection.objects.link(obj)


def set_smooth_shading(mesh):
    """Enable smooth shading across all polygons."""
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()


def create_pbr_material(name, base_color, metallic=0.0, roughness=0.5, specular=0.5):
    """Create a Principled BSDF material looked up by node type."""
    mat = bpy.data.materials.new(name=name)
    if hasattr(mat, "use_nodes") and not mat.use_nodes:
        mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    if "Base Color" in bsdf.inputs:
        bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metallic
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    elif "Specular" in bsdf.inputs:
        bsdf.inputs["Specular"].default_value = specular
    return mat


def create_chainmail_material():
    """Build metallic gunmetal iron material for 3D interlocking chain links."""
    return create_pbr_material("Mat_Chainmail", (0.28, 0.31, 0.35), metallic=0.90, roughness=0.34, specular=0.55)


def create_materials():
    """Build shared PBR materials for skin tones, leather, steel, armor sets, and environment."""
    skin_copper = create_pbr_material("Mat_Skin_Copper", (0.36, 0.16, 0.09), metallic=0.0, roughness=0.46, specular=0.42)
    skin_copper.use_fake_user = True

    window_glow = create_pbr_material("Mat_Env_Window_Glow", (0.95, 0.65, 0.22), metallic=0.0, roughness=0.25, specular=0.50)
    bsdf_w = next(n for n in window_glow.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    if "Emission Color" in bsdf_w.inputs:
        bsdf_w.inputs["Emission Color"].default_value = (1.0, 0.68, 0.24, 1.0)
    if "Emission Strength" in bsdf_w.inputs:
        bsdf_w.inputs["Emission Strength"].default_value = 0.35

    arcane_crystal = create_pbr_material("Mat_Arcane_Crystal", (0.28, 0.78, 1.0), metallic=0.15, roughness=0.20, specular=0.70)
    bsdf_ac = next(n for n in arcane_crystal.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    if "Emission Color" in bsdf_ac.inputs:
        bsdf_ac.inputs["Emission Color"].default_value = (0.35, 0.85, 1.0, 1.0)
    if "Emission Strength" in bsdf_ac.inputs:
        bsdf_ac.inputs["Emission Strength"].default_value = 1.6

    return {
        "skin_tan": create_pbr_material("Mat_Skin_Tan", (0.58, 0.36, 0.24), metallic=0.0, roughness=0.50, specular=0.40),
        "skin_fair": create_pbr_material("Mat_Skin_Fair", (0.85, 0.64, 0.52), metallic=0.0, roughness=0.48, specular=0.38),
        "skin_olive": create_pbr_material("Mat_Skin_Olive", (0.34, 0.22, 0.13), metallic=0.0, roughness=0.48, specular=0.42),
        "skin_dark": create_pbr_material("Mat_Skin_Deep_Dark", (0.085, 0.045, 0.030), metallic=0.0, roughness=0.45, specular=0.48),
        "skin_copper": skin_copper,
        "leather": create_pbr_material("Mat_Leather_Briefs", (0.13, 0.075, 0.042), metallic=0.0, roughness=0.68, specular=0.35),
        "steel": create_pbr_material("Mat_Steel_Armor", (0.58, 0.62, 0.67), metallic=0.92, roughness=0.25, specular=0.60),
        "gold": create_pbr_material("Mat_Gold_Trim", (0.84, 0.62, 0.20), metallic=0.92, roughness=0.26, specular=0.60),
        "chainmail": create_chainmail_material(),
        "obsidian": create_pbr_material("Mat_Obsidian_Steel", (0.055, 0.060, 0.075), metallic=0.92, roughness=0.22, specular=0.65),
        "crimson": create_pbr_material("Mat_Crimson_Trim", (0.55, 0.04, 0.04), metallic=0.80, roughness=0.28, specular=0.55),
        "paladin_gold": create_pbr_material("Mat_Paladin_Gold", (0.88, 0.66, 0.20), metallic=0.95, roughness=0.20, specular=0.65),
        "ivory": create_pbr_material("Mat_Ivory_Enamel", (0.86, 0.82, 0.74), metallic=0.10, roughness=0.30, specular=0.50),
        "cobalt": create_pbr_material("Mat_Cobalt_Cloth", (0.07, 0.16, 0.52), metallic=0.0, roughness=0.72, specular=0.30),
        "bronze": create_pbr_material("Mat_Ancient_Bronze", (0.52, 0.31, 0.14), metallic=0.88, roughness=0.36, specular=0.55),
        "raider_leather": create_pbr_material("Mat_Raider_Leather", (0.24, 0.11, 0.05), metallic=0.0, roughness=0.74, specular=0.32),
        "bone": create_pbr_material("Mat_Bone_Horn", (0.78, 0.71, 0.56), metallic=0.0, roughness=0.52, specular=0.40),
        "hunter_cloth": create_pbr_material("Mat_Hunter_Cloth", (0.14, 0.28, 0.16), metallic=0.0, roughness=0.82, specular=0.26),
        "hunter_leather": create_pbr_material("Mat_Hunter_Leather", (0.28, 0.15, 0.075), metallic=0.0, roughness=0.65, specular=0.36),
        "hunter_fur": create_pbr_material("Mat_Hunter_Fur", (0.28, 0.24, 0.19), metallic=0.0, roughness=0.88, specular=0.20),
        "bow_wood": create_pbr_material("Mat_Bow_Wood", (0.36, 0.19, 0.08), metallic=0.0, roughness=0.50, specular=0.42),
        "bow_string": create_pbr_material("Mat_Bow_String", (0.76, 0.72, 0.62), metallic=0.0, roughness=0.75, specular=0.25),
        "mage_cloth": create_pbr_material("Mat_Mage_Cloth", (0.12, 0.09, 0.28), metallic=0.0, roughness=0.78, specular=0.28),
        "mage_trim": create_pbr_material("Mat_Mage_Trim", (0.82, 0.62, 0.20), metallic=0.78, roughness=0.32, specular=0.58),
        "mage_sash": create_pbr_material("Mat_Mage_Sash", (0.08, 0.28, 0.40), metallic=0.0, roughness=0.58, specular=0.40),
        "arcane_crystal": arcane_crystal,
        "env_bark": create_pbr_material("Mat_Env_Bark", (0.16, 0.10, 0.06), metallic=0.0, roughness=0.88, specular=0.20),
        "env_foliage_oak": create_pbr_material("Mat_Env_Foliage_Oak", (0.11, 0.28, 0.09), metallic=0.0, roughness=0.72, specular=0.30),
        "env_foliage_pine": create_pbr_material("Mat_Env_Foliage_Pine", (0.06, 0.19, 0.08), metallic=0.0, roughness=0.75, specular=0.25),
        "env_foliage_light": create_pbr_material("Mat_Env_Foliage_Light", (0.18, 0.36, 0.11), metallic=0.0, roughness=0.68, specular=0.32),
        "env_wood_dark": create_pbr_material("Mat_Env_Dark_Wood", (0.12, 0.07, 0.035), metallic=0.0, roughness=0.80, specular=0.28),
        "env_wood_log": create_pbr_material("Mat_Env_Wood_Log", (0.28, 0.15, 0.07), metallic=0.0, roughness=0.82, specular=0.25),
        "env_wood_plank": create_pbr_material("Mat_Env_Wood_Plank", (0.50, 0.31, 0.15), metallic=0.0, roughness=0.74, specular=0.28),
        "env_plaster": create_pbr_material("Mat_Env_Plaster", (0.76, 0.71, 0.60), metallic=0.0, roughness=0.85, specular=0.20),
        "env_roof": create_pbr_material("Mat_Env_Roof_Tile", (0.40, 0.21, 0.09), metallic=0.0, roughness=0.76, specular=0.26),
        "env_stone": create_pbr_material("Mat_Env_Stone", (0.22, 0.23, 0.25), metallic=0.0, roughness=0.88, specular=0.24),
        "env_grass": create_pbr_material("Mat_Env_Grass", (0.13, 0.22, 0.09), metallic=0.0, roughness=0.92, specular=0.18),
        "env_window_glow": window_glow,
    }


def create_armature(col_rig):
    """Create the master humanoid Character_Armature at world origin."""
    arm_data = bpy.data.armatures.new("Character_Armature_Data")
    arm_data.display_type = "OCTAHEDRAL"
    arm_obj = bpy.data.objects.new("Character_Armature", arm_data)
    link_exclusively(arm_obj, col_rig)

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


def add_ellipsoid_to_meta(mb, co, size, rot_deg=(0.0, 0.0, 0.0), stiffness=2.0):
    """Add an oriented ellipsoid element to a Blender metaball datablock."""
    el = mb.elements.new(type="ELLIPSOID")
    el.co = Vector(co)
    el.size_x, el.size_y, el.size_z = size
    el.stiffness = stiffness
    el.rotation = Euler([math.radians(a) for a in rot_deg], "XYZ").to_quaternion()
    return el


def orientation_euler_from_points(p0, p1):
    """Compute an XYZ Euler rotating local +Z to point from p0 to p1."""
    direction = (Vector(p1) - Vector(p0)).normalized()
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(direction)
    euler = quat.to_euler("XYZ")
    return (math.degrees(euler.x), math.degrees(euler.y), math.degrees(euler.z))


def build_base_body(col_base, mat_skin):
    """Build athletic muscular bare-chested Base_Body with V-taper and clear thigh gap."""
    mb = bpy.data.metaballs.new("Base_Body_Meta")
    mb.resolution = 0.011
    mb.render_resolution = 0.010
    mb.threshold = 0.6

    # Head, jaw, brow, nose, neck
    add_ellipsoid_to_meta(mb, (0.0, 0.012, 1.735), (0.088, 0.106, 0.106))
    add_ellipsoid_to_meta(mb, (0.0, -0.028, 1.668), (0.062, 0.076, 0.064), (10.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, -0.072, 1.745), (0.062, 0.030, 0.022))
    add_ellipsoid_to_meta(mb, (0.0, -0.092, 1.715), (0.015, 0.030, 0.034), (15.0, 0.0, 0.0))
    add_ellipsoid_to_meta(mb, (0.0, 0.008, 1.590), (0.062, 0.060, 0.095))

    # Heroic V-taper torso core: wide chest, tight waist, athletic pelvis
    add_ellipsoid_to_meta(mb, (0.0, 0.018, 1.375), (0.162, 0.110, 0.165))
    add_ellipsoid_to_meta(mb, (0.0, 0.012, 1.155), (0.128, 0.092, 0.115))
    add_ellipsoid_to_meta(mb, (0.0, 0.010, 1.005), (0.132, 0.094, 0.102))
    add_ellipsoid_to_meta(mb, (0.0, 0.000, 0.935), (0.112, 0.086, 0.068))

    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0

        # Ears, cheekbones, sternocleidomastoid
        add_ellipsoid_to_meta(mb, (s * 0.084, 0.008, 1.715), (0.016, 0.026, 0.036))
        add_ellipsoid_to_meta(mb, (s * 0.048, -0.064, 1.712), (0.030, 0.026, 0.026))
        add_ellipsoid_to_meta(mb, (s * 0.032, -0.022, 1.585), (0.026, 0.024, 0.075), (12.0, s * -16.0, 0.0))

        # Trapezius & strong deltoid caps
        add_ellipsoid_to_meta(mb, (s * 0.108, 0.032, 1.525), (0.095, 0.062, 0.054), (0.0, s * 22.0, 0.0))
        add_ellipsoid_to_meta(mb, (s * 0.222, 0.015, 1.448), (0.078, 0.076, 0.082), (0.0, s * 16.0, 0.0))

        # Sculpted pectorals
        add_ellipsoid_to_meta(mb, (s * 0.094, -0.074, 1.404), (0.100, 0.070, 0.070), (0.0, s * -10.0, s * 14.0))
        add_ellipsoid_to_meta(mb, (s * 0.085, -0.060, 1.454), (0.086, 0.052, 0.042), (0.0, s * -12.0, 0.0))

        # Lats (V-taper) & spinal erectors
        add_ellipsoid_to_meta(mb, (s * 0.132, 0.048, 1.355), (0.096, 0.074, 0.130), (0.0, s * 16.0, s * -10.0))
        add_ellipsoid_to_meta(mb, (s * 0.045, 0.065, 1.185), (0.044, 0.044, 0.140))

        # Six-pack abs & tight obliques
        add_ellipsoid_to_meta(mb, (s * 0.038, -0.076, 1.268), (0.044, 0.038, 0.042))
        add_ellipsoid_to_meta(mb, (s * 0.036, -0.078, 1.192), (0.042, 0.038, 0.042))
        add_ellipsoid_to_meta(mb, (s * 0.034, -0.072, 1.116), (0.040, 0.036, 0.044))
        add_ellipsoid_to_meta(mb, (s * 0.108, -0.020, 1.120), (0.050, 0.064, 0.088), (0.0, s * -8.0, 0.0))

        # Glutes
        add_ellipsoid_to_meta(mb, (s * 0.074, 0.068, 0.945), (0.076, 0.064, 0.086))

        # Arms along A-pose bone segments
        ua_head = Vector(BONE_SPECS[f"UpperArm.{side}"][0])
        ua_tail = Vector(BONE_SPECS[f"UpperArm.{side}"][1])
        ua_rot = orientation_euler_from_points(ua_head, ua_tail)
        ua_mid = ua_head.lerp(ua_tail, 0.52)
        add_ellipsoid_to_meta(mb, ua_mid + Vector((0.0, -0.012, 0.0)), (0.058, 0.060, 0.122), ua_rot)
        add_ellipsoid_to_meta(mb, ua_mid + Vector((0.0, 0.016, 0.0)), (0.054, 0.054, 0.112), ua_rot)
        add_ellipsoid_to_meta(mb, ua_tail, (0.046, 0.046, 0.050), ua_rot)

        fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_tail = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        fa_rot = orientation_euler_from_points(fa_head, fa_tail)
        add_ellipsoid_to_meta(mb, fa_head.lerp(fa_tail, 0.36), (0.054, 0.056, 0.106), fa_rot)
        add_ellipsoid_to_meta(mb, fa_head.lerp(fa_tail, 0.78), (0.038, 0.036, 0.080), fa_rot)

        hd_head = Vector(BONE_SPECS[f"Hand.{side}"][0])
        hd_tail = Vector(BONE_SPECS[f"Hand.{side}"][1])
        hd_rot = orientation_euler_from_points(hd_head, hd_tail)
        add_ellipsoid_to_meta(mb, hd_head.lerp(hd_tail, 0.45), (0.034, 0.046, 0.058), hd_rot)
        add_ellipsoid_to_meta(mb, hd_tail, (0.030, 0.042, 0.046), hd_rot)
        add_ellipsoid_to_meta(
            mb,
            hd_head.lerp(hd_tail, 0.30) + Vector((s * -0.024, -0.030, -0.015)),
            (0.020, 0.022, 0.042),
            hd_rot,
        )

        # Athletic muscular legs with clear inner-thigh separation
        th_head = Vector(BONE_SPECS[f"Thigh.{side}"][0])
        th_tail = Vector(BONE_SPECS[f"Thigh.{side}"][1])
        th_rot = orientation_euler_from_points(th_head, th_tail)
        th_mid = th_head.lerp(th_tail, 0.48)
        add_ellipsoid_to_meta(mb, th_mid + Vector((s * 0.012, -0.010, 0.0)), (0.076, 0.084, 0.210), th_rot)
        add_ellipsoid_to_meta(mb, th_mid + Vector((s * 0.024, 0.010, 0.03)), (0.072, 0.074, 0.165), th_rot)
        add_ellipsoid_to_meta(mb, th_tail + Vector((0.0, -0.010, 0.0)), (0.056, 0.058, 0.064))

        sh_head = Vector(BONE_SPECS[f"Shin.{side}"][0])
        sh_tail = Vector(BONE_SPECS[f"Shin.{side}"][1])
        sh_rot = orientation_euler_from_points(sh_head, sh_tail)
        add_ellipsoid_to_meta(mb, sh_head.lerp(sh_tail, 0.34) + Vector((0.0, 0.018, 0.0)), (0.060, 0.068, 0.125), sh_rot)
        add_ellipsoid_to_meta(mb, sh_head.lerp(sh_tail, 0.72), (0.044, 0.046, 0.120), sh_rot)
        add_ellipsoid_to_meta(mb, sh_tail, (0.040, 0.044, 0.044))

        # Bare foot resting cleanly at Z=0
        add_ellipsoid_to_meta(mb, (s * 0.152, -0.048, 0.038), (0.048, 0.108, 0.038))
        add_ellipsoid_to_meta(mb, (s * 0.152, 0.032, 0.040), (0.040, 0.048, 0.040))

    meta_obj = bpy.data.objects.new("Base_Body_MetaObj", mb)
    link_exclusively(meta_obj, col_base)

    bpy.context.view_layer.objects.active = meta_obj
    meta_obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    body_obj = bpy.context.view_layer.objects.active
    body_obj.name = "Base_Body"
    body_obj.data.name = "Base_Body_Mesh"

    remesh = body_obj.modifiers.new(name="Remesh", type="REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.0125
    remesh.use_smooth_shade = True

    smooth = body_obj.modifiers.new(name="Smooth", type="SMOOTH")
    smooth.factor = 0.5
    smooth.iterations = 4

    for mod_name in ("Remesh", "Smooth"):
        bpy.ops.object.modifier_apply(modifier=mod_name)

    bm_body = bmesh.new()
    bm_body.from_mesh(body_obj.data)
    bmesh.ops.recalc_face_normals(bm_body, faces=bm_body.faces)
    bm_body.to_mesh(body_obj.data)
    bm_body.free()

    min_z = min(v.co.z for v in body_obj.data.vertices)
    for v in body_obj.data.vertices:
        v.co.z = max(0.0, v.co.z - min_z)
        if v.co.z < 0.008:
            v.co.z = 0.0
    body_obj.data.update()

    set_smooth_shading(body_obj.data)
    body_obj.data.materials.append(mat_skin)
    return body_obj


def add_ring_loft_bmesh(bm, rings, close_caps=False, mat_index=0, smooth=True):
    """Create a lofted quad tube in bmesh from ordered vertex coordinate rings."""
    vert_rings = []
    for ring in rings:
        v_ring = [bm.verts.new(Vector(co)) for co in ring]
        vert_rings.append(v_ring)

    n = len(vert_rings[0])
    for i in range(len(vert_rings) - 1):
        r0 = vert_rings[i]
        r1 = vert_rings[i + 1]
        for j in range(n):
            jn = (j + 1) % n
            f = bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
            f.material_index = mat_index
            f.smooth = smooth

    if close_caps:
        f_bot = bm.faces.new(list(reversed(vert_rings[0])))
        f_bot.material_index = mat_index
        f_bot.smooth = smooth
        f_top = bm.faces.new(vert_rings[-1])
        f_top.material_index = mat_index
        f_top.smooth = smooth

    return vert_rings


def ellipse_ring(center, rx, ry, segments=24, pinch_y=0.0, front_bulge=0.0):
    """Generate a closed horizontal ring of coordinates around a center point."""
    cx, cy, cz = center
    pts = []
    for i in range(segments):
        ang = 2.0 * math.pi * i / segments
        ca, sa = math.cos(ang), math.sin(ang)
        x = cx + rx * ca
        y = cy + ry * sa
        if sa < 0.0 and front_bulge != 0.0:
            y -= front_bulge * ((-sa) ** 1.5)
        if pinch_y != 0.0:
            x *= 1.0 - pinch_y * (sa ** 2)
        pts.append((x, y, cz))
    return pts


def shrinkwrap_to_body(obj, body_obj, offset=0.008):
    """Project vertices outside Base_Body surface using Shrinkwrap."""
    mod = obj.modifiers.new(name="FitToBody", type="SHRINKWRAP")
    mod.target = body_obj
    mod.wrap_method = "NEAREST_SURFACEPOINT"
    mod.wrap_mode = "OUTSIDE"
    mod.offset = offset
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier="FitToBody")


def apply_solidify(obj, thickness, offset=1.0):
    """Apply a Solidify modifier to turn shell geometry into thick plates."""
    sol = obj.modifiers.new(name="Solidify", type="SOLIDIFY")
    sol.thickness = thickness
    sol.offset = offset
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier="Solidify")


def build_leather_briefs(col_base, body_obj, mats):
    """Build rugged warrior leather briefs with waist belt and brass buckle."""
    mesh = bpy.data.meshes.new("Base_Leather_Briefs_Mesh")
    obj = bpy.data.objects.new("Base_Leather_Briefs", mesh)
    link_exclusively(obj, col_base)

    bm = bmesh.new()
    rings = [
        ellipse_ring((0.0, 0.008, 0.855), 0.130, 0.092, segments=32, pinch_y=0.14),
        ellipse_ring((0.0, 0.008, 0.905), 0.140, 0.098, segments=32, pinch_y=0.06),
        ellipse_ring((0.0, 0.008, 0.960), 0.144, 0.100, segments=32),
        ellipse_ring((0.0, 0.010, 1.015), 0.142, 0.098, segments=32),
        ellipse_ring((0.0, 0.010, 1.055), 0.140, 0.096, segments=32),
    ]
    add_ring_loft_bmesh(bm, rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.006)
    apply_solidify(obj, thickness=0.008, offset=1.0)

    bm = bmesh.new()
    bm.from_mesh(mesh)

    # Thick leather waist belt around Z = 1.018..1.062
    belt_rings = [
        ellipse_ring((0.0, 0.006, 1.016), 0.146, 0.102, segments=32),
        ellipse_ring((0.0, 0.006, 1.064), 0.147, 0.103, segments=32),
    ]
    add_ring_loft_bmesh(bm, belt_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.solidify(bm, geom=bm.faces[-32:], thickness=0.009)

    # Metallic brass belt buckle at front (-Y)
    buckle_mat = Matrix.Translation((0.0, -0.106, 1.040)) @ diag_scale_matrix(0.056, 0.020, 0.054)
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=buckle_mat)
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = 1
            f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["leather"])
    mesh.materials.append(mats["gold"])
    return obj


def build_armor_chestplate(col_armor, body_obj, mats):
    """Build medieval cuirass with shrinkwrapped fit, keel ridge, tassets, and pauldrons."""
    mesh = bpy.data.meshes.new("Armor_Chestplate_Mesh")
    obj = bpy.data.objects.new("Armor_Chestplate", mesh)
    link_exclusively(obj, col_armor)

    # 1. Core torso cuirass shell fitted cleanly outside Base_Body
    bm = bmesh.new()
    cuirass_rings = [
        ellipse_ring((0.0, 0.008, 1.045), 0.165, 0.120, segments=36, front_bulge=0.012),
        ellipse_ring((0.0, 0.010, 1.150), 0.160, 0.118, segments=36, front_bulge=0.016),
        ellipse_ring((0.0, 0.012, 1.280), 0.175, 0.128, segments=36, front_bulge=0.022),
        ellipse_ring((0.0, 0.014, 1.400), 0.192, 0.140, segments=36, front_bulge=0.028),
        ellipse_ring((0.0, 0.012, 1.455), 0.188, 0.134, segments=36, front_bulge=0.020),
        ellipse_ring((0.0, 0.010, 1.505), 0.156, 0.118, segments=36, front_bulge=0.010),
        ellipse_ring((0.0, 0.006, 1.545), 0.122, 0.102, segments=36, front_bulge=0.006),
    ]
    add_ring_loft_bmesh(bm, cuirass_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.018)

    # Add sculpted central breastplate keel ridge & neck/tasset flare
    bm = bmesh.new()
    bm.from_mesh(mesh)
    for v in bm.verts:
        if v.co.y < -0.04 and 1.10 < v.co.z < 1.50:
            ridge = math.exp(-((v.co.x / 0.045) ** 2))
            v.co.y -= 0.022 * ridge

    # Flared gold waist tasset rim (clears Base_Leather_Briefs & hips cleanly)
    tasset_rings = [
        ellipse_ring((0.0, 0.004, 0.940), 0.226, 0.142, segments=36, front_bulge=0.016),
        ellipse_ring((0.0, 0.008, 1.045), 0.178, 0.126, segments=36, front_bulge=0.014),
    ]
    add_ring_loft_bmesh(bm, tasset_rings, close_caps=False, mat_index=1, smooth=True)

    # Gold neck gorget collar rim
    gorget_rings = [
        ellipse_ring((0.0, 0.006, 1.540), 0.126, 0.105, segments=36),
        ellipse_ring((0.0, 0.006, 1.572), 0.106, 0.094, segments=36),
    ]
    add_ring_loft_bmesh(bm, gorget_rings, close_caps=False, mat_index=1, smooth=True)

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.011)

    # Bilateral 3-lame shoulder pauldrons sized to enclose deltoids completely
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        for idx, (offset_z, rad, rot_y) in enumerate([
            (0.025, 0.122, 16.0),
            (-0.042, 0.108, 32.0),
            (-0.102, 0.096, 44.0),
        ]):
            ret_p = bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=rad)
            to_del = [v for v in ret_p["verts"] if v.co.z < -0.020 or (v.co.x * s < -0.030)]
            bmesh.ops.delete(bm, geom=to_del, context="VERTS")
            remaining = [v for v in ret_p["verts"] if v.is_valid]
            rot_m = Euler((0.0, math.radians(s * -rot_y), 0.0), "XYZ").to_matrix().to_4x4()
            trans_m = Matrix.Translation((s * (0.228 + idx * 0.026), 0.015, 1.462 + offset_z))
            bmesh.ops.transform(bm, matrix=trans_m @ rot_m, verts=remaining)
            faces = list({f for v in remaining for f in v.link_faces})
            mat_i = 1 if idx == 0 else 0
            for f in faces:
                f.material_index = mat_i
                f.smooth = True
            bmesh.ops.solidify(bm, geom=faces, thickness=0.009)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    return obj


def build_arm_segment_shell(bm, p0, p1, r0, r1, segments=20, mat_index=0):
    """Build a tapered tubular armor shell between two world points."""
    p0 = Vector(p0)
    p1 = Vector(p1)
    axis = (p1 - p0).normalized()
    up_ref = Vector((0.0, 1.0, 0.0)) if abs(axis.y) < 0.9 else Vector((1.0, 0.0, 0.0))
    u = axis.cross(up_ref).normalized()
    v = axis.cross(u).normalized()

    steps = 6
    rings = []
    for k in range(steps):
        t = k / (steps - 1)
        c = p0.lerp(p1, t)
        r = r0 + (r1 - r0) * t
        ring = [
            c + (u * math.cos(2.0 * math.pi * i / segments) + v * math.sin(2.0 * math.pi * i / segments)) * r
            for i in range(segments)
        ]
        rings.append(ring)

    add_ring_loft_bmesh(bm, rings, close_caps=False, mat_index=mat_index, smooth=True)


def build_armor_gauntlets(col_armor, body_obj, mats):
    """Build shrinkwrapped bilateral forearm vambraces, elbow couters, and cuff bands."""
    mesh = bpy.data.meshes.new("Armor_Gauntlets_Mesh")
    obj = bpy.data.objects.new("Armor_Gauntlets", mesh)
    link_exclusively(obj, col_armor)

    bm = bmesh.new()
    for side in ("L", "R"):
        fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_tail = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        hd_head = Vector(BONE_SPECS[f"Hand.{side}"][0])
        hd_tail = Vector(BONE_SPECS[f"Hand.{side}"][1])

        build_arm_segment_shell(bm, fa_head.lerp(fa_tail, 0.08), fa_tail, 0.062, 0.048, segments=20, mat_index=0)
        build_arm_segment_shell(bm, hd_head, hd_head.lerp(hd_tail, 0.58), 0.048, 0.044, segments=18, mat_index=0)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.011)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    for side in ("L", "R"):
        fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_tail = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        # Wrist gold cuff band & elbow couter dome
        build_arm_segment_shell(bm, fa_head.lerp(fa_tail, 0.86), fa_tail, 0.056, 0.056, segments=20, mat_index=1)
        ret_e = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=0.068)
        bmesh.ops.transform(bm, matrix=Matrix.Translation(fa_head + Vector((0.0, 0.012, 0.005))), verts=ret_e["verts"])
        for v in ret_e["verts"]:
            for f in v.link_faces:
                f.material_index = 1
                f.smooth = True

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.007)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    return obj


def build_armor_greaves(col_armor, body_obj, mats):
    """Build shrinkwrapped bilateral shin greaves and winged knee poleyns."""
    mesh = bpy.data.meshes.new("Armor_Greaves_Mesh")
    obj = bpy.data.objects.new("Armor_Greaves", mesh)
    link_exclusively(obj, col_armor)

    bm = bmesh.new()
    for side in ("L", "R"):
        sh_head = Vector(BONE_SPECS[f"Shin.{side}"][0])
        sh_tail = Vector(BONE_SPECS[f"Shin.{side}"][1])
        build_arm_segment_shell(bm, sh_head.lerp(sh_tail, 0.05), sh_head.lerp(sh_tail, 0.78), 0.070, 0.052, segments=22, mat_index=0)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.011)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        sh_head = Vector(BONE_SPECS[f"Shin.{side}"][0])
        sh_tail = Vector(BONE_SPECS[f"Shin.{side}"][1])

        # Gold ankle trim cuff
        build_arm_segment_shell(bm, sh_head.lerp(sh_tail, 0.68), sh_head.lerp(sh_tail, 0.78), 0.062, 0.060, segments=22, mat_index=1)

        # Sculpted front knee poleyn (knee cop)
        ret_k = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=0.075)
        to_del = [v for v in ret_k["verts"] if v.co.y > 0.012]
        bmesh.ops.delete(bm, geom=to_del, context="VERTS")
        rem = [v for v in ret_k["verts"] if v.is_valid]
        bmesh.ops.transform(bm, matrix=Matrix.Translation(sh_head + Vector((s * 0.002, -0.024, 0.012))), verts=rem)
        for v in rem:
            for f in v.link_faces:
                f.material_index = 1
                f.smooth = True

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.008)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    return obj


def add_chain_link(bm, center, tangent, normal, major_r=0.016, minor_r=0.0046, twist_deg=0.0, mat_index=0):
    """Add a 3D elongated torus chain link oriented along tangent in bmesh."""
    t_vec = tangent.normalized()
    n_base = normal - t_vec * normal.dot(t_vec)
    if n_base.length < 1e-5:
        fallback = Vector((0.0, 1.0, 0.0)) if abs(t_vec.y) < 0.9 else Vector((1.0, 0.0, 0.0))
        n_base = fallback - t_vec * fallback.dot(t_vec)
    n_base.normalize()
    b_base = t_vec.cross(n_base).normalized()

    tw = math.radians(twist_deg)
    n_rot = n_base * math.cos(tw) + b_base * math.sin(tw)
    b_rot = t_vec.cross(n_rot).normalized()

    u_seg, v_seg = 8, 5
    grid = []
    for i in range(u_seg):
        theta = 2.0 * math.pi * i / u_seg
        ct, st = math.cos(theta), math.sin(theta)
        c_ring = center + t_vec * (major_r * 1.25 * ct) + n_rot * (major_r * 0.74 * st)
        rad_dir = (t_vec * ct + n_rot * st).normalized()
        v_ring = []
        for j in range(v_seg):
            phi = 2.0 * math.pi * j / v_seg
            pt = c_ring + (rad_dir * math.cos(phi) + b_rot * math.sin(phi)) * minor_r
            v_ring.append(bm.verts.new(pt))
        grid.append(v_ring)

    for i in range(u_seg):
        inext = (i + 1) % u_seg
        for j in range(v_seg):
            jnext = (j + 1) % v_seg
            f = bm.faces.new((grid[i][j], grid[inext][j], grid[inext][jnext], grid[i][jnext]))
            f.material_index = mat_index
            f.smooth = True


def push_point_outside_meshes(pt, clearance_specs):
    """Push a point outside any listed mesh objects by their required clearance."""
    out = pt.copy()
    for mesh_obj, clearance in clearance_specs:
        hit, loc, norm, _ = mesh_obj.closest_point_on_mesh(out)
        if hit and (out - loc).dot(norm) < clearance:
            out = loc + norm * clearance
    return out


def resample_polyline(points, spacing):
    """Resample a 3D polyline into evenly spaced points along arc length."""
    cum = [0.0]
    for k in range(len(points) - 1):
        cum.append(cum[-1] + (points[k + 1] - points[k]).length)
    total = cum[-1]
    if total < 1e-5:
        return list(points)
    count = max(2, int(round(total / spacing)) + 1)
    sampled = []
    seg_idx = 0
    for i in range(count):
        target_s = total * i / (count - 1)
        while seg_idx < len(cum) - 2 and cum[seg_idx + 1] < target_s:
            seg_idx += 1
        seg_len = max(1e-6, cum[seg_idx + 1] - cum[seg_idx])
        alpha = (target_s - cum[seg_idx]) / seg_len
        sampled.append(points[seg_idx].lerp(points[seg_idx + 1], alpha))
    return sampled


def add_chain_curve(bm, raw_points, clearance_specs, link_spacing=0.023, major_r=0.016, minor_r=0.0046, gold_ends=True):
    """Build interlocking alternating 3D chain links along a polyline cleared outside meshes."""
    dense = resample_polyline(raw_points, link_spacing * 0.5)
    cleared = [push_point_outside_meshes(p, clearance_specs) for p in dense]
    pts = resample_polyline(cleared, link_spacing)

    for k in range(len(pts) - 1):
        mid = pts[k].lerp(pts[k + 1], 0.5)
        tang = pts[k + 1] - pts[k]
        if tang.length < 1e-5:
            continue
        mat_idx = 1 if (gold_ends and (k == 0 or k == len(pts) - 2)) else 0
        add_chain_link(
            bm,
            center=mid,
            tangent=tang,
            normal=Vector((0.0, -1.0, 0.0)),
            major_r=major_r,
            minor_r=minor_r,
            twist_deg=0.0 if (k % 2 == 0) else 90.0,
            mat_index=mat_idx,
        )


def build_armor_chainmail(col_armor, body_obj, briefs_obj, mats, name="Armor_Chainmail", main_mat_key="chainmail", tip_mat_key="gold"):
    """Build 3D hanging chain strands and catenary chain swags for arms and thighs."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col_armor)

    clearance_specs = [(body_obj, 0.016), (briefs_obj, 0.013)]
    bm = bmesh.new()

    # 1. Thigh & hip vertical hanging chain strands (14 strands around waist/thighs)
    num_thigh_strands = 14
    for i in range(num_thigh_strands):
        ang = 2.0 * math.pi * i / num_thigh_strands
        ca, sa = math.cos(ang), math.sin(ang)
        side = "L" if ca >= 0.0 else "R"
        s = 1.0 if side == "L" else -1.0

        # Anchor under chestplate tasset, drape outward over hip/thigh and hang down
        top_pt = Vector((0.185 * ca, 0.125 * sa, 0.965))
        # Slight side-specific radial distribution around thigh axis
        local_ang = math.atan2(sa, ca - s * 0.35)
        th_c_mid = Vector((s * 0.145, -0.004, 0.74))
        th_c_bot = Vector((s * 0.148, -0.008, 0.565 + 0.045 * ((i % 3) - 1)))

        mid_pt = th_c_mid + Vector((0.088 * math.cos(local_ang), 0.088 * math.sin(local_ang), 0.0))
        bot_pt = th_c_bot + Vector((0.072 * math.cos(local_ang), 0.072 * math.sin(local_ang), 0.0))
        add_chain_curve(bm, [top_pt, mid_pt, bot_pt], clearance_specs, link_spacing=0.023, major_r=0.016, minor_r=0.0046)

    # 2. Draped catenary chain swags across front and outer thighs (2 swags per side)
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        for p0, p1, sag in (
            (Vector((s * 0.215, -0.055, 0.90)), Vector((s * 0.065, -0.085, 0.87)), 0.19),
            (Vector((s * 0.205, -0.075, 0.85)), Vector((s * 0.195, 0.075, 0.85)), 0.21),
        ):
            swag_pts = []
            for k in range(13):
                t = k / 12.0
                pt = p0.lerp(p1, t)
                pt.z -= sag * 4.0 * t * (1.0 - t)
                swag_pts.append(pt)
            add_chain_curve(bm, swag_pts, clearance_specs, link_spacing=0.022, major_r=0.015, minor_r=0.0044)

    # 3. Arm hanging chains & catenary swags (Left & Right)
    for side in ("L", "R"):
        ua_head = Vector(BONE_SPECS[f"UpperArm.{side}"][0])
        ua_tail = Vector(BONE_SPECS[f"UpperArm.{side}"][1])
        fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_tail = Vector(BONE_SPECS[f"Forearm.{side}"][1])

        arm_axis = (ua_tail - ua_head).normalized()
        u_vec = arm_axis.cross(Vector((0.0, 0.0, 1.0))).normalized()
        v_vec = arm_axis.cross(u_vec).normalized()

        # 3 draped catenary chain loops sagging under the upper arm (gravity -Z)
        for t0, t1, angle_deg, sag in (
            (0.15, 0.92, -30.0, 0.075),
            (0.20, 0.98, 25.0, 0.085),
            (0.45, 1.15, 180.0, 0.095),
        ):
            a_rad = math.radians(angle_deg)
            rad_off = (u_vec * math.cos(a_rad) + v_vec * math.sin(a_rad)) * 0.070
            start = ua_head.lerp(ua_tail, t0) + rad_off
            end = (ua_head.lerp(ua_tail, t1) if t1 <= 1.0 else fa_head.lerp(fa_tail, t1 - 1.0)) + rad_off * 0.85
            loop_pts = []
            for k in range(11):
                t = k / 10.0
                pt = start.lerp(end, t)
                pt.z -= sag * 4.0 * t * (1.0 - t)
                loop_pts.append(pt)
            add_chain_curve(bm, loop_pts, clearance_specs, link_spacing=0.021, major_r=0.014, minor_r=0.0042)

        # 6 hanging vertical chain tassels dangling downward from upper arm under pauldron
        for idx, (t_arm, ang_deg, drop_len) in enumerate([
            (0.28, -90.0, 0.16),
            (0.42, -55.0, 0.18),
            (0.56, -125.0, 0.15),
            (0.68, 90.0, 0.17),
            (0.80, 145.0, 0.15),
            (0.92, 35.0, 0.14),
        ]):
            a_rad = math.radians(ang_deg)
            anchor = ua_head.lerp(ua_tail, t_arm) + (u_vec * math.cos(a_rad) + v_vec * math.sin(a_rad)) * 0.068
            anchor = push_point_outside_meshes(anchor, clearance_specs)
            tassel_pts = [anchor, anchor + Vector((0.0, 0.0, -drop_len * 0.5)), anchor + Vector((0.0, 0.0, -drop_len))]
            add_chain_curve(bm, tassel_pts, clearance_specs, link_spacing=0.020, major_r=0.0135, minor_r=0.0040)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats[main_mat_key])
    mesh.materials.append(mats[tip_mat_key])
    return obj


def build_armor_boots(col_armor, mats):
    """Build bilateral armored knight sabaton boots resting cleanly at Z=0."""
    mesh = bpy.data.meshes.new("Armor_Boots_Mesh")
    obj = bpy.data.objects.new("Armor_Boots", mesh)
    link_exclusively(obj, col_armor)

    bm = bmesh.new()
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        cx = s * 0.152

        cuff_rings = [
            ellipse_ring((cx, 0.008, 0.065), 0.056, 0.064, segments=22),
            ellipse_ring((cx, 0.010, 0.135), 0.058, 0.062, segments=22),
            ellipse_ring((cx, 0.012, 0.205), 0.062, 0.064, segments=22),
        ]
        add_ring_loft_bmesh(bm, cuff_rings, close_caps=False, mat_index=0, smooth=True)

        rim_rings = [
            ellipse_ring((cx, 0.012, 0.196), 0.066, 0.068, segments=22),
            ellipse_ring((cx, 0.012, 0.220), 0.066, 0.068, segments=22),
        ]
        add_ring_loft_bmesh(bm, rim_rings, close_caps=False, mat_index=1, smooth=True)

        foot_mat = Matrix.Translation((cx, -0.048, 0.044)) @ diag_scale_matrix(0.122, 0.252, 0.088)
        ret_f = bmesh.ops.create_cube(bm, size=1.0, matrix=foot_mat)
        sub_edges = list({e for v in ret_f["verts"] for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=sub_edges, offset=0.018, segments=2, affect="EDGES")

        ret_t = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=8, radius=0.058)
        bmesh.ops.transform(
            bm,
            matrix=Matrix.Translation((cx, -0.148, 0.038)) @ diag_scale_matrix(1.0, 1.3, 0.68),
            verts=ret_t["verts"],
        )
        for v in ret_t["verts"]:
            for f in v.link_faces:
                f.material_index = 0
                f.smooth = True

    for v in bm.verts:
        if v.co.z < 0.004:
            v.co.z = 0.0

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    return obj


def build_helmet_knight(col_attach, mats):
    """Build medieval knight greathelm with T-visor opening, gold brow band, and crest."""
    mesh = bpy.data.meshes.new("Helmet_Knight_Mesh")
    obj = bpy.data.objects.new("Helmet_Knight", mesh)
    link_exclusively(obj, col_attach)

    bm = bmesh.new()
    helm_rings = [
        ellipse_ring((0.0, 0.008, 1.590), 0.122, 0.132, segments=28),
        ellipse_ring((0.0, 0.005, 1.665), 0.116, 0.130, segments=28),
        ellipse_ring((0.0, 0.004, 1.745), 0.114, 0.130, segments=28, front_bulge=0.018),
        ellipse_ring((0.0, 0.008, 1.815), 0.098, 0.114, segments=28),
        ellipse_ring((0.0, 0.010, 1.860), 0.055, 0.065, segments=28),
        ellipse_ring((0.0, 0.010, 1.878), 0.006, 0.006, segments=28),
    ]
    add_ring_loft_bmesh(bm, helm_rings, close_caps=True, mat_index=0, smooth=True)

    cut_faces = [
        f for f in bm.faces
        if f.calc_center_median().y < -0.095
        and 1.665 < f.calc_center_median().z < 1.755
        and abs(f.calc_center_median().x) < 0.072
        and not (f.calc_center_median().z < 1.720 and abs(f.calc_center_median().x) > 0.020)
    ]
    bmesh.ops.delete(bm, geom=cut_faces, context="FACES")

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.009)

    crest_mat = Matrix.Translation((0.0, 0.010, 1.878)) @ diag_scale_matrix(0.020, 0.175, 0.044)
    ret_c = bmesh.ops.create_cube(bm, size=1.0, matrix=crest_mat)
    for v in ret_c["verts"]:
        for f in v.link_faces:
            f.material_index = 1

    brow_rings = [
        ellipse_ring((0.0, 0.004, 1.750), 0.118, 0.134, segments=28, front_bulge=0.022),
        ellipse_ring((0.0, 0.004, 1.770), 0.118, 0.134, segments=28, front_bulge=0.022),
    ]
    add_ring_loft_bmesh(bm, brow_rings, close_caps=False, mat_index=1, smooth=True)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    return obj


def build_weapon_sword(col_attach, mats):
    """Build medieval knight broadsword positioned in Hand.R grip."""
    mesh = bpy.data.meshes.new("Weapon_Sword_Mesh")
    obj = bpy.data.objects.new("Weapon_Sword", mesh)
    link_exclusively(obj, col_attach)

    bm = bmesh.new()
    blade_rings = [
        [(0.028, 0.0, 0.08), (0.0, 0.009, 0.08), (-0.028, 0.0, 0.08), (0.0, -0.009, 0.08)],
        [(0.025, 0.0, 0.48), (0.0, 0.008, 0.48), (-0.025, 0.0, 0.48), (0.0, -0.008, 0.48)],
        [(0.018, 0.0, 0.82), (0.0, 0.005, 0.82), (-0.018, 0.0, 0.82), (0.0, -0.005, 0.82)],
        [(0.001, 0.0, 0.98), (0.0, 0.001, 0.98), (-0.001, 0.0, 0.98), (0.0, -0.001, 0.98)],
    ]
    add_ring_loft_bmesh(bm, blade_rings, close_caps=True, mat_index=0, smooth=False)

    guard_mat = Matrix.Translation((0.0, 0.0, 0.068)) @ diag_scale_matrix(0.24, 0.032, 0.024)
    ret_g = bmesh.ops.create_cube(bm, size=1.0, matrix=guard_mat)
    for v in ret_g["verts"]:
        for f in v.link_faces:
            f.material_index = 1

    grip_rings = [
        ellipse_ring((0.0, 0.0, -0.115), 0.017, 0.015, segments=14),
        ellipse_ring((0.0, 0.0, 0.060), 0.018, 0.016, segments=14),
    ]
    add_ring_loft_bmesh(bm, grip_rings, close_caps=True, mat_index=2, smooth=True)

    ret_p = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=0.032)
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((0.0, 0.0, -0.142)) @ diag_scale_matrix(1.0, 0.65, 1.0),
        verts=ret_p["verts"],
    )
    for v in ret_p["verts"]:
        for f in v.link_faces:
            f.material_index = 1
            f.smooth = True

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])
    mesh.materials.append(mats["leather"])

    hand_mid = Vector(BONE_SPECS["Hand.R"][0]).lerp(Vector(BONE_SPECS["Hand.R"][1]), 0.45)
    obj.location = hand_mid + Vector((-0.02, -0.02, 0.0))
    obj.rotation_euler = Euler((math.radians(-115.0), math.radians(15.0), math.radians(15.0)), "XYZ")
    return obj


def build_weapon_shield(col_attach, mats):
    """Build curved medieval heater shield positioned on outer Forearm.L."""
    mesh = bpy.data.meshes.new("Weapon_Shield_Mesh")
    obj = bpy.data.objects.new("Weapon_Shield", mesh)
    link_exclusively(obj, col_attach)

    bm = bmesh.new()
    rows, cols = 8, 8
    width_half = 0.25
    height = 0.68
    grid = []
    for r in range(rows):
        tz = r / (rows - 1)
        z = (tz - 0.52) * height
        w_factor = (tz / 0.45) ** 0.72 if tz < 0.45 else 1.0
        row_verts = []
        for c in range(cols):
            ty = (c / (cols - 1)) * 2.0 - 1.0
            y = ty * width_half * w_factor
            x = -0.055 * (ty ** 2) * w_factor
            row_verts.append(bm.verts.new((x, y, z)))
        grid.append(row_verts)

    for r in range(rows - 1):
        for c in range(cols - 1):
            f = bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
            f.material_index = 0
            f.smooth = True

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.016)

    for f in bm.faces:
        cent = f.calc_center_median()
        if abs(cent.z - height * 0.48) < 0.025 or cent.z < -0.29 or abs(cent.y) > 0.21:
            f.material_index = 1

    ret_b = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=0.075)
    to_del = [v for v in ret_b["verts"] if v.co.x < -0.01]
    bmesh.ops.delete(bm, geom=to_del, context="VERTS")
    rem = [v for v in ret_b["verts"] if v.is_valid]
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((0.012, 0.0, 0.04)) @ diag_scale_matrix(0.65, 1.0, 1.0),
        verts=rem,
    )
    for v in rem:
        for f in v.link_faces:
            f.material_index = 1
            f.smooth = True

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    mesh.materials.append(mats["steel"])
    mesh.materials.append(mats["gold"])

    fa_mid = Vector(BONE_SPECS["Forearm.L"][0]).lerp(Vector(BONE_SPECS["Forearm.L"][1]), 0.55)
    obj.location = fa_mid + Vector((0.080, -0.025, 0.0))
    obj.rotation_euler = Euler((math.radians(15.0), math.radians(32.0), math.radians(-18.0)), "XYZ")
    return obj


# === VARIANT ARMOR & WEAPON SET BUILDERS (Blackguard, Paladin, Raider) ===

def add_cone_feature(bm, pos, radius, depth, rot_deg=(0.0, 0.0, 0.0), mat_index=1, segments=10):
    """Create a cone spike or horn feature transformed into bmesh."""
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=0.002, depth=depth)
    rot_m = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(pos) @ rot_m, verts=ret["verts"])
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_index
            f.smooth = True


def build_variant_chestplate(name, col, body_obj, mats, style):
    """Build distinct chestplate silhouettes for blackguard, paladin, or raider."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col)
    bm = bmesh.new()

    if style == "raider":
        # Crossed barbarian leather harness straps + bronze chest medallion + leather battle-kilt
        for s in (-1.0, 1.0):
            strap_mat = (
                Matrix.Translation((0.0, -0.092, 1.32))
                @ Euler((0.0, math.radians(s * 34.0), 0.0), "XYZ").to_matrix().to_4x4()
                @ diag_scale_matrix(0.055, 0.028, 0.48)
            )
            ret_s = bmesh.ops.create_cube(bm, size=1.0, matrix=strap_mat)
            for v in ret_s["verts"]:
                for f in v.link_faces:
                    f.material_index = 0
        # Back crossed straps
        for s in (-1.0, 1.0):
            strap_mat = (
                Matrix.Translation((0.0, 0.105, 1.32))
                @ Euler((0.0, math.radians(s * 34.0), 0.0), "XYZ").to_matrix().to_4x4()
                @ diag_scale_matrix(0.055, 0.028, 0.48)
            )
            ret_s = bmesh.ops.create_cube(bm, size=1.0, matrix=strap_mat)
            for v in ret_s["verts"]:
                for f in v.link_faces:
                    f.material_index = 0

        # Heavy leather waist belt
        belt_rings = [
            ellipse_ring((0.0, 0.008, 0.96), 0.165, 0.118, segments=32),
            ellipse_ring((0.0, 0.008, 1.06), 0.162, 0.116, segments=32),
        ]
        add_ring_loft_bmesh(bm, belt_rings, close_caps=False, mat_index=0, smooth=True)
        bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.012)

        # Central bronze chest medallion
        ret_m = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=0.055)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, -0.118, 1.34)) @ diag_scale_matrix(1.0, 0.35, 1.0), verts=ret_m["verts"])
        for v in ret_m["verts"]:
            for f in v.link_faces:
                f.material_index = 1
                f.smooth = True

        # Asymmetric spiked left shoulder pauldron (+X) with bone horns
        for idx, (off_z, rad) in enumerate([(0.02, 0.128), (-0.05, 0.108)]):
            ret_p = bmesh.ops.create_uvsphere(bm, u_segments=18, v_segments=10, radius=rad)
            to_del = [v for v in ret_p["verts"] if v.co.z < -0.02 or v.co.x < -0.03]
            bmesh.ops.delete(bm, geom=to_del, context="VERTS")
            rem = [v for v in ret_p["verts"] if v.is_valid]
            bmesh.ops.transform(bm, matrix=Matrix.Translation((0.235 + idx * 0.024, 0.015, 1.465 + off_z)), verts=rem)
            faces = list({f for v in rem for f in v.link_faces})
            for f in faces:
                f.material_index = 1 if idx == 0 else 0
                f.smooth = True
            bmesh.ops.solidify(bm, geom=faces, thickness=0.010)
        for sp_ang in (-25.0, 5.0, 35.0):
            add_cone_feature(bm, (0.275, 0.015 + sp_ang * 0.001, 1.565), 0.020, 0.12, rot_deg=(0.0, -32.0 + sp_ang * 0.3, 0.0), mat_index=2)

        # Segmented leather battle-kilt (10 hanging pteruges strips around waist/hips)
        for i in range(10):
            ang = 2.0 * math.pi * i / 10.0
            ca, sa = math.cos(ang), math.sin(ang)
            strip_m = (
                Matrix.Translation((0.195 * ca, 0.132 * sa, 0.855))
                @ Euler((0.0, 0.0, ang + math.pi * 0.5), "XYZ").to_matrix().to_4x4()
                @ diag_scale_matrix(0.072, 0.018, 0.24)
            )
            ret_st = bmesh.ops.create_cube(bm, size=1.0, matrix=strip_m)
            for v in ret_st["verts"]:
                for f in v.link_faces:
                    f.material_index = 1 if (i % 2 == 0) else 0

        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        set_smooth_shading(mesh)
        mesh.materials.append(mats["raider_leather"])
        mesh.materials.append(mats["bronze"])
        mesh.materials.append(mats["bone"])
        return obj

    # Blackguard or Paladin sculpted steel/gold/ivory cuirass shell
    cuirass_rings = [
        ellipse_ring((0.0, 0.008, 1.045), 0.165, 0.120, segments=36, front_bulge=0.014),
        ellipse_ring((0.0, 0.010, 1.150), 0.160, 0.118, segments=36, front_bulge=0.018),
        ellipse_ring((0.0, 0.012, 1.280), 0.175, 0.128, segments=36, front_bulge=0.025),
        ellipse_ring((0.0, 0.014, 1.400), 0.192, 0.140, segments=36, front_bulge=0.030),
        ellipse_ring((0.0, 0.012, 1.455), 0.188, 0.134, segments=36, front_bulge=0.020),
        ellipse_ring((0.0, 0.010, 1.505), 0.156, 0.118, segments=36, front_bulge=0.010),
        ellipse_ring((0.0, 0.006, 1.545), 0.122, 0.102, segments=36, front_bulge=0.006),
    ]
    add_ring_loft_bmesh(bm, cuirass_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.018)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    keel_amp = 0.030 if style == "blackguard" else 0.022
    for v in bm.verts:
        if v.co.y < -0.04 and 1.10 < v.co.z < 1.50:
            v.co.y -= keel_amp * math.exp(-((v.co.x / 0.042) ** 2))

    # Waist tasset & gorget
    tasset_rings = [
        ellipse_ring((0.0, 0.004, 0.935), 0.228, 0.144, segments=36, front_bulge=0.018),
        ellipse_ring((0.0, 0.008, 1.045), 0.178, 0.126, segments=36, front_bulge=0.014),
    ]
    add_ring_loft_bmesh(bm, tasset_rings, close_caps=False, mat_index=1, smooth=True)

    collar_z = 1.605 if style == "paladin" else 1.572
    gorget_rings = [
        ellipse_ring((0.0, 0.006, 1.540), 0.128, 0.106, segments=36),
        ellipse_ring((0.0, 0.006, collar_z), 0.118, 0.102, segments=36),
    ]
    add_ring_loft_bmesh(bm, gorget_rings, close_caps=False, mat_index=1, smooth=True)

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.011)

    # Style-specific pauldrons
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        lames = [(0.032, 0.132, 14.0), (-0.040, 0.114, 30.0), (-0.104, 0.100, 44.0)] if style == "paladin" else [(0.026, 0.122, 16.0), (-0.042, 0.108, 32.0)]
        for idx, (off_z, rad, rot_y) in enumerate(lames):
            ret_p = bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=rad)
            to_del = [v for v in ret_p["verts"] if v.co.z < -0.020 or (v.co.x * s < -0.030)]
            bmesh.ops.delete(bm, geom=to_del, context="VERTS")
            rem = [v for v in ret_p["verts"] if v.is_valid]
            rot_m = Euler((0.0, math.radians(s * -rot_y), 0.0), "XYZ").to_matrix().to_4x4()
            trans_m = Matrix.Translation((s * (0.232 + idx * 0.026), 0.015, 1.468 + off_z))
            bmesh.ops.transform(bm, matrix=trans_m @ rot_m, verts=rem)
            faces = list({f for v in rem for f in v.link_faces})
            for f in faces:
                f.material_index = 1 if idx == 0 else 0
                f.smooth = True
            bmesh.ops.solidify(bm, geom=faces, thickness=0.010)

        if style == "blackguard":
            # Upward-swept gothic conical spikes on pauldrons
            add_cone_feature(bm, (s * 0.275, 0.015, 1.615), 0.028, 0.16, rot_deg=(0.0, s * 22.0, 0.0), mat_index=1)
            add_cone_feature(bm, (s * 0.315, 0.015, 1.545), 0.022, 0.12, rot_deg=(0.0, s * 42.0, 0.0), mat_index=1)

    if style == "paladin":
        # Long royal-blue front and rear cloth tabards hanging down to knee level
        for y_off in (-0.155, 0.148):
            tab_m = Matrix.Translation((0.0, y_off, 0.80)) @ diag_scale_matrix(0.24, 0.022, 0.56)
            ret_t = bmesh.ops.create_cube(bm, size=1.0, matrix=tab_m)
            for v in ret_t["verts"]:
                for f in v.link_faces:
                    f.material_index = 2
                    f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    if style == "blackguard":
        mesh.materials.append(mats["obsidian"])
        mesh.materials.append(mats["crimson"])
    else:
        mesh.materials.append(mats["ivory"])
        mesh.materials.append(mats["paladin_gold"])
        mesh.materials.append(mats["cobalt"])
    return obj


def set_mesh_materials(mesh, mat_list):
    """Assign material slots onto mesh without wiping polygon material_index values."""
    for idx, mat in enumerate(mat_list):
        if idx < len(mesh.materials):
            mesh.materials[idx] = mat
        else:
            mesh.materials.append(mat)
    while len(mesh.materials) > len(mat_list):
        mesh.materials.pop(index=len(mesh.materials) - 1)


VARIANT_PAIR_MATS = {
    "blackguard": ("obsidian", "crimson"),
    "paladin": ("ivory", "paladin_gold"),
    "raider": ("raider_leather", "bronze"),
}


def build_variant_gauntlets(name, col, body_obj, mats, style):
    """Build stylized gauntlets for blackguard, paladin, or raider."""
    obj = build_armor_gauntlets(col, body_obj, mats)
    obj.name = name
    obj.data.name = f"{name}_Mesh"

    bm = bmesh.new()
    bm.from_mesh(obj.data)
    if style == "blackguard":
        for side in ("L", "R"):
            s = 1.0 if side == "L" else -1.0
            fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
            add_cone_feature(bm, fa_head + Vector((s * 0.04, 0.045, 0.04)), 0.022, 0.12, rot_deg=(-45.0, s * 35.0, 0.0), mat_index=1)
    elif style == "raider":
        for side in ("L", "R"):
            fa_head = Vector(BONE_SPECS[f"Forearm.{side}"][0])
            fa_tail = Vector(BONE_SPECS[f"Forearm.{side}"][1])
            for t in (0.30, 0.55, 0.80):
                pt = fa_head.lerp(fa_tail, t) + Vector((0.0, -0.052, 0.0))
                add_cone_feature(bm, pt, 0.012, 0.025, rot_deg=(90.0, 0.0, 0.0), mat_index=1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()

    p_key, a_key = VARIANT_PAIR_MATS[style]
    set_mesh_materials(obj.data, [mats[p_key], mats[a_key]])
    return obj


def build_variant_greaves(name, col, body_obj, mats, style):
    """Build stylized greaves for blackguard, paladin, or raider."""
    obj = build_armor_greaves(col, body_obj, mats)
    obj.name = name
    obj.data.name = f"{name}_Mesh"

    if style == "blackguard":
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        for side in ("L", "R"):
            sh_head = Vector(BONE_SPECS[f"Shin.{side}"][0])
            add_cone_feature(bm, sh_head + Vector((0.0, -0.095, 0.015)), 0.022, 0.09, rot_deg=(85.0, 0.0, 0.0), mat_index=1)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(obj.data)
        bm.free()

    p_key, a_key = VARIANT_PAIR_MATS[style]
    set_mesh_materials(obj.data, [mats[p_key], mats[a_key]])
    return obj


def build_variant_boots(name, col, mats, style):
    """Build stylized boots for blackguard, paladin, or raider."""
    obj = build_armor_boots(col, mats)
    obj.name = name
    obj.data.name = f"{name}_Mesh"

    if style == "blackguard":
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        for side in ("L", "R"):
            s = 1.0 if side == "L" else -1.0
            add_cone_feature(bm, (s * 0.152, -0.225, 0.028), 0.026, 0.10, rot_deg=(95.0, 0.0, 0.0), mat_index=1)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(obj.data)
        bm.free()

    p_key, a_key = VARIANT_PAIR_MATS[style]
    set_mesh_materials(obj.data, [mats[p_key], mats[a_key]])
    return obj


def build_variant_helmet(name, col, mats, style):
    """Build distinct horned, winged, or Viking helmets."""
    obj = build_helmet_knight(col, mats)
    obj.name = name
    obj.data.name = f"{name}_Mesh"

    bm = bmesh.new()
    bm.from_mesh(obj.data)
    if style == "blackguard":
        for s in (-1.0, 1.0):
            add_cone_feature(bm, (s * 0.145, -0.025, 1.91), 0.028, 0.24, rot_deg=(25.0, s * -35.0, 0.0), mat_index=1)
    elif style == "paladin":
        for s in (-1.0, 1.0):
            wing_m = (
                Matrix.Translation((s * 0.145, 0.025, 1.855))
                @ Euler((0.0, math.radians(s * -28.0), math.radians(s * -12.0)), "XYZ").to_matrix().to_4x4()
                @ diag_scale_matrix(0.018, 0.16, 0.14)
            )
            ret_w = bmesh.ops.create_cube(bm, size=1.0, matrix=wing_m)
            for v in ret_w["verts"]:
                for f in v.link_faces:
                    f.material_index = 1
    elif style == "raider":
        for s in (-1.0, 1.0):
            add_cone_feature(bm, (s * 0.175, 0.005, 1.83), 0.032, 0.22, rot_deg=(0.0, s * -68.0, 0.0), mat_index=2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()

    if style == "raider":
        set_mesh_materials(obj.data, [mats["bronze"], mats["raider_leather"], mats["bone"]])
    else:
        p_key, a_key = VARIANT_PAIR_MATS[style]
        set_mesh_materials(obj.data, [mats[p_key], mats[a_key]])
    return obj


def build_variant_weapon(name, col, mats, style):
    """Build greatsword (blackguard), two-headed warhammer (paladin), or battle axe (raider)."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col)
    bm = bmesh.new()

    if style == "blackguard":
        blade_rings = [
            [(0.036, 0.0, 0.08), (0.0, 0.011, 0.08), (-0.036, 0.0, 0.08), (0.0, -0.011, 0.08)],
            [(0.034, 0.0, 0.62), (0.0, 0.010, 0.62), (-0.034, 0.0, 0.62), (0.0, -0.010, 0.62)],
            [(0.026, 0.0, 1.02), (0.0, 0.007, 1.02), (-0.026, 0.0, 1.02), (0.0, -0.007, 1.02)],
            [(0.001, 0.0, 1.20), (0.0, 0.001, 1.20), (-0.001, 0.0, 1.20), (0.0, -0.001, 1.20)],
        ]
        add_ring_loft_bmesh(bm, blade_rings, close_caps=True, mat_index=0, smooth=False)
        guard_m = Matrix.Translation((0.0, 0.0, 0.07)) @ diag_scale_matrix(0.30, 0.036, 0.028)
        ret_g = bmesh.ops.create_cube(bm, size=1.0, matrix=guard_m)
        for v in ret_g["verts"]:
            for f in v.link_faces:
                f.material_index = 1
        grip_rings = [ellipse_ring((0.0, 0.0, -0.18), 0.018, 0.016, 12), ellipse_ring((0.0, 0.0, 0.06), 0.019, 0.017, 12)]
        add_ring_loft_bmesh(bm, grip_rings, close_caps=True, mat_index=2, smooth=True)
        add_cone_feature(bm, (0.0, 0.0, -0.215), 0.028, 0.06, rot_deg=(180.0, 0.0, 0.0), mat_index=1)
        mats_list = [mats["obsidian"], mats["crimson"], mats["leather"]]
    elif style == "paladin":
        # Long steel/gold shaft + heavy double-headed warhammer block + top spike
        haft_rings = [ellipse_ring((0.0, 0.0, -0.15), 0.019, 0.019, 14), ellipse_ring((0.0, 0.0, 0.92), 0.021, 0.021, 14)]
        add_ring_loft_bmesh(bm, haft_rings, close_caps=True, mat_index=2, smooth=True)
        head_m = Matrix.Translation((0.0, 0.0, 0.84)) @ diag_scale_matrix(0.28, 0.11, 0.12)
        ret_h = bmesh.ops.create_cube(bm, size=1.0, matrix=head_m)
        for v in ret_h["verts"]:
            for f in v.link_faces:
                f.material_index = 1
        add_cone_feature(bm, (0.0, 0.0, 0.98), 0.032, 0.14, rot_deg=(0.0, 0.0, 0.0), mat_index=0)
        mats_list = [mats["ivory"], mats["paladin_gold"], mats["cobalt"]]
    else:
        # Long wooden/leather haft + sweeping bearded Viking battle axe head
        haft_rings = [ellipse_ring((0.0, 0.0, -0.15), 0.020, 0.020, 14), ellipse_ring((0.0, 0.0, 0.95), 0.022, 0.022, 14)]
        add_ring_loft_bmesh(bm, haft_rings, close_caps=True, mat_index=2, smooth=True)
        axe_m = Matrix.Translation((0.09, 0.0, 0.80)) @ diag_scale_matrix(0.22, 0.022, 0.28)
        ret_a = bmesh.ops.create_cube(bm, size=1.0, matrix=axe_m)
        for v in ret_a["verts"]:
            for f in v.link_faces:
                f.material_index = 0
        # Back spike on axe head
        add_cone_feature(bm, (-0.07, 0.0, 0.82), 0.024, 0.12, rot_deg=(0.0, -90.0, 0.0), mat_index=1)
        mats_list = [mats["steel"], mats["bronze"], mats["raider_leather"]]

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    set_smooth_shading(mesh)
    set_mesh_materials(mesh, mats_list)

    hand_mid = Vector(BONE_SPECS["Hand.R"][0]).lerp(Vector(BONE_SPECS["Hand.R"][1]), 0.45)
    obj.location = hand_mid + Vector((-0.02, -0.02, 0.0))
    obj.rotation_euler = Euler((math.radians(-115.0), math.radians(15.0), math.radians(15.0)), "XYZ")
    return obj


def build_variant_shield(name, col, mats, style):
    """Build pointed kite shield (blackguard), tall tower shield (paladin), or round shield (raider)."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col)
    bm = bmesh.new()

    if style == "raider":
        # Circular wooden/bronze Viking targe shield in YZ plane facing +X
        ret_d = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=28, radius1=0.33, radius2=0.33, depth=0.020)
        bmesh.ops.transform(bm, matrix=Euler((0.0, math.radians(90.0), 0.0), "XYZ").to_matrix().to_4x4(), verts=ret_d["verts"])
        for v in ret_d["verts"]:
            for f in v.link_faces:
                f.material_index = 1 if v.co.y ** 2 + v.co.z ** 2 > 0.28 ** 2 else 0
                f.smooth = True
        ret_b = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=0.085)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((0.015, 0.0, 0.0)) @ diag_scale_matrix(0.55, 1.0, 1.0), verts=ret_b["verts"])
        for v in ret_b["verts"]:
            for f in v.link_faces:
                f.material_index = 1
                f.smooth = True
        mats_list = [mats["raider_leather"], mats["bronze"]]
    else:
        rows, cols = 8, 8
        width_half = 0.23 if style == "blackguard" else 0.25
        height = 0.82 if style == "blackguard" else 0.90
        grid = []
        for r in range(rows):
            tz = r / (rows - 1)
            z = (tz - 0.50) * height
            if style == "blackguard":
                w_factor = (tz / 0.55) ** 0.78 if tz < 0.55 else 1.0
            else:
                w_factor = 1.0
            row_verts = []
            for c in range(cols):
                ty = (c / (cols - 1)) * 2.0 - 1.0
                y = ty * width_half * w_factor
                x = -0.065 * (ty ** 2) * w_factor
                row_verts.append(bm.verts.new((x, y, z)))
            grid.append(row_verts)
        for r in range(rows - 1):
            for c in range(cols - 1):
                f = bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
                f.material_index = 0
                f.smooth = True
        bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.018)
        for f in bm.faces:
            cent = f.calc_center_median()
            if abs(cent.z) > height * 0.41 or abs(cent.y) > width_half * 0.80:
                f.material_index = 1
        if style == "blackguard":
            add_cone_feature(bm, (0.045, 0.0, 0.04), 0.042, 0.14, rot_deg=(0.0, 90.0, 0.0), mat_index=1)
            mats_list = [mats["obsidian"], mats["crimson"]]
        else:
            # Paladin gold cross emblem raised cleanly on outer shield face
            for sx, sy, sz in ((0.030, 0.055, 0.62), (0.030, 0.34, 0.055)):
                ret_x = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0.025, 0.0, 0.04)) @ diag_scale_matrix(sx, sy, sz))
                for v in ret_x["verts"]:
                    for f in v.link_faces:
                        f.material_index = 1
            mats_list = [mats["cobalt"], mats["paladin_gold"]]

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    set_smooth_shading(mesh)
    set_mesh_materials(mesh, mats_list)

    fa_mid = Vector(BONE_SPECS["Forearm.L"][0]).lerp(Vector(BONE_SPECS["Forearm.L"][1]), 0.55)
    obj.location = fa_mid + Vector((0.080, -0.025, 0.0))
    obj.rotation_euler = Euler((math.radians(15.0), math.radians(32.0), math.radians(-18.0)), "XYZ")
    return obj


# === HUNTER (ARCHER) & MAGE OUTFIT BUILDERS + DECOUPLED WEAPONS ===

def _loft_profile_along_spine(bm, spine_pts, radii, segments=14, mat_index=0, smooth=True, close_caps=True):
    """Loft circular/elliptical cross-sections along a 3D spine curve."""
    rings = []
    n_pts = len(spine_pts)
    for k in range(n_pts):
        p = Vector(spine_pts[k])
        if k == 0:
            tang = (Vector(spine_pts[1]) - p).normalized()
        elif k == n_pts - 1:
            tang = (p - Vector(spine_pts[-2])).normalized()
        else:
            tang = (Vector(spine_pts[k + 1]) - Vector(spine_pts[k - 1])).normalized()
        ref = Vector((1.0, 0.0, 0.0)) if abs(tang.x) < 0.88 else Vector((0.0, 1.0, 0.0))
        u = tang.cross(ref).normalized()
        v = tang.cross(u).normalized()
        rx, ry = radii[k] if isinstance(radii[k], (tuple, list)) else (radii[k], radii[k])
        ring = [
            p + u * (rx * math.cos(2.0 * math.pi * i / segments)) + v * (ry * math.sin(2.0 * math.pi * i / segments))
            for i in range(segments)
        ]
        rings.append(ring)
    return add_ring_loft_bmesh(bm, rings, close_caps=close_caps, mat_index=mat_index, smooth=smooth)


def _push_bm_verts_outside_body(bm, body_obj, min_offset=0.024, z_min=None, z_max=None):
    """Push bmesh vertices outside Base_Body surface by at least min_offset."""
    for v in bm.verts:
        if z_min is not None and v.co.z < z_min:
            continue
        if z_max is not None and v.co.z > z_max:
            continue
        hit, loc, norm, _ = body_obj.closest_point_on_mesh(v.co)
        if hit and (v.co - loc).dot(norm) < min_offset:
            v.co = loc + norm * min_offset


def _build_shrinkwrapped_leg_trousers(col, body_obj, mats, mat_list, name, knee_pad_mat=None, thigh_strap=False):
    """Build two-legged trousers fitted cleanly outside thighs & shins with strict inner-thigh separation."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col)

    # 1. Pelvis waist-band shell (Z = 0.86..1.04 so hips and upper thighs are seamlessly covered)
    bm_pel = bmesh.new()
    pel_rings = [
        ellipse_ring((0.0, 0.008, 0.860), 0.145, 0.100, segments=32, pinch_y=0.14),
        ellipse_ring((0.0, 0.008, 0.915), 0.148, 0.102, segments=32, pinch_y=0.06),
        ellipse_ring((0.0, 0.008, 0.975), 0.150, 0.104, segments=32),
        ellipse_ring((0.0, 0.010, 1.040), 0.148, 0.102, segments=32),
    ]
    add_ring_loft_bmesh(bm_pel, pel_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm_pel, faces=bm_pel.faces)
    bm_pel.to_mesh(mesh)
    bm_pel.free()
    shrinkwrap_to_body(obj, body_obj, offset=0.018)

    bm_all = bmesh.new()
    bm_all.from_mesh(mesh)

    # 2. Build each leg independently, shrinkwrap, clamp away from midline (x=0), then merge
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        leg_mesh = bpy.data.meshes.new(f"_{name}_Leg_{side}_Tmp")
        leg_obj = bpy.data.objects.new(f"_{name}_Leg_{side}_Tmp", leg_mesh)
        link_exclusively(leg_obj, col)

        bm_leg = bmesh.new()
        th_h = Vector(BONE_SPECS[f"Thigh.{side}"][0])
        th_t = Vector(BONE_SPECS[f"Thigh.{side}"][1])
        sh_h = Vector(BONE_SPECS[f"Shin.{side}"][0])
        sh_t = Vector(BONE_SPECS[f"Shin.{side}"][1])

        build_arm_segment_shell(bm_leg, th_h + Vector((0.0, 0.0, 0.04)), th_t, 0.090, 0.070, segments=22, mat_index=0)
        build_arm_segment_shell(bm_leg, sh_h, sh_h.lerp(sh_t, 0.86), 0.070, 0.054, segments=22, mat_index=0)
        bmesh.ops.recalc_face_normals(bm_leg, faces=bm_leg.faces)
        bm_leg.to_mesh(leg_mesh)
        bm_leg.free()

        shrinkwrap_to_body(leg_obj, body_obj, offset=0.014)
        for v in leg_mesh.vertices:
            if s * v.co.x < 0.014:
                v.co.x = s * 0.014
        leg_mesh.update()
        bm_all.from_mesh(leg_mesh)

        bpy.data.objects.remove(leg_obj, do_unlink=True)
        bpy.data.meshes.remove(leg_mesh, do_unlink=True)

    bmesh.ops.solidify(bm_all, geom=list(bm_all.faces), thickness=0.007)

    # Optional reinforced knee guards & right-thigh utility strap
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        sh_h = Vector(BONE_SPECS[f"Shin.{side}"][0])
        if knee_pad_mat is not None:
            ret_k = bmesh.ops.create_uvsphere(bm_all, u_segments=14, v_segments=8, radius=0.066)
            to_del = [v for v in ret_k["verts"] if v.co.y > 0.008]
            bmesh.ops.delete(bm_all, geom=to_del, context="VERTS")
            rem = [v for v in ret_k["verts"] if v.is_valid]
            bmesh.ops.transform(bm_all, matrix=Matrix.Translation(sh_h + Vector((s * 0.004, -0.028, 0.010))), verts=rem)
            for v in rem:
                for f in v.link_faces:
                    f.material_index = knee_pad_mat
                    f.smooth = True

    if thigh_strap:
        th_h = Vector(BONE_SPECS["Thigh.R"][0])
        th_t = Vector(BONE_SPECS["Thigh.R"][1])
        p_a = th_h.lerp(th_t, 0.36)
        p_b = th_h.lerp(th_t, 0.50)
        strap_start = len(bm_all.faces)
        build_arm_segment_shell(bm_all, p_a, p_b, 0.100, 0.096, segments=22, mat_index=1)
        bm_all.faces.ensure_lookup_table()
        bmesh.ops.solidify(bm_all, geom=bm_all.faces[strap_start:], thickness=0.007)
        add_box_to_bm(bm_all, p_a.lerp(p_b, 0.5) + Vector((-0.100, 0.0, 0.0)), (0.018, 0.036, 0.042), mat_index=2)

    bmesh.ops.recalc_face_normals(bm_all, faces=bm_all.faces)
    bm_all.to_mesh(mesh)
    bm_all.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, mat_list)
    return obj


def build_hunter_tunic(col, body_obj, mats):
    """Build woodland archer tunic with reinforced leather chest panels, short sleeves, utility belt, pouches, and split tails."""
    mesh = bpy.data.meshes.new("Hunt_Tunic_Mesh")
    obj = bpy.data.objects.new("Hunt_Tunic", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    tunic_rings = [
        ellipse_ring((0.0, 0.008, z_val), 0.175, 0.125, segments=34, front_bulge=0.016)
        for z_val in (0.96, 1.00, 1.04, 1.08, 1.12, 1.16, 1.20, 1.24, 1.28, 1.32, 1.36, 1.40, 1.44, 1.48, 1.52, 1.55)
    ]
    add_ring_loft_bmesh(bm, tunic_rings, close_caps=False, mat_index=0, smooth=True)
    for side in ("L", "R"):
        ua_h = Vector(BONE_SPECS[f"UpperArm.{side}"][0])
        ua_t = Vector(BONE_SPECS[f"UpperArm.{side}"][1])
        build_arm_segment_shell(bm, ua_h, ua_h.lerp(ua_t, 0.48), 0.092, 0.074, segments=20, mat_index=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.025)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.009)

    # Reinforced leather vest panels (front left/right + back) pushed cleanly outside tunic
    detail_start = len(bm.verts)
    for s in (-1.0, 1.0):
        add_box_to_bm(bm, (s * 0.088, -0.116, 1.32), (0.120, 0.018, 0.32), rot_deg=(4.0, s * -6.0, s * -12.0), mat_index=1)
    add_box_to_bm(bm, (0.0, 0.122, 1.32), (0.24, 0.018, 0.32), mat_index=1)

    # Diagonal chest bandolier strap + brass buckle
    add_box_to_bm(bm, (0.0, -0.130, 1.31), (0.048, 0.020, 0.46), rot_deg=(0.0, 38.0, 0.0), mat_index=1)
    add_box_to_bm(bm, (0.0, 0.132, 1.31), (0.048, 0.020, 0.46), rot_deg=(0.0, 38.0, 0.0), mat_index=1)
    add_box_to_bm(bm, (-0.04, -0.144, 1.34), (0.056, 0.024, 0.052), rot_deg=(0.0, 38.0, 0.0), mat_index=2)
    bm.verts.ensure_lookup_table()
    # Push chest detail verts strictly outside Base_Body by >= 0.026m
    for v in bm.verts[detail_start:]:
        hit, loc, norm, _ = body_obj.closest_point_on_mesh(v.co)
        if hit and (v.co - loc).dot(norm) < 0.028:
            v.co = loc + norm * 0.028

    # Leather utility waist belt + buckle + 3 hip pouches
    belt_start = len(bm.faces)
    belt_rings = [
        ellipse_ring((0.0, 0.008, 0.980), 0.178, 0.132, segments=34),
        ellipse_ring((0.0, 0.008, 1.062), 0.178, 0.132, segments=34),
    ]
    add_ring_loft_bmesh(bm, belt_rings, close_caps=False, mat_index=1, smooth=True)
    bm.faces.ensure_lookup_table()
    bmesh.ops.solidify(bm, geom=bm.faces[belt_start:], thickness=0.010)
    add_box_to_bm(bm, (0.0, -0.140, 1.021), (0.064, 0.024, 0.064), mat_index=2)
    for px, py, rz in ((0.175, -0.058, -24.0), (-0.175, -0.058, 24.0), (0.162, 0.068, 22.0)):
        add_box_to_bm(bm, (px, py, 0.995), (0.064, 0.044, 0.095), rot_deg=(0.0, 0.0, rz), mat_index=1)
        add_box_to_bm(bm, (px * 1.06, py * 1.06, 1.015), (0.018, 0.018, 0.018), mat_index=2)

    # 4 flared split coat-tail flaps (left, right, back-left, back-right) cleared outside thighs
    for cx, cy, sx, sy, rot_x, rot_y in (
        (0.195, -0.064, 0.13, 0.018, -10.0, -14.0),
        (-0.195, -0.064, 0.13, 0.018, -10.0, 14.0),
        (0.120, 0.132, 0.14, 0.018, 12.0, -8.0),
        (-0.120, 0.132, 0.14, 0.018, 12.0, 8.0),
    ):
        add_box_to_bm(bm, (cx, cy, 0.85), (sx, sy, 0.27), rot_deg=(rot_x, rot_y, 0.0), mat_index=0, smooth=True)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_cloth"], mats["hunter_leather"], mats["gold"]])
    return obj


def build_hunter_cloak(col, body_obj, mats):
    """Build shrinkwrapped fur-trimmed woodland mantle, left-shoulder guard, and back half-cape."""
    mesh = bpy.data.meshes.new("Hunt_Cloak_Mesh")
    obj = bpy.data.objects.new("Hunt_Cloak", mesh)
    link_exclusively(obj, col)

    # Shrinkwrap shoulder mantle outside deltoids & trapezius first so shoulders NEVER clip
    bm = bmesh.new()
    mantle_rings = [
        ellipse_ring((0.0, 0.016, 1.360), 0.272, 0.168, segments=36),
        ellipse_ring((0.0, 0.015, 1.395), 0.268, 0.165, segments=36),
        ellipse_ring((0.0, 0.014, 1.430), 0.262, 0.162, segments=36),
        ellipse_ring((0.0, 0.013, 1.465), 0.252, 0.158, segments=36),
        ellipse_ring((0.0, 0.012, 1.500), 0.220, 0.146, segments=36),
        ellipse_ring((0.0, 0.011, 1.532), 0.180, 0.132, segments=36),
        ellipse_ring((0.0, 0.010, 1.565), 0.140, 0.118, segments=36),
    ]
    add_ring_loft_bmesh(bm, mantle_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.030)

    bm = bmesh.new()
    bm.from_mesh(mesh)

    fur_rings = [
        ellipse_ring((0.0, 0.014, 1.515), 0.174, 0.136, segments=30),
        ellipse_ring((0.0, 0.010, 1.582), 0.146, 0.124, segments=30),
    ]
    add_ring_loft_bmesh(bm, fur_rings, close_caps=False, mat_index=1, smooth=True)

    # Flared woodland half-cape draping cleanly down the back (+Y)
    rows, cols = 8, 9
    grid = []
    for r in range(rows):
        tz = r / (rows - 1)
        z = 0.84 + tz * 0.68
        half_w = 0.25 - 0.06 * tz
        y_base = 0.210 - 0.065 * tz
        row_v = []
        for c in range(cols):
            tx = (c / (cols - 1)) * 2.0 - 1.0
            x = tx * half_w
            y = y_base - 0.032 * (tx ** 2)
            row_v.append(bm.verts.new((x, y, z)))
        grid.append(row_v)
    for r in range(rows - 1):
        for c in range(cols - 1):
            f = bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
            f.material_index = 0
            f.smooth = True

    _push_bm_verts_outside_body(bm, body_obj, min_offset=0.026)
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.008)

    # Asymmetrical reinforced leather left-shoulder archer guard (+X)
    ret_p = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=0.122)
    to_del = [v for v in ret_p["verts"] if v.co.z < -0.02 or v.co.x < -0.03]
    bmesh.ops.delete(bm, geom=to_del, context="VERTS")
    rem = [v for v in ret_p["verts"] if v.is_valid]
    rot_m = Euler((0.0, math.radians(-18.0), 0.0), "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.238, 0.016, 1.474)) @ rot_m, verts=rem)
    p_faces = list({f for v in rem for f in v.link_faces})
    for f in p_faces:
        f.material_index = 2
        f.smooth = True
    bmesh.ops.solidify(bm, geom=p_faces, thickness=0.008)

    # Cloak front brass clasp
    add_box_to_bm(bm, (0.0, -0.132, 1.508), (0.052, 0.024, 0.036), mat_index=3)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_cloth"], mats["hunter_fur"], mats["hunter_leather"], mats["gold"]])
    return obj


def build_hunter_bracers(col, body_obj, mats):
    """Build leather archery forearm bracers with reinforced left string-guard and fingerless hand-wraps."""
    mesh = bpy.data.meshes.new("Hunt_Bracers_Mesh")
    obj = bpy.data.objects.new("Hunt_Bracers", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    for side in ("L", "R"):
        fa_h = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_t = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        hd_h = Vector(BONE_SPECS[f"Hand.{side}"][0])
        hd_t = Vector(BONE_SPECS[f"Hand.{side}"][1])
        build_arm_segment_shell(bm, fa_h.lerp(fa_t, 0.18), fa_t, 0.060, 0.048, segments=20, mat_index=0)
        build_arm_segment_shell(bm, hd_h, hd_h.lerp(hd_t, 0.56), 0.047, 0.043, segments=18, mat_index=1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.011)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    # Extra archer bowstring guard bands on Forearm.L + brass strap buckles
    fa_lh = Vector(BONE_SPECS["Forearm.L"][0])
    fa_lt = Vector(BONE_SPECS["Forearm.L"][1])
    for t0, t1 in ((0.28, 0.36), (0.58, 0.66), (0.82, 0.90)):
        build_arm_segment_shell(bm, fa_lh.lerp(fa_lt, t0), fa_lh.lerp(fa_lt, t1), 0.058, 0.056, segments=20, mat_index=2)
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.0065)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_leather"], mats["hunter_cloth"], mats["gold"]])
    return obj


def build_hunter_trousers(col, body_obj, mats):
    """Build woodland hunter trousers with knee pads and right-thigh leather strap."""
    return _build_shrinkwrapped_leg_trousers(
        col,
        body_obj,
        mats,
        [mats["hunter_cloth"], mats["hunter_leather"], mats["gold"]],
        "Hunt_Trousers",
        knee_pad_mat=1,
        thigh_strap=True,
    )


def build_hunter_boots(col, mats):
    """Build rugged leather hunting boots with folded fur cuffs and brass ankle straps."""
    mesh = bpy.data.meshes.new("Hunt_Boots_Mesh")
    obj = bpy.data.objects.new("Hunt_Boots", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        cx = s * 0.152
        cuff_rings = [
            ellipse_ring((cx, 0.008, 0.065), 0.055, 0.063, segments=22),
            ellipse_ring((cx, 0.010, 0.145), 0.058, 0.062, segments=22),
            ellipse_ring((cx, 0.012, 0.215), 0.062, 0.064, segments=22),
        ]
        add_ring_loft_bmesh(bm, cuff_rings, close_caps=False, mat_index=0, smooth=True)
        # Folded fur collar at boot top
        fur_rings = [
            ellipse_ring((cx, 0.012, 0.195), 0.067, 0.069, segments=22),
            ellipse_ring((cx, 0.012, 0.238), 0.069, 0.071, segments=22),
        ]
        add_ring_loft_bmesh(bm, fur_rings, close_caps=False, mat_index=1, smooth=True)
        # Brass ankle strap
        strap_rings = [
            ellipse_ring((cx, 0.009, 0.102), 0.061, 0.067, segments=22),
            ellipse_ring((cx, 0.009, 0.122), 0.061, 0.067, segments=22),
        ]
        add_ring_loft_bmesh(bm, strap_rings, close_caps=False, mat_index=2, smooth=True)
        # Boot foot & toe (extended heel clearance so bare foot never pokes out)
        foot_mat = Matrix.Translation((cx, -0.042, 0.044)) @ diag_scale_matrix(0.130, 0.272, 0.088)
        ret_f = bmesh.ops.create_cube(bm, size=1.0, matrix=foot_mat)
        sub_edges = list({e for v in ret_f["verts"] for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=sub_edges, offset=0.018, segments=2, affect="EDGES")
        ret_t = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=8, radius=0.056)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((cx, -0.152, 0.038)) @ diag_scale_matrix(1.0, 1.32, 0.68), verts=ret_t["verts"])
        for v in ret_t["verts"]:
            for f in v.link_faces:
                f.material_index = 0
                f.smooth = True

    bmesh.ops.solidify(bm, geom=[f for f in bm.faces if f.material_index in (1, 2)], thickness=0.005)
    for v in bm.verts:
        if v.co.z < 0.004:
            v.co.z = 0.0

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_leather"], mats["hunter_fur"], mats["gold"]])
    return obj


def build_hunter_hood(col, mats):
    """Build sculpted pointed ranger hood enclosing the skull cleanly with open face arch and trailing cowl tail."""
    mesh = bpy.data.meshes.new("Hunt_Hood_Mesh")
    obj = bpy.data.objects.new("Hunt_Hood", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    hood_rings = [
        ellipse_ring((0.0, 0.012, 1.595), 0.128, 0.132, segments=28),
        ellipse_ring((0.0, 0.008, 1.660), 0.122, 0.132, segments=28),
        ellipse_ring((0.0, 0.004, 1.745), 0.120, 0.134, segments=28, front_bulge=0.024),
        ellipse_ring((0.0, 0.016, 1.825), 0.106, 0.128, segments=28, front_bulge=0.022),
        ellipse_ring((0.0, 0.048, 1.875), 0.068, 0.088, segments=28),
        ellipse_ring((0.0, 0.115, 1.855), 0.026, 0.036, segments=28),
        ellipse_ring((0.0, 0.175, 1.790), 0.006, 0.008, segments=28),
    ]
    add_ring_loft_bmesh(bm, hood_rings, close_caps=True, mat_index=0, smooth=True)

    # Open generous front arch for face & chin visibility
    cut_faces = [
        f for f in bm.faces
        if f.calc_center_median().y < -0.046
        and 1.605 < f.calc_center_median().z < 1.775
        and abs(f.calc_center_median().x) < 0.086
    ]
    bmesh.ops.delete(bm, geom=cut_faces, context="FACES")

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.009)

    # Leather brow trim & fur neck collar fringe
    for f in bm.faces:
        cent = f.calc_center_median()
        if cent.z < 1.615:
            f.material_index = 2
        elif cent.y < -0.075 and 1.755 < cent.z < 1.815:
            f.material_index = 1

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_cloth"], mats["hunter_leather"], mats["hunter_fur"]])
    return obj


def build_mage_robe(col, body_obj, mats):
    """Build arcane battle-mage robe with gold placket, teal silk sash, crystal buckle, and split lower panels."""
    mesh = bpy.data.meshes.new("Mage_Robe_Mesh")
    obj = bpy.data.objects.new("Mage_Robe", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    upper_rings = [
        ellipse_ring((0.0, 0.008, z_val), 0.180, 0.130, segments=34, front_bulge=0.018)
        for z_val in (0.93, 0.97, 1.01, 1.05, 1.09, 1.13, 1.17, 1.21, 1.25, 1.29, 1.33, 1.37, 1.41, 1.45, 1.49, 1.52, 1.55)
    ]
    add_ring_loft_bmesh(bm, upper_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.025)

    bm = bmesh.new()
    bm.from_mesh(mesh)

    # Wide teal silk waist sash (Z = 0.955..1.080)
    sash_rings = [
        ellipse_ring((0.0, 0.006, 0.955), 0.184, 0.138, segments=34),
        ellipse_ring((0.0, 0.008, 1.020), 0.180, 0.134, segments=34),
        ellipse_ring((0.0, 0.008, 1.080), 0.180, 0.132, segments=34),
    ]
    add_ring_loft_bmesh(bm, sash_rings, close_caps=False, mat_index=2, smooth=True)

    # Split lower battle-mage robe panels (Z = 0.30..1.01):
    # 1. Narrow ornate front embroidered stole (|x| < 0.095, cleared forward at y=-0.165..-0.195)
    add_box_to_bm(bm, (0.0, -0.174, 0.68), (0.17, 0.020, 0.66), rot_deg=(4.5, 0.0, 0.0), mat_index=0, smooth=True)
    add_box_to_bm(bm, (0.0, -0.184, 0.68), (0.044, 0.012, 0.66), rot_deg=(4.5, 0.0, 0.0), mat_index=1)

    # 2. Flared back coat-tail (y=+0.150..+0.24 down to Z=0.30)
    rows, cols = 7, 9
    back_grid = []
    for r in range(rows):
        tz = r / (rows - 1)
        z = 0.30 + tz * 0.70
        hw = 0.26 - 0.09 * tz
        yb = 0.240 - 0.09 * tz
        row_v = []
        for c in range(cols):
            tx = (c / (cols - 1)) * 2.0 - 1.0
            x = tx * hw
            y = yb - 0.032 * (tx ** 2)
            row_v.append(bm.verts.new((x, y, z)))
        back_grid.append(row_v)
    for r in range(rows - 1):
        for c in range(cols - 1):
            f = bm.faces.new((back_grid[r][c], back_grid[r][c + 1], back_grid[r + 1][c + 1], back_grid[r + 1][c]))
            f.material_index = 1 if r == 0 else 0
            f.smooth = True

    # 3. Left & right flared outer-thigh side robe panels (Z = 0.34..1.00)
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        side_grid = []
        for r in range(rows):
            tz = r / (rows - 1)
            z = 0.34 + tz * 0.66
            x_center = s * (0.275 - 0.095 * tz)
            half_y = 0.175 - 0.04 * tz
            row_v = []
            for c in range(7):
                ty = (c / 6.0) * 2.0 - 1.0
                y = ty * half_y
                x = x_center - s * 0.035 * (ty ** 2)
                row_v.append(bm.verts.new((x, y, z)))
            side_grid.append(row_v)
        for r in range(rows - 1):
            for c in range(6):
                f = bm.faces.new((side_grid[r][c], side_grid[r][c + 1], side_grid[r + 1][c + 1], side_grid[r + 1][c]))
                f.material_index = 1 if r == 0 else 0
                f.smooth = True

    _push_bm_verts_outside_body(bm, body_obj, min_offset=0.024)
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.008)

    # Raised gold chest & back placket + glowing arcane crystal waist clasp pushed outside body
    pl_start = len(bm.verts)
    add_box_to_bm(bm, (0.0, -0.142, 1.29), (0.048, 0.018, 0.44), mat_index=1)
    add_box_to_bm(bm, (0.0, 0.140, 1.29), (0.048, 0.018, 0.44), mat_index=1)
    add_box_to_bm(bm, (0.0, -0.150, 1.022), (0.068, 0.022, 0.068), mat_index=1)
    ret_c = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.026)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, -0.160, 1.022)) @ diag_scale_matrix(0.9, 0.6, 1.25), verts=ret_c["verts"])
    for v in ret_c["verts"]:
        for f in v.link_faces:
            f.material_index = 3
            f.smooth = False
    bm.verts.ensure_lookup_table()
    for v in bm.verts[pl_start:]:
        hit, loc, norm, _ = body_obj.closest_point_on_mesh(v.co)
        if hit and (v.co - loc).dot(norm) < 0.028:
            v.co = loc + norm * 0.028

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["mage_cloth"], mats["mage_trim"], mats["mage_sash"], mats["arcane_crystal"]])
    return obj


def build_mage_mantle(col, body_obj, mats):
    """Build shrinkwrapped arcane shoulder shawl, high sorcerer stand-up collar, and glowing crystal clasp."""
    mesh = bpy.data.meshes.new("Mage_Mantle_Mesh")
    obj = bpy.data.objects.new("Mage_Mantle", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    # Wide teal shoulder shawl shrinkwrapped outside deltoids & chest
    shawl_rings = [
        ellipse_ring((0.0, 0.016, 1.355), 0.278, 0.176, segments=36),
        ellipse_ring((0.0, 0.015, 1.390), 0.272, 0.172, segments=36),
        ellipse_ring((0.0, 0.014, 1.425), 0.266, 0.168, segments=36),
        ellipse_ring((0.0, 0.013, 1.460), 0.258, 0.164, segments=36),
        ellipse_ring((0.0, 0.012, 1.495), 0.230, 0.152, segments=36),
        ellipse_ring((0.0, 0.011, 1.528), 0.188, 0.136, segments=36),
        ellipse_ring((0.0, 0.010, 1.558), 0.148, 0.122, segments=36),
    ]
    add_ring_loft_bmesh(bm, shawl_rings, close_caps=False, mat_index=0, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.030)

    bm = bmesh.new()
    bm.from_mesh(mesh)

    # Gold border band at lower hem of shawl
    hem_rings = [
        ellipse_ring((0.0, 0.016, 1.325), 0.278, 0.178, segments=34),
        ellipse_ring((0.0, 0.016, 1.360), 0.272, 0.174, segments=34),
    ]
    add_ring_loft_bmesh(bm, hem_rings, close_caps=False, mat_index=1, smooth=True)

    # High flared sorcerer stand-up collar wrapping sides & back of neck (open in front)
    c_rows, c_cols = 5, 16
    col_grid = []
    for r in range(c_rows):
        tz = r / (c_rows - 1)
        z = 1.540 + tz * 0.175
        rx = 0.128 + 0.050 * tz
        ry = 0.120 + 0.045 * tz
        row_v = []
        for c in range(c_cols):
            ang = math.radians(-35.0 + (250.0 * c / (c_cols - 1)))
            x = rx * math.cos(ang)
            y = 0.012 + ry * math.sin(ang)
            row_v.append(bm.verts.new((x, y, z)))
        col_grid.append(row_v)
    for r in range(c_rows - 1):
        for c in range(c_cols - 1):
            f = bm.faces.new((col_grid[r][c], col_grid[r][c + 1], col_grid[r + 1][c + 1], col_grid[r + 1][c]))
            f.material_index = 1 if r == c_rows - 2 else 2
            f.smooth = True

    _push_bm_verts_outside_body(bm, body_obj, min_offset=0.028)
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.008)

    # Front glowing crystal clasp brooch
    add_box_to_bm(bm, (0.0, -0.152, 1.495), (0.062, 0.022, 0.062), rot_deg=(0.0, 45.0, 0.0), mat_index=1)
    ret_g = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.024)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, -0.163, 1.495)) @ diag_scale_matrix(1.0, 0.55, 1.25), verts=ret_g["verts"])
    for v in ret_g["verts"]:
        for f in v.link_faces:
            f.material_index = 3
            f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["mage_sash"], mats["mage_trim"], mats["mage_cloth"], mats["arcane_crystal"]])
    return obj


def build_mage_sleeves(col, body_obj, mats):
    """Build tapered upper sleeves flowing into flared wizard bell-sleeves with gold rune cuffs and hand-wraps."""
    mesh = bpy.data.meshes.new("Mage_Sleeves_Mesh")
    obj = bpy.data.objects.new("Mage_Sleeves", mesh)
    link_exclusively(obj, col)

    # Upper arm + hand wraps fitted to body first
    bm = bmesh.new()
    for side in ("L", "R"):
        ua_h = Vector(BONE_SPECS[f"UpperArm.{side}"][0])
        ua_t = Vector(BONE_SPECS[f"UpperArm.{side}"][1])
        hd_h = Vector(BONE_SPECS[f"Hand.{side}"][0])
        hd_t = Vector(BONE_SPECS[f"Hand.{side}"][1])
        build_arm_segment_shell(bm, ua_h.lerp(ua_t, 0.08), ua_t, 0.078, 0.064, segments=20, mat_index=0)
        build_arm_segment_shell(bm, hd_h, hd_h.lerp(hd_t, 0.55), 0.045, 0.041, segments=18, mat_index=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    shrinkwrap_to_body(obj, body_obj, offset=0.011)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    for side in ("L", "R"):
        fa_h = Vector(BONE_SPECS[f"Forearm.{side}"][0])
        fa_t = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        # Flared wizard bell-sleeves widening gracefully toward the wrist
        build_arm_segment_shell(bm, fa_h, fa_h.lerp(fa_t, 0.78), 0.064, 0.095, segments=20, mat_index=0)
        build_arm_segment_shell(bm, fa_h.lerp(fa_t, 0.76), fa_h.lerp(fa_t, 0.90), 0.096, 0.104, segments=20, mat_index=1)
        build_arm_segment_shell(bm, fa_h.lerp(fa_t, 0.88), fa_t, 0.068, 0.062, segments=20, mat_index=2)

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.007)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["mage_cloth"], mats["mage_sash"], mats["mage_trim"]])
    return obj


def build_mage_trousers(col, body_obj, mats):
    """Build dark mystic under-trousers with gold knee rune bands."""
    return _build_shrinkwrapped_leg_trousers(
        col,
        body_obj,
        mats,
        [mats["mage_cloth"], mats["mage_trim"]],
        "Mage_Trousers",
        knee_pad_mat=1,
        thigh_strap=False,
    )


def build_mage_boots(col, mats):
    """Build sleek mystic indigo boots resting cleanly at Z=0.0 with teal cuffs and gold trim."""
    mesh = bpy.data.meshes.new("Mage_Boots_Mesh")
    obj = bpy.data.objects.new("Mage_Boots", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    for side in ("L", "R"):
        s = 1.0 if side == "L" else -1.0
        cx = s * 0.152
        cuff_rings = [
            ellipse_ring((cx, 0.008, 0.062), 0.052, 0.060, segments=22),
            ellipse_ring((cx, 0.010, 0.145), 0.056, 0.060, segments=22),
            ellipse_ring((cx, 0.012, 0.215), 0.060, 0.062, segments=22),
        ]
        add_ring_loft_bmesh(bm, cuff_rings, close_caps=False, mat_index=0, smooth=True)
        # Teal silk cuff & gold trim band
        sash_rings = [
            ellipse_ring((cx, 0.012, 0.198), 0.065, 0.067, segments=22),
            ellipse_ring((cx, 0.012, 0.236), 0.068, 0.070, segments=22),
        ]
        add_ring_loft_bmesh(bm, sash_rings, close_caps=False, mat_index=1, smooth=True)
        trim_rings = [
            ellipse_ring((cx, 0.012, 0.184), 0.064, 0.066, segments=22),
            ellipse_ring((cx, 0.012, 0.200), 0.065, 0.067, segments=22),
        ]
        add_ring_loft_bmesh(bm, trim_rings, close_caps=False, mat_index=2, smooth=True)

        foot_mat = Matrix.Translation((cx, -0.044, 0.042)) @ diag_scale_matrix(0.126, 0.272, 0.084)
        ret_f = bmesh.ops.create_cube(bm, size=1.0, matrix=foot_mat)
        sub_edges = list({e for v in ret_f["verts"] for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=sub_edges, offset=0.018, segments=2, affect="EDGES")
        # Subtly pointed mystic toe cap
        add_cone_feature(bm, (cx, -0.186, 0.036), 0.048, 0.095, rot_deg=(90.0, 0.0, 0.0), mat_index=0, segments=12)

    bmesh.ops.solidify(bm, geom=[f for f in bm.faces if f.material_index in (1, 2)], thickness=0.005)
    for v in bm.verts:
        if v.co.z < 0.004:
            v.co.z = 0.0

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["mage_cloth"], mats["mage_sash"], mats["mage_trim"]])
    return obj


def build_mage_hat(col, mats):
    """Build classic fantasy wide-brimmed crooked pointed Wizard Hat with teal band and arcane crystal gem."""
    mesh = bpy.data.meshes.new("Mage_Hat_Mesh")
    obj = bpy.data.objects.new("Mage_Hat", mesh)
    link_exclusively(obj, col)

    bm = bmesh.new()
    # 1. Gently waved wide brim around Z = 1.79
    brim_segs = 32
    inner_pts, mid_pts, outer_pts = [], [], []
    for i in range(brim_segs):
        ang = 2.0 * math.pi * i / brim_segs
        ca, sa = math.cos(ang), math.sin(ang)
        wave = 0.014 * math.sin(2.0 * ang) - 0.012 * sa
        inner_pts.append((0.108 * ca, 0.008 + 0.118 * sa, 1.785))
        mid_pts.append((0.200 * ca, 0.008 + 0.215 * sa, 1.792 + wave * 0.6))
        outer_pts.append((0.285 * ca, 0.008 + 0.305 * sa, 1.775 + wave))
    add_ring_loft_bmesh(bm, [inner_pts, mid_pts, outer_pts], close_caps=False, mat_index=0, smooth=True)

    # 2. Inner fitted skull-band + crooked pointed wizard spire rising to Z=2.28
    spire_pts = [
        (0.0, 0.008, 1.745),
        (0.0, 0.008, 1.795),
        (0.0, 0.012, 1.875),
        (-0.010, 0.024, 1.965),
        (-0.028, 0.052, 2.065),
        (-0.055, 0.095, 2.165),
        (-0.088, 0.145, 2.245),
        (-0.120, 0.195, 2.275),
    ]
    spire_radii = [
        (0.114, 0.124),
        (0.110, 0.120),
        (0.096, 0.104),
        (0.076, 0.082),
        (0.056, 0.060),
        (0.036, 0.038),
        (0.018, 0.018),
        (0.004, 0.004),
    ]
    _loft_profile_along_spine(bm, spire_pts, spire_radii, segments=26, mat_index=0, smooth=True, close_caps=True)

    # 3. Wrapped teal silk hatband + gold trim ring
    band_rings = [
        ellipse_ring((0.0, 0.009, 1.792), 0.116, 0.126, segments=28),
        ellipse_ring((0.0, 0.010, 1.842), 0.109, 0.118, segments=28),
    ]
    add_ring_loft_bmesh(bm, band_rings, close_caps=False, mat_index=1, smooth=True)
    trim_rings = [
        ellipse_ring((0.0, 0.010, 1.842), 0.110, 0.119, segments=28),
        ellipse_ring((0.0, 0.010, 1.856), 0.107, 0.116, segments=28),
    ]
    add_ring_loft_bmesh(bm, trim_rings, close_caps=False, mat_index=2, smooth=True)

    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.007)

    # 4. Gold buckle + glowing front arcane crystal gem on hatband
    add_box_to_bm(bm, (0.0, -0.116, 1.820), (0.044, 0.018, 0.044), mat_index=2)
    ret_c = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.020)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, -0.124, 1.820)) @ diag_scale_matrix(0.85, 0.55, 1.25), verts=ret_c["verts"])
    for v in ret_c["verts"]:
        for f in v.link_faces:
            f.material_index = 3
            f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["mage_cloth"], mats["mage_sash"], mats["mage_trim"], mats["arcane_crystal"]])
    return obj


def build_weapon_bow(col_weapons, mats):
    """Build sculpted laminated yew recurve bow centered at grip (0,0,0), stave along Z, facing -Y."""
    mesh = bpy.data.meshes.new("Weapon_Bow_Mesh")
    obj = bpy.data.objects.new("Weapon_Bow", mesh)
    link_exclusively(obj, col_weapons)

    bm = bmesh.new()
    # Sculpted recurve bow spine from Z=-0.56 to +0.56 (clears floor comfortably in Run/Meditate)
    stave_pts = []
    stave_radii = []
    steps = 19
    for k in range(steps):
        t = (k / (steps - 1)) * 2.0 - 1.0  # -1..+1
        az = abs(t)
        z = t * 0.56
        if az < 0.18:
            y = -0.026 * (1.0 - (az / 0.18) ** 2)
        elif az < 0.78:
            u = (az - 0.18) / 0.60
            y = 0.150 * (u ** 1.35)
        else:
            u = (az - 0.78) / 0.22
            # Smooth forward recurve tip flare
            y = 0.150 + 0.022 * u - 0.038 * (u ** 2)
        rx = 0.017 - 0.008 * (az ** 1.2)
        ry = 0.021 - 0.011 * (az ** 1.1)
        stave_pts.append((0.0, y, z))
        stave_radii.append((rx, ry))
    _loft_profile_along_spine(bm, stave_pts, stave_radii, segments=14, mat_index=0, smooth=True, close_caps=True)

    # Leather hand-grip wrap & gold grip ferrules around Z = -0.08..+0.08
    grip_rings = [
        ellipse_ring((0.0, -0.016, -0.085), 0.020, 0.024, segments=14),
        ellipse_ring((0.0, -0.026, 0.0), 0.021, 0.025, segments=14),
        ellipse_ring((0.0, -0.016, 0.085), 0.020, 0.024, segments=14),
    ]
    add_ring_loft_bmesh(bm, grip_rings, close_caps=True, mat_index=1, smooth=True)
    for fz in (-0.090, 0.090):
        add_box_to_bm(bm, (0.0, -0.016, fz), (0.042, 0.048, 0.016), mat_index=2)
    # Arrow rest shelf
    add_box_to_bm(bm, (-0.022, -0.022, 0.072), (0.026, 0.026, 0.012), mat_index=2)

    # Carved bone nock tips at top and bottom limb ends
    for sz in (-1.0, 1.0):
        tip_y = stave_pts[-1][1]
        tip_z = sz * 0.56
        add_cone_feature(bm, (0.0, tip_y - 0.004, tip_z + sz * 0.022), 0.011, 0.052, rot_deg=(12.0 if sz > 0 else 168.0, 0.0, 0.0), mat_index=3, segments=10)

    # Taut cylindrical hemp bowstring + center leather serving wrap
    nock_y = stave_pts[-1][1] + 0.012
    add_cylinder_to_bm(bm, (0.0, nock_y, -0.548), (0.0, nock_y, 0.548), 0.0032, segments=8, mat_index=4, smooth=True)
    add_cylinder_to_bm(bm, (0.0, nock_y, -0.055), (0.0, nock_y, 0.055), 0.0046, segments=8, mat_index=1, smooth=True)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["bow_wood"], mats["hunter_leather"], mats["gold"], mats["bone"], mats["bow_string"]])

    hl_mid = Vector(BONE_SPECS["Hand.L"][0]).lerp(Vector(BONE_SPECS["Hand.L"][1]), 0.45)
    obj.location = hl_mid + Vector((0.025, -0.020, 0.0))
    obj.rotation_euler = Euler((math.radians(-18.0), math.radians(-12.0), math.radians(18.0)), "XYZ")
    return obj


def build_weapon_quiver(col_weapons, mats):
    """Build leather back quiver with brass rim and 6 feathered wooden arrows."""
    mesh = bpy.data.meshes.new("Weapon_Quiver_Mesh")
    obj = bpy.data.objects.new("Weapon_Quiver", mesh)
    link_exclusively(obj, col_weapons)

    bm = bmesh.new()
    # Tapered oval oiled-leather quiver body (Z = -0.25..+0.25)
    q_rings = [
        ellipse_ring((0.0, 0.0, -0.25), 0.042, 0.032, segments=18),
        ellipse_ring((0.0, 0.0, -0.08), 0.056, 0.042, segments=18),
        ellipse_ring((0.0, 0.0, 0.14), 0.068, 0.048, segments=18),
        ellipse_ring((0.0, 0.0, 0.25), 0.074, 0.052, segments=18),
    ]
    add_ring_loft_bmesh(bm, q_rings, close_caps=True, mat_index=0, smooth=True)
    # Embossed brass mouth collar & bottom cap
    rim_rings = [
        ellipse_ring((0.0, 0.0, 0.22), 0.077, 0.055, segments=18),
        ellipse_ring((0.0, 0.0, 0.26), 0.079, 0.057, segments=18),
    ]
    add_ring_loft_bmesh(bm, rim_rings, close_caps=False, mat_index=1, smooth=True)
    bmesh.ops.solidify(bm, geom=bm.faces[-18:], thickness=0.005)
    add_box_to_bm(bm, (0.0, -0.048, 0.16), (0.032, 0.018, 0.032), mat_index=1)
    add_box_to_bm(bm, (0.0, -0.040, -0.14), (0.030, 0.018, 0.030), mat_index=1)

    # 6 wooden arrow shafts with 3 feathered fletching vanes each
    arrow_specs = [
        (-0.032, -0.014, -4.0, 3.0, 0.42),
        (-0.010, 0.016, 3.0, -2.0, 0.44),
        (0.014, -0.015, -2.0, 4.0, 0.41),
        (0.034, 0.012, 4.0, 2.0, 0.43),
        (-0.022, 0.004, 2.0, -4.0, 0.39),
        (0.020, 0.002, -3.0, -2.0, 0.40),
    ]
    for idx, (ax, ay, rx, ry, top_z) in enumerate(arrow_specs):
        a_start = len(bm.verts)
        add_cylinder_to_bm(bm, (ax, ay, 0.14), (ax, ay, top_z), 0.0048, segments=8, mat_index=2, smooth=True)
        # 3 fletching vanes near arrow nock
        for k in range(3):
            vang = 120.0 * k
            vx = ax + math.cos(math.radians(vang)) * 0.012
            vy = ay + math.sin(math.radians(vang)) * 0.012
            add_box_to_bm(bm, (vx, vy, top_z - 0.055), (0.0028, 0.022, 0.068), rot_deg=(0.0, 0.0, vang + 90.0), mat_index=3 if (idx % 2 == 0) else 4)
        bm.verts.ensure_lookup_table()
        rot_a = Euler((math.radians(rx), math.radians(ry), 0.0), "XYZ").to_matrix().to_4x4()
        bmesh.ops.transform(bm, matrix=rot_a, verts=bm.verts[a_start:])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["hunter_leather"], mats["gold"], mats["bow_wood"], mats["hunter_cloth"], mats["bow_string"]])

    # Diagonal on upper back (Chest socket), arrow fletchings over right shoulder (-X)
    obj.location = Vector((-0.02, 0.195, 1.29))
    obj.rotation_euler = Euler((math.radians(8.0), math.radians(28.0), math.radians(0.0)), "XYZ")
    return obj


def build_weapon_mage_staff(col_weapons, mats):
    """Build gnarled arcane mage staff centered at grip (0,0,0) with gilded prongs and glowing floating crystal."""
    mesh = bpy.data.meshes.new("Weapon_Mage_Staff_Mesh")
    obj = bpy.data.objects.new("Weapon_Mage_Staff", mesh)
    link_exclusively(obj, col_weapons)

    bm = bmesh.new()
    # Gently organic gnarled wood shaft (Z = -0.72..+0.78)
    shaft_pts = [
        (0.0, 0.0, -0.72),
        (0.004, -0.003, -0.42),
        (0.0, 0.0, -0.10),
        (0.0, 0.0, 0.10),
        (-0.005, 0.004, 0.42),
        (0.006, -0.004, 0.65),
        (0.0, 0.0, 0.78),
    ]
    shaft_radii = [0.015, 0.017, 0.018, 0.018, 0.020, 0.024, 0.028]
    _loft_profile_along_spine(bm, shaft_pts, shaft_radii, segments=14, mat_index=0, smooth=True, close_caps=True)

    # Leather grip wrap & bottom brass ferrule
    grip_rings = [
        ellipse_ring((0.0, 0.0, -0.11), 0.021, 0.021, 14),
        ellipse_ring((0.0, 0.0, 0.11), 0.021, 0.021, 14),
    ]
    add_ring_loft_bmesh(bm, grip_rings, close_caps=True, mat_index=1, smooth=True)
    add_cone_feature(bm, (0.0, 0.0, -0.75), 0.017, 0.07, rot_deg=(180.0, 0.0, 0.0), mat_index=2, segments=12)

    # Ornate gold collar rings below crown
    for cz, cr in ((0.72, 0.032), (0.78, 0.038)):
        col_r = [ellipse_ring((0.0, 0.0, cz - 0.014), cr, cr, 16), ellipse_ring((0.0, 0.0, cz + 0.014), cr, cr, 16)]
        add_ring_loft_bmesh(bm, col_r, close_caps=True, mat_index=2, smooth=True)

    # 4 curved gilded crescent prongs cradling a glowing floating crystal orb
    for k in range(4):
        ang = math.radians(45.0 + 90.0 * k)
        ca, sa = math.cos(ang), math.sin(ang)
        prong_pts = [
            (0.026 * ca, 0.026 * sa, 0.78),
            (0.068 * ca, 0.068 * sa, 0.85),
            (0.074 * ca, 0.074 * sa, 0.94),
            (0.036 * ca, 0.036 * sa, 1.00),
        ]
        _loft_profile_along_spine(bm, prong_pts, [0.011, 0.010, 0.008, 0.004], segments=8, mat_index=2, smooth=True, close_caps=True)

    # Floating faceted arcane crystal at crown (Z = 0.89)
    ret_c = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.052)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, 0.0, 0.895)) @ diag_scale_matrix(0.85, 0.85, 1.38), verts=ret_c["verts"])
    for v in ret_c["verts"]:
        for f in v.link_faces:
            f.material_index = 3
            f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["bow_wood"], mats["hunter_leather"], mats["mage_trim"], mats["arcane_crystal"]])

    hand_mid = Vector(BONE_SPECS["Hand.R"][0]).lerp(Vector(BONE_SPECS["Hand.R"][1]), 0.45)
    obj.location = hand_mid + Vector((-0.02, -0.02, 0.0))
    obj.rotation_euler = Euler((math.radians(-18.0), math.radians(8.0), math.radians(-12.0)), "XYZ")
    return obj


def point_to_segment_distance(pt, a, b):
    """Return shortest distance from point pt to segment [a, b]."""
    ab = b - a
    len_sq = ab.length_squared
    if len_sq < 1e-10:
        return (pt - a).length
    t = max(0.0, min(1.0, (pt - a).dot(ab) / len_sq))
    proj = a + ab * t
    return (pt - proj).length


def assign_anatomical_weights(obj):
    """Assign smooth region-aware bone weights to Base_Body or Base_Leather_Briefs."""
    deform_bones = [name for name, (_, _, _, deform) in BONE_SPECS.items() if deform]
    for name in deform_bones:
        if name not in obj.vertex_groups:
            obj.vertex_groups.new(name=name)

    segs = {name: (Vector(BONE_SPECS[name][0]), Vector(BONE_SPECS[name][1])) for name in deform_bones}

    for vert in obj.data.vertices:
        p = vert.co
        if p.z < 0.94:
            side = "L" if p.x >= 0.0 else "R"
            candidates = ["Pelvis", f"Thigh.{side}", f"Shin.{side}", f"Foot.{side}"]
        elif abs(p.x) > 0.175 and p.z > 0.85:
            side = "L" if p.x >= 0.0 else "R"
            candidates = ["Chest", f"UpperArm.{side}", f"Forearm.{side}", f"Hand.{side}"]
        elif p.z > 1.53 and abs(p.x) < 0.125:
            candidates = ["Chest", "Neck", "Head"]
        else:
            candidates = ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
            if p.z > 1.32:
                candidates.append("UpperArm.L" if p.x >= 0.0 else "UpperArm.R")
            if p.z < 1.02:
                candidates.append("Thigh.L" if p.x >= 0.0 else "Thigh.R")

        raw_weights = {
            bname: math.exp(-((point_to_segment_distance(p, segs[bname][0], segs[bname][1]) / 0.11) ** 2))
            for bname in candidates
        }
        total = sum(raw_weights.values())
        if total < 1e-8:
            best = min(deform_bones, key=lambda b: point_to_segment_distance(p, segs[b][0], segs[b][1]))
            obj.vertex_groups[best].add([vert.index], 1.0, "REPLACE")
        else:
            for bname, w in raw_weights.items():
                norm_w = w / total
                if norm_w > 0.01:
                    obj.vertex_groups[bname].add([vert.index], norm_w, "REPLACE")


def transfer_weights_from_body(target_obj, body_obj):
    """Transfer normalized vertex group weights from Base_Body to modular armor via KDTree."""
    for vg in body_obj.vertex_groups:
        if vg.name not in target_obj.vertex_groups:
            target_obj.vertex_groups.new(name=vg.name)

    body_verts = body_obj.data.vertices
    kd_all = kdtree.KDTree(len(body_verts))
    for i, v in enumerate(body_verts):
        kd_all.insert(v.co, i)
    kd_all.balance()

    group_names = {vg.index: vg.name for vg in body_obj.vertex_groups}
    body_weights = [
        {group_names[g.group]: g.weight for g in v.groups if g.weight > 0.0}
        for v in body_verts
    ]

    for vert in target_obj.data.vertices:
        matches = kd_all.find_n(vert.co, 4)
        accum = {}
        total_inv = 0.0
        for _, idx, dist in matches:
            if abs(vert.co.x) > 0.08 and (vert.co.x * body_verts[idx].co.x) < 0.0:
                continue
            inv_d = 1.0 / max(dist, 1e-4)
            total_inv += inv_d
            for gname, w in body_weights[idx].items():
                accum[gname] = accum.get(gname, 0.0) + w * inv_d

        if total_inv <= 0.0 or not accum:
            _, idx, _ = matches[0]
            accum = dict(body_weights[idx])

        norm = sum(accum.values())
        if norm > 0.0:
            for gname, w in accum.items():
                nw = w / norm
                if nw > 0.01:
                    target_obj.vertex_groups[gname].add([vert.index], nw, "REPLACE")


def bind_deformable_to_armature(obj, arm_obj):
    """Parent deformable mesh to Character_Armature and attach Armature modifier."""
    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj
    mod.use_vertex_groups = True


def parent_to_bone_socket(obj, arm_obj, bone_name):
    """Parent rigid attachment to a specific bone socket preserving world transform."""
    world_mat = obj.matrix_world.copy()
    obj.parent = arm_obj
    obj.parent_type = "BONE"
    obj.parent_bone = bone_name
    bpy.context.view_layer.update()
    obj.matrix_world = world_mat
    bpy.context.view_layer.update()


def verify_rig_and_weights(arm_obj, deformable_objs, attachment_specs):
    """Validate normalized vertex weights and test bone socket attachment transform."""
    for obj in deformable_objs:
        unweighted = sum(1 for v in obj.data.vertices if sum(g.weight for g in v.groups) < 0.9)
        print(f"[WEIGHTS] {obj.name}: verts={len(obj.data.vertices)}, unweighted={unweighted}")
        if unweighted > 0:
            raise RuntimeError(f"Unweighted vertices detected on {obj.name}: {unweighted}")

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    for obj, bone_name in attachment_specs:
        before = obj.matrix_world.translation.copy()
        pbone = arm_obj.pose.bones[bone_name]
        pbone.rotation_mode = "XYZ"
        pbone.rotation_euler = Euler((math.radians(25.0), 0.0, 0.0), "XYZ")
        bpy.context.view_layer.update()
        after = obj.matrix_world.translation.copy()
        pbone.rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
        bpy.context.view_layer.update()
        print(f"[SOCKET] {obj.name} -> {bone_name}: delta={(after - before).length:.4f}m")
    bpy.ops.object.mode_set(mode="OBJECT")


def smoothstep(edge0, edge1, x):
    """Smooth Hermite interpolation between 0 and 1."""
    t = max(0.0, min(1.0, (x - edge0) / max(1e-6, edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def gaussian_band(x, center, width):
    """Smooth bell-curve weight centered at center with given width."""
    return math.exp(-(((x - center) / width) ** 2))


def closest_point_on_segment(pt, a, b):
    """Return closest point on segment [a, b] to point pt."""
    ab = b - a
    len_sq = ab.length_squared
    if len_sq < 1e-10:
        return a.copy()
    t = max(0.0, min(1.0, (pt - a).dot(ab) / len_sq))
    return a + ab * t


BODY_PROFILES = {
    "Body_Lean": {
        "chest_x": -0.10, "chest_y": -0.10,
        "waist_x": -0.18, "waist_y": -0.16,
        "hip_x": -0.10, "hip_y": -0.10,
        "neck_xy": -0.12,
        "arm_girth": -0.18,
        "leg_girth": -0.16,
        "belly_y": 0.010,
        "height_scale": 1.03,
    },
    "Body_Gladiator": {
        "chest_x": 0.16, "chest_y": 0.14,
        "waist_x": -0.10, "waist_y": -0.08,
        "hip_x": 0.02, "hip_y": 0.04,
        "neck_xy": 0.14,
        "arm_girth": 0.15,
        "leg_girth": 0.12,
        "belly_y": 0.0,
        "height_scale": 1.01,
    },
    "Body_Heavy": {
        "chest_x": 0.21, "chest_y": 0.24,
        "waist_x": 0.25, "waist_y": 0.30,
        "hip_x": 0.18, "hip_y": 0.20,
        "neck_xy": 0.25,
        "arm_girth": 0.24,
        "leg_girth": 0.22,
        "belly_y": -0.032,
        "height_scale": 0.96,
    },
}


def deform_point_for_body_type(co, profile_name):
    """Evaluate continuous anatomical body-type deformation field at coordinate co."""
    cfg = BODY_PROFILES[profile_name]
    x, y, z = co.x, co.y, co.z

    # Keep head skull proportions natural while translating vertically with height_scale
    w_head = smoothstep(1.57, 1.67, z)
    w_body = 1.0 - w_head
    w_neck = gaussian_band(z, 1.56, 0.065) * w_body
    w_chest = gaussian_band(z, 1.40, 0.14) * w_body
    w_waist = gaussian_band(z, 1.13, 0.11) * w_body
    w_hip = gaussian_band(z, 0.94, 0.10) * w_body

    # Torso / neck horizontal scaling (attenuated outside shoulders so arms scale radially)
    torso_mask = 1.0 - smoothstep(0.20, 0.30, abs(x))
    scale_x = 1.0 + torso_mask * (
        cfg["chest_x"] * w_chest + cfg["waist_x"] * w_waist + cfg["hip_x"] * w_hip + cfg["neck_xy"] * w_neck
    )
    scale_y = 1.0 + torso_mask * (
        cfg["chest_y"] * w_chest + cfg["waist_y"] * w_waist + cfg["hip_y"] * w_hip + cfg["neck_xy"] * w_neck
    )
    nx = x * scale_x
    ny = y * scale_y + torso_mask * cfg["belly_y"] * w_waist

    # Radial limb girth scaling around arm and leg centerlines
    w_arm = smoothstep(0.22, 0.32, abs(x)) * smoothstep(0.88, 1.08, z)
    if w_arm > 1e-4:
        side = "L" if x >= 0.0 else "R"
        ua_a, ua_b = Vector(BONE_SPECS[f"UpperArm.{side}"][0]), Vector(BONE_SPECS[f"UpperArm.{side}"][1])
        fa_b = Vector(BONE_SPECS[f"Forearm.{side}"][1])
        hd_b = Vector(BONE_SPECS[f"Hand.{side}"][1])
        c1 = closest_point_on_segment(co, ua_a, ua_b)
        c2 = closest_point_on_segment(co, ua_b, fa_b)
        c3 = closest_point_on_segment(co, fa_b, hd_b)
        axis_pt = min((c1, c2, c3), key=lambda c: (co - c).length_squared)
        # Keep hand fingers/palm less inflated than biceps/forearms
        w_hand_fade = 1.0 - 0.55 * smoothstep(0.57, 0.69, abs(x))
        arm_offset = co - axis_pt
        g = cfg["arm_girth"] * w_arm * w_hand_fade
        nx += arm_offset.x * g
        ny += arm_offset.y * g
        z_arm_delta = arm_offset.z * g
    else:
        z_arm_delta = 0.0

    w_leg = (1.0 - smoothstep(0.84, 0.94, z)) * smoothstep(0.05, 0.14, z) * smoothstep(0.04, 0.09, abs(x))
    if w_leg > 1e-4:
        leg_cx = (1.0 if x >= 0.0 else -1.0) * 0.148
        dx = x - leg_cx
        dy = y
        lg = cfg["leg_girth"] * w_leg
        nx += dx * lg
        ny += dy * lg

    # Smooth vertical height adjustment keeping soles pinned to Z=0
    h_blend = smoothstep(0.04, 0.18, z)
    nz = z * (1.0 + (cfg["height_scale"] - 1.0) * h_blend) + z_arm_delta
    if z < 0.01:
        nz = 0.0

    return Vector((nx, ny, max(0.0, nz)))


def add_body_shape_keys(obj):
    """Add synchronized Basis + Body_Lean + Body_Gladiator + Body_Heavy shape keys."""
    if obj.data.shape_keys is None:
        obj.shape_key_add(name="Basis", from_mix=False)
    basis = obj.data.shape_keys.key_blocks["Basis"]
    for profile_name in ("Body_Lean", "Body_Gladiator", "Body_Heavy"):
        sk = obj.shape_key_add(name=profile_name, from_mix=False)
        for i, v in enumerate(basis.data):
            sk.data[i].co = deform_point_for_body_type(v.co, profile_name)


def add_headwear_shape_keys(obj):
    """Add vertical-offset Basis + Body_Lean + Body_Gladiator + Body_Heavy shape keys to headwear."""
    if obj.data.shape_keys is None:
        obj.shape_key_add(name="Basis", from_mix=False)
    basis = obj.data.shape_keys.key_blocks["Basis"]
    head_z_offsets = {
        "Body_Lean": 0.052,
        "Body_Gladiator": 0.017,
        "Body_Heavy": -0.070,
    }
    for profile_name, dz in head_z_offsets.items():
        sk = obj.shape_key_add(name=profile_name, from_mix=False)
        for i, v in enumerate(basis.data):
            sk.data[i].co = Vector((v.co.x, v.co.y, v.co.z + dz))


def apply_body_type_profile(mesh, profile_name):
    """Deform mesh vertices in place according to a named body type profile."""
    for v in mesh.vertices:
        v.co = deform_point_for_body_type(v.co, profile_name)
    mesh.update()


def build_character_variants(col_variants, base_body, base_briefs, mats):
    """Create visible side-by-side character variants with distinct body types and skin tones."""
    variant_specs = [
        ("Char_01_Lean_Scout", "Body_Lean", mats["skin_fair"], -1.70),
        ("Char_02_Wide_Gladiator", "Body_Gladiator", mats["skin_olive"], -3.40),
        ("Char_03_Heavy_Brawler", "Body_Heavy", mats["skin_dark"], -5.15),
    ]
    for char_name, profile_name, skin_mat, offset_x in variant_specs:
        # Duplicate Base_Body mesh cleanly without shape keys or armature modifier
        body_mesh = base_body.data.copy()
        body_mesh.name = f"{char_name}_Mesh"
        body_obj = bpy.data.objects.new(char_name, body_mesh)
        if body_obj.data.shape_keys:
            body_obj.shape_key_clear()
        apply_body_type_profile(body_obj.data, profile_name)
        body_obj.data.materials.clear()
        body_obj.data.materials.append(skin_mat)
        body_obj.location = Vector((offset_x, 0.0, 0.0))
        link_exclusively(body_obj, col_variants)

        # Matching deformed leather briefs
        briefs_mesh = base_briefs.data.copy()
        briefs_mesh.name = f"{char_name}_Briefs_Mesh"
        briefs_obj = bpy.data.objects.new(f"{char_name}_Briefs", briefs_mesh)
        if briefs_obj.data.shape_keys:
            briefs_obj.shape_key_clear()
        apply_body_type_profile(briefs_obj.data, profile_name)
        briefs_obj.location = Vector((offset_x, 0.0, 0.0))
        link_exclusively(briefs_obj, col_variants)


def build_modular_rack_preview(col_rack, outfit_objs, rack_x=1.75):
    """Create linked-mesh showcase copies for one outfit (clothing/armor + headwear) at rack_x."""
    for src in outfit_objs:
        dup = bpy.data.objects.new(f"Preview_{src.name}", src.data)
        dup.matrix_world = src.matrix_world.copy()
        dup.location.x += rack_x

        if any(tag in src.name for tag in ("Helmet", "Hood", "Hat")):
            dup.location.z += 0.08

        link_exclusively(dup, col_rack)


def build_weapon_rack_preview(col_rack, weapon_objs, start_x=0.8, row_y=-1.65, spacing=1.05):
    """Create linked-mesh showcase copies for standalone weapons and shields in a separate rack row."""
    for idx, src in enumerate(weapon_objs):
        dup = bpy.data.objects.new(f"Preview_{src.name}", src.data)
        rx = start_x + idx * spacing
        if "Shield" in src.name:
            dup.location = Vector((rx, row_y, 0.72))
            dup.rotation_euler = Euler((0.0, 0.0, math.radians(-84.0)), "XYZ")
        elif "Quiver" in src.name:
            dup.location = Vector((rx, row_y, 0.68))
            dup.rotation_euler = Euler((math.radians(8.0), math.radians(24.0), 0.0), "XYZ")
        elif "Bow" in src.name or "Staff" in src.name:
            dup.location = Vector((rx, row_y, 0.85))
            dup.rotation_euler = Euler((0.0, 0.0, math.radians(15.0)), "XYZ")
        elif "Sword" in src.name or "Greatsword" in src.name:
            dup.location = Vector((rx, row_y, 1.05))
            dup.rotation_euler = Euler((math.radians(180.0), 0.0, math.radians(12.0)), "XYZ")
        else:
            dup.location = Vector((rx, row_y, 0.32))
            dup.rotation_euler = Euler((0.0, 0.0, math.radians(18.0)), "XYZ")
        link_exclusively(dup, col_rack)


def setup_studio(col_studio):
    """Configure 3-point lighting, framing camera, and dark studio world."""
    scene = bpy.context.scene

    def add_area_light(name, loc, energy, size, color=(1.0, 1.0, 1.0)):
        ldata = bpy.data.lights.new(name=name, type="AREA")
        ldata.energy = energy
        ldata.size = size
        ldata.color = color
        lobj = bpy.data.objects.new(name=name, object_data=ldata)
        lobj.location = Vector(loc)
        direction = Vector((1.0, 0.0, 1.0)) - lobj.location
        lobj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        link_exclusively(lobj, col_studio)

    add_area_light("Studio_KeyLight", (-3.5, -7.0, 4.5), energy=1400.0, size=6.0, color=(1.0, 0.96, 0.90))
    add_area_light("Studio_FillLight", (6.5, -6.0, 3.5), energy=750.0, size=6.5, color=(0.84, 0.91, 1.0))
    add_area_light("Studio_RimLight", (1.0, 5.5, 4.0), energy=950.0, size=6.5, color=(0.95, 0.98, 1.0))

    cam_data = bpy.data.cameras.new("Studio_Camera")
    cam_data.lens = 42.0
    cam_obj = bpy.data.objects.new("Studio_Camera", cam_data)
    cam_obj.location = Vector((1.0, -15.5, 1.38))
    direction = Vector((1.0, 0.0, 0.96)) - cam_obj.location
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    link_exclusively(cam_obj, col_studio)
    scene.camera = cam_obj

    world = bpy.data.worlds.new("Studio_World")
    if hasattr(world, "use_nodes") and not world.use_nodes:
        world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.07, 0.075, 0.09, 1.0)
    bg.inputs["Strength"].default_value = 0.85
    scene.world = world


def add_box_to_bm(bm, center, size, rot_deg=(0.0, 0.0, 0.0), mat_index=0, smooth=False):
    """Create a scaled/rotated box in bmesh and assign material index."""
    rot_m = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    mat = Matrix.Translation(center) @ rot_m @ diag_scale_matrix(*size)
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_index
            f.smooth = smooth


def add_cylinder_to_bm(bm, p0, p1, radius, segments=10, mat_index=0, smooth=True):
    """Create a capped cylinder/log between p0 and p1 in bmesh."""
    v0, v1 = Vector(p0), Vector(p1)
    vec = v1 - v0
    length = vec.length
    if length < 1e-5:
        return
    mid = (v0 + v1) * 0.5
    rot_m = Vector((0.0, 0.0, 1.0)).rotation_difference(vec.normalized()).to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=radius, depth=length
    )
    bmesh.ops.transform(bm, matrix=Matrix.Translation(mid) @ rot_m, verts=ret["verts"])
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_index
            f.smooth = smooth


def build_medieval_cabin(col_env, loc, mats):
    """Build rustic log cabin matching reference: front shed porch (tinglado), hitching rail,
    medieval barred/shuttered front window tucked under the tinglado, right-side doorway with
    properly hinged plank door, and back-left interior hearth + chimney."""
    mesh = bpy.data.meshes.new("Env_Medieval_Cabin_Mesh")
    obj = bpy.data.objects.new("Env_Medieval_Cabin", mesh)
    link_exclusively(obj, col_env)
    bm = bmesh.new()

    # Materials: 0=stone, 1=wood_log, 2=dark_wood, 3=wood_plank, 4=roof, 5=window_glow, 6=obsidian_iron
    # 1. Floor deck inside cabin + front porch floor (lighter plank entry on front-right)
    add_box_to_bm(bm, (0.0, 0.0, 0.10), (4.50, 3.60, 0.20), mat_index=3)
    add_box_to_bm(bm, (0.0, -2.50, 0.08), (4.40, 1.50, 0.16), mat_index=3)

    # 2. Hollow stacked horizontal log walls (Z = 0.25..2.75, notched overhanging corners)
    log_r = 0.135
    for k in range(10):
        z = 0.28 + k * 0.245
        # Left & right side walls (Y: -2.02..+2.02)
        add_cylinder_to_bm(bm, (-2.12, -2.02, z), (-2.12, 2.02, z), log_r, segments=10, mat_index=1)
        add_cylinder_to_bm(bm, (2.12, -2.02, z), (2.12, 2.02, z), log_r, segments=10, mat_index=1)
        # Back wall (Y = +1.72, X: -2.38..+2.38)
        add_cylinder_to_bm(bm, (-2.38, 1.72, z), (2.38, 1.72, z), log_r, segments=10, mat_index=1)

        # Front wall (Y = -1.72): window at X=-1.55..-0.55 (Z 1.38..2.22), doorway at X=+0.20..+1.22 (Z < 2.15)
        if z < 1.34 or z > 2.22:
            add_cylinder_to_bm(bm, (-2.38, -1.72, z), (0.18, -1.72, z), log_r, segments=10, mat_index=1)
        else:
            add_cylinder_to_bm(bm, (-2.38, -1.72, z), (-1.58, -1.72, z), log_r, segments=10, mat_index=1)
            add_cylinder_to_bm(bm, (-0.52, -1.72, z), (0.18, -1.72, z), log_r, segments=10, mat_index=1)

        if z > 2.15:
            add_cylinder_to_bm(bm, (0.18, -1.72, z), (2.38, -1.72, z), log_r, segments=10, mat_index=1)
        else:
            add_cylinder_to_bm(bm, (1.26, -1.72, z), (2.38, -1.72, z), log_r, segments=10, mat_index=1)

    # Perimeter dark timber top-plate beams at Z = 2.58m (caps all 4 walls for clean cutaway)
    for sx in (-2.12, 2.12):
        add_box_to_bm(bm, (sx, 0.0, 2.58), (0.24, 3.68, 0.12), mat_index=2)
    for sy in (-1.72, 1.72):
        add_box_to_bm(bm, (0.0, sy, 2.58), (4.48, 0.24, 0.12), mat_index=2)

    # 3. Medieval arched/barred/shuttered front-left window (X = -1.05, Z = 1.38..2.22)
    wx = -1.05
    add_box_to_bm(bm, (wx, -1.75, 1.34), (1.16, 0.34, 0.10), mat_index=2)       # deep timber sill
    add_box_to_bm(bm, (wx, -1.75, 2.24), (1.16, 0.34, 0.12), mat_index=2)       # heavy top timber lintel
    add_box_to_bm(bm, (wx, -1.76, 2.33), (0.58, 0.32, 0.10), mat_index=2)       # stepped medieval arch crest
    add_box_to_bm(bm, (-1.58, -1.74, 1.79), (0.12, 0.32, 0.88), mat_index=2)    # left timber jamb
    add_box_to_bm(bm, (-0.52, -1.74, 1.79), (0.12, 0.32, 0.88), mat_index=2)    # right timber jamb
    # Recessed warm interior pane
    add_box_to_bm(bm, (wx, -1.65, 1.79), (0.94, 0.06, 0.80), mat_index=5)
    # Forged dark iron bars (barrotes) across window opening
    for bx in (-1.35, -1.15, -0.95, -0.75):
        add_cylinder_to_bm(bm, (bx, -1.77, 1.38), (bx, -1.77, 2.20), 0.015, segments=8, mat_index=6)
    add_cylinder_to_bm(bm, (-1.52, -1.77, 1.79), (-0.58, -1.77, 1.79), 0.014, segments=8, mat_index=6)
    # Hinged wooden plank shutters (postigos) with iron strap hinges flanking the frame
    for side_s, sh_x in ((-1.0, -1.74), (1.0, -0.36)):
        ang_s = side_s * 18.0
        add_box_to_bm(bm, (sh_x, -1.88, 1.79), (0.34, 0.05, 0.82), rot_deg=(0.0, 0.0, ang_s), mat_index=3)
        for hz in (1.56, 2.02):
            add_box_to_bm(bm, (sh_x, -1.91, hz), (0.28, 0.025, 0.045), rot_deg=(0.0, 0.0, ang_s), mat_index=6)

    # 4. Front-right doorway (X = +0.20..+1.22) + hinged medieval plank door anchored to right jamb
    add_box_to_bm(bm, (0.18, -1.72, 1.18), (0.12, 0.32, 1.96), mat_index=2)     # left door jamb
    add_box_to_bm(bm, (1.24, -1.72, 1.18), (0.12, 0.32, 1.96), mat_index=2)     # right door jamb
    add_box_to_bm(bm, (0.71, -1.72, 2.16), (1.18, 0.32, 0.14), mat_index=2)     # heavy top lintel

    # Build medieval door leaf around local hinge origin (0,0,0), swing inward -68 deg, place at right jamb (1.18, -1.68)
    door_verts_start = len(bm.verts)
    for px in (-0.15, -0.35, -0.55, -0.75):
        add_box_to_bm(bm, (px, 0.0, 1.14), (0.19, 0.06, 1.88), mat_index=3)
    for bz in (0.52, 1.74):
        add_box_to_bm(bm, (-0.45, -0.04, bz), (0.88, 0.04, 0.11), mat_index=2)
        add_box_to_bm(bm, (-0.32, -0.05, bz), (0.60, 0.025, 0.05), mat_index=6)
    add_box_to_bm(bm, (-0.78, -0.055, 1.12), (0.06, 0.04, 0.12), mat_index=6)   # iron latch handle
    bm.verts.ensure_lookup_table()
    door_verts = bm.verts[door_verts_start:]
    door_xform = Matrix.Translation((1.18, -1.68, 0.0)) @ Euler((0.0, 0.0, math.radians(-68.0)), "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=door_xform, verts=door_verts)

    # 5. Front porch shed roof ("tinglado") seated cleanly onto wall & support beam
    tinglado_slope = math.degrees(math.atan2(0.76, 1.68))
    add_box_to_bm(bm, (0.0, -2.52, 2.17), (4.60, 1.88, 0.14), rot_deg=(tinglado_slope, 0.0, 0.0), mat_index=4)
    for px in (-1.8, -1.2, -0.6, 0.0, 0.6, 1.2, 1.8):
        add_box_to_bm(bm, (px, -2.52, 2.25), (0.04, 1.84, 0.04), rot_deg=(tinglado_slope, 0.0, 0.0), mat_index=2)
    add_cylinder_to_bm(bm, (-2.22, -3.14, 1.80), (2.22, -3.14, 1.80), 0.10, segments=10, mat_index=2)
    add_cylinder_to_bm(bm, (-2.05, -3.14, 0.0), (-2.05, -3.14, 1.84), 0.125, segments=10, mat_index=1)
    add_cylinder_to_bm(bm, (2.05, -3.14, 0.0), (2.05, -3.14, 1.84), 0.125, segments=10, mat_index=1)

    # 6. Horse hitching rail ("baranda para atar los caballos") in front-left of porch
    add_cylinder_to_bm(bm, (-1.92, -3.48, 0.0), (-1.92, -3.48, 1.04), 0.058, segments=10, mat_index=2)
    add_cylinder_to_bm(bm, (-0.28, -3.48, 0.0), (-0.28, -3.48, 1.04), 0.058, segments=10, mat_index=2)
    add_cylinder_to_bm(bm, (-1.98, -3.48, 0.96), (-0.22, -3.48, 0.96), 0.048, segments=10, mat_index=2)
    add_cylinder_to_bm(bm, (-1.92, -3.48, 0.20), (-0.28, -3.48, 0.20), 0.036, segments=10, mat_index=2)
    for idx in range(7):
        bx = -1.72 + idx * 0.24
        add_cylinder_to_bm(bm, (bx, -3.48, 0.20), (bx, -3.48, 0.96), 0.030, segments=8, mat_index=1)

    # 7. Small wooden water bucket beside front-left pillar (bottom-left of reference image)
    bk_x, bk_y = -2.55, -3.15
    bk_rings = [
        ellipse_ring((bk_x, bk_y, 0.0), 0.15, 0.15, 14),
        ellipse_ring((bk_x, bk_y, 0.36), 0.19, 0.19, 14),
    ]
    add_ring_loft_bmesh(bm, bk_rings, close_caps=True, mat_index=3, smooth=True)
    hoop_r = [ellipse_ring((bk_x, bk_y, 0.26), 0.185, 0.185, 14), ellipse_ring((bk_x, bk_y, 0.31), 0.190, 0.190, 14)]
    add_ring_loft_bmesh(bm, hoop_r, close_caps=False, mat_index=6, smooth=True)

    # 8. Exterior stone chimney + Interior back-left hearth ("hogar") at X = -1.15
    add_box_to_bm(bm, (-1.15, 2.20, 2.45), (1.25, 0.90, 4.90), mat_index=0)
    add_box_to_bm(bm, (-1.15, 2.20, 4.95), (1.42, 1.06, 0.18), mat_index=0)

    add_box_to_bm(bm, (-1.15, 1.25, 0.26), (1.36, 0.92, 0.12), mat_index=0)
    add_box_to_bm(bm, (-1.62, 1.32, 0.88), (0.34, 0.68, 1.15), mat_index=0)
    add_box_to_bm(bm, (-0.68, 1.32, 0.88), (0.34, 0.68, 1.15), mat_index=0)
    add_box_to_bm(bm, (-1.15, 1.56, 0.88), (1.20, 0.20, 1.15), mat_index=0)
    add_box_to_bm(bm, (-1.15, 1.32, 1.54), (1.36, 0.74, 0.22), mat_index=0)
    add_box_to_bm(bm, (-1.15, 1.44, 2.12), (0.96, 0.50, 0.98), mat_index=0)
    add_cylinder_to_bm(bm, (-1.36, 1.24, 0.37), (-0.94, 1.34, 0.41), 0.055, segments=8, mat_index=2)
    add_cylinder_to_bm(bm, (-1.34, 1.36, 0.37), (-0.96, 1.22, 0.44), 0.052, segments=8, mat_index=2)
    add_box_to_bm(bm, (-1.15, 1.28, 0.36), (0.44, 0.24, 0.09), mat_index=5)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj.location = Vector(loc)
    set_smooth_shading(mesh)
    set_mesh_materials(
        mesh,
        [
            mats["env_stone"],
            mats["env_wood_log"],
            mats["env_wood_dark"],
            mats["env_wood_plank"],
            mats["env_roof"],
            mats["env_window_glow"],
            mats["obsidian"],
        ],
    )

    # 9. Modular removable gable roof + gables (Env_Cabin_Roof) seated flush on top-plates at Z=2.60m
    roof_mesh = bpy.data.meshes.new("Env_Cabin_Roof_Mesh")
    roof_obj = bpy.data.objects.new("Env_Cabin_Roof", roof_mesh)
    link_exclusively(roof_obj, col_env)
    bm_r = bmesh.new()

    # Front & back triangular log gables attached to roof so hiding roof yields clean cutaway
    for k in range(5):
        gz = 2.70 + k * 0.24
        x_lim = 2.12 * (3.88 - gz) / 1.28
        half_w = max(0.32, x_lim - 0.04)
        add_cylinder_to_bm(bm_r, (-half_w, -1.72, gz), (half_w, -1.72, gz), log_r * 0.92, segments=10, mat_index=2)
        add_cylinder_to_bm(bm_r, (-half_w, 1.72, gz), (half_w, 1.72, gz), log_r * 0.92, segments=10, mat_index=2)

    roof_slope = math.degrees(math.atan2(1.28, 2.12))
    for side_s in (-1.0, 1.0):
        # Centerline passes through (0.0, 3.96) and (+/-2.12, 2.68); underside sits at Z=2.59m on top-plate
        add_box_to_bm(
            bm_r,
            (side_s * 1.26, 0.0, 3.20),
            (2.96, 4.25, 0.15),
            rot_deg=(0.0, side_s * roof_slope, 0.0),
            mat_index=0,
        )
        for by in (-1.6, -0.8, 0.0, 0.8, 1.6):
            add_box_to_bm(
                bm_r,
                (side_s * 1.26, by, 3.28),
                (2.92, 0.045, 0.04),
                rot_deg=(0.0, side_s * roof_slope, 0.0),
                mat_index=1,
            )
    add_box_to_bm(bm_r, (0.0, 0.0, 3.98), (0.20, 4.32, 0.20), mat_index=1)

    bmesh.ops.recalc_face_normals(bm_r, faces=bm_r.faces)
    bm_r.to_mesh(roof_mesh)
    bm_r.free()
    roof_obj.parent = obj
    set_smooth_shading(roof_mesh)
    set_mesh_materials(roof_mesh, [mats["env_roof"], mats["env_wood_dark"], mats["env_wood_log"]])
    return obj


def add_organic_foliage_lobe(bm, center, rx, ry, rz, seed, mat_index=1):
    """Create a bumpy organic icosphere foliage cluster in bmesh."""
    ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    for idx, v in enumerate(ret["verts"]):
        jitter = 1.0 + 0.14 * math.sin(seed * 7.1 + idx * 1.7) * math.cos(seed * 3.3 + idx * 0.9)
        v.co.x = center[0] + v.co.x * rx * jitter
        v.co.y = center[1] + v.co.y * ry * jitter
        v.co.z = center[2] + v.co.z * rz * jitter
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_index
            f.smooth = True


def build_oak_tree(name, col_env, loc, scale, mats):
    """Build gnarled medieval oak tree with local origin at ground base Z=0."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col_env)
    bm = bmesh.new()

    # Tapered trunk from Z=0 to Z=2.35
    trunk_rings = [
        ellipse_ring((0.0, 0.0, 0.0), 0.42, 0.40, segments=12),
        ellipse_ring((0.02, 0.0, 0.55), 0.28, 0.27, segments=12),
        ellipse_ring((-0.03, 0.02, 1.40), 0.22, 0.21, segments=12),
        ellipse_ring((0.02, -0.02, 2.35), 0.16, 0.16, segments=12),
    ]
    add_ring_loft_bmesh(bm, trunk_rings, close_caps=True, mat_index=0, smooth=True)

    # 3 upper branches
    for bx, by, bz in ((0.75, 0.35, 3.05), (-0.70, 0.40, 2.95), (0.05, -0.75, 3.15)):
        build_arm_segment_shell(bm, (0.0, 0.0, 2.05), (bx, by, bz), 0.13, 0.07, segments=8, mat_index=0)

    # 7 organic clustered canopy lobes
    for idx, (cx, cy, cz, rx, ry, rz, m_idx) in enumerate([
        (0.0, 0.0, 3.65, 1.25, 1.20, 0.95, 1),
        (0.95, 0.30, 3.30, 0.92, 0.88, 0.78, 2),
        (-0.90, 0.35, 3.20, 0.95, 0.90, 0.80, 1),
        (0.10, -0.90, 3.35, 0.88, 0.88, 0.75, 2),
        (0.50, -0.35, 4.15, 0.85, 0.82, 0.72, 2),
        (-0.50, -0.30, 4.05, 0.82, 0.80, 0.70, 1),
        (0.0, 0.55, 4.25, 0.78, 0.78, 0.68, 2),
    ]):
        add_organic_foliage_lobe(bm, (cx, cy, cz), rx, ry, rz, seed=idx + 1.0, mat_index=m_idx)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj.location = Vector(loc)
    obj.scale = Vector((scale, scale, scale))
    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["env_bark"], mats["env_foliage_oak"], mats["env_foliage_light"]])
    return obj


def build_pine_tree(name, col_env, loc, scale, mats):
    """Build layered medieval pine tree with local origin at ground base Z=0."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col_env)
    bm = bmesh.new()

    # Tapered trunk
    ret_t = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=10, radius1=0.22, radius2=0.05, depth=4.6)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, 0.0, 2.3)), verts=ret_t["verts"])
    for v in ret_t["verts"]:
        for f in v.link_faces:
            f.material_index = 0
            f.smooth = True

    # 5 stacked conical foliage tiers
    for idx, (cz, rad, height) in enumerate([
        (1.65, 1.35, 1.45),
        (2.45, 1.15, 1.35),
        (3.25, 0.95, 1.25),
        (4.00, 0.72, 1.10),
        (4.65, 0.48, 0.95),
    ]):
        ret_c = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=10, radius1=rad, radius2=0.04, depth=height)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, 0.0, cz)) @ Euler((0.0, 0.0, idx * 0.35), "XYZ").to_matrix().to_4x4(), verts=ret_c["verts"])
        for v in ret_c["verts"]:
            for f in v.link_faces:
                f.material_index = 1
                f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj.location = Vector(loc)
    obj.scale = Vector((scale, scale, scale))
    set_mesh_materials(mesh, [mats["env_bark"], mats["env_foliage_pine"]])
    return obj


def build_bush(name, col_env, loc, scale, mats):
    """Build clustered organic medieval bush with local origin at ground base Z=0."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    link_exclusively(obj, col_env)
    bm = bmesh.new()

    for idx, (cx, cy, cz, rx, ry, rz, m_idx) in enumerate([
        (0.0, 0.0, 0.36, 0.48, 0.46, 0.38, 0),
        (0.32, 0.14, 0.28, 0.34, 0.32, 0.28, 1),
        (-0.30, -0.12, 0.29, 0.35, 0.33, 0.29, 0),
        (0.10, -0.28, 0.26, 0.30, 0.30, 0.26, 1),
        (-0.12, 0.26, 0.31, 0.32, 0.30, 0.28, 1),
    ]):
        add_organic_foliage_lobe(bm, (cx, cy, cz), rx, ry, rz, seed=idx + 3.5, mat_index=m_idx)

    for v in bm.verts:
        if v.co.z < 0.0:
            v.co.z = 0.0

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj.location = Vector(loc)
    obj.scale = Vector((scale, scale, scale))
    set_smooth_shading(mesh)
    set_mesh_materials(mesh, [mats["env_foliage_oak"], mats["env_foliage_light"]])
    return obj


def build_environment_props_and_ground(col_env, mats):
    """Build grassy ground plane, stepping stone path, rocks, and wooden barrel."""
    # 1. Meadow ground at Z = -0.005 so character soles at Z=0 never z-fight
    g_mesh = bpy.data.meshes.new("Env_Ground_Meadow_Mesh")
    g_obj = bpy.data.objects.new("Env_Ground_Meadow", g_mesh)
    link_exclusively(g_obj, col_env)
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=12, y_segments=12, size=14.0)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((1.2, 1.5, -0.005)), verts=bm.verts)
    bm.to_mesh(g_mesh)
    bm.free()
    set_mesh_materials(g_mesh, [mats["env_grass"]])

    # 2. Stepping cobblestone path from cabin door forward
    p_mesh = bpy.data.meshes.new("Env_Stone_Path_Mesh")
    p_obj = bpy.data.objects.new("Env_Stone_Path", p_mesh)
    link_exclusively(p_obj, col_env)
    bm = bmesh.new()
    for sx, sy, w, d, rot in (
        (0.0, -0.3, 0.65, 0.45, 8.0),
        (-0.2, -0.9, 0.60, 0.42, -12.0),
        (0.15, -1.55, 0.62, 0.44, 5.0),
        (-0.10, -2.20, 0.58, 0.40, -6.0),
        (0.05, -2.85, 0.64, 0.44, 10.0),
    ):
        add_box_to_bm(bm, (sx, sy, 0.015), (w, d, 0.04), rot_deg=(0.0, 0.0, rot), mat_index=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(p_mesh)
    bm.free()
    p_obj.location = Vector((1.71, 2.95, 0.0))
    set_mesh_materials(p_mesh, [mats["env_stone"]])

    # 3. Rock cluster prop
    r_mesh = bpy.data.meshes.new("Env_Rock_Cluster_01_Mesh")
    r_obj = bpy.data.objects.new("Env_Rock_Cluster_01", r_mesh)
    link_exclusively(r_obj, col_env)
    bm = bmesh.new()
    for rx, ry, rz, rad in ((0.0, 0.0, 0.25, 0.42), (0.48, -0.18, 0.16, 0.28), (-0.36, 0.22, 0.18, 0.30)):
        add_organic_foliage_lobe(bm, (rx, ry, rz), rad * 1.2, rad, rad * 0.75, seed=rx + 2.0, mat_index=0)
    for v in bm.verts:
        if v.co.z < 0.0:
            v.co.z = 0.0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(r_mesh)
    bm.free()
    r_obj.location = Vector((-6.0, 3.8, 0.0))
    set_mesh_materials(r_mesh, [mats["env_stone"]])

    # 4. Medieval wooden barrel with iron hoops
    b_mesh = bpy.data.meshes.new("Env_Barrel_01_Mesh")
    b_obj = bpy.data.objects.new("Env_Barrel_01", b_mesh)
    link_exclusively(b_obj, col_env)
    bm = bmesh.new()
    barrel_rings = [
        ellipse_ring((0.0, 0.0, 0.0), 0.24, 0.24, 16),
        ellipse_ring((0.0, 0.0, 0.22), 0.29, 0.29, 16),
        ellipse_ring((0.0, 0.0, 0.48), 0.30, 0.30, 16),
        ellipse_ring((0.0, 0.0, 0.74), 0.28, 0.28, 16),
        ellipse_ring((0.0, 0.0, 0.88), 0.24, 0.24, 16),
    ]
    add_ring_loft_bmesh(bm, barrel_rings, close_caps=True, mat_index=0, smooth=True)
    for hz in (0.16, 0.70):
        hoop_rings = [ellipse_ring((0.0, 0.0, hz), 0.305, 0.305, 16), ellipse_ring((0.0, 0.0, hz + 0.055), 0.305, 0.305, 16)]
        add_ring_loft_bmesh(bm, hoop_rings, close_caps=False, mat_index=1, smooth=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(b_mesh)
    bm.free()
    b_obj.location = Vector((3.65, 4.2, 0.0))
    set_smooth_shading(b_mesh)
    set_mesh_materials(b_mesh, [mats["env_wood_dark"], mats["steel"]])


def build_medieval_environment(col_env, mats):
    """Populate 07_Medieval_Environment with modular cabin, trees, bushes, path, and props."""
    build_medieval_cabin(col_env, (1.0, 6.2, 0.0), mats)
    build_oak_tree("Env_Tree_Oak_01", col_env, (-4.8, 4.8, 0.0), 1.05, mats)
    build_oak_tree("Env_Tree_Oak_02", col_env, (6.8, 5.0, 0.0), 0.95, mats)
    build_pine_tree("Env_Tree_Pine_01", col_env, (-2.0, 6.4, 0.0), 1.10, mats)
    build_pine_tree("Env_Tree_Pine_02", col_env, (8.4, 3.8, 0.0), 1.00, mats)

    for idx, (bx, by, sc) in enumerate([
        (-5.8, 2.2, 1.0),
        (-2.2, 3.8, 0.85),
        (4.1, 4.2, 0.95),
        (5.6, 3.6, 1.10),
        (8.0, 1.8, 0.90),
    ], start=1):
        build_bush(f"Env_Bush_0{idx}", col_env, (bx, by, 0.0), sc, mats)

    build_environment_props_and_ground(col_env, mats)


def set_collection_viewport_visibility(col_name, visible):
    """Toggle ViewLayer collection visibility so equipment starts hidden at origin."""
    layer_root = bpy.context.view_layer.layer_collection
    for lc in layer_root.children:
        if lc.collection.name == col_name:
            lc.hide_viewport = not visible


def main():
    clear_scene()
    mats = create_materials()

    col_rig = get_or_create_collection("00_Rig")
    col_base = get_or_create_collection("01_Base_Character")
    col_armor = get_or_create_collection("02_Modular_Armor")
    col_bg_armor = get_or_create_collection("02b_Set_Blackguard")
    col_pal_armor = get_or_create_collection("02c_Set_Paladin")
    col_raid_armor = get_or_create_collection("02d_Set_Raider")
    col_hunt_armor = get_or_create_collection("02e_Set_Hunter")
    col_mage_armor = get_or_create_collection("02f_Set_Mage")
    col_weapons = get_or_create_collection("03_Modular_Weapons")
    col_rack = get_or_create_collection("04_Modular_Rack_Preview")
    col_studio = get_or_create_collection("05_Studio")
    col_variants = get_or_create_collection("06_Character_Variants")
    col_env = get_or_create_collection("07_Medieval_Environment")

    arm_obj = create_armature(col_rig)

    base_body = build_base_body(col_base, mats["skin_tan"])
    base_briefs = build_leather_briefs(col_base, base_body, mats)

    # Build side-by-side character body/skin variants before adding shape keys/weights on Base_Body
    build_character_variants(col_variants, base_body, base_briefs, mats)

    assign_anatomical_weights(base_body)
    assign_anatomical_weights(base_briefs)
    bind_deformable_to_armature(base_body, arm_obj)
    bind_deformable_to_armature(base_briefs, arm_obj)

    # Set 1: Knight (armor + helmet only)
    knight_armor = [
        build_armor_chainmail(col_armor, base_body, base_briefs, mats, "Armor_Chainmail", "chainmail", "gold"),
        build_armor_chestplate(col_armor, base_body, mats),
        build_armor_gauntlets(col_armor, base_body, mats),
        build_armor_greaves(col_armor, base_body, mats),
        build_armor_boots(col_armor, mats),
    ]
    knight_helm = build_helmet_knight(col_armor, mats)

    # Sets 2, 3, 4: Blackguard, Paladin, Raider (armor + helmet only)
    variant_sets = [
        ("BG", "blackguard", col_bg_armor, "obsidian", "crimson", "Helmet_Horned", 3.55),
        ("Pal", "paladin", col_pal_armor, "paladin_gold", "ivory", "Helmet_Winged", 5.35),
        ("Raid", "raider", col_raid_armor, "bronze", "bone", "Helmet_Viking", 7.15),
    ]

    all_deformable = [base_body, base_briefs] + knight_armor
    all_headwear = [knight_helm]
    all_attach_specs = [(knight_helm, "Head")]
    rack_groups = [(knight_armor + [knight_helm], 1.75)]

    for prefix, style, c_arm, ch_main, ch_tip, h_name, rack_x in variant_sets:
        arm_pieces = [
            build_armor_chainmail(c_arm, base_body, base_briefs, mats, f"{prefix}_Chainmail", ch_main, ch_tip),
            build_variant_chestplate(f"{prefix}_Chestplate", c_arm, base_body, mats, style),
            build_variant_gauntlets(f"{prefix}_Gauntlets", c_arm, base_body, mats, style),
            build_variant_greaves(f"{prefix}_Greaves", c_arm, base_body, mats, style),
            build_variant_boots(f"{prefix}_Boots", c_arm, mats, style),
        ]
        helm_obj = build_variant_helmet(f"{prefix}_{h_name}", c_arm, mats, style)
        all_deformable.extend(arm_pieces)
        all_headwear.append(helm_obj)
        all_attach_specs.append((helm_obj, "Head"))
        rack_groups.append((arm_pieces + [helm_obj], rack_x))

    # Set 5: Hunter / Archer outfit (clothing + hood only)
    hunter_pieces = [
        build_hunter_tunic(col_hunt_armor, base_body, mats),
        build_hunter_cloak(col_hunt_armor, base_body, mats),
        build_hunter_bracers(col_hunt_armor, base_body, mats),
        build_hunter_trousers(col_hunt_armor, base_body, mats),
        build_hunter_boots(col_hunt_armor, mats),
    ]
    hunter_hood = build_hunter_hood(col_hunt_armor, mats)
    all_deformable.extend(hunter_pieces)
    all_headwear.append(hunter_hood)
    all_attach_specs.append((hunter_hood, "Head"))
    rack_groups.append((hunter_pieces + [hunter_hood], 8.95))

    # Set 6: Mage outfit (robes + hat only)
    mage_pieces = [
        build_mage_robe(col_mage_armor, base_body, mats),
        build_mage_mantle(col_mage_armor, base_body, mats),
        build_mage_sleeves(col_mage_armor, base_body, mats),
        build_mage_trousers(col_mage_armor, base_body, mats),
        build_mage_boots(col_mage_armor, mats),
    ]
    mage_hat = build_mage_hat(col_mage_armor, mats)
    all_deformable.extend(mage_pieces)
    all_headwear.append(mage_hat)
    all_attach_specs.append((mage_hat, "Head"))
    rack_groups.append((mage_pieces + [mage_hat], 10.75))

    # Decoupled Weapons & Shields in 03_Modular_Weapons
    weapon_specs = [
        (build_weapon_sword(col_weapons, mats), "Hand.R"),
        (build_weapon_shield(col_weapons, mats), "Forearm.L"),
        (build_variant_weapon("BG_Weapon_Greatsword", col_weapons, mats, "blackguard"), "Hand.R"),
        (build_variant_shield("BG_Shield_Kite", col_weapons, mats, "blackguard"), "Forearm.L"),
        (build_variant_weapon("Pal_Weapon_Warhammer", col_weapons, mats, "paladin"), "Hand.R"),
        (build_variant_shield("Pal_Shield_Tower", col_weapons, mats, "paladin"), "Forearm.L"),
        (build_variant_weapon("Raid_Weapon_BattleAxe", col_weapons, mats, "raider"), "Hand.R"),
        (build_variant_shield("Raid_Shield_Round", col_weapons, mats, "raider"), "Forearm.L"),
        (build_weapon_bow(col_weapons, mats), "Hand.L"),
        (build_weapon_quiver(col_weapons, mats), "Chest"),
        (build_weapon_mage_staff(col_weapons, mats), "Hand.R"),
    ]
    all_attach_specs.extend(weapon_specs)

    # Transfer weights, bind to Character_Armature, and add synchronized Shape Keys to all sets
    for armor_obj in all_deformable[2:]:
        transfer_weights_from_body(armor_obj, base_body)
        bind_deformable_to_armature(armor_obj, arm_obj)

    for sk_obj in all_deformable:
        add_body_shape_keys(sk_obj)

    for hw_obj in all_headwear:
        add_headwear_shape_keys(hw_obj)

    for attach_obj, bone_name in all_attach_specs:
        parent_to_bone_socket(attach_obj, arm_obj, bone_name)

    verify_rig_and_weights(arm_obj, all_deformable, all_attach_specs)

    for outfit_objs, rack_x in rack_groups:
        build_modular_rack_preview(col_rack, outfit_objs, rack_x=rack_x)
    build_weapon_rack_preview(col_rack, [w[0] for w in weapon_specs])

    build_medieval_environment(col_env, mats)
    setup_studio(col_studio)

    for cname, vis in (
        ("00_Rig", True),
        ("01_Base_Character", True),
        ("02_Modular_Armor", False),
        ("02b_Set_Blackguard", False),
        ("02c_Set_Paladin", False),
        ("02d_Set_Raider", False),
        ("02e_Set_Hunter", False),
        ("02f_Set_Mage", False),
        ("03_Modular_Weapons", False),
        ("04_Modular_Rack_Preview", True),
        ("05_Studio", True),
        ("06_Character_Variants", True),
        ("07_Medieval_Environment", True),
    ):
        set_collection_viewport_visibility(cname, vis)

    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print(f"Successfully built 6 modular outfit sets + 11 decoupled weapons and saved {BLEND_PATH}")


if __name__ == "__main__":
    main()
