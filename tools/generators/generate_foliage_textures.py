"""Generate PBR textures for the 10 missing Argentum-Rapture botanical/foliage assets
into assets/textures/foliage/.

Opaque PBR sets (512x512):
  - palm_bark            (horizontal ringed tropical palm trunk)
  - brick_planter        (weathered medieval red-brown brick masonry)
  - mushroom_red_spotted (creamy white toadstool w/ vivid crimson spots — 732.BMP)
  - mushroom_red_amanita (classic red dome w/ white amanita warts — 733.BMP)
  - mushroom_brown       (earthy taupe-brown woodland cap — 734.BMP)
  - lily_pad             (olive-sage radial-veined water lily pad — 735.BMP)
  - cattail_velvet       (dark velvety brown cattail spike fur — 736.BMP)

Alpha-masked RGBA foliage atlases (1024x1024, RGB dilated into A=0):
  - foliage_palm_frond   (lush pinnate tropical palm frond — 737.BMP)
  - foliage_bush_round   (sage-to-lime rounded meadow shrub spray — 740.BMP)
  - foliage_hedge_dark   (dense deep forest-green boxwood hedge spray — 652/653.BMP)
"""

import math
import os
import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures", "foliage")


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32)


def clamp_rgb(col):
    return tuple(int(max(0, min(255, round(c)))) for c in col)


def _sample_tile(grid, size):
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


def tileable_fbm(size, freq=4, octaves=4, seed=0):
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    f = int(freq)
    for _ in range(octaves):
        grid = rng.standard_normal((f, f)).astype(np.float32)
        acc += _sample_tile(grid, size) * amp
        norm += amp
        amp *= 0.52
        f *= 2
    acc /= max(norm, 1e-6)
    mn, mx = float(acc.min()), float(acc.max())
    return (acc - mn) / max(mx - mn, 1e-6)


def height_to_normal(height, strength=4.5, tile=False):
    h = height.astype(np.float32)
    if tile:
        dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * strength
        dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5 * strength
    else:
        dx = np.zeros_like(h)
        dy = np.zeros_like(h)
        dx[:, 1:-1] = (h[:, 2:] - h[:, :-2]) * 0.5 * strength
        dy[1:-1, :] = (h[2:, :] - h[:-2, :]) * 0.5 * strength
    nx, ny, nz = -dx, dy, np.ones_like(h)
    inv_l = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        (nx * inv_l * 0.5 + 0.5) * 255.0,
        (ny * inv_l * 0.5 + 0.5) * 255.0,
        (nz * inv_l * 0.5 + 0.5) * 255.0,
    ], axis=-1)
    return np.clip(rgb, 0, 255).astype(np.uint8)


def dilate_rgb_into_transparent(rgba, iterations=20, alpha_thresh=18):
    out = rgba.copy().astype(np.float32)
    alpha_orig = rgba[:, :, 3].copy()
    valid = (alpha_orig > alpha_thresh).astype(np.float32)
    rgb = out[:, :, :3] * valid[:, :, None]
    for _ in range(iterations):
        sum_rgb = np.zeros_like(rgb)
        sum_w = np.zeros_like(valid)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                w = 1.0 if (dy == 0 or dx == 0) else 0.7
                sv = np.roll(np.roll(valid, dy, axis=0), dx, axis=1)
                sr = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
                sum_rgb += sr * w
                sum_w += sv * w
        fill = (valid == 0.0) & (sum_w > 0.0)
        if not np.any(fill):
            break
        inv = np.where(fill, 1.0 / np.maximum(sum_w, 1e-6), 0.0)
        rgb[fill] = sum_rgb[fill] * inv[fill, None]
        valid[fill] = 1.0
    op = alpha_orig > alpha_thresh
    if np.any(op):
        empty = valid == 0.0
        if np.any(empty):
            rgb[empty] = rgb[op].mean(axis=0)
    res = np.zeros_like(rgba)
    res[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    res[:, :, 3] = alpha_orig
    return res


def save_pbr_rgb(name, col_u8, h_arr, rough_arr, nrm_strength=5.0, tile=True):
    Image.fromarray(col_u8, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))
    Image.fromarray(height_to_normal(h_arr, strength=nrm_strength, tile=tile), mode="RGB").save(
        os.path.join(OUT_DIR, f"{name}_normal.png")
    )
    Image.fromarray(np.clip(rough_arr * 255.0, 0, 255).astype(np.uint8), mode="L").save(
        os.path.join(OUT_DIR, f"{name}_roughness.png")
    )
    print(f"  [opaque] {name}: {col_u8.shape[1]}x{col_u8.shape[0]}")


