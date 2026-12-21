"""Non-destructive export of modular_knight.blend assets with PBR textures, UVs, cabin 1.45x scale, and fixed shield/sword grip."""

import math
import os
import sys
import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT_DIR = REPO_ROOT
ENV_OUT = os.path.join(GODOT_DIR, "assets", "models", "environment")
CHAR_OUT = os.path.join(GODOT_DIR, "assets", "models", "characters")
ARMOR_OUT = os.path.join(GODOT_DIR, "assets", "models", "armor_sets")
WEAPONS_OUT = os.path.join(GODOT_DIR, "assets", "models", "weapons")
ITEMS_OUT = os.path.join(GODOT_DIR, "assets", "models", "items")
TEX_DIR = os.path.join(GODOT_DIR, "assets", "textures")

CABIN_SCALE = 1.45


def ensure_dirs():
    for d in (ENV_OUT, CHAR_OUT, ARMOR_OUT, WEAPONS_OUT, ITEMS_OUT, TEX_DIR):
        os.makedirs(d, exist_ok=True)


def unhide_all():
    """Recursively unhide all layer collections and objects so exports and selections work."""
    def _unhide_lc(lc):
        lc.hide_viewport = False
        lc.exclude = False
        for child in lc.children:
            _unhide_lc(child)

    _unhide_lc(bpy.context.view_layer.layer_collection)
    for col in bpy.data.collections:
        col.hide_viewport = False
        col.hide_render = False
    for obj in bpy.data.objects:
        obj.hide_viewport = False
        obj.hide_render = False
        obj.hide_set(False)


def deselect_all():
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")


def select_only(objs):
    deselect_all()
    for o in objs:
        o.select_set(True)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]


def add_box_uvs(mesh, scale=1.0):
    """Generate triplanar box-projected UVs onto mesh using bmesh."""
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


def add_box_uvs_preserve_shape_keys(mesh, scale=2.2):
    """Write triplanar box UVs directly onto mesh.uv_layers without disturbing shape keys."""
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_data = mesh.uv_layers.active.data
    verts = mesh.vertices
    loops = mesh.loops
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for l_idx in poly.loop_indices:
            co = verts[loops[l_idx].vertex_index].co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            uv_data[l_idx].uv = (u, v)
    mesh.update()


def _load_tex(filename, colorspace):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def wire_material_textures(mat, tex_name, normal_strength=0.85, metallic=None, emission_strength=0.0):
    """Wire albedo, roughness, and normal PNG maps into a Principled BSDF material."""
    if not mat.use_nodes:
        mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    # Remove old image/normal nodes we might replace
    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "TEX_COORD"):
            nt.nodes.remove(n)

    img_albedo = _load_tex(f"{tex_name}_albedo.png", "sRGB")
    img_rough = _load_tex(f"{tex_name}_roughness.png", "Non-Color")
    img_norm = _load_tex(f"{tex_name}_normal.png", "Non-Color")

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = img_albedo
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if emission_strength > 0.0 and "Emission Color" in bsdf.inputs:
        nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Emission Color"])
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength

    tex_rgh = nt.nodes.new("ShaderNodeTexImage")
    tex_rgh.image = img_rough
    nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = img_norm
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = normal_strength
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    if metallic is not None and "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metallic


def apply_pbr_textures():
    """Upgrade all Blender materials with rich tileable PBR texture maps."""
    mat_specs = {
        "Mat_Env_Grass": ("grass", 0.90, 0.0, 0.0),
        "Mat_Env_Bark": ("bark", 1.00, 0.0, 0.0),
        "Mat_Env_Foliage_Oak": ("foliage_oak", 0.90, 0.0, 0.0),
        "Mat_Env_Foliage_Pine": ("foliage_pine", 0.90, 0.0, 0.0),
        "Mat_Env_Foliage_Light": ("foliage_light", 0.85, 0.0, 0.0),
        "Mat_Env_Wood_Log": ("wood_log", 0.90, 0.0, 0.0),
        "Mat_Env_Dark_Wood": ("wood_dark", 0.90, 0.0, 0.0),
        "Mat_Env_Wood_Plank": ("wood_plank", 0.90, 0.0, 0.0),
        "Mat_Env_Roof_Tile": ("roof_tile", 1.00, 0.0, 0.0),
        "Mat_Env_Stone": ("stone", 1.00, 0.0, 0.0),
        "Mat_Env_Window_Glow": ("window_glow", 0.65, 0.0, 1.2),
        "Mat_Steel_Armor": ("steel", 0.70, 0.90, 0.0),
        "Mat_Gold_Trim": ("gold", 0.65, 0.92, 0.0),
        "Mat_Chainmail": ("chainmail", 1.00, 0.88, 0.0),
        "Mat_Leather_Briefs": ("leather", 0.85, 0.0, 0.0),
        "Mat_Skin_Olive": ("skin_olive", 0.35, 0.0, 0.0),
        "Mat_Obsidian_Steel": ("obsidian", 0.75, 0.92, 0.0),
        "Mat_Crimson_Trim": ("crimson", 0.70, 0.82, 0.0),
        "Mat_Paladin_Gold": ("paladin_gold", 0.65, 0.94, 0.0),
        "Mat_Ivory_Enamel": ("ivory", 0.60, 0.08, 0.0),
        "Mat_Cobalt_Cloth": ("cobalt", 0.85, 0.0, 0.0),
        "Mat_Ancient_Bronze": ("bronze", 0.80, 0.88, 0.0),
        "Mat_Raider_Leather": ("raider_leather", 0.90, 0.0, 0.0),
        "Mat_Bone_Horn": ("bone", 0.75, 0.0, 0.0),
        "Mat_Hunter_Cloth": ("hunter_cloth", 0.85, 0.0, 0.0),
        "Mat_Hunter_Leather": ("hunter_leather", 0.90, 0.0, 0.0),
        "Mat_Hunter_Fur": ("hunter_fur", 0.95, 0.0, 0.0),
        "Mat_Bow_Wood": ("bow_wood", 0.80, 0.0, 0.0),
        "Mat_Bow_String": ("bow_string", 0.70, 0.0, 0.0),
        "Mat_Mage_Cloth": ("mage_cloth", 0.85, 0.0, 0.0),
        "Mat_Mage_Trim": ("mage_trim", 0.75, 0.78, 0.0),
        "Mat_Mage_Sash": ("mage_sash", 0.75, 0.0, 0.0),
        "Mat_Arcane_Crystal": ("arcane_crystal", 0.55, 0.15, 1.6),
    }
    for mname, (tname, nstr, met, em) in mat_specs.items():
        mat = bpy.data.materials.get(mname)
        if mat is not None:
            wire_material_textures(mat, tname, normal_strength=nstr, metallic=met, emission_strength=em)

    # Also deepen static variant skin tones and give them subtle pore normal/roughness
    extra_skins = {
        "Mat_Skin_Tan": (0.44, 0.27, 0.17, 1.0),
        "Mat_Skin_Fair": (0.64, 0.45, 0.35, 1.0),
        "Mat_Skin_Deep_Dark": (0.075, 0.040, 0.026, 1.0),
    }
    img_skin_n = _load_tex("skin_olive_normal.png", "Non-Color")
    img_skin_r = _load_tex("skin_olive_roughness.png", "Non-Color")
    for mname, col in extra_skins.items():
        mat = bpy.data.materials.get(mname)
        if mat is None:
            continue
        if not mat.use_nodes:
            mat.use_nodes = True
        nt = mat.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        if "Base Color" in bsdf.inputs:
            bsdf.inputs["Base Color"].default_value = col
        tex_r = nt.nodes.new("ShaderNodeTexImage")
        tex_r.image = img_skin_r
        nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])
        tex_n = nt.nodes.new("ShaderNodeTexImage")
        tex_n.image = img_skin_n
        nrm = nt.nodes.new("ShaderNodeNormalMap")
        nrm.inputs["Strength"].default_value = 0.35
        nt.links.new(tex_n.outputs["Color"], nrm.inputs["Color"])
        nt.links.new(nrm.outputs["Normal"], bsdf.inputs["Normal"])


def export_selected_glb(filepath, with_animations=False, with_skins=False, with_morph=False):
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
        export_skins=with_skins,
        export_morph=with_morph,
        export_animations=with_animations,
        export_animation_mode="ACTIONS",
        export_nla_strips=with_animations,
        export_anim_slide_to_zero=True,
        export_force_sampling=True,
        export_cameras=False,
        export_lights=False,
    )


def make_static_copy(
    orig,
    bake_world=False,
    reset_loc=False,
    recenter_meadow=False,
    uv_scale=1.0,
    scale_factor=1.0,
    preserve_shape_keys=False,
):
    """Create a temporary unparented static mesh copy suitable for standalone GLB export."""
    copy = bpy.data.objects.new(orig.name + "_TMP", orig.data.copy())
    bpy.context.scene.collection.objects.link(copy)

    if not preserve_shape_keys and copy.data.shape_keys is not None:
        copy.shape_key_clear()

    if bake_world:
        mw = orig.matrix_world.copy()
        if (mw - Matrix.Identity(4)).median_scale > 1e-5 or mw.translation.length > 1e-5:
            copy.data.transform(mw)
        copy.matrix_world = Matrix.Identity(4)
    else:
        copy.matrix_world = orig.matrix_world.copy()
        if reset_loc:
            copy.location = Vector((0.0, 0.0, 0.0))
            copy.rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
            copy.scale = Vector((1.0, 1.0, 1.0))

    if recenter_meadow:
        for v in copy.data.vertices:
            v.co.x -= 1.2
            v.co.y -= 1.5
            v.co.z = 0.0
        copy.data.update()

    if scale_factor != 1.0:
        copy.data.transform(Matrix.Diagonal((scale_factor, scale_factor, scale_factor, 1.0)))

    if preserve_shape_keys:
        add_box_uvs_preserve_shape_keys(copy.data, scale=uv_scale)
    else:
        add_box_uvs(copy.data, scale=uv_scale)
    return copy


def cleanup_temp_objects(objs):
    for o in objs:
        mesh = o.data if o.type == "MESH" else None
        bpy.data.objects.remove(o, do_unlink=True)
        if mesh is not None and mesh.users == 0:
            bpy.data.meshes.remove(mesh)


