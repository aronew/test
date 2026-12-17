"""Gloamfall one-shot sound effects. Every sound is a small layered patch built from gfdsp
primitives; SFX maps name -> (builder, length_seconds, loudness_target_dB, clip_allowance_dB)."""
import numpy as np

from gfdsp import (SR, TAU, band, bp, bronze_bell, db, decay, env, fade, fm_bell, hann_bump, hp, lin, lp, modal, noise,
                   perc, place, pluck, resonate, rms, rng_for, room, sat, sat_os, saw, secs, sine, soft_limit, square,
                   supersaw, svf, window_loudness, hz)


# --------------------------------------------------------------------------- building blocks
def nrm(x, pk=1.0):
    m = np.max(np.abs(x))
    return x * (pk / m) if m > 0 else x


def nz(n, r, lo=None, hi=None, color="white", order=2):
    """Band-limited noise scaled so peaks sit near 1."""
    x = noise(n, r, color)
    if lo and hi:
        x = band(x, lo, hi, order)
    elif lo:
        x = hp(x, lo, order)
    elif hi:
        x = lp(x, hi, order)
    return x / (rms(x) + 1e-12) * 0.33


def nburst(dur, r, lo=None, hi=None, a=0.0004, t60=0.05, color="white", order=2):
    n = secs(dur)
    return nz(n, r, lo, hi, color, order) * perc(n, a, t60)


def thump(dur, f0, f1, tp=0.03, t60=0.15, a=0.001, harm=0.0):
    """Sine with an exponential pitch drop f0 -> f1: the low body of every impact."""
    n = secs(dur)
    t = np.arange(n) / SR
    ph = TAU * np.cumsum(f1 + (f0 - f1) * np.exp(-t / tp)) / SR
    return (np.sin(ph) + harm * np.sin(2 * ph + 0.5)) * perc(n, a, t60)


def whoosh(dur, r, fpts, epts, q=1.5, color="white", curve=1.0):
    """Band-passed noise whose centre frequency follows fpts (Hz) and level follows epts."""
    n = secs(dur)
    y = svf(noise(n, r, color), env(n, fpts, log=True), q, "bp")
    return y / (rms(y) + 1e-12) * 0.3 * env(n, epts, curve)


def creak(dur, r, rate_pts, res, q=10.0, jitter=0.25, gains=None):
    """Stick-slip creak: a jittered pulse train exciting a bank of wooden/stony resonances."""
    n = secs(dur)
    rate = env(n, rate_pts, log=True)
    imp = np.zeros(n)
    t = 0.0
    while True:
        i = int(t * SR)
        if i >= n:
            break
        imp[i] += r.uniform(0.5, 1.0) * r.choice([1.0, 1.0, -1.0])
        t += (1.0 / rate[i]) * max(0.2, 1.0 + jitter * r.standard_normal())
    src = np.convolve(imp, hann_bump(secs(0.0012)))[:n]
    g = gains or [1.0 / (1 + 0.5 * i) for i in range(len(res))]
    return nrm(resonate(src, res, [q] * len(res), g))


def grains(dur, r, count, maker, t0=0.0, t1=None, tpow=1.5, gpow=1.0):
    """Scatter `count` small grains, denser and louder early (debris, sparks, shards)."""
    buf = np.zeros(secs(dur))
    t1 = dur * 0.85 if t1 is None else t1
    for _ in range(count):
        u = r.random() ** tpow
        place(buf, maker(r), secs(t0 + (t1 - t0) * u), (1.0 - u) ** gpow * r.uniform(0.4, 1.0))
    return buf


def g_rock(lo=250.0, hi=1600.0):
    def f(r):
        d = r.uniform(0.03, 0.09)
        n = secs(d)
        return nrm(bp(r.standard_normal(n), lo * (hi / lo) ** r.random(), r.uniform(2.5, 5.0))) * perc(n, 0.0004, d * 1.5)
    return f


def g_shard(lo=1800.0, hi=8000.0, t=(0.05, 0.16)):
    def f(r):
        d = r.uniform(*t)
        f0 = lo * (hi / lo) ** r.random()
        return modal(secs(d), [f0, f0 * r.uniform(1.35, 1.7), f0 * r.uniform(2.1, 2.9)], [1, .6, .3], [d, d * .8, d * .6])
    return f


def g_wood(lo=300.0, hi=1500.0):
    def f(r):
        d = r.uniform(0.04, 0.1)
        f0 = lo * (hi / lo) ** r.random()
        x = modal(secs(d), [f0, f0 * r.uniform(1.5, 1.9), f0 * r.uniform(2.4, 3.2)], [1, .7, .4], [d, d * .8, d * .6])
        k = secs(0.002)
        x[:k] += 0.5 * r.standard_normal(k) * decay(k, 0.002)
        return x
    return f


def g_spark(r):
    return nburst(0.004, r, 2500, 9000, 0.0002, 0.003)


def shimmer(dur, r, freqs, amps=None, glide=1.0, t60=0.4, a=0.004, trem=0.25, rate=(7.0, 15.0), detune=5.0, gcurve=1.0):
    """Magic layer: each partial is a detuned pair with its own tremolo, optional pitch glide."""
    n = secs(dur)
    t = np.arange(n) / SR
    gl = env(n, [(0, 1.0), (dur, glide)], gcurve, log=True) if glide != 1.0 else 1.0
    out = np.zeros(n)
    for i, f in enumerate(freqs):
        am = amps[i] if amps else 1.0 / (1 + 0.35 * i)
        for _ in range(2):
            ff = f * 2 ** (r.normal(0, detune) / 1200.0) * gl
            tr = 1.0 + trem * np.sin(TAU * r.uniform(*rate) * t + r.uniform(0, TAU))
            out += 0.5 * am * sine(ff, n, r.random()) * tr
    return out * perc(n, a, t60)


def ping(dur, r, f0, ratios=(1.0, 1.63, 2.39, 3.3), t60=0.16, beat=6.0):
    """Small bright inharmonic metal ping (coins, keys, glints)."""
    k = len(ratios)
    return modal(secs(dur), [f0 * x for x in ratios], [1.0 / (1 + 0.8 * i) for i in range(k)],
                 [t60 / (1 + 0.3 * i) for i in range(k)], r, detune=3.0, beat=beat)


def gran_am(n, r, rate=70.0, power=2.0):
    """Random 'crinkle' amplitude curve (0..1) for rustles and scrapes."""
    a = np.abs(lp(r.standard_normal(n), rate, 2)) ** power
    return a / (a.max() + 1e-12)


def mix(dur, *layers):
    buf = np.zeros(secs(dur))
    for sig, at, g in layers:
        place(buf, sig, secs(at), g)
    return buf


# --------------------------------------------------------------------------- hero movement
def s_jump(r):
    d = 0.13
    return mix(d,
               (whoosh(d, r, [(0, 420), (0.05, 1500), (d, 1900)], [(0, 0.55), (0.018, 1.0), (0.06, 0.45), (d, 0.0)], q=1.1), 0, 1.0),
               (whoosh(d, r, [(0, 1800), (d, 4200)], [(0, 0.3), (0.02, 0.5), (d, 0.0)], q=0.9), 0, 0.35),
               (thump(0.09, 170, 95, 0.02, 0.06), 0, 0.14))


def s_jump2(r):
    d = 0.19
    n = secs(d)
    gl = env(n, [(0, 1.0), (d, 1.5)], 0.7)
    t = np.arange(n) / SR
    sh = sum(a * sine(f * gl, n, r.random()) for f, a in [(1320, 1.0), (1986, 0.6), (2655, 0.35), (3962, 0.2)])
    sh = sh * perc(n, 0.006, 0.14) * (1 + 0.2 * np.sin(TAU * 31 * t))
    return mix(d,
               (whoosh(d, r, [(0, 2500), (0.06, 5200), (d, 6500)], [(0, 0.6), (0.012, 1), (0.07, 0.4), (d, 0)], q=0.8), 0, 0.8),
               (whoosh(d, r, [(0, 500), (d, 1400)], [(0, 0.5), (0.02, 0.8), (d, 0)], q=1.0), 0, 0.45),
               (sh, 0, 0.07))


def s_land(r):
    d = 0.16
    return mix(d,
               (thump(d, 135, 58, 0.018, 0.2, harm=0.2), 0, 0.5),
               (nburst(d, r, 80, 700, 0.0008, 0.15), 0, 1.0),
               (nburst(0.006, r, 900, 4000, 0.0003, 0.004), 0, 0.5),
               (nburst(d, r, 2500, 8000, 0.004, 0.2), 0.004, 0.2))