def save_foliage_rgba(name, img_rgba, h_arr, rough_base=0.60, rough_var=0.14, nrm_strength=2.8):
    rgba = dilate_rgb_into_transparent(np.array(img_rgba, dtype=np.uint8), iterations=22)
    Image.fromarray(rgba, mode="RGBA").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))
    Image.fromarray(height_to_normal(h_arr, strength=nrm_strength, tile=False), mode="RGB").save(
        os.path.join(OUT_DIR, f"{name}_normal.png")
    )
    rng = np.random.default_rng(abs(hash(name)) % (2**31))
    rough = np.clip(rough_base + (1.0 - np.clip(h_arr, 0, 1)) * rough_var + rng.uniform(-0.04, 0.04, h_arr.shape), 0.34, 0.96)
    Image.fromarray((rough * 255.0).astype(np.uint8), mode="L").save(
        os.path.join(OUT_DIR, f"{name}_roughness.png")
    )
    op = float((rgba[:, :, 3] >= 115).mean()) * 100.0
    print(f"  [foliage] {name}: {rgba.shape[1]}x{rgba.shape[0]}, opaque={op:.1f}%")


# ---------------------------------------------------------------------------
# Opaque PBR Sets (512x512)
# ---------------------------------------------------------------------------

def gen_palm_bark():
    s = 512
    n_f = tileable_fbm(s, 8, octaves=4, seed=401)
    n_v = tileable_fbm(s, 18, octaves=3, seed=402)
    y = np.linspace(0.0, 2.0 * math.pi, s, endpoint=False)[:, None]
    x = np.linspace(0.0, 2.0 * math.pi, s, endpoint=False)[None, :]
    rings = np.power(0.5 + 0.5 * np.sin(y * 14.0 + n_f * 1.4), 0.55)
    fibers = 0.5 + 0.5 * np.sin(x * 26.0 + n_v * 3.0)
    h = np.clip(rings * 0.68 + fibers * 0.14 + n_f * 0.18, 0.0, 1.0)
    c0, c1, c2 = hex_rgb("#3e3124"), hex_rgb("#735f4a"), hex_rgb("#a38c70")
    t = h[:, :, None]
    col = np.where(t < 0.45, c0 + (c1 - c0) * (t / 0.45), c1 + (c2 - c1) * ((t - 0.45) / 0.55))
    col *= (0.86 + 0.24 * n_v[:, :, None])
    rough = np.clip(0.92 - h * 0.16, 0.72, 0.98)
    save_pbr_rgb("palm_bark", np.clip(col, 0, 255).astype(np.uint8), h, rough, nrm_strength=6.2)


