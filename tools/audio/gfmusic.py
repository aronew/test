"""Gloamfall music loops. Six original pieces sequenced from pattern data.

Every track is rendered into circular buffers of exactly one loop: notes that ring past the end
wrap to the start, and reverb / echo / master filters / limiter are all computed circularly
(FFT of the whole loop), so the last sample flows into the first with nothing left over.
TRACKS maps name -> (builder, loop_length_in_samples).
"""
import numpy as np

import gfdsp
from gfdsp import (SR, TAU, bp, bronze_bell, cfilt, db, decay, env, event_level, fade, fastlen, fm_bell, fresp, hp, hz, limiter,
                   lin, lp, modal, note, perc, pluck, reverb_ir, rms, rng_for, sat, sat_os, saw, sec, secs, sine, square,
                   supersaw, svf, sweep_bank)
from gfsfx import nburst, nrm, nz, thump

VEL = {"X": 1.0, "x": 0.72, "o": 0.45, "-": 0.28}


def _smooth(n):
    for p in (2, 3, 5, 7, 11):
        while n % p == 0:
            n //= p
    return n == 1


def loop_len(bpm, bars, beats=4):
    """Loop length in samples: the 11-smooth integer nearest to the exact musical length (keeps the
    whole-loop FFTs fast; moves the tempo by well under 0.01 %)."""
    n = int(round(bars * beats * 60.0 / bpm * SR))
    for d in range(0, 100000):
        for m in (n + d, n - d):
            if _smooth(m):
                return m
    return fastlen(n)


