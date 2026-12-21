"""Generate 1024x1024 periodic PBR texture sets for the 4-tier grey stone Water Fountain."""

import math
import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 1024

# Shared deterministic radial crack angles aligned with sculpted masonry grooves.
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


def height_to_opengl_normal(height, strength=3.5, wrap_v=False):
    """Convert [0,1] heightmap (periodic in U, optional wrap in V) to OpenGL tangent-space normal."""
    if wrap_v:
        h_pad = np.pad(height, ((1, 1), (0, 0)), mode="wrap")
    else:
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


def generate_stone_textures():
    u, v = uv_grids()

    macro = fbm(10, 6, octaves=5, seed=509)
    medium = fbm(28, 18, octaves=4, seed=541)
    grain = fbm(96, 64, octaves=3, seed=577)
    veins = ridged_fbm(16, 12, octaves=4, seed=607)

    # Sharp radial/diagonal stone cracks aligned with sculpted rim grooves
    crack_mask = np.zeros((SIZE, SIZE), dtype=np.float32)
    warp_u = (fbm(14, 14, octaves=4, seed=641) - 0.5) * 0.045 + (grain - 0.5) * 0.009
    rim_zone = smoothstep(0.14, 0.28, v) * (1.0 - smoothstep(0.70, 0.84, v))

    for idx, ang in enumerate(CRACK_ANGLES):
        d = angular_dist_u(u, ang)
        # Slight diagonal slant per crack for weathered block feel
        slant = (v - 0.5) * 0.035 * math.sin(idx * 2.1)
        wobbled = np.abs(d + slant + warp_u * (0.65 + 0.35 * math.sin(idx * 1.7)))
        width = 0.0048 + 0.0016 * math.sin(idx * 2.9)
        c = np.exp(-((wobbled / width) ** 2))
        crack_mask = np.maximum(crack_mask, c)
    crack_mask *= rim_zone

    fine_cracks = smoothstep(0.73, 0.94, veins)
    pits = smoothstep(0.68, 0.89, 1.0 - medium) * 0.42

    # Cool weathered grey limestone/granite palette
    rim_light = smoothstep(0.26, 0.42, v) * (1.0 - smoothstep(0.58, 0.72, v))
    wet_mask = np.clip((1.0 - smoothstep(0.06, 0.18, v)) + smoothstep(0.78, 0.90, v), 0.0, 1.0)
    moss_stain = wet_mask * smoothstep(0.45, 0.75, macro * 0.6 + medium * 0.4)

    c_dark = _hex("#232627")
    c_shadow = _hex("#474C4D")
    c_mid = _hex("#6B7172")
    c_warm = _hex("#8E9594")
    c_damp_olive = _hex("#4A544A")

    tone = np.clip(0.28 + 0.38 * macro + 0.20 * medium + 0.12 * grain + 0.26 * rim_light - 0.16 * pits, 0.0, 1.0)
    albedo = np.where(
        tone[..., None] < 0.5,
        c_shadow[None, None, :] * (1.0 - tone[..., None] * 2.0) + c_mid[None, None, :] * (tone[..., None] * 2.0),
        c_mid[None, None, :] * (1.0 - (tone[..., None] - 0.5) * 2.0) + c_warm[None, None, :] * ((tone[..., None] - 0.5) * 2.0),
    )

    crevice_factor = np.clip(crack_mask * 0.96 + fine_cracks * 0.58 + pits * 0.25, 0.0, 1.0)
    albedo = albedo * (1.0 - crevice_factor[..., None]) + c_dark[None, None, :] * crevice_factor[..., None]
    albedo = albedo * (1.0 - moss_stain[..., None] * 0.48) + c_damp_olive[None, None, :] * (moss_stain[..., None] * 0.48)
    albedo = albedo * (1.0 - wet_mask[..., None] * 0.22)

    height = np.clip(
        0.58 + 0.20 * (macro - 0.5) + 0.18 * (medium - 0.5) + 0.10 * (grain - 0.5)
        - 0.44 * crack_mask - 0.22 * fine_cracks - 0.14 * pits,
        0.0,
        1.0,
    )
    normal = height_to_opengl_normal(height, strength=4.5, wrap_v=True)

    roughness = np.clip(
        0.85 + 0.08 * (grain - 0.5) + 0.06 * crack_mask - 0.40 * wet_mask,
        0.38,
        0.94,
    )

    save_rgb(albedo, "water_fountain_stone_albedo.png")
    save_rgb(normal, "water_fountain_stone_normal.png")
    save_gray(roughness, "water_fountain_stone_roughness.png")