def gen_brick_planter():
    s = 512
    n_wear = tileable_fbm(s, 6, octaves=4, seed=411)
    n_grit = tileable_fbm(s, 24, octaves=3, seed=412)
    rows, cols = 6, 4
    yy, xx = np.meshgrid(np.arange(s), np.arange(s), indexing="ij")
    row_h = s / rows
    col_w = s / cols
    row_idx = np.floor(yy / row_h).astype(np.int32)
    x_shift = (row_idx % 2) * (col_w * 0.5)
    lx = (xx + x_shift) % col_w
    ly = yy % row_h
    col_idx = np.floor(((xx + x_shift) % s) / col_w).astype(np.int32)

    mortar_x = 5.5
    mortar_y = 5.5
    dx = np.minimum(lx, col_w - lx)
    dy = np.minimum(ly, row_h - ly)
    edge_d = np.minimum(dx - mortar_x, dy - mortar_y)
    brick_mask = np.clip((edge_d + 2.5) / 5.0, 0.0, 1.0)

    rng = np.random.default_rng(413)
    b_tint = rng.uniform(0.76, 1.22, size=(rows, cols, 3)).astype(np.float32)
    b_tint[:, :, 1] *= rng.uniform(0.90, 1.08, size=(rows, cols))
    tint = b_tint[row_idx % rows, col_idx % cols]

    c_brick = hex_rgb("#96503f") * tint * (0.78 + 0.42 * n_wear[:, :, None]) * (0.90 + 0.20 * n_grit[:, :, None])
    c_mortar = hex_rgb("#4f4842") * (0.82 + 0.34 * n_grit[:, :, None])
    col = c_mortar * (1.0 - brick_mask[:, :, None]) + c_brick * brick_mask[:, :, None]

    # Subtle greenish moss near bottom edges
    moss = np.clip((n_wear - 0.58) * 2.5, 0.0, 1.0) * (1.0 - brick_mask * 0.6)
    col = col * (1.0 - moss[:, :, None] * 0.38) + hex_rgb("#3f5425") * (moss[:, :, None] * 0.38)

    h = np.clip(brick_mask * 0.78 + n_wear * 0.14 + n_grit * 0.08, 0.0, 1.0)
    rough = np.clip(0.94 - brick_mask * 0.12 + (n_grit - 0.5) * 0.08, 0.74, 0.99)
    save_pbr_rgb("brick_planter", np.clip(col, 0, 255).astype(np.uint8), h, rough, nrm_strength=6.8)


def gen_mushroom_red_spotted():
    """732.BMP: creamy white toadstool with vivid crimson spots."""
    s = 512
    rng = np.random.default_rng(421)
    n = tileable_fbm(s, 8, octaves=4, seed=421)
    base = hex_rgb("#e8e2d8") * (0.86 + 0.22 * n[:, :, None])
    img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(img)
    h_img = Image.fromarray(np.clip(145 + n * 40, 0, 255).astype(np.uint8), mode="L")
    h_draw = ImageDraw.Draw(h_img)
    for _ in range(38):
        cx = int(rng.integers(24, s - 24))
        cy = int(rng.integers(24, s - 24))
        rx = int(rng.integers(14, 34))
        ry = int(rng.integers(12, 28))
        red = clamp_rgb(hex_rgb("#cc2219") * rng.uniform(0.84, 1.15))
        draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=red)
        h_draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=215)
    h = np.array(h_img, dtype=np.float32) / 255.0
    rough = np.clip(0.58 + (1.0 - h) * 0.24, 0.42, 0.88)
    save_pbr_rgb("mushroom_red_spotted", np.array(img), h, rough, nrm_strength=3.6, tile=False)


def gen_mushroom_red_amanita():
    """733.BMP: classic crimson red amanita cap with creamy white warts."""
    s = 512
    rng = np.random.default_rng(431)
    n = tileable_fbm(s, 7, octaves=4, seed=431)
    base = hex_rgb("#be2418") * (0.82 + 0.30 * n[:, :, None])
    img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(img)
    h_img = Image.fromarray(np.clip(150 + n * 35, 0, 255).astype(np.uint8), mode="L")
    h_draw = ImageDraw.Draw(h_img)
    for _ in range(44):
        cx = int(rng.integers(20, s - 20))
        cy = int(rng.integers(20, s - 20))
        rx = int(rng.integers(12, 28))
        ry = int(rng.integers(10, 24))
        wcol = clamp_rgb(hex_rgb("#ebe6dc") * rng.uniform(0.90, 1.06))
        draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=wcol)
        h_draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=225)
    h = np.array(h_img, dtype=np.float32) / 255.0
    rough = np.clip(0.50 + (1.0 - h) * 0.28, 0.36, 0.85)
    save_pbr_rgb("mushroom_red_amanita", np.array(img), h, rough, nrm_strength=3.8, tile=False)


