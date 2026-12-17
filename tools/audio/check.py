#!/usr/bin/env python3
"""Measure every generated Gloamfall audio file and flag anything out of spec.

    python3 tools/audio/check.py            # full table, exit code 1 on any failure
    python3 tools/audio/check.py --sfx | --music | --only hit,title

SFX (assets/audio/sfx/*.wav): format, duration, peak, RMS, loudest-50ms loudness (K-weighted, the value
the generator normalises on), DC offset, clipped samples, onset time (first sample above -40 dBFS),
last sample, spectral balance, spectral centroid at start/end.
Music (assets/audio/music/*.ogg): decoded with ffmpeg; duration, peak, RMS, clipped samples, loop-seam
continuity, silence at either end, spectral balance, L/R correlation.
"""
import argparse
import os
import sys

sys.dont_write_bytecode = True
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
ROOT = os.path.dirname(os.path.dirname(HERE))
SFX_DIR = os.path.join(ROOT, "assets", "audio", "sfx")
MUSIC_DIR = os.path.join(ROOT, "assets", "audio", "music")

import gfmusic  # noqa: E402
import gfsfx  # noqa: E402
from gfdsp import SR, db, hp, read_audio, rms, window_loudness  # noqa: E402

BANDS = ((0, 60), (60, 250), (250, 2000), (2000, 8000), (8000, 22051))
SFX_BUDGET = 4 * 1024 * 1024
MUSIC_BUDGET = 14 * 1024 * 1024


def shares(x):
    """Percentage of energy in each of BANDS."""
    p = np.abs(np.fft.rfft(x)) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    tot = p.sum() + 1e-30
    return [100.0 * p[(f >= lo) & (f < hi)].sum() / tot for lo, hi in BANDS]


def centroid(x):
    if len(x) < 64 or rms(x) < 1e-6:
        return 0.0
    p = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return float((p * f).sum() / (p.sum() + 1e-30))