def remove_baked_cabin_door(mesh):
    """Delete the 9 pre-baked swung-door islands from the unscaled cabin mesh."""
    door_xform = Matrix.Translation((1.18, -1.68, 0.0)) @ Euler((0.0, 0.0, math.radians(-68.0)), "XYZ").to_matrix().to_4x4()
    inv_xform = door_xform.inverted()

    bm = bmesh.new()
    bm.from_mesh(mesh)
    visited = set()
    door_faces = []
    matched_islands = 0

    for f in bm.faces:
        if f.index in visited:
            continue
        stack = [f]
        comp = []
        visited.add(f.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for v in cur.verts:
                for nf in v.link_faces:
                    if nf.index not in visited:
                        visited.add(nf.index)
                        stack.append(nf)
        verts = {v for cf in comp for v in cf.verts}
        lpts = [inv_xform @ v.co for v in verts]
        xs = [p.x for p in lpts]
        ys = [p.y for p in lpts]
        zs = [p.z for p in lpts]
        if min(xs) > -0.95 and max(xs) < 0.02 and min(ys) > -0.10 and max(ys) < 0.06 and min(zs) > 0.15 and max(zs) < 2.12:
            matched_islands += 1
            door_faces.extend(comp)

    if matched_islands != 9:
        bm.free()
        raise RuntimeError(f"Expected 9 cabin door islands, found {matched_islands}")

    bmesh.ops.delete(bm, geom=door_faces, context="FACES")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def build_and_export_cabin_door(orig_cabin):
    """Build a hinged medieval plank door with origin at right-jamb hinge (0,0,0), closed along -X."""
    door_mesh = bpy.data.meshes.new("Env_Cabin_Door_Mesh")
    door_obj = bpy.data.objects.new("Env_Cabin_Door", door_mesh)
    bpy.context.scene.collection.objects.link(door_obj)
    for mat in orig_cabin.data.materials:
        door_mesh.materials.append(mat)

    bm = bmesh.new()

    def add_box(center, size, mat_index):
        mat = Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0))
        ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
        for v in ret["verts"]:
            for f in v.link_faces:
                f.material_index = mat_index
                f.smooth = False

    # 4 vertical wood planks (mat 3 = Mat_Env_Wood_Plank) spanning x = -0.94..0.0, z = 0.20..2.09
    for px in (-0.1175, -0.3525, -0.5875, -0.8225):
        add_box((px, 0.0, 1.145), (0.228, 0.065, 1.89), 3)

    # 2 horizontal dark-wood crossbars on front (-Y) and back (+Y) (mat 2 = Mat_Env_Dark_Wood)
    for bz in (0.52, 1.74):
        for by in (-0.045, 0.045):
            add_box((-0.465, by, bz), (0.89, 0.032, 0.11), 2)

    # 2 forged iron strap hinges on front (-Y) anchored at hinge x=0 (mat 6 = Mat_Obsidian_Steel)
    for hz in (0.52, 1.74):
        add_box((-0.32, -0.068, hz), (0.64, 0.020, 0.052), 6)

    # Forged iron latch handles on front (-Y) and back (+Y) near left edge x = -0.82, z = 1.12
    for hy in (-0.055, 0.055):
        add_box((-0.82, hy, 1.12), (0.065, 0.045, 0.13), 6)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(door_mesh)
    bm.free()

    door_mesh.transform(Matrix.Diagonal((CABIN_SCALE, CABIN_SCALE, CABIN_SCALE, 1.0)))
    add_box_uvs(door_mesh, scale=0.75)

    select_only([door_obj])
    export_selected_glb(os.path.join(ENV_OUT, "cabin_door.glb"))
    cleanup_temp_objects([door_obj])


def export_environment():
    """Export all modular environment assets centered cleanly at origin with UVs and cabin 1.45x scale."""
    orig_cabin = bpy.data.objects["Env_Medieval_Cabin"]
    orig_roof = bpy.data.objects["Env_Cabin_Roof"]

    cabin_copy = make_static_copy(orig_cabin, bake_world=False, reset_loc=True, uv_scale=0.75, scale_factor=1.0)
    remove_baked_cabin_door(cabin_copy.data)
    cabin_copy.data.transform(Matrix.Diagonal((CABIN_SCALE, CABIN_SCALE, CABIN_SCALE, 1.0)))
    add_box_uvs(cabin_copy.data, scale=0.75)
    cabin_copy.name = "Env_Medieval_Cabin"

    roof_copy = make_static_copy(orig_roof, bake_world=False, reset_loc=False, uv_scale=0.75, scale_factor=CABIN_SCALE)
    roof_copy.name = "Env_Cabin_Roof"
    roof_copy.parent = cabin_copy
    roof_copy.matrix_local = Matrix.Identity(4)

    select_only([cabin_copy, roof_copy])
    export_selected_glb(os.path.join(ENV_OUT, "medieval_cabin.glb"))
    cleanup_temp_objects([roof_copy, cabin_copy])

    build_and_export_cabin_door(orig_cabin)

    single_env = [
        ("Env_Tree_Oak_01", "tree_oak.glb", False, 1.0),
        ("Env_Tree_Pine_01", "tree_pine.glb", False, 1.0),
        ("Env_Bush_01", "bush.glb", False, 1.0),
        ("Env_Rock_Cluster_01", "rock_cluster.glb", False, 1.0),
        ("Env_Barrel_01", "barrel.glb", False, 1.0),
        ("Env_Stone_Path", "stone_path.glb", False, 1.0),
        ("Env_Ground_Meadow", "ground_meadow.glb", True, 0.45),
    ]
    for obj_name, fname, recenter, uv_sc in single_env:
        orig = bpy.data.objects[obj_name]
        copy = make_static_copy(orig, bake_world=False, reset_loc=True, recenter_meadow=recenter, uv_scale=uv_sc)
        copy.name = obj_name
        select_only([copy])
        export_selected_glb(os.path.join(ENV_OUT, fname))
        cleanup_temp_objects([copy])


def export_static_character_variants():
    """Export unrigged static body variants centered at world origin."""
    variant_pairs = [
        (["Base_Body", "Base_Leather_Briefs"], "body_base_athletic.glb"),
        (["Char_01_Lean_Scout", "Char_01_Lean_Scout_Briefs"], "body_lean_scout.glb"),
        (["Char_02_Wide_Gladiator", "Char_02_Wide_Gladiator_Briefs"], "body_wide_gladiator.glb"),
        (["Char_03_Heavy_Brawler", "Char_03_Heavy_Brawler_Briefs"], "body_heavy_brawler.glb"),
    ]
    for names, fname in variant_pairs:
        copies = []
        for name in names:
            orig = bpy.data.objects[name]
            copy = make_static_copy(orig, bake_world=False, reset_loc=True, uv_scale=2.2)
            copy.name = name
            copies.append(copy)
        select_only(copies)
        export_selected_glb(os.path.join(CHAR_OUT, fname))
        cleanup_temp_objects(copies)


def export_armor_sets():
    """Export all 6 modular outfit + headwear sets as standalone static equipment packs with body morph targets."""
    sets = [
        ("02_Modular_Armor", "armor_knight.glb"),
        ("02b_Set_Blackguard", "armor_blackguard.glb"),
        ("02c_Set_Paladin", "armor_paladin.glb"),
        ("02d_Set_Raider", "armor_raider.glb"),
        ("02e_Set_Hunter", "armor_hunter.glb"),
        ("02f_Set_Mage", "armor_mage.glb"),
    ]
    for arm_col, fname in sets:
        src_objs = list(bpy.data.collections[arm_col].objects)
        copies = []
        for orig in src_objs:
            copy = make_static_copy(orig, bake_world=True, uv_scale=2.2, preserve_shape_keys=True)
            copy.name = orig.name
            copies.append(copy)
        select_only(copies)
        export_selected_glb(os.path.join(ARMOR_OUT, fname), with_morph=True)
        cleanup_temp_objects(copies)


def export_standalone_weapons():
    """Export all 11 decoupled weapons and shields centered cleanly at origin to assets/models/weapons/."""
    weapon_specs = [
        ("Weapon_Sword", "weapon_sword.glb", (0.0, 0.0, 0.0), False),
        ("BG_Weapon_Greatsword", "weapon_greatsword.glb", (0.0, 0.0, 0.0), False),
        ("Pal_Weapon_Warhammer", "weapon_warhammer.glb", (0.0, 0.0, 0.0), False),
        ("Raid_Weapon_BattleAxe", "weapon_battle_axe.glb", (0.0, 0.0, 0.0), False),
        ("Weapon_Bow", "weapon_bow.glb", (0.0, 0.0, 0.0), False),
        ("Weapon_Quiver", "weapon_quiver.glb", (0.0, 0.0, 0.0), False),
        ("Weapon_Mage_Staff", "weapon_mage_staff.glb", (0.0, 0.0, 0.0), False),
        ("Weapon_Shield", "shield_knight.glb", (0.0, 0.0, -90.0), True),
        ("BG_Shield_Kite", "shield_kite.glb", (0.0, 0.0, -90.0), True),
        ("Pal_Shield_Tower", "shield_tower.glb", (0.0, 0.0, -90.0), True),
        ("Raid_Shield_Round", "shield_round.glb", (0.0, 0.0, -90.0), True),
    ]
    for obj_name, fname, rot_deg, add_handle in weapon_specs:
        orig = bpy.data.objects[obj_name]
        copy = make_static_copy(orig, bake_world=False, reset_loc=True, uv_scale=2.2)
        copy.name = obj_name
        if add_handle:
            add_shield_handle_geometry(copy)
        if any(abs(a) > 1e-3 for a in rot_deg):
            copy.data.transform(Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4())
        # Center bounding box vertically around origin so ground loot & previews sit evenly
        zs = [v.co.z for v in copy.data.vertices]
        mid_z = 0.5 * (min(zs) + max(zs))
        copy.data.transform(Matrix.Translation((0.0, 0.0, -mid_z)))
        add_box_uvs(copy.data, scale=2.2)
        select_only([copy])
        export_selected_glb(os.path.join(WEAPONS_OUT, fname))
        cleanup_temp_objects([copy])


def rot_xyz(rx_deg=0.0, ry_deg=0.0, rz_deg=0.0):
    return Euler(
        (math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)),
        "XYZ",
    ).to_matrix()


def bake_shape_key_on_rigged_mesh(obj, key_name):
    """Bake a named shape key into rest vertex positions without disturbing weights or armature."""
    sk = obj.data.shape_keys
    if sk is None or key_name not in sk.key_blocks:
        raise RuntimeError(f"Missing shape key '{key_name}' on {obj.name}")
    coords = [Vector(d.co) for d in sk.key_blocks[key_name].data]
    obj.shape_key_clear()
    for v, co in zip(obj.data.vertices, coords):
        v.co = co
    obj.data.update()


def add_shield_handle_geometry(shield_obj):
    """Add a 3D leather grip bar and strap brackets on the inner (-X) back face of Weapon_Shield."""
    leather_mat = bpy.data.materials["Mat_Leather_Briefs"]
    mesh = shield_obj.data
    leather_idx = len(mesh.materials)
    mesh.materials.append(leather_mat)

    bm = bmesh.new()
    bm.from_mesh(mesh)

    # Vertical leather grip bar behind the shield plate
    grip_mat = Matrix.Translation((-0.055, 0.0, 0.02)) @ Matrix.Diagonal((0.024, 0.024, 0.16, 1.0))
    ret_g = bmesh.ops.create_cube(bm, size=1.0, matrix=grip_mat)
    for v in ret_g["verts"]:
        for f in v.link_faces:
            f.material_index = leather_idx
            f.smooth = False

    # Two strap brackets connecting handle to inner shield face
    for bz in (0.08, -0.04):
        br_mat = Matrix.Translation((-0.035, 0.0, bz)) @ Matrix.Diagonal((0.045, 0.024, 0.020, 1.0))
        ret_b = bmesh.ops.create_cube(bm, size=1.0, matrix=br_mat)
        for v in ret_b["verts"]:
            for f in v.link_faces:
                f.material_index = leather_idx
                f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def convert_to_single_bone_skinned(obj, arm_obj, bone_name, target_world_matrix):
    """Transform mesh into world pose target_world_matrix and skin 100% to bone_name."""
    obj.parent = None
    obj.parent_type = "OBJECT"
    obj.parent_bone = ""
    obj.data.transform(target_world_matrix)
    obj.matrix_world = Matrix.Identity(4)

    obj.vertex_groups.clear()
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")

    for m in list(obj.modifiers):
        obj.modifiers.remove(m)
    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj
    mod.use_vertex_groups = True


