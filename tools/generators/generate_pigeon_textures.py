"""Generate 512x512 PBR texture sets for the stylized rock-dove pigeon in Blender and Godot."""

import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 512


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


def fbm(base_fx, base_fy, octaves=4, seed=101, size=SIZE):
    """Periodic multi-octave fBM normalized to [0, 1]."""
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        acc += amp * tileable_noise(base_fx * (2 ** i), base_fy * (2 ** i), seed + i * 37, size=size)
        norm += amp
        amp *= 0.5
    return np.clip(acc / norm, 0.0, 1.0)


def height_to_normal(height, strength=2.2):
    """Convert a heightfield in [0, 1] into an OpenGL tangent-space normal RGB array."""
    dx = np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    dy = np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    nx = -dx * strength
    ny = -dy * strength
    nz = np.ones_like(height)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def save_rgb(filename, arr):
    path = os.path.join(OUT_DIR, filename)
    img = Image.fromarray(np.clip(arr * 255.0, 0.0, 255.0).astype(np.uint8), mode="RGB")
    img.save(path)
    return path


def save_gray(filename, arr):
    path = os.path.join(OUT_DIR, filename)
    img = Image.fromarray(np.clip(arr * 255.0, 0.0, 255.0).astype(np.uint8), mode="L")
    img.save(path)
    return path


def make_feather_scallops(u, v, cols=16, rows=18, barb_freq=110.0, seed=11):
    """Compute layered scalloped feather pattern and barb grain heightfield."""
    row_f = v * rows
    row_i = np.floor(row_f)
    row_local = row_f - row_i
    stagger = (row_i % 2.0) * 0.5
    col_f = u * cols + stagger
    col_local = (col_f - np.floor(col_f)) - 0.5

    # Curved feather tip profile
    tip = 1.0 - (col_local * 1.85) ** 2
    in_feather = smoothstep(0.0, 0.25, tip - row_local)
    ridge = np.sin(np.clip((tip - row_local), 0.0, 1.0) * np.pi) * 0.65

    # Fine diagonal feather barbules
    barb = 0.5 + 0.5 * np.sin((np.abs(col_local) * 2.4 + row_local * 0.65) * barb_freq)
    noise_var = fbm(8, 8, octaves=3, seed=seed)
    height = np.clip(0.35 * in_feather + 0.35 * ridge + 0.15 * barb + 0.15 * noise_var, 0.0, 1.0)
    edge_shade = smoothstep(0.0, 0.18, np.abs(tip - row_local))
    return height, edge_shade, noise_var


def build_pigeon_body():
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE
    nvar = fbm(6, 6, octaves=4, seed=101)
    fine_grain = fbm(24, 24, octaves=2, seed=109)
    # Soft velvety dove-plumage micro-scallop (subtle, no harsh geometric triangles)
    row_f = yy * 14.0
    row_i = np.floor(row_f)
    row_local = row_f - row_i
    col_f = xx * 12.0 + (row_i % 2.0) * 0.5
    col_local = (col_f - np.floor(col_f)) - 0.5
    soft_plume = np.clip(1.0 - (col_local * 1.6) ** 2 - (row_local - 0.4) ** 2, 0.0, 1.0)
    height = np.clip(0.55 * nvar + 0.25 * fine_grain + 0.20 * soft_plume, 0.0, 1.0)

    c_base = _hex("#7E8C9B")
    c_light = _hex("#9CA8B5")

    albedo = c_base[None, None, :] * (0.93 + 0.14 * nvar[:, :, None])
    albedo = albedo * (1.0 - 0.12 * soft_plume[:, :, None]) + c_light[None, None, :] * (0.12 * soft_plume[:, :, None])

    rough = np.clip(0.66 + 0.10 * (1.0 - height) + 0.04 * fine_grain, 0.62, 0.78)
    normal = height_to_normal(height, strength=0.65)
    return albedo, normal, rough


