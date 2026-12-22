"""Synthesize realistic 44.1 kHz 16-bit PCM WAV Foley SFX and multi-layer woodland ambient loops."""

import os
import wave
import numpy as np

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "audio")
SR = 44100


def _fade_edges(buf, fade_in_s=0.004, fade_out_s=0.012):
    n_in = min(len(buf) // 2, int(fade_in_s * SR))
    n_out = min(len(buf) // 2, int(fade_out_s * SR))
    if n_in > 0:
        w_in = np.linspace(0.0, 1.0, n_in, dtype=np.float32)
        if buf.ndim == 2:
            w_in = w_in[:, None]
        buf[:n_in] *= w_in
    if n_out > 0:
        w_out = np.linspace(1.0, 0.0, n_out, dtype=np.float32)
        if buf.ndim == 2:
            w_out = w_out[:, None]
        buf[-n_out:] *= w_out
    return buf


def _bandpass_fft(noise, low_hz, high_hz):
    n = len(noise)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    spec = np.fft.rfft(noise)
    bw = max(40.0, (high_hz - low_hz) * 0.18)
    low_taper = np.clip((freqs - (low_hz - bw)) / bw, 0.0, 1.0)
    high_taper = np.clip(((high_hz + bw) - freqs) / bw, 0.0, 1.0)
    mask = np.where((freqs >= low_hz - bw) & (freqs <= high_hz + bw), np.minimum(low_taper, high_taper), 0.0)
    return np.fft.irfft(spec * mask, n=n).astype(np.float32)


def _wrap_crossfade(arr, fade_s):
    xf = min(len(arr) // 3, int(fade_s * SR))
    w = np.linspace(0.0, 1.0, xf, dtype=np.float32)
    if arr.ndim == 2:
        w = w[:, None]
    head = arr[:xf].copy()
    tail = arr[-xf:].copy()
    arr[:xf] = head * w + tail * (1.0 - w)
    arr[-xf:] = tail * w + head * (1.0 - w)
    return arr


def _save_wav(filename, samples, peak=0.84):
    os.makedirs(OUT_DIR, exist_ok=True)
    arr = np.asarray(samples, dtype=np.float32)
    if np.isnan(arr).any() or np.isinf(arr).any():
        raise RuntimeError(f"NaN/Inf detected in audio buffer for {filename}")
    mx = float(np.max(np.abs(arr)))
    if mx <= 1e-6:
        raise RuntimeError(f"Silent audio buffer for {filename}")
    arr = arr * (peak / mx)
    pcm = np.clip(arr * 32767.0, -32767.0, 32767.0).astype("<i2")
    channels = 1 if arr.ndim == 1 else arr.shape[1]
    path = os.path.join(OUT_DIR, filename)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(channels)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
    return path


def make_door_open():
    dur = 0.48
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(101)

    latch_env = np.exp(-((t - 0.015) / 0.012) ** 2) * (t < 0.07)
    latch_sig = (
        np.sin(2.0 * np.pi * 1950.0 * t) * 0.45
        + np.sin(2.0 * np.pi * 3120.0 * t) * 0.30
        + _bandpass_fft(rng.standard_normal(n), 1500.0, 4800.0) * 0.40
    ) * latch_env

    creak_t = np.clip((t - 0.05) / 0.39, 0.0, 1.0)
    creak_env = (np.maximum(0.0, np.sin(np.pi * creak_t)) ** 1.3) * ((t >= 0.05) & (t <= 0.44))
    base_f = 135.0 + 55.0 * np.sin(2.0 * np.pi * 4.5 * t) - 35.0 * creak_t
    pulse_mod = 0.55 + 0.45 * np.sin(2.0 * np.pi * (16.0 + 10.0 * np.sin(2.0 * np.pi * 3.0 * t)) * t)
    phase = np.cumsum(2.0 * np.pi * base_f / SR)
    creak_tone = (
        0.55 * np.sin(phase)
        + 0.35 * np.sin(2.0 * phase + 0.6 * np.sin(phase * 0.5))
        + 0.20 * np.sin(3.0 * phase)
    )
    wood_fric = _bandpass_fft(rng.standard_normal(n), 280.0, 1200.0) * 0.45
    creak_sig = (creak_tone * 0.55 + wood_fric) * pulse_mod * creak_env

    return _fade_edges(latch_sig * 0.7 + creak_sig * 0.85)


def make_door_close():
    dur = 0.44
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(102)

    sweep_env = np.maximum(0.0, np.sin(np.pi * np.clip(t / 0.24, 0.0, 1.0))) * (t < 0.24)
    sweep = _bandpass_fft(rng.standard_normal(n), 220.0, 950.0) * sweep_env * 0.25

    dt = np.maximum(0.0, t - 0.235)
    thud_env = np.exp(-dt * 28.0) * (t >= 0.235)
    thud = (
        0.70 * np.sin(2.0 * np.pi * 92.0 * dt)
        + 0.45 * np.sin(2.0 * np.pi * 148.0 * dt)
        + 0.35 * _bandpass_fft(rng.standard_normal(n), 140.0, 680.0)
    ) * thud_env

    lt = np.maximum(0.0, t - 0.305)
    latch_env = np.exp(-lt * 85.0) * (t >= 0.305)
    latch = (
        0.50 * np.sin(2.0 * np.pi * 2250.0 * lt)
        + 0.35 * _bandpass_fft(rng.standard_normal(n), 1800.0, 5200.0)
    ) * latch_env

    return _fade_edges(sweep + thud * 0.9 + latch * 0.55)


def make_step_grass(variant):
    dur = 0.17
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(200 + variant)

    thump_f = 78.0 + variant * 8.0
    thump_env = np.exp(-t * 38.0) * np.clip(t / 0.008, 0.0, 1.0)
    thump = np.sin(2.0 * np.pi * thump_f * t) * thump_env * 0.42

    rustle_env = np.exp(-t * (22.0 + variant * 2.0)) * np.clip(t / 0.012, 0.0, 1.0)
    rustle = _bandpass_fft(rng.standard_normal(n), 1400.0 + variant * 180.0, 5200.0) * rustle_env * 0.85

    return _fade_edges(thump + rustle)


def _wood_impact(n, t, t0, rng, pitch_shift=0.0):
    dt = np.maximum(0.0, t - t0)
    mask = (t >= t0).astype(np.float32)
    attack = np.clip(dt / 0.0025, 0.0, 1.0)

    hollow = _bandpass_fft(rng.standard_normal(n), 95.0 + pitch_shift, 195.0 + pitch_shift) * np.exp(-dt / 0.042)
    body = _bandpass_fft(rng.standard_normal(n), 260.0 + pitch_shift * 2.0, 640.0 + pitch_shift * 2.0) * np.exp(-dt / 0.028)
    tap = _bandpass_fft(rng.standard_normal(n), 900.0, 2200.0) * np.exp(-dt / 0.014)

    return (hollow * 0.95 + body * 0.72 + tap * 0.42) * attack * mask


def make_step_wood(variant):
    """Realistic Foley oak plank heel-to-toe footstep with zero pure sine tones."""
    dur = 0.22
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(310 + variant)

    pitch_shift = (variant - 2) * 14.0
    heel = _wood_impact(n, t, 0.005, rng, pitch_shift=pitch_shift)
    toe = _wood_impact(n, t, 0.058, rng, pitch_shift=pitch_shift + 18.0) * 0.48
    out = heel + toe

    # Subtle dry timber micro-creak on variants 2 and 3
    if variant >= 2:
        ct = np.clip((t - 0.045) / 0.095, 0.0, 1.0)
        creak_env = np.maximum(0.0, np.sin(np.pi * ct)) * ((t >= 0.045) & (t <= 0.14))
        grit = np.sign(rng.standard_normal(n)) * (np.abs(rng.standard_normal(n)) ** 2.5)
        creak = _bandpass_fft(grit, 420.0, 1050.0) * creak_env * 0.18
        out = out + creak

    return _fade_edges(out)


def _stone_impact(n, t, t0, rng, variant_shift=0.0):
    dt = np.maximum(0.0, t - t0)
    mask = (t >= t0).astype(np.float32)
    attack = np.clip(dt / 0.0015, 0.0, 1.0)

    # Dense solid rock thud (very tight 14ms decay)
    thud = _bandpass_fft(rng.standard_normal(n), 150.0 + variant_shift, 400.0 + variant_shift) * np.exp(-dt / 0.014)
    # Crisp stone contact crack
    crack = _bandpass_fft(rng.standard_normal(n), 1500.0 + variant_shift * 3.0, 5200.0) * np.exp(-dt / 0.013)
    # Ultra-subtle muted metallic sabaton edge tick
    sabaton = _bandpass_fft(rng.standard_normal(n), 3600.0, 6200.0) * np.exp(-dt / 0.008)

    return (thud * 0.85 + crack * 0.90 + sabaton * 0.22) * attack * mask


def make_step_stone(variant):
    """Realistic Foley cobblestone strike + scattered gravel grit crunch (no sine whistles)."""
    dur = 0.18
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(410 + variant)

    vshift = (variant - 2) * 28.0
    heel = _stone_impact(n, t, 0.004, rng, variant_shift=vshift)
    toe = _stone_impact(n, t, 0.048, rng, variant_shift=vshift + 40.0) * 0.42

    # Scattered micro-gravel/sand grit crunch over 0.01..0.11s
    raw_imp = rng.standard_normal(n) ** 3
    gravel_env = np.exp(-np.maximum(0.0, t - 0.01) / 0.032) * (t >= 0.01)
    gravel = _bandpass_fft(raw_imp, 2800.0, 8500.0) * gravel_env * 0.35

    return _fade_edges(heel + toe + gravel)


def make_sword_swing(variant):
    dur = 0.48
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(500 + variant)

    raw_noise = rng.standard_normal(n)
    low_band = _bandpass_fft(raw_noise, 260.0, 680.0)
    mid_band = _bandpass_fft(raw_noise, 680.0, 1650.0)
    high_band = _bandpass_fft(raw_noise, 1500.0, 3400.0)

    w_draw = np.exp(-((t - 0.10) / 0.05) ** 2) * 0.25
    w_low = np.exp(-((t - 0.22) / 0.08) ** 2) + 0.5 * np.exp(-((t - 0.35) / 0.07) ** 2)
    w_mid = np.exp(-((t - 0.27) / 0.06) ** 2)
    w_high = np.exp(-((t - 0.28) / 0.045) ** 2)

    whoosh = low_band * (w_draw + w_low * 0.75) + mid_band * (w_mid * 0.95) + high_band * (w_high * 0.65)

    ring_f = 2850.0 + variant * 210.0
    ring_env = np.exp(-((t - 0.27) / 0.065) ** 2)
    ring = (np.sin(2.0 * np.pi * ring_f * t) * 0.12 + np.sin(2.0 * np.pi * (ring_f * 1.52) * t) * 0.07) * ring_env

    return _fade_edges(whoosh + ring)


def make_jump(variant):
    """Knight takeoff push-off thump + cloth/air puff + subtle chainmail/plate shift."""
    dur = 0.26
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(700 + variant)

    # Push-off ground thump (0.00..0.08s)
    push_env = np.exp(-t / 0.025) * np.clip(t / 0.005, 0.0, 1.0)
    push = _bandpass_fft(rng.standard_normal(n), 75.0, 220.0) * push_env * 0.90

    # Upward cloth/leather rustle & air puff (0.01..0.22s)
    air_u = np.clip((t - 0.01) / 0.21, 0.0, 1.0)
    air_env = (np.maximum(0.0, np.sin(np.pi * air_u)) ** 1.1) * (t >= 0.01)
    air = _bandpass_fft(rng.standard_normal(n), 320.0 + variant * 40.0, 1650.0) * air_env * 0.72

    # Subtle chainmail/armor clink (0.02..0.16s)
    clink_imp = rng.standard_normal(n) ** 3
    clink_env = np.exp(-np.maximum(0.0, t - 0.02) / 0.045) * (t >= 0.02)
    clink = _bandpass_fft(clink_imp, 2200.0, 5200.0) * clink_env * 0.22

    return _fade_edges(push + air + clink)


def make_land_armor():
    """Weighty leather/boot landing settle + brief subtle chainmail jingle."""
    dur = 0.22
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(750)

    thud = _bandpass_fft(rng.standard_normal(n), 70.0, 260.0) * np.exp(-t / 0.032) * 0.90
    leather = _bandpass_fft(rng.standard_normal(n), 350.0, 1300.0) * np.exp(-t / 0.042) * 0.50
    clink = _bandpass_fft(rng.standard_normal(n) ** 3, 1900.0, 4800.0) * np.exp(-t / 0.055) * 0.26

    return _fade_edges(thud + leather + clink)


def _bird_syllable(t_local, f0, f1, dur, trill_hz=0.0):
    u = np.clip(t_local / dur, 0.0, 1.0)
    env = np.maximum(0.0, np.sin(np.pi * u)) ** 1.4
    freq = f0 + (f1 - f0) * (u ** 0.85)
    if trill_hz > 0.0:
        freq += 180.0 * np.sin(2.0 * np.pi * trill_hz * t_local)
    phase = np.cumsum(2.0 * np.pi * freq / SR)
    return (np.sin(phase) + 0.22 * np.sin(2.0 * phase)) * env


def make_ambient_birds():
    """20s stereo seamless loop: songbirds, distant wood pigeon coos, and soft meadow crickets."""
    dur = 20.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(601)

    breeze_l = _bandpass_fft(rng.standard_normal(n), 180.0, 780.0) * 0.035
    breeze_r = _bandpass_fft(rng.standard_normal(n), 180.0, 780.0) * 0.035
    stereo = np.stack([breeze_l, breeze_r], axis=-1).astype(np.float32)

    # Subtle warm afternoon crickets (soft rhythmic pulse trains at 3.9-4.8 kHz, low level)
    for c_idx, (c_pan, c_rate, c_f) in enumerate([(-0.55, 3.8, 4150.0), (0.62, 4.4, 4520.0)]):
        g_l = float(np.cos((c_pan + 1.0) * 0.25 * np.pi))
        g_r = float(np.sin((c_pan + 1.0) * 0.25 * np.pi))
        burst = np.maximum(0.0, np.sin(2.0 * np.pi * (c_rate / 4.0) * t + c_idx * 1.3)) ** 2.0
        pulse = np.maximum(0.0, np.sin(2.0 * np.pi * 24.0 * t)) ** 2.0
        c_noise = _bandpass_fft(rng.standard_normal(n), c_f - 250.0, c_f + 250.0)
        cricket = (c_noise * 0.6 + np.sin(2.0 * np.pi * c_f * t) * 0.04) * burst * pulse * 0.065
        stereo[:, 0] += cricket * g_l
        stereo[:, 1] += cricket * g_r

    # 16 scattered songbird calls
    call_times = [0.8, 1.9, 3.1, 4.3, 5.5, 6.8, 8.0, 9.2, 10.4, 11.7, 12.9, 14.1, 15.3, 16.5, 17.7, 18.8]
    for t_start in call_times:
        pan = rng.uniform(-0.75, 0.75)
        gain_l = float(np.cos((pan + 1.0) * 0.25 * np.pi))
        gain_r = float(np.sin((pan + 1.0) * 0.25 * np.pi))
        amp = float(rng.uniform(0.14, 0.25))

        syllables = int(rng.integers(2, 5))
        cursor = t_start
        base_pitch = float(rng.uniform(2500.0, 4400.0))
        trill = float(rng.choice([0.0, 22.0, 34.0]))
        for _ in range(syllables):
            s_dur = float(rng.uniform(0.065, 0.135))
            i0 = int(cursor * SR)
            i1 = min(n, i0 + int(s_dur * SR))
            if i1 <= i0:
                break
            t_loc = np.linspace(0.0, (i1 - i0) / SR, i1 - i0, endpoint=False, dtype=np.float32)
            f0 = base_pitch * rng.uniform(0.92, 1.08)
            f1 = f0 * rng.uniform(0.76, 1.32)
            sig = _bird_syllable(t_loc, f0, f1, s_dur, trill_hz=trill) * amp
            stereo[i0:i1, 0] += sig * gain_l
            stereo[i0:i1, 1] += sig * gain_r
            e_off = int(0.095 * SR)
            ei0, ei1 = min(n, i0 + e_off), min(n, i1 + e_off)
            if ei1 > ei0:
                stereo[ei0:ei1, 0] += sig[: ei1 - ei0] * gain_r * 0.18
                stereo[ei0:ei1, 1] += sig[: ei1 - ei0] * gain_l * 0.18
            cursor += s_dur + float(rng.uniform(0.045, 0.10))

    # 2 distant gentle wood-pigeon coos (510-590 Hz)
    for coo_t, coo_pan in [(4.9, -0.45), (14.6, 0.52)]:
        g_l = float(np.cos((coo_pan + 1.0) * 0.25 * np.pi))
        g_r = float(np.sin((coo_pan + 1.0) * 0.25 * np.pi))
        for off, sdur, f_a, f_b in [(0.0, 0.34, 520.0, 585.0), (0.42, 0.26, 565.0, 515.0)]:
            i0 = int((coo_t + off) * SR)
            i1 = min(n, i0 + int(sdur * SR))
            if i1 > i0:
                t_loc = np.linspace(0.0, (i1 - i0) / SR, i1 - i0, endpoint=False, dtype=np.float32)
                coo = _bird_syllable(t_loc, f_a, f_b, sdur, trill_hz=0.0) * 0.085
                stereo[i0:i1, 0] += coo * g_l
                stereo[i0:i1, 1] += coo * g_r

    return _wrap_crossfade(stereo, 1.2)


def _place_stereo_call(stereo, t_start, signal, pan):
    n = stereo.shape[0]
    i0 = int(t_start * SR)
    i1 = min(n, i0 + len(signal))
    if i1 <= i0:
        return
    sig = signal[: i1 - i0]
    g_l = float(np.cos((pan + 1.0) * 0.25 * np.pi))
    g_r = float(np.sin((pan + 1.0) * 0.25 * np.pi))
    stereo[i0:i1, 0] += sig * g_l
    stereo[i0:i1, 1] += sig * g_r

    # Two soft delayed opposite-channel reflections for open woodland space
    for delay_s, refl_gain in [(0.085, 0.14), (0.165, 0.065)]:
        ri0 = i0 + int(delay_s * SR)
        ri1 = min(n, ri0 + len(sig))
        if ri1 > ri0:
            rsig = sig[: ri1 - ri0]
            stereo[ri0:ri1, 0] += rsig * g_r * refl_gain
            stereo[ri0:ri1, 1] += rsig * g_l * refl_gain


def _natural_bird_note(
    dur,
    freq_knots,
    rng,
    vibrato_hz=0.0,
    vibrato_depth_hz=0.0,
    am_hz=0.0,
    am_depth=0.0,
    h2_gain=0.16,
    h3_gain=0.05,
    breath_gain=0.04,
    breath_band=(1200.0, 4200.0),
    attack_pow=0.75,
    release_pow=1.35,
):
    n = max(16, int(dur * SR))
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    u = np.linspace(0.0, 1.0, n, endpoint=False, dtype=np.float32)

    knot_u = np.linspace(0.0, 1.0, len(freq_knots), dtype=np.float32)
    freq = np.interp(u, knot_u, np.asarray(freq_knots, dtype=np.float32)).astype(np.float32)
    if vibrato_hz > 0.0 and vibrato_depth_hz > 0.0:
        vib_env = np.sin(np.pi * u) ** 0.7
        freq = freq + vibrato_depth_hz * vib_env * np.sin(2.0 * np.pi * vibrato_hz * t)

    phase = np.cumsum(2.0 * np.pi * np.maximum(80.0, freq) / SR, dtype=np.float64)
    tone = (
        np.sin(phase)
        + h2_gain * np.sin(2.0 * phase + 0.25)
        + h3_gain * np.sin(3.0 * phase)
    ).astype(np.float32)

    if breath_gain > 0.0:
        breath = _bandpass_fft(rng.standard_normal(n), breath_band[0], breath_band[1])
        tone = tone + breath * breath_gain

    env = (np.sin(np.pi * u) ** attack_pow) * ((1.0 - u * 0.45) ** release_pow)
    if am_hz > 0.0 and am_depth > 0.0:
        env = env * ((1.0 - am_depth) + am_depth * (0.5 + 0.5 * np.sin(2.0 * np.pi * am_hz * t)))

    return _fade_edges((tone * env).astype(np.float32), fade_in_s=0.008, fade_out_s=0.018)


def make_bird_songbird():
    """1.35s stereo one-shot: woodland thrush / blackbird with 3 liquid flute-like notes."""
    dur = 1.35
    n = int(dur * SR)
    stereo = np.zeros((n, 2), dtype=np.float32)
    rng = np.random.default_rng(611)

    notes = [
        (0.04, 0.24, [2250.0, 2640.0, 2880.0], 0.0, 0.0, 0.85),
        (0.36, 0.28, [2760.0, 2540.0, 2320.0], 7.5, 42.0, 0.92),
        (0.73, 0.34, [2480.0, 3080.0, 2840.0], 5.5, 28.0, 1.00),
    ]
    for t0, ndur, knots, vib_hz, vib_depth, gain in notes:
        sig = _natural_bird_note(
            ndur,
            knots,
            rng,
            vibrato_hz=vib_hz,
            vibrato_depth_hz=vib_depth,
            h2_gain=0.14,
            h3_gain=0.04,
            breath_gain=0.035,
            breath_band=(1800.0, 4200.0),
        ) * gain
        _place_stereo_call(stereo, t0, sig, pan=-0.35)

    return _fade_edges(stereo, fade_in_s=0.01, fade_out_s=0.04)


def make_bird_pigeon():
    """1.85s stereo one-shot: distant wood pigeon with 3 warm, low resonant coos."""
    dur = 1.85
    n = int(dur * SR)
    stereo = np.zeros((n, 2), dtype=np.float32)
    rng = np.random.default_rng(612)

    coos = [
        (0.05, 0.36, [475.0, 540.0, 510.0], 0.78),
        (0.50, 0.44, [520.0, 580.0, 495.0], 0.95),
        (1.04, 0.40, [505.0, 478.0, 455.0], 0.82),
    ]
    for t0, ndur, knots, gain in coos:
        sig = _natural_bird_note(
            ndur,
            knots,
            rng,
            vibrato_hz=4.2,
            vibrato_depth_hz=7.0,
            h2_gain=0.18,
            h3_gain=0.03,
            breath_gain=0.06,
            breath_band=(320.0, 980.0),
            attack_pow=0.95,
            release_pow=1.2,
        ) * gain
        _place_stereo_call(stereo, t0, sig, pan=0.42)

    return _fade_edges(stereo, fade_in_s=0.015, fade_out_s=0.05)


def make_bird_warbler():
    """1.25s stereo one-shot: meadow warbler / robin with crisp chips and rolling trill."""
    dur = 1.25
    n = int(dur * SR)
    stereo = np.zeros((n, 2), dtype=np.float32)
    rng = np.random.default_rng(613)

    phrases = [
        (0.03, 0.11, [3100.0, 3680.0], 0.0, 0.0, 0.0, 0.0, 0.84),
        (0.20, 0.12, [3280.0, 3820.0], 0.0, 0.0, 0.0, 0.0, 0.90),
        (0.39, 0.34, [3650.0, 3450.0, 3250.0], 28.0, 145.0, 26.0, 0.24, 1.00),
        (0.81, 0.18, [3420.0, 3220.0, 3050.0], 0.0, 0.0, 0.0, 0.0, 0.78),
    ]
    for t0, ndur, knots, vib_hz, vib_depth, am_hz, am_depth, gain in phrases:
        sig = _natural_bird_note(
            ndur,
            knots,
            rng,
            vibrato_hz=vib_hz,
            vibrato_depth_hz=vib_depth,
            am_hz=am_hz,
            am_depth=am_depth,
            h2_gain=0.12,
            h3_gain=0.05,
            breath_gain=0.045,
            breath_band=(2400.0, 5600.0),
            attack_pow=0.65,
            release_pow=1.4,
        ) * gain
        _place_stereo_call(stereo, t0, sig, pan=-0.12)

    return _fade_edges(stereo, fade_in_s=0.008, fade_out_s=0.04)


def make_ambient_wind():
    """14s stereo seamless loop: gentle wind gusts and soft rustling tree leaves."""
    dur = 14.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(801)

    gust_l = 0.45 + 0.55 * (0.5 + 0.5 * np.sin(2.0 * np.pi * (1.0 / 7.0) * t))
    gust_r = 0.45 + 0.55 * (0.5 + 0.5 * np.sin(2.0 * np.pi * (1.0 / 7.0) * t + 0.8))
    leaf_mod = 0.35 + 0.65 * (0.5 + 0.5 * np.sin(2.0 * np.pi * (2.0 / 14.0) * t + 1.7))

    wind_l = _bandpass_fft(rng.standard_normal(n), 140.0, 540.0) * gust_l * 0.55
    wind_r = _bandpass_fft(rng.standard_normal(n), 140.0, 540.0) * gust_r * 0.55

    leaves_l = _bandpass_fft(rng.standard_normal(n), 620.0, 2600.0) * leaf_mod * gust_l * 0.22
    leaves_r = _bandpass_fft(rng.standard_normal(n), 620.0, 2600.0) * leaf_mod * gust_r * 0.22

    stereo = np.stack([wind_l + leaves_l, wind_r + leaves_r], axis=-1).astype(np.float32)
    return _wrap_crossfade(stereo, 1.5)


def make_ambient_fireplace():
    """8s mono seamless loop: warm hearth rumble, soft flame hiss, and scattered wood crackles."""
    dur = 8.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(901)

    flame_mod = 0.72 + 0.28 * np.sin(2.0 * np.pi * 0.375 * t) * np.cos(2.0 * np.pi * 0.625 * t)
    rumble = _bandpass_fft(rng.standard_normal(n), 65.0, 340.0) * flame_mod * 0.42
    hiss = _bandpass_fft(rng.standard_normal(n), 360.0, 1250.0) * flame_mod * 0.24

    # Scattered sharp wood crackles and ember pops
    crackles = np.zeros(n, dtype=np.float32)
    pop_times = rng.uniform(0.15, 7.65, size=56)
    for pt in pop_times:
        i0 = int(pt * SR)
        plen = int(rng.uniform(0.008, 0.022) * SR)
        i1 = min(n, i0 + plen)
        if i1 <= i0:
            continue
        dt = np.linspace(0.0, (i1 - i0) / SR, i1 - i0, endpoint=False, dtype=np.float32)
        decay = float(rng.uniform(0.003, 0.009))
        pop_amp = float(rng.uniform(0.35, 0.95))
        burst = rng.standard_normal(i1 - i0).astype(np.float32) * np.exp(-dt / decay) * pop_amp
        crackles[i0:i1] += burst

    crackles = _bandpass_fft(crackles, 1400.0, 7500.0) * 0.85
    return _wrap_crossfade(rumble + hiss + crackles, 0.8)


def make_hit_impact():
    """Sword-on-armor crunch: tight metallic clang + heavy body thud."""
    dur = 0.24
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1001)

    thud = _bandpass_fft(rng.standard_normal(n), 80.0, 240.0) * np.exp(-t / 0.032) * 0.85
    clang = _bandpass_fft(rng.standard_normal(n), 1100.0, 3800.0) * np.exp(-t / 0.028) * 0.90
    ring = (
        np.sin(2.0 * np.pi * 1920.0 * t) * 0.14
        + np.sin(2.0 * np.pi * 2840.0 * t) * 0.09
    ) * np.exp(-t / 0.045)
    return _fade_edges(thud + clang + ring)


def make_player_hurt():
    """Muffled heavy armor impact thud + plate rattle."""
    dur = 0.22
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1002)

    thud = _bandpass_fft(rng.standard_normal(n), 70.0, 220.0) * np.exp(-t / 0.038) * 0.95
    rattle = _bandpass_fft(rng.standard_normal(n) ** 3, 1600.0, 3600.0) * np.exp(-t / 0.045) * 0.40
    return _fade_edges(thud + rattle)


def make_shield_block():
    """Crisp heavy shield deflection: solid low impact thump + bright metallic clang and steel ring."""
    dur = 0.34
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1005)

    thump = _bandpass_fft(rng.standard_normal(n), 90.0, 260.0) * np.exp(-t / 0.026) * 0.90
    clang = _bandpass_fft(rng.standard_normal(n), 1200.0, 4600.0) * np.exp(-t / 0.032) * 0.95
    ring = (
        np.sin(2.0 * np.pi * 1480.0 * t) * 0.24 * np.exp(-t / 0.085)
        + np.sin(2.0 * np.pi * 2340.0 * t) * 0.16 * np.exp(-t / 0.068)
        + np.sin(2.0 * np.pi * 3420.0 * t) * 0.10 * np.exp(-t / 0.048)
    )
    return _fade_edges(thump + clang + ring)


