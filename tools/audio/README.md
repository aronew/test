# Gloamfall audio

Every sound in `assets/audio/` is synthesised by the Python code in this folder. There are no
samples, no downloads and no external services: only `numpy` for the DSP and `ffmpeg` (libvorbis)
to encode the music. The compositions and sound designs are original to this project.

## Regenerate

Run from the project root (Python 3, numpy, `/usr/bin/ffmpeg` with libvorbis):

```
python3 tools/audio/synth.py                  # everything (about 40 s on 4 cores)
python3 tools/audio/synth.py --sfx            # only the 64 one-shots (about 2 s)
python3 tools/audio/synth.py --music          # only the 6 loops
python3 tools/audio/synth.py --only hit,coin,title
python3 tools/audio/synth.py --list           # all names
python3 tools/audio/synth.py -v               # per-layer levels and limiter activity for music
python3 tools/audio/check.py                  # measure every file, exit code 1 on any failure
python3 tools/audio/check.py --deep           # also re-render each loop and compare the decoded Ogg with it
```

Output is deterministic: every random stream is a PCG64 generator seeded from a fixed project seed
plus the sound's name, and ffmpeg is run with bit-exact flags. Two full runs give byte-identical files.
Files are written atomically (temp file, then rename) and a file whose content would not change is
left untouched, so a rerun with unchanged code rewrites nothing and Godot has nothing to reimport.

| file | what it is |
|---|---|
| `synth.py` | command line entry point |
| `gfdsp.py` | toolkit: band-limited oscillators, envelopes, FFT-domain biquads, state-variable filter, Karplus-Strong string, FM bell, bronze-bell model, convolution reverb, limiter, WAV/Ogg output |
| `gfsfx.py` | the 64 sound effects and the common finishing stage |
| `gfmusic.py` | sequencer, instruments and the 6 pieces |
| `check.py` | measurements and pass/fail rules |

## Output formats

* `assets/audio/sfx/<name>.wav`: 16-bit PCM, mono, 44.1 kHz. No leading silence (the first audible
  sample is within 0.3 ms), 6 ms fade-out, last sample exactly 0, no DC, peak at or below -1.2 dBFS.
* `assets/audio/music/<name>.ogg`: Vorbis q4, stereo, 44.1 kHz, about -17 dBFS RMS, peaks below
  -1 dBFS after decoding. Each file is exactly one loop and is meant to be played with looping on
  (in Godot: `loop = true` on the `AudioStreamOggVorbis`, either in the import settings or in code).

## Sound effects

Loudness is matched per family on the loudest 50 ms of each sound (K-weighted), so the mix is coherent
when sounds are triggered at 0 dB:

| tier | target | sounds |
|---|---|---|
| loud feedback | -11 dB | hit, hit_crit, kill, explode, pound, parry, bell, enrage |
| strong | -12.5 dB | hurt, clang, breach, boss_die |
| forward | -13.5 dB | telegraph, frost, thud, quake, smash, break |
| normal | -15.5 dB | swing_heavy, block, bow, arrow_wall, blink, thorns, drink, heal, mob_swing, mob_shoot, rush, leap, dive, key, scroll, equip, buy, chest, unlock, attune, travel, door, death, victory, title_card, curse |
| small, frequent | -19.5 dB | jump, jump2, land, roll, dodge, mantle, swing, throw, shield_up, empty, coin, mote, ui_ok, ui_back, ui_open |
| tiny | -21.5 dB | ladder, ui_move |
| footsteps | -26 dB | step1, step2, step3 |

How each family is built (all in `gfsfx.py`, one small function per sound):

* **Impacts** (hit, hit_crit, kill, hurt, block, thud, pound, land, steps, arrow_wall, smash, break):
  a 3 ms noise click, a band-limited noise body, a mid "slap" resonance and a sine thump whose pitch
  drops exponentially, pushed through tanh saturation. Bigger impacts add scattered debris grains
  (band-passed rock ticks, wooden knocks, pottery/metal shards).
* **Whooshes** (swing, swing_heavy, jump, jump2, roll, dodge, throw, mantle, mob_swing, leap, dive, rush,
  ui_open): noise through a state-variable band-pass whose centre frequency sweeps (up then down for a
  blade, falling for a dive), with a second airy band on top. They start at an audible level instead of
  fading in from nothing, so they respond on the frame they are triggered.
* **Metal** (parry, clang, equip, shield_up, key, coin, buy): clusters of inharmonic partials, each a
  slightly detuned pair so they beat, with decay shortening up the series, plus a noise strike.
* **Bell** (bell, boss_die, death, victory): a cast-bell model with hum, prime, minor-third tierce, quint,
  nominal and upper partials as doublets, and a filtered-noise clapper. `bell` is tuned to D (prime D3),
  the same bell and key as the `belfry` music.