def compute_shield_rest_matrix(arm_obj, hand_z=0.0, shield_clear=0.052):
    """Compute exact rest-pose transform so Hand.L grips the shield's inner leather handle cleanly in Idle."""
    hl = arm_obj.data.bones["Hand.L"]
    hand_l_mid = (hl.head_local + hl.tail_local) * 0.5
    hand_l_mid.z += hand_z

    # Match Idle Hand.L world delta: rot_xyz(-40.0, 18.0, 20.0)
    d_hl = rot_xyz(-40.0, 18.0, 20.0)
    out_idle = Vector((0.84, -0.52, 0.12)).normalized()
    up_ref = Vector((0.0, 0.0, 1.0))
    y_idle = up_ref.cross(out_idle).normalized()
    up_idle = out_idle.cross(y_idle).normalized()
    r_shield_idle = Matrix((out_idle, y_idle, up_idle)).transposed()
    r_shield_rest = d_hl.transposed() @ r_shield_idle

    grip_local = Vector((-0.055, 0.0, 0.02))
    shield_world_pos = hand_l_mid + r_shield_rest @ (Vector((shield_clear, 0.0, 0.0)) - grip_local)
    return Matrix.Translation(shield_world_pos) @ r_shield_rest.to_4x4()


def compute_sword_rest_matrix(arm_obj, hand_z=0.0):
    """Compute exact rest-pose transform so Hand.R grips the weapon hilt pointing forward-and-up in Idle."""
    hr = arm_obj.data.bones["Hand.R"]
    hand_r_mid = (hr.head_local + hr.tail_local) * 0.5
    hand_r_mid.z += hand_z

    # Match Idle Hand.R world delta: rot_xyz(-32.0, -20.0, -8.0)
    d_hr = rot_xyz(-32.0, -20.0, -8.0)
    blade_idle = Vector((-0.14, -0.82, 0.55)).normalized()
    side_ref = Vector((1.0, 0.0, 0.0))
    flat_idle = blade_idle.cross(side_ref).normalized()
    guard_idle = flat_idle.cross(blade_idle).normalized()
    r_sword_idle = Matrix((guard_idle, flat_idle, blade_idle)).transposed()
    r_sword_rest = d_hr.transposed() @ r_sword_idle

    grip_local = Vector((0.0, 0.0, -0.025))
    sword_world_pos = hand_r_mid - (r_sword_rest @ grip_local)
    return Matrix.Translation(sword_world_pos) @ r_sword_rest.to_4x4()


def compute_bow_rest_matrix(arm_obj, hand_z=0.0):
    """Compute exact rest-pose transform so Hand.L grips the bow cleanly in Idle and BowAttack."""
    hl = arm_obj.data.bones["Hand.L"]
    hand_l_mid = (hl.head_local + hl.tail_local) * 0.5
    hand_l_mid.z += hand_z

    d_hl = rot_xyz(-40.0, 18.0, 20.0)
    stave_idle = Vector((0.08, -0.20, 0.97)).normalized()
    belly_idle = Vector((-0.20, -0.96, -0.18)).normalized()
    side_idle = belly_idle.cross(stave_idle).normalized()
    belly_idle = stave_idle.cross(side_idle).normalized()
    r_bow_idle = Matrix((side_idle, -belly_idle, stave_idle)).transposed()
    r_bow_rest = d_hl.transposed() @ r_bow_idle

    grip_local = Vector((0.0, -0.015, -0.035))
    bow_world_pos = hand_l_mid - (r_bow_rest @ grip_local)
    return Matrix.Translation(bow_world_pos) @ r_bow_rest.to_4x4()


def compute_quiver_rest_matrix(arm_obj, quiver_y=0.0, height_scale=1.0):
    """Compute rest-pose transform for Weapon_Quiver behind Chest clearing back armor/cloaks."""
    loc = Vector((-0.02, 0.195 + quiver_y, 1.29 * height_scale))
    rot = Euler((math.radians(8.0), math.radians(28.0), 0.0), "XYZ").to_matrix().to_4x4()
    return Matrix.Translation(loc) @ rot


def compute_staff_rest_matrix(arm_obj, hand_z=0.0):
    """Compute exact rest-pose transform so Hand.R holds the mage staff upright-forward in Idle."""
    hr = arm_obj.data.bones["Hand.R"]
    hand_r_mid = (hr.head_local + hr.tail_local) * 0.5
    hand_r_mid.z += hand_z

    d_hr = rot_xyz(-32.0, -20.0, -8.0)
    staff_idle = Vector((-0.08, -0.45, 0.89)).normalized()
    side_ref = Vector((1.0, 0.0, 0.0))
    fwd_idle = staff_idle.cross(side_ref).normalized()
    right_idle = fwd_idle.cross(staff_idle).normalized()
    r_staff_idle = Matrix((right_idle, fwd_idle, staff_idle)).transposed()
    r_staff_rest = d_hr.transposed() @ r_staff_idle

    grip_local = Vector((0.0, 0.0, 0.02))
    staff_world_pos = hand_r_mid - (r_staff_rest @ grip_local)
    return Matrix.Translation(staff_world_pos) @ r_staff_rest.to_4x4()


def build_pose_tools(arm_obj):
    """Prepare bone order and rest local matrices for world-delta pose evaluation."""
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


def apply_and_key_pose(arm_obj, ordered, r_rest, parents, frame, world_deltas, pelvis_dz=0.0):
    """Set pose bone quaternions from world-space delta rotations and keyframe at frame."""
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

        if bname == "Pelvis":
            pbone.location = Vector((0.0, pelvis_dz, 0.0))
            pbone.keyframe_insert(data_path="location", frame=frame)