def build_pigeon_neck():
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE
    nvar = fbm(6, 6, octaves=4, seed=202)
    fine_grain = fbm(20, 20, octaves=2, seed=211)
    height = np.clip(0.65 * nvar + 0.35 * fine_grain, 0.0, 1.0)

    # Smooth silky iridescent emerald-green & violet-magenta neck sheen
    c_slate = _hex("#3C4854")
    c_emerald = _hex("#27946A")
    c_violet = _hex("#90428E")
    c_teal = _hex("#3AB0A2")

    band = 0.5 + 0.5 * np.sin((yy * 2.0 * np.pi * 1.5) + nvar * 2.4 + xx * 2.0 * np.pi)
    irid = c_emerald[None, None, :] * (1.0 - band[:, :, None]) + c_violet[None, None, :] * band[:, :, None]
    teal_mix = smoothstep(0.35, 0.75, nvar)[:, :, None]
    irid = irid * (1.0 - 0.35 * teal_mix) + c_teal[None, None, :] * (0.35 * teal_mix)

    sheen_mask = smoothstep(0.22, 0.78, nvar * 0.7 + fine_grain * 0.3)[:, :, None]
    albedo = c_slate[None, None, :] * (1.0 - 0.78 * sheen_mask) + irid * (0.78 * sheen_mask)

    rough = np.clip(0.28 + 0.10 * (1.0 - height) + 0.04 * nvar, 0.24, 0.42)
    normal = height_to_normal(height, strength=0.70)
    return albedo, normal, rough


def build_pigeon_wing():
    """U: 0 (wing root) -> 1 (wingtip); V: 0 (trailing edge) -> 1 (leading edge)."""
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE
    # Note PIL y=0 is top; UV v=1 is top in Blender, so v = 1.0 - yy
    u = xx
    v = 1.0 - yy

    nvar = fbm(10, 10, octaves=4, seed=303)
    # Feather vanes running spanwise-angled toward trailing edge
    vane_coord = u * 22.0 + (1.0 - v) * 3.5
    vane_id = np.floor(vane_coord)
    vane_local = (vane_coord - vane_id) - 0.5
    vane_arch = np.clip(1.0 - (vane_local * 1.9) ** 2, 0.0, 1.0)
    barb = 0.5 + 0.5 * np.sin((np.abs(vane_local) * 4.5 + v * 1.6) * 85.0)
    coverts = smoothstep(0.45, 0.75, v)
    covert_scallop, _, _ = make_feather_scallops(u, v, cols=16, rows=12, barb_freq=90.0, seed=309)

    height = np.clip(
        (0.55 * vane_arch + 0.20 * barb + 0.25 * nvar) * (1.0 - 0.45 * coverts)
        + covert_scallop * (0.45 * coverts),
        0.0,
        1.0,
    )

    c_covert = _hex("#A3B0BD")
    c_primary = _hex("#505B68")
    c_tip = _hex("#272D35")
    c_bar = _hex("#20242B")

    # Base gradient from pale dove-grey coverts at leading edge to slate flight feathers
    albedo = c_primary[None, None, :] * (1.0 - coverts[:, :, None]) + c_covert[None, None, :] * coverts[:, :, None]

    # Dark primary wingtip region (u > 0.66)
    tip_mask = smoothstep(0.62, 0.86, u + (1.0 - v) * 0.14)[:, :, None]
    albedo = albedo * (1.0 - 0.78 * tip_mask) + c_tip[None, None, :] * (0.78 * tip_mask)

    # Iconic rock-dove twin dark wing bars across secondary coverts (mid-wing v ~ 0.34 and 0.49)
    bar1 = np.exp(-(((v - 0.34) - 0.04 * np.sin(u * 3.0)) / 0.042) ** 2) * smoothstep(0.75, 0.42, u)
    bar2 = np.exp(-(((v - 0.50) - 0.04 * np.sin(u * 3.0)) / 0.042) ** 2) * smoothstep(0.70, 0.38, u)
    bar_mask = np.clip(bar1 + bar2, 0.0, 1.0)[:, :, None]
    albedo = albedo * (1.0 - 0.88 * bar_mask) + c_bar[None, None, :] * (0.88 * bar_mask)

    # Subtle vane shading & quill highlights
    quill = smoothstep(0.90, 1.0, 1.0 - np.abs(vane_local) * 2.0) * (1.0 - coverts)
    albedo = albedo * (0.88 + 0.16 * height[:, :, None]) + 0.07 * quill[:, :, None]

    rough = np.clip(0.58 + 0.14 * (1.0 - height) + 0.04 * nvar, 0.52, 0.78)
    normal = height_to_normal(height, strength=2.2)
    return albedo, normal, rough