def gen_mushroom_brown():
    """734.BMP: earthy taupe-brown woodland mushroom cap."""
    s = 512
    n_a = tileable_fbm(s, 6, octaves=4, seed=441)
    n_b = tileable_fbm(s, 18, octaves=3, seed=442)
    c0, c1 = hex_rgb("#5e5444"), hex_rgb("#a89c86")
    t = np.clip(n_a * 0.72 + n_b * 0.28, 0, 1)[:, :, None]
    col = c0 + (c1 - c0) * t
    rough = np.clip(0.72 + (1.0 - t[:, :, 0]) * 0.20, 0.60, 0.94)
    save_pbr_rgb("mushroom_brown", np.clip(col, 0, 255).astype(np.uint8), t[:, :, 0], rough, nrm_strength=3.8)


def gen_lily_pad():
    """735.BMP: radial-veined olive-sage water lily pad surface."""
    s = 512
    y, x = np.meshgrid(np.linspace(-1.0, 1.0, s), np.linspace(-1.0, 1.0, s), indexing="ij")
    r = np.sqrt(x * x + y * y)
    ang = np.arctan2(y, x)
    n = tileable_fbm(s, 8, octaves=4, seed=451)
    veins = np.power(0.5 + 0.5 * np.cos(ang * 18.0 + n * 1.2), 6.0) * np.clip(1.0 - r * 0.45, 0, 1)
    rim_tint = np.clip((r - 0.74) * 3.8, 0.0, 1.0)
    col = hex_rgb("#4d6636") * (0.82 + 0.34 * n[:, :, None])
    col = col * (1.0 - veins[:, :, None] * 0.25) + hex_rgb("#7c965c") * (veins[:, :, None] * 0.30)
    col = col * (1.0 - rim_tint[:, :, None] * 0.35) + hex_rgb("#54432a") * (rim_tint[:, :, None] * 0.35)
    h = np.clip(0.48 + veins * 0.28 + n * 0.14 - rim_tint * 0.08, 0.0, 1.0)
    rough = np.clip(0.32 + (1.0 - n) * 0.20 + veins * 0.12, 0.24, 0.65)
    save_pbr_rgb("lily_pad", np.clip(col, 0, 255).astype(np.uint8), h, rough, nrm_strength=3.4, tile=False)


def gen_cattail_velvet():
    s = 256
    n = tileable_fbm(s, 14, octaves=4, seed=461)
    c0, c1 = hex_rgb("#2c1508"), hex_rgb("#693716")
    col = c0 + (c1 - c0) * n[:, :, None]
    rough = np.clip(0.88 + n * 0.10, 0.80, 0.99)
    save_pbr_rgb("cattail_velvet", np.clip(col, 0, 255).astype(np.uint8), n, rough, nrm_strength=5.2)


# ---------------------------------------------------------------------------
# Alpha-Masked Botanical Foliage Atlases (1024x1024)
# ---------------------------------------------------------------------------