def create_animation_actions(arm_obj):
    """Create Idle, Walk, Run, and Jump actions and push each to an NLA track."""
    bpy.context.scene.render.fps = 30
    ordered, r_rest, parents = build_pose_tools(arm_obj)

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

    # 1. Idle (frames 1..61, 2.0s breathing & combat guard stance)
    act_idle = start_action("Idle")
    for f, breath in ((1, 0.0), (16, 0.7), (31, 1.0), (46, 0.3), (61, 0.0)):
        deltas = {
            "Pelvis": rot_xyz(0.0, 0.0, -4.0),
            "Spine_01": rot_xyz(1.5 + 1.5 * breath, 0.0, -2.0),
            "Spine_02": rot_xyz(2.5 + 2.0 * breath, 0.0, 0.0),
            "Chest": rot_xyz(2.5 + 2.5 * breath, 0.0, 4.0),
            "Neck": rot_xyz(-1.5 * breath, 0.0, 2.0),
            "Head": rot_xyz(-1.5 * breath, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-18.0, 28.0 + 1.2 * breath, 8.0),
            "Forearm.L": rot_xyz(-42.0, 22.0, 20.0),
            "Hand.L": rot_xyz(-40.0, 18.0, 20.0),
            "UpperArm.R": rot_xyz(-14.0, -28.0 - 1.2 * breath, -6.0),
            "Forearm.R": rot_xyz(-36.0, -24.0, -10.0),
            "Hand.R": rot_xyz(-32.0, -20.0, -8.0),
            "Thigh.L": rot_xyz(-4.0, 2.0, 4.0),
            "Shin.L": rot_xyz(8.0, 0.0, 4.0),
            "Foot.L": rot_xyz(0.0, 0.0, 4.0),
            "Thigh.R": rot_xyz(4.0, -2.0, -4.0),
            "Shin.R": rot_xyz(6.0, 0.0, -4.0),
            "Foot.R": rot_xyz(0.0, 0.0, -4.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=-0.015 + 0.010 * breath)
    push_nla(act_idle)

    # 2. Walk (frames 1..37, 1.2s cycle)
    act_walk = start_action("Walk")
    walk_frames = [
        (1, -24.0, 6.0, 22.0, 16.0, -6.0, 7.0, -0.025, 16.0, -20.0),
        (10, -4.0, 10.0, 2.0, 38.0, 0.0, 0.0, 0.015, 0.0, 0.0),
        (19, 22.0, 16.0, -24.0, 6.0, 6.0, -7.0, -0.025, -16.0, 20.0),
        (28, 2.0, 38.0, -4.0, 10.0, 0.0, 0.0, 0.015, 0.0, 0.0),
        (37, -24.0, 6.0, 22.0, 16.0, -6.0, 7.0, -0.025, 16.0, -20.0),
    ]
    for f, lt, lk, rt, rk, pyaw, cyaw, dz, las, ras in walk_frames:
        deltas = {
            "Pelvis": rot_xyz(4.0, 0.0, pyaw),
            "Spine_01": rot_xyz(5.0, 0.0, pyaw * 0.4),
            "Spine_02": rot_xyz(5.0, 0.0, 0.0),
            "Chest": rot_xyz(5.0, 0.0, cyaw),
            "Neck": rot_xyz(2.0, 0.0, cyaw * 0.3),
            "Head": rot_xyz(0.0, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-14.0 + las * 0.7, 30.0, 4.0),
            "Forearm.L": rot_xyz(-36.0 + las * 0.8, 24.0, 14.0),
            "Hand.L": rot_xyz(-36.0 + las * 0.7, 20.0, 14.0),
            "UpperArm.R": rot_xyz(-14.0 + ras, -30.0, -4.0),
            "Forearm.R": rot_xyz(-34.0 + ras * 1.1, -26.0, -6.0),
            "Hand.R": rot_xyz(-32.0 + ras, -22.0, -6.0),
            "Thigh.L": rot_xyz(lt, 0.0, 0.0),
            "Shin.L": rot_xyz(lt + lk, 0.0, 0.0),
            "Foot.L": rot_xyz(max(-12.0, min(18.0, (lt + lk) * 0.35)), 0.0, 0.0),
            "Thigh.R": rot_xyz(rt, 0.0, 0.0),
            "Shin.R": rot_xyz(rt + rk, 0.0, 0.0),
            "Foot.R": rot_xyz(max(-12.0, min(18.0, (rt + rk) * 0.35)), 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_walk)

    # 3. Run (frames 1..25, 0.8s athletic sprint cycle)
    act_run = start_action("Run")
    run_frames = [
        (1, -42.0, 16.0, 36.0, 42.0, -10.0, 12.0, -0.055, 22.0, -34.0),
        (7, -8.0, 24.0, 6.0, 68.0, 0.0, 0.0, 0.035, 0.0, 0.0),
        (13, 36.0, 42.0, -42.0, 16.0, 10.0, -12.0, -0.055, -22.0, 34.0),
        (19, 6.0, 68.0, -8.0, 24.0, 0.0, 0.0, 0.035, 0.0, 0.0),
        (25, -42.0, 16.0, 36.0, 42.0, -10.0, 12.0, -0.055, 22.0, -34.0),
    ]
    for f, lt, lk, rt, rk, pyaw, cyaw, dz, las, ras in run_frames:
        deltas = {
            "Pelvis": rot_xyz(11.0, 0.0, pyaw),
            "Spine_01": rot_xyz(12.0, 0.0, pyaw * 0.4),
            "Spine_02": rot_xyz(12.0, 0.0, 0.0),
            "Chest": rot_xyz(12.0, 0.0, cyaw),
            "Neck": rot_xyz(5.0, 0.0, cyaw * 0.25),
            "Head": rot_xyz(2.0, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-22.0 + las, 32.0, 6.0),
            "Forearm.L": rot_xyz(-54.0 + las * 0.9, 24.0, 16.0),
            "Hand.L": rot_xyz(-50.0 + las * 0.8, 20.0, 16.0),
            "UpperArm.R": rot_xyz(-22.0 + ras, -32.0, -6.0),
            "Forearm.R": rot_xyz(-60.0 + ras * 1.15, -24.0, -12.0),
            "Hand.R": rot_xyz(-58.0 + ras, -20.0, -12.0),
            "Thigh.L": rot_xyz(lt, 0.0, 0.0),
            "Shin.L": rot_xyz(lt + lk, 0.0, 0.0),
            "Foot.L": rot_xyz(max(-15.0, min(25.0, (lt + lk) * 0.35)), 0.0, 0.0),
            "Thigh.R": rot_xyz(rt, 0.0, 0.0),
            "Shin.R": rot_xyz(rt + rk, 0.0, 0.0),
            "Foot.R": rot_xyz(max(-15.0, min(25.0, (rt + rk) * 0.35)), 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_run)

    # 4. Jump (frames 1..17, athletic airborne tucked leap)
    act_jump = start_action("Jump")
    for f, tuck in ((1, 0.0), (6, 0.85), (12, 1.0), (17, 0.7)):
        deltas = {
            "Pelvis": rot_xyz(6.0, 0.0, 0.0),
            "Spine_01": rot_xyz(8.0, 0.0, 0.0),
            "Spine_02": rot_xyz(8.0, 0.0, 0.0),
            "Chest": rot_xyz(8.0, 0.0, 0.0),
            "Neck": rot_xyz(2.0, 0.0, 0.0),
            "Head": rot_xyz(-4.0, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-30.0 - 10.0 * tuck, 22.0, 12.0),
            "Forearm.L": rot_xyz(-54.0 - 10.0 * tuck, 18.0, 20.0),
            "Hand.L": rot_xyz(-50.0 - 10.0 * tuck, 18.0, 20.0),
            "UpperArm.R": rot_xyz(-28.0 - 10.0 * tuck, -18.0, -10.0),
            "Forearm.R": rot_xyz(-54.0 - 8.0 * tuck, -18.0, -14.0),
            "Hand.R": rot_xyz(-50.0 - 8.0 * tuck, -16.0, -14.0),
            "Thigh.L": rot_xyz(-26.0 - 20.0 * tuck, 2.0, 0.0),
            "Shin.L": rot_xyz(32.0 + 28.0 * tuck, 0.0, 0.0),
            "Foot.L": rot_xyz(12.0, 0.0, 0.0),
            "Thigh.R": rot_xyz(-10.0 - 16.0 * tuck, -2.0, 0.0),
            "Shin.R": rot_xyz(24.0 + 24.0 * tuck, 0.0, 0.0),
            "Foot.R": rot_xyz(14.0, 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=0.04 * tuck)
    push_nla(act_jump)

    # 5. Attack (frames 1..21, 0.67s diagonal sword slash with shield guard)
    act_attack = start_action("Attack")
    attack_frames = [
        # (frame, pelvis_z, chest_z, lean_x, ua_r, fa_r, h_r, ua_l, fa_l, h_l, dz)
        (1, -4.0, 4.0, 2.5, (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), -0.015),
        (6, -16.0, -22.0, -2.0, (-48.0, -44.0, -26.0), (-82.0, -20.0, -35.0), (-74.0, -16.0, -30.0), (-26.0, 22.0, -8.0), (-58.0, 14.0, 6.0), (-54.0, 12.0, 6.0), -0.025),
        (11, 16.0, 28.0, 12.0, (-72.0, 26.0, 34.0), (-34.0, 22.0, 32.0), (-22.0, 18.0, 28.0), (-14.0, 34.0, 20.0), (-48.0, 28.0, 28.0), (-46.0, 24.0, 28.0), -0.045),
        (15, 12.0, 22.0, 9.0, (-56.0, 18.0, 24.0), (-30.0, 14.0, 20.0), (-22.0, 12.0, 18.0), (-16.0, 32.0, 16.0), (-46.0, 26.0, 24.0), (-44.0, 22.0, 24.0), -0.030),
        (21, -4.0, 4.0, 2.5, (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), -0.015),
    ]
    for f, pz, cz, lx, uar, far, hr, ual, fal, hl, dz in attack_frames:
        deltas = {
            "Pelvis": rot_xyz(lx * 0.4, 0.0, pz),
            "Spine_01": rot_xyz(lx * 0.6, 0.0, pz * 0.4),
            "Spine_02": rot_xyz(lx * 0.8, 0.0, 0.0),
            "Chest": rot_xyz(lx, 0.0, cz),
            "Neck": rot_xyz(-lx * 0.2, 0.0, cz * 0.25),
            "Head": rot_xyz(-lx * 0.3, 0.0, -pz * 0.2),
            "UpperArm.R": rot_xyz(*uar),
            "Forearm.R": rot_xyz(*far),
            "Hand.R": rot_xyz(*hr),
            "UpperArm.L": rot_xyz(*ual),
            "Forearm.L": rot_xyz(*fal),
            "Hand.L": rot_xyz(*hl),
            "Thigh.L": rot_xyz(-8.0, 2.0, 4.0),
            "Shin.L": rot_xyz(14.0, 0.0, 4.0),
            "Foot.L": rot_xyz(0.0, 0.0, 4.0),
            "Thigh.R": rot_xyz(8.0, -2.0, -4.0),
            "Shin.R": rot_xyz(12.0, 0.0, -4.0),
            "Foot.R": rot_xyz(0.0, 0.0, -4.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_attack)

    # 6. Death (frames 1..23, 0.73s stagger and armored collapse onto ground)
    act_death = start_action("Death")
    death_frames = [
        # (frame, pelvis_x, pelvis_z, spine_x, chest_x, head_x, ua_l, fa_l, ua_r, fa_r, thigh_l, shin_l, thigh_r, shin_r, dz)
        (1, 0.0, -4.0, 2.0, 2.5, -1.5, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), -4.0, 8.0, 4.0, 6.0, -0.015),
        (5, -10.0, 12.0, -8.0, -12.0, -14.0, (-28.0, 15.0, 20.0), (-55.0, 10.0, 15.0), (-26.0, -15.0, -20.0), (-50.0, -10.0, -15.0), -14.0, 22.0, 6.0, 16.0, -0.08),
        (13, 38.0, 10.0, 45.0, 52.0, 28.0, (-55.0, 42.0, 26.0), (-75.0, 30.0, 24.0), (-52.0, -42.0, -24.0), (-70.0, -30.0, -20.0), 12.0, 42.0, 22.0, 38.0, -0.44),
        (23, 82.0, 8.0, 85.0, 88.0, 74.0, (-84.0, 56.0, 32.0), (-92.0, 44.0, 28.0), (-80.0, -56.0, -30.0), (-88.0, -44.0, -26.0), 74.0, 88.0, 80.0, 92.0, -0.80),
    ]
    for f, px, pz, sx, cx, hx, ual, fal, uar, far, tl, sl, tr, sr, dz in death_frames:
        deltas = {
            "Pelvis": rot_xyz(px, 0.0, pz),
            "Spine_01": rot_xyz(sx, 0.0, pz * 0.5),
            "Spine_02": rot_xyz(sx * 1.02, 0.0, 0.0),
            "Chest": rot_xyz(cx, 0.0, pz * 0.3),
            "Neck": rot_xyz(hx, 0.0, 0.0),
            "Head": rot_xyz(hx, 0.0, 0.0),
            "UpperArm.L": rot_xyz(*ual),
            "Forearm.L": rot_xyz(*fal),
            "Hand.L": rot_xyz(*fal),
            "UpperArm.R": rot_xyz(*uar),
            "Forearm.R": rot_xyz(*far),
            "Hand.R": rot_xyz(*far),
            "Thigh.L": rot_xyz(tl, 0.0, 0.0),
            "Shin.L": rot_xyz(sl, 0.0, 0.0),
            "Foot.L": rot_xyz(sl * 0.6, 0.0, 0.0),
            "Thigh.R": rot_xyz(tr, 0.0, 0.0),
            "Shin.R": rot_xyz(sr, 0.0, 0.0),
            "Foot.R": rot_xyz(sr * 0.6, 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_death)

    # 7. Meditate (frames 1..49, 1.6s serene warrior kneeling meditation loop with calm breathing)
    act_meditate = start_action("Meditate")
    for idx in range(13):
        f = 1 + idx * 4
        phase = 2.0 * math.pi * (idx / 12.0)
        breath = math.sin(phase)
        deltas = {
            "Pelvis": rot_xyz(4.0, 0.0, 0.0),
            "Spine_01": rot_xyz(-2.0 + 1.2 * breath, 0.0, 0.0),
            "Spine_02": rot_xyz(-2.0 + 1.5 * breath, 0.0, 0.0),
            "Chest": rot_xyz(-3.0 + 2.0 * breath, 0.0, 0.0),
            "Neck": rot_xyz(4.0 - 0.8 * breath, 0.0, 0.0),
            "Head": rot_xyz(12.0 - 1.2 * breath, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-16.0 - 1.5 * breath, 12.0, 22.0),
            "Forearm.L": rot_xyz(-54.0, 18.0, 18.0),
            "Hand.L": rot_xyz(-10.0, 10.0, 8.0),
            "UpperArm.R": rot_xyz(-16.0 - 1.5 * breath, -12.0, -22.0),
            "Forearm.R": rot_xyz(-54.0, -18.0, -18.0),
            "Hand.R": rot_xyz(-10.0, -10.0, -8.0),
            # Kneeling stance: left knee forward (-78/+96), right knee grounded (-18/+102)
            "Thigh.L": rot_xyz(-78.0, 8.0, -8.0),
            "Shin.L": rot_xyz(96.0, 0.0, -2.0),
            "Foot.L": rot_xyz(-18.0, 0.0, 0.0),
            "Thigh.R": rot_xyz(-18.0, -10.0, 10.0),
            "Shin.R": rot_xyz(108.0, 0.0, 2.0),
            "Foot.R": rot_xyz(12.0, 0.0, 0.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=-0.34 + 0.008 * breath)
    push_nla(act_meditate)

    # 8. Block (frames 1..37, 1.2s crouched raised-shield guard loop with immediate pose on frame 1)
    act_block = start_action("Block")
    for idx in range(7):
        f = 1 + idx * 6
        phase = 2.0 * math.pi * (idx / 6.0)
        breath = math.sin(phase)
        deltas = {
            "Pelvis": rot_xyz(12.0, 0.0, -10.0),
            "Spine_01": rot_xyz(16.0 + 0.8 * breath, 0.0, -12.0),
            "Spine_02": rot_xyz(18.0 + 1.0 * breath, 0.0, -14.0),
            "Chest": rot_xyz(20.0 + 1.2 * breath, 0.0, -16.0),
            "Neck": rot_xyz(2.0 - 0.5 * breath, 0.0, -6.0),
            "Head": rot_xyz(-6.0 - 0.5 * breath, 0.0, 0.0),
            "UpperArm.L": rot_xyz(-23.5 - 1.2 * breath, -66.3, -40.2),
            "Forearm.L": rot_xyz(-100.9 - 1.5 * breath, 33.9, -106.6),
            "Hand.L": rot_xyz(-59.2 - 0.8 * breath, 18.7, -45.0),
            "UpperArm.R": rot_xyz(14.0, -24.0, -18.0),
            "Forearm.R": rot_xyz(-26.0, -20.0, -22.0),
            "Hand.R": rot_xyz(-24.0, -18.0, -18.0),
            "Thigh.L": rot_xyz(-48.0, 4.0, -6.0),
            "Shin.L": rot_xyz(28.0, 0.0, -6.0),
            "Foot.L": rot_xyz(0.0, 0.0, -6.0),
            "Thigh.R": rot_xyz(-26.0, -4.0, 10.0),
            "Shin.R": rot_xyz(48.0, 0.0, 10.0),
            "Foot.R": rot_xyz(0.0, 0.0, 10.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=-0.21 + 0.006 * breath)
    push_nla(act_block)

    def _apply_bow_frame(f, pz, cz, hz, ual, fal, hl, uar, far, hr, dz):
        deltas = {
            "Pelvis": rot_xyz(4.0, 0.0, pz),
            "Spine_01": rot_xyz(4.0, 0.0, pz + (cz - pz) * 0.35),
            "Spine_02": rot_xyz(4.0, 0.0, pz + (cz - pz) * 0.70),
            "Chest": rot_xyz(4.0, 0.0, cz),
            "Neck": rot_xyz(0.0, 0.0, hz),
            "Head": rot_xyz(0.0, 0.0, hz),
            "UpperArm.L": rot_xyz(*ual),
            "Forearm.L": rot_xyz(*fal),
            "Hand.L": rot_xyz(*hl),
            "UpperArm.R": rot_xyz(*uar),
            "Forearm.R": rot_xyz(*far),
            "Hand.R": rot_xyz(*hr),
            "Thigh.L": rot_xyz(-10.0, 4.0, pz * 0.5),
            "Shin.L": rot_xyz(14.0, 0.0, pz * 0.5),
            "Foot.L": rot_xyz(0.0, 0.0, pz * 0.5),
            "Thigh.R": rot_xyz(10.0, -4.0, pz * 0.5),
            "Shin.R": rot_xyz(10.0, 0.0, pz * 0.5),
            "Foot.R": rot_xyz(0.0, 0.0, pz * 0.5),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)

    # 9. BowAttack (frames 1..23, 0.73s sideways archer stance, bow raised, full string draw, crisp release)
    act_bow = start_action("BowAttack")
    bow_frames = [
        (1, -4.0, 4.0, 0.0, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), -0.015),
        (6, -24.0, -48.0, 2.0, (-56.0, -34.0, -54.0), (-58.0, -25.0, -45.0), (-55.0, 10.0, 150.0), (-10.0, -8.0, -14.0), (-64.0, -4.0, 32.0), (-54.0, 4.0, 34.0), -0.028),
        (12, -28.0, -58.0, 4.0, (-58.2, -36.9, -58.4), (-59.6, -27.2, -47.6), (-56.8, 10.0, 153.7), (1.1, 49.0, 8.0), (-85.7, 2.1, 84.6), (-66.2, 18.0, 63.7), -0.032),
        (15, -28.0, -58.0, 4.0, (-58.2, -36.9, -58.4), (-59.6, -27.2, -47.6), (-56.8, 10.0, 153.7), (1.1, 49.0, 8.0), (-85.7, 2.1, 84.6), (-66.2, 18.0, 63.7), -0.032),
        (18, -22.0, -46.0, 2.0, (-57.0, -35.0, -56.0), (-58.5, -26.0, -46.0), (-56.0, 10.0, 152.0), (8.0, 56.0, 14.0), (-78.0, 8.0, 74.0), (-60.0, 16.0, 56.0), -0.026),
        (23, -4.0, 4.0, 0.0, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), -0.015),
    ]
    for bf in bow_frames:
        _apply_bow_frame(*bf)
    push_nla(act_bow)

    # 10. BowDraw (frames 1..25, smooth draw to taut hold)
    act_bow_draw = start_action("BowDraw")
    draw_frames = [
        (1, -18.0, -34.0, 2.0, (-50.0, -26.0, -44.0), (-54.0, -18.0, -36.0), (-53.0, 10.0, 146.0), (-12.0, -10.0, -12.0), (-60.0, -6.0, 26.0), (-50.0, 4.0, 28.0), -0.024),
        (6, -25.0, -50.0, 3.0, (-56.0, -34.0, -54.0), (-58.0, -25.0, -45.0), (-55.5, 10.0, 151.0), (-4.0, 28.0, 2.0), (-76.0, 0.0, 62.0), (-60.0, 14.0, 50.0), -0.029),
        (12, -28.0, -58.0, 4.0, (-58.2, -36.9, -58.4), (-59.6, -27.2, -47.6), (-56.8, 10.0, 153.7), (1.1, 49.0, 8.0), (-85.7, 2.1, 84.6), (-66.2, 18.0, 63.7), -0.032),
        (25, -28.0, -58.0, 4.0, (-58.2, -36.9, -58.4), (-59.6, -27.2, -47.6), (-56.8, 10.0, 153.7), (1.1, 49.0, 8.0), (-85.7, 2.1, 84.6), (-66.2, 18.0, 63.7), -0.032),
    ]
    for df in draw_frames:
        _apply_bow_frame(*df)
    push_nla(act_bow_draw)

    # 11. BowRelease (frames 1..13, crisp release recoil from full draw back to Idle)
    act_bow_rel = start_action("BowRelease")
    release_frames = [
        (1, -28.0, -58.0, 4.0, (-58.2, -36.9, -58.4), (-59.6, -27.2, -47.6), (-56.8, 10.0, 153.7), (1.1, 49.0, 8.0), (-85.7, 2.1, 84.6), (-66.2, 18.0, 63.7), -0.032),
        (4, -22.0, -46.0, 2.0, (-56.5, -34.5, -55.5), (-58.0, -25.5, -45.5), (-56.0, 10.0, 152.0), (10.0, 58.0, 16.0), (-76.0, 10.0, 72.0), (-58.0, 16.0, 54.0), -0.025),
        (13, -4.0, 4.0, 0.0, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), -0.015),
    ]
    for rf in release_frames:
        _apply_bow_frame(*rf)
    push_nla(act_bow_rel)

    # 12. MageCharge (frames 1..37, seamless loop: staff braced right, left hand raised forward forming magic orb)
    act_mcharge = start_action("MageCharge")
    for idx in range(7):
        f = 1 + idx * 6
        phase = 2.0 * math.pi * (idx / 6.0)
        breath = math.sin(phase)
        deltas = {
            "Pelvis": rot_xyz(3.0, 0.0, -10.0),
            "Spine_01": rot_xyz(4.0 + 1.0 * breath, 0.0, -4.0),
            "Spine_02": rot_xyz(5.0 + 1.2 * breath, 0.0, 2.0),
            "Chest": rot_xyz(6.0 + 1.4 * breath, 0.0, 8.0),
            "Neck": rot_xyz(-2.0, 0.0, 2.0),
            "Head": rot_xyz(-2.0, 0.0, -2.0),
            "UpperArm.L": rot_xyz(-49.8 - 1.5 * breath, -11.8, -48.8),
            "Forearm.L": rot_xyz(-68.2 - 1.5 * breath, -34.6, -53.3),
            "Hand.L": rot_xyz(-60.4 - 1.2 * breath, -41.4, -45.5),
            "UpperArm.R": rot_xyz(-10.0, -32.0, -8.0),
            "Forearm.R": rot_xyz(-32.0, -26.0, -12.0),
            "Hand.R": rot_xyz(-30.0, -22.0, -10.0),
            "Thigh.L": rot_xyz(-6.0, 2.0, 4.0),
            "Shin.L": rot_xyz(10.0, 0.0, 4.0),
            "Foot.L": rot_xyz(0.0, 0.0, 4.0),
            "Thigh.R": rot_xyz(6.0, -2.0, -4.0),
            "Shin.R": rot_xyz(8.0, 0.0, -4.0),
            "Foot.R": rot_xyz(0.0, 0.0, -4.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=-0.018 + 0.008 * breath)
    push_nla(act_mcharge)

    # 13. MageCast (frames 1..15, crisp forward thrust from MageCharge back to Idle)
    act_mcast = start_action("MageCast")
    mcast_frames = [
        (1, 3.0, -10.0, 6.0, 8.0, (-49.8, -11.8, -48.8), (-68.2, -34.6, -53.3), (-60.4, -41.4, -45.5), -0.018),
        (5, 8.0, -14.0, 12.0, 14.0, (-58.2, -39.7, -58.8), (-60.3, -28.2, -47.8), (-56.6, -27.1, -48.8), -0.026),
        (9, 5.0, -8.0, 7.0, 9.0, (-52.0, -24.0, -48.0), (-56.0, -20.0, -38.0), (-52.0, -18.0, -36.0), -0.020),
        (15, 2.0, -4.0, 2.5, 4.0, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), -0.015),
    ]
    for f, px, pz, cx, cz, ual, fal, hl, dz in mcast_frames:
        deltas = {
            "Pelvis": rot_xyz(px, 0.0, pz),
            "Spine_01": rot_xyz(cx * 0.6, 0.0, pz * 0.4),
            "Spine_02": rot_xyz(cx * 0.8, 0.0, 0.0),
            "Chest": rot_xyz(cx, 0.0, cz),
            "Neck": rot_xyz(-2.0, 0.0, 2.0),
            "Head": rot_xyz(-2.0, 0.0, 0.0),
            "UpperArm.L": rot_xyz(*ual),
            "Forearm.L": rot_xyz(*fal),
            "Hand.L": rot_xyz(*hl),
            "UpperArm.R": rot_xyz(-14.0, -28.0, -6.0),
            "Forearm.R": rot_xyz(-36.0, -24.0, -10.0),
            "Hand.R": rot_xyz(-32.0, -20.0, -8.0),
            "Thigh.L": rot_xyz(-4.0, 2.0, 4.0),
            "Shin.L": rot_xyz(8.0, 0.0, 4.0),
            "Foot.L": rot_xyz(0.0, 0.0, 4.0),
            "Thigh.R": rot_xyz(4.0, -2.0, -4.0),
            "Shin.R": rot_xyz(6.0, 0.0, -4.0),
            "Foot.R": rot_xyz(0.0, 0.0, -4.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_mcast)

    # 14. BowBash (frames 1..21, 0.67s left-handed bow stave melee club strike)
    act_bow_bash = start_action("BowBash")
    bow_bash_frames = [
        # (frame, pelvis_z, chest_z, lean_x, ua_l, fa_l, h_l, ua_r, fa_r, h_r, dz)
        (1, -4.0, 4.0, 2.5, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), -0.015),
        (6, 16.0, 22.0, -2.0, (-48.0, 44.0, 26.0), (-82.0, 20.0, 35.0), (-74.0, 16.0, 30.0), (-26.0, -22.0, 8.0), (-58.0, -14.0, -6.0), (-54.0, -12.0, -6.0), -0.025),
        (11, -16.0, -28.0, 12.0, (-72.0, -26.0, -34.0), (-34.0, -22.0, -32.0), (-22.0, -18.0, -28.0), (-14.0, -34.0, -20.0), (-48.0, -28.0, -28.0), (-46.0, -24.0, -28.0), -0.045),
        (15, -12.0, -22.0, 9.0, (-56.0, -18.0, -24.0), (-30.0, -14.0, -20.0), (-22.0, -12.0, -18.0), (-16.0, -32.0, -16.0), (-46.0, -26.0, -24.0), (-44.0, -22.0, -24.0), -0.030),
        (21, -4.0, 4.0, 2.5, (-18.0, 28.0, 8.0), (-42.0, 22.0, 20.0), (-40.0, 18.0, 20.0), (-14.0, -28.0, -6.0), (-36.0, -24.0, -10.0), (-32.0, -20.0, -8.0), -0.015),
    ]
    for f, pz, cz, lx, ual, fal, hl, uar, far, hr, dz in bow_bash_frames:
        deltas = {
            "Pelvis": rot_xyz(lx * 0.4, 0.0, pz),
            "Spine_01": rot_xyz(lx * 0.6, 0.0, pz * 0.4),
            "Spine_02": rot_xyz(lx * 0.8, 0.0, 0.0),
            "Chest": rot_xyz(lx, 0.0, cz),
            "Neck": rot_xyz(-lx * 0.2, 0.0, cz * 0.25),
            "Head": rot_xyz(-lx * 0.3, 0.0, -pz * 0.2),
            "UpperArm.L": rot_xyz(*ual),
            "Forearm.L": rot_xyz(*fal),
            "Hand.L": rot_xyz(*hl),
            "UpperArm.R": rot_xyz(*uar),
            "Forearm.R": rot_xyz(*far),
            "Hand.R": rot_xyz(*hr),
            "Thigh.L": rot_xyz(-8.0, 2.0, 4.0),
            "Shin.L": rot_xyz(14.0, 0.0, 4.0),
            "Foot.L": rot_xyz(0.0, 0.0, 4.0),
            "Thigh.R": rot_xyz(8.0, -2.0, -4.0),
            "Shin.R": rot_xyz(12.0, 0.0, -4.0),
            "Foot.R": rot_xyz(0.0, 0.0, -4.0),
        }
        apply_and_key_pose(arm_obj, ordered, r_rest, parents, f, deltas, pelvis_dz=dz)
    push_nla(act_bow_bash)

    bpy.ops.object.mode_set(mode="OBJECT")


def _point_to_seg_dist(pt, a, b):
    ab = b - a
    len_sq = ab.length_squared
    if len_sq < 1e-10:
        return (pt - a).length
    t = max(0.0, min(1.0, (pt - a).dot(ab) / len_sq))
    return (pt - (a + ab * t)).length


def _bone_segments(arm_obj):
    segs = {}
    for b in arm_obj.data.bones:
        if b.use_deform:
            segs[b.name] = (Vector(b.head_local), Vector(b.tail_local))
    return segs


def _assign_weights_from_candidates(obj, segs, candidates_fn):
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)
    for vert in obj.data.vertices:
        p = vert.co
        cands = candidates_fn(p)
        raw = {
            b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.11) ** 2))
            for b in cands
        }
        tot = sum(raw.values())
        if tot < 1e-8:
            best = min(cands, key=lambda b: _point_to_seg_dist(p, segs[b][0], segs[b][1]))
            obj.vertex_groups[best].add([vert.index], 1.0, "REPLACE")
        else:
            for b, w in raw.items():
                nw = w / tot
                if nw > 0.01:
                    obj.vertex_groups[b].add([vert.index], nw, "REPLACE")


