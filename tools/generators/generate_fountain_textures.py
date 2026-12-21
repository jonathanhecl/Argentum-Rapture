"""Generate 1024x1024 periodic PBR texture sets for the Flame Fountain in Godot and Blender."""

import math
import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 1024

# Shared deterministic radial crack angles (radians in [0, 2*pi)) aligned with sculpted basin fissures.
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


def _hex(h):
    h = h.lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32) / 255.0


def smoothstep(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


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
    fy = fy * fy * (3.0 - 2.0 * fy)
    fx = fx * fx * (3.0 - 2.0 * fx)

    v00 = grid[y0[:, None], x0[None, :]]
    v10 = grid[y0[:, None], x1[None, :]]
    v01 = grid[y1[:, None], x0[None, :]]
    v11 = grid[y1[:, None], x1[None, :]]

    top = v00 * (1.0 - fx[None, :]) + v10 * fx[None, :]
    bot = v01 * (1.0 - fx[None, :]) + v11 * fx[None, :]
    return top * (1.0 - fy[:, None]) + bot * fy[:, None]


def fbm(base_fx, base_fy, octaves=5, seed=101, size=SIZE):
    """Periodic multi-octave fBM normalized to [0, 1]."""
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        acc += amp * tileable_noise(base_fx * (2 ** i), base_fy * (2 ** i), seed + i * 43, size=size)
        norm += amp
        amp *= 0.5
    return np.clip(acc / norm, 0.0, 1.0)


def ridged_fbm(base_fx, base_fy, octaves=4, seed=303, size=SIZE):
    """Periodic ridged multifractal noise normalized to [0, 1]."""
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        n = tileable_noise(base_fx * (2 ** i), base_fy * (2 ** i), seed + i * 59, size=size)
        r = 1.0 - np.abs(2.0 * n - 1.0)
        acc += amp * (r * r)
        norm += amp
        amp *= 0.5
    return np.clip(acc / norm, 0.0, 1.0)


def height_to_opengl_normal(height, strength=3.5):
    """Convert [0,1] heightmap (periodic in U, clamped in V) to OpenGL tangent-space normal map."""
    h_pad = np.pad(height, ((1, 1), (0, 0)), mode="edge")
    h_l = np.roll(h_pad, 1, axis=1)
    h_r = np.roll(h_pad, -1, axis=1)

    gx = (
        h_r[1:-1, :] * 2.0 + h_r[:-2, :] + h_r[2:, :]
        - h_l[1:-1, :] * 2.0 - h_l[:-2, :] - h_l[2:, :]
    ) / 8.0

    gy = (
        h_pad[2:, :] * 2.0 + h_l[2:, :] + h_r[2:, :]
        - h_pad[:-2, :] * 2.0 - h_l[:-2, :] - h_r[:-2, :]
    ) / 8.0

    nx = -gx * strength
    ny = gy * strength
    nz = np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    nx /= length
    ny /= length
    nz /= length

    rgb = np.stack([(nx * 0.5 + 0.5), (ny * 0.5 + 0.5), (nz * 0.5 + 0.5)], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def uv_grids(size=SIZE):
    """Return (u, v) grids matching Blender UV origin (u=0..1 left-right, v=0 bottom..1 top)."""
    u = (np.arange(size, dtype=np.float32) + 0.5) / size
    v = 1.0 - (np.arange(size, dtype=np.float32) + 0.5) / size
    return u[None, :], v[:, None]


def angular_dist_u(u_grid, angle_rad):
    """Shortest periodic angular distance in radians between u*2pi and angle_rad."""
    theta = u_grid * (2.0 * math.pi)
    diff = np.abs(theta - angle_rad)
    return np.minimum(diff, 2.0 * math.pi - diff)


def save_rgb(arr_01, filename):
    path = os.path.join(OUT_DIR, filename)
    img = Image.fromarray(np.round(np.clip(arr_01, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB")
    img.save(path)


def save_gray(arr_01, filename):
    path = os.path.join(OUT_DIR, filename)
    img = Image.fromarray(np.round(np.clip(arr_01, 0.0, 1.0) * 255.0).astype(np.uint8), mode="L")
    img.save(path)


def save_rgba(arr_01, filename):
    path = os.path.join(OUT_DIR, filename)
    img = Image.fromarray(np.round(np.clip(arr_01, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGBA")
    img.save(path)


def generate_basin_textures():
    u, v = uv_grids()

    macro = fbm(10, 6, octaves=5, seed=11)
    medium = fbm(28, 18, octaves=4, seed=29)
    grain = fbm(96, 64, octaves=3, seed=47)
    veins = ridged_fbm(18, 14, octaves=4, seed=71)

    # Sharp, narrow, jagged radial stone fissures aligned with sculpted rim grooves
    crack_mask = np.zeros((SIZE, SIZE), dtype=np.float32)
    warp_u = (fbm(16, 16, octaves=4, seed=83) - 0.5) * 0.045 + (grain - 0.5) * 0.010
    rim_zone = smoothstep(0.06, 0.18, v) * (1.0 - smoothstep(0.75, 0.86, v))

    for idx, ang in enumerate(CRACK_ANGLES):
        d = angular_dist_u(u, ang)
        wobbled = np.abs(d + warp_u * (0.65 + 0.35 * math.sin(idx * 1.9)))
        width = 0.0052 + 0.0018 * math.sin(idx * 2.7)
        c = np.exp(-((wobbled / width) ** 2))
        crack_mask = np.maximum(crack_mask, c)
    crack_mask *= rim_zone

    # Branching hairline stone fractures across the sandstone rim
    fine_cracks = smoothstep(0.74, 0.94, veins) * rim_zone
    pits = smoothstep(0.68, 0.88, 1.0 - medium) * 0.45

    # Warm weathered sandstone palette matched to reference
    rim_light = smoothstep(0.24, 0.42, v) * (1.0 - smoothstep(0.58, 0.72, v))
    wet_mask = smoothstep(0.76, 0.84, v)

    c_dark = _hex("#180E06")
    c_shadow = _hex("#3B2816")
    c_mid = _hex("#5E4328")
    c_warm = _hex("#8A6B45")
    c_wet = _hex("#251B10")

    tone = np.clip(0.26 + 0.42 * macro + 0.22 * medium + 0.12 * grain + 0.26 * rim_light - 0.18 * pits, 0.0, 1.0)
    albedo = np.where(
        tone[..., None] < 0.5,
        c_shadow[None, None, :] * (1.0 - tone[..., None] * 2.0) + c_mid[None, None, :] * (tone[..., None] * 2.0),
        c_mid[None, None, :] * (1.0 - (tone[..., None] - 0.5) * 2.0) + c_warm[None, None, :] * ((tone[..., None] - 0.5) * 2.0),
    )

    crevice_factor = np.clip(crack_mask * 0.96 + fine_cracks * 0.62 + pits * 0.28, 0.0, 1.0)
    albedo = albedo * (1.0 - crevice_factor[..., None]) + c_dark[None, None, :] * crevice_factor[..., None]
    albedo = albedo * (1.0 - wet_mask[..., None] * 0.66) + c_wet[None, None, :] * (wet_mask[..., None] * 0.66)

    height = np.clip(
        0.58 + 0.20 * (macro - 0.5) + 0.18 * (medium - 0.5) + 0.10 * (grain - 0.5)
        - 0.45 * crack_mask - 0.22 * fine_cracks - 0.14 * pits,
        0.0,
        1.0,
    )
    normal = height_to_opengl_normal(height, strength=4.2)

    roughness = np.clip(
        0.86 + 0.08 * (grain - 0.5) + 0.06 * crack_mask - 0.44 * wet_mask,
        0.34,
        0.96,
    )

    save_rgb(albedo, "fountain_basin_albedo.png")
    save_rgb(normal, "fountain_basin_normal.png")
    save_gray(roughness, "fountain_basin_roughness.png")


def generate_mound_textures():
    u, v = uv_grids()

    macro = fbm(10, 10, octaves=5, seed=105)
    medium = fbm(24, 24, octaves=4, seed=131)
    grain = fbm(84, 84, octaves=3, seed=157)
    crags = ridged_fbm(12, 14, octaves=4, seed=193)
    fine_cracks = ridged_fbm(26, 22, octaves=3, seed=223)

    # Broken organic rock stratification heavily warped by 2D noise (not uniform concentric rings)
    strata_warp = (macro - 0.5) * 0.13 + (medium - 0.5) * 0.06
    v_warped = v + strata_warp
    strata_phase = v_warped * 7.2 * 2.0 * math.pi
    strata_wave = 0.5 + 0.5 * np.sin(strata_phase)
    strata_ledge = smoothstep(0.20, 0.80, strata_wave) * (0.55 + 0.45 * macro)
    strata_undercut = np.exp(-(((strata_wave - 0.15) / 0.12) ** 2)) * (0.45 + 0.55 * crags)

    # Strong angular/vertical rock fractures
    rock_fissures = smoothstep(0.66, 0.92, crags) * 0.78 + smoothstep(0.75, 0.96, fine_cracks) * 0.45
    rock_fissures = np.clip(rock_fissures, 0.0, 1.0)

    wet_mask = 1.0 - smoothstep(0.11, 0.20, v)
    moss_zone = smoothstep(0.14, 0.20, v) * (1.0 - smoothstep(0.30, 0.38, v))
    moss_mask = moss_zone * smoothstep(0.50, 0.74, macro * 0.65 + medium * 0.35)
    brazier_rim_mask = smoothstep(0.79, 0.84, v) * (1.0 - smoothstep(0.91, 0.95, v))
    scorch_mask = smoothstep(0.91, 0.96, v)

    c_deep = _hex("#160D06")
    c_crevice = _hex("#2F1E0F")
    c_mid = _hex("#5A3E22")
    c_ridge = _hex("#8C6A3E")
    c_moss = _hex("#464822")
    c_brazier = _hex("#3C2916")
    c_scorch = _hex("#150F0B")

    lit = np.clip(
        0.24 + 0.28 * strata_ledge + 0.30 * (macro - 0.5) + 0.22 * (medium - 0.5)
        + 0.12 * (grain - 0.5) + 0.18 * crags,
        0.0,
        1.0,
    )
    albedo = np.where(
        lit[..., None] < 0.5,
        c_crevice[None, None, :] * (1.0 - lit[..., None] * 2.0) + c_mid[None, None, :] * (lit[..., None] * 2.0),
        c_mid[None, None, :] * (1.0 - (lit[..., None] - 0.5) * 2.0) + c_ridge[None, None, :] * ((lit[..., None] - 0.5) * 2.0),
    )

    dark_fissure = np.clip(strata_undercut * 0.68 + rock_fissures * 0.82, 0.0, 1.0)
    albedo = albedo * (1.0 - dark_fissure[..., None]) + c_deep[None, None, :] * dark_fissure[..., None]
    albedo = albedo * (1.0 - moss_mask[..., None] * 0.68) + c_moss[None, None, :] * (moss_mask[..., None] * 0.68)
    albedo = albedo * (1.0 - wet_mask[..., None] * 0.58)
    albedo = albedo * (1.0 - brazier_rim_mask[..., None] * 0.48) + c_brazier[None, None, :] * (brazier_rim_mask[..., None] * 0.48)
    albedo = albedo * (1.0 - scorch_mask[..., None] * 0.84) + c_scorch[None, None, :] * (scorch_mask[..., None] * 0.84)

    height = np.clip(
        0.52 + 0.16 * (strata_ledge - 0.5) + 0.22 * (macro - 0.5) + 0.18 * (medium - 0.5)
        + 0.10 * (grain - 0.5) - 0.22 * strata_undercut - 0.30 * rock_fissures,
        0.0,
        1.0,
    )
    normal = height_to_opengl_normal(height, strength=4.8)

    roughness = np.clip(
        0.87 + 0.08 * (grain - 0.5) - 0.52 * wet_mask + 0.05 * scorch_mask,
        0.32,
        0.96,
    )

    save_rgb(albedo, "fountain_mound_albedo.png")
    save_rgb(normal, "fountain_mound_normal.png")
    save_gray(roughness, "fountain_mound_roughness.png")


def generate_water_textures():
    u, v = uv_grids()

    w1 = ridged_fbm(22, 7, octaves=4, seed=211)
    w2 = fbm(44, 14, octaves=3, seed=241)
    concentric = 0.5 + 0.5 * np.sin((v * 6.5 + (w2 - 0.5) * 0.50) * 2.0 * math.pi)

    ripple_h = np.clip(0.55 * w1 + 0.25 * w2 + 0.20 * concentric, 0.0, 1.0)
    crest = smoothstep(0.68, 0.92, ripple_h)

    border_inner = np.exp(-(((v - 0.10) / 0.07) ** 2)) * smoothstep(0.45, 0.80, w2)
    border_outer = np.exp(-(((v - 0.90) / 0.07) ** 2)) * smoothstep(0.45, 0.80, w2)
    foam = np.clip(crest * 0.78 + (border_inner + border_outer) * 0.82, 0.0, 1.0)

    ao_edge = np.clip(smoothstep(0.07, 0.0, v) + smoothstep(0.93, 1.0, v), 0.0, 1.0)

    c_deep = _hex("#183A60")
    c_mid = _hex("#2E6196")
    c_bright = _hex("#528CC0")
    c_foam = _hex("#DCF0FF")
    c_edge = _hex("#0F233A")

    t_body = np.clip(0.32 * w1 + 0.48 * w2 + 0.20 * concentric, 0.0, 1.0)
    albedo = np.where(
        t_body[..., None] < 0.55,
        c_deep[None, None, :] * (1.0 - t_body[..., None] / 0.55) + c_mid[None, None, :] * (t_body[..., None] / 0.55),
        c_mid[None, None, :] * (1.0 - (t_body[..., None] - 0.55) / 0.45) + c_bright[None, None, :] * ((t_body[..., None] - 0.55) / 0.45),
    )

    albedo = albedo * (1.0 - foam[..., None] * 0.80) + c_foam[None, None, :] * (foam[..., None] * 0.80)
    albedo = albedo * (1.0 - ao_edge[..., None] * 0.60) + c_edge[None, None, :] * (ao_edge[..., None] * 0.60)

    normal = height_to_opengl_normal(ripple_h, strength=3.0)
    roughness = np.clip(0.08 + 0.09 * foam + 0.04 * (1.0 - w1), 0.06, 0.20)

    save_rgb(albedo, "fountain_water_albedo.png")
    save_rgb(normal, "fountain_water_normal.png")
    save_gray(roughness, "fountain_water_roughness.png")


def generate_ember_textures():
    u, v = uv_grids()

    coals = fbm(12, 12, octaves=4, seed=313)
    cracks = ridged_fbm(10, 10, octaves=4, seed=349)
    ember_glow = smoothstep(0.60, 0.88, cracks) * smoothstep(0.16, 0.72, coals)
    core_hot = smoothstep(0.76, 0.95, cracks)

    c_char = _hex("#16100D")
    c_ash = _hex("#362822")
    c_orange = _hex("#FF640E")
    c_gold = _hex("#FFD438")

    albedo = c_char[None, None, :] * (1.0 - coals[..., None] * 0.6) + c_ash[None, None, :] * (coals[..., None] * 0.6)
    glow_col = c_orange[None, None, :] * (1.0 - core_hot[..., None]) + c_gold[None, None, :] * core_hot[..., None]

    albedo = albedo * (1.0 - ember_glow[..., None] * 0.7) + glow_col * (ember_glow[..., None] * 0.7)
    emission = glow_col * ember_glow[..., None]

    height = np.clip(0.60 * coals - 0.35 * ember_glow + 0.30, 0.0, 1.0)
    normal = height_to_opengl_normal(height, strength=3.2)
    roughness = np.clip(0.88 - 0.25 * ember_glow, 0.55, 0.95)

    save_rgb(albedo, "fountain_embers_albedo.png")
    save_rgb(emission, "fountain_embers_emission.png")
    save_rgb(normal, "fountain_embers_normal.png")
    save_gray(roughness, "fountain_embers_roughness.png")


def generate_flame_textures():
    u, v = uv_grids()

    streaks = fbm(12, 3, octaves=4, seed=409)
    fine_streaks = fbm(24, 6, octaves=3, seed=433)
    wisp = 0.62 * streaks + 0.38 * fine_streaks

    # Saturated golden-yellow core transitioning into fiery orange-red wisps at top
    heat = np.clip(0.98 - v * 0.96 + (wisp - 0.5) * 0.44, 0.0, 1.0)

    c_red = _hex("#D82C06")
    c_orange = _hex("#FF6A0C")
    c_gold = _hex("#FFCA18")
    c_hot = _hex("#FFF06A")

    m1 = smoothstep(0.0, 0.36, heat)
    m2 = smoothstep(0.32, 0.68, heat)
    m3 = smoothstep(0.66, 0.96, heat)

    col = c_red[None, None, :] * (1.0 - m1[..., None]) + c_orange[None, None, :] * m1[..., None]
    col = col * (1.0 - m2[..., None]) + c_gold[None, None, :] * m2[..., None]
    col = col * (1.0 - m3[..., None]) + c_hot[None, None, :] * m3[..., None]

    base_fade = smoothstep(0.0, 0.06, v)
    tip_fade = 1.0 - smoothstep(0.45, 0.94, v - (wisp - 0.48) * 0.35)
    alpha = np.clip(base_fade * tip_fade * (0.58 + 0.42 * wisp), 0.0, 1.0)

    rgba = np.concatenate([col, alpha[..., None]], axis=-1)
    emission = col * (0.72 + 0.28 * heat[..., None])

    save_rgba(rgba, "fountain_flame_outer_rgba.png")
    save_rgb(emission, "fountain_flame_outer_emission.png")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    generate_basin_textures()
    generate_mound_textures()
    generate_water_textures()
    generate_ember_textures()
    generate_flame_textures()
    print("Generated refined fountain 1024x1024 PBR textures in:", OUT_DIR)


if __name__ == "__main__":
    main()
