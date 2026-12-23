"""Generate 8 seamless 512x512 realistic geological mineral PBR texture sets
(_albedo, _normal, _roughness) matching the user's RPG rock reference palette.

Uses domain-warped multi-octave fBm + ridged rock fractures + mineral mottling +
micro-grit (no regular Voronoi tile borders) for organic, craggy natural stone.

Outputs to: assets/textures/rocks/
"""

import math
import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures", "rocks")
SIZE = 512


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32)


def _sample_tile_bilinear(grid, size):
    f = grid.shape[0]
    idx = np.arange(size) * f / size
    i0 = np.floor(idx).astype(np.int32) % f
    i1 = (i0 + 1) % f
    t = (idx - np.floor(idx)).astype(np.float32)
    t = t * t * (3.0 - 2.0 * t)
    c00 = grid[np.ix_(i0, i0)]
    c10 = grid[np.ix_(i0, i1)]
    c01 = grid[np.ix_(i1, i0)]
    c11 = grid[np.ix_(i1, i1)]
    return (c00 * (1.0 - t) + c10 * t) * (1.0 - t[:, None]) + (c01 * (1.0 - t) + c11 * t) * t[:, None]


def tileable_fbm(size, freq=4, octaves=5, seed=0):
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    f = int(freq)
    for _ in range(octaves):
        grid = rng.standard_normal((f, f)).astype(np.float32)
        acc += _sample_tile_bilinear(grid, size) * amp
        norm += amp
        amp *= 0.54
        f *= 2
    acc /= max(norm, 1e-6)
    mn, mx = float(acc.min()), float(acc.max())
    return (acc - mn) / max(mx - mn, 1e-6)


def tileable_ridged(size, freq=5, octaves=4, seed=0):
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    f = int(freq)
    for _ in range(octaves):
        grid = rng.standard_normal((f, f)).astype(np.float32)
        n = _sample_tile_bilinear(grid, size)
        n = n / max(float(np.abs(n).max()), 1e-6)
        r = 1.0 - np.abs(n)
        acc += (r * r) * amp
        norm += amp
        amp *= 0.52
        f *= 2
    acc /= max(norm, 1e-6)
    mn, mx = float(acc.min()), float(acc.max())
    return (acc - mn) / max(mx - mn, 1e-6)


def warp_field(arr, wx, wy, strength=28.0):
    """Domain-warp a seamless 2D array by periodic noise offsets (no edge seams)."""
    size = arr.shape[0]
    y, x = np.meshgrid(np.arange(size, dtype=np.float32), np.arange(size, dtype=np.float32), indexing="ij")
    sx = (np.round(x + (wx - 0.5) * strength).astype(np.int32)) % size
    sy = (np.round(y + (wy - 0.5) * strength).astype(np.int32)) % size
    return arr[sy, sx]


def height_to_normal(height, strength=6.5):
    h = height.astype(np.float32)
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = dy
    nz = np.ones_like(h)
    inv_l = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        (nx * inv_l * 0.5 + 0.5) * 255.0,
        (ny * inv_l * 0.5 + 0.5) * 255.0,
        (nz * inv_l * 0.5 + 0.5) * 255.0,
    ], axis=-1)
    return np.clip(rgb, 0, 255).astype(np.uint8)