def check_sfx(name):
    path = os.path.join(SFX_DIR, name + ".wav")
    fails = []
    with wave.open(path, "rb") as w:
        fmt = (w.getnchannels(), w.getsampwidth(), w.getframerate())
        raw = np.frombuffer(w.readframes(w.getnframes()), "<i2")
    if fmt != (1, 2, SR):
        fails.append("format %s" % (fmt,))
    x = raw.astype(float) / 32768.0
    n = len(x)
    peak = db(np.max(np.abs(x)))
    clipped = int(np.sum(np.abs(raw) >= 32767))
    above = np.nonzero(np.abs(x) > 10 ** (-40 / 20.0))[0]
    onset = 1000.0 * above[0] / SR if len(above) else 1e9
    dc = float(x.mean())
    third = max(64, n // 3)
    mid = x[(n - third) // 2:(n + third) // 2]
    r = {"name": name, "dur": n / SR, "peak": peak, "rms": db(rms(x)), "loud": window_loudness(x), "dc": dc, "clip": clipped,
         "onset": onset, "last": abs(int(raw[-1])), "bands": shares(x), "c0": centroid(x[:third]), "cm": centroid(mid), "c1": centroid(x[-third:]),
         "target": gfsfx.SFX[name][2], "want": gfsfx.SFX[name][1], "bytes": os.path.getsize(path)}
    if clipped:
        fails.append("%d clipped" % clipped)
    if peak > -1.0:
        fails.append("peak %.2f" % peak)
    if onset >= 3.0:
        fails.append("onset %.1fms" % onset)
    if r["last"] > 1:
        fails.append("last sample %d" % r["last"])
    if abs(dc) > 0.0005:
        fails.append("dc %.5f" % dc)
    if abs(r["loud"] - r["target"]) > 1.5:
        fails.append("loudness %.1f vs target %.1f" % (r["loud"], r["target"]))
    if abs(r["dur"] - r["want"]) > max(0.03, 0.12 * r["want"]):
        fails.append("length %.2f vs %.2f" % (r["dur"], r["want"]))
    if r["bands"][0] > 45.0:
        fails.append("%.0f%% of energy below 60 Hz" % r["bands"][0])
    if r["bands"][4] > 45.0:
        fails.append("%.0f%% of energy above 8 kHz" % r["bands"][4])
    r["fails"] = fails
    return r


def check_music(name, deep=False):
    path = os.path.join(MUSIC_DIR, name + ".ogg")
    x = read_audio(path)
    fails = []
    ch, n = x.shape
    if ch != 2:
        fails.append("%d channels" % ch)
    mono = x.mean(axis=0)
    peak = db(np.max(np.abs(x)))
    level = db(rms(x))
    clipped = int(np.sum(np.abs(x) >= 0.9999))
    w = int(0.02 * SR)
    # --- loop seam: the wrap from the last sample to the first, against ordinary sample-to-sample motion
    step_all = np.abs(np.diff(x, axis=1))
    seam = np.abs(x[:, 0] - x[:, -1])
    joined = np.concatenate([x[:, -w:], x[:, :w]], axis=1)
    local_rms = np.sqrt(np.mean(np.diff(joined, axis=1) ** 2, axis=1)) + 1e-9
    global_rms = np.sqrt(np.mean(step_all ** 2, axis=1)) + 1e-9
    p999 = np.quantile(step_all, 0.999, axis=1) + 1e-9
    seam_local = float(np.max(seam / local_rms))
    seam_global = float(np.max(seam / global_rms))
    seam_p999 = float(np.max(seam / p999))
    # --- high-frequency click detector across the wrap (energy of 2 ms around the seam vs neighbours)
    k = int(0.1 * SR)
    j = hp(np.concatenate([mono[-k:], mono[:k]]), 5000.0, 4)
    blk = 88
    e = np.array([np.mean(j[i:i + blk] ** 2) for i in range(0, len(j) - blk, blk // 2)]) + 1e-14
    mid = len(e) // 2
    click = 10 * np.log10(e[mid - 1:mid + 2].max() / np.median(e))
    usual = 10 * np.log10(np.quantile(e, 0.98) / np.median(e))
    # --- level continuity and silence at the ends
    head, tail = db(rms(x[:, :w])), db(rms(x[:, -w:]))
    head50, tail50 = db(rms(x[:, :int(0.05 * SR)])), db(rms(x[:, -int(0.05 * SR):]))
    lead_zeros = int(np.argmax(np.abs(mono) > 1e-4))
    trail_zeros = int(np.argmax(np.abs(mono[::-1]) > 1e-4))
    corr = float(np.corrcoef(x[0], x[1])[0, 1])
    r = {"name": name, "dur": n / SR, "samples": n, "peak": peak, "rms": level, "clip": clipped, "seam_local": seam_local,
         "seam_global": seam_global, "seam_p999": seam_p999, "click": click, "usual": usual, "head": head, "tail": tail,
         "lead": lead_zeros, "trail": trail_zeros, "bands": shares(mono), "corr": corr, "bytes": os.path.getsize(path),
         "expect": gfmusic.TRACKS[name][1] if name in gfmusic.TRACKS else None}
    if clipped:
        fails.append("%d clipped" % clipped)
    if peak > -1.0:
        fails.append("peak %.2f" % peak)
    if not -18.5 <= level <= -15.5:
        fails.append("rms %.1f" % level)
    if seam_local > 4.0 and seam_p999 > 1.0:
        fails.append("seam step %.1fx local" % seam_local)
    if click > max(8.0, usual + 3.0):
        fails.append("seam click +%.1f dB" % click)
    # (head/tail levels are informational: bar 1 normally starts with a downbeat, so head > tail is expected)
    if min(head50, tail50) < level - 30.0 or lead_zeros > 64 or trail_zeros > 64:
        fails.append("silence at loop ends (%d/%d samples)" % (lead_zeros, trail_zeros))
    if r["expect"] and n != r["expect"]:
        fails.append("length %d != rendered %d samples" % (n, r["expect"]))
    if not 60.0 <= n / SR <= 100.0:
        fails.append("duration %.1fs" % (n / SR))
    if r["bands"][0] > 30.0:
        fails.append("%.0f%% of energy below 60 Hz" % r["bands"][0])
    if corr < 0.2:
        fails.append("L/R correlation %.2f" % corr)
    if deep:
        # Re-render the loop and compare the decoded file with it sample by sample: codec error in the 20 ms
        # either side of the loop point against the codec error everywhere else.
        src, _ = gfmusic.render(name)
        if src.shape == x.shape:
            err = np.mean((x - src) ** 2, axis=0)
            blocks = err[: (n // w) * w].reshape(-1, w).mean(axis=1)
            r["codec_all"] = 10 * np.log10(blocks.mean() + 1e-20)
            r["codec_seam"] = 10 * np.log10(max(blocks[0], blocks[-1]) + 1e-20)
            r["codec_p99"] = 10 * np.log10(np.quantile(blocks, 0.99) + 1e-20)
            r["src_seam"] = float(np.max(np.abs(src[:, 0] - src[:, -1]) / (np.sqrt(np.mean(np.diff(src, axis=1) ** 2, axis=1)) + 1e-12)))
            if r["codec_seam"] > r["codec_p99"] + 3.0:
                fails.append("codec error at seam %.1f dB vs p99 %.1f dB" % (r["codec_seam"], r["codec_p99"]))
        else:
            fails.append("decoded shape %s != rendered %s" % (x.shape, src.shape))
    r["fails"] = fails
    return r


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sfx", action="store_true")
    ap.add_argument("--music", action="store_true")
    ap.add_argument("--only", default="")
    ap.add_argument("--deep", action="store_true", help="music: also re-render each loop and compare the decoded file against it (slow)")
    a = ap.parse_args()
    only = [s for s in a.only.split(",") if s]
    both = not (a.sfx or a.music)
    bad = 0
    sfx = [n for n in gfsfx.SFX if (only and n in only) or (not only and (both or a.sfx))]
    music = [n for n in gfmusic.TRACKS if (only and n in only) or (not only and (both or a.music))]
    if sfx:
        print("SFX  (16-bit mono %d Hz)   loud = loudest 50 ms, K-weighted   bands = %% energy <60 / 60-250 / 250-2k / 2k-8k / >8k Hz" % SR)
        print("%-12s %5s %6s %6s %6s %5s %8s %4s %6s %4s  %-22s %12s  %s" % (
            "name", "sec", "peak", "rms", "loud", "tgt", "dc", "clip", "on ms", "last", "bands %", "centroid Hz a>b>c", "result"))
        tot = 0
        for nme in sfx:
            p = os.path.join(SFX_DIR, nme + ".wav")
            if not os.path.exists(p):
                print("%-12s MISSING" % nme)
                bad += 1
                continue
            r = check_sfx(nme)
            tot += r["bytes"]
            bad += bool(r["fails"])
            print("%-12s %5.2f %6.1f %6.1f %6.1f %5.1f %8.5f %4d %6.2f %4d  %-15s %5.0f>%5.0f>%-5.0f %s" % (
                r["name"], r["dur"], r["peak"], r["rms"], r["loud"], r["target"], r["dc"], r["clip"], r["onset"], r["last"],
                " ".join("%2.0f" % b for b in r["bands"]), r["c0"], r["cm"], r["c1"], "ok" if not r["fails"] else "FAIL: " + "; ".join(r["fails"])))
        if not only and (both or a.sfx):
            extra = sorted(set(f[:-4] for f in os.listdir(SFX_DIR) if f.endswith(".wav")) - set(gfsfx.SFX))
            ok = tot <= SFX_BUDGET and not extra
            bad += not ok
            print("sfx total: %d files, %.2f MB (budget 4 MB) %s%s" % (len(sfx), tot / 1048576.0, "ok" if tot <= SFX_BUDGET else "FAIL",
                                                                      "  unexpected files: %s" % extra if extra else ""))
    if music:
        print()
        print("MUSIC (decoded Ogg Vorbis)   seam = |last->first sample step| / (rms step within 20 ms of the seam, rms step of track, 99.9th pct step)")
        print("%-9s %7s %6s %6s %4s %-17s %12s %11s %9s %5s  %-15s %5s  %s" % (
            "name", "sec", "peak", "rms", "clip", "seam loc/glob/p999", "click/usual", "head/tail dB", "gap smp", "L/R", "bands %", "MB", "result"))
        tot = 0
        for nme in music:
            p = os.path.join(MUSIC_DIR, nme + ".ogg")
            if not os.path.exists(p):
                print("%-9s MISSING" % nme)
                bad += 1
                continue
            r = check_music(nme, a.deep)
            tot += r["bytes"]
            bad += bool(r["fails"])
            print("%-9s %7.2f %6.1f %6.1f %4d %5.2f/%4.2f/%4.2f   %5.1f/%-5.1f  %5.1f/%-5.1f  %3d/%-3d  %5.2f  %-15s %5.2f  %s" % (
                r["name"], r["dur"], r["peak"], r["rms"], r["clip"], r["seam_local"], r["seam_global"], r["seam_p999"], r["click"], r["usual"],
                r["head"], r["tail"], r["lead"], r["trail"], r["corr"], " ".join("%2.0f" % b for b in r["bands"]), r["bytes"] / 1048576.0,
                "ok" if not r["fails"] else "FAIL: " + "; ".join(r["fails"])))
            if "codec_all" in r:
                print("          deep: source seam step %.2fx its rms step; codec error %.1f dB overall, %.1f dB p99 block, %.1f dB in the 20 ms at the loop point" % (
                    r["src_seam"], r["codec_all"], r["codec_p99"], r["codec_seam"]))
        if not only and (both or a.music):
            ok = tot <= MUSIC_BUDGET
            bad += not ok
            print("music total: %d files, %.2f MB (budget 14 MB) %s" % (len(music), tot / 1048576.0, "ok" if ok else "FAIL"))
    print()
    print("ALL CHECKS PASSED" if not bad else "%d FAILURE(S)" % bad)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
