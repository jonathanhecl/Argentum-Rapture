"""Generate seamless bark PBR maps and high-res alpha-masked botanical foliage atlases
for the 10 Argentum-Rapture tree species.

Outputs to: assets/textures/trees/
- 5 seamless tileable bark PBR sets (512x512): _albedo.png, _normal.png, _roughness.png
- 10 species botanical foliage PBR sets (1024x1024 RGBA _albedo.png, RGB _normal.png, L _roughness.png)
- 1 ivy vine PBR set (512x512 RGBA _albedo.png, RGB _normal.png, L _roughness.png)

Every RGBA foliage albedo receives iterative RGB edge dilation into A=0 pixels while
preserving original alpha, preventing mipmap halos in Blender and Godot.
"""

import math
import os
import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures", "trees")


def ensure_dir():
    os.makedirs(OUT_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Noise & PBR Helpers
# ---------------------------------------------------------------------------

def tileable_fbm(size, freq_x, freq_y, octaves=4, seed=0):
    """Generate seamless periodic 2D fBm noise in [0, 1]."""
    rng = np.random.default_rng(seed)
    y = np.linspace(0.0, 2.0 * math.pi, size, endpoint=False)
    x = np.linspace(0.0, 2.0 * math.pi, size, endpoint=False)
    xx, yy = np.meshgrid(x, y)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    fx, fy = int(freq_x), int(freq_y)
    for _ in range(octaves):
        layer = np.zeros((size, size), dtype=np.float32)
        for _k in range(3):
            px = rng.uniform(0.0, 2.0 * math.pi)
            py = rng.uniform(0.0, 2.0 * math.pi)
            layer += np.sin(xx * fx + px) * np.cos(yy * fy + py)
            layer += np.cos(xx * fx * 1.0 - yy * fy + px * 0.7) * 0.5
        # Add fine tiled hash value noise
        gx = max(2, fx)
        gy = max(2, fy)
        grid = rng.standard_normal((gy, gx)).astype(np.float32)
        ix = (np.arange(size) * gx / size)
        iy = (np.arange(size) * gy / size)
        ix0 = np.floor(ix).astype(np.int32) % gx
        ix1 = (ix0 + 1) % gx
        tx = (ix - np.floor(ix)).astype(np.float32)
        tx = tx * tx * (3.0 - 2.0 * tx)
        iy0 = np.floor(iy).astype(np.int32) % gy
        iy1 = (iy0 + 1) % gy
        ty = (iy - np.floor(iy)).astype(np.float32)
        ty = ty * ty * (3.0 - 2.0 * ty)
        c00 = grid[np.ix_(iy0, ix0)]
        c10 = grid[np.ix_(iy0, ix1)]
        c01 = grid[np.ix_(iy1, ix0)]
        c11 = grid[np.ix_(iy1, ix1)]
        vnoise = (c00 * (1.0 - tx) + c10 * tx) * (1.0 - ty[:, None]) + (
            c01 * (1.0 - tx) + c11 * tx
        ) * ty[:, None]
        acc += (layer * 0.14 + vnoise * 0.85) * amp
        norm += amp
        amp *= 0.52
        fx *= 2
        fy *= 2
    acc = acc / max(norm, 1e-6)
    mn, mx = float(acc.min()), float(acc.max())
    return (acc - mn) / max(mx - mn, 1e-6)


def height_to_normal(height, strength=3.0, tile=False):
    """Convert float heightmap [0, 1] to OpenGL tangent-space normal map uint8 RGB."""
    h = height.astype(np.float32)
    if tile:
        dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * strength
        dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5 * strength
    else:
        dx = np.zeros_like(h)
        dy = np.zeros_like(h)
        dx[:, 1:-1] = (h[:, 2:] - h[:, :-2]) * 0.5 * strength
        dy[1:-1, :] = (h[2:, :] - h[:-2, :]) * 0.5 * strength
    # OpenGL convention: +X right, +Y up (flip image Y), +Z out
    nx = -dx
    ny = dy
    nz = np.ones_like(h)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        (nx * inv_len * 0.5 + 0.5) * 255.0,
        (ny * inv_len * 0.5 + 0.5) * 255.0,
        (nz * inv_len * 0.5 + 0.5) * 255.0,
    ], axis=-1)
    return np.clip(rgb, 0, 255).astype(np.uint8)


def dilate_rgb_into_transparent(rgba, iterations=20, alpha_thresh=16):
    """Bleed opaque RGB pixels outward into A=0 pixels while preserving exact alpha."""
    out = rgba.copy().astype(np.float32)
    alpha_orig = rgba[:, :, 3].copy()
    valid = (alpha_orig > alpha_thresh).astype(np.float32)
    rgb = out[:, :, :3] * valid[:, :, None]

    for _ in range(iterations):
        # Fast 3x3 weighted sum via np.roll with edge-safe mask accumulation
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
        fill_mask = (valid == 0.0) & (sum_w > 0.0)
        if not np.any(fill_mask):
            break
        inv = np.where(fill_mask, 1.0 / np.maximum(sum_w, 1e-6), 0.0)
        rgb[fill_mask] = sum_rgb[fill_mask] * inv[fill_mask, None]
        valid[fill_mask] = 1.0

    # For any remaining untouched transparent pixels, fill with mean opaque color
    opaque_px = alpha_orig > alpha_thresh
    if np.any(opaque_px):
        mean_col = rgb[opaque_px].mean(axis=0)
        empty = valid == 0.0
        if np.any(empty):
            rgb[empty] = mean_col

    result = np.zeros_like(rgba)
    result[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    result[:, :, 3] = alpha_orig
    return result


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32)


def clamp_rgb(col):
    return tuple(int(max(0, min(255, round(c)))) for c in col)