def s_roll(r):
    d = 0.32
    n = secs(d)
    e = env(n, [(0, 0.5), (0.03, 1.0), (0.10, 0.45), (0.17, 0.85), (0.24, 0.4), (d, 0.0)])
    fc = env(n, [(0, 500), (0.05, 1300), (0.11, 700), (0.18, 1500), (0.25, 800), (d, 500)], log=True)
    x = svf(noise(n, r, "pink"), fc, 0.9, "bp")
    x = x / rms(x) * 0.3 * e
    hi = nz(n, r, 2000, 6000) * e * e * 0.22
    return mix(d, (x, 0, 1.0), (hi, 0, 1.0), (thump(0.1, 120, 60, 0.02, 0.07), 0, 0.2), (thump(0.1, 105, 58, 0.02, 0.06), 0.165, 0.13))


def s_dodge(r):
    d = 0.2
    n = secs(d)
    z = sine(env(n, [(0, 1800), (0.09, 3700), (d, 3900)], log=True), n) * perc(n, 0.004, 0.1)
    return mix(d,
               (whoosh(d, r, [(0, 900), (0.05, 5200), (0.12, 2600), (d, 1200)], [(0, 0.7), (0.02, 1.0), (0.08, 0.5), (d, 0)], q=2.2), 0, 1.0),
               (whoosh(d, r, [(0, 2500), (0.04, 9000), (d, 4000)], [(0, 0.5), (0.015, 1), (0.07, 0.25), (d, 0)], q=1.2), 0, 0.5),
               (z, 0, 0.035))


def _step(r, body, bright):
    d = 0.075
    n = secs(d)
    return mix(d,
               (nburst(0.02, r, 1500, 6000, 0.0003, 0.012), 0, 0.5 * bright),
               (nrm(bp(r.standard_normal(n), body, 2.5)) * perc(n, 0.0006, 0.085), 0, 0.8),
               (nrm(bp(r.standard_normal(n), body * 5.2, 3.0)) * perc(n, 0.0005, 0.05), 0, 0.3 * bright),   # stony "tok"
               (thump(d, body * 0.55, body * 0.4, 0.01, 0.08), 0, 0.3),
               (nburst(0.068, r, 2500, 7000, 0.003, 0.09), 0.006, 0.14 * bright))


def s_step1(r):
    return _step(r, 190.0, 1.0)


def s_step2(r):
    return _step(r, 225.0, 0.8)


def s_step3(r):
    return _step(r, 165.0, 1.2)


def s_ladder(r):
    d = 0.085
    return mix(d,
               (modal(secs(d), [410, 765, 1180, 1730], [1, .7, .45, .25], [.085, .07, .05, .035], r, detune=10), 0, 1.0),
               (nburst(0.006, r, 1200, 7000, 0.0002, 0.004), 0, 0.6),
               (creak(0.07, r, [(0, 140), (0.07, 220)], [520, 1150, 2100], q=9) * decay(secs(0.07), 0.1), 0.01, 0.4))


def s_mantle(r):
    d = 0.16
    n = secs(d)
    scrape = nz(n, r, 1800, 7000) * (0.3 + 0.7 * gran_am(n, r, 160.0, 1.0)) * env(n, [(0, 0.2), (0.03, 1), (0.1, 0.6), (d, 0)])
    return mix(d,
               (whoosh(d, r, [(0, 700), (0.06, 1500), (d, 900)], [(0, 0.6), (0.02, 1), (0.09, 0.5), (d, 0)], q=0.8, color="pink"), 0, 1.0),
               (scrape, 0, 0.5),
               (thump(0.06, 150, 80, 0.012, 0.04), 0, 0.2))


# --------------------------------------------------------------------------- hero combat
def s_swing(r):
    d = 0.17
    n = secs(d)
    sing = sine(env(n, [(0, 3300), (d, 2900)]), n) * env(n, [(0, 0), (0.03, 1), (d, 0)])
    return mix(d,
               (whoosh(d, r, [(0, 800), (0.055, 4600), (0.11, 2200), (d, 1000)], [(0, 0.35), (0.035, 1.0), (0.075, 0.55), (d, 0.0)], q=1.7), 0, 1.0),
               (whoosh(d, r, [(0, 2000), (0.05, 8500), (d, 1800)], [(0, 0.2), (0.04, 0.7), (0.08, 0.3), (d, 0)], q=1.0), 0, 0.45),
               (sing, 0, 0.012))


def s_swing_heavy(r):
    d = 0.32
    n = secs(d)
    e = env(n, [(0, 0.3), (0.12, 1), (0.2, 0.6), (d, 0)])
    low = nz(n, r, None, 180.0) * e * 1.1 + sine(62.0, n) * e * 0.14
    return mix(d,
               (whoosh(d, r, [(0, 260), (0.13, 1900), (0.22, 900), (d, 450)], [(0, 0.3), (0.11, 1), (0.19, 0.6), (d, 0)], q=1.25), 0, 1.0),
               (whoosh(d, r, [(0, 900), (0.12, 4200), (d, 1500)], [(0, 0.15), (0.12, 0.6), (0.2, 0.3), (d, 0)], q=1.0), 0, 0.4),
               (low, 0, 0.8))


def _hit_core(r, d, f0, f1, tdec, body_hi, low=0.42, k=1.0):
    """Shared impact body: click + broadband smack + mid slap + crisp top + pitch-dropping thump."""
    n = secs(d)
    return mix(d,
               (nburst(0.004, r, 2500, 11000, 0.0001, 0.003), 0, 1.0),
               (nburst(d, r, 280, body_hi, 0.0004, 0.17 * k), 0, 1.5),
               (nrm(bp(r.standard_normal(n), 1100.0, 1.2)) * perc(n, 0.0005, 0.08 * k), 0, 0.55),
               (nburst(0.1, r, 2000, 7000, 0.0003, 0.06 * k), 0, 0.6),
               (thump(d, f0, f1, 0.016, tdec, harm=0.25), 0, low))


def s_hit(r):
    return sat(nrm(_hit_core(r, 0.15, 190, 62, 0.2, 3000.0)) * 1.1, 1.7)


def s_hit_crit(r):
    d = 0.26
    core = sat(nrm(_hit_core(r, d, 150, 46, 0.34, 2400.0, 0.5, 1.5)) * 1.15, 1.9)
    sl = modal(secs(d), [2150, 3420, 4760, 6310, 7900], [1, .8, .6, .4, .25], [.3, .26, .21, .17, .13], r, detune=5, beat=9)
    sn = whoosh(0.12, r, [(0, 9000), (0.1, 2800)], [(0, 1), (0.02, 0.7), (0.12, 0)], q=2.5)
    return mix(d, (core, 0, 1.0), (sl, 0, 0.3), (sn, 0, 0.7))


def s_kill(r):
    d = 0.42
    n = secs(d)
    cr = nburst(0.22, r, 200, 3500, 0.0004, 0.16) * (0.45 + 0.9 * gran_am(secs(0.22), r, 300.0, 1.0))
    dis = whoosh(0.37, r, [(0, 2500), (0.37, 7500)], [(0, 0.6), (0.05, 1), (0.37, 0)], q=1.0) * (0.25 + 0.75 * gran_am(secs(0.37), r, 55.0, 1.5))
    bl = np.zeros(n)
    for t0 in (0.05, 0.1, 0.16, 0.22, 0.29):
        k = secs(0.045)
        f = r.uniform(1300, 2600)
        place(bl, sine(env(k, [(0, f), (0.045, f * 1.3)], log=True), k) * hann_bump(k), secs(t0), r.uniform(0.5, 1.0))
    core = sat(nrm(mix(0.3, (nburst(0.004, r, 2500, 11000, 0.0001, 0.003), 0, 0.8), (cr, 0, 1.6), (nburst(0.1, r, 2000, 7000, 0.0003, 0.06), 0, 0.5),
                       (thump(0.3, 160, 52, 0.02, 0.22), 0, 0.42))) * 1.1, 1.8)
    return mix(d, (core, 0, 1.0), (dis, 0.03, 0.8), (bl, 0, 0.07))


