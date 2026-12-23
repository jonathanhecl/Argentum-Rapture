"""Generate ornate medieval RPG UI 9-slice textures and crisp hover/click SFX
for the Argentum Rapture title screen.

Outputs:
- assets/textures/ui/
    rpg_panel_frame.png            (256x256 RGBA, 9-slice margins 34,34,34,34)
    rpg_btn_primary_normal.png     (384x84 RGBA,  9-slice margins 36,18,36,18)
    rpg_btn_primary_hover.png      (384x84 RGBA)
    rpg_btn_primary_pressed.png    (384x84 RGBA)
    rpg_btn_secondary_normal.png   (384x76 RGBA,  9-slice margins 34,16,34,16)
    rpg_btn_secondary_hover.png    (384x76 RGBA)
    rpg_btn_secondary_pressed.png  (384x76 RGBA)
    rpg_btn_secondary_disabled.png (384x76 RGBA)
    rpg_title_divider.png          (512x28 RGBA)
    rpg_vignette.png               (512x512 RGBA)
- assets/audio/
    ui_hover.wav (~70 ms soft metallic/parchment tick)
    ui_click.wav (~140 ms resonant forged-bronze latch chime)
"""

import math
import os
import wave
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
UI_DIR = os.path.join(REPO_ROOT, "assets", "textures", "ui")
AUDIO_DIR = os.path.join(REPO_ROOT, "assets", "audio")


def hex_rgba(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def _brushed_noise(w, h, seed=1, horizontal=True):
    rng = np.random.default_rng(seed)
    base = rng.uniform(-1.0, 1.0, size=(h, w)).astype(np.float32)
    if horizontal:
        # Smooth horizontally for forged brushed metal streaks
        acc = np.zeros_like(base)
        for dx in range(-4, 5):
            acc += np.roll(base, dx, axis=1)
        return acc / 9.0
    return base


def _draw_diamond(draw, cx, cy, rx, ry, fill, outline=None, width=1):
    pts = [(cx, cy - ry), (cx + rx, cy), (cx, cy + ry), (cx - rx, cy)]
    draw.polygon(pts, fill=fill, outline=outline)
    if outline and width > 1:
        draw.line(pts + [pts[0]], fill=outline, width=width)


def _draw_rivet(draw, cx, cy, r=3.5):
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=hex_rgba("#7a5c28"), outline=hex_rgba("#2b1c0b"))
    draw.ellipse([cx - r * 0.55, cy - r * 0.6, cx + r * 0.25, cy + r * 0.2], fill=hex_rgba("#f5d98a"))