def make_shield_raise():
    """Quick leather/armored guard snap as the knight raises the shield."""
    dur = 0.16
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1006)

    whoosh = _bandpass_fft(rng.standard_normal(n), 350.0, 1500.0) * np.exp(-t / 0.042) * 0.65
    click = _bandpass_fft(rng.standard_normal(n) ** 3, 2000.0, 4400.0) * np.exp(-np.maximum(0.0, t - 0.025) / 0.018) * (t >= 0.025) * 0.45
    return _fade_edges(whoosh + click)


def make_enemy_death():
    """Armored warrior collapse: chainmail stagger + heavy ground impact at 0.28s."""
    dur = 0.55
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1003)

    # Stagger chainmail rattle (0.02..0.28s)
    rattle_env = np.exp(-np.maximum(0.0, t - 0.02) / 0.16) * (t >= 0.02)
    rattle = _bandpass_fft(rng.standard_normal(n) ** 3, 1800.0, 5600.0) * rattle_env * 0.35

    # Ground collapse thud at 0.27s
    dt = np.maximum(0.0, t - 0.27)
    mask = (t >= 0.27).astype(np.float32)
    thud = _bandpass_fft(rng.standard_normal(n), 60.0, 210.0) * np.exp(-dt / 0.055) * mask * 0.95
    clatter = _bandpass_fft(rng.standard_normal(n), 800.0, 2900.0) * np.exp(-dt / 0.045) * mask * 0.55
    return _fade_edges(rattle + thud + clatter)


