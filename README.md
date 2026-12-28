# notetalk

*voice in, notes out*

![notetalk in chord mode, turning a Japanese reading into C dorian chords](docs/images/screen-chord.png)

A [norns](https://monome.org/docs/norns/) script that turns speech into music in real time. Talk, sing or play into the input: notetalk detects each syllable or attack, finds its pitch, snaps it to a scale and plays it on the built-in synth, an external MIDI synth, or both. It can add harmony, turn the melody of your voice into whole chords, hold a pedal note under everything, and be played from a grid.

No microphone at hand? The script starts with a bundled speech loop, so you hear chords as soon as it loads.

**Contents:** [Requirements](#requirements) · [Install](#install) · [Quick start](#quick-start) · [Features](#features) · [Controls](#controls) · [Screen](#screen) · [Grid](#grid) · [Playing modes](#playing-modes) · [Params](#params) · [Troubleshooting](#troubleshooting) · [Samples](#samples) · [Files](#files) · [Related work](#related-work) · [Roadmap](#roadmap)

## Requirements

- norns or norns shield. The script is developed and tested on a shield.
- Optional: a microphone or any line-level source in the norns input. A plain dynamic or condenser microphone needs a preamp first.
- Optional: a 16x8 grid. Other sizes are not supported.
- Optional: a MIDI synth.

## Install

In [maiden](https://monome.org/docs/norns/maiden/) (`http://norns.local`, or `http://norns-shield.local`), type this in the matron REPL:

```
;install https://github.com/miiroseppanen/notetalk
```

Then restart norns with **SYSTEM > RESTART**, so that SuperCollider compiles the notetalk engine, and load the script from **SELECT > NOTETALK**.

To deploy from a clone on your computer instead, use `loitsu.sh`. It needs `rsync` and SSH access to norns:

```bash
./loitsu.sh                 # defaults to norns-shield.local
./loitsu.sh norns.local
N_USER=we ./loitsu.sh 192.168.1.20
```

It copies the files to `~/dust/code/notetalk` and, if it finds a maiden command line tool, loads the script. It never deletes files on norns. Restart norns after the first deploy and whenever `lib/Engine_Notetalk.sc` changes.

## Quick start

1. Load the script. The Japanese reading loops and plays C dorian chords on the *soft keys* preset, with some of the original voice mixed in.
2. Speak into the input. Input and sample are both on by default, so your voice joins in. To play with your voice alone, set **PARAMS > source** to *input*.
3. Watch the level at the top left. If it hardly moves when you speak, raise **PARAMS > input gain**.
4. Turn **E2** until syllables trigger notes and background noise does not.
5. Turn **E1** to go from chords to single notes, thirds, triads and so on.
6. Hold **K1** and press **K3** to step through the synth presets.

## Features

- **Speech to notes.** Onset detection and pitch tracking run in SuperCollider. Each syllable becomes one note.
- **Sample loops.** Analyse a looping WAV instead of the input, or both together. With dry/wet below 1 you hear the speech with its own harmony.
- **Scales and key.** Chromatic, major, minor, dorian, mixolydian, pentatonic and minor pentatonic on any root. *Key from voice* picks the root and major or minor from what you have been saying.
- **Harmony and chords.** Scale-aware intervals above each note, or chord mode with voice leading.
- **Expression.** The glide of your voice bends the note, and loudness and vowel brightness move the filter. Both can go out over MIDI.
- **Consonant drums.** Sounds with no pitch (s, t, k, breaths) can play kick, snare or hat.
- **Built-in synth.** Up to 8 voices of saw/square, sub and 2-operator FM through a ladder filter, with reverb. Seven presets: classic, soft keys, pluck, pad, bass, bell, chip.
- **MIDI out.** To any device and channel. Chords and drums can have channels of their own.
- **Clock.** Notes can wait for the next 1/4, 1/8, 1/8T, 1/16 or 1/16T step of the norns clock (internal, MIDI, Link or crow).
- **Grid.** An in-scale note field, "rhythm from voice, pitch from grid", four phrase loops, freeze and latch.

## Controls

What you change while speaking is on the keys and encoders. Everything else is in PARAMS.

| Control | Action | With K1 held |
| --- | --- | --- |
| E1 | harmony: single, 3rd, 5th, triad, 7th, octave, power, open triad, chord | polyphony (1–8) |
| E2 | sensitivity | note length (chord length in chord mode) |
| E3 | octave down / up | dry/wet |
| K2 | pedal note on / off | quantize on / off |
| K3 | listen on / off (off = speech plays nothing) | next synth preset |
| K2 + K3 | all notes off; stops loops, freeze and pedal | |

Hold K1 for about a quarter of a second, until the bottom row turns white, and then turn or press. A shorter press opens the norns menu. K2 and K3 act when you release them.

## Screen

![The parts of the notetalk screen](docs/images/screen-annotated.png)

- **Top row:** the source (microphone = input, reel = sample or both) and its level, a blink on every onset, the mode chips, the quantize division and the synth preset. The chips are `L` listen, `P` pedal, `F` freeze and `H` latch ("hold").
- **Voice ribbon:** about the last four seconds. Scattered dim dots are the detected pitch, bars are the notes played. Newer notes are brighter, and the one sounding now is taller. Dotted lines mark the root. In chord mode the bars show the chord root.
- **Right panel:** the last note or chord, one square per voice, and the root and scale. A bright square is a sounding voice, an outline is a free one, and a dim or dotted square is held by freeze or the pedal.
- **Bottom row:** one shape per encoder: circle E1, square E2, triangle E3. The E2 meter shows the live input level, and the bright marker is the level that sound has to pass. Turning an encoder shows its exact value for a moment.

| | |
| --- | --- |
| ![Single melody notes with a third above, quantized to eighths](docs/images/screen-melody.png) | ![Holding K1 inverts the bottom row](docs/images/screen-shift.png) |
| **Melody.** Microphone input in C major with a 3rd above each note, quantized to 1/8. | **K1 held.** The bottom row turns white and shows polyphony, chord length and dry/wet. |
| ![Pedal note as a solid line and frozen chord as dashed lines](docs/images/screen-pedal-freeze.png) | ![Chord mode](docs/images/screen-chord.png) |
| **Pedal and freeze.** The solid line is the pedal note, the dashed lines are a frozen chord, and speech plays on top. | **Chord mode.** The state the script starts in, following the bundled Japanese reading. |

When consonant drums are on, they appear as ticks along the top edge of the ribbon: short = hat, medium = snare, long = kick.

<sub>The pictures are drawn by the script's own screen and grid code, run on a computer with the bundled samples as input.</sub>

## Grid

![The 16x8 grid while a phrase loop plays](docs/images/grid.png)

The grid is for playing. All settings stay in PARAMS.

**Rows 1–7: note field.** Only notes of the current scale. Columns step up the scale and each row starts one octave above the row below it. The bottom left key is the root at or below *lowest note*. Roots are brighter, and played notes flash.

- **Tap** a note to play it, with the current harmony.
- **Hold** one or more notes and speak: speech gives only the rhythm, and each syllable plays the next held note in turn.

**Row 8: loops and modes.**

| Key | Action |
| --- | --- |
| 1–4 | phrase loops A–D, see below |
| 13 FREEZE | hold the last chord as a drone. Speech plays on top with the voices that are left. |
| 14 LATCH | notes ring until the next note |
| 15 LISTEN | lit = speech plays notes, dark = speech is ignored (same as K3) |
| 16 PANIC | all notes off, loops and freeze stop. A pedal note comes back on its next period; K2 + K3 stops that too. |

**Phrase loops**

- *Empty slot:* hold the key and speak or tap notes. Release it to start the loop. The length is rounded up to whole bars, and the loop starts on the next bar.
- *Full slot:* tap to play or stop. Hold for a second and release to clear.
- *Transpose:* hold a full slot and tap a note. The phrase then starts from that note.

Loops record notes, not audio. They are not saved with PSETs.

## Playing modes

### Harmony

E1 adds notes above the one you speak. They follow the scale, so a 3rd in C major is E above C but F above D. Harmony never uses more notes than there are free voices.

### Chord mode

The last E1 position. Your pitch picks a step of the scale and notetalk plays the triad on it: in C major that is C, Dm, Em, F, G, Am or Bdim. Each chord is voiced close to the previous one, so the voices move as little as possible. It rings until the next chord or for *chord length*, and speaking the same chord again keeps it ringing. With four or more free voices the root is added below as a bass note.

Try it with the *pad* preset and quantize on.

### Pedal note

K2 starts a long low note under everything, struck again every *pedal period* (one bar by default). With *pedal note* on *follow* it takes the root of the last chord, or the last note. *Key root* and *key fifth* stay put. It uses one voice, so raise polyphony to 5 or more in chord mode.

### Voice as a controller

- **Pitch bend.** After a syllable starts, the note follows the glide of your voice up to *bend range*. A bigger jump counts as the next note. Notes from the grid, loops and chord mode do not bend. Set *midi bend range* to match your synth.
- **Filter.** *loudness > filter* and *vowel > filter* move the filter by up to that many octaves. A dark "oo" closes it and a bright "ee" opens it.
- **MIDI CC.** *midi cc out* sends loudness (CC 11) and vowel (CC 74) on the melody channel.
- **Stickiness** keeps the previous note while your voice stays near it, so notes do not flicker.

### Consonant drums

Turn on **PARAMS > drums**. Dark consonants play the kick, brighter ones the snare and the brightest the hat. *kick / snare split* sets the border. Over MIDI they are GM notes 36, 38 and 42.

### Key from voice

Speak or play for a while and trigger **PARAMS > key from voice**. notetalk sets the root and scale (major or minor) that fit best and shows its choice on the screen.

## Params

Defaults are in parentheses.

| Section | Params |
| --- | --- |
| source | source: input / sample / input + sample (input + sample), sample, sample speed (1x), restart sample, input gain (1x) |
| mix | dry/wet (0.79; 0 = input only, 1 = synth only), reverb, reverb size (0.7) |
| detection | sensitivity (0.5), pitch confidence (0.6), pitch window (80 ms), min note gap (100 ms), lowest / highest input hz (60 / 800) |
| pitch | transpose (0 st), scale (dorian), root (C), lowest / highest note (C2 / C6), test note |
| expression | stickiness (0.2), bend range (2 st, 0 = off), bend smoothing (0.04 s), loudness > filter (0.5 oct), vowel > filter (1 oct), midi cc out (off), loudness cc (11), vowel cc (74), midi bend range (2 st), key from voice |
| consonant drums | drums (off), kick / snare split (1800 hz), drum level (0.7), drum midi channel (10) |
| timing | quantize (off). Tempo and sync source are in PARAMS > CLOCK. |
| voices | polyphony (4), harmony (chord), harmony level (0.94), chord length (0.77 s), note length, output: synth / midi / synth + midi (synth), midi device, midi channel (1), chord midi channel (same) |
| pedal note | pedal period: 1 beat – 8 bars (1 bar), pedal note: follow / key root / key fifth (follow), pedal level (0.5) |
| synth | preset (soft keys), level, saw > square, detune, sub, analog > fm, fm amount, fm ratio, cutoff, resonance, filter env, attack, decay, sustain, release, stereo spread |

Choosing a synth preset also sets reverb and note length. Tweak from there.

## Troubleshooting

| Problem | Try |
| --- | --- |
| The script stays on "loading" or reports a missing engine | Restart with SYSTEM > RESTART. If it stays, look for a second `Engine_Notetalk.sc` under `~/dust/code`: duplicates stop SuperCollider from starting. |
| No notes when you speak | Check that `L` is lit (K3) and that *source* includes the input. Raise *input gain*, then sensitivity (E2). |
| Background noise plays notes | Lower sensitivity. |
| Syllables are missed | Raise sensitivity. It gets much more sensitive above about 75%. Then lower *min note gap*. |
| Notes land on random pitches | Raise *pitch confidence*. |
| Notes flicker between two pitches | Raise *stickiness*. |
| You only hear the synth, or only the voice | Set dry/wet with K1 + E3. notetalk mutes the norns input monitor while it runs, so this is the only way the input reaches the output. |
| Speech is too fast or too high | Lower *sample speed*, which slows a sample down and lowers its pitch. |

Lua errors show in maiden. For SuperCollider errors, see the SC tab in maiden or run `journalctl -f` over SSH.

## Samples

The `samples` folder holds four short mono loops (48 kHz WAV), trimmed and level-matched for notetalk. Pick one, or any WAV under `dust/audio`, in **PARAMS > sample**.

| File | Source | License |
| --- | --- | --- |
| `apollo11_eagle_landed.wav` | Apollo 11 lunar landing, 20 July 1969: air-to-ground radio, "Houston, Tranquility Base here. The Eagle has landed." 15 s, from [NASA historical sounds](https://www.nasa.gov/historical-sounds/) | Public domain (NASA material is generally not subject to copyright) |
| `austen_reading.wav` | Jane Austen, *Sense and Sensibility*, chapter 18, read by Heather Barnett for LibriVox; from the [LibriSpeech](https://www.openslr.org/12/) corpus (198-209-0000) via [librosa/data](https://github.com/librosa/data), 14 s | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (LibriSpeech, Panayotov et al.) |
| `japanese_akai_rosoku.wav` | Ogawa Mimei, *Akai Rōsoku to Ningyo* (The Red Candle and the Mermaid), read in Japanese by ekzemplaro for LibriVox ([archive.org](https://archive.org/details/akai_rosoku_um_librivox)), 18 s | Public domain (LibriVox recording and text) |
| `crowd_chatter.wav` | "1 minute at the alexa mall in berlin" by thore, [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:1_minute_at_the_alexa_mall_in_berlin.ogg), 20 s excerpt | Public domain (released by the author) |

## Files

```
notetalk.lua             main script: params, keys, encoders, note logic
lib/Engine_Notetalk.sc   SuperCollider engine: source, analysis, synth voices, drums, fx
lib/detector.lua         onset + pitch stream -> note events
lib/scales.lua           scales, quantize, harmony, chords, voice leading, key estimation
lib/expression.lua       pitch bend, MIDI CC, consonant drums, key from voice
lib/voices.lua           voice allocation, synth / MIDI output, freeze, pedal
lib/presets.lua          synth presets
lib/grid_ui.lua          16x8 grid
lib/screen_ui.lua        128x64 screen
samples/                 bundled sample loops
docs/images/             pictures for this README
loitsu.sh                deploy script
```

## Related work

notetalk is a real-time **pitch-to-MIDI** (also called audio-to-MIDI or voice-to-MIDI) tool built on **onset detection** and **pitch tracking**. Musically it sits close to the idea of the **speech melody**: hearing the pitch contour of ordinary speech as a tune.

Inspiration:

- **Leoš Janáček** spent decades notating the melodies of everyday speech (*nápěvky mluvy*, "speech tunes") and used them in his operas. ([Language Log](https://languagelog.ldc.upenn.edu/nll/?p=3421))
- **Steve Reich, *Different Trains*** (1988), for string quartet and tape, doubles recorded interview speech with the instruments.
- **Hermeto Pascoal, *Som da Aura*** ("sound of the aura"): pieces that harmonize recorded speech as melody, starting with "Tiruliruli" (1984), a football commentator's goal call. ([IASPM Journal](https://iaspmjournal.net/index.php/IASPM_Journal/article/view/1005))

Similar tools:

- **[Vochlea Dubler 2](https://vochlea.com)**: real-time voice to MIDI with key lock, chords that follow the sung melody, pitch bend, CCs from vowels and loudness, and trained beatbox triggers.
- **[Jam Origin MIDI Guitar](https://jamorigin.com)**: polyphonic guitar (and other instrument) to MIDI/MPE.
- **[imitone](https://imitone.itch.io/imitone)**: sing, hum or whistle to MIDI.
- **Sonuus i2M musicport**: hardware converter from any monophonic instrument or voice to MIDI.
- **Ableton Live, Convert Melody to MIDI** and **[Celemony Melodyne](https://www.celemony.com)**: offline audio-to-note conversion.

Unlike these, notetalk runs standalone on norns, aims at speech rather than singing, and turns the result straight into music on the device: scales, harmony, chords with voice leading, a pedal note, loops and a grid.

## Roadmap

- More trigger modes (continuous pitch, sustained notes)
- Polyphonic pitch detection and MPE out (heavy for a Pi 3)