def s_hurt(r):
    d = 0.26
    n = secs(0.21)
    f = env(n, [(0, 128), (0.05, 112), (0.21, 78)], log=True) * (1 + 0.03 * nrm(lp(r.standard_normal(n), 25.0)))
    g = resonate(saw(f, n) + 0.5 * square(f * 0.5, n), [520, 980, 2300], [4, 5, 6], [1, 0.6, 0.15])
    g = sat_os(nrm(g) * 2.6, 1.0) * env(n, [(0, 0.4), (0.02, 1), (0.1, 0.6), (0.21, 0)])
    blow = mix(0.2, (nburst(0.12, r, 90, 900, 0.0005, 0.06), 0, 1.0), (thump(0.18, 140, 55, 0.02, 0.1), 0, 0.8),
               (nburst(0.004, r, 1500, 6000, 0.0002, 0.003), 0, 0.4))
    return lp(mix(d, (sat(nrm(blow), 1.5), 0, 1.0), (g, 0.004, 0.5)), 4200.0)


def s_parry(r):
    d = 0.53
    n = secs(d)
    ring = modal(n, [1187, 1874, 2633, 3310, 4172, 5296, 6471, 7810, 9320], [1, .9, .85, .7, .6, .5, .35, .25, .15],
                 [.75, .68, .6, .5, .4, .32, .25, .2, .15], r, detune=6, beat=7)
    x = mix(d, (nburst(0.003, r, 3000, 12000, 0.0001, 0.002), 0, 1.0), (nburst(0.09, r, 3000, 12000, 0.0002, 0.07), 0, 0.8),
            (ring, 0, 0.3), (modal(n, [412, 655], [.5, .35], [.15, .12]), 0, 0.5), (thump(0.08, 240, 130, 0.01, 0.07), 0, 0.3))
    return room(sat(nrm(x) * 1.2, 1.5), 0.35, 0.12, tail=False)


def s_block(r):
    d = 0.19
    x = mix(d,
            (modal(secs(d), [212, 398, 655, 1010, 1480], [1, .8, .5, .3, .15], [.2, .16, .12, .08, .05], r, detune=8), 0, 0.6),
            (nburst(0.16, r, 70, 600, 0.0005, 0.11), 0, 1.0),
            (nburst(0.004, r, 1500, 6000, 0.0002, 0.003), 0, 0.5),
            (thump(d, 120, 62, 0.015, 0.17), 0, 0.45))
    return sat(nrm(x) * 1.2, 1.5)


def s_shield_up(r):
    d = 0.13
    return mix(d,
               (whoosh(0.09, r, [(0, 500), (0.04, 1100), (0.09, 700)], [(0, 0.6), (0.012, 1), (0.09, 0)], q=1.0, color="pink"), 0, 1.0),
               (creak(0.06, r, [(0, 180), (0.06, 260)], [700, 1400], q=8) * decay(secs(0.06), 0.06), 0.005, 0.12),
               (ping(0.09, r, 2480, t60=0.09), 0.02, 0.05), (ping(0.08, r, 3120, t60=0.09), 0.05, 0.04),
               (thump(0.09, 170, 90, 0.01, 0.09), 0.035, 0.22), (nburst(0.004, r, 1200, 5000, 0.0002, 0.003), 0.035, 0.25))


def s_bow(r):
    d = 0.21
    n = secs(0.2)
    tw = lp(saw(env(n, [(0, 196), (0.2, 150)], log=True), n), 2500.0) * perc(n, 0.0005, 0.18)
    return mix(d,
               (tw, 0, 0.3), (pluck(182.0, 0.2, r, t60=0.3, t60_hf=0.06, pick=0.3), 0, 0.3),
               (thump(0.14, 260, 140, 0.03, 0.12), 0, 0.3),
               (nburst(0.006, r, 1500, 8000, 0.0002, 0.004), 0, 0.5),
               (whoosh(0.19, r, [(0, 1800), (0.06, 5500), (0.19, 7500)], [(0, 0.25), (0.03, 1), (0.19, 0)], q=1.3), 0.004, 0.75))


def s_arrow_wall(r):
    d = 0.11
    n = secs(d)
    t = np.arange(n) / SR
    buzz = np.sin(TAU * 780 * t) * (0.5 + 0.5 * np.sin(TAU * 85 * t)) * perc(n, 0.002, 0.13)
    x = mix(d,
            (modal(n, [330, 540, 910, 1450], [1, .8, .5, .3], [.11, .095, .07, .05], r, detune=10), 0, 0.7),
            (nburst(0.005, r, 2000, 9000, 0.0002, 0.003), 0, 0.6),
            (nburst(0.1, r, 100, 800, 0.0004, 0.07), 0, 0.9), (thump(0.09, 190, 110, 0.01, 0.08), 0, 0.3), (buzz, 0.002, 0.12))
    return sat(nrm(x) * 1.4, 1.8)


def s_throw(r):
    d = 0.13
    n = secs(d)
    x = whoosh(d, r, [(0, 1400), (0.05, 5200), (d, 3500)], [(0, 0.45), (0.025, 1), (0.07, 0.4), (d, 0)], q=2.0)
    x += 0.35 * whoosh(d, r, [(0, 3000), (d, 8000)], [(0, 0.3), (0.03, 0.8), (d, 0)], q=1.0)
    return x * (1 + 0.3 * np.sin(TAU * 45 * np.arange(n) / SR))


def s_explode(r):
    d = 0.85
    n = secs(d)
    roar = svf(noise(n, r, "pink"), env(n, [(0, 5000), (0.08, 2500), (0.5, 500), (d, 180)], log=True), 0.8, "lp")
    roar = nrm(roar) * env(n, [(0, 1), (0.05, 0.9), (0.3, 0.45), (d, 0)]) * (1 + 0.5 * nrm(lp(r.standard_normal(n), 40.0)))
    x = mix(d, (nburst(0.02, r, 600, 11000, 0.0002, 0.012), 0, 1.0), (roar, 0, 1.5),
            (thump(d, 110, 44, 0.06, 0.45, harm=0.35), 0, 0.6), (nburst(0.15, r, 150, 1400, 0.0005, 0.08), 0, 1.0))
    x = sat(nrm(x) * 1.5, 2.0) + 0.16 * grains(d, r, 26, g_spark, 0.05, 0.7, 1.3)
    return room(x, 0.5, 0.15, tail=False)


def s_frost(r):
    d = 0.62
    n = secs(d)
    sh = modal(n, [2210, 3127, 4418, 5893, 7310, 8840], [1, .8, .7, .5, .35, .2], [.5, .45, .38, .3, .22, .16], r, detune=8, beat=11)
    return mix(d,
               (nburst(0.012, r, 1800, 12000, 0.0002, 0.008), 0, 1.0),
               (grains(d, r, 42, g_shard(2500, 9000, (0.02, 0.07)), 0.0, 0.45, 2.0), 0, 0.3),
               (sh * perc(n, 0.004, 1e9), 0, 0.075),
               (whoosh(0.4, r, [(0, 6000), (0.4, 3000)], [(0, 0.6), (0.03, 1), (0.4, 0)], q=0.8), 0, 0.5),
               (nburst(0.08, r, 400, 2500, 0.0004, 0.04), 0, 0.5),
               (thump(0.15, 220, 90, 0.02, 0.08), 0, 0.3))


def s_blink(r):
    d = 0.31
    ts = 0.19
    n = secs(ts)
    t = np.arange(n) / SR
    sw = np.exp((t - ts) / 0.075)
    tone = shimmer(ts, r, [880, 1320, 1778, 2640], glide=1.25, t60=1e9, a=0.001, trem=0.3, rate=(18, 30)) * sw
    nzs = whoosh(ts, r, [(0, 800), (ts, 4200)], [(0, 1), (ts, 1)], q=1.4) * sw
    k = secs(0.06)
    zf = env(k, [(0, 500), (0.045, 7000), (0.06, 7500)], log=True)
    zipp = sine(zf, k) * perc(k, 0.001, 0.05) + 2.0 * svf(r.standard_normal(k) * 0.33, zf, 3.0, "bp") * perc(k, 0.001, 0.05)
    return mix(d, (tone, 0, 0.25), (nzs, 0, 1.6), (zipp, ts, 0.4), (nburst(0.003, r, 3000, 11000, 0.0001, 0.002), ts, 0.8),
               (thump(0.05, 300, 120, 0.01, 0.03), ts, 0.35),
               (shimmer(0.11, r, [3520, 5280, 7040], t60=0.09, a=0.002), ts + 0.01, 0.1))


