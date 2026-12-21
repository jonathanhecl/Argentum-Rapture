"""Generate 1024x1024 PBR and bas-relief maps for the Majora-style Sun from the raw stylized face texture."""

import os
import numpy as np
from PIL import Image, ImageFilter

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX_DIR = os.path.join(REPO_ROOT, "assets", "textures")
RAW_PATH = os.path.join(TEX_DIR, "majora_sun_face_raw.png")
SIZE = 1024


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


def smoothstep(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def height_to_opengl_normal(height, strength=3.5):
    """Convert [0,1] heightmap (image row-down) to OpenGL tangent-space RGB normal map (+Y up)."""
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

    # Image row increases downward (-V), so dH/dV = -gy and ny = -dH/dV = +gy.
    nx = -gx * strength
    ny = gy * strength
    nz = np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    nx /= length
    ny /= length
    nz /= length

    rgb = np.stack([(nx * 0.5 + 0.5), (ny * 0.5 + 0.5), (nz * 0.5 + 0.5)], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def build_procedural_plasma(raw_arr, radial_dist):
    """Generate swirling golden-amber molten solar plasma color-matched to the raw outer ring."""
    warp_x = (fbm(4, 4, octaves=4, seed=17, size=SIZE) - 0.5) * 0.14
    warp_y = (fbm(4, 4, octaves=4, seed=53, size=SIZE) - 0.5) * 0.14

    base_cells = fbm(7, 7, octaves=5, seed=91, size=SIZE)
    fine_cells = fbm(18, 18, octaves=4, seed=211, size=SIZE)

    # Shift coordinates with periodic wrap for seamless organic convection swirls.
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.int32)
    sy = (yy + np.round(warp_y * SIZE).astype(np.int32)) % SIZE
    sx = (xx + np.round(warp_x * SIZE).astype(np.int32)) % SIZE
    swirled = 0.68 * base_cells[sy, sx] + 0.32 * fine_cells[sy, sx]

    # Fiery molten plasma ridges along convection boundaries.
    veins = np.exp(-np.abs(swirled - 0.52) * 12.0)
    t_plasma = np.clip(swirled * 1.2 - 0.1, 0.0, 1.0)

    c_deep_orange = _hex("#A83B05")
    c_orange = _hex("#E86A0C")
    c_gold = _hex("#FFB627")
    c_highlight = _hex("#FFE67A")

    plasma = (
        c_deep_orange[None, None, :] * (1.0 - t_plasma[..., None])
        + c_orange[None, None, :] * t_plasma[..., None]
    )
    gold_mix = smoothstep(0.32, 0.82, t_plasma)[..., None]
    plasma = plasma * (1.0 - gold_mix) + c_gold[None, None, :] * gold_mix
    vein_mix = np.clip(veins * 0.65, 0.0, 1.0)[..., None]
    plasma = plasma * (1.0 - vein_mix) + c_highlight[None, None, :] * vein_mix

    # Match overall brightness and warmth to the outer ring of the raw texture.
    ring_mask = (radial_dist >= 0.36) & (radial_dist <= 0.44)
    if np.any(ring_mask):
        raw_ring_mean = raw_arr[ring_mask].mean(axis=0)
        plasma_ring_mean = plasma[ring_mask].mean(axis=0) + 1e-5
        gain = np.clip(raw_ring_mean / plasma_ring_mean, 0.80, 1.25)
        plasma = np.clip(plasma * gain[None, None, :], 0.0, 1.0)

    return plasma, swirled, veins


def center_and_frame_face(raw_img):
    """Recenter and slightly compact the head inside r <= 0.35 using reflected padding (no black border)."""
    arr = np.asarray(raw_img, dtype=np.float32) / 255.0
    pad = SIZE // 4
    padded = np.pad(arr, ((pad, pad), (pad, pad), (0, 0)), mode="reflect")

    src_cx, src_cy = 0.50 * SIZE + pad, 0.482 * SIZE + pad
    dst_cx, dst_cy = 0.50 * SIZE, 0.50 * SIZE
    scale = 0.85

    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    sx = (xx - dst_cx) / scale + src_cx
    sy = (yy - dst_cy) / scale + src_cy

    x0 = np.floor(sx).astype(np.int32)
    y0 = np.floor(sy).astype(np.int32)
    fx = (sx - x0)[..., None]
    fy = (sy - y0)[..., None]

    x0 = np.clip(x0, 0, padded.shape[1] - 2)
    y0 = np.clip(y0, 0, padded.shape[0] - 2)
    framed = (
        padded[y0, x0] * (1.0 - fx) * (1.0 - fy)
        + padded[y0, x0 + 1] * fx * (1.0 - fy)
        + padded[y0 + 1, x0] * (1.0 - fx) * fy
        + padded[y0 + 1, x0 + 1] * fx * fy
    )
    return Image.fromarray((np.clip(framed, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB")


def main():
    raw_img = Image.open(RAW_PATH).convert("RGB").resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    framed_img = center_and_frame_face(raw_img)
    raw_arr = np.asarray(framed_img, dtype=np.float32) / 255.0

    ys = (np.arange(SIZE, dtype=np.float32) + 0.5) / SIZE - 0.5
    xs = (np.arange(SIZE, dtype=np.float32) + 0.5) / SIZE - 0.5
    radial_dist = np.sqrt(ys[:, None] ** 2 + xs[None, :] ** 2)

    plasma_rgb, plasma_swirl, plasma_veins = build_procedural_plasma(raw_arr, radial_dist)

    # Feather the centered face image cleanly into procedural molten solar plasma for r in [0.40, 0.47].
    outer_blend = smoothstep(0.40, 0.47, radial_dist)[..., None]
    albedo = raw_arr * (1.0 - outer_blend) + plasma_rgb * outer_blend
    albedo = np.clip(albedo, 0.0, 1.0)

    # Compute smooth bas-relief heightmap without any circular step/plateau.
    albedo_img = Image.fromarray((albedo * 255.0).astype(np.uint8), mode="RGB")
    lum_img = albedo_img.convert("L")
    lum_broad = np.asarray(lum_img.filter(ImageFilter.GaussianBlur(radius=22.0)), dtype=np.float32) / 255.0
    lum_mid = np.asarray(lum_img.filter(ImageFilter.GaussianBlur(radius=6.0)), dtype=np.float32) / 255.0
    lum_fine = np.asarray(lum_img.filter(ImageFilter.GaussianBlur(radius=1.5)), dtype=np.float32) / 255.0

    # Taper facial relief smoothly to 0.50 outside r = 0.42 so there is zero rim discontinuity.
    face_mask = 1.0 - smoothstep(0.33, 0.42, radial_dist)
    local_detail = (lum_fine - lum_broad) * 0.65 + (lum_mid - lum_broad) * 0.35
    face_relief = 0.50 + (lum_broad - 0.50) * 0.26 + local_detail * 1.15

    # Molten granulation across the entire sphere centered at 0.50.
    granulation = (plasma_swirl - 0.50) * 0.20 + plasma_veins * 0.07
    height = face_relief * face_mask + (0.50 + granulation) * (1.0 - face_mask)
    height += granulation * 0.18 * face_mask
    height = np.clip(height, 0.0, 1.0)

    # Normal map via Sobel gradients (strength 4.8) from crisp detail heightmap.
    normal_rgb = height_to_opengl_normal(height, strength=4.8)

    # Smooth macro heightmap slightly before saving for clean, kink-free 3D mesh displacement.
    mesh_height_img = Image.fromarray((height * 255.0).astype(np.uint8), mode="L").filter(
        ImageFilter.GaussianBlur(radius=4.5)
    )

    # Controlled emission map: keeps eye sockets, brow furrows, and tooth gaps dark for stark contrast
    # under Godot bloom, while letting glowing irises, magma cracks, and the outer molten rim shine.
    face_lum = 0.299 * raw_arr[..., 0] + 0.587 * raw_arr[..., 1] + 0.114 * raw_arr[..., 2]
    sat = raw_arr.max(axis=-1) - raw_arr.min(axis=-1)
    dark_gate = smoothstep(0.20, 0.56, face_lum)
    hot_fissure = smoothstep(0.62, 0.92, face_lum) * smoothstep(0.25, 0.65, sat)
    rim_factor = smoothstep(0.32, 0.44, radial_dist)

    face_emission = raw_arr * (0.22 * dark_gate + 0.55 * hot_fissure)[..., None]
    rim_emission = albedo * (0.62 + 0.48 * plasma_veins)[..., None]
    emission = face_emission * (1.0 - rim_factor[..., None]) + rim_emission * rim_factor[..., None]
    emission = np.clip(emission, 0.0, 1.0)

    os.makedirs(TEX_DIR, exist_ok=True)
    Image.fromarray((albedo * 255.0).astype(np.uint8), mode="RGB").save(
        os.path.join(TEX_DIR, "majora_sun_face_albedo.png")
    )
    mesh_height_img.save(
        os.path.join(TEX_DIR, "majora_sun_face_height.png")
    )
    Image.fromarray((normal_rgb * 255.0).astype(np.uint8), mode="RGB").save(
        os.path.join(TEX_DIR, "majora_sun_face_normal.png")
    )
    Image.fromarray((emission * 255.0).astype(np.uint8), mode="RGB").save(
        os.path.join(TEX_DIR, "majora_sun_face_emission.png")
    )
    print("Generated majora_sun_face_{albedo,height,normal,emission}.png in", TEX_DIR)


if __name__ == "__main__":
    main()