def save_rock_set(
    name,
    c_deep,
    c_dark,
    c_mid,
    c_high,
    c_accent=None,
    accent_strength=0.65,
    strata_amp=0.0,
    crystal_mode=False,
    speckle_amp=0.22,
    rough_range=(0.68, 0.94),
    normal_strength=6.8,
    seed=1,
):
    wx = tileable_fbm(SIZE, 4, octaves=3, seed=seed + 11)
    wy = tileable_fbm(SIZE, 4, octaves=3, seed=seed + 23)
    n_macro = tileable_fbm(SIZE, 3, octaves=5, seed=seed + 37)
    n_mid = warp_field(tileable_fbm(SIZE, 7, octaves=4, seed=seed + 53), wx, wy, strength=34.0)
    n_ridge_a = warp_field(tileable_ridged(SIZE, 4, octaves=4, seed=seed + 71), wx, wy, strength=28.0)
    n_ridge_b = warp_field(tileable_ridged(SIZE, 10, octaves=3, seed=seed + 97), wy, wx, strength=18.0)
    n_grit = tileable_fbm(SIZE, 28, octaves=3, seed=seed + 127)
    rng = np.random.default_rng(seed + 199)
    micro_speck = rng.uniform(-0.5, 0.5, size=(SIZE, SIZE)).astype(np.float32)

    if crystal_mode:
        # Dramatic jagged quartz/amethyst facets + glowing pale mineral patches + deep veins
        h = np.clip(n_ridge_a * 0.44 + n_ridge_b * 0.24 + n_macro * 0.20 + n_grit * 0.12, 0.0, 1.0)
        # Occasional bright crystalline clusters
        glint = np.clip((n_mid - 0.58) * 2.8, 0.0, 1.0) * (0.4 + 0.6 * n_ridge_a)
        cracks = np.clip((0.30 - n_ridge_b) * 3.8, 0.0, 1.0)
    else:
        h = np.clip(n_macro * 0.34 + n_mid * 0.28 + n_ridge_a * 0.24 + n_grit * 0.14, 0.0, 1.0)
        glint = np.zeros_like(h)
        # Irregular organic crevices only where warped ridges dip sharply
        cracks = np.clip((0.28 - n_ridge_a) * 3.4, 0.0, 1.0) * (0.4 + 0.6 * (1.0 - n_macro))

    if strata_amp > 0.0:
        y = np.linspace(0.0, 2.0 * math.pi, SIZE, endpoint=False)
        st_warp = (n_macro - 0.5) * 4.5 + (n_mid - 0.5) * 1.8
        strata = 0.5 + 0.5 * np.sin(y[:, None] * 7.0 + st_warp)
        strata = np.power(np.clip(strata, 0.0, 1.0), 0.72)
        h = np.clip(h * (1.0 - strata_amp) + strata * strata_amp, 0.0, 1.0)

    # 4-stop rich geological color ramp
    c0, c1, c2, c3 = hex_rgb(c_deep), hex_rgb(c_dark), hex_rgb(c_mid), hex_rgb(c_high)
    t = h[:, :, None]
    col = np.where(
        t < 0.32,
        c0 + (c1 - c0) * (t / 0.32),
        np.where(
            t < 0.68,
            c1 + (c2 - c1) * ((t - 0.32) / 0.36),
            c2 + (c3 - c2) * ((t - 0.68) / 0.32),
        ),
    )

    # Subtle craggy fissure darkening (organic, NOT grid tiles!)
    col *= (1.0 - cracks[:, :, None] * 0.42)

    # Feldspar / mineral speckle grit
    grit_mod = 1.0 + (n_grit - 0.5) * speckle_amp + micro_speck * (speckle_amp * 0.35)
    col *= grit_mod[:, :, None]

    # Mineral mottling / lichen / moss patches
    if c_accent is not None:
        m_field = warp_field(tileable_fbm(SIZE, 4, octaves=4, seed=seed + 251), wx, wy, strength=26.0)
        m_mask = np.clip((m_field - 0.44) * 2.8, 0.0, 1.0) * (0.42 + 0.58 * n_mid)
        ca = hex_rgb(c_accent) * (0.76 + 0.48 * n_grit[:, :, None])
        col = col * (1.0 - m_mask[:, :, None] * accent_strength) + ca * (m_mask[:, :, None] * accent_strength)

    if crystal_mode:
        # Pale lavender quartz highlights inside crystalline veins
        col = col + glint[:, :, None] * np.array([72.0, 62.0, 88.0], dtype=np.float32)

    col_u8 = np.clip(col, 0, 255).astype(np.uint8)
    h_nrm = np.clip(h - cracks * 0.25 + n_grit * 0.08, 0.0, 1.0)
    nrm_u8 = height_to_normal(h_nrm, strength=normal_strength)

    r_lo, r_hi = rough_range
    rough = np.clip(r_hi - h * (r_hi - r_lo) + cracks * 0.14 + (n_grit - 0.5) * 0.08, 0.22, 0.99)
    if crystal_mode:
        rough = np.clip(rough - glint * 0.32, 0.18, 0.88)
    rough_u8 = (rough * 255.0).astype(np.uint8)

    Image.fromarray(col_u8, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))
    Image.fromarray(nrm_u8, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_normal.png"))
    Image.fromarray(rough_u8, mode="L").save(os.path.join(OUT_DIR, f"{name}_roughness.png"))
    print(f"  [rock] {name}: {SIZE}x{SIZE}")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"Generating 8 realistic craggy mineral PBR sets into: {OUT_DIR}")

    save_rock_set(
        "rock_sandstone",
        "#3b2f16", "#6b5a2e", "#a8914d", "#d4bf6b",
        c_accent="#8a7443", accent_strength=0.45, strata_amp=0.20,
        speckle_amp=0.24, rough_range=(0.76, 0.96), normal_strength=7.2, seed=201,
    )
    save_rock_set(
        "rock_amethyst",
        "#1f0e33", "#432566", "#714b96", "#ab89d1",
        c_accent="#c9b4e3", accent_strength=0.52, crystal_mode=True,
        speckle_amp=0.20, rough_range=(0.30, 0.72), normal_strength=8.0, seed=202,
    )
    save_rock_set(
        "rock_granite_mauve",
        "#291c18", "#513b34", "#7d5e54", "#ad8b7e",
        c_accent="#664b46", accent_strength=0.42, strata_amp=0.10,
        speckle_amp=0.28, rough_range=(0.70, 0.95), normal_strength=7.5, seed=203,
    )
    save_rock_set(
        "rock_earth_brown",
        "#1c1007", "#3d2412", "#693e1e", "#945f32",
        c_accent="#4e2e16", accent_strength=0.48, strata_amp=0.14,
        speckle_amp=0.24, rough_range=(0.64, 0.92), normal_strength=7.6, seed=204,
    )
    save_rock_set(
        "rock_moss_olive",
        "#1a1f0b", "#38401a", "#606636", "#8c8f58",
        c_accent="#4a5e18", accent_strength=0.68,
        speckle_amp=0.26, rough_range=(0.76, 0.96), normal_strength=7.2, seed=205,
    )
    save_rock_set(
        "rock_moss_dark",
        "#0c110b", "#1b241d", "#2c382c", "#465441",
        c_accent="#2e4418", accent_strength=0.62,
        speckle_amp=0.24, rough_range=(0.56, 0.86), normal_strength=7.8, seed=206,
    )
    save_rock_set(
        "rock_slate_dark",
        "#0f1418", "#20282e", "#364147", "#56646b",
        c_accent="#2c353a", accent_strength=0.38, strata_amp=0.26,
        speckle_amp=0.22, rough_range=(0.58, 0.86), normal_strength=7.2, seed=207,
    )
    save_rock_set(
        "rock_iron_rust",
        "#210b04", "#4d1d0b", "#7f3213", "#b04e20",
        c_accent="#5e2510", accent_strength=0.48,
        speckle_amp=0.28, rough_range=(0.62, 0.92), normal_strength=7.8, seed=208,
    )
    print("Done generating all realistic rock textures.")


if __name__ == "__main__":
    main()