def s_thorns(r):
    d = 0.42
    n = secs(d)
    rustle = nz(n, r, 2500, 9000) * (0.2 + 0.8 * gran_am(n, r, 60.0, 1.5)) * env(n, [(0, 0.3), (0.1, 1), (d, 0)])
    cr = creak(0.32, r, [(0, 45), (0.15, 120), (0.32, 260)], [380, 760, 1350, 2400], q=10) * env(secs(0.32), [(0, 0.7), (0.2, 1), (0.32, 0)])
    return mix(d, (cr, 0, 0.8), (rustle, 0, 0.5), (grains(d, r, 6, g_wood(900, 2200), 0.03, 0.32, 1.0, 0.3), 0, 0.5),
               (thump(0.1, 110, 70, 0.02, 0.06), 0, 0.25))


def s_pound(r):
    d = 0.52
    n = secs(d)
    core = mix(d, (thump(d, 98, 44, 0.05, 0.5, harm=0.4), 0, 0.7), (nburst(0.16, r, 150, 3500, 0.0003, 0.11), 0, 1.8),
               (nburst(0.3, r, 180, 900, 0.0005, 0.22), 0, 1.0),
               (nburst(0.004, r, 2000, 9000, 0.0001, 0.003), 0, 0.8), (nz(n, r, 45.0, 110.0) * decay(n, 0.4), 0, 0.3))
    x = sat(nrm(core) * 1.6, 2.2) + 0.6 * grains(d, r, 26, g_rock(250, 1800), 0.04, 0.4, 1.3)
    return room(x, 0.35, 0.12, tail=False)


def s_drink(r):
    d = 0.42

    def gulp(f):
        n = secs(0.11)
        fr = env(n, [(0, f * 0.72), (0.03, f * 0.62), (0.09, f * 1.3), (0.11, f * 1.35)], log=True)
        e = env(n, [(0, 0.15), (0.008, 1.0), (0.06, 0.7), (0.11, 0.0)])
        return (sine(fr, n, 0.2) + 0.3 * sine(fr * 2, n) + 0.12 * sine(fr * 3.1, n)) * e
    slosh = nrm(bp(r.standard_normal(secs(0.3)), 1300.0, 2.0)) * gran_am(secs(0.3), r, 30.0, 1.5) * 0.5
    return mix(d, (gulp(330.0), 0, 1.0), (gulp(295.0), 0.15, 0.9), (slosh, 0, 0.1),
               (modal(secs(0.12), [2840, 4630, 6920, 9100], [1, .7, .4, .2], [.17, .13, .09, .06], r, beat=5), 0.3, 0.16),
               (nburst(0.002, r, 3000, 10000, 0.0001, 0.0015), 0.3, 0.15))


def s_heal(r):
    d = 0.72
    n = secs(d)
    x = np.zeros(n)
    for i, f in enumerate((523.25, 659.25, 783.99, 1046.5)):
        place(x, fm_bell(f, 0.55, ratio=3.0, index=1.1, t60=0.5, idx_t60=0.2, detune=6.0), secs(0.07 * i), 0.5 + 0.12 * i)
    pad = sum(supersaw(f, n, r, 3, 8.0) for f in (261.63, 392.0, 659.25))
    pad = lp(pad, 1900.0, 4) * env(n, [(0, 0.15), (0.3, 1.0), (d, 0.0)])
    sp = shimmer(d, r, [2093, 3136, 4186, 5274], t60=1e9, a=0.02, trem=0.5, rate=(9, 17)) * env(n, [(0, 0.1), (0.35, 1.0), (d, 0)])
    return room(x + 0.1 * pad + 0.05 * sp, 0.6, 0.2, tail=False)


def s_empty(r):
    d = 0.125

    def knock(f):
        k = secs(0.07)
        return 0.7 * thump(0.07, f * 1.3, f * 0.85, 0.01, 0.07) + 0.6 * lp(square(f, k), 1100.0) * perc(k, 0.0005, 0.07)
    return lp(mix(d, (knock(140.0), 0, 1.0), (knock(105.0), 0.055, 0.8), (nburst(0.003, r, 800, 4000, 0.0002, 0.002), 0, 0.5)), 3000.0)


# --------------------------------------------------------------------------- enemies
def s_telegraph(r):
    d = 0.16
    n = secs(d)
    gl = env(n, [(0, 1.0), (0.05, 1.32), (d, 1.38)], 0.6)
    x = np.zeros(n)
    for cents, g in ((0.0, 1.0), (9.0, 0.5)):
        f = 1870.0 * 2 ** (cents / 1200.0) * gl
        x += g * (sine(f, n, 0.25) + 0.5 * sine(f * 2.41, n) + 0.22 * sine(f * 3.87, n))
    return mix(d, (x * perc(n, 0.0008, 0.24), 0, 1.0), (nburst(0.003, r, 3000, 10000, 0.0001, 0.002), 0, 0.8))


def s_mob_swing(r):
    d = 0.23
    n = secs(d)
    a = whoosh(d, r, [(0, 220), (0.08, 1450), (0.16, 800), (d, 400)], [(0, 0.4), (0.06, 1), (0.13, 0.6), (d, 0)], q=1.0, color="pink")
    a *= 1 + 0.6 * nrm(lp(r.standard_normal(n), 110.0))
    low = nz(n, r, None, 160.0) * env(n, [(0, 0.4), (0.07, 1), (d, 0)])
    return mix(d, (a, 0, 1.0), (whoosh(d, r, [(0, 700), (0.08, 3200), (d, 1200)], [(0, 0.3), (0.06, 1), (d, 0)], q=0.9), 0, 0.35), (low, 0, 0.7))


def s_mob_shoot(r):
    d = 0.16
    n = secs(0.15)
    tw = lp(saw(env(n, [(0, 150), (0.15, 110)], log=True), n), 1800.0) * perc(n, 0.0005, 0.14)
    return mix(d,
               (modal(secs(0.1), [620, 1090, 1880, 2750], [1, .8, .6, .3], [.075, .055, .04, .03], r, detune=10), 0, 0.8),
               (nburst(0.004, r, 2000, 10000, 0.0001, 0.003), 0, 0.9), (tw, 0, 0.35),
               (thump(0.12, 160, 80, 0.012, 0.1), 0, 0.5),
               (whoosh(0.12, r, [(0, 2500), (0.12, 6000)], [(0, 0.3), (0.02, 0.8), (0.12, 0)], q=1.2), 0.004, 0.5))


def s_rush(r):
    d = 0.52
    n = secs(d)
    f = env(n, [(0, 52), (0.35, 78), (d, 70)], log=True)
    src = (saw(f, n) + saw(f * 1.012, n, 0.3) + 0.6 * saw(f * 0.5, n, 0.6)) * (1 + 0.55 * sine(env(n, [(0, 26), (d, 38)]), n))
    growl = sat_os(nrm(resonate(src, [310, 640, 1150], [3, 4, 5], [1, .7, .3])) * 3.0, 1.0)
    e = env(n, [(0, 0.25), (0.33, 1.0), (0.42, 0.7), (d, 0)], 1.3)
    wh = whoosh(d, r, [(0, 200), (0.36, 1500), (d, 700)], [(0, 0.15), (0.36, 1.0), (d, 0)], q=1.1, color="pink")
    return growl * e * 0.3 + wh * 1.2


def s_leap(r):
    d = 0.31
    return mix(d,
               (thump(0.1, 120, 55, 0.02, 0.07), 0, 0.35), (nburst(0.05, r, 100, 900, 0.0005, 0.03), 0, 0.6),
               (whoosh(d, r, [(0, 160), (0.13, 950), (0.22, 500), (d, 260)], [(0, 0.3), (0.1, 1), (0.2, .55), (d, 0)], q=1.1, color="pink"), 0, 1.0),
               (whoosh(d, r, [(0, 500), (0.12, 2400), (d, 800)], [(0, 0.2), (0.1, 1), (0.2, .4), (d, 0)], q=0.9), 0, 0.35))


def s_dive(r):
    d = 0.36
    n = secs(d)
    f = env(n, [(0, 3800), (0.3, 900), (d, 650)], log=True) * (1 + 0.02 * nrm(lp(r.standard_normal(n), 60.0)))
    e = env(n, [(0, 0.35), (0.22, 1.0), (0.31, 0.8), (d, 0)])
    wh = (sine(f, n) + 0.4 * sine(f * 1.5, n)) * e
    return mix(d,
               (whoosh(d, r, [(0, 6500), (0.3, 1100), (d, 700)], [(0, 0.35), (0.22, 1.0), (0.31, 0.8), (d, 0)], q=5.0), 0, 1.0),
               (wh, 0, 0.03),
               (whoosh(d, r, [(0, 1500), (0.3, 350), (d, 250)], [(0, 0.2), (0.25, 1), (d, 0)], q=1.0, color="pink"), 0, 0.8))


