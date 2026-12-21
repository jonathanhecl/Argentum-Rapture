"""Generate seamlessly tileable 512x512 PBR texture sets (albedo, normal, roughness) for Godot."""

import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 512


def _hex(h):
    h = h.lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32) / 255.0


def tileable_noise(freq_x, freq_y, seed, size=SIZE):
    """Bilinearly interpolated periodic value noise on a [0, 1] grid."""
    rng = np.random.default_rng(seed)
    grid = rng.random((freq_y, freq_x), dtype=np.float32)

    ys = (np.arange(size, dtype=np.float32) / size) * freq_y
    xs = (np.arange(size, dtype=np.float32) / size) * freq_x

    y0 = np.floor(ys).astype(np.int32) % freq_y
    x0 = np.floor(xs).astype(np.int32) % freq_x
    y1 = (y0 + 1) % freq_y
    x1 = (x0 + 1) % freq_x

    fy = ys - np.floor(ys)
    fx = xs - np.floor(xs)
    # Smoothstep interpolation
    fy = fy * fy * (3.0 - 2.0 * fy)
    fx = fx * fx * (3.0 - 2.0 * fx)

    v00 = grid[y0[:, None], x0[None, :]]
    v10 = grid[y0[:, None], x1[None, :]]
    v01 = grid[y1[:, None], x0[None, :]]
    v11 = grid[y1[:, None], x1[None, :]]

    top = v00 * (1.0 - fx[None, :]) + v10 * fx[None, :]
    bot = v01 * (1.0 - fx[None, :]) + v11 * fx[None, :]
    return top * (1.0 - fy[:, None]) + bot * fy[:, None]


def fbm(base_fx, base_fy, octaves=4, seed=1, size=SIZE):
    """Periodic multi-octave fBM normalized to [0, 1]."""
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        acc += amp * tileable_noise(base_fx * (2 ** i), base_fy * (2 ** i), seed + i * 37, size=size)
        norm += amp
        amp *= 0.5
    return np.clip(acc / norm, 0.0, 1.0)