def gen_foliage_palm_frond():
    """737.BMP: Lush tropical pinnate palm frond (stem bottom V=0 -> tip V=1)."""
    rng = np.random.default_rng(501)
    s = 1024
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    h_img = Image.new("L", (s, s), 0)
    h_draw = ImageDraw.Draw(h_img)

    # Central tapering rachis spine from bottom (512, 995) to tip (512, 48)
    spine_pts = []
    for i in range(24):
        t = i / 23.0
        px = 512 + math.sin(t * 1.9) * 14.0
        py = 995 - t * 945
        spine_pts.append((px, py))

    # Draw 32 opposing pairs of long graceful pointed palm leaflets
    c_d = hex_rgb("#234717")
    c_m = hex_rgb("#426e26")
    c_l = hex_rgb("#699438")
    n_pairs = 30
    for k in range(n_pairs):
        u = 0.06 + 0.90 * (k / (n_pairs - 1))
        fidx = u * (len(spine_pts) - 1)
        idx = min(len(spine_pts) - 2, int(fidx))
        lt = fidx - idx
        sx = spine_pts[idx][0] + (spine_pts[idx + 1][0] - spine_pts[idx][0]) * lt
        sy = spine_pts[idx][1] + (spine_pts[idx + 1][1] - spine_pts[idx][1]) * lt
        envelope = math.sin(u * math.pi) ** 0.58 * (1.0 - 0.14 * u)
        llen = 440.0 * envelope
        if llen < 45:
            continue
        lw = 24.0 * (0.65 + 0.35 * envelope)
        for side in (-1, 1):
            ang = -math.pi * 0.5 + side * (1.28 - 0.55 * u) + rng.uniform(-0.04, 0.04)
            ca, sa = math.cos(ang), math.sin(ang)
            pts_u, pts_l = [], []
            for j in range(10):
                tv = j / 9.0
                droop = tv * tv * 36.0
                w_here = lw * (math.sin(tv * math.pi) ** 0.65) * (1.0 - 0.25 * tv)
                cx = sx + ca * (tv * llen)
                cy = sy + sa * (tv * llen) + droop
                nx, ny = -sa, ca
                pts_u.append((cx + nx * w_here, cy + ny * w_here))
                pts_l.append((cx - nx * w_here, cy - ny * w_here))
            poly = pts_u + list(reversed(pts_l))
            col = clamp_rgb((c_d if rng.random() < 0.35 else c_m) * rng.uniform(0.86, 1.18))
            draw.polygon(poly, fill=(*col, 255))
            h_draw.polygon(poly, fill=int(rng.integers(145, 198)))
            # Crisp central ridge highlight
            mid_pts = [((u_p[0] + l_p[0]) * 0.5, (u_p[1] + l_p[1]) * 0.5) for u_p, l_p in zip(pts_u, pts_l)]
            hi = clamp_rgb(c_l * rng.uniform(0.90, 1.12))
            draw.line(mid_pts, fill=(*hi, 255), width=max(2, int(lw * 0.22)))
            h_draw.line(mid_pts, fill=218, width=max(2, int(lw * 0.22)))

    # Draw central woody olive rachis on top
    stem_col = clamp_rgb(hex_rgb("#5a6e2c"))
    for i in range(len(spine_pts) - 1):
        t = i / (len(spine_pts) - 1)
        w = max(3, int(22 * (1.0 - 0.78 * t)))
        draw.line([spine_pts[i], spine_pts[i + 1]], fill=(*stem_col, 255), width=w)
        h_draw.line([spine_pts[i], spine_pts[i + 1]], fill=235, width=w)

    save_foliage_rgba("foliage_palm_frond", img, np.array(h_img, dtype=np.float32) / 255.0, rough_base=0.52, rough_var=0.14, nrm_strength=3.0)