def make_equip_armor():
    """Leather strap snap + crisp metallic steel plate lock-in."""
    dur = 0.38
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1004)

    # Strap tighten/snap at 0.02s
    snap = _bandpass_fft(rng.standard_normal(n), 450.0, 1800.0) * np.exp(-t / 0.025) * 0.65

    # Plate lock-in clink at 0.14s
    dt = np.maximum(0.0, t - 0.14)
    mask = (t >= 0.14).astype(np.float32)
    lock = _bandpass_fft(rng.standard_normal(n), 1500.0, 4800.0) * np.exp(-dt / 0.028) * mask * 0.80
    shimmer = (
        np.sin(2.0 * np.pi * 2460.0 * dt) * 0.16
        + np.sin(2.0 * np.pi * 3690.0 * dt) * 0.10
    ) * np.exp(-dt / 0.065) * mask
    return _fade_edges(snap + lock + shimmer)


def make_war_cry(variant=1):
    """Fierce medieval warrior attack shout using formant-filtered glottal pulse train."""
    dur = 0.42 if variant != 2 else 0.48
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1100 + variant)

    base_f0 = {1: 128.0, 2: 112.0, 3: 142.0}[variant]
    # Pitch rises sharply into shout apex, then falls slightly with grit
    f0 = base_f0 * (1.0 + 0.34 * np.sin(np.pi * np.minimum(1.0, t / (dur * 0.72))) - 0.18 * (t / dur))
    vib = 1.0 + 0.025 * np.sin(2.0 * np.pi * 26.0 * t)
    phase = np.cumsum(2.0 * np.pi * (f0 * vib) / SR)

    # Rich glottal-like harmonic buzz + subharmonic growl
    glottal = (
        0.55 * np.sin(phase)
        + 0.42 * np.sin(2.0 * phase)
        + 0.28 * np.sin(3.0 * phase)
        + 0.18 * np.sin(4.0 * phase)
        + 0.12 * np.sin(5.0 * phase)
        + 0.18 * np.sin(0.5 * phase)
    )
    rasp = _bandpass_fft(rng.standard_normal(n), 750.0, 2900.0) * 0.65
    voice_raw = glottal * (1.0 + 0.30 * rasp) + rasp * 0.32

    # Open warrior vowel formants ("RAAH!" / "HYAAH!" / "GRAAH!")
    f1 = _bandpass_fft(voice_raw, 560.0 + variant * 40.0, 920.0 + variant * 45.0) * 0.90
    f2 = _bandpass_fft(voice_raw, 1180.0 + variant * 70.0, 1780.0 + variant * 80.0) * 0.65
    f3 = _bandpass_fft(voice_raw, 2350.0, 3300.0) * 0.32

    attack = np.minimum(1.0, t / 0.032)
    decay = np.exp(-np.maximum(0.0, t - 0.14) / (dur * 0.36))
    shout = (f1 + f2 + f3) * attack * decay

    # Subtle helmet/chest armor resonance on exclamation onset
    clang = _bandpass_fft(rng.standard_normal(n), 1400.0, 3400.0) * np.exp(-t / 0.04) * 0.14
    return _fade_edges(shout + clang)