def _get_mesh_islands(mesh):
    """Return connected vertex-index lists for each disconnected face island in mesh."""
    bm = bmesh.new()
    bm.from_mesh(mesh)
    visited = set()
    islands = []
    for f in bm.faces:
        if f.index in visited:
            continue
        stack = [f]
        comp = []
        visited.add(f.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for v in cur.verts:
                for nf in v.link_faces:
                    if nf.index not in visited:
                        visited.add(nf.index)
                        stack.append(nf)
        v_indices = sorted({v.index for cf in comp for v in cf.verts})
        islands.append(v_indices)
    bm.free()
    return islands


def _weight_chainmail_by_link_islands(obj, segs):
    """Assign uniform weights per 3D torus link island so links hang naturally and never stretch."""
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)

    verts = obj.data.vertices
    for v_indices in _get_mesh_islands(obj.data):
        pts = [verts[i].co for i in v_indices]
        cx = sum(p.x for p in pts) / len(pts)
        cz = sum(p.z for p in pts) / len(pts)

        weights = {}
        if cx > 0.24 and cz > 0.96:
            # Left arm chainmail: strictly UpperArm.L / Forearm.L (never Chest)
            if cx < 0.45:
                weights["UpperArm.L"] = 1.0
            else:
                t = max(0.0, min(1.0, (cx - 0.43) / 0.15))
                weights["UpperArm.L"] = 1.0 - t
                weights["Forearm.L"] = t
        elif cx < -0.24 and cz > 0.96:
            # Right arm chainmail: strictly UpperArm.R / Forearm.R (never Chest)
            if cx > -0.45:
                weights["UpperArm.R"] = 1.0
            else:
                t = max(0.0, min(1.0, (-cx - 0.43) / 0.15))
                weights["UpperArm.R"] = 1.0 - t
                weights["Forearm.R"] = t
        else:
            side = "L" if cx >= 0.0 else "R"
            if cz >= 0.87:
                weights["Pelvis"] = 0.75
                weights[f"Thigh.{side}"] = 0.25
            else:
                pelvis_w = max(0.0, min(0.45, (cz - 0.78) / 0.09 * 0.45))
                weights[f"Thigh.{side}"] = 1.0 - pelvis_w
                if pelvis_w > 0.01:
                    weights["Pelvis"] = pelvis_w

        for bname, w in weights.items():
            if w > 0.01:
                obj.vertex_groups[bname].add(v_indices, w, "REPLACE")