def gen_panel_frame():
    """256x256 dark obsidian-charcoal panel with double antique-gold rim & iron corner brackets."""
    s = 256
    grain = _brushed_noise(s, s, seed=701, horizontal=False)
    rng = np.random.default_rng(702)
    fine = rng.uniform(-1.0, 1.0, (s, s)).astype(np.float32)
    yy = np.linspace(0.0, 1.0, s)[:, None]
    xx = np.linspace(0.0, 1.0, s)[None, :]
    vign = 1.0 - 0.30 * ((xx - 0.5) ** 2 + (yy - 0.5) ** 2) * 2.4

    bg = np.zeros((s, s, 4), dtype=np.float32)
    bg[:, :, 0] = (15.0 + fine * 3.0 + grain * 2.5) * vign
    bg[:, :, 1] = (14.0 + fine * 2.8 + grain * 2.2) * vign
    bg[:, :, 2] = (18.0 + fine * 3.2 + grain * 2.8) * vign
    bg[:, :, 3] = 222.0
    img = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), mode="RGBA")
    draw = ImageDraw.Draw(img)

    # Outer transparent margin shadow
    draw.rectangle([0, 0, s - 1, s - 1], fill=(0, 0, 0, 0))
    # Main rounded inner body
    draw.rounded_rectangle([6, 6, s - 7, s - 7], radius=14, fill=hex_rgba("#121116", 224))
    # Re-apply subtle vertical sheen inside body
    patch = np.array(img, dtype=np.float32)
    grad = np.linspace(1.18, 0.80, s)[:, None, None]
    inside = patch[:, :, 3:4] > 180
    patch[:, :, :3] = np.where(inside, np.clip(patch[:, :, :3] * grad + fine[:, :, None] * 2.8, 0, 255), patch[:, :, :3])
    img = Image.fromarray(patch.astype(np.uint8), mode="RGBA")
    draw = ImageDraw.Draw(img)

    # Outer dark forged iron edge
    draw.rounded_rectangle([4, 4, s - 5, s - 5], radius=14, outline=hex_rgba("#1c150c", 255), width=4)
    # Primary antique-gold hammered border
    draw.rounded_rectangle([8, 8, s - 9, s - 9], radius=12, outline=hex_rgba("#c99d4a", 255), width=3)
    # Bright top inner highlight rim
    draw.rounded_rectangle([12, 12, s - 13, s - 13], radius=9, outline=hex_rgba("#4b391b", 230), width=2)
    # Fine inner gold filigree line
    draw.rounded_rectangle([17, 17, s - 18, s - 18], radius=6, outline=hex_rgba("#a87e34", 190), width=1)

    # Forged corner brackets & rivets
    corners = [
        (8, 8, 1, 1),
        (s - 9, 8, -1, 1),
        (8, s - 9, 1, -1),
        (s - 9, s - 9, -1, -1),
    ]
    for cx, cy, sx, sy in corners:
        bracket = [
            (cx, cy),
            (cx + sx * 28, cy),
            (cx + sx * 24, cy + sy * 7),
            (cx + sx * 7, cy + sy * 7),
            (cx + sx * 7, cy + sy * 24),
            (cx, cy + sy * 28),
        ]
        draw.polygon(bracket, fill=hex_rgba("#8e692c", 255), outline=hex_rgba("#2b1c0b", 255))
        draw.line([(cx + sx * 2, cy + sy * 2), (cx + sx * 22, cy + sy * 2)], fill=hex_rgba("#f5d98a", 235), width=1)
        draw.line([(cx + sx * 2, cy + sy * 2), (cx + sx * 2, cy + sy * 22)], fill=hex_rgba("#f5d98a", 235), width=1)
        _draw_diamond(draw, cx + sx * 12, cy + sy * 12, 6, 6, hex_rgba("#d9ae55"), hex_rgba("#2b1c0b"), 1)
        _draw_rivet(draw, cx + sx * 21, cy + sy * 5, 2.4)
        _draw_rivet(draw, cx + sx * 5, cy + sy * 21, 2.4)

    img.save(os.path.join(UI_DIR, "rpg_panel_frame.png"))
    print("  [ui] rpg_panel_frame.png")