def make_pickup_heart():
    """Warm crystalline harp chord + soft heartbeat thump on ruby heart pickup."""
    dur = 0.46
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)

    pulse = np.sin(2.0 * np.pi * 88.0 * t) * np.exp(-t / 0.055) * 0.45
    freqs = [523.25, 659.25, 783.99, 1046.50]  # C5 major arpeggio shimmer
    chime = np.zeros(n, dtype=np.float32)
    for idx, freq in enumerate(freqs):
        onset = idx * 0.042
        dt = np.maximum(0.0, t - onset)
        mask = (t >= onset).astype(np.float32)
        tone = (
            np.sin(2.0 * np.pi * freq * dt) * 0.72
            + np.sin(2.0 * np.pi * freq * 2.0 * dt) * 0.18
        ) * np.exp(-dt / 0.14) * np.minimum(1.0, dt / 0.008) * mask
        chime += tone
    return _fade_edges(pulse + chime * 0.55)


def make_meditate_loop():
    """Seamless 4.0s deep bronze singing bowl & golden harmonic hum for warrior meditation."""
    dur = 4.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1201)

    # Periodic integer-cycle frequencies over 4.0s for seamless looping
    lfo = 0.85 + 0.15 * np.sin(2.0 * np.pi * 0.5 * t)
    lfo2 = 0.82 + 0.18 * np.sin(2.0 * np.pi * 0.75 * t + 1.1)
    bowl = (
        np.sin(2.0 * np.pi * 110.0 * t) * 0.52 * lfo
        + np.sin(2.0 * np.pi * 220.0 * t) * 0.30 * lfo2
        + np.sin(2.0 * np.pi * 330.0 * t) * 0.16 * lfo
        + np.sin(2.0 * np.pi * 550.0 * t) * 0.07 * lfo2
    )
    shimmer = _bandpass_fft(rng.standard_normal(n), 420.0, 960.0) * (0.08 * lfo2)
    return _wrap_crossfade(bowl + shimmer, fade_s=0.35)