def generate_water_textures():
    u, v = uv_grids()

    w1 = ridged_fbm(24, 8, octaves=4, seed=701)
    w2 = fbm(48, 16, octaves=3, seed=733)
    concentric = 0.5 + 0.5 * np.sin((v * 7.5 + (w2 - 0.5) * 0.45) * 2.0 * math.pi)

    ripple_h = np.clip(0.52 * w1 + 0.26 * w2 + 0.22 * concentric, 0.0, 1.0)
    crest = smoothstep(0.68, 0.92, ripple_h)

    border_inner = np.exp(-(((v - 0.08) / 0.055) ** 2)) * smoothstep(0.45, 0.80, w2)
    border_outer = np.exp(-(((v - 0.92) / 0.055) ** 2)) * smoothstep(0.45, 0.80, w2)
    splash = np.clip(crest * 0.65 + (border_inner + border_outer) * 0.65, 0.0, 1.0)

    ao_edge = np.clip(smoothstep(0.07, 0.0, v) + smoothstep(0.93, 1.0, v), 0.0, 1.0)

    c_dark = _hex("#2D3F4A")
    c_mid = _hex("#435B69")
    c_crest = _hex("#668291")
    c_splash = _hex("#A8C4D4")
    c_edge = _hex("#1C2830")

    t_body = np.clip(0.32 * w1 + 0.48 * w2 + 0.20 * concentric, 0.0, 1.0)
    albedo = np.where(
        t_body[..., None] < 0.55,
        c_dark[None, None, :] * (1.0 - t_body[..., None] / 0.55) + c_mid[None, None, :] * (t_body[..., None] / 0.55),
        c_mid[None, None, :] * (1.0 - (t_body[..., None] - 0.55) / 0.45) + c_crest[None, None, :] * ((t_body[..., None] - 0.55) / 0.45),
    )

    albedo = albedo * (1.0 - splash[..., None] * 0.68) + c_splash[None, None, :] * (splash[..., None] * 0.68)
    albedo = albedo * (1.0 - ao_edge[..., None] * 0.58) + c_edge[None, None, :] * (ao_edge[..., None] * 0.58)

    normal = height_to_opengl_normal(ripple_h, strength=2.6, wrap_v=False)
    roughness = np.clip(0.07 + 0.08 * splash + 0.04 * (1.0 - w1), 0.06, 0.18)

    save_rgb(albedo, "water_fountain_water_albedo.png")
    save_rgb(normal, "water_fountain_water_normal.png")
    save_gray(roughness, "water_fountain_water_roughness.png")


def generate_nozzle_textures():
    u, v = uv_grids()

    patina = fbm(12, 12, octaves=4, seed=809)
    brush = fbm(64, 8, octaves=3, seed=839)

    c_dark = _hex("#7A5B2A")
    c_bright = _hex("#B58E4A")

    t = np.clip(0.45 * patina + 0.35 * brush + 0.20, 0.0, 1.0)
    albedo = c_dark[None, None, :] * (1.0 - t[..., None]) + c_bright[None, None, :] * t[..., None]
    height = np.clip(0.5 + 0.25 * (patina - 0.5) + 0.20 * (brush - 0.5), 0.0, 1.0)
    normal = height_to_opengl_normal(height, strength=1.8, wrap_v=True)
    roughness = np.clip(0.40 + 0.10 * (1.0 - patina) + 0.06 * (brush - 0.5), 0.34, 0.50)

    save_rgb(albedo, "water_fountain_nozzle_albedo.png")
    save_rgb(normal, "water_fountain_nozzle_normal.png")
    save_gray(roughness, "water_fountain_nozzle_roughness.png")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    generate_stone_textures()
    generate_water_textures()
    generate_nozzle_textures()
    print("Generated all 9 water fountain 1024x1024 PBR textures in:", OUT_DIR)


if __name__ == "__main__":
    main()
