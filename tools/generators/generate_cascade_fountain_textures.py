"""Generate 1024x1024 PBR texture sets for the Cascade Fountain (mound, water, and waterfall streams)."""

import math
import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 1024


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
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        acc += amp * tileable_noise(base_fx * (2 ** i), base_fy * (2 ** i), seed + i * 43, size=size)
        norm += amp
        amp *= 0.5
    return np.clip(acc / norm, 0.0, 1.0)


def ridged_fbm(base_fx, base_fy, octaves=4, seed=303, size=SIZE):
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


def height_to_opengl_normal(height, strength=3.5, wrap_u=True, wrap_v=False):
    pad_y = (1, 1)
    h_pad = np.pad(height, (pad_y, (0, 0)), mode="wrap" if wrap_v else "edge")
    if wrap_u:
        h_l = np.roll(h_pad, 1, axis=1)
        h_r = np.roll(h_pad, -1, axis=1)
    else:
        h_pad_x = np.pad(h_pad, ((0, 0), (1, 1)), mode="edge")
        h_l = h_pad_x[:, :-2]
        h_r = h_pad_x[:, 2:]
        h_pad = h_pad_x[:, 1:-1]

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
    u = (np.arange(size, dtype=np.float32) + 0.5) / size
    v = 1.0 - (np.arange(size, dtype=np.float32) + 0.5) / size
    return u[None, :], v[:, None]


def periodic_u_dist(u_grid, target_u):
    d = np.abs(u_grid - target_u)
    return np.minimum(d, 1.0 - d)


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


def generate_mound_textures():
    u, v = uv_grids()

    macro = fbm(10, 10, octaves=5, seed=105)
    medium = fbm(24, 24, octaves=4, seed=131)
    grain = fbm(84, 84, octaves=3, seed=157)
    crags = ridged_fbm(12, 14, octaves=4, seed=193)
    fine_cracks = ridged_fbm(26, 22, octaves=3, seed=223)

    strata_warp = (macro - 0.5) * 0.13 + (medium - 0.5) * 0.06
    v_warped = v + strata_warp
    strata_phase = v_warped * 7.2 * 2.0 * math.pi
    strata_wave = 0.5 + 0.5 * np.sin(strata_phase)
    strata_ledge = smoothstep(0.20, 0.80, strata_wave) * (0.55 + 0.45 * macro)
    strata_undercut = np.exp(-(((strata_wave - 0.15) / 0.12) ** 2)) * (0.45 + 0.55 * crags)

    rock_fissures = np.clip(smoothstep(0.66, 0.92, crags) * 0.78 + smoothstep(0.75, 0.96, fine_cracks) * 0.45, 0.0, 1.0)

    wet_base = 1.0 - smoothstep(0.11, 0.20, v)
    moss_zone = smoothstep(0.14, 0.20, v) * (1.0 - smoothstep(0.30, 0.38, v))
    moss_mask = moss_zone * smoothstep(0.50, 0.74, macro * 0.65 + medium * 0.35)
    top_bowl_wet = smoothstep(0.84, 0.92, v)

    # 4 vertical wet rock tracks beneath the 4 cardinal waterfalls (u in {0.0, 0.25, 0.50, 0.75})
    stream_tracks = np.zeros((SIZE, SIZE), dtype=np.float32)
    track_wobble = (medium - 0.5) * 0.015
    track_half_w = 0.032 + 0.025 * (1.0 - v)  # slightly wider near bottom splash
    for u0 in (0.0, 0.25, 0.50, 0.75):
        du = np.abs(periodic_u_dist(u, u0) + track_wobble)
        t_mask = 1.0 - smoothstep(track_half_w * 0.6, track_half_w * 1.4, du)
        stream_tracks = np.maximum(stream_tracks, t_mask)
    stream_tracks *= smoothstep(0.06, 0.14, v)

    c_deep = _hex("#160D06")
    c_crevice = _hex("#2F1E0F")
    c_mid = _hex("#5A3E22")
    c_ridge = _hex("#8C6A3E")
    c_moss = _hex("#464822")
    c_wet_stone = _hex("#342619")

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

    # Dampen & darken wet base, waterfall tracks, and brimming top bowl (no charred soot)
    total_wet = np.clip(np.maximum(wet_base, np.maximum(stream_tracks * 0.85, top_bowl_wet)), 0.0, 1.0)
    albedo = albedo * (1.0 - total_wet[..., None] * 0.52) + c_wet_stone[None, None, :] * (total_wet[..., None] * 0.32)

    height = np.clip(
        0.52 + 0.16 * (strata_ledge - 0.5) + 0.22 * (macro - 0.5) + 0.18 * (medium - 0.5)
        + 0.10 * (grain - 0.5) - 0.22 * strata_undercut - 0.30 * rock_fissures,
        0.0,
        1.0,
    )
    normal = height_to_opengl_normal(height, strength=4.8, wrap_u=True, wrap_v=False)

    roughness = np.clip(
        0.87 + 0.08 * (grain - 0.5) - 0.52 * total_wet,
        0.32,
        0.96,
    )

    save_rgb(albedo, "cascade_mound_albedo.png")
    save_rgb(normal, "cascade_mound_normal.png")
    save_gray(roughness, "cascade_mound_roughness.png")


