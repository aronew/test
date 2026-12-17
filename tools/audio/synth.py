#!/usr/bin/env python3
"""Gloamfall audio generator. Regenerates every sound effect and music loop from code.

    python3 tools/audio/synth.py                 # everything
    python3 tools/audio/synth.py --sfx           # only the one-shots
    python3 tools/audio/synth.py --music         # only the music loops
    python3 tools/audio/synth.py --only hit,coin,title
    python3 tools/audio/synth.py --list

Output: assets/audio/sfx/<name>.wav (16-bit mono 44.1 kHz) and assets/audio/music/<name>.ogg
(stereo 44.1 kHz Vorbis q4, seamless loops). Deterministic: fixed seeds, no external data.
"""
import argparse
import os
import sys

sys.dont_write_bytecode = True
import time
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
ROOT = os.path.dirname(os.path.dirname(HERE))
SFX_DIR = os.path.join(ROOT, "assets", "audio", "sfx")
MUSIC_DIR = os.path.join(ROOT, "assets", "audio", "music")


def do_sfx(name):
    import gfsfx
    from gfdsp import write_wav
    x, info = gfsfx.render(name)
    info["written"] = write_wav(os.path.join(SFX_DIR, name + ".wav"), x)
    return name, len(x) / 44100.0, info


def do_music(name):
    import gfmusic
    from gfdsp import write_ogg
    t = time.time()
    x, info = gfmusic.render(name)
    info["written"] = write_ogg(os.path.join(MUSIC_DIR, name + ".ogg"), x)
    info["render_s"] = time.time() - t
    return name, x.shape[1] / 44100.0, info


def main():
    import gfsfx
    import gfmusic
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sfx", action="store_true", help="regenerate only sound effects")
    ap.add_argument("--music", action="store_true", help="regenerate only music")
    ap.add_argument("--only", default="", help="comma separated names (sfx and/or music)")
    ap.add_argument("--list", action="store_true", help="list all names and exit")
    ap.add_argument("--jobs", type=int, default=min(4, os.cpu_count() or 1))
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    if a.list:
        print("sfx:  ", " ".join(gfsfx.SFX))
        print("music:", " ".join(gfmusic.TRACKS))
        return 0
    only = [s for s in a.only.split(",") if s]
    unknown = [s for s in only if s not in gfsfx.SFX and s not in gfmusic.TRACKS]
    if unknown:
        ap.error("unknown name(s): " + ", ".join(unknown))
    both = not (a.sfx or a.music)
    sfx = [n for n in gfsfx.SFX if (only and n in only) or (not only and (both or a.sfx))]
    music = [n for n in gfmusic.TRACKS if (only and n in only) or (not only and (both or a.music))]
    os.makedirs(SFX_DIR, exist_ok=True)
    os.makedirs(MUSIC_DIR, exist_ok=True)
    t0 = time.time()
    written = 0
    with ProcessPoolExecutor(max_workers=max(1, a.jobs)) as ex:
        for name, dur, info in ex.map(do_sfx, sfx, chunksize=4):
            warn = ""
            written += info["written"]
            if info["short_of_target_db"] > 0.5:
                warn += "  [%.1f dB under loudness target: peak-limited]" % info["short_of_target_db"]
            if info["tail_db"] > -16.0:
                warn += "  [tail still at %.0f dB before fade]" % info["tail_db"]
            if info["trim_ms"] > 4.0:
                warn += "  [trimmed %.1f ms of quiet lead-in]" % info["trim_ms"]
            if a.verbose or warn:
                print("sfx   %-12s %5.2fs%s" % (name, dur, warn))
        for name, dur, info in ex.map(do_music, music):
            written += info["written"]
            print("music %-12s %6.2fs  rms %.1f dBFS  peak %.1f dBFS  (%.0fs render)%s" % (
                name, dur, info["rms_db"], info["peak_db"], info["render_s"], "" if info["written"] else "  [unchanged]"))
            if a.verbose:
                for line in info.get("layers", []):
                    print("        " + line)
    total = len(sfx) + len(music)
    print("generated %d sfx, %d music in %.1fs (%d file(s) written, %d already identical and left untouched)" % (
        len(sfx), len(music), time.time() - t0, written, total - written))
    return 0


if __name__ == "__main__":
    sys.exit(main())