def build_pigeon_tail():
    """U: across tail fan; V: 0 (rump root) -> 1 (tail tip)."""
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE
    u = xx
    v = 1.0 - yy

    nvar = fbm(8, 8, octaves=4, seed=404)
    feather_coord = u * 7.0
    feather_local = (feather_coord - np.floor(feather_coord)) - 0.5
    arch = np.clip(1.0 - (feather_local * 1.9) ** 2, 0.0, 1.0)
    barb = 0.5 + 0.5 * np.sin((np.abs(feather_local) * 4.0 + v * 1.4) * 90.0)
    height = np.clip(0.55 * arch + 0.25 * barb + 0.20 * nvar, 0.0, 1.0)

    c_grey = _hex("#6B7888")
    c_band = _hex("#20242C")
    c_pale = _hex("#8C99A8")

    # Crisp terminal dark band near tail tip (v in 0.72..0.93)
    band = smoothstep(0.68, 0.75, v) * (1.0 - smoothstep(0.92, 0.98, v))
    outer_edge = smoothstep(0.35, 0.50, np.abs(u - 0.5)) * (1.0 - band)

    albedo = c_grey[None, None, :] * (0.90 + 0.18 * nvar[:, :, None])
    albedo = albedo * (1.0 - 0.35 * outer_edge[:, :, None]) + c_pale[None, None, :] * (0.35 * outer_edge[:, :, None])
    albedo = albedo * (1.0 - 0.88 * band[:, :, None]) + c_band[None, None, :] * (0.88 * band[:, :, None])
    albedo *= (0.86 + 0.18 * height[:, :, None])

    rough = np.clip(0.62 + 0.12 * (1.0 - height), 0.56, 0.78)
    normal = height_to_normal(height, strength=2.0)
    return albedo, normal, rough


def build_pigeon_feet():
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE
    nvar = fbm(12, 12, octaves=4, seed=505)
    # Horizontal bird-tarsus scale ridges
    scales = 0.5 + 0.5 * np.sin((yy * 26.0 + nvar * 0.8) * 2.0 * np.pi)
    height = np.clip(0.55 * scales + 0.45 * nvar, 0.0, 1.0)

    c_coral = _hex("#C85A5C")
    c_highlight = _hex("#DF7A77")
    c_crevice = _hex("#943C40")

    albedo = c_coral[None, None, :] * (0.90 + 0.16 * nvar[:, :, None])
    albedo = albedo * (1.0 - 0.30 * (1.0 - scales[:, :, None])) + c_crevice[None, None, :] * (0.30 * (1.0 - scales[:, :, None]))
    albedo = albedo * (1.0 - 0.20 * scales[:, :, None]) + c_highlight[None, None, :] * (0.20 * scales[:, :, None])

    rough = np.clip(0.42 + 0.16 * (1.0 - scales) + 0.06 * nvar, 0.38, 0.64)
    normal = height_to_normal(height, strength=2.3)
    return albedo, normal, rough


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    builders = {
        "pigeon_body": build_pigeon_body,
        "pigeon_neck": build_pigeon_neck,
        "pigeon_wing": build_pigeon_wing,
        "pigeon_tail": build_pigeon_tail,
        "pigeon_feet": build_pigeon_feet,
    }
    for prefix, fn in builders.items():
        albedo, normal, rough = fn()
        p_alb = save_rgb(f"{prefix}_albedo.png", albedo)
        p_nrm = save_rgb(f"{prefix}_normal.png", normal)
        p_rgh = save_gray(f"{prefix}_roughness.png", rough)
        for p in (p_alb, p_nrm, p_rgh):
            print(f"OK {os.path.getsize(p):7d} bytes -> {p}")


if __name__ == "__main__":
    main()