def s_thud(r):
    d = 0.26
    x = mix(d, (thump(d, 110, 50, 0.025, 0.32, harm=0.35), 0, 0.6), (nburst(0.22, r, 70, 500, 0.0005, 0.17), 0, 1.0),
            (nburst(0.16, r, 250, 1500, 0.0005, 0.1), 0, 1.2), (modal(secs(0.2), [180, 290], [.6, .4], [.2, .15]), 0, 0.5),
            (nburst(0.03, r, 1200, 5000, 0.001, 0.02), 0, 0.35), (nburst(0.02, r, 1200, 5000, 0.001, 0.012), 0.06, 0.12))
    return sat(nrm(x) * 1.3, 1.8)


def s_clang(r):
    d = 0.31
    n = secs(d)
    ring = modal(n, [487, 792, 1313, 1735, 2540, 3352, 4410], [1, .9, .8, .6, .45, .3, .18], [.42, .38, .32, .26, .21, .17, .13], r, detune=8, beat=9)
    x = mix(d, (ring, 0, 0.35), (nburst(0.05, r, 1200, 8000, 0.0002, 0.04), 0, 0.9), (thump(0.1, 200, 110, 0.01, 0.09), 0, 0.5))
    return room(lp(sat(nrm(x) * 1.2, 1.6), 7000.0), 0.25, 0.1, tail=False)


def s_breach(r):
    d = 0.42
    n = secs(0.4)
    drop = (sine(env(n, [(0, 210), (0.3, 42), (0.4, 40)], log=True), n)) * perc(n, 0.002, 0.3)
    core = mix(d, (nburst(0.03, r, 500, 11000, 0.0002, 0.02), 0, 1.2), (nburst(0.2, r, 250, 3000, 0.0004, 0.14), 0, 1.5),
               (drop, 0, 0.4), (modal(secs(0.3), [640, 1030, 1690], [1, .7, .5], [.25, .2, .16], r, detune=10, beat=12), 0, 0.45))
    return sat(nrm(core) * 1.4, 2.0) + 0.5 * grains(d, r, 22, g_shard(1800, 8500), 0.0, 0.26, 1.6)


def s_enrage(r):
    d = 1.03
    n = secs(d)
    f = env(n, [(0, 52), (0.7, 80), (0.85, 87), (d, 72)], log=True) * (1 + 0.015 * nrm(lp(r.standard_normal(n), 30.0)))
    src = saw(f, n) + saw(f * 1.009, n, 0.3) + saw(f * 0.994, n, 0.7) + 0.8 * saw(f * 2.003, n, 0.2) + 0.3 * square(f * 0.5, n)
    src *= 1 + 0.5 * sine(env(n, [(0, 22), (d, 34)]), n)
    formed = (svf(src, env(n, [(0, 380), (0.75, 820), (d, 600)], log=True), 3.5, "bp")
              + 0.6 * svf(src, env(n, [(0, 900), (0.75, 1700), (d, 1200)], log=True), 4.0, "bp") + 0.5 * lp(src, 220.0))
    roar = sat_os(nrm(formed) * 4.0, 1.0)
    nzr = svf(noise(n, r, "pink"), env(n, [(0, 400), (0.75, 2600), (d, 1200)], log=True), 0.8, "lp") * (1 + 0.6 * nrm(lp(r.standard_normal(n), 45.0)))
    e = env(n, [(0, 0.12), (0.2, 0.3), (0.72, 1.0), (0.88, 0.75), (d, 0.0)], 1.3)
    x = (roar * 0.9 + nrm(nzr) * 0.55 + 0.25 * sine(f, n)) * e
    return room(sat(x, 1.3), 0.5, 0.12, tail=False)


def s_bell(r):
    d = 2.56
    n = secs(d)
    b = bronze_bell(146.83, d, r, t60=7.0, bright=2.6, strike=0.7, beat=0.8)
    b = sat(nrm(b) * 0.9, 1.2) * env(n, [(0, 1), (1.6, 1), (d, 0)], 1.0) ** 2
    return room(b, 1.2, 0.1, tail=False)


def s_quake(r):
    d = 0.62
    n = secs(d)
    rum = svf(noise(n, r, "brown"), env(n, [(0, 70), (0.25, 190), (d, 60)], log=True), 1.2, "bp")
    e = env(n, [(0, 0.5), (0.06, 1.0), (0.3, 0.7), (d, 0)], 1.2)
    am = 1 + 0.6 * sine(env(n, [(0, 24), (d, 15)]), n)
    x = (nrm(rum) + 0.6 * nz(n, r, 45.0, 130.0)) * am * e + 0.25 * sine(env(n, [(0, 66), (d, 44)], log=True), n) * e
    x += whoosh(d, r, [(0, 300), (0.2, 900), (d, 250)], [(0, 0.4), (0.1, 1), (d, 0)], q=0.9, color="pink") * 2.0
    return sat(nrm(x) * 1.4, 1.8) + 0.4 * grains(d, r, 18, g_rock(250, 1500), 0.03, 0.5, 1.2)


def s_boss_die(r):
    d = 2.56
    n = secs(d)
    burst = mix(1.3, (nburst(0.04, r, 300, 10000, 0.0002, 0.025), 0, 1.0), (thump(1.2, 100, 42, 0.08, 0.8, harm=0.35), 0, 0.6),
                (nburst(0.3, r, 120, 2500, 0.0005, 0.15), 0, 1.3))
    bells = np.zeros(n)
    for i, (t0, f0) in enumerate(((0.0, 392.0), (0.18, 311.1), (0.42, 261.6), (0.75, 196.0), (1.1, 146.8))):
        k = n - secs(t0)
        tt = np.arange(k) / SR
        gl = env(k, [(0, 1.0), (1.4, 0.72)], 1.5) * (1 + 0.012 * (i + 1) * np.sin(TAU * (5 + 1.3 * i) * tt) * np.minimum(1.0, tt / 0.6))
        v = np.zeros(k)
        for ratio, am, dd in ((1.0, 1.0, 1.3), (1.183, 0.7, 1.0), (1.506, 0.45, 0.8), (2.0, 0.6, 0.7), (2.514, 0.3, 0.5), (3.011, 0.25, 0.4), (4.166, 0.15, 0.25)):
            v += am * sine(f0 * ratio * gl * 2 ** (r.normal(0, 6) / 1200), k, r.random()) * decay(k, dd)
        kb = secs(0.03)
        v[:kb] += 0.8 * nz(kb, r, f0 * 3, 9000.0) * decay(kb, 0.02)
        place(bells, v * perc(k, 0.001, 1e9), secs(t0), 0.9 - 0.08 * i)
    rumble = nz(n, r, 45.0, 180.0) * env(n, [(0, .6), (.3, 1), (1.5, .6), (d, 0)]) * (1 + 0.5 * sine(17.0, n))
    deb = grains(d, r, 40, g_rock(200, 1600), 0.1, 2.0, 1.2) + 0.5 * grains(d, r, 20, g_shard(1500, 6000), 0.05, 1.6, 1.3)
    x = mix(d, (sat(nrm(burst) * 1.5, 2.0), 0, 1.0), (bells, 0, 0.3), (rumble, 0, 0.5), (deb, 0, 0.35))
    return room(x * env(n, [(0, 1), (1.8, 1), (d, 0)]), 0.9, 0.18, tail=False)


# --------------------------------------------------------------------------- world
def s_coin(r):
    d = 0.125
    return mix(d,
               (modal(secs(d), [2349, 3832, 5604, 7716], [1, .55, .3, .12], [.2, .16, .12, .08], r, detune=3, beat=6), 0, 0.8),
               (modal(secs(0.095), [3136, 5117, 7480, 9600], [1, .5, .25, .1], [.22, .17, .12, .08], r, detune=3, beat=7), 0.03, 1.0),
               (nburst(0.002, r, 4000, 11000, 0.0001, 0.0015), 0, 0.7))


def s_mote(r):
    d = 0.21
    n = secs(d)
    t = np.arange(n) / SR
    gl = env(n, [(0, 1.0), (0.12, 1.5), (d, 1.6)], 0.8)
    f0 = 740.0
    x = sine(f0 * gl, n, 0.25) + 0.35 * sine(f0 * 2.006 * gl, n) + 0.18 * sine(f0 * 2.76 * gl, n) + 0.08 * sine(f0 * 5.4 * gl, n)
    x *= perc(n, 0.006, 0.34) * (1 + 0.15 * np.sin(TAU * 28 * t))
    return x + 0.25 * nburst(d, r, 3000, 8000, 0.004, 0.12)


