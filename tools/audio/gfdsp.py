"""Gloamfall audio toolkit - numpy-only synthesis and DSP primitives.

Everything here is deterministic: random streams come from rng_for(name),
which seeds a PCG64 generator from a fixed project seed and the sound's name.
No scipy; filters are evaluated in the FFT domain (exact causal biquad
responses with zero padding) or with a small per-sample state-variable loop
for short swept sounds.
"""
import io
import os
import re
import subprocess
import wave
import zlib

import numpy as np

SR = 44100
TAU = 2.0 * np.pi
SEED = 0x610A
FFMPEG = "/usr/bin/ffmpeg"


# --------------------------------------------------------------------------- basics
def rng_for(name, salt=0):
    return np.random.default_rng([SEED, zlib.crc32(name.encode("utf8")), salt])


def lin(d):
    return 10.0 ** (d / 20.0)


def db(x):
    return 20.0 * np.log10(max(float(x), 1e-12))


def secs(t):
    return int(round(t * SR))


def rms(x):
    return float(np.sqrt(np.mean(np.square(x)))) if np.size(x) else 0.0


_NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(name):
    """'F#3' -> MIDI number (A4 = 69)."""
    if not isinstance(name, str):
        return name
    m = re.match(r"^([A-Ga-g])([#b]?)(-?\d)$", name)
    return 12 * (int(m.group(3)) + 1) + _NOTE[m.group(1).upper()] + {"#": 1, "b": -1, "": 0}[m.group(2)]


def hz(m):
    return 440.0 * 2.0 ** ((note(m) - 69) / 12.0)


def fastlen(n):
    """Smallest 7-smooth integer >= n (fast FFT length)."""
    best = None
    p7 = 1
    while p7 < 2 * n:
        p5 = p7
        while p5 < 2 * n:
            p3 = p5
            while p3 < 2 * n:
                v = p3
                while v < n:
                    v *= 2
                if best is None or v < best:
                    best = v
                p3 *= 3
            p5 *= 5
        p7 *= 7
    return best


# --------------------------------------------------------------------------- envelopes
def env(n, pts, curve=1.0, log=False):
    """Piecewise envelope. pts = [(t_seconds, value), ...]; curve>1 eases in, <1 eases out.
    log=True interpolates geometrically (for frequencies)."""
    t = np.arange(n) / SR
    out = np.empty(n)
    ts = [p[0] for p in pts]
    vs = [p[1] for p in pts]
    out[:] = vs[-1]
    out[t < ts[0]] = vs[0]
    for i in range(len(pts) - 1):
        t0, t1 = ts[i], ts[i + 1]
        if t1 <= t0:
            continue
        m = (t >= t0) & (t < t1)
        u = (t[m] - t0) / (t1 - t0)
        c = pts[i + 1][2] if len(pts[i + 1]) > 2 else curve
        if c != 1.0:
            u = u ** c
        if log:
            out[m] = vs[i] * (vs[i + 1] / vs[i]) ** u
        else:
            out[m] = vs[i] + (vs[i + 1] - vs[i]) * u
    return out


def decay(n, t60):
    return np.exp(-6.908 * np.arange(n) / (SR * t60))


def perc(n, a=0.001, t60=0.2, hold=0.0):
    """Raised-cosine attack of `a` seconds, optional hold, exponential decay (-60 dB after t60)."""
    na = max(1, secs(a))
    nh = secs(hold)
    e = np.ones(n)
    k = min(na, n)
    e[:k] = 0.5 - 0.5 * np.cos(np.pi * (np.arange(k) + 1) / na)
    s = min(n, na + nh)
    e[s:] = np.exp(-6.908 * np.arange(n - s) / (SR * t60))
    return e


def fade(x, fin=0.0, fout=0.0):
    x = np.array(x, float)
    n = x.shape[-1]
    a = min(n, secs(fin))
    if a > 1:
        x[..., :a] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
    b = min(n, secs(fout))
    if b > 1:
        x[..., n - b:] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(b) + 1) / b)
    return x