def save_foliage_set(name, albedo_img, height_arr, rough_base=0.64, rough_var=0.14, normal_strength=2.6):
    rgba = np.array(albedo_img, dtype=np.uint8)
    # Slightly sharpen alpha silhouette edge to keep leaves crisp under alpha-cutoff 0.45
    rgba = dilate_rgb_into_transparent(rgba, iterations=22, alpha_thresh=20)
    Image.fromarray(rgba, mode="RGBA").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))

    h = height_arr.astype(np.float32)
    nrm = height_to_normal(h, strength=normal_strength, tile=False)
    Image.fromarray(nrm, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_normal.png"))

    rng = np.random.default_rng(abs(hash(name)) % (2**31))
    micro = rng.uniform(-0.04, 0.04, size=h.shape).astype(np.float32)
    rough = np.clip(rough_base + (1.0 - np.clip(h, 0.0, 1.0)) * rough_var + micro, 0.35, 0.98)
    Image.fromarray((rough * 255.0).astype(np.uint8), mode="L").save(
        os.path.join(OUT_DIR, f"{name}_roughness.png")
    )
    opaque_frac = float((rgba[:, :, 3] >= 115).mean()) * 100.0
    print(f"  [foliage] {name}: {rgba.shape[1]}x{rgba.shape[0]}, opaque={opaque_frac:.1f}%")


# ---------------------------------------------------------------------------
# Bark Generators (512x512 seamless PBR)
# ---------------------------------------------------------------------------

def generate_bark(name, c_dark, c_mid, c_light, furrow_freq=10, ridge_sharp=1.5, rough_range=(0.80, 0.96), seed=1):
    size = 512
    n_coarse = tileable_fbm(size, furrow_freq, 3, octaves=4, seed=seed)
    n_fine = tileable_fbm(size, furrow_freq * 2, 6, octaves=4, seed=seed + 101)
    n_warp = tileable_fbm(size, 4, 4, octaves=3, seed=seed + 202)
    n_speck = tileable_fbm(size, 18, 12, octaves=3, seed=seed + 303)

    # Vertical furrowed bark plates with slight domain warp
    x = np.linspace(0.0, 2.0 * math.pi, size, endpoint=False)
    y = np.linspace(0.0, 2.0 * math.pi, size, endpoint=False)
    xx, yy = np.meshgrid(x, y)
    stripes = 0.5 + 0.5 * np.sin(xx * furrow_freq + n_warp * 5.2 + n_coarse * 2.1)
    stripes = np.power(np.clip(stripes, 0.0, 1.0), ridge_sharp)

    # Cross cracks (subtle horizontal breaks)
    cracks = 0.5 + 0.5 * np.sin(yy * 7.0 + n_fine * 4.5)
    cracks = np.power(np.clip(cracks, 0.0, 1.0), 0.35)

    h = np.clip(stripes * 0.58 + n_coarse * 0.24 + n_fine * 0.18, 0.0, 1.0)
    h = np.clip(h * (0.78 + 0.22 * cracks), 0.0, 1.0)

    cd, cm, cl = hex_rgb(c_dark), hex_rgb(c_mid), hex_rgb(c_light)
    t = h[:, :, None]
    col = np.where(
        t < 0.45,
        cd + (cm - cd) * (t / 0.45),
        cm + (cl - cm) * ((t - 0.45) / 0.55),
    )
    # Subtle moss/lichen speck variation
    col *= (0.86 + 0.26 * n_speck[:, :, None])
    col = np.clip(col, 0, 255).astype(np.uint8)

    nrm = height_to_normal(h, strength=5.5, tile=True)
    r_lo, r_hi = rough_range
    rough = np.clip(r_hi - h * (r_hi - r_lo) + (n_speck - 0.5) * 0.08, 0.65, 0.99)

    Image.fromarray(col, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_albedo.png"))
    Image.fromarray(nrm, mode="RGB").save(os.path.join(OUT_DIR, f"{name}_normal.png"))
    Image.fromarray((rough * 255.0).astype(np.uint8), mode="L").save(
        os.path.join(OUT_DIR, f"{name}_roughness.png")
    )
    print(f"  [bark] {name}: {size}x{size}")


def generate_all_barks():
    generate_bark("bark_dark_red", "#231410", "#42271e", "#60392c", furrow_freq=10, ridge_sharp=1.55, seed=11)
    generate_bark("bark_warm_brown", "#3d2817", "#6b4929", "#91663c", furrow_freq=9, ridge_sharp=1.35, seed=22)
    generate_bark("bark_russet", "#4a1f09", "#8c3f12", "#bd5c1d", furrow_freq=11, ridge_sharp=1.45, seed=33)
    generate_bark("bark_winter_grey", "#242221", "#45403d", "#6a645e", furrow_freq=12, ridge_sharp=1.65, seed=44)
    generate_bark("bark_olive_willow", "#302d16", "#5a552a", "#7e773e", furrow_freq=10, ridge_sharp=1.40, seed=55)


# ---------------------------------------------------------------------------
# Botanical Drawing Primitives (with synchronized Heightfield)
# ---------------------------------------------------------------------------

class BotanicalCanvas:
    """Renders anti-aliased RGBA leaf sprites plus matching heightfield for normal maps."""

    def __init__(self, size=1024, ss=1):
        self.size = size
        self.ss = ss
        self.w = size * ss
        self.img = Image.new("RGBA", (self.w, self.w), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.img)
        self.h_img = Image.new("L", (self.w, self.w), 0)
        self.h_draw = ImageDraw.Draw(self.h_img)

    def poly(self, pts, color, h_val=160, outline=None, width=1):
        spts = [(x * self.ss, y * self.ss) for (x, y) in pts]
        self.draw.polygon(spts, fill=(*clamp_rgb(color), 255), outline=outline)
        self.h_draw.polygon(spts, fill=int(max(0, min(255, h_val))))

    def line(self, p0, p1, color, width=3, h_val=190):
        sp0 = (p0[0] * self.ss, p0[1] * self.ss)
        sp1 = (p1[0] * self.ss, p1[1] * self.ss)
        w = max(1, int(round(width * self.ss)))
        self.draw.line([sp0, sp1], fill=(*clamp_rgb(color), 255), width=w)
        self.h_draw.line([sp0, sp1], fill=int(max(0, min(255, h_val))), width=w)

    def branch_curve(self, pts, color, w_start=8, w_end=2, h_val=135):
        n = len(pts) - 1
        for i in range(n):
            t = i / max(1, n)
            w = w_start + (w_end - w_start) * t
            self.line(pts[i], pts[i + 1], color, width=w, h_val=h_val)

    def ellipse(self, cx, cy, rx, ry, angle_rad, color, h_val=170, steps=12):
        ca, sa = math.cos(angle_rad), math.sin(angle_rad)
        pts = []
        for i in range(steps):
            a = 2.0 * math.pi * i / steps
            lx = math.cos(a) * rx
            ly = math.sin(a) * ry
            pts.append((cx + lx * ca - ly * sa, cy + lx * sa + ly * ca))
        self.poly(pts, color, h_val=h_val)

    def finalize(self):
        if self.ss > 1:
            img = self.img.resize((self.size, self.size), Image.Resampling.LANCZOS)
            h_img = self.h_img.resize((self.size, self.size), Image.Resampling.BILINEAR)
        else:
            img = self.img
            h_img = self.h_img
        h_arr = np.array(h_img, dtype=np.float32) / 255.0
        return img, h_arr


def _rot_pts(pts, cx, cy, angle_rad, scale=1.0):
    ca, sa = math.cos(angle_rad), math.sin(angle_rad)
    return [
        (cx + (px * ca - py * sa) * scale, cy + (px * sa + py * ca) * scale)
        for (px, py) in pts
    ]


def _draw_ovate_leaf(cv, x, y, angle, length, width, col_base, col_tip, col_vein, serrate=0.0, h_base=155, rng=None):
    """Draw a botanical ovate/pointed leaf pointing along `angle` from stem base (x, y)."""
    steps = 14
    pts = []
    # Local space: leaf base at (0, 0), tip at (length, 0)
    for i in range(steps):
        t = i / (steps - 1)
        profile = math.sin(t * math.pi) ** 0.85 * (1.0 - 0.18 * t)
        if serrate > 0.0 and 0.12 < t < 0.92:
            tooth = serrate * (1.0 if i % 2 == 0 else -0.55)
            profile *= (1.0 + tooth)
        pts.append((t * length, profile * width * 0.5))
    for i in range(steps - 2, 0, -1):
        t = i / (steps - 1)
        profile = math.sin(t * math.pi) ** 0.85 * (1.0 - 0.18 * t)
        if serrate > 0.0 and 0.12 < t < 0.92:
            tooth = serrate * (1.0 if i % 2 == 0 else -0.55)
            profile *= (1.0 + tooth)
        pts.append((t * length, -profile * width * 0.5))

    world_pts = _rot_pts(pts, x, y, angle)
    # Dark outer edge / main blade
    cv.poly(world_pts, col_base, h_val=h_base)
    # Lighter upper-mid highlight polygon
    hi_pts = _rot_pts(
        [(px * 0.82 + length * 0.08, py * 0.62) for (px, py) in pts],
        x, y, angle,
    )
    cv.poly(hi_pts, col_tip, h_val=min(255, h_base + 32))
    # Central midrib vein
    tip = _rot_pts([(length * 0.88, 0.0)], x, y, angle)[0]
    cv.line((x, y), tip, col_vein, width=max(1.2, width * 0.07), h_val=min(255, h_base + 48))


def _draw_lobed_oak_leaf(cv, x, y, angle, length, width, col_dark, col_light, col_vein, h_base=160):
    """Draw a rounded 5-7 lobed broadleaf/chestnut/oak leaf."""
    # Outline in local space: base (0,0), tip (length,0)
    upper = [
        (0.05, 0.04), (0.14, 0.28), (0.24, 0.17), (0.34, 0.44),
        (0.46, 0.24), (0.58, 0.48), (0.71, 0.25), (0.83, 0.34),
        (0.92, 0.14), (1.00, 0.00),
    ]
    lower = [(u, -v) for (u, v) in reversed(upper[:-1])]
    pts = [(u * length, v * width) for (u, v) in upper + lower]
    cv.poly(_rot_pts(pts, x, y, angle), col_dark, h_val=h_base)
    hi = [(u * length * 0.84 + length * 0.08, v * width * 0.66) for (u, v) in upper + lower]
    cv.poly(_rot_pts(hi, x, y, angle), col_light, h_val=min(255, h_base + 28))
    tip = _rot_pts([(length * 0.88, 0.0)], x, y, angle)[0]
    cv.line((x, y), tip, col_vein, width=max(1.4, width * 0.06), h_val=min(255, h_base + 46))


def _draw_maple_leaf(cv, x, y, angle, size, col_dark, col_mid, col_light, col_vein, h_base=170):
    """Draw an unmistakable sharp 5-lobed palmate maple leaf."""
    # Local space: petiole base (0, 0), palm center around (0.28, 0), central tip at (1.0, 0)
    half_pts = [
        (0.14, 0.06),
        (0.05, 0.22),
        (0.16, 0.28),
        (0.14, 0.46),
        (0.28, 0.40),
        (0.32, 0.56),   # Lower side lobe tip
        (0.41, 0.37),
        (0.50, 0.42),
        (0.56, 0.62),   # Mid-upper side lobe tip
        (0.60, 0.34),
        (0.71, 0.32),
        (0.84, 0.48),   # Upper flanking shoulder? Actually classic maple has 5 sharp main lobes:
    ]
    # Cleaner, iconic 5-lobe palmate silhouette (base (0,0) -> tip (1,0))
    lobe_profile = [
        (0.10, 0.05),
        (0.02, 0.24),
        (0.18, 0.20),
        (0.24, 0.48),   # Bottom-most lobe tip
        (0.34, 0.28),
        (0.46, 0.32),
        (0.58, 0.62),   # Main lateral lobe tip
        (0.56, 0.34),
        (0.66, 0.30),
        (0.68, 0.22),
        (0.78, 0.28),   # Tooth on central lobe
        (0.86, 0.14),
        (1.00, 0.00),   # Central apex tip
    ]
    lower = [(u, -v) for (u, v) in reversed(lobe_profile[:-1])]
    pts = [(u * size, v * size) for (u, v) in lobe_profile + lower]
    cv.poly(_rot_pts(pts, x, y, angle), col_dark, h_val=h_base)

    inner = [(0.16 * size + (u - 0.16) * size * 0.78, v * size * 0.76) for (u, v) in lobe_profile + lower]
    cv.poly(_rot_pts(inner, x, y, angle), col_mid, h_val=min(255, h_base + 24))

    # Highlight on upper-left half
    top_hi = [(0.18 * size + (u - 0.18) * size * 0.65, v * size * 0.56) for (u, v) in lobe_profile] + [(0.24 * size, 0.0)]
    cv.poly(_rot_pts(top_hi, x, y, angle), col_light, h_val=min(255, h_base + 42))

    # 5 radiating palmate veins from center
    center = _rot_pts([(0.22 * size, 0.0)], x, y, angle)[0]
    cv.line((x - math.cos(angle) * size * 0.12, y - math.sin(angle) * size * 0.12), center, col_vein, width=max(1.8, size * 0.025), h_val=215)
    for tip_u, tip_v in ((0.92, 0.0), (0.55, 0.54), (0.55, -0.54), (0.24, 0.41), (0.24, -0.41)):
        tp = _rot_pts([(tip_u * size, tip_v * size)], x, y, angle)[0]
        cv.line(center, tp, col_vein, width=max(1.3, size * 0.017), h_val=222)


def _draw_poplar_diamond_leaf(cv, x, y, angle, size, col_dark, col_light, col_vein, h_base=165):
    """Draw a crisp heart/diamond/deltoid trembling poplar/aspen leaf."""
    # Base (0,0), wide rounded-angled shoulders around u=0.35, crisp tip at (1.0, 0)
    upper = [
        (0.04, 0.04), (0.14, 0.24), (0.30, 0.46), (0.44, 0.44),
        (0.58, 0.34), (0.76, 0.20), (0.90, 0.08), (1.00, 0.00),
    ]
    lower = [(u, -v) for (u, v) in reversed(upper[:-1])]
    pts = [(u * size, v * size) for (u, v) in upper + lower]
    cv.poly(_rot_pts(pts, x, y, angle), col_dark, h_val=h_base)
    hi = [(0.10 * size + (u - 0.10) * size * 0.78, v * size * 0.68) for (u, v) in upper + lower]
    cv.poly(_rot_pts(hi, x, y, angle), col_light, h_val=min(255, h_base + 30))
    p0 = (x - math.cos(angle) * size * 0.18, y - math.sin(angle) * size * 0.18)
    p1 = _rot_pts([(0.88 * size, 0.0)], x, y, angle)[0]
    cv.line(p0, p1, col_vein, width=max(1.2, size * 0.025), h_val=215)


def _draw_ivy_leaf(cv, x, y, angle, size, col_dark, col_light, col_vein, h_base=168):
    """Draw a crisp 3-lobed trailing ivy leaf."""
    upper = [
        (0.02, 0.06), (0.12, 0.30), (0.30, 0.46), (0.38, 0.28),
        (0.54, 0.34), (0.74, 0.20), (1.00, 0.00),
    ]
    lower = [(u, -v) for (u, v) in reversed(upper[:-1])]
    pts = [(u * size, v * size) for (u, v) in upper + lower]
    cv.poly(_rot_pts(pts, x, y, angle), col_dark, h_val=h_base)
    hi = [(0.10 * size + (u - 0.10) * size * 0.76, v * size * 0.68) for (u, v) in upper + lower]
    cv.poly(_rot_pts(hi, x, y, angle), col_light, h_val=min(255, h_base + 28))
    c = _rot_pts([(0.16 * size, 0.0)], x, y, angle)[0]
    for tu, tv in ((0.88, 0.0), (0.32, 0.38), (0.32, -0.38)):
        tp = _rot_pts([(tu * size, tv * size)], x, y, angle)[0]
        cv.line(c, tp, col_vein, width=max(1.0, size * 0.022), h_val=210)


def _vary(col, rng, amt=0.14):
    f = rng.uniform(1.0 - amt, 1.0 + amt)
    shift = rng.uniform(-10, 10, size=3)
    return np.clip(col * f + shift, 0, 255)


# ---------------------------------------------------------------------------
# Species Foliage Atlas Generators (1024x1024; stem base at bottom V=0 or top V=1)
# Note: PIL y=0 is TOP of image (UV V=1.0), y=size is BOTTOM (UV V=0.0).
# ---------------------------------------------------------------------------

def gen_foliage_broadleaf_dense():
    """Ref #1: Dense dark teal-green lobed oak/chestnut leaf clusters on reddish-brown twigs."""
    rng = np.random.default_rng(1001)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#492920")
    # Stem enters from bottom-center (512, 980) and fans outward
    branches = [
        [(512, 975), (508, 760), (502, 520), (496, 260)],
        [(508, 740), (360, 620), (220, 500), (140, 390)],
        [(508, 720), (675, 610), (805, 490), (890, 375)],
        [(504, 570), (350, 420), (255, 250)],
        [(504, 550), (665, 405), (765, 240)],
        [(500, 410), (410, 270), (355, 160)],
        [(500, 400), (605, 260), (670, 155)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=14, w_end=5, h_val=130)

    c_d = hex_rgb("#1c3f32")
    c_l = hex_rgb("#3f7359")
    c_v = hex_rgb("#5d9174")
    # Dense rosette clusters around every branch node & tip
    anchors = []
    for b in branches:
        for i in range(1, len(b)):
            anchors.append(b[i])
            if i < len(b) - 1:
                anchors.append(((b[i][0] + b[i + 1][0]) * 0.5, (b[i][1] + b[i + 1][1]) * 0.5))
    # Fill rosettes with lobed broadleaf leaves
    for (ax, ay) in anchors:
        n_leaves = rng.integers(5, 9)
        base_ang = rng.uniform(0, 2.0 * math.pi)
        for k in range(n_leaves):
            ang = base_ang + (2.0 * math.pi * k / n_leaves) + rng.uniform(-0.28, 0.28)
            length = rng.uniform(95, 148)
            width = length * rng.uniform(0.56, 0.68)
            cd = _vary(c_d, rng, 0.18)
            cl = _vary(c_l, rng, 0.18)
            hv = int(rng.integers(140, 200))
            ox = ax + rng.uniform(-22, 22)
            oy = ay + rng.uniform(-22, 22)
            _draw_lobed_oak_leaf(cv, ox, oy, ang, length, width, cd, cl, c_v, h_base=hv)

    img, h = cv.finalize()
    save_foliage_set("foliage_broadleaf_dense", img, h, rough_base=0.60, rough_var=0.14, normal_strength=3.0)


def gen_foliage_autumn_gold():
    """Ref #2: Airy golden-ochre / mustard-amber autumn birch/poplar twig spray."""
    rng = np.random.default_rng(1002)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#6f4c26")
    branches = [
        [(512, 985), (506, 720), (518, 460), (504, 150)],
        [(508, 790), (350, 660), (205, 575)],
        [(508, 760), (695, 650), (835, 560)],
        [(512, 600), (320, 450), (175, 310)],
        [(512, 570), (700, 430), (855, 295)],
        [(515, 420), (370, 270), (295, 155)],
        [(515, 395), (655, 255), (735, 145)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=11, w_end=3, h_val=125)

    c_d = hex_rgb("#7e5c1b")
    c_l = hex_rgb("#c9a233")
    c_v = hex_rgb("#e0be52")
    # Scatter many crisp small golden leaves with airy gaps
    for b in branches:
        for i in range(len(b) - 1):
            p0, p1 = b[i], b[i + 1]
            steps = 7
            for s in range(steps):
                t = (s + rng.uniform(0.0, 0.8)) / steps
                px = p0[0] + (p1[0] - p0[0]) * t + rng.uniform(-75, 75)
                py = p0[1] + (p1[1] - p0[1]) * t + rng.uniform(-65, 65)
                if not (65 < px < 960 and 55 < py < 950):
                    continue
                ang = rng.uniform(0, 2.0 * math.pi)
                length = rng.uniform(42, 74)
                width = length * rng.uniform(0.46, 0.62)
                cv.line(
                    (px - math.cos(ang) * 14, py - math.sin(ang) * 14),
                    (px, py), twig, width=2.2, h_val=120,
                )
                _draw_ovate_leaf(
                    cv, px, py, ang, length, width,
                    _vary(c_d, rng, 0.22), _vary(c_l, rng, 0.20), c_v,
                    serrate=0.06, h_base=int(rng.integers(145, 200)),
                )
    # Extra clustered highlights near center-upper crown
    for _ in range(95):
        r = math.sqrt(rng.uniform(0.0, 1.0)) * 390
        th = rng.uniform(0, 2.0 * math.pi)
        px = 512 + math.cos(th) * r * 1.05
        py = 460 + math.sin(th) * r * 0.92
        if not (60 < px < 964 and 55 < py < 900):
            continue
        ang = rng.uniform(0, 2.0 * math.pi)
        length = rng.uniform(36, 62)
        _draw_ovate_leaf(
            cv, px, py, ang, length, length * 0.54,
            _vary(c_d, rng, 0.22), _vary(c_l, rng, 0.20), c_v,
            serrate=0.05, h_base=int(rng.integers(155, 210)),
        )

    img, h = cv.finalize()
    save_foliage_set("foliage_autumn_gold", img, h, rough_base=0.66, rough_var=0.14, normal_strength=2.4)


def gen_foliage_sapling_green():
    """Ref #3: Graceful serrated pointed medium-green ash/elm leaf sprays."""
    rng = np.random.default_rng(1003)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#5a442c")
    branches = [
        [(512, 985), (508, 710), (505, 420), (512, 110)],
        [(508, 780), (340, 620), (165, 515)],
        [(508, 740), (685, 600), (860, 495)],
        [(506, 560), (315, 410), (185, 285)],
        [(506, 535), (695, 395), (835, 270)],
        [(508, 360), (370, 225)],
        [(508, 345), (650, 215)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=12, w_end=3, h_val=130)

    c_d = hex_rgb("#265219")
    c_l = hex_rgb("#578d35")
    c_v = hex_rgb("#78b04d")
    for b in branches:
        for i in range(len(b) - 1):
            p0, p1 = b[i], b[i + 1]
            dx, dy = p1[0] - p0[0], p1[1] - p0[1]
            base_ang = math.atan2(dy, dx)
            seg_len = math.hypot(dx, dy)
            n_pairs = max(3, int(seg_len / 52))
            for s in range(n_pairs):
                t = (s + 0.35) / n_pairs
                px = p0[0] + dx * t
                py = p0[1] + dy * t
                for side in (-1, 1):
                    ang = base_ang + side * rng.uniform(0.55, 1.05)
                    length = rng.uniform(86, 138) * (1.0 - 0.16 * (i / max(1, len(b))))
                    width = length * rng.uniform(0.36, 0.46)
                    _draw_ovate_leaf(
                        cv, px, py, ang, length, width,
                        _vary(c_d, rng, 0.18), _vary(c_l, rng, 0.18), c_v,
                        serrate=0.14, h_base=int(rng.integers(148, 200)),
                    )
        # Terminal leaflet pointing straight out of branch tip
        tx, ty = b[-1]
        ang = math.atan2(b[-1][1] - b[-2][1], b[-1][0] - b[-2][0])
        _draw_ovate_leaf(cv, tx, ty, ang, rng.uniform(88, 122), 40, c_d, c_l, c_v, serrate=0.14, h_base=190)

    img, h = cv.finalize()
    save_foliage_set("foliage_sapling_green", img, h, rough_base=0.58, rough_var=0.14, normal_strength=2.8)


def gen_foliage_willow_autumn():
    """Ref #4: Dense vertical hanging curtain of vibrant burnt-orange autumn willow fronds.
    UV TOP (y=0, V=1) is attachment point; fronds droop downward toward y=1024 (V=0).
    """
    rng = np.random.default_rng(1004)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#7c330b")
    c_d = hex_rgb("#8f2f08")
    c_m = hex_rgb("#c95310")
    c_l = hex_rgb("#eb7b1e")
    c_v = hex_rgb("#f79f40")

    # 7 lush parallel hanging whip curtains with arched dome top & tapered bottom ends
    xs = [120, 245, 375, 512, 650, 780, 902]
    y_starts = [215, 115, 52, 24, 58, 125, 225]
    lengths = [590, 760, 880, 935, 860, 740, 560]
    for idx, (x0, y0, flen) in enumerate(zip(xs, y_starts, lengths)):
        pts = []
        n_seg = 18
        sway_phase = rng.uniform(0, 6.28)
        for s in range(n_seg + 1):
            t = s / n_seg
            px = x0 + math.sin(t * 2.5 + sway_phase) * 18.0 + (t * t) * rng.uniform(-10, 10)
            py = y0 + t * flen
            pts.append((px, py))
        cv.branch_curve(pts, twig, w_start=7, w_end=2, h_val=135)

        for s in range(len(pts) - 1):
            t = s / max(1, len(pts) - 1)
            px, py = pts[s]
            # 2-3 drooping narrow willow leaves per segment on each side
            for _k in range(3):
                side = -1 if rng.random() < 0.5 else 1
                ang = math.pi * 0.5 + side * rng.uniform(0.18, 0.58)
                llen = rng.uniform(76, 130) * (1.0 - 0.30 * t)
                lw = llen * rng.uniform(0.18, 0.28)
                cd = _vary(c_d, rng, 0.16)
                cl = _vary(c_l if rng.random() < 0.6 else c_m, rng, 0.16)
                _draw_ovate_leaf(
                    cv, px + rng.uniform(-12, 12), py + rng.uniform(-8, 12),
                    ang, llen, lw, cd, cl, c_v, serrate=0.0,
                    h_base=int(rng.integers(145, 208)),
                )
        # Terminal hanging leaves
        tx, ty = pts[-1]
        for side in (-0.25, 0.0, 0.25):
            _draw_ovate_leaf(cv, tx, ty - 18, math.pi * 0.5 + side, 72, 16, c_d, c_l, c_v, h_base=185)

    img, h = cv.finalize()
    save_foliage_set("foliage_willow_autumn", img, h, rough_base=0.62, rough_var=0.14, normal_strength=2.8)


def gen_foliage_pine_snowy():
    """Ref #5: Dense boreal pine bough heavily frosted with silver-white snow over dark spruce."""
    rng = np.random.default_rng(1005)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#2e2926")
    # Main spine enters bottom-center (512, 980) -> tip (512, 65) with radiating conifer shoots
    spine = [(512, 975), (510, 740), (514, 490), (512, 260), (512, 85)]
    shoots = [spine]
    for y_start, spread_x, dy in (
        (880, 390, -145),
        (740, 420, -155),
        (600, 390, -150),
        (460, 330, -140),
        (320, 245, -125),
        (200, 145, -90),
    ):
        for side in (-1, 1):
            pts = [
                (512, y_start),
                (512 + side * spread_x * 0.55, y_start + dy * 0.48),
                (512 + side * spread_x, y_start + dy + rng.uniform(-18, 18)),
            ]
            shoots.append(pts)
            # Sub-shoots
            if spread_x > 220:
                mx, my = pts[1]
                shoots.append([(mx, my), (mx + side * 95, my - 115)])
                shoots.append([(mx, my), (mx + side * 125, my + 20)])

    for sh in shoots:
        cv.branch_curve(sh, twig, w_start=12, w_end=3, h_val=115)

    c_dark = hex_rgb("#2b3433")
    c_mid = hex_rgb("#687478")
    c_snow1 = hex_rgb("#b9c4cc")
    c_snow2 = hex_rgb("#eef4f8")

    # Pass 1: shadowed dark spruce needle fans underneath
    for sh in shoots:
        for i in range(len(sh) - 1):
            p0, p1 = sh[i], sh[i + 1]
            ang_b = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            steps = 18
            for s in range(steps):
                t = s / max(1, steps - 1)
                px = p0[0] + (p1[0] - p0[0]) * t
                py = p0[1] + (p1[1] - p0[1]) * t
                for side in (-1, 1):
                    for _k in range(2):
                        ang = ang_b + side * rng.uniform(0.35, 1.35)
                        nlen = rng.uniform(42, 86)
                        col = _vary(c_dark if rng.random() < 0.72 else c_mid, rng, 0.14)
                        cv.line((px, py), (px + math.cos(ang) * nlen, py + math.sin(ang) * nlen), col, width=rng.uniform(4.5, 8.0), h_val=135)

    # Pass 2: frosted silver-grey mid-layer needles
    for sh in shoots:
        for i in range(len(sh) - 1):
            p0, p1 = sh[i], sh[i + 1]
            ang_b = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            steps = 20
            for s in range(steps):
                t = s / max(1, steps - 1)
                px = p0[0] + (p1[0] - p0[0]) * t
                py = p0[1] + (p1[1] - p0[1]) * t
                for side in (-1, 1):
                    ang = ang_b + side * rng.uniform(0.28, 1.22)
                    nlen = rng.uniform(38, 78)
                    col = _vary(c_snow1, rng, 0.10)
                    cv.line((px, py), (px + math.cos(ang) * nlen, py + math.sin(ang) * nlen), col, width=rng.uniform(4.0, 7.0), h_val=172)

    # Pass 3: crisp bright snow crust on needle clusters and tips
    for sh in shoots:
        for i in range(len(sh) - 1):
            p0, p1 = sh[i], sh[i + 1]
            ang_b = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            steps = 16
            for s in range(steps):
                t = s / max(1, steps - 1)
                px = p0[0] + (p1[0] - p0[0]) * t + rng.uniform(-8, 8)
                py = p0[1] + (p1[1] - p0[1]) * t + rng.uniform(-8, 8)
                for _k in range(2):
                    ang = ang_b + rng.uniform(-1.05, 1.05)
                    nlen = rng.uniform(24, 56)
                    col = _vary(c_snow2, rng, 0.06)
                    cv.line((px, py), (px + math.cos(ang) * nlen, py + math.sin(ang) * nlen), col, width=rng.uniform(4.0, 8.5), h_val=215)

    img, h = cv.finalize()
    save_foliage_set("foliage_pine_snowy", img, h, rough_base=0.72, rough_var=0.14, normal_strength=2.8)


def gen_foliage_acacia_bipinnate():
    """Ref #6 & #7: Delicate lacy bipinnate compound frond with neat opposing rows
    of tiny pale sage-green oval leaflets along slender golden-olive stems.
    """
    rng = np.random.default_rng(1006)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#6e5e2e")
    c_d = hex_rgb("#51785d")
    c_l = hex_rgb("#9ec0a3")

    # Two graceful arching compound fronds sharing the base stem for richer volume while staying lacy
    def draw_frond(rachis_pts, pinna_count, max_pinna_len):
        cv.branch_curve(rachis_pts, twig, w_start=8, w_end=2.5, h_val=130)
        n_seg = len(rachis_pts) - 1
        for k in range(pinna_count):
            u = 0.08 + 0.88 * (k / max(1, pinna_count - 1))
            fidx = u * n_seg
            idx = min(n_seg - 1, int(fidx))
            lt = fidx - idx
            p0, p1 = rachis_pts[idx], rachis_pts[idx + 1]
            px = p0[0] + (p1[0] - p0[0]) * lt
            py = p0[1] + (p1[1] - p0[1]) * lt
            base_ang = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            envelope = math.sin(u * math.pi) ** 0.55 * (1.0 - 0.15 * u)
            plen = max_pinna_len * envelope
            if plen < 50:
                continue
            for side in (-1, 1):
                pang = base_ang + side * rng.uniform(1.02, 1.32)
                tip_x = px + math.cos(pang) * plen
                tip_y = py + math.sin(pang) * plen
                mid_x = (px + tip_x) * 0.5 + rng.uniform(-10, 10)
                mid_y = (py + tip_y) * 0.5 + 10
                cv.branch_curve([(px, py), (mid_x, mid_y), (tip_x, tip_y)], twig, w_start=3.2, w_end=1.4, h_val=122)

                # Neat parallel opposing pairs of tiny oval leaflets (exact signature of Ref #6!)
                n_pairs = max(6, int(plen / 21))
                for j in range(1, n_pairs + 1):
                    v = j / (n_pairs + 0.5)
                    lx = (1 - v) ** 2 * px + 2 * (1 - v) * v * mid_x + v ** 2 * tip_x
                    ly = (1 - v) ** 2 * py + 2 * (1 - v) * v * mid_y + v ** 2 * tip_y
                    for lside in (-1, 1):
                        lang = pang + lside * 1.18
                        cx = lx + math.cos(lang) * 9.5
                        cy = ly + math.sin(lang) * 9.5
                        col = _vary(c_l if (j % 2 == 0 or rng.random() < 0.65) else c_d, rng, 0.16)
                        cv.ellipse(cx, cy, 8.2, 4.4, lang, col, h_val=int(rng.integers(155, 210)), steps=8)

    draw_frond([(512, 975), (495, 700), (470, 410), (485, 110)], pinna_count=10, max_pinna_len=350)
    draw_frond([(512, 910), (355, 725), (215, 535), (155, 345)], pinna_count=7, max_pinna_len=210)
    draw_frond([(512, 880), (685, 700), (825, 515), (885, 330)], pinna_count=7, max_pinna_len=210)

    img, h = cv.finalize()
    save_foliage_set("foliage_acacia_bipinnate", img, h, rough_base=0.64, rough_var=0.14, normal_strength=2.2)


def gen_foliage_oak_ivy():
    """Ref #8: Lush rich forest-green compound/ovate oak leaf clusters on warm tan twigs."""
    rng = np.random.default_rng(1007)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#735331")
    branches = [
        [(512, 970), (508, 720), (512, 440), (508, 175)],
        [(510, 740), (335, 600), (175, 480)],
        [(510, 710), (685, 585), (850, 465)],
        [(512, 540), (330, 385), (210, 235)],
        [(512, 520), (695, 370), (825, 225)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=14, w_end=4, h_val=130)

    c_d = hex_rgb("#1c4a20")
    c_l = hex_rgb("#488a35")
    c_v = hex_rgb("#68ad4d")
    for b in branches:
        for i in range(len(b) - 1):
            p0, p1 = b[i], b[i + 1]
            for s in range(5):
                t = (s + 0.25) / 5.0
                px = p0[0] + (p1[0] - p0[0]) * t + rng.uniform(-55, 55)
                py = p0[1] + (p1[1] - p0[1]) * t + rng.uniform(-50, 50)
                n_l = rng.integers(3, 6)
                b_ang = rng.uniform(0, 2.0 * math.pi)
                for k in range(n_l):
                    ang = b_ang + k * (2.0 * math.pi / n_l) + rng.uniform(-0.3, 0.3)
                    llen = rng.uniform(76, 122)
                    lw = llen * rng.uniform(0.45, 0.56)
                    _draw_ovate_leaf(
                        cv, px, py, ang, llen, lw,
                        _vary(c_d, rng, 0.18), _vary(c_l, rng, 0.18), c_v,
                        serrate=0.04, h_base=int(rng.integers(142, 204)),
                    )

    img, h = cv.finalize()
    save_foliage_set("foliage_oak_ivy", img, h, rough_base=0.58, rough_var=0.14, normal_strength=2.9)


def gen_foliage_ivy_vine():
    """Vertical climbing ivy vine for the trunk of tree_oak_ivy (512x512)."""
    rng = np.random.default_rng(1008)
    cv = BotanicalCanvas(512, ss=1)
    stem = hex_rgb("#2e3a1a")
    c_d = hex_rgb("#1c4a22")
    c_l = hex_rgb("#48823c")
    c_v = hex_rgb("#68a656")

    for x0 in (150, 256, 360):
        pts = [(x0 + math.sin(t * 5.0 + x0) * 26.0, 495 - t * 475) for t in np.linspace(0, 1, 14)]
        cv.branch_curve(pts, stem, w_start=7, w_end=3, h_val=130)
        for i in range(len(pts) - 1):
            px, py = pts[i]
            for side in (-1, 1):
                if rng.random() < 0.85:
                    ang = -math.pi * 0.5 + side * rng.uniform(0.45, 1.45)
                    sz = rng.uniform(44, 72)
                    _draw_ivy_leaf(
                        cv, px + rng.uniform(-8, 8), py + rng.uniform(-8, 8),
                        ang, sz, _vary(c_d, rng, 0.16), _vary(c_l, rng, 0.18), c_v,
                        h_base=int(rng.integers(150, 208)),
                    )

    img, h = cv.finalize()
    save_foliage_set("foliage_ivy_vine", img, h, rough_base=0.56, rough_var=0.14, normal_strength=2.8)


def gen_foliage_maple_green():
    """Ref #9: Crisp iconic 5-lobed palmate forest-green maple leaves."""
    rng = np.random.default_rng(1009)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#524d47")
    branches = [
        [(512, 975), (508, 710), (512, 430), (505, 195)],
        [(510, 740), (320, 595), (210, 490)],
        [(510, 720), (705, 585), (820, 470)],
        [(512, 515), (345, 360)],
        [(512, 495), (675, 350)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=11, w_end=3.5, h_val=128)

    c_d = hex_rgb("#164218")
    c_m = hex_rgb("#246022")
    c_l = hex_rgb("#3e8234")
    c_v = hex_rgb("#5ca34b")

    # Distinct large 5-lobed palmate maple leaves arranged naturally with clear star silhouettes
    placements = [
        (510, 210, -1.55, 225),
        (335, 345, -2.15, 235),
        (685, 335, -0.95, 230),
        (225, 505, -2.55, 225),
        (795, 485, -0.58, 225),
        (395, 575, -2.05, 245),
        (625, 560, -1.10, 245),
        (510, 430, -1.58, 255),
        (355, 735, -2.45, 200),
        (670, 725, -0.70, 200),
        (512, 710, -1.45, 215),
    ]
    for (px, py, ang, sz) in placements:
        ang += rng.uniform(-0.22, 0.22)
        sz *= rng.uniform(0.92, 1.08)
        _draw_maple_leaf(
            cv, px, py, ang, sz,
            _vary(c_d, rng, 0.16), _vary(c_m, rng, 0.16), _vary(c_l, rng, 0.18), c_v,
            h_base=int(rng.integers(150, 212)),
        )

    img, h = cv.finalize()
    save_foliage_set("foliage_maple_green", img, h, rough_base=0.58, rough_var=0.14, normal_strength=3.0)


def gen_foliage_willow_green():
    """Ref #10: Airy long vertical garlands of narrow olive-green weeping willow leaves.
    UV TOP (y=0, V=1) is attachment point; garlands trail down to y=1024 (V=0).
    """
    rng = np.random.default_rng(1010)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#4f5222")
    c_d = hex_rgb("#354d16")
    c_l = hex_rgb("#6f8f34")
    c_v = hex_rgb("#90b048")

    # 4 slender airy strands with arched top & wide spacing so trunk shows cleanly through
    xs = [195, 405, 620, 825]
    y_starts = [165, 42, 34, 175]
    lengths = [700, 895, 915, 690]
    for x0, y0, flen in zip(xs, y_starts, lengths):
        pts = []
        ph = rng.uniform(0, 6.28)
        for s in range(19):
            t = s / 18.0
            px = x0 + math.sin(t * 2.8 + ph) * 20.0
            py = y0 + t * flen
            pts.append((px, py))
        cv.branch_curve(pts, twig, w_start=7, w_end=2, h_val=130)
        for s in range(len(pts) - 1):
            t = s / max(1, len(pts) - 1)
            px, py = pts[s]
            for side in (-1, 1):
                if rng.random() < 0.88:
                    ang = math.pi * 0.5 + side * rng.uniform(0.20, 0.62)
                    llen = rng.uniform(68, 118) * (1.0 - 0.25 * t)
                    lw = llen * rng.uniform(0.22, 0.30)
                    _draw_ovate_leaf(
                        cv, px + rng.uniform(-6, 6), py,
                        ang, llen, lw,
                        _vary(c_d, rng, 0.16), _vary(c_l, rng, 0.16), c_v,
                        serrate=0.05, h_base=int(rng.integers(148, 205)),
                    )

    img, h = cv.finalize()
    save_foliage_set("foliage_willow_green", img, h, rough_base=0.60, rough_var=0.14, normal_strength=2.6)


def gen_foliage_poplar_green():
    """Ref #11: Airy deep-green diamond/heart-shaped trembling poplar/aspen leaves on fine twigs."""
    rng = np.random.default_rng(1011)
    cv = BotanicalCanvas(1024, ss=1)
    twig = hex_rgb("#5e4128")
    branches = [
        [(512, 975), (508, 700), (512, 420), (508, 130)],
        [(508, 760), (315, 630), (155, 535)],
        [(508, 735), (710, 615), (865, 520)],
        [(510, 520), (305, 385), (165, 285)],
        [(510, 500), (715, 370), (860, 270)],
        [(510, 320), (365, 195)],
        [(510, 310), (655, 185)],
    ]
    for b in branches:
        cv.branch_curve(b, twig, w_start=10, w_end=2.5, h_val=128)

    c_d = hex_rgb("#16451b")
    c_l = hex_rgb("#3d8234")
    c_v = hex_rgb("#60a650")

    for b in branches:
        for i in range(len(b) - 1):
            p0, p1 = b[i], b[i + 1]
            for s in range(6):
                t = (s + rng.uniform(0.05, 0.85)) / 6.0
                px = p0[0] + (p1[0] - p0[0]) * t + rng.uniform(-68, 68)
                py = p0[1] + (p1[1] - p0[1]) * t + rng.uniform(-58, 58)
                if not (65 < px < 960 and 55 < py < 950):
                    continue
                ang = rng.uniform(0, 2.0 * math.pi)
                sz = rng.uniform(64, 102)
                _draw_poplar_diamond_leaf(
                    cv, px, py, ang, sz,
                    _vary(c_d, rng, 0.18), _vary(c_l, rng, 0.18), c_v,
                    h_base=int(rng.integers(148, 206)),
                )

    img, h = cv.finalize()
    save_foliage_set("foliage_poplar_green", img, h, rough_base=0.58, rough_var=0.14, normal_strength=2.8)


def generate_interactor_default():
    """Generate a 32x2 transparent/black RGBA fallback texture for global foliage_interactor_tex."""
    arr = np.zeros((2, 32, 4), dtype=np.uint8)
    Image.fromarray(arr, mode="RGBA").save(os.path.join(OUT_DIR, "foliage_interactor_default.png"))
    print("  [util] foliage_interactor_default.png: 32x2")


def main():
    ensure_dir()
    print(f"Generating tree PBR textures into: {OUT_DIR}")
    generate_all_barks()
    gen_foliage_broadleaf_dense()
    gen_foliage_autumn_gold()
    gen_foliage_sapling_green()
    gen_foliage_willow_autumn()
    gen_foliage_pine_snowy()
    gen_foliage_acacia_bipinnate()
    gen_foliage_oak_ivy()
    gen_foliage_ivy_vine()
    gen_foliage_maple_green()
    gen_foliage_willow_green()
    gen_foliage_poplar_green()
    generate_interactor_default()
    print("Done generating all tree textures.")


if __name__ == "__main__":
    main()