def make_power_up():
    """Heroic ascending golden chord + resonant steel-bell chime on Power Level up."""
    dur = 0.82
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1301)

    whoosh = _bandpass_fft(rng.standard_normal(n), 380.0, 2200.0) * np.minimum(1.0, t / 0.08) * np.exp(-t / 0.22) * 0.35
    chord_freqs = [293.66, 440.0, 587.33, 880.0, 1174.66]  # D4-A4-D5-A5-D6 heroic triad/octave
    chord = np.zeros(n, dtype=np.float32)
    for idx, freq in enumerate(chord_freqs):
        onset = idx * 0.055
        dt = np.maximum(0.0, t - onset)
        mask = (t >= onset).astype(np.float32)
        voice = (
            np.sin(2.0 * np.pi * freq * dt) * 0.68
            + np.sin(2.0 * np.pi * freq * 1.5 * dt) * 0.16
            + np.sin(2.0 * np.pi * freq * 2.0 * dt) * 0.14
        ) * np.minimum(1.0, dt / 0.012) * np.exp(-dt / 0.36) * mask
        chord += voice
    return _fade_edges(whoosh + chord * 0.42)


def make_apocalipsis_blast():
    """Remastered 1.65s Argentum Online Apocalipsis: twin spark swoosh, ignition punch, skull roar, ember tail."""
    dur = 1.65
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1401)

    # 0.00-0.24s: Twin converging arcane spark swooshes
    spark_env = np.exp(-((t - 0.12) / 0.085) ** 2) * (t < 0.28)
    spark_f = 520.0 + 1350.0 * np.clip(t / 0.22, 0.0, 1.0)
    spark_phase = np.cumsum(2.0 * np.pi * spark_f / SR)
    sparks = (
        np.sin(spark_phase) * 0.35
        + _bandpass_fft(rng.standard_normal(n), 1100.0, 3800.0) * 0.45
    ) * spark_env

    # 0.22-0.70s: Deep sub-bass ignition punch + ascending fire column whoosh
    ign_dt = np.maximum(0.0, t - 0.21)
    ign_mask = (t >= 0.21).astype(np.float32)
    sub_f = 135.0 * np.exp(-ign_dt / 0.14) + 46.0
    sub_phase = np.cumsum(2.0 * np.pi * sub_f / SR)
    sub_punch = np.sin(sub_phase) * np.exp(-ign_dt / 0.24) * np.minimum(1.0, ign_dt / 0.008) * ign_mask

    whoosh_env = np.minimum(1.0, ign_dt / 0.06) * np.exp(-ign_dt / 0.32) * ign_mask
    whoosh_fire = _bandpass_fft(rng.standard_normal(n), 220.0, 1850.0) * whoosh_env * 0.72

    # 0.68-1.10s: Demonic fiery skull eruption roar (resonant low-mid harmonics + crackling fire)
    roar_dt = np.maximum(0.0, t - 0.68)
    roar_mask = (t >= 0.68).astype(np.float32)
    roar_env = np.minimum(1.0, roar_dt / 0.045) * np.exp(-roar_dt / 0.28) * roar_mask
    roar_f = 92.0 - 24.0 * np.clip(roar_dt / 0.42, 0.0, 1.0) + 7.0 * np.sin(2.0 * np.pi * 19.0 * t)
    roar_phase = np.cumsum(2.0 * np.pi * roar_f / SR)
    roar_tone = (
        0.55 * np.sin(roar_phase)
        + 0.38 * np.sin(2.0 * roar_phase + 0.7 * np.sin(roar_phase))
        + 0.24 * np.sin(3.0 * roar_phase)
    )
    roar_noise = _bandpass_fft(rng.standard_normal(n), 180.0, 2600.0) * 0.75
    roar = (roar_tone * 0.48 + roar_noise) * roar_env

    # 1.00-1.65s: Cascading molten ember sizzle and fading crackle tail
    tail_dt = np.maximum(0.0, t - 0.98)
    tail_mask = (t >= 0.98).astype(np.float32)
    tail_env = np.minimum(1.0, tail_dt / 0.05) * np.exp(-tail_dt / 0.30) * tail_mask
    crackle_impulses = (rng.random(n) > 0.986).astype(np.float32) * rng.uniform(0.4, 1.0, size=n).astype(np.float32)
    crackle = _bandpass_fft(crackle_impulses, 1800.0, 6200.0) * 2.2
    sizzle = _bandpass_fft(rng.standard_normal(n), 1400.0, 5200.0) * 0.34
    tail = (crackle + sizzle) * tail_env

    mix = sparks * 0.52 + sub_punch * 0.85 + whoosh_fire * 0.78 + roar * 0.95 + tail * 0.65
    return _fade_edges(mix, fade_in_s=0.004, fade_out_s=0.04)


def make_portal_loop():
    """Seamless 4.0s ethereal blue arcane vortex hum with crystalline shimmer and airy swirl."""
    dur = 4.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1501)

    # Integer-cycle frequencies over 4.0s for seamless crossfade looping
    lfo_a = 0.82 + 0.18 * np.sin(2.0 * np.pi * 0.50 * t)
    lfo_b = 0.80 + 0.20 * np.sin(2.0 * np.pi * 0.75 * t + 1.3)
    lfo_c = 0.75 + 0.25 * np.sin(2.0 * np.pi * 1.25 * t + 2.4)

    # Soft Dsus2/add9 ethereal chord (D4=293.75, A4=440.0, E5=659.25, F#5=740.0) rounded to 0.25 Hz grid
    pad = (
        np.sin(2.0 * np.pi * 146.75 * t) * 0.34 * lfo_a
        + np.sin(2.0 * np.pi * 293.75 * t) * 0.28 * lfo_b
        + np.sin(2.0 * np.pi * 440.00 * t) * 0.20 * lfo_a
        + np.sin(2.0 * np.pi * 659.25 * t) * 0.11 * lfo_c
        + np.sin(2.0 * np.pi * 740.00 * t) * 0.07 * lfo_b
    )
    # Gentle high crystalline shimmer
    shimmer_tones = (
        np.sin(2.0 * np.pi * 1174.75 * t) * 0.045 * (0.6 + 0.4 * np.sin(2.0 * np.pi * 1.5 * t))
        + np.sin(2.0 * np.pi * 1480.00 * t) * 0.032 * (0.6 + 0.4 * np.cos(2.0 * np.pi * 1.0 * t))
    )
    airy_swirl = _bandpass_fft(rng.standard_normal(n), 320.0, 1450.0) * (0.14 * lfo_b)
    return _wrap_crossfade(pad + shimmer_tones + airy_swirl, fade_s=0.40)


def make_portal_teleport():
    """1.35s dreamy arcane warp: sweeping spatial whoosh, ascending crystalline chimes, warm release."""
    dur = 1.35
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1502)

    # Warm resonant sub-swell at onset
    sub_f = 128.0 + 95.0 * np.sin(np.pi * np.clip(t / 0.55, 0.0, 1.0)) - 38.0 * np.clip(t / dur, 0.0, 1.0)
    sub_phase = np.cumsum(2.0 * np.pi * sub_f / SR)
    sub_swell = np.sin(sub_phase) * np.minimum(1.0, t / 0.04) * np.exp(-t / 0.42) * 0.48

    # Sweeping ethereal bandpass whoosh (rising into warp midpoint then fading smoothly)
    whoosh_env = np.minimum(1.0, t / 0.09) * np.exp(-np.maximum(0.0, t - 0.16) / 0.34)
    low_air = _bandpass_fft(rng.standard_normal(n), 280.0, 1300.0) * 0.52
    high_air = _bandpass_fft(rng.standard_normal(n), 1500.0, 4600.0) * (0.38 * np.sin(np.pi * np.clip(t / 0.85, 0.0, 1.0)))
    whoosh = (low_air + high_air) * whoosh_env

    # Ascending crystalline arpeggio chimes (D5-F#5-A5-D6-E6-A6)
    chime_freqs = [587.33, 739.99, 880.00, 1174.66, 1318.51, 1760.00]
    chimes = np.zeros(n, dtype=np.float32)
    for idx, freq in enumerate(chime_freqs):
        onset = 0.03 + idx * 0.068
        dt = np.maximum(0.0, t - onset)
        mask = (t >= onset).astype(np.float32)
        bell = (
            np.sin(2.0 * np.pi * freq * dt) * 0.68
            + np.sin(2.0 * np.pi * freq * 2.0 * dt) * 0.22
            + np.sin(2.0 * np.pi * freq * 3.0 * dt) * 0.08
        ) * np.minimum(1.0, dt / 0.010) * np.exp(-dt / 0.38) * mask
        chimes += bell

    return _fade_edges(sub_swell + whoosh * 0.72 + chimes * 0.36, fade_in_s=0.006, fade_out_s=0.06)