def _weight_chestplate_by_islands(obj, segs):
    """Weight cuirass, pauldron, and tabard/kilt islands cleanly to avoid armpit and leg tearing."""
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)

    verts = obj.data.vertices
    torso_bones = ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
    for v_indices in _get_mesh_islands(obj.data):
        pts = [verts[i].co for i in v_indices]
        cx = sum(p.x for p in pts) / len(pts)
        cz = sum(p.z for p in pts) / len(pts)
        max_z = max(p.z for p in pts)

        if abs(cx) > 0.21 and cz > 1.30:
            # Shoulder pauldrons & spikes
            arm_b = f"UpperArm.{'L' if cx >= 0.0 else 'R'}"
            obj.vertex_groups[arm_b].add(v_indices, 0.65, "REPLACE")
            obj.vertex_groups["Chest"].add(v_indices, 0.35, "REPLACE")
        elif cz < 1.02 and max_z < 1.12:
            # Paladin cloth tabards & Raider battle-kilt strips: stay cleanly on Pelvis/Spine_01
            obj.vertex_groups["Pelvis"].add(v_indices, 0.80, "REPLACE")
            obj.vertex_groups["Spine_01"].add(v_indices, 0.20, "REPLACE")
        else:
            # Core torso cuirass / straps / belt / gorget: strictly torso bones
            for idx in v_indices:
                p = verts[idx].co
                raw = {
                    b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.11) ** 2))
                    for b in torso_bones
                }
                tot = sum(raw.values())
                if tot < 1e-8:
                    best = min(torso_bones, key=lambda b: _point_to_seg_dist(p, segs[b][0], segs[b][1]))
                    obj.vertex_groups[best].add([idx], 1.0, "REPLACE")
                else:
                    for b, w in raw.items():
                        nw = w / tot
                        if nw > 0.01:
                            obj.vertex_groups[b].add([idx], nw, "REPLACE")


def _weight_tunic(obj, segs):
    """Weight hunter tunic: torso bones, short upper sleeves, and split hip flaps."""
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)
    verts = obj.data.vertices
    torso_bones = ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
    for v_indices in _get_mesh_islands(obj.data):
        pts = [verts[i].co for i in v_indices]
        cx = sum(p.x for p in pts) / len(pts)
        cz = sum(p.z for p in pts) / len(pts)
        max_z = max(p.z for p in pts)
        if cz < 0.99 and max_z < 1.05:
            side = "L" if cx >= 0.0 else "R"
            obj.vertex_groups["Pelvis"].add(v_indices, 0.72, "REPLACE")
            obj.vertex_groups[f"Thigh.{side}"].add(v_indices, 0.28, "REPLACE")
        else:
            for idx in v_indices:
                p = verts[idx].co
                if abs(p.x) > 0.21 and p.z > 1.24:
                    cands = ["Chest", f"UpperArm.{'L' if p.x >= 0.0 else 'R'}"]
                else:
                    cands = torso_bones
                raw = {b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.11) ** 2)) for b in cands}
                tot = sum(raw.values())
                if tot < 1e-8:
                    best = min(cands, key=lambda b: _point_to_seg_dist(p, segs[b][0], segs[b][1]))
                    obj.vertex_groups[best].add([idx], 1.0, "REPLACE")
                else:
                    for b, w in raw.items():
                        nw = w / tot
                        if nw > 0.01:
                            obj.vertex_groups[b].add([idx], nw, "REPLACE")


def _weight_cloak(obj, segs):
    """Weight hunter cloak or mage mantle: shoulder/neck/torso with soft upper-arm follow on shoulder caps."""
    def cands(p):
        if abs(p.x) > 0.20 and p.z > 1.28:
            return ["Chest", f"UpperArm.{'L' if p.x >= 0.0 else 'R'}"]
        if p.z > 1.54:
            return ["Chest", "Neck"]
        return ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
    _assign_weights_from_candidates(obj, segs, cands)


def _weight_robe(obj, segs):
    """Weight battle-mage robe cleanly across upper torso, front stole, back tail, and side thigh panels."""
    obj.vertex_groups.clear()
    for bname in segs:
        obj.vertex_groups.new(name=bname)
    verts = obj.data.vertices
    torso_bones = ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
    for v_indices in _get_mesh_islands(obj.data):
        pts = [verts[i].co for i in v_indices]
        cx = sum(p.x for p in pts) / len(pts)
        cy = sum(p.y for p in pts) / len(pts)
        cz = sum(p.z for p in pts) / len(pts)
        max_z = max(p.z for p in pts)

        if max_z < 1.04 and abs(cx) < 0.12 and cy < -0.09:
            # Front embroidered stole: stays cleanly on Pelvis/Spine_01
            obj.vertex_groups["Pelvis"].add(v_indices, 0.85, "REPLACE")
            obj.vertex_groups["Spine_01"].add(v_indices, 0.15, "REPLACE")
        elif max_z < 1.04 and abs(cx) > 0.14:
            # Left or right flared side robe panel: smooth per-side Pelvis -> Thigh -> Shin
            side = "L" if cx >= 0.0 else "R"
            cands = ["Pelvis", f"Thigh.{side}", f"Shin.{side}"]
            for idx in v_indices:
                p = verts[idx].co
                raw = {b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.14) ** 2)) for b in cands}
                tot = sum(raw.values())
                for b, w in raw.items():
                    nw = w / tot
                    if nw > 0.01:
                        obj.vertex_groups[b].add([idx], nw, "REPLACE")
        elif max_z < 1.04 and cy > 0.09:
            # Back coat-tail: shared across Pelvis + Thigh.L/R cleanly without pulling forward
            for idx in v_indices:
                p = verts[idx].co
                side = "L" if p.x >= 0.0 else "R"
                cands = ["Pelvis", f"Thigh.{side}"] if abs(p.x) > 0.04 else ["Pelvis", "Thigh.L", "Thigh.R"]
                raw = {b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.16) ** 2)) for b in cands}
                tot = sum(raw.values())
                for b, w in raw.items():
                    nw = w / tot
                    if nw > 0.01:
                        obj.vertex_groups[b].add([idx], nw, "REPLACE")
        else:
            for idx in v_indices:
                p = verts[idx].co
                raw = {b: math.exp(-((_point_to_seg_dist(p, segs[b][0], segs[b][1]) / 0.11) ** 2)) for b in torso_bones}
                tot = sum(raw.values())
                if tot < 1e-8:
                    best = min(torso_bones, key=lambda b: _point_to_seg_dist(p, segs[b][0], segs[b][1]))
                    obj.vertex_groups[best].add([idx], 1.0, "REPLACE")
                else:
                    for b, w in raw.items():
                        nw = w / tot
                        if nw > 0.01:
                            obj.vertex_groups[b].add([idx], nw, "REPLACE")