def height_to_normal(height, strength=3.0):
    """Convert periodic [0,1] heightmap to tangent-space RGB normal map in [0,1]."""
    gx = (
        np.roll(height, -1, axis=1) * 2.0
        + np.roll(np.roll(height, -1, axis=1), -1, axis=0)
        + np.roll(np.roll(height, -1, axis=1), 1, axis=0)
        - np.roll(height, 1, axis=1) * 2.0
        - np.roll(np.roll(height, 1, axis=1), -1, axis=0)
        - np.roll(np.roll(height, 1, axis=1), 1, axis=0)
    ) / 8.0
    gy = (
        np.roll(height, -1, axis=0) * 2.0
        + np.roll(np.roll(height, -1, axis=0), -1, axis=1)
        + np.roll(np.roll(height, -1, axis=0), 1, axis=1)
        - np.roll(height, 1, axis=0) * 2.0
        - np.roll(np.roll(height, 1, axis=0), -1, axis=1)
        - np.roll(np.roll(height, 1, axis=0), 1, axis=1)
    ) / 8.0

    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    nx /= length
    ny /= length
    nz /= length

    rgb = np.stack([(nx * 0.5 + 0.5), (ny * 0.5 + 0.5), (nz * 0.5 + 0.5)], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def blend_colors(c_dark, c_light, t):
    t3 = np.clip(t, 0.0, 1.0)[..., None]
    return c_dark[None, None, :] * (1.0 - t3) + c_light[None, None, :] * t3


def save_triplet(name, albedo, height, rough_min, rough_max, normal_strength=4.0, rough_override=None):
    albedo_u8 = (np.clip(albedo, 0.0, 1.0) * 255.0).astype(np.uint8)
    normal = height_to_normal(height, strength=normal_strength)
    normal_u8 = (np.clip(normal, 0.0, 1.0) * 255.0).astype(np.uint8)
    if rough_override is not None:
        rough = np.clip(rough_override, 0.0, 1.0)
    else:
        rough = rough_min + (1.0 - np.clip(height, 0.0, 1.0)) * (rough_max - rough_min)
    rough_u8 = (rough * 255.0).astype(np.uint8)

    Image.fromarray(albedo_u8, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))
    Image.fromarray(normal_u8, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_normal.png"))
    Image.fromarray(rough_u8, mode="L").save(os.path.join(OUT_DIR, f"{name}_roughness.png"))


def uv_grids(size=SIZE):
    u = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    v = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    return np.meshgrid(u, v)


def generate_all():
    os.makedirs(OUT_DIR, exist_ok=True)
    u, v = uv_grids()

    # 1. Grass: mossy meadow green with earthy clover patches and blade streaks
    n_patch = fbm(6, 6, 4, seed=101)
    n_blades = fbm(24, 96, 3, seed=102)
    h_grass = np.clip(0.55 * n_blades + 0.45 * n_patch, 0.0, 1.0)
    col_grass = blend_colors(_hex("#213815"), _hex("#385520"), h_grass)
    soil_mask = np.clip((0.38 - n_patch) * 2.5, 0.0, 0.45)[..., None]
    col_grass = col_grass * (1.0 - soil_mask) + _hex("#2d2214")[None, None, :] * soil_mask
    save_triplet("grass", col_grass, h_grass, 0.84, 0.96, normal_strength=3.8)

    # 2. Bark: deep furrowed vertical tree bark
    n_ridge = fbm(36, 6, 4, seed=201)
    n_fine = fbm(48, 24, 3, seed=202)
    h_bark = np.clip(0.70 * n_ridge + 0.30 * n_fine, 0.0, 1.0)
    col_bark = blend_colors(_hex("#22140a"), _hex("#3b2313"), h_bark)
    save_triplet("bark", col_bark, h_bark, 0.82, 0.95, normal_strength=6.5)

    # 3. Foliage Oak
    n_leaf_o = fbm(16, 16, 4, seed=301)
    n_micro_o = fbm(48, 48, 2, seed=302)
    h_oak = np.clip(0.65 * n_leaf_o + 0.35 * n_micro_o, 0.0, 1.0)
    save_triplet("foliage_oak", blend_colors(_hex("#163712"), _hex("#274d1b"), h_oak), h_oak, 0.68, 0.82, normal_strength=5.0)

    # 4. Foliage Pine
    n_pine = fbm(28, 28, 4, seed=401)
    h_pine = np.clip(0.6 * n_pine + 0.4 * fbm(64, 64, 2, seed=402), 0.0, 1.0)
    save_triplet("foliage_pine", blend_colors(_hex("#0c2511"), _hex("#183a1c"), h_pine), h_pine, 0.70, 0.85, normal_strength=5.0)

    # 5. Foliage Light
    n_fl = fbm(16, 16, 4, seed=501)
    h_fl = np.clip(0.65 * n_fl + 0.35 * fbm(44, 44, 2, seed=502), 0.0, 1.0)
    save_triplet("foliage_light", blend_colors(_hex("#244918"), _hex("#396422"), h_fl), h_fl, 0.64, 0.78, normal_strength=4.5)

    # 6. Wood Log: horizontal wood fibers + growth rings
    ring_wave = 0.5 + 0.5 * np.sin((v * 14.0 + fbm(6, 6, 3, seed=601) * 3.0) * 2.0 * np.pi)
    h_log = np.clip(0.55 * fbm(6, 36, 4, seed=602) + 0.45 * ring_wave, 0.0, 1.0)
    save_triplet("wood_log", blend_colors(_hex("#422713"), _hex("#5e381c"), h_log), h_log, 0.72, 0.88, normal_strength=4.5)

    # 7. Wood Dark
    h_wdark = np.clip(0.65 * fbm(8, 32, 4, seed=701) + 0.35 * fbm(16, 64, 2, seed=702), 0.0, 1.0)
    save_triplet("wood_dark", blend_colors(_hex("#1e1108"), _hex("#331d0e"), h_wdark), h_wdark, 0.70, 0.86, normal_strength=4.5)

    # 8. Wood Plank: plank seams along v
    planks = 6.0
    plank_id = np.floor(v * planks)
    plank_f = (v * planks) - plank_id
    seam = np.minimum(plank_f, 1.0 - plank_f)
    seam_mask = np.clip(seam / 0.055, 0.0, 1.0)
    grain_p = fbm(8, 40, 4, seed=801)
    var_p = ((np.sin(plank_id * 12.9898) * 43758.5453) % 1.0) * 0.25
    h_plank = np.clip((0.75 * grain_p + var_p) * seam_mask, 0.0, 1.0)
    save_triplet("wood_plank", blend_colors(_hex("#56351a"), _hex("#744a26"), h_plank), h_plank, 0.66, 0.82, normal_strength=5.2)

    # 9. Roof Tile: staggered overlapping shingle courses
    rows, cols = 8.0, 10.0
    row_id = np.floor(v * rows)
    row_f = (v * rows) - row_id
    u_shift = (u * cols + 0.5 * (row_id % 2.0)) % cols
    col_id = np.floor(u_shift)
    col_f = u_shift - col_id
    shingle_var = ((np.sin((row_id * 31.0 + col_id * 17.0)) * 1234.5) % 1.0) * 0.28
    gap_u = np.clip(np.minimum(col_f, 1.0 - col_f) / 0.05, 0.0, 1.0)
    gap_v = np.clip(row_f / 0.10, 0.0, 1.0)
    shingle_slope = 0.25 + 0.75 * row_f
    h_roof = np.clip((0.55 * shingle_slope + 0.25 * fbm(16, 16, 3, seed=901) + shingle_var) * gap_u * gap_v, 0.0, 1.0)
    save_triplet("roof_tile", blend_colors(_hex("#4c2311"), _hex("#69331a"), h_roof), h_roof, 0.70, 0.86, normal_strength=6.5)

    # 10. Stone: staggered masonry blocks with crisp mortar + subtle moss
    s_rows, s_cols = 5.0, 4.0
    s_rid = np.floor(v * s_rows)
    s_rf = (v * s_rows) - s_rid
    s_u = (u * s_cols + 0.5 * (s_rid % 2.0)) % s_cols
    s_cid = np.floor(s_u)
    s_cf = s_u - s_cid
    mortar = np.clip(np.minimum(np.minimum(s_cf, 1.0 - s_cf), np.minimum(s_rf, 1.0 - s_rf)) / 0.075, 0.0, 1.0)
    s_var = ((np.sin(s_rid * 19.3 + s_cid * 7.7) * 9123.4) % 1.0) * 0.22
    n_stone = fbm(16, 16, 4, seed=1001)
    h_stone = np.clip((0.75 * n_stone + s_var) * mortar, 0.0, 1.0)
    col_stone = blend_colors(_hex("#363a3f"), _hex("#52565c"), h_stone)
    moss = np.clip((0.45 - mortar) * 1.4 * fbm(8, 8, 2, seed=1002), 0.0, 0.5)[..., None]
    col_stone = col_stone * (1.0 - moss) + _hex("#2b3f1f")[None, None, :] * moss
    save_triplet("stone", col_stone, h_stone, 0.74, 0.92, normal_strength=6.5)

    # 11. Steel: darkened forged medieval steel
    n_metal = fbm(16, 16, 4, seed=1101)
    n_brush = fbm(48, 8, 2, seed=1102)
    h_steel = np.clip(0.55 * n_metal + 0.45 * n_brush, 0.0, 1.0)
    save_triplet("steel", blend_colors(_hex("#4f555f"), _hex("#6c7482"), h_steel), h_steel, 0.26, 0.44, normal_strength=2.6)

    # 12. Gold: burnished antique gold
    h_gold = np.clip(0.6 * fbm(14, 14, 4, seed=1201) + 0.4 * fbm(32, 32, 2, seed=1202), 0.0, 1.0)
    save_triplet("gold", blend_colors(_hex("#a8741e"), _hex("#cf972e"), h_gold), h_gold, 0.24, 0.38, normal_strength=2.4)

    # 13. Chainmail: repeating interlocking ring pattern
    freq = 28.0
    ang1 = np.sin(u * freq * 2.0 * np.pi) * np.cos(v * freq * 2.0 * np.pi)
    ang2 = np.cos((u + 0.5 / freq) * freq * 2.0 * np.pi) * np.sin((v + 0.5 / freq) * freq * 2.0 * np.pi)
    ring_pat = np.clip(0.5 + 0.5 * np.maximum(ang1, ang2), 0.0, 1.0)
    h_chain = np.clip(0.75 * ring_pat + 0.25 * fbm(12, 12, 3, seed=1301), 0.0, 1.0)
    save_triplet("chainmail", blend_colors(_hex("#282c34"), _hex("#444a55"), h_chain), h_chain, 0.30, 0.46, normal_strength=5.5)

    # 14. Leather: worn saddle leather
    h_leather = np.clip(0.55 * fbm(16, 16, 4, seed=1401) + 0.45 * fbm(44, 44, 2, seed=1402), 0.0, 1.0)
    save_triplet("leather", blend_colors(_hex("#261409"), _hex("#3c2111"), h_leather), h_leather, 0.62, 0.80, normal_strength=4.0)

    # 15. Skin Olive: subtle organic variation
    h_skin = np.clip(0.65 * fbm(10, 10, 3, seed=1501) + 0.35 * fbm(36, 36, 2, seed=1502), 0.0, 1.0)
    save_triplet("skin_olive", blend_colors(_hex("#4f3320"), _hex("#614029"), h_skin), h_skin, 0.50, 0.62, normal_strength=1.5)

    # 16. Obsidian
    h_obs = np.clip(0.6 * fbm(18, 18, 4, seed=1601) + 0.4 * fbm(48, 12, 2, seed=1602), 0.0, 1.0)
    save_triplet("obsidian", blend_colors(_hex("#12141a"), _hex("#20242e"), h_obs), h_obs, 0.22, 0.38, normal_strength=2.8)

    # 17. Crimson
    h_crim = np.clip(0.6 * fbm(16, 16, 4, seed=1701) + 0.4 * fbm(32, 32, 2, seed=1702), 0.0, 1.0)
    save_triplet("crimson", blend_colors(_hex("#5e0b0b"), _hex("#821414"), h_crim), h_crim, 0.28, 0.42, normal_strength=2.5)

    # 18. Paladin Gold
    h_pgold = np.clip(0.6 * fbm(14, 14, 4, seed=1801) + 0.4 * fbm(36, 36, 2, seed=1802), 0.0, 1.0)
    save_triplet("paladin_gold", blend_colors(_hex("#ba8524"), _hex("#dfa83c"), h_pgold), h_pgold, 0.20, 0.34, normal_strength=2.4)

    # 19. Ivory
    h_ivory = np.clip(0.6 * fbm(12, 12, 4, seed=1901) + 0.4 * fbm(28, 28, 2, seed=1902), 0.0, 1.0)
    save_triplet("ivory", blend_colors(_hex("#b5aa94"), _hex("#ccc2ac"), h_ivory), h_ivory, 0.30, 0.44, normal_strength=2.2)

    # 20. Cobalt Cloth: woven fabric
    weave = 0.5 + 0.25 * np.sin(u * 96.0 * 2.0 * np.pi) + 0.25 * np.sin(v * 96.0 * 2.0 * np.pi)
    h_cob = np.clip(0.55 * weave + 0.45 * fbm(12, 12, 3, seed=2001), 0.0, 1.0)
    save_triplet("cobalt", blend_colors(_hex("#102358"), _hex("#1a3478"), h_cob), h_cob, 0.72, 0.88, normal_strength=3.5)

    # 21. Bronze
    h_brz = np.clip(0.6 * fbm(14, 14, 4, seed=2101) + 0.4 * fbm(36, 36, 2, seed=2102), 0.0, 1.0)
    save_triplet("bronze", blend_colors(_hex("#5e3819"), _hex("#7d4c24"), h_brz), h_brz, 0.34, 0.50, normal_strength=3.0)

    # 22. Raider Leather
    h_rlea = np.clip(0.55 * fbm(18, 18, 4, seed=2201) + 0.45 * fbm(44, 44, 2, seed=2202), 0.0, 1.0)
    save_triplet("raider_leather", blend_colors(_hex("#30160a"), _hex("#482312"), h_rlea), h_rlea, 0.68, 0.84, normal_strength=4.5)

    # 23. Bone
    h_bone = np.clip(0.6 * fbm(10, 32, 4, seed=2301) + 0.4 * fbm(24, 24, 2, seed=2302), 0.0, 1.0)
    save_triplet("bone", blend_colors(_hex("#96876a"), _hex("#b5a586"), h_bone), h_bone, 0.48, 0.64, normal_strength=3.0)

    # 24. Window Glow: amber leaded glass with dark diamond lattice
    diag1 = np.abs(np.sin((u + v) * 8.0 * np.pi))
    diag2 = np.abs(np.sin((u - v) * 8.0 * np.pi))
    lead = np.clip(np.minimum(diag1, diag2) / 0.14, 0.0, 1.0)
    n_win = fbm(10, 10, 3, seed=2401)
    h_win = np.clip(n_win * lead, 0.0, 1.0)
    col_glass = blend_colors(_hex("#c96f18"), _hex("#f0a435"), n_win)
    col_win = col_glass * lead[..., None] + _hex("#1b1714")[None, None, :] * (1.0 - lead[..., None])
    save_triplet("window_glow", col_win, h_win, 0.18, 0.40, normal_strength=3.5)

    # 25. Hunter Cloth: deep woodland forest-green woven twill
    twill = 0.5 + 0.5 * np.sin((u * 72.0 + v * 72.0) * 2.0 * np.pi)
    h_hcl = np.clip(0.45 * twill + 0.55 * fbm(14, 14, 3, seed=2501), 0.0, 1.0)
    save_triplet("hunter_cloth", blend_colors(_hex("#1c3520"), _hex("#2c4e2f"), h_hcl), h_hcl, 0.74, 0.88, normal_strength=3.6)

    # 26. Hunter Leather: warm oiled chestnut leather
    pebble = fbm(34, 34, 3, seed=2602)
    h_hlea = np.clip(0.55 * fbm(14, 14, 4, seed=2601) + 0.45 * pebble, 0.0, 1.0)
    save_triplet("hunter_leather", blend_colors(_hex("#3d2110"), _hex("#5c351b"), h_hlea), h_hlea, 0.56, 0.74, normal_strength=4.2)

    # 27. Hunter Fur: weathered grey-brown wolf pelt fur trim
    h_hfur = np.clip(0.65 * fbm(10, 56, 4, seed=2701) + 0.35 * fbm(24, 96, 2, seed=2702), 0.0, 1.0)
    save_triplet("hunter_fur", blend_colors(_hex("#3c342b"), _hex("#635648"), h_hfur), h_hfur, 0.82, 0.95, normal_strength=5.8)

    # 28. Bow Wood: rich laminated yew wood
    grain_yew = 0.5 + 0.5 * np.sin((u * 10.0 + fbm(6, 18, 3, seed=2802) * 2.2) * 2.0 * np.pi)
    h_bwood = np.clip(0.55 * fbm(8, 44, 4, seed=2801) + 0.45 * grain_yew, 0.0, 1.0)
    save_triplet("bow_wood", blend_colors(_hex("#4b2912"), _hex("#784520"), h_bwood), h_bwood, 0.42, 0.60, normal_strength=3.8)

    # 29. Bow String: waxed natural hemp cord / arrow fletching
    twist = 0.5 + 0.5 * np.sin((u * 36.0 + v * 12.0) * 2.0 * np.pi)
    h_bstr = np.clip(0.60 * twist + 0.40 * fbm(16, 48, 3, seed=2901), 0.0, 1.0)
    save_triplet("bow_string", blend_colors(_hex("#b8ad94"), _hex("#d4cab2"), h_bstr), h_bstr, 0.68, 0.82, normal_strength=3.2)

    # 30. Mage Cloth: midnight-indigo / royal arcane violet velvet-linen
    m_weave = 0.5 + 0.25 * np.sin(u * 88.0 * 2.0 * np.pi) + 0.25 * np.sin(v * 88.0 * 2.0 * np.pi)
    h_mcl = np.clip(0.45 * m_weave + 0.55 * fbm(12, 12, 3, seed=3001), 0.0, 1.0)
    save_triplet("mage_cloth", blend_colors(_hex("#19143d"), _hex("#2a2060"), h_mcl), h_mcl, 0.70, 0.86, normal_strength=3.4)

    # 31. Mage Trim: ornate arcane gold brocade
    rune_u = np.abs(np.sin(u * 12.0 * np.pi))
    rune_v = np.abs(np.cos(v * 12.0 * np.pi))
    brocade = np.clip(0.5 * rune_u + 0.5 * rune_v, 0.0, 1.0)
    h_mtrim = np.clip(0.60 * brocade + 0.40 * fbm(18, 18, 3, seed=3101), 0.0, 1.0)
    save_triplet("mage_trim", blend_colors(_hex("#ba8c28"), _hex("#e2b64c"), h_mtrim), h_mtrim, 0.26, 0.40, normal_strength=3.8)

    # 32. Mage Sash: royal astral-teal silk
    silk = 0.5 + 0.30 * np.sin(u * 112.0 * 2.0 * np.pi) + 0.20 * np.sin(v * 64.0 * 2.0 * np.pi)
    h_msash = np.clip(0.40 * silk + 0.60 * fbm(10, 16, 3, seed=3201), 0.0, 1.0)
    save_triplet("mage_sash", blend_colors(_hex("#113f59"), _hex("#1d6488"), h_msash), h_msash, 0.50, 0.68, normal_strength=2.8)

    # 33. Arcane Crystal: faceted glowing cyan-violet arcane gem
    facet1 = np.abs(np.sin((u * 5.0 + v * 3.0) * np.pi))
    facet2 = np.abs(np.sin((u * 3.0 - v * 5.0) * np.pi))
    h_crys = np.clip(0.55 * np.minimum(facet1, facet2) + 0.45 * fbm(8, 8, 3, seed=3301), 0.0, 1.0)
    save_triplet("arcane_crystal", blend_colors(_hex("#42c4ff"), _hex("#9cf0ff"), h_crys), h_crys, 0.14, 0.28, normal_strength=4.5)

    print(f"Generated 33 PBR texture sets (99 PNGs) in {OUT_DIR}")


if __name__ == "__main__":
    generate_all()