def make_pigeon_wing_flap():
    """0.64s rapid pigeon takeoff wing-clap snaps + airy feather whoosh (zero pure sine tones)."""
    dur = 0.64
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(1601)

    # 5 rapid accelerating-then-fading wingbeats (typical startled pigeon clap-flutter)
    beat_times = [0.025, 0.115, 0.215, 0.335, 0.470]
    beat_amps = [1.00, 0.88, 0.72, 0.52, 0.32]
    out = np.zeros(n, dtype=np.float32)

    for idx, (t0, amp) in enumerate(zip(beat_times, beat_amps)):
        dt = np.maximum(0.0, t - t0)
        mask = (t >= t0).astype(np.float32)

        # Crisp feather clap transient at top of stroke
        clap_env = np.minimum(1.0, dt / 0.0025) * np.exp(-dt / 0.016) * mask
        clap = _bandpass_fft(rng.standard_normal(n), 1150.0, 4400.0) * clap_env * 0.78

        # Broad airy downstroke feather whoosh
        whoosh_u = np.clip(dt / 0.075, 0.0, 1.0)
        whoosh_env = np.sin(np.pi * whoosh_u) * (dt < 0.075).astype(np.float32) * mask
        whoosh_low = _bandpass_fft(rng.standard_normal(n), 190.0 + idx * 18.0, 820.0)
        whoosh_air = _bandpass_fft(rng.standard_normal(n), 780.0, 2600.0) * 0.55
        whoosh = (whoosh_low + whoosh_air) * whoosh_env * 0.85

        out += (clap + whoosh) * amp

    return _fade_edges(out, fade_in_s=0.004, fade_out_s=0.035)


def make_bow_draw():
    """Clear taut yew-wood tension creaks and braided bowstring stretch (~0.65s)."""
    dur = 0.65
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(701)
    u = np.clip(t / dur, 0.0, 1.0)
    env = (np.sin(np.pi * u) ** 0.55) * np.minimum(1.0, t / 0.025)

    # Organic micro-ratchet wood creaks as stave bends under draw
    ratchet = 0.45 + 0.55 * np.maximum(0.0, np.sin(2.0 * np.pi * (9.0 + 11.0 * u) * t))
    creak = _bandpass_fft(rng.standard_normal(n), 240.0, 920.0) * ratchet * 0.90
    string_friction = _bandpass_fft(rng.standard_normal(n), 1200.0, 3600.0) * (0.48 + 0.35 * u)
    wood_res_f = 85.0 + 70.0 * u
    wood_phase = 2.0 * np.pi * np.cumsum(wood_res_f) / SR
    resonance = (0.30 * np.sin(wood_phase) + 0.14 * np.sin(2.0 * wood_phase)) * (0.65 + 0.35 * ratchet)
    return _fade_edges((creak + string_friction + resonance) * env, fade_in_s=0.012, fade_out_s=0.04)


def make_bow_release():
    """Authoritative bowstring twang, limb snap, and high-velocity arrow air-rip (~0.42s)."""
    dur = 0.42
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(702)
    twang = (
        0.60 * np.sin(2.0 * np.pi * 132.0 * t) * np.exp(-t / 0.095)
        + 0.38 * np.sin(2.0 * np.pi * 264.0 * t) * np.exp(-t / 0.055)
        + 0.22 * np.sin(2.0 * np.pi * 396.0 * t) * np.exp(-t / 0.032)
    )
    snap = _bandpass_fft(rng.standard_normal(n), 450.0, 2100.0) * np.exp(-t / 0.026) * 0.85
    air_rip_u = np.exp(-t / 0.14)
    whistle_f = 2900.0 * np.exp(-t * 2.2) + 1250.0
    whistle_tone = 0.18 * np.sin(2.0 * np.pi * np.cumsum(whistle_f) / SR) * np.exp(-t / 0.16)
    feather_zip = _bandpass_fft(rng.standard_normal(n), 1600.0, 5800.0) * air_rip_u * 0.88
    return _fade_edges(twang + snap + feather_zip + whistle_tone, fade_in_s=0.002, fade_out_s=0.03)


def make_bow_bash():
    """Heavy wooden bow-stave melee sweep whoosh (~0.38s, no metallic ring)."""
    dur = 0.38
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(705)
    raw = rng.standard_normal(n)
    low_air = _bandpass_fft(raw, 180.0, 580.0)
    mid_air = _bandpass_fft(raw, 520.0, 1450.0)
    w_peak = np.exp(-((t - 0.17) / 0.065) ** 2)
    w_tail = np.exp(-((t - 0.23) / 0.075) ** 2) * 0.65
    wood_whuff = 0.16 * np.sin(2.0 * np.pi * (145.0 - 40.0 * (t / dur)) * t) * w_peak
    return _fade_edges(low_air * (w_peak + w_tail) * 0.95 + mid_air * w_peak * 0.85 + wood_whuff, fade_in_s=0.005, fade_out_s=0.025)


def make_arrow_fly_loop():
    """Seamless 0.60s 3D aerodynamic arrow whistle + fletching air-shear whoosh."""
    dur = 0.60
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(706)
    raw = rng.standard_normal(n)
    # Integer-cycle flutter over 0.60s (5 Hz and 8.33 Hz -> cycles 3 and 5)
    flutter = 0.72 + 0.18 * np.sin(2.0 * np.pi * (3.0 / dur) * t) + 0.10 * np.cos(2.0 * np.pi * (5.0 / dur) * t + 0.8)
    whistle_band_a = _bandpass_fft(raw, 2150.0, 2950.0) * 0.85
    whistle_band_b = _bandpass_fft(rng.standard_normal(n), 3300.0, 4300.0) * 0.65
    air_rush = _bandpass_fft(rng.standard_normal(n), 950.0, 5200.0) * 0.78
    aero_hum = 0.10 * np.sin(2.0 * np.pi * (2400.0 / 1.0) * t) * (0.55 + 0.45 * np.sin(2.0 * np.pi * (3.0 / dur) * t))
    buf = (whistle_band_a + whistle_band_b + air_rush + aero_hum) * flutter
    return _wrap_crossfade(buf, fade_s=0.08)


def make_arrow_impact():
    """Solid arrow strike thwack + realistic shaft wobble twang (~0.28s)."""
    dur = 0.28
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(707)
    thump = _bandpass_fft(rng.standard_normal(n), 110.0, 380.0) * np.exp(-t / 0.022) * 1.05
    bite = _bandpass_fft(rng.standard_normal(n), 1100.0, 3600.0) * np.exp(-t / 0.014) * 0.80
    shaft_rattle = (
        0.38 * np.sin(2.0 * np.pi * 165.0 * t) + 0.22 * np.sin(2.0 * np.pi * 310.0 * t)
    ) * (0.65 + 0.35 * np.sin(2.0 * np.pi * 24.0 * t)) * np.exp(-t / 0.075)
    return _fade_edges(thump + bite + shaft_rattle, fade_in_s=0.002, fade_out_s=0.02)


def make_arrow_hit_tree():
    """Arrow lodging into solid tree timber: resonant wood thock, fiber split, shaft wobble."""
    dur = 0.36
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(711)
    attack = np.clip(t / 0.0015, 0.0, 1.0)
    log_thump = _bandpass_fft(rng.standard_normal(n), 135.0, 310.0) * np.exp(-t / 0.026) * 1.10
    wood_body = (
        0.48 * np.sin(2.0 * np.pi * 190.0 * t)
        + 0.28 * np.sin(2.0 * np.pi * 365.0 * t)
    ) * np.exp(-t / 0.045)
    splinter = _bandpass_fft(rng.standard_normal(n), 1100.0, 3400.0) * np.exp(-t / 0.015) * 0.90
    dt_wob = np.maximum(0.0, t - 0.012)
    wob_mask = (t >= 0.012).astype(np.float32)
    shaft_wobble = (
        0.42 * np.sin(2.0 * np.pi * 148.0 * dt_wob) + 0.24 * np.sin(2.0 * np.pi * 295.0 * dt_wob)
    ) * (0.62 + 0.38 * np.sin(2.0 * np.pi * 26.0 * dt_wob)) * np.exp(-dt_wob / 0.095) * wob_mask
    return _fade_edges((log_thump + wood_body + splinter) * attack + shaft_wobble, fade_in_s=0.002, fade_out_s=0.025)