def _weight_trousers(obj, segs):
    """Weight trousers with strict left/right leg isolation so thighs never web together."""
    def cands(p):
        if p.z >= 0.92:
            return ["Pelvis", "Spine_01"]
        side = "L" if p.x >= 0.0 else "R"
        return ["Pelvis", f"Thigh.{side}", f"Shin.{side}", f"Foot.{side}"]
    _assign_weights_from_candidates(obj, segs, cands)


def _weight_sleeves(obj, segs):
    """Weight arm sleeves/bracers strictly to their own side arm bones."""
    def cands(p):
        side = "L" if p.x >= 0.0 else "R"
        if abs(p.x) < 0.25 and p.z > 1.35:
            return ["Chest", f"UpperArm.{side}"]
        return [f"UpperArm.{side}", f"Forearm.{side}", f"Hand.{side}"]
    _assign_weights_from_candidates(obj, segs, cands)


ARMOR_SETS = {
    "knight": {
        "deformable": [
            ("Armor_Chainmail", "chainmail"),
            ("Armor_Chestplate", "chestplate"),
            ("Armor_Gauntlets", "gauntlets"),
            ("Armor_Greaves", "greaves"),
            ("Armor_Boots", "boots"),
        ],
        "helmet": "Helmet_Knight",
    },
    "raider": {
        "deformable": [
            ("Raid_Chainmail", "chainmail"),
            ("Raid_Chestplate", "chestplate"),
            ("Raid_Gauntlets", "gauntlets"),
            ("Raid_Greaves", "greaves"),
            ("Raid_Boots", "boots"),
        ],
        "helmet": "Raid_Helmet_Viking",
    },
    "blackguard": {
        "deformable": [
            ("BG_Chainmail", "chainmail"),
            ("BG_Chestplate", "chestplate"),
            ("BG_Gauntlets", "gauntlets"),
            ("BG_Greaves", "greaves"),
            ("BG_Boots", "boots"),
        ],
        "helmet": "BG_Helmet_Horned",
    },
    "paladin": {
        "deformable": [
            ("Pal_Chainmail", "chainmail"),
            ("Pal_Chestplate", "chestplate"),
            ("Pal_Gauntlets", "gauntlets"),
            ("Pal_Greaves", "greaves"),
            ("Pal_Boots", "boots"),
        ],
        "helmet": "Pal_Helmet_Winged",
    },
    "hunter": {
        "deformable": [
            ("Hunt_Tunic", "tunic"),
            ("Hunt_Cloak", "cloak"),
            ("Hunt_Bracers", "sleeves"),
            ("Hunt_Trousers", "trousers"),
            ("Hunt_Boots", "boots"),
        ],
        "helmet": "Hunt_Hood",
    },
    "mage": {
        "deformable": [
            ("Mage_Robe", "robe"),
            ("Mage_Mantle", "cloak"),
            ("Mage_Sleeves", "sleeves"),
            ("Mage_Trousers", "trousers"),
            ("Mage_Boots", "boots"),
        ],
        "helmet": "Mage_Hat",
    },
}

WEAPON_RIG_SPECS = {
    "sword": [("Weapon_Sword", "Hand.R", "sword")],
    "battle_axe": [("Raid_Weapon_BattleAxe", "Hand.R", "sword")],
    "greatsword": [("BG_Weapon_Greatsword", "Hand.R", "sword")],
    "warhammer": [("Pal_Weapon_Warhammer", "Hand.R", "sword")],
    "bow": [("Weapon_Bow", "Hand.L", "bow"), ("Weapon_Quiver", "Chest", "quiver")],
    "mage_staff": [("Weapon_Mage_Staff", "Hand.R", "staff")],
}

SHIELD_RIG_SPECS = {
    "knight_shield": ("Weapon_Shield", "Hand.L"),
    "round_shield": ("Raid_Shield_Round", "Hand.L"),
    "kite_shield": ("BG_Shield_Kite", "Hand.L"),
    "tower_shield": ("Pal_Shield_Tower", "Hand.L"),
}

BODY_FIT_SPECS = {
    "Basis": {"helmet_z": 0.0, "hand_z": 0.0, "shield_clear": 0.048, "quiver_y": 0.0, "height_scale": 1.0},
    "Body_Lean": {"helmet_z": 0.052, "hand_z": 0.030, "shield_clear": 0.042, "quiver_y": -0.015, "height_scale": 1.03},
    "Body_Gladiator": {"helmet_z": 0.017, "hand_z": 0.010, "shield_clear": 0.055, "quiver_y": 0.020, "height_scale": 1.01},
    "Body_Heavy": {"helmet_z": -0.070, "hand_z": -0.040, "shield_clear": 0.065, "quiver_y": 0.045, "height_scale": 0.96},
}


def export_rigged_character(arm_obj, out_path, body_shape_key, skin_mat_name, armor_keys, weapon_keys, shield_keys):
    """Non-destructively duplicate, bake body shape, fix island weights, rig outfits & decoupled weapons, and export GLB."""
    fit = BODY_FIT_SPECS[body_shape_key]
    segs = _bone_segments(arm_obj)

    def body_cands(p):
        side = "L" if p.x >= 0.0 else "R"
        if p.z < 0.94 and abs(p.x) < 0.34:
            return ["Pelvis", f"Thigh.{side}", f"Shin.{side}", f"Foot.{side}"]
        if (abs(p.x) > 0.25 and p.z > 1.18) or (abs(p.x) > 0.34 and p.z > 0.84):
            return ["Chest", f"UpperArm.{side}", f"Forearm.{side}", f"Hand.{side}"]
        if p.z > 1.54 and abs(p.x) < 0.14:
            return ["Chest", "Neck", "Head"]
        c = ["Pelvis", "Spine_01", "Spine_02", "Chest", "Neck"]
        if p.z > 1.32:
            c.append(f"UpperArm.{side}")
        if p.z < 1.04:
            c.append(f"Thigh.{side}")
        return c

    # Collect source names and temporarily rename originals so duplicates export with canonical names
    src_names = ["Base_Body", "Base_Leather_Briefs"]
    for ak in armor_keys:
        cfg = ARMOR_SETS[ak]
        src_names.extend([name for name, _ in cfg["deformable"]])
        src_names.append(cfg["helmet"])
    for wk in weapon_keys:
        for w_name, _, _ in WEAPON_RIG_SPECS[wk]:
            src_names.append(w_name)
    for sk in shield_keys:
        src_names.append(SHIELD_RIG_SPECS[sk][0])
    # Deduplicate preserving order
    src_names = list(dict.fromkeys(src_names))

    renamed = []
    temp_objs = []
    prev_pose_pos = arm_obj.data.pose_position
    try:
        arm_obj.data.pose_position = "REST"
        bpy.context.view_layer.update()
        for orig_name in src_names:
            orig = bpy.data.objects[orig_name]
            orig.name = f"_SRC_{orig_name}"
            renamed.append((orig, orig_name))

        def dup_clean(orig_name):
            src = bpy.data.objects[f"_SRC_{orig_name}"]
            dup = bpy.data.objects.new(orig_name, src.data.copy())
            bpy.context.scene.collection.objects.link(dup)
            dup.matrix_world = src.matrix_world.copy()
            temp_objs.append(dup)
            return dup

        body_dup = dup_clean("Base_Body")
        briefs_dup = dup_clean("Base_Leather_Briefs")
        if body_shape_key == "Basis":
            body_dup.shape_key_clear()
            briefs_dup.shape_key_clear()
        else:
            bake_shape_key_on_rigged_mesh(body_dup, body_shape_key)
            bake_shape_key_on_rigged_mesh(briefs_dup, body_shape_key)

        body_dup.data.materials[0] = bpy.data.materials[skin_mat_name]
        add_box_uvs(body_dup.data, scale=2.2)
        add_box_uvs(briefs_dup.data, scale=2.2)
        _assign_weights_from_candidates(body_dup, segs, body_cands)
        _assign_weights_from_candidates(briefs_dup, segs, lambda p: ["Pelvis", "Spine_01", "Thigh.L", "Thigh.R"])

        for obj in (body_dup, briefs_dup):
            obj.parent = arm_obj
            mod = obj.modifiers.new(name="Armature", type="ARMATURE")
            mod.object = arm_obj
            mod.use_vertex_groups = True

        for ak in armor_keys:
            cfg = ARMOR_SETS[ak]
            for d_name, role in cfg["deformable"]:
                d_obj = dup_clean(d_name)
                if body_shape_key == "Basis":
                    d_obj.shape_key_clear()
                else:
                    bake_shape_key_on_rigged_mesh(d_obj, body_shape_key)
                add_box_uvs(d_obj.data, scale=2.2)
                d_obj.parent = arm_obj
                mod = d_obj.modifiers.new(name="Armature", type="ARMATURE")
                mod.object = arm_obj
                mod.use_vertex_groups = True

                if role == "chestplate":
                    if ak == "raider":
                        for v in d_obj.data.vertices:
                            if 1.10 < v.co.z < 1.56 and abs(v.co.x) < 0.20:
                                v.co.x *= 1.05
                                v.co.y *= 1.12
                        d_obj.data.update()
                    else:
                        for v in d_obj.data.vertices:
                            if 1.05 < v.co.z < 1.62 and abs(v.co.x) < 0.22:
                                v.co.x *= 1.04
                                v.co.y *= 1.07
                        d_obj.data.update()
                    _weight_chestplate_by_islands(d_obj, segs)
                elif role == "chainmail":
                    _weight_chainmail_by_link_islands(d_obj, segs)
                elif role == "gauntlets":
                    _assign_weights_from_candidates(
                        d_obj,
                        segs,
                        lambda p: [f"UpperArm.{'L' if p.x >= 0 else 'R'}", f"Forearm.{'L' if p.x >= 0 else 'R'}", f"Hand.{'L' if p.x >= 0 else 'R'}"],
                    )
                elif role == "greaves":
                    _assign_weights_from_candidates(
                        d_obj,
                        segs,
                        lambda p: [f"Thigh.{'L' if p.x >= 0 else 'R'}", f"Shin.{'L' if p.x >= 0 else 'R'}", f"Foot.{'L' if p.x >= 0 else 'R'}"],
                    )
                elif role == "boots":
                    _assign_weights_from_candidates(
                        d_obj,
                        segs,
                        lambda p: [f"Shin.{'L' if p.x >= 0 else 'R'}", f"Foot.{'L' if p.x >= 0 else 'R'}"],
                    )
                elif role == "tunic":
                    for v in d_obj.data.vertices:
                        if 1.00 < v.co.z < 1.56 and abs(v.co.x) < 0.22:
                            v.co.x *= 1.03
                            v.co.y *= 1.05
                    d_obj.data.update()
                    _weight_tunic(d_obj, segs)
                elif role == "cloak":
                    _weight_cloak(d_obj, segs)
                elif role == "robe":
                    for v in d_obj.data.vertices:
                        if 0.96 < v.co.z < 1.56 and abs(v.co.x) < 0.22:
                            v.co.x *= 1.03
                            v.co.y *= 1.05
                    d_obj.data.update()
                    _weight_robe(d_obj, segs)
                elif role == "trousers":
                    _weight_trousers(d_obj, segs)
                elif role == "sleeves":
                    _weight_sleeves(d_obj, segs)

            # Rigid headwear converted to single-bone skinned mesh on Head
            helm_dup = dup_clean(cfg["helmet"])
            if helm_dup.data.shape_keys is not None:
                helm_dup.shape_key_clear()
            pivot = Vector((0.0, 0.0, 1.73))
            scale_expand = 1.04 if ak in ("hunter", "mage") else 1.07
            for v in helm_dup.data.vertices:
                v.co = pivot + (v.co - pivot) * scale_expand
            helm_dup.data.update()
            helm_mw = helm_dup.matrix_world.copy()
            helm_mw.translation.z += fit["helmet_z"]
            convert_to_single_bone_skinned(helm_dup, arm_obj, "Head", helm_mw)
            add_box_uvs(helm_dup.data, scale=2.2)

        # Decoupled weapons
        for wk in weapon_keys:
            for w_name, bone_name, pose_mode in WEAPON_RIG_SPECS[wk]:
                w_dup = dup_clean(w_name)
                if pose_mode == "bow":
                    mw_w = compute_bow_rest_matrix(arm_obj, hand_z=fit["hand_z"])
                elif pose_mode == "quiver":
                    mw_w = compute_quiver_rest_matrix(arm_obj, quiver_y=fit["quiver_y"], height_scale=fit["height_scale"])
                elif pose_mode == "staff":
                    mw_w = compute_staff_rest_matrix(arm_obj, hand_z=fit["hand_z"])
                else:
                    mw_w = compute_sword_rest_matrix(arm_obj, hand_z=fit["hand_z"])
                convert_to_single_bone_skinned(w_dup, arm_obj, bone_name, mw_w)
                add_box_uvs(w_dup.data, scale=2.2)

        # Decoupled shields
        for sk in shield_keys:
            s_name, bone_name = SHIELD_RIG_SPECS[sk]
            s_dup = dup_clean(s_name)
            add_shield_handle_geometry(s_dup)
            mw_s = compute_shield_rest_matrix(arm_obj, hand_z=fit["hand_z"], shield_clear=fit["shield_clear"])
            convert_to_single_bone_skinned(s_dup, arm_obj, bone_name, mw_s)
            add_box_uvs(s_dup.data, scale=2.2)

        for obj in temp_objs:
            unweighted = sum(1 for v in obj.data.vertices if sum(g.weight for g in v.groups) < 0.9)
            if unweighted > 0:
                raise RuntimeError(f"Unweighted vertices on {obj.name} ({out_path}): {unweighted}")

        arm_obj.data.pose_position = "POSE"
        bpy.context.view_layer.update()
        select_only([arm_obj] + temp_objs)
        export_selected_glb(out_path, with_animations=True, with_skins=True)
    finally:
        arm_obj.data.pose_position = prev_pose_pos
        bpy.context.view_layer.update()
        cleanup_temp_objects(temp_objs)
        for orig, orig_name in renamed:
            orig.name = orig_name