def s_key(r):
    d = 0.31
    lay = [(modal(secs(0.05), [900, 1500], [1, .6], [.05, .04]), 0, 0.3)]
    for t0, g in ((0, 1), (.045, .8), (.08, .9), (.14, .6), (.19, .5)):
        lay.append((ping(0.2, r, r.uniform(2600, 5200), (1.0, 1.47, 2.09, 2.83), t60=r.uniform(0.12, 0.2)), t0, g))
        lay.append((nburst(0.002, r, 4000, 11000, 0.0001, 0.0015), t0, 0.5 * g))
    return mix(d, *lay)


def s_scroll(r):
    d = 1.05
    n = secs(d)
    k = secs(0.32)
    rustle = nz(k, r, 1500, 9000) * (0.15 + 0.85 * gran_am(k, r, 70.0, 2.0)) * env(k, [(0, 0.5), (0.05, 1), (0.22, 0.6), (0.32, 0)])
    x = np.zeros(n)
    for i, f in enumerate((293.66, 440.0, 587.33, 739.99, 880.0, 1318.5)):
        t0 = 0.22 + 0.06 * i
        place(x, fm_bell(f, d - t0, ratio=2.0, index=0.8, t60=0.75, idx_t60=0.25, detune=7.0), secs(t0), 0.55)
    pad = lp(sum(supersaw(f, n, r, 3, 9.0) for f in (293.66, 440.0, 739.99)), 1800.0, 4) * env(n, [(0, 0.0), (0.22, 0.05), (0.6, 1.0), (d, 0.0)])
    sp = shimmer(d, r, [2349, 2960, 3520, 4699], t60=1e9, a=0.02, trem=0.5, rate=(8, 16)) * env(n, [(0, 0), (0.25, 0), (0.62, 1), (d, 0)])
    return room(mix(d, (rustle, 0, 0.9), (x, 0, 1.0), (pad, 0, 0.12), (sp, 0, 0.05)), 0.8, 0.22, tail=False)


def s_equip(r):
    d = 0.26
    k = secs(0.17)
    e = env(k, [(0, 0.4), (0.04, 0.9), (0.14, 1.0), (0.17, 0)])
    comb = resonate(r.standard_normal(k), [2300, 3650, 5200, 6900], [25] * 4, [1, .9, .7, .5])
    slide = whoosh(0.17, r, [(0, 1600), (0.15, 4800), (0.17, 5000)], [(0, 1), (0.17, 1)], q=4.0) * e + 0.3 * nrm(comb) * e
    return mix(d, (slide, 0, 1.0), (modal(secs(0.13), [3120, 4480, 6050], [1, .7, .4], [.16, .13, .1], r, beat=8), 0.12, 0.06),
               (modal(secs(0.09), [780, 1420, 2260], [1, .7, .4], [.075, .06, .05], r, detune=8), 0.17, 0.7),
               (nburst(0.004, r, 2000, 9000, 0.0001, 0.003), 0.17, 0.8), (thump(0.09, 180, 90, 0.01, 0.09), 0.17, 0.5))


def s_buy(r):
    d = 0.42
    lay = [(nburst(0.08, r, 150, 900, 0.0005, 0.07), 0, 0.5)]
    for i, t0 in enumerate(np.sort(r.uniform(0.0, 0.24, 8))):
        lay.append((ping(0.16, r, r.uniform(2200, 4200), t60=0.13), float(t0) if i else 0.0, 1.0 - 0.07 * i))
        lay.append((nburst(0.002, r, 4000, 11000, 0.0001, 0.0015), float(t0) if i else 0.0, 0.4))
    lay.append((fm_bell(1568.0, 0.22, ratio=3.5, index=1.4, t60=0.4, idx_t60=0.15, detune=5.0), 0.2, 1.1))
    return mix(d, *lay)


def s_chest(r):
    d = 0.62
    lay = [(modal(secs(0.1), [520, 880, 1460, 2300], [1, .8, .5, .3], [.075, .065, .05, .04], r, detune=8), 0, 0.8),
           (nburst(0.004, r, 2000, 9000, 0.0001, 0.003), 0, 0.7), (thump(0.1, 150, 80, 0.012, 0.1), 0, 0.5),
           (creak(0.3, r, [(0, 55), (0.2, 110), (0.3, 170)], [430, 870, 1500, 2650], q=10) * env(secs(0.3), [(0, 0.5), (0.18, 1), (0.3, 0)]), 0.04, 0.5),
           (thump(0.12, 130, 70, 0.015, 0.12), 0.33, 0.4), (modal(secs(0.12), [240, 410], [1, .6], [.12, .1]), 0.33, 0.4),
           (nburst(0.3, r, 6000, 11000, 0.08, 0.2), 0.3, 0.05)]
    for i, f in enumerate((1568, 1976, 2349, 2794, 3136, 3951)):
        lay.append((ping(0.3, r, f, (1.0, 2.0, 3.01, 4.2), t60=0.3, beat=4.0), 0.30 + 0.04 * i, 0.16))
    return room(sat(nrm(mix(d, *lay)) * 1.5, 1.6), 0.4, 0.12, tail=False)


def s_smash(r):
    d = 0.31

    def deb(rr):
        return g_wood(300, 1400)(rr) if rr.random() < 0.5 else g_shard(1500, 4500, (0.04, 0.1))(rr)
    core = mix(d,
               (nburst(0.015, r, 400, 10000, 0.0002, 0.01), 0, 0.8),
               (modal(secs(0.2), [290, 470, 810, 1240], [1, .8, .6, .4], [.14, .12, .09, .07], r, detune=15), 0, 0.5),
               (nburst(0.16, r, 200, 3000, 0.0004, 0.11), 0, 1.2),
               (thump(0.16, 140, 60, 0.015, 0.14), 0, 0.45))
    return sat(nrm(core) * 1.5, 2.0) + 0.5 * nrm(grains(d, r, 20, deb, 0.02, 0.22, 1.4))


def s_break(r):
    d = 0.72
    n = secs(d)
    rumble = nz(n, r, 45.0, 260.0, "pink") * env(n, [(0, .8), (.05, 1), (.4, .5), (d, 0)]) * (1 + 0.5 * sine(20.0, n))
    grit = nz(n, r, 1500, 6000) * decay(n, 0.5) * (0.2 + 0.8 * gran_am(n, r, 45.0, 1.5))
    x = mix(d, (nburst(0.03, r, 200, 8000, 0.0003, 0.02), 0, 1.0), (nburst(0.12, r, 200, 1500, 0.0005, 0.07), 0, 1.0), (rumble, 0, 0.9),
            (thump(0.5, 95, 46, 0.05, 0.3, harm=0.35), 0, 0.45))
    return sat(nrm(x) * 1.3, 1.8) + 0.7 * nrm(grains(d, r, 36, g_rock(200, 1500), 0.02, 0.62, 1.4)) + 0.15 * grit


def s_unlock(r):
    d = 0.62
    rel = shimmer(0.42, r, [660, 990, 1324, 1980, 2640], glide=1.25, t60=0.3, a=0.08, trem=0.35, rate=(9, 18))
    return room(mix(d,
                    (modal(secs(0.2), [176, 318, 545, 1210, 1890, 2740], [1, .8, .6, .4, .25, .15], [.2, .16, .12, .09, .07, .05], r, detune=8), 0, 1.0),
                    (nburst(0.004, r, 1500, 9000, 0.0001, 0.003), 0, 1.0), (thump(0.15, 130, 60, 0.015, 0.14), 0, 0.8),
                    (nburst(0.1, r, 100, 900, 0.0004, 0.08), 0, 0.8),
                    (modal(secs(0.12), [240, 460, 980, 1650], [1, .8, .5, .3], [.11, .09, .07, .05], r, detune=8), 0.085, 0.6),
                    (nburst(0.003, r, 2000, 9000, 0.0001, 0.002), 0.085, 0.7),
                    (rel, 0.2, 0.2),
                    (whoosh(0.4, r, [(0, 2000), (0.4, 7000)], [(0, 0.2), (0.12, 1), (0.4, 0)], q=1.0), 0.2, 0.25)), 0.5, 0.15, tail=False)