def hann_bump(n):
    return 0.5 - 0.5 * np.cos(TAU * (np.arange(n) + 0.5) / n)


# --------------------------------------------------------------------------- oscillators
def _phase(freq, n, phase=0.0):
    if np.ndim(freq) == 0:
        dt = np.full(n, float(freq) / SR)
        return (phase + np.arange(n) * (float(freq) / SR)), dt
    dt = np.asarray(freq, float) / SR
    return phase + np.cumsum(dt) - dt, dt


def sine(freq, n, phase=0.0):
    p, _ = _phase(freq, n, phase)
    return np.sin(TAU * p)


def _blep(t, dt):
    out = np.zeros_like(t)
    m = t < dt
    x = t[m] / dt[m]
    out[m] = x + x - x * x - 1.0
    m = t > 1.0 - dt
    x = (t[m] - 1.0) / dt[m]
    out[m] = x * x + x + x + 1.0
    return out


def saw(freq, n, phase=0.0):
    """Band-limited (polyBLEP) sawtooth, rising -1..1."""
    p, dt = _phase(freq, n, phase)
    t = np.mod(p, 1.0)
    return 2.0 * t - 1.0 - _blep(t, dt)


def square(freq, n, pw=0.5, phase=0.0):
    """Band-limited (polyBLEP) pulse."""
    p, dt = _phase(freq, n, phase)
    t = np.mod(p, 1.0)
    t2 = np.mod(p + pw, 1.0)
    return (2.0 * t - 1.0 - _blep(t, dt)) - (2.0 * t2 - 1.0 - _blep(t2, dt)) + (2.0 * pw - 1.0)


def tri(freq, n, phase=0.0):
    p, _ = _phase(freq, n, phase)
    t = np.mod(p + 0.25, 1.0)
    return 4.0 * np.abs(t - 0.5) - 1.0


def noise(n, rng, color="white"):
    w = rng.standard_normal(n)
    if color == "white":
        return w
    X = np.fft.rfft(w)
    f = np.arange(len(X), dtype=float)
    f[0] = 1.0
    X *= {"pink": f ** -0.5, "brown": f ** -1.0, "blue": f ** 0.5}[color]
    X[0] = 0.0
    y = np.fft.irfft(X, n)
    return y / (rms(y) + 1e-12)


# --------------------------------------------------------------------------- filters
BUTTER_Q = {2: (0.70711,), 4: (0.54120, 1.30656), 6: (0.51764, 0.70711, 1.93185), 8: (0.50980, 0.60134, 0.89998, 2.56292)}


def sec(kind, f0, q=0.70711, gain=0.0):
    """One RBJ biquad section -> (b, a, f0, q)."""
    f0 = float(min(max(f0, 5.0), SR * 0.49))
    w0 = TAU * f0 / SR
    cw, sw = np.cos(w0), np.sin(w0)
    al = sw / (2.0 * q)
    a = (1 + al, -2 * cw, 1 - al)
    if kind == "lp":
        b = ((1 - cw) / 2, 1 - cw, (1 - cw) / 2)
    elif kind == "hp":
        b = ((1 + cw) / 2, -(1 + cw), (1 + cw) / 2)
    elif kind == "bp":
        b = (al, 0.0, -al)
    elif kind == "notch":
        b = (1.0, -2 * cw, 1.0)
    elif kind == "peak":
        A = 10 ** (gain / 40.0)
        b = (1 + al * A, -2 * cw, 1 - al * A)
        a = (1 + al / A, -2 * cw, 1 - al / A)
    elif kind in ("ls", "hs"):
        A = 10 ** (gain / 40.0)
        sq = 2 * np.sqrt(A) * al
        if kind == "ls":
            b = (A * ((A + 1) - (A - 1) * cw + sq), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - sq))
            a = ((A + 1) + (A - 1) * cw + sq, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sq)
        else:
            b = (A * ((A + 1) + (A - 1) * cw + sq), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - sq))
            a = ((A + 1) - (A - 1) * cw + sq, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sq)
    elif kind in ("lp1", "hp1"):
        K = np.tan(w0 / 2)
        a = (1.0, (K - 1) / (K + 1), 0.0)
        b = (K / (1 + K), K / (1 + K), 0.0) if kind == "lp1" else (1 / (1 + K), -1 / (1 + K), 0.0)
    else:
        raise ValueError(kind)
    return (b, a, f0, q)