def _draw_leaf(draw, h_draw, x, y, ang, length, width, col_d, col_l, col_v, hv):
    ca, sa = math.cos(ang), math.sin(ang)
    pts = []
    for i in range(10):
        t = i / 9.0
        pr = math.sin(t * math.pi) ** 0.8 * (1.0 - 0.15 * t)
        lx, ly = t * length, pr * width * 0.5
        pts.append((x + lx * ca - ly * sa, y + lx * sa + ly * ca))
    for i in range(8, 0, -1):
        t = i / 9.0
        pr = math.sin(t * math.pi) ** 0.8 * (1.0 - 0.15 * t)
        lx, ly = t * length, -pr * width * 0.5
        pts.append((x + lx * ca - ly * sa, y + lx * sa + ly * ca))
    draw.polygon(pts, fill=(*clamp_rgb(col_d), 255))
    h_draw.polygon(pts, fill=hv)
    hi_pts = []
    for i in range(10):
        t = i / 9.0
        pr = math.sin(t * math.pi) ** 0.8 * (1.0 - 0.15 * t)
        lx, ly = t * length * 0.82 + length * 0.08, pr * width * 0.30
        hi_pts.append((x + lx * ca - ly * sa, y + lx * sa + ly * ca))
    for i in range(8, 0, -1):
        t = i / 9.0
        pr = math.sin(t * math.pi) ** 0.8 * (1.0 - 0.15 * t)
        lx, ly = t * length * 0.82 + length * 0.08, -pr * width * 0.30
        hi_pts.append((x + lx * ca - ly * sa, y + lx * sa + ly * ca))
    draw.polygon(hi_pts, fill=(*clamp_rgb(col_l), 255))
    tip = (x + ca * length * 0.86, y + sa * length * 0.86)
    draw.line([(x, y), tip], fill=(*clamp_rgb(col_v), 255), width=max(2, int(width * 0.08)))
    h_draw.line([(x, y), tip], fill=min(255, hv + 30), width=max(2, int(width * 0.08)))


def gen_foliage_bush_spray(name, c_twig, c_dark, c_light, c_vein, seed, dense=False):
    rng = np.random.default_rng(seed)
    s = 1024
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    h_img = Image.new("L", (s, s), 0)
    h_draw = ImageDraw.Draw(h_img)

    twig = clamp_rgb(hex_rgb(c_twig))
    branches = [
        [(512, 980), (508, 720), (512, 460), (506, 175)],
        [(510, 790), (345, 650), (195, 515)],
        [(510, 760), (685, 635), (835, 500)],
        [(512, 570), (330, 420), (205, 270)],
        [(512, 550), (695, 405), (825, 255)],
        [(510, 390), (380, 225)],
        [(510, 380), (645, 215)],
    ]
    for b in branches:
        for i in range(len(b) - 1):
            draw.line([b[i], b[i + 1]], fill=(*twig, 255), width=12 - i * 3)
            h_draw.line([b[i], b[i + 1]], fill=125, width=12 - i * 3)

    cd_b, cl_b, cv_b = hex_rgb(c_dark), hex_rgb(c_light), hex_rgb(c_vein)
    per_node = 8 if dense else 6
    for b in branches:
        for i in range(1, len(b)):
            ax, ay = b[i]
            for _k in range(per_node):
                ang = rng.uniform(0, 2.0 * math.pi)
                ox = ax + rng.uniform(-55, 55)
                oy = ay + rng.uniform(-55, 55)
                llen = rng.uniform(95, 165) if dense else rng.uniform(90, 150)
                lw = llen * rng.uniform(0.46, 0.62)
                _draw_leaf(
                    draw, h_draw, ox, oy, ang, llen, lw,
                    cd_b * rng.uniform(0.80, 1.18),
                    cl_b * rng.uniform(0.84, 1.20),
                    cv_b, int(rng.integers(140, 212)),
                )
    save_foliage_rgba(name, img, np.array(h_img, dtype=np.float32) / 255.0, rough_base=0.58, rough_var=0.14, nrm_strength=2.9)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"Generating foliage & masonry PBR textures into: {OUT_DIR}")
    gen_palm_bark()
    gen_brick_planter()
    gen_mushroom_red_spotted()
    gen_mushroom_red_amanita()
    gen_mushroom_brown()
    gen_lily_pad()
    gen_cattail_velvet()
    gen_foliage_palm_frond()
    # 740.BMP sage-teal to lime rounded bush
    gen_foliage_bush_spray("foliage_bush_round", "#3d4224", "#2c4c29", "#72943a", "#92b352", seed=511, dense=True)
    # 652/653.BMP deep forest-green boxwood hedge
    gen_foliage_bush_spray("foliage_hedge_dark", "#26301b", "#143612", "#3a6e24", "#558f38", seed=521, dense=True)
    print("Done generating all foliage textures.")


if __name__ == "__main__":
    main()