def s_attune(r):
    d = 0.93
    n = secs(d)
    f = env(n, [(0, 110), (0.5, 220), (d, 220)], 1.6, log=True)
    hum = svf(0.6 * saw(f, n) + 0.6 * saw(f * 1.007, n, 0.4) + sine(f * 0.5, n), env(n, [(0, 300), (0.5, 1800), (d, 900)], log=True), 1.5, "lp")
    hum *= env(n, [(0, 0.15), (0.45, 1.0), (0.56, 0.35), (d, 0)], 1.5)
    tone = fm_bell(440.0, 0.43, ratio=2.0, index=0.6, t60=0.6, idx_t60=0.2, detune=5.0) + 0.6 * fm_bell(660.0, 0.43, ratio=2.0, index=0.5, t60=0.55, idx_t60=0.2, detune=5.0)
    tone += 0.3 * sine(880.0, secs(0.43)) * perc(secs(0.43), 0.003, 0.5)
    return room(mix(d, (hum, 0, 0.35), (tone, 0.5, 0.5),
                    (whoosh(0.5, r, [(0, 500), (0.5, 5000)], [(0, 0.1), (0.48, 1), (0.5, 0)], q=1.5, curve=1.5), 0, 0.5)), 0.7, 0.18, tail=False)


def s_travel(r):
    d = 0.72
    k = secs(0.47)
    t = np.arange(k) / SR
    f = env(k, [(0, 220), (0.46, 1320), (0.47, 1320)], 1.8, log=True)
    tone = (sine(f, k) + 0.5 * sine(f * 1.5, k)) * env(k, [(0, 0.15), (0.44, 1.0), (0.47, 0)], 1.6) * (1 + 0.4 * np.sin(TAU * 18 * t))
    tail = nz(secs(0.26), r, 3000, 9000) * decay(secs(0.26), 0.2)
    return room(mix(d,
                    (whoosh(0.47, r, [(0, 300), (0.45, 6500), (0.47, 6500)], [(0, 0.2), (0.44, 1.0, 1.5), (0.47, 0)], q=1.6), 0, 1.6),
                    (tone, 0, 0.1),
                    (thump(0.12, 210, 60, 0.015, 0.07), 0.46, 0.7), (nburst(0.06, r, 2500, 11000, 0.0003, 0.035), 0.46, 1.0),
                    (tail, 0.46, 0.3), (ping(0.25, r, 2640, (1.0, 1.5), t60=0.2), 0.46, 0.05)), 0.5, 0.15, tail=False)


def s_door(r):
    d = 1.05
    n = secs(d)
    k = secs(1.0)
    groan = creak(1.0, r, [(0, 22), (0.3, 34), (0.7, 28), (1.0, 19)], [95, 180, 310, 520, 880], q=7, jitter=0.2) * env(k, [(0, .5), (.1, 1), (.7, .8), (1.0, 0)])
    rumble = nz(n, r, None, 130.0, "brown") * env(n, [(0, .5), (.1, 1), (.7, .8), (d, 0)]) * (1 + 0.4 * sine(11.0, n))
    scrape = nz(n, r, 300, 1800) * (0.2 + 0.8 * gran_am(n, r, 35.0, 1.5)) * env(n, [(0, .4), (.15, 1), (.7, .7), (d, 0)])
    return room(mix(d, (groan, 0, 0.8), (rumble, 0, 0.8), (scrape, 0, 0.3),
                    (whoosh(1.0, r, [(0, 600), (0.5, 1800), (1.0, 900)], [(0, 0.2), (0.5, 1), (1.0, 0)], q=0.7), 0, 0.3),
                    (thump(0.2, 70, 40, 0.03, 0.12), 0, 0.6), (nburst(0.05, r, 100, 1200, 0.0005, 0.03), 0, 0.5)), 0.9, 0.2, tail=False)


# --------------------------------------------------------------------------- UI and stingers
def s_ui_move(r):
    d = 0.042
    n = secs(d)
    x = sine(1250.0, n, 0.25) * perc(n, 0.0006, 0.06) + 0.3 * sine(2500.0, n) * perc(n, 0.0005, 0.03)
    return x + mix(d, (lp(nburst(0.003, r, 800, None, 0.0002, 0.002), 5000.0), 0, 0.3))


def _blip(f, dur):
    n = secs(dur)
    return (sine(f, n, 0.25) + 0.22 * sine(2 * f, n) + 0.06 * sine(3 * f, n)) * perc(n, 0.002, dur * 2.2)


def s_ui_ok(r):
    return mix(0.125, (fade(_blip(783.99, 0.06), 0, 0.01), 0, 0.9), (_blip(1174.66, 0.075), 0.05, 1.0))


def s_ui_back(r):
    d = 0.105
    n = secs(d)
    f = env(n, [(0, 587.33), (0.1, 440.0)], log=True)
    return (sine(f, n, 0.25) + 0.2 * sine(2 * f, n)) * perc(n, 0.002, 0.16)


def s_ui_open(r):
    d = 0.16
    return mix(d,
               (whoosh(d, r, [(0, 180), (0.08, 520), (d, 300)], [(0, 0.4), (0.05, 1), (d, 0)], q=0.9, color="pink"), 0, 1.0),
               (thump(0.12, 110, 62, 0.02, 0.08), 0.03, 0.3),
               (nburst(0.12, r, 1500, 5000, 0.02, 0.08), 0, 0.2))


def _string(f, dur, r, cut=1300.0, a=0.06, rel=0.25):
    n = secs(dur + rel)
    x = lp(supersaw(f, n, r, 3, 7.0) + 0.5 * sine(f * 0.5, n), cut, 4)
    return x * env(n, [(0, 0), (a, 1.0), (dur, 0.85), (dur + rel, 0.0)])


def s_death(r):
    d = 3.56
    n = secs(d)
    lay = [(thump(0.6, 70, 36, 0.06, 0.4), 0, 0.6), (nburst(0.2, r, 60, 500, 0.001, 0.12), 0, 0.4)]
    for name, t0, dur in (("A3", 0.0, 0.5), ("F3", 0.5, 0.5), ("E3", 1.0, 0.5), ("D3", 1.5, 1.5)):
        lay.append((_string(hz(name), dur, r), t0, 0.25))
        lay.append((pluck(hz(name), 1.2, r, t60=1.5, t60_hf=0.3, pick=0.3), t0, 0.35))
    lay.append((bronze_bell(146.83, 2.0, r, t60=3.2, strike=0.4), 1.5, 0.1))
    drone = lp(supersaw(73.42, n, r, 3, 6.0) + 0.6 * supersaw(110.0, n, r, 2, 5.0) + 0.3 * saw(155.56, n), 320.0, 4)
    lay.append((drone * env(n, [(0, 0), (0.4, 0.7), (1.6, 1.0), (d, 0.0)]), 0, 0.3))
    x = room(mix(d, *lay), 1.8, 0.3, damp=0.7, size=1.2, tail=False)
    return x * env(n, [(0, 1), (2.5, 1), (d, 0)]) ** 2


def s_victory(r):
    d = 4.56
    n = secs(d)
    lay = []
    for chord, t0, dur in ((("Bb2", "F3", "Bb3", "D4"), 0.0, 0.9), (("C3", "G3", "C4", "E4"), 0.9, 0.9), (("D3", "A3", "D4", "F#4", "A4"), 1.8, 2.3)):
        for nm in chord:
            lay.append((_string(hz(nm), dur, r, cut=1500.0, a=0.12, rel=0.5), t0, 0.1))
    for nm, t0, g in (("D4", 0.0, .8), ("F4", .45, .8), ("A4", .9, .85), ("C5", 1.35, .9), ("D5", 1.8, 1.0), ("F#5", 2.25, .8), ("A5", 2.7, .7)):
        f = hz(nm)
        lay.append((fm_bell(f, 2.2, ratio=3.5, index=1.6, t60=1.8, idx_t60=0.5, detune=6.0), t0, 0.3 * g))
        lay.append((_string(f, 0.4 if t0 < 1.8 else 1.5, r, cut=2200.0, a=0.03, rel=0.3), t0, 0.12 * g))
    big = modal(secs(2.7), [293.66 * x for x in (0.5, 1.0, 1.26, 1.5, 2.0, 2.52, 3.0, 4.0, 5.04)], [.8, 1, .6, .5, .7, .3, .3, .2, .1],
                [3.0, 2.4, 1.8, 1.5, 1.2, .9, .7, .45, .3], r, detune=4, beat=0.8)
    lay += [(big, 1.8, 0.16), (nburst(0.04, r, 800, 7000, 0.0005, 0.03), 1.8, 0.3), (thump(0.6, 95, 73.42, 0.03, 0.5), 1.8, 0.5)]
    x = room(mix(d, *lay), 2.0, 0.3, damp=0.5, size=1.2, tail=False)
    return x * env(n, [(0, 1), (3.5, 1), (d, 0)]) ** 2