* **Magic** (heal, scroll, blink, mote, attune, travel, unlock, frost, telegraph, curse): detuned partial
  pairs with individual tremolo and pitch glide, FM bells for chimes, reversed or exponential swells,
  a short synthetic room.
* **Creaks and growls** (ladder, chest, thorns, door, enrage, rush, hurt): a jittered pulse train driving
  wood/stone resonators (stick-slip), or distorted low saws through moving formant band-passes.
* **UI** (ui_move, ui_ok, ui_back): soft sine blips with one or two harmonics.

Finishing stage for every one-shot: 35 Hz high-pass, 13 kHz roll-off, loudness match, trim to the first
audible sample, 6 ms fade-out, soft peak ceiling, DC removal.

Sounds designed to be varied at the call site: `step1..3` (rotate them, pitch 0.94-1.06), `coin` and
`mote` (raise the pitch a little on each pickup in a chain, e.g. 1.0, 1.06, 1.12 ...), `hit`, `swing`,
`jump`, `land`, `arrow_wall`, `smash` (pitch 0.93-1.07).

## Music

All six pieces are sequenced from pattern data in `gfmusic.py` (note strings, 16-step drum patterns, chord
tables). Loops are seamless by construction: every note is written into a circular buffer one loop long
(anything ringing past the end wraps to the start) and the reverb, the ping-pong echo, the master filters
and the limiter are all computed circularly over the whole loop.

| track | key and tempo | length | form |
|---|---|---|---|
| `title` | D minor (dorian B in the middle), 70 bpm | 24 bars, 82.3 s | A: FM-bell motif over a D pedal and pad. B: harp arpeggios, high bell answers. A': both |
| `ramparts` | E minor, 100 bpm | 32 bars, 76.8 s | A sparse (plucked 3-3-2 ostinato, taiko). A': flute motif, ticks. B: C-D-Em-B with string lead. A'': flute and harp answers |
| `cisterns` | F# phrygian, 88 bpm | 32 bars, 87.3 s | A: drip plucks through a dotted-eighth echo over an F# pedal. A': glass-bell motif on the F#-G semitone. B: moving bass. A'' |
| `foundry` | C minor with phrygian Db, 112 bpm | 36 bars, 77.1 s | A: saw bass on a C-Db cell, distorted kick, anvils on 2 and 4. A': minor-second lead. B: Fm. A''. 4-bar breakdown with a tom roll back into bar 1 |
| `belfry` | D minor, 132 bpm | 40 bars, 72.7 s | A, A' (lead and brass stabs), B half-time, A'', then an 8-bar climb D-E-F-G-A-Bb-B-C# that resolves onto bar 1 with the bell |
| `rest` | F lydian, 76 bpm | 24 bars, 75.8 s | pad, harp eighths, sparse celesta line leaning on B natural; no drums |

Loop lengths are snapped to the nearest FFT-friendly sample count, which moves the tempo by less than
0.04 % (for example 87.99 instead of 88 bpm).

Instruments: Karplus-Strong strings (harp, low lute ostinato), FM and modal bells, detuned-saw pads and
string lines, a breathy additive flute, filtered saw bass with a resonant envelope filter, drums built
from pitch-dropping sines, membrane modes and filtered noise, anvils from inharmonic partial clusters, and
the bronze-bell model. Layers are balanced by measured level (`-v` prints them), then the mix gets a
30 Hz high-pass, a gentle high shelf, normalisation to -17 dBFS RMS and a look-ahead limiter that works
on about 1 % of the samples.

## What check.py verifies

* SFX: format, length, peak at or below -1 dBFS, no clipped samples, onset under 3 ms, last sample 0,
  DC under 0.0005, loudness within 1.5 dB of the tier target, no more than 45 % of the energy below 60 Hz
  or above 8 kHz, total size under 4 MB. It also prints the spectral balance in five bands and the
  spectral centroid at the start, middle and end (to see that sweeps really move).
* Music (decoded with ffmpeg): exact loop length in samples, peak, RMS between -18.5 and -15.5 dBFS, no
  clipped samples, the step from the last sample to the first compared with ordinary sample-to-sample
  steps, a high-frequency click detector across the loop point, no silent samples at either end,
  spectral balance, left/right correlation, total size under 14 MB. `--deep` re-renders each loop and
  checks that the codec error in the 20 ms around the loop point is no larger than elsewhere.

## Limits

These sounds were designed and tuned from measurements and reasoning, not by ear. The checks prove
format, levels, timing, loop continuity and spectral balance; they cannot prove that a sound is pleasant
or that it reads as intended. Listen in the game and adjust per-sound volume at the call site first; the
patch for each sound is a few lines and easy to change.