def make_arrow_hit_ground():
    """Arrow sticking into meadow earth/turf: heavy damped sub-earth thud + soil grit."""
    dur = 0.26
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(712)
    attack = np.clip(t / 0.003, 0.0, 1.0)
    earth_thud = _bandpass_fft(rng.standard_normal(n), 55.0, 175.0) * np.exp(-t / 0.032) * 1.15
    soil_grit = _bandpass_fft(rng.standard_normal(n) ** 3, 420.0, 1700.0) * np.exp(-t / 0.036) * 0.85
    grass_brush = _bandpass_fft(rng.standard_normal(n), 2200.0, 5400.0) * np.exp(-t / 0.038) * 0.42
    low_settle = 0.32 * np.sin(2.0 * np.pi * 95.0 * t) * np.exp(-t / 0.030)
    return _fade_edges((earth_thud + soil_grit + grass_brush + low_settle) * attack, fade_in_s=0.002, fade_out_s=0.02)


def make_arrow_hit_armor():
    """Arrow striking steel armor plate: sharp steel bite, inharmonic plate clang, cavity boom."""
    dur = 0.42
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(713)
    attack = np.clip(t / 0.001, 0.0, 1.0)
    steel_bite = _bandpass_fft(rng.standard_normal(n), 1800.0, 6800.0) * np.exp(-t / 0.014) * 0.95
    cavity_boom = _bandpass_fft(rng.standard_normal(n), 210.0, 480.0) * np.exp(-t / 0.035) * 0.65
    plate_modes = [
        (740.0, 0.160, 0.48),
        (1170.0, 0.130, 0.40),
        (1575.0, 0.105, 0.34),
        (2140.0, 0.080, 0.28),
        (2770.0, 0.060, 0.22),
        (4350.0, 0.040, 0.15),
    ]
    clang = np.zeros(n, dtype=np.float32)
    fm = 0.35 * np.sin(2.0 * np.pi * 380.0 * t) * np.exp(-t / 0.035)
    for freq, dec, amp in plate_modes:
        clang += np.sin(2.0 * np.pi * freq * t + fm) * np.exp(-t / dec) * amp
    return _fade_edges((steel_bite + cavity_boom + clang) * attack, fade_in_s=0.001, fade_out_s=0.03)


def make_arrow_hit_flesh():
    """Arrow piercing flesh: meaty soft-tissue punch, wet tear transient, muffled settle."""
    dur = 0.24
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(714)
    attack = np.clip(t / 0.002, 0.0, 1.0)
    punch = _bandpass_fft(rng.standard_normal(n), 75.0, 240.0) * np.exp(-t / 0.036) * 1.15
    slap = _bandpass_fft(rng.standard_normal(n), 380.0, 1150.0) * np.exp(-t / 0.018) * 0.90
    pierce_f = 2400.0 * np.exp(-t * 18.0) + 650.0
    wet_pierce = (
        _bandpass_fft(rng.standard_normal(n), 1400.0, 4200.0) * 0.65
        + 0.24 * np.sin(2.0 * np.pi * np.cumsum(pierce_f) / SR)
    ) * np.exp(-t / 0.022)
    dt2 = np.maximum(0.0, t - 0.028)
    settle = _bandpass_fft(rng.standard_normal(n), 260.0, 900.0) * np.exp(-dt2 / 0.025) * (t >= 0.028).astype(np.float32) * 0.52
    return _fade_edges((punch + slap + wet_pierce) * attack + settle, fade_in_s=0.002, fade_out_s=0.02)


def make_arrow_hit_stone():
    """Arrow ricocheting off rock/stone: crisp granite crack, rock knock, flint glint."""
    dur = 0.28
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(715)
    attack = np.clip(t / 0.001, 0.0, 1.0)
    crack = _bandpass_fft(rng.standard_normal(n), 1600.0, 6200.0) * np.exp(-t / 0.012) * 1.05
    knock = _bandpass_fft(rng.standard_normal(n), 220.0, 560.0) * np.exp(-t / 0.018) * 0.88
    glint = (0.34 * np.sin(2.0 * np.pi * 3200.0 * t) + 0.24 * np.sin(2.0 * np.pi * 5100.0 * t)) * np.exp(-t / 0.026)
    return _fade_edges((crack + knock + glint) * attack, fade_in_s=0.001, fade_out_s=0.02)


def make_magic_charge():
    """Mystical harmonic arcane shimmer hum (~0.90s loopable)."""
    dur = 0.90
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(703)
    # Seamless integer-cycle frequencies for clean looping
    base = (
        0.38 * np.sin(2.0 * np.pi * 120.0 * t)
        + 0.28 * np.sin(2.0 * np.pi * 240.0 * t)
        + 0.20 * np.sin(2.0 * np.pi * 360.0 * t)
        + 0.14 * np.sin(2.0 * np.pi * 540.0 * t)
    )
    pulse = 0.72 + 0.28 * np.sin(2.0 * np.pi * (3.0 / dur) * t)
    shimmer = _bandpass_fft(rng.standard_normal(n), 1600.0, 4200.0) * 0.24
    return _fade_edges((base * pulse + shimmer), fade_in_s=0.025, fade_out_s=0.025)


def make_magic_cast():
    """Resonant arcane energy launch whoosh and chime burst (~0.45s)."""
    dur = 0.45
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(704)
    sweep_f = 620.0 * np.exp(-t * 3.8) + 140.0
    phase = 2.0 * np.pi * np.cumsum(sweep_f) / SR
    bolt = 0.60 * np.sin(phase) * np.exp(-t / 0.14)
    chime = (
        0.35 * np.sin(2.0 * np.pi * 880.0 * t)
        + 0.25 * np.sin(2.0 * np.pi * 1320.0 * t)
    ) * np.exp(-t / 0.18)
    whoosh = _bandpass_fft(rng.standard_normal(n), 900.0, 3800.0) * np.exp(-t / 0.12) * 0.65
    return _fade_edges(bolt + chime + whoosh, fade_in_s=0.003, fade_out_s=0.04)


def make_step_sand(variant):
    dur = 0.24
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(700 + variant * 17)

    # Soft muffled heel sink into loose sand
    freq_start = 118.0 + variant * 6.0
    thud = np.sin(2.0 * np.pi * (freq_start * t - 42.0 * t * t)) * np.exp(-t / 0.038) * 0.42

    # Dry granular quartz crunch (bandpassed noise shaped as two sub-phases: heel & toe slide)
    raw_a = rng.standard_normal(n).astype(np.float32)
    raw_b = rng.standard_normal(n).astype(np.float32)
    raw_c = rng.standard_normal(n).astype(np.float32)

    low_sand = _bandpass_fft(raw_a, 240.0, 920.0)
    mid_crunch = _bandpass_fft(raw_b, 1400.0, 4400.0)
    fine_grit = _bandpass_fft(raw_c, 4200.0, 9200.0)

    # Envelope: soft crunch peak + slightly longer sandy shift tail
    env_main = np.maximum(np.sin(np.clip(t / 0.16, 0.0, 1.0) * np.pi), 0.0) ** 1.25
    env_tail = np.exp(-((t - (0.09 + variant * 0.008)) / 0.068) ** 2)
    env_grit = np.clip(env_main * 0.72 + env_tail * 0.58, 0.0, 1.0)

    # Subtle micro-grain bursts so sand sounds tactile, not flat white noise
    grains = np.zeros(n, dtype=np.float32)
    for _ in range(42):
        pos = int(rng.uniform(0.01, 0.19) * SR)
        width = max(8, int(rng.uniform(0.0012, 0.0045) * SR))
        end = min(n, pos + width)
        grains[pos:end] += rng.uniform(0.35, 1.0) * np.hanning(end - pos).astype(np.float32)
    grain_layer = _bandpass_fft(rng.standard_normal(n).astype(np.float32) * (0.25 + grains), 2200.0, 7800.0) * 0.45

    sig = (
        thud
        + low_sand * env_main * 0.45
        + mid_crunch * env_grit * 0.68
        + fine_grit * env_tail * 0.42
        + grain_layer * env_grit
    )
    return _fade_edges(sig, fade_in_s=0.004, fade_out_s=0.025)