def s_title_card(r):
    d = 1.56
    n = secs(d)
    chord = lp(sum(supersaw(hz(nm), n, r, 3, 9.0) for nm in ("D3", "A3", "D4", "E4", "A4")), 1600.0, 4) * env(n, [(0, 0), (0.15, 1.0), (0.6, 0.6), (d, 0.0)])
    air = nz(n, r, 3000, 9000) * env(n, [(0, 0), (0.25, 1.0), (d, 0.0)])
    x = mix(d, (thump(1.2, 92, 49, 0.08, 0.8, harm=0.4), 0, 0.6), (nburst(0.25, r, 70, 700, 0.001, 0.15), 0, 1.0),
            (nburst(0.02, r, 800, 5000, 0.0003, 0.012), 0, 0.3), (chord, 0, 0.2), (air, 0, 0.06),
            (fm_bell(587.33, 1.2, ratio=2.0, index=0.7, t60=1.0, idx_t60=0.3, detune=6.0), 0.02, 0.22))
    return room(x, 1.2, 0.25, size=1.1, tail=False) * env(n, [(0, 1), (1.0, 1), (d, 0)])


def s_curse(r):
    d = 1.03
    n = secs(d)
    bend = env(n, [(0, 1.0), (d, 0.965)])
    cl = sum(g * supersaw(f * bend, n, r, 3, 12.0) for f, g in ((73.42, 1.0), (155.56, 0.8), (220.0, 0.7), (233.08, 0.7), (329.63, 0.5)))
    cl = svf(cl, env(n, [(0, 300), (0.7, 2200), (d, 900)], log=True), 1.2, "lp")
    e = env(n, [(0, 0.1), (0.7, 1.0, 1.6), (0.85, 0.8), (d, 0.0)])
    t = np.arange(n) / SR
    trem = 1 + env(n, [(0, 0.1), (d, 0.45)]) * np.sin(TAU * np.cumsum(env(n, [(0, 7), (d, 13)])) / SR)
    rb = bronze_bell(207.65, 0.75, r, t60=1.5, strike=0.2)[::-1]
    x = mix(d, (nrm(cl) * e * trem, 0, 1.0), (nrm(rb), 0, 0.25), (sine(env(n, [(0, 73.4), (d, 70.0)]), n) * e, 0, 0.15),
            (whoosh(d, r, [(0, 400), (0.75, 3000), (d, 1500)], [(0, 0.1), (0.75, 1, 1.5), (d, 0)], q=1.0, color="pink"), 0, 0.5))
    return room(sat(x, 1.4), 0.6, 0.15, tail=False)


# --------------------------------------------------------------------------- table
# name: (builder, seconds, loudness target (K-weighted loudest 50 ms, dBFS), clip allowance dB)
LOUD, LOUD2, MID2, MID, SMALL, TINY, STEP = -11.0, -12.5, -13.5, -15.5, -19.5, -21.5, -26.0
SFX = {
    "jump": (s_jump, 0.12, SMALL, 2), "jump2": (s_jump2, 0.18, SMALL, 2), "land": (s_land, 0.15, SMALL, 2),
    "roll": (s_roll, 0.30, SMALL, 2), "dodge": (s_dodge, 0.20, SMALL, 2),
    "step1": (s_step1, 0.07, STEP, 2), "step2": (s_step2, 0.07, STEP, 2), "step3": (s_step3, 0.07, STEP, 2),
    "ladder": (s_ladder, 0.08, TINY, 2), "mantle": (s_mantle, 0.15, SMALL, 2),
    "swing": (s_swing, 0.16, SMALL, 2), "swing_heavy": (s_swing_heavy, 0.30, MID, 2),
    "hit": (s_hit, 0.14, LOUD, 4), "hit_crit": (s_hit_crit, 0.25, LOUD, 4), "kill": (s_kill, 0.40, LOUD, 4),
    "hurt": (s_hurt, 0.25, LOUD2, 3), "parry": (s_parry, 0.50, LOUD, 3), "block": (s_block, 0.18, MID, 3),
    "shield_up": (s_shield_up, 0.12, SMALL, 2), "bow": (s_bow, 0.20, MID, 2), "arrow_wall": (s_arrow_wall, 0.10, MID, 3),
    "throw": (s_throw, 0.12, SMALL, 2), "explode": (s_explode, 0.80, LOUD, 4), "frost": (s_frost, 0.60, MID2, 3),
    "blink": (s_blink, 0.30, MID, 2), "thorns": (s_thorns, 0.40, MID, 2), "pound": (s_pound, 0.50, LOUD, 4),
    "drink": (s_drink, 0.40, MID, 2), "heal": (s_heal, 0.70, MID, 2), "empty": (s_empty, 0.12, SMALL, 2),
    "telegraph": (s_telegraph, 0.15, MID2, 2), "mob_swing": (s_mob_swing, 0.22, MID, 2), "mob_shoot": (s_mob_shoot, 0.15, MID, 3),
    "rush": (s_rush, 0.50, MID, 2), "leap": (s_leap, 0.30, MID, 2), "dive": (s_dive, 0.35, MID, 2),
    "thud": (s_thud, 0.25, MID2, 3), "clang": (s_clang, 0.30, LOUD2, 3), "breach": (s_breach, 0.40, LOUD2, 4),
    "enrage": (s_enrage, 1.00, LOUD, 3), "bell": (s_bell, 2.50, LOUD, 2), "quake": (s_quake, 0.60, MID2, 3),
    "boss_die": (s_boss_die, 2.50, LOUD2, 3),
    "coin": (s_coin, 0.12, SMALL, 1.5), "mote": (s_mote, 0.20, SMALL, 1.5), "key": (s_key, 0.30, MID, 1.5),
    "scroll": (s_scroll, 1.00, MID, 2), "equip": (s_equip, 0.25, MID, 2), "buy": (s_buy, 0.40, MID, 1.5),
    "chest": (s_chest, 0.60, MID, 2), "smash": (s_smash, 0.30, MID2, 3), "break": (s_break, 0.70, MID2, 3),
    "unlock": (s_unlock, 0.60, MID, 3), "attune": (s_attune, 0.90, MID, 2), "travel": (s_travel, 0.70, MID, 2),
    "door": (s_door, 1.00, MID, 2),
    "ui_move": (s_ui_move, 0.04, TINY, 1), "ui_ok": (s_ui_ok, 0.12, SMALL, 1), "ui_back": (s_ui_back, 0.10, SMALL, 1),
    "ui_open": (s_ui_open, 0.15, SMALL, 2), "death": (s_death, 3.50, MID, 2), "victory": (s_victory, 4.50, MID, 2),
    "title_card": (s_title_card, 1.50, MID, 3), "curse": (s_curse, 1.00, MID, 2),
}

CEIL = lin(-1.2)


def finalize(x, dur, target, clip_db=2.0, hi_cut=13000.0):
    """Common tail end of every one-shot: band-limit, loudness-match, trim the start to the first
    audible sample, fade out, remove residual DC. `dur` is the nominal length (the builders decide
    the exact one). Returns (signal, info)."""
    x = lp(hp(np.asarray(x, float), 35.0, 2), hi_cut, 2)
    x = nrm(lp(x, 16000.0, 4))
    gain = lin(target - window_loudness(x))
    limited = max(0.0, db(gain / CEIL) - clip_db)
    x = x * gain * lin(-limited)
    first = int(np.argmax(np.abs(x) > lin(-37.0)))      # first clearly audible sample
    start = max(0, first - 6)
    x = x[start:].copy()
    k = first - start
    if k > 0:
        x[:k] *= (np.arange(k) + 1.0) / (k + 1.0)       # 0.1 ms ramp into it, never over it
    pre = db(np.max(np.abs(x[-secs(0.012):])) / (np.max(np.abs(x)) + 1e-12))
    x = fade(x, 0.0, 0.006)
    x = soft_limit(x, CEIL, 0.72)
    m = x.mean()
    if abs(m) > 1e-6:
        w = hann_bump(len(x))
        x = x - m * len(x) / w.sum() * w
    x[-1] = 0.0
    return x, {"short_of_target_db": limited, "tail_db": pre, "trim_ms": 1000.0 * start / SR}


def render(name):
    fn, dur, target, clip = SFX[name]
    x, info = finalize(fn(rng_for("sfx:" + name)), dur, target, clip)
    return x, info
