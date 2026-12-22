"""Generate seamless 1024x1024 PBR textures for the lagoon water and sandy shoreline.

Outputs to assets/textures/:
- water_normal_a.png
- water_normal_b.png
- shore_sand_albedo.png
- shore_sand_normal.png
- shore_sand_roughness.png
"""

import os
import numpy as np
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures")
SIZE = 1024


def periodic_fbm(size: int, octaves: list[tuple[int, float]], seed: int) -> np.ndarray:
    """Generate a strictly tileable 2D FBM heightfield in [0, 1] using FFT-filtered noise."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)

    fy = np.fft.fftfreq(size) * size
    fx = np.fft.rfftfreq(size) * size
    ky, kx = np.meshgrid(fy, fx, indexing="ij")
    kr = np.sqrt(kx * kx + ky * ky)

    for freq, amp in octaves:
        white = rng.standard_normal((size, size)).astype(np.float32)
        spec = np.fft.rfft2(white)
        # Smooth Gaussian bandpass around target frequency
        bw = max(freq * 0.45, 1.5)
        band = np.exp(-0.5 * ((kr - freq) / bw) ** 2)
        band[0, 0] = 0.0
        layer = np.fft.irfft2(spec * band, s=(size, size)).astype(np.float32)
        std = float(np.std(layer))
        if std > 1e-6:
            layer /= std
        acc += layer * amp

    mn, mx = float(acc.min()), float(acc.max())
    if mx - mn > 1e-6:
        acc = (acc - mn) / (mx - mn)
    return acc


def periodic_directional_ripples(size: int, kx: int, ky: int, warp: np.ndarray, warp_amp: float, seed: int) -> np.ndarray:
    """Seamless directional wave/ripple layer with gentle domain warping."""
    yy, xx = np.meshgrid(
        np.linspace(0.0, 2.0 * np.pi, size, endpoint=False, dtype=np.float32),
        np.linspace(0.0, 2.0 * np.pi, size, endpoint=False, dtype=np.float32),
        indexing="ij",
    )
    phase = kx * xx + ky * yy + warp * warp_amp
    rng = np.random.default_rng(seed)
    p0 = float(rng.uniform(0.0, 2.0 * np.pi))
    return 0.5 + 0.5 * np.sin(phase + p0)


def height_to_normal(height: np.ndarray, strength: float) -> np.ndarray:
    """Convert a tileable [0, 1] heightfield into an OpenGL tangent-space normal RGB uint8 image."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = -dy
    nz = np.ones_like(height, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(rgb * 255.0, 0, 255).astype(np.uint8)


def save_rgb(arr: np.ndarray, filename: str) -> None:
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB").save(os.path.join(OUT_DIR, filename))


def save_l(arr: np.ndarray, filename: str) -> None:
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="L").save(os.path.join(OUT_DIR, filename))


def generate_water_normals() -> None:
    # Layer A: smooth rolling wind swells
    h_a = periodic_fbm(
        SIZE,
        [(3, 1.0), (6, 0.72), (12, 0.40), (22, 0.16), (36, 0.05)],
        seed=901,
    )
    warp_a = periodic_fbm(SIZE, [(2, 1.0), (5, 0.45)], seed=902) - 0.5
    rip_a = periodic_directional_ripples(SIZE, 3, 2, warp_a, 3.6, seed=903)
    water_a = np.clip(h_a * 0.72 + rip_a * 0.28, 0.0, 1.0)
    save_rgb(height_to_normal(water_a, strength=8.5), "water_normal_a.png")

    # Layer B: fluid cross-ripples
    h_b = periodic_fbm(
        SIZE,
        [(5, 0.90), (10, 0.65), (19, 0.34), (34, 0.13), (56, 0.04)],
        seed=911,
    )
    warp_b = periodic_fbm(SIZE, [(3, 1.0), (7, 0.45)], seed=912) - 0.5
    rip_b = periodic_directional_ripples(SIZE, -4, 3, warp_b, 3.2, seed=913)
    water_b = np.clip(h_b * 0.68 + rip_b * 0.32, 0.0, 1.0)
    save_rgb(height_to_normal(water_b, strength=7.0), "water_normal_b.png")


def generate_shore_sand() -> None:
    rng = np.random.default_rng(950)
    # Soft macro undulations + subtle organic wind/water ripples
    macro = periodic_fbm(SIZE, [(3, 1.0), (6, 0.55), (12, 0.28)], seed=951)
    warp = periodic_fbm(SIZE, [(2, 1.0), (5, 0.45)], seed=952) - 0.5
    ripples = periodic_directional_ripples(SIZE, 5, 2, warp, 3.8, seed=953)
    # Micro-granular quartz sand
    grain = rng.normal(0.5, 0.16, (SIZE, SIZE)).astype(np.float32)
    grain = np.clip(grain, 0.0, 1.0)
    fine_clump = periodic_fbm(SIZE, [(42, 0.6), (96, 0.45), (180, 0.35)], seed=954)

    height = np.clip(macro * 0.44 + ripples * 0.14 + fine_clump * 0.26 + grain * 0.16, 0.0, 1.0)
    save_rgb(height_to_normal(height, strength=7.0), "shore_sand_normal.png")

    # Warm natural lakeshore golden-tan sand albedo
    base_dark = np.array([0.60, 0.50, 0.36], dtype=np.float32)
    base_mid = np.array([0.74, 0.63, 0.46], dtype=np.float32)
    base_light = np.array([0.84, 0.75, 0.58], dtype=np.float32)

    shade = np.clip(macro * 0.45 + ripples * 0.30 + fine_clump * 0.25, 0.0, 1.0)[..., None]
    albedo = np.where(
        shade < 0.5,
        base_dark + (base_mid - base_dark) * (shade * 2.0),
        base_mid + (base_light - base_mid) * ((shade - 0.5) * 2.0),
    )

    # Subtle individual quartz/shell/dark mineral speckles
    speck = (grain - 0.5)[..., None] * 0.11
    albedo = albedo + speck
    pebble_roll = rng.random((SIZE, SIZE))
    dark_pebbles = pebble_roll < 0.0045
    light_pebbles = pebble_roll > 0.9965
    albedo[dark_pebbles] *= np.array([0.52, 0.48, 0.44], dtype=np.float32)
    albedo[light_pebbles] = np.array([0.90, 0.87, 0.80], dtype=np.float32)
    save_rgb(albedo * 255.0, "shore_sand_albedo.png")

    # Matte dry sand roughness (0.82 - 0.95) with tiny bright quartz glints
    rough = 0.83 + (1.0 - grain) * 0.08 + (1.0 - ripples) * 0.04
    rough[light_pebbles] = 0.55
    save_l(np.clip(rough, 0.45, 0.97) * 255.0, "shore_sand_roughness.png")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    generate_water_normals()
    generate_shore_sand()
    print("Generated 5 seamless 1024x1024 shore/water PBR textures in:", OUT_DIR)


if __name__ == "__main__":
    main()