def fresp(sections, L):
    w = TAU * np.arange(L // 2 + 1) / L
    z1 = np.exp(-1j * w)
    z2 = z1 * z1
    H = np.ones(len(w), complex)
    for b, a, *_ in sections:
        H *= (b[0] + b[1] * z1 + b[2] * z2) / (a[0] + a[1] * z1 + a[2] * z2)
    return H


def filt(x, sections, tail=0):
    """Causal IIR filtering done in the FFT domain (zero padded so the ringing does not wrap)."""
    x = np.asarray(x, float)
    n = x.shape[-1]
    tau = max(q / (np.pi * f0) for _, _, f0, q in sections)
    pad = int(SR * min(1.5, 10.0 * tau)) + 512
    L = fastlen(n + tail + pad)
    y = np.fft.irfft(np.fft.rfft(x, L) * fresp(sections, L), L)
    return y[..., : n + tail]


def cfilt(x, sections):
    """Circular (loop-seamless) version of filt for music buffers."""
    n = x.shape[-1]
    return np.fft.irfft(np.fft.rfft(x) * fresp(sections, n), n)


def _lp_secs(fc, order, q):
    if order == 1:
        return [sec("lp1", fc)]
    if q is not None:
        return [sec("lp", fc, q)] + [sec("lp", fc, qq) for qq in BUTTER_Q[order][:-1]]
    return [sec("lp", fc, qq) for qq in BUTTER_Q[order]]


def _hp_secs(fc, order, q):
    if order == 1:
        return [sec("hp1", fc)]
    if q is not None:
        return [sec("hp", fc, q)] + [sec("hp", fc, qq) for qq in BUTTER_Q[order][:-1]]
    return [sec("hp", fc, qq) for qq in BUTTER_Q[order]]


def lp(x, fc, order=2, q=None):
    return filt(x, _lp_secs(fc, order, q))


def hp(x, fc, order=2, q=None):
    return filt(x, _hp_secs(fc, order, q))


def bp(x, fc, q=1.0):
    return filt(x, [sec("bp", fc, q)])


def band(x, lo, hi, order=2):
    return filt(x, _hp_secs(lo, order, None) + _lp_secs(hi, order, None))


def peak(x, fc, q, gain):
    return filt(x, [sec("peak", fc, q, gain)])


def shelf(x, kind, fc, gain):
    return filt(x, [sec(kind, fc, 0.70711, gain)])


def resonate(x, freqs, qs, gains):
    """Parallel band-pass resonator bank (static)."""
    x = np.asarray(x, float)
    n = len(x)
    tau = max(q / (np.pi * f) for f, q in zip(freqs, qs))
    L = fastlen(n + int(SR * min(1.5, 10 * tau)) + 512)
    X = np.fft.rfft(x, L)
    H = np.zeros(L // 2 + 1, complex)
    for f, q, g in zip(freqs, qs, gains):
        H += g * fresp([sec("bp", f, q)], L)
    return np.fft.irfft(X * H, L)[:n]


def svf(x, fc, q=0.70711, mode="lp"):
    """Time-varying state-variable filter (Zavalishin TPT). Per-sample Python loop: short signals only."""
    n = len(x)
    fc = np.broadcast_to(np.clip(np.asarray(fc, float), 12.0, SR * 0.46), (n,))
    k = np.broadcast_to(1.0 / np.asarray(q, float), (n,))
    g = np.tan(np.pi * fc / SR)
    a1 = 1.0 / (1.0 + g * (g + k))
    a2 = g * a1
    a3 = g * a2
    out = [0.0] * n
    ic1 = ic2 = 0.0
    i = 0
    if mode == "lp":
        for x0, c1, c2, c3 in zip(np.asarray(x, float).tolist(), a1.tolist(), a2.tolist(), a3.tolist()):
            v3 = x0 - ic2
            v1 = c1 * ic1 + c2 * v3
            v2 = ic2 + c2 * ic1 + c3 * v3
            ic1 = 2.0 * v1 - ic1
            ic2 = 2.0 * v2 - ic2
            out[i] = v2
            i += 1
    elif mode == "bp":
        for x0, c1, c2, c3 in zip(np.asarray(x, float).tolist(), a1.tolist(), a2.tolist(), a3.tolist()):
            v3 = x0 - ic2
            v1 = c1 * ic1 + c2 * v3
            v2 = ic2 + c2 * ic1 + c3 * v3
            ic1 = 2.0 * v1 - ic1
            ic2 = 2.0 * v2 - ic2
            out[i] = v1
            i += 1
        return np.array(out) * k  # unity gain at the centre frequency
    else:  # hp
        for x0, c1, c2, c3, kk in zip(np.asarray(x, float).tolist(), a1.tolist(), a2.tolist(), a3.tolist(), k.tolist()):
            v3 = x0 - ic2
            v1 = c1 * ic1 + c2 * v3
            v2 = ic2 + c2 * ic1 + c3 * v3
            ic1 = 2.0 * v1 - ic1
            ic2 = 2.0 * v2 - ic2
            out[i] = x0 - kk * v1 - v2
            i += 1
    return np.array(out)


def sweep_bank(x, fc, q=1.5, mode="bp", per_oct=5):
    """Vectorised swept filter for long signals: cross-fade between a bank of static filters."""
    x = np.asarray(x, float)
    n = len(x)
    fc = np.clip(np.broadcast_to(np.asarray(fc, float), (n,)), 20.0, SR * 0.45)
    lo, hi = fc.min(), fc.max()
    k = max(2, int(np.ceil(np.log2(hi / lo) * per_oct)) + 1)
    centres = lo * (hi / lo) ** (np.arange(k) / (k - 1)) if hi > lo * 1.001 else np.array([lo, lo * 1.001])
    pos = np.clip(np.log(fc / centres[0]) / np.log(centres[1] / centres[0]), 0, len(centres) - 1)
    out = np.zeros(n)
    for i, c in enumerate(centres):
        w = np.clip(1.0 - np.abs(pos - i), 0.0, 1.0)
        if not w.any():
            continue
        s = [sec("bp", c, q)] if mode == "bp" else ([sec("lp", c, q)] if mode == "lp" else [sec("hp", c, q)])
        out += w * filt(x, s)
    return out


# --------------------------------------------------------------------------- non-linear / utility
def sat(x, drive=1.0):
    """Soft saturation; unity small-signal gain is drive/tanh(drive)."""
    return np.tanh(np.asarray(x) * drive) / np.tanh(drive)


def sat_os(x, drive=1.0, os=2):
    """tanh saturation at 2x oversampling (FFT resampling) to keep aliasing down."""
    x = np.asarray(x, float)
    n = x.shape[-1]
    L = fastlen(n + 256)
    X = np.fft.rfft(x, L)
    up = np.fft.irfft(X, L * os) * os
    y = np.tanh(up * drive) / np.tanh(drive)
    Y = np.fft.rfft(y)[..., : L // 2 + 1]
    Y[..., -8:] *= 0.0
    return (np.fft.irfft(Y, L) / os)[..., :n]


def soft_limit(x, ceil=0.891, knee=0.7):
    """Transparent below knee*ceil, tanh shoulder above, never exceeds ceil."""
    k = knee * ceil
    a = np.abs(x)
    over = a > k
    y = np.array(x, float)
    y[over] = np.sign(x[over]) * (k + (ceil - k) * np.tanh((a[over] - k) / (ceil - k)))
    return y


def resample_cubic(y, ratio, n_out):
    pos = np.arange(n_out) * ratio
    i = np.floor(pos).astype(int)
    f = pos - i
    yp = np.concatenate(([y[0]], y, [y[-1]] * 3))
    i = np.clip(i, 0, len(yp) - 4)
    ym1, y0, y1, y2 = yp[i], yp[i + 1], yp[i + 2], yp[i + 3]
    c1 = 0.5 * (y1 - ym1)
    c2 = ym1 - 2.5 * y0 + 2.0 * y1 - 0.5 * y2
    c3 = 0.5 * (y2 - ym1) + 1.5 * (y0 - y1)
    return ((c3 * f + c2) * f + c1) * f + y0


def place(buf, sig, at, gain=1.0):
    """Add mono sig into mono buf at sample offset (truncating at the end)."""
    at = int(at)
    if at >= len(buf) or at < 0:
        return buf
    m = min(len(sig), len(buf) - at)
    buf[at:at + m] += gain * sig[:m]
    return buf


def mixdown(dur, *layers):
    """layers: (signal, start_seconds, gain). Returns a buffer of `dur` seconds."""
    buf = np.zeros(secs(dur))
    for sig, at, g in layers:
        place(buf, sig, secs(at), g)
    return buf


def conv(x, ir):
    n = len(x) + len(ir) - 1
    L = fastlen(n)
    return np.fft.irfft(np.fft.rfft(x, L) * np.fft.rfft(ir, L), L)[:n]


# --------------------------------------------------------------------------- reverb
def reverb_ir(rt60, rng, channels=2, predelay=0.0, damp=0.5, er=0.5, size=1.0, lowcut=160.0, hicut=9000.0):
    """Synthetic room impulse: sparse early reflections + band-dependent exponentially decaying noise."""
    n = secs(rt60 * 1.25 + predelay + 0.08 * size) + 64
    t = np.arange(n) / SR
    out = np.zeros((channels, n))
    for c in range(channels):
        w = rng.standard_normal(n)
        lo = lp(w, 500.0, 2)
        hi = hp(w, 3200.0, 2)
        mid = w - lo - hi
        tail = lo * decay(n, rt60 * 1.15) + mid * decay(n, rt60) + hi * decay(n, rt60 * (1.0 - 0.62 * damp))
        tail *= 1.0 - np.exp(-t / (0.014 * size))
        tail /= np.sqrt(np.sum(tail ** 2)) + 1e-12
        e = np.zeros(n)
        times = np.sort(rng.uniform(0.006, 0.075 * size, 9))
        for i, tt in enumerate(times):
            e[min(n - 1, secs(tt))] += rng.choice([-1.0, 1.0]) * 0.85 ** i
        e /= np.sqrt(np.sum(e ** 2)) + 1e-12
        ir = tail + er * e
        ir = band(ir, lowcut, hicut, 2)
        out[c] = ir / (np.sqrt(np.sum(ir ** 2)) + 1e-12)
    if predelay > 0:
        out = np.concatenate([np.zeros((channels, secs(predelay))), out], axis=1)[:, :n]
    return out if channels > 1 else out[0]


_IR_CACHE = {}


def room(x, rt60=0.3, wet=0.2, seed="room", damp=0.6, er=0.8, size=0.6, tail=True):
    """Mono reverb for one-shots (dry signal untouched, wet added)."""
    key = (rt60, seed, damp, er, size)
    if key not in _IR_CACHE:
        _IR_CACHE[key] = reverb_ir(rt60, rng_for("ir:" + seed), 1, damp=damp, er=er, size=size)
    y = conv(x, _IR_CACHE[key]) * wet
    if not tail:                       # keep the one-shot's length: ease the wet signal out instead of chopping it
        y = fade(y[: len(x)], 0.0, min(0.15, 0.2 * len(x) / SR))
    y[: len(x)] += x
    return y


# --------------------------------------------------------------------------- instruments (shared)
def modal(n, freqs, amps, t60s, rng=None, detune=0.0, beat=0.0, phase=0.0):
    """Sum of exponentially decaying sine partials. detune = random cents (sigma);
    beat>0 adds a second partial `beat` Hz away to each mode for bell-like warble."""
    t = np.arange(n) / SR
    out = np.zeros(n)
    for f, am, d in zip(freqs, amps, t60s):
        if rng is not None and detune:
            f = f * 2.0 ** (rng.normal(0.0, detune) / 1200.0)
        if f >= SR * 0.45 or f <= 10:
            continue
        e = am * np.exp(-6.908 * t / d)
        out += e * np.sin(TAU * f * t + phase)
        if beat:
            b = beat * (0.6 + 0.8 * rng.random()) if rng is not None else beat
            out += 0.6 * e * np.sin(TAU * (f + b) * t + phase + 1.3)
    return out


def pluck(freq, dur, rng, t60=3.0, t60_hf=0.6, pick=0.21, exc_fc=4500.0, noise_amt=0.15):
    """Karplus-Strong plucked string, block-vectorised.
    Integer loop period with a linear-phase FIR loss filter (so partials stay harmonic and the
    damping is pitch-independent), then cubic resampling to the exact pitch.
    t60 = decay of the fundamental, t60_hf = decay around 3 kHz."""
    P = SR / freq
    M = max(8, int(round(P)))
    ratio = M / P
    n_out = secs(dur)
    x = 151.3 / (freq * t60_hf)
    K = int(min(max(1, np.ceil(x)), max(1, M // 3)))
    b = float(np.clip(1.0 - x / K, 0.0, 0.985))
    h = np.array([1.0])
    for _ in range(K):
        h = np.convolve(h, [(1 - b) / 4, (1 + b) / 2, (1 - b) / 4])
    g = 10.0 ** (-3.0 / (freq * t60))
    k = np.arange(M // 2 + 1)
    mag = 1.0 / np.maximum(k, 1) ** 0.85 * (0.75 + 0.5 * rng.random(len(k)))   # consistent timbre, a little per-note variety
    mag = mag / np.sqrt(1.0 + (k * freq / exc_fc) ** 4) * np.abs(np.sin(np.pi * k * pick))
    E = mag * np.exp(1j * rng.uniform(0, TAU, len(k)))
    E[0] = 0.0
    if M % 2 == 0:
        E[-1] = 0.0
    exc = np.fft.irfft(E, M)
    exc /= np.max(np.abs(exc)) + 1e-12
    n_raw = int(n_out * ratio) + 3 * M
    buf = np.zeros(n_raw + M + K + 2)
    o = K + 1
    buf[o:o + M] = exc
    s = o + M
    B = M - K
    end = len(buf)
    while s < end:
        m = min(B, end - s)
        buf[s:s + m] = g * np.convolve(buf[s - M - K: s - M + m + K], h, "valid")
        s += m
    y = resample_cubic(buf[o:], ratio, n_out)
    if noise_amt:
        nb = min(n_out, secs(0.012))
        y[:nb] += noise_amt * band(rng.standard_normal(nb), 900.0, 6000.0) * decay(nb, 0.012)
    return fade(y, 0.0004, min(0.03, dur * 0.2))


def fm_bell(freq, dur, ratio=3.5, index=3.0, t60=2.0, idx_t60=0.5, a=0.002, detune=0.0, sub=0.0):
    """Two-operator FM bell with decaying modulation index (optionally a detuned twin for chorus)."""
    n = secs(dur)
    t = np.arange(n) / SR
    index = min(index, max(0.3, (13000.0 / freq - 1.0) / max(ratio, 0.5) - 1.0))
    ie = index * np.exp(-6.908 * t / idx_t60)
    x = np.sin(TAU * freq * t + ie * np.sin(TAU * freq * ratio * t))
    if detune:
        f2 = freq * 2.0 ** (detune / 1200.0)
        x = 0.6 * x + 0.4 * np.sin(TAU * f2 * t + ie * np.sin(TAU * f2 * ratio * t + 0.7) + 1.1)
    if sub:
        x += sub * np.sin(TAU * freq * 0.5 * t)
    return x * perc(n, a, t60)


BRONZE = (  # ratio to the strike note, relative level, relative decay
    (0.500, 0.85, 1.00), (1.000, 1.00, 0.72), (1.183, 0.80, 0.55), (1.506, 0.45, 0.42),
    (2.000, 0.75, 0.36), (2.514, 0.38, 0.27), (2.662, 0.30, 0.24), (3.011, 0.32, 0.20),
    (4.166, 0.24, 0.13), (5.433, 0.16, 0.09), (6.796, 0.11, 0.065), (8.215, 0.07, 0.045),
)


def bronze_bell(freq, dur, rng, t60=6.0, bright=1.0, strike=0.5, beat=0.7):
    """Large cast-bell model: inharmonic partial doublets (hum, prime, minor-third tierce, quint,
    nominal ...) with decays shortening up the series, plus a filtered-noise clapper strike."""
    n = secs(dur)
    fs = [freq * r for r, _, _ in BRONZE]
    am = [a * (bright ** i if bright < 1 else 1.0 + (bright - 1.0) * i * 0.12) for i, (_, a, _) in enumerate(BRONZE)]
    ds = [t60 * d for _, _, d in BRONZE]
    x = modal(n, fs, am, ds, rng, detune=4.0, beat=beat)
    nb = min(n, secs(0.05))
    clap = band(rng.standard_normal(nb), freq * 3.0, min(9000.0, freq * 40.0)) * perc(nb, 0.0008, 0.035)
    x[:nb] += strike * 1.6 * clap
    nb2 = min(n, secs(0.12))
    x[:nb2] += strike * 0.5 * lp(rng.standard_normal(nb2), freq * 2.5) * perc(nb2, 0.001, 0.09)
    return x * perc(n, 0.0015, 1e9)


def supersaw(freq, n, rng, voices=3, cents=9.0):
    out = np.zeros(n)
    for v in range(voices):
        d = (v - (voices - 1) / 2.0) / max(1, (voices - 1) / 2.0) * cents + rng.normal(0, cents * 0.15)
        f = np.asarray(freq) * 2.0 ** (d / 1200.0)
        out += saw(f, n, rng.random())
    return out / np.sqrt(voices)


# --------------------------------------------------------------------------- stereo / loudness / mastering
def pan(x, p):
    """Equal-power pan, p in -1..1 -> (2, n)."""
    a = (p + 1.0) * np.pi / 4.0
    return np.stack([np.cos(a) * x, np.sin(a) * x])


def kweight(x):
    """Rough K-weighting (high shelf +4 dB, 38 Hz high-pass) for loudness matching."""
    return filt(x, [sec("hs", 1500.0, 0.70711, 4.0), sec("hp", 38.0, 0.5)])


def window_loudness(x, win=0.05):
    """Max RMS over a sliding window of the K-weighted signal, in dBFS."""
    y = kweight(x) ** 2
    w = min(len(y), secs(win))
    c = np.concatenate(([0.0], np.cumsum(y)))
    return db(np.sqrt(np.max(c[w:] - c[:-w]) / secs(win)))


def gated_rms(x, win=0.4, gate=-12.0):
    """RMS over the active part of a (possibly sparse) layer: 400 ms blocks within `gate` dB of the loudest."""
    p = np.mean(np.square(x), axis=0) if x.ndim == 2 else np.square(x)
    w = secs(win)
    k = len(p) // w
    if k < 1:
        return rms(x)
    blocks = p[: k * w].reshape(k, w).mean(axis=1)
    keep = blocks > blocks.max() * 10 ** (gate / 10.0)
    return float(np.sqrt(blocks[keep].mean()))


def event_level(x, win=0.05):
    """Level of a layer's events: 90th percentile of 50 ms block RMS over the blocks within 25 dB of the
    loudest one. Works for sustained pads and for sparse percussion alike (unlike a long-window RMS)."""
    p = np.mean(np.square(x), axis=0) if x.ndim == 2 else np.square(x)
    w = secs(win)
    h = w // 2
    c = np.concatenate(([0.0], np.cumsum(p)))
    idx = np.arange(0, len(p) - w, h)
    if len(idx) < 4:
        return rms(x)
    blocks = (c[idx + w] - c[idx]) / w
    act = blocks[blocks > blocks.max() * 10 ** (-25.0 / 10.0)]
    return float(np.sqrt(np.quantile(act, 0.9)))


def _slide_min(x, w, circular):
    """Centred sliding minimum of width 2w+1."""
    n = len(x)
    if circular:
        ext = np.concatenate([x[-w:], x, x[:w]])
    else:
        ext = np.concatenate([np.ones(w), x, np.ones(w)])
    m = ext.copy()
    s = 1
    W = 2 * w + 1
    while s * 2 <= W:
        m[:-s] = np.minimum(m[:-s], m[s:])
        s *= 2
    r = W - s
    if r > 0:
        m[:-r] = np.minimum(m[:-r], m[r:])
    return m[:n]


def _box(x, w, circular):
    n = len(x)
    if circular:
        ext = np.concatenate([x[-w:], x, x[:w]])
    else:
        ext = np.concatenate([np.full(w, x[0]), x, np.full(w, x[-1])])
    c = np.concatenate(([0.0], np.cumsum(ext)))
    return (c[2 * w + 1:] - c[:-2 * w - 1])[:n] / (2 * w + 1)


def limiter(x, ceiling=0.8, look=0.005, circular=True, stats=None):
    """Look-ahead peak limiter: sliding-minimum gain curve smoothed by two box filters."""
    pk = np.max(np.abs(x), axis=0) if x.ndim == 2 else np.abs(x)
    need = np.minimum(1.0, ceiling / np.maximum(pk, 1e-9))
    if need.min() >= 1.0:
        if stats is not None:
            stats.update(max_reduction_db=0.0, pct_limited=0.0)
        return x
    w = secs(look)
    g = _slide_min(need, 2 * w, circular)
    g = _box(_box(g, w, circular), w, circular)
    if stats is not None:
        stats["max_reduction_db"] = -db(g.min())
        stats["pct_limited"] = 100.0 * float(np.mean(g < 0.944))     # share of time with > 0.5 dB reduction
    return x * g


# --------------------------------------------------------------------------- file output
def _commit(path, data):
    """Write bytes atomically (temp file + rename). An existing file with identical content is left
    untouched, so its mtime stays put and an asset importer watching the folder never sees a
    half-written or needlessly "changed" file. Returns True when the file was (re)written."""
    path = str(path)
    try:
        with open(path, "rb") as f:
            if f.read() == data:
                return False
    except OSError:
        pass
    tmp = os.path.join(os.path.dirname(path), "." + os.path.basename(path) + ".tmp")
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)
    return True


def write_wav(path, x):
    q = np.clip(np.round(np.asarray(x) * 32767.0), -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1 if q.ndim == 1 else q.shape[0])
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(q.tobytes() if q.ndim == 1 else q.T.tobytes())
    return _commit(path, buf.getvalue())


def write_ogg(path, x, quality=4):
    """Stereo float (2, n) -> Ogg Vorbis via ffmpeg/libvorbis, bit-exact flags for reproducible files."""
    pcm = np.ascontiguousarray(np.asarray(x, "<f4").T).tobytes()
    cmd = [FFMPEG, "-hide_banner", "-loglevel", "error", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "pipe:0",
           "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", str(quality),
           "-f", "ogg", "pipe:1"]
    out = subprocess.run(cmd, input=pcm, check=True, capture_output=True).stdout
    return _commit(path, out)


def read_audio(path, channels=None):
    """Decode any audio file to float (channels, n) with ffmpeg."""
    cmd = [FFMPEG, "-hide_banner", "-loglevel", "error", "-i", str(path), "-f", "f32le", "-ar", str(SR)]
    if channels:
        cmd += ["-ac", str(channels)]
    probe = subprocess.run([FFMPEG, "-hide_banner", "-i", str(path)], capture_output=True, text=True).stderr
    ch = channels or (1 if re.search(r"Audio:.*\bmono\b", probe) else 2)
    raw = subprocess.run(cmd + ["-ac", str(ch), "pipe:1"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, ch).T.astype(float)