def generate_water_textures():
    u, v = uv_grids()

    w1 = ridged_fbm(22, 7, octaves=4, seed=911)
    w2 = fbm(44, 14, octaves=3, seed=941)
    concentric = 0.5 + 0.5 * np.sin((v * 7.0 + (w2 - 0.5) * 0.50) * 2.0 * math.pi)

    ripple_h = np.clip(0.55 * w1 + 0.25 * w2 + 0.20 * concentric, 0.0, 1.0)
    crest = smoothstep(0.68, 0.92, ripple_h)

    # 4 bright frothy splash blooms centered at u in {0.0, 0.25, 0.50, 0.75}, v in [0.10, 0.55]
    splash_bloom = np.zeros((SIZE, SIZE), dtype=np.float32)
    for u0 in (0.0, 0.25, 0.50, 0.75):
        du = periodic_u_dist(u, u0) / 0.075
        dv = (v - 0.34) / 0.22
        dist2 = du * du + dv * dv
        bloom = np.exp(-dist2 * 1.45) * (0.55 + 0.45 * w2)
        splash_bloom = np.maximum(splash_bloom, bloom)

    foam = np.clip(crest * 0.60 + splash_bloom * 0.95, 0.0, 1.0)
    ao_edge = np.clip(smoothstep(0.07, 0.0, v) + smoothstep(0.93, 1.0, v), 0.0, 1.0)

    c_deep = _hex("#1D456E")
    c_mid = _hex("#346CA0")
    c_bright = _hex("#5E98CC")
    c_foam = _hex("#E6F5FF")
    c_edge = _hex("#10263D")

    t_body = np.clip(0.32 * w1 + 0.48 * w2 + 0.20 * concentric, 0.0, 1.0)
    albedo = np.where(
        t_body[..., None] < 0.55,
        c_deep[None, None, :] * (1.0 - t_body[..., None] / 0.55) + c_mid[None, None, :] * (t_body[..., None] / 0.55),
        c_mid[None, None, :] * (1.0 - (t_body[..., None] - 0.55) / 0.45) + c_bright[None, None, :] * ((t_body[..., None] - 0.55) / 0.45),
    )

    albedo = albedo * (1.0 - foam[..., None] * 0.85) + c_foam[None, None, :] * (foam[..., None] * 0.85)
    albedo = albedo * (1.0 - ao_edge[..., None] * 0.55) + c_edge[None, None, :] * (ao_edge[..., None] * 0.55)

    normal = height_to_opengl_normal(ripple_h + splash_bloom * 0.25, strength=2.8, wrap_u=True, wrap_v=False)
    roughness = np.clip(0.08 + 0.10 * foam + 0.04 * (1.0 - w1), 0.06, 0.20)

    save_rgb(albedo, "cascade_water_albedo.png")
    save_rgb(normal, "cascade_water_normal.png")
    save_gray(roughness, "cascade_water_roughness.png")


def generate_stream_textures():
    u, v = uv_grids()

    # Anisotropic downward-flowing water streaks
    streaks = fbm(16, 4, octaves=4, seed=1013)
    fine_streaks = fbm(36, 9, octaves=3, seed=1039)
    droplets = ridged_fbm(24, 6, octaves=4, seed=1063)

    flow = np.clip(0.50 * streaks + 0.30 * fine_streaks + 0.20 * droplets, 0.0, 1.0)
    foam_ribbons = smoothstep(0.46, 0.86, flow)

    # Extra frothy splash near bottom impact (v > 0.80 in UV, i.e., row < 0.20 * SIZE in PIL)
    bottom_splash = smoothstep(0.76, 0.96, v) * (0.65 + 0.35 * droplets)

    # Feathered horizontal edges (u -> 0 and u -> 1) and clean top entry (v -> 0)
    edge_u = smoothstep(0.0, 0.22, u) * smoothstep(1.0, 0.78, u)
    top_v = smoothstep(0.0, 0.05, v)

    c_blue = _hex("#3D7CB4")
    c_cyan = _hex("#9AD0F5")
    c_white = _hex("#EBF7FF")

    col = c_blue[None, None, :] * (1.0 - foam_ribbons[..., None]) + c_cyan[None, None, :] * foam_ribbons[..., None]
    foam_mix = np.clip(foam_ribbons * 0.62 + bottom_splash * 0.92, 0.0, 1.0)
    col = col * (1.0 - foam_mix[..., None]) + c_white[None, None, :] * foam_mix[..., None]

    alpha = np.clip(edge_u * top_v * (0.58 + 0.36 * foam_ribbons + 0.24 * bottom_splash), 0.0, 0.96)
    rgba = np.concatenate([col, alpha[..., None]], axis=-1)

    normal = height_to_opengl_normal(flow + bottom_splash * 0.35, strength=2.6, wrap_u=False, wrap_v=False)

    save_rgba(rgba, "cascade_stream_rgba.png")
    save_rgb(normal, "cascade_stream_normal.png")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    generate_mound_textures()
    generate_water_textures()
    generate_stream_textures()
    print("Generated all 8 cascade fountain 1024x1024 PBR textures in:", OUT_DIR)


if __name__ == "__main__":
    main()