def _make_rpg_button(filename, w, h, top_col, bot_col, border_outer, border_inner, clasp_col, glow_col=None, pressed=False, disabled=False):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    arr = np.zeros((h, w, 4), dtype=np.float32)

    pad_x = 12
    pad_y = 6
    bx0, by0, bx1, by1 = pad_x, pad_y, w - 1 - pad_x, h - 1 - pad_y

    # Build vertical brushed metallic gradient inside button body
    mask = Image.new("L", (w, h), 0)
    md = ImageDraw.Draw(mask)
    # Chamfered octagonal medieval plaque silhouette
    ch = 11
    plaque = [
        (bx0 + ch, by0), (bx1 - ch, by0),
        (bx1, by0 + ch), (bx1, by1 - ch),
        (bx1 - ch, by1), (bx0 + ch, by1),
        (bx0, by1 - ch), (bx0, by0 + ch),
    ]
    md.polygon(plaque, fill=255)
    m_arr = np.array(mask, dtype=np.float32) / 255.0

    yy = np.linspace(0.0, 1.0, h)[:, None]
    streak = _brushed_noise(w, h, seed=710 if "primary" in filename else 720, horizontal=True)
    tc = np.array(hex_rgba(top_col), dtype=np.float32)
    bc = np.array(hex_rgba(bot_col), dtype=np.float32)
    if pressed:
        tc, bc = bc * 0.90, tc * 0.85

    col = tc[None, None, :] * (1.0 - yy[:, :, None]) + bc[None, None, :] * yy[:, :, None]
    col = np.broadcast_to(col, (h, w, 4)).copy()
    col[:, :, :3] += streak[:, :, None] * (5.0 if not disabled else 2.0)

    # Optional center warm hover glow
    if glow_col is not None:
        xx = np.linspace(-1.0, 1.0, w)[None, :]
        cy_g = np.linspace(-1.0, 1.0, h)[:, None]
        g_mask = np.clip(1.0 - np.sqrt(xx * xx * 0.72 + cy_g * cy_g * 1.4), 0.0, 1.0) ** 1.7
        gc = np.array(hex_rgba(glow_col)[:3], dtype=np.float32)
        col[:, :, :3] += gc[None, None, :] * (g_mask[:, :, None] * 0.42)

    arr[:, :, :3] = np.clip(col[:, :, :3], 0, 255)
    arr[:, :, 3] = m_arr * tc[3]
    img = Image.fromarray(arr.astype(np.uint8), mode="RGBA")
    draw = ImageDraw.Draw(img)

    # Top specular bevel / bottom shadow bevel inside plaque
    top_bevel = hex_rgba("#fff0c0", 72 if not pressed else 18) if not disabled else hex_rgba("#ffffff", 18)
    bot_bevel = hex_rgba("#000000", 115 if not pressed else 145)
    draw.line([(bx0 + ch + 2, by0 + 4), (bx1 - ch - 2, by0 + 4)], fill=top_bevel, width=2)
    draw.line([(bx0 + ch + 2, by1 - 4), (bx1 - ch - 2, by1 - 4)], fill=bot_bevel, width=2)

    # Forged outer shadow border
    draw.line(plaque + [plaque[0]], fill=hex_rgba("#140d06", 240 if not disabled else 150), width=5)
    # Main metallic border
    draw.line(plaque + [plaque[0]], fill=hex_rgba(border_outer, 255 if not disabled else 160), width=3)

    # Inner recessed pinstripe
    in_off = 5
    inner_plaque = [
        (bx0 + ch + 2, by0 + in_off), (bx1 - ch - 2, by0 + in_off),
        (bx1 - in_off, by0 + ch + 2), (bx1 - in_off, by1 - ch - 2),
        (bx1 - ch - 2, by1 - in_off), (bx0 + ch + 2, by1 - in_off),
        (bx0 + in_off, by1 - ch - 2), (bx0 + in_off, by0 + ch + 2),
    ]
    draw.line(inner_plaque + [inner_plaque[0]], fill=hex_rgba(border_inner, 210 if not disabled else 100), width=1)

    # Ornate pointed diamond clasps at left and right ends
    mid_y = h // 2
    for end_x in (bx0 + 1, bx1 - 1):
        _draw_diamond(
            draw, end_x, mid_y, 9, 10,
            hex_rgba(clasp_col, 255 if not disabled else 150),
            hex_rgba("#1a1006", 245 if not disabled else 130),
            width=2,
        )
        _draw_diamond(
            draw, end_x, mid_y, 4, 4,
            hex_rgba("#fff0c0" if not disabled else "#7a7d85", 230 if not disabled else 110),
        )

    img.save(os.path.join(UI_DIR, filename))
    print(f"  [ui] {filename}")


def gen_title_divider():
    """512x28 ornate antique-gold filigree divider with central diamond crest."""
    w, h = 512, 28
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    cy = h // 2
    cx = w // 2

    # Soft outer glow backdrop
    for dx in range(-220, 221):
        t = 1.0 - abs(dx) / 220.0
        a = int(210 * (t ** 0.7))
        col = (242, 200, 105, a)
        draw.point((cx + dx, cy), fill=col)
        if t > 0.15:
            draw.point((cx + dx, cy - 1), fill=(215, 165, 72, int(a * 0.72)))
            draw.point((cx + dx, cy + 1), fill=(120, 82, 24, int(a * 0.70)))

    # Flanking mini diamonds & filigree dots
    for off in (26, 56):
        for sgn in (-1, 1):
            _draw_diamond(draw, cx + sgn * off, cy, 4 if off == 26 else 3, 4 if off == 26 else 3, hex_rgba("#e8be66", 245), hex_rgba("#2a1a08", 220), 1)
    # Central crest diamond
    _draw_diamond(draw, cx, cy, 13, 11, hex_rgba("#c9963a", 255), hex_rgba("#241404", 255), 2)
    _draw_diamond(draw, cx, cy, 7, 6, hex_rgba("#ffe7a0", 255), hex_rgba("#6e4c14", 200), 1)

    img.save(os.path.join(UI_DIR, "rpg_title_divider.png"))
    print("  [ui] rpg_title_divider.png")