class Song:
    def __init__(self, name, bpm, bars, beats=4):
        self.name, self.bars, self.beats = name, bars, beats
        self.n = loop_len(bpm, bars, beats)
        self.spb = self.n / float(bars * beats) / SR          # seconds per beat after snapping the loop length
        self.rng = rng_for("music:" + name)
        self.main = np.zeros((2, self.n))
        self.rev = np.zeros((2, self.n))
        self.dly = np.zeros((2, self.n))
        self.report = []

    def t(self, bar, beat=0.0):
        return (bar * self.beats + beat) * self.spb

    def layer(self):
        return np.zeros((2, self.n))

    def put(self, buf, sig, t, gain=1.0, pan=0.0):
        """Add a mono or stereo note at time t (seconds); anything past the loop end wraps to the start."""
        n = self.n
        at = int(round(t * SR)) % n
        if sig.ndim == 1:
            a = (pan + 1.0) * np.pi / 4.0
            ch = ((np.cos(a) * gain, sig), (np.sin(a) * gain, sig))
        else:
            ch = ((gain * min(1.0, 1.0 - pan), sig[0]), (gain * min(1.0, 1.0 + pan), sig[1]))
        m = sig.shape[-1]
        pos = 0
        while pos < m:
            k = min(m - pos, n - at)
            for c, (g, s) in enumerate(ch):
                buf[c, at:at + k] += g * s[pos:pos + k]
            pos += k
            at = 0

    def mix(self, buf, level, rev=0.0, dly=0.0, name=""):
        """Bring a finished layer to `level` dBFS (event level, see gfdsp.event_level) and add it with sends."""
        g = lin(level) / (event_level(buf) + 1e-12)
        self.main += g * buf
        if rev:
            self.rev += g * rev * buf
        if dly:
            self.dly += g * dly * buf
        self.report.append("%-10s event %6.1f dB  rms %6.1f dB  peak %6.1f dB" % (name, level, db(rms(buf) * g), db(np.max(np.abs(buf)) * g)))

    def echo(self, x, beats, fb, taps=7, lo=350.0, hi=3200.0):
        """Circular ping-pong feedback delay: each repeat is darker and swaps sides."""
        n = self.n
        d = int(round(beats * self.spb * SR))
        w = TAU * np.arange(n // 2 + 1) / n
        H = fresp([sec("lp1", hi), sec("hp1", lo)], n) * np.exp(-1j * w * d)
        cur = np.fft.rfft(x)
        out = np.zeros_like(cur)
        g = 1.0
        for _ in range(taps):
            cur = (cur * H)[::-1] * g
            out += cur
            g = fb
        return np.fft.irfft(out, n)

    def master(self, rt60=2.4, damp=0.5, wet=1.0, echo_beats=0.75, echo_fb=0.4, echo_rev=0.3, air=0.0, target=-17.0, ceiling=-2.8):
        n = self.n
        send = self.rev
        x = self.main.copy()
        if np.any(self.dly):
            e = self.echo(self.dly, echo_beats, echo_fb)
            x += e
            send = send + echo_rev * e
        ir = reverb_ir(rt60, rng_for("ir:" + self.name), 2, predelay=0.018, damp=damp, er=0.35, size=1.4, lowcut=180.0, hicut=8000.0)
        x += wet * np.fft.irfft(np.fft.rfft(send) * np.fft.rfft(ir, n), n)
        x = cfilt(x, gfdsp._hp_secs(30.0, 4, None) + [sec("lp", 17000.0)] + ([sec("hs", 3500.0, 0.70711, air)] if air else []))
        pre_peak = db(np.max(np.abs(x)) / rms(x))
        st = {}
        for _ in range(4):
            x *= lin(target) / rms(x)
            x = limiter(x, lin(ceiling), 0.005, circular=True, stats=st if _ == 0 else None)
        self.report.append("master: crest before limiting %.1f dB, limiter max %.1f dB, active %.2f%% of the time" % (pre_peak, st["max_reduction_db"], st["pct_limited"]))
        return x, {"rms_db": db(rms(x)), "peak_db": db(np.max(np.abs(x))), "layers": self.report}


# --------------------------------------------------------------------------- pattern helpers
def seq(text, bar0=0, beats=4):
    """'A4:1.5 D5:.5 E5 F5 | E5:3 r' -> [(absolute_beat, midi, beats, velocity)]. Token = note[:beats[:vel]], r = rest."""
    out = []
    for bi, bar in enumerate(text.split("|")):
        pos = 0.0
        for tok in bar.split():
            p = tok.split(":")
            d = float(p[1]) if len(p) > 1 else 1.0
            if p[0] != "r":
                out.append(((bar0 + bi) * beats + pos, note(p[0]), d, float(p[2]) if len(p) > 2 else 1.0))
            pos += d
    return out


def play(S, buf, notes, inst, gain=1.0, pan=0.0, jitter=0.0, spread=0.0):
    """inst(midi, seconds, velocity, index) -> signal."""
    for i, (beat, m, d, v) in enumerate(notes):
        t = beat * S.spb + (S.rng.normal(0.0, jitter) if jitter else 0.0)
        p = pan + (spread * (1 if i % 2 else -1) if spread else 0.0)
        S.put(buf, inst(m, d * S.spb, v, i), t, gain * v * (1.0 + 0.06 * S.rng.standard_normal()), p)


def hits(S, buf, pattern, bars, inst, gain=1.0, pan=0.0, jitter=0.0):
    """16-step drum pattern ('X' accent, 'x' normal, 'o' soft, '-' ghost) on the given bars. inst(velocity, index)."""
    k = 0
    for bar in bars:
        for i, ch in enumerate(pattern):
            if ch in VEL:
                v = VEL[ch]
                t = S.t(bar, i * S.beats / len(pattern)) + (S.rng.normal(0.0, jitter) if jitter else 0.0)
                S.put(buf, inst(v, k), t, gain * v * (1.0 + 0.05 * S.rng.standard_normal()), pan)
                k += 1


def ease(n, a, hold_end, r):
    """Raised-cosine attack over a seconds, flat to hold_end, raised-cosine release over r."""
    t = np.arange(n) / SR
    e = np.ones(n)
    m = t < a
    e[m] = 0.5 - 0.5 * np.cos(np.pi * t[m] / a)
    m = t > hold_end
    e[m] = 0.5 + 0.5 * np.cos(np.pi * np.clip((t[m] - hold_end) / r, 0.0, 1.0))
    return e


# --------------------------------------------------------------------------- instruments (cached per distinct note)
_C = {}


def _memo(key, fn):
    v = _C.get(key)
    if v is None:
        v = _C[key] = fn(rng_for("inst:" + repr(key)))
    return v


def harp(m, dur=3.0, vel=1.0, var=0, ring=3.0, hf=0.5):
    """Karplus-Strong harp/lute string."""
    q = round(min(1.0, vel), 1)
    f = hz(m)

    def make(r):
        t60 = float(np.clip(ring * (220.0 / f) ** 0.35, 1.0, 6.0))
        x = pluck(f, min(dur, t60 * 0.9), r, t60=t60, t60_hf=hf, pick=0.3, exc_fc=1800.0 + 4200.0 * q, noise_amt=0.1)
        return hp(x, max(50.0, f * 0.5))
    return _memo(("harp", m, round(dur, 2), q, var % 3, ring, hf), make)


def lute_bass(m, dur=0.6, vel=1.0, var=0):
    """Low plucked ostinato string with a sine under it for weight."""
    q = round(min(1.0, vel), 1)
    f = hz(m)

    def make(r):
        n = secs(dur)
        x = pluck(f, dur, r, t60=1.6, t60_hf=0.25, pick=0.2, exc_fc=1800.0 + 2600.0 * q, noise_amt=0.12)   # pick at 1/5: no major-third partial
        x = x + 0.45 * sine(f, n) * perc(n, 0.004, 0.45)
        return fade(sat(x * 0.8, 1.1), 0.0, 0.04)
    return _memo(("lute", m, round(dur, 2), q, var % 3), make)


def tbell(m, dur=3.0, vel=1.0, var=0):
    """Soft FM bell (title motif)."""
    q = round(min(1.0, vel), 1)
    return _memo(("tbell", m, q), lambda r: fm_bell(hz(m), 3.2, ratio=3.5, index=2.3 * q, t60=3.0, idx_t60=0.6, a=0.003, detune=4.0, sub=0.12))


def glass(m, dur=3.0, vel=1.0, var=0, ratios=(1.0, 2.76, 5.40, 8.93), amps=(1.0, 0.45, 0.2, 0.08), ring=2.6):
    """Glassy struck-bar tone: inharmonic partials with a slow beat."""
    q = round(min(1.0, vel), 1)
    f = hz(m)

    def make(r):
        n = secs(ring * 1.2)
        x = modal(n, [f * k for k in ratios], [a * (q if i else 1.0) for i, a in enumerate(amps)],
                  [ring / (1 + 0.9 * i) for i in range(len(ratios))], r, detune=2.0, beat=1.4)
        k = secs(0.004)
        x[:k] += 0.12 * q * nz(k, r, 3000.0, 9000.0) * decay(k, 0.003)
        return fade(x * perc(n, 0.002, 1e9), 0.0, 0.3)
    return _memo(("glass", m, q, ratios, amps, ring), make)


def celesta(m, dur=2.0, vel=1.0, var=0):
    return glass(m, dur, vel, var, ratios=(1.0, 2.0, 4.08, 6.3), amps=(1.0, 0.22, 0.1, 0.03), ring=1.9)


def drip(m, dur=0.5, vel=1.0, var=0):
    """Water-drop pluck: sine with a fast upward chirp into the note."""
    f0 = hz(m)

    def make(r):
        n = secs(0.6)
        t = np.arange(n) / SR
        f = f0 * (1.0 - 0.36 * np.exp(-t / 0.011))
        x = sine(f, n) * perc(n, 0.002, 0.3) + 0.18 * sine(f * 2.01, n) * perc(n, 0.002, 0.12)
        k = secs(0.003)
        x[:k] += 0.15 * nz(k, r, 2500.0, 8000.0) * decay(k, 0.002)
        return x
    return _memo(("drip", m, var % 2), make)


def flute(m, dur, vel=1.0, var=0):
    """Breathy low-whistle lead: a few harmonics, pitch scoop, delayed vibrato, breath noise."""
    f0 = hz(m)

    def make(r):
        rel = 0.2
        n = secs(dur + rel)
        t = np.arange(n) / SR
        ph0 = r.uniform(0, TAU)
        vib = np.minimum(1.0, t / 0.4) ** 2 * np.sin(TAU * 4.9 * t + ph0)
        ph = TAU * np.cumsum(f0 * (1.0 - 0.02 * np.exp(-t / 0.035)) * (1.0 + 0.005 * vib)) / SR
        x = np.sin(ph) + 0.4 * np.sin(2 * ph + 0.4) + 0.2 * np.sin(3 * ph + 1.1) + 0.09 * np.sin(4 * ph) + 0.05 * np.sin(5 * ph + 0.7) + 0.025 * np.sin(6 * ph)
        br = bp(r.standard_normal(n), min(f0 * 2.0, 5000.0), 1.6)
        x = x + nrm(br) * (0.05 + 0.2 * np.exp(-t / 0.05))
        return x * ease(n, 0.07, dur, rel) * (1.0 + 0.08 * vib)
    return _memo(("flute", m, round(dur, 2), var % 2), make)


def strings(m, dur, vel=1.0, var=0, cut=2400.0, a=0.09):
    """Bowed-string style lead/line: detuned saws, delayed vibrato, low-pass."""
    f0 = hz(m)

    def make(r):
        rel = 0.25
        n = secs(dur + rel)
        t = np.arange(n) / SR
        vib = 1.0 + 0.004 * np.minimum(1.0, t / 0.35) ** 2 * np.sin(TAU * 5.3 * t + r.uniform(0, TAU))
        x = hp(lp(supersaw(f0 * vib, n, r, 3, 7.0), cut, 2), 120.0)
        return x * ease(n, a, dur, rel)
    return _memo(("str", m, round(dur, 2), var % 2, cut, a), make)


def pad(names, dur, attack=1.4, release=2.0, cut=1100.0, seed=0, cents=9.0, lowcut=90.0):
    """Stereo ensemble pad: independent detuned saw stacks per channel, 4-pole low-pass, slow drift."""
    def make(r):
        n = secs(dur + release)
        t = np.arange(n) / SR
        out = np.zeros((2, n))
        for c in range(2):
            for nm in names:
                out[c] += supersaw(hz(nm), n, r, 2, cents) * (0.8 + 0.4 * r.random())
            out[c] *= 1.0 + 0.12 * np.sin(TAU * r.uniform(0.09, 0.22) * t + r.uniform(0, TAU))
        out = gfdsp.filt(out, gfdsp._lp_secs(cut, 4, None) + gfdsp._hp_secs(lowcut, 2, None))
        return out * ease(n, attack, dur, release)
    return _memo(("pad", tuple(names), round(dur, 2), attack, release, cut, seed, cents), make)


def brass(names, dur, vel=1.0, var=0):
    """Low brass-like stab: saw stack through a low-pass that opens on the attack."""
    q = round(min(1.0, vel), 1)

    def make(r):
        rel = 0.12
        n = secs(dur + rel)
        x = sum(supersaw(hz(nm), n, r, 2, 6.0) for nm in names) / np.sqrt(len(names))
        cut = env(n, [(0, 300.0), (0.05, 900.0 + 1700.0 * q), (dur, 650.0 + 500.0 * q), (dur + rel, 300.0)], log=True)
        x = svf(x, cut, 1.3, "lp") * env(n, [(0, 0.0), (0.02, 1.0), (dur, 0.8), (dur + rel, 0.0)])
        return sat(x * 0.8, 1.2)
    return _memo(("brass", tuple(names), round(dur, 2), q), make)


def saw_bass(m, dur, vel=1.0, var=0, bright=1.0):
    """Driving filtered saw bass: two saws + sine, resonant low-pass envelope, oversampled saturation."""
    q = round(min(1.0, vel), 1)
    f = hz(m)

    def make(r):
        rel = 0.04
        n = secs(dur + rel)
        x = saw(f, n, r.random()) + 0.5 * saw(f * 1.006, n, r.random()) + 0.5 * sine(f, n)
        cut = env(n, [(0, 300.0 + 1900.0 * q * bright), (0.09, 480.0 + 420.0 * bright), (dur, 330.0), (dur + rel, 300.0)], log=True)
        x = sat_os(svf(x, cut, 2.2, "lp") * 0.8, 1.5)
        return x * env(n, [(0, 0.0), (0.004, 1.0), (0.06, 0.8), (dur, 0.65), (dur + rel, 0.0)])
    return _memo(("sawbass", m, round(dur, 2), q, bright), make)


def taiko(vel=1.0, var=0, f=58.0):
    """Deep skin drum: pitch-dropping body, a few membrane modes, stick noise, saturation."""
    q = round(vel, 1)

    def make(r):
        d = 0.9
        n = secs(d)
        x = thump(d, f * 2.4, f, 0.035, 0.55, a=0.002, harm=0.2)
        x += 0.35 * modal(n, [f * 1.59, f * 2.14, f * 2.65, f * 3.6], [1, .7, .5, .3], [.25, .2, .15, .1], r, detune=10.0)
        k = secs(0.07)
        x[:k] += (0.25 + 0.45 * q) * nz(k, r, 200.0, 2600.0) * perc(k, 0.0005, 0.03)
        x += 0.4 * nz(n, r, None, 250.0) * decay(n, 0.12)
        return sat(nrm(x) * (0.9 + 0.7 * q), 1.6)
    return _memo(("taiko", q, var % 3, f), make)


def kick(vel=1.0, var=0, dist=1.0):
    """Punchy low drum; dist > 1 gives the foundry's distorted version."""
    q = round(vel, 1)

    def make(r):
        x = thump(0.45, 165.0, 50.0, 0.021, 0.27, a=0.001, harm=0.2)
        k = secs(0.01)
        x[:k] += 0.5 * nz(k, r, 1200.0, 6000.0) * perc(k, 0.0003, 0.006)
        k = secs(0.08)
        x[:k] += 0.3 * nz(k, r, 100.0, 900.0) * perc(k, 0.0005, 0.04)
        return sat_os(nrm(x) * (0.8 + 0.5 * q) * dist, 1.6)
    return _memo(("kick", q, var % 2, dist), make)


def bigdrum(vel=1.0, var=0):
    """Backbeat drum: tom body with a broadband skin crack."""
    q = round(vel, 1)

    def make(r):
        x = thump(0.5, 190.0, 84.0, 0.03, 0.3, harm=0.25)
        k = secs(0.3)
        x[:k] += 0.75 * nz(k, r, 250.0, 5000.0) * perc(k, 0.0005, 0.14)
        x += 0.3 * modal(secs(0.5), [231.0, 343.0, 512.0], [1, .7, .4], [.2, .15, .1], r, detune=8.0)
        return sat(nrm(x) * (0.9 + 0.6 * q), 1.7)
    return _memo(("bigdrum", q, var % 3), make)


def tom(vel=1.0, var=0, f=90.0):
    def make(r):
        x = thump(0.5, f * 1.7, f, 0.03, 0.32, harm=0.2)
        k = secs(0.05)
        x[:k] += 0.4 * nz(k, r, 300.0, 3000.0) * perc(k, 0.0005, 0.025)
        return sat(nrm(x) * 1.2, 1.5)
    return _memo(("tom", var % 2, f), make)


def tick(vel=1.0, var=0, pitch=1.0):
    """Light metallic tick (hat substitute): inharmonic square cluster, high-passed, very short."""
    q = round(vel, 1)

    def make(r):
        n = secs(0.12)
        x = sum(square(fq * pitch * (1 + 0.01 * r.standard_normal()), n, 0.5, r.random()) for fq in (2050.0, 3070.0, 4130.0, 5410.0, 6790.0, 8210.0))
        x = lp(hp(x, 5500.0, 4), 11000.0) * perc(n, 0.0005, 0.035 + 0.04 * q)
        return sat(nrm(x + 0.4 * modal(n, [5230.0 * pitch, 7350.0 * pitch], [1, .6], [.04, .03], r, detune=10.0)) * 1.6, 2.0)
    return _memo(("tick", q, var % 4, pitch), make)


def anvil(vel=1.0, var=0, pitch=1.0):
    """Hammer on iron: bright inharmonic partial cluster with a short noise strike."""
    q = round(vel, 1)

    def make(r):
        n = secs(0.7)
        fr = np.array([523.0, 1378.0, 2212.0, 3140.0, 4385.0, 5820.0, 7460.0]) * pitch
        x = modal(n, fr, [.5, 1, .8, .6, .45, .3, .18], [.32, .26, .2, .15, .11, .08, .06], r, detune=5.0, beat=5.0)
        k = secs(0.012)
        x[:k] += (0.6 + 0.8 * q) * nz(k, r, 2500.0, 10000.0) * perc(k, 0.0002, 0.006)
        x[:secs(0.08)] += 0.5 * thump(0.08, 300.0, 160.0, 0.01, 0.04)
        return sat(nrm(x) * (0.9 + 0.5 * q), 1.5)
    return _memo(("anvil", q, var % 3, pitch), make)


def steam(vel=1.0, var=0):
    return _memo(("steam", round(vel, 1), var % 4), lambda r: nburst(0.16, r, 4000.0, 11000.0, 0.004, 0.05 + 0.07 * vel))


def rim(vel=1.0, var=0):
    def make(r):
        n = secs(0.12)
        x = modal(n, [820.0, 1650.0, 2480.0], [1, .6, .3], [.05, .035, .025], r, detune=12.0)
        k = secs(0.004)
        x[:k] += 0.6 * nz(k, r, 1500.0, 8000.0) * decay(k, 0.003)
        return x
    return _memo(("rim", var % 3), make)


def shaker(vel=1.0, var=0):
    return _memo(("shaker", round(vel, 1), var % 4), lambda r: nburst(0.1, r, 5000.0, 10500.0, 0.006, 0.03 + 0.03 * vel))


def softkick(vel=1.0, var=0):
    return _memo(("softkick", var % 2), lambda r: lp(thump(0.5, 120.0, 48.0, 0.03, 0.4, a=0.004) + 0.2 * nburst(0.5, r, 80.0, 500.0, 0.002, 0.08), 900.0))


def boom(var=0):
    """Deep section-marking impact."""
    def make(r):
        x = thump(2.2, 115.0, 41.0, 0.09, 1.7, a=0.003, harm=0.3)
        k = secs(1.0)
        x[:k] += 0.7 * nz(k, r, 50.0, 420.0) * perc(k, 0.002, 0.6)
        return sat(nrm(x) * 1.2, 1.4)
    return _memo(("boom", var), make)


def bigbell(m, ring=6.0, bright=2.2, var=0):
    return _memo(("bigbell", m, ring, bright, var), lambda r: fade(sat(nrm(bronze_bell(hz(m), ring * 0.8, r, t60=ring, bright=bright, strike=0.3, beat=0.7)) * 1.3, 1.4), 0.0, 0.6))


def riser(dur, seed=0, f0=300.0, f1=6500.0, power=2.0):
    """Stereo noise swell with a rising band: a breath into the next section."""
    def make(r):
        n = secs(dur)
        fc = env(n, [(0, f0), (dur, f1)], log=True)
        e = env(n, [(0, 0.0), (dur * 0.97, 1.0), (dur, 0.0)], power)
        return np.stack([nrm(sweep_bank(r.standard_normal(n), fc, 1.2)) * e for _ in range(2)])
    return _memo(("riser", round(dur, 2), seed, f0, f1, power), make)


def drone(S, partials, seed=0, harm=(1.0, 0.3, 0.12), depth=0.25):
    """Loop-seamless drone: every frequency and LFO is snapped to a whole number of cycles per loop."""
    r = rng_for("drone:%s:%d" % (S.name, seed))
    n = S.n
    t = np.arange(n) / SR
    q = lambda f: max(1.0, np.round(f * n / SR)) * SR / n
    out = np.zeros((2, n))
    for f, g in partials:
        for c, det in ((0, -0.07), (1, 0.07)):
            fq = q(f + det)
            x = sum(a * np.sin(TAU * q(fq * (i + 1)) * t + r.uniform(0, TAU)) for i, a in enumerate(harm))
            out[c] += g * x * (1.0 + depth * np.sin(TAU * q(r.uniform(0.03, 0.09)) * t + r.uniform(0, TAU)))
    return out


def bed(S, lo, hi, seed=0, depth=0.7):
    """Loop-seamless filtered-noise atmosphere (wind, water) with slow independent swells per side."""
    r = rng_for("bed:%s:%d" % (S.name, seed))
    n = S.n
    t = np.arange(n) / SR
    q = lambda f: max(1.0, np.round(f * n / SR)) * SR / n
    x = cfilt(r.standard_normal((2, n)), gfdsp._hp_secs(lo, 2, None) + gfdsp._lp_secs(hi, 2, None))
    for c in range(2):
        am = sum(np.sin(TAU * q(f) * t + r.uniform(0, TAU)) for f in (0.05, 0.11, 0.23)) / 3.0
        x[c] *= 1.0 + depth * am
    return x


def pads(S, buf, prog, attack=1.4, release=2.0, cut=1100.0, pre=0.3, gain=None):
    """prog = [(bar, bars, 'D3 A3 D4 F4'), ...]"""
    for i, (bar, nb, names) in enumerate(prog):
        g = 1.0 if gain is None else gain(bar)
        if g > 0:
            S.put(buf, pad(names.split(), nb * S.beats * S.spb + pre, attack, release, cut, seed=i), S.t(bar) - pre, g)


# =========================================================================== TITLE
def t_title():
    """D minor, ~70 bpm, 24 bars. Lonely bell motif (A-D-E-F | E) over a D pedal and slow pad; harp enters in B."""
    S = Song("title", 70, 24)
    prog = [(0, 2, "D3 A3 D4 F4"), (2, 2, "Bb2 F3 A3 D4"), (4, 2, "G2 D3 G3 Bb3 D4"), (6, 2, "A2 E3 A3 C4"),
            (8, 2, "D3 A3 E4 F4"), (10, 2, "F2 C3 A3 C4 F4"), (12, 2, "C3 G3 C4 E4"), (14, 2, "G2 D3 B3 D4"),
            (16, 2, "D3 A3 D4 F4"), (18, 2, "Bb2 F3 A3 D4"), (20, 2, "G2 D3 Bb3 E4"), (22, 1, "A2 E3 A3 D4"), (23, 1, "A2 E3 A3 E4")]
    b = S.layer()
    pads(S, b, prog, attack=1.6, release=2.2, cut=1200.0)
    S.mix(b, -22.5, rev=0.35, name="pad")
    S.mix(drone(S, [(73.42, 1.0), (110.0, 0.3), (146.83, 0.18)]), -25.0, rev=0.15, name="drone")
    S.mix(bed(S, 350.0, 1400.0, 1), -38.0, rev=0.3, name="wind")

    b = S.layer()
    A = "A4:1.5 D5:.5 E5 F5 | E5:3 r | D5:1.5 F5:.5 E5 D5 | A4:3 r | G4:1.5 Bb4:.5 D5 G5 | F5:2 E5 D5 | E5:1.5 C5:.5 D5 E5 | A4:3 r"
    B = "r A5:3 | F5 E5:3 | r C6:3 | A5 G5:3 | r G5:3 | E5 D5:3 | r B5:3 | A5 G5 D5:2"
    A2 = "A4:1.5 D5:.5 E5 F5 | E5:3 r | D5:1.5 F5:.5 E5 D5 | A4:3 r | G4:1.5 Bb4:.5 D5 G5 | F5:2 E5 D5 | E5:1.5 D5:.5 E5 A5 | E5:4"
    play(S, b, seq(A, 0), tbell, jitter=0.004, spread=0.12)
    play(S, b, [(bt, m, d, v * 0.8) for bt, m, d, v in seq(B, 8)], tbell, jitter=0.004, spread=0.2)
    play(S, b, seq(A2, 16), tbell, jitter=0.004, spread=0.12)
    S.mix(b, -17.0, rev=0.55, dly=0.32, name="bell")

    b = S.layer()
    arps = {8: ("D3 A3 E4 F4 A4", "A2 F3 A3 D4"), 10: ("F2 C3 A3 C4 F4", "C3 F3 A3 C4"), 12: ("C3 G3 E4 G4 C5", "G2 E3 G3 C4"),
            14: ("G2 D3 B3 D4 G4", "D3 G3 B3 D4"), 16: ("D3 A3 D4 F4 A4", "A2 D3 F3 A3"), 18: ("Bb2 F3 D4 F4 A4", "F3 Bb3 D4 F4"),
            20: ("G2 D3 Bb3 D4 E4", "D3 G3 Bb3 E4"), 22: ("A2 E3 A3 D4 E4", "A2 E3 A3 E4")}
    k = 0
    for bar, pair in arps.items():
        for half, names in enumerate(pair):
            for j, nm in enumerate(names.split()):
                v = (0.95 if j == 0 else 0.7 + 0.05 * j) * (0.85 if half else 1.0)
                S.put(b, harp(note(nm), 3.5, v, k, hf=0.8), S.t(bar + half, j * 0.5) + S.rng.normal(0, 0.005), v, -0.25 + 0.12 * j)
                k += 1
    S.mix(b, -19.5, rev=0.4, dly=0.12, name="harp")

    b = S.layer()
    for bar, g in ((0, 1.0), (8, 0.8), (16, 0.9)):
        S.put(b, boom(), S.t(bar), g)
    S.mix(b, -18.0, rev=0.4, name="boom")
    return S.master(rt60=3.2, damp=0.45, echo_beats=1.5, echo_fb=0.38, air=2.5)


# =========================================================================== RAMPARTS
def t_ramparts():
    """E minor, 100 bpm, 32 bars (A A' B A''). Low plucked 3-3-2 ostinato, taiko pulse, metal ticks, flute motif."""
    S = Song("ramparts", 100, 32)
    A = [("E2", "E3 B3 E4 G4"), ("C2", "C3 G3 E4 G4"), ("A1", "A2 E3 C4 E4"), ("B1", "B2 F#3 B3 D4")]
    Bc = [("C2", "C3 G3 C4 E4"), ("D2", "D3 A3 D4 F#4"), ("E2", "E3 B3 E4 G4"), ("B1", "B2 F#3 B3 E4")]
    form = A + A + Bc + A
    b = S.layer()
    pads(S, b, [(2 * i, 2, names) for i, (_, names) in enumerate(form)], attack=0.9, release=1.6, cut=1600.0,
         gain=lambda bar: 0.7 if bar < 8 else (1.15 if 16 <= bar < 24 else 1.0))
    S.mix(b, -22.5, rev=0.3, name="pad")

    b = S.layer()
    Pa = [(0, 0, 1.0), (3, 0, .7), (6, 7, .8), (8, 0, .9), (11, 12, .75), (14, 7, .7)]
    Pb = [(0, 0, 1.0), (3, 0, .7), (6, 7, .8), (8, 0, .9), (10, 12, .7), (12, 7, .75), (14, 12, .7)]
    k = 0
    for ci, (root, _) in enumerate(form):
        for half in (0, 1):
            bar = 2 * ci + half
            for step, iv, v in (Pa if (bar < 8 or half == 0) else Pb):
                S.put(b, lute_bass(note(root) + iv, 0.62, v, k), S.t(bar, step * 0.25) + S.rng.normal(0, 0.003), v)
                k += 1
    S.mix(b, -16.5, rev=0.08, name="ostinato")

    b = S.layer()
    for bar in range(32):
        if bar < 8:
            pat = "X.....o...x....." if bar % 4 != 3 else "X.....o...x...xx"
        elif bar % 4 == 3:
            pat = "X..o..x.x.xxX.xX" if bar in (15, 31) else "X..o..x...X.x.xx"
        else:
            pat = "X..o..x...X...o."
        hits(S, b, pat, [bar], taiko, jitter=0.002)
        if bar >= 8:
            hits(S, b, "....x.......x...", [bar], lambda v, i: taiko(v, i, 96.0), gain=0.55, pan=0.2)
    S.mix(b, -13.0, rev=0.16, name="taiko")

    b = S.layer()
    hits(S, b, "..x...x...x...x.", range(4, 8), tick, pan=0.3)
    hits(S, b, "..x.o.x...x.o.x.", range(8, 32), tick, pan=0.3)
    S.mix(b, -27.0, rev=0.1, name="ticks")

    b = S.layer()
    L1 = "r B4:2 E5 | D5:1.5 B4:2.5 | r G4:2 C5 | B4:1.5 G4:2.5 | r A4:2 E5 | D5:1.5 C5 B4:1.5 | r F#4:2 B4 | A4:1.5 F#4:2.5"
    L3 = "r B4:2 E5 | D5:1.5 B4:2.5 | r G4:2 C5 | B4:1.5 E5:2.5 | r A4:2 E5 | G5:1.5 F#5 E5:1.5 | r F#5:2 D5 | B4:1.5 F#4:2.5"
    play(S, b, seq(L1, 8), flute, pan=-0.12)
    play(S, b, seq(L3, 24), flute, pan=-0.12)
    S.mix(b, -18.0, rev=0.45, dly=0.2, name="flute")

    b = S.layer()
    L2 = "r E5:2 G5 | F#5:1.5 E5:2.5 | r D5:2 A5 | G5:1.5 F#5:2.5 | r E5:2 B5 | A5:1.5 G5 E5:1.5 | r E5:2 F#5 | F#5:1.5 B4:2.5"
    play(S, b, seq(L2, 16), strings, pan=0.12)
    S.mix(b, -19.0, rev=0.45, dly=0.15, name="strings")

    b = S.layer()
    counter = {25: "E4 G4 B4 E5", 27: "E4 G4 C5 E5", 29: "E4 A4 C5 E5", 31: "D4 F#4 B4 D5", 17: "G4 C5 E5 G5", 21: "G4 B4 E5 G5"}
    k = 0
    for bar, names in counter.items():
        for j, nm in enumerate(names.split()):
            S.put(b, harp(note(nm), 2.5, 0.8, k, hf=0.8), S.t(bar, 2.0 + 0.5 * j) + S.rng.normal(0, 0.004), 0.7 + 0.08 * j, 0.35)
            k += 1
    S.mix(b, -21.0, rev=0.4, dly=0.25, name="harp")

    b = S.layer()
    S.put(b, boom(), S.t(0), 1.0)
    S.put(b, boom(), S.t(16), 0.9)
    S.mix(b, -16.0, rev=0.35, name="boom")
    b = S.layer()
    for bar, beats, g in ((15, 4, 1.0), (23, 2, 0.6), (31, 4, 0.9)):
        d = beats * S.spb
        S.put(b, riser(d, bar), S.t(bar + 1) - d, g)
    S.mix(b, -23.0, rev=0.4, name="riser")
    return S.master(rt60=2.2, damp=0.45, echo_beats=0.75, echo_fb=0.35, air=3.5)


# =========================================================================== CISTERNS
def t_cisterns():
    """F# phrygian, 88 bpm, 32 bars. Drip plucks through a dotted-eighth ping-pong echo, glass bell motif on the
    F#-G semitone, deep pedal drone, sparse soft percussion."""
    S = Song("cisterns", 88, 32)
    A = ["F#2 C#3 F#3 A3", "G2 D3 G3 B3", "F#2 C#3 F#3 A3", "E2 B2 E3 G3"]
    Bc = ["B2 F#3 B3 D4", "G2 D3 B3 D4", "A2 E3 A3 C#4", "F#2 C#3 F#3 C#4"]
    form = A + A + Bc + A
    b = S.layer()
    pads(S, b, [(2 * i, 2, names) for i, names in enumerate(form)], attack=1.2, release=1.3, cut=820.0,
         gain=lambda bar: 1.2 if 16 <= bar < 24 else 1.0)
    S.mix(b, -23.0, rev=0.45, name="pad")

    # sub: F# pedal under the A sections, moving roots in B
    b = S.layer()
    def sub(nm, nbars):
        d = nbars * 4 * S.spb
        n = secs(d + 1.2)
        f = hz(nm)
        return ease(n, 0.5, d, 1.2) * (sine(2 * f, n) + 0.35 * sine(f, n, 0.2) + 0.2 * sine(4 * f, n, 0.4) + 0.08 * sine(6 * f, n))
    for bar, nb, nm in ((0, 16, "F#1"), (16, 2, "B1"), (18, 2, "G1"), (20, 2, "A1"), (22, 2, "F#1"), (24, 8, "F#1")):
        S.put(b, sub(nm, nb), S.t(bar) - 0.2, 1.0)
    S.mix(b, -23.0, name="sub")
    S.mix(drone(S, [(92.5, 1.0), (138.59, 0.4)], harm=(1.0, 0.2, 0.06)), -29.0, rev=0.3, name="drone")
    S.mix(bed(S, 1500.0, 5000.0, 2, depth=0.8), -41.0, rev=0.5, name="water")

    # drips: one 2-bar cell per chord
    cells = {"F#2 C#3 F#3 A3": [(0, "C#5"), (5, "F#5"), (11, "A5"), (14, "G5"), (19, "C#5"), (22, "E5"), (27, "F#5")],
             "G2 D3 G3 B3": [(0, "D5"), (5, "G5"), (11, "B5"), (14, "A5"), (19, "D5"), (22, "F#5"), (27, "G5")],
             "E2 B2 E3 G3": [(0, "B4"), (5, "E5"), (11, "G5"), (14, "F#5"), (19, "B4"), (22, "D5"), (27, "E5")],
             "B2 F#3 B3 D4": [(0, "F#5"), (6, "B5"), (12, "D6"), (19, "F#5"), (25, "B5")],
             "G2 D3 B3 D4": [(0, "D5"), (6, "G5"), (12, "B5"), (19, "D5"), (25, "G5")],
             "A2 E3 A3 C#4": [(0, "E5"), (6, "A5"), (12, "C#6"), (19, "E5"), (25, "A5")],
             "F#2 C#3 F#3 C#4": [(0, "C#5"), (6, "F#5"), (12, "C#6"), (19, "G5"), (25, "F#5")]}
    b = S.layer()
    k = 0
    for i, names in enumerate(form):
        for step, nm in cells[names]:
            if i == 15 and step > 20:
                continue                      # leave air before the loop point
            v = 1.0 if step == 0 else 0.6 + 0.3 * S.rng.random()
            S.put(b, drip(note(nm), 0.5, v, k), S.t(2 * i, step * 0.25) + S.rng.normal(0, 0.006), v, -0.3 if k % 2 else 0.3)
            k += 1
    S.mix(b, -19.5, rev=0.5, dly=0.6, name="drips")
    b = S.layer()                             # a few stray droplets, far away
    for _ in range(26):
        f = 1200.0 * (3.0 ** S.rng.random())
        S.put(b, drip(69 + 12 * np.log2(f / 440.0), 0.5, 1.0, 0), S.rng.uniform(0, S.n / SR), S.rng.uniform(0.3, 1.0), S.rng.uniform(-0.8, 0.8))
    S.mix(b, -31.0, rev=1.0, name="droplets")

    b = S.layer()
    M = "F#5:1.5 G5:.5 F#5:2 | E5 C#5:3 | D5:1.5 G5:.5 F#5:2 | D5 B4:3 | F#5:1.5 G5:.5 A5:2 | G5 F#5:3 | E5:1.5 G5:.5 F#5:2 | E5 B4:3"
    M3 = "F#5:1.5 G5:.5 F#5:2 | E5 C#5:3 | D5:1.5 G5:.5 F#5:2 | D5 B4:3 | F#5:1.5 G5:.5 A5:2 | G5 F#5:3 | E5:1.5 G5:.5 F#5:2 | E5 C#5:3"
    Mb = "r:2 F#5:2 | D5:4 | r:2 G5:2 | D5:4 | r:2 A5:2 | E5:2 C#5:2 | r:2 G5:2 | F#5:4"
    play(S, b, seq(M, 8), glass, jitter=0.004, spread=0.15)
    play(S, b, [(bt, m, d, v * 0.85) for bt, m, d, v in seq(Mb, 16)], glass, jitter=0.004, spread=0.25)
    play(S, b, seq(M3, 24), glass, jitter=0.004, spread=0.15)
    play(S, b, [(bt, m + 12, d, 0.35) for bt, m, d, v in seq(M3, 24) if d >= 2], glass, jitter=0.004, spread=0.3)
    S.mix(b, -19.0, rev=0.6, dly=0.25, name="glass")

    b = S.layer()
    for bar, nm in ((16, "B2"), (18, "G2"), (20, "A2"), (22, "F#2")):
        S.put(b, strings(note(nm), 2 * 4 * S.spb - 0.3, 1.0, bar, cut=420.0, a=0.6), S.t(bar), 1.0)
    S.mix(b, -24.0, rev=0.3, name="lowstr")

    b = S.layer()
    for bar in range(2, 32):
        hits(S, b, "X.......o......." if bar % 2 == 0 else "X.......o.....o.", [bar], softkick)
    S.mix(b, -15.5, rev=0.2, name="thump")
    b = S.layer()
    hits(S, b, "....x.......x..o", [x for x in range(8, 30)], rim, pan=-0.25)
    S.mix(b, -27.0, rev=0.6, dly=0.3, name="rim")
    b = S.layer()
    hits(S, b, "o.x.o.x.o.x.o.xo", range(16, 30), shaker, pan=0.3)
    S.mix(b, -33.0, rev=0.3, name="shaker")
    return S.master(rt60=3.6, damp=0.35, echo_beats=0.75, echo_fb=0.5, air=2.5)


# =========================================================================== FOUNDRY
def t_foundry():
    """C minor with a phrygian Db, 112 bpm, 36 bars (A A' B A'' + 4-bar breakdown). Filtered saw bass on a
    C-Db cell, distorted kick, anvils on 2 and 4, a tense minor-second lead."""
    S = Song("foundry", 112, 36)
    CM, AB, DB, G5, FM = ("C2", "C3 G3 C4 Eb4"), ("Ab1", "Ab2 Eb3 Ab3 C4"), ("Db2", "Db3 Ab3 Db4 F4"), ("G1", "G2 D3 G3 D4"), ("F2", "F2 C3 F3 Ab3 C4")
    A = [CM, CM, CM, CM, AB, AB, DB, G5]
    Bc = [FM, FM, CM, CM, FM, FM, DB, G5]
    form = A + A + Bc + A + [CM] * 4            # one chord per bar
    b = S.layer()
    prog = []
    for bar, (_, names) in enumerate(form):
        if prog and prog[-1][2] == names and prog[-1][1] < 4:
            prog[-1] = (prog[-1][0], prog[-1][1] + 1, names)
        else:
            prog.append((bar, 1, names))
    pads(S, b, prog, attack=0.7, release=1.2, cut=950.0, gain=lambda bar: 0.75 if bar < 8 else (0.6 if bar >= 32 else 1.0))
    S.mix(b, -23.0, rev=0.3, name="pad")

    cells = {"C2": ([0, 0, 0, 0, 0, 0, 1, 0], [0, 0, 12, 0, 0, 0, 3, 1]), "Ab1": ([0, 0, 12, 0, 0, 0, 7, 0],) * 2,
             "Db2": ([0, 0, 12, 0, 0, 7, 0, 0],) * 2, "G1": ([0, 0, 12, 0, 0, 0, 1, 0],) * 2, "F2": ([0, 0, 0, 0, 0, 0, 1, 0], [0, 0, 12, 0, 0, 0, 3, 1])}
    acc = [1.0, .7, .85, .7, .9, .7, .85, .75]
    b = S.layer()
    eighth = 0.5 * S.spb
    for bar in range(32):
        root = form[bar][0]
        cell = cells[root][bar % 2]
        for j, iv in enumerate(cell):
            S.put(b, saw_bass(note(root) + iv, eighth * 0.86, acc[j], j, bright=0.8 if bar < 8 else 1.0), S.t(bar, j * 0.5), acc[j])
    for bar in range(32, 36):                   # breakdown: one long, slowly opening note per bar
        d = 4 * S.spb
        n = secs(d)
        x = saw(hz("C2"), n, 0.1) + 0.5 * saw(hz("C2") * 1.006, n, 0.6) + 0.5 * sine(hz("C2"), n)
        op = 300.0 * (5.0 ** ((bar - 32 + np.arange(n) / n) / 4.0))
        S.put(b, sat_os(sweep_bank(x, op, 2.0, "lp", 6) * 0.7, 1.5) * ease(n, 0.01, d - 0.08, 0.08), S.t(bar), 0.8)
    S.mix(b, -15.5, rev=0.05, name="bass")

    b = S.layer()
    fk = lambda v, i: kick(v, i, 1.6)
    hits(S, b, "X.....x.X..o....", range(0, 8), fk)
    hits(S, b, "X..x..x.X..o..x.", [x for x in range(8, 32) if x % 8 != 7], fk)
    hits(S, b, "X..x..x.X.......", [15, 23, 31], fk)
    hits(S, b, "X...............", range(32, 36), fk)
    S.mix(b, -12.0, rev=0.06, name="kick")

    b = S.layer()
    for bar in range(36):
        if bar < 8:
            pat = "....X.......X..."
        elif bar < 16:
            pat = "....X..o....X.o."
        elif bar < 24:
            pat = "....X..o....X.o." if bar % 2 == 0 else "....X..o....X.xx"
        elif bar < 32:
            pat = "..o.X..o..o.X.o."
        else:
            pat = "X...x...X...x..." if bar < 35 else "X...x...X.x.x.x."
        hits(S, b, pat, [bar], lambda v, i: anvil(v, i, 1.0 if v > 0.5 else 1.26), pan=0.15, jitter=0.0015)
    S.mix(b, -17.5, rev=0.3, dly=0.08, name="anvil")

    b = S.layer()
    hits(S, b, "..x...x...x...x.", range(8, 32), steam, pan=-0.3)
    S.mix(b, -27.0, rev=0.2, name="steam")

    b = S.layer()
    for bar in (7, 15, 23, 31):
        for step, f, v in ((10, 130.0, .7), (12, 112.0, .8), (13, 112.0, .6), (14, 92.0, .9), (15, 78.0, 1.0)):
            S.put(b, tom(v, step, f), S.t(bar, step * 0.25), v, 0.3 - 0.04 * step)
    for step in range(16):                      # roll into the loop point
        v = 0.35 + 0.65 * (step / 15.0) ** 1.5
        S.put(b, tom(v, step, 110.0 if step % 2 else 84.0), S.t(35, step * 0.25), v, -0.2 if step % 2 else 0.2)
    S.mix(b, -15.0, rev=0.2, name="toms")

    lead = lambda m, d, v, i: sat(strings(m, d, v, i, cut=1700.0, a=0.03) * 1.6, 1.8)
    b = S.layer()
    L1 = "C4:1.5 Db4:.5 C4:2 | r:2 Eb4 Db4 | C4:1.5 Db4:.5 C4:2 | r:2 G4 F4 | Eb4:1.5 F4:.5 Eb4:2 | r:2 C4 Eb4 | Ab4:1.5 G4:.5 Ab4:2 | G4:4"
    L2 = "Ab4:1.5 G4:.5 Ab4:2 | r:2 C5 Bb4 | G4:1.5 Ab4:.5 G4:2 | r:2 Eb4 F4 | Ab4:1.5 G4:.5 Ab4:2 | r:2 C5 Db5 | Db5:1.5 C5:.5 Ab4:2 | G4:1.5 Ab4:.5 G4:2"
    play(S, b, seq(L1, 8), lead)
    play(S, b, seq(L2, 16), lead)
    play(S, b, seq(L1, 24), lead)
    S.mix(b, -18.5, rev=0.35, dly=0.22, name="lead")
    b = S.layer()
    play(S, b, [(bt, m + 12, d, v * 0.8) for bt, m, d, v in seq(L1, 24)], lambda m, d, v, i: fm_bell(hz(m), 1.2, ratio=1.41, index=2.2, t60=0.9, idx_t60=0.25, detune=5.0), spread=0.2)
    S.mix(b, -22.0, rev=0.5, dly=0.2, name="leadbell")

    b = S.layer()
    S.put(b, riser(8 * S.spb, 1, 250.0, 7000.0, 2.5), S.t(36) - 8 * S.spb, 1.0)
    S.put(b, riser(2 * S.spb, 2), S.t(16) - 2 * S.spb, 0.5)
    S.put(b, riser(2 * S.spb, 3), S.t(24) - 2 * S.spb, 0.5)
    S.mix(b, -21.0, rev=0.4, name="riser")
    b = S.layer()
    S.put(b, boom(), S.t(0), 1.0)
    S.put(b, boom(), S.t(16), 0.8)
    S.put(b, boom(), S.t(32), 0.9)
    S.mix(b, -16.0, rev=0.3, name="boom")
    return S.master(rt60=1.7, damp=0.5, echo_beats=0.75, echo_fb=0.33, air=2.5)


# =========================================================================== BELFRY
def t_belfry():
    """D minor, 132 bpm, 40 bars (A A' B A'' + 8-bar climb). 16th-note string ostinato, pounding drums, a bronze
    bell on the strong bars; the last eight bars climb D-E-F-G-A-Bb-B-C# and resolve onto bar 1."""
    S = Song("belfry", 132, 40)
    # (bass root, third, fifth, pad voicing)
    DM, BB, GM, AJ = ("D2", 3, 7, "D3 A3 D4 F4"), ("Bb1", 4, 7, "Bb2 F3 Bb3 D4"), ("G1", 3, 7, "G2 D3 G3 Bb3"), ("A1", 4, 7, "A2 E3 A3 C#4")
    FJ, CJ = ("F2", 4, 7, "F3 A3 C4 F4"), ("C2", 4, 7, "C3 G3 C4 E4")
    two = lambda *cs: [c for c in cs for _ in (0, 1)]
    climb = [("D2", 3, 7, "D3 A3 D4 F4"), ("E2", 3, 8, "E3 G3 C4 E4"), ("F2", 4, 7, "F3 A3 C4 F4"), ("G2", 3, 7, "G3 Bb3 D4 G4"),
             ("A2", 4, 7, "A3 C#4 E4 A4"), ("Bb2", 4, 7, "Bb3 D4 F4 Bb4"), ("B2", 3, 6, "B3 D4 F4 B4"), ("C#3", 3, 8, "C#4 E4 A4 C#5")]
    form = two(DM, BB, GM, AJ) * 2 + two(FJ, CJ, GM, AJ) + two(DM, BB, GM, AJ) + climb
    sect = lambda bar: bar // 8

    b = S.layer()
    prog = []
    for bar, c in enumerate(form):
        if prog and prog[-1][2] == c[3]:
            prog[-1] = (prog[-1][0], prog[-1][1] + 1, c[3])
        else:
            prog.append((bar, 1, c[3]))
    pads(S, b, prog, attack=0.5, release=0.9, cut=1500.0, pre=0.15,
         gain=lambda bar: 0.85 if bar < 8 else (1.0 + 0.08 * (bar - 32) if bar >= 32 else 1.0))
    S.mix(b, -22.5, rev=0.3, name="pad")

    # ostinato: root/fifth/third cell in 16ths (an octave above the bass)
    b = S.layer()
    six = 0.25 * S.spb
    k = 0
    for bar, (root, third, fifth, _) in enumerate(form):
        base = note(root) + 12
        cell = [0, 0, fifth, 0, third, 0, fifth, 0, 12, 0, fifth, 0, third, 0, fifth, third]
        if sect(bar) == 2:
            cell = [0, None, fifth, None, 12, None, fifth, 0, None, 0, fifth, None, 12, None, fifth, None]
        for j, iv in enumerate(cell):
            if iv is None:
                continue
            v = (1.0 if j % 4 == 0 else 0.62) * (0.9 if bar < 8 else 1.0)
            S.put(b, harp(base + iv, six * 2.2, v, k, ring=1.1, hf=0.28), S.t(bar, j * 0.25), v, -0.2)
            k += 1
    S.mix(b, -18.0, rev=0.12, name="ostinato")

    b = S.layer()
    eighth = 0.5 * S.spb
    for bar, (root, _, _, _) in enumerate(form):
        cell = [0, 0, 12, 0, 0, 12, 0, 12] if sect(bar) != 2 else [0, None, None, 0, None, None, 0, None]
        for j, iv in enumerate(cell):
            if iv is None:
                continue
            v = 1.0 if j in (0, 4) else 0.75
            S.put(b, saw_bass(note(root) + iv, eighth * (0.85 if sect(bar) != 2 else 2.4), v, j, bright=0.9), S.t(bar, j * 0.5), v)
    S.mix(b, -16.5, rev=0.04, name="bass")

    b, b2, b3 = S.layer(), S.layer(), S.layer()
    for bar in range(40):
        s = sect(bar)
        if s == 2:
            hits(S, b, "X.........x.....", [bar], kick)
            hits(S, b2, "........X.......", [bar], bigdrum)
            hits(S, b3, "x.o.x.o.x.o.x.o.", [bar], tick, pan=0.3)
        else:
            hits(S, b, "X..x..X...x.X..." if bar % 2 == 0 else "X..x..X...x.X.x.", [bar], kick)
            hits(S, b2, "....X.......X..." if bar != 39 else "....X.......X.XX", [bar], bigdrum)
            hits(S, b3, "x.x.x.x.x.x.x.x." if s == 0 else "x.X.x.X.x.X.x.Xo", [bar], tick, pan=0.3)
    S.mix(b, -11.5, rev=0.05, name="kick")
    S.mix(b2, -13.5, rev=0.2, name="bigdrum")
    S.mix(b3, -26.5, rev=0.1, name="ticks")

    b = S.layer()
    for bar in (3, 7, 11, 15, 23, 27, 31, 35):
        for step, f, v in ((12, 150.0, .8), (13, 150.0, .6), (14, 118.0, .9), (15, 92.0, 1.0)):
            S.put(b, tom(v, step, f), S.t(bar, step * 0.25), v, 0.35 - 0.05 * step)
    for bar in (37, 38, 39):
        for step in range(16):
            v = (0.3 + 0.7 * ((bar - 37) * 16 + step) / 47.0) * (1.0 if step % 4 == 0 else 0.8)
            S.put(b, tom(v, step, (150.0, 118.0, 92.0)[(step // 2) % 3]), S.t(bar, step * 0.25), v, 0.3 * np.sin(step))
    S.mix(b, -15.0, rev=0.2, name="toms")

    b = S.layer()
    for bar, g in ((0, 1.0), (4, 0.6), (8, 1.0), (12, 0.6), (16, 0.9), (20, 0.5), (24, 1.0), (28, 0.6), (32, 1.0), (34, 0.8), (36, 0.9), (38, 0.9), (39, 0.8)):
        S.put(b, bigbell(note("D3"), 5.0, 2.4), S.t(bar), g)
    S.put(b, bigbell(note("D3"), 5.0, 2.4), S.t(39, 2.0), 0.8)
    S.mix(b, -15.5, rev=0.45, name="bell")

    b = S.layer()
    for bar, (root, third, fifth, _) in enumerate(form):
        s = sect(bar)
        if s in (1, 3):
            names = [note(root) + 12, note(root) + 12 + fifth, note(root) + 24]
            for step, v in ((0, 1.0), (6, 0.8), (12, 0.9)):
                S.put(b, brass(tuple(names), 0.22, v), S.t(bar, step * 0.25), v, 0.15)
        elif s == 4:
            names = [note(root) + 12, note(root) + 12 + fifth, note(root) + 24, note(root) + 24 + third]
            S.put(b, brass(tuple(names), 4 * S.spb * 0.95, 0.6 + 0.05 * (bar - 32)), S.t(bar), 0.7 + 0.06 * (bar - 32), 0.15)
    S.mix(b, -19.0, rev=0.3, name="brass")

    b = S.layer()
    L1 = ("D5:.75 D5:.75 F5:.5 E5 D5 | A4:2 r:2 | D5:.75 D5:.75 F5:.5 G5 F5 | D5:2 r:2 | G5:.75 G5:.75 A5:.5 G5 F5 | D5:2 r Bb4 | "
          "A4:.75 A4:.75 C#5:.5 E5 A5 | G5:1.5 F5:.5 E5:2")
    L2 = "A5:3 G5 | F5:4 | G5:3 E5 | C5:4 | Bb5:3 A5 | G5:2 D5:2 | E5:2 C#5:2 | A4:3 r"
    L4 = "A5:4 | G5:2 C6:2 | A5:2 C6:2 | Bb5:2 D6:2 | C#6:2 E6:2 | D6:2 F6:2 | D6 F6 D6 F6 | E6 C#6 E6:2"
    ld = lambda m, d, v, i: strings(m, d * 0.92, v, i, cut=2600.0, a=0.03)
    play(S, b, seq(L1, 8), ld)
    play(S, b, seq(L2, 16), lambda m, d, v, i: strings(m, d * 0.97, v, i, cut=2200.0, a=0.12))
    play(S, b, seq(L1, 24), ld)
    play(S, b, [(bt, m + 12, d, v * 0.45) for bt, m, d, v in seq(L1, 24)], ld, pan=0.2)
    play(S, b, [(bt, m, d, v * (0.75 + 0.04 * (bt // 4 - 32))) for bt, m, d, v in seq(L4, 32)], lambda m, d, v, i: strings(m, d * 0.97, v, i, cut=2800.0, a=0.06))
    S.mix(b, -17.5, rev=0.4, dly=0.15, name="lead")

    b = S.layer()
    S.put(b, riser(16 * S.spb, 1, 250.0, 8000.0, 2.2), S.t(40) - 16 * S.spb, 1.0)
    S.put(b, riser(4 * S.spb, 2), S.t(16) - 4 * S.spb, 0.5)
    S.put(b, riser(4 * S.spb, 3), S.t(24) - 4 * S.spb, 0.5)
    S.mix(b, -21.0, rev=0.4, name="riser")
    b = S.layer()
    for bar, g in ((0, 1.0), (8, 0.8), (16, 0.9), (24, 0.9), (32, 0.8)):
        S.put(b, boom(), S.t(bar), g)
    S.mix(b, -16.0, rev=0.3, name="boom")
    return S.master(rt60=2.3, damp=0.45, echo_beats=0.75, echo_fb=0.3, air=2.5)


# =========================================================================== REST
def t_rest():
    """F lydian, 76 bpm, 24 bars, no drums. Warm pad, harp arpeggio in eighths, a sparse celesta line that leans
    on the raised fourth (B natural)."""
    S = Song("rest", 76, 24)
    FM7 = ("F2", "A3 C4 E4", "F3 C4 E4 A4 C5 A4 E4 C4")
    GF = ("F2", "G3 B3 D4", "F3 B3 D4 G4 B4 G4 D4 B3")
    EM7 = ("E2", "G3 B3 D4", "E3 B3 D4 G4 B4 G4 D4 B3")
    AM7 = ("A2", "G3 C4 E4", "A3 E4 G4 C5 E5 C5 G4 E4")
    DM9 = ("D2", "F3 A3 C4 E4", "D3 A3 C4 E4 F4 E4 C4 A3")
    G6 = ("G2", "G3 B3 D4 E4", "G3 B3 D4 E4 G4 E4 D4 B3")
    CA9 = ("G2", "G3 C4 D4 E4", "G3 C4 D4 E4 G4 E4 D4 C4")
    form = [FM7, GF, EM7, AM7, DM9, EM7, FM7, G6, FM7, GF, AM7, CA9]      # two bars each
    b = S.layer()
    pads(S, b, [(2 * i, 2, c[1]) for i, c in enumerate(form)], attack=1.5, release=2.2, cut=1500.0, pre=0.4)
    S.mix(b, -22.0, rev=0.4, name="pad")

    b = S.layer()
    for i, c in enumerate(form):
        d = 8 * S.spb
        n = secs(d + 1.0)
        f = hz(c[0])
        x = (sine(f, n) + 0.35 * sine(2 * f, n, 0.1) + 0.12 * sine(3 * f, n, 0.3)) * ease(n, 0.25, d - 0.2, 1.2)
        S.put(b, x, S.t(2 * i), 1.0)
    S.mix(b, -23.0, rev=0.1, name="bass")

    b = S.layer()
    k = 0
    for i, c in enumerate(form):
        names = c[2].split()
        for half in (0, 1):
            for j, nm in enumerate(names):
                if half == 1 and j >= 6 and i % 2 == 1:
                    continue                              # breathe at the end of each 4-bar phrase
                v = (0.95 if j == 0 else 0.62 + 0.04 * (j % 4)) * (0.9 if half else 1.0)
                S.put(b, harp(note(nm), 3.0, v, k, ring=2.6, hf=0.8), S.t(2 * i + half, j * 0.5) + S.rng.normal(0, 0.005), v, -0.3 + 0.6 * ((j * 3) % 8) / 7.0)
                k += 1
    S.mix(b, -18.0, rev=0.4, dly=0.1, name="harp")

    b = S.layer()
    A = "r:2 A5:2 | G5 E5:3 | r:2 B5:2 | A5 G5:3 | r:2 D5 E5 | G5:4 | r:2 E5:2 | C5 A4:3"
    Bm = "r F5 A5:2 | E5:4 | r G5 B5:2 | D5:4 | r A5 C6:2 | B5 A5:3 | r G5 E5:2 | D5:4"
    A2 = "r:2 A5:2 | G5 E5:3 | r:2 B5:2 | A5 G5:3 | r:2 E5:2 | C5 E5:3 | r:2 D5:2 | C5:4"
    play(S, b, seq(A, 0) + seq(Bm, 8) + seq(A2, 16), celesta, jitter=0.005, spread=0.15)
    S.mix(b, -19.5, rev=0.6, dly=0.3, name="celesta")
    S.mix(bed(S, 300.0, 1200.0, 3, depth=0.6), -40.0, rev=0.3, name="air")
    return S.master(rt60=2.9, damp=0.45, echo_beats=1.5, echo_fb=0.35, air=3.0)


TRACKS = {
    "title": (t_title, loop_len(70, 24)),
    "ramparts": (t_ramparts, loop_len(100, 32)),
    "cisterns": (t_cisterns, loop_len(88, 32)),
    "foundry": (t_foundry, loop_len(112, 36)),
    "belfry": (t_belfry, loop_len(132, 40)),
    "rest": (t_rest, loop_len(76, 24)),
}


def render(name):
    return TRACKS[name][0]()