def make_ambient_lagoon_waves():
    dur = 12.0
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(790)

    # Deep gentle lakeside rumble + airy shoreline surf wash
    body_noise = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 75.0, 380.0)
    wash_noise = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 280.0, 2100.0)
    fizz_noise = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 1800.0, 6200.0)

    # Integer cycles inside 12s for seamless looping
    swell_a = 0.5 + 0.5 * np.sin(2.0 * np.pi * (2.0 / dur) * t + 0.3)
    swell_b = 0.5 + 0.5 * np.sin(2.0 * np.pi * (3.0 / dur) * t + 1.9)
    swell_c = 0.5 + 0.5 * np.sin(2.0 * np.pi * (5.0 / dur) * t + 4.1)

    wave_env = (swell_a ** 1.6) * 0.55 + (swell_b ** 2.0) * 0.32 + (swell_c ** 2.2) * 0.13
    fizz_env = (swell_a ** 2.8) * 0.62 + (swell_b ** 3.2) * 0.38

    sig = (
        body_noise * (0.28 + 0.48 * swell_a) * 0.55
        + wash_noise * (0.22 + 0.92 * wave_env) * 0.85
        + fizz_noise * (0.04 + 0.38 * fizz_env) * 0.42
    )
    return _wrap_crossfade(sig, fade_s=1.2)


def make_ambient_rain():
    dur = 6.0
    n = int(dur * SR)
    rng = np.random.default_rng(7701)

    # Layer 1: steady soft rainfall hiss (bandpass noise 1400..6200 Hz)
    hiss_l = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 1400.0, 6200.0)
    hiss_r = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 1450.0, 6100.0)

    # Layer 2: gentle woodland leaf patter (450..1600 Hz) with slow organic swell
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    swell = 0.85 + 0.15 * np.sin(2.0 * np.pi * t / dur * 2.0)
    patter_l = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 450.0, 1600.0) * swell
    patter_r = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 480.0, 1650.0) * (0.85 + 0.15 * np.sin(2.0 * np.pi * t / dur * 2.0 + 0.9))

    left = hiss_l * 0.56 + patter_l * 0.44
    right = hiss_r * 0.56 + patter_r * 0.44

    # Layer 3: subtle scattered individual droplet pings on leaves/water
    for _ in range(95):
        pos = int(rng.integers(0, n - int(0.06 * SR)))
        drop_len = int(rng.uniform(0.012, 0.036) * SR)
        dt = np.linspace(0.0, drop_len / SR, drop_len, endpoint=False, dtype=np.float32)
        f0 = float(rng.uniform(900.0, 3200.0))
        ping = np.sin(2.0 * np.pi * f0 * dt) * np.exp(-dt * float(rng.uniform(110.0, 210.0)))
        amp = float(rng.uniform(0.04, 0.11))
        pan = float(rng.uniform(0.15, 0.85))
        left[pos:pos + drop_len] += ping * amp * (1.0 - pan)
        right[pos:pos + drop_len] += ping * amp * pan

    stereo = np.stack([left, right], axis=1)
    return _wrap_crossfade(stereo, 0.65)


def make_ambient_thunder():
    dur = 4.2
    n = int(dur * SR)
    t = np.linspace(0.0, dur, n, endpoint=False, dtype=np.float32)
    rng = np.random.default_rng(7702)

    # Initial sharp low-mid crackle + multi-peak distant rolling rumble
    crackle_env = np.exp(-((t - 0.12) / 0.09) ** 2) * 0.85
    rumble_env = (
        np.exp(-((t - 0.35) / 0.48) ** 2) * 0.95
        + np.exp(-((t - 1.15) / 0.62) ** 2) * 0.68
        + np.exp(-((t - 2.15) / 0.80) ** 2) * 0.42
        + np.exp(-((t - 3.05) / 0.72) ** 2) * 0.22
    )
    fade_tail = np.clip((dur - t) / 0.75, 0.0, 1.0)
    rumble_env *= fade_tail

    crackle_l = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 260.0, 1650.0) * crackle_env
    crackle_r = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 240.0, 1750.0) * crackle_env
    sub_l = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 32.0, 175.0) * rumble_env
    sub_r = _bandpass_fft(rng.standard_normal(n).astype(np.float32), 34.0, 185.0) * rumble_env

    left = sub_l * 1.15 + crackle_l * 0.42
    right = sub_r * 1.15 + crackle_r * 0.42
    stereo = np.stack([left, right], axis=1)
    return _fade_edges(stereo, fade_in_s=0.012, fade_out_s=0.25)


def main():
    outputs = [
        ("door_open.wav", make_door_open()),
        ("door_close.wav", make_door_close()),
        ("step_grass_1.wav", make_step_grass(1)),
        ("step_grass_2.wav", make_step_grass(2)),
        ("step_grass_3.wav", make_step_grass(3)),
        ("step_wood_1.wav", make_step_wood(1)),
        ("step_wood_2.wav", make_step_wood(2)),
        ("step_wood_3.wav", make_step_wood(3)),
        ("step_stone_1.wav", make_step_stone(1)),
        ("step_stone_2.wav", make_step_stone(2)),
        ("step_stone_3.wav", make_step_stone(3)),
        ("step_sand_1.wav", make_step_sand(1)),
        ("step_sand_2.wav", make_step_sand(2)),
        ("step_sand_3.wav", make_step_sand(3)),
        ("ambient_lagoon_waves.wav", make_ambient_lagoon_waves(), 0.72),
        ("sword_swing_1.wav", make_sword_swing(1)),
        ("sword_swing_2.wav", make_sword_swing(2)),
        ("jump_1.wav", make_jump(1)),
        ("jump_2.wav", make_jump(2)),
        ("land_armor.wav", make_land_armor()),
        ("ambient_meadow_birds.wav", make_ambient_birds()),
        ("ambient_bird_songbird.wav", make_bird_songbird(), 0.65),
        ("ambient_bird_pigeon.wav", make_bird_pigeon(), 0.50),
        ("ambient_bird_warbler.wav", make_bird_warbler(), 0.58),
        ("ambient_wind_trees.wav", make_ambient_wind()),
        ("ambient_fireplace.wav", make_ambient_fireplace()),
        ("hit_impact.wav", make_hit_impact()),
        ("player_hurt.wav", make_player_hurt()),
        ("shield_block.wav", make_shield_block(), 0.88),
        ("shield_raise.wav", make_shield_raise(), 0.68),
        ("enemy_death.wav", make_enemy_death()),
        ("equip_armor.wav", make_equip_armor()),
        ("war_cry_1.wav", make_war_cry(1), 0.86),
        ("war_cry_2.wav", make_war_cry(2), 0.86),
        ("war_cry_3.wav", make_war_cry(3), 0.86),
        ("pickup_heart.wav", make_pickup_heart(), 0.78),
        ("meditate_loop.wav", make_meditate_loop(), 0.62),
        ("power_up.wav", make_power_up(), 0.84),
        ("apocalipsis_blast.wav", make_apocalipsis_blast(), 0.88),
        ("portal_loop.wav", make_portal_loop(), 0.52),
        ("portal_teleport.wav", make_portal_teleport(), 0.86),
        ("pigeon_wing_flap.wav", make_pigeon_wing_flap(), 0.84),
        ("bow_draw.wav", make_bow_draw(), 0.86),
        ("bow_release.wav", make_bow_release(), 0.94),
        ("bow_bash.wav", make_bow_bash(), 0.88),
        ("arrow_fly_loop.wav", make_arrow_fly_loop(), 0.90),
        ("arrow_impact.wav", make_arrow_impact(), 0.92),
        ("arrow_hit_tree.wav", make_arrow_hit_tree(), 0.94),
        ("arrow_hit_ground.wav", make_arrow_hit_ground(), 0.92),
        ("arrow_hit_armor.wav", make_arrow_hit_armor(), 0.95),
        ("arrow_hit_flesh.wav", make_arrow_hit_flesh(), 0.94),
        ("arrow_hit_stone.wav", make_arrow_hit_stone(), 0.90),
        ("magic_charge.wav", make_magic_charge(), 0.65),
        ("magic_cast.wav", make_magic_cast(), 0.88),
        ("ambient_rain.wav", make_ambient_rain(), 0.70),
        ("ambient_thunder.wav", make_ambient_thunder(), 0.88),
    ]
    for entry in outputs:
        fname, samples = entry[0], entry[1]
        peak = entry[2] if len(entry) > 2 else 0.84
        path = _save_wav(fname, samples, peak=peak)
        with wave.open(path, "rb") as wf:
            print(f"OK {wf.getnchannels()}ch {wf.getframerate()}Hz {wf.getnframes():6d} frames -> {path}")


if __name__ == "__main__":
    main()