def gen_vignette():
    """512x512 smooth radial dark vignette so center forest & fountain shine vividly."""
    s = 512
    yy, xx = np.meshgrid(np.linspace(-1.0, 1.0, s), np.linspace(-1.0, 1.0, s), indexing="ij")
    d = np.sqrt(xx * xx * 0.85 + yy * yy * 1.05)
    alpha = np.clip((d - 0.34) / 1.02, 0.0, 1.0) ** 1.55
    arr = np.zeros((s, s, 4), dtype=np.uint8)
    arr[:, :, 0] = 6
    arr[:, :, 1] = 8
    arr[:, :, 2] = 14
    arr[:, :, 3] = np.clip(alpha * 195.0, 0, 210).astype(np.uint8)
    Image.fromarray(arr, mode="RGBA").save(os.path.join(UI_DIR, "rpg_vignette.png"))
    print("  [ui] rpg_vignette.png")


def _write_wav(path, samples, sr=44100):
    s16 = np.clip(samples * 32767.0, -32767, 32767).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(s16.tobytes())


def gen_ui_sfx():
    sr = 44100
    # Soft crisp metallic/parchment hover tick (~70 ms)
    t = np.linspace(0.0, 0.072, int(sr * 0.072), endpoint=False)
    env = np.exp(-t * 62.0) * (1.0 - np.exp(-t * 950.0))
    tone = (np.sin(2 * np.pi * 880.0 * t) * 0.45 + np.sin(2 * np.pi * 1760.0 * t) * 0.25 + np.sin(2 * np.pi * 2420.0 * t) * 0.14)
    hover = tone * env * 0.28
    _write_wav(os.path.join(AUDIO_DIR, "ui_hover.wav"), hover, sr)
    print("  [sfx] ui_hover.wav")

    # Resonant forged-bronze latch/chime click (~160 ms)
    t2 = np.linspace(0.0, 0.16, int(sr * 0.16), endpoint=False)
    env2 = np.exp(-t2 * 24.0) * (1.0 - np.exp(-t2 * 1200.0))
    body = np.sin(2 * np.pi * 392.0 * t2) * 0.42 + np.sin(2 * np.pi * 587.3 * t2) * 0.34 + np.sin(2 * np.pi * 1174.7 * t2) * 0.16
    snap = np.exp(-t2 * 180.0) * np.sin(2 * np.pi * 220.0 * t2) * 0.45
    click = (body * env2 + snap) * 0.36
    _write_wav(os.path.join(AUDIO_DIR, "ui_click.wav"), click, sr)
    print("  [sfx] ui_click.wav")


def main():
    os.makedirs(UI_DIR, exist_ok=True)
    os.makedirs(AUDIO_DIR, exist_ok=True)
    print("Generating medieval RPG UI textures & SFX...")
    gen_panel_frame()
    _make_rpg_button("rpg_btn_primary_normal.png", 384, 84, "#5d3412", "#2c1708", "#d9a74a", "#7e5921", "#f0c766")
    _make_rpg_button("rpg_btn_primary_hover.png", 384, 84, "#854a18", "#42230c", "#ffdf80", "#c9963a", "#ffe99e", glow_col="#ffba42")
    _make_rpg_button("rpg_btn_primary_pressed.png", 384, 84, "#3b200a", "#1e1005", "#c2923d", "#5e4116", "#d6ad54", pressed=True)
    _make_rpg_button("rpg_btn_secondary_normal.png", 384, 76, "#282b34", "#15171e", "#9e8145", "#4c4333", "#b89650")
    _make_rpg_button("rpg_btn_secondary_hover.png", 384, 76, "#3a3f4a", "#20232b", "#ebca73", "#8d7138", "#f7dc8d", glow_col="#d4aa4c")
    _make_rpg_button("rpg_btn_secondary_pressed.png", 384, 76, "#1b1d24", "#101218", "#b3904c", "#423a2c", "#c9a45a", pressed=True)
    _make_rpg_button("rpg_btn_secondary_disabled.png", 384, 76, "#1a1c22", "#12141a", "#524c41", "#33302b", "#5c574d", disabled=True)
    gen_title_divider()
    gen_vignette()
    gen_ui_sfx()
    print("Done generating UI assets.")


if __name__ == "__main__":
    main()