def export_all_rigged_characters():
    """Create shared actions once and export playable knight (all 6 outfits + all weapons/shields) + enemies + Archer/Mage presets."""
    arm_obj = bpy.data.objects["Character_Armature"]
    create_animation_actions(arm_obj)

    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "player_knight.glb"),
        "Body_Gladiator",
        "Mat_Skin_Olive",
        ["knight", "raider", "blackguard", "paladin", "hunter", "mage"],
        ["sword", "battle_axe", "greatsword", "warhammer", "bow", "mage_staff"],
        ["knight_shield", "round_shield", "kite_shield", "tower_shield"],
    )
    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "enemy_raider.glb"),
        "Body_Lean",
        "Mat_Skin_Fair",
        ["raider"],
        ["battle_axe"],
        ["round_shield"],
    )
    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "enemy_blackguard.glb"),
        "Body_Heavy",
        "Mat_Skin_Deep_Dark",
        ["blackguard"],
        ["greatsword"],
        ["kite_shield"],
    )
    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "enemy_paladin.glb"),
        "Basis",
        "Mat_Skin_Tan",
        ["paladin"],
        ["warhammer"],
        ["tower_shield"],
    )
    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "char_archer.glb"),
        "Body_Lean",
        "Mat_Skin_Fair",
        ["hunter"],
        ["bow"],
        [],
    )
    export_rigged_character(
        arm_obj,
        os.path.join(CHAR_OUT, "char_mage.glb"),
        "Basis",
        "Mat_Skin_Tan",
        ["mage"],
        ["mage_staff"],
        [],
    )


def export_health_heart():
    """Create and export a faceted glossy ruby 3D heart pickup mesh with subtle emissive core."""
    bm = bmesh.new()
    # Parametric heart surface in X-Z (vertical heart facing Y), then convert cleanly
    u_steps = 36
    v_steps = 20
    scale = 0.0155
    verts_grid = []
    for vi in range(v_steps + 1):
        # Smooth dome thickness profile from back (-1) to front (+1)
        phi = -math.pi * 0.5 + math.pi * (vi / float(v_steps))
        thickness = math.cos(phi)
        z_depth = math.sin(phi) * 0.145
        row = []
        for ui in range(u_steps):
            t = 2.0 * math.pi * (ui / float(u_steps))
            hx = 16.0 * (math.sin(t) ** 3) * scale
            hz = (
                13.0 * math.cos(t)
                - 5.0 * math.cos(2.0 * t)
                - 2.0 * math.cos(3.0 * t)
                - math.cos(4.0 * t)
            ) * scale
            # Shrink contour toward center as |phi| approaches poles so mesh closes cleanly
            r_scale = 0.25 + 0.75 * thickness
            v = bm.verts.new((hx * r_scale, z_depth, (hz + 0.06) * r_scale))
            row.append(v)
        verts_grid.append(row)

    bm.verts.ensure_lookup_table()
    for vi in range(v_steps):
        for ui in range(u_steps):
            ui_next = (ui + 1) % u_steps
            v00 = verts_grid[vi][ui]
            v01 = verts_grid[vi][ui_next]
            v11 = verts_grid[vi + 1][ui_next]
            v10 = verts_grid[vi + 1][ui]
            bm.faces.new((v00, v01, v11, v10))

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.002)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("HealthHeartMesh")
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    add_box_uvs(mesh, scale=2.5)

    mat = bpy.data.materials.new("Mat_Ruby_Heart")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.78, 0.04, 0.09, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.18
        if "Metallic" in bsdf.inputs:
            bsdf.inputs["Metallic"].default_value = 0.12
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (0.85, 0.06, 0.12, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 0.65
    mesh.materials.append(mat)

    heart_obj = bpy.data.objects.new("HealthHeart", mesh)
    bpy.context.collection.objects.link(heart_obj)
    try:
        select_only([heart_obj])
        export_selected_glb(os.path.join(ITEMS_OUT, "health_heart.glb"), with_animations=False, with_skins=False)
    finally:
        bpy.data.objects.remove(heart_obj, do_unlink=True)
        bpy.data.meshes.remove(mesh, do_unlink=True)
        bpy.data.materials.remove(mat, do_unlink=True)


def main():
    characters_only = "--characters-only" in sys.argv
    ensure_dirs()
    unhide_all()
    apply_pbr_textures()

    if characters_only:
        export_all_rigged_characters()
        expected = [
            os.path.join(CHAR_OUT, "player_knight.glb"),
            os.path.join(CHAR_OUT, "enemy_raider.glb"),
            os.path.join(CHAR_OUT, "enemy_blackguard.glb"),
            os.path.join(CHAR_OUT, "enemy_paladin.glb"),
            os.path.join(CHAR_OUT, "char_archer.glb"),
            os.path.join(CHAR_OUT, "char_mage.glb"),
        ]
    else:
        export_environment()
        export_static_character_variants()
        export_armor_sets()
        export_standalone_weapons()
        export_all_rigged_characters()
        export_health_heart()

        expected = [
            os.path.join(ENV_OUT, "medieval_cabin.glb"),
            os.path.join(ENV_OUT, "cabin_door.glb"),
            os.path.join(ENV_OUT, "tree_oak.glb"),
            os.path.join(ENV_OUT, "tree_pine.glb"),
            os.path.join(ENV_OUT, "bush.glb"),
            os.path.join(ENV_OUT, "rock_cluster.glb"),
            os.path.join(ENV_OUT, "barrel.glb"),
            os.path.join(ENV_OUT, "stone_path.glb"),
            os.path.join(ENV_OUT, "ground_meadow.glb"),
            os.path.join(CHAR_OUT, "body_base_athletic.glb"),
            os.path.join(CHAR_OUT, "body_lean_scout.glb"),
            os.path.join(CHAR_OUT, "body_wide_gladiator.glb"),
            os.path.join(CHAR_OUT, "body_heavy_brawler.glb"),
            os.path.join(ARMOR_OUT, "armor_knight.glb"),
            os.path.join(ARMOR_OUT, "armor_blackguard.glb"),
            os.path.join(ARMOR_OUT, "armor_paladin.glb"),
            os.path.join(ARMOR_OUT, "armor_raider.glb"),
            os.path.join(ARMOR_OUT, "armor_hunter.glb"),
            os.path.join(ARMOR_OUT, "armor_mage.glb"),
            os.path.join(WEAPONS_OUT, "weapon_sword.glb"),
            os.path.join(WEAPONS_OUT, "weapon_greatsword.glb"),
            os.path.join(WEAPONS_OUT, "weapon_warhammer.glb"),
            os.path.join(WEAPONS_OUT, "weapon_battle_axe.glb"),
            os.path.join(WEAPONS_OUT, "weapon_bow.glb"),
            os.path.join(WEAPONS_OUT, "weapon_quiver.glb"),
            os.path.join(WEAPONS_OUT, "weapon_mage_staff.glb"),
            os.path.join(WEAPONS_OUT, "shield_knight.glb"),
            os.path.join(WEAPONS_OUT, "shield_kite.glb"),
            os.path.join(WEAPONS_OUT, "shield_tower.glb"),
            os.path.join(WEAPONS_OUT, "shield_round.glb"),
            os.path.join(CHAR_OUT, "player_knight.glb"),
            os.path.join(CHAR_OUT, "enemy_raider.glb"),
            os.path.join(CHAR_OUT, "enemy_blackguard.glb"),
            os.path.join(CHAR_OUT, "enemy_paladin.glb"),
            os.path.join(CHAR_OUT, "char_archer.glb"),
            os.path.join(CHAR_OUT, "char_mage.glb"),
            os.path.join(ITEMS_OUT, "health_heart.glb"),
        ]
    print("=== EXPORT SUMMARY ===")
    for path in expected:
        if not os.path.exists(path):
            raise RuntimeError(f"Missing export: {path}")
        size = os.path.getsize(path)
        if size <= 1024:
            raise RuntimeError(f"Export too small ({size} bytes): {path}")
        print(f"OK {size:9d} bytes -> {path}")


if __name__ == "__main__":
    main()
